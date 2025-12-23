Create Database StockMarket;

-- Total Market Capitalization --

WITH trade_summary AS (
SELECT company_id,SUM(quantity * price) AS market_value,SUM(quantity) AS total_quantity,
SUM(quantity * price) / SUM(quantity) AS share_price,(SUM(quantity * price)) / NULLIF((SUM(quantity * price) / SUM(quantity)), 0) AS outstanding_shares
FROM fact_trades
GROUP BY company_id
)
SELECT company_id,share_price,outstanding_shares,(share_price * outstanding_shares) AS total_market_capitalization
FROM trade_summary ORDER BY total_market_capitalization DESC;

-- avg daily trading volume --

SELECT company_id,AVG(volume) AS avg_daily_trading_volume FROM fact_daily_prices WHERE DATE BETWEEN '2025-01-01' AND '2025-03-31' 
 GROUP BY company_id HAVING AVG(volume)>10000 ORDER BY  avg_daily_trading_volume DESC;

-- top performing sector --
SELECT s.sector_name,SUM(p.quantity * dp.close) AS total_market_value
FROM fact_positions_snapshot p
JOIN dim_company c ON p.company_id = c.company_id
JOIN dim_sector s ON c.sector_id = s.sector_id
JOIN fact_daily_prices dp ON p.company_id = dp.company_id AND p.date = dp.date   
GROUP BY s.sector_name
ORDER BY total_market_value DESC limit 3;

-- Portfolio value --

SELECT p.portfolio_id,SUM(p.quantity * dp.close) AS portfolio_value
FROM fact_positions_snapshot p
JOIN (SELECT company_id,MAX(date) AS latest_date FROM fact_daily_prices GROUP BY company_id) 
AS latest ON p.company_id = latest.company_id
JOIN fact_daily_prices dp ON dp.company_id = latest.company_id AND dp.date = latest.latest_date
GROUP BY portfolio_id;

-- Portfolio return % --
DELIMITER $$
USE `stockmarket`$$
CREATE PROCEDURE CalculatePortfolioReturn()
BEGIN
-- Latest available close price per company
WITH latest_prices AS (
        SELECT company_id,MAX(date) AS latest_date
        FROM fact_daily_prices
        GROUP BY company_id
    ),
current_value AS (
SELECT p.portfolio_id,SUM(p.quantity * dp.close) AS current_value FROM fact_positions_snapshot p
	JOIN latest_prices l ON p.company_id = l.company_id
	JOIN fact_daily_prices dp ON dp.company_id = l.company_id AND dp.date = l.latest_date
	GROUP BY p.portfolio_id
    ),
initial_value AS (
SELECT portfolio_id,
SUM(CASE WHEN side = 'BUY' THEN quantity * price ELSE 0 END) AS initial_value FROM fact_trades
GROUP BY portfolio_id
)
SELECT c.portfolio_id,c.current_value,i.initial_value,
	ROUND(((c.current_value - i.initial_value) / NULLIF(i.initial_value, 0)) * 100, 2) AS portfolio_return_pct
    FROM current_value c
    JOIN initial_value i ON c.portfolio_id = i.portfolio_id
    ORDER BY portfolio_return_pct DESC;
END  ;$$
DELIMITER ;
CALL CalculatePortfolioReturn();


-- Trade win rate --

WITH trade_data AS (
    SELECT trader_id,trade_id,quantity,price,fees,(quantity * price) - fees AS net_trade_value,AVG((quantity * price) - fees) OVER (PARTITION BY trader_id) AS avg_trade_value
    FROM fact_trades
),
profit_marked AS (
    SELECT *,
	CASE WHEN net_trade_value > avg_trade_value THEN 1 ELSE 0 END AS is_profitable
    FROM trade_data
)
SELECT trader_id,trade_id,quantity,price,fees,net_trade_value,avg_trade_value,is_profitable,
    COUNT(*) OVER (PARTITION BY trader_id) AS total_trades,
    SUM(is_profitable) OVER (PARTITION BY trader_id) AS profitable_trades,
    ROUND(
        (SUM(is_profitable) OVER (PARTITION BY trader_id) * 100.0)
        / NULLIF(COUNT(*) OVER (PARTITION BY trader_id), 0),
        2
    ) AS trade_win_rate_pct
FROM profit_marked
ORDER BY trader_id, trade_id;
