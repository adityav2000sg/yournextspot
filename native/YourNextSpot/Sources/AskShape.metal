// Ask Chili's living shape: liquid metal that takes the form of what it's thinking about.
// Ray-marched distance shapes, soft light, a reflective floor, then a depth-of-field pass.
// Ported from the drawing Boss approved (docs/ask-chili/prototype.html, `LIQ` and `POST`), and it should look the same.
// What's new here is speed: one sphere around everything that's moving (`Bounds`) lets most of the screen skip the march,
// the shadows and the reflection, with no change to the picture.
//
// Everything arrives as one flat list of float4 (AskMotion.uniforms), so the Swift and Metal layouts can't drift apart.

#include <metal_stdlib>
using namespace metal;

enum {
    uScreen = 0,   // width and height in pixels, pixels per drawing point, time
    uCamera = 1,   // sideways, lift, focus distance, floor light
    uTint = 2,     // the studio's coloured light; w = photo coming up through the metal is present
    uShape = 3,    // centre, size
    uCard = 4,     // photo card: half width, half height, half depth; w = how many things are being counted
    uMorph = 5,    // from, to, how far, wobble
    uSpin = 6,     // turn, tilt, how much the drops melt together, ripple phase
    uRipple = 7,   // where a touch landed, strength
    uRow = 8,      // counted things: on, height, which shape, how many are out
    uPhoto = 9,    // how far up it has come, how much it still moves, crop x, crop y
    uBounds = 10,  // a sphere around everything that isn't floor
    uFinish = 11,  // fade, grain seed
    uPeople = 12,  // 4
    uDrops = 16,   // 12
    uCount = 28
};

constant float3 askGround = float3(0.035, 0.027, 0.024);
constant float3 askLight = float3(-0.44544, 0.76615, 0.46325);
#define ASK_XY(p) float2((p).x, (p).y)
#define ASK_XZ(p) float2((p).x, (p).z)
#define ASK_XYZ(p) float3((p).x, (p).y, (p).z)

static float askSmin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0f) / k;
    return min(a, b) - h * h * h * k / 6.0f;
}
static float2 askTurn(float2 v, float a) {
    float c = cos(a), s = sin(a);
    return float2(c * v.x + s * v.y, -s * v.x + c * v.y);
}
static float askEll(float3 p, float3 r) {
    float k0 = length(p / r), k1 = length(p / (r * r));
    return k0 * (k0 - 1.0f) / max(k1, 1e-4f);
}
static float askCap(float3 p, float3 a, float3 b, float r) {
    float3 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0f, 1.0f)) - r;
}
static float askCyl(float3 p, float r, float h, float e) {
    float2 d = float2(length(ASK_XZ(p)) - r + e, abs(p.y) - h + e);
    return min(max(d.x, d.y), 0.0f) + length(max(d, float2(0.0f))) - e;
}
static float askBox(float3 p, float3 b, float e) {
    float3 q = abs(p) - b + float3(e);
    return length(max(q, float3(0.0f))) + min(max(q.x, max(q.y, q.z)), 0.0f) - e;
}
static float askTor(float3 p, float a, float b) {
    return length(float2(length(ASK_XZ(p)) - a, p.y)) - b;
}
static float askTri(float2 p, float2 q) {
    p.x = abs(p.x);
    float2 a = p - q * clamp(dot(p, q) / dot(q, q), 0.0f, 1.0f);
    float2 b = p - q * float2(clamp(p.x / q.x, 0.0f, 1.0f), 1.0f);
    float k = sign(q.y), d = min(dot(a, a), dot(b, b));
    float s = max(k * (p.x * q.y - p.y * q.x), k * (p.y - q.y));
    return sqrt(d) * sign(s);
}
static float askSlab(float3 p, float d, float h, float e) {
    float2 w = float2(d + e, abs(p.z) - h + e);
    return min(max(w.x, w.y), 0.0f) + length(max(w, float2(0.0f))) - e;
}

/// The shapes. Numbers match AskForm, except 14.
static float askForm(int k, float3 p, float t) {
    switch (k) {
    case 0: { // a drop of metal, breathing
        float w = t * 1.1f;
        float n = 0.085f * sin(p.x * 2.9f + w) * sin(p.y * 2.6f - w * 0.8f) * sin(p.z * 3.1f + w * 0.6f)
                + 0.045f * sin(p.y * 4.7f + w * 1.6f + p.x * 2.0f) * sin(p.z * 3.7f - w)
                + 0.02f * sin(p.x * 9.0f - w * 2.1f + p.y * 6.0f);
        return length(p / float3(1.0f, 1.0f + 0.05f * sin(t * 1.7f), 1.0f)) - 0.68f - n;
    }
    case 1: { // cup and saucer
        float3 q = p + float3(0.1f, 0.0f, 0.0f);
        float r = 0.47f + 0.09f * q.y;
        float d = max(askCyl(q, r + 0.03f, 0.42f, 0.13f), -askCyl(q - float3(0.0f, 0.2f, 0.0f), r - 0.06f, 0.42f, 0.08f));
        float3 h = float3(q.x - 0.55f, q.z, q.y - 0.03f);
        d = askSmin(d, max(askTor(h, 0.22f, 0.06f), -(q.x - 0.44f)), 0.09f);
        d = min(d, askCyl(q - float3(0.0f, 0.2f, 0.0f), r - 0.03f, 0.02f, 0.01f));
        return askSmin(d, askCyl(p + float3(0.1f, 0.5f, 0.0f), 0.78f, 0.022f, 0.02f), 0.035f);
    }
    case 2: { // bowl with chopsticks
        float3 q = p - float3(0.0f, 0.2f, 0.0f);
        float l = length(q), d = max(abs(l - 0.74f) - 0.04f, q.y);
        d = askSmin(d, askCyl(p + float3(0.0f, 0.56f, 0.0f), 0.28f, 0.07f, 0.04f), 0.09f);
        d = min(d, max(l - 0.72f, q.y + 0.13f + 0.02f * sin(p.x * 22.0f + 3.0f * sin(p.z * 9.0f))));
        d = askSmin(d, askCap(p, float3(-0.35f, 0.1f, 0.1f), float3(0.88f, 0.86f, -0.12f), 0.03f), 0.02f);
        return askSmin(d, askCap(p, float3(-0.22f, 0.1f, 0.22f), float3(0.95f, 0.76f, 0.02f), 0.03f), 0.02f);
    }
    case 3: { // coupe
        float3 q = p - float3(0.0f, 0.52f, 0.0f);
        float d = max(abs(askEll(q, float3(0.62f, 0.46f, 0.62f))) - 0.026f, q.y);
        d = min(d, max(askEll(q, float3(0.6f, 0.44f, 0.6f)), q.y + 0.1f));
        d = askSmin(d, askCap(p, float3(0.0f, 0.06f, 0.0f), float3(0.0f, -0.64f, 0.0f), 0.035f), 0.1f);
        d = askSmin(d, askCyl(p + float3(0.0f, 0.72f, 0.0f), 0.4f, 0.02f, 0.02f), 0.1f);
        return min(d, length(p - float3(0.2f, 0.47f, 0.12f)) - 0.085f);
    }
    case 4: { // map pin
        float3 q = p - float3(0.0f, 0.22f, 0.0f);
        float d = length(q) - 0.52f, a = length(ASK_XZ(p)) - 0.45f * clamp((p.y + 0.8f) / 0.86f, 0.0f, 1.0f);
        d = askSmin(d, max(a * 0.86f, max(p.y - 0.1f, -p.y - 0.8f)), 0.16f);
        return -askSmin(-d, length(ASK_XY(q)) - 0.2f, 0.06f);
    }
    case 5: { // person
        float d = length(p - float3(0.0f, 0.4f, 0.0f)) - 0.31f;
        return askSmin(d, max(askEll(p + float3(0.0f, 0.52f, 0.0f), float3(0.6f, 0.62f, 0.4f)), -p.y - 0.62f), 0.04f);
    }
    case 7: { // slice of pizza
        float d = askSlab(p, askTri(float2(p.x, p.y + 0.78f), float2(0.56f, 1.26f)), 0.07f, 0.05f);
        d = askSmin(d, askCap(p, float3(-0.55f, 0.52f, 0.0f), float3(0.55f, 0.52f, 0.0f), 0.13f), 0.06f);
        d = askSmin(d, askEll(p - float3(-0.2f, 0.2f, 0.07f), float3(0.13f, 0.13f, 0.05f)), 0.03f);
        d = askSmin(d, askEll(p - float3(0.2f, 0.08f, 0.07f), float3(0.13f, 0.13f, 0.05f)), 0.03f);
        return askSmin(d, askEll(p - float3(-0.02f, -0.24f, 0.07f), float3(0.13f, 0.13f, 0.05f)), 0.03f);
    }
    case 8: { // cake on a plate
        float d = askBox(p, float3(0.68f, 0.42f, 0.44f), 0.07f);
        float g = min(abs(p.y - 0.02f) - 0.03f, abs(p.y + 0.24f) - 0.03f);
        d = -askSmin(-d, max(g, -askBox(p, float3(0.64f, 0.38f, 0.4f), 0.05f)), 0.03f);
        d = askSmin(d, askEll(p - float3(0.0f, 0.42f, 0.0f), float3(0.6f, 0.05f, 0.38f)), 0.05f);
        return askSmin(d, askCyl(p + float3(0.0f, 0.5f, 0.0f), 0.98f, 0.022f, 0.02f), 0.03f);
    }
    case 9: { // question mark
        float2 q = ASK_XY(p) - float2(0.0f, 0.36f);
        float a = atan2(q.y, q.x);
        float d = (a > -1.5708f || a < -2.9f) ? abs(length(q) - 0.36f)
                : min(length(q - float2(0.0f, -0.36f)), length(q - float2(-0.36f, 0.0f)));
        d = length(float2(d, p.z)) - 0.115f;
        d = askSmin(d, askCap(p, float3(0.0f, 0.0f, 0.0f), float3(0.0f, -0.26f, 0.0f), 0.115f), 0.05f);
        return min(d, length(p + float3(0.0f, 0.66f, 0.0f)) - 0.15f);
    }
    case 10: { // suitcase
        float3 q = p + float3(0.0f, 0.12f, 0.0f);
        float d = askBox(q, float3(0.74f, 0.52f, 0.26f), 0.13f);
        d = max(d, -max(abs(abs(p.x) - 0.42f) - 0.03f, -askBox(q, float3(0.7f, 0.48f, 0.22f), 0.1f)));
        return askSmin(d, max(askBox(p - float3(0.0f, 0.5f, 0.0f), float3(0.26f, 0.18f, 0.06f), 0.05f),
                              -askBox(p - float3(0.0f, 0.47f, 0.0f), float3(0.17f, 0.12f, 0.3f), 0.04f)), 0.04f);
    }
    case 11: { // ring: nothing found
        float w = 0.07f * sin(t * 1.3f);
        return askTor(float3(p.x * 1.12f, p.z, p.y), 0.58f + 0.02f * sin(t * 1.7f),
                      0.12f + 0.015f * sin(atan2(p.y, p.x) * 3.0f + t * 1.5f) + w * 0.1f);
    }
    case 12: { // fork
        float d = askCap(p, float3(0.0f, -0.85f, 0.0f), float3(0.0f, 0.05f, 0.0f), 0.06f);
        d = askSmin(d, askEll(p - float3(0.0f, 0.2f, 0.0f), float3(0.24f, 0.16f, 0.06f)), 0.08f);
        for (int i = 0; i < 4; i++) {
            float x = (float(i) - 1.5f) * 0.13f;
            d = askSmin(d, askCap(p, float3(x, 0.24f, 0.0f), float3(x, 0.86f, 0.0f), 0.036f), 0.04f);
        }
        return d;
    }
    case 14: { // Chili's own c, in the opening after an update (NewsFilm)
        float r = length(ASK_XY(p)), th = atan2(p.y, p.x) - 0.82f;
        if (th < -0.12f) th += 6.2832f;
        float s = clamp(th / 5.65f, 0.0f, 1.0f);
        float mid = mix(mix(0.6f, 0.605f, smoothstep(0.0f, 0.5f, s)), 0.842f, smoothstep(0.5f, 1.0f, s));
        float w = s < 0.55f ? 0.243f : mix(0.243f, 0.012f, pow((s - 0.55f) / 0.45f, 0.85f));
        float d = th > 5.65f ? length(p - float3(0.833f, -0.15f, 0.0f)) - 0.012f : length(float2(r - mid, p.z * 1.15f)) - w;
        return askSmin(d, length(p - float3(0.413f, 0.443f, 0.0f)) - 0.243f, 0.03f) * 0.8f;
    }
    default: { // ice cream
        float d = length(p - float3(0.0f, 0.34f, 0.0f)) - 0.44f - 0.02f * sin(p.x * 11.0f) * sin(p.y * 10.0f);
        float c = length(ASK_XZ(p)) - 0.4f * clamp((p.y + 0.95f) / 1.05f, 0.0f, 1.0f);
        return askSmin(d, max(c * 0.92f, max(p.y - 0.1f, -p.y - 0.95f))
                          + 0.012f * sin((p.x + p.y) * 22.0f) * sin((p.x - p.y) * 22.0f), 0.05f);
    }
    }
}

/// The studio it reflects: a big soft window up left, a strip on the right, a chili-red wall low behind.
static float3 askStudio(float3 d, float3 tint) {
    float3 c = mix(float3(0.018f, 0.014f, 0.013f), float3(0.07f, 0.055f, 0.05f), smoothstep(-0.4f, 1.0f, d.y));
    c += smoothstep(0.62f, 0.8f, dot(d, float3(-0.55074f, 0.72097f, 0.42057f))) * float3(2.6f, 2.35f, 2.1f);
    float s = (1.0f - smoothstep(0.1f, 0.2f, abs(d.x - 0.78f))) * (1.0f - smoothstep(0.35f, 0.75f, abs(d.y - 0.12f))) * step(-0.45f, d.z);
    c += s * float3(1.25f, 1.05f, 0.95f);
    c += smoothstep(0.25f, 0.95f, dot(d, float3(0.35968f, -0.12332f, -0.92490f))) * tint;
    c += smoothstep(0.55f, 1.0f, dot(d, float3(-0.95804f, -0.26612f, 0.10645f))) * tint * 0.45f;
    c += smoothstep(0.86f, 0.97f, dot(d, float3(0.66590f, 0.64442f, 0.37591f))) * float3(0.8f, 0.78f, 0.8f);
    return c;
}

/// Where a ray goes in and out of the sphere around everything. x > y when it misses.
static float2 askBounds(float3 ro, float3 rd, float4 b, float grow) {
    float3 oc = ro - ASK_XYZ(b);
    float r = b.w + grow, h = dot(oc, rd), c = dot(oc, oc) - r * r, q = h * h - c;
    if (q < 0.0f) return float2(1.0f, -1.0f);
    q = sqrt(q);
    return float2(max(-h - q, 0.0f), -h + q);
}

struct AskScene {
    constant float4 *u;

    float map(float3 p) const {
        float t = u[uScreen].w;
        float4 S = u[uShape], M = u[uMorph], W = u[uSpin], RP = u[uRipple], RG = u[uRow];
        float d = 1e3f;
        if (S.w > 0.02f) {
            float3 q = (p - ASK_XYZ(S)) / S.w;
            float bd = length(q) - 1.75f;
            if (bd > 0.6f) {
                d = bd * S.w;
            } else {
                float2 a = askTurn(ASK_XZ(q), W.x);
                float2 b = askTurn(float2(a.x, q.y), W.y);
                float3 g = float3(b.x, b.y, a.y);
                int from = int(M.x), to = int(M.y);
                float A = M.z < 0.999f ? form(from, g, t) : 0.0f;
                float B = M.z > 0.001f ? form(to, g, t) : A;
                d = M.z < 0.999f ? mix(A, B, M.z) : B;
                d -= M.w * (0.075f * sin(g.x * 5.0f + t * 4.0f) * sin(g.y * 4.5f - t * 3.3f) * sin(g.z * 5.0f + t * 2.7f) + 0.03f);
                d *= S.w * 0.72f;
            }
        }
        // A touch sends a ring across the metal.
        if (RP.w > 0.002f && d < 0.4f) {
            float l = length(p - ASK_XYZ(RP));
            d -= RP.w * sin(l * 16.0f - W.w) * exp(-l * 1.5f) * 0.5f;
        }
        // Counted things: that many little cups, glasses or bowls, four to a row.
        if (RG.x > 0.5f) {
            float3 c = p - float3(0.0f, RG.y, 0.0f);
            float2 cell = float2(0.72f, 0.66f);
            float2 id = clamp(floor(ASK_XY(c) / cell + float2(0.0f, 0.5f)), float2(-2.0f, -1.0f), float2(1.0f, 1.0f));
            float n = (1.0f - id.y) * 4.0f + id.x + 2.0f;
            // Never one more than the number it's showing, however the spring bounces.
            float s = n < u[uCard].w ? clamp(RG.w - n * 0.55f, 0.0f, 1.0f) : 0.0f;
            s *= 1.0f + 0.4f * sin(s * M_PI_F);
            if (s > 0.03f) {
                float3 e = (c - float3((id.x + 0.5f) * cell.x, id.y * cell.y, 0.0f)) / (0.31f * s);
                float2 r = askTurn(ASK_XZ(e), -0.45f + 0.25f * sin(t * 0.8f + n * 0.6f));
                d = min(d, form(int(RG.z), float3(r.x, e.y, r.y), t) * 0.31f * s * 0.75f);
            } else {
                d = min(d, 0.3f);
            }
        }
        for (int i = 0; i < 4; i++) {
            float4 b = u[uPeople + i];
            if (b.w < 0.02f) continue;
            float3 e = (p - ASK_XYZ(b)) / b.w;
            float bd = length(e) - 1.1f;
            d = min(d, (bd > 0.3f ? bd : askForm(5, e, t)) * b.w * 0.85f);
        }
        for (int i = 0; i < 12; i++) {
            float4 b = u[uDrops + i];
            if (b.w < 0.004f) continue;
            d = askSmin(d, length(p - ASK_XYZ(b)) - b.w, W.z);
        }
        return d;
    }

    /// The photo card needs its own size, so it's drawn here; everything else is askForm.
    float form(int k, float3 p, float t) const {
        if (k == 6) return askBox(p, ASK_XYZ(u[uCard]), 0.16f);
        return askForm(k, p, t);
    }

    float3 normal(float3 p, float e) const {
        float3 a = float3(e, -e, -e), b = float3(-e, -e, e), c = float3(-e, e, -e), d = float3(e, e, e);
        return normalize(a * map(p + a) + b * map(p + b) + c * map(p + c) + d * map(p + d));
    }

    float shadow(float3 p, float3 l) const {
        // The soft edge reaches a little past the thing itself, so the sphere is grown by as much.
        float2 near = askBounds(p, l, u[uBounds], 0.5f);
        if (near.x > near.y) return 1.0f;
        float r = 1.0f, s = max(0.03f, near.x);
        for (int i = 0; i < 26; i++) {
            float h = map(p + l * s);
            r = min(r, 9.0f * h / s);
            s += clamp(h, 0.03f, 0.3f);
            if (r < 0.005f || s > min(5.0f, near.y)) break;
        }
        r = clamp(r, 0.0f, 1.0f);
        return r * r * (3.0f - 2.0f * r);
    }

    float occlusion(float3 p, float3 n) const {
        float4 b = u[uBounds];
        if (length(p - ASK_XYZ(b)) > b.w + 1.0f) return 1.0f;
        float a = 0.0f, w = 1.0f;
        for (int i = 1; i < 5; i++) {
            float h = 0.05f * float(i) * float(i) * 0.55f + 0.02f;
            a += (h - map(p + n * h)) * w;
            w *= 0.6f;
        }
        return clamp(1.0f - 1.6f * a, 0.0f, 1.0f);
    }

    /// How far along the ray something is, or -1.
    float march(float3 ro, float3 rd, int steps, float reach) const {
        float2 near = askBounds(ro, rd, u[uBounds], 0.05f);
        if (near.x > near.y || near.x > reach) return -1.0f;
        float s = max(0.02f, near.x);
        for (int i = 0; i < steps; i++) {
            float h = map(ro + rd * s);
            if (h < 0.0009f * s) return s;
            s += h * 0.82f;
            if (s > min(reach, near.y)) return -1.0f;
        }
        return s;
    }

    float3 pool(float3 p) const {
        float4 V = u[uCamera];
        float d = length((ASK_XZ(p) - float2(V.x * 0.25f, -0.2f)) * float2(0.62f, 0.55f));
        return mix(askGround, float3(0.2f, 0.135f, 0.105f) * V.w + askGround * (1.0f - V.w), 1.0f - smoothstep(0.0f, 1.5f, d));
    }

    float3 floorColour(float3 p) const {
        float a = occlusion(p, float3(0.0f, 1.0f, 0.0f));
        float s = shadow(p + float3(0.0f, 0.004f, 0.0f), askLight);
        return mix(askGround * 0.55f, pool(p), mix(0.28f, 1.0f, s) * mix(0.35f, 1.0f, a));
    }

    float3 metal(float3 p, float3 rd, float3 n, bool full, texture2d<float> photo, sampler smp) const {
        float4 S = u[uShape], PT = u[uPhoto], C = u[uCard];
        float3 tint = ASK_XYZ(u[uTint]);
        float t = u[uScreen].w;
        float3 r = reflect(rd, n);
        float fr = pow(clamp(1.0f + dot(n, rd), 0.0f, 1.0f), 4.0f);
        float a = full ? occlusion(p, n) : 1.0f;
        float3 c = askStudio(r, tint) * mix(float3(0.93f, 0.84f, 0.8f), float3(1.0f), fr);
        if (full) {
            float h = -1.0f;
            // It mirrors itself, except while the drops are flying: nobody could see it, and it's the dearest part.
            if ((S.w > 0.1f && u[uDrops + 3].w < 0.03f) || u[uRow].x > 0.5f || u[uPeople].w > 0.02f)
                h = march(p + n * 0.015f, r, 16, 2.2f);
            if (h >= 0.0f) {
                float3 q = p + r * h;
                c = askStudio(reflect(r, normal(q, 0.0012f)), tint) * 0.62f;
            } else if (r.y < -0.02f) {
                c = mix(c, pool(p + r * (-p.y / r.y)) * 1.3f, 0.7f);
            }
        }
        c = c * mix(0.35f, 1.0f, a) + float3(0.03f, 0.012f, 0.012f);
        // The photo comes up through the metal, and settles as the surface goes still.
        if (PT.x > 0.01f) {
            float2 w = (ASK_XY(p) - ASK_XY(S)) / (2.0f * ASK_XY(C) * max(S.w, 0.01f)) + float2(0.5f);
            float edge = smoothstep(0.0f, 0.05f, min(min(w.x, 1.0f - w.x), min(w.y, 1.0f - w.y)));
            float k = PT.x * smoothstep(0.2f, 0.7f, n.z) * edge;
            float2 v = (w - float2(0.5f)) * float2(PT.z, PT.w) + float2(0.5f) + ASK_XY(n) * 0.35f * PT.y
                     + 0.03f * PT.y * float2(sin(w.y * 17.0f + t * 5.0f), cos(w.x * 15.0f - t * 4.0f));
            float4 px = photo.sample(smp, float2(v.x, 1.0f - v.y), level(0.0f));
            float3 ph = pow(ASK_XYZ(px), float3(1.7f)) * 1.25f;
            c = mix(c, ph + c * 0.35f * PT.y, k);
        }
        return c;
    }

    /// One pixel: colour, and how out of focus it is (0.5 is sharp).
    float4 pixel(float2 at, texture2d<float> photo, sampler smp) const {
        float4 R = u[uScreen], V = u[uCamera];
        float2 q = float2(at.x - R.x * 0.5f, R.y * 0.5f - at.y) / R.z;
        q.y -= V.y;
        float3 ro = float3(V.x * 0.32f, 2.35f, 6.0f), ta = float3(V.x * 0.1f, 1.2f, 0.0f);
        float3 f = normalize(ta - ro), r = normalize(cross(f, float3(0.0f, 1.0f, 0.0f))), up = cross(r, f);
        float3 rd = normalize(f * 660.0f + r * q.x + up * q.y);
        float px = 1.0f / (660.0f * R.z);           // how wide a pixel is, one unit away
        float fl = rd.y < 0.0f ? -ro.y / rd.y : 1e3f;

        // March, remembering the closest near miss, so the silhouette is smoothed by the shape itself.
        float sd = 14.5f, cs = 1e3f, cz = 0.0f;
        float2 in = askBounds(ro, rd, u[uBounds], 0.06f);
        if (in.x < in.y) {
            sd = max(0.02f, in.x);
            bool hit = false;
            for (int i = 0; i < 96; i++) {
                float e = map(ro + rd * sd);
                if (e < 0.0009f * sd) { hit = true; break; }
                float k = e / (sd * px);
                if (k < cs) { cs = k; cz = sd; }
                sd += e * 0.82f;
                if (sd > in.y) { sd = 14.5f; break; }
            }
            if (hit || sd < 14.0f) cs = 1e3f;
        }
        float e = max(0.0012f, 0.6f * px * min(sd, (cz > 0.0f && cs < 1.0f) ? cz : sd));
        float3 c = askGround;
        float z = 14.0f;
        if (sd > 14.0f || sd > fl) {
            if (fl < 14.0f) {
                z = fl;
                float3 p = ro + rd * fl;
                c = floorColour(p);
                float3 m = reflect(rd, float3(0.0f, 1.0f, 0.0f));
                float3 o = p + float3(0.0f, 0.01f, 0.0f);
                float h = march(o, m, 30, 3.0f);
                if (h >= 0.0f) {
                    float3 pp = o + m * h;
                    float fr = 0.05f + 0.5f * pow(1.0f + rd.y, 5.0f);
                    c += metal(pp, m, normal(pp, e), false, photo, smp) * fr * 0.55f * exp(-h * 1.4f);
                }
            }
        } else {
            z = sd;
            float3 p = ro + rd * sd;
            c = metal(p, rd, normal(p, e), true, photo, smp);
        }
        if (cs < 1.0f && cz < fl) {
            float3 p = ro + rd * cz;
            float3 n = normal(p, e);
            n = normalize(n - rd * max(dot(n, rd) + 0.04f, 0.0f));
            c = mix(metal(p, rd, n, false, photo, smp), c, cs);
            z = cs > 0.5f ? z : cz;
        }
        float coc = clamp((z - V.z) * 0.32f, -1.0f, 1.0f);
        c = c * (float3(1.0f) + c * 0.12f) / (float3(1.0f) + c * 0.62f);
        // A touch of noise here, before it's stored in eight bits, so the dark floor doesn't band.
        float g = fract(sin(dot(at, float2(12.9898f, 78.233f))) * 43758.5453f) - 0.5f;
        c = pow(max(c, float3(0.0f)), float3(0.86f)) + float3(g / 255.0f);
        return float4(c.x, c.y, c.z, coc * 0.5f + 0.5f);
    }
};

static float askLuma(float3 c) { return dot(c, float3(0.3f, 0.59f, 0.11f)); }
static float3 askTap(texture2d<float> a, sampler s, float2 u) { float4 c = a.sample(s, u, level(0.0f)); return ASK_XYZ(c); }

/// Smooths what the silhouette can't: edges inside the metal, where one reflection meets another.
static float4 askSmooth(texture2d<float> A, sampler s, float2 u, float2 e) {
    float4 m = A.sample(s, u, level(0.0f));
    float a = askLuma(askTap(A, s, u + float2(-0.5f, -0.5f) * e)), b = askLuma(askTap(A, s, u + float2(0.5f, -0.5f) * e));
    float c = askLuma(askTap(A, s, u + float2(-0.5f, 0.5f) * e)), d = askLuma(askTap(A, s, u + float2(0.5f, 0.5f) * e));
    float M = askLuma(ASK_XYZ(m)), lo = min(M, min(min(a, b), min(c, d))), hi = max(M, max(max(a, b), max(c, d)));
    if (hi - lo < 0.04f) return m;
    float2 g = float2(-((a + b) - (c + d)), (a + c) - (b + d));
    g = clamp(g / (min(abs(g.x), abs(g.y)) + 0.02f), float2(-6.0f), float2(6.0f)) * e;
    float3 x = 0.5f * (askTap(A, s, u - g * 0.1667f) + askTap(A, s, u + g * 0.1667f));
    float3 y = x * 0.5f + 0.25f * (askTap(A, s, u - g * 0.5f) + askTap(A, s, u + g * 0.5f));
    float l = askLuma(y);
    float3 o = (l < lo || l > hi) ? x : y;
    return float4(o.x, o.y, o.z, m.w);
}

/// Depth of field: a wide gather, each point taking as much blur as it asks for. Then the edges fall away into the ground.
static float4 askFinishPixel(float2 at, constant float4 *u, texture2d<float> A, sampler s) {
    float2 R = ASK_XY(u[uScreen]), uv = at / R;
    float px = u[uScreen].z;
    float4 c = askSmooth(A, s, uv, float2(1.0f) / R);
    float cc = abs(c.w * 2.0f - 1.0f), w = 1.0f;
    float3 sum = ASK_XYZ(c);
    for (int i = 1; i < 44; i++) {
        float r = sqrt(float(i) / 44.0f) * 9.0f * px, a = float(i) * 2.39996f;
        float4 q = A.sample(s, uv + float2(cos(a), sin(a)) * r / R, level(0.0f));
        float k = abs(q.w * 2.0f - 1.0f);
        if (q.w > c.w + 0.02f) k = min(k, cc);
        float m = smoothstep(r - 1.5f * px, r + 1.0f * px, k * 9.0f * px);
        sum += mix(sum / w, ASK_XYZ(q), m);
        w += 1.0f;
    }
    sum = sum / w;
    float2 v = (uv - float2(0.5f)) * 2.0f;
    float e = (1.0f - smoothstep(0.62f, 1.0f, abs(v.y))) * (1.0f - smoothstep(0.8f, 1.04f, abs(v.x)));
    float g = fract(sin(dot(at + float2(u[uFinish].y * 61.0f), float2(12.9898f, 78.233f))) * 43758.5453f) - 0.5f;
    // No grain where it has faded out, so the view's edge can't be told from the page behind it.
    float show = e * u[uFinish].x;
    sum = mix(askGround, sum, show) + float3(g * 0.011f * show);
    return float4(sum.x, sum.y, sum.z, 1.0f);
}

// MARK: - Entry points

struct AskCorner { float4 at [[position]]; };

vertex AskCorner askVertex(uint i [[vertex_id]]) {
    AskCorner o;
    o.at = float4(i == 1 ? 3.0f : -1.0f, i == 2 ? 3.0f : -1.0f, 0.0f, 1.0f);
    return o;
}

fragment float4 askShape(AskCorner in [[stage_in]], constant float4 *u [[buffer(0)]], texture2d<float> photo [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    AskScene s = { u };
    return s.pixel(float2(in.at.x, in.at.y), photo, smp);
}

fragment float4 askFinish(AskCorner in [[stage_in]], constant float4 *u [[buffer(0)]], texture2d<float> scene [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    return askFinishPixel(float2(in.at.x, in.at.y), u, scene, smp);
}
