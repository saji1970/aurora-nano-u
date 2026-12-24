package com.aurora.agent.sim

import com.aurora.agent.agent.num
import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.roundToInt

/** What the basic apps keep between runs, in one readable JSON file. */
@Serializable
data class AppData(
    val notes: List<String> = listOf("Buy milk and eggs", "Ask Priya about the demo on Friday"),
    val events: List<Event> = emptyList(),
    val contacts: List<Contact> = listOf(
        Contact("Mum", "555 0101"), Contact("Priya", "555 0102"), Contact("Sam", "555 0103"),
    ),
    val alarms: List<Alarm> = emptyList(),
) {
    /** [day] is YYYY-MM-DD, [time] is HH:mm or null for all day. */
    @Serializable data class Event(val title: String, val day: String, val time: String? = null)
    @Serializable data class Contact(val name: String, val number: String)
    @Serializable data class Alarm(val at: Long, val label: String = "")
}

class AppStorage(private val dir: File) {
    private val file = File(dir, "apps.json")
    private val json = Json { prettyPrint = true; ignoreUnknownKeys = true; encodeDefaults = true }
    val photosDir = File(dir, "photos")

    @Volatile var data: AppData =
        if (file.exists()) runCatching { json.decodeFromString(AppData.serializer(), file.readText()) }.getOrElse {
            // Never overwrite a file we could not read: keep it beside the new one.
            file.copyTo(File(dir, "apps.unreadable-${System.currentTimeMillis()}.json")); AppData()
        } else AppData()
        private set

    @Synchronized fun update(change: (AppData) -> AppData) {
        data = change(data)
        dir.mkdirs()
        val tmp = File(dir, "apps.json.tmp")
        tmp.writeText(json.encodeToString(AppData.serializer(), data))
        java.nio.file.Files.move(tmp.toPath(), file.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING)
    }
}

private val TIME = DateTimeFormatter.ofPattern("h:mm a", Locale.ENGLISH)
private val DAY = DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.ENGLISH)
private fun String.capital() = replaceFirstChar { it.uppercase() }
internal fun overlap(query: String, text: String): Int {
    val t = text.lowercase().split(Regex("[^\\p{L}0-9]+")).toSet()
    return query.lowercase().split(Regex("[^\\p{L}0-9]+")).count { it.length > 1 && it !in setOf("the", "my", "about", "note") && it in t }
}

/** Something the glasses show or say on their own, without being asked: a timer ringing, the next turn. */
@Serializable
data class Live(val timer: String? = null, val stopwatch: String? = null, val nav: String? = null, val recording: CameraApp.Recording? = null, val events: List<String> = emptyList())

class ClockApp(private val store: AppStorage, private val clock: () -> Long, private val zone: ZoneId) : CapabilityProvider {
    private var timerEndsAt: Long? = null
    private var timerLabel = ""
    private var watchStart: Long? = null

    private fun mmss(ms: Long): String { val s = ceil(ms / 1000.0).toLong(); return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60) }
    /** For speech: "9:10" could be heard as a time of day or as hours. */
    private fun spoken(ms: Long): String {
        val s = ceil(ms / 1000.0).toLong(); fun n(v: Long, w: String) = if (v == 0L) null else "$v $w" + if (v == 1L) "" else "s"
        return listOfNotNull(n(s / 3600, "hour"), n(s / 60 % 60, "minute"), if (s >= 3600) null else n(s % 60, "second")).joinToString(" ")
    }
    private fun at(ms: Long) = Instant.ofEpochMilli(ms).atZone(zone)
    private fun alarmText(a: AppData.Alarm): String {
        val t = at(a.at); val day = if (t.toLocalDate() == at(clock()).toLocalDate()) "today" else "tomorrow"
        return "${t.format(TIME)} $day" + if (a.label.isNotBlank()) " · ${a.label}" else ""
    }

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "open" -> {
            val now = at(clock()); val set = listOfNotNull(timerEndsAt?.takeIf { it > clock() }?.let { "Timer: ${mmss(it - clock())} left" }) + store.data.alarms.map { "Alarm: " + alarmText(it) }
            ToolResult.ok("It's ${now.format(TIME)}.", cards = listOf(Card.Glance(now.format(TIME), now.format(DAY)), if (set.isEmpty()) Card.Text(null, "No timers or alarms are set.") else Card.ListCard("Timers and alarms", set)))
        }
        "timer" -> {
            val m = args.num("minutes") ?: 1.0
            if (m <= 0 || m > 24 * 60) ToolResult.error("A timer must be between 1 second and 24 hours.")
            else {
                timerEndsAt = clock() + (m * 60_000).toLong(); timerLabel = args.str("label").orEmpty().trim()
                val label = if (m < 1) "${(m * 60).roundToInt()} sec" else if (m == m.toLong().toDouble()) "${m.toLong()} min" else "$m min"
                ToolResult.ok("Timer set for $label.", cards = listOf(Card.Glance(label, "timer started" + if (timerLabel.isEmpty()) "" else " · $timerLabel")))
            }
        }
        "timer_status" -> {
            val end = timerEndsAt
            if (end == null || end <= clock()) ToolResult.ok("No timer is running.")
            else ToolResult.ok("${spoken(end - clock())} left on the timer.", cards = listOf(Card.Glance(mmss(end - clock()), "left on timer")))
        }
        "alarm" -> {
            val t = WhenParser.time(args.str("time").orEmpty())
            if (t == null) ToolResult.error("I didn't understand the time \"${args.str("time")}\". Say it like 7:30 am.")
            else {
                val now = at(clock())
                var due = now.with(t); if (!due.isAfter(now)) due = now.toLocalDate().plusDays(1).atTime(t).atZone(zone)
                val a = AppData.Alarm(due.toInstant().toEpochMilli(), args.str("label").orEmpty())
                store.update { d -> d.copy(alarms = (d.alarms + a).sortedBy { it.at }) }
                ToolResult.ok("Alarm set for ${alarmText(a)}.", cards = listOf(Card.Glance(due.format(TIME), "alarm " + alarmText(a).substringAfter("M "))))
            }
        }
        "alarms" -> store.data.alarms.let { l ->
            if (l.isEmpty()) ToolResult.ok("No alarms are set.")
            else ToolResult.ok("You have ${l.size} alarm${if (l.size == 1) "" else "s"}. The next is ${alarmText(l.first())}.", cards = listOf(Card.ListCard("Alarms", l.map(::alarmText))))
        }
        "cancel" -> if (args.str("what") == "alarms") {
            val n = store.data.alarms.size; store.update { it.copy(alarms = emptyList()) }
            ToolResult.ok(if (n == 0) "There were no alarms to cancel." else "Cancelled $n alarm${if (n == 1) "" else "s"}.")
        } else { val had = timerEndsAt != null; timerEndsAt = null; ToolResult.ok(if (had) "Timer cancelled." else "No timer is running.") }
        "stopwatch" -> {
            val start = watchStart
            if (args.str("action") == "start") { watchStart = clock(); ToolResult.ok("Stopwatch started.", cards = listOf(Card.Glance("0:00", "stopwatch running"))) }
            else if (start == null) ToolResult.ok("The stopwatch isn't running.")
            else {
                val txt = (clock() - start).let { "%d:%02d".format(it / 60_000, it / 1000 % 60) }
                val stop = args.str("action") == "stop"; if (stop) watchStart = null
                ToolResult.ok(if (stop) "Stopped at $txt." else "The stopwatch is at $txt.", cards = listOf(Card.Glance(txt, if (stop) "stopwatch stopped" else "stopwatch running")))
            }
        }
        "world" -> {
            val city = args.str("city").orEmpty().trim()
            val z = zoneOf(city)
            if (z == null) ToolResult.error("I don't know the time zone for $city. Try the nearest big city.")
            else { val t = Instant.ofEpochMilli(clock()).atZone(z); ToolResult.ok("It's ${t.format(TIME)} in ${city.capital()}, ${t.format(DAY)}.", cards = listOf(Card.Glance(t.format(TIME), "${city.capital()} · ${t.format(DAY)}"))) }
        }
        else -> ToolResult.error("unknown clock command")
    }

    /** Fills in the running clocks and rings anything that is due (each rings once). */
    @Synchronized fun live(): Live {
        val now = clock(); val rang = mutableListOf<String>()
        timerEndsAt?.let { if (it <= now) { timerEndsAt = null; rang += if (timerLabel.isEmpty()) "Time's up. Your timer has finished." else "Time's up: $timerLabel." } }
        val (due, later) = store.data.alarms.partition { it.at <= now }
        if (due.isNotEmpty()) {
            store.update { it.copy(alarms = later) }
            due.forEach { rang += "Alarm. It's ${at(it.at).format(TIME)}" + if (it.label.isNotBlank()) ": ${it.label}." else "." }
        }
        return Live(timer = timerEndsAt?.let { mmss(it - now) }, stopwatch = watchStart?.let { "%d:%02d".format((now - it) / 60_000, (now - it) / 1000 % 60) }, events = rang)
    }

    private fun zoneOf(city: String): ZoneId? {
        val key = city.lowercase().trim().replace(' ', '_')
        ALIAS[key]?.let { return ZoneId.of(it) }
        return ZoneId.getAvailableZoneIds().filter { '/' in it && !it.startsWith("Etc") && !it.startsWith("SystemV") }
            .firstOrNull { it.substringAfterLast('/').lowercase() == key }?.let { ZoneId.of(it) }
    }
    private companion object {
        val ALIAS = mapOf("mumbai" to "Asia/Kolkata", "delhi" to "Asia/Kolkata", "new_delhi" to "Asia/Kolkata", "bangalore" to "Asia/Kolkata", "bengaluru" to "Asia/Kolkata",
            "chennai" to "Asia/Kolkata", "hyderabad" to "Asia/Kolkata", "kochi" to "Asia/Kolkata", "india" to "Asia/Kolkata", "san_francisco" to "America/Los_Angeles",
            "seattle" to "America/Los_Angeles", "boston" to "America/New_York", "washington" to "America/New_York", "miami" to "America/New_York", "new_york_city" to "America/New_York",
            "houston" to "America/Chicago", "dallas" to "America/Chicago", "beijing" to "Asia/Shanghai", "abu_dhabi" to "Asia/Dubai", "japan" to "Asia/Tokyo", "geneva" to "Europe/Zurich",
            "manchester" to "Europe/London", "edinburgh" to "Europe/London", "barcelona" to "Europe/Madrid", "milan" to "Europe/Rome", "munich" to "Europe/Berlin", "frankfurt" to "Europe/Berlin")
    }
}

class CalendarApp(private val store: AppStorage, private val now: () -> ZonedDateTime) : CapabilityProvider {
    private fun clockText(e: AppData.Event) = e.time?.let { LocalTime.parse(it).format(TIME) } ?: "All day"
    private fun dayText(d: LocalDate): String { val today = now().toLocalDate(); return when (d) { today -> "today"; today.plusDays(1) -> "tomorrow"; else -> d.format(DAY) } }
    private fun sorted(l: List<AppData.Event>) = l.sortedWith(compareBy({ it.day }, { it.time ?: "" }))

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "add" -> {
            val day = WhenParser.day(args.str("day").orEmpty(), now().toLocalDate()); val said = args.str("time")?.takeIf { it.isNotBlank() }
            val time = said?.let { WhenParser.time(it) }
            if (day == null) ToolResult.error("I didn't understand the day \"${args.str("day")}\". Use today, tomorrow, a weekday or YYYY-MM-DD.")
            else if (said != null && time == null) ToolResult.error("I didn't understand the time \"$said\". Say it like 3 pm.")
            else {
                val e = AppData.Event(args.str("title").orEmpty().trim().capital(), day.toString(), time?.format(DateTimeFormatter.ofPattern("HH:mm")))
                store.update { it.copy(events = sorted(it.events + e)) }
                ToolResult.ok("Added ${e.title}, ${dayText(day)}${if (time != null) " at ${clockText(e)}" else ""}.", cards = listOf(Card.Text(e.title, "${dayText(day).capital()}\n${clockText(e)}")))
            }
        }
        "show" -> {
            val said = args.str("day")?.takeIf { it.isNotBlank() }; val today = now().toLocalDate()
            val day = said?.let { WhenParser.day(it, today) }
            if (said != null && day == null) ToolResult.error("I didn't understand the day \"$said\". Use today, tomorrow, a weekday or YYYY-MM-DD.")
            else if (day != null) {
                val l = store.data.events.filter { it.day == day.toString() }
                if (l.isEmpty()) ToolResult.ok("Nothing on your calendar ${dayText(day)}.", cards = listOf(Card.Text(dayText(day).capital(), "Nothing planned")))
                else ToolResult.ok("${dayText(day).capital()} you have ${l.joinToString(", ") { it.title + (it.time?.let { _ -> " at ${clockText(it)}" } ?: "") }}.",
                    cards = listOf(Card.ListCard(dayText(day).capital(), l.map { "${clockText(it)} · ${it.title}" })))
            } else {
                val l = store.data.events.filter { it.day >= today.toString() }.take(5)
                if (l.isEmpty()) ToolResult.ok("Your calendar is empty.", cards = listOf(Card.Text("Coming up", "Nothing planned")))
                else l.first().let { e -> ToolResult.ok("Next is ${e.title}, ${dayText(LocalDate.parse(e.day))}${if (e.time != null) " at ${clockText(e)}" else ""}.",
                    cards = listOf(Card.ListCard("Coming up", l.map { "${dayText(LocalDate.parse(it.day)).capital()}, ${clockText(it)} · ${it.title}" }))) }
            }
        }
        "delete" -> {
            val q = args.str("title").orEmpty()
            val hit = store.data.events.filter { overlap(q, it.title) > 0 }.maxByOrNull { overlap(q, it.title) }
            if (hit == null) ToolResult.ok("There is no event called \"$q\" on your calendar.")
            else { store.update { it.copy(events = it.events - hit) }; ToolResult.ok("Deleted ${hit.title}, ${dayText(LocalDate.parse(hit.day))}.") }
        }
        else -> ToolResult.error("unknown calendar command")
    }
}

class TextpadApp(private val store: AppStorage) : CapabilityProvider {
    private fun find(q: String) = store.data.notes.withIndex().filter { overlap(q, it.value) > 0 }.maxByOrNull { overlap(q, it.value) }

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "create" -> {
            val t = args.str("text").orEmpty().trim().capital()
            if (t.isEmpty()) ToolResult.error("The note is empty.")
            else { store.update { it.copy(notes = listOf(t) + it.notes) }; ToolResult.ok("Saved a note: $t.", cards = listOf(Card.Text("Note saved", t))) }
        }
        "append" -> {
            val q = args.str("note")?.takeIf { it.isNotBlank() }
            val hit = if (q == null) store.data.notes.withIndex().firstOrNull() else find(q)
            if (hit == null) ToolResult.ok("I couldn't find that note." + if (store.data.notes.isEmpty()) "" else " Your notes are: ${store.data.notes.take(8).joinToString("; ")}.")
            else {
                val t = hit.value + "\n" + args.str("text").orEmpty().trim().capital()
                store.update { d -> d.copy(notes = d.notes.mapIndexed { i, n -> if (i == hit.index) t else n }) }
                ToolResult.ok("Added to the note that starts \"${hit.value.lineSequence().first().take(60)}\".", cards = listOf(Card.Text("Note", t)))
            }
        }
        "list" -> store.data.notes.let { l ->
            if (l.isEmpty()) ToolResult.ok("You have no notes.") else
                ToolResult.ok("You have ${l.size} note${if (l.size == 1) "" else "s"}. The latest is: ${l.first().replace("\n", ", ")}.", cards = listOf(Card.ListCard("Notes", l.take(5).map { it.replace("\n", ", ") })))
        }
        "search" -> {
            val q = args.str("query").orEmpty(); val hits = store.data.notes.filter { overlap(q, it) > 0 }
            if (hits.isEmpty()) ToolResult.ok("No notes match \"$q\".")
            else ToolResult.ok("Found: ${hits.first().replace("\n", ", ")}.", cards = listOf(Card.ListCard("Notes about $q", hits.take(5).map { it.replace("\n", ", ") })))
        }
        "delete" -> {
            val hit = find(args.str("note").orEmpty())
            if (hit == null) ToolResult.ok("I couldn't find that note.")
            else { store.update { d -> d.copy(notes = d.notes.filterIndexed { i, _ -> i != hit.index }) }; ToolResult.ok("Deleted the note: ${hit.value.replace("\n", ", ")}.") }
        }
        else -> ToolResult.error("unknown text pad command")
    }
}

class PhoneBookApp(private val store: AppStorage) : CapabilityProvider {
    private fun find(q: String): List<AppData.Contact> {
        val name = q.trim().removeSuffix("'s")
        return store.data.contacts.filter { it.name.equals(name, true) }.ifEmpty { store.data.contacts.filter { overlap(name, it.name) > 0 } }
    }

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        val name = args.str("name").orEmpty().trim()
        return when (capabilityId.substringAfterLast('.')) {
            "list" -> store.data.contacts.let { l -> ToolResult.ok(if (l.isEmpty()) "Your phone book is empty." else "You have ${l.size} contact${if (l.size == 1) "" else "s"}.",
                cards = if (l.isEmpty()) emptyList() else listOf(Card.ListCard("Phone book", l.map { "${it.name} · ${it.number}" }))) }
            "find" -> withOne(name) { c -> ToolResult.ok("${c.name}'s number is ${c.number}.", cards = listOf(Card.Text(c.name, c.number), Card.Action("Call ${c.name}", utterance = "call ${c.name}"))) }
            "add" -> {
                val number = args.str("number").orEmpty().trim()
                if (name.isEmpty() || number.count { it.isDigit() } < 3) ToolResult.error("I need a name and a phone number.")
                else {
                    val c = AppData.Contact(name.capital(), number)
                    store.update { d -> d.copy(contacts = (d.contacts.filterNot { it.name.equals(name, true) } + c).sortedBy { it.name.lowercase() }) }
                    ToolResult.ok("Saved ${c.name}, $number.", cards = listOf(Card.Text(c.name, number)))
                }
            }
            "call" -> withOne(name) { c -> ToolResult.ok("Calling ${c.name}. This is a simulated call; no phone is connected.", cards = listOf(Card.Glance("Calling…", "${c.name} · ${c.number} · simulated"))) }
            "delete" -> withOne(name) { c -> store.update { it.copy(contacts = it.contacts - c) }; ToolResult.ok("Deleted ${c.name} from your phone book.") }
            else -> ToolResult.error("unknown phone book command")
        }
    }

    private fun withOne(name: String, use: (AppData.Contact) -> ToolResult): ToolResult {
        val hits = find(name)
        return when (hits.size) {
            0 -> ToolResult.ok("$name isn't in your phone book.")
            1 -> use(hits.first())
            else -> ToolResult.ok("Which one: ${hits.joinToString(" or ") { it.name }}?", cards = listOf(Card.ListCard("Matching contacts", hits.map { "${it.name} · ${it.number}" })))
        }
    }
}

/** The photo viewer. It shows real picture files from the photos folder, so users can drop their own in. */
class PhotosApp(private val store: AppStorage, private val clock: () -> Long) : CapabilityProvider {
    private var open: String? = null

    init {
        val dir = store.photosDir
        if (!dir.exists()) {
            dir.mkdirs()
            listOf("beach" to 3, "mountains" to 2, "city at night" to 1).forEach { (n, age) ->
                File(dir, "$n.svg").apply { writeText(SampleArt.scene(n)); setLastModified(clock() - age * 86_400_000L) }
            }
        }
    }

    private fun files(): List<File> = store.photosDir.listFiles { f -> f.isFile && f.extension.lowercase() in TYPES }.orEmpty()
        .sortedWith(compareByDescending<File> { it.lastModified() }.thenByDescending { it.name })
    fun file(name: String): File? = files().firstOrNull { it.name == name }

    /** Saves what the camera sees, or a drawing of the practice street when there is no picture. */
    fun take(jpeg: ByteArray? = null): File {
        val stamp = DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss").withZone(ZoneId.systemDefault()).format(Instant.ofEpochMilli(clock()))
        val ext = if (jpeg == null) "svg" else "jpg"; var f = File(store.photosDir, "IMG_$stamp.$ext"); var n = 2
        while (f.exists()) f = File(store.photosDir, "IMG_${stamp}_${n++}.$ext")
        if (jpeg == null) f.writeText(SampleArt.scene("street")) else f.writeBytes(jpeg); return f
    }
    fun card(f: File, caption: String) = Card.Image("/photo/" + java.net.URLEncoder.encode(f.name, "UTF-8").replace("+", "%20"), caption)

    @Synchronized override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        val all = files()
        if (all.isEmpty()) return ToolResult.ok("You have no photos yet. Say \"take a photo\".")
        val at = all.indexOfFirst { it.name == open }
        return when (capabilityId.substringAfterLast('.')) {
            "show" -> {
                val q = args.str("query")?.takeIf { it.isNotBlank() && it.lowercase() !in setOf("newest", "latest", "last", "recent", "all", "photo", "photos") }
                val hit = if (q == null) all.first() else all.filter { overlap(q, it.nameWithoutExtension) > 0 }.maxByOrNull { overlap(q, it.nameWithoutExtension) }
                if (hit == null) ToolResult.ok("No photo is called \"$q\". Your photos are: ${all.take(12).joinToString(", ") { it.nameWithoutExtension }}.") else view(all, all.indexOf(hit))
            }
            "next" -> view(all, if (at < 0) 0 else (at + 1) % all.size)
            "previous" -> view(all, if (at < 0) 0 else (at - 1 + all.size) % all.size)
            "delete" -> if (at < 0) ToolResult.ok("No photo is open. Say \"show my photos\" first.")
                else { val f = all[at]; open = null; if (f.delete()) ToolResult.ok("Deleted ${f.nameWithoutExtension}.") else ToolResult.error("I couldn't delete that photo.") }
            else -> ToolResult.error("unknown photo command")
        }
    }

    private fun view(all: List<File>, i: Int): ToolResult {
        val f = all[i]; open = f.name
        return ToolResult.ok("Photo ${i + 1} of ${all.size}: ${f.nameWithoutExtension}.",
            cards = listOf(card(f, "${f.nameWithoutExtension} · ${i + 1} of ${all.size}"), Card.Action("Next photo", utterance = "next photo")))
    }
    companion object { val TYPES = mapOf("jpg" to "image/jpeg", "jpeg" to "image/jpeg", "png" to "image/png", "gif" to "image/gif", "webp" to "image/webp", "svg" to "image/svg+xml") }
}

/** GPS on the [real] map when the user turned that on, otherwise in the [PracticeTown]. The walk is simulated, [SPEEDUP] times faster than real walking so there is something to see. */
class GpsApp(private val clock: () -> Long, val real: RealMap = RealMap()) : CapabilityProvider {
    /** Where the wearer looks, in degrees clockwise from north. */
    @Volatile var heading = 0; set(v) { field = Math.floorMod(v, 360); real.heading = field }
    private class Trip(val to: PracticeTown.Place, val route: PracticeTown.Route, val start: Long, val mode: String) { val speed = if (mode == "cycle") 4.2 else 1.4 }
    private var node = 0
    private var trip: Trip? = null

    private fun done(t: Trip) = ((clock() - t.start) / 1000.0 * t.speed * SPEEDUP).coerceAtMost(t.route.metres)
    private fun me() = trip?.let { PracticeTown.along(it.route, done(it)) } ?: PracticeTown.nodes[node]
    /** The junction the wearer is at or closest to. */
    private fun nearestNode(): Int { val p = me(); return PracticeTown.nodes.indices.minBy { PracticeTown.dist(PracticeTown.nodes[it], p) } }
    private fun map(caption: String) = Card.Image("/map.svg", caption)
    private fun minutes(t: Trip, m: Double) = ceil(m / t.speed / 60).toInt().coerceAtLeast(1)

    fun svg() = synchronized(this) { PracticeTown.svg(me(), trip?.route, heading) }

    /** The turn ahead: arrow, metres until it, and what to do. */
    private fun ahead(t: Trip): String {
        var left = done(t)
        t.route.steps.forEachIndexed { i, s ->
            if (left < s.metres) {
                val next = t.route.steps.getOrNull(i + 1); val m = (s.metres - left).roundToInt()
                return if (next == null) "↑ $m m to ${t.to.name}" else "${next.arrow} in $m m: ${next.text.substringBefore(" for ")}"
            }
            left -= s.metres
        }
        return "Arriving at ${t.to.name}"
    }

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when {
        capabilityId.endsWith(".facing") -> PracticeTown.compass(heading.toDouble()).let { ToolResult.ok("You're facing $it.", cards = listOf(Card.Glance(it.capital(), "$heading°"))) }
        real.on -> real.invoke(capabilityId, args)
        else -> practice(capabilityId, args)
    }
    @Synchronized private fun practice(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "route" -> {
            val q = args.str("destination").orEmpty(); val from = nearestNode(); val to = PracticeTown.find(q, from).firstOrNull { it.node != from } ?: PracticeTown.find(q, from).firstOrNull()
            if (to == null) ToolResult.error("I can't find $q in the practice town. Places: ${PracticeTown.places.joinToString(", ") { it.name }}.")
            else if (to.node == from) ToolResult.ok("You're already at ${to.name}.", cards = listOf(map("You are at ${to.name}")))
            else {
                val r = PracticeTown.route(from, to.node); val t = Trip(to, r, clock(), args.str("mode") ?: "walk"); trip = t; node = from
                ToolResult.ok("Going to ${to.name}, ${r.metres.roundToInt()} metres, about ${minutes(t, r.metres)} minutes. ${r.steps.first().text}.",
                    JsonArray(r.steps.map { JsonPrimitive(it.text) }), listOf(map("${to.name} · ${r.metres.roundToInt()} m · ${minutes(t, r.metres)} min"), Card.ListCard("Directions", r.steps.map { "${it.arrow} ${it.text}" })))
            }
        }
        "where" -> {
            val n = nearestNode(); val place = PracticeTown.places.first { it.node == n }
            val street = PracticeTown.roads.first { it.a == n || it.b == n }.street
            ToolResult.ok("You're near ${place.name} on $street, in the practice town.", cards = listOf(map("Near ${place.name} · $street")))
        }
        "next" -> trip?.let { t -> val left = t.route.metres - done(t); ToolResult.ok("${ahead(t)}. ${left.roundToInt()} metres left.", cards = listOf(Card.Glance("${left.roundToInt()} m", "left to ${t.to.name}"), map(ahead(t)))) }
            ?: ToolResult.ok("No route is running.")
        "show", "pretend" -> ToolResult.ok("The practice town is the only map while the street map is off.", cards = listOf(map("Practice town")))
        "stop" -> if (trip == null) ToolResult.ok("No route is running.") else { node = nearestNode(); trip = null; ToolResult.ok("Directions stopped.") }
        "nearby" -> {
            val k = args.str("kind").orEmpty(); val from = nearestNode(); val hits = PracticeTown.find(k, from)
            if (hits.isEmpty()) ToolResult.ok("There is no $k in the practice town.")
            else {
                val items = hits.map { "${it.name} · ${PracticeTown.route(from, it.node).metres.roundToInt()} m" }
                ToolResult.ok(if (hits.first().node == from) "You're right by ${hits.first().name}." else "The nearest is ${hits.first().name}, ${items.first().substringAfter("· ").replace(" m", " metres")} away.",
                    cards = listOf(Card.ListCard("${k.capital()} nearby", items), Card.Action("Directions to ${hits.first().name}", utterance = "navigate to ${hits.first().name}")))
            }
        }
        else -> ToolResult.error("unknown GPS command")
    }

    @Synchronized fun live(): Live {
        if (real.on) return real.live()
        val t = trip ?: return Live()
        if (done(t) >= t.route.metres) { node = t.to.node; trip = null; return Live(events = listOf("You've arrived at ${t.to.name}.")) }
        return Live(nav = ahead(t))
    }
    companion object { const val SPEEDUP = 6 }
}

/** Drawn sample pictures, so the photo viewer has something to show on first run. */
object SampleArt {
    fun scene(name: String): String = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 340">""" + when (name) {
        "beach" -> """<rect width="600" height="340" fill="#7fd0f0"/><circle cx="470" cy="75" r="38" fill="#ffe08a"/><rect y="165" width="600" height="80" fill="#1c86b0"/><path d="M0 240Q150 215 300 240T600 235V340H0Z" fill="#f0d49a"/><path d="M130 285l55-95 55 95Z" fill="#e4572e"/><rect x="183" y="190" width="4" height="110" fill="#6b4a2b"/>"""
        "mountains" -> """<rect width="600" height="340" fill="#f6b98a"/><path d="M0 260L140 90 240 210 370 60 600 270V340H0Z" fill="#5b5f97"/><path d="M325 112L370 60 420 107 392 100 370 118 350 102Z" fill="#fff"/><path d="M0 290Q200 230 380 285T600 275V340H0Z" fill="#2f6b4f"/>"""
        "city at night" -> """<rect width="600" height="340" fill="#101a3a"/><circle cx="90" cy="65" r="24" fill="#f4f1d0"/>""" + (0..8).joinToString("") { i ->
            val h = 100 + (i * 67) % 130; """<rect x="${i * 68}" y="${340 - h}" width="60" height="$h" fill="#26335e"/>""" + (0 until h / 30).joinToString("") { r -> """<rect x="${i * 68 + 10 + (r * 17 + i * 11) % 30}" y="${350 - h + r * 28}" width="9" height="12" fill="#ffd166"/>""" } }
        else -> """<rect width="600" height="170" fill="#4b6675"/><rect y="170" width="600" height="170" fill="#33383a"/><rect x="40" y="60" width="150" height="190" fill="#5a4a3c"/><rect x="250" y="90" width="130" height="160" fill="#4c5660"/><rect x="440" y="40" width="130" height="210" fill="#574e46"/><rect x="215" y="105" width="200" height="30" rx="4" fill="#1d5a3a"/><text x="315" y="125" text-anchor="middle" fill="#ddffee" font-family="sans-serif" font-size="13">RUA DAS FLORES — SAÍDA</text>"""
    } + "</svg>"
}
