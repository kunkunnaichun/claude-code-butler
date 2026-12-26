---
name: butler-theme
description: Create or refine a .butlertheme JSON material for Claude Code Butler (Claude Code 管家材质工坊). Use when a user requests a theme, colorway, texture or AI theme prompt result for this app.
---

Return one UTF-8 JSON object without commentary or Markdown fences when the user will paste it. For a file request, save the same object with a .butlertheme extension. Keep it under 64 KiB. Use these ten keys for a material without a layout.

    {"schemaVersion":1,"name":"月港","author":"","base":"liquid","tint":"#173652","accent":"#8FD6F8","strength":58,"radius":18,"border":24,"texture":"plain"}

- Use schemaVersion 1 for color-only files or 2 for files with layout. Choose a new short name without leading dots or surrounding spaces. Leave author empty unless supplied. Both fields allow up to 48 characters. Avoid control characters, angle brackets, slashes, colons, paths, scripts and URLs.
- Pick a base from liquid, classic, aqua, platinum, paper, graphite, sequoia. Use a dark tint with a bright accent for liquid, classic and graphite. Use a pale tint with a deep accent for aqua, platinum and paper. Sequoia follows system appearance.
- Use #RRGGBB colors. Set whole numbers for strength (0–80), radius (0–24) and border (0–100).
- Choose plain, linen, dots or stripes for texture. Keep borders quiet when adding texture.
- Preserve unrelated parameters when refining a supplied design. Check names, keys, enums, colors and ranges before returning it. Never include account or route information.

For a layout request, set schemaVersion to 2 and include exactly one additional key, layout. Preserve existing layout values unless asked to change them. Example value for layout:

    {"terminal":["usage","quota","models","sessions","routes"],"desktop":["quota","controls","routes"],"paired":true,"gap":8,"native":false}

Use unique cards from the respective example arrays. Order controls placement, omission hides a card. Keep controls on desktop and at least one non-quota terminal card. Set gap to an integer from 4 to 16. Set paired to true for adjacent models and sessions in one row. Use native true for original materials or false to apply custom colors.
