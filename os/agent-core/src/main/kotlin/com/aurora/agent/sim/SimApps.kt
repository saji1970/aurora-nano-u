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
import java.io.File
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneId

/**
 * The launch apps, so the whole OS loop can be tried on a computer. GPS, clock,
 * calendar, text pad, photos, phone book, video player and web browser really work and
 * keep their data in [dataDir]; camera, messages, music and store apps are
 * stand-ins. Each ships the same aurora-capabilities.json a real app would.
 */
class SimApps(
    private val clock: () -> Long = System::currentTimeMillis,
    dataDir: File = Files.createTempDirectory("aurora-sim").toFile(),
    zone: ZoneId = ZoneId.systemDefault(),
    web: WebFetcher = PublicWeb(),
) {
    private val storage = AppStorage(dataDir)
    val photos = PhotosApp(storage, clock)
    val videos = VideosApp(File(dataDir, "videos"))
    val clockApp = ClockApp(storage, clock, zone)
    val gps = GpsApp(clock)
    private val working: Map<String, CapabilityProvider> = mapOf(
        "com.aurora.navigate" to gps,
        "com.aurora.clock" to clockApp,
        "com.aurora.calendar" to CalendarApp(storage) { Instant.ofEpochMilli(clock()).atZone(zone) },
        "com.aurora.notes" to TextpadApp(storage),
        "com.aurora.photos" to photos,
        "com.aurora.phonebook" to PhoneBookApp(storage),
        "com.aurora.videos" to videos,
        "com.aurora.browser" to BrowserApp(web),
    )

    val builtIn = listOf("navigate", "clock", "calendar", "notes", "photos", "phonebook", "videos", "browser", "camera", "messages", "music")

    /** What is running right now, polled by the simulator page every second. */
    fun live(): Live { val c = clockApp.live(); val g = gps.live(); return c.copy(nav = g.nav, events = c.events + g.events) }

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

    val provider = CapabilityProvider { id, args -> working[id.substringBeforeLast('.')]?.invoke(id, args) ?: run(id, args) }

    private fun run(id: String, a: JsonObject): ToolResult = when (id) {
        "com.aurora.camera.photo" -> {
            val f = photos.take()
            ToolResult.ok("Photo taken and saved as ${f.name}.", cards = listOf(photos.card(f, "Saved ${f.name}")))
        }
        "com.aurora.camera.video" -> {
            val s = (a.num("seconds") ?: 30.0).toInt().coerceIn(5, 180)
            ToolResult.ok("Recording a $s second video. The privacy light is on.", cards = listOf(Card.Glance("● REC", "$s s clip")))
        }
        "com.aurora.camera.describe" -> ToolResult.ok(
            "You're looking at a street corner with a café on the left. The sign says \"Rua das Flores — Saída\".",
            cards = listOf(Card.Text("In view", "Street corner, café on the left. Sign: \"Rua das Flores — Saída\" (Portuguese)."))
        )
        "com.aurora.messages.send" -> {
            val to = a.str("to").orEmpty().replaceFirstChar { it.uppercase() }
            ToolResult.ok("Sent to $to.", cards = listOf(Card.Text("Sent to $to", a.str("text").orEmpty())))
        }
        "com.aurora.messages.unread" -> ToolResult.ok(
            "Two new messages. Sam says: running 10 minutes late. Mum says: call me when you're free.",
            cards = listOf(Card.ListCard("New messages", listOf("Sam: running 10 minutes late", "Mum: call me when you're free"))))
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
