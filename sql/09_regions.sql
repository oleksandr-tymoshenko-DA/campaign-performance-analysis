-- Where did the ads work best? Orders are compared with what the season alone would have given in the same region.
CREATE OR REPLACE TABLE region_results AS
WITH season AS (SELECT SUM(orders_last_year) / SUM(orders_last_year_before) AS factor FROM regions),
base AS (
    SELECT r.*, orders_before * factor AS expected_orders, orders_campaign - orders_before * factor AS extra_orders,
           ad_spend / (population_m * 1000) AS spend_per_1000,
           ad_spend / SUM(ad_spend) OVER () AS spend_share, population_m / SUM(population_m) OVER () AS population_share
    FROM regions r CROSS JOIN season
), scored AS (
    SELECT *, extra_orders / (population_m * 1000) AS extra_per_1000, ad_spend / NULLIF(GREATEST(extra_orders, 0), 0) AS cost_per_extra_order,
           spend_share / population_share * 100 AS spend_index,
           SUM(ad_spend) OVER () / SUM(extra_orders) OVER () AS average_cost
    FROM base
)
SELECT *, average_cost / cost_per_extra_order * 100 AS return_index,
       CASE WHEN average_cost / cost_per_extra_order >= 1.10 AND spend_index < 100 THEN 'Add budget'
            WHEN average_cost / cost_per_extra_order >= 1.10 THEN 'Keep'
            WHEN average_cost / cost_per_extra_order < 0.90 AND spend_index >= 100 THEN 'Cut budget'
            WHEN average_cost / cost_per_extra_order < 0.90 THEN 'Do not add'
            ELSE 'Keep' END AS action
FROM scored;
