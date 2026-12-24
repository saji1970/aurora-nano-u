package com.aurora.os.agent

import com.aurora.agent.llm.ChatMessage
import com.aurora.agent.llm.GenerateOptions
import com.aurora.agent.llm.LlmEngine
import com.aurora.agent.llm.LlmException
import java.io.Closeable
import java.io.File

/**
 * The on-device model, run by llama.cpp (src/main/cpp). Loaded once when the
 * agent starts; mmap'd, so its weights live in the page cache, not the Java heap.
 *
 * Default models (set in the device makefile, overridable by system property):
 *   large: ro.aurora.llm.large = /product/aurora/models/qwen2.5-3b-instruct-q4_k_m.gguf  (~2.0 GB)
 *   small: ro.aurora.llm.small = /product/aurora/models/qwen2.5-0.5b-instruct-q8_0.gguf (~0.5 GB)
 *
 * The Hexagon NPU path (Qualcomm QNN / Genie) slots in as another [LlmEngine]
 * once the Qualcomm AI Engine Direct SDK is available for the board.
 */
class LlamaCppEngine private constructor(private val handle: Long, override val name: String) : LlmEngine, Closeable {

    override fun chat(messages: List<ChatMessage>, options: GenerateOptions): String {
        val out = nativeChat(handle, messages.map { it.role }.toTypedArray(), messages.map { it.content }.toTypedArray(),
            options.maxTokens, options.temperature.toFloat(), options.jsonOnly)
        if (out.isEmpty()) throw LlmException("on-device model returned nothing")
        return out
    }

    override fun close() = nativeFree(handle)

    companion object {
        private val library by lazy { runCatching { System.loadLibrary("aurora_llm") }.onFailure { android.util.Log.e("AuroraAgent", "the model library is missing", it) }.isSuccess }

        /** Returns null if the model file is missing or fails to load (the agent then runs on the fast path). */
        fun load(path: String, contextTokens: Int = 4096, threads: Int = 4, gpuLayers: Int = 0): LlamaCppEngine? {
            if (!File(path).canRead() || !library) return null
            val h = nativeLoad(path, contextTokens, threads, gpuLayers)
            return if (h == 0L) null else LlamaCppEngine(h, "llama.cpp:${File(path).name}")
        }

        @JvmStatic private external fun nativeLoad(path: String, nCtx: Int, nThreads: Int, gpuLayers: Int): Long
        @JvmStatic private external fun nativeChat(h: Long, roles: Array<String>, contents: Array<String>, maxTokens: Int, temperature: Float, jsonOnly: Boolean): String
        @JvmStatic private external fun nativeFree(h: Long)
    }
}
