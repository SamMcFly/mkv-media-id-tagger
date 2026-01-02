<#
.SYNOPSIS
    Reads IMDB, TMDB, and TVDB IDs from media files and adds them as standardized tags.

.DESCRIPTION
    This script extracts media database IDs from existing file metadata or filenames
    and writes them in a format MCEBuddy understands:
    - MKV files: Writes tags directly using mkvpropedit
    - Other formats: Creates NFO sidecar file

.PARAMETER InputFile
    Path to the media file to process.

.PARAMETER MkvToolNixPath
    Path to MKVToolNix installation folder. Defaults to auto-detection.

.PARAMETER WhatIf
    Show what would be done without making changes.

.EXAMPLE
    .\Add-MediaIdTags.ps1 -InputFile "D:\TV\Battlestar Galactica (2003)\S01E01.mkv"

.EXAMPLE
    .\Add-MediaIdTags.ps1 -InputFile "D:\Movies\The Matrix (1999).mp4"

.EXAMPLE
    Get-ChildItem "D:\TV\*" -Include *.mkv,*.mp4,*.avi -Recurse | .\Add-MediaIdTags.ps1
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
    $mkvMergeExe = $null
    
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
        $merge = Join-Path $path "mkvmerge.exe"
        
        if ((Test-Path $propedit) -and (Test-Path $extract)) {
            $mkvPropeditExe = $propedit
            $mkvExtractExe = $extract
            if (Test-Path $merge) {
                $mkvMergeExe = $merge
            }
            break
        }
    }

    if (-not $mkvPropeditExe) {
        Write-Warning "MKVToolNix not found. MKV tagging will not be available."
        Write-Warning "NFO sidecar files will still be created for non-MKV files."
    }
    else {
        Write-Host "Using MKVToolNix from: $(Split-Path $mkvPropeditExe -Parent)" -ForegroundColor Cyan
    }
}

process {
    if (-not (Test-Path -LiteralPath $InputFile)) {
        Write-Warning "File not found: $InputFile"
        return
    }

    $fileName = Split-Path $InputFile -Leaf
    $fileExtension = [System.IO.Path]::GetExtension($InputFile).ToLower()
    $isMkv = $fileExtension -eq ".mkv"
    
    Write-Host "`n========================================" -ForegroundColor DarkGray
    Write-Host "Processing: $fileName" -ForegroundColor Yellow
    Write-Host "========================================" -ForegroundColor DarkGray

    # Collect all metadata from multiple sources
    $metadataText = ""

    # Method 1: mkvmerge -J (JSON output - for MKV files)
    if ($isMkv -and $mkvMergeExe) {
        Write-Host "  Reading metadata with mkvmerge..." -ForegroundColor Gray
        try {
            $jsonOutput = & $mkvMergeExe -J "$InputFile" 2>&1 | Out-String
            $metadataText += $jsonOutput
        }
        catch {
            Write-Warning "  mkvmerge failed: $_"
        }
    }

    # Method 2: mkvextract tags (for MKV files)
    if ($isMkv -and $mkvExtractExe) {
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
        catch {
            Write-Warning "  mkvextract failed: $_"
        }
        finally {
            if (Test-Path $tempTagsFile) {
                Remove-Item $tempTagsFile -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # Define what we're looking for
    $idsToFind = @{
        "IMDB" = @{
            Patterns = @(
                'IMDB\s*[:=]\s*(tt\d+)',
                'IMDBID\s*[:=]\s*(tt\d+)',
                'IMDB_ID\s*[:=]\s*(tt\d+)',
                '\{imdb-(tt\d+)\}',
                '<String>(tt\d+)</String>'
            )
            TagName = "IMDBID"
            Found = $null
        }
        "TMDB" = @{
            Patterns = @(
                'TMDB\s*[:=]\s*(?:tv/|movie/)?(\d+)',
                'TMDBID\s*[:=]\s*(?:tv/|movie/)?(\d+)',
                'TMDB_ID\s*[:=]\s*(?:tv/|movie/)?(\d+)',
                '\{tmdb-(\d+)\}',
                '<Name>TMDB</Name>\s*<String>(?:tv/|movie/)?(\d+)</String>'
            )
            TagName = "TMDBID"
            Found = $null
        }
        "TVDB" = @{
            Patterns = @(
                'TVDB\s*[:=]\s*(\d+)',
                'TVDBID\s*[:=]\s*(\d+)',
                'TVDB_ID\s*[:=]\s*(\d+)',
                '\{tvdb-(\d+)\}',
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
    $missingIds = $idsToFind.GetEnumerator() | Where-Object { -not $_.Value.Found }
    
    if ($missingIds) {
        Write-Host "  Checking filename for missing IDs..." -ForegroundColor Gray
        
        # Also check parent folder name (for series folder structure)
        $parentFolder = Split-Path (Split-Path $InputFile -Parent) -Leaf
        $searchText = "$fileName $parentFolder"
        
        # Filename patterns for each ID type
        $filenamePatterns = @{
            "IMDB" = @(
                '\{IMDBID[=:]?(tt\d+)\}',
                '\{imdb[=:-](tt\d+)\}',
                '\bIMDBID[=:](tt\d+)\b',
                '\(tt(\d{7,})\)'
            )
            "TMDB" = @(
                '\{TMDBID[=:]?(\d+)\}',
                '\{tmdb[=:-](\d+)\}',
                '\bTMDBID[=:](\d+)\b'
            )
            "TVDB" = @(
                '\{TVDBID[=:]?(\d+)\}',
                '\{tvdb[=:-](\d+)\}',
                '\bTVDBID[=:](\d+)\b'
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

    # Determine output method based on file type
    if ($isMkv -and $mkvPropeditExe) {
        # MKV: Write tags directly to file using mkvpropedit
        Write-Host "  MKV file - writing tags to file" -ForegroundColor Cyan
        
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
            
            if ($PSCmdlet.ShouldProcess($InputFile, "Add MKV tags: $tagSummary")) {
                Write-Host "  Adding tags: $tagSummary" -ForegroundColor Cyan
                
                $result = & $mkvPropeditExe "$InputFile" --tags "global:$tempXmlFile" 2>&1
                
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "  Successfully added MKV tags!" -ForegroundColor Green
                }
                else {
                    Write-Warning "  Failed to add MKV tags: $result"
                }
            }
        }
        finally {
            if (Test-Path $tempXmlFile) {
                Remove-Item $tempXmlFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
    else {
        # Non-MKV (or MKVToolNix not available): Create NFO sidecar file for MCEBuddy
        if (-not $isMkv) {
            Write-Host "  Non-MKV file ($fileExtension) - creating NFO sidecar" -ForegroundColor Cyan
        }
        else {
            Write-Host "  MKVToolNix not available - creating NFO sidecar" -ForegroundColor Cyan
        }
        
        $nfoPath = [System.IO.Path]::ChangeExtension($InputFile, ".nfo")
        
        # Get IDs
        $imdbId = ($foundIds | Where-Object { $_.Key -eq "IMDB" }).Value.Found
        $tmdbId = ($foundIds | Where-Object { $_.Key -eq "TMDB" }).Value.Found
        $tvdbId = ($foundIds | Where-Object { $_.Key -eq "TVDB" }).Value.Found
        
        # Determine if this is a movie or TV show based on TVDB presence
        $isTV = $null -ne $tvdbId
        
        # Determine default ID (prefer TVDB for TV, TMDB for movies, fall back to IMDB)
        $defaultType = $null
        if ($isTV -and $tvdbId) { $defaultType = "tvdb" }
        elseif ($tmdbId) { $defaultType = "tmdb" }
        elseif ($imdbId) { $defaultType = "imdb" }
        
        # Build NFO content (Kodi-compatible uniqueid format)
        $nfoLines = @('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        
        if ($isTV) {
            $nfoLines += '<episodedetails>'
        }
        else {
            $nfoLines += '<movie>'
        }
        
        # Add uniqueid entries
        if ($tvdbId) {
            $default = if ($defaultType -eq "tvdb") { ' default="true"' } else { '' }
            $nfoLines += "  <uniqueid type=`"tvdb`"$default>$tvdbId</uniqueid>"
        }
        if ($tmdbId) {
            $default = if ($defaultType -eq "tmdb") { ' default="true"' } else { '' }
            $nfoLines += "  <uniqueid type=`"tmdb`"$default>$tmdbId</uniqueid>"
        }
        if ($imdbId) {
            $default = if ($defaultType -eq "imdb") { ' default="true"' } else { '' }
            $nfoLines += "  <uniqueid type=`"imdb`"$default>$imdbId</uniqueid>"
        }
        
        if ($isTV) {
            $nfoLines += '</episodedetails>'
        }
        else {
            $nfoLines += '</movie>'
        }
        
        $nfoContent = $nfoLines -join "`r`n"
        
        $tagSummary = ($foundIds | ForEach-Object { "$($_.Value.TagName)=$($_.Value.Found)" }) -join ", "
        
        if ($PSCmdlet.ShouldProcess($nfoPath, "Create NFO with: $tagSummary")) {
            Write-Host "  Creating NFO: $tagSummary" -ForegroundColor Cyan
            
            try {
                $nfoContent | Out-File -FilePath $nfoPath -Encoding UTF8 -Force
                Write-Host "  Successfully created NFO: $(Split-Path $nfoPath -Leaf)" -ForegroundColor Green
            }
            catch {
                Write-Warning "  Failed to create NFO: $_"
            }
        }
    }
}

end {
    Write-Host "`n========================================" -ForegroundColor DarkGray
    Write-Host "Done!" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor DarkGray
}
