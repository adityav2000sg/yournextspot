package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable

/** Every link out to a store or a page, tagged with where it was shared (ShareLinks in ShareCard.swift). */
object ShareLinks {
    enum class Source(val raw: String) { Invite("invite"), Guest("guest"), List("list"), City("city"), HotTakes("hottakes"), Venue("venue"), Showdown("showdown"), Clip("clip"), ShareCard("share-card"), Story("story") }
    /** Chili on the App Store: whoever gets a card is as likely to have an iPhone. */
    fun appStore(s: Source) = "https://apps.apple.com/app/id6843389615?pt=128683636&ct=${s.raw}&mt=8"
    const val appStorePage = "https://apps.apple.com/app/id6843389615"
    /** Chili on Google Play: for updating and reviewing on this phone. */
    const val playPage = "https://play.google.com/store/apps/details?id=com.adityavaidya.chili"
}

/**
 * The invite ladder (InviteLadder.swift): 1 friend = a Host seal, 3 = Ember and Saffron, 10 = the Scoville card finish.
 * Counted by the server (`invitedCount` on /me). Nothing in Chili waits on it, and a reward once earned stays.
 */
object InviteLadder {
    const val seal = 1; const val colours = 3; const val scoville = 10
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** People who joined through you, never less than the most we've seen. */
    val count: Int get() {
        val now = Session.user?.invitedCount ?: 0; val best = prefs.getInt("ladder.best", 0)
        if (now > best) prefs.edit().putInt("ladder.best", now).apply()
        return maxOf(now, best)
    }
    /** Every perk without inviting anyone: Chili's founder, and the people with First Edition. */
    val isFounder get() = Session.user?.founder == true || Session.user?.edition != null
    val hasSeal get() = isFounder || count >= seal
    val hasScoville get() = isFounder || count >= scoville
    /** The card finish you picked: "scoville", or "" for your eating type's own. */
    const val finishKey = "card.finish"
    val scovilleOn get() = hasScoville && prefs.getString(finishKey, null) == "scoville"
    fun message(link: String) = L("Come eat with me on Chili. It's where I keep my best restaurants, cafés and bars. %@", link)
    /** Your invite link (it makes whoever opens it your friend), else the App Store. */
    val link: String get() = Session.user?.inviteUrl ?: ShareLinks.appStore(ShareLinks.Source.Invite)
}

/** Ember and Saffron, from three friends on Chili too (GrowthCards.swift). */
object InviteReward {
    const val goal = 3
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val earned get() = Store.friends.size >= goal || InviteLadder.isFounder || InviteLadder.count >= InviteLadder.colours
    val unlocked: Boolean get() = prefs.getBoolean("reward.colours", false) || earned
    fun note() { if (earned) prefs.edit().putBoolean("reward.colours", true).apply() }
}

/** Who joined Chili through you: how many, and the ones who are your friends, newest first. Anyone else is only counted. */
@Serializable
data class InvitedPeople(val count: Int, val people: List<Friend> = emptyList()) {
    /** "Dheeraj, Nina and 5 more", out of `total`. null when there's nobody to name. */
    fun names(total: Int): String? {
        val n = people.map { it.name.split(" ").first() }; val a = n.firstOrNull() ?: return null
        if (n.size == 1) return if (total > 1) L("%@ and %lld more", a, total - 1) else a
        return if (total > 2) L("%@, %@ and %lld more", a, n[1], total - 2) else L("%@ and %@", a, n[1])
    }
    companion object {
        suspend fun load(): InvitedPeople? {
            if (AppConfig.demo) return InvitedPeople(InviteLadder.count, Store.friends.take(InviteLadder.count))
            if (Api.token == null) return null
            return try { Api.call<InvitedPeople>("GET", "/me/invited") } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        }
    }
}
