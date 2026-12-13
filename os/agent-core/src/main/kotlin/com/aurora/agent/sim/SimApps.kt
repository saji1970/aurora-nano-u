package com.aurora.agent.sim

import com.aurora.agent.agent.num
import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.store.AppInstaller
import com.aurora.agent.ui.Card
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.roundToInt

/**
 * Stand-ins for the launch apps, so the whole OS loop can be tried on a
 * computer. Each one ships the same aurora-capabilities.json a real app would;
 * only the code behind it is simulated (no camera, phone or GPS here).
 */
class SimApps(private val clock: () -> Long = System::currentTimeMillis) {
    private val notes = mutableListOf("Buy milk and eggs", "Ask Priya about the demo on Friday")
    private var timerEndsAt: Long? = null
    private var photoCount = 0

    val builtIn = listOf("camera", "notes", "messages", "clock", "navigate", "music")

    fun registerBuiltIns(registry: CapabilityRegistry) {
        for (name in builtIn) {
            val text = javaClass.getResourceAsStream("/aurora/sim-apps/$name.json")!!.bufferedReader().readText()
            registry.register(CapabilityManifest.parse(text), provider)
        }
    }

    /** In the simulator, "installing" a store app registers its manifest with a simulated implementation. */
    fun installer(registry: CapabilityRegistry) = AppInstaller { listing, apk, manifest ->
        require(apk.isNotEmpty()) { "empty package" }
        registry.register(manifest, provider)
        listing.appId
    }

    val provider = CapabilityProvider { id, args -> run(id, args) }

    private fun run(id: String, a: JsonObject): ToolResult = when (id) {
        "com.aurora.camera.photo" -> {
            photoCount++
            val name = "IMG_${DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss").withZone(ZoneId.systemDefault()).format(Instant.ofEpochMilli(clock()))}.jpg"
            ToolResult.ok("Photo taken and saved as $name.", cards = listOf(Card.Image("sim://photo/$photoCount", "Saved $name · syncs to your phone")))
        }
        "com.aurora.camera.video" -> {
            val s = (a.num("seconds") ?: 30.0).toInt().coerceIn(5, 180)
            ToolResult.ok("Recording a $s second video. The privacy light is on.", cards = listOf(Card.Glance("● REC", "$s s clip")))
        }
        "com.aurora.camera.describe" -> ToolResult.ok(
            "You're looking at a street corner with a café on the left. The sign says \"Rua das Flores — Saída\".",
            cards = listOf(Card.Text("In view", "Street corner, café on the left. Sign: \"Rua das Flores — Saída\" (Portuguese)."))
        )
        "com.aurora.notes.create" -> {
            val t = a.str("text").orEmpty().replaceFirstChar { it.uppercase() }
            notes.add(0, t)
            ToolResult.ok("Saved a note: $t.", cards = listOf(Card.Text("Note saved", t)))
        }
        "com.aurora.notes.list" -> ToolResult.ok("You have ${notes.size} notes. The latest is: ${notes.first()}.",
            cards = listOf(Card.ListCard("Notes", notes.take(5))))
        "com.aurora.notes.search" -> {
            val q = a.str("query").orEmpty().lowercase()
            val hits = notes.filter { n -> q.split(" ").any { it.length > 2 && n.lowercase().contains(it) } }
            if (hits.isEmpty()) ToolResult.ok("No notes match \"$q\".")
            else ToolResult.ok("Found: ${hits.first()}.", cards = listOf(Card.ListCard("Notes about $q", hits)))
        }
        "com.aurora.messages.send" -> {
            val to = a.str("to").orEmpty().replaceFirstChar { it.uppercase() }
            ToolResult.ok("Sent to $to.", cards = listOf(Card.Text("Sent to $to", a.str("text").orEmpty())))
        }
        "com.aurora.messages.unread" -> ToolResult.ok(
            "Two new messages. Sam says: running 10 minutes late. Mum says: call me when you're free.",
            cards = listOf(Card.ListCard("New messages", listOf("Sam: running 10 minutes late", "Mum: call me when you're free"))))
        "com.aurora.clock.timer" -> {
            val m = a.num("minutes") ?: 1.0
            timerEndsAt = clock() + (m * 60_000).toLong()
            val label = if (m == m.toLong().toDouble()) "${m.toLong()} min" else "$m min"
            ToolResult.ok("Timer set for $label.", cards = listOf(Card.Glance(label, "timer started")))
        }
        "com.aurora.clock.timer_status" -> {
            val end = timerEndsAt
            if (end == null || end < clock()) ToolResult.ok("No timer is running.")
            else {
                val left = ((end - clock()) / 1000.0).roundToInt()
                val txt = "%d:%02d".format(left / 60, left % 60)
                ToolResult.ok("$txt left on the timer.", cards = listOf(Card.Glance(txt, "left on timer")))
            }
        }
        "com.aurora.navigate.route" -> {
            val d = a.str("destination").orEmpty()
            val mode = a.str("mode") ?: "walk"
            ToolResult.ok("Starting ${if (mode == "cycle") "cycling" else "walking"} directions to $d. It's about 12 minutes. First, head north 200 metres.",
                cards = listOf(Card.Glance("↑ 200 m", "then right · $d · 12 min"), Card.Action("Open full map", opens = "com.aurora.navigate/.MapActivity")))
        }
        "com.aurora.navigate.nearby" -> {
            val k = a.str("kind").orEmpty()
            ToolResult.ok("The nearest $k is 180 metres ahead on the right.", cards = listOf(Card.ListCard("$k nearby", listOf("180 m · ahead on the right", "450 m · behind you", "700 m · across the square"))))
        }
        "com.aurora.music.play" -> {
            val q = a.str("query") ?: "your mix"
            ToolResult.ok("Playing $q.", cards = listOf(Card.Glance("▶", q)))
        }
        "com.aurora.music.pause" -> ToolResult.ok("Paused.")

        // ---- apps that come from the Aurora Store in the demo (os/store/seed) ----
        "com.lingua.translate.text" -> {
            val text = a.str("text").orEmpty(); val to = a.str("to") ?: "English"
            val out = PHRASES[text.lowercase().trim()] ?: "[$to] $text"
            ToolResult.ok("In $to: $out", cards = listOf(Card.Text("Translation · $to", "$text\n→ $out")))
        }
        "com.lingua.translate.sign" -> ToolResult.ok(
            "The sign says \"Flower Street — Exit\".",
            cards = listOf(Card.Text("Sign · Portuguese → English", "Rua das Flores — Saída\n→ Flower Street — Exit")))
        "com.lingua.translate.conversation" -> ToolResult.ok("Live translation started. Subtitles will appear as people speak.",
            cards = listOf(Card.Glance("PT → EN", "live subtitles on")))
        "com.trailweather.app.forecast" -> {
            val p = a.str("place") ?: "here"
            ToolResult.ok("In $p: 18 degrees and sunny now, light rain after 4 pm.",
                cards = listOf(Card.Glance("18° ☀", "$p · rain after 4 pm")))
        }
        "com.recipelens.app.identify" -> ToolResult.ok("That looks like a ripe avocado. Good for guacamole or toast.",
            cards = listOf(Card.Text("Avocado", "Ripe. Ideas: guacamole, avocado toast, salad.")))
        "com.recipelens.app.recipe" -> {
            val d = a.str("dish").orEmpty()
            ToolResult.ok("Here's a quick $d: 4 steps, 15 minutes.", cards = listOf(Card.ListCard(d.replaceFirstChar { it.uppercase() }, listOf("1. Prep the ingredients", "2. Mix", "3. Season to taste", "4. Serve"))))
        }
        else -> ToolResult.ok("${id.substringBeforeLast('.')} would run '${id.substringAfterLast('.')}' here (simulated).")
    }

    private companion object {
        val PHRASES = mapOf(
            "rua das flores — saída" to "Flower Street — Exit",
            "where is the train station" to "Onde fica a estação de comboios?",
            "thank you" to "Obrigado",
        )
    }
}
