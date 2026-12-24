// Contact Shadow Pass - Simplified Replacement
// Target: Cascaded contact shadow / PCF filtering compute shader
// Strategy: Single PCF sample instead of 16-32 tap filter
//
// Typical original shader characteristics:
// - Cascaded shadow maps (3-4 cascades)
// - PCF filtering with 16-32 samples per pixel
// - Large dispatch covering screen or cascade regions
// - High ALU and texture bandwidth
//
// Compile: dxc.exe -T cs_6_5 -E main contact_shadow_simple.hlsl -Fo <hash>.compute.dxil

// Constant buffers
cbuffer cbShadowParams : register(b0, space0)
{
    float4 g_ShadowParams;     // bias, normal bias, cascade blend, filter size
    float4 g_CascadeParams[4]; // cascade split distances, matrices packed
    uint4  g_DispatchParams;   // resolution, cascade index, sample count
};

SamplerState g_SamplerShadow : register(s0, space0); // Comparison sampler
SamplerState g_SamplerLinear : register(s1, space0);

// Input: cascade depth maps (array or atlas)
Texture2DArray<float> g_ShadowMaps : register(t0, space0);
// Input: scene depth
Texture2D<float>      g_SceneDepth : register(t1, space0);
// Input: world position / normal (for receiver plane bias)
Texture2D<float4>     g_WorldPos   : register(t2, space0);

// Output: shadow mask
RWTexture2D<float>    g_ShadowMask : register(u0, space0);
// Output: shadow color (for colored shadows)
RWTexture2D<float4>   g_ShadowColor : register(u1, space0);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID, uint3 GTid : SV_GroupThreadID, uint3 Gid : SV_GroupID)
{
    uint2 dims;
    g_ShadowMask.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y)
        return;

    // ============================================================
    // STRATEGY 1: EARLY EXIT - Disable contact shadows
    // ============================================================
    // Uncomment to completely skip:
    // g_ShadowMask[DTid.xy] = 1.0f; // Fully lit
    // g_ShadowColor[DTid.xy] = float4(1,1,1,1);
    // return;

    // ============================================================
    // STRATEGY 2: SINGLE PCF SAMPLE (instead of 16-32 taps)
    // ============================================================
    float2 uv = DTid.xy / float2(dims);
    float sceneDepth = g_SceneDepth[DTid.xy];
    float4 worldPos = g_WorldPos[DTid.xy];
    
    // Determine cascade (simplified - use first cascade)
    uint cascadeIndex = 0;
    float cascadeSplit = g_CascadeParams[0].x;
    
    // Project to shadow map space (simplified)
    // In reality, use the cascade's view-proj matrix
    float2 shadowUV = worldPos.xy * 0.5f + 0.5f; // Rough approximation
    shadowUV = clamp(shadowUV, 0.0f, 1.0f);
    
    // Single PCF sample with comparison sampler
    // The comparison sampler does depth compare in hardware
    float shadow = g_ShadowMaps.SampleCmpLevelZero(
        g_SamplerShadow, 
        float3(shadowUV, cascadeIndex), 
        sceneDepth * (1.0f + g_ShadowParams.y) // depth + normal bias
    );
    
    // Simple penumbra based on single sample (no filtering)
    g_ShadowMask[DTid.xy] = shadow;
    g_ShadowColor[DTid.xy] = float4(shadow, shadow, shadow, 1.0f);

    // ============================================================
    // STRATEGY 3: 4-TAP PCF (still much cheaper than 16-32)
    // ============================================================
    /*
    float shadow = 0.0f;
    float2 texelSize = 1.0f / float2(g_ShadowParams.z, g_ShadowParams.w); // filter size
    
    [unroll]
    for (int y = -1; y <= 1; y += 2)
    {
        [unroll]
        for (int x = -1; x <= 1; x += 2)
        {
            float2 offset = float2(x, y) * texelSize;
            float2 sampleUV = shadowUV + offset;
            sampleUV = clamp(sampleUV, 0.0f, 1.0f);
            shadow += g_ShadowMaps.SampleCmpLevelZero(
                g_SamplerShadow, 
                float3(sampleUV, cascadeIndex), 
                sceneDepth * (1.0f + g_ShadowParams.y)
            );
        }
    }
    shadow *= 0.25f;
    
    g_ShadowMask[DTid.xy] = shadow;
    g_ShadowColor[DTid.xy] = float4(shadow, shadow, shadow, 1.0f);
    */
}