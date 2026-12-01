local C = include("scripts.constants")
local Detector = {}
Detector.__index = Detector

local function sortedSignature(parts)
    table.sort(parts)
    return table.concat(parts, "|")
end

local function isProtectedTreasure(ctx)
    if ctx.roomType ~= RoomType.ROOM_TREASURE then return false end
    -- 原版没有可靠的问号标记。保护里层整间宝箱房，包括分帧生成和只剩一个实体时。
    return ctx.stageType == StageType.STAGETYPE_REPENTANCE
        or ctx.stageType == StageType.STAGETYPE_REPENTANCE_B
        or ctx.glassesRisk
end

local function getPedestals()
    local pickups = {}
    for _, entity in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, -1)) do
        if entity:Exists() then
            local pickup = entity:ToPickup()
            if pickup then pickups[#pickups + 1] = pickup end
        end
    end
    return pickups
end

function Detector:buildQuestionReference()
    local sprite = Sprite()
    sprite:Load(C.PEDESTAL_ANIMATION, true)
    if not sprite:IsLoaded() then
        self.questionReference = false
        return
    end
    sprite:ReplaceSpritesheet(1, C.QUESTION_MARK_IMAGE)
    sprite:LoadGraphics()
    self.questionReference = sprite
    self.referenceColors = {}
    self.referenceOrigin = Vector(0, 0)
    self.samplePoints = {}
    for y = -40, 8, 3 do
        for x = -1, 1 do
            self.samplePoints[#self.samplePoints + 1] = Vector(x, y)
        end
    end
end

function Detector:looksLikeQuestionMark(sprite, requireMatch)
    local animation = sprite:GetAnimation()
    if animation ~= "Idle" and animation ~= "ShopIdle" then
        if requireMatch then return end
        return animation ~= "Collect"
    end
    if self.questionReference == nil then self:buildQuestionReference() end
    if not self.questionReference then
        if requireMatch then return end
        return true
    end

    local frame = sprite:GetFrame()
    local key = animation .. ":" .. frame
    local colors = self.referenceColors[key]
    if not colors then
        colors = {}
        self.questionReference:SetFrame(animation, frame)
        for index, point in ipairs(self.samplePoints) do
            local color = self.questionReference:GetTexel(point, self.referenceOrigin, 1, 1)
            colors[index] = {color.Red, color.Green, color.Blue}
        end
        self.referenceColors[key] = colors
    end
    for index, point in ipairs(self.samplePoints) do
        local actual = sprite:GetTexel(point, self.referenceOrigin, 1, 1)
        local expected = colors[index]
        if actual.Red ~= expected[1] or actual.Green ~= expected[2] or actual.Blue ~= expected[3] then
            return false
        end
    end
    return true
end

function Detector:hasHiddenOption(pickups)
    -- 普通二选一只在问号贴图或暂时不可确认的动画帧下整房静默。
    for _, pickup in ipairs(pickups) do
        local group = pickup.OptionsPickupIndex
        if pickup.Visible and type(group) == "number" and group ~= 0 and pickup.SubType ~= 0
            and self:looksLikeQuestionMark(pickup:GetSprite()) then
            return true
        end
    end
    return false
end

local function engineBlind(pickup)
    return REPENTOGON and type(pickup.IsBlind) == "function" and pickup:IsBlind()
end

function Detector:blindObservation(ctx, settings, pickups, curse)
    self:suspend(ctx.key)
    local observation = {status = "blind", roomKey = ctx.key}
    local trackPickups = settings.enableBlindReveal ~= false or settings.enableBadStreak ~= false
        or (not curse and (settings.enableMicroMotions ~= false or settings.enableBubbles ~= false))
    local observeHigh = settings.enableBadStreak ~= false and not curse
    if not trackPickups and not observeHigh then return observation end
    if trackPickups then observation.blindCurse, observation.blindItems = curse, {} end
    for _, pickup in ipairs(pickups or getPedestals()) do
        if pickup.Visible and C.validCollectible(pickup.SubType) then
            local masked = curse or engineBlind(pickup) or self:looksLikeQuestionMark(pickup:GetSprite(), true)
            if observeHigh and masked == false and pickup.Wait == 0 and not observation.hasGood then
                local cfg = self.itemConfig:GetCollectible(pickup.SubType)
                local quality = cfg and cfg.Quality
                observation.hasGood = type(quality) == "number" and math.tointeger(quality) ~= nil
                    and quality > settings.maxQuality
            end
            if trackPickups then
                local position = pickup.Position
                local items = observation.blindItems
                local appearance = masked == true and "hidden" or masked == false and "visible" or "unknown"
                items[#items + 1] = {id = pickup.SubType, seed = pickup.InitSeed,
                    x = position.X, y = position.Y, appearance = appearance}
            end
        end
    end
    return observation
end

function Detector:protectedObservation(ctx, settings, pickups)
    local curse = (ctx.curses & LevelCurse.CURSE_OF_BLIND) ~= 0
    if curse or isProtectedTreasure(ctx) then
        return self:blindObservation(ctx, settings, pickups, curse)
    end
    if REPENTOGON then
        for _, pickup in ipairs(pickups) do
            if engineBlind(pickup) then return self:blindObservation(ctx, settings, pickups, false) end
        end
    end
    if ctx.roomType == RoomType.ROOM_TREASURE and self:hasHiddenOption(pickups) then
        return self:blindObservation(ctx, settings, pickups, false)
    end
end

function Detector:initialObservation(ctx, settings)
    if not settings.enabled then return {status = "disabled", roomKey = ctx.key} end
    if settings.enableBadStreak ~= false and not ctx.knownRotation and not self.revisiting then
        return self:scan(ctx, settings)
    end
    return self:protectedObservation(ctx, settings, getPedestals()) or {status = "waiting", roomKey = ctx.key}
end

local function snapshot(pickups, room)
    local scan = {items = {}, byKey = {}, bySlot = {}, bySeedSlot = {}, waiting = false}
    for _, pickup in ipairs(pickups) do
        if pickup.Visible and pickup.SubType ~= 0 then
            local id = C.validCollectible(pickup.SubType) and pickup.SubType or 0
            local ready = pickup.Wait == 0
            scan.waiting = scan.waiting or not ready
            local pos = pickup.Position
            local slot = room:GetGridIndex(pos)
            local key = C.entityKey(pickup)
            local seedSlot = slot .. ":" .. pickup.InitSeed
            local item = {id = id, x = pos.X, y = pos.Y, slot = slot, key = key,
                seed = pickup.InitSeed, seedSlot = seedSlot, ready = ready, price = pickup.Price}
            scan.items[#scan.items + 1] = item
            scan.byKey[key] = item
            local inSlot = scan.bySlot[slot]
            if not inSlot then
                inSlot = {}
                scan.bySlot[slot] = inSlot
            end
            inSlot[#inSlot + 1] = item
            scan.bySeedSlot[seedSlot] = scan.bySeedSlot[seedSlot] == nil and item or false
        end
    end
    return scan
end

function Detector.new(itemConfig)
    local detector = setmetatable({
        itemConfig = itemConfig, serial = 0, trackSerial = 0, rotationRooms = {},
    }, Detector)
    detector:reset()
    return detector
end

function Detector:reset(roomKey)
    self.roomKey = roomKey
    self.previous = nil
    self.tracks = {}
    self.queues = {}
    self.signals = {}
    self.machineStates = {}
    self.diceUsed = nil
    self.diceRerolls = false
    self.event = nil
    self.revisiting = roomKey and self.rotationRooms[roomKey]
    self.revisitFrames = 0
    self.rotationLayout = nil
    self.lowFrames = 0
end

function Detector:clearRotation(roomKey)
    if roomKey then
        self.rotationRooms[roomKey] = nil
    else
        self.rotationRooms = {}
    end
end

function Detector:newTrack(rotating)
    self.trackSerial = self.trackSerial + 1
    return {serial = self.trackSerial, seen = {}, quality = {}, rotating = rotating}
end

function Detector:rotationForSave(floorKey)
    if not floorKey then return end
    local prefix, rows = floorKey .. ":", {}
    for roomKey, pedestals in pairs(self.rotationRooms) do
        if roomKey:sub(1, #prefix) == prefix then
            for seedSlot, track in pairs(pedestals) do
                if track.rotating then
                    for id, quality in pairs(track.quality) do
                        rows[#rows + 1] = {roomKey, seedSlot, id, quality}
                    end
                end
            end
        end
    end
    return next(rows) and rows or nil
end

function Detector:restoreRotation(rows, floorKey)
    if type(rows) ~= "table" or not floorKey then return end
    local prefix = floorKey .. ":"
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local roomKey, seedSlot, id, quality = row[1], row[2], row[3], row[4]
            if type(roomKey) == "string" and #roomKey <= 240 and roomKey:sub(1, #prefix) == prefix
                and type(seedSlot) == "string" and #seedSlot <= 48 and seedSlot:match("^%-?%d+:%-?%d+$")
                and (C.validCollectible(id) or (id == 0 and quality == -1))
                and type(quality) == "number" and math.tointeger(quality) and quality >= -1 then
                local room = self.rotationRooms[roomKey] or {}
                self.rotationRooms[roomKey] = room
                local track = room[seedSlot] or self:newTrack(true)
                room[seedSlot] = track
                track.seen[id], track.quality[id] = true, quality
            end
        end
    end
end

function Detector:suspend(roomKey)
    if roomKey then self:clearRotation(roomKey) end
    self:reset(roomKey)
end

function Detector:signal(roomKey, frame, source)
    if self.roomKey ~= roomKey or not self.previous or #self.previous.items == 0 then return end
    for _, signal in ipairs(self.signals) do
        if signal.frame == frame and signal.source == source then return end
    end
    self.signals[#self.signals + 1] = {
        frame = frame, source = source, before = self.previous, results = {},
    }
end

function Detector:observeEnvironment(ctx)
    local machines = {}
    for _, machine in ipairs(Isaac.FindByType(EntityType.ENTITY_SLOT, C.RESTOCK_VARIANT, -1)) do
        if machine:Exists() then
            local key = C.entityKey(machine)
            local sprite = machine:GetSprite()
            local animation = sprite:GetAnimation()
            local payout = sprite:IsEventTriggered("Prize") or sprite:IsEventTriggered("Explosion")
            local coin = sprite:GetOverlayAnimation() == "CoinInsert"
                and sprite:GetOverlayFrame() >= C.RESTOCK_COIN_FRAME
            local wiggleEnd = animation == "WiggleEnd" and sprite:IsFinished("WiggleEnd")
            local before = self.machineStates[key]
            if not ctx.flipped and before and ((payout and not before.payout) or (coin and not before.coin)
                or (wiggleEnd and not before.wiggleEnd)
                or ((animation == "Prize" or animation == "Death") and before.animation ~= animation)) then
                self:signal(ctx.key, ctx.frame, "machine:" .. key)
            end
            machines[key] = {animation = animation, payout = payout, coin = coin, wiggleEnd = wiggleEnd}
        end
    end
    self.machineStates = machines

    if ctx.roomType ~= RoomType.ROOM_DICE then return end
    local rerolls = false
    for _, entity in ipairs(Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.DICE_FLOOR, -1)) do
        if entity:Exists() and C.DICE_REROLL_SUBTYPES[entity.SubType] then
            rerolls = true
            break
        end
    end
    -- 骰子房用原版房间的 SacrificeDone 标记记录骰面已消耗。
    if not ctx.flipped and self.diceUsed == false and ctx.diceUsed and (rerolls or self.diceRerolls) then
        self:signal(ctx.key, ctx.frame, "dice")
    end
    self.diceUsed, self.diceRerolls = ctx.diceUsed, rerolls
end

local function onlyUnmatched(items, otherKeys)
    if not items then return end
    local unmatched
    for _, item in ipairs(items) do
        if not otherKeys[item.key] then
            if unmatched then return end
            unmatched = item
        end
    end
    return unmatched
end

local function matchItem(before, current, item)
    local same = before.byKey[item.key]
    if same then return same end
    local previous
    if current.bySeedSlot[item.seedSlot] == item then previous = before.bySeedSlot[item.seedSlot] end
    if not previous and onlyUnmatched(current.bySlot[item.slot], before.byKey) == item then
        previous = onlyUnmatched(before.bySlot[item.slot], current.byKey)
    end
    if previous and not current.byKey[previous.key] then
        local dx, dy = item.x - previous.x, item.y - previous.y
        if dx * dx + dy * dy <= C.REPLACEMENT_DISTANCE ^ 2 then return previous end
    end
end

local function closestPedestals(before, pos, id)
    local matches = {}
    if not before then return matches end
    local nearest = C.QUEUED_PICKUP_DISTANCE ^ 2
    for _, pedestal in ipairs(before.items) do
        if pedestal.id == id then
            local dx, dy = pedestal.x - pos.X, pedestal.y - pos.Y
            local distance = dx * dx + dy * dy
            if distance < nearest then
                nearest, matches = distance, {pedestal.key}
            elseif distance == nearest then
                matches[#matches + 1] = pedestal.key
            end
        end
    end
    return matches
end

function Detector:observeQueues(players)
    local queues, pickedUp = {}, {}
    for _, entry in ipairs(players) do
        local queue = entry.player.QueuedItem
        local item = queue and queue.Item
        local id = C.queuedCollectibleId(item)
        if id then
            local observed = self.queues[entry.key]
            if not observed or observed.id ~= id then
                observed = {
                    id = id,
                    pedestals = closestPedestals(self.previous, entry.player.Position, id),
                }
            end
            queues[entry.key] = observed
            for _, key in ipairs(observed.pedestals) do pickedUp[key] = true end
        end
    end
    self.queues = queues
    return pickedUp
end

function Detector:correlate(ctx, scan, collected)
    local replacements = {}
    if ctx.flipped then
        self.signals = {}
        return replacements
    end

    local liveSignals = {}
    for _, signal in ipairs(self.signals) do
        if ctx.frame - signal.frame <= C.REROLL_WINDOW then
            liveSignals[#liveSignals + 1] = signal
        end
    end
    self.signals = liveSignals
    if #liveSignals == 0 then return replacements end
    for i = #liveSignals, 1, -1 do
        local signal = liveSignals[i]
        local changed = false
        for _, item in ipairs(scan.items) do
            local previous = matchItem(self.previous, scan, item)
            local old = previous and signal.before.byKey[previous.key]
            local history = self.tracks[item.key]
            local knownCandidate = history and history.rotating and history.seen[item.id]
            if old and old.id > 0 and item.id > 0 and old.id == previous.id and old.id ~= item.id and not collected[old.key]
                and not knownCandidate and not signal.results[old.key] then
                signal.results[old.key] = {key = item.key, id = item.id}
                replacements[item.key] = true
                changed = true
            end
        end
        if changed then
            if not signal.id then
                self.serial = self.serial + 1
                signal.id = self.serial
            end
            self.event = {id = signal.id, frame = signal.frame, results = signal.results}
            break
        end
    end
    return replacements
end

function Detector:updateTracks(scan, ctx, replacements)
    local knownRotation = ctx.knownRotation
    local saved = self.revisiting
    local tracks, rotating = {}, knownRotation == true
    local members, readiness, remember = {}, {}, {}
    for _, item in ipairs(scan.items) do
        local unique = scan.bySeedSlot[item.seedSlot] == item
        local history = self.tracks[item.key]
        if replacements[item.key] or (ctx.flipped and history and not history.rotating and history.lastId ~= item.id) then
            history = nil
        elseif not history and saved and unique then
            history = saved[item.seedSlot]
        end
        if not history then history = self:newTrack() end
        if knownRotation or (history.lastId ~= item.id and history.seen[item.id]) then
            history.rotating = true
        end
        history.seen[item.id] = true
        history.lastId = item.id
        tracks[item.key] = history
        local serial = tostring(history.serial)
        readiness[serial] = item.ready
        if item.ready then members[#members + 1] = serial end
        if unique then
            remember[item.seedSlot] = history
            if saved then saved[item.seedSlot] = nil end
        end
        rotating = rotating or history.rotating == true
    end
    self.tracks = tracks
    local restoring = false
    if saved then
        self.revisitFrames = self.revisitFrames + 1
        restoring = self.revisitFrames < C.ROTATION_FRAMES and next(saved) ~= nil
        if restoring then
            for seedSlot, history in pairs(saved) do remember[seedSlot] = history end
        else
            self.revisiting = nil
        end
    end
    self.rotationRooms[ctx.key] = (rotating or restoring) and next(remember) and remember or nil
    return rotating, members, readiness, restoring
end

local function excluded(settings, id, quality)
    return quality < 0 or quality > settings.maxQuality or settings.whitelist[id] == true
end

function Detector:readQualities(scan, settings)
    local items, blocked = {}, false
    for _, item in ipairs(scan.items) do
        if item.ready then
            local cfg = item.id > 0 and self.itemConfig:GetCollectible(item.id) or nil
            local quality = cfg and cfg.Quality
            if type(quality) ~= "number" or not math.tointeger(quality) or quality < 0 then
                item.excluded = true
                self.tracks[item.key].quality[item.id] = -1
            else
                self.tracks[item.key].quality[item.id] = quality
                item.excluded = excluded(settings, item.id, quality)
                item.tags, item.quality = cfg.Tags, quality
                items[#items + 1] = item
            end
            blocked = blocked or item.excluded
        end
    end
    for _, history in pairs(self.tracks) do
        if history.rotating then
            for id, quality in pairs(history.quality) do
                if excluded(settings, id, quality) then blocked = true end
            end
        end
    end
    return items, blocked
end

function Detector:settleEvent(scan, signature, low, frame)
    local event = self.event
    if not event then return end
    if event.signature and (not low or event.signature ~= signature) then
        self.event = nil
        return
    end
    local ready = true
    for _, target in pairs(event.results) do
        local result = scan.byKey[target.key]
        if not result or result.id ~= target.id or result.excluded then
            self.event = nil
            return
        end
        ready = ready and result.ready
    end
    if not ready then return end
    if low then
        event.signature = signature
        return event.id
    end
    if frame - event.frame > C.REROLL_WINDOW then self.event = nil end
end

function Detector:scan(ctx, settings)
    if self.roomKey ~= ctx.key then self:reset(ctx.key) end
    if not settings.enabled then
        self:suspend(ctx.key)
        return {status = "disabled", roomKey = ctx.key}
    end
    local pickups = getPedestals()
    local protected = self:protectedObservation(ctx, settings, pickups)
    if protected then return protected end

    local scan = snapshot(pickups, ctx.room)
    self:observeEnvironment(ctx)
    local collected = self:observeQueues(ctx.players)
    local replacements = self:correlate(ctx, scan, collected)
    local rotating, members, readiness, restoring = self:updateTracks(scan, ctx, replacements)
    local layout = sortedSignature(members)
    self.previous = scan
    local items, blocked = self:readQualities(scan, settings)
    local identifiers, effective = {}, {}
    local hasGood = false
    for _, item in ipairs(items) do
        hasGood = hasGood or item.quality > settings.maxQuality
        identifiers[#identifiers + 1] = item.slot .. ":" .. item.id
        effective[#effective + 1] = item.key .. ":" .. item.id .. ":" .. (C.isPaid(item.price) and 1 or 0)
    end
    local signature, visibleLayout = sortedSignature(identifiers), sortedSignature(effective)
    if self.rotationLayout ~= layout then self.lowFrames = 0 end
    self.rotationLayout = rotating and layout or nil
    if rotating and not blocked and not scan.waiting and #items > 0 then
        self.lowFrames = math.min(C.ROTATION_FRAMES, self.lowFrames + 1)
    else
        self.lowFrames = 0
    end

    local status, event, rerolled = "low", nil, nil
    if blocked then
        status = "blocked"
    elseif restoring then
        status = "rotation"
    elseif scan.waiting then
        status = "waiting"
    elseif #items == 0 then
        status = "empty"
    elseif rotating and self.lowFrames < C.ROTATION_FRAMES then
        status = "rotation"
    end
    if rotating or restoring then
        self.event = nil
    elseif self.event and status ~= "waiting" then
        event = self:settleEvent(scan, visibleLayout, status == "low", ctx.frame)
        if event then
            rerolled = {}
            for _, result in pairs(self.event.results) do rerolled[result.key] = result.id end
        end
    end

    return {
        status = status, roomKey = ctx.key, roomType = ctx.roomType, items = items,
        signature = signature, rotation = rotating, layout = layout, restoring = restoring, event = event,
        members = members, readiness = readiness, hasGood = hasGood, rerolled = rerolled, visibleLayout = visibleLayout,
    }
end

return Detector
