package com.aurora.os.shell

import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.IBinder
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.lifecycleScope
import com.aurora.agent.agent.AgentTurn
import com.aurora.agent.ui.Card
import com.aurora.sdk.IAgentListener
import com.aurora.sdk.IAuroraAgent
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import java.text.DateFormat
import java.util.Date
import java.util.Locale

private val Ink = Color(0xFFE8F4FF)
private val Accent = Color(0xFF5EE0FF)
private val Dim = Color(0xFF8AA0B4)

/**
 * The whole visible OS on the lenses. There is no app grid: there is the
 * assistant, and the cards it shows. Input is the temple touchpad and voice.
 * The touchpad driver reports a mouse by default (cursor, tap = click,
 * two-finger tap = back, two-finger slide = scroll, long press = assistant);
 * in its dpad mode it sends D-pad keys instead (swipe = left/right,
 * tap = center, two-finger tap = back, long press = assistant).
 */
class ShellActivity : ComponentActivity() {
    private val json = Json { ignoreUnknownKeys = true }
    private var agent: IAuroraAgent? = null
    private var turn by mutableStateOf(AgentTurn("Say “Hey Aurora”, or hold the touchpad."))
    private var heard by mutableStateOf("")
    private var listening by mutableStateOf(false)
    private var lastInput by mutableLongStateOf(System.currentTimeMillis())
    private lateinit var tts: TextToSpeech
    private var recognizer: SpeechRecognizer? = null

    private val listener = object : IAgentListener.Stub() {
        override fun onProactiveTurn(turnJson: String) { runOnUiThread { show(json.decodeFromString(AgentTurn.serializer(), turnJson), "") } }
    }

    private val conn = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            agent = IAuroraAgent.Stub.asInterface(binder).also { it.addListener(listener) }
        }
        override fun onServiceDisconnected(name: ComponentName) { agent = null }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        tts = TextToSpeech(this) { tts.language = Locale.getDefault() }
        bindService(Intent("com.aurora.intent.action.AGENT").setPackage("com.aurora.os.agent"), conn, BIND_AUTO_CREATE)
        setContent { Lens() }
        if (intent?.action == Intent.ACTION_ASSIST) listen()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == Intent.ACTION_ASSIST) listen()
    }

    override fun onDestroy() {
        agent?.removeListener(listener); unbindService(conn); tts.shutdown(); recognizer?.destroy()
        super.onDestroy()
    }

    // ---- input ------------------------------------------------------------------------------

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        lastInput = System.currentTimeMillis()
        if (event.action == KeyEvent.ACTION_DOWN && event.keyCode in setOf(KeyEvent.KEYCODE_ASSIST, KeyEvent.KEYCODE_VOICE_ASSIST)) { listen(); return true }
        if (event.keyCode == KeyEvent.KEYCODE_DPAD_CENTER && event.isLongPress) { listen(); return true }
        return super.dispatchKeyEvent(event)
    }

    /** On-device speech recognition (the BSP's offline recogniser, or whisper.cpp as a RecognitionService). */
    private fun listen() {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) { turn = AgentTurn("Speech recognition isn't available."); return }
        val r = recognizer ?: (if (SpeechRecognizer.isOnDeviceRecognitionAvailable(this)) SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            else SpeechRecognizer.createSpeechRecognizer(this)).also { recognizer = it }
        r.setRecognitionListener(object : RecognitionListener {
            override fun onResults(results: Bundle) {
                listening = false
                results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let(::send)
            }
            override fun onPartialResults(partial: Bundle) {
                partial.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let { heard = it }
            }
            override fun onError(error: Int) { listening = false }
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        listening = true; heard = ""
        r.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true))
    }

    private fun send(text: String) = call(text) { it.handle(text) }
    private fun confirm(token: String, yes: Boolean) = call(if (yes) "yes" else "no") { it.answerConfirm(token, yes) }

    private fun call(said: String, block: (IAuroraAgent) -> String) {
        val a = agent ?: run { turn = AgentTurn("Aurora is starting…"); return }
        heard = said
        lifecycleScope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { block(a) } }
            result.onSuccess { show(json.decodeFromString(AgentTurn.serializer(), it), said) }
                .onFailure { turn = AgentTurn("Something went wrong: ${it.message}") }
        }
    }

    private fun show(t: AgentTurn, said: String) {
        turn = t; heard = said; lastInput = System.currentTimeMillis()
        tts.speak(t.reply, TextToSpeech.QUEUE_FLUSH, null, "reply")
    }

    // ---- UI ---------------------------------------------------------------------------------

    @Composable
    private fun Lens() {
        var now by remember { mutableStateOf(Date()) }
        var awake by remember { mutableStateOf(true) }
        LaunchedEffect(Unit) {
            while (true) {
                now = Date()
                // Fade after 8 s without input: an idle display costs battery and blocks the view. A ringing call stays.
                awake = System.currentTimeMillis() - lastInput < 8_000 || listening || turn?.cards.orEmpty().any { it is Card.Call && it.state == "ringing" }
                delay(500)
            }
        }
        Column(Modifier.fillMaxSize().background(Color.Black).padding(20.dp).alpha(if (awake) 1f else 0.15f),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(DateFormat.getTimeInstance(DateFormat.SHORT).format(now), color = Dim, fontSize = 15.sp)
                Text(if (listening) "● listening" else turn.tier, color = if (listening) Accent else Dim, fontSize = 15.sp)
            }
            if (heard.isNotEmpty()) Text("“$heard”", color = Accent, fontSize = 16.sp)
            Text(turn.reply, color = Color.White, fontSize = 24.sp, lineHeight = 30.sp)
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(turn.cards) { CardView(it) }
            }
        }
    }

    @Composable
    private fun CardView(c: Card) {
        var focused by remember { mutableStateOf(false) }
        val select: (() -> Unit)? = when (c) {
            is Card.Action -> { { c.utterance?.let(::send) ?: c.opens?.let { startActivity(Intent().setComponent(ComponentName.unflattenFromString(it))) } } }
            else -> null
        }
        Column(Modifier.fillMaxWidth()
            .border(if (focused) 2.dp else 1.5.dp, if (focused) Accent else Color(0x559FD8FF), RoundedCornerShape(12.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp)
            .onFocusChanged { focused = it.isFocused }
            .onKeyEvent { e -> if (e.type == KeyEventType.KeyUp && e.key == Key.DirectionCenter && select != null) { select(); true } else false }
            .focusable()) {
            when (c) {
                is Card.Text -> { c.title?.let { Title(it) }; Text(c.body, color = Ink, fontSize = 17.sp) }
                is Card.ListCard -> { Title(c.title); c.items.forEach { Text("• $it", color = Ink, fontSize = 17.sp) } }
                is Card.Glance -> Row(verticalAlignment = Alignment.Bottom) {
                    Text(c.value, color = Color.White, fontSize = 40.sp, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.width(12.dp)); Text(c.label, color = Ink, fontSize = 17.sp)
                }
                is Card.Image -> Text("📷 ${c.caption ?: ""}", color = Ink, fontSize = 17.sp)
                is Card.StreetMap -> Text("🗺 ${c.caption}", color = Ink, fontSize = 17.sp)
                is Card.Chat -> { Title(c.name); c.lines.takeLast(8).forEach { Text((if (it.mine) "You: " else "") + it.text, color = if (it.mine) Dim else Ink, fontSize = 17.sp) }; c.note?.let { Text(it, color = Dim, fontSize = 13.sp) } }
                is Card.Product -> { Title(c.name); if (c.brand.isNotEmpty()) Text(c.brand, color = Ink, fontSize = 15.sp); c.note?.let { Text(it, color = Dim, fontSize = 14.sp) }; c.facts.take(6).forEach { Text("${it.label}: ${it.value}", color = Ink, fontSize = 17.sp) }; Text("From ${c.from}", color = Dim, fontSize = 13.sp) }
                is Card.Scan -> Text(c.caption, color = Ink, fontSize = 17.sp)
                is Card.Drone -> { if (c.simulated) Text("SIMULATED DRONE", color = Accent, fontSize = 13.sp); Text(c.caption, color = Ink, fontSize = 17.sp) }
                is Card.TeamChat -> { Title("Chat"); c.lines.forEach { Text(it, color = Ink, fontSize = 17.sp) } }
                is Card.Call -> {
                    Text(c.name, color = Color.White, fontSize = 28.sp, fontWeight = FontWeight.Bold)
                    Text(if (c.state == "ringing") "is calling" else if (c.state == "dialing") "Calling…" else if (c.muted) "On a call · muted" else "On a call", color = Dim, fontSize = 16.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 8.dp)) {
                        if (c.state == "ringing") ConfirmButton("Answer", first = true) { send("answer the call") }
                        if (c.state == "active") ConfirmButton(if (c.muted) "Unmute" else "Mute") { send(if (c.muted) "unmute the call" else "mute the call") }
                        ConfirmButton(if (c.state == "ringing") "Decline" else "Hang up") { send("hang up") }
                    }
                }
                is Card.Inbox -> { Title("Messages"); c.rows.forEach { Text("${if (it.unread > 0) "● " else ""}${it.name}: ${it.text}", color = Ink, fontSize = 17.sp) }; c.note?.let { Text(it, color = Dim, fontSize = 13.sp) } }
                is Card.Web -> { Text(c.site, color = Dim, fontSize = 13.sp); Title(c.title) } // the page itself opens in the glasses' own browser view
                is Card.Page -> {
                    Text(if (c.parts > 1) "${c.site} · ${c.part} of ${c.parts}" else c.site, color = Dim, fontSize = 13.sp); Title(c.title)
                    c.blocks.forEach { b ->
                        when (b.kind) {
                            "h" -> Text(b.text, color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
                            "li" -> Text("• ${b.text}", color = Ink, fontSize = 17.sp)
                            "link" -> Text("${b.link}. ${b.text}", color = Accent, fontSize = 17.sp)
                            else -> Text(b.text, color = Ink, fontSize = 17.sp, modifier = Modifier.padding(top = 4.dp))
                        }
                    }
                }
                is Card.Action -> Title("→ ${c.label}")
                is Card.Confirm -> {
                    Title(c.prompt); Text(c.detail, color = Dim, fontSize = 15.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 8.dp)) {
                        ConfirmButton("Yes") { confirm(c.token, true) }
                        ConfirmButton("No") { confirm(c.token, false) }
                    }
                }
            }
            c.source?.let { Text(it.uppercase(), color = Dim, fontSize = 11.sp, modifier = Modifier.padding(top = 6.dp)) }
        }
    }

    @Composable private fun Title(t: String) = Text(t, color = Accent, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)

    @Composable
    private fun ConfirmButton(label: String, first: Boolean = false, onSelect: () -> Unit) {
        var focused by remember { mutableStateOf(false) }
        val focus = remember { FocusRequester() }
        if (first) LaunchedEffect(label) { runCatching { focus.requestFocus() } } // one press is enough
        Text(label, color = if (focused) Color.Black else Ink, fontSize = 17.sp,
            modifier = Modifier.background(if (focused) Accent else Color(0xFF1B2633), RoundedCornerShape(9.dp))
                .padding(horizontal = 16.dp, vertical = 6.dp)
                .focusRequester(focus)
                .onFocusChanged { focused = it.isFocused }
                .onKeyEvent { e -> if (e.type == KeyEventType.KeyUp && e.key == Key.DirectionCenter) { onSelect(); true } else false }
                .focusable())
    }
}
