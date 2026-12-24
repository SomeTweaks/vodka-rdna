// Passthrough/Early-Exit Compute Shader Template
// Compile with: dxc.exe -T cs_6_5 -E main passthrough_template.hlsl -Fo <hash>.compute.dxil
//
// This template provides a minimal compute shader that can replace expensive passes.
// It binds common resource slots and either:
// 1. Early exits (returns immediately) - for passes we want to disable
// 2. Passes through input to output - for passes we want to keep minimal functionality

// Resource binding slots (adjust based on target shader's PSV0)
// These are typical slots for volumetric fog / raindrop / contact shadow passes

// Constant Buffers
cbuffer cbGlobals : register(b0, space0)
{
    uint4 g_Constants;
};

// Samplers
SamplerState g_SamplerLinear : register(s0, space0);
SamplerState g_SamplerPoint : register(s1, space0);

// SRVs - Input textures/buffers
Texture2D<float4> g_InputTexture : register(t0, space0);
Texture2D<float>  g_InputDepth : register(t1, space0);
StructuredBuffer<float4> g_InputBuffer : register(t2, space0);

// UAVs - Output textures/buffers
RWTexture2D<float4> g_OutputTexture : register(u0, space0);
RWTexture2D<float>  g_OutputDepth : register(u1, space0);
RWStructuredBuffer<float4> g_OutputBuffer : register(u2, space0);

// Optional: Raytracing acceleration structure (for RT passes)
RaytracingAccelerationStructure g_TLAS : register(t3, space1);

[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID, uint3 GTid : SV_GroupThreadID, uint3 Gid : SV_GroupID)
{
    // ============================================================
    // STRATEGY 1: EARLY EXIT (disable the pass entirely)
    // ============================================================
    // Uncomment for passes you want to completely skip:
    // return;

    // ============================================================
    // STRATEGY 2: MINIMAL PASSTHROUGH (copy input to output)
    // ============================================================
    // Only do work if within bounds
    uint2 dims;
    g_OutputTexture.GetDimensions(dims.x, dims.y);
    if (DTid.x >= dims.x || DTid.y >= dims.y)
        return;

    // Simple copy - replace with minimal logic as needed
    float4 color = g_InputTexture[DTid.xy];
    g_OutputTexture[DTid.xy] = color;

    // ============================================================
    // STRATEGY 3: SIMPLIFIED LOGIC (e.g., single sample instead of loop)
    // ============================================================
    // Example: Single PCF sample instead of 16-tap filter
    /*
    float shadow = 0.0f;
    float2 uv = DTid.xy / float2(dims);
    float depth = g_InputDepth[DTid.xy];
    float compareDepth = g_InputTexture[DTid.xy].r;
    shadow = (depth < compareDepth) ? 1.0f : 0.0f;
    g_OutputTexture[DTid.xy] = float4(shadow, shadow, shadow, 1.0f);
    */

    // ============================================================
    // STRATEGY 4: HALF-RESOLUTION (process every other pixel)
    // ============================================================
    /*
    if ((DTid.x + DTid.y) % 2 != 0)
        return;
    float4 color = g_InputTexture[DTid.xy * 2];
    g_OutputTexture[DTid.xy * 2] = color;
    g_OutputTexture[DTid.xy * 2 + uint2(1,0)] = color;
    g_OutputTexture[DTid.xy * 2 + uint2(0,1)] = color;
    g_OutputTexture[DTid.xy * 2 + uint2(1,1)] = color;
    */
}