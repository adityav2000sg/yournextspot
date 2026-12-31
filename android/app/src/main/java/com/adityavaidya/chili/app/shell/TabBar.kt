package com.adityavaidya.chili.app.shell

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Public
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.fixedSp
import com.adityavaidya.chili.kit.iosShadow
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.HazeStyle
import dev.chrisbanes.haze.HazeTint
import dev.chrisbanes.haze.hazeEffect

/*
 * The iPhone's tab bar as 1.3.6 shows it on iOS 26: a floating glass capsule 21pt in from each side and above the bottom
 * edge, 62pt tall, with the chosen tab on a lighter pill and its icon and name in chili red (Ember.mark). Measured from
 * the 1.3.6 store screenshot (app-store/set-1.3.6/shots/1-home.png). The icons are drawn here: Apple's symbols may
 * only be used on Apple's platforms, so these are plain shapes of the same things, sized and weighted to sit the same.
 */

enum class ChiliTab(val key: String, val title: String) {
    Home("home", "Home"), Ask("ask", "Ask"), Trips("trips", "Trips"), Friends("friends", "Friends"), Passport("passport", "Passport");
    companion object { fun of(key: String?) = entries.firstOrNull { it.key == key } ?: Home }
}

@Composable
fun ChiliTabBar(selected: ChiliTab, badge: Int, haze: HazeState, onSelect: (ChiliTab) -> Unit, modifier: Modifier = Modifier) {
    val dark = LocalDark.current
    val shape = RoundedCornerShape(31.dp)
    val haptic = LocalHapticFeedback.current
    Box(
        modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 21.dp, end = 21.dp, bottom = 21.dp)
            .height(62.dp)
            .iosShadow(Color.Black.copy(alpha = if (dark) 0.35f else 0.12f), radius = 16.dp, y = 6.dp, shape = shape)
            .clip(shape)
            .then(if ("haze" in com.adityavaidya.chili.kit.Trial.off) Modifier.background(Color.Gray) else Modifier.hazeEffect(haze, HazeStyle(
                backgroundColor = if (dark) Color(0xFF1A1412) else Color(0xFFFFF5EA),
                tints = listOf(HazeTint(if (dark) Color(0xFF2A211E).copy(alpha = 0.62f) else Color.White.copy(alpha = 0.55f))),
                blurRadius = 18.dp, noiseFactor = 0f,
            )))
            .border(0.75.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = if (dark) 0.22f else 0.85f), Color.White.copy(alpha = if (dark) 0.06f else 0.30f))), shape),
    ) {
        BoxWithConstraints(Modifier.fillMaxHeight().padding(horizontal = 4.dp)) {
            val each = maxWidth / ChiliTab.entries.size
            val x by animateDpAsState(each * selected.ordinal, Weight.swiftSpring(0.45f, 0.82f), label = "pill")
            // The chosen tab's pill, which slides to the next one as on the iPhone.
            Box(Modifier.offset(x = x).width(each).fillMaxHeight().padding(vertical = 4.dp)
                .background(if (dark) Color.White.copy(alpha = 0.10f) else Ember.cream.copy(alpha = 0.9f), RoundedCornerShape(27.dp)))
            Row(Modifier.fillMaxHeight(), horizontalArrangement = Arrangement.Start, verticalAlignment = Alignment.CenterVertically) {
                for (t in ChiliTab.entries) {
                    val on = t == selected
                    val tint = if (on) Ember.mark else Ember.ink
                    Column(
                        Modifier.width(each).fillMaxHeight()
                            .selectable(on, interactionSource = remember { MutableInteractionSource() }, indication = null, role = Role.Tab) {
                                if (!on) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                onSelect(t)
                            },
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                    ) {
                        Box {
                            Image(TabIcons.of(t, on), contentDescription = null, colorFilter = ColorFilter.tint(tint), modifier = Modifier.size(26.dp))
                            if (t == ChiliTab.Friends && badge > 0) Badge(badge, Modifier.align(Alignment.TopEnd).offset(x = 10.dp, y = (-4).dp))
                        }
                        Spacer(Modifier.height(3.dp))
                        Text(L(t.title), color = tint, fontSize = fixedSp(10.5f), fontWeight = FontWeight.SemiBold, maxLines = 1)
                    }
                }
            }
        }
    }
}

/** The iPhone's red count on a tab: the system's own red, white figures. */
@Composable
private fun Badge(n: Int, modifier: Modifier) {
    Box(modifier.height(18.dp).background(Color(0xFFFF3B30), CircleShape).padding(horizontal = if (n > 9) 5.dp else 0.dp).width(if (n > 9) androidx.compose.ui.unit.Dp.Unspecified else 18.dp),
        contentAlignment = Alignment.Center) {
        Text(if (n > 99) "99+" else "$n", color = Color.White, fontSize = fixedSp(12f), fontWeight = FontWeight.SemiBold)
    }
}

/** The tab icons, in a 24-unit square, filled as the iPhone fills a tab bar's icons. */
object TabIcons {
    fun of(t: ChiliTab, on: Boolean): ImageVector = when (t) {
        ChiliTab.Home -> map
        ChiliTab.Ask -> sparkle
        ChiliTab.Trips -> suitcase
        ChiliTab.Friends -> people
        ChiliTab.Passport -> Icons.Filled.Public
    }

    private fun icon(name: String, block: androidx.compose.ui.graphics.vector.PathBuilder.() -> Unit) =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply { path(fill = SolidColor(Color.Black), pathBuilder = block) }.build()

    /** A folded map: three panels, the middle one set lower. */
    val map: ImageVector by lazy {
        icon("map") {
            moveTo(2.5f, 5.2f); lineTo(8.2f, 3.0f); lineTo(8.2f, 18.8f); lineTo(2.5f, 21.0f); close()
            moveTo(9.4f, 3.0f); lineTo(14.6f, 5.2f); lineTo(14.6f, 21.0f); lineTo(9.4f, 18.8f); close()
            moveTo(15.8f, 5.2f); lineTo(21.5f, 3.0f); lineTo(21.5f, 18.8f); lineTo(15.8f, 21.0f); close()
        }
    }
    /** A four-pointed star with curved sides. */
    val sparkle: ImageVector by lazy {
        icon("sparkle") {
            moveTo(12f, 2f)
            quadTo(13.1f, 10.9f, 22f, 12f)
            quadTo(13.1f, 13.1f, 12f, 22f)
            quadTo(10.9f, 13.1f, 2f, 12f)
            quadTo(10.9f, 10.9f, 12f, 2f)
            close()
        }
    }
    /** A case with a handle on top. */
    val suitcase: ImageVector by lazy {
        icon("suitcase") {
            // Handle.
            moveTo(8.5f, 6.8f); lineTo(8.5f, 4.6f); quadTo(8.5f, 3.2f, 9.9f, 3.2f); lineTo(14.1f, 3.2f); quadTo(15.5f, 3.2f, 15.5f, 4.6f); lineTo(15.5f, 6.8f)
            lineTo(14.0f, 6.8f); lineTo(14.0f, 4.8f); lineTo(10.0f, 4.8f); lineTo(10.0f, 6.8f); close()
            // Body.
            moveTo(4.6f, 7.4f); lineTo(19.4f, 7.4f); quadTo(21.6f, 7.4f, 21.6f, 9.6f); lineTo(21.6f, 18.6f); quadTo(21.6f, 20.8f, 19.4f, 20.8f)
            lineTo(4.6f, 20.8f); quadTo(2.4f, 20.8f, 2.4f, 18.6f); lineTo(2.4f, 9.6f); quadTo(2.4f, 7.4f, 4.6f, 7.4f); close()
        }
    }
    /** Two people, side by side. */
    val people: ImageVector by lazy {
        icon("people") {
            // Heads.
            addCircle(8.0f, 7.6f, 3.4f); addCircle(16.6f, 7.2f, 3.2f)
            // Shoulders.
            moveTo(1.2f, 19.6f); quadTo(1.2f, 13.0f, 8.0f, 13.0f); quadTo(14.8f, 13.0f, 14.8f, 19.6f); close()
            moveTo(15.6f, 19.6f); quadTo(15.8f, 15.4f, 13.4f, 13.4f); quadTo(14.8f, 12.6f, 16.6f, 12.6f); quadTo(22.8f, 12.6f, 22.8f, 19.6f); close()
        }
    }

    private fun androidx.compose.ui.graphics.vector.PathBuilder.addCircle(cx: Float, cy: Float, r: Float) {
        moveTo(cx - r, cy)
        arcTo(r, r, 0f, isMoreThanHalf = true, isPositiveArc = true, x1 = cx + r, y1 = cy)
        arcTo(r, r, 0f, isMoreThanHalf = true, isPositiveArc = true, x1 = cx - r, y1 = cy)
        close()
    }
}

