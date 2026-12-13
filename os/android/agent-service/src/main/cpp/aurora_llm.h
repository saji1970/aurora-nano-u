// Aurora on-device LLM engine: a thin C++ layer over llama.cpp that the agent
// system service calls through JNI. One loaded model, one conversation at a
// time (the agent serialises requests), JSON-constrained output.
#pragma once
#include <string>
#include <vector>
#include <utility>

struct llama_model;
struct llama_context;

namespace aurora {

struct LlmConfig {
    std::string model_path;   // GGUF file, e.g. /vendor/aurora/models/qwen2.5-3b-instruct-q4_k_m.gguf
    int n_ctx = 4096;         // a 3B Q4 model with 4k context fits in ~2.5 GB of the 16 GB
    int n_threads = 4;        // the QCM8550's Cortex-X3 + 2x A715 prime/perf cores
    int n_gpu_layers = 0;     // >0 offloads to Adreno through llama.cpp's OpenCL backend
};

struct GenerateParams {
    int max_tokens = 256;
    float temperature = 0.1f;
    bool json_only = true;    // constrain sampling with a GBNF grammar for one JSON object
};

class Engine {
public:
    explicit Engine(const LlmConfig& cfg);
    ~Engine();
    Engine(const Engine&) = delete;
    Engine& operator=(const Engine&) = delete;

    bool ok() const { return ctx_ != nullptr; }
    const std::string& error() const { return error_; }

    // messages: (role, content) pairs; roles "system", "user", "assistant".
    std::string chat(const std::vector<std::pair<std::string, std::string>>& messages, const GenerateParams& p);

private:
    std::string apply_template(const std::vector<std::pair<std::string, std::string>>& messages);
    llama_model* model_ = nullptr;
    llama_context* ctx_ = nullptr;
    std::string error_;
    // Tokens currently in the KV cache. A new request reuses the longest common prefix
    // (the fixed instructions, and within one request every earlier step), so only the
    // new tail is processed; prefill is the slow part on a phone-class chip.
    std::vector<int> cached_;
};

}  // namespace aurora
