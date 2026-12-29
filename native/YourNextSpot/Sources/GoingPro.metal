// The moment someone goes Pro: the dark, the light behind the card, the card as a slab of polished metal, and the C on it.
// Drawn by GoingProStage.swift in one pass. Everything is measured in units of a card 300 wide.
// The metal is the same sum as the solid card art (tools/card-art/ribbon.js), so the card it ends on is the card you keep.

#include <metal_stdlib>
using namespace metal;

struct GoingPro {
    float4 view;      // pixels wide, pixels high, pixels a unit, -
    float4 card;      // centre, half size
    float4 slab;      // corner, shows, light behind, how much of that is at the top
    float4 ring;      // where the word struck (from the centre), how far it has spread, how bright its edge is
    float4 light;     // flood, rim, sealed (0 plate, 1 black), solid
    float4 lamp;      // where the light is (0 to 1 on the card), the word's glow, -
    float4 word;      // the word's centre, the size of its glow
    float4 glow, plate0, plate1, metal0, metal1, metal2, metal3;
    float4 front0, front1, front2, back0, back1;
    float4 shade;     // the C's shadow: colour, strength
    float4 ribbon;    // how far the light on the C has turned, -, -, -
};

struct ScreenPoint { float4 position [[position]]; };

vertex ScreenPoint goingProScreen(uint i [[vertex_id]]) {
    float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
    return { float4(p, 0, 1) };
}

/// Not pow(x, 2), which is undefined below zero.
static float sq(float x) { return x * x; }

static float roundedBox(float2 p, float2 h, float r) {
    float2 q = abs(p) - h + r;
    return length(max(q, 0)) + min(max(q.x, q.y), 0.0) - r;
}

fragment float4 goingProStage(ScreenPoint in [[stage_in]], constant GoingPro &u [[buffer(0)]], texture2d<float> shadow [[texture(0)]]) {
    constexpr sampler smooth_(filter::linear, address::clamp_to_edge);
    float2 p = in.position.xy / u.view.z, q = p - u.card.xy, half_ = u.card.zw;
    float d = roundedBox(q, half_, u.slab.x);
    float3 g0 = u.glow.rgb, warm = float3(1, 0.93, 0.84), c = float3(0.043, 0.031, 0.027);

    // The light behind the card, brighter above it.
    float o = max(d, 0.0), up = 0.5 - 0.5 * clamp(q.y / (half_.y + 60), -1.0, 1.0);
    float dir = mix(0.10, 1.0, mix(1.0, up * up, u.slab.w));
    c += (mix(warm, g0, 0.25) * 0.50 * exp(-o / 5) + mix(warm, g0, 0.6) * 0.20 * exp(-o / 26) + g0 * 0.17 * exp(-o / 110)) * dir * u.slab.z * u.slab.y;
    float2 w = (p - u.word.xy) / u.word.zw;
    c += g0 * exp(-dot(w, w) * 1.5) * u.lamp.z * 0.15;
    c += g0 * u.light.x * (0.10 + 0.34 * exp(-o / 120));

    // The card's face: smooth metal, one glint, one soft band. No lines of any kind.
    float2 uv = (q + half_) / (2 * half_);
    float k = uv.x * 0.8 + uv.y * 0.84, t = 0.5 + 0.62 * (uv.x - 0.5) - 0.70 * (uv.y - 0.5) + (u.lamp.x - 0.8) * 0.35;
    float3 metal_ = t < 0.5 ? mix(u.metal0.rgb, u.metal1.rgb, smoothstep(0.0, 0.5, t)) : mix(u.metal1.rgb, u.metal2.rgb, smoothstep(0.5, 1.0, t));
    float2 l = (uv - u.lamp.xy) * float2(1, 1.4);
    float band = k - 0.80 - (u.lamp.x - 0.8) * 1.1;
    metal_ = mix(metal_, u.metal3.rgb, clamp(0.72 * exp(-dot(l, l) * 2.6) + 0.34 * exp(-band * band * 26) * (1 - 0.7 * uv.y), 0.0, 1.0));
    float2 pc = (uv - float2(0.5, 0.405)) * float2(1, 1.4);
    float3 plate = mix(mix(u.plate1.rgb, u.plate0.rgb, exp(-dot(pc, pc) * 3.2)), float3(0.036, 0.027, 0.024), u.light.z);

    float far = length(q - u.ring.xy), inside = smoothstep(u.ring.z + 16, u.ring.z - 16, far) * u.light.w;
    metal_ = mix(metal_, metal_ * u.shade.rgb, shadow.sample(smooth_, uv - float2(0, 0.018)).r * u.shade.a);
    float3 face = mix(plate, metal_, inside);
    float wv = far - u.ring.z, trail = wv > 0 ? exp(-wv * wv / 50) : exp(wv / (16 + u.ring.z * 0.16));
    face += mix(g0, warm, 0.7) * trail * u.ring.w * 0.62;

    // The edge: a thin bevel, lit from above.
    float edge = exp(-sq((d + 0.9) / 0.75)), lit = mix(0.35, 1.0, up);
    face += (mix(g0, warm, 0.8) * u.light.y * lit * lit * 1.15 + float3(1, 0.95, 0.9) * 0.085) * edge;
    face *= 1 - 0.22 * exp(-sq(d + 2.6)) * inside;
    c = mix(c, face, smoothstep(0.6, -0.6, d) * u.slab.y);

    // Half a step of noise, so the dark never bands.
    c += (fract(sin(dot(in.position.xy, float2(12.9898, 78.233) * 0.37)) * 43758.5453) - 0.5) / 200;
    return float4(c, 1);
}

// The C: one ribbon with a twist in it, as a strip 420 by 24. It never moves. Only the light on it does.

struct RibbonPoint {
    float4 position [[position]];
    float3 normal;
    float along, across;
};

static float3 ribbonAt(float s, float t) {
    float a = (46 + 278 * s) * M_PI_F / 180, r = 0.325 * (1 - 0.10 * s);
    float2 d = float2(cos(a), -sin(a));
    float taper = pow(smoothstep(0.0, 0.34, s), 0.62) * pow(max(1 - smoothstep(0.55, 1.0, s), 0.0), 0.75), w = 0.215 * taper;
    float ph = 0.8 + s * 3.14159 * 2.05;
    return float3(d * (r + t * w * cos(ph)), t * w * sin(ph));
}

vertex RibbonPoint goingProRibbon(uint i [[vertex_id]], constant GoingPro &u [[buffer(0)]]) {
    const uint across = 24, along = 420;
    uint cell = i / 6, corner = i % 6;
    uint x = cell / across, y = cell % across;
    x += (corner == 1 || corner == 3 || corner == 4) ? 1 : 0;
    y += (corner == 2 || corner == 4 || corner == 5) ? 1 : 0;
    float s = float(x) / along, t = float(y) / across - 0.5, e = 0.002;
    float3 p = ribbonAt(s, t), ds = ribbonAt(min(s + e, 1.0), t) - ribbonAt(max(s - e, 0.0), t);
    float ph = 0.8 + s * 3.14159 * 2.05, a = (46 + 278 * s) * M_PI_F / 180;
    float3 dt = float3(float2(cos(a), -sin(a)) * cos(ph), sin(ph));
    float wide = u.card.z * 2, tall = u.card.w * 2;
    float2 at = u.card.xy + float2(0.072 * wide, -0.095 * tall) + p.xy * wide;
    float2 px = at * u.view.z / u.view.xy;
    RibbonPoint out;
    out.position = float4(px.x * 2 - 1, 1 - px.y * 2, 0.5 - p.z * 0.4, 1);
    out.normal = normalize(cross(normalize(ds + float3(0, 0, 1e-7)), dt));
    out.along = s; out.across = t * 2;
    return out;
}

static float grain(float x) { return fract(sin(x * 91.7) * 4375.5); }

fragment float4 goingProC(RibbonPoint in [[stage_in]], constant GoingPro &u [[buffer(0)]]) {
    float2 q = in.position.xy / u.view.z - u.card.xy;
    float inside = smoothstep(u.ring.z + 16, u.ring.z - 16, length(q - u.ring.xy)) * u.light.w * u.slab.y;
    if (inside < 0.004) discard_fragment();
    float3 n = normalize(in.normal);
    bool front = n.z > 0;
    float nz = abs(n.z), s = in.along, t = in.across, turn = u.ribbon.x;
    float3 f = s < 0.5 ? mix(u.front0.rgb, u.front1.rgb, smoothstep(0.0, 0.5, s)) : mix(u.front1.rgb, u.front2.rgb, smoothstep(0.5, 1.0, s));
    float3 base = front ? f : mix(mix(u.back0.rgb, u.back1.rgb, s), f, 0.35);
    float g = t * 7, gi = floor(g), gf = fract(g);
    gf = gf * gf * (3 - 2 * gf);
    float silk = 0.97 + 0.05 * mix(grain(gi), grain(gi + 1), gf), edge = smoothstep(1.0, 0.90, abs(t));
    float fold = 0.42 * sin(s * 8.4 + 0.6 + turn), roll = 0.5 + 0.5 * cos(s * 15 + 1.2 + turn * 2);
    float e = 0.30 + 0.16 * roll + 0.95 * exp(-sq((t - fold) / 0.20)) * (0.55 + 0.45 * roll) + 0.42 * exp(-sq((t - fold + 0.62) / 0.16))
            + 0.36 * exp(-sq((t - fold - 0.70) / 0.20)) + 0.30 * (1 - nz);
    float3 col = base * e * silk + float3(1, 0.90, 0.80) * (max(e - 0.85, 0.0) * 0.55 + pow(max(1 - nz, 0.0), 3) * 0.16);
    col += (1 - edge) * base * 0.38;
    return float4(saturate(col) * inside, inside);
}
