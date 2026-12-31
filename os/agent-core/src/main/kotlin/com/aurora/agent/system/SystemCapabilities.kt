package com.aurora.agent.system

import com.aurora.agent.agent.DeviceState
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.num
import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.store.AppInstaller
import com.aurora.agent.store.StoreClient
import com.aurora.agent.store.StoreListing
import com.aurora.agent.ui.Card
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

/** Hooks into the device, so the same code runs on Android and in the simulator. */
interface SystemHooks {
    fun deviceState(): DeviceState
    fun setBrightness(percent: Int)
    fun now(): ZonedDateTime = ZonedDateTime.now()
}

/**
 * The OS's own capabilities (time, battery, brightness, memory, store). They
 * are registered exactly like a third-party app's, from
 * `resources/aurora/system.capabilities.json`, so the model sees one uniform
 * tool list.
 */
class SystemCapabilities(
    private val registry: CapabilityRegistry,
    private val memory: Memory,
    private val hooks: SystemHooks,
    private val store: StoreClient?,
    private val installer: AppInstaller?,
) : CapabilityProvider {

    fun register() {
        val text = javaClass.getResourceAsStream("/aurora/system.capabilities.json")!!.bufferedReader().readText()
        registry.register(CapabilityManifest.parse(text), this)
    }

    /** Store results from the last search, so "install the first one" or "install Lingua" resolve. */
    private var lastResults: List<StoreListing> = emptyList()

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.removePrefix("aurora.system.")) {
        "time" -> {
            val now = hooks.now()
            val time = now.format(DateTimeFormatter.ofPattern("h:mm a"))
            val date = now.format(DateTimeFormatter.ofPattern("EEEE, d MMMM"))
            ToolResult.ok("It's $time, $date.", cards = listOf(Card.Glance(time, date)))
        }
        "battery" -> {
            val s = hooks.deviceState()
            val extra = (if (s.charging) ", charging" else "") + if (s.thermal.name != "NORMAL") ", arms ${s.thermal.name.lowercase()}" else ""
            ToolResult.ok("Battery is at ${s.batteryPercent}%$extra.",
                buildJsonObject { put("percent", s.batteryPercent); put("charging", s.charging); put("thermal", s.thermal.name) },
                listOf(Card.Glance("${s.batteryPercent}%", "battery" + extra)))
        }
        "brightness" -> {
            val level = (args.num("level") ?: 50.0).toInt().coerceIn(0, 100)
            hooks.setBrightness(level)
            ToolResult.ok("Brightness set to $level%.", cards = listOf(Card.Glance("$level%", "brightness")))
        }
        "remember" -> {
            val fact = args.str("fact").orEmpty()
            memory.remember(fact)
            ToolResult.ok("Got it, I'll remember that $fact.", cards = listOf(Card.Text("Remembered", fact)))
        }
        "recall" -> {
            val facts = memory.recall(args.str("topic").orEmpty())
            if (facts.isEmpty()) ToolResult.ok("I don't have anything saved about that.")
            else ToolResult.ok("You told me: ${facts.first().text}.",
                buildJsonArray { facts.forEach { add(JsonPrimitive(it.text)) } },
                listOf(Card.ListCard("You told me", facts.map { it.text })))
        }
        "apps" -> {
            val apps = registry.installedApps().filterKeys { it != "aurora.system" }
            // One selectable card per app; selecting it says the phrase that opens the app.
            ToolResult.ok("You have ${apps.size} apps: ${apps.values.joinToString(", ")}.",
                cards = apps.map { (id, name) -> Card.Action(name, utterance = registry.launchPhrase(id), source = "Apps") })
        }
        "store_search" -> storeSearch(args.str("need").orEmpty())
        "store_install" -> storeInstall(args.str("app").orEmpty())
        "forget" -> { memory.forgetAll(); ToolResult.ok("Done. I've forgotten everything you told me.") }
        else -> ToolResult.error("unknown system capability $capabilityId")
    }

    private fun storeSearch(need: String): ToolResult {
        val s = store ?: return ToolResult.error("The Aurora Store isn't set up on these glasses.")
        val installed = registry.installedApps().keys
        val hits = try { s.search(need).filter { it.appId !in installed } } catch (e: Exception) {
            return ToolResult.error("I couldn't reach the Aurora Store.")
        }
        lastResults = hits
        if (hits.isEmpty()) return ToolResult.ok("I couldn't find an app in the store for that.")
        val best = hits.first()
        val data = buildJsonArray {
            hits.forEach { h -> add(buildJsonObject { put("appId", h.appId); put("name", h.name); put("can", h.capabilities.joinToString("; ")) }) }
        }
        val cards = hits.map { h ->
            Card.Action("Install ${h.name} — ${h.capabilities.take(2).joinToString(", ").lowercase()}", utterance = "install ${h.name}", source = "Aurora Store")
        }
        return ToolResult.ok("None of your apps can do that, but ${best.name} from the Aurora Store can. Say \"install ${best.name}\" to get it.", data, cards)
    }

    private fun storeInstall(app: String): ToolResult {
        val s = store ?: return ToolResult.error("The Aurora Store isn't set up on these glasses.")
        val inst = installer ?: return ToolResult.error("Installing isn't allowed on these glasses.")
        val q = app.trim().lowercase().removePrefix("the ").removeSuffix(" app")
        val listing = lastResults.firstOrNull { it.appId.equals(q, true) || it.name.lowercase() == q }
            ?: lastResults.firstOrNull { it.name.lowercase().contains(q) || q.contains(it.name.lowercase()) }
            ?: runCatching { s.search(q, 1).firstOrNull() }.getOrNull()
            ?: return ToolResult.error("I couldn't find \"$app\" in the store.")
        return try {
            val manifest = s.manifest(listing.appId)
            val apk = s.download(listing)
            inst.install(listing, apk, manifest)
            val tryIt = manifest.capabilities.firstOrNull()?.examples?.firstOrNull { !it.contains('{') }
            ToolResult.ok("Installed ${listing.name}." + (tryIt?.let { " Try: \"$it\"." } ?: ""),
                cards = listOf(Card.Text("Installed ${listing.name}", manifest.capabilities.joinToString("\n") { "• " + it.title }, "Aurora Store")))
        } catch (e: Exception) {
            ToolResult.error("Installing ${listing.name} failed: ${e.message}")
        }
    }
}
