#!/usr/bin/env python3
"""Shared local configuration & WoW Forever auto-detection (zero hardcoded user paths)."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
CONFIG_FILE = REPO_ROOT / "config.local.json"

COMMON_WOW_PATHS = [
    Path(r"C:\Program Files (x86)\World of Warcraft\_forever_"),
    Path(r"C:\Program Files\World of Warcraft\_forever_"),
    Path(r"C:\World of Warcraft\_forever_"),
    Path(r"D:\World of Warcraft\_forever_"),
    Path(r"D:\Games\World of Warcraft\_forever_"),
    Path(r"E:\World of Warcraft\_forever_"),
    Path("/Applications/World of Warcraft/_forever_"),
    Path.home() / "Applications" / "World of Warcraft" / "_forever_",
    Path("/Users/Shared/World of Warcraft/_forever_"),
    Path.home() / "Games" / "World of Warcraft" / "_forever_",
]


def detect_wow_forever_root() -> Path | None:
    env_root = os.environ.get("WOW_FOREVER_ROOT")
    if env_root and Path(env_root).exists():
        return Path(env_root)
    if CONFIG_FILE.exists():
        try:
            cfg = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            p = cfg.get("wowForeverPath")
            if p and Path(p).exists():
                return Path(p)
        except Exception:
            pass
    for candidate in COMMON_WOW_PATHS:
        if candidate.exists():
            return candidate
    return None


def load_config() -> dict[str, Any]:
    cfg: dict[str, Any] = {}
    if CONFIG_FILE.exists():
        try:
            data = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                cfg.update(data)
        except Exception:
            pass

    if os.environ.get("WOW_FOREVER_ROOT"):
        cfg["wowForeverPath"] = os.environ["WOW_FOREVER_ROOT"]
    elif not cfg.get("wowForeverPath"):
        detected = detect_wow_forever_root()
        if detected:
            cfg["wowForeverPath"] = str(detected)

    if os.environ.get("WOW_CHARACTER"):
        cfg["character"] = os.environ["WOW_CHARACTER"]
    if os.environ.get("WOW_REALM"):
        cfg["realm"] = os.environ["WOW_REALM"]

    return cfg


def save_config(cfg: dict[str, Any]) -> None:
    CONFIG_FILE.write_text(json.dumps(cfg, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def find_account_dirs(wow_root: Path | None) -> list[Path]:
    if not wow_root:
        return []
    acc_root = wow_root / "WTF" / "Account"
    if not acc_root.exists():
        return []
    return [p for p in sorted(acc_root.iterdir()) if p.is_dir() and p.name != "SavedVariables"]


def is_valid_wow_forever_root(path: Path | None) -> bool:
    if not path or not path.exists() or not path.is_dir():
        return False
    return (path / "WTF").is_dir() or (path / "Interface").is_dir() or path.name.lower() == "_forever_"


def discover_characters(wow_root: Path | None) -> list[dict[str, str]]:
    """Discovers characters from WTF folder structure (account/realm/char dirs)."""
    found: list[dict[str, str]] = []
    seen: set[tuple[str, str, str]] = set()
    for acc in find_account_dirs(wow_root):
        for realm_dir in sorted(acc.iterdir()):
            if not realm_dir.is_dir() or realm_dir.name == "SavedVariables":
                continue
            for char_dir in sorted(realm_dir.iterdir()):
                if not char_dir.is_dir():
                    continue
                name = char_dir.name.replace("-", " ")
                key = (acc.name.lower(), name.lower(), realm_dir.name.lower())
                if key not in seen:
                    seen.add(key)
                    found.append(
                        {
                            "account": acc.name,
                            "character": name,
                            "realmFolder": realm_dir.name,
                            "path": str(char_dir),
                        }
                    )
    return found
