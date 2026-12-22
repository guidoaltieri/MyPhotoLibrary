package io.github.guidoaltieri.myphotolibrary.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.net.URLEncoder
import java.security.SecureRandom
import java.time.OffsetDateTime
import java.util.Base64

/**
 * rclone come motore dei cloud: un solo processo locale (`rclone rcd`), raggiungibile solo da
 * questo telefono e con una password nuova a ogni avvio. Da lì si collegano gli account, si
 * elencano le cartelle, si leggono i file (anche solo un pezzo) e si caricano.
 *
 * Le credenziali stanno nel file di configurazione di rclone, cifrato con [secret].
 */
class Rclone(private val executable: String, private val config: File, private val workDir: File, private val secret: () -> String,
             private val environment: Map<String, String> = emptyMap(), private val log: (String) -> Unit = {}) {

    class RcloneError(val raw: String) : IOException(Clouds.explain(raw))

    data class Entry(val path: String, val name: String, val size: Long, val mtime: Double, val isDir: Boolean)

    /** Una domanda di rclone durante il collegamento (tipo di account, disco da usare, codice…). */
    data class Question(val name: String, val help: String, val password: Boolean, val choices: List<Pair<String, String>>, val default: String, val error: String)

    // --- processo ------------------------------------------------------------------------------
    private class Daemon(val process: Process, val port: Int, val user: String, val pass: String) {
        val auth: String = "Basic " + Base64.getEncoder().encodeToString("$user:$pass".toByteArray())
    }

    private var daemon: Daemon? = null
    @Volatile private var onAuthLink: ((String) -> Unit)? = null

    private fun random(n: Int = 24): String = ByteArray(n).also { SecureRandom().nextBytes(it) }.let { Base64.getUrlEncoder().withoutPadding().encodeToString(it) }

    @Synchronized
    private fun ensure(): Daemon {
        daemon?.let { if (it.process.isAlive) return it }
        config.parentFile?.mkdirs(); workDir.mkdirs()
        val port = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { it.localPort }
        val user = random(9); val pass = random()
        val pb = ProcessBuilder(executable, "rcd", "--rc-addr", "127.0.0.1:$port", "--rc-serve", "--config", config.path, "--cache-dir", workDir.path,
            "--temp-dir", workDir.path, "--ask-password=false", "--use-server-modtime", "--buffer-size", "1M", "--contimeout", "20s", "--timeout", "60s",
            "--low-level-retries", "4", "--log-level", "NOTICE").redirectErrorStream(true)
        // la password passa dall'ambiente: gli argomenti di un processo si possono leggere
        pb.environment().apply {
            putAll(environment)
            put("RCLONE_RC_USER", user); put("RCLONE_RC_PASS", pass); put("HOME", workDir.path); put("TMPDIR", workDir.path)
        }
        val p = try { pb.start() } catch (e: IOException) { throw IOException("Il motore dei cloud non si avvia: ${e.message}") }
        Thread({
            try {
                p.inputStream.bufferedReader().forEachLine { line ->
                    val link = AUTH_LINK.find(line)?.value
                    if (link != null) onAuthLink?.invoke(link)
                    // il collegamento contiene il codice dell'accesso in corso: non va nel registro
                    if (line.isNotBlank()) log("rclone: " + AUTH_LINK.replace(line, "[collegamento]").take(500))
                }
            } catch (e: IOException) {
                // processo terminato
            }
        }, "rclone-log").apply { isDaemon = true }.start()
        val d = Daemon(p, port, user, pass)
        val end = System.currentTimeMillis() + 20_000
        while (true) {
            if (!p.isAlive) throw IOException("Il motore dei cloud si è chiuso all'avvio (codice ${p.exitValue()})")
            try {
                request(d, "rc/noop", JsonObject(emptyMap()), 2_000)
                break
            } catch (e: IOException) {
                if (System.currentTimeMillis() > end) { p.destroy(); throw IOException("Il motore dei cloud non risponde") }
                Thread.sleep(50)
            }
        }
        request(d, "config/unlock", buildJsonObject { put("configPassword", secret()) }, 10_000)
        daemon = d
        return d
    }

    @Synchronized
    fun stop() {
        daemon?.process?.destroy()
        daemon = null
    }

    private fun request(d: Daemon, call: String, input: JsonObject, timeout: Int): JsonObject {
        val c = URL("http://127.0.0.1:${d.port}/$call").openConnection() as HttpURLConnection
        try {
            c.requestMethod = "POST"
            c.doOutput = true
            c.connectTimeout = 5_000
            c.readTimeout = timeout
            c.setRequestProperty("Authorization", d.auth)
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(input.toString().toByteArray()) }
            val code = c.responseCode
            val text = (if (code < 400) c.inputStream else c.errorStream)?.use { it.readBytes().decodeToString() } ?: ""
            val out = try { Json.parseToJsonElement(text).jsonObject } catch (e: Exception) { JsonObject(emptyMap()) }
            if (code >= 400) throw RcloneError(out.text("error").ifEmpty { "HTTP $code" })
            return out
        } finally {
            c.disconnect()
        }
    }

    /** Una chiamata all'API di rclone. */
    fun call(name: String, timeout: Int = 120_000, vararg params: Pair<String, Any?>): JsonObject =
        request(ensure(), name, JsonObject(params.associate { it.first to json(it.second) }), timeout)

    private fun json(v: Any?): JsonElement = when (v) {
        is JsonElement -> v
        is Boolean -> JsonPrimitive(v)
        is Number -> JsonPrimitive(v)
        is Map<*, *> -> JsonObject(v.entries.associate { it.key.toString() to json(it.value) })
        is Collection<*> -> JsonArray(v.map(::json))
        else -> JsonPrimitive(v?.toString())
    }

    // --- account -------------------------------------------------------------------------------
    fun remotes(): List<String> = if (!config.exists()) emptyList() else
        (call("config/listremotes")["remotes"] as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull }?.sorted() ?: emptyList()

    /**
     * Collega un account e controlla che risponda; se qualcosa non va non resta nulla a metà.
     * [openLink]: apre la pagina di accesso del servizio. [ask]: risponde a una domanda (null: annulla).
     */
    fun connect(p: Clouds.Provider, remote: String, values: Map<String, String>, openLink: (String) -> Unit, ask: (Question) -> String?) {
        onAuthLink = openLink
        try {
            var call = "config/create"
            var out = call(call, LOGIN_TIMEOUT, "name" to remote, "type" to p.type, "parameters" to Clouds.parameters(p, values),
                "opt" to mapOf("nonInteractive" to true, "obscure" to true))
            while (out.text("State").isNotEmpty()) {
                val q = question(out)
                val answer = if (q == null) out.text("Result") else automatic(q) ?: values["?${q.name}"].takeIf { q.error.isEmpty() } ?: ask(q) ?: throw RcloneError("cancelled")
                call = "config/update"
                out = call(call, LOGIN_TIMEOUT, "name" to remote, "parameters" to emptyMap<String, String>(),
                    "opt" to mapOf("nonInteractive" to true, "continue" to true, "obscure" to true, "state" to out.text("State"), "result" to answer))
            }
            out.text("Error").takeIf { it.isNotEmpty() }?.let { throw RcloneError(it) }
            list(remote, "")                          // l'accesso funziona davvero?
        } catch (e: Exception) {
            try { disconnect(remote) } catch (e2: Exception) {}
            throw e
        } finally {
            onAuthLink = null
        }
    }

    /** Interrompe un accesso in attesa del browser (che altrimenti terrebbe occupata la porta per il successivo). */
    fun cancelLogin() {
        if (onAuthLink != null) stop()
    }

    private fun question(out: JsonObject): Question? {
        val o = out["Option"] as? JsonObject ?: return null
        val choices = (o["Examples"] as? JsonArray)?.map { it.jsonObject }?.map { it.text("Value") to it.text("Help").ifEmpty { it.text("Value") } } ?: emptyList()
        return Question(o.text("Name"), o.text("Help"), (o["IsPassword"] as? JsonPrimitive)?.booleanOrNull == true, choices, o.text("DefaultStr"), out.text("Error"))
    }

    /** Domande con una sola risposta sensata su un telefono. */
    private fun automatic(q: Question): String? = when {
        q.error.isNotEmpty() -> null
        q.name == "config_is_local" -> "true"                  // il browser è su questo telefono
        q.name == "config_refresh_token" -> "true"
        q.name == "config_change_team_drive" -> "false"
        q.name == "config_drive_ok" -> "true"
        q.name == "config_type" && q.choices.any { it.first == "onedrive" } -> "onedrive"
        q.name == "config_type" && q.choices.any { it.first == "standard" } -> "standard"      // Jottacloud: token personale
        q.name == "config_non_standard" -> "false"
        q.choices.size == 1 && !q.password -> q.choices[0].first
        else -> null
    }

    fun disconnect(remote: String) {
        call("config/delete", 30_000, "name" to remote)
    }

    /** Spazio usato e totale in byte (null se il servizio non lo dice). */
    fun usage(remote: String): Pair<Long?, Long?> {
        val o = call("operations/about", 30_000, "fs" to "$remote:")
        return (o["used"] as? JsonPrimitive)?.longOrNull to (o["total"] as? JsonPrimitive)?.longOrNull
    }

    // --- file ----------------------------------------------------------------------------------
    private fun entry(o: JsonObject) = Entry(o.text("Path"), o.text("Name"), (o["Size"] as? JsonPrimitive)?.longOrNull?.coerceAtLeast(0) ?: 0,
        try { OffsetDateTime.parse(o.text("ModTime")).toInstant().toEpochMilli() / 1000.0 } catch (e: Exception) { 0.0 },
        (o["IsDir"] as? JsonPrimitive)?.booleanOrNull == true)

    fun list(remote: String, path: String): List<Entry> =
        (call("operations/list", 180_000, "fs" to "$remote:", "remote" to path, "opt" to mapOf("noMimeType" to true))["list"] as? JsonArray)
            ?.map { entry(it.jsonObject) } ?: emptyList()

    fun stat(remote: String, path: String): Entry? =
        (call("operations/stat", 60_000, "fs" to "$remote:", "remote" to path, "opt" to mapOf("noMimeType" to true))["item"] as? JsonObject)?.let(::entry)

    fun mkdir(remote: String, path: String) {
        call("operations/mkdir", 60_000, "fs" to "$remote:", "remote" to path)
    }

    fun delete(remote: String, path: String) {
        call("operations/deletefile", 60_000, "fs" to "$remote:", "remote" to path)
    }

    /** Legge un file, tutto o solo [length] byte da [offset] (senza scaricare il resto). */
    fun open(remote: String, path: String, offset: Long = 0, length: Long = -1): InputStream {
        val d = ensure()
        val c = URL("http://127.0.0.1:${d.port}/${enc("[$remote:]")}/${path.split("/").joinToString("/", transform = ::enc)}").openConnection() as HttpURLConnection
        c.setRequestProperty("Authorization", d.auth)
        c.connectTimeout = 5_000
        c.readTimeout = 90_000
        val partial = offset > 0 || length >= 0
        if (partial) c.setRequestProperty("Range", "bytes=$offset-" + if (length >= 0) "${offset + length - 1}" else "")
        val code = c.responseCode
        if (code == 416) { c.disconnect(); return ByteArray(0).inputStream() }
        if (code >= 400 || (partial && offset > 0 && code != 206)) {
            val msg = c.errorStream?.use { it.readBytes().decodeToString() }?.trim().orEmpty()
            c.disconnect()
            throw RcloneError(if (code == 404) "file non trovato: $path" else msg.ifEmpty { "HTTP $code" })
        }
        return c.inputStream
    }

    /** Gli archivi di Google Takeout in una cartella, letti a pezzi da dove sono. */
    fun archives(remote: String, path: String): List<Takeout.Archive> = list(remote, path).filter { !it.isDir }.map { e ->
        object : Takeout.Archive {
            override val name = e.name
            override val size = e.size
            override fun open(offset: Long, length: Long) = this@Rclone.open(remote, e.path, offset, length)
        }
    }

    fun read(remote: String, path: String, offset: Long, length: Int): ByteArray = open(remote, path, offset, length.toLong()).use { input ->
        val buf = ByteArray(length)
        var n = 0
        while (n < length) {
            val r = input.read(buf, n, length - n)
            if (r < 0) break
            n += r
        }
        if (n == length) buf else buf.copyOf(n)
    }

    /**
     * Carica un file. Con [size] nota i dati passano direttamente da [write] al cloud, senza copie
     * sul telefono; alcuni servizi (Proton Drive) non accettano file di dimensione sconosciuta, quindi
     * senza [size] si passa da un file temporaneo, cancellato subito dopo.
     */
    fun put(remote: String, path: String, size: Long?, write: (OutputStream) -> Unit): Entry {
        if (size == null || size <= 0) {
            workDir.mkdirs()
            val tmp = File.createTempFile("invio", ".tmp", workDir)
            try {
                tmp.outputStream().use(write)
                if (tmp.length() > 0) return put(remote, path, tmp.length()) { out -> tmp.inputStream().use { it.copyTo(out, 1 shl 16) } }
                throw IOException("Il file è vuoto")
            } finally {
                tmp.delete()
            }
        }
        val name = basename(path)
        Feed(name, size, write).use { feed ->
            try {
                call("operations/copyfile", UPLOAD_TIMEOUT, "srcFs" to ":http,url=\"${feed.url}\":", "srcRemote" to name, "dstFs" to "$remote:", "dstRemote" to path)
            } catch (e: IOException) {
                throw feed.failure ?: e               // la causa vera è nella sorgente (es. iCloud non risponde)
            }
        }
        val e = stat(remote, path) ?: throw IOException("Il file non risulta sul cloud dopo il caricamento")
        // Le cifre possono mancare o cambiare con i servizi cifrati: si controlla solo quando ci sono
        if (e.size in 1 until size) {
            try { delete(remote, path) } catch (e2: Exception) {}
            throw IOException("Caricamento incompleto: ${e.size} byte su $size")
        }
        return e
    }

    /** Offre un solo file a rclone, su un indirizzo locale segreto e per il tempo della copia. */
    private inner class Feed(private val name: String, private val size: Long, private val write: (OutputStream) -> Unit) : AutoCloseable {
        private val server = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
        private val key = random(16)
        val url = "http://127.0.0.1:${server.localPort}/$key/"
        @Volatile var failure: IOException? = null

        init {
            Thread({
                while (!server.isClosed) {
                    val s = try { server.accept() } catch (e: IOException) { break }
                    Thread({ s.use { try { serve(it) } catch (e: IOException) { log("Invio di $name: ${e.message}") } } }, "invio").apply { isDaemon = true }.start()
                }
            }, "invio-server").apply { isDaemon = true }.start()
        }

        private fun serve(s: java.net.Socket) {
            val input = s.getInputStream().bufferedReader(Charsets.ISO_8859_1)
            val first = (input.readLine() ?: return).split(" ")
            var from = 0L
            while (true) {
                val h = input.readLine() ?: return
                if (h.isEmpty()) break
                if (h.startsWith("range:", true)) from = h.substringAfter("bytes=", "0-").substringBefore("-").trim().toLongOrNull() ?: 0L
            }
            val out = s.getOutputStream().buffered(1 shl 16)
            fun head(status: String, vararg lines: String) = out.write((listOf("HTTP/1.1 $status", *lines, "Connection: close").joinToString("\r\n") + "\r\n\r\n").toByteArray())
            if (first.size < 2 || !first[1].startsWith("/$key/") || from >= size) {
                head("404 Not Found", "Content-Length: 0"); out.flush(); return
            }
            if (from > 0) head("206 Partial Content", "Content-Length: ${size - from}", "Content-Range: bytes $from-${size - 1}/$size", "Content-Type: application/octet-stream")
            else head("200 OK", "Content-Length: $size", "Content-Type: application/octet-stream")
            if (first[0] == "HEAD") { out.flush(); return }
            val body = Body(out, from, size)
            try {
                write(body)
                body.flush()
                if (body.position != size) throw IOException("La sorgente ha dato ${body.position} byte invece di $size")
                failure = null
            } catch (e: SocketClosed) {
                throw e                               // l'interruzione viene da rclone: l'errore vero lo dice lui
            } catch (e: Exception) {
                failure = e as? IOException ?: IOException(e.message ?: e.javaClass.simpleName, e)
                throw failure!!
            }
        }

        override fun close() = server.close()
    }

    private class SocketClosed(e: IOException) : IOException(e.message, e)

    /** Scrive verso rclone saltando i primi [skip] byte (un nuovo tentativo riparte da metà) e mai oltre [size]. */
    private class Body(private val out: OutputStream, private val skip: Long, private val size: Long) : OutputStream() {
        var position = 0L
        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)
        override fun write(b: ByteArray, off: Int, len: Int) {
            if (position + len > size) throw IOException("La sorgente ha più dati dei $size byte dichiarati")
            val drop = (skip - position).coerceIn(0, len.toLong()).toInt()
            position += len
            if (len > drop) try { out.write(b, off + drop, len - drop) } catch (e: IOException) { throw SocketClosed(e) }
        }
        override fun flush() = try { out.flush() } catch (e: IOException) { throw SocketClosed(e) }
    }

    companion object {
        private val AUTH_LINK = Regex("http://(127\\.0\\.0\\.1|localhost):53682/auth\\?state=\\S+")
        private const val LOGIN_TIMEOUT = 10 * 60_000
        private const val UPLOAD_TIMEOUT = 6 * 3600_000

        private fun enc(s: String) = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
        private fun JsonObject.text(k: String): String = (this[k] as? JsonPrimitive)?.contentOrNull ?: ""
    }
}
