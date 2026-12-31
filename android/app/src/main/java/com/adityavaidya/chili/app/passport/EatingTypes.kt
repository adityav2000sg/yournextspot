package com.adityavaidya.chili.app.passport

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import com.adityavaidya.chili.app.pro.CardWear
import kotlinx.serialization.Serializable

/* Your eating type (Archetype.swift): the server reads your visits and names the kind of eater you are. */

/** Each type's name, its card's finish, and what earns it. The rules are the server's (lib/archetype.ts). */
class TypeInfo(private val t: String, private val f: String, private val e: String) { val title get() = L(t); val finish get() = L(f); val earns get() = L(e) }
val eatingTypes: Map<String, TypeInfo> = linkedMapOf(
    "newcomer" to TypeInfo("The Newcomer", "Spark", "Fewer than 4 visits."),
    "night" to TypeInfo("The Night Owl", "Neon Noir", "4 in 10 of your visits are late nights or evening drinks."),
    "brunch" to TypeInfo("The Brunch Romantic", "Mimosa", "4 in 10 visits are breakfast or brunch, mostly food."),
    "ritual" to TypeInfo("The Morning Ritualist", "Crema", "4 in 10 visits are mornings, mostly for coffee."),
    "cafe" to TypeInfo("The Café Hopper", "Honey", "Half your visits are to cafés, and you've been to at least 3."),
    "cocktail" to TypeInfo("The Cocktail Scout", "Negroni", "4 in 10 of your visits are to bars."),
    "aesthete" to TypeInfo("The Aesthete", "Opal", "The places you log are known for how they look."),
    "connoisseur" to TypeInfo("The Connoisseur", "Black Gold", "Most of your spots are expensive."),
    "street" to TypeInfo("The Street Food Purist", "Chili", "3 in 10 visits are to hawker stalls and street food."),
    "gem" to TypeInfo("The Gem Hunter", "Emerald", "3 in 10 of your spots are hidden gems."),
    "explorer" to TypeInfo("The Explorer", "Volt", "At least 8 spots in 8 areas, with few repeat visits."),
    "globetrotter" to TypeInfo("The Globetrotter", "Sunset", "Spots in at least 4 cities."),
    "loyalist" to TypeInfo("The Loyalist", "Wine and Rose Gold", "You go to each place nearly twice on average."),
    "critic" to TypeInfo("The Tough Critic", "Titanium", "At least 8 ratings, with an average of 3 or lower."),
    "enthusiast" to TypeInfo("The Enthusiast", "Flare", "At least 8 ratings, and half of them are Obsessed."),
)
/** What a finish is called (CardWear.name). */
fun finishName(key: String): String = if (key == CardWear.first) "First Edition" else if (key == "scoville") L("Scoville") else eatingTypes[key]?.finish ?: ""

@Serializable
data class Archetype(
    val key: String, val title: String = "", val line: String = "", val mix: Mix? = null, val facts: List<String>? = null,
    /** "Friday dinners", the place you go back to most, and the order you repeat most. */
    val peak: String? = null, val goTo: String? = null, val usual: String? = null,
    val card: Card? = null, val creds: List<Cred>? = null,
) {
    @Serializable data class Mix(val restaurant: Double = 0.0, val coffee: Double = 0.0, val bar: Double = 0.0)
    /** The card's colours, the same as on the Wallet pass (hex), and the art for the top of Passport (dark, light). */
    @Serializable data class Card(val name: String? = null, val background: String? = null, val foreground: String? = null, val label: String? = null, val hero: String? = null, val heroLight: String? = null) {
        /** The same art in another type's finish. The server names every type's the same way. */
        fun wearing(key: String, own: String): Card {
            if (key == own || !CardFinish.palette.containsKey(key)) return this
            fun swap(s: String?) = s?.replace("/$own-hero", "/$key-hero")
            return Card(finishName(key), hero = swap(hero), heroLight = swap(heroLight))
        }
    }
    /** The server names the type in English: here in the app's language. */
    val spoken: Archetype get() = copy(title = L(title), line = L(line), creds = creds?.map { it.spoken })
    /** Up to two titles, for one quiet line under the type. */
    val alsoLine: String? get() = Cred.also(creds, 2)
}
/** What the best-of lists say about you ("Certified bar snob"), strongest first. Part of the type's description. */
@Serializable
data class Cred(val key: String = "", val level: Int = 1, val title: String = "", val fact: String = "", val quip: String = "", val count: Int = 0, val lists: List<ListRef> = emptyList()) {
    @Serializable data class ListRef(val id: String = "", val title: String = "", val been: Int = 0)
    /** The fact is put together again from its parts; in English it stays as the server wrote it. */
    val spoken: Cred get() {
        if (L10n.language == "en") return this
        val at = fact.indexOf(": "); val top = lists.firstOrNull()
        val said = if (key == "globe") L("Best-of lists ticked in %lld cities.", count) else if (count == 1 && at >= 0) L("From the lists: %@.", fact.substring(at + 2).dropLast(1))
            else if (top != null && count > 1) (if (top.been >= count) L("Spots: %lld, all from %@.", count, top.title) else L("Spots: %lld, %lld of them from %@.", count, top.been, top.title)) else fact
        return copy(title = L(title), fact = said, quip = L(quip))
    }
    companion object {
        /** The usable ones: a title to show, each family once. */
        fun clean(c: List<Cred>?): List<Cred> = (c ?: emptyList()).filter { it.title.isNotEmpty() }.distinctBy { it.key.ifEmpty { it.title } }
        fun also(c: List<Cred>?, max: Int): String? = clean(c).take(max).map { it.title }.takeIf { it.isNotEmpty() }?.let { L("Also: %@.", it.joinToString(", ").unbroken) }
        val demo get() = listOf(
            Cred("coffee", 1, "Bean-curious", "2 cafés off the best-of lists, all from Coffee worth the trip 2026.", "Instant is dead to you now.", 2, listOf(ListRef("world-coffee-2026", "Coffee worth the trip 2026", 2))),
            Cred("bars", 1, "Bar-curious", "One bar off the best-of lists: Bar Benfiddich, Tokyo.", "The rest of the list has been warned.", 1, listOf(ListRef("asia-bars-2026", "Asia's 50 Best Bars 2026", 1))),
        )
    }
}

object ArchetypeStore {
    var current by mutableStateOf<Archetype?>(null); private set
    /** Sign-out: the next account has its own type. */
    fun reset() { current = null }
    /** `--es typeKey street` in a test build shows another type. */
    var testKey: String? = null
    suspend fun load(): Archetype? {
        if (AppConfig.demo) {
            if (current == null) {
                // Its facts are worked out from the demo's own visits, as the server does for a real person.
                val m = Facts.mix(Store.visits).map { it.second.toDouble() }; val all = maxOf(1.0, m.sum()); val key = testKey ?: "explorer"
                current = Archetype(key, eatingTypes[key]?.title ?: "The Explorer", "Rarely the same place twice, always somewhere new.", Archetype.Mix(m.getOrElse(0) { 0.0 } / all, m.getOrElse(1) { 0.0 } / all, m.getOrElse(2) { 0.0 } / all),
                    listOf("${Store.spotCount} spots in ${Store.stamps.size} areas", "${Store.cityCount} cities and counting"), Facts.peak(Store.visits)?.label, Store.goTo?.name,
                    card = Archetype.Card("Volt", "#070A03", "#F6F4E2", "#C6E678", AppConfig.apiBase + "/brand/cards/$key-hero@3x.jpg", AppConfig.apiBase + "/brand/cards/$key-herolight@3x.jpg"), creds = Cred.demo).spoken
            }
            return current
        }
        if (Session.user == null) return null
        val who = Store.owner
        try { val a = Api.call<Archetype>("GET", "/me/archetype"); if (Store.owner == who) current = a.spoken } catch (e: CancellationException) { throw e } catch (_: Exception) {}
        return current
    }
}
