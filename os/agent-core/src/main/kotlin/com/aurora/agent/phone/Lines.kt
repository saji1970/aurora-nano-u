package com.aurora.agent.phone

import kotlinx.serialization.Serializable

/**
 * What Messages and the Phone book need from the thing they run on. On the glasses
 * these are Android's own contacts, SMS and calls through the SIM (see TelephonyLines.kt in
 * agent-service); in the simulator they are a practice phone that connects to nobody.
 */
@Serializable data class Person(val name: String, val number: String)
@Serializable data class TextMessage(val number: String, val mine: Boolean, val text: String, val at: Long, val read: Boolean = true)
@Serializable data class CallRecord(val number: String, val incoming: Boolean, val missed: Boolean, val at: Long, val seconds: Int = 0)
/** The call going on now. [state] is dialing, ringing or active. */
data class LineCall(val number: String, val incoming: Boolean, val state: String, val seconds: Int = 0, val muted: Boolean = false)

interface ContactBook {
    /** One entry per person, with their main number. */
    fun contacts(): List<Person>
    fun save(p: Person)
    fun remove(p: Person)
}

interface TextLine {
    /** Oldest first. */
    fun texts(): List<TextMessage>
    /** Returns null when it was sent, or why it wasn't. */
    fun send(number: String, text: String): String?
    fun markRead(number: String)
    fun deleteTexts(number: String)
}

interface CallLine {
    /** Returns null when the call was started, or why it wasn't. */
    fun place(number: String): String?
    fun answer(); fun decline(); fun hangUp(); fun mute(on: Boolean)
    fun now(): LineCall?
    /** Newest first. */
    fun history(): List<CallRecord>
}

/** The same phone can be written as 07700 900123 or +44 7700 900123, so only the end is compared. Senders without a number, such as a bank, are compared by name. */
fun phoneKey(s: String): String { val d = s.filter(Char::isDigit); return if (d.isEmpty() || s.any(Char::isLetter)) s.trim().lowercase() else d.takeLast(9) }

/** Finds who the user means: an exact name first, then part of a name, or a number they said. */
class Directory(private val book: ContactBook) {
    fun person(number: String) = Person(book.contacts().firstOrNull { phoneKey(it.number) == phoneKey(number) }?.name ?: number, number)
    fun find(who: String): List<Person> {
        val name = who.trim().removeSuffix("'s"); val all = book.contacts()
        val hits = all.filter { it.name.equals(name, true) }.ifEmpty { all.filter { com.aurora.agent.sim.overlap(name, it.name) > 0 } }
        return if (hits.isEmpty() && isNumber(name)) listOf(person(name)) else hits
    }
    private fun isNumber(s: String) = s.count(Char::isDigit) >= 3 && s.all { it.isDigit() || it in "+-() ." }
}
