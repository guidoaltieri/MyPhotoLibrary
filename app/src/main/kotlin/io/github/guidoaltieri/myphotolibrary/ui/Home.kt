package io.github.guidoaltieri.myphotolibrary.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CloudQueue
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.PhotoAlbum
import androidx.compose.material.icons.rounded.PhotoLibrary
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.guidoaltieri.myphotolibrary.core.Fmt

private val TABS = listOf("Libreria" to Icons.Rounded.PhotoLibrary, "Per te" to Icons.Rounded.AutoAwesome,
    "Raccolte" to Icons.Rounded.PhotoAlbum, "Cerca" to Icons.Rounded.Search)

/** Schermata principale con le quattro sezioni; le foto scorrono sotto la barra di navigazione. */
@Composable
fun HomeScreen(hasPermission: Boolean, onRequestPermission: () -> Unit) {
    val repo = repo()
    val nav = nav()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val sel = rememberSelection()
    val actions = rememberActions()
    var menu by remember { mutableStateOf(false) }
    val task by repo.task.collectAsState()
    val counts = load(initial = 0 to 0, cache = "counts") { repo.lib.count("library") }
    val expired = load(initial = emptyList<Long>()) { repo.expired() }
    val tabs = rememberSaveableStateHolder()
    fun open(i: Int) { sel.clear(); tab = i }
    BackHandler(sel.active) { sel.clear() }
    BackHandler(tab != 0 && !sel.active && nav.stack.size == 1) { open(0) }
    Scaffold(
        topBar = {
            if (sel.active) SelectionTopBar(sel, emptyList())
            else Bar(TABS[tab].first, if (tab == 0) Fmt.items(counts.first.toLong(), counts.second.toLong()) else "", big = true) {
                IconButton(onClick = { nav.go(Screen.Clouds) }) { Icon(Icons.Rounded.CloudQueue, "Cloud") }
                Box {
                    IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, "Menu") }
                    DropdownMenu(menu, { menu = false }) {
                        DropdownMenuItem({ Text("Aggiorna la fototeca") }, { menu = false; repo.scan() }, leadingIcon = { Icon(Icons.Rounded.Refresh, null) })
                        DropdownMenuItem({ Text("Importa…") }, { menu = false; nav.go(Screen.Import) }, leadingIcon = { Icon(Icons.Rounded.Download, null) })
                        DropdownMenuItem({ Text("Nuovo album…") }, { menu = false; nav.go(Screen.Albums(null, "Album")) }, leadingIcon = { Icon(Icons.Rounded.PhotoAlbum, null) })
                        DropdownMenuItem({ Text("Cloud e cartelle") }, { menu = false; nav.go(Screen.Sources) }, leadingIcon = { Icon(Icons.Rounded.CloudQueue, null) })
                        DropdownMenuItem({ Text("Preferenze") }, { menu = false; nav.go(Screen.Settings) }, leadingIcon = { Icon(Icons.Rounded.Settings, null) })
                    }
                }
            }
        },
        bottomBar = {
            if (sel.active) SelectionActions("library", sel, actions)
            else NavBar(tab, ::open)
        },
    ) { pad ->
        Column(Modifier.padding(top = pad.calculateTopPadding()).fillMaxSize()) {
            AnimatedVisibility(task != null) {
                val shown = remember { mutableStateOf(task) }.also { s -> task?.let { s.value = it } }.value
                if (shown != null) Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(if (shown.total > 0) "${shown.label} · ${Fmt.thousands(shown.done.toLong())}/${Fmt.thousands(shown.total.toLong())}" else shown.label,
                        style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                        overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    if (shown.total > 0) LinearProgressIndicator(progress = { shown.done.toFloat() / shown.total }, modifier = Modifier.widthIn(max = 96.dp))
                    else LinearProgressIndicator(Modifier.widthIn(max = 96.dp))
                }
            }
            if (!hasPermission) Card(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
                Column(Modifier.padding(20.dp)) {
                    Text("Accesso alle foto", style = MaterialTheme.typography.titleMedium)
                    Text("Per mostrare le foto e i video del telefono serve il permesso di accesso. Puoi anche usare solo i tuoi cloud o alcune cartelle.",
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp))
                    Button(onClick = onRequestPermission, modifier = Modifier.padding(top = 12.dp)) { Text("Consenti l'accesso") }
                }
            }
            AnimatedVisibility(expired.isNotEmpty() && tab == 0 && !sel.active) {
                Card(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp)) {
                    Row(Modifier.padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("${Fmt.count(expired.size.toLong(), "elemento eliminato", "elementi eliminati")} da più di 30 giorni",
                            style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                        TextButton(onClick = { repo.io { repo.purge(expired) } }) { Text("Elimina") }
                    }
                }
            }
            val bottom = pad.calculateBottomPadding()
            AnimatedContent(tab, Modifier.weight(1f), transitionSpec = { fadeIn(tween(180)) togetherWith fadeOut(tween(120)) }, label = "sezione") { t ->
                tabs.SaveableStateProvider(t) {
                    when (t) {
                        0 -> LibraryTab(sel, bottom)
                        1 -> MemoriesTab(bottom)
                        2 -> CollectionsTab(bottom)
                        else -> SearchTab(sel, bottom)
                    }
                }
            }
        }
    }
    ActionDialogs(actions) { sel.clear() }
}

/** Barra di navigazione sospesa sopra le foto. */
@Composable
private fun NavBar(tab: Int, onTab: (Int) -> Unit) {
    Box(Modifier.fillMaxWidth().navigationBarsPadding().padding(start = 16.dp, end = 16.dp, bottom = 10.dp), contentAlignment = Alignment.Center) {
        Surface(Modifier.widthIn(max = 480.dp).fillMaxWidth(), shape = CircleShape, color = MaterialTheme.colorScheme.surfaceContainer,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant), shadowElevation = 6.dp) {
            Row(Modifier.padding(6.dp).selectableGroup()) {
                TABS.forEachIndexed { i, (label, icon) -> NavItem(label, icon, tab == i, Modifier.weight(1f)) { onTab(i) } }
            }
        }
    }
}

@Composable
private fun NavItem(label: String, icon: ImageVector, on: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val bg by animateColorAsState(if (on) MaterialTheme.colorScheme.primaryContainer else Color.Transparent, label = "sfondo")
    val fg by animateColorAsState(if (on) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant, label = "testo")
    Column(modifier.clip(CircleShape).background(bg).selectable(on, role = Role.Tab, onClick = onClick).padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Icon(icon, null, Modifier.size(24.dp), tint = fg)
        Text(label, color = fg, style = MaterialTheme.typography.labelSmall, maxLines = 1)
    }
}

private data class Place(val depth: Int, val screen: Screen)

/**
 * Contenuto della pila di navigazione. Ogni schermata conserva il suo stato (posizione nella griglia,
 * scheda aperta…) finché resta nella pila: tornando indietro si ritrova il punto di prima.
 */
@Composable
fun AppContent(hasPermission: Boolean, onRequestPermission: () -> Unit) {
    val nav = nav()
    val states = rememberSaveableStateHolder()
    val used = remember { mutableSetOf<Pair<Int, String>>() }
    LaunchedEffect(nav.stack.size) { used.filter { it.first > nav.stack.size }.forEach { states.removeState("${it.first}${it.second}"); used.remove(it) } }
    AnimatedContent(Place(nav.stack.size, nav.top), Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), transitionSpec = {
        val photo = targetState.screen is Screen.Viewer || initialState.screen is Screen.Viewer
        val forward = targetState.depth >= initialState.depth
        if (photo) (fadeIn(tween(200)) + scaleIn(tween(200), if (forward) 0.94f else 1f)) togetherWith fadeOut(tween(160))
        else (fadeIn(tween(220)) + slideInHorizontally(tween(260)) { if (forward) it / 8 else -it / 8 }) togetherWith
            (fadeOut(tween(140)) + slideOutHorizontally(tween(260)) { if (forward) -it / 8 else it / 8 })
    }, contentKey = { it.depth to it.screen.hashCode() }, label = "schermata") { place ->
        val name = place.screen.hashCode().toString()
        used += place.depth to name
        states.SaveableStateProvider("${place.depth}$name") { ScreenContent(place.screen, hasPermission, onRequestPermission) }
    }
}

@Composable
private fun ScreenContent(s: Screen, hasPermission: Boolean, onRequestPermission: () -> Unit) {
    when (s) {
        Screen.Home -> HomeScreen(hasPermission, onRequestPermission)
        is Screen.Grid -> GridScreen(s.view, s.title, s.query)
        is Screen.Ids -> IdsScreen(s.ids, s.title, s.subtitle)
        is Screen.Viewer -> ViewerScreen(s.ids, s.index, s.view)
        is Screen.Editor -> EditorScreen(s.id)
        is Screen.Memory -> MemoryScreen(s.key)
        is Screen.Slideshow -> SlideshowScreen(s.ids, s.title)
        is Screen.Albums -> AlbumsScreen(s.parent, s.title)
        is Screen.Album -> AlbumScreen(s.id)
        is Screen.SmartEditor -> SmartEditorScreen(s.albumId, s.initialQuery)
        Screen.People -> PeopleScreen()
        is Screen.Person -> PersonScreen(s.id)
        Screen.Places -> PlacesScreen()
        Screen.Duplicates -> DuplicatesScreen()
        Screen.Imports -> ImportsScreen()
        Screen.Suggestions -> SuggestionsScreen()
        Screen.Sources -> SourcesScreen()
        Screen.Settings -> SettingsScreen()
        Screen.Import -> ImportScreen()
        Screen.ICloud -> ICloudScreen()
        Screen.GooglePhotos -> GooglePhotosScreen()
        Screen.Clouds -> CloudsScreen()
        is Screen.CloudLogin -> CloudLoginScreen(s.provider)
        is Screen.CloudFolder -> CloudFolderScreen(s.remote, s.path, s.archives)
    }
}
