package com.adityavaidya.chili.core

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.ContactsContract
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Someone in this phone's contacts. Read on the phone only. */
data class PhoneContact(val id: String, val name: String, val first: String, val phone: String?, val hashes: List<String>)

/** This phone's contacts (CNContactStore on the iPhone). Names, numbers and addresses never leave the phone. */
object PhoneContacts {
    const val permission = Manifest.permission.READ_CONTACTS
    fun allowed(c: Context) = c.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    suspend fun load(c: Context, hashes: Boolean): List<PhoneContact> = withContext(Dispatchers.IO) {
        if (!allowed(c)) return@withContext emptyList()
        class Row(val name: String) { var first = ""; var phone: String? = null; val hashes = LinkedHashSet<String>() }
        val rows = LinkedHashMap<String, Row>()
        val d = ContactsContract.Data.CONTENT_URI; val cc = PhoneNumbers.homeCode
        val name = ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE
        val phone = ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE; val email = ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE
        runCatching {
            c.contentResolver.query(d, arrayOf(ContactsContract.Data.CONTACT_ID, ContactsContract.Data.MIMETYPE, ContactsContract.Data.DATA1, ContactsContract.Data.DATA2, ContactsContract.Data.DISPLAY_NAME),
                ContactsContract.Data.MIMETYPE + " IN (?,?,?)", arrayOf(name, phone, email), null)?.use { q ->
                while (q.moveToNext()) {
                    val r = rows.getOrPut(q.getString(0)) { Row(q.getString(4) ?: "") }
                    val v = q.getString(2) ?: continue
                    when (q.getString(1)) {
                        name -> r.first = q.getString(3) ?: r.first
                        phone -> { if (r.phone == null) r.phone = v; if (hashes) PhoneNumbers.readings(v, cc).forEach { r.hashes.add(PhoneNumbers.hash(it)) } }
                        email -> if (hashes) r.hashes.add(PhoneNumbers.hashEmail(v))
                    }
                }
            }
        }
        // A contact without a name shows its number or email as one: nobody's name.
        rows.filter { (_, r) -> r.name.isNotBlank() && r.name != r.phone && "@" !in r.name }
            .map { (id, r) -> PhoneContact(id, r.name.trim(), r.first.ifBlank { r.name.trim().substringBefore(" ") }, r.phone, r.hashes.toList()) }
            .sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name })
    }
}
