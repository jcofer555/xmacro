--[[
* xmacro - skillchain and magic burst tracking.
*
* Watches action packets (0x028) for weapon skills that land on a mob, and
* remembers what each mob is "resonating" with and for how long. The macro
* bar asks it whether a weapon skill macro would close a skillchain on your
* current target (and how strong), or whether a spell macro would magic burst.
*
* Rules from the HorizonXI wiki (Category:Skillchains, Magic Burst):
*   - A weapon skill that lands makes the target resonate with its
*     attributes. The next weapon skill must land in a window of about
*     5 seconds that starts about 1 second later.
*   - A skillchain leaves the target resonating with the skillchain itself,
*     so it can be continued, and opens a magic burst window: about 3 seconds
*     after the closing weapon skill, for about 5 seconds.
*   - A weapon skill with no attributes (Spirits Within, Starlight...) or
*     one that misses doesn't change the resonance.
--]]

local data = require('scdata');

local sc = {
    -- Window timing, the same as the chains addon (Ivaar's Skillchains):
    -- a weapon skill's window opens WS_DELAY seconds after it lands and
    -- closes 7 + WS_DELAY seconds after it; after a skillchain (step 2, 3...)
    -- the next window closes 8 - step + WS_DELAY after it.
    -- The magic burst window is XIUI's (its burst notification): open right
    -- away after a skillchain and closing 8.8 s after the first one, then
    -- 1 s sooner for each further step (9.8 - depth).
    WS_DELAY  = 3,
    targets   = {},    -- [mob server id] = { props, time, chain, level, step, wait, dur }
};

-- Skillchain level of each attribute.
local LEVEL = {
    Light = 3, Darkness = 3,
    Fusion = 2, Fragmentation = 2, Gravitation = 2, Distortion = 2,
    Transfixion = 1, Liquefaction = 1, Impaction = 1, Detonation = 1,
    Compression = 1, Scission = 1, Reverberation = 1, Induration = 1,
};

-- [resonating][closing] = skillchain (HorizonXI wiki tables).
local COMBO = {
    Impaction     = { Liquefaction = 'Liquefaction', Detonation = 'Detonation' },
    Scission      = { Liquefaction = 'Liquefaction', Detonation = 'Detonation', Reverberation = 'Reverberation' },
    Reverberation = { Impaction = 'Impaction', Induration = 'Induration' },
    Induration    = { Impaction = 'Impaction', Compression = 'Compression', Reverberation = 'Fragmentation' },
    Compression   = { Detonation = 'Detonation', Transfixion = 'Transfixion' },
    Liquefaction  = { Scission = 'Scission', Impaction = 'Fusion' },
    Detonation    = { Scission = 'Scission', Compression = 'Gravitation' },
    Transfixion   = { Reverberation = 'Reverberation', Compression = 'Compression', Scission = 'Distortion' },
    Distortion    = { Fusion = 'Fusion', Gravitation = 'Darkness' },
    Gravitation   = { Fragmentation = 'Fragmentation', Distortion = 'Darkness' },
    Fusion        = { Gravitation = 'Gravitation', Fragmentation = 'Light' },
    Fragmentation = { Distortion = 'Distortion', Fusion = 'Light' },
    Light         = { Light = 'Light' },        -- Light II (level 4)
    Darkness      = { Darkness = 'Darkness' },  -- Darkness II (level 4)
};

-- Elements a skillchain can be magic burst with (0 Fire ... 7 Dark).
local BURST = {
    Liquefaction = { [0] = true },
    Induration   = { [1] = true },
    Detonation   = { [2] = true },
    Scission     = { [3] = true },
    Impaction    = { [4] = true },
    Reverberation = { [5] = true },
    Transfixion  = { [6] = true },
    Compression  = { [7] = true },
    Fusion        = { [0] = true, [6] = true },
    Fragmentation = { [2] = true, [4] = true },
    Gravitation   = { [3] = true, [7] = true },
    Distortion    = { [1] = true, [5] = true },
    Light    = { [0] = true, [2] = true, [4] = true, [6] = true },
    Darkness = { [1] = true, [3] = true, [5] = true, [7] = true },
};

local ELEMENT_NAMES = { [0] = 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };

-- Skillchain messages in the action packet's additional effect.
local CHAIN_MSG = {
    [288] = 'Light', [289] = 'Darkness', [290] = 'Gravitation', [291] = 'Fragmentation',
    [292] = 'Distortion', [293] = 'Fusion', [294] = 'Compression', [295] = 'Liquefaction',
    [296] = 'Induration', [297] = 'Reverberation', [298] = 'Transfixion', [299] = 'Scission',
    [300] = 'Detonation', [301] = 'Impaction',
    [385] = 'Light', [386] = 'Darkness', [387] = 'Gravitation', [388] = 'Fragmentation',
    [389] = 'Distortion', [390] = 'Fusion', [391] = 'Compression', [392] = 'Liquefaction',
    [393] = 'Induration', [394] = 'Reverberation', [395] = 'Transfixion', [396] = 'Scission',
    [397] = 'Detonation', [398] = 'Impaction',
};

-- Messages for a weapon skill that missed or did nothing.
local MISS_MSG = { [188] = true, [189] = true, [31] = true };

local function now() return os.clock(); end

function sc.ws_props(name)
    if (name == nil) then return nil; end
    return data.ws[name:lower()];
end

function sc.spell_element(name)
    if (name == nil) then return nil; end
    return data.spells[name:lower()];
end


-- The best skillchain closing `props` onto a target resonating with `res`.
-- Returns the skillchain name and its level (4 for Light II / Darkness II).
function sc.best(res, props)
    local best, lvl = nil, 0;
    for _, a in ipairs(res or {}) do
        for _, b in ipairs(props or {}) do
            local c = COMBO[a] and COMBO[a][b];
            if (c ~= nil) then
                local l = LEVEL[c] or 1;
                if (a == b) then l = 4; end   -- Light -> Light, Darkness -> Darkness
                if (l > lvl) then best, lvl = c, l; end
            end
        end
    end
    return best, lvl;
end

----------------------------------------------------------------------------
-- Action packets
----------------------------------------------------------------------------

-- Pet moves by action id. The chains addon's list (blood pacts and BST
-- moves by their ability ids), then the game's own ability names (as is,
-- or as a job ability id), kept only when they're a known skillchain move.
local PET_IDS = {
    [513] = 'poison nails', [528] = 'moonlit charge', [529] = 'crescent fang', [544] = 'punch',
    [546] = 'burning strike', [547] = 'double punch', [560] = 'rock throw', [562] = 'rock buster',
    [563] = 'megalith throw', [576] = 'barracuda dive', [578] = 'tail whip', [592] = 'claw',
    [608] = 'axe kick', [612] = 'double slap', [624] = 'shock strike',
};
local pet_cache = {};
local function pet_move_name(id)
    id = bit.band(id, 0xFFFF);
    if (PET_IDS[id] ~= nil) then return PET_IDS[id]; end
    if (pet_cache[id] ~= nil) then return pet_cache[id] or nil; end
    local found = false;
    pcall(function ()
        local rm = AshitaCore:GetResourceManager();
        for _, aid in ipairs({ id, id + 512 }) do
            local ab = rm:GetAbilityById(aid);
            local name = ab and ab.Name and (ab.Name[1] or ab.Name[0]);
            if (name ~= nil and data.ws[name:lower()] ~= nil) then found = name:lower(); return; end
        end
    end);
    pet_cache[id] = found;
    return found or nil;
end

-- `raw` is e.data_raw. Layout (bits, from the start of the packet):
--   40 actor (32), 72 target count (6), 82 category (4), 86 action id (32),
--   150 targets: id (32), result count (4), then each result:
--     +5 animation (12), +27 param (17), +44 message (10), +85 add. effect
--     flag (1) [+ kind 6, info 4, param 17, message 10], spikes flag (1)
--     [+ kind 6, info 4, param 14, message 10].
function sc.on_action(raw)
    local function u(pos, len) return ashita.bits.unpack_be(raw, 0, pos, len); end
    local category = u(82, 4);
    -- 3 = weapon skill finished; 13 = a pet's move (an avatar's blood pact, a
    -- BST pet's Ready move). Some servers send pet moves as 11 with message
    -- 110/317, like the chains addon handles.
    if (category ~= 3 and category ~= 13 and category ~= 11) then return; end
    local id = u(86, 32);
    local ws;
    if (category == 3) then
        ws = data.ws_by_id[id];
    else
        local first_msg = u(150 + 36 + 44, 10);
        if (category == 11 and first_msg ~= 110 and first_msg ~= 317) then return; end
        ws = pet_move_name(id);
    end
    local props = ws and data.ws[ws];

    local pos = 150;
    for _ = 1, u(72, 6) do
        local tid, count = u(pos, 32), u(pos + 32, 4);
        pos = pos + 36;
        for _ = 1, count do
            local message = u(pos + 44, 10);
            pos = pos + 85;
            local add_msg = nil;
            if (u(pos, 1) == 1) then
                add_msg = u(pos + 28, 10);
                pos = pos + 37;
            end
            pos = pos + 1;
            if (u(pos, 1) == 1) then pos = pos + 34; end
            pos = pos + 1;

            local chain = add_msg and CHAIN_MSG[add_msg];
            if (chain ~= nil) then
                -- A skillchain: the target now resonates with it and a burst window opens.
                local prev = sc.targets[tid];
                local level = LEVEL[chain] or 1;
                if (prev and prev.chain == chain and (chain == 'Light' or chain == 'Darkness')) then level = 4; end
                local step = ((prev and prev.step) or 1) + 1;
                sc.targets[tid] = { props = { chain }, time = now(), chain = chain, level = level,
                                    step = step, wait = sc.WS_DELAY, dur = 8 - step + sc.WS_DELAY,
                                    mb_dur = 9.8 - (step - 1) };
            elseif (props ~= nil and not MISS_MSG[message]) then
                sc.targets[tid] = { props = props, time = now(), chain = nil, level = 0, ws = ws,
                                    step = 1, wait = sc.WS_DELAY, dur = 7 + sc.WS_DELAY };
            end
        end
    end
end

----------------------------------------------------------------------------
-- Questions from the macro bar
----------------------------------------------------------------------------

-- The resonance on a mob, or nil once it has worn off.
function sc.state(tid)
    local s = tid and sc.targets[tid];
    if (s == nil) then return nil; end
    local age = now() - s.time;
    if (age > math.max(s.dur or 10, s.mb_dur or 0)) then
        sc.targets[tid] = nil;
        return nil;
    end
    return s, age;
end

-- Would weapon skill `name` close a skillchain on `tid`? Returns chain, level.
function sc.ws_marker(tid, name)
    local s, age = sc.state(tid);
    if (s == nil or age > (s.dur or 10)) then return nil; end
    if (s.level >= 4) then return nil; end   -- nothing follows Light II / Darkness II
    return sc.best(s.props, sc.ws_props(name));
end

-- The weapon skill ids the game uses, mapped to their names.
function sc.ws_ids() return data.ws_by_id; end

-- Which of `names` would close a skillchain on `tid` right now: a list of
-- { name, chain, level }, strongest first.
function sc.closers(tid, names)
    local out = {};
    if (tid == nil) then return out; end
    for _, name in ipairs(names or {}) do
        local chain, lvl = sc.ws_marker(tid, name);
        if (chain ~= nil) then out[#out + 1] = { name = name, chain = chain, level = lvl }; end
    end
    table.sort(out, function (a, b)
        if (a.level ~= b.level) then return a.level > b.level; end
        return a.name < b.name;
    end);
    return out;
end

-- Would spell `name` magic burst on `tid`? Returns the skillchain name.
function sc.mb_marker(tid, name)
    local s, age = sc.state(tid);
    if (s == nil or s.chain == nil or age > (s.mb_dur or 0)) then return nil; end
    local el = sc.spell_element(name);
    if (el ~= nil and BURST[s.chain] and BURST[s.chain][el]) then return s.chain; end
    return nil;
end

-- What the skillchain notice shows, or nil when nothing is open on `tid`.
-- After an opener: the weapon skill, its properties and the timer. After a
-- skillchain: the chain, its level and step, the burst elements and seconds
-- left, the weapon skill timer ("Wait 2" / "Go! 6"), and how long until it
-- all wears off.
function sc.notice(tid)
    local s, age = sc.state(tid);
    if (s == nil) then return nil; end
    if (s.chain == nil) then
        -- An opener: the weapon skill and what the target resonates with,
        -- and the window for the next weapon skill.
        if (age > (s.dur or 10)) then return nil; end
        local secs = math.floor(age);
        return { opener = true, ws = s.ws, props = table.concat(s.props or {}, '/'), first = (s.props or {})[1],
                 level = 0, step = 1, age = age, left = (s.dur or 10) - age,
                 timer = (secs < (s.wait or 0)) and ('Wait %d'):format((s.wait or 0) - secs)
                                                or ('Go! %d'):format(math.max(0, (s.dur or 10) - secs)) };
    end
    local n = { chain = s.chain, level = s.level, step = s.step or 2, age = age,
                left = math.max(s.dur or 0, s.mb_dur or 0) - age };
    if (age <= (s.mb_dur or 0)) then
        local els = {};
        for el = 0, 7 do if (BURST[s.chain][el]) then els[#els + 1] = ELEMENT_NAMES[el]; end end
        n.burst, n.burst_left = table.concat(els, '/'), (s.mb_dur or 0) - age;
    end
    if (age <= (s.dur or 10) and s.level < 4) then
        local secs = math.floor(age);
        n.timer = (secs < (s.wait or 0)) and ('Wait %d'):format((s.wait or 0) - secs)
                                         or ('Go! %d'):format(math.max(0, (s.dur or 10) - secs));
    end
    return n;
end

-- A short line for the bar's header, or nil, and the weapon skill timer on
-- its own ("Wait 2" / "Go! 6", or nil) so the bar can colour it. The weapon skill window is
-- shown like the chains addon ("Wait 2", then "Go! 6"), the burst window
-- like XIUI's burst notification (seconds left with one decimal).
function sc.status(tid)
    local s, age = sc.state(tid);
    if (s == nil) then return nil; end
    local secs = math.floor(age);
    local timer = nil;
    if (age <= (s.dur or 10) and s.level < 4) then
        timer = (secs < (s.wait or 0)) and ('Wait %d'):format((s.wait or 0) - secs)
                                       or ('Go! %d'):format(math.max(0, (s.dur or 10) - secs));
    end
    if (s.chain ~= nil) then
        local burst = nil;
        if (age <= (s.mb_dur or 0)) then
            local els = {};
            for el = 0, 7 do if (BURST[s.chain][el]) then els[#els + 1] = ELEMENT_NAMES[el]; end end
            burst = ('Burst: %s %.1fs'):format(table.concat(els, '/'), (s.mb_dur or 0) - age);
        end
        if (burst == nil and timer == nil) then return nil; end
        return ('Step %d: %s%s!%s'):format(s.step or 2, s.chain, (s.level >= 4) and ' II' or '',
                                           burst and ('  ' .. burst) or ''), timer;
    end
    if (timer == nil) then return nil; end
    return ('Resonating: %s'):format(table.concat(s.props, '/')), timer;
end

return sc;
