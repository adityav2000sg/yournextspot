package com.adityavaidya.chili.app.passport

import androidx.compose.runtime.Composable
import com.adityavaidya.chili.app.shell.StandIn

/*
 * PassportView.swift, to be copied screen for screen. Until it is, this shows a stand-in so the shell can be used and tested.
 * Whoever ports it replaces this file; the shell only calls PassportView().
 */
@Composable
fun PassportView() {
    StandIn("Passport", "PassportView.swift")
}
