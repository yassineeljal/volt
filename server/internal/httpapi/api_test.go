package httpapi

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"sync"
	"testing"

	"github.com/yassineeljal/volt/server/internal/store"
)

// newServer serves the API over a real database. It skips without one, except in CI.
func newServer(t *testing.T) http.Handler {
	t.Helper()
	url := os.Getenv("VOLT_TEST_DATABASE_URL")
	if url == "" {
		if os.Getenv("CI") != "" {
			t.Fatal("VOLT_TEST_DATABASE_URL is not set")
		}
		t.Skip("VOLT_TEST_DATABASE_URL is not set")
	}
	db, err := store.Open(context.Background(), url)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	return NewHandler(db, bytes.Repeat([]byte{7}, 32))
}

func random(n int) []byte {
	out := make([]byte, n)
	_, _ = rand.Read(out)
	return out
}

func newUUID() string {
	b := random(16)
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:])
}

// call sends body as JSON, checks the status and decodes the answer into out.
func call(
	t *testing.T, h http.Handler, method, path, token string, body any, want int, out any,
) {
	t.Helper()
	var payload bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&payload).Encode(body); err != nil {
			t.Fatal(err)
		}
	}
	req := httptest.NewRequest(method, path, &payload)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != want {
		t.Errorf("%s %s = %d %s, want %d", method, path, rec.Code, rec.Body, want)
		return
	}
	if out != nil {
		if err := json.Unmarshal(rec.Body.Bytes(), out); err != nil {
			t.Error(err)
		}
	}
}

func testKDF() store.KDF {
	return store.KDF{
		Algorithm: 1, MemoryKiB: 19 * 1024, Iterations: 2, Parallelism: 1, Salt: random(16),
	}
}

func newSignUp() signUpRequest {
	return signUpRequest{
		User:            "user-" + newUUID(),
		AuthKey:         random(32),
		RecoveryAuthKey: random(32),
		Vault: store.Vault{
			VaultID: newUUID(), FormatVersion: 1, KDF: testKDF(),
			WrappedVaultKey: random(72), WrappedVaultKeyRecovery: random(72),
		},
	}
}

func login(t *testing.T, h http.Handler, user string, key []byte, want int) string {
	t.Helper()
	var out tokenResponse
	call(t, h, "POST", "/v1/auth/login", "",
		map[string]any{"user": user, "auth_key": key, "device_name": "test"}, want, &out)
	return out.Token
}

// account creates one and returns a token for it.
func account(t *testing.T, h http.Handler) (signUpRequest, string) {
	t.Helper()
	req := newSignUp()
	call(t, h, "POST", "/v1/accounts", "", req, http.StatusCreated, nil)
	return req, login(t, h, req.User, req.AuthKey, http.StatusOK)
}

func change(id string, baseRev, rev int64) store.Change {
	return store.Change{
		ID: id, BaseRev: baseRev, Rev: rev, RequestID: newUUID(),
		Blob: append([]byte{1}, random(60)...),
	}
}

func push(t *testing.T, h http.Handler, token string, changes ...store.Change) []store.Result {
	t.Helper()
	var out struct {
		Results []store.Result `json:"results"`
	}
	call(t, h, "POST", "/v1/sync", token, map[string]any{"changes": changes}, http.StatusOK, &out)
	return out.Results
}

func pull(t *testing.T, h http.Handler, token string, since int64) pullResponse {
	t.Helper()
	var out pullResponse
	call(t, h, "GET", fmt.Sprintf("/v1/sync?since=%d", since), token, nil, http.StatusOK, &out)
	return out
}

func TestSignUpLoginAndVault(t *testing.T) {
	h := newServer(t)
	req, token := account(t, h)

	var vault store.Vault
	call(t, h, "GET", "/v1/vault", token, nil, http.StatusOK, &vault)
	if !reflect.DeepEqual(vault, req.Vault) {
		t.Errorf("vault = %+v, want %+v", vault, req.Vault)
	}

	// Usernames ignore case.
	login(t, h, strings.ToUpper(req.User), req.AuthKey, http.StatusOK)
	login(t, h, req.User, random(32), http.StatusUnauthorized)
	login(t, h, "nobody-"+newUUID(), req.AuthKey, http.StatusUnauthorized)
	call(t, h, "POST", "/v1/accounts", "", req, http.StatusConflict, nil)

	call(t, h, "POST", "/v1/auth/logout", token, nil, http.StatusNoContent, nil)
	call(t, h, "GET", "/v1/vault", token, nil, http.StatusUnauthorized, nil)
}

func TestSignUpRejectsBadShapes(t *testing.T) {
	h := newServer(t)
	for name, spoil := range map[string]func(*signUpRequest){
		"short username":   func(r *signUpRequest) { r.User = "a" },
		"short auth key":   func(r *signUpRequest) { r.AuthKey = random(16) },
		"no recovery key":  func(r *signUpRequest) { r.RecoveryAuthKey = nil },
		"vault id":         func(r *signUpRequest) { r.VaultID = "nope" },
		"format version":   func(r *signUpRequest) { r.FormatVersion = 2 },
		"weak kdf":         func(r *signUpRequest) { r.KDF.MemoryKiB = 1024 },
		"huge kdf":         func(r *signUpRequest) { r.KDF.MemoryKiB = 1 << 30 },
		"wrapped key":      func(r *signUpRequest) { r.WrappedVaultKey = random(71) },
		"recovery wrapped": func(r *signUpRequest) { r.WrappedVaultKeyRecovery = nil },
	} {
		t.Run(name, func(t *testing.T) {
			req := newSignUp()
			spoil(&req)
			call(t, h, "POST", "/v1/accounts", "", req, http.StatusBadRequest, nil)
		})
	}
	call(t, h, "POST", "/v1/accounts", "", map[string]any{"extra": 1}, http.StatusBadRequest, nil)
	call(t, h, "POST", "/v1/accounts", "", map[string]any{"user": strings.Repeat("a", 20000)},
		http.StatusRequestEntityTooLarge, nil)
}

func TestPreloginDoesNotTellWhetherAnAccountExists(t *testing.T) {
	h := newServer(t)
	req, _ := account(t, h)
	prelogin := func(user string) store.KDF {
		var out struct {
			KDF store.KDF `json:"kdf"`
		}
		call(t, h, "GET", "/v1/prelogin?user="+user, "", nil, http.StatusOK, &out)
		return out.KDF
	}

	if got := prelogin(req.User); !reflect.DeepEqual(got, req.KDF) {
		t.Errorf("kdf = %+v, want %+v", got, req.KDF)
	}
	unknown := "nobody-" + newUUID()
	first := prelogin(unknown)
	if !validKDF(first) || !reflect.DeepEqual(first, prelogin(unknown)) {
		t.Errorf("unknown account: %+v", first)
	}
	if bytes.Equal(first.Salt, prelogin("other-"+newUUID()).Salt) {
		t.Error("unknown accounts share a salt")
	}
}

func TestRecoveryReplacesThePasswordAndSignsDevicesOut(t *testing.T) {
	h := newServer(t)
	req, oldToken := account(t, h)

	start := map[string]any{"user": req.User, "recovery_auth_key": req.RecoveryAuthKey}
	var recovery store.Vault
	call(t, h, "POST", "/v1/auth/recover/start", "", start, http.StatusOK, &recovery)
	if recovery.VaultID != req.VaultID ||
		!bytes.Equal(recovery.WrappedVaultKeyRecovery, req.WrappedVaultKeyRecovery) {
		t.Errorf("recovery = %+v", recovery)
	}
	// The password key is not a recovery key.
	call(t, h, "POST", "/v1/auth/recover/start", "",
		map[string]any{"user": req.User, "recovery_auth_key": req.AuthKey},
		http.StatusUnauthorized, nil)

	newKey, kdf, wrapped := random(32), testKDF(), random(72)
	finish := map[string]any{
		"user": req.User, "recovery_auth_key": random(32), "auth_key": newKey, "kdf": kdf,
		"wrapped_vk": wrapped, "device_name": "new phone",
	}
	call(t, h, "POST", "/v1/auth/recover", "", finish, http.StatusUnauthorized, nil)
	finish["recovery_auth_key"] = req.RecoveryAuthKey
	var out tokenResponse
	call(t, h, "POST", "/v1/auth/recover", "", finish, http.StatusOK, &out)

	call(t, h, "GET", "/v1/vault", oldToken, nil, http.StatusUnauthorized, nil)
	login(t, h, req.User, req.AuthKey, http.StatusUnauthorized)
	login(t, h, req.User, newKey, http.StatusOK)
	var vault store.Vault
	call(t, h, "GET", "/v1/vault", out.Token, nil, http.StatusOK, &vault)
	if !reflect.DeepEqual(vault.KDF, kdf) || !bytes.Equal(vault.WrappedVaultKey, wrapped) {
		t.Errorf("vault = %+v", vault)
	}
}

func TestPushAndPull(t *testing.T) {
	h := newServer(t)
	_, token := account(t, h)
	first, second := newUUID(), newUUID()

	create := change(first, 0, 1)
	results := push(t, h, token, create, change(second, 0, 1))
	if results[0].Status != store.Applied || results[0].Seq != 1 || results[1].Seq != 2 {
		t.Fatalf("results = %+v", results)
	}

	// Replayed after a lost response: same answer, nothing written.
	if got := push(t, h, token, create)[0]; got.Status != store.Applied || got.Seq != 1 {
		t.Errorf("replay = %+v", got)
	}
	reused := create
	reused.Rev = 7
	call(t, h, "POST", "/v1/sync", token, map[string]any{"changes": []store.Change{reused}},
		http.StatusBadRequest, nil)

	// A conflict does not stop the other changes of the batch.
	deletion := change(second, 1, 2)
	deletion.Deleted = true
	results = push(t, h, token, change(first, 0, 1), deletion, change(newUUID(), 3, 4))
	if results[0].Status != store.Conflict || results[0].Current == nil ||
		!bytes.Equal(results[0].Current.Blob, create.Blob) {
		t.Errorf("stale base = %+v", results[0])
	}
	if results[1].Status != store.Applied || results[1].Seq != 3 {
		t.Errorf("deletion = %+v", results[1])
	}
	if results[2].Status != store.Conflict || results[2].Current != nil {
		t.Errorf("unknown item = %+v", results[2])
	}

	all := pull(t, h, token, 0)
	if len(all.Items) != 2 || all.Cursor != 3 || all.More || all.Items[0].ID != first ||
		!all.Items[1].Deleted {
		t.Fatalf("pull = %+v", all)
	}
	since := pull(t, h, token, 1)
	if len(since.Items) != 1 || since.Items[0].ID != second || since.Items[0].Rev != 2 {
		t.Errorf("pull since 1 = %+v", since)
	}
	if none := pull(t, h, token, 3); len(none.Items) != 0 || none.Cursor != 3 {
		t.Errorf("pull since 3 = %+v", none)
	}

	// Another account sees nothing, even with the same item id.
	_, other := account(t, h)
	if got := pull(t, h, other, 0); len(got.Items) != 0 {
		t.Errorf("other account = %+v", got)
	}
	if got := push(t, h, other, change(first, 0, 1))[0]; got.Status != store.Applied {
		t.Errorf("other account push = %+v", got)
	}
}

func TestPushRejectsBadShapes(t *testing.T) {
	h := newServer(t)
	_, token := account(t, h)
	for name, spoil := range map[string]func(*store.Change){
		"item id":      func(c *store.Change) { c.ID = "1" },
		"request id":   func(c *store.Change) { c.RequestID = "" },
		"rev":          func(c *store.Change) { c.Rev = c.BaseRev },
		"negative":     func(c *store.Change) { c.BaseRev = -1 },
		"short blob":   func(c *store.Change) { c.Blob = []byte{1} },
		"huge blob":    func(c *store.Change) { c.Blob = append([]byte{1}, random(maxBlobLength)...) },
		"blob version": func(c *store.Change) { c.Blob[0] = 2 },
	} {
		t.Run(name, func(t *testing.T) {
			bad := change(newUUID(), 0, 1)
			spoil(&bad)
			body := map[string]any{"changes": []store.Change{change(newUUID(), 0, 1), bad}}
			call(t, h, "POST", "/v1/sync", token, body, http.StatusBadRequest, nil)
		})
	}
	call(t, h, "GET", "/v1/sync?since=-1", token, nil, http.StatusBadRequest, nil)
	// Rejected batches write nothing.
	if got := pull(t, h, token, 0); len(got.Items) != 0 {
		t.Errorf("items = %+v", got.Items)
	}
}

func TestPullIsPaged(t *testing.T) {
	h := newServer(t)
	_, token := account(t, h)
	var changes []store.Change
	for range maxChanges {
		changes = append(changes, change(newUUID(), 0, 1))
	}
	for range 2 {
		push(t, h, token, changes...)
		for i := range changes {
			changes[i] = change(newUUID(), 0, 1)
		}
	}
	push(t, h, token, changes[0])

	first := pull(t, h, token, 0)
	if len(first.Items) != pullItems || !first.More || first.Cursor != pullItems {
		t.Fatalf("first page: %d items, more %v, cursor %d",
			len(first.Items), first.More, first.Cursor)
	}
	rest := pull(t, h, token, first.Cursor)
	if len(rest.Items) != 1 || rest.More {
		t.Errorf("second page: %d items, more %v", len(rest.Items), rest.More)
	}
}

// Concurrent pushes of one account get distinct, gapless sequence numbers, and one of two writes
// of the same revision conflicts.
func TestConcurrentPushes(t *testing.T) {
	h := newServer(t)
	_, token := account(t, h)
	contested := newUUID()

	const writers = 8
	var wg sync.WaitGroup
	results := make([][]store.Result, writers)
	for i := range writers {
		wg.Go(func() {
			results[i] = push(t, h, token, change(newUUID(), 0, 1), change(contested, 0, 1))
		})
	}
	wg.Wait()

	applied := 0
	for _, result := range results {
		if len(result) == 2 && result[1].Status == store.Applied {
			applied++
		}
	}
	if applied != 1 {
		t.Errorf("contested item applied %d times", applied)
	}
	all := pull(t, h, token, 0)
	for i, item := range all.Items {
		if item.Seq != int64(i+1) {
			t.Errorf("seq %d at position %d", item.Seq, i)
		}
	}
	if len(all.Items) != writers+1 {
		t.Errorf("%d items, want %d", len(all.Items), writers+1)
	}
}
