package io.github.fouz312.amberlight

import android.content.Context
import android.os.StatFs
import java.io.File

/** Where the OS files are downloaded from (set in config/os.env). */
object AppConfig {
    private val base: String
        get() = "https://github.com/${BuildConfig.RELEASE_REPO}/releases/download/${BuildConfig.RELEASE_TAG}/"

    fun assetUrl(name: String): String = base + name
}

/** The choices made on the Settings screen. */
class Prefs(context: Context) {
    private val sp = context.applicationContext.getSharedPreferences("amberlight", Context.MODE_PRIVATE)

    var ramMb: Int
        get() = sp.getInt("ram_mb", 2048)
        set(v) { sp.edit().putInt("ram_mb", v).apply() }

    var cpus: Int
        get() = sp.getInt("cpus", 2)
        set(v) { sp.edit().putInt("cpus", v).apply() }

    var diskGb: Int
        get() = sp.getInt("disk_gb", 16)
        set(v) { sp.edit().putInt("disk_gb", v).apply() }

    var useSharedFolder: Boolean
        get() = sp.getBoolean("use_shared_folder", false)
        set(v) { sp.edit().putBoolean("use_shared_folder", v).apply() }

    var screenW: Int
        get() = sp.getInt("screen_w", 1280)
        set(v) { sp.edit().putInt("screen_w", v).apply() }

    var screenH: Int
        get() = sp.getInt("screen_h", 800)
        set(v) { sp.edit().putInt("screen_h", v).apply() }

    var installed: Boolean
        get() = sp.getBoolean("installed", false)
        set(v) { sp.edit().putBoolean("installed", v).apply() }
}

/** All the files of the OS and where they live. */
class Storage(context: Context, private val prefs: Prefs) {
    private val app = context.applicationContext

    val root: File
        get() {
            val shared = if (prefs.useSharedFolder) app.getExternalFilesDir(null) else null
            return File(shared ?: app.filesDir, "vm").also { it.mkdirs() }
        }
    val downloads: File get() = File(root, "downloads").also { it.mkdirs() }
    val logs: File get() = File(root, "logs").also { it.mkdirs() }
    val kernel: File get() = File(root, "Image")
    val baseDisk: File get() = File(root, "rootfs.img")
    val overlay: File get() = File(root, "overlay.qcow2")
    val cmdlineFile: File get() = File(root, "boot-cmdline.txt")
    val packagesFile: File get() = File(root, "rootfs-packages.tsv")

    /** Sockets must be on internal storage; shared storage cannot hold them. */
    private val runDir: File get() = File(app.filesDir, "run").also { it.mkdirs() }
    val vncSocket: File get() = File(runDir, "vnc.sock")
    val serialSocket: File get() = File(runDir, "serial.sock")

    fun freeBytes(): Long = StatFs(root.absolutePath).availableBytes
}
