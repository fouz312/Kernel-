package io.github.fouz312.amberlight

import android.content.Context
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

data class Component(
    val name: String,
    val version: String,
    val license: String,
    val link: String,
    val textPath: String,
    val note: String,
)

private fun loadComponents(context: Context): List<Component> =
    context.assets.open("licenses/components.txt").bufferedReader().readLines()
        .filter { it.isNotBlank() && !it.startsWith("#") }
        .map {
            val p = it.split("|")
            Component(
                p.getOrElse(0) { "" }, p.getOrElse(1) { "" }, p.getOrElse(2) { "" },
                p.getOrElse(3) { "" }, p.getOrElse(4) { "" }, p.getOrElse(5) { "" },
            )
        }

/** Reads a license file from the app, or all the files in a folder. */
private fun readLicenseText(context: Context, path: String, storage: Storage): String {
    if (path == "@packages") {
        return if (storage.packagesFile.exists()) {
            "name / version / license / source package (one package per line)\n\n" + storage.packagesFile.readText()
        } else {
            "The list is downloaded together with the system. Install the system first."
        }
    }
    val full = "licenses/$path"
    return try {
        val entries = context.assets.list(full)
        if (entries != null && entries.isNotEmpty()) {
            val sb = StringBuilder()
            collectFolder(context, full, sb)
            if (sb.isEmpty()) "No license file was found in $path." else sb.toString()
        } else {
            context.assets.open(full).bufferedReader().readText()
        }
    } catch (e: Exception) {
        "Could not read $path: ${e.message}"
    }
}

private fun collectFolder(context: Context, folder: String, sb: StringBuilder) {
    val names = context.assets.list(folder) ?: return
    for (n in names.sorted()) {
        if (sb.length > 600_000) return
        val path = "$folder/$n"
        val children = context.assets.list(path)
        if (children != null && children.isNotEmpty()) {
            collectFolder(context, path, sb)
        } else {
            sb.append("===== ").append(path.removePrefix("licenses/")).append(" =====\n")
            sb.append(context.assets.open(path).bufferedReader().readText()).append("\n\n")
        }
    }
}

@Composable
fun LicensesScreen(storage: Storage, back: () -> Unit) {
    val context = LocalContext.current
    val components = remember { loadComponents(context) }
    var open by remember { mutableStateOf<Component?>(null) }

    Column(
        Modifier.fillMaxSize().systemBarsPadding().padding(16.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row { TextButton(onClick = back) { Text("Back") } }
        Text("Open source licenses", style = MaterialTheme.typography.headlineSmall)
        Text(
            "${BuildConfig.OS_NAME} is built only from open source software. The source code of everything " +
                "listed here is available from the project's releases page (see each line). " +
                "Licenses are shown as given by each project; a few were not yet checked against the " +
                "original files (see the NOTICE text).",
        )
        for (c in components) {
            Column(
                Modifier.fillMaxWidth().clickable { open = c }.padding(vertical = 6.dp),
            ) {
                Text(c.name + if (c.version.isNotEmpty()) "  " + c.version else "", style = MaterialTheme.typography.titleSmall)
                Text(c.license)
                if (c.note.isNotEmpty()) Text(c.note, style = MaterialTheme.typography.bodySmall)
            }
        }
        Button(onClick = {
            open = Component("Project notices (NOTICE)", "", "", "", "texts/NOTICE.txt", "")
        }) { Text("Read the NOTICE file") }
    }

    val c = open
    if (c != null) {
        val text = remember(c) { if (c.textPath.isEmpty()) "No license text is packed for this item. See: ${c.link}" else readLicenseText(context, c.textPath, storage) }
        AlertDialog(
            onDismissRequest = { open = null },
            confirmButton = { TextButton(onClick = { open = null }) { Text("Close") } },
            title = { Text(c.name) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    if (c.link.isNotEmpty()) Text(c.link, style = MaterialTheme.typography.bodySmall)
                    Text(text, fontFamily = FontFamily.Monospace, fontSize = 11.sp)
                }
            },
        )
    }
}
