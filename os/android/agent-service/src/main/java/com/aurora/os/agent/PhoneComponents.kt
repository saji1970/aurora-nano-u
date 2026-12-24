package com.aurora.os.agent

import android.app.Activity
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.IBinder
import android.provider.Telephony.Sms
import android.telecom.Call
import android.telecom.DisconnectCause
import android.telecom.InCallService
import android.telephony.TelephonyManager
import android.util.Log
import com.aurora.agent.agent.AgentTurn
import com.aurora.agent.ui.Card
import kotlin.concurrent.thread

/** Android's side of being the default phone and SMS app. What the wearer sees comes from the shared Messages and Phone book apps. */

/** Android hands every call to this service while it lasts. */
class CallService : InCallService() {
    private val watch = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) {
            if (state != Call.STATE_DISCONNECTED) AgentService.running?.showCall()
        }
    }
    override fun onCreate() { super.onCreate(); running = this }
    override fun onDestroy() { running = null; super.onDestroy() }
    override fun onCallAdded(call: Call) { call.registerCallback(watch); AgentService.running?.showCall() }
    override fun onCallRemoved(call: Call) {
        call.unregisterCallback(watch)
        AgentService.running?.callEnded(call.details.handle?.schemeSpecificPart ?: "Unknown number", call.details.disconnectCause?.code ?: DisconnectCause.UNKNOWN)
    }

    companion object {
        @Volatile var running: CallService? = null; private set
        /** A ringing call first, because that is the one to answer or decline. */
        fun current(): Call? = running?.calls.orEmpty().filter { it.details.state != Call.STATE_DISCONNECTED }.let { l -> l.firstOrNull { it.details.state == Call.STATE_RINGING } ?: l.firstOrNull() }
    }
}

/** A text came in through the SIM. Only the default SMS app gets this, and must store it. */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Sms.Intents.SMS_DELIVER_ACTION) return
        val parts = Sms.Intents.getMessagesFromIntent(intent)?.filterNotNull().orEmpty().ifEmpty { return }
        val from = parts[0].displayOriginatingAddress ?: "Unknown"; val text = parts.joinToString("") { it.displayMessageBody.orEmpty() }
        val pending = goAsync()
        thread {
            try {
                context.contentResolver.insert(Sms.Inbox.CONTENT_URI, ContentValues().apply {
                    put(Sms.ADDRESS, from); put(Sms.BODY, text); put(Sms.DATE, System.currentTimeMillis()); put(Sms.DATE_SENT, parts[0].timestampMillis); put(Sms.READ, 0)
                })
                AgentService.running?.textArrived(from, text)
            } catch (e: Exception) { Log.e("AuroraSms", "couldn't store a message", e) } finally { pending.finish() }
        }
    }
}

/** Picture messages (MMS) can't be fetched yet, so the wearer is told instead of never knowing. */
class MmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) { AgentService.running?.pushProactive(AgentTurn("Someone sent a picture message. The glasses can't show those yet.")) }
}

/** "Reply with a message" when a call is declined elsewhere in the system. */
class RespondService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val to = intent?.data?.schemeSpecificPart; val text = intent?.getStringExtra(Intent.EXTRA_TEXT)
        if (intent?.action == TelephonyManager.ACTION_RESPOND_VIA_MESSAGE && to != null && !text.isNullOrBlank())
            thread { SimTexts(applicationContext).send(to, text)?.let { Log.w("AuroraSms", "quick reply not sent: $it") }; stopSelf(startId) }
        else stopSelf(startId)
        return START_NOT_STICKY
    }
}

/** Another app asked to call or text a number. It only gets a suggestion on the lens: the wearer picks it, and is then asked as usual. */
class PhoneLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val number = intent.data?.schemeSpecificPart?.substringBefore('?')?.filter { it.isDigit() || it == '+' }.orEmpty()
        startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        if (number.length >= 3) AgentService.running?.pushProactive(
            if (intent.action == Intent.ACTION_DIAL) AgentTurn("An app suggests calling $number.", listOf(Card.Action("Call $number", utterance = "call $number", source = "Phone book")))
            else AgentTurn("An app suggests writing to $number.", listOf(Card.Action("Open messages with $number", utterance = "open messages with $number", source = "Messages"))))
        finish()
    }
}
