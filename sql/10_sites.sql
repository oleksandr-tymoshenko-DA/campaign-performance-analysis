-- Which sites waste money? A high CTR is a warning here, not a success: accidental clicks do not turn into real visits.
CREATE OR REPLACE TABLE site_quality AS
WITH total AS (
    SELECT SUM(engaged_visits) / SUM(clicks) AS usual_engaged, SUM(clicks) / SUM(impressions) AS usual_ctr FROM sites
), measured AS (
    SELECT s.*, clicks / impressions AS ctr, viewable_impressions / impressions AS viewability, spend / impressions * 1000 AS cpm,
           -- small sites are pulled towards the average, so three unlucky clicks do not get a site banned
           (engaged_visits + 20 * usual_engaged) / (clicks + 20) AS engaged_per_click, usual_engaged
    FROM sites s CROSS JOIN total
)
SELECT * EXCLUDE (usual_engaged),
       CASE WHEN ctr >= 0.008 AND engaged_per_click < 0.5 * usual_engaged THEN 'Accidental clicks'
            WHEN viewability < 0.45 THEN 'Ads not seen'
            ELSE 'Good' END AS quality
FROM measured;
