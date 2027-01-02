package com.adityavaidya.chili.core

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SwitchesTest {
    private fun read(s: String) = switchesIn(Json.parseToJsonElement(s))

    @Test fun whatTheServerSays() = assertEquals(mapOf("booking" to true, "chats" to false, "later" to true),
        read("""{"switches":{"booking":true,"chats":false,"later":true}}"""))

    /** One answer that isn't true or false, and the last one that made sense stands. */
    @Test fun anythingElseIsIgnored() {
        for (bad in listOf("""{"switches":{"booking":true,"chats":"false"}}""", """{"switches":{"chats":0}}""", """{"switches":{"chats":null}}""", """{"switches":[]}""", """{"error":"No"}""", "[]", "7")) assertNull(bad, read(bad))
        assertNull(switchesIn(null))
    }
}
