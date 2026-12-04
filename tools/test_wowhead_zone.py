"""Runs tools/merge_wowhead_zone.py on a fake zone export and checks what it writes."""
import json
import os
import subprocess
import sys
import tempfile

from lupa import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

export = {
    "source": "test",
    "zone": 616,
    "objects": {
        "Marefoil": {"id": 566788, "type": -3, "title": "Marefoil", "data": {"616": [
            {"coords": [[10.04, 20.0], [10.2, 20.1], [55.0, 60.0], [55.1, 60.0]], "uiMapId": 2482, "uiMapName": "Mount Hyjal"}]}},
        "Heavy Thorium Vein": {"id": 566779, "type": -4, "title": "Heavy Thorium Vein", "data": {"616": [
            {"coords": [[30.0, 30.0], [70.0, 70.0]], "uiMapId": 2482, "uiMapName": "Mount Hyjal"}]}},
        "Demonsage": {"id": 566786, "type": -3, "title": "Demonsage", "data": {"616": [
            {"coords": [[1.0, 1.0]], "uiMapId": 2482, "uiMapName": "Mount Hyjal"},
            {"coords": [[5.0, 5.0]], "uiMapId": 999999, "uiMapName": "Nowhere"}]}},
        "Lift Lever": {"id": 572897, "type": -9, "title": "Lift Lever", "data": {"616": [
            {"coords": [[9.0, 9.0]], "uiMapId": 2482}]}},
        "Empty": {"id": 1, "type": -3, "title": "Empty", "data": None},
    },
}


def load(path, global_name):
    lua = LuaRuntime(register_eval=False, unpack_returned_tuples=True)
    run = lua.eval("function(src, g) local env = {pairs = pairs, ipairs = ipairs} env[g] = {} "
                   "local f, e = load(src, 'data', 't', env) if not f then error(e) end f() return env[g] end")
    data = run(open(path, encoding="utf-8").read(), global_name)
    return {r: {i: [(p[1], p[2]) for p in pts.values()] for i, pts in items.items()} for r, items in data.items()}


with tempfile.TemporaryDirectory() as tmp:
    src = os.path.join(tmp, "export.json")
    json.dump(export, open(src, "w"))
    herbs, ores = os.path.join(tmp, "herbs.lua"), os.path.join(tmp, "ores.lua")
    proc = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/merge_wowhead_zone.py"), src,
                           "--zone-map", os.path.join(ROOT, "docs/DONNEES_GATHERMATE.md"),
                           "--out-herbs", herbs, "--out-ores", ores], capture_output=True, text=True, cwd=ROOT)
    assert proc.returncode == 0, proc.stderr
    h = load(herbs, "HerbRoute_Data")
    o = load(ores, "HerbRoute_OreData")
    assert set(h) == {"Mount Hyjal"} and set(h["Mount Hyjal"]) == {"Marefoil", "Demonsage"}, h
    # two points of Marefoil are within 0.5 % of each other and merge, (55.0, 60.0) and (55.1, 60.0) as well
    assert len(h["Mount Hyjal"]["Marefoil"]) == 2, h["Mount Hyjal"]["Marefoil"]
    assert o == {"Mount Hyjal": {"Heavy Thorium Vein": [(30.0, 30.0), (70.0, 70.0)]}}, o
    assert "zone not mapped: uiMapId 999999" in proc.stderr, proc.stderr
    assert "no data for Empty" in proc.stderr
    assert "Lift Lever" not in open(herbs).read() + open(ores).read()
    export["objects"]["Marefoil"]["data"]["16"] = [{"coords": [[40.0, 40.0]], "uiMapId": 1447, "uiMapName": "Azshara"}]
    json.dump(export, open(src, "w"))
    subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/merge_wowhead_zone.py"), src,
                    "--zone-map", os.path.join(ROOT, "docs/DONNEES_GATHERMATE.md"), "--only-region", "Mount Hyjal",
                    "--out-herbs", herbs, "--out-ores", ores], capture_output=True, text=True, cwd=ROOT, check=True)
    assert set(load(herbs, "HerbRoute_Data")) == {"Mount Hyjal"}, "the other zones of an object are left out"
    print("WOWHEAD ZONE OK")
