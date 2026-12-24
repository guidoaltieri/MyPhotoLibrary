package io.github.guidoaltieri.myphotolibrary.data

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.github.guidoaltieri.myphotolibrary.core.Geo
import io.github.guidoaltieri.myphotolibrary.core.Item
import io.github.guidoaltieri.myphotolibrary.core.Library
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit

/** Lavoro in corso mostrato nella barra di stato dell'app. */
data class Task(val label: String, val done: Int = 0, val total: Int = 0)

/**
 * Coordinamento condiviso dall'interfaccia (come core.py): fototeca, sorgenti, scansione,
 * lavori in background (luoghi, hash, volti), richieste di consenso del sistema.
 */
class Repo(val ctx: Context) {
    val db = AndroidDb(ctx)
    val lib = Library(db)
    val settings = Settings(ctx)
    val reader = MetaReader(ctx)
    val scanner = Scanner(ctx, lib, reader)
    val exporter = Exporter(ctx)
    val importer = Importer(ctx, reader)
    val faces = FaceAnalyzer(ctx, lib)
    val icloud by lazy { ICloudManager(ctx, this) }
    val google by lazy { GooglePhotosManager(ctx, this) }
    /** una copia alla volta (iCloud Foto o Google Foto): scrivono nella stessa fototeca e spesso nella stessa cartella */
    val copying = kotlinx.coroutines.sync.Mutex()
    val clouds by lazy { CloudManager(ctx) { icloud.log(it) } }
    val cloudLogin by lazy { CloudLogin(ctx, clouds, scope) }
    val updater by lazy { Updater(ctx) }
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** Cresce a ogni modifica della fototeca: le schermate si ricaricano. */
    val version = MutableStateFlow(0)
    fun changed() {
        version.value = version.value + 1
    }

    val timeline by lazy { Timeline(lib, version, scope) { say(it.message ?: it.javaClass.simpleName) } }
    /** Ultimi dati mostrati dalle schermate pesanti: tornandoci compaiono subito, mentre si rileggono. */
    val lastShown = android.util.LruCache<String, Any>(12)

    val task = MutableStateFlow<Task?>(null)
    /** Messaggio breve per l'utente, con un'azione facoltativa (es. «Annulla»). */
    class Message(val text: String, val action: String? = null, val onAction: (suspend () -> Unit)? = null)
    val messages = MutableSharedFlow<Message>(extraBufferCapacity = 16)
    fun say(text: String) {
        messages.tryEmit(Message(text))
    }

    /** Messaggio con «Annulla». */
    fun undoable(text: String, undo: suspend () -> Unit) {
        messages.tryEmit(Message(text, "Annulla", undo))
    }

    // --- richieste al sistema (consenso per eliminare/modificare, attività da avviare) -----------
    class Pending(val sender: IntentSender, val result: CompletableDeferred<Boolean>)
    val pending = MutableSharedFlow<Pending>(extraBufferCapacity = 4)
    val intents = MutableSharedFlow<Intent>(extraBufferCapacity = 4)

    suspend fun ask(sender: IntentSender): Boolean {
        val p = Pending(sender, CompletableDeferred())
        pending.emit(p)
        return p.result.await()
    }

    fun launch(intent: Intent) {
        intents.tryEmit(intent)
    }

    val files = FileOps(ctx, ::ask)

    init {
        Geo.userAgent = "MyPhotoLibrary/1.0 (Android)"
        if (lib.sources().none { it.kind == "device" }) lib.addSource("device", "Questo dispositivo", "")
    }

    fun hasMediaPermission(): Boolean {
        val perms = if (Build.VERSION.SDK_INT >= 33) listOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO)
        else listOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        val full = perms.all { ctx.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
        val partial = Build.VERSION.SDK_INT >= 34 &&
            ctx.checkSelfPermission(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED) == PackageManager.PERMISSION_GRANTED
        return full || partial
    }

    private fun locationAllowed() = ctx.checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) == PackageManager.PERMISSION_GRANTED

    fun canManageMedia() = Build.VERSION.SDK_INT >= 31 && MediaStore.canManageMedia(ctx)

    // --- scansione ---------------------------------------------------------------------------
    private val scanLock = Mutex()

    /** Aggiorna le sorgenti (tutte o [sourceIds]), poi luoghi, hash e volti. */
    fun scan(sourceIds: List<Long>? = null, full: Boolean = false, after: (suspend () -> Unit)? = null): Job = scope.launch {
        scanLock.withLock {
            val srcs = lib.sources().filter { (sourceIds == null || it.id in sourceIds) && (it.kind != "device" || hasMediaPermission()) }
            task.value = Task("Lettura della fototeca")
            try {
                val res = scanner.scan(srcs, full, locationAllowed(), { p -> task.value = Task("Lettura: ${p.source}", p.done, p.total) }, ::changed)
                io.github.guidoaltieri.myphotolibrary.core.Dates.fixGuesses(lib)
                res.messages.forEach { say(it) }
                if (res.errors > 0) say("${res.errors} file non leggibili")
            } catch (e: Exception) {
                say("Scansione interrotta: ${e.message}")
            } finally {
                task.value = null
                changed()
            }
            after?.invoke()
        }
        background()
    }

    /** All'avvio: telefono e cartelle locali sempre, i cloud al massimo ogni sei ore («Aggiorna» li rilegge subito). */
    fun scanAtStart() = io {
        val ids = lib.sourcesForStartup({ it.kind == "folder" && Storage.isCloud(Uri.parse(it.path)) })
        scan(ids)
        // le cartelle date dall'app di un cloud che non si rileggono: l'app va comunque svegliata, poi si richiedono le foto mancate
        val asleep = lib.sources().filter { it.enabled && it.kind == "folder" && it.id !in ids }.map { Uri.parse(it.path) }
            .filter { Storage.isCloud(it) && !CloudManager.isOurs(it) }.distinctBy { it.authority }
        for (tree in asleep) withContext(Dispatchers.IO) {
            if (Storage.wake(ctx, tree)) awake.value++ else say("${lib.sources().firstOrNull { it.path == tree.toString() }?.name ?: "Cloud"}: ${Storage.NOT_RESPONDING}")
        }
    }

    /** Cresce quando l'app di un cloud ha risposto: le immagini non arrivate si richiedono. */
    val awake = kotlinx.coroutines.flow.MutableStateFlow(0)

    private fun deviceIds() = lib.sources().filter { it.kind == "device" }.map { it.id }

    /** Permesso alle foto appena dato: le altre sorgenti sono già state guardate all'avvio. */
    fun scanDevice() = io { scan(deviceIds()) }

    private var bgJob: Job? = null

    /** Lavori di sottofondo dopo la scansione: hash percettivi, nomi dei luoghi, volti. */
    fun background() {
        if (bgJob?.isActive == true) return
        bgJob = scope.launch {
            try {
                task.value = Task("Ricerca dei duplicati")
                computeHashes(ctx, lib, ::changed)
                if (settings.placeNames.value) {
                    task.value = Task("Nomi dei luoghi")
                    resolvePlaces(lib, { settings.placeNames.value }, ::changed)
                }
                task.value = null
                readCloudDetails()
                clouds.trimThumbs()
                if (settings.faces.value && faces.modelsReady()) analyzeFaces()
            } catch (e: Exception) {
                // riprova alla prossima scansione
            } finally {
                task.value = null
            }
        }
    }

    /**
     * Le foto di un cloud compaiono subito con una data stimata dal nome; poi, qui, si leggono data vera,
     * luogo e fotocamera scaricando solo l'inizio di ogni file.
     */
    private suspend fun readCloudDetails() {
        val ids = lib.sources().filter { it.enabled && it.provider == CloudManager.AUTHORITY }.map { it.id }
        val todo = lib.withoutDetails(ids)
        if (todo.isEmpty()) return
        val gate = kotlinx.coroutines.sync.Semaphore(2)      // con calma: molti servizi limitano le richieste al minuto
        var done = 0; var failures = 0
        for (chunk in todo.chunked(24)) {
            val metas = kotlinx.coroutines.coroutineScope {
                chunk.map { i -> async(Dispatchers.IO) { gate.withPermit { OnScreen.idle(); i to reader.read(Uri.parse(i.path), i.name, i.relpath, i.filesize ?: 0, i.mtime ?: 0.0) } } }.awaitAll()
            }
            // tutto illeggibile: è caduta la rete, non sono i file. Si riprova alla prossima lettura
            failures = if (metas.all { (_, m) -> m == null || (m.width ?: 0) <= 0 }) failures + 1 else 0
            if (failures >= 2) break
            if (failures == 0) lib.db.transaction { metas.forEach { (i, m) -> lib.setDetails(i, m) } }
            io.github.guidoaltieri.myphotolibrary.core.Dates.fixGuesses(lib)     // il file non aveva una data: vale la cartella
            done += chunk.size
            task.value = Task("Data e luogo delle foto sul cloud", done, todo.size)
            if (done % 96 == 0) changed()
        }
        task.value = null
        changed()
    }

    suspend fun analyzeFaces() {
        try {
            val n = faces.run({ label, d, t -> task.value = Task(label, d, t) }, ::changed)
            if (n > 0) say("Trovati $n volti")
        } catch (e: Exception) {
            say("Riconoscimento dei volti non riuscito: ${e.message}")
        } finally {
            task.value = null
        }
    }

    fun startFaces() {
        settings.faces.value = true
        scope.launch { analyzeFaces() }
    }

    // --- aggiornamenti automatici quando cambiano le foto del dispositivo ---------------------
    private var observer: ContentObserver? = null
    private var pendingScan: Job? = null

    fun watchMediaStore() {
        if (observer != null) return
        observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                pendingScan?.cancel()
                pendingScan = scope.launch {
                    delay(3000)
                    scan(deviceIds())
                }
            }
        }.also {
            ctx.contentResolver.registerContentObserver(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, it)
            ctx.contentResolver.registerContentObserver(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, true, it)
        }
    }

    // --- operazioni sugli elementi -------------------------------------------------------------
    fun io(block: suspend () -> Unit) = scope.launch {
        try {
            block()
        } catch (e: Exception) {
            say(e.message ?: e.javaClass.simpleName)
        } finally {
            changed()
        }
    }

    /** Elimina definitivamente: i file nel cestino del sistema (con il consenso) e poi dalla fototeca. */
    suspend fun purge(ids: Collection<Long>) {
        val rows = lib.purge(ids)
        val paths = rows.flatMap { listOfNotNull(it.path, it.liveVideo) }
        val deleted = files.delete(paths)
        val gone = rows.filter { it.path in deleted }.map { it.id }
        lib.forget(gone)
        // file non eliminati (consenso negato): tornano tra gli eliminati di recente
        val kept = rows.filter { it.path !in deleted }.map { it.id }
        if (kept.isNotEmpty()) {
            val q = io.github.guidoaltieri.myphotolibrary.core.idList(kept)
            db.exec("UPDATE media SET paired = 0 WHERE id IN $q")
            say("${kept.size} elementi non eliminati")
        }
        changed()
    }

    /** Elementi negli eliminati da più di 30 giorni. */
    fun expired(): List<Long> = lib.expiredDeleted()

    /** Scrive nei file data e/o posizione degli elementi indicati, se l'opzione è attiva. */
    suspend fun writeToFiles(ids: Collection<Long>, date: Boolean, location: Boolean, clearGps: Boolean = false) {
        if (!settings.writeFiles.value) return
        val items = ids.mapNotNull { lib.item(it) }
        val r = files.writeMetadata(items, date, location, clearGps)
        val parts = mutableListOf<String>()
        if (r.ok > 0) parts += "Scritti nei file: ${r.ok}"
        if (r.unsupported > 0) parts += "${r.unsupported} in formati non modificabili (restano nella fototeca)"
        if (r.failed > 0) parts += "${r.failed} errori"
        if (parts.isNotEmpty()) say(parts.joinToString(" · "))
        if (r.ok > 0) scan(items.map { it.sourceId }.distinct())
    }

    fun items(ids: Collection<Long>): List<Item> = lib.items(ids)
}
