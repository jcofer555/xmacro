--[[
* xmacro - writing xmacro books back into the game's own macro files,
* with a backup first.
*
* File layout (checked against real HorizonXI files):
*   header: uint32 1, uint32 (kept as is), 16 byte MD5 of everything after the header
*   mcr<N>.dat: 20 macros (Ctrl 1-10, Alt 1-10) of 380 bytes:
*               4 unknown (0), 6 lines of 61 bytes, name of 10 bytes
*   mcr.ttl / mcr_2.ttl: 20 book titles of 16 bytes each
--]]

local bit = require 'bit';
local gamefiles = {};

----------------------------------------------------------------------------
-- MD5 (pure Lua, LuaJIT bit library)
----------------------------------------------------------------------------

local band, bor, bxor, bnot, rol, tobit = bit.band, bit.bor, bit.bxor, bit.bnot, bit.rol, bit.tobit;

local K = {};
for i = 0, 63 do
    K[i] = tobit(math.floor(math.abs(math.sin(i + 1)) * 4294967296));
end
local S = {
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
};

local function le32(n)
    n = tobit(n);
    return string.char(band(n, 255), band(bit.rshift(n, 8), 255), band(bit.rshift(n, 16), 255), band(bit.rshift(n, 24), 255));
end

function gamefiles.md5(msg)
    local len = #msg;
    msg = msg .. '\128' .. string.rep('\0', (55 - len) % 64) .. le32(len * 8) .. le32(math.floor(len / 536870912));
    local a0, b0, c0, d0 = tobit(0x67452301), tobit(0xefcdab89), tobit(0x98badcfe), tobit(0x10325476);
    local M = {};
    for chunk = 1, #msg, 64 do
        for i = 0, 15 do
            local p = chunk + i * 4;
            local x1, x2, x3, x4 = msg:byte(p, p + 3);
            M[i] = tobit(x1 + x2 * 256 + x3 * 65536 + x4 * 16777216);
        end
        local A, B, C, D = a0, b0, c0, d0;
        for i = 0, 63 do
            local F, g;
            if (i < 16) then
                F = bor(band(B, C), band(bnot(B), D)); g = i;
            elseif (i < 32) then
                F = bor(band(D, B), band(bnot(D), C)); g = (5 * i + 1) % 16;
            elseif (i < 48) then
                F = bxor(B, C, D); g = (3 * i + 5) % 16;
            else
                F = bxor(C, bor(B, bnot(D))); g = (7 * i) % 16;
            end
            F = tobit(F + A + K[i] + M[g]);
            A = D; D = C; C = B;
            B = tobit(B + rol(F, S[i + 1]));
        end
        a0 = tobit(a0 + A); b0 = tobit(b0 + B); c0 = tobit(c0 + C); d0 = tobit(d0 + D);
    end
    return le32(a0) .. le32(b0) .. le32(c0) .. le32(d0);
end

----------------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------------

local function join(a, b)
    return a:gsub('[\\/]+$', '') .. '\\' .. b;
end

local function read_file(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

local function write_file(path, data)
    local f, e = io.open(path, 'wb');
    if (f == nil) then return false, e; end
    f:write(data);
    f:close();
    return true;
end

-- Fixed-size field: text cut to (size - 1) bytes, padded with zeros.
local function field(text, size)
    text = text or '';
    if (#text > size - 1) then text = text:sub(1, size - 1); end
    return text .. string.rep('\0', size - #text);
end

-- Builds a whole file: header (keeping the old second value) + body.
local function with_header(body, old)
    local second = (old ~= nil and #old >= 8) and old:sub(5, 8) or le32(0);
    return le32(1) .. second .. gamefiles.md5(body) .. body;
end

local function dat_name(n)
    return (n == 0) and 'mcr.dat' or ('mcr%d.dat'):format(n);
end

-- Every macro file name the game can have.
local function all_names()
    local names = { 'mcr.ttl', 'mcr_2.ttl', 'mcr.sys' };
    for n = 0, 399 do names[#names + 1] = dat_name(n); end
    return names;
end

----------------------------------------------------------------------------
-- Backup / restore
----------------------------------------------------------------------------

-- Copies every macro file in dir to backup_dir. Returns the number copied.
function gamefiles.backup(dir, backup_dir)
    ashita.fs.create_dir(backup_dir);
    local count = 0;
    for _, name in ipairs(all_names()) do
        local data = read_file(join(dir, name));
        if (data ~= nil) then
            local ok, e = write_file(join(backup_dir, name), data);
            if (not ok) then return nil, e; end
            -- Check the copy really landed before going on.
            local check = read_file(join(backup_dir, name));
            if (check ~= data) then return nil, 'backup copy of ' .. name .. ' did not match'; end
            count = count + 1;
        end
    end
    return count;
end

-- Copies the backup's files back over the game's files, so they are
-- exactly as they were when the backup was made.
function gamefiles.restore(backup_dir, dir)
    local count = 0;
    for _, name in ipairs(all_names()) do
        local data = read_file(join(backup_dir, name));
        if (data ~= nil) then
            local ok, e = write_file(join(dir, name), data);
            if (not ok) then return nil, e; end
            count = count + 1;
        elseif (ashita.fs.exists(join(dir, name))) then
            -- Made by the export (it wasn't there at backup time): remove it.
            ashita.fs.remove(join(dir, name));
        end
    end
    return count;
end

----------------------------------------------------------------------------
-- Export
----------------------------------------------------------------------------

-- Writes books (list of { title, sets }) into the game's book slots 1..#books.
-- normalize turns an xmacro entry into { name, lines }.
-- Macros with more than 6 lines, or a line over 60 characters, are not
-- written: the game's own macro in that slot is kept, and the macro is
-- listed in stats.skipped. Names over 8 characters are shortened.
function gamefiles.export(dir, books, normalize)
    local stats = { books = 0, macros = 0, skipped = {}, shortened = {} };
    if (#books > 40) then books = { unpack(books, 1, 40) }; end

    for b, book in ipairs(books) do
        for s = 1, 10 do
            local set  = book.sets and book.sets[s] or nil;
            local path = join(dir, dat_name((b - 1) * 10 + (s - 1)));
            local old  = read_file(path);
            if (old ~= nil and #old ~= 7624) then old = nil; end
            local parts = {};
            for r, row in ipairs({ 'ctrl', 'alt' }) do
                for slot = 1, 10 do
                    local idx = (r - 1) * 10 + (slot - 1);
                    local m = (type(set) == 'table' and type(set[row]) == 'table') and normalize(set[row][slot]) or nil;
                    local where = { book = book.title, set = s, row = row, slot = slot };

                    -- Too long for the game? Skip it and keep what the game had there.
                    local reason = nil;
                    if (m ~= nil) then
                        if (#m.lines > 6) then
                            reason = ('%d lines (the game allows 6)'):format(#m.lines);
                        else
                            for i, l in ipairs(m.lines) do
                                if (#l > 60) then
                                    reason = ('line %d is %d characters (the game allows 60)'):format(i, #l);
                                    break;
                                end
                            end
                        end
                    end

                    if (reason ~= nil) then
                        where.name, where.lines, where.reason = m.name, m.lines, reason;
                        table.insert(stats.skipped, where);
                        if (old ~= nil) then
                            parts[#parts + 1] = old:sub(24 + idx * 380 + 1, 24 + (idx + 1) * 380);
                        else
                            parts[#parts + 1] = string.rep('\0', 380);
                        end
                    else
                        local lines, name = {}, '';
                        if (m ~= nil) then
                            name = m.name or '';
                            if (#name > 8) then
                                table.insert(stats.shortened, { book = book.title, set = s, row = row, slot = slot, from = name, to = name:sub(1, 8) });
                                name = name:sub(1, 8);
                            end
                            lines = m.lines;
                            if (name ~= '' or #lines > 0) then stats.macros = stats.macros + 1; end
                        end
                        local rec = { string.rep('\0', 4) };
                        for i = 1, 6 do rec[#rec + 1] = field(lines[i], 61); end
                        rec[#rec + 1] = field(name, 10);
                        parts[#parts + 1] = table.concat(rec);
                    end
                end
            end
            local ok, e = write_file(path, with_header(table.concat(parts), old));
            if (not ok) then return nil, e; end
        end
        stats.books = stats.books + 1;
    end

    -- Book titles: books 1-20 in mcr.ttl, 21-40 in mcr_2.ttl. Titles for
    -- books we didn't write are kept.
    for part, file in ipairs({ 'mcr.ttl', 'mcr_2.ttl' }) do
        local first = (part - 1) * 20 + 1;
        if (#books >= first) then
            local path = join(dir, file);
            local old = read_file(path);
            local titles = {};
            for i = 0, 19 do
                local b = books[first + i];
                if (b ~= nil) then
                    titles[#titles + 1] = field(tostring(b.title), 16);
                elseif (old ~= nil and #old >= 24 + (i + 1) * 16) then
                    titles[#titles + 1] = old:sub(24 + i * 16 + 1, 24 + (i + 1) * 16);
                else
                    titles[#titles + 1] = field(('Book%02d'):format(first + i), 16);
                end
            end
            local ok, e = write_file(path, with_header(table.concat(titles), old));
            if (not ok) then return nil, e; end
        end
    end

    return stats;
end

return gamefiles;
