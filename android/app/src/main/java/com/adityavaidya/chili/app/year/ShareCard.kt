package com.adityavaidya.chili.app.year

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import android.graphics.Bitmap
import androidx.compose.animation.animateColorAsState
import androidx.compose.ui.zIndex
import androidx.compose.ui.res.painterResource
import com.adityavaidya.chili.R
import com.adityavaidya.chili.core.OrderItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/* Share cards: a story-sized poster of a spot, coloured by how much you loved it (ShareCard.swift). */

class ShareCardContent(val place: Place, val rating: Rating?, val order: String?, val rankLine: String?, val dateLine: String?, val photo: Bitmap?, val memberNo: String?) {
    companion object {
        /** Off the main thread for the photo. `compared`: you've just picked it over others. */
        suspend fun make(place: Place, visit: Visit?, compared: Boolean? = null): ShareCardContent {
            // The kind it's saved as (a tea house re-filed as a café), not whatever the map said.
            val kind = visit?.place?.experience ?: Store.place(place.id)?.experience ?: place.experience; val s = Store.standing(place, kind); val r = visit?.rating
            // A rank is only worth showing when you gave it one: you picked it over others with the same verdict. Never under a bad verdict, or one that isn't the verdict it's ranked by.
            val ranked = s != null && r != null && r.raw >= Rating.Solid.raw && r == Store.verdict(place) && s.list.size > 1 && (compared ?: s.list.any { !Outlet.same(it, place) && Store.verdict(it) == r })
            val line = if (!ranked || s == null) null else when (kind) { Experience.Restaurant -> L("#%@ of %lld restaurants", "${s.pos + 1}", s.list.size); Experience.Coffee -> L("#%@ of %lld cafés", "${s.pos + 1}", s.list.size); Experience.Bar -> L("#%@ of %lld bars", "${s.pos + 1}", s.list.size) }.let { l -> s.country?.let { L("rank.in", l, it) } ?: l }
            val photo = visit?.photoFiles?.firstOrNull()?.let { f -> withContext(Dispatchers.IO) { small(Photos.file(f)) } }
            return ShareCardContent(place, r, visit?.order, line, visit?.let { Days.say(it.visitDate.atZone(java.time.ZoneId.systemDefault()).toLocalDate(), "dMMMMy") }, photo, Session.memberNumberText)
        }
        private fun small(f: java.io.File): Bitmap? {
            if (!f.exists()) return null
            val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }; android.graphics.BitmapFactory.decodeFile(f.path, o); var n = 1; while (maxOf(o.outWidth, o.outHeight) / (n * 2) >= 1200) n *= 2
            return android.graphics.BitmapFactory.decodeFile(f.path, android.graphics.BitmapFactory.Options().apply { inSampleSize = n })
        }
        /** "Chorizo, eggs and avo" is one dish; three or fewer are all named. */
        internal fun ordered(order: String?): String? { val all = OrderItem.legacy(order).map { it.label }; return if (all.isEmpty()) null else if (all.size <= 3) Facts.andList(all) else L("%@ and %lld more", all.take(2).joinToString(", "), all.size - 2) }
    }
    internal fun rated(r: Rating) = ShareCardContent(place, r, order, rankLine, dateLine, photo, memberNo)
    val kicker: String get() = when (rating) { Rating.Obsessed -> L("I love"); Rating.GoBack -> L("Would go back to"); Rating.Solid -> L("A good spot"); Rating.Meh -> L("I thought it was okay"); Rating.Never -> L("Never again"); null -> L("Next on my list") }
}

/** Backgrounds to choose from: only colours that sit well under the photo's dark fade. The last two come with three friends. */
enum class CardPaint { rating, chilli, burgundy, ember, saffron;
    @Composable @ReadOnlyComposable
    fun fill(r: Rating?): Color = when (this) {
        // The hot ratings keep their own red; cooler verdicts clash with the fade, so they use chilli.
        CardPaint.rating -> if (r != null && r.raw >= Rating.GoBack.raw) r.color else Color(0xFFC21E2B)
        chilli -> Color(0xFFC21E2B); burgundy -> Color(0xFF8E0F1E); ember -> Color(0xFF3A1410); saffron -> Color(0xFF8A4A0C)
    }
    val title: String get() = when (this) { CardPaint.rating -> L("Verdict colour"); chilli -> L("Chilli red"); burgundy -> L("Burgundy"); ember -> L("Ember"); saffron -> L("Saffron") }
}

/** The poster itself: 360 x 640, made at 3x for Stories. Always by day. */
@Composable
fun ShareCardView(c: ShareCardContent, bg: Color, withPhoto: Boolean, showOrder: Boolean, link: String) = CompositionLocalProvider(LocalDark provides false, androidx.compose.material3.LocalContentColor provides Color.White) {
    val photo = c.photo.takeIf { withPhoto }; val ink = Color(0xFF1E1A16); val soft = Color.White.copy(alpha = 0.8f)
    Column(Modifier.size(360.dp, 640.dp).background(bg)) {
        // 1. The photo, edge to edge. It takes whatever the words leave, so the words never get squeezed.
        Box(Modifier.fillMaxWidth().weight(1f).heightIn(min = 220.dp).zIndex(1f)) {
            Box(Modifier.fillMaxSize().clipToBounds()) {
                if (photo != null) Image(photo.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) else KindLight(c.place.experience)
                // The logo and the date sit in the first 48 points: shade that holds that far, so they read on a white photo too.
                Box(Modifier.fillMaxWidth().height(144.dp).background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.62f), 0.36f to Color.Black.copy(alpha = 0.58f), 1f to Color.Transparent)))
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.7f to bg.copy(alpha = 0f), 1f to bg)))
                // No photo: the name fills the room one would have, as it does on the spot's page.
                if (photo == null) FitText(c.place.name, big(76f, -2.4f).copy(lineHeight = fixedSp(74f)), Modifier.align(Alignment.BottomStart).padding(horizontal = 22.dp).padding(bottom = if (c.rating == null) 16.dp else 44.dp), Color.White, 0.36f, 4)
            }
            Row(Modifier.fillMaxWidth().padding(20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Image(painterResource(R.drawable.ios_logo), null, Modifier.size(28.dp).clip(corner(8f))); Text("chili", Modifier.weight(1f), style = big(20f)); c.dateLine?.let { Text(it, style = plain(13f, FontWeight.SemiBold)) }
            }
            c.rating?.let { r -> Row(Modifier.align(Alignment.BottomStart).padding(start = 22.dp).offset(y = 18.dp).iosShadow(Color.Black.copy(alpha = 0.15f), 8.dp, 4.dp, shape = Capsule).background(Color.White, Capsule).padding(horizontal = 12.dp, vertical = 8.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { RatingMark(r, 18.dp); Text(r.word, style = plain(15f, FontWeight.Bold), color = ink) } }
        }
        // 2. The verdict. The pill above already says it, so the kicker only shows when there's no rating.
        Column(Modifier.fillMaxWidth().padding(horizontal = 22.dp).padding(top = if (c.rating == null) 22.dp else 32.dp, bottom = 24.dp)) {
            if (c.rating == null) Text(c.kicker, Modifier.padding(bottom = 2.dp), style = plain(15f, FontWeight.SemiBold), color = Color.White.copy(alpha = 0.85f))
            if (photo != null) FitText(c.place.name, big(when { c.place.name.length < 13 -> 40f; c.place.name.length < 20 -> 34f; else -> 30f }), minScale = 0.75f, maxLines = 2)
            Text(listOf(c.place.area, c.place.city).filter { it.isNotEmpty() }.joinToString(", "), Modifier.padding(top = 4.dp), style = plain(15f, FontWeight.Normal), color = soft, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            // 3. Two facts side by side, like a ticket stub.
            val facts = listOfNotNull(if (showOrder) ShareCardContent.ordered(c.order)?.let { L("Get the") to it.replaceFirstChar { x -> x.uppercase() } } else null, c.rankLine?.let { L("Ranked") to it })
            if (facts.isNotEmpty()) Row(Modifier.padding(top = 18.dp).fillMaxWidth()) { facts.forEachIndexed { i, (a, b) ->
                Column(Modifier.weight(1f).then(if (i > 0) Modifier.drawBehind { drawRect(Color.White.copy(alpha = 0.2f), size = Size(1.dp.toPx(), size.height)) }.padding(start = 14.dp) else Modifier.padding(end = 14.dp)), Arrangement.spacedBy(3.dp)) { Text(a, style = plain(12f), color = Color.White.copy(alpha = 0.7f)); Text(b, style = plain(15f, FontWeight.SemiBold), maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
            } }
            // 4. The way in for whoever sees it.
            Box(Modifier.padding(top = 20.dp).fillMaxWidth().height(1.dp).background(Color.White.copy(alpha = 0.18f)))
            Row(Modifier.padding(top = 16.dp).fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box(Modifier.background(Color.White, corner(9f)).padding(5.dp)) { QRCode(link, Modifier.size(42.dp)) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { Text(L("Keep score of every spot"), style = plain(14f, FontWeight.SemiBold)); Text(L("Chili on the App Store"), style = plain(12f, FontWeight.Normal), color = soft) }
                c.memberNo?.let { Text(it, style = plain(12f, FontWeight.SemiBold), color = Color.White.copy(alpha = 0.7f)) }
            }
        }
    }
}

/** An on/off chip that reads clearly either way: a tick and solid ink when on, an outline when off. */
@Composable
fun ToggleChip(title: String, on: Boolean, set: (Boolean) -> Unit) = Row(Modifier.pressable(feel = Feel.Selection) { set(!on) }.then(if (on) Modifier.iosShadow(Ember.shadow.copy(alpha = 0.22f), 6.dp, 3.dp, shape = Capsule).background(Ember.selectedFill, Capsule) else Modifier.glass(Capsule, shadow = false)).heightIn(min = 34.dp).padding(horizontal = 14.dp).semantics { selected = on }, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
    val ink = if (on) Ember.selectedText else Ember.ink; Icon(sf(if (on) "checkmark" else "plus"), null, Modifier.size(15.dp), tint = ink); Text(title, style = scaled(14f, FontWeight.SemiBold, 1.8f), color = ink)
}

/** Pick a colour, see it, send it. `alert`: opened by the weekly "worth sharing" note. */
@Composable
fun ShareComposer(content: ShareCardContent, start: CardPaint = CardPaint.rating, alert: Boolean = false) {
    val context = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel(); val close = LocalDismiss.current; val link = ShareLinks.appStore(ShareLinks.Source.ShareCard)
    var paint by remember { mutableStateOf(start) }; var custom by remember { mutableStateOf<Color?>(null) }; var colours by remember { mutableStateOf(emptyList<Color>()) }; var showOrder by remember { mutableStateOf(true) }; var usePhoto by remember { mutableStateOf(true) }
    var saved by remember { mutableStateOf(false) }; var copied by remember { mutableStateOf(false) }; var photosOff by remember { mutableStateOf(false) }; var notSaved by remember { mutableStateOf(false) }
    // The photo's own colours, worked out again whenever the photo changes.
    LaunchedEffect(usePhoto) { colours = if (usePhoto && content.photo != null) withContext(Dispatchers.Default) { PhotoPalette.colours(content.photo) } else emptyList(); if (custom !in colours) custom = null }
    val bg = custom ?: paint.fill(content.rating); LaunchedEffect(bg, usePhoto, showOrder) { saved = false }
    val shoot = rememberShot(360, 640) { ShareCardView(content, bg, usePhoto, showOrder, link) }
    val message = content.rating?.let { L("%@. %@. I keep score of every spot on Chili: %@", content.place.name, it.word, link) } ?: L("%@. I keep score of every spot on Chili: %@", content.place.name, link)
    // Obsessed already paints the card chilli red, so the same red isn't offered twice.
    val swatches = CardPaint.entries.filter { !(it == CardPaint.burgundy && content.rating == Rating.Obsessed) && (InviteReward.unlocked || (it != CardPaint.ember && it != CardPaint.saffron)) }
    var up by remember { mutableStateOf(false) }; LaunchedEffect(Unit) { up = true }; val risen by animateFloatAsState(if (up) 1f else 0f, Weight.settle(), label = "card"); val shown by animateColorAsState(bg, Weight.fade(), label = "paint")
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).statusBarsPadding().padding(top = 60.dp, bottom = 170.dp).navigationBarsPadding(), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
            // Colour and what's on it, as one quiet row of controls.
            Row(Modifier.glass(Capsule, shadow = false).padding(horizontal = 10.dp, vertical = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                @Composable fun dot(c: Color, name: String, on: Boolean, pick: () -> Unit) = Box(Modifier.pressable(feel = Feel.Selection) { pick() }.semantics { contentDescription = name; selected = on }.border(2.dp, if (on) Theme.ink else Color.Transparent, CircleShape).padding(3.dp).size(26.dp).background(c, CircleShape).border(1.dp, Theme.ink.copy(alpha = 0.12f), CircleShape))
                swatches.forEach { p -> dot(p.fill(content.rating), p.title, custom == null && paint == p) { custom = null; paint = p } }
                if (colours.isNotEmpty()) { Box(Modifier.size(1.dp, 22.dp).background(Theme.ink.copy(alpha = 0.15f))); colours.forEachIndexed { i, c -> dot(c, L("Colour %lld from the photo", i + 1), custom == c) { custom = c } } }
            }
            // Which colour that is: the dots alone don't say.
            Text(if (custom != null) L("From your photo") else if (paint == CardPaint.rating) paint.title + (content.rating?.let { ": ${it.word}" } ?: "") else paint.title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { if (content.photo != null) ToggleChip(L("Photo"), usePhoto) { usePhoto = it }; if (content.order != null) ToggleChip(L("What I had"), showOrder) { showOrder = it } }
            Preview(360, 640, Modifier.size((360 * 0.74f).dp, (640 * 0.74f).dp).graphicsLayer { alpha = risen.coerceIn(0f, 1f); val k = 0.9f + 0.1f * risen; scaleX = k; scaleY = k }.iosShadow(Color.Black.copy(alpha = 0.15f), 22.dp, 12.dp, shape = corner(26f)).clip(corner(26f))) { ShareCardView(content, shown, usePhoto, showOrder, link) }
        }
        Box(Modifier.fillMaxWidth().background(Theme.ground).statusBarsPadding().height(52.dp).padding(horizontal = 16.dp), Alignment.CenterStart) { CloseButton { close() }; Text(L("Share your card"), Modifier.align(Alignment.Center).semantics { heading() }, style = Typo.headline, color = Ember.ink) }
        Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 6.dp), Arrangement.spacedBy(10.dp)) {
            EmberButton(L("Share to your story"), icon = "square.and.arrow.up") { scope.launch { shoot()?.let { RichShare.present(context, it, null, message, content.place.name, ShareWhat.visit, alert) } } }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                QuickAction(if (saved) "checkmark" else "square.and.arrow.down", if (saved) L("Saved") else L("Save image"), Modifier.weight(1f)) { scope.launch { when (shoot()?.let { PhotoSaver.save(context, it) }) {
                    PhotoSaver.End.saved -> { if (!saved) ShareSeen.count(ShareWhat.visit, ShareSeen.Did.saved, alert); saved = true; feel(Feel.Success) }; PhotoSaver.End.notAllowed -> photosOff = true; else -> notSaved = true } } }
                QuickAction(if (copied) "checkmark" else "link", if (copied) L("Copied") else L("Copy link"), Modifier.weight(1f)) { Leave.copy(context, message); copied = true; feel(Feel.Success) }
            }
        }
    }
    Alert(photosOff, { photosOff = false }, L("Photos is off for Chili. Turn it on in Settings to save the picture."), buttons = listOf(DialogButton(L("Open Settings")) { Leave.app(context, "package:" + context.packageName) }, DialogButton(L("Not now"), ButtonKind.Cancel) {}))
    Alert(notSaved, { notSaved = false }, L("The picture couldn't be saved. Check that your iPhone has room."), buttons = listOf(DialogButton(L("OK"), ButtonKind.Cancel) {}))
}
@Composable
fun QuickAction(icon: String, title: String, modifier: Modifier = Modifier, action: () -> Unit) = Row(modifier.pressable { action() }.glass(Capsule, shadow = false).heightIn(min = 46.dp).padding(horizontal = 12.dp), Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) { Icon(sf(icon), null, Modifier.size(19.dp), tint = Ember.ink); Text(title, style = scaled(15f, FontWeight.SemiBold, 1.8f), color = Ember.ink) }

/** Up to three colours out of a photo, deep enough for white words (PhotoPalette.swift). */
object PhotoPalette {
    fun colours(image: Bitmap, most: Int = 3): List<Color> {
        val s = Bitmap.createScaledBitmap(image, 64, 64, true); val px = IntArray(64 * 64); s.getPixels(px, 0, 64, 0, 0, 64, 64); val weight = DoubleArray(24); val sum = Array(24) { DoubleArray(3) }
        for (p in px) {
            val r = (p shr 16 and 255) / 255.0; val g = (p shr 8 and 255) / 255.0; val b = (p and 255) / 255.0; val mx = maxOf(r, g, b); val mn = minOf(r, g, b); val c = if (mx == 0.0) 0.0 else (mx - mn) / mx
            if (mx <= 0.15 || mn > 0.9 || c <= 0.22) continue   // not black, not white, not grey
            val d = mx - mn; var h = 60 * (if (mx == r) (g - b) / d else if (mx == g) (b - r) / d + 2 else (r - g) / d + 4); if (h < 0) h += 360
            val k = (h / 360 * 24).toInt() % 24; val w = c * mx; weight[k] += w; sum[k][0] += r * w; sum[k][1] += g * w; sum[k][2] += b * w
        }
        val total = weight.sum(); if (total <= 0) return emptyList(); val picked = ArrayList<Int>()
        // Distinct: at least 45° of hue from the ones already picked.
        for (k in weight.indices.sortedByDescending { weight[it] }) { if (weight[k] <= total * 0.04 || picked.size == most) break; if (picked.all { val x = Math.abs(it - k) % 24; minOf(x, 24 - x) >= 3 }) picked += k }
        return picked.map { k -> readable((sum[k][0] / weight[k]).toFloat(), (sum[k][1] / weight[k]).toFloat(), (sum[k][2] / weight[k]).toFloat()) }
    }
    /** Same hue, rich and deep: darkened until white on it is at least 4.5 : 1. */
    fun readable(r: Float, g: Float, b: Float): Color {
        val hsv = FloatArray(3); android.graphics.Color.colorToHSV(Color(r, g, b).toArgb(), hsv); val c = maxOf(hsv[1], 0.6f); var v = minOf(hsv[2], 0.75f); var out = Color.hsv(hsv[0], c, v)
        while (out.luminance() > 0.183f && v > 0.1f) { v -= 0.03f; out = Color.hsv(hsv[0], c, v) }
        return out
    }
}
