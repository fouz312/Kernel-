package io.github.fouz312.amberlight

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.isPrimaryPressed
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.input.pointer.isTertiaryPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class Screen { Home, Install, Display, Settings, Licenses }

@Composable
fun AppRoot() {
    val context = LocalContext.current
    val prefs = remember { Prefs(context) }
    val storage = remember { Storage(context, prefs) }
    var screen by remember { mutableStateOf(Screen.Home) }

    LaunchedEffect(Unit) { VmController.refresh(prefs, storage) }
    BackHandler(enabled = screen != Screen.Home) { screen = Screen.Home }

    MaterialTheme(colorScheme = darkColorScheme()) {
        Surface(modifier = Modifier.fillMaxSize()) {
            when (screen) {
                Screen.Home -> HomeScreen(prefs, storage) { screen = it }
                Screen.Install -> InstallScreen(prefs, storage) { screen = it }
                Screen.Display -> DisplayScreen(storage) { screen = it }
                Screen.Settings -> SettingsScreen(prefs, storage) { screen = Screen.Home }
                Screen.Licenses -> LicensesScreen(storage) { screen = Screen.Home }
            }
        }
    }
}

private fun startVm(context: Context) {
    ContextCompat.startForegroundService(context, Intent(context, VmService::class.java))
}

@Composable
fun HomeScreen(prefs: Prefs, storage: Storage, go: (Screen) -> Unit) {
    val context = LocalContext.current
    val vm by VmController.state.collectAsState()
    val error by VmController.lastError.collectAsState()
    val scope = rememberCoroutineScope()
    var confirm by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }

    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        startVm(context)
    }
    fun onStart() {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            permission.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            startVm(context)
        }
    }

    Column(
        Modifier.fillMaxSize().systemBarsPadding().padding(20.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(BuildConfig.OS_NAME, style = MaterialTheme.typography.headlineLarge)
        Text(
            when (vm) {
                VmState.NotInstalled -> "The system is not installed yet. Installing downloads it (a few gigabytes) from the project's releases page."
                VmState.Stopped -> "The computer is turned off."
                VmState.Starting -> "Starting... The first start can take several minutes because everything is emulated."
                VmState.Running -> "The computer is running."
                VmState.Stopping -> "Shutting down..."
            },
        )
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        message?.let { Text(it) }

        when (vm) {
            VmState.NotInstalled -> Button(onClick = { go(Screen.Install) }) { Text("Install the system") }
            VmState.Stopped -> {
                Button(onClick = { onStart() }) { Text("Start") }
                OutlinedButton(onClick = { confirm = "reset" }) { Text("Erase the virtual disk (start fresh)") }
                OutlinedButton(onClick = { confirm = "remove" }) { Text("Remove the downloaded system") }
            }
            VmState.Starting, VmState.Running -> {
                Button(onClick = { go(Screen.Display) }) { Text("Open the screen") }
                OutlinedButton(onClick = { VmController.shutDown(context) }) { Text("Shut down") }
                OutlinedButton(onClick = { VmController.forceStop() }) { Text("Force stop (like pulling the plug)") }
            }
            VmState.Stopping -> OutlinedButton(onClick = { VmController.forceStop() }) { Text("Force stop") }
        }

        OutlinedButton(onClick = { go(Screen.Settings) }) { Text("Settings") }
        OutlinedButton(onClick = { go(Screen.Licenses) }) { Text("Open source licenses") }
        Text(
            "Files are stored in: ${storage.root.absolutePath}",
            style = MaterialTheme.typography.bodySmall,
        )
    }

    val what = confirm
    if (what != null) {
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(if (what == "reset") "Erase the virtual disk?" else "Remove the downloaded system?") },
            text = {
                Text(
                    if (what == "reset") "Everything you installed or saved inside the OS is lost. The downloaded system stays."
                    else "All downloaded files and the virtual disk are deleted. You can install again afterwards.",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    scope.launch {
                        try {
                            withContext(Dispatchers.IO) {
                                if (what == "reset") {
                                    Qemu.createOverlay(context, storage, prefs)
                                } else {
                                    storage.root.deleteRecursively()
                                    prefs.installed = false
                                }
                            }
                            VmController.refresh(prefs, storage)
                            message = if (what == "reset") "The virtual disk was erased." else "The system was removed."
                        } catch (e: Exception) {
                            message = "That did not work: ${e.message}"
                        }
                    }
                }) { Text("Yes") }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("No") } },
        )
    }
}

@Composable
fun InstallScreen(prefs: Prefs, storage: Storage, go: (Screen) -> Unit) {
    val context = LocalContext.current
    val st by Installer.state.collectAsState()

    LaunchedEffect(st.done) {
        if (st.done) {
            VmController.refresh(prefs, storage)
            go(Screen.Home)
        }
    }

    Column(
        Modifier.fillMaxSize().systemBarsPadding().padding(20.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Install the system", style = MaterialTheme.typography.headlineSmall)
        Text(
            "This downloads the kernel and the disk image from the project's releases page, " +
                "checks them, and unpacks them. Keep the app open and stay on a good connection. " +
                "If it stops, tap Install again: it carries on where it stopped.",
        )
        Text("Free space here: ${String.format("%.1f", storage.freeBytes() / 1_000_000_000.0)} GB (about 6 GB is needed)")
        if (st.running) {
            Text(st.step)
            LinearProgressIndicator(progress = { st.fraction }, modifier = Modifier.fillMaxWidth())
            OutlinedButton(onClick = { Installer.cancel() }) { Text("Stop") }
        } else {
            st.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Button(onClick = { Installer.start(context, storage, prefs) }) { Text("Install") }
            OutlinedButton(onClick = { go(Screen.Settings) }) { Text("Settings (memory, disk size, storage)") }
            OutlinedButton(onClick = { go(Screen.Home) }) { Text("Back") }
        }
    }
}

@Composable
fun DisplayScreen(storage: Storage, go: (Screen) -> Unit) {
    val context = LocalContext.current
    val vm by VmController.state.collectAsState()
    val client = remember { VncClient(storage.vncSocket.absolutePath) }
    DisposableEffect(client) {
        client.start()
        onDispose { client.stop() }
    }
    val hostView = LocalView.current
    DisposableEffect(hostView) {
        hostView.keepScreenOn = true
        onDispose { hostView.keepScreenOn = false }
    }
    val status by client.status.collectAsState()
    val keyView = remember { KeyCaptureView(context) { down, sym -> client.key(down, sym) } }
    var ctrl by remember { mutableStateOf(false) }
    var alt by remember { mutableStateOf(false) }
    LaunchedEffect(keyView) { keyView.requestFocus() }

    fun tap(sym: Int) {
        client.key(true, sym)
        client.key(false, sym)
    }

    Column(Modifier.fillMaxSize().systemBarsPadding().background(Color.Black)) {
        Row(
            Modifier.fillMaxWidth().background(Color(0xFF1F2A36)).horizontalScroll(rememberScrollState()),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(onClick = { go(Screen.Home) }) { Text("Back") }
            TextButton(onClick = { keyView.showKeyboard() }) { Text("Keyboard") }
            TextButton(onClick = { tap(KeyMap.ESC) }) { Text("Esc") }
            TextButton(onClick = { tap(KeyMap.TAB) }) { Text("Tab") }
            FilterChip(
                selected = ctrl,
                onClick = { ctrl = !ctrl; client.key(ctrl, KeyMap.CTRL) },
                label = { Text("Ctrl") },
            )
            FilterChip(
                selected = alt,
                onClick = { alt = !alt; client.key(alt, KeyMap.ALT) },
                label = { Text("Alt") },
            )
            TextButton(onClick = { tap(KeyMap.LEFT) }) { Text("Left") }
            TextButton(onClick = { tap(KeyMap.UP) }) { Text("Up") }
            TextButton(onClick = { tap(KeyMap.DOWN) }) { Text("Down") }
            TextButton(onClick = { tap(KeyMap.RIGHT) }) { Text("Right") }
            TextButton(onClick = { tap(KeyMap.DELETE) }) { Text("Del") }
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            VncCanvas(client)
            if (status != "Connected") {
                Text(
                    (if (vm == VmState.Running || vm == VmState.Starting) "" else "The computer is not running. ") + status,
                    color = Color.White,
                    modifier = Modifier.align(Alignment.Center).padding(24.dp),
                )
            }
            AndroidView(factory = { keyView }, modifier = Modifier.size(1.dp))
        }
    }
}

@Composable
private fun VncCanvas(client: VncClient) {
    val version by client.version.collectAsState()
    Canvas(
        modifier = Modifier
            .fillMaxSize()
            .pointerInput(client) {
                var mask = 0
                awaitPointerEventScope {
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull() ?: continue
                        val w = client.width
                        val h = client.height
                        if (w == 0 || h == 0) continue
                        val scale = minOf(size.width.toFloat() / w, size.height.toFloat() / h)
                        val ox = (size.width - w * scale) / 2f
                        val oy = (size.height - h * scale) / 2f
                        val fx = ((change.position.x - ox) / scale).toInt().coerceIn(0, w - 1)
                        val fy = ((change.position.y - oy) / scale).toInt().coerceIn(0, h - 1)

                        if (event.type == PointerEventType.Scroll) {
                            val wheel = if (change.scrollDelta.y < 0) 8 else 16
                            client.pointer(mask or wheel, fx, fy)
                            client.pointer(mask, fx, fy)
                            change.consume()
                            continue
                        }
                        val newMask = if (change.type == PointerType.Mouse) {
                            (if (event.buttons.isPrimaryPressed) 1 else 0) or
                                (if (event.buttons.isTertiaryPressed) 2 else 0) or
                                (if (event.buttons.isSecondaryPressed) 4 else 0)
                        } else if (change.pressed) {
                            if (event.changes.size >= 2) 4 else 1
                        } else {
                            0
                        }
                        if (newMask != mask || change.positionChanged()) {
                            client.pointer(newMask, fx, fy)
                            mask = newMask
                        }
                        change.consume()
                    }
                }
            },
    ) {
        if (version >= 0L) {
            val w = client.width
            val h = client.height
            if (w > 0 && h > 0) {
                val scale = minOf(size.width / w, size.height / h)
                val dw = (w * scale).toInt()
                val dh = (h * scale).toInt()
                val ox = ((size.width - dw) / 2f).toInt()
                val oy = ((size.height - dh) / 2f).toInt()
                client.draw { bmp ->
                    drawImage(
                        bmp.asImageBitmap(),
                        srcOffset = IntOffset.Zero,
                        srcSize = IntSize(bmp.width, bmp.height),
                        dstOffset = IntOffset(ox, oy),
                        dstSize = IntSize(dw, dh),
                    )
                }
            }
        }
    }
}

@Composable
private fun <T> ChoiceRow(
    title: String, options: List<T>, selected: T, enabled: Boolean,
    label: (T) -> String, onPick: (T) -> Unit,
) {
    Text(title, style = MaterialTheme.typography.titleSmall)
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (o in options) {
            FilterChip(selected = o == selected, onClick = { if (enabled) onPick(o) }, label = { Text(label(o)) }, enabled = enabled)
        }
    }
}

@Composable
fun SettingsScreen(prefs: Prefs, storage: Storage, back: () -> Unit) {
    val vm by VmController.state.collectAsState()
    val idle = vm == VmState.Stopped || vm == VmState.NotInstalled
    var ram by remember { mutableStateOf(prefs.ramMb) }
    var cpus by remember { mutableStateOf(prefs.cpus) }
    var disk by remember { mutableStateOf(prefs.diskGb) }
    var res by remember { mutableStateOf(prefs.screenW to prefs.screenH) }
    var shared by remember { mutableStateOf(prefs.useSharedFolder) }
    val maxCpu = Runtime.getRuntime().availableProcessors().coerceIn(1, 8)

    Column(
        Modifier.fillMaxSize().systemBarsPadding().padding(20.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row { TextButton(onClick = back) { Text("Back") } }
        Text("Settings", style = MaterialTheme.typography.headlineSmall)
        if (!idle) Text("Shut the computer down to change these.", color = MaterialTheme.colorScheme.error)

        ChoiceRow("Memory for the computer", listOf(1024, 2048, 3072, 4096), ram, idle, { "${it / 1024.0} GB" }) {
            ram = it; prefs.ramMb = it
        }
        ChoiceRow("Processor cores", (1..maxCpu).toList(), cpus, idle, { "$it" }) {
            cpus = it; prefs.cpus = it
        }
        ChoiceRow("Screen size", listOf(1280 to 800, 1024 to 768, 1600 to 900), res, idle, { "${it.first}x${it.second}" }) {
            res = it; prefs.screenW = it.first; prefs.screenH = it.second
        }
        ChoiceRow("Size of the virtual disk (used when it is created or erased)", listOf(8, 16, 32, 64), disk, idle, { "$it GB" }) {
            disk = it; prefs.diskGb = it
        }
        Text("Where to keep the files", style = MaterialTheme.typography.titleSmall)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Switch(
                checked = shared,
                onCheckedChange = { shared = it; prefs.useSharedFolder = it },
                enabled = vm == VmState.NotInstalled,
            )
            Text("  App folder on shared storage / SD card (only before installing)")
        }
        Text("Current folder: ${storage.root.absolutePath}", style = MaterialTheme.typography.bodySmall)
        Text(
            "Memory and cores take effect the next time the computer starts. " +
                "More memory and cores help a little, but everything is emulated, so it stays slow.",
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

