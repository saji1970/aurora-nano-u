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
                val q = args.str("query")?.takeIf { it.isNotBlank() && it.lowercase() !in setOf("newest", "latest", "last", "video", "next") }
                val f = if (q == null) all.getOrElse(at) { all.first() } else all.filter { overlap(q, it.nameWithoutExtension) > 0 }.maxByOrNull { overlap(q, it.nameWithoutExtension) }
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

/** A reading view of a web page: its title, its text in lens-sized parts, and numbered links. No scripts run and nothing is stored. */
class Reader(val title: String, val parts: List<String>, val links: List<Pair<String, String>>) {
    companion object {
        private val I = setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
        private val JUNK = Regex("<!--.*?-->|<(script|style|noscript|svg|nav|footer|header|form|template|iframe|aside|button|select)\\b.*?</\\1\\s*>", I)
        private val BLOCK = Regex("</?(p|div|h[1-6]|li|ul|ol|br|tr|table|section|article|main|blockquote|dd|dt|figure|figcaption)\\b[^>]*>", I)
        private val NAMED = mapOf("amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to " ", "ndash" to "–", "mdash" to "—", "rsquo" to "’", "lsquo" to "‘",
            "ldquo" to "“", "rdquo" to "”", "hellip" to "…", "eacute" to "é", "pound" to "£", "euro" to "€", "copy" to "©", "middot" to "·", "bull" to "•", "deg" to "°")

        private fun decode(s: String) = Regex("&(#x?[0-9a-fA-F]+|\\w+);").replace(s) { m ->
            val e = m.groupValues[1]
            if (e[0] == '#') (if (e[1] in "xX") e.drop(2).toIntOrNull(16) else e.drop(1).toIntOrNull())?.takeIf { Character.isValidCodePoint(it) }?.let { String(Character.toChars(it)) } ?: " "
            else NAMED[e] ?: m.value
        }
        private fun plain(html: String) = decode(html.replace(Regex("<[^>]*>"), "")).replace(Regex("[ \\t\\u00a0]+"), " ").trim()

        fun of(p: WebPage): Reader {
            val host = URI(p.url).host.removePrefix("www.")
            if ("html" !in p.type) return Reader(host, split(listOf(p.body.take(200_000))), emptyList())
            val title = Regex("<title[^>]*>(.*?)</title>", I).find(p.body)?.let { plain(it.groupValues[1]) }?.ifBlank { null } ?: host
            val whole = p.body.replace(JUNK, " ")
            val body = Regex("<main\\b.*</main>", I).find(whole)?.value ?: Regex("<body\\b.*", I).find(whole)?.value ?: whole
            val base = URI(p.url)
            val links = Regex("<a\\b[^>]*?href\\s*=\\s*[\"']([^\"'#]+)[^>]*>(.*?)</a>", I).findAll(body).mapNotNull { m ->
                val text = plain(m.groupValues[2]).replace('\n', ' ').take(70)
                val to = runCatching { base.resolve(decode(m.groupValues[1]).trim().replace(" ", "%20")) }.getOrNull()
                if (text.count { it.isLetter() } < 3 || to?.scheme !in setOf("http", "https")) null else text to to.toString()
            }.distinctBy { it.second }.take(40).toList()
            val blocks = body.replace(Regex("\\s+"), " ").replace(BLOCK, "\n").split('\n').map(::plain).filter { it.length > 1 }
            return Reader(title, split(blocks), links)
        }

        private fun split(blocks: List<String>, size: Int = 420): List<String> {
            val out = mutableListOf<String>(); val cur = StringBuilder()
            for (b in blocks) for (s in b.split(Regex("(?<=[.!?]) ")).flatMap { it.chunked(size) }) {
                if (cur.length + s.length > size && cur.isNotEmpty()) { out += cur.toString().trim(); cur.clear() }
                cur.append(s).append(if (s === b.split(Regex("(?<=[.!?]) ")).last()) '\n' else ' ')
                if (out.size > 200) return out
            }
            if (cur.isNotBlank()) out += cur.toString().trim()
            return out
        }
    }
}

/** The web browser: a reading view with numbered links, because full web pages don't fit on a lens. */
class BrowserApp(private val web: WebFetcher) : CapabilityProvider {
    private class View(val url: String, val page: Reader, var part: Int = 0)
    private val history = ArrayDeque<View>()

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult = try {
        when (capabilityId.substringAfterLast('.')) {
            "home" -> history.lastOrNull()?.let { show(it) } ?: ToolResult.ok("The browser is open. Say a website or something to search for.",
                cards = listOf(Card.Text("Web browser", "Try “search the web for solar eclipse” or “open website bbc.com”."), Card.Action("Open Wikipedia", utterance = "open website en.wikipedia.org")))
            "open" -> args.str("address").orEmpty().trim().let { a -> if (Regex("(?i)(https?://)?[^\\s/]+\\.[^\\s/]{2,}(/\\S*)?").matches(a)) visit(a) else search(a) }
            "search" -> search(args.str("query").orEmpty().trim())
            "link" -> {
                val l = history.lastOrNull()?.page?.links; val n = (args.num("number") ?: 0.0).toInt()
                if (l == null) ToolResult.ok("No web page is open.") else l.getOrNull(n - 1)?.let { visit(it.second) } ?: ToolResult.ok("There is no link $n on this page.")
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
    } catch (e: java.io.IOException) { ToolResult.ok("The website didn't answer.")
    } catch (e: IllegalArgumentException) { ToolResult.ok("I can't open that: ${e.message}.")
    } catch (e: IllegalStateException) { ToolResult.ok("I couldn't open it: ${e.message}.") }

    private fun push(v: View): ToolResult { history.addLast(v); while (history.size > 20) history.removeFirst(); return show(v) }

    private fun visit(address: String): ToolResult {
        val p = web.get(if (Regex("(?i)^https?://").containsMatchIn(address)) address else "https://$address")
        val r = Reader.of(p)
        if (r.parts.isEmpty() && r.links.isEmpty()) return ToolResult.ok("${r.title} opened, but it has no text I can show. Some sites only work in a full browser.")
        return push(View(p.url, r))
    }

    private fun search(q: String): ToolResult {
        if (q.isBlank()) return ToolResult.error("What should I search for?")
        val p = web.get("https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrlimit=6&prop=extracts&exintro=1&explaintext=1&exsentences=3&exlimit=6&format=json&gsrsearch=" + URLEncoder.encode(q, "UTF-8"))
        val hits = Json.parseToJsonElement(p.body).jsonObject["query"]?.jsonObject?.get("pages")?.jsonObject?.values.orEmpty().map { it.jsonObject }
            .sortedBy { it["index"]?.jsonPrimitive?.content?.toIntOrNull() ?: 99 }
        if (hits.isEmpty()) return ToolResult.ok("I found nothing for \"$q\" on Wikipedia.")
        val titles = hits.map { it["title"]!!.jsonPrimitive.content }
        val about = hits.first()["extract"]?.jsonPrimitive?.content.orEmpty().replace(Regex("\\s+"), " ").trim().take(420)
        return push(View(p.url, Reader("Results for $q", listOf(about), titles.map { it to "https://en.wikipedia.org/wiki/" + URLEncoder.encode(it.replace(' ', '_'), "UTF-8") })))
    }

    private fun show(v: View): ToolResult {
        val r = v.page; val text = r.parts.getOrElse(v.part) { "" }
        val isSearch = r.title.startsWith("Results for ") && "/w/api.php" in v.url
        val spoken = if (isSearch) "${r.title}. First: ${r.links.first().first}." else r.title + (if (v.part > 0) ", part ${v.part + 1}." else ".")
        val data = buildMap { put("text", JsonPrimitive(text)); if (isSearch) put("results", JsonArray(r.links.mapIndexed { i, l -> JsonPrimitive("${i + 1}. ${l.first}") })) }
        return ToolResult.ok(spoken, JsonObject(data), cards(v, isSearch))
    }

    private fun cards(v: View, isSearch: Boolean = false): List<Card> = buildList {
        val r = v.page; val host = if (isSearch) "Wikipedia search" else URI(v.url).host.removePrefix("www.")
        if (isSearch && r.parts.first().isNotEmpty()) add(Card.Text(r.links.first().first, r.parts.first(), "Wikipedia"))
        if (!isSearch) r.parts.getOrNull(v.part)?.let { add(Card.Text("${r.title} · ${v.part + 1} of ${r.parts.size}", it, "Web browser · $host")) }
        if (!isSearch && v.part + 1 < r.parts.size) add(Card.Action("Read more", utterance = "read more"))
        r.links.take(if (isSearch) 6 else 12).forEachIndexed { i, l -> add(Card.Action("${i + 1}. ${l.first}", utterance = "open link ${i + 1}", source = if (isSearch) "Wikipedia search" else null)) }
        if (history.size > 1) add(Card.Action("Back", utterance = "go back"))
    }
}
