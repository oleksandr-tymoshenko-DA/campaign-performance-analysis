-- What did people do on the site, and where do we lose them?
CREATE OR REPLACE TABLE website_funnel AS
WITH steps AS (
    SELECT period, our_campaign, device, step, SUM(people) AS people
    FROM (UNPIVOT web ON sessions, product_views, carts, checkouts, orders INTO NAME step VALUE people)
    GROUP BY ALL
), ordered AS (
    SELECT *, CASE step WHEN 'sessions' THEN 1 WHEN 'product_views' THEN 2 WHEN 'carts' THEN 3 WHEN 'checkouts' THEN 4 ELSE 5 END AS step_no,
           CASE step WHEN 'sessions' THEN 'Visit' WHEN 'product_views' THEN 'Product page' WHEN 'carts' THEN 'Cart' WHEN 'checkouts' THEN 'Checkout' ELSE 'Order' END AS step_name
    FROM steps
)
SELECT period, our_campaign, device, step_no, step_name, people,
       people / FIRST_VALUE(people) OVER w AS share_of_visits,
       people / LAG(people) OVER w AS share_of_previous
FROM ordered
WINDOW w AS (PARTITION BY period, our_campaign, device ORDER BY step_no);

-- Orders before, during and a year ago. Last year shows how much of the growth is just the season.
CREATE OR REPLACE TABLE website_growth AS
WITH totals AS (
    SELECT SUM(orders) FILTER (period = 'Before') AS before_orders, SUM(orders) FILTER (period = 'Campaign') AS campaign_orders,
           SUM(orders) FILTER (period = 'Before, last year') AS before_last_year, SUM(orders) FILTER (period = 'Last year') AS last_year_orders,
           SUM(sessions) FILTER (period = 'Before') AS before_visits, SUM(sessions) FILTER (period = 'Campaign') AS campaign_visits
    FROM web
)
SELECT *, last_year_orders / before_last_year - 1 AS season,
       before_orders * last_year_orders / before_last_year AS expected_orders,
       campaign_orders - before_orders * last_year_orders / before_last_year AS orders_above_season
FROM totals;

CREATE OR REPLACE TABLE website_weekly AS
SELECT DATE_TRUNC('week', date) AS week_start, period, our_campaign, SUM(sessions) AS visits, SUM(orders) AS orders, SUM(revenue) AS revenue
FROM web WHERE period IN ('Before', 'Campaign') GROUP BY ALL;
