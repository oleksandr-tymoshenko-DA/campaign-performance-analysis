-- Which creative is better, and is the difference real?
--
-- Two creatives of one line run on the same days, so they are compared day by day. The day-to-day spread of the gap is
-- the measure of noise: it is wider than the textbook formula for clicks, which treats every impression as independent.
CREATE OR REPLACE TABLE creative_tests AS
WITH daily AS (
    SELECT a.date, a.line_id, c.variant, a.impressions,
           CASE m.goal WHEN 'Awareness' THEN a.completed_views ELSE a.clicks END AS results
    FROM ads a JOIN creatives c USING (creative_id, line_id) JOIN media_plan m USING (line_id)
), totals AS (
    SELECT line_id, variant, SUM(results) / SUM(impressions) AS rate, SUM(impressions) AS impressions FROM daily GROUP BY ALL
), pairs AS (
    SELECT a.line_id, a.rate AS rate_a, b.rate AS rate_b, a.impressions AS impressions_a, b.impressions AS impressions_b
    FROM totals a JOIN totals b ON a.line_id = b.line_id AND a.variant = 'A' AND b.variant = 'B'
), daily_gap AS (
    -- how much each day pulls the gap away from its average
    SELECT p.line_id, d.date,
           SUM(CASE WHEN variant = 'B' THEN (results - rate_b * d.impressions) / impressions_b
                    ELSE -(results - rate_a * d.impressions) / impressions_a END) AS pull
    FROM daily d JOIN pairs p USING (line_id) GROUP BY ALL
), noise AS (
    SELECT line_id, SQRT(SUM(pull * pull) * COUNT(*) / (COUNT(*) - 1)) AS se FROM daily_gap GROUP BY 1
)
SELECT p.line_id, m.platform, m.format, m.audience, x.tested, x.name_a, x.name_b,
       CASE m.goal WHEN 'Awareness' THEN 'Completion rate' ELSE 'CTR' END AS metric,
       rate_a, rate_b, rate_b / rate_a - 1 AS difference,
       (rate_b - rate_a - z_limit * se) / rate_a AS difference_low, (rate_b - rate_a + z_limit * se) / rate_a AS difference_high,
       (rate_b - rate_a) / se AS z,
       CASE WHEN ABS(rate_b - rate_a) <= z_limit * se THEN 'No clear winner' WHEN rate_b > rate_a THEN name_b ELSE name_a END AS winner,
       CASE WHEN ABS(rate_b - rate_a) <= z_limit * se THEN 'No' ELSE 'Yes' END AS has_winner
FROM pairs p JOIN noise USING (line_id) JOIN media_plan m USING (line_id)
JOIN (SELECT line_id, ANY_VALUE(tested) AS tested, MAX(variant_name) FILTER (variant = 'A') AS name_a, MAX(variant_name) FILTER (variant = 'B') AS name_b
      FROM creatives GROUP BY 1) x USING (line_id)
CROSS JOIN params;
