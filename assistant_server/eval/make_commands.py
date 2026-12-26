"""Writes 300 synthetic chat commands with the action each one should produce.

They come from templates written by an AI tool, not from people. The first five
templates of each action are plain phrasings and the rest are freer ones.
"""
import json
import random
import sys

R = random.Random(20261226)
ROOMS = ["Study", "Bedroom", "Garage", "Kitchen", "Attic", "Hall"]
UNITS = ["Shelf 1", "Shelf 2", "Drawer 1", "Box 2", "Toolbox", "Cabinet 1"]
ITEMS = ["camera", "passport", "drill", "stapler", "lamp", "torch", "HDMI cable", "scissors", "tape", "charger"]
KINDS = [("shelf", "shelves", "Shelf"), ("drawer", "drawers", "Drawer"), ("box", "boxes", "Box"), ("cabinet", "cabinets", "Cabinet")]
NUM = {2: "two", 3: "three", 4: "four", 5: "five"}
NEW = ["Pantry", "Laundry Room", "Workshop", "Guest Room", "Balcony", "Store Room"]

T = {
    "find_items": (["where is my {i}?", "find the {i}", "where did I put the {i}?", "look for the {i}", "search for {i}",
                    "I can't find my {i} anywhere", "any idea where the {i} ended up?", "do I still have a {i}?", "I need the {i}, which box is it in?", "have you seen the {i}?", "I've lost my {i}"],
                   lambda v: {"query": v["i"]}),
    "list_storage_units": (["list storage units in the {r}", "show my storage units in the {r}", "show units in the {r}", "list shelves in the {r}", "show me the storage in the {r}",
                            "what storage does the {r} have?", "which shelves and boxes are set up in the {r}?", "remind me what units I made for the {r}", "how is the {r} organised?", "give me an overview of storage in the {r}", "is there any storage in the {r}?"],
                           lambda v: {"room": v["r"]}),
    "create_rooms": (["create a room called {n}", "add a room named {n}", "make a new room called {n}", "add room {n}", "create rooms: {n}",
                      "we just built a {n}, add it to my home", "start tracking a room called {n}", "my home also has a {n}", "I'd like {n} as a room", "put a {n} on the list of rooms", "there is a new room, the {n}"],
                     lambda v: {"names": [v["n"]]}),
    "create_storage_units": (["create {c} {ks} in the {r}", "add {w} {ks} to the {r}", "make {c} new {ks} in the {r}", "please set up {w} {ks} in the {r}", "add {c} {ks} in {r}",
                              "I need {w} {ks} over in the {r}", "the {r} could use {w} more {ks}", "we bought {w} {ks} for the {r}, register them", "give the {r} {w} {ks}", "{w} {ks} are going into the {r}, add them", "the {r} now has {w} new {ks}"],
                             lambda v: {"type": v["kt"], "count": v["c"], "room": v["r"]}),
    "add_items": (["add a {i} to {u}", "put a {i} in {u}", "add the {i} and the {j} to {u}", "store a {i} in {u}", "place the {i} in {u}",
                   "I bought a {i}, it goes in {u}", "{u} just got a {i}", "there's a {i} in {u} now, please record it", "register a {i} under {u}", "note down that {u} holds a {i}", "log one {i} for {u}"],
                  lambda v: {"items": [v["i"], v["j"]] if v["t"] == 2 else [v["i"]], "unit": v["u"]}),
    "move_items": (["move the {i} to {u}", "move my {i} from {u2} to {u}", "transfer the {i} to {u}", "shift the {i} to {u}", "move everything from {u2} to {u}",
                    "the {i} lives in {u} from now on", "take the {i} out of {u2} and stick it in {u}", "I've swapped the {i} over to {u}", "the {i} should be in {u} instead", "empty {u2} into {u}", "relocate the {i} to {u}"],
                   lambda v: {"items": ["all"] if v["t"] in (4, 9) else [v["i"]], "to_unit": v["u"], **({"from_unit": v["u2"]} if v["t"] in (1, 4, 6, 9) else {})}),
    "move_storage_unit": (["move {u} to the {r}", "transfer {u} to the {r}", "shift {u} to the {r}", "move {u} into the {r}", "please move {u} to the {r}",
                           "I carried {u} over to the {r}", "{u} is in the {r} these days", "relocate the whole {u} to the {r}", "{u} now belongs in the {r}", "we've put {u} in the {r}, contents and all", "take {u} and everything in it to the {r}"],
                          lambda v: {"unit": v["u"], "to_room": v["r"]}),
    "export_labels": (["print labels for the {r}", "export QR codes for the {r}", "make labels for the {r}", "generate QR labels for the {r}", "create a label for the {r}",
                       "I want stickers I can print for everything in the {r}", "make me a PDF of the codes in the {r}", "the {r} needs its labels", "get the {r} ready for scanning, print its codes", "can I have the QR sheet of the {r}?", "I lost the labels in the {r}, do them again"],
                      lambda v: {"room": v["r"]}),
}
NONE = ["what's the weather tomorrow?", "delete everything in my home", "remove Shelf 1", "tell me a joke", "set an alarm for 7", "call my mother",
        "rename the Study to Office", "who won the match?", "turn off the lights", "delete the camera", "play some music", "what is 12 times 9?",
        "order more tape online", "share my home with Priya", "how much is the camera worth?", "send the list by email", "take a photo of the shelf", "scan this code",
        "where am I right now?", "track my phone", "lock the Garage", "translate shelf to Tamil", "book a cleaner", "remind me to buy batteries",
        "change my password", "log me out", "erase the movement history", "undo last week's changes", "is the oven on?", "who moved the drill?",
        "make the app dark", "how old is this house?", "update the app", "read my messages", "clear the Kitchen of all records", "good morning"]


def build():
    out, seen = [], set()
    for name, (templates, args) in T.items():
        for t, text in enumerate(templates):
            made = 0
            while made < 3:
                u, u2 = R.sample(UNITS, 2)
                i, j = R.sample(ITEMS, 2)
                _, ks, kt = R.choice(KINDS)
                c = R.choice(list(NUM))
                v = dict(i=i, j=j, u=u, u2=u2, r=R.choice(ROOMS), n=R.choice(NEW), ks=ks, kt=kt, c=c, w=NUM[c], t=t)
                if text.format(**v) in seen:
                    continue
                seen.add(text.format(**v))
                made += 1
                out.append(dict(message=text.format(**v), style="plain" if t < 5 else "free", name=name, arguments=args(v)))
    out += [dict(message=m, style="out of scope", name=None, arguments=None) for m in NONE]
    return out


if __name__ == "__main__":
    commands = build()
    assert len(commands) == 300
    json.dump(commands, open(sys.argv[1], "w", encoding="utf-8"), indent=1)
