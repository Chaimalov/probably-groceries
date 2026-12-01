"""Evaluate a recency benchmark against held-out purchases, outside the app."""
import argparse
from collections import Counter, defaultdict
from datetime import datetime, timedelta
import json
import math
from pathlib import Path


def evaluate(report, k=5, days=7, folds=4):
    list_id = report["selectedListID"]
    events = sorted(
        (datetime.fromisoformat(p["purchasedAt"].replace("Z", "+00:00")), p["productID"])
        for p in report["shoppingData"]["purchases"] if p["listID"] == list_id
    )
    if not events:
        return []
    window = timedelta(days=days)
    # Anchor at the last observed event; each window includes its right endpoint.
    latest = events[-1][0]
    results = []
    for fold in reversed(range(folds)):
        end = latest - fold * window
        cutoff = end - window
        last_purchase = {pid: date for date, pid in events if date <= cutoff}
        if not last_purchase:
            continue
        ranked = sorted(last_purchase, key=lambda pid: (last_purchase[pid], pid), reverse=True)[:k]
        actual = {pid for date, pid in events if cutoff < date <= end}
        hits = sum(pid in actual for pid in ranked)
        gain = sum(1 / math.log2(i + 2) for i, pid in enumerate(ranked) if pid in actual)
        ideal = sum(1 / math.log2(i + 2) for i in range(min(k, len(actual))))
        results.append({
            "cutoff": cutoff.isoformat(),
            "training_products": len(last_purchase),
            "test_products": len(actual),
            "test_products_seen_in_training": len(actual & last_purchase.keys()),
            "precision": hits / len(ranked),
            "precision_at_k": hits / k,
            "recall": hits / len(actual) if actual else None,
            "ndcg_at_k": gain / ideal if ideal else None,
        })
    return results


def audit(report):
    data = report["shoppingData"]
    names = defaultdict(Counter)
    for event in [*data["purchases"], *data["items"]]:
        names[event["listID"]][event["productID"]] += 1
    products = {product["id"]: product for product in data["products"]}
    groups = Counter(products[pid]["name"] for pid in names[report["selectedListID"]] if pid in products)
    return {
        "purchases": len(data["purchases"]),
        "products": len(products),
        "decision_batches_in_export": len(data["decisionBatches"]),
        "duplicate_exact_name_groups_in_selected_list": sum(count > 1 for count in groups.values()),
        "learning_links": sum(len(product.get("learningLinks") or []) for product in products.values()),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("diagnostics", type=Path)
    args = parser.parse_args()
    report = json.loads(args.diagnostics.read_text())
    folds = evaluate(report)
    metrics = ("precision", "precision_at_k", "recall", "ndcg_at_k")
    averages = {}
    for metric in metrics:
        values = [fold[metric] for fold in folds if fold[metric] is not None]
        averages[metric] = sum(values) / len(values) if values else None
    print(json.dumps({"audit": audit(report), "folds": folds, "macro_average": averages}, indent=2))
