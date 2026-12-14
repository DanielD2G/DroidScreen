package com.droidscreen.app

import org.junit.Assert.*
import org.junit.Test

class FingerMotionTest {
    private val gate = FingerMotion().apply { begin(3, 50f, 60f, 10) }

    @Test fun jitterStaysAtDownThroughLift() {
        assertFalse(gate.crosses(3, 56f, 68f))
        assertEquals(50f, gate.x(3, 56f), 0f)
        assertEquals(60f, gate.y(3, 68f), 0f)
    }

    @Test fun diagonalDragNeverRelocksEvenAfterReturning() {
        assertTrue(gate.crosses(3, 58f, 68f))
        assertFalse(gate.crosses(3, 50f, 60f))
        assertFalse(gate.pinned(3))
        assertEquals(51f, gate.x(3, 51f), 0f)
    }

    @Test fun multitouchAndCancelReleasePinAndReusedPointerStartsFresh() {
        assertFalse(gate.pinned(4))
        gate.unlock()
        assertFalse(gate.pinned(3))
        gate.begin(3, 80f, 70f, 10)
        assertEquals(80f, gate.x(3, 81f), 0f)
        assertTrue(gate.crosses(3, 91f, 70f))
    }
}
