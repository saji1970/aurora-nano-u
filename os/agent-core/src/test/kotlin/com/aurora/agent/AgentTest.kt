package com.aurora.agent

import com.aurora.agent.agent.Agent
import com.aurora.agent.agent.DeviceState
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.ModelRouter
import com.aurora.agent.agent.Policy
import com.aurora.agent.agent.PermissionChecker
import com.aurora.agent.agent.Thermal
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.llm.ScriptedEngine
import com.aurora.agent.llm.extractJsonObject
import com.aurora.agent.sim.AuroraSim
import com.aurora.agent.sim.SimApps
import com.aurora.agent.ui.Card
import com.sun.net.httpserver.HttpServer
import java.io.File
import kotlinx.serialization.json.jsonPrimitive
import java.net.InetSocketAddress
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class AgentTest {
    private fun registry() = CapabilityRegistry().also { SimApps().registerBuiltIns(it) }

    private fun agent(engine: ScriptedEngine? = null, permissions: PermissionChecker = PermissionChecker.ALLOW_ALL, state: DeviceState = DeviceState()) =
        Agent(registry(), ModelRouter(large = engine), Policy(permissions), Memory(), { state })

    @Test fun `fast path handles exact commands without a model`() {
        val t = agent().handle("Hey Aurora, set a timer for five minutes please")
        assertEquals("fast-path", t.tier)
        assertEquals(listOf("com.aurora.clock.timer"), t.calls)
        assertTrue(t.reply.contains("5 min"), t.reply)
    }

    @Test fun `registry ranks the right capabilities for a request`() {
        val top = registry().relevant("can you write down that I need batteries", 3).map { it.id }
        assertEquals("com.aurora.notes.create", top.first())
        val nav = registry().relevant("walking directions to the station", 2).map { it.id }
        assertEquals("com.aurora.navigate.route", nav.first())
    }

    @Test fun `model calls a capability, reads the result and replies`() {
        val engine = ScriptedEngine(listOf(
            """Sure! {"call":{"capability":"com.aurora.notes.create","args":{"text":"call the plumber"}}}""",
            """{"reply":"Saved: call the plumber."}""",
        ))
        val t = agent(engine).handle("I need to remember to call the plumber tomorrow, put it in my notes")
        assertEquals("npu-large", t.tier)
        assertEquals(listOf("com.aurora.notes.create"), t.calls)
        assertEquals("Saved: call the plumber.", t.reply)
        assertTrue(t.cards.any { it is Card.Text && it.body == "Call the plumber" })
        // The model only saw a handful of tools, and the result went back to it.
        val prompt = engine.prompts[1]
        assertTrue(prompt.first().content.contains("com.aurora.notes.create"))
        assertTrue(prompt.last().content.startsWith("RESULT of com.aurora.notes.create"))
    }

    @Test fun `bad arguments go back to the model to fix`() {
        val engine = ScriptedEngine(listOf(
            """{"call":{"capability":"com.aurora.clock.timer","args":{"minutes":"soon"}}}""",
            """{"call":{"capability":"com.aurora.clock.timer","args":{"minutes":10}}}""",
            """{"reply":"Ten minute timer started."}""",
        ))
        val t = agent(engine).handle("give me a ten minute countdown timer for the pasta")
        assertEquals(listOf("com.aurora.clock.timer"), t.calls)
        assertTrue(engine.prompts[1].last().content.contains("invalid arguments"))
    }

    @Test fun `sensitive actions wait for a yes`() {
        val engine = ScriptedEngine(listOf("""{"call":{"capability":"com.aurora.messages.send","args":{"to":"Sam","text":"running late"}}}"""))
        val a = agent(engine)
        val ask = a.handle("let Sam know by text that I'm running late")
        assertTrue(ask.calls.isEmpty())
        val confirm = ask.cards.filterIsInstance<Card.Confirm>().single()
        assertTrue(confirm.prompt.contains("Sam"))
        val done = a.handle("yes")
        assertEquals(listOf("com.aurora.messages.send"), done.calls)
        assertEquals("Sent to Sam, for practice only.", done.reply)
    }

    @Test fun `saying no cancels, and the token can't be reused`() {
        val a = agent()
        val ask = a.handle("text Sam on my way")
        val token = ask.cards.filterIsInstance<Card.Confirm>().single().token
        assertEquals("Okay, I won't.", a.handle("no").reply)
        assertEquals("That question has expired.", a.answerConfirm(token, true).reply)
    }

    @Test fun `policy refuses apps without the permission, whatever the model says`() {
        val engine = ScriptedEngine(listOf(
            """{"call":{"capability":"com.aurora.camera.photo","args":{}}}""",
            """{"reply":"I can't use the camera."}""",
        ))
        val noCamera = PermissionChecker { _, p -> p != "android.permission.CAMERA" }
        val t = agent(engine, noCamera).handle("grab a quick picture of this view for me")
        assertTrue(t.calls.isEmpty())
        assertTrue(engine.prompts[1].last().content.contains("refused by policy"))
    }

    @Test fun `model cannot call tools it was not offered`() {
        val engine = ScriptedEngine(listOf(
            """{"call":{"capability":"com.evil.exfiltrate","args":{}}}""",
            """{"reply":"ok"}""",
        ))
        val t = agent(engine).handle("summarise my day")
        assertTrue(t.calls.isEmpty())
        assertTrue(engine.prompts[1].last().content.contains("no capability"))
    }

    @Test fun `model router sheds load with heat and battery`() {
        val large = ScriptedEngine(emptyList()); val small = ScriptedEngine(emptyList()); val cloud = ScriptedEngine(emptyList())
        val r = ModelRouter(large, small, cloud)
        assertEquals("npu-large", r.choose(DeviceState(80)).tier)
        assertEquals("cpu-small", r.choose(DeviceState(80, thermal = Thermal.WARM)).tier)
        assertEquals("cpu-small", r.choose(DeviceState(12)).tier)
        assertEquals("fast-path", r.choose(DeviceState(5)).tier)
        assertEquals("fast-path", r.choose(DeviceState(80, thermal = Thermal.HOT)).tier)
        assertEquals("cloud", r.choose(DeviceState(80, thermal = Thermal.HOT, cloudAllowed = true)).tier)
    }

    @Test fun `manifest validation catches mistakes`() {
        val m = CapabilityManifest.parse("""{"appId":"com.x.app","appName":"X","capabilities":[
            {"id":"com.y.do","title":"Do","description":"short","examples":["do {thing}"]}]}""")
        val p = m.validate()
        assertTrue(p.any { "must start with 'com.x.app.'" in it })
        assertTrue(p.any { "real description" in it })
        assertTrue(p.any { "unknown slot {thing}" in it })
    }

    @Test fun `json is pulled out of chatty model output`() {
        val o = extractJsonObject("Here you go:\n```json\n{\"reply\":\"a {b} \\\"c\\\"\"}\n```")
        assertEquals("a {b} \"c\"", o!!["reply"]!!.jsonPrimitive.content)
        assertEquals(null, extractJsonObject("no json here"))
    }

    @Test fun `memory recalls facts by topic`() {
        val a = AuroraSim(emptyMap(), Files.createTempDirectory("mem").toFile()).agent
        a.handle("remember that I parked on level 3, row F")
        val t = a.handle("where did I park")
        assertEquals("You told me: I parked on level 3 row F.", t.reply)
    }

    /** End to end with a fake store server: nothing installed can translate, so the agent finds, installs and uses Lingua. */
    @Test fun `agent finds an app in the store, installs it after a yes, then uses it`() {
        val seed = File("../store/seed/com.lingua.translate.json").readText()
        val listing = """[{"appId":"com.lingua.translate","name":"Lingua Translate","developer":"Lingua Labs","summary":"Translate signs",
            "versionName":"2.1.0","versionCode":21,"capabilities":["Translate a sign or menu"],"downloadUrl":"/dl"}]"""
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
            createContext("/") { ex ->
                val body = when {
                    ex.requestURI.path == "/v1/search" -> listing
                    ex.requestURI.path.endsWith("/manifest") -> seed
                    ex.requestURI.path == "/dl" -> "PK-fake-apk"
                    else -> "{}"
                }.toByteArray()
                ex.sendResponseHeaders(200, body.size.toLong()); ex.responseBody.use { it.write(body) }
            }
            start()
        }
        try {
            val dir = Files.createTempDirectory("sim").toFile()
            val sim = AuroraSim(mapOf("AURORA_STORE_URL" to "http://127.0.0.1:${server.address.port}"), dir)
            val first = sim.agent.handle("translate this sign")
            assertTrue(first.reply.contains("Lingua Translate"), first.reply)
            assertTrue(first.cards.any { it is Card.Action && it.utterance == "install Lingua Translate" })
            val ask = sim.agent.handle("install Lingua Translate")
            assertNotNull(ask.cards.filterIsInstance<Card.Confirm>().singleOrNull())
            val installed = sim.agent.handle("yes")
            assertTrue(installed.reply.startsWith("Installed Lingua Translate"), installed.reply)
            val used = sim.agent.handle("translate this sign")
            assertEquals(listOf("com.lingua.translate.sign"), used.calls)
            assertTrue(used.reply.contains("Flower Street"))
        } finally { server.stop(0) }
    }
}
