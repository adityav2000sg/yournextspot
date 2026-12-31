package com.adityavaidya.chili.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.launch

/* The way into a crew's chat, and taking someone out (ChatCrews.swift). */

/** On the crew's page: its chat, with what was said last. */
@Composable
fun CrewChatRow(id: String, name: String) {
    if (!Chats.isOn) return
    val pages = LocalPages.current; val chat = crewFriend(id, name); val row = Chats.rows[chat.id]; val c = Chats.crews[chat.id]
    val line = if (c == null) "" else if (c.joined) Chats.line(chat.id, null, always = true)?.words ?: L("Nothing said yet") else if (c.inIt.isEmpty()) L("Nobody has started it yet") else L("%@ in it. Join when you like.", Outing.list(c.inIt.map { it.first }))
    LaunchedEffect(id) { Chats.load() }
    Row(Modifier.fillMaxWidth().plate(corner(Corner.card)).rowPress { pages.push(Route.Chat(chat)) }.heightIn(min = 60.dp).padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        IconTile("bubble.left")
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(L("The chat"), style = Typo.headline, color = Ember.ink); Text(line, style = Typo.subheadline, color = Ember.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        if ((row?.unread ?: 0) > 0) Box(Modifier.size(10.dp).background(Ember.ember, CircleShape).semantics { contentDescription = L("New message") })
        EmberChevron()
    }
}

/** Take somebody out of the crew. Only whoever started it can. */
@Composable
fun CrewTakeOutSheet(show: Boolean, id: String, onDismiss: () -> Unit) = Sheet(show, onDismiss, Detent.Medium) {
    val people = (Crews.details[id]?.members ?: emptyList()).filter { !Crews.isMe(it) }; var asking by remember { mutableStateOf<Friend?>(null) }
    LaunchedEffect(people.isEmpty()) { if (people.isEmpty()) onDismiss() }
    SheetBar(L("Take someone out"), onDismiss)
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(bottom = 24.dp).navigationBarsPadding()) {
        Text(L("They lose the list, the map and the chat, and the crew's link won't let them back in. Only you can add them again. They aren't told."), Modifier.padding(bottom = 12.dp), style = Typo.subheadline, color = Ember.ink2)
        people.forEach { p -> key(p.id) { Lined(below = true) { Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Avatar(p, 40.dp); Text(p.name, Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
            TextLink(L("Take out"), Modifier.heightIn(min = 44.dp).semantics { contentDescription = L("Take %@ out", p.name) }, chevron = false) { asking = p }
        } } } }
    }
    ChoiceFor(asking, { asking = null }, { L("Take %@ out of the crew?", it.name) }) { p -> listOf(DialogButton(L("Take out"), ButtonKind.Destructive) { Store.scope.launch { Crews.takeOut(id, p.id) } }) }
}
