package store

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
)

// Item is an encrypted item as the server knows it.
type Item struct {
	ID      string `json:"id"`
	Rev     int64  `json:"rev"`
	Blob    []byte `json:"blob"`
	Deleted bool   `json:"deleted"`
	Seq     int64  `json:"seq"`
}

// Change is one pushed write. BaseRev is the revision it replaces, 0 for a new item.
type Change struct {
	ID        string `json:"id"`
	BaseRev   int64  `json:"base_rev"`
	Rev       int64  `json:"rev"`
	Blob      []byte `json:"blob"`
	Deleted   bool   `json:"deleted"`
	RequestID string `json:"request_id"`
}

// Result statuses of a change.
const (
	Applied  = "applied"
	Conflict = "conflict"
)

// Result tells what happened to one change.
type Result struct {
	ID        string `json:"id"`
	RequestID string `json:"request_id"`
	Status    string `json:"status"`
	Seq       int64  `json:"seq,omitempty"`
	// Current is the stored item on a conflict, absent if the server has none.
	Current *Item `json:"current,omitempty"`
}

// Changes returns, in order, the items written after since. It stops after maxItems items or once
// the blobs reach maxBytes, and then reports that there are more.
func (s *Store) Changes(
	ctx context.Context, accountID string, since int64, maxItems, maxBytes int,
) (items []Item, more bool, err error) {
	rows, err := s.pool.Query(ctx, `SELECT item_id, rev, blob, deleted, seq FROM items
		WHERE account_id = $1 AND seq > $2 ORDER BY seq LIMIT $3`,
		accountID, since, maxItems+1)
	if err != nil {
		return nil, false, err
	}
	defer rows.Close()
	size := 0
	items = []Item{}
	for rows.Next() {
		if len(items) == maxItems || size >= maxBytes {
			return items, true, nil
		}
		var item Item
		if err := rows.Scan(&item.ID, &item.Rev, &item.Blob, &item.Deleted, &item.Seq); err != nil {
			return nil, false, err
		}
		size += len(item.Blob)
		items = append(items, item)
	}
	return items, false, rows.Err()
}

// Push applies each change whose BaseRev is the stored revision and reports the others as
// conflicts.
func (s *Store) Push(ctx context.Context, accountID string, changes []Change) ([]Result, error) {
	var results []Result
	err := s.inTx(ctx, func(tx pgx.Tx) error {
		results = make([]Result, 0, len(changes))
		// The lock makes the writes of one account commit in sequence order. Without it, a pull
		// could move its cursor past a lower sequence number that is not committed yet.
		var seq int64
		if err := tx.QueryRow(ctx,
			"SELECT last_seq FROM accounts WHERE id = $1 FOR UPDATE", accountID).
			Scan(&seq); err != nil {
			return err
		}
		for _, change := range changes {
			result, err := apply(ctx, tx, accountID, change, &seq)
			if err != nil {
				return err
			}
			results = append(results, result)
		}
		_, err := tx.Exec(ctx, "UPDATE accounts SET last_seq = $2 WHERE id = $1", accountID, seq)
		return err
	})
	if err != nil {
		return nil, err
	}
	return results, nil
}

func apply(
	ctx context.Context, tx pgx.Tx, accountID string, change Change, seq *int64,
) (Result, error) {
	result := Result{ID: change.ID, RequestID: change.RequestID, Status: Applied}

	var sameChange bool
	err := tx.QueryRow(ctx, `SELECT item_id = $3 AND rev = $4, seq FROM applied_requests
		WHERE account_id = $1 AND request_id = $2`,
		accountID, change.RequestID, change.ID, change.Rev).Scan(&sameChange, &result.Seq)
	switch {
	case err == nil && sameChange:
		return result, nil
	case err == nil:
		return Result{}, ErrRequestReused
	case !errors.Is(err, pgx.ErrNoRows):
		return Result{}, err
	}

	current := Item{ID: change.ID}
	err = tx.QueryRow(ctx, `SELECT rev, blob, deleted, seq FROM items
		WHERE account_id = $1 AND item_id = $2`, accountID, change.ID).
		Scan(&current.Rev, &current.Blob, &current.Deleted, &current.Seq)
	found := err == nil
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return Result{}, err
	}
	// A missing item has revision 0.
	if change.BaseRev != current.Rev {
		result.Status = Conflict
		if found {
			result.Current = &current
		}
		return result, nil
	}

	*seq++
	result.Seq = *seq
	if _, err := tx.Exec(ctx, `INSERT INTO items (account_id, item_id, rev, seq, blob, deleted)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (account_id, item_id) DO UPDATE
		SET rev = $3, seq = $4, blob = $5, deleted = $6, updated_at = now()`,
		accountID, change.ID, change.Rev, *seq, change.Blob, change.Deleted); err != nil {
		return Result{}, err
	}
	_, err = tx.Exec(ctx, `INSERT INTO applied_requests (account_id, request_id, item_id, rev, seq)
		VALUES ($1, $2, $3, $4, $5)`,
		accountID, change.RequestID, change.ID, change.Rev, *seq)
	return result, err
}
