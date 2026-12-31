package com.aurora.agent.sim

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.io.File
import java.io.IOException
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.net.http.WebSocket
import java.nio.file.Files
import java.util.Base64
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CompletionStage
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/** What the wearer sees of a web page now. */
class WebView(val url: String, val title: String, val text: String, val links: List<String>)

/**
 * Real web pages for the lens, drawn by the Google Chrome that is installed on
 * this computer. It runs without a window, in its own empty profile that is
 * deleted afterwards, so it never sees the user's own Chrome, sign-ins or
 * history. The simulator page shows its picture and passes on clicks and keys.
 */
class ChromeView(private val app: File = File("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"), private val online: () -> Boolean = { true }) {
    class Frame(val number: Int, val jpeg: ByteArray)

    private val json = Json { ignoreUnknownKeys = true }
    private val http = HttpClient.newBuilder().connectTimeout(java.time.Duration.ofSeconds(5)).build()
    private val ids = AtomicInteger()
    private val waiting = ConcurrentHashMap<Int, CompletableFuture<JsonObject>>()
    private var chrome: Process? = null
    private var profile: File? = null
    @Volatile private var socket: WebSocket? = null
    @Volatile private var frame: Frame? = null
    private val unread = mutableListOf<Int>()      // pictures Chrome waits to hear were used
    private var rough: ByteArray? = null            // the last moving picture; null once a sharp one replaced it
    private var lastRough: ByteArray? = null
    @Volatile private var loaded = CompletableFuture<Unit>()
    @Volatile private var mainFrame: String? = null
    @Volatile private var lastPoll = 0L
    @Volatile private var size = 600 to 420
    @Volatile var at = ""; private set             // address of the page on show
    private val lock = Object()

    val available get() = app.canExecute()
    val open get() = at.startsWith("http")

    // ---- talking to Chrome --------------------------------------------------------------------

    private fun send(method: String, params: JsonObject = JsonObject(emptyMap())): CompletableFuture<JsonObject> {
        val s = socket ?: throw IOException("the browser isn't running")
        val id = ids.incrementAndGet(); val f = CompletableFuture<JsonObject>(); waiting[id] = f
        val m = buildJsonObject { put("id", id); put("method", method); put("params", params) }.toString()
        synchronized(s) { s.sendText(m, true).get(5, TimeUnit.SECONDS) }
        return f
    }
    private fun ask(method: String, params: JsonObject = JsonObject(emptyMap()), seconds: Long = 8): JsonObject =
        try { send(method, params).get(seconds, TimeUnit.SECONDS) } catch (e: java.util.concurrent.TimeoutException) { throw IOException("the page is too slow") }
    private fun obj(vararg p: Pair<String, Any?>) = JsonObject(p.associate { (k, v) -> k to when (v) { is JsonElement -> v; is Number -> JsonPrimitive(v); is Boolean -> JsonPrimitive(v); null -> JsonNull; else -> JsonPrimitive(v.toString()) } })

    private fun hear(text: String) {
        val m = json.parseToJsonElement(text).jsonObject
        m["id"]?.let { waiting.remove(it.jsonPrimitive.int)?.complete(m["result"]?.jsonObject ?: JsonObject(emptyMap())); return }
        val p = m["params"]?.jsonObject ?: return
        when (m["method"]?.jsonPrimitive?.contentOrNull) {
            "Page.screencastFrame" -> synchronized(lock) {
                val jpeg = Base64.getDecoder().decode(p.getValue("data").jsonPrimitive.content); unread += p.getValue("sessionId").jsonPrimitive.int
                // Taking a sharp picture makes Chrome send the same moving picture again; that isn't news.
                if (lastRough?.contentEquals(jpeg) != true) { lastRough = jpeg; rough = jpeg; frame = Frame((frame?.number ?: 0) + 1, jpeg) }
                lock.notifyAll()
            }
            "Page.frameNavigated" -> p.getValue("frame").jsonObject.let { f -> if (f["parentId"] == null) { mainFrame = f["id"]?.jsonPrimitive?.content; at = f["url"]?.jsonPrimitive?.content.orEmpty(); guard() } }
            "Page.navigatedWithinDocument" -> if (p["frameId"]?.jsonPrimitive?.content == mainFrame) at = p["url"]?.jsonPrimitive?.content ?: at
            "Page.loadEventFired" -> loaded.complete(Unit)
            "Page.javascriptDialogOpening" -> background { send("Page.handleJavaScriptDialog", obj("accept" to false)) }
        }
    }
    private fun background(what: () -> Unit) { kotlin.concurrent.thread(isDaemon = true) { runCatching(what) } }

    /** Web pages must not lead into this computer or the home network, also not by redirecting. */
    private fun guard() { val u = at; if (u.startsWith("http")) background { if (runCatching { PublicWeb.check(URI(u.substringBefore('#').replace("|", "%7C").replace(" ", "%20"))) }.exceptionOrNull() is IllegalArgumentException) send("Page.navigate", obj("url" to "about:blank")) } }

    @Synchronized private fun start() {
        if (chrome?.isAlive == true && socket?.isInputClosed == false) return
        stop()
        val dir = Files.createTempDirectory("glasses-browser").toFile(); profile = dir
        val p = ProcessBuilder(app.path, "--headless=new", "--remote-debugging-port=0", "--user-data-dir=${dir.path}", "--no-first-run", "--no-default-browser-check", "--disable-extensions", "--disable-sync", "--window-size=600,420", "about:blank")
            .redirectErrorStream(true).redirectOutput(ProcessBuilder.Redirect.DISCARD).start()
        chrome = p
        val portFile = File(dir, "DevToolsActivePort"); val end = System.currentTimeMillis() + 15_000
        while (!(portFile.exists() && portFile.readLines().size > 1)) { if (!p.isAlive || System.currentTimeMillis() > end) { stop(); throw IOException("Chrome didn't start") }; Thread.sleep(80) }
        val list = http.send(HttpRequest.newBuilder(URI("http://127.0.0.1:${portFile.readLines()[0]}/json")).build(), HttpResponse.BodyHandlers.ofString()).body()
        val page = json.parseToJsonElement(list).jsonArray.map { it.jsonObject }.first { it["type"]?.jsonPrimitive?.content == "page" }
        socket = http.newWebSocketBuilder().buildAsync(URI(page.getValue("webSocketDebuggerUrl").jsonPrimitive.content), object : WebSocket.Listener {
            private val sb = StringBuilder()
            override fun onText(ws: WebSocket, data: CharSequence, last: Boolean): CompletionStage<*>? { sb.append(data); if (last) { val t = sb.toString(); sb.setLength(0); runCatching { hear(t) } }; ws.request(1); return null }
        }).get(10, TimeUnit.SECONDS)
        ask("Page.enable"); ask("Runtime.enable"); ask("Network.enable")
        runCatching { ask("Browser.setDownloadBehavior", obj("behavior" to "deny")) }
        // One lens, one page: links that want a new window open here. The highlight is for the touchpad.
        ask("Page.addScriptToEvaluateOnNewDocument", obj("source" to """
            if (window === top) {
              addEventListener("click", e => { const a = e.composedPath().find(n => n.tagName === "A" && n.href); if (a && a.target && a.target !== "_self") a.target = "_self"; }, true);
              window.open = u => { if (u) location.href = u; return null; };
              addEventListener("DOMContentLoaded", () => { const s = document.createElement("style"); s.textContent = ":focus-visible{outline:4px solid #0aa5d6!important;outline-offset:2px!important}"; document.head?.append(s); });
            }"""))
        fit()
    }

    private fun fit() {
        val (w, h) = size
        ask("Emulation.setDeviceMetricsOverride", obj("width" to w, "height" to h, "deviceScaleFactor" to 2, "mobile" to false))
        send("Page.stopScreencast"); synchronized(lock) { unread.clear(); lastRough = null }
        ask("Page.startScreencast", obj("format" to "jpeg", "quality" to 80, "maxWidth" to w * 2, "maxHeight" to h * 2))
    }

    fun resize(w: Int, h: Int) { val s = w.coerceIn(320, 1600) to h.coerceIn(200, 1200); if (s != size) { size = s; if (socket != null) fit() } }

    @Synchronized fun stop() {
        runCatching { socket?.abort() }; socket = null; at = ""; waiting.values.forEach { it.cancel(true) }; waiting.clear()
        chrome?.let { it.destroy(); if (!it.waitFor(4, TimeUnit.SECONDS)) it.destroyForcibly().waitFor(2, TimeUnit.SECONDS) }; chrome = null
        profile?.let { d -> repeat(3) { if (d.exists() && !d.deleteRecursively()) Thread.sleep(300) } }; profile = null
    }

    // ---- using it -----------------------------------------------------------------------------

    private fun js(code: String): JsonElement? = ask("Runtime.evaluate", obj("expression" to code, "returnByValue" to true, "awaitPromise" to true, "userGesture" to true))["result"]?.jsonObject?.get("value")
    /** Waits for a page that may be loading: until it is ready, or long enough to have something to show. */
    private fun settle(seconds: Long = 7) { runCatching { loaded.get(seconds, TimeUnit.SECONDS) }; Thread.sleep(250) }

    fun visit(url: String): WebView {
        PublicWeb.check(URI(url)); start()
        ask("Network.emulateNetworkConditions", obj("offline" to !online(), "latency" to 0, "downloadThroughput" to -1, "uploadThroughput" to -1))
        if (!online()) throw IOException(NO_INTERNET)
        loaded = CompletableFuture()
        val r = ask("Page.navigate", obj("url" to url), 20)
        r["errorText"]?.jsonPrimitive?.contentOrNull?.let { e -> if ("NAME_NOT_RESOLVED" in e) throw java.net.UnknownHostException(url) else if ("ABORTED" !in e) throw IOException(e) }
        settle(); return look()
    }

    /** The words and links on screen, so the assistant can talk about them. Never what is typed into boxes. */
    fun look(): WebView {
        val o = js("""(() => { const H = innerHeight, W = innerWidth, seen = e => { const r = e.getBoundingClientRect(); return r.width > 4 && r.height > 4 && r.bottom > 0 && r.top < H && r.right > 0 && r.left < W && (!e.checkVisibility || e.checkVisibility({ opacityProperty: true, visibilityProperty: true })); };
            const words = []; let n = 0; const w = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT);
            while (w.nextNode() && n < 900) { const t = w.currentNode.data.replace(/\s+/g, " ").trim(), p = w.currentNode.parentElement; if (t.length > 1 && p && !/^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA)$/.test(p.tagName) && seen(p)) { words.push(t); n += t.length; } }
            const found = [...document.querySelectorAll(".mw-search-result-heading > a")]; // on a search page, "the second result" is a result, not a menu
            if (found.length && scrollY === 0) document.querySelector(".mw-search-results").scrollIntoView({ behavior: "instant" });
            const links = (found.length ? found : [...document.querySelectorAll("a[href],button")].filter(seen)).map(e => [(e.innerText || e.getAttribute("aria-label") || "").replace(/\s+/g, " ").trim().slice(0, 60), e]).filter(([t]) => /\p{L}{2}/u.test(t) && !/^skip (to|nav)/i.test(t));
            const names = new Map(); for (const [t, e] of links) if (!names.has(t) && names.size < 12) names.set(t, e); window.__numbered = [...names.values()];
            return { url: location.href, title: document.title, text: words.join(" "), links: [...names.keys()] }; })()""") as? JsonObject
        return WebView(o?.get("url")?.jsonPrimitive?.contentOrNull ?: at, o?.get("title")?.jsonPrimitive?.contentOrNull.orEmpty(), o?.get("text")?.jsonPrimitive?.contentOrNull.orEmpty(), o?.get("links")?.jsonArray?.map { it.jsonPrimitive.content }.orEmpty())
    }

    /** Clicks the link with this number in the last [look]. */
    fun follow(number: Int): WebView? { if (js("!!(window.__numbered || [])[${number - 1}]?.isConnected")?.jsonPrimitive?.boolean != true) look(); return press("const best = (window.__numbered || [])[${number - 1}];") }

    /** Clicks the link or button whose words fit best; null when nothing on the page does. */
    fun click(words: String): WebView? = press("""const q = ${JsonPrimitive(words)}.toLowerCase().trim(), key = s => s.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(x => x), want = key(q); let best = null, top = 0;
            for (const e of document.querySelectorAll("a[href],button,[role=button],[role=link],input[type=submit]")) { const t = (e.innerText || e.getAttribute("aria-label") || e.value || "").replace(/\s+/g, " ").trim(); if (!t) continue; const r = e.getBoundingClientRect(); if (r.width < 4 || r.height < 4 || (e.checkVisibility && !e.checkVisibility({ visibilityProperty: true }))) continue;
              const has = key(t), hit = want.filter(x => has.includes(x)).length / Math.max(1, want.length); if (hit < .6) continue; const on = r.bottom > 0 && r.top < innerHeight, s = (t.toLowerCase() === q ? 3 : 0) + hit * 2 + want.length / Math.max(want.length, has.length) + (on ? .5 : 0); if (s > top) { top = s; best = e; } }""")

    private fun press(find: String): WebView? {
        // Late banners move things: wait until the link holds still, and press it directly if something covers it.
        val spot = js("""(async () => { $find
            if (!best) return null; const to = best.closest("a[href]")?.href || "", leaves = /^http/.test(to) && to.split("#")[0] !== location.href.split("#")[0]; best.scrollIntoView({ block: "center", behavior: "instant" }); 
            const spot = () => { const r = best.getClientRects()[0]; return r && { x: r.x + r.width / 2, y: r.y + r.height / 2 }; }; let a = spot();
            for (let i = 0; i < 8; i++) { await new Promise(ok => setTimeout(ok, 120)); const b = spot(); if (a && b && Math.abs(a.x - b.x) + Math.abs(a.y - b.y) < 1) break; a = b; best.scrollIntoView({ block: "center", behavior: "instant" }); }
            a = spot(); if (!a) return null; const hit = document.elementFromPoint(a.x, a.y), free = !!hit && (best.contains(hit) || hit.contains(best)); return { ...a, leaves, free }; })()""") as? JsonObject ?: return null
        val before = at; loaded = CompletableFuture()
        if (spot["free"]?.jsonPrimitive?.boolean == true) tap(spot.getValue("x").jsonPrimitive.content.toDouble(), spot.getValue("y").jsonPrimitive.content.toDouble())
        else js("(() => { $find best.click(); return true; })()")
        val end = System.currentTimeMillis() + if (spot["leaves"]?.jsonPrimitive?.boolean == true) 5_000 else 700
        while (at == before && System.currentTimeMillis() < end) Thread.sleep(50)
        if (at != before || js("document.readyState")?.jsonPrimitive?.contentOrNull == "loading") settle()
        return look()
    }

    fun tap(x: Double, y: Double) { for (t in listOf("mouseMoved", "mousePressed", "mouseReleased")) send("Input.dispatchMouseEvent", obj("type" to t, "x" to x, "y" to y, "button" to if (t == "mouseMoved") "none" else "left", "clickCount" to if (t == "mouseMoved") 0 else 1)) }
    fun wheel(x: Double, y: Double, dx: Double, dy: Double) { send("Input.dispatchMouseEvent", obj("type" to "mouseWheel", "x" to x, "y" to y, "deltaX" to dx, "deltaY" to dy)) }
    /** Scrolls most of a screen; false at the end of the page. */
    fun scroll(down: Boolean): Boolean = js("""new Promise(ok => { const a = scrollY; scrollBy({ top: innerHeight * ${if (down) .8 else -.8}, behavior: "smooth" }); setTimeout(() => ok(Math.abs(scrollY - a) > 4), 600); })""")?.jsonPrimitive?.boolean ?: false
    fun back(): Boolean {
        val h = ask("Page.getNavigationHistory"); val i = h["currentIndex"]?.jsonPrimitive?.int ?: 0; val e = h["entries"]?.jsonArray ?: return false
        if (i < 1 || e[i - 1].jsonObject["url"]?.jsonPrimitive?.content?.startsWith("http") != true) return false
        loaded = CompletableFuture(); ask("Page.navigateToHistoryEntry", obj("entryId" to e[i - 1].jsonObject.getValue("id"))); return true
    }
    fun type(text: String) { send("Input.insertText", obj("text" to text)) }
    fun key(name: String, shift: Boolean = false) {
        val code = KEYS[name] ?: return; val more = if (name == "Enter") arrayOf<Pair<String, Any?>>("text" to "\r") else emptyArray()
        send("Input.dispatchKeyEvent", obj("type" to if (name == "Enter") "keyDown" else "rawKeyDown", "key" to name, "code" to name, "windowsVirtualKeyCode" to code, "modifiers" to if (shift) 8 else 0, *more))
        send("Input.dispatchKeyEvent", obj("type" to "keyUp", "key" to name, "code" to name, "windowsVirtualKeyCode" to code))
    }

    private fun used() { val ids = synchronized(lock) { unread.toList().also { unread.clear() } }; for (i in ids) runCatching { send("Page.screencastFrameAck", obj("sessionId" to i)) } }

    /**
     * The newest picture after number [after], waiting a while for one. Moving
     * pictures come at normal size; once the page is still, one sharp picture follows.
     */
    fun picture(after: Int): Frame? {
        lastPoll = System.currentTimeMillis(); val end = lastPoll + 8_000; var quiet = lastPoll
        if (after != 0) used()
        while (true) {
            val now = System.currentTimeMillis(); lastPoll = now
            synchronized(lock) { frame?.takeIf { it.number != after }?.let { return it } }
            if (now >= end) return null
            if (rough != null && now - quiet >= 250) {
                val was = rough; val shot = runCatching { ask("Page.captureScreenshot", obj("format" to "jpeg", "quality" to 85), 4)["data"]?.jsonPrimitive?.contentOrNull }.getOrNull()
                synchronized(lock) { if (rough === was) { rough = null; if (shot != null) frame = Frame((frame?.number ?: 0) + 1, Base64.getDecoder().decode(shot)) } }
                quiet = System.currentTimeMillis(); continue
            }
            if (synchronized(lock) { unread.isNotEmpty() }) used()
            synchronized(lock) { if ((frame?.number ?: 0) == after) lock.wait(if (rough != null) 60 else 500) }
        }
    }
    /** Stops a page's sound and video once nobody is looking at it. */
    fun rest() { if (socket != null && lastPoll > 0 && System.currentTimeMillis() - lastPoll > 12_000) { lastPoll = 0; runCatching { js("document.querySelectorAll('video,audio').forEach(m => m.pause())") } } }

    companion object {
        const val NO_INTERNET = "there is no internet connection"
        private val KEYS = mapOf("Enter" to 13, "Tab" to 9, "Backspace" to 8, "Delete" to 46, "Escape" to 27, "ArrowUp" to 38, "ArrowDown" to 40, "ArrowLeft" to 37, "ArrowRight" to 39, "PageUp" to 33, "PageDown" to 34, "Home" to 36, "End" to 35)
    }
}
