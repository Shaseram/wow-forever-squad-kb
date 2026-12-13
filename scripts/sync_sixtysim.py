#!/usr/bin/env python3
"""
Fetches live WoW Forever Phase 1 simulation data directly from sixtySim.com's
static JS/JSON bundles (no headless browser / Playwright required!).

Extracts:
  - Phase 1 1-boss 3-min (bench3p1) DPS, Tank, and Healer rankings
  - Phase 1 3-adds 3-min (cleave180p1) cleave rankings
  - Exact Warrior race rankings (Orc vs Undead vs Tauren vs Troll vs Skyborne, etc.)
  - Best Horde Skyborne classes/specs by simulation rank

Saves report to: docs/patches/sixtysim-meta-latest.md
"""

from __future__ import annotations

import json
import re
import urllib.request
from datetime import datetime
from pathlib import Path
from typing import Any

BASE_URL = "https://sixtysim.com"
REPO_ROOT = Path(__file__).resolve().parent.parent
OUT_MD = REPO_ROOT / "docs" / "patches" / "sixtysim-meta-latest.md"
OUT_JSON = REPO_ROOT / "docs" / "patches" / "sixtysim-meta-latest.json"


def fetch(path: str) -> str:
    url = path if path.startswith("http") else BASE_URL + path
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.read().decode("utf-8", errors="ignore")


def extract_vite_json(js_text: str) -> Any:
    m = re.search(r"JSON\.parse\(`(.*)`\)", js_text, re.S)
    if m:
        raw = m.group(1)
        raw = raw.replace("\\`", "`").replace("\\${", "${").replace("\\\\", "\\")
        return json.loads(raw)
    m2 = re.search(r"var\s+\w+\s*=\s*(\{.*\})\s*;\s*export", js_text, re.S)
    if m2:
        return json.loads(m2.group(1))
    # Fallback: find first { ... } matching JSON
    start = js_text.find("{")
    end = js_text.rfind("}")
    if start != -1 and end != -1 and end > start:
        return json.loads(js_text[start : end + 1])
    raise ValueError(f"Could not extract JSON from JS bundle ({js_text[:160]!r})")


def main() -> int:
    index_html = fetch("/?fight=bench3")

    digest_files_m = re.search(r"/app-assets/digestFiles-[A-Za-z0-9_-]+\.js", index_html)
    races_loader_m = re.search(r"/app-assets/races-[A-Za-z0-9_-]+\.js", index_html)
    if not digest_files_m or not races_loader_m:
        raise RuntimeError("Could not locate SixtySim asset bundles in index HTML")

    digest_loader = fetch(digest_files_m.group(0))
    races_loader = fetch(races_loader_m.group(0))

    b3p1_m = re.search(r"digests_bench3p1-[A-Za-z0-9_-]+\.js", digest_loader)
    c180p1_m = re.search(r"digests_cleave180p1-[A-Za-z0-9_-]+\.js", digest_loader)
    races_b3p1_m = re.search(r"races_bench3p1-[A-Za-z0-9_-]+\.js", races_loader)

    if not b3p1_m or not races_b3p1_m:
        raise RuntimeError("Could not locate bench3p1 digest or race bundle")

    bench3 = extract_vite_json(fetch("/app-assets/" + b3p1_m.group(0)))
    cleave180 = extract_vite_json(fetch("/app-assets/" + c180p1_m.group(0))) if c180p1_m else {}
    races = extract_vite_json(fetch("/app-assets/" + races_b3p1_m.group(0)))

    # Parse DPS & Tank boards from bench3p1
    dps_rows: list[dict[str, Any]] = []
    tank_rows: list[dict[str, Any]] = []
    healer_rows: list[dict[str, Any]] = []

    for build_key, info in bench3.items():
        if not isinstance(info, dict):
            continue
        dps = info.get("dps")
        tps = info.get("tps")
        hps = info.get("hps")
        role = info.get("role")
        entry = {
            "build": build_key,
            "dps": dps,
            "tps": tps,
            "hps": hps,
            "dtps": info.get("dtps"),
            "role": role,
            "cleaveDps": cleave180.get(build_key, {}).get("dps") if isinstance(cleave180.get(build_key), dict) else None,
        }
        is_tank = ("tank" in build_key or "prot" in build_key or "bear" in build_key or role == "tank")
        is_healer = ("heal" in build_key or "holy" in build_key or "resto" in build_key or "disc" in build_key or role == "healer")
        if is_tank and tps is not None:
            tank_rows.append(entry)
        elif is_healer and hps is not None:
            healer_rows.append(entry)
        elif dps is not None:
            dps_rows.append(entry)

    dps_rows.sort(key=lambda x: -(x["dps"] or 0))
    tank_rows.sort(key=lambda x: -(x["tps"] or 0))
    healer_rows.sort(key=lambda x: -(x["hps"] or 0))

    # Extract Warrior race sims
    warrior_races: dict[str, Any] = {}
    for k, v in sorted(races.items()):
        if "war" in k.lower() or "arms" in k.lower() or "fury" in k.lower():
            warrior_races[k] = v

    # Extract Skyborne (Windshaper = Horde, High Order = Alliance) rankings across all specs
    skyborne_rows: list[dict[str, Any]] = []
    for spec_key, v in races.items():
        rlist = v.get("races", [])
        if not rlist:
            continue
        top_score = rlist[0].get("score", 0)
        for rank, r in enumerate(rlist, 1):
            rlow = r.get("race", "").lower()
            if "windshaper" in rlow or "high order" in rlow or "sky" in rlow:
                pct = (r["score"] / top_score * 100.0) if top_score else 0.0
                skyborne_rows.append(
                    {
                        "spec": spec_key,
                        "metric": v.get("metric"),
                        "race": r.get("race"),
                        "faction": r.get("faction"),
                        "rank": rank,
                        "totalRaces": len(rlist),
                        "score": r.get("score"),
                        "pctOfTop": round(pct, 2),
                        "racialsWorth": r.get("racialsWorth", 0),
                    }
                )
    skyborne_rows.sort(key=lambda x: (x["rank"], -x["pctOfTop"]))

    payload = {
        "syncedAt": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "source": BASE_URL + "/?fight=bench3",
        "dps": dps_rows,
        "tanks": tank_rows,
        "healers": healer_rows,
        "warriorRaces": warrior_races,
        "skyborne": skyborne_rows,
    }
    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(payload, indent=2), encoding="utf-8")

    # Build clean Markdown summary
    lines = [
        "# SixtySim — WoW Forever Phase 1 Meta Snapshot (`bench3p1` & `cleave180p1`)",
        "",
        f"> **Source:** `{BASE_URL}/?fight=bench3` | **Synced:** `{payload['syncedAt']}` | **5,000 iterations, Phase 1 BiS**",
        "",
        "## 1. Phase 1 DPS Rankings (1 Boss · 3 min vs 3 Adds Cleave)",
        "",
        "| Rank | Build | 1-Boss DPS | % of #1 | 3-Add Cleave DPS |",
        "| ---: | :--- | ---: | ---: | ---: |",
    ]
    top_dps = dps_rows[0]["dps"] if dps_rows else 1
    for i, r in enumerate(dps_rows, 1):
        pct = (r["dps"] / top_dps * 100.0) if top_dps else 0
        clv = f"{r['cleaveDps']:.1f}" if r["cleaveDps"] is not None else "-"
        lines.append(f"| {i} | `{r['build']}` | **{r['dps']:.1f}** | {pct:.1f}% | {clv} |")

    lines += [
        "",
        "## 2. Phase 1 Tank Rankings (1 Boss · 3 min)",
        "",
        "| Build | TPS | DPS | DTPS |",
        "| :--- | ---: | ---: | ---: |",
    ]
    for r in tank_rows:
        dtps = f"{r['dtps']:.1f}" if r["dtps"] is not None else "-"
        dps_s = f"{r['dps']:.1f}" if r["dps"] is not None else "-"
        lines.append(f"| `{r['build']}` | **{r['tps']:.1f}** | {dps_s} | {dtps} |")

    lines += ["", "## 3. Warrior Race Simulations (Phase 1, 1 Boss · 3 min)", ""]
    for spec_key, v in warrior_races.items():
        rlist = v.get("races", [])
        top_s = rlist[0]["score"] if rlist else 1
        lines += [
            f"### `{spec_key}` (metric: `{v.get('metric')}`)",
            "",
            "| Rank | Race | Faction | Score | % of #1 | Racials Worth |",
            "| ---: | :--- | :--- | ---: | ---: | ---: |",
        ]
        for idx, r in enumerate(rlist, 1):
            pct = (r["score"] / top_s * 100.0) if top_s else 0
            lines.append(
                f"| {idx} | **{r['race']}** | {r.get('faction', '-')} | {r['score']:.2f} | {pct:.2f}% | {r.get('racialsWorth', 0):+.2f} |"
            )
        lines.append("")

    lines += [
        "## 4. Skyborne Race Performance (Top Specs)",
        "",
        "| Spec | Metric | Race | Faction | Rank | % of #1 | Racials Worth |",
        "| :--- | :--- | :--- | :--- | :---: | ---: | ---: |",
    ]
    for r in skyborne_rows[:20]:
        lines.append(
            f"| `{r['spec']}` | {r['metric']} | {r['race']} | {r['faction']} | #{r['rank']}/{r['totalRaces']} | {r['pctOfTop']:.2f}% | {r['racialsWorth']:+.2f} |"
        )
    lines.append("")

    OUT_MD.write_text("\n".join(lines), encoding="utf-8")
    print(f"[OK] Saved {OUT_MD} ({len(dps_rows)} DPS, {len(tank_rows)} Tanks, {len(warrior_races)} Warrior race boards)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
