/*
 * Winlator32 ARM32 MIDI compatibility shim.
 * The upstream FluidSynth/Oboe dependency bundle is currently arm64-v8a only.
 * Keep Java JNI symbols loadable while reporting MIDI as unavailable.
 */
#include <jni.h>

JNIEXPORT jlong JNICALL
Java_com_winlator_winhandler_MIDIHandler_nativeAllocate(JNIEnv *env, jobject thiz) {
    (void)env; (void)thiz;
    return 0;
}

JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_destroy(JNIEnv *env, jobject thiz, jlong native_ptr) {
    (void)env; (void)thiz; (void)native_ptr;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_noteOn(JNIEnv *env, jobject thiz, jlong native_ptr, jint channel, jint note, jint velocity) {
    (void)env; (void)thiz; (void)native_ptr; (void)channel; (void)note; (void)velocity;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_noteOff(JNIEnv *env, jobject thiz, jlong native_ptr, jint channel, jint note) {
    (void)env; (void)thiz; (void)native_ptr; (void)channel; (void)note;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_keyPressure(JNIEnv *env, jobject thiz, jlong native_ptr, jint channel, jint key, jint value) {
    (void)env; (void)thiz; (void)native_ptr; (void)channel; (void)key; (void)value;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_programChange(JNIEnv *env, jobject thiz, jlong native_ptr, jint channel, jint program) {
    (void)env; (void)thiz; (void)native_ptr; (void)channel; (void)program;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_controlChange(JNIEnv *env, jobject thiz, jlong native_ptr, jint channel, jint control, jint value) {
    (void)env; (void)thiz; (void)native_ptr; (void)channel; (void)control; (void)value;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_pitchBend(JNIEnv *env, jobject thiz, jlong native_ptr, jint channel, jint value) {
    (void)env; (void)thiz; (void)native_ptr; (void)channel; (void)value;
}
JNIEXPORT void JNICALL
Java_com_winlator_winhandler_MIDIHandler_loadSoundFont(JNIEnv *env, jobject thiz, jlong native_ptr, jstring soundfont_path) {
    (void)env; (void)thiz; (void)native_ptr; (void)soundfont_path;
}
