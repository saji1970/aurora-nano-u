package com.aurora.agent.sim

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.temporal.TemporalAdjusters

/** Turns spoken days and times ("tomorrow", "next friday", "3 pm") into dates. Returns null when it can't tell. */
object WhenParser {
    private val MONTHS = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
    private val HOURS = listOf("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve")

    fun day(text: String, today: LocalDate): LocalDate? {
        val t = text.lowercase().replace(",", " ").replace(Regex("\\s+"), " ").trim().removePrefix("on ").removePrefix("for ").removePrefix("the ")
        when (t) {
            "today", "tonight", "this morning", "this afternoon", "this evening" -> return today
            "tomorrow", "tomorrow morning", "tomorrow afternoon", "tomorrow evening" -> return today.plusDays(1)
            "day after tomorrow" -> return today.plusDays(2)
        }
        Regex("(\\d{4})-(\\d{1,2})-(\\d{1,2}).*").matchEntire(t)?.let { m ->
            val (y, mo, d) = m.destructured
            return runCatching { LocalDate.of(y.toInt(), mo.toInt(), d.toInt()) }.getOrNull()
        }
        val weekday = t.removePrefix("next ").removePrefix("this ").removePrefix("coming ")
        DayOfWeek.entries.firstOrNull { it.name.lowercase() == weekday || it.name.lowercase().take(3) == weekday }
            ?.let { return today.with(TemporalAdjusters.next(it)) }
        val m = Regex("(\\d{1,2})(?:st|nd|rd|th)?(?: of)? ([a-z]+)(?: (\\d{4}))?").matchEntire(t)
            ?.let { Triple(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }
            ?: Regex("([a-z]+) (\\d{1,2})(?:st|nd|rd|th)?(?: (\\d{4}))?").matchEntire(t)
                ?.let { Triple(it.groupValues[2], it.groupValues[1], it.groupValues[3]) }
            ?: return null
        val month = MONTHS.indexOf(m.second.take(3)) + 1
        if (month == 0) return null
        val date = runCatching { LocalDate.of(m.third.toIntOrNull() ?: today.year, month, m.first.toInt()) }.getOrNull() ?: return null
        // "3 January" said in December means the coming one.
        return if (m.third.isEmpty() && date < today) date.plusYears(1) else date
    }

    fun time(text: String): LocalTime? {
        val t = text.lowercase().replace(".", "").replace("o'clock", "").trim().removePrefix("at ").trim()
        when (t) { "noon", "midday" -> return LocalTime.NOON; "midnight" -> return LocalTime.MIDNIGHT }
        Regex("(half past|quarter past|quarter to) (\\d{1,2}|[a-z]+)\\s*(am|pm)?").matchEntire(t)?.let { p ->
            val h = p.groupValues[2].toIntOrNull() ?: (HOURS.indexOf(p.groupValues[2]) + 1).takeIf { it > 0 } ?: return null
            val on = time("$h ${p.groupValues[3]}") ?: return null
            return when (p.groupValues[1]) { "half past" -> on.plusMinutes(30); "quarter past" -> on.plusMinutes(15); else -> on.minusMinutes(15) }
        }
        val m = Regex("(\\d{1,2})(?::(\\d{2}))?(?::\\d{2})?\\s*(am|pm)?(?: in the (?:morning|afternoon|evening))?").matchEntire(t) ?: return null
        var h = m.groupValues[1].toInt()
        val min = m.groupValues[2].toIntOrNull() ?: 0
        val half = m.groupValues[3].ifEmpty { if ("morning" in t) "am" else if ("afternoon" in t || "evening" in t) "pm" else "" }
        if (half.isNotEmpty() && h !in 1..12 && !(half == "pm" && h in 13..23)) return null
        if (half == "pm" && h < 12) h += 12
        if (half == "am" && h == 12) h = 0
        return runCatching { LocalTime.of(h, min) }.getOrNull()
    }
}
