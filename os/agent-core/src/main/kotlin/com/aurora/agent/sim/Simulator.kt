package com.aurora.agent.sim

import com.aurora.agent.agent.Agent
import com.aurora.agent.agent.AgentTurn
import com.aurora.agent.agent.DeviceState
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.ModelRouter
import com.aurora.agent.agent.Policy
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.chat.TeamChat
import com.aurora.agent.drone.DroneState
import com.aurora.agent.drone.SimDrone
import com.aurora.agent.llm.ChatMessage
import com.aurora.agent.llm.GenerateOptions
import com.aurora.agent.llm.LlmEngine
import com.aurora.agent.llm.OpenAiCompatEngine
import com.aurora.agent.store.StoreClient
import com.aurora.agent.system.SystemCapabilities
import com.aurora.agent.system.SystemHooks
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.net.InetSocketAddress

/**
 * Aurora OS on a computer: the real agent runtime with simulated apps and a
 * browser page drawn like the lens display (640 x 480, black = see-through).
 *
 *     ./gradlew :agent-core:run                       # simulator on http://localhost:8080
 *     ./gradlew :agent-core:run --args="--cli"        # type commands in the terminal
 *
 * Environment:
 *     AURORA_LLM_URL        OpenAI-compatible server for the main model (e.g. llama-server)
 *     AURORA_LLM_MODEL      model name to ask that server for (Ollama needs it, e.g. qwen3:4b-instruct)
 *     AURORA_DATA           folder for the apps' data and photos (default build/sim-data)
 *     AURORA_HOST           address to listen on (default 127.0.0.1, this computer only)
 *     AURORA_LLM_SMALL_URL  optional second, smaller model
 *     AURORA_CLOUD_URL / AURORA_CLOUD_KEY / AURORA_CLOUD_MODEL   optional cloud tier
 *     AURORA_STORE_URL      Aurora Store server (default http://localhost:8787)
 *     PORT                  simulator port (default 8080)
 */
class AuroraSim(env: Map<String, String> = System.getenv(), dataDir: File = File(env["AURORA_DATA"] ?: "build/sim-data")) {
    @Volatile var device = DeviceState()
    @Volatile var brightness = 70
    /** Developer switch: let the model handle every request, not only the ones that match no example phrase. */
    @Volatile var modelFirst = true
    val registry = CapabilityRegistry()
    val chrome = ChromeView(online = { device.online })
    private val eyes = MacEyes(File(dataDir, "tools"))
    val apps = SimApps(dataDir = dataDir, web = { online(); PublicWeb().get(it) }, eyes = eyes, map = RealMap({ online(); RealMap.download(it) }, streets = env["AURORA_MAP"] != "practice", env = env), chrome = chrome, products = { online(); com.aurora.agent.product.ProductApp.download(it) })
    val door = ChatDoor(apps.team)
    /** "No connection" in the simulator's settings cuts the apps off from the internet. */
    private fun online() { if (!device.online) throw java.io.IOException(ChromeView.NO_INTERNET) }
    /** Slow first steps, done before the first request: building the picture reader. */
    fun warmUp() { println("Camera questions: " + if (eyes.ready()) "answered on this Mac" else "scripted, because Apple's command line tools are not installed") }
    val storeUrl = env["AURORA_STORE_URL"] ?: "http://localhost:8787"
    val store = StoreClient(storeUrl, online = { device.online })
    val memory = Memory(File(dataDir, "memory.json"))
    private val large: LlmEngine? = env["AURORA_LLM_URL"]?.let { OpenAiCompatEngine(it, env["AURORA_LLM_MODEL"] ?: "local") }
    private val small: LlmEngine? = env["AURORA_LLM_SMALL_URL"]?.let { OpenAiCompatEngine(it) }
    private val cloud: LlmEngine? = env["AURORA_CLOUD_URL"]?.let { OpenAiCompatEngine(it, env["AURORA_CLOUD_MODEL"] ?: "default", env["AURORA_CLOUD_KEY"]) }
    val models = ModelRouter(large, small, cloud)
    val log = ArrayDeque<String>()

    val agent = Agent(registry, models, Policy(), memory, { device }, log = { line ->
        synchronized(log) { log.addLast(line); while (log.size > 200) log.removeFirst() }
        println("[agent] $line")
    }, preferFastPath = { !modelFirst || apps.phone.now() != null || apps.drone.state().flying })

    init {
        SystemCapabilities(registry, memory, object : SystemHooks {
            override fun deviceState() = device
            override fun setBrightness(percent: Int) { brightness = percent }
        }, store, apps.installer(registry)).register()
        apps.registerBuiltIns(registry)
    }

    @Serializable
    data class State(
        val device: DeviceState, val brightness: Int, val tier: String, val models: List<String>,
        val store: String, val apps: List<App>, val modelFirst: Boolean,
    )
    @Serializable data class App(val id: String, val name: String, val capabilities: List<String>, val open: String? = null)

    fun state() = State(
        device, brightness, models.choose(device).tier,
        listOfNotNull(large?.name?.let { "large: $it" }, small?.name?.let { "small: $it" }, cloud?.name?.let { "cloud: $it" }),
        storeUrl,
        registry.installedApps().map { (id, name) -> App(id, name, registry.all().filter { it.appId == id }.map { it.title }, registry.launchPhrase(id)) },
        modelFirst,
    )
}

private val json = Json { encodeDefaults = true; ignoreUnknownKeys = true; prettyPrint = false }

fun main(args: Array<String>) {
    val sim = AuroraSim()
    if ("--cli" in args) return cli(sim)
    val port = System.getenv("PORT")?.toIntOrNull() ?: 8080
    val server = HttpServer.create(InetSocketAddress(System.getenv("AURORA_HOST") ?: "127.0.0.1", port), 0)
    server.createContext("/") { ex ->
        try { route(sim, ex) } catch (_: BrowserLeft) { ex.close() } catch (e: Exception) {
            e.printStackTrace()
            try { send(ex, 500, """{"error":${Json.encodeToString(kotlinx.serialization.serializer<String>(), e.toString())}}""") } catch (_: java.io.IOException) { ex.close() }
        }
    }
    server.executor = java.util.concurrent.Executors.newCachedThreadPool() // the page keeps polling while the model thinks
    check(PAGE.isNotEmpty())
    // Loading a model takes several seconds; do it now instead of during the first request.
    sim.models.choose(sim.device).engine?.let { e -> kotlin.concurrent.thread(isDaemon = true) { runCatching { e.chat(listOf(ChatMessage("user", "Reply {}")), GenerateOptions(maxTokens = 4)) } } }
    kotlin.concurrent.thread(isDaemon = true) { sim.warmUp() }
    Runtime.getRuntime().addShutdownHook(Thread { sim.chrome.stop() })
    java.util.concurrent.Executors.newSingleThreadScheduledExecutor { r -> Thread(r).apply { isDaemon = true } }.scheduleWithFixedDelay({ runCatching { sim.chrome.rest() } }, 5, 5, java.util.concurrent.TimeUnit.SECONDS)
    server.start()
    println("Aurora OS simulator: http://localhost:$port  (model tier now: ${sim.models.choose(sim.device).tier}, store: ${sim.storeUrl})")
}

/** Read once at start, so a rebuild on disk can't put a newer page in front of an older running program. */
private val PAGE: ByteArray = AuroraSim::class.java.getResourceAsStream("/aurora/simulator/index.html")!!.readBytes()

/** The browser hung up before the answer was sent, as it does when a page is closed or a newer picture is wanted. Nothing is wrong. */
private class BrowserLeft(e: java.io.IOException) : java.io.IOException(e)

/** Only failures while sending count as [BrowserLeft]; every other error is still reported. */
private inline fun <T> sending(what: () -> T): T = try { what() } catch (e: java.io.IOException) { throw BrowserLeft(e) }

private fun route(sim: AuroraSim, ex: HttpExchange) {
    val path = ex.requestURI.path
    // Other websites open in the same browser must not be able to use the camera, location or apps through this page.
    val host = ex.requestHeaders.getFirst("Host").orEmpty(); val origin = ex.requestHeaders.getFirst("Origin")
    val local = ex.localAddress.address.isLoopbackAddress
    if ((origin != null && origin != "http://$host") || (local && host.substringBeforeLast(':').ifEmpty { host } !in setOf("localhost", "127.0.0.1", "[::1]"))) return send(ex, 403, """{"error":"not allowed from another site"}""")
    when { // these carry pictures and video, not text
        path == "/api/frame" && ex.requestMethod == "POST" -> {
            val jpeg = ex.requestBody.readNBytes(8_000_001); require(jpeg.size <= 8_000_000) { "the picture is too big" }
            sim.apps.camera.see(jpeg, real = ex.requestURI.query == "real=1"); return send(ex, 200, "{}")
        }
        path == "/api/scan" && ex.requestMethod == "POST" -> { // only looks for a barcode; the picture is not kept
            val jpeg = ex.requestBody.readNBytes(8_000_001); require(jpeg.size <= 8_000_000) { "the picture is too big" }
            return send(ex, 200, """{"code":${sim.apps.product.scan(jpeg)?.let { "\"$it\"" }}}""")
        }
        path == "/api/clip" && ex.requestMethod == "POST" -> {
            val id = ex.requestURI.query.orEmpty().removePrefix("id=").toInt()
            sim.apps.camera.save(id, ex.requestHeaders.getFirst("Content-Type").orEmpty(), ex.requestBody); return send(ex, 200, "{}")
        }
    }
    val body = if (ex.requestMethod == "POST") ex.requestBody.bufferedReader().readText() else ""
    when {
        path == "/" || path == "/index.html" -> {
            val html = PAGE
            ex.responseHeaders.add("Content-Type", "text/html; charset=utf-8")
            sending { ex.sendResponseHeaders(200, html.size.toLong()); ex.responseBody.use { it.write(html) } }
        }
        path == "/api/state" -> send(ex, 200, json.encodeToString(AuroraSim.State.serializer(), sim.state()))
        path == "/api/utter" && ex.requestMethod == "POST" -> {
            val text = Json.parseToJsonElement(body).jsonObject["text"]!!.jsonPrimitive.content
            send(ex, 200, json.encodeToString(AgentTurn.serializer(), sim.agent.handle(text)))
        }
        path == "/api/confirm" && ex.requestMethod == "POST" -> {
            val o = Json.parseToJsonElement(body).jsonObject
            send(ex, 200, json.encodeToString(AgentTurn.serializer(),
                sim.agent.answerConfirm(o["token"]!!.jsonPrimitive.content, o["yes"]!!.jsonPrimitive.boolean)))
        }
        path == "/api/direct" && ex.requestMethod == "POST" -> { // a card was pressed or typed into; the same rules and questions apply
            val o = Json.parseToJsonElement(body).jsonObject
            send(ex, 200, json.encodeToString(AgentTurn.serializer(), sim.agent.direct(o["capability"]!!.jsonPrimitive.content, o["args"]!!.jsonObject)))
        }
        path == "/api/practice" && ex.requestMethod == "POST" -> { if (Json.parseToJsonElement(body).jsonObject["what"]!!.jsonPrimitive.content == "call") sim.apps.phone.practiceCall() else sim.apps.phone.practiceText(); send(ex, 200, "{}") }
        path == "/api/device" && ex.requestMethod == "POST" -> {
            sim.device = json.decodeFromString(DeviceState.serializer(), body)
            send(ex, 200, json.encodeToString(AuroraSim.State.serializer(), sim.state()))
        }
        path == "/api/model-first" && ex.requestMethod == "POST" -> {
            sim.modelFirst = Json.parseToJsonElement(body).jsonObject["on"]!!.jsonPrimitive.boolean
            send(ex, 200, json.encodeToString(AuroraSim.State.serializer(), sim.state()))
        }
        path == "/api/heading" && ex.requestMethod == "POST" -> {
            sim.apps.gps.heading = Json.parseToJsonElement(body).jsonObject["degrees"]!!.jsonPrimitive.int; send(ex, 200, "{}")
        }
        path == "/api/location" && ex.requestMethod == "POST" -> {
            val o = Json.parseToJsonElement(body).jsonObject
            sim.apps.gps.real.move(o["lat"]?.let { RealMap.Spot(it.jsonPrimitive.double, o["lon"]!!.jsonPrimitive.double) }); send(ex, 200, "{}")
        }
        path == "/api/map" && ex.requestMethod == "GET" ->
            send(ex, 200, json.encodeToString(RealMap.State.serializer(), sim.apps.gps.real.state(ex.requestURI.query.orEmpty().removePrefix("route=").toIntOrNull() ?: 0)))
        path == "/api/map" && ex.requestMethod == "POST" -> {
            val o = Json.parseToJsonElement(body).jsonObject
            val r = sim.apps.gps.real.press(o["do"]!!.jsonPrimitive.content, o["q"]?.jsonPrimitive?.content.orEmpty(),
                o["near"]?.let { json.decodeFromJsonElement(RealMap.Spot.serializer(), it) }, o["pin"]?.let { json.decodeFromJsonElement(RealMap.Pin.serializer(), it) })
            send(ex, 200, Json.encodeToString(kotlinx.serialization.serializer<Map<String, String>>(), mapOf("say" to r.summary)))
        }
        path == "/api/web/picture" -> {
            val f = sim.chrome.picture(ex.requestURI.query.orEmpty().removePrefix("after=").toIntOrNull() ?: 0)
            ex.responseHeaders.add("X-Site", runCatching { java.net.URI(sim.chrome.at).host }.getOrNull().orEmpty())
            if (f == null) sending { ex.sendResponseHeaders(204, -1); ex.close() } else { ex.responseHeaders.add("X-Number", f.number.toString()); sendImage(ex, "image/jpeg", f.jpeg) }
        }
        path == "/api/web/input" && ex.requestMethod == "POST" -> { // what is typed here goes to the web page only; it is never logged or shown to the model
            val o = Json.parseToJsonElement(body).jsonObject; val c = sim.chrome
            fun d(k: String) = o[k]?.jsonPrimitive?.double ?: 0.0
            fun t(k: String) = o[k]?.jsonPrimitive?.content.orEmpty()
            var ok = true
            if (t("do") == "size") c.resize(d("w").toInt(), d("h").toInt()) else if (!c.open) ok = false else when (t("do")) {
                "tap" -> c.tap(d("x"), d("y"))
                "wheel" -> c.wheel(d("x"), d("y"), d("dx"), d("dy"))
                "type" -> c.type(t("text"))
                "key" -> c.key(t("key"), t("shift") == "true")
                "back" -> ok = c.back()
            }
            send(ex, 200, """{"ok":$ok}""")
        }
        path == "/api/drone" -> { val app = sim.apps.drone; send(ex, 200, """{"follow":${app.follow},"state":${json.encodeToString(DroneState.serializer(), app.state())}}""") }
        path == "/api/drone/scene" -> send(ex, 200, json.encodeToString(SimDrone.Scene.serializer(), sim.apps.simDrone.scene))
        path == "/api/chat" && ex.requestMethod == "GET" -> send(ex, 200, json.encodeToString(TeamChat.State.serializer(), sim.apps.team.state(ex.requestURI.query.orEmpty().removePrefix("after=").toIntOrNull() ?: 0, true)))
        path == "/api/chat" && ex.requestMethod == "POST" -> { sim.apps.team.add(true, Json.parseToJsonElement(body).jsonObject["text"]!!.jsonPrimitive.content); send(ex, 200, "{}") } // typed on the lens and sent by hand
        path == "/api/chat/door" && ex.requestMethod == "POST" -> send(ex, 200, json.encodeToString(ChatDoor.Address.serializer(), sim.door.open(Json.parseToJsonElement(body).jsonObject["network"]!!.jsonPrimitive.boolean)))
        path.startsWith("/chat/picture/") -> { val p = sim.apps.team.picture(path.substringAfterLast('/').toIntOrNull() ?: 0); if (p == null) send(ex, 404, "{}") else sendImage(ex, "image/jpeg", p) }
        path.startsWith("/product/") -> { val p = sim.apps.product.picture(path.removePrefix("/product/")); if (p == null) send(ex, 404, "{}") else sendImage(ex, p.first, p.second) }
        path == "/api/live" -> send(ex, 200, json.encodeToString(Live.serializer(), sim.apps.live()))
        path == "/map.svg" -> sendImage(ex, "image/svg+xml", sim.apps.gps.svg().toByteArray())
        path.startsWith("/photo/") -> {
            val f = sim.apps.photos.file(path.removePrefix("/photo/"))
            if (f == null) send(ex, 404, """{"error":"no such photo"}""") else sendImage(ex, PhotosApp.TYPES.getValue(f.extension.lowercase()), f.readBytes())
        }
        path.startsWith("/video/") -> {
            val f = sim.apps.videos.file(path.removePrefix("/video/"))
            if (f == null) send(ex, 404, """{"error":"no such video"}""") else sendVideo(ex, f)
        }
        path == "/api/log" -> send(ex, 200, Json.encodeToString(kotlinx.serialization.serializer<List<String>>(), synchronized(sim.log) { sim.log.toList() }))
        else -> send(ex, 404, """{"error":"not found"}""")
    }
}

/** Sends a video file, or the part of it the browser asked for, so seeking works and big files are not read into memory. */
private fun sendVideo(ex: HttpExchange, f: java.io.File) {
    val size = f.length()
    val m = Regex("bytes=(\\d*)-(\\d*)").matchEntire(ex.requestHeaders.getFirst("Range").orEmpty())
    val (a, b) = m?.destructured ?: Regex("()()").matchEntire("")!!.destructured
    val from = if (a.isEmpty()) (if (b.isEmpty()) 0 else maxOf(0, size - b.toLong())) else a.toLong()
    val to = if (a.isEmpty() || b.isEmpty()) size - 1 else minOf(b.toLong(), size - 1)
    ex.responseHeaders.add("Content-Type", VideosApp.TYPES.getValue(f.extension.lowercase()))
    ex.responseHeaders.add("Accept-Ranges", "bytes")
    if (from > to) { ex.responseHeaders.add("Content-Range", "bytes */$size"); sending { ex.sendResponseHeaders(416, -1) }; ex.close(); return }
    if (m != null) ex.responseHeaders.add("Content-Range", "bytes $from-$to/$size")
    sending { ex.sendResponseHeaders(if (m != null) 206 else 200, to - from + 1) }
    java.io.RandomAccessFile(f, "r").use { file ->
        file.seek(from); var left = to - from + 1; val buf = ByteArray(64 * 1024); val out = ex.responseBody
        while (left > 0) { val n = file.read(buf, 0, minOf(left, buf.size.toLong()).toInt()); if (n < 0) break; sending { out.write(buf, 0, n) }; left -= n } // seeking makes the browser hang up
        sending { out.close() }
    }
}

private fun sendImage(ex: HttpExchange, type: String, bytes: ByteArray) {
    ex.responseHeaders.add("Content-Type", type)
    ex.responseHeaders.add("Cache-Control", "no-store")
    ex.responseHeaders.add("X-Content-Type-Options", "nosniff")
    ex.responseHeaders.add("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; img-src data:") // an SVG must not run scripts
    sending { ex.sendResponseHeaders(200, bytes.size.toLong()); ex.responseBody.use { it.write(bytes) } }
}

private fun send(ex: HttpExchange, code: Int, text: String) {
    val b = text.toByteArray()
    ex.responseHeaders.add("Content-Type", "application/json")
    sending { ex.sendResponseHeaders(code, b.size.toLong()); ex.responseBody.use { it.write(b) } }
}

private fun cli(sim: AuroraSim) {
    println("Aurora OS (text mode). Model tier: ${sim.models.choose(sim.device).tier}. Type a request, or 'quit'.")
    while (true) {
        print("> "); System.out.flush()
        val line = readlnOrNull() ?: break
        if (line.trim() == "quit") break
        val t = sim.agent.handle(line)
        println("Aurora [${t.tier}, ${t.millis} ms]: ${t.reply}")
        t.cards.forEach { println("   [card] " + json.encodeToString(com.aurora.agent.ui.Card.serializer(), it)) }
    }
}
