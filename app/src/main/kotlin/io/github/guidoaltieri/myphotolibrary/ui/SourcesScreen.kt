package io.github.guidoaltieri.myphotolibrary.ui

import io.github.guidoaltieri.myphotolibrary.ui.theme.schemeOf
import io.github.guidoaltieri.myphotolibrary.data.CloudManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.Settings as AndroidSettings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Smartphone
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import io.github.guidoaltieri.myphotolibrary.core.Source
import io.github.guidoaltieri.myphotolibrary.core.basename

/**
 * Nome della cartella: quello mostrato dall'app che la fornisce, altrimenti ricavato dall'indirizzo.
 * Se è solo un codice (alcune app cloud danno alla cartella principale un identificativo), si usa il
 * nome dell'app («Proton Drive»).
 */
fun treeName(ctx: android.content.Context, uri: Uri): String {
    val name = io.github.guidoaltieri.myphotolibrary.data.Storage.displayName(ctx, uri) ?: treeIdName(uri)
    if (!isCodeName(name)) return name
    val authority = uri.authority ?: return name
    return try {
        val pm = ctx.packageManager
        pm.resolveContentProvider(authority, 0)?.loadLabel(pm)?.toString()?.takeIf { it.isNotBlank() && !isCodeName(it) }
    } catch (e: Exception) {
        null
    } ?: KNOWN_PROVIDERS.entries.firstOrNull { authority.startsWith(it.key) }?.value ?: name
}

/** Nome dell'app che fornisce le cartelle di [authority] («kDrive», «Internxt»…), null se non si sa. */
fun providerName(ctx: android.content.Context, authority: String): String? = try {
    val pm = ctx.packageManager
    pm.resolveContentProvider(authority, 0)?.applicationInfo?.loadLabel(pm)?.toString()?.takeIf { it.isNotBlank() }
} catch (e: Exception) {
    null
} ?: KNOWN_PROVIDERS.entries.firstOrNull { authority.startsWith(it.key) }?.value

/** App cloud note, se Android non dice il nome dell'app che fornisce la cartella. */
private val KNOWN_PROVIDERS = mapOf(
    "me.proton.android.drive" to "Proton Drive", "com.microsoft.skydrive" to "OneDrive", "com.nextcloud" to "Nextcloud",
    "com.owncloud" to "ownCloud", "com.google.android.apps.docs" to "Google Drive", "com.dropbox" to "Dropbox",
    "com.pcloud" to "pCloud", "mega." to "MEGA", "nz.mega" to "MEGA", "com.box" to "Box", "com.synology" to "Synology Drive",
    "com.icedrive" to "Icedrive", "com.internxt" to "Internxt", "com.infomaniak.drive" to "kDrive", "com.filen" to "Filen", "io.filen" to "Filen", "com.seafile" to "Seafile",
)

/** Un nome che è in realtà un codice (es. 01a0d02f-eb27-77fc-8ee0-f8ddbef797f9). */
fun isCodeName(name: String): Boolean = name.length >= 16 && name.all { it.isDigit() || it in 'a'..'f' || it in 'A'..'F' || it == '-' }

/** Nome ricavato dall'identificativo della cartella (per alcune app è un codice, non il nome). */
fun treeIdName(uri: Uri): String = try {
    val id = DocumentsContract.getTreeDocumentId(uri)
    basename(id.substringAfter(":")).ifEmpty { id.substringBefore(":").ifEmpty { "Cartella" } }
} catch (e: Exception) {
    "Cartella"
}

/**
 * Sorgenti: «Questo dispositivo» (tutte le foto di Android) e cartelle aggiunte (schede SD,
 * chiavette USB, app cloud come kDrive, Nextcloud, OneDrive… se mostrano le cartelle nel
 * selettore di sistema). Scollega, ricollega, rinomina, aggiorna, rimuovi.
 */
@Composable
fun SourcesScreen() {
    val repo = repo()
    val nav = nav()
    val ctx = LocalContext.current
    val sources = load(initial = emptyList<Source>()) { repo.lib.sources() }
    val counts = load(initial = emptyMap<Long, Int>()) { repo.lib.sourceCounts() }
    val cv by repo.clouds.version.collectAsState()
    val accounts = remember(cv) { repo.clouds.accounts() }
    var rename by remember { mutableStateOf<Source?>(null) }
    var remove by remember { mutableStateOf<Source?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            try {
                ctx.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            } catch (e: Exception) {
                try { ctx.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (e2: Exception) {}
            }
            repo.io {
                val id = repo.lib.addSource("folder", treeName(ctx, uri), uri.toString(), uri.authority ?: "")
                repo.scan(listOf(id))
            }
        }
    }
    Scaffold(topBar = {
        Bar("Cloud e cartelle", onBack = { nav.back() }) {
            TextButton(onClick = { repo.scan(full = false) }) { Text("Aggiorna") }
        }
    }) { pad ->
        LazyColumn(Modifier.padding(pad), contentPadding = PaddingValues(bottom = 24.dp)) {
            item {
                Panel {
                    sources.forEach { s ->
                        var menu by remember { mutableStateOf(false) }
                        ListItem(
                            headlineContent = { Text(s.name) },
                            supportingContent = {
                                Text(listOfNotNull(Fmt.count((counts[s.id] ?: 0).toLong(), "elemento", "elementi"),
                                    s.lastScan?.let { "aggiornata ${Fmt.relativeDay(it).lowercase()} alle ${Fmt.time(it)}" },
                                    if (!s.enabled) "scollegata" else null).joinToString(" · "))
                            },
                            leadingContent = { SourceBadge(s) },
                            trailingContent = {
                                Box {
                                    IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, "Altro") }
                                    DropdownMenu(menu, { menu = false }) {
                                        DropdownMenuItem({ Text("Aggiorna") }, { menu = false; repo.scan(listOf(s.id)) })
                                        DropdownMenuItem({ Text("Rileggi tutto") }, { menu = false; repo.scan(listOf(s.id), full = true) })
                                        DropdownMenuItem({ Text(if (s.enabled) "Scollega" else "Ricollega") }, {
                                            menu = false; repo.io { repo.lib.setSourceEnabled(s.id, !s.enabled) }; if (!s.enabled) repo.scan(listOf(s.id))
                                        })
                                        DropdownMenuItem({ Text("Rinomina…") }, { menu = false; rename = s })
                                        if (s.kind != "device") DropdownMenuItem({ Text("Rimuovi…") }, { menu = false; remove = s })
                                    }
                                }
                            },
                            modifier = Modifier.clickable { nav.go(Screen.Grid("source:${s.id}", s.name)) },
                        )
                    }
                }
            }
            if (accounts.isNotEmpty()) item {
                SectionTitle("Account cloud")
                Panel { accounts.forEach { a -> AccountRow(a) } }
            }
            item {
                SectionTitle("Aggiungi")
                Panel {
                    ListItem(headlineContent = { Text("Collega un cloud") }, supportingContent = { Text("Google Drive, OneDrive, Dropbox, Proton, kDrive, Nextcloud, NAS…") },
                        leadingContent = { Badge(Icons.Rounded.Cloud, Color(0xFF4453D6)) }, modifier = Modifier.clickable { nav.go(Screen.Clouds) })
                    ListItem(headlineContent = { Text("Una cartella del telefono") }, supportingContent = { Text("Scheda SD, chiavetta USB o la cartella di un'altra app") },
                        leadingContent = { Badge(Icons.Rounded.Add, Color(0xFF6B7085)) }, modifier = Modifier.clickable { picker.launch(null) })
                    ListItem(headlineContent = { Text("iCloud Foto") }, supportingContent = { Text("Copia le foto di iCloud in una di queste cartelle") },
                        leadingContent = { Badge(Icons.Rounded.Cloud, Color(0xFF3B9CF5)) }, modifier = Modifier.clickable { nav.go(Screen.ICloud) })
                    ListItem(headlineContent = { Text("Google Foto") }, supportingContent = { Text("Copia le foto di Google in una di queste cartelle") },
                        leadingContent = { Badge(Icons.Rounded.Cloud, Color(0xFF34A06B)) }, modifier = Modifier.clickable { nav.go(Screen.GooglePhotos) })
                }
            }
            item { LogButton(repo.icloud) }
            item {
                Text("Le cartelle aggiunte sono lette senza essere copiate. Scollega nasconde le foto di una sorgente senza dimenticarla; " +
                        "Rimuovi la toglie dalla fototeca (i file non vengono toccati). Una cartella vuota o non raggiungibile non svuota mai la fototeca.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp))
            }
        }
    }
    rename?.let { s -> TextDialog("Rinomina", s.name, onDismiss = { rename = null }) { t -> repo.io { repo.lib.renameSource(s.id, t) } } }
    remove?.let { s ->
        ConfirmDialog("Rimuovi «${s.name}»", "Le foto di questa cartella spariscono dalla fototeca (con album e modifiche). I file restano dove sono.", "Rimuovi",
            { remove = null }) {
            repo.io { forgetSource(repo, s)
            }
        }
    }
}

/** Toglie una sorgente dalla fototeca; i file restano dove sono. */
private fun forgetSource(repo: io.github.guidoaltieri.myphotolibrary.data.Repo, s: Source) {
    // era la destinazione di iCloud Foto o Google Foto: la copia si ferma finché non se ne sceglie un'altra
    if (repo.icloud.destSource == s.id) {
        repo.icloud.stop()
        repo.icloud.destSource = -1
    }
    if (repo.google.destSource == s.id) {
        repo.google.stop()
        repo.google.destSource = -1
    }
    repo.lib.removeSource(s.id)
    try { repo.ctx.contentResolver.releasePersistableUriPermission(Uri.parse(s.path), Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (e: Exception) {}
}

/** Un account collegato: altre cartelle da aggiungere, o scollegarlo. */
@Composable
private fun AccountRow(a: CloudManager.Account) {
    val repo = repo()
    val nav = nav()
    var menu by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    ListItem(headlineContent = { Text(a.label) }, supportingContent = { Text("Tocca per aggiungere un'altra cartella") }, leadingContent = { CloudBadge(a.provider) },
        trailingContent = {
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, "Altro") }
                DropdownMenu(menu, { menu = false }) { DropdownMenuItem({ Text("Scollega l'account…") }, { menu = false; confirm = true }) }
            }
        }, modifier = Modifier.clickable { nav.go(Screen.CloudFolder(a.remote)) })
    if (confirm) ConfirmDialog("Scollega ${a.label}", "L'accesso viene cancellato dal telefono e le sue cartelle spariscono dalla fototeca (con album e modifiche). I file sul cloud non vengono toccati.",
        "Scollega", { confirm = false }) {
        repo.io {
            repo.lib.sources().filter { it.provider == CloudManager.AUTHORITY && CloudManager.parse(Uri.parse(it.path)).first == a.remote }.forEach { forgetSource(repo, it) }
            repo.clouds.disconnect(a.remote)
        }
    }
}

/** Preferenze: aspetto, luoghi, volti, file, presentazione, informazioni. */
@Composable
fun SettingsScreen() {
    val repo = repo()
    val nav = nav()
    val ctx = LocalContext.current
    val theme by repo.settings.theme.flow.collectAsState()
    val places by repo.settings.placeNames.flow.collectAsState()
    val write by repo.settings.writeFiles.flow.collectAsState()
    val faces by repo.settings.faces.flow.collectAsState()
    val slide by repo.settings.slideSeconds.flow.collectAsState()
    Scaffold(topBar = { Bar("Preferenze", onBack = { nav.back() }) }) { pad ->
        LazyColumn(Modifier.padding(pad), contentPadding = PaddingValues(bottom = 32.dp)) {
            item { SectionTitle("Aspetto") }
            item {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp).selectableGroup(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    for ((k, l) in listOf("system" to "Sistema", "light" to "Chiaro", "dark" to "Scuro", "black" to "Nero")) ThemeCard(k, l, theme == k, Modifier.weight(1f)) { repo.settings.theme.value = k }
                }
            }
            item { SectionTitle("Luoghi") }
            item { Panel {
                ListItem(headlineContent = { Text("Nomi dei luoghi da OpenStreetMap") },
                    supportingContent = { Text("Vengono inviate solo coordinate arrotondate a ~1 km (Nominatim). Senza, i luoghi sono indicati con le coordinate.") },
                    trailingContent = { Switch(places, { repo.settings.placeNames.value = it; if (it) repo.background() }) })
                ListItem(headlineContent = { Text("Ricalcola i nomi dei luoghi") }, modifier = Modifier.clickable {
                    repo.io { repo.lib.clearPlaceNames(); repo.background() }
                })
            } }
            item { SectionTitle("Persone") }
            item { Panel {
                ListItem(headlineContent = { Text("Riconoscimento dei volti") },
                    supportingContent = { Text(if (repo.faces.modelsReady()) "Modelli presenti. Le foto nuove vengono analizzate sul telefono."
                    else "I modelli (circa 40 MB) vengono scaricati alla prima analisi da Persone.") },
                    trailingContent = { Switch(faces, { repo.settings.faces.value = it }) })
            } }
            item { SectionTitle("File") }
            item { Panel {
                ListItem(headlineContent = { Text("Scrivi le modifiche anche nei file") },
                    supportingContent = { Text("Data e posizione modificate vengono scritte nell'EXIF (JPEG, PNG, WebP, DNG) senza ricomprimere le foto. " +
                            "Android chiede il permesso per i file di altre app.") },
                    trailingContent = { Switch(write, { repo.settings.writeFiles.value = it }) })
                ListItem(headlineContent = { Text("Scrivi data e luogo nei file") },
                    supportingContent = { Text("Scrive i valori attuali della fototeca, ad esempio per correzioni fatte prima di attivare la scrittura.") },
                    modifier = Modifier.clickable {
                        repo.io {
                            val prev = repo.settings.writeFiles.value
                            repo.settings.writeFiles.value = true
                            val ids = repo.lib.db.query("SELECT id FROM media WHERE instr(user, ',taken,') > 0 OR instr(user, ',lat,') > 0").mapNotNull { it["id"] as? Long }
                            repo.writeToFiles(ids, date = true, location = true)
                            repo.settings.writeFiles.value = prev
                        }
                    })
                if (android.os.Build.VERSION.SDK_INT >= 31) ListItem(headlineContent = { Text("Gestione dei contenuti multimediali") },
                    supportingContent = { Text(if (repo.canManageMedia()) "Consentita: eliminazioni e modifiche senza conferme ripetute."
                    else "Permetti all'app di eliminare e modificare le foto senza chiedere conferma ogni volta.") },
                    modifier = Modifier.clickable {
                        repo.launch(Intent(AndroidSettings.ACTION_REQUEST_MANAGE_MEDIA, Uri.parse("package:${ctx.packageName}")))
                    })
            } }
            item { SectionTitle("Presentazione") }
            item { Panel {
                Column(Modifier.padding(horizontal = 16.dp)) {
                    Text("Durata di ogni foto: $slide secondi")
                    Slider(slide.toFloat(), { repo.settings.slideSeconds.value = it.toInt() }, valueRange = 2f..10f, steps = 7)
                }
            } }
            item { SectionTitle("Manutenzione") }
            item { Panel {
                ListItem(headlineContent = { Text("Rileggi tutta la fototeca") }, supportingContent = { Text("Rilegge i metadati di tutti i file.") },
                    modifier = Modifier.clickable { repo.scan(full = true) })
                ListItem(headlineContent = { Text("Svuota la cache") }, supportingContent = { Text("Miniature dei cloud, file temporanei di esportazioni e Live Photo.") },
                    modifier = Modifier.clickable {
                        repo.exporter.clearCache()
                        repo.clouds.clearThumbs()
                        ctx.cacheDir.resolve("motion").listFiles()?.forEach { it.delete() }
                        repo.say("Cache svuotata")
                    })
            } }
            updateSettings(repo)
            item { SectionTitle("Informazioni") }
            item {
                Text("MyPhotoLibrary ${io.github.guidoaltieri.myphotolibrary.BuildConfig.VERSION_NAME}: la fototeca di ArchPhotos per Android.\n\n" +
                        "Mappe © OpenStreetMap contributors. Nomi dei luoghi: OpenStreetMap Nominatim. Elenco dei luoghi per i suggerimenti: " +
                        "GeoNames (CC BY 4.0). Riconoscimento dei volti: OpenCV (YuNet, SFace).",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(16.dp))
            }
        }
    }
}

/** Anteprima di un tema: una piccola pagina con le foto. */
@Composable
private fun ThemeCard(key: String, label: String, on: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val dark = androidx.compose.foundation.isSystemInDarkTheme()
    val c = schemeOf(key, key != "light" && (key != "system" || dark))
    Column(modifier.selectable(on, role = Role.RadioButton, onClick = onClick), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.fillMaxWidth().aspectRatio(0.66f).background(c.background, MaterialTheme.shapes.medium)
            .border(if (on) 3.dp else 1.dp, if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, MaterialTheme.shapes.medium).padding(9.dp),
            verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Box(Modifier.fillMaxWidth(0.6f).height(7.dp).background(c.onSurface, CircleShape))
            for (row in listOf(0xFFFFB300 to 0xFFEC407A, 0xFF29B6F6 to 0xFF5C6BC0)) Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                for (x in listOf(row.first, row.second)) Box(Modifier.weight(1f).fillMaxHeight().background(Color(x), RoundedCornerShape(6.dp)))
            }
            Box(Modifier.fillMaxWidth().height(12.dp).background(c.surfaceContainerHighest, CircleShape))
        }
        Text(label, style = MaterialTheme.typography.labelLarge, color = if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(top = 8.dp))
    }
}
