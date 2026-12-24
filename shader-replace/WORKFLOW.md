# Shader Replacement Workflow for Heavy Passes

This document describes the complete workflow to identify, create, and deploy shader replacements for expensive rendering passes on the Radeon 860M (RDNA 3.5).

---

## Phase 1: Identify Heavy Shader Hashes

### Step 1.1: Run Game with Shader Dumping
```powershell
# Option A: Dump all shaders to disk (recommended)
$env:LARP_SHADER_SAVE = "F:\shader-dumps"
.\vodka-rdna-win64\play.ps1

# Option B: Trace logs for bind analysis
$env:RUST_LOG = "larp_gpu=trace"
.\vodka-rdna-win64\play.ps1 2>&1 | Tee-Object -FilePath trace.log
```

### Step 1.2: Analyze Dumped Shaders
```powershell
# Find largest compute shaders (likely volumetric fog)
ls F:\shader-dumps\*.compute.cdxil | Sort-Object Length -Descending | Select -First 10

# Find pixel shaders with many samplers (likely raindrop/SSS)
# Check the trace log for high sampler counts
.\find_heavy_shaders.ps1 -LogFile trace.log
```

### Step 1.3: Identify Target Passes
Look for these patterns in the analysis output:

| Pass Type | Stage | Indicators |
|-----------|-------|------------|
| **Volumetric Fog** | compute | Size > 8KB, binds > 5, ray marching loops |
| **Raindrop/SSR** | pixel | Samplers ≥ 4, binds > 10, screen-space |
| **Contact Shadows** | compute | Size 3-15KB, binds > 10, PCF filtering |

Note the **16-character hashes** for each target.

---

## Phase 2: Create Replacement Shaders

### Step 2.1: Choose Strategy Per Pass

| Pass | Recommended Strategy | Rationale |
|------|---------------------|-----------|
| Volumetric Fog | **Early Exit** (return 0) | Fog is expensive, often subtle at 860M perf |
| Raindrop | **Passthrough** (copy input) | Keep base image, skip distortion layers |
| Contact Shadows | **Single PCF Sample** | 16→1 sample = 16x less texture bandwidth |

### Step 2.2: Customize Templates
Edit the HLSL templates in this folder:
- `volumetric_fog_passthrough.hlsl` → adjust resource bindings to match target's PSV0
- `raindrop_early_exit.hlsl` → match target's texture/sampler slots
- `contact_shadow_simple.hlsl` → match cascade count and shadow map format

**Critical**: The replacement must bind a **subset** of the original's resources. Check the log output when replacement is applied:
```
shader replaced ... interface = user data b0 space0 N dwords [...]; root CBVs [...]; raw SRVs [...]; structures [...]; raw UAVs [...]; immediate samplers [...]
```

### Step 2.3: Compile to DXIL
```powershell
# Set target hashes from Phase 1
$env:FOG_HASH = "a1b2c3d4e5f67890"
$env:RAIN_HASH = "b2c3d4e5f6789012"
$env:SHADOW_HASH = "c3d4e5f678901234"

# Force Wave32 for lower register pressure on 860M
$env:LARP_HOST_WAVE = "32"

# Compile
.\compile_shaders.ps1
```

This produces:
- `a1b2c3d4e5f67890.compute.dxil` (volumetric fog)
- `b2c3d4e5f6789012.compute.dxil` + `.pixel.dxil` (raindrop)
- `c3d4e5f678901234.compute.dxil` (contact shadows)

### Step 2.4: Add .views Files (if needed)
If the original shader uses ray tracing acceleration structures:
1. Check translation log for `structure_views = t0=2/0 ...`
2. Create `<hash>.<stage>.views` with matching declarations
3. Add `positions` keyword if replacement reads instance/position data
4. Add `heap` line if replacement uses heap indices

---

## Phase 3: Deploy and Test

### Step 3.1: Deploy Replacements
```powershell
# Copy compiled .dxil and .views files to shader-replace folder
# (compile_shaders.ps1 outputs directly there if run from that folder)

# Verify files exist
ls F:\GTAVI .exe REVERSE\vodka-rdna-1.4.2\shader-replace\*.dxil
```

### Step 3.2: Run with Replacements
```powershell
# Required for Wave32 on AMD
$env:LARP_HOST_WAVE = "32"

# Point to replacement folder (optional if using default location)
$env:LARP_SHADER_REPLACE = "F:\GTAVI .exe REVERSE\vodka-rdna-1.4.2\shader-replace"

# Run with info logging to verify replacements load
$env:RUST_LOG = "larp_gpu=info"
.\vodka-rdna-win64\play.ps1
```

### Step 3.3: Verify Replacements Loaded
Look for these log lines:
```
shader replaced hash=a1b2c3d4e5f67890 stage=compute file=... size=... blake3=... structure_views=... heap_structures=... positions=... interface=...
```

If refused:
```
shader replacement refused: it binds <binding>, which the host does not declare...
```
→ Fix: Adjust HLSL resource bindings to match host interface.

### Step 3.4: Measure Performance
1. Open in-game perf panel (F9)
2. Compare frame time / GPU time before/after
3. Check VRAM usage (should decrease with early-exit shaders)
4. Verify visual quality is acceptable

---

## Phase 4: Iterate

### Common Issues and Fixes

| Issue | Cause | Fix |
|-------|-------|-----|
| Replacement refused | Binding mismatch | Match HLSL registers to host interface from log |
| Visual artifacts | Too aggressive early-exit | Use passthrough/minimal logic instead |
| Crash | Ray query in replacement without views | Add `.views` file with correct structure declarations |
| No performance gain | Shader not actually bound | Verify hash matches; check bind count in logs |

### Refinement Strategies

1. **Start aggressive** (early exit) → measure → dial back if visual quality unacceptable
2. **Profile with Tracy** (`cargo build --profile tracy`) to see actual GPU time per pass
3. **Use half-resolution** for compute passes (process 1/4 pixels, upscale)
4. **Reduce thread group size** if occupancy limited (but 8x8 is usually fine)

---

## Environment Variable Reference

| Variable | Purpose | Recommended for 860M |
|----------|---------|---------------------|
| `LARP_SHADER_SAVE` | Dump shaders to directory | `F:\shader-dumps` |
| `LARP_SHADER_REPLACE` | Replacement folder path | `F:\...\shader-replace` |
| `LARP_HOST_WAVE` | Force wave size (32/64) | **`32`** (lower VGPR) |
| `LARP_GUARDED_SHADERS` | Use built-in guarded shaders | `1` (default) |
| `RUST_LOG` | Logging level | `larp_gpu=info` or `trace` |

---

## File Checklist for Each Replacement

- [ ] `<hash>.<stage>.dxil` - Compiled DXIL bytecode
- [ ] `<hash>.<stage>.views` - Structure views (if RT used)
- [ ] `<hash>.<stage>.interface` - Only if shader doesn't translate
- [ ] Verified in logs: `shader replaced hash=<hash> stage=<stage>`
- [ ] Performance measured: F9 panel shows improvement
- [ ] Visual quality acceptable (or documented tradeoff)

---

## Example: Complete Volumetric Fog Replacement

```powershell
# 1. Identify hash from logs/dumps
#    → Found: a1b2c3d4e5f67890 (compute, 12KB, 15 binds)

# 2. Customize volumetric_fog_passthrough.hlsl to match bindings
#    → Check log for interface, adjust register assignments

# 3. Compile
$env:FOG_HASH = "a1b2c3d4e5f67890"
$env:LARP_HOST_WAVE = "32"
.\compile_shaders.ps1

# 4. Deploy (already in shader-replace folder)

# 5. Test
$env:LARP_HOST_WAVE = "32"
$env:RUST_LOG = "larp_gpu=info"
.\vodka-rdna-win64\play.ps1

# 6. Verify
#    → Log shows: shader replaced hash=a1b2c3d4e5f67890 stage=compute ...
#    → F9 panel: GPU time reduced, VRAM decreased
#    → Visual: Fog disabled (acceptable for 860M target)
```