# Recommended AddOns for WoW Forever (`1.60.1`)

We do **not** vendor third-party CurseForge addons into Git so they never go stale. Instead:
- **`ForeverSquadSync`** is bundled directly in this repository (`addon/ForeverSquadSync/`) and installed automatically by `python scripts/setup.py`.
- The third-party addons below are free on **CurseForge / Wago** and are grouped by priority.

---

## 1. Essential (Included in This Repo)

| AddOn | Why It Matters |
| :--- | :--- |
| **`ForeverSquadSync`** *(bundled)* | 100% read-only local exporter for your live **stats, gear, talents, professions, weapon skills, quest log, spellbook, trainer and recipe lists, currencies, reputations, buffs, completed quests, ratings, macros and action bars**, plus opt-in **squad sync** that sends a short public summary to `PARTY` / `RAID` only (`/squadsync on`). |

---

## 2. Strongly Recommended (Unlocks Zero-Hallucination Local DBs & Economy)

Without these, all scripts still work cleanly — **with** them, your AI agent can verify WoW Forever `1.60.1` drops, quests, recipes, bank inventory, and live Auction House prices straight off your disk in `< 0.1s` with zero Classic 1.12 hallucinations:

| AddOn | What It Gives You In-Game | What It Unlocks for Your AI Agent |
| :--- | :--- | :--- |
| **`ForeverDungeonJournal`** | Dungeon map, bosses, loot tables, and dungeon quests for WoW Forever (including *Ruins of Lordaeron*, *Alcaz Prison*, etc.) | Powers `scripts/query_forever_db.py --db dungeons` |
| **`SkillUpForever`** | Optimal leveling routes & full recipe list for WoW Forever professions | Powers `scripts/query_forever_db.py --db recipes` (exact 1.60.1 mats & Reagent Bags) |
| **`Questie` + `QuestieDB`** | Quest markers & objectives on the map for Forever | Powers `scripts/query_forever_db.py --db quests` |
| **`Baganator` + `Syndicator`** | Clean unified bag/bank UI across characters | Exports **bags, bank, gold, and alts** into `Syndicator.lua` for `scripts/sync_character.py` |
| **`Auctionator`** | Fast AH buying/selling + 1-click Full Scan | Exports **live realm AH prices** into `Auctionator.lua` for `scripts/check_ah_prices.py` |

---

## 3. Optional Quality-of-Life AddOns

| AddOn | Purpose |
| :--- | :--- |
| **`GatherMate2`** | Records Mining/Herbalism/Fishing nodes you discover directly on your world map & minimap |
| **`TomTom`** | Lets you paste `/way` coordinates (super helpful for the **Cozy Sleeping Bag** quest chain!) |
| **`GuildMap`** | Shows guildmates live on the world map |
| **`OpenMap`** | Improved world map viewing |
| **`Lueur`** | Visual/UI polish |
