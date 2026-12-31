package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.asRequestBody
import java.io.File
import java.time.Instant
import java.util.UUID
import java.util.concurrent.TimeUnit

/**
 * PhotoSync.swift: backs visit photos up to the account (Cloudflare R2 via our server) and brings them back on a new phone.
 * Local files stay the source of truth for display; this only mirrors them.
 * - Upload: any photo file on a visit that has no cloud id yet.
 * - Delete: cloud ids queued when a photo file is removed.
 * - Download: cloud photos this phone doesn't have yet (new phone, reinstall).
 */
object PhotoSync {
    /** Clips bigger than this stay on the phone (Videos.maxBytes). */
    const val VIDEO_MAX_BYTES = 60L * 1024 * 1024

    @Serializable
    private data class State(
        val cloudID: Map<String, String> = emptyMap(),   // local file name → cloud photo id
        val deletes: List<String> = emptyList(),         // cloud ids to remove
        val leaving: List<String>? = null,               // local files taken off a visit, until Undo has passed
    )
    private var state = State()
    private var running = false
    private var again = false
    /** The server answers 503 until the storage keys are set; stay quiet until then. */
    private var switchedOff = false
    private val file get() = File(ChiliApp.instance.filesDir, "photo-cloud.json")
    private val http by lazy { OkHttpClient.Builder().writeTimeout(300, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS).build() }

    fun start() {
        state = runCatching { Api.json.decodeFromString(State.serializer(), file.readText()) }.getOrDefault(State())
        Links.photoSyncRun = { run(it) }
        Links.photoSyncLeave = { leave(it) }
        Links.photoSyncUnsent = { unsent }
        com.adityavaidya.chili.app.passport.GuideStore.photoId = { id(it) }
        com.adityavaidya.chili.app.passport.GuideStore.photoFile = { file(it) }
        // A photo or clip that lost its connection on the way up goes again while Chili is open.
        Connectivity.onBack { retryIfDue() }
    }

    /** A backed-up photo's id on the account, and back again. Null until it's up there. */
    fun id(file: String): String? = state.cloudID[file]
    fun file(id: String): String? = state.cloudID.entries.firstOrNull { it.value == id }?.key

    private fun videoSize(name: String) = File(Videos.root, name).length()

    /** A photo or clip on a visit that hasn't gone up yet. One too big to go up doesn't count. */
    val unsent: Boolean get() = Store.visits.any { v ->
        v.photoFiles.any { state.cloudID[it] == null && Photos.has(it) } || v.videoFiles.any { state.cloudID[it] == null && videoSize(it) in 1..VIDEO_MAX_BYTES }
    }

    private fun persist() { runCatching { val tmp = File(file.path + ".tmp"); tmp.writeText(Api.json.encodeToString(State.serializer(), state)); tmp.renameTo(file) } }

    /** After account deletion: the server has already removed everything. */
    fun reset() { state = State(); file.delete() }

    private var settling: Job? = null
    /** Taken off a visit by a change that can be undone, or by the Undo itself. The files go once Undo has passed, and only if no visit shows them again. */
    fun leave(files: List<String>) {
        if (files.isEmpty()) return
        state = state.copy(leaving = (state.leaving ?: emptyList()) + files)
        persist()
        settling?.cancel()
        settling = Store.scope.launch {
            do { delay(8000) } while (Store.undoOffer != null)
            settling = null
            settle()
            run()
        }
    }
    private fun settle() {
        val files = state.leaving
        if (settling != null || Store.loadBlocked || files.isNullOrEmpty()) return
        state = state.copy(leaving = null)
        val shown = Store.visits.flatMap { it.photoFiles + it.videoFiles }.toSet()
        val gone = files.filter { it !in shown }
        Photos.delete(gone.filter { !it.endsWith(".mp4") })
        Videos.delete(gone.filter { it.endsWith(".mp4") })
        forget(gone)
        persist()
    }

    /** Called when photo files are removed locally (edited out, or the visit deleted). */
    fun forget(files: List<String>) {
        val ids = files.mapNotNull { state.cloudID[it] }
        if (ids.isEmpty()) return
        state = state.copy(cloudID = state.cloudID - files.toSet(), deletes = state.deletes + ids)
        persist()
    }

    private var retryAt: Instant? = null
    private var retryWait = 30L
    private var retryDownload = false
    suspend fun retryIfDue() { val at = retryAt ?: return; if (at <= Instant.now() && !running) run(retryDownload) }

    /** Push new photos and pending deletes; with `download`, also fetch photos this phone is missing. */
    suspend fun run(download: Boolean = false) {
        if (AppConfig.demo || Api.token == null || (switchedOff && !download)) return
        if (Store.loadBlocked) return
        if (running) { again = true; return }
        running = true
        switchedOff = false
        retryAt = null
        try {
            settle()
            pushDeletes()
            pushUploads()
            if (download) pullMissing()
        } catch (e: CancellationException) { throw e
        } catch (e: ApiError.Server) {
            if (e.said.contains("switched on")) switchedOff = true
        } catch (e: ApiError) {
            if (e == ApiError.Offline) {
                // Longer each time, so a clip that can't get through on weak signal doesn't use up somebody's data.
                retryAt = Instant.now().plusSeconds(retryWait); retryWait = minOf(retryWait * 2, 900); retryDownload = download
            }
        } catch (_: Exception) {
        } finally { running = false; persist() }
        if (retryAt == null) retryWait = 30
        if (again) { again = false; run() }
    }

    private suspend fun pushDeletes() {
        while (true) {
            val id = state.deletes.firstOrNull() ?: return
            val status = Api.send("DELETE", "/photos/$id")
            // Busy or down: try again next run. Anything else is finished with, so one stuck delete can't hold up every backup after it.
            if (status >= 500 || status == 429 || status == 408) throw ApiError.Offline
            state = state.copy(deletes = state.deletes.drop(1))
            persist()
        }
    }

    private suspend fun pushUploads() {
        // A visit the server doesn't have yet can't take photos; they go up once it does.
        for (visit in Store.visits.filter { !Store.onItsWay(it.id) }) {
            visit.photoFiles.forEachIndexed { position, name ->
                if (state.cloudID[name] != null || !Photos.has(name)) return@forEachIndexed
                val id = try { upload(Photos.file(name), visit.id, position, "image/jpeg") } catch (e: ApiError.Server) { if (e.said.contains("switched on")) throw e; return@forEachIndexed }
                record(name, id) { v -> name in v.photoFiles }
            }
            // Clips go up the same way, after the photos, as MP4.
            visit.videoFiles.forEachIndexed { i, name ->
                if (state.cloudID[name] != null) return@forEachIndexed
                val f = File(Videos.root, name)
                if (!f.exists() || f.length() > VIDEO_MAX_BYTES) return@forEachIndexed
                val id = try { upload(f, visit.id, visit.photoFiles.size + i, "video/mp4") } catch (e: ApiError.Server) { if (e.said.contains("switched on")) throw e; return@forEachIndexed }
                record(name, id) { v -> name in v.videoFiles }
            }
        }
    }
    /** The file may have been removed while it was uploading. */
    private fun record(name: String, id: String, has: (Visit) -> Boolean) {
        state = if (Store.visits.any(has)) state.copy(cloudID = state.cloudID + (name to id)) else state.copy(deletes = state.deletes + id)
        persist()
    }

    @Serializable private data class StartPhoto(val id: String)
    @Serializable private data class StartUpload(val url: String, val headers: Map<String, String> = emptyMap())
    @Serializable private data class Start(val photo: StartPhoto, val upload: StartUpload)

    private suspend fun upload(f: File, visit: String, position: Int, contentType: String): String {
        val body = buildJsonObject { put("contentType", contentType); put("bytes", f.length()); put("position", position) }
        val start = Api.call<Start>("POST", "/visits/$visit/photos", body)
        val ok = withContext(Dispatchers.IO) {
            val req = Request.Builder().url(start.upload.url).put(f.asRequestBody(contentType.toMediaType())).apply { start.upload.headers.forEach { (k, v) -> header(k, v) } }.build()
            runCatching { http.newCall(req).execute().use { it.isSuccessful } }.getOrDefault(false)
        }
        if (!ok) throw ApiError.Offline
        Api.send("POST", "/photos/${start.photo.id}/done")
        return start.photo.id
    }

    @Serializable private data class Remote(val id: String, val clientKey: String, val position: Int, val url: String, val kind: String? = null, val contentType: String? = null)
    @Serializable private data class Remotes(val photos: List<Remote>)

    private suspend fun pullMissing() {
        val r = Api.call<Remotes>("GET", "/photos")
        val known = state.cloudID.entries.associate { it.value to it.key }
        val shown = Store.visits.flatMap { it.photoFiles + it.videoFiles }.toSet()
        val visitIDs = Store.visits.map { it.id }.toSet()
        val fetched = HashMap<String, MutableList<Pair<Int, String>>>(); val clips = HashMap<String, MutableList<Pair<Int, String>>>()
        for (p in r.photos) {
            if (p.clientKey !in visitIDs || p.id in state.deletes) continue
            val isVideo = p.kind == "video" || (p.contentType ?: "").startsWith("video")
            val name0 = known[p.id]
            if (name0 != null) {
                if (state.leaving?.contains(name0) == true) continue
                if (name0 in shown) continue
                // Still on this phone, but its visit lost track of it: put back.
                if (if (isVideo) videoSize(name0) > 0 else Photos.has(name0)) {
                    (if (isVideo) clips else fetched).getOrPut(p.clientKey) { mutableListOf() }.add(p.position to name0)
                    continue
                }
                state = state.copy(cloudID = state.cloudID - name0)
            }
            val name = withContext(Dispatchers.IO) {
                runCatching {
                    http.newCall(Request.Builder().url(p.url).build()).execute().use { resp ->
                        if (resp.code != 200) return@use null
                        val n = UUID.randomUUID().toString() + if (isVideo) ".mp4" else ".jpg"
                        val out = if (isVideo) File(Videos.root, n) else Photos.file(n)
                        resp.body?.byteStream()?.use { input -> out.outputStream().use { input.copyTo(it) } } ?: return@use null
                        n
                    }
                }.getOrNull()
            } ?: continue
            state = state.copy(cloudID = state.cloudID + (name to p.id))
            (if (isVideo) clips else fetched).getOrPut(p.clientKey) { mutableListOf() }.add(p.position to name)
        }
        if (fetched.isNotEmpty()) Store.attachPhotos(fetched.mapValues { e -> e.value.sortedBy { it.first }.map { it.second } })
        if (clips.isNotEmpty()) Store.attachVideos(clips.mapValues { e -> e.value.sortedBy { it.first }.map { it.second } })
    }
}
