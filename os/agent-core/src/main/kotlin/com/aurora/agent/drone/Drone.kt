package com.aurora.agent.drone

import kotlinx.serialization.Serializable

/**
 * What the Drone app needs from an aircraft. Positions are metres east ([x]) and north ([y]) of
 * where it took off, height [z] is above the ground, and directions are degrees clockwise from north.
 * The simulator flies [SimDrone]; a real aircraft gets its own implementation, and the app stays the same.
 */
interface DroneLink {
    /** Shown on the lens all the time, so nobody takes a practice flight for a real one. */
    val simulated: Boolean
    fun state(): DroneState
    fun takeOff(height: Double)
    /** Returns null when it is landing, or why it can't here. */
    fun land(): String?
    /** Stays where it is, at once, whatever it was doing. */
    fun hold()
    fun goHome()
    /** Metres forward and to the right of where it faces, and up. Returns null, or what limited the move. */
    fun move(forward: Double, right: Double, up: Double): String?
    fun face(degrees: Double)
    /** Flies once around a square with sides of [side] metres, looking outwards. */
    fun patrol(side: Double)
}

@Serializable data class DroneState(
    /** ground, taking off, holding, moving, patrol, going home, landing */
    val mode: String,
    val x: Double, val y: Double, val z: Double, val heading: Double, val speed: Double, val battery: Int,
    /** How much of the patrol is done, 0 to 100. */
    val patrol: Int = 0,
    /** What the camera sees now. */
    val seen: List<Thing> = emptyList(),
    /** Everything found since take-off or the start of the last patrol, where it was last seen. */
    val found: List<Thing> = emptyList(),
    val route: List<Point> = emptyList(),
    /** Things the wearer should hear, each given once. */
    val events: List<String> = emptyList(),
) {
    val flying get() = mode != "ground"
    val home get() = kotlin.math.hypot(x, y)
}
@Serializable data class Point(val x: Double, val y: Double)
@Serializable data class Thing(val id: Int, val kind: String, val x: Double, val y: Double, val metres: Int = 0)
