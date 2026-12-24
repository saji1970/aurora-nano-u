package com.aurora.agent.sim

import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.Serializable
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
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt

/** Gets bytes from a map service. */
fun interface MapFetcher { fun get(url: String): ByteArray }

/**
 * GPS on a real street map. The wearer's place is either their real position,
 * used only after they turn it on, or a place they name to pretend to be in.
 * The simulator page draws the map from [state]. Places come from Photon and
 * routes from FOSSGIS, both free public servers with OpenStreetMap's data, which
 * therefore see what is looked up. Nothing is stored on disk. They ask for fair
 * use, so a search is sent only when the user asks, never while they type.
 *
 * @param streets show the real map also while no place is known yet, instead of the practice town
 */
class RealMap(private val fetch: MapFetcher = MapFetcher(::download), val streets: Boolean = false, private val clock: () -> Long = System::currentTimeMillis, env: Map<String, String> = System.getenv()) : CapabilityProvider {
    @Serializable data class Spot(val lat: Double, val lon: Double)
    /** A place on the map. [box] is south, west, north, east for anything bigger than a building. */
    @Serializable data class Pin(val name: String, val detail: String, val at: Spot, val zoom: Int = 17, val box: List<Double>? = null)
    /** What the page draws. [view] changes when the map should move; [line] is left out when the page already has [route]. */
    @Serializable data class State(
        val real: Boolean, val me: Spot?, val heading: Int, val view: Int, val pins: List<Pin>, val chosen: Pin?,
        val route: Int, val line: List<Spot>?, val to: String?, val turn: String?, val left: String?, val tiles: String,
    )
    private class Trip(val id: Int, val to: Pin, val line: List<Spot>, val steps: List<PracticeTown.Step>, val metres: Double, val cycle: Boolean, val start: Long) { val speed = if (cycle) 4.2 else 1.35 }
    private val json = Json { ignoreUnknownKeys = true }
    // The servers' owners may ask an app to move elsewhere, so the addresses can be changed without a new version.
    private val places = env["AURORA_PLACES_URL"] ?: "https://photon.komoot.io"
    private val routes = env["AURORA_ROUTES_URL"] ?: "https://routing.openstreetmap.de"
    private val tiles = env["AURORA_TILES_URL"] ?: "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
    @Volatile private var fixed: Spot? = null
    @Volatile private var real = false
    @Volatile private var trip: Trip? = null
    @Volatile private var pins = listOf<Pin>()
    @Volatile private var chosen: Pin? = null
    @Volatile private var view = 0
    @Volatile var heading = 0

    val on get() = streets || fixed != null

    /** The real position, or null when the user switches it off. */
    @Synchronized fun move(at: Spot?) {
        require(at == null || (at.lat in -85.0..85.0 && at.lon in -180.0..180.0)) { "that isn't a position" }
        if (at == null && !real) return
        if (at == null || !real) { trip = null; pins = emptyList(); chosen = null; view++ }
        fixed = at; real = at != null
    }

    /** A pretend wearer walks along the route by themselves, faster than in real life. */
    private fun here(): Spot? { val t = trip; return if (t == null || real) fixed else along(t.line, walked(t)) }
    private fun walked(t: Trip) = ((clock() - t.start) / 1000.0 * t.speed * GpsApp.SPEEDUP).coerceAtMost(t.metres)

    fun state(known: Int): State {
        val t = trip; val me = here()
        return State(real, me, heading, view, pins, chosen, t?.id ?: 0, t?.line?.takeIf { t.id != known }, t?.to?.name,
            if (t != null && me != null) ahead(t, me) else null, if (t != null && me != null) (t.metres - done(t, me)).coerceAtLeast(0.0).let { "${minutes(t, it)} min · ${short(it)}" } else null, tiles)
    }

    /** Things pressed on the map itself. Returns what to say. */
    fun press(what: String, words: String, near: Spot?, pin: Pin?): ToolResult = safely {
        when (what) {
            "search" -> { val hits = find(words, near ?: here()); pins = hits; chosen = hits.singleOrNull(); view++; if (hits.isEmpty()) ToolResult.ok("The map has no place called $words.") else ToolResult.ok(if (hits.size == 1) hits[0].name else "${hits.size} places found.") }
            "choose" -> { chosen = pin; if (pin == null) pins = emptyList() else view++; ToolResult.ok(pin?.name.orEmpty()) }
            "here" -> pretend(requireNotNull(pin))
            "route" -> go(requireNotNull(pin), false)
            "stop" -> stop()
            else -> ToolResult.error("unknown map command")
        }
    }

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = safely {
        val here = here()
        when (capabilityId.substringAfterLast('.')) {
            "where" -> if (here == null) ToolResult.ok("Here's the map. I don't know where you are yet. Press \"Use my real location\" on the map, or say \"pretend I'm in Lisbon\".", cards = listOf(map("Map"))) else where(here)
            "show" -> args.str("place").orEmpty().let { q -> find(q, here).firstOrNull()?.let { show(it); ToolResult.ok("Here's ${it.name}${it.detail.ifEmpty { null }?.let { d -> ", $d" }.orEmpty()}.", cards = listOf(map(it.name))) } ?: none(q) }
            "pretend" -> args.str("place").orEmpty().let { q -> find(q, null).firstOrNull()?.let(::pretend) ?: none(q) }
            "route" -> args.str("destination").orEmpty().let { q -> find(q, here ?: chosen?.at).firstOrNull()?.let { go(it, args.str("mode") == "cycle") } ?: none(q) }
            "nearby" -> nearby(here ?: chosen?.at, args.str("kind").orEmpty())
            "next" -> trip?.let { t -> val left = (t.metres - done(t, here!!)).coerceAtLeast(0.0); ToolResult.ok("${ahead(t, here)}. ${far(left)} left.", cards = listOf(map(ahead(t, here)))) }
                ?: ToolResult.ok("No route is running.")
            "stop" -> stop()
            else -> ToolResult.error("unknown GPS command")
        }
    }

    private fun safely(what: () -> ToolResult) = try { what() } catch (e: java.io.IOException) { ToolResult.error(if (e.message == ChromeView.NO_INTERNET) "there is no internet connection, so the map can't load" else "the map service can't be reached right now") }
    private fun none(q: String) = ToolResult.error("the map has no place called $q")
    private fun map(caption: String) = Card.StreetMap(caption)
    @Synchronized private fun show(p: Pin?) { pins = listOfNotNull(p); chosen = p; view++ }

    @Synchronized private fun stop(): ToolResult {
        if (trip == null) return ToolResult.ok("No route is running.")
        fixed = here(); trip = null; show(null); return ToolResult.ok("Directions stopped.", cards = listOf(map("Map")))
    }

    @Synchronized private fun pretend(p: Pin): ToolResult {
        if (real) return ToolResult.ok("Your real location is on. Turn it off first, then I can pretend you're in ${p.name}.")
        trip = null; fixed = p.at; show(null); return ToolResult.ok("Pretending you're in ${p.name}${p.detail.ifEmpty { null }?.let { ", $it" }.orEmpty()}.", cards = listOf(map("Pretending: ${p.name}")))
    }

    private fun where(here: Spot): ToolResult {
        val p = features("$places/reverse?lat=${n(here.lat)}&lon=${n(here.lon)}&lang=en").firstOrNull()
        val text = p?.let { listOf(it.name, it.detail).filter(String::isNotEmpty).joinToString(", ") } ?: "a spot without an address"
        if (trip == null) show(null) else view++
        return ToolResult.ok(if (real) "You're near $text." else "In this pretend location, you're near $text.", cards = listOf(map("Near $text")))
    }

    // ---- places ------------------------------------------------------------------------------

    /** Best matches first; for a kind of place, such as "pharmacy", the nearest first. */
    private fun find(q: String, near: Spot?): List<Pin> {
        val words = q.trim().replace(Regex("^(?:(?:the|a|an|nearest|closest) )+", RegexOption.IGNORE_CASE), "").trim(); require(words.length in 1..200) { "name a place" }
        if (near != null) KINDS[words.lowercase().removeSuffix("s")]?.let { tag ->
            val hits = features("$places/reverse?lat=${n(near.lat)}&lon=${n(near.lon)}&radius=5&limit=20&lang=en&osm_tag=$tag").filter { it.name.isNotEmpty() }
            if (hits.isNotEmpty()) return hits.sortedBy { dist(near, it.at) }.distinctBy { it.name }.take(6)
        }
        val bias = near?.let { "&lat=${n(it.lat)}&lon=${n(it.lon)}" }.orEmpty()
        return features("$places/api?q=${URLEncoder.encode(words, "UTF-8")}&limit=6&lang=en$bias").distinctBy { it.name to it.detail }
    }

    private fun features(url: String) = get(url).jsonObject["features"]?.jsonArray.orEmpty().map { it.jsonObject }.map { f ->
        val p = f.getValue("properties").jsonObject; val c = f.getValue("geometry").jsonObject.getValue("coordinates").jsonArray
        val road = p.str("street")?.let { listOfNotNull(p.str("housenumber"), it).joinToString(" ") }
        val name = p.str("name") ?: road.orEmpty()
        // Photon gives west, north, east, south.
        val box = p["extent"]?.jsonArray?.map { it.jsonPrimitive.double }?.let { listOf(it[3], it[0], it[1], it[2]) }
        val detail = listOfNotNull(road, p.str("city") ?: p.str("county"), p.str("state").takeIf { p.str("city") == null }, p.str("country")).filter { it != name }.distinct().take(3).joinToString(", ")
        Pin(name, detail, Spot(c[1].jsonPrimitive.double, c[0].jsonPrimitive.double), when (p.str("type")) { "country" -> 5; "state" -> 7; "county" -> 9; "city" -> 12; "district", "locality" -> 14; else -> 17 }, box)
    }

    private fun nearby(at: Spot?, kind: String): ToolResult {
        if (at == null) return ToolResult.ok("I don't know where to look yet. Press \"Use my real location\" on the map, or say \"pretend I'm in Lisbon\".", cards = listOf(map("Map")))
        val hits = find(kind, at).filter { dist(at, it.at) < 10_000 }
        if (hits.isEmpty()) return ToolResult.ok("The map shows no $kind nearby.")
        pins = hits; chosen = null; view++
        return ToolResult.ok("The nearest is ${hits[0].name}, ${far(dist(at, hits[0].at))} away in a straight line.", JsonArray(hits.map { JsonPrimitive("${it.name} · ${short(dist(at, it.at))}") }), listOf(map("$kind nearby".replaceFirstChar { it.uppercase() })))
    }

    // ---- routes ------------------------------------------------------------------------------

    private fun go(to: Pin, cycle: Boolean): ToolResult {
        val here = here(); show(to)
        if (here == null) return ToolResult.ok("Here's ${to.name}. For directions I need to know where you are. Press \"Use my real location\" on the map, or say \"pretend I'm in Lisbon\".", cards = listOf(map(to.name)))
        val straight = dist(here, to.at)
        if (straight > 100_000) return ToolResult.ok("${to.name} is ${far(straight)} away, which is too far to ${if (cycle) "cycle" else "walk"}.", cards = listOf(map(to.name)))
        val way = if (cycle) "routed-bike/route/v1/bike" else "routed-foot/route/v1/foot"
        val r = get("$routes/$way/${n(here.lon)},${n(here.lat)};${n(to.at.lon)},${n(to.at.lat)}?steps=true&overview=full&geometries=geojson")
            .jsonObject["routes"]?.jsonArray?.firstOrNull()?.jsonObject ?: return ToolResult.error("there is no route to ${to.name}")
        val line = r.getValue("geometry").jsonObject.getValue("coordinates").jsonArray.map { Spot(it.jsonArray[1].jsonPrimitive.double, it.jsonArray[0].jsonPrimitive.double) }
        val steps = r.getValue("legs").jsonArray.flatMap { it.jsonObject.getValue("steps").jsonArray }.map { step(it.jsonObject) }.filter { it.metres >= 1 }
        val metres = r.getValue("distance").jsonPrimitive.double
        if (steps.isEmpty() || metres < ARRIVED) return ToolResult.ok("You're already at ${to.name}.", cards = listOf(map("You are at ${to.name}")))
        val t = synchronized(this) { if (!real) fixed = here; Trip(++trips, to, line, steps, metres, cycle, clock()).also { trip = it; view++ } }
        return ToolResult.ok("Going to ${to.name}, ${far(metres)}, about ${minutes(t, metres)} minutes. ${steps[0].text}.", JsonArray(steps.take(12).map { JsonPrimitive(it.text) }), listOf(map("${to.name} · ${short(metres)}")))
    }
    private var trips = 0
    private fun minutes(t: Trip, m: Double) = ceil(m / t.speed / 60).toInt()

    /** The point this many metres along the line. */
    private fun along(line: List<Spot>, metres: Double): Spot {
        var left = metres
        line.zipWithNext { a, b -> val d = dist(a, b); if (d > 0 && left <= d) return Spot(a.lat + (b.lat - a.lat) * left / d, a.lon + (b.lon - a.lon) * left / d); left -= d }
        return line.last()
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
            if (left < s.metres) { val next = t.steps.getOrNull(i + 1); val m = short(s.metres - left); return if (next == null) "↑ $m to ${t.to.name}" else "${next.arrow} in $m: ${next.text.substringBefore(" for ")}" }
            left -= s.metres
        }
        return "Arriving at ${t.to.name}"
    }

    @Synchronized fun live(): Live {
        val t = trip ?: return Live(); val here = here() ?: return Live()
        if (dist(here, t.line.last()) < ARRIVED) { fixed = here; trip = null; return Live(events = listOf("You've arrived at ${t.to.name}.")) }
        return Live(nav = ahead(t, here))
    }

    private fun get(url: String): JsonElement = json.parseToJsonElement(fetch.get(url).decodeToString())

    companion object {
        private const val ARRIVED = 25.0
        /** Everyday words for kinds of places, as OpenStreetMap files them. */
        private val KINDS = listOf(
            "amenity:cafe" to "cafe|café|coffee|coffee shop", "amenity:restaurant" to "restaurant|food|somewhere to eat|place to eat", "amenity:pharmacy" to "pharmacy|pharmacie|chemist|drugstore",
            "amenity:bank" to "bank", "amenity:atm" to "atm|cash machine", "amenity:hospital" to "hospital", "amenity:fuel" to "petrol station|gas station|fuel", "amenity:parking" to "parking|car park",
            "amenity:toilets" to "toilet|restroom|bathroom", "amenity:library" to "library|librarie", "amenity:pub" to "pub", "amenity:bar" to "bar", "amenity:school" to "school", "amenity:police" to "police|police station",
            "amenity:fast_food" to "fast food|takeaway", "shop:supermarket" to "supermarket|grocery|grocery store|grocerie", "shop:bakery" to "bakery|bakerie", "tourism:hotel" to "hotel", "tourism:museum" to "museum",
            "leisure:park" to "park", "railway:station" to "station|train station|railway station", "highway:bus_stop" to "bus stop",
        ).flatMap { (tag, words) -> words.split('|').map { it to tag } }.toMap()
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
