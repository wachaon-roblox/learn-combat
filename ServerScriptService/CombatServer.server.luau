--!strict
-- 3連撃コンボ・前蹴り・盾ガードの状態管理、サーバー権威の当たり判定・ダメージ・ガードバック・ガード側有利硬直制御
-- ※ ダメージ値（30）・ガード設定・当たり判定サイズは ReplicatedStorage.CombatConfig 冒頭のテーブルで変更できます

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))
local CombatNpcAI = require(script.Parent:WaitForChild("CombatNpcAI"))

local PROTECTED_TRAINING_RIG_NAME = "アニメーション再生"
local AUTO_GUARD_DUMMY_RECOVER_DELAY = 3.0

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
	holdingGuard: boolean,
	isSlashing: boolean,
	isKicking: boolean,
	isDodging: boolean,
	isStunned: boolean,
	isGuardStunned: boolean,
	comboStep: number,
	attackToken: number,
	stunToken: number,
	guardStunToken: number,
	dodgeToken: number,
	lastAttackStartTime: number,
	slashWindowEndAt: number,
	invincibleUntil: number,
	dodgeCooldownUntil: number,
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

type TrainingRigTemplate = {
	template: Model,
	spawnCFrame: CFrame,
}
local trainingRigTemplates: { [string]: TrainingRigTemplate } = {}
local trainingRigRespawnBound: { [Model]: boolean } = {}
local rigSpawnCFrames: { [Model]: CFrame } = {}
local npcDamageDealtToPlayers: { [Model]: number } = {}
local combatNpcTotalSlots = 0
local extraCombatNpcCount = 0
local lastHitDirection: { [Model]: Vector3 } = {}
local ragdolledModels: { [Model]: boolean } = {}

local function computeExtraNpcSpawnCFrame(baseCFrame: CFrame, extraIndex: number): CFrame
	local spacing = CombatConfig.NPC_AI_SETTINGS.EXTRA_NPC_SPAWN_SPACING
	local row = math.floor((extraIndex - 1) / 2)
	local side = if (extraIndex % 2 == 1) then 1 else -1
	local lateralOffset = side * spacing * ((row % 2) + 1)
	local backOffset = math.floor(row / 2) * spacing
	return baseCFrame + baseCFrame.RightVector * lateralOffset - baseCFrame.LookVector * backOffset
end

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

	if state.isStunned or state.isGuardStunned or state.isSlashing or state.isKicking or state.isDodging then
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
		-- 1撃目・2撃目直後のコンボ受付中（右クリック＋左クリックで MmaKick / SpinKick に派生する猶予中）は comboStep を保持する
		if not ((state.comboStep == 1 or state.comboStep == 2) and os.clock() <= state.comboResetAt) then
			state.comboStep = 0
			state.comboResetAt = 0
		end
	else
		state.comboStep = 0
		state.comboResetAt = 0
	end
	if character then
		character:SetAttribute("IsGuarding", guarding)
	end
	updateMovementStats(player)
end

-- 対象キャラクターが「剣撃モーション開始〜攻撃判定終了（ACTIVE_END）」ウィンドウ内にいるか判定する
local function isTargetInSlashWindow(targetModel: Model): boolean
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if targetPlayer then
		local state = combatStates[targetPlayer]
		if state and state.isSlashing and os.clock() <= state.slashWindowEndAt then
			return true
		end
		return false
	end
	return CombatNpcAI.isInSlashWindow(targetModel)
end

-- 硬直時間（通常 or カウンター延長）に合わせて喰らいモーションの再生速度を算出する
local function computeHitReactPlaybackSpeed(reactionKey: CombatConfig.HitReactionKey, appliedStunDuration: number): number
	if reactionKey == "FaceCrumple" then
		return 1
	end
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	return math.clamp(reactionCfg.DURATION / math.max(appliedStunDuration, 0.1), 0.50, 1.25)
end

local function playNpcHitReaction(
	targetModel: Model,
	targetHumanoid: Humanoid,
	reactionKey: CombatConfig.HitReactionKey,
	appliedStunDuration: number?
)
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
		local playSpeed = if appliedStunDuration
			then computeHitReactPlaybackSpeed(reactionKey, appliedStunDuration)
			else 1
		track:Play(0.05, 1, playSpeed)
		track:AdjustSpeed(playSpeed)
	end
end

-- R6 キャラクターをバラバラにせず、とどめ方向へ自然に倒れるラグドールへ切り替える
local RAGDOLL_JOINT_LIMITS: { [string]: { upper: number, twistMin: number, twistMax: number } } = {
	["Neck"] = { upper = 45, twistMin = -45, twistMax = 45 },
	["Left Shoulder"] = { upper = 85, twistMin = -50, twistMax = 50 },
	["Right Shoulder"] = { upper = 85, twistMin = -50, twistMax = 50 },
	["Left Hip"] = { upper = 75, twistMin = -35, twistMax = 35 },
	["Right Hip"] = { upper = 75, twistMin = -35, twistMax = 35 },
}

local function applyRagdollDeath(model: Model, isNpc: boolean)
	if ragdolledModels[model] or not model.Parent then
		return
	end
	ragdolledModels[model] = true
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			ragdolledModels[model] = nil
			lastHitDirection[model] = nil
		end
	end)

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local rootPart = model:FindFirstChild("HumanoidRootPart")
	local torso = model:FindFirstChild("Torso")

	-- 再生中のアニメーションをすべて停止し、ラグドール物理へ移行する
	if humanoid then
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in animator:GetPlayingAnimationTracks() do
				track:Stop(0)
			end
		end
		humanoid.AutoRotate = false
		humanoid.PlatformStand = true
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	end

	-- 残存するノックバック制御を解除し、HumanoidRootPart の RootJoint を切り離して直立固定を解除する
	if rootPart and rootPart:IsA("BasePart") then
		local oldVel = rootPart:FindFirstChild("HitKnockbackVelocity")
		if oldVel then
			oldVel:Destroy()
		end
		local oldAtt = rootPart:FindFirstChild("HitKnockbackAttachment")
		if oldAtt then
			oldAtt:Destroy()
		end
		local rootJoint = rootPart:FindFirstChild("RootJoint")
		if rootJoint and rootJoint:IsA("Motor6D") then
			rootJoint.Enabled = false
		end
		rootPart.Anchored = true
		rootPart.CanCollide = false
		rootPart.Massless = true
	end

	-- 胴体・頭・手足の固定を解除して床と衝突するよう設定（HumanoidRootPart・武器は非衝突）
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") and desc ~= rootPart then
			desc.Anchored = false
			if desc.Name == "MedievalSword" or desc.Name == "MedievalShield" then
				desc.CanCollide = false
			else
				desc.CanCollide = true
			end
			if isNpc then
				pcall(function()
					desc:SetNetworkOwner(nil)
				end)
			end
		end
	end

	-- R6 の各関節（首・肩・股関節）を BallSocketConstraint に置換して倒れるようにする
	for _, desc in model:GetDescendants() do
		if desc:IsA("Motor6D") then
			local limits = RAGDOLL_JOINT_LIMITS[desc.Name]
			if limits and desc.Part0 and desc.Part1 then
				local att0 = Instance.new("Attachment")
				att0.Name = "RagdollAtt0_" .. desc.Name
				att0.CFrame = desc.C0
				att0.Parent = desc.Part0

				local att1 = Instance.new("Attachment")
				att1.Name = "RagdollAtt1_" .. desc.Name
				att1.CFrame = desc.C1
				att1.Parent = desc.Part1

				local socket = Instance.new("BallSocketConstraint")
				socket.Name = "RagdollSocket_" .. desc.Name
				socket.Attachment0 = att0
				socket.Attachment1 = att1
				socket.LimitsEnabled = true
				socket.UpperAngle = limits.upper
				socket.TwistLimitsEnabled = true
				socket.TwistLowerAngle = limits.twistMin
				socket.TwistUpperAngle = limits.twistMax
				socket.Parent = desc.Part0

				local noCollide = Instance.new("NoCollisionConstraint")
				noCollide.Name = "RagdollNoCollide_" .. desc.Name
				noCollide.Part0 = desc.Part0
				noCollide.Part1 = desc.Part1
				noCollide.Parent = desc.Part0

				desc.Enabled = false
			end
		end
	end

	-- 直立のまま静止しないよう、物理ステップ確定後の次フレームで上半身を後方へ・脚を前方へ払い確実に転倒させる
	local bodyPart: BasePart? = if torso and torso:IsA("BasePart")
		then torso
		elseif rootPart and rootPart:IsA("BasePart") then rootPart
		else nil
	if bodyPart then
		local dir = lastHitDirection[model]
		if not dir or dir.Magnitude <= 1e-4 then
			local back = -bodyPart.CFrame.LookVector
			local flat = Vector3.new(back.X, 0, back.Z)
			dir = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, 1)
		end
		local pitchAxis = Vector3.new(0, 1, 0):Cross(dir)
		local headPart = model:FindFirstChild("Head")
		local leftLeg = model:FindFirstChild("Left Leg")
		local rightLeg = model:FindFirstChild("Right Leg")

		local function applyToppleImpulse()
			if not model.Parent or not bodyPart.Parent then
				return
			end
			bodyPart.AssemblyLinearVelocity = dir * 12 + Vector3.new(0, 2, 0)
			bodyPart.AssemblyAngularVelocity = pitchAxis * 7.5
			if headPart and headPart:IsA("BasePart") then
				headPart.AssemblyLinearVelocity = dir * 16 + Vector3.new(0, 1, 0)
			end
			if leftLeg and leftLeg:IsA("BasePart") then
				leftLeg.AssemblyLinearVelocity = -dir * 7
			end
			if rightLeg and rightLeg:IsA("BasePart") then
				rightLeg.AssemblyLinearVelocity = -dir * 7
			end
		end

		applyToppleImpulse()
		task.defer(function()
			RunService.Heartbeat:Wait()
			applyToppleImpulse()
		end)
	end
end

-- 練習用ダミー（CombatAnimationRig / IsTrainingDummy=true）が体力0で死亡したあと、RESPAWN_DELAY秒後に元位置へ復活させる
local function setupTrainingRigRespawn(model: Model)
	if not isProtectedTrainingRig(model) or trainingRigRespawnBound[model] then
		return
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local isCombatNpc = model:GetAttribute("IsCombatNPC") == true
	humanoid.BreakJointsOnDeath = false
	if not isCombatNpc then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
	end
	humanoid.AutoRotate = false

	-- 実行時（テストプレイ中）は練習用ダミーもヒットバックが効くようアンカーを解除し、サーバー所有に固定する
	-- （Edit モード上の CombatAnimationRig は固定のまま保持されるためアニメーション編集には影響しません）
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			pcall(function()
				desc:SetNetworkOwner(nil)
			end)
		end
	end

	-- 初回のみ原型テンプレートと初期位置を保存する
	local rigName = model.Name
	if not trainingRigTemplates[rigName] then
		local prevArchivable = model.Archivable
		model.Archivable = true
		local clone = model:Clone()
		model.Archivable = prevArchivable
		if clone then
			local animSaves = clone:FindFirstChild("AnimSaves")
			if animSaves then
				animSaves:Destroy()
			end
			local cloneHum = clone:FindFirstChildOfClass("Humanoid")
			if cloneHum then
				cloneHum.Health = cloneHum.MaxHealth
				cloneHum.BreakJointsOnDeath = false
			end
			trainingRigTemplates[rigName] = {
				template = clone,
				spawnCFrame = model:GetPivot(),
			}
		end
	end

	trainingRigRespawnBound[model] = true
	if not rigSpawnCFrames[model] then
		rigSpawnCFrames[model] = model:GetPivot()
	end
	if isCombatNpc then
		npcDamageDealtToPlayers[model] = 0
		if model:GetAttribute("IsTrackedCombatNpcSlot") ~= true then
			model:SetAttribute("IsTrackedCombatNpcSlot", true)
			combatNpcTotalSlots += 1
		end
	end
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			trainingRigRespawnBound[model] = nil
			rigSpawnCFrames[model] = nil
			npcDamageDealtToPlayers[model] = nil
		end
	end)

	local respawnScheduled = false
	humanoid.Died:Connect(function()
		if respawnScheduled then
			return
		end
		respawnScheduled = true

		-- 死亡中はガード状態・自動ガード復帰タイマーを停止し、ラグドールで倒れるようにする
		npcGuardBreakTokens[model] = (npcGuardBreakTokens[model] or 0) + 1
		model:SetAttribute("IsGuarding", false)
		local guardTrack = npcGuardTracks[model]
		if guardTrack and guardTrack.IsPlaying then
			guardTrack:Stop(0.05)
		end
		applyRagdollDeath(model, true)

		local entry = trainingRigTemplates[rigName]
		if not entry then
			return
		end

		local mySpawnCFrame = rigSpawnCFrames[model] or entry.spawnCFrame
		local dealtDamage = npcDamageDealtToPlayers[model] or 0
		local maxNpcCount = CombatConfig.NPC_AI_SETTINGS.MAX_NPC_COUNT
		local extraSpawnIndex: number? = nil
		if isCombatNpc and dealtDamage <= 0 and combatNpcTotalSlots < maxNpcCount then
			combatNpcTotalSlots += 1
			extraCombatNpcCount += 1
			extraSpawnIndex = extraCombatNpcCount
		end

		task.delay(CombatConfig.RESPAWN_DELAY, function()
			if model.Parent then
				model:Destroy()
			end
			local fresh = entry.template:Clone()
			local freshHum = fresh:FindFirstChildOfClass("Humanoid")
			if freshHum then
				freshHum.Health = freshHum.MaxHealth
				freshHum.BreakJointsOnDeath = false
			end
			if isCombatNpc then
				fresh:SetAttribute("IsTrackedCombatNpcSlot", true)
			end
			rigSpawnCFrames[fresh] = mySpawnCFrame
			fresh:PivotTo(mySpawnCFrame)
			fresh.Parent = workspace

			-- プレイヤーに1ダメージも与えずに倒された場合は戦闘 NPC をさらに1体増やす
			if extraSpawnIndex then
				local extraNpc = entry.template:Clone()
				local extraHum = extraNpc:FindFirstChildOfClass("Humanoid")
				if extraHum then
					extraHum.Health = extraHum.MaxHealth
					extraHum.BreakJointsOnDeath = false
				end
				extraNpc:SetAttribute("IsTrackedCombatNpcSlot", true)
				local extraCFrame = computeExtraNpcSpawnCFrame(entry.spawnCFrame, extraSpawnIndex)
				rigSpawnCFrames[extraNpc] = extraCFrame
				extraNpc:PivotTo(extraCFrame)
				extraNpc.Parent = workspace
			end
		end)
	end)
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
	state.slashWindowEndAt = 0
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
			-- 右クリックを押し続けたまま硬直が解けた場合、遅延ゼロで即座に盾ガードへ復帰（2発目通常被弾→3発目ガードに対応）
			if latest.holdingGuard and not latest.isSlashing and not latest.isKicking then
				setGuarding(player, true)
			else
				updateMovementStats(player)
			end
		end
	end)
end

local function isTargetInvincible(targetModel: Model): boolean
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if targetPlayer then
		local targetState = combatStates[targetPlayer]
		if targetState and os.clock() < targetState.invincibleUntil then
			return true
		end
	end
	return targetModel:GetAttribute("IsInvincible") == true
end

local function applyHitToTarget(
	attackerPlayer: Player?,
	attackerChar: Model,
	targetModel: Model,
	targetHumanoid: Humanoid,
	hitCfg: CombatConfig.AttackHitboxConfig,
	hitKey: string
)
	if targetHumanoid.Health <= 0 then
		return
	end

	local attackKind = if hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick" then "Kick" else "Slash"

	-- ドッジ開始からの無敵時間（0.5秒）中は剣撃・蹴りすべてを無効化する
	if isTargetInvincible(targetModel) then
		combatActionEvent:FireAllClients("HitEffect", targetModel, 0, "Small", "Dodged", attackKind)
		return
	end

	local guardCfg = CombatConfig.GUARD_SETTINGS
	local attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
	local targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	local pushDir = Vector3.new(0, 0, -1)
	local hitPushDir = Vector3.new(0, 0, -1)
	if attackerRoot and attackerRoot:IsA("BasePart") and targetRoot and targetRoot:IsA("BasePart") then
		local diff = targetRoot.Position - attackerRoot.Position
		local flat = Vector3.new(diff.X, 0, diff.Z)
		if flat.Magnitude > 1e-4 then
			pushDir = flat.Unit
		end

		-- ヒットバックは攻撃側の正面方向へ揃えることで、斜めに当たっても連撃の延長線上に運べるようにする
		local attackerLook = Vector3.new(attackerRoot.CFrame.LookVector.X, 0, attackerRoot.CFrame.LookVector.Z)
		if attackerLook.Magnitude > 1e-4 then
			hitPushDir = attackerLook.Unit
		else
			hitPushDir = pushDir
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
			targetHumanoid:TakeDamage(chipDamage)
			if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
				npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + chipDamage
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
			CombatNpcAI.onGuardBlocked(targetModel, guardCfg.DEFENDER_GUARD_STUN)
		end

		-- 2. 攻撃側を弾き、長い弾かれ硬直を適用（攻撃中断＋ガード側有利フレーム発生！）
		if attackerPlayer then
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
		else
			CombatNpcAI.onStunned(attackerChar, guardCfg.ATTACKER_RECOIL_STUN)
			if attackerRoot and attackerRoot:IsA("BasePart") then
				applyServerKnockback(
					attackerRoot,
					-pushDir,
					guardCfg.ATTACKER_RECOIL_PUSHBACK_SPEED,
					guardCfg.ATTACKER_RECOIL_PUSHBACK_DURATION
				)
			end
			local attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
			if attackerHum and attackerHum.Health > 0 then
				playNpcHitReaction(attackerChar, attackerHum, guardCfg.ATTACKER_RECOIL_REACTION)
			end
		end

		combatActionEvent:FireAllClients("HitEffect", targetModel, chipDamage, "Small", "Blocked", attackKind)
		combatActionEvent:FireAllClients("HitEffect", attackerChar, 0, guardCfg.ATTACKER_RECOIL_REACTION, "Recoil", attackKind)
		return
	end

	-- =========================================================================
	-- 通常ヒット / カウンターヒット / ガード崩し（蹴り）ヒット
	-- =========================================================================
	local isCounterHit = (attackKind == "Slash") and isTargetInSlashWindow(targetModel)
	local finalDamage = hitCfg.DAMAGE
	local reactionKey: CombatConfig.HitReactionKey = if hitCfg.REACTION == "FaceCrumple"
		then "FaceCrumple"
		elseif guardBroken then "Large"
		else hitCfg.REACTION
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	local appliedStunDuration = if isCounterHit
		then reactionCfg.COUNTER_STUN_DURATION
		else reactionCfg.STUN_DURATION

	if finalDamage > 0 then
		lastHitDirection[targetModel] = hitPushDir
		targetHumanoid:TakeDamage(finalDamage)
		if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
			npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + finalDamage
		end
	end

	local targetAlive = targetHumanoid.Health > 0
	if targetPlayer then
		if targetAlive then
			applyStunToPlayer(
				targetPlayer,
				targetModel,
				reactionKey,
				appliedStunDuration,
				hitPushDir,
				reactionCfg.KNOCKBACK_SPEED,
				reactionCfg.KNOCKBACK_DURATION,
				"HitReact"
			)
			-- NPC の攻撃ヒットを NPC AI 側へ通知する（蹴り→3連撃追撃、剣撃→ヒット確認分岐）
			if not attackerPlayer then
				if attackKind == "Kick" then
					CombatNpcAI.onNpcKickLanded(attackerChar)
				elseif attackKind == "Slash" then
					CombatNpcAI.onNpcSlashLanded(attackerChar, hitKey)
				end
			end
		end
	else
		-- プレイヤーが敵 NPC に攻撃をヒットさせた瞬間、待機中の敵 AI を起動する
		if attackerPlayer and targetModel:GetAttribute("IsCombatNPC") == true then
			CombatNpcAI.notifyPlayerHitNpc(targetModel)
		end
		if targetAlive then
			CombatNpcAI.onStunned(targetModel, appliedStunDuration, hitKey)
			if guardBroken then
				temporarilyBreakAutoGuardDummy(targetModel)
			end
			if targetRoot and targetRoot:IsA("BasePart") then
				applyServerKnockback(targetRoot, hitPushDir, reactionCfg.KNOCKBACK_SPEED, reactionCfg.KNOCKBACK_DURATION)
			end
			playNpcHitReaction(targetModel, targetHumanoid, reactionKey, appliedStunDuration)
		end
	end

	local hitKind = if guardBroken then "GuardBreak" elseif isCounterHit then "CounterHit" else "Hit"
	combatActionEvent:FireAllClients("HitEffect", targetModel, finalDamage, reactionKey, hitKind, attackKind)
end

local function startActiveHitbox(attackerPlayer: Player, attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local isKickAttack = (hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick")
	local scale = if timeScale and timeScale > 0 then timeScale else 1
	local activeStart = hitCfg.ACTIVE_START / scale
	local activeEnd = hitCfg.ACTIVE_END / scale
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
		if elapsed > activeEnd then
			if conn then
				conn:Disconnect()
			end
			return
		end
		if elapsed < activeStart then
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
				-- 蹴りは相手の剣撃モーション開始〜攻撃判定終了まではヒットしない（一方的に剣撃に負ける）
				if isKickAttack and isTargetInSlashWindow(model) then
					continue
				end
				hitTargets[model] = true
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, hitKey)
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

-- 戦闘 NPC の剣撃・蹴り用サーバー権威当たり判定（プレイヤーに対して判定）
local function startNpcActiveHitbox(attackerChar: Model, hitKey: string, attackToken: number)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local isKickAttack = (hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick")
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	local conn: RBXScriptConnection? = nil
	conn = RunService.Heartbeat:Connect(function()
		if CombatNpcAI.getAttackToken(attackerChar) ~= attackToken or not attackerChar.Parent then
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

			-- 他の練習用ダミーではなくプレイヤーキャラクターを攻撃対象にする
			if not Players:GetPlayerFromCharacter(model) then
				continue
			end

			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				-- NPC の蹴りもプレイヤーの剣撃ウィンドウ中はヒットしない（一方的に剣撃に負ける）
				if isKickAttack and isTargetInSlashWindow(model) then
					continue
				end
				hitTargets[model] = true
				applyHitToTarget(nil, attackerChar, model, targetHum, hitCfg, hitKey)
				if CombatNpcAI.getAttackToken(attackerChar) ~= attackToken then
					if conn then
						conn:Disconnect()
					end
					return
				end
			end
		end
	end)
end

CombatNpcAI.init({
	startNpcHitbox = startNpcActiveHitbox,
	broadcastNpcSlash = function(npcModel: Model, step: number)
		combatActionEvent:FireAllClients("NpcSlash", npcModel, step)
	end,
})

local function setupPlayer(player: Player)
	combatStates[player] = {
		isGuarding = false,
		holdingGuard = false,
		isSlashing = false,
		isKicking = false,
		isDodging = false,
		isStunned = false,
		isGuardStunned = false,
		comboStep = 0,
		attackToken = 0,
		stunToken = 0,
		guardStunToken = 0,
		dodgeToken = 0,
		lastAttackStartTime = 0,
		slashWindowEndAt = 0,
		invincibleUntil = 0,
		dodgeCooldownUntil = 0,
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
			state.holdingGuard = false
			state.isSlashing = false
			state.isKicking = false
			state.isDodging = false
			state.isStunned = false
			state.isGuardStunned = false
			state.comboStep = 0
			state.attackToken += 1
			state.stunToken += 1
			state.guardStunToken += 1
			state.dodgeToken += 1
			state.lastAttackStartTime = 0
			state.slashWindowEndAt = 0
			state.invincibleUntil = 0
			state.dodgeCooldownUntil = 0
			state.canChainAt = 0
			state.comboResetAt = 0
			state.finishCooldownUntil = 0
		end
		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsStunned", false)
		character:SetAttribute("IsGuardStunned", false)
		character:SetAttribute("ComboStep", 0)

		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.BreakJointsOnDeath = false
			if state then
				state.baseWalkSpeed = CombatConfig.DEFAULT_WALK_SPEED
				state.baseJumpPower = humanoid.JumpPower
				state.baseJumpHeight = humanoid.JumpHeight
			end
			updateMovementStats(player)

			humanoid.Died:Connect(function()
				if state then
					state.holdingGuard = false
					state.isSlashing = false
					state.isKicking = false
					state.isDodging = false
					state.isStunned = false
					state.isGuardStunned = false
					state.slashWindowEndAt = 0
					state.invincibleUntil = 0
					state.dodgeCooldownUntil = 0
					state.comboStep = 0
					state.attackToken += 1
					state.stunToken += 1
					state.guardStunToken += 1
					state.dodgeToken += 1
				end
				character:SetAttribute("IsDodging", false)
				character:SetAttribute("IsInvincible", false)
				setGuarding(player, false)
				applyRagdollDeath(character, false)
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

-- Workspace に配置された練習用リグ（死亡後2秒復活）、AutoGuardDummy、戦闘 NPC を自動初期化する
for _, child in workspace:GetChildren() do
	if child:IsA("Model") then
		setupTrainingRigRespawn(child)
		setupAutoGuardDummy(child)
		CombatNpcAI.register(child)
	end
end
workspace.ChildAdded:Connect(function(child: Instance)
	if child:IsA("Model") then
		task.defer(function()
			setupTrainingRigRespawn(child)
			setupAutoGuardDummy(child)
			CombatNpcAI.register(child)
		end)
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
	if action == "GuardStart" then
		state.holdingGuard = true
		if not state.isStunned and not state.isDodging then
			setGuarding(player, true)
		end
		return
	elseif action == "GuardEnd" then
		state.holdingGuard = false
		setGuarding(player, false)
		return
	end
	if state.isStunned then
		return
	end

	local now = os.clock()
	local latencyMargin = 0.05

	if action == "Dodge" then
		if state.isDodging or state.isSlashing or state.isKicking or state.isGuardStunned then
			return
		end
		if now + latencyMargin < state.dodgeCooldownUntil then
			return
		end

		local dodgeCfg = CombatConfig.DODGE_SETTINGS
		local dodgeDuration = CombatConfig.getDodgeDuration()
		state.dodgeToken += 1
		local myDodgeToken = state.dodgeToken
		state.isGuarding = false
		state.isDodging = true
		state.invincibleUntil = now + dodgeCfg.INVINCIBLE_DURATION
		state.dodgeCooldownUntil = now + dodgeCfg.COOLDOWN
		state.comboStep = 0
		state.comboResetAt = 0

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsDodging", true)
		character:SetAttribute("IsInvincible", true)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		task.delay(dodgeDuration, function()
			local latest = combatStates[player]
			if latest and latest.dodgeToken == myDodgeToken then
				latest.isDodging = false
				if character.Parent then
					character:SetAttribute("IsDodging", false)
				end
				if latest.holdingGuard and not latest.isStunned and not latest.isSlashing and not latest.isKicking then
					setGuarding(player, true)
				else
					updateMovementStats(player)
				end
			end
		end)

		task.delay(dodgeCfg.INVINCIBLE_DURATION, function()
			local latest = combatStates[player]
			if latest and latest.dodgeToken == myDodgeToken then
				if character.Parent then
					character:SetAttribute("IsInvincible", false)
				end
			end
		end)
		return
	end

	if action == "Slash" then
		if state.isGuarding or state.isKicking or state.isDodging or state.isGuardStunned then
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
		local hitConfig = CombatConfig.getHitboxConfig(attackConfig.HIT_KEY)
		local moveLockDuration = CombatConfig.getMoveLockDuration(nextStep)

		state.attackToken += 1
		local currentToken = state.attackToken
		state.comboStep = nextStep
		state.isSlashing = true
		state.isKicking = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitConfig.ACTIVE_END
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
				currentState.slashWindowEndAt = 0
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
		if state.isKicking or state.isDodging or state.isGuardStunned then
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
		state.slashWindowEndAt = 0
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
		CombatNpcAI.onPlayerKickStarted(character)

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
	elseif action == "MmaKick" then
		-- 1撃目のあとに右クリック押下中＋左クリックで派生する2発目フィニッシュ（2連撃で終了）
		if state.isKicking or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.comboStep ~= 1 or now > state.comboResetAt + 0.12 then
			return
		end

		local mmaCfg = CombatConfig.MMA_KICK_ATTACK
		local moveLockDuration = CombatConfig.getMmaKickMoveLockDuration()

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isGuarding = false
		state.isSlashing = false
		state.isKicking = true
		state.slashWindowEndAt = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + mmaCfg.COOLDOWN

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsKicking", true)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, mmaCfg.HIT_KEY, currentToken, mmaCfg.PLAYBACK_SPEED)
		CombatNpcAI.onPlayerKickStarted(character)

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
	elseif action == "SpinKick" then
		-- 剣2連撃のあとに右クリック押下中＋左クリックで派生する3発目フィニッシュ（飛び回し蹴り・3連撃で終了）
		if state.isKicking or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.comboStep ~= 2 or now > state.comboResetAt + 0.12 then
			return
		end

		local spinCfg = CombatConfig.SPIN_KICK_ATTACK
		local moveLockDuration = CombatConfig.getSpinKickMoveLockDuration()

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isGuarding = false
		state.isSlashing = false
		state.isKicking = true
		state.slashWindowEndAt = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + spinCfg.COOLDOWN

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsKicking", true)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, spinCfg.HIT_KEY, currentToken, spinCfg.PLAYBACK_SPEED)
		CombatNpcAI.onPlayerKickStarted(character)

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
	end
end)
