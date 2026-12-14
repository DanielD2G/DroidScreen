package com.droidscreen.app

import android.graphics.SurfaceTexture
import android.hardware.DataSpace
import android.hardware.SyncFence
import android.opengl.EGL15
import android.opengl.EGLExt
import android.hardware.HardwareBuffer
import android.opengl.EGL14.*
import android.opengl.GLES11Ext.GL_TEXTURE_EXTERNAL_OES
import android.opengl.GLES30.*
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.util.Log
import android.view.AttachedSurfaceControl
import android.view.Surface
import android.view.SurfaceControl
import android.view.SurfaceView

/** MediaCodec produces OES textures. Only this thread writes the persistent display plane. */
internal class DisplayRenderer(
    view: SurfaceView,
    val width: Int,
    val height: Int,
    private val refresh: Float,
    private val ready: (Surface) -> Unit,
    private val failure: (Exception) -> Unit
) : AutoCloseable {
    private val root = checkNotNull(view.rootSurfaceControl)
    private val parent = view.surfaceControl
    private val ui = Handler(view.context.mainLooper)
    private val thread = HandlerThread("DroidScreen-GL", Process.THREAD_PRIORITY_URGENT_DISPLAY)
    private val gl = Handler(thread.apply { start() }.looper)
    @Volatile private var closed = false
    private var failed = false
    private var display = EGL_NO_DISPLAY
    private var context = EGL_NO_CONTEXT
    private var pbuffer = EGL_NO_SURFACE
    private var layer: SurfaceControl? = null
    private var target: HardwareBuffer? = null
    private var video: SurfaceTexture? = null
    private var input: Surface? = null
    private var program = 0
    private var matrixLocation = 0
    private var rotationLocation = 0
    private val matrix = FloatArray(16)
    private var hint = root.bufferTransformHint
    private var shownHint = -1
    private val fenceAttrs = longArrayOf(EGL_NONE.toLong())
    private var fence: SyncFence? = null
    private var releaseAt = 0L
    private var gpuSamples = 0
    private var gpuTotalNs = 0L
    private var pending = false
    private var hasImage = false
    private var retry = false
    private var submittedAt = 0L
    private var draws = 0L
    private var busy = 0L
    private var transactions = 0
    private val rotation = AttachedSurfaceControl.OnBufferTransformHintChangedListener { value ->
        gl.post { guarded {
            if (hint != value) {
                hint = value
                draw()
            }
        } }
    }

    private external fun importBuffer(buffer: HardwareBuffer): Boolean
    private external fun acquired(timestamp: Long): Boolean
    private external fun submitted(timestamp: Long, submitNs: Long)

    init {
        root.addOnBufferTransformHintChangedListener(rotation)
        gl.post { guarded {
            initGl()
            val source = texture(GL_TEXTURE_EXTERNAL_OES)
            val producer = SurfaceTexture(source)
            video = producer
            producer.setDefaultBufferSize(width, height)
            producer.setOnFrameAvailableListener({
                guarded {
                    // Acknowledge acquisition before inspecting the GPU fence. New
                    // images can supersede this one while a previous draw finishes.
                    producer.updateTexImage()
                    if (acquired(producer.timestamp)) {
                        producer.getTransformMatrix(matrix)
                        pending = true
                        hasImage = true
                        draw()
                    }
                }
            }, gl)
            val surface = Surface(producer)
            input = surface
            ui.post { if (!closed) ready(surface) }
        } }
    }

    private inline fun guarded(block: () -> Unit) {
        if (closed || failed) return
        try {
            block()
        } catch (e: Exception) {
            failed = true
            ui.post { if (!closed) failure(e) }
        }
    }

    private fun initGl() {
        display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
        check(eglInitialize(display, null, 0, null, 0)) { "eglInitialize" }
        val attrs = intArrayOf(EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE,
            EGLExt.EGL_OPENGL_ES3_BIT_KHR, EGL_NONE)
        val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
        check(eglChooseConfig(display, attrs, 0, configs, 0, 1, IntArray(1), 0))
        val config = checkNotNull(configs[0])
        context = eglCreateContext(display, config, EGL_NO_CONTEXT,
            intArrayOf(EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE), 0)
        pbuffer = eglCreatePbufferSurface(display, config,
            intArrayOf(EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE), 0)
        check(context != EGL_NO_CONTEXT && pbuffer != EGL_NO_SURFACE &&
            eglMakeCurrent(display, pbuffer, pbuffer, context)) { "EGL ES3 context" }

        program = glCreateProgram()
        // Row zero of the imported buffer is the top scanline. Undo the
        // storage rotation, then let SurfaceTexture handle crop and Y flip.
        shader(GL_VERTEX_SHADER, """#version 300 es
            uniform mat4 crop;
            uniform int turn;
            out vec2 uv;
            void main() {
                vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
                gl_Position = vec4(2.0 * p - 1.0, 0.0, 1.0);
                vec2 q = vec2(p.x, 1.0 - p.y);
                if (turn == 1) q = p.yx;
                if (turn == 2) q = 1.0 - q;
                if (turn == 3) q = 1.0 - p.yx;
                uv = (crop * vec4(q, 0.0, 1.0)).xy;
            }""")
        shader(GL_FRAGMENT_SHADER, """#version 300 es
            #extension GL_OES_EGL_image_external_essl3 : require
            precision highp float;
            uniform samplerExternalOES frame;
            in vec2 uv;
            out vec4 color;
            void main() { color = texture(frame, uv); }""")
        glLinkProgram(program)
        val status = IntArray(1)
        glGetProgramiv(program, GL_LINK_STATUS, status, 0)
        check(status[0] != 0) { glGetProgramInfoLog(program) }
        glUseProgram(program)
        matrixLocation = glGetUniformLocation(program, "crop")
        rotationLocation = glGetUniformLocation(program, "turn")
        val swap = turn() % 2 == 1
        val w = if (swap) height else width
        val h = if (swap) width else height
        // POCO Pad Gralloc4 rejects USAGE_FRONT_BUFFER (bit 32). Keep one
        // GPU-writable overlay attached for the layer lifetime. CPU_READ_OFTEN
        // discourages compression without mapping pixels on the CPU.
        val usage = HardwareBuffer.USAGE_GPU_COLOR_OUTPUT or HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE or
            HardwareBuffer.USAGE_COMPOSER_OVERLAY or HardwareBuffer.USAGE_CPU_READ_OFTEN
        check(HardwareBuffer.isSupported(w, h, HardwareBuffer.RGBA_8888, 1, usage)) {
            "Front buffer unsupported at ${w}x$h"
        }
        val buffer = HardwareBuffer.create(w, h, HardwareBuffer.RGBA_8888, 1, usage)
        target = buffer
        val output = texture(GL_TEXTURE_2D)
        check(importBuffer(buffer)) { "HardwareBuffer import failed" }
        glBindTexture(GL_TEXTURE_2D, 0)
        val fbo = IntArray(1)
        glGenFramebuffers(1, fbo, 0)
        glBindFramebuffer(GL_FRAMEBUFFER, fbo[0])
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, output, 0)
        check(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE)
        glViewport(0, 0, w, h)
        layer = SurfaceControl.Builder().setParent(parent).setName("DroidScreenFront")
            .setOpaque(true).build()
    }

    private fun shader(kind: Int, text: String) {
        val id = glCreateShader(kind)
        glShaderSource(id, text)
        glCompileShader(id)
        val status = IntArray(1)
        glGetShaderiv(id, GL_COMPILE_STATUS, status, 0)
        check(status[0] != 0) { glGetShaderInfoLog(id) }
        glAttachShader(program, id)
        glDeleteShader(id)
    }

    private fun texture(type: Int): Int {
        val name = IntArray(1)
        glGenTextures(1, name, 0)
        glBindTexture(type, name[0])
        glTexParameteri(type, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
        glTexParameteri(type, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
        glTexParameteri(type, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
        glTexParameteri(type, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
        return name[0]
    }

    private fun turn() = when (hint) {
        SurfaceControl.BUFFER_TRANSFORM_IDENTITY -> 0
        SurfaceControl.BUFFER_TRANSFORM_ROTATE_90 -> 1
        SurfaceControl.BUFFER_TRANSFORM_ROTATE_180 -> 2
        SurfaceControl.BUFFER_TRANSFORM_ROTATE_270 -> 3
        else -> error("Unsupported transform $hint")
    }

    private fun draw() {
        if (!pending && (!hasImage || shownHint == hint)) return
        fence?.let { previous ->
            val signal = previous.signalTime
            if (signal == SyncFence.SIGNAL_TIME_PENDING) {
                check(System.nanoTime() - submittedAt < 1_000_000_000L) { "GPU stalled" }
                // Keep the one pending frame, including the last edit before idle.
                if (!retry) {
                    busy++
                    retry = true
                    gl.postDelayed({ guarded { retry = false; draw() } }, 1)
                }
                return
            }
            check(signal != SyncFence.SIGNAL_TIME_INVALID) { "Invalid GPU fence" }
            if (releaseAt > 0 && signal >= releaseAt) {
                gpuTotalNs += signal - releaseAt
                gpuSamples++
            }
            previous.close()
            fence = null
        }
        val source = checkNotNull(video)
        val fresh = pending
        pending = false
        glUniformMatrix4fv(matrixLocation, 1, false, matrix, 0)
        glUniform1i(rotationLocation, turn())
        glDrawArrays(GL_TRIANGLES, 0, 3)
        val sync = EGL15.eglCreateSync(display, EGLExt.EGL_SYNC_NATIVE_FENCE_ANDROID, fenceAttrs, 0)
        check(sync != EGL15.EGL_NO_SYNC) { "Native GPU fence unavailable" }
        try {
            glFlush()
            submittedAt = System.nanoTime()
            fence = EGLExt.eglDupNativeFenceFDANDROID(display, sync)
            check(fence?.isValid == true && glGetError() == GL_NO_ERROR) { "Front buffer draw failed" }
        } finally {
            EGL15.eglDestroySync(display, sync)
        }
        releaseAt = if (fresh) source.timestamp else 0L
        if (fresh) submitted(releaseAt, submittedAt)
        if (shownHint != hint) {
            val plane = checkNotNull(layer)
            val inverse = when (turn()) {
                1 -> SurfaceControl.BUFFER_TRANSFORM_ROTATE_270
                3 -> SurfaceControl.BUFFER_TRANSFORM_ROTATE_90
                else -> hint
            }
            SurfaceControl.Transaction().use { tx ->
                if (shownHint == -1) {
                    tx.setBuffer(plane, target, fence).setDataSpace(plane, DataSpace.DATASPACE_SRGB)
                        .setFrameRate(plane, refresh, Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)
                        .setLayer(plane, 1).setVisibility(plane, true)
                }
                tx.setBufferTransform(plane, inverse).apply()
            }
            shownHint = hint
            transactions++
            Log.i(TAG, "DroidScreenFront active hint=$hint transactions=$transactions")
        }
        if (++draws % 240 == 0L) {
            val meanUs = if (gpuSamples > 0) gpuTotalNs / gpuSamples / 1000 else -1
            Log.i(TAG, "draws=$draws busyRetries=$busy transactions=$transactions " +
                "releaseToGpuMeanUs=$meanUs samples=$gpuSamples")
            gpuSamples = 0
            gpuTotalNs = 0
        }
    }

    override fun close() {
        if (closed) return
        closed = true
        root.removeOnBufferTransformHintChangedListener(rotation)
        gl.post {
            fence?.close()
            input?.release()
            video?.release()
            layer?.let { plane ->
                runCatching { SurfaceControl.Transaction().use { it.reparent(plane, null).apply() } }
                    .onFailure { Log.w(TAG, "Layer detach failed", it) }
                plane.release()
            }
            if (display != EGL_NO_DISPLAY) {
                eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)
                if (pbuffer != EGL_NO_SURFACE) eglDestroySurface(display, pbuffer)
                if (context != EGL_NO_CONTEXT) eglDestroyContext(display, context)
                eglTerminate(display)
                eglReleaseThread()
            }
            target?.close()
            thread.quit()
        }
    }

    private companion object { const val TAG = "DroidScreenGL" }
}
