--!strict
--[[
	SkillBar.client.luau

	【機能概要】
	- 出現毎（ログイン時・死亡後リスポーン毎）に3種スキルからランダム抽選された2種を
	  Eキー / Rキーの 2 スロットスキル HUD として動的表示する
	- StaminaBar.client.luau / AmmoBar.client.luau と同じ視覚トーン（黒半透明角丸＋RobotoMono 等幅フォント）
	- サーバー権威の Player 属性（EquippedSkillE / EquippedSkillR / *CooldownEndServerTime / *CooldownDuration）を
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
local SLASH_CFG = CombatConfig.SLASH_SKILL
local TACKLE_CFG = CombatConfig.TACKLE_SKILL
local BODY_SLAM_CFG = CombatConfig.BODY_SLAM_SKILL
local BLOW_CFG = CombatConfig.BLOW_SKILL
local SMITE_CFG = CombatConfig.SMITE_SKILL
local ICHIMONJI_CFG = CombatConfig.ICHIMONJI_SKILL
local STAB_CFG = CombatConfig.STAB_SKILL

local CONFIG = {
	Bar = {
		AnchorPoint = Vector2.new(0.5, 1),
		MeleePosition = UDim2.new(0.5, 0, 1, -64),
		RangedPosition = UDim2.new(0.5, -280, 1, -64),
		SlotWidth = 114,
		SlotHeight = 44,
		SlotGap = 10,
		CornerRadius = UDim.new(0, 8),
	},
	Colors = {
		ReadyBg = Color3.fromRGB(16, 20, 28),
		CooldownBg = Color3.fromRGB(0, 0, 0),
		CooldownStroke = Color3.fromRGB(85, 85, 95),
		DisabledStroke = Color3.fromRGB(65, 65, 72),
		KeyBadgeReady = Color3.fromRGB(255, 240, 150),
		KeyBadgeDim = Color3.fromRGB(130, 130, 140),
		TextReady = Color3.fromRGB(255, 255, 255),
		TextCooldown = Color3.fromRGB(255, 185, 95),
		TextDim = Color3.fromRGB(145, 145, 155),
		ProgressRecover = Color3.fromRGB(255, 180, 80),
	},
	Font = Enum.Font.RobotoMono,
}

type SkillCatalogEntry = {
	titleText: string,
	endTimeAttr: string,
	durationAttr: string,
	defaultCooldownSec: number,
	readyAccent: Color3,
}

type DynamicSlotSpec = {
	name: string,
	keyText: string,
	skillAttrName: string,
	fallbackSkill: string,
}

type SkillSlotUi = {
	spec: DynamicSlotSpec,
	frame: Frame,
	stroke: UIStroke,
	keyBadge: TextLabel,
	titleLabel: TextLabel,
	statusLabel: TextLabel,
	progressFill: Frame,
}

local SKILL_CATALOG: { [string]: SkillCatalogEntry } = {
	SlashSkill = {
		titleText = "SLASH",
		endTimeAttr = "SlashSkillCooldownEndServerTime",
		durationAttr = "SlashSkillCooldownDuration",
		defaultCooldownSec = SLASH_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.SlashSkill,
	},
	Tackle = {
		titleText = "TACKLE",
		endTimeAttr = "TackleSkillCooldownEndServerTime",
		durationAttr = "TackleSkillCooldownDuration",
		defaultCooldownSec = TACKLE_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.Tackle,
	},
	BodySlam = {
		titleText = "SLAM",
		endTimeAttr = "BodySlamSkillCooldownEndServerTime",
		durationAttr = "BodySlamSkillCooldownDuration",
		defaultCooldownSec = BODY_SLAM_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.BodySlam,
	},
	Blow = {
		titleText = "BLOW",
		endTimeAttr = "BlowSkillCooldownEndServerTime",
		durationAttr = "BlowSkillCooldownDuration",
		defaultCooldownSec = BLOW_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.Blow,
	},
	Smite = {
		titleText = "SMITE",
		endTimeAttr = "SmiteSkillCooldownEndServerTime",
		durationAttr = "SmiteSkillCooldownDuration",
		defaultCooldownSec = SMITE_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.Smite,
	},
	Ichimonji = {
		titleText = "ICHIMONJI",
		endTimeAttr = "IchimonjiSkillCooldownEndServerTime",
		durationAttr = "IchimonjiSkillCooldownDuration",
		defaultCooldownSec = ICHIMONJI_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.Ichimonji,
	},
	Stab = {
		titleText = "STAB",
		endTimeAttr = "StabSkillCooldownEndServerTime",
		durationAttr = "StabSkillCooldownDuration",
		defaultCooldownSec = STAB_CFG.COOLDOWN / FRAME_RATE,
		readyAccent = CombatConfig.SKILL_GAUGE_COLORS.Stab,
	},
}

local SLOT_SPECS: { DynamicSlotSpec } = {
	{
		name = "SkillSlotE",
		keyText = "E",
		skillAttrName = "EquippedSkillE",
		fallbackSkill = "SlashSkill",
	},
	{
		name = "SkillSlotR",
		keyText = "R",
		skillAttrName = "EquippedSkillR",
		fallbackSkill = "Tackle",
	},
}

-- ファイル内の変数
local screenGui: ScreenGui
local barContainer: Frame
local slotUis: { SkillSlotUi } = {}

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

local function resolveSkillCatalogEntry(spec: DynamicSlotSpec): SkillCatalogEntry
	local attr = LocalPlayer:GetAttribute(spec.skillAttrName)
	if typeof(attr) == "string" and SKILL_CATALOG[attr] then
		return SKILL_CATALOG[attr]
	end
	return SKILL_CATALOG[spec.fallbackSkill]
end

local function createSkillSlot(parent: Frame, spec: DynamicSlotSpec, xOffset: number): SkillSlotUi
	local initialEntry = resolveSkillCatalogEntry(spec)
	local slotFrame = Instance.new("Frame")
	local corner = Instance.new("UICorner")
	local slotStroke = Instance.new("UIStroke")
	local keyBadge = Instance.new("TextLabel")
	local badgeCorner = Instance.new("UICorner")
	local titleLabel = Instance.new("TextLabel")
	local statusLabel = Instance.new("TextLabel")
	local progressBg = Instance.new("Frame")
	local progressBgCorner = Instance.new("UICorner")
	local progressFill = Instance.new("Frame")
	local progressFillCorner = Instance.new("UICorner")

	slotFrame.Name = spec.name
	slotFrame.Position = UDim2.fromOffset(xOffset, 0)
	slotFrame.Size = UDim2.fromOffset(CONFIG.Bar.SlotWidth, CONFIG.Bar.SlotHeight)
	slotFrame.BackgroundColor3 = CONFIG.Colors.ReadyBg
	slotFrame.BackgroundTransparency = 0.25
	slotFrame.BorderSizePixel = 0
	slotFrame.Parent = parent

	corner.CornerRadius = CONFIG.Bar.CornerRadius
	corner.Parent = slotFrame

	slotStroke.Thickness = 1.5
	slotStroke.Color = initialEntry.readyAccent
	slotStroke.Parent = slotFrame

	keyBadge.Name = "KeyBadge"
	keyBadge.Position = UDim2.new(0, 7, 0, 4)
	keyBadge.Size = UDim2.fromOffset(22, 26)
	keyBadge.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
	keyBadge.BackgroundTransparency = 0.2
	keyBadge.BorderSizePixel = 0
	keyBadge.Font = CONFIG.Font
	keyBadge.TextSize = 15
	keyBadge.Text = spec.keyText
	keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeReady
	keyBadge.Parent = slotFrame

	badgeCorner.CornerRadius = UDim.new(0, 5)
	badgeCorner.Parent = keyBadge

	titleLabel.Name = "SkillTitle"
	titleLabel.Position = UDim2.new(0, 34, 0, 3)
	titleLabel.Size = UDim2.new(1, -38, 0, 15)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = CONFIG.Font
	titleLabel.TextSize = 12
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Text = initialEntry.titleText
	titleLabel.TextColor3 = CONFIG.Colors.TextReady
	titleLabel.Parent = slotFrame

	statusLabel.Name = "SkillStatus"
	statusLabel.Position = UDim2.new(0, 34, 0, 17)
	statusLabel.Size = UDim2.new(1, -38, 0, 15)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = CONFIG.Font
	statusLabel.TextSize = 12
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.Text = "READY"
	statusLabel.TextColor3 = initialEntry.readyAccent
	statusLabel.Parent = slotFrame

	progressBg.Name = "ProgressBg"
	progressBg.Position = UDim2.new(0, 7, 1, -7)
	progressBg.Size = UDim2.new(1, -14, 0, 3)
	progressBg.BackgroundColor3 = Color3.fromRGB(45, 48, 56)
	progressBg.BorderSizePixel = 0
	progressBg.Parent = slotFrame

	progressBgCorner.CornerRadius = UDim.new(1, 0)
	progressBgCorner.Parent = progressBg

	progressFill.Name = "ProgressFill"
	progressFill.Size = UDim2.fromScale(1, 1)
	progressFill.BackgroundColor3 = initialEntry.readyAccent
	progressFill.BorderSizePixel = 0
	progressFill.Parent = progressBg

	progressFillCorner.CornerRadius = UDim.new(1, 0)
	progressFillCorner.Parent = progressFill

	return {
		spec = spec,
		frame = slotFrame,
		stroke = slotStroke,
		keyBadge = keyBadge,
		titleLabel = titleLabel,
		statusLabel = statusLabel,
		progressFill = progressFill,
	}
end

local function updateSingleSlot(slot: SkillSlotUi, meleeMode: boolean, serverNow: number)
	local entry = resolveSkillCatalogEntry(slot.spec)
	local endServerTimeAttr = LocalPlayer:GetAttribute(entry.endTimeAttr)
	local durationAttr = LocalPlayer:GetAttribute(entry.durationAttr)
	local totalCooldown = if typeof(durationAttr) == "number" and durationAttr > 0
		then durationAttr
		else entry.defaultCooldownSec
	local endServerTime = if typeof(endServerTimeAttr) == "number" then endServerTimeAttr else 0
	local remaining = math.max(0, endServerTime - serverNow)
	local isCoolingDown = remaining > 0.02
	local progressRatio = if isCoolingDown
		then math.clamp(1 - (remaining / math.max(0.01, totalCooldown)), 0, 1)
		else 1

	slot.titleLabel.Text = entry.titleText

	if not meleeMode then
		slot.frame.BackgroundColor3 = CONFIG.Colors.CooldownBg
		slot.frame.BackgroundTransparency = 0.62
		slot.stroke.Color = CONFIG.Colors.DisabledStroke
		slot.stroke.Transparency = 0.55
		slot.keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeDim
		slot.keyBadge.TextTransparency = 0.45
		slot.titleLabel.TextColor3 = CONFIG.Colors.TextDim
		slot.titleLabel.TextTransparency = 0.45
		slot.statusLabel.TextColor3 = CONFIG.Colors.TextDim
		slot.statusLabel.TextTransparency = 0.45
		slot.statusLabel.Text = if isCoolingDown then string.format("%.1fs", remaining) else "MELEE"
		slot.progressFill.Size = UDim2.fromScale(progressRatio, 1)
		slot.progressFill.BackgroundColor3 = CONFIG.Colors.TextDim
		slot.progressFill.BackgroundTransparency = 0.55
		return
	end

	slot.keyBadge.TextTransparency = 0
	slot.titleLabel.TextTransparency = 0
	slot.statusLabel.TextTransparency = 0
	slot.progressFill.BackgroundTransparency = 0

	if isCoolingDown then
		slot.frame.BackgroundColor3 = CONFIG.Colors.CooldownBg
		slot.frame.BackgroundTransparency = 0.35
		slot.stroke.Color = CONFIG.Colors.CooldownStroke
		slot.stroke.Transparency = 0.25
		slot.keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeDim
		slot.titleLabel.TextColor3 = CONFIG.Colors.TextDim
		slot.statusLabel.TextColor3 = CONFIG.Colors.TextCooldown
		slot.statusLabel.Text = string.format("%.1fs", remaining)
		slot.progressFill.Size = UDim2.fromScale(progressRatio, 1)
		slot.progressFill.BackgroundColor3 = CONFIG.Colors.ProgressRecover
	else
		slot.frame.BackgroundColor3 = CONFIG.Colors.ReadyBg
		slot.frame.BackgroundTransparency = 0.22
		slot.stroke.Color = entry.readyAccent
		slot.stroke.Transparency = 0
		slot.keyBadge.TextColor3 = CONFIG.Colors.KeyBadgeReady
		slot.titleLabel.TextColor3 = CONFIG.Colors.TextReady
		slot.statusLabel.TextColor3 = entry.readyAccent
		slot.statusLabel.Text = "READY"
		slot.progressFill.Size = UDim2.fromScale(1, 1)
		slot.progressFill.BackgroundColor3 = entry.readyAccent
	end
end

local function updateSkillDisplay()
	local loggedIn = (LocalPlayer:GetAttribute("IsLoggedIn") == true)
	local meleeMode = isMeleeCameraMode()
	local serverNow = workspace:GetServerTimeNow()

	screenGui.Enabled = loggedIn
	if not loggedIn then
		return
	end

	barContainer.Position = if meleeMode then CONFIG.Bar.MeleePosition else CONFIG.Bar.RangedPosition
	for _, slot in ipairs(slotUis) do
		updateSingleSlot(slot, meleeMode, serverNow)
	end
end

screenGui = getOrCreateScreenGui()

do
	for _, child in ipairs(screenGui:GetChildren()) do
		if child.Name == "SlashSkillSlot" or child.Name == "SkillBarContainer" then
			child:Destroy()
		end
	end

	local totalWidth = (#SLOT_SPECS * CONFIG.Bar.SlotWidth) + (math.max(0, #SLOT_SPECS - 1) * CONFIG.Bar.SlotGap)
	barContainer = Instance.new("Frame")
	barContainer.Name = "SkillBarContainer"
	barContainer.AnchorPoint = CONFIG.Bar.AnchorPoint
	barContainer.Position = CONFIG.Bar.MeleePosition
	barContainer.Size = UDim2.fromOffset(totalWidth, CONFIG.Bar.SlotHeight)
	barContainer.BackgroundTransparency = 1
	barContainer.Parent = screenGui

	for i, spec in ipairs(SLOT_SPECS) do
		local xOffset = (i - 1) * (CONFIG.Bar.SlotWidth + CONFIG.Bar.SlotGap)
		table.insert(slotUis, createSkillSlot(barContainer, spec, xOffset))
	end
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
LocalPlayer:GetAttributeChangedSignal("EquippedSkillE"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("EquippedSkillR"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("SlashSkillCooldownEndServerTime"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("TackleSkillCooldownEndServerTime"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("BodySlamSkillCooldownEndServerTime"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("BlowSkillCooldownEndServerTime"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("SmiteSkillCooldownEndServerTime"):Connect(updateSkillDisplay)
LocalPlayer:GetAttributeChangedSignal("IchimonjiSkillCooldownEndServerTime"):Connect(updateSkillDisplay)

RunService.RenderStepped:Connect(updateSkillDisplay)

syncVisibility()
updateSkillDisplay()
