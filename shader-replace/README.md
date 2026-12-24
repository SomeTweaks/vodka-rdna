# Shader Replacement for Heavy Passes

This folder contains custom DXIL shaders that replace expensive game shaders at runtime.
The replacement system matches shaders by their **16-character BLAKE3 hash** (as logged by the layer).

## How to Identify Target Shader Hashes

### Method 1: Runtime Dump (Recommended)
Set the `LARP_SHADER_SAVE` environment variable to a directory path before running the game:

```powershell
$env:LARP_SHADER_SAVE = "F:\shader-dumps"
.\vodka-rdna-win64\play.ps1
```

This will dump:
- `<hash>.<stage>.cdxil` - Original console shader container
- `<hash>.<stage>.dxil` - Translated host DXIL

### Method 2: Enable Debug Logging
Set `RUST_LOG=larp_gpu=trace` to log every pipeline bind with shader hashes:

```powershell
$env:RUST_LOG = "larp_gpu=trace"
.\vodka-rdna-win64\play.ps1 2>&1 | Tee-Object -FilePath shader-hashes.log
```

Look for lines like:
```
pipeline: first bind stage=pixel size=12345 hash=a1b2c3d4e5f67890
```

### Method 3: In-Game Perf Panel (F9)
The F9 perf panel shows active shader hashes for heavy draws.

## Heavy Pass Categories to Target

Based on profiling, these are the most expensive passes for RDNA 3.5 (860M):

| Pass Type | Typical Stage | Indicators |
|-----------|--------------|------------|
| Night/rain volumetric fog | compute | Large thread groups, ray marching loops |
| Raindrop screen-space | pixel/compute | Screen-space reflections, distortion |
| Contact shadows | compute | Cascaded shadow maps, PCF filtering |

## Creating Replacement Shaders

### File Naming Convention
```
<16-char-hash>.<stage>.dxil     # Compiled DXIL bytecode
<16-char-hash>.<stage>.views    # Optional: structure view declarations
```

### Stage Names
- `vertex`
- `pixel` 
- `compute`
- `mesh`

### Passthrough/Early-Exit Template

See `passthrough_template.hlsl` for a minimal compute shader that:
- Binds the same resources as the original
- Returns immediately (early exit)
- Or copies input to output (passthrough)

### Compiling HLSL to DXIL

```powershell
# Using dxc.exe (Windows SDK)
# Note: Wave size is determined at RUNTIME by the host GPU, not at compile time.
# The layer sets wave size via LARP_HOST_WAVE env var (32 or 64).
dxc.exe -T cs_6_5 -E main passthrough.hlsl -Fo <hash>.compute.dxil
```

Or use the layer's offline translator (which respects LARP_HOST_WAVE):
```powershell
$env:LARP_HOST_WAVE = "32"  # Force Wave32 for lower register pressure
cargo run --release -p larp -- translate --pipelines F:\path\to\game\shaders
```

### Wave32 vs Wave64 on RDNA 3.5 (860M)

| Setting | Wave Size | VGPR Pressure | Best For |
|---------|-----------|---------------|----------|
| `LARP_HOST_WAVE=64` (default on AMD) | 64 | Higher | Shaders with cross-lane ops |
| `LARP_HOST_WAVE=32` | 32 | **Lower** | **Recommended for 860M** - better occupancy |

The replacement shaders' DXIL is used as-is. The host pipeline creation will use the wave size set by `LARP_HOST_WAVE` (or auto-detected). For 860M, **use `LARP_HOST_WAVE=32`** to reduce register pressure and improve occupancy on 8 CUs.

## Applying Replacements

1. Place `.dxil` + optional `.views` files in this folder
2. Set `LARP_SHADER_REPLACE` to this folder (or use default location):
   ```powershell
   $env:LARP_SHADER_REPLACE = "F:\GTAVI .exe REVERSE\vodka-rdna-1.4.2\shader-replace"
   ```
3. **For Wave32 execution (recommended on RDNA 3.5 to reduce register pressure):**
   ```powershell
   $env:LARP_HOST_WAVE = "32"
   ```
   This forces the translator to use Wave32 forms, which:
   - Reduces VGPR pressure (32 lanes vs 64)
   - Improves occupancy on 8-CU 860M
   - Avoids Wave64 cross-lane ops that don't map well to RDNA 3.5
4. Run the game - replacements are loaded at startup

## Verification

Check logs for:
```
shader replaced hash=<hash> stage=compute file=... size=... blake3=...
```

If refused:
```
shader replacement refused: it binds <binding>, which the host does not declare...
```

Compare bindings in `.views` file with host interface logged at replacement time.