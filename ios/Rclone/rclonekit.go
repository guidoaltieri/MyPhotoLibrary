// Package rclonekit è il motore dei cloud dell'app per iOS: rclone come libreria, compilato con
// gomobile in Rclone.xcframework. Espone tre cose:
//
//   - Start: configurazione cifrata (la password sta nel Portachiavi) e server HTTP locale;
//   - RPC: le chiamate RC di rclone in JSON (config/create, operations/list, operations/copyfile…);
//   - il server HTTP su 127.0.0.1, protetto da un segreto casuale, che dà i file dei cloud con le
//     richieste Range (miniature, metadati letti dai primi KB, video in streaming).
package rclonekit

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"

	_ "github.com/rclone/rclone/backend/all" // tutti i servizi supportati da rclone
	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/cache"
	"github.com/rclone/rclone/fs/config"
	_ "github.com/rclone/rclone/fs/operations" // chiamate operations/*
	_ "github.com/rclone/rclone/fs/sync"       // chiamate sync/*
	"github.com/rclone/rclone/lib/http/serve"
	"github.com/rclone/rclone/lib/oauthutil"
	"github.com/rclone/rclone/librclone/librclone"
)

var (
	mu       sync.Mutex
	started  bool
	secret   string
	listener net.Listener
	server   *http.Server
)

// Result è la risposta di una chiamata RC: JSON e stato HTTP (200 = riuscita).
type Result struct {
	Output string
	Status int
}

// pagina mostrata nel browser alla fine dell'accesso (il codice arriva comunque all'app)
const donePage = `<!DOCTYPE html><html lang="it"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>MyPhotoLibrary</title>
<style>body{font:-apple-system-body;font-family:-apple-system,sans-serif;display:flex;min-height:90vh;align-items:center;
justify-content:center;text-align:center;padding:24px;color-scheme:light dark}h1{font-size:1.4em}</style></head><body><div>
{{ if .OK }}<h1>Accesso riuscito</h1><p>Torna a MyPhotoLibrary: questa pagina si chiude da sola.</p>
{{ else }}<h1>Accesso non riuscito</h1><p>{{ .Name }}</p><p>{{ .Description }}</p>{{ end }}</div></body></html>`

// Start prepara rclone. Con una configurazione cifrata e la password sbagliata restituisce un errore
// (rclone da solo chiuderebbe l'app). Chiamarla di nuovo non ha effetti.
func Start(configPath, cacheDir, tempDir, password string) error {
	mu.Lock()
	defer mu.Unlock()
	if started {
		return nil
	}
	if password == "" {
		return errors.New("password della configurazione mancante")
	}
	if cacheDir != "" {
		_ = os.Setenv("XDG_CACHE_HOME", cacheDir)
		if err := config.SetCacheDir(cacheDir); err != nil {
			return err
		}
	}
	if tempDir != "" {
		_ = os.Setenv("TMPDIR", tempDir)
	}
	ci := fs.GetConfig(context.Background())
	ci.AskPassword = false
	ci.AutoConfirm = false // le domande arrivano all'app, che risponde a quelle ovvie
	ci.LogLevel = fs.LogLevelError
	ci.Transfers = 2
	ci.LowLevelRetries = 4
	ci.UserAgent = "rclone/" + fs.Version
	if err := config.SetConfigPath(configPath); err != nil {
		return err
	}
	if err := config.SetConfigPassword(password); err != nil {
		return err
	}
	if err := checkConfig(configPath); err != nil {
		return err
	}
	librclone.Initialize()
	// l'accesso si apre nel browser dentro l'app, con l'indirizzo dato da config/oauthstatus
	oauthutil.OpenURL = func(string) error { return nil }
	started = true
	return nil
}

func checkConfig(path string) error {
	f, err := os.Open(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	defer func() { _ = f.Close() }()
	key := config.IsEncrypted()
	if _, err := config.Decrypt(f); err != nil || !key {
		return fmt.Errorf("configurazione dei cloud illeggibile: %w", err)
	}
	return nil
}

// LoginPage è il modello della pagina finale dell'accesso, da passare come config_template
// (su una riga sola: la configurazione di rclone non accetta gli a capo).
func LoginPage() string { return strings.ReplaceAll(donePage, "\n", " ") }

// RPC esegue una chiamata RC di rclone.
func RPC(method, input string) *Result {
	out, status := librclone.RPC(method, input)
	return &Result{Output: out, Status: status}
}

// Version è la versione di rclone inclusa.
func Version() string { return fs.Version }

// Serve avvia (o riavvia, se iOS ha chiuso la porta mentre l'app era sospesa) il server dei file e
// restituisce l'indirizzo base: «http://127.0.0.1:porta/segreto/». L'indirizzo di un file è
// base + nome del cloud + "/" + percorso.
func Serve() (string, error) {
	mu.Lock()
	defer mu.Unlock()
	if !started {
		return "", errors.New("rclone non è avviato")
	}
	if listener != nil && alive(listener.Addr().String()) {
		return base(), nil
	}
	if server != nil {
		_ = server.Close()
	}
	if secret == "" {
		b := make([]byte, 24)
		if _, err := rand.Read(b); err != nil {
			return "", err
		}
		secret = hex.EncodeToString(b)
	}
	// la stessa porta di prima, se si può: gli indirizzi già in uso restano validi
	addr := "127.0.0.1:0"
	if listener != nil {
		addr = listener.Addr().String()
	}
	l, err := net.Listen("tcp4", addr)
	if err != nil {
		l, err = net.Listen("tcp4", "127.0.0.1:0")
	}
	if err != nil {
		return "", err
	}
	listener = l
	server = &http.Server{Handler: http.HandlerFunc(handle), ReadHeaderTimeout: 10 * time.Second}
	go func(s *http.Server, l net.Listener) { _ = s.Serve(l) }(server, l)
	return base(), nil
}

func base() string { return "http://" + listener.Addr().String() + "/" + secret + "/" }

func alive(addr string) bool {
	c := http.Client{Timeout: 700 * time.Millisecond}
	r, err := c.Get("http://" + addr + "/")
	if err != nil {
		return false
	}
	_ = r.Body.Close()
	return true
}

// file aperti di recente: un video fa molte richieste Range sullo stesso file
type entry struct {
	o  fs.Object
	at time.Time
}

var (
	objMu   sync.Mutex
	objects = map[string]entry{}
)

func object(ctx context.Context, remote, path string) (fs.Object, error) {
	key := remote + ":" + path
	objMu.Lock()
	e, ok := objects[key]
	objMu.Unlock()
	if ok && time.Since(e.at) < 5*time.Minute {
		return e.o, nil
	}
	// percorsi assoluti (dischi locali, SFTP): la radice è «/», non la cartella iniziale
	root := remote + ":"
	if strings.HasPrefix(path, "/") {
		root, path = root+"/", strings.TrimLeft(path, "/")
	}
	f, err := cache.Get(ctx, root)
	if err != nil {
		return nil, err
	}
	o, err := f.NewObject(ctx, path)
	if err != nil {
		return nil, err
	}
	objMu.Lock()
	if len(objects) > 400 {
		objects = map[string]entry{}
	}
	objects[key] = entry{o, time.Now()}
	objMu.Unlock()
	return o, nil
}

func handle(w http.ResponseWriter, r *http.Request) {
	parts := strings.SplitN(strings.TrimPrefix(r.URL.Path, "/"), "/", 3)
	if len(parts) != 3 || subtle.ConstantTimeCompare([]byte(parts[0]), []byte(secret)) != 1 {
		http.NotFound(w, r)
		return
	}
	// il contesto della richiesta: se la miniatura non serve più, il download si ferma. Le connessioni
	// ai cloud restano però quelle condivise, con un contesto proprio.
	o, err := object(context.Background(), parts[1], parts[2])
	if err != nil {
		status := http.StatusBadGateway
		if errors.Is(err, fs.ErrorObjectNotFound) || errors.Is(err, fs.ErrorDirNotFound) {
			status = http.StatusNotFound
		}
		http.Error(w, err.Error(), status)
		return
	}
	serve.Object(w, r, o)
}
