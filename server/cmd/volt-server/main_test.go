package main

import (
	"context"
	"encoding/base64"
	"net/http"
	"testing"
	"time"
)

func TestServeShutsDownGracefully(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	errc := make(chan error, 1)
	go func() { errc <- serve(ctx, "127.0.0.1:0", http.NotFoundHandler()) }()
	cancel()
	select {
	case err := <-errc:
		if err != nil {
			t.Fatalf("serve() = %v", err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("server did not stop")
	}
}

func TestLoadConfig(t *testing.T) {
	secret := base64.StdEncoding.EncodeToString(make([]byte, 32))
	tests := []struct {
		name string
		env  map[string]string
		ok   bool
	}{
		{"complete", map[string]string{"VOLT_DATABASE_URL": "postgres://x", "VOLT_SECRET": secret}, true},
		{"no database", map[string]string{"VOLT_SECRET": secret}, false},
		{"no secret", map[string]string{"VOLT_DATABASE_URL": "postgres://x"}, false},
		{"short secret", map[string]string{"VOLT_DATABASE_URL": "postgres://x", "VOLT_SECRET": "YWJj"}, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c, err := loadConfig(func(key string) string { return tt.env[key] })
			if (err == nil) != tt.ok {
				t.Fatalf("loadConfig() = %v", err)
			}
			if tt.ok && c.addr != "127.0.0.1:8080" {
				t.Errorf("addr = %q", c.addr)
			}
		})
	}
}
