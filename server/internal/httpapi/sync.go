package httpapi

import (
	"errors"
	"net/http"
	"strconv"

	"github.com/yassineeljal/volt/server/internal/store"
)

const (
	maxChanges   = 100
	pushBody     = 8 * 1024 * 1024
	pullItems    = 200
	pullMaxBytes = 4 * 1024 * 1024
)

type pullResponse struct {
	Items []store.Item `json:"items"`
	// Cursor is the since of the next pull.
	Cursor int64 `json:"cursor"`
	More   bool  `json:"more"`
}

func (a *api) pull(w http.ResponseWriter, r *http.Request, session store.Session) {
	since := int64(0)
	if raw := r.URL.Query().Get("since"); raw != "" {
		value, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || value < 0 {
			writeError(w, http.StatusBadRequest, "invalid_request")
			return
		}
		since = value
	}
	items, more, err := a.store.Changes(
		r.Context(), session.AccountID, since, pullItems, pullMaxBytes)
	if err != nil {
		internalError(r.Context(), w, err)
		return
	}
	response := pullResponse{Items: items, Cursor: since, More: more}
	if len(items) > 0 {
		response.Cursor = items[len(items)-1].Seq
	}
	writeJSON(w, http.StatusOK, response)
}

func (a *api) push(w http.ResponseWriter, r *http.Request, session store.Session) {
	var req struct {
		Changes []store.Change `json:"changes"`
	}
	if !decode(w, r, pushBody, &req) {
		return
	}
	valid := len(req.Changes) > 0 && len(req.Changes) <= maxChanges
	for _, change := range req.Changes {
		valid = valid && validChange(change)
	}
	if !valid {
		writeError(w, http.StatusBadRequest, "invalid_request")
		return
	}
	results, err := a.store.Push(r.Context(), session.AccountID, req.Changes)
	switch {
	case errors.Is(err, store.ErrRequestReused):
		writeError(w, http.StatusBadRequest, "request_id_reused")
	case err != nil:
		internalError(r.Context(), w, err)
	default:
		writeJSON(w, http.StatusOK, map[string][]store.Result{"results": results})
	}
}
