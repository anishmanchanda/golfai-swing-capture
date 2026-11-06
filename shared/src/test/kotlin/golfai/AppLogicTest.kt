package golfai

import com.sun.net.httpserver.HttpServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.net.InetSocketAddress
import java.nio.file.Files

class SwingViewTest {
    private fun frame(shoulderHalfWidth: Double, handsX: Double) = PoseFrame(
        tMs = 0,
        leftWrist = Pt(handsX, 600.0), rightWrist = Pt(handsX, 600.0),
        leftShoulder = Pt(300 + shoulderHalfWidth, 200.0), rightShoulder = Pt(300 - shoulderHalfWidth, 200.0),
        leftHip = Pt(280.0, 400.0), rightHip = Pt(320.0, 400.0),
    )

    @Test fun `face-on right-hander takes the hands image-left`() {
        val look = classifyView(frame(80.0, 300.0), frame(80.0, 150.0))
        assertEquals(SwingLook("face_on", "right"), look)
    }

    @Test fun `face-on left-hander takes the hands image-right`() {
        assertEquals(SwingLook("face_on", "left"), classifyView(frame(80.0, 300.0), frame(80.0, 450.0)))
    }

    @Test fun `down-the-line right-hander holds the hands image-right at address`() {
        assertEquals(SwingLook("down_the_line", "right"), classifyView(frame(10.0, 400.0), frame(10.0, 400.0)))
    }

    @Test fun `in-between angles and small offsets are left out`() {
        assertEquals(SwingLook(null, null), classifyView(frame(45.0, 300.0), frame(45.0, 150.0)))
        assertEquals(SwingLook("face_on", null), classifyView(frame(80.0, 300.0), frame(80.0, 310.0)))
        assertEquals(SwingLook(null, null), classifyView(null, null))
    }
}

class TempoTest {
    @Test fun `tempo is backswing time over downswing time`() {
        val swing = DetectedSwing(1000, 1900, 2200, 3000, 750, 3250, 0.9)
        assertEquals(3.0, swing.tempo!!, 0.001)
        assertNull(swing.copy(impactMs = 1900).tempo)
    }
}

class CascadeTest {
    @Test fun `first frame counts as motion, identical frames do not`() {
        val gate = MotionGate()
        assertEquals(1.0, gate.update(ByteArray(10) { 5 }), 0.0)
        assertEquals(0.0, gate.update(ByteArray(10) { 5 }), 0.0)
        assertTrue(gate.update(ByteArray(10) { -1 }) > 0.9)
    }

    @Test fun `still scene runs pose at the low rate, never stops`() {
        val scheduler = PoseScheduler()
        val runs = (0 until 150).count { scheduler.shouldRun(it * 33L, motion = 0.0, swingActive = false) }
        assertTrue("runs was $runs", runs in 20..30)
    }

    @Test fun `motion and swings run at the full rate`() {
        val moving = PoseScheduler()
        assertEquals(30, (0 until 30).count { moving.shouldRun(it * 33L, motion = 0.05, swingActive = false) })
        val swinging = PoseScheduler()
        assertEquals(30, (0 until 30).count { swinging.shouldRun(it * 33L, motion = 0.0, swingActive = true) })
    }
}

class OutboxTest {
    private val root = Files.createTempDirectory("outbox").toFile()
    private val received = HashMap<String, ByteArray>()
    private val order = ArrayList<String>()
    private var failNext = 0
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/") { exchange ->
            val body = exchange.requestBody.readBytes()
            if (failNext > 0) {
                failNext--
                exchange.sendResponseHeaders(503, -1)
            } else {
                val name = exchange.requestURI.path.substringAfterLast('/')
                synchronized(received) {
                    received[name] = body
                    order.add(name)
                }
                exchange.sendResponseHeaders(200, -1)
            }
            exchange.close()
        }
        start()
    }
    private val url = "http://127.0.0.1:${server.address.port}/s1"

    @After fun stop() {
        server.stop(0)
        root.deleteRecursively()
    }

    private fun file(text: String) = File.createTempFile("upload", ".bin", root).apply { writeText(text) }

    @Test fun `files arrive, clips before the result`() {
        val box = Outbox(File(root, "box"), url)
        box.enqueue(file("{}"), "result.json")
        box.enqueue(file("clip"), "swing_001.mp4")
        assertEquals(2, box.drainOnce())
        assertEquals(listOf("swing_001.mp4", "result.json"), order)
        assertEquals(0, box.pendingCount)
        assertEquals(6L, box.sentBytes())
    }

    @Test fun `a failed upload stays queued and retries`() {
        val box = Outbox(File(root, "box"), url)
        box.enqueue(file("clip"), "swing_001.mp4")
        failNext = 1
        assertEquals(0, box.drainOnce())
        assertEquals(1, box.pendingCount)
        assertEquals(1, box.drainOnce())
        assertEquals("clip", String(received.getValue("swing_001.mp4")))
    }

    @Test fun `no server reachable keeps everything`() {
        val box = Outbox(File(root, "box"), "http://127.0.0.1:1/s1")
        box.enqueue(file("clip"), "swing_001.mp4")
        assertEquals(0, box.drainOnce())
        assertEquals(1, box.pendingCount)
    }

    @Test fun `a queue survives a restart`() {
        val first = Outbox(File(root, "box"), url)
        first.enqueue(file("clip"), "swing_001.mp4")
        val second = Outbox(File(root, "box"), url)
        assertEquals(1, second.drainOnce())
        assertNotNull(received["swing_001.mp4"])
    }

    @Test fun `queueing a name again replaces it`() {
        val box = Outbox(File(root, "box"), url)
        box.enqueue(file("old"), "result.json")
        box.enqueue(file("new"), "result.json")
        assertEquals(1, box.drainOnce())
        assertEquals("new", String(received.getValue("result.json")))
    }

    @Test fun `no server configured leaves files queued`() {
        val box = Outbox(File(root, "box"), null)
        box.enqueue(file("clip"), "swing_001.mp4")
        assertEquals(0, box.drainOnce())
        assertFalse(box.pendingCount == 0)
    }
}
