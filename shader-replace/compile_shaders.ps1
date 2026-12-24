<# 
.SYNOPSIS
    Compile HLSL shader templates to DXIL bytecode for shader replacement.

.DESCRIPTION
    This script compiles the HLSL templates in this folder to DXIL (.dxil) files
    using dxc.exe from the Windows SDK. The output files must be named with the
    target shader's 16-character BLAKE3 hash.

.PREREQUISITES
    - Windows SDK installed (provides dxc.exe)
    - dxc.exe in PATH or set DXC_PATH environment variable

.USAGE
    # Set the target shader hashes (get from LARP_SHADER_SAVE dumps or logs)
    $env:FOG_HASH = "a1b2c3d4e5f67890"
    $env:RAIN_HASH = "b2c3d4e5f6789012"
    $env:SHADOW_HASH = "c3d4e5f678901234"
    
    .\compile_shaders.ps1

.OUTPUTS
    <hash>.compute.dxil or <hash>.pixel.dxil files ready for LARP_SHADER_REPLACE
#>

param(
    [string]$DxcPath = $env:DXC_PATH,
    [string]$FogHash = $env:FOG_HASH,
    [string]$RainHash = $env:RAIN_HASH,
    [string]$ShadowHash = $env:SHADOW_HASH
)

# Find dxc.exe
if (-not $DxcPath) {
    $sdkPaths = @(
        "C:\Program Files (x86)\Windows Kits\10\bin\*\x64\dxc.exe",
        "C:\Program Files\Windows Kits\10\bin\*\x64\dxc.exe",
        "$env:WindowsSdkDir\bin\*\x64\dxc.exe"
    )
    foreach ($pattern in $sdkPaths) {
        $found = Resolve-Path $pattern -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) {
            $DxcPath = $found.Path
            break
        }
    }
}

if (-not $DxcPath -or -not (Test-Path $DxcPath)) {
    Write-Error "dxc.exe not found. Install Windows SDK or set DXC_PATH environment variable."
    exit 1
}

Write-Host "Using dxc.exe: $DxcPath" -ForegroundColor Green

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Set-Location $scriptDir

# Compile function
function Compile-Shader {
    param(
        [string]$SourceFile,
        [string]$TargetProfile,
        [string]$EntryPoint,
        [string]$OutputFile
    )
    
    if (-not (Test-Path $SourceFile)) {
        Write-Warning "Source not found: $SourceFile"
        return $false
    }
    
    $args = @(
        "-T", $TargetProfile,
        "-E", $EntryPoint,
        $SourceFile,
        "-Fo", $OutputFile,
        "-O3",                    # Optimize
        "-WX",                    # Warnings as errors
        "-Qstrip_reflect",        # Strip reflection data (smaller)
        "-Qstrip_debug"           # Strip debug info
    )
    
    Write-Host "Compiling $SourceFile -> $OutputFile" -ForegroundColor Cyan
    $result = & $DxcPath @args
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Compilation failed for $SourceFile"
        return $false
    }
    Write-Host "  Success!" -ForegroundColor Green
    return $true
}

$success = $true

# Volumetric Fog (compute shader)
if ($FogHash) {
    $success &= Compile-Shader "volumetric_fog_passthrough.hlsl" "cs_6_5" "main" "$FogHash.compute.dxil"
} else {
    Write-Warning "FOG_HASH not set - skipping volumetric fog compilation"
    Write-Host "  Set with: `$env:FOG_HASH = 'your16charhash'" -ForegroundColor Yellow
}

# Raindrop (compute shader - could also be pixel)
if ($RainHash) {
    $success &= Compile-Shader "raindrop_early_exit.hlsl" "cs_6_5" "main" "$RainHash.compute.dxil"
    # Also compile pixel variant in case the target is a pixel shader
    $success &= Compile-Shader "raindrop_early_exit.hlsl" "ps_6_5" "main" "$RainHash.pixel.dxil"
} else {
    Write-Warning "RAIN_HASH not set - skipping raindrop compilation"
    Write-Host "  Set with: `$env:RAIN_HASH = 'your16charhash'" -ForegroundColor Yellow
}

# Contact Shadow (compute shader)
if ($ShadowHash) {
    $success &= Compile-Shader "contact_shadow_simple.hlsl" "cs_6_5" "main" "$ShadowHash.compute.dxil"
} else {
    Write-Warning "SHADOW_HASH not set - skipping contact shadow compilation"
    Write-Host "  Set with: `$env:SHADOW_HASH = 'your16charhash'" -ForegroundColor Yellow
}

if ($success) {
    Write-Host "`nAll compilations succeeded!" -ForegroundColor Green
    Write-Host "Place the .dxil files in the shader-replace folder and set LARP_SHADER_REPLACE" -ForegroundColor Cyan
} else {
    Write-Error "`nSome compilations failed."
    exit 1
}