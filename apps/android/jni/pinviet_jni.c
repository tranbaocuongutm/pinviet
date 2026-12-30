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
    PvEngine *p = pv_new(d, e);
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
JNIEXPORT jbyteArray FN(exportLearned)(JNIEnv *env, jclass c, jlong p) { return give(env, pv_export_learned(PV(p))); }
JNIEXPORT void FN(importLearned)(JNIEnv *env, jclass c, jlong p, jbyteArray t) {
    char *s = copy_in(env, t);
    pv_import_learned(PV(p), s);
    free(s);
}
