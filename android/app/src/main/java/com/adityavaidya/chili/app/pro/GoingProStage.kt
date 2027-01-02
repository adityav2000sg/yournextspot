package com.adityavaidya.chili.app.pro

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.graphics.Path
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.opengl.GLUtils
import android.view.TextureView
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R

/*
 * What the going-Pro moment is drawn with (GoingProStage.swift and GoingPro.metal): the colours of the solid cards, the picture behind the words,
 * the word, the sound. The picture is the iPhone's own shader, sum for sum, in OpenGL, which every phone Chili runs on has.
 */

/** A card's metal, for the one moment it turns solid in front of you: the numbers the solid cards themselves were drawn with. */
class GoingProLook(val plate: List<Long>, val metal: List<Long>, val front: List<Long>, val back: List<Long>, val light: Boolean = false) {
    /** The colour of the light behind it: its C's. */
    val glow: FloatArray get() = if (this === all["first"]) floatArrayOf(1f, 0.62f, 0.47f, 1f) else rgb(front[1], 0.87f)
    /** In the order the shader reads them. */
    internal val colours: FloatArray by lazy { (listOf(glow) + (plate + metal + front + back).map { rgb(it) } + listOf(if (light) floatArrayOf(0.165f, 0.039f, 0.031f, 0.62f) else floatArrayOf(0f, 0f, 0f, 0.8f))).flatMap { it.toList() }.toFloatArray() }
    companion object {
        fun of(key: String): GoingProLook = all[key] ?: all.getValue("street")
        private fun rgb(h: Long, k: Float = 1f) = floatArrayOf(((h shr 16) and 0xFF) / 255f * k, ((h shr 8) and 0xFF) / 255f * k, (h and 0xFF) / 255f * k, 1f)
        private val all: Map<String, GoingProLook> = mapOf(
        "explorer" to GoingProLook(listOf(0x1E2B0AL, 0x090D04L), listOf(0x070D04L, 0x0F1A07L, 0x1B2C0CL, 0x5E7D35L), listOf(0x5FB51EL, 0xA8E02EL, 0xF2F27AL), listOf(0x2C6A12L, 0x8CC026L)),
        "cafe" to GoingProLook(listOf(0x3A1E07L, 0x140A03L), listOf(0x150B03L, 0x2A1605L, 0x472809L, 0x96662AL), listOf(0xE8761AL, 0xFFAE2EL, 0xFFE39AL), listOf(0x8A420CL, 0xE0922AL)),
        "street" to GoingProLook(listOf(0x5E0A10L, 0x25030AL), listOf(0x2A040AL, 0x4C0810L, 0x780F18L, 0xB8443CL), listOf(0xE3202AL, 0xFF5A2EL, 0xFFC06AL), listOf(0x8E0F1CL, 0xE8402EL)),
        "cocktail" to GoingProLook(listOf(0x43120AL, 0x160603L), listOf(0x1A0704L, 0x330E08L, 0x56180FL, 0xA85447L), listOf(0xF04C33L, 0xFF705AL, 0xFFC27AL), listOf(0x9A2412L, 0xF06752L)),
        "gem" to GoingProLook(listOf(0x07301FL, 0x02120BL), listOf(0x02130CL, 0x052619L, 0x0A4029L, 0x327F5EL), listOf(0x0FA860L, 0x4FD98AL, 0xD6FFC2L), listOf(0x0A5E38L, 0x2EB872L)),
        "night" to GoingProLook(listOf(0x2A0807L, 0x060303L), listOf(0x0A0505L, 0x170A0AL, 0x2B1010L, 0x835150L), listOf(0xD8211EL, 0xFF4D4AL, 0xFFB49AL), listOf(0x7A0E0CL, 0xD83330L)),
        "ritual" to GoingProLook(listOf(0x2E1B10L, 0x100905L), listOf(0x150C07L, 0x28180EL, 0x432A19L, 0x8C6646L), listOf(0xA8622EL, 0xE0A25EL, 0xFFE6C2L), listOf(0x6A3E20L, 0xB8783EL)),
        "connoisseur" to GoingProLook(listOf(0x1E1A10L, 0x080706L), listOf(0x070605L, 0x12100BL, 0x221E14L, 0x7A6A42L), listOf(0xA07A2EL, 0xE0BC68L, 0xFFF0C6L), listOf(0x5A4418L, 0xA8843AL)),
        "globetrotter" to GoingProLook(listOf(0x4A140EL, 0x1A0504L), listOf(0x200706L, 0x3E100BL, 0x681E12L, 0xB05A3AL), listOf(0xF0466EL, 0xFF7A4AL, 0xFFC46AL), listOf(0xA02A34L, 0xF0603EL)),
        "loyalist" to GoingProLook(listOf(0x4A0C1CL, 0x1C040BL), listOf(0x1E050CL, 0x390A17L, 0x5C1226L, 0xA25A50L), listOf(0xB87258L, 0xEBB496L, 0xFFECDCL), listOf(0x7E4030L, 0xC08468L)),
        "critic" to GoingProLook(listOf(0x303033L, 0x111113L), listOf(0x1C1C1FL, 0x35353AL, 0x505057L, 0x787880L), listOf(0x8A8A92L, 0xCFCFD6L, 0xFFFFFFL), listOf(0x4A4A50L, 0x9A9AA2L)),
        "enthusiast" to GoingProLook(listOf(0xE2481AL, 0xA8240CL), listOf(0x7E1606L, 0xB0300FL, 0xD2481AL, 0xCF5A24L), listOf(0xFFA03AL, 0xFFD86AL, 0xFFF6D2L), listOf(0xD8641EL, 0xFFB04AL)),
        "newcomer" to GoingProLook(listOf(0xFFF9F2L, 0xF5E8DAL), listOf(0xC6B39FL, 0xDECDBAL, 0xF3E8DBL, 0xFFFFFFL), listOf(0xE0302EL, 0xFF6A4AL, 0xFFA27AL), listOf(0xB81E24L, 0xF0705AL), light = true),
        "brunch" to GoingProLook(listOf(0xFFEFD2L, 0xF6CE94L), listOf(0xB98243L, 0xD9A661L, 0xF2CD93L, 0xFFF4DCL), listOf(0xE8541AL, 0xFF8A22L, 0xFFC040L), listOf(0xB83C0EL, 0xF0782AL), light = true),
        "aesthete" to GoingProLook(listOf(0xFFFDFAL, 0xEEE6DEL), listOf(0xB4ADA9L, 0xCFC9C5L, 0xEBE6E2L, 0xFFFFFFL), listOf(0xFF6E9CL, 0xFF9E6EL, 0x5CD09AL), listOf(0xD04A7AL, 0x58C090L), light = true),
        "first" to GoingProLook(listOf(0xE3B5A6L, 0xD4A192L), listOf(0xB0705EL, 0xCB8F7EL, 0xE9BBA9L, 0xFFF0E8L), listOf(0xA5121EL, 0xC21A28L, 0xE23A3AL), listOf(0x7E0C18L, 0xB0141FL), light = true),
        "scoville" to GoingProLook(listOf(0x8A0C12L, 0x3A040AL), listOf(0x2E0308L, 0x5A070DL, 0x8E1014L, 0xC9482CL), listOf(0xFF3A22L, 0xFF7A2AL, 0xFFD88AL), listOf(0xC4141CL, 0xFF5A2AL)),
        )
    }
}

/** One frame of the picture, in units of a card 300 wide. */
class GoingProPicture {
    var centre = Offset.Zero; var half = Size(150f, 210f); var corner = 20.0; var shows = 0.0
    var behind = 0.0; var top = 0.75
    var strike = Offset.Zero; var spread = 0.0; var ring = 0.0
    var flood = 0.0; var rim = 0.0; var sealed = 0.0; var solid = 0.0
    var lampX = 0.8; var lampY = 0.1; var wordGlow = 0.0; var word = Offset.Zero
    var turn = 0.0
}

/** The picture, drawn when it's told to, so it and the words on it keep to the same clock. */
class GoingProStage(context: Context) : TextureView(context), TextureView.SurfaceTextureListener {
    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY; private var gl: EGLContext = EGL14.EGL_NO_CONTEXT; private var surface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var stage = 0; private var ribbon = 0; private var shadow = 0; private var wide = 0; private var high = 0
    private val u = FloatArray(21 * 4)
    var ready = false; private set
    var failed = false; private set

    init { isOpaque = true; surfaceTextureListener = this }

    override fun onSurfaceTextureAvailable(s: SurfaceTexture, w: Int, h: Int) { wide = w; high = h; ready = runCatching { start(s) }.getOrDefault(false); if (!ready) { failed = true; stop() } }
    override fun onSurfaceTextureSizeChanged(s: SurfaceTexture, w: Int, h: Int) { wide = w; high = h }
    override fun onSurfaceTextureDestroyed(s: SurfaceTexture): Boolean { stop(); return true }
    override fun onSurfaceTextureUpdated(s: SurfaceTexture) {}

    private fun start(s: SurfaceTexture): Boolean {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        if (!EGL14.eglInitialize(display, IntArray(1), 0, IntArray(1), 0)) return false
        // Smooth edges where the phone can, plain ones where it can't.
        val config = listOf(4, 0).firstNotNullOfOrNull { samples ->
            val got = arrayOfNulls<EGLConfig>(1); val n = IntArray(1)
            EGL14.eglChooseConfig(display, intArrayOf(EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_DEPTH_SIZE, 16, EGL14.EGL_RENDERABLE_TYPE, 0x40, EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
                EGL14.EGL_SAMPLE_BUFFERS, if (samples > 0) 1 else 0, EGL14.EGL_SAMPLES, samples, EGL14.EGL_NONE), 0, got, 0, 1, n, 0)
            got[0].takeIf { n[0] > 0 }
        } ?: return false
        gl = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        surface = EGL14.eglCreateWindowSurface(display, config, s, intArrayOf(EGL14.EGL_NONE), 0)
        if (!EGL14.eglMakeCurrent(display, surface, surface, gl)) return false
        // Never waits for the screen: Compose's own frame already does.
        EGL14.eglSwapInterval(display, 0)
        stage = program(SCREEN, HEAD + STAGE); ribbon = program(HEAD + RIBBON, HEAD + C)
        if (stage == 0 || ribbon == 0) return false
        val art = BitmapFactory.decodeResource(resources, R.drawable.ios_pro_shadow, BitmapFactory.Options().apply { inScaled = false; inPreferredConfig = Bitmap.Config.ARGB_8888; inPremultiplied = false }) ?: return false
        val id = IntArray(1); GLES30.glGenTextures(1, id, 0); shadow = id[0]
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, shadow)
        for ((k, v) in listOf(GLES30.GL_TEXTURE_MIN_FILTER to GLES30.GL_LINEAR, GLES30.GL_TEXTURE_MAG_FILTER to GLES30.GL_LINEAR, GLES30.GL_TEXTURE_WRAP_S to GLES30.GL_CLAMP_TO_EDGE, GLES30.GL_TEXTURE_WRAP_T to GLES30.GL_CLAMP_TO_EDGE)) GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, k, v)
        GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, art, 0); art.recycle()
        return GLES30.glGetError() == GLES30.GL_NO_ERROR
    }
    private fun program(v: String, f: String): Int {
        fun part(kind: Int, src: String): Int {
            val s = GLES30.glCreateShader(kind); GLES30.glShaderSource(s, "#version 300 es\nprecision highp float;\nprecision highp int;\n$src"); GLES30.glCompileShader(s)
            val ok = IntArray(1); GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0)
            if (ok[0] == 0) { android.util.Log.w("Chili", "going Pro: " + GLES30.glGetShaderInfoLog(s)); return 0 }
            return s
        }
        val a = part(GLES30.GL_VERTEX_SHADER, v); val b = part(GLES30.GL_FRAGMENT_SHADER, f); if (a == 0 || b == 0) return 0
        val p = GLES30.glCreateProgram(); GLES30.glAttachShader(p, a); GLES30.glAttachShader(p, b); GLES30.glLinkProgram(p)
        val ok = IntArray(1); GLES30.glGetProgramiv(p, GLES30.GL_LINK_STATUS, ok, 0); return if (ok[0] == 0) 0 else p
    }

    /** `unit`: pixels in one of the picture's units. */
    fun draw(look: GoingProLook, unit: Float, p: GoingProPicture) {
        if (!ready || wide < 2 || high < 2 || !EGL14.eglMakeCurrent(display, surface, surface, gl)) return
        fun f(i: Int, a: Number, b: Number = 0, c: Number = 0, d: Number = 0) { u[i * 4] = a.toFloat(); u[i * 4 + 1] = b.toFloat(); u[i * 4 + 2] = c.toFloat(); u[i * 4 + 3] = d.toFloat() }
        f(0, wide, high, unit); f(1, p.centre.x, p.centre.y, p.half.width, p.half.height); f(2, p.corner, p.shows, p.behind, p.top); f(3, p.strike.x, p.strike.y, p.spread, p.ring)
        f(4, p.flood, p.rim, p.sealed, p.solid); f(5, p.lampX, p.lampY, p.wordGlow); f(6, p.word.x, p.word.y, 230, 150)
        look.colours.copyInto(u, 28); f(20, p.turn)
        GLES30.glViewport(0, 0, wide, high)
        GLES30.glClearColor(0.043f, 0.031f, 0.027f, 1f); GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT or GLES30.GL_DEPTH_BUFFER_BIT)
        GLES30.glUseProgram(stage)
        GLES30.glDisable(GLES30.GL_DEPTH_TEST); GLES30.glDisable(GLES30.GL_BLEND)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0); GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, shadow); GLES30.glUniform1i(GLES30.glGetUniformLocation(stage, "shadow"), 0)
        GLES30.glUniform4fv(GLES30.glGetUniformLocation(stage, "u"), 21, u, 0)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 3)
        if (p.solid > 0) {
            GLES30.glUseProgram(ribbon)
            GLES30.glEnable(GLES30.GL_DEPTH_TEST); GLES30.glDepthFunc(GLES30.GL_LESS); GLES30.glEnable(GLES30.GL_BLEND); GLES30.glBlendFunc(GLES30.GL_ONE, GLES30.GL_ONE_MINUS_SRC_ALPHA)
            GLES30.glUniform4fv(GLES30.glGetUniformLocation(ribbon, "u"), 21, u, 0)
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 420 * 24 * 6)
        }
        EGL14.eglSwapBuffers(display, surface)
    }
    private fun stop() {
        ready = false
        if (display == EGL14.EGL_NO_DISPLAY) return
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        if (surface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, surface)
        if (gl != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, gl)
        // The display itself is shared with the rest of the app's drawing: it's left alone.
        surface = EGL14.EGL_NO_SURFACE; gl = EGL14.EGL_NO_CONTEXT; display = EGL14.EGL_NO_DISPLAY
    }

    private companion object {
        /** The names the iPhone's shader has for the 21 numbers, and which way up a screen is there: y runs down. */
        const val HEAD = """
uniform vec4 u[21];
#define VIEW u[0]
#define CARD u[1]
#define SLAB u[2]
#define RING u[3]
#define LIGHT u[4]
#define LAMP u[5]
#define WORD u[6]
#define GLOW u[7]
#define PLATE0 u[8]
#define PLATE1 u[9]
#define METAL0 u[10]
#define METAL1 u[11]
#define METAL2 u[12]
#define METAL3 u[13]
#define FRONT0 u[14]
#define FRONT1 u[15]
#define FRONT2 u[16]
#define BACK0 u[17]
#define BACK1 u[18]
#define SHADE u[19]
#define RIBBON u[20]
float sq(float x) { return x * x; }
"""
        const val SCREEN = """
void main() { gl_Position = vec4(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0, 0.0, 1.0); }
"""
        const val STAGE = """
uniform sampler2D shadow;
out vec4 colour;
float roundedBox(vec2 p, vec2 h, float r) { vec2 q = abs(p) - h + r; return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r; }
void main() {
    vec2 at = vec2(gl_FragCoord.x, VIEW.y - gl_FragCoord.y);
    vec2 p = at / VIEW.z, q = p - CARD.xy, h = CARD.zw;
    float d = roundedBox(q, h, SLAB.x);
    vec3 g0 = GLOW.rgb, warm = vec3(1.0, 0.93, 0.84), c = vec3(0.043, 0.031, 0.027);
    // The light behind the card, brighter above it.
    float o = max(d, 0.0), up = 0.5 - 0.5 * clamp(q.y / (h.y + 60.0), -1.0, 1.0);
    float dir = mix(0.10, 1.0, mix(1.0, up * up, SLAB.w));
    c += (mix(warm, g0, 0.25) * 0.50 * exp(-o / 5.0) + mix(warm, g0, 0.6) * 0.20 * exp(-o / 26.0) + g0 * 0.17 * exp(-o / 110.0)) * dir * SLAB.z * SLAB.y;
    vec2 w = (p - WORD.xy) / WORD.zw;
    c += g0 * exp(-dot(w, w) * 1.5) * LAMP.z * 0.15;
    c += g0 * LIGHT.x * (0.10 + 0.34 * exp(-o / 120.0));
    // The card's face: smooth metal, one glint, one soft band. No lines of any kind.
    vec2 uv = (q + h) / (2.0 * h);
    float k = uv.x * 0.8 + uv.y * 0.84, t = 0.5 + 0.62 * (uv.x - 0.5) - 0.70 * (uv.y - 0.5) + (LAMP.x - 0.8) * 0.35;
    vec3 metal = t < 0.5 ? mix(METAL0.rgb, METAL1.rgb, smoothstep(0.0, 0.5, t)) : mix(METAL1.rgb, METAL2.rgb, smoothstep(0.5, 1.0, t));
    vec2 l = (uv - LAMP.xy) * vec2(1.0, 1.4);
    float band = k - 0.80 - (LAMP.x - 0.8) * 1.1;
    metal = mix(metal, METAL3.rgb, clamp(0.72 * exp(-dot(l, l) * 2.6) + 0.34 * exp(-band * band * 26.0) * (1.0 - 0.7 * uv.y), 0.0, 1.0));
    vec2 pc = (uv - vec2(0.5, 0.405)) * vec2(1.0, 1.4);
    vec3 plate = mix(mix(PLATE1.rgb, PLATE0.rgb, exp(-dot(pc, pc) * 3.2)), vec3(0.036, 0.027, 0.024), LIGHT.z);
    float far = length(q - RING.xy), inside = (1.0 - smoothstep(RING.z - 16.0, RING.z + 16.0, far)) * LIGHT.w;
    metal = mix(metal, metal * SHADE.rgb, texture(shadow, uv - vec2(0.0, 0.018)).r * SHADE.a);
    vec3 face = mix(plate, metal, inside);
    float wv = far - RING.z, trail = wv > 0.0 ? exp(-wv * wv / 50.0) : exp(wv / (16.0 + RING.z * 0.16));
    face += mix(g0, warm, 0.7) * trail * RING.w * 0.62;
    // The edge: a thin bevel, lit from above.
    float edge = exp(-sq((d + 0.9) / 0.75)), lit = mix(0.35, 1.0, up);
    face += (mix(g0, warm, 0.8) * LIGHT.y * lit * lit * 1.15 + vec3(1.0, 0.95, 0.9) * 0.085) * edge;
    face *= 1.0 - 0.22 * exp(-sq(d + 2.6)) * inside;
    c = mix(c, face, (1.0 - smoothstep(-0.6, 0.6, d)) * SLAB.y);
    // Half a step of noise, so the dark never bands.
    c += (fract(sin(dot(at, vec2(12.9898, 78.233) * 0.37)) * 43758.5453) - 0.5) / 200.0;
    colour = vec4(c, 1.0);
}
"""
        /** The C: one ribbon with a twist in it, as a strip 420 by 24. It never moves. Only the light on it does. */
        const val RIBBON = """
out vec3 normal;
out vec2 place;
const float RAD = 3.14159265 / 180.0;
vec3 ribbonAt(float s, float t) {
    float a = (46.0 + 278.0 * s) * RAD, r = 0.325 * (1.0 - 0.10 * s);
    vec2 d = vec2(cos(a), -sin(a));
    float taper = pow(smoothstep(0.0, 0.34, s), 0.62) * pow(max(1.0 - smoothstep(0.55, 1.0, s), 0.0), 0.75), w = 0.215 * taper;
    float ph = 0.8 + s * 3.14159 * 2.05;
    return vec3(d * (r + t * w * cos(ph)), t * w * sin(ph));
}
void main() {
    int cell = gl_VertexID / 6, corner = gl_VertexID % 6;
    int x = cell / 24, y = cell % 24;
    x += (corner == 1 || corner == 3 || corner == 4) ? 1 : 0;
    y += (corner == 2 || corner == 4 || corner == 5) ? 1 : 0;
    float s = float(x) / 420.0, t = float(y) / 24.0 - 0.5, e = 0.002;
    vec3 p = ribbonAt(s, t), ds = ribbonAt(min(s + e, 1.0), t) - ribbonAt(max(s - e, 0.0), t);
    float ph = 0.8 + s * 3.14159 * 2.05, a = (46.0 + 278.0 * s) * RAD;
    vec3 dt = vec3(vec2(cos(a), -sin(a)) * cos(ph), sin(ph));
    float wide = CARD.z * 2.0, tall = CARD.w * 2.0;
    vec2 at = CARD.xy + vec2(0.072 * wide, -0.095 * tall) + p.xy * wide;
    vec2 px = at * VIEW.z / VIEW.xy;
    gl_Position = vec4(px.x * 2.0 - 1.0, 1.0 - px.y * 2.0, (0.5 - p.z * 0.4) * 2.0 - 1.0, 1.0);
    normal = normalize(cross(normalize(ds + vec3(0.0, 0.0, 1e-7)), dt));
    place = vec2(s, t * 2.0);
}
"""
        const val C = """
in vec3 normal;
in vec2 place;
out vec4 colour;
float grain(float x) { return fract(sin(x * 91.7) * 4375.5); }
void main() {
    vec2 q = vec2(gl_FragCoord.x, VIEW.y - gl_FragCoord.y) / VIEW.z - CARD.xy;
    float inside = (1.0 - smoothstep(RING.z - 16.0, RING.z + 16.0, length(q - RING.xy))) * LIGHT.w * SLAB.y;
    if (inside < 0.004) discard;
    vec3 n = normalize(normal);
    bool front = n.z > 0.0;
    float nz = abs(n.z), s = place.x, t = place.y, turn = RIBBON.x;
    vec3 f = s < 0.5 ? mix(FRONT0.rgb, FRONT1.rgb, smoothstep(0.0, 0.5, s)) : mix(FRONT1.rgb, FRONT2.rgb, smoothstep(0.5, 1.0, s));
    vec3 base = front ? f : mix(mix(BACK0.rgb, BACK1.rgb, s), f, 0.35);
    float g = t * 7.0, gi = floor(g), gf = fract(g);
    gf = gf * gf * (3.0 - 2.0 * gf);
    float silk = 0.97 + 0.05 * mix(grain(gi), grain(gi + 1.0), gf), edge = 1.0 - smoothstep(0.90, 1.0, abs(t));
    float fold = 0.42 * sin(s * 8.4 + 0.6 + turn), roll = 0.5 + 0.5 * cos(s * 15.0 + 1.2 + turn * 2.0);
    float e = 0.30 + 0.16 * roll + 0.95 * exp(-sq((t - fold) / 0.20)) * (0.55 + 0.45 * roll) + 0.42 * exp(-sq((t - fold + 0.62) / 0.16))
            + 0.36 * exp(-sq((t - fold - 0.70) / 0.20)) + 0.30 * (1.0 - nz);
    vec3 col = base * e * silk + vec3(1.0, 0.90, 0.80) * (max(e - 0.85, 0.0) * 0.55 + pow(max(1.0 - nz, 0.0), 3.0) * 0.16);
    col += (1.0 - edge) * base * 0.38;
    colour = vec4(clamp(col, 0.0, 1.0) * inside, inside);
}
"""
    }
}

/** "Pro" as a shape, so it's as sharp filling the screen as it is on the card. */
object GoingProWord {
    private fun paint(font: Int, size: Float, tracking: Float) = android.text.TextPaint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { typeface = ChiliApp.instance.resources.getFont(font); textSize = size; letterSpacing = tracking / size }
    /** In ems: centred on what's drawn, not on the letters' boxes. */
    val shape: Pair<Path, Size> by lazy {
        val p = Path(); val b = RectF(); paint(R.font.bricolage_chili_76, 1000f, -12f).getTextPath("Pro", 0, 3, 0f, 0f, p); p.computeBounds(b, true)
        p.transform(Matrix().apply { setTranslate(-b.centerX(), -b.centerY()); postScale(0.001f, 0.001f) }); p to Size(b.width() / 1000, b.height() / 1000)
    }
    /** Where "Pro" sits in the card's logo, and how big it is there, on a card 360 wide: the word lands exactly on it. */
    val onCard: Pair<Offset, Float> by lazy {
        val f = paint(R.font.bricolage_chili_20, 2000f, -40f); val p = Path(); val b = RectF(); f.getTextPath("Pro", 0, 3, 0f, 0f, p); p.computeBounds(b, true); val m = f.fontMetrics
        val x = 20 + 26f * 320 / 312 + 2 + f.measureText("Chili") / 100 + 5 + b.centerX() / 100
        Offset(x, 34 - (m.descent - m.ascent) / 200 - m.ascent / 100 + b.centerY() / 100) to 20f
    }
}

/** A rise under the word, one low hit, and a warm tail. Silent when the phone is, and it never stops your music. */
class GoingProSound(private val c: Context) {
    private var player: MediaPlayer? = null
    fun prepare() { if (player == null) player = runCatching { MediaPlayer.create(c, R.raw.going_pro, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build(), (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).generateAudioSessionId()) }.getOrNull() }
    fun play() { if ((c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).ringerMode != AudioManager.RINGER_MODE_NORMAL) return; prepare(); runCatching { player?.start() } }
    fun hush() { runCatching { player?.release() }; player = null }
}
