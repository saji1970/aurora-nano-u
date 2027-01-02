package com.aurora.agent.drone

import kotlinx.serialization.Serializable
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.random.Random

/**
 * A made-up drone over a made-up neighbourhood. It moves in real time whenever it is asked for its
 * [state], keeps inside a fence, and flies home by itself when the battery gets low.
 */
class SimDrone(private val clock: () -> Long = System::currentTimeMillis) : DroneLink {
    /** What the page draws. A block stands on [x],[y] (its middle), [w] wide east-west, [d] deep north-south and [h] high. */
    @Serializable data class Scene(val blocks: List<Block>, val trees: List<Block>, val size: Double = FENCE)
    @Serializable data class Block(val x: Double, val y: Double, val w: Double, val d: Double, val h: Double)
    /** Walks or drives up and down between two points; [speed] 0 stands still. */
    private class Mover(val id: Int, val kind: String, val a: Point, val b: Point, val speed: Double) {
        fun at(s: Double): Point {
            val len = hypot(b.x - a.x, b.y - a.y); if (speed == 0.0 || len == 0.0) return a
            val m = (s * speed) % (2 * len); val f = (if (m < len) m else 2 * len - m) / len
            return Point(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f)
        }
    }

    override val simulated = true
    val scene = build()
    private val movers = listOf(
        Mover(1, "Person", Point(-20.0, 58.0), Point(30.0, 58.0), 1.3), Mover(2, "Person", Point(62.0, 10.0), Point(62.0, 10.0), 0.0),
        Mover(3, "Person", Point(18.0, -60.0), Point(-35.0, -60.0), 1.1), Mover(4, "Vehicle", Point(-60.0, -70.0), Point(-60.0, 70.0), 5.0),
        Mover(5, "Vehicle", Point(56.0, -34.0), Point(56.0, -34.0), 0.0), Mover(6, "Person", Point(-4.0, 22.0), Point(4.0, 26.0), 0.6),
    )
    private var mode = "ground"
    private var x = 0.0; private var y = 0.0; private var z = 0.0; private var heading = 0.0; private var speed = 0.0
    private var goal = Triple(0.0, 0.0, 0.0); private var turnTo = 0.0
    private var battery = 100.0
    private var legs = listOf<Point>(); private var leg = 0; private var flown = 0.0; private var warned = false
    private val found = LinkedHashMap<Int, Thing>()
    private val events = mutableListOf<String>()
    private val started = clock(); private var last = started

    @Synchronized override fun state(): DroneState {
        advance()
        val seen = seenNow()
        return DroneState(mode, x, y, z, heading, speed, battery.toInt(), if (mode == "patrol") progress() else 0, seen, found.values.toList(),
            if (mode == "patrol") legs else emptyList(), events.toList()).also { events.clear() }
    }

    @Synchronized override fun takeOff(height: Double) {
        advance(); if (mode != "ground") return
        if (battery < 30) battery = 100.0 // a practice battery is swapped by itself
        found.clear(); warned = false; mode = "taking off"; goal = Triple(x, y, height.coerceIn(LOW, HIGH)); turnTo = heading
    }
    @Synchronized override fun land(): String? {
        advance(); if (mode == "ground") return null
        if (scene.blocks.any { abs(x - it.x) < it.w / 2 + 2 && abs(y - it.y) < it.d / 2 + 2 }) return "there is a building below. Move away from it, or bring the drone home"
        mode = "landing"; goal = Triple(x, y, 0.0); return null
    }
    @Synchronized override fun hold() { advance(); if (mode != "ground") { mode = "holding"; speed = 0.0; goal = Triple(x, y, z); turnTo = heading } }
    @Synchronized override fun goHome() { advance(); if (mode != "ground") { mode = "going home"; goal = Triple(0.0, 0.0, maxOf(z, LOW)); if (hypot(x, y) > 2) turnTo = bearing(-x, -y) } }
    @Synchronized override fun move(forward: Double, right: Double, up: Double): String? {
        advance(); val r = heading * PI / 180
        // From where it is going, so quick presses add up.
        val from = if (mode == "moving") goal else Triple(x, y, z)
        val nx = from.first + forward * sin(r) + right * cos(r); val ny = from.second + forward * cos(r) - right * sin(r); val nz = from.third + up
        goal = Triple(nx.coerceIn(-FENCE, FENCE), ny.coerceIn(-FENCE, FENCE), nz.coerceIn(LOW, HIGH)); mode = "moving"
        return if (goal.first != nx || goal.second != ny) "That's the edge of the flying area." else if (nz > HIGH) "It can't fly above ${HIGH.toInt()} metres." else if (nz < LOW) "${LOW.toInt()} metres is the lowest it flies, to stay above the roofs." else null
    }
    @Synchronized override fun face(degrees: Double) { advance(); if (mode == "patrol") hold(); turnTo = ((degrees % 360) + 360) % 360 }
    @Synchronized override fun patrol(side: Double) {
        advance(); val h = side.coerceIn(40.0, 2 * FENCE) / 2
        // Starts at the nearest corner and comes back to it.
        val corners = listOf(Point(-h, h), Point(h, h), Point(h, -h), Point(-h, -h)); val first = corners.indices.minBy { hypot(corners[it].x - x, corners[it].y - y) }
        legs = (0..4).map { corners[(first + it) % 4] }; leg = 0; flown = 0.0; found.clear(); mode = "patrol"
    }

    private fun progress() = if (leg == 0) 0 else (((leg - 1) + flown) / 4 * 100).toInt().coerceIn(0, 100)

    private fun advance() {
        val t = clock(); var left = ((t - last) / 1000.0).coerceIn(0.0, 600.0); var at = t - (left * 1000).toLong(); last = t
        while (left > 0) { val dt = minOf(left, 0.2); at += (dt * 1000).toLong(); step(dt); left -= dt; if (mode != "ground") for (s in seenNow(at)) found[s.id] = s }
    }
    private fun step(dt: Double) {
        if (mode == "ground") { speed = 0.0; return }
        battery = (battery - dt / 9).coerceAtLeast(0.0)
        if (battery < 25 && !warned && mode != "landing") { warned = true; events += "The drone's battery is low. It is coming home."; mode = "going home"; goal = Triple(0.0, 0.0, maxOf(z, LOW)); turnTo = bearing(-x, -y) }
        if (mode == "patrol") { val p = legs[leg]; goal = Triple(p.x, p.y, maxOf(z, LOW)); if (leg > 0) turnTo = outward(legs[leg - 1], p) }
        val dx = goal.first - x; val dy = goal.second - y; val away = hypot(dx, dy)
        val v = minOf(CRUISE, away / dt, 0.6 + away * 0.8); speed = if (away < 0.05) 0.0 else v
        if (away > 0) { x += dx / away * v * dt; y += dy / away * v * dt }
        val dz = goal.third - z; z += dz.coerceIn(-CLIMB * dt, CLIMB * dt)
        val turn = ((turnTo - heading + 540) % 360) - 180; heading = ((heading + turn.coerceIn(-TURN * dt, TURN * dt)) % 360 + 360) % 360
        val there = away < 0.5 && abs(dz) < 0.1
        when (mode) {
            "patrol" -> { if (leg > 0) { val a = legs[leg - 1]; flown = 1 - away / hypot(legs[leg].x - a.x, legs[leg].y - a.y) }
                if (away < 0.8) { flown = 0.0; if (++leg == legs.size) { mode = "holding"; goal = Triple(x, y, z); events += "Perimeter scan finished. ${count(found.values)}." } } }
            "going home" -> if (there) { mode = "landing"; goal = Triple(0.0, 0.0, 0.0) }
            "landing" -> if (there) { mode = "ground"; z = 0.0; speed = 0.0; events += "The drone has landed." }
            "taking off", "moving" -> if (there) mode = "holding"
        }
    }

    /** Anything inside the picture and not behind a building. */
    private fun seenNow(at: Long = last): List<Thing> = if (z < 2) emptyList() else movers.mapNotNull { m ->
        val p = m.at((at - started) / 1000.0); val far = hypot(p.x - x, p.y - y)
        val off = abs(((bearing(p.x - x, p.y - y) - heading + 540) % 360) - 180); val down = atan2(z, far) * 180 / PI
        if (far > SIGHT || off > 32 || down > TILT + 22 || hidden(p)) null else Thing(m.id, m.kind, p.x, p.y, hypot(far, z).toInt())
    }
    private fun hidden(p: Point) = (1..40).any { i -> val f = i / 41.0; val a = x + (p.x - x) * f; val b = y + (p.y - y) * f; val c = z * (1 - f); scene.blocks.any { c < it.h && abs(a - it.x) < it.w / 2 && abs(b - it.y) < it.d / 2 } }

    companion object {
        const val FENCE = 100.0; const val LOW = 14.0; const val HIGH = 60.0
        const val CRUISE = 8.0; const val CLIMB = 3.0; const val TURN = 60.0; const val SIGHT = 90.0
        /** The camera looks this many degrees below the horizon; the page draws it the same way. */
        const val TILT = 22.0
        fun bearing(dx: Double, dy: Double) = (atan2(dx, dy) * 180 / PI + 360) % 360
        private fun outward(a: Point, b: Point) = bearing((a.x + b.x) / 2, (a.y + b.y) / 2)
        fun count(l: Collection<Thing>): String {
            val p = l.count { it.kind == "Person" }; val v = l.count { it.kind == "Vehicle" }
            val parts = listOfNotNull(if (p > 0) "$p ${if (p == 1) "person" else "people"}" else null, if (v > 0) "$v ${if (v == 1) "vehicle" else "vehicles"}" else null)
            return if (parts.isEmpty()) "Nobody found" else parts.joinToString(" and ") + " found"
        }
        private fun build(): Scene {
            val r = Random(7); val blocks = mutableListOf<Block>(); val trees = mutableListOf<Block>()
            // Streets run along x or y = ±60; the take-off place stays clear.
            for (gx in listOf(-85, -38, -14, 14, 38, 85)) for (gy in listOf(-85, -38, -14, 14, 38, 85)) {
                if (abs(gx) < 20 && abs(gy) < 20) continue
                if (r.nextInt(5) == 0) repeat(3) { trees += Block(gx + r.nextDouble(-7.0, 7.0), gy + r.nextDouble(-7.0, 7.0), 4.0, 4.0, r.nextDouble(4.0, 8.0)) }
                else blocks += Block(gx + r.nextDouble(-2.0, 2.0), gy + r.nextDouble(-2.0, 2.0), r.nextDouble(9.0, 15.0), r.nextDouble(9.0, 15.0), r.nextDouble(4.0, 11.5))
            }
            for (i in -90..90 step 20) { if (abs(i) != 50 && abs(i) != 70) { trees += Block(i.toDouble(), 52.0, 3.0, 3.0, 5.0); trees += Block(i.toDouble(), -52.0, 3.0, 3.0, 5.0) } }
            return Scene(blocks, trees)
        }
    }
}
