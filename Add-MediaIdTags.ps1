<#
.SYNOPSIS
    Reads IMDB, TMDB, and TVDB IDs from MKV metadata and adds them as standardized tags.

.DESCRIPTION
    This script extracts media database IDs from existing MKV metadata and adds/updates
    them as standardized tags (IMDB_ID, TMDB_ID, TVDB_ID) using mkvpropedit.

.PARAMETER InputFile
    Path to the MKV file to process.

.PARAMETER MkvToolNixPath
    Path to MKVToolNix installation folder. Defaults to auto-detection.

.PARAMETER WhatIf
    Show what would be done without making changes.

.EXAMPLE
    .\Add-MediaIdTags.ps1 -InputFile "D:\TV\Battlestar Galactica (2003)\S01E01.mkv"

.EXAMPLE
    Get-ChildItem "D:\TV\*.mkv" -Recurse | .\Add-MediaIdTags.ps1

.EXAMPLE
    # Process all MKV files in a folder
    Get-ChildItem "D:\Movies\*.mkv" | ForEach-Object { .\Add-MediaIdTags.ps1 -InputFile $_.FullName }
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
    [Alias("FullName", "Path")]
    [string]$InputFile,

    [Parameter(Mandatory = $false)]
    [string]$MkvToolNixPath = ""
)

begin {
    # Find MKVToolNix
    $mkvPropeditExe = $null
    $mkvExtractExe = $null
    
    # Build search paths, handling null values safely
    $mkvCommand = Get-Command "mkvpropedit.exe" -ErrorAction SilentlyContinue
    $mkvCommandPath = if ($mkvCommand -and $mkvCommand.Source) { Split-Path $mkvCommand.Source -Parent } else { $null }
    
    $searchPaths = @(
        $MkvToolNixPath,
        "C:\Program Files\MKVToolNix",
        "C:\Program Files (x86)\MKVToolNix",
        $mkvCommandPath
    ) | Where-Object { $_ -and ($_ -ne "") }

    foreach ($path in $searchPaths) {
        $propedit = Join-Path $path "mkvpropedit.exe"
        $extract = Join-Path $path "mkvextract.exe"
        
        if ((Test-Path $propedit) -and (Test-Path $extract)) {
            $mkvPropeditExe = $propedit
            $mkvExtractExe = $extract
            break
        }
    }

    if (-not $mkvPropeditExe) {
        throw "MKVToolNix not found. Please install it or specify -MkvToolNixPath."
    }

    Write-Host "Using MKVToolNix from: $(Split-Path $mkvPropeditExe -Parent)" -ForegroundColor Cyan
    
    # Get mkvmerge path (same directory as mkvpropedit)
    $mkvMergeExe = Join-Path (Split-Path $mkvPropeditExe -Parent) "mkvmerge.exe"
    if (-not (Test-Path $mkvMergeExe)) {
        Write-Warning "mkvmerge not found - will use mkvextract only"
        $mkvMergeExe = $null
    }
}

process {
    if (-not (Test-Path -LiteralPath $InputFile)) {
        Write-Warning "File not found: $InputFile"
        return
    }

    $fileName = Split-Path $InputFile -Leaf
    Write-Host "`n========================================" -ForegroundColor DarkGray
    Write-Host "Processing: $fileName" -ForegroundColor Yellow
    Write-Host "========================================" -ForegroundColor DarkGray

    # Collect all metadata from multiple sources
    $metadataText = ""

    # Method 1: mkvmerge -J (JSON output - very reliable, no hanging)
    if ($mkvMergeExe) {
        Write-Host "  Reading metadata with mkvmerge..." -ForegroundColor Gray
        try {
            $jsonOutput = & $mkvMergeExe -J "$InputFile" 2>&1 | Out-String
            $metadataText += $jsonOutput
        }
        catch {
            Write-Warning "  mkvmerge failed: $_"
        }
    }

    # Method 2: mkvextract tags
    Write-Host "  Reading metadata with mkvextract..." -ForegroundColor Gray
    $tempTagsFile = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.xml'
    try {
        $null = & $mkvExtractExe "$InputFile" tags "$tempTagsFile" 2>&1
        if (Test-Path $tempTagsFile) {
            $tagsContent = Get-Content $tempTagsFile -Raw -ErrorAction SilentlyContinue
            if ($tagsContent) {
                $metadataText += "`n" + $tagsContent
            }
        }
    }
    finally {
        if (Test-Path $tempTagsFile) {
            Remove-Item $tempTagsFile -Force -ErrorAction SilentlyContinue
        }
    }

    # Define what we're looking for
    $idsToFind = @{
        "IMDB" = @{
            Patterns = @(
                'IMDB\s*[:=]\s*(tt\d+)',              # IMDB: tt0407362
                'IMDBID\s*[:=]\s*(tt\d+)',            # IMDBID: tt0407362
                'IMDB_ID\s*[:=]\s*(tt\d+)',           # IMDB_ID: tt0407362
                '\{imdb-(tt\d+)\}',                   # {imdb-tt0407362}
                '<String>(tt\d+)</String>'            # XML tag
            )
            TagName = "IMDBID"
            Found = $null
        }
        "TMDB" = @{
            Patterns = @(
                'TMDB\s*[:=]\s*(?:tv/|movie/)?(\d+)', # TMDB: tv/1972 or TMDB: 1972
                'TMDBID\s*[:=]\s*(?:tv/|movie/)?(\d+)',
                'TMDB_ID\s*[:=]\s*(?:tv/|movie/)?(\d+)',
                '\{tmdb-(\d+)\}',                     # {tmdb-1972}
                '<Name>TMDB</Name>\s*<String>(?:tv/|movie/)?(\d+)</String>'
            )
            TagName = "TMDBID"
            Found = $null
        }
        "TVDB" = @{
            Patterns = @(
                'TVDB\s*[:=]\s*(\d+)',                # TVDB: 73545
                'TVDBID\s*[:=]\s*(\d+)',              # TVDBID: 73545
                'TVDB_ID\s*[:=]\s*(\d+)',             # TVDB_ID: 73545
                '\{tvdb-(\d+)\}',                     # {tvdb-73545}
                '<Name>TVDB</Name>\s*<String>(\d+)</String>'
            )
            TagName = "TVDBID"
            Found = $null
        }
    }

    # Search for each ID type in metadata
    foreach ($idType in $idsToFind.Keys) {
        foreach ($pattern in $idsToFind[$idType].Patterns) {
            if ($metadataText -match $pattern) {
                $idsToFind[$idType].Found = $Matches[1]
                Write-Host "  Found $idType in metadata: $($idsToFind[$idType].Found)" -ForegroundColor Green
                break
            }
        }
    }

    # Fallback: Parse filename for IDs not found in metadata
    # Pattern: {Series Title} {TMDBID=1234} {IMDBID=tt1234567} {TVDBID=12345} - S01E01 - {Episode Title}
    $missingIds = $idsToFind.GetEnumerator() | Where-Object { -not $_.Value.Found }
    
    if ($missingIds) {
        Write-Host "  Checking filename for missing IDs..." -ForegroundColor Gray
        
        # Also check parent folder name (for series folder structure)
        $parentFolder = Split-Path (Split-Path $InputFile -Parent) -Leaf
        $searchText = "$fileName $parentFolder"
        
        # Filename patterns for each ID type
        $filenamePatterns = @{
            "IMDB" = @(
                '\{IMDBID[=:]?(tt\d+)\}',           # {IMDBID=tt0407362} or {IMDBID:tt0407362}
                '\{imdb[=:-](tt\d+)\}',              # {imdb-tt0407362}
                '\bIMDBID[=:](tt\d+)\b',             # IMDBID=tt0407362
                '\(tt(\d{7,})\)'                     # (tt0407362) - bare IMDB in parens
            )
            "TMDB" = @(
                '\{TMDBID[=:]?(\d+)\}',              # {TMDBID=1972} or {TMDBID:1972}
                '\{tmdb[=:-](\d+)\}',                # {tmdb-1972}
                '\bTMDBID[=:](\d+)\b'                # TMDBID=1972
            )
            "TVDB" = @(
                '\{TVDBID[=:]?(\d+)\}',              # {TVDBID=73545} or {TVDBID:73545}
                '\{tvdb[=:-](\d+)\}',                # {tvdb-73545}
                '\bTVDBID[=:](\d+)\b'                # TVDBID=73545
            )
        }
        
        foreach ($id in $missingIds) {
            $idType = $id.Key
            if ($filenamePatterns.ContainsKey($idType)) {
                foreach ($pattern in $filenamePatterns[$idType]) {
                    if ($searchText -match $pattern) {
                        $value = $Matches[1]
                        # Add 'tt' prefix for IMDB if captured without it
                        if ($idType -eq "IMDB" -and $value -notmatch '^tt') {
                            $value = "tt$value"
                        }
                        $idsToFind[$idType].Found = $value
                        Write-Host "  Found $idType in filename: $value" -ForegroundColor Yellow
                        break
                    }
                }
            }
        }
    }

    # Report any still missing
    foreach ($idType in $idsToFind.Keys) {
        if (-not $idsToFind[$idType].Found) {
            Write-Host "  $idType`: Not found" -ForegroundColor DarkGray
        }
    }

    # Check if any IDs were found
    $foundIds = $idsToFind.GetEnumerator() | Where-Object { $_.Value.Found }
    
    if (-not $foundIds) {
        Write-Warning "  No media IDs found in metadata or filename for: $fileName"
        return
    }

    # Build tags XML with all found IDs
    $tagsXmlContent = @"
<?xml version="1.0" encoding="UTF-8"?>
<Tags>
  <Tag>
    <Targets>
      <TargetTypeValue>70</TargetTypeValue>
    </Targets>
"@

    foreach ($id in $foundIds) {
        $tagsXmlContent += @"

    <Simple>
      <Name>$($id.Value.TagName)</Name>
      <String>$($id.Value.Found)</String>
    </Simple>
"@
    }

    $tagsXmlContent += @"

  </Tag>
</Tags>
"@

    # Write tags to file
    $tempXmlFile = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.xml'
    
    try {
        $tagsXmlContent | Out-File -FilePath $tempXmlFile -Encoding UTF8

        $tagSummary = ($foundIds | ForEach-Object { "$($_.Value.TagName)=$($_.Value.Found)" }) -join ", "
        
        if ($PSCmdlet.ShouldProcess($InputFile, "Add tags: $tagSummary")) {
            Write-Host "  Adding tags: $tagSummary" -ForegroundColor Cyan
            
            $result = & $mkvPropeditExe "$InputFile" --tags "global:$tempXmlFile" 2>&1
            
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  Successfully added tags!" -ForegroundColor Green
            }
            else {
                Write-Warning "  Failed to add tags: $result"
            }
        }
    }
    finally {
        if (Test-Path $tempXmlFile) {
            Remove-Item $tempXmlFile -Force -ErrorAction SilentlyContinue
        }
    }
}

end {
    Write-Host "`n========================================" -ForegroundColor DarkGray
    Write-Host "Done!" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor DarkGray
}
