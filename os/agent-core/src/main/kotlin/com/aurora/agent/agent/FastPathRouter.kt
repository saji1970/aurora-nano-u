package com.aurora.agent.agent

import com.aurora.agent.capability.Capability
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.capability.ParamType
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject

/**
 * Answers common commands ("take a photo", "set a timer for 5 minutes")
 * straight from the apps' example phrases, without waking the LLM. On glasses
 * this matters: it is instant, and it costs microwatts instead of a few
 * hundred milliwatts of NPU time. It also keeps the basics working when the
 * model is throttled for heat or the battery is low.
 *
 * An example such as "set a timer for {minutes} minutes" becomes the pattern
 * `set a timer for (.+?) minutes`, matched against the whole normalised utterance.
 */
class FastPathRouter(private val registry: CapabilityRegistry) {
    data class Match(val capability: Capability, val args: JsonObject)

    private data class Pattern(val cap: Capability, val regex: Regex, val slots: List<String>, val fixedLetters: Int)

    private var cachedFor: List<Capability>? = null
    private var patterns: List<Pattern> = emptyList()

    fun match(utterance: String): Match? {
        val texts = wordings(normalize(utterance))
        for (p in currentPatterns()) for (text in texts) {
            val m = p.regex.matchEntire(text) ?: continue
            val args = coerce(p.cap, p.slots.zip(m.groupValues.drop(1)).toMap()) ?: continue
            return Match(p.cap, args)
        }
        return null
    }

    private fun currentPatterns(): List<Pattern> {
        val caps = registry.all()
        if (caps != cachedFor) {
            // Examples with the most fixed words first, so "play music by {artist}" wins over "play {song}".
            patterns = caps.flatMap { cap ->
                cap.examples.map { ex ->
                    val slots = mutableListOf<String>()
                    val parts = Regex("\\{([a-zA-Z_][a-zA-Z0-9_]*)\\}").split(normalizeExample(ex))
                    val names = Regex("\\{([a-zA-Z_][a-zA-Z0-9_]*)\\}").findAll(normalizeExample(ex)).map { it.groupValues[1] }.toList()
                    val sb = StringBuilder()
                    parts.forEachIndexed { i, lit ->
                        sb.append(Regex.escape(lit))
                        if (i < names.size) { sb.append("(.+?)"); slots += names[i] }
                    }
                    Pattern(cap, Regex(sb.toString(), RegexOption.IGNORE_CASE), slots, parts.sumOf { it.length })
                }
            }.sortedByDescending { it.fixedLetters }
            cachedFor = caps
        }
        return patterns
    }

    private fun coerce(cap: Capability, raw: Map<String, String>): JsonObject? {
        // Every required parameter must be filled by the example; otherwise leave it to the LLM.
        // (Examples are lower-cased, so slot names are compared without case.)
        if (cap.params.any { p -> p.required && raw.keys.none { it.equals(p.name, true) } }) return null
        return buildJsonObject {
            for ((slot, value) in raw) {
                val param = cap.params.firstOrNull { it.name.equals(slot, true) } ?: return null
                val name = param.name
                val v = value.trim()
                when (param.type) {
                    ParamType.INTEGER -> put(name, JsonPrimitive(parseNumber(v)?.toLong() ?: return null))
                    ParamType.NUMBER -> put(name, JsonPrimitive(parseNumber(v) ?: return null))
                    ParamType.BOOLEAN -> put(name, JsonPrimitive(v.lowercase() in setOf("on", "yes", "true")))
                    ParamType.STRING -> {
                        if (param.allowed.isNotEmpty() && param.allowed.none { it.equals(v, true) }) return null
                        put(name, JsonPrimitive(param.allowed.firstOrNull { it.equals(v, true) } ?: v))
                    }
                }
            }
        }
    }

    companion object {
        private val FILLER = Regex("^(hey aurora|hi aurora|hello aurora|ok aurora|okay aurora|aurora|please|can you|could you|would you|will you|can i|could i|i want to|i want you to|i would like to|i'd like to|i need to|let me|let's)\\s+", RegexOption.IGNORE_CASE)
        private val NUMBERS = mapOf(
            "one" to 1, "two" to 2, "three" to 3, "four" to 4, "five" to 5, "six" to 6, "seven" to 7,
            "eight" to 8, "nine" to 9, "ten" to 10, "fifteen" to 15, "twenty" to 20, "thirty" to 30,
            "forty" to 40, "forty five" to 45, "sixty" to 60, "a" to 1, "an" to 1,
        )

        private val SAME = listOf(
            "\\b(for me|right now|now)$" to "", "^(show|give|open|get) me\\b" to "$1", "^(see|view|look at|bring up|pull up|display)\\b" to "show",
            "\\bwhats\\b" to "what's", "\\b(what|where|who|when) is\\b" to "$1's", "\\b(pics|pictures|images)\\b" to "photos", "\\b(picture|pic|image)\\b" to "photo",
        ).map { (a, b) -> Regex(a, RegexOption.IGNORE_CASE) to b }

        /** The words as spoken first, so slots keep them; then simpler wordings of the same request. */
        private fun wordings(text: String): List<String> {
            if (text.isEmpty()) return emptyList()
            val simple = SAME.fold(text) { t, (re, to) -> re.replace(t, to).trim() }
            return listOf(text, simple, Regex("\\b(what|where|who|when)'s\\b", RegexOption.IGNORE_CASE).replace(simple, "$1 is")).filter { it.isNotEmpty() }.distinct()
        }

        fun normalize(s: String): String {
            // Case is kept so slot values ("Sam", "Lisbon") reach the app as spoken; matching ignores case.
            var t = s.replace('’', '\'').replace('‘', '\'').replace(Regex("[^A-Za-z0-9'%.:/_\\s-]"), " ").replace(Regex("\\s+"), " ").trim().trimEnd('.')
            while (true) { val n = FILLER.replace(t, ""); if (n == t) break; t = n }
            return t.replace(Regex(" (please|thanks|thank you)$", RegexOption.IGNORE_CASE), "").trim()
        }

        private fun normalizeExample(s: String) =
            s.lowercase().replace(Regex("[^a-z0-9'%.:{}_\\s-]"), " ").replace(Regex("\\s+"), " ").trim().trimEnd('.')

        fun parseNumber(s: String): Double? = s.toDoubleOrNull() ?: NUMBERS[s.lowercase()]?.toDouble()
    }
}
