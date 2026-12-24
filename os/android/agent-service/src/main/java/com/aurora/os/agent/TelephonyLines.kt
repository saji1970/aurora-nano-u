package com.aurora.os.agent

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentProviderOperation
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.provider.CallLog
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import android.provider.Telephony.Sms
import android.telecom.Call
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.telephony.TelephonyManager
import com.aurora.agent.phone.CallLine
import com.aurora.agent.phone.CallRecord
import com.aurora.agent.phone.ContactBook
import com.aurora.agent.phone.LineCall
import com.aurora.agent.phone.Person
import com.aurora.agent.phone.TextLine
import com.aurora.agent.phone.TextMessage
import com.aurora.agent.phone.phoneKey
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicInteger

/*
 * Texts and calls through the glasses' own SIM and modem, with Android's standard
 * telephony. The agent is the default SMS and phone app (see the overlay's config.xml), so
 * it may store messages and gets every call through [CallService]. No phone is involved.
 */

/** The SIM as Android sees it. */
private fun Context.noSim(): String? = when (getSystemService(TelephonyManager::class.java).simState) {
    TelephonyManager.SIM_STATE_READY -> null
    TelephonyManager.SIM_STATE_ABSENT -> "there is no SIM in the glasses"
    TelephonyManager.SIM_STATE_PIN_REQUIRED, TelephonyManager.SIM_STATE_PUK_REQUIRED -> "the SIM is locked"
    else -> "the SIM isn't ready"
}

class AndroidContacts(private val context: Context) : ContactBook {
    private val resolver = context.contentResolver

    override fun contacts(): List<Person> {
        val out = LinkedHashMap<Long, Person>()
        resolver.query(Phone.CONTENT_URI, arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER), null, null, "${Phone.IS_SUPER_PRIMARY} DESC, ${Phone.IS_PRIMARY} DESC, ${Phone._ID}")?.use { c ->
            while (c.moveToNext()) { val name = c.getString(1); val number = c.getString(2); if (name != null && number != null) out.putIfAbsent(c.getLong(0), Person(name, number)) }
        }
        return out.values.sortedBy { it.name.lowercase() }
    }

    override fun save(p: Person) {
        val row = resolver.query(Phone.CONTENT_URI, arrayOf(Phone._ID), "${Phone.DISPLAY_NAME} = ? COLLATE NOCASE", arrayOf(p.name), "${Phone.IS_SUPER_PRIMARY} DESC, ${Phone.IS_PRIMARY} DESC, ${Phone._ID}")
            ?.use { if (it.moveToFirst()) it.getLong(0) else null }
        val data = ContactsContract.Data.CONTENT_URI
        if (row != null) { resolver.update(ContentUris.withAppendedId(data, row), ContentValues().apply { put(Phone.NUMBER, p.number) }, null, null); return }
        resolver.applyBatch(ContactsContract.AUTHORITY, arrayListOf(
            ContentProviderOperation.newInsert(ContactsContract.RawContacts.CONTENT_URI).withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, null).withValue(ContactsContract.RawContacts.ACCOUNT_NAME, null).build(),
            ContentProviderOperation.newInsert(data).withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                .withValue(ContactsContract.Data.MIMETYPE, StructuredName.CONTENT_ITEM_TYPE).withValue(StructuredName.DISPLAY_NAME, p.name).build(),
            ContentProviderOperation.newInsert(data).withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                .withValue(ContactsContract.Data.MIMETYPE, Phone.CONTENT_ITEM_TYPE).withValue(Phone.NUMBER, p.number).withValue(Phone.TYPE, Phone.TYPE_MOBILE).build()))
    }

    override fun remove(p: Person) {
        val id = resolver.query(Phone.CONTENT_URI, arrayOf(Phone.CONTACT_ID), "${Phone.DISPLAY_NAME} = ? AND ${Phone.NUMBER} = ?", arrayOf(p.name, p.number), null)
            ?.use { if (it.moveToFirst()) it.getLong(0) else null } ?: error("${p.name} was not found")
        resolver.delete(ContentUris.withAppendedId(ContactsContract.Contacts.CONTENT_URI, id), null, null)
    }
}

class SimTexts(private val context: Context) : TextLine {
    private val resolver = context.contentResolver

    override fun texts(): List<TextMessage> {
        val out = mutableListOf<TextMessage>()
        resolver.query(Sms.CONTENT_URI, arrayOf(Sms.ADDRESS, Sms.TYPE, Sms.BODY, Sms.DATE, Sms.READ), "${Sms.TYPE} != ${Sms.MESSAGE_TYPE_DRAFT}", null, "${Sms.DATE} DESC")?.use { c ->
            while (c.moveToNext() && out.size < 500) {
                val type = c.getInt(1); val mine = type != Sms.MESSAGE_TYPE_INBOX
                out += TextMessage(c.getString(0) ?: continue, mine, c.getString(2).orEmpty() + if (type == Sms.MESSAGE_TYPE_FAILED) " (not sent)" else "", c.getLong(3), mine || c.getInt(4) == 1)
            }
        }
        return out.reversed()
    }

    /** Waits for the network's answer, so "sent" is only said when it was. */
    override fun send(number: String, text: String): String? {
        context.noSim()?.let { return it }
        val row = resolver.insert(Sms.CONTENT_URI, ContentValues().apply {
            put(Sms.ADDRESS, number); put(Sms.BODY, text); put(Sms.DATE, System.currentTimeMillis()); put(Sms.READ, 1); put(Sms.TYPE, Sms.MESSAGE_TYPE_OUTBOX)
        })
        fun mark(type: Int) { row?.let { resolver.update(it, ContentValues().apply { put(Sms.TYPE, type) }, null, null) } }
        val sms = context.getSystemService(SmsManager::class.java); val parts = sms.divideMessage(text)
        val action = "${context.packageName}.SENT.${serial.incrementAndGet()}"; val left = AtomicInteger(parts.size); val done = CompletableFuture<Int>()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) { if (resultCode != android.app.Activity.RESULT_OK) done.complete(resultCode) else if (left.decrementAndGet() == 0) done.complete(android.app.Activity.RESULT_OK) }
        }
        context.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
        try {
            val each = parts.indices.map { PendingIntent.getBroadcast(context, it, Intent(action).setPackage(context.packageName), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT) }
            sms.sendMultipartTextMessage(number, null, parts, ArrayList(each), null)
            val code = done.get(30, TimeUnit.SECONDS)
            mark(if (code == android.app.Activity.RESULT_OK) Sms.MESSAGE_TYPE_SENT else Sms.MESSAGE_TYPE_FAILED)
            return when (code) {
                android.app.Activity.RESULT_OK -> null
                SmsManager.RESULT_ERROR_NO_SERVICE, SmsManager.RESULT_ERROR_RADIO_OFF -> "there is no mobile signal"
                else -> "the network refused it (code $code)"
            }
        } catch (e: TimeoutException) { return "the network hasn't answered yet, so it may still go out" // stays in the outbox
        } catch (e: Exception) { mark(Sms.MESSAGE_TYPE_FAILED); return e.message ?: "it couldn't be sent"
        } finally { context.unregisterReceiver(receiver) }
    }

    private fun ids(number: String, where: String? = null): List<Long> = buildList {
        resolver.query(Sms.CONTENT_URI, arrayOf(Sms._ID, Sms.ADDRESS), where, null, null)?.use { c -> while (c.moveToNext()) if (phoneKey(c.getString(1).orEmpty()) == phoneKey(number)) add(c.getLong(0)) }
    }
    override fun markRead(number: String) = ids(number, "${Sms.READ} = 0").forEach { resolver.update(ContentUris.withAppendedId(Sms.CONTENT_URI, it), ContentValues().apply { put(Sms.READ, 1) }, null, null) }
    override fun deleteTexts(number: String) = ids(number).forEach { resolver.delete(ContentUris.withAppendedId(Sms.CONTENT_URI, it), null, null) }

    private companion object { val serial = AtomicInteger() }
}

class SimCalls(private val context: Context) : CallLine {
    override fun place(number: String): String? {
        val emergency = runCatching { context.getSystemService(TelephonyManager::class.java).isEmergencyNumber(number) }.getOrDefault(false)
        if (!emergency) context.noSim()?.let { return it }
        return try { context.getSystemService(TelecomManager::class.java).placeCall(Uri.fromParts("tel", number, null), null); null }
        catch (e: SecurityException) { "the glasses are not allowed to make calls" }
    }
    /** Android does these a moment later. Waits briefly, so the lens shows how things are and not how they were. */
    private fun settle(done: () -> Boolean) { val end = System.currentTimeMillis() + 2_000; while (!done() && System.currentTimeMillis() < end) Thread.sleep(40) }
    override fun answer() { CallService.current()?.answer(android.telecom.VideoProfile.STATE_AUDIO_ONLY); settle { now()?.state != "ringing" } }
    override fun decline() { CallService.current()?.reject(false, null) }
    override fun hangUp() { CallService.current()?.disconnect() }
    override fun mute(on: Boolean) { CallService.running?.setMuted(on); settle { now()?.let { it.muted == on } ?: true } }

    override fun now(): LineCall? {
        val c = CallService.current() ?: return null; val d = c.details
        val state = when (d.state) { Call.STATE_RINGING -> "ringing"; Call.STATE_ACTIVE, Call.STATE_HOLDING -> "active"; Call.STATE_DISCONNECTED, Call.STATE_DISCONNECTING -> return null; else -> "dialing" }
        val seconds = if (state == "active" && d.connectTimeMillis > 0) ((System.currentTimeMillis() - d.connectTimeMillis) / 1000).toInt() else 0
        return LineCall(d.handle?.schemeSpecificPart ?: "Unknown number", d.callDirection == Call.Details.DIRECTION_INCOMING, state, seconds, CallService.running?.callAudioState?.isMuted == true)
    }

    override fun history(): List<CallRecord> = buildList {
        context.contentResolver.query(CallLog.Calls.CONTENT_URI, arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.TYPE, CallLog.Calls.DATE, CallLog.Calls.DURATION), null, null, "${CallLog.Calls.DATE} DESC")?.use { c ->
            while (c.moveToNext() && size < 100) add(CallRecord(c.getString(0).orEmpty().ifEmpty { "Unknown number" }, c.getInt(1) != CallLog.Calls.OUTGOING_TYPE, c.getInt(1) == CallLog.Calls.MISSED_TYPE, c.getLong(2), c.getInt(3)))
        }
    }
}
