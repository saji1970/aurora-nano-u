// Host build of the same engine, to try a model on a computer before it goes on the glasses:
//   cmake -S . -B build-host -DLLAMA_CPP_DIR=/path/to/llama.cpp && cmake --build build-host -j
//   ./build-host/aurora-llm-cli model.gguf "take a note to buy milk"
#include "aurora_llm.h"
#include <cstdio>

int main(int argc, char** argv) {
    if (argc < 3) { std::fprintf(stderr, "usage: %s model.gguf \"request\"\n", argv[0]); return 2; }
    aurora::LlmConfig cfg; cfg.model_path = argv[1];
    aurora::Engine e(cfg);
    if (!e.ok()) { std::fprintf(stderr, "%s\n", e.error().c_str()); return 1; }
    const char* sys =
        "You are Aurora, the assistant on smart glasses. Answer with one JSON object: "
        "{\"call\":{\"capability\":\"<id>\",\"args\":{...}}} or {\"reply\":\"<text>\"}.\n"
        "Capabilities:\n- com.aurora.notes.create: Saves a short note. Args: text (string)\n"
        "- com.aurora.clock.timer: Starts a timer. Args: minutes (number)\n";
    std::string out = e.chat({{"system", sys}, {"user", argv[2]}}, {});
    std::printf("%s\n", out.c_str());
    return out.empty() ? 1 : 0;
}
