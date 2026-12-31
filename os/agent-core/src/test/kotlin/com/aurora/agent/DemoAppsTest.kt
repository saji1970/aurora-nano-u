package com.aurora.agent

import com.aurora.agent.agent.Agent
import com.aurora.agent.agent.Memory
import com.aurora.agent.agent.ModelRouter
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.drone.SimDrone
import com.aurora.agent.product.ProductApp
import com.aurora.agent.product.ProductFetcher
import com.aurora.agent.sim.Barcodes
import com.aurora.agent.sim.ChatDoor
import com.aurora.agent.sim.Eyes
import com.aurora.agent.sim.Sight
import com.aurora.agent.sim.SimApps
import com.aurora.agent.ui.Card
import com.google.zxing.BarcodeFormat
import com.google.zxing.oned.EAN13Writer
import java.awt.image.BufferedImage
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URI
import java.nio.file.Files
import javax.imageio.ImageIO
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class DemoAppsTest {
    private var now = 1_800_000_000_000L
    private val dir: File = Files.createTempDirectory("demo").toFile()
    private val asked = mutableListOf<String>()
    private val food = """{"status":"success","product":{"product_name":"Hazelnut spread","brands":"Acme, Other","quantity":"400 g","nutriscore_grade":"e","nova_group":4,"nutriments":{"energy-kcal_100g":539,"sugars_100g":56.3},"allergens_tags":["en:milk","en:nuts"],"ingredients_text":"Sugar, _hazelnuts_","product_type":"food","image_front_small_url":"https://images.openfoodfacts.org/x.jpg"}}"""
    private val drill = """{"code":"OK","items":[{"ean":"0885911475129","title":"Cordless drill","brand":"Acme","category":"Hardware > Tools > Drills","lowest_recorded_price":79.5,"highest_recorded_price":199,"images":["http://10.0.0.1/a.jpg"]}]}"""
    private var web = ProductFetcher { u -> asked += u; when { "/product/3017620422003?" in u -> food.toByteArray(); "images." in u -> jpeg("3017620422003"); "lookup?upc=0885911475129" in u -> drill.toByteArray()
        "search.pl" in u -> food.replace("\"status\":\"success\",\"product\":{", "\"products\":[{\"code\":\"3017620422003\",").dropLast(2).plus("}]}").toByteArray(); else -> null } }

    private class Phone(val apps: SimApps, val agent: Agent) { fun ask(s: String) = agent.handle(s) }
    private fun phone(): Phone {
        val apps = SimApps({ now }, dir, eyes = Eyes { Sight(text = listOf("Hazelnut", "Spread!")) }, products = { web.get(it) })
        return Phone(apps, Agent(CapabilityRegistry().also { apps.registerBuiltIns(it) }, ModelRouter(large = null), memory = Memory()))
    }
    /** A pack as a camera would see it: the code small, off centre and on a grey background. */
    private fun jpeg(code: String): ByteArray {
        val m = EAN13Writer().encode(code, BarcodeFormat.EAN_13, 330, 160); val i = BufferedImage(1280, 960, BufferedImage.TYPE_INT_RGB)
        i.createGraphics().apply { color = java.awt.Color(150, 140, 120); fillRect(0, 0, 1280, 960); color = java.awt.Color.WHITE; fillRect(480, 380, 370, 200); dispose() }
        for (x in 0 until m.width) for (y in 0 until m.height) if (m[x, y]) i.setRGB(500 + x, 400 + y, 0x101010)
        return ByteArrayOutputStream().also { ImageIO.write(i, "jpg", it) }.toByteArray()
    }

    @Test fun `looking at a product reads its barcode, shows the details and keeps them for later`() {
        val p = phone(); p.apps.camera.see(jpeg("3017620422003"), real = true)
        val c = p.ask("what product is this").cards.filterIsInstance<Card.Product>().single()
        assertEquals("Hazelnut spread" to "Acme", c.name to c.brand); assertNull(c.note); assertEquals("Open Food Facts", c.from)
        val facts = c.facts.associate { it.label to it.value }
        assertEquals("E of A to E", facts["Nutri-Score"]); assertEquals("milk, nuts", facts["Allergens"]); assertEquals("56.3 g", facts["Sugar per 100 g"]); assertEquals("Ingredients: Sugar, hazelnuts", c.about)
        assertEquals("image/jpeg", p.apps.product.picture(c.picture!!.removePrefix("/product/"))!!.first); assertNull(p.apps.product.picture("../apps.json"))
        web = ProductFetcher { throw java.io.IOException("there is no internet connection") }
        val again = phone(); assertEquals("Hazelnut spread", again.ask("look up barcode 3017620422003").cards.filterIsInstance<Card.Product>().single().name) // works without a connection
        assertTrue("no internet" in again.ask("look up barcode 885911475129").reply)
    }

    @Test fun `other goods, unknown codes, blurred pictures and words on a pack`() {
        val p = phone()
        val c = p.ask("look up barcode 885911475129").cards.filterIsInstance<Card.Product>().single()
        assertEquals("Prices seen in the past" to "79.5 to 199 USD", c.facts[0].label to c.facts[0].value); assertNull(c.picture)
        val usual = web; web = ProductFetcher { u -> if ("lookup?upc=" in u) drill.replace("79.5", "1").replace("199", "22999").toByteArray() else null }
        assertTrue(p.ask("look up barcode 4006381333931").cards.filterIsInstance<Card.Product>().single().facts.none { "Prices" in it.label }); web = usual
        assertTrue(asked.none { "10.0.0.1" in it }) // pictures from other sites are never fetched
        assertTrue("don't have it" in p.ask("look up barcode 3600523417889").reply)
        assertTrue("isn't a product barcode" in p.ask("look up barcode 4006381333932").reply)
        p.apps.camera.see(byteArrayOf(-1, -40, 0, 0), real = true)
        assertEquals(1, p.ask("scan the barcode").cards.filterIsInstance<Card.Scan>().size)
        val guess = p.ask("read the pack").cards.filterIsInstance<Card.Product>().single()
        assertTrue("Best match" in guess.note!!); assertTrue(asked.any { "search_terms=Hazelnut+Spread&" in it })
    }

    private fun fly(p: Phone, seconds: Int): List<String> { val said = mutableListOf<String>(); repeat(seconds) { now += 1000; said += p.apps.live().events }; return said }

    @Test fun `the drone asks before take-off, obeys, stops and comes home`() {
        val p = phone(); fun s() = p.apps.drone.state()
        assertTrue("on the ground" in p.ask("fly forward").reply)
        assertEquals(1, p.ask("launch the drone").cards.filterIsInstance<Card.Confirm>().size); fly(p, 3); assertEquals("ground", s().mode)
        val t = p.ask("yes"); assertTrue(t.cards.filterIsInstance<Card.Drone>().single().simulated)
        fly(p, 12); assertEquals("holding", s().mode); assertEquals(20.0, s().z, 0.2)
        p.ask("turn the drone right 90 degrees"); fly(p, 4); assertEquals(90.0, s().heading, 1.0)
        p.ask("fly forward 30 metres"); fly(p, 12); assertEquals(30.0, s().x, 1.0); assertEquals(0.0, s().y, 1.0)
        p.ask("fly left 50 metres"); fly(p, 2); p.ask("stop the drone"); val at = s(); fly(p, 5); assertEquals(at.y, s().y, 0.01)
        assertTrue("edge" in p.ask("fly forward 100 metres").reply); fly(p, 30); assertTrue(s().x <= SimDrone.FENCE)
        assertTrue("lowest" in p.ask("fly down 50 metres").reply); fly(p, 10); assertTrue(s().z >= SimDrone.LOW - 0.01)
        p.ask("bring the drone home"); val said = fly(p, 60); assertTrue("The drone has landed." in said, "$said"); assertTrue(s().home < 1.0)
    }

    @Test fun `a perimeter scan goes all the way round and reports what it found`() {
        val p = phone(); p.ask("launch the drone"); p.ask("yes"); fly(p, 10); p.ask("scan the perimeter")
        val said = fly(p, 110); assertTrue(said.any { it.startsWith("Perimeter scan finished.") && "people" in it && "vehicle" in it }, "$said")
        assertEquals("holding", p.apps.drone.state().mode)
    }

    @Test fun `a low battery brings the drone home, and it follows the head only when asked`() {
        val p = phone(); p.ask("launch the drone"); p.ask("yes"); fly(p, 10)
        p.apps.gps.heading = 200; fly(p, 5); assertEquals(0.0, p.apps.drone.state().heading, 1.0)
        p.ask("look with my head"); fly(p, 5); assertEquals(200.0, p.apps.drone.state().heading, 1.0)
        val said = fly(p, 800); assertTrue(said.any { "battery is low" in it }); assertEquals("ground", p.apps.drone.state().mode)
    }

    @Test fun `two people chat, and only with the code`() {
        val p = phone(); val door = ChatDoor(p.apps.team)
        try {
            val url = door.open(false).url!!
            fun http(u: String, body: String? = null): Pair<Int, String> { val c = URI(u).toURL().openConnection() as HttpURLConnection
                if (body != null) { c.doOutput = true; c.outputStream.use { it.write(body.toByteArray()) } }; return c.responseCode to (if (c.responseCode == 200) c.inputStream.readBytes().decodeToString() else "") }
            assertEquals(404, http(url.dropLast(8) + "wrongone").first); assertEquals(404, http(url.dropLast(8) + "wrongone/news").first)
            assertTrue("Nobody has joined" in p.ask("open the chat").reply)
            assertEquals(200, http("$url/say", """{"text":"Hello <b>"}""").first); http("$url/news?after=0")
            assertEquals(listOf("Hello <b>"), p.apps.live().team); assertTrue(p.apps.live().team.isEmpty())
            assertEquals("They say: Hello <b>", p.ask("read the chat").reply)
            assertNotNull(p.ask("say in the chat On my way").cards.filterIsInstance<Card.Confirm>().singleOrNull()); assertEquals("Sent.", p.ask("yes").reply)
            assertTrue("On my way" in http("$url/news?after=1").second)
            assertTrue("no picture" in p.ask("send what I see").reply)
            p.apps.camera.see(jpeg("3017620422003"), real = true); p.ask("send what I see"); assertEquals(404, http("$url/picture/3").first); p.ask("yes"); assertEquals(200, http("$url/picture/3").first)
        } finally { door.close() }
    }
}
