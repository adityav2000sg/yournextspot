package com.adityavaidya.chili.core

import android.content.Context
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.serializer
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

/*
 * The server, as the iPhone talks to it (API.swift): the same /api/native routes, the same bearer token, the same rules for
 * what counts as saved. Anything that isn't our server answering counts as offline: no connection, a timeout, a failed
 * secure connection, or a hotel or airport wifi page that grabbed the request.
 */

object AppConfig {
    /** The Railway API origin. */
    val apiBase: String get() = BuildConfig.API_BASE
    /** Demo mode: sample data, no network. Used for screenshots (launched with --ez demo true). */
    @Volatile var demo: Boolean = false
}

/** Where the sign-in lives: the app's private storage, never backed up (see backup rules). Same file as build 120. */
object Keychain {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.session", Context.MODE_PRIVATE)
    fun set(value: String?, key: String) { prefs.edit().apply { if (value == null) remove(key) else putString(key, value) }.apply() }
    fun get(key: String): String? = prefs.getString(key, null)
}

sealed class ApiError(message: String) : Exception(message) {
    object Offline : ApiError("offline")
    object Unauthorized : ApiError("unauthorized")
    class Server(val said: String) : ApiError(said)
    object Decoding : ApiError("decoding")

    /** Trying the same thing again might work: no connection, the server busy, or an answer we couldn't read. */
    val retryable: Boolean get() = when (this) {
        Offline, Decoding -> true
        is Server -> said == BUSY
        Unauthorized -> false
    }
    /** What the person reads, in the app's language. */
    val text: String get() = when (this) {
        Offline -> L("You're offline. We'll sync when you're back.")
        Unauthorized -> L("You've been signed out. Sign in again to keep syncing.")
        // The server writes its refusals in English: here in the phone's language, for the ones we have.
        is Server -> L(said)
        Decoding -> L("Something went wrong on our side. Try again in a moment.")
    }

    companion object {
        /** What a 5xx says: worth trying again, unlike a refusal with the server's own reason. Kept in English: `text` translates. */
        const val BUSY = "Chili's servers are having a moment. Try again shortly."
    }
}

@Serializable private data class ServerFailure(val error: String? = null)

object Api {
    val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true; coerceInputValues = true; isLenient = true }

    val token: String? get() = Keychain.get("token")

    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder().connectTimeout(20, TimeUnit.SECONDS).readTimeout(20, TimeUnit.SECONDS).followRedirects(false).build()
    }
    /** What our server says when a sign-in no longer counts (requireAuth in server/src/lib/auth.ts, and a deleted account). */
    private val signedOutAnswers = setOf("Signed out.", "Not signed in.", "Account not found.")

    /** Any body, written the way the server reads it. */
    inline fun <reified B> body(b: B): JsonElement = json.encodeToJsonElement(b)

    /** A call whose answer is read as T. A 2xx that isn't T is `Decoding`; anything else is `Server` with its reason. */
    suspend fun <T> call(method: String, path: String, out: KSerializer<T>, body: JsonElement? = null,
                         query: Map<String, String> = emptyMap(), timeoutSeconds: Long = 20): T {
        val (text, status) = raw(method, path, body, query, timeoutSeconds)
        if (status !in 200..299) {
            val msg = runCatching { json.decodeFromString<ServerFailure>(text).error }.getOrNull()
            throw ApiError.Server(if (status >= 500) ApiError.BUSY else (msg ?: "That didn't work. Try again."))
        }
        return try { json.decodeFromString(out, text.ifBlank { "{}" }) } catch (e: Exception) { throw ApiError.Decoding }
    }
    suspend inline fun <reified T> call(method: String, path: String, body: JsonElement? = null,
                                        query: Map<String, String> = emptyMap(), timeoutSeconds: Long = 20): T =
        call(method, path, serializer<T>(), body, query, timeoutSeconds)

    /** A call whose answer doesn't matter, only that it landed. */
    suspend fun empty(method: String, path: String, body: JsonElement? = null) {
        val (text, status) = raw(method, path, body, emptyMap(), 20)
        if (status !in 200..299) {
            val msg = runCatching { json.decodeFromString<ServerFailure>(text).error }.getOrNull()
            throw ApiError.Server(if (status >= 500) ApiError.BUSY else (msg ?: "That didn't work. Try again."))
        }
    }

    /**
     * For the sync queue: the status code, so it can tell "try again later" (5xx, 429) from "the server won't take this"
     * (4xx). Throws only when our server didn't answer at all, or for a 401.
     */
    suspend fun send(method: String, path: String, body: JsonElement? = null): Int = sendReading(method, path, body).first

    /** `send`, with what the server said back. */
    suspend fun sendReading(method: String, path: String, body: JsonElement? = null, query: Map<String, String> = emptyMap()): Pair<Int, String> {
        val (text, status) = raw(method, path, body, query, 20)
        // A success that isn't JSON from us isn't a save (a 204 has no body at all).
        if (status in 200..299 && text.isNotBlank() && runCatching { json.parseToJsonElement(text) }.isFailure) throw ApiError.Offline
        return status to text
    }

    /** Raw bytes from an authorised GET, e.g. a profile photo. */
    suspend fun data(path: String, query: Map<String, String> = emptyMap()): ByteArray = withContext(Dispatchers.IO) {
        val url = (AppConfig.apiBase + "/api/native" + path).toHttpUrl().newBuilder().apply { query.forEach { (k, v) -> addQueryParameter(k, v) } }.build()
        val req = Request.Builder().url(url).apply { token?.let { header("Authorization", "Bearer $it") } }.build()
        val r = try { client.newCall(req).execute() } catch (e: IOException) { throw ApiError.Offline }
        r.use { if (it.code != 200) throw ApiError.Server("Not found"); it.body.bytes() }
    }

    private suspend fun raw(method: String, path: String, body: JsonElement?, query: Map<String, String>, timeoutSeconds: Long): Pair<String, Int> {
        val sent = token
        val result = withContext(Dispatchers.IO) {
            val base = AppConfig.apiBase.toHttpUrl()
            val url = (AppConfig.apiBase + "/api/native" + path).toHttpUrl().newBuilder().apply { query.forEach { (k, v) -> addQueryParameter(k, v) } }.build()
            val rb = body?.let { json.encodeToString(JsonElement.serializer(), it).toRequestBody("application/json".toMediaType()) }
                ?: if (method == "GET" || method == "DELETE" || method == "HEAD") null else "".toRequestBody(null)
            val req = Request.Builder().url(url).method(method, rb)
                .header("Accept", "application/json")
                .header("Accept-Language", L10n.language)
                .header("X-Chili-Platform", "android")
                .apply {
                    if (sent != null) header("Authorization", "Bearer $sent")
                    // Whether chats and crew links are open where this phone is.
                    if (path.startsWith("/chats") || path.startsWith("/crew")) Links.chatHeaders().forEach { (k, v) -> header(k, v) }
                }.build()
            val c = if (timeoutSeconds == 20L) client else client.newBuilder().readTimeout(timeoutSeconds, TimeUnit.SECONDS).callTimeout(timeoutSeconds, TimeUnit.SECONDS).build()
            val r = try { c.newCall(req).execute() } catch (e: IOException) { throw ApiError.Offline }
            r.use { resp ->
                // Our server, and nobody pretending to be it.
                if (resp.request.url.host != base.host || resp.isRedirect) throw ApiError.Offline
                val text = try { resp.body.string() } catch (e: IOException) { throw ApiError.Offline }
                text to resp.code
            }
        }
        if (result.second == 401) {
            val said = runCatching { json.decodeFromString<ServerFailure>(result.first).error }.getOrNull()
            // A wrong code or a sign-in that couldn't be checked is a 401 too, with its own words: you're still signed in.
            if (said != null && said !in signedOutAnswers) throw ApiError.Server(said)
            if (sent != null) withContext(Dispatchers.Main) { Session.signedOutByServer(sent) }
            throw ApiError.Unauthorized
        }
        return result
    }
}

/** A list read one item at a time: one this build can't read is left out, not the whole list (Lossy in Swift). */
fun <T> lossyList(element: JsonElement?, s: KSerializer<T>): List<T> {
    val arr = (element as? JsonArray) ?: return emptyList()
    return arr.mapNotNull { runCatching { Api.json.decodeFromJsonElement(s, it) }.getOrNull() }
}
inline fun <reified T> lossyList(element: JsonElement?): List<T> = lossyList(element, serializer<T>())
/** One field of an answer, read on its own. */
fun JsonElement.field(name: String): JsonElement? = runCatching { jsonObject[name] }.getOrNull()
@Suppress("unused") private fun keepImports(e: JsonElement) = e.jsonArray
