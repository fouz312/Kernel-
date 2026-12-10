package io.github.fouz312.amberlight

import android.content.Context
import android.net.LocalSocket
import android.net.LocalSocketAddress
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import java.io.File
import java.io.IOException

enum class VmState { NotInstalled, Stopped, Starting, Running, Stopping }

/** Small helpers around the two QEMU programs that are packed into the app. */
object Qemu {
    fun program(context: Context, name: String): File =
        File(context.applicationInfo.nativeLibraryDir, name)

    /** Makes the writable disk that sits on top of the downloaded read-only disk image. */
    fun createOverlay(context: Context, storage: Storage, prefs: Prefs) {
        val img = program(context, "libqemu-img.so")
        if (!img.exists()) throw IOException("qemu-img is missing from this build of the app.")
        storage.overlay.delete()
        val p = ProcessBuilder(
            img.absolutePath, "create", "-f", "qcow2",
            "-b", storage.baseDisk.absolutePath, "-F", "raw",
            storage.overlay.absolutePath, "${prefs.diskGb}G",
        ).redirectErrorStream(true).start()
        val output = p.inputStream.bufferedReader().readText()
        if (p.waitFor() != 0) throw IOException("Could not create the virtual disk: $output")
    }
}

/** Starts, watches and stops the emulated computer. */
object VmController {
    val state = MutableStateFlow(VmState.Stopped)
    val lastError = MutableStateFlow<String?>(null)

    @Volatile
    private var process: Process? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** Looks at the files on disk and sets the state if the computer is not running. */
    fun refresh(prefs: Prefs, storage: Storage) {
        if (state.value == VmState.Starting || state.value == VmState.Running || state.value == VmState.Stopping) return
        val ok = prefs.installed && storage.kernel.exists() && storage.baseDisk.exists() &&
            storage.overlay.exists() && storage.cmdlineFile.exists()
        if (prefs.installed && !ok) prefs.installed = false
        state.value = if (ok) VmState.Stopped else VmState.NotInstalled
    }

    fun start(context: Context) {
        val app = context.applicationContext
        val prefs = Prefs(app)
        val storage = Storage(app, prefs)
        if (process?.isAlive == true) return
        lastError.value = null
        state.value = VmState.Starting
        scope.launch {
            try {
                val qemu = Qemu.program(app, "libqemu-system-aarch64.so")
                if (!qemu.exists()) throw IOException("QEMU is missing from this build of the app.")
                storage.vncSocket.delete()
                storage.serialSocket.delete()
                val log = File(storage.logs, "qemu.log")
                val serialLog = File(storage.logs, "serial.log")
                val cmdline = storage.cmdlineFile.readText().trim()

                val cmd = listOf(
                    qemu.absolutePath,
                    "-M", "virt", "-cpu", "max",
                    "-accel", "tcg,thread=multi",
                    "-smp", prefs.cpus.toString(),
                    "-m", prefs.ramMb.toString(),
                    "-display", "none", "-monitor", "none", "-no-reboot",
                    "-kernel", storage.kernel.absolutePath,
                    "-append", cmdline,
                    "-drive", "file=${storage.overlay.absolutePath},format=qcow2,if=none,id=hd0",
                    "-device", "virtio-blk-pci,drive=hd0",
                    "-netdev", "user,id=n0",
                    "-device", "virtio-net-pci,netdev=n0,romfile=",
                    "-device", "virtio-gpu-pci,xres=${prefs.screenW},yres=${prefs.screenH}",
                    "-device", "virtio-keyboard-pci",
                    "-device", "virtio-tablet-pci",
                    "-vnc", "unix:${storage.vncSocket.absolutePath}",
                    "-chardev", "socket,id=ser0,path=${storage.serialSocket.absolutePath},server=on,wait=off,logfile=${serialLog.absolutePath}",
                    "-serial", "chardev:ser0",
                )
                val pb = ProcessBuilder(cmd)
                pb.environment()["TMPDIR"] = app.cacheDir.absolutePath
                pb.redirectErrorStream(true)
                pb.redirectOutput(ProcessBuilder.Redirect.to(log))
                val p = pb.start()
                process = p

                var waited = 0
                while (p.isAlive && !storage.vncSocket.exists() && waited < 300) {
                    delay(100)
                    waited++
                }
                if (!p.isAlive) {
                    throw IOException("QEMU stopped right away. " + tail(log))
                }
                if (state.value == VmState.Starting) state.value = VmState.Running
                p.waitFor()
            } catch (e: Exception) {
                lastError.value = e.message ?: e.toString()
            } finally {
                process = null
                storage.vncSocket.delete()
                storage.serialSocket.delete()
                state.value = if (prefs.installed) VmState.Stopped else VmState.NotInstalled
                app.stopService(android.content.Intent(app, VmService::class.java))
            }
        }
    }

    /** Asks the OS to power itself off nicely (through its serial console). */
    fun shutDown(context: Context) {
        val app = context.applicationContext
        val storage = Storage(app, Prefs(app))
        val p = process ?: return
        if (state.value != VmState.Running && state.value != VmState.Starting) return
        state.value = VmState.Stopping
        scope.launch {
            try {
                val sock = LocalSocket()
                sock.connect(LocalSocketAddress(storage.serialSocket.absolutePath, LocalSocketAddress.Namespace.FILESYSTEM))
                sock.outputStream.write("\nsudo systemctl poweroff\n".toByteArray())
                sock.outputStream.flush()
                delay(500)
                sock.close()
            } catch (ignored: Exception) {
            }
            var waited = 0
            while (p.isAlive && waited < 120) {
                delay(500)
                waited++
            }
            if (p.isAlive) p.destroy()
        }
    }

    fun forceStop() {
        process?.destroyForcibly()
    }

    private fun tail(file: File): String =
        try {
            file.readLines().takeLast(15).joinToString("\n")
        } catch (ignored: Exception) {
            ""
        }
}
