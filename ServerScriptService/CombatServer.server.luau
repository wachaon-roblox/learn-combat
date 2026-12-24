--!strict
-- 3連撃コンボ・前蹴り/回転蹴り/飛び回し蹴り・盾ガード・ドッジ無敵・スプリントの状態管理、
-- サーバー権威の当たり判定・カウンターヒット・ガード有利硬直・死亡ラグドール＆2秒復活・無傷撃破時NPC増員制御
-- ※ ダメージ値（1撃目10・2撃目20・3撃目50・蹴り10）・ガード設定・当たり判定サイズは ReplicatedStorage.CombatConfig 冒頭のテーブルで変更できます

-- サービスの取得
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))
local CombatNpcAI = require(script.Parent:WaitForChild("CombatNpcAI"))

-- 親オブジェクト経由の取得
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes") :: Folder
if not remotesFolder or not remotesFolder:IsA("Folder") then
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = ReplicatedStorage
	remotesFolder = folder
end

local combatActionEvent = remotesFolder:FindFirstChild("CombatAction") :: RemoteEvent
if not combatActionEvent or not combatActionEvent:IsA("RemoteEvent") then
	local remoteEvent = Instance.new("RemoteEvent")
	remoteEvent.Name = "CombatAction"
	remoteEvent.Parent = remotesFolder
	combatActionEvent = remoteEvent
end

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local BREAK_SHOT_HEARTBREAK_GRACE_FRAMES = 6 -- [F]（ひるみ後半〜終了直後の通信遅延猶予）
local SKILL_CANCEL_ELIGIBLE_HIT_KEYS: { [string]: boolean } = {
	Slash1 = true,
	Slash2 = true,
	Slash3 = true,
	DashThrust = true,
	DashSweep = true,
	DashUppercut = true,
	JumpSlash = true,
}
local PROTECTED_TRAINING_RIG_NAME = "アニメーション再生"
local AUTO_GUARD_DUMMY_TURN_RANGE = 45
local AUTO_GUARD_DUMMY_TURN_RESPONSIVENESS = 16
local AUTO_GUARD_DUMMY_MAX_ANGULAR_VEL = 14
local HIT_GUARD_DUMMY_DURATION = 120 -- [F]（喰らいガード NPC の被弾後ガード維持時間：2 秒）
local PURPLE_RANGED_TORSO_COLOR = Color3.fromRGB(138, 43, 226) -- 増員時に 1/5 で出現する遠距離型「敵」の紫 Torso 色
local RAGDOLL_JOINT_LIMITS: { [string]: { upper: number, twistMin: number, twistMax: number } } = {
	["Neck"] = { upper = 45, twistMin = -45, twistMax = 45 },
	["Left Shoulder"] = { upper = 85, twistMin = -50, twistMax = 50 },
	["Right Shoulder"] = { upper = 85, twistMin = -50, twistMax = 50 },
	["Left Hip"] = { upper = 75, twistMin = -35, twistMax = 35 },
	["Right Hip"] = { upper = 75, twistMin = -35, twistMax = 35 },
}

-- 型定義
type PlayerCombatState = {
	isGuarding: boolean,
	holdingGuard: boolean,
	isGunShieldStance: boolean,
	isRangedMode: boolean,
	isSniperAiming: boolean,
	isSlashing: boolean,
	isJumpSlashing: boolean,
	isBreakShotting: boolean,
	isSlashSkilling: boolean,
	jumpSlashLanded: boolean,
	jumpSlashLandedAt: number,
	isKicking: boolean,
	isParrying: boolean,
	isDodging: boolean,
	isSprinting: boolean,
	isStunned: boolean,
	isRecoilStunned: boolean,
	isGuardStunned: boolean,
	comboStep: number,
	attackToken: number,
	stunToken: number,
	guardStunToken: number,
	dodgeToken: number,
	lastAttackStartTime: number,
	slashWindowEndAt: number,
	slashDodgeCancelStartAt: number,
	slashDodgeCancelUntil: number,
	parryWindowUntil: number,
	justGuardForceSlashUntil: number,
	dodgeEndAt: number,
	invincibleUntil: number,
	dodgeCooldownUntil: number,
	canChainAt: number,
	comboResetAt: number,
	finishCooldownUntil: number,
	currentAttackEndAt: number,
	slashSkillCooldownUntil: number,
	skillCancelStartAt: number,
	skillCancelUntil: number,
	ammo: number,
	lastShotTime: number,
	rangedIdleTime: number,
	ammoRegenAccum: number,
	isAmmoRegening: boolean,
	baseWalkSpeed: number,
	baseJumpPower: number,
	baseJumpHeight: number,
}

type ServerBullet = {
	attackerPlayer: Player?,
	attackerChar: Model,
	position: Vector3,
	velocity: Vector3,
	distanceTraveled: number,
	maxRange: number,
	raycastParams: RaycastParams,
}

type TrainingRigTemplate = {
	template: Model,
	spawnCFrame: CFrame,
}

type AutoGuardDummyState = {
	model: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	guardTrack: AnimationTrack,
	alignAttachment: Attachment,
	alignOrientation: AlignOrientation,
	isHitGuardMode: boolean,
	pendingHitGuard: boolean,
	guardEndTime: number,
	stunEndTime: number,
	guardStunEndTime: number,
	heartbeatConn: RBXScriptConnection?,
}

-- ファイル内の変数
local combatStates: { [Player]: PlayerCombatState } = {}
local npcTrackCache: { [Model]: { [string]: AnimationTrack } } = {}
local autoGuardDummies: { [Model]: AutoGuardDummyState } = {}
local trainingRigTemplates: { [string]: TrainingRigTemplate } = {}
local trainingRigRespawnBound: { [Model]: boolean } = {}
local rigSpawnCFrames: { [Model]: CFrame } = {}
local npcDamageDealtToPlayers: { [Model]: number } = {}
local combatNpcTotalSlots = 0
local extraCombatNpcCount = 0
local lastHitDirection: { [Model]: Vector3 } = {}
local ragdolledModels: { [Model]: boolean } = {}
local npcKnockbackTokens: { [BasePart]: number } = {}
local npcJustRecoilTokens: { [Model]: number } = {}
local heartbreakTokens: { [Model]: number } = {}
local heartbreakEndedAt: { [Model]: number } = {}
local knockdownInvincibleUntil: { [Model]: number } = {}
local knockdownInvincibleTokens: { [Model]: number } = {}
local playerBackFollowupTokens: { [Player]: number } = {}
local activeServerBullets: { ServerBullet } = {}
local startActiveHitbox: (attackerPlayer: Player, attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?) -> ()

local function isProtectedTrainingRig(model: Model): boolean
	return model.Name == PROTECTED_TRAINING_RIG_NAME or model:GetAttribute("IsTrainingDummy") == true
end

-- 「敵」が 2 体以上いる状態で復活する毎に 1/5 の確率で出現する遠距離型「敵」（紫 Torso）の見た目と属性を適用する
local function applyPurpleRangedVariant(npcModel: Model)
	local bodyColors = npcModel:FindFirstChildOfClass("BodyColors")
	npcModel:SetAttribute("NpcArchetype", "RangedPurple")
	if bodyColors then
		bodyColors.TorsoColor3 = PURPLE_RANGED_TORSO_COLOR
	end
	for _, partName in { "Torso", "UpperTorso", "LowerTorso" } do
		local torsoPart = npcModel:FindFirstChild(partName)
		if torsoPart and torsoPart:IsA("BasePart") then
			torsoPart.Color = PURPLE_RANGED_TORSO_COLOR
		end
	end
end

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

	if state.isStunned or state.isGuardStunned or state.isSlashing or state.isKicking or state.isParrying or state.isDodging then
		humanoid.WalkSpeed = 0
		if CombatConfig.SLASH_LOCK_JUMP then
			humanoid.JumpPower = 0
			humanoid.JumpHeight = 0
		end
	elseif state.isGuarding or state.isSniperAiming then
		humanoid.WalkSpeed = state.baseWalkSpeed * CombatConfig.GUARD_SPEED_MULTIPLIER
		humanoid.JumpPower = state.baseJumpPower
		humanoid.JumpHeight = state.baseJumpHeight
	elseif state.isSprinting then
		humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
		humanoid.JumpPower = state.baseJumpPower
		humanoid.JumpHeight = state.baseJumpHeight
	else
		humanoid.WalkSpeed = state.baseWalkSpeed
		humanoid.JumpPower = state.baseJumpPower
		humanoid.JumpHeight = state.baseJumpHeight
	end
end

local function canEnterGuard(state: PlayerCombatState): boolean
	return not state.isStunned
		and not state.isGuardStunned
		and not state.isSlashing
		and not state.isJumpSlashing
		and not state.isKicking
		and not state.isParrying
		and not state.isDodging
end

local function setGuarding(player: Player, guarding: boolean)
	local state = combatStates[player]
	if not state then
		return
	end

	local character = player.Character
	local humanoid = getHumanoid(player)
	if not character or not humanoid or humanoid.Health <= 0 or (guarding and not canEnterGuard(state)) then
		guarding = false
	end

	if state.isGuarding == guarding then
		return
	end

	state.isGuarding = guarding
	if guarding then
		state.isSprinting = false
		if character then
			character:SetAttribute("IsSprinting", false)
		end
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
		character:SetAttribute("GuardStartedAt", if guarding then os.clock() else 0)
	end
	updateMovementStats(player)
end

-- いずれかの硬直が解除された際、ガード入力が継続中なら遅延ゼロで即座にガードへ移行する
local function tryResumeHeldGuard(player: Player)
	local state = combatStates[player]
	if not state then
		return
	end
	if state.holdingGuard and canEnterGuard(state) then
		setGuarding(player, true)
	else
		updateMovementStats(player)
	end
end

-- ガンシールド構え中（腰撃ち／狙撃モード）は右手の剣を一時的に非表示にし、解除時に元の透明度へ戻す
local function setCharacterSwordVisible(character: Model, visible: boolean)
	local sword = character:FindFirstChild("EquippedMedievalSword")
	local parts: { BasePart } = {}

	if not sword then
		return
	end

	if sword:IsA("BasePart") then
		table.insert(parts, sword)
	else
		for _, descendant in sword:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(parts, descendant)
			elseif not visible and descendant:IsA("Trail") then
				descendant.Enabled = false
			end
		end
	end

	for _, part in parts do
		if not visible then
			if part:GetAttribute("OriginalTransparency") == nil then
				part:SetAttribute("OriginalTransparency", part.Transparency)
			end
			part.Transparency = 1
		else
			local orig = part:GetAttribute("OriginalTransparency")
			if typeof(orig) == "number" then
				part.Transparency = orig
			else
				part.Transparency = 0
			end
		end
	end
end

-- ガンシールド構え状態（腰撃ち／狙撃カメラモード連動）のサーバー側同期
local function setGunShieldStance(player: Player, active: boolean)
	local state = combatStates[player]
	local character = player.Character
	local humanoid = getHumanoid(player)
	if not state then
		return
	end
	if active and (not character or not humanoid or humanoid.Health <= 0) then
		active = false
	end

	state.isGunShieldStance = active
	if active and state.isGuarding then
		setGuarding(player, false)
	end
	if character then
		character:SetAttribute("IsGunShieldStance", active)
		if not active then
			character:SetAttribute("GunShieldAimPitch", 0)
		end
		setCharacterSwordVisible(character, not active)
	end
end

-- スナイパーモード（狙撃ズーム中）の歩行速度を盾ガード時と同じにするためのサーバー側状態同期
local function setSniperAiming(player: Player, active: boolean)
	local state = combatStates[player]
	local character = player.Character
	local humanoid = getHumanoid(player)
	if not state then
		return
	end
	if active and (not character or not humanoid or humanoid.Health <= 0) then
		active = false
	end

	if state.isSniperAiming == active then
		return
	end

	state.isSniperAiming = active
	if active and state.isSprinting then
		state.isSprinting = false
		if character then
			character:SetAttribute("IsSprinting", false)
		end
	end
	if character then
		character:SetAttribute("IsSniperAiming", active)
	end
	updateMovementStats(player)
end

-- プレイヤーの残弾・最大弾数・回復中フラグを Player 属性へ同期する
local function syncPlayerAmmoAttributes(player: Player, state: PlayerCombatState)
	local maxAmmo = CombatConfig.RANGED_COMBAT.MAX_AMMO
	player:SetAttribute("MaxAmmo", maxAmmo)
	player:SetAttribute("Ammo", state.ammo)
	player:SetAttribute("IsAmmoRegening", state.isAmmoRegening)
end

-- 射撃モード（range / sniper）の滞在状態を更新する（melee 中は自動回復を行わない）
local function setRangedMode(player: Player, active: boolean)
	local state = combatStates[player]
	local character = player.Character
	if not state then
		return
	end
	if character then
		character:SetAttribute("IsRangedMode", active)
	end
	if state.isRangedMode == active then
		return
	end
	state.isRangedMode = active
	if not active then
		state.rangedIdleTime = 0
		state.ammoRegenAccum = 0
		state.isAmmoRegening = false
		syncPlayerAmmoAttributes(player, state)
	else
		state.rangedIdleTime = 0
		state.ammoRegenAccum = 0
		state.isAmmoRegening = false
		syncPlayerAmmoAttributes(player, state)
	end
end

-- スラッシュスキル（Eキー）のクールタイム（900F = 15秒）をサーバー時刻基準でクライアントへ同期する
local function syncSlashSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.SLASH_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("SlashSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"SlashSkillCooldownEndServerTime",
		if cooldownRemainingSec > 0 then (workspace:GetServerTimeNow() + cooldownRemainingSec) else 0
	)
end

-- 対象剣撃のヒット／通常ガード成立時、攻撃側プレイヤーへ E キースキルキャンセル受付を付与する
-- startDelay > 0 の場合、解禁時刻（now + startDelay）まではキャンセル不可（通常ヒットからの連続ヒット防止）
local function grantSkillCancelWindow(attackerPlayer: Player, startDelay: number, windowDuration: number)
	local attackerState = combatStates[attackerPlayer]
	local now = os.clock()
	local safeDelay = math.max(0, startDelay)
	if not attackerState or windowDuration <= 0 then
		return
	end
	attackerState.skillCancelStartAt = now + safeDelay
	attackerState.skillCancelUntil = math.max(attackerState.skillCancelUntil, attackerState.skillCancelStartAt + windowDuration)
	combatActionEvent:FireClient(attackerPlayer, "SkillCancelWindow", windowDuration, safeDelay)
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
	if reactionKey == "FaceCrumple" or reactionKey == "Stagger" or reactionKey == "Blowback" or reactionKey == "BlowbackProne" then
		return 1
	end
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	return math.clamp((reactionCfg.DURATION / FRAME_RATE) / math.max(appliedStunDuration, 6 / FRAME_RATE), 0.50, 1.25)
end

-- ハートブレイク状態（蹴り・パリィによるひるみ中 90F）をサーバー権威で管理する
local function setHeartbreakState(targetModel: Model, active: boolean, duration: number?, recordGrace: boolean?)
	local token = (heartbreakTokens[targetModel] or 0) + 1
	heartbreakTokens[targetModel] = token
	if active then
		heartbreakEndedAt[targetModel] = nil
	elseif recordGrace then
		heartbreakEndedAt[targetModel] = os.clock()
	else
		heartbreakEndedAt[targetModel] = nil
	end
	if targetModel.Parent then
		targetModel:SetAttribute("IsHeartbreak", active)
	end

	if active and duration and duration > 0 then
		task.delay(duration, function()
			if heartbreakTokens[targetModel] == token then
				if targetModel.Parent then
					targetModel:SetAttribute("IsHeartbreak", false)
					heartbreakEndedAt[targetModel] = os.clock()
				else
					heartbreakEndedAt[targetModel] = nil
				end
			end
		end)
	end
end

-- ブレイクショット受付用にハートブレイク状態が有効か判定する（ひるみ終了直後の通信遅延猶予 6F を含む）
local function isHeartbreakValidForBreakShot(targetModel: Model): boolean
	if targetModel:GetAttribute("IsHeartbreak") == true then
		return true
	end
	local endedAt = heartbreakEndedAt[targetModel]
	if endedAt and (os.clock() - endedAt) <= (BREAK_SHOT_HEARTBREAK_GRACE_FRAMES / FRAME_RATE) then
		return true
	end
	return false
end

-- NPC 上で再生中のやられ・ひるみ・よろけアニメーションを停止する（硬直解除後のガード・行動復帰用）
local function stopNpcHitReaction(targetModel: Model, fadeTime: number?)
	local cache = npcTrackCache[targetModel]
	if not cache then
		return
	end
	for _, oldTrack in cache do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime or (6 / FRAME_RATE))
		end
	end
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

	local isBlowback = (reactionKey == "Blowback" or reactionKey == "BlowbackProne")
	local fadeTime = if isBlowback then 0 else (3 / FRAME_RATE)
	local track: AnimationTrack?
	local playSpeed: number

	-- 吹っ飛び（仰向け／うつ伏せ）はひるみ後半の倒れ・起き上がりや他アクションより最優先でゼロ遅延割り込みさせる
	if isBlowback then
		for _, playingTrack in animator:GetPlayingAnimationTracks() do
			playingTrack:Stop(0)
		end
	end
	for _, oldTrack in cache do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end

	track = cache[reactionKey]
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
		playSpeed = if appliedStunDuration
			then computeHitReactPlaybackSpeed(reactionKey, appliedStunDuration)
			else 1
		track:Play(fadeTime, 1, playSpeed)
		track:AdjustSpeed(playSpeed)
	end
end

-- R6 キャラクターをバラバラにせず、とどめ方向へ自然に倒れるラグドールへ切り替える
local function applyRagdollDeath(model: Model, isNpc: boolean)
	if ragdolledModels[model] or not model.Parent then
		return
	end
	ragdolledModels[model] = true
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			ragdolledModels[model] = nil
			lastHitDirection[model] = nil
			heartbreakEndedAt[model] = nil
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

-- 練習用ダミー（アニメーション再生 / IsTrainingDummy=true）が体力0で死亡したあと、RESPAWN_DELAY秒後に元位置へ復活させる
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
	-- （Edit モード上の アニメーション再生 は固定のまま保持されるためアニメーション編集には影響しません）
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			pcall(function()
				desc:SetNetworkOwner(nil)
			end)
		end
	end

	humanoid.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
	humanoid.Health = CombatConfig.DEFAULT_MAX_HEALTH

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
				cloneHum.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
				cloneHum.Health = CombatConfig.DEFAULT_MAX_HEALTH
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

		-- 死亡中はガード状態・振り向き制御を停止し、ラグドールで倒れるようにする
		local dummyState = autoGuardDummies[model]
		if dummyState then
			if dummyState.heartbeatConn then
				dummyState.heartbeatConn:Disconnect()
				dummyState.heartbeatConn = nil
			end
			if dummyState.guardTrack.IsPlaying then
				dummyState.guardTrack:Stop(0.05)
			end
			if dummyState.alignOrientation.Parent then
				dummyState.alignOrientation:Destroy()
			end
			if dummyState.alignAttachment.Parent then
				dummyState.alignAttachment:Destroy()
			end
			autoGuardDummies[model] = nil
		end
		model:SetAttribute("IsGuarding", false)
		model:SetAttribute("GuardStartedAt", 0)
		setHeartbreakState(model, false)
		applyRagdollDeath(model, true)

		local entry = trainingRigTemplates[rigName]
		if not entry then
			return
		end

		local mySpawnCFrame = rigSpawnCFrames[model] or entry.spawnCFrame
		local hadMultipleCombatNpcs = isCombatNpc and (combatNpcTotalSlots >= 2)
		local dealtDamage = npcDamageDealtToPlayers[model] or 0
		local maxNpcCount = CombatConfig.NPC_AI_SETTINGS.MAX_NPC_COUNT
		local requiredStreak = math.max(1, CombatConfig.NPC_AI_SETTINGS.NO_DAMAGE_DEATHS_TO_MULTIPLY or 1)
		local prevStreakAttr = model:GetAttribute("NoDamageDeathStreak")
		local prevStreak = if typeof(prevStreakAttr) == "number" then prevStreakAttr else 0
		local nextStreak = 0
		local extraSpawnIndex: number? = nil
		if isCombatNpc then
			if dealtDamage <= 0 then
				nextStreak = prevStreak + 1
				if nextStreak >= requiredStreak then
					nextStreak = 0
					if combatNpcTotalSlots < maxNpcCount then
						combatNpcTotalSlots += 1
						extraCombatNpcCount += 1
						extraSpawnIndex = extraCombatNpcCount
					end
				end
			else
				nextStreak = 0
			end
		end

		task.delay(CombatConfig.RESPAWN_DELAY, function()
			if model.Parent then
				model:Destroy()
			end
			local fresh = entry.template:Clone()
			local freshHum = fresh:FindFirstChildOfClass("Humanoid")
			if freshHum then
				freshHum.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
				freshHum.Health = CombatConfig.DEFAULT_MAX_HEALTH
				freshHum.BreakJointsOnDeath = false
			end
			if isCombatNpc then
				fresh:SetAttribute("IsTrackedCombatNpcSlot", true)
				fresh:SetAttribute("NoDamageDeathStreak", nextStreak)
				-- 「敵」が 2 体以上フィールドにいる状態で倒れて復活する毎に、1/5（20%）の確率で紫 Torso の遠距離型が出現する
				if hadMultipleCombatNpcs and math.random() < CombatConfig.NPC_AI_SETTINGS.PURPLE_RANGED_SPAWN_CHANCE then
					applyPurpleRangedVariant(fresh)
				end
			end
			rigSpawnCFrames[fresh] = mySpawnCFrame
			fresh:PivotTo(mySpawnCFrame)
			fresh.Parent = workspace

			-- プレイヤーにダメージを与えられずに倒された場合は戦闘 NPC をさらに1体増やす（増員個体自体は通常個体）
			if extraSpawnIndex then
				local extraNpc = entry.template:Clone()
				local extraHum = extraNpc:FindFirstChildOfClass("Humanoid")
				if extraHum then
					extraHum.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
					extraHum.Health = CombatConfig.DEFAULT_MAX_HEALTH
					extraHum.BreakJointsOnDeath = false
				end
				extraNpc:SetAttribute("IsTrackedCombatNpcSlot", true)
				extraNpc:SetAttribute("NoDamageDeathStreak", 0)
				local extraCFrame = computeExtraNpcSpawnCFrame(entry.spawnCFrame, extraSpawnIndex)
				rigSpawnCFrames[extraNpc] = extraCFrame
				extraNpc:PivotTo(extraCFrame)
				extraNpc.Parent = workspace
			end
		end)
	end)
end

-- AutoGuardDummy のリソースを解放する
local function cleanupAutoGuardDummy(model: Model)
	local dummy = autoGuardDummies[model]
	if not dummy then
		return
	end
	autoGuardDummies[model] = nil
	if dummy.heartbeatConn then
		dummy.heartbeatConn:Disconnect()
		dummy.heartbeatConn = nil
	end
	if dummy.guardTrack.IsPlaying then
		dummy.guardTrack:Stop(0.05)
	end
	if dummy.alignOrientation.Parent then
		dummy.alignOrientation:Destroy()
	end
	if dummy.alignAttachment.Parent then
		dummy.alignAttachment:Destroy()
	end
end

-- AutoGuardDummy の周辺で最も近い生存プレイヤーの座標を探す
local function findNearestPlayerForDummy(rootPart: BasePart): BasePart?
	local nearestRoot: BasePart? = nil
	local nearestDist = AUTO_GUARD_DUMMY_TURN_RANGE
	local origin = rootPart.Position

	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local pRoot = char and char:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and pRoot and pRoot:IsA("BasePart") then
			local dist = (Vector3.new(pRoot.Position.X - origin.X, 0, pRoot.Position.Z - origin.Z)).Magnitude
			if dist < nearestDist then
				nearestDist = dist
				nearestRoot = pRoot
			end
		end
	end

	return nearestRoot
end

-- AutoGuardDummy（常時ガード：ガードのみ）および HitGuardDummy（被弾後最短 120F ガード：喰らいガード）の制御を設定する
-- ※ ガード可能か（正面角度・ガード崩し・硬直など）は通常の戦闘システム側でそのまま判定される
local function setupAutoGuardDummy(model: Model)
	local isAlwaysGuard = (model:GetAttribute("AutoGuardDummy") == true)
	local isHitGuard = (model:GetAttribute("HitGuardDummy") == true)
	local humanoid: Humanoid?
	local rootPart: Instance?
	local animator: Animator?
	local anim: Animation
	local ok: boolean
	local track: any
	local alignAtt: Attachment
	local alignOri: AlignOrientation
	local dummy: AutoGuardDummyState

	if not isAlwaysGuard and not isHitGuard then
		return
	end
	if autoGuardDummies[model] then
		return
	end

	humanoid = model:FindFirstChildOfClass("Humanoid")
	rootPart = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or not rootPart:IsA("BasePart") then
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

	animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		local newAnimator = Instance.new("Animator")
		newAnimator.Parent = humanoid
		animator = newAnimator
	end

	anim = Instance.new("Animation")
	anim.AnimationId = CombatConfig.GUARD_ANIMATION_ID
	ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(anim)
	end)
	anim:Destroy()

	if not ok or not track then
		return
	end

	track.Priority = Enum.AnimationPriority.Action2
	track.Looped = true

	alignAtt = Instance.new("Attachment")
	alignAtt.Name = "AutoGuardFaceAttachment"
	alignAtt.Parent = rootPart

	alignOri = Instance.new("AlignOrientation")
	alignOri.Name = "AutoGuardFaceOrientation"
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = alignAtt
	alignOri.MaxTorque = 100000
	alignOri.MaxAngularVelocity = AUTO_GUARD_DUMMY_MAX_ANGULAR_VEL
	alignOri.Responsiveness = AUTO_GUARD_DUMMY_TURN_RESPONSIVENESS
	alignOri.CFrame = rootPart.CFrame.Rotation
	alignOri.Enabled = isAlwaysGuard
	alignOri.Parent = rootPart

	dummy = {
		model = model,
		humanoid = humanoid,
		rootPart = rootPart,
		guardTrack = track,
		alignAttachment = alignAtt,
		alignOrientation = alignOri,
		isHitGuardMode = isHitGuard and not isAlwaysGuard,
		pendingHitGuard = false,
		guardEndTime = 0,
		stunEndTime = 0,
		guardStunEndTime = 0,
		heartbeatConn = nil,
	}
	autoGuardDummies[model] = dummy

	if dummy.isHitGuardMode then
		model:SetAttribute("IsGuarding", false)
		model:SetAttribute("GuardStartedAt", 0)
	else
		model:SetAttribute("IsGuarding", true)
		model:SetAttribute("GuardStartedAt", os.clock())
		track:Play(CombatConfig.GUARD_FADE_IN_TIME / FRAME_RATE)
	end

	dummy.heartbeatConn = RunService.Heartbeat:Connect(function()
		local curNow = os.clock()
		local targetRoot: BasePart?
		local diff: Vector3

		if not model.Parent or humanoid.Health <= 0 or not rootPart.Parent then
			cleanupAutoGuardDummy(model)
			return
		end

		-- 被弾・ガード崩し硬直中はガードも振り向きもできない（通常システム準拠）
		if curNow < dummy.stunEndTime then
			if model:GetAttribute("IsGuarding") == true then
				model:SetAttribute("IsGuarding", false)
				model:SetAttribute("GuardStartedAt", 0)
			end
			if dummy.guardTrack.IsPlaying then
				dummy.guardTrack:Stop(5 / FRAME_RATE)
			end
			if dummy.alignOrientation.Enabled then
				dummy.alignOrientation.Enabled = false
			end
			return
		end

		-- 喰らいガード（HitGuardDummy）：被弾後の硬直解除最短フレームで 120F（2秒）だけガードし、終了後は通常の立ち状態へ戻る
		if dummy.isHitGuardMode then
			if dummy.pendingHitGuard then
				dummy.pendingHitGuard = false
				dummy.guardEndTime = curNow + (HIT_GUARD_DUMMY_DURATION / FRAME_RATE)
			end
			if curNow >= dummy.guardEndTime then
				if model:GetAttribute("IsGuarding") == true then
					model:SetAttribute("IsGuarding", false)
					model:SetAttribute("GuardStartedAt", 0)
				end
				if dummy.guardTrack.IsPlaying then
					dummy.guardTrack:Stop(CombatConfig.GUARD_FADE_OUT_TIME / FRAME_RATE)
				end
				if dummy.alignOrientation.Enabled then
					dummy.alignOrientation.Enabled = false
				end
				return
			end
		end

		-- ガード試行中（ひるみ 90F 経過や追撃硬直解除の瞬間にやられモーションを停止して即ガード移行）
		if model:GetAttribute("IsGuarding") ~= true then
			stopNpcHitReaction(model, 6 / FRAME_RATE)
			model:SetAttribute("IsGuarding", true)
			model:SetAttribute("GuardStartedAt", curNow)
		end
		if not dummy.guardTrack.IsPlaying then
			dummy.guardTrack:Play(CombatConfig.GUARD_FADE_IN_TIME / FRAME_RATE)
		end

		if not dummy.alignOrientation.Enabled then
			dummy.alignOrientation.Enabled = true
		end

		-- ガード硬直（10F）が明けていれば、可能な限りプレイヤー方向へ振り向いて正面でガードする
		if curNow >= dummy.guardStunEndTime then
			targetRoot = findNearestPlayerForDummy(rootPart)
			if targetRoot then
				diff = Vector3.new(
					targetRoot.Position.X - rootPart.Position.X,
					0,
					targetRoot.Position.Z - rootPart.Position.Z
				)
				if diff.Magnitude > 1e-4 then
					dummy.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, diff.Unit)
				end
			end
		end
	end)

	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			cleanupAutoGuardDummy(model)
		end
	end)
end

-- AutoGuardDummy / HitGuardDummy がガード成功した際のガード硬直を記録する
local function onAutoGuardDummyBlocked(model: Model, guardStun: number)
	local dummy = autoGuardDummies[model]
	if not dummy then
		return
	end
	dummy.guardStunEndTime = math.max(dummy.guardStunEndTime, os.clock() + guardStun)
end

-- AutoGuardDummy / HitGuardDummy が被弾・ガード崩しされた際、最新の攻撃の硬直時間で上書きする
-- （ひるみ中 90F 以内に追撃を喰らった場合、ひるみを解除してノーマルヒット硬直へ上書きされる）
-- （HitGuardDummy は硬直明け最短タイミングで 120F＝2秒ガードを試みるよう予約する）
local function onAutoGuardDummyStunned(model: Model, stunDuration: number)
	local dummy = autoGuardDummies[model]
	if not dummy then
		return
	end
	dummy.stunEndTime = os.clock() + stunDuration
	if dummy.isHitGuardMode then
		dummy.pendingHitGuard = true
		dummy.guardEndTime = 0
	end
	model:SetAttribute("IsGuarding", false)
	model:SetAttribute("GuardStartedAt", 0)
	if dummy.guardTrack.IsPlaying then
		dummy.guardTrack:Stop(5 / FRAME_RATE)
	end
	dummy.alignOrientation.Enabled = false
end

-- HitGuardDummy が硬直のない攻撃（銃撃）を受けた際、即座に最短で 120F（2秒）ガードを開始するよう予約する
local function onAutoGuardDummyBulletHit(model: Model)
	local dummy = autoGuardDummies[model]
	if not dummy or not dummy.isHitGuardMode then
		return
	end
	dummy.pendingHitGuard = true
	dummy.guardEndTime = 0
end

-- NPC（サーバー所有オブジェクト）向けの水平押し戻し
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

-- NPC（サーバー所有オブジェクト）向けの背後「よろけ」2歩千鳥足ふらつき移動
local function applyServerStaggerWalk(targetRoot: BasePart, directionXZ: Vector3)
	local backCfg = CombatConfig.BACK_ATTACK_SETTINGS
	local duration = backCfg.MOVE_DURATION / FRAME_RATE
	local flat: Vector3
	local forwardDir: Vector3
	local rightDir: Vector3
	local token: number
	local oldVel: Instance?
	local oldAtt: Instance?
	local att: Attachment
	local lv: LinearVelocity
	local startTime: number
	local avgForwardSpeed: number
	local stepCount: number
	local lateralPeak: number
	local conn: RBXScriptConnection?

	if targetRoot.Anchored or duration <= 0 then
		return
	end

	flat = Vector3.new(directionXZ.X, 0, directionXZ.Z)
	if flat.Magnitude <= 1e-4 then
		return
	end
	forwardDir = flat.Unit
	rightDir = Vector3.new(-forwardDir.Z, 0, forwardDir.X)

	token = (npcKnockbackTokens[targetRoot] or 0) + 1
	npcKnockbackTokens[targetRoot] = token

	oldVel = targetRoot:FindFirstChild("HitKnockbackVelocity")
	if oldVel then
		oldVel:Destroy()
	end
	oldAtt = targetRoot:FindFirstChild("HitKnockbackAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end

	att = Instance.new("Attachment")
	att.Name = "HitKnockbackAttachment"
	att.Parent = targetRoot

	lv = Instance.new("LinearVelocity")
	lv.Name = "HitKnockbackVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.zero
	lv.Parent = targetRoot

	startTime = os.clock()
	avgForwardSpeed = backCfg.FORWARD_DISTANCE / duration
	stepCount = math.max(2, backCfg.STEP_COUNT)
	lateralPeak = backCfg.LATERAL_SWAY_SPEED

	conn = RunService.Heartbeat:Connect(function()
		local elapsed = os.clock() - startTime
		local t: number
		local forwardSpeed: number
		local lateralSpeed: number
		local vel: Vector3
		local endVel: Vector3

		if
			npcKnockbackTokens[targetRoot] ~= token
			or not targetRoot.Parent
			or not lv.Parent
			or elapsed >= duration
		then
			if conn then
				conn:Disconnect()
				conn = nil
			end
			if lv.Parent then
				lv:Destroy()
			end
			if att.Parent then
				att:Destroy()
			end
			if npcKnockbackTokens[targetRoot] == token then
				npcKnockbackTokens[targetRoot] = nil
				if targetRoot.Parent then
					endVel = targetRoot.AssemblyLinearVelocity
					targetRoot.AssemblyLinearVelocity = Vector3.new(0, endVel.Y, 0)
				end
			end
			return
		end

		t = math.clamp(elapsed / duration, 0, 1)
		-- 衝撃直後は勢いよく前へ出て、2歩目で踏みとどまる減速＋左→右の千鳥足蛇行
		forwardSpeed = avgForwardSpeed * (1.35 - 0.70 * t)
		lateralSpeed = -math.sin(t * stepCount * math.pi) * lateralPeak * (1.0 - 0.35 * t)
		vel = forwardDir * forwardSpeed + rightDir * lateralSpeed
		lv.PlaneVelocity = Vector2.new(vel.X, vel.Z)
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
	Debris:AddItem(p, 7 / FRAME_RATE)
end

-- 背面ヒット（よろけ発生）後にプレイヤーが自動で素早く追撃（バックダッシュ攻撃モーション：回転斬り上げ・吹っ飛び属性）を行う
local function schedulePlayerBackFollowup(player: Player, character: Model, targetModel: Model)
	local state = combatStates[player]
	local followupCfg = CombatConfig.BACK_FOLLOWUP
	local triggerDelay = followupCfg.TRIGGER_DELAY / FRAME_RATE
	local expectedStunToken: number
	local expectedGuardStunToken: number
	local myFollowupToken: number

	if not state then
		return
	end

	expectedStunToken = state.stunToken
	expectedGuardStunToken = state.guardStunToken
	myFollowupToken = (playerBackFollowupTokens[player] or 0) + 1
	playerBackFollowupTokens[player] = myFollowupToken

	task.delay(triggerDelay, function()
		local latest = combatStates[player]
		local attackerHum: Humanoid?
		local attackerRoot: Instance?
		local targetHum: Humanoid?
		local targetRoot: Instance?
		local diff: Vector3
		local flatDist: number
		local lungeDistance: number
		local speed: number
		local hitCfg: CombatConfig.AttackHitboxConfig
		local moveLockDuration: number
		local now: number
		local currentToken: number

		if playerBackFollowupTokens[player] ~= myFollowupToken then
			return
		end
		if not latest or not player.Parent or player.Character ~= character or not character.Parent then
			return
		end
		if
			latest.stunToken ~= expectedStunToken
			or latest.guardStunToken ~= expectedGuardStunToken
			or latest.isStunned
			or latest.isGuardStunned
		then
			return
		end
		attackerHum = character:FindFirstChildOfClass("Humanoid")
		attackerRoot = character:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			return
		end
		if not targetModel.Parent then
			return
		end
		targetHum = targetModel:FindFirstChildOfClass("Humanoid")
		targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
		if not targetHum or targetHum.Health <= 0 or not targetRoot or not targetRoot:IsA("BasePart") then
			return
		end

		diff = Vector3.new(
			targetRoot.Position.X - attackerRoot.Position.X,
			0,
			targetRoot.Position.Z - attackerRoot.Position.Z
		)
		flatDist = diff.Magnitude
		lungeDistance = math.clamp(
			flatDist - followupCfg.LUNGE_STOP_DISTANCE,
			followupCfg.LUNGE_MIN_DISTANCE,
			followupCfg.LUNGE_MAX_DISTANCE
		)
		speed = if followupCfg.PLAYBACK_SPEED > 0 then followupCfg.PLAYBACK_SPEED else 1
		hitCfg = CombatConfig.getHitboxConfig(followupCfg.HIT_KEY)
		moveLockDuration = CombatConfig.getBackFollowupMoveLockDuration(lungeDistance)
		now = os.clock()

		latest.dodgeToken += 1
		latest.isDodging = false
		latest.dodgeEndAt = 0
		latest.invincibleUntil = 0

		latest.attackToken += 1
		currentToken = latest.attackToken
		latest.isGuarding = false
		latest.isSprinting = false
		latest.isSlashing = true
		latest.isJumpSlashing = false
		latest.jumpSlashLanded = false
		latest.jumpSlashLandedAt = 0
		latest.isKicking = false
		latest.isParrying = false
		latest.lastAttackStartTime = now
		latest.slashWindowEndAt = now + hitCfg.ACTIVE_END / (FRAME_RATE * speed)
		latest.slashDodgeCancelStartAt = 0
		latest.slashDodgeCancelUntil = 0
		latest.comboStep = 0
		latest.comboResetAt = 0
		latest.canChainAt = now + moveLockDuration
		latest.finishCooldownUntil = now + moveLockDuration + followupCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, followupCfg.HIT_KEY, currentToken, speed)
		CombatNpcAI.onPlayerAttackStarted(character, "BackFollowup")

		combatActionEvent:FireClient(player, "AutoBackFollowup", targetModel, lungeDistance)
		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "BackFollowup", player)
			end
		end

		task.delay(moveLockDuration, function()
			local afterState = combatStates[player]
			if afterState and afterState.attackToken == currentToken then
				afterState.isSlashing = false
				afterState.isJumpSlashing = false
				afterState.jumpSlashLanded = false
				afterState.jumpSlashLandedAt = 0
				afterState.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					character:SetAttribute("IsJumpSlashing", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
	end)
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
	local now = os.clock()
	local myStunToken: number
	local isRecoil = (eventName == "AttackRecoil")
	if not state then
		return
	end
	-- ブレイクショット発動中は吹っ飛び以外の通常反撃で中断させない（スーパーアーマー）
	if state.isBreakShotting and reactionKey ~= "Blowback" and reactionKey ~= "BlowbackProne" then
		return
	end

	state.stunToken += 1
	myStunToken = state.stunToken
	state.attackToken += 1 -- 実行中の攻撃・判定・連撃を即座に中断
	state.isSlashing = false
	state.isJumpSlashing = false
	state.isBreakShotting = false
	state.isSlashSkilling = false
	state.jumpSlashLanded = false
	state.jumpSlashLandedAt = 0
	state.isKicking = false
	state.isParrying = false
	state.isGuarding = false
	state.isSprinting = false
	state.isGuardStunned = false
	state.isStunned = true
	state.isRecoilStunned = isRecoil
	state.slashWindowEndAt = 0
	state.parryWindowUntil = 0
	state.justGuardForceSlashUntil = 0
	if not isRecoil then
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
	end
	-- 3連撃をガードされて弾かれた場合のみ、元のダッシュキャンセル受付時間（最低でもガード直後 5F）を引き継ぐ
	if isRecoil and state.slashDodgeCancelUntil > 0 then
		local graceSec = CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES / FRAME_RATE
		state.slashDodgeCancelStartAt = math.min(state.slashDodgeCancelStartAt, now)
		state.slashDodgeCancelUntil = math.max(state.slashDodgeCancelUntil, now + graceSec)
	else
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
	end
	state.comboStep = 0
	state.comboResetAt = 0

	character:SetAttribute("IsGuarding", false)
	character:SetAttribute("GuardStartedAt", 0)
	character:SetAttribute("IsSprinting", false)
	character:SetAttribute("IsSlashing", false)
	character:SetAttribute("IsJumpSlashing", false)
	character:SetAttribute("IsSlashSkilling", false)
	character:SetAttribute("IsKicking", false)
	character:SetAttribute("IsParrying", false)
	character:SetAttribute("IsGuardStunned", false)
	character:SetAttribute("IsStunned", true)
	character:SetAttribute("ComboStep", 0)
	updateMovementStats(player)

	combatActionEvent:FireClient(player, eventName, reactionKey, stunDuration, pushDir, pushSpeed, pushDuration)

	task.delay(stunDuration, function()
		local latest = combatStates[player]
		if latest and latest.stunToken == myStunToken then
			latest.isStunned = false
			latest.isRecoilStunned = false
			latest.slashDodgeCancelStartAt = 0
			latest.slashDodgeCancelUntil = 0
			if character.Parent then
				character:SetAttribute("IsStunned", false)
			end
			-- 硬直解除時にガード入力が継続中なら遅延ゼロで即座に盾ガードへ移行
			tryResumeHeldGuard(player)
		end
	end)
end

-- ブレイクショット成立時、ひるみ後半でも命中（ACTIVE_END）まで対象の硬直を維持して起き上がり反撃や回避を防ぐ
local function extendTargetStunForBreakShot(targetModel: Model, holdDuration: number)
	local targetPlayer: Player?
	local targetState: PlayerCombatState?
	local myStunToken: number
	local dummy: AutoGuardDummyState?

	if holdDuration <= 0 or not targetModel.Parent then
		return
	end

	targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if targetPlayer then
		targetState = combatStates[targetPlayer]
		if not targetState then
			return
		end
		targetState.stunToken += 1
		myStunToken = targetState.stunToken
		targetState.attackToken += 1
		targetState.dodgeToken += 1
		targetState.isSlashing = false
		targetState.isJumpSlashing = false
		targetState.isBreakShotting = false
		targetState.isSlashSkilling = false
		targetState.jumpSlashLanded = false
		targetState.jumpSlashLandedAt = 0
		targetState.isKicking = false
		targetState.isParrying = false
		targetState.isGuarding = false
		targetState.isSprinting = false
		targetState.isDodging = false
		targetState.isGuardStunned = false
		targetState.isStunned = true
		targetState.isRecoilStunned = false
		targetState.invincibleUntil = 0
		targetState.slashWindowEndAt = 0
		targetState.slashDodgeCancelStartAt = 0
		targetState.slashDodgeCancelUntil = 0
		targetState.parryWindowUntil = 0
		targetState.justGuardForceSlashUntil = 0
		targetState.comboStep = 0
		targetState.comboResetAt = 0

		targetModel:SetAttribute("IsGuarding", false)
		targetModel:SetAttribute("GuardStartedAt", 0)
		targetModel:SetAttribute("IsSprinting", false)
		targetModel:SetAttribute("IsSlashing", false)
		targetModel:SetAttribute("IsJumpSlashing", false)
		targetModel:SetAttribute("IsKicking", false)
		targetModel:SetAttribute("IsParrying", false)
		targetModel:SetAttribute("IsDodging", false)
		targetModel:SetAttribute("IsInvincible", false)
		targetModel:SetAttribute("IsGuardStunned", false)
		targetModel:SetAttribute("IsStunned", true)
		targetModel:SetAttribute("ComboStep", 0)
		updateMovementStats(targetPlayer)

		combatActionEvent:FireClient(targetPlayer, "HoldStunForBreakShot", holdDuration)

		task.delay(holdDuration, function()
			local latest = combatStates[targetPlayer]
			if latest and latest.stunToken == myStunToken then
				latest.isStunned = false
				latest.isRecoilStunned = false
				if targetModel.Parent then
					targetModel:SetAttribute("IsStunned", false)
				end
				tryResumeHeldGuard(targetPlayer)
			end
		end)
		return
	end

	CombatNpcAI.extendStunForBreakShot(targetModel, holdDuration)
	dummy = autoGuardDummies[targetModel]
	if dummy then
		dummy.stunEndTime = math.max(dummy.stunEndTime, os.clock() + holdDuration)
		targetModel:SetAttribute("IsGuarding", false)
		targetModel:SetAttribute("GuardStartedAt", 0)
		if dummy.guardTrack.IsPlaying then
			dummy.guardTrack:Stop(0)
		end
		dummy.alignOrientation.Enabled = false
	end
end

local function setKnockdownInvincibility(targetModel: Model, duration: number)
	local token = (knockdownInvincibleTokens[targetModel] or 0) + 1
	knockdownInvincibleTokens[targetModel] = token

	if duration > 0 then
		knockdownInvincibleUntil[targetModel] = os.clock() + duration
		if targetModel.Parent then
			targetModel:SetAttribute("IsKnockdownInvincible", true)
			combatActionEvent:FireAllClients("KnockdownInvincible", targetModel, duration)
		end
		task.delay(duration, function()
			if knockdownInvincibleTokens[targetModel] ~= token then
				return
			end
			knockdownInvincibleUntil[targetModel] = nil
			if targetModel.Parent then
				targetModel:SetAttribute("IsKnockdownInvincible", false)
			end
		end)
	else
		knockdownInvincibleUntil[targetModel] = nil
		if targetModel.Parent then
			targetModel:SetAttribute("IsKnockdownInvincible", false)
			combatActionEvent:FireAllClients("KnockdownInvincible", targetModel, 0)
		end
	end
end

local function isTargetKnockdownInvincible(targetModel: Model): boolean
	local untilAt = knockdownInvincibleUntil[targetModel]
	if untilAt and os.clock() < untilAt then
		return true
	end
	return targetModel:GetAttribute("IsKnockdownInvincible") == true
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
	hitKey: string,
	hitActiveOffset: number?
)
	if targetHumanoid.Health <= 0 then
		return
	end

	local attackKind = if hitKey == "BreakShot"
		then "BreakShot"
		elseif hitKey == "Parry" then "Parry"
		elseif hitKey == "SlashSkill" then "SlashSkill"
		elseif hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick" then "Kick"
		else "Slash"

	-- 吹っ飛びダウン〜立ち上がり完了（行動可能）までの間はブレイクショット含め全攻撃を無効化する
	if isTargetKnockdownInvincible(targetModel) then
		combatActionEvent:FireAllClients("HitEffect", targetModel, 0, "Small", "Dodged", attackKind)
		return
	end

	-- ドッジ開始からの無敵時間（30F）中は剣撃・蹴りを無効化する（ブレイクショットは無敵貫通）
	if not hitCfg.PIERCE_INVINCIBILITY and isTargetInvincible(targetModel) then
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

	-- 盾ガード判定（ターゲットがガード中かつ正面方向からの攻撃、UNBLOCKABLE は完全ガード不能）
	local isGuarding = targetModel:GetAttribute("IsGuarding") == true
	local blocked = false
	local guardBroken = false
	if isGuarding and not hitCfg.UNBLOCKABLE and targetRoot and targetRoot:IsA("BasePart") then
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
	-- ガード開始から 5F 以内のガード成功時はジャストガードとなり、攻撃側へ 10F 振りかぶりヒットストップ＋通常弾かれ 33F（計 43F・ダッシュキャンセル不可）を適用
	-- =========================================================================
	if blocked then
		local guardStartedAt = targetModel:GetAttribute("GuardStartedAt")
		local justGuardWindow = guardCfg.JUST_GUARD_WINDOW / FRAME_RATE
		local isJustGuard = (typeof(guardStartedAt) == "number")
			and (guardStartedAt > 0)
			and ((os.clock() - guardStartedAt) <= justGuardWindow)
		local defenderGuardStun = (
			guardCfg.DEFENDER_GUARD_STUN
			+ (if isJustGuard then guardCfg.JUST_GUARD_DEFENDER_EXTRA_STUN else 0)
		) / FRAME_RATE
		local guardPushbackDuration = guardCfg.GUARD_PUSHBACK_DURATION / FRAME_RATE
		local hitstopDuration = if isJustGuard
			then (guardCfg.JUST_GUARD_HITSTOP_FRAMES / FRAME_RATE)
			else 0
		local isSlashSkillNormalGuard = (hitKey == "SlashSkill") and (not isJustGuard)
		local skillCfg = CombatConfig.SLASH_SKILL
		local baseRecoilStun = if isSlashSkillNormalGuard
			then (skillCfg.GUARD_RECOIL_STUN / FRAME_RATE)
			else (
				guardCfg.ATTACKER_RECOIL_STUN
				+ (if isJustGuard then guardCfg.JUST_GUARD_ATTACKER_EXTRA_STUN else 0)
			) / FRAME_RATE
		local attackerRecoilStun = baseRecoilStun + hitstopDuration
		local attackerRecoilPushbackSpeed = if isSlashSkillNormalGuard
			then skillCfg.GUARD_RECOIL_PUSHBACK_SPEED
			else guardCfg.ATTACKER_RECOIL_PUSHBACK_SPEED
		local attackerRecoilPushbackDuration = (if isSlashSkillNormalGuard
			then skillCfg.GUARD_RECOIL_PUSHBACK_DURATION
			else guardCfg.ATTACKER_RECOIL_PUSHBACK_DURATION) / FRAME_RATE
		local recoilEventName = if isJustGuard then "JustAttackRecoil" else "AttackRecoil"
		local npcRecoilKey = if isJustGuard then "JustRecoil" else "Recoil"
		local defenderHitKind = if isJustGuard then "JustBlocked" else "Blocked"
		local attackerHitKind = if isJustGuard then "JustRecoil" else "Recoil"
		local chipDamage = math.floor(hitCfg.DAMAGE * guardCfg.BLOCK_DAMAGE_MULTIPLIER + 0.5)
		if chipDamage > 0 then
			targetHumanoid:TakeDamage(chipDamage)
			if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
				npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + chipDamage
			end
		end

		-- スラッシュスキルがガードされた瞬間、突進移動を即時停止させる
		if hitKey == "SlashSkill" then
			if attackerPlayer then
				combatActionEvent:FireClient(attackerPlayer, "StopSkillLunge")
			else
				CombatNpcAI.onNpcSlashSkillContact(attackerChar)
			end
		end

		-- 1. ガード側へ微量のガードバックと短いガード硬直を適用（ジャストガード成功時は 5F のパリィ受付を付与）
		if targetPlayer then
			local targetState = combatStates[targetPlayer]
			if targetState then
				targetState.guardStunToken += 1
				local myGuardToken = targetState.guardStunToken
				targetState.isGuardStunned = true
				targetState.parryWindowUntil = if isJustGuard
					then (os.clock() + CombatConfig.PARRY_ATTACK.INPUT_WINDOW / FRAME_RATE)
					else 0
				targetState.justGuardForceSlashUntil = if isJustGuard
					then (os.clock() + defenderGuardStun + guardCfg.JUST_GUARD_FORCE_SLASH_WINDOW / FRAME_RATE)
					else 0
				targetModel:SetAttribute("IsGuardStunned", true)
				updateMovementStats(targetPlayer)

				combatActionEvent:FireClient(
					targetPlayer,
					"GuardBlocked",
					defenderGuardStun,
					pushDir,
					guardCfg.GUARD_PUSHBACK_SPEED,
					guardPushbackDuration,
					isJustGuard
				)

				task.delay(defenderGuardStun, function()
					local latest = combatStates[targetPlayer]
					if latest and latest.guardStunToken == myGuardToken then
						latest.isGuardStunned = false
						if targetModel.Parent then
							targetModel:SetAttribute("IsGuardStunned", false)
						end
						tryResumeHeldGuard(targetPlayer)
					end
				end)
			end
		elseif targetRoot and targetRoot:IsA("BasePart") then
			applyServerKnockback(targetRoot, pushDir, guardCfg.GUARD_PUSHBACK_SPEED, guardPushbackDuration)
			CombatNpcAI.onGuardBlocked(targetModel, defenderGuardStun, isJustGuard)
			onAutoGuardDummyBlocked(targetModel, defenderGuardStun)
		end

		-- 2. 攻撃側を弾き、硬直を適用（スラッシュ通常ガード時は専用 15F=-5F 不利、ジャストガード時は 10F 振りかぶり＋43F 弾かれ）
		if attackerPlayer then
			applyStunToPlayer(
				attackerPlayer,
				attackerChar,
				guardCfg.ATTACKER_RECOIL_REACTION,
				attackerRecoilStun,
				-pushDir,
				attackerRecoilPushbackSpeed,
				attackerRecoilPushbackDuration,
				recoilEventName
			)
			-- 対象剣撃が通常ガードされた場合のみ、弾かれ硬直を E キーでキャンセルできる受付を付与（ジャストガード時は不可）
			if not isJustGuard and SKILL_CANCEL_ELIGIBLE_HIT_KEYS[hitKey] then
				grantSkillCancelWindow(attackerPlayer, 0, skillCfg.SKILL_CANCEL_GUARD_WINDOW / FRAME_RATE)
			end
		else
			local recoilToken = (npcJustRecoilTokens[attackerChar] or 0) + 1
			npcJustRecoilTokens[attackerChar] = recoilToken
			CombatNpcAI.onStunned(attackerChar, attackerRecoilStun, npcRecoilKey)
			if not isJustGuard and SKILL_CANCEL_ELIGIBLE_HIT_KEYS[hitKey] then
				CombatNpcAI.onNpcNormalGuardRecoiled(attackerChar, hitKey)
			end

			local function startNpcRecoilPhase()
				if npcJustRecoilTokens[attackerChar] ~= recoilToken or not attackerChar.Parent then
					return
				end
				local attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
				if not attackerHum or attackerHum.Health <= 0 then
					return
				end
				if attackerRoot and attackerRoot:IsA("BasePart") and attackerRoot.Parent then
					applyServerKnockback(
						attackerRoot,
						-pushDir,
						guardCfg.ATTACKER_RECOIL_PUSHBACK_SPEED,
						attackerRecoilPushbackDuration
					)
				end
				playNpcHitReaction(attackerChar, attackerHum, guardCfg.ATTACKER_RECOIL_REACTION, baseRecoilStun)
			end

			if isJustGuard and hitstopDuration > 0 then
				task.delay(hitstopDuration, startNpcRecoilPhase)
			else
				startNpcRecoilPhase()
			end
		end

		combatActionEvent:FireAllClients("HitEffect", targetModel, chipDamage, "Small", defenderHitKind, attackKind)
		combatActionEvent:FireAllClients("HitEffect", attackerChar, 0, guardCfg.ATTACKER_RECOIL_REACTION, attackerHitKind, attackKind)
		return
	end

	-- =========================================================================
	-- 通常ヒット / カウンターヒット / ガード崩し（蹴り）ヒット / 背後攻撃（よろけ）
	-- =========================================================================
	local backCfg = CombatConfig.BACK_ATTACK_SETTINGS
	local isBackAttack = false
	if backCfg.ENABLED and targetRoot and targetRoot:IsA("BasePart") then
		local targetLook = Vector3.new(targetRoot.CFrame.LookVector.X, 0, targetRoot.CFrame.LookVector.Z)
		if targetLook.Magnitude > 1e-4 and targetLook.Unit:Dot(-pushDir) <= -backCfg.BACK_ANGLE_DOT then
			isBackAttack = true
		end
	end

	local isCounterHit = (attackKind == "Slash") and isTargetInSlashWindow(targetModel)
	local wasFlinched = targetModel:GetAttribute("IsHeartbreak") == true
	local finalDamage = hitCfg.DAMAGE
	-- ひるみ（ハートブレイク）中の相手への蹴りは再度ひるみにならず、斬りと同じノーマルヒット扱い（Small）にしてひるみを解除する
	-- 吹っ飛び属性（Blowback）は正面（背面以外）で喰らうと仰向け吹っ飛び（Blowback）、背面で喰らうとうつ伏せ吹っ飛び（BlowbackProne）になる
	-- 背後から通常剣撃・ダッシュ攻撃（attackKind == "Slash"）を受けた場合は「よろけ（2歩の千鳥足）」へ変化させる
	local reactionKey: CombatConfig.HitReactionKey = if hitCfg.REACTION == "Blowback"
		then (if isBackAttack then "BlowbackProne" else "Blowback")
		elseif hitCfg.REACTION == "FaceCrumple" and not wasFlinched then "FaceCrumple"
		elseif hitCfg.REACTION == "FaceCrumple" and wasFlinched then "Small"
		elseif isBackAttack and attackKind == "Slash" then "Stagger"
		elseif guardBroken then "Large"
		else hitCfg.REACTION
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	local appliedStunDuration = (if isCounterHit
		then reactionCfg.COUNTER_STUN_DURATION
		else reactionCfg.STUN_DURATION) / FRAME_RATE
	-- 3連撃2発目（Slash2）の通常ヒット時は持続後半で当たっても硬直解除を 37F 基準へ揃え、
	-- 最速3撃目（40F）に対して硬直明けガードが確実に 5F 以内（ジャストガード）になるよう補正する（背後よろけ時は適用しない）
	if hitKey == "Slash2" and not isCounterHit and reactionKey ~= "Stagger" and hitActiveOffset and hitActiveOffset > 0 then
		appliedStunDuration = math.max(12 / FRAME_RATE, appliedStunDuration - hitActiveOffset)
	end
	local knockbackDuration = reactionCfg.KNOCKBACK_DURATION / FRAME_RATE
	-- ふっとび（仰向け／うつ伏せ）・背後よろけ（Stagger）は攻撃側HRP→被弾側HRPの直線方向（pushDir）を基準に押し出す
	local appliedPushDir = if reactionKey == "Blowback" or reactionKey == "BlowbackProne" or reactionKey == "Stagger"
		then pushDir
		else hitPushDir

	if finalDamage > 0 then
		lastHitDirection[targetModel] = appliedPushDir
		targetHumanoid:TakeDamage(finalDamage)
		if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
			npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + finalDamage
		end
	end

	local targetAlive = targetHumanoid.Health > 0
	if targetAlive and reactionKey == "FaceCrumple" then
		-- 蹴り・パリィによるひるみ発生時：90F のハートブレイク状態を付与
		setHeartbreakState(targetModel, true, appliedStunDuration)
	else
		-- ひるみ中の追撃・ブレイクショット・死亡時はハートブレイク状態を即時解除
		setHeartbreakState(targetModel, false)
	end

	-- 吹っ飛びダウン（Blowback / BlowbackProne）発生時：倒れてから立ち上がり完了（行動可能になる硬直終了 87F）まで無敵にする
	if targetAlive and (reactionKey == "Blowback" or reactionKey == "BlowbackProne") then
		setKnockdownInvincibility(targetModel, appliedStunDuration)
	elseif not targetAlive then
		setKnockdownInvincibility(targetModel, 0)
	end

	-- 吹っ飛び姿勢の向き合わせ：
	-- ・正面被弾（Blowback）：攻撃側方向へ向け、確実に「仰向け」姿勢で後方12スタッド吹き飛ばす
	-- ・背面被弾（BlowbackProne）：吹き飛び方向（背中が攻撃側）へ向け、確実に「うつ伏せ」姿勢で前方12スタッド吹き飛ばす
	if targetAlive and targetRoot and targetRoot:IsA("BasePart") and pushDir.Magnitude > 1e-4 then
		if reactionKey == "Blowback" then
			targetRoot.CFrame = CFrame.lookAt(targetRoot.Position, targetRoot.Position - pushDir)
		elseif reactionKey == "BlowbackProne" then
			targetRoot.CFrame = CFrame.lookAt(targetRoot.Position, targetRoot.Position + pushDir)
		end
	end

	if targetPlayer then
		if targetAlive then
			applyStunToPlayer(
				targetPlayer,
				targetModel,
				reactionKey,
				appliedStunDuration,
				appliedPushDir,
				reactionCfg.KNOCKBACK_SPEED,
				knockbackDuration,
				"HitReact"
			)
			-- NPC の攻撃ヒットを NPC AI 側へ通知する（蹴り・パリィでひるみさせた→ブレイクショット/3連撃追撃、剣撃→ヒット確認分岐）
			if not attackerPlayer then
				if (attackKind == "Kick" or attackKind == "Parry") and reactionKey == "FaceCrumple" then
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
			-- 10F ヒットストップ中にパリィ等で割り込まれた場合、遅延予約されていた弾かれモーションを無効化する
			npcJustRecoilTokens[targetModel] = (npcJustRecoilTokens[targetModel] or 0) + 1
			CombatNpcAI.onStunned(targetModel, appliedStunDuration, hitKey)
			onAutoGuardDummyStunned(targetModel, appliedStunDuration)
			if targetRoot and targetRoot:IsA("BasePart") then
				if reactionKey == "Stagger" then
					applyServerStaggerWalk(targetRoot, appliedPushDir)
				else
					applyServerKnockback(targetRoot, appliedPushDir, reactionCfg.KNOCKBACK_SPEED, knockbackDuration)
				end
			end
			playNpcHitReaction(targetModel, targetHumanoid, reactionKey, appliedStunDuration)
		end
	end

	-- スラッシュスキルがヒットした瞬間、突進移動を即時停止させる（すり抜け防止）
	if hitKey == "SlashSkill" then
		if attackerPlayer then
			combatActionEvent:FireClient(attackerPlayer, "StopSkillLunge")
		else
			CombatNpcAI.onNpcSlashSkillContact(attackerChar)
		end
	end

	-- 対象剣撃（通常3連撃・ダッシュ攻撃・ジャンプ斬り）ヒット時、通常ヒットで連続ヒットしない解禁タイミングから E キースキルキャンセルを許可
	-- ・Slash1 / Slash2：連撃の CANCEL_TIME（21F / 20F）から解禁（Slash2 通常ヒット 37F 明けに対し 40F 到達＝+3F で JG 可）
	-- ・DashThrust：ヒット後 14F から解禁 / Slash3・DashSweep・DashUppercut・JumpSlash：ヒット後 18F から解禁
	if attackerPlayer and SKILL_CANCEL_ELIGIBLE_HIT_KEYS[hitKey] then
		local attackerState = combatStates[attackerPlayer]
		if attackerState then
			local nowSec = os.clock()
			local skillCfg = CombatConfig.SLASH_SKILL
			local startDelay: number
			if hitKey == "Slash1" or hitKey == "Slash2" then
				startDelay = math.max(0, attackerState.canChainAt - nowSec)
			elseif hitKey == "DashThrust" then
				startDelay = skillCfg.SKILL_CANCEL_MEDIUM_HIT_DELAY / FRAME_RATE
			else
				startDelay = skillCfg.SKILL_CANCEL_LARGE_HIT_DELAY / FRAME_RATE
			end
			local remainAfterStart = math.max(0, attackerState.currentAttackEndAt - (nowSec + startDelay))
			local graceSec = skillCfg.SKILL_CANCEL_HIT_GRACE / FRAME_RATE
			grantSkillCancelWindow(attackerPlayer, startDelay, remainAfterStart + graceSec)
		end
	end

	-- 背面ヒットで「よろけ」を発生させた場合、永久よろけコンボ防止のため攻撃側が自動で素早く吹っ飛び追撃（回転斬り上げ）を行う
	if targetAlive and reactionKey == "Stagger" then
		if attackerPlayer then
			schedulePlayerBackFollowup(attackerPlayer, attackerChar, targetModel)
		else
			CombatNpcAI.onNpcBackStaggerLanded(attackerChar, targetModel)
		end
	end

	local hitKind = if hitKey == "BreakShot"
		then "BreakShot"
		elseif hitKey == "Parry" then "Parry"
		elseif hitKey == "BackFollowup" then "BackFollowup"
		elseif reactionKey == "Stagger" then "BackStagger"
		elseif guardBroken then "GuardBreak"
		elseif isCounterHit then "CounterHit"
		else "Hit"
	combatActionEvent:FireAllClients("HitEffect", targetModel, finalDamage, reactionKey, hitKind, attackKind)
end

startActiveHitbox = function(attackerPlayer: Player, attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local isKickAttack = (hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick")
	local scale = if timeScale and timeScale > 0 then timeScale else 1
	local activeStart = hitCfg.ACTIVE_START / (FRAME_RATE * scale)
	local activeEnd = hitCfg.ACTIVE_END / (FRAME_RATE * scale)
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
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, hitKey, elapsed - activeStart)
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

-- ジャンプ斬り専用ヒット判定（攻撃側 HRP が相手頭部高さ付近に来る 50F/3.6≒14F で発生し、未着地ホールド落下中〜着地後 LAND_ACTIVE_FRAMES まで継続）
local function startJumpSlashHitbox(attackerPlayer: Player, attackerChar: Model, attackToken: number)
	local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
	local hitCfg = CombatConfig.getHitboxConfig(jumpCfg.HIT_KEY)
	local airSpeed = if jumpCfg.AIR_PLAYBACK_SPEED > 0 then jumpCfg.AIR_PLAYBACK_SPEED else 1
	local activeStartSec = hitCfg.ACTIVE_START / (FRAME_RATE * airSpeed)
	local landActiveSec = jumpCfg.LAND_ACTIVE_FRAMES / FRAME_RATE
	local maxAirSec = jumpCfg.MAX_AIR_DURATION / FRAME_RATE
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false
	local overlapParams = OverlapParams.new()
	local conn: RBXScriptConnection? = nil

	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	conn = RunService.Heartbeat:Connect(function()
		local state = combatStates[attackerPlayer]
		local now = os.clock()
		local elapsed = now - startTime
		local attackerHum: Humanoid?
		local attackerRoot: Instance?
		local isActive: boolean
		local boxCF: CFrame
		local parts: { BasePart }

		if not state or state.attackToken ~= attackToken or not state.isJumpSlashing or not attackerChar.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end

		attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			if conn then
				conn:Disconnect()
			end
			return
		end

		if state.jumpSlashLanded then
			if (now - state.jumpSlashLandedAt) > landActiveSec then
				if conn then
					conn:Disconnect()
				end
				return
			end
			isActive = true
		else
			if elapsed > maxAirSec then
				if conn then
					conn:Disconnect()
				end
				return
			end
			isActive = (elapsed >= activeStartSec)
		end

		if not isActive then
			return
		end

		boxCF = attackerRoot.CFrame * hitCfg.HITBOX_OFFSET
		if not debugShown then
			debugShown = true
			spawnDebugHitboxVisual(boxCF, hitCfg.HITBOX_SIZE)
		end

		parts = workspace:GetPartBoundsInBox(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			local targetHum: Humanoid?
			local latest: PlayerCombatState?
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end

			targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				hitTargets[model] = true
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, jumpCfg.HIT_KEY)
				latest = combatStates[attackerPlayer]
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

-- ブレイクショット専用ヒット判定（ロックオン対象へガード不能・無敵貫通で確実に命中させる）
local function startBreakShotHitbox(attackerPlayer: Player, attackerChar: Model, lockedTarget: Model, attackToken: number)
	local hitCfg = CombatConfig.getHitboxConfig("BreakShot")
	local breakCfg = CombatConfig.BREAK_SHOT
	local activeStart = hitCfg.ACTIVE_START / FRAME_RATE
	local activeEnd = hitCfg.ACTIVE_END / FRAME_RATE
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false
	local overlapParams = OverlapParams.new()
	local conn: RBXScriptConnection? = nil

	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	conn = RunService.Heartbeat:Connect(function()
		local state = combatStates[attackerPlayer]
		local attackerHum: Humanoid?
		local attackerRoot: Instance?
		local elapsed: number
		local boxCF: CFrame
		local parts: { BasePart }

		if not state or state.attackToken ~= attackToken or not attackerChar.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end

		attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			if conn then
				conn:Disconnect()
			end
			return
		end

		elapsed = os.clock() - startTime
		if elapsed > activeEnd then
			if conn then
				conn:Disconnect()
			end
			return
		end
		if elapsed < activeStart then
			return
		end

		boxCF = attackerRoot.CFrame * hitCfg.HITBOX_OFFSET
		if not debugShown then
			debugShown = true
			spawnDebugHitboxVisual(boxCF, hitCfg.HITBOX_SIZE)
		end

		-- まずロックオン対象が射程内・生存中であればガード不能・無敵貫通で確実に命中させる
		if lockedTarget.Parent and not hitTargets[lockedTarget] then
			local targetHum = lockedTarget:FindFirstChildOfClass("Humanoid")
			local targetRoot = lockedTarget:FindFirstChild("HumanoidRootPart") or lockedTarget.PrimaryPart
			if targetHum and targetHum.Health > 0 and targetRoot and targetRoot:IsA("BasePart") then
				local dist = (Vector3.new(
					targetRoot.Position.X - attackerRoot.Position.X,
					0,
					targetRoot.Position.Z - attackerRoot.Position.Z
				)).Magnitude
				if dist <= breakCfg.MAX_RANGE + 5.0 then
					hitTargets[lockedTarget] = true
					applyHitToTarget(attackerPlayer, attackerChar, lockedTarget, targetHum, hitCfg, "BreakShot")
				end
			end
		end

		parts = workspace:GetPartBoundsInBox(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				hitTargets[model] = true
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, "BreakShot")
			end
		end
	end)
end

-- 戦闘 NPC の剣撃・蹴り用サーバー権威当たり判定（プレイヤーに対して判定）
local function startNpcActiveHitbox(attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local isKickAttack = (hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick")
	local scale = if timeScale and timeScale > 0 then timeScale else 1
	local activeStart = hitCfg.ACTIVE_START / (FRAME_RATE * scale)
	local activeEnd = hitCfg.ACTIVE_END / (FRAME_RATE * scale)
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
				applyHitToTarget(nil, attackerChar, model, targetHum, hitCfg, hitKey, elapsed - activeStart)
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

-- 戦闘 NPC のブレイクショット専用ヒット判定（ロックオン対象へガード不能・無敵貫通で命中させる）
local function startNpcBreakShotHitbox(attackerChar: Model, lockedTarget: Model, attackToken: number)
	local hitCfg = CombatConfig.getHitboxConfig("BreakShot")
	local breakCfg = CombatConfig.BREAK_SHOT
	local activeStart = hitCfg.ACTIVE_START / FRAME_RATE
	local activeEnd = hitCfg.ACTIVE_END / FRAME_RATE
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false
	local overlapParams = OverlapParams.new()
	local conn: RBXScriptConnection? = nil

	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	conn = RunService.Heartbeat:Connect(function()
		local attackerHum: Humanoid?
		local attackerRoot: Instance?
		local elapsed: number
		local boxCF: CFrame
		local parts: { BasePart }

		if CombatNpcAI.getAttackToken(attackerChar) ~= attackToken or not attackerChar.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end

		attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			if conn then
				conn:Disconnect()
			end
			return
		end

		elapsed = os.clock() - startTime
		if elapsed > activeEnd then
			if conn then
				conn:Disconnect()
			end
			return
		end
		if elapsed < activeStart then
			return
		end

		boxCF = attackerRoot.CFrame * hitCfg.HITBOX_OFFSET
		if not debugShown then
			debugShown = true
			spawnDebugHitboxVisual(boxCF, hitCfg.HITBOX_SIZE)
		end

		if lockedTarget.Parent and not hitTargets[lockedTarget] and Players:GetPlayerFromCharacter(lockedTarget) then
			local targetHum = lockedTarget:FindFirstChildOfClass("Humanoid")
			local targetRoot = lockedTarget:FindFirstChild("HumanoidRootPart") or lockedTarget.PrimaryPart
			if targetHum and targetHum.Health > 0 and targetRoot and targetRoot:IsA("BasePart") then
				local dist = (Vector3.new(
					targetRoot.Position.X - attackerRoot.Position.X,
					0,
					targetRoot.Position.Z - attackerRoot.Position.Z
				)).Magnitude
				if dist <= breakCfg.MAX_RANGE + 5.0 then
					hitTargets[lockedTarget] = true
					applyHitToTarget(nil, attackerChar, lockedTarget, targetHum, hitCfg, "BreakShot")
				end
			end
		end

		parts = workspace:GetPartBoundsInBox(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			if not Players:GetPlayerFromCharacter(model) then
				continue
			end
			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				hitTargets[model] = true
				applyHitToTarget(nil, attackerChar, model, targetHum, hitCfg, "BreakShot")
			end
		end
	end)
end

-- 戦闘 NPC のジャンプ斬り専用ヒット判定（頂点から落下中 ACTIVE_START 以降〜着地後 LAND_ACTIVE_FRAMES まで継続）
local function startNpcJumpSlashHitbox(attackerChar: Model, attackToken: number)
	local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
	local hitCfg = CombatConfig.getHitboxConfig(jumpCfg.HIT_KEY)
	local airSpeed = if jumpCfg.AIR_PLAYBACK_SPEED > 0 then jumpCfg.AIR_PLAYBACK_SPEED else 1
	local activeStartSec = hitCfg.ACTIVE_START / (FRAME_RATE * airSpeed)
	local landActiveSec = jumpCfg.LAND_ACTIVE_FRAMES / FRAME_RATE
	local maxAirSec = jumpCfg.MAX_AIR_DURATION / FRAME_RATE
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false
	local overlapParams = OverlapParams.new()
	local conn: RBXScriptConnection? = nil

	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	conn = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local elapsed = now - startTime
		local attackerHum: Humanoid?
		local attackerRoot: Instance?
		local landedAt: number
		local isActive: boolean
		local boxCF: CFrame
		local parts: { BasePart }

		if CombatNpcAI.getAttackToken(attackerChar) ~= attackToken or not attackerChar.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end

		attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			if conn then
				conn:Disconnect()
			end
			return
		end

		landedAt = CombatNpcAI.getJumpSlashLandedAt(attackerChar)
		if landedAt > 0 then
			if (now - landedAt) > landActiveSec then
				if conn then
					conn:Disconnect()
				end
				return
			end
			isActive = true
		else
			if elapsed > maxAirSec then
				if conn then
					conn:Disconnect()
				end
				return
			end
			isActive = (elapsed >= activeStartSec)
		end

		if not isActive then
			return
		end

		boxCF = attackerRoot.CFrame * hitCfg.HITBOX_OFFSET
		if not debugShown then
			debugShown = true
			spawnDebugHitboxVisual(boxCF, hitCfg.HITBOX_SIZE)
		end

		parts = workspace:GetPartBoundsInBox(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			if not Players:GetPlayerFromCharacter(model) then
				continue
			end
			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				hitTargets[model] = true
				applyHitToTarget(nil, attackerChar, model, targetHum, hitCfg, jumpCfg.HIT_KEY)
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

-- 戦闘 NPC のガンシールド実体弾発射（他 NPC を除外してプレイヤーおよび地形へスイープ Raycast）
local function fireNpcRangedShot(attackerChar: Model, muzzlePos: Vector3, unitDir: Vector3)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local excludeList: { Instance } = { attackerChar }
	local rayParams = RaycastParams.new()

	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and child ~= attackerChar then
			if child:GetAttribute("IsCombatNPC") == true or child:GetAttribute("IsTrainingDummy") == true then
				table.insert(excludeList, child)
			end
		end
	end

	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = excludeList
	rayParams.IgnoreWater = true

	table.insert(activeServerBullets, {
		attackerPlayer = nil,
		attackerChar = attackerChar,
		position = muzzlePos,
		velocity = unitDir * rangedCfg.BULLET_SPEED,
		distanceTraveled = 0,
		maxRange = rangedCfg.MAX_RANGE,
		raycastParams = rayParams,
	})

	combatActionEvent:FireAllClients("NpcBulletFired", attackerChar, muzzlePos, unitDir)
end

CombatNpcAI.init({
	startNpcHitbox = startNpcActiveHitbox,
	startNpcBreakShotHitbox = startNpcBreakShotHitbox,
	startNpcJumpSlashHitbox = startNpcJumpSlashHitbox,
	fireNpcRangedShot = fireNpcRangedShot,
	setNpcSwordVisible = setCharacterSwordVisible,
	consumeHeartbreak = function(targetModel: Model)
		setHeartbreakState(targetModel, false)
	end,
	holdTargetForBreakShot = extendTargetStunForBreakShot,
	broadcastNpcSlash = function(npcModel: Model, step: number)
		combatActionEvent:FireAllClients("NpcSlash", npcModel, step)
	end,
	broadcastNpcDashAttack = function(npcModel: Model, dirKey: string)
		combatActionEvent:FireAllClients("NpcDashAttack", npcModel, dirKey)
	end,
	broadcastNpcBreakShot = function(npcModel: Model)
		combatActionEvent:FireAllClients("NpcBreakShot", npcModel)
	end,
	broadcastNpcSlashSkill = function(npcModel: Model)
		combatActionEvent:FireAllClients("NpcSlashSkill", npcModel)
	end,
	broadcastNpcJumpSlashStart = function(npcModel: Model)
		combatActionEvent:FireAllClients("NpcJumpSlashStart", npcModel)
	end,
	broadcastNpcJumpSlashLand = function(npcModel: Model)
		combatActionEvent:FireAllClients("NpcJumpSlashLand", npcModel)
	end,
	broadcastNpcDodge = function(npcModel: Model, invincibleDuration: number)
		combatActionEvent:FireAllClients("NpcDodge", npcModel, invincibleDuration)
	end,
	broadcastNpcDodgeEnd = function(npcModel: Model)
		combatActionEvent:FireAllClients("NpcDodgeEnd", npcModel)
	end,
	stopHitReaction = stopNpcHitReaction,
})

-- ヒットしたパーツから Humanoid を持つキャラクター Model を遡って取得する（装備・アクセサリー経由の命中も確実に検出）
local function findCharacterModelFromPart(part: BasePart): (Model?, Humanoid?)
	local current: Instance? = part
	while current and current ~= workspace do
		if current:IsA("Model") then
			local hum = current:FindFirstChildOfClass("Humanoid")
			if hum then
				return current, hum
			end
		end
		current = current.Parent
	end
	return nil, nil
end

-- 命中したパーツが頭部（Head または頭部アクセサリーの Handle 等）か判定する
local function isHeadshotPart(hitPart: BasePart, targetModel: Model): boolean
	local parentAcc: Instance?
	local headPart: Instance?

	if hitPart.Name == "Head" then
		return true
	end
	parentAcc = hitPart:FindFirstAncestorOfClass("Accessory")
	if parentAcc and parentAcc:IsDescendantOf(targetModel) then
		headPart = targetModel:FindFirstChild("Head")
		for _, d in parentAcc:GetDescendants() do
			if d:IsA("Weld") or d:IsA("WeldConstraint") then
				if (d.Part0 == headPart) or (d.Part1 == headPart) then
					return true
				end
			elseif d:IsA("Attachment") then
				local n = d.Name
				if n == "HatAttachment" or n == "HairAttachment" or n == "FaceFrontAttachment" or n == "FaceCenterAttachment" then
					return true
				end
			end
		end
	end
	return false
end

-- サーバー権威の銃弾ヒット処理（ダメージ 7〜9・ヘッドショット 1.5 倍・距離減衰・正面盾ガード・ドッジ無敵・やられ硬直なし・死亡／NPC 連携）
local function applyServerBulletHit(
	attackerPlayer: Player?,
	attackerChar: Model,
	hitPart: BasePart,
	hitPos: Vector3,
	hitNormal: Vector3,
	bulletDir: Vector3,
	travelDistance: number
)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local guardCfg = CombatConfig.GUARD_SETTINGS
	local targetModel, targetHumanoid = findCharacterModelFromPart(hitPart)

	if not targetModel or not targetHumanoid or targetModel == attackerChar then
		combatActionEvent:FireAllClients("BulletHitEffect", hitPos, hitNormal, "World", nil, 0)
		return
	end

	-- NPC 発射弾はプレイヤーのみダメージ対象とする（他のダミー／NPC への誤射を防止）
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if not attackerPlayer and not targetPlayer then
		return
	end

	if targetHumanoid.Health <= 0 then
		return
	end

	-- 1. 立ち上がり無敵中・ドッジ無敵中は回避扱い
	if isTargetKnockdownInvincible(targetModel) or isTargetInvincible(targetModel) then
		combatActionEvent:FireAllClients("BulletHitEffect", hitPos, hitNormal, "Dodged", targetModel, 0)
		return
	end

	-- 2. 基本ダメージ（7〜9）＋距離減衰＋ヘッドショット倍率
	local baseDamage = math.random(rangedCfg.MIN_DAMAGE, rangedCfg.MAX_DAMAGE)
	local distMult = 1.0
	if travelDistance > rangedCfg.FALLOFF_START_DISTANCE then
		local span = math.max(1, rangedCfg.MAX_RANGE - rangedCfg.FALLOFF_START_DISTANCE)
		local t = math.clamp((travelDistance - rangedCfg.FALLOFF_START_DISTANCE) / span, 0, 1)
		distMult = 1.0 + (rangedCfg.MIN_DAMAGE_MULTIPLIER - 1.0) * t
	end
	local isHeadshot = isHeadshotPart(hitPart, targetModel)
	local hsMult = if isHeadshot then rangedCfg.HEADSHOT_MULTIPLIER else 1.0
	local rawDamage = baseDamage * distMult * hsMult
	local finalDamage = math.max(1, math.floor(rawDamage + 0.5))

	-- 3. 正面の盾ガード判定（銃撃ガードによる弾かれ硬直・ガード長硬直は発生させない）
	local targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	local flatDir = Vector3.new(bulletDir.X, 0, bulletDir.Z)
	local pushDir = if flatDir.Magnitude > 1e-4 then flatDir.Unit else Vector3.new(0, 0, -1)
	if targetModel:GetAttribute("IsGuarding") == true and targetRoot and targetRoot:IsA("BasePart") then
		local targetLook = Vector3.new(targetRoot.CFrame.LookVector.X, 0, targetRoot.CFrame.LookVector.Z)
		if targetLook.Magnitude > 1e-4 and targetLook.Unit:Dot(-pushDir) >= guardCfg.GUARD_ANGLE_DOT then
			local blockedDamage = math.floor(rawDamage * rangedCfg.SHIELD_BLOCK_DAMAGE_MULTIPLIER + 0.5)
			if blockedDamage > 0 then
				lastHitDirection[targetModel] = pushDir
				targetHumanoid:TakeDamage(blockedDamage)
				if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
					npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + blockedDamage
				end
			end
			if attackerPlayer and targetModel:GetAttribute("IsCombatNPC") == true then
				CombatNpcAI.notifyPlayerHitNpc(targetModel)
			end
			combatActionEvent:FireAllClients("BulletHitEffect", hitPos, hitNormal, "Blocked", targetModel, blockedDamage)
			return
		end
	end

	-- 4. 通常ヒット／ヘッドショット適用（やられ硬直・ノックバックなし、死亡時はラグドール方向を設定）
	lastHitDirection[targetModel] = pushDir
	targetHumanoid:TakeDamage(finalDamage)
	if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
		npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + finalDamage
	end

	if targetHumanoid.Health > 0 then
		onAutoGuardDummyBulletHit(targetModel)
	end
	if attackerPlayer and targetModel:GetAttribute("IsCombatNPC") == true then
		CombatNpcAI.notifyPlayerHitNpc(targetModel)
	end

	local hitKind = if isHeadshot then "Headshot" else "Hit"
	combatActionEvent:FireAllClients("BulletHitEffect", hitPos, hitNormal, hitKind, targetModel, finalDamage)
end

-- サーバー側の残弾自動回復（射撃モード限定：120F 未射撃 → 15F ごとに 1 発回復）＆実体弾スイープ衝突判定
RunService.Heartbeat:Connect(function(dt: number)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local maxAmmo = rangedCfg.MAX_AMMO
	local regenDelaySec = rangedCfg.AMMO_REGEN_DELAY / FRAME_RATE
	local regenIntervalSec = rangedCfg.AMMO_REGEN_INTERVAL / FRAME_RATE
	local gravity = rangedCfg.BULLET_GRAVITY
	local i = #activeServerBullets

	-- 1. 残弾自動回復（射撃モード滞在中の未射撃時間のみカウント）
	for player, state in pairs(combatStates) do
		if not player.Parent then
			continue
		end
		local hum = getHumanoid(player)
		local alive = (hum ~= nil and hum.Health > 0)
		local loggedIn = (player:GetAttribute("IsLoggedIn") == true)

		if loggedIn and alive and state.isRangedMode and state.ammo < maxAmmo then
			state.rangedIdleTime += dt
			if state.rangedIdleTime >= regenDelaySec then
				local changed = false
				if not state.isAmmoRegening then
					state.isAmmoRegening = true
					changed = true
				end
				state.ammoRegenAccum += dt
				while state.ammoRegenAccum >= regenIntervalSec and state.ammo < maxAmmo do
					state.ammoRegenAccum -= regenIntervalSec
					state.ammo += 1
					changed = true
				end
				if state.ammo >= maxAmmo then
					state.ammo = maxAmmo
					state.rangedIdleTime = 0
					state.ammoRegenAccum = 0
					state.isAmmoRegening = false
					changed = true
				end
				if changed then
					syncPlayerAmmoAttributes(player, state)
				end
			end
		elseif state.isAmmoRegening then
			state.isAmmoRegening = false
			state.ammoRegenAccum = 0
			syncPlayerAmmoAttributes(player, state)
		end
	end

	-- 2. 実体弾プロジェクタイルのスイープ Raycast 更新
	while i >= 1 do
		local bullet = activeServerBullets[i]
		local prevPos = bullet.position
		local vel = bullet.velocity
		local stepVec: Vector3
		local stepDist: number
		local result: RaycastResult?

		if (bullet.attackerPlayer and not bullet.attackerPlayer.Parent) or not bullet.attackerChar.Parent then
			table.remove(activeServerBullets, i)
			i -= 1
			continue
		end

		if gravity ~= 0 then
			vel = vel + Vector3.new(0, -gravity * dt, 0)
			bullet.velocity = vel
		end

		stepVec = vel * dt
		stepDist = stepVec.Magnitude
		if stepDist <= 1e-5 then
			i -= 1
			continue
		end

		-- 最大射程を超過するステップは射程端で打ち切る
		local remainingRange = bullet.maxRange - bullet.distanceTraveled
		if remainingRange <= 0 then
			table.remove(activeServerBullets, i)
			i -= 1
			continue
		end
		if stepDist > remainingRange then
			stepVec = stepVec.Unit * remainingRange
			stepDist = remainingRange
		end

		result = workspace:Raycast(prevPos, stepVec, bullet.raycastParams)
		if result then
			local hitDist = bullet.distanceTraveled + (result.Position - prevPos).Magnitude
			applyServerBulletHit(
				bullet.attackerPlayer,
				bullet.attackerChar,
				result.Instance,
				result.Position,
				result.Normal,
				stepVec.Unit,
				hitDist
			)
			table.remove(activeServerBullets, i)
		else
			bullet.position = prevPos + stepVec
			bullet.distanceTraveled += stepDist
			if bullet.distanceTraveled >= bullet.maxRange then
				table.remove(activeServerBullets, i)
			end
		end

		i -= 1
	end
end)

local function setupPlayer(player: Player)
	local maxAmmo = CombatConfig.RANGED_COMBAT.MAX_AMMO
	combatStates[player] = {
		isGuarding = false,
		holdingGuard = false,
		isGunShieldStance = false,
		isRangedMode = false,
		isSniperAiming = false,
		isSlashing = false,
		isJumpSlashing = false,
		isBreakShotting = false,
		isSlashSkilling = false,
		jumpSlashLanded = false,
		jumpSlashLandedAt = 0,
		isKicking = false,
		isParrying = false,
		isDodging = false,
		isSprinting = false,
		isStunned = false,
		isRecoilStunned = false,
		isGuardStunned = false,
		comboStep = 0,
		attackToken = 0,
		stunToken = 0,
		guardStunToken = 0,
		dodgeToken = 0,
		lastAttackStartTime = 0,
		slashWindowEndAt = 0,
		slashDodgeCancelStartAt = 0,
		slashDodgeCancelUntil = 0,
		parryWindowUntil = 0,
		justGuardForceSlashUntil = 0,
		dodgeEndAt = 0,
		invincibleUntil = 0,
		dodgeCooldownUntil = 0,
		canChainAt = 0,
		comboResetAt = 0,
		finishCooldownUntil = 0,
		currentAttackEndAt = 0,
		slashSkillCooldownUntil = 0,
		skillCancelStartAt = 0,
		skillCancelUntil = 0,
		ammo = maxAmmo,
		lastShotTime = 0,
		rangedIdleTime = 0,
		ammoRegenAccum = 0,
		isAmmoRegening = false,
		baseWalkSpeed = CombatConfig.DEFAULT_WALK_SPEED,
		baseJumpPower = 50,
		baseJumpHeight = 7.2,
	}
	syncPlayerAmmoAttributes(player, combatStates[player])
	syncSlashSkillCooldownAttributes(player, 0)

	player.CharacterAdded:Connect(function(character: Model)
		local state = combatStates[player]
		if state then
			state.isGuarding = false
			state.holdingGuard = false
			state.isGunShieldStance = false
			state.isSniperAiming = false
			state.isSlashing = false
			state.isJumpSlashing = false
			state.isBreakShotting = false
			state.isSlashSkilling = false
			state.jumpSlashLanded = false
			state.jumpSlashLandedAt = 0
			state.isKicking = false
			state.isParrying = false
			state.isDodging = false
			state.isSprinting = false
			state.isStunned = false
			state.isRecoilStunned = false
			state.isGuardStunned = false
			state.comboStep = 0
			state.attackToken += 1
			state.stunToken += 1
			state.guardStunToken += 1
			state.dodgeToken += 1
			state.lastAttackStartTime = 0
			state.slashWindowEndAt = 0
			state.slashDodgeCancelStartAt = 0
			state.slashDodgeCancelUntil = 0
			state.parryWindowUntil = 0
			state.justGuardForceSlashUntil = 0
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			state.dodgeCooldownUntil = 0
			state.canChainAt = 0
			state.comboResetAt = 0
			state.finishCooldownUntil = 0
			state.currentAttackEndAt = 0
			state.slashSkillCooldownUntil = 0
			state.skillCancelStartAt = 0
			state.skillCancelUntil = 0
			state.ammo = CombatConfig.RANGED_COMBAT.MAX_AMMO
			state.lastShotTime = 0
			state.rangedIdleTime = 0
			state.ammoRegenAccum = 0
			state.isAmmoRegening = false
			syncPlayerAmmoAttributes(player, state)
			syncSlashSkillCooldownAttributes(player, 0)
		end
		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsGunShieldStance", false)
		character:SetAttribute("IsRangedMode", if state then state.isRangedMode else false)
		character:SetAttribute("IsSniperAiming", false)
		character:SetAttribute("GunShieldAimPitch", 0)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsKnockdownInvincible", false)
		character:SetAttribute("IsStunned", false)
		character:SetAttribute("IsGuardStunned", false)
		character:SetAttribute("IsHeartbreak", false)
		character:SetAttribute("ComboStep", 0)

		character.ChildAdded:Connect(function(child: Instance)
			if child.Name == "EquippedMedievalSword" then
				local latestState = combatStates[player]
				if latestState and latestState.isGunShieldStance then
					setCharacterSwordVisible(character, false)
				end
			end
		end)

		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.MaxHealth = CombatConfig.DEFAULT_MAX_HEALTH
			humanoid.Health = CombatConfig.DEFAULT_MAX_HEALTH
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
					state.isGunShieldStance = false
					state.isSniperAiming = false
					state.isSlashing = false
					state.isJumpSlashing = false
					state.isBreakShotting = false
					state.isSlashSkilling = false
					state.jumpSlashLanded = false
					state.jumpSlashLandedAt = 0
					state.isKicking = false
					state.isParrying = false
					state.isDodging = false
					state.isSprinting = false
					state.isStunned = false
					state.isRecoilStunned = false
					state.isGuardStunned = false
					state.slashWindowEndAt = 0
					state.slashDodgeCancelStartAt = 0
					state.slashDodgeCancelUntil = 0
					state.parryWindowUntil = 0
					state.justGuardForceSlashUntil = 0
					state.dodgeEndAt = 0
					state.invincibleUntil = 0
					state.dodgeCooldownUntil = 0
					state.comboStep = 0
					state.attackToken += 1
					state.stunToken += 1
					state.guardStunToken += 1
					state.dodgeToken += 1
					state.rangedIdleTime = 0
					state.ammoRegenAccum = 0
					state.isAmmoRegening = false
					state.skillCancelStartAt = 0
					state.skillCancelUntil = 0
					state.currentAttackEndAt = 0
					syncPlayerAmmoAttributes(player, state)
				end
				character:SetAttribute("IsDodging", false)
				character:SetAttribute("IsJumpSlashing", false)
				character:SetAttribute("IsSlashSkilling", false)
				character:SetAttribute("IsGunShieldStance", false)
				character:SetAttribute("IsSniperAiming", false)
				character:SetAttribute("GunShieldAimPitch", 0)
				character:SetAttribute("IsSprinting", false)
				character:SetAttribute("IsInvincible", false)
				setCharacterSwordVisible(character, true)
				setHeartbreakState(character, false)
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

combatActionEvent.OnServerEvent:Connect(function(player: Player, action: unknown, requestedStep: unknown, extraArg: unknown)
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
		if canEnterGuard(state) then
			setGuarding(player, true)
		end
		return
	elseif action == "GuardEnd" then
		state.holdingGuard = false
		setGuarding(player, false)
		return
	elseif action == "RangedModeStart" then
		setRangedMode(player, true)
		return
	elseif action == "RangedModeEnd" then
		setRangedMode(player, false)
		return
	elseif action == "GunShieldStanceStart" then
		setGunShieldStance(player, true)
		return
	elseif action == "GunShieldStanceEnd" then
		setGunShieldStance(player, false)
		return
	elseif action == "SniperAimStart" then
		setSniperAiming(player, true)
		return
	elseif action == "SniperAimEnd" then
		setSniperAiming(player, false)
		return
	elseif action == "GunShieldPitch" then
		if typeof(requestedStep) == "number" and state.isGunShieldStance then
			local stanceCfg = CombatConfig.GUN_SHIELD_STANCE
			local maxUp = math.rad(stanceCfg.MAX_PITCH_UP_DEG)
			local maxDown = math.rad(stanceCfg.MAX_PITCH_DOWN_DEG)
			local clamped = math.clamp(requestedStep, -maxDown, maxUp)
			character:SetAttribute("GunShieldAimPitch", clamped)
		end
		return
	elseif action == "SprintStart" then
		if
			state.isStunned
			or state.isGuardStunned
			or state.isSlashing
			or state.isKicking
			or state.isParrying
			or state.isDodging
			or state.isGuarding
			or state.isSniperAiming
			or player:GetAttribute("IsBurnout") == true
		then
			return
		end
		state.isSprinting = true
		character:SetAttribute("IsSprinting", true)
		updateMovementStats(player)
		return
	elseif action == "SprintEnd" then
		if state.isSprinting then
			state.isSprinting = false
			state.dodgeCooldownUntil = math.max(state.dodgeCooldownUntil, os.clock() + CombatConfig.DODGE_SETTINGS.COOLDOWN / FRAME_RATE)
			character:SetAttribute("IsSprinting", false)
			updateMovementStats(player)
		end
		return
	end
	local now = os.clock()
	local latencyMargin = 3 / FRAME_RATE
	local canCancelRecoilWithDodge = (action == "Dodge")
		and state.isStunned
		and state.isRecoilStunned
		and state.slashDodgeCancelUntil > 0
		and now <= state.slashDodgeCancelUntil + latencyMargin
	local canCancelRecoilWithSkill = (action == "SlashSkill")
		and state.isStunned
		and state.isRecoilStunned
		and state.skillCancelUntil > 0
		and now <= state.skillCancelUntil + latencyMargin

	if state.isStunned and not canCancelRecoilWithDodge and not canCancelRecoilWithSkill then
		return
	end

	if action == "Dodge" then
		local canCancelSlash = state.isSlashing
			and state.slashDodgeCancelUntil > 0
			and now + latencyMargin >= state.slashDodgeCancelStartAt
			and now <= state.slashDodgeCancelUntil + latencyMargin

		if state.isDodging or state.isSprinting or state.isJumpSlashing or state.isKicking or state.isParrying or state.isGuardStunned then
			return
		end
		if state.isSlashing and not canCancelSlash then
			return
		end
		if player:GetAttribute("IsBurnout") == true then
			return
		end
		if now + latencyMargin < state.dodgeCooldownUntil then
			return
		end

		local dodgeCfg = CombatConfig.DODGE_SETTINGS
		local dodgeDuration = CombatConfig.getDodgeDuration()
		local invincibleDuration = dodgeCfg.INVINCIBLE_DURATION / FRAME_RATE
		if canCancelSlash or canCancelRecoilWithDodge then
			-- 通常3連撃の剣撃モーション・ガード弾かれ硬直を即座にキャンセルしてドッジへ移行する
			state.attackToken += 1
			state.stunToken += 1
			state.isSlashing = false
			state.isStunned = false
			state.isRecoilStunned = false
			state.slashWindowEndAt = 0
			state.slashDodgeCancelStartAt = 0
			state.slashDodgeCancelUntil = 0
			character:SetAttribute("IsSlashing", false)
			character:SetAttribute("IsStunned", false)
		end
		state.dodgeToken += 1
		local myDodgeToken = state.dodgeToken
		state.isGuarding = false
		state.isDodging = true
		state.dodgeEndAt = now + dodgeDuration
		state.invincibleUntil = now + invincibleDuration
		state.dodgeCooldownUntil = now + dodgeCfg.COOLDOWN / FRAME_RATE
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
				latest.dodgeEndAt = 0
				if character.Parent then
					character:SetAttribute("IsDodging", false)
				end
				tryResumeHeldGuard(player)
			end
		end)

		task.delay(invincibleDuration, function()
			local latest = combatStates[player]
			if latest and latest.dodgeToken == myDodgeToken then
				if character.Parent then
					character:SetAttribute("IsInvincible", false)
				end
			end
		end)
		return
	end

	if action == "DashAttack" then
		-- ドッジ（ダッシュ）中のみ受付可能。ダッシュ攻撃へ転換した瞬間にドッジ無敵を即時解除する
		local dirKey: string
		local dashCfg: CombatConfig.DashAttackConfig
		local hitCfg: CombatConfig.AttackHitboxConfig
		local moveLockDuration: number
		local currentToken: number

		if state.isSlashing or state.isKicking or state.isParrying or state.isGuardStunned then
			return
		end
		if not state.isDodging and now > state.dodgeEndAt + latencyMargin then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end

		dirKey = if typeof(requestedStep) == "string" then requestedStep else "Forward"
		dashCfg = CombatConfig.getDashAttackConfig(dirKey)
		hitCfg = CombatConfig.getHitboxConfig(dashCfg.HIT_KEY)
		moveLockDuration = CombatConfig.getDashAttackMoveLockDuration(dirKey)

		-- ドッジ状態および無敵を即座に終了させる
		state.dodgeToken += 1
		state.isDodging = false
		state.dodgeEndAt = 0
		state.invincibleUntil = 0

		state.attackToken += 1
		currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = true
		state.isKicking = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + dashCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, dashCfg.HIT_KEY, currentToken)
		CombatNpcAI.onPlayerAttackStarted(character, "DashAttack")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "DashAttack", player, dirKey)
			end
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				currentState.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
		return
	end

	if action == "Parry" then
		-- ジャストガード成功後 5F 以内の左クリックで発動（ガード硬直・ガード状態を即キャンセルし、ガード不能＋ひるみ＋剣撃中にもヒット可能）
		local parryLatencyMargin = 6 / FRAME_RATE
		local parryCfg: CombatConfig.ParryAttackConfig
		local moveLockDuration: number
		local currentToken: number

		if state.isSlashing or state.isKicking or state.isParrying or state.isDodging then
			return
		end
		if state.parryWindowUntil <= 0 or now > state.parryWindowUntil + parryLatencyMargin then
			return
		end

		parryCfg = CombatConfig.PARRY_ATTACK
		moveLockDuration = CombatConfig.getParryMoveLockDuration()

		-- ガード硬直およびガード状態を即座にキャンセルしてパリィを発動
		state.guardStunToken += 1
		state.isGuardStunned = false
		state.parryWindowUntil = 0
		state.justGuardForceSlashUntil = 0

		state.attackToken += 1
		currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isKicking = false
		state.isParrying = true
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + parryCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsGuardStunned", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", true)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, parryCfg.HIT_KEY, currentToken, parryCfg.PLAYBACK_SPEED)

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "Parry", player)
			end
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isParrying = false
				if character.Parent then
					character:SetAttribute("IsParrying", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
		return
	end

	if action == "JumpSlashStart" then
		-- ジャンプ上昇中の左クリック予約後、最高高度（頂点）到達で発動するジャンプ斬り（通常ジャンプ軌道を維持）
		local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
		local maxAirSec = jumpCfg.MAX_AIR_DURATION / FRAME_RATE
		local currentToken: number

		if state.isGuarding or state.isSlashing or state.isJumpSlashing or state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.isSprinting = false
		state.isJumpSlashing = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + maxAirSec
		state.currentAttackEndAt = now + maxAirSec
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0

		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsJumpSlashing", true)
		character:SetAttribute("ComboStep", 0)

		startJumpSlashHitbox(player, character, currentToken)
		CombatNpcAI.onPlayerAttackStarted(character, "JumpSlash")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "JumpSlashStart", player)
			end
		end

		-- 高所落下や地形引っかかり等で着地イベントが来ない場合の安全解除
		task.delay(maxAirSec, function()
			local latest = combatStates[player]
			if latest and latest.attackToken == currentToken and latest.isJumpSlashing and not latest.jumpSlashLanded then
				latest.isJumpSlashing = false
				latest.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsJumpSlashing", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
		return
	end

	if action == "JumpSlashLand" then
		-- ジャンプ斬り着地：着地攻撃判定を継続しつつ、58F→110F の着地フォロースルー（約 16F）を硬直として処理
		local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
		local landRecovery = CombatConfig.getJumpSlashLandRecoveryDuration()
		local currentToken: number

		if not state.isJumpSlashing or state.jumpSlashLanded then
			return
		end

		currentToken = state.attackToken
		state.jumpSlashLanded = true
		state.jumpSlashLandedAt = now
		state.isSlashing = true
		state.slashWindowEndAt = now + jumpCfg.LAND_ACTIVE_FRAMES / FRAME_RATE
		state.canChainAt = now + landRecovery
		state.currentAttackEndAt = now + landRecovery
		state.finishCooldownUntil = now + landRecovery + jumpCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsSlashing", true)
		updateMovementStats(player)

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "JumpSlashLand", player)
			end
		end

		task.delay(landRecovery, function()
			local latest = combatStates[player]
			if latest and latest.attackToken == currentToken then
				latest.isJumpSlashing = false
				latest.jumpSlashLanded = false
				latest.jumpSlashLandedAt = 0
				latest.isSlashing = false
				latest.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsJumpSlashing", false)
					character:SetAttribute("IsSlashing", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
		return
	end

	if action == "LandingSlash3" then
		-- ジャンプ下降中に左クリックされた場合、着地直後に 3 連斬りの 3 発目（回転水平斬り）を発動する
		local attackConfig: CombatConfig.ComboAttackConfig
		local hitConfig: CombatConfig.AttackHitboxConfig
		local moveLockDuration: number
		local currentToken: number

		if state.isGuarding or state.isSlashing or state.isJumpSlashing or state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end

		attackConfig = CombatConfig.getAttackConfig(3)
		hitConfig = CombatConfig.getHitboxConfig(attackConfig.HIT_KEY)
		moveLockDuration = CombatConfig.getMoveLockDuration(3)

		state.attackToken += 1
		currentToken = state.attackToken
		state.isSprinting = false
		state.comboStep = 3
		state.isSlashing = true
		state.isKicking = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitConfig.ACTIVE_END / FRAME_RATE
		state.slashDodgeCancelStartAt = now + hitConfig.ACTIVE_START / FRAME_RATE
		state.slashDodgeCancelUntil = now + (hitConfig.ACTIVE_END + CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES) / FRAME_RATE
		state.canChainAt = now + attackConfig.CANCEL_TIME / FRAME_RATE
		state.comboResetAt = state.canChainAt
		state.finishCooldownUntil = now + moveLockDuration + CombatConfig.COMBO_FINISH_COOLDOWN / FRAME_RATE

		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("ComboStep", 3)
		updateMovementStats(player)

		startActiveHitbox(player, character, attackConfig.HIT_KEY, currentToken)
		CombatNpcAI.notifyPlayerSlash3(character)

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "Slash", player, 3)
			end
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				currentState.slashWindowEndAt = 0
				currentState.slashDodgeCancelStartAt = 0
				currentState.slashDodgeCancelUntil = 0
				currentState.comboStep = 0
				currentState.comboResetAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					character:SetAttribute("ComboStep", 0)
				end
				tryResumeHeldGuard(player)
			end
		end)
		return
	end

	if action == "Slash" then
		local isForceSlashWindow = state.justGuardForceSlashUntil > 0
			and now <= state.justGuardForceSlashUntil + latencyMargin
		if (state.isGuarding and not isForceSlashWindow) or state.isJumpSlashing or state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end

		if state.isGuarding then
			state.isGuarding = false
			character:SetAttribute("IsGuarding", false)
			character:SetAttribute("GuardStartedAt", 0)
		end

		local nextStep = 1
		if state.comboStep > 0 and state.comboStep < CombatConfig.MAX_COMBO_STEP and now <= state.comboResetAt + latencyMargin then
			nextStep = state.comboStep + 1
		end
		-- 剣撃モーション中はディレイによる 1 撃目キャンセルを禁止し、最速チェインのみ許可する
		if state.isSlashing and nextStep == 1 then
			return
		end
		if typeof(requestedStep) == "number" and requestedStep == nextStep then
			nextStep = requestedStep
		end

		local attackConfig = CombatConfig.getAttackConfig(nextStep)
		local hitConfig = CombatConfig.getHitboxConfig(attackConfig.HIT_KEY)
		local moveLockDuration = CombatConfig.getMoveLockDuration(nextStep)

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isSprinting = false
		state.comboStep = nextStep
		state.isSlashing = true
		state.isKicking = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitConfig.ACTIVE_END / FRAME_RATE
		state.slashDodgeCancelStartAt = now + hitConfig.ACTIVE_START / FRAME_RATE
		state.slashDodgeCancelUntil = now + (hitConfig.ACTIVE_END + CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES) / FRAME_RATE
		state.canChainAt = now + attackConfig.CANCEL_TIME / FRAME_RATE
		state.currentAttackEndAt = now + moveLockDuration
		-- ディレイ入力禁止：先行入力の最速チェイン（CANCEL_TIME）のみ連撃可能
		state.comboResetAt = state.canChainAt

		if nextStep >= CombatConfig.MAX_COMBO_STEP then
			state.finishCooldownUntil = now + moveLockDuration + CombatConfig.COMBO_FINISH_COOLDOWN / FRAME_RATE
		else
			state.finishCooldownUntil = 0
		end

		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("ComboStep", nextStep)
		updateMovementStats(player)

		startActiveHitbox(player, character, attackConfig.HIT_KEY, currentToken)
		if nextStep == 3 then
			CombatNpcAI.notifyPlayerSlash3(character)
		else
			CombatNpcAI.onPlayerAttackStarted(character, "Slash")
		end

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
				currentState.slashDodgeCancelStartAt = 0
				currentState.slashDodgeCancelUntil = 0
				currentState.comboStep = 0
				currentState.comboResetAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					character:SetAttribute("ComboStep", 0)
				end
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "Kick" then
		if state.isSlashing or state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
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
		state.isSprinting = false
		state.isSlashing = false
		state.isKicking = true
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + kickCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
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
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "MmaKick" then
		-- 1撃目のあとに右クリック押下中＋左クリックで派生する2発目フィニッシュ（2連撃で終了）
		if state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.comboStep ~= 1 or now > state.comboResetAt + latencyMargin then
			return
		end

		local mmaCfg = CombatConfig.MMA_KICK_ATTACK
		local moveLockDuration = CombatConfig.getMmaKickMoveLockDuration()

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isKicking = true
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + mmaCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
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
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "SpinKick" then
		-- 剣2連撃のあとに右クリック押下中＋左クリックで派生する3発目フィニッシュ（飛び回し蹴り・3連撃で終了）
		if state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.comboStep ~= 2 or now > state.comboResetAt + latencyMargin then
			return
		end

		local spinCfg = CombatConfig.SPIN_KICK_ATTACK
		local moveLockDuration = CombatConfig.getSpinKickMoveLockDuration()

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isKicking = true
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + spinCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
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
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "FireShot" then
		-- 射撃モード（range / sniper）時のサーバー権威フルオート射撃処理
		local rangedCfg = CombatConfig.RANGED_COMBAT
		local fireIntervalSec = rangedCfg.FIRE_INTERVAL / FRAME_RATE
		local fireLatencyMargin = 1.5 / FRAME_RATE
		local attackerRoot = character:FindFirstChild("HumanoidRootPart")
		local validMuzzlePos: Vector3
		local unitDir: Vector3
		local rayParams: RaycastParams

		if not state.isRangedMode then
			return
		end
		if
			state.isStunned
			or state.isGuardStunned
			or state.isDodging
			or state.isSlashing
			or state.isJumpSlashing
			or state.isKicking
			or state.isParrying
			or state.isGuarding
		then
			return
		end
		if state.ammo < 1 then
			return
		end
		if now + fireLatencyMargin < state.lastShotTime + fireIntervalSec then
			return
		end
		if typeof(requestedStep) ~= "Vector3" or typeof(extraArg) ~= "Vector3" then
			return
		end
		if extraArg.Magnitude <= 1e-4 then
			return
		end
		if not attackerRoot or not attackerRoot:IsA("BasePart") then
			return
		end

		-- スプリント中に射撃した場合はスプリントを自動解除
		if state.isSprinting then
			state.isSprinting = false
			character:SetAttribute("IsSprinting", false)
			updateMovementStats(player)
		end

		unitDir = extraArg.Unit
		if (requestedStep - attackerRoot.Position).Magnitude <= rangedCfg.MAX_MUZZLE_ORIGIN_OFFSET then
			validMuzzlePos = requestedStep
		else
			validMuzzlePos = attackerRoot.CFrame:PointToWorldSpace(rangedCfg.FALLBACK_MUZZLE_OFFSET)
		end

		state.ammo -= 1
		state.lastShotTime = now
		state.rangedIdleTime = 0
		state.ammoRegenAccum = 0
		state.isAmmoRegening = false
		syncPlayerAmmoAttributes(player, state)

		rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { character }
		rayParams.IgnoreWater = true

		table.insert(activeServerBullets, {
			attackerPlayer = player,
			attackerChar = character,
			position = validMuzzlePos,
			velocity = unitDir * rangedCfg.BULLET_SPEED,
			distanceTraveled = 0,
			maxRange = rangedCfg.MAX_RANGE,
			raycastParams = rayParams,
		})

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "BulletFired", player, validMuzzlePos, unitDir)
			end
		end
		return
	elseif action == "SlashSkill" then
		-- 格闘スキル「スラッシュ（Eキー）」：格闘モード専用・CT 900F・20F 予備動作→24 スタッド高速突進斬り（40ダメージ＋ひるみ）
		-- ニュートラル発動に加え、対象剣撃のヒット後または通常ガード後からのキャンセル発動にも対応
		local skillCfg = CombatConfig.SLASH_SKILL
		local hitCfg = CombatConfig.getHitboxConfig(skillCfg.HIT_KEY)
		local moveLockDuration = CombatConfig.getSlashSkillMoveLockDuration()
		local cooldownSec = skillCfg.COOLDOWN / FRAME_RATE
		local canCancelAttack: boolean
		local currentToken: number

		if state.isRangedMode then
			return
		end
		if state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned or state.isBreakShotting or state.isSlashSkilling then
			return
		end
		if now + latencyMargin < state.slashSkillCooldownUntil then
			return
		end

		canCancelAttack = (state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		-- キャンセル成立時は進行中の剣撃・通常ガード弾かれ硬直を即座にクリア
		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = true
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + skillCfg.FINISH_COOLDOWN / FRAME_RATE
		state.slashSkillCooldownUntil = now + cooldownSec
		syncSlashSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, skillCfg.HIT_KEY, currentToken, 1)
		CombatNpcAI.onPlayerAttackStarted(character, "SlashSkill")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "SlashSkill", player)
			end
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				currentState.isSlashSkilling = false
				currentState.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					character:SetAttribute("IsSlashSkilling", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "BreakShot" then
		-- ハートブレイク中のハートにクロスヘアを合わせて左クリックで発動するブレイクショット（回転袈裟斬り・100ダメージ・ガード不能＆無敵貫通）
		if state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.canChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if typeof(requestedStep) ~= "Instance" or not requestedStep:IsA("Model") or requestedStep == character then
			return
		end

		local targetModel = requestedStep
		if not isHeartbreakValidForBreakShot(targetModel) then
			return
		end
		local targetHum = targetModel:FindFirstChildOfClass("Humanoid")
		local targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
		local attackerRoot = character:FindFirstChild("HumanoidRootPart")
		if not targetHum or targetHum.Health <= 0 or not targetRoot or not targetRoot:IsA("BasePart") or not attackerRoot or not attackerRoot:IsA("BasePart") then
			return
		end

		local breakCfg = CombatConfig.BREAK_SHOT
		local dist = (Vector3.new(
			targetRoot.Position.X - attackerRoot.Position.X,
			0,
			targetRoot.Position.Z - attackerRoot.Position.Z
		)).Magnitude
		if dist > breakCfg.MAX_RANGE + 2.5 then
			return
		end

		local hitCfg = CombatConfig.getHitboxConfig(breakCfg.HIT_KEY)
		local moveLockDuration = breakCfg.DURATION / FRAME_RATE

		-- ハートブレイクを消費し、ひるみ後半でも吹っ飛びが確実に成立するよう対象硬直を ACTIVE_END（44F）まで延長保持する
		setHeartbreakState(targetModel, false)
		extendTargetStunForBreakShot(targetModel, hitCfg.ACTIVE_END / FRAME_RATE)

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = true
		state.isJumpSlashing = false
		state.isBreakShotting = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + breakCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startBreakShotHitbox(player, character, targetModel, currentToken)

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "BreakShot", player)
			end
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				currentState.isBreakShotting = false
				currentState.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
	end
end)
