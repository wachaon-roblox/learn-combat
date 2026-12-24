--!strict
--[[
	SkillBar.client.luau

	【機能概要】
	- 格闘スキル「スラッシュ（Eキー）」のクールタイム（15 秒 / 900F）を表示する簡易スキル HUD
	- StaminaBar.client.luau / AmmoBar.client.luau と同じ視覚トーン（黒半透明角丸＋RobotoMono 等幅フォント）
	- ログイン完了後（IsLoggedIn == true）に表示し、melee モード時は中央下部（スタミナバー直上）、
	  range / sniper モード時は AmmoBar と重ならない左側へ配置しつつ半透明の無効表示に切り替える
	- サーバー権威の Player 属性（SlashSkillCooldownEndServerTime / SlashSkillCooldownDuration）を
	  workspace:GetServerTimeNow() と照合して 0.1 秒単位でリアルタイム表示する
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local SKILL_CFG = CombatConfig.SLASH_SKILL

local CONFIG = {
	DefaultCooldownSec = SKILL_CFG.COOLDOWN / FRAME_RATE,
	Slot = {
		AnchorPoint = Vector2.new(0.5, 1),
		MeleePosition = UDim2.new(0.5, 0, 1, -64),
		RangedPosition = UDim2.new(0.5, -212, 1, -64),
		Width = 116,
		Height = 44,
		CornerRadius = UDim.new(0, 8),
	},
	Colors = {
		ReadyBg = Color3.fromRGB(16, 20, 28),
		CooldownBg = Color3.fromRGB(0, 0, 0),
		ReadyStroke = Color3.fromRGB(115, 230, 255),
		CooldownStroke = Color3.fromRGB(85, 85, 95),
		DisabledStroke = Color3.fromRGB(65, 65, 72),
		KeyBadgeReady = Color3.fromRGB(255, 240, 150),
		KeyBadgeDim = Color3.fromRGB(130, 130, 140),
		TextReady = Color3.fromRGB(255, 255, 255),
		TextCooldown = Color3.fromRGB(255, 185, 95),
		TextDim = Color3.fromRGB(145, 145, 155),
		ProgressReady = Color3.fromRGB(115, 230, 255),
		ProgressRecover = Color3.fromRGB(255, 180, 80),
	},
	Font = Enum.Font.RobotoMono,
}

-- ファイル内の変数
local screenGui: ScreenGui
local slotFrame: Frame
local slotStroke: UIStroke
local keyBadge: TextLabel
local titleLabel: TextLabel
local statusLabel: TextLabel
local progressBg: Frame
local progressFill: Frame

--------------------------------------------------------------------------------
-- UI 構築 & 重複防止
--------------------------------------------------------------------------------

local function getOrCreateScreenGui(): ScreenGui
	local foundGuis: { ScreenGui } = {}
	local newGui: ScreenGui

	for _, child in ipairs(PlayerGui:GetChildren()) do
		if child.Name == "SkillBarGui" and child:IsA("ScreenGui") then
			table.insert(foundGuis, child)
		end
	end

	while #foundGuis > 1 do
		local dup = table.remove(foundGuis)
		if dup then
			dup:Destroy()
		end
	end

	if #foundGuis == 1 then
		return foundGuis[1]
	end

	newGui = Instance.new("ScreenGui")
	newGui.Name = "SkillBarGui"
	newGui.ResetOnSpawn = false
	newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	newGui.Enabled = false
	newGui.Parent = PlayerGui
	return newGui
end

local function isMeleeCameraMode(): boolean
	local mode = LocalPlayer:GetAttribute("CameraMode")
	return mode == nil or mode == "melee"
end

local function syncVisibility()
	screenGui.Enabled = (LocalPlayer:GetAttribute("IsLoggedIn") == true)
end

local function updateSkillDisplay()
	local loggedIn = (LocalPlayer:GetAttribute("IsLoggedIn") == true)
	local meleeMode = isMeleeCameraMode()
	local endServerTimeAttr = LocalPlayer:GetAttribute("SlashSkillCooldownEndServerTime")
	local durationAttr = LocalPlayer:GetAttribute("SlashSkillCooldownDuration")
	local totalCooldown = if typeof(durationAttr) == "number" and durationAttr > 0
		then durationAttr
		else CONFIG.DefaultCooldownSec
	local endServerTime = if typeof(endServerTimeAttr) == "number" then endServerTimeAttr else 0
	local remaining = math.max(0, endServerTime - workspace:GetServerTimeNow())
	local isCoolingDown = remaining > 0.02
	local progressRatio = if isCoolingDown
		then math.clamp(1 - (remaining / math.max(0.01, totalCooldown)), 0, 1)
		else 1

	screenGui.Enabled = loggedIn
	if not loggedIn then
		return
	end

	slotFrame.Position = if meleeMode then CONFIG.Slot.MeleePosition else CONFIG.Slot.RangedPosition

	if not meleeMode then
		-- 射撃／狙撃モード中は使用不可であることが直感的に分かる半透明表示
		slotFrame.BackgroundColor3 = CONFIG.Colors.CooldownBg
		slotFrame.BackgroundTransparency = 0.62
		slotStroke.Color = CONFIG.Colors.DisabledStroke
		slotStroke.Transparency = 0.55
		keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeDim
		keyBadge.TextTransparency = 0.45
		titleLabel.TextColor3 = CONFIG.Colors.TextDim
		titleLabel.TextTransparency = 0.45
		statusLabel.TextColor3 = CONFIG.Colors.TextDim
		statusLabel.TextTransparency = 0.45
		statusLabel.Text = if isCoolingDown then string.format("%.1fs", remaining) else "MELEE"
		progressFill.Size = UDim2.fromScale(progressRatio, 1)
		progressFill.BackgroundColor3 = CONFIG.Colors.TextDim
		progressFill.BackgroundTransparency = 0.55
		return
	end

	keyBadge.TextTransparency = 0
	titleLabel.TextTransparency = 0
	statusLabel.TextTransparency = 0
	progressFill.BackgroundTransparency = 0

	if isCoolingDown then
		slotFrame.BackgroundColor3 = CONFIG.Colors.CooldownBg
		slotFrame.BackgroundTransparency = 0.35
		slotStroke.Color = CONFIG.Colors.CooldownStroke
		slotStroke.Transparency = 0.25
		keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeDim
		titleLabel.TextColor3 = CONFIG.Colors.TextDim
		statusLabel.TextColor3 = CONFIG.Colors.TextCooldown
		statusLabel.Text = string.format("%.1fs", remaining)
		progressFill.Size = UDim2.fromScale(progressRatio, 1)
		progressFill.BackgroundColor3 = CONFIG.Colors.ProgressRecover
	else
		slotFrame.BackgroundColor3 = CONFIG.Colors.ReadyBg
		slotFrame.BackgroundTransparency = 0.22
		slotStroke.Color = CONFIG.Colors.ReadyStroke
		slotStroke.Transparency = 0
		keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeReady
		titleLabel.TextColor3 = CONFIG.Colors.TextReady
		statusLabel.TextColor3 = CONFIG.Colors.ReadyStroke
		statusLabel.Text = "READY"
		progressFill.Size = UDim2.fromScale(1, 1)
		progressFill.BackgroundColor3 = CONFIG.Colors.ProgressReady
	end
end

screenGui = getOrCreateScreenGui()

do
	local existing = screenGui:FindFirstChild("SlashSkillSlot")
	local corner: UICorner
	local progressBgCorner: UICorner
	local progressFillCorner: UICorner

	if existing and existing:IsA("Frame") then
		existing:Destroy()
	end

	slotFrame = Instance.new("Frame")
	slotFrame.Name = "SlashSkillSlot"
	slotFrame.AnchorPoint = CONFIG.Slot.AnchorPoint
	slotFrame.Position = CONFIG.Slot.MeleePosition
	slotFrame.Size = UDim2.fromOffset(CONFIG.Slot.Width, CONFIG.Slot.Height)
	slotFrame.BackgroundColor3 = CONFIG.Colors.ReadyBg
	slotFrame.BackgroundTransparency = 0.25
	slotFrame.BorderSizePixel = 0
	slotFrame.Parent = screenGui

	corner = Instance.new("UICorner")
	corner.CornerRadius = CONFIG.Slot.CornerRadius
	corner.Parent = slotFrame

	slotStroke = Instance.new("UIStroke")
	slotStroke.Thickness = 1.5
	slotStroke.Color = CONFIG.Colors.ReadyStroke
	slotStroke.Parent = slotFrame

	keyBadge = Instance.new("TextLabel")
	keyBadge.Name = "KeyBadge"
	keyBadge.Position = UDim2.new(0, 8, 0, 4)
	keyBadge.Size = UDim2.fromOffset(22, 26)
	keyBadge.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
	keyBadge.BackgroundTransparency = 0.2
	keyBadge.BorderSizePixel = 0
	keyBadge.Font = CONFIG.Font
	keyBadge.TextSize = 15
	keyBadge.Text = "E"
	keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeReady
	keyBadge.Parent = slotFrame

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 5)
	badgeCorner.Parent = keyBadge

	titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "SkillTitle"
	titleLabel.Position = UDim2.new(0, 36, 0, 3)
	titleLabel.Size = UDim2.new(1, -42, 0, 15)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = CONFIG.Font
	titleLabel.TextSize = 12
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Text = "SLASH"
	titleLabel.TextColor3 = CONFIG.Colors.TextReady
	titleLabel.Parent = slotFrame

	statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "SkillStatus"
	statusLabel.Position = UDim2.new(0, 36, 0, 17)
	statusLabel.Size = UDim2.new(1, -42, 0, 15)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = CONFIG.Font
	statusLabel.TextSize = 12
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.Text = "READY"
	statusLabel.TextColor3 = CONFIG.Colors.ReadyStroke
	statusLabel.Parent = slotFrame

	progressBg = Instance.new("Frame")
	progressBg.Name = "ProgressBg"
	progressBg.Position = UDim2.new(0, 8, 1, -7)
	progressBg.Size = UDim2.new(1, -16, 0, 3)
	progressBg.BackgroundColor3 = Color3.fromRGB(45, 48, 56)
	progressBg.BorderSizePixel = 0
	progressBg.Parent = slotFrame

	progressBgCorner = Instance.new("UICorner")
	progressBgCorner.CornerRadius = UDim.new(1, 0)
	progressBgCorner.Parent = progressBg

	progressFill = Instance.new("Frame")
	progressFill.Name = "ProgressFill"
	progressFill.Size = UDim2.fromScale(1, 1)
	progressFill.BackgroundColor3 = CONFIG.Colors.ProgressReady
	progressFill.BorderSizePixel = 0
	progressFill.Parent = progressBg

	progressFillCorner = Instance.new("UICorner")
	progressFillCorner.CornerRadius = UDim.new(1, 0)
	progressFillCorner.Parent = progressFill
end

--------------------------------------------------------------------------------
-- イベント監視・毎フレーム更新
--------------------------------------------------------------------------------

PlayerGui.ChildAdded:Connect(function(child: Instance)
	if child.Name == "SkillBarGui" and child ~= screenGui then
		task.defer(function()
			if child and child.Parent then
				child:Destroy()
			end
		end)
	end
end)

LocalPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(syncVisibility)
LocalPlayer:GetAttributeChangedSignal("CameraMode"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("SlashSkillCooldownEndServerTime"):Connect(updateSkillDisplay)

RunService.RenderStepped:Connect(updateSkillDisplay)

syncVisibility()
updateSkillDisplay()
