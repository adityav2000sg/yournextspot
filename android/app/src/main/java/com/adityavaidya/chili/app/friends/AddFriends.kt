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
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import android.content.Intent
import android.net.Uri
import android.provider.ContactsContract
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.lifecycle.compose.LifecycleResumeEffect

// Adding friends: your link, your code, your contacts and their code, in one place (FriendsList.swift, PeopleSearch.swift,
// UsernameStep.swift, FindFriends.swift, InviteShare.swift).

private fun defaults(c: Context) = c.getSharedPreferences("chili.defaults", 0)

// MARK: The invite link

/** "Bring a friend": opens the story cards to share, with your invite link. Call the answer from any button. */
@Composable
fun rememberInvite(): () -> Unit {
    var picking by remember { mutableStateOf(false) }
    val c = LocalContext.current
    val url = Session.user?.inviteUrl; val cards = Slots.storyShare
    val text = L("Add me on Chili, where I keep my best restaurants, cafés and bars.")
    val first = Session.user?.displayName?.split(" ")?.firstOrNull() ?: ""
    if (cards != null && url != null) Sheet(picking, { picking = false }) { cards(url, text, if (first.isEmpty()) L("Add me on Chili") else L("Add %@ on Chili", first)) }
    return {
        if (cards != null && url != null) picking = true
        else Leave.share(c, text + " " + (url ?: ShareLinks.appStore(ShareLinks.Source.Invite)))
    }
}

// MARK: Your username

/** Where you type a username: asks if it's free after a pause in the typing. */
@Composable
private fun UsernameField(text: String, onText: (String) -> Unit, enabled: Boolean, asking: Boolean = false, focus: FocusRequester? = null, onAnswer: (UsernameAnswer?) -> Unit, submit: () -> Unit) {
    LaunchedEffect(text) {
        onAnswer(null)
        if (!Username.valid(text) || (asking && text == Session.user?.username)) return@LaunchedEffect
        delay(500)
        onAnswer(Session.checkUsername(text, asking))
    }
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
        Text("@", style = Typo.body, color = Ember.ink2)
        PlainField(text, { onText(Username.clean(it)) }, L("yourname"), Modifier.weight(1f), enabled = enabled, keyboard = KeyboardType.Ascii, caps = KeyboardCapitalization.None, correct = false,
            action = if (asking) ImeAction.Done else ImeAction.Next, focus = focus, onAction = submit)
    }
}

@Composable
private fun UsernameLine(name: String, answer: UsernameAnswer?) {
    if (Username.valid(name) && answer != null) Text(answer.problem ?: L("Nobody has this one yet."), style = Typo.footnote, color = if (answer == UsernameAnswer.Fine) Ember.ink2 else Ember.mark)
}
private fun blocked(a: UsernameAnswer?) = a == UsernameAnswer.Taken || a == UsernameAnswer.Refused

/** Picking it: type one, we check it's free, then you confirm. Afterwards only Chili can change it, if you ask. */
@Composable
fun UsernamePage(done: () -> Unit = LocalPages.current.let { p -> { p.pop() } }, bar: @Composable () -> Unit = { PageBar(L("Username")) }) {
    val me = Session.user; val scope = rememberCoroutineScope(); val focus = remember { FocusRequester() }
    var text by rememberSaveable { mutableStateOf(me?.username ?: "") }
    var problem by remember { mutableStateOf<String?>(null) }
    var answer by remember { mutableStateOf<UsernameAnswer?>(null) }
    var checking by remember { mutableStateOf(false) }
    var confirming by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { if (text.isEmpty() && me?.hasFinalUsername != true) runCatching { focus.requestFocus() } }
    fun check() {
        if (checking || Session.user?.hasFinalUsername == true || !Username.valid(text)) return
        checking = true
        scope.launch { val a = Session.checkUsername(text); checking = false; problem = a.problem; if (a == UsernameAnswer.Fine) confirming = text }
    }
    ListPage(L("Username"), bar = bar, top = 16.dp, spacing = 24.dp) {
        val mine = me?.username
        if (me?.hasFinalUsername == true && mine != null) {
            item { FormCard { Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("@$mine", Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
                Icon(sf("lock.fill"), null, Modifier.size(18.dp), tint = Ember.ink2)
            } } }
            item { UsernameAsk() }
        } else item {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                FormCard {
                    UsernameField(text, { text = it; problem = null }, !checking, focus = focus, onAnswer = { answer = it }) { check() }
                    Hairline()
                    EmberButton(if (checking) L("Checking…") else L("Continue"), Modifier.padding(vertical = 12.dp), enabled = !checking && Username.valid(text) && !blocked(answer)) { check() }
                }
                Column(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
                    val p = problem
                    if (p != null) Text(p, style = Typo.footnote, color = Ember.mark) else UsernameLine(text, answer)
                    Text(if (mine != null) L("You're @%@ for now. Keep it or change it, then it's yours for good.", mine) else L("You only pick once, so choose one you'll keep."), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                    Text(if (Follows.on) L("3 to 20 letters, numbers, dots or underscores. Once you pick one, anyone on Chili can find you by it or your name.")
                         else L("3 to 20 letters, numbers, dots or underscores. Once you pick one, anyone on Chili can find you by it or your name. They still have to ask, and you say yes."), style = Typo.footnote, color = Ember.ink2)
                }
            }
        }
    }
    SheetFor(confirming, { confirming = null; if (Session.user?.hasFinalUsername == true) done() }, Detent.Snug) { name -> UsernameConfirm(name) { problem = it } }
}

@Composable
internal fun FormCard(content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp), content = content)
}

/** The second step: the name, big, and that it's for good. Only Confirm saves. */
@Composable
private fun ColumnScope.UsernameConfirm(name: String, failed: (String) -> Unit) {
    val close = LocalDismiss.current; val feel = rememberFeel()
    var saving by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 24.dp), Arrangement.spacedBy(24.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            FitText("@$name", TypoStep.Large.style, color = Ember.ember, minScale = 0.5f)
            Text(L("@%@ is yours for good. After this, only Chili can change it, and you'd have to ask.", name), style = Typo.body, color = Ember.ink)
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            EmberButton(if (saving) L("Saving…") else L("Confirm"), enabled = !saving) {
                saving = true
                Store.scope.launch {
                    val why = Session.setUsername(name).problem; saving = false
                    if (why != null) failed(why) else { feel(Feel.Success); Store.banner = L("You're @%@ on Chili.", name) }
                    close?.invoke()
                }
            }
            GlassButton(L("Go back"), height = 52.dp, wide = true, enabled = !saving) { close?.invoke() }
        }
    }
}

/** Yours is set, and you'd like another: say which and why, and Chili answers yes or no. One ask at a time. */
@Composable
private fun UsernameAsk() {
    var asked by remember { mutableStateOf<Pair<String, String>?>(null) }
    var text by rememberSaveable { mutableStateOf("") }
    var reason by rememberSaveable { mutableStateOf("") }
    var answer by remember { mutableStateOf<UsernameAnswer?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope(); val feel = rememberFeel(); val keys = LocalSoftwareKeyboardController.current
    LaunchedEffect(Unit) {
        runCatching { Api.call<JsonElement>("GET", "/me/username-request").field("request") }.getOrNull()?.let { r -> val u = r.str("username"); val s = r.str("status"); if (u != null && s != null) asked = u to s }
        Session.refresh()
    }
    val ready = Username.valid(text) && text != Session.user?.username && !sending && !blocked(answer)
    fun send() {
        if (!ready) return
        val name = text; val why = reason.trim().take(300)
        sending = true; problem = null; keys?.hide()
        scope.launch {
            try {
                val (status, said) = Api.sendReading("POST", "/me/username-request", buildJsonObject { put("username", name); put("reason", why) })
                if (status in 200..299) { asked = name to "open"; text = ""; reason = ""; feel(Feel.Success) }
                else when (runCatching { Api.json.parseToJsonElement(said).str("code") }.getOrNull()) {
                    "taken" -> answer = UsernameAnswer.Taken
                    "refused" -> answer = UsernameAnswer.Refused
                    "reason" -> problem = L("Please say why in other words.")
                    else -> problem = L(ApiError.BUSY)
                }
            } catch (e: CancellationException) { throw e } catch (e: Exception) { problem = e.says } finally { sending = false }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(L("Need a different one?"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        FormCard {
            val line = asked?.let { (u, s) -> when (s) { "open" -> L("You asked for @%@. We'll get back to you.", u); "declined" -> L("We couldn't change it to @%@.", u); else -> null } }
            if (line != null) { Text(line, Modifier.padding(vertical = 16.dp), style = Typo.body, color = Ember.ink); Hairline() }
            Column(Modifier.padding(vertical = 8.dp), Arrangement.spacedBy(8.dp)) {
                UsernameField(text, { text = it; problem = null }, !sending, asking = true, onAnswer = { answer = it }) { send() }
                UsernameLine(text, answer)
            }
            Hairline()
            PlainField(reason, { reason = it.replace("\n", " ") }, L("Why? (optional)"), Modifier.fillMaxWidth().padding(vertical = 16.dp), lines = 4, enabled = !sending, action = ImeAction.Done)
            Hairline()
            EmberButton(if (sending) L("Sending…") else L("Send request"), Modifier.padding(vertical = 12.dp), enabled = ready) { send() }
        }
        Column(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
            problem?.let { Text(it, style = Typo.footnote, color = Ember.mark) }
            Text(L("Only Chili can change it. Tell us which one you'd like, and we'll say yes or no."), style = Typo.footnote, color = Ember.ink2)
        }
    }
}

/** "Set your username", at the top of Friends and Add friends until you've confirmed one. Not now puts it away for three days. */
@Composable
fun UsernameCard(modifier: Modifier = Modifier) {
    val c = LocalContext.current
    var later by remember { mutableStateOf(defaults(c).getLong("username.later", 0L)) }
    var picking by remember { mutableStateOf(false) }
    val u = Session.user
    val wanted = u != null && (u.username == null || u.usernameLocked == false)
    val show = Session.signedIn && (wanted || picking) && !AppConfig.demo && System.currentTimeMillis() - later >= 3 * 86_400_000L
    AnimatedVisibility(show, modifier, enter = fadeIn() + expandVertically(Weight.settle()), exit = fadeOut() + shrinkVertically(Weight.settle())) {
        Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(u?.username?.let { L("Keep @%@?", it) } ?: L("Set your username"), style = TypoStep.Group.style, color = Ember.ink)
                Text(if (u?.username == null) L("It's how friends find you on Chili. You only pick once, so get yours before someone else does.") else L("Your username isn't final yet. Keep it or change it, then it's yours for good."), style = Typo.subheadline, color = Ember.ink2)
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                EmberButton(if (u?.username == null) L("Pick yours") else L("Keep or change"), icon = "at", height = 44.dp, wide = false) { picking = true }
                GlassButton(L("Not now")) { later = System.currentTimeMillis(); defaults(c).edit().putLong("username.later", later).apply() }
            }
        }
    }
    Sheet(picking, { picking = false }) { SheetPages { UsernamePage({ picking = false }) { SheetBar(L("Username"), { picking = false }) } } }
}

/**
 * Your username, straight after signing in for the first time. Prefilled with a free one from your own name, so it's one tap.
 * `done`: kept one, or Later. The step stays up, busy, until setup has gone.
 */
@Composable
fun UsernameStep(minor: Boolean = false, done: () -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    var answer by remember { mutableStateOf<UsernameAnswer?>(null) }
    var touched by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    // Off, as on Instagram, so a new account starts public and this says so. On for anyone under 18.
    var hidden by rememberSaveable { mutableStateOf(minor) }
    var chose by rememberSaveable { mutableStateOf(false) }
    val choosesAccount = remember { Session.user?.let { it.follows == true && it.account == null && it.username == null } ?: false }
    val scope = rememberCoroutineScope(); val feel = rememberFeel(); val focus = remember { FocusRequester() }; val keys = LocalSoftwareKeyboardController.current
    fun leave() {
        if (leaving) return
        leaving = true; keys?.hide()
        if (!choosesAccount) { done(); return }
        // Later is about the name: the account is what the switch says, and it was on screen.
        scope.launch { Session.update(account = if (hidden || (minor && !chose)) "private" else "public"); done() }
    }
    LaunchedEffect(Unit) {
        Session.user?.username?.let { text = it; return@LaunchedEffect }
        val r = withTimeoutOrNull(3000) { runCatching { Api.call<JsonElement>("GET", "/username/suggest").str("username") }.getOrNull() }
        // Already typing: theirs stands.
        if (text.isNotEmpty() || touched) return@LaunchedEffect
        if (r != null) text = Username.clean(r) else runCatching { focus.requestFocus() }
    }
    LaunchedEffect(text) {
        answer = null
        if (!Username.valid(text)) return@LaunchedEffect
        delay(500)
        val a = Session.checkUsername(text)
        if (a == UsernameAnswer.Locked) leave() else answer = a
    }
    val ready = Username.valid(text) && !blocked(answer)
    fun keep() {
        if (!ready || saving || leaving) return
        saving = true; keys?.hide()
        scope.launch {
            val a = Session.setUsername(text)
            if (a == UsernameAnswer.Fine) feel(Feel.Success)
            // Locked: picked already, on another phone. There's nothing left to choose.
            if (a == UsernameAnswer.Fine || a == UsernameAnswer.Locked) leave() else { saving = false; answer = a }
        }
    }
    Column(Modifier.fillMaxSize().imePadding()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 16.dp), Arrangement.spacedBy(16.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(L("This is you on Chili."), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
                Text(L("Friends find you by this name. You only pick once, so change it now if you'd like another."), style = Typo.body, color = Ember.ink2)
            }
            Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).glass(Capsule).padding(horizontal = 16.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                Text("@", style = Typo.headline, color = Ember.ink2)
                PlainField(text, { text = Username.clean(it); touched = true }, L("yourname"), Modifier.weight(1f), style = Typo.headline, enabled = !saving && !leaving, keyboard = KeyboardType.Ascii,
                    caps = KeyboardCapitalization.None, correct = false, action = ImeAction.Done, focus = focus)
            }
            val line: Pair<String, Boolean>? = when {
                text.isEmpty() -> null
                !Username.valid(text) -> L("3 to 20 letters, numbers, dots or underscores.") to false
                answer == null -> null
                answer == UsernameAnswer.Fine -> (if (Session.user?.username == text) L("This one's already yours.") else L("Nobody has this one yet.")) to false
                else -> answer?.problem?.let { it to true }
            }
            if (line != null) Text(line.first, Modifier.padding(horizontal = 16.dp), style = Typo.secondary, color = if (line.second) Ember.mark else Ember.ink2)
            if (choosesAccount) Column(Modifier.padding(top = 8.dp).fillMaxWidth().emberSurface(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(4.dp)) {
                ToggleRow(L("Private account"), hidden, enabled = !saving && !leaving) { hidden = it; chose = true }
                Text(if (hidden) AccountWords.isPrivate else AccountWords.isPublic, style = Typo.subheadline, color = Ember.ink2)
            }
        }
        Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).navigationBarsPadding().padding(bottom = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            EmberButton(if (saving) L("Saving…") else if (text.isEmpty()) L("Continue") else L("Keep @%@", text), enabled = ready && !saving && !leaving) { keep() }
            Box(Modifier.heightIn(min = 44.dp), Alignment.Center) { TextLink(L("Later"), chevron = false) { if (!saving) leave() } }
        }
    }
}

// MARK: Finding people

/** The search box at the top of Add friends, and whoever it finds. */
@Composable
fun PeopleSearch(query: String, onQuery: (String) -> Unit) {
    var people by remember { mutableStateOf<List<FriendOfFriend>?>(null) }
    var failed by remember { mutableStateOf(false) }
    val q = query.trim(); val long = Username.clean(q).length >= 2
    suspend fun search() {
        try {
            val r = lossyList<FriendOfFriend>(Api.call<JsonElement>("GET", "/people/search", query = mapOf("q" to q)).field("people"))
            val blocked = Store.blocked.map { it.id }.toSet()
            r.forEach { Follows.learn(it.id, it.relation) }
            people = r.filter { it.id !in blocked }; failed = false
        } catch (e: CancellationException) { throw e } catch (_: Exception) { failed = true }
    }
    LaunchedEffect(q) { people = null; failed = false; if (long) { delay(350); search() } }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).emberSurface(corner(Corner.tile)).padding(start = 16.dp, end = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Icon(sf("magnifyingglass"), null, Modifier.size(20.dp), tint = Ember.ink3)
            PlainField(query, onQuery, L("Search name or username"), Modifier.weight(1f).padding(vertical = 12.dp), short = L("Search"), caps = KeyboardCapitalization.None, correct = false, action = ImeAction.Search)
            if (query.isNotEmpty()) Box(Modifier.pressable(feel = null) { onQuery("") }.size(44.dp).semantics { contentDescription = L("Clear") }, Alignment.Center) { Icon(sf("xmark.circle.fill"), null, Modifier.size(20.dp), tint = Ember.ink3) }
            else Spacer(Modifier.width(12.dp))
        }
        if (query.isNotEmpty()) {
            val found = people
            when {
                !long -> Quiet(L("Type at least 2 letters."))
                failed -> LoadFailedRow { search() }
                found == null -> WaitingHere(Modifier.padding(vertical = 12.dp))
                found.isEmpty() -> Quiet(if (Regex("^[A-Za-z]+[0-9]{4}$").matches(q)) L("Nobody has that username. If it's their friend code, clear this and tap Enter a code.")
                    else L("Nobody found. Only people who picked a username show up here, so send your invite link instead."))
                else -> Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
                    found.forEachIndexed { i, p -> key(p.id) { Lined(below = i < found.size - 1) {
                        // Anyone's page opens, and one button follows them.
                        if (Follows.on && p.relation != null) PersonRow(PersonCard.of(p)) { FollowButton(p.person, chosen = p.account != null, last = p.relation) }
                        else FriendOfFriendRow(p) { s -> people = people?.map { if (it.id == p.id) it.copy(status = s) else it } }
                    } } }
                }
            }
        }
    }
}
@Composable internal fun Quiet(t: String, modifier: Modifier = Modifier) { Text(t, modifier, style = Typo.subheadline, color = Ember.ink2) }

/** Add people, as a poster: your code big and hot, the invite link in ember, then contacts and codes on glass. */
@Composable
fun FriendCodeCard(onContacts: () -> Unit, onEnterCode: () -> Unit) {
    val c = LocalContext.current; val invite = rememberInvite()
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied) { delay(2000); copied = false } }
    Column(Modifier.fillMaxWidth().aura(0.28f, 380.dp), Arrangement.spacedBy(16.dp)) {
        Poster(L("Invite your friends"))
        Session.user?.inviteCode?.let { code ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(L("Your friend code"), style = Typo.subheadline, color = Ember.ink2)
                FitText(code, TypoStep.Hero.style, color = Ember.ember, minScale = 0.5f)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                EmberButton(L("Share invite link"), icon = "square.and.arrow.up", wide = false) { invite() }
                IconCircle(if (copied) "checkmark" else "doc.on.doc", if (copied) L("Copied") else L("Copy your friend code"), size = 50.dp) { Leave.copy(c, code); copied = true }
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            GlassButton(L("From contacts"), icon = "person.crop.circle.badge.plus", action = onContacts)
            GlassButton(L("Enter a code"), icon = "number", action = onEnterCode)
        }
        Text(L("Anyone with your code can send you a request. You say yes."), style = Typo.footnote, color = Ember.ink2)
    }
}

/** Opened from somewhere else than its own button. */
object AddFriends { var open by mutableStateOf(false) }

@Composable
fun AddFriendsSheet(show: Boolean, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    val away = { onDismiss(); Store.scope.launch { Store.pullFriends() }; Unit }
    Sheet(show, away) {
        var contacts by remember { mutableStateOf(false) }
        var entering by remember { mutableStateOf(false) }
        var code by remember { mutableStateOf("") }
        var search by rememberSaveable { mutableStateOf("") }
        SheetPages {
            Column(Modifier.fillMaxSize().imePadding()) {
                SheetBar(L("Add friends"), away)
                Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 32.dp).navigationBarsPadding(), Arrangement.spacedBy(24.dp)) {
                    if (search.isEmpty()) UsernameCard()
                    PeopleSearch(search) { search = it }
                    // Out of the way while you're searching.
                    if (search.isEmpty()) {
                        FriendCodeCard({ contacts = true }) { entering = true }
                        ClinkEntry { Clinking.open = true }
                        // 1 friend a Host seal, 3 Ember and Saffron, 10 the Scoville finish.
                        InviteLadderCard()
                    }
                }
            }
        }
        FindFriends(contacts) { contacts = false; Store.scope.launch { Store.pullFriends() } }
        Alert(entering, { entering = false }, L("Add a friend by code"), L("Their code is their name and a number, like MAYA4821, on their profile in Chili. They get a request and say yes. They don't need yours."),
            listOf(DialogButton(L("Cancel"), ButtonKind.Cancel) { code = "" }, DialogButton(L("Send request")) {
                val c = code.trim(); code = ""
                // A username typed here finds them all the same. Codes are a name and four digits.
                if (!Regex("^[^@\\s]+[0-9]{4}$").matches(c) && Username.valid(Username.clean(c))) search = Username.clean(c) else if (c.isNotEmpty()) scope.launch { Store.acceptInvite(c) }
            })) { BoxField(code, { code = it }, "MAYA4821", caps = KeyboardCapitalization.Characters, correct = false) }
    }
}

// MARK: Your contacts

/** The phone scrambles every number and email in your contacts and asks the server which belong to people on Chili. Names never leave it. */
private class FindFriendsModel {
    enum class State { Idle, Explain, Denied, Loading, Failed, Ready }
    var state by mutableStateOf(State.Idle)
    var onChili by mutableStateOf(listOf<Pair<String, ContactMatch>>())
    var others by mutableStateOf(listOf<PhoneContact>())

    suspend fun look(c: Context) {
        if (state == State.Loading) return
        state = State.Loading
        val contacts = PhoneContacts.load(c, hashes = true)
        // The server takes 3,000 at a time, in the order of the list, up to three goes.
        val hashes = contacts.flatMap { it.hashes }.distinct().take(9000)
        val people = LinkedHashMap<String, ContactMatch>(); var answered = false
        for (part in hashes.chunked(3000)) {
            val r = try { Api.call<JsonElement>("POST", "/friends/match", buildJsonObject { putJsonArray("hashes") { part.forEach { add(it) } } }) } catch (e: CancellationException) { throw e } catch (_: Exception) { break }
            answered = true
            lossyList<ContactMatch>(r.field("people")).forEach { people.putIfAbsent(it.id, it) }
        }
        if (!answered && hashes.isNotEmpty()) { state = State.Failed; return }
        val byHash = HashMap<String, PhoneContact>(); contacts.asReversed().forEach { p -> p.hashes.forEach { byHash[it] = p } }
        val matched = HashSet<String>()
        onChili = people.values.map { m -> val who = m.emailHash?.let { byHash[it] }; if (who != null) { matched.add(who.id); who.name to m } else m.name to m }
        others = contacts.filter { it.id !in matched && it.phone != null }
        state = State.Ready
    }
    fun mark(id: String, s: String) { onChili = onChili.map { if (it.second.id == id) it.first to it.second.copy(status = s) else it } }
    suspend fun add(m: ContactMatch) {
        val before = onChili.firstOrNull { it.second.id == m.id }?.second?.status ?: return
        mark(m.id, "requested")
        val sent = Store.saving {
            val r = Api.call<JsonElement>("POST", if (Follows.on && before != "incoming") "/follow/${m.id}" else "/friends/${m.id}/request", buildJsonObject { })
            val s = r.str("status") ?: "requested"
            mark(m.id, s); if (s == "requested") Links.askForPush()
            Store.pullFriends()
        }
        // It didn't go through: don't claim it did (Retry on the toast sends it again).
        if (!sent) mark(m.id, before)
    }
}

@Composable
fun FindFriends(show: Boolean, onDismiss: () -> Unit) = Sheet(show, onDismiss) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val invite = rememberInvite()
    val model = remember { FindFriendsModel() }; val st = model.state
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        defaults(c).edit().putBoolean("contacts.asked", true).apply()
        if (ok) scope.launch { model.look(c) } else model.state = FindFriendsModel.State.Denied
    }
    LifecycleResumeEffect(Unit) {
        // Opened, or back from Settings with more access: look again.
        if (PhoneContacts.allowed(c)) { if (model.state == FindFriendsModel.State.Idle || model.state == FindFriendsModel.State.Denied || model.state == FindFriendsModel.State.Explain) scope.launch { model.look(c) } }
        else if (model.state == FindFriendsModel.State.Idle) model.state = FindFriendsModel.State.Explain
        onPauseOrDispose { }
    }
    var search by rememberSaveable { mutableStateOf("") }
    SheetBar(L("Find friends"), onDismiss)
    when (st) {
        FindFriendsModel.State.Explain -> Column(Modifier.fillMaxSize().padding(Theme.margin.dp), Arrangement.spacedBy(16.dp)) {
            Poster(L("Who's already on Chili?"))
            Text(L("Chili checks your contacts against people on Chili. Your phone scrambles each number and email before anything is sent, and names never leave your phone."), style = Typo.body, color = Ember.ink2)
            EmberButton(L("Find my friends"), icon = "person.2.fill") { ask.launch(PhoneContacts.permission) }
            PlainLink(L("Send your invite link instead")) { invite() }
        }
        FindFriendsModel.State.Denied -> Column(Modifier.fillMaxSize().padding(Theme.margin.dp), Arrangement.spacedBy(16.dp)) {
            Poster(L("Chili can't see your contacts."))
            Text(L("Turn on Contacts for Chili in Settings to find friends who are already here. Or send your invite link instead."), style = Typo.body, color = Ember.ink2)
            EmberButton(L("Open Settings"), icon = "gear") { openAppSettings(c) }
            PlainLink(L("Send your invite link")) { invite() }
        }
        FindFriendsModel.State.Failed -> Column(Modifier.fillMaxSize().padding(Theme.margin.dp), Arrangement.spacedBy(16.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Icon(sf("wifi.exclamationmark"), null, Modifier.size(38.dp), tint = Ember.ink2)
            Text(L("Couldn't reach Chili"), style = Typo.headline, color = Ember.ink)
            Text(L("Check your connection and try again."), style = Typo.secondary, color = Ember.ink2)
            PlainLink(L("Try again")) { model.state = FindFriendsModel.State.Idle; scope.launch { model.look(c) } }
        }
        FindFriendsModel.State.Idle, FindFriendsModel.State.Loading -> Column(Modifier.fillMaxSize(), Arrangement.spacedBy(16.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Spinner(); Text(L("Looking through your contacts…"), style = Typo.secondary, color = Ember.ink2)
        }
        FindFriendsModel.State.Ready -> {
            SearchField(search, { search = it }, L("Search contacts"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
            val on = model.onChili; val q = search.trim()
            val others = (if (q.isEmpty()) model.others else model.others.filter { it.name.contains(q, true) }).take(300)
            LazyColumn(Modifier.fillMaxWidth().weight(1f).imePadding(), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, top = 8.dp, bottom = 48.dp)) {
                item { Kicker(if (on.isEmpty()) L("On Chili") else L("On Chili, %lld", on.size)) }
                item { Column(Modifier.fillMaxWidth().background(Theme.card, corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
                    if (on.isEmpty()) { Quiet(L("None of your contacts are on Chili yet. Be the first: invite a few below."), Modifier.padding(vertical = 12.dp)); Hairline() }
                    if (on.size < 3) { Quiet(L("Friends show up here when the email they joined Chili with is in your contacts. If someone's missing, send them your link: one tap and you're friends."), Modifier.padding(vertical = 12.dp)); if (on.isNotEmpty()) Hairline() }
                    on.forEachIndexed { i, (name, m) -> key(m.id) { Lined(below = i < on.size - 1) {
                        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                            Avatar(m.friend, 40.dp)
                            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                                Text(name, style = Typo.headline, color = Ember.ink)
                                if (name != m.name) Text(L("%@ on Chili", m.name), style = Typo.secondary, color = Ember.ink2)
                            }
                            when (m.status) {
                                "friends", "following" -> Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Icon(sf("checkmark"), null, Modifier.size(16.dp), tint = Ember.ink2)
                                    Text(if (m.status == "friends") L("Friends") else L("Following"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                                }
                                "requested" -> RequestedButton(m.friend) { model.mark(m.id, "none") }
                                else -> EmberButton(if (m.status == "incoming") L("Accept") else if (Follows.on) L("Follow") else L("Add"), height = 40.dp, wide = false) { Store.scope.launch { model.add(m) } }
                            }
                        }
                    } } }
                } }
                item { Text(L("Found by phone number (for people who turned on \"Let friends find me by phone\") and email address. Not here? Send them your friend code."), Modifier.padding(horizontal = 16.dp, vertical = 8.dp), style = Typo.footnote, color = Ember.ink2) }
                if (model.others.isNotEmpty()) {
                    item { Kicker(L("Invite by text"), Modifier.padding(top = 24.dp)) }
                    if (others.isEmpty()) item { Quiet(L("No matches."), Modifier.padding(16.dp)) }
                    itemsIndexed(others, key = { _, p -> p.id }) { i, p ->
                        val r = Corner.card.dp; val shape = androidx.compose.foundation.shape.RoundedCornerShape(if (i == 0) r else 0.dp, if (i == 0) r else 0.dp, if (i == others.size - 1) r else 0.dp, if (i == others.size - 1) r else 0.dp)
                        Box(Modifier.background(Theme.card, shape).padding(horizontal = 16.dp)) { Lined(below = i < others.size - 1) {
                            Row(Modifier.fillMaxWidth().heightIn(min = 60.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                Text(p.name, Modifier.weight(1f), style = Typo.body, color = Ember.ink)
                                CreamButton(L("Invite"), height = 44.dp) { textInvite(c, p.phone ?: "") }
                            }
                        } }
                    }
                }
            }
        }
    }
}
@Composable internal fun Kicker(t: String, modifier: Modifier = Modifier) { Text(t, modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp).semantics { heading() }, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2) }
@Composable internal fun PlainLink(t: String, action: () -> Unit) { Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).pressable(feel = null, action = action), Alignment.Center) { Text(t, style = Typo.headline, color = Ember.link) } }
internal fun openAppSettings(c: Context) { runCatching { c.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", c.packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }

/** The phone's own Messages, filled in. */
fun textMessage(c: Context, phone: String, words: String) {
    runCatching { c.startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + Uri.encode(phone.filter { it.isDigit() || it == '+' }))).putExtra("sms_body", words).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}
private fun textInvite(c: Context, phone: String) = textMessage(c, phone, L("Add me on Chili, where I keep my best restaurants, cafés and bars. %@", Session.user?.inviteUrl ?: ""))

/** Pick one person from this phone's contacts, and one number of theirs. No Contacts permission needed. */
@Composable
fun rememberPhonePicker(onPick: (name: String, phone: String) -> Unit): () -> Unit {
    val c = LocalContext.current
    val go = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        val uri = r.data?.data ?: return@rememberLauncherForActivityResult
        runCatching {
            c.contentResolver.query(uri, arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER), null, null, null)?.use { q ->
                if (q.moveToFirst()) onPick((q.getString(0) ?: "").split(" ").first(), q.getString(1) ?: "")
            }
        }
    }
    return { runCatching { go.launch(Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)) } }
}
