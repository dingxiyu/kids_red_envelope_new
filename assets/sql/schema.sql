-- 压岁钱小金库 V2.11 — 14 张范式化 SQLite 表（新增 gifts / gift_redemptions 礼物兑换）+ 防硬删双触发器
-- 精度约定：
--   amount_minor / fee_minor / principal_minor / repaid_minor -> INTEGER 最小货币单位（分/cents，×100）
--   qty_scaled               -> INTEGER 股数/份额放大 10^6
--   price_scaled             -> INTEGER 单价放大 10^4
--   fx_rate_scaled / rate_scaled -> INTEGER 汇率放大 10^6
--   rate_bps                 -> INTEGER 年化利率基点（1% = 100 bps）
-- 成交本金（分）= ROUND(qty_scaled * price_scaled / 100000000.0)

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS children (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    name             TEXT    NOT NULL,
    avatar_key       TEXT    NOT NULL DEFAULT 'bear',
    theme_color      TEXT    NOT NULL DEFAULT '#FF8A4C',
    birth_date       TEXT,
    handover_date    TEXT,
    default_currency TEXT    NOT NULL DEFAULT 'CNY' CHECK (length(default_currency) = 3),
    created_at       TEXT    NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS accounts (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    child_id     INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
    name         TEXT    NOT NULL,
    account_type TEXT    NOT NULL CHECK (account_type IN (
                     'CASH_POCKET','BANK_DEMAND','BANK_FIXED','BROKERAGE'
                 )),
    currency     TEXT    NOT NULL DEFAULT 'CNY' CHECK (length(currency) = 3),
    is_archived  INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
    created_at   TEXT    NOT NULL DEFAULT (datetime('now')),
    UNIQUE (child_id, name)
);

CREATE TABLE IF NOT EXISTS assets (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    symbol      TEXT    NOT NULL,
    name        TEXT    NOT NULL,
    asset_type  TEXT    NOT NULL CHECK (asset_type IN ('CASH','STOCK','ETF')),
    market      TEXT    NOT NULL DEFAULT 'NONE' CHECK (market IN ('NONE','CN_A','HK','US')),
    currency    TEXT    NOT NULL DEFAULT 'CNY' CHECK (length(currency) = 3),
    price_scale INTEGER NOT NULL DEFAULT 10000 CHECK (price_scale > 0),
    qty_scale   INTEGER NOT NULL DEFAULT 1000000 CHECK (qty_scale > 0),
    thesis_note TEXT,
    dividend_yield_bps INTEGER NOT NULL DEFAULT 0 CHECK (dividend_yield_bps >= 0),
    is_active   INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    created_at  TEXT    NOT NULL DEFAULT (datetime('now')),
    UNIQUE (market, symbol)
);

CREATE TABLE IF NOT EXISTS red_envelope_sources (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    name              TEXT    NOT NULL UNIQUE,
    relationship_type TEXT    NOT NULL CHECK (relationship_type IN (
                          'GRANDPARENT','RELATIVE','FRIEND','OTHER'
                      )),
    sort_order        INTEGER NOT NULL DEFAULT 0,
    is_system         INTEGER NOT NULL DEFAULT 0 CHECK (is_system IN (0, 1))
);

CREATE TABLE IF NOT EXISTS transactions (
    id                INTEGER PRIMARY KEY AUTOINCREMENT,
    group_id          TEXT,
    child_id          INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
    account_id        INTEGER NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    asset_id          INTEGER REFERENCES assets(id) ON DELETE RESTRICT,
    source_id         INTEGER REFERENCES red_envelope_sources(id) ON DELETE SET NULL,
    tx_type           TEXT    NOT NULL CHECK (tx_type IN (
                          'RED_ENVELOPE','TRANSFER','EXPENSE',
                          'INTEREST','DIVIDEND','BUY','SELL','FEE','SPLIT','REVERSAL'
                      )),
    amount_minor      INTEGER NOT NULL,
    currency          TEXT    NOT NULL CHECK (length(currency) = 3),
    fx_rate_scaled    INTEGER NOT NULL DEFAULT 1000000 CHECK (fx_rate_scaled > 0),
    tx_date           TEXT    NOT NULL,
    approval_status   TEXT    NOT NULL DEFAULT 'confirmed' CHECK (approval_status IN (
                          'pending_parent','confirmed','rejected'
                      )),
    confirmed_by      TEXT,
    confirmed_at      TEXT,
    reversal_of_tx_id INTEGER REFERENCES transactions(id) ON DELETE RESTRICT,
    reversal_reason   TEXT,
    sticker_or_note   TEXT,
    voice_memo_path   TEXT,
    created_at        TEXT    NOT NULL DEFAULT (datetime('now')),
    CHECK (reversal_of_tx_id IS NULL OR reversal_reason IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS trade_details (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    tx_id           INTEGER NOT NULL UNIQUE REFERENCES transactions(id) ON DELETE CASCADE,
    asset_id        INTEGER NOT NULL REFERENCES assets(id) ON DELETE RESTRICT,
    trade_action    TEXT    NOT NULL CHECK (trade_action IN (
                        'BUY','SELL','SPLIT_IN','DIVIDEND_SHARE','REVERSAL'
                    )),
    qty_scaled      INTEGER NOT NULL,
    price_scaled    INTEGER NOT NULL DEFAULT 0 CHECK (price_scaled >= 0),
    fee_minor       INTEGER NOT NULL DEFAULT 0 CHECK (fee_minor >= 0),
    currency        TEXT    NOT NULL CHECK (length(currency) = 3),
    split_ratio_num INTEGER CHECK (split_ratio_num IS NULL OR split_ratio_num > 0),
    split_ratio_den INTEGER CHECK (split_ratio_den IS NULL OR split_ratio_den > 0),
    settled_at      TEXT
);

CREATE TABLE IF NOT EXISTS asset_prices (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    asset_id     INTEGER NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
    price_scaled INTEGER NOT NULL CHECK (price_scaled >= 0),
    currency     TEXT    NOT NULL CHECK (length(currency) = 3),
    source       TEXT    NOT NULL CHECK (source IN ('MANUAL','AUTO')),
    price_date   TEXT    NOT NULL,
    updated_at   TEXT    NOT NULL DEFAULT (datetime('now')),
    UNIQUE (asset_id, price_date, source)
);

CREATE TABLE IF NOT EXISTS goals (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    child_id            INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
    title               TEXT    NOT NULL,
    goal_kind           TEXT    NOT NULL DEFAULT 'CONSUMPTION' CHECK (goal_kind IN ('ASSET','CONSUMPTION')),
    target_amount_minor INTEGER NOT NULL CHECK (target_amount_minor > 0),
    saved_amount_minor  INTEGER NOT NULL DEFAULT 0 CHECK (saved_amount_minor >= 0),
    currency            TEXT    NOT NULL DEFAULT 'CNY' CHECK (length(currency) = 3),
    linked_account_id   INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    deadline_date       TEXT,
    status              TEXT    NOT NULL DEFAULT 'ACTIVE' CHECK (status IN (
                            'ACTIVE','COMPLETED','ARCHIVED'
                        )),
    created_at          TEXT    NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS liabilities (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    child_id        INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
    title           TEXT    NOT NULL,
    principal_minor INTEGER NOT NULL CHECK (principal_minor > 0),
    repaid_minor    INTEGER NOT NULL DEFAULT 0 CHECK (repaid_minor >= 0),
    rate_bps        INTEGER NOT NULL DEFAULT 0 CHECK (rate_bps >= 0),
    currency        TEXT    NOT NULL DEFAULT 'CNY' CHECK (length(currency) = 3),
    status          TEXT    NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','PAID_OFF')),
    due_date        TEXT,
    note            TEXT,
    created_at      TEXT    NOT NULL DEFAULT (datetime('now')),
    paid_off_at     TEXT
);

CREATE TABLE IF NOT EXISTS fx_rates (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    base_currency  TEXT    NOT NULL CHECK (length(base_currency) = 3),
    quote_currency TEXT    NOT NULL CHECK (length(quote_currency) = 3),
    rate_scaled    INTEGER NOT NULL CHECK (rate_scaled > 0),
    rate_date      TEXT    NOT NULL,
    source         TEXT    NOT NULL CHECK (source IN ('MANUAL','AUTO')),
    updated_at     TEXT    NOT NULL DEFAULT (datetime('now')),
    UNIQUE (base_currency, quote_currency, rate_date)
);


CREATE TABLE IF NOT EXISTS app_settings (
    key        TEXT PRIMARY KEY,
    value      TEXT NOT NULL,
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS points_ledger (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    child_id       INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
    points_delta   INTEGER NOT NULL,
    category       TEXT    NOT NULL CHECK (category IN (
                       'CHORE','HOMEWORK','GOOD_GRADE','TEACHER_PRAISE','OTHER','REDEEM','PENALTY'
                   )),
    note           TEXT,
    tx_date        TEXT    NOT NULL,
    redeemed_tx_id INTEGER REFERENCES transactions(id) ON DELETE SET NULL,
    created_at     TEXT    NOT NULL DEFAULT (datetime('now'))
);

INSERT OR IGNORE INTO app_settings (key, value) VALUES ('points_rate_minor', '100');
INSERT OR IGNORE INTO app_settings (key, value) VALUES ('parent_password_hash', '');
INSERT OR IGNORE INTO app_settings (key, value) VALUES ('parent_password_hint', '');

CREATE INDEX IF NOT EXISTS idx_tx_child_date  ON transactions(child_id, tx_date DESC);
CREATE INDEX IF NOT EXISTS idx_tx_account     ON transactions(account_id, tx_date DESC);
CREATE INDEX IF NOT EXISTS idx_tx_source_type ON transactions(child_id, tx_type, source_id, tx_date);
CREATE INDEX IF NOT EXISTS idx_tx_status      ON transactions(approval_status, child_id, tx_date DESC);
CREATE INDEX IF NOT EXISTS idx_tx_reversal    ON transactions(reversal_of_tx_id) WHERE reversal_of_tx_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uniq_tx_single_reversal ON transactions(reversal_of_tx_id) WHERE reversal_of_tx_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_tx_group       ON transactions(group_id) WHERE group_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_trade_asset    ON trade_details(asset_id);
CREATE INDEX IF NOT EXISTS idx_price_asset    ON asset_prices(asset_id, price_date DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_fx_pair_date   ON fx_rates(base_currency, quote_currency, rate_date DESC);
CREATE INDEX IF NOT EXISTS idx_goals_status   ON goals(child_id, status);
CREATE INDEX IF NOT EXISTS idx_liabilities_child_status ON liabilities(child_id, status);
CREATE INDEX IF NOT EXISTS idx_points_child_date ON points_ledger(child_id, tx_date DESC, id DESC);

-- 礼物目录（家长可配置，孩子可用积分或现金兑换）
CREATE TABLE IF NOT EXISTS gifts (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    name            TEXT    NOT NULL,
    emoji           TEXT    NOT NULL DEFAULT '🎁',
    description     TEXT,
    points_cost     INTEGER NOT NULL DEFAULT 0 CHECK (points_cost >= 0),
    cash_minor_cost INTEGER NOT NULL DEFAULT 0 CHECK (cash_minor_cost >= 0),
    stock           INTEGER NOT NULL DEFAULT -1,
    is_active       INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    sort_order      INTEGER NOT NULL DEFAULT 0,
    created_at      TEXT    NOT NULL DEFAULT (datetime('now')),
    CHECK (points_cost > 0 OR cash_minor_cost > 0)
);

CREATE TABLE IF NOT EXISTS gift_redemptions (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    child_id         INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
    gift_id          INTEGER NOT NULL REFERENCES gifts(id) ON DELETE RESTRICT,
    points_used      INTEGER NOT NULL DEFAULT 0 CHECK (points_used >= 0),
    cash_minor_used  INTEGER NOT NULL DEFAULT 0 CHECK (cash_minor_used >= 0),
    account_id       INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    tx_id            INTEGER REFERENCES transactions(id) ON DELETE SET NULL,
    points_ledger_id INTEGER REFERENCES points_ledger(id) ON DELETE SET NULL,
    note             TEXT,
    redeemed_at      TEXT    NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_gifts_active ON gifts(is_active, sort_order, id);
CREATE INDEX IF NOT EXISTS idx_gift_redemptions_child ON gift_redemptions(child_id, redeemed_at DESC);

CREATE TRIGGER IF NOT EXISTS trg_tx_no_hard_delete_confirmed
BEFORE DELETE ON transactions
WHEN OLD.approval_status = 'confirmed'
BEGIN
    SELECT RAISE(ABORT, '已确认流水禁止硬删除，请插入冲正记录(reversal_of_tx_id)');
END;

CREATE TRIGGER IF NOT EXISTS trg_tx_no_mutate_confirmed
BEFORE UPDATE OF amount_minor, currency, account_id, child_id, tx_type, tx_date, approval_status ON transactions
WHEN OLD.approval_status = 'confirmed'
BEGIN
    SELECT RAISE(ABORT, '已确认流水核心账务字段不可修改，请插入冲正记录');
END;
