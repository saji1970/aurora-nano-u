package com.aurora.agent.sim

import com.aurora.agent.ui.Card.Page.Block
import java.net.URI

/**
 * A reading view of a web page: headings, paragraphs, lists and links, in
 * lens-sized parts. No scripts run and nothing is stored.
 */
class Reader(val title: String, val parts: List<Part>) {
    /** One screen. Link numbers count from 1 on every screen, so "open link 2" means what the wearer sees. */
    class Part(val blocks: List<Block>, val links: List<Pair<String, String>>)

    private class Raw(var kind: String, val text: StringBuilder = StringBuilder(), val links: MutableList<Pair<String, String>> = mutableListOf(), var main: Boolean = false)

    companion object {
        private const val SIZE = 420
        private val RAWTEXT = setOf("script", "style", "noscript", "template", "iframe", "textarea", "svg", "math", "object", "video", "audio", "canvas")
        private val SKIP = setOf("nav", "footer", "form", "aside", "button", "select", "dialog")
        /** Containers that hold tools and side matter rather than the text itself. */
        private val SKIP_CLASS = Regex("(?:^|\\s)(?:navbox|infobox|sidebar|metadata|mw-editsection|reference|reflist|references|noprint|navigation-not-searchable|mw-jump-link|shortdescription|toc|catlinks|visually-hidden|visuallyhidden|sr-only|screen-reader-text|breadcrumbs?|vector-dropdown|mw-portlet|vector-page-toolbar|mw-indicators|cookie-banner)(?:\\s|$)", RegexOption.IGNORE_CASE)
        private val CONTAINERS = setOf("div", "span", "table", "section", "ul", "ol", "sup", "figure", "a")
        private val BLOCKS = setOf("p", "div", "ul", "ol", "br", "hr", "tr", "td", "th", "table", "section", "article", "main", "blockquote", "dd", "dt", "dl", "figure", "figcaption", "header", "pre", "body", "center", "address", "details", "summary", "caption")
        private val NAMED = mapOf("amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to " ", "ndash" to "–", "mdash" to "—", "rsquo" to "’", "lsquo" to "‘",
            "ldquo" to "“", "rdquo" to "”", "hellip" to "…", "eacute" to "é", "egrave" to "è", "aacute" to "á", "iacute" to "í", "oacute" to "ó", "uacute" to "ú", "ntilde" to "ñ", "ccedil" to "ç", "ouml" to "ö", "uuml" to "ü", "auml" to "ä",
            "pound" to "£", "euro" to "€", "yen" to "¥", "copy" to "©", "reg" to "®", "trade" to "™", "middot" to "·", "bull" to "•", "deg" to "°", "times" to "×", "frac12" to "½", "rarr" to "→", "larr" to "←",
            "raquo" to "»", "laquo" to "«", "thinsp" to " ", "ensp" to " ", "emsp" to " ", "shy" to "", "zwnj" to "", "zwj" to "", "lrm" to "", "rlm" to "")

        private fun decode(s: String) = if ('&' !in s) s else Regex("&(#[xX]?[0-9a-fA-F]+|\\w+);").replace(s) { m ->
            val e = m.groupValues[1]
            if (e[0] == '#') (if (e[1] in "xX") e.drop(2).toIntOrNull(16) else e.drop(1).toIntOrNull())?.takeIf { Character.isValidCodePoint(it) }?.let { String(Character.toChars(it)) } ?: " "
            else NAMED[e] ?: m.value
        }
        private fun tidy(s: CharSequence) = s.replace(Regex("[\\s\\u00a0\\u200b\\u2060\\ufeff]+"), " ").replace(Regex(" ([,.;:!?)])"), "$1").trim()

        /** Reads one tag from [at] (just after "<"). Quoted values may contain ">", which is why this isn't a pattern match. */
        private class Tag(val name: String, val closes: Boolean, val attrs: Map<String, String>, val end: Int)
        private fun tag(h: String, at: Int): Tag {
            var i = at; val closes = h[i] == '/'; if (closes) i++
            val s = i; while (i < h.length && !h[i].isWhitespace() && h[i] != '>' && h[i] != '/') i++
            val name = h.substring(s, i).lowercase(); val attrs = HashMap<String, String>()
            while (i < h.length && h[i] != '>') {
                if (h[i].isWhitespace() || h[i] == '/') { i++; continue }
                val k = i; i++; while (i < h.length && !h[i].isWhitespace() && h[i] !in "=>/") i++
                val key = h.substring(k, i).lowercase()
                var j = i; while (j < h.length && h[j].isWhitespace()) j++
                if (j >= h.length || h[j] != '=') { attrs[key] = ""; continue }
                i = j + 1; while (i < h.length && h[i].isWhitespace()) i++
                if (i >= h.length) break
                val v = if (h[i] == '"' || h[i] == '\'') { val e = h.indexOf(h[i], i + 1).let { if (it < 0) h.length else it }; h.substring(i + 1, e).also { i = minOf(e + 1, h.length) } }
                    else { val b = i; while (i < h.length && !h[i].isWhitespace() && h[i] != '>') i++; h.substring(b, i) }
                attrs.putIfAbsent(key, v)
            }
            return Tag(name, closes, attrs, minOf(i + 1, h.length))
        }

        fun of(p: WebPage): Reader {
            val base = URI(p.url); val host = base.host.removePrefix("www.")
            if ("html" !in p.type) return Reader(host, split(p.body.take(200_000).split(Regex("\\n\\s*\\n")).map { Raw("p", StringBuilder(tidy(it))) }.filter { it.text.isNotEmpty() }))
            val h = p.body; var title = ""; val out = mutableListOf(Raw("p")); var i = 0
            var skip: String? = null; var depth = 0       // inside something not worth showing
            var main = 0; var link: String? = null; var linkIn = out.last(); var linkAt = 0; var linkEnd = -1
            fun next(kind: String) { if (out.last().text.isBlank()) out[out.size - 1] = Raw(kind) else out += Raw(kind); out.last().main = main > 0; if (link != null && out.none { it === linkIn }) { linkIn = out.last(); linkAt = 0 } }
            fun endLink() {
                val to = link ?: return; link = null; linkEnd = out.last().text.length
                // A link around a whole story card belongs to its headline, or else to its first line of text.
                val inside = out.subList(out.indexOfLast { it === linkIn }.coerceAtLeast(0), out.size)
                fun words(b: Raw) = tidy(b.text.substring(if (b === linkIn) minOf(linkAt, b.text.length) else 0))
                val b = inside.firstOrNull { it.kind == "h" && words(it).isNotEmpty() } ?: inside.firstOrNull { words(it).any(Char::isLetter) } ?: return
                val words = words(b)
                val url = runCatching { base.resolve(decode(to).trim().replace(" ", "%20")) }.getOrNull()
                if (words.count { it.isLetter() } >= 3 && url?.scheme in setOf("http", "https")) b.links += words to url.toString()
            }
            while (i < h.length) {
                if (h[i] != '<') {
                    val e = h.indexOf('<', i).let { if (it < 0) h.length else it }
                    if (skip == null) out.last().text.append(decode(h.substring(i, e)))
                    i = e; continue
                }
                if (h.startsWith("<!--", i)) { i = h.indexOf("-->", i + 4).let { if (it < 0) h.length else it + 3 }; continue }
                val c = h.getOrNull(i + 1) ?: break
                if (c == '!' || c == '?') { i = h.indexOf('>', i).let { if (it < 0) h.length else it + 1 }; continue }
                if (!(c.isLetter() || c == '/' && h.getOrNull(i + 2)?.isLetter() == true)) { if (skip == null) out.last().text.append('<'); i++; continue }
                val t = tag(h, i + 1); i = t.end
                if (!t.closes && (t.name in RAWTEXT || t.name == "title")) {
                    if (h.getOrNull(t.end - 2) == '/') continue
                    val e = h.indexOf("</${t.name}", i, ignoreCase = true).let { if (it < 0) h.length else it }
                    if (t.name == "title" && title.isEmpty()) title = tidy(decode(h.substring(i, e)))
                    i = h.indexOf('>', e).let { if (it < 0) h.length else it + 1 }; continue
                }
                if (skip != null) { if (t.name == skip) { depth += if (t.closes) -1 else 1; if (depth == 0) skip = null }; continue }
                if (!t.closes) {
                    val hidden = t.name in CONTAINERS && ("hidden" in t.attrs || t.attrs["aria-hidden"] == "true" || Regex("display\\s*:\\s*none").containsMatchIn(t.attrs["style"].orEmpty()) || SKIP_CLASS.containsMatchIn(t.attrs["class"].orEmpty()))
                    if (hidden || t.name in SKIP || (t.name == "header" && main == 0)) { skip = t.name; depth = 1; if (t.name in BLOCKS) next("p"); continue }
                }
                when {
                    t.name == "main" || t.name == "article" -> { main = maxOf(0, main + if (t.closes) -1 else 1); next("p") }
                    t.name == "a" -> { endLink(); if (!t.closes) t.attrs["href"]?.takeIf { it.isNotBlank() && !it.startsWith("#") }?.let { link = it; if (linkEnd == out.last().text.length) out.last().text.append(' ') // two links side by side
                         linkIn = out.last(); linkAt = linkIn.text.length } }
                    t.name.length == 2 && t.name[0] == 'h' && t.name[1] in '1'..'6' -> next(if (t.closes) "p" else "h")
                    t.name == "li" -> next(if (t.closes) "p" else "li")
                    // A <p> or <div> right inside a list item or heading keeps its kind.
                    t.name in BLOCKS -> { val b = out.last(); if (b.text.isBlank() && !t.closes) Unit else next(if (b.kind == "li" && t.name == "br") "li" else "p") }
                }
            }
            endLink()
            var got = out.onEach { val s = tidy(it.text); it.text.setLength(0); it.text.append(s) }.filter { b -> b.text.any { it.isLetterOrDigit() } }
            got = got.filter { it.main }.takeIf { m -> m.sumOf { it.text.length } > 200 } ?: got
            val seen = HashSet<String>()
            got = got.filter { it.text.length > 1 && (it.text.length > 200 || seen.add(it.text.toString())) }
            // A block made only of links, such as a headline or a menu, becomes one row per link.
            got = got.flatMap { b ->
                if (b.links.isEmpty() || b.links.sumOf { it.first.length } < b.text.length - 3 * b.links.size) listOf(b)
                else b.links.map { l -> Raw("link", StringBuilder(l.first), mutableListOf(l)) }
            }
            // Scraps such as "2 hrs ago" and "Europe" share a line.
            got = got.fold(mutableListOf<Raw>()) { l, b ->
                fun scrap(x: Raw) = x.kind == "p" && x.links.isEmpty() && x.text.length < 30 && x.text.last().isLetterOrDigit()
                val before = l.lastOrNull(); if (before != null && scrap(b) && before.kind == "p" && before.links.isEmpty() && before.text.length < 60 && before.text.last().isLetterOrDigit()) before.text.append(" · ").append(b.text) else l += b
                l
            }
            val name = title.split(Regex(" [|–—-] ")).first().trim().takeIf { it.length >= 4 } ?: title
            if (got.size > 1 && got[0].kind == "h" && got[0].text.toString() == name) got = got.drop(1) // the title is shown above
            return Reader(name.ifEmpty { host }, split(got))
        }

        /** Fills screens block by block; long paragraphs break between sentences, and a heading stays with what follows it. */
        private fun split(raw: List<Raw>): List<Part> {
            val pieces = raw.flatMap { b ->
                if (b.text.length <= SIZE) listOf(b) else {
                    val out = mutableListOf<Raw>(); var cur = Raw(b.kind)
                    for (s in b.text.split(Regex("(?<=[.!?][\"”’)]?) ")).flatMap { it.chunked(SIZE) }) {
                        if (cur.text.isNotEmpty() && cur.text.length + s.length > SIZE) { out += cur; cur = Raw("p") }
                        if (cur.text.isNotEmpty()) cur.text.append(' ')
                        cur.text.append(s)
                    }
                    out += cur
                    for (l in b.links) out.firstOrNull { l.first in it.text }?.links?.add(l)
                    out
                }
            }
            val parts = mutableListOf<List<Raw>>(); var cur = mutableListOf<Raw>()
            for (b in pieces) {
                if (cur.isNotEmpty() && (cur.sumOf { it.text.length } + b.text.length > SIZE || cur.size >= 7)) {
                    val heads = cur.takeLastWhile { it.kind == "h" }.takeIf { it.size < cur.size }.orEmpty()
                    parts += cur.dropLast(heads.size); cur = heads.toMutableList()
                    if (parts.size >= 200) return parts.map(::part)
                }
                cur += b
            }
            if (cur.isNotEmpty()) parts += cur
            return parts.map(::part)
        }

        private fun part(raw: List<Raw>): Part {
            val links = mutableListOf<Pair<String, String>>()
            val blocks = raw.map { b -> if (b.kind == "link") { links += b.links.single(); Block("link", b.text.toString(), links.size) } else Block(b.kind, b.text.toString()) }
            // A few links from inside the text; the rest would only be clutter.
            raw.filter { it.kind != "link" }.flatMap { it.links }.distinctBy { it.second }.filter { l -> links.none { it.second == l.second } }.filter { it.first.length > 4 }.take(4).forEach { links += it }
            return Part(blocks, links)
        }
    }
}
