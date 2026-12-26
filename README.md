# Campaign Performance Analysis

An end-to-end analysis of an advertising campaign: it shows what the ads really brought, where money was wasted and how to split the next budget.

I analyse commercial advertising campaigns at work, and those results are under NDA. This repository contains no client data: the store is fictional, all data is simulated from scratch, and the methods and code were written separately for this project.

[![Campaign Performance Analysis](docs/1_results.png)](https://public.tableau.com/app/profile/oleksandr.tymoshenko2775/viz/Campaign_Performance_Analysis_17982815621620/1Results?:language=en-US)

**[Open the interactive dashboard on Tableau Public](https://public.tableau.com/app/profile/oleksandr.tymoshenko2775/viz/Campaign_Performance_Analysis_17982815621620/1Results?:language=en-US)**

**Stack:** SQL (DuckDB) · Python · Tableau

## The problem it solves

After a campaign every source tells a different story. In this one, an online clothing store spent $273K on five platforms in 8 weeks. The platforms report 25.0K orders, web analytics shows 7.4K. The analysis finds the real number and turns it into decisions:

| Question | Finding | Decision |
|---|---|---|
| What did the ads really bring? | 16.3K orders (95% range 15.1K–17.4K), real ROAS 3.7. Platforms claim 5.7 | judge channels by lift tests |
| Which channels pay off? | Display costs $37 per added order, an order brings $28 of profit | move $27K, mainly from Display to Meta: +3.2% orders |
| How often to show the ad? | 42% of the budget went to contacts that cost more than they bring | limit contacts to 4–7 per person: saves $116K, loses orders worth $57K |
| Who responds? | women aged 25–44 order 50–60% more than expected, people aged 55+ under half | shift spend inside the platforms |
| Which creatives work? | 6 of 14 tests have a real winner | keep the winners, repeat the rest with a bolder difference |
| Where do buyers leave? | mobile loses them twice: in the cart (13% vs 20% on desktop) and at the checkout (47% vs 69%) | fix the mobile checkout first: up to 2,460 more orders |

The main number is checked twice: lift tests give 16.3K added orders, and store orders above the usual season also give 16.3K.

## Dashboard

Seven tabs, one question each: results against the plan, channels, audience, frequency, creatives, site and search demand, next campaign. Every tab opens with a verdict in plain words, and the side menu switches between them.

| [![Channels](docs/2_channels.png)](docs/2_channels.png) | [![Audience](docs/3_audience.png)](docs/3_audience.png) |
|---|---|
| [![Frequency](docs/4_frequency.png)](docs/4_frequency.png) | [![Creatives](docs/5_creatives.png)](docs/5_creatives.png) |
| [![Site and demand](docs/6_site_and_demand.png)](docs/6_site_and_demand.png) | [![Next campaign](docs/7_next_campaign.png)](docs/7_next_campaign.png) |

## Validation

The data is simulated, so the right answer is known. The analysis was run on 100 different campaigns and compared with the usual shortcuts.

| Task | This analysis | Usual shortcut |
|---|---|---|
| Orders after moving the budget | **+5.4%**, never worse | +0.4% by platform reports, worse in 43% of campaigns |
| | | +3.0% by last click, worse in 21% of campaigns |
| Orders added by the ads, average error | **2%** | 74% in platform reports |
| Contact limit, average error | **0.9 contacts** | 2.5 contacts with a fixed limit of 3 |
| Creative tests with a false winner | **2%** | 36% with the textbook formula |
| Bad sites | finds 75%, no good site flagged | |

## SQL model

| File | What it does |
|---|---|
| [`01_staging.sql`](sql/01_staging.sql) | removes repeated days and spelling variants, sets the comparison periods |
| [`02_plan_vs_fact.sql`](sql/02_plan_vs_fact.sql) | compares every ad line with the plan by its own goal |
| [`03_frequency.sql`](sql/03_frequency.sql) | fits a response curve and finds the last contact that pays off |
| [`04_channels.sql`](sql/04_channels.sql) | puts platform reports, web analytics and lift tests side by side |
| [`05_audience.sql`](sql/05_audience.sql) | prices new reach week by week, finds the age and gender groups that respond |
| [`06_creative_tests.sql`](sql/06_creative_tests.sql) | names a winner only when the gap is larger than daily noise |
| [`07_website.sql`](sql/07_website.sql) | builds the funnel and separates growth from the season |
| [`08_search_demand.sql`](sql/08_search_demand.sql) | compares interest in the brand with competitors and the category |
| [`09_regions.sql`](sql/09_regions.sql) | finds regions where ads work well but little is spent |
| [`10_sites.sql`](sql/10_sites.sql) | flags sites with accidental clicks and unseen ads |
| [`11_next_campaign.sql`](sql/11_next_campaign.sql) | splits the next budget between platforms |
| [`12_dashboard.sql`](sql/12_dashboard.sql) | prepares one small table per chart |

Techniques used: window functions, CTEs, `QUALIFY`, `UNPIVOT`, conditional aggregation, least squares and budget optimisation in plain SQL.

## Key decisions

- **Three views of one channel.** A platform counts everyone who saw the ad, web analytics counts only the last click. YouTube looks worst by last click ($77 per order) and costs $18 by the lift test.
- **Frequency needs a control group.** People who see more ads are online more and buy more anyway. Without a control group, showing ads endlessly looks profitable.
- **New reach has a price.** In the first week 1,000 new people cost $12, in the last one $87. This shows when a budget starts to buy repeated contacts.
- **Groups are compared inside the same platforms.** Otherwise an age group looks strong only because it was bought on a strong platform.
- **Creatives are compared day by day.** The textbook formula treats every impression as independent and names a winner in every third test where there is none.
- **A budget is split step by step.** All budgets are cut into $1,000 steps, and the steps that add the most orders are bought first. No platform changes by more than -40% or +50%, because far from the current budget the curve is a guess. After the move the next order would cost $35 and bring $28 of profit, so the total budget should not grow.
- **High CTR on a site is a warning.** It is checked against visits where people actually did something.
- **Last year is the baseline for growth.** Otherwise the autumn season would count as an effect of the ads.

## Run it

```bash
pip install -r requirements.txt
python src/generate_data.py   # simulated exports
python src/run_analysis.py    # SQL model → dashboard tables
python src/evaluate.py        # accuracy check
pytest                        # tests
```

## Structure

`sql/` twelve analysis steps · `src/` Python: simulator, pipeline, evaluation · `dashboard/` Tableau workbook and its tables · `docs/` dashboard images · `data/` simulated exports and validation results · `tests/` logic tests
