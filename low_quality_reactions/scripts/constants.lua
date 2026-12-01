local C = {}

C.MOD_NAME = "Meh for Bad Items"
C.EMOTION = {NONE = "NONE", DISGUSTED = "DISGUSTED", DESPAIR = "DESPAIR", ANGRY = "ANGRY"}
C.EMOTIONS = {C.EMOTION.DISGUSTED, C.EMOTION.DESPAIR, C.EMOTION.ANGRY}
C.WEIGHTS = {DISGUSTED = 1, DESPAIR = 1, ANGRY = 1}
C.ASSETS = {
    DISGUSTED = {face = "gfx/characters/lqr_face_disgusted.anm2", particles = "Disgusted", sound = "LQR_Disgusted"},
    DESPAIR = {face = "gfx/characters/lqr_face_despair.anm2", particles = "Despair", sound = "LQR_Despair"},
    ANGRY = {face = "gfx/characters/lqr_face_angry.anm2", particles = "Angry", sound = "LQR_Angry"},
}
C.EXTRA_FACES = {
    DEADPAN = "gfx/characters/lqr_face_deadpan.anm2",
    RELUCTANT = "gfx/characters/lqr_face_reluctant.anm2",
}
C.PARTICLE_FILE = "gfx/effects/lqr_particles.anm2"
C.PARTICLE_HEIGHT = 37
C.NEAR_DISTANCE = 100
C.NEAR_SCALE = 1.1
C.ANGRY_SHAKE = 0.6
C.FADE_FRAMES = 8
C.SOUND_COOLDOWN = 30
C.REROLL_WINDOW = 6
C.REPLACEMENT_DISTANCE = 12
C.QUEUED_PICKUP_DISTANCE = 40
C.ROTATION_FRAMES = 15
C.WHITELIST_PAGE_SIZE = 8
C.PEDESTAL_ANIMATION = "gfx/005.100_collectible.anm2"
C.QUESTION_MARK_IMAGE = "gfx/items/collectibles/questionmark.png"
C.STREAK_RECORD_LIMIT = 512

C.DEFAULTS = {
    enabled = true,
    maxQuality = 0,
    enableSfx = true,
    sfxVolume = 0.6,
    enableParticles = true,
    enableRerollEasterEgg = true,
    enableTaintedCain = false,
    multiplayerMode = "ALL",
    whitelist = {},
}

C.EXPECTED_ROOMS = {
    [RoomType.ROOM_ANGEL] = 3,
    [RoomType.ROOM_DEVIL] = 3,
    [RoomType.ROOM_PLANETARIUM] = 3,
    [RoomType.ROOM_SECRET] = 1,
    [RoomType.ROOM_SUPERSECRET] = 1,
    [RoomType.ROOM_ULTRASECRET] = 1,
    [RoomType.ROOM_BOSS] = 1,
    [RoomType.ROOM_BOSSRUSH] = 1,
}
C.PAID_ROOMS = {[RoomType.ROOM_SHOP] = true, [RoomType.ROOM_BLACK_MARKET] = true}

function C.isPaid(price)
    return type(price) == "number" and price ~= 0 and price ~= PickupPrice.PRICE_FREE
end

function C.validCollectible(id)
    return type(id) == "number" and math.tointeger(id) ~= nil and id > 0 and id <= 0x7fffffff
end

function C.queuedCollectibleId(item)
    if item and C.validCollectible(item.ID) and item:IsCollectible() then return item.ID end
end

C.THEME_TAGS = ItemConfig.TAG_POOP | ItemConfig.TAG_FLY | ItemConfig.TAG_SPIDER | ItemConfig.TAG_SYRINGE
C.THEME_ITEMS = {
    [CollectibleType.COLLECTIBLE_POOP] = true,        -- The Poop
    [CollectibleType.COLLECTIBLE_BEAN] = true,        -- The Bean
    [CollectibleType.COLLECTIBLE_BUTTER_BEAN] = true, -- Butter Bean
    [CollectibleType.COLLECTIBLE_BLACK_BEAN] = true,  -- Black Bean
    [CollectibleType.COLLECTIBLE_LINGER_BEAN] = true, -- Lingering Bean
    [CollectibleType.COLLECTIBLE_SKATOLE] = true,     -- Skatole
    [CollectibleType.COLLECTIBLE_BOBS_BRAIN] = true,  -- Bob's Brain
}

C.REROLL_ITEMS = {
    [CollectibleType.COLLECTIBLE_D6] = true,
    [CollectibleType.COLLECTIBLE_ETERNAL_D6] = true,
    [CollectibleType.COLLECTIBLE_D100] = true,
    [CollectibleType.COLLECTIBLE_SPINDOWN_DICE] = true,
}
C.REROLL_CARDS = {[Card.RUNE_PERTHRO] = true, [Card.CARD_DICE_SHARD] = true}
C.RESTOCK_VARIANT = 10
C.RESTOCK_COIN_FRAME = 6
C.DICE_REROLL_SUBTYPES = {[3] = true, [5] = true}

-- 原版 1.7.9b 的 Q0/Q1 英文菜单名。品质判定仍读取底座的运行时配置。
C.VANILLA_LOW_ITEM_NAMES = {
    [8] = "Brother Bobby",
    [9] = "Skatole",
    [19] = "Boom!",
    [22] = "Lunch",
    [23] = "Dinner",
    [24] = "Dessert",
    [25] = "Breakfast",
    [26] = "Rotten Meat",
    [27] = "Wooden Spoon",
    [28] = "The Belt",
    [29] = "Mom's Underwear",
    [30] = "Mom's Heels",
    [31] = "Mom's Lipstick",
    [33] = "The Bible",
    [35] = "The Necronomicon",
    [36] = "The Poop",
    [37] = "Mr. Boom",
    [39] = "Mom's Bra",
    [40] = "Kamikaze!",
    [41] = "Mom's Pad",
    [42] = "Bob's Rotten Head",
    [44] = "Teleport!",
    [45] = "Yum Heart",
    [47] = "Doctor's Remote",
    [53] = "Magneto",
    [55] = "Mom's Eye",
    [56] = "Lemon Mishap",
    [59] = "The Book of Belial",
    [60] = "The Ladder",
    [62] = "Charm of the Vampire",
    [65] = "Anarchist Cookbook",
    [66] = "The Hourglass",
    [67] = "Sister Maggy",
    [74] = "A Quarter",
    [77] = "My Little Unicorn",
    [86] = "Monstro's Tooth",
    [87] = "Loki's Horns",
    [93] = "The Gamekid",
    [94] = "Sack of Pennies",
    [95] = "Robo-Baby",
    [102] = "Mom's Bottle of Pills",
    [103] = "The Common Cold",
    [111] = "The Bean",
    [117] = "Dead Bird",
    [123] = "Monster Manual",
    [124] = "Dead Sea Scrolls",
    [126] = "Razor Blade",
    [128] = "Forever Alone",
    [129] = "Bucket of Lard",
    [135] = "IV Bag",
    [136] = "Best Friend",
    [137] = "Remote Detonator",
    [140] = "Bob's Curse",
    [141] = "Pageant Boy",
    [144] = "Bum Friend",
    [147] = "Notched Axe",
    [148] = "Infestation",
    [161] = "Ankh",
    [162] = "Celtic Cross",
    [163] = "Ghost Baby",
    [167] = "Harlequin Baby",
    [171] = "Spider Butt",
    [174] = "Rainbow Baby",
    [176] = "Stem Cells",
    [177] = "Portable Slot",
    [180] = "The Black Bean",
    [186] = "Blood Rights",
    [187] = "Guppy's Hairball",
    [188] = "Abel",
    [192] = "Telepathy for Dummies",
    [194] = "Magic 8 Ball",
    [195] = "Mom's Coin Purse",
    [198] = "Box",
    [200] = "Mom's Eyeshadow",
    [204] = "Fanny Pack",
    [210] = "Gnawed Leaf",
    [211] = "Spiderbaby",
    [212] = "Guppy's Collar",
    [214] = "Anemic",
    [227] = "Piggy Bank",
    [233] = "Tiny Planet",
    [236] = "E. Coli",
    [238] = "Key Piece 1",
    [239] = "Key Piece 2",
    [240] = "Experimental Treatment",
    [250] = "Bogo Bombs",
    [252] = "Little Baggy",
    [256] = "Hot Bombs",
    [258] = "Missing No.",
    [262] = "Missing Page 2",
    [267] = "Robo-Baby 2.0",
    [269] = "Headless Baby",
    [272] = "BBF",
    [273] = "Bob's Brain",
    [274] = "Best Bud",
    [276] = "Isaac's Heart",
    [277] = "Lil Haunt",
    [280] = "Sissy Longlegs",
    [281] = "Punching Bag",
    [282] = "How to Jump",
    [285] = "D10",
    [287] = "Book of Secrets",
    [288] = "Box of Spiders",
    [290] = "The Jar",
    [291] = "Flush!",
    [294] = "Butter Bean",
    [295] = "Magic Fingers",
    [298] = "Unicorn Stump",
    [299] = "Taurus",
    [302] = "Leo",
    [304] = "Libra",
    [314] = "Thunder Thighs",
    [315] = "Strange Attractor",
    [316] = "Cursed Eye",
    [318] = "Gemini",
    [320] = "???'s Only Friend",
    [321] = "Samson's Chains",
    [323] = "Isaac's Tears",
    [325] = "Scissors",
    [326] = "Breath of Life",
    [332] = "Lazarus' Rags",
    [337] = "Broken Watch",
    [338] = "The Boomerang",
    [339] = "Safety Pin",
    [340] = "Caffeine Pill",
    [343] = "Latch Key",
    [344] = "Match Book",
    [346] = "A Snack",
    [349] = "Wooden Nickel",
    [351] = "Mega Bean",
    [352] = "Glass Cannon",
    [357] = "Box of Friends",
    [358] = "The Wiz",
    [364] = "Friend Zone",
    [366] = "Scatter Bombs",
    [371] = "Curse of the Tower",
    [377] = "Bursting Sack",
    [382] = "Friendly Ball",
    [383] = "Tear Detonator",
    [385] = "Bumbo",
    [386] = "D12",
    [388] = "Key Bum",
    [391] = "Betrayal",
    [392] = "Zodiac",
    [394] = "Marked",
    [396] = "Ventricle Razor",
    [398] = "God's Flesh",
    [403] = "Spider Mod",
    [404] = "Farting Baby",
    [405] = "GB Bug",
    [413] = "Immaculate Conception",
    [420] = "Black Powder",
    [421] = "Kidney Bean",
    [425] = "Night Light",
    [426] = "Obsessed Fan",
    [427] = "Mine Crafter",
    [430] = "Papa Fly",
    [435] = "Lil Loki",
    [436] = "Milk!",
    [437] = "D7",
    [442] = "Dark Prince's Crown",
    [446] = "Dead Tooth",
    [447] = "Linger Bean",
    [448] = "Shard of Glass",
    [449] = "Metal Plate",
    [452] = "Varicose Veins",
    [455] = "Dad's Lost Coin",
    [456] = "Midnight Snack",
    [460] = "Glaucoma",
    [467] = "Finger!",
    [468] = "Shade",
    [469] = "Depression",
    [470] = "Hushy",
    [472] = "King Baby",
    [473] = "Big Chubby",
    [474] = "Broken Glass Cannon",
    [475] = "Plan C",
    [478] = "Pause",
    [480] = "Compost",
    [481] = "Dataminer",
    [482] = "Clicker",
    [484] = "Wait What?",
    [486] = "Dull Razor",
    [488] = "Metronome",
    [498] = "Duality",
    [501] = "Greed's Gullet",
    [502] = "Large Zit",
    [504] = "Brown Nugget",
    [509] = "Bloodshot Eye",
    [510] = "Delirious",
    [511] = "Angry Fly",
    [512] = "Black Hole",
    [517] = "Fast Bombs",
    [522] = "Telekinesis",
    [523] = "Moving Box",
    [525] = "Leprosy",
    [529] = "Pop!",
    [537] = "Lil Spewer",
    [539] = "Mystery Egg",
    [541] = "Marrow",
    [543] = "Hallowed Ground",
    [548] = "Jaw Bone",
    [554] = "2Spooky",
    [555] = "Golden Razor",
    [558] = "Eye Sore",
    [560] = "It Hurts",
    [561] = "Almond Milk",
    [565] = "Blood Puppy",
    [569] = "Blood Oath",
    [576] = "Dirty Mind",
    [578] = "Free Lemonade",
    [582] = "Wavy Cap",
    [603] = "Battery Pack",
    [604] = "Mom's Bracelet",
    [605] = "The Scooper",
    [607] = "Boiled Baby",
    [610] = "Bird Cage",
    [623] = "Sharp Key",
    [624] = "Booster Pack",
    [626] = "Knife Piece 1",
    [627] = "Knife Piece 2",
    [631] = "Meat Cleaver",
    [635] = "Stitches",
    [639] = "Yuck Heart",
    [644] = "Consolation Prize",
    [645] = "Tinytoma",
    [649] = "Fruity Plum",
    [650] = "Plum Flute",
    [652] = "Cube Baby",
    [655] = "Spin to Win",
    [657] = "Vasculitis",
    [658] = "Giant Cell",
    [659] = "Tropicamide",
    [668] = "Dad's Note",
    [671] = "Candy Heart",
    [672] = "A Pound of Flesh",
    [675] = "Cracked Orb",
    [676] = "Empty Heart",
    [681] = "Lil Portal",
    [686] = "Soul Locket",
    [692] = "Sanguine Bond",
    [702] = "Vengeful Spirit",
    [707] = "Supper",
    [714] = "Recall",
    [715] = "Hold",
    [721] = "TMTRAINER",
    [725] = "IBS",
    [726] = "Hemoptysis",
}

function C.entityKey(entity)
    return tostring(GetPtrHash(entity)) .. "@" .. tostring(entity.InitSeed)
end

return C
