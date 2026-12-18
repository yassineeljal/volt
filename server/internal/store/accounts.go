package store

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
)

// KDF holds the client key derivation parameters, which are public.
type KDF struct {
	Algorithm   int16  `json:"alg"`
	MemoryKiB   int32  `json:"m"`
	Iterations  int32  `json:"t"`
	Parallelism int16  `json:"p"`
	Salt        []byte `json:"salt"`
}

// Credential is the server-side hash of an authentication key.
type Credential struct {
	Hash []byte
	Salt []byte
}

// Vault is what a device needs to open the vault. The server can open none of it.
type Vault struct {
	VaultID                 string `json:"vault_id"`
	FormatVersion           int16  `json:"format_version"`
	KDF                     KDF    `json:"kdf"`
	WrappedVaultKey         []byte `json:"wrapped_vk"`
	WrappedVaultKeyRecovery []byte `json:"wrapped_vk_recovery"`
}

// Account is one user.
type Account struct {
	ID       string
	Username string
	Auth     Credential
	Recovery Credential
	Vault    Vault
}

const selectAccount = `SELECT id, username, auth_hash, auth_salt, recovery_hash, recovery_salt,
	vault_id, format_version, kdf_algorithm, kdf_memory_kib, kdf_iterations, kdf_parallelism,
	kdf_salt, wrapped_vk, wrapped_vk_recovery FROM accounts `

// CreateAccount inserts a new account. The ID field is ignored.
func (s *Store) CreateAccount(ctx context.Context, a Account) error {
	_, err := s.pool.Exec(ctx, `INSERT INTO accounts (username, auth_hash, auth_salt,
		recovery_hash, recovery_salt, vault_id, format_version, kdf_algorithm, kdf_memory_kib,
		kdf_iterations, kdf_parallelism, kdf_salt, wrapped_vk, wrapped_vk_recovery)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)`,
		a.Username, a.Auth.Hash, a.Auth.Salt, a.Recovery.Hash, a.Recovery.Salt, a.Vault.VaultID,
		a.Vault.FormatVersion, a.Vault.KDF.Algorithm, a.Vault.KDF.MemoryKiB,
		a.Vault.KDF.Iterations, a.Vault.KDF.Parallelism, a.Vault.KDF.Salt,
		a.Vault.WrappedVaultKey, a.Vault.WrappedVaultKeyRecovery)
	if isUniqueViolation(err) {
		return ErrExists
	}
	return err
}

// AccountByUsername returns ErrNotFound for an unknown username.
func (s *Store) AccountByUsername(ctx context.Context, username string) (Account, error) {
	return s.account(ctx, selectAccount+"WHERE username = $1", username)
}

// AccountByID returns ErrNotFound for an unknown id.
func (s *Store) AccountByID(ctx context.Context, id string) (Account, error) {
	return s.account(ctx, selectAccount+"WHERE id = $1", id)
}

func (s *Store) account(ctx context.Context, query, arg string) (Account, error) {
	var a Account
	v := &a.Vault
	err := s.pool.QueryRow(ctx, query, arg).Scan(&a.ID, &a.Username, &a.Auth.Hash, &a.Auth.Salt,
		&a.Recovery.Hash, &a.Recovery.Salt, &v.VaultID, &v.FormatVersion, &v.KDF.Algorithm,
		&v.KDF.MemoryKiB, &v.KDF.Iterations, &v.KDF.Parallelism, &v.KDF.Salt,
		&v.WrappedVaultKey, &v.WrappedVaultKeyRecovery)
	if errors.Is(err, pgx.ErrNoRows) {
		return Account{}, ErrNotFound
	}
	return a, err
}

// CreateDevice registers a token for the account and returns the device id. It returns
// ErrNotFound if the password changed since authHash was checked.
func (s *Store) CreateDevice(
	ctx context.Context, accountID string, authHash, tokenHash []byte, name string,
) (string, error) {
	var id string
	err := s.pool.QueryRow(ctx, `INSERT INTO devices (account_id, token_hash, name)
		SELECT id, $3, $4 FROM accounts WHERE id = $1 AND auth_hash = $2 FOR SHARE
		RETURNING id`, accountID, authHash, tokenHash, name).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNotFound
	}
	return id, err
}

// ResetPassword replaces the password-derived data, revokes every device and registers a new one.
func (s *Store) ResetPassword(
	ctx context.Context, accountID string, auth Credential, kdf KDF, wrappedVaultKey,
	tokenHash []byte, deviceName string,
) (string, error) {
	var deviceID string
	err := s.inTx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE accounts SET auth_hash = $2, auth_salt = $3,
			kdf_algorithm = $4, kdf_memory_kib = $5, kdf_iterations = $6, kdf_parallelism = $7,
			kdf_salt = $8, wrapped_vk = $9 WHERE id = $1`,
			accountID, auth.Hash, auth.Salt, kdf.Algorithm, kdf.MemoryKiB, kdf.Iterations,
			kdf.Parallelism, kdf.Salt, wrappedVaultKey); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx,
			"UPDATE devices SET revoked = true WHERE account_id = $1", accountID); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `INSERT INTO devices (account_id, token_hash, name)
			VALUES ($1, $2, $3) RETURNING id`, accountID, tokenHash, deviceName).Scan(&deviceID)
	})
	return deviceID, err
}

// Session is an authenticated device.
type Session struct {
	AccountID string
	DeviceID  string
}

// Authenticate returns ErrNotFound for an unknown or revoked token.
func (s *Store) Authenticate(ctx context.Context, tokenHash []byte) (Session, error) {
	var session Session
	err := s.pool.QueryRow(ctx, `UPDATE devices SET last_seen = now()
		WHERE token_hash = $1 AND NOT revoked RETURNING account_id, id`, tokenHash).
		Scan(&session.AccountID, &session.DeviceID)
	if errors.Is(err, pgx.ErrNoRows) {
		return Session{}, ErrNotFound
	}
	return session, err
}

// RevokeDevice makes the token of the device stop working.
func (s *Store) RevokeDevice(ctx context.Context, deviceID string) error {
	_, err := s.pool.Exec(ctx, "UPDATE devices SET revoked = true WHERE id = $1", deviceID)
	return err
}
