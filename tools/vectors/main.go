// Command vectors generates the test vectors that the Swift tests verify (story C-6).
//
// It is an independent implementation of docs/FORMAT.md: it must not share code with VoltCrypto.
// All inputs are fixed, so the output is deterministic.
package main

import (
	"bytes"
	"crypto/hkdf"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"strings"

	"golang.org/x/crypto/argon2"
	"golang.org/x/crypto/chacha20poly1305"
)

const outputPath = "../../apple/VoltKit/Tests/VoltCryptoTests/Resources/test-vectors.json"

type argonVector struct {
	Password   string `json:"password"`
	Salt       string `json:"salt"`
	MemoryKiB  uint32 `json:"memoryKiB"`
	Iterations uint32 `json:"iterations"`
	Output     string `json:"output"`
}

type hkdfVector struct {
	Input  string `json:"input"`
	Info   string `json:"info"`
	Output string `json:"output"`
}

type aeadVector struct {
	Key            string `json:"key"`
	Nonce          string `json:"nonce"`
	AdditionalData string `json:"additionalData"`
	Plaintext      string `json:"plaintext"`
	Sealed         string `json:"sealed"`
}

type hierarchyVector struct {
	Password          string `json:"password"`
	Salt              string `json:"salt"`
	MemoryKiB         uint32 `json:"memoryKiB"`
	Iterations        uint32 `json:"iterations"`
	VaultID           string `json:"vaultID"`
	FormatVersion     uint8  `json:"formatVersion"`
	VaultKey          string `json:"vaultKey"`
	AuthenticationKey string `json:"authenticationKey"`
	Wrapped           string `json:"wrappedVaultKey"`
}

type recoveryVector struct {
	Formatted     string `json:"formatted"`
	VaultID       string `json:"vaultID"`
	FormatVersion uint8  `json:"formatVersion"`
	VaultKey      string `json:"vaultKey"`
	Wrapped       string `json:"wrappedVaultKey"`
}

type itemVector struct {
	VaultKey  string `json:"vaultKey"`
	VaultID   string `json:"vaultID"`
	ItemID    string `json:"itemID"`
	Revision  uint64 `json:"revision"`
	Plaintext string `json:"plaintext"`
	Nonce     string `json:"nonce"`
	Blob      string `json:"blob"`
	// Tombstone is the same content sealed as a deleted item.
	Tombstone string `json:"tombstone"`
}

type exportVector struct {
	Password   string `json:"password"`
	Salt       string `json:"salt"`
	MemoryKiB  uint32 `json:"memoryKiB"`
	Iterations uint32 `json:"iterations"`
	Version    uint8  `json:"version"`
	Plaintext  string `json:"plaintext"`
	Nonce      string `json:"nonce"`
	Sealed     string `json:"sealed"`
}

type recoveryAuthVector struct {
	Formatted string `json:"formatted"`
	Key       string `json:"key"`
}

type vectors struct {
	Export    exportVector    `json:"export"`
	Item      itemVector      `json:"item"`
	Argon2id  []argonVector   `json:"argon2id"`
	HKDF      []hkdfVector    `json:"hkdf"`
	AEAD      []aeadVector    `json:"aead"`
	Hierarchy hierarchyVector `json:"hierarchy"`
	Recovery  recoveryVector  `json:"recovery"`

	RecoveryAuth recoveryAuthVector `json:"recoveryAuth"`
}

// sequence returns n predictable bytes. Test data only, never a real secret.
func sequence(start byte, n int) []byte {
	out := make([]byte, n)
	for i := range out {
		out[i] = start + byte(i%251)
	}
	return out
}

func subkey(input []byte, info string) ([]byte, error) {
	return hkdf.Key(sha256.New, input, nil, info, 32)
}

func seal(key, nonce, plaintext, additionalData []byte) ([]byte, error) {
	aead, err := chacha20poly1305.NewX(key)
	if err != nil {
		return nil, err
	}
	return aead.Seal(bytes.Clone(nonce), nonce, plaintext, additionalData), nil
}

func header(label string, vaultID []byte, version uint8) []byte {
	out := append([]byte(label), vaultID...)
	return append(out, version)
}

func recoveryText(key []byte) string {
	const alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
	digest := sha256.Sum256(key)
	var bits strings.Builder
	for _, b := range key {
		fmt.Fprintf(&bits, "%08b", b)
	}
	fmt.Fprintf(&bits, "%012b", binary.BigEndian.Uint16(digest[:2])>>4)

	var out strings.Builder
	all := bits.String()
	for i := 0; i < len(all); i += 5 {
		if i > 0 && i%20 == 0 {
			out.WriteByte('-')
		}
		index := 0
		for _, bit := range all[i : i+5] {
			index = index*2 + int(bit-'0')
		}
		out.WriteByte(alphabet[index])
	}
	return out.String()
}

// canonicalItem encodes an item content as docs/FORMAT.md requires writers to: sorted keys, no
// whitespace, no HTML or slash escaping.
func canonicalItem() ([]byte, error) {
	var out bytes.Buffer
	encoder := json.NewEncoder(&out)
	encoder.SetEscapeHTML(false)
	err := encoder.Encode(map[string]any{
		"type":             "login",
		"name":             "Café <&>",
		"username":         "alice",
		"password":         "p/w\"\\",
		"urls":             []string{"https://example.com/login"},
		"tags":             []string{"dev"},
		"custom":           []any{map[string]any{"k": "PIN", "v": "0000", "hidden": true}},
		"password_history": []any{map[string]any{"value": "old", "changed_at": 1767225600}},
		"created_at":       1767225600,
	})
	return bytes.TrimSuffix(out.Bytes(), []byte("\n")), err
}

func generate() ([]byte, error) {
	var v vectors
	h := hex.EncodeToString

	for _, c := range []struct {
		password   string
		memory     uint32
		iterations uint32
	}{
		{"password", 64, 2},
		{"correct horse battery staple", 1024, 3},
		{"mot de passe accentué", 19 * 1024, 2},
	} {
		salt := sequence(1, 16)
		out := argon2.IDKey([]byte(c.password), salt, c.iterations, c.memory, 1, 32)
		v.Argon2id = append(v.Argon2id, argonVector{
			h([]byte(c.password)), h(salt), c.memory, c.iterations, h(out),
		})
	}

	input := sequence(7, 32)
	for _, info := range []string{"vk-wrap/v1", "auth/v1", "item-enc/v1", "recovery/v1", "recovery-auth/v1", "export/v1"} {
		out, err := subkey(input, info)
		if err != nil {
			return nil, err
		}
		v.HKDF = append(v.HKDF, hkdfVector{h(input), info, h(out)})
	}

	for _, c := range []struct{ plaintext, additionalData []byte }{
		{[]byte{}, []byte{}},
		{[]byte("hello"), []byte{}},
		{sequence(0, 200), []byte("context")},
	} {
		key, nonce := sequence(3, 32), sequence(9, 24)
		sealed, err := seal(key, nonce, c.plaintext, c.additionalData)
		if err != nil {
			return nil, err
		}
		v.AEAD = append(v.AEAD, aeadVector{
			h(key), h(nonce), h(c.additionalData), h(c.plaintext), h(sealed),
		})
	}

	const version = 1
	vaultID, vaultKey := sequence(0xa0, 16), sequence(0x40, 32)

	password, salt := []byte("a master password"), sequence(0x10, 16)
	const memory, iterations = 19 * 1024, 2
	kek := argon2.IDKey(password, salt, iterations, memory, 1, 32)
	wrapKey, err := subkey(kek, "vk-wrap/v1")
	if err != nil {
		return nil, err
	}
	authKey, err := subkey(kek, "auth/v1")
	if err != nil {
		return nil, err
	}
	aad := header("volt/vk-wrap/v1", vaultID, version)
	aad = append(aad, 1) // Argon2id v1.3
	aad = binary.BigEndian.AppendUint32(aad, memory)
	aad = binary.BigEndian.AppendUint32(aad, iterations)
	aad = append(aad, 1) // parallelism
	wrapped, err := seal(wrapKey, sequence(0x70, 24), vaultKey, aad)
	if err != nil {
		return nil, err
	}
	v.Hierarchy = hierarchyVector{
		h(password), h(salt), memory, iterations, h(vaultID), version,
		h(vaultKey), h(authKey), h(wrapped),
	}

	recovery := sequence(0xc3, 16)
	recoveryWrapKey, err := subkey(recovery, "recovery/v1")
	if err != nil {
		return nil, err
	}
	recoveryWrapped, err := seal(recoveryWrapKey, sequence(0x20, 24), vaultKey,
		header("volt/vk-recovery/v1", vaultID, version))
	if err != nil {
		return nil, err
	}
	v.Recovery = recoveryVector{
		recoveryText(recovery), h(vaultID), version, h(vaultKey), h(recoveryWrapped),
	}

	recoveryAuthKey, err := subkey(recovery, "recovery-auth/v1")
	if err != nil {
		return nil, err
	}
	v.RecoveryAuth = recoveryAuthVector{recoveryText(recovery), h(recoveryAuthKey)}

	itemKey, err := subkey(vaultKey, "item-enc/v1")
	if err != nil {
		return nil, err
	}
	content, err := canonicalItem()
	if err != nil {
		return nil, err
	}
	itemID, itemNonce := sequence(0xb0, 16), sequence(0x30, 24)
	const revision = 0x0102030405
	itemAAD := header("volt/item/v1", vaultID, version)
	itemAAD = append(itemAAD, itemID...)
	itemAAD = binary.BigEndian.AppendUint64(itemAAD, revision)
	sealedItem, err := seal(itemKey, itemNonce, content, itemAAD)
	if err != nil {
		return nil, err
	}
	tombstoneAAD := append(bytes.Clone(itemAAD), 1) // deleted
	tombstone, err := seal(itemKey, itemNonce, content, tombstoneAAD)
	if err != nil {
		return nil, err
	}
	v.Item = itemVector{
		h(vaultKey), h(vaultID), h(itemID), revision, h(content), h(itemNonce),
		h(append([]byte{version}, sealedItem...)),
		h(append([]byte{version}, tombstone...)),
	}

	exportPassword, exportSalt := []byte("an export password"), sequence(0x50, 16)
	exportRoot := argon2.IDKey(exportPassword, exportSalt, iterations, memory, 1, 32)
	exportKey, err := subkey(exportRoot, "export/v1")
	if err != nil {
		return nil, err
	}
	const exportVersion = 1
	exportAAD := append([]byte("volt/export/v1"), exportVersion, 1) // version, Argon2id v1.3
	exportAAD = binary.BigEndian.AppendUint32(exportAAD, memory)
	exportAAD = binary.BigEndian.AppendUint32(exportAAD, iterations)
	exportAAD = append(exportAAD, 1) // parallelism
	exportContent, exportNonce := []byte(`{"items":[]}`), sequence(0x60, 24)
	exportSealed, err := seal(exportKey, exportNonce, exportContent, exportAAD)
	if err != nil {
		return nil, err
	}
	v.Export = exportVector{
		h(exportPassword), h(exportSalt), memory, iterations, exportVersion,
		h(exportContent), h(exportNonce), h(exportSealed),
	}

	out, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return nil, err
	}
	return append(out, '\n'), nil
}

func run() error {
	out, err := generate()
	if err != nil {
		return err
	}
	return os.WriteFile(outputPath, out, 0o600)
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "vectors:", err)
		os.Exit(1)
	}
}
