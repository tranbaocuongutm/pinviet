package org.pinviet.ime;

final class Native {
    static { System.loadLibrary("pinviet_jni"); }
    static native long create(byte[] dictPath, byte[] extra);
    static native void destroy(long p);
    static native boolean input(long p, int ch);
    static native boolean backspace(long p);
    static native void clear(long p);
    static native boolean isComposing(long p);
    static native void setContext(long p, byte[] text);
    static native byte[] state(long p, int limit);
    static native byte[] tipText(long p, int index);
    static native byte[] select(long p, int index);
    static native byte[] commitRaw(long p);
    static native byte[] starters(long p, int limit);
    static native void options(long p, boolean traditional, boolean fuzzy, boolean guess);
    static native void setPrivate(long p, boolean on);
    static native void forget(long p);
    static native void openMemory(long p, byte[] folder);
    static native byte[] ask(long p, int what, byte[] text);
    static native long telexNew();
    static native void telexFree(long p);
    static native boolean telexInput(long p, int ch);
    static native boolean telexBackspace(long p);
    static native void telexClear(long p);
    static native byte[] telexText(long p);
    static native long earOpen(byte[] model, byte[] vad, byte[] lang);
    static native boolean earPush(long p, short[] pcm, int n);
    static native byte[] earText(long p);
    static native byte[] earFinish(long p);
    static native void earFree(long p);
    private Native() {}
}
