-- BlockPvP ESP | Luau | Solara-compatible (stock Roblox API only)
-- [workspace layout | PlaceId 104293512812895 | dump 2026-12-18 | folder/part NAMES confirmed from dump]
-- Nametag text lookup (PlayerHitbox.nametag) is UNCONFIRMED: use "Dump structure" to verify.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
for _, key in ipairs({ "__BPEsp", "__BPTroll" }) do
	if env[key] then
		pcall(env[key].destroy)
		env[key] = nil
	end
end

local CFG = {
	folders = { "Bodies" },          -- add "MobRigs" to draw the practice bots
	hitboxFolder = "Entities",
	selfAnchor = "OwnNametagAnchor",
	matchRadius = 6,                 -- studs, uncalibrated: body-to-hitbox and body-to-anchor match
	maxPerFolder = 200,
	defaultColor = Color3.fromRGB(255, 60, 60),
	tickRate = 0.15,
	hitboxScale = 3,                 -- multiplier on PlayerHitbox.Size, uncalibrated
	hitboxMin = 1.5,
	hitboxMax = 8,
	hitboxStep = 0.5,
	boxColor = Color3.fromRGB(80, 200, 255),
	panelKey = Enum.KeyCode.RightShift,
}

local state = { esp = false, hitbox = false, boxes = false, hitboxScale = CFG.hitboxScale }
local conns = {}
local esp = {} -- [Model] = { root, ref, hl, bb, label }
local lastStatus = ""

local function track(c)
	conns[#conns + 1] = c
	return c
end

local function plausible(v)
	local m = v.Magnitude
	return m == m and m < 1e5
end

local function getRoot(model)
	local r = model:FindFirstChild("HumanoidRootPart")
		or model.PrimaryPart
		or model:FindFirstChild("Head")
		or model:FindFirstChildWhichIsA("BasePart", true)
	if r and r:IsA("BasePart") and plausible(r.Position) then return r end
	return nil
end

-- ===== UI =====
local gui = Instance.new("ScreenGui")
gui.Name = "BPEsp"
gui.ResetOnSpawn = false
gui.DisplayOrder = 10000 -- panel was invisible at 0 and drew once raised to 3000 (that test also moved it); cause not isolated further
local okParent = pcall(function()
	gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
end)
if not okParent or not gui.Parent then
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local espFolder = Instance.new("Folder")
espFolder.Name = "ESP"
espFolder.Parent = gui

-- removal tracking: env.__BPEspEvents survives a deleted panel and can be read afterwards
local events = {}
env.__BPEspEvents = events
local destroyedByUs = false
local function ev(s)
	events[#events + 1] = string.format("%.2f %s", os.clock(), s)
end
local guiParent = gui.Parent
ev("created in " .. tostring(guiParent and guiParent.Name))

track(gui.AncestryChanged:Connect(function()
	if destroyedByUs then return end
	if not gui:IsDescendantOf(game) then
		ev("EXTERNAL removal of panel gui")
		local ok = pcall(function() gui.Parent = guiParent end)
		ev("re-parent attempt ok=" .. tostring(ok) .. " parent=" .. tostring(gui.Parent))
	end
end))
track(gui.Destroying:Connect(function()
	if not destroyedByUs then ev("EXTERNAL Destroying fired") end
end))

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(270, 310)
frame.Position = UDim2.fromOffset(40, 120)
frame.BackgroundColor3 = Color3.fromRGB(24, 24, 28)
frame.BorderSizePixel = 0
frame.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 26)
title.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
title.BorderSizePixel = 0
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextColor3 = Color3.fromRGB(235, 235, 240)
title.Text = "BlockPvP ESP  [RShift]"
title.Parent = frame

local function mkButton(text, row)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -16, 0, 28)
	b.Position = UDim2.fromOffset(8, 34 + (row - 1) * 36)
	b.BackgroundColor3 = Color3.fromRGB(52, 52, 62)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.Gotham
	b.TextSize = 14
	b.TextColor3 = Color3.fromRGB(235, 235, 240)
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = frame
	return b
end

local btnEsp = mkButton("ESP: off", 1)
local btnHitbox = mkButton("Hitbox: off", 2)

local btnMinus = mkButton("-", 3)
btnMinus.Size = UDim2.fromOffset(48, 28)
local btnPlus = mkButton("+", 3)
btnPlus.Size = UDim2.fromOffset(48, 28)
btnPlus.Position = UDim2.new(1, -56, 0, 34 + 2 * 36)

local sizeLabel = Instance.new("TextLabel")
sizeLabel.Size = UDim2.new(1, -120, 0, 28)
sizeLabel.Position = UDim2.fromOffset(60, 34 + 2 * 36)
sizeLabel.BackgroundTransparency = 1
sizeLabel.Font = Enum.Font.Gotham
sizeLabel.TextSize = 14
sizeLabel.TextColor3 = Color3.fromRGB(235, 235, 240)
sizeLabel.Text = ""
sizeLabel.Parent = frame

local btnBoxes = mkButton("Show hitbox: off", 4)
local btnLog = mkButton("Remote log: off", 5)
local btnDump = mkButton("Dump structure (copy)", 6)
local btnUnload = mkButton("Unload", 7)

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -16, 0, 18)
statusLabel.Position = UDim2.fromOffset(8, 288)
statusLabel.BackgroundTransparency = 1
statusLabel.Font = Enum.Font.Code
statusLabel.TextSize = 11
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextColor3 = Color3.fromRGB(170, 170, 180)
statusLabel.Text = "idle"
statusLabel.Parent = frame

local ON = Color3.fromRGB(46, 125, 80)
local OFF = Color3.fromRGB(52, 52, 62)

local stickyUntil = 0
local function setStatus(text, sticky)
	if sticky then
		stickyUntil = os.clock() + 6
	elseif os.clock() < stickyUntil then
		return
	end
	if text ~= lastStatus then
		lastStatus = text
		statusLabel.Text = text
	end
end

-- ===== report window (always shown; clipboard is best effort) =====
local popup = Instance.new("Frame")
popup.Size = UDim2.fromOffset(480, 340)
popup.Position = UDim2.fromOffset(330, 120)
popup.BackgroundColor3 = Color3.fromRGB(24, 24, 28)
popup.BorderSizePixel = 0
popup.Visible = false
popup.Parent = gui

local popupTitle = Instance.new("TextLabel")
popupTitle.Size = UDim2.new(1, -60, 0, 26)
popupTitle.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
popupTitle.BorderSizePixel = 0
popupTitle.Font = Enum.Font.GothamBold
popupTitle.TextSize = 13
popupTitle.TextColor3 = Color3.fromRGB(235, 235, 240)
popupTitle.Text = "Report"
popupTitle.Parent = popup

local popupClose = Instance.new("TextButton")
popupClose.Size = UDim2.fromOffset(60, 26)
popupClose.Position = UDim2.new(1, -60, 0, 0)
popupClose.BackgroundColor3 = Color3.fromRGB(120, 50, 50)
popupClose.BorderSizePixel = 0
popupClose.Font = Enum.Font.GothamBold
popupClose.TextSize = 13
popupClose.TextColor3 = Color3.fromRGB(235, 235, 240)
popupClose.Text = "Close"
popupClose.Parent = popup

local popupBox = Instance.new("TextBox")
popupBox.Size = UDim2.new(1, -16, 1, -36)
popupBox.Position = UDim2.fromOffset(8, 32)
popupBox.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
popupBox.BorderSizePixel = 0
popupBox.Font = Enum.Font.Code
popupBox.TextSize = 12
popupBox.TextColor3 = Color3.fromRGB(220, 220, 230)
popupBox.TextXAlignment = Enum.TextXAlignment.Left
popupBox.TextYAlignment = Enum.TextYAlignment.Top
popupBox.MultiLine = true
popupBox.TextWrapped = true
popupBox.ClearTextOnFocus = false
popupBox.Text = ""
popupBox.Parent = popup

local function tryClipboard(text)
	local candidates = {}
	if setclipboard then candidates[#candidates + 1] = setclipboard end
	if toclipboard then candidates[#candidates + 1] = toclipboard end
	if set_clipboard then candidates[#candidates + 1] = set_clipboard end
	if type(Clipboard) == "table" and Clipboard.set then candidates[#candidates + 1] = Clipboard.set end
	for _, fn in ipairs(candidates) do
		if pcall(fn, text) then return true end
	end
	return false
end

local function copyOrShow(label, text)
	popupTitle.Text = label .. "  (Ctrl+A, Ctrl+C if not copied)"
	popupBox.Text = text
	popup.Visible = true
	return tryClipboard(text)
end

local function refresh()
	btnEsp.Text = "ESP: " .. (state.esp and "ON" or "off")
	btnEsp.BackgroundColor3 = state.esp and ON or OFF
	btnHitbox.Text = "Hitbox: " .. (state.hitbox and "ON" or "off")
	btnHitbox.BackgroundColor3 = state.hitbox and ON or OFF
	sizeLabel.Text = string.format("size %.1fx", state.hitboxScale)
	btnBoxes.Text = "Show hitbox: " .. (state.boxes and "ON" or "off")
	btnBoxes.BackgroundColor3 = state.boxes and ON or OFF
end

-- ===== player name resolution =====
local function playerLookup()
	local map = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		map[plr.Name] = plr
		map[plr.DisplayName] = plr
		map[tostring(plr.UserId)] = plr
	end
	return map
end

local function resolvePlayer(model, lookup)
	local hit = lookup[model.Name]
	if hit then return hit end
	for _, v in pairs(model:GetAttributes()) do
		if typeof(v) == "Instance" and v:IsA("Player") then return v end
		hit = lookup[tostring(v)]
		if hit then return hit end
	end
	for _, ch in ipairs(model:GetChildren()) do
		if ch:IsA("ValueBase") then
			local ok, v = pcall(function() return ch.Value end)
			if ok then
				if typeof(v) == "Instance" and v:IsA("Player") then return v end
				hit = lookup[tostring(v)]
				if hit then return hit end
			end
		end
	end
	return nil
end

-- ===== ESP =====
local function dropEsp(m)
	local e = esp[m]
	if e then
		e.hl:Destroy()
		e.bb:Destroy()
		esp[m] = nil
	end
end

local function clearEsp()
	for m in pairs(esp) do
		dropEsp(m)
	end
end

local function buildEsp(model, root)
	local hl = Instance.new("Highlight")
	hl.Adornee = model
	hl.FillTransparency = 0.6
	hl.OutlineTransparency = 0
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Parent = espFolder

	local bb = Instance.new("BillboardGui")
	bb.Adornee = root
	bb.AlwaysOnTop = true
	bb.Size = UDim2.fromOffset(160, 48)
	bb.StudsOffset = Vector3.new(0, 3, 0)
	bb.MaxDistance = math.huge
	bb.Parent = espFolder

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 13
	label.TextStrokeTransparency = 0.4
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = ""
	label.Parent = bb

	return { root = root, ref = root, hl = hl, bb = bb, label = label }
end

local function collectCandidates(out)
	local found = 0
	for _, fname in ipairs(CFG.folders) do
		local folder = workspace:FindFirstChild(fname)
		if folder then
			found += 1
			local count = 0
			for _, ch in ipairs(folder:GetChildren()) do
				if ch:IsA("Model") then
					out[ch] = true
					count += 1
				elseif ch:IsA("Folder") then
					for _, sub in ipairs(ch:GetChildren()) do
						if sub:IsA("Model") then
							out[sub] = true
							count += 1
						end
						if count >= CFG.maxPerFolder then break end
					end
				end
				if count >= CFG.maxPerFolder then break end
			end
		end
	end
	return found
end

local function collectHitboxes()
	local list = {}
	local f = workspace:FindFirstChild(CFG.hitboxFolder)
	if f then
		for _, ch in ipairs(f:GetChildren()) do
			if ch:IsA("BasePart") and ch.Name == "PlayerHitbox" and plausible(ch.Position) then
				list[#list + 1] = ch
			end
		end
	end
	return list
end

local function nearestPart(pos, parts, radius)
	local best, bestD = nil, radius
	for _, p in ipairs(parts) do
		local d = (p.Position - pos).Magnitude
		if d < bestD then
			best, bestD = p, d
		end
	end
	return best
end

local function nametagText(part)
	local tag = part:FindFirstChild("nametag")
	if not tag then return nil end
	for _, d in ipairs(tag:GetDescendants()) do
		if d:IsA("TextLabel") and d.Text ~= "" then
			local clean = (d.Text:gsub("<[^>]*>", "")):match("^%s*(.-)%s*$")
			if clean and clean ~= "" then return clean end
		end
	end
	return nil
end

local function findSelfAnchor()
	for _, fname in ipairs(CFG.folders) do
		local f = workspace:FindFirstChild(fname)
		local a = f and f:FindFirstChild(CFG.selfAnchor)
		if a and a:IsA("BasePart") and plausible(a.Position) then return a.Position end
	end
	return nil
end

local function updateEsp()
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position
	local lookup = playerLookup()
	local hitboxes = collectHitboxes()
	local anchorPos = findSelfAnchor()

	local active = {}
	local foldersFound = collectCandidates(active)

	local cand = 0
	local selfModel, selfD = nil, CFG.matchRadius
	for m in pairs(active) do
		cand += 1
		local e = esp[m]
		if e and (not e.root:IsDescendantOf(m) or not m:IsDescendantOf(workspace)) then
			dropEsp(m)
			e = nil
		end
		if not e then
			local root = getRoot(m)
			if root then
				e = buildEsp(m, root)
				esp[m] = e
			end
		end
		if e then
			local torso = m:FindFirstChild("Torso")
			e.ref = (torso and torso:IsA("BasePart")) and torso or e.root
			if anchorPos then
				local d = (e.ref.Position - anchorPos).Magnitude
				if d < selfD then
					selfModel, selfD = m, d
				end
			end
		end
	end

	for m in pairs(esp) do
		if not active[m] then dropEsp(m) end
	end

	local drawn = 0
	for m, e in pairs(esp) do
		local hb = nearestPart(e.ref.Position, hitboxes, CFG.matchRadius)
		local tagName = hb and nametagText(hb)
		local plr = resolvePlayer(m, lookup) or (tagName and lookup[tagName]) or nil
		local hide = (m == selfModel) or (plr == LocalPlayer)

		e.hl.Enabled = not hide
		e.bb.Enabled = not hide
		if not hide then
			local color = CFG.defaultColor
			if plr and plr.Team then color = plr.TeamColor.Color end
			e.hl.FillColor = color
			e.hl.OutlineColor = color
			e.label.TextColor3 = color

			local dist = "?"
			if camPos then
				local d = (camPos - e.ref.Position).Magnitude
				if d == d then dist = tostring(math.floor(d)) end
			end
			local hbSize = "no hitbox"
			if hb then
				hbSize = string.format("hb %.1f x %.1f x %.1f", hb.Size.X, hb.Size.Y, hb.Size.Z)
			end
			e.label.Text = string.format("%s\n%s st\n%s", plr and plr.Name or tagName or m.Name, dist, hbSize)
			drawn += 1
		end
	end

	setStatus(string.format("plr %d | cand %d | drawn %d | self %s | box %d | fold %d/%d",
		#Players:GetPlayers() - 1, cand, drawn, selfModel and "y" or "n", #hitboxes,
		foldersFound, #CFG.folders))
end

local acc = 0
track(RunService.Heartbeat:Connect(function(dt)
	if not state.esp then return end
	acc += dt
	if acc < CFG.tickRate then return end
	acc = 0
	local ok, err = pcall(updateEsp)
	if not ok then
		warn("[BPEsp] " .. tostring(err))
		setStatus("ERR: " .. string.sub(tostring(err), 1, 40))
	end
end))

-- ===== hitbox expander =====
-- Scales workspace.Entities.PlayerHitbox.Size on the client. Whether BlockPvP's server honours
-- client-side hitbox size is UNCONFIRMED: test against a friend and watch if hits register wider.
local hitOrig = {}  -- [BasePart] = original Size
local hitClass = {} -- [BasePart] = "own" | "other"
local hitAcc = 0

local function restoreHitboxes()
	for part, size in pairs(hitOrig) do
		if part.Parent then part.Size = size end
		hitOrig[part] = nil
	end
	table.clear(hitClass)
end

local function classifyHitboxes()
	local hitboxes = collectHitboxes()
	local anchorPos = findSelfAnchor()
	local ownPart = anchorPos and nearestPart(anchorPos, hitboxes, CFG.matchRadius) or nil
	for _, part in ipairs(hitboxes) do
		local tag = nametagText(part)
		local isOwn = (part == ownPart) or (tag ~= nil and (tag == LocalPlayer.Name or tag == LocalPlayer.DisplayName))
		if isOwn then
			if hitOrig[part] then
				part.Size = hitOrig[part]
				hitOrig[part] = nil
			end
			hitClass[part] = "own"
		else
			hitClass[part] = "other"
		end
	end
end

local function enforceHitboxes()
	for part, kind in pairs(hitClass) do
		if not part.Parent then
			hitClass[part] = nil
			hitOrig[part] = nil
		elseif kind == "other" then
			if not hitOrig[part] then
				local s = part.Size
				if plausible(s) then hitOrig[part] = s end
			end
			local orig = hitOrig[part]
			if orig then
				local target = orig * state.hitboxScale
				if part.Size ~= target then part.Size = target end
			end
		end
	end
end

track(RunService.Heartbeat:Connect(function(dt)
	if not state.hitbox then return end
	hitAcc += dt
	if hitAcc >= 0.5 then
		hitAcc = 0
		local ok, err = pcall(classifyHitboxes)
		if not ok then warn("[BPEsp] hitbox classify: " .. tostring(err)) end
	end
	local ok, err = pcall(enforceHitboxes)
	if not ok then warn("[BPEsp] hitbox enforce: " .. tostring(err)) end
end))

-- ===== hitbox outlines =====
-- SelectionBox follows the part's live Size, so this shows what the client currently holds.
local boxes = {} -- [BasePart] = SelectionBox
local boxAcc = 0

local function dropBox(part)
	local b = boxes[part]
	if b then
		b:Destroy()
		boxes[part] = nil
	end
end

local function clearBoxes()
	for part in pairs(boxes) do
		dropBox(part)
	end
end

local function updateBoxes()
	local hitboxes = collectHitboxes()
	local anchorPos = findSelfAnchor()
	local ownPart = anchorPos and nearestPart(anchorPos, hitboxes, CFG.matchRadius) or nil
	local seen = {}
	for _, part in ipairs(hitboxes) do
		local tag = nametagText(part)
		local isOwn = (part == ownPart) or (tag ~= nil and (tag == LocalPlayer.Name or tag == LocalPlayer.DisplayName))
		if not isOwn then
			seen[part] = true
			if not boxes[part] then
				local sb = Instance.new("SelectionBox")
				sb.Adornee = part
				sb.LineThickness = 0.04
				sb.Color3 = CFG.boxColor
				sb.SurfaceColor3 = CFG.boxColor
				sb.SurfaceTransparency = 0.88
				sb.Parent = espFolder
				boxes[part] = sb
			end
		end
	end
	for part in pairs(boxes) do
		if not seen[part] then dropBox(part) end
	end
end

track(RunService.Heartbeat:Connect(function(dt)
	if not state.boxes then return end
	boxAcc += dt
	if boxAcc < 0.25 then return end
	boxAcc = 0
	local ok, err = pcall(updateBoxes)
	if not ok then warn("[BPEsp] boxes: " .. tostring(err)) end
end))

-- ===== outgoing remote logger =====
-- Records RemoteEvent / UnreliableRemoteEvent FireServer calls so the attack remote can be identified.
-- Hooks are installed only while logging and removed on stop. A global __namecall hook was dropped:
-- on Solara it breaks yielding namecalls ("cannot resume dead coroutine"). InvokeServer yields, so it is not hooked.
local logging = false
local remoteStats = {} -- [path] = { n, args, order }
local remoteOrder = 0

local function pathOf(inst)
	local parts = {}
	local cur = inst
	local guard = 0
	while cur and cur ~= game and guard < 12 do
		parts[#parts + 1] = tostring(cur.Name)
		cur = cur.Parent
		guard += 1
	end
	local out = {}
	for i = #parts, 1, -1 do
		out[#out + 1] = parts[i]
	end
	return table.concat(out, ".")
end

local function fmtArg(v, depth)
	local t = typeof(v)
	if t == "Instance" then
		return pathOf(v)
	elseif t == "table" then
		if depth >= 1 then return "{nested}" end
		local parts, n = {}, 0
		for k, x in pairs(v) do
			n += 1
			if n > 8 then
				parts[#parts + 1] = "more"
				break
			end
			parts[#parts + 1] = tostring(k) .. "=" .. fmtArg(x, depth + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return tostring(v)
end

local fnHits = 0
local fnHooks = {} -- { target, old }
local lastSelf, lastStr, lastT = nil, "", 0

local function recordCall(self, method, args)
	pcall(function()
		local cls = self.ClassName
		if cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "UnreliableRemoteEvent" then
			local parts = {}
			for i = 1, args.n do
				parts[i] = fmtArg(args[i], 0)
			end
			local str = string.sub(method .. "(" .. table.concat(parts, ", ") .. ")", 1, 300)
			local now = os.clock()
			-- the same call can arrive through both hook layers within one instant
			if lastSelf == self and lastStr == str and now - lastT < 0.001 then return end
			lastSelf, lastStr, lastT = self, str, now

			local path = pathOf(self)
			local s = remoteStats[path]
			if not s then
				remoteOrder += 1
				s = { n = 0, args = "", order = remoteOrder, cls = cls }
				remoteStats[path] = s
			end
			s.n += 1
			s.args = str
		end
	end)
end

-- server -> client events need no hook: OnClientEvent can be connected directly
local incomingStats = {} -- [path] = { n, args, order }
local incomingOrder = 0
local incomingConns = {}
local hookErr = nil

local function startIncoming()
	for _, d in ipairs(game:GetDescendants()) do
		if d:IsA("BaseRemoteEvent") then
			local ok, conn = pcall(function()
				return d.OnClientEvent:Connect(function(...)
					if not logging then return end
					local args = table.pack(...)
					pcall(function()
						local path = pathOf(d)
						local s = incomingStats[path]
						if not s then
							incomingOrder += 1
							s = { n = 0, args = "", order = incomingOrder }
							incomingStats[path] = s
						end
						s.n += 1
						local parts = {}
						for i = 1, args.n do
							parts[i] = fmtArg(args[i], 0)
						end
						s.args = string.sub("(" .. table.concat(parts, ", ") .. ")", 1, 300)
					end)
				end)
			end)
			if ok and conn then incomingConns[#incomingConns + 1] = conn end
		end
	end
end

local function stopIncoming()
	for _, c in ipairs(incomingConns) do
		pcall(function() c:Disconnect() end)
	end
	table.clear(incomingConns)
end

local function installFnHooks()
	if not hookfunction then
		hookErr = "hookfunction is not defined in this executor"
		return
	end
	local wrap = newcclosure or function(f) return f end
	local samples = {
		{ "RemoteEvent", "FireServer" },
		{ "UnreliableRemoteEvent", "FireServer" },
	}
	for _, sample in ipairs(samples) do
		local okh, errh = pcall(function()
			local className, method = sample[1], sample[2]
			local inst = Instance.new(className)
			local target = inst[method]
			inst:Destroy()
			local old
			old = hookfunction(target, wrap(function(self, ...)
				if logging then
					fnHits += 1
					recordCall(self, method, table.pack(...))
				end
				return old(self, ...)
			end))
			fnHooks[#fnHooks + 1] = { target = target, old = old }
		end)
		if not okh then hookErr = tostring(errh) end
	end
end

local function installHook()
	if #fnHooks > 0 then return true end
	installFnHooks()
	return #fnHooks > 0
end

local function removeHook()
	for _, h in ipairs(fnHooks) do
		pcall(function() hookfunction(h.target, h.old) end)
	end
	table.clear(fnHooks)
end

local function buildRemoteReport()
	local list = {}
	for path, s in pairs(remoteStats) do
		list[#list + 1] = { path = path, n = s.n, args = s.args, order = s.order }
	end
	table.sort(list, function(a, b) return a.order < b.order end)
	local out = {
		string.format("FireServer hooks installed=%d | calls captured=%d | hookfunction=%s newcclosure=%s",
			#fnHooks, fnHits, tostring(hookfunction ~= nil), tostring(newcclosure ~= nil)),
		"hook error: " .. tostring(hookErr),
		"outgoing remote calls (n = count, last args):",
	}
	for _, r in ipairs(list) do
		out[#out + 1] = string.format("%s | n=%d | %s", r.path, r.n, r.args)
	end
	if #list == 0 then out[#out + 1] = "none captured" end

	local ilist = {}
	for path, s in pairs(incomingStats) do
		ilist[#ilist + 1] = { path = path, n = s.n, args = s.args, order = s.order }
	end
	table.sort(ilist, function(a, b) return a.order < b.order end)
	out[#out + 1] = "--- incoming server->client events during the log (n = count, last args) ---"
	for _, r in ipairs(ilist) do
		out[#out + 1] = string.format("%s | n=%d | %s", r.path, r.n, r.args)
	end
	if #ilist == 0 then out[#out + 1] = "none captured" end

	out[#out + 1] = "--- every remote instance in the game (static list) ---"
	local found = 0
	for _, d in ipairs(game:GetDescendants()) do
		if d:IsA("BaseRemoteEvent") or d:IsA("RemoteFunction") then
			found += 1
			if found <= 80 then
				out[#out + 1] = d.ClassName .. " " .. pathOf(d)
			end
		end
	end
	out[#out + 1] = "total " .. found
	return table.concat(out, "\n")
end

-- ===== structure dump =====
local function fmtAttrs(inst)
	local parts = {}
	local n = 0
	for k, v in pairs(inst:GetAttributes()) do
		n += 1
		if n > 15 then break end
		parts[#parts + 1] = k .. "=" .. tostring(v)
	end
	return table.concat(parts, ", ")
end

local function fmtKids(inst, limit)
	local parts = {}
	for i, ch in ipairs(inst:GetChildren()) do
		if i > limit then break end
		local s = ch.ClassName .. ":" .. ch.Name
		if ch:IsA("ValueBase") then
			local ok, v = pcall(function() return ch.Value end)
			if ok then s = s .. "=" .. tostring(v) end
		end
		parts[#parts + 1] = s
	end
	return table.concat(parts, ", ")
end

local function buildReport()
	local out = {}
	local function add(s) out[#out + 1] = s end

	add(string.format("PlaceId %s | StreamingEnabled %s", tostring(game.PlaceId), tostring(workspace.StreamingEnabled)))

	add("--- LocalPlayer ---")
	add("attrs: " .. fmtAttrs(LocalPlayer))
	add("children: " .. fmtKids(LocalPlayer, 25))

	add("--- other players (first 4) ---")
	local shown = 0
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			shown += 1
			if shown > 4 then break end
			add(string.format("%s UserId=%d attrs: %s", plr.Name, plr.UserId, fmtAttrs(plr)))
			add("  children: " .. fmtKids(plr, 15))
		end
	end

	for _, fname in ipairs({ "Entities", "PlayerDummies", "Bodies", "CharacterEquipment", "MobRigs" }) do
		add("--- workspace." .. fname .. " ---")
		local folder = workspace:FindFirstChild(fname)
		if not folder then
			add("missing")
		else
			local kids = folder:GetChildren()
			add("children: " .. #kids .. " | attrs: " .. fmtAttrs(folder))
			for i, ch in ipairs(kids) do
				if i > 6 then break end
				add(string.format("[%d] %s %s | attrs: %s", i, ch.ClassName, ch.Name, fmtAttrs(ch)))
				if i <= 3 then
					add("    kids: " .. fmtKids(ch, 25))
				end
			end
		end
	end

	add("--- PlayerHitbox nametag texts ---")
	for i, hb in ipairs(collectHitboxes()) do
		if i > 6 then break end
		add(string.format("[%d] pos=%s first text=%s", i, tostring(hb.Position), tostring(nametagText(hb))))
		local tag = hb:FindFirstChild("nametag")
		if tag then
			for _, d in ipairs(tag:GetDescendants()) do
				if d:IsA("TextLabel") or d:IsA("TextBox") then
					add("    " .. d:GetFullName() .. " Text=" .. d.Text)
				end
			end
		end
	end

	return table.concat(out, "\n")
end

track(btnDump.MouseButton1Click:Connect(function()
	local ok, report = pcall(buildReport)
	if not ok then
		setStatus("dump ERR: " .. string.sub(tostring(report), 1, 30))
		return
	end
	print("[BPEsp dump]\n" .. report)
	local copied = copyOrShow("Structure dump", report)
	setStatus(copied and "dump copied, window open" or "dump in window: Ctrl+A, Ctrl+C", true)
end))

track(popupClose.MouseButton1Click:Connect(function()
	popup.Visible = false
end))

-- ===== drag =====
local dragging, dragStart, startPos = false, nil, nil
track(title.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = true
		dragStart = i.Position
		startPos = frame.Position
	end
end))
track(UserInputService.InputChanged:Connect(function(i)
	if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
		local d = i.Position - dragStart
		frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end))
track(UserInputService.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
end))

track(UserInputService.InputBegan:Connect(function(i, processed)
	if processed then return end
	if i.KeyCode == CFG.panelKey then
		frame.Visible = not frame.Visible
	end
end))

-- ===== buttons =====
track(btnEsp.MouseButton1Click:Connect(function()
	state.esp = not state.esp
	if state.esp then
		setStatus("starting")
	else
		clearEsp()
		setStatus("idle")
	end
	refresh()
end))

track(btnHitbox.MouseButton1Click:Connect(function()
	state.hitbox = not state.hitbox
	if state.hitbox then
		hitAcc = 1
	else
		restoreHitboxes()
	end
	refresh()
end))

local function stepScale(delta)
	state.hitboxScale = math.clamp(state.hitboxScale + delta, CFG.hitboxMin, CFG.hitboxMax)
	refresh()
end
track(btnMinus.MouseButton1Click:Connect(function() stepScale(-CFG.hitboxStep) end))
track(btnPlus.MouseButton1Click:Connect(function() stepScale(CFG.hitboxStep) end))

track(btnBoxes.MouseButton1Click:Connect(function()
	state.boxes = not state.boxes
	if state.boxes then
		boxAcc = 1
	else
		clearBoxes()
	end
	refresh()
end))

track(btnLog.MouseButton1Click:Connect(function()
	if not logging then
		local hooked = installHook()
		table.clear(remoteStats)
		table.clear(incomingStats)
		remoteOrder = 0
		incomingOrder = 0
		fnHits = 0
		startIncoming()
		logging = true
		btnLog.Text = "Remote log: ON (click to copy)"
		btnLog.BackgroundColor3 = ON
		setStatus(hooked and "logging out+in: swing at someone, click again"
			or "no hook support: logging server->client only, swing, click again", true)
	else
		logging = false
		btnLog.Text = "Remote log: off"
		btnLog.BackgroundColor3 = OFF
		local report = buildRemoteReport()
		removeHook()
		stopIncoming()
		print("[BPEsp remotes]\n" .. report)
		local copied = copyOrShow("Remote log", report)
		setStatus(copied and "remote log copied, window open" or "remote log in window: Ctrl+A, Ctrl+C", true)
	end
end))

-- ===== single cleanup path =====
local function destroy()
	destroyedByUs = true
	ev("destroy() called: " .. debug.traceback())
	state.esp = false
	state.hitbox = false
	state.boxes = false
	logging = false
	removeHook()
	stopIncoming()
	clearBoxes()
	restoreHitboxes()
	clearEsp()
	for _, c in ipairs(conns) do
		pcall(function() c:Disconnect() end)
	end
	table.clear(conns)
	gui:Destroy()
	env.__BPEsp = nil
end

track(btnUnload.MouseButton1Click:Connect(destroy))

env.__BPEsp = { destroy = destroy }
refresh()
