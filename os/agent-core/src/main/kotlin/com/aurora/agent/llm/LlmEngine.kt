package com.aurora.agent.llm

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.net.HttpURLConnection
import java.net.URL

data class ChatMessage(val role: String, val content: String)

data class GenerateOptions(
    val maxTokens: Int = 256,
    val temperature: Double = 0.1,
    /** Ask the engine to constrain decoding to a JSON object (llama.cpp grammar / LiteRT-LM constrained decoding). */
    val jsonOnly: Boolean = true,
)

/**
 * The OS's language model, behind one small interface so the backend can
 * change with the hardware:
 *
 *  - on the glasses: [LlamaCppEngine][com.aurora.os.agent.LlamaCppEngine] in the
 *    agent system app (llama.cpp through JNI, CPU + Adreno OpenCL), or Qualcomm's
 *    Genie/QNN runtime on the Hexagon NPU once we have the QCM8550 SDK;
 *  - on a developer's computer and in the simulator: [OpenAiCompatEngine] talking
 *    to `llama-server` (llama.cpp) or any OpenAI-compatible server;
 *  - in tests: a scripted engine.
 */
interface LlmEngine {
    val name: String
    fun chat(messages: List<ChatMessage>, options: GenerateOptions = GenerateOptions()): String
}

/**
 * Talks to an OpenAI-compatible `/v1/chat/completions` endpoint. Tested against
 * llama.cpp's `llama-server`, e.g.
 *
 *     llama-server -m qwen2.5-3b-instruct-q4_k_m.gguf --port 8081 -c 4096
 *     AURORA_LLM_URL=http://localhost:8081 ./gradlew :agent-core:run
 *
 * Uses HttpURLConnection so the same class works on Android.
 */
class OpenAiCompatEngine(
    private val baseUrl: String,
    private val model: String = "local",
    private val apiKey: String? = null,
    private val timeoutMs: Int = 60_000,
) : LlmEngine {
    override val name = "openai-compat($baseUrl)"

    override fun chat(messages: List<ChatMessage>, options: GenerateOptions): String {
        val body = buildJsonObject {
            put("model", model)
            put("temperature", options.temperature)
            put("max_tokens", options.maxTokens)
            put("messages", buildJsonArray {
                messages.forEach { m -> add(buildJsonObject { put("role", m.role); put("content", m.content) }) }
            })
            if (options.jsonOnly) put("response_format", buildJsonObject { put("type", "json_object") })
        }
        val conn = (URL(baseUrl.trimEnd('/') + "/v1/chat/completions").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 5_000
            readTimeout = timeoutMs
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            apiKey?.let { setRequestProperty("Authorization", "Bearer $it") }
        }
        conn.outputStream.use { it.write(body.toString().toByteArray()) }
        val code = conn.responseCode
        val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.readText().orEmpty()
        if (code !in 200..299) throw LlmException("LLM server returned $code: ${text.take(300)}")
        val root = Json.parseToJsonElement(text).jsonObject
        return root["choices"]!!.jsonArray[0].jsonObject["message"]!!.jsonObject["content"]!!.jsonPrimitive.content
    }
}

class LlmException(message: String, cause: Throwable? = null) : RuntimeException(message, cause)

/** Replays canned outputs; for tests and scripted demos. */
class ScriptedEngine(outputs: List<String>) : LlmEngine {
    private val queue = ArrayDeque(outputs)
    val prompts = mutableListOf<List<ChatMessage>>()
    override val name = "scripted"
    override fun chat(messages: List<ChatMessage>, options: GenerateOptions): String {
        prompts += messages.toList()
        return queue.removeFirstOrNull() ?: """{"reply":"(script ended)"}"""
    }
}

/** Pulls the first complete JSON object out of model output, tolerating chatter and code fences around it. */
fun extractJsonObject(text: String): JsonObject? {
    var start = text.indexOf('{')
    while (start >= 0) {
        var depth = 0; var inStr = false; var esc = false
        for (i in start until text.length) {
            val c = text[i]
            if (inStr) {
                if (esc) esc = false else if (c == '\\') esc = true else if (c == '"') inStr = false
                continue
            }
            when (c) {
                '"' -> inStr = true
                '{' -> depth++
                '}' -> if (--depth == 0) {
                    val obj = runCatching { Json.parseToJsonElement(text.substring(start, i + 1)).jsonObject }.getOrNull()
                    if (obj != null) return obj
                    break
                }
            }
        }
        start = text.indexOf('{', start + 1)
    }
    return null
}
