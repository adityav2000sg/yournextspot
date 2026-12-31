package com.adityavaidya.chili.kit.nav

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.FriendProfile
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.PullToRefresh
import com.adityavaidya.chili.kit.Theme

/** A pushed page that scrolls: its bar, then rows on the page's own ground, with room for the phone's bar at the foot. */
@Composable
fun ListPage(
    title: String, modifier: Modifier = Modifier, state: LazyListState = rememberLazyListState(), refresh: (suspend () -> Unit)? = null, hidesTabBar: Boolean = true,
    top: Dp = 8.dp, bottom: Dp = 48.dp, side: Dp = Theme.margin.dp, spacing: Dp = 0.dp, under: (@Composable () -> Unit)? = null, foot: (@Composable () -> Unit)? = null,
    bar: @Composable () -> Unit = { PageBar(title) }, content: LazyListScope.() -> Unit,
) {
    if (hidesTabBar) HideTabBar()
    val nav = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    Column(modifier.fillMaxSize().background(Theme.ground).imePadding()) {
        bar()
        under?.invoke()
        val list: @Composable BoxScope.() -> Unit = {
            LazyColumn(Modifier.fillMaxSize(), state, PaddingValues(side, top, side, bottom + if (foot == null) nav + (if (hidesTabBar) 0.dp else 84.dp) else 0.dp),
                verticalArrangement = Arrangement.spacedBy(spacing), horizontalAlignment = Alignment.Start, content = content)
        }
        Box(Modifier.weight(1f).fillMaxWidth()) { if (refresh != null) PullToRefresh({ refresh() }, Modifier.fillMaxSize(), content = list) else list() }
        foot?.invoke()
    }
}

/** A tap you feel, from wherever you are on the screen. */
@Composable
fun rememberFeel(): (Feel) -> Unit { val c = LocalContext.current; return { Haptics.play(c, it) } }

/**
 * Screens one feature shows that belong to another. Whoever builds one puts it here when Chili starts, as with Destinations.
 * Until then the place it would stand in stays empty.
 */
object Slots {
    /** Someone's eating type, edge to edge (TypeHero): their art in its own colour, fading into the page. */
    var typeHero: (@Composable (FriendProfile.TypeInfo, Friend) -> Unit)? = null
    /** Your own sheet: account, settings, sign-in (ProfileView). */
    var profile: (@Composable () -> Unit)? = null
    /** The spots critics love, for someone with no friends here yet (CriticsCard). */
    var critics: (@Composable () -> Unit)? = null
    /** Showdown's way in (ShowdownEntryCard), and joining one by its code. */
    var showdownEntry: (@Composable (onCode: () -> Unit) -> Unit)? = null
    var showdownJoin: ((String) -> Unit)? = null
    /** The story cards to share: the link, the words and a title (StoryShareSheet). */
    var storyShare: (@Composable (url: String, text: String, title: String) -> Unit)? = null
    /** The card finishes to pick from (FinishPicker), and trying the two share card colours. */
    var finishPicker: (@Composable () -> Unit)? = null
    var tryColours: (() -> Unit)? = null
    /** 25% off for three friends (FriendsOfferRow). */
    var friendsOffer: (@Composable () -> Unit)? = null
    /** Chili Pro's plan screen (ChiliProView), by where it was asked from. */
    var pro: (@Composable (from: String) -> Unit)? = null
    /** Everyone's verdicts, or the full log card, are A's: opened through AppRouter. This one picks a spot (search), for a chat or a plan. */
    var pickPlace: (@Composable (title: String, onPick: (Place) -> Unit) -> Unit)? = null
    /** Which kind of day it is at a spot, and so on, for a menu: booking a table (BookTable). */
    var bookTable: (@Composable (Place, day: String?, people: Int?) -> Unit)? = null
    /** Reads a photographed bill (Receipt's scanner is in app/money). Yours to add to a calendar: */
    var addToCalendar: ((android.content.Context, title: String, start: Long, minutes: Int, where: String, note: String?) -> Unit)? = null
}
