package com.adityavaidya.chili.app.friends

import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Page
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Test builds only: `--ez demo true --es tab friends --es open <name>` opens one screen with sample data, for screenshots. */
object DemoOpen {
    /** What other parts of the friends side can open (chats, money). */
    val more = HashMap<String, () -> Unit>()
    fun go(name: String) { Store.scope.launch {
        delay(1500); OutingStore.load(); TabStore.load(); delay(300)
        val f = Store.friends; val push = { p: Page -> AppRouter.open(p) }; val r = AppRouter
        when (name) {
            "friend" -> f.firstOrNull()?.let { push(Route.Person(it)) }; "friendsoon" -> f.firstOrNull { it.id == "f-arjun" }?.let { push(Route.Person(it)) }
            "bothbeen" -> f.firstOrNull { it.id == "f-priya" }?.let { push(BothBeenPage(it, FriendProfiles.summary(it).bothBeen)) }
            "activity" -> push(ActivityPage); "requests" -> push(RequestsPage); "feed" -> push(FriendFeedPage); "all" -> push(AllFriendsPage)
            "followers" -> push(Route.Follows(null, true)); "crew" -> push(Route.Crew("demo-crew"))
            "visit" -> Store.friendVisits.firstOrNull()?.let { push(Route.TheirVisit(it)) }
            "together" -> Store.friendVisits.firstOrNull()?.let { push(Route.TheirVisit(it.copy(outingId = "demo-outing"))) }
            "outing" -> r.openOuting = "demo-invite"; "outingbill" -> { OutingStore.inviteBill = true; r.openOuting = "demo-invite" }
            "tab" -> push(Route.Tab); "tabperson" -> TabStore.people.firstOrNull()?.let { push(com.adityavaidya.chili.app.money.TabPersonPage(it.key)) }
            "chat", "chatplan", "chatafter", "chattyping" -> { if (name != "chat") { Chats.demoFlags.add(name.removePrefix("chat")); Chats.demoAgain() }; f.firstOrNull { it.id == "f-priya" }?.let { push(Route.Chat(it)) } }
            "crewchat", "crewdoor" -> { if (name == "crewdoor") { Chats.demoFlags.add("door"); Chats.demoAgain() }; push(Route.Chat(crewFriend("demo-crew", "Thursday dinner lot"))) }
            "chats", "chatsold", "chatold" -> { if (name != "chats") { Chats.demoFlags.add("old"); Chats.demoAgain() }; if (name == "chatold") f.firstOrNull { it.id == "f-mei" }?.let { push(Route.Chat(it)) } else push(com.adityavaidya.chili.app.chats.ChatsPage) }
            "chatempty" -> f.firstOrNull { it.id == "f-arjun" }?.let { push(Route.Chat(it)) }
            "crewask" -> InviteWaiting.save(InviteAsk("DEMO", null, "demodemodemodemo")); "invite" -> InviteWaiting.save(InviteAsk("PRIYA1"))
            "money" -> push(com.adityavaidya.chili.app.money.MoneyPage)
            "sharein", "shareone" -> com.adityavaidya.chili.app.chats.ShareIn.seedDemo(name == "shareone")
            "send" -> com.adityavaidya.chili.app.chats.ChatStage.sending = Store.visits.firstOrNull()?.place
            "clink", "clinkhere" -> { Clinking.hold = name == "clinkhere"; Clinking.open = true }
            "plan" -> f.firstOrNull { it.id == "f-arjun" }?.let { Chats.plan(Store.wantToGo.first(), it) }
            "waiting" -> { WaitingInbox.seedDemo(9); com.adityavaidya.chili.app.outings.WaitingPage.up = true }
            "half" -> com.adityavaidya.chili.app.log.FormDrafts.seedDemo()
            "halfall" -> { com.adityavaidya.chili.app.log.FormDrafts.seedDemo(); WaitingInbox.seedDemo(9); com.adityavaidya.chili.app.outings.WaitingPage.up = true }
            "halfopen" -> { com.adityavaidya.chili.app.log.FormDrafts.seedDemo(); com.adityavaidya.chili.app.log.FormDrafts.halfLogs.firstOrNull()?.let { AppRouter.fullCard = AppRouter.FullCard(place = it.place, date = it.booked) } }
            "pending" -> WaitingInbox.seedDemo(5)
            "askmatches" -> { Social.demoMatch(); Social.demoAsk = true }; "add" -> AddFriends.open = true
            else -> more[name]?.invoke()
        }
    } }
}
