// Package auth hashes authentication keys and creates device tokens.
package auth

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"

	"golang.org/x/crypto/argon2"
)

// Argon2id parameters of the server-side hash. The keys hashed here are already derived by the
// client, so these stay at the floor.
const (
	memoryKiB  = 19 * 1024
	iterations = 2
	length     = 32
	saltLength = 16
)

// Hasher bounds how many hashes run at once: each one takes 19 MiB, and anyone can ask for one.
type Hasher struct {
	slots chan struct{}
}

// NewHasher allows at most concurrent hashes at a time.
func NewHasher(concurrent int) *Hasher {
	return &Hasher{slots: make(chan struct{}, concurrent)}
}

// Hash hashes key with a new salt.
func (h *Hasher) Hash(ctx context.Context, key []byte) (hash, salt []byte, err error) {
	salt = make([]byte, saltLength)
	// Never fails: crypto/rand crashes the program instead.
	_, _ = rand.Read(salt)
	hash, err = h.derive(ctx, key, salt)
	return hash, salt, err
}

// Verify reports whether key gives hash. An empty hash never matches but costs as much, so that
// the time taken does not tell whether an account exists.
func (h *Hasher) Verify(ctx context.Context, key, hash, salt []byte) (bool, error) {
	derived, err := h.derive(ctx, key, salt)
	if err != nil {
		return false, err
	}
	return subtle.ConstantTimeCompare(derived, hash) == 1, nil
}

func (h *Hasher) derive(ctx context.Context, key, salt []byte) ([]byte, error) {
	select {
	case h.slots <- struct{}{}:
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	defer func() { <-h.slots }()
	return argon2.IDKey(key, salt, iterations, memoryKiB, 1, length), nil
}

// NewToken returns a random device token and the hash to store.
func NewToken() (token string, hash []byte) {
	raw := make([]byte, 32)
	_, _ = rand.Read(raw)
	token = base64.RawURLEncoding.EncodeToString(raw)
	return token, TokenHash(token)
}

// TokenHash is enough for a 256-bit random token: there is nothing to guess.
func TokenHash(token string) []byte {
	sum := sha256.Sum256([]byte(token))
	return sum[:]
}
