package rclonekit

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/rclone/rclone/fs/config"
)

func call(t *testing.T, method string, in map[string]any) map[string]any {
	t.Helper()
	b, _ := json.Marshal(in)
	r := RPC(method, string(b))
	out := map[string]any{}
	_ = json.Unmarshal([]byte(r.Output), &out)
	if r.Status != 200 {
		t.Fatalf("%s: %d %s", method, r.Status, r.Output)
	}
	return out
}

func get(t *testing.T, url, rng string) (int, string) {
	t.Helper()
	q, _ := http.NewRequest("GET", url, nil)
	if rng != "" {
		q.Header.Set("Range", rng)
	}
	r, err := http.DefaultClient.Do(q)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = r.Body.Close() }()
	b, _ := io.ReadAll(r.Body)
	return r.StatusCode, string(b)
}

// Il giro completo che fa l'app: configurazione cifrata, elenco, lettura a pezzi, copia, accesso.
func TestKit(t *testing.T) {
	dir := t.TempDir()
	files := filepath.Join(dir, "nuvola")
	conf := filepath.Join(dir, "rclone.conf")
	_ = os.MkdirAll(filepath.Join(files, "2024", "05 è mia"), 0o755)
	_ = os.WriteFile(filepath.Join(files, "2024", "05 è mia", "a b#1.jpg"), []byte("0123456789"), 0o644)
	if Start(conf, dir, dir, "") == nil {
		t.Fatal("senza password non deve partire")
	}
	if err := Start(conf, filepath.Join(dir, "cache"), dir, "segreta"); err != nil {
		t.Fatal(err)
	}
	call(t, "config/create", map[string]any{"name": "mia", "type": "alias",
		"parameters": map[string]any{"remote": files}, "opt": map[string]any{"nonInteractive": true}})
	raw, _ := os.ReadFile(conf)
	if !strings.Contains(string(raw), "RCLONE_ENCRYPT_V0") || strings.Contains(string(raw), "nuvola") {
		t.Fatal("la configurazione non è cifrata")
	}
	l := call(t, "operations/list", map[string]any{"fs": "mia:", "remote": "2024/05 è mia"})
	if n := len(l["list"].([]any)); n != 1 {
		t.Fatal(n)
	}

	b, err := Serve()
	if err != nil {
		t.Fatal(err)
	}
	u := b + "mia/2024/05%20%C3%A8%20mia/a%20b%231.jpg"
	if c, s := get(t, u, ""); c != 200 || s != "0123456789" {
		t.Fatal(c, s)
	}
	if c, s := get(t, u, "bytes=2-4"); c != 206 || s != "234" {
		t.Fatal(c, s)
	}
	if c, _ := get(t, strings.Replace(u, secret, "sbagliato", 1), ""); c != 404 {
		t.Fatal("il segreto non è controllato", c)
	}
	if c, _ := get(t, b+"mia/manca.jpg", ""); c != 404 {
		t.Fatal(c)
	}
	// percorso assoluto su un disco o un NAS
	call(t, "config/create", map[string]any{"name": "disco", "type": "local", "parameters": map[string]any{}, "opt": map[string]any{"nonInteractive": true}})
	if c, s := get(t, b+"disco/"+files+"/2024/05%20%C3%A8%20mia/a%20b%231.jpg", ""); c != 200 || s != "0123456789" {
		t.Fatal(c, s)
	}
	// iOS chiude la porta mentre l'app è sospesa: al ritorno l'indirizzo resta lo stesso
	_ = listener.Close()
	_ = server.Close()
	if b2, err := Serve(); err != nil || b2 != b {
		t.Fatal(b2, err)
	}
	if c, _ := get(t, u, ""); c != 200 {
		t.Fatal(c)
	}

	// caricamento da una cartella temporanea, senza doppioni
	_ = os.WriteFile(filepath.Join(dir, "x.heic"), []byte("foto"), 0o644)
	for i := 0; i < 2; i++ {
		call(t, "operations/copyfile", map[string]any{"srcFs": dir, "srcRemote": "x.heic", "dstFs": "mia:", "dstRemote": "2023/01/x.heic"})
	}
	if d, _ := os.ReadFile(filepath.Join(files, "2023", "01", "x.heic")); string(d) != "foto" {
		t.Fatal(string(d))
	}

	// la password sbagliata è un errore, non la chiusura dell'app
	if err := config.SetConfigPassword("altra"); err != nil {
		t.Fatal(err)
	}
	if checkConfig(conf) == nil {
		t.Fatal("password sbagliata accettata")
	}
	_ = config.SetConfigPassword("segreta")
	if err := checkConfig(conf); err != nil {
		t.Fatal(err)
	}
}

// Accesso dal browser: domande di config/create, indirizzo da aprire, ritorno con il codice, scambio
// con il servizio (finto) e token salvato.
func TestOAuth(t *testing.T) {
	if !started {
		t.Skip("serve TestKit")
	}
	var gotCode string
	svc := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = r.ParseForm()
		gotCode = r.Form.Get("code")
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"access_token":"abc","token_type":"Bearer","refresh_token":"r","expires_in":3600}`)
	}))
	defer svc.Close()
	out := call(t, "config/create", map[string]any{"name": "ya", "type": "yandex", "parameters": map[string]any{
		"auth_url": svc.URL + "/auth", "token_url": svc.URL + "/token", "config_template": LoginPage()},
		"opt": map[string]any{"nonInteractive": true}})
	if out["Option"].(map[string]any)["Name"] != "config_is_local" {
		t.Fatal(out)
	}
	done := make(chan *Result)
	go func() {
		b, _ := json.Marshal(map[string]any{"name": "ya", "parameters": map[string]any{"config_template": LoginPage()},
			"opt": map[string]any{"nonInteractive": true, "continue": true, "state": out["State"], "result": "true"}})
		done <- RPC("config/update", string(b))
	}()
	var auth string
	for i := 0; i < 50 && auth == ""; i++ {
		time.Sleep(50 * time.Millisecond)
		if s := call(t, "config/oauthstatus", nil); s["status"] == "running" {
			auth = s["authUrl"].(string)
		}
	}
	if !strings.HasPrefix(auth, "http://127.0.0.1:53682/auth?state=") {
		t.Fatal(auth)
	}
	state := auth[strings.LastIndex(auth, "=")+1:]
	if c, body := get(t, "http://127.0.0.1:53682/?code=CODICE&state="+state, ""); c != 200 || !strings.Contains(body, "Accesso riuscito") {
		t.Fatal(c, body)
	}
	if r := <-done; r.Status != 200 {
		t.Fatal(r.Output)
	}
	if gotCode != "CODICE" {
		t.Fatal(gotCode)
	}
	if tok := call(t, "config/get", map[string]any{"name": "ya"})["token"].(string); !strings.Contains(tok, "abc") {
		t.Fatal(tok)
	}
}
