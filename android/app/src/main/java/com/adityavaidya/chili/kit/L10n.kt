package com.adityavaidya.chili.kit

import android.content.Context
import android.icu.text.PluralRules
import androidx.core.os.ConfigurationCompat
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

/**
 * Every word the app shows, in the same five languages as the iPhone app, read from the iPhone's own text file
 * (Localizable.xcstrings, copied by android/tools/sync_ios.py). Nothing is retyped, so a word changed on the iPhone changes
 * here at the next sync.
 *
 * The key is the iPhone's key, exactly as Swift writes it: `Text("How was it?")` is `L("How was it?")`, and
 * `String(localized: "\(n) spots")` is `L("%lld spots", n)`. Swift's `%@` and `%lld` keep their place in the key; the values
 * already use Java's `%s` and `%d`. A key that isn't in the file shows as itself, as on the iPhone.
 */
object L10n {
    /** The iPhone app's languages, in its order. Anything else reads English, as it does there. */
    val languages = listOf("en", "es", "pl", "pt-BR", "pt-PT")

    @Volatile private var words: Map<String, Any> = emptyMap()
    @Volatile private var cities: Map<String, Any> = emptyMap()
    @Volatile private var english: Map<String, Any> = emptyMap()
    @Volatile var language = "en"; private set
    @Volatile private var locale: Locale = Locale.ENGLISH
    private var plurals: PluralRules = PluralRules.forLocale(Locale.ENGLISH)

    /** Loads the phone's language once, at start. Cheap enough for the main thread at launch (about 300 KB of JSON). */
    fun load(context: Context, forced: String? = null) {
        val lang = forced ?: pick(ConfigurationCompat.getLocales(context.resources.configuration).let { l -> (0 until l.size()).mapNotNull { l[it] } })
        language = lang
        locale = Locale.forLanguageTag(lang)
        plurals = PluralRules.forLocale(locale)
        // Android.*.json: the few words only Android needs (its own sign-in), in the same five languages. Never synced over.
        english = read(context, "Localizable", "en") + read(context, "Android", "en")
        words = if (lang == "en") english else read(context, "Localizable", lang) + read(context, "Android", lang)
        cities = read(context, "Cities", lang)
    }

    /** The first of the phone's languages that the iPhone app has. Portuguese without a country reads as Brazil's. */
    fun pick(phone: List<Locale>): String {
        for (l in phone) {
            when (l.language) {
                "en" -> return "en"
                "es" -> return "es"
                "pl" -> return "pl"
                "pt" -> return if (l.country == "PT") "pt-PT" else "pt-BR"
            }
        }
        return "en"
    }

    private fun read(context: Context, table: String, lang: String): Map<String, Any> = runCatching {
        val text = context.assets.open("l10n/$table.$lang.json").bufferedReader().use { it.readText() }
        Json.parseToJsonElement(text).let { it as JsonObject }.mapValues { (_, v) ->
            when (v) {
                is JsonPrimitive -> v.content
                is JsonObject -> v.mapValues { (_, f) -> (f as JsonPrimitive).content }
                else -> ""
            }
        }
    }.getOrDefault(emptyMap())

    /** The words for `key`, with `args` put in. A count picks its plural form by the language's own rules. */
    fun get(key: String, vararg args: Any?): String {
        val entry = words[key] ?: english[key]
        val template = when (entry) {
            is String -> entry
            is Map<*, *> -> {
                val n = args.firstOrNull { it is Number } as Number?
                val form = if (n == null) "other" else plurals.select(n.toDouble())
                (entry[form] ?: entry["other"]) as String? ?: key
            }
            else -> javaFormat(key)
        }
        return if (args.isEmpty()) template.replace("%%", "%") else runCatching { String.format(locale, template, *args) }.getOrDefault(template)
    }

    /** A city's name in this language ("Singapore", "Singapur"), from the iPhone's Cities.xcstrings. */
    fun city(name: String): String = (cities[name] as? String) ?: name

    private val spec = Regex("""%(\d+\$)?(lld|llu|ld|lu|d|u|@)""")
    private fun javaFormat(key: String) = spec.replace(key) { m ->
        val pos = m.groupValues[1]
        if (m.groupValues[2] == "@") "%${pos}s" else "%${pos}d"
    }
}

/** `L("How was it?")`, `L("%lld spots", n)`: the iPhone's words. */
fun L(key: String, vararg args: Any?): String = L10n.get(key, *args)

/** A city as it's shown: its name in your language ("Singapur"), or "Elsewhere". */
fun locCity(name: String): String = if (name == "Elsewhere") L(name) else L10n.city(name)
