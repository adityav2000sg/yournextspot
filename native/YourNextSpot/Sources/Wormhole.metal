// The Surprise me wormhole. Two SwiftUI shaders:
//  - wormLens: the screen you were on, pulled into a gravitational lens at the centre (layerEffect).
//  - wormhole: the tunnel itself, long streaks of ember light rushing past, with an aperture that opens onto the spot.
// The tunnel is built in polar space (angle, depth = 1 / radius) from noise, never from a periodic function of depth,
// so there are no rings or bands: only streaks that stretch along the direction of travel.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// Value noise that wraps every `period` cells across x (the angle), so the tunnel has no seam.
static float wrapNoise(float2 p, float period) {
    float2 i = floor(p), f = fract(p);
    float x0 = fmod(i.x, period), x1 = fmod(i.x + 1.0, period);
    float a = hash21(float2(x0, i.y)), b = hash21(float2(x1, i.y));
    float c = hash21(float2(x0, i.y + 1.0)), d = hash21(float2(x1, i.y + 1.0));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float wrapFbm(float2 p, float period) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * wrapNoise(p, period);
        p = float2(p.x * 2.0, p.y * 2.0 + 3.1);
        period *= 2.0;
        a *= 0.5;
    }
    return v;
}

/// Burgundy to ember to saffron to cream, by heat (0...1+). Never blue, never purple.
static float3 emberRamp(float h) {
    float3 burgundy = float3(0.22, 0.02, 0.035);
    float3 ember    = float3(0.93, 0.30, 0.10);
    float3 saffron  = float3(1.00, 0.62, 0.18);
    float3 cream    = float3(1.00, 0.95, 0.86);
    h = clamp(h, 0.0, 1.4);
    if (h < 0.45) return mix(float3(0.0), burgundy, h / 0.45) + burgundy * 0.0;
    if (h < 0.75) return mix(burgundy, ember, (h - 0.45) / 0.30);
    if (h < 1.00) return mix(ember, saffron, (h - 0.75) / 0.25);
    return mix(saffron, cream, (h - 1.0) / 0.4);
}

/// The tunnel. `travel` is distance flown (integrated speed), `speed` 0...2, `open` how far the tunnel has opened
/// from the centre (0...2, in half-diagonals), `hole` the aperture radius onto the spot, `flash` the exit bloom.
[[stitchable]] half4 wormhole(float2 pos, half4 color, float2 size, float t, float travel, float speed,
                              float open, float hole, float flash) {
    float diag = length(size) * 0.5;
    // A camera shake that grows with speed, and a centre that drifts a little.
    float2 shake = float2(wrapNoise(float2(t * 9.0, 1.3), 1e4) - 0.5, wrapNoise(float2(t * 9.0, 7.9), 1e4) - 0.5);
    float2 c = size * 0.5 + shake * diag * 0.012 * speed;
    float2 d = (pos - c) / diag;
    float r = length(d);
    // The walls breathe slowly.
    float rr = r * (1.0 + 0.035 * sin(t * 1.4));
    float ang = atan2(d.y, d.x) / (2.0 * M_PI_F) + 0.5;           // 0...1
    float depth = 1.0 / max(rr, 0.02);                              // far = large
    // A slow twist: the far end turns, so it reads as a tube rather than a flat pattern.
    ang = fract(ang + 0.006 * depth + t * 0.015);

    // Walls: noise fine across the angle and long along depth, flowing towards you.
    const float N = 48.0;
    float z = depth * 0.55 - travel;
    float walls = wrapFbm(float2(ang * N, z * 0.9), N);
    float streak = smoothstep(0.48, 0.92, walls);
    streak *= streak;

    // Particles: sparse, sharp, very long streaks (stretched more the faster we go: motion blur).
    const float P = 220.0;
    float stretch = 0.25 / (1.0 + 2.5 * speed);
    float2 pc = float2(ang * P, z * stretch * 6.0 - travel * 1.7);
    float cell = floor(pc.x);
    float seed = hash21(float2(fmod(cell, P), floor(pc.y)));
    float lane = abs(fract(pc.x) - 0.5);
    float along = fract(pc.y);
    float particle = step(0.86, seed) * smoothstep(0.32, 0.0, lane) * smoothstep(0.0, 0.15, along) * smoothstep(1.0, 0.55, along);

    // Light falls off at the near walls and pools at the vanishing point; the far end is soft (out of focus).
    float far = exp(-r * 9.0);
    float near = smoothstep(0.0, 0.25, r) * (1.0 - smoothstep(0.85, 1.35, r) * 0.55);
    float soft = smoothstep(0.0, 0.18, r);
    float heat = (streak * (0.75 + 0.5 * speed) + particle * (0.6 + 0.7 * speed)) * near * soft;
    heat += far * (0.9 + 0.5 * speed);
    heat += 0.18 * near; // the dark burgundy body of the tunnel

    float3 col = emberRamp(heat);
    // Chromatic fringe at the edges: warm channels lead, never a cool one.
    float edge = smoothstep(0.55, 1.2, r);
    col.r += edge * streak * 0.18 * speed;
    col.g *= 1.0 - edge * 0.12;

    // The aperture onto the spot: transparent inside, a hot cream rim around it.
    float rim = exp(-abs(r - hole) * 38.0) * step(0.001, hole);
    col += float3(1.0, 0.92, 0.80) * rim * (1.2 + flash);
    col += float3(1.0, 0.9, 0.78) * flash * 0.9;
    float alpha = 1.0 - smoothstep(hole - 0.02, hole, r) * 0.0;
    alpha = smoothstep(hole - 0.015, hole + 0.005, r);
    // Opening from the centre at the start.
    float opened = 1.0 - smoothstep(open - 0.18, open, r);
    alpha *= opened;
    col *= alpha;
    float a = max(alpha, rim * step(0.001, hole));
    return half4(half3(col), half(a));
}

/// The screen you came from, pulled into the centre: a pinch with a swirl and a warm colour fringe, darkening as it goes.
[[stitchable]] half4 wormLens(float2 pos, SwiftUI::Layer layer, float2 size, float p) {
    float2 c = size * 0.5;
    float diag = length(size) * 0.5;
    float2 d = pos - c;
    float r = length(d) / diag;
    float k = p * p;
    float scale = 1.0 + k * 9.0 * exp(-r * 2.2);
    float twist = k * 2.6 * exp(-r * 2.5);
    float cs = cos(twist), sn = sin(twist);
    float2 dr = float2(d.x * cs - d.y * sn, d.x * sn + d.y * cs);
    float2 base = c + dr * scale;
    float fringe = 0.012 * k * r * diag;
    float2 dir = r > 0.0 ? normalize(dr) : float2(0.0);
    half4 mid = layer.sample(base);
    half4 red = layer.sample(base + dir * fringe);
    half4 out = half4(red.r, mid.g, mid.b * 0.92h, mid.a);
    // Anything pulled in from beyond the screen's edge is dark.
    bool inside = base.x >= 0.0 && base.y >= 0.0 && base.x <= size.x && base.y <= size.y;
    out = inside ? out : half4(0.0h, 0.0h, 0.0h, 1.0h);
    float dim = 1.0 - smoothstep(0.1, 1.0, p) * 0.9;
    return half4(out.rgb * half(dim), out.a);
}
