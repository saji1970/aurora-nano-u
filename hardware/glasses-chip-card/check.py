"""Reads KiCad's report (drc.json) and the placed board, and says what is wrong with it."""
import collections
import json

d = json.load(open("drc.json"))
kinds = collections.Counter((v["severity"], v["type"]) for v in d["violations"])
print("KiCad:", len(d["unconnected_items"]), "open connections,", sum(n for (s, _), n in kinds.items() if s == "error"), "errors,", sum(n for (s, _), n in kinds.items() if s == "warning"), "warnings")
for (s, t), n in sorted(kinds.items()):
    v = next(v for v in d["violations"] if v["type"] == t)
    print("  %s %s x%d, for example: %s: %s" % (s, t, n, v["description"], " | ".join("%s %s" % (i["description"], tuple(i["pos"].values())) for i in v["items"])))
for v in d["unconnected_items"][:5]:
    print("  open:", " | ".join(i["description"] for i in v["items"]))
