package com.aurora.agent.sim

import com.aurora.agent.agent.num
import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.chat.TeamChat
import com.aurora.agent.drone.DroneApp
import com.aurora.agent.drone.SimDrone
import com.aurora.agent.phone.MessagesApp
import com.aurora.agent.phone.PhoneBookApp
import com.aurora.agent.product.ProductApp
import com.aurora.agent.product.ProductFetcher
import com.aurora.agent.store.AppInstaller
import com.aurora.agent.ui.Card
import kotlinx.serialization.json.JsonObject
import java.io.File
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneId

/**
 * The launch apps, so the whole OS loop can be tried on a computer. GPS, clock,
 * calendar, text pad, camera, photos, phone book, messages (without a phone), video player and web browser
 * really work and keep their data in [dataDir]; music and store apps are
 * stand-ins. Each ships the same aurora-capabilities.json a real app would.
 */
class SimApps(
    private val clock: () -> Long = System::currentTimeMillis,
    dataDir: File = Files.createTempDirectory("aurora-sim").toFile(),
    zone: ZoneId = ZoneId.systemDefault(),
    web: WebFetcher = PublicWeb(),
    eyes: Eyes = Eyes { null },
    map: RealMap = RealMap(),
    chrome: ChromeView? = null,
    products: ProductFetcher = ProductFetcher(ProductApp::download),
) {
    private val storage = AppStorage(dataDir)
    val photos = PhotosApp(storage, clock)
    val videos = VideosApp(File(dataDir, "videos"))
    val clockApp = ClockApp(storage, clock, zone)
    val gps = GpsApp(clock, map)
    /** Never a real phone: nothing in the simulator can send or call. */
    val phone = PracticePhone(storage, clock)
    val messages = MessagesApp(phone, phone, clock, zone, practice = true)
    val phoneBook = PhoneBookApp(phone, phone, zone, practice = true)
    val camera = CameraApp(photos, File(dataDir, "videos"), clock, eyes)
    val simDrone = SimDrone(clock)
    val drone = DroneApp(simDrone) { gps.heading }
    val team = TeamChat(clock) { camera.picture() }
    val product = ProductApp(File(dataDir, "products"), Barcodes(), { jpeg -> eyes.look(jpeg)?.text }, products) { camera.picture() }
    private val working: Map<String, CapabilityProvider> = mapOf(
        "com.aurora.navigate" to gps,
        "com.aurora.clock" to clockApp,
        "com.aurora.calendar" to CalendarApp(storage) { Instant.ofEpochMilli(clock()).atZone(zone) },
        "com.aurora.notes" to TextpadApp(storage),
        "com.aurora.photos" to photos,
        "com.aurora.camera" to camera,
        "com.aurora.phonebook" to phoneBook,
        "com.aurora.messages" to messages,
        "com.aurora.videos" to videos,
        "com.aurora.browser" to BrowserApp(web, chrome),
        "com.aurora.drone" to drone,
        "com.aurora.product" to product,
        "com.aurora.chat" to team,
    )

    val builtIn = listOf("drone", "product", "chat", "navigate", "clock", "calendar", "notes", "photos", "phonebook", "videos", "browser", "camera", "messages", "music")

    /** What is running right now, polled by the simulator page every second. */
    fun live(): Live { val c = clockApp.live(); val g = gps.live(); val r = camera.live(); val missed = phone.missed()?.let { listOf("Missed call from ${com.aurora.agent.phone.Directory(phone).person(it).name}.") }.orEmpty()
        val new = phone.arrivals().map { messages.arrived(it.number, it.text) }; return c.copy(team = team.arrivals().map { it.text.ifEmpty { "a picture" } }, teamUnread = team.state(0, false).unread, drone = droneLine(), unread = messages.unread(), incoming = new, call = phoneBook.now(), nav = g.nav, recording = r, events = c.events + g.events + camera.news() + drone.news() + missed) }
    /** Shown at the top of the lens while another app is open. */
    private fun droneLine() = drone.state().takeIf { it.flying }?.let { "Simulated drone ${it.z.toInt()} m up, ${it.mode}" }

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

    val provider = object : CapabilityProvider {
        override fun invoke(capabilityId: String, args: JsonObject) = working[capabilityId.substringBeforeLast('.')]?.invoke(capabilityId, args) ?: run(capabilityId, args)
        override fun prepare(capabilityId: String, args: JsonObject) = working[capabilityId.substringBeforeLast('.')]?.prepare(capabilityId, args) ?: CapabilityProvider.Prepared(args)
    }

    private fun run(id: String, a: JsonObject): ToolResult = when (id) {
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
