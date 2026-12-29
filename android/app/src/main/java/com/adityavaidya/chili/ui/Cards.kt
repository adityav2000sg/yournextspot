package com.adityavaidya.chili.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.R

/** One premium colour per eating type, the server's palette (also on the Wallet pass). The iPhone's CardFinish. */
data class CardFinish(val top: Color, val base: Color, val glow: Color, val ink: Color, val sub: Color) {
    companion object {
        private val palette = mapOf(
            "newcomer" to Triple(0xF6E9DA, 0x1E1A16, 0x8A6E5E),
            "night" to Triple(0x050304, 0xFFF5EA, 0xD6AAA5),
            "brunch" to Triple(0xF7C98E, 0x3A220E, 0x8C5C2E),
            "ritual" to Triple(0x120A06, 0xFAECDC, 0xD6AA82),
            "cafe" to Triple(0x1A0B02, 0xFFF4E6, 0xFFC478),
            "cocktail" to Triple(0x150206, 0xFFF0E8, 0xF0A096),
            "aesthete" to Triple(0xEFE8E0, 0x1E1A18, 0x78706A),
            "connoisseur" to Triple(0x060605, 0xECCE8C, 0xA89062),
            "street" to Triple(0x4A0507, 0xFFF4EC, 0xFFBEAA),
            "gem" to Triple(0x021009, 0xF0F6EC, 0x96DCAA),
            "explorer" to Triple(0x070A03, 0xF6F4E2, 0xC6E678),
            "globetrotter" to Triple(0x1C0504, 0xFFF2E8, 0xFFBEA0),
            "loyalist" to Triple(0x22040C, 0xFFF2EA, 0xE8BEA0),
            "critic" to Triple(0x121213, 0xF4F2EE, 0xB2AEA8),
            "enthusiast" to Triple(0xC8280C, 0xFFF8EC, 0xFFD6B4),
        )
        private fun c(v: Int) = Color(0xFF000000.toInt() or v)
        fun of(key: String?): CardFinish {
            val p = palette[key] ?: return CardFinish(c(0x6E0B17), c(0x8E0F1E), c(0xE32B3B), c(0xFFF5EA), c(0xF6D5D1))
            val bg = c(p.first)
            return CardFinish(lerp(bg, Color.White, 0.10f), bg, c(p.third), c(p.second), c(p.third))
        }
    }
}

/** The card art for each eating type, from the iPhone app. */
fun cardArt(key: String?): Int? = when (key) {
    "newcomer" -> R.drawable.card_newcomer; "night" -> R.drawable.card_night; "brunch" -> R.drawable.card_brunch
    "ritual" -> R.drawable.card_ritual; "cafe" -> R.drawable.card_cafe; "cocktail" -> R.drawable.card_cocktail
    "aesthete" -> R.drawable.card_aesthete; "connoisseur" -> R.drawable.card_connoisseur; "street" -> R.drawable.card_street
    "gem" -> R.drawable.card_gem; "explorer" -> R.drawable.card_explorer; "globetrotter" -> R.drawable.card_globetrotter
    "loyalist" -> R.drawable.card_loyalist; "critic" -> R.drawable.card_critic; "enthusiast" -> R.drawable.card_enthusiast
    else -> null
}

/** The Chili card: a metal card in your eating type's finish, "chili" and your count on top, the type's name below. */
@Composable
fun MetalCard(key: String, title: String, name: String, number: String, modifier: Modifier = Modifier) {
    val f = CardFinish.of(key)
    val shape = RoundedCornerShape(20.dp)
    Box(
        modifier.aspectRatio(1.586f)
            .shadow(30.dp, shape, ambientColor = f.sub.copy(alpha = 0.35f), spotColor = f.sub.copy(alpha = 0.35f))
            .clip(shape).background(f.base)
            .border(1.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.35f), Color.White.copy(alpha = 0.04f))), shape)
    ) {
        val art = cardArt(key)
        if (art != null) {
            Image(painterResource(art), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        } else {
            Box(Modifier.fillMaxSize().background(Brush.radialGradient(listOf(f.top.copy(alpha = 0.9f), Color.Transparent), center = androidx.compose.ui.geometry.Offset(Float.POSITIVE_INFINITY, 0f), radius = 260 * Ember.density)))
            Image(
                painterResource(R.drawable.chili_glyph), null, Modifier.height(230.dp).offset(x = 190.dp, y = (-10).dp),
                colorFilter = ColorFilter.tint(f.ink.copy(alpha = 0.07f)),
            )
        }
        Column(Modifier.fillMaxSize().padding(20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("chili", style = display(24f, -0.8f), color = f.ink)
                Spacer(Modifier.weight(1f))
                Text(number, style = Typo.sys(12.5f, FontWeight.SemiBold), color = f.sub)
            }
            Spacer(Modifier.weight(1f))
            FitText(title, display(27f, -0.8f), Modifier.widthIn(max = 190.dp), color = f.ink, maxLines = 2)
            if (name.isNotEmpty()) Text(name, style = Typo.sys(14f, FontWeight.Medium), color = f.sub, modifier = Modifier.padding(top = 4.dp))
        }
    }
}
