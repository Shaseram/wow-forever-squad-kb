#!/usr/bin/env python3
"""
Fetches official Blizzard WoW: Forever hotfix & patch articles directly from
worldofwarcraft.blizzard.com and saves clean Markdown snapshots into docs/patches/.

Usage:
  python scripts/sync_hotfixes.py
  python scripts/sync_hotfixes.py --url https://worldofwarcraft.blizzard.com/en-us/news/24315281
"""

from __future__ import annotations

import argparse
import html
import json
import re
import sys
import urllib.parse
import urllib.request
from datetime import datetime
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
PATCHES_DIR = REPO_ROOT / "docs" / "patches"
SOURCES_FILE = PATCHES_DIR / "tracked_urls.json"

DEFAULT_URLS = [
    "https://worldofwarcraft.blizzard.com/en-us/news/24315281/wow-forever-hotfixes-december-11-2026",
]

NEWS_INDEX_URL = "https://worldofwarcraft.blizzard.com/en-us/news"
BLUE_TRACKER_JSON_URL = "https://us.forums.blizzard.com/en/wow/groups/blizzard-tracker/posts.json"
BLUE_POSTS_MD = PATCHES_DIR / "blue-posts-latest.md"

WATCH_KEYWORDS = [
    "warrior",
    "protection",
    "arms",
    "fury",
    "shield",
    "revenge",
    "sunder",
    "thunder clap",
    "victory rush",
    "orc",
    "blood fury",
    "blacksmithing",
    "mining",
    "ragefire",
    "wailing caverns",
    "shadowfang",
    "scarlet",
    "alcaz",
]


ALLOWED_HOSTS = {"worldofwarcraft.blizzard.com", "us.forums.blizzard.com"}


def validate_blizzard_url(url: str) -> str:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https" or parsed.netloc.lower() not in ALLOWED_HOSTS:
        raise ValueError(f"Refused non-Blizzard URL: {url}")
    return url


def fetch_html(url: str) -> str:
    validate_blizzard_url(url)
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
            "Accept-Language": "en-US,en;q=0.9",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        validate_blizzard_url(resp.geturl())
        return resp.read().decode("utf-8", errors="ignore")


def discover_forever_news_urls() -> list[str]:
    try:
        raw = fetch_html(NEWS_INDEX_URL)
    except Exception:
        return []
    matches = set(re.findall(r'https://worldofwarcraft\.blizzard\.com/en-us/news/\d+/[^"\'\s<>]*forever[^"\'\s<>]*', raw, re.I))
    rel = set(re.findall(r'/en-us/news/\d+/[^"\'\s<>]*forever[^"\'\s<>]*', raw, re.I))
    for r in rel:
        matches.add("https://worldofwarcraft.blizzard.com" + r)
    return sorted(matches, reverse=True)


def extract_article_markdown(raw_html: str, url: str) -> tuple[str, str, list[str]]:
    # Title from dataLayer or <title>
    title_m = re.search(r'"title":"([^"]+)"', raw_html)
    if not title_m:
        title_m = re.search(r"<title>(.*?)</title>", raw_html, re.S | re.I)
    title = html.unescape(title_m.group(1)).strip() if title_m else url

    pub_m = re.search(r'"publishDate":"([^"]+)"', raw_html)
    pub_date = pub_m.group(1) if pub_m else "unknown"

    # Narrow to main article body when present
    body = raw_html
    m_body = re.search(r'<div[^>]+class="[^"]*(?:detail|Blog-content|ArticleContent)[^"]*"[^>]*>(.*?)</div>\s*</(?:article|section|div)>', raw_html, re.S | re.I)
    if m_body:
        body = m_body.group(1)

    # Strip scripts & styles
    body = re.sub(r"<script[^>]*>.*?</script>", "", body, flags=re.S | re.I)
    body = re.sub(r"<style[^>]*>.*?</style>", "", body, flags=re.S | re.I)

    # Preserve headings and list items as Markdown
    body = re.sub(r"<h1[^>]*>(.*?)</h1>", lambda m: f"\n# {strip_tags(m.group(1))}\n", body, flags=re.S | re.I)
    body = re.sub(r"<h2[^>]*>(.*?)</h2>", lambda m: f"\n## {strip_tags(m.group(1))}\n", body, flags=re.S | re.I)
    body = re.sub(r"<h3[^>]*>(.*?)</h3>", lambda m: f"\n### {strip_tags(m.group(1))}\n", body, flags=re.S | re.I)
    body = re.sub(r"<h4[^>]*>(.*?)</h4>", lambda m: f"\n#### {strip_tags(m.group(1))}\n", body, flags=re.S | re.I)
    body = re.sub(r"<li[^>]*>(.*?)</li>", lambda m: f"- {strip_tags(m.group(1))}\n", body, flags=re.S | re.I)
    body = re.sub(r"<p[^>]*>(.*?)</p>", lambda m: f"\n{strip_tags(m.group(1))}\n", body, flags=re.S | re.I)
    body = re.sub(r"<br\s*/?>", "\n", body, flags=re.I)

    text = strip_tags(body)
    lines = [ln.strip() for ln in text.splitlines()]

    # Trim header/footer boilerplate around "Hotfixes" or title
    cleaned: list[str] = []
    started = False
    for ln in lines:
        if not ln:
            if started and cleaned and cleaned[-1] != "":
                cleaned.append("")
            continue
        if not started:
            if ln.startswith("#") and ("Hotfix" in ln or "Forever" in ln or "Patch" in ln):
                started = True
            elif "Here you will find a list of hotfixes" in ln or ln == "Hotfixes":
                started = True
            else:
                continue
        if ln in {"Share", "Tweet", "Comments", "Next Article", "Previous Article"}:
            if ln in {"Comments", "Next Article", "Previous Article"}:
                break
            continue
        if "Blizzard Entertainment, Inc." in ln or "All trademarks referenced herein" in ln:
            break
        cleaned.append(ln)

    if not cleaned:
        cleaned = [ln for ln in lines if len(ln) > 2][:200]

    md_body = "\n".join(cleaned).strip()

    # Scan for Warrior / Profession / Dungeon relevance
    hits: list[str] = []
    for ln in cleaned:
        low = ln.lower()
        if any(kw in low for kw in WATCH_KEYWORDS):
            hits.append(ln)

    header = "\n".join(
        [
            f"# {title}",
            "",
            f"> **Official URL:** {url}  ",
            f"> **Publish Date:** `{pub_date}` | **Synced:** `{datetime.now().strftime('%Y-%m-%d %H:%M:%S')}`",
            "",
            "---",
            "",
        ]
    )
    return title, header + md_body + "\n", hits


def strip_tags(s: str) -> str:
    s = re.sub(r"<[^>]+>", " ", s)
    s = html.unescape(s)
    return re.sub(r"[ \t]+", " ", s).strip()


def load_tracked_urls() -> list[str]:
    if SOURCES_FILE.exists():
        try:
            data = json.loads(SOURCES_FILE.read_text(encoding="utf-8"))
            if isinstance(data, list) and data:
                return data
        except Exception:
            pass
    return list(DEFAULT_URLS)


def sync_blue_tracker_posts() -> int:
    """Pulls official Blizzard Blue Posts directly from Blizzard's Discourse JSON API (no 403)."""
    try:
        raw = fetch_html(BLUE_TRACKER_JSON_URL)
        data = json.loads(raw)
    except Exception as exc:
        print(f"[WARN] Could not fetch Blizzard Blue Tracker JSON: {exc}", file=sys.stderr)
        return 0

    posts = data.get("posts", [])
    forever_posts = [
        p
        for p in posts
        if p.get("category_id") == 347
        or "forever" in (p.get("topic_title") or "").lower()
    ]
    if not forever_posts:
        forever_posts = posts[:10]

    seen_topics: set[int] = set()
    lines = [
        "# Official Blizzard Blue Posts — WoW: Forever",
        "",
        f"> **Source:** `{BLUE_TRACKER_JSON_URL}` | **Synced:** `{datetime.now().strftime('%Y-%m-%d %H:%M:%S')}`",
        "",
    ]

    count = 0
    for p in forever_posts[:12]:
        tid = p.get("topic_id")
        title = p.get("topic_title") or f"Topic {tid}"
        author = p.get("name") or p.get("username") or "Blizzard"
        created = p.get("created_at", "")
        url = f"https://us.forums.blizzard.com/en/wow{p.get('url', '')}"
        lines.append(f"## {title}")
        lines.append(f"- **Author:** `{author}` | **Date:** `{created}` | **URL:** {url}")
        lines.append("")

        # Fetch full post text for unique WoW Forever topics (up to 4 latest topics)
        if tid and tid not in seen_topics and len(seen_topics) < 4:
            seen_topics.add(tid)
            try:
                topic_raw = fetch_html(f"https://us.forums.blizzard.com/en/wow/t/{tid}.json")
                topic_json = json.loads(topic_raw)
                t_posts = topic_json.get("post_stream", {}).get("posts", [])
                blue_entries = [tp for tp in t_posts if tp.get("staff") or tp.get("primary_group_name") == "community-manager" or tp.get("post_number") == p.get("post_number")]
                for bp in blue_entries[:4]:
                    cooked = bp.get("cooked", "")
                    cooked = re.sub(r"<li[^>]*>(.*?)</li>", lambda m: f"- {strip_tags(m.group(1))}\n", cooked, flags=re.S | re.I)
                    cooked = re.sub(r"<p[^>]*>(.*?)</p>", lambda m: f"{strip_tags(m.group(1))}\n\n", cooked, flags=re.S | re.I)
                    lines.append(f"### Post #{bp.get('post_number')} ({bp.get('username')}, `{bp.get('created_at', '')}`)")
                    lines.append(strip_tags(cooked))
                    lines.append("")
            except Exception:
                lines.append(p.get("excerpt", ""))
                lines.append("")
        else:
            lines.append(p.get("excerpt", ""))
            lines.append("")
        count += 1

    BLUE_POSTS_MD.write_text("\n".join(lines).strip() + "\n", encoding="utf-8")
    print(f"[OK] Official Blizzard Blue Posts -> {BLUE_POSTS_MD.name} ({count} posts synced)")
    return count


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync official Blizzard WoW: Forever hotfixes")
    parser.add_argument("--url", action="append", help="Add a specific Blizzard news URL to sync")
    args = parser.parse_args()

    PATCHES_DIR.mkdir(parents=True, exist_ok=True)
    urls = load_tracked_urls()

    if args.url:
        for u in args.url:
            # Normalize Spanish/localized URLs to en-us for consistent parsing if needed, keeping original if different
            norm = re.sub(r"worldofwarcraft\.blizzard\.com/[a-z]{2}-[a-z]{2}/news/", "worldofwarcraft.blizzard.com/en-us/news/", u)
            if norm not in urls:
                urls.insert(0, norm)

    # Auto-discover any newer WoW Forever news posts
    discovered = discover_forever_news_urls()
    for d in discovered:
        if d not in urls:
            urls.insert(0, d)

    SOURCES_FILE.write_text(json.dumps(urls, indent=2), encoding="utf-8")

    synced_files: list[tuple[str, str, int]] = []
    for idx, url in enumerate(urls[:5]):
        try:
            raw = fetch_html(url)
            title, md, hits = extract_article_markdown(raw, url)
            id_m = re.search(r"/news/(\d+)", url)
            art_id = id_m.group(1) if id_m else f"article-{idx}"
            out_file = PATCHES_DIR / f"blizzard-{art_id}.md"
            out_file.write_text(md, encoding="utf-8")
            if idx == 0:
                (PATCHES_DIR / "hotfixes-latest.md").write_text(md, encoding="utf-8")
            synced_files.append((title, str(out_file), len(hits)))
            print(f"[OK] {title} -> {out_file.name} (Warrior/Prof/Dungeon keyword hits: {len(hits)})")
            if hits:
                for h in hits[:8]:
                    print(f"     * {h[:120]}")
        except Exception as exc:
            print(f"[WARN] Failed to fetch {url}: {exc}", file=sys.stderr)

    blue_count = sync_blue_tracker_posts()
    return 0 if (synced_files or blue_count) else 1


if __name__ == "__main__":
    raise SystemExit(main())
