-- How many contacts per person still pay off?
--
-- Buyers per person grow with every contact even when the ad does nothing: people who are online more see more ads and
-- buy more anyway. So each group is compared with a control group that qualified for the same number of contacts but got none.
CREATE OR REPLACE TABLE lift_by_contacts AS
WITH sides AS (
    SELECT platform, contacts,
           SUM(users)  FILTER (test_group = 'ads')     AS ad_users,      SUM(buyers) FILTER (test_group = 'ads')     AS ad_buyers,
           SUM(users)  FILTER (test_group = 'control') AS control_users, SUM(buyers) FILTER (test_group = 'control') AS control_buyers
    FROM lift_tests GROUP BY ALL
), rates AS (
    SELECT *, ad_buyers / ad_users AS ad_rate, control_buyers / control_users AS control_rate,
           -- the pooled rate keeps the variance above zero in small groups
           (ad_buyers + control_buyers + 1) / (ad_users + control_users + 2) AS pooled
    FROM sides WHERE ad_users >= 200 AND control_users >= 200
)
SELECT *, ad_rate - control_rate AS lift, pooled * (1 - pooled) * (1 / ad_users + 1 / control_users) AS variance
FROM rates;

-- Fit lift = ceiling * (1 - exp(-contacts / saturation)). For a fixed saturation the best ceiling has a closed form
-- (weighted least squares), so it is enough to try a grid of saturations and keep the one with the smallest error.
CREATE OR REPLACE TABLE response_curve AS
WITH grid AS (SELECT UNNEST(range(6, 121)) / 10.0 AS saturation),
shape AS (
    SELECT platform, saturation, lift, 1 / variance AS weight, 1 - exp(-contacts / saturation) AS x
    FROM lift_by_contacts CROSS JOIN grid
), fitted AS (
    SELECT platform, saturation, SUM(weight * x * lift) / SUM(weight * x * x) AS ceiling,
           SUM(weight * lift * lift) - POWER(SUM(weight * x * lift), 2) / SUM(weight * x * x) AS error
    FROM shape GROUP BY ALL
)
SELECT platform, saturation, GREATEST(ceiling, 0) AS ceiling
FROM fitted
QUALIFY ROW_NUMBER() OVER (PARTITION BY platform ORDER BY error) = 1;

-- The next contact pays off while it brings more profit than it costs:
-- ceiling / saturation * exp(-contacts / saturation) * profit_per_order  >=  cost of one impression
CREATE OR REPLACE TABLE frequency_limit AS
WITH price AS (SELECT platform, SUM(spend) / SUM(impressions) AS cost_per_contact, SUM(impressions) AS impressions FROM ads GROUP BY 1),
limits AS (
    SELECT c.*, p.cost_per_contact, p.impressions, e.profit_per_order,
           GREATEST(1, FLOOR(saturation * LN(GREATEST(ceiling * profit_per_order / (saturation * cost_per_contact), 1)))) AS max_contacts
    FROM response_curve c JOIN price p USING (platform) CROSS JOIN economics e
)
SELECT l.*, l.impressions / u.people AS avg_contacts,
       1 - u.within_limit / l.impressions AS over_limit_share,
       (l.impressions - u.within_limit) * l.cost_per_contact AS over_limit_spend,
       u.orders_over_limit  -- the price of the limit: contacts past it are not worthless, they just bring less than they cost
FROM limits l
JOIN (SELECT platform, SUM(users) AS people, SUM(users * LEAST(contacts, max_contacts)) AS within_limit,
             SUM(users * GREATEST(ceiling * (exp(-max_contacts / saturation) - exp(-contacts / saturation)), 0)) AS orders_over_limit
      FROM lift_tests JOIN limits USING (platform) WHERE test_group = 'ads' GROUP BY 1) u USING (platform);

-- Curve for the dashboard: profit and cost of each additional contact, per 1,000 people.
CREATE OR REPLACE TABLE frequency_curve AS
SELECT platform, n AS contacts, max_contacts,
       ceiling / saturation * exp(-n / saturation) * profit_per_order * 1000 AS profit_of_contact,
       cost_per_contact * 1000 AS cost_of_contact,
       ceiling * (1 - exp(-n / saturation)) * 1000 AS extra_buyers_per_1000,
       l.lift * 1000 AS measured_per_1000,
       CASE WHEN n <= max_contacts THEN 'Pays off' ELSE 'Does not pay off' END AS zone,
       COALESCE(u.share, 0) AS share_of_impressions
FROM frequency_limit CROSS JOIN (SELECT UNNEST(range(1, 16)) AS n)
LEFT JOIN (SELECT platform, contacts AS n, lift FROM lift_by_contacts) l USING (platform, n)
LEFT JOIN (SELECT platform, contacts AS n, users * contacts / SUM(users * contacts) OVER (PARTITION BY platform) AS share
           FROM lift_tests WHERE test_group = 'ads') u USING (platform, n);
