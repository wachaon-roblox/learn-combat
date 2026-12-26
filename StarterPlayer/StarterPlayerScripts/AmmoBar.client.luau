--!strict
--[[
	AmmoBar.client.luau

	【機能概要】
	- 射撃モード（range）／狙撃モード（sniper）時のみ画面下部（スタミナバー直上）へ表示される残弾 HUD
	- StaminaBar.client.luau とデザインテイスト（半透明黒背景・角丸・RobotoMono 等幅フォント）を統一
	- 現在残弾 / 最大残弾（例: 100 / 100）、プログレスバー、および自動回復中インジケーターを表示
	- サーバー権威の Player 属性（Ammo / MaxAmmo / IsAmmoRegening）と CameraMode / IsLoggedIn を自動同期
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- 定数
local RANGED_CFG = CombatConfig.RANGED_COMBAT

local CONFIG = {
	DefaultMaxAmmo = RANGED_CFG.MAX_AMMO,
	Frame = {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -64),
		Width = 286,
		Height = 36,
		BackgroundColor = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0.3,
		CornerRadius = UDim.new(0, 8),
	},
	Colors = {
		AmmoActive = Color3.fromRGB(255, 255, 255),
		AmmoRegen = Color3.fromRGB(115, 235, 255),
		AmmoEmpty = Color3.fromRGB(255, 95, 95),
		AmmoInactive = Color3.fromRGB(70, 70, 70),
	},
	Font = Enum.Font.RobotoMono,
}

-- ファイル内の変数
local screenGui: ScreenGui
local containerFrame: Frame
local countLabel: TextLabel
local barTrack: Frame
local barFill: Frame
local statusLabel: TextLabel

--------------------------------------------------------------------------------
-- UI初期化 & 重複防止
--------------------------------------------------------------------------------

local function getOrCreateScreenGui(): ScreenGui
	local foundGuis: { ScreenGui } = {}
	local newGui: ScreenGui

	for _, child in ipairs(PlayerGui:GetChildren()) do
		if child.Name == "AmmoBarGui" and child:IsA("ScreenGui") then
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
	newGui.Name = "AmmoBarGui"
	newGui.ResetOnSpawn = false
	newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	newGui.Enabled = false
	newGui.Parent = PlayerGui
	return newGui
end

local function isRangedCameraMode(): boolean
	local mode = LocalPlayer:GetAttribute("CameraMode")
	return mode == "range" or mode == "sniper"
end

local function syncVisibility()
	screenGui.Enabled = (LocalPlayer:GetAttribute("IsLoggedIn") == true) and isRangedCameraMode()
end

local function renderAmmo()
	local rawAmmo = LocalPlayer:GetAttribute("Ammo")
	local rawMax = LocalPlayer:GetAttribute("MaxAmmo")
	local isRegening = LocalPlayer:GetAttribute("IsAmmoRegening") == true
	local maxAmmo = if typeof(rawMax) == "number" and rawMax > 0
		then math.floor(rawMax + 0.5)
		else CONFIG.DefaultMaxAmmo
	local ammo = if typeof(rawAmmo) == "number"
		then math.floor(math.clamp(rawAmmo, 0, maxAmmo) + 0.5)
		else maxAmmo
	local activeColor = if ammo <= 0
		then CONFIG.Colors.AmmoEmpty
		elseif isRegening then CONFIG.Colors.AmmoRegen
		else CONFIG.Colors.AmmoActive
	local ratio = math.clamp(ammo / maxAmmo, 0, 1)

	countLabel.TextColor3 = activeColor
	countLabel.Text = string.format("%02d / %02d", ammo, maxAmmo)
	barFill.BackgroundColor3 = activeColor
	barFill.Size = UDim2.fromScale(ratio, 1)
	barFill.Visible = (ratio > 0)
	if isRegening and ammo < maxAmmo then
		statusLabel.Visible = true
		statusLabel.TextColor3 = CONFIG.Colors.AmmoRegen
		statusLabel.Text = "RECOVERING"
	elseif ammo <= 0 then
		statusLabel.Visible = true
		statusLabel.TextColor3 = CONFIG.Colors.AmmoEmpty
		statusLabel.Text = "EMPTY"
	else
		statusLabel.Visible = false
	end
end

screenGui = getOrCreateScreenGui()

do
	local existing = screenGui:FindFirstChild("AmmoBarFrame")
	if existing and existing:IsA("Frame") then
		existing:Destroy()
	end

	local corner: UICorner
	containerFrame = Instance.new("Frame")
	containerFrame.Name = "AmmoBarFrame"
	containerFrame.AnchorPoint = CONFIG.Frame.AnchorPoint
	containerFrame.Position = CONFIG.Frame.Position
	containerFrame.Size = UDim2.fromOffset(CONFIG.Frame.Width, CONFIG.Frame.Height)
	containerFrame.BackgroundColor3 = CONFIG.Frame.BackgroundColor
	containerFrame.BackgroundTransparency = CONFIG.Frame.BackgroundTransparency
	containerFrame.BorderSizePixel = 0
	containerFrame.Parent = screenGui

	corner = Instance.new("UICorner")
	corner.CornerRadius = CONFIG.Frame.CornerRadius
	corner.Parent = containerFrame

	countLabel = Instance.new("TextLabel")
	countLabel.Name = "AmmoCount"
	countLabel.Position = UDim2.new(0, 12, 0, 0)
	countLabel.Size = UDim2.new(0, 84, 1, 0)
	countLabel.BackgroundTransparency = 1
	countLabel.Font = CONFIG.Font
	countLabel.TextSize = 14
	countLabel.TextXAlignment = Enum.TextXAlignment.Left
	countLabel.TextYAlignment = Enum.TextYAlignment.Center
	countLabel.Parent = containerFrame

	local trackCorner: UICorner
	local fillCorner: UICorner
	barTrack = Instance.new("Frame")
	barTrack.Name = "AmmoBarTrack"
	barTrack.AnchorPoint = Vector2.new(0, 0.5)
	barTrack.Position = UDim2.new(0, 102, 0.5, 0)
	barTrack.Size = UDim2.fromOffset(172, 10)
	barTrack.BackgroundColor3 = CONFIG.Colors.AmmoInactive
	barTrack.BorderSizePixel = 0
	barTrack.ClipsDescendants = true
	barTrack.Parent = containerFrame

	trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 4)
	trackCorner.Parent = barTrack

	barFill = Instance.new("Frame")
	barFill.Name = "AmmoBarFill"
	barFill.Position = UDim2.fromScale(0, 0)
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = CONFIG.Colors.AmmoActive
	barFill.BorderSizePixel = 0
	barFill.Parent = barTrack

	fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 4)
	fillCorner.Parent = barFill

	statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "AmmoStatus"
	statusLabel.AnchorPoint = Vector2.new(0.5, 1)
	statusLabel.Position = UDim2.new(0.5, 0, 0, -2)
	statusLabel.Size = UDim2.fromOffset(140, 14)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = CONFIG.Font
	statusLabel.TextSize = 11
	statusLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	statusLabel.TextStrokeTransparency = 0.25
	statusLabel.Visible = false
	statusLabel.Parent = containerFrame
end

--------------------------------------------------------------------------------
-- 属性監視接続
--------------------------------------------------------------------------------

PlayerGui.ChildAdded:Connect(function(child: Instance)
	if child.Name == "AmmoBarGui" and child ~= screenGui then
		task.defer(function()
			if child and child.Parent then
				child:Destroy()
			end
		end)
	end
end)

LocalPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(syncVisibility)
LocalPlayer:GetAttributeChangedSignal("CameraMode"):Connect(syncVisibility)
LocalPlayer:GetAttributeChangedSignal("Ammo"):Connect(renderAmmo)
LocalPlayer:GetAttributeChangedSignal("MaxAmmo"):Connect(renderAmmo)
LocalPlayer:GetAttributeChangedSignal("IsAmmoRegening"):Connect(renderAmmo)

syncVisibility()
renderAmmo()
