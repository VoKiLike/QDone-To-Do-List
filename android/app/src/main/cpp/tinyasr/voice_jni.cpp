// The model and session are owned by one serial decoder worker. No JNI call
// persists samples or text. Rust-owned event strings must be copied at once.
#include <jni.h>
#include <cstring>
#include <cstdint>
#include <memory>
#ifdef QDONE_TINYASR_ARM64
#include "tinyasr.h"
struct Engine {
    tinyasr_models* model = nullptr;
    tinyasr_session* session = nullptr;
    ~Engine() { tinyasr_session_free(session); tinyasr_free(model); }
};
class Path {
    JNIEnv* e_; jstring s_;
public:
    const char* value;
    Path(JNIEnv* e, jstring s): e_(e), s_(s), value(e->GetStringUTFChars(s, nullptr)) {}
    ~Path(){ if(value) e_->ReleaseStringUTFChars(s_,value); }
};
static Engine* ptr(jlong h) { return reinterpret_cast<Engine*>(static_cast<intptr_t>(h)); }
static jbyteArray copy_events(JNIEnv* env, const char* text) {
    if (!text) return nullptr;
    const auto len = static_cast<jsize>(std::strlen(text));
    auto out = env->NewByteArray(len);
    if(out && len) env->SetByteArrayRegion(out, 0, len, reinterpret_cast<const jbyte*>(text));
    return out;
}
#endif
#define BRIDGE(name) Java_com_volkoweb_qdone_voice_VoiceNative_##name
extern "C" JNIEXPORT jboolean JNICALL BRIDGE(supported)(JNIEnv*, jobject) {
#ifdef QDONE_TINYASR_ARM64
    return tinyasr_version() == 10;
#else
    return JNI_FALSE;
#endif
}
extern "C" JNIEXPORT jlong JNICALL BRIDGE(open)(JNIEnv* env, jobject, jstring asr, jstring vad) {
#ifdef QDONE_TINYASR_ARM64
    if(!asr || !vad || tinyasr_version()!=10) return 0;
    Path a(env, asr); if(!a.value) return 0;
    Path v(env, vad); if(!v.value) return 0;
    char err[256] = {};
    auto h = std::make_unique<Engine>();
    h->model = tinyasr_load_file(a.value, v.value, err, sizeof(err));
    if (!h->model) return 0;
    // Keep decode off the UI thread; no additional spinning worker pool.
    tinyasr_set_threads(h->model, 1);
    h->session = tinyasr_session_new(h->model, "ru", nullptr, 4, 0, err, sizeof(err));
    if (!h->session) return 0;
    return static_cast<jlong>(reinterpret_cast<intptr_t>(h.release()));
#else
    return 0;
#endif
}
extern "C" JNIEXPORT jbyteArray JNICALL BRIDGE(push)(JNIEnv* env, jobject, jlong handle, jfloatArray audio, jint count) {
#ifdef QDONE_TINYASR_ARM64
    auto* h = ptr(handle);
    if (!h || !audio || count < 0 || count > 640 || env->GetArrayLength(audio)<count) return nullptr;
    float sample[640];
    env->GetFloatArrayRegion(audio, 0, count, sample);
    if(env->ExceptionCheck()) return nullptr;
    return copy_events(env, tinyasr_session_push(h->session, sample, count));
#else
    return nullptr;
#endif
}
extern "C" JNIEXPORT jbyteArray JNICALL BRIDGE(finish)(JNIEnv* env, jobject, jlong handle) {
#ifdef QDONE_TINYASR_ARM64
    auto* h=ptr(handle); if (h) return copy_events(env,tinyasr_session_finish(h->session));
#endif
    return nullptr;
}
extern "C" JNIEXPORT void JNICALL BRIDGE(close)(JNIEnv*, jobject, jlong handle) {
#ifdef QDONE_TINYASR_ARM64
    delete ptr(handle);
#endif
}
