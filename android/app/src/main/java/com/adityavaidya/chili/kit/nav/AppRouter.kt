package com.adityavaidya.chili.kit.nav

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.FriendVisit

/**
 * Asking for a screen from anywhere: a notification, a link, a row on another tab (AppRouter in Intents.swift). Whoever has
 * the screen watches its slot, sets it back to null and opens it.
 */
object AppRouter {
    /** Each tab's own pages, by tab key, and the tab that's showing. The shell fills these in. */
    val stacks = mutableStateMapOf<String, PageStack>()
    var showing by mutableStateOf("home")
    /** "friends", "passport": the shell goes there. */
    var tab by mutableStateOf<String?>(null)

    fun stack(tab: String): PageStack = stacks.getOrPut(tab) { PageStack() }
    /** On top of whatever is showing now, or on the tab named. */
    fun open(page: Page, on: String? = null) {
        if (on != null && on != showing) tab = on
        stack(on ?: showing).push(page)
    }

    var openSearch by mutableStateOf(false)
    var quickLog by mutableStateOf(false)
    /** The 1 December notification: open Hot Takes itself. */
    var openRecap by mutableStateOf(false)
    /** Your tab, on Friends. */
    var openTab by mutableStateOf(false)
    /** Someone who followed you, or said yes: their page. */
    var openPerson by mutableStateOf<Friend?>(null)
    var openActivity by mutableStateOf(false)
    var openCalendar by mutableStateOf(false)
    /** A friend logged somewhere with you: open their invite, by the shared visit's id. */
    var openOuting by mutableStateOf<String?>(null)
    /** The weekly "worth sharing" note: that visit's card. */
    var shareVisit by mutableStateOf<String?>(null)
    /** Everyone's verdicts, turned over together once yours is in: the shared visit's id. */
    var reveal by mutableStateOf<String?>(null)
    /** The full card from a Waiting on you row. */
    var fullCard by mutableStateOf<FullCard?>(null)
    var openList by mutableStateOf<String?>(null)
    var openBest by mutableStateOf<Best?>(null)
    /** A like or comment push about a friend's visit. */
    var openFriendVisit by mutableStateOf<FriendVisit?>(null)
    /** "Sam just joined Chili": their card, with Add. */
    var openJoined by mutableStateOf<Joined?>(null)
    /** Someone's shared list or guide, by its token. */
    var openSharedList by mutableStateOf<String?>(null)
    var openGuide by mutableStateOf<String?>(null)
    /** Make your own guide to a city. */
    var makeGuide by mutableStateOf<String?>(null)
    var openWeb by mutableStateOf<String?>(null)
    var openCrew by mutableStateOf<String?>(null)
    var openChat by mutableStateOf<Friend?>(null)
    var openRequests by mutableStateOf(false)
    /** A push about your own visit: the place page opens it once it's up (by client key). */
    var ownVisitToOpen: String? = null

    data class Joined(val id: String, val name: String)
    data class Best(val kind: Experience? = null, val cuisine: String? = null)
    /** A visit to finish on the full card: one of yours, or a shared visit you're adding yours to. */
    data class FullCard(val visitId: String? = null, val outingId: String? = null, val place: com.adityavaidya.chili.core.Place? = null, val date: java.time.Instant? = null)
}
