// Raindrop Screen-Space Pass - Early Exit / Simplified Replacement
// Target: Raindrop distortion / screen-space reflection compute or pixel shader
// Strategy: Early exit or single-layer copy (skip multi-layer raindrop simulation)
//
// Typical original shader characteristics:
// - Screen-space ray marching for raindrop refraction
// - Multiple layers (typically 3-5) with normal distortion
// - Temporal accumulation with history buffer
// - High bandwidth (multiple full-screen texture reads)
//
// Compile for compute: dxc.exe -T cs_6_5 -E main raindrop_early_exit.hlsl -Fo <hash>.compute.dxil
// Compile for pixel:   dxc.exe -T ps_6_5 -E main raindrop_early_exit.hlsl -Fo <hash>.pixel.dxil

// Constant buffers
cbuffer cbRainParams : register(b0, space0)
{
    float4 g_RainParams;       // intensity, droplet size, speed, time
    float4 g_CameraParams;     // view/proj params
    uint4  g_ScreenParams;     // resolution, frame index, layer count
};

SamplerState g_SamplerLinear : register(s0, space0);
SamplerState g_SamplerPoint  : register(s1, space0);

// Input: scene color (before raindrops)
Texture2D<float4> g_SceneColor : register(t0, space0);
// Input: scene depth
Texture2D<float>  g_SceneDepth : register(t1, space0);
// Input: raindrop normal map / noise
Texture2D<float4> g_RainNormals : register(t2, space0);
// Input: history buffer (temporal)
Texture2D<float4> g_HistoryBuffer : register(t3, space0);

// Output: distorted scene color
RWTexture2D<float4> g_OutputColor : register(u0, space0);
// Output: updated history
RWTexture2D<float4> g_OutputHistory : register(u1, space0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID, uint3 GTid : SV_GroupThreadID, uint3 Gid : SV_GroupID)
{
    // ============================================================
    // STRATEGY 1: EARLY EXIT - Disable raindrop effects entirely
    // ============================================================
    // Uncomment to completely skip raindrop pass:
    // return;

    // ============================================================
    // STRATEGY 2: PASSTHROUGH - Copy scene color directly
    // ============================================================
    uint2 dims;
    g_OutputColor.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y)
        return;

    // Simple copy - no distortion, no layers, no temporal
    float4 color = g_SceneColor[DTid.xy];
    g_OutputColor[DTid.xy] = color;
    g_OutputHistory[DTid.xy] = color;

    // ============================================================
    // STRATEGY 3: SINGLE LAYER (minimal distortion)
    // ============================================================
    /*
    float4 color = g_SceneColor[DTid.xy];
    float2 uv = DTid.xy / float2(dims);
    
    // One cheap normal sample for subtle distortion
    float2 normal = g_RainNormals[DTid.xy].xy * 2.0f - 1.0f;
    float2 offset = normal * g_RainParams.y * 0.001f; // droplet size * small factor
    
    float2 sampleUV = uv + offset;
    sampleUV = clamp(sampleUV, 0.0f, 1.0f);
    float4 distorted = g_SceneColor.SampleLevel(g_SamplerLinear, sampleUV, 0);
    
    // Blend with original (rain intensity)
    float intensity = g_RainParams.x;
    g_OutputColor[DTid.xy] = lerp(color, distorted, intensity);
    g_OutputHistory[DTid.xy] = g_OutputColor[DTid.xy];
    */
}