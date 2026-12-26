-- Who really brought the orders? The same platform seen by three observers:
--   its own report (counts everyone who saw the ad), web analytics (last click only), and the lift test (what would not have happened without ads).
CREATE OR REPLACE TABLE channels AS
WITH reported AS (
    SELECT platform, SUM(spend) AS spend, SUM(impressions) AS impressions, SUM(clicks) AS clicks, SUM(reported_orders) AS reported_orders FROM ads GROUP BY 1
), analytics AS (
    SELECT channel AS platform, SUM(sessions) AS visits, SUM(orders) AS analytics_orders
    FROM web WHERE period = 'Campaign' AND our_campaign = 'Yes' GROUP BY 1
), tested AS (
    -- compare inside every contact group, then add up
    SELECT platform, SUM(ad_users * lift) AS real_orders, SQRT(SUM(ad_users * ad_users * variance)) AS real_orders_se
    FROM lift_by_contacts GROUP BY 1
), reach AS (
    SELECT platform, SUM(users) AS reach FROM lift_tests WHERE test_group = 'ads' GROUP BY 1
)
SELECT platform, spend, impressions, reach, impressions / reach AS frequency, clicks, visits, reported_orders, analytics_orders, real_orders,
       real_orders - 1.96 * real_orders_se AS real_orders_low, real_orders + 1.96 * real_orders_se AS real_orders_high,
       spend / reported_orders AS reported_cost, spend / analytics_orders AS analytics_cost, spend / real_orders AS real_cost,
       real_orders * profit_per_order - spend AS profit,
       reported_orders * order_value / spend AS reported_roas, analytics_orders * order_value / spend AS analytics_roas, real_orders * order_value / spend AS real_roas,
       RANK() OVER (ORDER BY spend / reported_orders)  AS rank_reported,
       RANK() OVER (ORDER BY spend / analytics_orders) AS rank_analytics,
       RANK() OVER (ORDER BY spend / real_orders)      AS rank_real,
       CASE WHEN spend / (real_orders + 1.96 * real_orders_se) > profit_per_order THEN 'Loses money'
            WHEN spend / GREATEST(real_orders - 1.96 * real_orders_se, 1) < profit_per_order THEN 'Makes money'
            ELSE 'Around break-even' END AS verdict
FROM reported JOIN analytics USING (platform) JOIN tested USING (platform) JOIN reach USING (platform) CROSS JOIN economics;
