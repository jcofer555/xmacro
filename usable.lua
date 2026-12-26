--[[
* xmacro - can a macro be used right now?
*
* A macro is greyed out on the bar when none of its action lines can be
* used now. One usable line is enough to keep it active. Lines checked:
*   /item  - you have the item (inventory, temporary items, wardrobes)
*   /ja    - you have the ability and its recast is ready
*   /pet   - you have a pet and the command's recast is ready
*   /ma (/magic /nin /ninjutsu /song /sing) - you know the spell, your
*            job/level can cast it, enough MP, recast ready
*   /ws    - 100% TP or more
* Other lines (/equip, chat, /wait...) are not checked. A macro with no
* checked lines is always active.
*
* Also: "/xm if have <item>", "/xm if nothave <item>", "/xm if ready <item>",
* "/xm if notready <item>", "/xm else" and "/xm end" lines pick which lines
* of a macro run, based on what you carry and whether its recast is over.
*
* Enchanted gear (Warp Cudgel, Dream Boots +1...) keeps its timers in the
* item's extra data: bytes 5-8 = when it can be used again, bytes 9-12 =
* when it is ready after being equipped (only while worn, Flags == 5).
* Both are game timestamps; + 0x3C307D70 turns them into the game's clock.
* Same layout as tCrossBar (Thorny) and XIUI's item recast library.
--]]

local usable = {};

local CONTAINERS = { 0, 3, 8, 10, 11, 12, 13, 14, 15, 16 };   -- inventory, temp items, wardrobes
local inv_cache, inv_at = {}, -1;
local macro_cache, cache_size = {}, 0;   -- by the macro's text

local function now() return os.clock(); end

local function mm() return AshitaCore:GetMemoryManager(); end
local function res() return AshitaCore:GetResourceManager(); end

-- Finds an item by the name used in a macro. The game's short name
-- ("Pet Fd. Epsilon") works directly; the full name the game also accepts
-- ("Pet Food Epsilon", from "pet food epsilon biscuit") is looked up in the
-- items' long names once, then remembered.
local item_names, long_names = {}, nil;
local function scan_long_names()
    long_names = {};
    pcall(function ()
        local r = res();
        for id = 1, 0x7000 do
            local it = r:GetItemById(id);
            if (it ~= nil) then
                local okn, ln = pcall(function () return it.LogNameSingular[2] or it.LogNameSingular[0]; end);
                if (okn and type(ln) == 'string' and ln ~= '') then
                    ln = ln:lower():gsub('^an? ', ''):gsub('^pairs? of ', ''):gsub('^suits? of ', '');
                    if (long_names[ln] == nil) then long_names[ln] = id; end
                end
            end
        end
    end);
end
function usable.find_item(name)
    if (name == nil or name == '') then return nil; end
    local ok, item = pcall(function () return res():GetItemByName(name, 0); end);
    if (ok and item ~= nil) then return item; end
    local key = name:lower();
    local id = item_names[key];
    if (id == nil) then
        if (long_names == nil) then scan_long_names(); end
        id = long_names[key];
        if (id == nil) then
            -- "Pet Food Epsilon" for "pet food epsilon biscuit".
            for ln, lid in pairs(long_names) do
                if (ln:sub(1, #key + 1) == key .. ' ') then id = lid; break; end
            end
        end
        item_names[key] = id or false;
    end
    if (not id) then return nil; end
    local ok2, it = pcall(function () return res():GetItemById(id); end);
    return ok2 and it or nil;
end

-- Item counts by id, refreshed twice a second.
local function inventory()
    if (now() - inv_at < 0.5) then return inv_cache; end
    inv_at = now();
    local t = {};
    local ok = pcall(function ()
        local inv = mm():GetInventory();
        for _, c in ipairs(CONTAINERS) do
            local okc, max = pcall(function () return inv:GetContainerCountMax(c); end);
            if (okc and max ~= nil) then
                for i = 0, max do
                    local it = inv:GetContainerItem(c, i);
                    if (it ~= nil and it.Id ~= nil and it.Id ~= 0 and it.Id ~= 65535) then
                        t[it.Id] = (t[it.Id] or 0) + (it.Count or 1);
                    end
                end
            end
        end
    end);
    if (ok) then inv_cache = t; end
    return inv_cache;
end

-- Bags the game can't use or equip from (anything not in CONTAINERS).
local STORED = { [5] = 'Mog Satchel', [6] = 'Mog Sack', [7] = 'Mog Case', [1] = 'Mog Safe',
                 [9] = 'Mog Safe 2', [2] = 'Storage', [4] = 'Mog Locker' };
local STORED_ORDER = { 5, 6, 7, 1, 9, 2, 4 };

-- Where an item is when you don't have it where it can be used:
-- 'Mog Satchel', 'Mog Sack'... or nil.
function usable.stored_in(name)
    if (usable.has_item(name)) then return nil; end
    local okr, item = pcall(usable.find_item, name);
    if (not okr or item == nil) then return nil; end
    local where = nil;
    pcall(function ()
        local inv = mm():GetInventory();
        for _, c in ipairs(STORED_ORDER) do
            local okc, max = pcall(function () return inv:GetContainerCountMax(c); end);
            if (okc and max ~= nil and max > 0) then
                for i = 0, max do
                    local it = inv:GetContainerItem(c, i);
                    if (it ~= nil and it.Id == item.Id and (it.Count or 1) > 0) then where = STORED[c]; return; end
                end
            end
        end
    end);
    return where;
end

----------------------------------------------------------------------------
-- Enchanted item timers
----------------------------------------------------------------------------

local VANA_OFFSET = 0x3C307D70;
local CLOCK_PATTERN = '8B0D????????8B410C8B49108D04808D04808D04808D04C1C3';
local clock_ptr = nil;

-- The game's own clock (UTC seconds); the PC clock if it can't be found.
function usable.game_time()
    if (clock_ptr == nil) then
        clock_ptr = 0;
        pcall(function ()
            local p = ashita.memory.find('FFXiMain.dll', 0, CLOCK_PATTERN, 2, 0);
            if (p == nil or p == 0) then return; end
            p = ashita.memory.read_uint32(p);
            if (p == nil or p == 0) then return; end
            p = ashita.memory.read_uint32(p);
            if (p ~= nil and p ~= 0) then clock_ptr = p; end
        end);
    end
    if (clock_ptr ~= 0) then
        local ok, t = pcall(ashita.memory.read_uint32, clock_ptr + 0x0C);
        if (ok and t ~= nil and t > 0) then return t; end
    end
    return os.time();
end

local function u32(s, i)
    if (type(s) ~= 'string' or #s < i + 3) then return 0; end
    local a, b, c, d = s:byte(i, i + 3);
    return a + b * 256 + c * 65536 + d * 16777216;
end

-- Is this item something you wear (so it can have timers)?
local function is_gear(item)
    local ok, slots = pcall(function () return item.Slots; end);
    return ok and slots ~= nil and slots ~= 0;
end

-- Timers of a piece of enchanted gear, read fresh (no cache):
--   found, equipped, use_left (secs until its recast is over),
--   equip_left (secs until it can be used after equipping; 0 if not worn),
--   stamp (changes when it is used), gear (false for normal items).
-- nil if it can't be read. Cached for half a second unless fresh is true.
local timer_cache, timer_size = {}, 0;
function usable.item_timer(name, fresh)
    local c = timer_cache[name];
    if (not fresh and c ~= nil and now() - c.at < 0.5) then return c.info; end
    local info = usable.read_timer(name);
    if (c == nil) then
        timer_size = timer_size + 1;
        if (timer_size > 200) then timer_cache, timer_size = {}, 1; end
    end
    timer_cache[name] = { at = now(), info = info };
    return info;
end

function usable.read_timer(name)
    local okr, item = pcall(usable.find_item, name);
    if (not okr or item == nil) then return nil; end
    local info = { found = false, equipped = false, use_left = 0, equip_left = 0, stamp = 0, gear = is_gear(item) };
    local ok = pcall(function ()
        local inv = mm():GetInventory();
        local nowt = usable.game_time();
        local best = nil;
        for _, c in ipairs(CONTAINERS) do
            local okc, max = pcall(function () return inv:GetContainerCountMax(c); end);
            if (okc and max ~= nil) then
                for i = 0, max do
                    local it = inv:GetContainerItem(c, i);
                    if (it ~= nil and it.Id == item.Id and (it.Count or 1) > 0) then
                        local ex = it.Extra;
                        local use_at = u32(ex, 5);
                        local e = {
                            equipped = (it.Flags == 5),
                            stamp    = use_at,
                            use_left = (use_at > 0) and math.max(0, use_at + VANA_OFFSET - nowt) or 0,
                            equip_left = 0,
                        };
                        if (e.equipped) then
                            local eq_at = u32(ex, 9);
                            if (eq_at > 0) then e.equip_left = math.max(0, eq_at + VANA_OFFSET - nowt); end
                        end
                        -- Prefer the one you're wearing, then the one ready soonest.
                        if (best == nil or (e.equipped and not best.equipped)
                            or (e.equipped == best.equipped and e.use_left < best.use_left)) then
                            best = e;
                        end
                    end
                end
            end
        end
        if (best ~= nil) then
            info.found, info.equipped, info.stamp = true, best.equipped, best.stamp;
            info.use_left, info.equip_left = best.use_left, best.equip_left;
        end
    end);
    if (not ok) then return nil; end
    return info;
end

-- You have it, and (for gear) you can equip it and its recast is over. The wait after equipping
-- doesn't count: that's what "/xm use" waits out.
function usable.ready(name)
    if (not usable.has_item(name)) then return false; end
    local okr, item = pcall(usable.find_item, name);
    if (not okr or item == nil or not is_gear(item)) then return true; end
    -- Gear you can't put on (level or job) can't be used either.
    if (not usable.can_equip(name)) then return false; end
    local t = usable.item_timer(name);
    if (t == nil) then return true; end
    return t.use_left <= 0;
end

-- "Name" or Name before the target ( <t> / <me> ).
local function action_name(rest)
    local q = rest:match('^"([^"]+)"');
    if (q ~= nil) then return q; end
    local w = rest:match('^([^<]+)');
    return w and (w:gsub('%s+$', '')) or nil;
end

function usable.has_item(name)
    if (name == nil or name == '') then return false; end
    local ok, item = pcall(usable.find_item, name);
    if (not ok or item == nil) then return false; end
    return (inventory()[item.Id] or 0) > 0;
end

-- Abilities that hold charges share one timer that counts down until all
-- charges are back. HorizonXI wiki: Ready (BST pet moves, timer 102) has 3
-- charges, 45s each (2:15 for all three). The timer's modifier (merits,
-- gear) changes the total by that many seconds. Timers are in 1/60s.
local CHARGED = { [102] = { secs = 135, charges = 3 } };

-- Charges left for a charged timer, from its remaining time.
function usable.charges_left(timer, mod, info)
    if (timer == nil or timer <= 0) then return info.charges; end
    local full = 60 * (info.secs + (mod or 0));
    if (full <= 0) then return 0; end
    local per = full / info.charges;
    return math.max(0, math.floor((full - timer) / per + 1e-6));
end

-- Ready moves that use more than one charge (from Windower's ability
-- resources, where the charge count is kept as the move's MP cost). The
-- game's own ability data is checked too, and the higher number wins.
local READY_COST = {
    ['??? needles'] = 3, ['acid mist'] = 2, ['aqua breath'] = 3, ['blaster'] = 2,
    ['bubble curtain'] = 3, ['charged whisker'] = 2, ['chomp rush'] = 3, ['corrosive ooze'] = 3,
    ['crossthrash'] = 2, ['dark spore'] = 3, ['dream flower'] = 2, ['extirpating salvo'] = 2,
    ['fantod'] = 2, ['filamented hold'] = 2, ['fluid spread'] = 2, ['foul waters'] = 2,
    ['gloeosuccus'] = 2, ['gloom spray'] = 2, ['hi-freq field'] = 2, ['hoof volley'] = 3,
    ['infrasonics'] = 2, ['intimidate'] = 2, ['jettatura'] = 3, ['mega scissors'] = 2,
    ['nectarous deluge'] = 2, ['nepenthic plunge'] = 3, ['noisome powder'] = 2, ['numbshroom'] = 2,
    ['pentapeck'] = 3, ['pestilent plume'] = 2, ['predatory glare'] = 2, ['purulent ooze'] = 2,
    ['queasyshroom'] = 2, ['rage'] = 2, ['rhinowrecker'] = 2, ['roar'] = 2, ['sandblast'] = 2,
    ['scissor guard'] = 2, ['shakeshroom'] = 2, ['sheep song'] = 2, ['silence gas'] = 3,
    ['spider web'] = 2, ['stink bomb'] = 2, ['swooping frenzy'] = 2, ['tegmina buffet'] = 2,
    ['toxic spit'] = 2, ['tp drainkiss'] = 3, ['venom shower'] = 2, ['venom spray'] = 2,
    ['water wall'] = 3, ['wild carrot'] = 2, ['wing slap'] = 2, ['zealous snort'] = 3,
};

local function charge_cost(ab, info, name)
    local c = READY_COST[(name or ''):lower()] or 1;
    local okm, m = pcall(function () return tonumber(ab.ManaCost); end);
    if (okm and m ~= nil and m > c and m <= info.charges) then c = m; end
    if (c > info.charges) then c = info.charges; end
    return c;
end

-- The timer's modifier, in seconds. Merits and gear only shorten Ready, so
-- anything outside -60..0 is taken as not being a modifier at all.
local function timer_mod(rc, i)
    local okm, mod = pcall(function () return rc:GetAbilityCalc2(i); end);
    mod = okm and tonumber(mod) or 0;
    if (mod > 0 or mod < -60) then mod = 0; end
    return mod;
end

-- For /xm charges: what xmacro sees for Ready right now.
function usable.ready_debug(name)
    local rc = mm():GetRecast();
    local info = CHARGED[102];
    local out = { timer = 0, raw_mod = nil, mod = 0 };
    for i = 0, 31 do
        if (rc:GetAbilityTimerId(i) == 102) then
            out.timer = rc:GetAbilityTimer(i) or 0;
            local okm, m = pcall(function () return rc:GetAbilityCalc2(i); end);
            out.raw_mod = okm and m or 'n/a';
            out.mod = timer_mod(rc, i);
            break;
        end
    end
    out.left = usable.charges_left(out.timer, out.mod, info);
    if (name ~= nil and name ~= '') then
        local ab = res():GetAbilityByName(name, 0);
        if (ab ~= nil) then
            out.cost = charge_cost(ab, info, name);
            local okm, m = pcall(function () return ab.ManaCost; end);
            out.data_cost = okm and m or 'n/a';
        end
    end
    return out;
end

local function ability_ready(ab, name)
    local rc = mm():GetRecast();
    local charged = CHARGED[ab.RecastTimerId];
    if (charged ~= nil) then
        for i = 0, 31 do
            if (rc:GetAbilityTimerId(i) == ab.RecastTimerId) then
                local t = rc:GetAbilityTimer(i);
                if (t ~= nil and t > 0) then
                    return usable.charges_left(t, timer_mod(rc, i), charged) >= charge_cost(ab, charged, name);
                end
            end
        end
        return true;
    end
    for i = 0, 31 do
        if (rc:GetAbilityTimerId(i) == ab.RecastTimerId and rc:GetAbilityTimer(i) > 0) then
            -- Slot 0 is the one-hour ability; other empty slots also read id 0 with no timer.
            if (ab.RecastTimerId ~= 0 or i == 0) then return false; end
        end
    end
    return true;
end

local function has_pet()
    local party = mm():GetParty();
    local idx = party:GetMemberTargetIndex(0);
    local pet = mm():GetEntity():GetPetTargetIndex(idx);
    return pet ~= nil and pet ~= 0;
end

local function spell_ok(sp)
    local player = mm():GetPlayer();
    if (not player:HasSpell(sp.Index)) then return false; end
    -- Your main or support job must be able to cast it at its level.
    local okl, can = pcall(function ()
        local mj, ml = player:GetMainJob(), player:GetMainJobLevel();
        local sj, sl = player:GetSubJob(), player:GetSubJobLevel();
        local rm = sp.LevelRequired[mj + 1];
        local rs = sp.LevelRequired[sj + 1];
        return (rm ~= nil and rm ~= -1 and rm <= ml) or (rs ~= nil and rs ~= -1 and rs <= sl);
    end);
    if (okl and can == false) then return false; end
    if (mm():GetParty():GetMemberMP(0) < (sp.ManaCost or 0)) then return false; end
    return mm():GetRecast():GetSpellTimer(sp.Index) == 0;
end

-- Zones where pets can't be called: towns, Mog houses, the airships and a
-- few others (LandSandBoat's zone data: no "pet" flag). Avatars and spirits
-- can't be summoned there, and Call Beast / Call Wyvern can't be used.
local NO_PET_ZONES = {};
for _, z in ipairs({ 0, 26, 50, 53, 70, 131, 199, 214, 219, 223, 224, 225, 226, 230, 231, 232, 233, 234, 235, 236,
                     237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248, 249, 250, 251, 252, 256, 257, 277,
                     280, 281, 282, 283, 284, 285, 292 }) do
    NO_PET_ZONES[z] = true;
end
local SUMMONS = {
    ['carbuncle'] = true, ['ifrit'] = true, ['shiva'] = true, ['garuda'] = true, ['titan'] = true, ['ramuh'] = true,
    ['leviathan'] = true, ['fenrir'] = true, ['diabolos'] = true, ['cait sith'] = true, ['siren'] = true,
    ['fire spirit'] = true, ['ice spirit'] = true, ['air spirit'] = true, ['earth spirit'] = true,
    ['thunder spirit'] = true, ['water spirit'] = true, ['light spirit'] = true, ['dark spirit'] = true,
};
local PET_ABILITIES = { ['call beast'] = true, ['bestial loyalty'] = true, ['call wyvern'] = true };

-- Are you in a zone where pets can't be called (town, airship...)?
function usable.no_pet_zone()
    local ok, z = pcall(function () return mm():GetParty():GetMemberZone(0); end);
    return ok and NO_PET_ZONES[tonumber(z) or -1] == true;
end
usable.NO_PET_ZONES = NO_PET_ZONES;

-- A summon (avatar, spirit) or pet-calling ability that can't work in this zone.
function usable.blocked_here(name)
    if (type(name) ~= 'string') then return false; end
    local low = name:lower();
    if (not SUMMONS[low] and not PET_ABILITIES[low]) then return false; end
    return usable.no_pet_zone();
end

-- Ninjutsu needs its tool in your inventory.
local NIN_TOOLS = {
    ['tonko: ichi'] = 'Shinobi-Tabi', ['tonko: ni'] = 'Shinobi-Tabi',
    ['utsusemi: ichi'] = 'Shihei', ['utsusemi: ni'] = 'Shihei',
};

-- Can you cast this spell right now (known, job/level, MP, recast, ninja tool)?
function usable.can_cast(name)
    if (name == nil or name == '') then return false; end
    local ok, r = pcall(function ()
        local sp = res():GetSpellByName(name, 0);
        if (sp == nil) then return false; end
        if (usable.blocked_here(name)) then return false; end   -- no summoning in town or on the airship
        local tool = NIN_TOOLS[name:lower()];
        if (tool ~= nil and not usable.has_item(tool)) then return false; end
        return spell_ok(sp);
    end);
    return ok and r == true;
end

local SPELL_CMDS = { ['/ma'] = true, ['/magic'] = true, ['/nin'] = true, ['/ninjutsu'] = true, ['/song'] = true, ['/sing'] = true };

-- Spell tiers: "Cure IV" -> Cure III, Cure II, Cure; "Utsusemi: Ni" ->
-- Utsusemi: Ichi. The names below the one given, highest first (only ones
-- the game knows). Nothing for a spell without tiers.
local ROMAN = { 'II', 'III', 'IV', 'V', 'VI' };
local NIN = { 'Ichi', 'Ni', 'San' };
function usable.lower_tiers(name)
    local out = {};
    if (type(name) ~= 'string') then return out; end
    local base, num = name:match('^(.-)%s+([IVX]+)$');
    local list, at;
    if (base ~= nil) then
        for i, r in ipairs(ROMAN) do if (r == num) then at = i; end end
        if (at == nil) then return out; end
        for i = at - 1, 1, -1 do out[#out + 1] = base .. ' ' .. ROMAN[i]; end
        out[#out + 1] = base;
    else
        local b2, t = name:match('^(.-:)%s*(%a+)$');
        if (b2 == nil) then return out; end
        for i, n in ipairs(NIN) do if (n:lower() == t:lower()) then at = i; end end
        if (at == nil) then return out; end
        for i = at - 1, 1, -1 do out[#out + 1] = b2 .. ' ' .. NIN[i]; end
    end
    list = {};
    for _, n in ipairs(out) do
        local ok, sp = pcall(function () return res():GetSpellByName(n, 0); end);
        if (ok and sp ~= nil) then list[#list + 1] = n; end
    end
    return list;
end

-- Every tier of a spell, highest first: "Cure II" -> Cure VI ... Cure
-- (only the ones the game knows).
function usable.all_tiers(name)
    local out = {};
    if (type(name) ~= 'string') then return out; end
    local cands = {};
    local b2 = name:match('^(.-:)%s*%a+$');
    if (b2 ~= nil) then
        for i = #NIN, 1, -1 do cands[#cands + 1] = b2 .. ' ' .. NIN[i]; end
    else
        local base = name:match('^(.-)%s+[IVX]+$') or name;
        for i = #ROMAN, 1, -1 do cands[#cands + 1] = base .. ' ' .. ROMAN[i]; end
        cands[#cands + 1] = base;
    end
    for _, n in ipairs(cands) do
        local ok, sp = pcall(function () return res():GetSpellByName(n, 0); end);
        if (ok and sp ~= nil) then out[#out + 1] = n; end
    end
    if (#out < 2) then return {}; end   -- no tiers
    return out;
end

-- For a macro marked "always use my best tier": the highest tier of the
-- line's spell you can cast right now, whatever tier the macro names.
function usable.best_line(line)
    if (type(line) ~= 'string') then return line, nil; end
    local cmd, rest = line:match('^(/%S+)%s+(.+)$');
    if (cmd == nil or not SPELL_CMDS[cmd:lower()]) then return line, nil; end
    local name = action_name(rest);
    if (name == nil) then return line, nil; end
    for _, t in ipairs(usable.all_tiers(name)) do
        if (usable.can_cast(t)) then
            if (t == name) then return line, nil; end
            local tail = rest:match('^"[^"]+"(.*)$') or rest:sub(#name + 1);
            return ('%s "%s"%s'):format(cmd, t, tail), t;
        end
    end
    return line, nil;
end

-- A spell line whose spell you can't cast right now (not learned, level,
-- MP, recast) becomes the next tier down you can cast: "/ma "Cure IV" <t>"
-- sends Cure III, then Cure II, then Cure. Other lines come back as they are.
-- Also returns the spell it picked (or nil when nothing changed).
-- rest_lines: the macro's other lines. When they already name a lower tier
-- (a macro that lists Stone IV, Stone III, Stone II...), that line is left
-- to do it, so the same spell isn't sent twice.
usable.tier_down = true;
function usable.tier_line(line, rest_lines)
    if (not usable.tier_down or type(line) ~= 'string') then return line, nil; end
    local cmd, rest = line:match('^(/%S+)%s+(.+)$');
    if (cmd == nil or not SPELL_CMDS[cmd:lower()]) then return line, nil; end
    local name = action_name(rest);
    if (name == nil or usable.can_cast(name)) then return line, nil; end
    local lowers = usable.lower_tiers(name);
    if (type(rest_lines) == 'table' and #lowers > 0) then
        local named = {};
        for _, l in ipairs(rest_lines) do
            local c2, r2 = (type(l) == 'string' and l or ''):match('^%s*(/%S+)%s+(.+)$');
            if (c2 ~= nil and SPELL_CMDS[c2:lower()]) then
                local n2 = action_name(r2);
                if (n2 ~= nil) then named[n2:lower()] = true; end
            end
        end
        for _, lower in ipairs(lowers) do
            if (named[lower:lower()]) then return line, nil; end
        end
    end
    for _, lower in ipairs(lowers) do
        if (usable.can_cast(lower)) then
            local tail = rest:match('^"[^"]+"(.*)$') or rest:sub(#name + 1);
            return ('%s "%s"%s'):format(cmd, lower, tail), lower;
        end
    end
    return line, nil;
end

-- true / false for a checked action line, nil for a line that isn't checked.
function usable.line(line)
    local cmd, rest = line:match('^(/%S+)%s+(.+)$');
    if (cmd == nil) then return nil; end
    cmd = cmd:lower();
    local name = action_name(rest);
    if (name == nil) then return nil; end
    local ok, r = pcall(function ()
        if (cmd == '/item' or cmd == '/i') then
            return usable.ready(name);
        elseif (cmd == '/xm' or cmd == '/xmacro') then
            -- /xm use "Item" <me>: the item, waiting for it to be ready after equipping.
            local what = rest:match('^[uU][sS][eE]%s+(.+)$');
            if (what == nil) then return nil; end
            local n = action_name(what);
            if (n == nil) then return nil; end
            return usable.ready(n);
        elseif (cmd == '/ja' or cmd == '/jobability') then
            local ab = res():GetAbilityByName(name, 0);
            if (ab == nil) then return nil; end
            if (not mm():GetPlayer():HasAbility(ab.Id)) then return false; end
            if (usable.blocked_here(name)) then return false; end   -- Call Beast in town...
            return ability_ready(ab);
        elseif (cmd == '/pet') then
            local ab = res():GetAbilityByName(name, 0);
            if (ab == nil) then return nil; end
            if (not has_pet()) then return false; end
            return ability_ready(ab, name);
        elseif (SPELL_CMDS[cmd]) then
            local sp = res():GetSpellByName(name, 0);
            if (sp == nil) then return nil; end
            if (usable.can_cast(name)) then return true; end
            -- A lower tier that would be sent instead counts too.
            local _, lower = usable.tier_line(line);
            return lower ~= nil;
        elseif (cmd == '/ws' or cmd == '/weaponskill') then
            return mm():GetParty():GetMemberTP(0) >= 1000;
        end
        return nil;
    end);
    if (not ok) then return nil; end   -- couldn't tell: don't grey it out
    return r;
end

-- Are you wearing this item right now?
function usable.worn(name)
    if (name == nil or name == '') then return false; end
    local t = usable.read_timer(name);
    return t ~= nil and t.equipped == true;
end

-- Status effects by name. The common ones are fixed; others are looked up
-- in the game's own list of names once.
local BUFF_IDS = { sneak = 71, invisible = 69, reraise = 113 };
local buff_names = nil;
local function buff_id(name)
    local low = name:lower();
    if (BUFF_IDS[low] ~= nil) then return BUFF_IDS[low]; end
    if (buff_names == nil) then
        buff_names = {};
        pcall(function ()
            for i = 0, 1023 do
                local n = res():GetString('buffs.names', i);
                if (n ~= nil and n ~= '' and buff_names[n:lower()] == nil) then buff_names[n:lower()] = i; end
            end
        end);
    end
    return buff_names[low];
end

-- Is this status effect on you right now (Sneak, Invisible, Reraise...)?
function usable.has_buff(name)
    if (name == nil or name == '') then return false; end
    local id = buff_id(name);
    if (id == nil) then return false; end
    local ok, r = pcall(function ()
        local buffs = mm():GetPlayer():GetBuffs();
        if (buffs == nil) then return false; end
        for _, b in pairs(buffs) do
            if (b == id) then return true; end
        end
        return false;
    end);
    return ok and r == true;
end

-- Party members' status effects, from the game's party buff packet (0x076):
-- up to 5 members, each 0x30 bytes from offset 4: server id (u32), index,
-- then 8 bytes of high bits (2 per effect) and 32 low bytes.
usable.party_buffs = {};
function usable.on_party_buffs(data)
    if (type(data) ~= 'string' or #data < 4 + 0x30) then return; end
    local fresh = {};
    for i = 0, 4 do
        local base = 4 + i * 0x30;   -- 0-based offset
        if (#data < base + 0x30) then break; end
        local b1, b2, b3, b4 = data:byte(base + 1, base + 4);
        local id = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216;
        if (id ~= 0) then
            local list = {};
            for j = 0, 31 do
                local low = data:byte(base + 16 + j + 1);
                local hi = math.floor(data:byte(base + 8 + math.floor(j / 4) + 1) / (4 ^ (j % 4))) % 4;
                local b = low + 256 * hi;
                if (low ~= 0xFF and b > 0) then list[#list + 1] = b; end
            end
            fresh[id] = list;
        end
    end
    usable.party_buffs = fresh;
end

-- Does your current target have this status effect? You (target yourself or
-- nothing targeted) use your own effects; a party member uses the party
-- buff packet. Anyone else: no.
function usable.target_has_buff(name)
    if (name == nil or name == '') then return false; end
    local ok, r = pcall(function ()
        local m = mm();
        local idx = m:GetTarget():GetTargetIndex(0);
        local me = m:GetParty():GetMemberServerId(0);
        if (idx == nil or idx == 0) then return usable.has_buff(name); end
        local sid = m:GetEntity():GetServerId(idx);
        if (sid == me) then return usable.has_buff(name); end
        local id = buff_id(name);
        local list = usable.party_buffs[sid];
        if (id == nil or list == nil) then return false; end
        for _, b in ipairs(list) do if (b == id) then return true; end end
        return false;
    end);
    return ok and r == true;
end

-- Your main job's short name (WHM, PLD...), or nil.
function usable.main_job()
    local ok, s = pcall(function ()
        local id = mm():GetPlayer():GetMainJob();
        if (id == nil or id == 0) then return nil; end
        return res():GetString('jobs.names_abbr', id);
    end);
    return ok and s or nil;
end

-- "PLD", "RDM WHM", "RDM/WHM" or "RDM, WHM": is your main job one of them?
function usable.is_job(list, job)
    job = job or usable.main_job();
    if (job == nil or list == nil) then return false; end
    job = job:upper();
    for w in list:gmatch('[%a]+') do
        if (w:upper() == job) then return true; end
    end
    return false;
end

-- Should the macro runner leave this line out? Checked just before the line
-- is sent. Returns a reason ('missing', 'worn', 'unavailable') or nil.
--   /equip <slot> "Item": you don't have it, or you're already wearing it
--                         (equipping it again would take it off)
--   /item, /ja, /pet, /ma, /ws: the same check that greys out a macro (you
--                         don't have it, can't use it on this job, recast,
--                         MP, TP)
-- Anything it can't tell about is sent as usual.
function usable.skip(line)
    if (type(line) ~= 'string') then return nil; end
    local slot, rest = line:match('^/[eE][qQ][uU][iI][pP]%s+(%S+)%s+(.+)$');
    if (slot ~= nil) then
        local name = action_name(rest);
        if (name == nil) then return nil; end
        local ok, item = pcall(usable.find_item, name);
        if (not ok or item == nil) then return nil; end
        if (not usable.has_item(name)) then return 'missing'; end
        if (usable.worn(name)) then return 'worn'; end
        return nil;
    end
    local cmd = line:match('^(/%S+)');
    if (cmd == nil) then return nil; end
    cmd = cmd:lower();
    if (cmd == '/xm' or cmd == '/xmacro') then return nil; end   -- "/xm use" waits for its item itself
    if (usable.line(line) == false) then return 'unavailable'; end
    return nil;
end

-- You carry it and your main job and level can wear it.
function usable.can_equip(name)
    if (not usable.has_item(name)) then return false; end
    local ok, r = pcall(function ()
        local item = usable.find_item(name);
        local player = mm():GetPlayer();
        local job, lvl = player:GetMainJob(), player:GetMainJobLevel();
        local need = tonumber(item.Level) or 0;
        if (lvl ~= nil and lvl > 0 and need > lvl) then return false; end
        local jobs = tonumber(item.Jobs) or 0;
        if (jobs ~= 0 and job ~= nil and job > 0 and bit.band(jobs, bit.lshift(1, job)) == 0) then return false; end
        return true;
    end);
    if (not ok) then return true; end   -- couldn't tell: carrying it is enough
    return r;
end

-- Can you use this pet command / job ability right now (pet, recast,
-- Ready charges)?
function usable.can_pet(name)
    if (name == nil or name == '') then return false; end
    return usable.line('/pet "' .. name .. '" <t>') == true;
end
function usable.can_ja(name)
    if (name == nil or name == '') then return false; end
    return usable.line('/ja "' .. name .. '" <me>') == true;
end

-- Picks the lines that run, following
--   /xm if [not]have|[not]ready|[not]worn <item>, /xm if [not]cast <spell>,
--   /xm if [not]job PLD (or several: job RDM WHM), /xm if [not]buff Sneak,
--   /xm if [not]tbuff Poison (your target: you or a party member),
--   /xm if [not]pet "Sheep Song", /xm if [not]ja "Provoke", /xm if [not]canequip "Item",
--   /xm elseif <same conditions>, /xm else, /xm end.
function usable.select(lines, has, ready, cast, job)
    has = has or usable.has_item;
    ready = ready or usable.ready;
    cast = cast or usable.can_cast;
    local CONDS = { have = has, ready = ready, cast = cast, worn = usable.worn, buff = usable.has_buff, tbuff = usable.target_has_buff, pet = usable.can_pet, ja = usable.can_ja, canequip = usable.can_equip };
    local out, stack = {}, {};
    -- "not have" / "nothave", "ready", "cast" ... -> true/false, or nil if it isn't a condition.
    local function cond(text)
        if (text == nil) then return nil; end
        local w, rest = text:match('^(%a+)%s+(.+)$');
        if (w == nil) then return nil; end
        w = w:lower();
        local neg = false;
        if (w == 'not') then
            local w2, r2 = rest:match('^(%a+)%s+(.+)$');
            if (w2 == nil) then return nil; end
            w, rest, neg = w2:lower(), r2, true;
        elseif (w:sub(1, 3) == 'not' and (CONDS[w:sub(4)] ~= nil or w == 'notjob')) then
            w, neg = w:sub(4), true;
        end
        if (w == 'job') then
            local yes = (job or usable.is_job)(rest);
            if (neg) then yes = not yes; end
            return yes and true or false;
        end
        local f = CONDS[w];
        if (f == nil) then return nil; end
        local yes = f(action_name(rest)) and true or false;
        if (neg) then yes = not yes; end
        return yes;
    end
    local function active()
        for _, s in ipairs(stack) do if (not s.on) then return false; end end
        return true;
    end
    for _, raw in ipairs(lines or {}) do
        local line = type(raw) == 'string' and raw:gsub('^%s+', '') or '';
        local low = line:lower();
        local ifc = line:match('^/[xX][mM]%s+[iI][fF]%s+(.+)$');
        local elc = line:match('^/[xX][mM]%s+[eE][lL][sS][eE]%s*[iI][fF]%s+(.+)$');
        local ify = cond(ifc);
        if (ify ~= nil) then
            stack[#stack + 1] = { on = ify, done = ify };
        elseif (elc ~= nil and #stack > 0) then
            local top = stack[#stack];
            if (top.done) then
                top.on = false;
            else
                local yes = cond(elc) or false;
                top.on, top.done = yes, yes;
            end
        elseif (low:match('^/xm%s+else%s*$')) then
            if (#stack > 0) then
                local top = stack[#stack];
                top.on = not top.done;
                top.done = true;
            end
        elseif (low:match('^/xm%s+end%s*$')) then
            if (#stack > 0) then table.remove(stack); end
        elseif (active()) then
            out[#out + 1] = raw;
        end
    end
    return out;
end

-- Seconds until an ability's timer lets it be used (0 = ready now). For
-- charged timers (Ready), until there are enough charges for this move.
local function ability_wait(ab, name)
    local rc = mm():GetRecast();
    local charged = CHARGED[ab.RecastTimerId];
    for i = 0, 31 do
        if (rc:GetAbilityTimerId(i) == ab.RecastTimerId and (ab.RecastTimerId ~= 0 or i == 0)) then
            local t = rc:GetAbilityTimer(i) or 0;
            if (t <= 0) then return 0; end
            if (charged == nil) then return t / 60; end
            local full = 60 * (charged.secs + timer_mod(rc, i));
            if (full <= 0) then return 0; end
            local per  = full / charged.charges;
            local need = charge_cost(ab, charged, name);
            -- Enough charges once the timer is down to full - need * per.
            return math.max(0, t - (full - need * per)) / 60;
        end
    end
    return 0;
end

-- Seconds until this line's spell, ability, pet command or gear is off
-- recast, or nil when it has no timer (or you can't use it at all).
function usable.line_wait(line)
    local cmd, rest = line:match('^(/%S+)%s+(.+)$');
    if (cmd == nil) then return nil; end
    cmd = cmd:lower();
    local ok, r = pcall(function ()
        if (cmd == '/xm' or cmd == '/xmacro') then
            -- "/xm use X", and the conditions "/xm if|elseif ja|pet|cast|ready X":
            -- the thing they wait for.
            local u = rest:match('^[uU][sS][eE]%s+(.+)$');
            if (u ~= nil) then cmd, rest = '/item', u;
            else
                local low = rest:lower();
                local kind = low:match('^if%s+(%a+)%s') or low:match('^elseif%s+(%a+)%s');
                local map = { ja = '/ja', pet = '/pet', cast = '/ma', ready = '/item' };
                if (kind == nil or map[kind] == nil) then return nil; end
                cmd, rest = map[kind], rest:match('^%S+%s+%S+%s+(.+)$');
            end
        end
        local name = action_name(rest or '');
        if (name == nil) then return nil; end
        if (cmd == '/item' or cmd == '/i') then
            if (not usable.has_item(name)) then return nil; end
            local t = usable.item_timer(name);
            return t and t.use_left or nil;
        elseif (cmd == '/ja' or cmd == '/jobability') then
            local ab = res():GetAbilityByName(name, 0);
            if (ab == nil or not mm():GetPlayer():HasAbility(ab.Id)) then return nil; end
            return ability_wait(ab, name);
        elseif (cmd == '/pet') then
            local ab = res():GetAbilityByName(name, 0);
            if (ab == nil or not has_pet()) then return nil; end
            return ability_wait(ab, name);
        elseif (SPELL_CMDS[cmd]) then
            local sp = res():GetSpellByName(name, 0);
            if (sp == nil or not mm():GetPlayer():HasSpell(sp.Index)) then return nil; end
            return (mm():GetRecast():GetSpellTimer(sp.Index) or 0) / 60;
        end
        return nil;
    end);
    if (not ok) then return nil; end
    return r;
end

-- Seconds until a macro that can't be used now becomes usable because a
-- recast ends: the soonest timer among its lines. nil when the macro can be
-- used now, or nothing in it is waiting on a timer. Cached briefly.
local wait_cache, wait_size = {}, 0;
function usable.macro_wait(m)
    if (m == nil or type(m.lines) ~= 'table' or #m.lines == 0) then return nil; end
    local key = table.concat(m.lines, '\n');
    local c = wait_cache[key];
    if (c ~= nil and now() - c.at < 0.2) then return c.w; end
    local best = nil;
    if (not usable.macro(m)) then
        for _, l in ipairs(m.lines) do
            if (type(l) == 'string') then
                local w = usable.line_wait((l:gsub('^%s+', '')));
                if (w ~= nil and w > 0 and (best == nil or w < best)) then best = w; end
            end
        end
    end
    if (c == nil) then
        wait_size = wait_size + 1;
        if (wait_size > 500) then wait_cache, wait_size = {}, 1; end
    end
    wait_cache[key] = { at = now(), w = best };
    return best;
end

-- Can this macro be used now? Cached briefly per macro.
function usable.macro(m)
    if (m == nil or type(m.lines) ~= 'table') then return true; end
    local key = table.concat(m.lines, '\n');
    local c = macro_cache[key];
    if (c ~= nil and now() - c.at < 0.25) then return c.ok; end
    local any_checked, any_ok = false, false;
    local picked = usable.select(m.lines);
    -- Conditions picked nothing (Sneak is already on, no food for this
    -- job...): the macro would do nothing, so grey it out.
    if (#picked == 0 and #m.lines > 0) then any_checked = true; end
    for _, l in ipairs(picked) do
        if (type(l) == 'string') then
            local r = usable.line((l:gsub('^%s+', '')));
            if (r ~= nil) then
                any_checked = true;
                if (r) then any_ok = true; break; end
            end
        end
    end
    local ok = (not any_checked) or any_ok;
    if (c == nil) then
        cache_size = cache_size + 1;
        if (cache_size > 500) then macro_cache, cache_size = {}, 1; end
    end
    macro_cache[key] = { at = now(), ok = ok };
    return ok;
end

return usable;
