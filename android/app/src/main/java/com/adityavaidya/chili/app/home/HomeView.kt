package com.adityavaidya.chili.app.home

import androidx.compose.runtime.Composable
import com.adityavaidya.chili.app.shell.StandIn

/*
 * HomeView.swift, to be copied screen for screen. Until it is, this shows a stand-in so the shell can be used and tested.
 * Whoever ports it replaces this file; the shell only calls HomeView().
 */
@Composable
fun HomeView() {
    StandIn("Home", "HomeView.swift")
}
