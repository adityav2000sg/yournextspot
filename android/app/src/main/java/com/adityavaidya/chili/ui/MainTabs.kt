package com.adityavaidya.chili.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.Public
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.material.icons.filled.Map
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.Nav

private data class Tab(val title: String, val icon: ImageVector)
private val tabs = listOf(Tab("Home", Icons.Filled.Map), Tab("Friends", Icons.Filled.People), Tab("Passport", Icons.Filled.Public))

var lastTab = 0

/** The iPhone's tab bar: one glass capsule, icon over label, the selected tab on a lighter pill in the link colour. */
@Composable
fun MainTabs(nav: Nav, invite: String?, inviteHandled: () -> Unit) {
    var tab by rememberSaveable { mutableIntStateOf(lastTab) }
    LaunchedEffect(invite) { if (invite != null) tab = 1 }
    LaunchedEffect(tab) { lastTab = tab }
    Box(Modifier.fillMaxSize()) {
        when (tab) {
            0 -> HomeScreen(nav)
            1 -> FriendsScreen(nav, invite, inviteHandled)
            else -> PassportScreen(nav)
        }
        Row(
            Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 8.dp)
                .glass(RoundedCornerShape(31.dp), dark = false).padding(4.dp),
        ) {
            tabs.forEachIndexed { i, t ->
                val on = i == tab
                Column(
                    Modifier.width(90.dp).height(54.dp).clip(RoundedCornerShape(27.dp))
                        .background(if (on) E.ink.copy(alpha = 0.10f) else Color.Transparent)
                        .press({ tab = i }, scale = 0.94f),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    Icon(t.icon, t.title, tint = if (on) E.link else E.ink, modifier = Modifier.size(25.dp))
                    Text(t.title, style = Typo.sys(12f, FontWeight.Medium), color = if (on) E.link else E.ink)
                }
            }
        }
    }
}

/** Space under scrolling content so the last row clears the floating tab bar. */
val TabBarClearance = 110.dp
