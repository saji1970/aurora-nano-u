#include "aurora_llm.h"
#include "llama.h"
#include <cstring>

namespace aurora {

// One JSON object (llama.cpp's grammars/json.gbnf, root restricted to an object).
static const char* kJsonGrammar = R"GBNF(
root   ::= object
value  ::= object | array | string | number | ("true" | "false" | "null") ws
object ::= "{" ws ( string ":" ws value ("," ws string ":" ws value)* )? "}" ws
array  ::= "[" ws ( value ("," ws value)* )? "]" ws
string ::= "\"" ( [^"\\\x7F\x00-\x1F] | "\\" (["\\bfnrt] | "u" [0-9a-fA-F]{4}) )* "\"" ws
number ::= ("-"? ([0-9] | [1-9] [0-9]{0,15})) ("." [0-9]+)? ([eE] [-+]? [0-9] [1-9]{0,15})? ws
ws ::= | " " | "\n" [ \t]{0,20}
)GBNF";

static void fill_batch(llama_batch_ext* batch, const llama_token* tokens, int32_t n, llama_pos pos0) {
    llama_batch_ext_clear(batch);
    for (int32_t i = 0; i < n; ++i) {
        const int32_t idx = llama_batch_ext_add_token(batch, 0, tokens[i]);
        const llama_pos pos = pos0 + i;
        llama_batch_ext_set_pos(batch, idx, &pos);
    }
    llama_batch_ext_set_output_logits(batch, n - 1, true);
}

Engine::Engine(const LlmConfig& cfg) {
    static bool backend = (llama_backend_init(), true);
    (void)backend;
    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = cfg.n_gpu_layers;
    model_ = llama_model_load_from_file(cfg.model_path.c_str(), mp);
    if (!model_) { error_ = "could not load model " + cfg.model_path; return; }
    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = cfg.n_ctx;
    cp.n_batch = cfg.n_ctx;
    cp.n_threads = cfg.n_threads;
    cp.n_threads_batch = cfg.n_threads;
    ctx_ = llama_init_from_model(model_, cp);
    if (!ctx_) error_ = "could not create context";
}

Engine::~Engine() {
    if (ctx_) llama_free(ctx_);
    if (model_) llama_model_free(model_);
}

std::string Engine::apply_template(const std::vector<std::pair<std::string, std::string>>& messages) {
    std::vector<llama_chat_message> msgs;
    size_t total = 0;
    for (auto& m : messages) { msgs.push_back({m.first.c_str(), m.second.c_str()}); total += m.second.size(); }
    const char* tmpl = llama_model_chat_template(model_, nullptr);
    std::vector<char> buf(total * 2 + 1024);
    int32_t n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), (int32_t)buf.size());
    if (n > (int32_t)buf.size()) {
        buf.resize(n + 1);
        n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), (int32_t)buf.size());
    }
    if (n < 0) return {};
    return std::string(buf.data(), n);
}

std::string Engine::chat(const std::vector<std::pair<std::string, std::string>>& messages, const GenerateParams& p) {
    if (!ok()) return {};
    const std::string prompt = apply_template(messages);
    if (prompt.empty()) { error_ = "model has no usable chat template"; return {}; }
    const llama_vocab* vocab = llama_model_get_vocab(model_);

    const int n_prompt = -llama_tokenize(vocab, prompt.c_str(), (int32_t)prompt.size(), nullptr, 0, true, true);
    std::vector<llama_token> tokens(n_prompt);
    if (llama_tokenize(vocab, prompt.c_str(), (int32_t)prompt.size(), tokens.data(), n_prompt, true, true) < 0) {
        error_ = "tokenize failed"; return {};
    }
    const int n_ctx = (int)llama_n_ctx(ctx_);
    if (n_prompt + p.max_tokens > n_ctx) { error_ = "prompt too long for context"; return {}; }

    // Reuse the cached prefix; drop everything after it (always re-run at least the last token).
    size_t common = 0;
    while (common < cached_.size() && common < tokens.size() && cached_[common] == tokens[common]) ++common;
    if (common == tokens.size()) --common;
    llama_memory_t mem = llama_get_memory(ctx_);
    if (!llama_memory_seq_rm(mem, 0, (llama_pos)common, -1)) { llama_memory_clear(mem, true); common = 0; }
    cached_.assign(tokens.begin(), tokens.begin() + common);

    llama_sampler* smpl = llama_sampler_chain_init(llama_sampler_chain_default_params());
    if (p.json_only) llama_sampler_chain_add(smpl, llama_sampler_init_grammar(vocab, kJsonGrammar, "root"));
    if (p.temperature <= 0.0f) {
        llama_sampler_chain_add(smpl, llama_sampler_init_greedy());
    } else {
        llama_sampler_chain_add(smpl, llama_sampler_init_top_p(0.9f, 1));
        llama_sampler_chain_add(smpl, llama_sampler_init_temp(p.temperature));
        llama_sampler_chain_add(smpl, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    }

    llama_batch_ext* batch = llama_batch_ext_init(ctx_);
    const int n_new = n_prompt - (int)common;
    fill_batch(batch, tokens.data() + common, n_new, (llama_pos)common);
    int n_pos = (int)common, n_batch = n_new;
    cached_.insert(cached_.end(), tokens.begin() + common, tokens.end());
    std::string out;
    llama_token last = LLAMA_TOKEN_NULL;
    for (int i = 0; i < p.max_tokens; ++i) {
        if (llama_process(ctx_, LLAMA_PROCESS_TYPE_DECODE, batch)) {
            error_ = "decode failed";
            llama_memory_clear(mem, true); cached_.clear();
            break;
        }
        if (last != LLAMA_TOKEN_NULL) cached_.push_back(last);  // now in the KV cache
        n_pos += n_batch;
        llama_token id = llama_sampler_sample(smpl, ctx_, -1);
        if (llama_vocab_is_eog(vocab, id)) break;
        char piece[256];
        const int n = llama_token_to_piece(vocab, id, piece, sizeof(piece), 0, true);
        if (n < 0) break;
        out.append(piece, n);
        last = id;
        fill_batch(batch, &id, 1, n_pos);
        n_batch = 1;
    }
    llama_batch_ext_free(batch);
    llama_sampler_free(smpl);
    return out;
}

}  // namespace aurora
