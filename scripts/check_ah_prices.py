#!/usr/bin/env python3
"""
Read-only lookup of scanned Auction House prices in local Auctionator.lua
(auto-detects WoW Forever account folder via wow_config.py).

Usage:
  python scripts/check_ah_prices.py
  python scripts/check_ah_prices.py --id 4240 --id 2592
"""

from __future__ import annotations

import argparse
import re
import sys

from wow_config import detect_wow_forever_root, find_account_dirs, load_config

DEFAULT_ITEMS = {
    "4238": "Linen Bag (6 slots)",
    "4240": "Woolen Bag (8 slots)",
    "4241": "Green Woolen Bag (8 slots)",
    "4245": "Small Silk Pack (10 slots)",
    "5764": "Green Silk Pack (12 slots in Forever)",
    "10050": "Mageweave Bag (12 slots)",
    "10051": "Red Mageweave Bag (14 slots in Forever)",
    "14046": "Runecloth Bag (14 slots)",
    "4500": "Traveler's Backpack (16 slots)",
    "253664": "Linen Reagent Bag",
    "253667": "Woolen Reagent Bag",
    "277715": "Light Leather Reagent Bag",
    "2589": "Linen Cloth",
    "2592": "Wool Cloth",
    "4306": "Silk Cloth",
    "4338": "Mageweave Cloth",
    "2770": "Copper Ore",
    "2840": "Copper Bar",
    "2835": "Rough Stone",
}


def fmt(copper: int) -> str:
    g, rem = divmod(copper, 10000)
    s, c = divmod(rem, 100)
    parts = []
    if g:
        parts.append(f"{g}g")
    if s or g:
        parts.append(f"{s}s")
    parts.append(f"{c}c")
    return " ".join(parts)


def main() -> int:
    parser = argparse.ArgumentParser(description="Inspect live realm AH prices from Auctionator.lua")
    parser.add_argument("--id", action="append", help="Specific item ID(s) to look up")
    args = parser.parse_args()

    cfg = load_config()
    wow_root = detect_wow_forever_root()
    account_dirs = find_account_dirs(wow_root)
    if cfg.get("account"):
        scoped = [d for d in account_dirs if d.name == cfg["account"]]
        if scoped:
            account_dirs = scoped
    auc_file = None
    for acc in account_dirs[:1]:
        cand = acc / "SavedVariables" / "Auctionator.lua"
        if cand.exists():
            auc_file = cand
            break

    if not auc_file:
        print("Auctionator.lua not found. Install Auctionator and run a Full Scan at the AH.", file=sys.stderr)
        return 0

    txt = auc_file.read_text(encoding="utf-8", errors="ignore")
    print(f"Auctionator.lua size: {auc_file.stat().st_size / 1024:.1f} KB")

    lookup = {i: f"Item #{i}" for i in args.id} if args.id else DEFAULT_ITEMS
    found = 0
    for iid, label in lookup.items():
        pat = r'\["' + re.escape(iid) + r'"\]\s*=\s*\{([^}]+)\}'
        m = re.search(pat, txt)
        if m:
            pm = re.search(r'\["m"\]\s*=\s*(\d+)', m.group(1))
            if pm:
                found += 1
                print(f"  {label:42s} (#{iid:>6s}): {fmt(int(pm.group(1)))}")

    if found == 0:
        print("No matching scanned prices yet (open AH in-game -> Auctionator -> Full Scan -> /reload).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
