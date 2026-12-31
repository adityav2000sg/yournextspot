package com.adityavaidya.chili.kit

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.isUnspecified

/**
 * Text that shrinks (down to [minScale]) rather than wrap or cut off: SwiftUI's minimumScaleFactor. Never put it inside
 * an IntrinsicSize measure: BoxWithConstraints can't answer intrinsics and Compose crashes.
 */
@Composable
fun FitText(text: String, style: TextStyle, modifier: Modifier = Modifier, color: Color = Color.Unspecified, minScale: Float = 0.7f, maxLines: Int = 1) {
    val measurer = rememberTextMeasurer()
    BoxWithConstraints(modifier) {
        val w = constraints.maxWidth
        var scale = 1f
        if (w > 0 && w != Constraints.Infinity) {
            while (scale > minScale) {
                val r = measurer.measure(text, style.sized(scale), maxLines = maxLines, softWrap = maxLines > 1, constraints = Constraints(maxWidth = w))
                if (!r.hasVisualOverflow && !r.didOverflowWidth) break
                scale -= 0.03f
            }
            scale = scale.coerceAtLeast(minScale)
        }
        Text(text, style = style.sized(scale), color = color, maxLines = maxLines, softWrap = maxLines > 1)
    }
}

/** A style that never said its line height has none to shrink: multiplying an unsaid size crashes. */
private fun TextStyle.sized(k: Float) = copy(fontSize = if (fontSize.isUnspecified) fontSize else fontSize * k, lineHeight = if (lineHeight.isUnspecified) lineHeight else lineHeight * k)
