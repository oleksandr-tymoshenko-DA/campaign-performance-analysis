-- Did people start looking for the brand, and did we gain on competitors?
-- The interest index is relative (0-100), so only shares and changes are read, never absolute numbers.
CREATE OR REPLACE TABLE search_weekly AS
SELECT CAST(week_start AS DATE) AS week_start, brand, interest,
       interest / SUM(interest) OVER (PARTITION BY week_start) AS share_of_search
FROM search_interest
WHERE brand NOT LIKE 'Category%';

CREATE OR REPLACE TABLE search_demand AS
WITH labelled AS (
    SELECT s.brand, p.period, AVG(s.interest) AS interest
    FROM search_interest s JOIN periods p ON CAST(s.week_start AS DATE) BETWEEN p.first_day AND p.last_day
    GROUP BY ALL
), wide AS (
    SELECT brand, MAX(interest) FILTER (period = 'Before') AS before, MAX(interest) FILTER (period = 'Campaign') AS campaign,
           MAX(interest) FILTER (period = 'Last year') AS last_year
    FROM labelled GROUP BY 1
), shares AS (
    SELECT *, before / SUM(before) OVER () AS share_before, campaign / SUM(campaign) OVER () AS share_campaign
    FROM wide WHERE brand NOT LIKE 'Category%'
), rivals AS (
    SELECT brand, AVG(active_ads) FILTER (p.period = 'Before') AS ads_before, AVG(active_ads) FILTER (p.period = 'Campaign') AS ads_campaign
    FROM competitor_ads a JOIN periods p ON CAST(a.week_start AS DATE) BETWEEN p.first_day AND p.last_day GROUP BY 1
)
SELECT s.*, s.campaign / s.before - 1 AS change, c.campaign / c.before - 1 AS category_change, s.campaign / s.last_year - 1 AS year_change,
       share_campaign - share_before AS share_change, ads_before, ads_campaign
FROM shares s CROSS JOIN (SELECT before, campaign FROM wide WHERE brand LIKE 'Category%') c LEFT JOIN rivals ON rivals.brand = s.brand;
