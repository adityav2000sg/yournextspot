package com.adityavaidya.chili.app.log

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.money.SplitPerson
import com.adityavaidya.chili.core.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.io.File
import java.security.MessageDigest
import java.time.Instant

// MARK: - A half-filled form, kept (FormDraft.swift)
//
// Android closes Chili whenever it wants the memory, and a form with ten minutes of typing in it went with it. What's on the
// form is written down as it changes, on this phone only, and comes back when the same log is opened again. It goes when
// you save, when you discard it yourself, when you sign out, and after two weeks.
//
// It never becomes a visit on its own. A new log keeps the id it will be saved under, so one that was saved just as Chili
// closed is recognised and dropped. A draft is filed under the account that wrote it: nobody else signed in here gets it.

@Serializable
data class FormDraft(
    /** The account it belongs to. */
    val owner: String = "",
    @Serializable(with = InstantSerializer::class) val at: Instant = Instant.now(),
    /** What the visit will be saved as. */
    val visitID: String = "",
    /** Where it was, for a new one: Home offers it by name. */
    val place: Place? = null,
    val key: String? = null,
    /** The visit as it was when an edit started, and who's on the shared one with its bill: changed since, only what you
     *  touched comes back, and who came and the bill stay as they are now. */
    val base: Visit? = null,
    val shared: String = "",

    @Serializable(with = InstantSerializer::class) val visitDate: Instant = Instant.now(),
    val rating: Rating? = null,
    val rank: Int? = null,
    val compared: Boolean = false,
    val moment: String = "",
    val momentTouched: Boolean = false,
    val vibes: List<String> = emptyList(),
    val kind: Experience? = null,
    /** By question, so a change of kind can't put one answer under another's. */
    val answers: Map<String, String> = emptyMap(),
    val dishes: List<Dish> = emptyList(),
    /** Still in the field, not added yet. */
    val typing: String = "",
    val note: String = "",
    val photos: List<String> = emptyList(),
    val clips: List<String> = emptyList(),
    val keptPhotos: List<String> = emptyList(),
    val keptVideos: List<String> = emptyList(),

    val with: List<String> = emptyList(),
    val withIds: List<String> = emptyList(),
    val justMe: Boolean? = null,
    val left: List<String> = emptyList(),
    val shownIds: List<String> = emptyList(),
    val shownNames: List<String> = emptyList(),
    val linked: List<String> = emptyList(),
    val changingWho: Boolean = false,

    val costIsTable: Boolean = false,
    val tableSize: Int = 2,
    val costSymbol: String? = null,
    val receiptTable: String? = null,
    val splitMode: OutingBill.Mode = OutingBill.Mode.Even,
    val splitValues: Map<String, String> = emptyMap(),
    val splitTyped: List<String> = emptyList(),
    val gaveWay: List<String> = emptyList(),
    val splitWhole: Double? = null,
    val totalLeads: Boolean? = null,
    val splitNames: Map<String, String> = emptyMap(),
    val notInBill: List<Person> = emptyList(),
    val putIn: List<Person> = emptyList(),
    val openedBill: OutingBill? = null,
    val tableBill: OutingBill? = null,
    val tableCost: String? = null,
    val ownCost: String? = null,
    val shareShown: String? = null,
    val hadBill: Boolean = false,
) {
    @Serializable data class Dish(val name: String, val qty: Int = 1, val star: Boolean = false) {
        val item: OrderItem get() = OrderItem(name, qty, star)
        companion object { fun of(o: OrderItem) = Dish(o.name, o.qty, o.star) }
    }
    @Serializable data class Person(val id: String, val label: String, val stranger: Boolean = false) {
        val person: SplitPerson get() = SplitPerson(id, label, stranger)
        companion object { fun of(p: SplitPerson) = Person(p.id, p.label, p.stranger) }
    }

    companion object {
        /** Two copies of a visit are the same one, bill and people included. Kept to the whole second, as visits are. */
        fun same(a: Visit?, b: Visit?): Boolean {
            fun text(v: Visit?) = v?.let { Api.json.encodeToString(Visit.serializer(), it.copy(visitDate = Instant.ofEpochSecond(it.visitDate.epochSecond), loggedAt = null, justMe = if (it.justMe == true) true else null)) }
            return text(a) == text(b)
        }
        fun stamp(o: Outing?): String {
            if (o == null) return ""
            val bill = o.bill?.let { Api.json.encodeToString(OutingBill.serializer(), it) } ?: ""
            return (o.people.map { it.id }.sorted() + o.guestNames.sorted() + listOf(bill)).joinToString("|")
        }
    }
}

/** A new log that was never saved. */
data class HalfLog(val key: String, val place: Place, val date: Instant) {
    /** The day it was opened for, when a booking or an alert opened it. */
    val booked: Instant? get() {
        if (key == "new|" + place.id) return null
        return runCatching { java.time.LocalDate.parse(key.takeLast(10)).atTime(12, 0).atZone(java.time.ZoneId.systemDefault()).toInstant() }.getOrNull()
    }
}

object FormDrafts {
    private const val keep = 14 * 86_400L
    /** Saved or thrown away since Chili opened: not given back, even before the file has gone. */
    private val spent = HashSet<String>()

    /** The demo keeps none (its visits come back at every opening), unless a picture asks for them. */
    val on: Boolean get() = !AppConfig.demo || demo
    private var demo = false
    private val owner: String get() = if (AppConfig.demo) "demo" else Store.owner ?: Session.user?.id ?: "nobody"

    private val root: File get() = File(ChiliApp.instance.filesDir, "drafts").apply { mkdirs() }
    private fun file(key: String, who: String? = null): File {
        val hash = MessageDigest.getInstance("SHA-256").digest(((who ?: owner) + "|" + key).toByteArray()).joinToString("") { "%02x".format(it) }
        return File(root, "$hash.json")
    }
    private fun read(f: File): FormDraft? = runCatching { Api.json.decodeFromString(FormDraft.serializer(), f.readText()) }.getOrNull()

    // Visits with something added that was never saved, and new ones left half done, for Home to say so (UnfinishedVisits).
    private var readFor: String? = null
    private var ids by mutableStateOf<Set<String>>(emptySet())
    private var new by mutableStateOf<List<HalfLog>>(emptyList())
    /** Read from the files once for each person, and kept up as they change. */
    private fun look() {
        val me = owner
        if (readFor == me) return
        readFor = me
        val now = Instant.now().epochSecond
        val mine = (root.listFiles() ?: emptyArray()).filter { it.extension == "json" }.mapNotNull(::read).filter { it.owner == me && now - it.at.epochSecond < keep }
        ids = mine.mapNotNull { it.base?.id }.filter { "edit|$it" !in spent }.toSet()
        val kept = Store.visits.map { it.id }.toSet()
        new = mine.sortedByDescending { it.at }.mapNotNull { d ->
            val p = d.place; val k = d.key
            if (p == null || k == null || k in spent || d.visitID in kept) null else HalfLog(k, p, d.visitDate)
        }
    }
    /** The visits whose form was left with something on it. */
    val unfinished: Set<String> get() { if (!on) return emptySet(); look(); return ids }
    val halfLogs: List<HalfLog> get() { if (!on) return emptyList(); look(); return new }
    private fun note(key: String, d: FormDraft?) {
        look()
        if (key.startsWith("new|")) {
            val h = d?.place?.let { HalfLog(key, it, d.visitDate) }
            // The same place on the same day: nothing on Home changes while they type.
            if (new.firstOrNull { it.key == key } != h) new = listOfNotNull(h) + new.filter { it.key != key }
        }
        if (key.startsWith("edit|")) { val id = key.removePrefix("edit|"); ids = if (d != null) ids + id else ids - id }
    }
    /** Pictures only: one visit with something added, and one new log left half done. */
    fun seedDemo() {
        if (!AppConfig.demo) return
        demo = true; readFor = null
        Store.visits.firstOrNull()?.let { v -> save(FormDraft(visitID = v.id, base = v, visitDate = v.visitDate, rating = v.rating, moment = v.moment, note = "The corner table."), "edit|" + v.id) }
        Store.wantToGo.firstOrNull()?.let { p -> save(FormDraft(visitID = "demo-half", place = p, rating = Rating.Obsessed, visitDate = Instant.now().minusSeconds(86_400), moment = "Dinner", typing = "Burrata"), "new|" + p.id) }
    }

    fun load(key: String): FormDraft? {
        if (!on || key in spent) return null
        val f = file(key)
        val d = read(f) ?: return null
        if (d.owner != owner) return null
        if (Instant.now().epochSecond - d.at.epochSecond >= keep) { drop(f, d); note(key, null); return null }
        return d
    }

    fun save(d: FormDraft, key: String) {
        if (!on) return
        spent.remove(key)
        val text = runCatching { Api.json.encodeToString(FormDraft.serializer(), d.copy(owner = owner, at = Instant.now(), key = key)) }.getOrNull() ?: return
        val f = file(key)
        val tmp = File(root, f.name + ".tmp")
        runCatching { tmp.writeText(text); tmp.renameTo(f) }
        note(key, d)
    }

    fun exists(key: String): Boolean = on && key !in spent && file(key).exists()

    /** Saved, or thrown away. After a save the file goes a moment later: closed before the visit itself was written, the
     *  form can still come back. */
    fun finish(key: String, saved: Boolean) {
        if (!on) return
        val f = file(key)
        spent += key
        note(key, null)
        if (!f.exists()) return
        if (!saved) { drop(f, read(f)); return }
        Store.scope.launch {
            delay(2000)
            // Opened and changed again meanwhile: that's a new draft, in the same file.
            if (key in spent) drop(f, read(f))
        }
    }

    /** Its photos and clips go with it, unless a visit has them. */
    private fun drop(f: File, d: FormDraft?) {
        f.delete()
        if (d == null) return
        val photos = Store.visits.flatMap { it.photoFiles }.toSet(); val clips = Store.visits.flatMap { it.videoFiles }.toSet()
        Photos.delete(d.photos.filter { it !in photos })
        Videos.delete(d.clips.filter { it !in clips })
    }

    /** Signed out: the drafts stay for that person (each is under its owner's name, and only they get it back), for two weeks at
     *  most. With nobody to keep them for, an account that was deleted, they all go. */
    fun reset(keepFor: String? = null) {
        readFor = null   // read again for whoever signs in
        if (keepFor != null) {
            for (k in spent) file(k, keepFor).let { drop(it, read(it)) }
            spent.clear()
            return
        }
        spent.clear()
        root.listFiles()?.forEach { if (it.extension == "json") drop(it, read(it)) else it.delete() }
    }

    /** Two weeks old and never opened again. */
    fun tidy() {
        if (!on) return
        val now = Instant.now().epochSecond
        root.listFiles()?.filter { it.extension == "json" }?.forEach { f -> read(f)?.let { if (now - it.at.epochSecond >= keep) drop(f, it) } }
    }
}
