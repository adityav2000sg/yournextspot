package com.adityavaidya.chili.app.ask

import kotlin.test.*

/** The living shape's movement, without a screen (AskMotionTests.swift). */
class AskMotionTests {
    private fun run(m: AskMotion, seconds: Float) { repeat((seconds * 60).toInt()) { m.step(1 / 60f) } }

    @Test fun `rests, wakes and answers`() {
        val m = AskMotion(); run(m, 60f); assertTrue(m.isStill, "left alone it stops drawing")
        m.set(AskPose.Looking(listOf(AskForm.Pin, AskForm.Fork))); assertFalse(m.isStill); run(m, 90f); assertFalse(m.isStill, "it never stops while it's looking")
        m.set(AskPose.Holding(AskForm.Cup)); run(m, 3f); val u = m.uniforms(780f, 1120f, 2f)
        assertEquals(AskForm.Cup.ordinal.toFloat(), u[5 * 4 + 1]); assertEquals(28 * 4, u.size); assertTrue(u.all { it.isFinite() }); assertTrue(u[43] > 0.5f)
        run(m, 20f); assertTrue(m.isStill)
    }
    @Test fun `counts no more than twelve and never one too many`() {
        val m = AskMotion(); m.set(AskPose.Count(AskForm.Coupe, 40)); run(m, 6f); val u = m.uniforms(100f, 100f, 1f); assertEquals(12f, u[4 * 4 + 3]); assertEquals(1f, u[8 * 4])
    }
    @Test fun `with less motion it fades instead`() {
        val m = AskMotion(); m.reduceMotion = true; m.step(1 / 60f); m.set(AskPose.Holding(AskForm.Pizza)); run(m, 0.1f)
        assertTrue(m.uniforms(1f, 1f, 1f)[44] < 1f); run(m, 1f); val u = m.uniforms(1f, 1f, 1f); assertEquals(1f, u[44]); assertEquals(AskForm.Pizza.ordinal.toFloat(), u[21])
    }
    @Test fun `the camera goes both ways`() {
        val w = AskMotion.world(60f, -40f, 0.3f, 0.2f, 10f); val s = AskMotion.screen(w, 0.2f, 10f); assertEquals(60f, s[0], 0.05f); assertEquals(-40f, s[1], 0.05f)
    }
    @Test fun `words become shapes`() {
        assertEquals(AskForm.Cup, AskWords.form("a flat white near me")); assertEquals(AskForm.Coupe, AskWords.form("best bar in town")); assertNull(AskWords.form("embarrassing")); assertEquals(AskForm.Suitcase, AskWords.form("viaje a Roma")); assertNull(AskWords.form("a"))
    }
    /** Set CHILI_ASK_DUMP to a file: what the shader reads for each pose, to draw them off the phone. */
    @Test fun dump() {
        val file = System.getenv("CHILI_ASK_DUMP") ?: return; val out = StringBuilder("{")
        fun shot(name: String, p: AskPose, s: Float, photo: Boolean = false) { val m = AskMotion(); m.hasPhoto = photo; run(m, 0.5f); m.set(p); run(m, s); if (out.length > 1) out.append(","); out.append("\"$name\":[${m.uniforms(585f, 840f, 1.5f).joinToString(",")}]") }
        shot("resting", AskPose.Resting, 2f); shot("cup", AskPose.Holding(AskForm.Cup), 3f); shot("looking", AskPose.Looking(listOf(AskForm.Pin)), 1.2f); shot("seven", AskPose.Count(AskForm.Cup, 7), 5f)
        shot("people", AskPose.People(listOf(1f, 0.6f, 0.4f)), 3f); shot("photo", AskPose.Photo(320f, 290f, -38f), 4f, true); shot("pin", AskPose.Holding(AskForm.Pin), 3f); shot("question", AskPose.Declining(AskForm.Question), 3f)
        java.io.File(file).writeText("$out}")
    }
}
