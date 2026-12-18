package httpapi

import (
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/yassineeljal/volt/server/internal/store"
)

// Sizes and bounds of docs/FORMAT.md. The server checks shapes only: it can open nothing.
const (
	formatVersion = 1
	argon2id13    = 1
	minMemoryKiB  = 19 * 1024
	maxMemoryKiB  = 256 * 1024
	minIterations = 2
	maxIterations = 10
	saltLength    = 16
	keyLength     = 32
	// nonce, key and tag
	wrappedKeyLength = 24 + keyLength + 16
	// version, nonce and tag
	minBlobLength = 1 + 24 + 16
	maxBlobLength = 256 * 1024
)

var uuidPattern = regexp.MustCompile(
	`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

// normalizeUsername ignores case and surrounding spaces.
func normalizeUsername(name string) (string, bool) {
	name = strings.ToLower(strings.TrimSpace(name))
	invalid := func(r rune) bool { return unicode.IsSpace(r) || !unicode.IsPrint(r) }
	ok := utf8.ValidString(name) && len(name) >= 3 && len(name) <= 254 &&
		strings.IndexFunc(name, invalid) < 0
	return name, ok
}

func validDeviceName(name string) bool {
	return name != "" && len(name) <= 100 && utf8.ValidString(name) &&
		strings.IndexFunc(name, unicode.IsControl) < 0
}

func validKDF(k store.KDF) bool {
	return k.Algorithm == argon2id13 &&
		k.MemoryKiB >= minMemoryKiB && k.MemoryKiB <= maxMemoryKiB &&
		k.Iterations >= minIterations && k.Iterations <= maxIterations &&
		k.Parallelism == 1 && len(k.Salt) == saltLength
}

func validChange(c store.Change) bool {
	return uuidPattern.MatchString(c.ID) && uuidPattern.MatchString(c.RequestID) &&
		c.BaseRev >= 0 && c.Rev > c.BaseRev &&
		len(c.Blob) >= minBlobLength && len(c.Blob) <= maxBlobLength &&
		c.Blob[0] == formatVersion
}
