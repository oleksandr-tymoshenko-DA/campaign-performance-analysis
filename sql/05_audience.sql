-- Did the ads reach the right people, and when did new people run out?

-- Platforms report the reach collected so far. The difference between weeks is the number of new people,
-- and its price shows the moment when the budget starts to buy repeated contacts instead of new people.
CREATE OR REPLACE TABLE reach_growth AS
WITH spend AS (SELECT platform, CAST(DATE_TRUNC('week', date) AS DATE) AS week_start, SUM(spend) AS spend FROM ads GROUP BY ALL),
growth AS (
    SELECT platform, CAST(week_start AS DATE) AS week_start, reached_so_far,
           reached_so_far - LAG(reached_so_far, 1, 0) OVER (PARTITION BY platform ORDER BY week_start) AS new_people,
           reached_so_far / LAST_VALUE(reached_so_far) OVER (PARTITION BY platform ORDER BY week_start ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS share_of_final,
           ROW_NUMBER() OVER (PARTITION BY platform ORDER BY week_start) AS week_no
    FROM reach_weekly
)
SELECT g.*, s.spend, s.spend / NULLIF(new_people, 0) * 1000 AS cost_per_1000_new
FROM growth g LEFT JOIN spend s USING (platform, week_start);

-- Platforms count orders differently, so raw orders per dollar would only show which platform a group was bought on.
-- Every group is compared with the average result of the same platforms for the same money: 100 = as expected.
CREATE OR REPLACE TABLE audience_groups AS
WITH rated AS (
    SELECT *, spend * SUM(orders) OVER (PARTITION BY platform) / SUM(spend) OVER (PARTITION BY platform) AS expected_orders FROM demographics
), grouped AS (
    SELECT age, gender, SUM(impressions) AS impressions, SUM(spend) AS spend, SUM(orders) AS orders, SUM(expected_orders) AS expected_orders
    FROM rated GROUP BY ALL
)
SELECT g.*, t.in_target, spend / SUM(spend) OVER () AS spend_share, orders / expected_orders * 100 AS return_index,
       CASE WHEN orders / expected_orders >= 1.15 THEN 'Better' WHEN orders / expected_orders < 0.85 THEN 'Worse' ELSE 'Average' END AS result
FROM grouped g JOIN target_audience t USING (age, gender);
