local C = include("scripts.constants")
local Streak = include("scripts.streak")
local E = C.EMOTION
local Acting = {}
Acting.__index = Acting

local DEADPAN_FRAME, DEFLATE_FRAME = 60, 151
local SHIVER_FRAMES, HURT_FRAMES = 16, 24
local DEFLATE_FRAMES, SIGH_FRAMES = 45, 26
local MOTION_RANGE_SQUARED = 120 ^ 2
local BUBBLE_FILE = "gfx/ui/lqr_bubbles.anm2"
local OPENING_BUBBLES = {ANGRY = "Vein", DESPAIR = "StormCloud", SHOP_SWEAT = "Sweat", BURNOUT = "SoulOut"}
local MOOD_FACE = {
    DISGUSTED = E.DISGUSTED, SHOP_SWEAT = E.DISGUSTED, ANGRY = E.ANGRY,
    DESPAIR = E.DESPAIR, BURNOUT = E.DESPAIR, BLIND_SHOCK = E.DESPAIR,
}
local I, P = CollectibleType, PlayerType
local ITEM_SPECIAL_REACTIONS = {
    [I.COLLECTIBLE_BUTTER_BEAN] = {mood = "DISGUSTED", intensity = 2, bubble = "SighSmoke", motion = "DEFLATE"},
    [I.COLLECTIBLE_BEAN] = {mood = "DISGUSTED", intensity = 2, bubble = "SighSmoke", motion = "DEFLATE"},
    [I.COLLECTIBLE_POOP] = {mood = "DISGUSTED", intensity = 2, bubble = "Ellipsis", motion = "LOOK_AWAY"},
    [I.COLLECTIBLE_BOBS_BRAIN] = {mood = "SHOP_SWEAT", intensity = 2, bubble = "Sweat", motion = "TREMBLE"},
    [I.COLLECTIBLE_BREATH_OF_LIFE] = {mood = "BURNOUT", intensity = 3, bubble = "SoulOut", motion = "DEFLATE"},
    [I.COLLECTIBLE_ABEL] = {mood = "DISGUSTED", intensity = 1, bubble = "Ellipsis", motion = "LOOK_AWAY"},
}
local HEAD_ANIMATION = {
    [Direction.LEFT] = "HeadLeft", [Direction.RIGHT] = "HeadRight",
    [Direction.UP] = "HeadUp", [Direction.DOWN] = "HeadDown",
}
local HEAD_DIRECTION = {
    HeadLeft = Direction.LEFT, HeadRight = Direction.RIGHT,
    HeadUp = Direction.UP, HeadDown = Direction.DOWN,
}
local HEADS = {
    HeadLeft = true, HeadRight = true, HeadUp = true, HeadDown = true,
}
local WALK = {
    WalkLeft = true, WalkRight = true, WalkUp = true, WalkDown = true,
    WalkHori = true, WalkVert = true,
    FloatLeft = true, FloatRight = true, FloatUp = true, FloatDown = true,
    FloatHori = true, FloatVert = true,
}

function Acting.new(game, itemConfig)
    return setmetatable({
        game = game, itemConfig = itemConfig, states = {}, entryQueues = {}, streaks = Streak.new(),
    }, Acting)
end

local function visibleEnabled(settings)
    return settings.enableMicroMotions ~= false or settings.enableBubbles ~= false
        or settings.enableBadStreak ~= false or settings.enableSpecialItems ~= false
end

function Acting:enabled(settings)
    return settings.enabled and (visibleEnabled(settings) or settings.enableBlindReveal ~= false)
end

local function newState(player, kind, queued)
    return {
        owner = EntityPtr(player), kind = kind, stayFrames = 0, hurtFrames = 0,
        queued = queued ~= nil, queuedId = queued and queued.id,
        appliedScale = Vector(1, 1), appliedOffset = Vector(0, 0),
    }
end

local function rollback(player, state)
    local scale = state.appliedScale
    if scale.X ~= 1 or scale.Y ~= 1 then
        local current = player.SpriteScale
        local y = current.Y
        if current.Y == state.writtenY then
            y = state.baseScaleY
        elseif current.Y ~= state.baseScaleY and math.abs(current.X - current.Y) >= 0.00001 then
            y = current.Y / scale.Y
        end
        player.SpriteScale = Vector(current.X / scale.X, y)
        state.appliedScale = Vector(1, 1)
    end
    local offset = state.appliedOffset
    if offset.X ~= 0 or offset.Y ~= 0 then
        local current = player.SpriteOffset
        local x = current.X
        if x == state.writtenX then
            x = state.baseX
        elseif x ~= 0 then
            x = x - offset.X
        end
        player.SpriteOffset = Vector(x, current.Y - offset.Y)
        state.appliedOffset = Vector(0, 0)
    end
end

local function apply(player, state, scaleY, offsetX)
    if scaleY ~= 1 then
        local base = player.SpriteScale
        state.baseScaleY = base.Y
        player.SpriteScale = Vector(base.X, base.Y * scaleY)
        state.writtenY = player.SpriteScale.Y
        state.appliedScale = Vector(1, scaleY)
    end
    if offsetX ~= 0 then
        local base = player.SpriteOffset
        state.baseX = base.X
        player.SpriteOffset = base + Vector(offsetX, 0)
        state.writtenX = player.SpriteOffset.X
        state.appliedOffset = Vector(offsetX, 0)
    end
end

local function releaseHead(player, state)
    state.turningUp = false
    if state.headLocked and REPENTOGON and type(player.SetHeadDirectionLockTime) == "function" then
        player:SetHeadDirectionLockTime(0)
    end
    state.headLocked = false
    local pose = state.head
    if not pose then return end
    local sprite = player:GetSprite()
    if sprite:GetOverlayAnimation() == pose.applied then
        local native = HEAD_ANIMATION[player:GetHeadDirection()] or pose.animation
        if native ~= pose.applied then sprite:SetOverlayFrame(native, native == pose.animation and pose.frame or 0) end
    end
    state.head = nil
end

function Acting:ResetTransforms(player, state)
    if not player or not player:Exists() then return end
    state = state or self.states[C.entityKey(player)]
    if not state then return end
    rollback(player, state)
    releaseHead(player, state)
end

function Acting:restoreOwner(state)
    local owner = state.owner.Ref
    if owner and owner:Exists() then self:ResetTransforms(owner:ToPlayer(), state) end
end

function Acting:reset(players)
    for _, state in pairs(self.states) do self:restoreOwner(state) end
    self.entryQueues = {}
    for _, entry in ipairs(players) do
        if entry.queued then self.entryQueues[entry.key] = {id = entry.queuedId} end
    end
    self.states, self.observation, self.streakPeers = {}, nil, nil
end

local function motionPhase(frame)
    return frame >= DEFLATE_FRAME and DEFLATE_FRAME or 0
end

function Acting:pauseTransforms(player, state)
    if state.appliedScale.Y ~= 1 or state.appliedOffset.X ~= 0 then
        state.interruptedPhase = motionPhase(state.stayFrames)
    end
    self:ResetTransforms(player, state)
end

function Acting:pausePose(player, state)
    self:pauseTransforms(player, state)
    state.bubble = nil
end

function Acting:interrupt(player)
    if not player or not player:Exists() then return end
    local state = self.states[C.entityKey(player)]
    if not state then return end
    local wasDeflating = state.appliedScale.Y ~= 1
    self:pausePose(player, state)
    if wasDeflating then state.stayFrames = motionPhase(state.stayFrames) + DEFLATE_FRAMES end
    state.hurtFrames = HURT_FRAMES
end

local function closestPedestal(player, items)
    local nearest, shortest = nil, math.huge
    local position = player.Position
    for _, item in ipairs(items) do
        local distance = (position.X - item.x) ^ 2 + (position.Y - item.y) ^ 2
        if distance < shortest then
            nearest, shortest = item, distance
        end
    end
    return nearest
end

local function mood(kind, intensity, quality, preset)
    return {
        kind = kind, intensity = intensity, quality = quality, emotion = MOOD_FACE[kind],
        bubble = preset and preset.bubble, motion = preset and preset.motion,
    }
end

local function specialMood(id, quality, settings)
    local preset = settings.enableSpecialItems ~= false and ITEM_SPECIAL_REACTIONS[id]
    if preset then return mood(preset.mood, preset.intensity or 2, quality, preset) end
end

local function visibleMood(observation, settings, nearest, streak)
    local special = specialMood(nearest.id, nearest.quality, settings)
    if special then return special end
    local quality = nearest.quality
    local intensity = streak >= 3 and 3 or 2
    if C.EXPECTED_ROOMS[observation.roomType] == 3 then
        return mood("DESPAIR", 3, quality)
    end
    if C.PAID_ROOMS[observation.roomType] then
        for _, item in ipairs(observation.items) do
            if C.isPaid(item.price) then
                return mood("SHOP_SWEAT", intensity, quality)
            end
        end
    end
    if settings.enableRerollEasterEgg and observation.event and not observation.rotation then
        return mood("ANGRY", intensity, quality)
    end
    if streak >= 3 then return mood("BURNOUT", 3, quality) end
    if streak == 2 then return mood("ANGRY", 2, quality) end
    return mood("DISGUSTED", 1, quality)
end

local function pickupEnabled(pickup, settings)
    return pickup and pickup.quality <= settings.maxQuality and not settings.whitelist[pickup.id]
        and (pickup.reveal and settings.enableBlindReveal ~= false
        or not pickup.reveal and (settings.enableMicroMotions ~= false or settings.enableBubbles ~= false))
end

function Acting:decorate(players, targets, observation, settings, run)
    self.streaks:bind(run)
    if not run or self.finished or not self:enabled(settings) then
        self:reset(players)
        return
    end
    local previous = self.observation
    self.observation = observation
    local visible = visibleEnabled(settings)
    local heard, revealCue, newReveal, seen = nil, nil, false, {}
    local peers = settings.multiplayerMode == "NEAREST" and {} or nil
    self.streakPeers = peers
    if settings.enableBadStreak ~= false then
        self.streaks:retainPlayers(players)
        for _, entry in ipairs(players) do
            if entry.allowed then
                entry.streakSlot = self.streaks:slot(entry)
                if peers then peers[#peers + 1] = entry.streakSlot end
            end
        end
    end
    for _, entry in ipairs(players) do
        local key, player = entry.key, entry.player
        seen[key] = true
        local state = self.states[key]
        if state and state.kind ~= entry.kind then
            self:ResetTransforms(player)
            self.states[key], state = nil, nil
            self.entryQueues[key] = entry.queued and {id = entry.queuedId} or nil
        end
        if entry.allowed then
            if not state then
                state = newState(player, entry.kind, self.entryQueues[key])
                self.states[key] = state
                self.entryQueues[key] = nil
            end
            state.streakSlot = entry.streakSlot
            if not entry.queued then
                state.pendingPickup = nil
            elseif not state.queued or state.queuedId ~= entry.queuedId then
                if not state.pendingPickup or state.pendingPickup.id ~= entry.queuedId then
                    state.pendingPickup = {id = entry.queuedId, observation = previous or observation}
                end
            end

            local target = visible and targets[key]
            local streak = state.streakSlot and self.streaks:observe(state.streakSlot, peers, observation, target) or 0
            if target and observation.status == "low" then
                local nearest = closestPedestal(player, observation.items)
                local layout = observation.rotation and "rotation:" .. observation.layout
                    or "visible:" .. observation.visibleLayout
                local style = ("%s:%s:%d"):format(tostring(settings.enableSpecialItems ~= false),
                    tostring(settings.enableRerollEasterEgg), math.min(3, streak))
                if state.layout ~= layout or state.style ~= style then
                    self:ResetTransforms(player)
                    state.layout, state.style, state.stayFrames, state.interruptedPhase = layout, style, 0, nil
                    state.bubble, state.bubbleAnimation = nil, nil
                    state.mood = visibleMood(observation, settings, nearest, streak)
                elseif not state.nearest or state.nearest.key ~= nearest.key then
                    state.mood = visibleMood(observation, settings, nearest, streak)
                end
                state.nearest = nearest
                target.emotion = state.mood.emotion
                if state.stayFrames >= DEADPAN_FRAME then target.face = "DEADPAN" end
                if state.turningUp then target.hideFace = true end
                heard = heard or target.emotion
            elseif state.nearest or state.layout then
                if not state.pickup then self:pausePose(player, state) end
                state.nearest = nil
                if observation.status ~= "low" or entry.queued then
                    state.layout, state.mood, state.stayFrames, state.interruptedPhase = nil, nil, 0, nil
                    if not state.pickup then state.bubbleAnimation = nil end
                end
            end

            local pickup = state.pickup
            if pickupEnabled(pickup, settings) and player:IsHoldingItem() then
                local face = pickup.reveal and pickup.mood.emotion
                    or settings.enableMicroMotions ~= false and "RELUCTANT"
                if face then targets[key] = {near = false, emotion = E.NONE, face = face} end
                if pickup.newReveal then
                    newReveal = true
                    revealCue = pickup.mood.emotion
                    pickup.newReveal = nil
                end
            end
        elseif state then
            self:ResetTransforms(player)
            self.states[key] = nil
        end
    end
    for key, state in pairs(self.states) do
        if not seen[key] then
            self:restoreOwner(state)
            self.states[key] = nil
        end
    end
    return revealCue or heard, newReveal
end

local function hasInput(player)
    if not player.ControlsEnabled or player:GetFireDirection() ~= Direction.NO_DIRECTION
        or player:GetMovementVector():Length() >= 0.05 then
        return true
    end
    for action = ButtonAction.ACTION_LEFT, ButtonAction.ACTION_SHOOTDOWN do
        if Input.GetActionValue(action, player.ControllerIndex) > 0 then return true end
    end
    return false
end

local function turnAway(player, state, dx, dy)
    local sprite = player:GetSprite()
    local current, frame = sprite:GetOverlayAnimation(), sprite:GetOverlayFrame()
    if not HEADS[current] or not WALK[sprite:GetAnimation()] or (dx == 0 and dy == 0) then
        releaseHead(player, state)
        return
    end
    local away
    if math.abs(dx) >= math.abs(dy) then
        away = dx > 0 and "HeadRight" or "HeadLeft"
    else
        away = dy > 0 and "HeadDown" or "HeadUp"
    end
    if REPENTOGON and type(player.SetHeadDirection) == "function" then
        state.turningUp = false
        state.headLocked = true
        player:SetHeadDirection(HEAD_DIRECTION[away], 2, false)
        return
    end
    state.turningUp = away == "HeadUp"
    if current == away then return end
    local original = state.head
    if not original or current ~= original.applied then original = {animation = current, frame = frame} end
    -- 原版只调整可见叠层，空服装仍跟随原版朝向；背对镜头时避免正面表情浮在脑后。
    sprite:SetOverlayFrame(away, 0)
    if sprite:GetOverlayAnimation() == away then
        original.applied = away
        state.head = original
    end
end

local function smooth(t)
    return t * t * (3 - 2 * t)
end

local function deflate(elapsed)
    if elapsed < 12 then return 1 - 0.10 * smooth(elapsed / 12) end
    if elapsed < 24 then return 0.90 + 0.03 * smooth((elapsed - 12) / 12) end
    if elapsed < DEFLATE_FRAMES then return 0.93 + 0.07 * smooth((elapsed - 24) / (DEFLATE_FRAMES - 24)) end
    return 1
end

local function bubbleFor(state)
    local mood = state.mood
    local severe = mood.kind == "BURNOUT" and "SoulOut" or "StormCloud"
    if state.stayFrames >= DEFLATE_FRAME then
        if state.stayFrames - DEFLATE_FRAME < SIGH_FRAMES then return "SighSmoke" end
        return mood.intensity == 3 and severe or nil
    end
    if state.stayFrames >= DEADPAN_FRAME then
        return mood.intensity == 3 and severe or "Ellipsis"
    end
    if mood.bubble then return mood.bubble end
    if mood.intensity == 3 and state.stayFrames >= 24 then return severe end
    return OPENING_BUBBLES[mood.kind]
end

local function advanceBubble(state, animation)
    if not animation then
        state.bubble = nil
        return
    end
    if not state.bubbleSprite then
        state.bubbleSprite = Sprite()
        state.bubbleSprite:Load(BUBBLE_FILE, true)
    end
    local sprite = state.bubbleSprite
    if not sprite:IsLoaded() then return end
    if state.bubbleAnimation ~= animation then
        state.bubbleAnimation = animation
        sprite:Play(animation, true)
    elseif not sprite:IsFinished(animation) then
        sprite:Update()
    end
    state.bubble = animation
end

local function pickupAppearance(items, player, id)
    local shortest = C.QUEUED_PICKUP_DISTANCE ^ 2
    local position = player.Position
    local matched, seed
    for _, item in ipairs(items) do
        if item.id == id then
            local distance = (position.X - item.x) ^ 2 + (position.Y - item.y) ^ 2
            if distance < shortest or (not matched and distance == shortest) then
                shortest, matched, seed = distance, item.appearance, item.seed
            elseif distance == shortest then
                if matched ~= item.appearance then matched = "unknown" end
                if seed ~= item.seed then seed = nil end
            end
        end
    end
    return matched, seed
end

function Acting:beginPickup(player, state, queue, id, observation, settings)
    if settings.whitelist[id] then return end

    local hidden, seed = false, nil
    local ordinary = settings.enableMicroMotions ~= false or settings.enableBubbles ~= false
    if not observation then
        local curse = (self.game:GetLevel():GetCurses() & LevelCurse.CURSE_OF_BLIND) ~= 0
        if curse then
            if queue.Touched then return end
            hidden = true
        elseif not ordinary then
            return
        end
    elseif observation.status == "blind" then
        if observation.blindCurse and (self.game:GetLevel():GetCurses() & LevelCurse.CURSE_OF_BLIND) == 0 then return end
        local appearance
        appearance, seed = pickupAppearance(observation.blindItems or {}, player, id)
        hidden = appearance == "hidden" or (observation.blindCurse and appearance == nil)
        if hidden then
            if queue.Touched then return end
        elseif appearance ~= "visible" or not ordinary then
            return
        end
    elseif not ordinary then
        return
    end

    local reveal = hidden and settings.enableBlindReveal ~= false
    local countHidden = hidden and state.streakSlot and observation and settings.enableBadStreak ~= false
    if hidden and not reveal and not countHidden then return end
    local cfg = self.itemConfig:GetCollectible(id)
    local quality = cfg and cfg.Quality
    if type(quality) ~= "number" or not math.tointeger(quality) or quality < 0 then return end
    local high = quality > settings.maxQuality
    if countHidden then
        self.streaks:reveal(state.streakSlot, self.streakPeers, observation.roomKey, seed, id, high)
    end
    if high or (hidden and not reveal) then return end
    local pose
    if reveal then pose = specialMood(id, quality, settings) or mood("BLIND_SHOCK", quality == 0 and 3 or 2, quality) end
    return {id = id, quality = quality, reveal = reveal, newReveal = reveal, mood = pose, frames = 0}
end

local function shiver(frame)
    return frame % 2 == 0 and 1.25 or -1.25
end

local function animatePickup(player, state, holding, hurt, moving, settings)
    local pickup = state.pickup
    if not holding or not pickupEnabled(pickup, settings) then
        state.bubble = nil
        return
    end
    pickup.frames = pickup.frames + 1
    if hurt then
        state.bubble = nil
        return
    end
    local firstShock = pickup.reveal and pickup.frames <= SHIVER_FRAMES
    if firstShock and not moving and settings.enableMicroMotions ~= false then
        apply(player, state, 1, shiver(pickup.frames))
    end
    if settings.enableBubbles == false then
        state.bubble = nil
        return
    end
    local animation = "Ellipsis"
    if pickup.reveal then
        local pose = pickup.mood
        local opening = pose.bubble or (pose.quality == 0 and "StormCloud" or "Sweat")
        if opening == "Sweat" or opening == "SighSmoke" or opening == "Vein" then
            pickup.finishedBubble = pickup.finishedBubble or (state.bubbleAnimation == opening
                and state.bubbleSprite:IsFinished(opening))
            if not pickup.finishedBubble then animation = opening end
        elseif firstShock or pose.bubble then
            animation = opening
        end
    end
    advanceBubble(state, animation)
end

function Acting:tick(player, settings)
    if not player or not player:Exists() or self.game:IsPaused() then return end
    local key = C.entityKey(player)
    local state = self.states[key]
    if not state then return end
    if state.kind ~= player:GetPlayerType() then
        self:ResetTransforms(player)
        self.states[key] = nil
        return
    end

    if not self:enabled(settings) or not player.Visible or player:IsDead() or player:IsCoopGhost() then
        self:ResetTransforms(player)
        state.bubble, state.pickup = nil, nil
        return
    end

    local queue = player.QueuedItem
    local item, holding = queue and queue.Item, player:IsHoldingItem()
    local id = C.queuedCollectibleId(item)
    if item and (not state.queued or state.queuedId ~= id) then
        self:ResetTransforms(player)
        local pending = state.pendingPickup
        local observation = pending and pending.id == id and pending.observation or self.observation
        state.pickup = id and self:beginPickup(player, state, queue, id, observation, settings) or nil
        state.bubble, state.bubbleAnimation, state.pendingPickup = nil, nil, nil
    end
    state.queued, state.queuedId = item ~= nil, id
    local hurt = state.hurtFrames > 0
    state.hurtFrames = math.max(0, state.hurtFrames - 1)
    local moving = hasInput(player)
    if item or holding then
        self:ResetTransforms(player)
        animatePickup(player, state, holding, hurt, moving, settings)
        return
    end
    if state.pickup then state.pickup, state.bubble, state.bubbleAnimation = nil, nil, nil end
    if not state.nearest or hurt then
        self:pausePose(player, state)
        return
    end
    local position, target = player.Position, state.nearest
    local dx, dy = position.X - target.x, position.Y - target.y
    if moving or dx ^ 2 + dy ^ 2 >= MOTION_RANGE_SQUARED then
        self:pausePose(player, state)
        return
    end
    state.stayFrames = state.stayFrames + 1
    advanceBubble(state, settings.enableBubbles ~= false and bubbleFor(state))
    if settings.enableMicroMotions == false then
        self:pauseTransforms(player, state)
        return
    end
    rollback(player, state)
    local frame, mood = state.stayFrames, state.mood
    local opening = frame < DEADPAN_FRAME
    local y, x = 1, 0
    if state.interruptedPhase == motionPhase(frame) then
        y = 1
    elseif frame >= DEFLATE_FRAME then
        y = deflate(frame - DEFLATE_FRAME)
    elseif opening and (mood.motion == "DEFLATE"
        or (mood.quality == 0 and (mood.kind == "DESPAIR" or mood.kind == "BURNOUT"))) then
        y = deflate(frame)
    elseif frame <= SHIVER_FRAMES and (mood.motion == "TREMBLE" or mood.kind == "ANGRY") then
        x = shiver(frame)
    end
    apply(player, state, y, x)

    local lookAway = frame >= DEFLATE_FRAME or (opening and mood.motion == "LOOK_AWAY")
    if lookAway and state.kind ~= P.PLAYER_THEFORGOTTEN_B then
        turnAway(player, state, dx, dy)
    else
        releaseHead(player, state)
    end
end

function Acting:draw(room, player, renderOffset, settings, drewHeadParticle)
    if not settings.enabled or settings.enableBubbles == false
        or not player or not player:Exists() or not player.Visible or player:IsDead() or player:IsCoopGhost() then
        return
    end
    local state = self.states[C.entityKey(player)]
    if not state or not state.bubble or state.kind ~= player:GetPlayerType()
        or state.bubbleSprite:IsFinished(state.bubble) then
        return
    end
    local mode = room:GetRenderMode()
    if mode == RenderMode.RENDER_WATER_REFLECT or mode == RenderMode.RENDER_WATER_REFRACT then return end
    local screen = Isaac.WorldToScreen(player.Position)
    if renderOffset then screen = screen + renderOffset - room:GetRenderScrollOffset() end
    local height = drewHeadParticle and 52 or 42
    local scale = math.max(0.6, math.min(1.8, math.abs(player.SpriteScale.Y)))
    state.bubbleSprite.Scale = Vector(scale, scale)
    state.bubbleSprite:Render(screen + player.SpriteOffset + Vector(0, -height * scale))
end

return Acting
