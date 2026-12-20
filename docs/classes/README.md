# Class Guides Index & Authoring Convention (WoW Forever `1.60.1`)

Every class in this repository lives under its own directory `docs/classes/<class>/` so any squad member (and their AI agent) can immediately find verified WoW Forever `1.60.1` mechanics, leveling builds, rotations, and gear milestones.

---

## Available Class Guides

| Class | Directory | Included Guides |
| :--- | :--- | :--- |
| **Mage** | [`mage/`](mage/) | [Mobalytics Leveling Guide — All 4 Variants (Arcane, Frost, Fire, Frost AoE)](mage/01-mobalytics-mage-leveling.md) |
| **Warrior** | [`warrior/`](warrior/) | [Forever Mechanics](warrior/01-warrior-forever-mechanics.md), [Protection Leveling](warrior/02-protection-leveling-guide.md), [Professions & Gold](warrior/03-professions-and-gold.md), [Mobalytics Protection](warrior/04-mobalytics-protection-leveling.md), [ForeverDB Reference](warrior/05-foreverdb-warrior-reference.md), [Protection Gear Path](warrior/06-protection-gear-path.md) |

---

## Adding a New Class (`priest`, `hunter`, `rogue`, `shaman`, `warlock`, `druid`, `paladin`)

When a squadmate plays a class not listed above, their AI agent should create `docs/classes/<class>/` following the verification hierarchy in [`AGENTS.md`](../../AGENTS.md):

1. **Cross-check local ForeverDB data first** (`local/foreverdb/Data/Talents.lua`, `Spells.lua`, `Gear.lua`, `Rotations.lua`) and `docs/patches/hotfixes-latest.md` + `docs/patches/sixtysim-meta-latest.md`.
2. **Pull the WoW Forever leveling guide** from `mobalytics.gg/wow-forever/classes/<class>-leveling-guide` (capturing **all spec variants** and level walkthrough tabs) and save a structured summary as `docs/classes/<class>/01-mobalytics-<class>-leveling.md`.
3. **Never copy Classic 1.12 memory** — mark any unverified number or drop `[UNVERIFIED IN FOREVER]` and credit **ForeverDB.net** when citing its tables.
4. **Keep public docs 0-leak:** no personal character names, account IDs, or private local paths.
5. Add the new class row to the table above and commit cleanly.
