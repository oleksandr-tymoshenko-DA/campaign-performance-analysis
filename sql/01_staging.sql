-- Clean the raw exports: one spelling of every platform, no repeated rows, every date inside its period.
CREATE OR REPLACE TABLE ads AS
WITH named AS (
    SELECT * REPLACE (
        CASE lower(trim(platform)) WHEN 'youtube' THEN 'YouTube' WHEN 'demand gen' THEN 'Demand Gen' WHEN 'display' THEN 'Display'
             WHEN 'meta' THEN 'Meta' WHEN 'tiktok' THEN 'TikTok' END AS platform,
        CAST(date AS DATE) AS date)
    FROM ad_daily
)
SELECT *
FROM named
-- an export that is run twice repeats whole days
QUALIFY ROW_NUMBER() OVER (PARTITION BY date, creative_id ORDER BY impressions DESC) = 1;

CREATE OR REPLACE TABLE periods AS
WITH campaign AS (SELECT MIN(date) AS first_day, MAX(date) AS last_day, CAST(MAX(date) - MIN(date) + 1 AS INTEGER) AS days FROM ads)
SELECT 'Campaign' AS period, first_day, last_day FROM campaign
UNION ALL SELECT 'Before', first_day - days, first_day - 1 FROM campaign
-- 364 days, not a year: the same weekdays are compared
UNION ALL SELECT 'Last year', first_day - 364, last_day - 364 FROM campaign
UNION ALL SELECT 'Before, last year', first_day - days - 364, first_day - 365 FROM campaign;

CREATE OR REPLACE TABLE web AS
SELECT w.* REPLACE (CAST(w.date AS DATE) AS date), p.period
FROM web_daily w
JOIN periods p ON CAST(w.date AS DATE) BETWEEN p.first_day AND p.last_day;

-- What one order is worth: average order value during the campaign times the gross margin.
CREATE OR REPLACE TABLE economics AS
SELECT SUM(revenue) / SUM(orders) AS order_value, ANY_VALUE(margin) AS margin, SUM(revenue) / SUM(orders) * ANY_VALUE(margin) AS profit_per_order
FROM web CROSS JOIN params
WHERE period = 'Campaign';
