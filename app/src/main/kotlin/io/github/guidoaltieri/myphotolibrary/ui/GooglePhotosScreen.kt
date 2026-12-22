package io.github.guidoaltieri.myphotolibrary.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import io.github.guidoaltieri.myphotolibrary.core.Takeout
import io.github.guidoaltieri.myphotolibrary.data.CloudManager
import io.github.guidoaltieri.myphotolibrary.data.GooglePhotosManager

private const val TAKEOUT = "https://takeout.google.com/settings/takeout/custom/photo"

/** Google Foto → cloud: come preparare Takeout, dove arrivano gli archivi, destinazione e copia in background. */
@Composable
fun GooglePhotosScreen() {
    val repo = repo()
    val nav = nav()
    val g = repo.google
    Scaffold(topBar = { Bar("Google Foto", "", onBack = { nav.back() }) }) { pad ->
        LazyColumn(Modifier.padding(pad).fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            item { StepsCard() }
            item { ArchivesCard(g) }
            item { DestinationCard(g) }
            item { CopyCard(g) }
            item { LogButton(repo.icloud) }
        }
    }
}

@Composable
private fun StepsCard() {
    val ctx = LocalContext.current
    val repo = repo()
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("1. Chiedi a Google le tue foto", style = MaterialTheme.typography.titleMedium)
            Text("Google non permette più alle app di leggere tutta la fototeca. Può però salvarla da sola su un cloud, con Google Takeout: " +
                "la prima volta tutta, poi ogni due mesi solo le novità.", style = MaterialTheme.typography.bodyMedium)
            Text("• Seleziona solo Google Foto\n• Destinazione: Drive, Dropbox, OneDrive o Box\n• Frequenza: ogni 2 mesi per un anno\n" +
                "• Tipo di file: .zip (la dimensione che vuoi)", style = MaterialTheme.typography.bodyMedium)
            Text("Google può impiegare ore o giorni. Gli archivi occupano spazio su quel cloud: dopo la copia puoi eliminarli.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            OutlinedButton(onClick = {
                try { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(TAKEOUT))) } catch (e: Exception) { repo.say("Apri takeout.google.com nel browser") }
            }) { Text("Apri Google Takeout") }
        }
    }
}

@Composable
private fun ArchivesCard(g: GooglePhotosManager) {
    val repo = repo()
    val nav = nav()
    val ctx = LocalContext.current
    val uri by g.archives.collectAsState()
    val version by repo.clouds.version.collectAsState()
    val accounts = load(version, initial = emptyList<CloudManager.Account>()) { repo.clouds.accounts() }
    val name = load(uri, version, initial = "") { g.archivesName() }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { tree ->
        if (tree != null) try {
            ctx.contentResolver.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            g.chooseArchives(tree.toString())
        } catch (e: Exception) { repo.say("Questa cartella non è leggibile: scegline un'altra") }
    }
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("2. Dove arrivano gli archivi", style = MaterialTheme.typography.titleMedium)
            Text(if (uri.isEmpty()) "La cartella con i file takeout-….zip (di solito «Takeout»)." else "Scelta: $name", style = MaterialTheme.typography.bodyMedium,
                color = if (uri.isEmpty()) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.primary)
            accounts.forEach { a ->
                ListItem(headlineContent = { Text(a.label) }, leadingContent = { Icon(Icons.Rounded.Folder, null) },
                    modifier = Modifier.clickable { nav.go(Screen.CloudFolder(a.remote, archives = true)) })
            }
            ListItem(headlineContent = { Text("Collega un cloud…") }, supportingContent = { Text("Google Drive, Dropbox, OneDrive o Box: poi torna qui") },
                leadingContent = { Icon(Icons.Rounded.Cloud, null) }, modifier = Modifier.clickable { nav.go(Screen.Clouds) })
            ListItem(headlineContent = { Text("Una cartella del telefono…") }, supportingContent = { Text("Se hai scaricato gli archivi qui") },
                leadingContent = { Icon(Icons.Rounded.Add, null) }, modifier = Modifier.clickable { picker.launch(null) })
        }
    }
}

@Composable
private fun CopyCard(g: GooglePhotosManager) {
    val repo = repo()
    val ctx = LocalContext.current
    val status by g.status.collectAsState()
    val running by g.running.collectAsState()
    val task by repo.task.collectAsState()
    val enabled by g.autoCopy.collectAsState()
    val dest by g.destination.collectAsState()
    val archives by g.archives.collectAsState()
    val configured = load(dest, archives, initial = false) { g.configured }
    val copied = load(running, status, task?.done?.div(10), initial = 0) { repo.lib.icloudSyncedCount(Takeout.PREFIX) }
    val notify = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    fun start(replace: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 && ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            notify.launch(Manifest.permission.POST_NOTIFICATIONS)
        g.schedule(replace)
    }
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("4. Copia automatica", style = MaterialTheme.typography.titleMedium)
                    Text("Copia le foto degli archivi e poi quelle dei prossimi, appena arrivano.", style = MaterialTheme.typography.bodySmall)
                }
                Switch(enabled, { on -> g.enabled = on; if (on) start(true) else g.stop() }, enabled = configured || enabled)
            }
            if (!configured) Text("Scegli prima la cartella degli archivi e la destinazione.", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
            if (running) {
                val t = task
                if (t != null && t.total > 0) {
                    Text("${t.label} · ${Fmt.thousands(t.done.toLong())}/${Fmt.thousands(t.total.toLong())}")
                    LinearProgressIndicator(progress = { t.done.toFloat() / t.total }, modifier = Modifier.fillMaxWidth())
                } else LinearProgressIndicator(Modifier.fillMaxWidth())
            }
            if (status.isNotEmpty()) Text(status, style = MaterialTheme.typography.bodySmall)
            Text("Foto di Google già copiate: ${Fmt.thousands(copied.toLong())}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(enabled = enabled && configured && !running, onClick = { start(true) }) { Text("Controlla ora") }
                if (running) OutlinedButton(onClick = { g.stop() }) { Text("Ferma") }
            }
        }
    }
}
