package httpapi

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

// These requests never reach the database.
func TestRequestsRejectedBeforeTheDatabase(t *testing.T) {
	tests := []struct {
		name   string
		method string
		path   string
		want   int
	}{
		{"healthz", http.MethodGet, "/healthz", http.StatusOK},
		{"wrong method", http.MethodPost, "/healthz", http.StatusMethodNotAllowed},
		{"unknown route", http.MethodGet, "/nope", http.StatusNotFound},
		{"no token", http.MethodGet, "/v1/vault", http.StatusUnauthorized},
		{"no user", http.MethodGet, "/v1/prelogin", http.StatusBadRequest},
	}
	handler := NewHandler(nil, nil)
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, httptest.NewRequest(tt.method, tt.path, nil))
			if rec.Code != tt.want {
				t.Fatalf("status = %d, want %d", rec.Code, tt.want)
			}
		})
	}
}
