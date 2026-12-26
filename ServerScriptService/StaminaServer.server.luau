--!strict
--[[
	StaminaServer.server.luau

	【機能概要】
	- プレイヤーのステータス管理（スタミナ、バーンアウト等）
	- 通常移動速度の初期値を CombatConfig.DEFAULT_WALK_SPEED (12.8) に設定
	- プレイヤー参加時およびリスポーン時に MaxStamina(100), Stamina(100), burnout(100), IsBurnout(false) を初期化
	- スタミナ消費イベント (ReplicatedStorage.Remotes.DashStaminaEvent) の処理
	- スタミナ回復設定:
	  - スタミナ消費後、回復し始めるまでの待機時間: 5.0 秒
	  - スタミナ回復速度: 毎秒 7.5
	- バーンアウト (Burnout) 設定:
	  - スタミナが 0 になるとバーンアウト突入 (burnout が 0 にリセット)
	  - バーンアウトから復帰するまでのトータル時間: 25.0 秒 (毎秒 4.0 ずつ回復)
	  - burnout が 100 に達するまでスタミナは 0 のまま維持
	  - burnout が 100 に到達した時点で通常状態に復帰し、スタミナを即時 100 (全快) にする
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local StarterPlayer = game:GetService("StarterPlayer")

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

local dashEvent = remotesFolder:FindFirstChild("DashStaminaEvent") :: RemoteEvent
if not dashEvent or not dashEvent:IsA("RemoteEvent") then
	local remoteEvent = Instance.new("RemoteEvent")
	remoteEvent.Name = "DashStaminaEvent"
	remoteEvent.Parent = remotesFolder
	dashEvent = remoteEvent
end

local staminaModifyEvent = ServerStorage:FindFirstChild("CombatStaminaModify") :: BindableEvent
if not staminaModifyEvent or not staminaModifyEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "CombatStaminaModify"
	bindable.Parent = ServerStorage
	staminaModifyEvent = bindable
end

-- 定数
local STAMINA_CFG = CombatConfig.STAMINA_SETTINGS

-- 型定義
type PlayerStaminaState = {
	LastConsumeTime: number,
	IsBurnout: boolean,
	Burnout: number, -- 0〜100 (100で全快・解除)
}

-- ファイル内の変数
local playerStates: { [Player]: PlayerStaminaState } = {}

-- 通常の移動速度を camera 基準（12.8 = デフォルト16の80%）に設定
StarterPlayer.CharacterWalkSpeed = CombatConfig.DEFAULT_WALK_SPEED

--------------------------------------------------------------------------------
-- プレイヤー参加・退出ハンドリング
--------------------------------------------------------------------------------
local function initPlayerAttributes(player: Player)
	player:SetAttribute("MaxStamina", STAMINA_CFG.MAX_STAMINA)
	player:SetAttribute("Stamina", STAMINA_CFG.INITIAL_STAMINA)
	player:SetAttribute("burnout", 100)
	player:SetAttribute("Burnout", 100)
	player:SetAttribute("IsBurnout", false)
end

local function resetPlayerStamina(player: Player)
	initPlayerAttributes(player)
	local state = playerStates[player]
	if state then
		state.LastConsumeTime = 0
		state.IsBurnout = false
		state.Burnout = 100
	end
end

local function onPlayerAdded(player: Player)
	if playerStates[player] then
		return
	end

	playerStates[player] = {
		LastConsumeTime = 0,
		IsBurnout = false,
		Burnout = 100,
	}

	initPlayerAttributes(player)

	-- リスポーン時のステータス初期化
	player.CharacterAdded:Connect(function(character: Model)
		resetPlayerStamina(player)
		local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.WalkSpeed = CombatConfig.DEFAULT_WALK_SPEED
		end
	end)
end

local function onPlayerRemoving(player: Player)
	playerStates[player] = nil
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

--------------------------------------------------------------------------------
-- クライアントからのスタミナ消費イベント処理
--------------------------------------------------------------------------------
dashEvent.OnServerEvent:Connect(function(player: Player, requestedStamina: any)
	if player:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	local state = playerStates[player]
	if not state then
		return
	end

	-- バーンアウト中はスタミナを消費する行動は不可
	if state.IsBurnout then
		return
	end

	if typeof(requestedStamina) == "number" then
		local clamped = math.floor(math.clamp(requestedStamina, 0, STAMINA_CFG.MAX_STAMINA))
		state.LastConsumeTime = os.clock()

		if clamped <= 0 then
			-- スタミナが0になったためバーンアウト突入
			state.IsBurnout = true
			state.Burnout = 0
			player:SetAttribute("Stamina", 0)
			player:SetAttribute("burnout", 0)
			player:SetAttribute("Burnout", 0)
			player:SetAttribute("IsBurnout", true)
		else
			player:SetAttribute("Stamina", clamped)
		end
	end
end)

--------------------------------------------------------------------------------
-- サーバー内（CombatServer 等）からの攻撃ヒット回復・被弾減少処理
--------------------------------------------------------------------------------
staminaModifyEvent.Event:Connect(function(player: Player, delta: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if player:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	-- ポーション等による即時全回復（バーンアウトも即時解除）
	if delta == "FullRecover" then
		resetPlayerStamina(player)
		return
	end

	if typeof(delta) ~= "number" or delta == 0 then
		return
	end

	local state = playerStates[player]
	if not state or state.IsBurnout then
		-- バーンアウト中は攻撃ヒットによる回復も無効、被弾減少も既に 0 のため処理不要
		return
	end

	local currentAttr = player:GetAttribute("Stamina")
	local currentStamina = if typeof(currentAttr) == "number" then currentAttr else STAMINA_CFG.INITIAL_STAMINA
	if delta > 0 then
		local nextVal = math.min(STAMINA_CFG.MAX_STAMINA, currentStamina + delta)
		player:SetAttribute("Stamina", nextVal)
	else
		local nextVal = math.max(0, currentStamina + delta)
		state.LastConsumeTime = os.clock()
		if nextVal <= 0 then
			state.IsBurnout = true
			state.Burnout = 0
			player:SetAttribute("Stamina", 0)
			player:SetAttribute("burnout", 0)
			player:SetAttribute("Burnout", 0)
			player:SetAttribute("IsBurnout", true)
		else
			player:SetAttribute("Stamina", nextVal)
		end
	end
end)

--------------------------------------------------------------------------------
-- 自動回復ループ (Heartbeat)
--------------------------------------------------------------------------------
if STAMINA_CFG.REGEN_ENABLED then
	-- 25秒で0から100まで回復する速度 (毎秒 4.0)
	local burnoutRate = 100 / math.max(0.1, STAMINA_CFG.BURNOUT_TOTAL_RECOVERY_TIME - STAMINA_CFG.BURNOUT_START_DELAY)

	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for player, state in pairs(playerStates) do
			if player:GetAttribute("IsLoggedIn") ~= true then
				continue
			end

			if state.IsBurnout then
				-- 【バーンアウト中】
				if (now - state.LastConsumeTime) >= STAMINA_CFG.BURNOUT_START_DELAY then
					state.Burnout = math.min(100, state.Burnout + (burnoutRate * dt))

					if state.Burnout >= 100 then
						state.IsBurnout = false
						state.Burnout = 100
						player:SetAttribute("burnout", 100)
						player:SetAttribute("Burnout", 100)
						player:SetAttribute("IsBurnout", false)
						player:SetAttribute("Stamina", STAMINA_CFG.MAX_STAMINA) -- 回復完了で即時全快
						state.LastConsumeTime = now
					else
						player:SetAttribute("burnout", state.Burnout)
						player:SetAttribute("Burnout", state.Burnout)
						player:SetAttribute("Stamina", 0)
					end
				end
			else
				-- 【通常時】
				-- スタミナ消費後 5秒 待機してから回復開始
				if (now - state.LastConsumeTime) >= STAMINA_CFG.REGEN_DELAY_AFTER_CONSUME then
					local currentStamina = player:GetAttribute("Stamina")
					if typeof(currentStamina) == "number" and currentStamina < STAMINA_CFG.MAX_STAMINA then
						local heal = STAMINA_CFG.REGEN_RATE_PER_SECOND * dt
						local nextVal = math.min(STAMINA_CFG.MAX_STAMINA, currentStamina + heal)
						player:SetAttribute("Stamina", nextVal)
					end
				end
			end
		end
	end)
end
