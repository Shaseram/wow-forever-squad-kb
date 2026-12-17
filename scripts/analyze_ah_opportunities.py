#!/usr/bin/env python3
"""
Cross-references live realm Auctionator.lua prices (v8 CBOR) with local
WoW Forever 1.60.1 SkillUpForever recipe/vendor/threshold DBs to find real,
data-backed crafting, smelting, vendor-flip, and gathering opportunities.

Read-only: inspects local WoW Forever SavedVariables and AddOn Lua data only.

Usage:
  python scripts/analyze_ah_opportunities.py
  python scripts/analyze_ah_opportunities.py --max-skill 150
  python scripts/analyze_ah_opportunities.py --profession 164 --max-skill 200
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Any

from check_ah_prices import extract_cbor_prices, fmt
from wow_config import detect_wow_forever_root, find_account_dirs, load_config

PROF_NAMES = {
    129: "First Aid",
    164: "Blacksmithing",
    165: "Leatherworking",
    171: "Alchemy",
    185: "Cooking",
    186: "Mining",
    197: "Tailoring",
    202: "Engineering",
    333: "Enchanting",
}

# Curated high-interest Horde/neutral leveling & dungeon mats (levels 15-45)
LEVELING_MATS = [
    # Ores & Stones
    ("2770", "Copper Ore", "Mining 1+"),
    ("2840", "Copper Bar", "Smelt 1"),
    ("2771", "Tin Ore", "Mining 65+ (Barrens/Stonetalon/Hillsbrad)"),
    ("3576", "Tin Bar", "Smelt 65"),
    ("2841", "Bronze Bar", "Smelt 65 (1 Copper + 1 Tin -> 2 Bronze)"),
    ("2775", "Silver Ore", "Mining 75+ (Rare spawn in Tin veins)"),
    ("2842", "Silver Bar", "Smelt 75"),
    ("2772", "Iron Ore", "Mining 125+ (1k Needles/Arathi/RFK/Desolace)"),
    ("3575", "Iron Bar", "Smelt 125"),
    ("2776", "Gold Ore", "Mining 155+ (Rare spawn in Iron veins)"),
    ("3577", "Gold Bar", "Smelt 155"),
    ("3859", "Steel Bar", "Smelt 165 (Iron + Coal)"),
    ("3858", "Mithril Ore", "Mining 175+ (Badlands/STV/Uldaman/Mara)"),
    ("3860", "Mithril Bar", "Smelt 175"),
    ("2835", "Rough Stone", "Copper veins"),
    ("2836", "Coarse Stone", "Tin veins"),
    ("2838", "Heavy Stone", "Iron veins"),
    ("7912", "Solid Stone", "Mithril veins"),
    ("12365", "Dense Stone", "Thorium veins"),
    # Gems from Mining
    ("774", "Malachite", "Copper/Tin veins"),
    ("818", "Tigerseye", "Copper/Tin veins"),
    ("1210", "Shadowgem", "Tin/Silver/Iron veins"),
    ("1206", "Moss Agate", "Tin/Iron veins"),
    ("1705", "Lesser Moonstone", "Iron/Gold/Mithril veins"),
    ("1529", "Jade", "Iron/Gold/Mithril veins"),
    ("3864", "Citrine", "Iron/Mithril veins"),
    # Cloths & Silk
    ("2589", "Linen Cloth", "Lv 5-20 Humanoids"),
    ("2592", "Wool Cloth", "Lv 16-30 (SFK/RFK/Barrens/Hillsbrad)"),
    ("4306", "Silk Cloth", "Lv 28-42 (SM/RFK/STV)"),
    ("4338", "Mageweave Cloth", "Lv 38-50 (ZF/Uldaman/Tanaris)"),
    ("3182", "Spider's Silk", "Stonetalon/Hillsbrad/Duskwood spiders"),
    ("4337", "Thick Spider's Silk", "Arathi/Dustwallow/Desolace spiders"),
    # High-value monster / dungeon / fishing drops
    ("6522", "Deviate Fish", "Barrens Oases / Wailing Caverns fishing"),
    ("6657", "Savory Deviate Delight", "Cooked Deviate Fish (PvP/RP staple)"),
    ("6661", "Recipe: Savory Deviate Delight", "Rare Barrens drop"),
    ("4402", "Small Flame Sac", "Whelps / Badlands / Wetlands / Swamp"),
    ("7067", "Elemental Earth", "Badlands / Arathi / Uldaman elementals"),
    ("7068", "Elemental Fire", "Arathi / Un'Goro elementals"),
    ("7070", "Elemental Water", "STV / Arathi water elementals"),
    ("5498", "Small Lustrous Pearl", "Clams (Murlocs/Naga/BFD)"),
    ("5500", "Iridescent Pearl", "Clams (Lv 25-40 coastal mobs)"),
    ("7972", "Ichor of Undeath", "Undead Lv 35+"),
    ("2452", "Swiftthistle", "Briarthorn/Mageroyal (Herbalism)"),
    ("2863", "Coarse Sharpening Stone", "BS 65 (1 Coarse Stone)"),
    ("3240", "Coarse Weightstone", "BS 65 (1 Coarse Stone + 1 Wool Cloth)"),
    ("2871", "Heavy Sharpening Stone", "BS 125 (1 Heavy Stone)"),
    ("3241", "Heavy Weightstone", "BS 125 (1 Heavy Stone + 1 Wool Cloth)"),
    ("7964", "Solid Sharpening Stone", "BS 200 (1 Solid Stone)"),
    ("7965", "Solid Weightstone", "BS 200 (1 Solid Stone + 1 Silk Cloth)"),
    ("6042", "Iron Shield Spike", "BS 150 (Tank/PvP BiS enchant)"),
    ("7967", "Mithril Shield Spike", "BS 215 (Tank/PvP BiS enchant)"),
    ("15869", "Silver Skeleton Key", "BS 100 (Opens locked chests/doors)"),
    ("15870", "Golden Skeleton Key", "BS 150 (Opens locked chests/doors)"),
    ("15871", "Truesilver Skeleton Key", "BS 200 (Opens Scholo/Strat/chests)"),
    ("253664", "Linen Reagent Bag", "Forever 5th slot bag"),
    ("253667", "Woolen Reagent Bag", "Forever 5th slot bag"),
]


def load_skillup_data(wow_root: Path) -> dict[str, Any]:
    base = wow_root / "Interface" / "AddOns" / "SkillUpForever" / "Data"
    recipes_text = (base / "Recipes.lua").read_text(encoding="utf-8", errors="replace")
    thresh_text = (base / "Thresholds.lua").read_text(encoding="utf-8", errors="replace")
    vendor_text = (base / "Vendor.lua").read_text(encoding="utf-8", errors="replace")
    trainer_text = (base / "Trainer.lua").read_text(encoding="utf-8", errors="replace")

    # Parse Thresholds: [spellID] = { o, y, g, gr }, -- Name
    thresholds: dict[int, tuple[int, int, int, int]] = {}
    spell_names: dict[int, str] = {}
    for m in re.finditer(
        r"\[(\d+)\]\s*=\s*\{\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)\s*\},?\s*--\s*([^\r\n;]+)",
        thresh_text,
    ):
        sid = int(m.group(1))
        thresholds[sid] = (int(m.group(2)), int(m.group(3)), int(m.group(4)), int(m.group(5)))
        spell_names[sid] = m.group(6).strip()

    # Parse Trainer fees/req: [spellID] = { fee, reqSkill }
    trainer_recipes: dict[int, tuple[int, int]] = {}
    for m in re.finditer(r"\[(\d+)\]\s*=\s*\{\s*(\d+),\s*(\d+)\s*\}", trainer_text):
        trainer_recipes[int(m.group(1))] = (int(m.group(2)), int(m.group(3)))

    # Parse Vendor prices + item names + faction sides
    vendor_prices: dict[int, int] = {}
    vendor_names: dict[int, str] = {}
    v_split = vendor_text.split("ns.VendorPatternSides")
    for m in re.finditer(r"\[(\d+)\]\s*=\s*(\d+),?\s*--\s*([^\r\n]+)", v_split[0]):
        iid = int(m.group(1))
        vendor_prices[iid] = int(m.group(2))
        vendor_names[iid] = m.group(3).strip()

    vendor_sides: dict[int, str] = {}
    if len(v_split) > 1:
        for m in re.finditer(r'\[(\d+)\]\s*=\s*"([^"]*)"', v_split[1]):
            vendor_sides[int(m.group(1))] = m.group(2)

    # Parse RecipeData: [spellID] = { skillLine = ..., reagents = { ... }, output = { itemID = ..., quantity = ... } }
    recipes: dict[int, dict[str, Any]] = {}
    rd_start = recipes_text.find("ns.RecipeData = {")
    rd_end = recipes_text.find("ns.RecipeScrolls = {")
    rd_block = recipes_text[rd_start:rd_end]
    for line in rd_block.splitlines():
        m = re.match(r"\s*\[(\d+)\]\s*=\s*\{\s*skillLine\s*=\s*(\d+),\s*reagents\s*=\s*\{(.*)\},\s*output\s*=\s*(.*)\s*\},?", line)
        if not m:
            continue
        sid = int(m.group(1))
        skill_line = int(m.group(2))
        reagents = [
            (int(rm.group(1)), int(rm.group(2)))
            for rm in re.finditer(r"itemID\s*=\s*(\d+),\s*quantity\s*=\s*(\d+)", m.group(3))
        ]
        out_m = re.search(r"itemID\s*=\s*(\d+),\s*quantity\s*=\s*([0-9.]+)", m.group(4))
        if not out_m:
            continue
        out_id = int(out_m.group(1))
        out_qty = float(out_m.group(2))
        recipes[sid] = {
            "spell_id": sid,
            "name": spell_names.get(sid, f"Spell #{sid}"),
            "skill_line": skill_line,
            "reagents": reagents,
            "out_id": out_id,
            "out_qty": out_qty,
            "thresh": thresholds.get(sid, (1, 1, 1, 1)),
            "is_trainer": sid in trainer_recipes,
            "trainer_req": trainer_recipes[sid][1] if sid in trainer_recipes else thresholds.get(sid, (1, 1, 1, 1))[0],
        }

    # Parse ItemSellPrices (vendor sell value of output items)
    sell_prices: dict[int, int] = {}
    sp_start = recipes_text.find("ns.ItemSellPrices = {")
    sp_end = recipes_text.find("ns.ItemGear = {")
    for m in re.finditer(r"\[(\d+)\]\s*=\s*(\d+)", recipes_text[sp_start:sp_end]):
        sell_prices[int(m.group(1))] = int(m.group(2))

    return {
        "recipes": recipes,
        "vendor_prices": vendor_prices,
        "vendor_names": vendor_names,
        "vendor_sides": vendor_sides,
        "sell_prices": sell_prices,
    }


def get_ah(db: dict[str, Any], item_id: int | str) -> tuple[int | None, int]:
    entry = db.get(str(item_id))
    if not isinstance(entry, dict) or not isinstance(entry.get("m"), (int, float)):
        return None, 0
    avail_dict = entry.get("a", {})
    avail = int(list(avail_dict.values())[-1]) if isinstance(avail_dict, dict) and avail_dict else 0
    return int(entry["m"]), avail


def analyze_profession(
    db: dict[str, Any],
    data: dict[str, Any],
    skill_line: int,
    max_skill: int,
    min_avail: int = 3,
    min_profit: int = 50,
) -> list[dict[str, Any]]:
    vendor_prices = data["vendor_prices"]
    vendor_sides = data["vendor_sides"]
    results = []
    for rec in data["recipes"].values():
        if rec["skill_line"] != skill_line:
            continue
        orange, yellow, green, grey = rec["thresh"]
        req_skill = rec["trainer_req"] if rec["is_trainer"] else orange
        if req_skill > max_skill:
            continue
        out_price, out_avail = get_ah(db, rec["out_id"])
        if out_price is None or out_avail < min_avail:
            continue

        total_cost = 0
        missing_reagent = False
        reagent_notes = []
        for rid, qty in rec["reagents"]:
            ah_p, _ = get_ah(db, rid)
            # Only treat vendor price as reliable if it is NOT a limited/recipe pattern or Alliance-only
            vp = vendor_prices.get(rid)
            vname = data["vendor_names"].get(rid, "")
            is_recipe_scroll = vname.startswith(("Recipe:", "Plans:", "Pattern:", "Schematic:", "Formula:"))
            is_ally_only = vendor_sides.get(rid) == "A"
            if vp is not None and not is_recipe_scroll and not is_ally_only:
                unit_cost = min(vp, ah_p) if ah_p is not None else vp
                src = "V" if unit_cost == vp else "AH"
            elif ah_p is not None:
                unit_cost = ah_p
                src = "AH"
            else:
                missing_reagent = True
                break
            total_cost += unit_cost * qty
            reagent_notes.append(f"{qty}x#{rid}({fmt(unit_cost)}{src})")

        if missing_reagent or total_cost <= 0:
            continue

        gross_rev = int(round(out_price * rec["out_qty"]))
        net_rev = int(round(gross_rev * 0.95))  # 5% AH cut
        net_profit = net_rev - total_cost
        roi = (net_profit / total_cost) * 100.0
        if net_profit >= min_profit or skill_line == 186:
            results.append(
                {
                    "name": rec["name"],
                    "req": req_skill,
                    "thresh": rec["thresh"],
                    "trainer": rec["is_trainer"],
                    "out_id": rec["out_id"],
                    "out_qty": rec["out_qty"],
                    "out_price": out_price,
                    "out_avail": out_avail,
                    "cost": total_cost,
                    "net_rev": net_rev,
                    "profit": net_profit,
                    "roi": roi,
                    "reagents": ", ".join(reagent_notes),
                }
            )
    results.sort(key=lambda x: x["profit"], reverse=True)
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Analyze live AH crafting & market opportunities in WoW Forever")
    parser.add_argument("--max-skill", type=int, default=200, help="Max skill requirement to inspect (default: 200)")
    parser.add_argument("--min-avail", type=int, default=3, help="Min AH availability to filter outliers (default: 3)")
    args = parser.parse_args()

    cfg = load_config()
    wow_root = detect_wow_forever_root()
    account_dirs = find_account_dirs(wow_root)
    if cfg.get("account"):
        scoped = [d for d in account_dirs if d.name == cfg["account"]]
        if scoped:
            account_dirs = scoped

    auc_file = account_dirs[0] / "SavedVariables" / "Auctionator.lua"
    realm_name, db = extract_cbor_prices(auc_file.read_bytes(), cfg.get("realm"))
    data = load_skillup_data(wow_root)

    print(f"=== LIVE AH OPPORTUNITY SCAN: {realm_name} ({len(db):,} items) ===\n")

    # 1. ALL MINING SMELTING ARBITRAGE
    print("--- 1. MINING SMELTING ARBITRAGE (after 5% AH cut) ---")
    smelts = analyze_profession(db, data, 186, max_skill=300, min_avail=1, min_profit=-999999)
    smelts.sort(key=lambda x: x["req"])
    for r in smelts:
        sign = "+" if r["profit"] >= 0 else "-"
        print(
            f"  [Sk {r['req']:3d} | grey {r['thresh'][3]:3d}] {r['name']:22s} | "
            f"Cost {fmt(r['cost']):>9s} -> {r['out_qty']:.0f}x {fmt(r['out_price']):>9s} (net {fmt(r['net_rev']):>9s}) | "
            f"Profit: {sign}{fmt(abs(r['profit'])):>9s} ({r['roi']:+6.1f}%) | avail:{r['out_avail']}"
        )

    # 2. BLACKSMITHING PROFITABLE CRAFTS (1-75 Now, 75-150 Soon, 150-225 Mid)
    for title, lo, hi, m_avail in [
        ("2A. BLACKSMITHING NOW (Skill 1-75, avail>=5)", 1, 75, 5),
        ("2B. BLACKSMITHING JOURNEYMAN (Skill 76-150, avail>=3)", 76, 150, 3),
        ("2C. BLACKSMITHING EXPERT (Skill 151-225, avail>=3)", 151, 225, 3),
    ]:
        print(f"\n--- {title} ---")
        rows = [
            r
            for r in analyze_profession(db, data, 164, max_skill=hi, min_avail=m_avail, min_profit=30)
            if lo <= r["req"] <= hi
        ]
        for r in rows[:15]:
            src = "TRAINER" if r["trainer"] else "PLAN/DROP"
            print(
                f"  [Sk {r['req']:3d} {src:9s}] {r['name']:32s} | "
                f"Cost {fmt(r['cost']):>9s} -> AH {fmt(r['out_price']):>9s} | "
                f"Net +{fmt(r['profit']):>9s} ({r['roi']:+6.0f}%) | avail:{r['out_avail']}"
            )

    # 3. COOKING & FIRST AID QUICK WINS (1-175)
    print("\n--- 3. COOKING PROFITABLE CRAFTS (Skill 1-175, avail>=10) ---")
    cook_rows = analyze_profession(db, data, 185, max_skill=175, min_avail=10, min_profit=40)
    for r in cook_rows[:12]:
        src = "TRAINER" if r["trainer"] else "RECIPE"
        print(
            f"  [Sk {r['req']:3d} {src:7s}] {r['name']:32s} | "
            f"Cost {fmt(r['cost']):>9s} -> {r['out_qty']:.0f}x {fmt(r['out_price']):>8s} | "
            f"Net +{fmt(r['profit']):>9s} ({r['roi']:+6.0f}%) | avail:{r['out_avail']}"
        )

    # 4. HORDE / NEUTRAL VENDOR RECIPE & ITEM FLIPS
    print("\n--- 4. HORDE / NEUTRAL VENDOR-TO-AH FLIPS (avail>=2, net >= 5s) ---")
    flips = []
    for iid, vp in data["vendor_prices"].items():
        side = data["vendor_sides"].get(iid, "")
        if side == "A":
            continue
        ah_p, avail = get_ah(db, iid)
        if ah_p is None or avail < 2:
            continue
        net_profit = int(round(ah_p * 0.95)) - vp
        if net_profit >= 500:  # >= 5s net profit
            flips.append((net_profit, vp, ah_p, avail, side or "BOTH", data["vendor_names"].get(iid, f"#{iid}"), iid))
    flips.sort(reverse=True)
    for prof, vp, ah_p, avail, side, name, iid in flips[:18]:
        print(
            f"  [{side:4s}] {name:42s} (#{iid:6d}) | "
            f"Vendor {fmt(vp):>8s} -> AH {fmt(ah_p):>10s} | Net +{fmt(prof):>9s} | avail:{avail}"
        )

    # 5. HIGH-VALUE LEVELING & DUNGEON MATS (Lv 15-45)
    print("\n--- 5. LEVELING & DUNGEON MATS SNAPSHOT (PvP Horde Live) ---")
    mat_rows = []
    for iid, name, where in LEVELING_MATS:
        p, avail = get_ah(db, iid)
        if p is not None:
            mat_rows.append((p, avail, name, where, iid))
    mat_rows.sort(reverse=True)
    for p, avail, name, where, iid in mat_rows:
        print(f"  {fmt(p):>10s} | avail:{avail:6d} | {name:32s} | {where}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
