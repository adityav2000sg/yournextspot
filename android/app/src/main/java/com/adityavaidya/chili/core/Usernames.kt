package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.security.MessageDigest

/*
 * Usernames (PeopleSearch.swift): optional, picked once and for good. Only people who've picked one can be found by typing
 * it or their name (GET /people/search); everyone else is still added by code, link or contacts.
 */
object Username {
    /** As it's kept: lower case, no @, no spaces. */
    fun clean(s: String) = s.lowercase().filter { !it.isWhitespace() && it != '@' }.take(20)
    private val shape = Regex("^[a-z0-9_.]{3,20}$")
    fun valid(s: String) = shape.matches(s)
}

/** Why a username didn't go through, in your language. */
sealed class UsernameAnswer {
    data object Fine : UsernameAnswer(); data object Taken : UsernameAnswer(); data object Refused : UsernameAnswer(); data object Locked : UsernameAnswer()
    data class Failed(val why: String) : UsernameAnswer()
    val problem: String? get() = when (this) {
        Fine -> null
        Taken -> L("That one's taken. Try another.")
        Refused -> L("That one can't be used. Try another.")
        Locked -> L("You already have a username, and it's yours for good.")
        is Failed -> why
    }
}

internal val Exception.says: String get() = (this as? ApiError)?.text ?: ApiError.Decoding.text

/** Can you have this one? Asked before the confirm. `asking`: yours is set, and this is the one you'd like instead. */
suspend fun Session.checkUsername(name: String, asking: Boolean = false): UsernameAnswer = try {
    val r = Api.call<JsonElement>("GET", "/username/check", query = if (asking) mapOf("u" to name, "ask" to "1") else mapOf("u" to name))
    when {
        r.field("ok")?.toString() == "true" -> UsernameAnswer.Fine
        r.str("code") == "usernameLocked" -> { refresh(); UsernameAnswer.Locked }
        r.str("error")?.contains("taken") == true -> UsernameAnswer.Taken
        else -> UsernameAnswer.Refused
    }
} catch (e: CancellationException) { throw e } catch (e: Exception) { UsernameAnswer.Failed(e.says) }

/** Saves your username, once and for good. Sending the same one again is harmless, so a lost answer can be retried. */
suspend fun Session.setUsername(name: String): UsernameAnswer = try {
    // `confirmUsername` is what locks it: they were told it's for good and said yes.
    val (status, text) = Api.sendReading("PATCH", "/me", buildJsonObject { put("username", name); put("confirmUsername", true) })
    val body = runCatching { Api.json.parseToJsonElement(text) }.getOrNull()
    when (status) {
        in 200..299 -> {
            val u = body?.field("user")?.let { runCatching { Api.json.decodeFromJsonElement(MeUser.serializer(), it) }.getOrNull() }
            if (u?.username != name) UsernameAnswer.Failed(ApiError.Decoding.text) else { save(u); UsernameAnswer.Fine }
        }
        // Set already, maybe on another phone: show the one you have.
        409 -> if (body?.str("code") == "usernameLocked") { refresh(); UsernameAnswer.Locked } else UsernameAnswer.Taken
        400, 422 -> UsernameAnswer.Refused
        else -> UsernameAnswer.Failed(L(ApiError.BUSY))
    }
} catch (e: CancellationException) { throw e } catch (e: Exception) { UsernameAnswer.Failed(e.says) }

/** Phone numbers in a form every phone agrees on (E.164: +6591234567), and their hashes (PhoneVerify.swift). */
object PhoneNumbers {
    /** Every country's calling code, so nobody abroad gets +65 by default. */
    val codes: Map<String, String> = (
        "AF93 AL355 DZ213 AS1 AD376 AO244 AI1 AG1 AR54 AM374 AW297 AU61 AT43 AZ994 BS1 BH973 BD880 BB1 BY375 BE32 BZ501 BJ229 BM1 BT975 BO591 BA387 BW267 BR55 IO246 VG1 " +
        "BN673 BG359 BF226 BI257 KH855 CM237 CA1 CV238 KY1 CF236 TD235 CL56 CN86 CO57 KM269 CG242 CD243 CK682 CR506 CI225 HR385 CU53 CW599 CY357 CZ420 DK45 DJ253 DM1 DO1 EC593 " +
        "EG20 SV503 GQ240 ER291 EE372 SZ268 ET251 FK500 FO298 FJ679 FI358 FR33 GF594 PF689 GA241 GM220 GE995 DE49 GH233 GI350 GR30 GL299 GD1 GP590 GU1 GT502 GG44 GN224 GW245 GY592 " +
        "HT509 HN504 HK852 HU36 IS354 IN91 ID62 IR98 IQ964 IE353 IM44 IL972 IT39 JM1 JP81 JE44 JO962 KZ7 KE254 KI686 XK383 KW965 KG996 LA856 LV371 LB961 LS266 LR231 LY218 LI423 " +
        "LT370 LU352 MO853 MG261 MW265 MY60 MV960 ML223 MT356 MH692 MQ596 MR222 MU230 YT262 MX52 FM691 MD373 MC377 MN976 ME382 MS1 MA212 MZ258 MM95 NA264 NR674 NP977 NL31 NC687 NZ64 " +
        "NI505 NE227 NG234 NU683 KP850 MK389 MP1 NO47 OM968 PK92 PW680 PS970 PA507 PG675 PY595 PE51 PH63 PL48 PT351 PR1 QA974 RE262 RO40 RU7 RW250 BL590 SH290 KN1 LC1 MF590 " +
        "PM508 VC1 WS685 SM378 ST239 SA966 SN221 RS381 SC248 SL232 SG65 SX1 SK421 SI386 SB677 SO252 ZA27 KR82 SS211 ES34 LK94 SD249 SR597 SE46 CH41 SY963 TW886 TJ992 TZ255 TH66 " +
        "TL670 TG228 TK690 TO676 TT1 TN216 TR90 TM993 TC1 TV688 VI1 UG256 UA380 AE971 GB44 US1 UY598 UZ998 VU678 VA39 VE58 VN84 WF681 EH212 YE967 ZM260 ZW263"
    ).split(" ").associate { it.take(2) to it.drop(2) }

    val homeCode: String get() = codes[java.util.Locale.getDefault().country] ?: "65"

    /** Copied from WhatsApp or an Arabic contact, a number comes with invisible direction marks before its plus. */
    private fun plain(raw: String) = raw.figures.replace(Regex("\\p{Cf}"), "").trim()

    /** "+65 9123 4567", "0065 91234567", "07700 900123" (UK, at home) → E.164. null if it can't be a phone number. */
    fun e164(raw: String, defaultCode: String = homeCode): String? {
        val t = plain(raw)
        var digits = t.filter { it.isDigit() }
        if (!t.startsWith("+")) digits = if (digits.startsWith("00")) digits.drop(2) else defaultCode + digits.removePrefix("0")
        return if (digits.length in 8..15) "+$digits" else null
    }

    /** A contact's number every way it could be meant. An extra reading can only match somebody who has exactly that number. */
    fun readings(raw: String, defaultCode: String = homeCode): List<String> {
        val t = plain(raw.figures.replace("(0)", ""))
        val out = sortedSetOf<String>()
        e164(t, defaultCode)?.let { out.add(it) }
        val digits = t.filter { it.isDigit() }
        if (!t.startsWith("+") && !digits.startsWith("0") && digits.startsWith(defaultCode) && digits.length in 10..15) out.add("+$digits")
        if (defaultCode == "1" && !t.startsWith("+") && digits.startsWith("011")) e164("+" + digits.drop(3))?.let { out.add(it) }
        return out.toList()
    }

    fun hash(s: String): String = MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
    fun hashEmail(s: String): String = hash(s.trim().lowercase())
}

/** Someone from your contacts who's on Chili. */
@Serializable
data class ContactMatch(val id: String, val name: String, val avatarVersion: Long? = null, val emailHash: String? = null, /** none, requested, incoming, friends */ val status: String = "none") {
    val friend get() = Friend(id = id, name = name, avatarVersion = avatarVersion)
}
