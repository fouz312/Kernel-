package io.github.fouz312.amberlight

import android.content.Context
import com.github.luben.zstd.ZstdInputStream
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.SequenceInputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Collections

data class InstallState(
    val running: Boolean = false,
    val step: String = "",
    val fraction: Float = 0f,
    val error: String? = null,
    val done: Boolean = false,
)

/** Downloads the kernel and the disk image, checks them, unpacks them, makes the disk. */
object Installer {
    val state = MutableStateFlow(InstallState())
    private var job: Job? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun start(context: Context, storage: Storage, prefs: Prefs) {
        if (job?.isActive == true) return
        val app = context.applicationContext
        state.value = InstallState(running = true, step = "Starting")
        job = scope.launch {
            try {
                install(app, storage, prefs)
                prefs.installed = true
                state.value = InstallState(done = true, step = "Done", fraction = 1f)
            } catch (e: CancellationException) {
                state.value = InstallState(error = "Stopped. Tap Install again to carry on where it stopped.")
                throw e
            } catch (e: Exception) {
                state.value = InstallState(error = e.message ?: e.toString())
            }
        }
    }

    fun cancel() {
        job?.cancel()
    }

    private suspend fun install(app: Context, storage: Storage, prefs: Prefs) {
        step("Reading the list of files", 0f)
        val info = parseInfo(httpText(AppConfig.assetUrl("rootfs-info.txt")))
        val rootfsSums = parseSums(httpText(AppConfig.assetUrl("rootfs-SHA256SUMS")))
        val kernelSums = parseSums(httpText(AppConfig.assetUrl("SHA256SUMS")))

        val parts = (info["PARTS"] ?: throw IOException("rootfs-info.txt has no PARTS line")).toInt()
        val prefix = info["PART_PREFIX"] ?: "rootfs.img.zst.part"
        val imageBytes = (info["IMAGE_BYTES"] ?: throw IOException("rootfs-info.txt has no IMAGE_BYTES line")).toLong()
        val imageSha = info["IMAGE_SHA256"] ?: throw IOException("rootfs-info.txt has no IMAGE_SHA256 line")

        val needed = imageBytes + imageBytes / 2 + 1_000_000_000L
        if (storage.freeBytes() < needed) {
            throw IOException(
                "Not enough free space. About ${mb(needed)} is needed here, " +
                    "but only ${mb(storage.freeBytes())} is free."
            )
        }

        val cmdline = httpText(AppConfig.assetUrl("boot-cmdline.txt")).trim()
        storage.cmdlineFile.writeText(cmdline)

        // 1. kernel
        val downloadSteps = parts + 1
        downloadChecked("Image", storage.kernel, kernelSums["Image"], "Kernel", 0f, 0.6f / downloadSteps)

        // 2. disk image pieces
        val partFiles = ArrayList<File>()
        for (i in 0 until parts) {
            val name = prefix + String.format("%03d", i)
            val file = File(storage.downloads, name)
            partFiles.add(file)
            val base = 0.6f * (i + 1) / downloadSteps
            downloadChecked(name, file, rootfsSums[name], "Disk image part ${i + 1} of $parts", base, 0.6f / downloadSteps)
        }

        // 3. the list of packages with licenses (nice to have, not required)
        try {
            val text = httpText(AppConfig.assetUrl("rootfs-packages.tsv"))
            storage.packagesFile.writeText(text)
        } catch (ignored: Exception) {
        }

        // 4. join the pieces and unpack
        unpack(partFiles, storage.baseDisk, imageBytes, imageSha)
        partFiles.forEach { it.delete() }

        // 5. the disk the OS really writes to
        step("Creating the virtual disk", 0.97f)
        Qemu.createOverlay(app, storage, prefs)
    }

    // ---------------------------------------------------------------- helpers

    private fun step(text: String, fraction: Float) {
        state.value = InstallState(running = true, step = text, fraction = fraction)
    }

    private fun mb(bytes: Long): String = String.format("%.0f MB", bytes / 1_000_000.0)

    private fun parseInfo(text: String): Map<String, String> =
        text.lines().filter { it.contains("=") }
            .associate { it.substringBefore("=").trim() to it.substringAfter("=").trim() }

    private fun parseSums(text: String): Map<String, String> {
        val map = HashMap<String, String>()
        for (line in text.lines()) {
            val bits = line.trim().split(Regex("\\s+"))
            if (bits.size >= 2) map[bits[1].removePrefix("*")] = bits[0].lowercase()
        }
        return map
    }

    private fun httpText(url: String): String {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 20000
        conn.readTimeout = 30000
        conn.instanceFollowRedirects = true
        try {
            if (conn.responseCode != 200) throw IOException("Could not read $url (server answered ${conn.responseCode}). Is the repository public and the files published?")
            return conn.inputStream.bufferedReader().readText()
        } finally {
            conn.disconnect()
        }
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buf = ByteArray(1 shl 20)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                digest.update(buf, 0, n)
            }
        }
        return hex(digest.digest())
    }

    private fun hex(bytes: ByteArray): String = bytes.joinToString("") { String.format("%02x", it) }

    private suspend fun downloadChecked(
        name: String, dest: File, sha: String?, label: String, base: Float, span: Float,
    ) {
        val expected = sha ?: throw IOException("No checksum is listed for $name")
        if (dest.exists() && sha256(dest) == expected) return

        val part = File(dest.path + ".part")
        var attempt = 0
        while (true) {
            try {
                fetch(AppConfig.assetUrl(name), part, label, base, span)
                break
            } catch (e: IOException) {
                attempt++
                if (attempt >= 4) throw e
                delay(3000L * attempt)
            }
        }
        step("Checking $label", base + span)
        if (sha256(part) != expected) {
            part.delete()
            throw IOException("The download of $name is damaged (checksum does not match). Tap Install to try again.")
        }
        if (dest.exists()) dest.delete()
        if (!part.renameTo(dest)) throw IOException("Could not move $name into place")
    }

    private suspend fun fetch(url: String, part: File, label: String, base: Float, span: Float) {
        val existing = if (part.exists()) part.length() else 0L
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 20000
        conn.readTimeout = 30000
        conn.instanceFollowRedirects = true
        if (existing > 0) conn.setRequestProperty("Range", "bytes=$existing-")
        try {
            val code = conn.responseCode
            if (code == 416) return
            if (code != 200 && code != 206) throw IOException("The server answered $code for $url")
            val append = code == 206 && existing > 0
            val length = conn.contentLengthLong
            val total = if (length > 0) length + (if (append) existing else 0L) else -1L
            var done = if (append) existing else 0L
            conn.inputStream.use { input ->
                FileOutputStream(part, append).use { out ->
                    val buf = ByteArray(256 * 1024)
                    var lastUi = 0L
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        done += n
                        val now = System.nanoTime()
                        if (now - lastUi > 300_000_000L) {
                            lastUi = now
                            val frac = if (total > 0) done.toFloat() / total else 0f
                            val text = if (total > 0) "$label: ${mb(done)} of ${mb(total)}" else "$label: ${mb(done)}"
                            step(text, base + span * frac)
                        }
                    }
                }
            }
        } finally {
            conn.disconnect()
        }
    }

    private suspend fun unpack(parts: List<File>, out: File, expectedBytes: Long, expectedSha: String) {
        val tmp = File(out.path + ".tmp")
        tmp.delete()
        val digest = MessageDigest.getInstance("SHA-256")
        val streams = parts.map { BufferedInputStream(FileInputStream(it), 1 shl 20) }
        var total = 0L
        SequenceInputStream(Collections.enumeration(streams)).use { joined ->
            ZstdInputStream(joined).use { zin ->
                FileOutputStream(tmp).use { fo ->
                    val buf = ByteArray(1 shl 20)
                    var lastUi = 0L
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val n = zin.read(buf)
                        if (n < 0) break
                        fo.write(buf, 0, n)
                        digest.update(buf, 0, n)
                        total += n
                        val now = System.nanoTime()
                        if (now - lastUi > 300_000_000L) {
                            lastUi = now
                            val frac = if (expectedBytes > 0) total.toFloat() / expectedBytes else 0f
                            step("Unpacking the disk image: ${mb(total)} of ${mb(expectedBytes)}", 0.6f + 0.37f * frac)
                        }
                    }
                }
            }
        }
        if (total != expectedBytes || hex(digest.digest()) != expectedSha) {
            tmp.delete()
            throw IOException("The unpacked disk image does not match its checksum. Tap Install to try again.")
        }
        if (out.exists()) out.delete()
        if (!tmp.renameTo(out)) throw IOException("Could not move the disk image into place")
    }
}
