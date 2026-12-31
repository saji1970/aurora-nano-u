package com.aurora.agent.ui

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * The agent's UI vocabulary. Instead of each app drawing its own screens, the
 * agent answers with a short stack of cards and the shell renders them in the
 * glasses style (bright on black, because black is see-through, large type,
 * touchpad-focusable). Apps can still open a full Activity when they truly need
 * one (camera viewfinder, navigation), via [Card.Action] with `opens`.
 *
 * The same JSON is rendered by the Android shell (Compose) and the web simulator.
 */
@Serializable
sealed class Card {
    /** App that produced it, for the small attribution line on the card. */
    abstract val source: String?

    @Serializable @SerialName("text")
    data class Text(val title: String? = null, val body: String, override val source: String? = null) : Card()

    @Serializable @SerialName("list")
    data class ListCard(val title: String, val items: List<String>, override val source: String? = null) : Card()

    /** A big glanceable number or word: time left on a timer, next turn, temperature. */
    @Serializable @SerialName("glance")
    data class Glance(val value: String, val label: String, override val source: String? = null) : Card()

    @Serializable @SerialName("image")
    data class Image(val uri: String, val caption: String? = null, override val source: String? = null) : Card()

    /** One screen of a web page. Blocks are headings (h), paragraphs (p), list items (li) and numbered links (link). */
    @Serializable @SerialName("page")
    data class Page(val title: String, val site: String, val blocks: List<Block>, val part: Int = 1, val parts: Int = 1, override val source: String? = null) : Card() {
        @Serializable data class Block(val kind: String, val text: String, val link: Int? = null)
    }

    /** A real web page: the shell shows the browser's live picture, with this line above it. */
    @Serializable @SerialName("web")
    data class Web(val title: String, val site: String, override val source: String? = null) : Card()

    /** The live street map: the shell draws it, with the wearer, the places found and the route. */
    @Serializable @SerialName("map")
    data class StreetMap(val caption: String, override val source: String? = null) : Card()

    /** One conversation, oldest message first. [note] says what the user should know about this line, such as that it is practice. */
    @Serializable @SerialName("chat")
    data class Chat(val name: String, val number: String, val lines: List<Line>, val note: String? = null, override val source: String? = null) : Card() {
        @Serializable data class Line(val mine: Boolean, val text: String, val time: String)
    }

    /** The phone call going on now. [state] is dialing, ringing or active. */
    @Serializable @SerialName("call")
    data class Call(val name: String, val number: String, val state: String, val incoming: Boolean, val muted: Boolean, val note: String? = null, override val source: String? = null) : Card()

    /** All conversations, newest first. */
    @Serializable @SerialName("inbox")
    data class Inbox(val rows: List<Row>, val note: String? = null, override val source: String? = null) : Card() {
        @Serializable data class Row(val name: String, val text: String, val time: String, val unread: Int)
    }

    /** One product: facts are short label and value pairs, most useful first. [note] warns when it is only a guess. */
    @Serializable @SerialName("product")
    data class Product(
        val name: String, val brand: String, val picture: String?, val facts: List<Fact>, val about: String, val code: String, val from: String, val note: String? = null, override val source: String? = null,
    ) : Card() { @Serializable data class Fact(val label: String, val value: String) }

    /** The camera is looking for a barcode; the shell keeps sending pictures until one is found. */
    @Serializable @SerialName("scan")
    data class Scan(val caption: String, override val source: String? = null) : Card()

    /** The drone's live picture and controls. [simulated] must always be shown. */
    @Serializable @SerialName("drone")
    data class Drone(val caption: String, val simulated: Boolean, override val source: String? = null) : Card()

    /** The live chat, drawn by the shell; [lines] are the latest messages in words. */
    @Serializable @SerialName("team")
    data class TeamChat(val lines: List<String>, override val source: String? = null) : Card()

    /**
     * The agent needs a yes/no before a sensitive action. The shell shows it with
     * the two choices focusable; voice "yes"/"no" also answers it.
     */
    @Serializable @SerialName("confirm")
    data class Confirm(val prompt: String, val detail: String, val token: String, override val source: String? = null) : Card()

    /** A suggestion the user can select: install an app, open an app's own screen, retry. */
    @Serializable @SerialName("action")
    data class Action(
        val label: String,
        /** What the agent does when selected, as an utterance fed back in (e.g. "install com.x.translate"). */
        val utterance: String? = null,
        /** Or an Android component to open, e.g. "com.aurora.camera/.ViewfinderActivity". */
        val opens: String? = null,
        override val source: String? = null,
    ) : Card()
}
