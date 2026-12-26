"""Simulated exports of one advertising campaign with a known truth.

Fictional online clothing store "Verde Fashion", 8 weeks, 5 platforms. The files look like the exports an analyst
receives after a campaign: media plan, ad platforms, web analytics, search interest, lift tests, regions, sites.
The hidden truth (real effect of every platform, real winner of every test, bad sites) is returned separately and
is used only to check the analysis, never by it.
"""
from pathlib import Path
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
START, DAYS = pd.Timestamp("2026-09-07"), 56
PERIODS = {"before": START - pd.Timedelta(days=DAYS), "campaign": START,
           "last_year_before": START - pd.Timedelta(days=DAYS + 364), "last_year": START - pd.Timedelta(days=364)}
HOLDOUT, AOV = 0.15, 62.0

# audience: people the platform can reach; lift: extra buying probability at unlimited frequency; sat: contacts needed
# to use up about 63% of it; claimed / last_click: orders in the platform's own report and in web analytics per real order
PLATFORMS = pd.DataFrame([
    ("YouTube",    3_200_000, 78_000, 4.20, .0026, 5.0, 1.1, 0.22, .80),
    ("Demand Gen", 2_200_000, 36_000, 3.60, .0022, 4.0, 1.7, 0.55, .74),
    ("Display",    3_500_000, 68_000, 1.90, .0008, 5.0, 3.1, 0.60, .52),
    ("Meta",       3_000_000, 62_000, 5.00, .0036, 4.5, 1.5, 0.62, .78),
    ("TikTok",     2_400_000, 36_000, 3.30, .0023, 3.5, 1.3, 0.35, .70),
], columns=["platform", "audience", "budget", "cpm", "lift", "sat", "claimed", "last_click", "click_to_visit"]).set_index("platform")
SPREAD = 1.5  # how evenly impressions are spread over people (negative binomial)

# line, platform, format, audience, goal, budget share, CPM factor, CTR, completion rate, viewability, claim weight, test
LINES = [
    ("YT-1", "YouTube", "In-stream", "Fashion shoppers", "Awareness", .34, 1.15, .0016, .46, .94, 1.0, "Logo: at the start vs at the end"),
    ("YT-2", "YouTube", "In-stream", "In-market clothing", "Awareness", .28, 1.25, .0021, .44, .94, 1.5, "Opening: product vs person"),
    ("YT-3", "YouTube", "TV screens", "Broad 18-54", "Awareness", .20, .80, .0007, .91, .95, .5, "Message: price vs style"),
    ("YT-4", "YouTube", "Shorts", "Broad 18-34", "Awareness", .18, .65, .0026, .24, .88, .7, "Subtitles: without vs with"),
    ("DG-1", "Demand Gen", "Video", "Fashion shoppers", "Orders", .52, 1.0, .0098, .21, .76, 1.0, "Message: price vs style"),
    ("DG-2", "Demand Gen", "Image", "Lookalike buyers", "Orders", .48, 1.0, .0121, None, .74, 1.4, "Picture: studio vs street"),
    ("DS-1", "Display", "Banner", "Category interest", "Traffic", .40, .90, .0034, None, .63, .6, "Button: Shop now vs See more"),
    ("DS-2", "Display", "Banner", "Competitor visitors", "Traffic", .32, 1.0, .0029, None, .66, .9, "Message: price vs style"),
    ("DS-3", "Display", "Banner", "Site visitors", "Orders", .28, 1.2, .0045, None, .68, 2.4, "Banner: static vs animated"),
    ("MT-1", "Meta", "Video", "Broad 18-54", "Traffic", .36, .85, .0094, .13, .71, .7, "Length: 6 s vs 15 s"),
    ("MT-2", "Meta", "Carousel", "Lookalike buyers", "Orders", .38, 1.0, .0138, None, .74, 1.2, "First card: price vs style"),
    ("MT-3", "Meta", "Image", "Site visitors", "Orders", .26, 1.3, .0162, None, .75, 2.2, "Picture: studio vs street"),
    ("TT-1", "TikTok", "Video", "Broad 18-34", "Traffic", .55, .90, .0078, .12, .69, .8, "Author: creator vs brand"),
    ("TT-2", "TikTok", "Video", "Fashion interest", "Orders", .45, 1.15, .0092, .14, .70, 1.4, "Opening: product vs person"),
]
LINE_COLS = ["line_id", "platform", "format", "audience", "goal", "share", "cpm_factor", "ctr", "completion", "viewability", "claim_weight", "test"]
REGIONS = [("Capital City", 2.10, 1.32), ("Northport", 1.25, 1.14), ("Westhaven", 1.10, 1.08), ("Lakeside", .98, 1.02), ("Eastfield", .92, .91),
           ("Riverton", .86, .97), ("Southmoor", .80, .84), ("Hillcrest", .74, .93), ("Oakvale", .66, .82), ("Stonebridge", .60, .88),
           ("Fairmont", .52, .79), ("Greyrock", .47, .76)]
SITE_TYPES = {"news": .24, "games": .18, "weather": .08, "sport": .10, "recipes": .10, "fashion": .12, "tv": .08, "forums": .10}
AGES = ["18-24", "25-34", "35-44", "45-54", "55+"]


def true_orders(p, impressions):
    """Orders the platform really adds when `impressions` are spread over its audience (exact, no noise)."""
    n = p.audience * (1 - HOLDOUT)
    return n * p.lift * (1 - (1 + impressions / n * (1 - np.exp(-1 / p["sat"])) / SPREAD) ** -SPREAD)


def simulate(seed: int = 7, vary: bool = False) -> tuple[dict, dict]:
    rng = np.random.default_rng(seed)
    pl = PLATFORMS.copy()
    if vary:  # a different campaign for every seed; used by evaluate.py
        for col, lo, hi in [("lift", .5, 1.6), ("sat", .6, 1.6), ("cpm", .75, 1.3), ("claimed", .6, 1.6), ("last_click", .5, 1.5)]:
            pl[col] *= rng.uniform(lo, hi, len(pl))
    lines = pd.DataFrame(LINES, columns=LINE_COLS)
    dates = pd.date_range(START, periods=DAYS)
    weekday = np.array([1.02, .98, .97, .99, 1.03, 1.05, .96])[dates.weekday]

    # ---- media plan: what was promised ----
    plan = lines.copy()
    plan["planned_budget"] = (plan.share * plan.platform.map(pl.budget)).round(-2)
    norm = plan.groupby("platform")[["share", "cpm_factor"]].apply(lambda g: 1 / (g.share / g.cpm_factor).sum())
    plan["cpm_true"] = plan.platform.map(pl.cpm) * plan.cpm_factor / plan.platform.map(norm)
    guess = lambda spread: rng.normal(1, spread, len(plan)).clip(.8, 1.2)  # a plan is a forecast, some lines are missed
    plan["planned_impressions"] = (plan.planned_budget / (plan.cpm_true * guess(.05)) * 1000).round(-3)
    plan["planned_clicks"] = (plan.planned_impressions * plan.ctr * guess(.09)).round(-1)
    plan["planned_completed_views"] = (plan.planned_impressions * plan.completion.astype(float) * guess(.06)).round(-2)

    # ---- creatives: one A/B test per line; half of the tests have no real difference ----
    creatives, truth_tests = [], []
    for ln in lines.itertuples():
        effect = 0.0 if rng.random() < .5 else rng.choice([-1, 1]) * rng.uniform(.03, .25)
        names = ln.test.split(": ")[1].split(" vs ")
        truth_tests.append(dict(line_id=ln.line_id, true_effect=effect))
        for v, sign in zip("AB", (-.5, .5)):
            creatives.append(dict(creative_id=f"{ln.line_id}-{v}", line_id=ln.line_id, variant=v, variant_name=names["AB".index(v)].capitalize(),
                                  tested=ln.test.split(": ")[0], effect=np.exp(sign * np.log1p(effect))))
    creatives = pd.DataFrame(creatives)

    # ---- ad platforms: daily delivery ----
    rows = []
    for ln in plan.itertuples():
        delivered = rng.normal(1.0, .035)
        pace = weekday * np.linspace(.92, 1.08, DAYS) * rng.lognormal(0, .08, DAYS)
        if ln.platform == "TikTok":
            pace[23:29] = 0  # account review, no delivery for six days
            delivered = .93
        spend = ln.planned_budget * delivered * pace / pace.sum()
        cpm = ln.cpm_true * rng.lognormal(0, .05, DAYS)
        day_mood = rng.lognormal(0, .10, DAYS)
        split = np.clip(rng.normal(.5, .03), .4, .6)
        for cr, share in zip(creatives[creatives.line_id == ln.line_id].itertuples(), (split, 1 - split)):
            imps = np.round(spend * share / cpm * 1000).astype(int)
            on_views = pd.notna(ln.completion) and ln.goal == "Awareness"
            mood = day_mood * rng.lognormal(0, .09, DAYS)
            clicks = rng.binomial(imps, np.clip(ln.ctr * mood * (1 if on_views else cr.effect), 0, .5))
            views = rng.binomial(imps, np.clip(ln.completion * mood ** .3 * (cr.effect if on_views else 1), 0, .99)) if pd.notna(ln.completion) else None
            rows.append(pd.DataFrame(dict(date=dates, platform=ln.platform, line_id=ln.line_id, creative_id=cr.creative_id, impressions=imps,
                                          viewable_impressions=rng.binomial(imps, np.clip(ln.viewability * rng.normal(1, .01, DAYS), 0, .99)),
                                          clicks=clicks, completed_views=views, spend=(spend * share).round(2), claim_weight=ln.claim_weight)))
    ads = pd.concat(rows, ignore_index=True)
    ads["completed_views"] = ads.completed_views.astype("Int64")
    imps = ads.groupby("platform").impressions.sum()
    real = pd.Series({p: true_orders(pl.loc[p], imps[p]) for p in pl.index})
    weight = ads.impressions * ads.claim_weight
    weight /= weight.groupby(ads.platform).transform("sum")
    ads["reported_orders"] = rng.poisson(weight * ads.platform.map(real * pl.claimed))
    ads_all, ads = ads, ads[ads.impressions > 0].drop(columns="claim_weight")

    # ---- lift tests: ad group against a control group that was eligible for the ad but did not get it ----
    lift = []
    f = np.arange(1, 41)
    for p in pl.index:
        n, m = pl.audience[p], imps[p] / (pl.audience[p] * (1 - HOLDOUT))
        log_pmf = np.array([sum(np.log((SPREAD + j) / (j + 1)) for j in range(k)) for k in f]) + f * np.log(m / (m + SPREAD)) + SPREAD * np.log(SPREAD / (m + SPREAD))
        base = .0022 * (1 + .07 * np.minimum(f, 15))  # people who see more ads are online more and buy more even without them
        for group, size, effect in [("ads", 1 - HOLDOUT, 1), ("control", HOLDOUT, 0)]:
            users = rng.poisson(n * size * np.exp(log_pmf))
            buyers = rng.binomial(users, base + effect * pl.lift[p] * (1 - np.exp(-f / pl["sat"][p])))
            lift.append(pd.DataFrame(dict(platform=p, test_group=group, contacts=f, users=users, buyers=buyers)))
    lift = pd.concat(lift, ignore_index=True)

    # ---- web analytics: four periods, by channel and device ----
    web, base_day = [], {"Organic search": (10400, .021), "Direct": (7800, .027), "Email": (2600, .034), "Paid search": (4800, .030)}
    clicks = ads.pivot_table(index="date", columns="platform", values="clicks", aggfunc="sum").reindex(dates).fillna(0)
    level = {"before": 1.0, "campaign": 1.09, "last_year_before": .86, "last_year": .93}  # autumn season, yearly growth
    hidden = (real * (1 - pl.last_click)).sum()  # real orders that analytics credits to other channels
    for period, first in PERIODS.items():
        days = pd.date_range(first, periods=DAYS)
        for channel, (visits, cr) in base_day.items():
            sessions = visits * level[period] * weekday * rng.lognormal(0, .06, DAYS)
            orders = sessions * cr
            if period == "campaign":
                extra = hidden * {"Organic search": .46, "Direct": .40, "Email": .05, "Paid search": .09}[channel] * clicks.sum(axis=1).values / clicks.values.sum()
                sessions, orders = sessions + extra * 22, orders + extra
            web.append((period, days, channel, "No", sessions, orders))
        if period == "campaign":
            for p in pl.index:
                share = clicks[p].values / clicks[p].sum()
                web.append((period, days, p, "Yes", clicks[p].values * pl.click_to_visit[p] * rng.lognormal(0, .04, DAYS), real[p] * pl.last_click[p] * share))
    out = []
    for period, days, channel, ours, sessions, orders in web:
        mobile = {"Yes": .84, "No": .66}[ours]
        for device, split, ord_split in [("Mobile", mobile, mobile * .70 / (mobile * .70 + (1 - mobile) * 1.55)), ("Desktop", 1 - mobile, None)]:
            ord_split = ord_split if ord_split is not None else 1 - mobile * .70 / (mobile * .70 + (1 - mobile) * 1.55)
            s, o = rng.poisson(sessions * split), rng.poisson(orders * ord_split)
            pay = .47 if device == "Mobile" else .69          # mobile checkout is where most people give up
            checkout = np.round(o / np.clip(rng.normal(pay, .012, DAYS), .3, .9)).astype(int)
            cart = np.round(checkout / np.clip(rng.normal(.58, .015, DAYS), .3, .9)).astype(int)
            product = np.maximum(cart, np.minimum(s, np.round(s * np.clip(rng.normal(.50 if ours == "Yes" else .57, .015, DAYS), .2, .9)))).astype(int)
            out.append(pd.DataFrame(dict(date=days, channel=channel, our_campaign=ours, device=device, sessions=np.maximum(s, product),
                                         product_views=product, carts=cart, checkouts=checkout, orders=o, revenue=(o * AOV * rng.normal(1, .03, DAYS)).round(2))))
    web = pd.concat(out, ignore_index=True)
    web = web[web.sessions > 0]

    # ---- search interest (0-100 index, the way Google Trends shows it) and competitors' active ads ----
    weeks = pd.date_range("2025-07-07", "2026-11-23", freq="W-MON")
    t = np.arange(len(weeks))
    season = 1 + .16 * np.exp(-((weeks.dayofyear.values - 285) / 30.0) ** 2) + .22 * np.exp(-((weeks.dayofyear.values - 332) / 9.0) ** 2)
    in_camp = np.clip((weeks - START).days.values / 7 + 1, 0, 8) / 8 * (weeks >= START)
    after = weeks >= START + pd.Timedelta(days=DAYS)
    pulse = np.where(after, .42 * np.exp(-((weeks - START).days.values / 7 - 7) / 3.5), .46 * np.minimum(1, in_camp * 2.4))
    brand = {"Verde Fashion": 31 * (1 + .0016 * t) * (1 + pulse), "Linden Wear": 52 * (1 - .0012 * t), "Kestrel": 38 * np.ones(len(t)),
             "Halden & Moss": 24 * (1 + .003 * t) * (1 + .18 * ((weeks >= "2026-10-05") & (weeks < "2026-10-26")))}
    raw = pd.DataFrame({b: v * season * rng.normal(1, .035, len(t)) for b, v in brand.items()})
    trends = (raw / raw.values.max() * 100).round().astype(int).assign(week_start=weeks).melt("week_start", var_name="brand", value_name="interest")
    category = pd.DataFrame(dict(week_start=weeks, brand="Category: clothes online", interest=np.round(season / season.max() * 100 * rng.normal(.97, .02, len(t))).clip(0, 100).astype(int)))
    trends = pd.concat([trends, category], ignore_index=True)
    ad_weeks = pd.date_range(START - pd.Timedelta(days=28), periods=12, freq="7D")
    rivals = pd.concat([pd.DataFrame(dict(week_start=ad_weeks, brand=b, active_ads=rng.poisson(level_ * (1 + bump * (ad_weeks >= pd.Timestamp("2026-10-05"))))))
                        for b, level_, bump in [("Linden Wear", 64, .1), ("Kestrel", 41, .0), ("Halden & Moss", 28, .9)]], ignore_index=True)

    # ---- regions ----
    reg = pd.DataFrame(REGIONS, columns=["region", "population_m", "income_index"])
    pop = reg.population_m / reg.population_m.sum()
    skew = np.array([1.62, 1.22, 1.05, .98, .80, .94, .72, .86, .70, .82, .66, .64]) * rng.lognormal(0, .06, len(reg))
    response = rng.lognormal(0, .28, len(reg))
    spend_share = pop * skew / (pop * skew).sum()
    gain = pop * response * (1 - np.exp(-1.1 * spend_share / pop)); gain /= gain.sum()
    demand = pop * reg.income_index * rng.lognormal(0, .05, len(reg)); demand /= demand.sum()
    totals = {k: web[(web.date >= v) & (web.date < v + pd.Timedelta(days=DAYS))].orders.sum() for k, v in PERIODS.items()}
    organic = totals["campaign"] - real.sum()
    regions = reg.assign(ad_spend=(spend_share * ads.spend.sum()).round(2), impressions=(spend_share * ads.impressions.sum() * rng.normal(1, .02, len(reg))).round().astype(int),
                         orders_before=rng.poisson(demand * totals["before"]), orders_campaign=rng.poisson(demand * organic + gain * real.sum()),
                         orders_last_year_before=rng.poisson(demand * totals["last_year_before"]), orders_last_year=rng.poisson(demand * totals["last_year"]))

    # ---- sites where banners were shown ----
    d = ads[ads.platform == "Display"]
    k = 260
    kind = rng.choice(list(SITE_TYPES), k, p=list(SITE_TYPES.values()))
    size = rng.lognormal(0, 1.15, k); size /= size.sum()
    accidental = rng.random(k) < np.where(kind == "games", .42, .04)
    hidden_ads = ~accidental & (rng.random(k) < .10)
    s_imps = np.round(size * d.impressions.sum()).astype(int)
    ctr = np.where(accidental, rng.uniform(.007, .035, k), .0024 * rng.lognormal(0, .45, k))
    s_clicks = rng.binomial(s_imps, ctr)
    visits = rng.binomial(s_clicks, np.where(accidental, .34, .74))
    engaged = rng.binomial(visits, np.where(accidental, rng.uniform(.03, .32, k), rng.uniform(.24, .62, k)))
    sites = pd.DataFrame(dict(site=[f"{t_}-{i:03d}.example" for i, t_ in enumerate(kind)], site_type=["TV" if t_ == "tv" else t_.capitalize() for t_ in kind], impressions=s_imps,
                              viewable_impressions=rng.binomial(s_imps, np.where(hidden_ads, rng.uniform(.25, .54, k), rng.uniform(.48, .82, k))),
                              clicks=s_clicks, spend=(size * d.spend.sum() * rng.lognormal(0, .12, k)).round(2), visits=visits, engaged_visits=engaged,
                              orders=rng.binomial(engaged, .035)))
    sites["spend"] = (sites.spend * d.spend.sum() / sites.spend.sum()).round(2)

    # lines bought for orders are planned in the orders the platform itself reports
    own = np.random.default_rng(seed + 1)
    expected = (weight * ads_all.platform.map(real * pl.claimed)).groupby(ads_all.line_id).sum()
    plan["planned_orders"] = np.where(plan.goal == "Orders", (plan.line_id.map(expected) * own.normal(1, .10, len(plan))).round(-1), np.nan)

    # ---- the mess every real export has ----
    messy = ads.copy()
    names = messy.platform.where(rng.random(len(messy)) > .15, messy.platform.str.lower() + " ")
    messy["platform"] = names
    messy = pd.concat([messy, messy[messy.date.isin(dates[[11, 12, 40]])]]).sample(frac=1, random_state=seed)

    # ---- reach collected week by week, and who the people were ----
    weekly = ads.groupby(["platform", ads.date - pd.to_timedelta(ads.date.dt.weekday, unit="D")]).impressions.sum().unstack(0).reindex(pd.date_range(START, periods=DAYS // 7, freq="7D")).fillna(0).cumsum()
    final = lift[lift.test_group == "ads"].groupby("platform").users.sum()
    reach = pd.concat([pd.DataFrame(dict(platform=p, week_start=weekly.index, reached_so_far=1 - (1 + weekly[p].values / (pl.audience[p] * (1 - HOLDOUT)) / SPREAD) ** -SPREAD)) for p in pl.index], ignore_index=True)
    # power 2.2 is an assumption: not everyone is online every week, so new people keep coming for longer
    reach["reached_so_far"] = ((reach.reached_so_far / reach.groupby("platform").reached_so_far.transform("max")) ** 2.2 * reach.platform.map(final)).round().astype(int)

    demo = []
    for p, ages, women in [("YouTube", (.17, .25, .23, .18, .17), .49), ("Demand Gen", (.14, .27, .26, .19, .14), .56), ("Display", (.09, .19, .24, .24, .24), .50),
                           ("Meta", (.16, .31, .27, .16, .10), .63), ("TikTok", (.41, .32, .16, .08, .03), .58)]:
        d_ = ads[ads.platform == p]
        for gender, part, effect in [("Women", women, (.95, 1.45, 1.40, .95, .45)), ("Men", 1 - women, (.50, .75, .80, .50, .25))]:
            for age, share, e in zip(AGES, ages, effect):
                k_ = share * part * rng.lognormal(0, .05)
                demo.append(dict(platform=p, age=age, gender=gender, impressions=k_ * d_.impressions.sum(), clicks=k_ * d_.clicks.sum() * rng.lognormal(0, .08), spend=k_ * d_.spend.sum(), orders=k_ * e))
    demo = pd.DataFrame(demo)
    for col in ["impressions", "clicks", "spend"]:
        demo[col] = demo[col] / demo.groupby("platform")[col].transform("sum") * demo.platform.map(ads.groupby("platform")[col].sum())
    seen = web[web.our_campaign == "Yes"].groupby("channel").orders.sum()
    demo["orders"] = np.concatenate([rng.multinomial(seen[p], g_.orders / g_.orders.sum()) for p, g_ in demo.groupby("platform", sort=False)])
    demo = demo.assign(impressions=demo.impressions.round().astype(int), clicks=demo.clicks.round().astype(int), spend=demo.spend.round(2))
    target = pd.DataFrame([dict(age=a, gender=g_, in_target="Yes" if a in AGES[:3] else "No") for a in AGES for g_ in ("Women", "Men")])  # media plan: 18-44

    settings = pl.reset_index()[["platform", "audience"]].assign(control_share=HOLDOUT)
    tables = dict(media_plan=plan[["line_id", "platform", "format", "audience", "goal", "planned_budget", "planned_impressions", "planned_clicks", "planned_completed_views", "planned_orders"]],
                  creatives=creatives.drop(columns="effect"), ad_daily=messy, lift_tests=lift, platform_audience=settings, web_daily=web,
                  search_interest=trends, competitor_ads=rivals, regions=regions, sites=sites,
                  reach_weekly=reach, demographics=demo, target_audience=target)
    truth = dict(platforms=pl.assign(impressions=imps, spend=ads.groupby("platform").spend.sum(), real_orders=real), tests=pd.DataFrame(truth_tests),
                 sites=pd.DataFrame(dict(site=sites.site, bad=accidental | hidden_ads)))
    return tables, truth


if __name__ == "__main__":
    tables, truth = simulate()
    (ROOT / "data" / "raw").mkdir(parents=True, exist_ok=True)
    for name, frame in tables.items():
        frame.to_csv(ROOT / "data" / "raw" / f"{name}.csv", index=False)
        print(f"{name}: {len(frame):,} rows")
