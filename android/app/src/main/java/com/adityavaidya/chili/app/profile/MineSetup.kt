package com.adityavaidya.chili.app.profile

import android.content.Intent
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.FreeRules
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.trips.BuiltTrips
import com.adityavaidya.chili.app.trips.Making
import com.adityavaidya.chili.app.trips.MakingPage
import com.adityavaidya.chili.app.trips.TripDaysView
import com.adityavaidya.chili.app.trips.TripMadeUp
import com.adityavaidya.chili.app.trips.TripMaker
import com.adityavaidya.chili.app.trips.TripPlanView
import com.adityavaidya.chili.app.trips.TripPlans
import com.adityavaidya.chili.app.trips.TripDesk
import com.adityavaidya.chili.app.trips.TripOrder
import com.adityavaidya.chili.app.year.CalendarReader
import com.adityavaidya.chili.core.Dietary
import com.adityavaidya.chili.core.Links
import com.adityavaidya.chili.core.PlaceInfoStore
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Destinations
import com.adityavaidya.chili.kit.nav.Route

/** Trips, Ask, Pro, Passport and settings: their pages, and what the store and the session ask of them. Once, when Chili starts. */
object MineSetup {
    fun start() {
        Destinations.show<Making> { MakingPage(it) }
        Destinations.show<Route.Built> { r -> BuiltTrips.all.firstOrNull { it.id == r.id }?.let { TripDaysView(it) } }
        Destinations.show<Route.Trip> { TripPlanView(it.id) }
        Links.cachedCuisine = { PlaceInfoStore.cached(it)?.cuisineName }
        Dietary.start(); Pro.start(); FreeRules.start(); BuiltTrips.start(); TripPlans.start()
    }

    /**
     * Test builds only, as the iPhone's launch arguments: `--es tripsMade many|one|now|done|cancelled`, `--es tripAccess yes|ask|no`,
     * `--es tripCalendar gap|full|booked|...`, `--es tripHour 17`, `--ez proDemo true`, and `--es page trip` or `--es make "Milan next week"`.
     */
    fun test(i: Intent) {
        i.getIntExtra("appearance", -1).let { if (it >= 0) ChiliApp.instance.getSharedPreferences("chili.defaults", 0).edit().putInt("appearance", it).commit() }
        i.getStringExtra("tripAccess")?.let { a -> CalendarReader.testAccess = CalendarReader.Access.entries.firstOrNull { it.name == a } }
        i.getStringExtra("tripCalendar")?.let { c -> CalendarReader.testEvents = { TripMadeUp.events(c) } }
        i.getStringExtra("tripHour")?.toDoubleOrNull()?.let { TripMaker.testHour = it }
        i.getStringExtra("tripsMade")?.let { BuiltTrips.pretend(TripMadeUp.trips(it)) }
        if (i.getBooleanExtra("proDemo", false)) Pro.demoShop = true
        i.getStringExtra("make")?.let { TripDesk.order = TripOrder(it, null, goes = false) }
        if (i.getStringExtra("page") == "trip") BuiltTrips.all.firstOrNull()?.let { AppRouter.open(Route.Built(it.id), "trips") }
    }
}
