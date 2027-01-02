package com.adityavaidya.chili.app.place

import kotlinx.coroutines.launch
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.home.EmberTitle
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.MenuReading
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.QuietButton
import com.adityavaidya.chili.core.FirstName
import com.adityavaidya.chili.core.FriendVisit
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Usual
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.core.loc
import com.adityavaidya.chili.kit.Choice
import com.adityavaidya.chili.kit.DialogButton
import com.adityavaidya.chili.kit.ButtonKind
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Avatar
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.FullName
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.RoundAction
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.art.hasStreet
import com.adityavaidya.chili.kit.art.ownPhotoFile
import com.adityavaidya.chili.kit.bottomGround
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.Destinations
import com.adityavaidya.chili.kit.nav.HideTabBar
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.scaled
import com.adityavaidya.chili.kit.sf
import com.adityavaidya.chili.core.metres
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** What the spot page opens that other parts build: the log form, a visit, save to a list, send to a friend, share. */
object PlaceDoors {
    var log: (Place) -> Unit = { com.adityavaidya.chili.app.log.LogDoors.open(com.adityavaidya.chili.app.log.QuickLogStart(it)) }
    var visit: (Visit) -> Unit = { com.adityavaidya.chili.app.log.VisitDoors.open(it) }
    var edit: (Visit) -> Unit = { com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(it.place, editing = it)) }
    var lists: (Place) -> Unit = { com.adityavaidya.chili.app.spots.SpotsParts.saving = it }
    var send: (Place) -> Unit = {}
    var share: (Place, Visit?) -> Unit = { _, _ -> }
}

/** Puts thread A's pages where the rest of the app can open them. */
object SpotsSetup {
    private var done = false
    fun start() {
        if (done) return
        done = true
        Destinations.show<Route.Place> { PlacePage(it.place) }
        Destinations.show<com.adityavaidya.chili.app.log.VisitRoute> { com.adityavaidya.chili.app.log.VisitPage(it.id) }
        com.adityavaidya.chili.app.map.MapPages.register()
        // Half-filled forms two weeks old go.
        com.adityavaidya.chili.app.log.FormDrafts.tidy()
        // Day one's three, for Surprise when nothing's in reach.
        com.adityavaidya.chili.core.TotalSurprise.firstPicks = { com.adityavaidya.chili.app.home.FirstPicks.open().map { it.place to it.why } }
        com.adityavaidya.chili.core.TotalSurprise.loadFirstPicks = { com.adityavaidya.chili.app.home.FirstPicks.load() }
        com.adityavaidya.chili.core.TotalSurprise.firstPicksEmpty = { com.adityavaidya.chili.app.home.FirstPicks.picks.isEmpty() }
        com.adityavaidya.chili.app.spots.SpotsPages.register()
        // Visit photos backed up to the account, and brought back on a new phone.
        com.adityavaidya.chili.core.PhotoSync.start()
        com.adityavaidya.chili.app.onboarding.SetupPages.register()
        // Notes: How was it?, walk-past, before a table, the month's best.
        com.adityavaidya.chili.app.nudges.NudgeSetup.start()
        // "Pick from the menu" above the dishes on the log form.
        com.adityavaidya.chili.app.log.LogFormParts.pickFromMenu = { place, dishes, onDishes, onSum -> PickFromMenu(place, dishes, onDishes, onSum) }
        com.adityavaidya.chili.kit.art.VibeWords.own = { com.adityavaidya.chili.app.log.OwnWords.occasions }
        // Home's Surprise and Find a spot's Surprise me.
        com.adityavaidya.chili.app.home.HomeDoors.surprise = { com.adityavaidya.chili.app.surprise.SurpriseDoors.open { com.adityavaidya.chili.app.home.HomeDoors.search(null) } }
        com.adityavaidya.chili.app.home.HomeDoors.recommend = { com.adityavaidya.chili.app.explore.ExploreDoors.open() }
        com.adityavaidya.chili.app.search.SearchDoors.surprise = { com.adityavaidya.chili.app.surprise.SurpriseDoors.open(null) }
        // Showdown: Home's round button, Friends' card and its "Got a code?".
        com.adityavaidya.chili.app.home.HomeDoors.showdown = { com.adityavaidya.chili.app.showdown.ShowdownDoors.open() }
        com.adityavaidya.chili.kit.nav.Slots.showdownEntry = { onCode -> com.adityavaidya.chili.app.showdown.ShowdownEntryCard(onCode) }
        com.adityavaidya.chili.kit.nav.Slots.showdownJoin = { com.adityavaidya.chili.app.showdown.ShowdownDoors.open(it) }
        // Test builds' pictures: `--es open logform|lognew|visitpage|moment`.
        if (com.adityavaidya.chili.BuildConfig.DEMO_ALLOWED) com.adityavaidya.chili.app.friends.DemoOpen.more.apply {
            val v = { com.adityavaidya.chili.core.Store.visits.firstOrNull { it.photoFiles.isEmpty() } ?: com.adityavaidya.chili.core.Store.visits.firstOrNull() }
            put("logform") { v()?.let { com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(it.place, editing = it)) } }
            put("lognew") { v()?.let { com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(it.place)) } }
            put("visitpage") { v()?.let { com.adityavaidya.chili.app.log.VisitDoors.open(it) } }
            put("place") { com.adityavaidya.chili.core.Store.visits.firstOrNull { it.place.experience == com.adityavaidya.chili.core.Experience.Restaurant }?.let { com.adityavaidya.chili.kit.nav.AppRouter.open(com.adityavaidya.chili.kit.nav.Route.Place(it.place), "home") } }
            put("explore") { com.adityavaidya.chili.app.explore.ExploreDoors.open() }
            put("search") { com.adityavaidya.chili.kit.nav.AppRouter.openSearch = true }
            put("surprise") { com.adityavaidya.chili.app.surprise.SurpriseDoors.open(null) }
            // `--es open showdown-lobby|showdown-swipe|showdown-finals|showdown-done` (plus `showdown-away`: Mei is in Dubai).
            for (stage in listOf("lobby", "swipe", "finals", "done", "away")) put("showdown-$stage") {
                val g = com.adityavaidya.chili.app.showdown.Showdown
                g.demoStage = if (stage == "away") "lobby" else stage; g.demoAway = stage == "away"
                g.open(); kotlinx.coroutines.MainScope().launch { g.create() }
            }
            put("sharedlist") { com.adityavaidya.chili.kit.nav.AppRouter.openSharedList = "demo" }
            put("showdown") { com.adityavaidya.chili.app.showdown.Showdown.open() }
            // Profile's Get set up, Sign-in methods and Notifications pages.
            put("setup") { com.adityavaidya.chili.kit.nav.AppRouter.open(com.adityavaidya.chili.app.profile.Sub("setup") { com.adityavaidya.chili.app.onboarding.SetupPage() }, "home") }
            put("signins") { com.adityavaidya.chili.kit.nav.AppRouter.open(com.adityavaidya.chili.app.profile.Sub("signins") { com.adityavaidya.chili.app.onboarding.SignInMethodsPage() }, "home") }
            put("notifications") { com.adityavaidya.chili.kit.nav.AppRouter.open(com.adityavaidya.chili.app.profile.Sub("notifications") { com.adityavaidya.chili.app.profile.SettingsPage(com.adityavaidya.chili.kit.L("Notifications")) { view { com.adityavaidya.chili.app.nudges.NotificationsPageBody() } } }, "home") }
            put("moment") { v()?.let { com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(it.place, editing = it, moment = true)) } }
        }
        com.adityavaidya.chili.app.map.MapHere.coordinate = { ask -> com.adityavaidya.chili.core.Here.coordinate(ask) }
        // Where you are for Log it: the places Chili already knows around you. Apple's own list of what's around needs
        // Apple's map on the screen (its terms), so the rest are found through Search, which shows it.
        com.adityavaidya.chili.app.log.PlacesHere.look = look@{
            val fix = com.adityavaidya.chili.core.Here.fix() ?: return@look null
            fun m(p: com.adityavaidya.chili.core.Place) = com.adityavaidya.chili.core.metres(p.lat, p.lng, fix.latitude, fix.longitude)
            val near = (com.adityavaidya.chili.core.Store.places + com.adityavaidya.chili.core.Store.wantToGo).distinctBy { it.id }.filter { m(it) <= 150 }
            var guess = com.adityavaidya.chili.app.log.WhereYouAre.guess(near.map { com.adityavaidya.chili.app.log.WhereYouAre.Near(it.id, m(it), known = true) }, fix.accuracy.toDouble())
            // Only the ones we know of: the only one we know isn't the only one there is.
            (guess as? com.adityavaidya.chili.app.log.WhereYouAre.Guess.Sure)?.let { guess = com.adityavaidya.chili.app.log.WhereYouAre.Guess.Which(listOf(it.id) + it.others) }
            com.adityavaidya.chili.app.log.PlacesHere.Found(guess, near.associateBy { it.id }, hasFix = true)
        }
    }
}

private fun longDay(i: Instant): String {
    val d = i.atZone(ZoneId.systemDefault()).toLocalDate()
    val loc = Locale.forLanguageTag(L10n.language)
    return if (d.year == java.time.LocalDate.now().year) d.format(DateTimeFormatter.ofPattern("EEEE d MMMM", loc)) else d.format(DateTimeFormatter.ofPattern("d MMMM yyyy", loc))
}

/** One place: everything about it, and your history with it (PlacePage.swift). */
@Composable
fun PlacePage(place: Place, take: FriendVisit? = null) {
    HideTabBar()
    val context = LocalContext.current
    val pages = LocalPages.current
    val dark = LocalDark.current
    val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val heroHeight = if (LocalConfiguration.current.screenHeightDp < 700) 348 else 412
    val history = Store.visits(at = place)
    val control = remember { AppleMapControl() }
    var menuOpen by remember { mutableStateOf(false) }
    var friendDishes by remember(place.id) { mutableStateOf(emptyList<com.adityavaidya.chili.app.surprise.FriendDishes.Dish>()) }
    LaunchedEffect(place.id) {
        MenuStore.look(place)
        friendDishes = com.adityavaidya.chili.app.surprise.FriendDishes.at(place, Store.friendVisits)
    }
    var item by remember { mutableStateOf<ApplePlace?>(null) }
    val table = com.adityavaidya.chili.app.tables.rememberPlaceTable(place, item)
    var lookupFailed by remember { mutableStateOf(false) }
    var chooseMaps by remember { mutableStateOf(false) }
    var booking by remember { mutableStateOf(false) }
    TableChooser(if (booking) place else null) { booking = false }
    var deleting by remember { mutableStateOf<Visit?>(null) }
    var more by remember { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val pastPx = with(LocalDensity.current) { (heroHeight - 140).dp.toPx() }
    val pastHero by remember { derivedStateOf { scroll.value > pastPx } }
    val pictured = ownPhotoFile(place) != null
    // Until there is a Maps key the hero never shows a street map, only the dark kind of light.
    val onStreet = !pictured && place.hasStreet && com.adityavaidya.chili.kit.map.MapKitToken.on != false

    suspend fun lookUp() {
        lookupFailed = false
        item = place.id.takeIf { !it.contains("-") || it.startsWith("I") }?.let { control.lookup(it) }
            ?: control.search(place.name, MapRegion(place.lat, place.lng, 0.0135, 0.0135), span = 0.0135)
                ?.filter { metres(it.lat, it.lng, place.lat, place.lng) < 300 }
                ?.minByOrNull { metres(it.lat, it.lng, place.lat, place.lng) }
        if (item == null) lookupFailed = true
    }
    LaunchedEffect(place.id) { if (MapKitToken.on != false) lookUp() }

    fun openApple() { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://maps.apple.com/?q=${Uri.encode(place.name)}&ll=${place.lat},${place.lng}"))) }
    fun openGoogle() {
        val q = Uri.encode("${place.name} ${item?.city ?: place.area}")
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/maps/search/?api=1&query=$q")))
    }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(bottom = 24.dp + 90.dp)) {
            // The photo edge to edge, the name where it fades.
            Box(Modifier.fillMaxWidth().height(heroHeight.dp)) {
                PlaceThumb(place, Modifier.fillMaxSize(), side = 800.dp, cornerRadius = 0f, hero = true, words = 0.5f)
                Column(Modifier.align(Alignment.BottomStart).padding(horizontal = Theme.margin.dp).padding(bottom = 20.dp).semantics(mergeDescendants = true) { heading() },
                    verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    com.adityavaidya.chili.kit.BigName(place.name, TypoStep.Large, color = if (onStreet) Ember.ink else Ember.paper)
                    Text(facts(place), style = scaled(15f, cap = 1.5f), color = if (onStreet) Ember.ink2 else Color.White.copy(alpha = 0.8f))
                }
                // A photo belongs to a visit: your last one here, or the one you're about to log.
                if (onStreet) Row(Modifier.align(Alignment.TopEnd).padding(top = heroHeight.dp * 0.5f - 48.dp, end = Theme.margin.dp).heightIn(min = 36.dp)
                    .background(Theme.card, CircleShape).border(1.dp, Ember.ink.copy(alpha = 0.12f), CircleShape).clip(CircleShape)
                    .pressable { history.firstOrNull()?.let(PlaceDoors.edit) ?: PlaceDoors.log(place) }.padding(horizontal = 16.dp),
                    Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                    Icon(sf("camera.fill"), null, Modifier.size(15.dp), tint = Ember.ink)
                    Text(L("Add photo"), style = scaled(15f, FontWeight.SemiBold, 1.35f), color = Ember.ink, maxLines = 1)
                }
            }
            Column(Modifier.padding(horizontal = Theme.margin.dp)) {
                // Directions, Menu, Book, Call.
                Row(Modifier.fillMaxWidth().padding(top = 24.dp), verticalAlignment = Alignment.Top) {
                    RoundAction("arrow.triangle.turn.up.right.diamond", L("Directions"), Modifier.weight(1f)) { chooseMaps = true }
                    RoundAction("menucard", L("Menu"), Modifier.weight(1f)) {
                        // Yours to read when there's one; else the web, with its name going out only on this tap.
                        if (MenuStore.menu(place) != null) menuOpen = true else menuSearch(context, place)
                    }
                    if (place.experience != Experience.Coffee) RoundAction("calendar", L("Book"), Modifier.weight(1f)) {
                        if (com.adityavaidya.chili.app.tables.Tables.isOn) table.open() else booking = true
                    }
                    val phone = item?.phone?.filter { it in "+0123456789" }.orEmpty()
                    Box(Modifier.weight(1f)) {
                        RoundAction("phone", L("Call"), Modifier.fillMaxWidth().then(if (phone.isEmpty()) Modifier.semantics { } else Modifier)) {
                            if (phone.isNotEmpty()) context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$phone")))
                        }
                    }
                }
                com.adityavaidya.chili.app.tables.YourTableRow(place, table, Modifier.padding(top = 20.dp))
                // Your plan for it, or a way to make one. A place that has closed leaves it out.
                if (!com.adityavaidya.chili.core.ClosedPlaces.isClosed(place)) Box(Modifier.padding(top = 12.dp)) { com.adityavaidya.chili.app.chats.PlanRow(place) }
                if (take != null) FriendLead(take, Modifier.padding(top = 32.dp))
                Standing(history, Modifier.padding(top = 32.dp))
                val friends = latestFriends(place)
                val lead = friends.withIndex().maxWithOrNull(compareBy<IndexedValue<FriendVisit>>({ it.value.rating.raw }, { if (it.value.note.isEmpty()) 0 else 1 }, { -it.index }))?.value
                if (history.isEmpty()) {
                    if (take == null && lead != null) FriendLead(lead, Modifier.padding(top = 32.dp))
                    OtherFriends(friends, take?.friend?.id ?: lead?.friend?.id, titled = (take?.friend?.id ?: lead?.friend?.id) == null, modifier = Modifier.padding(top = 12.dp))
                    MenuSection(place, history, friendDishes, Modifier.padding(top = 32.dp)) { menuOpen = true }
                } else {
                    HadSection(place, history, Modifier.padding(top = 32.dp))
                    MenuSection(place, history, friendDishes, Modifier.padding(top = 32.dp)) { menuOpen = true }
                    YourVisits(history, Modifier.padding(top = 32.dp), onDelete = { deleting = it })
                    OtherFriends(friends, take?.friend?.id, titled = true, modifier = Modifier.padding(top = 32.dp))
                }
                // Details: the little map (not when the picture is already its street), the address, their site.
                Column(Modifier.padding(top = 32.dp), verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
                    EmberTitle(L("Details"))
                    Box(Modifier.fillMaxWidth().height(if (onStreet || MapKitToken.on == false) 1.dp else 150.dp).clip(RoundedCornerShape(Corner.card.dp))) {
                        AppleMap(listOf(MapPin(place.id, place.lat, place.lng, PinFace.Been(place.experience), cluster = false)), dark, Modifier.fillMaxSize(),
                            control = control, start = MapRegion(place.lat, place.lng, 0.006, 0.006), still = true)
                        Box(Modifier.fillMaxSize().pressable { chooseMaps = true }.semantics { contentDescription = L("Directions") })
                    }
                    Column {
                        val address = item?.let { listOf(it.street, listOf(it.city, it.postcode).filter { s -> s.isNotEmpty() }.joinToString(" ")).filter { s -> s.isNotEmpty() }.joinToString(", ").ifEmpty { it.address } }
                            ?: if (lookupFailed) L("Couldn't find the address. Tap to try again") else L("Finding the address…")
                        InfoRow(L("Address"), address, chevron = true) { chooseMaps = true }
                        item?.url?.takeIf { it.isNotEmpty() }?.let { site ->
                            val host = Uri.parse(site).host?.lowercase().orEmpty()
                            val label = when { host.contains("facebook") -> "Facebook"; host.contains("instagram") -> "Instagram"; else -> L("Website") }
                            Hairline()
                            InfoRow(label, host.removePrefix("www."), chevron = true) { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(site))) }
                        }
                        // Your other spots in the same area, a page of their own.
                        val areaName = com.adityavaidya.chili.core.Areas.name(place)
                        val areaSpots = areaName?.let { a ->
                            val there = Store.visits.filter { com.adityavaidya.chili.core.Areas.name(it.place) == a && it.place.cityKey == place.cityKey }.map { com.adityavaidya.chili.core.Outlet.key(it.place) }.toSet()
                            if ((there - com.adityavaidya.chili.core.Outlet.key(place)).isEmpty()) null else there.size
                        }
                        if (areaName != null && areaSpots != null) {
                            Hairline()
                            InfoRow(areaName, L("%lld of your spots", areaSpots), chevron = true) {
                                pages.push(com.adityavaidya.chili.app.spots.SpotsIn(com.adityavaidya.chili.app.spots.SpotsScope(area = areaName, areaCity = place.cityKey)))
                            }
                        }
                    }
                }
            }
        }
        // The bar: back, share and save, light over the picture; the name once the picture has scrolled away.
        Row(Modifier.fillMaxWidth().background(if (pastHero) Theme.ground else Color.Transparent).padding(top = top).height(52.dp).padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            BarButton("chevron.left", L("Back"), pastHero || onStreet) { pages.pop() }
            Text(place.name, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink.copy(alpha = if (pastHero) 1f else 0f),
                textAlign = TextAlign.Center, maxLines = 2, modifier = Modifier.weight(1f))
            BarButton("square.and.arrow.up", L("Share"), pastHero || onStreet) { PlaceDoors.share(place, history.firstOrNull()) }
            BarButton(if (Store.isSaved(place)) "bookmark.fill" else "bookmark", if (Store.isSaved(place)) L("Saved. Change lists") else L("Save to a list"), pastHero || onStreet) { PlaceDoors.lists(place) }
            Box {
                BarButton("ellipsis", L("More"), pastHero || onStreet) { more = true }
                DropdownMenu(more, { more = false }) {
                    // Shut for good: say so (it's dimmed and left out of picks), or take it back.
                    if (com.adityavaidya.chili.core.ClosedPlaces.saidClosed(place)) DropdownMenuItem({ Text(L("It's still open")) }, { more = false; Store.scope.launch { com.adityavaidya.chili.core.ClosedPlaces.unflag(place) } },
                        leadingIcon = { Icon(sf("arrow.uturn.backward"), null) })
                    else if (!com.adityavaidya.chili.core.ClosedPlaces.isClosed(place)) DropdownMenuItem({ Text(L("Closed for good?")) }, { more = false; Store.scope.launch { com.adityavaidya.chili.core.ClosedPlaces.flag(place) } },
                        leadingIcon = { Icon(sf("xmark.circle"), null) })
                }
            }
        }
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp)) {
            EmberButton(if (history.isEmpty()) L("I've been! Log it") else L("Log round %lld", history.size + 1), icon = if (history.isEmpty()) "plus" else null) { PlaceDoors.log(place) }
        }
    }
    Choice(chooseMaps, { chooseMaps = false }, L("Open in"), buttons = listOf(
        DialogButton(L("Apple Maps")) { chooseMaps = false; openApple(); com.adityavaidya.chili.app.nudges.Trips.start(place) },
        DialogButton(L("Google Maps")) { chooseMaps = false; openGoogle(); com.adityavaidya.chili.app.nudges.Trips.start(place) },
        DialogButton(L("Cancel"), ButtonKind.Cancel) { chooseMaps = false },
    ))
    MenuSheet(menuOpen, place, HadDish.of(history), friendDishes) { menuOpen = false }
    Choice(deleting != null, { deleting = null }, L("Delete this visit and its photos?"), buttons = listOf(
        DialogButton(L("Delete"), ButtonKind.Destructive) { deleting?.let { Store.deleteVisit(it) }; deleting = null },
        DialogButton(L("Cancel"), ButtonKind.Cancel) { deleting = null },
    ))
}

/** "Café in City Walk · 400 m away": the plain facts, together under the name. */
private fun facts(p: Place): String {
    val c = com.adityavaidya.chili.core.Here.last ?: return kindLine(p)
    val m = metres(p.lat, p.lng, c.first, c.second)
    val far = if (m < 1000) L("%@ away", "${(m / 10).toInt() * 10} m") else L("%@ away", String.format(Locale.getDefault(), "%.1f km", m / 1000))
    return kindLine(p) + " · " + far
}

/** "Restaurant, Italian, Dempsey": the line under the name. */
private fun kindLine(p: Place): String = listOfNotNull(loc(p.experience.single), p.realCuisine?.takeIf { it != p.experience.single }, p.area.ifEmpty { null }, p.city.ifEmpty { null })
    .distinct().joinToString(", ")

@Composable
private fun BarButton(icon: String, label: String, plain: Boolean, tap: () -> Unit) {
    Box(Modifier.size(44.dp).then(if (plain) Modifier else Modifier.glass(CircleShape)).pressable { tap() }.semantics { contentDescription = label },
        contentAlignment = Alignment.Center) {
        Icon(sf(icon), null, tint = if (plain) Ember.ink else Ember.paper, modifier = Modifier.size(18.dp))
    }
}

/** "Obsessed. Been twice.": where you stand with it, then the last time in a sentence. */
@Composable
private fun Standing(history: List<Visit>, modifier: Modifier = Modifier) {
    val v = history.firstOrNull() ?: return
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        // The one big line under the name; every other heading on the page is smaller.
        Row(Modifier.semantics(mergeDescendants = true) { heading() }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            RatingMark(v.rating, 28.dp)
            Text(v.rating.word, style = TypoStep.Title.style, color = Ember.ink)
        }
        val day = longDay(v.visitDate)
        val with = v.with
        val went = if (with.isEmpty()) L("Last went %@.", day) else L("Last went %@, with %@.", day, Facts.andList(with))
        val sp = Usual(history).spend
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (history.size == 1) L("Been once") else L("Been %lld times", history.size), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            Text(if (sp == null) went else went + " " + (if (history.size > 1) L("You spend about %@.", sp) else L("You spent %@.", sp)), style = Typo.body, color = Ember.ink2)
        }
        com.adityavaidya.chili.app.log.WhoCame(v)
    }
}

private fun latestFriends(place: Place): List<FriendVisit> {
    val seen = HashSet<String>()
    return Store.friendVisits.filter { it.place.id == place.id }.sortedByDescending { it.visitDate }.filter { seen.add(it.friend.id) }
}

/** Their verdict as the headline, then what they said. */
@Composable
private fun FriendLead(v: FriendVisit, modifier: Modifier = Modifier) {
    val pages = LocalPages.current
    val name = FirstName.of(v.friend.name)
    val line = when (v.rating) {
        Rating.Obsessed -> L("%@ is obsessed.", name); Rating.GoBack -> L("%@ would go back.", name); Rating.Solid -> L("%@ says it's solid.", name)
        Rating.Meh -> L("%@ found it meh.", name); Rating.Never -> L("%@ wouldn't go back.", name)
    }
    Column(modifier.fillMaxWidth().rowPress { pages.push(Route.TheirVisit(v)) }.padding(vertical = 8.dp).semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Avatar(v.friend, 44.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(line, style = TypoStep.Section.style, color = Ember.ink)
                Text(L("Went %@", longDay(v.visitDate)), style = Typo.secondary, color = Ember.ink2)
            }
            RatingMark(v.rating, 28.dp)
            EmberChevron()
        }
        if (v.note.isNotEmpty()) Text("\u201C${v.note}\u201D", style = Typo.body, color = Ember.ink)
    }
}

@Composable
private fun OtherFriends(friends: List<FriendVisit>, led: String?, titled: Boolean, modifier: Modifier = Modifier) {
    val pages = LocalPages.current
    val rest = friends.filter { it.friend.id != led }
    if (rest.isEmpty()) return
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (titled) EmberTitle(L("Friends who've been"))
        rest.forEachIndexed { i, f ->
            Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).rowPress { pages.push(Route.TheirVisit(f)) }.padding(vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Avatar(f.friend, 28.dp)
                Text(FirstName.of(f.friend.name), style = Typo.body, color = Ember.ink, modifier = Modifier.weight(1f))
                Text(f.rating.word, style = Typo.secondary, color = Ember.ink2)
                RatingMark(f.rating, 20.dp)
                EmberChevron()
            }
            if (i < rest.size - 1) Hairline()
        }
    }
}

@Composable
private fun YourVisits(history: List<Visit>, modifier: Modifier = Modifier, onDelete: (Visit) -> Unit) {
    val pages = LocalPages.current
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
        EmberTitle(L("Your visits"))
        Column {
            history.forEachIndexed { i, v ->
                Row(Modifier.fillMaxWidth().rowPress { pages.push(com.adityavaidya.chili.app.log.VisitRoute(v.id)) }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    RatingMark(v.rating, 22.dp)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(longDay(v.visitDate), style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
                        val bits = listOfNotNull(v.rating.word, v.note.ifEmpty { null })
                        Text(bits.joinToString(". "), style = Typo.secondary, color = Ember.ink2, maxLines = 2)
                    }
                    Icon(sf("chevron.right"), null, tint = Ember.ink3, modifier = Modifier.size(13.dp))
                }
                if (i < history.size - 1) Hairline()
            }
        }
    }
}

@Composable
private fun InfoRow(label: String, value: String, chevron: Boolean = false, tap: () -> Unit) {
    Row(Modifier.fillMaxWidth().rowPress { tap() }.padding(vertical = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(label, style = scaled(13f, cap = 1.8f), color = Ember.ink2)
            Text(value, style = Typo.body, color = Ember.ink)
        }
        if (chevron) Icon(sf("chevron.right"), null, tint = Ember.ink3, modifier = Modifier.size(13.dp))
    }
}

/** Its name, where it is and "menu", for the web. The name goes out only when you tap. */
private fun menuSearch(context: android.content.Context, place: Place) {
    val q = Uri.encode(listOf(place.name, place.area, place.city, L("Menu")).filter { it.isNotEmpty() }.joinToString(" "))
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/search?q=$q"))) }
}

/** What you've had, your favourite first, with today's price beside it when the menu says. */
@Composable
private fun HadSection(place: Place, history: List<Visit>, modifier: Modifier = Modifier) {
    val had = HadDish.of(history)
    if (had.isEmpty()) return
    var all by remember(place.id) { mutableStateOf(false) }
    val m = MenuStore.menu(place); val index = m?.let { MenuIndexes.of(it) }; val code = m?.code(place.country) ?: ""
    val shown = if (all) had else had.take(5)
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        EmberTitle(L("What you've had here"))
        val pages = LocalPages.current
        val dishes = remember(Store.visits) { com.adityavaidya.chili.app.passport.BestDish.make(Store.visits) }
        Column {
            shown.forEachIndexed { i, d ->
                if (i > 0) Hairline()
                // Every place you've had it.
                val page = dishes.firstOrNull { it.id == com.adityavaidya.chili.app.passport.BestDish.key(d.name) }
                MenuDishRow(d.name, d.line, index?.find(d.name)?.let { x -> m?.let { x.priced(it, place.country) } } ?: "", opens = page != null,
                    modifier = Modifier.rowPress(enabled = page != null) { page?.let { pages.push(com.adityavaidya.chili.app.passport.DishPage(it)) } })
            }
        }
        if (had.size > shown.size) TextLink(L("See all %lld", had.size)) { all = true }
    }
}

/** Friends' dishes you haven't had yet, else the top of the menu; how old it is; and all of it a tap away. */
@Composable
private fun MenuSection(place: Place, history: List<Visit>, friendDishes: List<com.adityavaidya.chili.app.surprise.FriendDishes.Dish>, modifier: Modifier = Modifier, open: () -> Unit) {
    val context = LocalContext.current
    val m = MenuStore.menu(place); val code = m?.code(place.country) ?: ""; val had = HadDish.of(history)
    val tips = friendDishes.filter { f -> had.none { MenuReading.same(it.name, f.name) } }.take(4)
    val index = m?.let { MenuIndexes.of(it) }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (tips.isNotEmpty()) {
            EmberTitle(if (history.isEmpty()) L("What friends had") else L("Try next time"))
            Column(Modifier.padding(bottom = 32.dp)) {
                tips.forEachIndexed { i, f ->
                    if (i > 0) Hairline()
                    val d = index?.find(f.name)
                    // Opens the visit they had it on.
                    val pages = LocalPages.current
                    MenuDishRow(d?.name ?: f.name, f.menuLine, d?.priced(m!!, place.country) ?: "", opens = f.visit != null,
                        modifier = Modifier.rowPress(enabled = f.visit != null) { f.visit?.let { pages.push(Route.TheirVisit(it)) } })
                }
            }
        }
        EmberTitle(L("Menu"))
        if (m != null) {
            Text(m.trust, style = Typo.subheadline, color = Ember.ink2)
            m.currency?.let { Text(L("Prices in %@.", it), style = Typo.subheadline, color = Ember.ink2) }
            // With friends' dishes above, the whole menu is one tap; without them, a taste of it.
            if (tips.isEmpty()) Column {
                m.dishes.take(4).forEachIndexed { i, d -> if (i > 0) Hairline(); MenuDishRow(d.name, price = d.shown(code)) }
            }
            QuietButton(L("See all %lld dishes", m.dishes.size), Modifier.padding(top = 8.dp)) { open() }
        } else {
            Text(L("We couldn't find one online."), style = Typo.subheadline, color = Ember.ink2)
            QuietButton(L("Search the web for their menu"), Modifier.padding(top = 8.dp)) { menuSearch(context, place) }
            Box(Modifier.padding(top = 8.dp)) { MenuPhotoButton(place) }
        }
    }
}
