package com.adityavaidya.chili.app.nudges

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import java.time.ZonedDateTime

/*
 * WalkPast.swift: "Burnt Ends is right here", a heads-up when you walk near a spot on your hit list.
 * The phone does all the watching: the 19 saved spots nearest to you, swapped as you move. Nothing about where you are is
 * sent to our server. One a week with Chili's other ideas, the same place at most once a month, only at sensible hours for
 * the kind of place, and "Not today" quiets that place for a week.
 * Android has no "you've settled somewhere" from the system, so How was it? follows only a saved place you stayed at.
 */
object WalkPast {
    private const val prefix = "walk:"
    private const val radius = 150f
    private val ctx: Context get() = ChiliApp.instance

    var enabled by mutableStateOf(defaults.getBoolean("walkPast", false)); private set

    private fun has(p: String) = ctx.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    /** Allowed all the time: what watching places in the background needs. */
    val always: Boolean get() = has(Manifest.permission.ACCESS_FINE_LOCATION) && (Build.VERSION.SDK_INT < 29 || has(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
    /** On, but Android won't let it watch: only Settings can put it right. */
    val needsSettings: Boolean get() = enabled && !always

    /** At launch, and after the phone restarts. */
    fun wake() { if (enabled && always) start() }

    fun setEnabled(on: Boolean) {
        enabled = on
        defaults.edit().putBoolean("walkPast", on).apply()
        if (on) Store.scope.launch {
            Trips.ask()
            if (!Here.allowed) Here.ask(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
            // Android asks for "all the time" on its own, after "while using the app".
            if (Here.allowed && Build.VERSION.SDK_INT >= 29 && !always) Here.ask(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
            if (always) start()
        } else stop()
    }

    fun snooze(placeId: String) { defaults.edit().putLong("walk-snooze-$placeId", System.currentTimeMillis() + 7 * 86_400_000L).apply() }

    private fun intent(action: String) = PendingIntent.getBroadcast(ctx, action.hashCode(), Intent(ctx, WalkReceiver::class.java).setAction(action),
        PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    private const val moved = "com.adityavaidya.chili.walk.MOVED"
    private const val crossed = "com.adityavaidya.chili.walk.CROSSED"

    @SuppressLint("MissingPermission")
    private fun start() {
        // Big moves only (a kilometre or so), like the iPhone's significant location changes.
        val req = LocationRequest.Builder(Priority.PRIORITY_BALANCED_POWER_ACCURACY, 15 * 60_000L).setMinUpdateDistanceMeters(1000f).build()
        runCatching { LocationServices.getFusedLocationProviderClient(ctx).requestLocationUpdates(req, intent(moved)) }
        refresh(Here.last)
    }

    private fun stop() {
        runCatching { LocationServices.getFusedLocationProviderClient(ctx).removeLocationUpdates(intent(moved)) }
        runCatching { LocationServices.getGeofencingClient(ctx).removeGeofences(intent(crossed)) }
    }

    // MARK: What to watch

    private const val fileKey = "walk-places"
    private fun saved(): List<Place> = defaults.getString(fileKey, null)?.let { runCatching { Api.json.decodeFromString(ListSerializer(Place.serializer()), it) }.getOrNull() } ?: emptyList()

    /** Keeps what we watch in step with your hit list and lists (minus anywhere you've already been), plus your old favourites
     *  in other cities, which only matter when you're back there. */
    fun sync() {
        val mine = Store.places.filter { Store.isSaved(it) && !Store.visited(it) }
        val favourites = mutableListOf<Place>()
        Social.home()?.let { home ->
            val seen = HashSet<String>()
            for (v in Store.visits) if (seen.add(v.place.id) && Store.verdictOrNever(v.place).raw >= Rating.GoBack.raw &&
                metres(v.place.lat, v.place.lng, home.lat, home.lng) > 50_000) favourites += v.place
        }
        val places = (mine + favourites).filter { it.lat != 0.0 || it.lng != 0.0 }
        defaults.edit().putString(fileKey, Api.json.encodeToString(ListSerializer(Place.serializer()), places)).apply()
        refresh(Here.last)
    }

    @SuppressLint("MissingPermission")
    internal fun refresh(here: Pair<Double, Double>?) {
        if (!enabled || !always) return
        var all = saved()
        if (here != null) all = all.map { it to metres(here.first, here.second, it.lat, it.lng) }.filter { it.second < 40_000 }.sortedBy { it.second }.map { it.first }
        val chosen = all.take(19)
        val client = LocationServices.getGeofencingClient(ctx)
        runCatching { client.removeGeofences(intent(crossed)) }
        if (chosen.isEmpty()) return
        val fences = chosen.map {
            Geofence.Builder().setRequestId(prefix + it.id).setCircularRegion(it.lat, it.lng, radius)
                .setExpirationDuration(Geofence.NEVER_EXPIRE)
                .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER or Geofence.GEOFENCE_TRANSITION_EXIT).build()
        }
        val req = GeofencingRequest.Builder().setInitialTrigger(0).addGeofences(fences).build()
        runCatching { client.addGeofences(req, intent(crossed)) }
    }

    // MARK: When you walk past

    /** Hours that make sense for each kind of place. */
    private fun sensibleHour(e: Experience, h: Int) = when (e) {
        Experience.Coffee -> h in 7..16
        Experience.Restaurant -> h in 10..21
        Experience.Bar -> h in 16..23
    }

    internal fun entered(id: String, here: Pair<Double, Double>?) {
        if (!enabled || !id.startsWith(prefix)) return
        val pid = id.removePrefix(prefix)
        val p = saved().firstOrNull { it.id == pid } ?: return
        val now = System.currentTimeMillis()
        val goodHour = sensibleHour(p.experience, ZonedDateTime.now().hour)

        // Still here in 45 minutes? Then you went in: ask how it was (once a fortnight per place).
        if (goodHour && Notify.enabled(NotifyKind.howWasIt)) {
            val lastDwell = defaults.getLong("dwell-last-$pid", 0)
            if (lastDwell == 0L || now - lastDwell > 14 * 86_400_000L) {
                defaults.edit().putLong("dwell-last-$pid", now).apply()
                NudgeNotes.scheduleDwell(p)
            }
        }

        if (defaults.getLong("walk-snooze-$pid", 0) > now) return
        val any = defaults.getLong("walk-last", 0)
        if (any > 0 && now - any < 3 * 3_600_000L) return
        if (!goodHour) return
        val dist = here?.let { metres(it.first, it.second, p.lat, p.lng) }

        val latest = Store.visits(p).firstOrNull()
        if (latest != null) {
            // An old favourite: only away from home, only if it's been 60+ days, once a month.
            if (latest.isJustMe || !Notify.mayPost(NotifyKind.favourites) || Store.verdictOrNever(p).raw < Rating.GoBack.raw ||
                now - latest.visitDate.toEpochMilli() <= 60 * 86_400_000L) return
            val last = defaults.getLong("walk-last-$pid", 0)
            if (last > 0 && now - last < 30 * 86_400_000L) return
            val home = Social.home()
            if (home != null && here != null && metres(here.first, here.second, home.lat, home.lng) < 50_000) return
            defaults.edit().putLong("walk-last-$pid", now).putLong("walk-last", now).apply()
            NudgeNotes.postFavourite(p, latest, dist)
            Notify.didPost(NotifyKind.favourites)
        } else {
            if (!Notify.mayPost(NotifyKind.walkPast)) return
            val last = defaults.getLong("walk-last-$pid", 0)
            if (last > 0 && now - last < 30 * 86_400_000L) return
            defaults.edit().putLong("walk-last-$pid", now).putLong("walk-last", now).apply()
            NudgeNotes.postWalkPast(p, dist)
            Notify.didPost(NotifyKind.walkPast)
        }
    }

    internal fun left(id: String) { if (id.startsWith(prefix)) NudgeNotes.cancelDwell(id.removePrefix(prefix)) }

    private fun metres(a: Double, b: Double, c: Double, d: Double): Double {
        val r = FloatArray(1); android.location.Location.distanceBetween(a, b, c, d, r); return r[0].toDouble()
    }
}

/** Big moves (swap what's watched) and crossing into or out of a saved place's streets. */
class WalkReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        LocationResult.extractResult(intent)?.lastLocation?.let { WalkPast.refresh(it.latitude to it.longitude); return }
        val e = GeofencingEvent.fromIntent(intent) ?: return
        if (e.hasError()) return
        val at = e.triggeringLocation?.let { it.latitude to it.longitude }
        for (g in e.triggeringGeofences ?: emptyList()) when (e.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_ENTER -> WalkPast.entered(g.requestId, at)
            Geofence.GEOFENCE_TRANSITION_EXIT -> WalkPast.left(g.requestId)
        }
    }
}
