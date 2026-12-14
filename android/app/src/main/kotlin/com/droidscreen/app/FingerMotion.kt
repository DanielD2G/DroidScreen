package com.droidscreen.app

/** Single-finger jitter gate. Timing, click counts and drag semantics belong to the host. */
internal class FingerMotion {
    private var id = -1
    private var originX = 0f
    private var originY = 0f
    private var radiusSquared = 0f

    fun begin(pointer: Int, x: Float, y: Float, slop: Int) {
        id = pointer
        originX = x
        originY = y
        radiusSquared = slop.toFloat() * slop
    }

    // A second finger or leaving the slop circle unlocks motion for the whole gesture.
    fun unlock() { id = -1 }

    fun pinned(pointer: Int) = pointer == id

    fun crosses(pointer: Int, x: Float, y: Float): Boolean {
        if (!pinned(pointer)) return false
        val dx = x - originX
        val dy = y - originY
        if (dx * dx + dy * dy <= radiusSquared) return false
        unlock()
        return true
    }

    fun x(pointer: Int, current: Float) = if (pinned(pointer)) originX else current
    fun y(pointer: Int, current: Float) = if (pinned(pointer)) originY else current
}
