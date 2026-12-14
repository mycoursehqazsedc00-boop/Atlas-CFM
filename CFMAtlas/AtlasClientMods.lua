---
--- AtlasClientMods.lua - Optional client DLL mod & ecosystem integrations for Atlas-CFM
---
--- Strictly Vanilla Lua 5.0 compatible. Every client mod API is feature-detected
--- at PLAYER_LOGIN and guarded with safe fallbacks so stock 1.12.1 clients run cleanly.
---
--- Supported optional mods:
---   - ClassicAPI (v1.25.2+): QueryQuestsCompleted, C_Item, C_AddOnProfiler, CopyToClipboard, GetCoinTextureString
---   - Nampower (v5.0.2+): GetItemIconTexture, GetItemStatsField, GetNampowerVersion
---   - SuperWoW: SUPERWOW_VERSION
---   - UnitXP SP3 (v94+): UnitXP("version", "tag")
---   - CNLocale: UnitXP("CNLocale", "copy", text) clipboard fallback
---   - Magnify / pfQuest: World Map focus & route bridge
---
--- @compatible World of Warcraft 1.12
---

local _G = getfenv()
AtlasCFM = _G.AtlasCFM or {}
AtlasCFM.ClientMods = AtlasCFM.ClientMods or {}

local CM = AtlasCFM.ClientMods

CM.mods = {
    classicAPI = false,
    classicAPIVersion = nil,
    nampower = false,
    nampowerVersion = nil,
    superWoW = false,
    superWoWVersion = nil,
    unitXP = false,
    unitXPVersion = nil,
    cnLocale = false,
    pfUI = false,
    pfQuest = false,
    magnify = false,
}

local function FormatDuration(seconds)
    if not seconds or seconds <= 0 then return nil end
    local days = math.floor(seconds / 86400)
    local hours = math.floor(math.mod(seconds, 86400) / 3600)
    local mins = math.floor(math.mod(seconds, 3600) / 60)
    if days > 0 then
        return string.format("%dd %dh", days, hours)
    elseif hours > 0 then
        return string.format("%dh %dm", hours, mins)
    else
        return string.format("%dm", mins)
    end
end

local function NormalizeIconPath(icon)
    if not icon or icon == "" then return nil end
    if string.find(icon, "\\", 1, true) then
        return icon
    end
    return "Interface\\Icons\\" .. icon
end

--- Detects installed client DLL mods and companion addons (safe to call at PLAYER_LOGIN)
function CM.Detect()
    -- ClassicAPI
    if CLASSIC_API_VERSION ~= nil then
        CM.mods.classicAPI = true
        CM.mods.classicAPIVersion = tostring(CLASSIC_API_VERSION)
    else
        CM.mods.classicAPI = false
        CM.mods.classicAPIVersion = nil
    end

    -- Nampower
    if type(GetNampowerVersion) == "function" then
        CM.mods.nampower = true
        local ok, maj, min, patch = pcall(GetNampowerVersion)
        if ok and maj then
            CM.mods.nampowerVersion = string.format("%s.%s.%s", tostring(maj), tostring(min or 0), tostring(patch or 0))
        else
            CM.mods.nampowerVersion = "installed"
        end
    else
        CM.mods.nampower = false
        CM.mods.nampowerVersion = nil
    end

    -- SuperWoW
    if SUPERWOW_VERSION ~= nil then
        CM.mods.superWoW = true
        CM.mods.superWoWVersion = tostring(SUPERWOW_VERSION)
    else
        CM.mods.superWoW = false
        CM.mods.superWoWVersion = nil
    end

    -- UnitXP SP3
    if type(UnitXP) == "function" and pcall(UnitXP, "nop", "nop") then
        CM.mods.unitXP = true
        local okTag, tag = pcall(UnitXP, "version", "tag")
        if okTag and tag and tag ~= "" then
            CM.mods.unitXPVersion = tostring(tag)
        else
            CM.mods.unitXPVersion = "installed"
        end
    else
        CM.mods.unitXP = false
        CM.mods.unitXPVersion = nil
    end

    -- CNLocale (detected conservatively via UnitXP function presence; tested on copy)
    CM.mods.cnLocale = (type(UnitXP) == "function")

    -- Companion addons
    CM.mods.pfUI = (IsAddOnLoaded and IsAddOnLoaded("pfUI")) and true or false
    CM.mods.pfQuest = (pfMap ~= nil or (IsAddOnLoaded and IsAddOnLoaded("pfQuest"))) and true or false
    CM.mods.magnify = (type(Magnify_FocusOnPoint) == "function" or (IsAddOnLoaded and IsAddOnLoaded("Magnify"))) and true or false
end

--- Fast item icon lookup using Nampower / ClassicAPI before falling back to GetItemInfo
function CM.GetItemIcon(itemID)
    if not itemID or itemID == 0 then return nil end

    -- 1. Nampower DBC/client memory lookup (instant even if not WDB-cached)
    if type(GetItemIconTexture) == "function" then
        local ok, tex = pcall(GetItemIconTexture, itemID)
        if ok and tex and tex ~= "" then
            return NormalizeIconPath(tex)
        end
    end

    -- 2. ClassicAPI C_Item.GetItemIconByID
    if C_Item and type(C_Item.GetItemIconByID) == "function" then
        local ok, tex = pcall(C_Item.GetItemIconByID, itemID)
        if ok and tex and tex ~= "" then
            return NormalizeIconPath(tex)
        end
    end

    -- 3. Stock Vanilla GetItemInfo
    local _, _, _, _, _, _, _, _, tex = GetItemInfo(itemID)
    return tex
end

--- Returns total owned count (bags + bank + equipped) via ClassicAPI C_Item.GetItemCount
function CM.GetItemOwnedCount(itemID)
    if not itemID or itemID == 0 then return nil end
    if C_Item and type(C_Item.GetItemCount) == "function" then
        local ok, count = pcall(C_Item.GetItemCount, itemID, true)
        if ok and type(count) == "number" and count > 0 then
            return count
        end
    end
    return nil
end

--- Returns vendor sell price in copper via ClassicAPI or Nampower
function CM.GetItemSellPrice(itemID)
    if not itemID or itemID == 0 then return nil end
    if C_Item and type(C_Item.GetItemSellPriceByID) == "function" then
        local ok, price = pcall(C_Item.GetItemSellPriceByID, itemID)
        if ok and type(price) == "number" and price > 0 then
            return price
        end
    end
    if type(GetItemStatsField) == "function" then
        local ok, price = pcall(GetItemStatsField, itemID, "sellPrice")
        if ok and type(price) == "number" and price > 0 then
            return price
        end
    end
    return nil
end

--- Formats copper amount using ClassicAPI GetCoinTextureString or plain g/s/c fallback
function CM.FormatMoney(copper)
    if not copper or copper <= 0 then return nil end
    if type(GetCoinTextureString) == "function" then
        local ok, str = pcall(GetCoinTextureString, copper)
        if ok and str and str ~= "" then
            return str
        end
    end
    local g = math.floor(copper / 10000)
    local s = math.floor(math.mod(copper, 10000) / 100)
    local c = math.mod(copper, 100)
    if g > 0 then
        return string.format("|cffffd700%dg|r |cffc7c7cf%ds|r |cffeda55f%dc|r", g, s, c)
    elseif s > 0 then
        return string.format("|cffc7c7cf%ds|r |cffeda55f%dc|r", s, c)
    end
    return string.format("|cffeda55f%dc|r", c)
end

--- Returns item set progress string if item belongs to an equipment set (ClassicAPI)
function CM.GetItemSetProgress(itemID)
    if not itemID or itemID == 0 then return nil end
    if not (C_Item and type(C_Item.GetItemSetIDByID) == "function" and type(C_Item.GetItemSetInfo) == "function") then
        return nil
    end
    local okId, setID = pcall(C_Item.GetItemSetIDByID, itemID)
    if not okId or not setID or setID == 0 then return nil end

    local okInfo, info = pcall(C_Item.GetItemSetInfo, setID)
    if okInfo and type(info) == "table" and info.name then
        local totalPieces = info.items and table.getn(info.items) or 0
        if totalPieces > 0 and type(C_Item.GetItemCount) == "function" then
            local ownedPieces = 0
            for i = 1, totalPieces do
                local pieceID = info.items[i]
                if pieceID then
                    local okC, cnt = pcall(C_Item.GetItemCount, pieceID, true)
                    if okC and type(cnt) == "number" and cnt > 0 then
                        ownedPieces = ownedPieces + 1
                    end
                end
            end
            return string.format("%s (%d/%d owned)", info.name, ownedPieces, totalPieces)
        end
        return info.name
    end
    return nil
end

--- Enriches AtlasCFM tooltips with Owned count, Set progress, and Vendor price (when not already at vendor)
function CM.ExtendItemTooltip(tooltip, itemID)
    if not tooltip or not itemID or itemID == 0 then return end
    local added = false

    -- 1. Owned count (bags + bank + equipped)
    local owned = CM.GetItemOwnedCount(itemID)
    if owned and owned > 0 then
        tooltip:AddLine("|cff00ff00Owned:|r |cffffffff" .. owned .. "|r")
        added = true
    end

    -- 2. Equipment set progress
    local setProgress = CM.GetItemSetProgress(itemID)
    if setProgress then
        tooltip:AddLine("|cff00ccffSet:|r |cffffffff" .. setProgress .. "|r")
        added = true
    end

    -- 3. Vendor sell price (only on AtlasCFM tooltips or ItemRefTooltip to avoid duplicating Merchant/Bagshui prices)
    local ttName = tooltip:GetName()
    if ttName == "AtlasCFMLootTooltip" or ttName == "AtlasCFMLootTooltip2" or ttName == "ItemRefTooltip" then
        local price = CM.GetItemSellPrice(itemID)
        if price and price > 0 then
            local moneyStr = CM.FormatMoney(price)
            if moneyStr then
                tooltip:AddDoubleLine("|cff9d9d9dSell Price:|r", moneyStr)
                added = true
            end
        end
    end

    if added then
        tooltip:Show()
    end
end

--- Copies text to OS clipboard via ClassicAPI CopyToClipboard or CNLocale fallback
function CM.CopyText(text)
    if not text or text == "" then return false end
    if type(CopyToClipboard) == "function" then
        local ok = pcall(CopyToClipboard, text)
        if ok then return true end
    end
    if type(UnitXP) == "function" then
        local ok, res = pcall(UnitXP, "CNLocale", "copy", text)
        if ok and res then return true end
    end
    return false
end

--- Copies the currently viewed Atlas map/boss or WishList to clipboard
function CM.CopyCurrentContext()
    local lines = {}
    if AtlasCFMLootItemsFrame and AtlasCFMLootItemsFrame:IsVisible() and AtlasCFMLootItemsFrame.StoredElement == "WishList" then
        if AtlasCFMCharDB and AtlasCFMCharDB.WishList then
            table.insert(lines, "Atlas-CFM WishList:")
            for i = 1, table.getn(AtlasCFMCharDB.WishList) do
                local v = AtlasCFMCharDB.WishList[i]
                if v then
                    local id = v.id or v[1]
                    local name = id and GetItemInfo(id)
                    table.insert(lines, "- " .. (name or ("ID " .. tostring(id))))
                end
            end
        end
    else
        local dd = AtlasCFM.DropDowns and AtlasCFMOptions and AtlasCFM.DropDowns[AtlasCFMOptions.AtlasType]
        local zoneKey = dd and dd[AtlasCFMOptions.AtlasZone]
        local inst = zoneKey and AtlasCFM.InstanceData and AtlasCFM.InstanceData[zoneKey]
        if inst and inst.Name then
            local header = inst.Name
            if AtlasCFMLootItemsFrame and AtlasCFMLootItemsFrame:IsVisible() and AtlasCFMLootItemsFrame.StoredElement then
                header = header .. " - " .. tostring(AtlasCFMLootItemsFrame.StoredElement)
            end
            table.insert(lines, header)
        end
    end

    if table.getn(lines) == 0 then
        PrintA("Nothing to copy. Open an Atlas map or WishList first.")
        return
    end

    local payload = table.concat(lines, "\n")
    if CM.CopyText(payload) then
        PrintA("Copied to clipboard (" .. table.getn(lines) .. " line(s)).")
    else
        PrintA("Clipboard copy requires ClassicAPI or CNLocale.")
    end
end

--- Returns a colored "[Saved Xd Yh]" lockout tag if the player is saved to this raid
function CM.GetRaidLockoutTag(zoneName)
    if not zoneName or zoneName == "" or type(GetNumSavedInstances) ~= "function" then
        return nil
    end
    local numSaved = GetNumSavedInstances() or 0
    if numSaved == 0 then return nil end

    local lowerTarget = string.lower(zoneName)
    for i = 1, numSaved do
        local instName, _, resetSeconds = GetSavedInstanceInfo(i)
        if instName and resetSeconds and resetSeconds > 0 then
            local lowerSaved = string.lower(instName)
            if lowerSaved == lowerTarget or string.find(lowerTarget, lowerSaved, 1, true) or string.find(lowerSaved, lowerTarget, 1, true) then
                local dur = FormatDuration(resetSeconds)
                if dur then
                    return " |cffff4444[Saved " .. dur .. "]|r"
                end
            end
        end
    end
    return nil
end

--- Bridges Atlas entrance click with Magnify zoom & pfQuest route arrow when installed
function CM.FocusWorldMapPin(continent, zoneIndex, x, y, title)
    if not x or not y then return end
    -- Magnify auto-zoom/center
    if type(Magnify_FocusOnPoint) == "function" then
        pcall(Magnify_FocusOnPoint, x, y)
    end
    -- pfQuest route arrow (optional)
    if pfMap and pfMap.AddNode and pfMap.GetMapIDByName and continent and zoneIndex and zoneIndex > 0 then
        local zones = { GetMapZones(continent) }
        local zoneName = zones[zoneIndex]
        if zoneName then
            local okId, mapID = pcall(pfMap.GetMapIDByName, pfMap, zoneName)
            if okId and mapID then
                local node = {
                    addon = "ATLASCFM",
                    zone = mapID,
                    x = x * 100,
                    y = y * 100,
                    title = title or zoneName,
                    description = "Atlas-CFM Dungeon Entrance",
                    texture = "Interface\\AddOns\\Atlas-CFM\\Images\\Markers\\dungeon",
                    layer = 5,
                }
                if pfMap.DeleteNode then
                    pcall(pfMap.DeleteNode, pfMap, "ATLASCFM")
                end
                pcall(pfMap.AddNode, pfMap, node)
                if pfQuest and pfQuest.route and pfQuest.route.SetTarget then
                    pcall(pfQuest.route.SetTarget, node)
                end
            end
        end
    end
end

--- ClassicAPI instant quest completion sync (with stock .queststatus fallback)
local questSyncPending = false
local questSyncVerbose = false

local function ApplyCompletedQuestMap(completedTable)
    if type(completedTable) ~= "table" or not AtlasCFM.Quest or not AtlasCFM.Quest.MarkQuestCompleteByID then
        return 0
    end
    local count = 0
    local needsUIUpdate = false
    for qID, isDone in pairs(completedTable) do
        local numID = tonumber(qID)
        if numID and isDone then
            count = count + 1
            if AtlasCFM.Quest.MarkQuestCompleteByID(numID, true) then
                needsUIUpdate = true
            end
        end
    end
    if needsUIUpdate and AtlasCFM.Quest.SetQuestButtons then
        AtlasCFM.Quest.SetQuestButtons()
    end
    return count
end

function CM.SyncCompletedQuests(verbose)
    questSyncVerbose = verbose and true or false
    if type(QueryQuestsCompleted) == "function" and type(GetQuestsCompleted) == "function" then
        questSyncPending = true
        pcall(QueryQuestsCompleted)
        return true
    end
    -- Fallback for non-ClassicAPI clients (only on explicit user click)
    if verbose then
        SendChatMessage(".queststatus")
    end
    return false
end

--- Prints detected client mods status (/atlascfm mods)
function CM.PrintModsStatus()
    CM.Detect()
    local m = CM.mods
    local function fmt(flag, ver)
        if flag then
            return "|cff00ff00ON|r" .. (ver and (" (" .. ver .. ")") or "")
        end
        return "|cff888888off|r"
    end
    PrintA("Client Mods & Integrations:")
    PrintA("  ClassicAPI: " .. fmt(m.classicAPI, m.classicAPIVersion) .. " | Nampower: " .. fmt(m.nampower, m.nampowerVersion))
    PrintA("  SuperWoW: " .. fmt(m.superWoW, m.superWoWVersion) .. " | UnitXP SP3: " .. fmt(m.unitXP, m.unitXPVersion))
    PrintA("  pfUI: " .. fmt(m.pfUI) .. " | pfQuest: " .. fmt(m.pfQuest) .. " | Magnify: " .. fmt(m.magnify))
end

--- Prints addon memory and CPU usage (/atlascfm perf)
function CM.PrintPerfStatus()
    local addonName = "Atlas-CFM"
    local memText = "N/A"
    if type(UpdateAddOnMemoryUsage) == "function" and type(GetAddOnMemoryUsage) == "function" then
        pcall(UpdateAddOnMemoryUsage)
        local ok, kb = pcall(GetAddOnMemoryUsage, addonName)
        if ok and type(kb) == "number" then
            if kb >= 1024 then
                memText = string.format("%.2f MB (%.0f KB)", kb / 1024, kb)
            else
                memText = string.format("%.1f KB", kb)
            end
        end
    end

    local cpuText = "N/A"
    if C_AddOnProfiler and type(C_AddOnProfiler.GetAddOnMetric) == "function" then
        local okCur, curMs = pcall(C_AddOnProfiler.GetAddOnMetric, addonName, 1)
        local okPeak, peakMs = pcall(C_AddOnProfiler.GetAddOnMetric, addonName, 4)
        if okCur and type(curMs) == "number" then
            cpuText = string.format("avg %.3f ms | peak %.3f ms", curMs, (okPeak and type(peakMs) == "number") and peakMs or 0)
        end
    end

    local indexed = (AtlasCFM.DataIndex and AtlasCFM.DataIndex.isIndexed) and "|cff00ff00ready|r" or "|cffffcc00building|r"
    PrintA("Performance — Memory: " .. memText .. " | CPU: " .. cpuText .. " | DataIndex: " .. indexed)
end

-- Event driver: PLAYER_LOGIN mod detection + silent quest sync + QUEST_QUERY_COMPLETE
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("QUEST_QUERY_COMPLETE")
eventFrame:SetScript("OnEvent", function()
    if event == "PLAYER_LOGIN" then
        CM.Detect()
        -- Request raid lockout info once on login so [Saved] tags are immediately ready
        if type(RequestRaidInfo) == "function" then
            pcall(RequestRaidInfo)
        end
        -- Silent background quest sync via ClassicAPI (zero chat spam)
        if type(QueryQuestsCompleted) == "function" and type(GetQuestsCompleted) == "function" then
            CM.SyncCompletedQuests(false)
        end
    elseif event == "QUEST_QUERY_COMPLETE" then
        if questSyncPending and type(GetQuestsCompleted) == "function" then
            questSyncPending = false
            local ok, tbl = pcall(GetQuestsCompleted)
            if ok and type(tbl) == "table" then
                local total = ApplyCompletedQuestMap(tbl)
                if questSyncVerbose then
                    PrintA("Synced " .. total .. " completed quests from server.")
                end
            end
            questSyncVerbose = false
        end
    end
end)
