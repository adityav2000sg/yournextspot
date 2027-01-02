#version 300 es
// AskShape.metal, turned into OpenGL ES 3 line for line. What the numbers in u[] mean is at the top of that file and in AskMotion.uniforms.
precision highp float;
precision highp int;
precision highp sampler2D;
uniform vec4 u[28];
out vec4 colour;
uniform sampler2D A;
const vec3 askGround = vec3(0.035, 0.027, 0.024);
#define ASK_XY(p) vec2((p).x, (p).y)
#define ASK_XYZ(p) vec3((p).x, (p).y, (p).z)
// The first pass was drawn with its foot at the bottom of the texture.
vec4 look(vec2 at) { return textureLod(A, vec2(at.x, 1.0 - at.y), 0.0); }
float askLuma(vec3 c) { return dot(c, vec3(0.3, 0.59, 0.11)); }
vec3 askTap(vec2 uv) { vec4 c = look(uv); return ASK_XYZ(c); }

/// Smooths what the silhouette can't: edges inside the metal, where one reflection meets another.
vec4 askSmooth(vec2 uv, vec2 e) {
    vec4 m = look(uv);
    float a = askLuma(askTap(uv + vec2(-0.5, -0.5) * e)), b = askLuma(askTap(uv + vec2(0.5, -0.5) * e));
    float c = askLuma(askTap(uv + vec2(-0.5, 0.5) * e)), d = askLuma(askTap(uv + vec2(0.5, 0.5) * e));
    float M = askLuma(ASK_XYZ(m)), lo = min(M, min(min(a, b), min(c, d))), hi = max(M, max(max(a, b), max(c, d)));
    if (hi - lo < 0.04) return m;
    vec2 g = vec2(-((a + b) - (c + d)), (a + c) - (b + d));
    g = clamp(g / (min(abs(g.x), abs(g.y)) + 0.02), vec2(-6.0), vec2(6.0)) * e;
    vec3 x = 0.5 * (askTap(uv - g * 0.1667) + askTap(uv + g * 0.1667));
    vec3 y = x * 0.5 + 0.25 * (askTap(uv - g * 0.5) + askTap(uv + g * 0.5));
    float l = askLuma(y);
    vec3 o = (l < lo || l > hi) ? x : y;
    return vec4(o.x, o.y, o.z, m.w);
}

/// Depth of field: a wide gather, each point taking as much blur as it asks for. Then the edges fall away into the ground.
vec4 askFinishPixel(vec2 at) {
    vec2 R = ASK_XY(u[0]), uv = at / R;
    float px = u[0].z;
    vec4 c = askSmooth(uv, vec2(1.0) / R);
    float cc = abs(c.w * 2.0 - 1.0), w = 1.0;
    vec3 sum = ASK_XYZ(c);
    for (int i = 1; i < 44; i++) {
        float r = sqrt(float(i) / 44.0) * 9.0 * px, a = float(i) * 2.39996;
        vec4 q = look(uv + vec2(cos(a), sin(a)) * r / R);
        float k = abs(q.w * 2.0 - 1.0);
        if (q.w > c.w + 0.02) k = min(k, cc);
        float m = smoothstep(r - 1.5 * px, r + 1.0 * px, k * 9.0 * px);
        sum += mix(sum / w, ASK_XYZ(q), m);
        w += 1.0;
    }
    sum = sum / w;
    vec2 v = (uv - vec2(0.5)) * 2.0;
    float e = (1.0 - smoothstep(0.62, 1.0, abs(v.y))) * (1.0 - smoothstep(0.8, 1.04, abs(v.x)));
    float g = fract(sin(dot(at + vec2(u[11].y * 61.0), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
    // No grain where it has faded out, so the view's edge can't be told from the page behind it.
    float show = e * u[11].x;
    sum = mix(askGround, sum, show) + vec3(g * 0.011 * show);
    return vec4(sum.x, sum.y, sum.z, 1.0);
}


void main() { colour = askFinishPixel(vec2(gl_FragCoord.x, u[0].y - gl_FragCoord.y)); }
