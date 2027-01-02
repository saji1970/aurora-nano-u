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
 * Contacts and phone calls. The same on the glasses, where [line] is the SIM, and in
 * the simulator, where it is a practice phone.
 */
class PhoneBookApp(private val book: ContactBook, private val line: CallLine, private val zone: ZoneId, private val practice: Boolean = false) : CapabilityProvider {
    /** The call on the lens now. */
    @Serializable data class Now(val name: String, val number: String, val incoming: Boolean, val state: String, val seconds: Int, val muted: Boolean, val note: String?)
    private val directory = Directory(book)
    private val note = if (practice) "Practice call. No phone is connected." else null

    fun now(): Now? = line.now()?.let { c -> Now(directory.person(c.number).name, c.number, c.incoming, c.state, c.seconds, c.muted, note) }
    fun card(): Card? = now()?.let { Card.Call(it.name, it.number, it.state, it.incoming, it.muted, it.note) }
    private fun cards() = listOfNotNull(card())

    override fun prepare(capabilityId: String, args: JsonObject): CapabilityProvider.Prepared {
        val who = args.str("name").orEmpty(); var found: Person? = null
        val other = withOne(who) { found = it; ToolResult.ok("") }
        val p = found ?: return CapabilityProvider.Prepared(args, other)
        if (capabilityId.endsWith(".call") && line.now() != null) return CapabilityProvider.Prepared(args, ToolResult.ok("There is already a call. Hang up first."))
        return CapabilityProvider.Prepared(JsonObject(mapOf("name" to JsonPrimitive(p.name))))
    }

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        val name = args.str("name").orEmpty().trim(); val c = line.now()
        return when (capabilityId.substringAfterLast('.')) {
            "list" -> book.contacts().let { l -> ToolResult.ok(if (l.isEmpty()) "Your phone book is empty." else "You have ${l.size} contact${if (l.size == 1) "" else "s"}.",
                cards = if (l.isEmpty()) emptyList() else listOf(Card.ListCard("Phone book", l.take(100).map { "${it.name} · ${it.number}" }))) }
            "find" -> withOne(name) { p -> ToolResult.ok("${p.name}'s number is ${p.number}.", cards = listOf(Card.Text(p.name, p.number), Card.Action("Call ${p.name}", utterance = "call ${p.name}"), Card.Action("Message ${p.name}", utterance = "open messages with ${p.name}"))) }
            "add" -> {
                val number = args.str("number").orEmpty().trim()
                if (name.isEmpty() || number.count { it.isDigit() } < 3) ToolResult.error("I need a name and a phone number.")
                else { val p = Person(name.replaceFirstChar { it.uppercase() }, number); book.save(p); ToolResult.ok("Saved ${p.name}, $number.", cards = listOf(Card.Text(p.name, number))) }
            }
            "delete" -> withOne(name) { p -> book.remove(p); ToolResult.ok("Deleted ${p.name} from your phone book.") }
            "call" -> withOne(name) { p ->
                if (c != null) ToolResult.ok("There is already a call. Hang up first.", cards = cards())
                else line.place(p.number)?.let { ToolResult.error("the call to ${p.name} didn't start: $it") } ?: ToolResult.ok("Calling ${p.name}.${if (practice) " This is a simulated call; no phone is connected." else ""}", cards = cards())
            }
            "answer" -> if (c == null || !c.incoming || c.state != "ringing") ToolResult.ok("Nobody is calling.") else { line.answer(); ToolResult.ok("You're talking to ${directory.person(c.number).name}.", cards = cards()) }
            "hang_up" -> when {
                c == null -> ToolResult.ok("There is no call.")
                c.incoming && c.state == "ringing" -> { line.decline(); ToolResult.ok("Declined the call from ${directory.person(c.number).name}.") }
                else -> { line.hangUp(); ToolResult.ok("Call ended.") }
            }
            "mute", "unmute" -> if (c?.state != "active") ToolResult.ok("There is no call.") else { val on = !capabilityId.endsWith(".unmute"); line.mute(on); ToolResult.ok(if (on) "Your microphone is off for this call." else "Your microphone is on again.", cards = cards()) }
            "history", "missed" -> {
                val only = capabilityId.endsWith(".missed")
                val l = line.history().let { h -> if (only) h.filter { it.missed } else h }.take(20)
                if (l.isEmpty()) ToolResult.ok(if (only) "You have no missed calls." else "There are no calls yet.")
                else { val first = l[0]; val who = directory.person(first.number).name
                    ToolResult.ok("The latest ${if (first.missed) "is a missed call from" else if (first.incoming) "was from" else "was to"} $who, ${time(first.at)}.",
                        cards = listOf(Card.ListCard(if (only) "Missed calls" else "Recent calls", l.map { r -> "${if (r.missed) "✗ Missed" else if (r.incoming) "↙ From" else "↗ To"} ${directory.person(r.number).name} · ${time(r.at)}${if (r.seconds > 0) " · %d:%02d".format(r.seconds / 60, r.seconds % 60) else ""}" }), Card.Action("Call $who", utterance = "call $who"))) }
            }
            else -> ToolResult.error("unknown phone book command")
        }
    }

    private fun time(at: Long): String = Instant.ofEpochMilli(at).atZone(zone).let { t -> t.format(DateTimeFormatter.ofPattern(if (t.toLocalDate() == java.time.LocalDate.now(zone)) "h:mm a" else "d MMM h:mm a", Locale.ENGLISH)) }

    private fun withOne(who: String, use: (Person) -> ToolResult): ToolResult {
        val hits = directory.find(who)
        return when (hits.size) {
            0 -> ToolResult.ok("$who isn't in your phone book.")
            1 -> use(hits[0])
            else -> ToolResult.ok("Which one: ${hits.joinToString(" or ") { it.name }}?", cards = listOf(Card.ListCard("Matching contacts", hits.map { "${it.name} · ${it.number}" })))
        }
    }
}
