"""Check the methods on simulated campaigns where the true answer is known, against the usual shortcuts.

Every campaign has different prices, effects, saturation and platform over-reporting.
"""
import argparse
import json
import numpy as np
import pandas as pd

from generate_data import HOLDOUT, simulate, true_orders
from run_analysis import PARAMS, ROOT, run


def shift_by_cost(cost: pd.Series, spend: pd.Series) -> pd.Series:
    """The usual shortcut: cut every platform to the lower limit, then fill the cheapest ones first. Same limits as in the model."""
    new, left = spend * PARAMS["min_change"], spend.sum() * (1 - PARAMS["min_change"])
    for p in cost.sort_values().index:
        add = min(left, spend[p] * (PARAMS["max_change"] - PARAMS["min_change"]))
        new[p], left = new[p] + add, left - add
    return new


def check(seed: int) -> tuple[list, list, dict, dict]:
    tables, truth = simulate(seed, vary=True)
    con = run(tables)
    pl, real = truth["platforms"], lambda budget: sum(true_orders(pl.loc[p], b / (pl.spend[p] / pl.impressions[p])) for p, b in budget.items())
    get = lambda sql, key="platform": con.sql(sql).df().set_index(key)

    ch, limit = get("FROM channels"), get("FROM frequency_limit")
    price, profit = pl.spend / pl.impressions, limit.profit_per_order
    best = np.maximum(1, np.floor(pl["sat"] * np.log(np.maximum(pl.lift * profit / (pl["sat"] * price), 1))))
    # shortcut: highest number of contacts at which the cost per buyer, without a control group, is still below the profit
    raw = con.sql("SELECT platform, contacts, ad_rate FROM lift_by_contacts").df()
    raw["ok"] = raw.contacts * raw.platform.map(price) / raw.ad_rate <= raw.platform.map(profit)
    shortcut = raw[raw.ok].groupby("platform").contacts.max().reindex(pl.index).fillna(1)
    frequency = [dict(best=best[p], model=limit.max_contacts[p], shortcut=shortcut[p], rule_of_three=3) for p in pl.index]

    tests = get("FROM creative_tests", "line_id").join(truth["tests"].set_index("line_id"))
    # shortcut: the textbook formula, in which every impression is independent
    n = con.sql("SELECT line_id, variant, SUM(impressions) AS n FROM ads JOIN creatives USING (creative_id, line_id) GROUP BY ALL").df().pivot(index="line_id", columns="variant", values="n")
    rate = (tests.rate_a + tests.rate_b) / 2
    textbook = ((tests.rate_b - tests.rate_a) / np.sqrt(rate * (1 - rate) * (1 / n.A + 1 / n.B).reindex(tests.index))).abs() > PARAMS["z_limit"]
    tests["textbook"] = textbook
    creative = [dict(real=t.true_effect != 0, textbook=t.textbook, model=t.has_winner == "Yes", right=np.sign(t.difference) == np.sign(t.true_effect)) for t in tests.itertuples()]

    now, new = real(pl.spend), get("FROM next_budget").new_budget
    budget = dict(model=real(new * pl.spend.sum() / new.sum()) / now - 1, reported=real(shift_by_cost(ch.reported_cost, pl.spend)) / now - 1,
                  last_click=real(shift_by_cost(ch.analytics_cost, pl.spend)) / now - 1,
                  lift_total_error=ch.real_orders.sum() / pl.real_orders.sum() - 1, reported_total_error=ch.reported_orders.sum() / pl.real_orders.sum() - 1)

    q = get("FROM site_quality", "site").join(truth["sites"].set_index("site"))
    sites = dict(found=int(((q.quality != "Good") & q.bad).sum()), flagged=int((q.quality != "Good").sum()), bad=int(q.bad.sum()))
    return frequency, creative, budget, sites


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--campaigns", type=int, default=100)
    n = ap.parse_args().campaigns
    f, c, b, s = zip(*(check(1000 + i) for i in range(n)))
    f, c, b, s = pd.DataFrame(sum(f, [])), pd.DataFrame(sum(c, [])), pd.DataFrame(b), pd.DataFrame(s)
    result = dict(
        campaigns=n,
        frequency_error_contacts=dict(model=(f.model - f.best).abs().mean(), rule_of_three=(f.rule_of_three - f.best).abs().mean(),
                                      no_control_group=(f.shortcut - f.best).abs().mean(), average_best=f.best.mean()),
        budget_orders_change=dict(model=b.model.mean(), reported=b.reported.mean(), last_click=b.last_click.mean()),
        budget_made_worse=dict(model=(b.model < 0).mean(), reported=(b.reported < 0).mean(), last_click=(b.last_click < 0).mean()),
        total_orders_error=dict(lift_tests=b.lift_total_error.abs().mean(), platform_reports=b.reported_total_error.abs().mean()),
        creative_tests=dict(real_winners_found=(c[c.real].model & c[c.real].right).mean(), false_winners=c[~c.real].model.mean(), textbook_false_winners=c[~c.real].textbook.mean(), wrong_direction=(c[c.real].model & ~c[c.real].right).mean(), tests=len(c)),
        sites=dict(precision=s.found.sum() / s.flagged.sum(), recall=s.found.sum() / s.bad.sum()))
    result = json.loads(json.dumps(result, default=float), parse_float=lambda x: round(float(x), 4))
    (ROOT / "data" / "evaluation.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))
