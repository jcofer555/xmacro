--[[
* xmacro - colour themes for the macro bar and the /xmacro editor.
*
* Each theme has bar colours (RGB 0-255, plus alpha 0-1) and, except
* Classic, editor window colours. Classic looks like the game's own macro
* palette and leaves the editor in Ashita's normal style.
--]]

require('common');
local imgui = require('imgui');

local themes = {};

-- Order shown in the editor's Theme list.
themes.names = { 'Classic', 'Midnight', 'Crimson', 'Forest', 'Royal', 'Desert', 'Ocean', 'Slate' };

-- Bar: box = normal box gradient (top, bottom); sel = selected box gradient;
-- edge = outer frame; inner = inner frame line; text/dim/hint = text colours.
-- Editor: accent colours for windows, buttons and inputs (nil = Ashita's style).
themes.list = {
    Classic = {
        box = { { 34, 48, 104, 0.92 }, { 10, 16, 44, 0.92 } },
        sel = { { 150, 95, 40, 0.95 }, { 70, 40, 15, 0.95 } },
        edge = { 20, 24, 40, 1.0 }, inner = { 125, 140, 180, 1.0 },
        text = { 240, 240, 240, 1.0 }, dim = { 150, 155, 170, 1.0 }, hint = { 165, 170, 190, 1.0 },
        editor = nil,
    },
    Midnight = {
        box = { { 40, 40, 46, 0.94 }, { 14, 14, 18, 0.94 } },
        sel = { { 90, 90, 110, 0.96 }, { 40, 40, 55, 0.96 } },
        edge = { 0, 0, 0, 1.0 }, inner = { 95, 95, 110, 1.0 },
        text = { 235, 235, 240, 1.0 }, dim = { 130, 130, 140, 1.0 }, hint = { 150, 150, 165, 1.0 },
        editor = { bg = { 18, 18, 22 }, frame = { 38, 38, 46 }, button = { 55, 55, 68 }, accent = { 110, 110, 140 }, text = { 230, 230, 235 } },
    },
    Crimson = {
        box = { { 110, 28, 34, 0.92 }, { 40, 8, 12, 0.92 } },
        sel = { { 210, 160, 60, 0.95 }, { 110, 70, 20, 0.95 } },
        edge = { 30, 8, 10, 1.0 }, inner = { 200, 120, 120, 1.0 },
        text = { 250, 238, 235, 1.0 }, dim = { 175, 140, 140, 1.0 }, hint = { 200, 165, 160, 1.0 },
        editor = { bg = { 30, 12, 14 }, frame = { 70, 22, 28 }, button = { 120, 32, 40 }, accent = { 190, 60, 70 }, text = { 245, 235, 232 } },
    },
    Forest = {
        box = { { 36, 92, 52, 0.92 }, { 10, 34, 18, 0.92 } },
        sel = { { 170, 150, 60, 0.95 }, { 85, 70, 20, 0.95 } },
        edge = { 10, 26, 14, 1.0 }, inner = { 130, 180, 135, 1.0 },
        text = { 236, 246, 236, 1.0 }, dim = { 140, 165, 145, 1.0 }, hint = { 160, 190, 165, 1.0 },
        editor = { bg = { 14, 28, 18 }, frame = { 28, 62, 38 }, button = { 40, 96, 56 }, accent = { 70, 150, 90 }, text = { 232, 244, 232 } },
    },
    Royal = {
        box = { { 78, 44, 120, 0.92 }, { 28, 12, 50, 0.92 } },
        sel = { { 200, 165, 70, 0.95 }, { 105, 80, 25, 0.95 } },
        edge = { 20, 8, 34, 1.0 }, inner = { 170, 145, 210, 1.0 },
        text = { 245, 238, 252, 1.0 }, dim = { 160, 145, 180, 1.0 }, hint = { 185, 170, 210, 1.0 },
        editor = { bg = { 24, 14, 36 }, frame = { 52, 30, 82 }, button = { 84, 48, 128 }, accent = { 135, 90, 195 }, text = { 242, 236, 250 } },
    },
    Desert = {
        box = { { 150, 115, 60, 0.92 }, { 70, 48, 20, 0.92 } },
        sel = { { 60, 120, 140, 0.95 }, { 20, 55, 70, 0.95 } },
        edge = { 45, 30, 10, 1.0 }, inner = { 225, 195, 140, 1.0 },
        text = { 255, 248, 232, 1.0 }, dim = { 200, 180, 145, 1.0 }, hint = { 225, 205, 165, 1.0 },
        editor = { bg = { 44, 32, 18 }, frame = { 92, 68, 36 }, button = { 140, 104, 52 }, accent = { 200, 150, 75 }, text = { 252, 244, 228 } },
    },
    Ocean = {
        box = { { 24, 100, 120, 0.92 }, { 6, 36, 50, 0.92 } },
        sel = { { 230, 140, 80, 0.95 }, { 120, 60, 25, 0.95 } },
        edge = { 4, 24, 32, 1.0 }, inner = { 120, 200, 215, 1.0 },
        text = { 232, 250, 252, 1.0 }, dim = { 135, 175, 185, 1.0 }, hint = { 155, 200, 210, 1.0 },
        editor = { bg = { 10, 30, 38 }, frame = { 20, 66, 80 }, button = { 26, 104, 124 }, accent = { 50, 165, 190 }, text = { 228, 248, 250 } },
    },
    Slate = {
        box = { { 92, 100, 112, 0.92 }, { 44, 50, 60, 0.92 } },
        sel = { { 70, 140, 210, 0.95 }, { 25, 70, 120, 0.95 } },
        edge = { 22, 26, 32, 1.0 }, inner = { 175, 185, 200, 1.0 },
        text = { 245, 247, 250, 1.0 }, dim = { 165, 172, 182, 1.0 }, hint = { 190, 196, 206, 1.0 },
        editor = { bg = { 34, 38, 46 }, frame = { 60, 66, 78 }, button = { 80, 88, 104 }, accent = { 70, 130, 200 }, text = { 238, 241, 246 } },
    },
};

themes.current = 'Classic';

-- Bar and editor layout: macros per row and sets shown at once (1 up to
-- themes.LAYOUT_MAX each). Past 10 per row, sets sit next to each other.
themes.LAYOUT_MAX = 100;
themes.cols = 10;
themes.sets_shown = 2;
themes.on_top = false;
-- Where the bar and the extra row are drawn (screen pixels).
themes.bar_x, themes.bar_y     = 20, 20;
themes.extra_x, themes.extra_y = 20, 300;
themes.extra_on     = false;  -- the extra row of 10 special macros
themes.extra_always = true;   -- show the extra row all the time (else only when opened)
themes.grey_out     = true;   -- grey out macros that can't be used right now
themes.sc_notice    = true;   -- small line naming a skillchain that just happened
themes.sc_scale     = 2.0;    -- its text size (1.2 small, 1.6 medium, 2.0 large, 2.6 huge)
themes.sc_x, themes.sc_y = 12, 130;    -- its position (upper left, under the HP/MP/TP)
themes.sync         = false;  -- keep every character's macros the same
themes.sync_settings = false; -- keep every character's own settings the same
themes.extra_rows   = 1;      -- how many extra rows (1-100)
themes.extra_cols   = 10;     -- extra macros per line (1-100)
themes.recast       = true;   -- recast countdown circle on macros that are waiting
themes.recast_pos   = 'bl';   -- tl, tr, bl, br or c (corner of the box, or centre)
themes.recast_size  = 2;      -- 1 small, 2 medium, 3 large
themes.recast_color = { 1.0, 0.55, 0.1 };   -- circle colour (0-1)
themes.RECAST_POS   = { 'tl', 'tr', 'bl', 'br', 'c' };
themes.RECAST_POS_NAMES = { tl = 'Top left', tr = 'Top right', bl = 'Bottom left', br = 'Bottom right', c = 'Centre' };
themes.tooltips = true;   -- tooltips in the /xmacro window
themes.editor_w = 0;   -- macro editor window size (0 = not resized yet)
themes.editor_h = 0;
themes.sel_color = nil;   -- { r, g, b } (0-1) for the selected macro box, or nil for the theme's

-- settings.txt holds the sync switches and the shared settings. Each
-- character has its own settings_<Name>.txt, used unless "Keep all
-- characters' settings the same" (sync_settings) is on.
themes.char = '';

local function settings_path()
    return ('%s\\settings.txt'):format(addon.path);
end

local function char_path(name)
    return ('%s\\settings_%s.txt'):format(addon.path, name);
end

-- Lines that only live in settings.txt, never in a character's file.
local GLOBAL_ONLY = { ['sync=1'] = true, ['syncsettings=1'] = true };

-- Default values, so switching characters starts clean before their file is read.
local PER_CHAR = { 'current', 'cols', 'sets_shown', 'on_top', 'bar_x', 'bar_y', 'extra_x', 'extra_y', 'extra_on',
                   'extra_always', 'grey_out', 'sc_notice', 'sc_scale', 'sc_x', 'sc_y', 'recast', 'recast_pos', 'recast_size',
                   'recast_color', 'extra_rows', 'extra_cols', 'tooltips', 'editor_w', 'editor_h', 'sel_color' };
local defaults = nil;
local function copy_val(v)
    if (type(v) ~= 'table') then return v; end
    local o = {};
    for k, x in pairs(v) do o[k] = x; end
    return o;
end

-- Finds a theme by name, ignoring upper/lower case.
function themes.find(name)
    if (name == nil) then return nil; end
    for _, n in ipairs(themes.names) do
        if (n:lower() == tostring(name):lower()) then return n; end
    end
    return nil;
end

function themes.get()
    return themes.list[themes.current] or themes.list.Classic;
end

local function read_file(path, global)
    local f = io.open(path, 'r');
    if (f == nil) then return false; end
    for line in f:lines() do
        if (global or not GLOBAL_ONLY[line]) then
            local v = line:match('^theme=(.+)$');
            if (v ~= nil and themes.find(v) ~= nil) then themes.current = themes.find(v); end
            local c = tonumber(line:match('^cols=(%d+)$') or '');
            if (c ~= nil and c >= 1) then themes.cols = math.min(c, themes.LAYOUT_MAX); end
            local n = tonumber(line:match('^sets=(%d+)$') or '');
            if (n ~= nil and n >= 1) then themes.sets_shown = math.min(n, themes.LAYOUT_MAX); end
            local r, g, b = line:match('^selcolor=([%d%.]+),([%d%.]+),([%d%.]+)$');
            if (r ~= nil) then themes.sel_color = { tonumber(r), tonumber(g), tonumber(b) }; end
            if (line == 'ontop=1') then themes.on_top = true; end
            local bx, by = line:match('^barpos=(%-?%d+),(%-?%d+)$');
            if (bx ~= nil) then themes.bar_x, themes.bar_y = tonumber(bx), tonumber(by); end
            local ex, ey = line:match('^extrapos=(%-?%d+),(%-?%d+)$');
            if (ex ~= nil) then themes.extra_x, themes.extra_y = tonumber(ex), tonumber(ey); end
            if (line == 'extra=1') then themes.extra_on = true; end
            if (line == 'extraalways=0') then themes.extra_always = false; end
            if (line == 'greyout=0') then themes.grey_out = false; end
            if (line == 'scnotice=0') then themes.sc_notice = false; end
            local ss = tonumber(line:match('^scscale=([%d%.]+)$') or '');
            if (ss ~= nil) then themes.sc_scale = math.max(1, math.min(3, ss)); end
            local nx, ny = line:match('^scpos=(%-?%d+),(%-?%d+)$');
            if (nx ~= nil) then themes.sc_x, themes.sc_y = tonumber(nx), tonumber(ny); end
            if (line == 'sync=1') then themes.sync = true; end
            if (line == 'syncsettings=1') then themes.sync_settings = true; end
            if (line == 'recast=0') then themes.recast = false; end
            if (line == 'tooltips=0') then themes.tooltips = false; end
            local rp = line:match('^recastpos=(%a+)$');
            if (rp ~= nil and themes.RECAST_POS_NAMES[rp] ~= nil) then themes.recast_pos = rp; end
            local rs = tonumber(line:match('^recastsize=(%d)$') or '');
            if (rs ~= nil and rs >= 1 and rs <= 3) then themes.recast_size = rs; end
            local rr, rg, rb = line:match('^recastcolor=([%d%.]+),([%d%.]+),([%d%.]+)$');
            if (rr ~= nil) then themes.recast_color = { tonumber(rr), tonumber(rg), tonumber(rb) }; end
            local ew, eh = line:match('^editorsize=(%d+),(%d+)$');
            if (ew ~= nil) then themes.editor_w, themes.editor_h = tonumber(ew), tonumber(eh); end
            local xr = line:match('^extrarows=(%d+)$');
            if (xr ~= nil) then themes.extra_rows = math.max(1, math.min(themes.LAYOUT_MAX, tonumber(xr))); end
            local xc = line:match('^extracols=(%d+)$');
            if (xc ~= nil) then themes.extra_cols = math.max(1, math.min(themes.LAYOUT_MAX, tonumber(xc))); end
        end
    end
    f:close();
    return true;
end

function themes.load()
    if (defaults == nil) then
        defaults = {};
        for _, k in ipairs(PER_CHAR) do defaults[k] = copy_val(themes[k]); end
    end
    for _, k in ipairs(PER_CHAR) do themes[k] = copy_val(defaults[k]); end
    themes.sync, themes.sync_settings = false, false;
    read_file(settings_path(), true);
    if (themes.char ~= '' and not themes.sync_settings) then
        read_file(char_path(themes.char), false);
    end
end

-- Switches to a character's settings (called when you log in).
function themes.set_char(name)
    themes.char = name or '';
    themes.load();
end

local function write_settings(f, global)
    if (global) then
        if (themes.sync) then f:write('sync=1\n'); end
        if (themes.sync_settings) then f:write('syncsettings=1\n'); end
    end
    f:write(('theme=%s\ncols=%d\nsets=%d\n'):format(themes.current, themes.cols, themes.sets_shown));
    if (themes.sel_color ~= nil) then
        f:write(('selcolor=%.3f,%.3f,%.3f\n'):format(themes.sel_color[1], themes.sel_color[2], themes.sel_color[3]));
    end
    if (themes.on_top) then f:write('ontop=1\n'); end
    f:write(('barpos=%d,%d\nextrapos=%d,%d\n'):format(themes.bar_x, themes.bar_y, themes.extra_x, themes.extra_y));
    if (themes.extra_on) then f:write('extra=1\n'); end
    if (not themes.extra_always) then f:write('extraalways=0\n'); end
    if (not themes.grey_out) then f:write('greyout=0\n'); end
    if (not themes.sc_notice) then f:write('scnotice=0\n'); end
    f:write(('scscale=%.1f\n'):format(themes.sc_scale or 2.0));
    f:write(('scpos=%d,%d\n'):format(themes.sc_x or 12, themes.sc_y or 130));
    if (not themes.recast) then f:write('recast=0\n'); end
    if (themes.tooltips == false) then f:write('tooltips=0\n'); end
    f:write(('recastpos=%s\nrecastsize=%d\n'):format(themes.recast_pos, themes.recast_size));
    f:write(('recastcolor=%.3f,%.3f,%.3f\n'):format(themes.recast_color[1], themes.recast_color[2], themes.recast_color[3]));
    if (themes.extra_rows ~= 1) then f:write(('extrarows=%d\n'):format(themes.extra_rows)); end
    if (themes.extra_cols ~= 10) then f:write(('extracols=%d\n'):format(themes.extra_cols)); end
    if (themes.editor_w > 0) then f:write(('editorsize=%d,%d\n'):format(themes.editor_w, themes.editor_h)); end
end

-- Writes the current settings to `name`'s own file.
function themes.save_for(name)
    local f = io.open(char_path(name), 'w');
    if (f == nil) then return false; end
    write_settings(f, false);
    f:close();
    return true;
end

function themes.save()
    if (themes.char ~= '' and not themes.sync_settings) then
        -- Own file for the settings; settings.txt keeps its shared values
        -- and only gets the sync switches updated.
        themes.save_for(themes.char);
        local keep = {};
        local old = io.open(settings_path(), 'r');
        if (old ~= nil) then
            for line in old:lines() do
                if (not GLOBAL_ONLY[line]) then keep[#keep + 1] = line; end
            end
            old:close();
        end
        local f = io.open(settings_path(), 'w');
        if (f == nil) then return; end
        if (themes.sync) then f:write('sync=1\n'); end
        f:write(table.concat(keep, '\n'));
        if (#keep > 0) then f:write('\n'); end
        f:close();
        return;
    end
    local f = io.open(settings_path(), 'w');
    if (f == nil) then return; end
    write_settings(f, true);
    f:close();
end

-- "Always on top": call right before imgui.Begin. Asks imgui to put the next
-- window in front every frame, so it stays above other addons' windows.
-- Skipped while the mouse is held or a box is being typed in, so other
-- windows can still be clicked, dragged and typed into.
function themes.keep_on_top()
    if (not themes.on_top or imgui.SetNextWindowFocus == nil) then return; end
    if (themes.stepped_back) then return; end   -- you clicked another window (see focus_tick in xmacro.lua)
    if (imgui.IsMouseDown(0) or imgui.IsMouseDown(1)) then return; end
    if (imgui.IsAnyItemActive ~= nil and imgui.IsAnyItemActive()) then return; end
    -- Focusing a window closes any open dropdown or colour picker, so leave
    -- it alone while one is open.
    if (themes.popup_seen ~= nil and os.clock() - themes.popup_seen < 0.3) then return; end   -- a dropdown is open
    if (imgui.IsPopupOpen ~= nil) then
        local ok, open = pcall(imgui.IsPopupOpen, '', 128 + 256);   -- AnyPopupId | AnyPopupLevel
        if (ok and open) then return; end
    end
    -- Not while typing in the game's chat line.
    local okc, chat_open = pcall(function () return AshitaCore:GetChatManager():IsInputOpen(); end);
    if (okc and chat_open ~= nil and chat_open ~= false and chat_open ~= 0) then return; end
    imgui.SetNextWindowFocus();
end

-- Sets and saves a theme. Returns the theme's name, or nil if not found.
function themes.set(name)
    local n = themes.find(name);
    if (n == nil) then return nil; end
    themes.current = n;
    themes.save();
    return n;
end

local function clamp_layout(n)
    return math.max(1, math.min(themes.LAYOUT_MAX, math.floor(n)));
end

-- Extra rows: how many rows and macros per line. Saved.
function themes.set_extra_layout(rows, cols)
    if (rows ~= nil) then themes.extra_rows = clamp_layout(rows); end
    if (cols ~= nil) then themes.extra_cols = clamp_layout(cols); end
    themes.save();
end

-- Sets the layout: macros per row and sets shown. Saved.
function themes.set_layout(cols, sets)
    if (cols ~= nil) then themes.cols = clamp_layout(cols); end
    if (sets ~= nil) then themes.sets_shown = clamp_layout(sets); end
    themes.save();
end

-- Where each macro box goes when `groups` groups of 10 (sets, or extra rows)
-- are laid out `cols` boxes per line. Up to 10 per line, each group starts
-- on its own line (10 split into lines of cols). Past 10, the groups run on
-- one after another, so 20 puts two sets side by side.
--   g.pos[k][i] = { row, col } (0-based) for group k, macro i (1-10)
--   g.map[row][col] = { k, i }, g.nrows, g.ncols, g.flow
--   g.row_group[row] = the group of the line's first box
function themes.grid(cols, groups)
    cols = math.max(1, math.floor(tonumber(cols) or 10));
    groups = math.max(1, math.floor(tonumber(groups) or 1));
    local flow = cols > 10;
    local g = { flow = flow, pos = {}, map = {}, nrows = 0, ncols = 0, row_group = {} };
    local per_group = math.ceil(10 / cols);
    for k = 1, groups do
        g.pos[k] = {};
        for i = 1, 10 do
            local row, col;
            if (flow) then
                local j = (k - 1) * 10 + i - 1;
                row, col = math.floor(j / cols), j % cols;
            else
                row, col = (k - 1) * per_group + math.floor((i - 1) / cols), (i - 1) % cols;
            end
            g.pos[k][i] = { row = row, col = col };
            g.map[row] = g.map[row] or {};
            g.map[row][col] = { k, i };
            if (g.row_group[row] == nil) then g.row_group[row] = k; end
            g.nrows = math.max(g.nrows, row + 1);
            g.ncols = math.max(g.ncols, col + 1);
        end
    end
    return g;
end

-- Moves from group k, macro i in a grid. Left/Right: along the 10 of the
-- group (wrapping), or when groups run on (past 10 per line) to the next or
-- previous box overall. Up/Down: the line above or below, same column (or
-- the last box of a shorter line). With wrap, it wraps around; without,
-- it returns nil at the top or bottom edge.
function themes.grid_move(g, k, i, dir, wrap)
    local groups = #g.pos;
    if (g.pos[k] == nil) then k = 1; end
    if (dir == 'left' or dir == 'right') then
        local step = (dir == 'right') and 1 or -1;
        if (g.flow) then
            local j = ((k - 1) * 10 + (i - 1) + step) % (groups * 10);
            return math.floor(j / 10) + 1, j % 10 + 1;
        end
        return k, (i - 1 + step) % 10 + 1;
    end
    local p = g.pos[k][i];
    local row = p.row + ((dir == 'down') and 1 or -1);
    if (row < 0 or row >= g.nrows) then
        if (not wrap) then return nil; end
        row = (row < 0) and (g.nrows - 1) or 0;
    end
    local line = g.map[row] or {};
    for col = p.col, 0, -1 do
        if (line[col] ~= nil) then return line[col][1], line[col][2]; end
    end
    return k, i;
end

-- Colour as a packed U32 for draw lists.
function themes.u32(c, alpha_scale)
    return imgui.GetColorU32({ c[1] / 255, c[2] / 255, c[3] / 255, (c[4] or 1.0) * (alpha_scale or 1.0) });
end

-- Editor colours: push before the editor's Begin, pop after its End.
local pushed = 0;

local function mix(c, k, a)
    -- k > 1 lightens, k < 1 darkens.
    local function ch(x) return math.max(0, math.min(255, x * k)) / 255; end
    return { ch(c[1]), ch(c[2]), ch(c[3]), a or 1.0 };
end

function themes.push()
    pushed = 0;
    local e = themes.get().editor;
    if (e == nil) then return; end
    local function p(id, col)
        if (id ~= nil) then
            imgui.PushStyleColor(id, col);
            pushed = pushed + 1;
        end
    end
    p(ImGuiCol_WindowBg,         mix(e.bg, 1.0, 0.96));
    p(ImGuiCol_PopupBg,          mix(e.bg, 1.1, 0.98));
    p(ImGuiCol_TitleBg,          mix(e.button, 0.7));
    p(ImGuiCol_TitleBgActive,    mix(e.button, 1.0));
    p(ImGuiCol_TitleBgCollapsed, mix(e.button, 0.6));
    p(ImGuiCol_FrameBg,          mix(e.frame, 1.0));
    p(ImGuiCol_FrameBgHovered,   mix(e.frame, 1.3));
    p(ImGuiCol_FrameBgActive,    mix(e.frame, 1.6));
    p(ImGuiCol_Button,           mix(e.button, 1.0));
    p(ImGuiCol_ButtonHovered,    mix(e.accent, 1.0));
    p(ImGuiCol_ButtonActive,     mix(e.accent, 1.25));
    p(ImGuiCol_Header,           mix(e.button, 1.0));
    p(ImGuiCol_HeaderHovered,    mix(e.accent, 1.0));
    p(ImGuiCol_HeaderActive,     mix(e.accent, 1.25));
    p(ImGuiCol_CheckMark,        mix(e.accent, 1.5));
    p(ImGuiCol_SliderGrab,       mix(e.accent, 1.2));
    p(ImGuiCol_Separator,        mix(e.accent, 0.8));
    p(ImGuiCol_Border,           mix(e.accent, 0.7));
    p(ImGuiCol_Text,             mix(e.text, 1.0));
end

function themes.pop()
    if (pushed > 0) then imgui.PopStyleColor(pushed); end
    pushed = 0;
end

return themes;
