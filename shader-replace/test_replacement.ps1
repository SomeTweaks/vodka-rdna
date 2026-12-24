<#
.SYNOPSIS
    Test shader replacement system with a dummy shader.

.DESCRIPTION
    This script creates a minimal test to verify the shader replacement
    loading mechanism works correctly.

.USAGE
    .\test_replacement.ps1
#>

param(
    [string]$DxcPath = $env:DXC_PATH
)

# Find dxc.exe
if (-not $DxcPath) {
    $sdkPaths = @(
        "C:\Program Files (x86)\Windows Kits\10\bin\*\x64\dxc.exe",
        "C:\Program Files\Windows Kits\10\bin\*\x64\dxc.exe"
    )
    foreach ($pattern in $sdkPaths) {
        $found = Resolve-Path $pattern -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { $DxcPath = $found.Path; break }
    }
}

if (-not $DxcPath -or -not (Test-Path $DxcPath)) {
    Write-Error "dxc.exe not found. Install Windows SDK or set DXC_PATH."
    exit 1
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Set-Location $scriptDir

# Create a minimal test compute shader
$testShader = @"
// Minimal test compute shader
RWTexture2D<float4> g_Output : register(u0, space0);
[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint2 dims;
    g_Output.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y) return;
    g_Output[DTid.xy] = float4(1.0, 0.0, 0.0, 1.0); // Red = replacement active
}
"@

$testHash = "deadbeefcafebabe"  # 16-char test hash
$testHlsl = "$scriptDir\test_$testHash.hlsl"
$testDxil = "$scriptDir\$testHash.compute.dxil"

$testShader | Set-Content $testHlsl -Encoding UTF8

Write-Host "Compiling test shader..." -ForegroundColor Cyan
$args = "-T cs_6_5 -E main $testHlsl -Fo $testDxil -O3 -Qstrip_reflect -Qstrip_debug"
$result = & $DxcPath $args

if ($LASTEXITCODE -ne 0) {
    Write-Error "Test shader compilation failed"
    Remove-Item $testHlsl -ErrorAction SilentlyContinue
    exit 1
}

Write-Host "Test shader compiled: $testDxil" -ForegroundColor Green
Write-Host "Test hash: $testHash" -ForegroundColor Yellow
Write-Host ""
Write-Host "To test replacement loading:" -ForegroundColor Cyan
Write-Host "  1. Copy $testDxil to shader-replace folder"
Write-Host "  2. Set LARP_SHADER_REPLACE to this folder"
Write-Host "  3. Run game with RUST_LOG=larp_gpu=info"
Write-Host "  4. Look for: 'shader replaced hash=$testHash stage=compute'"
Write-Host ""
Write-Host "Note: The game must actually use a shader with hash $testHash for this to trigger."
Write-Host "      This is just a compilation test."