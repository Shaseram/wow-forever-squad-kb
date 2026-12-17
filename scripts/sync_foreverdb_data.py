#!/usr/bin/env python3
"""
Download the ForeverDB addon *data files* (not the addon itself) into
local/foreverdb/Data/ so they can be queried offline.

Nothing is installed into the WoW AddOns folder: the in-game ForeverDB UI stays
off, we only keep its Forever-client-derived data tables on disk.

Source: https://foreverdb.net/downloads/addon-manifest.json (lists every data
file with its SHA-256). The data is GPL-3.0 with an attribution term
(ForeverDB.net); it is stored under local/ (gitignored) and never committed.

Usage:
  python scripts/sync_foreverdb_data.py            # download new/changed files
  python scripts/sync_foreverdb_data.py --only Talents Spells
  python scripts/sync_foreverdb_data.py --list     # show manifest, download nothing
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import urllib.request
from pathlib import Path
from typing import Callable

SITE = "https://foreverdb.net/"
MANIFEST_URL = SITE + "downloads/addon-manifest.json"
USER_AGENT = "wow-forever-squad-kb/1.0 (local data sync)"
MAX_FILE_BYTES = 8 * 1024 * 1024
TIMEOUT_S = 60

# Manifest content is remote data: only accept plain Data/<Name>.lua paths and
# URLs under downloads/addon-data/ so a bad manifest can't write elsewhere.
PATH_RE = re.compile(r"^Data/[A-Za-z0-9_]+\.lua$")
URL_RE = re.compile(r"^downloads/addon-data/[A-Za-z0-9_]+\.lua(\?v=[0-9a-f]+)?$")
SHA_RE = re.compile(r"^[0-9a-f]{64}$")

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DEST = REPO_ROOT / "local" / "foreverdb"

Fetcher = Callable[[str], bytes]


def http_get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=TIMEOUT_S) as resp:
        data = resp.read(MAX_FILE_BYTES + 1)
    if len(data) > MAX_FILE_BYTES:
        raise ValueError(f"response larger than {MAX_FILE_BYTES} bytes: {url}")
    return data


def validate_entry(entry: dict) -> tuple[str, str, str, int]:
    """Return (path, url, sha256, bytes) or raise ValueError for unsafe entries."""
    path = str(entry.get("path", ""))
    url = str(entry.get("url", ""))
    sha = str(entry.get("sha256", "")).lower()
    size = entry.get("bytes")
    if not PATH_RE.match(path):
        raise ValueError(f"unsafe path in manifest: {path!r}")
    if not URL_RE.match(url):
        raise ValueError(f"unexpected url in manifest: {url!r}")
    if not SHA_RE.match(sha):
        raise ValueError(f"bad sha256 for {path}")
    if not isinstance(size, int) or size < 0 or size > MAX_FILE_BYTES:
        raise ValueError(f"bad size for {path}: {size!r}")
    return path, url, sha, size


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def sync(manifest: dict, fetch: Fetcher, dest: Path, only: set[str] | None = None) -> dict[str, list[str]]:
    """Download files whose local SHA-256 differs. Returns {'updated','unchanged','failed'}."""
    result: dict[str, list[str]] = {"updated": [], "unchanged": [], "failed": []}
    files = (manifest.get("data") or {}).get("files") or []
    for entry in files:
        try:
            path, url, sha, _ = validate_entry(entry)
        except ValueError as exc:
            result["failed"].append(f"{entry.get('path')!r}: {exc}")
            continue
        name = Path(path).stem
        if only and name.lower() not in only:
            continue
        target = dest / path
        if target.is_file() and sha256_file(target) == sha:
            result["unchanged"].append(path)
            continue
        try:
            body = fetch(SITE + url)
        except Exception as exc:  # network errors are reported, not fatal
            result["failed"].append(f"{path}: {exc}")
            continue
        if hashlib.sha256(body).hexdigest() != sha:
            result["failed"].append(f"{path}: sha256 mismatch, not saved")
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        tmp = target.with_suffix(".lua.part")
        tmp.write_bytes(body)
        tmp.replace(target)
        result["updated"].append(path)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync ForeverDB addon data files into local/foreverdb/")
    parser.add_argument("--only", nargs="+", metavar="NAME", help="Only these files, e.g. Talents Spells")
    parser.add_argument("--list", action="store_true", help="List manifest files and exit")
    parser.add_argument("--dest", type=Path, default=DEFAULT_DEST, help=argparse.SUPPRESS)
    args = parser.parse_args()

    try:
        manifest = json.loads(http_get(MANIFEST_URL).decode("utf-8"))
    except Exception as exc:
        print(f"Could not fetch ForeverDB manifest: {exc}", file=sys.stderr)
        return 1

    data = manifest.get("data") or {}
    version = str(data.get("version", "unknown"))
    if args.list:
        print(f"ForeverDB data version {version}")
        for entry in data.get("files") or []:
            print(f"  {entry.get('path')}  {int(entry.get('bytes', 0)) // 1024} KB")
        return 0

    only = {n.lower() for n in args.only} if args.only else None
    result = sync(manifest, http_get, args.dest, only)

    args.dest.mkdir(parents=True, exist_ok=True)
    (args.dest / "manifest.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8")
    (args.dest / "VERSION.txt").write_text(
        f"ForeverDB data {version}\nSource: {MANIFEST_URL}\nLicense: GPL-3.0 with attribution (ForeverDB.net)\n",
        encoding="utf-8",
    )

    print(f"ForeverDB data {version}: {len(result['updated'])} updated, "
          f"{len(result['unchanged'])} unchanged, {len(result['failed'])} failed")
    for line in result["failed"]:
        print(f"  FAILED {line}", file=sys.stderr)
    return 1 if result["failed"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
