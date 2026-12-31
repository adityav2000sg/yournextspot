package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.Days
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer

/** When you saved a place yourself, on this phone (HitSince in Nudges.swift). Saves from before this, or from another phone, have no date and none is shown. */
object HitSince {
    private const val KEY = "hit-since"
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val form = MapSerializer(String.serializer(), Long.serializer())
    private fun all(): Map<String, Long> = d.getString(KEY, null)?.let { runCatching { Api.json.decodeFromString(form, it) }.getOrNull() } ?: emptyMap()
    fun set(ids: List<String>, on: Boolean) {
        val m = all().toMutableMap(); val now = Instant.now().epochSecond
        for (id in ids) if (on) m.putIfAbsent(id, now) else m.remove(id)
        d.edit().putString(KEY, Api.json.encodeToString(form, m)).apply()
    }
    /** "August", or null when it's not known or it was this month. */
    fun month(id: String): String? {
        val on = all()[id]?.let { Instant.ofEpochSecond(it).atZone(ZoneId.systemDefault()).toLocalDate() } ?: return null; val now = YearMonth.now()
        return if (YearMonth.from(on) == now) null else Days.say(on, if (on.year == now.year) "LLLL" else "LLLLyyyy")
    }
    fun reset() = d.edit().remove(KEY).apply()
}
