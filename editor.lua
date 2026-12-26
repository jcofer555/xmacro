--[[
* xmacro - in-game macro editor (/xmacro).
--]]

local imgui = require 'imgui';
local winsnap_ok, winsnap = pcall(require, 'winsnap');   -- the editor snaps to other windows
if (not winsnap_ok or type(winsnap) ~= 'table') then winsnap = { Before = function () end, After = function () end }; end

local editor = {};

local ed = {
    open      = { false },
    book      = nil,
    set       = 1,
    row       = 'ctrl',
    slot      = 1,
    name      = { '' },
    lines     = { '' },
    book_name = { '' },
    loaded    = nil,   -- key of the slot loaded into the buffers
    confirm   = false, -- delete book confirmation
    confirm_all = false, -- delete all macros in the set confirmation
    confirm_books = false, -- delete all books confirmation
    imp_files   = nil,     -- shared files found in exports\
    imp_file    = nil,     -- picked file
    imp_data    = nil,     -- its contents
    imp_book    = nil,     -- picked book in it
    imp_replace = { true },
    at_search   = { '' },  -- auto-translate phrase search
    at_cat      = nil,     -- category filter (nil = all)
    confirm_del_exp = false,   -- delete the picked export file
    confirm_del_all = false,   -- delete every export file
    clip      = nil,   -- copied macro
    use_color = { false },
    best = { false },   -- "Always use my best tier" for this macro
    sel_use   = { false },          -- custom colour for the selected bar box
    sel_col   = { 1.0, 0.85, 0.2 },
    sel_dirty = nil,          -- this macro has its own box colour
    color     = { 0.8, 0.2, 0.2 },  -- the colour (r, g, b, 0-1)
    on_top    = { false },
    share_to  = { '' },
    extra_on  = { false },
    extra_always = { true },
    grey_out  = { true },
    sc_notice = { true },
    recast    = { true },
    recast_col = { 1.0, 0.55, 0.1 },
    xpage     = 1,         -- extra row being edited (1-4)
    pad_on    = { true },  -- use the controller in the editor
    focused   = false,     -- the editor window has focus this frame
    pad_del   = nil,       -- time Back was first pressed (delete confirm)
    choices   = nil,   -- game macro folders to pick from
};

local ctx = nil;

-- The editor can show another character's macros (character dropdown).
-- ed.view is nil for the logged-in character, or another character's name.
local function D()
    if (ed.view ~= nil and ed.other ~= nil) then return ed.other; end
    return ctx.xm.data;
end

local function SAVE()
    if (ed.view ~= nil and ed.other ~= nil) then
        ctx.save_char(ed.view, ed.other);
    else
        ctx.save();
    end
end

local function BL()
    return ctx.book_list_of(D());
end

-- How many sets a book has (the editor's character): the book's own count
-- wins, else the count for every book, else 10. Same rule as the bar.
local function nsets(book)
    local d = D();
    if (d == nil) then return 10; end
    book = book or ed.book;
    local own = (book ~= nil and type(d.book_sets) == 'table') and tonumber(d.book_sets[book]) or nil;
    if (own ~= nil and own >= 1) then return math.floor(own); end
    local all = tonumber(d.sets);
    if (all ~= nil and all >= 1) then return math.floor(all); end
    return 10;
end

local function is_current()
    return ed.view == nil;
end

local KEYS = { '1', '2', '3', '4', '5', '6', '7', '8', '9', '0' };

-- Books in the user's order (the game's order after an import).
local function sorted_books()
    return BL();
end

-- Extra row r of data (1 = data.extra, 2+ = data.extra_rows[r]).
local function xrow_tbl(d, r, create)
    if (d == nil) then return nil; end
    r = r or 1;
    if (r <= 1) then
        if (type(d.extra) ~= 'table') then
            if (not create) then return nil; end
            d.extra = {};
        end
        return d.extra;
    end
    if (type(d.extra_rows) ~= 'table') then
        if (not create) then return nil; end
        d.extra_rows = {};
    end
    if (type(d.extra_rows[r]) ~= 'table') then
        if (not create) then return nil; end
        d.extra_rows[r] = {};
    end
    return d.extra_rows[r];
end

local function xrows()
    local th = ctx.themes or {};
    return th.extra_rows or 1, th.extra_cols or 10;
end

local function slot_table(create)
    if (ed.row == 'extra') then
        if (ed.xpage > xrows()) then ed.xpage = 1; end
        return xrow_tbl(D(), ed.xpage, create);
    end
    local books = D().books;
    if (ed.book == nil or books[ed.book] == nil) then return nil; end
    local book = books[ed.book];
    if (book[ed.set] == nil) then
        if (not create) then return nil; end
        book[ed.set] = {};
    end
    local set = book[ed.set];
    if (set[ed.row] == nil) then
        if (not create) then return nil; end
        set[ed.row] = {};
    end
    return set[ed.row];
end

local function current_macro()
    local t = slot_table(false);
    return t and ctx.normalize(t[ed.slot]) or nil;
end

-- The lines in the box, with {Phrase} tags turned back into auto-translate.
-- Tags xmacro doesn't know are left as typed and named in `unknown`.
local function buffer_lines(unknown)
    local out = {};
    for raw in (ed.lines[1] .. '\n'):gmatch('([^\n]*)\n') do
        local line = raw:gsub('\r', '');
        out[#out + 1] = ctx.at.from_tags(line, unknown);
    end
    while (#out > 0 and out[#out]:match('^%s*$')) do table.remove(out); end
    return out;
end

-- Autosave. Typing in the Name or lines box marks the macro changed; it is
-- written a moment after you stop typing, when you pick another slot, or
-- when the editor closes. The target slot is remembered when you type, so
-- the save always goes to the macro you were editing.
local AUTOSAVE_DELAY = 0.6;

local function mark_dirty()
    if (D() == nil or (ed.book == nil and ed.row ~= 'extra')) then return; end
    ed.dirty = { at = os.clock(), data = D(), view = ed.view,
                 color = ed.use_color[1] and { ed.color[1], ed.color[2], ed.color[3] } or nil,
                 best = ed.best[1] or nil,
                 book = ed.book, set = ed.set, row = ed.row, slot = ed.slot, xpage = ed.xpage };
end

local function flush(warn)
    local d = ed.dirty;
    if (d == nil) then return; end
    ed.dirty = nil;
    local unknown = {};
    local lines = buffer_lines(unknown);
    local name  = ctx.at.from_tags((ed.name[1]:gsub('^%s+', ''):gsub('%s+$', '')), unknown);
    if (warn and #unknown > 0) then
        ctx.err(('Not a known auto-translate phrase: {%s}. It was saved as plain text. Type /xm at, then Tab to pick the phrase, to teach it.'):format(table.concat(unknown, '}, {')));
    end
    if (d.row == 'extra') then
        local xt = xrow_tbl(d.data, d.xpage, true);
        if (#lines == 0 and name == '') then
            xt[d.slot] = nil;
        else
            xt[d.slot] = { name = name, lines = lines, color = d.color, best = d.best };
        end
        if (d.view == nil) then ctx.save(); else ctx.save_char(d.view, d.data); end
        return;
    end
    local book = d.data.books and d.data.books[d.book];
    if (book == nil) then return; end   -- the book was deleted meanwhile
    if (#lines == 0 and name == '') then
        local t = book[d.set] and book[d.set][d.row];
        if (t ~= nil) then t[d.slot] = nil; end
    else
        book[d.set] = book[d.set] or {};
        book[d.set][d.row] = book[d.set][d.row] or {};
        book[d.set][d.row][d.slot] = { name = name, lines = lines, color = d.color, best = d.best };
    end
    if (d.view == nil) then ctx.save(); else ctx.save_char(d.view, d.data); end
end

function editor.flush()
    flush(false);
end

-- Loads the selected slot into the text boxes when the selection changes.
local function sync()
    local key = ('%s|%s|%d|%s|%d'):format(tostring(ed.view), tostring(ed.book), ed.set, ed.row, ed.slot);
    if (key == ed.loaded) then return; end
    flush(true);   -- save the macro being left first
    ed.loaded = key;
    local m = current_macro();
    -- Auto-translate phrases are shown as {Phrase} tags.
    ed.name[1]  = m and ctx.at.to_tags(m.name) or '';
    ed.use_color[1] = (m ~= nil and m.color ~= nil);
    ed.best[1] = (m ~= nil and m.best == true);
    if (m ~= nil and m.color ~= nil) then
        ed.color[1], ed.color[2], ed.color[3] = m.color[1], m.color[2], m.color[3];
    end
    local shown = {};
    for i, l in ipairs(m and m.lines or {}) do shown[i] = ctx.at.to_tags(l); end
    ed.lines[1] = table.concat(shown, '\n');
end

local function reload_slot()
    ed.loaded = nil;
    sync();
end

-- Which bars "Delete all macros in set" clears: 'both', 'ctrl' or 'alt'.
local function del_which_name()
    local w = ed.del_which or 'both';
    return (w == 'ctrl') and 'Ctrl' or (w == 'alt') and 'Alt' or 'Ctrl and Alt';
end

local function clear_set()
    ed.dirty = nil;
    local book = D().books[ed.book];
    local w = ed.del_which or 'both';
    if (book ~= nil and book[ed.set] ~= nil) then
        if (w == 'both') then
            book[ed.set] = nil;
        else
            book[ed.set][w] = nil;
            if (next(book[ed.set]) == nil) then book[ed.set] = nil; end
        end
    end
    SAVE();
    reload_slot();
end

local function clear_slot()
    ed.dirty = nil;
    local t = slot_table(false);
    if (t ~= nil) then t[ed.slot] = nil; end
    SAVE();
    reload_slot();
end

local function select_book(k)
    ed.book = k;
    ed.book_name[1] = '';
    ed.confirm = false;
    reload_slot();
end

-- Deep copy, so an imported book never shares tables with the file it came from.
local function copy(t)
    if (type(t) ~= 'table') then return t; end
    local o = {};
    for k, v in pairs(t) do o[k] = copy(v); end
    return o;
end

-- Adds books from the picked file to the character being edited.
local function import_books(only)
    if (ed.imp_data == nil) then return; end
    local data  = D();
    local order = BL();
    local added, replaced = 0, 0;
    for _, k in ipairs(ctx.book_list_of(ed.imp_data)) do
        if (only == nil or k == only) then
            local name = k;
            if (data.books[name] ~= nil) then
                if (ed.imp_replace[1]) then
                    replaced = replaced + 1;
                else
                    local n = 2;
                    while (data.books[('%s (%d)'):format(tostring(k), n)] ~= nil) do n = n + 1; end
                    name = ('%s (%d)'):format(tostring(k), n);
                    added = added + 1;
                end
            else
                added = added + 1;
            end
            if (data.books[name] == nil) then order[#order + 1] = name; end
            data.books[name] = copy(ed.imp_data.books[k]);
        end
    end
    SAVE();
    reload_slot();
    ctx.msg(('Imported %d new book(s)%s into %s.'):format(added,
        replaced > 0 and (', replaced %d'):format(replaced) or '', ed.view or ctx.char_name()));
end

----------------------------------------------------------------------------

function editor.init(c)
    ctx = c;
end

function editor.toggle()
    ed.open[1] = not ed.open[1];
    if (ed.open[1]) then
        ed.book = ctx.xm.book;
        ed.set  = ctx.xm.set;
        reload_slot();
        if (ed.cur ~= nil) then ed.cur.sec, ed.cur.set, ed.cur.slot = 'grid', ed.set, ed.slot; end
    end
end

-- "Preview bar" in the editor: show the bar (and extra row) to place them.
function editor.preview_on()
    return ed.open[1] == true and ed.preview_bar == true;
end

function editor.is_focused() return ed.focused == true; end

function editor.is_open()
    return ed.open[1];
end

function editor.set_choices(list)
    ed.choices = list;
    ed.open[1] = true;
end

-- What is picked in the editor (for sharing), or nil when it is closed.
function editor.selection()
    if (not ed.open[1] or D() == nil) then return nil; end
    flush(false);   -- include what was just typed
    return { data = D(), book = ed.book, set = ed.set, row = ed.row, slot = ed.slot, xrow = ed.xpage };
end

-- Sync wrote this character's macros. data: their new data if the editor
-- may be showing them from a file (nil for the logged-in character).
function editor.synced(name, data)
    if (ed.view ~= nil and ed.view == name and data ~= nil) then ed.other = data; end
    if (ed.view == nil and name == ctx.char_name()) or (ed.view == name) then
        if (ed.book ~= nil and D().books[ed.book] == nil) then ed.book = nil; end
        reload_slot();
    end
end

function editor.refresh()
    -- Logged in as the character being viewed: go back to the live data.
    if (ed.view ~= nil and ed.view == ctx.char_name()) then ed.view, ed.other = nil, nil; end
    if (ed.book ~= nil and D().books[ed.book] == nil) then ed.book = nil; end
    if (ed.book == nil and is_current()) then ed.book = ctx.xm.book; end
    reload_slot();
end

----------------------------------------------------------------------------
-- Controller in the editor. While the editor is open, the controller drives
-- it (the macro bar stays closed). A yellow cursor moves over three parts:
--   1. the macro slots          2. Delete selected / Delete all
--   3. Run Now, Copy, Paste
-- D-pad moves the cursor (Left/Right hold to repeat), A presses or picks,
-- B cancels or goes back, LB/RB pick the Ctrl/Alt bar, X/Y page the sets,
-- Back closes the editor.
----------------------------------------------------------------------------
local PAD_HELP = 'Controller: D-pad moves, A picks, B back/cancel (B x3 quickly closes), LB/RB Ctrl/Alt, X/Y sets page, Back closes';
local CUR   = { 0.85, 0.70, 0.10, 1.0 };   -- cursor colour
local CUR_H = { 0.95, 0.80, 0.20, 1.0 };

ed.cur = { sec = 'grid', set = 1, slot = 1, i = 1 };

function editor.is_open()
    return ed.open[1] == true;
end

function editor.wants_pad()
    return ed.open[1] and ed.pad_on[1] and D() ~= nil;
end

local function pad_cols_per()
    local th = ctx.themes or {};
    return th.cols or 10, th.sets_shown or 2;
end

local function page_of(set_no)
    local _, per = pad_cols_per();
    return set_no - ((set_no - 1) % per);
end

-- Items in the delete row and the button row.
local function del_count()
    if (ed.row == 'extra') then return 1; end   -- the extra row has no sets to delete
    return ed.confirm_all and 3 or 2;
end
local ACT = { 'Run', 'Copy', 'Paste' };

local function cursor_to_selected()
    ed.cur.sec, ed.cur.set, ed.cur.slot = 'grid', (ed.row == 'extra') and ed.xpage or ed.set, ed.slot;
end

local function is_cur(sec, i)
    if (not editor.wants_pad() or ed.cur.sec ~= sec) then return false; end
    return ed.cur.i == i;
end

-- A button that shows the controller cursor when it is on it.
local function pad_btn(label, sec, i, size)
    local c = is_cur(sec, i);
    if (c) then
        imgui.PushStyleColor(ImGuiCol_Button, CUR);
        imgui.PushStyleColor(ImGuiCol_ButtonHovered, CUR_H);
    end
    local r;
    if (size ~= nil) then r = imgui.Button(label, size); else r = imgui.Button(label); end
    if (c) then imgui.PopStyleColor(2); end
    return r;
end

local function pad_move(dir)
    local cols, per = pad_cols_per();
    local max  = nsets();
    local cur  = ed.cur;
    if (cur.sec == 'grid') then
        -- Same moves as the bar. cur.set is the extra row on the extra row.
        local th = ctx.themes;
        local extra = (ed.row == 'extra');
        local g, k, base;
        if (extra) then
            local nx, xc = xrows();
            if (cur.set == nil or cur.set > nx) then cur.set = ed.xpage; end
            g, k = th.grid(xc, nx), cur.set;
        else
            base = page_of(cur.set);
            g = th.grid(cols, math.max(1, math.min(per, max - base + 1)));
            k = cur.set - base + 1;
        end
        local nk, ni = th.grid_move(g, k, cur.slot, dir:lower(), false);
        if (nk == nil) then
            if (dir == 'Down') then cur.sec, cur.i = 'del', 1; end   -- off the bottom: the delete row
        else
            cur.set  = extra and nk or (base + nk - 1);
            cur.slot = ni;
        end
    elseif (cur.sec == 'del') then
        local n = del_count();
        if (dir == 'Left') then cur.i = (cur.i - 2) % n + 1;
        elseif (dir == 'Right') then cur.i = cur.i % n + 1;
        elseif (dir == 'Up') then cursor_to_selected();
        elseif (dir == 'Down') then cur.sec, cur.i = 'act', 1;
        end
    elseif (cur.sec == 'act') then
        if (dir == 'Left') then cur.i = (cur.i - 2) % #ACT + 1;
        elseif (dir == 'Right') then cur.i = cur.i % #ACT + 1;
        elseif (dir == 'Up') then cur.sec, cur.i = 'del', 1;
        end
    end
end

local function pad_press()
    local cur = ed.cur;
    if (cur.sec == 'grid') then
        if (ed.row == 'extra') then ed.xpage, ed.slot = cur.set, cur.slot;
        else ed.set, ed.slot = cur.set, cur.slot; end
        ed.confirm_all = false;
        reload_slot();
    elseif (cur.sec == 'del') then
        if (cur.i == 1) then
            clear_slot();
            ctx.msg('Deleted the selected macro.');
        elseif (cur.i == 2) then
            if (not ed.confirm_all) then
                ed.confirm_all = true;   -- the button now asks "Really delete...?"
            else
                clear_set();
                ed.confirm_all = false;
                ctx.msg(('Deleted all %s macros in set %d.'):format(del_which_name(), ed.set));
            end
        else
            ed.confirm_all = false;      -- Cancel
            cur.i = 2;
        end
    elseif (cur.sec == 'act') then
        local a = ACT[cur.i];
        if (a == 'Run') then
            ctx.run_lines(ed.name[1], buffer_lines(), ed.best[1]);
        elseif (a == 'Copy') then
            ed.clip = { name = ed.name[1], lines = ed.lines[1], color = ed.use_color[1] and { ed.color[1], ed.color[2], ed.color[3] } or nil, best = ed.best[1] };
            ctx.msg('Copied this macro.');
        elseif (a == 'Paste') then
            if (ed.clip == nil) then ctx.msg('Nothing copied yet.'); return; end
            ed.name[1]  = ed.clip.name;
            ed.lines[1] = ed.clip.lines;
            ed.use_color[1] = (ed.clip.color ~= nil);
            ed.best[1] = (ed.clip.best == true);
            if (ed.clip.color) then ed.color[1], ed.color[2], ed.color[3] = ed.clip.color[1], ed.clip.color[2], ed.clip.color[3]; end
            mark_dirty();
            ctx.msg('Pasted.');
        end
    end
end

local function pad_page(delta)
    local _, per = pad_cols_per();
    local max  = nsets();
    local base = page_of(ed.set);
    local nb   = base + delta * per;
    if (nb < 1) then nb = page_of(max); end
    if (nb > max) then nb = 1; end
    ed.set = math.min(nb + (ed.set - base), max);
    ed.confirm_all = false;
    reload_slot();
    cursor_to_selected();
end

-- Cancel whatever is in progress (delete questions, a not-yet-saved edit)
-- and close the editor.
function editor.cancel_close()
    ed.confirm, ed.confirm_all, ed.confirm_books = false, false, false;
    ed.confirm_del_exp, ed.confirm_del_all = false, false;
    ed.dirty = nil;     -- drop the edit that hasn't been saved yet
    ed.loaded = nil;    -- reopening loads the saved macro fresh
    ed.open[1] = false;
    ctx.msg('Editor closed.');
end

-- Returns true when the button was used by the editor.
function editor.pad(name)
    if (not editor.wants_pad()) then return false; end
    -- Keep the cursor on the page being shown.
    if (ed.cur.sec == 'grid' and page_of(ed.cur.set) ~= page_of(ed.set)) then cursor_to_selected(); end
    if (ed.cur.sec == 'del' and ed.cur.i > del_count()) then ed.cur.i = del_count(); end
    if (name == 'Up' or name == 'Down' or name == 'Left' or name == 'Right') then
        pad_move(name);
    elseif (name == 'A') then
        pad_press();
    elseif (name == 'B') then
        -- (B three times quickly is handled in xmacro.lua, for every case.)
        if (ed.confirm_all) then
            ed.confirm_all = false;
            if (ed.cur.sec == 'del') then ed.cur.i = 2; end
        else
            cursor_to_selected();
        end
    elseif (name == 'LB' or name == 'RB') then
        -- LB: Ctrl. RB: Alt, and RB again: the extra row (when it's on).
        if (name == 'RB' and ed.row == 'alt' and ctx.themes.extra_on) then ed.row = 'extra';
        else ed.row = (name == 'LB') and 'ctrl' or 'alt'; end
        ed.confirm_all = false;
        reload_slot();
    elseif ((name == 'X' or name == 'Y') and ed.row == 'extra') then
        local nx = xrows();
        ed.xpage = (ed.xpage - 1 + (name == 'X' and -1 or 1)) % nx + 1;
        reload_slot();
        cursor_to_selected();
    elseif (name == 'X' or name == 'Y') then
        pad_page(name == 'X' and -1 or 1);
    elseif (name == 'Back') then
        ed.open[1] = false;
    else
        return false;
    end
    return true;
end

-- Ashita builds differ in BeginChild's third argument: older imgui takes
-- a bool border, newer imgui (1.90+) takes ImGuiChildFlags. Try each form
-- until one is accepted. Returns true when a child was begun (EndChild is
-- then required), false if none worked (the list is drawn inline).
local child_form = nil;
-- A dropdown. While one is open, "Always on top" must not focus the
-- editor, because focusing a window closes the dropdown. Noted here
-- because IsPopupOpen doesn't see it on every imgui version.
local function begin_combo(label, preview, flags)
    local open;
    if (flags ~= nil) then open = imgui.BeginCombo(label, preview, flags); else open = imgui.BeginCombo(label, preview); end
    if (open and ctx ~= nil and ctx.themes ~= nil) then ctx.themes.popup_seen = os.clock(); end
    return open;
end

-- Tooltip for the item just drawn, unless tooltips are turned off in Settings.
local function tip(text)
    if (ctx.themes ~= nil and ctx.themes.tooltips == false) then return; end
    if (imgui.IsItemHovered()) then imgui.SetTooltip(text); end
end

-- Draws nothing: returns r after giving the item just drawn a tooltip, so
-- "if (T(imgui.Button('X'), 'help')) then" works like the plain button.
local function T(r, text)
    tip(text);
    return r;
end

-- Esc in an imgui text box puts back the text it had when you clicked in,
-- which wipes every line typed since. Keep the typed text instead: a change
-- in the same frame the box lets go can only be that revert.
local function keep_on_esc(changed, buf, before)
    if (changed and imgui.IsItemDeactivated ~= nil and imgui.IsItemDeactivated()) then
        buf[1] = before;
        return true;
    end
    return changed;
end

local function begin_child(id, height)
    local forms = {
        function () return imgui.BeginChild(id, { 0, height }, ImGuiChildFlags_Borders or ImGuiChildFlags_Border or 1); end,
        function () return imgui.BeginChild(id, { 0, height }, true); end,
        function () return imgui.BeginChild(id, { 0, height }); end,
    };
    if (child_form ~= nil) then
        if (child_form == 0) then return false; end
        forms[child_form]();
        return true;
    end
    for i, f in ipairs(forms) do
        if (pcall(f)) then child_form = i; return true; end
    end
    child_form = 0;
    return false;
end

function editor.draw()
    -- Autosave a moment after typing stops (or right away once closed).
    if (ed.dirty ~= nil and (not ed.open[1] or os.clock() - ed.dirty.at >= AUTOSAVE_DELAY)) then flush(false); end
    if (not ed.open[1] or D() == nil) then return; end
    local data = D();
    if (ed.book ~= nil and data.books[ed.book] == nil) then ed.book = nil; end
    if (ed.book == nil) then
        ed.book = is_current() and ctx.xm.book or nil;
        if (ed.book == nil or D().books[ed.book] == nil) then ed.book = sorted_books()[1]; end
    end
    sync();

    -- Resizable: drag any edge or the bottom-right corner. The size is kept with the settings.
    local th0 = ctx.themes;
    local sw = (th0 and th0.editor_w or 0) > 0 and th0.editor_w or 760;
    local sh = (th0 and th0.editor_h or 0) > 0 and th0.editor_h or 720;
    imgui.SetNextWindowSize({ sw, sh }, ImGuiCond_FirstUseEver);
    pcall(imgui.SetNextWindowSizeConstraints, { 480, 260 }, { 4000, 3000 });
    local body_err = nil;
    ed.focused = false;
    if (ctx.themes ~= nil) then pcall(ctx.themes.keep_on_top); end
    winsnap.Before('xmacro:editor');
    if (imgui.Begin('xmacro - macro editor', ed.open, ImGuiWindowFlags_None or 0)) then
      winsnap.After('xmacro:editor');
      -- Remember a new size once the mouse is let go.
      pcall(function ()
          local w, h = imgui.GetWindowSize();
          if (type(w) == 'table') then w, h = w.x or w[1], w.y or w[2]; end
          w, h = math.floor(tonumber(w) or 0), math.floor(tonumber(h) or 0);
          if (th0 ~= nil and w > 0 and h > 0 and (w ~= th0.editor_w or h ~= th0.editor_h) and not imgui.IsMouseDown(0)) then
              th0.editor_w, th0.editor_h = w, h;
              th0.save();
          end
      end);
      local fok, f = pcall(imgui.IsWindowFocused, ImGuiFocusedFlags_RootAndChildWindows or 3);
      if (not fok) then fok, f = pcall(imgui.IsWindowFocused); end
      ed.focused = fok and f == true;
      local body_ok, body_e = pcall(function ()

        -- Character -----------------------------------------------------
        local me = ctx.char_name();
        imgui.SetNextItemWidth(220);
        if (T(begin_combo('Character', ed.view or ((me ~= '' and me or 'you') .. ' (logged in)')), 'Pick whose macros to view and edit. Changes save to that character\'s file.')) then
            for i, name in ipairs(ctx.list_chars()) do
                imgui.PushID(('xm_char_%d'):format(i));
                local mine = (name == me);
                if (imgui.Selectable(mine and (name .. ' (logged in)') or name, (mine and ed.view == nil) or ed.view == name)) then
                    local was = ed.book;
                    if (mine) then
                        ed.view, ed.other = nil, nil;
                    else
                        local other = ctx.load_char(name);
                        if (other ~= nil) then ed.view, ed.other = name, other; end
                    end
                    -- Stay on the same job book (and set) if this character has it.
                    local same = nil;
                    if (was ~= nil and D() ~= nil) then
                        if (D().books[was] ~= nil) then
                            same = was;
                        else
                            for _, k in ipairs(sorted_books()) do
                                if (tostring(k):lower() == tostring(was):lower()) then same = k; break; end
                            end
                        end
                    end
                    ed.book = same;
                    if (same == nil) then ed.set, ed.slot = 1, 1; end
                    ed.confirm, ed.confirm_all, ed.confirm_books = false, false, false;
                    reload_slot();
                end
                imgui.PopID();
            end
            imgui.EndCombo();
        end
        -- Tabs: Macros (books, sets, macros, import/export) and Settings.
        imgui.SameLine();
        if (imgui.RadioButton('Macros##xm_tab_macros', ed.tab ~= 'settings')) then ed.tab = 'macros'; end
        tip('Books, sets and macros: edit, copy, paste, delete, import and export.');
        imgui.SameLine();
        if (imgui.RadioButton('Settings##xm_tab_settings', ed.tab == 'settings')) then ed.tab = 'settings'; end
        tip('Look, layout, positions, recast countdown, tooltips and other options.\nThey apply to every character.');
        if (ed.tab == 'settings') then
            imgui.Separator();
            -- Theme ----------------------------------------------------------
            imgui.SetNextItemWidth(130);
            local th = ctx.themes;
            if (T(begin_combo('Theme', th.current), 'Colours for the macro bar and this window.')) then
                for i, n in ipairs(th.names) do
                    imgui.PushID(('xm_theme_%d'):format(i));
                    if (imgui.Selectable(n, n == th.current)) then th.set(n); end
                    imgui.PopID();
                end
                imgui.EndCombo();
            end
            -- Colour of the selected (hovered) macro box on the bar.
            imgui.SameLine();
            ed.sel_use[1] = (th.sel_color ~= nil);
            if (T(imgui.Checkbox('Selected box colour##xm_sel_use', ed.sel_use), 'Use your own colour for the highlighted box on the bar.')) then
                th.sel_color = ed.sel_use[1] and { ed.sel_col[1], ed.sel_col[2], ed.sel_col[3] } or nil;
                th.save();
            end
            if (th.sel_color ~= nil) then
                ed.sel_col[1], ed.sel_col[2], ed.sel_col[3] = th.sel_color[1], th.sel_color[2], th.sel_color[3];
                imgui.SameLine();
                imgui.SetNextItemWidth(200);
                if (T(imgui.ColorEdit3('##xm_sel_col', ed.sel_col), 'Colour of the highlighted box on the bar.')) then
                    th.sel_color = { ed.sel_col[1], ed.sel_col[2], ed.sel_col[3] };
                    ed.sel_dirty = os.clock();
                end
            end
            imgui.SameLine();
            ed.on_top[1] = (th.on_top == true);
            if (imgui.Checkbox('Always on top##xm_on_top', ed.on_top)) then
                th.on_top = ed.on_top[1];
                th.save();
            end
            tip('Keeps the macro bar and this window in front of other addon windows.\nOther windows still come forward while you click, drag or type in them.');
            -- Extra row, positions, X x2 ------------------------------------
            ed.extra_on[1] = (th.extra_on == true);
            if (imgui.Checkbox('Extra row##xm_extra_on', ed.extra_on)) then
                th.extra_on = ed.extra_on[1];
                th.save();
            end
            tip('A row of 10 macros for special things (Warp Cudgel, Reraise Earring...).\nThe same in every book and set. Ctrl+Alt+1-0 runs them; tap Ctrl+Alt\nor press LB+RB to open it like a bar; click a box to run it.\nEdit it by picking "Extra row" next to Ctrl/Alt below.');
            if (th.extra_on) then
                imgui.SameLine();
                ed.extra_always[1] = (th.extra_always == true);
                if (T(imgui.Checkbox('Always show it##xm_extra_always', ed.extra_always), 'Keep the extra row on screen all the time, not just while Ctrl+Alt is held.')) then
                    th.extra_always = ed.extra_always[1];
                    th.save();
                end
            end
            -- Grey out gets its own row.
            ed.grey_out[1] = (th.grey_out == true);
            if (imgui.Checkbox('Grey out unusable macros##xm_grey', ed.grey_out)) then
                th.grey_out = ed.grey_out[1];
                th.save();
            end
            tip('Greys out a macro when none of its /item, /ja, /pet, /ma or /ws lines can be used right now\n(no item, recast not ready, not enough MP or TP). One usable line keeps it active.');
            -- Spell tiers: Cure IV drops to Cure III, II, Cure when it can't be cast.
            do
                local d_ = D();
                local tb = { d_ ~= nil and d_.tier_down ~= false };
                if (d_ ~= nil and imgui.Checkbox('Use the next spell tier down##xm_tiers', tb)) then
                    if (tb[1]) then d_.tier_down = nil; else d_.tier_down = false; end
                    SAVE();
                end
                tip('When a macro\'s spell can\'t be cast right now (not learned, level, MP or recast), cast the\nnext tier down you can: Cure IV, then Cure III, Cure II, Cure (Utsusemi: Ni, then Ichi).\nThe tier written in the macro is the highest it uses. Same as /xm tiers on|off.');
            end
            -- Skillchain notice: a small line naming a skillchain on your target.
            ed.sc_notice[1] = (th.sc_notice == true);
            if (imgui.Checkbox('Skillchain notice##xm_scn', ed.sc_notice)) then
                th.sc_notice = ed.sc_notice[1];
                th.save();
            end
            tip('A small line with no box that names a skillchain that just happened on your target,\nwith the elements that can burst it and the weapon skill timer. It fades out when the\nwindows close and stays on top of every window. You can drag it while the editor is open and it shows.');
            if (th.sc_notice) then
                imgui.SameLine();
                imgui.Text('  Size:');
                for _, o in ipairs({ { 'Small', 1.2 }, { 'Medium', 1.6 }, { 'Large', 2.0 }, { 'Huge', 2.6 } }) do
                    imgui.SameLine();
                    if (T(imgui.RadioButton(o[1] .. '##xm_scs', math.abs((th.sc_scale or 2.0) - o[2]) < 0.05), 'How big the skillchain notice\'s text is.')) then
                        th.sc_scale = o[2];
                        th.save();
                    end
                end
                imgui.SameLine();
                if (T(imgui.Button('Test##xm_scn_test'), 'Shows a sample notice for 10 seconds (or /xm scnotice test). Drag it to move it.')) then
                    if (ctx.sc_test ~= nil) then ctx.sc_test(); end
                end
            end
            -- Recast countdown: a number in a circle on macros waiting for a recast.
            ed.recast[1] = (th.recast == true);
            if (imgui.Checkbox('Recast countdown##xm_recast', ed.recast)) then
                th.recast = ed.recast[1];
                th.save();
            end
            tip('Shows how long until a macro can be used again, in a small circle on its box\n(seconds, then minutes like "3m"). Only on macros that are waiting for a spell,\nability, Ready charge or gear recast.');
            if (th.recast) then
                imgui.SameLine();
                imgui.SetNextItemWidth(120);
                if (T(begin_combo('Where##xm_recast_pos', th.RECAST_POS_NAMES[th.recast_pos] or th.recast_pos), 'Which corner of the macro box the countdown circle sits in.')) then
                    for _, p in ipairs(th.RECAST_POS) do
                        if (imgui.Selectable(th.RECAST_POS_NAMES[p] .. '##xm_rp_' .. p, th.recast_pos == p)) then
                            th.recast_pos = p;
                            th.save();
                        end
                    end
                    imgui.EndCombo();
                end
                imgui.SameLine();
                local SIZES = { 'Small', 'Medium', 'Large' };
                imgui.SetNextItemWidth(90);
                if (T(begin_combo('Size##xm_recast_size', SIZES[th.recast_size] or 'Medium'), 'How big the countdown circle is.')) then
                    for i, n in ipairs(SIZES) do
                        if (imgui.Selectable(n .. '##xm_rs_' .. i, th.recast_size == i)) then
                            th.recast_size = i;
                            th.save();
                        end
                    end
                    imgui.EndCombo();
                end
                imgui.SameLine();
                local rc = th.recast_color;
                ed.recast_col[1], ed.recast_col[2], ed.recast_col[3] = rc[1], rc[2], rc[3];
                imgui.SetNextItemWidth(200);
                if (T(imgui.ColorEdit3('Circle colour##xm_recast_col', ed.recast_col), 'Colour of the countdown circle.')) then
                    th.recast_color = { ed.recast_col[1], ed.recast_col[2], ed.recast_col[3] };
                    ed.sel_dirty = os.clock();
                end
            end
            -- Keep every character's macros the same.
            local sync_box = { th.sync == true or ed.sync_confirm == true };
            if (imgui.Checkbox("Keep all characters' macros the same##xm_sync", sync_box)) then
                if (sync_box[1]) then
                    ed.sync_confirm = true;
                else
                    ed.sync_confirm = false;
                    if (ctx.sync_off ~= nil) then ctx.sync_off(); end
                end
            end
            tip("Any change to one character's macros (books, sets, extra row) is copied to every other character.\nEach character keeps its own settings, like chat delay and auto waits.");
            if (ed.sync_confirm) then
                local from = ed.view or ctx.char_name();
                imgui.TextColored({ 1.0, 0.8, 0.3, 1.0 }, ("This replaces every other character's macros with %s's. Their old files are kept as .presync.bak."):format(from));
                if (T(imgui.Button(('Yes, copy %s to everyone##xm_sync_yes'):format(from)), 'Copies this character\'s macros to every other character, then keeps them the same.')) then
                    pcall(flush, false);
                    ed.sync_confirm = false;
                    if (ctx.sync_on ~= nil) then ctx.sync_on(from, D()); end
                end
                imgui.SameLine();
                if (T(imgui.Button('Cancel##xm_sync_no'), 'Don\'t turn it on.')) then ed.sync_confirm = false; end
            end
            -- Keep every character's own settings the same.
            local ss_box = { th.sync_settings == true or ed.ssync_confirm == true };
            if (imgui.Checkbox("Keep all characters' settings the same##xm_ssync", ss_box)) then
                if (ss_box[1]) then
                    ed.ssync_confirm = true;
                else
                    ed.ssync_confirm = false;
                    if (ctx.sync_settings_off ~= nil) then ctx.sync_settings_off(); end
                end
            end
            tip("Each character has its own settings: everything on this tab, plus chat delay, auto waits,\nCtrl+R reply, skillchain markers and the rest. Tick this to give all your characters the same settings,\nso a change on one changes them all. Untick it to let each character change its own again.");
            if (ed.ssync_confirm) then
                local from = ed.view or ctx.char_name();
                imgui.TextColored({ 1.0, 0.8, 0.3, 1.0 }, ("This replaces every other character's settings with %s's. Their macros aren't touched."):format(from));
                if (T(imgui.Button(('Yes, copy %s\'s settings to everyone##xm_ssync_yes'):format(from)), 'Copies these settings to every other character, then keeps them the same.')) then
                    pcall(flush, false);
                    ed.ssync_confirm = false;
                    if (ctx.sync_settings_on ~= nil) then ctx.sync_settings_on(from, D()); end
                end
                imgui.SameLine();
                if (T(imgui.Button('Cancel##xm_ssync_no'), 'Don\'t turn it on.')) then ed.ssync_confirm = false; end
            end
            -- Label first, then its box: "Bar position:  X [  ]  Y [  ]".
            local function pos_input(label, id, key)
                imgui.SameLine();
                imgui.Text(label);
                imgui.SameLine();
                imgui.SetNextItemWidth(95);
                local buf = { th[key] };
                if (T(imgui.InputInt('##' .. id, buf, 10), 'Screen position in pixels. Changes save a moment after you stop typing.')) then
                    th[key] = math.max(0, math.min(7680, buf[1]));
                    ed.pos_dirty = os.clock();
                end
            end
            imgui.Text('Bar position:      ');
            pos_input('X', 'xm_bx', 'bar_x');
            pos_input('Y', 'xm_by', 'bar_y');
            imgui.SameLine();
            if (T(imgui.Button((ed.preview_bar and 'Hide preview' or 'Preview bar') .. '##xm_showpos'), 'Shows the bar (and extra row) where it will appear, so you can line it up.')) then ed.preview_bar = not ed.preview_bar; end
            if (th.extra_on) then
                imgui.Text('Extra row position:');
                pos_input('X', 'xm_ex', 'extra_x');
                pos_input('Y', 'xm_ey', 'extra_y');
            end
            if (th.sc_notice) then
                imgui.Text('Skillchain notice position:');
                pos_input('X', 'xm_nx', 'sc_x');
                pos_input('Y', 'xm_ny', 'sc_y');
                imgui.SameLine();
                imgui.TextDisabled('(or Shift+drag it)');
            end
            if (ed.pos_dirty ~= nil and os.clock() - ed.pos_dirty > 0.6) then ed.pos_dirty = nil; th.save(); end
            -- Save the colour once you stop dragging it.
            if (ed.sel_dirty ~= nil and os.clock() - ed.sel_dirty > 0.6) then ed.sel_dirty = nil; th.save(); end

            -- Layout ---------------------------------------------------------
            -- Macros per row and sets shown at once, for the bar and this editor.
            local cols, per = th.cols or 10, th.sets_shown or 2;
            imgui.Text('Layout:');
            imgui.SameLine();
            imgui.SetNextItemWidth(110);
            local c_buf = { cols };
            if (T(imgui.InputInt('Macros per row##xm_cols', c_buf), 'How many macros go on each row of the bar and this editor. A set has 10 (keys 1-0); past 10, sets sit side by side (20 = two sets on one row).')) then th.set_layout(c_buf[1], nil); end
            imgui.SameLine();
            imgui.SetNextItemWidth(110);
            local s_buf = { per };
            if (T(imgui.InputInt('Sets shown##xm_sets', s_buf), 'How many sets show at once on the bar and in this editor.')) then th.set_layout(nil, s_buf[1]); end
            if (th.extra_on) then
                -- Extra rows: how many, and macros per line (like the Ctrl/Alt layout).
                imgui.Text('Extra rows:');
                imgui.SameLine();
                local xr_buf = { th.extra_rows or 1 };
                imgui.SetNextItemWidth(95);
                if (T(imgui.InputInt('Rows##xm_xrows', xr_buf), 'How many extra rows there are. Up/Down on the extra row moves between them.')) then th.set_extra_layout(xr_buf[1], nil); end
                imgui.SameLine();
                local xc_buf = { th.extra_cols or 10 };
                imgui.SetNextItemWidth(95);
                if (T(imgui.InputInt('Macros per row##xm_xcols', xc_buf), 'How many macros go on each line of the extra rows. Each extra row has 10; past 10, extra rows sit side by side.')) then th.set_extra_layout(nil, xc_buf[1]); end
            end
            -- Sets per book: the number for every book. A book's own number
            -- (Macros tab, next to the sets) wins over it.
            imgui.Text('Sets per book:');
            imgui.SameLine();
            imgui.SetNextItemWidth(110);
            local d_ = D();
            local all_buf = { (d_ and tonumber(d_.sets)) or 10 };
            if (d_ ~= nil and T(imgui.InputInt('Every book##xm_allsets', all_buf), 'How many sets every book has. A book with its own number (Macros tab, "Sets in this book") uses that instead. Lowering it only hides the sets past it; their macros stay.')) then
                d_.sets = math.max(1, math.min(999, math.floor(all_buf[1])));
                SAVE();
            end

            -- Sharing with other xmacro players ------------------------------
            local pend2 = ctx.share_pending and ctx.share_pending() or nil;
            if (pend2 ~= nil) then
                imgui.TextColored({ 0.4, 1.0, 0.5, 1.0 }, ('%s shared %d macro%s with you%s.'):format(pend2.from, pend2.s.count,
                    pend2.s.count == 1 and '' or 's', pend2.s.book and (' (book ' .. pend2.s.book .. ')') or ''));
                imgui.SameLine();
                if (T(imgui.Button('Accept##xm_sh_acc2'), 'Adds the shared macros. They never replace yours.')) then ctx.share_accept(); end
                imgui.SameLine();
                if (T(imgui.Button('Decline##xm_sh_dec2'), 'Ignore the shared macros.')) then ctx.share_decline(); end
            end
            if (ctx.share_copy ~= nil and imgui.CollapsingHeader('Share with another xmacro player')) then
                imgui.TextDisabled('A share code is text you can paste anywhere (Discord, a tell, a file). Sending by tell needs them online with xmacro loaded.');
                imgui.TextDisabled(('Shares what is picked on the Macros tab: book %s, %s, slot %d.'):format(tostring(ed.book),
                    ed.row == 'extra' and 'extra row' or ('set %d %s'):format(ed.set, ed.row == 'alt' and 'Alt' or 'Ctrl'), ed.slot or 1));
                imgui.Text('Copy share code:');
                imgui.SameLine();
                if (T(imgui.Button('This macro##xm_sh_cm'), 'Copies a share code for this macro to the clipboard.')) then ctx.share_copy('macro'); end
                if (ed.row ~= 'extra') then
                    imgui.SameLine();
                    if (T(imgui.Button(('Set %d##xm_sh_cs'):format(ed.set)), 'Copies a share code for this set to the clipboard.')) then ctx.share_copy('set'); end
                    imgui.SameLine();
                    if (T(imgui.Button('Whole book##xm_sh_cb'), 'Copies a share code for the whole book to the clipboard.')) then ctx.share_copy('book'); end
                end
                imgui.SameLine();
                if (imgui.Button('Paste share code##xm_sh_paste')) then ctx.share_paste(); end
                tip('Adds the macros from a share code on your clipboard.\nThey go into a "(shared)" book and never replace your own macros.');
                imgui.SetNextItemWidth(140);
                imgui.InputText('Player##xm_sh_to', ed.share_to, 16);
                tip('The player to send to by tell. They need xmacro too.');
                imgui.SameLine();
                if (T(imgui.Button('Send this macro##xm_sh_sm'), 'Sends this macro to the player by tell.')) then ctx.share_send('macro', ed.share_to[1]); end
                if (ed.row ~= 'extra') then
                    imgui.SameLine();
                    if (T(imgui.Button(('Send set %d##xm_sh_ss'):format(ed.set)), 'Sends this set to the player by tell.')) then ctx.share_send('set', ed.share_to[1]); end
                end
                local busy = ctx.share_busy();
                if (busy ~= nil) then
                    imgui.SameLine();
                    imgui.TextDisabled(('Sending to %s %d/%d...'):format(busy.to, busy.i - 1, #busy.pieces));
                end
            end
            -- Auto-translate phrase finder --------------------------------
            if (imgui.CollapsingHeader('Auto-translate phrases')) then
                imgui.SetNextItemWidth(220);
                imgui.InputText('Search##xm_at_search', ed.at_search, 64);
                tip('Search the auto-translate phrases.');
                imgui.SameLine();
                imgui.SetNextItemWidth(200);
                local cat_label = 'All categories';
                local cat_list = ctx.at.categories();
                for _, c in ipairs(cat_list) do
                    if (c[1] == ed.at_cat) then cat_label = c[2]; end
                end
                if (T(begin_combo('##xm_at_cat', cat_label), 'Only show one category of phrases.')) then
                    if (imgui.Selectable('All categories', ed.at_cat == nil)) then ed.at_cat = nil; end
                    for i, c in ipairs(cat_list) do
                        imgui.PushID(('xm_at_cat_%d'):format(i));
                        if (imgui.Selectable(c[2], c[1] == ed.at_cat)) then ed.at_cat = c[1]; end
                        imgui.PopID();
                    end
                    imgui.EndCombo();
                end
                imgui.TextDisabled('Click a phrase to copy its {tag}, then press Ctrl+V in a macro\'s lines box on the Macros tab.');
                local found = ctx.at.search(ed.at_search[1], ed.at_cat, 200);
                local in_child = begin_child('xm_at_list', 160);
                for i, e in ipairs(found) do
                    if (not in_child and i > 25) then break; end
                    imgui.PushID(('xm_at_%d'):format(i));
                    if (T(imgui.Selectable(e[1], false), 'Click to copy this phrase\'s {tag}, then paste it into a macro line.')) then
                        local tag = '{' .. e[1] .. '}';
                        local ok = pcall(imgui.SetClipboardText, tag);
                        if (ok) then
                            ctx.msg(('Copied %s. Press Ctrl+V in the lines box to paste it.'):format(tag));
                        else
                            -- No clipboard: add it to the end of the lines instead.
                            ed.lines[1] = ed.lines[1] .. tag;
                        end
                    end
                    imgui.PopID();
                end
                if (#found == 0) then imgui.TextDisabled('No phrases match.'); end
                if (in_child) then imgui.EndChild(); end
            end
            -- Tooltips on or off (this setting's own tooltip always shows).
            local tt = { th.tooltips ~= false };
            if (imgui.Checkbox('Show tooltips##xm_tooltips', tt)) then th.tooltips = tt[1]; th.save(); end
            if (imgui.IsItemHovered()) then imgui.SetTooltip('Shows a short help box when the mouse is over a button or box in this window.'); end
            return;
        end
        if (not is_current()) then
            imgui.TextColored({ 1.0, 0.8, 0.3, 1.0 }, 'Editing another character. Changes save to their file.');
        end
        imgui.Separator();

        -- Books ---------------------------------------------------------
        imgui.SetNextItemWidth(220);
        if (T(begin_combo('Book', ed.book ~= nil and tostring(ed.book) or '(no books yet)'), 'The book you\'re editing. Books keep the order they were made or imported in.')) then
            for i, k in ipairs(sorted_books()) do
                imgui.PushID(('xm_book_%d'):format(i));
                if (imgui.Selectable(('%d. %s'):format(i, tostring(k)), k == ed.book)) then select_book(k); end
                imgui.PopID();
            end
            imgui.EndCombo();
        end
        if (ed.book ~= nil) then
            imgui.SameLine();
            if (is_current()) then
                if (T(imgui.Button('Use this book now'), 'Makes this book and set the ones the macro bar uses right now.')) then
                    ctx.xm.book = ed.book;
                    ctx.xm.set  = ed.set;
                    ctx.save_state();
                end
                imgui.SameLine();
            end
            -- Export (works for whichever character is picked in the list).
            local who = ed.view or ((ctx.char_name() ~= '') and ctx.char_name() or nil);
            local whose = who and (who .. '\'s') or 'your';
            if (T(imgui.Button('Export this book'), 'Saves this book as a readable .txt and a .lua file in addons\\xmacro\\exports.')) then
                ctx.export(ed.book, D(), ed.view);
                ed.imp_files = ctx.list_exports();
            end
            imgui.SameLine();
            if (T(imgui.Button('Export all books'), ('Saves all %s books as a readable .txt and a .lua file in addons\\xmacro\\exports.'):format(whose))) then
                ctx.export(nil, D(), ed.view);
                ed.imp_files = ctx.list_exports();
            end
            -- Second row: deleting books.
            if (ed.confirm_books) then
                if (T(imgui.Button('Really delete ALL books?'), 'Deletes every book for this character. This can\'t be undone.')) then
                    data.books = {};
                    data.book_order = {};
                    data.jobs = {};
                    if (is_current()) then ctx.xm.book = nil; end
                    SAVE();
                    ed.confirm_books = false;
                    select_book(nil);
                end
                imgui.SameLine();
                if (T(imgui.Button('Cancel##xm_cancel_books'), 'Keep the books.')) then ed.confirm_books = false; end
            elseif (not ed.confirm) then
                if (T(imgui.Button('Delete selected book'), 'Deletes the book shown above (asks first).')) then ed.confirm = true; end
                imgui.SameLine();
                if (T(imgui.Button('Delete all books'), 'Deletes every book (asks first).')) then ed.confirm_books = true; end
                imgui.SameLine();
                if (T(imgui.Button(ed.multi and 'Close book list##xm_multi' or 'Delete several books##xm_multi'), 'Tick several books and delete them together.')) then
                    ed.multi = not ed.multi;
                    ed.multi_pick, ed.multi_confirm = {}, false;
                end
            else
                if (T(imgui.Button('Really delete ' .. tostring(ed.book) .. '?'), 'Deletes this book. This can\'t be undone.')) then
                    data.books[ed.book] = nil;
                    for j, b in pairs(data.jobs or {}) do
                        if (b == ed.book) then data.jobs[j] = nil; end
                    end
                    if (is_current() and ctx.xm.book == ed.book) then ctx.xm.book = BL()[1]; end
                    SAVE();
                    select_book(sorted_books()[1]);
                end
                imgui.SameLine();
                if (T(imgui.Button('Cancel##xm_cancel_book'), 'Keep the book.')) then ed.confirm = false; end
            end
        end

        -- Delete several books: tick them, then delete them together.
        if (ed.multi and ed.book ~= nil) then
            ed.multi_pick = ed.multi_pick or {};
            local list = sorted_books();
            local n_picked = 0;
            for _, k in ipairs(list) do if (ed.multi_pick[k]) then n_picked = n_picked + 1; end end
            imgui.Text(('Tick the books to delete (%d picked):'):format(n_picked));
            imgui.SameLine();
            if (T(imgui.SmallButton('All##xm_multi_all'), 'Tick every book.')) then for _, k in ipairs(list) do ed.multi_pick[k] = true; end end
            imgui.SameLine();
            if (T(imgui.SmallButton('None##xm_multi_none'), 'Untick every book.')) then ed.multi_pick = {}; ed.multi_confirm = false; end
            local open_child = begin_child('##xm_multi_list', math.min(220, 26 + 24 * math.ceil(#list / 3)));
            if (open_child) then
                if (imgui.Columns ~= nil) then pcall(imgui.Columns, 3, 'xm_multi_cols', false); end
                for i, k in ipairs(list) do
                    local box = { ed.multi_pick[k] == true };
                    if (T(imgui.Checkbox(('%s##xm_multi_%d'):format(tostring(k), i), box), 'Tick to delete this book with the others.')) then
                        ed.multi_pick[k] = box[1] or nil;
                        ed.multi_confirm = false;
                    end
                    if (imgui.NextColumn ~= nil) then pcall(imgui.NextColumn); end
                end
                if (imgui.Columns ~= nil) then pcall(imgui.Columns, 1); end
                imgui.EndChild();
            end
            if (n_picked > 0) then
                if (not ed.multi_confirm) then
                    if (T(imgui.Button(('Delete %d picked book%s##xm_multi_del'):format(n_picked, n_picked == 1 and '' or 's')), 'Deletes the ticked books (asks first).')) then ed.multi_confirm = true; end
                else
                    if (T(imgui.Button(('Really delete %d book%s?##xm_multi_yes'):format(n_picked, n_picked == 1 and '' or 's')), 'Deletes the ticked books. This can\'t be undone.')) then
                        for k in pairs(ed.multi_pick) do
                            data.books[k] = nil;
                            for j, b in pairs(data.jobs or {}) do
                                if (b == k) then data.jobs[j] = nil; end
                            end
                            if (type(data.game_books) == 'table') then data.game_books[k] = nil; end
                        end
                        if (is_current() and (ctx.xm.book == nil or data.books[ctx.xm.book] == nil)) then ctx.xm.book = BL()[1]; end
                        SAVE();
                        ed.multi_pick, ed.multi_confirm = {}, false;
                        if (data.books[ed.book] == nil) then select_book(sorted_books()[1]); end
                    end
                    imgui.SameLine();
                    if (T(imgui.Button('Cancel##xm_multi_no'), 'Keep the books.')) then ed.multi_confirm = false; end
                end
            end
        end

        imgui.SetNextItemWidth(220);
        imgui.InputText('##bookname', ed.book_name, 32);
        tip('Type a name here, then press New book or Rename book.');
        imgui.SameLine();
        if (T(imgui.Button('New book'), 'Makes an empty book with the name in the box.')) then
            local n = ed.book_name[1]:gsub('^%s+', ''):gsub('%s+$', '');
            if (n == '') then
                ctx.err('Type a name for the new book first.');
            elseif (data.books[n] ~= nil) then
                ctx.err('There is already a book called ' .. n .. '.');
            else
                data.books[n] = {};
                local order = BL();
                for i, k in ipairs(order) do
                    if (k == n) then table.remove(order, i); break; end
                end
                table.insert(order, n);
                SAVE();
                select_book(n);
            end
        end
        if (ed.book ~= nil) then
            imgui.SameLine();
            if (T(imgui.Button('Rename book'), 'Renames this book to the name in the box.')) then
                local n = ed.book_name[1]:gsub('^%s+', ''):gsub('%s+$', '');
                if (n ~= '' and data.books[n] == nil) then
                    local order = BL();
                    for i, k in ipairs(order) do
                        if (k == ed.book) then order[i] = n; end
                    end
                    data.books[n] = data.books[ed.book];
                    data.books[ed.book] = nil;
                    if (type(data.book_sets) == 'table') then
                        data.book_sets[n], data.book_sets[ed.book] = data.book_sets[ed.book], nil;
                    end
                    if (data.game_books ~= nil and data.game_books[ed.book]) then
                        data.game_books[n] = true;
                        data.game_books[ed.book] = nil;
                    end
                    for j, b in pairs(data.jobs or {}) do
                        if (b == ed.book) then data.jobs[j] = n; end
                    end
                    if (data.default_book == ed.book) then data.default_book = n; end
                    if (is_current() and ctx.xm.book == ed.book) then ctx.xm.book = n; end
                    SAVE();
                    select_book(n);
                else
                    ctx.err('Type a new, unused name in the box first.');
                end
            end
            -- Copy and paste whole books (also between characters: copy, pick
            -- another character at the top, then paste).
            imgui.SameLine();
            if (T(imgui.Button('Copy book'), 'Copies the whole book, every set, so you can paste it over another book or as a new one.')) then
                ed.book_clip = { name = ed.book, sets = copy(data.books[ed.book]),
                                 count = type(data.book_sets) == 'table' and data.book_sets[ed.book] or nil };
                ctx.msg(('Copied book %s. Press Paste book to put it over another book or as a new one.'):format(tostring(ed.book)));
            end
            if (ed.book_clip ~= nil) then
                imgui.SameLine();
                if (T(imgui.Button(ed.paste_open and 'Close paste##xm_bpaste' or ('Paste book (%s)##xm_bpaste'):format(ed.book_clip.name)), 'Paste the copied book here.')) then
                    ed.paste_open = not ed.paste_open;
                    ed.paste_new, ed.paste_confirm = false, false;
                    ed.paste_name = { ed.book };
                end
            end
            if (ed.paste_open and ed.book_clip ~= nil) then
                local clip = ed.book_clip;
                ed.paste_name = ed.paste_name or { ed.book };
                if (T(imgui.RadioButton(('Paste over %s##xm_bp_over'):format(tostring(ed.book)), not ed.paste_new), 'Replace the book you\'re on with the copied one.')) then
                    ed.paste_new, ed.paste_confirm = false, false;
                    ed.paste_name[1] = ed.book;
                end
                imgui.SameLine();
                if (T(imgui.RadioButton('Paste as a new book##xm_bp_new', ed.paste_new == true), 'Add the copied book as a new book.')) then
                    ed.paste_new, ed.paste_confirm = true, false;
                    local n = clip.name;
                    if (data.books[n] ~= nil) then n = n .. ' copy'; end
                    ed.paste_name[1] = n;
                end
                imgui.SetNextItemWidth(220);
                if (T(imgui.InputText(ed.paste_new and 'Name of the new book##xm_bp_name' or 'Book name (keep it, or type a new one)##xm_bp_name', ed.paste_name, 32), 'Keep the name, or type a new one.')) then
                    ed.paste_confirm = false;
                end
                if (not ed.paste_new) then
                    imgui.SameLine();
                    if (T(imgui.SmallButton(('Use %s##xm_bp_usename'):format(clip.name)), 'Name the book after the copied one.')) then ed.paste_name[1] = clip.name; ed.paste_confirm = false; end
                end
                local n = tostring(ed.paste_name[1] or ''):gsub('^%s+', ''):gsub('%s+$', '');
                local clash = n ~= '' and data.books[n] ~= nil and (ed.paste_new or n ~= ed.book);
                if (n == '') then
                    imgui.TextDisabled('Type a book name.');
                elseif (clash) then
                    imgui.TextDisabled(('There is already a book called %s. Pick another name.'):format(n));
                elseif (ed.paste_new) then
                    if (T(imgui.Button(('Paste as new book %s##xm_bp_go'):format(n)), 'Adds the copied book with this name.')) then
                        data.books[n] = copy(clip.sets) or {};
                        if (clip.count ~= nil) then data.book_sets = data.book_sets or {}; data.book_sets[n] = clip.count; end
                        local order = BL();
                        for i, k in ipairs(order) do
                            if (k == n) then table.remove(order, i); break; end
                        end
                        table.insert(order, n);
                        SAVE();
                        ed.paste_open = false;
                        select_book(n);
                    end
                elseif (not ed.paste_confirm) then
                    local label = (n == ed.book) and ('Replace %s with %s'):format(tostring(ed.book), clip.name)
                                                 or ('Replace %s with %s and rename it %s'):format(tostring(ed.book), clip.name, n);
                    if (T(imgui.Button(label .. '##xm_bp_go'), 'Replaces every set in this book with the copied book (asks first).')) then ed.paste_confirm = true; end
                else
                    if (T(imgui.Button(('Really replace every set in %s?##xm_bp_yes'):format(tostring(ed.book))), 'Replaces this book. This can\'t be undone.')) then
                        local old = ed.book;
                        data.books[old] = nil;
                        data.books[n] = copy(clip.sets) or {};
                        data.book_sets = data.book_sets or {};
                        data.book_sets[old], data.book_sets[n] = nil, clip.count;
                        if (n ~= old) then
                            local order = BL();
                            for i, k in ipairs(order) do
                                if (k == old) then order[i] = n; end
                            end
                            if (data.game_books ~= nil and data.game_books[old]) then
                                data.game_books[n] = true;
                                data.game_books[old] = nil;
                            end
                            for j, b in pairs(data.jobs or {}) do
                                if (b == old) then data.jobs[j] = n; end
                            end
                            if (data.default_book == old) then data.default_book = n; end
                            if (is_current() and ctx.xm.book == old) then ctx.xm.book = n; end
                        end
                        SAVE();
                        ed.paste_open, ed.paste_confirm = false, false;
                        select_book(n);
                    end
                    imgui.SameLine();
                    if (T(imgui.Button('Cancel##xm_bp_no'), 'Don\'t paste.')) then ed.paste_confirm = false; end
                end
            end
            -- Job link
            local job = is_current() and ctx.job_abbr() or nil;
            if (job ~= nil) then
                data.jobs = data.jobs or {};
                local linked = { data.jobs[job] == ed.book };
                if (T(imgui.Checkbox(('Switch to this book when I change to %s'):format(job), linked), 'When you change to this job, the bar switches to this book by itself.')) then
                    data.jobs[job] = linked[1] and ed.book or nil;
                    SAVE();
                end
            end
        end

        if (ed.book == nil) then
            imgui.Text('Make a book to start, or import your game macros below.');
        else
            imgui.Separator();

            local th = ctx.themes;
            local cols, per = th.cols or 10, th.sets_shown or 2;


            -- Set and bar ---------------------------------------------------
            -- Same layout as the bar: pick Ctrl or Alt, then a page of sets.
            imgui.Text('Bar:');
            imgui.SameLine();
            if (T(imgui.RadioButton('Ctrl##xm_bar_ctrl', ed.row == 'ctrl'), 'Edit the Ctrl bar\'s macros.')) then ed.row = 'ctrl'; reload_slot(); end
            imgui.SameLine();
            if (T(imgui.RadioButton('Alt##xm_bar_alt', ed.row == 'alt'), 'Edit the Alt bar\'s macros.')) then ed.row = 'alt'; reload_slot(); end
            if (th.extra_on) then
                imgui.SameLine();
                if (T(imgui.RadioButton('Extra row##xm_bar_extra', ed.row == 'extra'), 'Edit the extra row (the same in every book and set).')) then ed.row = 'extra'; reload_slot(); end
            elseif (ed.row == 'extra') then
                ed.row = 'ctrl'; reload_slot();
            end
            imgui.SameLine();
            imgui.Text(ed.row == 'extra' and '   (same in every book and set)' or '   Sets:');
            local base = ed.set - ((ed.set - 1) % per);
            for b = 1, (ed.row == 'extra') and 0 or nsets(), per do
                imgui.SameLine();
                imgui.PushID(('xm_page_%d'):format(b));
                local top = math.min(b + per - 1, nsets());
                local label = (top > b) and ('%d-%d'):format(b, top) or tostring(b);
                if (T(imgui.RadioButton(label, base == b), 'Show these sets.')) then
                    -- Keep the same position within the page.
                    ed.set = math.min(b + (ed.set - base), nsets());
                    ed.confirm_all = false;
                    reload_slot();
                end
                imgui.PopID();
            end
            if (ed.row ~= 'extra') then
                -- This book's own number of sets (0 = the number for every book).
                local d_ = D();
                local own = (type(d_.book_sets) == 'table' and tonumber(d_.book_sets[ed.book])) or 0;
                imgui.SameLine();
                imgui.SetNextItemWidth(100);
                local bs_buf = { own };
                local all = tonumber(d_.sets) or 10;
                if (T(imgui.InputInt('Sets in this book##xm_booksets', bs_buf), ('How many sets this book has. 0 uses the number for every book (Settings tab, now %d). Lowering it only hides the sets past it; their macros stay.'):format(all))) then
                    local n = math.max(0, math.min(999, math.floor(bs_buf[1])));
                    d_.book_sets = d_.book_sets or {};
                    d_.book_sets[ed.book] = (n > 0) and n or nil;
                    if (ed.set > nsets()) then ed.set = nsets(); reload_slot(); end
                    SAVE();
                end
                if (own == 0) then imgui.SameLine(); imgui.TextDisabled(('(every book: %d)'):format(all)); end
            end

            local book = D().books[ed.book];
            local extra = (ed.row == 'extra');
            local bar_prefix = extra and 'C+A' or (ed.row == 'ctrl') and 'Ctrl' or 'Alt';
            local nx, xc = xrows();
            if (extra and ed.xpage > nx) then ed.xpage = 1; end
            local gcols = extra and xc or cols;
            -- The same layout as the bar: groups of 10 (sets, or extra rows) in
            -- lines of gcols; past 10 per line they sit side by side.
            local groups = extra and nx or math.max(1, math.min(per, nsets() - base + 1));
            local g = th.grid(gcols, groups);
            for row = 0, g.nrows - 1 do
                local line = g.map[row] or {};
                local lead = line[0];
                -- Start of a line: the set's label, or blank space to line up.
                local lk = lead and lead[1] or 1;
                imgui.Text((lead ~= nil and lead[2] == 1) and (extra and ('Extra %d'):format(lk) or ('Set %2d'):format(base + lk - 1)) or '       ');
                for col = 0, g.ncols - 1 do
                    local cellk = line[col];
                    if (cellk == nil) then break; end
                    local r, i = cellk[1], cellk[2];
                    local set_no = extra and r or (base + r - 1);
                    local t;
                    if (extra) then t = xrow_tbl(D(), r, false);
                    else t = book and book[set_no] and book[set_no][ed.row] or nil; end
                    -- Side by side, a set that starts mid-line says which it is.
                    local first_tag = (g.flow and i == 1 and col > 0) and (extra and ('X%d '):format(r) or ('S%d '):format(set_no)) or '';
                    imgui.SameLine();
                    local m = t and ctx.normalize(t[i]) or nil;
                    local label = m and (m.name ~= '' and ctx.at.to_tags(m.name) or '(no name)') or '';
                    local sel = (set_no == (extra and ed.xpage or ed.set) and i == ed.slot);
                    local here = editor.wants_pad() and ed.cur.sec == 'grid' and ed.cur.set == set_no and ed.cur.slot == i;
                    if (here) then
                        imgui.PushStyleColor(ImGuiCol_Button, CUR);
                        imgui.PushStyleColor(ImGuiCol_ButtonHovered, CUR_H);
                    elseif (sel) then
                        local sc_ = ctx.themes.sel_color;
                        if (sc_ ~= nil) then
                            imgui.PushStyleColor(ImGuiCol_Button, { sc_[1] * 0.8, sc_[2] * 0.8, sc_[3] * 0.8, 1.0 });
                            imgui.PushStyleColor(ImGuiCol_ButtonHovered, { sc_[1], sc_[2], sc_[3], 1.0 });
                        else
                            imgui.PushStyleColor(ImGuiCol_Button, { 0.60, 0.38, 0.15, 1.0 });
                            imgui.PushStyleColor(ImGuiCol_ButtonHovered, { 0.70, 0.45, 0.20, 1.0 });
                        end
                    elseif (m ~= nil and m.color ~= nil) then
                        local c = m.color;
                        imgui.PushStyleColor(ImGuiCol_Button, { c[1] * 0.75, c[2] * 0.75, c[3] * 0.75, 1.0 });
                        imgui.PushStyleColor(ImGuiCol_ButtonHovered, { c[1], c[2], c[3], 1.0 });
                    end
                    local pushed = here or sel or (m ~= nil and m.color ~= nil);
                    imgui.PushID(('xm_edit_%d_%d'):format(r, i));
                    if (T(imgui.Button(('%s\n%s%s%s'):format(label, first_tag, bar_prefix, KEYS[i]), { 82, 40 }), 'Click to edit this macro.')) then
                        if (extra) then ed.xpage = set_no; else ed.set = set_no; end
                        ed.slot = i;
                        ed.confirm_all = false;
                        reload_slot();
                        cursor_to_selected();
                    end
                    imgui.PopID();
                    if (pushed) then imgui.PopStyleColor(2); end
                end
            end
            -- Delete buttons for the macros, right under the slots.
            if (pad_btn(extra and ('Delete selected macro (Extra %d, %s)'):format(ed.xpage, KEYS[ed.slot])
                            or ('Delete selected macro (Set %d %s%s)'):format(ed.set, bar_prefix, KEYS[ed.slot]), 'del', 1)) then clear_slot(); end
            tip('Clears the picked macro.');
            if (extra) then
                -- no sets to delete on the extra row
            elseif (not ed.confirm_all) then
                imgui.SameLine();
                if (T(pad_btn(('Delete all %s macros in set %d'):format(del_which_name(), ed.set), 'del', 2), 'Clears every macro in this set on the bars picked next to it (asks first).')) then ed.confirm_all = true; end
                -- Which bars: both, Ctrl only or Alt only.
                for _, w in ipairs({ 'both', 'ctrl', 'alt' }) do
                    imgui.SameLine();
                    local lbl = (w == 'both') and 'Ctrl and Alt' or (w == 'ctrl') and 'Ctrl only' or 'Alt only';
                    if (T(imgui.RadioButton(lbl .. '##xm_del_w_' .. w, (ed.del_which or 'both') == w), 'Which bar\'s macros "Delete all" clears.')) then ed.del_which = w; end
                end
            else
                imgui.SameLine();
                if (T(pad_btn(('Really delete all %s macros in set %d?'):format(del_which_name(), ed.set), 'del', 2), 'Clears them. This can\'t be undone.')) then
                    clear_set();
                    ed.confirm_all = false;
                end
                imgui.SameLine();
                if (T(pad_btn('Cancel##xm_cancel_all', 'del', 3), 'Keep the set.')) then ed.confirm_all = false; end
            end

            -- Copy whole sets (Ctrl, Alt or both), one or several at a time,
            -- then paste them at any set of any book (also another character's).
            -- The same sets can also be moved within this book.
            if (not extra) then
                local top_set = nsets();
                ed.sc_from  = ed.sc_from or { ed.set };
                ed.sc_to    = ed.sc_to or { ed.set };
                ed.sc_which = ed.sc_which or 'both';
                local ROWS = { both = { 'ctrl', 'alt' }, ctrl = { 'ctrl' }, alt = { 'alt' } };
                local RNAME = { both = 'Ctrl and Alt', ctrl = 'Ctrl only', alt = 'Alt only' };
                imgui.Text('Copy sets:');
                imgui.SameLine();
                imgui.SetNextItemWidth(90);
                T(imgui.InputInt('to##xm_sc_from', ed.sc_from), 'First set to copy.');
                imgui.SameLine();
                imgui.SetNextItemWidth(90);
                T(imgui.InputInt('##xm_sc_to', ed.sc_to), 'Last set to copy (the same number copies one set).');
                ed.sc_from[1] = math.max(1, math.min(top_set, math.floor(ed.sc_from[1])));
                ed.sc_to[1]   = math.max(ed.sc_from[1], math.min(top_set, math.floor(ed.sc_to[1])));
                local a_, b_ = ed.sc_from[1], ed.sc_to[1];
                imgui.SameLine();
                if (T(imgui.SmallButton(('This set (%d)##xm_sc_this'):format(ed.set)), 'Use just the set you\'re on.')) then
                    ed.sc_from[1], ed.sc_to[1] = ed.set, ed.set;
                end
                -- Which bars: both, Ctrl only or Alt only (copy and move).
                for _, w in ipairs({ 'both', 'ctrl', 'alt' }) do
                    imgui.SameLine();
                    if (T(imgui.RadioButton(RNAME[w] .. '##xm_sc_w_' .. w, ed.sc_which == w), 'Which bar\'s macros to copy or move.')) then ed.sc_which = w; end
                end
                local which = ed.sc_which;
                local rows = ROWS[which];
                local what = ((a_ == b_) and ('set %d'):format(a_) or ('sets %d-%d'):format(a_, b_))
                             .. ((which == 'both') and '' or ((which == 'ctrl') and ' (Ctrl)' or ' (Alt)'));
                if (T(imgui.Button(('Copy %s##xm_sc_copy'):format(what)), 'Copies these sets (the bars picked) so you can paste them at another set or in another book.')) then
                    flush();
                    local sets = {};
                    for n = a_, b_ do
                        local src = book and book[n] or nil;
                        local one = {};
                        for _, r in ipairs(rows) do one[r] = src and copy(src[r]) or nil; end
                        sets[#sets + 1] = one;
                    end
                    ed.set_clip = { book = ed.book, from = a_, to = b_, sets = sets, which = which };
                    ed.sc_into = (which == 'both') and nil or which;
                    ed.sc_confirm = false;
                    ctx.msg(('Copied %s of %s. Pick where they go and press Paste.'):format(what, tostring(ed.book)));
                end
                -- Move them within this book: the sets in between shift over,
                -- nothing is lost (like dragging them to a new place).
                local count_ = b_ - a_ + 1;
                local max_start = math.max(1, top_set - count_ + 1);
                ed.mv_at = ed.mv_at or { 1 };
                imgui.SameLine();
                imgui.Text('   or move them to set');
                imgui.SameLine();
                imgui.SetNextItemWidth(90);
                T(imgui.InputInt('##xm_mv_at', ed.mv_at), ('Where the first of them goes (1-%d). The sets in between shift over to make room.'):format(max_start));
                ed.mv_at[1] = math.max(1, math.min(max_start, math.floor(ed.mv_at[1])));
                local to_ = ed.mv_at[1];
                imgui.SameLine();
                if (T(imgui.Button('Move##xm_mv_go'), ('Moves %s so it starts at set %d in %s. The other sets shift; no macros are lost.'):format(what, to_, tostring(ed.book))) and to_ ~= a_ and book ~= nil) then
                    flush();
                    for _, r in ipairs(rows) do
                        local list = {};
                        for n = 1, top_set do list[n] = (book[n] and book[n][r]) or false; end
                        local block = {};
                        for n = a_, b_ do block[#block + 1] = list[n]; end
                        for _ = a_, b_ do table.remove(list, a_); end
                        for k, t in ipairs(block) do table.insert(list, to_ + k - 1, t); end
                        for n = 1, top_set do
                            if (list[n]) then
                                book[n] = book[n] or {};
                                book[n][r] = list[n];
                            elseif (book[n] ~= nil) then
                                book[n][r] = nil;
                            end
                            if (book[n] ~= nil and next(book[n]) == nil) then book[n] = nil; end
                        end
                    end
                    SAVE();
                    -- Stay on the set you were on, wherever it went.
                    if (ed.set >= a_ and ed.set <= b_) then
                        ed.set = to_ + (ed.set - a_);
                    elseif (ed.set <= top_set) then
                        local i = ed.set - ((ed.set > b_) and count_ or 0);
                        if (i >= to_) then i = i + count_; end
                        ed.set = i;
                    end
                    ed.sc_from[1], ed.sc_to[1] = to_, to_ + count_ - 1;
                    reload_slot();
                    ctx.msg(('Moved %s of %s to start at set %d.'):format(what, tostring(ed.book), to_));
                end
                local clip = ed.set_clip;
                if (clip ~= nil) then
                    local count = #clip.sets;
                    local cwhich = clip.which or 'both';
                    ed.sc_at = ed.sc_at or { ed.set };
                    local cname = ((clip.from == clip.to) and ('set %d of %s'):format(clip.from, tostring(clip.book))
                                                          or ('sets %d-%d of %s'):format(clip.from, clip.to, tostring(clip.book)))
                                  .. ((cwhich == 'both') and '' or ((cwhich == 'ctrl') and ' (Ctrl)' or ' (Alt)'));
                    imgui.Text(('Paste %s at set'):format(cname));
                    imgui.SameLine();
                    imgui.SetNextItemWidth(90);
                    if (T(imgui.InputInt(('in %s##xm_sc_at'):format(tostring(ed.book)), ed.sc_at), 'The first set they go to. Several sets go to this one and the ones after it.')) then ed.sc_confirm = false; end
                    ed.sc_at[1] = math.max(1, math.min(999, math.floor(ed.sc_at[1])));
                    -- One bar copied: it can go into Ctrl or Alt.
                    local map = {};
                    if (cwhich == 'both') then
                        map = { ctrl = 'ctrl', alt = 'alt' };
                    else
                        ed.sc_into = ed.sc_into or cwhich;
                        imgui.SameLine();
                        if (T(imgui.RadioButton('into Ctrl##xm_sc_ic', ed.sc_into == 'ctrl'), 'Paste into the Ctrl bar.')) then ed.sc_into = 'ctrl'; ed.sc_confirm = false; end
                        imgui.SameLine();
                        if (T(imgui.RadioButton('into Alt##xm_sc_ia', ed.sc_into == 'alt'), 'Paste into the Alt bar.')) then ed.sc_into = 'alt'; ed.sc_confirm = false; end
                        map[cwhich] = ed.sc_into;
                    end
                    local at_ = ed.sc_at[1];
                    local last = at_ + count - 1;
                    local used = false;
                    for n = at_, last do
                        for _, d in pairs(map) do
                            local t = book and book[n] and book[n][d];
                            if (type(t) == 'table' and next(t) ~= nil) then used = true; end
                        end
                    end
                    local tbar = (cwhich == 'both') and '' or ((map[cwhich] == 'ctrl') and ' Ctrl' or ' Alt');
                    local tgt = ((count == 1) and ('set %d'):format(at_) or ('sets %d-%d'):format(at_, last)) .. tbar;
                    local function do_paste()
                        flush();
                        local data = D();
                        data.books[ed.book] = data.books[ed.book] or {};
                        local bk = data.books[ed.book];
                        for k, one in ipairs(clip.sets) do
                            local n = at_ + k - 1;
                            bk[n] = bk[n] or {};
                            for src, dst in pairs(map) do bk[n][dst] = one[src] and copy(one[src]) or nil; end
                            if (next(bk[n]) == nil) then bk[n] = nil; end
                        end
                        -- Make room when they go past the book's last set.
                        if (last > nsets()) then
                            data.book_sets = data.book_sets or {};
                            data.book_sets[ed.book] = last;
                            ctx.msg(('%s now has %d sets.'):format(tostring(ed.book), last));
                        end
                        SAVE();
                        ed.sc_confirm = false;
                        ed.set = at_;
                        reload_slot();
                        ctx.msg(('Pasted %s into %s %s.'):format(cname, tostring(ed.book), tgt));
                    end
                    imgui.SameLine();
                    if (not used) then
                        if (T(imgui.Button(('Paste into %s##xm_sc_go'):format(tgt)), 'Puts the copied sets here. These are empty.')) then do_paste(); end
                    elseif (not ed.sc_confirm) then
                        if (T(imgui.Button(('Paste over %s##xm_sc_go'):format(tgt)), 'Replaces the macros there (asks first).')) then ed.sc_confirm = true; end
                    else
                        if (T(imgui.Button(('Really replace %s?##xm_sc_yes'):format(tgt)), 'Replaces those macros. This can\'t be undone.')) then do_paste(); end
                        imgui.SameLine();
                        if (T(imgui.Button('Cancel##xm_sc_no'), 'Keep them.')) then ed.sc_confirm = false; end
                    end
                    imgui.SameLine();
                    if (T(imgui.SmallButton('Clear copy##xm_sc_clear'), 'Forget the copied sets.')) then ed.set_clip, ed.sc_confirm = nil, false; end
                end
            end

            local prefix = (ed.row == 'ctrl') and 'Ctrl' or 'Alt';

            imgui.Separator();

            -- Macro text -----------------------------------------------------
            if (extra) then
                imgui.Text(('Editing the extra row, Ctrl+Alt+%s'):format(KEYS[ed.slot]));
            else
                imgui.Text(('Editing %s set %d, %s%s'):format(tostring(ed.book), ed.set, prefix, KEYS[ed.slot]));
            end
            imgui.SetNextItemWidth(160);
            local before = ed.name[1];
            if (T(keep_on_esc(imgui.InputText('Name', ed.name, 16), ed.name, before), 'The name shown on the macro\'s box.')) then mark_dirty(); end
            imgui.SameLine();
            if (T(imgui.Checkbox('Box colour##xm_use_color', ed.use_color), 'Give this macro\'s box its own colour on the bar.')) then mark_dirty(); end
            if (ed.use_color[1]) then
                imgui.SameLine();
                imgui.SetNextItemWidth(220);
                if (T(imgui.ColorEdit3('##xm_color', ed.color), 'The colour of this macro\'s box.')) then mark_dirty(); end
            end
            imgui.SameLine();
            if (T(imgui.Checkbox('Always use my best tier##xm_best', ed.best), 'Spells in this macro cast the highest tier you can right now, whatever tier is written:\n"Cure" casts Cure IV if you can, else Cure III, and so on. Other macros only step down from the tier they name.')) then mark_dirty(); end
            before = ed.lines[1];
            if (T(keep_on_esc(imgui.InputTextMultiline('##lines', ed.lines, 16384, { 850, 220 }), ed.lines, before), 'The macro\'s lines, one command per line. There\'s no line limit. Changes save by themselves.')) then mark_dirty(); end
            imgui.TextDisabled('One command per line, as many lines as you like. "/wait 2" or "<wait 2>" pauses.');

            if (T(pad_btn('Run Now', 'act', 1), 'Runs these lines now, without saving.')) then ctx.run_lines(ed.name[1], buffer_lines(), ed.best[1]); end
            imgui.SameLine();
            if (T(pad_btn('Copy', 'act', 2), 'Copies this macro (name, lines and colour).')) then ed.clip = { name = ed.name[1], lines = ed.lines[1], color = ed.use_color[1] and { ed.color[1], ed.color[2], ed.color[3] } or nil, best = ed.best[1] }; end
            imgui.SameLine();
            if (T(pad_btn('Paste', 'act', 3), 'Pastes the copied macro into this slot.') and ed.clip ~= nil) then
                ed.name[1]  = ed.clip.name;
                ed.lines[1] = ed.clip.lines;
                ed.use_color[1] = (ed.clip.color ~= nil);
                ed.best[1] = (ed.clip.best == true);
                if (ed.clip.color) then ed.color[1], ed.color[2], ed.color[3] = ed.clip.color[1], ed.clip.color[2], ed.clip.color[3]; end
                mark_dirty();
            end
            imgui.SameLine();
            imgui.TextDisabled(ed.dirty and 'Saving...' or 'Saved automatically as you type');
            imgui.Checkbox('Use the controller here##xm_pad_on', ed.pad_on);
            tip('Lets the controller move around this window: A picks, B goes back, LB/RB switch Ctrl/Alt.');
            imgui.SameLine();
            imgui.TextDisabled(ed.pad_on[1] and PAD_HELP or 'Off: the controller works the game and the macro bar');

            -- Sharing with other xmacro players ------------------------------
            local pend = ctx.share_pending and ctx.share_pending() or nil;
            if (pend ~= nil) then
                imgui.TextColored({ 0.4, 1.0, 0.5, 1.0 }, ('%s shared %d macro%s with you%s.'):format(pend.from, pend.s.count,
                    pend.s.count == 1 and '' or 's', pend.s.book and (' (book ' .. pend.s.book .. ')') or ''));
                imgui.SameLine();
                if (T(imgui.Button('Accept##xm_sh_acc'), 'Adds the shared macros. They never replace yours.')) then ctx.share_accept(); end
                imgui.SameLine();
                if (T(imgui.Button('Decline##xm_sh_dec'), 'Ignore the shared macros.')) then ctx.share_decline(); end
            end
        end

        imgui.Separator();

        -- Import from a shared file -------------------------------------
        if (ed.imp_files == nil) then ed.imp_files = ctx.list_exports(); end
        imgui.Text('Import from a file in xmacro\\exports:');
        imgui.SameLine();
        if (T(imgui.Button('Refresh list'), 'Looks in the exports folder again.')) then ed.imp_files = ctx.list_exports(); end
        imgui.SetNextItemWidth(420);
        if (T(begin_combo('File', ed.imp_file or (#ed.imp_files > 0 and '(pick a file)' or '(no files yet)')), 'A file from addons\\xmacro\\exports to import from or delete.')) then
            for i, f in ipairs(ed.imp_files) do
                imgui.PushID(('xm_impfile_%d'):format(i));
                if (imgui.Selectable(f, f == ed.imp_file)) then
                    ed.imp_file = f;
                    ed.imp_data = ctx.load_export(f);
                    ed.imp_book = ed.imp_data and ctx.book_list_of(ed.imp_data)[1] or nil;
                end
                imgui.PopID();
            end
            imgui.EndCombo();
        end
        if (ed.imp_data ~= nil) then
            imgui.SetNextItemWidth(220);
            if (T(begin_combo('Book in file', ed.imp_book ~= nil and tostring(ed.imp_book) or '(empty)'), 'Which book in the file to import.')) then
                for i, k in ipairs(ctx.book_list_of(ed.imp_data)) do
                    imgui.PushID(('xm_impbook_%d'):format(i));
                    if (imgui.Selectable(tostring(k), k == ed.imp_book)) then ed.imp_book = k; end
                    imgui.PopID();
                end
                imgui.EndCombo();
            end
            imgui.SameLine();
            imgui.Checkbox('Replace books with the same name', ed.imp_replace);
            tip('Replace your books that have the same name, instead of skipping them.');
            if (T(imgui.Button('Import all books'), 'Imports every book in the file.')) then import_books(nil); end
            if (ed.imp_book ~= nil) then
                imgui.SameLine();
                if (T(imgui.Button('Import this book'), 'Imports just the picked book.')) then import_books(ed.imp_book); end
            end
            imgui.SameLine();
            imgui.TextDisabled(('into %s'):format(ed.view or ((ctx.char_name() ~= '' and ctx.char_name() or 'you'))));
        end
        -- Delete exports ------------------------------------------------------
        if (ed.imp_file ~= nil) then
            if (not ed.confirm_del_exp) then
                if (T(imgui.Button('Delete this file'), 'Deletes this export\'s .lua and .txt files (asks first).')) then ed.confirm_del_exp, ed.confirm_del_all = true, false; end
            else
                if (T(imgui.Button(('Yes, delete %s##xm_del_exp_yes'):format(ed.imp_file)), 'Deletes the file. This can\'t be undone.')) then
                    ctx.delete_export(ed.imp_file);
                    ed.confirm_del_exp = false;
                    ed.imp_file, ed.imp_data, ed.imp_book = nil, nil, nil;
                    ed.imp_files = ctx.list_exports();
                end
                imgui.SameLine();
                if (T(imgui.Button('Cancel##xm_del_exp_no'), 'Keep the file.')) then ed.confirm_del_exp = false; end
            end
            imgui.SameLine();
        end
        if (not ed.confirm_del_all) then
            if (T(imgui.Button('Delete all exports'), 'Deletes every file in the exports folder (asks first).')) then ed.confirm_del_all, ed.confirm_del_exp = true, false; end
        else
            if (T(imgui.Button('Yes, delete every file in exports##xm_del_all_yes'), 'Deletes every export. This can\'t be undone.')) then
                ctx.delete_export(nil);
                ed.confirm_del_all = false;
                ed.imp_file, ed.imp_data, ed.imp_book = nil, nil, nil;
                ed.imp_files = ctx.list_exports();
            end
            imgui.SameLine();
            if (T(imgui.Button('Cancel##xm_del_all_no'), 'Keep the files.')) then ed.confirm_del_all = false; end
        end
        imgui.TextDisabled('To copy to another character or share: Export, then import the .lua file (put shared files in xmacro\\exports).');
        imgui.Separator();

        if (is_current()) then

            imgui.Separator();

            -- Import -----------------------------------------------------------
            if (T(imgui.Button('Import my game macros'), 'Copies your in-game macro books into xmacro. The game\'s files are only read.')) then ctx.import(nil); end
            imgui.SameLine();
            if (imgui.Button('Import from XIUI')) then
                if (ctx.import_xiui ~= nil) then pcall(flush, false); ctx.import_xiui(nil); end
            end
            tip("Copies XIUI's hotbars and crossbar for this character's XIUI profile into books named\n\"XIUI <job>\" (hotbar N = set N, slots 1-10 on Ctrl, 11-20 on Alt; crossbar L2/R2 in its own book).\nBooks with the same name are replaced. XIUI's files are only read. /xm xiui <profile> picks another profile.");
            imgui.TextDisabled('Replaces books with the same name and puts them in the game\'s order.');
            imgui.TextDisabled('Your game macro files are only read, never changed.');
            if (ed.choices ~= nil and #ed.choices > 0) then
                imgui.Text('More than one character folder was found. Pick yours:');
                for i, c in ipairs(ed.choices) do
                    imgui.PushID(('xm_choice_%d'):format(i));
                    local clicked = imgui.Button(c.name);
                    tip('Import from this game macro folder.');
                    imgui.PopID();
                    if (clicked) then
                        ed.choices = nil;
                        ctx.import(c.path);
                        break;
                    end
                    if (c.titles ~= nil and c.titles ~= '') then
                        imgui.SameLine();
                        imgui.TextDisabled(c.titles);
                    end
                end
            end
        else
            imgui.TextDisabled('Importing your in-game macros works on the logged-in character. Pick it in the Character list to use them.');
        end
      end);
      if (not body_ok) then body_err = body_e; end
    end
    -- Always close the window, even after an error, so imgui never
    -- reports "Missing End()".
    imgui.End();
    if (body_err ~= nil) then error(body_err, 0); end
end

return editor;
