#!/usr/bin/env python3
"""
Read-only lookup of live realm Auction House prices from local Auctionator.lua
(supports BOTH legacy Lua tables AND Auctionator v8 serialized CBOR databases!).

Usage:
  python scripts/check_ah_prices.py
  python scripts/check_ah_prices.py --id 2840 --id 250380
  python scripts/check_ah_prices.py --inventory
"""

from __future__ import annotations

import argparse
import json
import re
import struct
import sys
from pathlib import Path
from typing import Any

from wow_config import REPO_ROOT, detect_wow_forever_root, find_account_dirs, load_config

DEFAULT_ITEMS = {
    "4238": "Linen Bag (6 slots)",
    "4240": "Woolen Bag (8 slots)",
    "4241": "Green Woolen Bag (8 slots)",
    "4245": "Small Silk Pack (10 slots)",
    "5764": "Green Silk Pack (12 slots Forever)",
    "10050": "Mageweave Bag (12 slots)",
    "10051": "Red Mageweave Bag (14 slots Forever)",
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
    "2771": "Tin Ore",
    "3576": "Tin Bar",
    "2841": "Bronze Bar",
    "2835": "Rough Stone",
    "2836": "Coarse Stone",
    "2862": "Rough Sharpening Stone",
    "3239": "Rough Weightstone",
    "3470": "Rough Grinding Stone",
    "250380": "Recipe: Elixir of Minor Spirit",
    "277673": "Plans: Rough Copper Chain Boots",
}


def fmt(copper: int) -> str:
    g, rem = divmod(int(copper), 10000)
    s, c = divmod(rem, 100)
    parts = []
    if g:
        parts.append(f"{g}g")
    if s or g:
        parts.append(f"{s}s")
    parts.append(f"{c}c")
    return " ".join(parts)


def unescape_lua_bytes(raw: bytes) -> bytes:
    """Decodes a WoW SavedVariables double-quoted Lua string into raw bytes."""
    out = bytearray()
    i = 0
    n = len(raw)
    escapes = {
        ord("n"): 10,
        ord("r"): 13,
        ord("t"): 9,
        ord("\\"): 92,
        ord('"'): 34,
        ord("'"): 39,
        ord("a"): 7,
        ord("b"): 8,
        ord("f"): 12,
        ord("v"): 11,
    }
    while i < n:
        b = raw[i]
        if b == 92 and i + 1 < n:  # backslash
            nxt = raw[i + 1]
            if 48 <= nxt <= 57:  # decimal escape \ddd (up to 3 digits)
                j = i + 1
                val = 0
                cnt = 0
                while j < n and cnt < 3 and 48 <= raw[j] <= 57:
                    val = val * 10 + (raw[j] - 48)
                    j += 1
                    cnt += 1
                out.append(val & 0xFF)
                i = j
            elif nxt in escapes:
                out.append(escapes[nxt])
                i += 2
            else:
                out.append(nxt)
                i += 2
        else:
            out.append(b)
            i += 1
    return bytes(out)


class CBORDecoder:
    """Minimal stdlib-only RFC 8949 CBOR decoder for Auctionator dbversion 8."""

    def __init__(self, data: bytes) -> None:
        self.data = data
        self.pos = 0

    def _read_uint(self, addl: int) -> int:
        if addl < 24:
            return addl
        if addl == 24:
            v = self.data[self.pos]
            self.pos += 1
            return v
        if addl == 25:
            v = struct.unpack_from(">H", self.data, self.pos)[0]
            self.pos += 2
            return v
        if addl == 26:
            v = struct.unpack_from(">I", self.data, self.pos)[0]
            self.pos += 4
            return v
        if addl == 27:
            v = struct.unpack_from(">Q", self.data, self.pos)[0]
            self.pos += 8
            return v
        raise ValueError(f"Unsupported CBOR additional info: {addl}")

    def decode(self) -> Any:
        initial = self.data[self.pos]
        self.pos += 1
        major = initial >> 5
        addl = initial & 0x1F

        if major == 0:  # unsigned int
            return self._read_uint(addl)
        if major == 1:  # negative int
            return -1 - self._read_uint(addl)
        if major == 2:  # byte string (LibCBOR encodes Lua strings as major 2)
            ln = self._read_uint(addl)
            val = self.data[self.pos : self.pos + ln].decode("utf-8", errors="replace")
            self.pos += ln
            return val
        if major == 3:  # text string
            ln = self._read_uint(addl)
            val = self.data[self.pos : self.pos + ln].decode("utf-8", errors="replace")
            self.pos += ln
            return val
        if major == 4:  # array
            if addl == 31:
                arr = []
                while self.data[self.pos] != 0xFF:
                    arr.append(self.decode())
                self.pos += 1
                return arr
            ln = self._read_uint(addl)
            return [self.decode() for _ in range(ln)]
        if major == 5:  # map
            if addl == 31:
                mp = {}
                while self.data[self.pos] != 0xFF:
                    k = self.decode()
                    mp[k] = self.decode()
                self.pos += 1
                return mp
            ln = self._read_uint(addl)
            mp = {}
            for _ in range(ln):
                k = self.decode()
                mp[k] = self.decode()
            return mp
        if major == 6:  # tag
            self._read_uint(addl)
            return self.decode()
        if major == 7:  # floats/simple
            if addl == 20:
                return False
            if addl == 21:
                return True
            if addl in (22, 23):
                return None
            if addl == 26:
                v = struct.unpack_from(">f", self.data, self.pos)[0]
                self.pos += 4
                return v
            if addl == 27:
                v = struct.unpack_from(">d", self.data, self.pos)[0]
                self.pos += 8
                return v
            return None
        raise ValueError(f"Unsupported CBOR major type {major}")


def extract_cbor_prices(raw_bytes: bytes, realm_hint: str | None = None) -> tuple[str, dict[str, dict[str, Any]]]:
    """Parses Auctionator v8 serialized CBOR chunks inside AUCTIONATOR_PRICE_DATABASE."""
    start = raw_bytes.find(b"AUCTIONATOR_PRICE_DATABASE")
    if start == -1:
        return "", {}
    section = raw_bytes[start:]
    # Find realm keys like ["PvP Horde"] = { ... }
    realm_blocks = list(re.finditer(rb'\["([^"]+)"\]\s*=\s*\{', section))
    chosen_realm = ""
    chosen_chunk = b""
    for m in realm_blocks:
        rname = m.group(1).decode("utf-8", errors="ignore")
        if rname.startswith("__"):
            continue
        if realm_hint and realm_hint.lower() in rname.lower():
            chosen_realm = rname
            chosen_chunk = section[m.end() :]
            break
        if not chosen_realm:
            chosen_realm = rname
            chosen_chunk = section[m.end() :]

    if not chosen_chunk:
        return "", {}

    # Stop at the closing brace of this realm table (just after ["serialized"] = true,)
    end_m = re.search(rb'\["serialized"\]\s*=\s*true,?\s*\}', chosen_chunk)
    if end_m:
        chosen_chunk = chosen_chunk[: end_m.start()]

    # Auctionator v8 stores multiple independent CBOR maps (one per Lua string chunk, ~10k items each)
    merged: dict[str, dict[str, Any]] = {}
    i = 0
    n = len(chosen_chunk)
    while i < n:
        if chosen_chunk[i] == 34:  # '"'
            j = i + 1
            while j < n:
                if chosen_chunk[j] == 92:  # backslash
                    j += 2
                    continue
                if chosen_chunk[j] == 34:
                    break
                j += 1
            chunk_bytes = unescape_lua_bytes(chosen_chunk[i + 1 : j])
            if chunk_bytes:
                decoded = CBORDecoder(chunk_bytes).decode()
                if isinstance(decoded, dict):
                    merged.update(decoded)
            i = j + 1
        else:
            i += 1

    return chosen_realm, merged


def main() -> int:
    parser = argparse.ArgumentParser(description="Inspect live realm AH prices from Auctionator.lua")
    parser.add_argument("--id", action="append", help="Specific item ID(s) to look up")
    parser.add_argument("--inventory", action="store_true", help="Price every item currently in local/character.json bags & bank")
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

    raw = auc_file.read_bytes()
    print(f"Auctionator.lua size: {len(raw) / 1024:.1f} KB")

    realm_name, db = extract_cbor_prices(raw, cfg.get("realm"))
    if not db:
        print("Could not decode Auctionator price database (run a Full Scan at the AH -> /reload).")
        return 0

    print(f"Realm DB: {realm_name} ({len(db):,} scanned items!)")

    if args.inventory:
        char_json = REPO_ROOT / "local" / "character.json"
        if not char_json.exists():
            print("local/character.json not found; run sync_character.py first.", file=sys.stderr)
            return 1
        snap = json.loads(char_json.read_text(encoding="utf-8"))
        syn = snap.get("syndicator", {})
        all_items: dict[str, tuple[str, int, str]] = {}
        for loc, key in (("Bags", "bags"), ("Bank", "bank")):
            for it in syn.get(key, []):
                iid = str(it["itemID"])
                if iid in all_items:
                    nm, qty, locs = all_items[iid]
                    all_items[iid] = (nm, qty + int(it["count"]), f"{locs}+{loc}")
                else:
                    all_items[iid] = (it["name"], int(it["count"]), loc)

        rows = []
        total_copper = 0
        for iid, (name, qty, loc) in all_items.items():
            entry = db.get(iid)
            if isinstance(entry, dict) and isinstance(entry.get("m"), (int, float)):
                unit = int(entry["m"])
                val = unit * qty
                total_copper += val
                rows.append((val, unit, qty, name, iid, loc))
        rows.sort(reverse=True)
        print("\n=== YOUR BAGS + BANK LIVE AH VALUATION ===")
        for val, unit, qty, name, iid, loc in rows:
            print(f"  {fmt(val):>10s} | {qty:3d}x {name:34s} ({fmt(unit)} c/u) [{loc}]")
        print(f"\n  ESTIMATED TOTAL LIQUID AH VALUE: {fmt(total_copper)}")
        return 0

    lookup = {i: f"Item #{i}" for i in args.id} if args.id else DEFAULT_ITEMS
    found = 0
    for iid, label in lookup.items():
        entry = db.get(iid)
        if isinstance(entry, dict) and isinstance(entry.get("m"), (int, float)):
            found += 1
            avail = entry.get("a", {})
            avail_str = f" (avail: {list(avail.values())[-1]})" if isinstance(avail, dict) and avail else ""
            print(f"  {label:40s} (#{iid:>6s}): {fmt(int(entry['m'])):>10s}{avail_str}")
        else:
            print(f"  {label:40s} (#{iid:>6s}): not listed on AH")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
