package com.aurora.sdk

import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * Base class for an app's capability service: how an app tells Aurora's
 * assistant what it can do, and does it when asked.
 *
 * 1. Describe your capabilities in `src/main/assets/aurora-capabilities.json`
 *    (schema: os/sdk-spec/aurora-capabilities.schema.json).
 * 2. Subclass this and implement [onCapability].
 * 3. Declare it in AndroidManifest.xml:
 *
 * ```xml
 * <service android:name=".MyCapabilities" android:exported="true"
 *          android:permission="com.aurora.permission.BIND_CAPABILITY_PROVIDER">
 *   <intent-filter><action android:name="com.aurora.intent.action.CAPABILITY_PROVIDER" /></intent-filter>
 * </service>
 * ```
 *
 * Calls arrive on a binder thread; return within a few seconds. For long work
 * (recording, navigation) start it and return at once with a card saying so.
 */
abstract class AuroraCapabilityService : Service() {

    /** Run one capability. [args] already match the parameters you declared. */
    abstract fun onCapability(capabilityId: String, args: JSONObject): CapabilityResult

    private val binder = object : ICapabilityProvider.Stub() {
        override fun manifest(): String = assets.open(MANIFEST_ASSET).bufferedReader().use { it.readText() }

        override fun invoke(capabilityId: String, argsJson: String): String = try {
            onCapability(capabilityId, JSONObject(argsJson)).toJson().toString()
        } catch (e: Exception) {
            Log.w(TAG, "capability $capabilityId failed", e)
            CapabilityResult.error("${e.javaClass.simpleName}: ${e.message}").toJson().toString()
        }
    }

    override fun onBind(intent: Intent?): IBinder = binder

    companion object {
        const val ACTION = "com.aurora.intent.action.CAPABILITY_PROVIDER"
        const val MANIFEST_ASSET = "aurora-capabilities.json"
        private const val TAG = "AuroraSdk"
    }
}

/** What a capability returns: a sentence the assistant can say or build on, optional data, optional cards. */
class CapabilityResult private constructor(
    val ok: Boolean,
    val summary: String,
    val data: Any? = null,
    val cards: List<JSONObject> = emptyList(),
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("ok", ok); put("summary", summary)
        data?.let { put("data", it) }
        put("cards", JSONArray(cards))
    }

    class Builder(private val summary: String) {
        private var data: Any? = null
        private val cards = mutableListOf<JSONObject>()
        /** Structured data the model may use in a next step (a JSONObject or JSONArray). */
        fun data(value: Any) = apply { data = value }
        fun text(body: String, title: String? = null) = card("text") { title?.let { t -> put("title", t) }; put("body", body) }
        fun list(title: String, items: List<String>) = card("list") { put("title", title); put("items", JSONArray(items)) }
        /** A big number or word: "5:00", "18°", "↑ 200 m". */
        fun glance(value: String, label: String) = card("glance") { put("value", value); put("label", label) }
        fun image(uri: String, caption: String? = null) = card("image") { put("uri", uri); caption?.let { c -> put("caption", c) } }
        /** A button that opens one of your activities, for things cards can't show (a map, a viewfinder). */
        fun opens(label: String, component: String) = card("action") { put("label", label); put("opens", component) }
        fun build() = CapabilityResult(true, summary, data, cards)
        private fun card(type: String, fill: JSONObject.() -> Unit) = apply { cards += JSONObject().put("type", type).apply(fill) }
    }

    companion object {
        fun ok(summary: String) = Builder(summary)
        fun error(summary: String) = CapabilityResult(false, summary)
    }
}
