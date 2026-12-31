package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.SwipeAction


/** What and where a spot is, in one line: "Italian restaurant in Bukit Timah" (KindLight.swift). */
val Place.kindLine: String get() {
    val c = realCuisine?.let(::loc) ?: ""; val at = area.ifEmpty { city }
    // "Hawker in Chinatown", "Specialty coffee in Bukit Timah": these already say what they are.
    val whole = experience != Experience.Restaurant || listOf("hawker", "food", "house", "bakery", "pizzeria", "deli", "stall", "grill", "bistro", "diner", "brasserie", "trattoria", "izakaya")
        .any { realCuisine?.lowercase()?.contains(it) == true }
    if (at.isEmpty()) return c.ifEmpty { loc(experience.single) }
    if (c.isEmpty()) return when (experience) { Experience.Restaurant -> L("Restaurant in %@", at); Experience.Coffee -> L("Café in %@", at); Experience.Bar -> L("Bar in %@", at) }
    return if (whole) L("%@ in %@", c, at) else L("%@ restaurant in %@", c, at)
}

/** Onto your Hit list from a friend's visit, or off it (WantNow.swift). */
fun Store.wantFrom(v: FriendVisit) {
    val on = v.place in wantToGo; val who = FirstName.of(v.friend.name)
    undoable(if (on) L("Took %@ off your Hit list", v.place.name) else L("Added %@ to your Hit list, from %@", v.place.name, who)) { setHitList(v.place, !on) }
    if (!on) Links.wantReason(v.place.id, who)
}

/** A friend's visit, swiped: onto your Hit list (or off it), from them. */
@androidx.compose.runtime.Composable
fun iWantToGo(v: FriendVisit): SwipeAction {
    val on = v.place in Store.wantToGo
    return SwipeAction(if (on) L("Saved") else L("I want to go"), if (on) "bookmark.slash" else "bookmark", Ember.stem) { Store.wantFrom(v) }
}

/** A city as it's shown: its name in your language ("Singapur"), or "Elsewhere". */
fun locCity(name: String): String = if (name == "Elsewhere") com.adityavaidya.chili.kit.L(name) else com.adityavaidya.chili.kit.L10n.city(name)
