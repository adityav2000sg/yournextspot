package com.adityavaidya.chili.app.ask

import kotlin.math.*

/** What the living shape can be (AskMotion.swift). The numbers are the ones assets/ask/shape.frag draws. */
enum class AskForm {
    Drop, Cup, Bowl, Coupe, Pin, Person, Card, Pizza, Cake, Question, Suitcase, Ring, Fork, Cone;

    /** The metal picks up a little of what it's holding: honey for coffee, lime for a bar, chili for the rest. */
    val tint: FloatArray get() = when (this) { Cup -> floatArrayOf(1.15f, 0.62f, 0.12f); Coupe -> floatArrayOf(0.5f, 0.72f, 0.16f); else -> floatArrayOf(1.1f, 0.09f, 0.12f) }
}

/** What the screen is doing. The shape works out the rest. */
sealed interface AskPose {
    /** Nobody has asked anything. It breathes, and now and then daydreams of a cup or a cake. */
    data object Resting : AskPose
    /** They're writing. It starts to become what they're writing about, before they send it. */
    data class Typing(val form: AskForm?) : AskPose
    /** It's looking, going through these in order. The last one stays until the answer is there. */
    data class Looking(val forms: List<AskForm>) : AskPose
    /** One photo, this big in drawing points, with its middle this far above the middle of the view. */
    data class Photo(val width: Float, val height: Float, val above: Float) : AskPose
    /** It holds one shape: the dish, the suitcase, or a ring when nothing was found. */
    data class Holding(val form: AskForm) : AskPose
    /** That many little things, twelve at most. */
    data class Count(val form: AskForm, val n: Int) : AskPose
    /** Up to four friends, sized by how much they know (0 to 1). */
    data class People(val know: List<Float>) : AskPose
    /** Friends disagree: two halves pulling apart, sized by how many are on each side (0 to 1). */
    data class Split(val a: Float, val b: Float) : AskPose
    /** It won't answer that. A small shake of the head, or a question mark when it needs one more word. */
    data class Declining(val form: AskForm) : AskPose
}

class AskSpring(var x: Float) {
    var v = 0f
    /** [w] is how quick it is, [z] how damped (1 never overshoots). Two small steps, so a dropped frame can't throw it. */
    fun go(to: Float, w: Float, dt: Float, z: Float = 1f, snap: Boolean = false) {
        if (snap) { x = to; v = 0f; return }
        val h = dt / 2
        repeat(2) { v += (w * w * (to - x) - 2 * z * w * v) * h; x += v * h }
    }
}

/**
 * Moves the living shape and lists what the shader needs. No drawing here, so it can be run and tested without a screen.
 *
 * Distances on screen are in drawing points: the picture is 390 by 560 of them, scaled to fit whatever view it's in, measured from the
 * middle of the view, up being positive.
 */
class AskMotion {
    var pose: AskPose = AskPose.Resting; private set
    /** Seconds since the pose changed, and since anybody did anything. */
    var age = 0f; private set
    var idle = 0f; private set
    /** Its own time. It slows to a stop when nobody is doing anything, so the screen can stop drawing. */
    var clock = 0f; private set
    private var pace = 1f
    /** Moves the picture up to make room for the words, in drawing points. */
    var lift = 0f
    /** Nothing has been logged yet: it starts out smaller. */
    var isSmall = false
    var hasPhoto = false
    /** Width over height of the photo coming up through the metal. */
    var photoShape = 0.8f
    var reduceMotion = false
    /** A finger on the glass, in drawing points. */
    var finger: FloatArray? = null; private set

    private var from = AskForm.Drop; private var to = AskForm.Drop; private val queue = ArrayDeque<AskForm>()
    private var morph = AskSpring(1f); private var key = 0f; private var dream = 6f
    private val centre = listOf(AskSpring(0f), AskSpring(1.3f), AskSpring(0f)); private val size = AskSpring(0.2f)
    private val turn = AskSpring(0f); private val tilt = AskSpring(0f); private val wobble = AskSpring(0f); private val melt = AskSpring(0.3f)
    private val cardW = AskSpring(1f); private val cardH = AskSpring(1f); private val photo = AskSpring(0f); private var counted = AskSpring(0f)
    private val tint = listOf(AskSpring(1.1f), AskSpring(0.09f), AskSpring(0.12f))
    private val camX = AskSpring(0f); private val camLift = AskSpring(0f); private val camFocus = AskSpring(5.75f); private val camLight = AskSpring(1f)
    private val drops = List(12) { listOf(AskSpring(0f), AskSpring(1.3f), AskSpring(0f), AskSpring(0f)) }
    private val friendAt = List(4) { floatArrayOf(0f, 1.2f) }; private val friendSize = List(4) { AskSpring(0f) }
    private val ring = floatArrayOf(0f, 1.3f, 0.62f, 0f); private var ringAge = 0f
    private var next: AskPose? = null; private var fade = 1f
    private var countForm = AskForm.Cup; private var countMany = 0

    // MARK: Told what to do

    fun set(p: AskPose) {
        idle = 0f
        if (p == (next ?: pose)) return
        // Reduce Motion: no morphing. It fades out, changes while nobody can see, and fades back in.
        if (reduceMotion) next = p else { next = null; apply(p) }
    }

    private fun apply(p: AskPose) {
        val was = pose
        pose = p; age = 0f; idle = 0f
        when (p) {
            // Each word replaces the last thought: it never works through a backlog.
            is AskPose.Typing -> { dream = clock + 7; queue.clear(); want(p.form ?: AskForm.Drop) }
            is AskPose.Looking -> { queue.clear(); p.forms.ifEmpty { listOf(AskForm.Fork) }.forEach(::want) }
            AskPose.Resting -> { dream = clock + (if (was == AskPose.Resting) 6 else 8); queue.clear(); want(AskForm.Drop) }
            is AskPose.Photo -> { queue.clear(); want(AskForm.Card) }
            is AskPose.Holding -> { queue.clear(); want(p.form) }
            is AskPose.Declining -> { queue.clear(); want(p.form) }
            else -> queue.clear()
        }
        // The answer lands with a ring across the metal.
        if ((p is AskPose.Photo || p is AskPose.Holding || p is AskPose.Count || p is AskPose.People || p is AskPose.Split) && !reduceMotion) ripple(null, 0.5f)
    }

    /** One shape at a time: a change always finishes before the next begins. */
    private fun want(f: AskForm) { if ((queue.lastOrNull() ?: to) != f) queue.addLast(f) }

    /** A keystroke gives it a small nudge. */
    fun nudge() { idle = 0f; key = min(1f, key + 0.35f) }
    /** Something happened: it comes back to life if it had settled. */
    fun stir() { idle = 0f }
    fun touch(p: FloatArray?, began: Boolean = false) { idle = 0f; finger = p; if (began && p != null) ripple(p, 0.8f) }

    private fun ripple(p: FloatArray?, strength: Float) {
        val w = p?.let { world(it[0], it[1], 0.62f, camX.x, camLift.x) } ?: floatArrayOf(0f, 1.3f, 0.62f)
        ring[0] = w[0]; ring[1] = w[1]; ring[2] = 0.62f; ring[3] = strength; ringAge = 0f
    }

    /** True once nothing on screen is changing: the view stops drawing until something happens. */
    val isStill: Boolean get() {
        if (pose is AskPose.Looking) return reduceMotion && fade >= 1 && next == null && idle > 1
        return next == null && fade >= 1 && idle > (if (reduceMotion) 1.5f else patience + 3)
    }
    /** Moving slowly enough that thirty frames a second look the same. */
    val isCalm: Boolean get() {
        if (finger != null || idle <= 1.5f || key >= 0.02f || ring[3] >= 0.02f || morph.x <= 0.97f || queue.isNotEmpty()) return false
        return when (pose) { is AskPose.Looking -> false; AskPose.Resting -> true; else -> age > 3 }
    }
    private val patience: Float get() = if (pose == AskPose.Resting || pose is AskPose.Typing) 45f else 12f

    // MARK: One frame

    fun step(real: Float) {
        val dt = real.coerceIn(0f, 1f / 30)
        var snap = false
        if (reduceMotion) {
            val p = next
            if (p != null) { fade -= dt / 0.16f; if (fade <= 0) { fade = 0f; next = null; apply(p); snap = true } }
            else if (fade < 1) fade = min(1f, fade + dt / 0.22f)
            pace = 0f
            if (age == 0f) snap = true
        } else {
            fade = 1f
            val going = if (pose !is AskPose.Looking && idle > patience) 0f else 1f
            pace += (going - pace) * min(1f, dt * (if (going > pace) 6f else 1.8f))
            if (pace < 0.004f && going == 0f) pace = 0f
        }
        clock += dt * pace; age += dt; idle += dt
        val t = clock; val still = reduceMotion

        var y = 1.28f; var big = 0.95f; var k = 0.34f; var wob = 0f; var up = 0f
        var yaw = sin(t * 0.5f) * 0.45f; var lean = 0f; var spin = 0f; var light = 1f; var focus = 5.75f
        var colour = to.tint; val at = Array(12) { floatArrayOf(0f, 1.28f, 0f, 0f) }
        val people = arrayOfNulls<FloatArray>(4); var out = 0f; var x = 0f
        val lean2 = (finger?.get(0) ?: 0f) / 195
        fun at(i: Int, a: Float, b: Float, c: Float, d: Float) { at[i][0] = a; at[i][1] = b; at[i][2] = c; at[i][3] = d }

        when (val pose = pose) {
            AskPose.Resting, is AskPose.Typing -> {
                val about = pose is AskPose.Typing && pose.form != null
                if (pose == AskPose.Resting && !still && t > dream) {
                    // Left alone, it daydreams now and then.
                    val f = listOf(AskForm.Cup, AskForm.Coupe, AskForm.Cake, AskForm.Bowl)[(t / 9).toInt() % 4]
                    if (t > dream + 2.6f) { queue.clear(); want(AskForm.Drop); dream = t + 8 } else if (queue.isEmpty()) want(f)
                }
                big = (if (isSmall) 0.74f else 0.95f) * (if (about) 1.02f else 1f)
                y = 1.3f + sin(t * 1.1f) * 0.03f
                wob = if (still) 0f else 0.12f + key * 0.5f
                if (!still) {
                    for (i in 0 until 4) {
                        val a = t * (0.42f + i * 0.06f) + i * 2.4f
                        at(i, cos(a) * (0.74f + 0.14f * sin(t * 0.9f + i)), 1.28f + sin(a * 1.13f) * (0.68f + 0.12f * cos(t * 0.7f + i)), sin(a) * 0.4f, (0.1f + 0.03f * sin(t * 1.3f + i * 2f)) * (if (to == AskForm.Drop) 1f else 0.25f))
                    }
                    finger?.let { f ->
                        // It stretches towards a finger held near it.
                        val w = world(f[0], f[1], 0.3f, camX.x, camLift.x); val dx = w[0] - centre[0].x; val dy = w[1] - centre[1].x; val l = max(sqrt(dx * dx + dy * dy), 0.001f); val m = min(l, 1.2f); val nx = dx / l; val ny = dy / l
                        at(10, centre[0].x + nx * m, centre[1].x + ny * m, 0.25f, if (l < 2) 0.13f else 0f)
                        at(11, centre[0].x + nx * m * 0.72f, centre[1].x + ny * m * 0.72f, 0.2f, if (l < 2) 0.2f else 0f)
                        k = 0.42f; x = lean2 * 0.2f; yaw += lean2 * 0.5f; lean = -lean2 * 0.1f
                    }
                }
            }
            is AskPose.Looking -> {
                k = 0.16f; y = 1.36f + sin(t * 2.2f) * 0.03f; wob = if (still) 0f else 0.3f; big = 1f; spin = if (still) 0f else 1.5f
                if (!still) for (i in 0 until 7) {
                    val a = t * (1.9f + i * 0.21f) + i * 1.9f; val far = (0.5f + 0.5f * sin(t * (2.2f + i * 0.27f) + i * 2.1f)).pow(1.4f)
                    at(i, cos(a) * (0.35f + 1.15f * far), 1.35f + sin(a * 1.31f + i) * (0.3f + 0.85f * far), sin(a) * (0.3f + 0.9f * far), (0.085f + 0.06f * (1 - far)) * ease(0f, 0.4f, age))
                }
            }
            is AskPose.Photo -> {
                // The card is exactly the photo's size, so the real picture can take over from the metal one without a jump.
                yaw = 0f; big = 1f; k = 0.2f; light = 0.45f
                y = world(0f, pose.above, 0f, 0f, 0f)[1]
                val q = screen(floatArrayOf(0f, y, 0f), 0f, 0f)[2]; val w = pose.width; val h = pose.height
                cardW.go(w / 2 / q * 0.985f, 9f, dt, snap = snap); cardH.go(h / 2 / q * 0.97f, 9f, dt, snap = snap)
                up = if (hasPhoto && to == AskForm.Card) ease(0.35f, 0.9f, morph.x) else 0f
                if (!still) {
                    // Two drops run round the edge, then settle with everything else.
                    val life = ease(1f, 1.7f, age) * (1 - ease(8f, 11f, age))
                    for (i in 0 until 2) {
                        val a = t * (0.5f + i * 0.13f) + i * 3.4f; val c = cos(a); val s = sin(a); val m = max(abs(c) / (w / 2 / q + 0.01f), abs(s) / (h / 2 / q + 0.01f))
                        at(i, c / m, y + s / m, -0.05f, life * (0.075f + 0.02f * sin(t * 1.4f + i * 2)))
                    }
                }
            }
            is AskPose.Holding -> {
                y = 1.4f; wob = if (still) 0f else 0.05f; val sway = if (still) 0f else sin(t * 0.6f)
                when (pose.form) { AskForm.Ring -> { big = 0.86f; yaw = sway * 0.5f }; AskForm.Suitcase -> yaw = -0.35f + sway * 0.3f; else -> yaw = -0.5f + sway * 0.3f }
            }
            is AskPose.Declining -> {
                y = 1.4f; big = 0.86f; wob = if (still) 0f else 0.05f
                yaw = if (pose.form == AskForm.Question && !still) sin(t * 0.6f) * 0.5f else 0f
                if (pose.form != AskForm.Question && !still) x = sin(age * 24) * 0.11f * ease(0f, 0.15f, age) * (1 - ease(0.7f, 1.3f, age))
            }
            is AskPose.Count -> {
                big = 0f; focus = 6.1f; colour = pose.form.tint
                out = if ((still || age > 0.12f) && pose.n > 0) (min(pose.n, 12) - 1) * 0.55f + 1 else 0f
            }
            is AskPose.People -> {
                big = 0f; colour = AskForm.Drop.tint; val n = min(pose.know.size, 4)
                for (i in 0 until n) {
                    val s = 0.36f + pose.know[i].coerceIn(0f, 1f) * 0.18f; val px = (i - (n - 1) / 2f) * 0.8f; val py = 1.3f + (if (still) 0f else sin(t * 1.2f + i * 1.7f) * 0.02f)
                    people[i] = floatArrayOf(px, py, s); at(i, px, py, 0f, if (age < 0.3f && !still) s * 0.55f else 0f)
                }
            }
            is AskPose.Split -> {
                big = 0f; k = 0.55f; colour = AskForm.Drop.tint; val pull = if (still) 1f else 1 + 0.05f * sin(t * 1.1f)
                listOf(floatArrayOf(-0.66f, 1.3f, 0.3f + 0.2f * pose.a), floatArrayOf(0.66f, 1.3f, 0.3f + 0.2f * pose.b), floatArrayOf(-0.05f, 1.3f, 0.05f), floatArrayOf(0.2f, 1.3f, 0.045f)).forEachIndexed { i, p ->
                    at(i, p[0] * pull, p[1] + (if (still) 0f else sin(t * 1.3f + i) * 0.02f), 0f, p[2] * (if (still) 1f else 1 + 0.03f * sin(t * 1.9f + i * 2)))
                }
            }
        }

        // Shapes, one after another.
        if (snap) queue.lastOrNull()?.let { from = it; to = it; queue.clear(); morph = AskSpring(1f) }
        if (queue.isNotEmpty() && morph.x > 0.93f) { from = to; to = queue.removeFirst(); morph = AskSpring(0f); key = max(key, 0.4f) }
        val searching = pose is AskPose.Looking
        morph.go(1f, if (searching) 15f else 11f, dt, 0.82f, snap)
        if (pose !is AskPose.Count && pose !is AskPose.People && pose !is AskPose.Split) colour = to.tint
        for (i in 0 until 3) tint[i].go(colour[i], 5f, dt, snap = snap)

        key *= exp(-dt * 5); ringAge += dt; ring[3] *= exp(-dt * 2.6f)
        size.go(big, if (big > 0) 10f else 17f, dt, if (big > 0) 0.6f else 1f, snap)
        // The shake of the head follows its own path; a spring would swallow it.
        if (pose is AskPose.Declining && age < 1.3f) { centre[0].x = x; centre[0].v = 0f } else centre[0].go(x, 7f, dt, 0.8f, snap)
        centre[1].go(y, 8f, dt, 0.75f, snap)
        if (spin > 0) { turn.v += (spin - turn.v) * min(1f, dt * 6); turn.x += turn.v * dt } else {
            // Unwind the short way round.
            val round = 2 * PI.toFloat(); turn.x -= round(turn.x / round) * round; turn.go(yaw, 8f, dt, snap = snap)
        }
        tilt.go(lean, 7f, dt, snap = snap); melt.go(k, 9f, dt, snap = snap); wobble.go(wob, 8f, dt, snap = snap)
        photo.go(up, if (up > 0) 8f else 13f, dt, snap = snap)
        if (out > 0 || counted.x > 0.02f) counted.go(out, if (out > 0) 3.4f else 12f, dt, snap = snap) else counted = AskSpring(0f)
        for (i in 0 until 12) {
            for (j in 0 until 3) drops[i][j].go(at[i][j], if (searching) 15f else if (i > 9) 13f else 9f, dt, 0.72f, snap)
            drops[i][3].go(at[i][3], 11f, dt, snap = snap)
        }
        for (i in 0 until 4) {
            val p = people[i]
            if (p != null) { friendAt[i][0] = p[0]; friendAt[i][1] = p[1]; friendSize[i].go(if (still || age > 0.1f + i * 0.1f) p[2] else 0f, 11f, dt, 0.55f, snap) } else friendSize[i].go(0f, 20f, dt, snap = snap)
        }
        camX.go(if (still) 0f else lean2 * 0.6f, 5f, dt, snap = snap); camLift.go(lift, 8f, dt, snap = snap)
        camFocus.go(focus, 7f, dt, snap = snap); camLight.go(light, 6f, dt, snap = snap)
        (pose as? AskPose.Count)?.let { countForm = it.form; countMany = it.n.coerceIn(0, 12) }
    }

    // MARK: What the shader reads (assets/ask/shape.frag, u[0] and on)

    fun uniforms(pixelWidth: Float, pixelHeight: Float, unit: Float): FloatArray {
        val m = morph.x.coerceIn(0f, 1f); val s = max(0f, size.x)
        // The photo is still coming up while the surface moves; both settle together.
        val moving = if (pose is AskPose.Photo) (if (reduceMotion) 0f else 1 - ease(0.5f, 1.25f, age)) else 0f
        val crop = cardW.x / max(cardH.x, 0.01f) / photoShape
        val u = FloatArray(FLOATS * 4); var n = 0
        fun put(a: Float, b: Float, c: Float, d: Float) { u[n++] = a; u[n++] = b; u[n++] = c; u[n++] = d }
        put(pixelWidth, pixelHeight, unit, clock)
        put(camX.x, camLift.x, camFocus.x, camLight.x)
        put(tint[0].x, tint[1].x, tint[2].x, 0f)
        put(centre[0].x, centre[1].x, centre[2].x, s)
        put(cardW.x, cardH.x, 0.1f, countMany.toFloat())
        put(from.ordinal.toFloat(), to.ordinal.toFloat(), m, wobble.x + (if (reduceMotion) 0f else 0.4f * sin(m * PI.toFloat())))
        put(turn.x, tilt.x, max(melt.x, 0.01f), ringAge * 13)
        put(ring[0], ring[1], ring[2], if (reduceMotion) 0f else ring[3] * 0.12f)
        put(if (counted.x > 0.02f) 1f else 0f, 1.42f, countForm.ordinal.toFloat(), counted.x)
        put(photo.x.coerceIn(0f, 1f), moving, if (crop > 1) 1f else crop, if (crop > 1) 1 / crop else 1f)
        put(0f, 0f, 0f, 0f)
        put(fade, if (reduceMotion) 0f else clock % 1f, 0f, 0f)
        for (i in 0 until 4) put(friendAt[i][0], friendAt[i][1], 0f, max(0f, friendSize[i].x))
        for (d in drops) put(d[0].x, d[1].x, d[2].x, max(0f, d[3].x))
        // One sphere around everything the shader will draw above the floor. Anything outside it costs nothing.
        val reach = sqrt(cardW.x * cardW.x + cardH.x * cardH.x) + 0.12f
        sphere(u, if (from == AskForm.Card && m < 0.999f || to == AskForm.Card) max(reach, if (from == to) 0f else 1.34f) else 1.34f).copyInto(u, 40)
        return u
    }

    companion object {
        const val WIDTH = 390f; const val HEIGHT = 560f; const val FLOATS = 28

        /** [far] is how far the one big shape reaches from its middle, at size 1. */
        fun sphere(u: FloatArray, far: Float): FloatArray {
            val balls = ArrayList<FloatArray>(); fun g(i: Int, j: Int) = u[i * 4 + j]
            // Room for the wobble and the ring from a touch.
            if (g(3, 3) > 0.02f) balls += floatArrayOf(g(3, 0), g(3, 1), g(3, 2), g(3, 3) * (far + 0.11f * g(5, 3)) + g(7, 3) * 0.5f)
            if (g(8, 0) > 0.5f) balls += floatArrayOf(0f, g(8, 1), 0f, 1.8f)
            for (i in 12 until 16) if (g(i, 3) >= 0.02f) balls += floatArrayOf(g(i, 0), g(i, 1), 0f, g(i, 3) * 1.3f)
            // Two drops that melt together bulge by a sixth of the melt.
            for (i in 16 until 28) if (g(i, 3) >= 0.004f) balls += floatArrayOf(g(i, 0), g(i, 1), g(i, 2), g(i, 3) + g(6, 2) / 6)
            if (balls.isEmpty()) return floatArrayOf(0f, 1.3f, 0f, 0.01f)
            val c = FloatArray(3) { j -> (balls.minOf { it[j] - it[3] } + balls.maxOf { it[j] + it[3] }) / 2 }
            val r = balls.maxOf { b -> sqrt((0 until 3).sumOf { j -> ((b[j] - c[j]) * (b[j] - c[j])).toDouble() }).toFloat() + b[3] }
            return floatArrayOf(c[0], c[1], c[2], r)
        }

        // MARK: The camera, the same one the shader uses

        fun ease(a: Float, b: Float, x: Float): Float { val t = ((x - a) / (b - a)).coerceIn(0f, 1f); return t * t * (3 - 2 * t) }
        private class View(val eye: FloatArray, val f: FloatArray, val r: FloatArray, val u: FloatArray)
        private fun view(x: Float): View {
            fun unit(v: FloatArray): FloatArray { val l = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); return floatArrayOf(v[0] / l, v[1] / l, v[2] / l) }
            val eye = floatArrayOf(x * 0.32f, 2.35f, 6f); val f = unit(floatArrayOf(x * 0.1f - eye[0], 1.2f - eye[1], -eye[2])); val r = unit(floatArrayOf(-f[2], 0f, f[0]))
            return View(eye, f, r, floatArrayOf(r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0]))
        }
        /** Where something in the picture lands: across, up, and how many drawing points one unit is there. */
        fun screen(p: FloatArray, x: Float, lift: Float): FloatArray {
            val c = view(x); val d = FloatArray(3) { p[it] - c.eye[it] }
            fun dot(a: FloatArray) = d[0] * a[0] + d[1] * a[1] + d[2] * a[2]
            val w = dot(c.f)
            return floatArrayOf(660 * dot(c.r) / w, 660 * dot(c.u) / w + lift, 660 / w)
        }
        /** The other way: what's under this point of the screen, at this depth. */
        fun world(qx: Float, qy: Float, z: Float, x: Float, lift: Float): FloatArray {
            val c = view(x); val d = FloatArray(3) { c.f[it] * 660 + c.r[it] * qx + c.u[it] * (qy - lift) }; val k = (z - c.eye[2]) / d[2]
            return FloatArray(3) { c.eye[it] + d[it] * k }
        }
    }
}

/** What the words make it think of, before anything is sent. Only for the shape: the answer never depends on it. */
object AskWords {
    /** Starts of words, in the languages Chili speaks; a space at the end means the whole word. The first list that matches wins. */
    private val lists: List<Pair<AskForm, List<String>>> = listOf(
        AskForm.Cup to listOf("coffee", "latte", "caf", "matcha", "flat white", "espresso", "cappuc", "cortado", "kaw", "kafej", "tea ", "herbat"),
        AskForm.Coupe to listOf("cocktail", "negroni", "wine", "bar ", "bars ", "drink", "martini", "beer", "coctel", "cóctel", "vino", "vinho", "bebid", "cerveza", "cerveja", "copas", "drinki", "wino", "piwo", "koktajl"),
        AskForm.Pizza to listOf("pizz", "margherita"),
        AskForm.Cake to listOf("tiramis", "cake", "dessert", "croissant", "postre", "tarta", "sobremesa", "bolo", "ciast", "deser", "tort "),
        AskForm.Cone to listOf("gelat", "ice cream", "helado", "sorvete", "gelado", "lody"),
        AskForm.Bowl to listOf("ramen", "noodle", "pho ", "hummus", "curry", "soup", "laksa", "pasta", "paella", "sopa", "zup", "makaron", "poke "),
        AskForm.Person to listOf("who", "friend", "quién", "quien", "amig", "quem", "kto", "znajom"),
        AskForm.Suitcase to listOf("trip", "going to", "days in", "flight", "viaj", "viag", "vuelo", "voo", "podróż", "podroz", "wyjazd", "lot "),
        AskForm.Pin to listOf("where", "near", "dónde", "donde", "cerca", "onde", "perto", "gdzie", "blisko", "niedaleko"),
        AskForm.Fork to listOf("eat ", "eating", "food", "order", "dinner", "lunch", "breakfast", "brunch", "vegetarian", "falafel", "shawarma", "burger", "sushi", "taco",
        "comer", "comida", "cena", "almuerzo", "almoço", "jantar", "jeść", "jesc", "kolacj", "obiad", "śniadan"),
    )
    fun form(text: String): AskForm? {
        // A space each side, so "bar" is found in "a bar" but not in "embarrassing".
        val t = " " + text.lowercase().map { if (it.isLetterOrDigit()) it else ' ' }.joinToString("") + " "
        return if (t.length <= 4) null else lists.firstOrNull { l -> l.second.any { (" $it") in t } }?.first
    }
}
