#!/usr/bin/env python3
"""
One-command setup wizard for any friend joining the WoW Forever Squad Knowledge Base.

What it does:
  1. Auto-detects your WoW Forever (_forever_) installation path (Windows/macOS).
  2. Discovers your local characters from WTF/Account/ and lets you pick your main.
  3. Writes your private gitignored config.local.json (never leaks account IDs or paths).
  4. Installs the read-only ForeverSquadSync addon into _forever_/Interface/AddOns/.
  5. Runs initial character + squad sync.

Usage:
  python scripts/setup.py
  python scripts/setup.py --character "MyChar" --realm "PvP" --yes
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

from wow_config import (
    CONFIG_FILE,
    REPO_ROOT,
    detect_wow_forever_root,
    discover_characters,
    is_valid_wow_forever_root,
    load_config,
    save_config,
)


def install_addon(wow_root: Path) -> Path:
    src = REPO_ROOT / "addon" / "ForeverSquadSync"
    dest = wow_root / "Interface" / "AddOns" / "ForeverSquadSync"
    if not src.exists():
        raise FileNotFoundError(f"Addon source missing: {src}")
    dest.mkdir(parents=True, exist_ok=True)
    for item in src.iterdir():
        if item.is_file():
            shutil.copy2(item, dest / item.name)
    return dest


def main() -> int:
    parser = argparse.ArgumentParser(description="Configure WoW Forever Squad KB on this machine")
    parser.add_argument("--wow-path", help="Path to World of Warcraft/_forever_ directory")
    parser.add_argument("--character", help="Main character name (e.g. Thrall)")
    parser.add_argument("--realm", help="Realm name (e.g. PvP or PvE)")
    parser.add_argument("--skip-addon", action="store_true", help="Do not copy ForeverSquadSync to AddOns")
    parser.add_argument("--yes", action="store_true", help="Non-interactive mode")
    args = parser.parse_args()

    cfg = load_config()

    # 1. WoW Forever path
    wow_root = Path(args.wow_path) if args.wow_path else detect_wow_forever_root()
    if not args.yes:
        default_str = str(wow_root) if wow_root else ""
        entered = input(f"WoW Forever (_forever_) path [{default_str}]: ").strip()
        if entered:
            wow_root = Path(entered)

    if not is_valid_wow_forever_root(wow_root):
        print("ERROR: Path does not look like a WoW Forever (_forever_) directory (missing WTF/Interface). Pass --wow-path.", file=sys.stderr)
        return 1

    # 2. Discover characters
    chars = discover_characters(wow_root)
    char_name = args.character or cfg.get("character", "")
    realm_name = args.realm or cfg.get("realm", "PvP")
    selected_account = cfg.get("account", "")
    selected_realm_folder = cfg.get("realmFolder", "")

    if not args.yes:
        if chars:
            print("\nDetected local characters:")
            for i, c in enumerate(chars, 1):
                print(f"  [{i}] {c['character']} (account: {c['account']}, realmFolder: {c['realmFolder']})")
            pick = input(f"Pick a number or type character name [{char_name}]: ").strip()
            if pick.isdigit() and 1 <= int(pick) <= len(chars):
                chosen = chars[int(pick) - 1]
                char_name = chosen["character"]
                selected_account = chosen["account"]
                selected_realm_folder = chosen["realmFolder"]
            elif pick:
                char_name = pick
        else:
            entered_c = input(f"Main character name [{char_name}]: ").strip()
            if entered_c:
                char_name = entered_c

        entered_r = input(f"Realm name [{realm_name}]: ").strip()
        if entered_r:
            realm_name = entered_r
    else:
        for c in chars:
            if c["character"].lower() == char_name.lower():
                selected_account = selected_account or c["account"]
                selected_realm_folder = selected_realm_folder or c["realmFolder"]
                break

    if not char_name:
        print("ERROR: Character name is required.", file=sys.stderr)
        return 1

    cfg["wowForeverPath"] = str(wow_root)
    cfg["character"] = char_name
    cfg["realm"] = realm_name
    if selected_account:
        cfg["account"] = selected_account
    if selected_realm_folder:
        cfg["realmFolder"] = selected_realm_folder
    save_config(cfg)
    print(f"[OK] Saved local config -> {CONFIG_FILE.name}")

    # 3. Install ForeverSquadSync addon
    if not args.skip_addon:
        dest = install_addon(wow_root)
        print(f"[OK] Installed ForeverSquadSync -> {dest}")
        print("     Local character export works offline immediately (zero network traffic by default).")
        print("     Optional Party/Raid squad sync: run `/squadsync on` in-game.")

    # 4. Run initial character sync and propagate status
    sync_script = REPO_ROOT / "scripts" / "sync_character.py"
    if sync_script.exists():
        res = subprocess.run([sys.executable, str(sync_script)], check=False)
        if res.returncode != 0:
            print("[WARN] Initial sync did not find SavedVariables yet. Log in, run /reload, then run sync_character.py.", file=sys.stderr)
            return res.returncode

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
