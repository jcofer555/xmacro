--[[
* xmacro - import hotbar macros from XIUI
*
* XIUI keeps its settings in Ashita's config folder:
*   config\addons\XIUI\<Char>_<id>\settings.lua    (has currentProfile)
*   config\addons\XIUI\profiles\<profile>.lua       (userSettings = the settings)
* In the settings:
*   macroDB[<job id> | 'global'] = list of { id, action, actionType, target, displayName, macroText, equipSlot }
*   hotbarBar1..10.slotActions['<job>:<sub>:palette:<name>' | 'global' | ...][slot] = action,
*       or { macroRef = id, macroPaletteKey = key } pointing into macroDB
*   hotbarCrossbar.slotActions[key][L2 | R2 | L2R2 | R2L2 | L2x2 | R2x2][slot] = the same
*
* Files are only read (as data, in an empty environment), never changed.
* Each XIUI palette becomes a book named "XIUI <JOB>/<SUB> <palette>":
*   hotbar N  -> set N, slots 1-10 on Ctrl, slots 11-20 on Alt
*   crossbar  -> its own "... crossbar" book: set 1 L2 (Ctrl) / R2 (Alt),
*                set 2 L2R2 / R2L2, set 3 L2x2 / R2x2
]]--

local xiui = {};

local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
               'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
local CROSS = { { 'L2', 'R2' }, { 'L2R2', 'R2L2' }, { 'L2x2', 'R2x2' } };

local function base_dir()
    return AshitaCore:GetInstallPath() .. 'config\\addons\\XIUI\\';
end

-- Reads one of XIUI's settings files as plain data. They are Lua files that
-- build a table; they run with nothing available but T{} (no io, os, require).
local function read_table(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local src = f:read('*a');
    f:close();
    if (src == nil or src == '') then return nil; end
    if (src:byte(1) == 27) then return nil; end   -- refuse compiled code
    local chunk = loadstring(src, '=xiui');
    if (chunk == nil) then return nil; end
    local env = { T = function (t) return t or {}; end, require = function () end };
    setfenv(chunk, env);
    local ok, r = pcall(chunk);
    if (not ok or type(r) ~= 'table') then return nil; end
    return r;
end

-- The XIUI profile names that have a file.
function xiui.profiles()
    local out = {};
    local list = read_table(base_dir() .. 'profiles\\profilelist.lua');
    if (list ~= nil and type(list.names) == 'table') then
        for _, n in ipairs(list.names) do
            if (type(n) == 'string') then out[#out + 1] = n; end
        end
    end
    return out;
end

-- XIUI's settings for a character: its current profile, or the profile named.
-- Returns settings, profile name (or nil, reason).
function xiui.read(char, server_id, profile)
    local base = base_dir();
    if (profile == nil) then
        local s = nil;
        if (server_id ~= nil and server_id ~= 0) then
            s = read_table(('%s%s_%d\\settings.lua'):format(base, char, server_id));
        end
        if (s == nil) then
            -- Find the folder by name if the id didn't match.
            local ok, list = pcall(ashita.fs.get_directory, base, '.*', true);
            if (ok and type(list) == 'table') then
                for _, v in pairs(list) do
                    local d = type(v) == 'string' and v:match('^([^\\/]+)') or nil;
                    if (d ~= nil and d:lower():match('^' .. char:lower():gsub('%p', '%%%0') .. '_%d+$')) then
                        s = read_table(base .. d .. '\\settings.lua');
                        if (s ~= nil) then break; end
                    end
                end
            end
        end
        if (s == nil) then return nil, 'no XIUI settings found for ' .. tostring(char); end
        if (type(s.macroDB) == 'table' or type(s.hotbarBar1) == 'table') then return s, char; end
        if (type(s.userSettings) == 'table' and type(s.userSettings.macroDB) == 'table') then return s.userSettings, char; end
        profile = s.currentProfile;
        if (profile == nil) then return nil, 'XIUI has no profile picked for ' .. tostring(char); end
    end
    local p = read_table(base .. 'profiles\\' .. profile .. '.lua');
    if (p == nil) then return nil, 'could not read the XIUI profile "' .. tostring(profile) .. '"'; end
    return (type(p.userSettings) == 'table') and p.userSettings or p, profile;
end

-- "me" / "<me>" -> "<me>", nothing -> "<t>" (the same as XIUI).
local function target(t)
    if (type(t) ~= 'string') then return '<t>'; end
    local c = t:gsub('[<>]', '');
    if (c == '') then return '<t>'; end
    return '<' .. c .. '>';
end

local function find_macro(cfg, key, id)
    local db = cfg.macroDB;
    if (type(db) ~= 'table') then return nil; end
    local function look(list)
        if (type(list) ~= 'table') then return nil; end
        for _, m in pairs(list) do
            if (type(m) == 'table' and m.id == id) then return m; end
        end
        return nil;
    end
    return look(db[key]) or look(db[tonumber(key) or -1]) or look(db[tostring(key)]) or (function ()
        for _, list in pairs(db) do
            local m = look(list);
            if (m ~= nil) then return m; end
        end
        return nil;
    end)();
end

-- One XIUI slot -> an xmacro macro { name, lines }, or nil.
local function convert(cfg, bind)
    if (type(bind) ~= 'table') then return nil; end
    if (bind.macroRef ~= nil) then
        local m = find_macro(cfg, bind.macroPaletteKey, bind.macroRef);
        if (m == nil) then return nil; end
        bind = m;
    end
    local a, kind = bind.action, bind.actionType;
    local lines = {};
    if (kind == 'macro') then
        local text = bind.macroText or a or '';
        for l in tostring(text):gmatch('[^\r\n]+') do lines[#lines + 1] = l; end
    elseif (type(a) == 'string' and a ~= '') then
        if (kind == 'ma' or kind == 'ja' or kind == 'ws' or kind == 'item' or kind == 'pet') then
            lines[1] = ('/%s "%s" %s'):format(kind, a, target(bind.target));
        elseif (kind == 'equip') then
            lines[1] = ('/equip %s "%s"'):format(bind.equipSlot or 'main', a);
        end
    end
    if (#lines == 0) then return nil; end
    local name = bind.displayName;
    if (type(name) ~= 'string' or name == '') then name = (type(a) == 'string' and a ~= '') and a or lines[1]; end
    return { name = name, lines = lines };
end

-- "3:4:palette:WHM/BLM" -> "WHM/BLM", "global" -> "Global", "14:1:wyvern" -> "DRG/WAR wyvern".
local function book_name(key)
    if (key == 'global') then return 'XIUI Global'; end
    local j, s, rest = tostring(key):match('^(%d+):(%d+):?(.*)$');
    if (j == nil) then return 'XIUI ' .. tostring(key); end
    local job = JOBS[tonumber(j)] or ('Job' .. j);
    local sub = (tonumber(s) or 0) > 0 and (JOBS[tonumber(s)] or ('Job' .. s)) or nil;
    local name = job .. (sub and ('/' .. sub) or '');
    local pal = rest:match('^palette:(.+)$') or rest;
    if (pal ~= '' and pal ~= 'Default' and pal ~= name) then name = name .. ' ' .. pal; end
    return 'XIUI ' .. name;
end

local function sorted_keys(t)
    local keys = {};
    for k in pairs(t) do keys[#keys + 1] = k; end
    table.sort(keys, function (a, b)
        local na, nb = tonumber(tostring(a):match('^(%d+)')), tonumber(tostring(b):match('^(%d+)'));
        if (na ~= nil and nb ~= nil and na ~= nb) then return na < nb; end
        return tostring(a) < tostring(b);
    end);
    return keys;
end

-- XIUI settings -> list of { title, sets, count }, in job order.
function xiui.books(cfg)
    local by_name, order = {}, {};
    local function book(title)
        if (by_name[title] == nil) then
            by_name[title] = { title = title, sets = {}, count = 0 };
            order[#order + 1] = title;
        end
        return by_name[title];
    end
    local function put(b, set, row, slot, m)
        if (m == nil or set < 1 or set > 10 or slot < 1 or slot > 10) then return; end
        b.sets[set] = b.sets[set] or {};
        b.sets[set][row] = b.sets[set][row] or {};
        b.sets[set][row][slot] = m;
        b.count = b.count + 1;
    end
    -- Hotbars 1-10.
    for bar = 1, 10 do
        local bs = cfg['hotbarBar' .. bar];
        if (type(bs) == 'table' and type(bs.slotActions) == 'table') then
            for _, key in ipairs(sorted_keys(bs.slotActions)) do
                local slots = bs.slotActions[key];
                if (type(slots) == 'table' and next(slots) ~= nil) then
                    local b = nil;
                    for slot, bind in pairs(slots) do
                        local n = tonumber(slot);
                        local m = (n ~= nil) and convert(cfg, bind) or nil;
                        if (m ~= nil) then
                            b = b or book(book_name(key));
                            if (n <= 10) then put(b, bar, 'ctrl', n, m); else put(b, bar, 'alt', n - 10, m); end
                        end
                    end
                end
            end
        end
    end
    -- Crossbar.
    local cb = cfg.hotbarCrossbar;
    if (type(cb) == 'table' and type(cb.slotActions) == 'table') then
        for _, key in ipairs(sorted_keys(cb.slotActions)) do
            local modes = cb.slotActions[key];
            if (type(modes) == 'table') then
                local b = nil;
                for set, pair in ipairs(CROSS) do
                    for r, mode in ipairs(pair) do
                        local slots = modes[mode];
                        if (type(slots) == 'table') then
                            for slot, bind in pairs(slots) do
                                local n = tonumber(slot);
                                local m = (n ~= nil) and convert(cfg, bind) or nil;
                                if (m ~= nil) then
                                    b = b or book(book_name(key) .. ' crossbar');
                                    put(b, set, (r == 1) and 'ctrl' or 'alt', n, m);
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local out = {};
    for _, t in ipairs(order) do
        if (by_name[t].count > 0) then out[#out + 1] = by_name[t]; end
    end
    return out;
end

return xiui;
