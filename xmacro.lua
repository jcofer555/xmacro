--[[
* xmacro - Extended macros for Ashita v4 (HorizonXI)
*
* Replaces the in-game Ctrl/Alt macro bars with macros that can have as many
* lines as you want. Macros live in plain Lua files under the addon's
* macros\ folder, one file per character (falls back to default.lua).
*
* Commands (/xm or /xmacro):
*   /xmacro or /xm           - open the macro editor (make, edit, delete macros and books)
*   /xm import [folder]      - copy your game macros into xmacro
*   /xm export [book]        - export all books (or one) to the exports folder
*   /xm status               - show current book and set
*   /xm book <name|number>   - switch book
*   /xm set <1-10>           - switch set
*   /xm set <book> [1-10]    - switch book (and set)
*   /xm next | /xm prev      - next / previous set
*   /xm run <ctrl|alt> <1-10>- run a macro by hand
*   /xm stop                 - stop a running macro
*   /xm reload               - reload your macro file
*   /xm off | /xm on         - give Ctrl/Alt + 1..0 back to the game / take them again
*   /xm palette              - toggle hiding the game's own Ctrl/Alt macro popup
*   /xm overlay              - toggle the on-screen bar shown while Ctrl/Alt is held
*   /xm list                 - print the current set to chat
--]]

addon.name    = 'xmacro';
addon.author  = 'jcofer555';
addon.version  = '11.9';
addon.desc    = 'Ctrl/Alt macro bars with unlimited lines per macro.';
addon.link    = '';

require 'common';

local chat  = require 'chat';
local imgui = require 'imgui';
-- Windows snap to each other and to mapnotes, eventtracker and infomanager windows (winsnap.lua).
local winsnap_ok, winsnap = pcall(require, 'winsnap');
if (not winsnap_ok or type(winsnap) ~= 'table') then
    winsnap = { Snap = function (_, x, y) return x, y; end, Publish = function () end, Before = function () end, After = function () end };
end
local ffi   = require 'ffi';
local storage = require 'storage';
local editor  = require 'editor';
local themes    = require 'themes';
local at        = require 'at';
local sc        = require 'sc';
local share     = require 'share';
local usable    = require 'usable';
local xiui      = require 'xiui';

ffi.cdef[[
    short __stdcall GetAsyncKeyState(int vKey);
]]

local VK_SHIFT   = 0x10;
local VK_CONTROL = 0x11;
local VK_MENU    = 0x12; -- Alt

-- Keys 1..0 map to slots 1..10.
local KEYS = { '1', '2', '3', '4', '5', '6', '7', '8', '9', '0' };

-- DirectInput key codes.
local DIK_1        = 0x02; -- 1..0 are 0x02..0x0B in order
local DIK_0        = 0x0B;
local DIK_LCONTROL = 0x1D;
local DIK_RCONTROL = 0x9D;
local DIK_LMENU    = 0x38; -- left Alt
local DIK_RMENU    = 0xB8; -- right Alt
local MOD_KEYS     = { DIK_LCONTROL, DIK_RCONTROL, DIK_LMENU, DIK_RMENU };

local xm = {
    xrow         = 1,     -- extra row in use (1-4): Ctrl+Alt+1-0 runs its macros
    data         = nil,   -- loaded macro file table
    file         = nil,   -- path of the loaded macro file
    char         = '',    -- character name the file was loaded for
    job          = 0,     -- last seen main job id
    book         = nil,   -- current book key
    set          = 1,     -- current set number
    queue        = {},    -- pending lines of the running macro
    next_time    = 0,     -- os.clock() time when the next line may run
    running      = nil,   -- label of the running macro
    enabled      = true,  -- handle Ctrl/Alt + 1..0
    hide_palette = true,  -- keep Ctrl/Alt away from the game so its macro popup never opens
    overlay      = { true },
    last_poll    = 0,
    last         = { ctrl = 1, alt = 1, extra = 1 }, -- last highlighted macro on each row
};

----------------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------------

local function msg(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function err(text)
    print(chat.header(addon.name):append(chat.error(text)));
end

local function macro_dir()
    return ('%s\\macros\\'):fmt(addon.path);
end

local function state_path()
    return ('%s%s.state'):fmt(macro_dir(), xm.char ~= '' and xm.char or 'default');
end

local function save_state()
    local f = io.open(state_path(), 'w');
    if (f == nil) then return; end
    f:write(('book=%s\nset=%d\npalette=%s\nsel_ctrl=%d\nsel_alt=%d\nsel_extra=%d\n'):fmt(tostring(xm.book), xm.set,
        xm.hide_palette and 'hide' or 'show', xm.last.ctrl or 1, xm.last.alt or 1, xm.last.extra or 1));
    f:close();
end

local function load_state()
    local f = io.open(state_path(), 'r');
    if (f == nil) then return nil, nil; end
    local book, set;
    for line in f:lines() do
        local k, v = line:match('^(%w+)=(.*)$');
        if (k == 'book') then book = v; end
        if (k == 'set') then set = tonumber(v); end
        if (k == 'palette') then xm.hide_palette = (v ~= 'show'); end
        local n = tonumber(v);
        if (k == 'sel_ctrl' and n ~= nil and n >= 1 and n <= 10) then xm.last.ctrl = n; end
        if (k == 'sel_alt' and n ~= nil and n >= 1 and n <= 10) then xm.last.alt = n; end
        if (k == 'sel_extra' and n ~= nil and n >= 1 and n <= 10) then xm.last.extra = n; end
    end
    f:close();
    return book, set;
end

-- Book keys can be strings ('whm') or numbers (1). Accept either from chat.
local function find_book(name)
    if (xm.data == nil or name == nil) then return nil; end
    local books = xm.data.books or {};
    if (books[name] ~= nil) then return name; end
    local n = tonumber(name);
    if (n ~= nil and books[n] ~= nil) then return n; end
    -- A number picks the Nth book in your list, like the game's book numbers.
    if (n ~= nil) then
        local list = storage.book_list(xm.data);
        if (list[n] ~= nil) then return list[n]; end
    end
    for k, _ in pairs(books) do
        if (tostring(k):lower() == tostring(name):lower()) then return k; end
    end
    return nil;
end

-- How many sets a book has: the book's own count (Macros tab) wins, else
-- the count for every book (Settings tab, "sets" in the macro file), else 10.
-- Lowering it only hides the sets past the count; their macros stay.
local function max_sets(book)
    local d = xm.data;
    if (d == nil) then return 10; end
    book = book or xm.book;
    local own = (book ~= nil and type(d.book_sets) == 'table') and tonumber(d.book_sets[book]) or nil;
    if (own ~= nil and own >= 1) then return math.floor(own); end
    local all = tonumber(d.sets);
    if (all ~= nil and all >= 1) then return math.floor(all); end
    return 10;
end

-- Returns the macro entry as { name = string, lines = { ... } } or nil.
local function get_macro(row, slot, set_no)
    if (xm.data == nil) then return nil; end
    local m;
    if (row == 'extra') then
        -- The extra rows: 10 each, the same in every book and set. set_no
        -- picks the extra row (default: the one in use, xm.xrow).
        local t = storage.extra_row(xm.data, set_no or xm.xrow);
        m = t and t[slot] or nil;
    else
        if (xm.book == nil) then return nil; end
        local book = xm.data.books[xm.book];
        if (book == nil) then return nil; end
        local set = book[set_no or xm.set];
        if (set == nil or set[row] == nil) then return nil; end
        m = set[row][slot];
    end
    if (m == nil) then return nil; end

    m = storage.normalize(m);
    if (m == nil or (m.name == '' and #m.lines == 0)) then return nil; end
    if (m.name == '' and m.lines[1] ~= nil) then
        m.name = m.lines[1]:gsub('^/%S+%s*', ''):gsub('"', ''):sub(1, 8);
    end
    return m;
end

local function job_abbr(id)
    if (id == nil or id == 0) then return nil; end
    local s = AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id);
    return s;
end

----------------------------------------------------------------------------
-- Loading macro files
----------------------------------------------------------------------------

local function load_macros(quiet)
    local candidates = {};
    if (xm.char ~= '') then
        table.insert(candidates, ('%s%s.lua'):fmt(macro_dir(), xm.char));
    end
    table.insert(candidates, ('%sdefault.lua'):fmt(macro_dir()));

    for _, path in ipairs(candidates) do
        if (ashita.fs.exists(path)) then
            local chunk, e = loadfile(path);
            if (chunk == nil) then
                err(('Could not read %s: %s'):fmt(path, tostring(e)));
                return false;
            end
            setfenv(chunk, {});
            local ok, result = pcall(chunk);
            if (not ok or type(result) ~= 'table') then
                err(('Error in %s: %s'):fmt(path, tostring(result)));
                return false;
            end
            result.books = result.books or {};
            xm.data = result;
            xm.file = path;

            -- Older imports made "WHM (game)" copies; keep one book per name.
            local merged = storage.merge_game_copies(result);
            if (merged > 0) then
                storage.save(result, path);
                msg(('Removed %d "(game)" book copies; each job has one book now.'):fmt(merged));
            end

            -- Tidy macros left with leftover zero bytes by older imports.
            -- Learn the names of any auto-translate phrases in the macros.
            pcall(at.learn_data, result);
            at.save();

            local fixed = storage.clean(result);
            if (fixed > 0) then
                storage.save(result, path);
                msg(('Cleaned up %d macro(s) in your file.'):fmt(fixed));
            end

            -- Restore last book/set, otherwise use the file's default.
            local book, set = load_state();
            xm.book = find_book(book) or find_book(result.default_book) or storage.book_list(result)[1];
            xm.set  = (set ~= nil and set >= 1 and set <= max_sets()) and set or 1;

            if (not quiet) then
                msg(('Loaded %s (book %s, set %d)'):fmt(path:match('[^\\/]+$'), tostring(xm.book), xm.set));
            end
            return true;
        end
    end

    -- Nothing yet: start empty so macros can be made in the editor (/xmacro).
    xm.data = { books = {} };
    xm.file = nil;
    xm.book = nil;
    xm.set  = 1;
    if (not quiet) then
        msg('No macro file yet. Type /xmacro to make macros, or /xm import to copy your game macros.');
    end
    return false;
end

----------------------------------------------------------------------------
-- Running macros
----------------------------------------------------------------------------

-- Turns the macro lines into a queue of { cmd = '...' } and { wait = n } steps.
-- Supports a line that is just "/wait N" and a trailing "<wait N>" on any line,
-- the same as the in-game macro editor.
-- Automatic waits: after these actions the game ignores the next action for
-- a moment, so xmacro waits this many seconds before the next action line
-- (only if your own /wait or <wait> between them is shorter).
-- Spells and ranged attacks are not included: their time depends on the spell
-- or your gear, so keep your own waits for those.
local AUTO_WAIT_DEFAULTS = { item = 2.0, ja = 1.5, pet = 1.2, ws = 2.0, equip = 1.0 };

local ACTION_KIND = {
    ['/item'] = 'item', ['/i'] = 'item',
    ['/ja'] = 'ja', ['/jobability'] = 'ja',
    ['/pet'] = 'pet',
    ['/ws'] = 'ws', ['/weaponskill'] = 'ws',
    ['/ma'] = 'action', ['/magic'] = 'action', ['/song'] = 'action', ['/so'] = 'action',
    ['/ninjutsu'] = 'action', ['/nin'] = 'action',
    ['/ra'] = 'action', ['/range'] = 'action', ['/shoot'] = 'action', ['/throw'] = 'action',
    ['/heal'] = 'action', ['/attack'] = 'action', ['/engage'] = 'action',
    ['/equip'] = 'equip', ['/equipset'] = 'equip',
};

local function action_kind(cmd)
    local w = cmd:match('^(%S+)');
    return w and ACTION_KIND[w:lower()] or nil;
end

local function auto_wait_for(kind, ignore_off)
    if (not ignore_off and xm.data ~= nil and xm.data.auto_wait == false) then return 0; end
    local t = xm.data and type(xm.data.auto_waits) == 'table' and tonumber(xm.data.auto_waits[kind]);
    return t or AUTO_WAIT_DEFAULTS[kind] or 0;
end

-- Adds the automatic waits to a built queue.
local function add_auto_waits(q)
    -- /equip waits for the action before it (so ammo isn't taken off before
    -- Call Beast uses it), and the next /ja, /pet or /item waits for the gear
    -- to change (so Call Beast sees the new ammo). Several /equip lines in a
    -- row don't wait for each other.
    local out, pending, pending_equip = {}, 0, 0;
    for _, step in ipairs(q) do
        if (step.wait ~= nil) then
            pending = math.max(0, pending - step.wait);
            pending_equip = math.max(0, pending_equip - step.wait);
        elseif (step.waitbuff ~= nil) then
            -- Waiting for a status effect: the wait before it still counts.
        elseif (step.use ~= nil) then
            -- "/xm use" waits for the gear by itself; it only waits out the
            -- action before it.
            if (pending > 0) then out[#out + 1] = { wait = pending, auto = true }; end
            pending, pending_equip = 0, 0;
        else
            local kind = action_kind(step.cmd);
            if (kind == 'equip') then
                if (pending > 0) then out[#out + 1] = { wait = pending, auto = true }; end
                pending = 0;
                pending_equip = auto_wait_for('equip');
            elseif (kind ~= nil) then
                -- Only abilities and items wait for gear (Call Beast needs the
                -- broth equipped); spells and weapon skills go right away so
                -- gear swaps before them stay quick.
                local eq = (kind == 'ja' or kind == 'pet' or kind == 'item') and pending_equip or 0;
                local w = math.max(pending, eq);
                if (w > 0) then out[#out + 1] = { wait = w, auto = true }; end
                pending, pending_equip = auto_wait_for(kind), 0;
            end
        end
        out[#out + 1] = step;
    end
    return out;
end

-- Items a macro names (conditions, /equip, /item, /xm use) that are in
-- the Mog Satchel or another bag the game can't use them from. Only the
-- options tried before the one picked count, so a Warp Cudgel in the
-- satchel is mentioned when the macro had to fall back past it.
local stored_said = {};   -- item -> time last mentioned
local function warn_stored(raw, picked)
    local stop = #raw;
    if (type(picked) == 'table' and #picked > 0) then
        for i, l in ipairs(raw) do
            if (l == picked[1]) then stop = i - 1; break; end
        end
    end
    local seen = {};
    for i = 1, stop do
        local l = type(raw[i]) == 'string' and raw[i]:gsub('^%s+', '') or '';
        local low = l:lower();
        local name = nil;
        if (low:match('^/xm%s+if%s') or low:match('^/xm%s+elseif%s') or low:match('^/xmacro%s+if%s') or low:match('^/xmacro%s+elseif%s')) then
            local kind = low:match('if%s+(%a+)%s');
            if (kind == 'ready' or kind == 'have' or kind == 'canequip') then name = l:match('"([^"]+)"'); end
        elseif (low:match('^/equip%s+%S+%s+"') or low:match('^/item%s+"') or low:match('^/i%s+"')
                or low:match('^/xm%s+use%s+"') or low:match('^/xmacro%s+use%s+"')) then
            name = l:match('"([^"]+)"');
        end
        if (name ~= nil and not seen[name:lower()]) then
            seen[name:lower()] = true;
            local okw, where = pcall(usable.stored_in, name);
            local said = stored_said[name:lower()];
            if (okw and where ~= nil and (said == nil or os.clock() - said > 10)) then
                stored_said[name:lower()] = os.clock();
                err(('%s is in your %s, so it can\'t be used. Move it to your inventory or a wardrobe.'):fmt(name, where));
            end
        end
    end
end

local function build_queue(lines, best)
    local q = {};
    -- "/xm if have <item>" ... "/xm else" ... "/xm end": keep only the lines that apply.
    local okc, picked = pcall(usable.select, lines);
    pcall(warn_stored, lines, okc and picked or nil);
    if (okc and type(picked) == 'table') then lines = picked; end
    for _, raw in ipairs(lines) do
        if (type(raw) == 'string') then
            local line = raw:gsub('^%s+', ''):gsub('%s+$', '');
            if (line ~= '') then
                local w = line:match('^/wait%s+([%d%.]+)$');
                if (w ~= nil) then
                    table.insert(q, { wait = tonumber(w) });
                else
                    local trailing = line:match('<wait%s+([%d%.]+)>%s*$');
                    if (trailing ~= nil) then
                        line = line:gsub('%s*<wait%s+[%d%.]+>%s*$', '');
                    end
                    local use = line:match('^/[xX][mM][aA]?[cC]?[rR]?[oO]?%s+[uU][sS][eE]%s+(.+)$');
                    local wb = line:match('^/[xX][mM][aA]?[cC]?[rR]?[oO]?%s+[wW][aA][iI][tT][bB][uU][fF][fF]%s+(.+)$');
                    if (wb ~= nil) then
                        -- /xm waitbuff "Sneak" [seconds]: wait until it's on you.
                        local name = wb:match('^"([^"]+)"') or wb:gsub('%s+[%d%.]+%s*$', '');
                        name = name:gsub('%s+$', '');
                        local secs = tonumber(wb:match('([%d%.]+)%s*$')) or 60;
                        if (name ~= '') then table.insert(q, { waitbuff = name, max = secs }); end
                    elseif (use ~= nil) then
                        -- /xm use "Item" <target>: wait until it's ready, then /item it.
                        local name = use:match('^"([^"]+)"') or use:match('^([^<]+)');
                        name = name and name:gsub('%s+$', '') or '';
                        local target = use:match('(<[^>]+>)%s*$') or '<me>';
                        if (name ~= '') then
                            table.insert(q, { use = name, target = target });
                        end
                    elseif (line ~= '') then
                        table.insert(q, { cmd = line, best = best });
                    end
                    if (trailing ~= nil) then
                        table.insert(q, { wait = tonumber(trailing) });
                    end
                end
            end
        end
    end
    return add_auto_waits(q);
end

-- Extra-row macros each run on their own, beside each other and beside the
-- Ctrl/Alt macro, so Sneak then Invisible can both wait out their gear.
-- Pressing the same extra box again restarts just that one.
xm.side = {};

local function stop_macro(quiet)
    if (not quiet) then
        if (#xm.queue > 0) then msg(('Stopped %s'):fmt(tostring(xm.running))); end
        for _, r in pairs(xm.side) do
            if (#r.queue > 0) then msg(('Stopped %s'):fmt(tostring(r.running))); end
        end
    end
    xm.queue   = {};
    xm.running = nil;
    if (not quiet) then xm.side = {}; end
end

local function run_macro(row, slot)
    local m = get_macro(row, slot);
    if (m == nil) then return; end

    local label = ('%s %d (%s)'):fmt(row, slot, m.name);
    if (row == 'extra') then
        if ((xm.xrow or 1) > 1) then label = ('extra %d-%d (%s)'):fmt(xm.xrow, slot, m.name); end
        xm.side[('%d:%d'):fmt(xm.xrow or 1, slot)] = { queue = build_queue(m.lines, m.best), next_time = 0, running = label };
        return;
    end
    -- Like the game, pressing a new macro replaces one that is still waiting.
    stop_macro(true);
    xm.queue     = build_queue(m.lines, m.best);
    xm.running   = label;
    xm.next_time = 0;
    xm.kept, xm.skipped = nil, false;
end

-- Runs lines straight from the editor's Test button.
local function run_lines(name, lines, best)
    stop_macro(true);
    xm.queue     = build_queue(lines, best);
    xm.running   = ('test (%s)'):fmt(name or '');
    xm.next_time = 0;
    xm.kept, xm.skipped = nil, false;
end

-- Chat lines (say, party, tell...) sent too close together get dropped by
-- the game, so they are spaced out by chat_delay seconds (default 1.2).
local CHAT_CMDS = {
    ['/s'] = true, ['/say'] = true, ['/p'] = true, ['/party'] = true,
    ['/l'] = true, ['/linkshell'] = true, ['/l2'] = true, ['/linkshell2'] = true,
    ['/t'] = true, ['/tell'] = true, ['/sh'] = true, ['/shout'] = true,
    ['/y'] = true, ['/yell'] = true, ['/em'] = true, ['/emote'] = true,
    ['/ls'] = true,
};

local function is_chat(cmd)
    if (cmd:sub(1, 1) ~= '/') then return true; end   -- a plain line is said out loud
    local w = cmd:match('^(%S+)'):lower();
    return CHAT_CMDS[w] == true;
end

local function chat_delay()
    local d = xm.data and tonumber(xm.data.chat_delay);
    if (d == nil or d < 0) then d = 1.2; end
    return d;
end

-- /xm book <name|number>. words = the words after "book".
local function book_command(words, quiet)
    local b = find_book(table.concat(words, ' '));
    if (b == nil) then err('No such book: ' .. table.concat(words, ' ')); return false; end
    xm.book = b;
    xm.set  = 1;
    save_state();
    if (not quiet) then msg(('Book %s, set 1'):fmt(tostring(b))); end
    return true;
end

-- /xm set 3 | /xm set WHM | /xm set WHM 3. words = the words after "set".
local function set_command(words, quiet)
    local b, n = nil, nil;
    if (#words == 1 and tonumber(words[1]) ~= nil) then
        n = tonumber(words[1]);
    else
        local last = tonumber(words[#words]);
        if (#words >= 2 and last ~= nil) then
            b = find_book(table.concat(words, ' ', 1, #words - 1));
            n = last;
        end
        if (b == nil) then
            b = find_book(table.concat(words, ' '));
            n = 1;
        end
        if (b == nil) then err('No book called ' .. table.concat(words, ' ') .. '.'); return false; end
    end
    local top = max_sets(b);
    if (n < 1 or n > top) then err('Set must be a number from 1 to ' .. top .. '.'); return false; end
    if (b ~= nil) then xm.book = b; end
    xm.set = n;
    save_state();
    if (not quiet) then msg(('Book %s, set %d'):fmt(tostring(xm.book), n)); end
    return true;
end

-- A macro line that changes book or set (/xm set, /xm book, or the game's
-- /macro set and /macro book) is done here, quietly, instead of being sent.
-- The game's /macro would only move its own hidden palette, not xmacro's.
-- /macro book N picks the Nth book in your book list.
local pick_command;   -- set below, once the bar's state exists

local function switch_line(cmd)
    local w = {};
    for p in cmd:gmatch('%S+') do w[#w + 1] = p; end
    if (#w < 3) then return false; end
    local head, sub = w[1]:lower(), w[2]:lower();
    if (head ~= '/macro' and head ~= '/xm' and head ~= '/xmacro') then return false; end
    if (sub == 'book') then book_command({ unpack(w, 3) }, true); return true; end
    if (sub == 'set') then set_command({ unpack(w, 3) }, true); return true; end
    if (sub == 'pick' and head ~= '/macro') then pick_command(table.concat(w, ' ', 3), true); return true; end
    return false;
end

-- When two macros run at once, an action (item, ability, spell...) from
-- one makes the other wait this long before its own action, so they don't
-- cancel each other. The macro that sent it isn't held up.
local GATE_TIME = { item = 3.0, ja = 1.5, pet = 1.5, ws = 2.0, action = 4.5 };   -- action: spells (3s cast + a little)

local function set_gate(r, kind)
    local t = GATE_TIME[kind];
    if (t == nil) then return; end
    xm.gate = { at = os.clock() + t, owner = r };
end

local function gated(r, now)
    local g = xm.gate;
    if (g == nil or g.owner == r or now >= g.at) then return nil; end
    return g.at;
end

-- "/xm use <item>": wait until the gear can be used (its recast and the
-- wait after equipping), use it, and try again if it didn't go off.
-- Returns the time to look again, or nil when the step is finished.
local USE_TRIES, USE_CHECK, USE_MAX_WAIT = 3, 4.0, 180;

-- Seconds you must wear the gear before using it. The game's item data
-- has it; these are the wiki's numbers in case it can't be read.
local EQUIP_DELAY = {
    ['warp cudgel'] = 10, ['reraise earring'] = 30, ['reraise hairpin'] = 30,
    ['dream boots +1'] = 30, ['dream mittens +1'] = 30, ['treat staff ii'] = 30,
};
local function equip_delay(name)
    local ok, d = pcall(function ()
        local it = usable.find_item(name);
        return it and tonumber(it.CastDelay) or nil;
    end);
    if (ok and d ~= nil and d > 0 and d < 600) then return d; end
    return EQUIP_DELAY[name:lower()] or 0;
end

-- The game's "can't use it" lines that a retry would spam. They're hidden
-- for a few seconds after xmacro itself tries the item.
local HUSH_TEXT = { 'unable to use item', 'must wait longer', 'cannot use' };
local function hush(text)
    if (xm.hush_until == nil or os.clock() > xm.hush_until) then return false; end
    local low = text:lower();
    for _, h in ipairs(HUSH_TEXT) do
        if (low:find(h, 1, true)) then return true; end
    end
    return false;
end
local function use_step(r, step, now)
    local cmd = ('/item "%s" %s'):fmt(step.use, step.target or '<me>');
    if (step.start == nil) then step.start = now; step.tries = 0; step.first = true; end

    local g = gated(r, now);
    if (g ~= nil) then return g; end

    local t = usable.item_timer(step.use, true);
    if (t == nil or not t.gear) then
        -- A normal item (or the timers can't be read): just use it.
        AshitaCore:GetChatManager():QueueCommand(1, cmd);
        set_gate(r, 'item');
        return nil;
    end
    if (not t.found) then
        err(('You don\'t have %s.'):fmt(step.use));
        return nil;
    end

    if (step.sent) then
        if (t.stamp ~= step.stamp) then return nil; end   -- it went off
        if (now < step.check_at) then return now + 0.25; end
        if (step.tries >= USE_TRIES) then
            err(('%s didn\'t go off after %d tries.'):fmt(step.use, step.tries));
            return nil;
        end
        step.sent = false;   -- try again below
    end

    -- Not worn when the step started: the /equip before it is landing.
    -- Note when it lands, because the item's own timer can show up a
    -- moment later than the gear does.
    if (step.first) then
        step.first = false;
        step.was_worn = t.equipped;
    end
    if (t.equipped and not step.was_worn and step.worn_at == nil) then step.worn_at = now; end
    if (not t.equipped and now - step.start < 5) then return now + 0.25; end
    if (not t.equipped) then
        -- The /equip before it didn't work (wrong job or level, can't change
        -- gear right now...). Don't try to use it, and stop the rest of the
        -- macro so the "/equip <slot>" after it doesn't take off your gear.
        err(('Couldn\'t equip %s, so it wasn\'t used.'):fmt(step.use));
        r.queue = {};
        return nil;
    end

    local left = t.use_left;
    if (t.equipped) then left = math.max(left, t.equip_left); end
    if (step.worn_at ~= nil) then
        left = math.max(left, step.worn_at + equip_delay(step.use) + 0.5 - now);
    end
    if (left > USE_MAX_WAIT) then
        err(('%s won\'t be ready for %d min.'):fmt(step.use, math.ceil(left / 60)));
        return nil;
    end
    if (left > 0) then return now + math.min(left, 1) + 0.1; end

    AshitaCore:GetChatManager():QueueCommand(1, cmd);
    set_gate(r, 'item');
    xm.hush_until = now + USE_CHECK + 1;
    step.sent, step.stamp = true, t.stamp;
    step.tries = step.tries + 1;
    step.check_at = now + USE_CHECK;
    return now + 0.25;
end

-- Leaves out lines that can't work right now (on by default; /xm skip off).
-- "/equip <slot> <item>" is left out when you don't have the item or are
-- already wearing it; a later "/equip <slot>" (taking it off again) in the
-- same macro is then left out too, so gear you had on stays on.
-- Returns why it was left out, or nil to send it.
local function skip_line(r, cmd)
    if (xm.data ~= nil and xm.data.skip_unavailable == false) then return nil; end
    local bare = cmd:match('^/[eE][qQ][uU][iI][pP]%s+(%S+)%s*$');
    if (bare ~= nil) then
        if (r.kept ~= nil and r.kept[bare:lower()]) then return 'kept'; end
        return nil;
    end
    local ok, why = pcall(usable.skip, cmd);
    if (not ok) then return nil; end
    if (why == 'worn') then
        local slot = cmd:match('^/%S+%s+(%S+)');
        r.kept = r.kept or {};
        if (slot ~= nil) then r.kept[slot:lower()] = true; end
    end
    return why;
end

-- "/xm waitbuff <effect> [secs]": wait until the effect is on you, so
-- Invisible goes up after Sneak. While another macro is still running (the
-- Sneak macro waiting on its boots), it keeps waiting; once nothing else is
-- running it gives the effect a few seconds to land (a spell's cast), then
-- goes on without it. It never waits longer than secs (default 60).
-- Returns the time to look again, or nil when the step is finished.
local WAITBUFF_GRACE = 6;
local function others_running(r)
    if (r ~= xm and #xm.queue > 0) then return true; end
    for _, o in pairs(xm.side) do
        if (o ~= r and #o.queue > 0) then return true; end
    end
    return false;
end
local function waitbuff_step(r, step, now)
    if (usable.has_buff(step.waitbuff)) then return nil; end
    if (step.start == nil) then
        step.start = now;
        step.others_at = now;
        -- Nothing else running, or just finished (a spell may still be
        -- casting), and it isn't on: don't hold this macro up.
        if (not others_running(r)) then
            local e = xm.last_end;
            if (e == nil or e.runner == r or now - e.at >= WAITBUFF_GRACE) then return nil; end
            step.others_at = e.at;
        end
    end
    if (others_running(r)) then step.others_at = now; end
    if (now - step.start >= (step.max or 60)) then return nil; end
    if (now - step.others_at >= WAITBUFF_GRACE) then return nil; end
    return now + 0.25;
end

-- Sends the lines of one running macro whose time has come.
local function process_runner(r)
    if (#r.queue == 0) then return; end
    local now = os.clock();
    local gap = (xm.data and tonumber(xm.data.line_delay)) or 0;
    local cm  = AshitaCore:GetChatManager();

    while (#r.queue > 0 and now >= r.next_time) do
        local step = table.remove(r.queue, 1);
        -- A spell you can't cast right now drops to the next tier down
        -- (Cure IV -> Cure III...), unless /xm tiers off.
        if (step.cmd ~= nil and step.best) then
            -- "Always use my best tier": the highest tier you can cast now.
            local okb, lb = pcall(usable.best_line, step.cmd);
            if (okb and type(lb) == 'string') then step.cmd = lb; end
        elseif (step.cmd ~= nil) then
            local later = {};
            for _, st in ipairs(r.queue) do if (st.cmd ~= nil) then later[#later + 1] = st.cmd; end end
            local ok, l2 = pcall(usable.tier_line, step.cmd, later);
            if (ok and type(l2) == 'string') then step.cmd = l2; end
        end
        local why = (step.cmd ~= nil) and skip_line(r, step.cmd) or nil;
        if (step.wait ~= nil and step.auto and r.skipped) then
            -- The automatic wait after a line that was left out isn't needed.
        elseif (step.wait ~= nil) then
            r.next_time = now + step.wait;
            r.skipped = false;
        elseif (why ~= nil) then
            -- Not available right now (or the gear is already on): leave it out.
            r.skipped = true;
        elseif (step.waitbuff ~= nil) then
            local ok, again = pcall(waitbuff_step, r, step, now);
            if (ok and again ~= nil) then
                table.insert(r.queue, 1, step);
                r.next_time = again;
                break;
            end
        elseif (step.use ~= nil) then
            r.skipped = false;
            local ok, again = pcall(use_step, r, step, now);
            if (not ok) then
                err('Use ' .. tostring(step.use) .. ': ' .. tostring(again));
            elseif (again ~= nil) then
                table.insert(r.queue, 1, step);
                r.next_time = again;
                break;
            end
        else
            r.skipped = false;
            local chat_line = is_chat(step.cmd);
            local ready = xm.last_chat and (xm.last_chat + chat_delay()) or 0;
            local kind = action_kind(step.cmd);
            local g = (kind ~= nil and kind ~= 'equip') and gated(r, now) or nil;
            if (chat_line and now < ready) then
                -- Too soon after the last chat line: wait, then send it.
                table.insert(r.queue, 1, step);
                r.next_time = ready;
                break;
            end
            if (g ~= nil) then
                -- The other running macro just did something: wait for it.
                table.insert(r.queue, 1, step);
                r.next_time = g;
                break;
            end
            if (not switch_line(step.cmd)) then
                cm:QueueCommand(1, step.cmd);
            end
            if (kind ~= nil) then set_gate(r, kind); end
            if (chat_line) then xm.last_chat = now; end
            if (gap > 0) then
                r.next_time = now + gap;
            end
        end
    end

    if (#r.queue == 0) then
        if (r.running ~= nil) then xm.last_end = { at = now, runner = r }; end
        r.running = nil;
    end
end

-- Called every frame.
local function process_queue()
    process_runner(xm);
    for k, r in pairs(xm.side) do
        process_runner(r);
        if (#r.queue == 0) then xm.side[k] = nil; end
    end
end

-- What's running, for the bar's title.
local function running_text()
    local t = {};
    if (xm.running ~= nil) then t[#t + 1] = xm.running; end
    for _, r in pairs(xm.side) do
        if (r.running ~= nil) then t[#t + 1] = r.running; end
    end
    if (#t == 0) then return nil; end
    return table.concat(t, ', ');
end

----------------------------------------------------------------------------
-- Character / job tracking
----------------------------------------------------------------------------

local function poll_player()
    local now = os.clock();
    if (now - xm.last_poll < 1) then return; end
    xm.last_poll = now;

    local name = AshitaCore:GetMemoryManager():GetParty():GetMemberName(0) or '';
    if (name ~= '' and name ~= xm.char) then
        pcall(editor.flush);   -- finish saving the last character's edit
        xm.char = name;
        xm.job  = 0;
        themes.set_char(name);   -- this character's own settings (settings_<Name>.txt)
        load_macros(false);
        editor.refresh();
    end

    local job = AshitaCore:GetMemoryManager():GetPlayer():GetMainJob() or 0;
    if (job ~= 0 and job ~= xm.job) then
        xm.job = job;
        -- Optional: switch book on job change using the file's jobs = { WHM = 'whm' } map.
        if (xm.data ~= nil and xm.data.jobs ~= nil) then
            local abbr = job_abbr(job);
            local target = abbr and find_book(xm.data.jobs[abbr]);
            if (target ~= nil and target ~= xm.book) then
                xm.book = target;
                xm.set  = 1;
                save_state();
                msg(('Job is %s, switched to book %s'):fmt(abbr, tostring(target)));
            end
        end
    end
end

----------------------------------------------------------------------------
-- Palette (the on-screen macro bar)
--
-- Works like the game does with a controller: once it's open it stays open
-- until you pick a macro or cancel.
--   Keyboard: tap Ctrl or Alt to open. 1-0 runs a macro, arrows + Enter pick
--             one, Esc closes. Holding Ctrl/Alt and pressing 1-0 also works.
--   Controller: LB opens the Ctrl bar, RB the Alt bar. D-pad moves, A runs,
--               B closes, X/Y change set. Pressing the same bumper closes it.
----------------------------------------------------------------------------

-- DirectInput keys used while the palette is open.
local DIK_ESCAPE = 0x01;
local DIK_RETURN = 0x1C;
local DIK_NUMPADENTER = 0x9C;
local DIK_UP     = 0xC8;
local DIK_DOWN   = 0xD0;
local DIK_LEFT   = 0xCB;
local DIK_RIGHT  = 0xCD;
local NAV_KEYS   = { DIK_ESCAPE, DIK_RETURN, DIK_NUMPADENTER, DIK_UP, DIK_DOWN, DIK_LEFT, DIK_RIGHT };

-- Which imgui window has the keyboard. Another addon's window (Info
-- Manager's /info, for one) gets keys first, so xmacro's Ctrl+R reply
-- keeps out of the way while it's focused.
-- ours: one of xmacro's windows was focused last frame.
-- other: some window is focused and it isn't one of xmacro's.
local ui_focus = { ours = false, other = false };

local palette = {
    open     = false,  -- sticky palette showing
    row      = 'ctrl', -- 'ctrl' or 'alt'
    sel      = 1,      -- highlighted slot 1..10
    tap_mod  = nil,    -- modifier currently held that may become a tap
    tap_used = false,  -- another key was pressed while it was held
    blocked  = {},     -- controller buttons whose press we blocked (block the release too)
    held     = {},     -- bumpers being held: { was_open, was_row, used }
};

local function key_down(vk)
    return bit.band(ffi.C.GetAsyncKeyState(vk), 0x8000) ~= 0;
end

local function held_row()
    local ctrl = key_down(VK_CONTROL);
    local alt  = key_down(VK_MENU);
    if (ctrl == alt or key_down(VK_SHIFT)) then return nil; end
    return ctrl and 'ctrl' or 'alt';
end

-- Ctrl+Alt held together (no Shift) works the extra row, when it's on.
local function held_extra()
    return themes.extra_on and key_down(VK_CONTROL) and key_down(VK_MENU) and not key_down(VK_SHIFT);
end

-- Opens a bar on the macro you were last on for that row.
local function open_palette(row)
    palette.open = true;
    palette.row  = row;
    palette.sel  = xm.last[row] or 1;
end

local function remember(row, slot)
    if (xm.last[row] ~= slot) then
        xm.last[row] = slot;
        save_state();
    end
end

local function close_palette()
    palette.open = false;
end

-- /xm pick "Crimson Howl" | /xm pick alt 3 [open]: puts the bar's cursor on
-- that macro of the current set, so the next time you open the bar it's
-- there (with "open", the bar opens on it now). A name is looked up on the
-- Ctrl bar, then the Alt bar. Put it after a /xm set line to land on a
-- macro of the new set.
pick_command = function (text, quiet)
    text = tostring(text or ''):gsub('^%s+', ''):gsub('%s+$', '');
    local want_open = false;
    local t2 = text:match('^(.-)%s+[oO][pP][eE][nN]$');
    if (t2 ~= nil) then text, want_open = t2, true; end
    local row, slot;
    local r0, n0 = text:match('^(%a+)%s+(%d+)$');
    if (r0 ~= nil and (r0:lower() == 'ctrl' or r0:lower() == 'alt')) then
        row, slot = r0:lower(), tonumber(n0);
        if (slot < 1 or slot > 10) then err('Pick a macro from 1 to 10.'); return false; end
    else
        local name = (text:match('^"(.*)"$') or text):lower();
        if (name == '') then err('Usage: /xm pick "Macro name" or /xm pick ctrl|alt 1-10 [open]'); return false; end
        for _, r in ipairs({ 'ctrl', 'alt' }) do
            for i = 1, 10 do
                local m = get_macro(r, i);
                if (row == nil and m ~= nil and (tostring(m.name):lower() == name or at.to_tags(m.name):lower() == name)) then row, slot = r, i; end
            end
        end
        if (row == nil) then
            if (not quiet) then err(('No macro called %s in set %d of %s.'):fmt(text, xm.set, tostring(xm.book))); end
            return false;
        end
    end
    remember(row, slot);
    if (want_open) then open_palette(row); end
    if (palette.open and palette.row == row) then palette.sel = slot; end
    if (not quiet) then msg(('Cursor on %s%s, set %d.'):fmt((row == 'ctrl') and 'Ctrl' or 'Alt', KEYS[slot], xm.set)); end
    return true;
end

-- Same bar again closes it, the other bar switches to it.
local function toggle_palette(row)
    if (palette.open and palette.row == row) then
        close_palette();
    else
        open_palette(row);
    end
end

local function fire(row, slot)
    remember(row, slot);
    close_palette();
    run_macro(row, slot);
end

-- The bar shows two sets at a time (1-2, 3-4, ... 9-10): the first set of
-- the pair on the top row, the second on the bottom row.
-- Layout (from /xmacro): macros per row and sets shown at once.
local function layout()
    return themes.cols or 10, themes.sets_shown or 2;
end

-- First set of the page the set is on (pages are sets_shown sets).
local function page_base(set_no)
    set_no = set_no or xm.set;
    local _, per = layout();
    return set_no - ((set_no - 1) % per);
end

-- Left/right moves along the macros (1-0). Up/down moves a row: within the
-- set when it is split into more than one row, then on to the set above or
-- below on the same page (wrapping around the page). When sets sit side by
-- side (more than 10 per row), left/right also moves into the next set.
local function move_sel(dir)
    if (palette.row == 'extra') then
        local nrows = themes.extra_rows or 1;
        if ((xm.xrow or 1) > nrows) then xm.xrow = 1; end
        local g = themes.grid(themes.extra_cols or 10, nrows);
        local k, i = themes.grid_move(g, xm.xrow or 1, palette.sel, dir, true);
        if (k ~= nil) then xm.xrow, palette.sel = k, i; end
    else
        local cols, per = layout();
        local base  = page_base();
        local shown = math.max(1, math.min(per, max_sets() - base + 1));
        local g = themes.grid(cols, shown);
        local k, i = themes.grid_move(g, xm.set - base + 1, palette.sel, dir, true);
        if (k ~= nil) then
            local n = base + k - 1;
            if (n ~= xm.set) then
                xm.set = n;
                save_state();
            end
            palette.sel = i;
        end
    end
    remember(palette.row, palette.sel);
end

-- Moves one page (sets_shown sets) at a time, staying on the same row of the page.
local function change_set(delta)
    if (palette.open and palette.row == 'extra') then
        -- No sets on the extra rows: go to the next/previous extra row.
        local nrows = themes.extra_rows or 1;
        local n = (xm.xrow or 1) + ((delta > 0) and 1 or -1);
        if (n > nrows) then n = 1; end
        if (n < 1) then n = nrows; end
        xm.xrow = n;
        return;
    end
    local max = max_sets();
    local _, per = layout();
    local base   = page_base();
    local offset = xm.set - base;
    local last_base = page_base(max);
    local nb = base + delta * per;
    if (nb > max) then nb = 1; end
    if (nb < 1) then nb = last_base; end
    xm.set = math.min(nb + offset, max);
    save_state();
end

local function is_mod(key)
    for _, k in ipairs(MOD_KEYS) do
        if (key == k) then return true; end
    end
    return false;
end

local function mod_row(key)
    if (key == DIK_LCONTROL or key == DIK_RCONTROL) then return 'ctrl'; end
    return 'alt';
end

-- Colours for the bar, close to the game's own macro palette.
local function rgba(r, g, b, a)
    return imgui.GetColorU32({ r / 255, g / 255, b / 255, a or 1.0 });
end

-- Cuts text so it fits in the given width.
local function fit(text, width)
    if (text == nil or text == '') then return ''; end
    while (#text > 0 and imgui.CalcTextSize(text) > width) do
        text = text:sub(1, -2);
    end
    return text;
end

-- Draws one framed box in the theme's colours (Classic = the game's blue).
local function draw_box(dl, x1, y1, x2, y2, selected, color)
    local t   = themes.get();
    local g   = selected and t.sel or t.box;
    local top = themes.u32(g[1]);
    local bot = themes.u32(g[2]);
    if (selected and themes.sel_color ~= nil) then
        -- Your chosen colour for the selected box wins over everything.
        color = themes.sel_color;
    end
    if (color ~= nil) then
        -- The macro's own colour; a little brighter when selected.
        local k = selected and 1.15 or 1.0;
        local function c(f) return math.min(255, math.floor(f * 255 * k)); end
        top = rgba(c(color[1]), c(color[2]), c(color[3]), 0.95);
        bot = rgba(c(color[1] * 0.55), c(color[2] * 0.55), c(color[3] * 0.55), 0.95);
    end
    dl:AddRectFilledMultiColor({ x1, y1 }, { x2, y2 }, top, top, bot, bot);
    dl:AddRect({ x1, y1 }, { x2, y2 }, themes.u32(t.edge), 3.0, ImDrawFlags_None, 3.0);
    dl:AddRect({ x1 + 1, y1 + 1 }, { x2 - 1, y2 - 1 }, themes.u32(t.inner), 3.0, ImDrawFlags_None, 1.0);
end

-- Skillchain / magic burst markers ------------------------------------------

-- Server id of your current target, or nil.
local function target_id()
    local ok, id = pcall(function ()
        local mm  = AshitaCore:GetMemoryManager();
        local idx = mm:GetTarget():GetTargetIndex(0);
        if (idx == nil or idx == 0) then return nil; end
        return mm:GetEntity():GetServerId(idx);
    end);
    if (ok and id ~= nil and id ~= 0) then return id; end
    return nil;
end

-- The first weapon skill (or blood pact) or spell a macro uses.
-- Returns 'ws' or 'ma', and its name.
local function macro_action(m)
    for _, l in ipairs(m.lines or {}) do
        local cmd, rest = l:match('^%s*(/%S+)%s+(.*)$');
        if (cmd ~= nil) then
            cmd = cmd:lower();
            local name = rest:match('^"([^"]+)"') or rest:match('^(.-)%s*<') or rest:match('^(%S+)');
            if (name ~= nil) then
                name = name:gsub('%s+$', '');
                if ((cmd == '/ws' or cmd == '/weaponskill' or cmd == '/pet') and sc.ws_props(name) ~= nil) then
                    return 'ws', name;
                elseif ((cmd == '/ma' or cmd == '/magic' or cmd == '/nin' or cmd == '/ninjutsu' or cmd == '/pet')
                        and sc.spell_element(name) ~= nil) then
                    return 'ma', name;
                end
            end
        end
    end
    return nil;
end

-- Colours: red = weakest chain, then yellow, green; a gold ring for
-- Light II / Darkness II. The level number is drawn in the dot.
local SC_COLORS = {
    [1] = { 235, 70, 60 },     -- level 1: red
    [2] = { 250, 210, 40 },    -- level 2: yellow
    [3] = { 60, 220, 90 },     -- level 3 (Light / Darkness): green
    [4] = { 60, 220, 90 },     -- Light II / Darkness II: green with a gold ring
};
local MB_COLOR = { 200, 90, 255 }; -- magic burst: purple diamond

local function draw_marker(dl, x, y, kind, level)
    local ok = pcall(function ()
        local black = rgba(0, 0, 0, 0.95);
        if (kind == 'ws') then
            local c = SC_COLORS[level] or SC_COLORS[1];
            dl:AddCircleFilled({ x, y }, 8, rgba(c[1], c[2], c[3], 1.0));
            dl:AddCircle({ x, y }, 8, black, 0, 1.5);
            if (level >= 4) then dl:AddCircle({ x, y }, 10, rgba(255, 200, 40, 1.0), 0, 2.0); end
            local t = tostring(math.min(level, 3));
            local tw, th = imgui.CalcTextSize(t);
            dl:AddText({ x - tw / 2, y - th / 2 }, black, t);
        else
            local c = MB_COLOR;
            dl:AddQuadFilled({ x, y - 8 }, { x + 8, y }, { x, y + 8 }, { x - 8, y }, rgba(c[1], c[2], c[3], 1.0));
            dl:AddQuad({ x, y - 8 }, { x + 8, y }, { x, y + 8 }, { x - 8, y }, black);
        end
    end);
    if (not ok) then
        local c = (kind == 'ws') and (SC_COLORS[level] or SC_COLORS[1]) or MB_COLOR;
        dl:AddRectFilled({ x - 6, y - 6 }, { x + 6, y + 6 }, rgba(c[1], c[2], c[3], 1.0), 2.0);
    end
end

-- Recast countdown: a small number in a circle on a macro that is waiting
-- for a recast (seconds up to 99, then minutes "3m", then hours "1h"). Its corner,
-- size and colour are set in /xmacro (or /xm recast ...).
local RECAST_R = { 8, 10, 13 };
local function recast_text(secs)
    if (secs < 99.5) then return tostring(math.ceil(secs)); end
    if (secs < 3600) then return ('%dm'):fmt(math.ceil(secs / 60)); end
    return ('%dh'):fmt(math.ceil(secs / 3600));
end

local function draw_recast(dl, sx, sy, w, h, m)
    if (not themes.recast or m == nil) then return; end
    local okw, secs = pcall(usable.macro_wait, m);
    if (not okw or secs == nil or secs <= 0) then return; end
    pcall(function ()
        local text = recast_text(secs);
        local tw, th = imgui.CalcTextSize(text);
        local r = math.max(RECAST_R[themes.recast_size] or 10, tw / 2 + 3);
        local pos = themes.recast_pos;
        local cx = (pos == 'tl' or pos == 'bl') and (sx + r + 3) or ((pos == 'c') and (sx + w / 2) or (sx + w - r - 3));
        local cy = (pos == 'tl' or pos == 'tr') and (sy + r + 3) or ((pos == 'c') and (sy + h / 2) or (sy + h - r - 3));
        local c = themes.recast_color or { 1.0, 0.55, 0.1 };
        dl:AddCircleFilled({ cx, cy }, r, imgui.GetColorU32({ c[1], c[2], c[3], 1.0 }));
        dl:AddCircle({ cx, cy }, r, rgba(0, 0, 0, 0.95), 0, 1.5);
        -- Dark text on a light circle, white on a dark one.
        local light = (0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]) > 0.55;
        dl:AddText({ cx - tw / 2, cy - th / 2 }, light and rgba(0, 0, 0, 1.0) or rgba(255, 255, 255, 1.0), text);
    end);
end

local function draw_overlay()
    xm.bar_shown = false;
    if (not xm.overlay[1] or xm.data == nil or not xm.enabled) then return; end
    if (xm.data.overlay == false) then return; end

    local active = palette.open and palette.row or held_row();
    if (active == nil and editor.preview_on()) then active = 'ctrl'; end
    if (active == nil or active == 'extra') then return; end
    xm.bar_shown = true;
    local sel_slot = palette.open and palette.sel or (xm.last[active] or 1);

    -- The page of sets for the held bar (Ctrl or Alt), each set split into
    -- rows of `cols` macros. The set you're on is bright, the others dimmed.
    if (xm.set > max_sets()) then xm.set = max_sets(); end
    local base   = page_base();
    local cols, per = layout();
    local prefix = (active == 'ctrl') and 'Ctrl' or 'Alt';
    local slot_w, slot_h, gap = 112, 42, 4;
    local name_w, head_h      = 150, 30;
    local shown               = math.max(1, math.min(per, max_sets() - base + 1));
    local g                   = themes.grid(cols, shown);
    local grid_w              = slot_w * g.ncols + gap * (g.ncols - 1);
    local total_w             = math.max(grid_w, 560);
    -- A small gap between sets when each set takes more than one row.
    local set_gap             = (not g.flow and g.nrows > shown) and 8 or 0;
    local total_h             = head_h + gap + g.nrows * (slot_h + gap) + (shown - 1) * set_gap - gap;

    imgui.SetNextWindowPos({ themes.bar_x, themes.bar_y }, ImGuiCond_Always);
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoBackground,
                          ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoMove);
    if (not editor.is_open()) then pcall(themes.keep_on_top); end
    if (imgui.Begin('xmacro_bar', xm.overlay, flags)) then
        if (imgui.IsWindowFocused()) then ui_focus.ours = true; end
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        -- Other windows (any addon's) snap to the boxes you see.
        winsnap.Publish('xmacro:bar', x0, y0, total_w, total_h);
        local t     = themes.get();
        local white = themes.u32(t.text);
        local dim   = themes.u32(t.dim);
        local hint  = themes.u32(t.hint);
        local _, th = imgui.CalcTextSize('A');

        -- Header: selected macro name, then "Macro Set <book> (#set)".
        local sel_m = get_macro(active, sel_slot);
        draw_box(dl, x0, y0, x0 + name_w, y0 + head_h, false);
        dl:AddText({ x0 + 8, y0 + (head_h - th) / 2 }, white, fit(sel_m and at.to_tags(sel_m.name) or '', name_w - 16));
        draw_box(dl, x0 + name_w + gap, y0, x0 + total_w, y0 + head_h, false);
        local top = math.min(base + per - 1, max_sets());
        local title = (top > base) and ('%s  Macro Set %s (#%d)   [sets %d-%d]'):fmt(prefix, tostring(xm.book or '-'), xm.set, base, top)
                                   or ('%s  Macro Set %s (#%d)'):fmt(prefix, tostring(xm.book or '-'), xm.set);
        local rt = running_text();
        if (rt ~= nil) then title = title .. ('     Running: %s'):fmt(rt); end
        local markers = (xm.data.sc_markers ~= false);
        local tid = markers and target_id() or nil;
        local timer = nil;
        if (tid ~= nil) then
            local st, tm = sc.status(tid);
            if (st ~= nil) then title = title .. '     ' .. st; timer = tm; end
        end
        -- The weapon skill timer goes last: red while you wait, green once it's open.
        local tx, room = x0 + name_w + gap + 10, total_w - name_w - gap - 20;
        local shown_title = fit(title, room);
        dl:AddText({ tx, y0 + (head_h - th) / 2 }, white, shown_title);
        if (timer ~= nil and shown_title == title) then
            local tw = imgui.CalcTextSize(title .. '  ');
            local col = timer:find('^Wait') and rgba(255, 90, 80) or rgba(80, 230, 110);
            dl:AddText({ tx + tw, y0 + (head_h - th) / 2 }, col, fit(timer, room - tw));
        end

        for r = 1, shown do
            local set_no = base + r - 1;
            local is_active = (set_no == xm.set);
            for i = 1, 10 do
                local p  = g.pos[r][i];
                local sx = x0 + p.col * (slot_w + gap);
                local sy = y0 + head_h + gap + p.row * (slot_h + gap) + (g.row_group[p.row] - 1) * set_gap;
                local m  = get_macro(active, i, set_no);
                local selected = is_active and i == sel_slot;
                draw_box(dl, sx, sy, sx + slot_w, sy + slot_h, selected, m and m.color or nil);
                if (selected and m ~= nil and m.color ~= nil) then
                    dl:AddRect({ sx - 1, sy - 1 }, { sx + slot_w + 1, sy + slot_h + 1 }, rgba(255, 255, 255, 1.0), 3.0, ImDrawFlags_None, 2.0);
                end
                local can = (m == nil or not themes.grey_out or usable.macro(m));
                if (not is_active) then
                    dl:AddRectFilled({ sx + 2, sy + 2 }, { sx + slot_w - 2, sy + slot_h - 2 }, rgba(0, 0, 0, 0.35), 3.0);
                end
                if (not can) then
                    dl:AddRectFilled({ sx + 2, sy + 2 }, { sx + slot_w - 2, sy + slot_h - 2 }, rgba(20, 20, 20, 0.55), 3.0);
                end
                if (m ~= nil) then
                    dl:AddText({ sx + 7, sy + 4 }, (is_active and can) and white or dim, fit(at.to_tags(m.name), slot_w - 16));
                    draw_recast(dl, sx, sy, slot_w, slot_h, m);
                    if (tid ~= nil) then
                        local kind, aname = macro_action(m);
                        if (kind == 'ws') then
                            local chain, lvl = sc.ws_marker(tid, aname);
                            if (chain ~= nil) then draw_marker(dl, sx + slot_w - 12, sy + 12, 'ws', lvl); end
                        elseif (kind == 'ma') then
                            if (sc.mb_marker(tid, aname) ~= nil) then draw_marker(dl, sx + slot_w - 12, sy + 12, 'ma'); end
                        end
                    end
                end
                local h = ('%s%s'):fmt(prefix, KEYS[i]);
                if (i == 1) then h = ('Set %d  %s'):fmt(set_no, h); end
                local hw = imgui.CalcTextSize(h);
                dl:AddText({ sx + slot_w - hw - 6, sy + slot_h - th - 3 }, hint, h);
                if (selected) then
                    local cx, cy = sx - 1, sy + 10;
                    dl:AddTriangleFilled({ cx, cy }, { cx, cy + 12 }, { cx + 8, cy + 6 }, rgba(255, 255, 255, 1.0));
                end

                -- Clicking a box runs it.
                imgui.SetCursorScreenPos({ sx, sy });
                imgui.PushID(('xm_bar_%d_%d'):fmt(r, i));
                if (imgui.InvisibleButton('slot', { slot_w, slot_h }) and m ~= nil) then
                    xm.set = set_no;
                    fire(active, i);
                end
                imgui.PopID();
            end
        end

        imgui.SetCursorScreenPos({ x0, y0 });
        imgui.Dummy({ total_w, total_h });
    end
    imgui.End();
end

-- The extra row: 10 macros for special things (Warp Cudgel, Reraise
-- Earring...) that stay the same in every book and set. Ctrl+Alt+1-0 runs
-- them, tapping Ctrl+Alt (or LB+RB on the controller) opens it like a bar,
-- and you can click a box. It has its own position (/xmacro, Position).
local extra_drag = nil;   -- { x, y } where the row was when a drag started
local function draw_extra()
    if (not themes.extra_on or not xm.overlay[1] or xm.data == nil or not xm.enabled) then return; end
    if (xm.data.overlay == false) then return; end
    local active = (palette.open and palette.row == 'extra') or held_extra();
    if (not active and not themes.extra_always and not editor.preview_on()) then return; end
    local sel_slot = (palette.open and palette.row == 'extra') and palette.sel or (xm.last.extra or 1);
    local nrows = themes.extra_rows or 1;
    local cols  = themes.extra_cols or 10;
    if ((xm.xrow or 1) > nrows) then xm.xrow = 1; end
    -- Up to 10 per line each extra row starts its own line(s); past 10 the
    -- rows run on one after another (20 = two extra rows side by side).
    local g = themes.grid(cols, nrows);
    local row_gap = g.flow and 0 or 4;   -- a little space between extra rows

    local slot_w, slot_h, gap = 100, 42, 4;
    local label_w = 70;
    local total_w = label_w + gap + g.ncols * slot_w + (g.ncols - 1) * gap;
    local total_h = g.nrows * (slot_h + gap) + (nrows - 1) * row_gap - gap;

    imgui.SetNextWindowPos({ themes.extra_x, themes.extra_y }, ImGuiCond_Always);
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoBackground,
                          ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoMove);
    if (not editor.is_open()) then pcall(themes.keep_on_top); end
    if (imgui.Begin('xmacro_extra', xm.overlay, flags)) then
        if (imgui.IsWindowFocused()) then ui_focus.ours = true; end
        local dl = imgui.GetWindowDrawList();
        local x0, y0 = imgui.GetCursorScreenPos();
        winsnap.Publish('xmacro:extra', x0, y0, total_w, total_h);
        local t     = themes.get();
        local white = themes.u32(t.text);
        local dim   = themes.u32(t.dim);
        local hint  = themes.u32(t.hint);
        local _, th = imgui.CalcTextSize('A');

        for r = 1, nrows do
            local current = (r == (xm.xrow or 1));
            local first = g.pos[r][1];
            local ry = y0 + first.row * (slot_h + gap) + (r - 1) * row_gap;
            -- Side by side (past 10 per line) only the first line has a label box.
            local labelled = (not g.flow) or r == 1;
            if (labelled) then
                -- Label box: "Extra" (or "Extra 2"...). The first one also moves the rows.
                draw_box(dl, x0, ry, x0 + label_w, ry + slot_h, current and nrows > 1 and not g.flow);
                dl:AddText({ x0 + 8, ry + (slot_h - th) / 2 }, (current or nrows == 1 or g.flow) and white or dim,
                           (nrows > 1 and not g.flow) and ('Extra %d'):fmt(r) or 'Extra');
                imgui.SetCursorScreenPos({ x0, ry });
                imgui.PushID(('xm_extra_lbl_%d'):fmt(r));
                if (r == 1) then
                    -- Drag the first label box to move the rows. Saved when you let go.
                    imgui.InvisibleButton('xm_extra_drag', { label_w, slot_h });
                    if (imgui.IsItemActive()) then
                        if (extra_drag == nil) then extra_drag = { x = themes.extra_x, y = themes.extra_y }; end
                        local dx, dy = imgui.GetMouseDragDelta(0);
                        if (type(dx) == 'table') then dx, dy = dx.x or dx[1], dx.y or dx[2]; end
                        -- Snap the boxes you see to other windows (any addon's) and the screen edges,
                        -- so the rows stay there when saved. px/py: window padding around the boxes.
                        local px, py = x0 - themes.extra_x, y0 - themes.extra_y;
                        local sx, sy = winsnap.Snap('xmacro:extra', extra_drag.x + (dx or 0) + px, extra_drag.y + (dy or 0) + py, total_w, total_h);
                        themes.extra_x = math.max(0, math.floor(sx - px + 0.5));
                        themes.extra_y = math.max(0, math.floor(sy - py + 0.5));
                    elseif (extra_drag ~= nil) then
                        extra_drag = nil;
                        themes.save();
                    end
                    if (imgui.IsItemHovered()) then imgui.SetTooltip('Drag to move the extra rows'); end
                else
                    if (imgui.InvisibleButton('xm_extra_pick', { label_w, slot_h })) then xm.xrow = r; end
                    if (imgui.IsItemHovered()) then imgui.SetTooltip('Use this row for Ctrl+Alt+1-0'); end
                end
                imgui.PopID();
            end

            for i = 1, 10 do
                local p  = g.pos[r][i];
                local sx = x0 + label_w + gap + p.col * (slot_w + gap);
                local sy = y0 + p.row * (slot_h + gap) + (r - 1) * row_gap;
                local m  = get_macro('extra', i, r);
                local selected = active and current and i == sel_slot;
                draw_box(dl, sx, sy, sx + slot_w, sy + slot_h, selected, m and m.color or nil);
                if (selected and m ~= nil and m.color ~= nil) then
                    dl:AddRect({ sx - 1, sy - 1 }, { sx + slot_w + 1, sy + slot_h + 1 }, rgba(255, 255, 255, 1.0), 3.0, ImDrawFlags_None, 2.0);
                end
                local can = (m == nil or not themes.grey_out or usable.macro(m));
                if (not can) then
                    dl:AddRectFilled({ sx + 2, sy + 2 }, { sx + slot_w - 2, sy + slot_h - 2 }, rgba(20, 20, 20, 0.55), 3.0);
                end
                if (m ~= nil) then
                    dl:AddText({ sx + 7, sy + 4 }, (active and can and current) and white or dim, fit(at.to_tags(m.name), slot_w - 14));
                    draw_recast(dl, sx, sy, slot_w, slot_h, m);
                end
                if (current or (g.flow and i == 1 and nrows > 1)) then
                    local h = current and ('C+A' .. KEYS[i]) or '';
                    if (g.flow and i == 1 and nrows > 1) then h = ('Extra %d  %s'):fmt(r, h); end
                    local hw = imgui.CalcTextSize(h);
                    dl:AddText({ sx + slot_w - hw - 6, sy + slot_h - th - 3 }, hint, h);
                end
                if (selected) then
                    local cx, cy = sx - 1, sy + 10;
                    dl:AddTriangleFilled({ cx, cy }, { cx, cy + 12 }, { cx + 8, cy + 6 }, rgba(255, 255, 255, 1.0));
                end
                imgui.SetCursorScreenPos({ sx, sy });
                imgui.PushID(('xm_extra_%d_%d'):fmt(r, i));
                if (imgui.InvisibleButton('slot', { slot_w, slot_h }) and m ~= nil) then
                    xm.xrow = r;
                    fire('extra', i);
                end
                imgui.PopID();
            end
        end
        imgui.SetCursorScreenPos({ x0, y0 });
        imgui.Dummy({ total_w, total_h });
    end
    imgui.End();
end

-- Keep the mouse pointer visible over xmacro's windows. The game hides its
-- own pointer, so imgui draws one while the editor is open or the mouse is
-- over the bar. Only turned off again if xmacro turned it on.
local cursor_on = false;
local function cursor_tick()
    local ok, io_ = pcall(imgui.GetIO);
    if (not ok or io_ == nil) then return; end
    local want = editor.is_open();
    if (not want) then
        local ok2, cap = pcall(function () return io_.WantCaptureMouse; end);
        want = ok2 and cap == true and (palette.open or themes.extra_always and themes.extra_on);
    end
    if (want) then
        pcall(function () io_.MouseDrawCursor = true; end);
        cursor_on = true;
    elseif (cursor_on) then
        pcall(function () io_.MouseDrawCursor = false; end);
        cursor_on = false;
    end
end

----------------------------------------------------------------------------
-- Keyboard
----------------------------------------------------------------------------

-- Initial key presses (DirectInput GetDeviceData). This is where the game
-- reads a fresh press, so it's where macros fire and where keys get hidden.
-- False at the character select screen (no player in the world yet).
-- Skillchain notice: one small line, no box, that names a skillchain that
-- just happened on your target, like the chains addon but quieter. It shows
-- the burst elements and the weapon skill timer, fades out as the windows
-- close, and hides while the bar is open (the bar's header says the same).
local CHAIN_COLORS = {
    Light = { 255, 250, 205 }, Darkness = { 170, 150, 210 }, Fusion = { 255, 160, 80 },
    Fragmentation = { 190, 150, 255 }, Gravitation = { 200, 160, 110 }, Distortion = { 130, 200, 255 },
    Liquefaction = { 255, 110, 90 }, Induration = { 160, 230, 255 }, Detonation = { 120, 230, 140 },
    Scission = { 210, 170, 110 }, Reverberation = { 110, 160, 255 }, Impaction = { 220, 140, 255 },
    Transfixion = { 255, 255, 230 }, Compression = { 160, 160, 170 },
};
-- Your weapon skills, for the notice's "close with" row: the ones the game
-- says you have (when the binding offers HasWeaponSkill), plus every weapon
-- skill or blood pact in your current book's macros. Refreshed every 3s.
local ws_cache = { at = -100, list = {} };
local function title_case(s)
    return (s:gsub("(%a)([%w']*)", function (a, b) return a:upper() .. b; end));
end
local function known_ws()
    if (os.clock() - ws_cache.at < 3) then return ws_cache.list; end
    local seen, list = {}, {};
    local function add(name)
        local key = name:lower();
        if (not seen[key] and sc.ws_props(name) ~= nil) then
            seen[key] = true;
            list[#list + 1] = name;
        end
    end
    pcall(function ()
        local player = AshitaCore:GetMemoryManager():GetPlayer();
        if (player.HasWeaponSkill == nil) then return; end
        local found = {};
        for id, name in pairs(sc.ws_ids()) do
            if (id < 256 and player:HasWeaponSkill(id)) then found[#found + 1] = name; end
        end
        -- Too many means the call doesn't mean what we think: don't trust it.
        if (#found <= 40) then for _, name in ipairs(found) do add(title_case(name)); end end
    end);
    pcall(function ()
        local book = xm.data and xm.book and xm.data.books[xm.book];
        for _, set in pairs(book or {}) do
            if (type(set) == 'table') then
                for _, row in ipairs({ 'ctrl', 'alt' }) do
                    for _, m in pairs(set[row] or {}) do
                        local kind, name = macro_action(m);
                        if (kind == 'ws') then add(name); end
                    end
                end
            end
        end
    end);
    ws_cache.at, ws_cache.list = os.clock(), list;
    return list;
end

-- Big text without SetWindowFontScale (HorizonXI's Ashita imgui doesn't
-- have it): ImDrawList's AddText(font, size, pos, col, text) where the
-- binding takes it, else normal-size text drawn a little bolder.
local sc_font_mode = nil;   -- nil = not tried yet, 'font' = sized text works, 'plain'
local function big_text(dl, x, y, col, text, size)
    if (sc_font_mode ~= 'plain' and imgui.GetFont ~= nil) then
        local ok = pcall(function () dl:AddText(imgui.GetFont(), size, { x, y }, col, text); end);
        if (ok) then sc_font_mode = 'font'; return; end
        if (sc_font_mode == nil) then sc_font_mode = 'plain'; end
    else
        sc_font_mode = 'plain';
    end
    dl:AddText({ x, y }, col, text);
    dl:AddText({ x + 1, y }, col, text);
end

local sc_notice_open = { true };
local sc_drag = nil;   -- os.clock() of the last drag, saved once you let go
local function draw_sc_notice()
    if (not themes.sc_notice or xm.data == nil or not xm.enabled) then return; end
    local testing = os.clock() < (xm.sc_test_until or 0);
    local n = sc.notice(target_id());
    if (n == nil and (editor.preview_on() or testing)) then
        local t = 10 - ((xm.sc_test_until or 0) - os.clock());
        n = { chain = 'Fragmentation', level = 2, step = 2, burst = 'Wind/Thunder', burst_left = math.max(0, 8.8 - t),
              timer = (t < 3) and ('Wait %d'):format(3 - math.floor(t)) or ('Go! %d'):format(math.max(0, 10 - math.floor(t))),
              left = 9, age = editor.preview_on() and 9 or t, sample = true };
    end
    if (n == nil) then return; end

    -- Upper left under the HP/MP/TP by default. Shift+drag moves it, and the
    -- spot is saved.
    -- Hold Shift and drag it (or drag it while the editor is open or a test
    -- shows). A drag that started keeps going if you let go of Shift.
    local dragging = sc_drag ~= nil and imgui.IsMouseDown(0);
    local movable = editor.is_open() or testing or key_down(VK_SHIFT) or dragging;
    local scale = themes.sc_scale or 2.0;
    local x, y = themes.sc_x or 12, themes.sc_y or 130;
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);   -- a drag below writes the new spot back
    imgui.SetNextWindowBgAlpha(0);
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoBackground,
                          ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoSavedSettings);
    if (not movable) then flags = bit.bor(flags, ImGuiWindowFlags_NoInputs, ImGuiWindowFlags_NoMove); end
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 12, 6 });
    if (imgui.Begin('xmacro_sc_notice', sc_notice_open, flags)) then
        local ok, nerr = pcall(function ()
            local fade = math.max(0, math.min(1, n.left));
            local c = CHAIN_COLORS[n.opener and n.first or n.chain] or { 255, 255, 255 };
            local parts;
            if (n.opener) then
                -- Opener: "Savage Blade > Scission/Detonation  Wait 2".
                parts = {
                    { n.ws and (title_case(n.ws) .. ' > ') or 'Opened > ', rgba(235, 235, 235, fade) },
                    { n.props or '', rgba(c[1], c[2], c[3], fade) },
                };
            else
                -- Each weapon skill that closes moves it on: "Step 2: Fragmentation!",
                -- then "Step 3: Light!" after the next one.
                parts = {
                    { ('Step %d: '):format(n.step), rgba(235, 235, 235, fade) },
                    { ('%s%s!'):format(n.chain, (n.level >= 4) and ' II' or ''), rgba(c[1], c[2], c[3], fade) },
                };
                if (n.level >= 4) then parts[#parts + 1] = { '  (the end of the chain)', rgba(200, 200, 200, fade) }; end
            end
            if (n.timer ~= nil) then
                local red = n.timer:find('^Wait') ~= nil;
                parts[#parts + 1] = { '  ' .. n.timer, red and rgba(255, 90, 80, fade) or rgba(80, 230, 110, fade) };
            end
            -- Second row: your weapon skills that would close a skillchain now,
            -- strongest first, with the level in the bar's dot colours.
            local closers = sc.closers(target_id(), known_ws());
            if (n.sample) then closers = { { name = 'Savage Blade', chain = 'Light', level = 3 }, { name = 'Vorpal Blade', chain = 'Fragmentation', level = 2 } }; end
            -- Each close is a group (name + level) so a long list wraps between
            -- weapon skills, never inside one.
            local groups = {};
            for i, cl in ipairs(closers) do
                if (i > 8) then break; end
                local lc = SC_COLORS[cl.level] or SC_COLORS[1];
                groups[#groups + 1] = {
                    { cl.name .. ' ', rgba(240, 240, 240, fade) },
                    { ('Lv%d %s%s'):format(math.min(cl.level, 3), cl.chain, (cl.level >= 4) and ' II' or ''), rgba(lc[1], lc[2], lc[3], fade) },
                };
            end

            -- Sizes from the normal font, times the size you picked (text grows
            -- evenly), or as-is when sized text isn't available. Lower rows are smaller.
            local _, base_h = imgui.CalcTextSize('A');
            local small = math.max(1, scale * 0.7);
            local function text_w(text, sc_)
                local k = (sc_font_mode == 'plain') and 1 or sc_;
                local tw = imgui.CalcTextSize(text);
                return tw * k + ((k == 1) and 1 or 0);
            end
            local top_w = 0;
            for _, p in ipairs(parts) do if (p[1] ~= '') then top_w = top_w + text_w(p[1], scale); end end
            -- A row longer than this wraps onto the next line.
            local max_w = math.max(top_w, base_h * scale * 32);

            local rows = { { parts = parts, scale = scale } };
            -- Magic burst on its own row: the elements and the seconds left.
            if (n.burst ~= nil) then
                rows[#rows + 1] = { scale = small, parts = {
                    { 'Magic burst: ', rgba(200, 200, 200, fade) },
                    { n.burst, rgba(225, 190, 255, fade) },
                    { ('  %.1fs'):format(n.burst_left), rgba(225, 190, 255, fade) },
                } };
            end
            if (n.level < 4) then
                local label = 'Close with: ';
                local row = { { label, rgba(200, 200, 200, fade) } };
                local used = text_w(label, small);
                local indent = string.rep(' ', 6);
                if (#groups == 0) then row[#row + 1] = { 'none of your weapon skills', rgba(160, 160, 160, fade) }; end
                for gi, g in ipairs(groups) do
                    local sep = (gi > 1 and #row > 1) and '   ' or '';
                    local gw = text_w(sep .. g[1][1], small) + text_w(g[2][1], small);
                    if (#row > 1 and used + gw > max_w) then
                        rows[#rows + 1] = { parts = row, scale = small };
                        row = { { indent, rgba(0, 0, 0, 0) } };
                        used, sep = text_w(indent, small), '';
                        gw = text_w(g[1][1], small) + text_w(g[2][1], small);
                    end
                    row[#row + 1] = { sep .. g[1][1], g[1][2] };
                    row[#row + 1] = g[2];
                    used = used + gw;
                end
                rows[#rows + 1] = { parts = row, scale = small };
            end
            local w, h = 0, 0;
            for _, r in ipairs(rows) do
                local k = (sc_font_mode == 'plain') and 1 or r.scale;
                r.size, r.w, r.h = base_h * r.scale, 0, 0;
                for _, p in ipairs(r.parts) do
                    if (p[1] ~= '') then
                        local tw, th = imgui.CalcTextSize(p[1]);
                        p.w = tw * k + ((k == 1) and 1 or 0);
                        r.w, r.h = r.w + p.w, math.max(r.h, th * k);
                    end
                end
                w = math.max(w, r.w);
                h = h + r.h + ((h > 0) and 4 or 0);
            end
            -- Drawn on imgui's foreground layer, so the editor or another window
            -- can't cover it (the editor opens over the top-left corner).
            local dl = (imgui.GetForegroundDrawList ~= nil) and imgui.GetForegroundDrawList() or imgui.GetWindowDrawList();
            local px, py = imgui.GetCursorScreenPos();
            -- A dark backing with a stripe in the skillchain's colour, and a
            -- bright frame for the first second so a new skillchain catches the eye.
            dl:AddRectFilled({ px - 10, py - 4 }, { px + w + 10, py + h + 4 }, rgba(0, 0, 0, 0.6 * fade), 6);
            dl:AddRectFilled({ px - 10, py - 4 }, { px - 5, py + h + 4 }, rgba(c[1], c[2], c[3], fade), 3);
            local pop = 1 - math.min(1, (n.age or 9));
            if (pop > 0) then
                dl:AddRect({ px - 10, py - 4 }, { px + w + 10, py + h + 4 }, rgba(c[1], c[2], c[3], pop), 6, 0, 3);
            end
            if (movable) then
                dl:AddRect({ px - 10, py - 4 }, { px + w + 10, py + h + 4 }, rgba(255, 255, 255, 0.35), 6, 0, 1);
            end
            local shadow = rgba(0, 0, 0, fade);
            local cy = py;
            for _, r in ipairs(rows) do
                local cx = px;
                for _, p in ipairs(r.parts) do
                    if (p[1] ~= '') then
                        big_text(dl, cx + 2, cy + 2, shadow, p[1], r.size);
                        big_text(dl, cx, cy, p[2], p[1], r.size);
                        cx = cx + p.w;
                    end
                end
                cy = cy + r.h + 4;
            end
            imgui.Dummy({ w, h });
            if (movable) then
                local wx, wy = imgui.GetWindowPos();
                if (math.abs(wx - x) >= 1 or math.abs(wy - y) >= 1) then
                    themes.sc_x, themes.sc_y = math.floor(wx), math.floor(wy);
                    sc_drag = os.clock();
                end
                if (imgui.IsWindowHovered()) then imgui.SetTooltip('Drag to move the skillchain notice (Shift+drag any time).'); end
            end
        end);
        if (not ok and not xm.sc_err) then xm.sc_err = true; msg('Skillchain notice error: ' .. tostring(nerr)); end
    end
    imgui.End();
    imgui.PopStyleVar(1);
    if (sc_drag ~= nil and not imgui.IsMouseDown(0) and os.clock() - sc_drag > 0.3) then
        sc_drag = nil;
        themes.save();
    end
end

local function logged_in()
    local ok, ent = pcall(GetPlayerEntity);
    if (not ok or ent == nil) then return false; end
    local name = AshitaCore:GetMemoryManager():GetParty():GetMemberName(0);
    return name ~= nil and name ~= '';
end

-- True while you're typing: the chat line (or another game text box) is
-- open, the editor has a text box selected, or it was open a moment ago
-- (the Enter that sends a chat line can arrive after the line closes).
local typing_until = 0;
local loaded_at = os.clock();
local function typing()
    local now = os.clock();
    local open = false;
    local ok, v = pcall(function () return AshitaCore:GetChatManager():IsInputOpen(); end);
    if (ok and v ~= nil and v ~= false and v ~= 0) then open = true; end
    if (not open) then
        local ok2, io_ = pcall(imgui.GetIO);
        if (ok2 and io_ ~= nil) then
            local ok3, want = pcall(function () return io_.WantTextInput; end);
            if (ok3 and want == true) then open = true; end
        end
    end
    if (open) then typing_until = now + 0.4; end
    if (not logged_in()) then return true; end
    -- Ignore keys for a moment after loading, so the Enter used to type
    -- "/addon reload xmacro" can't fire a macro.
    return open or now < typing_until or now - loaded_at < 1.0;
end

-- Keys xmacro itself uses with Ctrl/Alt; anything else pressed with
-- Ctrl/Alt is a game shortcut and is passed through.
local XM_KEYS = {};
for _, k in ipairs(MOD_KEYS) do XM_KEYS[k] = true; end
for k = DIK_1, DIK_0 do XM_KEYS[k] = true; end
for _, k in ipairs(NAV_KEYS) do XM_KEYS[k] = true; end
XM_KEYS[0x2A] = true; XM_KEYS[0x36] = true;   -- Shift (Ctrl+Shift is left alone)
local pass_mods = false;

-- Ctrl+R: the game cycles through everyone who sent you a tell and keeps
-- its place between uses, so a fresh Ctrl+R often lands on an older
-- sender. xmacro keeps its own list of senders (newest first) and fixes the
-- chat line: the first Ctrl+R is always the last sender, and pressing it
-- again while the line is open goes further back.
local DIK_R = 0x13;
local tells = {};                         -- recent tell senders, newest first
local reply = { idx = 0, pending = nil, r_down = false };
local TELL_KEEP = 10;

local function on_tell(data)
    if (data == nil or #data < 0x18 or data:byte(5) ~= 3) then return; end   -- 0x017 mode 3 = tell
    local name = data:sub(9, 23):match('^[^%z]+');
    if (name == nil or name == '') then return; end
    for i = #tells, 1, -1 do
        if (tells[i]:lower() == name:lower()) then table.remove(tells, i); end
    end
    table.insert(tells, 1, name);
    while (#tells > TELL_KEEP) do table.remove(tells); end
end

local function input_text()
    local ok, t = pcall(function () return AshitaCore:GetChatManager():GetInputTextRaw(); end);
    return (ok and type(t) == 'string') and t or '';
end

local function input_is_open()
    local ok, v = pcall(function () return AshitaCore:GetChatManager():IsInputOpen(); end);
    return ok and v ~= nil and v ~= false and v ~= 0;
end

-- "Always on top" steps back when you click another addon's window, so that
-- window can stay in front. It comes back when you click one of xmacro's
-- windows, or when the editor or the bar opens.
local top_state = { down = false, editor = false, bar = false };
local function step_back_tick(mine)
    local ed_open, bar_open = editor.is_open() == true, palette.open == true;
    local opened = (ed_open and not top_state.editor) or (bar_open and not top_state.bar);
    top_state.editor, top_state.bar = ed_open, bar_open;
    if (imgui.IsMouseDown(0) or imgui.IsMouseDown(1)) then
        top_state.down = true;
    elseif (top_state.down) then
        top_state.down = false;
        if (ui_focus.other) then themes.stepped_back = true; end
    end
    if (opened or (mine and not top_state.down)) then themes.stepped_back = false; end
end

-- Run at the start of each frame, before xmacro draws its windows.
local function focus_tick()
    local okf, any = pcall(imgui.IsWindowFocused, ImGuiFocusedFlags_AnyWindow or 4);
    local oke, ed_f = pcall(editor.is_focused);
    local mine = ui_focus.ours or (oke and ed_f == true);
    ui_focus.other = okf and any == true and not mine;
    ui_focus.ours_last = mine;
    ui_focus.ours = false;
    pcall(step_back_tick, mine);
end

-- Another addon's window has the keyboard, or an imgui text box is active.
local function other_ui_has_keys()
    if (ui_focus.other) then return true; end
    local ok, io_ = pcall(imgui.GetIO);
    if (ok and io_ ~= nil) then
        local ok2, w = pcall(function () return io_.WantTextInput; end);
        if (ok2 and w == true) then return true; end
    end
    return false;
end

-- While another addon's window has the keyboard, the game doesn't take
-- Ctrl/Alt shortcuts anyway, and hiding Ctrl/Alt from it then made Ctrl+R
-- pop up the game's chat-mode bar. So xmacro stops hiding them until that
-- window loses focus. xmacro's own Ctrl/Alt macros still work.
local function other_ui_keyboard()
    if (ui_focus.other) then return true; end
    local ok, io_ = pcall(imgui.GetIO);
    if (ok and io_ ~= nil) then
        local ok2, w = pcall(function () return io_.WantCaptureKeyboard; end);
        if (ok2 and w == true and not ui_focus.ours_last) then return true; end
    end
    return false;
end

-- Called from key_data for the R key (before the typing check).
local function reply_key(e)
    if (e.key ~= DIK_R) then return; end
    if (not e.down) then reply.r_down = false; return; end
    if (reply.r_down) then return; end               -- key repeat
    reply.r_down = true;
    if (xm.data == nil or xm.data.reply_last == false or #tells == 0) then return; end
    if (not key_down(VK_CONTROL) or key_down(VK_MENU) or key_down(VK_SHIFT)) then return; end
    if (other_ui_has_keys()) then reply.pending = nil; return; end   -- e.g. Info Manager's window is focused
    local cur = tells[reply.idx];
    local open = input_is_open();
    if (open and cur ~= nil and input_text():lower():find('/tell ' .. cur:lower(), 1, true) == 1) then
        reply.idx = (reply.idx % #tells) + 1;        -- pressed again: one further back
    else
        reply.idx = 1;                               -- fresh press: last sender
    end
    reply.pending = { name = tells[reply.idx], till = os.clock() + 0.6, n = 0 };
end

-- d3d_present: once the game has opened the chat line, put our name in it.
local function reply_tick()
    local p = reply.pending;
    if (p == nil) then return; end
    if (os.clock() > p.till) then reply.pending = nil; return; end
    if (not input_is_open()) then return; end
    if (other_ui_has_keys()) then reply.pending = nil; return; end
    -- Only fix up a tell line the game itself opened with Ctrl+R; never
    -- write into the chat line otherwise.
    local cur = input_text();
    if (type(cur) ~= 'string' or not cur:lower():find('^/t%a*%s')) then return; end
    local want = '/tell ' .. p.name .. ' ';
    if (cur ~= want) then
        pcall(function () AshitaCore:GetChatManager():SetInputText(want); end);
    end
    p.n = p.n + 1;
    if (p.n >= 4) then reply.pending = nil; end      -- a few frames, in case the game writes late
end
-- Keys that turned pass_mods on stay hidden for a couple of key_state
-- reads, so the game sees Ctrl/Alt go down first and then the key, like a
-- normal Ctrl+R. Showing both at once made the game run Ctrl+R twice
-- (reply went one sender too far back).
local pass_hold = {};
local PASS_HOLD_READS = 2;

-- Esc three times quickly closes the editor and cancels (like B x3).
local esc_presses, esc_down = {}, false;
local function esc_key(e)
    if (e.key ~= DIK_ESCAPE) then return; end
    if (not e.down) then esc_down = false; return; end
    if (esc_down) then return; end                   -- key repeat
    esc_down = true;
    if (not editor.is_open()) then esc_presses = {}; return; end
    local now, t = os.clock(), {};
    for _, p in ipairs(esc_presses) do if (now - p <= 1.0) then t[#t + 1] = p; end end
    t[#t + 1] = now;
    esc_presses = t;
    if (#t >= 3) then
        esc_presses = {};
        if (palette.open) then close_palette(); end
        editor.cancel_close();
        e.blocked = true;
    end
end

ashita.events.register('key_data', 'xmacro_key_data', function (e)
    if (not xm.enabled) then return; end
    reply_key(e);
    esc_key(e);
    if (e.blocked) then return; end
    if (typing()) then
        palette.tap_mod = nil;
        return;
    end

    -- Ctrl / Alt: hide from the game and work out if it was a tap.
    if (is_mod(e.key)) then
        if (xm.hide_palette and not other_ui_keyboard()) then e.blocked = true; end
        local row = mod_row(e.key);
        if (e.down) then
            if (palette.tap_mod == nil) then
                palette.tap_mod  = row;
                palette.tap_used = false;
                palette.tap_both = false;
            elseif (palette.tap_mod ~= row and not palette.tap_used) then
                -- Ctrl+Alt together: a tap of both opens the extra row.
                palette.tap_used = true;
                palette.tap_both = themes.extra_on;
            end
        elseif (palette.tap_both) then
            -- First of the two let go: open (or close) the extra row.
            palette.tap_both = false;
            palette.tap_mod  = nil;
            if (not key_down(VK_SHIFT)) then toggle_palette('extra'); end
        elseif (palette.tap_mod == row) then
            if (not palette.tap_used and not key_down(VK_SHIFT)) then
                toggle_palette(row);
            end
            palette.tap_mod = nil;
        end
        return;
    end

    -- Any other key while Ctrl/Alt is held means it wasn't a tap. A key
    -- xmacro doesn't use (Ctrl+R...) lets the game see Ctrl/Alt (key_state).
    if (e.down and (palette.tap_mod ~= nil or held_row() ~= nil or held_extra())) then
        palette.tap_used = true;
        palette.tap_both = false;
        if (not XM_KEYS[e.key] and not palette.open and not pass_mods) then
            pass_mods = true;
            pass_hold[e.key] = PASS_HOLD_READS;
        end
    end

    -- 1..0 with Ctrl/Alt held, or with the palette open.
    if (e.key >= DIK_1 and e.key <= DIK_0) then
        local row = held_row() or (held_extra() and 'extra') or (palette.open and palette.row) or nil;
        if (row == nil) then return; end
        e.blocked = true;
        if (e.down) then fire(row, e.key - DIK_1 + 1); end
        return;
    end

    -- Holding Ctrl or Alt: Up/Down changes macro set (staying on the same
    -- macro position), Left/Right moves along the row, Enter runs it.
    local hrow = held_row();
    if (hrow ~= nil and (e.key == DIK_UP or e.key == DIK_DOWN or e.key == DIK_LEFT or e.key == DIK_RIGHT
            or e.key == DIK_RETURN or e.key == DIK_NUMPADENTER)) then
        e.blocked = true;
        if (not e.down) then return; end
        if (not palette.open or palette.row ~= hrow) then open_palette(hrow); end
        if (e.key == DIK_UP or e.key == DIK_DOWN) then
            change_set(e.key == DIK_UP and -1 or 1);
        elseif (e.key == DIK_LEFT) then
            move_sel('left');
        elseif (e.key == DIK_RIGHT) then
            move_sel('right');
        else
            fire(palette.row, palette.sel);
        end
        return;
    end

    -- Arrows / Enter / Esc only while the palette is open.
    if (not palette.open) then return; end
    for _, k in ipairs(NAV_KEYS) do
        if (e.key == k) then
            e.blocked = true;
            if (e.down) then
                if (k == DIK_ESCAPE) then close_palette();
                elseif (k == DIK_RETURN or k == DIK_NUMPADENTER) then fire(palette.row, palette.sel);
                elseif (k == DIK_UP) then move_sel('up');
                elseif (k == DIK_DOWN) then move_sel('down');
                elseif (k == DIK_LEFT) then move_sel('left');
                elseif (k == DIK_RIGHT) then move_sel('right');
                end
            end
            return;
        end
    end
end);

-- Held key state (DirectInput GetDeviceState). Keep the game from seeing
-- Ctrl/Alt held, and the keys the palette is using.
ashita.events.register('key_state', 'xmacro_key_state', function (e)
    if (not xm.enabled) then return; end
    local ptr = ffi.cast('uint8_t*', e.data_raw);
    if (pass_mods and ptr[DIK_LCONTROL] == 0 and ptr[DIK_RCONTROL] == 0 and ptr[DIK_LMENU] == 0 and ptr[DIK_RMENU] == 0) then
        pass_mods = false;
    end
    if (typing()) then return; end
    if (xm.hide_palette and other_ui_keyboard()) then
        pass_mods, pass_hold = false, {};
    elseif (xm.hide_palette) then
        -- Ctrl/Alt + another key (Ctrl+R to reply to a tell, Alt+Tab...):
        -- let the game see Ctrl/Alt until they're let go, so the shortcut
        -- works on the first try. Only Ctrl/Alt alone, or with 1-0 and the
        -- arrows/Enter that xmacro uses, stay hidden.
        local mod_held = false;
        for _, k in ipairs(MOD_KEYS) do if (ptr[k] ~= 0) then mod_held = true; end end
        if (not mod_held) then
            pass_mods = false;
            pass_hold = {};
        elseif (not pass_mods and not palette.open) then
            for k = 0, 255 do
                if (ptr[k] ~= 0 and not XM_KEYS[k]) then
                    pass_mods = true;
                    pass_hold[k] = PASS_HOLD_READS;
                end
            end
        end
        if (pass_mods) then
            palette.tap_used = true;   -- not a tap: don't open the bar on release
            for k, n in pairs(pass_hold) do
                if (ptr[k] == 0 or n <= 0) then
                    pass_hold[k] = nil;
                else
                    ptr[k] = 0;
                    pass_hold[k] = n - 1;
                end
            end
        else
            for _, k in ipairs(MOD_KEYS) do ptr[k] = 0; end
        end
    end
    if (palette.open or held_row() ~= nil or held_extra()) then
        for k = DIK_1, DIK_0 do ptr[k] = 0; end
    end
    if (palette.open) then
        for _, k in ipairs(NAV_KEYS) do ptr[k] = 0; end
    end
end);

----------------------------------------------------------------------------
-- Controller
----------------------------------------------------------------------------

-- Holding the D-pad keeps moving, like the game's palette:
-- one step at once, then after a short pause it repeats quickly.
local PAD_REPEAT_DELAY = 0.35;   -- seconds before repeating starts
local PAD_REPEAT_RATE  = 0.07;   -- seconds between repeats
local b_presses = {};            -- recent B presses, for B x3 closing the editor
local B_CLOSE_TIME = 1.0;        -- three presses within this many seconds
local pad_repeat = nil;          -- { name = 'Left'|'Right', next = time, editor = bool }

local function pad_repeat_tick()
    if (pad_repeat == nil) then return; end
    local now = os.clock();
    if (pad_repeat.editor) then
        if (not editor.wants_pad()) then pad_repeat = nil; return; end
        if (now >= pad_repeat.next) then
            editor.pad(pad_repeat.name);
            pad_repeat.next = now + PAD_REPEAT_RATE;
        end
        return;
    end
    if (not palette.open) then pad_repeat = nil; return; end
    if (now >= pad_repeat.next) then
        move_sel(pad_repeat.name:lower());
        pad_repeat.next = now + PAD_REPEAT_RATE;
    end
end

-- Handles a controller button by name. Returns true if the game shouldn't see it.
local function pad_button(name, down)
    if (not down and pad_repeat ~= nil and pad_repeat.name == name) then pad_repeat = nil; end
    if (not xm.enabled or xm.data == nil or xm.data.controller == false) then return false; end
    if (not logged_in()) then return false; end

    local bumper_row = (name == 'LB' and 'ctrl') or (name == 'RB' and 'alt') or nil;

    if (not down) then
        -- Bumper released: pressing the open bar's bumper again closes it,
        -- unless it was held to change sets.
        if (bumper_row ~= nil) then
            local h = palette.held[name];
            palette.held[name] = nil;
            if (h ~= nil and h.was_open and h.was_row == bumper_row and not h.used) then
                close_palette();
            end
        end
        -- Always swallow the release of a press we swallowed.
        local was = palette.blocked[name];
        palette.blocked[name] = nil;
        return was == true;
    end

    -- B three times quickly closes the editor and cancels, whatever else B
    -- is doing (closing the bar, backing up in the editor) and even with
    -- "Use the controller here" off.
    if (name == 'B' and editor.is_open()) then
        local now = os.clock();
        local t = {};
        for _, p in ipairs(b_presses) do if (now - p <= B_CLOSE_TIME) then t[#t + 1] = p; end end
        t[#t + 1] = now;
        b_presses = t;
        if (#t >= 3) then
            b_presses = {};
            pad_repeat = nil;
            if (palette.open) then close_palette(); end
            editor.cancel_close();
            palette.blocked[name] = true;
            return true;
        end
    end

    -- With the editor focused (and the bar closed), the controller works the editor.
    if (not palette.open and editor.wants_pad() and editor.pad(name)) then
        if (name == 'Left' or name == 'Right' or name == 'Up' or name == 'Down') then
            pad_repeat = { name = name, next = os.clock() + PAD_REPEAT_DELAY, editor = true };
        end
        palette.blocked[name] = true;
        return true;
    end

    local handled = false;
    local holding = palette.held.LB or palette.held.RB;
    local other = (name == 'LB') and palette.held.RB or (name == 'RB') and palette.held.LB or nil;
    if (bumper_row ~= nil and other ~= nil and themes.extra_on) then
        -- LB + RB together: the extra row.
        palette.held[name] = { was_open = true, was_row = 'extra', used = true };
        other.used = true;
        open_palette('extra');
        handled = true;
    elseif (bumper_row ~= nil) then
        palette.held[name] = { was_open = palette.open, was_row = palette.row, used = false };
        if (not palette.open or palette.row ~= bumper_row) then
            open_palette(bumper_row);
        end
        handled = true;
    elseif (holding ~= nil and (name == 'Up' or name == 'Down')) then
        -- Holding a bumper + D-pad up/down changes macro set, like the game.
        change_set(name == 'Up' and -1 or 1);
        holding.used = true;
        handled = true;
    elseif (palette.open) then
        -- Moving while a bumper is held shouldn't close the bar on release.
        if (holding ~= nil) then holding.used = true; end
        if     (name == 'A')     then fire(palette.row, palette.sel); handled = true;
        elseif (name == 'B')     then close_palette(); handled = true;
        elseif (name == 'Up' or name == 'Down' or name == 'Left' or name == 'Right') then
            move_sel(name:lower());
            pad_repeat = { name = name, next = os.clock() + PAD_REPEAT_DELAY };
            handled = true;
        elseif (name == 'X')     then change_set(-1); handled = true;
        elseif (name == 'Y')     then change_set(1); handled = true;
        end
    end

    if (handled) then palette.blocked[name] = true; end
    return handled;
end

-- XInput (Xbox controllers when the game's gamepad setting uses XInput).
local XINPUT_BUTTONS = {
    [0] = 'Up', [1] = 'Down', [2] = 'Left', [3] = 'Right',
    [4] = 'Start', [5] = 'Back',
    [8] = 'LB', [9] = 'RB', [12] = 'A', [13] = 'B', [14] = 'X', [15] = 'Y',
};

ashita.events.register('xinput_button', 'xmacro_xinput_button', function (e)
    local name = XINPUT_BUTTONS[e.button];
    if (name == nil) then return; end
    if (pad_button(name, e.state == 1)) then
        e.blocked = true;
    end
end);

-- DirectInput (Xbox controllers when the game's gamepad setting uses DirectInput).
-- Buttons start at 48 and read 128 when pressed. The d-pad is at 32 as an angle.
local DINPUT_BUTTONS = {
    [48] = 'A', [49] = 'B', [50] = 'X', [51] = 'Y', [52] = 'LB', [53] = 'RB',
    [54] = 'Back', [55] = 'Start',
};
local DPAD_ANGLES = { [0] = 'Up', [9000] = 'Right', [18000] = 'Down', [27000] = 'Left' };
local dpad_state = nil;

ashita.events.register('dinput_button', 'xmacro_dinput_button', function (e)
    if (e.button == 32) then
        local dir = DPAD_ANGLES[e.state];
        local block = false;
        if (dpad_state ~= nil and dpad_state ~= dir) then
            block = pad_button(dpad_state, false) or block;
        end
        if (dir ~= nil and dir ~= dpad_state) then
            block = pad_button(dir, true) or block;
        end
        dpad_state = dir;
        if (block) then e.blocked = true; end
        return;
    end
    local name = DINPUT_BUTTONS[e.button];
    if (name == nil) then return; end
    if (pad_button(name, e.state == 128)) then
        e.blocked = true;
    end
end);

----------------------------------------------------------------------------
-- Saving, importing and the editor
----------------------------------------------------------------------------

-- Set further down: copies a saved character's macros to the others.
local sync_from;

-- Saves to macros\<CharacterName>.lua (default.lua is left as a template).
local function save_macros()
    if (xm.data == nil) then return; end
    local path = (xm.char ~= '') and ('%s%s.lua'):fmt(macro_dir(), xm.char) or ('%sdefault.lua'):fmt(macro_dir());
    local ok, e = storage.save(xm.data, path);
    if (not ok) then
        err(('Could not save %s: %s'):fmt(path, tostring(e)));
        return;
    end
    if (xm.file ~= path) then
        msg(('Saved your macros to %s'):fmt(path:match('[^\\/]+$')));
    end
    xm.file = path;
    if (xm.book == nil or xm.data.books[xm.book] == nil) then
        xm.book = storage.book_list(xm.data)[1];
    end
    save_state();
    if (xm.char ~= '' and sync_from ~= nil) then pcall(sync_from, xm.char, xm.data); end
end

----------------------------------------------------------------------------
-- Sharing macros with other xmacro players (share.lua)
----------------------------------------------------------------------------

local SHARE_GAP        = 1.5;   -- seconds between share tells
local SHARE_MAX_PIECES = 40;    -- longer shares: use a share code instead
local share_out = nil;          -- { to, pieces, i, next }
local share_in  = {};           -- [sender|id] = { from, total, got, pieces, at }
local share_pending = nil;      -- { from, s }

local function share_what(kind)
    -- What to share: the editor's pick when it is open, else the bar's.
    local sel = editor.selection();
    if (sel == nil) then
        local row = (palette.open and palette.row) or 'ctrl';
        sel = { data = xm.data, book = xm.book, set = xm.set, row = row, slot = xm.last[row] or 1, xrow = xm.xrow };
    end
    if (sel.data == nil) then return nil, nil, 'no macros loaded'; end
    local what = { kind = kind, book = sel.book, set = sel.set, row = sel.row, slot = sel.slot, xrow = sel.xrow };
    if (sel.row == 'extra' and kind ~= 'macro') then return nil, nil, 'the extra row can only be shared one macro at a time'; end
    return sel.data, what, nil;
end

local function share_code(kind)
    local data, what, why = share_what(kind);
    if (data == nil) then return nil, why; end
    return share.encode(data, what, storage.normalize);
end

-- Copies a share code for the picked macro / set / book to the clipboard.
local function share_copy(kind)
    local code, n = share_code(kind);
    if (code == nil) then err('Nothing to share: ' .. tostring(n)); return; end
    local ok = pcall(imgui.SetClipboardText, code);
    if (ok) then
        msg(('Copied a share code for %d macro%s (%d characters). Paste it to your friend; they use /xm paste or "Paste share code" in /xmacro.'):fmt(n, n == 1 and '' or 's', #code));
    else
        msg('Share code (copy it from here): ' .. code);
    end
end

-- Sends the picked macro / set to a player by tell, a piece at a time.
local function share_send(kind, to)
    to = tostring(to or ''):gsub('%s', '');
    if (not to:match('^%a+$')) then err('Who should get it? /xm share ' .. kind .. ' <player>'); return; end
    if (share_out ~= nil) then err(('Still sending to %s (%d/%d). /xm share stop cancels it.'):fmt(share_out.to, share_out.i - 1, #share_out.pieces)); return; end
    local code, n = share_code(kind);
    if (code == nil) then err('Nothing to share: ' .. tostring(n)); return; end
    local id = ('%04x'):fmt((os.time() * 7 + math.random(0, 0xFFFF)) % 0x10000);
    local pieces = share.pieces(code, id);
    if (#pieces > SHARE_MAX_PIECES) then
        err(('That is %d tells, too many to send. Use a share code instead (/xm share %s copies it).'):fmt(#pieces, kind));
        return;
    end
    share_out = { to = to, pieces = pieces, i = 1, next = 0 };
    msg(('Sending %d macro%s to %s in %d tell%s (about %ds). They need xmacro to receive it.'):fmt(n, n == 1 and '' or 's', to, #pieces, #pieces == 1 and '' or 's', math.ceil(#pieces * SHARE_GAP)));
end

local function share_tick()
    local o = share_out;
    if (o == nil or os.clock() < o.next) then return; end
    AshitaCore:GetChatManager():QueueCommand(1, ('/tell %s %s'):fmt(o.to, o.pieces[o.i]));
    o.i = o.i + 1;
    o.next = os.clock() + SHARE_GAP;
    if (o.i > #o.pieces) then
        msg(('Sent to %s.'):fmt(o.to));
        share_out = nil;
    end
end

local function share_offer(from, s)
    share_pending = { from = from, s = s };
    local what = s.kind == 'macro' and 'a macro' or (s.kind == 'set' and 'a macro set' or 'a macro book');
    msg(('%s shared %s with you (%d macro%s%s). Type /xm accept to add it or /xm decline. It never replaces your own macros.'):fmt(
        from, what, s.count, s.count == 1 and '' or 's', s.book and (', book ' .. s.book) or ''));
end

-- An incoming tell. Returns true when it was a share piece (hidden from chat).
local function share_on_tell(data)
    if (data == nil or #data < 0x18 or data:byte(5) ~= 3) then return false; end
    local from = data:sub(9, 23):match('^[^%z]+');
    local text = data:sub(24):match('^[^%z]*');
    local id, n, total, piece = share.parse_piece(text);
    if (id == nil or from == nil) then return false; end
    if (total < 1 or total > 200 or n < 1 or n > total) then return true; end
    local key = from .. '|' .. id;
    local now = os.clock();
    for k, v in pairs(share_in) do if (now - v.at > 120) then share_in[k] = nil; end end
    local b = share_in[key];
    if (b == nil) then
        b = { from = from, total = total, got = 0, pieces = {}, at = now };
        share_in[key] = b;
        if (total > 1) then msg(('Receiving macros from %s (%d tells)...'):fmt(from, total)); end
    end
    b.at = now;
    if (b.pieces[n] == nil) then b.pieces[n] = piece; b.got = b.got + 1; end
    if (b.got >= b.total) then
        share_in[key] = nil;
        local s, why = share.decode('XM1:' .. table.concat(b.pieces));
        if (s == nil) then err(('The macros from %s did not arrive whole (%s). Ask them to send again.'):fmt(from, tostring(why)));
        else share_offer(from, s); end
    end
    return true;
end

local function share_accept()
    if (share_pending == nil) then msg('Nothing to accept.'); return; end
    if (xm.data == nil) then err('No macros loaded yet.'); return; end
    local p = share_pending;
    share_pending = nil;
    pcall(editor.flush);
    local text = share.apply(xm.data, p.s, p.from);
    save_macros();
    pcall(editor.refresh);
    msg(text);
end

local function share_paste(code)
    if (code == nil or code == '') then
        local ok, c = pcall(imgui.GetClipboardText);
        code = ok and c or '';
    end
    local s, why = share.decode(code);
    if (s == nil) then err('Could not read the share code: ' .. tostring(why)); return; end
    share_pending = { from = 'share code', s = s };
    share_accept();
end

-- Copies XIUI's hotbar and crossbar macros into books named "XIUI ...",
-- replacing books with the same name (see xiui.lua). profile: an XIUI
-- profile name, or nil for this character's current XIUI profile.
local function import_xiui(profile)
    if (xm.data == nil) then xm.data = { books = {} }; end
    local okp, sid = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    local cfg, from = xiui.read(xm.char ~= '' and xm.char or 'default', okp and sid or nil, profile);
    if (cfg == nil) then err('XIUI import: ' .. tostring(from) .. '.'); return; end
    local books = xiui.books(cfg);
    if (#books == 0) then err(('XIUI import: no hotbar or crossbar macros in "%s".'):fmt(tostring(from))); return; end
    local n = 0;
    xm.data.books = xm.data.books or {};
    xm.data.book_order = xm.data.book_order or storage.book_list(xm.data);
    for _, b in ipairs(books) do
        local had = (xm.data.books[b.title] ~= nil);
        xm.data.books[b.title] = b.sets;
        if (not had) then table.insert(xm.data.book_order, b.title); end
        n = n + b.count;
    end
    save_macros();
    editor.refresh();
    msg(('Imported %d macro(s) into %d book(s) from XIUI profile "%s" (books named XIUI ...).'):fmt(n, #books, tostring(from)));
end

-- A game book always replaces the xmacro book with the same name, so
-- there is only ever one book per name (never "WHM (game)"), and the
-- game's books come first, in the game's order.
local function import_game_macros(dir)
    if (xm.data == nil) then xm.data = { books = {} }; end
    if (dir == nil) then
        local sid = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0);
        local found, all = storage.find_char_dir(sid);
        if (found == nil) then
            if (#all == 0) then
                err('Could not find the game\'s USER folder. Use: /xm import "<path to FINAL FANTASY XI\\USER\\your folder>"');
                return;
            end
            -- Several characters: list them so the right one can be picked.
            for _, c in ipairs(all) do
                local names = {};
                for _, b in ipairs(storage.read_game_macros(c.path)) do
                    if (#names < 6) then names[#names + 1] = b.title; end
                end
                c.titles = table.concat(names, ', ');
                msg(('%s: %s'):fmt(c.name, c.titles));
            end
            msg('Pick your folder in the editor, or type /xm import <folder>.');
            editor.set_choices(all);
            return;
        end
        dir = found;
    end

    local books = storage.read_game_macros(dir);
    if (#books == 0) then
        err('No game macros found in ' .. dir);
        return;
    end
    local count = 0;
    for _, b in ipairs(books) do
        local name = b.title;
        xm.data.books[name] = b.sets;
        xm.data.game_books = xm.data.game_books or {};
        xm.data.game_books[name] = true;
        xm.data.book_order = storage.book_list(xm.data);
        -- book_list put the new book in by name; move it to the end so the game's order is kept.
        for i, k in ipairs(xm.data.book_order) do
            if (k == name) then table.remove(xm.data.book_order, i); break; end
        end
        table.insert(xm.data.book_order, name);
        count = count + 1;
    end
    do
        -- Game books first in the game's order, then any other books after.
        local order, seen = {}, {};
        for _, b in ipairs(books) do
            if (not seen[b.title]) then order[#order + 1] = b.title; seen[b.title] = true; end
        end
        for _, k in ipairs(storage.book_list(xm.data)) do
            if (not seen[k]) then order[#order + 1] = k; seen[k] = true; end
        end
        xm.data.book_order = order;
    end
    save_macros();
    editor.refresh();
    pcall(at.learn_data, xm.data);
    at.save();
    msg(('Imported %d book(s) from your game macros, replacing books with the same name.'):fmt(count));
end

-- Exports all books, or one book, to exports\<name>_<date>.txt and .lua.
-- data/who: another character's macros and name (editor's character list);
-- defaults to the logged-in character.
local function export_macros(only, data, who)
    data = data or xm.data;
    if (data == nil) then err('Nothing to export.'); return; end
    if (only ~= nil and data.books[only] == nil) then err('No such book.'); return; end
    local dir = ('%s\\exports\\'):fmt(addon.path);
    ashita.fs.create_dir(dir);
    who = who or ((xm.char ~= '') and xm.char or 'macros');
    -- Books imported from the game next to a book with the same name are
    -- called "Name (game)"; exports use the plain name.
    local function plain(k)
        if (type(k) ~= 'string') then return k; end
        return (k:gsub(' %(game%)$', ''):gsub(' %(game %d+%)$', ''));
    end
    local what = only and (tostring(plain(only)):gsub('[^%w_%-]', '_')) or 'all';
    local base = ('%s%s_%s_%s'):fmt(dir, who, what, os.date('%Y%m%d_%H%M%S'));

    -- The .lua copy has the same layout as your macro file, so it can be
    -- copied into macros\ (named <CharacterName>.lua) to load it.
    -- Books imported from the game next to a book with the same name are
    -- called "Name (game)" here. Exports use the plain book name, so that
    -- importing the file replaces the matching book.
    local copy = { books = {}, book_order = {} };
    local renamed = {};
    for _, k in ipairs(storage.book_list(data)) do
        if (only == nil or k == only) then
            local n = plain(k);
            -- If both "WHM" and "WHM (game)" exist, only "WHM" is exported.
            local dup = (n ~= k and data.books[n] ~= nil);
            if (not dup and copy.books[n] == nil) then
                copy.books[n] = data.books[k];
                copy.book_order[#copy.book_order + 1] = n;
                if (type(data.book_sets) == 'table' and data.book_sets[k] ~= nil) then
                    copy.book_sets = copy.book_sets or {};
                    copy.book_sets[n] = data.book_sets[k];
                end
            end
            renamed[k] = n;
        end
    end
    if (only == nil) then
        if (type(data.jobs) == 'table') then
            copy.jobs = {};
            for j, b in pairs(data.jobs) do
                if (renamed[b] ~= nil) then copy.jobs[j] = renamed[b]; end
            end
        end
        copy.default_book = renamed[data.default_book];
    end

    local ok1, e1 = storage.write_text(base .. '.txt', storage.export_text(copy, nil));
    local ok2, e2 = storage.write_text(base .. '.lua', storage.serialize(copy));
    if (not ok1 or not ok2) then
        err(('Export failed: %s'):fmt(tostring(e1 or e2)));
        return;
    end
    msg(('Exported %s to exports\\%s.txt and .lua'):fmt(only and ('book ' .. tostring(only)) or 'all books', base:match('[^\\/]+$')));
end

-- Other characters' macro files, for the editor's character list.
local function list_chars()
    local names, seen = {}, {};
    local ok, files = pcall(ashita.fs.get_directory, macro_dir(), '.*\\.lua$', false);
    if (ok and type(files) == 'table') then
        for _, f in pairs(files) do
            local n = tostring(f):match('([^\\/]+)%.lua$');
            if (n ~= nil and n:lower() ~= 'default' and not seen[n]) then
                seen[n] = true;
                names[#names + 1] = n;
            end
        end
    end
    if (xm.char ~= '' and not seen[xm.char]) then names[#names + 1] = xm.char; end
    table.sort(names, function (a, b) return a:lower() < b:lower(); end);
    return names;
end

local function load_char(name)
    local path = ('%s%s.lua'):fmt(macro_dir(), name);
    local chunk, e = loadfile(path);
    if (chunk == nil) then err(('Could not read %s: %s'):fmt(name, tostring(e))); return nil; end
    setfenv(chunk, {});
    local ok, result = pcall(chunk);
    if (not ok or type(result) ~= 'table') then err(('Error in %s.lua: %s'):fmt(name, tostring(result))); return nil; end
    result.books = result.books or {};
    storage.clean(result);
    return result;
end

local function save_char(name, data)
    local ok, e = storage.save(data, ('%s%s.lua'):fmt(macro_dir(), name));
    if (not ok) then err(('Could not save %s: %s'):fmt(name, tostring(e))); return; end
    pcall(sync_from, name, data);
end

-- "Keep all characters' macros the same" (settings.txt sync=1): after a
-- character's macros are saved, their books, sets, job links and extra row
-- are copied to every other character's file. Each character keeps its own
-- settings (chat delay, auto waits, reply, markers...).
local SYNC_KEYS = { 'books', 'book_order', 'book_sets', 'jobs', 'extra', 'extra_rows', 'game_books', 'default_book' };
-- "Keep all characters' settings the same" (syncsettings=1): the settings each
-- character keeps in its own macro file. The Settings-tab options (theme,
-- layout, positions, recast...) are in settings_<Name>.txt per character, and
-- in the shared settings.txt while this is on (see themes.lua).
local SETTINGS_KEYS = { 'line_delay', 'chat_delay', 'auto_wait', 'auto_waits', 'sets', 'controller', 'overlay',
                        'sc_markers', 'reply_last', 'skip_unavailable', 'tier_down' };
local syncing = false;

-- A separate copy of the macro parts of data (via the file format, so
-- nothing is shared between characters).
local function macro_copy(data)
    local chunk = loadstring(storage.serialize(data));
    if (chunk == nil) then return nil; end
    setfenv(chunk, {});
    local ok, t = pcall(chunk);
    return (ok and type(t) == 'table') and t or nil;
end

-- force: copy even when sync is off (turning it on copies once):
-- 'macros' or 'settings' (or true for macros) says which part.
sync_from = function (src_name, src_data, force)
    if (force == true) then force = 'macros'; end
    local do_macros   = themes.sync or force == 'macros';
    local do_settings = themes.sync_settings or force == 'settings';
    if ((not do_macros and not do_settings) or syncing or src_name == nil or src_name == '') then return 0; end
    syncing = true;
    local n = 0;
    local ok, e = pcall(function ()
        for _, name in ipairs(list_chars()) do
            if (name:lower() ~= src_name:lower()) then
                local copy = macro_copy(src_data);
                local live = (name == xm.char);
                local target = live and xm.data or load_char(name);
                if (copy ~= nil and target ~= nil) then
                    if (force and not live) then
                        -- First copy: keep their old file as <name>.presync.bak.
                        pcall(storage.save, target, ('%s%s.presync.bak'):fmt(macro_dir(), name));
                    elseif (force and live) then
                        pcall(storage.save, target, ('%s%s.presync.bak'):fmt(macro_dir(), name));
                    end
                    if (do_macros) then
                        for _, k in ipairs(SYNC_KEYS) do target[k] = copy[k]; end
                    end
                    if (do_settings) then
                        for _, k in ipairs(SETTINGS_KEYS) do target[k] = copy[k]; end
                    end
                    target.books = target.books or {};
                    local okw = storage.save(target, ('%s%s.lua'):fmt(macro_dir(), name));
                    if (okw) then n = n + 1; end
                    if (live) then
                        if (xm.book == nil or target.books[xm.book] == nil) then
                            xm.book = storage.book_list(target)[1];
                            xm.set = 1;
                        end
                    end
                    pcall(editor.synced, name, live and nil or target);
                end
            end
        end
    end);
    syncing = false;
    if (not ok) then err('Sync: ' .. tostring(e)); end
    return n;
end

-- Turns sync on: copies `from`'s macros to everyone else first.
local function sync_on(from, data)
    themes.sync = true;
    themes.save();
    local n = sync_from(from, data, true);
    msg(('Sync is on. Copied %s\'s macros to %d other character(s); their old files are saved as <name>.presync.bak.'):fmt(from, n));
end

local function sync_off()
    themes.sync = false;
    themes.save();
    msg('Sync is off. Each character keeps its own macros from now on.');
end

-- Same for the per-character settings (chat delay, auto waits, Ctrl+R reply,
-- skillchain markers, skipping unusable lines, controller...).
local function sync_settings_on(from, data)
    -- The Settings-tab options: `from`'s become the shared ones in settings.txt.
    if (from ~= themes.char and from ~= nil and from ~= '') then
        local was = themes.char;
        themes.set_char(from);
        themes.sync_settings = true;
        themes.save();
        themes.char = was;
    else
        themes.sync_settings = true;
        themes.save();
    end
    local n = sync_from(from, data, 'settings');
    msg(('Settings sync is on. Copied %s\'s settings to %d other character(s); their old files are saved as <name>.presync.bak.'):fmt(from, n));
end

local function sync_settings_off()
    -- Every character starts from the shared settings, then changes on its own.
    themes.sync_settings = false;
    for _, name in ipairs(list_chars()) do themes.save_for(name); end
    themes.save();
    msg('Settings sync is off. Each character keeps its own settings from now on.');
end

-- Shared macro files: everything in the exports folder ending in .lua
-- (your own exports, or files other people sent you), newest first.
local function list_exports()
    local dir = ('%s\\exports\\'):fmt(addon.path);
    ashita.fs.create_dir(dir);
    local out = {};
    local ok, files = pcall(ashita.fs.get_directory, dir, '.*\\.lua$', false);
    if (ok and type(files) == 'table') then
        for _, f in pairs(files) do
            local n = tostring(f):match('([^\\/]+%.lua)$');
            if (n ~= nil) then out[#out + 1] = n; end
        end
    end
    -- Names end in _YYYYMMDD_HHMMSS, so newest first is reverse order of that.
    table.sort(out, function (a, b)
        local da = a:match('(%d+_%d+)%.lua$') or '';
        local db = b:match('(%d+_%d+)%.lua$') or '';
        if (da ~= db) then return da > db; end
        return a:lower() < b:lower();
    end);
    return out;
end

local function load_export(name)
    local path = ('%s\\exports\\%s'):fmt(addon.path, name);
    local chunk, e = loadfile(path);
    if (chunk == nil) then err(('Could not read %s: %s'):fmt(name, tostring(e))); return nil; end
    setfenv(chunk, {});   -- a shared file can't run any code, only hold data
    local ok, result = pcall(chunk);
    if (not ok or type(result) ~= 'table' or type(result.books) ~= 'table') then
        err(('%s is not an xmacro export file.'):fmt(name));
        return nil;
    end
    storage.clean(result);
    return result;
end

-- Deletes an export: the picked .lua and the .txt made with it.
-- With no name, deletes every .lua and .txt file in the exports folder.
local function delete_export(name)
    local dir = ('%s\\exports\\'):fmt(addon.path);
    local targets = {};
    if (name ~= nil) then
        if (name:find('[\\/]') or name:find('%.%.') or not name:match('%.lua$')) then
            err('Not an export file: ' .. tostring(name));
            return 0;
        end
        targets[#targets + 1] = name;
        local txt = name:gsub('%.lua$', '.txt');
        if (ashita.fs.exists(dir .. txt)) then targets[#targets + 1] = txt; end
    else
        for _, pat in ipairs({ '.*\\.lua$', '.*\\.txt$' }) do
            local ok, files = pcall(ashita.fs.get_directory, dir, pat, false);
            if (ok and type(files) == 'table') then
                for _, f in pairs(files) do
                    local n = tostring(f):match('([^\\/]+)$');
                    if (n ~= nil) then targets[#targets + 1] = n; end
                end
            end
        end
    end
    local gone, failed = 0, 0;
    for _, n in ipairs(targets) do
        if (os.remove(dir .. n)) then gone = gone + 1; else failed = failed + 1; end
    end
    if (failed > 0) then
        err(('Deleted %d file(s), %d could not be deleted.'):fmt(gone, failed));
    elseif (gone == 0) then
        msg('No export files to delete.');
    else
        msg(('Deleted %d export file(s).'):fmt(gone));
    end
    return gone;
end

editor.init({
    list_exports = list_exports,
    load_export  = load_export,
    delete_export = delete_export,
    char_name    = function () return xm.char; end,
    list_chars   = list_chars,
    sync_on      = sync_on,
    sync_off     = sync_off,
    sync_settings_on  = sync_settings_on,
    sync_settings_off = sync_settings_off,
    load_char    = load_char,
    save_char    = save_char,
    book_list_of = function (d) return storage.book_list(d); end,
    xm         = xm,
    normalize  = storage.normalize,
    save       = save_macros,
    save_state = function () save_state(); end,
    msg        = msg,
    err        = err,
    max_sets   = max_sets,
    book_list  = function () return storage.book_list(xm.data); end,
    run_lines  = run_lines,
    sc_test    = function () xm.sc_test_until = os.clock() + 10; end,
    import     = import_game_macros,
    import_xiui = import_xiui,
    export     = export_macros,
    job_abbr   = function () return job_abbr(xm.job); end,
    themes     = themes,
    at         = at,
    share_copy = function (kind) share_copy(kind); end,
    share_send = function (kind, to) share_send(kind, to); end,
    share_paste = function () share_paste(); end,
    share_pending = function () return share_pending; end,
    share_accept = function () share_accept(); end,
    share_decline = function () share_pending = nil; end,
    share_busy = function () return share_out; end,
});

----------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------

ashita.events.register('load', 'xmacro_load', function ()
    ashita.fs.create_dir(macro_dir());
    themes.load();
    at.load();
end);

-- Hide your own share tells (">>Name : [xm ...]") from the chat log.
ashita.events.register('text_in', 'xmacro_text_in', function (e)
    local m = e.message_modified or e.message;
    if (type(m) == 'string' and m:find('%[xm %w+ %d+/%d+%] ')) then e.blocked = true; return; end
    if (type(m) == 'string' and hush(m)) then e.blocked = true; end
end);

-- Weapon skills and skillchains, for the bar's markers.
ashita.events.register('packet_in', 'xmacro_packet_in', function (e)
    if (e.id == 0x028) then pcall(sc.on_action, e.data_raw);
    elseif (e.id == 0x076) then pcall(usable.on_party_buffs, e.data);   -- party members' status effects
    elseif (e.id == 0x017) then
        local ok, piece = pcall(share_on_tell, e.data);
        if (ok and piece) then e.blocked = true; return; end   -- share pieces stay out of the chat log
        pcall(on_tell, e.data);
    end
end);

ashita.events.register('unload', 'xmacro_unload', function ()
    pcall(editor.flush);
    save_state();
end);

ashita.events.register('d3d_present', 'xmacro_present', function ()
    usable.tier_down = not (xm.data ~= nil and xm.data.tier_down == false);
    pcall(focus_tick);
    poll_player();
    process_queue();
    pad_repeat_tick();
    reply_tick();
    pcall(share_tick);
    -- Nothing is shown at the character select screen.
    if (not logged_in()) then
        close_palette();
        return;
    end
    draw_overlay();
    draw_extra();
    do
        -- Say once if the notice can't draw, so it doesn't just stay hidden.
        local ok, nerr = pcall(draw_sc_notice);
        if (not ok and not xm.sc_err) then xm.sc_err = true; msg('Skillchain notice error: ' .. tostring(nerr)); end
    end
    cursor_tick();
    themes.push();
    local ok, e = pcall(editor.draw);
    themes.pop();
    -- Report an editor error once, not every frame.
    if (not ok and tostring(e) ~= xm.last_editor_err) then
        xm.last_editor_err = tostring(e);
        err('Editor error: ' .. tostring(e));
    end
end);

ashita.events.register('command', 'xmacro_command', function (e)
    local args = e.command:args();
    if (#args == 0 or not args[1]:any('/xm', '/xmacro')) then
        return;
    end
    e.blocked = true;

    local sub = (args[2] or ''):lower();

    if (sub == '' or sub == 'edit' or sub == 'editor') then
        editor.toggle();
        return;
    end

    -- /xm at <phrase>: type "/xm at ", then pick a phrase with the game's
    -- Tab auto-translate and press Enter. xmacro learns it, so you can type
    -- it in the editor as {Phrase}.
    if (sub == 'at') then
        local rest = e.command:match('^%S+%s+%S+%s*(.*)$') or '';
        local found = at.learn_all(rest);
        at.save();
        if (#found == 0) then
            msg(('Type /xm at, then press Tab to pick an auto-translate phrase, then Enter. Known phrases: %d.'):fmt(at.count()));
            return;
        end
        for _, n in ipairs(found) do
            msg(('Learned {%s}. Type {%s} in a macro to use it.'):fmt(n, n));
        end
        return;
    end

    -- /xm play "<book>" <set> <ctrl|alt> <slot>   run one macro from any book
    -- (handy for other addons' buttons, like XIUI hotbar macros).
    if (sub == 'play') then
        local rest = e.command:match('^%S+%s+%S+%s*(.*)$') or '';
        local book, set, row, slot = rest:match('^"([^"]+)"%s+(%d+)%s+(%a+)%s+(%d+)%s*$');
        if (book == nil) then book, set, row, slot = rest:match('^(%S+)%s+(%d+)%s+(%a+)%s+(%d+)%s*$'); end
        local sets = book and xm.data and xm.data.books and xm.data.books[book];
        local m = sets and sets[tonumber(set)] and sets[tonumber(set)][row:lower()] and sets[tonumber(set)][row:lower()][tonumber(slot)];
        if (m == nil) then err('Usage: /xm play "<book>" <set> <ctrl|alt> <slot> (no macro there).'); return; end
        run_lines(m.name, m.lines);
        xm.running = ('%s %s %s %s (%s)'):fmt(book, set, row, slot, tostring(m.name));
        return;
    end

    -- /xm xiui [profile] | /xm xiui list   import XIUI's hotbar / crossbar macros
    if (sub == 'xiui') then
        local p = args[3] and table.concat(args, ' ', 3):gsub('^"(.*)"$', '%1') or nil;
        if (p ~= nil and p:lower() == 'list') then
            local names = xiui.profiles();
            msg(#names > 0 and ('XIUI profiles: ' .. table.concat(names, ', ')) or 'No XIUI profiles found.');
            return;
        end
        import_xiui(p);
        return;
    end

    if (sub == 'import') then
        -- "replace" is still accepted (old habit) but always applies.
        if (args[3] ~= nil and args[3]:lower() == 'replace') then table.remove(args, 3); end
        local dir = args[3] and table.concat(args, ' ', 3) or nil;
        if (dir ~= nil and not dir:find('[\\/]')) then
            -- A bare folder name from the list: look it up.
            local _, all = storage.find_char_dir(nil);
            for _, c in ipairs(all) do
                if (c.name:lower() == dir:lower()) then dir = c.path; end
            end
        end
        import_game_macros(dir);
        return;
    end

    if (sub == 'delexport' or sub == 'deleteexport') then
        local name = args[3] and table.concat(args, ' ', 3) or nil;
        if (name == nil) then
            err('Usage: /xm delexport <file.lua>   or   /xm delexport all');
        elseif (name:lower() == 'all') then
            delete_export(nil);
        else
            if (not name:match('%.lua$')) then name = name .. '.lua'; end
            delete_export(name);
        end
        return;
    end

    if (sub == 'export') then
        local name = args[3] and table.concat(args, ' ', 3) or nil;
        export_macros(name and find_book(name) or nil);
        return;
    end

    if (sub == 'status') then
        if (xm.data == nil) then err('No macro file loaded.'); return; end
        msg(('Book %s, set %d (%s)'):fmt(tostring(xm.book), xm.set, tostring(xm.file and xm.file:match('[^\\/]+$'))));
        return;
    end

    if (sub == 'run' and #args >= 4) then
        local row  = args[3]:lower();
        local slot = tonumber(args[4]);
        if ((row == 'ctrl' or row == 'alt' or row == 'extra') and slot ~= nil) then
            -- /xm run extra <slot> [extra row]
            local xr = tonumber(args[5]);
            if (row == 'extra' and xr ~= nil and xr >= 1 and xr <= 4) then xm.xrow = xr; end
            run_macro(row, slot);
        end
        return;
    end

    if (sub == 'book' and #args >= 3) then
        book_command({ unpack(args, 3) }, false);
        return;
    end

    -- /xm set 3          set 3 of the current book
    -- /xm set WHM        the WHM book, set 1
    -- /xm set WHM 3      the WHM book, set 3
    if (sub == 'set' and #args >= 3) then
        set_command({ unpack(args, 3) }, false);
        return;
    end

    -- /xm pick "Macro name" | /xm pick ctrl|alt 1-10 [open]
    if (sub == 'pick' and #args >= 3) then
        pick_command(table.concat({ unpack(args, 3) }, ' '), false);
        return;
    end

    if (sub == 'next' or sub == 'prev') then
        local n = xm.set + ((sub == 'next') and 1 or -1);
        if (n > max_sets()) then n = 1; end
        if (n < 1) then n = max_sets(); end
        xm.set = n;
        save_state();
        msg(('Book %s, set %d'):fmt(tostring(xm.book), n));
        return;
    end

    if (sub == 'stop') then stop_macro(false); return; end
    if (sub == 'syncsettings') then
        local v = (args[3] or ''):lower();
        if (v == 'on') then
            if (xm.char == '' or xm.data == nil) then err('Log in first.'); return; end
            save_macros();
            sync_settings_on(xm.char, xm.data);
        elseif (v == 'off') then
            sync_settings_off();
        else
            msg(('Settings sync is %s. /xm syncsettings on copies your settings (chat delay, auto waits, reply, markers...) to every other character and keeps them the same; /xm syncsettings off stops it.')
                :fmt(themes.sync_settings and 'on' or 'off'));
        end
        return;
    end

    if (sub == 'sync') then
        local v = (args[3] or ''):lower();
        if (v == 'on') then
            if (xm.char == '' or xm.data == nil) then err('Log in first.'); return; end
            save_macros();
            sync_on(xm.char, xm.data);
        elseif (v == 'off') then
            sync_off();
        else
            msg(('Sync is %s. /xm sync on copies your macros to every other character and keeps them the same; /xm sync off stops it.'):fmt(themes.sync and 'on' or 'off'));
        end
        return;
    end
    if (sub == 'use') then
        -- Typed by hand: run it on its own, like an extra-row macro.
        local line = e.command:gsub('^%s+', '');
        xm.side['use'] = { queue = build_queue({ line }), next_time = 0, running = 'use' };
        return;
    end
    if (sub == 'reload') then pcall(editor.flush); load_macros(false); editor.refresh(); return; end
    if (sub == 'on') then xm.enabled = true; msg('xmacro is handling Ctrl/Alt + 1-0.'); return; end
    if (sub == 'off') then xm.enabled = false; close_palette(); stop_macro(true); xm.side = {}; msg('xmacro is off; the game macros work again.'); return; end

    if (sub == 'palette') then
        xm.hide_palette = not xm.hide_palette;
        save_state();
        msg('Game macro popup ' .. (xm.hide_palette and 'hidden' or 'shown'));
        return;
    end

    -- /xm theme          list the themes
    -- /xm theme Ocean    switch theme
    if (sub == 'theme' or sub == 'themes') then
        if (args[3] == nil) then
            msg(('Theme: %s.  Themes: %s'):fmt(themes.current, table.concat(themes.names, ', ')));
            return;
        end
        local n = themes.set(table.concat(args, ' ', 3));
        if (n == nil) then err('No theme called ' .. table.concat(args, ' ', 3) .. '. Themes: ' .. table.concat(themes.names, ', ')); return; end
        msg('Theme: ' .. n);
        return;
    end

    -- /xm autowait              show the automatic waits
    -- /xm autowait on|off       turn them on or off
    -- /xm autowait item 2.5     change one (item, ja, pet, ws)
    if (sub == 'autowait' or sub == 'autowaits') then
        local a3 = args[3] and args[3]:lower() or nil;
        if (xm.data == nil) then err('No macro file loaded.'); return; end
        if (a3 == 'on' or a3 == 'off') then
            if (a3 == 'on') then xm.data.auto_wait = nil; else xm.data.auto_wait = false; end
            save_macros();
        elseif (a3 ~= nil and AUTO_WAIT_DEFAULTS[a3] ~= nil) then
            local n = tonumber(args[4]);
            if (n == nil or n < 0 or n > 10) then err('Use /xm autowait ' .. a3 .. ' <0-10>'); return; end
            xm.data.auto_waits = xm.data.auto_waits or {};
            xm.data.auto_waits[a3] = n;
            save_macros();
        elseif (a3 ~= nil) then
            err('Use /xm autowait on, off, or item/ja/pet/ws/equip <seconds>.');
            return;
        end
        msg(('Automatic waits %s: after /item %.1fs, /ja %.1fs, /pet %.1fs, /ws %.1fs, /equip %.1fs.'):fmt(
            (xm.data.auto_wait == false) and 'OFF' or 'on',
            auto_wait_for('item', true), auto_wait_for('ja', true), auto_wait_for('pet', true), auto_wait_for('ws', true), auto_wait_for('equip', true)));
        return;
    end

    -- /xm reply [on|off]   Ctrl+R starts at the last person who sent a tell
    -- /xm share macro|set|book [player]   /xm share stop
    if (sub == 'share') then
        local kind = (args[3] or 'macro'):lower();
        if (kind == 'stop') then
            if (share_out ~= nil) then msg(('Stopped sending to %s.'):fmt(share_out.to)); end
            share_out = nil;
            return;
        end
        if (kind ~= 'macro' and kind ~= 'set' and kind ~= 'book') then
            err('Usage: /xm share macro|set|book [player]');
            return;
        end
        if (args[4] ~= nil) then share_send(kind, args[4]); else share_copy(kind); end
        return;
    end
    if (sub == 'accept') then share_accept(); return; end
    if (sub == 'decline') then
        if (share_pending ~= nil) then msg(('Declined the macros from %s.'):fmt(share_pending.from)); end
        share_pending = nil;
        return;
    end
    if (sub == 'paste') then share_paste(args[3]); return; end

    -- /xm charges ["Move"]   show what xmacro sees for Ready's charges
    if (sub == 'charges') then
        local name = table.concat(args, ' ', 3):gsub('"', '');
        local ok, d = pcall(usable.ready_debug, name);
        if (not ok) then err(tostring(d)); return; end
        msg(('Ready: timer %d (%.1fs), modifier %s (used %d), charges left %d%s'):fmt(
            d.timer, d.timer / 60, tostring(d.raw_mod), d.mod, d.left,
            d.cost and (', %s needs %d (game data says %s)'):fmt(name, d.cost, tostring(d.data_cost)) or ''));
        return;
    end

    -- /xm skip [on|off]   leave out lines whose spell, ability or item isn't available
    if (sub == 'skip') then
        if (xm.data == nil) then return; end
        local v = (args[3] or ''):lower();
        if (v == 'on' or v == 'off') then
            if (v == 'on') then xm.data.skip_unavailable = nil; else xm.data.skip_unavailable = false; end
            save_macros();
        end
        msg(('Leaving out lines that can\'t be used right now: %s.'):fmt((xm.data.skip_unavailable == false) and 'OFF' or 'on'));
        return;
    end

    -- /xm tiers on|off: a spell you can't cast drops to the next tier down.
    if (sub == 'tiers') then
        if (xm.data == nil) then return; end
        local v = (args[3] or ''):lower();
        if (v == 'on' or v == 'off') then
            if (v == 'on') then xm.data.tier_down = nil; else xm.data.tier_down = false; end
            save_macros();
        end
        msg(('Next spell tier down when a spell can\'t be cast (Cure IV > III > II > Cure): %s.'):fmt((xm.data.tier_down == false) and 'OFF' or 'on'));
        return;
    end

    if (sub == 'reply') then
        if (xm.data == nil) then return; end
        local v = (args[3] or ''):lower();
        if (v == 'on' or v == 'off') then
            xm.data.reply_last = (v == 'on');
            save_macros();
        end
        msg(('Ctrl+R starts at the last tell sender: %s.'):fmt((xm.data.reply_last == false) and 'OFF (game default)' or 'on'));
        return;
    end

    -- /xm markers [on|off]   skillchain / magic burst dots on the bar
    if (sub == 'markers') then
        if (xm.data == nil) then return; end
        local v = args[3] and args[3]:lower() or nil;
        if (v == 'on' or v == 'off') then
            xm.data.sc_markers = (v == 'on');
            save_macros();
        end
        msg(('Skillchain / magic burst markers are %s.'):fmt((xm.data.sc_markers == false) and 'OFF' or 'on'));
        return;
    end

    -- /xm scnotice [on|off]   the small skillchain line
    -- /xm scnotice size 1-3   its text size   |   /xm scnotice test   show a sample for 10s
    if (sub == 'scnotice') then
        local v = args[3] and args[3]:lower() or nil;
        if (v == 'on' or v == 'off') then
            themes.sc_notice = (v == 'on');
            themes.save();
        elseif (v == 'size' and tonumber(args[4] or '') ~= nil) then
            themes.sc_scale = math.max(1, math.min(3, tonumber(args[4])));
            themes.save();
            msg(('Skillchain notice size %.1f.'):fmt(themes.sc_scale));
            return;
        elseif (v == 'test') then
            xm.sc_test_until = os.clock() + 10;
            if (not themes.sc_notice) then msg('Skillchain notice is OFF; turn it on with /xm scnotice on.'); end
            return;
        end
        msg(('Skillchain notice is %s.'):fmt(themes.sc_notice and 'on' or 'OFF'));
        return;
    end

    -- /xm recast [on|off] | pos tl|tr|bl|br|c | size 1-3   recast countdown circles
    if (sub == 'recast') then
        local v = args[3] and args[3]:lower() or nil;
        local w = args[4] and args[4]:lower() or nil;
        if (v == 'on' or v == 'off') then
            themes.recast = (v == 'on');
        elseif (v == 'pos' and w ~= nil and themes.RECAST_POS_NAMES[w] ~= nil) then
            themes.recast_pos = w;
        elseif (v == 'size' and tonumber(w or '') ~= nil and tonumber(w) >= 1 and tonumber(w) <= 3) then
            themes.recast_size = math.floor(tonumber(w));
        elseif (v ~= nil) then
            err('Use /xm recast on|off, /xm recast pos tl|tr|bl|br|c, or /xm recast size 1-3.');
            return;
        end
        if (v ~= nil) then themes.save(); end
        msg(('Recast countdown is %s (%s, size %d).'):fmt(themes.recast and 'on' or 'OFF',
            themes.RECAST_POS_NAMES[themes.recast_pos] or themes.recast_pos, themes.recast_size));
        return;
    end

    -- /xm chatdelay 1.5   seconds between chat lines in a macro
    if (sub == 'chatdelay') then
        local n = tonumber(args[3]);
        if (n == nil or n < 0 or n > 10) then
            msg(('Chat delay is %.1f seconds. Use /xm chatdelay <0-10> to change it.'):fmt(chat_delay()));
            return;
        end
        if (xm.data ~= nil) then
            xm.data.chat_delay = n;
            save_macros();
        end
        msg(('Chat lines in a macro are now sent %.1f seconds apart.'):fmt(n));
        return;
    end

    if (sub == 'overlay') then
        xm.overlay[1] = not xm.overlay[1];
        msg('Overlay ' .. (xm.overlay[1] and 'on' or 'off'));
        return;
    end

    if (sub == 'list') then
        for _, row in ipairs({ 'ctrl', 'alt' }) do
            for i = 1, 10 do
                local m = get_macro(row, i);
                if (m ~= nil) then
                    msg(('%s+%s  %s  (%d lines)'):fmt(row, KEYS[i], m.name, #m.lines));
                end
            end
        end
        return;
    end

    msg('Commands: /xmacro (editor) | /xm [status | import | book <name> | set <n> | next | prev | stop | reload | list | overlay | palette | scnotice | on | off]');
end);
