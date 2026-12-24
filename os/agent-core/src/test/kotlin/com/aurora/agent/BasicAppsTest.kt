package com.aurora.agent

import com.aurora.agent.agent.Agent
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.ModelRouter
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.llm.ChatMessage
import com.aurora.agent.llm.GenerateOptions
import com.aurora.agent.llm.LlmEngine
import com.aurora.agent.llm.ScriptedEngine
import com.aurora.agent.sim.PracticeTown
import com.aurora.agent.sim.SimApps
import com.aurora.agent.sim.WhenParser
import com.aurora.agent.ui.Card
import java.io.File
import java.nio.file.Files
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BasicAppsTest {
    private val zone = ZoneId.of("America/New_York")
    private var now = ZonedDateTime.of(2026, 12, 24, 10, 0, 0, 0, zone) // a Thursday
    private val dir: File = Files.createTempDirectory("apps").toFile()

    private class Phone(val apps: SimApps, val agent: Agent) { fun ask(s: String) = agent.handle(s) }
    private fun phone(engine: LlmEngine? = null, modelFirst: Boolean = false): Phone {
        val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone)
        val reg = CapabilityRegistry().also { apps.registerBuiltIns(it) }
        return Phone(apps, Agent(reg, ModelRouter(large = engine), memory = Memory(), preferFastPath = { !modelFirst }, now = { now }))
    }

    @Test fun `days and times are understood`() {
        val t = LocalDate.of(2026, 12, 24)
        assertEquals(t.plusDays(1), WhenParser.day("tomorrow", t))
        assertEquals(t.plusDays(1), WhenParser.day("next Friday", t))
        assertEquals(t.plusDays(7), WhenParser.day("Thursday", t))
        assertEquals(LocalDate.of(2027, 1, 3), WhenParser.day("3 January", t))
        assertEquals(LocalDate.of(2026, 12, 31), WhenParser.day("December 31st", t))
        assertNull(WhenParser.day("someday", t)); assertNull(WhenParser.day("2026-02-31", t))
        assertEquals(LocalTime.of(15, 30), WhenParser.time("3:30 p.m."))
        assertEquals(LocalTime.of(0, 0), WhenParser.time("12 am")); assertEquals(LocalTime.of(18, 5), WhenParser.time("18:05"))
        assertEquals(LocalTime.of(6, 30), WhenParser.time("half past six")); assertEquals(LocalTime.of(14, 45), WhenParser.time("quarter to 3 pm"))
        assertNull(WhenParser.time("25:00")); assertNull(WhenParser.time("later"))
    }

    @Test fun `calendar adds, shows, deletes and survives a restart`() {
        val p = phone()
        assertEquals("Added Dentist, tomorrow at 3:00 PM.", p.ask("add dentist to my calendar tomorrow at 3 pm").reply)
        val again = phone()
        assertEquals("Tomorrow you have Dentist at 3:00 PM.", again.ask("what's on my calendar tomorrow").reply)
        assertNotNull(again.ask("delete dentist from my calendar").cards.filterIsInstance<Card.Confirm>().singleOrNull())
        assertEquals("Deleted Dentist, tomorrow.", again.ask("yes").reply)
        assertEquals("Your calendar is empty.", again.ask("show my calendar").reply)
    }

    @Test fun `timer counts down and rings once, alarms roll to tomorrow`() {
        val p = phone()
        p.ask("set a timer for 5 minutes"); now = now.plusMinutes(2)
        assertEquals("3:00", p.apps.live().timer)
        now = now.plusMinutes(3)
        assertEquals(1, p.apps.live().events.size); assertTrue(p.apps.live().events.isEmpty())
        assertEquals("Alarm set for 7:00 AM tomorrow.", p.ask("wake me up at 7 am").reply)
        now = now.plusDays(1)
        assertTrue(p.apps.live().events.single().contains("7:00 AM"))
        assertTrue(p.ask("what time is it in Tokyo").reply.contains("Tokyo"))
    }

    @Test fun `text pad writes, extends, finds and deletes notes`() {
        val p = phone()
        p.ask("take a note paint the fence"); p.ask("add buy brushes to my last note")
        assertEquals("Found: Paint the fence, Buy brushes.", p.ask("find my note about fence").reply)
        p.ask("delete the note about fence"); p.ask("yes")
        assertEquals("No notes match \"fence\".", p.ask("find my note about fence").reply)
    }

    @Test fun `phone book saves, finds and asks before calling`() {
        val p = phone()
        assertEquals("Saved Alex, 555 0199.", p.ask("add Alex to my contacts with number 555 0199").reply)
        assertTrue(p.ask("what's Alex's number").reply.contains("555 0199"))
        assertTrue(p.ask("call Alex").calls.isEmpty())
        assertTrue(p.ask("yes").reply.startsWith("Calling Alex"))
    }

    @Test fun `camera pictures open in the photo viewer`() {
        val p = phone()
        p.ask("take a photo")
        val shown = p.ask("show my photos")
        assertTrue(shown.reply.startsWith("Photo 1 of 4: IMG_2026"), shown.reply)
        val uri = shown.cards.filterIsInstance<Card.Image>().single().uri
        assertNotNull(p.apps.photos.file(uri.removePrefix("/photo/")))
        assertNull(p.apps.photos.file("../apps.json"))
        assertTrue(p.ask("next photo").reply.startsWith("Photo 2 of 4"))
        assertTrue(p.ask("show the beach photo").reply.contains("beach"))
    }

    @Test fun `gps plans a route, follows it and arrives`() {
        val p = phone()
        assertTrue(p.ask("where am I").reply.contains("Home"))
        val r = p.ask("take me to Central Station")
        assertTrue(r.reply.startsWith("Going to Central Station"), r.reply)
        assertTrue(p.apps.gps.svg().contains("polyline"))
        assertNotNull(p.apps.live().nav)
        now = now.plusHours(1)
        assertEquals(listOf("You've arrived at Central Station."), p.apps.live().events)
        assertTrue(p.ask("where am I").reply.contains("Central Station"))
        for (a in PracticeTown.nodes.indices) for (b in PracticeTown.nodes.indices) if (a != b)
            assertEquals(PracticeTown.route(a, b).metres, PracticeTown.route(a, b).steps.sumOf { it.metres }, 0.01)
    }

    @Test fun `with model first, even exact phrases go to the model, which knows the date`() {
        val e = ScriptedEngine(listOf("""{"call":{"capability":"com.aurora.calendar.show","args":{"day":"2026-12-25"}}}""", """{"reply":"You're free tomorrow."}"""))
        val t = phone(e, modelFirst = true).ask("what's on my calendar tomorrow")
        assertEquals("npu-large", t.tier); assertEquals(listOf("com.aurora.calendar.show"), t.calls)
        assertTrue(e.prompts[0].first().content.contains("Thursday 2026-12-24 10:00"))
    }

    @Test fun `exact phrases still work when the model server is down`() {
        val down = object : LlmEngine { override val name = "down"; override fun chat(messages: List<ChatMessage>, options: GenerateOptions): String = error("refused") }
        assertEquals("fast-path", phone(down, modelFirst = true).ask("show my notes").tier)
    }

    @Test fun `everyday wording puts the right command in front of the model`() {
        val reg = CapabilityRegistry().also { SimApps(dataDir = dir).registerBuiltIns(it) }
        val wanted = mapOf(
            "grab a quick picture of this view for me" to "camera.photo", "I want to look at my pictures" to "photos.show",
            "get me up at half past six" to "clock.alarm", "I need coffee, where can I go" to "navigate.nearby",
            "walk me to the pharmacy" to "navigate.route", "do I have any meetings tomorrow" to "calendar.show",
            "put lunch with Sam in for Friday at noon" to "calendar.add", "I want to ring Priya" to "phonebook.call",
            "what is Sam's phone number" to "phonebook.find", "jot down that the boiler needs a service" to "notes.create",
            "is it late in London right now" to "clock.world", "let me know when 10 minutes are up" to "clock.timer",
        )
        val missed = wanted.filter { (q, id) -> reg.relevant(q, 10).none { it.id == "com.aurora.$id" } }
        assertEquals(emptyMap(), missed)
    }
}
