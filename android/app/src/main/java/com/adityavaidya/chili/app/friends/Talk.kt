package com.adityavaidya.chili.app.friends

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import androidx.compose.foundation.text.selection.SelectionContainer

// Likes and comments on a visit (Reactions.swift).

/** The like button: a heart and a count. Filled when it's yours. `whose`: who it belongs to, read aloud ("Like Priya's"). */
@Composable
fun ChiliToggle(visitId: String, fallback: VisitSocial?, modifier: Modifier = Modifier, whose: String = "") {
    val s = Reactions.social(visitId, fallback)
    val label = if (s.chilied) L("Unlike") else if (whose.isEmpty()) L("Like") else L("Like %@ take", whose)
    Row(modifier.pressable(feel = Feel.Medium) { Store.scope.launch { Reactions.toggleChili(visitId, s) } }.defaultMinSize(44.dp, 44.dp).semantics { contentDescription = label; stateDescription = L("%lld likes", s.chilis) },
        Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        AnimatedContent(s.chilied, transitionSpec = { (scaleIn(Weight.settle(), 0.6f) + fadeIn()) togetherWith (scaleOut(targetScale = 0.6f) + fadeOut()) }, label = "heart") { on ->
            Icon(sf(if (on) "heart.fill" else "heart"), null, Modifier.size(20.dp), tint = if (on) Ember.ember else Ember.ink3)
        }
        if (s.chilis > 0) Text("${s.chilis}", style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = if (s.chilied) Ember.ember else Ember.ink2)
    }
}

/** The comment count: a speech bubble and a number. The caller opens the visit, where the conversation is. */
@Composable
fun CommentCount(visitId: String, fallback: VisitSocial?, modifier: Modifier = Modifier) {
    val n = Reactions.social(visitId, fallback).comments
    Row(modifier.defaultMinSize(44.dp, 44.dp).clearAndSetSemantics { contentDescription = if (n == 0) L("Comment") else L("%lld comments", n) }, Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        Icon(sf(if (n > 0) "bubble.left.fill" else "bubble.left"), null, Modifier.size(18.dp), tint = Ember.ink2)
        if (n > 0) Text("$n", style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
    }
}

/** The conversation under a visit: who liked it, then the comments on one card, the box at the bottom. `own`: nothing shows until someone has liked it or said something. */
@Composable
fun VisitConversation(visitId: String, fallback: VisitSocial?, modifier: Modifier = Modifier, own: Boolean = false) {
    var loaded by remember(visitId) { mutableStateOf(false) }
    val list = Reactions.comments[visitId] ?: emptyList(); val social = Reactions.social(visitId, fallback)
    LaunchedEffect(visitId) {
        if (fallback != null && Reactions.counts[visitId] == null) Reactions.seed(visitId, fallback)
        coroutineScope { launch { AskAgain.until { Reactions.loadComments(visitId); visitId !in Reactions.failed } }; launch { Reactions.loadChiliPeople(visitId) } }
        loaded = true
    }
    // A notification said there's a comment, and it isn't here yet. Your own visit said nothing at all about it meanwhile.
    val awaited = own && list.isEmpty() && visitId in Reactions.expected && (!loaded || visitId in Reactions.failed)
    if (own && list.isEmpty() && social.chilis == 0 && !awaited) return
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        val words = likedBy(social, Reactions.chiliPeople[visitId] ?: emptyList(), own)
        if (words.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(sf(if (social.chilis > 0) "heart.fill" else "heart"), null, Modifier.size(16.dp), tint = if (social.chilis > 0) Ember.ember else Ember.ink3)
            Text(words, style = Typo.subheadline, color = Ember.ink2)
        }
        Text(L("Comments"), Modifier.padding(top = 12.dp).semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        if (visitId in Reactions.failed && list.isEmpty()) LoadFailedRow(title = L("Couldn't load the comments.")) { Reactions.loadComments(visitId) }
        else if (awaited) Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).semantics { contentDescription = L("Comments") }, Alignment.Center) { Spinner() }
        else Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
            if (list.isEmpty() && loaded) { Quiet(if (own) L("Nobody's said anything yet.") else L("Nothing yet. Ask what to order."), Modifier.padding(vertical = 16.dp)); Hairline() }
            list.forEach { c -> key(c.id) { Lined(below = true) { CommentRow(c, visitId) } } }
            CommentBox(visitId, own)
        }
    }
}

/** "Priya, Arjun and 2 more liked this". */
private fun likedBy(s: VisitSocial, people: List<Friend>, own: Boolean): String {
    val n = s.chilis
    if (n == 0) return if (own) "" else L("No likes yet. Be the first.")
    val you = L("You")
    val names = people.map { if (it.id == Session.user?.id || it.name == you) you else FirstName.of(it.name) }
    if (names.isEmpty()) return L("%lld likes", n)
    val shown = names.take(2); val more = maxOf(0, n - shown.size)
    if (more > 0) return L("%@ and %lld more liked this", shown.joinToString(", "), more)
    if (shown.size == 2) return if (shown[0] == you) L("You and %@ liked this", shown[1]) else L("%@ and %@ liked this", shown[0], shown[1])
    return if (shown[0] == you) L("You liked this") else L("%@ liked this", shown[0])
}

@Composable
private fun CommentRow(c: VisitComment, visitId: String) {
    var why by remember { mutableStateOf(false) }
    val items = buildList {
        if (c.deletable) add(MenuItem(L("Delete comment"), "trash", destructive = true) { Store.scope.launch { Reactions.delete(c, visitId) } })
        if (!c.mine) add(MenuItem(L("Report comment"), "flag") { why = true })
    }
    HoldMenu(items) {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
            Avatar(c.by, 32.dp)
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(if (c.mine) L("You") else c.by.name, Modifier.alignByBaseline().weight(1f, fill = false), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(android.text.format.DateUtils.getRelativeTimeSpanString(c.createdAt.toEpochMilli(), System.currentTimeMillis(), android.text.format.DateUtils.MINUTE_IN_MILLIS, android.text.format.DateUtils.FORMAT_ABBREV_RELATIVE).toString(),
                        Modifier.alignByBaseline(), style = Typo.footnote, color = Ember.ink2, maxLines = 1)
                }
                Text(c.text, style = Typo.body, color = Ember.ink)
            }
        }
    }
    Choice(why, { why = false }, L("Report comment"), buttons = reportButtons(words = true) { r -> Store.scope.launch { Reactions.report(c, visitId, r) } })
}

@Composable
private fun CommentBox(visitId: String, own: Boolean) {
    var draft by rememberSaveable(visitId) { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope(); val empty = draft.isBlank()
    fun send() {
        if (sending || empty) return
        sending = true
        scope.launch { val e = Reactions.post(draft, visitId); sending = false; error = e; if (e == null) draft = "" }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Bottom) {
            PlainField(draft, { draft = it.take(280); error = null }, if (own) L("Reply") else L("Add a comment"), Modifier.weight(1f).padding(vertical = 12.dp), lines = 5)
            Box(Modifier.pressable(!empty && !sending) { send() }.size(44.dp).semantics { contentDescription = L("Send") }, Alignment.Center) {
                Box(Modifier.size(34.dp).then(if (empty || sending) Modifier.background(Ember.wash, CircleShape) else Modifier.emberFill(CircleShape, glow = false)), Alignment.Center) {
                    if (sending) Spinner(color = Ember.ink3, size = 16.dp) else Icon(sf("arrow.up"), null, Modifier.size(20.dp), tint = if (empty) Ember.ink3 else Color.White)
                }
            }
        }
        if (draft.length > 240) Text(L("%lld left", 280 - draft.length), style = Typo.footnote, color = Ember.ink2)
        error?.let { Row(Modifier.padding(bottom = 12.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Icon(sf("exclamationmark.circle"), null, Modifier.size(16.dp), tint = Ember.ember); Text(it, style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.ember) } }
    }
}

/** Your own visit's conversation, when the server has it (it needs the server's id, which arrives with a sync). */
@Composable
fun OwnVisitConversation(clientKey: String, modifier: Modifier = Modifier) {
    val id = Reactions.serverIds[clientKey] ?: if (AppConfig.demo && clientKey == "demo-cicheti-2") "demo-own-$clientKey" else return
    VisitConversation(id, if (AppConfig.demo) VisitSocial(2, false, 2) else null, modifier, own = true)
}
