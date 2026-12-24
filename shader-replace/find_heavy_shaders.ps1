<#
.SYNOPSIS
    Analyze shader logs to identify heavy passes for replacement.

.DESCRIPTION
    This script parses the layer's trace logs (RUST_LOG=larp_gpu=trace) to find
    the most frequently bound and potentially expensive shaders by hash.

.USAGE
    # First, run the game with tracing:
    $env:RUST_LOG = "larp_gpu=trace"
    .\vodka-rdna-win64\play.ps1 2>&1 | Tee-Object -FilePath shader_trace.log
    
    # Then analyze:
    .\find_heavy_shaders.ps1 -LogFile shader_trace.log
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$LogFile,
    
    [int]$TopN = 20,
    [switch]$IncludePipelineBinds
)

if (-not (Test-Path $LogFile)) {
    Write-Error "Log file not found: $LogFile"
    exit 1
}

Write-Host "Analyzing: $LogFile" -ForegroundColor Cyan

$content = Get-Content $LogFile -Raw

# Pattern 1: Pipeline first bind (shows shader hashes)
$bindPattern = 'pipeline: first bind stage=(\w+) size=(\d+) hash=([a-f0-9]{16})'
$bindMatches = [regex]::Matches($content, $bindPattern)

$shaderStats = @{}

foreach ($match in $bindMatches) {
    $stage = $match.Groups[1].Value
    $size = [int]$match.Groups[2].Value
    $hash = $match.Groups[3].Value
    
    $key = "$hash.$stage"
    if (-not $shaderStats.ContainsKey($key)) {
        $shaderStats[$key] = @{
            Hash = $hash
            Stage = $stage
            Size = $size
            BindCount = 0
            TotalSize = 0
        }
    }
    $shaderStats[$key].BindCount++
    $shaderStats[$key].TotalSize += $size
}

# Pattern 2: Shader translation (shows which shaders are heavy)
$translatePattern = 'shader: translated stage=(\w+) hash=([a-f0-9]{16}) user_data=(\d+) samplers=(\d+)'
$translateMatches = [regex]::Matches($content, $translatePattern)

foreach ($match in $translateMatches) {
    $stage = $match.Groups[1].Value
    $hash = $match.Groups[2].Value
    $userData = [int]$match.Groups[3].Value
    $samplers = [int]$match.Groups[4].Value
    
    $key = "$hash.$stage"
    if ($shaderStats.ContainsKey($key)) {
        $shaderStats[$key].UserData = $userData
        $shaderStats[$key].Samplers = $samplers
    }
}

# Pattern 3: Draw calls per pipeline (if diagnostics enabled)
$drawPattern = 'DROPPED|draw|dispatch.*hash=([a-f0-9]{16})'
# This is harder to parse without structured logging

# Output results
Write-Host "`nTop $TopN shaders by bind count:" -ForegroundColor Green
$shaderStats.Values | Sort-Object BindCount -Descending | Select-Object -First $TopN | ForEach-Object {
    $indicator = ""
    if ($_.Stage -eq "compute" -and $_.Size -gt 5000) { $indicator = " [HEAVY COMPUTE]" }
    elseif ($_.Stage -eq "pixel" -and $_.Size -gt 3000) { $indicator = " [HEAVY PIXEL]" }
    Write-Host ("  {0}.{1}  binds={2,4} size={3,6} udata={4,3} samps={5,2}{6}" -f 
        $_.Hash, $_.Stage, $_.BindCount, $_.Size, $_.UserData, $_.Samplers, $indicator)
}

# Categorize by likely pass type
Write-Host "`nLikely Heavy Pass Candidates:" -ForegroundColor Green

# Volumetric fog: large compute shaders, many binds
$fogCandidates = $shaderStats.Values | Where-Object { 
    $_.Stage -eq "compute" -and $_.Size -gt 8000 -and $_.BindCount -gt 5 
} | Sort-Object BindCount -Descending | Select-Object -First 5

if ($fogCandidates) {
    Write-Host "`n  Volumetric Fog (large compute, frequent):" -ForegroundColor Yellow
    $fogCandidates | ForEach-Object {
        Write-Host ("    {0}.compute  binds={1} size={2}" -f $_.Hash, $_.BindCount, $_.Size)
    }
}

# Raindrop: pixel shaders with many samplers/texture reads
$rainCandidates = $shaderStats.Values | Where-Object { 
    $_.Stage -eq "pixel" -and $_.Samplers -ge 4 -and $_.BindCount -gt 10
} | Sort-Object BindCount -Descending | Select-Object -First 5

if ($rainCandidates) {
    Write-Host "`n  Raindrop/Screen-Space (pixel, many samplers):" -ForegroundColor Yellow
    $rainCandidates | ForEach-Object {
        Write-Host ("    {0}.pixel  binds={1} samplers={2}" -f $_.Hash, $_.BindCount, $_.Samplers)
    }
}

# Contact shadows: compute shaders with moderate size, high bind count
$shadowCandidates = $shaderStats.Values | Where-Object { 
    $_.Stage -eq "compute" -and $_.Size -gt 3000 -and $_.Size -lt 15000 -and $_.BindCount -gt 10
} | Sort-Object BindCount -Descending | Select-Object -First 5

if ($shadowCandidates) {
    Write-Host "`n  Contact Shadows (compute, medium size, frequent):" -ForegroundColor Yellow
    $shadowCandidates | ForEach-Object {
        Write-Host ("    {0}.compute  binds={1} size={2}" -f $_.Hash, $_.BindCount, $_.Size)
    }
}

# Output hash list for compile_shaders.ps1
Write-Host "`nEnvironment variables for compile_shaders.ps1:" -ForegroundColor Cyan
if ($fogCandidates) {
    Write-Host "`$env:FOG_HASH = '$($fogCandidates[0].Hash)'"
}
if ($rainCandidates) {
    Write-Host "`$env:RAIN_HASH = '$($rainCandidates[0].Hash)'"
}
if ($shadowCandidates) {
    Write-Host "`$env:SHADOW_HASH = '$($shadowCandidates[0].Hash)'"
}

# Save candidate hashes to file for reference
$outFile = Join-Path (Split-Path $LogFile) "heavy_shader_candidates.txt"
$results = @()
$results += "# Heavy Shader Candidates - $(Get-Date)"
$results += ""
$results += "## Volumetric Fog"
$fogCandidates | ForEach-Object { $results += "$($_.Hash).compute  # binds=$($_.BindCount) size=$($_.Size)" }
$results += ""
$results += "## Raindrop/Screen-Space"
$rainCandidates | ForEach-Object { $results += "$($_.Hash).pixel  # binds=$($_.BindCount) samplers=$($_.Samplers)" }
$results += ""
$results += "## Contact Shadows"
$shadowCandidates | ForEach-Object { $results += "$($_.Hash).compute  # binds=$($_.BindCount) size=$($_.Size)" }
$results | Set-Content $outFile
Write-Host "`nSaved candidates to: $outFile" -ForegroundColor Green