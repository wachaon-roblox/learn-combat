--!strict
--[[
	TouchControls.client.luau

	【機能概要】
	- スマホ・タブレット等のタッチ専用デバイスのみで表示されるタッチ操作UI
	- 左半分: Roblox標準の移動スティック（TouchGuiのJumpButtonのみ非表示化）
	- 右半分: 以下の8つの操作ボタンをプロシージャルアイコン付きで配置
	  1. アクション（左クリック相当: 斬撃 / 射撃）
	  2. アシスト（右クリック相当: 盾ガード / 狙撃ズーム）
	  3. スキル1（Eキー相当）
	  4. スキル2（Rキー相当）
	  5. 主構え（マウスホイール上相当: melee）
	  6. 副構え（マウスホイール下相当: range）
	  7. ジャンプ（Spaceキー相当）
	  8. ダッシュ（Shiftキー相当: ドッジ＆長押しスプリント）
	- マルチタッチ対応（指がボタン領域外にスライドして離された場合も確実に解除）
]]

-- サービスの取得
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- スマホ・タブレット判定（PC・コンソールでは非表示）
-- ※ タブレットでは KeyboardEnabled が true を返す端末があるため MouseEnabled や直近入力も考慮する
local function isTouchDeviceActive(): boolean
	if GuiService:IsTenFootInterface() or not UserInputService.TouchEnabled then
		return false
	end
	if not UserInputService.MouseEnabled or not UserInputService.KeyboardEnabled then
		return true
	end
	return UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local CONTAINER_WIDTH = 280
local CONTAINER_HEIGHT = 245

local COLORS = {
	BgNormal = Color3.fromRGB(16, 20, 28),
	BgPressed = Color3.fromRGB(48, 58, 76),
	StrokeDefault = Color3.fromRGB(150, 165, 190),
	IconWhite = Color3.fromRGB(245, 248, 255),
	ActionMelee = Color3.fromRGB(255, 125, 80),
	ActionRange = Color3.fromRGB(90, 220, 255),
	AssistMelee = Color3.fromRGB(100, 180, 255),
	AssistRange = Color3.fromRGB(130, 235, 255),
	Jump = Color3.fromRGB(105, 230, 155),
	Dash = Color3.fromRGB(115, 210, 255),
	StanceMain = Color3.fromRGB(255, 200, 90),
	StanceSub = Color3.fromRGB(110, 200, 255),
	CooldownOverlay = Color3.fromRGB(8, 10, 14),
	CooldownText = Color3.fromRGB(255, 210, 120),
}

type SkillMeta = {
	shortName: string,
	endTimeAttr: string,
	durationAttr: string,
	defaultCooldownSec: number,
	accent: Color3,
}

local SKILL_META: { [string]: SkillMeta } = {
	SlashSkill = {
		shortName = "SLASH",
		endTimeAttr = "SlashSkillCooldownEndServerTime",
		durationAttr = "SlashSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.SLASH_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.SlashSkill,
	},
	Tackle = {
		shortName = "TACKLE",
		endTimeAttr = "TackleSkillCooldownEndServerTime",
		durationAttr = "TackleSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.TACKLE_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.Tackle,
	},
	BodySlam = {
		shortName = "SLAM",
		endTimeAttr = "BodySlamSkillCooldownEndServerTime",
		durationAttr = "BodySlamSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.BODY_SLAM_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.BodySlam,
	},
	Blow = {
		shortName = "BLOW",
		endTimeAttr = "BlowSkillCooldownEndServerTime",
		durationAttr = "BlowSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.BLOW_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.Blow,
	},
	Smite = {
		shortName = "SMITE",
		endTimeAttr = "SmiteSkillCooldownEndServerTime",
		durationAttr = "SmiteSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.SMITE_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.Smite,
	},
	Ichimonji = {
		shortName = "ICHIMONJI",
		endTimeAttr = "IchimonjiSkillCooldownEndServerTime",
		durationAttr = "IchimonjiSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.ICHIMONJI_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.Ichimonji,
	},
	Stab = {
		shortName = "STAB",
		endTimeAttr = "StabSkillCooldownEndServerTime",
		durationAttr = "StabSkillCooldownDuration",
		defaultCooldownSec = CombatConfig.STAB_SKILL.COOLDOWN / FRAME_RATE,
		accent = CombatConfig.SKILL_GAUGE_COLORS.Stab,
	},
}

type TouchButtonHandle = {
	button: TextButton,
	stroke: UIStroke,
	iconHolder: Frame,
	label: TextLabel,
	cooldownMask: Frame?,
	cooldownLabel: TextLabel?,
	releaseIfPressed: () -> (),
	setAccent: (color: Color3, activeBg: boolean?) -> (),
}

--------------------------------------------------------------------------------
-- Roblox標準 TouchGui の JumpButton を完全に無効化（左半分の移動スティックは維持）
--------------------------------------------------------------------------------
local suppressedJumpButtons: { [Instance]: boolean } = {}

local function disableDefaultJumpButton(inst: Instance)
	if inst.Name ~= "JumpButton" or not inst:IsA("GuiObject") then
		return
	end
	if suppressedJumpButtons[inst] then
		return
	end
	suppressedJumpButtons[inst] = true

	local function enforceHidden()
		if not isTouchDeviceActive() then
			return
		end
		if inst.Visible then
			inst.Visible = false
		end
		if inst.Active then
			inst.Active = false
		end
		inst.Size = UDim2.fromOffset(0, 0)
		inst.Position = UDim2.fromOffset(-9999, -9999)
		if inst:IsA("ImageButton") or inst:IsA("ImageLabel") then
			inst.ImageTransparency = 1
		end
	end

	enforceHidden()
	inst:GetPropertyChangedSignal("Visible"):Connect(enforceHidden)
	inst:GetPropertyChangedSignal("Active"):Connect(enforceHidden)
end

local watchedTouchGuis: { [Instance]: boolean } = {}

local function hideDefaultJumpButtonIn(touchGui: Instance)
	if watchedTouchGuis[touchGui] then
		return
	end
	watchedTouchGuis[touchGui] = true
	for _, desc in touchGui:GetDescendants() do
		disableDefaultJumpButton(desc)
	end
	touchGui.DescendantAdded:Connect(disableDefaultJumpButton)
end

local existingTouchGui = PlayerGui:FindFirstChild("TouchGui")
if existingTouchGui then
	hideDefaultJumpButtonIn(existingTouchGui)
end
PlayerGui.ChildAdded:Connect(function(child)
	if child.Name == "TouchGui" then
		hideDefaultJumpButtonIn(child)
	end
end)

--------------------------------------------------------------------------------
-- ヘルパー: ベクター風プロシージャルアイコン部品生成
--------------------------------------------------------------------------------
local function addBar(
	parent: Instance,
	pos: UDim2,
	size: UDim2,
	rot: number,
	color: Color3,
	cornerRadius: number?
): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = pos
	f.Size = size
	f.Rotation = rot
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.ZIndex = if parent:IsA("GuiObject") then parent.ZIndex + 1 else 2
	if cornerRadius and cornerRadius > 0 then
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, cornerRadius)
		c.Parent = f
	end
	f.Parent = parent
	return f
end

local function addRing(
	parent: Instance,
	pos: UDim2,
	size: UDim2,
	thickness: number,
	color: Color3
): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = pos
	f.Size = size
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.ZIndex = if parent:IsA("GuiObject") then parent.ZIndex + 1 else 2
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = f
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color
	s.Parent = f
	f.Parent = parent
	return f
end

-- アイコン描画関数群
local function drawSwordIcon(holder: Frame, color: Color3)
	-- 斜め45度の剣（刀身・鍔・柄）
	addBar(holder, UDim2.fromScale(0.54, 0.44), UDim2.fromScale(0.14, 0.58), 45, color, 2)
	addBar(holder, UDim2.fromScale(0.36, 0.62), UDim2.fromScale(0.34, 0.10), 45, color, 2)
	addBar(holder, UDim2.fromScale(0.28, 0.70), UDim2.fromScale(0.10, 0.22), 45, color, 2)
end

local function drawCrosshairIcon(holder: Frame, color: Color3)
	addRing(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.56, 0.56), 2.2, color)
	addBar(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.14, 0.14), 0, color, 99)
	addBar(holder, UDim2.fromScale(0.5, 0.16), UDim2.fromScale(0.08, 0.22), 0, color, 1)
	addBar(holder, UDim2.fromScale(0.5, 0.84), UDim2.fromScale(0.08, 0.22), 0, color, 1)
	addBar(holder, UDim2.fromScale(0.16, 0.5), UDim2.fromScale(0.22, 0.08), 0, color, 1)
	addBar(holder, UDim2.fromScale(0.84, 0.5), UDim2.fromScale(0.22, 0.08), 0, color, 1)
end

local function drawShieldIcon(holder: Frame, color: Color3)
	local body = Instance.new("Frame")
	body.AnchorPoint = Vector2.new(0.5, 0.5)
	body.Position = UDim2.fromScale(0.5, 0.48)
	body.Size = UDim2.fromScale(0.48, 0.56)
	body.BackgroundTransparency = 1
	body.ZIndex = holder.ZIndex + 1
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.25, 0)
	corner.Parent = body
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.4
	stroke.Color = color
	stroke.Parent = body
	body.Parent = holder
	addBar(holder, UDim2.fromScale(0.5, 0.48), UDim2.fromScale(0.08, 0.42), 0, color, 1)
	addBar(holder, UDim2.fromScale(0.5, 0.44), UDim2.fromScale(0.36, 0.08), 0, color, 1)
end

local function drawScopeIcon(holder: Frame, color: Color3)
	addRing(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.66, 0.66), 2, color)
	addRing(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.32, 0.32), 1.6, color)
	addBar(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.10, 0.10), 0, color, 99)
end

local function drawJumpIcon(holder: Frame, color: Color3)
	-- 上向き矢印＋踏み切り線
	addBar(holder, UDim2.fromScale(0.5, 0.50), UDim2.fromScale(0.11, 0.44), 0, color, 2)
	addBar(holder, UDim2.fromScale(0.38, 0.34), UDim2.fromScale(0.28, 0.10), -45, color, 2)
	addBar(holder, UDim2.fromScale(0.62, 0.34), UDim2.fromScale(0.28, 0.10), 45, color, 2)
	addBar(holder, UDim2.fromScale(0.5, 0.80), UDim2.fromScale(0.52, 0.09), 0, color, 2)
end

local function drawDashIcon(holder: Frame, color: Color3)
	-- 二重右シェブロン (>>)
	addBar(holder, UDim2.fromScale(0.34, 0.40), UDim2.fromScale(0.28, 0.10), 42, color, 2)
	addBar(holder, UDim2.fromScale(0.34, 0.58), UDim2.fromScale(0.28, 0.10), -42, color, 2)
	addBar(holder, UDim2.fromScale(0.62, 0.40), UDim2.fromScale(0.28, 0.10), 42, color, 2)
	addBar(holder, UDim2.fromScale(0.62, 0.58), UDim2.fromScale(0.28, 0.10), -42, color, 2)
end

local function drawSkillSlashIcon(holder: Frame, color: Color3)
	-- 交差閃光
	addBar(holder, UDim2.fromScale(0.5, 0.48), UDim2.fromScale(0.64, 0.11), -40, color, 2)
	addBar(holder, UDim2.fromScale(0.5, 0.48), UDim2.fromScale(0.64, 0.11), 40, color, 2)
	addBar(holder, UDim2.fromScale(0.5, 0.48), UDim2.fromScale(0.18, 0.18), 45, color, 2)
end

local function drawSkillBurstIcon(holder: Frame, color: Color3)
	-- 衝撃波ダイヤ
	addBar(holder, UDim2.fromScale(0.5, 0.48), UDim2.fromScale(0.46, 0.46), 45, color, 3)
	addBar(holder, UDim2.fromScale(0.5, 0.48), UDim2.fromScale(0.22, 0.22), 45, COLORS.BgNormal, 2)
end

local function drawStanceToggleIcon(holder: Frame, isRanged: boolean, color: Color3)
	-- 上下切替矢印＋現在の構えミニアイコン
	addBar(holder, UDim2.fromScale(0.24, 0.34), UDim2.fromScale(0.18, 0.08), -40, color, 1)
	addBar(holder, UDim2.fromScale(0.36, 0.34), UDim2.fromScale(0.18, 0.08), 40, color, 1)
	addBar(holder, UDim2.fromScale(0.64, 0.66), UDim2.fromScale(0.18, 0.08), 40, color, 1)
	addBar(holder, UDim2.fromScale(0.76, 0.66), UDim2.fromScale(0.18, 0.08), -40, color, 1)
	if isRanged then
		addRing(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.34, 0.34), 1.8, color)
	else
		addBar(holder, UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.12, 0.42), 40, color, 1)
	end
end

local function clearChildren(frame: Frame)
	for _, child in frame:GetChildren() do
		child:Destroy()
	end
end

--------------------------------------------------------------------------------
-- UI 構築
--------------------------------------------------------------------------------
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TouchControlsGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 15
screenGui.Enabled = false
screenGui.Parent = PlayerGui

local rightContainer = Instance.new("Frame")
rightContainer.Name = "RightControlsContainer"
rightContainer.AnchorPoint = Vector2.new(1, 1)
rightContainer.Position = UDim2.new(1, -14, 1, -14)
rightContainer.Size = UDim2.fromOffset(CONTAINER_WIDTH, CONTAINER_HEIGHT)
rightContainer.BackgroundTransparency = 1
rightContainer.BorderSizePixel = 0
rightContainer.Parent = screenGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = rightContainer

local function updateScale()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local shortSide = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
	uiScale.Scale = math.clamp(shortSide / 430, 0.78, 1.35)
end

updateScale()
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	updateScale()
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
end)
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
end

local allButtonHandles: { TouchButtonHandle } = {}

local function createTouchButton(params: {
	name: string,
	x: number,
	y: number,
	size: number,
	labelText: string,
	accentColor: Color3,
	hasCooldownOverlay: boolean?,
	allowCameraDrag: boolean?,
	onBegan: () -> (),
	onEnded: (() -> ())?,
}): TouchButtonHandle
	local btn = Instance.new("TextButton")
	btn.Name = params.name
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.Position = UDim2.fromOffset(params.x, params.y)
	btn.Size = UDim2.fromOffset(params.size, params.size)
	btn.BackgroundColor3 = COLORS.BgNormal
	btn.BackgroundTransparency = 0.28
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Active = true
	btn.ZIndex = 10
	btn.Parent = rightContainer

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 2
	stroke.Color = params.accentColor
	stroke.Transparency = 0.25
	stroke.Parent = btn

	local iconHolder = Instance.new("Frame")
	iconHolder.Name = "IconHolder"
	iconHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	iconHolder.Position = UDim2.fromScale(0.5, 0.42)
	iconHolder.Size = UDim2.fromScale(0.58, 0.58)
	iconHolder.BackgroundTransparency = 1
	iconHolder.ZIndex = 11
	iconHolder.Parent = btn

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.new(0.5, 0, 1, -4)
	label.Size = UDim2.new(0.92, 0, 0, 12)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.RobotoMono
	label.Text = params.labelText
	label.TextSize = math.max(8, math.floor(params.size * 0.17))
	label.TextColor3 = COLORS.IconWhite
	label.TextStrokeTransparency = 0.5
	label.ZIndex = 12
	label.Parent = btn

	local cooldownMask: Frame? = nil
	local cooldownLabel: TextLabel? = nil
	if params.hasCooldownOverlay then
		local mask = Instance.new("Frame")
		mask.Name = "CooldownMask"
		mask.Size = UDim2.fromScale(1, 1)
		mask.BackgroundColor3 = COLORS.CooldownOverlay
		mask.BackgroundTransparency = 0.25
		mask.BorderSizePixel = 0
		mask.Visible = false
		mask.ZIndex = 13
		mask.Parent = btn
		local maskCorner = Instance.new("UICorner")
		maskCorner.CornerRadius = UDim.new(1, 0)
		maskCorner.Parent = mask

		local cdLbl = Instance.new("TextLabel")
		cdLbl.Name = "CooldownText"
		cdLbl.Size = UDim2.fromScale(1, 1)
		cdLbl.BackgroundTransparency = 1
		cdLbl.Font = Enum.Font.RobotoMono
		cdLbl.Text = ""
		cdLbl.TextSize = math.max(12, math.floor(params.size * 0.26))
		cdLbl.TextColor3 = COLORS.CooldownText
		cdLbl.ZIndex = 14
		cdLbl.Parent = mask

		cooldownMask = mask
		cooldownLabel = cdLbl
	end

	local activeTouch: InputObject? = nil
	local lastDragPos: Vector2? = nil
	local currentAccent = params.accentColor
	local isActiveHighlight = false

	local function setVisualPressed(pressed: boolean)
		local targetSize = if pressed
			then UDim2.fromOffset(math.floor(params.size * 0.92), math.floor(params.size * 0.92))
			else UDim2.fromOffset(params.size, params.size)
		TweenService:Create(btn, TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = targetSize,
		}):Play()
		if pressed then
			btn.BackgroundColor3 = COLORS.BgPressed
			btn.BackgroundTransparency = 0.12
		else
			btn.BackgroundColor3 = if isActiveHighlight then currentAccent else COLORS.BgNormal
			btn.BackgroundTransparency = if isActiveHighlight then 0.62 else 0.28
		end
	end

	local function releaseTouch()
		if activeTouch ~= nil then
			activeTouch = nil
			lastDragPos = nil
			setVisualPressed(false)
			if params.onEnded then
				params.onEnded()
			end
		end
	end

	btn.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch and activeTouch == nil then
			activeTouch = input
			lastDragPos = Vector2.new(input.Position.X, input.Position.Y)
			setVisualPressed(true)
			params.onBegan()
		end
	end)

	if params.allowCameraDrag then
		UserInputService.TouchMoved:Connect(function(input: InputObject)
			if input == activeTouch then
				local currentPos = Vector2.new(input.Position.X, input.Position.Y)
				local prevPos = lastDragPos or currentPos
				local delta = currentPos - prevPos
				lastDragPos = currentPos
				local camCtrl = (shared :: any).CameraController
				if typeof(camCtrl) == "table" and typeof(camCtrl.AddTouchLookDelta) == "function" then
					(camCtrl.AddTouchLookDelta :: (number, number) -> ())(delta.X, delta.Y)
				end
			end
		end)
	end

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input == activeTouch then
			releaseTouch()
		end
	end)

	local handle: TouchButtonHandle = {
		button = btn,
		stroke = stroke,
		iconHolder = iconHolder,
		label = label,
		cooldownMask = cooldownMask,
		cooldownLabel = cooldownLabel,
		releaseIfPressed = releaseTouch,
		setAccent = function(color: Color3, activeBg: boolean?)
			currentAccent = color
			isActiveHighlight = activeBg == true
			stroke.Color = color
			stroke.Transparency = if isActiveHighlight then 0 else 0.25
			if activeTouch == nil then
				btn.BackgroundColor3 = if isActiveHighlight then color else COLORS.BgNormal
				btn.BackgroundTransparency = if isActiveHighlight then 0.62 else 0.28
			end
		end,
	}
	table.insert(allButtonHandles, handle)
	return handle
end

local function getTouchActions(): { [string]: any }?
	local actions = (shared :: any).CombatTouchActions
	if typeof(actions) == "table" then
		return actions
	end
	return nil
end

--------------------------------------------------------------------------------
-- 8つのボタン生成（右半分・親指アーク配置：ATK 1.5倍 / 他 0.8倍 / 接近配置）
--------------------------------------------------------------------------------
local actionBtn = createTouchButton({
	name = "ActionButton",
	x = CONTAINER_WIDTH - 70,
	y = CONTAINER_HEIGHT - 70,
	size = 124,
	labelText = "ATK",
	accentColor = COLORS.ActionMelee,
	allowCameraDrag = true,
	onBegan = function()
		local actions = getTouchActions()
		if actions and typeof(actions.ActionBegan) == "function" then
			actions.ActionBegan()
		end
	end,
	onEnded = function()
		local actions = getTouchActions()
		if actions and typeof(actions.ActionEnded) == "function" then
			actions.ActionEnded()
		end
	end,
})

local assistBtn = createTouchButton({
	name = "AssistButton",
	x = CONTAINER_WIDTH - 172,
	y = CONTAINER_HEIGHT - 46,
	size = 56,
	labelText = "GUARD",
	accentColor = COLORS.AssistMelee,
	allowCameraDrag = true,
	onBegan = function()
		local actions = getTouchActions()
		if actions and typeof(actions.AssistBegan) == "function" then
			actions.AssistBegan()
		end
	end,
	onEnded = function()
		local actions = getTouchActions()
		if actions and typeof(actions.AssistEnded) == "function" then
			actions.AssistEnded()
		end
	end,
})

local jumpBtn = createTouchButton({
	name = "JumpButtonCustom",
	x = CONTAINER_WIDTH - 52,
	y = CONTAINER_HEIGHT - 168,
	size = 52,
	labelText = "JUMP",
	accentColor = COLORS.Jump,
	onBegan = function()
		local actions = getTouchActions()
		if actions and typeof(actions.JumpPress) == "function" then
			actions.JumpPress()
		end
	end,
})
drawJumpIcon(jumpBtn.iconHolder, COLORS.Jump)

local dashBtn = createTouchButton({
	name = "DashButton",
	x = CONTAINER_WIDTH - 142,
	y = CONTAINER_HEIGHT - 142,
	size = 52,
	labelText = "DASH",
	accentColor = COLORS.Dash,
	onBegan = function()
		local actions = getTouchActions()
		if actions and typeof(actions.DodgeBegan) == "function" then
			actions.DodgeBegan()
		end
	end,
	onEnded = function()
		local actions = getTouchActions()
		if actions and typeof(actions.DodgeEnded) == "function" then
			actions.DodgeEnded()
		end
	end,
})
drawDashIcon(dashBtn.iconHolder, COLORS.Dash)

local skill1Btn = createTouchButton({
	name = "Skill1Button",
	x = CONTAINER_WIDTH - 236,
	y = CONTAINER_HEIGHT - 42,
	size = 48,
	labelText = "SKILL1",
	accentColor = COLORS.StanceMain,
	hasCooldownOverlay = true,
	onBegan = function()
		local actions = getTouchActions()
		if actions and typeof(actions.SkillPress) == "function" then
			actions.SkillPress("E")
		end
	end,
})
drawSkillSlashIcon(skill1Btn.iconHolder, COLORS.IconWhite)

local skill2Btn = createTouchButton({
	name = "Skill2Button",
	x = CONTAINER_WIDTH - 208,
	y = CONTAINER_HEIGHT - 108,
	size = 48,
	labelText = "SKILL2",
	accentColor = COLORS.StanceMain,
	hasCooldownOverlay = true,
	onBegan = function()
		local actions = getTouchActions()
		if actions and typeof(actions.SkillPress) == "function" then
			actions.SkillPress("R")
		end
	end,
})
drawSkillBurstIcon(skill2Btn.iconHolder, COLORS.IconWhite)

local stanceToggleBtn = createTouchButton({
	name = "StanceToggleButton",
	x = CONTAINER_WIDTH - 108,
	y = CONTAINER_HEIGHT - 206,
	size = 48,
	labelText = "構えチェンジ",
	accentColor = COLORS.StanceMain,
	onBegan = function()
		local requestSwitch = (shared :: any).CombatRequestStanceSwitch
		if typeof(requestSwitch) == "function" then
			local mode = LocalPlayer:GetAttribute("CameraMode")
			local nextMode = if mode == "range" or mode == "sniper" then "melee" else "range"
			requestSwitch(nextMode)
		end
	end,
})
stanceToggleBtn.label.TextScaled = true
drawStanceToggleIcon(stanceToggleBtn.iconHolder, false, COLORS.StanceMain)

--------------------------------------------------------------------------------
-- 状態同期（構え切替・スキルクールダウン・表示制御）
--------------------------------------------------------------------------------
local lastRenderedMode: string? = nil

local function refreshModeVisuals()
	local mode = LocalPlayer:GetAttribute("CameraMode")
	local modeStr = if typeof(mode) == "string" then mode else "melee"
	if modeStr == lastRenderedMode then
		return
	end
	lastRenderedMode = modeStr

	local isRanged = modeStr == "range" or modeStr == "sniper"
	clearChildren(actionBtn.iconHolder)
	clearChildren(assistBtn.iconHolder)
	clearChildren(stanceToggleBtn.iconHolder)

	if isRanged then
		drawCrosshairIcon(actionBtn.iconHolder, COLORS.ActionRange)
		actionBtn.label.Text = "SHOT"
		actionBtn.setAccent(COLORS.ActionRange, false)

		drawScopeIcon(assistBtn.iconHolder, COLORS.AssistRange)
		assistBtn.label.Text = "AIM"
		assistBtn.setAccent(COLORS.AssistRange, false)

		drawStanceToggleIcon(stanceToggleBtn.iconHolder, true, COLORS.StanceSub)
		stanceToggleBtn.setAccent(COLORS.StanceSub, true)
	else
		drawSwordIcon(actionBtn.iconHolder, COLORS.ActionMelee)
		actionBtn.label.Text = "ATK"
		actionBtn.setAccent(COLORS.ActionMelee, false)

		drawShieldIcon(assistBtn.iconHolder, COLORS.AssistMelee)
		assistBtn.label.Text = "GUARD"
		assistBtn.setAccent(COLORS.AssistMelee, false)

		drawStanceToggleIcon(stanceToggleBtn.iconHolder, false, COLORS.StanceMain)
		stanceToggleBtn.setAccent(COLORS.StanceMain, true)
	end
end

local lastSkillNameE: string? = nil
local lastSkillNameR: string? = nil

local function updateSkillButton(
	handle: TouchButtonHandle,
	slotAttr: string,
	lastName: string?,
	isRanged: boolean
): string?
	local skillNameAttr = LocalPlayer:GetAttribute(slotAttr)
	local skillName = if typeof(skillNameAttr) == "string" then skillNameAttr else nil
	local meta = if skillName then SKILL_META[skillName] else nil

	if skillName ~= lastName then
		if meta then
			handle.label.Text = meta.shortName
			handle.setAccent(meta.accent, false)
		else
			handle.label.Text = "---"
			handle.setAccent(COLORS.StrokeDefault, false)
		end
	end

	local mask = handle.cooldownMask
	local cdLabel = handle.cooldownLabel
	if mask and cdLabel then
		if isRanged or not meta then
			if not mask.Visible then
				mask.Visible = true
			end
			local txt = if isRanged then "RANGED" else "---"
			if cdLabel.Text ~= txt then
				cdLabel.Text = txt
			end
			if cdLabel.TextSize ~= 10 then
				cdLabel.TextSize = 10
			end
		else
			local endTimeAttr = LocalPlayer:GetAttribute(meta.endTimeAttr)
			local serverNow = Workspace:GetServerTimeNow()
			local remaining = if typeof(endTimeAttr) == "number" then math.max(0, endTimeAttr - serverNow) else 0
			if remaining > 0.05 then
				if not mask.Visible then
					mask.Visible = true
				end
				local txt = string.format("%.1f", remaining)
				if cdLabel.Text ~= txt then
					cdLabel.Text = txt
				end
				if cdLabel.TextSize ~= 15 then
					cdLabel.TextSize = 15
				end
			elseif mask.Visible then
				mask.Visible = false
			end
		end
	end

	return skillName
end

local lastShouldShow: boolean? = nil

local function updateVisibility()
	local shouldShow = isTouchDeviceActive()
		and LocalPlayer:GetAttribute("IsLoggedIn") == true
		and not GuiService.MenuIsOpen
	if shouldShow == lastShouldShow then
		return
	end
	lastShouldShow = shouldShow
	screenGui.Enabled = shouldShow
	if shouldShow then
		local tGui = PlayerGui:FindFirstChild("TouchGui")
		if tGui then
			hideDefaultJumpButtonIn(tGui)
		end
	else
		for _, h in allButtonHandles do
			h.releaseIfPressed()
		end
	end
end

refreshModeVisuals()
updateVisibility()

LocalPlayer:GetAttributeChangedSignal("CameraMode"):Connect(refreshModeVisuals)
LocalPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(updateVisibility)
GuiService.MenuOpened:Connect(updateVisibility)
GuiService.MenuClosed:Connect(updateVisibility)
UserInputService.LastInputTypeChanged:Connect(updateVisibility)
UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(updateVisibility)
UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(updateVisibility)
UserInputService:GetPropertyChangedSignal("MouseEnabled"):Connect(updateVisibility)

local cooldownUpdateAcc = 0
RunService.Heartbeat:Connect(function(dt: number)
	if not screenGui.Enabled then
		return
	end
	cooldownUpdateAcc += dt
	if cooldownUpdateAcc < 0.05 then
		return
	end
	cooldownUpdateAcc = 0
	local mode = LocalPlayer:GetAttribute("CameraMode")
	local isRanged = mode == "range" or mode == "sniper"
	lastSkillNameE = updateSkillButton(skill1Btn, "EquippedSkillE", lastSkillNameE, isRanged)
	lastSkillNameR = updateSkillButton(skill2Btn, "EquippedSkillR", lastSkillNameR, isRanged)
end)
