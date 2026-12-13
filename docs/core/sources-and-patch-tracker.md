# Authoritative Sources & Patch Update Playbook (WoW Forever)

This repository is designed to stay **accurate across WoW Forever patches, buffs, and nerfs**. Never rely on generic Vanilla 1.12 memory when WoW Forever (`1.60.1+`) has custom itemization, talents, racials, and dungeons.

---

## 1. Authoritative Data Sources (Verify Here First)

| Category | Source | What to Check |
| :--- | :--- | :--- |
| **Live Client Database** | [WCLBox WoW Forever DB](https://wowforever.wclbox.com/) | Exact 1.60.1 item stats, spell tooltips, talent trees, quest rewards, dungeon loot |
| **Interactive Tools & Maps** | [WOWF.IO](https://wowf.io/) | Talent calculator, dungeon loot tables, interactive guides |
| **Community Datamined DB** | [ForeverDB](https://foreverdb.net/) / [WarcraftMaps](https://warcraftmaps.com/) | Client-datamined quests, items, profession recipes |
| **Warrior Guides** | [Mobalytics — LudiDeo Prot Guide](https://mobalytics.gg/wow-forever/classes/ludideo-protection-warrior-guide-1-60-talents-rotations-and-more) | Prot 1–60 builds, stat priority, gear milestones, macros |
| **All-Spec Warrior Hub** | [Mobalytics — Warrior Leveling Guide](https://mobalytics.gg/wow-forever/classes/warrior-leveling-guide) | Arms / Fury / Prot leveling variants |
| **Official Patch Notes** | [Blizzard Forums](https://us.forums.blizzard.com/) / [BlueTracker](https://www.bluetracker.gg/) | Authoritative hotfixes, Blue Posts, and upcoming class tuning (e.g. `#2447984` Dec 15 tuning) |
| **Armory / Meta Tracking** | [Raider.IO Forever](https://forever.raiderio.com/) / [Ironforge.pro](https://ironforge.pro/) | Server meta, top Prot Warrior builds & gear at 60 |

---

## 2. How to Keep Your Character Synced (AddOn & Local SavedVariables)

### Technical Boundary
- **What this repo does:** Reads local `.lua` files inside `WTF\Account\...\SavedVariables\` written by standard WoW UI addons (the same local-file workflow used by WarcraftLogs, Raider.IO, Baganator, Questie, and Auctionator).
- **What this repo NEVER does:** Never reads `WowClassic.exe` process memory, never injects DLLs, never modifies client files, and never automates gameplay or inputs.

### Sync Workflow
1. **One-Time Setup (Per Friend):**
   ```bash
   python scripts/setup.py
   ```
   Validates your WoW Forever (`_forever_`) folder, saves gitignored `config.local.json`, and installs **`ForeverSquadSync`** (`## Interface: 16001`).

2. **In-Game Usage:**
   - **Default (Local Only):** Zero network traffic; exports your own stats, gear, talents, skills, and quests on `/reload` or logout.
   - **Opt-In Party/Raid Sync (`/squadsync on`):** Sends at most 1 bounded `<=240`-byte packet to `PARTY`/`RAID` only (rate-limited, sender-authenticated via Blizzard's `sender` argument, no Guild spam, no offline Whispers, never transmits gold/bank/bags/chat).
   - Run `python scripts/sync_character.py` to refresh `local/character.md` and `roster/squad.md`.

---

## 3. Patch & Balance Update Playbook

Whenever Blizzard posts a new WoW Forever patch or Warrior hotfix:
1. Ask the assistant: *"Check WoW Forever patch notes since `[last date below]` for Warrior, Orc, Protection, Blacksmithing, and Mining changes, and update `docs/`."*
2. Append the verified changes to the changelog below and update the affected sections in `docs/01-*`, `docs/02-*`, or `docs/03-*`.

### Verified Patch & Knowledge Base Changelog

| Date | Client / Patch | Key Verified Changes Recorded |
| :--- | :--- | :--- |
| **2026-12-13** | `1.60.1` (`16001`) | Initial KB creation: Normalized Rage, Crit double-Rage, Expertise/Haste ratings (10=1%), Orc racial rework (Axe Spec removed, Blood Fury +10% AP/SP, Hardiness -20% stun duration, Shatter Curse), Prot toolkit (`Shield Specialization`, `Master of Defense`, `Vanguard`, `Bastion`, `Shield Slam`, `Victory Rush`), Arms/Fury 1.60.1 balance notes (*Spearing Strike* generates 15 Rage, *Mortal Strike* 150% weapon dmg, *Enrage* rework), Dual Spec lvl 40 (50g), Legacy Talents lvl 25, Horde 1–60 Prot gear roadmap, BS/Mining/Camping economy. |
