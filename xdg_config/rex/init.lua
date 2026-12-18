-- Rex configuration, migrated from tmux (~/.config/tmux/tmux.conf),
-- Herdr (~/.config/herdr/config.toml) and WezTerm (~/.config/wezterm/wezterm.lua).
-- Ghostty's config.ghostty is empty. Herdr and WezTerm add no bindings here.

-- tmux prefix ctrl+b: send it through to the program (tmux.conf:27)
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })

-- Panes and tabs (tmux.conf:50-75)
rex.bind("ctrl+b>x", "pane.close")
rex.bind("ctrl+b>shift+7", "client.tab.close")
rex.bind("ctrl+b>r", "client.config.reload")
rex.bind("ctrl+b>c", "client.tab.new")
rex.bind("ctrl+b>shift+'", "pane.split", { direction = "down" })
rex.bind("ctrl+b>shift+5", "pane.split", { direction = "right" })
rex.bind("ctrl+b>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+b>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+b>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+b>l", "pane.focus", { direction = "right" })

-- Repeatable bindings (tmux bind -r, tmux.conf:78-85), as plain sequences
rex.bind("ctrl+b>shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("ctrl+b>shift+j", "pane.resize", { amount = 5, direction = "down" })
rex.bind("ctrl+b>shift+k", "pane.resize", { amount = 5, direction = "up" })
rex.bind("ctrl+b>shift+l", "pane.resize", { amount = 5, direction = "right" })
rex.bind("ctrl+b>ctrl+h", "client.tab.previous")
rex.bind("ctrl+b>ctrl+l", "client.tab.next")

-- Repeat mode: ctrl+b then ctrl+r enters it, enter or escape leaves it
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+b>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.bind("repeat/shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("repeat/shift+j", "pane.resize", { amount = 5, direction = "down" })
rex.bind("repeat/shift+k", "pane.resize", { amount = 5, direction = "up" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 5, direction = "right" })
rex.bind("repeat/ctrl+h", "client.tab.previous")
rex.bind("repeat/ctrl+l", "client.tab.next")

-- ── tmux (~/.config/tmux/tmux.conf) ─────────────────────────────────────────
-- Every tmux binding that Rex can run is already above (lines 6-39).
-- The 17 ctrl+b keys that tmux also binds keep the lines above, by your decision.
-- Options, popups, copy-mode tables and plugins have no counterpart in Rex.

-- ── Herdr (~/.config/herdr/config.toml) ─────────────────────────────────────
-- No Herdr binding has a Rex counterpart. [[keys.command]] keys stay unbound.

-- ── Ghostty (config.ghostty) ────────────────────────────────────────────────
-- The file is empty: nothing to migrate.

-- ── WezTerm (~/.config/wezterm/wezterm.lua) ─────────────────────────────────
-- cmd+=, cmd+-, cmd+0, cmd+w, cmd+d and shift+cmd+d do what Rex's defaults do.
-- cmd+v, cmd+c (PasteFrom, CopyTo) and cmd+left, cmd+right (SendString of an
-- escape sequence) have no counterpart, so nothing is written for them.
