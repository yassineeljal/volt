// Command volt-server runs the Volt sync server.
//
// It reads its configuration from the environment: VOLT_DATABASE_URL, a PostgreSQL URL,
// VOLT_SECRET, at least 32 random bytes in base64, and VOLT_ADDR, 127.0.0.1:8080 by default.
package main

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/yassineeljal/volt/server/internal/httpapi"
	"github.com/yassineeljal/volt/server/internal/store"
)

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	err := run(ctx)
	stop()
	if err != nil {
		slog.Error("exiting on error", "error", err)
		os.Exit(1)
	}
}

type config struct {
	addr        string
	databaseURL string
	secret      []byte
}

func loadConfig(getenv func(string) string) (config, error) {
	c := config{addr: getenv("VOLT_ADDR"), databaseURL: getenv("VOLT_DATABASE_URL")}
	if c.addr == "" {
		c.addr = "127.0.0.1:8080"
	}
	if c.databaseURL == "" {
		return config{}, errors.New("VOLT_DATABASE_URL is not set")
	}
	secret, err := base64.StdEncoding.DecodeString(getenv("VOLT_SECRET"))
	if err != nil || len(secret) < 32 {
		// The value is not quoted: it is a secret.
		return config{}, errors.New("VOLT_SECRET must be at least 32 bytes in base64")
	}
	c.secret = secret
	return c, nil
}

func run(ctx context.Context) error {
	c, err := loadConfig(os.Getenv)
	if err != nil {
		return err
	}
	db, err := store.Open(ctx, c.databaseURL)
	if err != nil {
		return fmt.Errorf("database: %w", err)
	}
	defer db.Close()
	return serve(ctx, c.addr, httpapi.NewHandler(db, c.secret))
}

// serve serves requests until ctx is canceled, then shuts the server down gracefully.
func serve(ctx context.Context, addr string, handler http.Handler) error {
	srv := &http.Server{
		Addr:              addr,
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	errc := make(chan error, 1)
	go func() { errc <- srv.ListenAndServe() }()
	slog.Info("server started", "addr", addr)

	select {
	case err := <-errc:
		return err
	case <-ctx.Done():
	}

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		return err
	}
	if err := <-errc; !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}
