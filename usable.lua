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
* Also: "/xm if have <item>", "/xm if nothave <item>", "/xm else" and
* "/xm end" lines pick which lines of a macro run, based on what you carry.
--]]

local usable = {};

local CONTAINERS = { 0, 3, 8, 10, 11, 12, 13, 14, 15, 16 };   -- inventory, temp items, wardrobes
local inv_cache, inv_at = {}, -1;
local macro_cache, cache_size = {}, 0;   -- by the macro's text

local function now() return os.clock(); end

local function mm() return AshitaCore:GetMemoryManager(); end
local function res() return AshitaCore:GetResourceManager(); end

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

-- "Name" or Name before the target ( <t> / <me> ).
local function action_name(rest)
    local q = rest:match('^"([^"]+)"');
    if (q ~= nil) then return q; end
    local w = rest:match('^([^<]+)');
    return w and (w:gsub('%s+$', '')) or nil;
end

function usable.has_item(name)
    if (name == nil or name == '') then return false; end
    local ok, item = pcall(function () return res():GetItemByName(name, 0); end);
    if (not ok or item == nil) then return false; end
    return (inventory()[item.Id] or 0) > 0;
end

local function ability_ready(ab)
    local rc = mm():GetRecast();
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

local SPELL_CMDS = { ['/ma'] = true, ['/magic'] = true, ['/nin'] = true, ['/ninjutsu'] = true, ['/song'] = true, ['/sing'] = true };

-- true / false for a checked action line, nil for a line that isn't checked.
function usable.line(line)
    local cmd, rest = line:match('^(/%S+)%s+(.+)$');
    if (cmd == nil) then return nil; end
    cmd = cmd:lower();
    local name = action_name(rest);
    if (name == nil) then return nil; end
    local ok, r = pcall(function ()
        if (cmd == '/item') then
            return usable.has_item(name);
        elseif (cmd == '/ja' or cmd == '/jobability') then
            local ab = res():GetAbilityByName(name, 0);
            if (ab == nil) then return nil; end
            if (not mm():GetPlayer():HasAbility(ab.Id)) then return false; end
            return ability_ready(ab);
        elseif (cmd == '/pet') then
            local ab = res():GetAbilityByName(name, 0);
            if (ab == nil) then return nil; end
            if (not has_pet()) then return false; end
            return ability_ready(ab);
        elseif (SPELL_CMDS[cmd]) then
            local sp = res():GetSpellByName(name, 0);
            if (sp == nil) then return nil; end
            return spell_ok(sp);
        elseif (cmd == '/ws' or cmd == '/weaponskill') then
            return mm():GetParty():GetMemberTP(0) >= 1000;
        end
        return nil;
    end);
    if (not ok) then return nil; end   -- couldn't tell: don't grey it out
    return r;
end

-- Picks the lines that run, following /xm if have|nothave <item>, /xm else, /xm end.
function usable.select(lines, has)
    has = has or usable.has_item;
    local out, stack = {}, {};
    local function active()
        for _, s in ipairs(stack) do if (not s.on) then return false; end end
        return true;
    end
    for _, raw in ipairs(lines or {}) do
        local line = type(raw) == 'string' and raw:gsub('^%s+', '') or '';
        local low = line:lower();
        local neg, item = low:match('^/xm%s+if%s+(n?o?t?)have%s+'), nil;
        if (neg ~= nil) then
            item = action_name(line:gsub('^/[xX][mM]%s+[iI][fF]%s+%a+%s+', ''));
            local yes = has(item);
            if (neg == 'not') then yes = not yes; end
            stack[#stack + 1] = { on = yes };
        elseif (low:match('^/xm%s+else%s*$')) then
            if (#stack > 0) then stack[#stack].on = not stack[#stack].on; end
        elseif (low:match('^/xm%s+end%s*$')) then
            if (#stack > 0) then table.remove(stack); end
        elseif (active()) then
            out[#out + 1] = raw;
        end
    end
    return out;
end

-- Can this macro be used now? Cached briefly per macro.
function usable.macro(m)
    if (m == nil or type(m.lines) ~= 'table') then return true; end
    local key = table.concat(m.lines, '\n');
    local c = macro_cache[key];
    if (c ~= nil and now() - c.at < 0.25) then return c.ok; end
    local any_checked, any_ok = false, false;
    for _, l in ipairs(usable.select(m.lines)) do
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
