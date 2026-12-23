-- Tile everything: no windows layered on top of others.
-- Omarchy floats a set of windows (installer/update terminals, btop, About,
-- imv, mpv, foot, Steam...). These rules load after Omarchy's defaults and
-- override them. File pickers and save dialogs stay floating on purpose.
-- After editing: hyprctl reload && hyprctl configerrors

-- File dialogs are left out here: this tag rule beats the class rules below.
o.window({
  tag = "floating-window",
  class = "negative:^(folio-chooser|xdg-desktop-portal-gtk)$",
}, { float = false })
o.window("org.omarchy.about", { float = false })
o.window("steam", { float = false })
-- T3 thread windows (bin/t3-window): Chromium --app windows and the thread picker.
o.window("^chrome-127\\.0\\.0\\.1__.*-Default$", { float = false })
o.window("dictatoros.t3-window-pick", { float = false })

-- Keep real dialogs floating (file chooser, save-as, portal prompts).
o.window("xdg-desktop-portal-gtk", { float = true })
-- Since Omarchy 4.6 Folio draws the Open and Save dialogs of other apps.
o.window("folio-chooser", { float = true })
o.window({
  class = "(sublime_text|DesktopEditors|org.gnome.Nautilus)",
  title = "^(Open.*Files?|Open [F|f]older.*|Save.*Files?|Save.*As|Save|All Files|.*wants to [open|save].*|[C|c]hoose.*)",
}, { float = true })
