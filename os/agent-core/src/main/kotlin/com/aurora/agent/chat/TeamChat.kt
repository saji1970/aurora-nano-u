package com.aurora.agent.chat

import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/**
 * A live chat between the wearer and one other person, over the internet or the local network rather
 * than SMS. Kept in memory only. In the simulator the other person uses a web page (see ChatDoor).
 */
class TeamChat(private val clock: () -> Long, private val view: () -> ByteArray?) : CapabilityProvider {
    /** [picture] says that /chat/picture/[id] has one. */
    @Serializable data class Line(val id: Int, val mine: Boolean, val text: String, val at: Long, val picture: Boolean = false)
    @Serializable data class State(val lines: List<Line>, val here: Boolean, val unread: Int)
    private val lines = mutableListOf<Line>()
    private val pictures = LinkedHashMap<Int, ByteArray>()
    private var count = 0; private var readTo = 0; private var toldTo = 0
    private var partnerAt = 0L

    /** The other person's page asks for news every second, which shows they are there. */
    @Synchronized fun partnerIsHere() { partnerAt = clock() }
    @Synchronized fun state(after: Int, reading: Boolean): State {
        if (reading) readTo = count
        return State(lines.filter { it.id > after }, clock() - partnerAt < 5_000 && partnerAt > 0, lines.count { !it.mine && it.id > readTo })
    }
    @Synchronized fun add(mine: Boolean, text: String, picture: ByteArray? = null): Line {
        val t = text.trim().take(1000); require(t.isNotEmpty() || picture != null) { "the message is empty" }
        val l = Line(++count, mine, t, clock(), picture != null); lines += l; if (lines.size > 300) lines.removeAt(0)
        if (picture != null) { pictures[l.id] = picture; if (pictures.size > 10) pictures.remove(pictures.keys.first()) }
        if (mine) readTo = count
        return l
    }
    @Synchronized fun picture(id: Int) = pictures[id]
    /** Messages the wearer hasn't been told about. */
    @Synchronized fun arrivals(): List<Line> = lines.filter { !it.mine && it.id > toldTo }.also { toldTo = count }

    override fun prepare(capabilityId: String, args: JsonObject) =
        if (capabilityId.endsWith(".show_view") && view() == null) CapabilityProvider.Prepared(args, ToolResult.error("the camera has no picture")) else CapabilityProvider.Prepared(args)

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "open" -> open(if (state(0, true).here) "The chat is open, and the other person is here." else "The chat is open. Nobody has joined yet.")
        "read" -> { val new = synchronized(this) { lines.filter { !it.mine && it.id > readTo } }; state(0, true)
            open(if (new.isEmpty()) "No new chat messages." else "They say: " + new.joinToString(". ") { it.text.ifEmpty { "a picture" } }) }
        "send" -> { add(true, args.str("text").orEmpty()); open(sent()) }
        "show_view" -> { val p = view(); if (p == null) ToolResult.error("the camera has no picture") else { add(true, "What I see", p); open(sent()) } }
        else -> ToolResult.error("unknown chat command")
    }
    private fun sent() = if (state(0, true).here) "Sent." else "Sent. They will see it when they join."
    private fun open(text: String) = ToolResult.ok(text, cards = listOf(Card.TeamChat(synchronized(this) { lines.takeLast(6).map { (if (it.mine) "You: " else "Them: ") + it.text } })))
}
