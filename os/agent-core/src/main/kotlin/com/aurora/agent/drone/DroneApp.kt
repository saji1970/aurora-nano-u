package com.aurora.agent.drone

import com.aurora.agent.agent.num
import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Flies a drone by voice, touchpad or head. Take-off asks first; stopping never does. */
class DroneApp(val drone: DroneLink, private val wearerHeading: () -> Int = { 0 }) : CapabilityProvider {
    /** The drone's camera turns with the wearer's head. */
    @Volatile var follow = false; private set
    /** Not lost when the state is read for another reason. */
    private val news = mutableListOf<String>()

    @Synchronized fun state(): DroneState {
        val s = read(); if (!s.flying) follow = false
        if (follow && s.mode != "patrol") drone.face(wearerHeading().toDouble())
        return s
    }
    private fun read() = drone.state().also { news += it.events }
    @Synchronized fun news(): List<String> { state(); return news.toList().also { news.clear() } }

    override fun prepare(capabilityId: String, args: JsonObject): CapabilityProvider.Prepared =
        if (capabilityId.endsWith(".take_off") && read().flying) CapabilityProvider.Prepared(args, say("The drone is already in the air.")) else CapabilityProvider.Prepared(args)

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        val s = read(); val what = capabilityId.substringAfterLast('.')
        if (!s.flying && what !in setOf("open", "take_off", "status", "stop")) return say("The drone is on the ground. Say \"launch the drone\" first.")
        if (what in setOf("move", "turn", "patrol", "home", "land", "stop")) follow = false
        return when (what) {
            "open" -> say(if (s.flying) "The drone is in the air." else "The drone is ready on the ground.")
            "take_off" -> { drone.takeOff(20.0); say("Taking off to 20 metres.") }
            "land" -> drone.land()?.let { say("I can't land here: $it.") } ?: say("Landing.")
            "stop" -> { drone.hold(); say(if (s.flying) "Stopped. The drone is holding its place." else "The drone is on the ground.") }
            "home" -> { drone.goHome(); say("The drone is coming home to land.") }
            "move" -> move(args.str("direction").orEmpty(), args.num("metres"))
            "turn" -> { val by = (args.num("degrees") ?: 45.0) * when (args.str("direction")) { "left" -> -1; "around" -> 0; else -> 1 }
                drone.face(s.heading + if (args.str("direction") == "around") 180.0 else by); say(if (args.str("direction") == "around") "Turning around." else "Turning ${args.str("direction")}.") }
            "patrol" -> { val side = (args.num("metres") ?: 60.0).coerceIn(40.0, 180.0); drone.patrol(side); say("Scanning the perimeter, ${side.toInt()} metres on each side.") }
            "look" -> { follow = (args["on"] as? JsonPrimitive)?.content != "false"; if (follow && s.mode == "patrol") drone.hold(); say(if (follow) "The drone now looks where you look. Turn your head." else "The drone no longer follows your head.") }
            "status" -> say(if (!s.flying) "The drone is on the ground. Battery ${s.battery} percent." else
                "The drone is ${s.z.toInt()} metres up and ${s.home.toInt()} metres from home. Battery ${s.battery} percent. ${SimDrone.count(s.found)} so far.")
            else -> ToolResult.error("unknown drone command")
        }
    }

    private fun move(where: String, metres: Double?): ToolResult {
        val m = (metres ?: if (where == "up" || where == "down") 5.0 else 10.0).coerceIn(1.0, 100.0)
        val limit = when (where) {
            "forward" -> drone.move(m, 0.0, 0.0); "back" -> drone.move(-m, 0.0, 0.0); "left" -> drone.move(0.0, -m, 0.0); "right" -> drone.move(0.0, m, 0.0)
            "up" -> drone.move(0.0, 0.0, m); "down" -> drone.move(0.0, 0.0, -m); else -> return ToolResult.error("say forward, back, left, right, up or down")
        }
        return say(limit ?: "Flying $where ${m.toInt()} metres.")
    }

    private fun say(text: String) = ToolResult.ok(text, cards = listOf(Card.Drone(text, drone.simulated)))
}
