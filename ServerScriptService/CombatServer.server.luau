--!strict
-- 3連撃コンボ・前蹴り・盾ガードの状態管理、サーバー権威の当たり判定・ダメージ・ガードバック・ガード側有利硬直制御
-- ※ ダメージ値（30）・ガード設定・当たり判定サイズは ReplicatedStorage.CombatConfig 冒頭のテーブルで変更できます

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

local PROTECTED_TRAINING_RIG_NAME = "CombatAnimationRig"
local AUTO_GUARD_DUMMY_RECOVER_DELAY = 1.8

local function isProtectedTrainingRig(model: Model): boolean
	return model.Name == PROTECTED_TRAINING_RIG_NAME or model:GetAttribute("IsTrainingDummy") == true
end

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

local function getOrCreateCombatActionEvent(remotesFolder: Folder): RemoteEvent
	local existing = remotesFolder:FindFirstChild("CombatAction")
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end

	local remoteEvent = Instance.new("RemoteEvent")
	remoteEvent.Name = "CombatAction"
	remoteEvent.Parent = remotesFolder
	return remoteEvent
end

local remotesFolder = getOrCreateRemotesFolder()
local combatActionEvent = getOrCreateCombatActionEvent(remotesFolder)

type PlayerCombatState = {
	isGuarding: boolean,
	isSlashing: boolean,
	isKicking: boolean,
	isStunned: boolean,
	isGuardStunned: boolean,
	comboStep: number,
	attackToken: number,
	stunToken: number,
	guardStunToken: number,
	lastAttackStartTime: number,
	canChainAt: number,
	comboResetAt: number,
	finishCooldownUntil: number,
	baseWalkSpeed: number,
	baseJumpPower: number,
	baseJumpHeight: number,
}

local combatStates: { [Player]: PlayerCombatState } = {}
local npcTrackCache: { [Model]: { [string]: AnimationTrack } } = {}
local npcGuardTracks: { [Model]: AnimationTrack } = {}
local npcGuardBreakTokens: { [Model]: number } = {}

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChildOfClass("Humanoid")
end

local function updateMovementStats(player: Player)
	local state = combatStates[player]
	local humanoid = getHumanoid(player)
	if not state or not humanoid or humanoid.Health <= 0 then
		return
	end

	if state.isStunned or state.isGuardStunned or state.isSlashing or state.isKicking then
		humanoid.WalkSpeed = 0
		if CombatConfig.SLASH_LOCK_JUMP then
			humanoid.JumpPower = 0
			humanoid.JumpHeight = 0
		end
	elseif state.isGuarding then
		humanoid.WalkSpeed = state.baseWalkSpeed * CombatConfig.GUARD_SPEED_MULTIPLIER
		humanoid.JumpPower = state.baseJumpPower
		humanoid.JumpHeight = state.baseJumpHeight
	else
		humanoid.WalkSpeed = state.baseWalkSpeed
		humanoid.JumpPower = state.baseJumpPower
		humanoid.JumpHeight = state.baseJumpHeight
	end
end

local function setGuarding(player: Player, guarding: boolean)
	local state = combatStates[player]
	if not state then
		return
	end

	local character = player.Character
	local humanoid = getHumanoid(player)
	if not character or not humanoid or humanoid.Health <= 0 or state.isStunned then
		guarding = false
	end

	if state.isGuarding == guarding then
		return
	end

	state.isGuarding = guarding
	if guarding then
		state.comboStep = 0
		state.comboResetAt = 0
	end
	if character then
		character:SetAttribute("IsGuarding", guarding)
	end
	updateMovementStats(player)
end

local function playNpcHitReaction(targetModel: Model, targetHumanoid: Humanoid, reactionKey: CombatConfig.HitReactionKey)
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	local animator = targetHumanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = targetHumanoid
	end

	local cache = npcTrackCache[targetModel]
	if not cache then
		cache = {}
		npcTrackCache[targetModel] = cache
		targetModel.AncestryChanged:Connect(function(_, parent)
			if not parent then
				npcTrackCache[targetModel] = nil
			end
		end)
	end

	for _, oldTrack in cache do
		if oldTrack.IsPlaying then
			oldTrack:Stop(0.05)
		end
	end

	local track = cache[reactionKey]
	if not track then
		local anim = Instance.new("Animation")
		anim.AnimationId = reactionCfg.ANIMATION_ID
		local ok, loaded = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		anim:Destroy()
		if ok and loaded then
			loaded.Priority = Enum.AnimationPriority.Action4
			loaded.Looped = false
			cache[reactionKey] = loaded
			track = loaded
		end
	end

	if track then
		track:Play(0.05, 1, 1)
	end
end

-- AutoGuardDummy 属性を持つ NPC に ShieldGuard アニメーションを常時ループ再生させる
local function setupAutoGuardDummy(model: Model)
	if model:GetAttribute("AutoGuardDummy") ~= true then
		return
	end
	if npcGuardTracks[model] then
		return
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	-- サーバー側で物理・アニメーションを安定制御するため、未固定パーツの NetworkOwner をサーバーに固定する
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") and not desc.Anchored then
			pcall(function()
				desc:SetNetworkOwner(nil)
			end)
		end
	end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	local anim = Instance.new("Animation")
	anim.AnimationId = CombatConfig.GUARD_ANIMATION_ID
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	anim:Destroy()

	if ok and track then
		track.Priority = Enum.AnimationPriority.Action2
		track.Looped = true
		npcGuardTracks[model] = track
		model:SetAttribute("IsGuarding", true)
		track:Play(0.1)

		model.AncestryChanged:Connect(function(_, parent)
			if not parent then
				npcGuardTracks[model] = nil
				npcGuardBreakTokens[model] = nil
			end
		end)
	end
end

-- ガード崩しされた AutoGuardDummy のガードを一時解除し、一定時間後に自動で盾を構え直す
local function temporarilyBreakAutoGuardDummy(model: Model)
	if model:GetAttribute("AutoGuardDummy") ~= true then
		return
	end

	local token = (npcGuardBreakTokens[model] or 0) + 1
	npcGuardBreakTokens[model] = token
	model:SetAttribute("IsGuarding", false)

	local guardTrack = npcGuardTracks[model]
	if guardTrack and guardTrack.IsPlaying then
		guardTrack:Stop(0.08)
	end

	task.delay(AUTO_GUARD_DUMMY_RECOVER_DELAY, function()
		if npcGuardBreakTokens[model] ~= token or not model.Parent then
			return
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			return
		end
		model:SetAttribute("IsGuarding", true)
		local latestTrack = npcGuardTracks[model]
		if latestTrack and not latestTrack.IsPlaying then
			latestTrack:Play(0.15)
		end
	end)
end

-- NPC（サーバー所有オブジェクト）向けの水平押し戻し
local npcKnockbackTokens: { [BasePart]: number } = {}

local function applyServerKnockback(targetRoot: BasePart, directionXZ: Vector3, speed: number, duration: number)
	if targetRoot.Anchored or speed <= 0 or duration <= 0 then
		return
	end

	local flat = Vector3.new(directionXZ.X, 0, directionXZ.Z)
	if flat.Magnitude <= 1e-4 then
		return
	end
	flat = flat.Unit

	local token = (npcKnockbackTokens[targetRoot] or 0) + 1
	npcKnockbackTokens[targetRoot] = token

	local oldVel = targetRoot:FindFirstChild("HitKnockbackVelocity")
	if oldVel then
		oldVel:Destroy()
	end
	local oldAtt = targetRoot:FindFirstChild("HitKnockbackAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end

	local att = Instance.new("Attachment")
	att.Name = "HitKnockbackAttachment"
	att.Parent = targetRoot

	local v = flat * speed
	local lv = Instance.new("LinearVelocity")
	lv.Name = "HitKnockbackVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.new(v.X, v.Z)
	lv.Parent = targetRoot

	-- スリープ中の NPC アセンブリを即座に起こし、初動フレームから遅延なく押し戻す
	local curVel = targetRoot.AssemblyLinearVelocity
	targetRoot.AssemblyLinearVelocity = Vector3.new(v.X, curVel.Y, v.Z)

	task.delay(duration, function()
		if lv.Parent then
			lv:Destroy()
		end
		if att.Parent then
			att:Destroy()
		end
		if npcKnockbackTokens[targetRoot] == token then
			npcKnockbackTokens[targetRoot] = nil
			if targetRoot.Parent then
				local endVel = targetRoot.AssemblyLinearVelocity
				targetRoot.AssemblyLinearVelocity = Vector3.new(0, endVel.Y, 0)
			end
		end
	end)
end

local function spawnDebugHitboxVisual(boxCF: CFrame, boxSize: Vector3)
	if not CombatConfig.SHOW_HITBOX_DEBUG then
		return
	end
	local p = Instance.new("Part")
	p.Name = "DebugHitbox"
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Transparency = 0.72
	p.Color = Color3.fromRGB(255, 64, 64)
	p.Material = Enum.Material.Neon
	p.Size = boxSize
	p.CFrame = boxCF
	p.Parent = workspace
	Debris:AddItem(p, 0.12)
end

-- プレイヤーへ硬直＋やられ/弾かれモーション＋クライアント側ノックバックを適用する
local function applyStunToPlayer(
	player: Player,
	character: Model,
	reactionKey: CombatConfig.HitReactionKey,
	stunDuration: number,
	pushDir: Vector3,
	pushSpeed: number,
	pushDuration: number,
	eventName: string
)
	local state = combatStates[player]
	if not state then
		return
	end

	state.stunToken += 1
	local myStunToken = state.stunToken
	state.attackToken += 1 -- 実行中の攻撃・判定・連撃を即座に中断
	state.isSlashing = false
	state.isKicking = false
	state.isGuarding = false
	state.isGuardStunned = false
	state.isStunned = true
	state.comboStep = 0
	state.comboResetAt = 0

	character:SetAttribute("IsGuarding", false)
	character:SetAttribute("IsSlashing", false)
	character:SetAttribute("IsKicking", false)
	character:SetAttribute("IsGuardStunned", false)
	character:SetAttribute("IsStunned", true)
	character:SetAttribute("ComboStep", 0)
	updateMovementStats(player)

	combatActionEvent:FireClient(player, eventName, reactionKey, stunDuration, pushDir, pushSpeed, pushDuration)

	task.delay(stunDuration, function()
		local latest = combatStates[player]
		if latest and latest.stunToken == myStunToken then
			latest.isStunned = false
			if character.Parent then
				character:SetAttribute("IsStunned", false)
			end
			updateMovementStats(player)
		end
	end)
end

local function applyHitToTarget(
	attackerPlayer: Player,
	attackerChar: Model,
	targetModel: Model,
	targetHumanoid: Humanoid,
	hitCfg: CombatConfig.AttackHitboxConfig
)
	if targetHumanoid.Health <= 0 then
		return
	end

	local guardCfg = CombatConfig.GUARD_SETTINGS
	local attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
	local targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	local pushDir = Vector3.new(0, 0, -1)
	if attackerRoot and attackerRoot:IsA("BasePart") and targetRoot and targetRoot:IsA("BasePart") then
		local diff = targetRoot.Position - attackerRoot.Position
		local flat = Vector3.new(diff.X, 0, diff.Z)
		if flat.Magnitude > 1e-4 then
			pushDir = flat.Unit
		end
	end

	-- 盾ガード判定（ターゲットがガード中かつ正面方向からの攻撃）
	local isGuarding = targetModel:GetAttribute("IsGuarding") == true
	local blocked = false
	local guardBroken = false
	if isGuarding and targetRoot and targetRoot:IsA("BasePart") then
		local targetLook = Vector3.new(targetRoot.CFrame.LookVector.X, 0, targetRoot.CFrame.LookVector.Z)
		local toAttacker = -pushDir
		if targetLook.Magnitude > 1e-4 and targetLook.Unit:Dot(toAttacker) >= guardCfg.GUARD_ANGLE_DOT then
			if hitCfg.GUARD_BREAK then
				guardBroken = true
			else
				blocked = true
			end
		end
	end

	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)

	-- =========================================================================
	-- 剣撃を盾でガードした場合：ダメージ軽減（デフォルト0）、ガード側へ微量ガードバック＆短い硬直、
	-- 攻撃側へ長い弾かれ硬直（＝ガード側が明確に有利！）
	-- =========================================================================
	if blocked then
		local chipDamage = math.floor(hitCfg.DAMAGE * guardCfg.BLOCK_DAMAGE_MULTIPLIER + 0.5)
		if chipDamage > 0 then
			if isProtectedTrainingRig(targetModel) then
				if targetHumanoid.Health - chipDamage <= 1 then
					targetHumanoid.Health = targetHumanoid.MaxHealth
				else
					targetHumanoid:TakeDamage(chipDamage)
				end
			else
				targetHumanoid:TakeDamage(chipDamage)
			end
		end

		-- 1. ガード側へ微量のガードバックと短いガード硬直を適用
		if targetPlayer then
			local targetState = combatStates[targetPlayer]
			if targetState then
				targetState.guardStunToken += 1
				local myGuardToken = targetState.guardStunToken
				targetState.isGuardStunned = true
				targetModel:SetAttribute("IsGuardStunned", true)
				updateMovementStats(targetPlayer)

				combatActionEvent:FireClient(
					targetPlayer,
					"GuardBlocked",
					guardCfg.DEFENDER_GUARD_STUN,
					pushDir,
					guardCfg.GUARD_PUSHBACK_SPEED,
					guardCfg.GUARD_PUSHBACK_DURATION
				)

				task.delay(guardCfg.DEFENDER_GUARD_STUN, function()
					local latest = combatStates[targetPlayer]
					if latest and latest.guardStunToken == myGuardToken then
						latest.isGuardStunned = false
						if targetModel.Parent then
							targetModel:SetAttribute("IsGuardStunned", false)
						end
						updateMovementStats(targetPlayer)
					end
				end)
			end
		elseif targetRoot and targetRoot:IsA("BasePart") then
			applyServerKnockback(targetRoot, pushDir, guardCfg.GUARD_PUSHBACK_SPEED, guardCfg.GUARD_PUSHBACK_DURATION)
		end

		-- 2. 攻撃側を弾き、長い弾かれ硬直を適用（攻撃中断＋ガード側有利フレーム発生！）
		applyStunToPlayer(
			attackerPlayer,
			attackerChar,
			guardCfg.ATTACKER_RECOIL_REACTION,
			guardCfg.ATTACKER_RECOIL_STUN,
			-pushDir,
			guardCfg.ATTACKER_RECOIL_PUSHBACK_SPEED,
			guardCfg.ATTACKER_RECOIL_PUSHBACK_DURATION,
			"AttackRecoil"
		)

		combatActionEvent:FireAllClients("HitEffect", targetModel, chipDamage, "Small", "Blocked")
		combatActionEvent:FireAllClients("HitEffect", attackerChar, 0, guardCfg.ATTACKER_RECOIL_REACTION, "Recoil")
		return
	end

	-- =========================================================================
	-- 通常ヒット / ガード崩し（前蹴り）ヒット
	-- =========================================================================
	local finalDamage = hitCfg.DAMAGE
	local reactionKey: CombatConfig.HitReactionKey = if guardBroken then "Large" else hitCfg.REACTION
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)

	if isProtectedTrainingRig(targetModel) then
		if finalDamage > 0 then
			if targetHumanoid.Health - finalDamage <= 1 then
				targetHumanoid.Health = targetHumanoid.MaxHealth
			else
				targetHumanoid:TakeDamage(finalDamage)
			end
		end
	else
		if finalDamage > 0 then
			targetHumanoid:TakeDamage(finalDamage)
		end
	end

	if targetPlayer then
		applyStunToPlayer(
			targetPlayer,
			targetModel,
			reactionKey,
			reactionCfg.STUN_DURATION,
			pushDir,
			reactionCfg.KNOCKBACK_SPEED,
			reactionCfg.KNOCKBACK_DURATION,
			"HitReact"
		)
	else
		if guardBroken then
			temporarilyBreakAutoGuardDummy(targetModel)
		end
		if targetRoot and targetRoot:IsA("BasePart") then
			applyServerKnockback(targetRoot, pushDir, reactionCfg.KNOCKBACK_SPEED, reactionCfg.KNOCKBACK_DURATION)
		end
		playNpcHitReaction(targetModel, targetHumanoid, reactionKey)
	end

	local hitKind = if guardBroken then "GuardBreak" else "Hit"
	combatActionEvent:FireAllClients("HitEffect", targetModel, finalDamage, reactionKey, hitKind)
end

local function startActiveHitbox(attackerPlayer: Player, attackerChar: Model, hitKey: string, attackToken: number)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	local conn: RBXScriptConnection? = nil
	conn = RunService.Heartbeat:Connect(function()
		local state = combatStates[attackerPlayer]
		if not state or state.attackToken ~= attackToken or not attackerChar.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end

		local attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		local attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			if conn then
				conn:Disconnect()
			end
			return
		end

		local elapsed = os.clock() - startTime
		if elapsed > hitCfg.ACTIVE_END then
			if conn then
				conn:Disconnect()
			end
			return
		end
		if elapsed < hitCfg.ACTIVE_START then
			return
		end

		local boxCF = attackerRoot.CFrame * hitCfg.HITBOX_OFFSET
		if not debugShown then
			debugShown = true
			spawnDebugHitboxVisual(boxCF, hitCfg.HITBOX_SIZE)
		end

		local parts = workspace:GetPartBoundsInBox(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end

			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				hitTargets[model] = true
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg)
				-- 攻撃が弾かれて中断されたら即座に判定ループを終える
				local latest = combatStates[attackerPlayer]
				if not latest or latest.attackToken ~= attackToken then
					if conn then
						conn:Disconnect()
					end
					return
				end
			end
		end
	end)
end

local function setupPlayer(player: Player)
	combatStates[player] = {
		isGuarding = false,
		isSlashing = false,
		isKicking = false,
		isStunned = false,
		isGuardStunned = false,
		comboStep = 0,
		attackToken = 0,
		stunToken = 0,
		guardStunToken = 0,
		lastAttackStartTime = 0,
		canChainAt = 0,
		comboResetAt = 0,
		finishCooldownUntil = 0,
		baseWalkSpeed = CombatConfig.DEFAULT_WALK_SPEED,
		baseJumpPower = 50,
		baseJumpHeight = 7.2,
	}

	player.CharacterAdded:Connect(function(character: Model)
		local state = combatStates[player]
		if state then
			state.isGuarding = false
			state.isSlashing = false
			state.isKicking = false
			state.isStunned = false
			state.isGuardStunned = false
			state.comboStep = 0
			state.attackToken += 1
			state.stunToken += 1
			state.guardStunToken += 1
			state.lastAttackStartTime = 0
			state.canChainAt = 0
			state.comboResetAt = 0
			state.finishCooldownUntil = 0
		end
		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsStunned", false)
		character:SetAttribute("IsGuardStunned", false)
		character:SetAttribute("ComboStep", 0)

		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			if state then
				state.baseWalkSpeed = CombatConfig.DEFAULT_WALK_SPEED
				state.baseJumpPower = humanoid.JumpPower
				state.baseJumpHeight = humanoid.JumpHeight
			end
			updateMovementStats(player)

			humanoid.Died:Connect(function()
				if state then
					state.isSlashing = false
					state.isKicking = false
					state.isStunned = false
					state.isGuardStunned = false
					state.comboStep = 0
					state.attackToken += 1
					state.stunToken += 1
					state.guardStunToken += 1
				end
				setGuarding(player, false)
			end)
		end
	end)
end

for _, player in Players:GetPlayers() do
	setupPlayer(player)
end

Players.PlayerAdded:Connect(setupPlayer)

Players.PlayerRemoving:Connect(function(player: Player)
	combatStates[player] = nil
end)

-- Workspace に配置された AutoGuardDummy（ガード状態ダミー）を自動初期化する
for _, child in workspace:GetChildren() do
	if child:IsA("Model") then
		setupAutoGuardDummy(child)
	end
end
workspace.ChildAdded:Connect(function(child: Instance)
	if child:IsA("Model") then
		task.defer(setupAutoGuardDummy, child)
	end
end)

combatActionEvent.OnServerEvent:Connect(function(player: Player, action: unknown, requestedStep: unknown)
	if typeof(action) ~= "string" then
		return
	end
	if player:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	local state = combatStates[player]
	local character = player.Character
	local humanoid = getHumanoid(player)
	if not state or not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	if state.isStunned then
		return
	end

	local now = os.clock()
	local latencyMargin = 0.05

	if action == "Slash" then
		if state.isGuarding or state.isKicking or state.isGuardStunned then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end

		local nextStep = 1
		if state.comboStep > 0 and state.comboStep < CombatConfig.MAX_COMBO_STEP and now <= state.comboResetAt + latencyMargin then
			nextStep = state.comboStep + 1
		end
		if typeof(requestedStep) == "number" and requestedStep == nextStep then
			nextStep = requestedStep
		end

		local attackConfig = CombatConfig.getAttackConfig(nextStep)
		local moveLockDuration = CombatConfig.getMoveLockDuration(nextStep)

		state.attackToken += 1
		local currentToken = state.attackToken
		state.comboStep = nextStep
		state.isSlashing = true
		state.isKicking = false
		state.lastAttackStartTime = now
		state.canChainAt = now + attackConfig.CANCEL_TIME
		state.comboResetAt = now + moveLockDuration + CombatConfig.COMBO_RESET_WINDOW

		if nextStep >= CombatConfig.MAX_COMBO_STEP then
			state.finishCooldownUntil = now + moveLockDuration + CombatConfig.COMBO_FINISH_COOLDOWN
		else
			state.finishCooldownUntil = 0
		end

		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("ComboStep", nextStep)
		updateMovementStats(player)

		startActiveHitbox(player, character, attackConfig.HIT_KEY, currentToken)

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "Slash", player, nextStep)
			end
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				if nextStep >= CombatConfig.MAX_COMBO_STEP then
					currentState.comboStep = 0
				end
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					if nextStep >= CombatConfig.MAX_COMBO_STEP then
						character:SetAttribute("ComboStep", 0)
					end
				end
				updateMovementStats(player)
			end
		end)
	elseif action == "Kick" then
		if state.isKicking or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end

		local kickCfg = CombatConfig.KICK_ATTACK
		local moveLockDuration = CombatConfig.getKickMoveLockDuration()

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isGuarding = false
		state.isSlashing = false
		state.isKicking = true
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + kickCfg.COOLDOWN

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsKicking", true)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, kickCfg.HIT_KEY, currentToken)

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isKicking = false
				if character.Parent then
					character:SetAttribute("IsKicking", false)
				end
				updateMovementStats(player)
			end
		end)
	elseif action == "GuardStart" then
		setGuarding(player, true)
	elseif action == "GuardEnd" then
		setGuarding(player, false)
	end
end)
