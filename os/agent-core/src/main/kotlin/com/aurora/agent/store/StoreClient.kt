package com.aurora.agent.store

import com.aurora.agent.capability.CapabilityManifest
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/** One app as the store's device API describes it (os/store, GET /v1/search). */
@Serializable
data class StoreListing(
    val appId: String,
    val name: String,
    val developer: String,
    val summary: String,
    val versionName: String,
    val versionCode: Int,
    val sizeBytes: Long = 0,
    val sha256: String = "",
    val downloadUrl: String = "",
    val rating: Double? = null,
    /** Capability titles, so the agent can say "Lingua can translate signs and speech". */
    val capabilities: List<String> = emptyList(),
    val permissions: List<String> = emptyList(),
)

/**
 * The glasses' side of the Aurora Store. The agent uses it when no installed
 * app can do what was asked: it searches the store by *capability* ("translate
 * a sign"), not by app name, and offers to install the best match.
 */
class StoreClient(private val baseUrl: String, private val timeoutMs: Int = 4_000, private val online: () -> Boolean = { true }) {
    private val json = Json { ignoreUnknownKeys = true }

    fun search(need: String, limit: Int = 3): List<StoreListing> =
        json.decodeFromString(ListSerializer(StoreListing.serializer()),
            get("/v1/search?q=${URLEncoder.encode(need, "UTF-8")}&limit=$limit"))

    fun listing(appId: String): StoreListing = json.decodeFromString(StoreListing.serializer(), get("/v1/apps/$appId"))

    fun manifest(appId: String): CapabilityManifest = CapabilityManifest.parse(get("/v1/apps/$appId/manifest"))

    fun download(listing: StoreListing): ByteArray {
        val bytes = open(listing.downloadUrl.ifEmpty { "/v1/apps/${listing.appId}/download" }).inputStream.use { it.readBytes() }
        if (listing.sha256.isNotEmpty()) {
            val got = java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
            check(got == listing.sha256) { "download of ${listing.appId} failed its checksum" }
        }
        return bytes
    }

    private fun get(path: String): String {
        val c = open(path)
        val code = c.responseCode
        val body = (if (code in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.readText().orEmpty()
        if (code !in 200..299) throw StoreException("store returned $code for $path: ${body.take(200)}")
        return body
    }

    private fun open(pathOrUrl: String): HttpURLConnection {
        if (!online()) throw StoreException("there is no internet connection")
        val url = if (pathOrUrl.startsWith("http")) pathOrUrl else baseUrl.trimEnd('/') + pathOrUrl
        return (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = timeoutMs; readTimeout = timeoutMs * 4
            setRequestProperty("Accept", "application/json")
            setRequestProperty("X-Aurora-Device", "glasses-sim")
        }
    }
}

class StoreException(msg: String) : RuntimeException(msg)

/**
 * Installs a downloaded app. On the glasses this is the Android
 * PackageInstaller session API, run from the privileged agent app with
 * INSTALL_PACKAGES; in the simulator it registers a simulated app.
 */
fun interface AppInstaller {
    fun install(listing: StoreListing, apk: ByteArray, manifest: CapabilityManifest): String
}
