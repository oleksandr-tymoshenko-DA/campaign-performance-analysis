"""The analysis must give the right answer when the right answer is obvious."""
import sys
from pathlib import Path
import numpy as np
import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from generate_data import simulate
from run_analysis import PARAMS, run


@pytest.fixture(scope="module")
def campaign():
    tables, truth = simulate()
    return tables, truth, run(tables)


def one(con, sql):
    return con.sql(sql).fetchall()[0][0]


def test_repeated_days_and_messy_names_do_not_change_spend(campaign):
    tables, truth, con = campaign
    assert tables["ad_daily"].spend.sum() > truth["platforms"].spend.sum() * 1.02  # the raw export really is broken
    assert one(con, "SELECT SUM(spend) FROM ads") == pytest.approx(truth["platforms"].spend.sum(), abs=1)
    assert one(con, "SELECT COUNT(DISTINCT platform) FROM ads") == 5
    assert one(con, "SELECT COUNT(*) FROM ads WHERE platform IS NULL") == 0


def test_every_table_adds_up_to_the_same_spend(campaign):
    con = campaign[2]
    total = one(con, "SELECT SUM(spend) FROM ads")
    for sql in ["SELECT SUM(spend) FROM plan_vs_fact", "SELECT SUM(spend) FROM channels", "SELECT SUM(ad_spend) FROM region_results", "SELECT SUM(budget_now) FROM next_budget"]:
        assert one(con, sql) == pytest.approx(total, rel=1e-4)


def test_periods_compare_the_same_weekdays(campaign):
    days = campaign[2].sql("SELECT ISODOW(first_day) AS d, last_day - first_day + 1 AS n FROM periods").df()
    assert days.d.nunique() == 1 and set(days.n) == {56}


def test_ad_without_effect_loses_money_and_gets_the_lowest_limit(campaign):
    tables = dict(campaign[0])
    lift = tables["lift_tests"].copy()
    control = lift[(lift.platform == "Meta") & (lift.test_group == "control")].set_index("contacts")
    rows = (lift.platform == "Meta") & (lift.test_group == "ads")
    same_rate = lift[rows].contacts.map(control.buyers / control.users.clip(lower=1))
    lift.loc[rows, "buyers"] = (lift[rows].users * same_rate).round().astype(int)  # the ad group buys exactly like the control group
    con = run({**tables, "lift_tests": lift})
    assert one(con, "SELECT verdict FROM channels WHERE platform = 'Meta'") == "Loses money"
    assert one(con, "SELECT max_contacts FROM frequency_limit WHERE platform = 'Meta'") == 1


def test_identical_creatives_have_no_winner_and_a_big_gap_has_one(campaign):
    tables = dict(campaign[0])
    ads = tables["ad_daily"].sort_values(["creative_id", "date"]).reset_index(drop=True)
    a, b = ads.creative_id == "DG-1-A", ads.creative_id == "DG-1-B"
    ads.loc[b, ["impressions", "clicks"]] = ads.loc[a, ["impressions", "clicks"]].values
    c, d = ads.creative_id == "DG-2-A", ads.creative_id == "DG-2-B"
    ads.loc[d, "impressions"], ads.loc[d, "clicks"] = ads.loc[c, "impressions"].values, (ads.loc[c, "clicks"].values * 1.4).astype(int)
    con = run({**tables, "ad_daily": ads})
    assert one(con, "SELECT winner FROM creative_tests WHERE line_id = 'DG-1'") == "No clear winner"
    assert one(con, "SELECT winner = name_b FROM creative_tests WHERE line_id = 'DG-2'")


def test_next_budget_keeps_the_total_and_the_limits(campaign):
    b = campaign[2].table("next_budget").df()
    assert b.new_budget.sum() == pytest.approx(b.budget_now.sum(), abs=PARAMS["step_size"])
    assert (b.new_budget <= b.budget_now * PARAMS["max_change"]).all()
    assert (b.new_budget >= b.budget_now * PARAMS["min_change"] - PARAMS["step_size"]).all()
    assert b.orders_change.sum() > 0


def test_accidental_clicks_are_flagged_but_a_tiny_site_is_not(campaign):
    tables = dict(campaign[0])
    extra = pd.DataFrame([dict(site="bad.example", site_type="Games", impressions=200_000, viewable_impressions=140_000, clicks=5_000, spend=380.0, visits=1_700, engaged_visits=90, orders=0),
                          dict(site="tiny.example", site_type="News", impressions=300, viewable_impressions=200, clicks=3, spend=0.6, visits=2, engaged_visits=0, orders=0)])
    q = run({**tables, "sites": pd.concat([tables["sites"], extra])}).table("site_quality").df().set_index("site").quality
    assert q["bad.example"] == "Accidental clicks" and q["tiny.example"] == "Good"


def test_funnel_never_grows(campaign):
    f = campaign[2].sql("SELECT share_of_previous FROM website_funnel WHERE step_no > 1").df().share_of_previous
    assert np.all((f > 0) & (f <= 1))


def test_new_people_and_groups_add_up(campaign):
    con = campaign[2]
    assert one(con, "SELECT SUM(new_people) FROM reach_growth") == one(con, "SELECT SUM(reach) FROM channels")
    assert one(con, "SELECT SUM(orders) FROM audience_groups") == one(con, "SELECT SUM(analytics_orders) FROM channels")
    assert one(con, "SELECT SUM(expected_orders) / SUM(orders) FROM audience_groups") == pytest.approx(1)
