package com.aurora.agent.capability

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * A capability is one thing an app can do for the user, described so that the
 * on-device LLM can decide when to use it. On Aurora OS apps do not mainly
 * draw screens: they publish capabilities, and the agent calls them and
 * composes the results into cards on the lenses.
 *
 * Apps ship these in `assets/aurora-capabilities.json`
 * (schema: os/sdk-spec/aurora-capabilities.schema.json).
 */
@Serializable
data class Capability(
    /** Globally unique id, `<app id>.<verb>`, e.g. `com.example.notes.create`. */
    val id: String,
    /** Short title shown to the user, e.g. "Create a note". */
    val title: String,
    /** One or two sentences for the model: what it does and when to use it. */
    val description: String,
    val params: List<Param> = emptyList(),
    /** Android permissions the app needs to run it (checked by the policy engine). */
    val permissions: List<String> = emptyList(),
    val risk: Risk = Risk.READ,
    /**
     * Example phrases. `{name}` marks a parameter slot. They are used three ways:
     * as few-shot hints for the model, for ranking which tools to show it, and
     * by the fast-path router, which answers exact matches without the LLM.
     */
    val examples: List<String> = emptyList(),
    /**
     * For ACT/SENSITIVE capabilities: the question shown before running, with
     * `{param}` slots, e.g. "Send “{text}” to {to}". Written by the app, filled by the OS.
     */
    val confirm: String = "",
    /** What the result contains, in words, for the model. */
    val returns: String = "",
    /** Filled in by the registry: the package that provides this capability. */
    val appId: String = "",
) {
    @Serializable
    data class Param(
        val name: String,
        val type: ParamType = ParamType.STRING,
        val description: String = "",
        val required: Boolean = true,
        @SerialName("enum") val allowed: List<String> = emptyList(),
    )
}

@Serializable
enum class ParamType {
    @SerialName("string") STRING,
    @SerialName("number") NUMBER,
    @SerialName("integer") INTEGER,
    @SerialName("boolean") BOOLEAN,
}

/**
 * How careful the agent must be.
 * READ: looks things up, runs without asking.
 * ACT: changes something on the glasses (start a timer, save a note); runs, and can be undone.
 * SENSITIVE: leaves the glasses or costs money (send a message, post, pay, share a photo);
 *            the agent must show what it will do and get a "yes" first.
 */
@Serializable
enum class Risk {
    @SerialName("read") READ,
    @SerialName("act") ACT,
    @SerialName("sensitive") SENSITIVE,
}

/** What an app returns from a capability call. */
@Serializable
data class ToolResult(
    val ok: Boolean,
    /** Plain-language summary the model reads, e.g. "Saved note 'milk, eggs'". */
    val summary: String,
    /** Structured data the model may use in later steps. */
    val data: JsonElement? = null,
    /** Cards the app suggests showing; the agent may show, merge or drop them. */
    val cards: List<com.aurora.agent.ui.Card> = emptyList(),
) {
    companion object {
        fun ok(summary: String, data: JsonElement? = null, cards: List<com.aurora.agent.ui.Card> = emptyList()) =
            ToolResult(true, summary, data, cards)
        fun error(summary: String) = ToolResult(false, summary)
    }
}

/** Implemented by each app (on Android, via a bound service; in tests and the simulator, in-process). */
fun interface CapabilityProvider {
    fun invoke(capabilityId: String, args: JsonObject): ToolResult

    /**
     * Called before the user is asked to agree to something sensitive, so the question names exactly
     * what will happen: the app can fill in who "Sam" is, or say why it can't be done. It must not act.
     */
    fun prepare(capabilityId: String, args: JsonObject): Prepared = Prepared(args)
    /** [args] are what the user is asked about and what then runs. With [problem], nothing is asked or run. */
    class Prepared(val args: JsonObject, val problem: ToolResult? = null)
}

/** The file an app ships in its assets. */
@Serializable
data class CapabilityManifest(
    val schemaVersion: Int = 1,
    val appId: String,
    val appName: String,
    val versionName: String = "",
    val capabilities: List<Capability>,
    /** Things the app promises the store and the user, e.g. "camera frames never leave the device". */
    val disclosures: List<String> = emptyList(),
) {
    companion object {
        val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true }
        fun parse(text: String): CapabilityManifest = json.decodeFromString(serializer(), text)
    }

    /** Problems that make the manifest unusable. The store runs the same checks (os/store/src/manifest.js). */
    fun validate(): List<String> {
        val problems = mutableListOf<String>()
        if (!APP_ID.matches(appId)) problems += "appId '$appId' is not a valid Android package name"
        if (capabilities.isEmpty()) problems += "no capabilities declared"
        val seen = HashSet<String>()
        for (c in capabilities) {
            if (!c.id.startsWith("$appId.")) problems += "capability '${c.id}' must start with '$appId.'"
            if (!seen.add(c.id)) problems += "capability '${c.id}' is declared twice"
            if (c.description.length < 10) problems += "capability '${c.id}' needs a real description"
            val names = c.params.map { it.name }.toSet()
            for (ex in c.examples) for (slot in SLOT.findAll(ex)) {
                if (slot.groupValues[1] !in names) problems += "example '$ex' uses unknown slot {${slot.groupValues[1]}}"
            }
        }
        return problems
    }
}

private val APP_ID = Regex("^[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z][a-zA-Z0-9_]*)+$")
internal val SLOT = Regex("\\{([a-zA-Z_][a-zA-Z0-9_]*)\\}")
