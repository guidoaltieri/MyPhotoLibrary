# MyPhotoLibrary per iPhone e iPad

La versione per iOS e iPadOS 17 (o successivi) della fototeca, scritta in SwiftUI. Usa lo stesso schema del
database, la stessa lingua di ricerca e le stesse «ricette» di modifica dell'app per Android.

## Installazione

Apple permette di installare solo app firmate, e una firma si ottiene solo con un proprio account: per questo qui non
c'è un file da toccare e basta. Le strade sono due.

**Gratis, con un normale Apple ID.** L'app dura **7 giorni**, poi va rinnovata (i dati restano). Al massimo tre app per
volta e niente notifiche push o iCloud, che MyPhotoLibrary non usa.

- *Con AltStore o Sideloadly* (Mac o Windows): dalla pagina *Actions* del repository si apre l'ultima compilazione
  «iOS» riuscita, si scarica l'allegato `MyPhotoLibrary-ipa-senza-firma` (serve l'accesso a GitHub), si estrae
  `MyPhotoLibrary.ipa` e lo si apre con uno di questi programmi, che lo firma con il tuo Apple ID e lo installa.
  AltStore rinnova la firma da solo quando iPhone e computer sono sulla stessa rete.
- *Con Xcode* (Mac): si genera il progetto come sotto, si sceglie il proprio *Team* in *Signing & Capabilities* (e, se
  Xcode dice che è occupato, un altro *Bundle Identifier*) e si preme *Run*.

In entrambi i casi, la prima volta: *Impostazioni › Privacy e sicurezza › Modalità sviluppatore* sull'iPhone, poi
*Impostazioni › Generali › VPN e gestione dispositivi* per autorizzare il proprio Apple ID.

**Con l'Apple Developer Program** (99 € all'anno): la firma dura un anno e l'app si può distribuire con TestFlight o
sull'App Store.

## Cosa fa

| | |
|---|---|
| **Sorgenti** | Libreria Foto (iCloud Foto compreso), cartelle di File, cloud con rclone: Google Drive, OneDrive, Dropbox, Box, pCloud, MEGA, Proton Drive, Internxt, kDrive, Koofr, Jottacloud, Yandex, HiDrive, Zoho, Nextcloud, WebDAV, S3, SFTP, SMB, FTP |
| **Libreria** | Anni, Mesi, Giorni, Tutte; pizzica per cambiare colonne; resta sul punto in cui sei |
| **Visore** | Zoom, video, Live Photo, informazioni, didascalie, presentazione |
| **Per te** | Ricordi (viaggi, giornate, «un giorno come oggi») |
| **Raccolte** | Album, cartelle, album smart, preferiti, tipi di media, duplicati, importazioni, nascosti (con Face ID), eliminati |
| **Luoghi** | Mappa ed elenco; i nomi si ricavano sull'iPhone, senza rete |
| **Cerca** | Testo libero e lingua completa: `luogo:roma anno:2023 -is:screenshot` |
| **Editor** | Non distruttivo: regolazioni, filtri, ritaglio, raddrizza, taglio dei video |
| **Suggerimenti** | Date e luoghi ricavati dai nomi di cartelle e file |
| **Copia su un cloud** | Gli originali della libreria Foto in una cartella di un cloud, per data, senza doppi, riprendibile |
| **Google Foto → cloud** | Gli archivi di Google Takeout, letti a pezzi dove sono, in una cartella di un cloud con date, luoghi e didascalie |
| **Temi** | Sistema, chiaro, scuro, nero puro |

### Differenze rispetto ad Android

- **Persone** non c'è: iOS riconosce i volti ma non offre alle app un modo per capire *di chi* sono.
- L'accesso a iCloud non serve: le foto di iCloud arrivano dalla libreria Foto.
- Date, luoghi, didascalie e «nascosti» cambiati qui restano in MyPhotoLibrary e non modificano l'app Foto. I preferiti
  invece sono gli stessi, ed eliminare per sempre una foto la toglie anche da Foto (iOS chiede conferma).
- iOS sospende le app poco dopo che si esce: la copia procede con l'app aperta e, quando iOS lo concede, di notte con
  l'iPhone in carica.
- Gli aggiornamenti non arrivano da soli.

- I duplicati con il nome numerato e date diverse non si riconoscono ancora, e le foto senza data prendono quella del file
  e non della cartella anno/mese (la propone *Suggerimenti*).

### Google Foto → cloud

**Raccolte → Google Foto**. Dal 31 marzo 2025 Google non lascia più leggere alle app tutta la fototeca: l'unica via completa
è **Google Takeout**, che può salvarla da sola su Drive, Dropbox, OneDrive o Box ogni due mesi.

1. **Takeout**: seleziona solo Google Foto, destinazione il cloud, tipo di file **.zip**.
2. **Archivi**: collega quel cloud all'app e scegli la cartella `Takeout` (o una cartella dell'iPhone).
3. **Destinazione**: una cartella di un cloud collegato; diventa una sorgente della fototeca.

Gli archivi non si scaricano interi: l'app ne chiede solo l'indice e le foto da copiare, una alla volta. La copia riprende da
dove era arrivata, non fa doppioni e si alterna con quella della libreria Foto (una per volta).

### Accesso ai cloud

La pagina di accesso si apre dentro l'app e il codice torna a rclone sull'iPhone stesso (`127.0.0.1:53682`). Le
credenziali stanno in un file cifrato, escluso dai backup, la cui chiave è nel Portachiavi.

**Google Drive**: rclone avvisa che l'identificativo che condivide con tutti i suoi utenti smetterà di funzionare nel
2026. Conviene crearne uno proprio (rclone.org/drive, «Making your own client_id») e scriverlo in *Avanzate*.

## Per chi sviluppa

    ios/Engine    motore in Swift puro: si prova anche su Linux con `swift test`
    ios/Rclone    rclone come libreria (Go, gomobile): `go test ./...`
    ios/App       app SwiftUI; il progetto Xcode si genera da project.yml
    ios/scripts   foto di prova, icona, compilazione di rclone

Servono Xcode 16 o successivo, Go e XcodeGen (`brew install go xcodegen`):

    ios/scripts/build_rclone.sh
    cd ios/App && xcodegen && open MyPhotoLibrary.xcodeproj

Il workflow `ios.yml` prova motore e cloud su Linux, poi l'app nel simulatore con foto disegnate e un server WebDAV
locale; allega le schermate e l'`.ipa` senza firma. Non crea release.
