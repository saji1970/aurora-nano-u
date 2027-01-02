package com.aurora.agent.agent

import com.aurora.agent.capability.Capability
import com.aurora.agent.capability.ParamType
import com.aurora.agent.capability.Risk
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonPrimitive

/** Answers "does this app hold this Android permission?" On Android: PackageManager.checkPermission. */
fun interface PermissionChecker {
    fun granted(appId: String, permission: String): Boolean
    companion object { val ALLOW_ALL = PermissionChecker { _, _ -> true } }
}

/**
 * The rules the agent cannot talk its way around. The model proposes a call;
 * this class decides, in plain code, whether it runs, needs the user's "yes",
 * or is refused. Nothing a model outputs (or a web page or message it reads)
 * can change these rules.
 */
class Policy(
    private val permissions: PermissionChecker = PermissionChecker.ALLOW_ALL,
    /** Apps the user turned off for the assistant in Settings. */
    private val disabledApps: Set<String> = emptySet(),
    /** Users can choose to confirm everything that acts, not just sensitive steps. */
    private val confirmAllActions: Boolean = false,
) {
    sealed class Decision {
        data object Allow : Decision()
        data class Confirm(val prompt: String) : Decision()
        data class Deny(val reason: String) : Decision()
    }

    fun decide(cap: Capability, args: JsonObject): Decision {
        if (cap.appId in disabledApps) return Decision.Deny("${cap.appId} is turned off for the assistant")
        cap.permissions.firstOrNull { !permissions.granted(cap.appId, it) }?.let {
            return Decision.Deny("${cap.appId} has not been granted ${it.substringAfterLast('.')}")
        }
        return when {
            cap.risk == Risk.SENSITIVE -> Decision.Confirm(describe(cap, args))
            cap.risk == Risk.ACT && confirmAllActions -> Decision.Confirm(describe(cap, args))
            else -> Decision.Allow
        }
    }

    /** Checks and normalises arguments against the declared parameters. Returns the cleaned args or an error the model can read. */
    fun validateArgs(cap: Capability, args: JsonObject): Result<JsonObject> {
        val out = LinkedHashMap<String, JsonElement>()
        for (p in cap.params) {
            val v = args[p.name]
            if (v == null || v is JsonNull) {
                if (p.required) return Result.failure(IllegalArgumentException("missing required argument '${p.name}' (${p.description})"))
                continue
            }
            val prim = v as? JsonPrimitive ?: return Result.failure(IllegalArgumentException("'${p.name}' must be a ${p.type.name.lowercase()}"))
            val coerced: JsonPrimitive = when (p.type) {
                ParamType.STRING -> JsonPrimitive(prim.content)
                ParamType.NUMBER -> JsonPrimitive(prim.doubleOrNull ?: prim.content.toDoubleOrNull() ?: return bad(p.name, "number"))
                ParamType.INTEGER -> JsonPrimitive((prim.doubleOrNull ?: prim.content.toDoubleOrNull() ?: return bad(p.name, "integer")).toLong())
                ParamType.BOOLEAN -> JsonPrimitive(prim.booleanOrNull ?: return bad(p.name, "boolean"))
            }
            if (p.allowed.isNotEmpty()) {
                val match = p.allowed.firstOrNull { it.equals(coerced.content, true) }
                    ?: return Result.failure(IllegalArgumentException("'${p.name}' must be one of ${p.allowed}"))
                out[p.name] = JsonPrimitive(match)
            } else out[p.name] = coerced
        }
        return Result.success(JsonObject(out))
    }

    private fun bad(name: String, type: String) = Result.failure<JsonObject>(IllegalArgumentException("'$name' must be a $type"))

    /** What the user is asked before a sensitive step. */
    fun question(cap: Capability, args: JsonObject) = describe(cap, args)

    private fun describe(cap: Capability, args: JsonObject): String {
        if (cap.confirm.isNotBlank()) {
            return Regex("\\{([a-zA-Z_][a-zA-Z0-9_]*)\\}").replace(cap.confirm) { m ->
                (args[m.groupValues[1]] as? JsonPrimitive)?.content ?: "…"
            }
        }
        val details = args.entries.joinToString(", ") { (k, v) -> "$k: ${(v as? JsonPrimitive)?.content ?: v}" }
        return if (details.isEmpty()) cap.title else "${cap.title} — $details"
    }
}
