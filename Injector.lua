-- AdminPanel.lua
-- LocalScript: place in StarterPlayer > StarterPlayerScripts
-- Tabbed admin menu (Combat / Visuals / Misc / Settings). Right Shift toggles it.
-- Only builds for players listed in the admin config below.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local MarketplaceService = game:GetService("MarketplaceService")
local TeleportService = game:GetService("TeleportService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

----------------------------------------------------------------
-- Admin config  (edit this)
----------------------------------------------------------------
local REQUIRE_ADMIN = false  -- false = everyone gets the panel; true = admins only

local ADMIN_USER_IDS = {
	-- [12345678] = true,   -- add your admins' UserIds here
}
local ADMIN_GROUP_ID = 0     -- optional: set to your group id (0 = disabled)
local ADMIN_MIN_RANK = 200   -- minimum group rank counted as admin

local function isAdmin()
	if RunService:IsStudio() then return true end
	if ADMIN_USER_IDS[player.UserId] then return true end
	if ADMIN_GROUP_ID > 0 then
		local ok, rank = pcall(function()
			return player:GetRankInGroup(ADMIN_GROUP_ID)
		end)
		if ok and rank >= ADMIN_MIN_RANK then return true end
	end
	return false
end

if REQUIRE_ADMIN and not isAdmin() then return end

----------------------------------------------------------------
-- State (all editable from the menu)
----------------------------------------------------------------
local aim = {
	Enabled = true,
	TargetPart = "Head",
	Smoothness = 0.25,
	TeamCheck = false,
	WallCheck = true,
	UseFov = true,
	ShowFov = true,
	FovRadius = 200,
	UseMaxDistance = true,
	MaxDistance = 500, -- studs
}

local esp = {
	Enabled = false,
	Highlight = true,
	Names = true,
	Health = true,
	Distance = true,
	TeamCheck = false,
	ColorIndex = 1,
}

local world = {
	CustomFov = false,
	Fov = 90,
	Fullbright = false,
}

local move = {
	WalkSpeedOn = false,
	WalkSpeed = 32,
	JumpOn = false,
	JumpPower = 80,
	InfJump = false,
	Noclip = false,
	Fly = false,
	FlySpeed = 60,
}

local tools = {
	Selected = nil,
	Spectate = false,
}

local ui = {
	MenuKey = Enum.KeyCode.RightShift,
}

local ESP_COLORS = {
	{ "Red",    Color3.fromRGB(255, 70, 70) },
	{ "Green",  Color3.fromRGB(70, 255, 120) },
	{ "Blue",   Color3.fromRGB(80, 150, 255) },
	{ "Yellow", Color3.fromRGB(255, 220, 70) },
	{ "White",  Color3.fromRGB(255, 255, 255) },
}

----------------------------------------------------------------
-- Helpers
----------------------------------------------------------------
local connections = {}
local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local function getHumanoid()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function getRoot()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function isTeammate(plr)
	return plr.Team ~= nil and plr.Team == player.Team
end

----------------------------------------------------------------
-- COMBAT: camera lock
----------------------------------------------------------------
local currentTarget = nil
local rmbHeld = false

local function getTargetPart(plr)
	local char = plr.Character
	if not char then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end
	return char:FindFirstChild(aim.TargetPart) or char:FindFirstChild("HumanoidRootPart")
end

local function isVisible(part)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character, part.Parent }
	local origin = camera.CFrame.Position
	return workspace:Raycast(origin, part.Position - origin, params) == nil
end

local function isValidTarget(plr)
	if plr == player then return false end
	if aim.TeamCheck and isTeammate(plr) then return false end
	local part = getTargetPart(plr)
	if not part then return false end
	if aim.UseMaxDistance
		and (part.Position - camera.CFrame.Position).Magnitude > aim.MaxDistance then
		return false
	end
	if aim.WallCheck and not isVisible(part) then return false end
	return true
end

local function getClosestToCursor()
	local mousePos = UserInputService:GetMouseLocation()
	local best, bestDist = nil, math.huge

	for _, plr in ipairs(Players:GetPlayers()) do
		if isValidTarget(plr) then
			local part = getTargetPart(plr)
			local screenPos, onScreen = camera:WorldToViewportPoint(part.Position)
			if onScreen then
				local dist = (Vector2.new(screenPos.X, screenPos.Y) - mousePos).Magnitude
				local inFov = (not aim.UseFov) or dist <= aim.FovRadius
				if inFov and dist < bestDist then
					best, bestDist = plr, dist
				end
			end
		end
	end

	return best
end

RunService:BindToRenderStep("AdminCameraLock", Enum.RenderPriority.Camera.Value + 1, function()
	if not (aim.Enabled and rmbHeld) then
		currentTarget = nil
		return
	end

	if not currentTarget or not isValidTarget(currentTarget) then
		currentTarget = getClosestToCursor()
	end

	if currentTarget then
		local part = getTargetPart(currentTarget)
		if part then
			local goal = CFrame.lookAt(camera.CFrame.Position, part.Position)
			camera.CFrame = camera.CFrame:Lerp(goal, aim.Smoothness)
		end
	end
end)

----------------------------------------------------------------
-- VISUALS: ESP
-- Note: Roblox renders at most 31 Highlights at once.
----------------------------------------------------------------
local espObjects = {}

local function removeESP(plr)
	local o = espObjects[plr]
	if o then
		if o.highlight then o.highlight:Destroy() end
		if o.gui then o.gui:Destroy() end
		espObjects[plr] = nil
	end
end

local function createESP(char, adornee)
	local highlight = Instance.new("Highlight")
	highlight.Name = "AdminESPHighlight"
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.FillTransparency = 0.6
	highlight.OutlineTransparency = 0
	highlight.Adornee = char
	highlight.Parent = char

	local gui = Instance.new("BillboardGui")
	gui.Name = "AdminESPLabel"
	gui.Adornee = adornee
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(200, 44)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.Parent = adornee

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 13
	label.TextStrokeTransparency = 0.4
	label.Text = ""
	label.Parent = gui

	return { char = char, highlight = highlight, gui = gui, label = label }
end

local function updateESP()
	local color = ESP_COLORS[esp.ColorIndex][2]
	local camPos = camera.CFrame.Position

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			local char = plr.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local root = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))

			local show = esp.Enabled
				and hum and hum.Health > 0 and root
				and not (esp.TeamCheck and isTeammate(plr))

			if show then
				local o = espObjects[plr]
				if not o or o.char ~= char or not o.gui.Parent then
					removeESP(plr)
					o = createESP(char, root)
					espObjects[plr] = o
				end

				o.highlight.Enabled = esp.Highlight
				o.highlight.FillColor = color
				o.highlight.OutlineColor = color

				local lines = {}
				if esp.Names then
					table.insert(lines, plr.Name)
				end
				local info = {}
				if esp.Health then
					table.insert(info, string.format("%.0f HP", hum.Health))
				end
				if esp.Distance then
					table.insert(info, string.format("%.0fm", (root.Position - camPos).Magnitude))
				end
				if #info > 0 then
					table.insert(lines, table.concat(info, "  |  "))
				end

				o.gui.Enabled = #lines > 0
				o.label.TextColor3 = color
				o.label.Text = table.concat(lines, "\n")
			else
				removeESP(plr)
			end
		end
	end
end

----------------------------------------------------------------
-- VISUALS: FOV circle, custom FOV, fullbright
----------------------------------------------------------------
local playerGui = player:WaitForChild("PlayerGui")

local overlay = Instance.new("ScreenGui")
overlay.Name = "AdminOverlay"
overlay.IgnoreGuiInset = true
overlay.ResetOnSpawn = false
overlay.DisplayOrder = 5
overlay.Parent = playerGui

local fovCircle = Instance.new("Frame")
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = false
fovCircle.Parent = overlay
do
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = fovCircle
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = 1
	stroke.Transparency = 0.3
	stroke.Parent = fovCircle
end

local function updateFovCircle()
	local show = aim.Enabled and aim.UseFov and aim.ShowFov
	fovCircle.Visible = show
	if show then
		local m = UserInputService:GetMouseLocation()
		fovCircle.Size = UDim2.fromOffset(aim.FovRadius * 2, aim.FovRadius * 2)
		fovCircle.Position = UDim2.fromOffset(m.X, m.Y)
	end
end

local fovApplied = false
local function updateCameraFov()
	if world.CustomFov then
		camera.FieldOfView = world.Fov
		fovApplied = true
	elseif fovApplied then
		camera.FieldOfView = 70
		fovApplied = false
	end
end

local lightingOriginal = nil
local function setFullbright(on)
	if on then
		if not lightingOriginal then
			lightingOriginal = {
				Brightness = Lighting.Brightness,
				ClockTime = Lighting.ClockTime,
				FogEnd = Lighting.FogEnd,
				GlobalShadows = Lighting.GlobalShadows,
				Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
			}
		end
		Lighting.Brightness = 2
		Lighting.ClockTime = 14
		Lighting.FogEnd = 1e6
		Lighting.GlobalShadows = false
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
	elseif lightingOriginal then
		for k, v in pairs(lightingOriginal) do
			Lighting[k] = v
		end
		lightingOriginal = nil
	end
end

----------------------------------------------------------------
-- MISC: movement (walk speed, jump, fly, noclip)
----------------------------------------------------------------
local original = {}

local function applyMovement()
	local hum = getHumanoid()
	if not hum then return end

	if move.WalkSpeedOn then
		if original.WalkSpeed == nil then original.WalkSpeed = hum.WalkSpeed end
		hum.WalkSpeed = move.WalkSpeed
	elseif original.WalkSpeed ~= nil then
		hum.WalkSpeed = original.WalkSpeed
		original.WalkSpeed = nil
	end

	if move.JumpOn then
		if original.JumpPower == nil then
			original.UseJumpPower = hum.UseJumpPower
			original.JumpPower = hum.JumpPower
		end
		hum.UseJumpPower = true
		hum.JumpPower = move.JumpPower
	elseif original.JumpPower ~= nil then
		hum.UseJumpPower = original.UseJumpPower
		hum.JumpPower = original.JumpPower
		original.JumpPower = nil
	end
end

connect(UserInputService.JumpRequest, function()
	if move.InfJump then
		local hum = getHumanoid()
		if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
	end
end)

-- Fly
local fly = nil

local function stopFly()
	if fly then
		if fly.att then fly.att:Destroy() end
		if fly.lv then fly.lv:Destroy() end
		if fly.ao then fly.ao:Destroy() end
		if fly.hum and fly.hum.Parent then fly.hum.PlatformStand = false end
		fly = nil
	end
end

local function startFly()
	local root, hum = getRoot(), getHumanoid()
	if not root or not hum then return end

	local att = Instance.new("Attachment")
	att.Name = "AdminFlyAttachment"
	att.Parent = root

	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.MaxForce = math.huge
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VectorVelocity = Vector3.zero
	lv.Parent = root

	local ao = Instance.new("AlignOrientation")
	ao.Attachment0 = att
	ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
	ao.RigidityEnabled = true
	ao.Parent = root

	hum.PlatformStand = true
	fly = { att = att, lv = lv, ao = ao, hum = hum, root = root }
end

local function updateFly()
	if not move.Fly then
		if fly then stopFly() end
		return
	end

	if not fly or not fly.root.Parent then
		fly = nil
		startFly()
	end
	if not fly then return end

	local dir = Vector3.zero
	if not UserInputService:GetFocusedTextBox() then
		local cf = camera.CFrame
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir += cf.LookVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir -= cf.LookVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir += cf.RightVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir -= cf.RightVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir += Vector3.yAxis end
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
			dir -= Vector3.yAxis
		end
	end
	fly.lv.VectorVelocity = dir.Magnitude > 0 and dir.Unit * move.FlySpeed or Vector3.zero

	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude > 0.01 then
		fly.ao.CFrame = CFrame.lookAt(Vector3.zero, flat)
	end
end

-- Noclip
local noclipParts = {}

local function updateNoclip()
	if move.Noclip then
		local char = player.Character
		if char then
			for _, d in ipairs(char:GetDescendants()) do
				if d:IsA("BasePart") and d.CanCollide then
					d.CanCollide = false
					noclipParts[d] = true
				end
			end
		end
	elseif next(noclipParts) then
		for part in pairs(noclipParts) do
			if part.Parent then part.CanCollide = true end
			noclipParts[part] = nil
		end
	end
end

connect(RunService.Stepped, updateNoclip)

----------------------------------------------------------------
-- MISC: player tools (teleport / spectate)
----------------------------------------------------------------
local function listOthers()
	local t = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player then table.insert(t, p) end
	end
	return t
end

local function updateSpectate()
	if not tools.Spectate then return end
	local t = tools.Selected
	local hum = t and t.Character and t.Character:FindFirstChildOfClass("Humanoid")
	if hum and camera.CameraSubject ~= hum then
		camera.CameraSubject = hum
	end
end

local function stopSpectate()
	local hum = getHumanoid()
	if hum then camera.CameraSubject = hum end
end

----------------------------------------------------------------
-- UI: theme + component helpers
----------------------------------------------------------------
local THEME = {
	Bg = Color3.fromRGB(20, 20, 26),
	Title = Color3.fromRGB(13, 13, 18),
	Tab = Color3.fromRGB(30, 30, 40),
	TabActive = Color3.fromRGB(45, 70, 120),
	Border = Color3.fromRGB(60, 80, 125),
	Text = Color3.fromRGB(225, 225, 235),
	Dim = Color3.fromRGB(140, 145, 165),
	Accent = Color3.fromRGB(70, 125, 230),
	Box = Color3.fromRGB(34, 34, 46),
}
local FONT = Enum.Font.GothamMedium
local FONT_BOLD = Enum.Font.GothamBold

local function addStroke(obj, color)
	local s = Instance.new("UIStroke")
	s.Color = color or THEME.Border
	s.Thickness = 1
	s.Parent = obj
	return s
end

local function makeLabel(parent, text, size, color, align)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.Font = FONT
	l.TextSize = size or 12
	l.TextColor3 = color or THEME.Text
	l.TextXAlignment = align or Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

local listening = nil -- function(keycode|nil) awaiting a key press
local checkboxes = {} -- checkboxes that can have keybinds

local gui = Instance.new("ScreenGui")
gui.Name = "AdminPanel"
gui.ResetOnSpawn = false
gui.DisplayOrder = 10
gui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(540, 430)
frame.Position = UDim2.new(0.5, -270, 0.5, -215)
frame.BackgroundColor3 = THEME.Bg
frame.BorderSizePixel = 0
frame.Parent = gui
addStroke(frame)

-- Title bar (drag handle)
local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 26)
titleBar.BackgroundColor3 = THEME.Title
titleBar.BorderSizePixel = 0
titleBar.Parent = frame

local titleLabel = makeLabel(titleBar, "Admin Panel | Game", 12, THEME.Text)
titleLabel.Font = FONT_BOLD
titleLabel.Size = UDim2.new(1, -16, 1, 0)
titleLabel.Position = UDim2.fromOffset(10, 0)

task.spawn(function()
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(game.PlaceId)
	end)
	if ok and info and info.Name then
		titleLabel.Text = "Admin Panel | " .. info.Name
	end
end)

do
	local dragging, dragStart, startPos
	titleBar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging, dragStart, startPos = true, input.Position, frame.Position
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			local d = input.Position - dragStart
			frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
				startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
	end)
end

-- Tabs
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -16, 0, 26)
tabBar.Position = UDim2.fromOffset(8, 32)
tabBar.BackgroundTransparency = 1
tabBar.Parent = frame

local pages, tabButtons = {}, {}

local function switchTab(name)
	for tabName, page in pairs(pages) do
		local active = tabName == name
		page.Visible = active
		tabButtons[tabName].BackgroundColor3 = active and THEME.TabActive or THEME.Tab
		tabButtons[tabName].TextColor3 = active and Color3.new(1, 1, 1) or THEME.Dim
	end
end

local function makePage(name, index)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0.25, -3, 1, 0)
	b.Position = UDim2.new((index - 1) * 0.25, 0, 0, 0)
	b.BackgroundColor3 = THEME.Tab
	b.BorderSizePixel = 0
	b.AutoButtonColor = false
	b.Text = name
	b.Font = FONT_BOLD
	b.TextSize = 12
	b.TextColor3 = THEME.Dim
	b.Parent = tabBar
	addStroke(b)
	b.MouseButton1Click:Connect(function() switchTab(name) end)
	tabButtons[name] = b

	local sf = Instance.new("ScrollingFrame")
	sf.Size = UDim2.new(1, -16, 1, -72)
	sf.Position = UDim2.fromOffset(8, 66)
	sf.BackgroundTransparency = 1
	sf.BorderSizePixel = 0
	sf.ScrollBarThickness = 3
	sf.ScrollBarImageColor3 = THEME.Border
	sf.AutomaticCanvasSize = Enum.AutomaticSize.Y
	sf.CanvasSize = UDim2.new()
	sf.Visible = false
	sf.Parent = frame
	pages[name] = sf

	local function column(xScale, xOffset)
		local c = Instance.new("Frame")
		c.BackgroundTransparency = 1
		c.AutomaticSize = Enum.AutomaticSize.Y
		c.Size = UDim2.new(0.5, -6, 0, 0)
		c.Position = UDim2.new(xScale, xOffset, 0, 0)
		c.Parent = sf
		local list = Instance.new("UIListLayout")
		list.Padding = UDim.new(0, 14)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Parent = c
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 8)
		pad.PaddingBottom = UDim.new(0, 8)
		pad.Parent = c
		return c
	end

	return column(0, 0), column(0.5, 6)
end

-- Section box with the title sitting on the border
local function makeSection(column, title)
	local box = Instance.new("Frame")
	box.Size = UDim2.new(1, 0, 0, 0)
	box.AutomaticSize = Enum.AutomaticSize.Y
	box.BackgroundTransparency = 1
	box.Parent = column
	addStroke(box)

	local tag = makeLabel(box, " " .. title .. " ", 12, THEME.Text)
	tag.Font = FONT_BOLD
	tag.AutomaticSize = Enum.AutomaticSize.X
	tag.Size = UDim2.fromOffset(0, 14)
	tag.Position = UDim2.fromOffset(8, -8)
	tag.BackgroundTransparency = 0
	tag.BackgroundColor3 = THEME.Bg
	tag.ZIndex = 2

	local content = Instance.new("Frame")
	content.Size = UDim2.new(1, 0, 0, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.BackgroundTransparency = 1
	content.Parent = box
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 6)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = content
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 12)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = content

	return content
end

local function addCheckbox(parent, label, tbl, key, opts)
	opts = opts or {}
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 20)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local box = Instance.new("TextButton")
	box.Size = UDim2.fromOffset(14, 14)
	box.Position = UDim2.fromOffset(0, 3)
	box.Text = ""
	box.AutoButtonColor = false
	box.BorderSizePixel = 0
	box.Parent = row
	addStroke(box)

	local text = Instance.new("TextButton")
	text.Size = UDim2.new(1, -96, 1, 0)
	text.Position = UDim2.fromOffset(22, 0)
	text.BackgroundTransparency = 1
	text.Text = label
	text.Font = FONT
	text.TextSize = 12
	text.TextColor3 = THEME.Text
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.Parent = row

	local obj = { keycode = nil }

	local function refresh()
		box.BackgroundColor3 = tbl[key] and THEME.Accent or THEME.Box
	end
	function obj.get() return tbl[key] end
	function obj.Set(v)
		tbl[key] = v
		refresh()
		if opts.onChange then opts.onChange(v) end
	end

	box.MouseButton1Click:Connect(function() obj.Set(not tbl[key]) end)
	text.MouseButton1Click:Connect(function() obj.Set(not tbl[key]) end)
	refresh()

	if opts.bindable then
		local kb = Instance.new("TextButton")
		kb.Size = UDim2.fromOffset(94, 20)
		kb.Position = UDim2.new(1, -94, 0, 0)
		kb.BackgroundTransparency = 1
		kb.Font = FONT
		kb.TextSize = 11
		kb.TextColor3 = THEME.Dim
		kb.TextXAlignment = Enum.TextXAlignment.Right
		kb.Parent = row

		function obj.updateText()
			kb.Text = "Toggle: " .. (obj.keycode and obj.keycode.Name or "None")
		end
		obj.updateText()

		kb.MouseButton1Click:Connect(function()
			kb.Text = "Toggle: ..."
			listening = function(kc)
				obj.keycode = kc
				obj.updateText()
			end
		end)
		table.insert(checkboxes, obj)
	elseif opts.rightText then
		local r = makeLabel(row, opts.rightText, 11, THEME.Dim, Enum.TextXAlignment.Right)
		r.Size = UDim2.fromOffset(94, 20)
		r.Position = UDim2.new(1, -94, 0, 0)
	end

	return obj
end

local function addSlider(parent, label, tbl, key, min, max, step, onChange)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 32)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local nameLabel = makeLabel(row, label, 12, THEME.Text)
	nameLabel.Size = UDim2.new(1, 0, 0, 14)
	local valueLabel = makeLabel(row, "", 11, THEME.Dim, Enum.TextXAlignment.Right)
	valueLabel.Size = UDim2.new(1, 0, 0, 14)

	local bar = Instance.new("TextButton")
	bar.Size = UDim2.new(1, 0, 0, 10)
	bar.Position = UDim2.fromOffset(0, 18)
	bar.Text = ""
	bar.AutoButtonColor = false
	bar.BackgroundColor3 = THEME.Box
	bar.BorderSizePixel = 0
	bar.Parent = row
	addStroke(bar)

	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = THEME.Accent
	fill.BorderSizePixel = 0
	fill.Parent = bar

	local fmt = step < 1 and "%.2f" or "%.0f"
	local function render()
		fill.Size = UDim2.new((tbl[key] - min) / (max - min), 0, 1, 0)
		valueLabel.Text = string.format(fmt .. "/" .. fmt, tbl[key], max)
	end
	local function setValue(v)
		v = min + math.floor((v - min) / step + 0.5) * step
		tbl[key] = math.clamp(v, min, max)
		render()
		if onChange then onChange(tbl[key]) end
	end
	local function fromInput(pos)
		local alpha = math.clamp((pos.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
		setValue(min + (max - min) * alpha)
	end
	render()

	local dragging = false
	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromInput(input.Position)
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			fromInput(input.Position)
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

local function addButton(parent, text, callback)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 22)
	b.BackgroundColor3 = THEME.Box
	b.BorderSizePixel = 0
	b.Text = text
	b.Font = FONT
	b.TextSize = 12
	b.TextColor3 = THEME.Text
	b.Parent = parent
	addStroke(b)
	b.MouseButton1Click:Connect(function()
		if callback then callback() end
	end)
	return b
end

local function addInfo(parent, text)
	local l = makeLabel(parent, text, 12, THEME.Dim)
	l.Size = UDim2.new(1, 0, 0, 16)
	return l
end

local function addKeybind(parent, label, tbl, key)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 20)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local text = makeLabel(row, label, 12, THEME.Text)
	text.Size = UDim2.new(1, -90, 1, 0)

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(90, 20)
	btn.Position = UDim2.new(1, -90, 0, 0)
	btn.BackgroundTransparency = 1
	btn.Font = FONT
	btn.TextSize = 11
	btn.TextColor3 = THEME.Dim
	btn.TextXAlignment = Enum.TextXAlignment.Right
	btn.Text = "[" .. tbl[key].Name .. "]"
	btn.Parent = row

	btn.MouseButton1Click:Connect(function()
		btn.Text = "[...]"
		listening = function(kc)
			if kc then tbl[key] = kc end
			btn.Text = "[" .. tbl[key].Name .. "]"
		end
	end)
end

----------------------------------------------------------------
-- UI: pages
----------------------------------------------------------------

-- COMBAT --------------------------------------------------------
do
	local left, right = makePage("Combat", 1)

	local s1 = makeSection(left, "Camera Lock")
	addCheckbox(s1, "Enable Camera Lock", aim, "Enabled", { rightText = "Hold: RMB" })
	local partBtn
	partBtn = addButton(s1, "", function()
		aim.TargetPart = aim.TargetPart == "Head" and "HumanoidRootPart" or "Head"
		partBtn.Text = "Target: " .. aim.TargetPart
	end)
	partBtn.Text = "Target: " .. aim.TargetPart
	addSlider(s1, "Lock Speed", aim, "Smoothness", 0.05, 1, 0.05)

	local s2 = makeSection(right, "Targeting")
	addCheckbox(s2, "Team Check", aim, "TeamCheck")
	addCheckbox(s2, "Wall Check", aim, "WallCheck")
	addCheckbox(s2, "Use FOV Limit", aim, "UseFov")
	addCheckbox(s2, "Show FOV Circle", aim, "ShowFov")
	addSlider(s2, "FOV Radius", aim, "FovRadius", 30, 600, 5)
	addCheckbox(s2, "Use Max Distance", aim, "UseMaxDistance")
	addSlider(s2, "Max Distance (studs)", aim, "MaxDistance", 25, 2000, 25)
end

-- VISUALS -------------------------------------------------------
do
	local left, right = makePage("Visuals", 2)

	local s1 = makeSection(left, "ESP")
	addCheckbox(s1, "Enable ESP", esp, "Enabled", { bindable = true })
	addCheckbox(s1, "Highlight", esp, "Highlight")
	addCheckbox(s1, "Names", esp, "Names")
	addCheckbox(s1, "Health", esp, "Health")
	addCheckbox(s1, "Distance", esp, "Distance")
	addCheckbox(s1, "Team Check", esp, "TeamCheck")
	local colorBtn
	colorBtn = addButton(s1, "", function()
		esp.ColorIndex = esp.ColorIndex % #ESP_COLORS + 1
		colorBtn.Text = "Color: " .. ESP_COLORS[esp.ColorIndex][1]
		colorBtn.TextColor3 = ESP_COLORS[esp.ColorIndex][2]
	end)
	colorBtn.Text = "Color: " .. ESP_COLORS[esp.ColorIndex][1]
	colorBtn.TextColor3 = ESP_COLORS[esp.ColorIndex][2]

	local s2 = makeSection(right, "Camera")
	addCheckbox(s2, "Custom Field of View", world, "CustomFov")
	addSlider(s2, "Field of View", world, "Fov", 30, 120, 1)

	local s3 = makeSection(right, "World")
	addCheckbox(s3, "Fullbright", world, "Fullbright", { onChange = setFullbright })
end

-- MISC ----------------------------------------------------------
local pingLabel, fpsLabel
do
	local left, right = makePage("Misc", 3)

	local s1 = makeSection(left, "Movement")
	addCheckbox(s1, "Enable Walk Speed", move, "WalkSpeedOn", { bindable = true })
	addSlider(s1, "Walk Speed", move, "WalkSpeed", 16, 250, 1)
	addCheckbox(s1, "Enable Jump Power", move, "JumpOn", { bindable = true })
	addSlider(s1, "Jump Power", move, "JumpPower", 50, 300, 1)
	addCheckbox(s1, "Infinite Jump", move, "InfJump")
	addCheckbox(s1, "Noclip", move, "Noclip", { bindable = true })
	addCheckbox(s1, "Fly (WASD / Space / Ctrl)", move, "Fly", { bindable = true })
	addSlider(s1, "Fly Speed", move, "FlySpeed", 10, 300, 1)

	local s2 = makeSection(right, "Players")
	local selBtn
	local function refreshSel()
		selBtn.Text = "Player: " .. (tools.Selected and tools.Selected.Name or "None")
	end
	selBtn = addButton(s2, "", function()
		local others = listOthers()
		if #others == 0 then
			tools.Selected = nil
		else
			local idx = tools.Selected and table.find(others, tools.Selected) or 0
			tools.Selected = others[idx % #others + 1]
		end
		refreshSel()
	end)
	tools.Selected = listOthers()[1]
	refreshSel()

	connect(Players.PlayerRemoving, function(plr)
		if tools.Selected == plr then
			tools.Selected = nil
			if tools.Spectate then stopSpectate() end
			refreshSel()
		end
	end)

	addButton(s2, "Teleport To Player", function()
		local root = getRoot()
		local t = tools.Selected
		local tr = t and t.Character and t.Character:FindFirstChild("HumanoidRootPart")
		if root and tr then
			root.CFrame = tr.CFrame * CFrame.new(0, 0, 3)
		end
	end)
	addCheckbox(s2, "Spectate Player", tools, "Spectate", {
		onChange = function(v)
			if not v then stopSpectate() end
		end,
	})

	local s3 = makeSection(right, "Character")
	addButton(s3, "Reset Character", function()
		local hum = getHumanoid()
		if hum then hum.Health = 0 end
	end)
	addButton(s3, "Rejoin Server", function()
		pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, player)
		end)
	end)
end

-- SETTINGS ------------------------------------------------------
local unload
do
	local left, right = makePage("Settings", 4)

	local s1 = makeSection(left, "Menu")
	addKeybind(s1, "Menu Key", ui, "MenuKey")
	addButton(s1, "Unload Panel", function() unload() end)

	local s2 = makeSection(right, "Info")
	addInfo(s2, "User: " .. player.Name)
	fpsLabel = addInfo(s2, "FPS: --")
	pingLabel = addInfo(s2, "Ping: --")
end

switchTab("Combat")

----------------------------------------------------------------
-- Main loop + input
----------------------------------------------------------------
local fpsAcc, fpsFrames = 0, 0

connect(RunService.RenderStepped, function(dt)
	camera = workspace.CurrentCamera
	updateESP()
	updateFovCircle()
	updateCameraFov()
	applyMovement()
	updateFly()
	updateSpectate()

	fpsAcc += dt
	fpsFrames += 1
	if fpsAcc >= 0.5 then
		fpsLabel.Text = string.format("FPS: %.0f", fpsFrames / fpsAcc)
		pingLabel.Text = string.format("Ping: %.0f ms", player:GetNetworkPing() * 1000)
		fpsAcc, fpsFrames = 0, 0
	end
end)

connect(UserInputService.InputBegan, function(input, processed)
	-- Rebinding a key
	if listening then
		if input.UserInputType == Enum.UserInputType.Keyboard then
			local fn = listening
			listening = nil
			if input.KeyCode == Enum.KeyCode.Escape then
				fn(nil)
			else
				fn(input.KeyCode)
			end
		end
		return
	end

	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		rmbHeld = true
	end

	if processed then return end

	if input.KeyCode == ui.MenuKey then
		frame.Visible = not frame.Visible
		return
	end

	for _, cb in ipairs(checkboxes) do
		if cb.keycode and cb.keycode == input.KeyCode then
			cb.Set(not cb.get())
		end
	end
end)

connect(UserInputService.InputEnded, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		rmbHeld = false
		currentTarget = nil
	end
end)

connect(Players.PlayerRemoving, removeESP)

----------------------------------------------------------------
-- Unload: restores everything and removes the panel
----------------------------------------------------------------
function unload()
	for _, c in ipairs(connections) do c:Disconnect() end
	table.clear(connections)
	pcall(function() RunService:UnbindFromRenderStep("AdminCameraLock") end)

	for plr in pairs(espObjects) do removeESP(plr) end

	stopFly()
	move.Noclip = false
	updateNoclip()
	move.WalkSpeedOn = false
	move.JumpOn = false
	applyMovement()

	if world.Fullbright then setFullbright(false) end
	if fovApplied then camera.FieldOfView = 70 end
	if tools.Spectate then stopSpectate() end

	gui:Destroy()
	overlay:Destroy()
end
