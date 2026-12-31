package com.adityavaidya.chili.app.friends

import androidx.compose.runtime.Composable
import com.adityavaidya.chili.app.shell.StandIn

/*
 * FriendsView.swift, to be copied screen for screen. Until it is, this shows a stand-in so the shell can be used and tested.
 * Whoever ports it replaces this file; the shell only calls FriendsView().
 */
@Composable
fun FriendsView() {
    StandIn("Friends", "FriendsView.swift")
}
