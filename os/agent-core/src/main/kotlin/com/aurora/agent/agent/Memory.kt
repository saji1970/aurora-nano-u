package com.aurora.agent.agent

import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File

/**
 * What the assistant remembers. Two parts:
 *  - the conversation: the last few exchanges, so "send it to Sam" knows what "it" is;
 *  - facts the user asked it to keep ("I parked on level 3"), stored on the
 *    glasses only, in the agent app's private storage (file-based encryption
 *    covers it). Nothing here is sent to a cloud model unless the user turned
 *    cloud help on.
 */
class Memory(private val file: File? = null, private val maxTurns: Int = 6) {
    @Serializable
    data class Fact(val text: String, val savedAtMillis: Long)

    /** One exchange, with what was really done, so the model sees that answers follow from actions. */
    data class Turn(val user: String, val assistant: String, val done: List<Done> = emptyList())
    data class Done(val callJson: String, val result: String)

    private val turns = ArrayDeque<Turn>()
    private val facts = mutableListOf<Fact>()

    init {
        file?.takeIf { it.exists() }?.let {
            runCatching { facts += Json.decodeFromString(ListSerializer(Fact.serializer()), it.readText()) }
        }
    }

    @Synchronized fun addTurn(user: String, assistant: String, done: List<Done> = emptyList()) {
        turns.addLast(Turn(user, assistant, done))
        while (turns.size > maxTurns) turns.removeFirst()
    }

    @Synchronized fun recentTurns(): List<Turn> = turns.toList()

    @Synchronized fun remember(text: String, now: Long = System.currentTimeMillis()): Fact {
        val f = Fact(text.trim(), now)
        facts += f
        save()
        return f
    }

    /** Facts that share words with the query, newest first; all facts (newest first) if the query is blank. */
    @Synchronized fun recall(query: String, limit: Int = 5): List<Fact> {
        val q = com.aurora.agent.capability.CapabilityRegistry.tokenize(query).toSet()
        val scored = facts.map { f -> f to com.aurora.agent.capability.CapabilityRegistry.tokenize(f.text).count { it in q } }
        val hits = if (q.isEmpty()) scored else scored.filter { it.second > 0 }
        return hits.sortedWith(compareByDescending<Pair<Fact, Int>> { it.second }.thenByDescending { it.first.savedAtMillis })
            .take(limit).map { it.first }
    }

    @Synchronized fun forgetAll() { facts.clear(); turns.clear(); save() }

    private fun save() {
        file?.let { it.parentFile?.mkdirs(); it.writeText(Json.encodeToString(ListSerializer(Fact.serializer()), facts)) }
    }
}
