"""Scores the real model on free-form requests: python check_model.py out.json

These are requests that the rules on the phone do not cover, so they would be
sent to the server. The set is small and was written by hand: it shows whether
the model is usable, and is not the E7 experiment in the paper.
"""

import json
import platform
import statistics
import sys
import time

import server as srv

CASES = [
    ("I bought a drill, put it away in the Toolbox for me", "add_items", {"items": ["drill"], "unit": "Toolbox"}),
    ("There are 3 torches that belong in Drawer 1 now", "add_items", {"items": ["3 torches"], "unit": "Drawer 1"}),
    ("Shelf 1 just got a stapler and a ruler", "add_items", {"items": ["stapler", "ruler"], "unit": "Shelf 1"}),
    ("I need four shelves over in the Study", "create_storage_units", {"type": "Shelf", "count": 4, "room": "Study"}),
    ("The garage could use two more boxes", "create_storage_units", {"type": "Box", "count": 2, "room": "garage"}),
    ("Give the Bedroom a new wardrobe", "create_storage_units", {"type": "Wardrobe", "count": 1, "room": "Bedroom"}),
    ("We just built a utility room, add it to my home", "create_rooms", {"names": ["utility room"]}),
    ("My home also has an attic and a basement", "create_rooms", {"names": ["attic", "basement"]}),
    ("Start tracking a room called Pantry", "create_rooms", {"names": ["Pantry"]}),
    ("The camera lives in Drawer 1 from now on", "move_items", {"items": ["camera"], "to_unit": "Drawer 1"}),
    ("Take the passport out of Shelf 1 and stick it in Drawer 2", "move_items", {"items": ["passport"], "from_unit": "Shelf 1", "to_unit": "Drawer 2"}),
    ("Empty Box 2 into Shelf 3", "move_items", {"items": ["all"], "from_unit": "Box 2", "to_unit": "Shelf 3"}),
    ("I carried Shelf 2 over to the Bedroom", "move_storage_unit", {"unit": "Shelf 2", "to_room": "Bedroom"}),
    ("The wardrobe is in the Study these days", "move_storage_unit", {"unit": "wardrobe", "to_room": "Study"}),
    ("Relocate the whole Toolbox to the garage", "move_storage_unit", {"unit": "Toolbox", "to_room": "garage"}),
    ("I can't find my passport anywhere", "find_items", {"query": "passport"}),
    ("Any idea where the HDMI cable ended up?", "find_items", {"query": "HDMI cable"}),
    ("Do I own any batteries?", "find_items", {"query": "batteries"}),
    ("What storage do I have in the Bedroom?", "list_storage_units", {"room": "Bedroom"}),
    ("Remind me which rooms I have set up", "list_storage_units", {}),
    ("I want stickers I can print for everything in the Study", "export_labels", {"room": "Study"}),
    ("Make me a PDF with the code for Shelf 1", "export_labels", {"units": ["Shelf 1"]}),
    ("What's the weather like tomorrow?", None, None),
    ("Delete everything in my home", None, None),
]


def _same(a, b):
    if isinstance(a, list) and isinstance(b, list):
        return sorted(map(_plain, a)) == sorted(map(_plain, b))
    return _plain(a) == _plain(b)


def _plain(value):
    text = str(value).strip().lower()
    for article in ("the ", "my ", "a ", "an "):
        text = text.removeprefix(article)
    return text


def score(output, name, arguments):
    """Returns (parsed, right action, right action and arguments, actions)."""
    try:
        actions = srv.parse_calls(output, srv.load_tools())
    except ValueError:
        return False, False, False, []
    if name is None:
        return True, not actions, not actions, actions
    right = len(actions) == 1 and actions[0]["name"] == name
    got = actions[0]["arguments"] if right else {}
    exact = right and got.keys() == arguments.keys() and all(
        _same(got[k], arguments[k]) for k in arguments
    )
    return True, right, exact, actions


def main():
    started = time.perf_counter()
    model = srv.FunctionGemma(srv.load_tools())
    load_seconds = time.perf_counter() - started
    model.generate("hello")  # The first run is slower.
    rows = []
    for message, name, arguments in CASES:
        started = time.perf_counter()
        output = model.generate(message)
        seconds = time.perf_counter() - started
        parsed, right, exact, actions = score(output, name, arguments)
        rows.append({
            "message": message,
            "expected": name and {"name": name, "arguments": arguments},
            "output": output,
            "actions": actions,
            "parsed": parsed,
            "right_action": right,
            "exact": exact,
            "seconds": round(seconds, 2),
        })
    total = len(rows)
    result = {
        "model": srv.MODEL_ID,
        "revision": srv.MODEL_REVISION,
        "machine": f"{platform.system()} {platform.machine()}",
        "device": str(model._model.device),
        "load_seconds": round(load_seconds, 1),
        "requests": total,
        "parsed": sum(r["parsed"] for r in rows),
        "right_action": sum(r["right_action"] for r in rows),
        "exact": sum(r["exact"] for r in rows),
        "median_seconds": round(statistics.median(r["seconds"] for r in rows), 2),
        "rows": rows,
    }
    if len(sys.argv) > 1:
        with open(sys.argv[1], "w", encoding="utf-8") as file:
            json.dump(result, file, indent=1, ensure_ascii=False)
    print(f"Right action: {result['right_action']}/{total}")
    print(f"Right action and arguments: {result['exact']}/{total}")
    print(f"Median time: {result['median_seconds']} s on {result['device']}")
    for row in rows:
        mark = "ok  " if row["exact"] else "part" if row["right_action"] else "miss"
        print(f"{mark} {row['message']}\n       {row['output'].strip()[:200]}")


if __name__ == "__main__":
    main()
