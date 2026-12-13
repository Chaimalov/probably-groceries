"""Offline purchase-only sensitivity audit. Never sends data or emits identifiers.

Independent reference for A/B and pooled duration on historical exports without
availability dates. The Swift replay is authoritative for production contexts.
"""
import argparse
from collections import defaultdict
from datetime import datetime, timedelta
import json
import random
from statistics import median
from zoneinfo import ZoneInfo


def parse(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def baskets(rows):
    result = []
    for time, product, amount, unit in rows:
        if not result or time - last >= timedelta(hours=3):
            result.append(defaultdict(list))
        result[-1][product].append((time, amount, unit))
        last = time
    return result


def candidates(rows, origin):
    history = defaultdict(list)
    for basket in baskets(rows):
        for key, entries in basket.items():
            t, q, u = entries[-1]
            history[key].append((t.date(), q if len(entries) == 1 else None, u))
    features = {}
    for key, visits in history.items():
        ages = [(origin.date() - d).days for d, _, _ in visits]
        gaps = [a-b for a, b in zip(ages, ages[1:])]
        _, q, unit = visits[-1]
        amounts = [v if u == unit else None for _, v, u in visits]
        known = [v for v in amounts if v is not None]
        typical = median(gaps) if gaps else None
        delay = typical
        if q is not None:
            mid = median(known)
            sample = [gap for gap, v in zip(gaps, amounts)
                      if v is not None and (v > mid) == (q > mid)]
            if len(sample) >= 2:
                delay = median(sample)
        features[key] = (len(visits), round(sum(0.5**(a/28) for a in ages), 2),
                         ages[-1], typical, delay, q, unit)
    pool = [f[3] for f in features.values() if f[3] is not None]
    scores = {name: {} for name in ("A", "B", "pooled", "recency")}
    for key, (n, weight, age, typical, delay, _, _) in features.items():
        pooled = ((n-1)*delay+2*median(pool))/(n+1) if delay is not None else None
        def score(days):
            return weight*min(1, (age+1)/max(1, 28 if days is None else days))
        scores["A"][key] = n
        scores["B"][key] = score(delay)
        scores["pooled"][key] = score(pooled)
        scores["recency"][key] = -age
    return features, {name: set(sorted(s, key=lambda k: (-s[k], k))[:5]) for name, s in scores.items()}


def ratio(a, b):
    return round(a/b, 4) if b else None


def summarize(records):
    hits = emitted = possible = observed = empty = changed = episodes = successes = 0
    previous, credited, leads, errors = set(), set(), [], []
    for i, (chosen, features, target, origin) in enumerate(records):
        truth = {p for _, p, _, _ in target}
        hits += len(chosen & truth)
        emitted += len(chosen)
        possible += len(truth & features.keys())
        observed += len(truth)
        empty += not chosen
        changed += len(previous ^ chosen) if i else 0
        episodes += len(chosen - previous)
        credited &= chosen
        successes += len((chosen & truth) - credited)
        credited |= chosen & truth
        previous = chosen
        for key in chosen & truth:
            time, _, amount, unit = next(row for row in target if row[1] == key)
            leads.append((time-origin).total_seconds()/86400)
            q, u = features[key][-2:]
            if q is not None and u == unit:
                errors.append(abs(amount-q))
    return dict(origins=len(records), hits=hits, emitted=emitted, eligible=possible,
                observed=observed, precision=ratio(hits, emitted), recall=ratio(hits, possible),
                empty=empty, churn=changed, episodes=episodes, successful_episodes=successes,
                lead_days=ratio(sum(leads), len(leads)), mae=ratio(sum(errors), len(errors)),
                comparable=len(errors))


def evaluate(report):
    end = parse(report["generatedAt"])
    zone = ZoneInfo(report["timeZoneIdentifier"])
    rows = {}
    for p in report["shoppingData"]["purchases"]:
        if p["listID"] == report["selectedListID"] and 1 <= p["quantity"] <= 9999:
            t = parse(p["purchasedAt"])
            if t <= end:
                rows[p["id"]] = (t.astimezone(zone), p["productID"], p["quantity"], p.get("unit"))
    rows = sorted(rows.values(), key=lambda r: (r[0], r[1]))
    if not rows:
        return {}
    # Days 0–20 train, 21–34 validation, 35 onward locked test.
    first = rows[0][0].replace(hour=0, minute=0, second=0, microsecond=0)
    output = {}
    for split, start, stop in [("validation", 21, min(end, first+timedelta(days=35))),
                                ("test", 35, end)]:
        by_window = {h: defaultdict(list) for h in ("3", "7", "basket")}
        censored = defaultdict(int)
        unknown = total = 0
        origin = first+timedelta(days=start)
        while origin < stop:
            past = [r for r in rows if origin-timedelta(days=180) <= r[0] <= origin]
            future = [r for r in rows if origin < r[0] <= stop]
            features, models = candidates(past, origin)
            total += len(features)
            unknown += sum(f[0] < 3 for f in features.values())
            for h, groups in by_window.items():
                if h == "basket":
                    trips = baskets(future)
                    if not trips or (past and future[0][0]-past[-1][0] < timedelta(hours=3)):
                        censored[h] += 1
                        continue
                    last = max(entries[-1][0] for entries in trips[0].values())
                    if stop-last < timedelta(hours=3):
                        censored[h] += 1
                        continue
                    target = [r for r in future if r[0] <= last]
                else:
                    cutoff = origin + timedelta(days=int(h))
                    if cutoff > stop:
                        censored[h] += 1
                        continue
                    target = [r for r in future if r[0] <= cutoff]
                for name, chosen in models.items():
                    groups[name].append((chosen, features, target, origin))
            origin += timedelta(days=1)
        result = dict(censored=dict(censored), insufficient_intervals=unknown, candidates=total)
        for h, groups in by_window.items():
            result[h] = {name: summarize(records) for name, records in groups.items()}
            if not groups:
                continue
            # Paired contiguous week resampling. Suppress unstable intervals.
            n = len(groups["A"])
            if n >= 28:
                rng = random.Random(42)
                deltas = []
                for _ in range(1000):
                    indices = []
                    while len(indices) < n:
                        offset = rng.randrange(n-6)
                        indices.extend(range(offset, offset+7))
                    b, a = [summarize([groups[k][i] for i in indices[:n]]) for k in ("B","A")]
                    if a["precision"] is not None and b["precision"] is not None:
                        deltas.append(b["precision"]-a["precision"])
                if len(deltas) == 1000:
                    result[h]["paired_precision_B_minus_A_95"] = [sorted(deltas)[i] for i in (24,974)]
        output[split] = result
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export")
    with open(parser.parse_args().export, encoding="utf8") as data:
        print(json.dumps(evaluate(json.load(data)), indent=2))
