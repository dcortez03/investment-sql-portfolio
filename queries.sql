-- ============================================================
-- SQL Portfolio Project: Investment Analytics / Reporting (SQLite)
-- Author: (Your Name)
-- Last updated: 2026-01-09
-- ============================================================

-- 0) RESET -----------------------------------------------------
DROP TABLE IF EXISTS prices;
DROP TABLE IF EXISTS trades;
DROP TABLE IF EXISTS securities;

-- 1) SCHEMA ----------------------------------------------------
CREATE TABLE securities (
  ticker TEXT PRIMARY KEY,
  company_name TEXT NOT NULL,
  sector TEXT NOT NULL
);

CREATE TABLE trades (
  trade_id INTEGER PRIMARY KEY,
  trade_date TEXT NOT NULL,     -- YYYY-MM-DD
  ticker TEXT NOT NULL,
  side TEXT NOT NULL CHECK (side IN ('BUY','SELL')),
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  price REAL NOT NULL CHECK (price > 0),
  account TEXT NOT NULL,
  FOREIGN KEY (ticker) REFERENCES securities(ticker)
);

CREATE TABLE prices (
  price_date TEXT NOT NULL,     -- YYYY-MM-DD
  ticker TEXT NOT NULL,
  close REAL NOT NULL CHECK (close > 0),
  PRIMARY KEY (price_date, ticker),
  FOREIGN KEY (ticker) REFERENCES securities(ticker)
);

-- 2) SAMPLE DATA -----------------------------------------------
INSERT INTO securities (ticker, company_name, sector) VALUES
('AAPL','Apple Inc.','Technology'),
('MSFT','Microsoft Corp.','Technology'),
('JPM','JPMorgan Chase & Co.','Financials'),
('XOM','Exxon Mobil Corp.','Energy'),
('JNJ','Johnson & Johnson','Healthcare');

INSERT INTO trades (trade_id, trade_date, ticker, side, quantity, price, account) VALUES
(1,'2025-12-30','AAPL','BUY',  20, 195.00,'IRA'),
(2,'2025-12-30','MSFT','BUY',  10, 410.00,'IRA'),
(3,'2025-12-31','JPM','BUY',   15, 173.50,'Taxable'),
(4,'2026-01-02','AAPL','SELL',  5, 198.00,'IRA'),
(5,'2026-01-03','XOM','BUY',   30, 102.25,'Taxable'),
(6,'2026-01-03','JNJ','BUY',   12, 156.40,'IRA');

INSERT INTO prices (price_date, ticker, close) VALUES
('2025-12-30','AAPL',194.20), ('2025-12-30','MSFT',408.10), ('2025-12-30','JPM',172.80), ('2025-12-30','XOM',101.50), ('2025-12-30','JNJ',155.20),
('2025-12-31','AAPL',196.90), ('2025-12-31','MSFT',412.40), ('2025-12-31','JPM',174.10), ('2025-12-31','XOM',102.10), ('2025-12-31','JNJ',156.10),
('2026-01-02','AAPL',197.80), ('2026-01-02','MSFT',415.30), ('2026-01-02','JPM',173.40), ('2026-01-02','XOM',103.00), ('2026-01-02','JNJ',155.80),
('2026-01-03','AAPL',199.10), ('2026-01-03','MSFT',417.20), ('2026-01-03','JPM',175.00), ('2026-01-03','XOM',102.60), ('2026-01-03','JNJ',156.90);

-- 3) DATA QUALITY CHECKS ---------------------------------------
-- 3a) Trades with tickers missing in the security master (should be 0 rows)
SELECT t.*
FROM trades t
LEFT JOIN securities s ON s.ticker = t.ticker
WHERE s.ticker IS NULL;

-- 3b) Duplicate trades check (same date/ticker/side/qty/price/account)
SELECT trade_date, ticker, side, quantity, price, account, COUNT(*) AS dup_count
FROM trades
GROUP BY trade_date, ticker, side, quantity, price, account
HAVING COUNT(*) > 1;

-- 4) HOLDINGS (Net Shares) -------------------------------------
WITH signed_trades AS (
  SELECT
    account,
    ticker,
    trade_date,
    CASE WHEN side='BUY' THEN quantity ELSE -quantity END AS signed_qty
  FROM trades
)
SELECT
  account,
  ticker,
  SUM(signed_qty) AS shares
FROM signed_trades
GROUP BY account, ticker
HAVING SUM(signed_qty) <> 0
ORDER BY account, ticker;

-- 5) LATEST PRICE SNAPSHOT -------------------------------------
WITH latest_price_date AS (
  SELECT MAX(price_date) AS max_date FROM prices
)
SELECT p.ticker, p.price_date, p.close
FROM prices p
JOIN latest_price_date d ON p.price_date = d.max_date
ORDER BY p.ticker;

-- 6) MARKET VALUE + SECTOR EXPOSURE -----------------------------
WITH positions AS (
  SELECT
    account,
    ticker,
    SUM(CASE WHEN side='BUY' THEN quantity ELSE -quantity END) AS shares
  FROM trades
  GROUP BY account, ticker
),
latest_price_date AS (
  SELECT MAX(price_date) AS max_date FROM prices
),
latest_prices AS (
  SELECT p.ticker, p.close
  FROM prices p
  JOIN latest_price_date d ON p.price_date = d.max_date
),
market_values AS (
  SELECT
    pos.account,
    pos.ticker,
    pos.shares,
    lp.close,
    (pos.shares * lp.close) AS market_value
  FROM positions pos
  JOIN latest_prices lp ON lp.ticker = pos.ticker
)
SELECT
  s.sector,
  ROUND(SUM(mv.market_value), 2) AS sector_market_value
FROM market_values mv
JOIN securities s ON s.ticker = mv.ticker
GROUP BY s.sector
ORDER BY sector_market_value DESC;

-- 7) CONCENTRATION (TOP POSITIONS) ------------------------------
WITH positions AS (
  SELECT
    ticker,
    SUM(CASE WHEN side='BUY' THEN quantity ELSE -quantity END) AS shares
  FROM trades
  GROUP BY ticker
),
latest_price_date AS (SELECT MAX(price_date) AS max_date FROM prices),
latest_prices AS (
  SELECT p.ticker, p.close
  FROM prices p
  JOIN latest_price_date d ON p.price_date = d.max_date
),
mv AS (
  SELECT
    pos.ticker,
    pos.shares,
    lp.close,
    (pos.shares * lp.close) AS market_value
  FROM positions pos
  JOIN latest_prices lp ON lp.ticker = pos.ticker
),
tot AS (SELECT SUM(market_value) AS total_mv FROM mv)
SELECT
  mv.ticker,
  ROUND(mv.market_value, 2) AS market_value,
  ROUND(100.0 * mv.market_value / tot.total_mv, 2) AS weight_pct
FROM mv, tot
ORDER BY mv.market_value DESC;

-- 8) DAILY RETURNS + VOLATILITY (per ticker) --------------------
-- Daily return = (close - prev_close) / prev_close
-- Volatility here = sample stdev of daily returns (computed via avg & avg(x^2))
WITH r AS (
  SELECT
    price_date,
    ticker,
    close,
    LAG(close) OVER (PARTITION BY ticker ORDER BY price_date) AS prev_close
  FROM prices
),
returns AS (
  SELECT
    price_date,
    ticker,
    (close - prev_close) / prev_close AS daily_ret
  FROM r
  WHERE prev_close IS NOT NULL
),
stats AS (
  SELECT
    ticker,
    AVG(daily_ret) AS avg_ret,
    AVG(daily_ret * daily_ret) AS avg_ret_sq,
    COUNT(*) AS n
  FROM returns
  GROUP BY ticker
)
SELECT
  ticker,
  n AS return_days,
  ROUND(avg_ret, 6) AS avg_daily_return,
  ROUND(
    CASE
      WHEN n > 1 THEN sqrt( (avg_ret_sq - (avg_ret * avg_ret)) * (CAST(n AS REAL) / (n - 1)) )
      ELSE NULL
    END
  , 6) AS daily_volatility
FROM stats
ORDER BY daily_volatility DESC;

-- 9) TOP MOVERS (1-day % change) --------------------------------
WITH pc AS (
  SELECT
    price_date,
    ticker,
    close,
    LAG(close) OVER (PARTITION BY ticker ORDER BY price_date) AS prev_close
  FROM prices
)
SELECT
  price_date,
  ticker,
  ROUND(100.0 * (close - prev_close) / prev_close, 2) AS pct_change
FROM pc
WHERE prev_close IS NOT NULL
ORDER BY price_date DESC, ABS(pct_change) DESC
LIMIT 10;

-- 10) DAILY PORTFOLIO P&L (mark-to-market) ----------------------
-- P&L = daily price change * prior day shares
WITH dates AS (
  SELECT DISTINCT price_date AS d FROM prices
),
tickers AS (
  SELECT ticker FROM securities
),
grid AS (
  SELECT d.d AS price_date, t.ticker
  FROM dates d CROSS JOIN tickers t
),
daily_close AS (
  SELECT g.price_date, g.ticker, p.close
  FROM grid g
  LEFT JOIN prices p
    ON p.price_date = g.price_date AND p.ticker = g.ticker
),
price_changes AS (
  SELECT
    price_date,
    ticker,
    close,
    LAG(close) OVER (PARTITION BY ticker ORDER BY price_date) AS prev_close
  FROM daily_close
),
shares_by_day AS (
  SELECT
    p.price_date,
    p.ticker,
    SUM(CASE WHEN t.side='BUY' THEN t.quantity ELSE -t.quantity END) AS net_traded
  FROM prices p
  LEFT JOIN trades t
    ON t.ticker = p.ticker AND t.trade_date = p.price_date
  GROUP BY p.price_date, p.ticker
),
cum_shares AS (
  SELECT
    price_date,
    ticker,
    SUM(net_traded) OVER (PARTITION BY ticker ORDER BY price_date) AS shares_eod
  FROM shares_by_day
),
pnl AS (
  SELECT
    pc.price_date,
    pc.ticker,
    (pc.close - pc.prev_close) AS price_change,
    LAG(cs.shares_eod) OVER (PARTITION BY pc.ticker ORDER BY pc.price_date) AS shares_bod
  FROM price_changes pc
  JOIN cum_shares cs
    ON cs.price_date = pc.price_date AND cs.ticker = pc.ticker
  WHERE pc.prev_close IS NOT NULL
)
SELECT
  price_date,
  ROUND(SUM(COALESCE(price_change * shares_bod, 0)), 2) AS total_daily_pnl
FROM pnl
GROUP BY price_date
ORDER BY price_date;

-- 11) TRADE NOTIONAL REPORT -------------------------------------
SELECT
  trade_date,
  account,
  ticker,
  side,
  quantity,
  price,
  ROUND(quantity * price, 2) AS notional
FROM trades
ORDER BY trade_date, account, ticker;
