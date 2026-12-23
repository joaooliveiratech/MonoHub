import Foundation
import simd

nonisolated enum MetalShaderPresetID: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case liquidAurora
    case prismGlass
    case deepSpaceNebula
    case meshGradient
    case obsidianFlow

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .liquidAurora: return localized("Liquid Aurora")
        case .prismGlass: return localized("Prism Glass Waves")
        case .deepSpaceNebula: return localized("Deep Space Nebula")
        case .meshGradient: return localized("Minimal Mesh Gradient")
        case .obsidianFlow: return localized("Obsidian Flow")
        }
    }

    @MainActor var subtitle: String {
        switch self {
        case .liquidAurora: return localized("Soft flowing northern lights optimized for Apple Silicon")
        case .prismGlass: return localized("Chromatic refractive ripples matching Liquid Glass")
        case .deepSpaceNebula: return localized("Low-contrast drifting cosmic clouds and subtle stars")
        case .meshGradient: return localized("Calm multi-point organic gradient mesh")
        case .obsidianFlow: return localized("Ultra-dark monochrome waves for minimum display power")
        }
    }

    var fragmentFunctionName: String {
        switch self {
        case .liquidAurora: return "liquidAuroraFragment"
        case .prismGlass: return "prismGlassFragment"
        case .deepSpaceNebula: return "deepSpaceNebulaFragment"
        case .meshGradient: return "meshGradientFragment"
        case .obsidianFlow: return "obsidianFlowFragment"
        }
    }

    @MainActor func toWallpaperItem() -> WallpaperItem {
        WallpaperItem(
            id: "shader-\(rawValue)",
            title: title,
            subtitle: subtitle,
            kind: .metalShader,
            category: "Metal Shaders",
            shaderPreset: self,
            resolutionLabel: "Native Metal",
            codecLabel: "MSL GPU",
            isOptimizedForBattery: true,
            addedAt: .distantPast
        )
    }
}

nonisolated enum MetalShaderPalette: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case ocean
    case aurora
    case sunset
    case obsidian
    case violet

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .ocean: return localized("Ocean")
        case .aurora: return localized("Aurora")
        case .sunset: return localized("Sunset")
        case .obsidian: return localized("Obsidian")
        case .violet: return localized("Violet")
        }
    }

    var colors: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        switch self {
        case .ocean:
            return (SIMD3(0.03, 0.08, 0.16), SIMD3(0.06, 0.42, 0.65), SIMD3(0.14, 0.76, 0.78))
        case .aurora:
            return (SIMD3(0.03, 0.07, 0.14), SIMD3(0.07, 0.68, 0.52), SIMD3(0.32, 0.40, 0.92))
        case .sunset:
            return (SIMD3(0.09, 0.05, 0.14), SIMD3(0.82, 0.30, 0.42), SIMD3(0.95, 0.62, 0.28))
        case .obsidian:
            return (SIMD3(0.02, 0.02, 0.03), SIMD3(0.09, 0.11, 0.15), SIMD3(0.20, 0.24, 0.32))
        case .violet:
            return (SIMD3(0.05, 0.03, 0.12), SIMD3(0.42, 0.22, 0.78), SIMD3(0.84, 0.34, 0.74))
        }
    }
}

nonisolated struct MetalShaderConfig: Codable, Sendable, Hashable {
    var speed: Double
    var fpsCap: Int
    var renderScale: Double
    var palette: MetalShaderPalette

    init(
        speed: Double = 0.75,
        fpsCap: Int = 24,
        renderScale: Double = 0.5,
        palette: MetalShaderPalette = .aurora
    ) {
        self.speed = speed
        self.fpsCap = fpsCap
        self.renderScale = renderScale
        self.palette = palette
    }

    static let `default` = MetalShaderConfig()
}

nonisolated enum MetalShaderLibrarySource {
    static let mslSource: String = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct ShaderUniforms {
        float time;
        float speed;
        float2 resolution;
        float3 colorA;
        float3 colorB;
        float3 colorC;
    };

    vertex VertexOut fullscreenVertex(uint vertexID [[vertex_id]]) {
        float2 positions[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        VertexOut out;
        out.position = float4(positions[vertexID], 0.0, 1.0);
        out.uv = (positions[vertexID] + 1.0) * 0.5;
        return out;
    }

    float hash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    float valueNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash21(i);
        float b = hash21(i + float2(1.0, 0.0));
        float c = hash21(i + float2(0.0, 1.0));
        float d = hash21(i + float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    float fbm(float2 p) {
        float v = 0.0;
        float amp = 0.5;
        for (int i = 0; i < 4; ++i) {
            v += amp * valueNoise(p);
            p = p * 2.02 + float2(13.1, 7.7);
            amp *= 0.5;
        }
        return v;
    }

    fragment float4 liquidAuroraFragment(VertexOut in [[stage_in]], constant ShaderUniforms &u [[buffer(0)]]) {
        float t = u.time * u.speed * 0.18;
        float2 uv = in.uv;
        float wave1 = sin(uv.x * 4.2 + t * 1.4 + fbm(uv * 3.0 + t) * 2.4);
        float wave2 = cos(uv.x * 2.7 - t * 0.9 + uv.y * 3.1);
        float ribbon = smoothstep(-0.35, 0.75, wave1 * 0.55 + wave2 * 0.45 - (uv.y - 0.5) * 1.4);
        float glow = fbm(float2(uv.x * 2.5 + t * 0.4, uv.y * 3.5 - t * 0.3));
        float3 col = mix(u.colorA, u.colorB, clamp(ribbon * 0.85, 0.0, 1.0));
        col = mix(col, u.colorC, clamp(glow * ribbon * 0.9, 0.0, 1.0));
        col *= 0.75 + 0.25 * (1.0 - length(uv - 0.5));
        return float4(col, 1.0);
    }

    fragment float4 prismGlassFragment(VertexOut in [[stage_in]], constant ShaderUniforms &u [[buffer(0)]]) {
        float t = u.time * u.speed * 0.22;
        float2 p = in.uv * 2.0 - 1.0;
        float aspect = u.resolution.x / max(u.resolution.y, 1.0);
        p.x *= aspect;
        float d = length(p);
        float ripple = sin(d * 5.0 - t * 2.2) * 0.5 + 0.5;
        float caustic = fbm(p * 2.2 + float2(cos(t), sin(t)) * 0.6);
        float3 col = mix(u.colorA, u.colorB, clamp(caustic, 0.0, 1.0));
        col = mix(col, u.colorC, clamp(ripple * caustic * 0.85, 0.0, 1.0));
        float specular = pow(clamp(1.0 - abs(sin(p.x * 2.4 + p.y * 1.8 + t)), 0.0, 1.0), 6.0);
        col += u.colorC * specular * 0.22;
        return float4(col, 1.0);
    }

    fragment float4 deepSpaceNebulaFragment(VertexOut in [[stage_in]], constant ShaderUniforms &u [[buffer(0)]]) {
        float t = u.time * u.speed * 0.08;
        float2 uv = in.uv;
        float n1 = fbm(uv * 3.2 + float2(t, -t * 0.5));
        float n2 = fbm(uv * 6.0 - float2(t * 0.6, t * 0.8) + n1);
        float3 col = mix(u.colorA * 0.55, u.colorB * 0.65, smoothstep(0.25, 0.85, n1));
        col = mix(col, u.colorC * 0.75, smoothstep(0.45, 0.92, n2) * 0.65);
        float2 starCell = floor(uv * 110.0);
        float starRand = hash21(starCell);
        if (starRand > 0.992) {
            float twinkle = 0.55 + 0.45 * sin(u.time * 2.0 + starRand * 60.0);
            col += float3(0.85, 0.90, 1.0) * twinkle * 0.55;
        }
        return float4(col, 1.0);
    }

    fragment float4 meshGradientFragment(VertexOut in [[stage_in]], constant ShaderUniforms &u [[buffer(0)]]) {
        float t = u.time * u.speed * 0.25;
        float2 uv = in.uv;
        float2 c1 = float2(0.25 + 0.20 * sin(t * 0.9), 0.30 + 0.20 * cos(t * 0.7));
        float2 c2 = float2(0.75 + 0.18 * cos(t * 0.8), 0.68 + 0.18 * sin(t * 1.1));
        float2 c3 = float2(0.50 + 0.25 * sin(t * 0.6 + 1.5), 0.50 + 0.25 * cos(t * 0.85));
        float w1 = exp(-3.2 * dot(uv - c1, uv - c1));
        float w2 = exp(-3.0 * dot(uv - c2, uv - c2));
        float w3 = exp(-2.8 * dot(uv - c3, uv - c3));
        float total = max(w1 + w2 + w3, 0.001);
        float3 col = (u.colorA * w1 + u.colorB * w2 + u.colorC * w3) / total;
        col = mix(u.colorA * 0.7, col, 0.9);
        return float4(col, 1.0);
    }

    fragment float4 obsidianFlowFragment(VertexOut in [[stage_in]], constant ShaderUniforms &u [[buffer(0)]]) {
        float t = u.time * u.speed * 0.15;
        float2 uv = in.uv;
        float n = fbm(float2(uv.x * 3.0 + t * 0.5, uv.y * 2.5 - t * 0.35));
        float ridge = 1.0 - abs(n * 2.0 - 1.0);
        float sheen = pow(clamp(ridge, 0.0, 1.0), 3.0);
        float3 base = float3(0.025, 0.028, 0.036);
        float3 mid = mix(u.colorB, float3(0.11, 0.13, 0.18), 0.6);
        float3 accent = mix(u.colorC, float3(0.26, 0.30, 0.40), 0.5);
        float3 col = mix(base, mid, n * 0.7);
        col += accent * sheen * 0.28;
        return float4(col, 1.0);
    }
    """
}
