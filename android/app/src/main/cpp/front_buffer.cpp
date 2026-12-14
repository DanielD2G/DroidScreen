#include <jni.h>
#include <android/hardware_buffer_jni.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>

// Import the allocation into the currently bound texture. The texture keeps
// its own reference to the storage after the temporary EGLImage is destroyed.
extern "C" JNIEXPORT jboolean JNICALL
Java_com_droidscreen_app_DisplayRenderer_importBuffer(JNIEnv* env, jobject, jobject buffer) {
    auto client = reinterpret_cast<PFNEGLGETNATIVECLIENTBUFFERANDROIDPROC>(
        eglGetProcAddress("eglGetNativeClientBufferANDROID"));
    auto create = reinterpret_cast<PFNEGLCREATEIMAGEKHRPROC>(eglGetProcAddress("eglCreateImageKHR"));
    auto destroy = reinterpret_cast<PFNEGLDESTROYIMAGEKHRPROC>(eglGetProcAddress("eglDestroyImageKHR"));
    auto bind = reinterpret_cast<PFNGLEGLIMAGETARGETTEXTURE2DOESPROC>(
        eglGetProcAddress("glEGLImageTargetTexture2DOES"));
    if (!client || !create || !destroy || !bind) return false;
    auto* hardware = AHardwareBuffer_fromHardwareBuffer(env, buffer);
    if (!hardware) return false;
    EGLDisplay display = eglGetCurrentDisplay();
    EGLImageKHR image = create(display, EGL_NO_CONTEXT, EGL_NATIVE_BUFFER_ANDROID,
                               client(hardware), nullptr);
    if (image == EGL_NO_IMAGE_KHR) return false;
    bind(GL_TEXTURE_2D, image);
    destroy(display, image);
    return glGetError() == GL_NO_ERROR;
}
