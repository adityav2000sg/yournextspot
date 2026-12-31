package com.adityavaidya.chili.core

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Looper
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Where am I: one fix, only while Chili is open (Here in ShowdownGame.swift). Android's question for the location is asked by
 * the screen (`ask`, filled in by MainActivity), so anything that runs by itself never puts it up.
 */
object Here {
    /** Puts Android's question up and waits for the answer. */
    var ask: suspend (Array<String>) -> Boolean = { false }

    private val manager get() = ChiliApp.instance.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
    val allowed: Boolean get() = listOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
        .any { ChiliApp.instance.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    @SuppressLint("MissingPermission")
    private fun known(): Location? = if (!allowed) null else runCatching {
        manager?.let { m -> m.getProviders(true).mapNotNull { p -> runCatching { m.getLastKnownLocation(p) }.getOrNull() }.maxByOrNull { it.time } }
    }.getOrNull()

    /** The last fix the phone has, without asking for a new one or prompting for permission. Latitude first. */
    val last: Pair<Double, Double>? get() = if (AppConfig.demo) null else known()?.let { it.latitude to it.longitude }

    /** `ask` false: use where the phone already lets us look, and never put the system's question up. */
    suspend fun coordinate(ask: Boolean = true, within: Double = 600.0): Pair<Double, Double>? {
        if (AppConfig.demo) return null
        known()?.let { if (System.currentTimeMillis() - it.time < within * 1000) return it.latitude to it.longitude }
        return fix(ask, 6_000)?.let { it.latitude to it.longitude }
    }

    /** Where you are this minute, and how far off that may be. */
    suspend fun fix(ask: Boolean = true, most: Long = 6_000): Location? {
        if (AppConfig.demo) return null
        known()?.let { if (System.currentTimeMillis() - it.time < 45_000 && it.accuracy <= 65) return it }
        if (!allowed) {
            // Never asked during the first open: a system question there blocks the very first tap.
            if (!ask || !ChiliApp.instance.getSharedPreferences("chili.defaults", 0).getBoolean("onboarded", false)) return null
            if (!Here.ask(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) && !allowed) return null
        }
        return withContext(Dispatchers.Main) { one(most) } ?: known()?.takeIf { System.currentTimeMillis() - it.time < 600_000 }
    }

    @SuppressLint("MissingPermission")
    private suspend fun one(most: Long): Location? {
        val m = manager ?: return null
        val got = CompletableDeferred<Location>()
        val l = object : LocationListener {
            override fun onLocationChanged(location: Location) { got.complete(location) }
            override fun onProviderDisabled(provider: String) {}
            override fun onProviderEnabled(provider: String) {}
            @Deprecated("Deprecated in Java") override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
        }
        return try {
            for (p in m.getProviders(true)) if (p != LocationManager.PASSIVE_PROVIDER) runCatching { m.requestLocationUpdates(p, 0L, 0f, l, Looper.getMainLooper()) }
            withTimeoutOrNull(most) { got.await() }
        } finally { runCatching { m.removeUpdates(l) } }
    }
}
