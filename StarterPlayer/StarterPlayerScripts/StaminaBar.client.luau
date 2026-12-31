--!strict
--[[
	StaminaBar.client.luau

	【機能概要】
	- 画面下部に配置されるスタミナ表示UI (StaminaBar)
	- 黒の角丸矩形 (背景不透明度70% = BackgroundTransparency 0.3)
	- 通常時: スタミナ値 (0〜100) を「|」の文字数で可視化
	- バーンアウト時: 記号が「.」に切り替わり、burnout 回復度 (0〜100) を可視化
	  - burnout が 100 に達した瞬間に「|」へ自動復帰し、スタミナが即時 100（全快）に復帰
	- UIサイズは通常時・バーンアウト時・残量に関わらず完全に一定 (RobotoMono 等幅フォントで100文字固定幅)
	- ログイン完了後 (IsLoggedIn == true) に自動表示
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- 定数
local STAMINA_CFG = CombatConfig.STAMINA_SETTINGS

local CONFIG = {
	MaxStamina = STAMINA_CFG.MAX_STAMINA,
	InitialStamina = STAMINA_CFG.INITIAL_STAMINA,

	-- フレーム外観
	Frame = {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -20),
		BackgroundColor = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0.3, -- 塗りつぶし70%
		CornerRadius = UDim.new(0, 8),
		PaddingX = 24,
		PaddingY = 12,
	},

	-- パイプ/ドット レンダラー設定
	Renderer = {
		Font = Enum.Font.RobotoMono,
		FontSize = 18,

		-- 通常時設定
		NormalChar = "|",
		NormalActiveColor = Color3.fromRGB(255, 255, 255), -- スタミナ残量色（白）
		NormalInactiveColor = Color3.fromRGB(70, 70, 70), -- スタミナ消費色（暗灰色）

		-- バーンアウト時設定
		BurnoutChar = ".",
		BurnoutActiveColor = Color3.fromRGB(255, 150, 50), -- バーンアウト回復進行色（オレンジ）
		BurnoutInactiveColor = Color3.fromRGB(70, 70, 70), -- バーンアウト未回復色（暗灰色）
	},

	-- サーバー同期設定
	ServerSync = {
		StaminaAttribute = "Stamina",
		BurnoutAttribute = "burnout",
		IsBurnoutAttribute = "IsBurnout",
	},
}

-- 型定義
type StaminaRenderer = {
	Render: (self: any, stamina: number, maxStamina: number, burnout: number, isBurnout: boolean) -> (),
	Destroy: (self: any) -> (),
}

-- ファイル内の変数
local TextSymbolRenderer = {}
local CurrentState = {
	Stamina = CONFIG.InitialStamina,
	Burnout = 100,
	IsBurnout = false,
}
local update = {}
local screenGui: ScreenGui
local frame: Frame
local currentRenderer: StaminaRenderer

--------------------------------------------------------------------------------
-- レンダラー実装
--------------------------------------------------------------------------------
TextSymbolRenderer.__index = TextSymbolRenderer

function TextSymbolRenderer.new(parentFrame: Frame, config: typeof(CONFIG.Renderer), maxStamina: number): StaminaRenderer
	local self: any = setmetatable({}, TextSymbolRenderer)
	self.config = config
	self.maxStamina = maxStamina

	local existing = parentFrame:FindFirstChild("StaminaPipes")
	local label: TextLabel
	if existing and existing:IsA("TextLabel") then
		label = existing
	else
		local created = Instance.new("TextLabel")
		created.Name = "StaminaPipes"
		created.Size = UDim2.new(1, 0, 1, 0)
		created.BackgroundTransparency = 1
		created.Parent = parentFrame
		label = created
	end

	label.RichText = true
	label.Font = config.Font
	label.TextSize = config.FontSize
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextWrapped = false

	self.label = label
	return self
end

function TextSymbolRenderer:Render(stamina: number, maxStamina: number, burnout: number, isBurnout: boolean)
	local char: string
	local activeCount: number
	local activeHex: string
	local inactiveHex: string

	if isBurnout then
		char = self.config.BurnoutChar
		activeCount = math.floor(math.clamp(burnout, 0, 100))
		activeHex = self.config.BurnoutActiveColor:ToHex()
		inactiveHex = self.config.BurnoutInactiveColor:ToHex()
	else
		char = self.config.NormalChar
		activeCount = math.floor(math.clamp(stamina, 0, maxStamina))
		activeHex = self.config.NormalActiveColor:ToHex()
		inactiveHex = self.config.NormalInactiveColor:ToHex()
	end

	local emptyCount = maxStamina - activeCount
	local activeSymbols = string.rep(char, activeCount)
	local emptySymbols = string.rep(char, emptyCount)

	local text = string.format(
		'<font color="#%s">%s</font><font color="#%s">%s</font>',
		activeHex,
		activeSymbols,
		inactiveHex,
		emptySymbols
	)

	if self.label and self.label.Parent then
		self.label.Text = text
	end
end

function TextSymbolRenderer:Destroy()
	if self.label then
		self.label:Destroy()
	end
end

--------------------------------------------------------------------------------
-- UI初期化 & 重複防止 (Deduplication)
--------------------------------------------------------------------------------

local function getOrCreateScreenGui(): ScreenGui
	local foundGuis: { ScreenGui } = {}
	for _, child in ipairs(PlayerGui:GetChildren()) do
		if child.Name == "StaminaBarGui" and child:IsA("ScreenGui") then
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

	local newGui = Instance.new("ScreenGui")
	newGui.Name = "StaminaBarGui"
	newGui.ResetOnSpawn = false
	newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	newGui.Enabled = LocalPlayer:GetAttribute("IsLoggedIn") == true
	newGui.Parent = PlayerGui
	return newGui
end

local function getOrCreateBarFrame(parentGui: ScreenGui): Frame
	-- 100文字固定幅の計算
	local sampleText = string.rep("|", CONFIG.MaxStamina)
	local textSize = TextService:GetTextSize(
		sampleText,
		CONFIG.Renderer.FontSize,
		CONFIG.Renderer.Font,
		Vector2.new(10000, 1000)
	)
	local frameWidth = math.ceil(textSize.X) + CONFIG.Frame.PaddingX
	local frameHeight = math.ceil(textSize.Y) + CONFIG.Frame.PaddingY

	local existingFrame = parentGui:FindFirstChild("StaminaBarFrame") :: Frame?
	if not existingFrame then
		local newFrame = Instance.new("Frame")
		newFrame.Name = "StaminaBarFrame"
		newFrame.AnchorPoint = CONFIG.Frame.AnchorPoint
		newFrame.Position = CONFIG.Frame.Position
		newFrame.Size = UDim2.new(0, frameWidth, 0, frameHeight)
		newFrame.BackgroundColor3 = CONFIG.Frame.BackgroundColor
		newFrame.BackgroundTransparency = CONFIG.Frame.BackgroundTransparency
		newFrame.BorderSizePixel = 0
		newFrame.Parent = parentGui

		local corner = Instance.new("UICorner")
		corner.CornerRadius = CONFIG.Frame.CornerRadius
		corner.Parent = newFrame
		return newFrame
	else
		existingFrame.Size = UDim2.new(0, frameWidth, 0, frameHeight)
		existingFrame.Position = CONFIG.Frame.Position
		existingFrame.BackgroundColor3 = CONFIG.Frame.BackgroundColor
		existingFrame.BackgroundTransparency = CONFIG.Frame.BackgroundTransparency
		return existingFrame
	end
end

screenGui = getOrCreateScreenGui()

local function syncLoginVisibility()
	screenGui.Enabled = LocalPlayer:GetAttribute("IsLoggedIn") == true
end

LocalPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(syncLoginVisibility)
syncLoginVisibility()

PlayerGui.ChildAdded:Connect(function(child)
	if child.Name == "StaminaBarGui" and child ~= screenGui then
		task.defer(function()
			if child and child.Parent then
				child:Destroy()
			end
		end)
	end
end)

frame = getOrCreateBarFrame(screenGui)
currentRenderer = TextSymbolRenderer.new(frame, CONFIG.Renderer, CONFIG.MaxStamina)

--------------------------------------------------------------------------------
-- 状態管理 & 更新インターフェース (API)
--------------------------------------------------------------------------------

function update.staminaBar(stamina: number?, burnout: number?, isBurnout: boolean?)
	if typeof(stamina) == "number" then
		CurrentState.Stamina = math.floor(math.clamp(stamina, 0, CONFIG.MaxStamina))
	end
	if typeof(burnout) == "number" then
		CurrentState.Burnout = math.floor(math.clamp(burnout, 0, 100))
	end
	if typeof(isBurnout) == "boolean" then
		CurrentState.IsBurnout = isBurnout
	else
		CurrentState.IsBurnout = CurrentState.Burnout < 100
	end

	currentRenderer:Render(
		CurrentState.Stamina,
		CONFIG.MaxStamina,
		CurrentState.Burnout,
		CurrentState.IsBurnout
	)
end

_G.update = _G.update or {}
_G.update.staminaBar = update.staminaBar

shared.update = shared.update or {}
shared.update.staminaBar = update.staminaBar

--------------------------------------------------------------------------------
-- サーバー側ステータス同期リスナー (Server Sync)
--------------------------------------------------------------------------------

local function pullFromAttributes()
	local sAttr = LocalPlayer:GetAttribute(CONFIG.ServerSync.StaminaAttribute)
	local bAttr = LocalPlayer:GetAttribute(CONFIG.ServerSync.BurnoutAttribute)
		or LocalPlayer:GetAttribute("Burnout")
	local isBAttr = LocalPlayer:GetAttribute(CONFIG.ServerSync.IsBurnoutAttribute)

	local currentStamina = typeof(sAttr) == "number" and sAttr or CurrentState.Stamina
	local currentBurnout = typeof(bAttr) == "number" and bAttr or 100
	local isB = typeof(isBAttr) == "boolean" and isBAttr or (currentBurnout < 100)

	update.staminaBar(currentStamina, currentBurnout, isB)
end

LocalPlayer:GetAttributeChangedSignal(CONFIG.ServerSync.StaminaAttribute):Connect(pullFromAttributes)
LocalPlayer:GetAttributeChangedSignal(CONFIG.ServerSync.BurnoutAttribute):Connect(pullFromAttributes)
LocalPlayer:GetAttributeChangedSignal("Burnout"):Connect(pullFromAttributes)
LocalPlayer:GetAttributeChangedSignal(CONFIG.ServerSync.IsBurnoutAttribute):Connect(pullFromAttributes)

pullFromAttributes()

return update
