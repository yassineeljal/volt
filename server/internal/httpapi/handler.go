// Package httpapi exposes the HTTP API of the Volt server, described in docs/API.md.
package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"

	"github.com/yassineeljal/volt/server/internal/auth"
	"github.com/yassineeljal/volt/server/internal/store"
)

type api struct {
	store  *store.Store
	hasher *auth.Hasher
	// secret derives the salts answered for unknown accounts.
	secret []byte
}

// NewHandler returns the HTTP router of the server. The secret must stay the same across restarts.
func NewHandler(db *store.Store, secret []byte) http.Handler {
	a := &api{store: db, hasher: auth.NewHasher(4), secret: secret}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		_, _ = w.Write([]byte("ok\n"))
	})
	mux.HandleFunc("GET /v1/prelogin", a.prelogin)
	mux.HandleFunc("POST /v1/accounts", a.signUp)
	mux.HandleFunc("POST /v1/auth/login", a.login)
	mux.HandleFunc("POST /v1/auth/logout", a.authenticated(a.logout))
	mux.HandleFunc("POST /v1/auth/recover/start", a.startRecovery)
	mux.HandleFunc("POST /v1/auth/recover", a.recover)
	mux.HandleFunc("GET /v1/vault", a.authenticated(a.vault))
	mux.HandleFunc("GET /v1/sync", a.authenticated(a.pull))
	mux.HandleFunc("POST /v1/sync", a.authenticated(a.push))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Cache-Control", "no-store")
		mux.ServeHTTP(w, r)
	})
}

func (a *api) authenticated(
	next func(http.ResponseWriter, *http.Request, store.Session),
) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		if !ok {
			writeError(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		session, err := a.store.Authenticate(r.Context(), auth.TokenHash(token))
		if errors.Is(err, store.ErrNotFound) {
			writeError(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		if err != nil {
			internalError(r.Context(), w, err)
			return
		}
		next(w, r, session)
	}
}

// decode reads one JSON value of at most limit bytes into v, and answers the request itself if it
// cannot.
func decode(w http.ResponseWriter, r *http.Request, limit int64, v any) bool {
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, limit))
	decoder.DisallowUnknownFields()
	err := decoder.Decode(v)
	if err == nil && decoder.Decode(&struct{}{}) != io.EOF {
		err = errors.New("trailing data")
	}
	if err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			writeError(w, http.StatusRequestEntityTooLarge, "too_large")
		} else {
			writeError(w, http.StatusBadRequest, "invalid_request")
		}
		return false
	}
	return true
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	// The client is gone if this fails: there is nobody to tell.
	_ = json.NewEncoder(w).Encode(v)
}

func writeError(w http.ResponseWriter, status int, code string) {
	writeJSON(w, status, map[string]string{"error": code})
}

// internalError logs the cause and answers without it. Causes never hold request bodies.
func internalError(ctx context.Context, w http.ResponseWriter, err error) {
	slog.ErrorContext(ctx, "request failed", "error", err)
	writeError(w, http.StatusInternalServerError, "internal")
}
