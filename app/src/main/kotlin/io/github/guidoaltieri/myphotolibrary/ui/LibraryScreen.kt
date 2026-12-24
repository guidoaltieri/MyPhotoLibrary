package io.github.guidoaltieri.myphotolibrary.ui

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.clip
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.animation.togetherWith
import androidx.compose.animation.scaleIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.core.tween
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.background
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import io.github.guidoaltieri.myphotolibrary.core.Group
import io.github.guidoaltieri.myphotolibrary.core.Item
import io.github.guidoaltieri.myphotolibrary.core.capitalizeFirst

/**
 * Libreria per Anni, Mesi, Giorni e Tutte le foto. Passando da una vista all'altra, in un verso o
 * nell'altro, si resta sul periodo che si stava guardando; gli aggiornamenti non spostano la vista.
 */
@Composable
fun LibraryTab(sel: Selection, bottom: Dp) {
    val repo = repo()
    val level by repo.settings.libraryLevel.flow.collectAsState()
    var focus by rememberSaveable { mutableStateOf<String?>(null) }     // periodo da mostrare dopo il cambio di vista
    val here = remember { arrayOf<() -> String?>({ null }) }            // periodo ora sullo schermo
    fun show(to: String, at: String?) {
        focus = at
        repo.settings.libraryLevel.value = to
    }
    Box(Modifier.fillMaxSize()) {
        AnimatedContent(level, transitionSpec = {
            val inward = LEVELS.indexOfFirst { it.first == targetState } > LEVELS.indexOfFirst { it.first == initialState }
            (fadeIn(tween(220)) + scaleIn(tween(260), if (inward) 0.92f else 1.06f)) togetherWith fadeOut(tween(120))
        }, label = "vista") { l ->
            val space = bottom + if (sel.active) 8.dp else 68.dp
            if (l == "all") AllPhotos(sel, focus, here, space) else Groups(l, focus, here, space, ::show)
        }
        if (!sel.active) Pills(LEVELS, level, Modifier.align(Alignment.BottomCenter).padding(bottom = bottom + 10.dp)) { to ->
            if (to != level) show(to, here[0]())
        }
    }
}

private val LEVELS = listOf("years" to "Anni", "months" to "Mesi", "days" to "Giorni", "all" to "Tutte")

@Composable
private fun NoPhotos() = Empty("Nessuna foto", "Compaiono qui le foto e i video del telefono, delle cartelle e dei cloud che colleghi.")

@Composable
private fun AllPhotos(sel: Selection, focus: String?, here: Array<() -> String?>, bottom: Dp) {
    val repo = repo()
    val nav = nav()
    val shown = repo.timeline.shown.collectAsState().value
    val items = shown?.items
    val cols by repo.settings.columns.flow.collectAsState()
    val state = rememberLazyGridState()
    var placed by rememberSaveable { mutableStateOf(false) }
    if (items == null) return
    if (items.isEmpty()) return NoPhotos()
    fun day(i: Item) = Fmt.dt(i.taken).toLocalDate().toString()
    here[0] = { state.layoutInfo.visibleItemsInfo.let { v -> v.getOrNull(v.size / 2) }?.let { items.getOrNull(it.index) }?.let(::day) }
    KeepPlace(items, { it.id }, { state.firstVisibleItemIndex to state.firstVisibleItemScrollOffset }, state::requestScrollToItem)
    LaunchedEffect(shown.complete) {
        if (placed) return@LaunchedEffect
        val i = focus?.let { f -> items.indexOfFirst { day(it) >= f } } ?: -1
        // tra le foto più recenti il periodo cercato può non esserci ancora
        if (focus != null && i <= 0 && !shown.complete) return@LaunchedEffect
        state.scrollToItem(if (i >= 0) i else items.size - 1)
        placed = true
    }
    MediaGrid(items, sel, onOpen = { i -> nav.go(Screen.Viewer(items.map { it.id }, i, "library")) }, state = state,
        modifier = Modifier.graphicsLayer { alpha = if (placed) 1f else 0f },
        columns = cols, onColumns = { repo.settings.columns.value = it }, contentPadding = PaddingValues(bottom = bottom))
}

@Composable
private fun Groups(level: String, focus: String?, here: Array<() -> String?>, bottom: Dp, show: (String, String?) -> Unit) {
    val repo = repo()
    val nav = nav()
    val shown = repo.timeline.shown.collectAsState().value ?: return
    val groups = shown.groups(level)
    if (groups.isEmpty()) return NoPhotos()
    val state = rememberLazyListState()
    var placed by rememberSaveable { mutableStateOf(false) }
    here[0] = {
        val mid = (state.layoutInfo.viewportStartOffset + state.layoutInfo.viewportEndOffset) / 2
        state.layoutInfo.visibleItemsInfo.firstOrNull { it.offset + it.size >= mid }?.let { groups.getOrNull(it.index) }?.key
    }
    KeepPlace(groups, { it.key }, { state.firstVisibleItemIndex to state.firstVisibleItemScrollOffset }, state::requestScrollToItem)
    LaunchedEffect(shown.complete) {
        if (placed) return@LaunchedEffect
        // il periodo può essere più ampio (dai giorni al mese) o più stretto (dall'anno al suo primo mese)
        val i = focus?.let { f -> groups.indexOfFirst { it.key.startsWith(f) || f.startsWith(it.key) } } ?: -1
        if (focus != null && i <= 0 && !shown.complete) return@LaunchedEffect
        state.scrollToItem(if (i >= 0) i else groups.size - 1)
        placed = true
    }
    LazyColumn(Modifier.graphicsLayer { alpha = if (placed) 1f else 0f }, state, PaddingValues(16.dp, 4.dp, 16.dp, bottom + 8.dp),
        verticalArrangement = Arrangement.spacedBy(if (level == "days") 24.dp else 14.dp)) {
        items(groups, key = { it.key }) { g ->
            when (level) {
                "years" -> GroupCard(g, g.key, Fmt.items(g.photos.toLong(), g.videos.toLong()), { show("months", it.key) }, big = true)
                "months" -> {
                    val d = Fmt.dt(g.start)
                    GroupCard(g, "${Fmt.monthName(d.monthValue).capitalizeFirst()} ${d.year}",
                        listOf(g.places.take(2).joinToString(", "), Fmt.items(g.photos.toLong(), g.videos.toLong())).filter { it.isNotEmpty() }.joinToString(" · "),
                        { show("days", it.key) })
                }
                else -> DayCard(g) { nav.go(Screen.Ids(it.ids, Fmt.dayLong(it.start), it.places.joinToString(", "))) }
            }
        }
    }
}

/** Scheda di un anno o di un mese: mosaico delle foto migliori con il titolo sopra. */
@Composable
private fun GroupCard(g: Group, title: String, subtitle: String, onOpen: (Group) -> Unit, big: Boolean = false) {
    Box(Modifier.fillMaxWidth().aspectRatio(if (big) 1.15f else 1.45f).clip(MaterialTheme.shapes.extraLarge).clickable { onOpen(g) }) {
        val best = g.best
        if (best.size >= 3 && !big) {
            Row(Modifier.fillMaxSize()) {
                ThumbImage(best[0], Modifier.weight(2f).fillMaxSize(), size = 768)
                Column(Modifier.weight(1f).fillMaxSize()) {
                    ThumbImage(best[1], Modifier.weight(1f).fillMaxWidth().padding(start = 2.dp, bottom = 1.dp))
                    ThumbImage(best[2], Modifier.weight(1f).fillMaxWidth().padding(start = 2.dp, top = 1.dp))
                }
            }
        } else best.getOrNull(best.size / 2)?.let { ThumbImage(it, Modifier.fillMaxSize(), size = 1024) }
        Box(Modifier.fillMaxWidth().fillMaxHeight(0.6f).align(Alignment.BottomCenter).background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.7f)))))
        Column(Modifier.align(Alignment.BottomStart).padding(18.dp)) {
            Text(title, color = Color.White, style = if (big) MaterialTheme.typography.displayMedium else MaterialTheme.typography.headlineSmall)
            if (subtitle.isNotEmpty()) Text(subtitle, color = Color.White, style = MaterialTheme.typography.bodyMedium)
        }
    }
}

/** Un giorno: intestazione con data e luoghi, fino a 9 foto migliori, «Mostra tutte». */
@Composable
private fun DayCard(g: Group, onOpen: (Group) -> Unit) {
    val nav = nav()
    Column {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(bottom = 6.dp)) {
            Column(Modifier.weight(1f)) {
                Text(Fmt.relativeDay(g.start), style = MaterialTheme.typography.titleMedium)
                val sub = listOf(g.places.joinToString(", "), Fmt.items(g.photos.toLong(), g.videos.toLong())).filter { it.isNotEmpty() }.joinToString(" · ")
                Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (g.count > g.best.size) TextButton(onClick = { onOpen(g) }) { Text("Mostra tutte") }
        }
        val rows = g.best.chunked(3)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp), modifier = Modifier.rounded()) {
            rows.forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    row.forEach { item ->
                        Box(Modifier.weight(1f).aspectRatio(1f).clickable {
                            nav.go(Screen.Viewer(g.best.map { it.id }, g.best.indexOf(item)))
                        }) {
                            ThumbImage(item, Modifier.fillMaxSize())
                            ThumbBadges(item)
                        }
                    }
                    repeat(3 - row.size) { Box(Modifier.weight(1f)) }
                }
            }
        }
    }
}
