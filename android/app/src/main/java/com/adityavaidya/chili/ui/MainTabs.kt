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
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.LocalFireDepartment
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
private val tabs = listOf(Tab("Home", Icons.Filled.Map), Tab("Friends", Icons.Filled.Group), Tab("Passport", Icons.Filled.LocalFireDepartment))

var lastTab = 0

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
        // A floating glass tab bar.
        Row(
            Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 12.dp)
                .shadow(18.dp, RoundedCornerShape(30.dp), ambientColor = E.shadow, spotColor = E.shadow)
                .clip(RoundedCornerShape(30.dp)).background(E.solidGlass).border(1.dp, E.glassLine, RoundedCornerShape(30.dp))
                .padding(6.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            tabs.forEachIndexed { i, t ->
                val on = i == tab
                Row(
                    Modifier.height(48.dp).clip(RoundedCornerShape(24.dp))
                        .background(if (on) E.selectedFill else Color.Transparent)
                        .press({ tab = i })
                        .padding(horizontal = if (on) 18.dp else 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(t.icon, t.title, tint = if (on) E.selectedText else E.ink2, modifier = Modifier.size(22.dp))
                    if (on) {
                        Box(Modifier.width(8.dp))
                        Text(t.title, style = MaterialTheme.typography.labelLarge, color = E.selectedText)
                    }
                }
            }
        }
    }
}

/** Space under scrolling content so the last row clears the floating tab bar. */
val TabBarClearance = 110.dp
