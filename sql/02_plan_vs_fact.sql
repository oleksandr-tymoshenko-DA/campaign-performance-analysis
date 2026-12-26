-- Did we get what we planned? Every line is judged by the goal it was bought for, not by one common metric.
CREATE OR REPLACE TABLE plan_vs_fact AS
WITH fact AS (
    SELECT line_id, SUM(spend) AS spend, SUM(impressions) AS impressions, SUM(clicks) AS clicks, SUM(completed_views) AS completed_views,
           SUM(viewable_impressions) AS viewable_impressions, SUM(reported_orders) AS reported_orders, COUNT(DISTINCT date) AS active_days
    FROM ads GROUP BY 1
), kpi AS (
    SELECT m.*, f.* EXCLUDE (line_id),
           CASE goal WHEN 'Awareness' THEN 'Completed views' WHEN 'Orders' THEN 'Reported orders' ELSE 'Clicks' END AS kpi,
           CASE goal WHEN 'Awareness' THEN planned_completed_views WHEN 'Orders' THEN planned_orders ELSE planned_clicks END AS planned_result,
           CASE goal WHEN 'Awareness' THEN completed_views WHEN 'Orders' THEN reported_orders ELSE clicks END AS result
    FROM media_plan m JOIN fact f USING (line_id)
)
SELECT line_id, platform, format, audience, goal, kpi, active_days, planned_budget, spend, planned_impressions, impressions, planned_result, result,
       spend / planned_budget AS budget_done,
       impressions / planned_impressions AS impressions_done,
       result / planned_result AS result_done,
       planned_budget / planned_result AS planned_cost_per_result,
       spend / result AS cost_per_result,
       spend / impressions * 1000 AS cpm,
       clicks / impressions AS ctr,
       completed_views / impressions AS completion_rate,
       viewable_impressions / impressions AS viewability,
       clicks, viewable_impressions, completed_views, reported_orders,
       CASE WHEN result / planned_result >= 1.05 THEN 'Above plan' WHEN result / planned_result < 0.95 THEN 'Below plan' ELSE 'On plan' END AS verdict
FROM kpi;
