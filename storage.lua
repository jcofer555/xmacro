--[[
* xmacro - saving macro files and importing the game's own macros.
--]]

local storage = {};

----------------------------------------------------------------------------
-- Saving
----------------------------------------------------------------------------

local function sorted_keys(t)
    local keys = {};
    for k, _ in pairs(t) do keys[#keys + 1] = k; end
    table.sort(keys, function (a, b)
        if (type(a) == type(b)) then return a < b; end
        return type(a) == 'number';
    end);
    return keys;
end

-- Books in their saved order (book_order), then any others by name.
-- Also tidies data.book_order so it always matches the books that exist.
function storage.book_list(data)
    local out, seen = {}, {};
    for _, k in ipairs(data.book_order or {}) do
        if (data.books[k] ~= nil and not seen[k]) then
            out[#out + 1] = k;
            seen[k] = true;
        end
    end
    local rest = {};
    for k, _ in pairs(data.books) do
        if (not seen[k]) then rest[#rest + 1] = k; end
    end
    table.sort(rest, function (a, b) return tostring(a):lower() < tostring(b):lower(); end);
    for _, k in ipairs(rest) do out[#out + 1] = k; end
    data.book_order = out;
    return out;
end

local function key_str(k)
    if (type(k) == 'number') then return ('[%d]'):format(k); end
    if (type(k) == 'string' and k:match('^[%a_][%w_]*$')) then return k; end
    return ('[%q]'):format(tostring(k));
end

local function val_str(v)
    if (type(v) == 'string') then return ('%q'):format(v); end
    return tostring(v);
end

local function zcut(s)
    if (type(s) ~= 'string') then return ''; end
    for i = 1, #s do
        if (s:byte(i) == 0) then return s:sub(1, i - 1); end
    end
    return s;
end

-- Turns a macro entry (string, list of lines, or {name, lines}) into {name, lines}.
-- Anything after a zero byte is dropped (left over from the game's fixed-size fields).
function storage.normalize(m)
    if (m == nil) then return nil; end
    if (type(m) == 'string') then m = { lines = { m } }; end
    if (type(m) == 'table') then
        local lines = m.lines or m;
        local out = {};
        for _, l in ipairs(lines) do
            l = zcut(l);
            if (l ~= '') then out[#out + 1] = l; end
        end
        local c = m.color;
        if (type(c) == 'table' and tonumber(c[1]) and tonumber(c[2]) and tonumber(c[3])) then
            c = { tonumber(c[1]), tonumber(c[2]), tonumber(c[3]) };
        else
            c = nil;
        end
        return { name = zcut(m.name or ''), lines = out, color = c, best = (m.best == true) or nil };
    end
    return nil;
end

-- Cleans every macro in the data. Returns how many entries were fixed or removed.
function storage.clean(data)
    local fixed = 0;
    for _, book in pairs(data.books or {}) do
        if (type(book) == 'table') then
            for sk, set in pairs(book) do
                if (type(set) == 'table') then
                    for _, row in ipairs({ 'ctrl', 'alt' }) do
                        if (type(set[row]) == 'table') then
                            for slot, m in pairs(set[row]) do
                                local n = storage.normalize(m);
                                if (n == nil or (n.name == '' and #n.lines == 0)) then
                                    set[row][slot] = nil;
                                    fixed = fixed + 1;
                                else
                                    local before = type(m) == 'table' and m.lines and #m.lines or -1;
                                    if (type(m) ~= 'table' or m.name ~= n.name or before ~= #n.lines) then fixed = fixed + 1; end
                                    set[row][slot] = n;
                                end
                            end
                            if (next(set[row]) == nil) then set[row] = nil; end
                        end
                    end
                    if (next(set) == nil) then book[sk] = nil; end
                end
            end
        end
    end
    return fixed;
end

-- Extra row r (1 = data.extra, 2+ = data.extra_rows[r]). With create,
-- an empty table is made when it doesn't exist yet.
function storage.extra_row(data, r, create)
    if (data == nil) then return nil; end
    r = tonumber(r) or 1;
    if (r <= 1) then
        if (type(data.extra) ~= 'table') then
            if (not create) then return nil; end
            data.extra = {};
        end
        return data.extra;
    end
    if (type(data.extra_rows) ~= 'table') then
        if (not create) then return nil; end
        data.extra_rows = {};
    end
    if (type(data.extra_rows[r]) ~= 'table') then
        if (not create) then return nil; end
        data.extra_rows[r] = {};
    end
    return data.extra_rows[r];
end

function storage.serialize(data)
    local o = {};
    local function w(s) o[#o + 1] = s; end

    w('-- xmacro macro file. Saved by the in-game editor (/xmacro).\n');
    w('-- You can still edit it by hand; type /xm reload after saving.\n');
    w('return {\n');
    for _, k in ipairs({ 'default_book', 'line_delay', 'chat_delay', 'auto_wait', 'sets', 'controller', 'overlay', 'sc_markers', 'reply_last', 'skip_unavailable', 'tier_down' }) do
        if (data[k] ~= nil) then
            w(('    %s = %s,\n'):format(k, val_str(data[k])));
        end
    end
    -- Books that were copied from the game's own macros.
    if (data.game_books ~= nil) then
        w('    game_books = {\n');
        for _, k in ipairs(sorted_keys(data.game_books)) do
            if (data.game_books[k] and data.books and data.books[k] ~= nil) then
                w(('        [%s] = true,\n'):format(val_str(k)));
            end
        end
        w('    },\n');
    end
    -- Your own automatic wait times (seconds after /item, /ja, /pet, /ws).
    if (type(data.auto_waits) == 'table' and next(data.auto_waits) ~= nil) then
        w('    auto_waits = {\n');
        for _, k in ipairs(sorted_keys(data.auto_waits)) do
            w(('        %s = %s,\n'):format(key_str(k), val_str(data.auto_waits[k])));
        end
        w('    },\n');
    end
    if (data.jobs ~= nil and next(data.jobs) ~= nil) then
        w('    jobs = {\n');
        for _, j in ipairs(sorted_keys(data.jobs)) do
            w(('        %s = %s,\n'):format(key_str(j), val_str(data.jobs[j])));
        end
        w('    },\n');
    end
    -- The extra rows (same in every book and set). Row 1 is "extra",
    -- rows 2 and up are in "extra_rows".
    local function write_row(t, indent)
        for _, slot in ipairs(sorted_keys(t)) do
            local m = storage.normalize(t[slot]);
            if (m ~= nil and type(slot) == 'number') then
                local col = m.color and (' color = { %.3f, %.3f, %.3f },'):format(m.color[1], m.color[2], m.color[3]) or '';
                if (m.best) then col = col .. ' best = true,'; end
                w(('%s[%d] = { name = %q,%s lines = {\n'):format(indent, slot, m.name, col));
                for _, l in ipairs(m.lines) do
                    w(('%s    %q,\n'):format(indent, l));
                end
                w(indent .. '}},\n');
            end
        end
    end
    if (type(data.extra) == 'table' and next(data.extra) ~= nil) then
        w('    extra = {\n');
        write_row(data.extra, '        ');
        w('    },\n');
    end
    if (type(data.extra_rows) == 'table') then
        local any = false;
        for r, t in pairs(data.extra_rows) do
            if (type(r) == 'number' and r >= 2 and type(t) == 'table' and next(t) ~= nil) then any = true; end
        end
        if (any) then
            w('    extra_rows = {\n');
            for _, r in ipairs(sorted_keys(data.extra_rows)) do
                local t = data.extra_rows[r];
                if (type(r) == 'number' and r >= 2 and type(t) == 'table' and next(t) ~= nil) then
                    w(('        [%d] = {\n'):format(r));
                    write_row(t, '            ');
                    w('        },\n');
                end
            end
            w('    },\n');
        end
    end
    data.books = data.books or {};
    -- Books with their own number of sets (else "sets" above, else 10).
    if (type(data.book_sets) == 'table') then
        local any = false;
        for k, n in pairs(data.book_sets) do
            if (data.books[k] ~= nil and tonumber(n) ~= nil) then any = true; end
        end
        if (any) then
            w('    book_sets = {\n');
            for _, k in ipairs(sorted_keys(data.book_sets)) do
                local n = tonumber(data.book_sets[k]);
                if (data.books[k] ~= nil and n ~= nil and n >= 1) then
                    w(('        [%s] = %d,\n'):format(val_str(k), math.floor(n)));
                end
            end
            w('    },\n');
        end
    end
    local order = storage.book_list(data);
    w('    book_order = {');
    for i, bk in ipairs(order) do
        w((i > 1 and ', ' or '') .. val_str(bk));
    end
    w('},\n');
    w('    books = {\n');
    for _, bk in ipairs(order) do
        local book = data.books[bk];
        w(('        %s = {\n'):format(key_str(bk)));
        for _, sk in ipairs(sorted_keys(book)) do
            local set = book[sk];
            if (type(set) == 'table') then
                w(('            [%s] = {\n'):format(tostring(sk)));
                for _, row in ipairs({ 'ctrl', 'alt' }) do
                    if (type(set[row]) == 'table' and next(set[row]) ~= nil) then
                        w(('                %s = {\n'):format(row));
                        for _, slot in ipairs(sorted_keys(set[row])) do
                            local m = storage.normalize(set[row][slot]);
                            if (m ~= nil) then
                                local col = m.color and (' color = { %.3f, %.3f, %.3f },'):format(m.color[1], m.color[2], m.color[3]) or '';
                                if (m.best) then col = col .. ' best = true,'; end
                                w(('                    [%d] = { name = %q,%s lines = {\n'):format(slot, m.name, col));
                                for _, l in ipairs(m.lines) do
                                    w(('                        %q,\n'):format(l));
                                end
                                w('                    }},\n');
                            end
                        end
                        w('                },\n');
                    end
                end
                w('            },\n');
            end
        end
        w('        },\n');
    end
    w('    },\n');
    w('}\n');
    return table.concat(o);
end

-- Older versions imported game books next to a same-named book as
-- "WHM (game)" or "WHM (game 2)". This keeps one book per name: a copy is
-- removed when "WHM" exists, otherwise it is renamed to "WHM".
-- Returns how many books were removed or renamed.
function storage.merge_game_copies(data)
    if (type(data) ~= 'table' or type(data.books) ~= 'table') then return 0; end
    local order = storage.book_list(data);
    local changed = 0;
    local rename = {};
    for _, k in ipairs(order) do
        if (type(k) == 'string') then
            local base = k:match('^(.-) %(game%)$') or k:match('^(.-) %(game %d+%)$');
            if (base ~= nil and base ~= '') then
                if (data.books[base] ~= nil) then
                    data.books[k] = nil;
                    rename[k] = base;
                else
                    data.books[base] = data.books[k];
                    data.books[k] = nil;
                    rename[k] = base;
                end
                changed = changed + 1;
            end
        end
    end
    if (changed == 0) then return 0; end
    local new_order, seen = {}, {};
    for _, k in ipairs(order) do
        local n = rename[k] or k;
        if (not seen[n] and data.books[n] ~= nil) then
            new_order[#new_order + 1] = n;
            seen[n] = true;
        end
    end
    data.book_order = new_order;
    for j, b in pairs(data.jobs or {}) do
        if (rename[b] ~= nil) then data.jobs[j] = rename[b]; end
    end
    if (rename[data.default_book] ~= nil) then data.default_book = rename[data.default_book]; end
    if (type(data.game_books) == 'table') then
        for k in pairs(rename) do data.game_books[k] = nil; end
    end
    return changed;
end

-- A readable text version of some books (all when only is nil).
-- skip: optional table of book names to leave out.
function storage.export_text(data, only, skip)
    local o = {};
    local function w(x) o[#o + 1] = x; end
    w('xmacro export - ' .. os.date('%Y-%m-%d %H:%M') .. '\n');
    for _, bk in ipairs(storage.book_list(data)) do
        if ((only == nil or bk == only) and not (skip ~= nil and skip[bk])) then
            local book = data.books[bk];
            w(('\n==================== Book: %s ====================\n'):format(tostring(bk)));
            for set_no = 1, 10 do
                local set = book[set_no];
                if (type(set) == 'table') then
                    for _, row in ipairs({ 'ctrl', 'alt' }) do
                        if (type(set[row]) == 'table') then
                            for slot = 1, 10 do
                                local m = storage.normalize(set[row][slot]);
                                if (m ~= nil and (m.name ~= '' or #m.lines > 0)) then
                                    w(('\n[Set %d] %s%d  %s\n'):format(set_no, row == 'ctrl' and 'Ctrl' or 'Alt', slot % 10, m.name));
                                    for _, l in ipairs(m.lines) do w('    ' .. l .. '\n'); end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return table.concat(o);
end

-- Writes text to a file. Returns true or false, error.
function storage.write_text(path, text)
    local f, e = io.open(path, 'wb');
    if (f == nil) then return false, e; end
    f:write(text);
    f:close();
    return true;
end

-- Writes the data to path. Keeps a one-time .bak of a hand-written file.
function storage.save(data, path)
    if (ashita.fs.exists(path) and not ashita.fs.exists(path .. '.bak')) then
        local src = io.open(path, 'rb');
        if (src ~= nil) then
            local body = src:read('*a');
            src:close();
            local bak = io.open(path .. '.bak', 'wb');
            if (bak ~= nil) then bak:write(body); bak:close(); end
        end
    end
    local f, e = io.open(path, 'wb');
    if (f == nil) then return false, e; end
    f:write(storage.serialize(data));
    f:close();
    return true;
end

----------------------------------------------------------------------------
-- Importing the game's macros
--
-- The game keeps macros in FINAL FANTASY XI\USER\<id>\:
--   mcr.ttl / mcr_2.ttl   book titles (24 byte header, 16 bytes per title)
--   mcr<N>.dat            one set each, N = 10 * book + set (mcr.dat is N = 0)
--                         24 byte header, then 20 macros (Ctrl 1-10, Alt 1-10)
--                         each 380 bytes: 4 unknown, 6 lines of 61, name of 10
----------------------------------------------------------------------------

local function read_file(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

-- Cuts a fixed-size game string at its first zero byte.
local function cstr(s)
    if (type(s) ~= 'string') then return ''; end
    for i = 1, #s do
        if (s:byte(i) == 0) then return s:sub(1, i - 1); end
    end
    return s;
end
storage.cstr = cstr;

local function join(a, b)
    a = a:gsub('[\\/]+$', '');
    return a .. '\\' .. b;
end

-- Possible USER folders, most likely first.
function storage.user_dirs()
    local out, seen = {}, {};
    local function add(p)
        if (p == nil or p == '') then return; end
        p = p:gsub('[\\/]+$', '');
        if (not seen[p:lower()] and ashita.fs.exists(p)) then
            seen[p:lower()] = true;
            out[#out + 1] = p;
        end
    end
    local install = AshitaCore:GetInstallPath() or '';
    add(join(install, 'SquareEnix\\FINAL FANTASY XI\\USER'));
    add(join(install, '..\\SquareEnix\\FINAL FANTASY XI\\USER'));
    local ok, cwd = pcall(ashita.fs.current_directory);
    if (ok and cwd ~= nil) then add(join(cwd, 'USER')); end
    for lang = 0, 4 do
        local ok2, dir = pcall(ashita.fs.get_install_directory, lang, 1);
        if (ok2 and dir ~= nil) then add(join(dir, 'USER')); end
    end
    return out;
end

-- Character folders inside a USER folder that have macros.
function storage.char_dirs(user_dir)
    local out, seen = {}, {};
    local ok, list = pcall(ashita.fs.get_directory, user_dir, '.*', true);
    if (not ok or type(list) ~= 'table') then return out; end
    for _, v in pairs(list) do
        if (type(v) == 'string') then
            -- Entries can be folder names or relative file paths; take the first part.
            local name = v:match('^([^\\/]+)');
            if (name ~= nil and not seen[name] and ashita.fs.exists(join(join(user_dir, name), 'mcr.dat'))) then
                seen[name] = true;
                out[#out + 1] = name;
            end
        end
    end
    table.sort(out);
    return out;
end

-- Finds the folder for the logged in character, or returns the choices.
function storage.find_char_dir(server_id)
    local all = {};
    for _, u in ipairs(storage.user_dirs()) do
        local names = storage.char_dirs(u);
        for _, n in ipairs(names) do
            all[#all + 1] = { user = u, name = n, path = join(u, n) };
        end
        if (server_id ~= nil and server_id ~= 0) then
            for _, guess in ipairs({ ('%x'):format(server_id), ('%08x'):format(server_id) }) do
                for _, n in ipairs(names) do
                    if (n:lower() == guess) then return join(u, n), all; end
                end
            end
        end
    end
    if (#all == 1) then return all[1].path, all; end
    return nil, all;
end

local read_titles;

read_titles = function (dir)
    local titles = {};
    for part, file in ipairs({ 'mcr.ttl', 'mcr_2.ttl' }) do
        local s = read_file(join(dir, file));
        if (s ~= nil and #s > 24) then
            local count = math.floor((#s - 24) / 16);
            for i = 0, count - 1 do
                titles[(part - 1) * 20 + i + 1] = cstr(s:sub(24 + i * 16 + 1, 24 + (i + 1) * 16));
            end
        end
    end
    return titles;
end

local function read_set(path)
    local s = read_file(path);
    if (s == nil or #s ~= 7624) then return nil; end
    local set, any = { ctrl = {}, alt = {} }, false;
    for i = 0, 19 do
        local base = 24 + i * 380;
        local lines = {};
        for l = 0, 5 do
            local a = base + 4 + l * 61;
            local line = cstr(s:sub(a + 1, a + 61));
            if (line ~= '') then lines[#lines + 1] = line; end
        end
        local name = cstr(s:sub(base + 4 + 366 + 1, base + 380));
        if (#lines > 0 or name ~= '') then
            local row = (i < 10) and 'ctrl' or 'alt';
            set[row][(i % 10) + 1] = { name = name, lines = lines };
            any = true;
        end
    end
    if (not any) then return nil; end
    if (next(set.ctrl) == nil) then set.ctrl = nil; end
    if (next(set.alt) == nil) then set.alt = nil; end
    return set;
end

-- Reads every book in a character folder, in the game's order. Returns { {title, sets}, ... }.
function storage.read_game_macros(dir)
    local titles = read_titles(dir);
    local books = {};
    for b = 0, 39 do
        local sets, any = {}, false;
        for s = 0, 9 do
            local n = b * 10 + s;
            local file = (n == 0) and 'mcr.dat' or ('mcr%d.dat'):format(n);
            local set = read_set(join(dir, file));
            if (set ~= nil) then sets[s + 1] = set; any = true; end
        end
        -- Keep every book the game lists (the first 20 always, like the game's
        -- book list), even empty ones, so the order matches the game.
        local title = titles[b + 1];
        local custom = (title ~= nil and not title:match('^%s*$') and not title:match('^Book%s*%d+$'));
        if (any or b < 20 or custom) then
            if (title == nil or title:match('^%s*$')) then title = ('Book%02d'):format(b + 1); end
            books[#books + 1] = { title = title, sets = sets, number = b + 1 };
        end
    end
    return books;
end

return storage;
