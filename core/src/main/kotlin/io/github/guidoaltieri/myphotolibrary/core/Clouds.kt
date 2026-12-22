package io.github.guidoaltieri.myphotolibrary.core

/**
 * I servizi cloud che si possono collegare direttamente, senza la loro app. Il collegamento passa
 * da rclone (lo stesso motore di ArchPhotos): qui c'è solo cosa chiedere all'utente per ognuno.
 */
object Clouds {
    enum class Login { BROWSER, PASSWORD, KEYS, SERVER }

    /** Un dato da chiedere. [option]: opzione di rclone, o con «?» davanti la risposta a una sua domanda. */
    data class Field(val option: String, val label: String, val password: Boolean = false, val required: Boolean = true,
                     val hint: String = "", val default: String = "", val choices: List<Pair<String, String>> = emptyList())

    /**
     * [id] identifica il servizio nell'app, [type] il tipo di rclone; [fixed] le opzioni sempre uguali.
     * [color] e [initials] disegnano il simbolo (i loghi dei servizi sono marchi registrati e non si includono).
     */
    data class Provider(val id: String, val name: String, val type: String, val login: Login, val color: Long, val initials: String,
                        val fields: List<Field> = emptyList(), val fixed: Map<String, String> = emptyMap(), val note: String = "",
                        val popular: Boolean = false)

    private val EMAIL_PASS = listOf(Field("user", "Email"), Field("pass", "Password", password = true))
    private fun dav(hint: String) = listOf(Field("url", "Indirizzo WebDAV", hint = hint), Field("user", "Nome utente"),
        Field("pass", "Password", password = true, hint = "Con la verifica in due passaggi serve una password per app"))
    private fun s3(endpoint: Boolean, hint: String = "") = listOfNotNull(
        if (endpoint) Field("endpoint", "Endpoint", hint = hint) else null,
        Field("access_key_id", "Access Key ID"), Field("secret_access_key", "Secret Access Key", password = true),
        Field("region", "Regione", required = false, hint = if (endpoint) "di solito si lascia vuota" else "es. eu-south-1"))

    val ALL: List<Provider> = listOf(
        // si accede nel browser, sul sito del servizio: la password non passa mai dall'app
        Provider("gdrive", "Google Drive", "drive", Login.BROWSER, 0xFF1FA463, "GD",
            listOf(Field("client_id", "ID client OAuth", hint = "finisce con .apps.googleusercontent.com"),
                Field("client_secret", "Client secret", hint = "inizia con GOCSPX-")),
            mapOf("scope" to "drive"), popular = true,
            note = "Google chiede un «ID client» personale, gratuito: l'accesso condiviso di rclone viene dismesso nel 2026.\n\n" +
                "1. Su console.cloud.google.com crea un progetto e attiva «Google Drive API».\n" +
                "2. In «Google Auth Platform» configura l'app (tipo Esterno) e pubblicala «In produzione», altrimenti l'accesso scade ogni 7 giorni.\n" +
                "3. In Client crea un ID di tipo «App desktop» e copia qui ID e secret.\n\n" +
                "All'accesso Google avvisa che l'app non è verificata: è la tua, scegli Avanzate › Continua."),
        Provider("onedrive", "OneDrive", "onedrive", Login.BROWSER, 0xFF0F6CBD, "1D", popular = true,
            note = "Account personali, di lavoro e di scuola."),
        Provider("dropbox", "Dropbox", "dropbox", Login.BROWSER, 0xFF0061FE, "Db", popular = true),
        Provider("box", "Box", "box", Login.BROWSER, 0xFF0B5ED7, "Bx", popular = true),
        Provider("pcloud", "pCloud", "pcloud", Login.BROWSER, 0xFF17BED0, "pC", popular = true),
        Provider("yandex", "Yandex Disk", "yandex", Login.BROWSER, 0xFFFC3F1D, "Ya"),
        Provider("hidrive", "HiDrive (STRATO, IONOS)", "hidrive", Login.BROWSER, 0xFFF28C00, "Hi"),
        Provider("zoho", "Zoho WorkDrive", "zoho", Login.BROWSER, 0xFFE42527, "Zo"),
        Provider("putio", "Put.io", "putio", Login.BROWSER, 0xFF3D3D3D, "Pu"),
        Provider("premiumize", "premiumize.me", "premiumizeme", Login.BROWSER, 0xFFC0392B, "Pr"),
        // email e password del servizio
        Provider("proton", "Proton Drive", "protondrive", Login.PASSWORD, 0xFF6D4AFF, "Pr",
            listOf(Field("username", "Email o nome utente"), Field("password", "Password", password = true),
                Field("2fa", "Codice di verifica", required = false, hint = "solo se usi la verifica in due passaggi")),
            // una bozza rimasta da un caricamento interrotto bloccherebbe quel file per sempre
            mapOf("replace_existing_draft" to "true"), popular = true,
            note = "Accedi almeno una volta a drive.proton.me dal browser prima di collegarlo: serve a creare le chiavi del Drive."),
        Provider("internxt", "Internxt", "internxt", Login.PASSWORD, 0xFF0066FF, "In",
            listOf(Field("email", "Email"), Field("pass", "Password", password = true)), popular = true),
        Provider("mega", "MEGA", "mega", Login.PASSWORD, 0xFFD9272E, "M",
            EMAIL_PASS + Field("2fa", "Codice di verifica", required = false, hint = "solo se usi la verifica in due passaggi"), popular = true),
        Provider("filen", "Filen", "filen", Login.PASSWORD, 0xFF2E7DFF, "Fi",
            listOf(Field("email", "Email"), Field("password", "Password", password = true),
                Field("api_key", "Chiave API", password = true, hint = "da filen-cli: export-api-key"))),
        Provider("jottacloud", "Jottacloud", "jottacloud", Login.PASSWORD, 0xFF6C3FC5, "Jo",
            listOf(Field("?config_login_token", "Token di accesso personale", password = true)),
            note = "Su jottacloud.com › Impostazioni › Sicurezza genera un «Personal login token»: vale una volta sola."),
        Provider("koofr", "Koofr", "koofr", Login.PASSWORD, 0xFF2BAF6A, "Ko",
            listOf(Field("user", "Email"), Field("password", "Password per app", password = true, hint = "Koofr › Preferenze › Password")),
            mapOf("provider" to "koofr")),
        Provider("opendrive", "OpenDrive", "opendrive", Login.PASSWORD, 0xFF2D9CDB, "OD",
            listOf(Field("username", "Email"), Field("password", "Password", password = true))),
        Provider("pikpak", "PikPak", "pikpak", Login.PASSWORD, 0xFF3B6CFF, "PP", EMAIL_PASS),
        // server propri e servizi con WebDAV
        Provider("kdrive", "Infomaniak kDrive", "webdav", Login.SERVER, 0xFF0098FF, "kD",
            listOf(Field("kdrive_id", "Numero del kDrive", hint = "è nell'indirizzo di kDrive nel browser, dopo /drive/"),
                Field("user", "Email Infomaniak"),
                Field("pass", "Password", password = true, hint = "con la verifica in due passaggi: password per applicazioni")),
            mapOf("vendor" to "other"), popular = true),
        Provider("nextcloud", "Nextcloud", "webdav", Login.SERVER, 0xFF0082C9, "Nc",
            dav("https://server/remote.php/dav/files/UTENTE"), mapOf("vendor" to "nextcloud"), popular = true,
            note = "L'indirizzo è in Nextcloud › File › Impostazioni file › WebDAV."),
        Provider("owncloud", "ownCloud", "webdav", Login.SERVER, 0xFF1D3F72, "oC",
            dav("https://server/remote.php/dav/files/UTENTE"), mapOf("vendor" to "owncloud")),
        Provider("seafile", "Seafile", "seafile", Login.SERVER, 0xFFFF8000, "Sf",
            listOf(Field("url", "Indirizzo del server", hint = "https://cloud.seafile.com"), Field("user", "Email"),
                Field("pass", "Password", password = true))),
        Provider("webdav", "WebDAV", "webdav", Login.SERVER, 0xFF607D8B, "WD", dav("https://server/percorso"), mapOf("vendor" to "other"),
            note = "Per ogni servizio o NAS con accesso WebDAV (Synology, QNAP, Hetzner Storage Box, GMX…)."),
        Provider("smb", "NAS o PC (SMB)", "smb", Login.SERVER, 0xFF455A64, "SM",
            listOf(Field("host", "Indirizzo", hint = "192.168.1.10"), Field("user", "Nome utente"), Field("pass", "Password", password = true),
                Field("domain", "Dominio", required = false, default = "WORKGROUP")),
            note = "Funziona solo quando il telefono è nella stessa rete."),
        Provider("sftp", "SFTP", "sftp", Login.SERVER, 0xFF37474F, "SF",
            listOf(Field("host", "Indirizzo"), Field("user", "Nome utente"), Field("pass", "Password", password = true),
                Field("port", "Porta", required = false, default = "22"))),
        Provider("ftp", "FTP", "ftp", Login.SERVER, 0xFF546E7A, "FT",
            listOf(Field("host", "Indirizzo"), Field("user", "Nome utente"), Field("pass", "Password", password = true),
                Field("port", "Porta", required = false, default = "21"),
                Field("explicit_tls", "Connessione cifrata", default = "true",
                    choices = listOf("true" to "Sì (FTPS esplicito)", "false" to "No: password e foto viaggiano in chiaro")))),
        // archivi a oggetti, con chiavi di accesso
        Provider("s3", "Amazon S3", "s3", Login.KEYS, 0xFFE88B00, "S3", s3(false), mapOf("provider" to "AWS")),
        Provider("r2", "Cloudflare R2", "s3", Login.KEYS, 0xFFF6821F, "R2", s3(true, "https://ACCOUNT.r2.cloudflarestorage.com"),
            mapOf("provider" to "Cloudflare", "no_check_bucket" to "true")),
        Provider("wasabi", "Wasabi", "s3", Login.KEYS, 0xFF3DAE2B, "Wa", s3(true, "s3.eu-central-1.wasabisys.com"), mapOf("provider" to "Wasabi")),
        Provider("s3other", "Compatibile S3", "s3", Login.KEYS, 0xFF8D6E63, "S3", s3(true, "https://…"), mapOf("provider" to "Other"),
            note = "MinIO, Scaleway, Hetzner, OVH, IDrive e2…"),
        Provider("b2", "Backblaze B2", "b2", Login.KEYS, 0xFFE21E29, "B2",
            listOf(Field("account", "Key ID"), Field("key", "Application Key", password = true))),
    )

    fun byId(id: String): Provider? = ALL.firstOrNull { it.id == id }

    /** Il servizio di un collegamento («dropbox_2» → Dropbox). */
    fun ofRemote(remote: String): Provider? = byId(remote.substringBeforeLast('_'))

    /** Nome del prossimo collegamento a [p]: «dropbox_1», «dropbox_2»… */
    fun newRemote(p: Provider, existing: Collection<String>): String = generateSequence(1) { it + 1 }.map { "${p.id}_$it" }.first { it !in existing }

    /** Primo problema nei dati inseriti, o null. */
    fun validate(p: Provider, values: Map<String, String>): String? {
        for (f in p.fields) if (f.required && values[f.option].isNullOrBlank() && f.default.isEmpty()) return "Manca: ${f.label}"
        val url = values["url"]?.trim() ?: return null
        if (!url.startsWith("https://") && !url.startsWith("http://")) return "L'indirizzo deve iniziare con https://"
        return null
    }

    /** Opzioni di rclone dai dati inseriti (i campi vuoti non si inviano). */
    fun parameters(p: Provider, values: Map<String, String>): Map<String, String> {
        val out = LinkedHashMap(p.fixed)
        for (f in p.fields) {
            if (f.option.startsWith("?")) continue
            // le password non si ritoccano: uno spazio può farne parte
            val v = (values[f.option] ?: "").let { if (f.password) it else it.trim() }.ifEmpty { f.default }
            if (v.isNotEmpty()) out[f.option] = v
        }
        out.remove("kdrive_id")?.let { out["url"] = "https://${it.filter(Char::isDigit)}.connect.kdrive.infomaniak.com" }
        return out
    }

    /** Messaggio comprensibile per gli errori più comuni di rclone. */
    fun explain(error: String): String {
        val e = error.lowercase()
        return when {
            "address already in use" in e -> "Un altro accesso è ancora in corso: chiudilo e riprova."
            "invalid_client" in e || "unauthorized_client" in e -> "Il servizio non riconosce l'ID client: ricontrolla ID e secret."
            "cancelled" in e || "access_denied" in e -> "Accesso annullato."
            "2fa" in e || "two-factor" in e || "two factor" in e || "8002" in e && "proton" in e -> "Serve il codice di verifica in due passaggi, oppure è scaduto: riprova con uno nuovo."
            "captcha" in e || "human verification" in e -> "Il servizio chiede una verifica anti-robot: accedi una volta dal browser, poi riprova."
            "invalid_grant" in e || "token expired" in e || "couldn't fetch token" in e || "empty token" in e -> "L'accesso è scaduto: ricollega l'account."
            "401" in e || "unauthorized" in e || "incorrect" in e || "logon failure" in e || "unable to authenticate" in e || "530 " in e ||
                "login failed" in e || "invalid credentials" in e || "signaturedoesnotmatch" in e || "invalidaccesskeyid" in e -> "Nome utente o password non corretti."
            "403" in e || "forbidden" in e || "access denied" in e || "accessdenied" in e -> "Il servizio nega l'accesso a questa cartella."
            "quota" in e && "exceeded" in e || "insufficient storage" in e || "507" in e || "storage full" in e -> "Lo spazio sul cloud è esaurito."
            "429" in e || "rate limit" in e || "too many requests" in e -> "Il servizio ha ricevuto troppe richieste: riprova tra qualche minuto."
            "no such host" in e || "server misbehaving" in e -> "Indirizzo non trovato: controlla la connessione e l'indirizzo del server."
            "connection refused" in e || "timeout" in e || "no route to host" in e || "network is unreachable" in e || "deadline exceeded" in e ->
                "Il servizio non risponde: controlla la connessione."
            "certificate" in e || "x509" in e -> "Il certificato del server non è valido."
            else -> error.substringAfterLast("error: ").trim().take(300).ifEmpty { "Errore sconosciuto" }
        }
    }
}
