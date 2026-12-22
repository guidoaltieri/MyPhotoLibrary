package io.github.guidoaltieri.myphotolibrary.data

import android.content.Context
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import androidx.core.app.NotificationCompat
import androidx.exifinterface.media.ExifInterface
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import io.github.guidoaltieri.myphotolibrary.App
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import io.github.guidoaltieri.myphotolibrary.core.GoogleSync
import io.github.guidoaltieri.myphotolibrary.core.Layouts
import io.github.guidoaltieri.myphotolibrary.core.MediaInfo
import io.github.guidoaltieri.myphotolibrary.core.Takeout
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/** Una copia di foto verso una cartella (iCloud Foto o Google Foto): ciò che serve alla scelta della destinazione. */
interface PhotoCopy {
    val destination: MutableStateFlow<Long>
    var destSource: Long
    var layout: String
    var useExisting: Boolean
    var enabled: Boolean
    fun schedule(replace: Boolean = false)
    fun restart()
    /** Nuova destinazione: le foto vanno copiate anche lì. */
    fun forgetCopied()
}

/**
 * Google Foto → cartella: gli archivi che Google Takeout salva su un cloud (o sul telefono) si leggono dove sono e le foto
 * passano alla destinazione, con data, luogo e didascalia. Google non offre alle app un altro accesso alla fototeca intera.
 */
class GooglePhotosManager(private val ctx: Context, private val repo: Repo) : PhotoCopy {
    private val prefs = ctx.getSharedPreferences("google-foto", Context.MODE_PRIVATE)

    val status = MutableStateFlow(prefs.getString("status", "") ?: "")
    val running = MutableStateFlow(false)
    private val active = AtomicInteger()
    val autoCopy = MutableStateFlow(prefs.getBoolean("enabled", false))
    override val destination = MutableStateFlow(prefs.getLong("dest", -1))
    /** la cartella con gli archivi di Takeout: un nostro account cloud o una cartella del telefono */
    val archives = MutableStateFlow(prefs.getString("archives", "") ?: "")

    override var destSource: Long
        get() = destination.value
        set(v) { destination.value = v; prefs.edit().putLong("dest", v).apply() }
    override var layout: String
        get() = prefs.getString("layout", Layouts.DEFAULT) ?: Layouts.DEFAULT
        set(v) = prefs.edit().putString("layout", v).apply()
    override var useExisting: Boolean
        get() = prefs.getBoolean("use_existing", true)
        set(v) = prefs.edit().putBoolean("use_existing", v).apply()
    override var enabled: Boolean
        get() = autoCopy.value
        set(v) { autoCopy.value = v; prefs.edit().putBoolean("enabled", v).apply() }

    fun chooseArchives(uri: String) {
        archives.value = uri
        prefs.edit().putString("archives", uri).apply()
        setStatus("")
        if (enabled) restart()
    }

    /** Nome della cartella degli archivi, per l'interfaccia. */
    fun archivesName(): String {
        val uri = archives.value.takeIf { it.isNotEmpty() }?.let(Uri::parse) ?: return ""
        if (!CloudManager.isOurs(uri)) return Storage.displayName(ctx, uri) ?: "Cartella del telefono"
        val (remote, path) = CloudManager.parse(uri)
        val account = repo.clouds.account(remote)?.label ?: "account scollegato"
        return if (path.isEmpty()) account else "$account / $path"
    }

    val configured: Boolean get() = archives.value.isNotEmpty() && destSource > 0 && repo.lib.source(destSource) != null

    fun working(on: Boolean) { running.value = (if (on) active.incrementAndGet() else active.decrementAndGet()) > 0 }

    fun log(text: String) = repo.icloud.log("Google Foto: $text")

    fun setStatus(text: String) {
        status.value = text
        prefs.edit().putString("status", text).apply()
        if (text.isNotEmpty()) log(text)
    }

    override fun forgetCopied() = repo.lib.clearIcloudSynced(Takeout.PREFIX)

    /** All'apertura dell'app e ogni 6 ore: se ci sono archivi nuovi le foto si copiano; [replace] = subito, a mano. */
    override fun schedule(replace: Boolean) {
        if (!enabled || !configured || (replace && running.value)) return
        enqueue(if (replace) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP)
    }

    override fun restart() {
        if (enabled && configured) enqueue(ExistingWorkPolicy.REPLACE)
    }

    private fun enqueue(policy: ExistingWorkPolicy) {
        val net = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
        val wm = WorkManager.getInstance(ctx)
        wm.enqueueUniquePeriodicWork(PERIODIC, ExistingPeriodicWorkPolicy.KEEP, PeriodicWorkRequestBuilder<GooglePhotosTick>(6, TimeUnit.HOURS).setConstraints(net).build())
        wm.enqueueUniqueWork(WORK, policy, OneTimeWorkRequestBuilder<GooglePhotosWorker>().setConstraints(net).build())
    }

    fun stop() {
        WorkManager.getInstance(ctx).cancelUniqueWork(WORK)
        if (!enabled) WorkManager.getInstance(ctx).cancelUniqueWork(PERIODIC)
        if (running.value) setStatus("Copia fermata: riprenderà da dove era arrivata")
    }

    private fun files(uri: Uri): List<Takeout.Archive> {
        if (CloudManager.isOurs(uri)) {
            val (remote, path) = CloudManager.parse(uri)
            if (repo.clouds.account(remote) == null) throw IOException("l'account non è più collegato")
            return repo.clouds.rclone.archives(remote, path)
        }
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
        val cols = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_SIZE)
        val out = mutableListOf<Takeout.Archive>()
        (ctx.contentResolver.query(children, cols, null, null, null) ?: throw IOException("la cartella non risponde")).use { c ->
            while (c.moveToNext()) {
                val doc = DocumentsContract.buildDocumentUriUsingTree(uri, c.getString(0))
                out += LocalArchive(ctx, doc, c.getString(1) ?: continue, c.getLong(2))
            }
        }
        return out
    }

    private class LocalArchive(private val ctx: Context, private val uri: Uri, override val name: String, override val size: Long) : Takeout.Archive {
        override fun open(offset: Long, length: Long): InputStream {
            val fd = ctx.contentResolver.openFileDescriptor(uri, "r") ?: throw IOException("«$name» non si apre")
            val s = ParcelFileDescriptor.AutoCloseInputStream(fd)
            try { s.channel.position(offset) } catch (e: Exception) {
                s.close()
                throw IOException("questa app cloud non permette di leggere gli archivi a pezzi: collega il cloud da «Collega un cloud»")
            }
            return s
        }
    }

    /** Data di scatto dall'inizio del file (ora sull'orologio, come per le altre foto). */
    private fun exifDate(name: String, head: ByteArray): Double? = try {
        val ex = ExifInterface(head.inputStream())
        listOf(ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_DATETIME_DIGITIZED).firstNotNullOfOrNull { MediaInfo.parseExifDate(ex.getAttribute(it)) }
    } catch (e: Exception) {
        null
    }

    /** False: serve l'utente (cartella o account da scegliere di nuovo). */
    suspend fun sync(cancelled: () -> Boolean, progress: suspend (String) -> Unit): Boolean = withContext(Dispatchers.IO) {
        val src = repo.lib.source(destSource) ?: run { setStatus("La cartella di destinazione non esiste più"); return@withContext false }
        setStatus("Lettura degli archivi…")
        val takeout = try { Takeout(files(Uri.parse(archives.value))) } catch (e: SecurityException) {
            setStatus("La cartella degli archivi non è più accessibile: sceglila di nuovo"); return@withContext false
        }
        takeout.problems.forEach { log(it) }
        if (takeout.items.isEmpty()) {
            setStatus(takeout.problems.firstOrNull() ?: "Nessun archivio di Google Takeout in questa cartella, per ora: controllo di nuovo più tardi")
            return@withContext true
        }
        val dest = Storage.target(ctx, Uri.parse(src.path), cancelled) { log(it) }
        val importId = repo.lib.newImport("Google Foto")
        var last = 0L
        val r = GoogleSync(repo.lib, src, takeout, dest, layout, useExisting, ::log, ::exifDate).run(importId, cancelled) { p, total ->
            repo.task.value = Task(if (p.current.isEmpty()) "Google Foto → ${src.name}" else "Copia di ${p.current}", p.checked, total)
            if (System.currentTimeMillis() - last > 1500) {
                last = System.currentTimeMillis()
                repo.changed()
                runBlocking { progress("Copiate ${p.copied} di ${Fmt.thousands(total.toLong())}") }
            }
        }
        repo.task.value = null
        repo.changed()
        r.messages.forEach { log("Errore: $it") }
        if (cancelled()) return@withContext true
        val now = System.currentTimeMillis() / 1000.0
        val parts = mutableListOf(if (r.copied == 0) "Nessuna foto nuova negli archivi" else "Copiate ${Fmt.count(r.copied.toLong(), "foto", "foto")}")
        if (r.skipped > 0) parts += "${r.skipped} già presenti"
        if (r.errors > 0) parts += "${r.errors} errori, si riprova al prossimo giro (${r.messages.firstOrNull() ?: ""})"
        if (takeout.problems.isNotEmpty()) parts += takeout.problems.first()
        setStatus((if (r.complete) "" else "Interrotta: riprenderà da qui. ") + parts.joinToString(" · ") + " · ${Fmt.relativeDay(now).lowercase()} alle ${Fmt.time(now)}")
        true
    }

    fun explain(e: Exception): String = Clouds.explain(e.message ?: e.javaClass.simpleName)

    companion object {
        const val WORK = "google-foto"
        const val PERIODIC = "google-foto-periodic"
        const val NOTIFICATION = 7102
    }
}

class GooglePhotosTick(ctx: Context, params: WorkerParameters) : CoroutineWorker(ctx, params) {
    override suspend fun doWork(): Result {
        val google = (applicationContext as App).repo.google
        if (google.enabled) google.schedule() else WorkManager.getInstance(applicationContext).cancelUniqueWork(GooglePhotosManager.PERIODIC)
        return Result.success()
    }
}

/** Copia in background, con notifica: continua anche con l'app chiusa. */
class GooglePhotosWorker(ctx: Context, params: WorkerParameters) : CoroutineWorker(ctx, params) {
    private val repo get() = (applicationContext as App).repo

    private fun foreground(text: String): ForegroundInfo {
        repo.icloud.ensureChannel()
        val n = NotificationCompat.Builder(applicationContext, ICloudManager.CHANNEL).setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Google Foto").setContentText(text).setOngoing(true).setOnlyAlertOnce(true).setProgress(0, 0, true).build()
        return if (android.os.Build.VERSION.SDK_INT >= 29) ForegroundInfo(GooglePhotosManager.NOTIFICATION, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else ForegroundInfo(GooglePhotosManager.NOTIFICATION, n)
    }

    override suspend fun getForegroundInfo(): ForegroundInfo = foreground("Copia in corso…")

    override suspend fun doWork(): Result {
        val google = repo.google
        suspend fun show(text: String) {
            // solo informativo: senza permesso per la notifica la copia continua finché Android lo consente
            if (!isStopped) try { setForeground(foreground(text)) } catch (e: Exception) {}
        }
        show("Controllo degli archivi…")
        google.working(true)
        return try {
            if (repo.copying.isLocked) google.setStatus("In attesa che finisca la copia di iCloud Foto…")
            if (repo.copying.withLock { google.sync({ isStopped }, ::show) }) Result.success() else Result.failure()
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException || isStopped) google.log("Copia fermata")
            else {
                google.log(e.stackTraceToString().take(2000))
                google.setStatus("Copia interrotta: ${google.explain(e)}. Riprenderà da qui.")
            }
            Result.retry()
        } finally {
            google.working(false)
            if (!google.running.value && !repo.icloud.running.value) repo.task.value = null
        }
    }
}
