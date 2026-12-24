package io.github.guidoaltieri.myphotolibrary.ui

import androidx.compose.foundation.background
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.PhotoLibrary
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.MotionPhotosOn
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import io.github.guidoaltieri.myphotolibrary.core.Item
import io.github.guidoaltieri.myphotolibrary.data.Thumb
import io.github.guidoaltieri.myphotolibrary.data.refresh
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/**
 * Dati letti dalla fototeca in background, ricaricati a ogni modifica (repo.version). Con [cache] tornando alla
 * schermata si rivedono subito gli ultimi dati, mentre si rileggono.
 */
@Composable
fun <T> load(vararg keys: Any?, initial: T, cache: String? = null, block: suspend () -> T): T {
    val repo = repo()
    @Suppress("UNCHECKED_CAST")
    val state = produceState(cache?.let { repo.lastShown.get(it) as T? } ?: initial, *keys, cache) {
        repo.version.refresh {
            value = withContext(Dispatchers.IO) {
                try {
                    block().also { v -> if (cache != null && v != null) repo.lastShown.put(cache, v) }
                } catch (e: Exception) {
                    repo.say(e.message ?: e.javaClass.simpleName)
                    value
                }
            }
        }
    }
    return state.value
}

/**
 * Quando a un elenco si aggiungono elementi prima di quelli sullo schermo, la vista resta sullo stesso elemento.
 * [first]: indice e scostamento del primo elemento visibile.
 */
@Composable
fun <T> KeepPlace(list: List<T>, id: (T) -> Any, first: () -> Pair<Int, Int>, jump: (Int, Int) -> Unit) {
    val before = remember { arrayOf(list) }
    remember(list) {
        val old = before[0]
        before[0] = list
        if (old !== list) androidx.compose.runtime.snapshots.Snapshot.withoutReadObservation {
            val (i, offset) = first()
            old.getOrNull(i)?.let(id)?.let { key ->
                if (list.getOrNull(i)?.let(id) != key) list.indexOfFirst { id(it) == key }.let { if (it >= 0) jump(it, offset) }
            }
        }
    }
}

@Composable
fun ThumbImage(item: Item, modifier: Modifier = Modifier, size: Int = 256, crop: Boolean = true) {
    RetryImage(Thumb(item, size), item.name, modifier.background(MaterialTheme.colorScheme.surfaceVariant), if (crop) ContentScale.Crop else ContentScale.Fit)
}

/** Immagine che, se non arriva (rete assente, cloud occupato), si richiede da sola finché è sullo schermo. */
@Composable
fun RetryImage(model: Any, description: String?, modifier: Modifier, scale: ContentScale) {
    var attempt by remember(model) { mutableIntStateOf(0) }
    var failed by remember(model) { mutableStateOf(false) }
    val awake by repo().awake.collectAsState()
    var seen by remember(model) { mutableIntStateOf(awake) }
    if (awake != seen) LaunchedEffect(model, awake) {
        seen = awake
        if (failed) { failed = false; attempt++ }
    }
    if (failed && attempt < 5) LaunchedEffect(model, attempt) {
        delay(2_000L shl attempt)
        failed = false
        attempt++
    }
    key(attempt) { AsyncImage(model = model, contentDescription = description, contentScale = scale, modifier = modifier, onError = { failed = true }) }
}

/** Simboli sulle miniature: preferito, video con durata, Live Photo, modificata. */
@Composable
fun ThumbBadges(item: Item, compact: Boolean = false) {
    Box(Modifier.fillMaxSize()) {
        if (item.favorite) Icon(Icons.Rounded.Favorite, null, tint = Color.White,
            modifier = Modifier.align(Alignment.BottomStart).padding(4.dp).size(if (compact) 12.dp else 16.dp))
        Row(Modifier.align(Alignment.BottomEnd).padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
            if (item.edits != null && !compact) Icon(Icons.Rounded.Edit, null, tint = Color.White, modifier = Modifier.size(12.dp))
            if (item.isVideo) {
                if (!compact) Icon(Icons.Rounded.PlayArrow, null, tint = Color.White, modifier = Modifier.size(14.dp))
                Text(Fmt.duration(item.duration), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        if (item.isLive && !compact) Icon(Icons.Rounded.MotionPhotosOn, null, tint = Color.White,
            modifier = Modifier.align(Alignment.TopStart).padding(4.dp).size(14.dp))
    }
}

/** Barra in alto: titolo grande e, sotto, una riga di dettaglio. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Bar(title: String, subtitle: String = "", onBack: (() -> Unit)? = null, big: Boolean = false, actions: @Composable () -> Unit = {}) {
    TopAppBar(
        title = {
            Column {
                Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = if (big) MaterialTheme.typography.headlineLarge else MaterialTheme.typography.titleLarge)
                if (subtitle.isNotEmpty()) Text(subtitle, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        navigationIcon = {
            if (onBack != null) IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Indietro") }
        },
        actions = { actions() },
        expandedHeight = if (big) 76.dp else 64.dp,
        colors = TopAppBarDefaults.topAppBarColors(scrolledContainerColor = MaterialTheme.colorScheme.background),
    )
}

@Composable
fun Empty(title: String, text: String = "", modifier: Modifier = Modifier, icon: ImageVector = Icons.Rounded.PhotoLibrary) {
    Column(modifier.fillMaxSize().padding(40.dp), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(88.dp).background(MaterialTheme.colorScheme.primaryContainer, CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(40.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer)
        }
        Text(title, style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 20.dp))
        if (text.isNotEmpty()) Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center, modifier = Modifier.padding(top = 8.dp))
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: @Composable () -> Unit = {}) {
    Row(modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = 20.dp, end = 12.dp, top = 16.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
        trailing()
    }
}

/** Scheda: un gradino sopra lo sfondo, senza ombre. */
@Composable
fun Card(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier, shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainerLow) { Column(content = content) }
}

/** Gruppo di righe in una scheda, con i margini della pagina. */
@Composable
fun Panel(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) =
    Card(modifier.fillMaxWidth().padding(horizontal = 16.dp)) { Column(Modifier.padding(vertical = 6.dp), content = content) }

/** Riga di un elenco: trasparente, così prende il colore della scheda o della finestra che la contiene. */
@Composable
fun ListItem(headlineContent: @Composable () -> Unit, modifier: Modifier = Modifier, supportingContent: (@Composable () -> Unit)? = null,
             leadingContent: (@Composable () -> Unit)? = null, trailingContent: (@Composable () -> Unit)? = null) =
    androidx.compose.material3.ListItem(headlineContent, modifier, supportingContent = supportingContent, leadingContent = leadingContent,
        trailingContent = trailingContent, colors = ListItemDefaults.colors(containerColor = Color.Transparent))

/** Simbolo bianco su un quadrato colorato. */
@Composable
fun Badge(icon: ImageVector, color: Color, size: Dp = 38.dp) {
    Box(Modifier.size(size).background(color, RoundedCornerShape(size * 0.32f)), contentAlignment = Alignment.Center) {
        Icon(icon, null, Modifier.size(size * 0.56f), tint = Color.White)
    }
}

/** Simbolo di un servizio cloud: colore e iniziali (i loghi sono marchi dei rispettivi proprietari). */
@Composable
fun CloudBadge(p: Clouds.Provider, size: Dp = 38.dp) {
    Box(Modifier.size(size).background(Color(p.color), RoundedCornerShape(size * 0.32f)), contentAlignment = Alignment.Center) {
        Text(p.initials, color = if (Color(p.color).luminance() > 0.45f) Color(0xFF181A26) else Color.White, fontWeight = FontWeight.ExtraBold, fontSize = (size.value * 0.38f).sp)
    }
}

/** Scelta tra poche opzioni, a pillola. */
@Composable
fun <T> Pills(options: List<Pair<T, String>>, selected: T, modifier: Modifier = Modifier, onSelect: (T) -> Unit) {
    Surface(modifier, shape = CircleShape, color = MaterialTheme.colorScheme.surfaceContainerHigh,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant), shadowElevation = 6.dp) {
        Row(Modifier.padding(4.dp).selectableGroup()) {
            options.forEach { (k, l) ->
                val on = k == selected
                val bg by animateColorAsState(if (on) MaterialTheme.colorScheme.primary else Color.Transparent, label = "pillola")
                Text(l, color = if (on) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.labelLarge,
                    modifier = Modifier.clip(CircleShape).background(bg).selectable(on, role = Role.Tab) { onSelect(k) }.padding(horizontal = 16.dp, vertical = 10.dp))
            }
        }
    }
}

@Composable
fun TextDialog(title: String, initial: String = "", label: String = "", confirm: String = "OK", onDismiss: () -> Unit, onOk: (String) -> Unit) {
    var text by remember { mutableStateOf(initial) }
    val focus = remember { FocusRequester() }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { OutlinedTextField(text, { text = it }, label = { if (label.isNotEmpty()) Text(label) }, singleLine = true, modifier = Modifier.focusRequester(focus)) },
        confirmButton = { TextButton(onClick = { onOk(text.trim()); onDismiss() }, enabled = text.isNotBlank()) { Text(confirm) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Annulla") } },
    )
    LaunchedEffect(Unit) { try { focus.requestFocus() } catch (e: Exception) {} }
}

@Composable
fun ConfirmDialog(title: String, text: String, confirm: String, onDismiss: () -> Unit, onOk: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { Text(text) },
        confirmButton = { TextButton(onClick = { onOk(); onDismiss() }) { Text(confirm) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Annulla") } },
    )
}

val Rounded = RoundedCornerShape(20.dp)

fun Modifier.rounded() = this.clip(Rounded)
