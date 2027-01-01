-- Ported from nixos/binds.conf
local mod = "SUPER"
local exec = hl.dsp.exec_cmd
local function b(keys, action, opts)
	hl.bind(mod .. " + " .. keys, action, opts)
end

-- Apps
b("O", exec("obsidian"))
b("SHIFT + O", exec("~/.scripts/obsidian-mount.sh > $XDG_RUNTIME_DIR/vault-debug.log 2>&1"))
b("T", exec("todo"))
b("SHIFT + T", hl.dsp.dpms({ action = "toggle" }))

b("U", exec("kitty -e nvim"))
b("Y", exec("kitty -e yazi"))
b("V", exec("kitty -e faro"))
b("ALT + D", exec("kitty -e dictate"))
b("SHIFT + Y", exec("mpv-clipboard"))
b("D", exec("~/.scripts/toggle_kitty_opacity.sh"))
b("Z", exec("~/.scripts/toggle-touchpad.sh"))
b("C", exec("hyprshot -m region --clipboard-only"))
b("R", exec("~/.scripts/rotate-monitor.sh"))
b("B", exec("firefox"))
b("SHIFT + B", exec("~/.scripts/reload-waybar.sh"))
b("SHIFT + W", exec("~/.scripts/reload-hyprpaper.sh"))
b("E", exec("dolphin")) -- Plasma hosts only (not cosmos)
b("CTRL + RETURN", exec("rofi -show drun"))
b("RETURN", exec('kitty -- zsh -c "zellij attach -c -f $(hostname); exec zsh"'))
b("CTRL + SHIFT + ALT + RETURN", exec("kitty"))
b("SHIFT + RETURN", exec('kitty zsh -ic "v"'))

-- Toggle laptop screen (was hyprctl monitors | grep && hyprctl keyword monitor ...)
b("SHIFT + R", function()
	local m = hl.get_monitor("eDP-1")
	if m and m.enabled then
		hl.monitor({ output = "eDP-1", disabled = true })
	else
		hl.monitor({ output = "eDP-1", mode = "preferred", position = "auto", scale = 1 })
	end
end)

-- Waybar toggle (bindit / bindirt)
b("SUPER_L", exec("pkill -SIGUSR1 waybar"), { ignore_mods = true, transparent = true })
b("SUPER_L", exec("pkill -SIGUSR1 waybar"), { ignore_mods = true, release = true, transparent = true })
b("W", exec("pkill -SIGUSR1 waybar"))

-- Session / window actions
b("Q", hl.dsp.window.close())
b("M", exec("hyprlock"))
b("SHIFT + M", exec("systemctl --user stop graphical-session.target && hyprctl dispatch 'hl.dsp.exit()'"))
b("G", hl.dsp.window.float({ action = "toggle" }))
b("F", hl.dsp.window.fullscreen())
b("P", hl.dsp.window.pseudo())
b("N", hl.dsp.layout("togglesplit"))

-- Media / brightness
hl.bind("XF86MonBrightnessDown", exec("brightnessctl set 10%-"), { repeating = true })
hl.bind("XF86MonBrightnessUp", exec("brightnessctl set 10%+"), { repeating = true })
b("9", exec("brightnessctl set 10%-"), { repeating = true })
b("0", exec("brightnessctl set 10%+"), { repeating = true })
hl.bind("XF86AudioRaiseVolume", exec("wpctl set-volume -l 1.0 @DEFAULT_SINK@ 5%+"))
hl.bind("XF86AudioLowerVolume", exec("wpctl set-volume -l 1.0 @DEFAULT_SINK@ 5%-"))
hl.bind("XF86AudioMute", exec("wpctl set-mute @DEFAULT_SINK@ toggle"))

-- Focus / move / resize
for key, dir in pairs({ H = "left", L = "right", K = "up", J = "down" }) do
	b(key, hl.dsp.focus({ direction = dir }))
	b("SHIFT + " .. key, hl.dsp.window.move({ direction = dir }))
end
for key, d in pairs({ right = { 80, 0 }, left = { -80, 0 }, down = { 0, 50 }, up = { 0, -50 } }) do
	b("SHIFT + " .. key, hl.dsp.window.move({ x = d[1], y = d[2], relative = true }))
	b(key, hl.dsp.window.resize({ x = d[1], y = d[2], relative = true }))
end

-- lan-mouse crosses to the other host when the cursor enters its 1 px edge surface
local function onMonitor(x, y)
	for _, m in ipairs(hl.get_monitors()) do
		if x >= m.x and x < m.x + m.width / m.scale and y >= m.y and y < m.y + m.height / m.scale then
			return true
		end
	end
end
local function lanEdges() -- without the dead ones it leaves between two monitors when they change
	local edges = {}
	for _, e in ipairs(hl.get_layers({ namespace = "LAN Mouse Sharing" })) do
		local x, y, dx, dy = e.x + e.w / 2, e.y + e.h / 2, e.h > e.w and 1 or 0, e.h > e.w and 0 or 1
		if not (onMonitor(x - dx, y - dy) and onMonitor(x + dx, y + dy)) then
			table.insert(edges, e)
		end
	end
	return edges
end
local function moveInside(p, m) -- to p, but at least 40 px off the edges of monitor m
	local function clamp(v, start, size)
		return math.max(start + 40, math.min(v, start + size / m.scale - 40))
	end
	hl.dispatch(hl.dsp.cursor.move({ x = clamp(p.x, m.x, m.width), y = clamp(p.y, m.y, m.height) }))
end

local function cross(e) -- only entering the edge counts, so not from the edge itself
	moveInside(hl.get_cursor_pos(), e.monitor)
	hl.dispatch(hl.dsp.cursor.move({ x = e.x + e.w / 2, y = e.y + e.h / 2 }))
end

-- Watch a cursor on the edge. Once control is back, step off: the next nudge would cross again
local before -- cursor position before CTRL+K
local tries = 0 -- CTRL+K retries left: with the link down, entering the edge only reconnects
local lastCheck = 0
local function watchEdge(last) -- last: what the previous check saw; act when two agree
	lastCheck = lastCheck + 1
	local this = lastCheck
	hl.timer(function()
		if this ~= lastCheck then -- a newer check is pending
			return
		end
		local c = hl.get_cursor_pos()
		for _, e in ipairs(lanEdges()) do
			if c.x >= e.x - 1 and c.x <= e.x + e.w + 1 and c.y >= e.y - 1 and c.y <= e.y + e.h + 1 then
				local away = e.keyboard_interactivity == 1 -- lan-mouse has the keyboard
				if away ~= last then
					watchEdge(away)
				elseif away then
					tries = 0
					watchEdge(away)
				elseif tries > 0 then
					tries = tries - 1
					cross(e)
					watchEdge()
				else
					moveInside(before or c, e.monitor)
					before = nil
				end
				return
			end
		end
		tries = 0 -- the mouse left the edge
	end, { timeout = 250, type = "oneshot" })
end
hl.on("window.active", function() -- also fires when lan-mouse gives the keyboard back
	watchEdge()
end)
local function hasClient() -- a host that's only controlled has nothing to retry
	local f = io.open(os.getenv("HOME") .. "/.config/lan-mouse/config.toml")
	local text = f and f:read("a") or ""
	if f then
		f:close()
	end
	return text:find("[[clients]]", 1, true) ~= nil
end

-- Next monitor; after the last one, the next lan-mouse host
local justBack = false -- the way back lands on the last monitor: visit the others before leaving again
b("CTRL + K", function()
	local mons, current = hl.get_monitors(), 1
	for i, m in ipairs(mons) do
		current = m.focused and i or current
	end
	local edges = lanEdges()
	local edge = edges[#edges] -- the newest
	if edge and current == #mons and (#mons == 1 or not justBack) then
		justBack = true
		before = hl.get_cursor_pos()
		tries = hasClient() and 6 or 0 -- about 3 s
		cross(edge)
		watchEdge()
	elseif #mons > 1 then
		justBack = false
		hl.dispatch(hl.dsp.focus({ monitor = mons[current % #mons + 1].name }))
	end
end)

-- Workspaces: CTRL+H/L previous/next, SUPER+1..8 switch (9/0 = brightness), SHIFT+1..0 move
for i = 1, 10 do
	local key = i % 10
	if i <= 8 then
		b(tostring(key), hl.dsp.focus({ workspace = i }))
	end
	b("SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end
b("CTRL + H", hl.dsp.focus({ workspace = "e-1" }))
b("CTRL + L", hl.dsp.focus({ workspace = "e+1" }))
b("mouse_down", hl.dsp.focus({ workspace = "e+1" }))
b("mouse_up", hl.dsp.focus({ workspace = "e-1" }))
