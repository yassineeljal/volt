package httpapi

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"errors"
	"net/http"

	"github.com/yassineeljal/volt/server/internal/auth"
	"github.com/yassineeljal/volt/server/internal/store"
)

const smallBody = 16 * 1024

// prelogin answers the same way for unknown accounts: a salt that does not change, with the
// default parameters of the app.
func (a *api) prelogin(w http.ResponseWriter, r *http.Request) {
	username, ok := normalizeUsername(r.URL.Query().Get("user"))
	if !ok {
		writeError(w, http.StatusBadRequest, "invalid_request")
		return
	}
	mac := hmac.New(sha256.New, a.secret)
	mac.Write([]byte("prelogin-salt:" + username))
	kdf := store.KDF{
		Algorithm: argon2id13, MemoryKiB: 64 * 1024, Iterations: 3, Parallelism: 1,
		Salt: mac.Sum(nil)[:saltLength],
	}
	account, err := a.store.AccountByUsername(r.Context(), username)
	switch {
	case err == nil:
		kdf = account.Vault.KDF
	case !errors.Is(err, store.ErrNotFound):
		internalError(r.Context(), w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]store.KDF{"kdf": kdf})
}

type signUpRequest struct {
	User            string `json:"user"`
	AuthKey         []byte `json:"auth_key"`
	RecoveryAuthKey []byte `json:"recovery_auth_key"`
	store.Vault
}

func (a *api) signUp(w http.ResponseWriter, r *http.Request) {
	var req signUpRequest
	if !decode(w, r, smallBody, &req) {
		return
	}
	username, ok := normalizeUsername(req.User)
	if !ok || len(req.AuthKey) != keyLength || len(req.RecoveryAuthKey) != keyLength ||
		!uuidPattern.MatchString(req.VaultID) || req.FormatVersion != formatVersion ||
		!validKDF(req.KDF) || len(req.WrappedVaultKey) != wrappedKeyLength ||
		len(req.WrappedVaultKeyRecovery) != wrappedKeyLength {
		writeError(w, http.StatusBadRequest, "invalid_request")
		return
	}
	authentication, err := a.credential(r.Context(), req.AuthKey)
	if err != nil {
		internalError(r.Context(), w, err)
		return
	}
	recovery, err := a.credential(r.Context(), req.RecoveryAuthKey)
	if err != nil {
		internalError(r.Context(), w, err)
		return
	}
	err = a.store.CreateAccount(r.Context(), store.Account{
		Username: username, Auth: authentication, Recovery: recovery, Vault: req.Vault,
	})
	switch {
	case errors.Is(err, store.ErrExists):
		writeError(w, http.StatusConflict, "user_exists")
	case err != nil:
		internalError(r.Context(), w, err)
	default:
		w.WriteHeader(http.StatusCreated)
	}
}

func (a *api) credential(ctx context.Context, key []byte) (store.Credential, error) {
	hash, salt, err := a.hasher.Hash(ctx, key)
	return store.Credential{Hash: hash, Salt: salt}, err
}

// check returns the account of username if key matches the credential that pick selects. It
// answers the request itself otherwise, without telling an unknown account from a wrong key.
func (a *api) check(
	w http.ResponseWriter, r *http.Request, username string, key []byte,
	pick func(store.Account) store.Credential,
) (store.Account, bool) {
	username, ok := normalizeUsername(username)
	if !ok || len(key) != keyLength {
		writeError(w, http.StatusBadRequest, "invalid_request")
		return store.Account{}, false
	}
	account, err := a.store.AccountByUsername(r.Context(), username)
	found := err == nil
	if err != nil && !errors.Is(err, store.ErrNotFound) {
		internalError(r.Context(), w, err)
		return store.Account{}, false
	}
	credential := store.Credential{Salt: make([]byte, saltLength)}
	if found {
		credential = pick(account)
	}
	match, err := a.hasher.Verify(r.Context(), key, credential.Hash, credential.Salt)
	if err != nil {
		internalError(r.Context(), w, err)
		return store.Account{}, false
	}
	if !found || !match {
		writeError(w, http.StatusUnauthorized, "unauthorized")
		return store.Account{}, false
	}
	return account, true
}

func authCredential(a store.Account) store.Credential     { return a.Auth }
func recoveryCredential(a store.Account) store.Credential { return a.Recovery }

type tokenResponse struct {
	Token    string `json:"token"`
	DeviceID string `json:"device_id"`
}

func (a *api) login(w http.ResponseWriter, r *http.Request) {
	var req struct {
		User       string `json:"user"`
		AuthKey    []byte `json:"auth_key"`
		DeviceName string `json:"device_name"`
	}
	if !decode(w, r, smallBody, &req) {
		return
	}
	if !validDeviceName(req.DeviceName) {
		writeError(w, http.StatusBadRequest, "invalid_request")
		return
	}
	account, ok := a.check(w, r, req.User, req.AuthKey, authCredential)
	if !ok {
		return
	}
	token, hash := auth.NewToken()
	deviceID, err := a.store.CreateDevice(
		r.Context(), account.ID, account.Auth.Hash, hash, req.DeviceName)
	switch {
	case errors.Is(err, store.ErrNotFound):
		writeError(w, http.StatusUnauthorized, "unauthorized")
	case err != nil:
		internalError(r.Context(), w, err)
	default:
		writeJSON(w, http.StatusOK, tokenResponse{Token: token, DeviceID: deviceID})
	}
}

func (a *api) logout(w http.ResponseWriter, r *http.Request, session store.Session) {
	if err := a.store.RevokeDevice(r.Context(), session.DeviceID); err != nil {
		internalError(r.Context(), w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// startRecovery gives the recovery copy of the vault key to whoever holds the recovery key.
func (a *api) startRecovery(w http.ResponseWriter, r *http.Request) {
	var req struct {
		User            string `json:"user"`
		RecoveryAuthKey []byte `json:"recovery_auth_key"`
	}
	if !decode(w, r, smallBody, &req) {
		return
	}
	account, ok := a.check(w, r, req.User, req.RecoveryAuthKey, recoveryCredential)
	if !ok {
		return
	}
	writeJSON(w, http.StatusOK, struct {
		VaultID                 string `json:"vault_id"`
		FormatVersion           int16  `json:"format_version"`
		WrappedVaultKeyRecovery []byte `json:"wrapped_vk_recovery"`
	}{account.Vault.VaultID, account.Vault.FormatVersion, account.Vault.WrappedVaultKeyRecovery})
}

// recover sets a new password and signs in. It is the only thing the recovery key gives a token
// for, so a recovery always replaces the password and signs the other devices out.
func (a *api) recover(w http.ResponseWriter, r *http.Request) {
	var req struct {
		User            string    `json:"user"`
		RecoveryAuthKey []byte    `json:"recovery_auth_key"`
		AuthKey         []byte    `json:"auth_key"`
		KDF             store.KDF `json:"kdf"`
		WrappedVaultKey []byte    `json:"wrapped_vk"`
		DeviceName      string    `json:"device_name"`
	}
	if !decode(w, r, smallBody, &req) {
		return
	}
	if !validDeviceName(req.DeviceName) || len(req.AuthKey) != keyLength || !validKDF(req.KDF) ||
		len(req.WrappedVaultKey) != wrappedKeyLength {
		writeError(w, http.StatusBadRequest, "invalid_request")
		return
	}
	account, ok := a.check(w, r, req.User, req.RecoveryAuthKey, recoveryCredential)
	if !ok {
		return
	}
	credential, err := a.credential(r.Context(), req.AuthKey)
	if err != nil {
		internalError(r.Context(), w, err)
		return
	}
	token, hash := auth.NewToken()
	deviceID, err := a.store.ResetPassword(r.Context(), account.ID, credential, req.KDF,
		req.WrappedVaultKey, hash, req.DeviceName)
	if err != nil {
		internalError(r.Context(), w, err)
		return
	}
	writeJSON(w, http.StatusOK, tokenResponse{Token: token, DeviceID: deviceID})
}

func (a *api) vault(w http.ResponseWriter, r *http.Request, session store.Session) {
	account, err := a.store.AccountByID(r.Context(), session.AccountID)
	if err != nil {
		internalError(r.Context(), w, err)
		return
	}
	writeJSON(w, http.StatusOK, account.Vault)
}
