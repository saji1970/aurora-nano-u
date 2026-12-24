package com.aurora.agent.sim

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.roundToInt

/**
 * A small made-up town, so the GPS app can plan real routes with no internet
 * and without sending anyone's location to a map service. Positions are in
 * metres: x grows to the east, y to the north.
 */
object PracticeTown {
    data class Point(val x: Double, val y: Double)
    data class Place(val name: String, val kind: String, val words: List<String>, val node: Int)
    data class Road(val a: Int, val b: Int, val street: String)
    data class Step(val text: String, val arrow: String, val metres: Double)
    data class Route(val nodes: List<Int>, val steps: List<Step>, val metres: Double)

    private val XS = listOf(0.0, 180.0, 360.0, 540.0)
    private val YS = listOf(0.0, 150.0, 300.0, 450.0)
    val nodes: List<Point> = YS.flatMap { y -> XS.map { x -> Point(x, y) } } // node = row * 4 + column

    val roads: List<Road> = buildList {
        val across = listOf("River Street", "Market Street", "King Street", "Park Road")
        val up = listOf("Mill Lane", "Church Street", "Station Road", "Hill Street")
        for (r in 0..3) for (c in 0..2) if (!(r == 2 && c == 1)) add(Road(r * 4 + c, r * 4 + c + 1, across[r])) // gap: the canal
        for (c in 0..3) for (r in 0..2) add(Road(r * 4 + c, (r + 1) * 4 + c, up[c]))
        add(Road(5, 10, "Canal Path"))
    }

    val places = listOf(
        Place("Home", "home", listOf("house"), 0),
        Place("Bridge Bus Stop", "bus stop", listOf("bus"), 1),
        Place("Fresh Market", "supermarket", listOf("grocery", "groceries", "shop", "store", "food"), 2),
        Place("River Hotel", "hotel", listOf("hostel"), 3),
        Place("Office", "office", listOf("work"), 4),
        Place("Blue Door Cafe", "cafe", listOf("coffee", "café", "tea"), 5),
        Place("Green Cross Pharmacy", "pharmacy", listOf("chemist", "medicine", "drugstore"), 6),
        Place("City Bank", "bank", listOf("atm", "cash", "money"), 7),
        Place("Library", "library", listOf("books"), 8),
        Place("Hilltop School", "school", listOf("college"), 9),
        Place("Luna Pizza", "restaurant", listOf("food", "dinner", "lunch", "eat"), 10),
        Place("Corner Cafe", "cafe", listOf("coffee", "café", "tea"), 11),
        Place("Town Hospital", "hospital", listOf("doctor", "clinic", "emergency"), 12),
        Place("City Park", "park", listOf("garden", "playground"), 13),
        Place("Museum", "museum", listOf("art", "gallery"), 14),
        Place("Central Station", "train station", listOf("station", "train", "railway"), 15),
    )

    fun dist(a: Point, b: Point) = hypot(a.x - b.x, a.y - b.y)
    private fun len(r: Road) = dist(nodes[r.a], nodes[r.b])
    private fun words(s: String) = s.lowercase().split(Regex("[^\\p{L}0-9]+")).filter { it.isNotEmpty() && it !in setOf("the", "a", "an", "nearest", "to", "place", "nearby") }

    /** Places matching a name or kind, nearest first; a full name match comes before a kind match. */
    fun find(query: String, from: Int): List<Place> {
        val q = words(query)
        if (q.isEmpty()) return emptyList()
        return places.map { p ->
            val name = words(p.name); val all = name + words(p.kind) + p.words
            val hits = q.count { w -> all.any { it == w || it + "s" == w || it == w + "s" } }
            Triple(p, if (q.all { it in name }) hits + 10 else hits, route(from, p.node).metres)
        }.filter { it.second > 0 }.let { l -> val best = l.maxOfOrNull { it.second }; l.filter { it.second == best } }
            .sortedBy { it.third }.map { it.first }
    }

    /** Shortest path (Dijkstra) plus spoken steps. */
    fun route(from: Int, to: Int): Route {
        val best = DoubleArray(nodes.size) { Double.MAX_VALUE }; best[from] = 0.0
        val via = arrayOfNulls<Road>(nodes.size)
        val open = nodes.indices.toMutableSet()
        while (open.isNotEmpty()) {
            val n = open.minBy { best[it] }; open -= n
            for (r in roads) {
                val o = if (r.a == n) r.b else if (r.b == n) r.a else continue
                if (best[n] + len(r) < best[o]) { best[o] = best[n] + len(r); via[o] = r }
            }
        }
        val path = ArrayDeque(listOf(to)); val used = ArrayDeque<Road>()
        while (path.first() != from) { val r = via[path.first()]!!; used.addFirst(r); path.addFirst(if (r.a == path.first()) r.b else r.a) }

        val steps = mutableListOf<Step>()
        var i = 0; var heading: Double? = null
        while (i < used.size) {
            val start = nodes[path[i]]; val street = used[i].street; val first = nodes[path[i + 1]]
            var metres = 0.0
            while (i < used.size && used[i].street == street) { metres += len(used[i]); i++ }
            val h = Math.toDegrees(atan2(first.x - start.x, first.y - start.y)) // 0 = north, clockwise
            val m = "${metres.roundToInt()} metres"
            val turn = heading?.let { ((h - it + 540) % 360) - 180 }
            steps += when {
                turn == null -> Step("Head ${compass(h)} on $street for $m", "↑", metres)
                abs(turn) < 20 -> Step("Continue onto $street for $m", "↑", metres)
                turn > 0 -> Step("Turn ${if (turn < 60) "slightly " else ""}right onto $street for $m", if (turn < 60) "↗" else "→", metres)
                else -> Step("Turn ${if (turn > -60) "slightly " else ""}left onto $street for $m", if (turn > -60) "↖" else "←", metres)
            }
            val a = nodes[path[i - 1]]; val b = nodes[path[i]]
            heading = Math.toDegrees(atan2(b.x - a.x, b.y - a.y))
        }
        return Route(path.toList(), steps, best[to])
    }

    private fun compass(h: Double) = listOf("north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west")[(((h + 382.5) % 360) / 45).toInt() % 8]

    /** The point [metres] along a route. */
    fun along(route: Route, metres: Double): Point {
        var left = metres
        route.nodes.zipWithNext { a, b ->
            val p = nodes[a]; val q = nodes[b]; val d = dist(p, q)
            if (left <= d) return Point(p.x + (q.x - p.x) * left / d, p.y + (q.y - p.y) * left / d)
            left -= d
        }
        return nodes[route.nodes.last()]
    }

    /** The map as the lens draws it: bright lines on black, because black is see-through. */
    fun svg(me: Point, route: Route?): String = buildString {
        fun sx(p: Point) = "%.1f".format(java.util.Locale.ROOT, 50 + p.x * 0.92)
        fun sy(p: Point) = "%.1f".format(java.util.Locale.ROOT, 275 - p.y * 0.52)
        append("""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 310" font-family="system-ui,sans-serif" font-size="12">""")
        for (r in roads) append("""<path d="M${sx(nodes[r.a])} ${sy(nodes[r.a])}L${sx(nodes[r.b])} ${sy(nodes[r.b])}" stroke="#4a6478" stroke-width="5" stroke-linecap="round"/>""")
        route?.let { rt ->
            append("""<polyline points="${rt.nodes.joinToString(" ") { sx(nodes[it]) + "," + sy(nodes[it]) }}" fill="none" stroke="#5ee0ff" stroke-width="7" stroke-linejoin="round" stroke-linecap="round"/>""")
        }
        for (p in places) {
            val n = nodes[p.node]; val target = route?.nodes?.last() == p.node
            append("""<circle cx="${sx(n)}" cy="${sy(n)}" r="${if (target) 8 else 4}" fill="${if (target) "#ffb454" else "#b8cddc"}"/>""")
            append("""<text x="${sx(n)}" y="${sy(n).toDouble() - 11}" text-anchor="middle" stroke="#000" stroke-width="4" paint-order="stroke" fill="${if (target) "#ffb454" else "#d5e5f0"}">${p.name}</text>""")
        }
        append("""<circle cx="${sx(me)}" cy="${sy(me)}" r="13" fill="#5ee0ff" opacity=".3"/><circle cx="${sx(me)}" cy="${sy(me)}" r="7" fill="#fff" stroke="#138fb5" stroke-width="3"/></svg>""")
    }
}
