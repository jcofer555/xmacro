--[[
* xmacro - sharing macros with other xmacro players.
*
* A share is a macro, a set or a whole book packed into a short text code:
*   XM1:<base64>
* The code can be copied and pasted (Discord, a text file...), or sent in
* game by tell. A tell carries one piece of the code:
*   [xm <id> <n>/<total>] <piece>
* The other player's xmacro puts the pieces back together and asks them to
* accept it (/xm accept) before anything is added.
*
* The packed text is plain lines, never run as code:
*   K <kind>            macro | set | book
*   B <book name>
*   S <set number>
*   M <row> <slot> <r,g,b or -> <name>
*   L <line>
--]]

local share = {};

local B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

local function b64_encode(s)
    local out = {};
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2);
        local n = a * 65536 + (b or 0) * 256 + (c or 0);
        local c1 = math.floor(n / 262144) % 64;
        local c2 = math.floor(n / 4096) % 64;
        local c3 = math.floor(n / 64) % 64;
        local c4 = n % 64;
        out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
            .. (b and B64:sub(c3 + 1, c3 + 1) or '=') .. (c and B64:sub(c4 + 1, c4 + 1) or '=');
    end
    return table.concat(out);
end

local B64_INV = {};
for i = 1, 64 do B64_INV[B64:byte(i)] = i - 1; end

local function b64_decode(s)
    s = s:gsub('[^%w%+/=]', '');
    local out = {};
    for i = 1, #s, 4 do
        local q = { s:byte(i, i + 3) };
        if (#q < 4) then break; end
        local v = {};
        for j = 1, 4 do v[j] = B64_INV[q[j]]; end
        if (v[1] == nil or v[2] == nil) then return nil; end
        local n = v[1] * 262144 + v[2] * 4096 + (v[3] or 0) * 64 + (v[4] or 0);
        out[#out + 1] = string.char(math.floor(n / 65536) % 256);
        if (v[3] ~= nil) then out[#out + 1] = string.char(math.floor(n / 256) % 256); end
        if (v[4] ~= nil) then out[#out + 1] = string.char(n % 256); end
    end
    return table.concat(out);
end

-- Tabs and line breaks can't be inside a field.
local function clean(s)
    return (tostring(s or ''):gsub('[\t\r\n]', ' '));
end

local function pack_macro(o, row, slot, m)
    if (m == nil) then return; end
    local col = '-';
    if (type(m.color) == 'table') then
        col = ('%.3f,%.3f,%.3f'):format(m.color[1], m.color[2], m.color[3]);
    end
    o[#o + 1] = ('M\t%s\t%d\t%s\t%s'):format(row, slot, col, clean(m.name));
    for _, l in ipairs(m.lines or {}) do o[#o + 1] = 'L\t' .. clean(l); end
end

-- what = { kind = 'macro'|'set'|'book', book = name, set = n, row = r, slot = n }
-- Returns the share code, or nil and a reason.
function share.encode(data, what, normalize)
    local o = { 'K\t' .. what.kind };
    if (what.kind == 'macro' and what.row == 'extra') then
        o[#o + 1] = 'B\t-';
        local xt = data.extra;
        if ((what.xrow or 1) > 1) then xt = type(data.extra_rows) == 'table' and data.extra_rows[what.xrow] or nil; end
        pack_macro(o, 'extra', what.slot, normalize(xt and xt[what.slot]));
    else
        local book = data.books and data.books[what.book];
        if (book == nil) then return nil, 'no such book'; end
        o[#o + 1] = 'B\t' .. clean(what.book);
        local sets = {};
        if (what.kind == 'book') then
            for k, _ in pairs(book) do if (type(k) == 'number') then sets[#sets + 1] = k; end end
            table.sort(sets);
        else
            sets = { what.set };
        end
        for _, sn in ipairs(sets) do
            local set = book[sn];
            if (type(set) == 'table') then
                o[#o + 1] = 'S\t' .. tostring(sn);
                for _, row in ipairs({ 'ctrl', 'alt' }) do
                    if (what.kind ~= 'macro' or row == what.row) then
                        for slot = 1, 10 do
                            if (what.kind ~= 'macro' or slot == what.slot) then
                                pack_macro(o, row, slot, normalize(set[row] and set[row][slot]));
                            end
                        end
                    end
                end
            end
        end
    end
    local n = 0;
    for _, l in ipairs(o) do if (l:sub(1, 2) == 'M\t') then n = n + 1; end end
    if (n == 0) then return nil, 'there are no macros there'; end
    return 'XM1:' .. b64_encode(table.concat(o, '\n')), n;
end

-- Returns { kind, book, sets = { [n] = { ctrl = {...}, alt = {...} } }, extra = {...}, count }
-- or nil and a reason.
function share.decode(code)
    code = tostring(code or ''):match('XM1:([%w%+/=]+)');
    if (code == nil) then return nil, 'not an xmacro share code'; end
    local text = b64_decode(code);
    if (text == nil or text:sub(1, 2) ~= 'K\t') then return nil, 'the code is damaged or incomplete'; end
    local s = { kind = 'macro', book = nil, sets = {}, extra = {}, count = 0 };
    local set_no, cur = 1, nil;
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
        local tag, rest = line:match('^(%a)\t(.*)$');
        if (tag == 'K') then
            if (rest == 'macro' or rest == 'set' or rest == 'book') then s.kind = rest; end
        elseif (tag == 'B') then
            s.book = (rest ~= '-' and rest ~= '') and rest or nil;
        elseif (tag == 'S') then
            set_no = tonumber(rest) or 1;
            if (set_no < 1 or set_no > 99) then set_no = 1; end
        elseif (tag == 'M') then
            local row, slot, col, name = rest:match('^(%a+)\t(%d+)\t([^\t]*)\t(.*)$');
            slot = tonumber(slot);
            if (row ~= nil and slot ~= nil and slot >= 1 and slot <= 10 and (row == 'ctrl' or row == 'alt' or row == 'extra')) then
                cur = { name = name:sub(1, 15), lines = {} };
                local r, g, b = col:match('^([%d%.]+),([%d%.]+),([%d%.]+)$');
                if (r ~= nil) then cur.color = { tonumber(r), tonumber(g), tonumber(b) }; end
                if (row == 'extra') then
                    s.extra[slot] = cur;
                else
                    s.sets[set_no] = s.sets[set_no] or {};
                    s.sets[set_no][row] = s.sets[set_no][row] or {};
                    s.sets[set_no][row][slot] = cur;
                end
                s.count = s.count + 1;
            else
                cur = nil;
            end
        elseif (tag == 'L' and cur ~= nil) then
            if (#cur.lines < 200) then cur.lines[#cur.lines + 1] = rest; end
        end
    end
    if (s.count == 0) then return nil, 'the code has no macros in it'; end
    return s;
end

-- Splits a code into tell-sized pieces: "[xm id n/total] piece".
share.PIECE = 90;
function share.pieces(code, id)
    local body = code:sub(5);   -- without "XM1:"
    local total = math.ceil(#body / share.PIECE);
    local out = {};
    for i = 1, total do
        out[i] = ('[xm %s %d/%d] %s'):format(id, i, total, body:sub((i - 1) * share.PIECE + 1, i * share.PIECE));
    end
    return out;
end

-- Reads one tell. Returns id, n, total, piece when it is a share piece.
function share.parse_piece(text)
    local id, n, total, piece = tostring(text or ''):match('^%[xm (%w+) (%d+)/(%d+)%] ([%w%+/=]+)');
    if (id == nil) then return nil; end
    return id, tonumber(n), tonumber(total), piece;
end

-- Adds a decoded share to the data, never over your own macros. Returns a
-- message and the book it went into.
--   extra-row macro: the first empty box of your extra row
--   macro / set: book <name>, or "<name> (shared)" if you have a <name> book
--                already (later shares go into the same "(shared)" book)
--   book: book <name>, or a new "<name> (shared)" / "(shared 2)"...
function share.apply(data, s, from)
    data.books = data.books or {};
    local placed = 0;
    if (next(s.extra) ~= nil) then
        data.extra = type(data.extra) == 'table' and data.extra or {};
        local left = {};
        for _, m in pairs(s.extra) do
            local free = nil;
            for i = 1, 10 do if (data.extra[i] == nil) then free = i; break; end end
            if (free ~= nil) then data.extra[free] = m; placed = placed + 1;
            else left[#left + 1] = m; end
        end
        -- No room: they go into book "Extra (shared)" set 1, Ctrl row.
        if (#left > 0) then
            s.sets[1] = s.sets[1] or {};
            s.sets[1].ctrl = s.sets[1].ctrl or {};
            for i, m in ipairs(left) do s.sets[1].ctrl[i] = m; end
            s.book = 'Extra';
        end
        if (next(s.sets) == nil) then return ('Added %d macro%s to your extra row.'):format(placed, placed == 1 and '' or 's'), nil; end
    end
    local name = s.book or ('Shared' .. (from and (' ' .. from) or ''));
    local key = name;
    if (data.books[key] ~= nil) then
        key = name .. ' (shared)';
        if (s.kind == 'book') then
            local n = 2;
            while (data.books[key] ~= nil) do key = ('%s (shared %d)'):format(name, n); n = n + 1; end
        end
    end
    local book = data.books[key];
    local made = false;
    if (book == nil) then
        book = {};
        data.books[key] = book;
        made = true;
        if (type(data.book_order) == 'table') then table.insert(data.book_order, key); end
    end
    for sn, set in pairs(s.sets) do
        book[sn] = book[sn] or {};
        for row, slots in pairs(set) do
            book[sn][row] = book[sn][row] or {};
            for slot, m in pairs(slots) do book[sn][row][slot] = m; end
        end
    end
    local n = s.count - placed;
    local extra_msg = placed > 0 and (' %d went to your extra row.'):format(placed) or '';
    return ('Added %d macro%s to book %s%s.%s'):format(n, n == 1 and '' or 's', key, made and ' (new book)' or '', extra_msg), key;
end

return share;
