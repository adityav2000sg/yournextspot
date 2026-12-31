package com.adityavaidya.chili.app.ask

import androidx.compose.runtime.Composable
import com.adityavaidya.chili.app.shell.StandIn

/*
 * AskView.swift, to be copied screen for screen. Until it is, this shows a stand-in so the shell can be used and tested.
 * Whoever ports it replaces this file; the shell only calls AskView().
 */
@Composable
fun AskView() {
    StandIn("Ask", "AskView.swift")
}
