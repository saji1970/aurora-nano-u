// JNI bridge for com.aurora.os.agent.LlamaCppEngine.
#include <jni.h>
#include <android/log.h>
#include <mutex>
#include "aurora_llm.h"

#define LOG(...) __android_log_print(ANDROID_LOG_INFO, "AuroraLLM", __VA_ARGS__)

static std::mutex g_mu;

extern "C" JNIEXPORT jlong JNICALL
Java_com_aurora_os_agent_LlamaCppEngine_nativeLoad(JNIEnv* env, jclass, jstring path, jint nCtx, jint nThreads, jint gpuLayers) {
    const char* p = env->GetStringUTFChars(path, nullptr);
    aurora::LlmConfig cfg;
    cfg.model_path = p; cfg.n_ctx = nCtx; cfg.n_threads = nThreads; cfg.n_gpu_layers = gpuLayers;
    env->ReleaseStringUTFChars(path, p);
    auto* e = new aurora::Engine(cfg);
    if (!e->ok()) { LOG("load failed: %s", e->error().c_str()); delete e; return 0; }
    LOG("model loaded: %s", cfg.model_path.c_str());
    return reinterpret_cast<jlong>(e);
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_aurora_os_agent_LlamaCppEngine_nativeChat(JNIEnv* env, jclass, jlong handle, jobjectArray roles, jobjectArray contents,
                                                   jint maxTokens, jfloat temperature, jboolean jsonOnly) {
    auto* e = reinterpret_cast<aurora::Engine*>(handle);
    if (!e) return env->NewStringUTF("");
    std::vector<std::pair<std::string, std::string>> msgs;
    const jsize n = env->GetArrayLength(roles);
    for (jsize i = 0; i < n; ++i) {
        auto r = (jstring)env->GetObjectArrayElement(roles, i);
        auto c = (jstring)env->GetObjectArrayElement(contents, i);
        const char* rs = env->GetStringUTFChars(r, nullptr);
        const char* cs = env->GetStringUTFChars(c, nullptr);
        msgs.emplace_back(rs, cs);
        env->ReleaseStringUTFChars(r, rs); env->ReleaseStringUTFChars(c, cs);
        env->DeleteLocalRef(r); env->DeleteLocalRef(c);
    }
    aurora::GenerateParams gp;
    gp.max_tokens = maxTokens; gp.temperature = temperature; gp.json_only = jsonOnly;
    std::string out;
    { std::lock_guard<std::mutex> lock(g_mu); out = e->chat(msgs, gp); }
    if (out.empty() && !e->error().empty()) LOG("chat failed: %s", e->error().c_str());
    return env->NewStringUTF(out.c_str());
}

extern "C" JNIEXPORT void JNICALL
Java_com_aurora_os_agent_LlamaCppEngine_nativeFree(JNIEnv*, jclass, jlong handle) {
    delete reinterpret_cast<aurora::Engine*>(handle);
}
