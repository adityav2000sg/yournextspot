package com.adityavaidya.chili.core

import android.location.Geocoder
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.Days
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlin.math.round

/** A town by name (HereCity in Showdown.swift). Two decimals is about a kilometre: the city, not the street. */
@Serializable
data class HereCity(
    val name: String,
    /** ISO code ("SG"). */
    val country: String, val lat: Double, val lng: Double,
    /** The US state in full ("Texas"), when there is one. */
    @Transient val state: String? = null,
) {
    /** "Singapore", "Dubai"; a US city with its state, "Galveston, Texas". */
    val label: String get() = state?.let { if (it == name) name else "$name, $it" } ?: name
    companion object {
        fun at(name: String, country: String, lat: Double, lng: Double, state: String? = null) = HereCity(name, country, round(lat * 100) / 100, round(lng * 100) / 100, state)
    }
}

/** The city you're in now, and whether any of your spots are near (Whereabouts in Coverage.swift). */
object Whereabouts {
    /** Null until we have a fix. False when none of your spots is within 50 km. */
    var nearby by mutableStateOf<Boolean?>(null); private set
    var here by mutableStateOf<Pair<Double, Double>?>(null); private set
    /** We've looked for you once, found or not. Until then Home's name waits. */
    var looked by mutableStateOf(false); private set
    /** The city Home was on when we last looked. Another one now was chosen: a spot logged there, or a trip opened. */
    private var left: String? = null
    /** The city you're standing in, yours or not. */
    var city by mutableStateOf<HereCity?>(null); private set
    /** The town you're in, when it isn't one of yours ("Vienna"), so Home can say so. */
    val hereName: String? get() = if (nearby == false) city?.name else null
    private var namedAt: Pair<Double, Double>? = null
    /** Tests: `--es hereAt 1.3048,103.8318` stands there, on the demo's spots. */
    var test: Pair<Double, Double>? = null

    /** The city the phone is in now. Looked up again only once you've moved a couple of kilometres. */
    suspend fun current(ask: Boolean = true): HereCity? {
        if (AppConfig.demo) return city
        val c = Here.coordinate(ask) ?: return city
        here = c
        val was = namedAt
        if (city != null && was != null && metres(was.first, was.second, c.first, c.second) < 2000) return city
        val found = name(c)
        if (found != null) { city = found; namedAt = c }
        // Moved a long way and can't name it yet: say nothing rather than the last city.
        else if (was != null && metres(was.first, was.second, c.first, c.second) > 50_000) city = null
        return city
    }
    @Suppress("DEPRECATION")
    private suspend fun name(c: Pair<Double, Double>): HereCity? = withContext(Dispatchers.IO) {
        if (!Geocoder.isPresent()) return@withContext null
        val m = runCatching { Geocoder(ChiliApp.instance, Days.locale).getFromLocation(c.first, c.second, 1)?.firstOrNull() }.getOrNull() ?: return@withContext null
        val cc = m.countryCode ?: ""
        val n = Place.cityState(cc, c.first, c.second) ?: m.locality ?: m.subAdminArea ?: m.adminArea
        if (n.isNullOrEmpty()) null else HereCity.at(n, cc, c.first, c.second, if (cc == "US") m.adminArea else null)
    }

    /**
     * Switch Home to the city of yours you're in: the one whose spot is nearest you, within 50 km. Nothing that close: Home shows the
     * nearest city you have spots in, and says so. `arrived`: more spots came in while Home was open. Then a city they chose since stays.
     */
    suspend fun update(arrived: Boolean = false) {
        try {
            test?.let { if (AppConfig.demo) { here = it; nearby = true; return } }
            if (AppConfig.demo) return
            val c = Here.coordinate(ask = false) ?: return
            here = c
            val best = (Store.visits.map { it.place } + Store.wantToGo).map { it.cityKey to metres(c.first, c.second, it.lat, it.lng) }.minByOrNull { it.second }
            if (best != null && Store.cities.any { it.id == best.first }) {
                val chosen = arrived && left != null && Store.cityID != left && Store.cityID.isNotEmpty()
                if (!chosen) {
                    nearby = best.second < 50_000
                    if (best.first != Store.cityID) Store.cityID = best.first
                    left = best.first
                } else if (best.first == Store.cityID) nearby = best.second < 50_000
            } else { nearby = null; left = Store.cityID }
            looked = true   // before the city's name is asked for, which can take a second
            current(ask = false)
        } finally { looked = true }
    }
}
