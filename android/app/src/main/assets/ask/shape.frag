#version 300 es
// AskShape.metal, turned into OpenGL ES 3 line for line. What the numbers in u[] mean is at the top of that file and in AskMotion.uniforms.
precision highp float;
precision highp int;
precision highp sampler2D;
uniform vec4 u[28];
out vec4 colour;
uniform sampler2D photo;
const vec3 askGround = vec3(0.035, 0.027, 0.024);
const vec3 askLight = vec3(-0.44544, 0.76615, 0.46325);
#define ASK_XY(p) vec2((p).x, (p).y)
#define ASK_XZ(p) vec2((p).x, (p).z)
#define ASK_XYZ(p) vec3((p).x, (p).y, (p).z)

float askSmin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * h * k / 6.0;
}
vec2 askTurn(vec2 v, float a) {
    float c = cos(a), s = sin(a);
    return vec2(c * v.x + s * v.y, -s * v.x + c * v.y);
}
float askEll(vec3 p, vec3 r) {
    float k0 = length(p / r), k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-4);
}
float askCap(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)) - r;
}
float askCyl(vec3 p, float r, float h, float e) {
    vec2 d = vec2(length(ASK_XZ(p)) - r + e, abs(p.y) - h + e);
    return min(max(d.x, d.y), 0.0) + length(max(d, vec2(0.0))) - e;
}
float askBox(vec3 p, vec3 b, float e) {
    vec3 q = abs(p) - b + vec3(e);
    return length(max(q, vec3(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - e;
}
float askTor(vec3 p, float a, float b) {
    return length(vec2(length(ASK_XZ(p)) - a, p.y)) - b;
}
float askTri(vec2 p, vec2 q) {
    p.x = abs(p.x);
    vec2 a = p - q * clamp(dot(p, q) / dot(q, q), 0.0, 1.0);
    vec2 b = p - q * vec2(clamp(p.x / q.x, 0.0, 1.0), 1.0);
    float k = sign(q.y), d = min(dot(a, a), dot(b, b));
    float s = max(k * (p.x * q.y - p.y * q.x), k * (p.y - q.y));
    return sqrt(d) * sign(s);
}
float askSlab(vec3 p, float d, float h, float e) {
    vec2 w = vec2(d + e, abs(p.z) - h + e);
    return min(max(w.x, w.y), 0.0) + length(max(w, vec2(0.0))) - e;
}

/// The shapes. Numbers match AskForm, except 14.
float askForm(int k, vec3 p, float t) {
    switch (k) {
    case 0: { // a drop of metal, breathing
        float w = t * 1.1;
        float n = 0.085 * sin(p.x * 2.9 + w) * sin(p.y * 2.6 - w * 0.8) * sin(p.z * 3.1 + w * 0.6)
                + 0.045 * sin(p.y * 4.7 + w * 1.6 + p.x * 2.0) * sin(p.z * 3.7 - w)
                + 0.02 * sin(p.x * 9.0 - w * 2.1 + p.y * 6.0);
        return length(p / vec3(1.0, 1.0 + 0.05 * sin(t * 1.7), 1.0)) - 0.68 - n;
    }
    case 1: { // cup and saucer
        vec3 q = p + vec3(0.1, 0.0, 0.0);
        float r = 0.47 + 0.09 * q.y;
        float d = max(askCyl(q, r + 0.03, 0.42, 0.13), -askCyl(q - vec3(0.0, 0.2, 0.0), r - 0.06, 0.42, 0.08));
        vec3 h = vec3(q.x - 0.55, q.z, q.y - 0.03);
        d = askSmin(d, max(askTor(h, 0.22, 0.06), -(q.x - 0.44)), 0.09);
        d = min(d, askCyl(q - vec3(0.0, 0.2, 0.0), r - 0.03, 0.02, 0.01));
        return askSmin(d, askCyl(p + vec3(0.1, 0.5, 0.0), 0.78, 0.022, 0.02), 0.035);
    }
    case 2: { // bowl with chopsticks
        vec3 q = p - vec3(0.0, 0.2, 0.0);
        float l = length(q), d = max(abs(l - 0.74) - 0.04, q.y);
        d = askSmin(d, askCyl(p + vec3(0.0, 0.56, 0.0), 0.28, 0.07, 0.04), 0.09);
        d = min(d, max(l - 0.72, q.y + 0.13 + 0.02 * sin(p.x * 22.0 + 3.0 * sin(p.z * 9.0))));
        d = askSmin(d, askCap(p, vec3(-0.35, 0.1, 0.1), vec3(0.88, 0.86, -0.12), 0.03), 0.02);
        return askSmin(d, askCap(p, vec3(-0.22, 0.1, 0.22), vec3(0.95, 0.76, 0.02), 0.03), 0.02);
    }
    case 3: { // coupe
        vec3 q = p - vec3(0.0, 0.52, 0.0);
        float d = max(abs(askEll(q, vec3(0.62, 0.46, 0.62))) - 0.026, q.y);
        d = min(d, max(askEll(q, vec3(0.6, 0.44, 0.6)), q.y + 0.1));
        d = askSmin(d, askCap(p, vec3(0.0, 0.06, 0.0), vec3(0.0, -0.64, 0.0), 0.035), 0.1);
        d = askSmin(d, askCyl(p + vec3(0.0, 0.72, 0.0), 0.4, 0.02, 0.02), 0.1);
        return min(d, length(p - vec3(0.2, 0.47, 0.12)) - 0.085);
    }
    case 4: { // map pin
        vec3 q = p - vec3(0.0, 0.22, 0.0);
        float d = length(q) - 0.52, a = length(ASK_XZ(p)) - 0.45 * clamp((p.y + 0.8) / 0.86, 0.0, 1.0);
        d = askSmin(d, max(a * 0.86, max(p.y - 0.1, -p.y - 0.8)), 0.16);
        return -askSmin(-d, length(ASK_XY(q)) - 0.2, 0.06);
    }
    case 5: { // person
        float d = length(p - vec3(0.0, 0.4, 0.0)) - 0.31;
        return askSmin(d, max(askEll(p + vec3(0.0, 0.52, 0.0), vec3(0.6, 0.62, 0.4)), -p.y - 0.62), 0.04);
    }
    case 7: { // slice of pizza
        float d = askSlab(p, askTri(vec2(p.x, p.y + 0.78), vec2(0.56, 1.26)), 0.07, 0.05);
        d = askSmin(d, askCap(p, vec3(-0.55, 0.52, 0.0), vec3(0.55, 0.52, 0.0), 0.13), 0.06);
        d = askSmin(d, askEll(p - vec3(-0.2, 0.2, 0.07), vec3(0.13, 0.13, 0.05)), 0.03);
        d = askSmin(d, askEll(p - vec3(0.2, 0.08, 0.07), vec3(0.13, 0.13, 0.05)), 0.03);
        return askSmin(d, askEll(p - vec3(-0.02, -0.24, 0.07), vec3(0.13, 0.13, 0.05)), 0.03);
    }
    case 8: { // cake on a plate
        float d = askBox(p, vec3(0.68, 0.42, 0.44), 0.07);
        float g = min(abs(p.y - 0.02) - 0.03, abs(p.y + 0.24) - 0.03);
        d = -askSmin(-d, max(g, -askBox(p, vec3(0.64, 0.38, 0.4), 0.05)), 0.03);
        d = askSmin(d, askEll(p - vec3(0.0, 0.42, 0.0), vec3(0.6, 0.05, 0.38)), 0.05);
        return askSmin(d, askCyl(p + vec3(0.0, 0.5, 0.0), 0.98, 0.022, 0.02), 0.03);
    }
    case 9: { // question mark
        vec2 q = ASK_XY(p) - vec2(0.0, 0.36);
        float a = atan(q.y, q.x);
        float d = (a > -1.5708 || a < -2.9) ? abs(length(q) - 0.36)
                : min(length(q - vec2(0.0, -0.36)), length(q - vec2(-0.36, 0.0)));
        d = length(vec2(d, p.z)) - 0.115;
        d = askSmin(d, askCap(p, vec3(0.0, 0.0, 0.0), vec3(0.0, -0.26, 0.0), 0.115), 0.05);
        return min(d, length(p + vec3(0.0, 0.66, 0.0)) - 0.15);
    }
    case 10: { // suitcase
        vec3 q = p + vec3(0.0, 0.12, 0.0);
        float d = askBox(q, vec3(0.74, 0.52, 0.26), 0.13);
        d = max(d, -max(abs(abs(p.x) - 0.42) - 0.03, -askBox(q, vec3(0.7, 0.48, 0.22), 0.1)));
        return askSmin(d, max(askBox(p - vec3(0.0, 0.5, 0.0), vec3(0.26, 0.18, 0.06), 0.05),
                              -askBox(p - vec3(0.0, 0.47, 0.0), vec3(0.17, 0.12, 0.3), 0.04)), 0.04);
    }
    case 11: { // ring: nothing found
        float w = 0.07 * sin(t * 1.3);
        return askTor(vec3(p.x * 1.12, p.z, p.y), 0.58 + 0.02 * sin(t * 1.7),
                      0.12 + 0.015 * sin(atan(p.y, p.x) * 3.0 + t * 1.5) + w * 0.1);
    }
    case 12: { // fork
        float d = askCap(p, vec3(0.0, -0.85, 0.0), vec3(0.0, 0.05, 0.0), 0.06);
        d = askSmin(d, askEll(p - vec3(0.0, 0.2, 0.0), vec3(0.24, 0.16, 0.06)), 0.08);
        for (int i = 0; i < 4; i++) {
            float x = (float(i) - 1.5) * 0.13;
            d = askSmin(d, askCap(p, vec3(x, 0.24, 0.0), vec3(x, 0.86, 0.0), 0.036), 0.04);
        }
        return d;
    }
    case 14: { // Chili's own c, in the opening after an update (NewsFilm)
        float r = length(ASK_XY(p)), th = atan(p.y, p.x) - 0.82;
        if (th < -0.12) th += 6.2832;
        float s = clamp(th / 5.65, 0.0, 1.0);
        float mid = mix(mix(0.6, 0.605, smoothstep(0.0, 0.5, s)), 0.842, smoothstep(0.5, 1.0, s));
        float w = s < 0.55 ? 0.243 : mix(0.243, 0.012, pow((s - 0.55) / 0.45, 0.85));
        float d = th > 5.65 ? length(p - vec3(0.833, -0.15, 0.0)) - 0.012 : length(vec2(r - mid, p.z * 1.15)) - w;
        return askSmin(d, length(p - vec3(0.413, 0.443, 0.0)) - 0.243, 0.03) * 0.8;
    }
    default: { // ice cream
        float d = length(p - vec3(0.0, 0.34, 0.0)) - 0.44 - 0.02 * sin(p.x * 11.0) * sin(p.y * 10.0);
        float c = length(ASK_XZ(p)) - 0.4 * clamp((p.y + 0.95) / 1.05, 0.0, 1.0);
        return askSmin(d, max(c * 0.92, max(p.y - 0.1, -p.y - 0.95))
                          + 0.012 * sin((p.x + p.y) * 22.0) * sin((p.x - p.y) * 22.0), 0.05);
    }
    }
}

/// The studio it reflects: a big soft window up left, a strip on the right, a chili-red wall low behind.
vec3 askStudio(vec3 d, vec3 tint) {
    vec3 c = mix(vec3(0.018, 0.014, 0.013), vec3(0.07, 0.055, 0.05), smoothstep(-0.4, 1.0, d.y));
    c += smoothstep(0.62, 0.8, dot(d, vec3(-0.55074, 0.72097, 0.42057))) * vec3(2.6, 2.35, 2.1);
    float s = (1.0 - smoothstep(0.1, 0.2, abs(d.x - 0.78))) * (1.0 - smoothstep(0.35, 0.75, abs(d.y - 0.12))) * step(-0.45, d.z);
    c += s * vec3(1.25, 1.05, 0.95);
    c += smoothstep(0.25, 0.95, dot(d, vec3(0.35968, -0.12332, -0.92490))) * tint;
    c += smoothstep(0.55, 1.0, dot(d, vec3(-0.95804, -0.26612, 0.10645))) * tint * 0.45;
    c += smoothstep(0.86, 0.97, dot(d, vec3(0.66590, 0.64442, 0.37591))) * vec3(0.8, 0.78, 0.8);
    return c;
}

/// Where a ray goes in and out of the sphere around everything. x > y when it misses.
vec2 askBounds(vec3 ro, vec3 rd, vec4 b, float grow) {
    vec3 oc = ro - ASK_XYZ(b);
    float r = b.w + grow, h = dot(oc, rd), c = dot(oc, oc) - r * r, q = h * h - c;
    if (q < 0.0) return vec2(1.0, -1.0);
    q = sqrt(q);
    return vec2(max(-h - q, 0.0), -h + q);
}

float sceneMap(vec3 p); float form(int k, vec3 p, float t);

float sceneMap(vec3 p) {
    float t = u[0].w;
    vec4 S = u[3], M = u[5], W = u[6], RP = u[7], RG = u[8];
    float d = 1e3;
    if (S.w > 0.02) {
        vec3 q = (p - ASK_XYZ(S)) / S.w;
        float bd = length(q) - 1.75;
        if (bd > 0.6) {
            d = bd * S.w;
        } else {
            vec2 a = askTurn(ASK_XZ(q), W.x);
            vec2 b = askTurn(vec2(a.x, q.y), W.y);
            vec3 g = vec3(b.x, b.y, a.y);
            int from = int(M.x), to = int(M.y);
            float A = M.z < 0.999 ? form(from, g, t) : 0.0;
            float B = M.z > 0.001 ? form(to, g, t) : A;
            d = M.z < 0.999 ? mix(A, B, M.z) : B;
            d -= M.w * (0.075 * sin(g.x * 5.0 + t * 4.0) * sin(g.y * 4.5 - t * 3.3) * sin(g.z * 5.0 + t * 2.7) + 0.03);
            d *= S.w * 0.72;
        }
    }
    // A touch sends a ring across the metal.
    if (RP.w > 0.002 && d < 0.4) {
        float l = length(p - ASK_XYZ(RP));
        d -= RP.w * sin(l * 16.0 - W.w) * exp(-l * 1.5) * 0.5;
    }
    // Counted things: that many little cups, glasses or bowls, four to a row.
    if (RG.x > 0.5) {
        vec3 c = p - vec3(0.0, RG.y, 0.0);
        vec2 cell = vec2(0.72, 0.66);
        vec2 id = clamp(floor(ASK_XY(c) / cell + vec2(0.0, 0.5)), vec2(-2.0, -1.0), vec2(1.0, 1.0));
        float n = (1.0 - id.y) * 4.0 + id.x + 2.0;
        // Never one more than the number it's showing, however the spring bounces.
        float s = n < u[4].w ? clamp(RG.w - n * 0.55, 0.0, 1.0) : 0.0;
        s *= 1.0 + 0.4 * sin(s * 3.14159265);
        if (s > 0.03) {
            vec3 e = (c - vec3((id.x + 0.5) * cell.x, id.y * cell.y, 0.0)) / (0.31 * s);
            vec2 r = askTurn(ASK_XZ(e), -0.45 + 0.25 * sin(t * 0.8 + n * 0.6));
            d = min(d, form(int(RG.z), vec3(r.x, e.y, r.y), t) * 0.31 * s * 0.75);
        } else {
            d = min(d, 0.3);
        }
    }
    for (int i = 0; i < 4; i++) {
        vec4 b = u[12 + i];
        if (b.w < 0.02) continue;
        vec3 e = (p - ASK_XYZ(b)) / b.w;
        float bd = length(e) - 1.1;
        d = min(d, (bd > 0.3 ? bd : askForm(5, e, t)) * b.w * 0.85);
    }
    for (int i = 0; i < 12; i++) {
        vec4 b = u[16 + i];
        if (b.w < 0.004) continue;
        d = askSmin(d, length(p - ASK_XYZ(b)) - b.w, W.z);
    }
    return d;
}

/// The photo card needs its own size, so it's drawn here; everything else is askForm.
float form(int k, vec3 p, float t) {
    if (k == 6) return askBox(p, ASK_XYZ(u[4]), 0.16);
    return askForm(k, p, t);
}

vec3 scNormal(vec3 p, float e) {
    vec3 a = vec3(e, -e, -e), b = vec3(-e, -e, e), c = vec3(-e, e, -e), d = vec3(e, e, e);
    return normalize(a * sceneMap(p + a) + b * sceneMap(p + b) + c * sceneMap(p + c) + d * sceneMap(p + d));
}

float scShadow(vec3 p, vec3 l) {
    // The soft edge reaches a little past the thing itself, so the sphere is grown by as much.
    vec2 near = askBounds(p, l, u[10], 0.5);
    if (near.x > near.y) return 1.0;
    float r = 1.0, s = max(0.03, near.x);
    for (int i = 0; i < 26; i++) {
        float h = sceneMap(p + l * s);
        r = min(r, 9.0 * h / s);
        s += clamp(h, 0.03, 0.3);
        if (r < 0.005 || s > min(5.0, near.y)) break;
    }
    r = clamp(r, 0.0, 1.0);
    return r * r * (3.0 - 2.0 * r);
}

float scOcclusion(vec3 p, vec3 n) {
    vec4 b = u[10];
    if (length(p - ASK_XYZ(b)) > b.w + 1.0) return 1.0;
    float a = 0.0, w = 1.0;
    for (int i = 1; i < 5; i++) {
        float h = 0.05 * float(i) * float(i) * 0.55 + 0.02;
        a += (h - sceneMap(p + n * h)) * w;
        w *= 0.6;
    }
    return clamp(1.0 - 1.6 * a, 0.0, 1.0);
}

/// How far along the ray something is, or -1.
float scMarch(vec3 ro, vec3 rd, int steps, float reach) {
    vec2 near = askBounds(ro, rd, u[10], 0.05);
    if (near.x > near.y || near.x > reach) return -1.0;
    float s = max(0.02, near.x);
    for (int i = 0; i < steps; i++) {
        float h = sceneMap(ro + rd * s);
        if (h < 0.0009 * s) return s;
        s += h * 0.82;
        if (s > min(reach, near.y)) return -1.0;
    }
    return s;
}

vec3 scPool(vec3 p) {
    vec4 V = u[1];
    float d = length((ASK_XZ(p) - vec2(V.x * 0.25, -0.2)) * vec2(0.62, 0.55));
    return mix(askGround, vec3(0.2, 0.135, 0.105) * V.w + askGround * (1.0 - V.w), 1.0 - smoothstep(0.0, 1.5, d));
}

vec3 floorColour(vec3 p) {
    float a = scOcclusion(p, vec3(0.0, 1.0, 0.0));
    float s = scShadow(p + vec3(0.0, 0.004, 0.0), askLight);
    return mix(askGround * 0.55, scPool(p), mix(0.28, 1.0, s) * mix(0.35, 1.0, a));
}

vec3 scMetal(vec3 p, vec3 rd, vec3 n, bool full) {
    vec4 S = u[3], PT = u[9], C = u[4];
    vec3 tint = ASK_XYZ(u[2]);
    float t = u[0].w;
    vec3 r = reflect(rd, n);
    float fr = pow(clamp(1.0 + dot(n, rd), 0.0, 1.0), 4.0);
    float a = full ? scOcclusion(p, n) : 1.0;
    vec3 c = askStudio(r, tint) * mix(vec3(0.93, 0.84, 0.8), vec3(1.0), fr);
    if (full) {
        float h = -1.0;
        // It mirrors itself, except while the drops are flying: nobody could see it, and it's the dearest part.
        if ((S.w > 0.1 && u[16 + 3].w < 0.03) || u[8].x > 0.5 || u[12].w > 0.02)
            h = scMarch(p + n * 0.015, r, 16, 2.2);
        if (h >= 0.0) {
            vec3 q = p + r * h;
            c = askStudio(reflect(r, scNormal(q, 0.0012)), tint) * 0.62;
        } else if (r.y < -0.02) {
            c = mix(c, scPool(p + r * (-p.y / r.y)) * 1.3, 0.7);
        }
    }
    c = c * mix(0.35, 1.0, a) + vec3(0.03, 0.012, 0.012);
    // The photo comes up through the metal, and settles as the surface goes still.
    if (PT.x > 0.01) {
        vec2 w = (ASK_XY(p) - ASK_XY(S)) / (2.0 * ASK_XY(C) * max(S.w, 0.01)) + vec2(0.5);
        float edge = smoothstep(0.0, 0.05, min(min(w.x, 1.0 - w.x), min(w.y, 1.0 - w.y)));
        float k = PT.x * smoothstep(0.2, 0.7, n.z) * edge;
        vec2 v = (w - vec2(0.5)) * vec2(PT.z, PT.w) + vec2(0.5) + ASK_XY(n) * 0.35 * PT.y
                 + 0.03 * PT.y * vec2(sin(w.y * 17.0 + t * 5.0), cos(w.x * 15.0 - t * 4.0));
        vec4 px = textureLod(photo, vec2(v.x, 1.0 - v.y), 0.0);
        vec3 ph = pow(ASK_XYZ(px), vec3(1.7)) * 1.25;
        c = mix(c, ph + c * 0.35 * PT.y, k);
    }
    return c;
}

/// One pixel: colour, and how out of focus it is (0.5 is sharp).
vec4 scPixel(vec2 at) {
    vec4 R = u[0], V = u[1];
    vec2 q = vec2(at.x - R.x * 0.5, R.y * 0.5 - at.y) / R.z;
    q.y -= V.y;
    vec3 ro = vec3(V.x * 0.32, 2.35, 6.0), ta = vec3(V.x * 0.1, 1.2, 0.0);
    vec3 f = normalize(ta - ro), r = normalize(cross(f, vec3(0.0, 1.0, 0.0))), up = cross(r, f);
    vec3 rd = normalize(f * 660.0 + r * q.x + up * q.y);
    float px = 1.0 / (660.0 * R.z);           // how wide a pixel is, one unit away
    float fl = rd.y < 0.0 ? -ro.y / rd.y : 1e3;

    // March, remembering the closest near miss, so the silhouette is smoothed by the shape itself.
    float sd = 14.5, cs = 1e3, cz = 0.0;
    vec2 inn = askBounds(ro, rd, u[10], 0.06);
    if (inn.x < inn.y) {
        sd = max(0.02, inn.x);
        bool hit = false;
        for (int i = 0; i < 96; i++) {
            float e = sceneMap(ro + rd * sd);
            if (e < 0.0009 * sd) { hit = true; break; }
            float k = e / (sd * px);
            if (k < cs) { cs = k; cz = sd; }
            sd += e * 0.82;
            if (sd > inn.y) { sd = 14.5; break; }
        }
        if (hit || sd < 14.0) cs = 1e3;
    }
    float e = max(0.0012, 0.6 * px * min(sd, (cz > 0.0 && cs < 1.0) ? cz : sd));
    vec3 c = askGround;
    float z = 14.0;
    if (sd > 14.0 || sd > fl) {
        if (fl < 14.0) {
            z = fl;
            vec3 p = ro + rd * fl;
            c = floorColour(p);
            vec3 m = reflect(rd, vec3(0.0, 1.0, 0.0));
            vec3 o = p + vec3(0.0, 0.01, 0.0);
            float h = scMarch(o, m, 30, 3.0);
            if (h >= 0.0) {
                vec3 pp = o + m * h;
                float fr = 0.05 + 0.5 * pow(1.0 + rd.y, 5.0);
                c += scMetal(pp, m, scNormal(pp, e), false) * fr * 0.55 * exp(-h * 1.4);
            }
        }
    } else {
        z = sd;
        vec3 p = ro + rd * sd;
        c = scMetal(p, rd, scNormal(p, e), true);
    }
    if (cs < 1.0 && cz < fl) {
        vec3 p = ro + rd * cz;
        vec3 n = scNormal(p, e);
        n = normalize(n - rd * max(dot(n, rd) + 0.04, 0.0));
        c = mix(scMetal(p, rd, n, false), c, cs);
        z = cs > 0.5 ? z : cz;
    }
    float coc = clamp((z - V.z) * 0.32, -1.0, 1.0);
    c = c * (vec3(1.0) + c * 0.12) / (vec3(1.0) + c * 0.62);
    // A touch of noise here, before it's stored in eight bits, so the dark floor doesn't band.
    float g = fract(sin(dot(at, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
    c = pow(max(c, vec3(0.0)), vec3(0.86)) + vec3(g / 255.0);
    return vec4(c.x, c.y, c.z, coc * 0.5 + 0.5);
}

void main() { colour = scPixel(vec2(gl_FragCoord.x, u[0].y - gl_FragCoord.y)); }
