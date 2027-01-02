package com.aurora.agent

import com.aurora.agent.agent.Agent
import com.aurora.agent.agent.FastPathRouter
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.ModelRouter
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.llm.ChatMessage
import com.aurora.agent.llm.GenerateOptions
import com.aurora.agent.llm.LlmEngine
import com.aurora.agent.llm.ScriptedEngine
import com.aurora.agent.sim.AuroraSim
import com.aurora.agent.sim.PracticeTown
import com.aurora.agent.sim.PublicWeb
import com.aurora.agent.sim.SimApps
import com.aurora.agent.sim.WebFetcher
import com.aurora.agent.sim.WebPage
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
        assertEquals("3 minutes left on the timer.", p.ask("how long is left").reply)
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
            "is it late in London right now" to "clock.world", "I feel like watching a clip" to "videos.play", "check the internet for train strikes" to "browser.search", "let me know when 10 minutes are up" to "clock.timer",
        )
        val missed = wanted.filter { (q, id) -> reg.relevant(q, 10).none { it.id == "com.aurora.$id" } }
        assertEquals(emptyMap(), missed)
    }

    @Test fun `video player plays, pauses, moves on and closes`() {
        val p = phone()
        assertEquals(2, p.ask("open video player").cards.size)
        val play = p.ask("play the fractal zoom video")
        val uri = play.cards.filterIsInstance<Card.Image>().single().uri
        assertEquals("/video/fractal%20zoom.mp4", uri)
        assertTrue(p.apps.videos.file("fractal zoom.mp4")!!.length() > 10_000)
        assertNull(p.apps.videos.file("../apps.json"))
        assertEquals("$uri?paused=1", p.ask("pause the video").cards.filterIsInstance<Card.Image>().single().uri)
        assertEquals("Playing fractal zoom.", p.ask("resume the video").reply)
        assertEquals("Playing colour waves.", p.ask("next video").reply)
        assertEquals("Video closed.", p.ask("stop the video").reply)
    }

    @Test fun `browser opens pages, follows links and goes back`() {
        val asked = mutableListOf<String>()
        val web = WebFetcher { url ->
            asked += url
            val body = if ("api.php" in url) """{"query":{"pages":{"9":{"index":2,"title":"Moon","extract":"The Moon."},"5":{"index":1,"title":"Solar eclipse","extract":"The Moon covers the Sun."}}}}"""
            else "<html><head><title>News &amp; more</title><script>var x='<p>no</p>'</script></head><body><nav><a href='/nav'>Menu item</a></nav><h1>Hello</h1><p>First &#8211; text.</p>" +
                "<p>${"Long sentence here. ".repeat(60)}</p><a href='/story?a=1&amp;b=2'>The big <b>story</b></a><p><a href='javascript:bad()'>Bad link</a></p></body></html>"
            WebPage(url, if ("api.php" in url) "application/json" else "text/html; charset=utf-8", body)
        }
        val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone, web)
        val agent = Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter())
        val t = agent.handle("open website example.com/news")
        assertEquals("https://example.com/news", asked.last()); assertEquals("News & more.", t.reply)
        val page = t.cards.filterIsInstance<Card.Page>().single()
        assertEquals(listOf(Card.Page.Block("h", "Hello"), Card.Page.Block("p", "First – text.")), page.blocks.take(2))
        assertTrue(agent.handle("read more").reply.contains("part 2"))
        while (true) { val m = agent.handle("read more"); if (m.cards.any { it is Card.Page && it.blocks.any { b -> b.text == "The big story" && b.link == 1 } }) break; assertTrue("end" !in m.reply) }
        agent.handle("open link 1"); assertEquals("https://example.com/story?a=1&b=2", asked.last())
        assertEquals("There is no link 9 on this screen.", agent.handle("open link 9").reply)
        assertTrue(agent.handle("go back").reply.contains("part "))
        val found = agent.handle("search the web for solar eclipse")
        assertEquals("Results for solar eclipse. First: Solar eclipse.", found.reply)
        assertTrue(found.cards.any { it is Card.Page && it.blocks.any { b -> b.text == "The Moon covers the Sun." } })
        agent.handle("open link 1"); assertEquals("https://en.wikipedia.org/wiki/Solar_eclipse", asked.last())
    }

    @Test fun `page code never leaks into the text`() {
        // Wikipedia keeps wiki code with ">" and tags inside quoted attributes.
        val html = """<html><title>T</title><body><header>Logo</header><main><h2 data-mw='{"wt":"<b>x</b>\n</div>\n"},"i":0}}]}'>From today's article</h2>
            <p>One <a href="/a" title="a > b">big ship</a><sup class="reference"><a href="#c">[1]</a></sup> &amp; 5 < 6.<br>Two</p><div class="navbox"><div>Hide</div>me</div><!-- a > b --><ul><li><a href='/b'>Story one</a></li><li>Plain item</li></ul>
            <script>if (a < b) document.write("<p>bad</p>")</script><p hidden>x</p><div style="display:none">secret</div>${"<p>Filler text number one two three.</p>".repeat(1)}<p>${"Words here. ".repeat(30)}</p></main><footer>Foot</footer></body></html>"""
        val r = com.aurora.agent.sim.Reader.of(WebPage("https://x.org/", "text/html", html))
        val b = r.parts.flatMap { it.blocks }
        assertEquals(listOf("h:From today's article", "p:One big ship & 5 < 6.", "p:Two", "link:Story one", "li:Plain item"), b.take(5).map { it.kind + ":" + it.text })
        val all = b.joinToString(" ") { it.text }
        for (bad in listOf("wt", "Hide", "me ", "bad", "secret", "Foot", "Logo", "[1]")) assertTrue(bad !in all, bad)
        assertEquals(listOf("Story one" to "https://x.org/b", "big ship" to "https://x.org/a"), r.parts[0].links)
        for (junk in listOf("<", "<a href='", "<p", "<div x=", "a < b", "<svg/>ok", "</")) com.aurora.agent.sim.Reader.of(WebPage("https://x.org/", "text/html", junk)) // must not fail or hang
    }

    @Test fun `browser refuses this computer and the home network`() {
        for (bad in listOf("http://127.0.0.1/", "http://localhost/", "http://192.168.1.1/", "http://10.0.0.1/", "http://169.254.169.254/", "http://[::1]/", "file:///etc/passwd", "http://example.com:8080/", "http://100.64.0.1/"))
            assertTrue(runCatching { PublicWeb.check(java.net.URI(bad)) }.exceptionOrNull() is IllegalArgumentException, bad)
    }

    @Test fun `each app opens from many natural phrases without a model`() {
        val reg = CapabilityRegistry().also { SimApps(dataDir = dir).registerBuiltIns(it) }
        val router = FastPathRouter(reg)
        val table = """
            photos.show: show my photos|Show me my photos|show photos|open my pictures|can I see my pictures|let me see my photos|I want to see my photos please|view my pics|open the gallery|show me the beach picture|show my photos now
            photos.next: next photo|show me the next picture
            videos.list: show my videos|open video player|what videos do I have|show me my videos
            videos.play: play a video|play the fractal zoom video|watch a movie|can you play a video for me|resume the video
            videos.pause: pause the video
            videos.stop: stop the video|close the video
            browser.home: open the web browser|open chrome|open internet explorer|I want to browse the internet
            browser.open: open website bbc.com|visit bbc.com|go to the website bbc.com/news|open the bbc.com website
            browser.search: search the web for solar eclipse|google solar eclipse|look up solar eclipse|search for solar eclipse
            browser.link: open link 2|click link two
            browser.back: go back
            browser.more: read more|scroll down
            navigate.where: where am I|show me the map|open the map|open GPS|what's my location|what is my location
            navigate.route: take me to Central Station|take me to the library|how do I get to the museum|I want to go to the bank|navigate to City Park
            navigate.nearby: find a cafe near me|where’s the nearest pharmacy|where is the nearest pharmacy|is there a bank nearby
            navigate.stop: stop navigation|cancel the route
            clock.open: open clock|show me the clock
            clock.timer: set a timer for 5 minutes|start a timer for ten minutes|5 minute timer|can you set a 3 minute timer
            clock.timer_status: how much time is left|check the timer
            clock.alarm: set an alarm for 7 am|wake me up at 6:30|set alarm for 7 pm
            clock.alarms: show my alarms|do I have any alarms
            clock.cancel: cancel the timer|cancel all alarms|turn off my alarms
            clock.world: what time is it in Tokyo|what's the time in London|what is the time in Paris|time in Delhi
            clock.stopwatch: start the stopwatch|stop stopwatch
            calendar.show: show my calendar|open calendar|show me my calendar|what's on my calendar tomorrow|what is on my calendar|am I free on Friday|do I have any meetings tomorrow|what's my schedule
            calendar.add: add dentist to my calendar tomorrow at 3 pm|schedule lunch with Sam on Friday at noon|put gym in my calendar tomorrow at 6 pm|add a haircut to my calendar on Monday at 10 am
            calendar.delete: delete dentist from my calendar|cancel the dentist event
            notes.list: show my notes|open textpad|open my notes|show me my notes|open notepad
            notes.create: take a note call the plumber|make a note to buy milk|write down buy milk|I want to make a note that the car needs fuel|note down buy eggs
            notes.search: find my note about milk|search my notes for milk
            notes.delete: delete the note about milk
            phonebook.list: open phone book|show my contacts|show me my contacts|open contacts
            phonebook.find: what's Sam's number|what is Sam's phone number|find Sam's number|what’s Sam’s phone number
            phonebook.add: add Alex to my contacts with number 555 0199|add contact Alex 555 0199|save Alex's number as 555 0199
            phonebook.call: call Priya|can you call Priya|phone Mum please|I want to call Sam
            camera.photo: take a photo|take a picture for me
            music.play: play some jazz|play music
        """.trimIndent()
        val wrong = table.lines().flatMap { line ->
            val (id, asks) = line.split(": ", limit = 2)
            asks.split("|").map { it to router.match(it) }.filter { it.second?.capability?.id != "com.aurora.$id" }.map { "${it.first} -> ${it.second?.capability?.id} (wanted $id)" }
        }
        assertEquals(emptyList(), wrong)
        fun arg(s: String, k: String) = router.match(s)!!.args[k].toString().trim('"')
        assertEquals("the car needs fuel now", arg("note that the car needs fuel now", "text")) // slots keep the user's words
        assertEquals("beach", arg("show me the beach picture", "query")); assertEquals("bbc.com/news", arg("open website bbc.com/news", "address"))
        assertEquals("Alex", arg("add contact Alex 555 0199", "name"))
        // Every phrase an app ships must reach that app, not another one.
        val stolen = reg.all().filter { it.id.startsWith("com.aurora.") }.flatMap { c -> c.examples.filter { '{' !in it }.map { it to router.match(it)?.capability?.id }.filter { it.second != c.id }.map { "$it wanted ${c.id}" } }
        assertEquals(emptyList(), stolen)
    }

    @Test fun `without a model the reply says so and offers phrases that work`() {
        val t = phone().ask("I fancy flicking through some of those holiday photos")
        assertTrue("No AI model is installed" in t.reply && "battery" !in t.reply, t.reply)
        val tips = t.cards.filterIsInstance<Card.Action>()
        assertTrue(tips.any { it.source == "Photos" }, tips.toString())
        for (a in tips) assertTrue(phone().ask(a.utterance!!).calls.isNotEmpty() || a.source == "Aurora", a.label)
    }

    @Test fun `all apps are shown and each one opens`() {
        val sim = AuroraSim(emptyMap(), dir)
        for (q in listOf("show all apps", "show all the apps", "show me all my apps", "what apps do I have", "open apps", "go home")) assertEquals(listOf("aurora.system.apps"), sim.agent.handle(q).calls, q)
        val tiles = sim.agent.handle("show all apps").cards.filterIsInstance<Card.Action>()
        assertEquals(setOf("Drone", "Product lookup", "Chat", "GPS", "Clock", "Calendar", "Textpad", "Photos", "Phone book", "Video player", "Web browser", "Camera", "Messages", "Music"), tiles.map { it.label }.toSet())
        for (t in tiles) {
            val id = sim.registry.installedApps().entries.first { it.value == t.label }.key
            assertTrue(sim.agent.handle(t.utterance!!).calls.single().startsWith("$id."), "${t.label}: ${t.utterance}")
        }
    }

    @Test fun `a repeated identical action runs only once, and every app's commands can be reached`() {
        val call = """{"call":{"capability":"com.aurora.notes.create","args":{"text":"milk"}}}"""
        val e = ScriptedEngine(listOf(call, call, """{"reply":"Saved."}"""))
        val p = phone(e, modelFirst = true)
        assertEquals(listOf("com.aurora.notes.create"), p.ask("zzz").calls)
        assertTrue(e.prompts[0].first().content.contains("com.aurora.clock.alarm(time, label?)"))
        assertTrue(e.prompts[2].last().content.contains("already done"))
    }

    @Test fun `a claim without an action is challenged, and later requests show what was really done`() {
        val e = ScriptedEngine(listOf("""{"reply":"I've saved that for you."}""", """{"call":{"capability":"com.aurora.notes.create","args":{"text":"tulips"}}}""", """{"reply":"Saved."}""",
            """{"call":{"capability":"com.aurora.phonebook.list","args":{}}}""", """{"reply":"Mum, Priya and Sam."}"""))
        val p = phone(e, modelFirst = true)
        assertEquals(listOf("com.aurora.notes.create"), p.ask("take this down, tulips").calls)
        assertTrue(e.prompts[1].last().content.startsWith("CHECK:"))
        p.ask("who is in my contacts")
        assertTrue(e.prompts[3].any { it.role == "assistant" && "com.aurora.notes.create" in it.content }) // history keeps the action
        assertTrue("Priya" in e.prompts[4].last().content) // the names themselves reach the model
        assertEquals("Hello!", phone(ScriptedEngine(listOf("""{"reply":"Hello!"}""")), modelFirst = true).ask("hi there").reply)
    }

    @Test fun `the camera saves what it sees, records and refuses other files`() {
        val jpeg = byteArrayOf(-1, -40, -1, 0, 1, 2)
        val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone, eyes = { com.aurora.agent.sim.Sight(listOf("mug"), listOf("HELLO"), 1) })
        val agent = Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter())
        assertTrue(runCatching { apps.camera.see("<html>".toByteArray(), true) }.isFailure)
        apps.camera.see(jpeg, real = true)
        val name = agent.handle("take a photo").reply.substringAfter("saved as ").removeSuffix(".")
        assertTrue(name.endsWith(".jpg") && apps.photos.file(name)!!.readBytes().contentEquals(jpeg), name)
        assertEquals("In view: 1 person, mug. The text says: \"HELLO\".", agent.handle("what am I looking at").reply)
        agent.handle("record a 5 second video"); val r = apps.live().recording!!
        assertEquals(5, r.seconds); agent.handle("stop recording"); assertTrue(apps.live().recording!!.stop)
        assertTrue(runCatching { apps.camera.save(r.id + 1, "video/mp4", jpeg.inputStream()) }.isFailure)
        val clip = apps.camera.save(r.id, "video/mp4", jpeg.inputStream())
        assertNotNull(apps.videos.file(clip.name)); assertNull(apps.live().recording)
        assertTrue(agent.handle("play the newest video").reply.contains("My clip"))
        now = now.plusMinutes(5); assertTrue(agent.handle("record a video").reply.isNotEmpty()); assertNull(apps.live().recording) // an old picture is no picture
    }

    private fun place(name: String, lat: Double, type: String = "house") = """{"properties":{"name":"$name","city":"Testham","country":"Nowhere","type":"$type"},"geometry":{"coordinates":[0.0,$lat]}}"""
    private fun mapServer(asked: MutableList<String>) = com.aurora.agent.sim.MapFetcher { u -> asked += u; when {
        "osm_tag=" in u -> """{"features":[${place("Far Cafe", 51.01)},${place("Near Cafe", 51.002)}]}"""
        "/reverse" in u -> """{"features":[${place("High Street", 51.0)}]}"""
        "q=Lisbon" in u -> """{"features":[${place("Lisbon", 51.0, "city")}]}"""
        "/api?" in u -> if ("Near" in u) """{"features":[${place("Near Cafe", 51.002)}]}""" else """{"features":[]}"""
        else -> """{"routes":[{"distance":222.4,"geometry":{"coordinates":[[0.0,51.0],[0.0,51.001],[0.0,51.002]]},"legs":[{"steps":[
            {"distance":111.2,"name":"High Street","maneuver":{"type":"depart","bearing_after":0}},{"distance":111.2,"name":"Mill Road","maneuver":{"type":"turn","modifier":"slight left"}},{"distance":0,"name":"","maneuver":{"type":"arrive"}}]}]}]}"""
    }.toByteArray() }
    private fun gpsAgent(map: com.aurora.agent.sim.RealMap): Pair<SimApps, Agent> { val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone, map = map); return apps to Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter()) }

    @Test fun `real location plans a route, follows it and is forgotten when switched off`() {
        val asked = mutableListOf<String>(); val map = com.aurora.agent.sim.RealMap(mapServer(asked)); val (apps, agent) = gpsAgent(map); fun at(lat: Double) = map.move(com.aurora.agent.sim.RealMap.Spot(lat, 0.0))
        assertTrue("practice town" in agent.handle("where am I").reply); assertTrue(asked.isEmpty()) // nothing is sent until it is switched on
        at(51.0)
        assertEquals("You're near High Street, Testham, Nowhere.", agent.handle("where am I").reply)
        assertEquals("The nearest is Near Cafe, 222 metres away in a straight line.", agent.handle("find a cafe near me").reply); assertEquals(2, map.state(0).pins.size)
        assertEquals("Going to Near Cafe, 222 metres, about 3 minutes. Head north on High Street for 111 metres.", agent.handle("take me to Near Cafe").reply)
        val s = map.state(0); assertEquals(3, s.line!!.size); assertNull(map.state(s.route).line); assertTrue(s.real)
        at(51.0005); assertEquals("↖ in 56 m: Turn slightly left onto Mill Road", apps.live().nav)
        at(51.00199); assertEquals(listOf("You've arrived at Near Cafe."), apps.live().events)
        map.move(null); assertNull(map.state(0).me); assertTrue("practice town" in agent.handle("where am I").reply)
    }

    @Test fun `the street map works from a pretend place, without the real location`() {
        val asked = mutableListOf<String>(); val map = com.aurora.agent.sim.RealMap(mapServer(asked), streets = true, clock = { now.toInstant().toEpochMilli() }); val (apps, agent) = gpsAgent(map)
        val r = agent.handle("open gps"); assertTrue("real location" in r.reply, r.reply); assertTrue(r.cards.single() is com.aurora.agent.ui.Card.StreetMap); assertTrue(asked.isEmpty())
        assertEquals("Here's Lisbon, Testham, Nowhere.", agent.handle("show Lisbon on the map").reply); assertNull(map.state(0).me); assertEquals(12, map.state(0).chosen!!.zoom)
        assertTrue("need to know where you are" in agent.handle("take me to Near Cafe").reply)
        assertTrue(agent.handle("pretend I'm in Lisbon").reply.startsWith("Pretending you're in Lisbon")); assertTrue(!map.state(0).real)
        assertTrue(agent.handle("take me to Near Cafe").reply.startsWith("Going to Near Cafe")); val start = map.state(0).me!!
        now = now.plusSeconds(10); assertTrue(map.state(0).me!!.lat > start.lat); now = now.plusMinutes(2); assertEquals(1, apps.live().events.size)
        assertTrue(51.0019 < map.state(0).me!!.lat); assertTrue("no place called" in agent.handle("show Atlantis on the map").reply)
        assertTrue("2 places" in map.press("search", "cafe", com.aurora.agent.sim.RealMap.Spot(51.0, 0.0), null).summary)
    }

    @Test fun `a failure is not remembered, so asking again tries again`() {
        var up = false
        val web = WebFetcher { u -> if (up) WebPage(u, "text/html", "<title>Fine</title><p>Hello there.</p>") else throw java.io.IOException("down") }
        val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone, web); val memory = Memory()
        val agent = Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter(), memory = memory)
        agent.handle("open website example.com"); assertTrue(memory.recentTurns().isEmpty())
        up = true; assertEquals("Fine.", agent.handle("open website example.com").reply); assertEquals(1, memory.recentTurns().size)
    }

    @Test fun `messages are read, answered and sent only to the person named in the question`() {
        val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone); val agent = Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter())
        assertEquals("You have 3 conversations and 2 new messages.", agent.handle("open messages").reply); assertEquals(2, apps.live().unread)
        assertEquals("2 new messages. Mum says: Call me when you're free. Sam says: Running 10 minutes late.", agent.handle("read my messages").reply)
        assertEquals("You have no new messages.", agent.handle("any new messages").reply)
        // A reply without a name goes to whoever wrote last, and the question says who that is.
        assertEquals("Send “no problem” to Sam? Say yes or no.", agent.handle("reply no problem").reply)
        val before = apps.storedMessages(); assertEquals("Okay, I won't.", agent.handle("no").reply); assertEquals(before, apps.storedMessages())
        agent.handle("reply no problem"); val sent = agent.handle("yes"); assertEquals("Sent to Sam, for practice only.", sent.reply)
        assertTrue((sent.cards.single() as com.aurora.agent.ui.Card.Chat).lines.last().let { it.mine && it.text == "no problem" })
        // An unknown or unclear person is never asked about, let alone written to.
        assertTrue("isn't in your phone book" in agent.handle("text Zed hello").reply); assertEquals("You're welcome.", agent.handle("Thanks, that's great").reply); assertEquals("I'm listening.", agent.handle("").reply)
        agent.handle("add contact Sam Jones with number 555 0177"); agent.handle("add contact Lee Jones with number 555 0178")
        assertTrue("Which one" in agent.handle("reply to Jones saying hi").reply); assertEquals(before + 1, apps.storedMessages())
        assertTrue(apps.live().incoming.isEmpty()); now = now.plusSeconds(7); assertEquals("Sam", apps.live().incoming.single().name); assertEquals(1, apps.live().unread); assertTrue(apps.live().incoming.isEmpty())
        assertTrue(agent.handle("what did Sam say").reply.startsWith("Sam said: ")); assertEquals(0, apps.live().unread)
        assertTrue(agent.direct("com.aurora.messages.send", kotlinx.serialization.json.JsonObject(mapOf("to" to kotlinx.serialization.json.JsonPrimitive("Mum"), "text" to kotlinx.serialization.json.JsonPrimitive("typed")))).cards.single() is com.aurora.agent.ui.Card.Confirm)
        assertEquals("Delete all messages with Mum? Say yes or no.", agent.handle("delete my messages with Mum").reply); agent.handle("yes"); assertEquals("No messages with Mum yet.", agent.handle("open messages with Mum").reply)
    }
    private fun SimApps.storedMessages() = kotlinx.serialization.json.Json.parseToJsonElement(java.io.File(dir, "apps.json").readText()).let { it as kotlinx.serialization.json.JsonObject }.getValue("messages").let { it as kotlinx.serialization.json.JsonArray }.size

    @Test fun `calls ring, are answered, declined, muted, missed and remembered`() {
        val apps = SimApps({ now.toInstant().toEpochMilli() }, dir, zone); val agent = Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter())
        assertEquals("Nobody is calling.", agent.handle("answer the call").reply); assertEquals("There is no call.", agent.handle("hang up").reply)
        assertEquals("Call Priya? Say yes or no.", agent.handle("call priya").reply); assertNull(apps.live().call); agent.handle("yes"); assertEquals("dialing", apps.live().call!!.state)
        now = now.plusSeconds(15); apps.live().call!!.let { assertEquals("active", it.state); assertEquals(10, it.seconds) }
        assertEquals("There is already a call. Hang up first.", agent.handle("call Sam").reply)
        agent.handle("mute the call"); assertTrue(apps.live().call!!.muted); agent.handle("unmute"); assertTrue(!apps.live().call!!.muted); assertEquals("Call ended.", agent.handle("hang up").reply); assertNull(apps.live().call)
        apps.phone.practiceCall(); assertEquals("ringing", apps.live().call!!.state); assertTrue(agent.handle("decline the call").reply.startsWith("Declined"))
        apps.phone.practiceCall(); assertTrue(agent.handle("answer the call").reply.startsWith("You're talking to")); assertEquals("active", apps.live().call!!.state); agent.handle("hang up")
        apps.phone.practiceCall(); now = now.plusSeconds(26); assertTrue(apps.live().events.single().startsWith("Missed call from")); assertNull(apps.live().call)
        val l = (agent.handle("show my recent calls").cards.first() as com.aurora.agent.ui.Card.ListCard).items; assertEquals(4, l.size); assertTrue("Missed" in l[0] && "To Priya" in l[3] && "0:10" in l[3], l.toString())
        assertEquals(1, (agent.handle("did I miss any calls").cards.first() as com.aurora.agent.ui.Card.ListCard).items.size)
        agent.handle("call 911"); assertTrue("real phone" in agent.handle("yes").reply); assertNull(apps.live().call)
        assertEquals(com.aurora.agent.phone.phoneKey("07700 900123"), com.aurora.agent.phone.phoneKey("+44 7700 900123"))
    }
}
