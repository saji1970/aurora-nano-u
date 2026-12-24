package com.aurora.agent.phone

import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Text messages, with names from the contacts. The same on the glasses, where [line]
 * is the SIM, and in the simulator, where it is a practice phone.
 *
 * @param practice said and shown when nothing is really sent
 */
class MessagesApp(private val line: TextLine, book: ContactBook, private val clock: () -> Long, private val zone: ZoneId, private val practice: Boolean = false) : CapabilityProvider {
    /** A message that just arrived, for the alert on the lens. */
    @Serializable data class Incoming(val name: String, val text: String)

    /** Whose conversation was last open or last wrote, so "reply" knows who is meant. */
    private var current: String? = null
    private val directory = Directory(book)
    private val note = if (practice) "Practice messages. Nothing is really sent." else null

    private fun all() = line.texts()
    private fun same(a: String, b: String) = phoneKey(a) == phoneKey(b)
    private fun person(number: String) = directory.person(number)
    private fun find(who: String) = directory.find(who).ifEmpty { all().firstOrNull { it.number.equals(who.trim(), true) }?.let { listOf(Person(it.number, it.number)) }.orEmpty() }
    private fun withOne(who: String, use: (Person) -> ToolResult): ToolResult {
        val hits = find(who)
        return when (hits.size) {
            0 -> ToolResult.ok("$who isn't in your phone book. Add them first, or give me the number.")
            1 -> use(hits[0])
            else -> ToolResult.ok("Which one: ${hits.joinToString(" or ") { it.name }}?", cards = listOf(Card.ListCard("Matching contacts", hits.map { "${it.name} · ${it.number}" })))
        }
    }

    @Synchronized override fun prepare(capabilityId: String, args: JsonObject): CapabilityProvider.Prepared {
        val who = args.str("to")?.trim().orEmpty().ifEmpty { if (capabilityId.endsWith(".send")) current?.let { person(it).name } ?: all().lastOrNull { !it.mine }?.let { person(it.number).name } ?: "" else args.str("name").orEmpty() }
        fun stop(why: ToolResult) = CapabilityProvider.Prepared(args, why)
        if (who.isEmpty()) return stop(ToolResult.ok("Who should I send it to?"))
        val text = args.str("text")?.trim().orEmpty()
        if (capabilityId.endsWith(".send") && text.isEmpty()) return stop(ToolResult.ok("What should the message say?"))
        if (text.length > 1000) return stop(ToolResult.ok("That message is too long."))
        val hits = find(who); val p = hits.singleOrNull() ?: return stop(withOne(who) { ToolResult.ok("") })
        return CapabilityProvider.Prepared(JsonObject(if (capabilityId.endsWith(".send")) mapOf("to" to JsonPrimitive(p.name), "text" to JsonPrimitive(text)) else mapOf("name" to JsonPrimitive(p.name))))
    }

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "list" -> { val n = all().count { !it.read }; ToolResult.ok(if (all().isEmpty()) "You have no messages." else "You have ${conversations().size} conversation${if (conversations().size == 1) "" else "s"}${if (n > 0) " and $n new message${if (n == 1) "" else "s"}" else ""}.", cards = listOf(inbox())) }
        "read" -> withOne(args.str("name").orEmpty()) { p ->
            val last = all().lastOrNull { same(it.number, p.number) }; seen(p.number)
            ToolResult.ok(if (last == null) "No messages with ${p.name} yet." else if (last.mine) "You last wrote to ${p.name}: ${last.text}" else "${p.name} said: ${last.text}", cards = listOf(chat(p)))
        }
        "unread" -> {
            val new = all().filter { !it.read }; val from = new.map { it.number }.distinct()
            if (new.isEmpty()) ToolResult.ok("You have no new messages.", cards = listOf(inbox()))
            else {
                val card = if (from.size == 1) chat(person(from[0])) else inbox(new)
                from.forEach(::seen) // the newest sender stays the one to reply to
                ToolResult.ok("${new.size} new message${if (new.size == 1) "" else "s"}. " + new.takeLast(6).joinToString(" ") { "${person(it.number).name} says: ${it.text.trimEnd('.')}." }, cards = listOf(card))
            }
        }
        "send" -> withOne(args.str("to").orEmpty()) { p ->
            line.send(p.number, args.str("text").orEmpty())?.let { why -> return@withOne ToolResult.error("the message to ${p.name} was not sent: $why") }
            seen(p.number)
            ToolResult.ok("Sent to ${p.name}${if (practice) ", for practice only" else ""}.", cards = listOf(chat(p)))
        }
        "delete" -> withOne(args.str("name").orEmpty()) { p ->
            if (all().none { same(it.number, p.number) }) ToolResult.ok("There are no messages with ${p.name}.")
            else { line.deleteTexts(p.number); if (current?.let { same(it, p.number) } == true) current = null
                ToolResult.ok("Deleted the messages with ${p.name}.", cards = listOf(inbox())) }
        }
        else -> ToolResult.error("unknown messages command")
    }

    private fun seen(number: String) { current = number; if (all().any { !it.read && same(it.number, number) }) line.markRead(number) }
    private fun conversations() = all().groupBy { phoneKey(it.number) }.values.sortedByDescending { it.last().at }
    private fun inbox(only: List<TextMessage>? = null) = Card.Inbox((only?.groupBy { phoneKey(it.number) }?.values?.sortedByDescending { it.last().at } ?: conversations()).take(20).map { l ->
        l.last().let { m -> Card.Inbox.Row(person(m.number).name, (if (m.mine) "You: " else "") + m.text, time(m.at), l.count { !it.read }) } }, note)
    private fun chat(p: Person) = Card.Chat(p.name, p.number, all().filter { same(it.number, p.number) }.takeLast(40).map { Card.Chat.Line(it.mine, it.text, time(it.at)) }, note)

    private fun time(at: Long): String {
        val t = Instant.ofEpochMilli(at).atZone(zone); val days = java.time.temporal.ChronoUnit.DAYS.between(t.toLocalDate(), Instant.ofEpochMilli(clock()).atZone(zone).toLocalDate())
        val clock = t.format(DateTimeFormatter.ofPattern("h:mm a", Locale.ENGLISH))
        return when { days <= 0L -> clock; days == 1L -> "Yesterday $clock"; else -> t.format(DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)) }
    }

    fun unread() = all().count { !it.read }

    /** The line calls this when a message came in; a reply without a name then goes to its sender. */
    @Synchronized fun arrived(number: String, text: String): Incoming { current = number; return Incoming(person(number).name, text) }
    /** The conversation, for an alert that shows it. */
    @Synchronized fun card(number: String) = chat(person(number))
}
