package com.adityavaidya.chili.core

/** Chats with friends (Chats.swift). Closed until the chat screens are in. */
object Chats {
    val isOn: Boolean get() = false
    class Said(val words: String, val new: Boolean)
    fun line(friend: String, since: java.time.Instant?): Said? = null
    fun unread(friend: String): Int = 0
    fun crewId(id: String): String? = if (id.startsWith("crew:")) id.removePrefix("crew:") else null
    var onScreen: String? = null
    fun drop(id: String) {}
    suspend fun report(crew: String, reason: String) {}
    suspend fun load(force: Boolean = false) {}
}
