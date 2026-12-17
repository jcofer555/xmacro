--[[
  xmacro macro file.

  Copy this file to <YourCharacterName>.lua (same folder) to make one just for
  that character. default.lua is used when no character file exists.

  Layout:  books -> set number (1-10) -> ctrl/alt -> key (1-10, where 10 is the 0 key)

  A macro can be written three ways:
    [1] = '/ja "Provoke" <t>',                              -- one line
    [2] = { '/ma "Cure" <t>', '/p Cure on <t>' },           -- many lines, name made automatically
    [3] = { name = 'Nuke', lines = { ... } },               -- many lines with a short name for the overlay

  Waits work like the game: a line "/wait 2", or "<wait 2>" at the end of a line.
  There is no limit on the number of lines.
--]]

return {
    -- Book used the first time (after that, xmacro remembers your last book/set).
    default_book = 'main',

    -- Optional: switch book automatically when your main job changes.
    jobs = {
        WAR = 'main',
        WHM = 'whm',
    },

    -- Optional: seconds between lines with no wait (0 = send right away, like the game).
    line_delay = 0,

    -- Optional: set to false so xmacro ignores your controller (LB/RB, D-pad, A/B/X/Y).
    controller = true,

    -- Optional: number of sets per book for /xm next and /xm prev.
    sets = 10,

    books = {
        main = {
            [1] = {
                ctrl = {
                    [1] = '/attack <t>',
                    [2] = { name = 'Provoke', lines = {
                        '/ja "Provoke" <t>',
                        '/p Provoke on >> <t> <<',
                    }},
                    [3] = { name = 'Opener', lines = {
                        '/ja "Berserk" <me> <wait 1>',
                        '/ja "Warcry" <me> <wait 1>',
                        '/ja "Aggressor" <me>',
                        '/wait 1',
                        '/ws "Raging Rush" <t>',
                        '/p Raging Rush on <t>',
                        '/echo Opener done',
                    }},
                    [10] = '/heal',
                },
                alt = {
                    [1] = '/ma "Utsusemi: Ichi" <me>',
                },
            },
            [2] = {
                ctrl = {
                    [1] = '/lockon',
                },
            },
        },

        whm = {
            [1] = {
                ctrl = {
                    [1] = { name = 'Cure3', lines = {
                        '/ma "Cure III" <stpc>',
                    }},
                    [2] = { name = 'Curaga', lines = {
                        '/ma "Curaga" <stpc>',
                        '/p Curaga on <t>',
                    }},
                },
                alt = {
                    [1] = '/ma "Protectra" <me>',
                },
            },
        },
    },
}
