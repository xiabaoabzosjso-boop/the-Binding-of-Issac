local C = include("scripts.constants")
local E = C.EMOTION
local Classifier = {}
Classifier.__index = Classifier

function Classifier.new()
    return setmetatable({rotationRooms = {}}, Classifier)
end

function Classifier:reset(roomKey)
    if roomKey then
        self.rotationRooms[roomKey] = nil
    else
        self.rotationRooms = {}
    end
end

local function weightedEmotion(roomKey, signature)
    local input = roomKey .. "|" .. signature
    local hash = 2166136261
    for i = 1, #input do
        hash = ((hash ~ input:byte(i)) * 16777619) & 0xffffffff
    end
    local total = 0
    for _, emotion in ipairs(C.EMOTIONS) do total = total + C.WEIGHTS[emotion] end
    if total <= 0 then return E.DESPAIR end

    local draw = hash % total
    for _, emotion in ipairs(C.EMOTIONS) do
        draw = draw - C.WEIGHTS[emotion]
        if draw < 0 then return emotion end
    end
end

local function classifyPedestals(observation)
    local paid = false
    for _, item in ipairs(observation.items) do
        local tags = type(item.tags) == "number" and math.tointeger(item.tags) or 0
        if C.THEME_ITEMS[item.id] or ((tags or 0) & C.THEME_TAGS) ~= 0 then return E.DISGUSTED end
        paid = paid or C.isPaid(item.price)
    end
    if C.EXPECTED_ROOMS[observation.roomType] then return E.DESPAIR end
    if paid and C.PAID_ROOMS[observation.roomType] then return E.ANGRY end
    return weightedEmotion(observation.roomKey, observation.signature)
end

local function waitingForMembers(locked, readiness)
    local waiting = false
    for _, member in ipairs(locked.members) do
        local ready = readiness[member]
        if ready == nil then return false end
        if not ready then waiting = true end
    end
    return waiting
end

function Classifier:choose(observation, settings)
    if observation.restoring then return E.NONE end
    local roomKey = observation.roomKey
    local locked = self.rotationRooms[roomKey]
    if locked and observation.rotation and locked.layout ~= observation.layout
        and waitingForMembers(locked, observation.readiness) then
        return E.NONE
    end
    if locked and (not observation.rotation or locked.layout ~= observation.layout) then
        self:reset(roomKey)
        locked = nil
    end
    if observation.status ~= "low" then return E.NONE end
    if settings.enableRerollEasterEgg and observation.event and not observation.rotation then
        return E.ANGRY, observation.event
    end
    if locked then return locked.emotion end

    local emotion = classifyPedestals(observation)
    if observation.rotation then
        self.rotationRooms[roomKey] = {layout = observation.layout, members = observation.members, emotion = emotion}
    end
    return emotion
end

return Classifier
