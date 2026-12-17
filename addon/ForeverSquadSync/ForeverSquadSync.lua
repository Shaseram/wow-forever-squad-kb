-- ForeverSquadSync v2.3.0: Read-only character snapshot & opt-in Party/Raid squad sync
-- for World of Warcraft: Forever (Interface 16001).
--
-- Design & Compliance Principles:
--   * Uses ONLY standard Blizzard UI AddOn APIs (C_Item, C_Traits, C_SkillInfo, C_QuestLog, C_ChatInfo, C_SpellBook,
--     C_CurrencyInfo, C_Reputation, C_UnitAuras, C_Map, trainer/trade skill/craft getters, macro and action bar getters).
--   * Everything beyond the 10-field peer summary (currencies, reputations, auras, recipes, macros, action bars,
--     completed quests, ratings, durability, position, played time) is stored LOCALLY ONLY and never broadcast.
--   * Zero memory access, zero combat automation, zero protected actions, zero visible chat messages.
--   * Local character export works offline with ZERO network traffic by default (`syncEnabled = false`).
--   * Squad sync is explicit OPT-IN (`/squadsync on`) and sends AT MOST ONE <=240-byte packet to
--     PARTY/RAID only (never blind GUILD spam, never offline WHISPER bursts, no cross-squad gossip).
--   * Authoritative sender binding: incoming peer entries are bound to Blizzard's `sender` argument,
--     strictly validated (class allowlist, level 1..60, safe characters), and bounded (max 25 peers).
--   * NEVER broadcasts gold, bank, bags, whispers, or account identifiers.

local addonName = ...
local frame = CreateFrame("Frame")

local ADDON_VERSION = "2.3.0"
local ADDON_PREFIX = "FSquadSync2"
local AUTO_BROADCAST_COOLDOWN = 120 -- seconds between automatic Party/Raid syncs
local MANUAL_BROADCAST_COOLDOWN = 15 -- seconds between manual /squadsync sends
local MAX_PEERS = 25
local PEER_TTL_SECONDS = 14 * 86400 -- prune peers unseen for 14 days
local DEBOUNCE_SECONDS = 1.0

local lastBroadcastTime = 0
local prefixRegistered = false
local pendingSnapshotTimer = false
local pendingBroadcast = false

local VALID_CLASSES = {
    WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true,
    SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true,
}

local EQUIP_SLOTS = {
    { id = 1,  name = "Head" },
    { id = 2,  name = "Neck" },
    { id = 3,  name = "Shoulder" },
    { id = 4,  name = "Shirt" },
    { id = 5,  name = "Chest" },
    { id = 6,  name = "Waist" },
    { id = 7,  name = "Legs" },
    { id = 8,  name = "Feet" },
    { id = 9,  name = "Wrist" },
    { id = 10, name = "Hands" },
    { id = 11, name = "Finger1" },
    { id = 12, name = "Finger2" },
    { id = 13, name = "Trinket1" },
    { id = 14, name = "Trinket2" },
    { id = 15, name = "Back" },
    { id = 16, name = "MainHand" },
    { id = 17, name = "OffHand" },
    { id = 18, name = "Ranged" },
    { id = 19, name = "Tabard" },
}

local function SafeCallReturn(ok, ...)
    if ok then return ... end
    return nil
end

-- pcall wrapper that forwards EVERY return value (GetFactionInfo returns 14).
local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    return SafeCallReturn(pcall(fn, ...))
end

local function SafeUtf8Truncate(str, maxBytes)
    if type(str) ~= "string" then return "" end
    if #str <= maxBytes then return str end
    local cut = maxBytes
    -- Step back over UTF-8 continuation bytes (10xxxxxx = 0x80..0xBF)
    while cut > 0 do
        local b = str:byte(cut)
        if b and b >= 0x80 and b <= 0xBF then
            cut = cut - 1
        else
            break
        end
    end
    -- If the byte at `cut` starts a multi-byte sequence that overflows maxBytes, exclude it
    if cut > 0 then
        local b = str:byte(cut)
        local seqLen = 1
        if b >= 0xF0 then seqLen = 4
        elseif b >= 0xE0 then seqLen = 3
        elseif b >= 0xC0 then seqLen = 2 end
        if (cut + seqLen - 1) > maxBytes then
            cut = cut - 1
        end
    end
    return str:sub(1, math.max(0, cut))
end

local function SanitizeField(s, maxBytes)
    if s == nil then return "" end
    local cleaned = tostring(s):gsub("[%c|;`#<>%[%]]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    return SafeUtf8Truncate(cleaned, maxBytes or 32)
end

local function NormalizeNameRealm(rawName, fallbackRealm)
    if type(rawName) ~= "string" or rawName == "" then return "", "" end
    local n, r = rawName:match("^([^%-]+)%-(.+)$")
    if not n then
        n = rawName
        r = fallbackRealm or (GetRealmName() or "")
    end
    r = (r or ""):gsub("%s+", "")
    return n, r
end

local function EnsureAccountDB()
    if type(ForeverSquadSyncAccountDB) ~= "table" then
        ForeverSquadSyncAccountDB = {}
    end
    -- Opt-in networking: disabled by default until user runs `/squadsync on`
    if type(ForeverSquadSyncAccountDB.syncEnabled) ~= "boolean" then
        ForeverSquadSyncAccountDB.syncEnabled = false
    end
    if type(ForeverSquadSyncAccountDB.squadTag) ~= "string" then
        ForeverSquadSyncAccountDB.squadTag = ""
    end
    if type(ForeverSquadSyncAccountDB.peers) ~= "table" then
        ForeverSquadSyncAccountDB.peers = {}
    end
end

local function PrunePeers()
    EnsureAccountDB()
    local now = time()
    local entries = {}
    for k, p in pairs(ForeverSquadSyncAccountDB.peers) do
        if type(p) == "table" and type(p.ts) == "number" and (now - p.ts) <= PEER_TTL_SECONDS then
            table.insert(entries, { key = k, ts = p.ts, isSelf = p.isSelf and true or false })
        else
            ForeverSquadSyncAccountDB.peers[k] = nil
        end
    end
    if #entries > MAX_PEERS then
        table.sort(entries, function(a, b)
            if a.isSelf ~= b.isSelf then return a.isSelf end
            return a.ts > b.ts
        end)
        for i = MAX_PEERS + 1, #entries do
            ForeverSquadSyncAccountDB.peers[entries[i].key] = nil
        end
    end
end

-- Drops the oldest entries (by seenUnix) of a name-keyed table beyond `max`.
local function KeepNewest(tbl, max)
    local keys = {}
    for k, v in pairs(tbl) do
        table.insert(keys, { key = k, ts = (type(v) == "table" and v.seenUnix) or 0 })
    end
    if #keys > max then
        table.sort(keys, function(a, b) return a.ts > b.ts end)
        for i = max + 1, #keys do
            tbl[keys[i].key] = nil
        end
    end
end

local function GetItemInfoCompat(link)
    if C_Item and type(C_Item.GetItemInfo) == "function" then
        return SafeCall(C_Item.GetItemInfo, link)
    end
    return SafeCall(GetItemInfo, link)
end

local function GetSpellNameCompat(spellID)
    if not spellID then return nil end
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local info = SafeCall(C_Spell.GetSpellInfo, spellID)
        if type(info) == "table" and info.name then return info.name end
    end
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        local name = SafeCall(C_Spell.GetSpellName, spellID)
        if name then return name end
    end
    return SafeCall(GetSpellInfo, spellID)
end

local function ExtractLinkName(link)
    if type(link) ~= "string" then return nil end
    return link:match("|h%[([^%]]+)%]|h")
end

local function SnapshotTalents()
    local talents = {
        unspentPoints = 0,
        activeGroup = 1,
        numGroups = 1,
        tabs = {},
    }

    if C_SpecializationInfo and type(C_SpecializationInfo.GetActiveSpecGroup) == "function" then
        talents.activeGroup = SafeCall(C_SpecializationInfo.GetActiveSpecGroup) or 1
    elseif type(GetActiveTalentGroup) == "function" then
        talents.activeGroup = SafeCall(GetActiveTalentGroup) or 1
    end
    if C_SpecializationInfo and type(C_SpecializationInfo.GetNumSpecGroups) == "function" then
        talents.numGroups = SafeCall(C_SpecializationInfo.GetNumSpecGroups) or 1
    elseif type(GetNumTalentGroups) == "function" then
        talents.numGroups = SafeCall(GetNumTalentGroups) or 1
    end

    local T = C_Traits
    if type(T) == "table" and type(T.GetConfigInfo) == "function" and type(T.GetTreeNodes) == "function" then
        local configID
        if type(C_ClassTalents) == "table" and type(C_ClassTalents.GetActiveConfigID) == "function" then
            configID = SafeCall(C_ClassTalents.GetActiveConfigID)
        end
        if not configID and C_SpecializationInfo and type(C_SpecializationInfo.GetCombatConfigIDForSpecGroup) == "function" then
            configID = SafeCall(C_SpecializationInfo.GetCombatConfigIDForSpecGroup, talents.activeGroup)
        end

        if configID then
            local config = SafeCall(T.GetConfigInfo, configID)
            local treeID = type(config) == "table" and type(config.treeIDs) == "table" and config.treeIDs[1]
            if treeID then
                if type(T.GetTreeCurrencyInfo) == "function" then
                    local currencies = SafeCall(T.GetTreeCurrencyInfo, configID, treeID, true)
                    if type(currencies) == "table" then
                        for _, cur in ipairs(currencies) do
                            if type(cur) == "table" and type(cur.quantity) == "number" then
                                talents.unspentPoints = talents.unspentPoints + cur.quantity
                            end
                        end
                    end
                end

                local groupsByID, orderedTabs = {}, {}
                if type(T.GetGroupDisplayInfoByTreeID) == "function" then
                    local displays = SafeCall(T.GetGroupDisplayInfoByTreeID, treeID)
                    if type(displays) == "table" then
                        table.sort(displays, function(a, b)
                            return (a.orderIndex or 0) < (b.orderIndex or 0)
                        end)
                        for _, d in ipairs(displays) do
                            if type(d) == "table" and d.groupID then
                                local tabObj = {
                                    name = d.displayName or ("Tree " .. tostring(d.groupID)),
                                    pointsSpent = 0,
                                    spent = {},
                                }
                                groupsByID[d.groupID] = tabObj
                                table.insert(orderedTabs, tabObj)
                            end
                        end
                    end
                end

                local fallbackTab = { name = "Other Talents", pointsSpent = 0, spent = {} }
                local nodeIDs = SafeCall(T.GetTreeNodes, treeID)
                if type(nodeIDs) == "table" then
                    for _, nodeID in ipairs(nodeIDs) do
                        local info = SafeCall(T.GetNodeInfo, configID, nodeID)
                        local rank = type(info) == "table" and (info.activeRank or info.currentRank or 0) or 0
                        if rank > 0 then
                            local maxRank = info.maxRanks or rank
                            local tName = "Node " .. tostring(nodeID)
                            local entryID = (type(info.activeEntry) == "table" and info.activeEntry.entryID)
                                or (type(info.entryIDs) == "table" and info.entryIDs[1])
                            if entryID and type(T.GetEntryInfo) == "function" then
                                local entry = SafeCall(T.GetEntryInfo, configID, entryID)
                                if type(entry) == "table" and entry.definitionID and type(T.GetDefinitionInfo) == "function" then
                                    local def = SafeCall(T.GetDefinitionInfo, entry.definitionID)
                                    if type(def) == "table" then
                                        if def.overrideName and def.overrideName ~= "" then
                                            tName = def.overrideName
                                        elseif def.spellID then
                                            tName = GetSpellNameCompat(def.spellID) or tName
                                        end
                                    end
                                end
                            end

                            local targetTab = nil
                            if type(info.groupIDs) == "table" then
                                for _, gid in ipairs(info.groupIDs) do
                                    if groupsByID[gid] then
                                        targetTab = groupsByID[gid]
                                        break
                                    end
                                end
                            end
                            targetTab = targetTab or fallbackTab
                            targetTab.pointsSpent = targetTab.pointsSpent + rank
                            table.insert(targetTab.spent, { name = tName, rank = rank, maxRank = maxRank })
                        end
                    end
                end

                for _, tab in ipairs(orderedTabs) do
                    table.insert(talents.tabs, tab)
                end
                -- Preserve any nodes that did not match a display group
                if #fallbackTab.spent > 0 then
                    table.insert(talents.tabs, fallbackTab)
                end
                return talents
            end
        end
    end

    -- Legacy fallback
    talents.unspentPoints = SafeCall(UnitCharacterPoints, "player") or 0
    local numTabs = SafeCall(GetNumTalentTabs) or 0
    for tab = 1, numTabs do
        local tabName, _, pointsSpent = SafeCall(GetTalentTabInfo, tab)
        local tabData = { name = tabName or ("Tab " .. tab), pointsSpent = pointsSpent or 0, spent = {} }
        local numTalents = SafeCall(GetNumTalents, tab) or 0
        for idx = 1, numTalents do
            local tName, _, tier, column, rank, maxRank = SafeCall(GetTalentInfo, tab, idx)
            if rank and rank > 0 then
                table.insert(tabData.spent, { name = tName or ("Talent " .. idx), tier = tier, column = column, rank = rank, maxRank = maxRank })
            end
        end
        table.insert(talents.tabs, tabData)
    end
    return talents
end

local function SnapshotSkills()
    local skills = {}
    local professions = {}
    local seen = {}

    -- Handle sparse GetProfessions() return slots (prof1, prof2, arch, fishing, cooking, firstAid)
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local p1, p2, p3, p4, p5, p6 = SafeCall(GetProfessions)
        local slots = { p1, p2, p3, p4, p5, p6 }
        for i = 1, 6 do
            local idx = slots[i]
            if type(idx) == "number" then
                local name, _, rank, maxRank = SafeCall(GetProfessionInfo, idx)
                if name and not seen[name] then
                    local entry = { category = "Professions", name = name, rank = rank or 0, maxRank = maxRank or 0 }
                    table.insert(skills, entry)
                    table.insert(professions, entry)
                    seen[name] = true
                end
            end
        end
    end

    if C_SkillInfo and type(C_SkillInfo.GetNumSkillLines) == "function" and type(C_SkillInfo.GetSkillLineInfo) == "function" then
        local num = SafeCall(C_SkillInfo.GetNumSkillLines) or 0
        local currentHeader = "General"
        for i = 1, num do
            local info = SafeCall(C_SkillInfo.GetSkillLineInfo, i)
            if type(info) == "table" then
                local sName = info.name or info.skillName
                if info.isHeader then
                    currentHeader = sName or "Other"
                elseif sName and not seen[sName] then
                    table.insert(skills, {
                        category = currentHeader,
                        name = sName,
                        rank = info.rank or info.skillRank or 0,
                        maxRank = info.maxRank or info.maxSkillRank or info.skillMaxRank or 0,
                    })
                    seen[sName] = true
                end
            end
        end
    elseif type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local num = SafeCall(GetNumSkillLines) or 0
        local currentHeader = "General"
        for i = 1, num do
            local skillName, isHeader, _, skillRank, _, _, skillMaxRank = SafeCall(GetSkillLineInfo, i)
            if isHeader then
                currentHeader = skillName or "Other"
            elseif skillName and not seen[skillName] then
                table.insert(skills, {
                    category = currentHeader,
                    name = skillName,
                    rank = skillRank or 0,
                    maxRank = skillMaxRank or 0,
                })
                seen[skillName] = true
            end
        end
    end

    return skills, professions
end

local function SnapshotQuests()
    local quests = {}
    if C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == "function" and type(C_QuestLog.GetInfo) == "function" then
        local num = SafeCall(C_QuestLog.GetNumQuestLogEntries) or 0
        local questHeader = "General"
        for i = 1, num do
            local info = SafeCall(C_QuestLog.GetInfo, i)
            if type(info) == "table" then
                if info.isHeader then
                    questHeader = info.title or "General"
                elseif info.title and not info.isHidden then
                    local qid = info.questID
                    local isComplete = (qid and C_QuestLog.IsComplete and SafeCall(C_QuestLog.IsComplete, qid)) or false
                    local objectives = {}
                    if qid and C_QuestLog.GetQuestObjectives then
                        local objs = SafeCall(C_QuestLog.GetQuestObjectives, qid)
                        if type(objs) == "table" then
                            for _, o in ipairs(objs) do
                                if type(o) == "table" and o.text then
                                    table.insert(objectives, { text = o.text, finished = o.finished and true or false })
                                end
                            end
                        end
                    end
                    table.insert(quests, {
                        zone = questHeader,
                        questID = qid,
                        title = info.title,
                        level = info.level or 0,
                        isComplete = isComplete and true or false,
                        objectives = objectives,
                    })
                end
            end
        end
    end
    return quests
end

local MAX_SPELLBOOK_ENTRIES = 400
local MAX_TRAINER_SERVICES = 300
local MAX_TRAINERS = 12

-- Local-only spellbook snapshot (never broadcast). Prefers C_SpellBook, falls back to the
-- legacy spell-tab API. Unlearned "future" spells the client shows are kept with learned = false.
local function SnapshotSpellbook()
    local spells = {}
    local SB = C_SpellBook
    if SB and type(SB.GetNumSpellBookSkillLines) == "function" and type(SB.GetSpellBookSkillLineInfo) == "function"
        and type(SB.GetSpellBookItemInfo) == "function" then
        local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
        local futureType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
        local numLines = SafeCall(SB.GetNumSpellBookSkillLines) or 0
        for line = 1, numLines do
            local li = SafeCall(SB.GetSpellBookSkillLineInfo, line)
            if type(li) == "table" and not li.shouldHide then
                local offset = li.itemIndexOffset or 0
                for i = offset + 1, offset + (li.numSpellBookItems or 0) do
                    if #spells >= MAX_SPELLBOOK_ENTRIES then break end
                    local info = SafeCall(SB.GetSpellBookItemInfo, i, bank)
                    if type(info) == "table" and info.name then
                        table.insert(spells, {
                            tab = li.name or "General",
                            name = info.name,
                            rank = info.subName or "",
                            spellID = info.spellID or info.actionID,
                            passive = info.isPassive and true or false,
                            learned = not (futureType and info.itemType == futureType),
                        })
                    end
                end
            end
        end
        return spells
    end

    if type(GetNumSpellTabs) == "function" and type(GetSpellTabInfo) == "function" and type(GetSpellBookItemName) == "function" then
        local bookType = BOOKTYPE_SPELL or "spell"
        for tab = 1, (SafeCall(GetNumSpellTabs) or 0) do
            local tabName, _, offset, numSpells = SafeCall(GetSpellTabInfo, tab)
            for i = (offset or 0) + 1, (offset or 0) + (numSpells or 0) do
                if #spells >= MAX_SPELLBOOK_ENTRIES then break end
                local sName, sRank = SafeCall(GetSpellBookItemName, i, bookType)
                if sName then
                    local itemType, spellID = SafeCall(GetSpellBookItemInfo, i, bookType)
                    table.insert(spells, {
                        tab = tabName or "General",
                        name = sName,
                        rank = sRank or "",
                        spellID = spellID,
                        passive = SafeCall(IsPassiveSpell, i, bookType) and true or false,
                        learned = itemType ~= "FUTURESPELL",
                    })
                end
            end
        end
    end
    return spells
end

-- Records what the open trainer window lists (class, weapon or profession trainer). Local only.
-- Only services visible under the window's current filters are returned by the client.
local function SnapshotTrainer()
    if type(GetNumTrainerServices) ~= "function" or type(GetTrainerServiceInfo) ~= "function" then return end
    if type(ForeverSquadSyncDB) ~= "table" then ForeverSquadSyncDB = {} end
    if type(ForeverSquadSyncDB.trainers) ~= "table" then ForeverSquadSyncDB.trainers = {} end

    local npc = SanitizeField(UnitName("npc") or "Trainer", 40)
    if npc == "" then npc = "Trainer" end
    local services = {}
    local n = SafeCall(GetNumTrainerServices) or 0
    for i = 1, math.min(n, MAX_TRAINER_SERVICES) do
        local sName, sRank, category = SafeCall(GetTrainerServiceInfo, i)
        if sName and category ~= "header" then
            table.insert(services, {
                name = sName,
                rank = sRank or "",
                status = category or "",
                levelReq = SafeCall(GetTrainerServiceLevelReq, i) or 0,
                cost = SafeCall(GetTrainerServiceCost, i) or 0,
            })
        end
    end

    ForeverSquadSyncDB.trainers[npc] = {
        npc = npc,
        seenAt = date("%Y-%m-%d %H:%M:%S"),
        seenUnix = time(),
        playerLevel = UnitLevel("player") or 0,
        services = services,
    }
    KeepNewest(ForeverSquadSyncDB.trainers, MAX_TRAINERS)
end

-- ---------------------------------------------------------------------------
-- Local-only extended snapshot (schema 3). None of this is ever broadcast.
-- Each section is optional: a missing API or a runtime error yields an empty value
-- instead of aborting the whole export (see Guarded).
-- ---------------------------------------------------------------------------
local MAX_CURRENCY_ROWS = 200
local MAX_FACTION_ROWS = 300
local MAX_AURAS = 40
local MAX_COMPLETED_QUESTS = 6000
local MAX_MACROS = 54
local MAX_ACTION_SLOTS = 120
local MAX_RECIPES = 400
local MAX_RECIPE_BOOKS = 8

local RATING_NAMES = {
    "CR_WEAPON_SKILL", "CR_DEFENSE_SKILL", "CR_DODGE", "CR_PARRY", "CR_BLOCK",
    "CR_HIT_MELEE", "CR_HIT_RANGED", "CR_HIT_SPELL",
    "CR_CRIT_MELEE", "CR_CRIT_RANGED", "CR_CRIT_SPELL",
    "CR_HASTE_MELEE", "CR_HASTE_RANGED", "CR_HASTE_SPELL",
    "CR_EXPERTISE", "CR_ARMOR_PENETRATION",
}

local function Guarded(fn, fallback)
    local ok, res = pcall(fn)
    if ok and res ~= nil then return res end
    return fallback
end

local function SnapshotCurrencies()
    local list = {}
    local CI = C_CurrencyInfo
    local modern = CI and type(CI.GetCurrencyListSize) == "function" and type(CI.GetCurrencyListInfo) == "function"
    local getSize = modern and CI.GetCurrencyListSize or GetCurrencyListSize
    local expand = modern and CI.ExpandCurrencyList or ExpandCurrencyList
    if type(getSize) ~= "function" then return list end
    if not modern and type(GetCurrencyListInfo) ~= "function" then return list end

    local toCollapse, header, i = {}, "", 0
    while i < (SafeCall(getSize) or 0) and i < MAX_CURRENCY_ROWS do
        i = i + 1
        local name, isHeader, isExpanded, quantity, maxQuantity, discovered
        if modern then
            local info = SafeCall(CI.GetCurrencyListInfo, i)
            if type(info) == "table" then
                name, isHeader, isExpanded = info.name, info.isHeader, info.isHeaderExpanded
                quantity, maxQuantity, discovered = info.quantity, info.maxQuantity, info.discovered
            end
        else
            local count, _unused, _watched
            name, isHeader, isExpanded, _unused, _watched, count = SafeCall(GetCurrencyListInfo, i)
            quantity = count
        end
        if name then
            if isHeader then
                header = name
                if not isExpanded and type(expand) == "function" then
                    table.insert(toCollapse, i)
                    SafeCall(expand, i, modern and true or 1)
                end
            else
                local currencyID
                local link = CI and SafeCall(CI.GetCurrencyListLink, i)
                if type(link) == "string" then currencyID = tonumber(link:match("currency:(%d+)")) end
                table.insert(list, {
                    header = header,
                    name = name,
                    currencyID = currencyID,
                    quantity = quantity or 0,
                    maxQuantity = maxQuantity or 0,
                    discovered = discovered ~= false,
                })
            end
        end
    end
    -- Restore the player's collapsed headers (reverse order keeps earlier indices valid).
    -- The modern API takes a boolean, the legacy one 1/0 (note: 0 is truthy in Lua, so never `x and false or 0`).
    local collapseArg = 0
    if modern then collapseArg = false end
    for j = #toCollapse, 1, -1 do SafeCall(expand, toCollapse[j], collapseArg) end
    return list
end

local function SnapshotReputations()
    local reps = {}
    local R = C_Reputation
    local modern = R and type(R.GetNumFactions) == "function" and type(R.GetFactionDataByIndex) == "function"
    local getNum = modern and R.GetNumFactions or GetNumFactions
    local expand = modern and R.ExpandFactionHeader or ExpandFactionHeader
    local collapse = modern and R.CollapseFactionHeader or CollapseFactionHeader
    if type(getNum) ~= "function" then return reps end
    if not modern and type(GetFactionInfo) ~= "function" then return reps end

    local toCollapse, header, i = {}, "", 0
    while i < (SafeCall(getNum) or 0) and i < MAX_FACTION_ROWS do
        i = i + 1
        local name, standingID, barMin, barMax, barValue, atWar, isHeader, isCollapsed, hasRep, factionID
        if modern then
            local d = SafeCall(R.GetFactionDataByIndex, i)
            if type(d) == "table" then
                name, standingID, factionID = d.name, d.reaction, d.factionID
                barMin, barMax, barValue = d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding
                atWar, isHeader, isCollapsed, hasRep = d.atWarWith, d.isHeader, d.isCollapsed, d.isHeaderWithRep
            end
        else
            local _description, _canToggle, _isWatched, _isChild
            name, _description, standingID, barMin, barMax, barValue, atWar, _canToggle, isHeader, isCollapsed, hasRep,
                _isWatched, _isChild, factionID = SafeCall(GetFactionInfo, i)
        end
        if name then
            if isHeader and isCollapsed and type(expand) == "function" then
                table.insert(toCollapse, i)
                SafeCall(expand, i)
            end
            if isHeader then header = name end
            if not isHeader or hasRep then
                table.insert(reps, {
                    header = header,
                    name = name,
                    factionID = factionID,
                    standingID = standingID or 0,
                    standing = (standingID and _G["FACTION_STANDING_LABEL" .. standingID]) or tostring(standingID or ""),
                    barMin = barMin or 0,
                    barMax = barMax or 0,
                    barValue = barValue or 0,
                    atWar = atWar and true or false,
                })
            end
        end
    end
    for j = #toCollapse, 1, -1 do SafeCall(collapse, toCollapse[j]) end
    return reps
end

local function SnapshotAuras()
    local auras = {}
    local now = (type(GetTime) == "function" and GetTime()) or 0
    for _, filter in ipairs({ "HELPFUL", "HARMFUL" }) do
        for i = 1, MAX_AURAS do
            local name, count, duration, expirationTime, spellID
            if C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
                local a = SafeCall(C_UnitAuras.GetAuraDataByIndex, "player", i, filter)
                if type(a) ~= "table" then break end
                name, count, duration, expirationTime, spellID = a.name, a.applications, a.duration, a.expirationTime, a.spellId
            elseif type(UnitAura) == "function" then
                local _icon, _dispel, _source, _steal, _consolidate
                name, _icon, count, _dispel, duration, expirationTime, _source, _steal, _consolidate, spellID =
                    SafeCall(UnitAura, "player", i, filter)
                if not name then break end
            else
                break
            end
            if name then
                table.insert(auras, {
                    kind = (filter == "HELPFUL") and "buff" or "debuff",
                    name = name,
                    spellID = spellID,
                    stacks = count or 0,
                    duration = duration or 0,
                    remaining = (expirationTime and expirationTime > 0) and math.max(0, expirationTime - now) or 0,
                })
            end
        end
    end
    return auras
end

local function SnapshotProgress(previous)
    local p = {
        restedXP = SafeCall(GetXPExhaustion) or 0,
        isResting = SafeCall(IsResting) and true or false,
    }
    if C_Map and type(C_Map.GetBestMapForUnit) == "function" then
        local mapID = SafeCall(C_Map.GetBestMapForUnit, "player")
        if mapID then
            p.mapID = mapID
            local info = SafeCall(C_Map.GetMapInfo, mapID)
            if type(info) == "table" then p.mapName = info.name end
            local pos = SafeCall(C_Map.GetPlayerMapPosition, mapID, "player")
            if pos and type(pos.GetXY) == "function" then
                local x, y = SafeCall(pos.GetXY, pos)
                if x and y then
                    p.x = math.floor(x * 1000 + 0.5) / 10
                    p.y = math.floor(y * 1000 + 0.5) / 10
                end
            end
        end
    end
    local hk, _, highestRank = SafeCall(GetPVPLifetimeStats)
    if hk then
        p.lifetimeHonorableKills = hk
        p.highestPvpRank = highestRank or 0
    end
    local rank = SafeCall(UnitPVPRank, "player")
    if rank then p.pvpRank = rank end
    -- /played totals arrive only through TIME_PLAYED_MSG; keep the last ones seen.
    if type(previous) == "table" and type(previous.played) == "table" then p.played = previous.played end
    return p
end

local function SnapshotCompletedQuests()
    local ids = {}
    if C_QuestLog and type(C_QuestLog.GetAllCompletedQuestIDs) == "function" then
        local list = SafeCall(C_QuestLog.GetAllCompletedQuestIDs)
        if type(list) == "table" then
            for _, id in ipairs(list) do ids[#ids + 1] = id end
        end
    end
    if #ids == 0 and type(GetQuestsCompleted) == "function" then
        local t = {}
        local r = SafeCall(GetQuestsCompleted, t)
        if type(r) == "table" then t = r end
        for id, done in pairs(t) do
            if done and type(id) == "number" then ids[#ids + 1] = id end
        end
    end
    table.sort(ids)
    while #ids > MAX_COMPLETED_QUESTS do table.remove(ids) end
    return ids
end

local function SnapshotRatings()
    local ratings = {}
    if type(GetCombatRating) ~= "function" then return ratings end
    for _, key in ipairs(RATING_NAMES) do
        local index = _G[key]
        if type(index) == "number" then
            table.insert(ratings, {
                name = key:gsub("^CR_", ""),
                rating = SafeCall(GetCombatRating, index) or 0,
                bonus = SafeCall(GetCombatRatingBonus, index) or 0,
            })
        end
    end
    return ratings
end

local function SnapshotMacros()
    local macros = {}
    if type(GetNumMacros) ~= "function" or type(GetMacroInfo) ~= "function" then return macros end
    local numAccount, numChar = SafeCall(GetNumMacros)
    local charOffset = (type(MAX_ACCOUNT_MACROS) == "number" and MAX_ACCOUNT_MACROS) or 120
    local function add(index, scope)
        local name, _, body = SafeCall(GetMacroInfo, index)
        if name then
            table.insert(macros, { scope = scope, name = name, body = SafeUtf8Truncate(body or "", 255) })
        end
    end
    for i = 1, math.min(numAccount or 0, MAX_MACROS) do add(i, "account") end
    for i = 1, math.min(numChar or 0, MAX_MACROS) do add(charOffset + i, "character") end
    return macros
end

local function SnapshotActionBars()
    local slots = {}
    if type(GetActionInfo) ~= "function" then return slots end
    for slot = 1, MAX_ACTION_SLOTS do
        local kind, id = SafeCall(GetActionInfo, slot)
        if kind then
            local name
            if kind == "spell" then
                name = GetSpellNameCompat(id)
            elseif kind == "item" then
                name = (GetItemInfoCompat(id))
            elseif kind == "macro" then
                name = (SafeCall(GetMacroInfo, id))
            end
            table.insert(slots, { slot = slot, type = kind, id = id, name = name or "" })
        end
    end
    return slots
end

-- Records what an open profession window lists. Like trainers, collapsed headers and active
-- filters hide recipes, so the book reflects the window as it was shown.
local function StoreRecipeBook(prof, rank, maxRank, recipes)
    if type(prof) ~= "string" or prof == "" or prof == "UNKNOWN" then return end
    if type(ForeverSquadSyncDB) ~= "table" then ForeverSquadSyncDB = {} end
    if type(ForeverSquadSyncDB.recipes) ~= "table" then ForeverSquadSyncDB.recipes = {} end
    ForeverSquadSyncDB.recipes[prof] = {
        profession = prof,
        rank = rank or 0,
        maxRank = maxRank or 0,
        seenAt = date("%Y-%m-%d %H:%M:%S"),
        seenUnix = time(),
        recipes = recipes,
    }
    KeepNewest(ForeverSquadSyncDB.recipes, MAX_RECIPE_BOOKS)
end

local RECIPE_DIFFICULTY = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }

-- Reads the open profession window. Forever's client uses the modern C_TradeSkillUI API (as SkillUpForever
-- does); the legacy GetTradeSkillInfo path is a fallback for older clients.
local function SnapshotTradeSkill()
    local TS = C_TradeSkillUI
    if TS and type(TS.GetBaseProfessionInfo) == "function" and type(TS.GetAllRecipeIDs) == "function"
        and type(TS.GetRecipeInfo) == "function" then
        local base = SafeCall(TS.GetBaseProfessionInfo)
        if type(base) ~= "table" then return end
        local recipes, unlearned = {}, 0
        for _, recipeID in ipairs(SafeCall(TS.GetAllRecipeIDs) or {}) do
            local info = SafeCall(TS.GetRecipeInfo, recipeID)
            if type(info) == "table" and info.name then
                if info.learned then
                    if #recipes < MAX_RECIPES then
                        table.insert(recipes, {
                            recipeID = recipeID,
                            name = info.name,
                            difficulty = RECIPE_DIFFICULTY[info.relativeDifficulty] or tostring(info.relativeDifficulty or ""),
                            numAvailable = info.numAvailable or 0,
                            greyAt = info.maxTrivialLevel,
                        })
                    end
                else
                    unlearned = unlearned + 1
                end
            end
        end
        StoreRecipeBook(base.professionName, base.skillLevel, base.maxSkillLevel, recipes)
        if ForeverSquadSyncDB.recipes and ForeverSquadSyncDB.recipes[base.professionName] then
            ForeverSquadSyncDB.recipes[base.professionName].unlearnedCount = unlearned
        end
        return
    end
    if type(GetNumTradeSkills) ~= "function" or type(GetTradeSkillInfo) ~= "function" then return end
    local prof, rank, maxRank = SafeCall(GetTradeSkillLine)
    local recipes = {}
    for i = 1, math.min(SafeCall(GetNumTradeSkills) or 0, MAX_RECIPES) do
        local name, kind, numAvailable = SafeCall(GetTradeSkillInfo, i)
        if name and kind ~= "header" and kind ~= "subheader" then
            table.insert(recipes, { name = name, difficulty = kind or "", numAvailable = numAvailable or 0 })
        end
    end
    StoreRecipeBook(prof, rank, maxRank, recipes)
end

local function RecordPlayedTime(total, thisLevel)
    if type(total) ~= "number" then return end
    if type(ForeverSquadSyncDB) ~= "table" then ForeverSquadSyncDB = {} end
    if type(ForeverSquadSyncDB.progress) ~= "table" then ForeverSquadSyncDB.progress = {} end
    ForeverSquadSyncDB.progress.played = {
        totalSeconds = total,
        levelSeconds = thisLevel or 0,
        seenAt = date("%Y-%m-%d %H:%M:%S"),
    }
end

local function BuildSpecSummary(talents)
    if type(talents) ~= "table" or type(talents.tabs) ~= "table" or #talents.tabs == 0 then
        return "Unspent"
    end
    local parts = {}
    local topName, topPts = nil, -1
    for _, tab in ipairs(talents.tabs) do
        local pts = tab.pointsSpent or 0
        table.insert(parts, tostring(pts))
        if pts > topPts then
            topPts = pts
            topName = tab.name
        end
    end
    if topPts <= 0 then
        return table.concat(parts, "/")
    end
    return string.format("%s(%s)", SanitizeField(topName, 12), table.concat(parts, "/"))
end

local function BuildProfSummary(professions)
    if type(professions) ~= "table" or #professions == 0 then return "" end
    local parts = {}
    for _, p in ipairs(professions) do
        table.insert(parts, string.format("%s:%d", SanitizeField(p.name, 14), p.rank or 0))
    end
    return table.concat(parts, ",")
end

local function BuildDirectPayload(peer)
    EnsureAccountDB()
    -- Guaranteed <= 240 bytes BEFORE transmission (no mid-field or mid-UTF-8 cut):
    -- P2|<tag:16>|<lvl:2>|<class:9>|<race:14>|<zone:22>|<spec:20>|<profs:56>|<mh:24>|<oh:22>
    -- Max fixed overhead = 12 bytes + 185 bytes fields = 197 bytes (< 240 byte budget).
    -- Character name & realm are NOT trusted from payload; receiver binds them to Blizzard's `sender`.
    return table.concat({
        "P2",
        SanitizeField(ForeverSquadSyncAccountDB.squadTag, 16),
        tostring(math.max(1, math.min(60, tonumber(peer.level) or 1))),
        SanitizeField(peer.classToken, 9),
        SanitizeField(peer.race, 14),
        SanitizeField(peer.zone, 22),
        SanitizeField(peer.spec, 20),
        SanitizeField(peer.profs, 56),
        SanitizeField(peer.mainHand, 24),
        SanitizeField(peer.offHand, 22),
    }, "|")
end

local function ParseDirectPayload(msg)
    if type(msg) ~= "string" or msg:sub(1, 3) ~= "P2|" then return nil end
    local fields = {}
    for part in (msg .. "|"):gmatch("(.-)|") do
        table.insert(fields, part)
    end
    if #fields < 10 then return nil end

    local lvl = tonumber(fields[3])
    if not lvl or lvl < 1 or lvl > 60 then return nil end
    local cls = fields[4]
    if not VALID_CLASSES[cls] then return nil end

    return {
        squadTag = SanitizeField(fields[2], 16),
        level = math.floor(lvl),
        classToken = cls,
        race = SanitizeField(fields[5], 14),
        zone = SanitizeField(fields[6], 22),
        spec = SanitizeField(fields[7], 20),
        profs = SanitizeField(fields[8], 56),
        mainHand = SanitizeField(fields[9], 24),
        offHand = SanitizeField(fields[10], 22),
    }
end

local function SnapshotCharacter()
    EnsureAccountDB()

    -- Class-agnostic player-readiness guard (works for casters & melee alike)
    local name = UnitName("player")
    local level = UnitLevel("player") or 0
    local hpMax = UnitHealthMax("player") or 0
    if not name or name == "" or name == "Unknown" or level <= 0 or hpMax <= 0 then
        return false
    end

    local realm = GetRealmName() or ""
    local _, classToken = UnitClass("player")
    local race, raceToken = UnitRace("player")
    local faction = UnitFactionGroup("player")
    local xp = UnitXP("player") or 0
    local xpMax = UnitXPMax("player") or 0
    local money = GetMoney() or 0
    local zone = GetZoneText() or ""
    local subZone = GetSubZoneText() or ""
    local bindLocation = GetBindLocation() or ""
    local guildName = SafeCall(GetGuildInfo, "player") or ""

    local stats = {}
    local statKeys = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }
    for i, key in ipairs(statKeys) do
        local base, effective, posBuff, negBuff = SafeCall(UnitStat, "player", i)
        stats[key] = {
            base = base or 0,
            effective = effective or 0,
            posBuff = posBuff or 0,
            negBuff = negBuff or 0,
        }
    end

    local _, effectiveArmor = SafeCall(UnitArmor, "player")
    local baseAP, posAP, negAP = SafeCall(UnitAttackPower, "player")
    local mhSpeed, ohSpeed = SafeCall(UnitAttackSpeed, "player")
    local minDmg, maxDmg = SafeCall(UnitDamage, "player")
    local baseDef, armorDef = SafeCall(UnitDefense, "player")

    local combat = {
        healthMax = hpMax,
        powerMax = UnitPowerMax("player") or 0,
        armor = effectiveArmor or 0,
        attackPower = (baseAP or 0) + (posAP or 0) + (negAP or 0),
        mainHandSpeed = mhSpeed or 0,
        offHandSpeed = ohSpeed or 0,
        damageMin = minDmg or 0,
        damageMax = maxDmg or 0,
        defense = (baseDef or 0) + (armorDef or 0),
        dodgeChance = SafeCall(GetDodgeChance) or 0,
        parryChance = SafeCall(GetParryChance) or 0,
        blockChance = SafeCall(GetBlockChance) or 0,
        shieldBlockValue = SafeCall(GetShieldBlock) or 0,
        critChance = SafeCall(GetCritChance) or 0,
        hitModifier = SafeCall(GetHitModifier) or 0,
        expertise = SafeCall(GetExpertise) or 0,
        meleeHaste = SafeCall(GetMeleeHaste) or SafeCall(GetHaste) or 0,
        rangedAttackPower = (SafeCall(UnitRangedAttackPower, "player")) or 0,
        rangedCritChance = SafeCall(GetRangedCritChance) or 0,
        spellCritChance = SafeCall(GetSpellCritChance, 2) or 0,
        healingBonus = SafeCall(GetSpellBonusHealing) or 0,
        manaRegen = SafeCall(GetManaRegen) or 0,
    }
    local spellPower = 0
    for school = 2, 7 do
        spellPower = math.max(spellPower, SafeCall(GetSpellBonusDamage, school) or 0)
    end
    combat.spellPower = spellPower

    local equipment = {}
    for _, slot in ipairs(EQUIP_SLOTS) do
        local link = GetInventoryItemLink("player", slot.id)
        if link then
            local itemID = GetInventoryItemID("player", slot.id)
            local itemName, _, quality, itemLevel, reqLevel, itemType, itemSubType = GetItemInfoCompat(link)
            local durability, durabilityMax = SafeCall(GetInventoryItemDurability, slot.id)
            local itemStats = (C_Item and SafeCall(C_Item.GetItemStats, link)) or SafeCall(GetItemStats, link)
            equipment[slot.name] = {
                slotId = slot.id,
                itemID = itemID,
                name = itemName or ExtractLinkName(link) or link,
                link = link,
                quality = quality,
                itemLevel = itemLevel,
                reqLevel = reqLevel,
                itemType = itemType,
                itemSubType = itemSubType,
                durability = durability,
                durabilityMax = durabilityMax,
                itemStats = type(itemStats) == "table" and itemStats or nil,
            }
        end
    end

    local talents = SnapshotTalents()
    local skills, professions = SnapshotSkills()
    local quests = SnapshotQuests()
    local spellbook = SnapshotSpellbook()
    -- Trainer visits are recorded separately (TRAINER_SHOW); carry them across full re-snapshots.
    local trainers = (type(ForeverSquadSyncDB) == "table" and type(ForeverSquadSyncDB.trainers) == "table")
        and ForeverSquadSyncDB.trainers or {}
    -- Recipe books (profession windows) and /played totals are also recorded by their own events.
    local recipes = (type(ForeverSquadSyncDB) == "table" and type(ForeverSquadSyncDB.recipes) == "table")
        and ForeverSquadSyncDB.recipes or {}
    local previousProgress = type(ForeverSquadSyncDB) == "table" and ForeverSquadSyncDB.progress or nil
    local nowUnix = time()

    ForeverSquadSyncDB = {
        schemaVersion = 3,
        addonVersion = ADDON_VERSION,
        exportedAt = date("%Y-%m-%d %H:%M:%S"),
        exportedUnix = nowUnix,
        character = {
            name = name,
            realm = realm,
            faction = faction,
            race = race,
            raceToken = raceToken,
            classToken = classToken,
            level = level,
            xp = xp,
            xpMax = xpMax,
            moneyCopper = money,
            zone = zone,
            subZone = subZone,
            bindLocation = bindLocation,
            guild = guildName,
        },
        stats = stats,
        combat = combat,
        equipment = equipment,
        talents = talents,
        skills = skills,
        quests = quests,
        spellbook = spellbook,
        trainers = trainers,
        recipes = recipes,
        currencies = Guarded(SnapshotCurrencies, {}),
        reputations = Guarded(SnapshotReputations, {}),
        auras = Guarded(SnapshotAuras, {}),
        progress = Guarded(function() return SnapshotProgress(previousProgress) end, {}),
        completedQuests = Guarded(SnapshotCompletedQuests, {}),
        ratings = Guarded(SnapshotRatings, {}),
        macros = Guarded(SnapshotMacros, {}),
        actionBars = Guarded(SnapshotActionBars, {}),
    }

    local normName, normRealm = NormalizeNameRealm(name, realm)
    local selfKey = string.format("%s-%s", normName, normRealm)
    ForeverSquadSyncAccountDB.peers[selfKey] = {
        ts = nowUnix,
        updatedAt = date("%Y-%m-%d %H:%M:%S"),
        name = normName,
        realm = normRealm,
        level = level,
        classToken = classToken or "",
        race = race or "",
        zone = zone,
        spec = BuildSpecSummary(talents),
        profs = BuildProfSummary(professions),
        mainHand = equipment.MainHand and equipment.MainHand.name or "",
        offHand = equipment.OffHand and equipment.OffHand.name or "",
        isSelf = true,
    }
    PrunePeers()
    return true
end

-- Runs a snapshot and, if it fails, records the error locally (WoW hides Lua errors by default),
-- so a broken snapshot is visible in /squadsync and in the exported file instead of failing silently.
local lastSnapshotError = nil
local function RunSnapshot()
    local ok, res = pcall(SnapshotCharacter)
    if ok then
        lastSnapshotError = nil
        return res
    end
    lastSnapshotError = SafeUtf8Truncate(tostring(res), 300)
    if type(ForeverSquadSyncDB) ~= "table" then ForeverSquadSyncDB = {} end
    ForeverSquadSyncDB.lastError = {
        at = date("%Y-%m-%d %H:%M:%S"),
        addonVersion = ADDON_VERSION,
        message = lastSnapshotError,
    }
    return false
end

local function BroadcastPartyOnly(isManual)
    EnsureAccountDB()
    if not ForeverSquadSyncAccountDB.syncEnabled then
        return false, "sync disabled (run /squadsync on)"
    end
    if not prefixRegistered then
        return false, "addon prefix not registered"
    end
    if not (C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function") then
        return false, "SendAddonMessage unavailable"
    end

    -- Party/Raid ONLY: zero guild spam, zero offline whisper errors, at most 1 packet per send
    local channel = nil
    if IsInRaid and IsInRaid() then
        channel = "RAID"
    elseif IsInGroup and IsInGroup() then
        channel = "PARTY"
    else
        return false, "not in party or raid"
    end

    local now = time()
    local cooldown = isManual and MANUAL_BROADCAST_COOLDOWN or AUTO_BROADCAST_COOLDOWN
    if (now - lastBroadcastTime) < cooldown then
        return false, "rate-limited"
    end

    local normName, normRealm = NormalizeNameRealm(UnitName("player"), GetRealmName())
    local selfKey = string.format("%s-%s", normName, normRealm)
    local selfPeer = ForeverSquadSyncAccountDB.peers[selfKey]
    if not selfPeer then
        return false, "no self snapshot"
    end

    local payload = BuildDirectPayload(selfPeer)
    local ok, sent = pcall(C_ChatInfo.SendAddonMessage, ADDON_PREFIX, payload, channel)
    if ok and sent ~= false then
        lastBroadcastTime = now
        return true, channel
    end
    return false, "send failed or throttled by client"
end

local function OnAddonMessage(prefix, msg, channel, sender)
    if prefix ~= ADDON_PREFIX then return end
    if channel ~= "PARTY" and channel ~= "RAID" then return end
    EnsureAccountDB()
    if not ForeverSquadSyncAccountDB.syncEnabled then return end

    local parsed = ParseDirectPayload(msg)
    if not parsed then return end

    -- Optional routing filter (not a secret): if squadTag is set, require exact match
    if ForeverSquadSyncAccountDB.squadTag ~= "" and parsed.squadTag ~= ForeverSquadSyncAccountDB.squadTag then
        return
    end

    -- Bind identity strictly to Blizzard's authoritative `sender` argument (prevents impersonation)
    local senderName, senderRealm = NormalizeNameRealm(sender, GetRealmName())
    local myName, myRealm = NormalizeNameRealm(UnitName("player"), GetRealmName())
    if senderName == "" or (senderName:lower() == myName:lower() and senderRealm:lower() == myRealm:lower()) then
        return
    end

    local nowUnix = time()
    local key = string.format("%s-%s", senderName, senderRealm)
    ForeverSquadSyncAccountDB.peers[key] = {
        ts = nowUnix,
        updatedAt = date("%Y-%m-%d %H:%M:%S", nowUnix),
        name = senderName,
        realm = senderRealm,
        level = parsed.level,
        classToken = parsed.classToken,
        race = parsed.race,
        zone = parsed.zone,
        spec = parsed.spec,
        profs = parsed.profs,
        mainHand = parsed.mainHand,
        offHand = parsed.offHand,
        via = channel,
        isSelf = false,
    }
    PrunePeers()
end

local function ScheduleSnapshot(alsoBroadcast)
    if alsoBroadcast then pendingBroadcast = true end
    if pendingSnapshotTimer then return end
    pendingSnapshotTimer = true
    local run = function()
        pendingSnapshotTimer = false
        local wantBroadcast = pendingBroadcast
        pendingBroadcast = false
        if RunSnapshot() and wantBroadcast then
            BroadcastPartyOnly(false)
        end
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(DEBOUNCE_SECONDS, run)
    else
        run()
    end
end

if C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
    local ok, res = pcall(C_ChatInfo.RegisterAddonMessagePrefix, ADDON_PREFIX)
    prefixRegistered = ok and (res ~= false)
end

-- Registering an event the client does not know raises an error on modern clients, which would abort
-- loading the whole file (and with it /squadsync). Register each event on its own, under pcall.
for _, event in ipairs({
    "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED",
    "SKILL_LINES_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "QUEST_LOG_UPDATE", "GROUP_ROSTER_UPDATE",
    "CHAT_MSG_ADDON", "SPELLS_CHANGED", "TRAINER_SHOW", "TRAINER_UPDATE",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TIME_PLAYED_MSG", "PLAYER_LOGOUT",
}) do
    pcall(frame.RegisterEvent, frame, event)
end

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
        return
    end
    if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        SnapshotTrainer()
        return
    end
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        pcall(SnapshotTradeSkill)
        return
    end
    if event == "TIME_PLAYED_MSG" then
        RecordPlayedTime(...)
        return
    end
    if event == "PLAYER_LOGOUT" then
        -- Fires on logout and /reload, right before SavedVariables are written: capture the freshest state.
        RunSnapshot()
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(3, function()
                if RunSnapshot() then BroadcastPartyOnly(false) end
            end)
        else
            if RunSnapshot() then BroadcastPartyOnly(false) end
        end
        return
    end
    if event == "GROUP_ROSTER_UPDATE" then
        if IsInGroup and IsInGroup() then
            ScheduleSnapshot(true)
        end
        return
    end
    local shouldBroadcast = (event == "PLAYER_LEVEL_UP" or event == "SKILL_LINES_CHANGED" or event == "PLAYER_EQUIPMENT_CHANGED")
    ScheduleSnapshot(shouldBroadcast)
end)

SLASH_SQUADSYNC1 = "/squadsync"
SLASH_SQUADSYNC2 = "/fss"
SlashCmdList["SQUADSYNC"] = function(input)
    EnsureAccountDB()
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()

    if cmd == "on" then
        ForeverSquadSyncAccountDB.syncEnabled = true
        print("|cff00ff00[ForeverSquadSync]|r Party/Raid sync ACTIVADO (opt-in, 1 paquete <=240B solo en Party/Raid).")
        if RunSnapshot() then BroadcastPartyOnly(true) end
        return
    end

    if cmd == "off" then
        ForeverSquadSyncAccountDB.syncEnabled = false
        print("|cffffff00[ForeverSquadSync]|r Party/Raid sync DESACTIVADO (modo 100% offline local).")
        return
    end

    if cmd == "tag" then
        ForeverSquadSyncAccountDB.squadTag = SanitizeField(arg, 16)
        ForeverSquadSyncAccountDB.peers = {}
        print("|cff00ff00[ForeverSquadSync]|r Tag de grupo: |cffffff00" .. (ForeverSquadSyncAccountDB.squadTag ~= "" and ForeverSquadSyncAccountDB.squadTag or "(ninguno)") .. "|r (cache de peers reiniciado).")
        return
    end

    if cmd == "clear" then
        ForeverSquadSyncAccountDB.peers = {}
        RunSnapshot()
        print("|cff00ff00[ForeverSquadSync]|r Cache de peers limpiado.")
        return
    end

    if cmd == "status" then
        PrunePeers()
        local count = 0
        for _ in pairs(ForeverSquadSyncAccountDB.peers) do count = count + 1 end
        print(string.format("|cff00ff00[ForeverSquadSync v" .. ADDON_VERSION .. "]|r Sync: %s | Tag: %s | Peers: %d",
            ForeverSquadSyncAccountDB.syncEnabled and "ON (Party/Raid)" or "OFF (local)",
            ForeverSquadSyncAccountDB.squadTag ~= "" and ForeverSquadSyncAccountDB.squadTag or "(ninguno)",
            count))
        for _, p in pairs(ForeverSquadSyncAccountDB.peers) do
            print(string.format("  - %s-%s (Lvl %d %s %s) | %s | %s",
                p.name or "?", p.realm or "", p.level or 0, p.race or "", p.classToken or "",
                p.profs ~= "" and p.profs or "sin profs", p.zone or ""))
        end
        return
    end

    local snapOk = RunSnapshot()
    local sentOk, reason = BroadcastPartyOnly(true)
    local qCount = ForeverSquadSyncDB and ForeverSquadSyncDB.quests and #ForeverSquadSyncDB.quests or 0
    local sCount = ForeverSquadSyncDB and ForeverSquadSyncDB.skills and #ForeverSquadSyncDB.skills or 0
    if lastSnapshotError then
        print("|cffff4040[ForeverSquadSync v" .. ADDON_VERSION .. "] Snapshot error:|r " .. lastSnapshotError)
    end
    print(string.format("|cff00ff00[ForeverSquadSync v" .. ADDON_VERSION .. "]|r Snapshot: %s (quests: %d, skills: %d) | Party sync: %s (%s). Haz |cffffff00/reload|r para grabar en disco.",
        snapOk and "OK" or "WAIT", qCount, sCount, sentOk and "ENVIADO" or "NO ENVIADO", tostring(reason)))
end
