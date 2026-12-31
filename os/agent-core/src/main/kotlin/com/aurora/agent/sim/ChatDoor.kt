package com.aurora.agent.sim

import com.aurora.agent.chat.TeamChat
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.security.SecureRandom

/**
 * How a second person joins the chat: a web page behind a random code. It is a server of its own,
 * with nothing but the chat on it, so other devices never reach the camera, location or apps.
 * It listens on this computer only until the user lets the local network in.
 */
class ChatDoor(private val chat: TeamChat) {
    @Serializable data class Address(val url: String?, val network: Boolean)
    private val json = Json { encodeDefaults = true }
    private var server: HttpServer? = null
    private var code = ""; private var network = false; private var wrong = 0
    private val page = javaClass.getResourceAsStream("/aurora/simulator/chat.html")!!.readBytes()

    /** Opens the door, or reopens it with a new code when [network] changes. */
    @Synchronized fun open(network: Boolean): Address {
        if (server == null || network != this.network) {
            close(); this.network = network; wrong = 0
            code = (1..8).map { LETTERS[SecureRandom().nextInt(LETTERS.length)] }.joinToString("")
            server = HttpServer.create(InetSocketAddress(if (network) "0.0.0.0" else "127.0.0.1", 0), 0).apply {
                createContext("/") { ex -> try { answer(ex) } catch (_: Exception) { ex.close() } }
                executor = java.util.concurrent.Executors.newFixedThreadPool(8) { r -> Thread(r).apply { isDaemon = true } }; start()
            }
        }
        val host = if (network) lan() else "localhost"
        return Address(host?.let { "http://$it:${server!!.address.port}/$code" }, network)
    }
    @Synchronized fun close() { server?.stop(0); server = null }

    private fun answer(ex: HttpExchange) {
        val parts = ex.requestURI.path.trim('/').split('/')
        val ok = synchronized(this) { (parts[0] == code && wrong < 200).also { if (!it && parts[0] != "favicon.ico") wrong++ } } // guessing shuts the door
        if (!ok) return send(ex, 404, "text/plain", "Not found".toByteArray())
        when (parts.getOrNull(1)) {
            null -> send(ex, 200, "text/html; charset=utf-8", page)
            "news" -> { chat.partnerIsHere(); val after = ex.requestURI.query.orEmpty().removePrefix("after=").toIntOrNull() ?: 0
                send(ex, 200, "application/json", json.encodeToString(TeamChat.State.serializer(), chat.state(after, false)).toByteArray()) }
            "say" -> { require(ex.requestMethod == "POST"); val text = Json.parseToJsonElement(ex.requestBody.readNBytes(20_000).decodeToString()).jsonObject["text"]!!.jsonPrimitive.content
                chat.add(false, text); send(ex, 200, "application/json", "{}".toByteArray()) }
            "picture" -> chat.picture(parts.getOrNull(2)?.toIntOrNull() ?: 0)?.let { send(ex, 200, "image/jpeg", it) } ?: send(ex, 404, "text/plain", ByteArray(0))
            else -> send(ex, 404, "text/plain", ByteArray(0))
        }
    }
    private fun send(ex: HttpExchange, code: Int, type: String, b: ByteArray) {
        ex.responseHeaders.apply { add("Content-Type", type); add("Cache-Control", "no-store"); add("X-Content-Type-Options", "nosniff"); add("Referrer-Policy", "no-referrer") }
        ex.sendResponseHeaders(code, if (b.isEmpty()) -1 else b.size.toLong()); if (b.isNotEmpty()) ex.responseBody.use { it.write(b) } else ex.close()
    }
    /** This computer's address on the home or office network. */
    private fun lan(): String? = NetworkInterface.getNetworkInterfaces().asSequence().filter { it.isUp && !it.isLoopback && !it.isPointToPoint && !it.isVirtual }
        .sortedBy { it.index }.flatMap { it.inetAddresses.asSequence() }.filterIsInstance<Inet4Address>().firstOrNull { it.isSiteLocalAddress }?.hostAddress
    private companion object { const val LETTERS = "abcdefghjkmnpqrstuvwxyz23456789" }
}
