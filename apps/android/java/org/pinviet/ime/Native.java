package org.pinviet.ime;

final class Native {
    static { System.loadLibrary("pinviet_jni"); }
    static native long create(byte[] dict, byte[] extra);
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
    static native byte[] exportLearned(long p);
    static native void importLearned(long p, byte[] text);
    private Native() {}
}
