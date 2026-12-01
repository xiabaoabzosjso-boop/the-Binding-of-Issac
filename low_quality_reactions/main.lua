local C = include("scripts.constants")
local Config = include("scripts.config")
local Detector = include("scripts.detector")
local Classifier = include("scripts.classifier")
local Renderer = include("scripts.renderer")
local Acting = include("scripts.acting")

local mod = RegisterMod(C.MOD_NAME, 1)
local game = Game()
local itemConfig = Isaac.GetItemConfig()
local config = Config.new(mod)
local detector = Detector.new(itemConfig)
local classifier = Classifier.new()
local renderer = Renderer.new()
local acting = Acting.new(game, itemConfig)
local run, roomKey
local frame, handledEvent, roomVisit = 0, 0, 0
local flip = false
local beforeHourGlass, pendingRewind
local HOUR_GLASS_TRANSITION_FRAMES = 60
local infinityUses = {}

local T = PlayerType
local lazarus = {[T.PLAYER_LAZARUS_B] = true, [T.PLAYER_LAZARUS2_B] = true}
local forgotten = {[T.PLAYER_THEFORGOTTEN] = true, [T.PLAYER_THESOUL] = true}
local function collectPlayers()
    local players, found = {}, {}
    local function add(player, listed)
        if not player or not player:Exists() then return end
        local key = C.entityKey(player)
        if found[key] then return found[key] end

        local entry = {
            player = player, key = key, kind = player:GetPlayerType(),
            listed = listed, order = #players + 1,
            alive = player.Visible and not player:IsDead() and not player:IsCoopGhost(),
        }
        players[#players + 1] = entry
        found[key] = entry
        return entry
    end

    for index = 0, game:GetNumPlayers() - 1 do add(Isaac.GetPlayer(index), true) end
    local baseCount = #players
    for i = 1, baseCount do
        local entry = players[i]
        local partner = entry.player:GetOtherTwin()
        if forgotten[entry.kind] then partner = partner or entry.player:GetSubPlayer() end
        local other = add(partner, false)
        if other and other ~= entry then
            entry.other = other
            other.other = entry
        end
    end

    for _, entry in ipairs(players) do
        local kind, other = entry.kind, entry.other
        local eligible = entry.alive
        if kind == T.PLAYER_THEFORGOTTEN_B then
            eligible = false
        elseif other and ((lazarus[kind] and lazarus[other.kind])
            or (forgotten[kind] and forgotten[other.kind])) then
            if other.alive then
                local controls, otherControls = entry.player.ControlsEnabled, other.player.ControlsEnabled
                if controls ~= otherControls then
                    eligible = eligible and controls
                else
                    eligible = eligible and entry.order < other.order
                end
            end
        elseif lazarus[kind] then
            eligible = eligible and entry.listed
        end
        entry.eligible = eligible
        entry.allowed = eligible and (kind ~= T.PLAYER_CAIN_B or config.settings.enableTaintedCain)
        local queue = entry.player.QueuedItem
        entry.queued = queue ~= nil and queue.Item ~= nil
        entry.queuedId = C.queuedCollectibleId(queue and queue.Item)
    end
    return players
end

local function roomIdentity(level, room)
    local stageType, roomType = level:GetStageType(), room:GetType()
    local floorKey = table.concat({run.seed, level:GetStage(), stageType, level:GetDungeonPlacementSeed()}, ":")
    local desc = level:GetCurrentRoomDesc()
    local data = desc and desc.Data
    local key = table.concat({
        floorKey, room:IsMirrorWorld() and 1 or 0,
        desc and desc.ListIndex or -1, desc and desc.SafeGridIndex or level:GetCurrentRoomIndex(),
        roomType, data and data.Variant or -1, data and data.Subtype or -1,
        room:GetSpawnSeed(), room:GetDecorationSeed(),
    }, ":")
    return key, floorKey, roomType, stageType
end

local function rememberGlasses(players, floorKey)
    if run.glassesFloors[floorKey] then return end
    for _, entry in ipairs(players) do
        if entry.player:HasTrinket(TrinketType.TRINKET_BROKEN_GLASSES) then
            run.glassesFloors[floorKey] = true
            return
        end
    end
end

local function clearRoom(players, key, floorKey, newRun, resume)
    local rewind = not newRun and pendingRewind
    acting:reset(players)
    if run and key then
        acting.streaks:beforeRoom(run, floorKey, rewind and rewind.snapshot)
    else
        acting.streaks:bind(nil)
    end
    renderer:reset(players, newRun)
    if newRun then
        detector:clearRotation()
        classifier:reset()
        if resume then
            detector:restoreRotation(resume.rotation, floorKey)
            if resume.room == key then acting.streaks:restoreEntry(resume.streak) end
        end
    elseif rewind then
        if roomKey then
            detector:clearRotation(roomKey)
            classifier:reset(roomKey)
        end
        if key and key ~= roomKey then
            detector:clearRotation(key)
            classifier:reset(key)
        end
    end
    detector:reset(key)
    roomKey, handledEvent = key, 0
    roomVisit = roomVisit + 1
    flip, pendingRewind = false, nil
    infinityUses = {}
end

local function roomContext(players)
    local level, room = game:GetLevel(), game:GetRoom()
    local key, floorKey, roomType, stageType = roomIdentity(level, room)
    rememberGlasses(players, floorKey)
    local rotation = false
    for _, entry in ipairs(players) do
        local player = entry.player
        rotation = rotation or entry.kind == T.PLAYER_ISAAC_B
            or player:HasCollectible(CollectibleType.COLLECTIBLE_GLITCHED_CROWN)
            or player:HasCollectible(CollectibleType.COLLECTIBLE_BINGE_EATER)
    end
    return {
        key = key, floorKey = floorKey, room = room, frame = frame, roomType = roomType, stageType = stageType,
        curses = level:GetCurses(), diceUsed = roomType == RoomType.ROOM_DICE and room:IsSacrificeDone(),
        players = players, knownRotation = rotation, glassesRisk = run.glassesFloors[floorKey] == true,
    }
end

local function closestDistance(entry, items)
    local pos = entry.player.Position
    local nearest = math.huge
    for _, item in ipairs(items) do
        local dx, dy = pos.X - item.x, pos.Y - item.y
        nearest = math.min(nearest, dx * dx + dy * dy)
    end
    return nearest
end

local function choosePlayers(players, items)
    local targets, closest, shortest = {}, nil, math.huge
    local nearLimit = C.NEAR_DISTANCE * C.NEAR_DISTANCE
    for _, entry in ipairs(players) do
        if entry.allowed and not entry.queued then
            local distance = closestDistance(entry, items)
            if config.settings.multiplayerMode == "ALL" then
                targets[entry.key] = {near = distance < nearLimit}
            elseif distance < shortest then
                closest, shortest = entry.key, distance
            end
        end
    end
    if closest then targets[closest] = {near = shortest < nearLimit} end
    return targets
end

local function enterRoom(newRun, resume)
    local players = collectPlayers()
    if not run then
        clearRoom(players, nil, nil, newRun)
        return
    end
    local ctx = roomContext(players)
    clearRoom(players, ctx.key, ctx.floorKey, newRun, resume)
    local settings = config.settings
    if acting:enabled(settings) and not acting.finished then
        local observation = detector:initialObservation(ctx, settings)
        local targets = observation.status == "low" and choosePlayers(players, observation.items) or {}
        acting:decorate(players, targets, observation, settings, run)
    end
end

local function playRoomSound(emotion, newEvent)
    local first = run.roomSounds[roomKey] == nil
    if not first and not newEvent then return end
    if first then run.roomSounds[roomKey] = "skipped" end

    local settings = config.settings
    if settings.enableSfx and (first or run.cooldown == 0) and renderer:play(emotion, settings.sfxVolume) then
        run.roomSounds[roomKey] = "played"
        run.cooldown = C.SOUND_COOLDOWN
    end
end

local function onUpdate()
    if not run or game:IsPaused() or acting.finished then return end
    frame = frame + 1
    if beforeHourGlass and frame - beforeHourGlass.frame > HOUR_GLASS_TRANSITION_FRAMES then beforeHourGlass = nil end
    if pendingRewind and frame - pendingRewind.frame > HOUR_GLASS_TRANSITION_FRAMES then pendingRewind = nil end
    if run.cooldown > 0 then run.cooldown = run.cooldown - 1 end
    if ModConfigMenu and not config.mcm then config:registerMcm() end

    local players = collectPlayers()
    local settings = config.settings
    if not settings.enabled then
        acting:reset(players)
        detector:suspend(roomKey)
        if roomKey then classifier:reset(roomKey) end
        renderer:update(players, {}, "disabled", C.EMOTION.NONE, settings)
        return
    end

    local ctx = roomContext(players)
    if roomKey ~= ctx.key then clearRoom(players, ctx.key, ctx.floorKey) end
    ctx.flipped = flip
    local observation = detector:scan(ctx, settings)
    flip = false
    local emotion, event = classifier:choose(observation, settings)
    local newEvent = event ~= nil and event > handledEvent
    if observation.event and observation.event > handledEvent then handledEvent = observation.event end
    local targets = {}
    if emotion ~= C.EMOTION.NONE then targets = choosePlayers(players, observation.items) end
    local cue, newReveal = acting:decorate(players, targets, observation, settings, run)
    cue = cue or emotion
    if renderer:update(players, targets, observation.status, emotion, settings) and cue ~= C.EMOTION.NONE then
        playRoomSound(cue, newEvent or newReveal)
    end
end

local function actorKey(player)
    if player and player:Exists() then return C.entityKey(player) end
    return "none"
end

local function noteSource(source, flags)
    if not run or not config.settings.enabled or pendingRewind or flip then return end
    if ((flags or 0) & UseFlag.USE_CARBATTERY) ~= 0 then return end
    local key = roomIdentity(game:GetLevel(), game:GetRoom())
    detector:signal(key, frame, source)
end

-- 原版 D Infinity 会调用实际骰子的使用回调。由内层道具 ID 判定模式。
mod:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, function(_, _, _, player)
    if run then infinityUses[actorKey(player)] = frame end
end, CollectibleType.COLLECTIBLE_D_INFINITY)

local function hourGlassOrigin()
    return {frame = frame, visit = roomVisit, snapshot = acting.streaks.entrySnapshot}
end

mod:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, function()
    if run then beforeHourGlass = hourGlassOrigin() end
end, CollectibleType.COLLECTIBLE_GLOWING_HOUR_GLASS)

mod:AddCallback(ModCallbacks.MC_USE_ITEM, function(_, id, _, player, flags)
    if not run then return end
    if id == CollectibleType.COLLECTIBLE_GLOWING_HOUR_GLASS then
        pendingRewind = beforeHourGlass or hourGlassOrigin()
        beforeHourGlass = nil
        if pendingRewind.visit ~= roomVisit then enterRoom() end
    elseif id == CollectibleType.COLLECTIBLE_FLIP then
        flip = true
    elseif C.REROLL_ITEMS[id] then
        local actor = actorKey(player)
        local source = infinityUses[actor] == frame and "infinity" or "item"
        noteSource(source .. ":" .. id .. ":" .. actor, flags)
    end
end)

mod:AddCallback(ModCallbacks.MC_USE_CARD, function(_, card, player, flags)
    if C.REROLL_CARDS[card] then noteSource("card:" .. card .. ":" .. actorKey(player), flags) end
end)

mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
    enterRoom()
end)

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    config:reload()
    run = config:startRun(game:GetSeeds():GetStartSeed(), continued)
    frame, beforeHourGlass = 0, nil
    acting.finished = false
    local resume = run.resume
    run.resume = nil
    enterRoom(true, resume)
    config:registerMcm()
end)

mod:AddCallback(ModCallbacks.MC_POST_GAME_END, function()
    acting.finished = true
    local players = collectPlayers()
    acting:reset(players)
    renderer:reset(players, false)
end)

mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function(_, shouldSave)
    if run and shouldSave then
        run.resume = {room = roomKey, streak = acting.streaks.entrySnapshot,
            rotation = detector:rotationForSave(run.streakFloor)}
    end
    clearRoom(collectPlayers(), nil, nil, true)
    if run then config:closeRun(shouldSave) end
    run, beforeHourGlass = nil, nil
end)

mod:AddCallback(ModCallbacks.MC_POST_UPDATE, onUpdate)
mod:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, function(_, player)
    if run then acting:tick(player, config.settings) end
end)
mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, entity)
    if run and entity and entity:Exists() then acting:interrupt(entity:ToPlayer()) end
end, EntityType.ENTITY_PLAYER)
mod:AddCallback(ModCallbacks.MC_POST_PLAYER_RENDER, function(_, player, offset)
    local room = game:GetRoom()
    local drewHeadParticle = renderer:draw(room, player, offset)
    acting:draw(room, player, offset, config.settings, drewHeadParticle)
end)

config:registerMcm()
