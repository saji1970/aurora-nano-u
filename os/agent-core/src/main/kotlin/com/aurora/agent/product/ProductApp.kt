package com.aurora.agent.product

import com.aurora.agent.agent.str
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.ToolResult
import com.aurora.agent.ui.Card
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URLEncoder
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.Locale

/** Reads the barcode number in a camera picture, or null. Runs on the glasses. */
fun interface CodeReader { fun read(jpeg: ByteArray): String? }
/** The words on the front of a pack, biggest first, or null when this device can't read text. */
fun interface PackReader { fun words(jpeg: ByteArray): List<String>? }
/** Gets bytes from a product service, or null when it doesn't have what was asked for. */
fun interface ProductFetcher { fun get(url: String): ByteArray? }

@Serializable data class Product(
    val code: String, val name: String, val brand: String = "", val picture: String? = null,
    /** Short facts, most useful first. */
    val facts: List<Fact> = emptyList(), val about: String = "", val from: String,
) { @Serializable data class Fact(val label: String, val value: String) }

/**
 * Look at a product, see what it is. The picture stays on the glasses; only the barcode number (or,
 * without one, the words on the pack) goes to the free product lists Open Food Facts and, for things
 * they don't have, UPCitemdb. Products looked up before are kept in [dir] and shown without a connection.
 */
class ProductApp(private val dir: File, private val codes: CodeReader, private val pack: PackReader, private val fetch: ProductFetcher = ProductFetcher(::download), private val view: () -> ByteArray?) : CapabilityProvider {
    private val json = Json { ignoreUnknownKeys = true; prettyPrint = true }
    private val file = File(dir, "products.json")
    /** Newest first. */
    @Volatile private var known: List<Product> = runCatching { json.decodeFromString(ListSerializer(Product.serializer()), file.readText()) }.getOrDefault(emptyList())

    override fun invoke(capabilityId: String, args: JsonObject): ToolResult = when (capabilityId.substringAfterLast('.')) {
        "look" -> view()?.let(::scan)?.let(::lookUp) ?: ToolResult.ok("Hold the barcode in front of you.", cards = listOf(Card.Scan("Looking for a barcode")))
        "lookup" -> args.str("code").orEmpty().filter(Char::isDigit).let { if (valid(it)) lookUp(it) else ToolResult.error("that isn't a product barcode number") }
        "read_pack" -> readPack()
        "recent" -> if (known.isEmpty()) ToolResult.ok("You haven't looked at any products yet.", cards = listOf(LOOK)) else
            ToolResult.ok("You last looked at ${known[0].name}.", cards = known.take(6).map { Card.Action(listOf(it.name, it.brand).filter(String::isNotEmpty).joinToString(" · "), utterance = "look up barcode ${it.code}") })
        else -> ToolResult.error("unknown product command")
    }

    /** The barcode in one camera picture. The page sends several until one is sharp enough. */
    fun scan(jpeg: ByteArray): String? = runCatching { codes.read(jpeg) }.getOrNull()?.takeIf(::valid)

    fun lookUp(code: String): ToolResult {
        val c = canonical(code); val old = known.firstOrNull { it.code == c }
        if (old != null) return show(old)
        val p = try { food(c) ?: goods(c) } catch (e: IOException) { return failed(e) }
            ?: return ToolResult.ok("I read barcode $code, but the free product lists don't have it.", cards = listOf(Card.Text("Not in the lists", "Barcode $code"), LOOK, READ))
        return show(keep(p))
    }

    private fun readPack(): ToolResult {
        val jpeg = view() ?: return ToolResult.error("the camera has no picture")
        val words = pack.words(jpeg) ?: return ToolResult.error("this computer can't read the words on a pack; show the barcode instead")
        val q = words.map { w -> w.filter { it.isLetterOrDigit() || it in " '-&" }.trim() }.filter { it.count(Char::isLetter) > 2 }.take(3).joinToString(" ").take(80)
        if (q.isEmpty()) return ToolResult.ok("I can't read any words on it. Try the barcode.", cards = listOf(LOOK))
        val hit = try { search(q) } catch (e: IOException) { return failed(e) }
            ?: return ToolResult.ok("The pack says \"$q\", but I found no product for it. Try the barcode.", cards = listOf(Card.Text("On the pack", q), LOOK))
        // A guess is not kept, so it can't later look like a sure answer.
        return show(hit, "This looks like", "Best match for the words \"$q\". Scan the barcode to be sure.")
    }

    private fun show(p: Product, lead: String = "This is", note: String? = null): ToolResult {
        val facts = p.facts.take(3).joinToString(". ") { "${it.label}: ${it.value}" }
        return ToolResult.ok("$lead ${p.name}${if (p.brand.isEmpty() || p.name.contains(p.brand, true)) "" else " by ${p.brand}"}. ${if (facts.isEmpty()) "" else "$facts."}".trim(),
            JsonPrimitive("Product: ${p.name}; ${p.brand}; " + p.facts.joinToString("; ") { "${it.label}: ${it.value}" } + "; " + p.about.take(500)),
            listOf(Card.Product(p.name, p.brand, p.picture?.let { "/product/$it" }, p.facts.map { Card.Product.Fact(it.label, it.value) }, p.about, p.code, p.from, note), LOOK))
    }
    private fun failed(e: IOException) = ToolResult.error(if (e.message == LIMIT) "the free product list allows only a few searches a minute. Try again shortly" else if (e is java.net.UnknownHostException || e.message.orEmpty().contains("no internet")) "there is no internet connection, and I haven't seen this product before" else "the product list can't be reached right now")

    @Synchronized private fun keep(p: Product): Product {
        val name = "${p.code}.img"; dir.mkdirs()
        // Only pictures from the Open Food Facts family are fetched: other lists link to any shop's website.
        val pic = p.picture?.takeIf { IMAGE_HOST.matches(runCatching { URI(it).host }.getOrNull().orEmpty()) && it.startsWith("https://") }?.let { runCatching { fetch.get(it) }.getOrNull() }?.takeIf { type(it) != null }
        if (pic != null) File(dir, name).writeBytes(pic)
        val q = p.copy(picture = if (pic != null) name else null)
        known = (listOf(q) + known.filter { it.code != q.code }).take(100)
        val tmp = File(dir, "products.tmp"); tmp.writeText(json.encodeToString(ListSerializer(Product.serializer()), known)); Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
        return q
    }

    /** A kept picture and its type, for the page. */
    fun picture(name: String): Pair<String, ByteArray>? = if (!Regex("\\d{8,14}\\.img").matches(name)) null else File(dir, name).takeIf { it.isFile }?.readBytes()?.let { b -> type(b)?.let { it to b } }

    // ---- the lists ------------------------------------------------------------------------------

    /** Food, cosmetics, pet food and many other things: one address covers all four of the open lists. */
    private fun food(code: String): Product? = fetch.get("https://world.openfoodfacts.org/api/v3/product/$code?product_type=all&fields=$FIELDS")
        ?.let { (parse(it) as? JsonObject)?.get("product") as? JsonObject }?.let { open(it, code) }

    private fun search(words: String): Product? = fetch.get("https://world.openfoodfacts.org/cgi/search.pl?search_terms=${URLEncoder.encode(words, "UTF-8")}&search_simple=1&action=process&json=1&page_size=1&fields=code,$FIELDS")
        ?.let { ((parse(it) as? JsonObject)?.get("products") as? JsonArray)?.firstOrNull() as? JsonObject }
        // Nothing here comes from a barcode, so no picture is kept for it.
        ?.let { open(it, it.text("code"))?.copy(picture = null) }

    private fun open(p: JsonObject, code: String): Product? {
        val name = p.text("product_name_en").ifEmpty { p.text("product_name") }.ifEmpty { p.text("generic_name") }; if (name.isEmpty()) return null
        val n = p["nutriments"] as? JsonObject; val unit = if (Regex("\\d\\s*(ml|cl|l)\\b", RegexOption.IGNORE_CASE).containsMatchIn(p.text("quantity"))) "100 ml" else "100 g"
        fun per(key: String, u: String) = ((n?.get("${key}_100g")) as? JsonPrimitive)?.doubleOrNull?.let { "${num(it)} $u" }
        val grade = p.text("nutriscore_grade").uppercase(); val nova = p.text("nova_group").toDoubleOrNull()?.toInt()
        val facts = listOfNotNull(
            grade.takeIf { it in setOf("A", "B", "C", "D", "E") }?.let { Product.Fact("Nutri-Score", "$it of A to E") },
            tags(p, "allergens_tags").ifEmpty { null }?.let { Product.Fact("Allergens", it) },
            per("energy-kcal", "kcal")?.let { Product.Fact("Energy per $unit", it) },
            per("sugars", "g")?.let { Product.Fact("Sugar per $unit", it) },
            per("fat", "g")?.let { Product.Fact("Fat per $unit", it) },
            per("salt", "g")?.let { Product.Fact("Salt per $unit", it) },
            nova?.takeIf { it in 1..4 }?.let { Product.Fact("Processing", listOf("unprocessed", "basic ingredient", "processed", "ultra-processed")[it - 1]) },
            p.text("quantity").ifEmpty { null }?.let { Product.Fact("Size", it) },
            tags(p, "labels_tags").ifEmpty { null }?.let { Product.Fact("Labels", it) },
        )
        val about = p.text("ingredients_text_en").ifEmpty { p.text("ingredients_text") }.replace("_", "").let { if (it.isEmpty()) "" else "Ingredients: $it" }.ifEmpty { tags(p, "categories_tags") }
        return Product(code, name.take(120), p.text("brands").substringBefore(',').trim().take(60), p.text("image_front_small_url").ifEmpty { p.text("image_front_url") }.ifEmpty { null }, facts, about.take(600), when (p.text("product_type")) { "beauty" -> "Open Beauty Facts"; "petfood" -> "Open Pet Food Facts"; "product" -> "Open Products Facts"; else -> "Open Food Facts" })
    }

    /** Electronics, tools, toys and so on. Its free service needs no account. */
    private fun goods(code: String): Product? {
        val i = fetch.get("https://api.upcitemdb.com/prod/trial/lookup?upc=$code")?.let { ((parse(it) as? JsonObject)?.get("items") as? JsonArray)?.firstOrNull() as? JsonObject } ?: return null
        val name = i.text("title"); if (name.isEmpty()) return null
        // Old prices are kept in that list for years, so they are named as a range seen, never as today's price. A range as wide as 1 to 22999 is a mistake in the list.
        val low = i.text("lowest_recorded_price").toDoubleOrNull()?.takeIf { it > 0 }; val high = i.text("highest_recorded_price").toDoubleOrNull()?.takeIf { it > 0 }
        val cur = i.text("currency").ifEmpty { "USD" }
        val facts = listOfNotNull(
            if (low != null && high != null && high <= low * 10) Product.Fact("Prices seen in the past", "${num(low)} to ${num(high)} $cur") else null,
            i.text("model").ifEmpty { null }?.let { Product.Fact("Model", it) }, i.text("color").ifEmpty { null }?.let { Product.Fact("Colour", it) }, i.text("size").ifEmpty { null }?.let { Product.Fact("Size", it) },
            i.text("weight").ifEmpty { null }?.let { Product.Fact("Weight", it) }, i.text("category").substringAfterLast('>').trim().ifEmpty { null }?.let { Product.Fact("Kind", it) })
        return Product(code, name.take(120), i.text("brand").take(60), null, facts, i.text("description").take(600), "UPCitemdb")
    }

    private fun parse(b: ByteArray): JsonElement? = runCatching { json.parseToJsonElement(b.decodeToString()) }.getOrNull()
    private fun JsonObject.text(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull?.replace(Regex("\\s+"), " ")?.trim().orEmpty()
    /** "en:palm-oil-free" to "palm oil free"; other languages' tags are left out. */
    private fun tags(p: JsonObject, k: String) = (p[k] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.filter { it.startsWith("en:") }.take(5).joinToString(", ") { it.drop(3).replace('-', ' ') }

    companion object {
        private val LOOK = Card.Action("Look at another product", utterance = "what product is this")
        private val READ = Card.Action("Read the words on the pack", utterance = "read the pack")
        private const val FIELDS = "product_name,product_name_en,generic_name,brands,quantity,nutriscore_grade,nova_group,nutriments,allergens_tags,labels_tags,categories_tags,ingredients_text,ingredients_text_en,image_front_small_url,image_front_url,product_type"
        private const val LIMIT = "too many requests"
        private val IMAGE_HOST = Regex("images\\.open(food|beauty|petfood|products)facts\\.org")
        private fun num(d: Double) = String.format(Locale.ROOT, "%.2f", d).trimEnd('0').trimEnd('.')
        private fun type(b: ByteArray): String? = when { b.size > 3 && b[0] == 0xFF.toByte() && b[1] == 0xD8.toByte() -> "image/jpeg"; b.size > 8 && b[0] == 0x89.toByte() && b[1] == 'P'.code.toByte() -> "image/png"; else -> null }

        /** The same product can be printed with 12 or 13 digits. */
        fun canonical(code: String) = if (code.length == 12) "0$code" else code
        /** Checks the last digit, which catches misread bars. */
        fun valid(code: String): Boolean {
            if (code.length !in setOf(8, 12, 13, 14) || !code.all(Char::isDigit)) return false
            val sum = code.dropLast(1).reversed().mapIndexed { i, c -> (c - '0') * if (i % 2 == 0) 3 else 1 }.sum()
            return (10 - sum % 10) % 10 == code.last() - '0'
        }

        fun download(url: String): ByteArray? {
            val c = (URI(url).toURL().openConnection() as HttpURLConnection).apply { connectTimeout = 6_000; readTimeout = 12_000; setRequestProperty("User-Agent", "glasses-simulator/0.1 (Java)"); setRequestProperty("Accept", "application/json, image/*") }
            try {
                return when (val code = c.responseCode) { 200 -> c.inputStream.use { it.readNBytes(5_000_000) }; 400, 404 -> null; 429, 503 -> throw IOException(LIMIT); else -> throw IOException("error $code") }
            } finally { c.disconnect() }
        }
    }
}
