--[[
* xmacro - auto-translate phrases.
*
* The game stores an auto-translate phrase as 6 bytes: 0xFD, 4 bytes of code,
* 0xFD. The editor can't show or keep those bytes, so they are shown as
* readable tags like {Provoke} and turned back into the code when saved.
*
* xmacro learns a phrase's name the first time it sees the code: in your
* macros, in imported game macros, or from "/xm at" followed by a phrase
* picked with the game's Tab auto-translate. Learned phrases are kept in
* addons\xmacro\autotranslate.txt, so a tag you type works once it is known.
--]]

require('common');

local at = {};

local by_code = {};  -- 6-byte code -> name
local by_name = {};  -- lower-case name -> 6-byte code
local dirty   = false;

local MARK = 0xFD;

local function path()
    return ('%s\\autotranslate.txt'):format(addon.path);
end

local function to_hex(s)
    return (s:gsub('.', function (c) return ('%02X'):format(c:byte()); end));
end

local function from_hex(h)
    return (h:gsub('%x%x', function (x) return string.char(tonumber(x, 16)); end));
end

-- Calls fn(start, code) for every auto-translate code in s.
local function each_code(s, fn)
    local i = 1;
    while (i <= #s - 5) do
        if (s:byte(i) == MARK and s:byte(i + 5) == MARK) then
            fn(i, s:sub(i, i + 5));
            i = i + 6;
        else
            i = i + 1;
        end
    end
end

-- Asks Ashita for the phrase's text and tidies it into a tag name.
local function lookup_name(code)
    local ok, txt = pcall(function ()
        return AshitaCore:GetChatManager():ParseAutoTranslate(code, false);
    end);
    if (not ok or type(txt) ~= 'string') then return nil; end
    txt = txt:gsub('\239[\39\40]', '');      -- the game's green bracket marks
    txt = txt:gsub('[%c{}|]', '');
    txt = txt:gsub('^%s+', ''):gsub('%s+$', '');
    if (txt == '' or txt:find('\253', 1, true)) then return nil; end
    return txt;
end

local function add(name, code)
    local key = name:lower();
    if (by_name[key] ~= nil and by_name[key] ~= code) then
        -- Same text, different phrase: keep both apart.
        name = ('%s#%s'):format(name, to_hex(code:sub(2, 5)));
        key  = name:lower();
    end
    by_code[code] = name;
    by_name[key]  = code;
    dirty = true;
    return name;
end

-- Returns the tag name for a 6-byte code, learning it if it's new.
function at.learn(code)
    if (by_code[code] ~= nil) then return by_code[code]; end
    local name = lookup_name(code) or ('AT-' .. to_hex(code:sub(2, 5)));
    return add(name, code);
end

-- Learns every phrase in a string. Returns the list of names found.
function at.learn_all(s)
    local found = {};
    if (type(s) ~= 'string') then return found; end
    each_code(s, function (_, code) found[#found + 1] = at.learn(code); end);
    return found;
end

-- Game text -> editor text: each code becomes {Name}.
function at.to_tags(s)
    if (type(s) ~= 'string' or not s:find('\253', 1, true)) then return s; end
    local out, last = {}, 1;
    each_code(s, function (i, code)
        out[#out + 1] = s:sub(last, i - 1);
        out[#out + 1] = '{' .. at.learn(code) .. '}';
        last = i + 6;
    end);
    out[#out + 1] = s:sub(last);
    return table.concat(out);
end

-- Editor text -> game text: each known {Name} becomes its code.
-- Unknown tags are left as typed; their names are added to `unknown`.
function at.from_tags(s, unknown)
    if (type(s) ~= 'string' or not s:find('{', 1, true)) then return s; end
    return (s:gsub('{([^{}\r\n]+)}', function (n)
        local code = by_name[n:lower()];
        if (code == nil) then
            local h = n:match('^AT%-(%x%x%x%x%x%x%x%x)$');
            if (h ~= nil) then code = '\253' .. from_hex(h) .. '\253'; end
        end
        if (code ~= nil) then return code; end
        if (unknown ~= nil) then unknown[#unknown + 1] = n; end
        return nil;
    end));
end

-- Learns every phrase used in a macro file's books.
function at.learn_data(data)
    if (type(data) ~= 'table' or type(data.books) ~= 'table') then return; end
    for _, book in pairs(data.books) do
        if (type(book) == 'table') then
            for _, set in pairs(book) do
                if (type(set) == 'table') then
                    for _, row in pairs(set) do
                        if (type(row) == 'table') then
                            for _, m in pairs(row) do
                                if (type(m) == 'string') then
                                    at.learn_all(m);
                                elseif (type(m) == 'table') then
                                    at.learn_all(m.name);
                                    for _, l in ipairs(m.lines or m) do at.learn_all(l); end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

function at.count()
    local n = 0;
    for _ in pairs(by_code) do n = n + 1; end
    return n;
end

function at.load()
    local f = io.open(path(), 'r');
    if (f == nil) then return; end
    for line in f:lines() do
        local name, h = line:match('^(.-)=(%x+)%s*$');
        if (name ~= nil and #h == 12) then
            local code = from_hex(h);
            by_code[code] = name;
            by_name[name:lower()] = code;
        end
    end
    f:close();
    dirty = false;
end

-- Saves the learned phrases if anything new was learned.
function at.save()
    if (not dirty) then return; end
    local names = {};
    for code, name in pairs(by_code) do names[#names + 1] = { name, code }; end
    table.sort(names, function (a, b) return a[1]:lower() < b[1]:lower(); end);
    local f = io.open(path(), 'w');
    if (f == nil) then return; end
    f:write('# xmacro auto-translate phrases: Name=code. Learned automatically.\n');
    for _, e in ipairs(names) do f:write(('%s=%s\n'):format(e[1], to_hex(e[2]))); end
    f:close();
    dirty = false;
end

return at;
