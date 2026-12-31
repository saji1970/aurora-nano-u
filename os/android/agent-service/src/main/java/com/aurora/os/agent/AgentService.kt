package com.aurora.os.agent

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.RemoteCallbackList
import android.util.Log
import com.aurora.agent.agent.Agent
import com.aurora.agent.agent.AgentTurn
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.ModelRouter
import com.aurora.agent.agent.Policy
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.llm.OpenAiCompatEngine
import com.aurora.agent.phone.Directory
import com.aurora.agent.phone.MessagesApp
import com.aurora.agent.phone.PhoneBookApp
import com.aurora.agent.store.StoreClient
import com.aurora.agent.system.SystemCapabilities
import android.telecom.DisconnectCause
import com.aurora.agent.ui.Card
import com.aurora.sdk.IAgentListener
import com.aurora.sdk.IAuroraAgent
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File
import java.time.ZoneId
import java.util.concurrent.Executors

/**
 * The system layer of Aurora OS: one persistent service that owns the model,
 * the capability registry and the agent loop. The shell (home screen and
 * system UI), voice input, the touchpad's assistant gesture and the companion
 * phone link all talk to it through [IAuroraAgent].
 */
class AgentService : Service() {
    @Volatile private lateinit var agent: Agent
    private lateinit var registry: CapabilityRegistry
    @Volatile private lateinit var models: ModelRouter
    private lateinit var hooks: AndroidSystemHooks
    private lateinit var messages: MessagesApp
    private lateinit var phone: PhoneBookApp
    private var discoveryReceiver: BroadcastReceiver? = null
    private val listeners = RemoteCallbackList<IAgentListener>()
    private val json = Json { encodeDefaults = true }
    /** Model loading takes seconds; requests before it finishes run on the fast path. */
    private val loader = Executors.newSingleThreadExecutor()

    override fun onCreate() {
        super.onCreate()
        startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        registry = CapabilityRegistry()
        hooks = AndroidSystemHooks(this)
        models = ModelRouter()
        val memory = Memory(File(filesDir, "memory.json"))
        agent = buildAgent(memory)

        val storeUrl = Props.get("ro.aurora.store.url", "https://store.aurora.example")
        SystemCapabilities(registry, memory, hooks, StoreClient(storeUrl), SessionInstaller(this)).register()
        // Messages and the Phone book are part of the OS: the same apps as in the simulator, on the glasses' own SIM.
        val contacts = AndroidContacts(this); val zone = ZoneId.systemDefault()
        messages = MessagesApp(SimTexts(this), contacts, System::currentTimeMillis, zone)
        phone = PhoneBookApp(contacts, SimCalls(this), zone)
        for ((name, app) in listOf("messages" to messages, "phonebook" to phone))
            registry.register(CapabilityManifest.parse(MessagesApp::class.java.getResourceAsStream("/aurora/sim-apps/$name.json")!!.bufferedReader().use { it.readText() }), app)
        running = this
        val discovery = ProviderDiscovery(this, registry)
        discovery.scanAll()
        discoveryReceiver = discovery.watch()

        loader.execute {
            val large = LlamaCppEngine.load(Props.get("ro.aurora.llm.large", "/product/aurora/models/large.gguf"),
                contextTokens = 4096, threads = 4, gpuLayers = Props.int("ro.aurora.llm.gpu_layers", 0))
            val small = LlamaCppEngine.load(Props.get("ro.aurora.llm.small", "/product/aurora/models/small.gguf"),
                contextTokens = 2048, threads = 2)
            // Optional cloud tier, reached through the paired phone's connection; off unless the user turns it on.
            val cloudUrl = Props.get("persist.aurora.cloud.url", "")
            val cloud = cloudUrl.takeIf { it.isNotEmpty() }?.let { OpenAiCompatEngine(it) }
            models = ModelRouter(large, small, cloud)
            agent = buildAgent(agent.memory)
            Log.i(TAG, "models ready: large=${large?.name} small=${small?.name} cloud=${cloud != null}")
        }
    }

    private fun buildAgent(memory: Memory) = Agent(
        registry, models, Policy(AndroidPermissionChecker(packageManager, packageName)), memory, hooks::deviceState,
        log = { Log.d(TAG, it) },
    )

    private val binder = object : IAuroraAgent.Stub() {
        override fun handle(utterance: String): String = json.encodeToString(AgentTurn.serializer(), agent.handle(utterance))
        override fun answerConfirm(token: String, yes: Boolean): String = json.encodeToString(AgentTurn.serializer(), agent.answerConfirm(token, yes))
        override fun state(): String = buildJsonObject {
            put("tier", models.choose(hooks.deviceState()).tier)
            put("apps", buildJsonArray {
                registry.installedApps().forEach { (id, name) -> add(buildJsonObject { put("id", id); put("name", name) }) }
            })
        }.toString()
        override fun addListener(l: IAgentListener) { listeners.register(l) }
        override fun removeListener(l: IAgentListener) { listeners.unregister(l) }
    }

    /** Lets system components (timers, notifications, navigation) push a card without the user asking. */
    fun pushProactive(turn: AgentTurn) {
        val text = json.encodeToString(AgentTurn.serializer(), turn)
        val n = listeners.beginBroadcast()
        for (i in 0 until n) runCatching { listeners.getBroadcastItem(i).onProactiveTurn(text) }
        listeners.finishBroadcast()
    }

    // ---- the phone: alerts nobody asked for. Contact look-ups are slow, so never on the main thread.

    private val phoneWork = Executors.newSingleThreadExecutor()
    private fun later(what: () -> Unit) { phoneWork.execute { runCatching(what).onFailure { Log.w(TAG, "phone alert failed", it) } } }

    fun textArrived(number: String, text: String) = later { val m = messages.arrived(number, text); pushProactive(AgentTurn("${m.name} says: ${m.text}", listOf(messages.card(number)))) }

    private var shown = ""
    fun showCall() = later {
        val c = phone.now() ?: return@later
        if (shown == c.number + c.state) return@later else shown = c.number + c.state
        pushProactive(AgentTurn(when (c.state) { "ringing" -> "${c.name} is calling."; "dialing" -> "Calling ${c.name}."; else -> "On a call with ${c.name}." }, listOfNotNull(phone.card())))
    }

    fun callEnded(number: String, cause: Int) = later {
        shown = ""
        val name = Directory(AndroidContacts(this)).person(number).name
        val again = listOf(Card.Action("Call $name", utterance = "call $name", source = "Phone book"))
        pushProactive(when (cause) {
            DisconnectCause.MISSED -> AgentTurn("Missed call from $name.", again)
            DisconnectCause.BUSY -> AgentTurn("$name is busy.", again)
            DisconnectCause.ERROR -> AgentTurn("The call with $name didn't go through. There may be no mobile signal.", again)
            else -> AgentTurn("Call ended.")
        })
    }

    override fun onBind(intent: Intent): IBinder = binder

    override fun onDestroy() {
        discoveryReceiver?.let { unregisterReceiver(it) }
        loader.shutdownNow(); phoneWork.shutdownNow(); running = null
        super.onDestroy()
    }

    private fun notification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("agent", "Aurora assistant", NotificationManager.IMPORTANCE_MIN))
        return Notification.Builder(this, "agent").setContentTitle("Aurora").setSmallIcon(android.R.drawable.ic_btn_speak_now).build()
    }

    companion object {
        private const val TAG = "AuroraAgent"
        @Volatile var running: AgentService? = null; private set
    }
}
