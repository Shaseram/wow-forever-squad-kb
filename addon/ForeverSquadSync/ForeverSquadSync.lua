-- ForeverSquadSync v2.1.0: Read-only character snapshot & opt-in Party/Raid squad sync
-- for World of Warcraft: Forever (Interface 16001).
--
-- Design & Compliance Principles:
--   * Uses ONLY standard Blizzard UI AddOn APIs (C_Item, C_Traits, C_SkillInfo, C_QuestLog, C_ChatInfo).
--   * Zero memory access, zero combat automation, zero protected actions, zero visible chat messages.
--   * Local character export works offline with ZERO network traffic by default (`syncEnabled = false`).
--   * Squad sync is explicit OPT-IN (`/squadsync on`) and sends AT MOST ONE <=240-byte packet to
--     PARTY/RAID only (never blind GUILD spam, never offline WHISPER bursts, no cross-squad gossip).
--   * Authoritative sender binding: incoming peer entries are bound to Blizzard's `sender` argument,
--     strictly validated (class allowlist, level 1..60, safe characters), and bounded (max 25 peers).
--   * NEVER broadcasts gold, bank, bags, whispers, or account identifiers.

local addonName = ...
local frame = CreateFrame("Frame")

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

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h end
    return nil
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
    }

    local equipment = {}
    for _, slot in ipairs(EQUIP_SLOTS) do
        local link = GetInventoryItemLink("player", slot.id)
        if link then
            local itemID = GetInventoryItemID("player", slot.id)
            local itemName, _, quality, itemLevel, reqLevel, itemType, itemSubType = GetItemInfoCompat(link)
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
            }
        end
    end

    local talents = SnapshotTalents()
    local skills, professions = SnapshotSkills()
    local quests = SnapshotQuests()
    local nowUnix = time()

    ForeverSquadSyncDB = {
        schemaVersion = 2,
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
        if SnapshotCharacter() and wantBroadcast then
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

frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:RegisterEvent("CHARACTER_POINTS_CHANGED")
frame:RegisterEvent("TRAIT_CONFIG_UPDATED")
frame:RegisterEvent("SKILL_LINES_CHANGED")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterEvent("QUEST_LOG_UPDATE")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("CHAT_MSG_ADDON")

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(3, function()
                if SnapshotCharacter() then BroadcastPartyOnly(false) end
            end)
        else
            if SnapshotCharacter() then BroadcastPartyOnly(false) end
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
        if SnapshotCharacter() then BroadcastPartyOnly(true) end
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
        SnapshotCharacter()
        print("|cff00ff00[ForeverSquadSync]|r Cache de peers limpiado.")
        return
    end

    if cmd == "status" then
        PrunePeers()
        local count = 0
        for _ in pairs(ForeverSquadSyncAccountDB.peers) do count = count + 1 end
        print(string.format("|cff00ff00[ForeverSquadSync v2.1]|r Sync: %s | Tag: %s | Peers: %d",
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

    local snapOk = SnapshotCharacter()
    local sentOk, reason = BroadcastPartyOnly(true)
    local qCount = ForeverSquadSyncDB and ForeverSquadSyncDB.quests and #ForeverSquadSyncDB.quests or 0
    local sCount = ForeverSquadSyncDB and ForeverSquadSyncDB.skills and #ForeverSquadSyncDB.skills or 0
    print(string.format("|cff00ff00[ForeverSquadSync v2.1]|r Snapshot: %s (quests: %d, skills: %d) | Party sync: %s (%s). Haz |cffffff00/reload|r para grabar en disco.",
        snapOk and "OK" or "WAIT", qCount, sCount, sentOk and "ENVIADO" or "NO ENVIADO", tostring(reason)))
end
