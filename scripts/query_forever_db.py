#!/usr/bin/env python3
"""
Local, zero-hallucination query tool for WoW Forever 1.60.1 addon databases
installed on disk (auto-detected via config.local.json or common WoW paths):
  - ForeverDungeonJournal (dungeons, bosses, loot, quest chains, PvP rewards)
  - SkillUpForever        (all WoW Forever profession recipes & thresholds)
  - QuestieDB             (Forever quest/item/NPC overrides & data)
  - ForeverDB data files  (local/foreverdb/, from scripts/sync_foreverdb_data.py:
                           talents, class spells, builds, rotations, gear, loot)

Usage:
  python scripts/query_forever_db.py "Hammer of Orgrimmar"
  python scripts/query_forever_db.py "Ragefire Chasm" --max 20
  python scripts/query_forever_db.py "Shield Spike" --db recipes
  python scripts/query_forever_db.py "Improved Revenge" --db foreverdb
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from wow_config import detect_wow_forever_root

FOREVERDB_DATA = Path(__file__).resolve().parent.parent / "local" / "foreverdb" / "Data"


def build_db_groups(addons_root: Path, foreverdb_data: Path = FOREVERDB_DATA) -> dict[str, list[Path]]:
    return {
        "dungeons": [
            addons_root / "ForeverDungeonJournal" / "Data",
        ],
        "recipes": [
            addons_root / "SkillUpForever" / "Data",
            addons_root / "SkillUpForever" / "Core" / "Changes.lua",
        ],
        "quests": [
            addons_root / "QuestieDB" / "src" / "corrections" / "Forever",
            addons_root / "ForeverDungeonJournal" / "Data" / "QuestChains.lua",
            addons_root / "ForeverDungeonJournal" / "Data" / "QuestUpdates.lua",
        ],
        "foreverdb": [foreverdb_data],
    }


def iter_lua_files(db_groups: dict[str, list[Path]], db_choice: str) -> list[Path]:
    targets = db_groups.keys() if db_choice == "all" else [db_choice]
    files: list[Path] = []
    seen: set[Path] = set()
    for group in targets:
        for p in db_groups[group]:
            if p.is_file() and p not in seen:
                files.append(p)
                seen.add(p)
            elif p.is_dir():
                for f in sorted(p.rglob("*.lua")):
                    if f not in seen:
                        files.append(f)
                        seen.add(f)
    return files


def display_path(path: Path, addons_root: Path) -> str:
    for root, prefix in ((addons_root, None), (FOREVERDB_DATA.parent, Path("local") / "foreverdb")):
        try:
            rel = path.relative_to(root)
            return str(prefix / rel if prefix else rel)
        except ValueError:
            continue
    return str(path)


def main() -> int:
    parser = argparse.ArgumentParser(description="Search local WoW Forever 1.60.1 addon databases")
    parser.add_argument("query", help="Case-insensitive substring to search")
    parser.add_argument("--db", choices=["all", "dungeons", "recipes", "quests", "foreverdb"], default="all")
    parser.add_argument("--context", type=int, default=2, help="Context lines around each match")
    parser.add_argument("--max", type=int, default=15, help="Max matches to display")
    args = parser.parse_args()

    wow_root = detect_wow_forever_root()
    addons_root = wow_root / "Interface" / "AddOns" if wow_root else None
    if args.db != "foreverdb":
        if not wow_root:
            print("WoW Forever path not found. Run: python scripts/setup.py", file=sys.stderr)
            return 1
        if not addons_root.exists():
            print(f"AddOns folder not found: {addons_root}", file=sys.stderr)
            return 1
    if addons_root is None:
        addons_root = Path("__no_wow_install__")

    files = iter_lua_files(build_db_groups(addons_root), args.db)
    if not files:
        print(
            "No optional Forever DB addons (ForeverDungeonJournal, SkillUpForever, QuestieDB) found installed,\n"
            "and no ForeverDB data in local/foreverdb/ (run: python scripts/sync_foreverdb_data.py).\n"
            "See addon/RECOMMENDED-ADDONS.md to unlock instant local DB verification.",
            file=sys.stderr,
        )
        return 0

    needle = args.query.lower()
    shown = 0
    for path in files:
        try:
            lines = path.read_text(encoding="utf-8", errors="ignore").splitlines()
        except Exception:
            continue
        for i, line in enumerate(lines):
            if needle in line.lower():
                rel = display_path(path, addons_root)
                print(f"=== {rel}:{i + 1} ===")
                start = max(0, i - args.context)
                end = min(len(lines), i + args.context + 1)
                for j in range(start, end):
                    marker = ">" if j == i else " "
                    print(f" {marker} {j + 1:6d}: {lines[j][:160]}")
                shown += 1
                if shown >= args.max:
                    print(f"\n[Stopped at --max {args.max} matches]")
                    return 0

    if shown == 0:
        print(f"No local Forever DB matches for: {args.query!r} (db={args.db})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
