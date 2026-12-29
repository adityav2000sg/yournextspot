package com.adityavaidya.chili.data

import android.content.Context
import com.adityavaidya.chili.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

class ApiException(message: String, val status: Int = 0) : Exception(message)

val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true; coerceInputValues = true }

/** The session token, in the app's private storage (never backed up, see backup rules). */
class Session(context: Context) {
    private val prefs = context.getSharedPreferences("chili.session", Context.MODE_PRIVATE)
    var token: String?
        get() = prefs.getString("token", null)
        set(v) { prefs.edit().apply { if (v == null) remove("token") else putString("token", v) }.apply() }
}

@Serializable private data class ServerError(val error: String? = null)

/** Chili's server: the same /api/native routes the iPhone app uses, with a bearer token. */
class Api(private val session: Session) {
    val base = BuildConfig.API_BASE
    val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .addInterceptor { chain ->
            val b = chain.request().newBuilder().header("Accept", "application/json").header("X-Chili-Platform", "android")
            val t = session.token
            if (t != null && chain.request().url.host == base.toHttpUrl().host) b.header("Authorization", "Bearer $t")
            chain.proceed(b.build())
        }
        .build()

    var onSignedOut: (() -> Unit)? = null

    suspend fun <T> call(method: String, path: String, body: String? = null, query: Map<String, String> = emptyMap(), out: KSerializer<T>?): T? =
        withContext(Dispatchers.IO) {
            val url = "$base/api/native$path".toHttpUrl().newBuilder().apply { query.forEach { (k, v) -> addQueryParameter(k, v) } }.build()
            val rb = body?.toRequestBody("application/json".toMediaType()) ?: if (method == "GET" || method == "DELETE") null else "{}".toRequestBody("application/json".toMediaType())
            val req = Request.Builder().url(url).method(method, rb).build()
            val resp = try { http.newCall(req).execute() } catch (e: IOException) {
                throw ApiException("You're offline. Check your connection and try again.")
            }
            resp.use { r ->
                val text = r.body.string()
                if (r.code == 401 && session.token != null && !path.startsWith("/auth")) {
                    session.token = null
                    onSignedOut?.invoke()
                    throw ApiException("You've been signed out. Sign in again.", 401)
                }
                if (!r.isSuccessful) {
                    val msg = runCatching { json.decodeFromString<ServerError>(text).error }.getOrNull()
                    throw ApiException(msg ?: if (r.code >= 500) "Chili's servers are having a moment. Try again shortly." else "That didn't work. Try again.", r.code)
                }
                if (out == null || text.isBlank()) null else json.decodeFromString(out, text)
            }
        }

    suspend inline fun <reified T> get(path: String, query: Map<String, String> = emptyMap()): T =
        call("GET", path, null, query, serializer<T>())!!

    suspend inline fun <reified B, reified T> send(method: String, path: String, body: B): T =
        call(method, path, json.encodeToString(serializer<B>(), body), emptyMap(), serializer<T>())!!

    suspend fun sendNoReply(method: String, path: String, body: String? = null) {
        call<Unit>(method, path, body, emptyMap(), null)
    }
}
