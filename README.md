# xmacro

By jcofer555.

An Ashita v4 addon that takes over the Ctrl+1..0 and Alt+1..0 macro keys so each macro can have as many lines as you want.

## Screenshots

These are mockups drawn to match xmacro's layout (v10.5), not in-game captures.

**The Ctrl bar.** Two sets shown at once. The dots are skillchain levels, the header's weapon skill timer is red while you wait and green once it's open, the purple diamond is a magic burst, and dark boxes can't be used right now (no MP, on recast, missing item, not enough Ready charges).

![Ctrl bar](docs/screenshots/xmacro_bar.png)

**Extra rows.** As many rows as you like, the same in every book and set. Sneak is dark here because Sneak is already on you.

![Extra rows](docs/screenshots/xmacro_extra_row.png)

**The editor** (`/xmacro`, Macros tab), showing the tiered Biscuit macro.

![Editor](docs/screenshots/xmacro_editor.png)

**The Settings tab.** Look, layout, positions, recast countdown, keeping characters the same, sharing, auto-translate phrases and tooltips.

![Settings tab](docs/screenshots/xmacro_settings.png)

**The skillchain notice.** A line in the upper left naming a skillchain on your target, with the weapon skill timer in red (Wait) or green (Go!).

![Skillchain notice](docs/screenshots/xmacro_sc_notice.png)

**Smart macros.** Invisible waits for Sneak and picks the best way you have. Food picks by job.

![Smart macros](docs/screenshots/xmacro_smart_macros.png)

## What it does

- Ctrl and Alt macros with as many lines as you like, `/wait` anywhere, and a bar that works with keyboard, mouse or an Xbox controller.
- As many extra rows as you like (Ctrl+Alt+1-0, or LB+RB), whose macros run side by side.
- Greys out macros you can't use right now, and leaves out single lines that can't work (missing item, spell you don't know, gear already worn).
- `/xm if` conditions: have, ready, cast, worn, buff, pet, ja, canequip, job, each with a `not` form, so one macro can try several options in order.
- Knows Ready charges (3 charges, 45s each) and moves that cost 2 or 3.
- A recast countdown in a small circle on macros that are waiting (corner, size and colour can be changed).
- `/xm waitbuff` (for example Invisible waits for Sneak), `/xm use` (gear as soon as its delay is over).
- Skillchain and magic burst markers, themes, layouts, window snapping, auto-translate, sharing, importing the game's own macros and XIUI's, exporting books to files, and keeping every character's macros the same.

## Files

Copy the whole `xmacro` folder:

| File | What it is |
|---|---|
| `xmacro.lua` | The addon: keys, controller, bar, running macros, commands |
| `editor.lua` | The `/xmacro` editor window |
| `storage.lua` | Loading and saving your macro files and settings |
| `usable.lua` | Checks whether a spell, ability, item or gear can be used, and the `/xm if` conditions |
| `themes.lua` | Themes, layout and extra-row settings |
| `xiui.lua` | Reading XIUI's hotbar and crossbar macros for the import |
| `share.lua` | Share codes and sending macros to other players |
| `sc.lua`, `scdata.lua` | Skillchain and magic burst markers |
| `at.lua`, `atlist.lua` | Auto-translate `{Name}` phrases |
| `winsnap.lua` | Window snapping |
| `macros\` | Your macros, one file per character |

## Install

1. Copy the `xmacro` folder into your HorizonXI Ashita `addons` folder, so you have `...\HorizonXI\Game\addons\xmacro\xmacro.lua`.
2. In game type `/addon load xmacro`. To load it every time, add `/addon load xmacro` to your Ashita startup script (`scripts\default.txt`).
3. Type `/xm import` to copy your game macros over, then `/xmacro` to open the editor.

## How it works

Ctrl and Alt each have their own bar. Each bar shows two sets at once: the first set of the pair on top and the second below (sets 1-2, 3-4, and so on). The macro bar works like it does on a controller: once it opens, it stays open until you pick a macro or cancel.

**Keyboard**
- Tap Ctrl or Alt to open that bar. Then press 1-0 to run a macro, or use the arrow keys and Enter. Esc closes it.
- Tapping the same key again closes the bar, and tapping the other one switches to it.
- Holding Ctrl or Alt and pressing 1-0 still runs the macro straight away, like before.
- Hold Ctrl or Alt and press Up/Down to move two sets at a time (Up = back, Down = forward), Left/Right to move along the row, and Enter to run the highlighted macro. You stay on the same position when the set changes.

**Xbox controller**
- LB opens the Ctrl bar and RB opens the Alt bar. Pressing the same bumper again closes it.
- D-pad left/right moves along the row (hold any direction to keep moving quickly, like the game), up/down moves between the two sets shown. A runs the macro and B closes.
- Hold LB or RB and press D-pad Up/Down to move two sets at a time (Up = back, Down = forward). D-pad Left/Right moves along the row while holding. X and Y also move two sets back or forward while the bar is open.
- The bar remembers the last macro you were on for each row, even after a reload.
- Both XInput and DirectInput controller modes work. To leave the controller alone, put `controller = false` in your macro file.

**Everything else**
- The game's own macro popup is hidden, and its old macros can't fire. `/xm palette` brings the game's popup back. Ctrl/Alt with any other key (Ctrl+R to reply to a tell, and so on) still reaches the game (the game sees Ctrl/Alt a moment before the other key); only Ctrl/Alt alone, with 1-0, or with the arrows/Enter is kept for xmacro.
- Ctrl+R always starts at the last person who sent you a tell; press it again while the chat line is open to go further back. (The game on its own keeps its place in the list between uses.) xmacro remembers the last 10 senders since it loaded. `/xm reply off` goes back to the game's own behaviour.
- Lines run in order. `/wait N` on its own line, or `<wait N>` at the end of a line, pauses like the game does.
- Pressing another macro while one is still waiting cancels the first, like the game.
- Chat lines (say, party, linkshell, tell, shout, yell, emote, or a line with no `/`) are sent at least 1.2 seconds apart, so the game doesn't drop the second one. Other lines aren't slowed down. Change the gap with `/xm chatdelay 1.5` (0 turns it off). It's saved per character.
- Automatic waits: after `/item`, `/ja`, `/pet` or `/ws`, the game ignores your next action for a moment, so xmacro waits before the next action line (`/item`, `/ja`, `/pet`, `/ws`, `/ma`, `/ra`, `/heal`, `/attack` and similar). The defaults are `/item` 2s, `/ja` 1.5s, `/pet` 1.2s and `/ws` 2s. So `/item "Ginger Cookie" <me>` then `/heal` needs no `/wait`. Chat and other lines don't wait. `/equip` lines wait for the action before them (so ammo isn't taken off before Call Beast has used it), and the next `/ja`, `/pet` or `/item` waits 1s after an `/equip` so the new gear is on (`/xm autowait equip 1.5` to change it). Spells and weapon skills don't wait after `/equip`, so gear swaps stay quick. If you put your own wait in between, only the missing time is added. Spells and ranged attacks get no automatic wait, because their time depends on the spell or your gear, so keep your own waits after those. `/xm autowait` shows the times, `/xm autowait item 2.5` changes one, and `/xm autowait off` turns them off. These settings are saved per character.
- Books are named groups (one per job works well), each with 10 sets unless you pick another number (see Layout). Your last book and set are remembered.
- With `jobs = { WHM = 'whm' }` in your file, changing job switches book for you.

## Editor (`/xmacro`)

- The **Character** list at the top shows every character that has an xmacro file. Pick one to view or edit their macros (changes save to their file). If that character has a book with the same name as the one you were looking at (for example BST), the editor stays on that book and set. Export to a file and import from a file work on whichever character is picked. Importing your in-game macros only works for the character you're logged in as.
- The bar and the editor are hidden at the character select screen.
- Resize the editor by dragging any edge or the bottom-right corner. It remembers the size. If everything doesn't fit, the window scrolls.
- Two tabs at the top: **Macros** (books, sets, macros, copy/paste, delete, import and export) and **Settings** (theme, colours, always on top, extra row, grey out, recast countdown, keeping characters the same, positions, layout, sharing with another player, the auto-translate phrase finder and tooltips).
- Hover over any button or box to see what it does. Untick **Show tooltips** on the Settings tab to turn them off.

- Pick a book, the Ctrl or Alt bar, and a pair of sets (1-2, 3-4, ...). Like the in-game bar, the first set of the pair is the top row and the second the bottom row. Click a slot to edit it.
- Type a name and as many lines as you want. Changes save by themselves a moment after you stop typing (and when you pick another slot or close the editor). Pressing Esc while typing just leaves the box and keeps what you typed.
- The delete buttons sit right under the slots: **Delete selected macro** empties the slot you picked, and **Delete all macros in set N** empties that set after you confirm. Pick **Ctrl and Alt**, **Ctrl only** or **Alt only** next to it to clear just one bar.
- **New book** and **Rename book** use the box next to the book list. **Delete selected book** and **Delete all books** sit next to the book list and ask you to confirm first. **Delete several books** opens a list of every book with tick boxes (plus **All** / **None**); tick the ones you want gone and press **Delete N picked books**, then confirm. Books stay in the order they were made or imported. `/xm book 3` picks the 3rd book in that order.
- **Copy book** (next to **Rename book**) copies the whole book, every set. Then press **Paste book**. Pick **Paste over** to replace the book you're looking at, and either keep its name or type a new one (**Use <copied name>** fills in the copied book's name). Or pick **Paste as a new book** and give it a name. Replacing a book asks you to confirm first. You can paste into another character too: copy, pick the character at the top, then paste.
- **Copy sets** (under the macro boxes): type the first and last set (the same number for one set, or press **This set**) pick **Ctrl and Alt**, **Ctrl only** or **Alt only**, and press **Copy**. Then pick the set to paste at, in any book (or another character's), and press **Paste**. A copy of one bar can go **into Ctrl** or **into Alt**, so you can also copy Ctrl macros to Alt; the other bar of the target sets is left alone. Pasting over sets that have macros asks first, and pasting past a book's last set gives that book more sets. **Clear copy** forgets it.
- **Move them to set**: on the same row, moves the sets you typed (only the bars picked: both, Ctrl or Alt) so they start at another set in the same book. The sets in between shift over to make room, so nothing is lost (moving set 2 to set 5 turns 1 2 3 4 5 into 1 3 4 5 2).
- Tick "Switch to this book when I change to JOB" to link a book to your current job.
- **Selected box colour** (Settings tab, next to Theme): tick it and pick a colour for the box you're on in the bar (and the picked slot in the editor). Untick it to use the theme's colour.
- **Always on top** (Settings tab): keeps the macro bar and the editor in front of other addon windows. Click another addon's window and that one stays in front until you click xmacro's window again, or open the bar or the editor. Other windows also come forward while you drag or type in them, and it pauses while a dropdown or colour picker is open or while you type in the chat line.
- The mouse pointer is drawn while the editor is open or the mouse is over the bar, so it no longer disappears.
- **Box colour**: tick it next to the Name box and pick a colour to give that macro's box its own colour on the bar and in the editor. Untick it to go back to the theme's colour. Copy/Paste carries the colour too.
- **Run Now** runs what is in the box. **Copy** and **Paste** copy a macro from one slot to another.
- The editor saves to `macros\<CharacterName>.lua`. If you had written that file by hand, the first save keeps a `.bak` copy of it.

### Using the controller in the editor

While the editor is open, the controller drives it (the macro bar stays closed). A yellow cursor moves over three parts, top to bottom: the macro slots, then **Delete selected / Delete all**, then **Run Now, Copy, Paste**.

| Button | Does |
|---|---|
| D-pad | Move the cursor (hold a direction to move quickly). Up/Down go by row through the slots, then down to the delete row and the button row |
| A | Pick the slot under the cursor, or press the button under it |
| B | Cancel "Delete all", or jump the cursor back to the picked slot |
| LB / RB | Ctrl bar / Alt bar (RB again: the extra row, when it's on) |
| X / Y | Previous / next page of sets |
| B three times quickly | Cancel what you were doing and close the editor (works even with the bar open or "Use the controller here" off) |
| Esc three times quickly (keyboard) | Same: cancel and close the editor |
| Back | Close the editor |

"Delete all" asks first: press A again to confirm, or B to cancel. Untick **Use the controller here** to give the controller back to the game while the editor stays open.

## Extra row

Tick **Extra row** in `/xmacro` (next to Theme) to get one more row of 10 macros for special things such as Warp, Reraise, Food, Sneak and Invisible. The extra row is the same in every book and set.

- **Keyboard:** Ctrl+Alt+1-0 runs a macro. Tap Ctrl+Alt together to open the row like a bar (arrows and Enter, Esc closes).
- **Controller:** press LB and RB together to open it. Left/Right move, A runs, B closes.
- **Mouse:** click a box.
- **Always show it** keeps the row on screen all the time. Untick it to show the row only when it's open.
- To edit it, pick **Extra row** next to Ctrl/Alt above the slots.
- Drag the **Extra** box at the left end of the row to move it (or use the Position boxes).
- **More extra rows:** in `/xmacro`, the Layout section has **Rows** and **Macros per row** for the extra rows, like the Ctrl/Alt layout, with no fixed limit. Rows are stacked and labelled Extra 1, Extra 2, and so on. Each extra row has 10 macros, so past 10 per row the extra rows sit side by side (20 = two extra rows on one line), and each one's first box says which it is.
- Ctrl+Alt+1-0 runs the macros of the extra row in use (the highlighted label). While the extra rows are open, Up/Down moves through the lines and on to the next extra row. Holding a bumper (or Ctrl/Alt) with Up/Down, or X/Y in the editor, jumps a whole row. Click an "Extra N" label to make it the row in use. `/xm run extra <1-10> <row>` runs one directly.
- Extra-row macros run side by side. Press Sneak and then Invisible and both keep going, each with its own waits. A Ctrl/Alt macro doesn't stop them either. When two running macros both want to do something, the second one waits a moment (3s after an item) so they don't cancel each other. Pressing the same extra box again restarts it, and `/xm stop` stops them all.

## Position

The **Position** boxes on the Settings tab of `/xmacro` place the bar (Bar X / Bar Y) and the extra row (Extra row X / Extra row Y) separately, in screen pixels. **Preview bar** shows both while you adjust them. Each character keeps its own positions (see Settings for each character).

## Keeping all characters' macros the same

Tick **Keep all characters' macros the same** on the Settings tab of `/xmacro` (or type `/xm sync on`). xmacro first asks before it copies the character you're looking at in the editor to every other character. Each of their old files is kept as `macros\<name>.presync.bak`.

From then on, any change to one character's macros is copied to the others: books, sets, job links and the extra row. Untick it (or `/xm sync off`) to stop.

## Settings for each character

Each character has its own settings: everything on the Settings tab (kept in `settings_<name>.txt`), plus the ones in its macro file such as chat delay, auto waits, Ctrl+R reply, skillchain markers and skipping unusable lines. A character with no file yet starts from `settings.txt`.

To give all your characters the same settings, tick **Keep all characters' settings the same** on the Settings tab (or `/xm syncsettings on`). It asks first, then copies the character you're looking at to everyone, and from then on a change on one character changes them all. It doesn't touch anyone's macros. Untick it (or `/xm syncsettings off`) and each character starts from those shared settings and can change its own again.

## Sharing macros with other xmacro players

Pick the macro, set or book on the Macros tab of `/xmacro`, then open **Share with another xmacro player** on the Settings tab:

- **Copy share code** (this macro, this set, or the whole book) puts a code starting with `XM1:` on your clipboard. Paste it anywhere (Discord, a text file). Your friend clicks **Paste share code** in `/xmacro` or types `/xm paste`.
- **Send this macro / Send set N** with a player name sends it by tell, a piece every 1.5 seconds (up to 40 tells; use a code for anything bigger, like a whole book). Their xmacro puts the pieces together, keeps them out of the chat log, and asks them to **Accept** (or `/xm accept`, `/xm decline`).

Shared macros never replace your own. They go into a book with the same name, or `<name> (shared)` if you already have one. A shared extra-row macro goes into the first empty box of your extra row. Commands: `/xm share macro|set|book [player]`, `/xm share stop`, `/xm accept`, `/xm decline`, `/xm paste [code]`.

## Greyed-out macros

A macro on the bar is greyed out when none of its action lines can be used right now. One usable line is enough to keep it active.

- `/item` and `/xm use`: you have the item (inventory, temporary items or a wardrobe), and for gear such as Warp Cudgel its recast is over.
- `/ja`: you have the ability and its recast is ready.
- `/pet`: you have a pet and the command's recast is ready. BST Ready moves (Sheep Charge, Whirl Claws...) share 3 charges on HorizonXI (45s each), so they stay lit until the last charge is used. A move that needs 2 charges (Sheep Song, Rage, Wild Carrot...) greys out once fewer than 2 are left; the charge cost comes from a built-in list of moves that use 2 or 3 charges (and the game's own data). `/xm charges "Sheep Song"` shows what xmacro sees: the timer, charges left and what the move needs.
- `/ma` (and `/nin`, `/song`): you know the spell, your job and level can cast it, you have the MP, and the recast is ready.
- `/ws`: you have 100% TP.

Other lines (`/equip`, chat, waits) aren't checked, and a macro with no checked lines is always active. A macro whose `/xm if` lines pick nothing (Sneak already on, no food set up for your job) is greyed out too. Turn this off with **Grey out unusable macros** in `/xmacro`.

## Recast countdown

A macro that is waiting for a recast shows how long is left in a small circle on its box: seconds up to 99, then minutes (`3m`), then hours (`1h`). It counts spells, job abilities, pet commands, Ready charges (a 2-charge move counts down to when you'll have 2 charges) and gear such as Warp Cudgel. It only shows on a macro that can't be used right now, so a macro with another option that works (Warp spell on recast but the Cudgel ready) shows no number. For tiered macros it also looks at the `/xm if ja/pet/cast/ready` lines, so the Biscuit macro counts down Reward.

Set it up on the Settings tab of `/xmacro`, under **Grey out unusable macros**: **Recast countdown** turns it on or off, **Where** picks the corner (top left, top right, bottom left, bottom right or centre), **Size** is small, medium or large, and **Circle colour** sets the colour (the number turns dark or white to stay readable). The same settings are in `/xm recast`. They are saved in `settings.txt` for every character.

## Leaving out lines that can't be used

Just before each line of a macro is sent, xmacro checks it and leaves it out if it can't work right now:

- `/ma` (and `/nin`, `/song`): you don't know the spell, your job or level can't cast it, you don't have the MP, or its recast isn't over.
- `/ja` and `/pet`: you don't have the ability (or a pet), or its recast isn't over.
- `/item`: you don't have the item (or, for gear, its recast isn't over).
- `/ws`: you have less than 100% TP.
- `/equip <slot> "Item"`: you don't have it, or you're already wearing it (equipping it again would take it off). When it was already on, a later `/equip <slot>` in the same macro (the line that takes it off again) is left out too, so it stays on.

So a BLM macro with `/ma "Stone IV"`, `/ma "Stone III"`, `/ma "Stone II"`, `/ma "Stone"` only sends the ones you can cast. The automatic wait after a line that was left out is skipped too. Lines it can't check (chat, `/wait`, `/attack`...) are sent as usual. Turn this off with `/xm skip off`.

**Towns and airships.** In zones where pets can't be called (the towns, Mog houses, the four airships and a few others, from LandSandBoat's zone data), summoning an avatar or spirit and Call Beast / Bestial Loyalty / Call Wyvern count as unusable: those macros grey out, the lines are left out, and `/xm if cast "Ifrit"` is false there.

**Spell tiers.** When a macro's spell can't be cast right now (you haven't learned it, your job or level is too low, not enough MP, or it's on recast), xmacro casts the next tier down that you can: `/ma "Cure IV" <t>` sends Cure III, then Cure II, then Cure. It works for every tiered spell (Cure, Curaga, Stone, Fire, Protect, Shell, Regen, Utsusemi: Ni > Ichi...), in every macro, with nothing to change in them. The tier written in the macro is the highest it uses, so a `Cure II` macro never casts Cure IV. A macro that already lists the tiers itself (like the Stone example above) is left to do that, so nothing is cast twice. The macro stays lit while a lower tier can be cast. Turn it off with `/xm tiers off` or **Use the next spell tier down** on the Settings tab.

**Always use my best tier.** Tick this next to **Box colour** in the editor for a macro (a main heal, say) that should always cast the highest tier you can right now, whatever tier it names: `/ma "Cure" <t>` casts Cure IV if you can, else Cure III, and so on down. Other macros keep stepping down only. Copy and paste carry it.

## Gear you can't use, and items in your satchel

- `/xm if ready "X"` is only true for gear you can actually put on (your job and level), so a tiered macro like Warp moves on to the next option instead of trying gear it can't equip.
- If an `/equip` before `/xm use` doesn't work (you can't change gear right now, for example), xmacro says "Couldn't equip X", doesn't try to use it, and stops that macro so the `/equip <slot>` after it doesn't take off your weapon.
- When a macro has to skip an item because it's in your Mog Satchel (or Sack, Case, Safe...), xmacro tells you which bag it's in so you can move it to your inventory or a wardrobe. It only mentions items the macro would have tried before the option it used, and at most once every 10 seconds per item.
- The Warp, Reraise, Sneak and Invisible extra macros end with an `/echo` line ("Couldn't warp: ...") when there's no way to do it. `/echo` only shows to you; change it to `/p` if you want your party to see it.

## "If you have it" lines

A macro can pick its lines based on what you carry:

```
/xm if cast "Invisible"
/ma "Invisible" <me>
/xm elseif cast "Tonko: Ni"
/ma "Tonko: Ni" <me>
/xm elseif cast "Tonko: Ichi"
/ma "Tonko: Ichi" <me>
/xm elseif ready "Dream Mittens +1"
/equip hands "Dream Mittens +1"
/xm use "Dream Mittens +1" <me>
/wait 8
/equip hands
/xm else
/item "Prism Powder" <me>
/xm end
```

The first condition that's true picks its lines; `/xm else` is used when none are.

- `/xm if have "Item"` / `/xm if nothave "Item"`: you carry it (or don't).
- `/xm if ready "Item"` / `/xm if notready "Item"`: you carry it and, for gear, its recast is over (the wait after equipping doesn't count). So with the mittens on their 2-hour recast, the macro above uses Prism Powder instead.
- `/xm if cast "Spell"` / `/xm if notcast "Spell"`: you can cast it now (you know it, your main or support job is high enough, you have the MP, its recast is over, and for ninjutsu you have the tool, e.g. Shinobi-Tabi for Tonko).
- `/xm if worn "Item"` / `/xm if notworn "Item"`: you're wearing it right now.
- `/xm if buff "Sneak"` / `/xm if notbuff "Sneak"`: that status effect is on you right now (Sneak, Invisible, Reraise, or any other by its in-game name). Wrap a whole macro in `/xm if notbuff "Sneak"` ... `/xm end` and it does nothing while Sneak is up.
- `/xm if tbuff "Poison"` / `/xm if nottbuff "Poison"`: your current target has that status effect. Target yourself (or nothing) and it checks you; target a party member and it checks them, from the party status list the game sends. Anyone else counts as not having it. You still pick who to target, the macro only picks what to cast, e.g. `/xm if tbuff "Paralysis"` / `/ma "Paralyna" <t>` / `/xm elseif tbuff "Poison"` / `/ma "Poisona" <t>` / `/xm end`.
- `/xm if pet "Sheep Song"` / `/xm if ja "Provoke"` (and `notpet` / `notja`): you can use that pet command or job ability right now (you have the pet, the recast is ready, and for Ready moves you have enough charges). Handy to keep a party message from going out when the move can't.
- `/xm if canequip "Item"` / `/xm if notcanequip "Item"`: you carry it and your main job and level can wear it (so a level 60 BST skips Pet Food Zeta and uses Epsilon).
- `/xm if job PLD` / `/xm if notjob PLD`: your main job is PLD. Several jobs work too: `/xm if job RDM WHM`.
- `/xm elseif <condition>` tries another condition when the ones before it were false.

The choice is made when the macro starts.

## Waiting for Sneak before Invisible (`/xm waitbuff`)

`/xm waitbuff "Sneak" 60` holds the rest of the macro until Sneak is on you. Your Invisible macro starts with it, so pressing Sneak and then Invisible puts Invisible up only after Sneak has landed, even when Sneak is waiting 30s for Dream Boots +1.

- While another macro is still running (the Sneak one), it keeps waiting. Once nothing else is running, it gives the effect 6 seconds to land (a spell still casting) and then goes on without it.
- Pressed on its own with nothing else running, it doesn't wait at all.
- It never waits longer than the seconds given (60 if left out).

## Using gear as soon as it's ready (`/xm use`)

`/xm use "Item" <target>` waits until enchanted gear can be used, then uses it:

- It waits out the gear's recast and the delay after equipping it (30s for Dream Boots +1), read from the item itself, so there's no need to guess a `/wait`.
- After it equips the gear, it also waits the gear's own equip delay (from the game's item data, or the wiki's numbers for Warp Cudgel, Reraise Earring/Hairpin and Dream Boots/Mittens +1 and Treat Staff II), so it doesn't fire too early.
- If the use didn't go off, it tries again 4s later, up to 3 tries. The game's "Unable to use item." lines from these tries are hidden, so they don't fill your chat. If all tries fail, xmacro says so once.
- If the gear won't be ready for more than 3 minutes, or you don't have it, it says so and the macro goes on.
- For a normal item (food, scrolls, oils) it's the same as `/item`.

## Skillchain and magic burst markers

While the bar is open, xmacro watches the weapon skills that land on your current target and marks the macros that would do something with them:

- **Round dot on a weapon skill macro** (`/ws`, or a blood pact in a `/pet` macro): using it now would close a skillchain. The dot shows the level number, and its colour says how strong it is:
  - red **1**: level 1 (one element)
  - yellow **2**: level 2 (Fusion, Fragmentation, Gravitation, Distortion)
  - green **3**: level 3 (Light, Darkness); with a gold ring for Light II / Darkness II
- **Purple diamond on a spell macro** (`/ma`, elemental ninjutsu): a skillchain just happened and this spell's element would magic burst it.
- **Skillchain notice**: a box in the upper left of the screen (under where HP/MP/TP usually sit) with a dark backing and a stripe in the skillchain's colour; a bright frame flashes for the first second of each new step. After a weapon skill opens on your target it shows the weapon skill and what it leaves (`Savage Blade > Scission/Detonation  Wait 2`, then `Go! 7`). Each weapon skill that closes moves it on (`Step 2: Fragmentation!  Go! 5`, then `Step 3: Light!` after the next one). Under that, the magic burst row (`Magic burst: Wind/Thunder  6.2s`) and the close row: your weapon skills that would close the next step right then, strongest first, each with its level in the bar's dot colours (`Close with: Savage Blade Lv3 Light   Vorpal Blade Lv2 Fragmentation`). A long list wraps onto more lines, between weapon skills. Your weapon skills are the ones the game says you have plus every `/ws` (or blood pact) in your current book's macros. `Wait` is red and `Go!` green. It fades out as the windows close. It stays on top of every window, the macro bar (Ctrl/Alt, LB/RB), the extra row and the editor included. On the Settings tab: **Skillchain notice** turns it on or off (or `/xm scnotice on|off`), Size picks Small, Medium, **Large** (default) or Huge (or `/xm scnotice size 1-3`), and **Test** (or `/xm scnotice test`) shows a sample for 10 seconds. Hold Shift and drag it to move it any time (or just drag it while the editor is open or a test is showing), and the spot is saved; X and Y are also under the positions.
- The header shows what the target is resonating with, or which elements can burst, with the same weapon skill timer as the chains addon (`Wait 3` in red until the window opens, then `Go! 7` in green counting down to when it closes) and the same burst timer as XIUI's magic burst notification (`Burst: Wind/Thunder 7.3s`).

Summoner avatars count too: their Rage blood pacts open and close skillchains like weapon skills (Punch, Rock Throw up to Predator Claws, Chaotic Strike, Eclipse Bite and the other level 65-70 pacts, with properties from the HorizonXI wiki), so the notice and the dots follow them, and a `/pet` macro with a physical pact shows in "Close with". Magical pacts (Thunderspark, Meteor Strike, Searing Light and the rest) get the magic burst diamond. The macro's first `/ws` or `/ma` line is the one that counts. The weapon skill window matches the chains addon (Ivaar's Skillchains): it opens 3 seconds after a weapon skill and closes 10 seconds after it; after a skillchain the next window closes 9 seconds after it, then 8 after the next step, and so on. The magic burst diamonds match XIUI's burst notification: the burst window opens with the skillchain and closes 8.8 seconds after the first one, then 1 second sooner for each further step. Weapon skill attributes come from the HorizonXI wiki's skillchain list. Only weapon skills that you or other players use are tracked, not blood pacts used as the opener. Turn the markers off or on with `/xm markers off|on`.

## Exporting

**Export this book** or **Export all books** (next to **Use this book now**, above the delete buttons) in the editor (or `/xm export`, `/xm export WHM`) writes two files to `addons\xmacro\exports\`: a readable `.txt` listing every macro, and a `.lua` copy in xmacro's own format that you can keep as a backup or copy into `macros\<CharacterName>.lua` to load it.

Exports use plain book names (one book per job name, such as "BST"), so when you import the file it replaces the matching book, because **Replace books with the same name** is ticked by default.

To clean up, pick a file in the **File** list and press **Delete this file** (removes its .lua and matching .txt), or press **Delete all exports** to empty the exports folder. Both ask you to confirm first.

## Copying books between characters and sharing them

1. On the character that has the books, press **Export all books** or **Export this book**. That makes a `.lua` file in `addons\xmacro\exports\`.
2. To share with someone, send them that `.lua` file. They put it in their own `addons\xmacro\exports\` folder.
3. In the editor, under **Import from a file**, pick the file, then press **Import all books** or pick a book and press **Import this book**.

Books go into the character picked in the **Character** list, so you can copy books to another character without logging in on it. If a book with the same name is already there, it is replaced, because **Replace books with the same name** is ticked by default. Untick it to add the import as "Name (2)" instead. Import files only hold data and can't run anything.

## Importing from XIUI

**Import from XIUI** (next to **Import my game macros** in `/xmacro`), or `/xm xiui`, copies the macros on XIUI's hotbars and crossbar into xmacro. It reads the XIUI profile your character uses (`config\addons\XIUI\<character>_<id>\settings.lua` and `profiles\<profile>.lua`). XIUI's files are only read, never changed.

- Each XIUI palette becomes a book named `XIUI <job>`, for example `XIUI WHM/BLM` or `XIUI WHM/BLM Teleports`.
- Hotbar N goes to set N. Slots 1-10 go on Ctrl and slots 11-20 on Alt.
- The crossbar gets its own `... crossbar` book. Set 1 has L2 on Ctrl and R2 on Alt, set 2 has L2R2 and R2L2, and set 3 has L2x2 and R2x2.
- Spells, abilities, weapon skills, items, pet commands and equip actions become one-line macros with XIUI's target. XIUI "macro" actions keep all their lines.
- Books with the same name are replaced, so you can import again after changing XIUI. Your other books aren't touched.
- `/xm xiui list` shows XIUI's profiles, and `/xm xiui <profile>` imports from another one.

## Copying your game macros

`/xm import` (or the **Import my game macros** button) reads the game's macro files in `FINAL FANTASY XI\USER\<your folder>` and copies in all of the game's books (empty ones too, so the list matches the game), using the book names from the game. The game files are only read, never changed. Books keep the game's order. A game book replaces the xmacro book with the same name, so there is only ever one book per name (no "BST (game)" copies). Older "(game)" copies are removed when the addon loads your file. If more than one character folder is found, the editor lists them so you can pick yours. Auto-translate phrases are copied as they are and show in the editor as `{Phrase}` tags (see Auto-translate below).

## Commands (`/xm` or `/xmacro`)

| Command | What it does |
|---|---|
| `/xmacro` or `/xm` | Open the macro editor |
| `/xm import` | Copy your game macros into xmacro |
| `/xm xiui [profile]` / `/xm xiui list` | Copy XIUI's hotbar and crossbar macros into "XIUI ..." books (see above) |
| `/xm play "<book>" <set> <ctrl\|alt> <slot>` | Run one macro from any book (handy for another addon's buttons, like an XIUI macro) |
| `/xm export [book]` | Export all books, or one book, to the exports folder |
| `/xm delexport <file>` / `/xm delexport all` | Delete one export (its .lua and .txt) or every file in the exports folder |
| `/xm status` | Show book and set |
| `/xm book whm` | Switch book |
| `/xm sync on` / `/xm sync off` | Keep every character's macros the same (copies yours to the others first) |
| `/xm syncsettings on` / `/xm syncsettings off` | Keep every character's settings the same (copies yours to the others first) |
| `/xm run ctrl\|alt\|extra <1-10>` | Run a macro from the bar |
| `/xm use "Item" <me>` | Use gear as soon as it's ready (see above) |
| `/xm waitbuff "Sneak" [seconds]` | In a macro: wait until that effect is on you before going on (see above) |
| `/xm set 3` | Switch to set 3 of the current book |
| `/xm set WHM` or `/xm set WHM 3` | Switch to the WHM book (set 1, or the set given). Book names ignore upper/lower case |
| `/xm pick "Crimson Howl"` or `/xm pick alt 3 [open]` | Put the bar's cursor on that macro of the current set (looked up by name on Ctrl, then Alt), so the bar opens on it; `open` opens the bar now |

| `/xm next` / `/xm prev` | Next / previous set |
| `/xm theme` / `/xm theme Ocean` | List the themes, or switch theme |
| `/xm at <Tab phrase>` | Teach xmacro an auto-translate item or key item so you can type it as `{Name}` (phrases are built in) |
| `/xm chatdelay [seconds]` | Show or set the gap between chat lines in a macro (default 1.2) |
| `/xm markers [on\|off]` | Show or hide the skillchain / magic burst markers on the bar |
| `/xm scnotice [on\|off\|test\|size 1-3]` | Show or hide the skillchain notice, show a sample for 10 seconds, or set its size |
| `/xm charges ["Move"]` | Show Ready's timer, charges left, and what a move needs |
| `/xm recast [on\|off]` / `/xm recast pos tl\|tr\|bl\|br\|c` / `/xm recast size 1-3` | Recast countdown circles on macros: on/off, which corner, how big |
| `/xm tiers [on\|off]` | A spell that can't be cast right now drops to the next tier down (Cure IV > III > II > Cure; on by default) |
| `/xm skip [on\|off]` | Leave out macro lines whose spell, ability or item can't be used right now (on by default) |
| `/xm reply [on\|off]` | Ctrl+R starts at the last person who sent you a tell (on by default) |
| `/xm autowait [on\|off]` / `/xm autowait item 2.5` | Show, turn on/off, or change the automatic waits (item, ja, pet, ws, equip) |
| `/xm list` | Print the macros in the current set |
| `/xm stop` | Stop a running macro |
| `/xm reload` | Reload your macro file |
| `/xm overlay` | Turn the Ctrl/Alt bar on or off |
| `/xm palette` | Hide or show the game's own Ctrl/Alt macro popup |
| `/xm off` / `/xm on` | Give Ctrl/Alt + 1-0 back to the game / take them again |

**Changing book or set from inside a macro.** Put `/xm set 3` or `/xm set SMN 2` on a macro line (for example after summoning, to jump to that avatar's set). xmacro does it quietly, with no chat message. The game's own `/macro set N` and `/macro book N` lines also work inside xmacro macros; `/macro book N` picks the Nth book in your list, so prefer `/xm set <name>`, which keeps working if you reorder your books. Add `/xm pick "Macro name"` on the next line to land the cursor on a macro of the new set, for example `/xm set SMN 4` then `/xm pick "Crimson Howl"` after summoning Ifrit: the next time you open the bar it's on Crimson Howl, ready for Enter or A.

To switch sets with keys like the game, bind them yourself, for example `/bind ^up /xm prev` and `/bind ^down /xm next`.

## Notes

- While the popup is hidden, the game doesn't see Ctrl or Alt at all, so any other in-game Ctrl/Alt shortcut stops working too. Ashita's own `/bind` keys (like Ctrl+V paste) should still work, since Ashita reads those separately.
- `/addon unload xmacro` gives everything back to the game.

## Themes

Pick a colour theme from the **Theme** list on the Settings tab of the editor, or type `/xm theme <name>`. The theme colours both the macro bar and the editor window. Themes: Classic (the game's blue, with the editor in Ashita's normal style), Midnight, Crimson, Forest, Royal, Desert, Ocean and Slate. Each character keeps its own theme (see Settings for each character).

## Layout

In the editor, **Layout** sets how the macro bar and the editor show your macros:

- **Macros per row**: 10 shows each set on one row, 5 shows each set as two rows of 5, and so on. A set has 10 macros (keys 1-0), so past 10 the sets sit side by side: 20 puts two sets on one row, 30 three, and 15 runs one set and half of the next.
- **Sets shown**: how many sets are on screen at once, as many as you like. The set list in the editor pages by the same number (for example 1-3, 4-6...).
- **Sets per book**: how many sets every book has (10 unless you change it). Each book can have its own number: on the Macros tab, **Sets in this book** next to the set list (0 = use the number for every book). The book's own number wins. Lowering either only hides the sets past it; their macros stay and come back if you raise it again.

While the bar is open, Up/Down moves one row, first inside the set and then to the next set on the page. Left/Right moves along the set, and when sets sit side by side it carries on into the next set. Holding Ctrl/Alt or a bumper and pressing Up/Down moves a whole page. The layout is set on the Settings tab, and each character keeps its own.

## Auto-translate

The editor shows auto-translate phrases as tags in curly brackets, like `{Provoke}`. Behind each tag xmacro keeps the game's real code, so the macro still sends a real auto-translate phrase.

Every English auto-translate phrase in the game is built in (2,537 of them, listed in [AUTOTRANSLATE.md](AUTOTRANSLATE.md)), so you can type any of them straight into a macro line, like `/p {Provoke} on <t>!`. Upper or lower case doesn't matter. A name the game uses more than once has its category added, like `{Fire (General Terms)}`.

To find a phrase, open **Auto-translate phrases** on the Settings tab of the editor. Search by name or pick a category, then click a phrase to copy its tag. Paste it with Ctrl+V where you want it in the lines box.

Items and key items aren't in the built-in list. To use one, type `/xm at ` in the game's chat line, press **Tab**, pick it, and press **Enter**. xmacro says `Learned {Name}`, and you can then type that tag. Phrases in your imported game macros are learned automatically. Learned codes are kept in `addons\xmacro\autotranslate.txt`. If xmacro can't name a code, its tag looks like `{AT-02020109}`, which still works. If you save a tag xmacro doesn't know, it says so and keeps your text as typed.

The phrase list comes from Windower's public game resource data. A few later phrases may not exist on HorizonXI's era of the game.

## Window snapping
While you drag a window, its edges snap to the edges of other windows within 10 pixels: this addon's own windows, the windows of jcofer555's other addons that have it (eventtracker, mapnotes, xmacro, infomanager), and the edges of the screen. Side by side windows also line up their tops or bottoms, and stacked windows line up their left or right sides. It lives in `winsnap.lua`, which is the same file in each of those addons. In xmacro the editor snaps when you drag it, the extra rows snap when you drag them by their first label box, and other windows snap to the bar and the extra rows (to the boxes you see).
