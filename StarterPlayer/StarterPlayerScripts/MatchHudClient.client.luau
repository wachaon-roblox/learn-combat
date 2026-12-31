--!strict
-- 3レーンマップ戦の HUD（タワー占領数・残機・キングHPバー・イベント通知・勝利ファンファーレ＆紙吹雪演出・敗北画面・リトライ）

-- サービスの取得
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local matchEvent = remotesFolder:WaitForChild("ThreeLaneMatchEvent") :: RemoteEvent

-- 定数
local MATCH_CFG = CombatConfig.THREE_LANE_MATCH
local COLOR_TOWER_RED = Color3.fromRGB(224, 72, 68)
local COLOR_TOWER_BLUE = Color3.fromRGB(78, 166, 255)
local COLOR_HEART_ALIVE = Color3.fromRGB(255, 86, 108)
local COLOR_HEART_LOST = Color3.fromRGB(68, 68, 76)
local COLOR_GOLD = Color3.fromRGB(250, 208, 86)
local COLOR_HEAL_GREEN = Color3.fromRGB(108, 248, 158)
local CONFETTI_COLORS: { Color3 } = {
	Color3.fromRGB(255, 215, 72),
	Color3.fromRGB(88, 184, 255),
	Color3.fromRGB(255, 108, 152),
	Color3.fromRGB(110, 245, 162),
	Color3.fromRGB(255, 255, 255),
}

-- 型定義
type SyncPayload = {
	inMatch: boolean,
	phase: string,
	capturedCount: number,
	totalTowers: number,
	deaths: number,
	remainingLives: number,
	maxLives: number,
	kingActive: boolean,
	kingHp: number,
	kingMaxHp: number,
}

-- ファイル内の変数
local screenGui: ScreenGui
local topBar: Frame
local towerLabel: TextLabel
local towerPips: { Frame } = {}
local lifeIcons: { TextLabel } = {}
local kingBarFrame: Frame
local kingHpFill: Frame
local kingHpText: TextLabel
local toastLabel: TextLabel
local toastStroke: UIStroke
local resultOverlay: Frame
local resultCard: Frame
local resultCardStroke: UIStroke
local resultTitle: TextLabel
local resultSubtitle: TextLabel
local retryButton: TextButton
local confettiLayer: Frame
local chestPromptPc: TextLabel
local chestPromptTouchBtn: TextButton
local focusedChestId: number? = nil
local trackedChests: { [Model]: boolean } = {}
local toastToken = 0

local CHEST_INTERACT_MAX_DIST = 18
local CHEST_CENTER_MAX_NORM_DIST = 0.18

local function isTouchDeviceActive(): boolean
	if GuiService:IsTenFootInterface() or not UserInputService.TouchEnabled then
		return false
	end
	if not UserInputService.MouseEnabled or not UserInputService.KeyboardEnabled then
		return true
	end
	return UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

--------------------------------------------------------------------------------
-- サウンド・パーティクル演出
--------------------------------------------------------------------------------

local function playUiSound(soundId: string, volume: number, playbackSpeed: number?)
	if soundId == "" then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.PlaybackSpeed = playbackSpeed or 1.0
	s.Parent = SoundService
	s:Play()
	s.Ended:Connect(function()
		if s.Parent then
			s:Destroy()
		end
	end)
	task.delay(8, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

local function spawnWorldVictoryFireworks()
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	for burstIdx = 1, 3 do
		task.delay((burstIdx - 1) * 0.65, function()
			if not root.Parent then
				return
			end
			local fxPart = Instance.new("Part")
			fxPart.Name = "VictoryCelebrationFx"
			fxPart.Size = Vector3.new(1, 1, 1)
			fxPart.Transparency = 1
			fxPart.Anchored = true
			fxPart.CanCollide = false
			fxPart.CanQuery = false
			fxPart.CanTouch = false
			local offset = Vector3.new(math.random(-8, 8), 9 + burstIdx * 2, math.random(-8, 8))
			fxPart.CFrame = CFrame.new(root.Position + offset)
			fxPart.Parent = workspace

			local emitter = Instance.new("ParticleEmitter")
			emitter.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, COLOR_GOLD),
				ColorSequenceKeypoint.new(0.5, COLOR_TOWER_BLUE),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 132, 180)),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.75),
				NumberSequenceKeypoint.new(1, 0),
			})
			emitter.Lifetime = NumberRange.new(1.1, 1.8)
			emitter.Speed = NumberRange.new(16, 30)
			emitter.SpreadAngle = Vector2.new(180, 180)
			emitter.Acceleration = Vector3.new(0, -18, 0)
			emitter.LightEmission = 0.85
			emitter.Rate = 0
			emitter.Parent = fxPart
			emitter:Emit(65)

			task.delay(2.5, function()
				if fxPart.Parent then
					fxPart:Destroy()
				end
			end)
		end)
	end
end

local function spawnUiConfetti()
	for _, child in confettiLayer:GetChildren() do
		child:Destroy()
	end
	for i = 1, 56 do
		task.delay((i % 14) * 0.08, function()
			if not resultOverlay.Visible then
				return
			end
			local piece = Instance.new("Frame")
			piece.Size = UDim2.fromOffset(math.random(7, 14), math.random(7, 16))
			piece.Position = UDim2.new(math.random() * 0.96 + 0.02, 0, -0.05, 0)
			piece.Rotation = math.random(0, 360)
			piece.BackgroundColor3 = CONFETTI_COLORS[math.random(1, #CONFETTI_COLORS)]
			piece.BorderSizePixel = 0
			piece.Parent = confettiLayer

			local dur = 1.6 + math.random() * 1.4
			local endX = piece.Position.X.Scale + (math.random() - 0.5) * 0.14
			local tween = TweenService:Create(
				piece,
				TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{
					Position = UDim2.new(endX, 0, 1.08, 0),
					Rotation = piece.Rotation + math.random(-360, 360),
				}
			)
			tween.Completed:Connect(function()
				if piece.Parent then
					piece:Destroy()
				end
			end)
			tween:Play()
		end)
	end
end

local function showToast(text: string, accentColor: Color3, durationSec: number)
	toastToken += 1
	local myToken = toastToken
	toastLabel.Text = text
	toastLabel.TextColor3 = accentColor
	toastStroke.Color = accentColor
	toastLabel.Visible = true
	toastLabel.BackgroundTransparency = 0.22
	toastLabel.TextTransparency = 0

	task.delay(durationSec, function()
		if toastToken ~= myToken then
			return
		end
		local fade = TweenService:Create(
			toastLabel,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1, TextTransparency = 1 }
		)
		fade.Completed:Connect(function()
			if toastToken == myToken then
				toastLabel.Visible = false
			end
		end)
		fade:Play()
	end)
end

--------------------------------------------------------------------------------
-- UI 構築
--------------------------------------------------------------------------------

local function buildUi()
	for _, child in PlayerGui:GetChildren() do
		if child.Name == "ThreeLaneMatchHudGui" and child:IsA("ScreenGui") then
			child:Destroy()
		end
	end

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "ThreeLaneMatchHudGui"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = PlayerGui

	-- 上部ステータスバー（タワー占領状況＋プレイヤー残機）
	topBar = Instance.new("Frame")
	topBar.Name = "TopMatchBar"
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 12)
	topBar.Size = UDim2.fromOffset(390, 44)
	topBar.BackgroundColor3 = Color3.fromRGB(12, 16, 24)
	topBar.BackgroundTransparency = 0.22
	topBar.BorderSizePixel = 0
	topBar.Visible = false
	topBar.Parent = screenGui

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 10)
	barCorner.Parent = topBar

	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.fromRGB(92, 112, 148)
	barStroke.Thickness = 1.4
	barStroke.Parent = topBar

	towerLabel = Instance.new("TextLabel")
	towerLabel.Position = UDim2.new(0, 12, 0, 4)
	towerLabel.Size = UDim2.fromOffset(110, 16)
	towerLabel.BackgroundTransparency = 1
	towerLabel.Font = Enum.Font.RobotoMono
	towerLabel.TextSize = 12
	towerLabel.TextXAlignment = Enum.TextXAlignment.Left
	towerLabel.TextColor3 = Color3.fromRGB(235, 240, 250)
	towerLabel.Text = "TOWERS 0/6"
	towerLabel.Parent = topBar

	for i = 1, 6 do
		local pip = Instance.new("Frame")
		pip.Name = "TowerPip_" .. i
		pip.Position = UDim2.new(0, 12 + (i - 1) * 20, 0, 23)
		pip.Size = UDim2.fromOffset(14, 14)
		pip.BackgroundColor3 = COLOR_TOWER_RED
		pip.BorderSizePixel = 0
		pip.Parent = topBar

		local pCorner = Instance.new("UICorner")
		pCorner.CornerRadius = UDim.new(1, 0)
		pCorner.Parent = pip
		table.insert(towerPips, pip)
	end

	local divider = Instance.new("Frame")
	divider.Position = UDim2.new(0, 248, 0, 8)
	divider.Size = UDim2.fromOffset(2, 28)
	divider.BackgroundColor3 = Color3.fromRGB(70, 82, 102)
	divider.BorderSizePixel = 0
	divider.Parent = topBar

	local livesTitle = Instance.new("TextLabel")
	livesTitle.Position = UDim2.new(0, 260, 0, 4)
	livesTitle.Size = UDim2.fromOffset(120, 14)
	livesTitle.BackgroundTransparency = 1
	livesTitle.Font = Enum.Font.RobotoMono
	livesTitle.TextSize = 11
	livesTitle.TextXAlignment = Enum.TextXAlignment.Left
	livesTitle.TextColor3 = Color3.fromRGB(210, 215, 225)
	livesTitle.Text = "残機 (2回まで復活)"
	livesTitle.Parent = topBar

	for i = 1, 3 do
		local heart = Instance.new("TextLabel")
		heart.Name = "LifeHeart_" .. i
		heart.Position = UDim2.new(0, 260 + (i - 1) * 32, 0, 18)
		heart.Size = UDim2.fromOffset(28, 22)
		heart.BackgroundTransparency = 1
		heart.Font = Enum.Font.GothamBold
		heart.TextSize = 19
		heart.Text = "♥"
		heart.TextColor3 = COLOR_HEART_ALIVE
		heart.Parent = topBar
		table.insert(lifeIcons, heart)
	end

	-- ボス「キング」HPバー（全タワー占領で表示）
	kingBarFrame = Instance.new("Frame")
	kingBarFrame.Name = "KingBossHpBar"
	kingBarFrame.AnchorPoint = Vector2.new(0.5, 0)
	kingBarFrame.Position = UDim2.new(0.5, 0, 0, 64)
	kingBarFrame.Size = UDim2.fromOffset(420, 38)
	kingBarFrame.BackgroundColor3 = Color3.fromRGB(24, 10, 14)
	kingBarFrame.BackgroundTransparency = 0.16
	kingBarFrame.BorderSizePixel = 0
	kingBarFrame.Visible = false
	kingBarFrame.Parent = screenGui

	local kbCorner = Instance.new("UICorner")
	kbCorner.CornerRadius = UDim.new(0, 8)
	kbCorner.Parent = kingBarFrame

	local kbStroke = Instance.new("UIStroke")
	kbStroke.Color = COLOR_GOLD
	kbStroke.Thickness = 1.8
	kbStroke.Parent = kingBarFrame

	kingHpText = Instance.new("TextLabel")
	kingHpText.Position = UDim2.new(0, 12, 0, 3)
	kingHpText.Size = UDim2.new(1, -24, 0, 16)
	kingHpText.BackgroundTransparency = 1
	kingHpText.Font = Enum.Font.GothamBold
	kingHpText.TextSize = 13
	kingHpText.TextColor3 = COLOR_GOLD
	kingHpText.Text = "👑 キング   600 / 600"
	kingHpText.Parent = kingBarFrame

	local track = Instance.new("Frame")
	track.Position = UDim2.new(0, 12, 0, 22)
	track.Size = UDim2.new(1, -24, 0, 10)
	track.BackgroundColor3 = Color3.fromRGB(58, 26, 32)
	track.BorderSizePixel = 0
	track.ClipsDescendants = true
	track.Parent = kingBarFrame

	local trCorner = Instance.new("UICorner")
	trCorner.CornerRadius = UDim.new(0, 4)
	trCorner.Parent = track

	kingHpFill = Instance.new("Frame")
	kingHpFill.Size = UDim2.fromScale(1, 1)
	kingHpFill.BackgroundColor3 = Color3.fromRGB(224, 48, 56)
	kingHpFill.BorderSizePixel = 0
	kingHpFill.Parent = track

	local flCorner = Instance.new("UICorner")
	flCorner.CornerRadius = UDim.new(0, 4)
	flCorner.Parent = kingHpFill

	-- イベント通知トースト
	toastLabel = Instance.new("TextLabel")
	toastLabel.Name = "MatchToast"
	toastLabel.AnchorPoint = Vector2.new(0.5, 0)
	toastLabel.Position = UDim2.new(0.5, 0, 0, 114)
	toastLabel.Size = UDim2.fromOffset(460, 42)
	toastLabel.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
	toastLabel.BackgroundTransparency = 0.22
	toastLabel.BorderSizePixel = 0
	toastLabel.Font = Enum.Font.GothamBold
	toastLabel.TextSize = 16
	toastLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	toastLabel.Visible = false
	toastLabel.Parent = screenGui

	local toastCorner = Instance.new("UICorner")
	toastCorner.CornerRadius = UDim.new(0, 8)
	toastCorner.Parent = toastLabel

	toastStroke = Instance.new("UIStroke")
	toastStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	toastStroke.Color = COLOR_TOWER_BLUE
	toastStroke.Thickness = 1.5
	toastStroke.Parent = toastLabel

	-- 勝敗結果オーバーレイ
	resultOverlay = Instance.new("Frame")
	resultOverlay.Name = "MatchResultOverlay"
	resultOverlay.Size = UDim2.fromScale(1, 1)
	resultOverlay.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	resultOverlay.BackgroundTransparency = 0.45
	resultOverlay.BorderSizePixel = 0
	resultOverlay.Visible = false
	resultOverlay.Parent = screenGui

	confettiLayer = Instance.new("Frame")
	confettiLayer.Name = "ConfettiLayer"
	confettiLayer.Size = UDim2.fromScale(1, 1)
	confettiLayer.BackgroundTransparency = 1
	confettiLayer.ClipsDescendants = true
	confettiLayer.Parent = resultOverlay

	resultCard = Instance.new("Frame")
	resultCard.AnchorPoint = Vector2.new(0.5, 0.5)
	resultCard.Position = UDim2.fromScale(0.5, 0.46)
	resultCard.Size = UDim2.fromOffset(480, 230)
	resultCard.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
	resultCard.BackgroundTransparency = 0.08
	resultCard.BorderSizePixel = 0
	resultCard.Parent = resultOverlay

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 16)
	cardCorner.Parent = resultCard

	resultCardStroke = Instance.new("UIStroke")
	resultCardStroke.Color = COLOR_GOLD
	resultCardStroke.Thickness = 2.5
	resultCardStroke.Parent = resultCard

	resultTitle = Instance.new("TextLabel")
	resultTitle.Position = UDim2.new(0, 20, 0, 26)
	resultTitle.Size = UDim2.new(1, -40, 0, 56)
	resultTitle.BackgroundTransparency = 1
	resultTitle.Font = Enum.Font.GothamBlack
	resultTitle.TextSize = 42
	resultTitle.TextColor3 = COLOR_GOLD
	resultTitle.Text = "VICTORY!"
	resultTitle.Parent = resultCard

	resultSubtitle = Instance.new("TextLabel")
	resultSubtitle.Position = UDim2.new(0, 20, 0, 90)
	resultSubtitle.Size = UDim2.new(1, -40, 0, 44)
	resultSubtitle.BackgroundTransparency = 1
	resultSubtitle.Font = Enum.Font.GothamBold
	resultSubtitle.TextSize = 18
	resultSubtitle.TextColor3 = Color3.fromRGB(238, 242, 250)
	resultSubtitle.Text = "キングを撃破！ プレイヤーの勝利！"
	resultSubtitle.Parent = resultCard

	retryButton = Instance.new("TextButton")
	retryButton.AnchorPoint = Vector2.new(0.5, 1)
	retryButton.Position = UDim2.new(0.5, 0, 1, -24)
	retryButton.Size = UDim2.fromOffset(220, 46)
	retryButton.BackgroundColor3 = Color3.fromRGB(54, 132, 224)
	retryButton.Font = Enum.Font.GothamBold
	retryButton.TextSize = 18
	retryButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	retryButton.Text = "もう一度挑戦する"
	retryButton.Parent = resultCard

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 10)
	btnCorner.Parent = retryButton

	retryButton.MouseButton1Click:Connect(function()
		resultOverlay.Visible = false
		matchEvent:FireServer("RequestRetry")
	end)

	-- 宝箱開封プロンプト（PC: お知らせ / タブレット: タップボタン）
	chestPromptPc = Instance.new("TextLabel")
	chestPromptPc.Name = "ChestPromptPc"
	chestPromptPc.AnchorPoint = Vector2.new(0.5, 0.5)
	chestPromptPc.Position = UDim2.fromScale(0.5, 0.58)
	chestPromptPc.Size = UDim2.fromOffset(210, 42)
	chestPromptPc.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
	chestPromptPc.BackgroundTransparency = 0.18
	chestPromptPc.BorderSizePixel = 0
	chestPromptPc.Font = Enum.Font.GothamBold
	chestPromptPc.TextSize = 17
	chestPromptPc.TextColor3 = Color3.fromRGB(255, 246, 210)
	chestPromptPc.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	chestPromptPc.TextStrokeTransparency = 0.35
	chestPromptPc.Text = "[F] 宝箱を開ける"
	chestPromptPc.Visible = false
	chestPromptPc.ZIndex = 20
	chestPromptPc.Parent = screenGui

	local pcCorner = Instance.new("UICorner")
	pcCorner.CornerRadius = UDim.new(0, 10)
	pcCorner.Parent = chestPromptPc

	local pcStroke = Instance.new("UIStroke")
	pcStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	pcStroke.Color = COLOR_GOLD
	pcStroke.Thickness = 2
	pcStroke.Parent = chestPromptPc

	chestPromptTouchBtn = Instance.new("TextButton")
	chestPromptTouchBtn.Name = "ChestPromptTouchButton"
	chestPromptTouchBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	chestPromptTouchBtn.Position = UDim2.fromScale(0.5, 0.58)
	chestPromptTouchBtn.Size = UDim2.fromOffset(200, 52)
	chestPromptTouchBtn.BackgroundColor3 = Color3.fromRGB(28, 34, 52)
	chestPromptTouchBtn.BackgroundTransparency = 0.12
	chestPromptTouchBtn.BorderSizePixel = 0
	chestPromptTouchBtn.AutoButtonColor = true
	chestPromptTouchBtn.Font = Enum.Font.GothamBold
	chestPromptTouchBtn.TextSize = 18
	chestPromptTouchBtn.TextColor3 = Color3.fromRGB(255, 246, 210)
	chestPromptTouchBtn.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	chestPromptTouchBtn.TextStrokeTransparency = 0.35
	chestPromptTouchBtn.Text = "宝箱を開ける"
	chestPromptTouchBtn.Visible = false
	chestPromptTouchBtn.ZIndex = 20
	chestPromptTouchBtn.Parent = screenGui

	local touchCorner = Instance.new("UICorner")
	touchCorner.CornerRadius = UDim.new(0, 12)
	touchCorner.Parent = chestPromptTouchBtn

	local touchStroke = Instance.new("UIStroke")
	touchStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	touchStroke.Color = COLOR_GOLD
	touchStroke.Thickness = 2.2
	touchStroke.Parent = chestPromptTouchBtn

	chestPromptTouchBtn.MouseButton1Click:Connect(function()
		if focusedChestId ~= nil then
			matchEvent:FireServer("OpenChest", focusedChestId)
		end
	end)
end

local function updateKingHpBar(hp: number, maxHp: number)
	local safeMax = math.max(1, maxHp)
	local ratio = math.clamp(hp / safeMax, 0, 1)
	kingHpFill.Size = UDim2.fromScale(ratio, 1)
	kingHpText.Text = string.format("👑 キング   %d / %d", math.max(0, hp), safeMax)
end

local function applySyncState(data: SyncPayload)
	local loggedIn = (LocalPlayer:GetAttribute("IsLoggedIn") == true)
	topBar.Visible = loggedIn and data.inMatch

	towerLabel.Text = string.format("TOWERS %d/%d", data.capturedCount, data.totalTowers)
	for i, pip in towerPips do
		pip.BackgroundColor3 = if i <= data.capturedCount then COLOR_TOWER_BLUE else COLOR_TOWER_RED
	end

	while #lifeIcons < data.remainingLives do
		local idx = #lifeIcons + 1
		local heart = Instance.new("TextLabel")
		heart.Name = "LifeHeart_" .. idx
		heart.Position = UDim2.new(0, 260 + (idx - 1) * 32, 0, 18)
		heart.Size = UDim2.fromOffset(28, 22)
		heart.BackgroundTransparency = 1
		heart.Font = Enum.Font.GothamBold
		heart.TextSize = 19
		heart.Text = "♥"
		heart.TextColor3 = COLOR_HEART_ALIVE
		heart.Parent = topBar
		table.insert(lifeIcons, heart)
	end

	for i, heart in lifeIcons do
		heart.TextColor3 = if i <= data.remainingLives then COLOR_HEART_ALIVE else COLOR_HEART_LOST
	end

	kingBarFrame.Visible = loggedIn and data.inMatch and data.kingActive
	if data.kingActive then
		updateKingHpBar(data.kingHp, data.kingMaxHp)
	end

	if data.phase == "Active" or data.phase == "KingReleased" then
		resultOverlay.Visible = false
	end
end

buildUi()

matchEvent.OnClientEvent:Connect(function(kind: unknown, arg1: unknown, arg2: unknown)
	if kind == "SyncState" and typeof(arg1) == "table" then
		applySyncState(arg1 :: SyncPayload)
	elseif kind == "TowerCaptured" and typeof(arg1) == "number" and typeof(arg2) == "number" then
		playUiSound(MATCH_CFG.TOWER_CAPTURE_SOUND_ID, 0.85, 1.05)
		showToast(string.format("タワー占領！ (%d / %d)", arg1, arg2), COLOR_TOWER_BLUE, 3.0)
	elseif kind == "PotionHealed" and typeof(arg1) == "number" then
		playUiSound(MATCH_CFG.POTION_HEAL_SOUND_ID, 0.85, 1.15)
		showToast(string.format("HPポーション取得！  HP +%d 回復", arg1), COLOR_HEAL_GREEN, 2.4)
	elseif kind == "PotionStaminaRecovered" then
		playUiSound(MATCH_CFG.POTION_HEAL_SOUND_ID, 0.90, 1.30)
		showToast("スタミナポーション取得！  スタミナ全回復（バーンアウト解除）", COLOR_TOWER_BLUE, 2.6)
	elseif kind == "PotionLifeRecovered" and typeof(arg1) == "number" then
		playUiSound(MATCH_CFG.POTION_HEAL_SOUND_ID, 0.95, 1.45)
		showToast(string.format("ライフポーション取得！  ライフ +1（残り残機: %d）", arg1), COLOR_HEART_ALIVE, 2.8)
	elseif kind == "KingReleased" then
		playUiSound(MATCH_CFG.GATE_OPEN_SOUND_ID, 0.95, 0.85)
		showToast("全タワー占領！ 赤城の門が開き「キング」が出撃！", COLOR_GOLD, 4.5)
	elseif kind == "KingHpUpdate" and typeof(arg1) == "number" and typeof(arg2) == "number" then
		updateKingHpBar(arg1, arg2)
	elseif kind == "PlayerRespawning" and typeof(arg1) == "number" then
		showToast(string.format("青拠点へ復活します（残り残機: %d）", arg1), COLOR_HEART_ALIVE, 2.5)
	elseif kind == "MatchResult" and typeof(arg1) == "string" then
		resultOverlay.Visible = true
		if arg1 == "Victory" then
			resultCardStroke.Color = COLOR_GOLD
			resultTitle.TextColor3 = COLOR_GOLD
			resultTitle.Text = "VICTORY!"
			resultSubtitle.Text = "キングを撃破しました！ プレイヤーの勝利！"
			retryButton.BackgroundColor3 = Color3.fromRGB(54, 132, 224)
			playUiSound(MATCH_CFG.VICTORY_FANFARE_SOUND_ID, 1.0, 1.0)
			spawnWorldVictoryFireworks()
			spawnUiConfetti()
		else
			resultCardStroke.Color = COLOR_TOWER_RED
			resultTitle.TextColor3 = COLOR_TOWER_RED
			resultTitle.Text = "DEFEAT"
			resultSubtitle.Text = "3回死亡しました… コンピューターの勝利"
			retryButton.BackgroundColor3 = Color3.fromRGB(186, 56, 56)
			playUiSound(MATCH_CFG.DEFEAT_SOUND_ID, 0.9, 0.9)
		end
	end
end)

LocalPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(function()
	if LocalPlayer:GetAttribute("IsLoggedIn") == true then
		matchEvent:FireServer("RequestSync")
	else
		topBar.Visible = false
		kingBarFrame.Visible = false
		resultOverlay.Visible = false
	end
end)

if LocalPlayer:GetAttribute("IsLoggedIn") == true then
	matchEvent:FireServer("RequestSync")
end

--------------------------------------------------------------------------------
-- 宝箱の中央視認検出・開封入力（PC: Fキー / タブレット: ボタン）
--------------------------------------------------------------------------------
local function tryTrackChest(inst: Instance)
	if inst:IsA("Model") and inst:GetAttribute("IsTreasureChest") == true then
		trackedChests[inst] = true
	end
end

for _, child in Workspace:GetChildren() do
	tryTrackChest(child)
end
Workspace.ChildAdded:Connect(tryTrackChest)
Workspace.ChildRemoved:Connect(function(inst: Instance)
	if inst:IsA("Model") then
		trackedChests[inst] = nil
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.F and focusedChestId ~= nil and not isTouchDeviceActive() then
		matchEvent:FireServer("OpenChest", focusedChestId)
	end
end)

RunService.RenderStepped:Connect(function()
	local loggedIn = LocalPlayer:GetAttribute("IsLoggedIn") == true
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local camera = Workspace.CurrentCamera

	if not loggedIn or GuiService.MenuIsOpen or not char or not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") or not camera then
		focusedChestId = nil
		chestPromptPc.Visible = false
		chestPromptTouchBtn.Visible = false
		return
	end

	local vpSize = camera.ViewportSize
	if vpSize.X <= 1 or vpSize.Y <= 1 then
		focusedChestId = nil
		chestPromptPc.Visible = false
		chestPromptTouchBtn.Visible = false
		return
	end

	local bestChestId: number? = nil
	local bestCenterDist = CHEST_CENTER_MAX_NORM_DIST
	local playerPos = root.Position

	for chestModel in trackedChests do
		if not chestModel.Parent then
			trackedChests[chestModel] = nil
			continue
		end
		if chestModel:GetAttribute("ChestOpened") == true then
			continue
		end
		local chestIdAttr = chestModel:GetAttribute("ChestId")
		if typeof(chestIdAttr) ~= "number" then
			continue
		end
		local core = chestModel.PrimaryPart or chestModel:FindFirstChild("ChestCore")
		if not core or not core:IsA("BasePart") then
			continue
		end
		if (core.Position - playerPos).Magnitude > CHEST_INTERACT_MAX_DIST then
			continue
		end

		local vpPoint, onScreen = camera:WorldToViewportPoint(core.Position)
		if not onScreen or vpPoint.Z <= 0 then
			continue
		end
		local normX = vpPoint.X / vpSize.X
		local normY = vpPoint.Y / vpSize.Y
		local centerDist = math.sqrt((normX - 0.5) ^ 2 + (normY - 0.5) ^ 2)
		if centerDist <= bestCenterDist then
			bestCenterDist = centerDist
			bestChestId = chestIdAttr
		end
	end

	focusedChestId = bestChestId
	if bestChestId ~= nil then
		local isTouch = isTouchDeviceActive()
		chestPromptPc.Visible = not isTouch
		chestPromptTouchBtn.Visible = isTouch
	else
		chestPromptPc.Visible = false
		chestPromptTouchBtn.Visible = false
	end
end)
