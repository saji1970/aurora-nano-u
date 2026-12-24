package com.aurora.agent.capability

import kotlin.math.ln

/**
 * Every capability of every installed app, plus the OS's own. On Android the
 * agent service fills it from PackageManager (apps that export a service with
 * action `com.aurora.intent.action.CAPABILITY_PROVIDER`) and refreshes it on
 * package install/remove broadcasts.
 *
 * A 3B model has a few thousand tokens of useful context, so it never sees
 * every tool. [relevant] picks the few that match the request (BM25 over
 * titles, descriptions and examples), which is cheap enough to run on every
 * utterance on the CPU.
 */
class CapabilityRegistry {
    private class Entry(val cap: Capability, val provider: CapabilityProvider, val terms: List<String>)

    private val entries = LinkedHashMap<String, Entry>()
    private val apps = LinkedHashMap<String, String>() // appId -> app name

    @Synchronized
    fun register(manifest: CapabilityManifest, provider: CapabilityProvider) {
        val problems = manifest.validate()
        require(problems.isEmpty()) { "Manifest for ${manifest.appId} rejected: ${problems.joinToString("; ")}" }
        unregister(manifest.appId)
        apps[manifest.appId] = manifest.appName
        for (c in manifest.capabilities) {
            val cap = c.copy(appId = manifest.appId)
            entries[cap.id] = Entry(cap, provider, tokenize(indexText(cap, manifest.appName)))
        }
    }

    @Synchronized
    fun unregister(appId: String) {
        entries.values.removeIf { it.cap.appId == appId }
        apps.remove(appId)
    }

    @Synchronized fun get(id: String): Capability? = entries[id]?.cap
    @Synchronized fun provider(id: String): CapabilityProvider? = entries[id]?.provider
    @Synchronized fun all(): List<Capability> = entries.values.map { it.cap }
    @Synchronized fun appName(appId: String): String = apps[appId] ?: appId
    @Synchronized fun installedApps(): Map<String, String> = LinkedHashMap(apps)

    /** A phrase that opens an app: an example with nothing to fill in, preferring "open ...". */
    @Synchronized
    fun launchPhrase(appId: String): String? {
        val ready = entries.values.filter { it.cap.appId == appId && it.cap.risk != Risk.SENSITIVE }.flatMap { it.cap.examples }.filter { '{' !in it }
        return ready.firstOrNull { it.startsWith("open ") } ?: ready.firstOrNull()
    }

    /** The [k] capabilities that best match [query], best first. Capabilities with no overlap are left out. */
    @Synchronized
    fun relevant(query: String, k: Int = 6): List<Capability> {
        val q = tokenize(query).toSet()
        if (q.isEmpty() || entries.isEmpty()) return emptyList()
        val docs = entries.values
        val n = docs.size.toDouble()
        val avgLen = docs.sumOf { it.terms.size }.toDouble() / n
        val df = HashMap<String, Int>()
        for (d in docs) for (t in d.terms.toSet()) if (t in q) df[t] = (df[t] ?: 0) + 1
        val k1 = 1.2; val b = 0.75
        return docs.map { d ->
            var score = 0.0
            val tf = d.terms.groupingBy { it }.eachCount()
            for (t in q) {
                val f = tf[t] ?: continue
                val idf = ln(1 + (n - df.getValue(t) + 0.5) / (df.getValue(t) + 0.5))
                score += idf * f * (k1 + 1) / (f + k1 * (1 - b + b * d.terms.size / avgLen))
            }
            d.cap to score
        }.filter { it.second > 0 }.sortedByDescending { it.second }.take(k).map { it.first }
    }

    private fun indexText(c: Capability, appName: String) = buildString {
        append(c.title).append(' ').append(c.title).append(' ') // title counts double
        append(c.description).append(' ').append(appName).append(' ')
        append(c.id.substringAfterLast('.')).append(' ')
        c.examples.forEach { append(SLOT.replace(it, " ")).append(' ') }
    }

    companion object {
        private val STOP = setOf(
            "a", "an", "the", "to", "of", "and", "or", "for", "in", "on", "at", "is", "it", "me", "my", "i",
            "you", "your", "this", "that", "with", "what", "please", "can", "could", "would", "be", "do", "from",
            "by", "as", "are", "was", "will", "user", "use", "when", "there", "some", "about", "up",
        )

        fun tokenize(text: String): List<String> =
            text.lowercase().split(Regex("[^a-z0-9]+")).filter { it.length > 1 && it !in STOP }.map(::stem)

        /** Very small suffix stemmer, enough to match "notes"/"note", "playing"/"play". */
        private fun stem(w: String): String = when {
            w.length > 5 && w.endsWith("ing") -> w.dropLast(3)
            w.length > 4 && w.endsWith("ies") -> w.dropLast(3) + "y"
            w.length > 4 && w.endsWith("es") && !w.endsWith("ses") -> w.dropLast(1)
            w.length > 3 && w.endsWith("s") && !w.endsWith("ss") -> w.dropLast(1)
            w.length > 4 && w.endsWith("ed") -> w.dropLast(2)
            else -> w
        }
    }
}
