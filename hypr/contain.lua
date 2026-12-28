-- ~/dotfiles/hypr/contain.lua
-- Keep new windows on the workspace of whatever launched them.
--
-- Hyprland opens every new window on the workspace you're looking at. So when
-- Claude (in a terminal on workspace 1) opens an image viewer or a browser
-- while you're on workspace 2, the window lands on 2. Here it goes to 1.
--
-- How: every terminal / app launch gets its own systemd scope, and everything
-- started inside it stays in that cgroup, even after detaching (setsid, `&`,
-- a shell that has already exited). A new window whose scope already has a
-- window on one workspace is moved there, without following it.
--
-- Two launches leave that scope, so they are traced back (see `origins` and
-- `from_t3_agent`):
--  * T3 Code runs each agent in a scope of its own (t3code-claude-*.scope), which
--    never has a window. Those count as T3's window, the one used last.
--  * Electron and Chromium apps (Claude) move to a new scope as they start, but
--    their helper processes stay behind in the one they were launched from.
--
-- Left alone:
--  * apps from the launcher or a keybinding (their own scope, or Hyprland's);
--  * a process opening another window of its own (new Chromium / terminal
--    window), so new terminal windows still open where you are;
--  * a scope whose windows sit on more than one workspace (ambiguous);
--  * special workspaces (scratchpads, the quake console).

local function cgroup(pid)
  local f = io.open("/proc/" .. pid .. "/cgroup")
  if not f then return nil end
  local line = f:read("*l")
  f:close()
  return line and line:match("^0::(.+)$")
end

local own = cgroup("self") -- Hyprland's own (keybinding exec_cmd launches)

local function read(path)
  local f = io.open(path)
  if not f then return "" end
  local text = f:read("*a") or ""
  f:close()
  return text
end

-- Every scope this window's process can be traced to, as a set.
local function origins(pid)
  local set = {}
  local function add(p)
    local cg = cgroup(p)
    if cg and cg ~= own and cg:match("%.scope$") then set[cg] = true end
  end
  add(pid)
  for child in read("/proc/" .. pid .. "/task/" .. pid .. "/children"):gmatch("%d+") do
    add(child)
    local crashpad = read("/proc/" .. child .. "/cmdline"):match("%-%-crashpad%-handler%-pid=(%d+)")
    if crashpad then add(crashpad) end
  end
  return set
end

-- Whether a T3 agent launched this process. `uwsm-app` and `gtk-launch` give an app
-- a scope of its own, and then only the environment it inherited still says so.
local function from_t3_agent(pid, set)
  for cg in pairs(set) do
    if cg:find("/app-t3code-agents", 1, true) then return true end
  end
  return ("\0" .. read("/proc/" .. pid .. "/environ")):find("\0T3CODE_THREAD_ID=", 1, true) ~= nil
end

-- The workspace of the T3 Code window used last.
local function t3_workspace()
  local best
  for _, w in ipairs(hl.get_windows()) do
    if w.class == "com.t3tools.T3Code" and w.mapped and w.workspace and (w.workspace.id or 0) > 0
        and (not best or w.focus_history_id < best.focus_history_id) then
      best = w
    end
  end
  return best and best.workspace.id
end

local function contain(win)
  if not (win and win.pid and win.pid > 0 and win.workspace) then return end
  -- Special workspaces (the drop-down console) have no id: leave those alone.
  if (win.workspace.id or 0) <= 0 then return end
  local from = origins(win.pid)
  if not next(from) then return end

  local target
  local seen = {}
  for _, w in ipairs(hl.get_windows()) do
    if w.address ~= win.address and w.mapped and w.workspace and (w.workspace.id or 0) > 0 then
      if w.pid == win.pid then return end
      if seen[w.pid] == nil then seen[w.pid] = from[cgroup(w.pid) or ""] or false end
      if seen[w.pid] then
        if target and target ~= w.workspace.id then return end
        target = w.workspace.id
      end
    end
  end
  if not target and from_t3_agent(win.pid, from) then target = t3_workspace() end

  if target and target ~= win.workspace.id then
    hl.dispatch(hl.dsp.window.move({
      window = "address:" .. win.address, workspace = tostring(target), follow = false,
    }))
  end
end

hl.on("window.open", contain)
