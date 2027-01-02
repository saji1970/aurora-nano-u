package com.aurora.agent.agent

import com.aurora.agent.llm.LlmEngine
import kotlinx.serialization.Serializable

@Serializable
enum class Thermal { NORMAL, WARM, HOT }

@Serializable
data class DeviceState(
    val batteryPercent: Int = 80,
    val charging: Boolean = false,
    val thermal: Thermal = Thermal.NORMAL,
    val online: Boolean = true,
    /** The user switched on "use cloud AI for harder questions" in Settings. Off by default. */
    val cloudAllowed: Boolean = false,
)

/**
 * Picks which model answers, from the battery and arm temperature. The
 * glasses can only shed about 1-2 W of heat, so the big model is a privilege:
 *
 * | tier       | where                     | used when                                  |
 * |------------|---------------------------|--------------------------------------------|
 * | npu-large  | ~3B model on Hexagon NPU   | normal temperature and battery above 20%   |
 * | cpu-small  | ~1B model, CPU/GPU         | warm, or battery 8-20%                     |
 * | cloud      | provider API via the phone | only if the user allowed it and it's online |
 * | fast-path  | no model, example phrases  | hot, battery under 8%, or no model loaded   |
 */
class ModelRouter(
    private val large: LlmEngine? = null,
    private val small: LlmEngine? = null,
    private val cloud: LlmEngine? = null,
) {
    /** False when no model is installed at all, as opposed to one that is paused for heat or battery. */
    val installed: Boolean get() = large != null || small != null || cloud != null

    data class Choice(val tier: String, val engine: LlmEngine?)

    fun choose(s: DeviceState): Choice {
        val charging = s.charging && s.thermal != Thermal.HOT
        return when {
            s.thermal == Thermal.HOT -> fallbackCloud(s) ?: Choice("fast-path", null)
            s.batteryPercent < 8 && !charging -> Choice("fast-path", null)
            large != null && s.thermal == Thermal.NORMAL && (s.batteryPercent >= 20 || charging) -> Choice("npu-large", large)
            small != null -> Choice("cpu-small", small)
            large != null && s.thermal != Thermal.HOT -> Choice("npu-large", large)
            else -> fallbackCloud(s) ?: Choice("fast-path", null)
        }
    }

    private fun fallbackCloud(s: DeviceState) =
        if (cloud != null && s.cloudAllowed && s.online) Choice("cloud", cloud) else null
}
