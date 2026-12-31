--!strict
-- プレイヤーのログイン要求を受けて、自身のアバターでゲームへスポーンさせるサーバー処理

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local requestRespawnEvent = ServerStorage:FindFirstChild("RequestPlayerRespawn") :: BindableEvent
if not requestRespawnEvent or not requestRespawnEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "RequestPlayerRespawn"
	bindable.Parent = ServerStorage
	requestRespawnEvent = bindable
end

local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes") :: Folder
if not remotesFolder or not remotesFolder:IsA("Folder") then
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = ReplicatedStorage
	remotesFolder = folder
end

local requestLoginEvent = remotesFolder:FindFirstChild("RequestLogin") :: RemoteEvent
if not requestLoginEvent or not requestLoginEvent:IsA("RemoteEvent") then
	local remoteEvent = Instance.new("RemoteEvent")
	remoteEvent.Name = "RequestLogin"
	remoteEvent.Parent = remotesFolder
	requestLoginEvent = remoteEvent
end

-- 型定義
type PlayerLoginState = {
	loggedIn: boolean,
	spawning: boolean,
	cachedDescription: HumanoidDescription?,
}

-- ファイル内の変数
local playerStates: { [Player]: PlayerLoginState } = {}
local SELECTABLE_SKILLS: { string } = {
	"SlashSkill",
	"Tackle",
	"BodySlam",
	"Blow",
	"Smite",
	"Ichimonji",
	"Stab",
}

local function resolveLoginSkills(rawSelectedSkills: any): (string, string)
	local chosen: { string } = {}
	local used: { [string]: boolean } = {}

	if typeof(rawSelectedSkills) == "table" then
		for _, skillName in rawSelectedSkills do
			if typeof(skillName) == "string" and table.find(SELECTABLE_SKILLS, skillName) ~= nil and not used[skillName] then
				table.insert(chosen, skillName)
				used[skillName] = true
				if #chosen >= 2 then
					break
				end
			end
		end
	end

	-- 不足分は未選択スキルからランダムで補完する
	if #chosen < 2 then
		local remaining: { string } = {}
		for _, skillName in SELECTABLE_SKILLS do
			if not used[skillName] then
				table.insert(remaining, skillName)
			end
		end
		for i = #remaining, 2, -1 do
			local j = math.random(1, i)
			remaining[i], remaining[j] = remaining[j], remaining[i]
		end
		local idx = 1
		while #chosen < 2 and idx <= #remaining do
			table.insert(chosen, remaining[idx])
			idx += 1
		end
	end

	return chosen[1], chosen[2]
end

-- ログイン前は自動でキャラクターをスポーンさせない
Players.CharacterAutoLoads = false
-- 練習用のため死亡後2秒（CombatConfig.RESPAWN_DELAY）で復活させる
Players.RespawnTime = CombatConfig.RESPAWN_DELAY

local function getOwnAvatarDescription(player: Player, state: PlayerLoginState): HumanoidDescription?
	if state.cachedDescription then
		return state.cachedDescription
	end

	if player.UserId <= 0 then
		return nil
	end

	local ok, result = pcall(function()
		return Players:GetHumanoidDescriptionFromUserIdAsync(player.UserId)
	end)

	if ok and typeof(result) == "Instance" and result:IsA("HumanoidDescription") then
		state.cachedDescription = result
		return result
	end

	warn(
		string.format(
			"[LoginSpawnServer] Failed to fetch HumanoidDescription for %s (%d): %s",
			player.Name,
			player.UserId,
			tostring(result)
		)
	)
	return nil
end

local function spawnWithOwnAvatar(player: Player)
	local state = playerStates[player]
	if not state or state.spawning or not player.Parent then
		return
	end

	state.spawning = true

	local description = getOwnAvatarDescription(player, state)
	if not player.Parent then
		state.spawning = false
		return
	end

	local spawned = false
	if description then
		local ok, err = pcall(function()
			player:LoadCharacterWithHumanoidDescriptionAsync(description)
		end)
		if ok then
			spawned = true
		else
			warn(
				string.format(
					"[LoginSpawnServer] LoadCharacterWithHumanoidDescriptionAsync failed for %s: %s",
					player.Name,
					tostring(err)
				)
			)
		end
	end

	if not spawned and player.Parent then
		local ok, err = pcall(function()
			player:LoadCharacterAsync()
		end)
		if not ok then
			warn(string.format("[LoginSpawnServer] LoadCharacterAsync failed for %s: %s", player.Name, tostring(err)))
		end
	end

	state.spawning = false
end

local function clearPreLoginCharacter(player: Player, character: Model?)
	if not character then
		return
	end
	if player.Character == character then
		player.Character = nil
	end
	task.defer(function()
		if character.Parent then
			character:Destroy()
		end
	end)
end

local function setupPlayer(player: Player)
	if playerStates[player] then
		return
	end

	local state: PlayerLoginState = {
		loggedIn = false,
		spawning = false,
		cachedDescription = nil,
	}
	playerStates[player] = state
	player:SetAttribute("IsLoggedIn", false)

	-- 起動直後の競合でログイン前にキャラクターが生成されていた場合は破棄する
	if player.Character then
		clearPreLoginCharacter(player, player.Character)
	end

	player.CharacterAdded:Connect(function(character: Model)
		local currentState = playerStates[player]
		if not currentState or not currentState.loggedIn then
			clearPreLoginCharacter(player, character)
			return
		end

		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid or not humanoid:IsA("Humanoid") then
			return
		end

		humanoid.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
		humanoid.Health = CombatConfig.DEFAULT_MAX_HEALTH

		-- ログイン後の死亡時に自動リスポーンさせる（CharacterAutoLoads = false のためサーバー側で管理）
		humanoid.Died:Connect(function()
			local latestState = playerStates[player]
			if not latestState or not latestState.loggedIn then
				return
			end

			task.delay(Players.RespawnTime, function()
				local stateAfterDelay = playerStates[player]
				if stateAfterDelay and stateAfterDelay.loggedIn and player.Parent then
					if player:GetAttribute("SuppressAutoRespawn") == true then
						return
					end
					spawnWithOwnAvatar(player)
				end
			end)
		end)
	end)
end

for _, player in Players:GetPlayers() do
	setupPlayer(player)
end

Players.PlayerAdded:Connect(setupPlayer)

Players.PlayerRemoving:Connect(function(player: Player)
	playerStates[player] = nil
end)

requestLoginEvent.OnServerEvent:Connect(function(player: Player, selectedSkills: any)
	local state = playerStates[player]
	if not state then
		setupPlayer(player)
		state = playerStates[player]
	end
	if not state or state.loggedIn or state.spawning then
		return
	end

	local skillE, skillR = resolveLoginSkills(selectedSkills)
	player:SetAttribute("EquippedSkillE", skillE)
	player:SetAttribute("EquippedSkillR", skillR)

	state.loggedIn = true
	player:SetAttribute("IsLoggedIn", true)
	spawnWithOwnAvatar(player)
end)

requestRespawnEvent.Event:Connect(function(player: Player)
	local state = playerStates[player]
	if not state or not state.loggedIn or not player.Parent then
		return
	end
	player:SetAttribute("SuppressAutoRespawn", false)
	spawnWithOwnAvatar(player)
end)
