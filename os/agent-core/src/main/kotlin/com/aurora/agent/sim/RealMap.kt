package com.aurora.agent.sim

import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.net.HttpURLConnection
import java.net.URI
import java.net.URLEncoder
import java.util.Base64
import java.util.Locale
import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.tan

/** Gets bytes from a map service. */
fun interface MapFetcher { fun get(url: String): ByteArray }

/**
 * GPS with the user's real position, used only after they turn it on in the
 * simulator. Place names, routes and map pictures come from OpenStreetMap's
 * free public servers, which therefore see roughly where the user is and what
 * they look for. Nothing is stored on disk.
 */
class RealMap(private val fetch: MapFetcher = MapFetcher(::download)) : CapabilityProvider {
    data class Spot(val lat: Double, val lon: Double)
    private class Hit(val name: String, val at: Spot, val metres: Double)
    private class Trip(val to: String, val line: List<Spot>, val steps: List<PracticeTown.Step>, val metres: Double, val cycle: Boolean)
    private val json = Json { ignoreUnknownKeys = true }
    @Volatile private var me: Spot? = null
    @Volatile private var trip: Trip? = null
    @Volatile var heading = 0

    val on get() = me != null
    @Synchronized fun move(at: Spot?) {
        require(at == null || (at.lat in -85.0..85.0 && at.lon in -180.0..180.0)) { "that isn't a position" }
        me = at; if (at == null) { trip = null; tiles.clear() }
    }

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        val here = me ?: return ToolResult.error("real location is off")
        return try {
            when (capabilityId.substringAfterLast('.')) {
                "where" -> where(here)
                "route" -> route(here, args.str("destination").orEmpty(), args.str("mode") == "cycle")
                "nearby" -> nearby(here, args.str("kind").orEmpty())
                "next" -> trip?.let { t -> val left = (t.metres - done(t, here)).coerceAtLeast(0.0); ToolResult.ok("${ahead(t, here)}. ${far(left)} left.", cards = listOf(Card.Glance(short(left), "left to ${t.to}"), map(ahead(t, here)))) }
                    ?: ToolResult.ok("No route is running.")
                "stop" -> if (trip == null) ToolResult.ok("No route is running.") else { trip = null; ToolResult.ok("Directions stopped.") }
                else -> ToolResult.error("unknown GPS command")
            }
        } catch (e: java.io.IOException) { ToolResult.error("the map service can't be reached right now") }
    }

    private fun where(here: Spot): ToolResult {
        val o = get("https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=18&lat=${n(here.lat)}&lon=${n(here.lon)}").jsonObject
        val a = o["address"]?.jsonObject ?: return ToolResult.ok("The map has no address for this spot.", cards = listOf(map("You are here")))
        fun part(vararg k: String) = k.firstNotNullOfOrNull { a[it]?.jsonPrimitive?.contentOrNull }
        val street = listOfNotNull(part("house_number"), part("road", "pedestrian", "footway", "path")).joinToString(" ").ifEmpty { null }
        val text = listOfNotNull(street, part("suburb", "neighbourhood", "quarter"), part("city", "town", "village", "municipality", "county")).distinct().joinToString(", ").ifEmpty { "this spot" }
        return ToolResult.ok("You're near $text.", cards = listOf(map("Near $text")))
    }

    /** The map service answers with well-known places first, so look close by before looking further out. */
    private fun near(q: String, here: Spot) = search(q, here, true, 0.006).ifEmpty { search(q, here, true, 0.03) }

    private fun search(q: String, here: Spot, near: Boolean, dLat: Double = 0.03): List<Hit> {
        val dLon = dLat / cos(Math.toRadians(here.lat))
        val box = "&viewbox=${n(here.lon - dLon)},${n(here.lat + dLat)},${n(here.lon + dLon)},${n(here.lat - dLat)}" + if (near) "&bounded=1" else ""
        return get("https://nominatim.openstreetmap.org/search?format=jsonv2&limit=${if (near) 30 else 5}&q=${URLEncoder.encode(q, "UTF-8")}$box").jsonArray.map { it.jsonObject }.map { h ->
            val at = Spot(h.getValue("lat").jsonPrimitive.double, h.getValue("lon").jsonPrimitive.double)
            Hit(h.str("name")?.ifBlank { null } ?: h.str("display_name").orEmpty().substringBefore(","), at, dist(here, at))
        }.sortedBy { it.metres }
    }

    private fun nearby(here: Spot, kind: String): ToolResult {
        val hits = near(kind, here).distinctBy { it.name }.take(5)
        if (hits.isEmpty()) return ToolResult.ok("The map shows no $kind within about 3 kilometres.")
        return ToolResult.ok("The nearest is ${hits[0].name}, ${far(hits[0].metres)} away in a straight line.", cards = listOf(
            Card.ListCard("$kind nearby".replaceFirstChar { it.uppercase() }, hits.map { "${it.name} · ${short(it.metres)}" }),
            Card.Action("Directions to ${hits[0].name}", utterance = "navigate to ${hits[0].name}")))
    }

    private fun route(here: Spot, q: String, cycle: Boolean): ToolResult {
        val hit = near(q, here).ifEmpty { search(q, here, near = false) }.firstOrNull() ?: return ToolResult.error("the map has no place called $q")
        if (hit.metres > 100_000) return ToolResult.ok("${hit.name} is ${far(hit.metres)} away, which is too far to ${if (cycle) "cycle" else "walk"}.")
        val way = if (cycle) "routed-bike/route/v1/bike" else "routed-foot/route/v1/foot"
        val r = get("https://routing.openstreetmap.de/$way/${n(here.lon)},${n(here.lat)};${n(hit.at.lon)},${n(hit.at.lat)}?steps=true&overview=full&geometries=geojson")
            .jsonObject["routes"]?.jsonArray?.firstOrNull()?.jsonObject ?: return ToolResult.error("there is no route to ${hit.name}")
        val line = r.getValue("geometry").jsonObject.getValue("coordinates").jsonArray.map { Spot(it.jsonArray[1].jsonPrimitive.double, it.jsonArray[0].jsonPrimitive.double) }
        val steps = r.getValue("legs").jsonArray.flatMap { it.jsonObject.getValue("steps").jsonArray }.map { step(it.jsonObject) }.filter { it.metres >= 1 }
        val metres = r.getValue("distance").jsonPrimitive.double
        if (steps.isEmpty() || metres < ARRIVED) return ToolResult.ok("You're already at ${hit.name}.", cards = listOf(map("You are at ${hit.name}")))
        val t = Trip(hit.name, line, steps, metres, cycle); trip = t
        val min = ceil(metres / (if (cycle) 4.2 else 1.35) / 60).toInt()
        return ToolResult.ok("Going to ${t.to}, ${far(metres)}, about $min minutes. ${steps[0].text}.", JsonArray(steps.take(12).map { JsonPrimitive(it.text) }),
            listOf(map("${t.to} · ${short(metres)} · $min min"), Card.ListCard("Directions", steps.take(12).map { "${it.arrow} ${it.text}" })))
    }

    private fun step(s: JsonObject): PracticeTown.Step {
        val m = s.getValue("distance").jsonPrimitive.double; val man = s.getValue("maneuver").jsonObject
        val road = s.str("name")?.ifBlank { null }; val on = road?.let { " onto $it" }.orEmpty(); val f = " for ${far(m)}"
        val dir = man.str("modifier").orEmpty()
        val arrow = when { "uturn" in dir -> "↶"; dir == "slight left" -> "↖"; dir == "slight right" -> "↗"; "left" in dir -> "←"; "right" in dir -> "→"; else -> "↑" }
        val text = when {
            man.str("type") == "depart" -> "Head ${PracticeTown.compass(man["bearing_after"]?.jsonPrimitive?.double ?: 0.0)}${road?.let { " on $it" }.orEmpty()}"
            "roundabout" in man.str("type").orEmpty() || man.str("type") == "rotary" -> "Cross the roundabout$on"
            "uturn" in dir -> "Turn around$on"
            "left" in dir || "right" in dir -> "Turn ${dir.replace("slight", "slightly")}$on"
            else -> "Continue$on"
        }
        return PracticeTown.Step(text + f, if (man.str("type") == "depart") "↑" else arrow, m)
    }

    /** Metres along the route to the point on it that is closest to the wearer. */
    private fun done(t: Trip, here: Spot): Double {
        var best = Double.MAX_VALUE; var at = 0.0; var sum = 0.0
        t.line.zipWithNext { a, b ->
            val k = cos(Math.toRadians(a.lat)); val bx = (b.lon - a.lon) * k; val by = b.lat - a.lat; val px = (here.lon - a.lon) * k; val py = here.lat - a.lat
            val len2 = bx * bx + by * by; val f = if (len2 == 0.0) 0.0 else ((px * bx + py * by) / len2).coerceIn(0.0, 1.0)
            val d = hypot(px - f * bx, py - f * by); val m = dist(a, b)
            if (d < best) { best = d; at = sum + f * m }
            sum += m
        }
        return at
    }
    private fun ahead(t: Trip, here: Spot): String {
        var left = done(t, here)
        t.steps.forEachIndexed { i, s ->
            if (left < s.metres) { val next = t.steps.getOrNull(i + 1); val m = short(s.metres - left); return if (next == null) "↑ $m to ${t.to}" else "${next.arrow} in $m: ${next.text.substringBefore(" for ")}" }
            left -= s.metres
        }
        return "Arriving at ${t.to}"
    }

    @Synchronized fun live(): Live {
        val t = trip ?: return Live(); val here = me ?: return Live()
        if (dist(here, t.line.last()) < ARRIVED) { trip = null; return Live(events = listOf("You've arrived at ${t.to}.")) }
        return Live(nav = ahead(t, here))
    }

    // ---- the map picture ---------------------------------------------------------------------

    private fun map(caption: String) = Card.Image("/map.svg", caption)
    private val tiles = object : LinkedHashMap<String, String>(64, .75f, true) { override fun removeEldestEntry(e: Map.Entry<String, String>) = size > 200 }

    @Synchronized fun svg(): String {
        val here = me ?: return "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"; val t = trip
        val shown = (t?.line.orEmpty() + here)
        fun x(p: Spot, z: Int) = (p.lon + 180) / 360 * (256 shl z)
        fun y(p: Spot, z: Int) = (1 - asinh(tan(Math.toRadians(p.lat))) / PI) / 2 * (256 shl z)
        val z = (16 downTo 3).firstOrNull { z -> shown.maxOf { x(it, z) } - shown.minOf { x(it, z) } < W - 60 && shown.maxOf { y(it, z) } - shown.minOf { y(it, z) } < H - 60 } ?: 3
        val left = (shown.maxOf { x(it, z) } + shown.minOf { x(it, z) }) / 2 - W / 2; val top = (shown.maxOf { y(it, z) } + shown.minOf { y(it, z) }) / 2 - H / 2
        fun px(p: Spot) = "%.1f,%.1f".format(Locale.ROOT, x(p, z) - left, y(p, z) - top)
        return buildString {
            // Inverted, because on the lens black is see-through and bright colours are drawn.
            append("""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $W $H" font-family="system-ui,sans-serif"><g style="filter:invert(1) hue-rotate(180deg) brightness(.85)">""")
            for (tx in floor(left / 256).toInt()..floor((left + W) / 256).toInt()) for (ty in floor(top / 256).toInt()..floor((top + H) / 256).toInt()) {
                if (ty !in 0 until (1 shl z)) continue
                val key = "$z/${Math.floorMod(tx, 1 shl z)}/$ty"
                val img = tiles[key] ?: runCatching { Base64.getEncoder().encodeToString(fetch.get("https://tile.openstreetmap.org/$key.png")) }.getOrNull()?.also { tiles[key] = it } ?: continue
                append("""<image x="${"%.1f".format(Locale.ROOT, tx * 256 - left)}" y="${"%.1f".format(Locale.ROOT, ty * 256 - top)}" width="256.5" height="256.5" href="data:image/png;base64,$img"/>""")
            }
            append("</g>")
            t?.let { append("""<polyline points="${it.line.joinToString(" ", transform = ::px)}" fill="none" stroke="#5ee0ff" stroke-width="6" stroke-linejoin="round" stroke-linecap="round" opacity=".9"/>""") }
            t?.let { val (ex, ey) = px(it.line.last()).split(","); append("""<circle cx="$ex" cy="$ey" r="8" fill="#ffb454"/>""") }
            append(marker(px(here), heading))
            append("""<text x="${W - 6}" y="${H - 7}" text-anchor="end" font-size="11" fill="#d5e5f0" stroke="#000" stroke-width="3" paint-order="stroke">© OpenStreetMap contributors</text></svg>""")
        }
    }

    private fun get(url: String): JsonElement = json.parseToJsonElement(fetch.get(url).decodeToString())

    companion object {
        private const val W = 600
        private const val H = 310
        private const val ARRIVED = 25.0
        /** Five decimals is about one metre. */
        private fun n(d: Double) = "%.5f".format(Locale.ROOT, d)
        private fun far(m: Double) = if (m < 950) "${m.roundToInt()} metres" else "%.1f kilometres".format(Locale.ROOT, m / 1000)
        private fun short(m: Double) = if (m < 950) "${m.roundToInt()} m" else "%.1f km".format(Locale.ROOT, m / 1000)
        fun dist(a: Spot, b: Spot) = hypot((a.lon - b.lon) * cos(Math.toRadians((a.lat + b.lat) / 2)), a.lat - b.lat) * 111_195

        /** The wearer: a dot, with a cone towards where they are looking. */
        fun marker(at: String, heading: Int) = """<g transform="translate($at) rotate($heading)"><path d="M0 0L-17 -38A42 42 0 0 1 17 -38Z" fill="#5ee0ff" opacity=".4"/><circle r="13" fill="#5ee0ff" opacity=".3"/><circle r="7" fill="#fff" stroke="#138fb5" stroke-width="3"/></g>"""

        fun download(url: String): ByteArray {
            val c = (URI(url).toURL().openConnection() as HttpURLConnection).apply {
                connectTimeout = 6_000; readTimeout = 12_000
                setRequestProperty("User-Agent", "glasses-simulator/0.1 (Java)"); setRequestProperty("Accept-Language", "en")
            }
            try { if (c.responseCode != 200) throw java.io.IOException("error ${c.responseCode}"); return c.inputStream.use { it.readNBytes(8_000_000) } } finally { c.disconnect() }
        }
    }
}
