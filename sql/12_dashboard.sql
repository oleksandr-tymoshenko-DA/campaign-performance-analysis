-- Small tables behind the Tableau dashboard, one per chart.
CREATE OR REPLACE MACRO signed_percent(x) AS CASE WHEN ROUND(x, 2) = 0 THEN '0%' ELSE printf('%+.0f%%', ROUND(x, 2) * 100) END;

CREATE OR REPLACE TABLE dash_plan AS
SELECT platform || ' · ' || audience AS line, platform, format, goal, kpi, spend, budget_done, result_done, ROUND(result_done - 1, 2) + 0 AS versus_plan, signed_percent(result_done - 1) AS versus_text,
       printf('%.0f%%', budget_done * 100) AS budget_text,
       CASE WHEN goal = 'Awareness' THEN printf('$%.2f/1K', cost_per_result * 1000) ELSE printf('$%.2f', cost_per_result) END AS cost_fact,
       CASE WHEN goal = 'Awareness' THEN printf('$%.2f/1K', planned_cost_per_result * 1000) ELSE printf('$%.2f', planned_cost_per_result) END AS cost_plan, verdict
FROM plan_vs_fact ORDER BY result_done DESC;

CREATE OR REPLACE TABLE dash_weekly_orders AS
WITH weekly AS (SELECT DATE_TRUNC('week', date) AS week_start, period, SUM(orders) AS orders FROM web GROUP BY ALL),
growth AS (SELECT before_orders / before_last_year AS yearly FROM website_growth)
SELECT CAST(week_start AS DATE) AS week_start, 'Actual' AS series, orders FROM weekly WHERE period IN ('Before', 'Campaign')
UNION ALL
SELECT CAST(week_start AS DATE) + 364, 'Expected without ads', ROUND(orders * yearly) FROM weekly CROSS JOIN growth WHERE period IN ('Before, last year', 'Last year')
ORDER BY series, week_start;

CREATE OR REPLACE TABLE dash_order_cost AS
SELECT platform, 1 AS view_no, 'Platform report' AS observer, reported_orders AS orders, reported_cost AS cost_per_order, ' ' AS label FROM channels
UNION ALL SELECT platform, 2, 'Web analytics', analytics_orders, analytics_cost, printf('$%.0f', analytics_cost) FROM channels
UNION ALL SELECT platform, 3, 'Lift test', ROUND(real_orders), real_cost, printf('$%.0f', real_cost) FROM channels
ORDER BY platform, view_no;

CREATE OR REPLACE TABLE dash_channels AS
SELECT platform, spend, reach, frequency, real_orders, real_orders_low, real_orders_high, profit, reported_roas, real_roas, verdict,
       printf('%.1f', reported_roas) || '  →  ' || printf('%.1f', real_roas) AS roas_text,
       printf('$%.1fK', spend / 1000) AS spend_text, printf('%.1fM', reach / 1e6) AS reach_text, printf('%.1f times', frequency) AS frequency_text,
       format('{:,}', CAST(ROUND(real_orders, -1) AS INTEGER)) || '  (' || format('{:,}', CAST(ROUND(real_orders_low, -1) AS INTEGER)) || ' – ' || format('{:,}', CAST(ROUND(real_orders_high, -1) AS INTEGER)) || ')' AS orders_text
FROM channels ORDER BY profit DESC;

CREATE OR REPLACE TABLE dash_reach AS SELECT platform, week_no, new_people, share_of_final, cost_per_1000_new FROM reach_growth WHERE spend > 2000 ORDER BY platform, week_no;

CREATE OR REPLACE TABLE dash_audience AS SELECT age, gender, in_target, spend, spend_share, orders, return_index, result FROM audience_groups ORDER BY gender DESC, age;

CREATE OR REPLACE TABLE dash_audience_share AS
WITH shares AS (SELECT gender || ' ' || age AS audience_group, gender, age, spend_share, orders / SUM(orders) OVER () AS order_share FROM audience_groups)
SELECT audience_group, gender, age, 1 AS kind_no, 'Share of spend' AS kind, spend_share AS share FROM shares
UNION ALL SELECT audience_group, gender, age, 2, 'Share of orders', order_share FROM shares ORDER BY gender DESC, age, kind_no;

CREATE OR REPLACE TABLE dash_weekly_results AS
WITH media AS (SELECT CAST(DATE_TRUNC('week', date) AS DATE) AS week_start, SUM(spend) AS spend, SUM(impressions) AS impressions FROM ads GROUP BY 1),
orders AS (SELECT week_start, SUM(orders) FILTER (series = 'Actual') - SUM(orders) FILTER (series <> 'Actual') AS added_orders FROM dash_weekly_orders GROUP BY 1)
SELECT m.week_start, spend, impressions, added_orders, added_orders * order_value / spend AS roas,
       CASE WHEN m.week_start = MAX(m.week_start) OVER () THEN 'Last week' ELSE 'Earlier' END AS moment
FROM media m JOIN orders USING (week_start) CROSS JOIN economics ORDER BY 1;

CREATE OR REPLACE TABLE dash_frequency_curve AS
SELECT platform, contacts, 'Profit it brings' AS series, profit_of_contact AS usd_per_1000 FROM frequency_curve
UNION ALL SELECT platform, contacts, 'Cost of the contact', cost_of_contact FROM frequency_curve
ORDER BY platform, series, contacts;

CREATE OR REPLACE TABLE dash_frequency_share AS SELECT platform, contacts, zone, share_of_impressions FROM frequency_curve ORDER BY platform, contacts;

CREATE OR REPLACE TABLE dash_frequency_limit AS
SELECT platform, printf('%.1f times', avg_contacts) AS contacts_now, printf('%.0f times', max_contacts) AS contacts_limit, over_limit_spend, over_limit_share,
       printf('$%.1fK', over_limit_spend / 1000) AS over_limit_text, printf('%.0f%%', over_limit_share * 100) AS over_limit_share_text
FROM frequency_limit ORDER BY over_limit_spend DESC;

CREATE OR REPLACE TABLE dash_creative_tests AS
SELECT line_id, platform || ' · ' || format AS placement, tested, 'A: ' || name_a || '   B: ' || name_b AS variants, metric, difference, difference_low, difference_high,
       difference_high - difference_low AS difference_width, signed_percent(difference) AS difference_text,
       signed_percent(difference_low) || ' to ' || signed_percent(difference_high) AS range_text, winner, has_winner
FROM creative_tests ORDER BY has_winner DESC, ABS(difference) DESC;

CREATE OR REPLACE TABLE dash_funnel AS
SELECT device, step_no, step_name, people, share_of_visits,
       LAG(step_name) OVER w || ' → ' || step_name AS transition, share_of_previous
FROM website_funnel WHERE period = 'Campaign' AND our_campaign = 'Yes'
WINDOW w AS (PARTITION BY device ORDER BY step_no)
QUALIFY transition IS NOT NULL
ORDER BY device, step_no;

CREATE OR REPLACE TABLE dash_search AS
SELECT week_start, brand, CAST(ROUND(interest * 100.0 / MAX(interest) OVER ()) AS INTEGER) AS interest, share_of_search FROM search_weekly WHERE week_start >= DATE '2026-06-01' ORDER BY brand, week_start;

CREATE OR REPLACE TABLE dash_search_share AS
SELECT brand, 'Before' AS period, share_before AS share_of_search FROM search_demand UNION ALL SELECT brand, 'Campaign', share_campaign FROM search_demand ORDER BY brand, period;

CREATE OR REPLACE TABLE dash_budget AS
SELECT platform, 1 AS plan_no, 'This campaign' AS plan, budget_now AS budget, action, budget_change, orders_change, next_order_cost, order_cost_after FROM next_budget
UNION ALL SELECT platform, 2, 'Next campaign', new_budget, action, budget_change, orders_change, next_order_cost, order_cost_after FROM next_budget ORDER BY platform, plan_no;

CREATE OR REPLACE TABLE dash_regions AS
SELECT region, printf('%.0f%% of average', spend_index) AS spend_text, printf('$%.0f', cost_per_extra_order) AS cost_text, spend_index, return_index, extra_orders, cost_per_extra_order, ad_spend, action FROM region_results ORDER BY return_index DESC;

CREATE OR REPLACE TABLE dash_sites AS
SELECT site, site_type, quality, spend, ctr, viewability, format('${:,}', CAST(ROUND(spend) AS BIGINT)) AS spend_text, printf('%.1f%%', ctr * 100) AS ctr_text, printf('%.0f%%', viewability * 100) AS viewability_text
FROM site_quality WHERE quality <> 'Good' ORDER BY spend DESC;

-- Headline numbers of every tab, ready as text.
CREATE OR REPLACE TABLE dash_kpi AS
WITH p AS (SELECT SUM(spend) AS spend, SUM(planned_budget) AS budget, SUM(impressions) AS imps, SUM(planned_impressions) AS planned_imps,
                  COUNT(*) FILTER (verdict = 'Below plan') AS below, COUNT(*) AS lines FROM plan_vs_fact),
c AS (SELECT SUM(reported_orders) AS reported, SUM(analytics_orders) AS analytics, SUM(real_orders) AS real, SQRT(SUM(POWER(real_orders_high - real_orders, 2))) AS margin, SUM(profit) AS profit, COUNT(*) FILTER (verdict = 'Loses money') AS losing,
             MAX(platform) FILTER (verdict = 'Loses money') AS loser FROM channels),
g AS (SELECT * FROM website_growth),
f AS (SELECT SUM(over_limit_spend) AS waste, SUM(orders_over_limit) AS lost_orders, SUM(orders_over_limit) * ANY_VALUE(profit_per_order) AS lost_profit, ARG_MAX(platform, over_limit_spend) AS worst, ARG_MAX(avg_contacts, over_limit_spend) AS worst_avg, ARG_MAX(max_contacts, over_limit_spend) AS worst_limit,
             MIN(max_contacts) AS lo, MAX(max_contacts) AS hi FROM frequency_limit),
t AS (SELECT COUNT(*) AS tests, COUNT(*) FILTER (has_winner = 'Yes') AS wins, ARG_MAX(winner, ABS(difference) * (has_winner = 'Yes')::INT) AS best,
             ARG_MAX(tested, ABS(difference) * (has_winner = 'Yes')::INT) AS best_test, MAX(ABS(difference)) FILTER (has_winner = 'Yes') AS best_gain,
             COUNT(*) FILTER (tested = 'Message') AS message_tests, COUNT(*) FILTER (tested = 'Message' AND winner = 'Price') AS price_wins FROM creative_tests),
w AS (SELECT MAX(share_of_previous) FILTER (device = 'Mobile') AS mobile, MAX(share_of_previous) FILTER (device = 'Desktop') AS desktop
      FROM website_funnel WHERE period = 'Campaign' AND our_campaign = 'Yes' AND step_no = 5),
v AS (SELECT SUM(visits) AS visits, SUM(clicks) AS clicks FROM channels),
s AS (SELECT * FROM search_demand WHERE brand = 'Verde Fashion'),
a AS (SELECT SUM(spend_share) FILTER (in_target = 'Yes') AS on_target, ARG_MAX(gender || ' ' || age, return_index) AS best, MAX(return_index) AS best_index,
             ARG_MIN(gender || ' ' || age, return_index) AS worst, SUM(spend) FILTER (result = 'Worse') / SUM(spend) AS worse_share FROM audience_groups),
n AS (SELECT SUM(spend) FILTER (week_no = 1) / SUM(new_people) FILTER (week_no = 1) * 1000 AS first_cost, SUM(spend) FILTER (week_no = 8) / SUM(new_people) FILTER (week_no = 8) * 1000 AS last_cost,
             SUM(reached_so_far) FILTER (week_no = 3) / SUM(reached_so_far) FILTER (week_no = 8) AS by_week_3 FROM reach_growth),
m AS (SELECT SUM(real_orders * o.order_value) / SUM(spend) AS roas, SUM(reported_orders * o.order_value) / SUM(spend) AS claimed_roas FROM channels CROSS JOIN economics o),
b AS (SELECT SUM(GREATEST(budget_change, 0)) AS moved, SUM(orders_change) / SUM(orders_now) AS gain, SUM(orders_change) AS extra,
             ARG_MIN(platform, budget_change) AS source, ARG_MAX(platform, budget_change) AS target FROM next_budget),
r AS (SELECT COUNT(*) FILTER (action = 'Add budget') AS add_n, COUNT(*) FILTER (action = 'Cut budget') AS cut_n FROM region_results),
q AS (SELECT COUNT(*) FILTER (quality <> 'Good') AS bad, SUM(spend) FILTER (quality <> 'Good') AS bad_spend, SUM(spend) AS total FROM site_quality)
SELECT 'Results' AS tab, 1 AS slot, 'Budget spent' AS title, printf('$%.0fK', spend / 1000) AS value, printf('%.0f%% of the plan', spend / budget * 100) AS note FROM p
UNION ALL SELECT 'Results', 2, 'Impressions', printf('%.1fM', imps / 1e6), printf('%.0f%% of the plan', imps / planned_imps * 100) FROM p
UNION ALL SELECT 'Results', 3, 'Orders the ads added', printf('%.1fK', real / 1000), printf('95%% range %.1fK – %.1fK', (real - margin) / 1000, (real + margin) / 1000) FROM c
UNION ALL SELECT 'Results', 4, 'Real ROAS', printf('%.1f', roas), printf('platforms claim %.1f', claimed_roas) FROM m
UNION ALL SELECT 'Channels', 1, 'Platforms claim', printf('%.1fK', reported / 1000), printf('orders, %.0f%% too many', (reported / real - 1) * 100) FROM c
UNION ALL SELECT 'Channels', 2, 'Web analytics sees', printf('%.1fK', analytics / 1000), 'orders, last click only' FROM c
UNION ALL SELECT 'Channels', 3, 'Ads really added', printf('%.1fK', real / 1000), 'orders, by lift tests' FROM c
UNION ALL SELECT 'Channels', 4, 'Independent check', printf('%.1fK', orders_above_season / 1000), 'orders above the usual season' FROM g
UNION ALL SELECT 'Audience', 1, 'Spent on the target', printf('%.0f%%', on_target * 100), 'of the budget went to people aged 18-44' FROM a
UNION ALL SELECT 'Audience', 2, 'Best group', best, printf('%.0f%% more orders than expected', best_index - 100) FROM a
UNION ALL SELECT 'Audience', 3, 'Weak groups', printf('%.0f%%', worse_share * 100), 'of the budget, orders 15%+ below expected' FROM a
UNION ALL SELECT 'Audience', 4, '1,000 new people cost', printf('$%.0f', last_cost), printf('in the last week, $%.0f in the first', first_cost) FROM n
UNION ALL SELECT 'Frequency', 1, 'Spent past the limit', printf('$%.0fK', waste / 1000), printf('%.0f%% of the budget', waste / spend * 100) FROM f, p
UNION ALL SELECT 'Frequency', 2, worst || ', average', printf('%.1f times', worst_avg), 'contacts per person in 8 weeks' FROM f
UNION ALL SELECT 'Frequency', 3, worst || ', limit', printf('%.0f times', worst_limit), 'then a contact costs more than it brings' FROM f
UNION ALL SELECT 'Frequency', 4, 'Gain from the limits', printf('$%.0fK', (waste - lost_profit) / 1000), format('after losing {:,} orders worth ${:.0f}K', CAST(ROUND(lost_orders, -1) AS BIGINT), lost_profit / 1000) FROM f
UNION ALL SELECT 'Creatives', 1, 'Tests', printf('%d', tests), 'one per ad line' FROM t
UNION ALL SELECT 'Creatives', 2, 'Clear winner', printf('%d', wins), 'the difference is real' FROM t
UNION ALL SELECT 'Creatives', 3, 'No clear winner', printf('%d', tests - wins), 'the difference may be chance' FROM t
UNION ALL SELECT 'Creatives', 4, 'Biggest gap', printf('%.0f%%', best_gain * 100), best_test || ' test: ' || LOWER(best) || ' wins' FROM t
UNION ALL SELECT 'Site', 1, 'Visits from our ads', printf('%.0fK', visits / 1000), printf('%.0f%% of clicks became visits', visits / clicks * 100) FROM v
UNION ALL SELECT 'Site', 2, 'Mobile checkout', printf('%.0f%%', mobile * 100), printf('finish the order, desktop %.0f%%', desktop * 100) FROM w
UNION ALL SELECT 'Site', 3, 'Searches for the brand', printf('%+.0f%%', change * 100), printf('whole category %+.0f%%', category_change * 100) FROM s
UNION ALL SELECT 'Site', 4, 'Share of search', printf('%.0f%%', share_campaign * 100), printf('%.0f%% before the campaign', share_before * 100) FROM s
UNION ALL SELECT 'Next', 1, 'Same budget brings', printf('%+.1f%%', gain * 100), printf('about %.0f more orders', ROUND(extra, -1)) FROM b
UNION ALL SELECT 'Next', 2, 'Budget to move', printf('$%.0fK', moved / 1000), 'mainly from ' || source || ' to ' || target FROM b
UNION ALL SELECT 'Next', 3, 'Regions to grow', printf('%d', add_n), 'cheap extra orders, below-average spend' FROM r
UNION ALL SELECT 'Next', 4, 'Sites to review', printf('%d', bad), printf('%.0f%% of the banner budget', bad_spend / total * 100) FROM q
ORDER BY tab, slot;
