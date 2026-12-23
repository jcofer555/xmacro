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
* The import only reads files (as data, in an empty environment). The export
* (xiui.export / xiui.write_profile) writes a new profiles\xmacro.lua and adds
* that name to profilelist.lua (after copying it to profilelist.lua.xmacro.bak).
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

----------------------------------------------------------------------------
-- Export: xmacro books -> a new XIUI profile
----------------------------------------------------------------------------

local function job_id(abbr)
    if (abbr == nil) then return nil; end
    for i, j in ipairs(JOBS) do if (j == abbr:upper()) then return i; end end
    return nil;
end

-- Palette keys used anywhere in the settings (hotbars and crossbar).
local function used_keys(cfg)
    local keys = {};
    for bar = 1, 10 do
        local bs = cfg['hotbarBar' .. bar];
        if (type(bs) == 'table' and type(bs.slotActions) == 'table') then
            for k in pairs(bs.slotActions) do keys[k] = true; end
        end
    end
    local cb = cfg.hotbarCrossbar;
    if (type(cb) == 'table' and type(cb.slotActions) == 'table') then
        for k in pairs(cb.slotActions) do keys[k] = true; end
    end
    return keys;
end

-- Book name -> XIUI palette key and whether it's a crossbar book, or nil.
-- "XIUI WHM/BLM Teleports", "XIUI BST crossbar", "BST", "WHM/BLM" ...
function xiui.book_key(cfg, title)
    local t = tostring(title):gsub('^XIUI%s+', '');
    local cross = false;
    if (t:lower():match('%s+crossbar$')) then cross = true; t = t:gsub('%s+[cC][rR][oO][sS][sS][bB][aA][rR]$', ''); end
    if (t:lower() == 'global') then return 'global', cross; end
    local job, sub, rest = t:match('^(%a%a%a)/(%a%a%a)%s*(.*)$');
    if (job == nil) then job, sub = t:match('^(%a%a%a)(%a%a%a)$'); rest = ''; end   -- "SMNWHM"
    if (job == nil or job_id(job) == nil or (sub ~= nil and job_id(sub) == nil)) then
        sub = nil;
        job, rest = t:match('^(%a%a%a)%s*(.*)$');
    end
    local j, sj = job_id(job), sub and job_id(sub) or 0;
    if (j == nil or (sub ~= nil and sj == nil)) then return nil; end
    local keys = used_keys(cfg);
    local cands = {};
    if (rest ~= nil and rest ~= '') then
        cands[#cands + 1] = ('%d:%d:palette:%s'):format(j, sj, rest);
        cands[#cands + 1] = ('%d:%d:%s'):format(j, sj, rest);   -- pet palettes ("wyvern")
    else
        if (sub ~= nil) then cands[#cands + 1] = ('%d:%d:palette:%s/%s'):format(j, sj, JOBS[j], JOBS[sj]); end
        cands[#cands + 1] = ('%d:%d:palette:Default'):format(j, sj);
    end
    for _, k in ipairs(cands) do if (keys[k]) then return k, cross; end end
    return cands[1]:find(':palette:') and cands[1] or cands[#cands], cross;
end

local ACTIONS = { ['/ma'] = 'ma', ['/magic'] = 'ma', ['/ja'] = 'ja', ['/jobability'] = 'ja', ['/ws'] = 'ws',
                  ['/weaponskill'] = 'ws', ['/item'] = 'item', ['/pet'] = 'pet' };

-- One xmacro macro -> an XIUI slot. A single spell/ability/WS/item/pet/equip
-- line becomes XIUI's own action (so XIUI shows its icon and recast); other
-- macros become an XIUI macro that asks xmacro to run it
-- (play = "/xm play ..." for this slot), so fallbacks and /xm lines still work.
local function to_slot(m, play)
    if (type(m) ~= 'table' or type(m.lines) ~= 'table' or #m.lines == 0) then return nil; end
    local lines = {};
    for _, l in ipairs(m.lines) do
        if (type(l) == 'string') then
            local t = l:gsub('^%s+', ''):gsub('%s+$', '');
            if (t ~= '') then lines[#lines + 1] = t; end
        end
    end
    if (#lines == 0) then return nil; end
    local name = (type(m.name) == 'string' and m.name ~= '') and m.name or nil;
    if (#lines == 1) then
        local cmd, rest = lines[1]:match('^(/%S+)%s+(.+)$');
        local kind = cmd and ACTIONS[cmd:lower()];
        if (kind ~= nil) then
            local a, tgt = rest:match('^"([^"]+)"%s*(.*)$');
            if (a == nil) then a, tgt = rest:match('^([^<]-)%s*(<.*)$'); end
            if (a == nil) then a, tgt = rest, ''; end
            a = a:gsub('%s+$', '');
            local tg = (tgt or ''):match('^<([^>]+)>%s*$');
            if (a ~= '' and (tgt == nil or tgt == '' or tg ~= nil)) then
                return { actionType = kind, action = a, target = tg or ((kind == 'item' or kind == 'pet') and 'me' or 't'), displayName = name or a };
            end
        end
        local slot, a = lines[1]:match('^/[eE][qQ][uU][iI][pP]%s+(%S+)%s+"([^"]+)"%s*$');
        if (slot ~= nil) then return { actionType = 'equip', action = a, equipSlot = slot:lower(), displayName = name or a }; end
    end
    -- Anything else (several lines, /xm if, fallbacks like Stone IV > III > II,
    -- waits, gear swaps) runs through xmacro so it works exactly the same.
    return { actionType = 'macro', action = name or lines[1], displayName = name, macroText = play };
end

local function deep_copy(t)
    if (type(t) ~= 'table') then return t; end
    local c = {};
    for k, v in pairs(t) do c[k] = deep_copy(v); end
    return c;
end

-- Builds the settings for the new profile: a copy of `base` (so the look and
-- positions stay) with each exported book's palette replaced.
-- books: { [title] = sets }, titles: list of book names to export.
-- Returns cfg, exported { title, key, count }, skipped { title }.
-- fresh: the profile is new (copied from another one), so drop every job
-- palette, pet palette and XIUI macro it brought along. Otherwise XIUI keeps
-- showing the old profile's palettes (a WHM/BLM palette wins over WHM's
-- Default one, and so on), which looks like a plain copy of that profile.
-- 'global' palettes and all look/position settings are kept.
local function clear_palettes(cfg)
    local function wipe(sa)
        if (type(sa) ~= 'table') then return; end
        for k in pairs(sa) do
            if (k ~= 'global') then sa[k] = nil; end
        end
    end
    for bar = 1, 10 do
        local bs = cfg['hotbarBar' .. bar];
        if (type(bs) == 'table') then
            wipe(bs.slotActions);
            if (type(bs.paletteOrder) == 'table') then bs.paletteOrder = {}; end
        end
    end
    if (type(cfg.hotbarCrossbar) == 'table') then wipe(cfg.hotbarCrossbar.slotActions); end
    if (type(cfg.macroDB) == 'table') then
        for k in pairs(cfg.macroDB) do
            if (k ~= 'global') then cfg.macroDB[k] = nil; end
        end
    end
    for _, sect in ipairs({ 'hotbar', 'hotbarCrossbar' }) do
        local h = cfg[sect];
        if (type(h) == 'table') then
            for _, f in ipairs({ 'activePalettePerJob', 'paletteOrder', 'crossbarActivePalettePerJob', 'crossbarPaletteOrder' }) do
                if (type(h[f]) == 'table') then h[f] = {}; end
            end
        end
    end
end

function xiui.export(base, books, titles, fresh)
    local cfg = deep_copy(base);
    if (fresh) then clear_palettes(cfg); end
    local done, skipped = {}, {};

    -- Every exported button is also put in XIUI's macro list (/xiui > Macros)
    -- for its job, and the slot points at it (macroRef), the way XIUI stores
    -- a macro dragged from its own palette. Same macro twice -> one entry.
    cfg.macroDB = type(cfg.macroDB) == 'table' and cfg.macroDB or {};
    local next_id = tonumber(cfg.macroIdSeq) or 0;
    for _, list in pairs(cfg.macroDB) do
        if (type(list) == 'table') then
            for _, mm in ipairs(list) do
                if (type(mm) == 'table' and tonumber(mm.id) and mm.id > next_id) then next_id = mm.id; end
            end
        end
    end
    local seen, touched = {}, {};
    local function ref(sl, key)
        if (sl == nil) then return nil; end
        local db = (key == 'global') and 'global' or tonumber(key:match('^(%d+):'));
        if (db == nil) then return sl; end
        local sig = table.concat({ tostring(db), sl.actionType or '', sl.action or '', sl.target or '',
                                   sl.displayName or '', sl.macroText or '', sl.equipSlot or '' }, '\1');
        local id = seen[sig];
        if (id == nil) then
            next_id = next_id + 1;
            id = next_id;
            seen[sig] = id;
            cfg.macroDB[db] = type(cfg.macroDB[db]) == 'table' and cfg.macroDB[db] or {};
            local entry = deep_copy(sl);
            entry.id = id;
            entry.xmacro = true;
            table.insert(cfg.macroDB[db], entry);
            touched[db] = true;
        end
        return { macroRef = id, macroPaletteKey = db };
    end
    for _, title in ipairs(titles) do
        local sets = books[title];
        local key, cross = xiui.book_key(cfg, title);
        if (type(sets) ~= 'table' or key == nil) then
            skipped[#skipped + 1] = title;
        else
            local count = 0;
            local function play(set, row, slot)
                return ('/xm play "%s" %d %s %d'):format(title, set, row, slot);
            end
            if (cross) then
                cfg.hotbarCrossbar = cfg.hotbarCrossbar or {};
                cfg.hotbarCrossbar.slotActions = cfg.hotbarCrossbar.slotActions or {};
                local modes = {};
                for set, pair in ipairs(CROSS) do
                    local s = sets[set];
                    for r, mode in ipairs(pair) do
                        local row = (r == 1) and 'ctrl' or 'alt';
                        local t = s and s[row];
                        if (type(t) == 'table') then
                            for i = 1, 8 do
                                local sl = ref(to_slot(t[i], play(set, row, i)), key);
                                if (sl ~= nil) then
                                    modes[mode] = modes[mode] or {};
                                    modes[mode][i] = sl;
                                    count = count + 1;
                                end
                            end
                        end
                    end
                end
                if (count > 0) then cfg.hotbarCrossbar.slotActions[key] = modes; end
            else
                -- XIUI hotbars hold at most 12 buttons, so each set takes two bars:
                -- set N Ctrl -> hotbar 2N-1, set N Alt -> hotbar 2N (sets 1-5).
                local bars = {};
                for bar = 1, 10 do bars[bar] = {}; end
                for set = 1, 5 do
                    local s = sets[set];
                    if (type(s) == 'table') then
                        for r, row in ipairs({ 'ctrl', 'alt' }) do
                            local t = s[row];
                            local bar = (set - 1) * 2 + r;
                            if (type(t) == 'table') then
                                for i = 1, 10 do
                                    local sl = ref(to_slot(t[i], play(set, row, i)), key);
                                    if (sl ~= nil) then bars[bar][i] = sl; count = count + 1; end
                                end
                            end
                        end
                    end
                end
                for bar = 1, 10 do
                    local bk = 'hotbarBar' .. bar;
                    local had = type(cfg[bk]) == 'table' and type(cfg[bk].slotActions) == 'table' and cfg[bk].slotActions[key] ~= nil;
                    if (count > 0 and (next(bars[bar]) ~= nil or had)) then
                        cfg[bk] = cfg[bk] or {};
                        cfg[bk].slotActions = cfg[bk].slotActions or {};
                        cfg[bk].slotActions[key] = bars[bar];
                        -- Show the bar, with room for 10 buttons.
                        if (next(bars[bar]) ~= nil) then
                            cfg[bk].enabled = true;
                            if ((tonumber(cfg[bk].slots) or 12) < 10) then cfg[bk].slots = 12; end
                            local cols = tonumber(cfg[bk].columns) or 12;
                            local rows = tonumber(cfg[bk].rows) or 1;
                            if (cols * rows < 10) then cfg[bk].columns = 12; cfg[bk].rows = 1; end
                        end
                    end
                end
            end
            if (count > 0) then
                done[#done + 1] = { title = title, key = key, count = count, cross = cross };
            else
                skipped[#skipped + 1] = title;
            end
        end
    end
    cfg.macroIdSeq = next_id;

    -- Drop xmacro's own list entries (from an earlier export) that no button uses any more.
    local used = {};
    local function mark(sa)
        if (type(sa) ~= 'table') then return; end
        for _, v in pairs(sa) do
            if (type(v) == 'table') then
                if (v.macroRef ~= nil) then used[v.macroRef] = true; else mark(v); end
            end
        end
    end
    for bar = 1, 10 do
        local bs = cfg['hotbarBar' .. bar];
        if (type(bs) == 'table') then mark(bs.slotActions); end
    end
    if (type(cfg.hotbarCrossbar) == 'table') then mark(cfg.hotbarCrossbar.slotActions); end
    for db in pairs(touched) do
        local keep = {};
        for _, mm in ipairs(cfg.macroDB[db]) do
            if (not (type(mm) == 'table' and mm.xmacro and not used[mm.id])) then keep[#keep + 1] = mm; end
        end
        cfg.macroDB[db] = keep;
    end
    return cfg, done, skipped;
end

-- Lua text for a table of plain data (strings, numbers, booleans, tables).
local function serialize(v, indent)
    local tv = type(v);
    if (tv == 'string') then return ('%q'):format(v); end
    if (tv == 'number') then
        if (v ~= v or v == math.huge or v == -math.huge) then return '0'; end
        return (math.floor(v) == v) and ('%d'):format(v) or ('%.17g'):format(v);
    end
    if (tv == 'boolean') then return tostring(v); end
    if (tv ~= 'table') then return 'nil'; end
    indent = indent or '';
    local inner = indent .. '    ';
    local keys = {};
    for k in pairs(v) do
        if (type(k) == 'string' or type(k) == 'number') then keys[#keys + 1] = k; end
    end
    table.sort(keys, function (a, b)
        if (type(a) == type(b)) then return a < b; end
        return type(a) == 'number';
    end);
    local out = { '{\n' };
    for _, k in ipairs(keys) do
        local ks = (type(k) == 'number') and ('[%s]'):format(serialize(k)) or ('[%q]'):format(k);
        out[#out + 1] = ('%s%s = %s,\n'):format(inner, ks, serialize(v[k], inner));
    end
    out[#out + 1] = indent .. '}';
    return table.concat(out);
end

-- XIUI's own file layout: settings["a"]["b"] = value; one line each.
local function legacy(prefix, v, out)
    if (type(v) == 'table') then
        out[#out + 1] = prefix .. ' = {};';
        local keys = {};
        for k in pairs(v) do
            if (type(k) == 'string' or type(k) == 'number') then keys[#keys + 1] = k; end
        end
        table.sort(keys, function (a, b)
            if (type(a) == type(b)) then return a < b; end
            return type(a) == 'number';
        end);
        for _, k in ipairs(keys) do
            legacy(('%s[%s]'):format(prefix, serialize(k)), v[k], out);
        end
    elseif (type(v) == 'string' or type(v) == 'number' or type(v) == 'boolean') then
        out[#out + 1] = ('%s = %s;'):format(prefix, serialize(v));
    end
end

local function settings_text(t)
    local out = { 'local settings = {};' };
    for _, k in ipairs((function () local ks = {}; for k in pairs(t) do ks[#ks + 1] = k; end; table.sort(ks, function (a, b) return tostring(a) < tostring(b); end); return ks; end)()) do
        legacy(('settings[%s]'):format(serialize(k)), t[k], out);
    end
    out[#out + 1] = 'return settings;';
    return table.concat(out, '\n') .. '\n';
end

-- Writes profiles\<name>.lua and adds the name to XIUI's profile list.
-- The list is copied to profilelist.lua.xmacro.bak first. Returns true or nil, why.
function xiui.write_profile(name, cfg)
    local dir = base_dir() .. 'profiles\\';
    local path = dir .. name .. '.lua';
    local f = io.open(path, 'wb');
    if (f == nil) then return nil, 'could not write ' .. path; end
    f:write(settings_text({ userSettings = cfg }));
    f:close();
    local listpath = dir .. 'profilelist.lua';
    local list = read_table(listpath) or { names = {}, order = {} };
    list.names = list.names or {};
    list.order = list.order or {};
    local have = false;
    for _, n in ipairs(list.names) do if (n == name) then have = true; end end
    if (not have) then
        local old = io.open(listpath, 'rb');
        if (old ~= nil) then
            local body = old:read('*a');
            old:close();
            local b = io.open(listpath .. '.xmacro.bak', 'wb');
            if (b ~= nil) then b:write(body); b:close(); end
        end
        table.insert(list.names, name);
        table.insert(list.order, name);
        local lf = io.open(listpath, 'wb');
        if (lf == nil) then return nil, 'could not update ' .. listpath; end
        lf:write(settings_text(list));
        lf:close();
    end
    return true;
end

return xiui;
