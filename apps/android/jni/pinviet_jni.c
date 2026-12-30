// Cầu nối JNI sang C ABI. Chuỗi đi qua byte[] UTF-8 vì "UTF-8" của JNI không chuẩn
// với chữ ngoài BMP.
#include <jni.h>
#include <stdlib.h>
#include <string.h>
#include "pinviet.h"

#define FN(name) JNICALL Java_org_pinviet_ime_Native_##name
#define PV(p) ((PvEngine *)(intptr_t)(p))

static char *copy_in(JNIEnv *env, jbyteArray a) {
    if (!a) return NULL;
    jsize n = (*env)->GetArrayLength(env, a);
    char *s = malloc((size_t)n + 1);
    if (!s) return NULL;
    (*env)->GetByteArrayRegion(env, a, 0, n, (jbyte *)s);
    s[n] = 0;
    return s;
}
static jbyteArray give(JNIEnv *env, char *s) {
    if (!s) return NULL;
    jsize n = (jsize)strlen(s);
    jbyteArray a = (*env)->NewByteArray(env, n);
    if (a) (*env)->SetByteArrayRegion(env, a, 0, n, (const jbyte *)s);
    pv_string_free(s);
    return a;
}

JNIEXPORT jlong FN(create)(JNIEnv *env, jclass c, jbyteArray dict, jbyteArray extra) {
    char *d = copy_in(env, dict), *e = copy_in(env, extra);
    PvEngine *p = d ? pv_open(d, e) : pv_new(NULL, e);
    free(d); free(e);
    return (jlong)(intptr_t)p;
}
JNIEXPORT void FN(destroy)(JNIEnv *env, jclass c, jlong p) { pv_free(PV(p)); }
JNIEXPORT jboolean FN(input)(JNIEnv *env, jclass c, jlong p, jint ch) { return pv_input(PV(p), (uint32_t)ch); }
JNIEXPORT jboolean FN(backspace)(JNIEnv *env, jclass c, jlong p) { return pv_backspace(PV(p)); }
JNIEXPORT void FN(clear)(JNIEnv *env, jclass c, jlong p) { pv_clear(PV(p)); }
JNIEXPORT jboolean FN(isComposing)(JNIEnv *env, jclass c, jlong p) { return pv_is_composing(PV(p)); }
JNIEXPORT void FN(setContext)(JNIEnv *env, jclass c, jlong p, jbyteArray t) {
    char *s = copy_in(env, t);
    pv_set_context(PV(p), s);
    free(s);
}
JNIEXPORT jbyteArray FN(state)(JNIEnv *env, jclass c, jlong p, jint n) { return give(env, pv_state(PV(p), (size_t)n)); }
JNIEXPORT jbyteArray FN(tipText)(JNIEnv *env, jclass c, jlong p, jint i) { return give(env, pv_tip_text(PV(p), (size_t)i)); }
JNIEXPORT jbyteArray FN(select)(JNIEnv *env, jclass c, jlong p, jint i) { return give(env, pv_select(PV(p), (size_t)i)); }
JNIEXPORT jbyteArray FN(commitRaw)(JNIEnv *env, jclass c, jlong p) { return give(env, pv_commit_raw(PV(p))); }
JNIEXPORT jbyteArray FN(starters)(JNIEnv *env, jclass c, jlong p, jint n) { return give(env, pv_starters(PV(p), (size_t)n)); }
JNIEXPORT void FN(options)(JNIEnv *env, jclass c, jlong p, jboolean traditional, jboolean fuzzy, jboolean guess) {
    pv_set_options(PV(p), traditional, fuzzy);
    pv_set_extend(PV(p), guess);
}
JNIEXPORT void FN(setPrivate)(JNIEnv *env, jclass c, jlong p, jboolean on) { pv_set_private(PV(p), on); }
JNIEXPORT void FN(forget)(JNIEnv *env, jclass c, jlong p) { pv_forget(PV(p)); }
JNIEXPORT void FN(openMemory)(JNIEnv *env, jclass c, jlong p, jbyteArray folder) {
    char *s = copy_in(env, folder);
    pv_open_memory(PV(p), s);
    free(s);
}

// Ba phép đọc một đoạn chữ rồi trả JSON hoặc chữ: 0 tiếng Việt ra Hán, 1 chấm câu, 2 dịch nháp.
JNIEXPORT jbyteArray FN(ask)(JNIEnv *env, jclass c, jlong p, jint what, jbyteArray t) {
    char *s = copy_in(env, t);
    char *r = what == 0 ? pv_from_vietnamese(PV(p), s, 12) : what == 1 ? pv_check(PV(p), s) : pv_draft(PV(p), s);
    free(s);
    return give(env, r);
}

#define TX(p) ((PvTelex *)(intptr_t)(p))
JNIEXPORT jlong FN(telexNew)(JNIEnv *env, jclass c) { return (jlong)(intptr_t)pv_telex_new(); }
JNIEXPORT void FN(telexFree)(JNIEnv *env, jclass c, jlong p) { pv_telex_free(TX(p)); }
JNIEXPORT jboolean FN(telexInput)(JNIEnv *env, jclass c, jlong p, jint ch) { return pv_telex_input(TX(p), (uint32_t)ch); }
JNIEXPORT jboolean FN(telexBackspace)(JNIEnv *env, jclass c, jlong p) { return pv_telex_backspace(TX(p)); }
JNIEXPORT void FN(telexClear)(JNIEnv *env, jclass c, jlong p) { pv_telex_clear(TX(p)); }
JNIEXPORT jbyteArray FN(telexText)(JNIEnv *env, jclass c, jlong p) { return give(env, pv_telex_text(TX(p))); }

#define EAR(p) ((PvEar *)(intptr_t)(p))
JNIEXPORT jlong FN(earOpen)(JNIEnv *env, jclass c, jbyteArray model, jbyteArray vad, jbyteArray lang) {
    char *m = copy_in(env, model), *v = copy_in(env, vad), *l = copy_in(env, lang);
    PvEar *p = pv_ear_open(m, v, l);
    free(m); free(v); free(l);
    return (jlong)(intptr_t)p;
}
JNIEXPORT jboolean FN(earPush)(JNIEnv *env, jclass c, jlong p, jshortArray pcm, jint n) {
    jshort in[1600];
    float out[1600];
    bool changed = false;
    for (jint at = 0; at < n; at += 1600) {
        jint k = n - at < 1600 ? n - at : 1600;
        (*env)->GetShortArrayRegion(env, pcm, at, k, in);
        for (jint i = 0; i < k; i++) out[i] = in[i] / 32768.0f;
        changed |= pv_ear_push(EAR(p), out, (size_t)k);
    }
    return changed;
}
JNIEXPORT jbyteArray FN(earText)(JNIEnv *env, jclass c, jlong p) { return give(env, pv_ear_text(EAR(p))); }
JNIEXPORT jbyteArray FN(earFinish)(JNIEnv *env, jclass c, jlong p) { return give(env, pv_ear_finish(EAR(p))); }
JNIEXPORT void FN(earFree)(JNIEnv *env, jclass c, jlong p) { pv_ear_free(EAR(p)); }
