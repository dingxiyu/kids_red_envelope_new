-- [Q1] 查询待家长确认列表（支持按孩子筛选）
SELECT t.id, c.name AS child_name, t.tx_date, t.tx_type, a.name AS account_name,
       t.amount_minor, t.currency, t.sticker_or_note
FROM transactions t
JOIN children c ON c.id = t.child_id
JOIN accounts a ON a.id = t.account_id
WHERE t.approval_status = 'pending_parent'
  AND (:child_id IS NULL OR t.child_id = :child_id)
ORDER BY t.created_at ASC;

-- [Q2] 按年份与赠予人统计某孩子有效压岁钱与红包（剔除已冲正）
SELECT strftime('%Y', t.tx_date) AS year,
       COALESCE(s.name, '未分类') AS source_name,
       COUNT(*) AS gift_count,
       SUM(t.amount_minor) AS total_minor,
       t.currency
FROM transactions t
LEFT JOIN red_envelope_sources s ON s.id = t.source_id
WHERE t.child_id = :child_id
  AND t.tx_type = 'RED_ENVELOPE'
  AND t.approval_status = 'confirmed'
  AND NOT EXISTS (
      SELECT 1 FROM transactions r
      WHERE r.reversal_of_tx_id = t.id
        AND r.approval_status = 'confirmed'
  )
GROUP BY year, source_name, t.currency
ORDER BY year DESC, total_minor DESC;

-- [Q3] 查询某孩子当前总资产与分布（已确认净额 + 收盘估值）
WITH cash_bal AS (
    SELECT a.account_type AS bucket, t.currency,
           SUM(t.amount_minor) AS amount_minor
    FROM transactions t
    JOIN accounts a ON a.id = t.account_id
    WHERE t.child_id = :child_id
      AND t.approval_status = 'confirmed'
    GROUP BY a.account_type, t.currency
),
latest_price AS (
    SELECT ap.asset_id, ap.price_scaled, ap.currency
    FROM asset_prices ap
    WHERE ap.id = (
        SELECT id FROM asset_prices p2
        WHERE p2.asset_id = ap.asset_id
        ORDER BY p2.price_date DESC, p2.id DESC LIMIT 1
    )
),
holdings_mv AS (
    SELECT ast.asset_type AS bucket,
           COALESCE(lp.currency, ast.currency) AS currency,
           CAST(ROUND(SUM(td.qty_scaled) * 1.0 *
                COALESCE(lp.price_scaled, 0) / 100000000.0) AS INTEGER) AS amount_minor
    FROM trade_details td
    JOIN transactions t ON t.id = td.tx_id
    JOIN assets ast ON ast.id = td.asset_id
    LEFT JOIN latest_price lp ON lp.asset_id = td.asset_id
    WHERE t.child_id = :child_id
      AND t.approval_status = 'confirmed'
    GROUP BY td.asset_id
    HAVING SUM(td.qty_scaled) > 0
)
SELECT bucket, currency, SUM(amount_minor) AS amount_minor
FROM (
    SELECT bucket, currency, amount_minor FROM cash_bal WHERE amount_minor <> 0
    UNION ALL
    SELECT bucket, currency, amount_minor FROM holdings_mv
)
GROUP BY bucket, currency;

-- [Q4] 查询某孩子名义持仓成本、市值与“长高/结果”盈亏
WITH latest_price AS (
    SELECT ap.asset_id, ap.price_scaled
    FROM asset_prices ap
    WHERE ap.id = (
        SELECT id FROM asset_prices p2
        WHERE p2.asset_id = ap.asset_id
        ORDER BY p2.price_date DESC, p2.id DESC LIMIT 1
    )
),
div_sum AS (
    SELECT asset_id, SUM(amount_minor) AS dividend_minor
    FROM transactions
    WHERE child_id = :child_id
      AND tx_type = 'DIVIDEND'
      AND approval_status = 'confirmed'
    GROUP BY asset_id
),
pos AS (
    SELECT td.asset_id,
           SUM(td.qty_scaled) AS net_qty_scaled,
           SUM(CASE WHEN td.trade_action = 'BUY' THEN td.qty_scaled ELSE 0 END) AS buy_qty_scaled,
           SUM(CASE WHEN td.trade_action = 'BUY'
                    THEN ROUND(td.qty_scaled * 1.0 * td.price_scaled / 100000000.0) + td.fee_minor
                    ELSE 0 END) AS gross_buy_cost_minor
    FROM trade_details td
    JOIN transactions t ON t.id = td.tx_id
    WHERE t.child_id = :child_id
      AND t.approval_status = 'confirmed'
      AND NOT EXISTS (
          SELECT 1 FROM transactions r
          WHERE r.reversal_of_tx_id = t.id
            AND r.approval_status = 'confirmed'
      )
    GROUP BY td.asset_id
    HAVING SUM(td.qty_scaled) > 0
)
SELECT ast.symbol, ast.name, ast.asset_type,
       ROUND(p.net_qty_scaled / 1000000.0, 4) AS shares,
       ROUND(COALESCE(p.gross_buy_cost_minor * 10000.0 /
             NULLIF(p.buy_qty_scaled, 0), 0), 4) AS avg_cost,
       ROUND(COALESCE(lp.price_scaled, 0) / 10000.0, 4) AS close_price,
       CAST(ROUND(p.net_qty_scaled * 1.0 *
            COALESCE(lp.price_scaled, 0) / 100000000.0) AS INTEGER) AS mv_minor,
       CAST(ROUND(p.net_qty_scaled * 1.0 *
            COALESCE(lp.price_scaled, 0) / 100000000.0) AS INTEGER)
            - CAST(p.gross_buy_cost_minor AS INTEGER) AS unrealized_pnl_minor,
       COALESCE(d.dividend_minor, 0) AS dividend_minor
FROM pos p
JOIN assets ast ON ast.id = p.asset_id
LEFT JOIN latest_price lp ON lp.asset_id = p.asset_id
LEFT JOIN div_sum d ON d.asset_id = p.asset_id
ORDER BY mv_minor DESC;
