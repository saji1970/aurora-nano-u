package com.aurora.agent.sim

import com.aurora.agent.agent.num
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.io.File
import java.io.InputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit

/** What a picture shows, as far as this computer can tell. */
@Serializable
data class Sight(val labels: List<String> = emptyList(), val text: List<String> = emptyList(), val people: Int = 0)
fun interface Eyes { fun look(jpeg: ByteArray): Sight? }

/**
 * Stands in for the on-device vision model with macOS's own Vision framework,
 * which works offline. The small Swift tool is compiled once, into [dir].
 * On other computers, or without Apple's command line tools, [look] gives null.
 */
class MacEyes(private val dir: File) : Eyes {
    private val json = Json { ignoreUnknownKeys = true }
    private val tool: File? by lazy { runCatching { build() }.getOrNull() }

    private fun build(): File? {
        if (!System.getProperty("os.name").startsWith("Mac") || !File("/usr/bin/swiftc").exists()) return null
        // Without the command line tools, running swiftc would open an install window.
        if (ProcessBuilder("/usr/bin/xcode-select", "-p").redirectErrorStream(true).start().waitFor() != 0) return null
        val source = javaClass.getResourceAsStream("/aurora/mac/look.swift")!!.readBytes()
        val out = File(dir, "look-" + java.security.MessageDigest.getInstance("SHA-256").digest(source).take(6).joinToString("") { "%02x".format(it) })
        if (out.canExecute()) return out
        dir.mkdirs()
        val src = File(dir, "look.swift").apply { writeBytes(source) }; val tmp = File(dir, "look.tmp")
        val p = ProcessBuilder("/usr/bin/swiftc", "-O", "-o", tmp.path, src.path).redirectErrorStream(true).redirectOutput(File(dir, "build.log")).start()
        if (!p.waitFor(120, TimeUnit.SECONDS)) { p.destroyForcibly(); return null }
        if (p.exitValue() != 0) return null
        Files.move(tmp.toPath(), out.toPath(), StandardCopyOption.REPLACE_EXISTING)
        return out
    }
    fun ready() = tool != null

    override fun look(jpeg: ByteArray): Sight? {
        val p = ProcessBuilder((tool ?: return null).path).redirectError(ProcessBuilder.Redirect.DISCARD).start()
        val killer = kotlin.concurrent.thread(isDaemon = true) { runCatching { if (!p.waitFor(15, TimeUnit.SECONDS)) p.destroyForcibly() } }
        runCatching { p.outputStream.use { it.write(jpeg) } }
        val out = p.inputStream.bufferedReader().readText(); killer.join()
        return if (p.exitValue() == 0) json.decodeFromString(Sight.serializer(), out) else null
    }
}

/**
 * The glasses' camera. The simulator page sends the picture that is in front of
 * the lens with each request: from the computer's camera when the user turned
 * that on, otherwise from the drawn practice street. The latest picture stays
 * in memory only, and is saved only by "take a photo".
 */
class CameraApp(private val photos: PhotosApp, private val videosDir: File, private val clock: () -> Long, private val eyes: Eyes) : CapabilityProvider {
    private class Frame(val jpeg: ByteArray, val real: Boolean, val at: Long)
    @Serializable data class Recording(val id: Int, val seconds: Int, val stop: Boolean = false)
    private var frame: Frame? = null
    private var recording: Recording? = null
    private var startedAt = 0L
    private var count = 0
    private val news = mutableListOf<String>()

    @Synchronized fun see(jpeg: ByteArray, real: Boolean) {
        require(jpeg.size > 3 && jpeg[0] == 0xFF.toByte() && jpeg[1] == 0xD8.toByte()) { "that isn't a camera picture" }
        frame = Frame(jpeg, real, clock())
    }
    /** An old picture is not what the wearer sees now. */
    @Synchronized private fun view() = frame?.takeIf { clock() - it.at < 60_000 }

    /** What is in front of the lens, for other apps on the glasses. */
    fun picture(): ByteArray? = view()?.jpeg

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "photo" -> { val f = photos.take(view()?.jpeg); ToolResult.ok("Photo taken and saved as ${f.name}.", cards = listOf(photos.card(f, "Saved ${f.name}"))) }
        "video" -> record((args.num("seconds") ?: 30.0).toInt().coerceIn(5, 180))
        "stop" -> stop()
        "describe" -> describe()
        else -> ToolResult.error("unknown camera command")
    }

    @Synchronized private fun record(s: Int): ToolResult {
        if (live() != null) return ToolResult.ok("Already recording. Say \"stop recording\" to finish.")
        if (view() == null) return ToolResult.error("the camera has no picture; recording needs the simulator page open")
        recording = Recording(++count, s); startedAt = clock()
        return ToolResult.ok("Recording a $s second video. The camera light is on.", cards = listOf(Card.Glance("● REC", "$s s clip"), Card.Action("Stop recording", utterance = "stop recording")))
    }
    @Synchronized private fun stop(): ToolResult {
        val r = live() ?: return ToolResult.ok("Nothing is being recorded.")
        recording = r.copy(stop = true)
        return ToolResult.ok("Recording stopped.")
    }

    /** The page records while this is set, then sends the clip to [save]. A page that was closed can't leave it stuck. */
    @Synchronized fun live(): Recording? {
        recording?.let { if (clock() - startedAt > it.seconds * 1000L + 15_000) { recording = null; news += "The recording was lost, because the simulator page stopped sending it." } }
        return recording
    }
    @Synchronized fun news(): List<String> = news.toList().also { news.clear() }

    fun save(id: Int, type: String, body: InputStream): File {
        synchronized(this) { check(recording?.id == id) { "no such recording" } }
        val ext = if (type.startsWith("video/mp4")) "mp4" else if (type.startsWith("video/webm")) "webm" else error("not a video")
        videosDir.mkdirs()
        val stamp = DateTimeFormatter.ofPattern("d MMM HH.mm.ss", java.util.Locale.ENGLISH).withZone(ZoneId.systemDefault()).format(Instant.ofEpochMilli(clock()))
        val tmp = File(videosDir, "recording.part")
        var total = 0L
        try {
            tmp.outputStream().use { o -> val buf = ByteArray(64 * 1024); while (true) { val n = body.read(buf); if (n < 0) break; total += n; check(total < 500_000_000) { "the clip is too big" }; o.write(buf, 0, n) } }
            check(total > 0) { "the clip is empty" }
            val f = File(videosDir, "My clip $stamp.$ext")
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING)
            synchronized(this) { recording = null; news += "Video saved. Say \"play the newest video\" to watch it." }
            return f
        } catch (e: Exception) { tmp.delete(); synchronized(this) { recording = null; news += "I couldn't save the video: ${e.message}." }; throw e }
    }

    private fun describe(): ToolResult {
        val f = view()
        val s = f?.let { runCatching { eyes.look(it.jpeg) }.getOrNull() }
        if (f == null || s == null) {
            if (f?.real == true) return ToolResult.error("the camera works, but this computer can't tell what is in a picture")
            return ToolResult.ok("You're looking at a street corner with a café on the left. The sign says \"Rua das Flores — Saída\".",
                cards = listOf(Card.Text("In view", "Street corner, café on the left. Sign: \"Rua das Flores — Saída\" (Portuguese).")))
        }
        val people = if (s.people == 0) null else if (s.people == 1) "1 person" else "${s.people} people"
        // Labels for a drawing would only be guesses about its style.
        val things = if (f.real) listOfNotNull(people) + s.labels else listOf("the practice street, which is a drawing")
        val text = s.text.joinToString(" / ").take(600)
        val seen = if (things.isEmpty()) "I can't tell what this is." else "In view: ${things.joinToString(", ")}."
        return ToolResult.ok("$seen ${if (text.isEmpty()) "There is no readable text." else "The text says: \"$text\"."}",
            cards = listOfNotNull(Card.Text("In view", things.joinToString(", ").ifEmpty { "Nothing I recognise" }), text.takeIf { it.isNotEmpty() }?.let { Card.Text("Text", it) }))
    }
}
