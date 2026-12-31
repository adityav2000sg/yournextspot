package com.adityavaidya.chili.kit

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import java.io.File

/* Things you type in, the switch, and what leaves Chili: the share sheet, the clipboard and web pages. */

/** A bare text field with the iPhone's cursor and hint. `short`: what the hint says when the whole of it doesn't fit. */
@Composable
fun PlainField(
    value: String, onValue: (String) -> Unit, hint: String, modifier: Modifier = Modifier, short: String? = null, style: TextStyle = Typo.body, color: Color = Ember.ink,
    lines: Int = 1, enabled: Boolean = true, keyboard: KeyboardType = KeyboardType.Text, caps: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    correct: Boolean = true, action: ImeAction = ImeAction.Default, transform: VisualTransformation = VisualTransformation.None, focus: FocusRequester? = null, onAction: (() -> Unit)? = null,
) {
    BasicTextField(
        value, onValue, modifier.then(if (focus != null) Modifier.focusRequester(focus) else Modifier).semantics { contentDescription = hint }, enabled = enabled,
        textStyle = style.copy(color = color), singleLine = lines == 1, maxLines = lines, cursorBrush = SolidColor(Ember.ember),
        keyboardOptions = KeyboardOptions(capitalization = caps, autoCorrectEnabled = correct, keyboardType = keyboard, imeAction = action),
        keyboardActions = KeyboardActions { if (onAction != null) onAction() else defaultKeyboardAction(action) }, visualTransformation = transform,
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) FittingHint(hint, short, style, lines)
                field()
            }
        },
    )
}

/** The whole hint when it fits on the line, else the short one: never cut short with dots. */
@Composable
private fun FittingHint(hint: String, short: String?, style: TextStyle, lines: Int) {
    Layout({
        Text(hint, style = style, color = Ember.ink2, maxLines = lines, overflow = TextOverflow.Ellipsis)
        if (short != null) Text(short, style = style, color = Ember.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }, Modifier.clearAndSetSemantics { }) { ms, c ->
        val i = if (ms.size > 1 && ms[0].maxIntrinsicWidth(0) > c.maxWidth) 1 else 0
        val p = ms[i].measure(c.copy(minWidth = 0, minHeight = 0))
        layout(p.width, p.height) { p.place(0, 0) }
    }
}

/** `.searchable`: the search field under a title bar. `start`: the keyboard is up when it appears. */
@Composable
fun SearchField(value: String, onValue: (String) -> Unit, hint: String, modifier: Modifier = Modifier, start: Boolean = false, onSearch: () -> Unit = {}) {
    val focus = remember { FocusRequester() }
    if (start) LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    Row(modifier.fillMaxWidth().heightIn(min = 44.dp).background(Ember.wash, Capsule).padding(start = 14.dp, end = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Icon(sf("magnifyingglass"), null, Modifier.size(20.dp), tint = Ember.ink2)
        PlainField(value, onValue, hint, Modifier.weight(1f).padding(vertical = 10.dp), short = L("Search"), caps = KeyboardCapitalization.None, correct = false, action = ImeAction.Search, focus = focus, onAction = onSearch)
        if (value.isNotEmpty()) Box(Modifier.pressable(feel = null) { onValue("") }.size(40.dp).semantics { contentDescription = L("Clear") }, Alignment.Center) {
            Icon(sf("xmark.circle.fill"), null, Modifier.size(20.dp), tint = Ember.ink3)
        } else Box(Modifier.size(1.dp, 40.dp))
    }
}

/** A field on a wash, for a form or a sheet. */
@Composable
fun BoxField(value: String, onValue: (String) -> Unit, hint: String, modifier: Modifier = Modifier, lines: Int = 1, keyboard: KeyboardType = KeyboardType.Text,
             caps: KeyboardCapitalization = KeyboardCapitalization.Sentences, correct: Boolean = true, focus: FocusRequester? = null, action: ImeAction = ImeAction.Done, onAction: (() -> Unit)? = null) {
    Box(modifier.fillMaxWidth().heightIn(min = 52.dp).background(Ember.wash, corner(Corner.small)).padding(horizontal = 16.dp, vertical = 14.dp), Alignment.CenterStart) {
        PlainField(value, onValue, hint, Modifier.fillMaxWidth(), lines = lines, keyboard = keyboard, caps = caps, correct = correct, focus = focus, action = action, onAction = onAction)
    }
}

/** iOS 26's switch: a wide track and a long thumb. */
@Composable
fun Toggle(on: Boolean, label: String, modifier: Modifier = Modifier, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    val context = LocalContext.current
    val track by animateColorAsState(if (on) Ember.ember else Theme.fill, Weight.fade(), label = "track")
    val x by animateDpAsState(if (on) 23.dp else 2.dp, Weight.settle(), label = "thumb")
    Box(
        modifier.size(64.dp, 44.dp).toggleable(on, rememberPress(), null, enabled, Role.Switch) { Haptics.play(context, Feel.Light); onChange(it) }.semantics { contentDescription = label },
        Alignment.CenterStart,
    ) {
        Box(Modifier.size(64.dp, 28.dp).background(track, Capsule), Alignment.CenterStart) {
            Box(Modifier.offset(x = x).size(39.dp, 24.dp).iosShadow(Color.Black.copy(alpha = 0.12f), 4.dp, 1.dp, shape = Capsule).background(Color.White, Capsule))
        }
    }
}

/** A setting with its switch: the words on the left take a tap too. */
@Composable
fun ToggleRow(title: String, on: Boolean, modifier: Modifier = Modifier, subtitle: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(modifier.fillMaxWidth().heightIn(min = 44.dp).padding(vertical = 4.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        androidx.compose.foundation.layout.Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(title, style = Typo.body, color = Ember.ink)
            if (subtitle != null) Text(subtitle, style = Typo.subheadline, color = Ember.ink2)
        }
        Toggle(on, title, enabled = enabled, onChange = onChange)
    }
}

/** What leaves Chili. */
object Leave {
    /** The share sheet with words, a link or both. */
    fun share(context: Context, text: String, title: String? = null) = open(context, Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text).apply { if (title != null) putExtra(Intent.EXTRA_TITLE, title) })

    /** The share sheet with a picture, and words beside it for the apps that take them. */
    fun share(context: Context, picture: Bitmap, text: String? = null, name: String = "chili") {
        val uri = file(context, picture, name)
        open(context, Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .apply { clipData = ClipData.newRawUri(null, uri); if (text != null) putExtra(Intent.EXTRA_TEXT, text) })
    }

    fun file(context: Context, picture: Bitmap, name: String): Uri {
        val f = File(File(context.cacheDir, "share").apply { mkdirs() }, "$name.png")
        f.outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return FileProvider.getUriForFile(context, context.packageName + ".files", f)
    }

    private fun open(context: Context, i: Intent) { runCatching { context.startActivity(Intent.createChooser(i, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }

    fun copy(context: Context, text: String, secret: Boolean = false) {
        val clip = ClipData.newPlainText("Chili", text)
        if (secret && Build.VERSION.SDK_INT >= 33) clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
        context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(clip)
    }

    /** A web page, over Chili (in-app Safari on the iPhone). */
    fun web(context: Context, url: String) {
        val u = Uri.parse(url)
        runCatching { androidx.browser.customtabs.CustomTabsIntent.Builder().setShowTitle(true).build().apply { intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }.launchUrl(context, u) }
            .onFailure { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
    }
    /** Another app by its address: a call, a message, a map. False when nothing on this phone opens it. */
    fun app(context: Context, address: String): Boolean = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess
}
