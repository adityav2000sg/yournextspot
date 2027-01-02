package com.adityavaidya.chili.kit.art

import android.annotation.SuppressLint
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.kit.BrandFace
import com.adityavaidya.chili.kit.FitText
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.iosShadow
import com.adityavaidya.chili.kit.sf

// The Chili card (PassportEmber.swift MetalCard, CardPrint, CardArt, CardLogo; CardFinish.swift). One premium colour per
// eating type, laid out at 360 x 504 times k and never scaled as a picture. Which finish is worn (Pro, First Edition,
// Scoville) is decided by the caller (CardWear on the iPhone, ChiliPro.swift): this draws what it's told.

private fun hex(v: Long) = Color(0xFF000000 or v)

data class CardFinish(val top: Color, val base: Color, val glow: Color, val ink: Color, val sub: Color) {
    /** The card's background: the colour, a gentle diagonal, and a soft light in the corner. */
    fun background(endRadius: Float = 220f): Modifier = Modifier
        .background(Brush.linearGradient(listOf(top, base), start = Offset.Zero, end = Offset.Infinite))
        .background(Brush.radialGradient(listOf(glow.copy(alpha = 0.45f), Color.Transparent), center = Offset.Unspecified, radius = endRadius))

    companion object {
        private val cream = hex(0xFFF5EA)
        private val blush = hex(0xF6D5D1)
        /** The one Chili card's colours (server: lib/cardColours2.ts): the card, its words, its quieter words, and the C. */
        val palette: Map<String, List<Long>> = mapOf(
            "newcomer" to listOf(0xF5E8DA, 0x211813, 0x7A6254, 0xFF6A4A),
            "night" to listOf(0x060303, 0xFFF2EE, 0xCFA1A0, 0xFF4D4A),
            "brunch" to listOf(0xF6CE94, 0x38200E, 0x80542A, 0xFF9A2A),
            "ritual" to listOf(0x100905, 0xFBEFE2, 0xCDAC8C, 0xE0A25E),
            "cafe" to listOf(0x140A03, 0xFFF5E8, 0xD9B78C, 0xFFAE2E),
            "cocktail" to listOf(0x160603, 0xFFF1EE, 0xDFABA3, 0xFF705A),
            "aesthete" to listOf(0xEEE6DE, 0x211B18, 0x736862, 0xFFB07A),
            "connoisseur" to listOf(0x080706, 0xF6EAD0, 0xB8A478, 0xE0BC68),
            "street" to listOf(0x25030A, 0xFFF3EC, 0xE5A89C, 0xFF5A2E),
            "gem" to listOf(0x02120B, 0xF0F8F0, 0x93C6A6, 0x4FD98A),
            "explorer" to listOf(0x090D04, 0xF7F6EA, 0xB9C79A, 0xA6E82E),
            "globetrotter" to listOf(0x1A0504, 0xFFF3EA, 0xE2AC98, 0xFF7A4A),
            "loyalist" to listOf(0x1C040B, 0xFFF2EA, 0xD8AC9C, 0xEBB496),
            "critic" to listOf(0x111113, 0xF5F4F2, 0xA9A8A6, 0xC6C6CC),
            "enthusiast" to listOf(0xA8240C, 0xFFF8EE, 0xFFD9BC, 0xFFD86A),
        )
        val solidSub: Map<String, Long> = mapOf("newcomer" to 0x4A3A30, "brunch" to 0x4E2F12, "aesthete" to 0x47403C)
        /** First Edition: rose gold, words in deep chili. */
        val firstEdition = CardFinish(hex(0xE9BBA9), hex(0xD4A192), hex(0xC21A28), hex(0x34090C), hex(0x3F0E12))
        /** Scoville: deep chili red, with the C going from red to ember. */
        val scoville = CardFinish(hex(0x8A0C12), hex(0x3A040A), hex(0xFF7A2A), hex(0xFFF3E8), hex(0xF2A88E))
        val typeKeys = listOf("newcomer", "night", "brunch", "ritual", "cafe", "cocktail", "aesthete", "connoisseur", "street", "gem",
            "explorer", "globetrotter", "loyalist", "critic", "enthusiast")

        /** One colour that says the type: its C's. */
        fun dot(key: String): Color = hex(palette[key]?.get(3) ?: 0x8A6E5E)

        private fun make(bg: Color, fg: Color, label: Color) = CardFinish(lerp(bg, Color.White, 0.10f), bg, label, fg, label)

        private fun parse(s: String?): Long? {
            var t = s?.trim() ?: return null
            if (t.startsWith("#")) t = t.drop(1)
            return if (t.length == 6) t.toLongOrNull(16) else null
        }
        private fun light(s: String?): Boolean {
            val v = parse(s) ?: return false
            val r = (v shr 16) and 0xFF; val g = (v shr 8) and 0xFF; val b = v and 0xFF
            return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.6
        }

        /** Our palette, else the server's colours for a type we don't know, else burgundy. */
        fun of(key: String?, background: String? = null, foreground: String? = null, label: String? = null): CardFinish {
            palette[key]?.let { return make(hex(it[0]), hex(it[1]), hex(it[2])) }
            val bg = parse(background)
            if (bg != null) {
                val fg = parse(foreground)?.let(::hex) ?: if (light(background)) hex(0x1E1A16) else cream
                return make(hex(bg), fg, parse(label)?.let(::hex) ?: fg.copy(alpha = 0.7f))
            }
            return CardFinish(hex(0x6E0B17), hex(0x8E0F1E), hex(0xE32B3B), cream, blush)
        }

        /** A finish by the key that shows (CardWear.finish): First Edition, Scoville, or a type's, solid with Pro. */
        fun worn(key: String, solid: Boolean = false, background: String? = null, foreground: String? = null, label: String? = null): CardFinish {
            if (key == "first") return firstEdition
            if (key == "scoville") return scoville
            val f = of(key, background, foreground, label)
            val sub = if (solid) solidSub[key] else null
            return if (sub == null) f else f.copy(sub = hex(sub))
        }
        /** The light the card throws on the page. */
        fun light(key: String): Color = if (key == "first") firstEdition.top else if (key == "scoville") scoville.glow else dot(key)
    }
}

object CardArtwork {
    @SuppressLint("DiscouragedApi")
    fun id(context: android.content.Context, key: String, solid: Boolean): Int {
        val r = context.resources
        if (solid) r.getIdentifier("ios_card_${key}_pro", "drawable", context.packageName).takeIf { it != 0 }?.let { return it }
        return r.getIdentifier("ios_card_$key", "drawable", context.packageName)
    }
}

/** The card's picture alone: no words. */
@Composable
fun CardArt(key: String, finish: CardFinish, solid: Boolean, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val id = CardArtwork.id(context, key, solid)
    Box(modifier.fillMaxSize()) {
        if (id != 0) Image(painterResource(id), null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        else Box(Modifier.fillMaxSize().then(finish.background(260f)))
    }
}

/** The mark and the word, in the card's ink, as on the Wallet card. With Pro it reads "Chili Pro". */
@Composable
fun CardLogo(ink: Color, k: Float = 1f, pro: Float = 0f, rest: Float = 1f) {
    val d = LocalDensity.current
    val size = 20f
    val style = TextStyle(fontFamily = BrandFace.family(size * k), fontWeight = FontWeight.SemiBold,
        fontSize = with(d) { (size * k).dp.toSp() }, letterSpacing = with(d) { (-0.4f * k).dp.toSp() })
    Row(horizontalArrangement = Arrangement.spacedBy((2 * k).dp), verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(R.drawable.ios_card_glyph), null, colorFilter = ColorFilter.tint(ink),
            modifier = Modifier.size((26f * 320f / 312f * k).dp, (26 * k).dp).alpha(rest))
        Row(horizontalArrangement = Arrangement.spacedBy((5 * k).dp)) {
            Text("Chili", style = style, color = ink, modifier = Modifier.alpha(rest), maxLines = 1, softWrap = false)
            if (pro > 0) Text("Pro", style = style, color = ink, modifier = Modifier.alpha(pro), maxLines = 1, softWrap = false)
        }
    }
}

/** Everything printed on the card, laid out at 360 x 504 times k. The parts can come up one after another. */
@Composable
fun CardPrint(finish: CardFinish, title: String, corner: String, name: String, k: Float, seal: Boolean = false,
              pro: Float = 0f, top: Float = 1f, foot: Float = 1f, titleSize: Float = 30f, nameSize: Float = 15f) {
    val d = LocalDensity.current
    fun pt(v: Float) = with(d) { v.dp.toSp() }
    // A picture of a card: its words never grow with the phone's text size, or flip.
    CompositionLocalProvider(LocalDensity provides Density(d.density, 1f), LocalLayoutDirection provides LayoutDirection.Ltr) {
        Box(Modifier.fillMaxSize()) {
            Row(Modifier.padding((20 * k).dp).height((28 * k).dp).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                CardLogo(finish.ink, k, pro, top)
                Spacer(Modifier.weight(1f).widthIn(min = (8 * k).dp))
                FitText(corner, TextStyle(fontSize = pt(15 * k), fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"),
                    color = finish.ink, minScale = 0.7f, modifier = Modifier.alpha(top))
            }
            Column(Modifier.align(Alignment.BottomStart).padding((20 * k).dp).alpha(foot), verticalArrangement = Arrangement.spacedBy((6 * k).dp)) {
                FitText(title, TextStyle(fontFamily = BrandFace.family(titleSize * k), fontWeight = FontWeight.SemiBold, fontSize = pt(titleSize * k),
                    lineHeight = pt((titleSize + 2) * k), letterSpacing = pt(-0.4f * k)), color = finish.ink, minScale = 0.8f, maxLines = 2)
                Row(Modifier.heightIn(min = (20 * k).dp), horizontalArrangement = Arrangement.spacedBy((6 * k).dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(name, style = TextStyle(fontSize = pt(nameSize * k), fontWeight = FontWeight.Medium), color = finish.sub, maxLines = 1)
                    if (seal && name.isNotEmpty()) Icon(sf("seal.fill"), null, tint = finish.sub, modifier = Modifier.size((11 * k).dp))
                }
            }
        }
    }
}

/**
 * The Chili card. [worn] is the finish that shows ("first", "scoville" or a type key); [solid] the metal one that comes
 * with Pro. [glow]: how much of its light it throws on the page (setup brings it up from nothing).
 */
@Composable
fun MetalCard(typeKey: String, typeTitle: String, name: String, spots: Int, modifier: Modifier = Modifier,
              worn: String = typeKey, solid: Boolean = false, glow: Float = 1f, seal: Boolean = false,
              background: String? = null, foreground: String? = null, label: String? = null) {
    val f = if (worn == typeKey) CardFinish.worn(worn, solid, background, foreground, label) else CardFinish.worn(worn, solid)
    val first = worn == "first"
    val title = if (first) "First Edition" else typeTitle
    val corner = if (first) typeTitle else L("%lld spots", spots)
    BoxWithConstraints(modifier.aspectRatio(MetalCardSize.RATIO)
        .iosShadow(CardFinish.light(worn).copy(alpha = 0.22f * glow), 30.dp, 16.dp, shape = RoundedCornerShape(MetalCardSize.CORNER.dp))
        .iosShadow(Color.Black.copy(alpha = 0.18f * glow), 10.dp, 6.dp, shape = RoundedCornerShape(MetalCardSize.CORNER.dp))
        .semantics(mergeDescendants = false) { contentDescription = listOf(title, corner, name).filter { it.isNotEmpty() }.joinToString(", ") }) {
        val k = maxWidth.value / MetalCardSize.WIDTH
        val shape = RoundedCornerShape((MetalCardSize.CORNER * k).dp)
        Box(Modifier.fillMaxSize().clip(shape).border(1.dp, Color.White.copy(alpha = 0.11f), shape)) {
            CardArt(worn, f, solid)
            CardPrint(f, title, corner, name, k, seal, if (solid) 1f else 0f)
        }
    }
}

object MetalCardSize {
    const val RATIO = 5f / 7f
    const val WIDTH = 360f
    const val CORNER = 22f
}
