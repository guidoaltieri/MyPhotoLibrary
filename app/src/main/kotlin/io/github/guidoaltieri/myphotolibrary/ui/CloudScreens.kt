package io.github.guidoaltieri.myphotolibrary.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.CreateNewFolder
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.core.Rclone
import io.github.guidoaltieri.myphotolibrary.core.basename
import io.github.guidoaltieri.myphotolibrary.core.dirname
import io.github.guidoaltieri.myphotolibrary.data.CloudLogin
import io.github.guidoaltieri.myphotolibrary.data.CloudManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** I servizi che si possono collegare: prima i più usati, poi gli altri e i server propri. */
@Composable
fun CloudsScreen() {
    val repo = repo()
    val nav = nav()
    val v by repo.clouds.version.collectAsState()
    val accounts = remember(v) { repo.clouds.accounts() }
    Scaffold(topBar = { Bar("Cloud", "${Clouds.ALL.size} servizi", onBack = { nav.back() }) }) { pad ->
        LazyVerticalGrid(GridCells.Adaptive(156.dp), Modifier.padding(top = pad.calculateTopPadding()).fillMaxSize(),
            contentPadding = PaddingValues(16.dp, 0.dp, 16.dp, pad.calculateBottomPadding() + 24.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            fun title(text: String) = item(span = { GridItemSpan(maxLineSpan) }) {
                Text(text, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(start = 4.dp, top = 14.dp, bottom = 2.dp))
            }
            if (accounts.isNotEmpty()) {
                title("Collegati")
                items(accounts, key = { it.remote }, span = { GridItemSpan(maxLineSpan) }) { a ->
                    Card(Modifier.fillMaxWidth()) {
                        ListItem({ Text(a.label) }, Modifier.clickable { nav.go(Screen.CloudFolder(a.remote)) },
                            supportingContent = { Text("Aggiungi una cartella alla fototeca") }, leadingContent = { CloudBadge(a.provider) },
                            trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) })
                    }
                }
            }
            for ((name, list) in listOf("I più usati" to Clouds.ALL.filter { it.popular },
                "Altri servizi" to Clouds.ALL.filter { !it.popular && (it.login == Clouds.Login.BROWSER || it.login == Clouds.Login.PASSWORD) },
                "Il tuo server o NAS" to Clouds.ALL.filter { !it.popular && it.login == Clouds.Login.SERVER },
                "Archiviazione S3 e simili" to Clouds.ALL.filter { !it.popular && it.login == Clouds.Login.KEYS })) {
                if (list.isEmpty()) continue
                title(name)
                items(list, key = { it.id }) { p ->
                    Card(Modifier.clip(MaterialTheme.shapes.large).clickable { nav.go(Screen.CloudLogin(p.id)) }) {
                        Row(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            CloudBadge(p, 42.dp)
                            Text(p.name, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) {
                Text("Le foto restano sul cloud: sul telefono si salvano solo le miniature. Gli accessi sono cifrati e non lasciano questo telefono.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(4.dp, 16.dp))
            }
        }
    }
}

/** Accesso a un servizio: dati richiesti, browser se serve, domande del servizio, poi la scelta della cartella. */
@Composable
fun CloudLoginScreen(id: String) {
    val repo = repo()
    val nav = nav()
    val p = Clouds.byId(id) ?: return
    val login = repo.cloudLogin
    val state by login.state.collectAsState()
    val values = remember { mutableStateMapOf<String, String>().apply { p.fields.forEach { if (it.default.isNotEmpty()) put(it.option, it.default) } } }
    var problem by remember { mutableStateOf<String?>(null) }
    val busy = state is CloudLogin.State.Working || state is CloudLogin.State.Browser || state is CloudLogin.State.Asking
    DisposableEffect(id) { onDispose { if (nav.stack.none { it is Screen.CloudLogin }) login.cancel() } }
    LaunchedEffect(state) {
        val s = state
        if (s is CloudLogin.State.Done && s.account.provider.id == id) {
            login.state.value = CloudLogin.State.Idle
            nav.replace(Screen.CloudFolder(s.account.remote))
        }
    }
    Scaffold(topBar = { Bar("Collega ${p.name}", onBack = { nav.back() }) }) { pad ->
        Column(Modifier.padding(pad).imePadding().fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp), modifier = Modifier.padding(vertical = 8.dp)) {
                CloudBadge(p, 64.dp)
                Text(when (p.login) {
                    Clouds.Login.BROWSER -> "Si apre il sito di ${p.name}: accedi lì e consenti l'accesso. La password non passa dall'app."
                    Clouds.Login.PASSWORD -> "Gli accessi vengono salvati cifrati su questo telefono."
                    Clouds.Login.SERVER -> "Inserisci l'indirizzo e i dati di accesso."
                    Clouds.Login.KEYS -> "Crea una coppia di chiavi nel pannello del servizio, con accesso in lettura e scrittura."
                }, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
            }
            if (p.note.isNotEmpty()) Card(Modifier.fillMaxWidth()) { Text(p.note, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(16.dp)) }
            p.fields.forEach { f -> CloudField(f, values[f.option] ?: "", !busy) { values[f.option] = it; problem = null } }
            (problem ?: (state as? CloudLogin.State.Failed)?.message)?.let {
                Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
            }
            when (val s = state) {
                is CloudLogin.State.Browser -> {
                    Text("In attesa dell'accesso nel browser. Quando hai finito, torna qui.", style = MaterialTheme.typography.bodyMedium)
                    LinearProgressIndicator(Modifier.fillMaxWidth())
                    TextButton(onClick = { login.openBrowser(s.link) }) { Text("Apri di nuovo il browser") }
                }
                CloudLogin.State.Working -> {
                    Text("Collegamento a ${p.name}…", style = MaterialTheme.typography.bodyMedium)
                    LinearProgressIndicator(Modifier.fillMaxWidth())
                }
                else -> {}
            }
            if (busy) TextButton(onClick = { login.cancel() }) { Text("Annulla") }
            else Button(onClick = {
                problem = Clouds.validate(p, values)
                if (problem == null) login.start(p, values.toMap())
            }, modifier = Modifier.fillMaxWidth(), contentPadding = PaddingValues(16.dp)) {
                Text(if (p.login == Clouds.Login.BROWSER) "Accedi nel browser" else "Collega")
            }
        }
    }
    (state as? CloudLogin.State.Asking)?.let { s -> QuestionDialog(s.question, { login.cancel() }) { login.reply(it) } }
}

@Composable
private fun CloudField(f: Clouds.Field, value: String, enabled: Boolean, onChange: (String) -> Unit) {
    if (f.choices.isNotEmpty()) {
        Column {
            Text(f.label, style = MaterialTheme.typography.titleSmall)
            f.choices.forEach { (k, l) ->
                Row(Modifier.fillMaxWidth().clickable(enabled) { onChange(k) }, verticalAlignment = Alignment.CenterVertically) {
                    RadioButton(value == k, { onChange(k) }, enabled = enabled); Text(l)
                }
            }
        }
        return
    }
    var visible by remember { mutableStateOf(false) }
    OutlinedTextField(value, onChange, Modifier.fillMaxWidth(), enabled = enabled, singleLine = true, shape = MaterialTheme.shapes.medium,
        label = { Text(if (f.required) f.label else "${f.label} (facoltativo)") }, supportingText = if (f.hint.isEmpty()) null else { { Text(f.hint) } },
        visualTransformation = if (f.password && !visible) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = when {
            f.password -> KeyboardType.Password
            f.option == "url" || f.option == "endpoint" -> KeyboardType.Uri
            "mail" in f.label -> KeyboardType.Email
            else -> KeyboardType.Text
        }),
        trailingIcon = if (!f.password) null else { {
            IconButton(onClick = { visible = !visible }) {
                Icon(if (visible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility, if (visible) "Nascondi" else "Mostra")
            }
        } })
}

/** Domanda del servizio durante il collegamento (es. quale disco di OneDrive usare). */
@Composable
private fun QuestionDialog(q: Rclone.Question, onCancel: () -> Unit, onAnswer: (String) -> Unit) {
    var text by remember(q) { mutableStateOf(q.default) }
    AlertDialog(onDismissRequest = {}, title = { Text(if (q.choices.isNotEmpty()) "Scegli" else "Serve un'informazione") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                if (q.error.isNotEmpty()) Text(q.error, color = MaterialTheme.colorScheme.error)
                Text(q.help, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(bottom = 8.dp))
                if (q.choices.isEmpty()) OutlinedTextField(text, { text = it }, singleLine = true,
                    visualTransformation = if (q.password) PasswordVisualTransformation() else VisualTransformation.None)
                q.choices.forEach { (k, l) ->
                    Row(Modifier.fillMaxWidth().clickable { text = k }, verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(text == k, { text = k }); Text(l.ifEmpty { k })
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = { onAnswer(text) }) { Text("Continua") } },
        dismissButton = { TextButton(onClick = onCancel) { Text("Annulla") } })
}

/** Cartelle di un account: si entra in quella con le foto e la si aggiunge alla fototeca. */
@Composable
fun CloudFolderScreen(remote: String, start: String, archives: Boolean = false) {
    val repo = repo()
    val nav = nav()
    val account = remember(remote) { repo.clouds.account(remote) } ?: return
    var path by remember { mutableStateOf(start) }
    var reload by remember { mutableIntStateOf(0) }
    var create by remember { mutableStateOf(false) }
    val listing by produceState<Result<List<Rclone.Entry>>?>(null, path, reload) {
        value = null
        value = withContext(Dispatchers.IO) { runCatching { repo.clouds.rclone.list(remote, path) } }
    }
    val dirs = listing?.getOrNull()?.filter { it.isDir }?.sortedBy { it.name.lowercase() }
    var checking by remember { mutableStateOf(false) }
    var same by remember { mutableStateOf<io.github.guidoaltieri.myphotolibrary.core.Source?>(null) }
    fun add(replacing: io.github.guidoaltieri.myphotolibrary.core.Source?) {
        val at = path
        val name = if (at.isEmpty()) account.label else "${basename(at)} · ${account.provider.name}"
        repo.io {
            val id = if (replacing != null) { repo.clouds.takeOver(replacing, remote, at, name); repo.changed(); replacing.id }
            else repo.lib.addSource("folder", name, CloudManager.tree(remote, at).toString(), CloudManager.AUTHORITY)
            repo.scan(listOf(id))
        }
        repo.say(if (replacing != null) "«${replacing.name}» usa ora il collegamento diretto" else "«$name» aggiunta: le foto compaiono man mano")
        // via la galleria dei servizi: si torna da dove si era partiti
        nav.back()
        if (nav.top == Screen.Clouds) nav.back()
    }
    same?.let { s ->
        AlertDialog(onDismissRequest = { same = null }, title = { Text("È già in libreria") },
            text = { Text("Questa sembra la cartella «${s.name}», collegata con l'app del servizio. Vuoi farla passare al collegamento diretto? " +
                "Album, preferiti, date e copie da iCloud restano. Aggiungendola a parte, le foto comparirebbero due volte.") },
            confirmButton = { TextButton(onClick = { same = null; add(s) }) { Text("Passa al diretto") } },
            dismissButton = { TextButton(onClick = { same = null; add(null) }) { Text("Aggiungi a parte") } })
    }
    androidx.activity.compose.BackHandler(path.isNotEmpty()) { path = dirname(path) }
    Scaffold(topBar = {
        Bar(if (path.isEmpty()) account.label else basename(path), if (path.isEmpty()) if (archives) "Scegli la cartella con gli archivi di Takeout" else "Scegli la cartella delle foto" else "${account.label} / $path",
            onBack = { if (path.isEmpty()) nav.back() else path = dirname(path) }) {
            IconButton(onClick = { create = true }) { Icon(Icons.Rounded.CreateNewFolder, "Nuova cartella") }
        }
    }, bottomBar = {
        Box(Modifier.fillMaxWidth().padding(20.dp, 8.dp)) {
            Button(enabled = listing?.isSuccess == true && !checking, modifier = Modifier.fillMaxWidth(), contentPadding = PaddingValues(16.dp), onClick = {
                if (archives) {
                    repo.google.chooseArchives(CloudManager.tree(remote, path).toString())
                    nav.back()
                    return@Button
                }
                checking = true
                repo.io {
                    val found = repo.clouds.sameFolder(remote, path)
                    withContext(Dispatchers.Main) { checking = false; if (found != null) same = found else add(null) }
                }
            }) { Text(if (checking) "Controllo…" else if (path.isEmpty()) "Usa tutto l'account" else "Usa questa cartella") }
        }
    }) { pad ->
        when {
            listing == null -> LinearProgressIndicator(Modifier.padding(pad).fillMaxWidth())
            dirs == null -> Column(Modifier.padding(pad).padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(Clouds.explain(listing?.exceptionOrNull()?.message ?: ""), color = MaterialTheme.colorScheme.error)
                Button(onClick = { reload++ }) { Text("Riprova") }
            }
            else -> LazyColumn(Modifier.padding(pad).fillMaxSize()) {
                val files = listing?.getOrNull().orEmpty().count { !it.isDir && io.github.guidoaltieri.myphotolibrary.core.MediaInfo.isMedia(it.name) }
                item {
                    val zips = listing?.getOrNull().orEmpty().count { !it.isDir && it.name.lowercase().endsWith(".zip") }
                    Text(if (archives) (if (zips > 0) "$zips archivi .zip qui" else "Nessun archivio .zip qui (puoi sceglierla anche prima che arrivino)") else listOfNotNull(if (files > 0) "$files foto e video qui" else null, if (dirs.isEmpty()) "nessuna sottocartella" else null)
                        .joinToString(", ").ifEmpty { "Le sottocartelle sono comprese" }.replaceFirstChar(Char::uppercase),
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(20.dp, 4.dp, 20.dp, 8.dp))
                }
                items(dirs, key = { it.path }) { d ->
                    ListItem({ Text(d.name) }, Modifier.clickable { path = d.path },
                        leadingContent = { Icon(Icons.Rounded.Folder, null, tint = MaterialTheme.colorScheme.primary) },
                        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) })
                }
            }
        }
    }
    if (create) TextDialog("Nuova cartella", confirm = "Crea", onDismiss = { create = false }) { name ->
        repo.io {
            val full = listOf(path, name.replace('/', '-')).filter { it.isNotEmpty() }.joinToString("/")
            try {
                repo.clouds.rclone.mkdir(remote, full)
                withContext(Dispatchers.Main) { path = full }
            } catch (e: Exception) {
                repo.say(Clouds.explain(e.message ?: ""))
            }
        }
    }
}
