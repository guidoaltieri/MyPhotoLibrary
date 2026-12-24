package io.github.guidoaltieri.myphotolibrary.data

import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import io.github.guidoaltieri.myphotolibrary.core.Fmt
import io.github.guidoaltieri.myphotolibrary.core.ICloudSync
import io.github.guidoaltieri.myphotolibrary.core.ImportTarget
import io.github.guidoaltieri.myphotolibrary.core.MediaInfo
import io.github.guidoaltieri.myphotolibrary.core.Planner
import io.github.guidoaltieri.myphotolibrary.core.basename
import io.github.guidoaltieri.myphotolibrary.core.dirname
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext

/**
 * Importazione da schede SD, chiavette USB, fotocamere e cartelle (come uploader.py e importer.py):
 * le foto vengono copiate in Immagini/MyPhotoLibrary oppure in una cartella scelta (anche di
 * un'app cloud), organizzate per data secondo lo schema scelto.
 */
class Importer(private val ctx: Context, private val reader: MetaReader) {

    data class Candidate(val uri: Uri, val name: String, val relpath: String, val size: Long, val mtime: Double, val inLibrary: Boolean)

    /** File multimediali in una cartella (ricorsivo). */
    suspend fun list(tree: Uri, known: (String, Long) -> Boolean): List<Candidate> = withContext(Dispatchers.IO) {
        val listing = Storage.walkTree(ctx, tree, cancelled = { !isActive })
        if (!listing.reachable) throw java.io.IOException("Cartella non leggibile: ${listing.error}")
        val files = listing.files
        files.map { Candidate(it.uri, it.name, it.relpath, it.size, it.mtime, known(it.name, it.size)) }.sortedBy { it.relpath }
    }

    /** Destinazione: Immagini/MyPhotoLibrary sul dispositivo (MediaStore). */
    inner class DeviceTarget(val base: String = "${Environment.DIRECTORY_PICTURES}/MyPhotoLibrary") : ImportTarget {
        private val rows: List<Triple<String, String, Long>> by lazy {   // (cartella relativa, nome, dimensione)
            val out = mutableListOf<Triple<String, String, Long>>()
            val proj = arrayOf(MediaStore.MediaColumns.RELATIVE_PATH, MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.SIZE)
            ctx.contentResolver.query(MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), proj,
                "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?", arrayOf("$base/%"), null)?.use { c ->
                while (c.moveToNext()) {
                    val rel = (c.getString(0) ?: "").trimEnd('/').removePrefix(base).trimStart('/')
                    out += Triple(rel, c.getString(1) ?: "", c.getLong(2))
                }
            }
            out
        }

        override fun listDirs(rel: String): List<String> = rows.map { it.first }
            .filter { if (rel.isEmpty()) it.isNotEmpty() else it.startsWith("$rel/") }
            .map { (if (rel.isEmpty()) it else it.removePrefix("$rel/")).substringBefore("/") }.distinct()

        override fun listFiles(rel: String): Map<String, Long> = rows.filter { it.first == rel }.associate { it.second to it.third }

        fun put(src: Uri, relFile: String): Uri =
            Storage.insertMedia(ctx, basename(relFile), listOf(base, dirname(relFile)).filter { it.isNotEmpty() }.joinToString("/"), Storage.copyFrom(ctx, src))
    }

    data class Progress(val done: Int, val total: Int, val name: String)
    data class Result(val copied: List<Uri>, val skipped: Int, val errors: Int, val messages: List<String>)

    /** Copia i file nella destinazione. */
    suspend fun transfer(files: List<Candidate>, target: ImportTarget, layout: String, useExisting: Boolean, deleteAfter: Boolean,
                         progress: (Progress) -> Unit): Result = withContext(Dispatchers.IO) {
        val planner = Planner(target, layout, useExisting)
        val copied = mutableListOf<Uri>()
        var skipped = 0; var errors = 0
        val messages = mutableListOf<String>()
        files.forEachIndexed { i, f ->
            ensureActive()
            try {
                // data dello scatto (EXIF), poi quella nel nome del file, poi la data di modifica
                val meta = reader.read(f.uri, f.name, f.relpath, f.size, f.mtime, null, false)
                val t = Fmt.dt(meta?.taken ?: MediaInfo.dateFromName(f.name) ?: f.mtime)
                val (rel, exists) = planner.destination(f.name, f.size, t)
                if (exists) skipped++ else {
                    copied += when (target) {
                        is DeviceTarget -> target.put(f.uri, rel)
                        is ICloudSync.Destination -> Uri.parse(target.put(rel, f.size.takeIf { it > 0 }, Storage.copyFrom(ctx, f.uri)).path)
                        else -> throw IllegalArgumentException()
                    }
                }
                if (deleteAfter) try { DocumentsContract.deleteDocument(ctx.contentResolver, f.uri) } catch (e: Exception) {}
            } catch (e: Exception) {
                errors++
                if (messages.size < 20) messages += "${f.name}: ${(e.message ?: e.javaClass.simpleName).take(200)}"
            }
            progress(Progress(i + 1, files.size, f.name))
        }
        Result(copied, skipped, errors, messages)
    }
}
