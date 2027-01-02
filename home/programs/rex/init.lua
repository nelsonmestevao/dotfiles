-- Migrated from ~/.config/ghostty/keybindings

-- Focus panes
rex.bind("cmd+l", "pane.focus", { direction = "right" })
rex.bind("cmd+k", "pane.focus", { direction = "up" })
rex.bind("cmd+j", "pane.focus", { direction = "down" })

-- Split panes
rex.bind("shift+cmd+h", "pane.split", { direction = "down" })
rex.bind("shift+cmd+v", "pane.split", { direction = "right" })

-- Session picker, moved from Rex's default cmd+k
rex.bind("shift+cmd+k", "session.switch")
