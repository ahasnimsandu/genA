import Foundation

/// The whole GPU program for genA's picture pipeline, compiled at launch.
/// Present / mix / luma / optical-flow passes live here so the renderer owns no
/// hidden Apple defaults.
enum Shaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct VOut {
        float4 position [[position]];
        float2 uv;
    };

    struct FitUniform {
        float2 fit;
    };

    struct BlendUniform {
        float t;
        float strength;
        float2 texel;
        float2 motion;
    };

    struct FlowUniform {
        uint block;
        uint width;
        uint height;
        uint pad;
    };

    vertex VOut quadVertex(uint vid [[vertex_id]], constant FitUniform &uniforms [[buffer(0)]]) {
        const float2 corners[6] = {
            float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0),
            float2(-1.0, 1.0), float2(1.0, -1.0), float2(1.0, 1.0)
        };
        float2 corner = corners[vid];
        VOut out;
        out.position = float4(corner * uniforms.fit, 0.0, 1.0);
        out.uv = float2((corner.x + 1.0) * 0.5, 1.0 - (corner.y + 1.0) * 0.5);
        return out;
    }

    fragment float4 presentFragment(VOut in [[stage_in]],
                                    texture2d<float> source [[texture(0)]]) {
        constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
        return source.sample(linearSampler, in.uv);
    }

    // Warp both neighbouring frames along the measured motion field and mix.
    // When the two warped samples disagree (occlusion, cuts) the shader quietly
    // falls back to a plain cross-fade so artefacts never dominate.
    fragment float4 blendFragment(VOut in [[stage_in]],
                                  texture2d<float> previous [[texture(0)]],
                                  texture2d<float> current [[texture(1)]],
                                  texture2d<float> flow [[texture(2)]],
                                  constant BlendUniform &uniforms [[buffer(0)]]) {
        constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
        float2 motion = flow.sample(linearSampler, in.uv).xy * uniforms.motion * uniforms.strength;
        float t = clamp(uniforms.t, 0.0, 1.0);

        float2 uvPrevious = clamp(in.uv + motion * t, 0.0015, 0.9985);
        float2 uvCurrent = clamp(in.uv - motion * (1.0 - t), 0.0015, 0.9985);

        float3 warpedPrevious = previous.sample(linearSampler, uvPrevious).rgb;
        float3 warpedCurrent = current.sample(linearSampler, uvCurrent).rgb;
        float3 fine = mix(warpedPrevious, warpedCurrent, t);

        float3 plainPrevious = previous.sample(linearSampler, in.uv).rgb;
        float3 plainCurrent = current.sample(linearSampler, in.uv).rgb;
        float3 safe = mix(plainPrevious, plainCurrent, t);

        float disagreement = length(abs(warpedPrevious - warpedCurrent));
        float trust = 1.0 - smoothstep(0.30, 0.62, disagreement);
        return float4(mix(safe, fine, trust), 1.0);
    }

    kernel void lumaKernel(texture2d<float, access::sample> color [[texture(0)]],
                           texture2d<float, access::write> luma [[texture(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= luma.get_width() || gid.y >= luma.get_height()) { return; }
        constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
        float2 uv = (float2(gid) + 0.5) / float2(luma.get_width(), luma.get_height());
        float4 colorSample = color.sample(linearSampler, uv);
        float value = dot(colorSample.rgb, float3(0.2126, 0.7152, 0.0722));
        luma.write(float4(value, 0.0, 0.0, 1.0), gid);
    }

    // One pass Lucas–Kanade over a per-block 8x8 window on quarter-resolution luma.
    kernel void flowKernel(texture2d<float, access::read> previous [[texture(0)]],
                           texture2d<float, access::read> current [[texture(1)]],
                           texture2d<float, access::write> flow [[texture(2)]],
                           constant FlowUniform &uniforms [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= flow.get_width() || gid.y >= flow.get_height()) { return; }
        int block = int(uniforms.block);
        int width = int(uniforms.width);
        int height = int(uniforms.height);
        int left = int(gid.x) * block;
        int top = int(gid.y) * block;

        float a11 = 0.0, a12 = 0.0, a22 = 0.0, b1 = 0.0, b2 = 0.0;
        int samples = 0;

        for (int y = 0; y < block; y++) {
            int py = top + y;
            if (py < 1 || py >= height - 1) { continue; }
            for (int x = 0; x < block; x++) {
                int px = left + x;
                if (px < 1 || px >= width - 1) { continue; }
                float centre = current.read(uint2(px, py)).r;
                float ix = (current.read(uint2(px + 1, py)).r - current.read(uint2(px - 1, py)).r) * 0.5;
                float iy = (current.read(uint2(px, py + 1)).r - current.read(uint2(px, py - 1)).r) * 0.5;
                float it = centre - previous.read(uint2(px, py)).r;
                a11 += ix * ix;
                a12 += ix * iy;
                a22 += iy * iy;
                b1 -= ix * it;
                b2 -= iy * it;
                samples += 1;
            }
        }

        float2 motion = float2(0.0, 0.0);
        if (samples > 16) {
            float det = a11 * a22 - a12 * a12;
            float floorValue = 1e-5 * float(samples);
            if (fabs(det) > floorValue) {
                motion.x = (a22 * b1 - a12 * b2) / det;
                motion.y = (a11 * b2 - a12 * b1) / det;
            }
        }
        motion = clamp(motion, float2(-8.0, -8.0), float2(8.0, 8.0));
        flow.write(float4(motion, 0.0, 1.0), gid);
    }
    """
}
