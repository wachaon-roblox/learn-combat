--!strict
-- 3レーンマップ戦（全6タワー占領・回復ポーション生成・赤城木製ドア開放・ボス「キング」出撃・残機2回復活＆勝敗判定）のサーバー管理スクリプト

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes") :: Folder
if not remotesFolder or not remotesFolder:IsA("Folder") then
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = ReplicatedStorage
	remotesFolder = folder
end

local matchEvent = remotesFolder:FindFirstChild("ThreeLaneMatchEvent") :: RemoteEvent
if not matchEvent or not matchEvent:IsA("RemoteEvent") then
	local remote = Instance.new("RemoteEvent")
	remote.Name = "ThreeLaneMatchEvent"
	remote.Parent = remotesFolder
	matchEvent = remote
end

local playerEnteredMapEvent = ServerStorage:FindFirstChild("ThreeLanePlayerEntered") :: BindableEvent
if not playerEnteredMapEvent or not playerEnteredMapEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "ThreeLanePlayerEntered"
	bindable.Parent = ServerStorage
	playerEnteredMapEvent = bindable
end

local requestRespawnEvent = ServerStorage:FindFirstChild("RequestPlayerRespawn") :: BindableEvent
if not requestRespawnEvent or not requestRespawnEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "RequestPlayerRespawn"
	bindable.Parent = ServerStorage
	requestRespawnEvent = bindable
end

local staminaModifyEvent = ServerStorage:FindFirstChild("CombatStaminaModify") :: BindableEvent
if not staminaModifyEvent or not staminaModifyEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "CombatStaminaModify"
	bindable.Parent = ServerStorage
	staminaModifyEvent = bindable
end

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local MATCH_CFG = CombatConfig.THREE_LANE_MATCH
local MAP_MODEL_NAME = "ThreeLaneMap"
local DEST_PART_NAME = "BlueBaseWarpDestination"
local ENEMY_TEMPLATE_SOURCE_NAME = "敵"
local ASSIGNABLE_SKILLS: { string } = { "Tackle", "SlashSkill", "BodySlam", "Blow", "Smite", "Ichimonji" }

local RED_MAIN = Color3.fromRGB(204, 62, 58)
local RED_DARK = Color3.fromRGB(162, 44, 42)
local RED_FLOWER = Color3.fromRGB(255, 118, 108)
local BLUE_MAIN = Color3.fromRGB(58, 126, 214)
local BLUE_DARK = Color3.fromRGB(40, 96, 174)
local BLUE_FLOWER = Color3.fromRGB(108, 188, 255)
local KING_TORSO_COLOR = Color3.fromRGB(168, 28, 36)
local GOLD_COLOR = Color3.fromRGB(238, 196, 68)
local RUBY_COLOR = Color3.fromRGB(235, 38, 58)
local POTION_LIQUID_COLOR = Color3.fromRGB(68, 244, 132)

local TOWER_SPECS: { { name: string, x: number, z: number, baseY: number, enemyCount: number } } = {
	{ name = "BlueTower_Left", x = -250, z = -620, baseY = 8.0, enemyCount = 1 },
	{ name = "BlueTower_Mid", x = 0, z = -620, baseY = 8.0, enemyCount = 1 },
	{ name = "BlueTower_Right", x = 250, z = -620, baseY = 8.0, enemyCount = 1 },
	{ name = "RedTower_Left", x = -250, z = -900, baseY = 8.0, enemyCount = 2 },
	{ name = "RedTower_Mid", x = 0, z = -900, baseY = 8.0, enemyCount = 2 },
	{ name = "RedTower_Right", x = 250, z = -900, baseY = 8.0, enemyCount = 2 },
}

local KING_SPAWN_CFRAME = CFrame.lookAt(Vector3.new(0, 25.0, -1238), Vector3.new(0, 25.0, -1100))
local KING_MARCH_WAYPOINTS: { Vector3 } = {
	Vector3.new(0, 21.0, -1163),
	Vector3.new(0, 21.0, -1144),
	Vector3.new(0, 15.0, -1106),
}

-- 型定義
type MatchPhase = "Active" | "KingReleased" | "Victory" | "Defeat"

type ActivePotion = {
	model: Model,
	baseCFrame: CFrame,
	spawnedAt: number,
	collected: boolean,
}

-- ファイル内の変数
local enemyTemplate: Model? = nil
local matchSessionId = 0
local matchPhase: MatchPhase = "Active"
local capturedCount = 0
local totalTowers = #TOWER_SPECS
local towerCaptured: { [string]: boolean } = {}
local towerAliveEnemies: { [string]: number } = {}
local spawnedMapEnemies: { Model } = {}
local activeKing: Model? = nil
local activePotions: { ActivePotion } = {}
local playerDeaths: { [Player]: number } = {}
local playerInMatch: { [Player]: boolean } = {}

--------------------------------------------------------------------------------
-- ヘルパー関数
--------------------------------------------------------------------------------

local function getMapModel(): Model?
	local found = Workspace:FindFirstChild(MAP_MODEL_NAME)
	if found and found:IsA("Model") then
		return found
	end
	return nil
end

local function getBlueBaseDestinationCFrame(): CFrame
	local mapModel = getMapModel()
	local destPart = if mapModel then mapModel:FindFirstChild(DEST_PART_NAME, true) else nil
	if destPart and destPart:IsA("BasePart") then
		return destPart.CFrame + Vector3.new(0, 3.5, 0)
	end
	return CFrame.lookAt(Vector3.new(0, 18.5, -419), Vector3.new(0, 18.5, -520))
end

local function applyTorsoColor(npcModel: Model, color: Color3)
	local bodyColors = npcModel:FindFirstChildOfClass("BodyColors")
	if bodyColors then
		bodyColors.TorsoColor3 = color
	end
	for _, partName in { "Torso", "UpperTorso", "LowerTorso" } do
		local torsoPart = npcModel:FindFirstChild(partName)
		if torsoPart and torsoPart:IsA("BasePart") then
			torsoPart.Color = color
		end
	end
end

local function captureEnemyTemplate(): Model?
	if enemyTemplate then
		return enemyTemplate
	end
	local source = Workspace:FindFirstChild(ENEMY_TEMPLATE_SOURCE_NAME)
	if not source then
		source = Workspace:WaitForChild(ENEMY_TEMPLATE_SOURCE_NAME, 10)
	end
	if not source or not source:IsA("Model") then
		warn("[ThreeLaneMatchServer] Source enemy model '敵' not found in Workspace")
		return nil
	end

	local prevArchivable = source.Archivable
	source.Archivable = true
	local clone = source:Clone()
	source.Archivable = prevArchivable
	if not clone then
		return nil
	end

	local animSaves = clone:FindFirstChild("AnimSaves")
	if animSaves then
		animSaves:Destroy()
	end
	-- 起動済みの Workspace.敵 に付与された実行時拘束（NpcFaceOrientation / LinearVelocity 等）をすべて除去して純粋な雛形にする
	for _, desc in clone:GetDescendants() do
		if
			desc:IsA("AlignOrientation")
			or desc:IsA("LinearVelocity")
			or desc:IsA("VectorForce")
			or desc:IsA("BallSocketConstraint")
			or desc:IsA("NoCollisionConstraint")
			or desc.Name == "NpcFaceAttachment"
			or desc.Name == "NpcFaceOrientation"
			or desc.Name == "NpcSlashLungeAttachment"
			or desc.Name == "NpcSlashLungeVelocity"
			or desc.Name == "HitKnockbackAttachment"
			or desc.Name == "HitKnockbackVelocity"
		then
			desc:Destroy()
		end
	end
	clone:SetAttribute("IsTrainingDummy", nil)
	clone:SetAttribute("IsTrackedCombatNpcSlot", nil)
	clone:SetAttribute("NoDamageDeathStreak", nil)
	clone:SetAttribute("NpcArchetype", nil)
	clone:SetAttribute("NpcSkill", nil)
	clone:SetAttribute("CounterCombo3Dummy", nil)
	clone:SetAttribute("NpcActivated", nil)
	clone.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	local hum = clone:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
		hum.Health = CombatConfig.DEFAULT_MAX_HEALTH
		hum.BreakJointsOnDeath = false
	end

	enemyTemplate = clone
	return clone
end

local function setTowerColor(towerName: string, isBlue: boolean)
	local mapModel = getMapModel()
	local towersFolder = if mapModel then mapModel:FindFirstChild("Towers") else nil
	local tower = if towersFolder then towersFolder:FindFirstChild(towerName) else nil
	if not tower then
		return
	end

	local mainCol = if isBlue then BLUE_MAIN else RED_MAIN
	local darkCol = if isBlue then BLUE_DARK else RED_DARK
	local flowerCol = if isBlue then BLUE_FLOWER else RED_FLOWER

	tower:SetAttribute("Captured", isBlue)
	for _, desc in tower:GetDescendants() do
		if desc:IsA("BasePart") then
			local decorType = desc:GetAttribute("TowerDecorType")
			if decorType == "Main" or desc.Name == "FlagCloth" then
				desc.Color = mainCol
			elseif decorType == "Dark" then
				desc.Color = darkCol
			elseif decorType == "Flower" or desc.Name == "Flower" then
				desc.Color = flowerCol
			elseif string.sub(desc.Name, 1, 10) == "CupolaRoof" then
				local idx = tonumber(string.sub(desc.Name, 11)) or 0
				desc.Color = if (idx % 2 == 0) then mainCol else darkCol
			end
		end
	end
end

local function setRedCastleGatesOpen(open: boolean, animate: boolean)
	local mapModel = getMapModel()
	local castles = if mapModel then mapModel:FindFirstChild("CastlesAndBases") else nil
	local redCastle = if castles then castles:FindFirstChild("RedCastleBase") else nil
	local gatesFolder = if redCastle then redCastle:FindFirstChild("RedCastleGates") else nil
	if not gatesFolder then
		return
	end

	local durSec = MATCH_CFG.GATE_OPEN_DURATION_FRAMES / FRAME_RATE
	for _, doorModel in gatesFolder:GetChildren() do
		if not doorModel:IsA("Model") then
			continue
		end
		local closedAttr = doorModel:GetAttribute("ClosedCF")
		local openAttr = doorModel:GetAttribute("OpenCF")
		if typeof(closedAttr) ~= "CFrame" or typeof(openAttr) ~= "CFrame" then
			continue
		end
		local targetCF = if open then openAttr else closedAttr
		local startCF = doorModel:GetPivot()
		doorModel:SetAttribute("IsOpen", open)

		if not animate then
			doorModel:PivotTo(targetCF)
		else
			local cfVal = Instance.new("CFrameValue")
			cfVal.Value = startCF
			local conn = cfVal.Changed:Connect(function(newCF: CFrame)
				if doorModel.Parent then
					doorModel:PivotTo(newCF)
				end
			end)
			local tween = TweenService:Create(
				cfVal,
				TweenInfo.new(durSec, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
				{ Value = targetCF }
			)
			tween.Completed:Connect(function()
				conn:Disconnect()
				cfVal:Destroy()
				if doorModel.Parent then
					doorModel:PivotTo(targetCF)
				end
			end)
			tween:Play()
		end
	end
end

local function syncMatchStateToPlayer(player: Player)
	local deaths = playerDeaths[player] or 0
	local remainingLives = math.max(0, (MATCH_CFG.MAX_PLAYER_DEATHS_ALLOWED + 1) - deaths)
	local kingHp = 0
	local kingMaxHp = MATCH_CFG.KING_MAX_HEALTH
	if activeKing and activeKing.Parent then
		local kHum = activeKing:FindFirstChildOfClass("Humanoid")
		if kHum then
			kingHp = math.max(0, math.floor(kHum.Health + 0.5))
			kingMaxHp = math.floor(kHum.MaxHealth + 0.5)
		end
	end
	matchEvent:FireClient(player, "SyncState", {
		inMatch = playerInMatch[player] == true,
		phase = matchPhase,
		capturedCount = capturedCount,
		totalTowers = totalTowers,
		deaths = deaths,
		remainingLives = remainingLives,
		maxLives = MATCH_CFG.MAX_PLAYER_DEATHS_ALLOWED + 1,
		kingActive = (matchPhase == "KingReleased"),
		kingHp = kingHp,
		kingMaxHp = kingMaxHp,
	})
end

local function broadcastMatchState()
	for _, player in Players:GetPlayers() do
		syncMatchStateToPlayer(player)
	end
end

--------------------------------------------------------------------------------
-- 回復ポーション生成（タワー占領時に出現・接触で不足HPの1/3回復・60秒で自動削除）
--------------------------------------------------------------------------------

local function clearAllPotions()
	for _, entry in activePotions do
		entry.collected = true
		if entry.model.Parent then
			entry.model:Destroy()
		end
	end
	table.clear(activePotions)
end

local function spawnCapturePotion(towerName: string, worldPos: Vector3, sessionId: number)
	local potionModel = Instance.new("Model")
	potionModel.Name = "TowerHealPotion_" .. towerName
	local baseCF = CFrame.new(worldPos)

	-- 接触判定用のルートパーツ（非衝突・広めの接触半径）
	local trigger = Instance.new("Part")
	trigger.Name = "PotionTrigger"
	trigger.Size = Vector3.new(5.0, 5.0, 5.0)
	trigger.CFrame = baseCF
	trigger.Transparency = 1
	trigger.Anchored = true
	trigger.CanCollide = false
	trigger.CanTouch = true
	trigger.CanQuery = false
	trigger.Parent = potionModel
	potionModel.PrimaryPart = trigger

	local function addVisualPart(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?, transp: number?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = baseCF * relCF
		p.Color = col
		p.Material = mat
		if shape then
			p.Shape = shape
		end
		p.Transparency = transp or 0
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Parent = potionModel
		return p
	end

	-- ガラスフラスコ本体・光る緑ポーション液・ネック・コルク栓
	local liquid = addVisualPart("PotionLiquid", Vector3.new(1.9, 1.9, 1.9), CFrame.new(0, -0.15, 0), POTION_LIQUID_COLOR, Enum.Material.Neon, Enum.PartType.Ball, 0)
	addVisualPart("PotionGlass", Vector3.new(2.3, 2.3, 2.3), CFrame.new(0, -0.1, 0), Color3.fromRGB(220, 255, 240), Enum.Material.Glass, Enum.PartType.Ball, 0.55)
	addVisualPart("PotionNeck", Vector3.new(1.0, 0.75, 0.75), CFrame.new(0, 1.15, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(225, 248, 245), Enum.Material.Glass, Enum.PartType.Cylinder, 0.45)
	addVisualPart("PotionCork", Vector3.new(0.55, 0.65, 0.65), CFrame.new(0, 1.68, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(168, 122, 74), Enum.Material.Wood, Enum.PartType.Cylinder, 0)

	local light = Instance.new("PointLight")
	light.Color = POTION_LIQUID_COLOR
	light.Brightness = 2.0
	light.Range = 18
	light.Parent = liquid

	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(POTION_LIQUID_COLOR, Color3.fromRGB(220, 255, 230))
	sparkle.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkle.Lifetime = NumberRange.new(0.5, 1.0)
	sparkle.Rate = 14
	sparkle.Speed = NumberRange.new(1.5, 3.5)
	sparkle.SpreadAngle = Vector2.new(35, 35)
	sparkle.Parent = liquid

	-- 頭上ラベル
	local bb = Instance.new("BillboardGui")
	bb.Name = "PotionLabel"
	bb.Adornee = trigger
	bb.Size = UDim2.fromOffset(170, 44)
	bb.StudsOffset = Vector3.new(0, 3.2, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 120
	bb.Parent = trigger

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(10, 34, 22)
	label.BackgroundTransparency = 0.25
	label.Font = Enum.Font.GothamBold
	label.TextSize = 12
	label.TextColor3 = Color3.fromRGB(145, 255, 185)
	label.Text = "回復ポーション\n(HP+50 / 満タン時スタミナ全快)"
	label.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = label

	potionModel.Parent = Workspace

	local entry: ActivePotion = {
		model = potionModel,
		baseCFrame = baseCF,
		spawnedAt = os.clock(),
		collected = false,
	}
	table.insert(activePotions, entry)

	trigger.Touched:Connect(function(hit: BasePart)
		if entry.collected or sessionId ~= matchSessionId then
			return
		end
		local character = hit:FindFirstAncestorOfClass("Model")
		if not character then
			return
		end
		local player = Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return
		end

		entry.collected = true
		if humanoid.Health >= humanoid.MaxHealth - 1e-3 then
			-- HP が最大の場合はスタミナ全回復＋バーンアウト即時解除
			staminaModifyEvent:Fire(player, "FullRecover")
			matchEvent:FireClient(player, "PotionStaminaRecovered")
		else
			local prevHp = humanoid.Health
			local nextHp = math.min(humanoid.MaxHealth, prevHp + MATCH_CFG.POTION_HEAL_AMOUNT)
			local healAmount = math.floor((nextHp - prevHp) + 0.5)
			humanoid.Health = nextHp
			matchEvent:FireClient(player, "PotionHealed", healAmount)
		end

		if potionModel.Parent then
			potionModel:Destroy()
		end
	end)

	-- 60秒（3600F）経過で自動削除
	task.delay(MATCH_CFG.POTION_LIFETIME_FRAMES / FRAME_RATE, function()
		if not entry.collected then
			entry.collected = true
			if potionModel.Parent then
				potionModel:Destroy()
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- ボス「キング」生成（1.2倍リグ・王冠装着・HP600・全スキル使用可能）
--------------------------------------------------------------------------------

local function attachGoldenCrown(kingModel: Model)
	local head = kingModel:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	local crownModel = Instance.new("Model")
	crownModel.Name = "KingCrown"
	local headTopCF = head.CFrame * CFrame.new(0, head.Size.Y * 0.5 + 0.18, 0)
	local scale = MATCH_CFG.KING_SCALE

	local function addCrownPart(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size * scale
		p.CFrame = headTopCF * CFrame.new(relCF.Position * scale) * relCF.Rotation
		p.Color = col
		p.Material = mat
		if shape then
			p.Shape = shape
		end
		p.Anchored = false
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.Parent = crownModel

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = p
		weld.Parent = p
		return p
	end

	-- 王冠の黄金ベースリング
	addCrownPart("CrownBand", Vector3.new(0.45, 1.35, 1.35), CFrame.new(0, 0.16, 0) * CFrame.Angles(0, 0, math.rad(90)), GOLD_COLOR, Enum.Material.Metal, Enum.PartType.Cylinder)
	-- 5本の尖り装飾（正面中央を少し高く）
	for i = 0, 4 do
		local angle = (i / 5) * math.pi * 2 - math.pi * 0.5
		local r = 0.54
		local isFront = (i == 0)
		local spikeH = if isFront then 0.72 else 0.50
		local pos = Vector3.new(math.cos(angle) * r, 0.36 + spikeH * 0.5, math.sin(angle) * r)
		addCrownPart("CrownSpike_" .. i, Vector3.new(0.26, spikeH, 0.26), CFrame.new(pos), GOLD_COLOR, Enum.Material.Metal, nil)
		addCrownPart("CrownTip_" .. i, Vector3.new(0.24, 0.24, 0.24), CFrame.new(pos + Vector3.new(0, spikeH * 0.5 + 0.08, 0)), if isFront then RUBY_COLOR else GOLD_COLOR, Enum.Material.Neon, Enum.PartType.Ball)
	end
	-- 正面ルビー宝石
	addCrownPart("CrownFrontGem", Vector3.new(0.32, 0.32, 0.24), CFrame.new(0, 0.22, -0.68), RUBY_COLOR, Enum.Material.Neon, Enum.PartType.Ball)

	crownModel.Parent = kingModel
end

local function releaseKingFromRedCastle(sessionId: number)
	if sessionId ~= matchSessionId or matchPhase ~= "Active" then
		return
	end
	matchPhase = "KingReleased"
	setRedCastleGatesOpen(true, true)
	matchEvent:FireAllClients("KingReleased")
	broadcastMatchState()

	local king = activeKing
	if not king or not king.Parent then
		return
	end

	local hum = king:FindFirstChildOfClass("Humanoid")
	local root = king:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end

	-- ドア開放に合わせて封印解除 → 城門を通って堂々と広場へ進軍させてから AI 起動！
	task.spawn(function()
		task.wait(0.8)
		if sessionId ~= matchSessionId or not king.Parent or hum.Health <= 0 then
			return
		end
		king:SetAttribute("KingSealed", false)
		hum.WalkSpeed = CombatConfig.NPC_AI_SETTINGS.WALK_SPEED * 1.15
		for _, wp in KING_MARCH_WAYPOINTS do
			if sessionId ~= matchSessionId or not king.Parent or hum.Health <= 0 or matchPhase ~= "KingReleased" then
				return
			end
			-- プレイヤーが城内近くまで入っていれば即座に戦闘へ移行
			local playerClose = false
			for _, p in Players:GetPlayers() do
				local c = p.Character
				local pr = c and c:FindFirstChild("HumanoidRootPart")
				local ph = c and c:FindFirstChildOfClass("Humanoid")
				if ph and ph.Health > 0 and pr and pr:IsA("BasePart") then
					if (pr.Position - root.Position).Magnitude <= 35 then
						playerClose = true
						break
					end
				end
			end
			if playerClose then
				break
			end
			hum:MoveTo(wp)
			local startT = os.clock()
			while sessionId == matchSessionId and king.Parent and hum.Health > 0 and (os.clock() - startT) < 3.5 do
				local dist = Vector3.new(root.Position.X - wp.X, 0, root.Position.Z - wp.Z).Magnitude
				if dist <= 6.0 then
					break
				end
				task.wait(0.1)
			end
		end

		if sessionId == matchSessionId and king.Parent and hum.Health > 0 then
			king:SetAttribute("ForceActivated", true)
		end
	end)
end

local function spawnKing(template: Model, sessionId: number)
	local king = template:Clone()
	king.Name = "キング"

	-- 通常リグを 1.2 倍にスケーリング（親付け前に実施）
	king:ScaleTo(MATCH_CFG.KING_SCALE)
	applyTorsoColor(king, KING_TORSO_COLOR)
	attachGoldenCrown(king)

	king:SetAttribute("IsCombatNPC", true)
	king:SetAttribute("IsThreeLaneMapEnemy", true)
	king:SetAttribute("IsKingBoss", true)
	king:SetAttribute("KingSealed", true)
	king:SetAttribute("ForceActivated", false)
	king:SetAttribute("NpcArchetype", "Standard")
	king:SetAttribute("NpcSkill", "All")
	king:SetAttribute("CustomMaxHealth", MATCH_CFG.KING_MAX_HEALTH)

	local hum = king:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.MaxHealth = MATCH_CFG.KING_MAX_HEALTH
		hum.Health = MATCH_CFG.KING_MAX_HEALTH
		hum.BreakJointsOnDeath = false
		hum.DisplayName = "キング"

		-- 封印中は無敵維持、解放後は HP 変動を HUD へ同期
		hum.HealthChanged:Connect(function(newHp: number)
			if sessionId ~= matchSessionId then
				return
			end
			if king:GetAttribute("KingSealed") == true and newHp < hum.MaxHealth then
				hum.Health = hum.MaxHealth
				return
			end
			if matchPhase == "KingReleased" then
				matchEvent:FireAllClients("KingHpUpdate", math.max(0, math.floor(newHp + 0.5)), math.floor(hum.MaxHealth + 0.5))
			end
		end)

		hum.Died:Connect(function()
			if sessionId ~= matchSessionId or matchPhase == "Victory" or matchPhase == "Defeat" then
				return
			end
			matchPhase = "Victory"
			broadcastMatchState()
			matchEvent:FireAllClients("MatchResult", "Victory")
		end)
	end

	king:PivotTo(KING_SPAWN_CFRAME)
	king.Parent = Workspace
	activeKing = king
	table.insert(spawnedMapEnemies, king)
end

--------------------------------------------------------------------------------
-- タワー配属敵の生成・占領監視
--------------------------------------------------------------------------------

local function buildTowerSkillQueue(totalEnemyCount: number): { string }
	local queue: { string } = {}
	-- 全スキル種（6種）を必ず 1 体以上含め、余剰枠をランダム補充してからシャッフルする
	for _, skillName in ASSIGNABLE_SKILLS do
		table.insert(queue, skillName)
	end
	while #queue < totalEnemyCount do
		table.insert(queue, ASSIGNABLE_SKILLS[math.random(1, #ASSIGNABLE_SKILLS)])
	end
	for i = #queue, 2, -1 do
		local j = math.random(1, i)
		queue[i], queue[j] = queue[j], queue[i]
	end
	return queue
end

local function spawnTowerEnemies(template: Model, sessionId: number)
	local totalEnemyCount = 0
	for _, spec in TOWER_SPECS do
		totalEnemyCount += spec.enemyCount
	end
	local skillQueue = buildTowerSkillQueue(totalEnemyCount)
	local skillQueueIndex = 0

	for _, spec in TOWER_SPECS do
		towerCaptured[spec.name] = false
		towerAliveEnemies[spec.name] = spec.enemyCount
		setTowerColor(spec.name, false)

		local spawnOffsets: { Vector3 } = if spec.enemyCount == 1
			then { Vector3.new(0, 3.8, 15.0) }
			else { Vector3.new(-10.5, 3.8, 11.2), Vector3.new(10.5, 3.8, 11.2) }

		for idx = 1, spec.enemyCount do
			local enemy = template:Clone()
			enemy.Name = "敵"
			skillQueueIndex += 1
			local chosenSkill = skillQueue[skillQueueIndex] or ASSIGNABLE_SKILLS[math.random(1, #ASSIGNABLE_SKILLS)]
			local gaugeColor = CombatConfig.SKILL_GAUGE_COLORS[chosenSkill]
			if gaugeColor then
				applyTorsoColor(enemy, gaugeColor)
			end

			enemy:SetAttribute("IsCombatNPC", true)
			enemy:SetAttribute("IsThreeLaneMapEnemy", true)
			enemy:SetAttribute("IsKingBoss", false)
			enemy:SetAttribute("TowerId", spec.name)
			enemy:SetAttribute("ForceActivated", false)
			enemy:SetAttribute("NpcArchetype", "Standard")
			enemy:SetAttribute("NpcSkill", chosenSkill)
			enemy:SetAttribute("CustomMaxHealth", CombatConfig.DEFAULT_MAX_HEALTH)

			local offset = spawnOffsets[idx] or spawnOffsets[1]
			local spawnPos = Vector3.new(spec.x + offset.X, spec.baseY + offset.Y, spec.z + offset.Z)
			local lookAtPos = spawnPos + Vector3.new(0, 0, 20) -- 南（青拠点側）向き
			enemy:PivotTo(CFrame.lookAt(spawnPos, lookAtPos))

			local hum = enemy:FindFirstChildOfClass("Humanoid")
			if hum then
				hum.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
				hum.Health = CombatConfig.DEFAULT_MAX_HEALTH
				hum.BreakJointsOnDeath = false

				local diedHandled = false
				hum.Died:Connect(function()
					if diedHandled or sessionId ~= matchSessionId then
						return
					end
					diedHandled = true
					local prevAlive = towerAliveEnemies[spec.name] or 0
					local nextAlive = math.max(0, prevAlive - 1)
					towerAliveEnemies[spec.name] = nextAlive

					if nextAlive == 0 and not towerCaptured[spec.name] then
						towerCaptured[spec.name] = true
						capturedCount += 1
						setTowerColor(spec.name, true)

						-- 占拠したタワーの石畳広場正面に回復ポーションを出現させる（60秒で消滅）
						local potionPos = Vector3.new(spec.x, spec.baseY + 2.6, spec.z + 15.5)
						spawnCapturePotion(spec.name, potionPos, sessionId)

						matchEvent:FireAllClients("TowerCaptured", capturedCount, totalTowers, spec.name)
						broadcastMatchState()

						-- 全タワーが青になったら赤城の木製ドアを開きキングが出撃！
						if capturedCount >= totalTowers then
							releaseKingFromRedCastle(sessionId)
						end
					end
				end)
			end

			enemy.Parent = Workspace
			table.insert(spawnedMapEnemies, enemy)
		end
	end
end

--------------------------------------------------------------------------------
-- マッチ初期化・リセット
--------------------------------------------------------------------------------

local function clearSpawnedMapEnemies()
	for _, enemy in spawnedMapEnemies do
		if enemy and enemy.Parent then
			enemy:Destroy()
		end
	end
	table.clear(spawnedMapEnemies)
	activeKing = nil
end

local function resetThreeLaneMatch()
	matchSessionId += 1
	local currentSession = matchSessionId

	clearSpawnedMapEnemies()
	clearAllPotions()

	matchPhase = "Active"
	capturedCount = 0
	table.clear(towerCaptured)
	table.clear(towerAliveEnemies)

	-- 全タワーを赤へ戻し、赤城の木製ドアを閉じる
	for _, spec in TOWER_SPECS do
		setTowerColor(spec.name, false)
	end
	setRedCastleGatesOpen(false, false)

	local template = captureEnemyTemplate()
	if template then
		spawnTowerEnemies(template, currentSession)
		spawnKing(template, currentSession)
	end

	broadcastMatchState()
end

--------------------------------------------------------------------------------
-- プレイヤー残機（2回まで復活・3回目死亡で敗北）＆リスポーン管理
--------------------------------------------------------------------------------

local function bindPlayer(player: Player)
	playerDeaths[player] = 0
	playerInMatch[player] = false
	player:SetAttribute("InThreeLaneMatch", false)
	player:SetAttribute("SuppressAutoRespawn", false)

	player.CharacterAdded:Connect(function(character: Model)
		-- マップ戦中の復活時は青拠点広場へ自動配置する
		if playerInMatch[player] then
			task.defer(function()
				if not character.Parent or not playerInMatch[player] then
					return
				end
				local root = character:WaitForChild("HumanoidRootPart", 5)
				if root and root:IsA("BasePart") then
					local destCF = getBlueBaseDestinationCFrame()
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
					character:PivotTo(destCF)
				end
			end)
		end

		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid or not humanoid:IsA("Humanoid") then
			return
		end

		local deathHandled = false
		humanoid.Died:Connect(function()
			if deathHandled or not playerInMatch[player] then
				return
			end
			if matchPhase == "Victory" or matchPhase == "Defeat" then
				return
			end
			deathHandled = true

			local nextDeaths = (playerDeaths[player] or 0) + 1
			playerDeaths[player] = nextDeaths
			local remainingLives = math.max(0, (MATCH_CFG.MAX_PLAYER_DEATHS_ALLOWED + 1) - nextDeaths)

			if nextDeaths > MATCH_CFG.MAX_PLAYER_DEATHS_ALLOWED then
				-- 3回目の死亡 → コンピューターの勝利（自動復活を停止）
				player:SetAttribute("SuppressAutoRespawn", true)
				matchPhase = "Defeat"
				broadcastMatchState()
				matchEvent:FireAllClients("MatchResult", "Defeat")
			else
				broadcastMatchState()
				matchEvent:FireClient(player, "PlayerRespawning", remainingLives)
			end
		end)
	end)
end

for _, player in Players:GetPlayers() do
	bindPlayer(player)
end
Players.PlayerAdded:Connect(bindPlayer)
Players.PlayerRemoving:Connect(function(player: Player)
	playerDeaths[player] = nil
	playerInMatch[player] = nil
end)

-- 青拠点ポータル通過時：3レーンマップ戦へ参加（終了後なら再初期化）
playerEnteredMapEvent.Event:Connect(function(player: Player)
	if not player or not player:IsA("Player") then
		return
	end
	if matchPhase == "Victory" or matchPhase == "Defeat" then
		resetThreeLaneMatch()
	end
	playerInMatch[player] = true
	playerDeaths[player] = 0
	player:SetAttribute("InThreeLaneMatch", true)
	player:SetAttribute("SuppressAutoRespawn", false)
	syncMatchStateToPlayer(player)
end)

-- クライアントからの「もう一度挑戦（リトライ）」要求
matchEvent.OnServerEvent:Connect(function(player: Player, action: unknown)
	if action == "RequestRetry" then
		if player:GetAttribute("IsLoggedIn") ~= true then
			return
		end
		resetThreeLaneMatch()
		for _, p in Players:GetPlayers() do
			if playerInMatch[p] or p == player then
				playerInMatch[p] = true
				playerDeaths[p] = 0
				p:SetAttribute("InThreeLaneMatch", true)
				p:SetAttribute("SuppressAutoRespawn", false)
				syncMatchStateToPlayer(p)
				requestRespawnEvent:Fire(p)
			end
		end
	elseif action == "RequestSync" then
		syncMatchStateToPlayer(player)
	end
end)

-- 回復ポーションの浮遊・回転アニメーション更新
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	for i = #activePotions, 1, -1 do
		local entry = activePotions[i]
		if entry.collected or not entry.model.Parent then
			table.remove(activePotions, i)
		else
			local elapsed = now - entry.spawnedAt
			local bobY = math.sin(elapsed * 2.8) * 0.45
			local rotY = elapsed * 1.4
			entry.model:PivotTo(entry.baseCFrame * CFrame.new(0, bobY, 0) * CFrame.Angles(0, rotY, 0))
		end
	end
end)

-- 起動時に初期配置（全タワー赤・赤城ドア閉鎖・タワー敵9体＆封印キング配置）を実行
task.defer(function()
	resetThreeLaneMatch()
end)
