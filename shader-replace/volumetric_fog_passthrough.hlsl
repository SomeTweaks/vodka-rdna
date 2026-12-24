// Volumetric Fog Pass - Early Exit Replacement
// Target: Night/rain volumetric fog compute shader
// Strategy: Early exit - completely skip the expensive ray marching
// 
// Typical original shader characteristics:
// - Large dispatch (e.g., 1280x720 / 8x8 = 18,000 thread groups)
// - Ray marching loop with 32-128 steps
// - Multiple texture samples per step
// - High register pressure (40-60 VGPRs)
//
// Compile: dxc.exe -T cs_6_5 -E main volumetric_fog_passthrough.hlsl -Fo <hash>.compute.dxil

// Minimal resource bindings (adjust based on actual shader's PSV0)
cbuffer cbFogParams : register(b0, space0)
{
    float4 g_FogParams;        // density, height, scale, time
    float4 g_CameraParams;     // position, direction, etc.
    uint4  g_DispatchParams;   // dimensions, frame index
};

SamplerState g_SamplerLinear : register(s0, space0);
SamplerState g_SamplerPoint  : register(s1, space0);

// Input: noise texture for dithering
Texture2D<float4> g_NoiseTexture : register(t0, space0);
// Input: depth buffer for early-z
Texture2D<float>  g_DepthTexture : register(t1, space0);
// Input: light buffer / shadow map
Texture2D<float4> g_LightTexture : register(t2, space0);

// Output: fog accumulation texture
RWTexture2D<float4> g_FogOutput : register(u0, space0);
// Output: fog depth (for compositing)
RWTexture2D<float>  g_FogDepth  : register(u1, space0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID, uint3 GTid : SV_GroupThreadID, uint3 Gid : SV_GroupID)
{
    // EARLY EXIT - Skip all volumetric fog computation
    // This completely disables the fog pass, saving massive GPU time
    // 
    // Note: This will make fog invisible. For a less aggressive option,
    // use the "minimal fog" version below.
    return;

    // ============================================================
    // ALTERNATIVE: Minimal Fog (single sample, no ray marching)
    // ============================================================
    /*
    uint2 dims;
    g_FogOutput.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y)
        return;

    // Single sample at camera position - extremely cheap
    float2 uv = DTid.xy / float2(dims);
    float depth = g_DepthTexture[DTid.xy];
    
    // Simple exponential fog based on depth only
    float fogDensity = g_FogParams.x;
    float fogAmount = 1.0f - exp(-fogDensity * depth * 0.01f);
    float3 fogColor = g_FogParams.yzw; // rgb in yzw
    
    g_FogOutput[DTid.xy] = float4(fogColor * fogAmount, fogAmount);
    g_FogDepth[DTid.xy] = depth;
    */
}