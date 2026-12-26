-- Where should the money go next time?
--
-- For every platform the lift test gives the response of one person to n contacts. The spread of contacts over people is known too,
-- so we can calculate the orders for any budget. Each next $1,000 brings less than the previous one, which makes the split simple:
-- cut all budgets into $1,000 steps, rank the steps of all platforms by the orders they add, and buy the best ones.
CREATE OR REPLACE TABLE audience AS
WITH people AS (SELECT platform, audience * (1 - control_share) AS n FROM platform_audience),
moments AS (
    SELECT platform, n, SUM(users * contacts) / n AS mean, SUM(users * contacts * contacts) / n - POWER(SUM(users * contacts) / n, 2) AS variance
    FROM lift_tests JOIN people USING (platform) WHERE test_group = 'ads' GROUP BY platform, n
)
SELECT platform, n, mean, mean * mean / (variance - mean) AS spread FROM moments;  -- negative binomial, method of moments

CREATE OR REPLACE TABLE budget_steps AS
WITH now AS (SELECT platform, spend, spend / impressions AS cost_per_contact FROM channels),
steps AS (
    SELECT platform, step, step * step_size AS budget, step_size, spend, min_change, max_change,
           n * ceiling * (1 - POWER(1 + step * step_size / cost_per_contact / n * (1 - EXP(-1 / saturation)) / spread, -spread)) AS orders
    FROM now JOIN audience USING (platform) JOIN response_curve USING (platform) CROSS JOIN params
    CROSS JOIN (SELECT UNNEST(range(0, 401)) AS step)
    WHERE step * step_size <= spend * max_change
)
SELECT *, orders - LAG(orders, 1, 0) OVER (PARTITION BY platform ORDER BY step) AS added_orders,
       budget <= spend * min_change AS guaranteed   -- no platform is cut or raised too far in one go
FROM steps;

CREATE OR REPLACE TABLE next_budget AS
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (ORDER BY guaranteed DESC, added_orders DESC) AS priority FROM budget_steps WHERE step > 0
), bought AS (
    SELECT platform, MAX(budget) AS new_budget, MAX(orders) AS new_orders
    FROM ranked CROSS JOIN (SELECT ROUND(SUM(spend) / ANY_VALUE(step_size)) AS steps FROM channels CROSS JOIN params)
    WHERE priority <= steps GROUP BY 1
), rest AS (
    -- what one more order would cost if the total budget grew
    SELECT MIN(step_size / added_orders) AS order_cost_after FROM ranked
    CROSS JOIN (SELECT ROUND(SUM(spend) / ANY_VALUE(step_size)) AS steps FROM channels CROSS JOIN params) WHERE priority > steps
), today AS (
    SELECT s.platform, s.orders AS model_orders, step_size / added_orders AS next_order_cost FROM budget_steps s
    QUALIFY ROW_NUMBER() OVER (PARTITION BY platform ORDER BY ABS(budget - spend)) = 1
)
SELECT c.platform, c.spend AS budget_now, new_budget, new_budget - c.spend AS budget_change, new_budget / c.spend - 1 AS budget_change_share,
       model_orders AS orders_now, new_orders, new_orders - model_orders AS orders_change, next_order_cost, order_cost_after, l.max_contacts,
       CASE WHEN new_budget / c.spend > 1.05 THEN 'Increase' WHEN new_budget / c.spend < 0.95 THEN 'Decrease' ELSE 'Keep' END AS action
FROM channels c JOIN bought USING (platform) JOIN today USING (platform) JOIN frequency_limit l USING (platform) CROSS JOIN rest;
