# Warrior Reference from ForeverDB (WoW Forever 1.60.1)

> **Data: ForeverDB.net (https://foreverdb.net), client build 1.60.1.71427, GPL-3.0 with attribution.** Trainer list and recommended builds were generated from ForeverDB's addon data files (`python scripts/sync_foreverdb_data.py`, stored in `local/foreverdb/`). Talent effects and play notes are summarized from foreverdb.net/class/Warrior/protection (talents and PvE guide pages), read on **2026-12-16**.
> ForeverDB labels its Protection rotation as guide-based ("no simulation exists for this spec yet"), not simulated.

---

## 1. Key Forever differences that matter for a Protection tank

| Topic | Forever behavior (ForeverDB, from the client) |
|---|---|
| Defensive Stance | 10% less damage taken, **+80% threat** (Classic was lower). |
| Tactical Mastery | **Baseline trainer passive at level 14**: keeps up to 10 Rage on stance change (Improved Tactical Mastery, Arms, adds up to 15). |
| Victory Rush | New ability, learned at level 20 per ForeverDB's ability list. |
| Shield Block | +75% block chance for 7 sec, up to 2 blocks. |
| Thunder Clap | Hits **up to 4 enemies**, 20% slower attacks for 14 sec. |
| Demoralizing Shout | Reaches all enemies within 10 yd, but Blizzard's October 1 known issues say it **does not cause threat right now** — open with Thunder Clap and tab-Sunder instead. |
| Sunder Armor | Threat corrected on all ranks in Forever, with a small attack-power component. |
| Revenge (R1, level 14) | 20–23 damage (+25% of attack power), 5 Rage, 5 sec cooldown, Defensive Stance. |
| Bloodrage | 10 Rage now + 10 over 10 sec for 20% of base health, 1 min cooldown. |
| Shield Slam (talent, 40) | 421–439 damage plus Block Value, very high threat, 50% chance to dispel one magic effect. |
| Talent points | One per level from 10 to 60 (51 total). Each tier needs 5 more points spent above it. The Legacy perk **Talented** grants the same points up to 5 levels earlier. |
| Removed vs Classic | Toughness and Improved Taunt (Prot), Sword/Polearm Specialization (Arms), Improved Battle Shout (Fury) do not exist in Forever. |

## 2. Protection talents (Forever effect vs Classic)

| Tier (level) | Talent | Ranks | Forever effect at max rank | Changed from Classic |
|---|---|---|---|---|
| 1 (10) | Improved Bloodrage | 2 | All Rage from Bloodrage +50% | Classic: +5 instant Rage |
| 1 (10) | Shield Specialization | 5 | +5% block, **5 Rage on every block** | Classic: 1 Rage per block |
| 1 (10) | Iron Will | **3** | Stun/fear duration −15% (5/10/15%) | Blizzard hotfix 2026-12-15: was 5 ranks of 3% |
| 2 (15) | Anticipation | 5 | **+20 Defense** | Classic: +10 |
| 2 (15) | Improved Revenge | 3 | Revenge damage +60% | Classic: stun chance |
| 2 (15) | Improved Thunder Clap | 3 | Thunder Clap costs 6 less Rage | Classic: 4 less |
| 3 (20) | Last Stand | 1 | +30% max health for 20 sec | same |
| 3 (20) | Master of Defense | 2 | **5 Rage on dodge or parry** with a shield | new in Forever |
| 3 (20) | Improved Disarm | 3 | Disarm cooldown −20 sec | Classic: longer duration |
| 3 (20) | Defiance | 3 | +20% threat in Defensive Stance with a shield | Classic: +15%, no shield requirement |
| 4 (25) | Improved Sunder Armor | 3 | Sunder costs 3 less Rage | same |
| 4 (25) | Vanguard | 1 | Charge usable in Defensive Stance | new in Forever |
| 4 (25) | Improved Shield Bash | 2 | Shield Bash silences 3 sec | same |
| 5 (30) | Improved Shield Wall | 2 | Shield Wall cooldown −11 min | Classic: longer duration |
| 5 (30) | Concussion Blow | 1 | 5 sec stun | same |
| 5 (30) | Focused Rage | 3 | Offensive abilities cost 3 less Rage | new in Forever |
| 6 (35) | Bastion | 5 | All damage +10% with a shield | — |
| 7 (40) | Shield Slam | 1 | See section 1 | stronger than Classic |

Per-rank values below max (e.g. Improved Thunder Clap at 2/3) are not listed by ForeverDB → **[UNVERIFIED IN FOREVER]**; check the in-game tooltip.

## 3. ForeverDB recommended Protection builds (decoded)

> Builds below predate the 2026-12-15 hotfix; any build with Iron Will 5/5 now needs only 3 points there.

Split is Arms/Fury/Protection.

| Level | Purpose | ForeverDB title | Split | Talents |
|---|---|---|---|---|
| 20 | leveling | Sword and board leveling | 0/0/11 | Improved Bloodrage 2/2, Shield Specialization 5/5, Improved Revenge 3/3, Master of Defense 1/2 |
| 30 | leveling | Sword and board leveling to Concussion Blow | 0/0/21 | Improved Bloodrage 2/2, Shield Specialization 5/5, Anticipation 3/5, Improved Revenge 3/3, Last Stand 1/1, Master of Defense 2/2, Improved Disarm 3/3, Vanguard 1/1, Concussion Blow 1/1 |
| 40 | leveling | Sword and board leveling to Shield Slam | 0/0/31 | Improved Bloodrage 2/2, Shield Specialization 5/5, Anticipation 4/5, Improved Revenge 3/3, Last Stand 1/1, Master of Defense 2/2, Improved Disarm 3/3, Vanguard 1/1, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |
| 50 | leveling | Shield Slam leveling with Improved Shield Wall | 4/0/37 | Improved Heroic Strike 3/3, Deflection 1/5, Improved Bloodrage 2/2, Shield Specialization 5/5, Anticipation 5/5, Improved Revenge 3/3, Improved Thunder Clap 3/3, Last Stand 1/1, Master of Defense 2/2, Improved Disarm 3/3, Vanguard 1/1, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |
| 60 | leveling | Protection leveling to 60 | 14/0/37 | Improved Heroic Strike 3/3, Deflection 5/5, Improved Charge 2/2, Improved Tactical Mastery 3/3, Anger Management 1/1, Improved Bloodrage 2/2, Shield Specialization 5/5, Anticipation 5/5, Improved Revenge 3/3, Improved Thunder Clap 3/3, Last Stand 1/1, Master of Defense 2/2, Improved Disarm 3/3, Vanguard 1/1, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |
| 20 | pvp | Shield, Iron Will and Last Stand for PvP | 0/0/11 | Shield Specialization 5/5, Iron Will 5/5, Last Stand 1/1 |
| 30 | pvp | Concussion Blow and Improved Shield Bash for PvP | 0/0/21 | Shield Specialization 5/5, Iron Will 5/5, Improved Revenge 3/3, Last Stand 1/1, Improved Disarm 3/3, Vanguard 1/1, Improved Shield Bash 2/2, Concussion Blow 1/1 |
| 40 | pvp | Shield Slam and Concussion Blow for PvP | 0/0/31 | Shield Specialization 5/5, Iron Will 5/5, Improved Revenge 3/3, Last Stand 1/1, Improved Disarm 3/3, Vanguard 1/1, Improved Shield Bash 2/2, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 2/3, Bastion 5/5, Shield Slam 1/1 |
| 50 | pvp | Protection PvP with Anticipation | 0/0/41 | Improved Bloodrage 2/2, Shield Specialization 5/5, Iron Will 5/5, Anticipation 5/5, Improved Revenge 3/3, Last Stand 1/1, Master of Defense 2/2, Improved Disarm 3/3, Vanguard 1/1, Improved Shield Bash 2/2, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |
| 60 | pvp | Protection PvP at 60 | 10/0/41 | Deflection 5/5, Improved Charge 2/2, Improved Tactical Mastery 3/3, Improved Bloodrage 2/2, Shield Specialization 5/5, Iron Will 5/5, Anticipation 5/5, Improved Revenge 3/3, Last Stand 1/1, Master of Defense 2/2, Improved Disarm 3/3, Vanguard 1/1, Improved Shield Bash 2/2, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |
| 20 | tank | Dungeon tank at 20 | 0/0/11 | Improved Bloodrage 2/2, Shield Specialization 5/5, Improved Thunder Clap 3/3, Master of Defense 1/2 |
| 30 | tank | Dungeon tank at 30 | 0/0/21 | Improved Bloodrage 2/2, Shield Specialization 5/5, Improved Revenge 1/3, Improved Thunder Clap 3/3, Last Stand 1/1, Master of Defense 2/2, Defiance 3/3, Improved Sunder Armor 3/3, Focused Rage 1/3 |
| 40 | tank | Shield Slam dungeon tank | 0/0/31 | Improved Bloodrage 2/2, Shield Specialization 5/5, Improved Revenge 3/3, Improved Thunder Clap 3/3, Last Stand 1/1, Master of Defense 2/2, Defiance 3/3, Improved Sunder Armor 3/3, Concussion Blow 1/1, Focused Rage 3/3, Bastion 4/5, Shield Slam 1/1 |
| 50 | tank | Dungeon tank at 50 | 2/0/39 | Deflection 2/5, Improved Bloodrage 2/2, Shield Specialization 5/5, Anticipation 5/5, Improved Revenge 3/3, Improved Thunder Clap 3/3, Last Stand 1/1, Master of Defense 2/2, Defiance 3/3, Improved Sunder Armor 3/3, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |
| 60 | tank | Dungeon and raid tank at 60 | 12/0/39 | Improved Heroic Strike 3/3, Deflection 5/5, Improved Tactical Mastery 3/3, Anger Management 1/1, Improved Bloodrage 2/2, Shield Specialization 5/5, Anticipation 5/5, Improved Revenge 3/3, Improved Thunder Clap 3/3, Last Stand 1/1, Master of Defense 2/2, Defiance 3/3, Improved Sunder Armor 3/3, Improved Shield Wall 2/2, Concussion Blow 1/1, Focused Rage 3/3, Bastion 5/5, Shield Slam 1/1 |

## 4. Where ForeverDB and Mobalytics disagree (levels 10–20)

| Source | Points at 18–20 |
|---|---|
| Mobalytics leveling path | Improved Thunder Clap 2/3 at 18–19, then Master of Defense at 20–21. Improved Bloodrage 2/2 comes later, at 28–29. |
| ForeverDB "Sword and board leveling" (20) | Improved Bloodrage 2/2 + Shield Specialization 5/5 + Improved Revenge 3/3 + Master of Defense 1/2. |
| ForeverDB "Dungeon tank at 20" | Improved Bloodrage 2/2 + Shield Specialization 5/5 + **Improved Thunder Clap 3/3** + Master of Defense 1/2 (no Improved Revenge). |

Both are valid; neither source has simulation data for Protection. For a character already at Shield Specialization 5/5, Improved Revenge 3/3, Improved Thunder Clap 1/3, continuing Improved Thunder Clap (cheaper multi-target threat in dungeons) matches both the Mobalytics path and ForeverDB's dungeon build direction; Improved Bloodrage is the ForeverDB alternative for more Rage on single targets.

## 5. Stats for a tank (ForeverDB PvE guide)

Survival first: **Defense > Agility > Stamina > Dodge/Parry > Armor > Block**. For threat: Weapon DPS, Hit, Crit, Strength, Attack Power. ForeverDB notes the client has an Expertise rating but gives no conversion for it, so its simulator ignores Expertise.

Note: Mobalytics' leveling priority (Spirit > Str > Agi > Sta > Int) is for solo questing downtime; ForeverDB's list is for tanking dungeons.

## 6. Trainer abilities by level (ForeverDB `Spells.lua`)

Quest-gated entries are the class quests ForeverDB lists for them.

| Level | Learned at the trainer (or quest) |
|---|---|
| 1 | Battle Shout (R1); Battle Stance; Heroic Strike (R1) |
| 4 | Charge (R1); Rend (R1) |
| 6 | Thunder Clap (R1) |
| 8 | Hamstring (R1); Heroic Strike (R2) |
| 10 | Bloodrage; Defensive Stance - quest "Path of Defense"; Rend (R2); Sunder Armor (R1) - quest "Path of Defense"; Taunt - quest "Path of Defense" |
| 12 | Battle Shout (R2); Overpower (R1); Shield Bash (R1) |
| 14 | Demoralizing Shout (R1); Revenge (R1); Tactical Mastery |
| 16 | Heroic Strike (R3); Mocking Blow (R1); Shield Block |
| 18 | Disarm; Thunder Clap (R2) |
| 20 | Cleave (R1); Rend (R3); Retaliation; Slam (R1) |
| 22 | Battle Shout (R3); Intimidating Shout; Sunder Armor (R2) |
| 24 | Demoralizing Shout (R2); Execute (R1); Heroic Strike (R4); Revenge (R2) |
| 26 | Challenging Shout; Charge (R2); Mocking Blow (R2) |
| 28 | Overpower (R2); Shield Wall; Thunder Clap (R3) |
| 30 | Berserker Rage; Berserker Stance - quest "The Affray"; Cleave (R2); Intercept (R1) - quest "The Affray"; Rend (R4); Slam (R2) |
| 32 | Battle Shout (R4); Execute (R2); Hamstring (R2); Heroic Strike (R5); Shield Bash (R2) |
| 34 | Demoralizing Shout (R3); Revenge (R3); Sunder Armor (R3) |
| 36 | Mocking Blow (R3); Whirlwind |
| 38 | Pummel (R1); Slam (R3); Thunder Clap (R4) |
| 40 | Cleave (R3); Execute (R3); Heroic Strike (R6); Rend (R5) |
| 42 | Battle Shout (R5); Intercept (R2) |
| 44 | Demoralizing Shout (R4); Overpower (R3); Revenge (R4) |
| 46 | Charge (R3); Mocking Blow (R4); Slam (R4); Sunder Armor (R4) |
| 48 | Execute (R4); Heroic Strike (R7); Thunder Clap (R5) |
| 50 | Cleave (R4); Recklessness; Rend (R6) |
| 52 | Battle Shout (R6); Intercept (R3); Shield Bash (R3) |
| 54 | Demoralizing Shout (R5); Hamstring (R3); Revenge (R5); Slam (R5) |
| 56 | Execute (R5); Heroic Strike (R8); Mocking Blow (R5) |
| 58 | Pummel (R2); Sunder Armor (R5); Thunder Clap (R6) |
| 60 | Battle Shout (R7); Cleave (R5); Heroic Strike (R9); Overpower (R4); Rend (R7); Revenge (R6) |

Mobalytics' money-saving advice still applies: rank 1 of Intercept, Shield Bash and Pummel is enough while leveling.
