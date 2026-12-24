package com.aurora.agent.sim

import com.aurora.agent.phone.CallLine
import com.aurora.agent.phone.CallRecord
import com.aurora.agent.phone.ContactBook
import com.aurora.agent.phone.LineCall
import com.aurora.agent.phone.Person
import com.aurora.agent.phone.TextLine
import com.aurora.agent.phone.TextMessage
import com.aurora.agent.phone.phoneKey

/** The simulator's phone. It connects to nobody: answers and incoming calls are made up here. */
class PracticePhone(private val store: AppStorage, private val clock: () -> Long) : ContactBook, TextLine, CallLine {
    private class Coming(val at: Long, val number: String, val text: String)
    private class Current(val number: String, val incoming: Boolean, val since: Long, var talkingSince: Long? = null, var muted: Boolean = false)
    private val coming = mutableListOf<Coming>()
    private var call: Current? = null
    private var turn = 0
    private fun same(a: String, b: String) = phoneKey(a) == phoneKey(b)

    // ---- contacts
    override fun contacts() = store.data.contacts
    override fun save(p: Person) = store.update { d -> d.copy(contacts = (d.contacts.filterNot { it.name.equals(p.name, true) } + p).sortedBy { it.name.lowercase() }) }
    override fun remove(p: Person) = store.update { it.copy(contacts = it.contacts - p) }

    // ---- messages
    @Synchronized override fun texts(): List<TextMessage> = store.data.messages ?: listOf(
        TextMessage("555 0102", true, "Is the demo still on Friday?", clock() - 26 * HOUR),
        TextMessage("555 0102", false, "Yes, 2 pm. See you there!", clock() - 25 * HOUR),
        TextMessage("555 0101", false, "Call me when you're free", clock() - 3 * HOUR, read = false),
        TextMessage("555 0103", false, "Running 10 minutes late", clock() - HOUR / 6, read = false),
    ).also { l -> store.update { it.copy(messages = l) } }
    private fun change(f: (List<TextMessage>) -> List<TextMessage>) { val l = f(texts()).takeLast(1000); store.update { it.copy(messages = l) } }
    @Synchronized override fun send(number: String, text: String): String? {
        change { it + TextMessage(number, true, text, clock()) }
        coming += Coming(clock() + 6_000, number, ANSWERS[turn++ % ANSWERS.size]); return null
    }
    @Synchronized override fun markRead(number: String) = change { l -> l.map { if (same(it.number, number)) it.copy(read = true) else it } }
    @Synchronized override fun deleteTexts(number: String) { change { l -> l.filterNot { same(it.number, number) } }; coming.removeAll { same(it.number, number) } }

    /** Lets the user see a message or a call come in. */
    private fun somebody() = contacts().let { c -> if (c.isEmpty()) "555 0100" else c[turn % c.size].number }
    @Synchronized fun practiceText() { val n = somebody(); coming += Coming(clock() + 1_500, n, ARRIVALS[turn++ % ARRIVALS.size]) }
    @Synchronized fun practiceCall() { if (now() == null) { call = Current(somebody(), true, clock()); turn++ } }

    /** Messages that came in since the last time. */
    @Synchronized fun arrivals(): List<TextMessage> {
        val due = coming.filter { it.at <= clock() }.map { TextMessage(it.number, false, it.text, clock(), read = false) }
        if (due.isNotEmpty()) { coming.removeAll { it.at <= clock() }; change { it + due } }
        return due
    }

    // ---- calls
    @Synchronized override fun place(number: String): String? {
        if (phoneKey(number) in EMERGENCY) return "this is only a simulator. Use a real phone in an emergency"
        call = Current(number, false, clock()); return null
    }
    @Synchronized override fun answer() { call?.let { if (it.talkingSince == null) it.talkingSince = clock() } }
    @Synchronized override fun decline() = finish(false)
    @Synchronized override fun hangUp() = finish(false)
    @Synchronized override fun mute(on: Boolean) { call?.muted = on }
    private fun finish(missed: Boolean) {
        val c = call ?: return; call = null
        store.update { d -> d.copy(calls = (d.calls + CallRecord(c.number, c.incoming, missed, c.since, c.talkingSince?.let { ((clock() - it) / 1000).toInt() } ?: 0)).takeLast(200)) }
    }
    @Synchronized override fun now(): LineCall? {
        val c = call ?: return null
        if (!c.incoming && c.talkingSince == null && clock() - c.since > 5_000) c.talkingSince = c.since + 5_000 // somebody picks up
        return LineCall(c.number, c.incoming, if (c.talkingSince != null) "active" else if (c.incoming) "ringing" else "dialing", c.talkingSince?.let { ((clock() - it) / 1000).toInt() } ?: 0, c.muted)
    }
    /** The number of a caller who gave up, once. */
    @Synchronized fun missed(): String? { val c = call ?: return null; if (!c.incoming || c.talkingSince != null || clock() - c.since < 25_000) return null; finish(true); return c.number }
    override fun history() = store.data.calls.reversed()

    private companion object {
        const val HOUR = 3_600_000L
        val EMERGENCY = setOf("911", "112", "999", "000", "110", "119", "100", "101", "108")
        val ANSWERS = listOf("Got it, thanks!", "Okay, see you soon.", "Sounds good.", "Can I call you later?")
        val ARRIVALS = listOf("Are you free this evening?", "Can you pick up some bread?", "I'm outside.", "Happy holidays!")
    }
}
