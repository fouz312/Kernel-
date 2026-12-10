package io.github.fouz312.amberlight

import android.graphics.Bitmap
import android.net.LocalSocket
import android.net.LocalSocketAddress
import kotlinx.coroutines.flow.MutableStateFlow
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.util.concurrent.Executors

/**
 * A very small VNC (RFB 3.8) viewer that talks to QEMU over a private socket file.
 * It only uses the plain "Raw" picture format, which is simple and fast enough on the phone itself.
 */
class VncClient(private val socketPath: String) {
    @Volatile var width = 0
        private set
    @Volatile var height = 0
        private set

    /** Goes up every time the picture changed. */
    val version = MutableStateFlow(0L)
    val status = MutableStateFlow("Connecting to the screen...")

    private val lock = Any()
    private var bitmap: Bitmap? = null
    private var pixels = IntArray(0)

    @Volatile private var running = false
    private var socket: LocalSocket? = null
    private var out: DataOutputStream? = null
    private val sender = Executors.newSingleThreadExecutor()

    fun start() {
        running = true
        val t = Thread { loop() }
        t.isDaemon = true
        t.start()
    }

    fun stop() {
        running = false
        try {
            socket?.close()
        } catch (ignored: Exception) {
        }
        sender.shutdown()
    }

    /** Draws the current picture. The block gets the bitmap while it is protected from changes. */
    fun draw(block: (Bitmap) -> Unit) {
        synchronized(lock) {
            val b = bitmap
            if (b != null) block(b)
        }
    }

    fun pointer(mask: Int, x: Int, y: Int) {
        send {
            it.writeByte(5)
            it.writeByte(mask)
            it.writeShort(x.coerceIn(0, 65535))
            it.writeShort(y.coerceIn(0, 65535))
        }
    }

    fun key(down: Boolean, keysym: Int) {
        send {
            it.writeByte(4)
            it.writeByte(if (down) 1 else 0)
            it.writeShort(0)
            it.writeInt(keysym)
        }
    }

    // ------------------------------------------------------------------ inside

    private fun send(block: (DataOutputStream) -> Unit) {
        try {
            sender.execute {
                val o = out ?: return@execute
                try {
                    synchronized(o) {
                        block(o)
                        o.flush()
                    }
                } catch (ignored: Exception) {
                }
            }
        } catch (ignored: Exception) {
        }
    }

    private fun loop() {
        while (running) {
            try {
                session()
            } catch (e: Exception) {
                if (!running) return
                status.value = "Waiting for the screen... (${e.message})"
            }
            if (!running) return
            try {
                Thread.sleep(1000)
            } catch (ignored: InterruptedException) {
            }
        }
    }

    private fun session() {
        val s = LocalSocket()
        s.connect(LocalSocketAddress(socketPath, LocalSocketAddress.Namespace.FILESYSTEM))
        socket = s
        val din = DataInputStream(BufferedInputStream(s.inputStream, 1 shl 16))
        val dout = DataOutputStream(BufferedOutputStream(s.outputStream))

        din.readFully(ByteArray(12))
        dout.write("RFB 003.008\n".toByteArray())
        dout.flush()

        val typeCount = din.readUnsignedByte()
        if (typeCount == 0) {
            val len = din.readInt()
            val msg = ByteArray(len)
            din.readFully(msg)
            throw IOException(String(msg))
        }
        val types = ByteArray(typeCount)
        din.readFully(types)
        if (!types.contains(1.toByte())) throw IOException("the screen asks for a password")
        dout.writeByte(1)
        dout.flush()
        if (din.readInt() != 0) throw IOException("the screen refused the connection")

        dout.writeByte(1) // shared
        dout.flush()
        val w = din.readUnsignedShort()
        val h = din.readUnsignedShort()
        din.readFully(ByteArray(16)) // pixel format of the server (we choose our own below)
        val nameLen = din.readInt()
        din.readFully(ByteArray(nameLen))
        resize(w, h)

        // SetPixelFormat: 32 bits per pixel, red/green/blue = 8 bits each
        dout.writeByte(0)
        dout.write(ByteArray(3))
        dout.writeByte(32)
        dout.writeByte(24)
        dout.writeByte(0)
        dout.writeByte(1)
        dout.writeShort(255)
        dout.writeShort(255)
        dout.writeShort(255)
        dout.writeByte(16)
        dout.writeByte(8)
        dout.writeByte(0)
        dout.write(ByteArray(3))
        // SetEncodings: Raw, and "the screen size changed"
        dout.writeByte(2)
        dout.writeByte(0)
        dout.writeShort(2)
        dout.writeInt(0)
        dout.writeInt(-223)
        dout.flush()

        out = dout
        requestUpdate(dout, false)
        status.value = "Connected"

        while (running) {
            when (val type = din.readUnsignedByte()) {
                0 -> readUpdate(din, dout)
                1 -> {
                    din.readUnsignedByte()
                    din.readUnsignedShort()
                    val n = din.readUnsignedShort()
                    din.readFully(ByteArray(6 * n))
                }
                2 -> {}
                3 -> {
                    din.readFully(ByteArray(3))
                    val len = din.readInt()
                    din.readFully(ByteArray(len))
                }
                else -> throw IOException("unknown message $type from the screen")
            }
        }
    }

    private fun readUpdate(din: DataInputStream, dout: DataOutputStream) {
        din.readUnsignedByte()
        val rects = din.readUnsignedShort()
        var sizeChanged = false
        for (i in 0 until rects) {
            val x = din.readUnsignedShort()
            val y = din.readUnsignedShort()
            val w = din.readUnsignedShort()
            val h = din.readUnsignedShort()
            val encoding = din.readInt()
            when (encoding) {
                0 -> readRaw(din, x, y, w, h)
                -223 -> {
                    resize(w, h)
                    sizeChanged = true
                }
                else -> throw IOException("the screen used a picture format I did not ask for ($encoding)")
            }
        }
        publish()
        requestUpdate(dout, !sizeChanged)
    }

    private fun readRaw(din: DataInputStream, x: Int, y: Int, w: Int, h: Int) {
        if (x + w > width || y + h > height) throw IOException("picture part outside the screen")
        val row = ByteArray(w * 4)
        for (r in 0 until h) {
            din.readFully(row)
            var idx = (y + r) * width + x
            var i = 0
            for (c in 0 until w) {
                val b = row[i].toInt() and 0xFF
                val g = row[i + 1].toInt() and 0xFF
                val rr = row[i + 2].toInt() and 0xFF
                pixels[idx] = (0xFF shl 24) or (rr shl 16) or (g shl 8) or b
                idx++
                i += 4
            }
        }
    }

    private fun resize(w: Int, h: Int) {
        synchronized(lock) {
            width = w
            height = h
            pixels = IntArray(w * h)
            pixels.fill(0xFF000000.toInt())
            bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        }
    }

    private fun publish() {
        synchronized(lock) {
            bitmap?.setPixels(pixels, 0, width, 0, 0, width, height)
        }
        version.value = version.value + 1
    }

    private fun requestUpdate(dout: DataOutputStream, incremental: Boolean) {
        synchronized(dout) {
            dout.writeByte(3)
            dout.writeByte(if (incremental) 1 else 0)
            dout.writeShort(0)
            dout.writeShort(0)
            dout.writeShort(width)
            dout.writeShort(height)
            dout.flush()
        }
    }
}
