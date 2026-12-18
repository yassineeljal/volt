-- +goose Up
CREATE TABLE accounts (
    id                  uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    username            text        NOT NULL UNIQUE,
    auth_hash           bytea       NOT NULL,
    auth_salt           bytea       NOT NULL,
    recovery_hash       bytea       NOT NULL,
    recovery_salt       bytea       NOT NULL,
    vault_id            uuid        NOT NULL,
    format_version      smallint    NOT NULL,
    kdf_algorithm       smallint    NOT NULL,
    kdf_memory_kib      integer     NOT NULL,
    kdf_iterations      integer     NOT NULL,
    kdf_parallelism     smallint    NOT NULL,
    kdf_salt            bytea       NOT NULL,
    wrapped_vk          bytea       NOT NULL,
    wrapped_vk_recovery bytea       NOT NULL,
    -- Sequence number of the last item write of this account: the sync cursor.
    last_seq            bigint      NOT NULL DEFAULT 0,
    created_at          timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE devices (
    id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id uuid        NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    token_hash bytea       NOT NULL UNIQUE,
    name       text        NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    last_seen  timestamptz NOT NULL DEFAULT now(),
    revoked    boolean     NOT NULL DEFAULT false
);
CREATE INDEX devices_account ON devices (account_id);

CREATE TABLE items (
    account_id uuid        NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    item_id    uuid        NOT NULL,
    rev        bigint      NOT NULL CHECK (rev > 0),
    seq        bigint      NOT NULL,
    blob       bytea       NOT NULL,
    deleted    boolean     NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, item_id),
    UNIQUE (account_id, seq)
);

-- Applied pushes, so that a request replayed after a lost response is not a conflict.
CREATE TABLE applied_requests (
    account_id uuid   NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    request_id uuid   NOT NULL,
    item_id    uuid   NOT NULL,
    rev        bigint NOT NULL,
    seq        bigint NOT NULL,
    PRIMARY KEY (account_id, request_id)
);

-- +goose Down
DROP TABLE applied_requests, items, devices, accounts;
