# MKV Media ID Tagger

A PowerShell tool that extracts media database IDs (IMDB, TMDB, TVDB) from MKV metadata or filenames and writes them as standardized MKV tags for use with media management tools like MCEBuddy.

## The Problem

Media management tools like MCEBuddy need database IDs to properly identify TV shows and movies, especially for series with reboots (like Battlestar Galactica 1978 vs 2003). While tools like Sonarr and Radarr embed these IDs in MKV metadata, they use tag names that MCEBuddy doesn't recognize.

**This tool bridges that gap** by reading IDs from various sources and writing them in a format MCEBuddy understands.

## Features

- Extracts IMDB, TMDB, and TVDB IDs from MKV metadata
- Falls back to parsing filenames if metadata is missing
- Writes standardized tags (`IMDBID`, `TMDBID`, `TVDBID`) that MCEBuddy recognizes
- Works in non-interactive environments (services, scheduled tasks)
- Supports batch processing of multiple files

## Requirements

### Required

- **PowerShell 7+** - [Download](https://github.com/PowerShell/PowerShell/releases)
- **MKVToolNix** - [Download](https://mkvtoolnix.download/)
  - Uses: `mkvmerge.exe`, `mkvextract.exe`, `mkvpropedit.exe`

### Optional

- **Sonarr** - For TV show management with proper naming
- **Radarr** - For movie management with proper naming
- **MCEBuddy** - For automated video processing

## Installation

1. **Install Prerequisites**
   ```powershell
   # Install PowerShell 7 (if not already installed)
   winget install Microsoft.PowerShell
   
   # Install MKVToolNix (if not already installed)
   winget install MKVToolNix.MKVToolNix
   ```

2. **Download the Script**
   ```powershell
   # Create a directory for the script
   New-Item -ItemType Directory -Path "C:\Scripts" -Force
   
   # Download the script (or copy manually)
   Invoke-WebRequest -Uri "https://raw.githubusercontent.com/YOUR_USERNAME/mkv-media-id-tagger/main/Add-MediaIdTags.ps1" -OutFile "C:\Scripts\Add-MediaIdTags.ps1"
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

## Sonarr / Radarr Configuration

For the filename fallback to work, configure your *arr apps to include media IDs in filenames.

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
│  1. READ METADATA                                            │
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
│  4. WRITE STANDARDIZED TAGS                                  │
│     └── mkvpropedit --tags global:tags.xml                  │
│         ├── IMDBID=tt0407362                                │
│         ├── TMDBID=1972                                     │
│         └── TVDBID=73545                                    │
│                                                              │
└─────────────────────────────────────────────────────────────┘
```

## Supported ID Formats

### In Metadata

| Format | Example |
|--------|---------|
| `IMDB: tt0407362` | Standard IMDB format |
| `TMDB: tv/1972` | TMDB with type prefix |
| `TMDB: 1972` | TMDB without prefix |
| `TVDB: 73545` | Standard TVDB format |

### In Filenames

| Format | Example |
|--------|---------|
| `{IMDBID=tt0407362}` | Sonarr/Radarr format |
| `{TMDBID=1972}` | Sonarr/Radarr format |
| `{TVDBID=73545}` | Sonarr/Radarr format |
| `{imdb-tt0407362}` | Alternative format |
| `{tmdb-1972}` | Alternative format |
| `{tvdb-73545}` | Alternative format |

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
