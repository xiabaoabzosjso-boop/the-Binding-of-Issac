local C = include("scripts.constants")
local E = C.EMOTION
local Renderer = {}
Renderer.__index = Renderer

function Renderer.new()
    return setmetatable({states = {}, cleanup = {}, costumes = {}, sounds = {}, sfx = SFXManager()}, Renderer)
end

function Renderer:resolveAssets()
    for _, emotion in ipairs(C.EMOTIONS) do
        local asset = C.ASSETS[emotion]
        if not self.costumes[emotion] then
            local id = Isaac.GetCostumeIdByPath(asset.face)
            if type(id) == "number" and id >= 0 then self.costumes[emotion] = id end
        end
        if not self.sounds[emotion] then
            local id = Isaac.GetSoundIdByName(asset.sound)
            if type(id) == "number" and id > 0 then self.sounds[emotion] = id end
        end
    end
    for key, path in pairs(C.EXTRA_FACES) do
        if not self.costumes[key] then
            local id = Isaac.GetCostumeIdByPath(path)
            if type(id) == "number" and id >= 0 then self.costumes[key] = id end
        end
    end
end

function Renderer:removeCostumes(player)
    for _, id in pairs(self.costumes) do
        player:TryRemoveNullCostume(id)
    end
end

function Renderer:reset(players, newRun)
    self:resolveAssets()
    if newRun then self.cleanup = {} end
    for key, state in pairs(self.states) do
        if state.face and not newRun then self.cleanup[key] = true end
    end
    for _, entry in ipairs(players) do
        self:removeCostumes(entry.player)
        self.cleanup[entry.key] = nil
    end
    self.states = {}
end

local function setFace(player, state, costume)
    if state.face == costume then return end
    if state.face then player:TryRemoveNullCostume(state.face) end
    if costume then player:AddNullCostume(costume) end
    state.face = costume
end

local function advanceParticle(state, emotion, near)
    if not state.sprite then
        state.sprite = Sprite()
        state.sprite:Load(C.PARTICLE_FILE, true)
    end
    if state.particle ~= emotion or state.fade then
        state.sprite:Play(C.ASSETS[emotion].particles, true)
        state.sprite.Color = Color(1, 1, 1, 1)
        state.ticks = 0
    else
        state.sprite:Update()
        state.ticks = state.ticks + 1
    end
    local scale = near and C.NEAR_SCALE or 1
    if state.scale ~= scale then
        state.sprite.Scale = Vector(scale, scale)
        state.scale = scale
    end
    state.shake = emotion == E.ANGRY and near and C.ANGRY_SHAKE * math.sin(state.ticks * 1.6) or 0
    state.particle, state.fade = emotion, nil
end

local function fadeParticle(player, state)
    if not state.particle then return end
    if not state.fade then
        local position = player.Position
        state.fade = {x = position.X, y = position.Y, left = C.FADE_FRAMES}
        state.shake = 0
        return
    end
    local fade = state.fade
    fade.left = fade.left - 1
    if fade.left == 0 then
        state.particle, state.fade = nil, nil
    else
        state.sprite:Update()
        state.sprite.Color = Color(1, 1, 1, fade.left / C.FADE_FRAMES)
    end
end

function Renderer:update(players, targets, status, emotion, settings)
    local present, performed = {}, false
    local canFade = settings.enableParticles and status ~= "blind" and status ~= "blocked" and status ~= "disabled"
    for _, entry in ipairs(players) do
        local key, player = entry.key, entry.player
        present[key] = true
        local state = self.states[key]
        if self.cleanup[key] or (state and state.kind ~= entry.kind) then
            self:removeCostumes(player)
            self.cleanup[key], self.states[key], state = nil, nil, nil
        end

        local target = targets[key]
        if target then
            if not state then
                state = {kind = entry.kind}
                self.states[key] = state
            end
            local shown = target.emotion or emotion
            setFace(player, state, not target.hideFace and self.costumes[target.face or shown] or nil)
            if settings.enableParticles and shown ~= E.NONE then
                advanceParticle(state, shown, target.near)
            elseif canFade then
                fadeParticle(player, state)
            else
                state.particle, state.fade = nil, nil
            end
            performed = performed or state.face ~= nil or state.particle ~= nil
        elseif state then
            setFace(player, state, nil)
            if entry.allowed and canFade and (status == "empty" or entry.queued or state.fade) then
                fadeParticle(player, state)
            else
                state.particle, state.fade = nil, nil
            end
        end
    end
    for key, state in pairs(self.states) do
        if not present[key] then
            if state.face then self.cleanup[key] = true end
            self.states[key] = nil
        end
    end
    return performed
end

function Renderer:play(emotion, volume)
    local id = self.sounds[emotion]
    if not id then return false end
    self.sfx:Play(id, volume, 0, false, 1)
    return true
end

function Renderer:draw(room, player, renderOffset)
    if not player or not player:Exists() then return end
    local state = self.states[C.entityKey(player)]
    if not state or not state.particle or state.kind ~= player:GetPlayerType()
        or not state.sprite:IsLoaded()
        or not player.Visible or player:IsDead() or player:IsCoopGhost() then
        return
    end
    local mode = room:GetRenderMode()
    if mode == RenderMode.RENDER_WATER_REFLECT or mode == RenderMode.RENDER_WATER_REFRACT then return end

    local world = player.Position
    if state.fade then world = Vector(state.fade.x, state.fade.y) end
    local screen = Isaac.WorldToScreen(world)
    if renderOffset then screen = screen + renderOffset - room:GetRenderScrollOffset() end
    if not state.fade and player.SpriteOffset then screen = screen + player.SpriteOffset end
    local height = C.PARTICLE_HEIGHT * math.abs(player.SpriteScale.Y)
    state.sprite:Render(screen + Vector(state.shake, -height))
    return not state.fade
end

return Renderer
