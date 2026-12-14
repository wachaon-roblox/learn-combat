--!strict
-- プレイヤーのログイン要求を受けて、自身のアバターでゲームへスポーンさせるサーバー処理

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- ログイン前は自動でキャラクターをスポーンさせない
Players.CharacterAutoLoads = false
-- 練習用のため死亡後2秒（CombatConfig.RESPAWN_DELAY）で復活させる
Players.RespawnTime = CombatConfig.RESPAWN_DELAY

local function getOrCreateRemotesFolder(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing and existing:IsA("Folder") then
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = ReplicatedStorage
	return folder
end

local function getOrCreateRequestLoginEvent(remotesFolder: Folder): RemoteEvent
	local existing = remotesFolder:FindFirstChild("RequestLogin")
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end

	local remoteEvent = Instance.new("RemoteEvent")
	remoteEvent.Name = "RequestLogin"
	remoteEvent.Parent = remotesFolder
	return remoteEvent
end

local remotesFolder = getOrCreateRemotesFolder()
local requestLoginEvent = getOrCreateRequestLoginEvent(remotesFolder)

type PlayerLoginState = {
	loggedIn: boolean,
	spawning: boolean,
	cachedDescription: HumanoidDescription?,
}

local playerStates: { [Player]: PlayerLoginState } = {}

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

		-- ログイン後の死亡時に自動リスポーンさせる（CharacterAutoLoads = false のためサーバー側で管理）
		humanoid.Died:Connect(function()
			local latestState = playerStates[player]
			if not latestState or not latestState.loggedIn then
				return
			end

			task.delay(Players.RespawnTime, function()
				local stateAfterDelay = playerStates[player]
				if stateAfterDelay and stateAfterDelay.loggedIn and player.Parent then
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

requestLoginEvent.OnServerEvent:Connect(function(player: Player)
	local state = playerStates[player]
	if not state then
		setupPlayer(player)
		state = playerStates[player]
	end
	if not state or state.loggedIn or state.spawning then
		return
	end

	state.loggedIn = true
	player:SetAttribute("IsLoggedIn", true)
	spawnWithOwnAvatar(player)
end)
