package io.github.guidoaltieri.myphotolibrary.ui

import io.github.guidoaltieri.myphotolibrary.data.CloudManager
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import androidx.compose.foundation.layout.Row
import androidx.compose.material.icons.rounded.Add
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Animation
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.BurstMode
import androidx.compose.material.icons.rounded.CameraFront
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Lightbulb
import androidx.compose.material.icons.rounded.Map
import androidx.compose.material.icons.rounded.MotionPhotosOn
import androidx.compose.material.icons.rounded.Panorama
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PhotoAlbum
import androidx.compose.material.icons.rounded.PhotoCamera
import androidx.compose.material.icons.rounded.PortableWifiOff
import androidx.compose.material.icons.rounded.RawOn
import androidx.compose.material.icons.rounded.Screenshot
import androidx.compose.material.icons.rounded.SlowMotionVideo
import androidx.compose.material.icons.rounded.Smartphone
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Videocam
import androidx.compose.material.icons.rounded.VideoCameraFront
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material.icons.rounded.FaceRetouchingNatural
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import io.github.guidoaltieri.myphotolibrary.core.Album
import io.github.guidoaltieri.myphotolibrary.core.Library
import io.github.guidoaltieri.myphotolibrary.core.Person
import io.github.guidoaltieri.myphotolibrary.core.Source
import io.github.guidoaltieri.myphotolibrary.data.FaceThumb

fun viewIcon(key: String): ImageVector = when (key) {
    "favorites" -> Icons.Rounded.Favorite
    "recents" -> Icons.Rounded.History
    "videos" -> Icons.Rounded.Videocam
    "selfies" -> Icons.Rounded.CameraFront
    "live" -> Icons.Rounded.MotionPhotosOn
    "portrait" -> Icons.Rounded.FaceRetouchingNatural
    "panorama" -> Icons.Rounded.Panorama
    "slomo" -> Icons.Rounded.SlowMotionVideo
    "burst" -> Icons.Rounded.BurstMode
    "animated" -> Icons.Rounded.Animation
    "screenshots" -> Icons.Rounded.Screenshot
    "screenrec" -> Icons.Rounded.VideoCameraFront
    "raw" -> Icons.Rounded.RawOn
    "hidden" -> Icons.Rounded.VisibilityOff
    "deleted" -> Icons.Rounded.Delete
    "edited" -> Icons.Rounded.Edit
    "geotagged" -> Icons.Rounded.Map
    else -> Icons.Rounded.PhotoCamera
}

/**
 * Raccolte (la barra laterale di ArchPhotos): album, persone, luoghi, preferiti, tipi di media,
 * utilità e sorgenti.
 */
@Composable
fun CollectionsTab(bottom: Dp) {
    val repo = repo()
    val nav = nav()
    data class Data(val counts: Map<String, Int>, val albums: List<Album>, val persons: List<Person>, val sources: List<Source>,
                    val sourceCounts: Map<Long, Int>, val imports: Int)
    val d = load(initial = null as Data?, cache = "collections") {
        Data(repo.lib.viewCounts(), repo.lib.albums(), repo.lib.persons().take(12), repo.lib.sources(), repo.lib.sourceCounts(),
            repo.lib.imports().size)
    } ?: return
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    LazyColumn(contentPadding = PaddingValues(bottom = bottom + 24.dp)) {
        item {
            TileGrid(listOf("favorites", "recents", "edited").map { k -> Tile(if (k == "recents") "Recenti" else Library.VIEWS.getValue(k).label, viewIcon(k), viewColor(k), d.counts[k] ?: 0) {
                nav.go(Screen.Grid(k, Library.VIEWS.getValue(k).label)) } } +
                Tile("Mappa", Icons.Rounded.Map, viewColor("geotagged"), d.counts["geotagged"] ?: 0) { nav.go(Screen.Places) })
        }
        item {
            SectionTitle("Album") { TextButton(onClick = { nav.go(Screen.Albums(null, "Album")) }) { Text("Vedi tutti") } }
            if (d.albums.isEmpty()) Text("Crea un album dal menu ⋮ o selezionando delle foto.", Modifier.padding(horizontal = 20.dp), color = muted)
            LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                items(d.albums, key = { it.id }) { a -> AlbumTile(a, Modifier.width(156.dp)) }
            }
        }
        item {
            SectionTitle("Persone") { TextButton(onClick = { nav.go(Screen.People) }) { Text("Vedi tutte") } }
            if (d.persons.isEmpty()) Panel {
                ListItem(headlineContent = { Text("Riconosci le persone") },
                    supportingContent = { Text("I volti vengono analizzati sul telefono, nessuna foto viene inviata.") },
                    leadingContent = { Badge(Icons.Rounded.Person, Color(0xFFE8710A)) }, modifier = Modifier.clickable { nav.go(Screen.People) })
            }
            LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                items(d.persons, key = { it.id }) { p -> PersonTile(p, Modifier.width(84.dp)) }
            }
        }
        item {
            SectionTitle("Tipi di media")
            TileGrid(Library.MEDIA_TYPES.filter { (d.counts[it] ?: 0) > 0 || it == "videos" }.map { k ->
                Tile(Library.VIEWS.getValue(k).label, viewIcon(k), viewColor(k), d.counts[k] ?: 0) { nav.go(Screen.Grid(k, Library.VIEWS.getValue(k).label)) }
            })
        }
        item {
            SectionTitle("Cloud e cartelle") { TextButton(onClick = { nav.go(Screen.Sources) }) { Text("Gestisci") } }
            Panel {
                d.sources.forEach { s ->
                    ListItem(headlineContent = { Text(s.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        supportingContent = if (s.enabled) null else { { Text("Scollegata") } }, leadingContent = { SourceBadge(s) },
                        trailingContent = { Text(Fmt.thousands((d.sourceCounts[s.id] ?: 0).toLong()), color = muted) },
                        modifier = Modifier.clickable { nav.go(Screen.Grid("source:${s.id}", s.name)) })
                }
                ListItem(headlineContent = { Text("Collega un cloud") }, supportingContent = { Text("Google Drive, OneDrive, Dropbox, Proton, kDrive…") },
                    leadingContent = { Badge(Icons.Rounded.Add, MaterialTheme.colorScheme.primary.let { if (it.luminance() > 0.4f) Color(0xFF5B68E0) else it }) },
                    modifier = Modifier.clickable { nav.go(Screen.Clouds) })
                ListItem(headlineContent = { Text("iCloud Foto") }, supportingContent = { Text("Copia le foto di iCloud su un tuo cloud") },
                    leadingContent = { Badge(Icons.Rounded.Cloud, Color(0xFF3B9CF5)) }, modifier = Modifier.clickable { nav.go(Screen.ICloud) })
                ListItem(headlineContent = { Text("Google Foto") }, supportingContent = { Text("Copia le foto di Google su un tuo cloud") },
                    leadingContent = { Badge(Icons.Rounded.Cloud, Color(0xFF34A06B)) }, modifier = Modifier.clickable { nav.go(Screen.GooglePhotos) })
            }
        }
        item {
            SectionTitle("Utilità")
            Panel {
                @Composable
                fun line(label: String, icon: ImageVector, color: Color, count: Int = 0, detail: String = "", go: Screen) =
                    ListItem(headlineContent = { Text(label) }, supportingContent = if (detail.isEmpty()) null else { { Text(detail) } },
                        leadingContent = { Badge(icon, color) }, trailingContent = { if (count > 0) Text(Fmt.thousands(count.toLong()), color = muted) },
                        modifier = Modifier.clickable { nav.go(go) })
                line("Duplicati", Icons.Rounded.ContentCopy, Color(0xFF7C5CE0), go = Screen.Duplicates)
                line("Suggerimenti", Icons.Rounded.Lightbulb, Color(0xFFDB9A00), detail = "Date e luoghi dai nomi di cartelle e file", go = Screen.Suggestions)
                line("Importazioni", Icons.Rounded.Download, Color(0xFF2E9E6B), d.imports, go = Screen.Imports)
                line("Album smart", Icons.Rounded.AutoAwesome, Color(0xFF4453D6), detail = "Si riempiono da soli, con i criteri che scegli", go = Screen.SmartEditor(null))
                for (k in listOf("hidden", "deleted")) line(Library.VIEWS.getValue(k).label, viewIcon(k), viewColor(k), d.counts[k] ?: 0, go = Screen.Grid(k, Library.VIEWS.getValue(k).label))
            }
        }
    }
}

fun viewColor(key: String): Color = Color(when (key) {
    "favorites" -> 0xFFE5486D
    "recents" -> 0xFF3B82F6
    "edited" -> 0xFF7C5CE0
    "geotagged" -> 0xFF2E9E6B
    "videos" -> 0xFFE8590C
    "selfies" -> 0xFFD6409F
    "live" -> 0xFFDB9A00
    "portrait" -> 0xFF9C5BD6
    "panorama" -> 0xFF1C98B0
    "slomo", "burst" -> 0xFF4C6EF5
    "animated" -> 0xFF5C9E31
    "raw" -> 0xFFB5651D
    "deleted" -> 0xFFC8404E
    else -> 0xFF6B7085
})

private class Tile(val label: String, val icon: ImageVector, val color: Color, val count: Int, val onClick: () -> Unit)

/** Riquadri a due colonne. */
@Composable
private fun TileGrid(tiles: List<Tile>) {
    Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        tiles.chunked(2).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                row.forEach { t ->
                    Card(Modifier.weight(1f).clip(MaterialTheme.shapes.large).clickable(onClick = t.onClick)) {
                        Row(Modifier.fillMaxWidth().padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Badge(t.icon, t.color)
                            Column {
                                Text(t.label, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Text(Fmt.thousands(t.count.toLong()), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                    }
                }
                if (row.size == 1) Box(Modifier.weight(1f))
            }
        }
    }
}

/** Account a cui appartiene una sorgente, se è un cloud collegato direttamente. */
fun Source.cloud(): Clouds.Provider? = if (provider != CloudManager.AUTHORITY) null else
    Clouds.ofRemote(CloudManager.parse(android.net.Uri.parse(path)).first)

@Composable
fun SourceBadge(s: Source) {
    val p = s.cloud()
    if (p != null) CloudBadge(p)
    else Badge(if (s.kind == "device") Icons.Rounded.Smartphone else if (s.enabled) Icons.Rounded.Folder else Icons.Rounded.PortableWifiOff,
        if (s.kind == "device") Color(0xFF4453D6) else Color(0xFF6B7085))
}

@Composable
fun AlbumTile(a: Album, modifier: Modifier = Modifier) {
    val nav = nav()
    Column(modifier.clickable {
        if (a.kind == "folder") nav.go(Screen.Albums(a.id, a.name)) else nav.go(Screen.Album(a.id))
    }) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f).rounded()) {
            if (a.cover != null) ThumbImage(a.cover!!, Modifier.fillMaxSize())
            else Box(Modifier.fillMaxSize().clip(Rounded).background(MaterialTheme.colorScheme.surfaceVariant), contentAlignment = Alignment.Center) {
                Icon(if (a.kind == "folder") Icons.Rounded.Folder else if (a.kind == "smart") Icons.Rounded.AutoAwesome else Icons.Rounded.PhotoAlbum,
                    null, Modifier.size(48.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (a.kind == "smart") Icon(Icons.Rounded.AutoAwesome, null, tint = androidx.compose.ui.graphics.Color.White,
                modifier = Modifier.align(Alignment.TopEnd).padding(6.dp).size(18.dp))
        }
        Text(a.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp))
        Text(if (a.kind == "folder") "${a.count} album" else "${a.count}", style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun PersonTile(p: Person, modifier: Modifier = Modifier) {
    val nav = nav()
    val repo = repo()
    Column(modifier.clickable { nav.go(Screen.Person(p.id)) }, horizontalAlignment = Alignment.CenterHorizontally) {
        val face = p.face
        val item = load(face?.mediaId, initial = null as io.github.guidoaltieri.myphotolibrary.core.Item?) { face?.let { repo.lib.item(it.mediaId) } }
        Box(Modifier.fillMaxWidth().aspectRatio(1f).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant)) {
            if (face != null && item != null) AsyncImage(FaceThumb(face, item), p.name, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            else Icon(Icons.Rounded.Person, null, Modifier.align(Alignment.Center).size(40.dp))
        }
        Text(p.name.ifEmpty { "Senza nome" }, style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
            color = if (p.name.isEmpty()) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.padding(top = 4.dp))
    }
}

