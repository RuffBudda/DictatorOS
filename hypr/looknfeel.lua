-- Change the default Omarchy look'n'feel.

-- https://wiki.hypr.land/Configuring/Basics/Variables/#general
-- hl.config({
--   general = {
--     -- No gaps between windows or borders.
--     gaps_in = 0,
--     gaps_out = 0,
--     border_size = 0,
--
--     -- Change to niri-like side-scrolling layout.
--     layout = "scrolling",
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#decoration
-- hl.config({
--   decoration = {
--     -- Use round window corners.
--     rounding = 8,
--
--     -- Dim unfocused windows (0.0 = no dim, 1.0 = fully dimmed).
--     dim_inactive = true,
--     dim_strength = 0.15,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#animations
-- hl.config({
--   animations = {
--     -- Disable all animations.
--     enabled = false,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#layout
-- hl.config({
--   layout = {
--     -- Avoid overly wide single-window layouts on wide screens.
--     single_window_aspect_ratio = { 1, 1 },
--   },
-- })

-- https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/
-- hl.config({
--   scrolling = {
--     -- See only one column per screen instead of two.
--     column_width = 0.97,
--   },
-- })

-- Small rounded corners on windows. Omarchy's shell (menus, popups, lock
-- screen, notifications) mirrors this value, so it rounds those too.
hl.config({
  decoration = {
    rounding = 6,
  },
})

-- 5px around windows and between them, the same as the notification's distance
-- from the screen edge (windowGap in abu.notifications). gaps_in counts once
-- per window, so 2 + 3 makes 5 between two of them.
hl.config({
  general = {
    gaps_in = { top = 2, right = 2, bottom = 3, left = 3 },
    gaps_out = 5,
  },
})

-- Don't jump to another workspace when an app asks for attention (e.g. a
-- terminal finishing a task, or a link opening in the browser). The window
-- is marked urgent instead. Omarchy's default is true.
hl.config({
  misc = {
    focus_on_activate = false,
  },
})
