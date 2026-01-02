# MKV Media ID Tagger

A PowerShell tool that extracts media database IDs (IMDB, TMDB, TVDB) from MKV metadata or filenames and writes them as standardized MKV tags for use with media management tools like MCEBuddy.

## The Problem

Media management tools like MCEBuddy need database IDs to properly identify TV shows and movies, especially for series with reboots (like Battlestar Galactica 1978 vs 2003). 

Some MKV files already contain these IDs in their metadata (from various sources like scene releases, other tools, or media servers), but they use tag names that MCEBuddy doesn't recognize. Other files may not have the metadata at all.

**This tool bridges that gap** by:
1. Reading existing IDs from MKV metadata (if present)
2. Falling back to parsing IDs from filenames (if configured in Sonarr/Radarr)
3. Writing them as standardized tags that MCEBuddy understands

## Features

- Extracts IMDB, TMDB, and TVDB IDs from existing MKV metadata
- Falls back to parsing filenames if metadata is missing
- **MKV files**: Writes standardized tags (`IMDBID`, `TMDBID`, `TVDBID`) directly to file
- **Non-MKV files** (MP4, AVI, etc.): Creates NFO sidecar file for MCEBuddy
- Works in non-interactive environments (services, scheduled tasks)
- Supports batch processing of multiple files
- Handles files with partial metadata (some IDs present, others missing)

## Requirements

### Required

- **PowerShell 7+** - [Download](https://github.com/PowerShell/PowerShell/releases)
- **MKVToolNix** - [Download](https://mkvtoolnix.download/)
  - Uses: `mkvmerge.exe`, `mkvextract.exe`, `mkvpropedit.exe`

### Optional

- **Sonarr** - For TV show management (can add IDs to filenames as fallback)
- **Radarr** - For movie management (can add IDs to filenames as fallback)
- **MCEBuddy** - For automated video processing

## Installation

1. **Install Prerequisites**
   ```powershell
   # Install PowerShell 7 (if not already installed)
   winget install Microsoft.PowerShell
   
   # Install MKVToolNix (if not already installed)
   winget install MoritzBunkus.MKVToolNix
   ```

2. **Download the Script**
   ```powershell
   # Create a directory for the script
   New-Item -ItemType Directory -Path "C:\Scripts" -Force
   
   # Download the script (or copy manually)
   Invoke-WebRequest -Uri "https://raw.githubusercontent.com/SamMcFly/mkv-media-id-tagger/main/Add-MediaIdTags.ps1" -OutFile "C:\Scripts\Add-MediaIdTags.ps1"
   ```

3. **Verify Installation**
   ```powershell
   # Test the script
   & "C:\Scripts\Add-MediaIdTags.ps1" -InputFile "C:\path\to\test.mkv" -WhatIf
   ```

## Usage

### Basic Usage

```powershell
# Process a single file
.\Add-MediaIdTags.ps1 -InputFile "D:\TV\Show Name\S01E01.mkv"

# Preview changes without modifying the file
.\Add-MediaIdTags.ps1 -InputFile "D:\TV\Show Name\S01E01.mkv" -WhatIf

# Process multiple files
Get-ChildItem "D:\TV\*.mkv" -Recurse | ForEach-Object {
    .\Add-MediaIdTags.ps1 -InputFile $_.FullName
}
```

### Parameters

| Parameter | Required | Description |
|-----------|----------|-------------|
| `-InputFile` | Yes | Path to the MKV file to process |
| `-MkvToolNixPath` | No | Custom path to MKVToolNix installation |
| `-WhatIf` | No | Preview changes without modifying files |

## MCEBuddy Integration

### Setup

1. Open MCEBuddy and edit your conversion task (or create a new one)
2. Go to **Expert Settings**
3. Click **Edit Profiles** (or locate your profile `.conf` file)
4. Add the following to your profile:

```ini
PreMetaCustomCommandPath=C:\Program Files\PowerShell\7\pwsh.exe
PreMetaCustomCommandParameters=-File "C:\Scripts\Add-MediaIdTags.ps1" -InputFile "%sourcefile%"
PreMetaCustomCommandHangPeriod=0
PreMetaCustomCommandCritical=false
PreMetaCustomCommandUISession=false
PreMetaCustomCommandShowWindow=false
```

### Configuration Explained

| Setting | Value | Purpose |
|---------|-------|---------|
| `PreMetaCustomCommandPath` | Path to `pwsh.exe` | PowerShell 7 executable |
| `PreMetaCustomCommandParameters` | Script path and args | Runs the tagger before metadata extraction |
| `PreMetaCustomCommandHangPeriod` | `0` | No timeout (script completes quickly) |
| `PreMetaCustomCommandCritical` | `false` | Continue processing if script fails |
| `PreMetaCustomCommandUISession` | `false` | Run without UI (required for services) |
| `PreMetaCustomCommandShowWindow` | `false` | Don't show console window |

### Why PreMeta?

The script runs at `PreMeta` (before metadata extraction) so MCEBuddy reads the newly-written tags when it analyzes the file.

## Sonarr / Radarr Configuration (Optional)

If your MKV files don't have media IDs in their metadata, you can configure Sonarr/Radarr to include IDs in filenames as a fallback source.

> **Note:** This is only needed if your files don't already have IDs embedded in their MKV metadata. Many scene releases and other sources already include this metadata.

### Sonarr - Episode Naming

**Settings → Media Management → Episode Naming**

**Standard Episode Format:**
```
{Series Title} {TMDBID={TmdbId}} {IMDBID={ImdbId}} {TVDBID={TvdbId}} - S{season:00}E{episode:00} - {Episode Title}
```

**Example output:**
```
Battlestar Galactica (2003) {TMDBID=1972} {IMDBID=tt0407362} {TVDBID=73545} - S02E03 - Fragged.mkv
```

**Series Folder Format:**
```
{Series Title} ({Series Year}) {TVDBID={TvdbId}}
```

### Radarr - Movie Naming

**Settings → Media Management → Movie Naming**

**Standard Movie Format:**
```
{Movie Title} ({Release Year}) {TMDBID={TmdbId}} {IMDBID={ImdbId}}
```

**Example output:**
```
The Matrix (1999) {TMDBID=603} {IMDBID=tt0133093}.mkv
```

**Movie Folder Format:**
```
{Movie Title} ({Release Year}) {TMDBID={TmdbId}}
```

## How It Works

```
┌─────────────────────────────────────────────────────────────┐
│                    MKV Media ID Tagger                       │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  1. READ METADATA (MKV files only)                          │
│     ├── mkvmerge -J (JSON output)                           │
│     └── mkvextract tags (XML output)                        │
│                                                              │
│  2. SEARCH FOR IDs                                           │
│     ├── IMDB: tt0407362                                     │
│     ├── TMDB: 1972 (or tv/1972)                             │
│     └── TVDB: 73545                                         │
│                                                              │
│  3. FALLBACK TO FILENAME (if not found in metadata)         │
│     ├── Parse filename for {TMDBID=xxx}                     │
│     ├── Parse filename for {IMDBID=xxx}                     │
│     ├── Parse filename for {TVDBID=xxx}                     │
│     └── Also checks parent folder name                      │
│                                                              │
│  4. WRITE OUTPUT                                             │
│     ├── MKV files: mkvpropedit --tags global:tags.xml       │
│     │   ├── IMDBID=tt0407362                                │
│     │   ├── TMDBID=1972                                     │
│     │   └── TVDBID=73545                                    │
│     │                                                        │
│     └── Non-MKV files: Create .nfo sidecar                  │
│         └── <episodedetails> or <movie> XML format          │
│                                                              │
└─────────────────────────────────────────────────────────────┘
```

## Output Formats

### MKV Files
Tags are written directly to the MKV container using `mkvpropedit`. MCEBuddy reads these tags during its metadata extraction phase.

### Non-MKV Files (MP4, AVI, TS, etc.)
An NFO sidecar file is created with the same name as the video file. For example:
- `Movie.mp4` → `Movie.nfo`

**TV Show NFO format:**
```xml
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<episodedetails>
  <uniqueid type="tvdb" default="true">73545</uniqueid>
  <uniqueid type="tmdb">1972</uniqueid>
  <uniqueid type="imdb">tt0407362</uniqueid>
</episodedetails>
```

**Movie NFO format:**
```xml
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<movie>
  <uniqueid type="tmdb" default="true">603</uniqueid>
  <uniqueid type="imdb">tt0133093</uniqueid>
</movie>
```

## Supported ID Formats

### In Metadata

The script reads IDs from existing MKV metadata. These may have been embedded by various sources including scene releases, media servers, or other tools.

| Format | Example | Notes |
|--------|---------|-------|
| `IMDB: tt0407362` | Standard IMDB tag | Common in scene releases |
| `IMDB            : tt0407362` | With spacing | MediaInfo display format |
| `TMDB: tv/1972` | TMDB with type prefix | |
| `TMDB: 1972` | TMDB without prefix | |
| `TVDB: 73545` | Standard TVDB tag | |

### In Filenames (Fallback)

If IDs aren't found in metadata, the script parses the filename and parent folder.

| Format | Example | Notes |
|--------|---------|-------|
| `{IMDBID=tt0407362}` | Sonarr/Radarr format | Recommended |
| `{TMDBID=1972}` | Sonarr/Radarr format | Recommended |
| `{TVDBID=73545}` | Sonarr/Radarr format | Recommended |
| `{imdb-tt0407362}` | Alternative format | Also supported |
| `{tmdb-1972}` | Alternative format | Also supported |
| `{tvdb-73545}` | Alternative format | Also supported |

## Troubleshooting

### Script hangs when run from MCEBuddy

Make sure these settings are in your profile:
```ini
PreMetaCustomCommandUISession=false
PreMetaCustomCommandShowWindow=false
```

### MKVToolNix not found

Either:
- Install MKVToolNix to the default location (`C:\Program Files\MKVToolNix`)
- Or specify the path: `-MkvToolNixPath "D:\Tools\MKVToolNix"`

### Tags not recognized by MCEBuddy

Verify the tags were written correctly:
```powershell
& "C:\Program Files\MKVToolNix\mkvinfo.exe" "path\to\file.mkv" | Select-String "IMDBID|TMDBID|TVDBID"
```

### IDs not found in filename

Ensure your Sonarr/Radarr naming format includes the ID tags:
- `{TMDBID={TmdbId}}`
- `{IMDBID={ImdbId}}`
- `{TVDBID={TvdbId}}`

## Example Output

```
Using MKVToolNix from: C:\Program Files\MKVToolNix

========================================
Processing: Battlestar Galactica (2003) {TVDBID=73545} - S02E03 - Fragged.mkv
========================================
  Reading metadata with mkvmerge...
  Reading metadata with mkvextract...
  Found IMDB in metadata: tt0407362
  Found TMDB in metadata: 1972
  Checking filename for missing IDs...
  Found TVDB in filename: 73545
  Adding tags: IMDBID=tt0407362, TMDBID=1972, TVDBID=73545
  Successfully added tags!

========================================
Done!
========================================
```

## License

MIT License - See [LICENSE](LICENSE) for details.

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

## Acknowledgments

- [MKVToolNix](https://mkvtoolnix.download/) - The excellent MKV manipulation toolkit
- [MCEBuddy](https://mcebuddy2x.com/) - Automated video conversion
- [Sonarr](https://sonarr.tv/) / [Radarr](https://radarr.video/) - Media management
