"""Scores rules only, model only, and both on the synthetic commands.

python score_commands.py commands.json rules.json result.json
"""
import json
import statistics
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import server as srv  # noqa: E402

TYPES = {"shelves": "shelf", "drawers": "drawer", "boxes": "box", "cabinets": "cabinet"}


def plain(value):
    text = str(value).strip().lower()
    for word in ("the ", "my ", "a ", "an "):
        text = text.removeprefix(word)
    return TYPES.get(text, text)


def same(a, b):
    if isinstance(a, list) or isinstance(b, list):
        a, b = (x if isinstance(x, list) else [x] for x in (a, b))
        return sorted(map(plain, a)) == sorted(map(plain, b))
    return plain(a) == plain(b)


def judge(actions, command):
    """Returns (right action, right action and arguments)."""
    if command["name"] is None:
        return (not actions,) * 2
    # "move Shelf 1 to the Study" names a unit in the item slot; the app's
    # planner turns that into a unit move, so it counts as the same request.
    if len(actions) == 1 and actions[0]["name"] == "move_items" and command["name"] == "move_storage_unit":
        a = actions[0]["arguments"]
        ok = same(a.get("items"), [command["arguments"]["unit"]]) and same(a.get("to_unit"), command["arguments"]["to_room"])
        return ok, ok
    if len(actions) != 1 or actions[0]["name"] != command["name"]:
        return False, False
    got, want = actions[0]["arguments"], command["arguments"]
    if command["name"] == "export_labels" and "units" in got and "room" not in got:
        got = {"room": got["units"][0]} if len(got["units"]) == 1 else got  # Also resolved by the planner.
    return True, got.keys() == want.keys() and all(same(got[k], want[k]) for k in want)


def main():
    commands = json.load(open(sys.argv[1], encoding="utf-8"))
    rules = json.load(open(sys.argv[2], encoding="utf-8"))
    tools = srv.load_tools()
    model = srv.FunctionGemma(tools)
    model.generate("hello")
    rows, seconds = [], []
    for command, rule in zip(commands, rules):
        started = time.perf_counter()
        output = model.generate(command["message"])
        seconds.append(time.perf_counter() - started)
        try:
            proposed = srv.parse_calls(output, tools)
        except ValueError:
            proposed = []
        rows.append(dict(command, rule=rule, model=proposed, output=output,
                         rules_ok=judge(rule or [], command), model_ok=judge(proposed, command),
                         both_ok=judge(proposed if rule is None else rule, command)))
    summary = {}
    for style in ("plain", "free", "out of scope", "all"):
        part = [r for r in rows if style in ("all", r["style"])]
        summary[style] = {"commands": len(part), "matched_by_rules": sum(r["rule"] is not None for r in part)}
        for way in ("rules", "model", "both"):
            summary[style][way] = {"action": sum(r[way + "_ok"][0] for r in part), "exact": sum(r[way + "_ok"][1] for r in part)}
    seconds.sort()
    result = {"note": "Synthetic commands written by an AI tool, not by people", "model": srv.MODEL_ID,
              "revision": srv.MODEL_REVISION, "median_seconds": round(statistics.median(seconds), 2),
              "p95_seconds": round(seconds[int(0.95 * len(seconds))], 2), "summary": summary, "rows": rows}
    json.dump(result, open(sys.argv[3], "w", encoding="utf-8"), indent=1)
    print(json.dumps({k: result[k] for k in ("median_seconds", "p95_seconds", "summary")}, indent=1))


if __name__ == "__main__":
    main()
