package com.adityavaidya.chili.app.ask

import android.content.Context
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES30
import android.opengl.GLUtils
import android.os.PowerManager
import android.util.Log
import android.view.TextureView
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.kit.reduceMotion
import androidx.compose.ui.platform.LocalContext
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** The colour the picture fades into, for the page around it. */
val AskGround = Color(0.035f, 0.027f, 0.024f)

/**
 * Ask Chili's living shape, drawn live on the graphics chip (assets/ask/shape.frag) and moved by AskMotion (AskShape.swift).
 *
 * It's careful with the battery: it stops drawing when it isn't on screen, when the app isn't in front, and once nothing is moving. It
 * draws thirty frames a second while it only breathes, and as many as the screen can show when something happens. How sharp it is follows
 * what the chip is measured to manage: it starts small and grows. A chip that can't draw it moving at all (an emulator without one)
 * gets a still picture of each pose instead of a slideshow.
 */
@Composable
fun AskShapeView(pose: AskPose, photo: Bitmap?, isSmall: Boolean, typed: Int, isShowing: Boolean, spoken: String, modifier: Modifier = Modifier, tapped: () -> Unit = {}) {
    val still = reduceMotion(LocalContext.current); val tap by rememberUpdatedState(tapped)
    val owner = LocalLifecycleOwner.current; var front by remember { mutableStateOf(owner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) }
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_START) front = true else if (e == Lifecycle.Event.ON_STOP) front = false }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    val r = remember { AskRenderer() }
    Box(modifier.background(AskGround).clearAndSetSemantics { contentDescription = spoken }.pointerInput(r) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false); r.touch(down.position.x, down.position.y)
            while (true) { val e = awaitPointerEvent(); val c = e.changes.firstOrNull { it.id == down.id } ?: break; if (!c.pressed) { if ((c.position - down.position).getDistance() < viewConfiguration.touchSlop) tap(); break }; r.touch(c.position.x, c.position.y) }
            r.lift()
        }
    }) {
        AndroidView({ c -> TextureView(c).apply { isOpaque = true; surfaceTextureListener = r; r.context = c.applicationContext } }, Modifier.fillMaxSize(), onRelease = { r.isOn = false }) {
            r.tell(pose, photo, isSmall, typed, still); r.isOn = isShowing && front
        }
    }
}

object AskShape {
    /** How many pixels (or points) one drawing point is in a view this size. */
    fun unit(width: Float, height: Float) = min(width / AskMotion.WIDTH, height / AskMotion.HEIGHT)
    /** Where the photo card sits in a view this size, so the real picture can lie exactly on top of the metal one. */
    fun frame(pose: AskPose, width: Float, height: Float): Rect? {
        if (pose !is AskPose.Photo) return null
        val u = unit(width, height); val left = width / 2 - pose.width * u / 2; val top = height / 2 - pose.above * u - pose.height * u / 2
        return Rect(left, top, left + pose.width * u, top + pose.height * u)
    }
}

internal class AskRenderer : TextureView.SurfaceTextureListener {
    var context: Context? = null
    /** Guards everything both threads touch. */
    private val lock = Object()
    private val motion = AskMotion()
    private var asked: AskPose? = null; private var typed = 0; private var small = false; private var calm = false
    private var shown: Bitmap? = null; private var newPhoto = false
    private var width = 0; private var height = 0
    private var fingerDown = false
    private var worker: Worker? = null
    /** Something changed since the last frame, so it draws again. */
    private var woken = true
    var isOn = false
        set(v) { synchronized(lock) { if (field != v) { field = v; if (v) { motion.stir(); woken = true }; lock.notifyAll() } } }

    fun tell(pose: AskPose, photo: Bitmap?, isSmall: Boolean, keys: Int, reduce: Boolean) = synchronized(lock) {
        motion.isSmall = isSmall; motion.reduceMotion = reduce
        if (photo !== shown) { shown = photo; newPhoto = photo != null; motion.hasPhoto = false; if (photo != null) wake() }
        if (isSmall != small || reduce != calm) { small = isSmall; calm = reduce; wake() }
        if (asked != pose) { asked = pose; motion.set(pose); wake() }
        if (typed != keys) { typed = keys; motion.nudge(); wake() }
    }
    private fun wake() { woken = true; lock.notifyAll() }
    /** Finger on the glass, in this view's pixels. */
    fun touch(x: Float, y: Float) = synchronized(lock) {
        val u = AskShape.unit(width.toFloat(), height.toFloat()); if (u <= 0) return@synchronized
        motion.touch(floatArrayOf((x - width / 2f) / u, (height / 2f - y) / u), began = !fingerDown); fingerDown = true; wake()
    }
    fun lift() = synchronized(lock) { fingerDown = false; motion.touch(null); wake() }

    override fun onSurfaceTextureAvailable(s: SurfaceTexture, w: Int, h: Int) = synchronized(lock) { width = w; height = h; woken = true; worker = Worker(s).also { it.start() } }
    override fun onSurfaceTextureSizeChanged(s: SurfaceTexture, w: Int, h: Int) = synchronized(lock) {
        width = w; height = h
        // The view has just asked for every pixel of its new size: back to what the chip was measured to manage.
        worker?.sharp?.takeIf { it > 0 && w > 1 }?.let { s.setDefaultBufferSize(max(1, (w * it).roundToInt()), max(1, (h * it).roundToInt())) }
        wake()
    }
    /** The thread lets go of it once the frame it's on is done: the page never waits for the chip. */
    override fun onSurfaceTextureDestroyed(s: SurfaceTexture): Boolean { synchronized(lock) { worker?.gone = true; worker = null; lock.notifyAll() }; return false }
    override fun onSurfaceTextureUpdated(s: SurfaceTexture) {}

    private inner class Worker(val surface: SurfaceTexture) : Thread("ask-shape") {
        @Volatile var gone = false
        private var shape = 0; private var finish = 0; private var canvas = 0; private var canvasW = 0; private var canvasH = 0; private var frameBuffer = 0; private var picture = 0; private var blank = 0
        /** Pixels drawn for each of the screen's, both ways. */
        @Volatile var sharp = 0f
        private val costs = ArrayDeque<Double>()
        /** The chip can't draw it moving: one picture for each pose. */
        private var stills = false
        private val screenRate: Float = runCatching { @Suppress("DEPRECATION") (context!!.getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager).defaultDisplay.refreshRate }.getOrDefault(60f)
        private val power = context?.getSystemService(Context.POWER_SERVICE) as? PowerManager

        override fun run() {
            val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY); val v = IntArray(2)
            var target = EGL14.EGL_NO_SURFACE; var gl = EGL14.EGL_NO_CONTEXT
            try {
                EGL14.eglInitialize(display, v, 0, v, 1)
                val configs = arrayOfNulls<EGLConfig>(1); val n = IntArray(1)
                EGL14.eglChooseConfig(display, intArrayOf(EGL14.EGL_RENDERABLE_TYPE, 0x40, EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_NONE), 0, configs, 0, 1, n, 0)
                val config = configs[0]; if (n[0] == 0 || config == null) error("no OpenGL ES 3")
                gl = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
                val (w0, h0) = synchronized(lock) { width to height }
                // Small to begin with, whatever the phone: a hundred across. It grows as soon as it's been measured.
                sharp = min(1f, 100f / max(w0, 1)); surface.setDefaultBufferSize(max(1, (w0 * sharp).roundToInt()), max(1, (h0 * sharp).roundToInt()))
                target = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
                if (target == EGL14.EGL_NO_SURFACE || !EGL14.eglMakeCurrent(display, target, target, gl)) error("no surface ${EGL14.eglGetError()}")
                val vertex = "#version 300 es\nvoid main() { vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0); gl_Position = vec4(p, 0.0, 1.0); }"
                fun asset(name: String) = context!!.assets.open("ask/$name").bufferedReader().readText()
                shape = program(vertex, asset("shape.frag")); finish = program(vertex, asset("finish.frag"))
                val empty = IntArray(1); GLES30.glGenVertexArrays(1, empty, 0); GLES30.glBindVertexArray(empty[0])
                blank = texture(); GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA, 1, 1, 0, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, java.nio.ByteBuffer.wrap(byteArrayOf(9, 7, 6, -1)))
                val name = GLES30.glGetString(GLES30.GL_RENDERER).orEmpty()
                stills = listOf("swiftshader", "llvmpipe", "software").any { it in name.lowercase() }
                loop(display, target)
            } catch (e: Exception) { Log.w("AskShape", "Ask's shape can't be drawn here", e) } finally {
                EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                if (target != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, target)
                if (gl != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, gl)
                surface.release()
            }
        }

        private fun loop(display: android.opengl.EGLDisplay, target: android.opengl.EGLSurface) {
            var last = 0L
            while (!gone) {
                var photo: Bitmap? = null; val wanted: Int
                synchronized(lock) {
                    // Nothing moving, or nobody looking: it waits, and costs nothing.
                    while (!gone && (!isOn || width < 2 || !woken && (stills || motion.isStill))) { lock.wait(); last = 0L }
                    if (gone) return
                    woken = false
                    if (newPhoto) { newPhoto = false; photo = shown }
                    wanted = if (careful || motion.isCalm) 30 else if (screenRate > 61 && costs.size >= 12 && cost < 6) 120 else 60
                }
                photo?.let { p -> if (upload(p)) synchronized(lock) { if (shown === p) { motion.photoShape = p.width / p.height.toFloat(); motion.hasPhoto = true; motion.stir() } } }
                val size = IntArray(2); EGL14.eglQuerySurface(display, target, EGL14.EGL_WIDTH, size, 0); EGL14.eglQuerySurface(display, target, EGL14.EGL_HEIGHT, size, 1)
                val w = size[0]; val h = size[1]; val began = System.nanoTime()
                val u = synchronized(lock) {
                    // A still picture is of the pose when it has settled.
                    if (stills) repeat(150) { motion.step(1f / 60) } else motion.step(if (last == 0L) 1f / 60 else (began - last) / 1e9f)
                    motion.uniforms(w.toFloat(), h.toFloat(), AskShape.unit(w.toFloat(), h.toFloat()))
                }
                last = began
                draw(u, w, h)
                if (!EGL14.eglSwapBuffers(display, target)) return
                measure((System.nanoTime() - began) / 1e6, w, h)
                val left = 1000L / wanted - (System.nanoTime() - began) / 1_000_000
                if (left > 0) sleep(left)
            }
        }

        private fun draw(u: FloatArray, w: Int, h: Int) {
            if (canvasW != w || canvasH != h) {
                if (canvas == 0) { canvas = texture(); val f = IntArray(1); GLES30.glGenFramebuffers(1, f, 0); frameBuffer = f[0] }
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, canvas); GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA, w, h, 0, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, null)
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frameBuffer); GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_TEXTURE_2D, canvas, 0)
                canvasW = w; canvasH = h
            }
            GLES30.glViewport(0, 0, w, h)
            pass(frameBuffer, shape, if (picture != 0) picture else blank, u); pass(0, finish, canvas, u)
            GLES30.glFinish()
        }
        private fun pass(into: Int, program: Int, texture: Int, u: FloatArray) {
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, into); GLES30.glUseProgram(program)
            GLES30.glUniform4fv(GLES30.glGetUniformLocation(program, "u"), AskMotion.FLOATS, u, 0)
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0); GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture)
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 3)
        }

        // MARK: How sharp, how often

        private val careful: Boolean get() = power?.isPowerSaveMode == true
        /** The middle of the last frames' times, so one hiccup changes nothing. */
        private val cost: Double get() = if (costs.isEmpty()) 0.0 else costs.sorted()[costs.size / 2]
        private var first = 3

        private fun measure(ms: Double, w: Int, h: Int) {
            val (vw, vh) = synchronized(lock) { width to height }
            val screen = 1f; val now = w / max(vw, 1).toFloat()
            if (stills) {
                // What it can draw in about three seconds, once.
                val can = sqrt(3000.0 / max(ms, 1.0)).toFloat()
                if (first > 0) { first = 0; val s = (now * can).coerceIn(0.08f, 0.6f); if (s > now * 1.15f) { resize(s, vw, vh); synchronized(lock) { woken = true } } }
                return
            }
            // The first frames are the chip waking up.
            if (first > 0) { first -= 1; if (first > 0) return }
            costs.addLast(ms); if (costs.size > 40) costs.removeFirst()
            // One quick guess to begin with, then only by a dozen frames.
            val small = now < 0.2f && costs.size >= 3
            if (costs.size < 12 && !small) return
            // Slower than twelve pictures a second at a fifth of the screen's sharpness: it can't move here.
            if (cost * (0.2f / now) * (0.2f / now) > 80 && now <= 0.21f) { stills = true; synchronized(lock) { woken = true }; first = 1; return }
            val high = if (careful) screen * 0.6f else screen
            // Up to sixty it may use 11 ms of the 16.6. A slow chip gets thirty pictures a second before it gets a blur.
            var ideal = (now * sqrt(11 / max(cost, 0.1)).toFloat()).coerceAtMost(high)
            if (ideal < 0.42f) ideal = (now * sqrt(24 / max(cost, 0.1)).toFloat()).coerceIn(0.2f, 0.42f)
            if (ideal < now * 0.92f) resize(ideal, vw, vh) else if (ideal > now * 1.1f) resize(if (small) min(ideal * 0.8f, 0.6f).coerceAtLeast(now) else min(ideal, now * 1.25f), vw, vh)
        }
        private fun resize(s: Float, vw: Int, vh: Int) { sharp = s; costs.clear(); surface.setDefaultBufferSize(max(1, (vw * s).roundToInt()), max(1, (vh * s).roundToInt())) }

        // MARK: What it draws with

        private fun texture(): Int {
            val t = IntArray(1); GLES30.glGenTextures(1, t, 0); GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, t[0])
            for ((k, x) in listOf(GLES30.GL_TEXTURE_MIN_FILTER to GLES30.GL_LINEAR, GLES30.GL_TEXTURE_MAG_FILTER to GLES30.GL_LINEAR, GLES30.GL_TEXTURE_WRAP_S to GLES30.GL_CLAMP_TO_EDGE, GLES30.GL_TEXTURE_WRAP_T to GLES30.GL_CLAMP_TO_EDGE)) GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, k, x)
            return t[0]
        }
        /** Big photos are made smaller first. */
        private fun upload(p: Bitmap): Boolean = runCatching {
            val k = min(1f, 1200f / max(p.width, p.height)); val plain = if (p.config == Bitmap.Config.ARGB_8888) p else p.copy(Bitmap.Config.ARGB_8888, false)
            val b = if (k < 1) Bitmap.createScaledBitmap(plain, (p.width * k).roundToInt(), (p.height * k).roundToInt(), true) else plain
            if (picture == 0) picture = texture() else GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, picture)
            GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, b, 0)
        }.isSuccess
        private fun program(vertex: String, fragment: String): Int {
            val p = GLES30.glCreateProgram()
            for ((kind, source) in listOf(GLES30.GL_VERTEX_SHADER to vertex, GLES30.GL_FRAGMENT_SHADER to fragment)) {
                val s = GLES30.glCreateShader(kind); GLES30.glShaderSource(s, source); GLES30.glCompileShader(s)
                val ok = IntArray(1); GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0); if (ok[0] == 0) error("shader: " + GLES30.glGetShaderInfoLog(s))
                GLES30.glAttachShader(p, s)
            }
            GLES30.glLinkProgram(p); val ok = IntArray(1); GLES30.glGetProgramiv(p, GLES30.GL_LINK_STATUS, ok, 0); if (ok[0] == 0) error("link: " + GLES30.glGetProgramInfoLog(p))
            return p
        }
    }
}
