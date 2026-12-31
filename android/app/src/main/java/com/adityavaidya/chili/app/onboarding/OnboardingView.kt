package com.adityavaidya.chili.app.onboarding

import androidx.compose.runtime.Composable
import com.adityavaidya.chili.app.shell.StandIn

/*
 * OnboardingView.swift, to be copied screen for screen. Until it is, this shows a stand-in so the shell can be used and tested.
 * Whoever ports it replaces this file; the shell only calls OnboardingView().
 */
@Composable
fun OnboardingView(done: (through: Boolean) -> Unit) {
    StandIn("Setup", "OnboardingView.swift") { done(true) }
}
