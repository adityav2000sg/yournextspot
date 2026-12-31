package com.adityavaidya.chili.app.shell

import android.net.Uri
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.outings.GuestVisit
import com.adityavaidya.chili.app.passport.GuideLink
import com.adityavaidya.chili.app.showdown.ShowdownDoors
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.InviteAsk
import com.adityavaidya.chili.core.InviteWaiting
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Destinations

/**
 * A link that opens Chili (handle(url) in YourNextSpotApp.swift): a Showdown, a guest visit, a shared list, a city guide,
 * Hot Takes, one of your own places or lists, or a friend's invite. Links opened mid-setup wait until you're in.
 */
object OpenLink {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val onboarding: Boolean get() = !prefs.getBoolean("onboarded", false) && !AppConfig.demo

    /** True when the link was one of ours. */
    fun handle(url: Uri): Boolean {
        val parts = url.pathSegments.filter { it.isNotEmpty() }
        val own = url.scheme == "yournextspot"
        val game = if (own && url.host == "showdown") parts.firstOrNull() else if (parts.firstOrNull() == "showdown") parts.getOrNull(1) else null
        if (game != null) { ShowdownDoors.open(game); return true }
        // A guest link: yournextspot://outing/TOKEN or https://…/o/TOKEN. Signed out, it waits for sign-in.
        if (GuestVisit.link(url, onboarding)) return true
        // The Lock Screen widget: Log it for where you are.
        if (own && url.host == "log") { AppRouter.quickLog = true; return true }
        if (own && url.host == "place") {
            val id = parts.firstOrNull() ?: return true
            // One of yours, or one a friend logged (the friends widget).
            (Store.place(id) ?: Store.friendVisits.firstOrNull { it.place.id == id }?.place)?.let { AppRouter.open(com.adityavaidya.chili.kit.nav.Route.Place(it)) }
            return true
        }
        // Someone's shared list: read-only, with Save all to Chili. Mid-setup, it waits until you're in.
        listToken(url)?.let { t ->
            if (onboarding) prefs.edit().putString("list.waiting", t).apply() else AppRouter.openSharedList = t
            return true
        }
        GuideLink.token(url)?.let { t ->
            if (onboarding) prefs.edit().putString("guide.waiting", t).apply() else AppRouter.openGuide = t
            return true
        }
        // Hot Takes: yours from the app's own link; someone else's page (…/h/<token>) in a browser inside Chili.
        if (own && url.host == "hottakes") { AppRouter.tab = "passport"; AppRouter.openRecap = true; return true }
        if (!own && parts.firstOrNull() == "h") { com.adityavaidya.chili.kit.Leave.web(ChiliApp.instance, url.toString()); return true }
        // One of your own lists. (yournextspot://list/<token> is kept for shared lists.)
        if (own && url.host == "mylist") {
            val id = parts.firstOrNull() ?: return true
            if (Store.lists.any { it.id == id }) AppRouter.openList = id
            return true
        }
        // A friend's invite (?k= makes you friends at once, &c= puts you in their crew). It waits, and Friends shows it.
        val ask = invite(url) ?: return false
        AppRouter.tab = "friends"
        InviteWaiting.save(ask)
        if (Api.token == null && !onboarding) Store.banner = L("Sign in from your profile and their request will be waiting.")
        return true
    }

    /** Setup is done: the shared list or guide opened during it. */
    fun afterSetup() {
        prefs.getString("list.waiting", null)?.let { prefs.edit().remove("list.waiting").apply(); AppRouter.openSharedList = it }
        prefs.getString("guide.waiting", null)?.let { prefs.edit().remove("guide.waiting").apply(); AppRouter.openGuide = it }
    }

    private fun listToken(url: Uri): String? {
        val parts = url.pathSegments.filter { it.isNotEmpty() }
        val t = if (url.scheme == "yournextspot") (if (url.host == "list") parts.firstOrNull() else null) else if (parts.firstOrNull() == "l") parts.getOrNull(1) else null
        return t?.takeIf { it.isNotEmpty() }?.take(40)
    }

    /** Only a well-formed token counts: sixteen letters, digits, _ or -, and anything after them (a full stop pasted along) left off. */
    private fun crewToken(s: String?): String? {
        val m = Regex("^[A-Za-z0-9_-]{16}").find(s ?: return null) ?: return null
        return if (s.substring(m.range.last + 1).none { it.isLetterOrDigit() || it == '_' || it == '-' }) m.value else null
    }

    /** yournextspot://invite/CODE or https://…/invite/CODE?k=…&c=… (InviteAsk(url:) in CrewLinks.swift). */
    fun invite(url: Uri): InviteAsk? {
        val parts = url.pathSegments.filter { it.isNotEmpty() }
        val code = (if (url.host == "invite") parts.firstOrNull() else if (parts.firstOrNull() == "invite") parts.getOrNull(1) else null)?.takeIf { it.isNotEmpty() } ?: return null
        val key = url.getQueryParameter("k")?.takeIf { it.isNotEmpty() }
        val crew = crewToken(url.getQueryParameter("c"))
        return InviteAsk(code, key, crew)
    }
}
