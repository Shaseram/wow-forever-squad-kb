<img src="assets/icon.svg" width="64" height="64" alt="">

# WoW Forever (`1.60.1`) — Squad Knowledge Base & Local AddOn Sync

A neutral knowledge base, live patch/sim tracker, and standard Blizzard-API local character & opt-in Party/Raid sync kit for **World of Warcraft: Forever (`1.60.1` / `## Interface: 16001`)**.

> **Safety & Policy Note:** Uses only standard WoW UI AddOn APIs and local `SavedVariables` file reads (no process-memory reading, no DLL injection, no input automation, no binary modification). Squad networking is **disabled by default** until you explicitly opt in with `/squadsync on`, sends at most one bounded `<=240`-byte packet to `PARTY`/`RAID` only (zero Guild spam, zero offline Whispers), and never transmits gold, bank, bags, or chat.

Designed so every friend in your group can point their AI coding assistant (T3 Code, Claude Code, Cursor, Codex, etc.) at this repo and ask accurate, **zero-Classic-1.12-hallucination** questions grounded in:
1. Their own live character (`local/character.md`)
2. Their whole friend squad's live levels, classes, professions & Camping buffs (`roster/squad.md`)
3. Their own installed WoW Forever `1.60.1` client addon databases
4. Official Blizzard hotfixes, Blue Posts, and live SixtySim Phase 1 rankings (all 35 specs)

---

## Quick Start (2 Minutes per Friend)

### Prerequisites
- **Python 3.10+** (zero `pip install` needed — 100% Python standard library)
- **World of Warcraft: Forever (`_forever_`)** installed
- *(Optional, strongly recommended free CurseForge addons)*: see [addon/RECOMMENDED-ADDONS.md](addon/RECOMMENDED-ADDONS.md)

### Setup
```bash
# 1. Run the one-time setup wizard (auto-detects WoW Forever, picks your character, installs ForeverSquadSync)
python scripts/setup.py

# 2. Pull the latest official Blizzard hotfixes, Blue Posts, and SixtySim Phase 1 meta
python scripts/sync_hotfixes.py
python scripts/sync_sixtysim.py

# 3. (Optional) Download ForeverDB's data files for offline talent/spell/gear lookups (no in-game addon)
python scripts/sync_foreverdb_data.py
```

### In-Game Squad Setup (Opt-In, Party/Raid Only — Super Simple)
1. Enable **`ForeverSquadSync`** in your WoW AddOns menu and enter the world.
   - **By default, it runs 100% offline locally** (exports your own stats, gear, talents, professions, and quests to `SavedVariables` with zero addon network traffic).
   - Since v2.3 it also records, locally only: currencies (e.g. Merchant's Favor), reputations, active buffs, rested XP, map position, completed quest IDs, combat ratings, gear durability and item stats, macros, action bars, PvP rank, and `/played` totals (type `/played` once). Opening a profession window records its recipes; opening a trainer records its services. None of this is ever sent to other players.
2. **To see & stay synced with your friends automatically (one-time in-game):**
   ```text
   /squadsync on
   ```
   *(Optional: `/squadsync tag mygroup` to filter only your squad; `/squadsync status` to list synced squadmates in chat; `/squadsync` (or `/fss`) to force an immediate Party/Raid refresh while grouped.)*
3. **After playing (anytime before asking your AI agent):**
   - Type `/reload` in-game (flushes your character, bags/bank, AH scan, and squadmates to disk).
   - Run `python scripts/sync_character.py` (~60 ms) → updates **`local/character.md`** (your full character) and **`roster/squad.md`** (everyone in your squad's level, class, spec, professions & Camping buffs!).

---

## Repository Structure

| Path | Purpose |
| :--- | :--- |
| [AGENTS.md](AGENTS.md) | Neutral anti-hallucination constitution & squad onboarding rules read automatically by any AI agent |
| [addon/ForeverSquadSync/](addon/ForeverSquadSync/) | Essential read-only WoW Forever addon (`## Interface: 16001`, v2.3.0) + opt-in Party/Raid squad sync |
| [addon/RECOMMENDED-ADDONS.md](addon/RECOMMENDED-ADDONS.md) | Curated list of essential, recommended, and optional CurseForge addons |
| [docs/core/wow-forever-fundamentals.md](docs/core/wow-forever-fundamentals.md) | Universal WoW Forever `1.60.1` mechanics, races, dungeons, bags & Camping |
| [docs/core/horde-leveling-roadmap.md](docs/core/horde-leveling-roadmap.md) | Verified class-agnostic Horde 13–40 zone & dungeon roadmap |
| [docs/core/camping-and-sleeping-bag.md](docs/core/camping-and-sleeping-bag.md) | Full Camping buff matrix & Horde Cozy Sleeping Bag `/way` route |
| [docs/core/sources-and-patch-tracker.md](docs/core/sources-and-patch-tracker.md) | Authoritative WoW Forever sources & update playbook |
| [docs/dungeons/horde-leveling-dungeon-loot.md](docs/dungeons/horde-leveling-dungeon-loot.md) | Horde leveling dungeon order, bosses & loot priority |
| [docs/classes/](docs/classes/README.md) | Class guide index & template — currently includes **Warrior** ([`warrior/`](docs/classes/warrior/)) and **Mage** ([`mage/`](docs/classes/mage/)); add any class here! |
| [docs/patches/](docs/patches/) | Auto-synced official Blizzard hotfixes, Blue Posts & SixtySim Phase 1 meta (all 35 specs) |
| [scripts/setup.py](scripts/setup.py) | Interactive one-command setup wizard (Windows & macOS) |
| [scripts/sync_character.py](scripts/sync_character.py) | Syncs `local/character.md` (gitignored) & `roster/squad.md` |
| [scripts/sync_hotfixes.py](scripts/sync_hotfixes.py) | Pulls official Blizzard rolling hotfixes + official Forum Blue Posts JSON |
| [scripts/sync_sixtysim.py](scripts/sync_sixtysim.py) | Pulls live Phase 1 DPS/Tank/Race sims from `sixtysim.com` |
| [scripts/query_forever_db.py](scripts/query_forever_db.py) | Instant local search across installed `ForeverDungeonJournal`, `SkillUpForever` & `QuestieDB`, plus ForeverDB data in `local/foreverdb/` (`--db foreverdb`) |
| [scripts/sync_foreverdb_data.py](scripts/sync_foreverdb_data.py) | Downloads ForeverDB's addon data files (SHA-256 verified) into `local/foreverdb/` without installing the addon |
| [scripts/check_ah_prices.py](scripts/check_ah_prices.py) | Reads live realm Auction House prices from local `Auctionator.lua` (v8 CBOR) |
| [scripts/analyze_ah_opportunities.py](scripts/analyze_ah_opportunities.py) | Cross-references live `Auctionator.lua` prices with `SkillUpForever` recipes for smelting/crafting opportunities |
