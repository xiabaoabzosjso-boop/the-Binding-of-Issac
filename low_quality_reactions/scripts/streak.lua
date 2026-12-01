local C = include("scripts.constants")
local Streak = {}
Streak.__index = Streak

local P = PlayerType
local LAZARUS = {[P.PLAYER_LAZARUS_B] = true, [P.PLAYER_LAZARUS2_B] = true}
local SPLIT_FORMS = {
    [P.PLAYER_LAZARUS_B] = "lazarus", [P.PLAYER_LAZARUS2_B] = "lazarus",
    [P.PLAYER_THEFORGOTTEN] = "forgotten", [P.PLAYER_THESOUL] = "forgotten",
    [P.PLAYER_THEFORGOTTEN_B] = "forgotten_b", [P.PLAYER_THESOUL_B] = "forgotten_b",
}

local function record()
    return {badStreakCount = 0, seenPedestals = {}}
end

local function trim(seen, roomPrefix)
    local keys = {}
    for key in pairs(seen) do keys[#keys + 1] = key end
    if #keys <= C.STREAK_RECORD_LIMIT then return end
    local function priority(key)
        if key:sub(-1) == "|" then return 2 end
        return roomPrefix and key:sub(1, #roomPrefix) == roomPrefix and 1 or 0
    end
    table.sort(keys, function(a, b)
        local left, right = priority(a), priority(b)
        if left ~= right then return left > right end
        return a < b
    end)
    for i = C.STREAK_RECORD_LIMIT + 1, #keys do seen[keys[i]] = nil end
end

function Streak.read(data)
    local records = {}
    if type(data) ~= "table" then return records end
    for slot, saved in pairs(data) do
        if type(slot) == "string" and #slot <= 32 and type(saved) == "table" then
            local entry = record()
            local count = saved.badStreakCount
            count = type(count) == "number" and math.tointeger(count) or 0
            entry.badStreakCount = math.max(0, math.min(count or 0, 0x7fffffff))
            if type(saved.seenPedestals) == "table" then
                for key, id in pairs(saved.seenPedestals) do
                    if type(key) == "string" and #key <= 240 then
                        local room = key:match("^([^|]+|)")
                        if room and (C.validCollectible(id) or (id == 0 and key == room)) then
                            entry.seenPedestals[key] = id
                            entry.seenPedestals[room] = 0
                        end
                    end
                end
                trim(entry.seenPedestals)
            end
            records[slot] = entry
        end
    end
    return records
end

local function copyRecords(records)
    local copy = {}
    for slot, entry in pairs(records) do
        local clone = record()
        clone.badStreakCount = entry.badStreakCount
        for key, id in pairs(entry.seenPedestals) do clone.seenPedestals[key] = id end
        copy[slot] = clone
    end
    return copy
end

function Streak.new()
    return setmetatable({}, Streak)
end

function Streak:bind(run)
    if self.run == run then return end
    self.run, self.slots, self.owners, self.ownerEntities, self.rerolls = run, {}, {}, {}, {}
    self.entrySnapshot = nil
end

function Streak:beforeRoom(run, floorKey, snapshot)
    self:bind(run)
    if snapshot then
        run.badStreaks, run.streakFloor = copyRecords(snapshot.records), snapshot.floor
        self.entrySnapshot = snapshot
    else
        self.entrySnapshot = {records = copyRecords(run.badStreaks), floor = run.streakFloor}
    end
    if run.streakFloor == floorKey then return end
    local prefix = floorKey .. ":"
    for _, entry in pairs(run.badStreaks) do
        for key in pairs(entry.seenPedestals) do
            if key:sub(1, #prefix) ~= prefix then entry.seenPedestals[key] = nil end
        end
    end
    run.streakFloor = floorKey
end

function Streak:restoreEntry(snapshot)
    if type(snapshot) ~= "table" or type(snapshot.records) ~= "table" then return end
    local floor = snapshot.floor
    if floor ~= nil and (type(floor) ~= "string" or #floor > 100) then return end
    self.entrySnapshot = {records = Streak.read(snapshot.records), floor = floor}
end

local function controllerSlot(entry)
    local controller = entry.player.ControllerIndex
    if type(controller) == "number" and controller >= 0 then return controller + 1 end
    return entry.order
end

local function playerSlot(entry)
    local slot, family = controllerSlot(entry), SPLIT_FORMS[entry.kind]
    local other = entry.other
    if family then
        if other and SPLIT_FORMS[other.kind] == family then slot = math.min(slot, controllerSlot(other)) end
        return slot .. ":" .. entry.kind
    end
    if other and ((entry.kind == P.PLAYER_JACOB and other.kind == P.PLAYER_ESAU)
        or (entry.kind == P.PLAYER_ESAU and other.kind == P.PLAYER_JACOB)) then
        return math.min(slot, controllerSlot(other)) .. ":" .. entry.kind
    end
    return tostring(slot)
end

function Streak:retainPlayers(players)
    local present = {}
    for _, entry in ipairs(players) do present[entry.key] = true end
    for slot, key in pairs(self.ownerEntities) do
        if not present[key] then
            self.slots[self.owners[slot]] = nil
            self.owners[slot], self.ownerEntities[slot] = nil, nil
        end
    end
end

function Streak:slot(entry)
    local actor = entry.key
    if SPLIT_FORMS[entry.kind] then actor = actor .. ":" .. entry.kind end
    local known = self.slots[actor]
    if known then return known end

    local preferred = playerSlot(entry)
    local slot, suffix = preferred, 1
    local other = entry.other
    if other and LAZARUS[entry.kind] and LAZARUS[other.kind] then
        local former = other.key .. ":" .. entry.kind
        if self.owners[slot] == former then
            self.owners[slot], self.slots[former] = nil, nil
        end
    end
    while self.owners[slot] do
        suffix = suffix + 1
        slot = preferred .. "." .. suffix
    end
    self.slots[actor], self.owners[slot], self.ownerEntities[slot] = slot, actor, entry.key
    return slot
end

function Streak:records(slots)
    local records = {}
    for _, slot in ipairs(slots) do
        local entry = self.run.badStreaks[slot]
        if not entry then
            entry = record()
            self.run.badStreaks[slot] = entry
        end
        records[#records + 1] = entry
    end
    return records
end

local function clearRoom(entry, prefix)
    if not entry or entry.seenPedestals[prefix] == nil then return end
    for key in pairs(entry.seenPedestals) do
        if key:sub(1, #prefix) == prefix then entry.seenPedestals[key] = nil end
    end
end

local function seenBy(records, key)
    for _, entry in ipairs(records) do
        if entry.seenPedestals[key] ~= nil then return true end
    end
    return false
end

local function resetRoomEntries(run, slots, prefix)
    for _, peer in ipairs(slots) do
        local entry = run.badStreaks[peer]
        if entry then entry.badStreakCount = 0 end
        clearRoom(entry, prefix)
    end
end

local function incrementAll(records)
    local highest = 0
    for _, entry in ipairs(records) do
        if entry.badStreakCount > highest then highest = entry.badStreakCount end
    end
    local nextCount = math.min(0x7fffffff, highest + 1)
    for _, entry in ipairs(records) do entry.badStreakCount = nextCount end
end

function Streak:observe(slot, peers, observation, target)
    local entry = self.run.badStreaks[slot]
    local prefix = observation.roomKey .. "|"
    local slots = peers or {slot}
    if observation.hasGood then
        resetRoomEntries(self.run, slots, prefix)
        return 0
    end
    if not target or observation.status ~= "low" or observation.rotation then
        return entry and entry.badStreakCount or 0
    end

    local records = self:records(slots)
    entry = self.run.badStreaks[slot]
    local event, rerolled = observation.event, observation.rerolled
    local newDiscovery = not event and not seenBy(records, prefix)
    local confirmedReroll = false
    for _, item in ipairs(observation.items) do
        if rerolled and rerolled[item.key] == item.id then
            confirmedReroll = true
            break
        end
    end
    local counted = false
    for index, peer in ipairs(records) do
        local seen = peer.seenPedestals
        local added = seen[prefix] == nil
        seen[prefix] = 0
        for _, item in ipairs(observation.items) do
            local key = prefix .. item.seed
            added = added or seen[key] == nil
            seen[key] = item.id
        end
        if added then trim(seen, prefix) end
        if event and confirmedReroll then
            local peerSlot = slots[index]
            counted = counted or self.rerolls[peerSlot] == event
            self.rerolls[peerSlot] = event
        end
    end
    if newDiscovery or (event and confirmedReroll and not counted) then incrementAll(records) end
    return entry.badStreakCount
end

function Streak:reveal(slot, peers, roomKey, seed, id, high)
    local prefix = roomKey .. "|"
    local slots = peers or {slot}
    if high then
        resetRoomEntries(self.run, slots, prefix)
        return
    end
    local key = prefix .. tostring(seed or ("id:" .. tostring(id)))
    local records = self:records(slots)
    local fresh = not seenBy(records, key)
    for _, entry in ipairs(records) do
        entry.seenPedestals[key], entry.seenPedestals[prefix] = id, 0
        trim(entry.seenPedestals, prefix)
    end
    if fresh then incrementAll(records) end
end

return Streak
