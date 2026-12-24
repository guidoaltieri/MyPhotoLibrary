package io.github.guidoaltieri.myphotolibrary.core

import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.nio.file.Files
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.random.Random
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Connettori dei cloud, con un rclone vero (RCLONE_BIN) contro server locali. Senza, si provano solo le definizioni. */
class CloudTest {
    private val bin: String? = System.getenv("RCLONE_BIN")?.takeIf { File(it).canExecute() }
    private val serveBin: String? = System.getenv("RCLONE_SERVE_BIN") ?: bin    // quello dell'app non ha i server
    private val tmp = Files.createTempDirectory("cloud").toFile()
    private val closing = mutableListOf<() -> Unit>()

    @AfterTest
    fun clean() {
        closing.asReversed().forEach { it() }
        tmp.deleteRecursively()
    }

    private fun freePort() = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { it.localPort }

    private fun engine(name: String = "rclone.conf", secret: String = "segreto", env: Map<String, String> = emptyMap(), log: (String) -> Unit = {}) =
        Rclone(bin!!, File(tmp, name), File(tmp, "work"), { secret }, env, log).also { closing += it::stop }

    /** Un server vero (rclone serve) su una cartella vuota. */
    private fun server(protocol: String, vararg args: String): Pair<Int, File> {
        val port = freePort()
        val dir = File(tmp, "server-$protocol").apply { mkdirs() }
        val p = ProcessBuilder(serveBin!!, "serve", protocol, dir.path, "--addr", "127.0.0.1:$port", "--config", File(tmp, "server.conf").path, *args)
            .redirectErrorStream(true).redirectOutput(File(tmp, "$protocol.log")).start()
        closing += { p.destroy(); p.waitFor(5, TimeUnit.SECONDS) }
        val end = System.currentTimeMillis() + 10_000
        while (true) try { java.net.Socket("127.0.0.1", port).close(); break } catch (e: IOException) {
            check(System.currentTimeMillis() < end) { "server $protocol: " + File(tmp, "$protocol.log").readText() }
            Thread.sleep(50)
        }
        return port to dir
    }

    private val noLink: (String) -> Unit = { error("nessun browser atteso") }
    private val noAsk: (Rclone.Question) -> String? = { error("domanda inattesa: ${it.name}") }
    private val webdav = Clouds.byId("webdav")!!

    @Test
    fun definitions() {
        assertEquals(Clouds.ALL.size, Clouds.ALL.map { it.id }.toSet().size)
        assertTrue(Clouds.ALL.none { "_" in it.id })
        assertTrue(Clouds.ALL.size >= 30)
        assertEquals("dropbox_3", Clouds.newRemote(Clouds.byId("dropbox")!!, listOf("dropbox_1", "dropbox_2", "box_3")))
        assertEquals("Dropbox", Clouds.ofRemote("dropbox_12")?.name)
        val k = Clouds.parameters(Clouds.byId("kdrive")!!, mapOf("kdrive_id" to " 123456 ", "user" to "a@b.it", "pass" to " spazi "))
        assertEquals("https://123456.connect.kdrive.infomaniak.com", k["url"])
        assertEquals(" spazi ", k["pass"])
        assertNull(k["kdrive_id"])
        assertEquals("Manca: Password", Clouds.validate(webdav, mapOf("url" to "https://x", "user" to "u")))
        assertNotNull(Clouds.validate(webdav, mapOf("url" to "x.it", "user" to "u", "pass" to "p")))
        assertEquals("Nome utente o password non corretti.", Clouds.explain("couldn't list files: 401 Unauthorized"))
    }

    /** Ogni opzione usata esiste davvero in rclone: un nome sbagliato si scoprirebbe solo con un account vero. */
    @Test
    fun optionsExistInRclone() {
        if (bin == null) return
        val providers = (engine().call("config/providers")["providers"] as kotlinx.serialization.json.JsonArray).associate { p ->
            val o = p as kotlinx.serialization.json.JsonObject
            fun text(e: kotlinx.serialization.json.JsonObject) = (e["Name"] as kotlinx.serialization.json.JsonPrimitive).content
            text(o) to (o["Options"] as kotlinx.serialization.json.JsonArray).map { text(it as kotlinx.serialization.json.JsonObject) }.toSet()
        }
        for (p in Clouds.ALL) {
            val options = assertNotNull(providers[p.type], "tipo ${p.type}")
            val used = Clouds.parameters(p, p.fields.associate { it.option to "1" }).keys
            assertEquals(emptySet(), used - options, p.name)
        }
    }

    private fun roundTrip(r: Rclone, remote: String, base: String, dir: File?) {
        val data = Random(1).nextBytes(700_000)
        val path = "$base/2024/05 - Maggio/IMG è #1 (50%).JPG"
        val e = r.put(remote, path, data.size.toLong()) { it.write(data) }
        assertEquals(data.size.toLong(), e.size)
        assertEquals("IMG è #1 (50%).JPG", e.name)
        if (dir != null) assertContentEquals(data, File(dir, path).readBytes())
        assertEquals(listOf("05 - Maggio"), r.list(remote, "$base/2024").filter { it.isDir }.map { it.name })
        assertEquals(listOf(path to data.size.toLong()), r.list(remote, "$base/2024/05 - Maggio").map { it.path to it.size })
        assertContentEquals(data.copyOfRange(1000, 1100), r.read(remote, path, 1000, 100))
        assertContentEquals(data.copyOfRange(699_950, 700_000), r.read(remote, path, 699_950, 100))
        assertContentEquals(data, r.open(remote, path).use { it.readBytes() })
        // dimensione sconosciuta: passa da un file temporaneo che poi sparisce
        r.put(remote, "$base/altro.bin", null) { it.write(data, 0, 5000) }
        assertEquals(5000, r.stat(remote, "$base/altro.bin")?.size)
        assertEquals(emptyList(), File(tmp, "work").listFiles().orEmpty().filter { it.name.startsWith("invio") })
        r.delete(remote, path)
        assertNull(r.stat(remote, path))
    }

    @Test
    fun webdavAndEncryptedConfig() {
        if (bin == null) return
        val (port, dir) = server("webdav", "--user", "u", "--pass", "segretissima")
        val r = engine()
        val values = mapOf("url" to "http://127.0.0.1:$port", "user" to "u", "pass" to "segretissima")
        r.connect(webdav, "webdav_1", values, noLink, noAsk)
        roundTrip(r, "webdav_1", "Foto", dir)
        // le credenziali su disco sono cifrate e tornano dopo un riavvio
        val conf = File(tmp, "rclone.conf").readText()
        assertTrue("RCLONE_ENCRYPT" in conf && "webdav" !in conf)
        r.stop()
        assertEquals(listOf("webdav_1"), engine().remotes())
        // password sbagliata: messaggio chiaro e nessun collegamento a metà
        val r2 = engine()
        val e = assertFailsWith<Rclone.RcloneError> { r2.connect(webdav, "webdav_2", values + ("pass" to "no"), noLink, noAsk) }
        assertEquals("Nome utente o password non corretti.", e.message)
        assertEquals(listOf("webdav_1"), r2.remotes())
        r2.disconnect("webdav_1")
        assertEquals(emptyList(), r2.remotes())
    }

    @Test
    fun otherProtocols() {
        if (bin == null) return
        val r = engine()
        val (ftp, ftpDir) = server("ftp", "--user", "u", "--pass", "p", "--passive-port", "${freePort()}-${freePort() + 200}".let { s -> val (a, b) = s.split("-").map(String::toInt); "${minOf(a, b)}-${maxOf(a, b)}" })
        r.connect(Clouds.byId("ftp")!!, "ftp_1", mapOf("host" to "127.0.0.1", "port" to "$ftp", "user" to "u", "pass" to "p", "explicit_tls" to "false"), noLink, noAsk)
        roundTrip(r, "ftp_1", "Foto", ftpDir)
        val (sftp, sftpDir) = server("sftp", "--user", "u", "--pass", "p")
        r.connect(Clouds.byId("sftp")!!, "sftp_1", mapOf("host" to "127.0.0.1", "port" to "$sftp", "user" to "u", "pass" to "p"), noLink, noAsk)
        roundTrip(r, "sftp_1", "Foto", sftpDir)
        val (s3, s3Dir) = server("s3", "--auth-key", "CHIAVE,SEGRETO")
        File(s3Dir, "secchio").mkdirs()
        r.connect(Clouds.byId("s3other")!!, "s3other_1", mapOf("endpoint" to "http://127.0.0.1:$s3", "access_key_id" to "CHIAVE",
            "secret_access_key" to "SEGRETO"), noLink, noAsk)
        roundTrip(r, "s3other_1", "secchio/Foto", null)
    }

    @Test
    fun interruptedSource() {
        if (bin == null) return
        val (port, dir) = server("webdav")
        val r = engine()
        r.connect(webdav, "webdav_1", mapOf("url" to "http://127.0.0.1:$port", "user" to "u", "pass" to "p"), noLink, noAsk)
        val data = Random(2).nextBytes(3_000_000)
        // la sorgente cade sempre a metà: arriva il suo errore, e sul cloud non resta un file monco
        val e = assertFailsWith<IOException> { r.put("webdav_1", "a.jpg", data.size.toLong()) { it.write(data, 0, 1_000_000); throw IOException("iCloud non risponde") } }
        assertEquals("iCloud non risponde", e.message)
        assertFalse(File(dir, "a.jpg").let { it.exists() && it.length() > 0 })
        // cade una volta sola: il nuovo tentativo dà un file identico
        var n = 0
        r.put("webdav_1", "b.jpg", data.size.toLong()) { if (n++ == 0) { it.write(data, 0, 1_500_000); throw IOException("rete") } else it.write(data) }
        assertContentEquals(data, File(dir, "b.jpg").readBytes())
        // dimensione dichiarata sbagliata: niente file troncati in silenzio
        assertFailsWith<IOException> { r.put("webdav_1", "c.jpg", 10) { it.write(data, 0, 5000) } }
    }

    /** Giro completo dell'accesso dal browser, con un servizio finto al posto di Yandex. */
    @Test
    fun browserLogin() {
        if (bin == null) return
        // la porta dell'accesso è fissa: se un altro rclone la sta usando la prova non dice nulla
        try { ServerSocket(53682, 1, InetAddress.getByName("127.0.0.1")).close() } catch (e: IOException) { println("porta 53682 occupata: prova saltata"); return }
        val port = freePort()
        val http = com.sun.net.httpserver.HttpServer.create(java.net.InetSocketAddress("127.0.0.1", port), 0)
        var secretSeen = ""
        http.createContext("/auth") { x ->
            val q = x.requestURI.query.split("&").associate { it.substringBefore("=") to it.substringAfter("=") }
            x.responseHeaders.add("Location", "${q["redirect_uri"]}?code=codice-1&state=${q["state"]}")
            x.sendResponseHeaders(302, -1); x.close()
        }
        http.createContext("/token") { x ->
            secretSeen = x.requestBody.readBytes().decodeToString()
            val b = """{"access_token":"tok","token_type":"bearer","refresh_token":"rt","expires_in":3600}""".toByteArray()
            x.responseHeaders.add("Content-Type", "application/json")
            x.sendResponseHeaders(200, b.size.toLong()); x.responseBody.use { it.write(b) }
        }
        http.start()
        closing += { http.stop(0) }
        val p = Clouds.byId("yandex")!!.let { it.copy(fixed = it.fixed + mapOf("auth_url" to "http://127.0.0.1:$port/auth", "token_url" to "http://127.0.0.1:$port/token")) }
        val logs = java.util.Collections.synchronizedList(mutableListOf<String>())
        var opened = ""
        // dopo l'accesso si prova a leggere il cloud vero, che qui non c'è: conta che il codice sia stato scambiato
        assertFailsWith<IOException> {
            engine(env = mapOf("HTTPS_PROXY" to "http://127.0.0.1:1"), log = { logs += it }).connect(p, "yandex_1", emptyMap(), { url ->
                opened = url
                thread { (URL(url).openConnection() as HttpURLConnection).apply { readTimeout = 20_000 }.inputStream.use { it.readBytes() } }
            }, noAsk)
        }
        assertTrue(opened.startsWith("http://127.0.0.1:53682/auth?state="), logs.joinToString("\n"))
        assertTrue("code=codice-1" in secretSeen, secretSeen)
        assertTrue(logs.none { opened.substringAfter("state=") in it })
        assertEquals(emptyList(), engine().remotes())
    }
}
