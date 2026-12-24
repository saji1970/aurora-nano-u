package com.aurora.agent.sim

import com.aurora.agent.agent.num
import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.net.HttpURLConnection
import java.net.Inet6Address
import java.net.InetAddress
import java.net.URI
import java.net.URLEncoder

/** Plays video files from the videos folder. The page draws them on the lens; this class remembers what is open. */
class VideosApp(private val dir: File) : CapabilityProvider {
    private var open: String? = null

    init {
        if (!dir.exists()) {
            dir.mkdirs()
            for (n in listOf("colour waves.mp4", "fractal zoom.mp4"))
                javaClass.getResourceAsStream("/aurora/sim-media/$n")?.use { i -> File(dir, n).outputStream().use { i.copyTo(it) } }
        }
    }

    private fun files() = dir.listFiles { f -> f.isFile && f.extension.lowercase() in TYPES }.orEmpty()
        .sortedWith(compareByDescending<File> { it.lastModified() / 60_000 }.thenBy { it.name })
    fun file(name: String): File? = files().firstOrNull { it.name == name }

    private fun show(all: List<File>, f: File, paused: Boolean): ToolResult {
        open = f.name
        val uri = "/video/" + URLEncoder.encode(f.name, "UTF-8").replace("+", "%20") + if (paused) "?paused=1" else ""
        return ToolResult.ok("${if (paused) "Paused" else "Playing"} ${f.nameWithoutExtension}.",
            cards = listOf(Card.Image(uri, "${f.nameWithoutExtension} · ${all.indexOf(f) + 1} of ${all.size}")))
    }

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        val all = files(); val at = all.indexOfFirst { it.name == open }
        val verb = capabilityId.substringAfterLast('.')
        if (all.isEmpty()) return ToolResult.ok("There are no videos in the videos folder yet.")
        return when (verb) {
            "list" -> ToolResult.ok("You have ${all.size} video${if (all.size == 1) "" else "s"}.",
                cards = all.take(6).map { Card.Action("Play ${it.nameWithoutExtension}", utterance = "play the ${it.nameWithoutExtension} video") })
            "play" -> {
                val newest = args.str("query")?.lowercase()?.split(' ')?.any { it in setOf("newest", "latest", "last", "recent") } == true
                val q = args.str("query")?.takeIf { it.isNotBlank() && it.lowercase() !in setOf("video", "next") && !newest }
                val f = if (newest) all.first() else if (q == null) all.getOrElse(at) { all.first() } else all.filter { overlap(q, it.nameWithoutExtension) > 0 }.maxByOrNull { overlap(q, it.nameWithoutExtension) }
                if (f == null) ToolResult.ok("No video is called \"$q\". You have: ${all.joinToString(", ") { it.nameWithoutExtension }}.") else show(all, f, false)
            }
            "next" -> show(all, all[(at + 1) % all.size], false)
            "pause" -> if (at < 0) ToolResult.ok("No video is playing.") else show(all, all[at], true)
            "stop" -> { open = null; ToolResult.ok(if (at < 0) "No video is playing." else "Video closed.") }
            else -> ToolResult.error("unknown video command")
        }
    }
    companion object { val TYPES = mapOf("mp4" to "video/mp4", "m4v" to "video/mp4", "mov" to "video/quicktime", "webm" to "video/webm") }
}

/** What came back from the web. */
data class WebPage(val url: String, val type: String, val body: String)
fun interface WebFetcher { fun get(url: String): WebPage }

/** Fetches public web pages only: never this computer or the home network, also not through a redirect. */
class PublicWeb : WebFetcher {
    override fun get(url: String): WebPage {
        var at = URI(url)
        repeat(6) {
            check(at)
            val c = (at.toURL().openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false; connectTimeout = 6_000; readTimeout = 10_000
                setRequestProperty("User-Agent", "Mozilla/5.0 (compatible; AuroraSimulator/0.1)")
                setRequestProperty("Accept", "text/html,application/json;q=0.9,text/plain;q=0.8")
                setRequestProperty("Accept-Language", "en")
            }
            try {
                val code = c.responseCode
                if (code in 300..399) { at = at.resolve(c.getHeaderField("Location") ?: error("the site sent a broken redirect")); return@repeat }
                if (code !in 200..299) error("the site answered with error $code")
                val type = c.contentType.orEmpty()
                val bytes = c.inputStream.use { it.readNBytes(MAX) }
                val named = Regex("charset=[\"']?([\\w-]+)", RegexOption.IGNORE_CASE)
                val cs = (named.find(type) ?: named.find(String(bytes, 0, minOf(bytes.size, 2048), Charsets.ISO_8859_1)))?.groupValues?.get(1)
                return WebPage(at.toString(), type, String(bytes, runCatching { charset(cs ?: "UTF-8") }.getOrDefault(Charsets.UTF_8)))
            } finally { c.disconnect() }
        }
        error("the site redirected too many times")
    }

    companion object {
        private const val MAX = 3 * 1024 * 1024
        fun check(u: URI) {
            require(u.scheme in setOf("http", "https") && !u.host.isNullOrBlank()) { "that isn't a web address" }
            require(u.port in setOf(-1, 80, 443)) { "only ordinary web addresses can be opened" }
            for (a in InetAddress.getAllByName(u.host)) require(!isPrivate(a)) { "addresses on this computer or home network can't be opened" }
        }
        fun isPrivate(a: InetAddress): Boolean {
            val b = a.address.map { it.toInt() and 255 }
            return a.isLoopbackAddress || a.isAnyLocalAddress || a.isLinkLocalAddress || a.isSiteLocalAddress || a.isMulticastAddress ||
                (b.size == 4 && (b[0] == 0 || (b[0] == 100 && b[1] in 64..127))) || (a is Inet6Address && b[0] and 0xfe == 0xfc)
        }
    }
}

/** The web browser: real pages when [chrome] can draw them, otherwise (or when asked) a reading view with numbered links. */
class BrowserApp(private val web: WebFetcher, private val chrome: ChromeView? = null) : CapabilityProvider {
    private var asText = false
    private class View(val url: String, val page: Reader, var part: Int = 0)
    private val history = ArrayDeque<View>()

    /** "bbc.com" and full addresses as they are; a single word such as "gmail" as its .com site; null for anything else. */
    private fun address(a: String): String? = when {
        Regex("(?i)(https?://)?[^\\s/]+\\.[^\\s/]{2,}(/\\S*)?").matches(a) -> if (Regex("(?i)^https?://").containsMatchIn(a)) a else "https://$a"
        Regex("[A-Za-z0-9-]{2,30}").matches(a) -> "https://${a.lowercase()}.com"
        else -> null
    }

    private fun real(c: ChromeView, verb: String, args: JsonObject): ToolResult? {
        fun page(v: WebView, say: String = ""): ToolResult {
            val site = runCatching { URI(v.url).host.removePrefix("www.") }.getOrDefault("")
            val name = v.title.split(Regex(" [|–—-] ")).first().trim().takeIf { it.length >= 3 } ?: v.title.ifBlank { site }
            return ToolResult.ok(say.ifEmpty { "$name." }, JsonObject(mapOf("site" to JsonPrimitive(site), "text" to JsonPrimitive(v.text), "links" to JsonArray(v.links.mapIndexed { i, l -> JsonPrimitive("${i + 1}. $l") }))), listOf(Card.Web(name, site)))
        }
        val none = ToolResult.ok("No web page is open.")
        return when (verb) {
            "open" -> { val a = args.str("address").orEmpty().trim(); page(c.visit(address(a) ?: wiki(a))) }
            "search" -> args.str("query")?.trim()?.takeIf { it.isNotEmpty() }?.let { page(c.visit(wiki(it))) }
            "home" -> if (c.open) page(c.look()) else null
            "link" -> if (!c.open) none else { val n = (args.num("number") ?: 0.0).toInt(); c.follow(n)?.let { page(it) } ?: ToolResult.ok("There is no link $n on this screen.") }
            "click" -> if (!c.open) none else args.str("text").orEmpty().let { t -> c.click(t)?.let { page(it) } ?: ToolResult.ok("I can't find \"$t\" on this page.", JsonObject(mapOf("links" to JsonArray(c.look().links.map { JsonPrimitive(it) })))) }
            "more", "up" -> if (!c.open) none else { val moved = c.scroll(verb == "more"); page(c.look(), if (moved) "Scrolled ${if (verb == "more") "down" else "up"}." else if (verb == "more") "That's the end of the page." else "This is the top of the page.") }
            "back" -> if (!c.open) none else if (c.back()) { Thread.sleep(900); page(c.look()).let { it.copy(summary = "Went back. Now showing: ${it.summary}") } } else page(c.look(), "There is no earlier page.")
            else -> null
        }
    }
    /** Wikipedia's own search page: search engines turn an automatic browser away. */
    private fun wiki(q: String) = "https://en.wikipedia.org/w/index.php?ns0=1&fulltext=1&search=" + URLEncoder.encode(q, "UTF-8")

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult = try {
        val verb = capabilityId.substringAfterLast('.')
        if (chrome?.available == true && verb == "text") { asText = true; if (chrome.open) visit(chrome.at) else ToolResult.ok("Web pages will open as text.") }
        else if (chrome?.available == true && verb == "page") { asText = false; history.lastOrNull()?.let { real(chrome, "open", JsonObject(mapOf("address" to JsonPrimitive(it.url)))) } ?: ToolResult.ok("Web pages will open as real pages.") }
        else (if (chrome?.available == true && !asText) real(chrome, verb, args) else null) ?: when (verb) {
            "text" -> history.lastOrNull()?.let { show(it) } ?: ToolResult.ok("Web pages already open as text.")
            "page" -> ToolResult.ok("Real web pages need Google Chrome on this computer, so I show the text.")
            "click" -> history.lastOrNull().let { v -> val t = args.str("text").orEmpty(); val l = v?.page?.parts?.flatMap { it.links }?.filter { overlap(t, it.first) > 0 }?.maxByOrNull { overlap(t, it.first) }
                if (v == null) ToolResult.ok("No web page is open.") else if (l == null) ToolResult.ok("I can't find \"$t\" on this page.") else visit(l.second) }
            "up" -> history.lastOrNull().let { v -> if (v == null) ToolResult.ok("No web page is open.") else { if (v.part > 0) v.part--; show(v) } }
            "home" -> history.lastOrNull()?.let { show(it) } ?: ToolResult.ok("The browser is open. Say a website or something to search for.",
                cards = listOf(Card.Text("Web browser", "Try “search the web for solar eclipse” or “open website bbc.com”."), Card.Action("Open Wikipedia", utterance = "open website en.wikipedia.org")))
            "open" -> args.str("address").orEmpty().trim().let { a -> address(a)?.let { visit(it) } ?: search(a) }
            "search" -> search(args.str("query").orEmpty().trim())
            "link" -> {
                val l = history.lastOrNull()?.let { v -> v.page.parts.getOrNull(v.part)?.links }; val n = (args.num("number") ?: 0.0).toInt()
                if (l == null) ToolResult.ok("No web page is open.") else l.getOrNull(n - 1)?.let { visit(it.second) } ?: ToolResult.ok("There is no link $n on this screen.")
            }
            "more" -> history.lastOrNull().let { v ->
                if (v == null) ToolResult.ok("No web page is open.")
                else if (v.part + 1 >= v.page.parts.size) ToolResult.ok("That's the end of the page.", cards = cards(v))
                else { v.part++; show(v) }
            }
            "back" -> if (history.size < 2) ToolResult.ok("There is no earlier page.") else { history.removeLast(); show(history.last()).let { it.copy(summary = "Went back. Now showing: ${it.summary}") } }
            else -> ToolResult.error("unknown browser command")
        }
    } catch (e: java.net.UnknownHostException) { ToolResult.ok("I couldn't find that website. Check the address and the internet connection.")
    } catch (e: java.io.IOException) { ToolResult.error(if (e.message == ChromeView.NO_INTERNET) "${e.message}, so web pages can't open" else "the website didn't answer")
    } catch (e: IllegalArgumentException) { ToolResult.ok("I can't open that: ${e.message}.")
    } catch (e: IllegalStateException) { ToolResult.ok("I couldn't open it: ${e.message}.") }

    private fun push(v: View): ToolResult { history.addLast(v); while (history.size > 20) history.removeFirst(); return show(v) }

    private fun visit(address: String): ToolResult {
        val p = web.get(if (Regex("(?i)^https?://").containsMatchIn(address)) address else "https://$address")
        val r = Reader.of(p)
        if (r.parts.isEmpty()) return ToolResult.ok("${r.title} opened, but it has no text I can show. Some sites only work in a full browser.")
        return push(View(p.url, r))
    }

    private fun search(q: String): ToolResult {
        if (q.isBlank()) return ToolResult.error("What should I search for?")
        val p = web.get("https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrlimit=6&prop=extracts&exintro=1&explaintext=1&exsentences=3&exlimit=6&format=json&gsrsearch=" + URLEncoder.encode(q, "UTF-8"))
        val answer = Json.parseToJsonElement(p.body).jsonObject
        if ("query" !in answer && "batchcomplete" !in answer) return ToolResult.ok("Wikipedia's search didn't answer properly. Please try again.")
        val hits = answer["query"]?.jsonObject?.get("pages")?.jsonObject?.values.orEmpty().map { it.jsonObject }
            .sortedBy { it["index"]?.jsonPrimitive?.content?.toIntOrNull() ?: 99 }
        if (hits.isEmpty()) return ToolResult.ok("I found nothing for \"$q\" on Wikipedia.")
        val titles = hits.map { it["title"]!!.jsonPrimitive.content }
        val about = hits.first()["extract"]?.jsonPrimitive?.content.orEmpty().replace(Regex("\\s+"), " ").trim().take(420)
        val links = titles.map { it to "https://en.wikipedia.org/wiki/" + URLEncoder.encode(it.replace(' ', '_'), "UTF-8") }
        val blocks = listOf(Card.Page.Block("link", titles[0], 1), Card.Page.Block("p", about)).filter { it.text.isNotEmpty() } + titles.drop(1).mapIndexed { i, t -> Card.Page.Block("link", t, i + 2) }
        return push(View(p.url, Reader("Results for $q", listOf(Reader.Part(blocks, links)))))
    }

    private fun show(v: View): ToolResult {
        val r = v.page; val part = r.parts[v.part]; val isSearch = "/w/api.php" in v.url
        val spoken = if (isSearch) "${r.title}. First: ${part.links.first().first}." else r.title + (if (v.part > 0) ", part ${v.part + 1}." else ".")
        val data = buildMap {
            put("text", JsonPrimitive(part.blocks.filter { it.link == null }.joinToString("\n") { it.text }))
            put(if (isSearch) "results" else "links", JsonArray(part.links.mapIndexed { i, l -> JsonPrimitive("${i + 1}. ${l.first}") }))
        }
        return ToolResult.ok(spoken, JsonObject(data), cards(v))
    }

    private fun cards(v: View): List<Card> = buildList {
        val r = v.page; val part = r.parts[v.part]; val isSearch = "/w/api.php" in v.url
        val host = if (isSearch) "Wikipedia search" else URI(v.url).host.removePrefix("www.")
        add(Card.Page(r.title, host, part.blocks, v.part + 1, r.parts.size))
        if (v.part + 1 < r.parts.size) add(Card.Action("Read more", utterance = "read more"))
        if (history.size > 1) add(Card.Action("Back", utterance = "go back"))
        val inPage = part.blocks.mapNotNull { it.link }.toSet()
        part.links.forEachIndexed { i, l -> if (i + 1 !in inPage) add(Card.Action("${i + 1}. ${l.first.take(40)}", utterance = "open link ${i + 1}")) }
    }
}
