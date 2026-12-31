package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

/**
 * What you don't eat or drink (Dietary.swift). Kept on the phone, so onboarding can ask before you've signed in, and on your
 * account (PATCH /me), which the server's picks already weigh. The phone weighs it too, wherever it ranks on its own.
 */
object Dietary {
    enum class Need(val raw: String) {
        Vegetarian("vegetarian"), Vegan("vegan"), Halal("halal"), Kosher("kosher"), NoPork("no-pork"), NoAlcohol("no-alcohol"), GlutenFree("gluten-free");
        val title: String get() = L(when (this) {
            Vegetarian -> "Vegetarian"; Vegan -> "Vegan"; Halal -> "Halal"; Kosher -> "Kosher"; NoPork -> "No pork"; NoAlcohol -> "No alcohol"; GlutenFree -> "Gluten-free"
        })
        companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
    }

    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val KEY = "dietary"
    private const val PENDING = "dietary.pending"
    private fun kept(l: List<String>) = l.joinToString(",")

    /** Yours. */
    var needs: Set<Need> by mutableStateOf((d.getString(KEY, null) ?: "").split(",").mapNotNull(Need::of).toSet())
        private set

    /** Fills the session's hooks. Called once, when Chili starts. */
    fun start() { Links.dietaryAdopt = ::adopt; Links.dietaryForget = ::forget }

    val raw: List<String> get() = Need.entries.filter { it in needs }.map { it.raw }
    /** "Vegetarian, halal", for the Settings row. */
    val summary: String get() {
        val t = Need.entries.filter { it in needs }.map { it.title }
        return if (t.isEmpty()) L("Anything goes") else (t.take(1) + t.drop(1).map { it.lowercase() }).joinToString(", ")
    }

    /** A change here: saved on the phone at once, then sent to your account (or as soon as you sign in). */
    fun choose(new: Set<Need>) {
        if (new == needs) return
        needs = new
        d.edit().putString(KEY, kept(raw)).putBoolean(PENDING, true).apply()
        Session.scope.launch { push() }
    }
    fun toggle(n: Need) {
        var s = if (n in needs) needs - n else needs + n
        // Vegan covers vegetarian: picking one of them drops the other.
        if (n == Need.Vegan && n in s) s = s - Need.Vegetarian
        if (n == Need.Vegetarian && n in s) s = s - Need.Vegan
        choose(s)
    }

    @Serializable private data class Body(val dietary: List<String>)
    @Serializable private data class Answer(val user: MeUser)
    /** Sends a change made here. Failing, it shows "Couldn't save. Retry", and the next sign-in or launch tries again. */
    suspend fun push() {
        if (AppConfig.demo || Api.token == null || !d.getBoolean(PENDING, false)) return
        val sent = raw
        Store.saving {
            val r = Api.call<Answer>("PATCH", "/me", Api.body(Body(sent)))
            Session.save(r.user)
            if (raw == sent) d.edit().putBoolean(PENDING, false).apply()
        }
    }

    /** The account's copy, from /me: it wins unless a change made here is still on its way up. */
    fun adopt(user: MeUser) {
        val server = user.dietary ?: return
        if (d.getBoolean(PENDING, false)) { Session.scope.launch { push() }; return }
        val s = server.mapNotNull(Need::of).toSet()
        if (s == needs) return
        needs = s
        d.edit().putString(KEY, kept(raw)).apply()
    }
    /** Signed out: the next person on this phone starts with nothing picked. */
    fun forget() { needs = emptySet(); d.edit().remove(KEY).putBoolean(PENDING, false).apply() }

    // MARK: How a place sits with it

    /** A score nudge, the same rule as the server's (recs.ts dietFit). */
    fun fit(p: Place): Double = fit(raw, p.experience.raw, p.realCuisine ?: "", p.name)
    fun fit(diet: List<String>, kind: String, cuisine: String, name: String): Double {
        if (diet.isEmpty()) return 0.0
        val text = "$cuisine $name".lowercase()
        fun has(pattern: String) = Regex(pattern).containsMatchIn(text)
        val veg = "vegetarian" in diet || "vegan" in diet
        var d = 0.0
        if ("no-alcohol" in diet && kind == "bar") d -= 3
        if ("vegan" in diet && has("\\bvegan|plant")) d += 1.2
        if (veg && has("vegetarian|\\bveg\\b|vegan|plant|salad|falafel")) d += 0.8
        if (veg && has("steak|bbq|barbecue|grill|burger|yakiniku|churrasc|smokehouse|butcher")) d -= 1
        if ("halal" in diet && has("halal|muslim|malay|turkish|lebanese|middle eastern|arab|persian|pakistani")) d += 1
        if (("halal" in diet || "no-pork" in diet) && has(PORKY)) d -= 2
        if ("kosher" in diet && has("kosher|jewish")) d += 1
        if ("gluten-free" in diet && has("gluten|celiac|coeliac")) d += 0.8
        return d
    }
    private const val PORKY = "pork|bak kut teh|char siu|siu yuk|tonkatsu|lechon|bacon|iberico|charcuterie"

    /** A place that steps right back for you: a bar when you don't drink, a pork place when you don't eat it. */
    fun clashes(p: Place): Boolean = fit(p) <= -2

    /** "Fits you": only when the place itself says it caters for every one of your needs, and nothing says it doesn't. */
    fun fitsClearly(p: Place): Boolean {
        if (needs.isEmpty()) return false
        val text = "${p.realCuisine ?: ""} ${p.name}".lowercase()
        fun has(pattern: String) = Regex(pattern).containsMatchIn(text)
        val vegan = has("\\bvegan\\b|plant[- ]based"); val vegetarian = vegan || has("vegetarian")
        val halal = has("\\bhalal\\b"); val kosher = has("\\bkosher\\b"); val glutenFree = has("gluten[- ]free|coeliac|celiac")
        if (has(PORKY)) return false
        if ((Need.Vegan in needs || Need.Vegetarian in needs) && has("steak|bbq|barbecue|butcher|smokehouse")) return false
        return needs.all { n ->
            when (n) {
                Need.Vegan -> vegan; Need.Vegetarian -> vegetarian; Need.Halal -> halal; Need.Kosher -> kosher; Need.GlutenFree -> glutenFree
                Need.NoPork -> halal || kosher || vegetarian
                Need.NoAlcohol -> p.experience != Experience.Bar && (halal || p.experience == Experience.Coffee)
            }
        }
    }
}
