--!strict
-- 左クリック（melee モード時）: 3連撃コンボ（右クリックが押されていない場合）
-- 1撃目後、2発目に右クリック押下中 + 左クリック（melee モード時）: Mma Kick_R6_Custom 派生（2連撃で終了・ガード崩し）
-- 剣2連撃後、3発目に右クリック押下中 + 左クリック（melee モード時）: 飛び回し蹴り 派生（3連撃で終了・ガード崩し）
-- ニュートラル時に右クリック押下中 + 左クリック（melee モード時）: 前蹴り（FrontKick・ガード崩し）
-- 右クリック長押し（melee モード時）: 盾ガード（剣撃防御・微量ガードバック・ガード側有利フレーム・移動速度半分）
-- シフト（＋WASD）: 8スタッド滑走ステップ（ドッジ・スタミナ35消費・移動開始から0.5秒間は打撃・蹴り無敵／前方・左右は継続入力でスプリント移行、バーンアウト中は不可）
-- 被弾/弾かれ時: やられモーション（小・中・大・崩れダウン）再生・硬直制御・ヒット演出表示
-- ※ ダメージ（1撃目10・2撃目20・3撃目50・蹴り10）・ガード設定・当たり判定・アニメーションID・前進設定は ReplicatedStorage.CombatConfig の冒頭で変更できます

-- サービスの取得
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))
local StaminaManager = require(script.Parent:WaitForChild("StaminaManager"))

-- 親オブジェクト経由の取得
local localPlayer = Players.LocalPlayer
local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local combatActionEvent = remotesFolder:WaitForChild("CombatAction") :: RemoteEvent

-- 型定義
type CharacterTrackBundle = {
	character: Model,
	slashTracks: { [number]: AnimationTrack },
	kickTrack: AnimationTrack?,
	mmaKickTrack: AnimationTrack?,
	spinKickTrack: AnimationTrack?,
	breakShotTrack: AnimationTrack?,
	guardTrack: AnimationTrack?,
	dodgeTracks: { [string]: AnimationTrack },
	hitReactTracks: { [string]: AnimationTrack },
	activeAttackTrack: AnimationTrack?,
	swordTrail: Trail?,
}

type TrailWindow = {
	character: Model,
	step: number,
	startTime: number,
	duration: number?,
	startRatio: number?,
	endRatio: number?,
}

type HeartEffectEntry = {
	model: Model,
	attachment: Attachment,
	billboard: BillboardGui,
	heartLabel: TextLabel,
	stroke: UIStroke,
	isLocked: boolean,
	isFading: boolean,
	attrConn: RBXScriptConnection?,
}

type LungeParams = {
	startDelay: number,
	lungeDuration: number,
	lockDuration: number,
	totalDistance: number,
	easingStyle: Enum.EasingStyle,
	easingDirection: Enum.EasingDirection,
	overrideDirectionXZ: Vector3?,
	skipTargetStopper: boolean?,
	isDodge: boolean?,
	dodgeDirKey: string?,
}

type ActiveLungeState = {
	character: Model,
	rootPart: BasePart,
	humanoid: Humanoid,
	startTime: number,
	startDelay: number,
	lungeDuration: number,
	lockDuration: number,
	totalDistance: number,
	easingStyle: Enum.EasingStyle,
	easingDirection: Enum.EasingDirection,
	directionXZ: Vector3,
	skipTargetStopper: boolean,
	isDodge: boolean,
	dodgeDirKey: string?,
	wasdHeldContinuously: boolean,
	prevProgress: number,
	attachment: Attachment,
	linearVelocity: LinearVelocity,
	jumpWasEnabled: boolean,
}

-- ファイル内の変数
local localBundle: CharacterTrackBundle? = nil
local activeTrails: { [Model]: TrailWindow } = {}
local activeHearts: { [Model]: HeartEffectEntry } = {}

local isRightMouseDown = false
local isLocalGuarding = false
local isLocalSprinting = false
local sprintStaminaTimer = 0.0
local activeLunge: ActiveLungeState? = nil

local localComboStep = 0
local localAttackStartTime = 0
local localAttackEndTime = 0
local localCanChainAt = 0
local localComboResetAt = 0
local localFinishCooldownUntil = 0
local localStunnedUntil = 0
local localGuardStunnedUntil = 0
local localDodgeEndTime = 0
local localDodgeCooldownUntil = 0
local isLocalKicking = false
local queuedNextAttack: ("Slash" | "Kick" | "MmaKick" | "SpinKick")? = nil

localPlayer:SetAttribute("IsDashing", false)
localPlayer:SetAttribute("IsSprinting", false)

local function isRightClickHeld(): boolean
	return isRightMouseDown or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
end

local function isMeleeCameraMode(): boolean
	local mode = localPlayer:GetAttribute("CameraMode")
	return mode == nil or mode == "melee"
end

local function isShiftDown(): boolean
	if UserInputService:GetFocusedTextBox() then
		return false
	end
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
		or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
end

local function isAnyMovementKeyDown(): boolean
	if UserInputService:GetFocusedTextBox() then
		return false
	end
	return UserInputService:IsKeyDown(Enum.KeyCode.W)
		or UserInputService:IsKeyDown(Enum.KeyCode.A)
		or UserInputService:IsKeyDown(Enum.KeyCode.S)
		or UserInputService:IsKeyDown(Enum.KeyCode.D)
end

local function getOrCreateAnimator(humanoid: Humanoid): Animator
	local existing = humanoid:FindFirstChildOfClass("Animator")
	if existing then
		return existing
	end
	local animator = Instance.new("Animator")
	animator.Parent = humanoid
	return animator
end

local function loadTrack(animator: Animator, animId: string, priority: Enum.AnimationPriority, looped: boolean): AnimationTrack?
	if animId == "" then
		return nil
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId

	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	anim:Destroy()

	if ok and track then
		track.Priority = priority
		track.Looped = looped
		return track
	end

	warn(string.format("[CombatClient] Failed to load animation %s: %s", animId, tostring(track)))
	return nil
end

local function loadLocalCharacterTracks(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end

	local animator = getOrCreateAnimator(humanoid)
	local slashTracks: { [number]: AnimationTrack } = {}

	for step = 1, CombatConfig.MAX_COMBO_STEP do
		local cfg = CombatConfig.getAttackConfig(step)
		local track = loadTrack(animator, cfg.ANIMATION_ID, Enum.AnimationPriority.Action, false)
		if track then
			slashTracks[step] = track
		end
	end

	local kickTrack = loadTrack(animator, CombatConfig.KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local mmaKickTrack = loadTrack(animator, CombatConfig.MMA_KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local spinKickTrack = loadTrack(animator, CombatConfig.SPIN_KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local breakShotTrack = loadTrack(animator, CombatConfig.BREAK_SHOT.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local guardTrack = loadTrack(animator, CombatConfig.GUARD_ANIMATION_ID, Enum.AnimationPriority.Action2, true)

	local dodgeTracks: { [string]: AnimationTrack } = {}
	for dirKey, animId in CombatConfig.DODGE_SETTINGS.ANIMATION_IDS do
		local track = loadTrack(animator, animId, Enum.AnimationPriority.Action3, false)
		if track then
			dodgeTracks[dirKey] = track
		end
	end

	local hitReactTracks: { [string]: AnimationTrack } = {}
	for key, reactionCfg in CombatConfig.HIT_REACTIONS do
		local track = loadTrack(animator, reactionCfg.ANIMATION_ID, Enum.AnimationPriority.Action4, false)
		if track then
			hitReactTracks[key] = track
		end
	end

	local swordModel = character:FindFirstChild("EquippedMedievalSword")
	local trail = swordModel and swordModel:FindFirstChild("SlashTrail", true)

	if localPlayer.Character ~= character then
		return
	end

	localBundle = {
		character = character,
		slashTracks = slashTracks,
		kickTrack = kickTrack,
		mmaKickTrack = mmaKickTrack,
		spinKickTrack = spinKickTrack,
		breakShotTrack = breakShotTrack,
		guardTrack = guardTrack,
		dodgeTracks = dodgeTracks,
		hitReactTracks = hitReactTracks,
		activeAttackTrack = nil,
		swordTrail = if trail and trail:IsA("Trail") then trail else nil,
	}
end

local function canUseCombatInput(): boolean
	if localPlayer:GetAttribute("IsLoggedIn") ~= true then
		return false
	end
	if GuiService.MenuIsOpen then
		return false
	end
	local now = os.clock()
	if now < localStunnedUntil or now < localGuardStunnedUntil then
		return false
	end
	local character = localPlayer.Character
	if not character then
		return false
	end
	if character:GetAttribute("IsStunned") == true or character:GetAttribute("IsGuardStunned") == true then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end
	return true
end

local function syncGuardAnimation(guarding: boolean)
	local bundle = localBundle
	if not bundle or not bundle.guardTrack then
		return
	end

	if guarding then
		if not bundle.guardTrack.IsPlaying then
			bundle.guardTrack:Play(CombatConfig.GUARD_FADE_IN_TIME)
		end
	else
		if bundle.guardTrack.IsPlaying then
			bundle.guardTrack:Stop(CombatConfig.GUARD_FADE_OUT_TIME)
		end
	end
end

-- よろけ硬直（1.5秒）解除後、移動・ガード・攻撃・ドッジ入力があった際によろけ（倒れ）モーションを即座にキャンセルする
local function stopLocalStaggerAnimation(fadeTime: number?)
	local bundle = localBundle
	local staggerTrack: AnimationTrack?
	if not bundle then
		return
	end
	staggerTrack = bundle.hitReactTracks.FaceCrumple
	if staggerTrack and staggerTrack.IsPlaying then
		staggerTrack:Stop(fadeTime or 0.10)
	end
end

local function setLocalGuardState(wantGuard: boolean, suppressServerNotify: boolean?)
	if isLocalGuarding == wantGuard then
		return
	end
	isLocalGuarding = wantGuard
	if wantGuard then
		stopLocalStaggerAnimation(0.08)
		-- 1撃目・2撃目直後のコンボ受付中は右クリック→左クリックの蹴り派生（MmaKick / SpinKick）を成立させるため comboStep を維持する
		if not ((localComboStep == 1 or localComboStep == 2) and os.clock() <= localComboResetAt) then
			localComboStep = 0
			localComboResetAt = 0
		end
		queuedNextAttack = nil
	elseif not suppressServerNotify then
		localComboStep = 0
		localComboResetAt = 0
	end

	syncGuardAnimation(wantGuard)
	if not suppressServerNotify then
		combatActionEvent:FireServer(if wantGuard then "GuardStart" else "GuardEnd")
	end

	local now = os.clock()
	if not activeLunge and now >= localStunnedUntil and now >= localGuardStunnedUntil then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			humanoid.WalkSpeed = if wantGuard
				then CombatConfig.DEFAULT_WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
				else CombatConfig.DEFAULT_WALK_SPEED
		end
	end
end

-- クライアント側（ネットワークオーナー）での即時水平押し戻し（ガードバック／ノックバック）
local function applyLocalPushback(directionXZ: Vector3, speed: number, duration: number)
	if speed <= 0 or duration <= 0 then
		return
	end
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") or rootPart.Anchored then
		return
	end

	local oldVel = rootPart:FindFirstChild("LocalPushbackVelocity")
	if oldVel then
		oldVel:Destroy()
	end
	local oldAtt = rootPart:FindFirstChild("LocalPushbackAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end

	local flat = Vector3.new(directionXZ.X, 0, directionXZ.Z)
	if flat.Magnitude <= 1e-4 then
		return
	end
	flat = flat.Unit

	local att = Instance.new("Attachment")
	att.Name = "LocalPushbackAttachment"
	att.Parent = rootPart

	local lv = Instance.new("LinearVelocity")
	lv.Name = "LocalPushbackVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = 90000
	local v = flat * speed
	lv.PlaneVelocity = Vector2.new(v.X, v.Z)
	lv.Parent = rootPart

	task.delay(duration, function()
		if lv.Parent then
			lv:Destroy()
		end
		if att.Parent then
			att:Destroy()
		end
		if rootPart.Parent then
			local curVel = rootPart.AssemblyLinearVelocity
			rootPart.AssemblyLinearVelocity = Vector3.new(0, curVel.Y, 0)
		end
	end)
end

local function stopLocalSprint(applyCooldown: boolean?, suppressServerNotify: boolean?)
	if not isLocalSprinting then
		return
	end

	isLocalSprinting = false
	sprintStaminaTimer = 0.0
	localPlayer:SetAttribute("IsSprinting", false)

	if applyCooldown then
		localDodgeCooldownUntil = math.max(localDodgeCooldownUntil, os.clock() + CombatConfig.DODGE_SETTINGS.COOLDOWN)
	end

	if not suppressServerNotify then
		combatActionEvent:FireServer("SprintEnd")
	end

	local now = os.clock()
	if not activeLunge and now >= localStunnedUntil and now >= localGuardStunnedUntil then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			humanoid.WalkSpeed = if isLocalGuarding
				then CombatConfig.DEFAULT_WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
				else CombatConfig.DEFAULT_WALK_SPEED
		end
	end
end

local function startLocalSprint(): boolean
	local staminaCfg = CombatConfig.STAMINA_SETTINGS
	if isLocalSprinting or isLocalGuarding or not canUseCombatInput() then
		return false
	end
	if StaminaManager.IsBurnout() or not StaminaManager.CanConsume(staminaCfg.SPRINT_STAMINA_COST) then
		return false
	end

	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return false
	end

	isLocalSprinting = true
	sprintStaminaTimer = 0.0
	localPlayer:SetAttribute("IsSprinting", true)
	humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
	combatActionEvent:FireServer("SprintStart")
	return true
end

local function tryTransitionToSprint(dodgeDirKey: string?, wasdHeldContinuously: boolean): boolean
	local staminaCfg = CombatConfig.STAMINA_SETTINGS
	if dodgeDirKey == "Backward" then
		return false
	end
	if not (wasdHeldContinuously or isAnyMovementKeyDown()) then
		return false
	end
	if not isShiftDown() then
		return false
	end
	if isLocalGuarding or not canUseCombatInput() then
		return false
	end
	if StaminaManager.IsBurnout() or not StaminaManager.CanConsume(staminaCfg.SPRINT_STAMINA_COST) then
		return false
	end
	return startLocalSprint()
end

StaminaManager.OnStateChanged(function(newState)
	if newState == StaminaManager.StateType.Burnout then
		stopLocalSprint(true)
	end
end)

local function stopActiveLunge(keepMovementLocked: boolean?, wasNaturalCompletion: boolean?)
	local lunge = activeLunge
	if not lunge then
		return
	end
	activeLunge = nil

	if lunge.isDodge then
		localPlayer:SetAttribute("IsDashing", false)
	end

	if lunge.linearVelocity.Parent then
		lunge.linearVelocity:Destroy()
	end
	if lunge.attachment.Parent then
		lunge.attachment:Destroy()
	end

	if lunge.rootPart.Parent then
		local vel = lunge.rootPart.AssemblyLinearVelocity
		lunge.rootPart.AssemblyLinearVelocity = Vector3.new(0, vel.Y, 0)
	end

	if keepMovementLocked then
		return
	end

	if lunge.humanoid.Parent and lunge.humanoid.Health > 0 then
		if CombatConfig.SLASH_LOCK_JUMP then
			lunge.humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, lunge.jumpWasEnabled)
		end
		local now = os.clock()
		if now >= localStunnedUntil and now >= localGuardStunnedUntil then
			if lunge.isDodge and wasNaturalCompletion then
				if tryTransitionToSprint(lunge.dodgeDirKey, lunge.wasdHeldContinuously) then
					return
				end
			end
			if isRightClickHeld() and isMeleeCameraMode() and canUseCombatInput() then
				setLocalGuardState(true)
			end
			lunge.humanoid.WalkSpeed = if isLocalGuarding
				then CombatConfig.DEFAULT_WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
				elseif isLocalSprinting then CombatConfig.SPRINT_SPEED
				else CombatConfig.DEFAULT_WALK_SPEED
		end
	end
end

-- 前進開始時に正面付近の生存ターゲットを探索し、軽い追尾方向を返す
local function findSoftMagnetDirection(character: Model, rootPart: BasePart, baseDirXZ: Vector3): Vector3
	local contactCfg = CombatConfig.LUNGE_CONTACT_SETTINGS
	if not contactCfg.ENABLE_SOFT_MAGNET then
		return baseDirXZ
	end

	local myPos = rootPart.Position
	local bestDir: Vector3? = nil
	local bestScore = math.huge

	for _, child in workspace:GetChildren() do
		if child == character or not child:IsA("Model") then
			continue
		end
		local hum = child:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			continue
		end
		local targetRoot = child:FindFirstChild("HumanoidRootPart") or child.PrimaryPart
		if not targetRoot or not targetRoot:IsA("BasePart") then
			continue
		end
		if math.abs(targetRoot.Position.Y - myPos.Y) > 6 then
			continue
		end

		local toTarget = Vector3.new(targetRoot.Position.X - myPos.X, 0, targetRoot.Position.Z - myPos.Z)
		local dist = toTarget.Magnitude
		if dist <= 0.25 or dist > contactCfg.MAGNET_RANGE then
			continue
		end

		local unitToTarget = toTarget / dist
		local dot = unitToTarget:Dot(baseDirXZ)
		if dot < contactCfg.MAGNET_CONE_DOT then
			continue
		end

		-- 正面寄りかつ近い相手を優先
		local score = dist * (1.4 - 0.4 * dot)
		if score < bestScore then
			bestScore = score
			bestDir = unitToTarget
		end
	end

	return bestDir or baseDirXZ
end

-- 前進フレームごとに前方の敵との距離を確認し、通り抜けを防ぐよう前進距離をクランプする
local function clampLungeStepForTargets(character: Model, rootPart: BasePart, dirXZ: Vector3, desiredStep: number): number
	local contactCfg = CombatConfig.LUNGE_CONTACT_SETTINGS
	if not contactCfg.ENABLE_TARGET_STOPPER or desiredStep <= 0 then
		return desiredStep
	end

	local stopDist = contactCfg.STOP_DISTANCE
	local stopDistSq = stopDist * stopDist
	local coneDot = contactCfg.STOP_CONE_DOT
	local myPos = rootPart.Position
	local allowedStep = desiredStep

	for _, child in workspace:GetChildren() do
		if child == character or not child:IsA("Model") then
			continue
		end
		local hum = child:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			continue
		end
		local targetRoot = child:FindFirstChild("HumanoidRootPart") or child.PrimaryPart
		if not targetRoot or not targetRoot:IsA("BasePart") then
			continue
		end
		if math.abs(targetRoot.Position.Y - myPos.Y) > 6 then
			continue
		end

		local toTarget = Vector3.new(targetRoot.Position.X - myPos.X, 0, targetRoot.Position.Z - myPos.Z)
		local dist = toTarget.Magnitude
		if dist <= 1e-4 then
			return 0
		end
		if dist > stopDist + allowedStep + 1.0 then
			continue
		end

		local dot = (toTarget / dist):Dot(dirXZ)
		if dot < coneDot then
			continue
		end

		if dist <= stopDist then
			return 0
		end

		local along = toTarget:Dot(dirXZ)
		local perpSq = math.max(0, dist * dist - along * along)
		if perpSq < stopDistSq then
			local maxStep = math.max(0, along - math.sqrt(stopDistSq - perpSq))
			if maxStep < allowedStep then
				allowedStep = maxStep
				if allowedStep <= 0 then
					return 0
				end
			end
		end
	end

	return allowedStep
end

local function startLocalLunge(character: Model, params: LungeParams, startTime: number)
	local prevJumpEnabled: boolean? = nil
	if activeLunge and activeLunge.character == character then
		prevJumpEnabled = activeLunge.jumpWasEnabled
	end
	stopActiveLunge(true)

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not rootPart or not rootPart:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return
	end

	local dirXZ: Vector3
	if params.overrideDirectionXZ and params.overrideDirectionXZ.Magnitude > 1e-4 then
		local flat = Vector3.new(params.overrideDirectionXZ.X, 0, params.overrideDirectionXZ.Z)
		dirXZ = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
	else
		local look = rootPart.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 1e-4 then
			dirXZ = flat.Unit
		else
			dirXZ = Vector3.new(0, 0, -1)
		end
		dirXZ = findSoftMagnetDirection(character, rootPart, dirXZ)
	end

	local jumpWasEnabled = if prevJumpEnabled ~= nil
		then prevJumpEnabled
		else humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	humanoid.WalkSpeed = 0
	if CombatConfig.SLASH_LOCK_JUMP then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end

	local attachment = Instance.new("Attachment")
	attachment.Name = "SlashLungeAttachment"
	attachment.Parent = rootPart

	local linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Name = "SlashLungeVelocity"
	linearVelocity.Attachment0 = attachment
	linearVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	linearVelocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	linearVelocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	linearVelocity.MaxForce = 100000
	linearVelocity.PlaneVelocity = Vector2.zero
	linearVelocity.Parent = rootPart

	activeLunge = {
		character = character,
		rootPart = rootPart,
		humanoid = humanoid,
		startTime = startTime,
		startDelay = params.startDelay,
		lungeDuration = params.lungeDuration,
		lockDuration = params.lockDuration,
		totalDistance = params.totalDistance,
		easingStyle = params.easingStyle,
		easingDirection = params.easingDirection,
		directionXZ = dirXZ,
		skipTargetStopper = params.skipTargetStopper == true,
		isDodge = params.isDodge == true,
		dodgeDirKey = params.dodgeDirKey,
		wasdHeldContinuously = isAnyMovementKeyDown(),
		prevProgress = 0,
		attachment = attachment,
		linearVelocity = linearVelocity,
		jumpWasEnabled = jumpWasEnabled,
	}
end

local function updateActiveLunge(now: number, dt: number)
	local lunge = activeLunge
	if not lunge then
		return
	end

	if not lunge.character.Parent or not lunge.rootPart.Parent or lunge.humanoid.Health <= 0 then
		stopActiveLunge(false)
		return
	end

	local elapsed = now - lunge.startTime
	if lunge.isDodge and not isAnyMovementKeyDown() then
		lunge.wasdHeldContinuously = false
	end
	if elapsed >= lunge.lockDuration then
		stopActiveLunge(false, true)
		return
	end

	lunge.humanoid.WalkSpeed = 0

	if lunge.lungeDuration <= 0 or lunge.totalDistance <= 0 then
		lunge.linearVelocity.PlaneVelocity = Vector2.zero
		return
	end

	if elapsed < lunge.startDelay then
		lunge.linearVelocity.PlaneVelocity = Vector2.zero
		return
	end

	local lungeElapsed = elapsed - lunge.startDelay
	if lungeElapsed >= lunge.lungeDuration then
		if lunge.prevProgress < 1 then
			local remaining = 1 - lunge.prevProgress
			lunge.prevProgress = 1
			local safeDt = math.max(dt, 1 / 240)
			local rawStep = lunge.totalDistance * remaining
			local stepDist = if lunge.skipTargetStopper
				then rawStep
				else clampLungeStepForTargets(lunge.character, lunge.rootPart, lunge.directionXZ, rawStep)
			local speedThisFrame = stepDist / safeDt
			local velocityXZ = lunge.directionXZ * speedThisFrame
			lunge.linearVelocity.PlaneVelocity = Vector2.new(velocityXZ.X, velocityXZ.Z)
		else
			lunge.linearVelocity.PlaneVelocity = Vector2.zero
		end
		return
	end

	local alpha = math.clamp(lungeElapsed / lunge.lungeDuration, 0, 1)
	local easedProgress = TweenService:GetValue(alpha, lunge.easingStyle, lunge.easingDirection)
	local deltaProgress = easedProgress - lunge.prevProgress
	lunge.prevProgress = easedProgress

	local safeDt = math.max(dt, 1 / 240)
	local rawStep = lunge.totalDistance * deltaProgress
	local stepDist = if lunge.skipTargetStopper
		then rawStep
		else clampLungeStepForTargets(lunge.character, lunge.rootPart, lunge.directionXZ, rawStep)
	local speedThisFrame = stepDist / safeDt
	local velocityXZ = lunge.directionXZ * speedThisFrame
	lunge.linearVelocity.PlaneVelocity = Vector2.new(velocityXZ.X, velocityXZ.Z)
end

-- 戦闘効果音の事前プリロード（初回ヒット時の遅延を防ぐ）
task.spawn(function()
	local preloadList: { Instance } = {}
	for _, sfxCfg in CombatConfig.SOUND_SETTINGS do
		if sfxCfg.SOUND_ID ~= "" then
			local tempSound = Instance.new("Sound")
			tempSound.SoundId = sfxCfg.SOUND_ID
			table.insert(preloadList, tempSound)
		end
	end
	if #preloadList > 0 then
		pcall(function()
			ContentProvider:PreloadAsync(preloadList)
		end)
		for _, tempSound in preloadList do
			tempSound:Destroy()
		end
	end
end)

-- 3D空間（対象キャラクター位置）またはSoundService上で戦闘効果音を再生する
local function playCombatSound(soundKey: string, targetModel: Model?, pitchOffset: number?)
	local sfxCfg = CombatConfig.SOUND_SETTINGS[soundKey]
	if not sfxCfg or sfxCfg.SOUND_ID == "" or sfxCfg.VOLUME <= 0 then
		return
	end

	local parentInst: Instance = SoundService
	if targetModel and targetModel.Parent then
		local anchor = targetModel:FindFirstChild("HumanoidRootPart")
			or targetModel:FindFirstChild("Torso")
			or targetModel.PrimaryPart
		if anchor and anchor:IsA("BasePart") then
			parentInst = anchor
		end
	end

	local sound = Instance.new("Sound")
	sound.Name = "CombatSFX_" .. soundKey
	sound.SoundId = sfxCfg.SOUND_ID
	sound.Volume = sfxCfg.VOLUME
	sound.RollOffMinDistance = 10
	sound.RollOffMaxDistance = 75
	local jitter = (math.random() * 2 - 1) * sfxCfg.PITCH_VARIATION
	sound.PlaybackSpeed = math.max(0.25, sfxCfg.PLAYBACK_SPEED + (pitchOffset or 0) + jitter)
	sound.Parent = parentInst
	sound:Play()

	sound.Ended:Connect(function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
	Debris:AddItem(sound, 4)
end

-- ヒット／カウンター／ガード／ガード崩し／弾かれ／回避時の視覚演出
local function playHitVisualEffect(targetModel: Model, damage: number, reactionKey: string, hitKind: string)
	if not targetModel.Parent then
		return
	end

	local head = targetModel:FindFirstChild("Head") or targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	if not head or not head:IsA("BasePart") then
		return
	end

	local oldHighlight = targetModel:FindFirstChild("CombatHitFlash")
	if oldHighlight then
		oldHighlight:Destroy()
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "CombatHitFlash"
	highlight.FillColor = if hitKind == "Blocked"
		then Color3.fromRGB(110, 195, 255)
		elseif hitKind == "Dodged" then Color3.fromRGB(120, 255, 240)
		elseif hitKind == "Recoil" then Color3.fromRGB(255, 220, 120)
		elseif hitKind == "BreakShot" then Color3.fromRGB(255, 45, 90)
		elseif hitKind == "GuardBreak" then Color3.fromRGB(255, 175, 45)
		elseif hitKind == "CounterHit" then Color3.fromRGB(255, 210, 40)
		else Color3.fromRGB(255, 75, 75)
	highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
	highlight.FillTransparency = 0.45
	highlight.OutlineTransparency = 0.1
	highlight.Parent = targetModel
	Debris:AddItem(highlight, 0.14)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "CombatDamagePopup"
	billboard.Adornee = head
	billboard.Size = UDim2.fromOffset(160, 44)
	billboard.StudsOffsetWorldSpace = Vector3.new((math.random() - 0.5) * 1.2, 2.2, (math.random() - 0.5) * 0.6)
	billboard.AlwaysOnTop = true
	billboard.Parent = head

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextStrokeTransparency = 0.25
	label.TextStrokeColor3 = Color3.fromRGB(15, 15, 20)

	if hitKind == "Blocked" then
		label.Text = if damage > 0 then string.format("GUARD -%d", damage) else "GUARD!"
		label.TextColor3 = Color3.fromRGB(130, 210, 255)
		label.TextSize = 22
	elseif hitKind == "Dodged" then
		label.Text = "DODGE!"
		label.TextColor3 = Color3.fromRGB(125, 255, 240)
		label.TextSize = 23
	elseif hitKind == "Recoil" then
		label.Text = "RECOIL!"
		label.TextColor3 = Color3.fromRGB(255, 225, 120)
		label.TextSize = 21
	elseif hitKind == "BreakShot" then
		label.Text = string.format("BREAK SHOT! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 70, 110)
		label.TextSize = 28
	elseif hitKind == "GuardBreak" then
		label.Text = string.format("BREAK! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 200, 70)
		label.TextSize = 25
	elseif hitKind == "CounterHit" then
		label.Text = string.format("COUNTER! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 225, 65)
		label.TextSize = 26
	else
		local sizeTag = if reactionKey == "FaceCrumple" or reactionKey == "Large"
			then "!!"
			elseif reactionKey == "Medium" then "!"
			else ""
		label.Text = string.format("-%d%s", damage, sizeTag)
		label.TextColor3 = if reactionKey == "FaceCrumple"
			then Color3.fromRGB(255, 115, 55)
			elseif reactionKey == "Large" then Color3.fromRGB(255, 95, 75)
			elseif reactionKey == "Medium" then Color3.fromRGB(255, 165, 85)
			else Color3.fromRGB(255, 240, 220)
		label.TextSize = if reactionKey == "FaceCrumple" or reactionKey == "Large"
			then 26
			elseif reactionKey == "Medium" then 22
			else 20
	end
	label.Parent = billboard

	TweenService:Create(billboard, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffsetWorldSpace = billboard.StudsOffsetWorldSpace + Vector3.new(0, 2.0, 0),
	}):Play()
	TweenService:Create(label, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	Debris:AddItem(billboard, 0.70)
end

local function destroyHeartEffect(targetModel: Model)
	local existing = activeHearts[targetModel]
	if not existing then
		return
	end
	activeHearts[targetModel] = nil
	if existing.attrConn then
		existing.attrConn:Disconnect()
		existing.attrConn = nil
	end
	if existing.attachment.Parent then
		existing.attachment:Destroy()
	end
end

-- 蹴りヒット時（ハートブレイク状態）：相手の心臓位置（左胸）に白枠・赤中身のハートを表示し、Torso の移動に追従させる
local function playKickHeartEffect(targetModel: Model)
	local cfg = CombatConfig.KICK_HEART_EFFECT
	local torso: Instance?
	local oldAttachment: Instance?
	local attachment: Attachment
	local billboard: BillboardGui
	local heartLabel: TextLabel
	local stroke: UIStroke
	local entry: HeartEffectEntry
	local startSize: number
	local totalLifetime: number

	if not cfg or not cfg.ENABLED or not targetModel.Parent then
		return
	end

	torso = targetModel:FindFirstChild("Torso")
		or targetModel:FindFirstChild("UpperTorso")
		or targetModel:FindFirstChild("HumanoidRootPart")
		or targetModel.PrimaryPart
	if not torso or not torso:IsA("BasePart") then
		return
	end

	-- 連続ヒット時は既存のハートを差し替える
	destroyHeartEffect(targetModel)
	oldAttachment = torso:FindFirstChild("KickHeartAttachment")
	if oldAttachment then
		oldAttachment:Destroy()
	end

	startSize = cfg.SIZE_STUDS * cfg.POP_START_SCALE
	totalLifetime = cfg.HOLD_DURATION + cfg.FADE_OUT_DURATION

	attachment = Instance.new("Attachment")
	attachment.Name = "KickHeartAttachment"
	attachment.Position = cfg.TORSO_OFFSET
	attachment.Parent = torso

	billboard = Instance.new("BillboardGui")
	billboard.Name = "KickHeartGui"
	billboard.Adornee = attachment
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = 120
	billboard.Size = UDim2.fromScale(startSize, startSize)
	billboard.Parent = attachment

	heartLabel = Instance.new("TextLabel")
	heartLabel.Name = "HeartGlyph"
	heartLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	heartLabel.Position = UDim2.fromScale(0.5, 0.5)
	heartLabel.Size = UDim2.fromScale(1, 1)
	heartLabel.BackgroundTransparency = 1
	heartLabel.Text = "♥"
	heartLabel.Font = Enum.Font.SourceSansBold
	heartLabel.TextScaled = true
	heartLabel.TextColor3 = cfg.FILL_COLOR
	heartLabel.TextTransparency = 0
	heartLabel.Parent = billboard

	stroke = Instance.new("UIStroke")
	stroke.Name = "HeartOutline"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Color = cfg.OUTLINE_COLOR
	stroke.Thickness = cfg.OUTLINE_THICKNESS
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Transparency = 0
	stroke.Parent = heartLabel

	entry = {
		model = targetModel,
		attachment = attachment,
		billboard = billboard,
		heartLabel = heartLabel,
		stroke = stroke,
		isLocked = false,
		isFading = false,
		attrConn = nil,
	}
	activeHearts[targetModel] = entry

	-- ハートブレイクが追撃・ブレイクショット・死亡で解除された場合は即座にハートを消す
	entry.attrConn = targetModel:GetAttributeChangedSignal("IsHeartbreak"):Connect(function()
		if targetModel:GetAttribute("IsHeartbreak") ~= true and activeHearts[targetModel] == entry then
			destroyHeartEffect(targetModel)
		end
	end)

	if cfg.POP_IN_DURATION > 0 then
		TweenService:Create(billboard, TweenInfo.new(cfg.POP_IN_DURATION, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(cfg.SIZE_STUDS, cfg.SIZE_STUDS),
		}):Play()
	else
		billboard.Size = UDim2.fromScale(cfg.SIZE_STUDS, cfg.SIZE_STUDS)
	end

	task.delay(cfg.HOLD_DURATION, function()
		if activeHearts[targetModel] ~= entry or not attachment.Parent then
			return
		end
		entry.isFading = true
		local fadeInfo = TweenInfo.new(cfg.FADE_OUT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local fadeLabel = TweenService:Create(heartLabel, fadeInfo, { TextTransparency = 1 })
		TweenService:Create(stroke, fadeInfo, { Transparency = 1 }):Play()
		fadeLabel:Play()
		fadeLabel.Completed:Once(function()
			if activeHearts[targetModel] == entry then
				destroyHeartEffect(targetModel)
			elseif attachment.Parent then
				attachment:Destroy()
			end
		end)
	end)

	Debris:AddItem(attachment, totalLifetime + 0.5)
end

-- クロスヘア中心がハートブレイク中の相手のハート（8スタッド以内）に合っているか判定する
local function findBreakShotTarget(): Model?
	local breakCfg = CombatConfig.BREAK_SHOT
	local heartCfg = CombatConfig.KICK_HEART_EFFECT
	local character = localPlayer.Character
	local myRoot = character and character:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	local viewportCenter: Vector2
	local halfFovTan: number
	local halfHeight: number
	local bestTarget: Model? = nil
	local bestPixelDist = math.huge

	if not isMeleeCameraMode() or not character or not myRoot or not myRoot:IsA("BasePart") or not camera then
		return nil
	end

	viewportCenter = camera.ViewportSize * 0.5
	halfFovTan = math.tan(math.rad(camera.FieldOfView * 0.5))
	halfHeight = camera.ViewportSize.Y * 0.5

	for model, entry in pairs(activeHearts) do
		local hum: Humanoid?
		local targetRoot: Instance?
		local dist3D: number
		local heartPos: Vector3
		local screenPos: Vector3
		local onScreen: boolean
		local pixelDist: number
		local apparentRadiusPx: number
		local allowedRadiusPx: number

		if not model.Parent or not entry.attachment.Parent then
			destroyHeartEffect(model)
			continue
		end
		if model == character or model:GetAttribute("IsHeartbreak") ~= true then
			continue
		end

		hum = model:FindFirstChildOfClass("Humanoid")
		targetRoot = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
		if not hum or hum.Health <= 0 or not targetRoot or not targetRoot:IsA("BasePart") then
			continue
		end

		dist3D = (Vector3.new(
			targetRoot.Position.X - myRoot.Position.X,
			0,
			targetRoot.Position.Z - myRoot.Position.Z
		)).Magnitude
		if dist3D > breakCfg.MAX_RANGE then
			continue
		end

		heartPos = entry.attachment.WorldPosition
		screenPos, onScreen = camera:WorldToViewportPoint(heartPos)
		if not onScreen or screenPos.Z <= 0.1 then
			continue
		end

		pixelDist = (Vector2.new(screenPos.X, screenPos.Y) - viewportCenter).Magnitude
		apparentRadiusPx = ((heartCfg.SIZE_STUDS * 0.5) / math.max(screenPos.Z * halfFovTan, 0.01)) * halfHeight
		allowedRadiusPx = math.max(breakCfg.MIN_AIM_PIXEL_RADIUS, apparentRadiusPx * breakCfg.AIM_TOLERANCE_MULTIPLIER)

		if pixelDist <= allowedRadiusPx and pixelDist < bestPixelDist then
			bestPixelDist = pixelDist
			bestTarget = model
		end
	end

	return bestTarget
end

-- クロスヘアがハートに合っている間、ハートを強調表示する
local function updateHeartLockVisuals()
	local heartCfg = CombatConfig.KICK_HEART_EFFECT
	local lockedTarget: Model? = nil

	if localPlayer:GetAttribute("IsLoggedIn") == true and isMeleeCameraMode() then
		lockedTarget = findBreakShotTarget()
	end

	for model, entry in pairs(activeHearts) do
		if not model.Parent or not entry.attachment.Parent then
			destroyHeartEffect(model)
			continue
		end
		if entry.isFading then
			continue
		end

		local wantLocked = (lockedTarget == model)
		if entry.isLocked ~= wantLocked then
			entry.isLocked = wantLocked
			if wantLocked then
				entry.heartLabel.TextColor3 = heartCfg.LOCK_FILL_COLOR
				entry.stroke.Color = heartCfg.LOCK_OUTLINE_COLOR
				entry.stroke.Thickness = heartCfg.OUTLINE_THICKNESS + 1.5
				local lockedSize = heartCfg.SIZE_STUDS * heartCfg.LOCK_SCALE_MULTIPLIER
				TweenService:Create(entry.billboard, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromScale(lockedSize, lockedSize),
				}):Play()
			else
				entry.heartLabel.TextColor3 = heartCfg.FILL_COLOR
				entry.stroke.Color = heartCfg.OUTLINE_COLOR
				entry.stroke.Thickness = heartCfg.OUTLINE_THICKNESS
				TweenService:Create(entry.billboard, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromScale(heartCfg.SIZE_STUDS, heartCfg.SIZE_STUDS),
				}):Play()
			end
		end
	end
end

local function onLocalCharacterAdded(character: Model)
	stopActiveLunge(false)
	stopLocalSprint(false, true)
	localPlayer:SetAttribute("IsDashing", false)
	localBundle = nil
	isLocalGuarding = false
	isLocalKicking = false
	localComboStep = 0
	localAttackStartTime = 0
	localAttackEndTime = 0
	localCanChainAt = 0
	localComboResetAt = 0
	localFinishCooldownUntil = 0
	localStunnedUntil = 0
	localGuardStunnedUntil = 0
	localDodgeEndTime = 0
	localDodgeCooldownUntil = 0
	queuedNextAttack = nil

	task.spawn(loadLocalCharacterTracks, character)

	character.AncestryChanged:Connect(function(_, parent)
		if not parent then
			if activeLunge and activeLunge.character == character then
				stopActiveLunge(false)
			end
			if localBundle and localBundle.character == character then
				localBundle = nil
			end
			activeTrails[character] = nil
		end
	end)
end

if localPlayer.Character then
	onLocalCharacterAdded(localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(onLocalCharacterAdded)

local function executeLocalComboStep(step: number, now: number)
	local character = localPlayer.Character
	if not character then
		return
	end

	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	local cfg = CombatConfig.getAttackConfig(step)
	local moveLockDuration = CombatConfig.getMoveLockDuration(step)

	isLocalKicking = false
	localComboStep = step
	localAttackStartTime = now
	localAttackEndTime = now + cfg.DURATION
	localCanChainAt = now + cfg.CANCEL_TIME
	localComboResetAt = now + moveLockDuration + CombatConfig.COMBO_RESET_WINDOW
	if step >= CombatConfig.MAX_COMBO_STEP then
		localFinishCooldownUntil = now + moveLockDuration + CombatConfig.COMBO_FINISH_COOLDOWN
	else
		localFinishCooldownUntil = 0
	end
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(CombatConfig.SLASH_FADE_TIME)
		end
		local track = bundle.slashTracks[step]
		if track then
			track:Play(CombatConfig.SLASH_FADE_TIME, 1, 1)
			bundle.activeAttackTrack = track
		end
	end

	activeTrails[character] = {
		character = character,
		step = step,
		startTime = now,
	}
	playCombatSound("SwordSwing", character, (step - 1) * 0.05)

	startLocalLunge(character, {
		startDelay = cfg.LUNGE_START_DELAY,
		lungeDuration = CombatConfig.getLungeDuration(step),
		lockDuration = moveLockDuration,
		totalDistance = cfg.LUNGE_DISTANCE,
		easingStyle = cfg.LUNGE_EASING_STYLE,
		easingDirection = cfg.LUNGE_EASING_DIRECTION,
	}, now)

	combatActionEvent:FireServer("Slash", step)
end

local function clearLocalSwordTrail(character: Model)
	activeTrails[character] = nil
	local swordModel = character:FindFirstChild("EquippedMedievalSword")
	local trail = swordModel and swordModel:FindFirstChild("SlashTrail", true)
	if trail and trail:IsA("Trail") then
		trail.Enabled = false
	end
end

local function executeLocalFrontKick(now: number)
	local character = localPlayer.Character
	if not character then
		return
	end

	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	local kickCfg = CombatConfig.KICK_ATTACK
	local moveLockDuration = CombatConfig.getKickMoveLockDuration()

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearLocalSwordTrail(character)

	isLocalKicking = true
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + kickCfg.COOLDOWN
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(kickCfg.FADE_TIME)
		end
		if bundle.kickTrack then
			bundle.kickTrack:Play(kickCfg.FADE_TIME, 1, 1)
			bundle.activeAttackTrack = bundle.kickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = kickCfg.LUNGE_START_DELAY,
		lungeDuration = CombatConfig.getKickLungeDuration(),
		lockDuration = moveLockDuration,
		totalDistance = kickCfg.LUNGE_DISTANCE,
		easingStyle = kickCfg.LUNGE_EASING_STYLE,
		easingDirection = kickCfg.LUNGE_EASING_DIRECTION,
	}, now)

	combatActionEvent:FireServer("Kick")
end

local function executeLocalMmaKick(now: number)
	local character = localPlayer.Character
	if not character then
		return
	end

	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	local mmaCfg = CombatConfig.MMA_KICK_ATTACK
	local speed = if mmaCfg.PLAYBACK_SPEED > 0 then mmaCfg.PLAYBACK_SPEED else 1
	local duration = CombatConfig.getMmaKickDuration()
	local moveLockDuration = CombatConfig.getMmaKickMoveLockDuration()

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearLocalSwordTrail(character)

	-- 2発目派生フィニッシュ：2連撃でコンボ終了
	isLocalKicking = true
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + mmaCfg.COOLDOWN
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(mmaCfg.FADE_TIME)
		end
		if bundle.mmaKickTrack then
			bundle.mmaKickTrack:Play(mmaCfg.FADE_TIME, 1, speed)
			bundle.mmaKickTrack:AdjustSpeed(speed)
			bundle.activeAttackTrack = bundle.mmaKickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = mmaCfg.LUNGE_START_DELAY / speed,
		lungeDuration = CombatConfig.getMmaKickLungeDuration(),
		lockDuration = moveLockDuration,
		totalDistance = mmaCfg.LUNGE_DISTANCE,
		easingStyle = mmaCfg.LUNGE_EASING_STYLE,
		easingDirection = mmaCfg.LUNGE_EASING_DIRECTION,
	}, now)

	combatActionEvent:FireServer("MmaKick")
end

local function executeLocalSpinKick(now: number)
	local character = localPlayer.Character
	if not character then
		return
	end

	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	local spinCfg = CombatConfig.SPIN_KICK_ATTACK
	local speed = if spinCfg.PLAYBACK_SPEED > 0 then spinCfg.PLAYBACK_SPEED else 1
	local duration = CombatConfig.getSpinKickDuration()
	local moveLockDuration = CombatConfig.getSpinKickMoveLockDuration()

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearLocalSwordTrail(character)

	-- 剣2連撃後の3発目派生フィニッシュ（飛び回し蹴り）：3連撃でコンボ終了
	isLocalKicking = true
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + spinCfg.COOLDOWN
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(spinCfg.FADE_TIME)
		end
		if bundle.spinKickTrack then
			bundle.spinKickTrack:Play(spinCfg.FADE_TIME, 1, speed)
			bundle.spinKickTrack:AdjustSpeed(speed)
			bundle.activeAttackTrack = bundle.spinKickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = spinCfg.LUNGE_START_DELAY / speed,
		lungeDuration = CombatConfig.getSpinKickLungeDuration(),
		lockDuration = moveLockDuration,
		totalDistance = spinCfg.LUNGE_DISTANCE,
		easingStyle = spinCfg.LUNGE_EASING_STYLE,
		easingDirection = spinCfg.LUNGE_EASING_DIRECTION,
	}, now)

	combatActionEvent:FireServer("SpinKick")
end

-- ブレイクショット（回転袈裟斬り）を実行する
local function executeLocalBreakShot(targetModel: Model, now: number)
	local character = localPlayer.Character
	local myRoot: Instance?
	local targetRoot: Instance?
	local breakCfg = CombatConfig.BREAK_SHOT
	local duration = breakCfg.DURATION
	local lungeDir: Vector3? = nil
	local lungeDistance = 0
	local lungeDuration = 0
	local bundle: CharacterTrackBundle?

	if not character then
		return
	end
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end

	myRoot = character:FindFirstChild("HumanoidRootPart")
	targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	if myRoot and myRoot:IsA("BasePart") and targetRoot and targetRoot:IsA("BasePart") then
		local diff = Vector3.new(
			targetRoot.Position.X - myRoot.Position.X,
			0,
			targetRoot.Position.Z - myRoot.Position.Z
		)
		local dist = diff.Magnitude
		if dist > 1e-4 then
			lungeDir = diff / dist
			myRoot.CFrame = CFrame.lookAt(myRoot.Position, myRoot.Position + lungeDir)
			lungeDistance = math.max(0, dist - breakCfg.LUNGE_STOP_DISTANCE)
			if breakCfg.LUNGE_SPEED > 0 and lungeDistance > 0 then
				lungeDuration = lungeDistance / breakCfg.LUNGE_SPEED
			end
		end
	end

	isLocalKicking = false
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + duration
	localCanChainAt = now + duration
	localFinishCooldownUntil = now + duration + breakCfg.COOLDOWN
	queuedNextAttack = nil

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(breakCfg.FADE_TIME)
		end
		if bundle.breakShotTrack then
			bundle.breakShotTrack:Play(breakCfg.FADE_TIME, 1, 1)
			bundle.breakShotTrack:AdjustSpeed(1)
			bundle.activeAttackTrack = bundle.breakShotTrack
		end
	end

	activeTrails[character] = {
		character = character,
		step = 3,
		startTime = now,
		duration = duration,
		startRatio = breakCfg.TRAIL_START_RATIO,
		endRatio = breakCfg.TRAIL_END_RATIO,
	}
	playCombatSound("SwordSwing", character, -0.08)

	startLocalLunge(character, {
		startDelay = breakCfg.LUNGE_START_DELAY,
		lungeDuration = lungeDuration,
		lockDuration = duration,
		totalDistance = lungeDistance,
		easingStyle = breakCfg.LUNGE_EASING_STYLE,
		easingDirection = breakCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = lungeDir,
	}, now)

	combatActionEvent:FireServer("BreakShot", targetModel)
end

local function handleLocalAttackInput()
	if not canUseCombatInput() then
		return
	end

	local now = os.clock()
	if now < localFinishCooldownUntil then
		return
	end

	local wantKick = isRightClickHeld()
	local isAttacking = (activeLunge ~= nil) or (now < localAttackEndTime)

	-- ハートブレイク中のハート（8スタッド以内）にクロスヘア中心が合っていればブレイクショットを優先発動する
	if not isAttacking or (not isLocalKicking and now >= localCanChainAt) then
		local breakTarget = findBreakShotTarget()
		if breakTarget then
			executeLocalBreakShot(breakTarget, now)
			return
		end
	end

	if isAttacking then
		if isLocalKicking then
			return
		end
		if wantKick then
			local isMmaBranch = (localComboStep == 1)
			local isSpinBranch = (localComboStep == 2)
			if now >= localCanChainAt then
				if isMmaBranch then
					executeLocalMmaKick(now)
				elseif isSpinBranch then
					executeLocalSpinKick(now)
				else
					executeLocalFrontKick(now)
				end
			else
				local curCfg = CombatConfig.getAttackConfig(localComboStep)
				local elapsed = now - localAttackStartTime
				if elapsed >= curCfg.DURATION * CombatConfig.COMBO_BUFFER_RATIO then
					queuedNextAttack = if isMmaBranch
						then "MmaKick"
						elseif isSpinBranch then "SpinKick"
						else "Kick"
				end
			end
			return
		end

		if localComboStep > 0 and localComboStep < CombatConfig.MAX_COMBO_STEP then
			if now >= localCanChainAt then
				executeLocalComboStep(localComboStep + 1, now)
			else
				local curCfg = CombatConfig.getAttackConfig(localComboStep)
				local elapsed = now - localAttackStartTime
				if elapsed >= curCfg.DURATION * CombatConfig.COMBO_BUFFER_RATIO then
					queuedNextAttack = "Slash"
				end
			end
		end
		return
	end

	if wantKick then
		if localComboStep == 1 and now <= localComboResetAt then
			executeLocalMmaKick(now)
		elseif localComboStep == 2 and now <= localComboResetAt then
			executeLocalSpinKick(now)
		else
			executeLocalFrontKick(now)
		end
		return
	end

	local nextStep = 1
	if localComboStep > 0 and localComboStep < CombatConfig.MAX_COMBO_STEP and now <= localComboResetAt then
		nextStep = localComboStep + 1
	end
	executeLocalComboStep(nextStep, now)
end

local function computeDodgeDirectionAndKey(character: Model): (Vector3, string)
	local forwardXZ = Vector3.new(0, 0, -1)
	local camera = workspace.CurrentCamera
	if camera then
		local camLook = camera.CFrame.LookVector
		local flat = Vector3.new(camLook.X, 0, camLook.Z)
		if flat.Magnitude > 1e-4 then
			forwardXZ = flat.Unit
		end
	else
		local rootPart = character:FindFirstChild("HumanoidRootPart")
		if rootPart and rootPart:IsA("BasePart") then
			local look = rootPart.CFrame.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			if flat.Magnitude > 1e-4 then
				forwardXZ = flat.Unit
			end
		end
	end

	local rightXZ = Vector3.new(-forwardXZ.Z, 0, forwardXZ.X)
	local moveForward = 0
	local moveRight = 0
	if UserInputService:IsKeyDown(Enum.KeyCode.W) then
		moveForward += 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then
		moveForward -= 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then
		moveRight += 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then
		moveRight -= 1
	end

	-- シフトのみ（移動キー無入力）または W+シフト は前方へステップ
	if moveForward == 0 and moveRight == 0 then
		return forwardXZ, "Forward"
	end

	local dirKey = if moveForward > 0
		then "Forward"
		elseif moveForward < 0 then "Backward"
		elseif moveRight < 0 then "Left"
		else "Right"

	local combined = forwardXZ * moveForward + rightXZ * moveRight
	if combined.Magnitude > 1e-4 then
		return combined.Unit, dirKey
	end
	return forwardXZ, "Forward"
end

local function executeLocalDodge()
	local now = os.clock()
	if isLocalSprinting then
		return
	end
	if now < localDodgeEndTime or now < localDodgeCooldownUntil then
		return
	end
	if now < localAttackEndTime or isLocalKicking or activeLunge then
		return
	end

	local staminaCfg = CombatConfig.STAMINA_SETTINGS
	if StaminaManager.IsBurnout() or not StaminaManager.CanConsumePartial(staminaCfg.DASH_STAMINA_COST) then
		return
	end

	local character = localPlayer.Character
	if not character then
		return
	end

	local dodgeCfg = CombatConfig.DODGE_SETTINGS
	local dodgeDuration = CombatConfig.getDodgeDuration()
	local stepDirXZ, dirKey = computeDodgeDirectionAndKey(character)

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	localComboStep = 0
	localComboResetAt = 0
	queuedNextAttack = nil
	localDodgeEndTime = now + dodgeDuration
	localDodgeCooldownUntil = now + dodgeCfg.COOLDOWN
	localPlayer:SetAttribute("IsDashing", true)

	-- 方向に応じたスタイリッシュなドッジモーションを再生
	local bundle = localBundle
	if bundle and bundle.character == character then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(dodgeCfg.ANIMATION_FADE_TIME)
		end
		for _, oldTrack in bundle.dodgeTracks do
			if oldTrack.IsPlaying then
				oldTrack:Stop(dodgeCfg.ANIMATION_FADE_TIME)
			end
		end
		local dodgeTrack = bundle.dodgeTracks[dirKey] or bundle.dodgeTracks.Forward
		if dodgeTrack then
			dodgeTrack:Play(dodgeCfg.ANIMATION_FADE_TIME, 1, 1)
			bundle.activeAttackTrack = dodgeTrack
		end
	end

	-- 滑るようなステップ移動（DISTANCE / SPEED 連動のイージング滑走）
	startLocalLunge(character, {
		startDelay = 0,
		lungeDuration = dodgeDuration,
		lockDuration = dodgeDuration,
		totalDistance = dodgeCfg.DISTANCE,
		easingStyle = dodgeCfg.EASING_STYLE,
		easingDirection = dodgeCfg.EASING_DIRECTION,
		overrideDirectionXZ = stepDirXZ,
		skipTargetStopper = true,
		isDodge = true,
		dodgeDirKey = dirKey,
	}, now)

	-- 無敵中であることが直感的に分かる軽いステップ演出（半透明シアンハイライト）
	local oldDodgeFx = character:FindFirstChild("CombatDodgeFlash")
	if oldDodgeFx then
		oldDodgeFx:Destroy()
	end
	local dodgeHighlight = Instance.new("Highlight")
	dodgeHighlight.Name = "CombatDodgeFlash"
	dodgeHighlight.FillColor = Color3.fromRGB(115, 240, 255)
	dodgeHighlight.OutlineColor = Color3.fromRGB(220, 255, 255)
	dodgeHighlight.FillTransparency = 0.65
	dodgeHighlight.OutlineTransparency = 0.2
	dodgeHighlight.Parent = character
	TweenService:Create(dodgeHighlight, TweenInfo.new(dodgeCfg.INVINCIBLE_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		FillTransparency = 1,
		OutlineTransparency = 1,
	}):Play()
	Debris:AddItem(dodgeHighlight, dodgeCfg.INVINCIBLE_DURATION + 0.05)

	-- 残量35未満の最後の1回ドッジでサーバー側 IsBurnout 判定と競合しないよう、先に Dodge を送信してからスタミナを消費する
	combatActionEvent:FireServer("Dodge")
	StaminaManager.Consume(staminaCfg.DASH_STAMINA_COST)
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end

	-- 右クリック長押し状態は被弾硬直中でもサーバーへ伝えておき、硬直解除フレームで遅延なくガード復帰できるようにする
	-- ※ 射撃 (range) / 狙撃 (sniper) カメラモード時は CameraController 側の狙撃ズーム専用とし、盾ガード・蹴りは無効化する
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
			return
		end
		if not isMeleeCameraMode() then
			return
		end
		isRightMouseDown = true
		if isLocalSprinting then
			stopLocalSprint(true)
		end
		if queuedNextAttack == "Slash" then
			queuedNextAttack = nil
		end
		if canUseCombatInput() and not activeLunge and os.clock() >= localAttackEndTime and os.clock() >= localDodgeEndTime then
			setLocalGuardState(true)
		else
			combatActionEvent:FireServer("GuardStart")
		end
		return
	end

	if not canUseCombatInput() then
		return
	end

	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		executeLocalDodge()
		return
	end

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if not isMeleeCameraMode() then
			return
		end
		if os.clock() < localDodgeEndTime then
			return
		end
		if isLocalSprinting then
			stopLocalSprint(true)
		end
		handleLocalAttackInput()
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		if isLocalSprinting then
			stopLocalSprint(true)
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		local wasDown = isRightMouseDown
		isRightMouseDown = false
		if queuedNextAttack == "Kick" or queuedNextAttack == "MmaKick" or queuedNextAttack == "SpinKick" then
			queuedNextAttack = nil
		end
		if isLocalGuarding then
			setLocalGuardState(false)
		elseif wasDown then
			combatActionEvent:FireServer("GuardEnd")
		end
	end
end)

localPlayer:GetAttributeChangedSignal("CameraMode"):Connect(function()
	if not isMeleeCameraMode() then
		local wasDown = isRightMouseDown
		isRightMouseDown = false
		queuedNextAttack = nil
		if isLocalGuarding then
			setLocalGuardState(false)
		elseif wasDown then
			combatActionEvent:FireServer("GuardEnd")
		end
	end
end)

GuiService.MenuOpened:Connect(function()
	isRightMouseDown = false
	queuedNextAttack = nil
	stopLocalSprint(false)
	setLocalGuardState(false)
end)

combatActionEvent.OnClientEvent:Connect(function(action: unknown, arg1: unknown, arg2: unknown, arg3: unknown, arg4: unknown, arg5: unknown)
	if action == "Slash" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		local step = if typeof(arg2) == "number" then arg2 else 1
		activeTrails[character] = {
			character = character,
			step = step,
			startTime = os.clock(),
		}
		playCombatSound("SwordSwing", character, (step - 1) * 0.05)
	elseif action == "BreakShot" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		local breakCfg = CombatConfig.BREAK_SHOT
		activeTrails[character] = {
			character = character,
			step = 3,
			startTime = os.clock(),
			duration = breakCfg.DURATION,
			startRatio = breakCfg.TRAIL_START_RATIO,
			endRatio = breakCfg.TRAIL_END_RATIO,
		}
		playCombatSound("SwordSwing", character, -0.08)
	elseif action == "NpcSlash" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		local step = if typeof(arg2) == "number" then arg2 else 1
		activeTrails[arg1] = {
			character = arg1,
			step = step,
			startTime = os.clock(),
		}
		playCombatSound("SwordSwing", arg1, (step - 1) * 0.05)
	elseif action == "HitReact" or action == "AttackRecoil" then
		-- 被弾 または 盾に弾かれたとき: 攻撃・前進・ガードを即座に中断して硬直＋モーション＋押し戻し
		local reactionKey = if typeof(arg1) == "string" then arg1 else "Small"
		local stunDuration = if typeof(arg2) == "number" then arg2 else 0.25
		local pushDir = if typeof(arg3) == "Vector3" then arg3 else Vector3.zero
		local pushSpeed = if typeof(arg4) == "number" then arg4 else 0
		local pushDuration = if typeof(arg5) == "number" then arg5 else 0

		-- よろけ中 1.5 秒以内に追撃を喰らった場合も、よろけを解除して新しい攻撃の硬直時間で上書きする
		localStunnedUntil = os.clock() + stunDuration
		stopActiveLunge(false)
		stopLocalSprint(false, true)
		isLocalKicking = false
		localComboStep = 0
		localAttackEndTime = 0
		queuedNextAttack = nil
		if isLocalGuarding then
			setLocalGuardState(false, true)
		end

		local character = localPlayer.Character
		if character then
			activeTrails[character] = nil
			local swordModel = character:FindFirstChild("EquippedMedievalSword")
			local trail = swordModel and swordModel:FindFirstChild("SlashTrail", true)
			if trail and trail:IsA("Trail") then
				trail.Enabled = false
			end
		end

		local bundle = localBundle
		if bundle then
			if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
				bundle.activeAttackTrack:Stop(0.05)
			end
			for _, oldTrack in bundle.dodgeTracks do
				if oldTrack.IsPlaying then
					oldTrack:Stop(0.05)
				end
			end
			for _, oldTrack in bundle.hitReactTracks do
				if oldTrack.IsPlaying then
					oldTrack:Stop(0.05)
				end
			end
			local track = bundle.hitReactTracks[reactionKey]
			if track then
				local playSpeed = 1
				if reactionKey ~= "FaceCrumple" and reactionKey ~= "Blowback" then
					local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey :: CombatConfig.HitReactionKey)
					playSpeed = math.clamp(reactionCfg.DURATION / math.max(stunDuration, 0.1), 0.50, 1.25)
				end
				track:Play(0.05, 1, playSpeed)
				track:AdjustSpeed(playSpeed)
			end
		end

		if pushSpeed > 0 and pushDuration > 0 then
			applyLocalPushback(pushDir, pushSpeed, pushDuration)
		end
	elseif action == "GuardBlocked" then
		-- 盾ガード成功: 短いガード硬直＋微量のガードバック（ガード側が有利にすぐ反撃可能）
		local guardStun = if typeof(arg1) == "number" then arg1 else 0.16
		local pushDir = if typeof(arg2) == "Vector3" then arg2 else Vector3.zero
		local pushSpeed = if typeof(arg3) == "number" then arg3 else 10
		local pushDuration = if typeof(arg4) == "number" then arg4 else 0.09

		localGuardStunnedUntil = math.max(localGuardStunnedUntil, os.clock() + guardStun)
		applyLocalPushback(pushDir, pushSpeed, pushDuration)
	elseif action == "HitEffect" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local damage = if typeof(arg2) == "number" then arg2 else 0
			local reactionKey = if typeof(arg3) == "string" then arg3 else "Small"
			local hitKind = if typeof(arg4) == "string" then arg4 else "Hit"
			local attackKind = if typeof(arg5) == "string" then arg5 else "Slash"
			playHitVisualEffect(arg1, damage, reactionKey, hitKind)

			if hitKind == "Blocked" then
				playCombatSound("GuardBlock", arg1)
			elseif hitKind == "BreakShot" then
				playCombatSound("SwordHit", arg1, -0.10)
				playCombatSound("KickHit", arg1, -0.08)
			elseif hitKind == "Hit" or hitKind == "GuardBreak" or hitKind == "CounterHit" then
				if attackKind == "Kick" then
					playCombatSound("KickHit", arg1)
					if reactionKey == "FaceCrumple" then
						playKickHeartEffect(arg1)
					end
				else
					local pitchBoost = if hitKind == "CounterHit" then 0.08 else 0
					playCombatSound("SwordHit", arg1, pitchBoost)
				end
			end
		end
	end
end)

local function setCharacterSwordTrail(character: Model, enabled: boolean)
	local trail: Trail? = nil
	if localBundle and localBundle.character == character then
		if not localBundle.swordTrail or not localBundle.swordTrail.Parent then
			local swordModel = character:FindFirstChild("EquippedMedievalSword")
			local found = swordModel and swordModel:FindFirstChild("SlashTrail", true)
			localBundle.swordTrail = if found and found:IsA("Trail") then found else nil
		end
		trail = localBundle.swordTrail
	else
		local swordModel = character:FindFirstChild("EquippedMedievalSword")
			or character:FindFirstChild("MedievalSword")
		local found = swordModel and swordModel:FindFirstChild("SlashTrail", true)
		if found and found:IsA("Trail") then
			trail = found
		end
	end

	if trail then
		trail.Enabled = enabled
	end
end

RunService.Stepped:Connect(function(_, dt: number)
	local now = os.clock()

	-- 硬直・ガード硬直終了時の移動速度・ガード復帰処理
	if localStunnedUntil > 0 and now >= localStunnedUntil then
		localStunnedUntil = 0
	end
	if localDodgeEndTime > 0 and now >= localDodgeEndTime then
		localDodgeEndTime = 0
	end
	if localGuardStunnedUntil > 0 and now >= localGuardStunnedUntil then
		localGuardStunnedUntil = 0
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and not activeLunge and now >= localStunnedUntil then
			humanoid.WalkSpeed = if isLocalGuarding
				then CombatConfig.DEFAULT_WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
				elseif isLocalSprinting then CombatConfig.SPRINT_SPEED
				else CombatConfig.DEFAULT_WALK_SPEED
		end
	end
	-- いずれかの硬直が解除された時点で右クリックが継続入力中なら即座にガードへ移行する
	if
		not isLocalGuarding
		and not isLocalSprinting
		and isRightClickHeld()
		and isMeleeCameraMode()
		and not activeLunge
		and now >= localAttackEndTime
		and now >= localDodgeEndTime
		and now >= localStunnedUntil
		and now >= localGuardStunnedUntil
		and canUseCombatInput()
	then
		setLocalGuardState(true)
	end
	-- よろけ硬直（1.5秒）解除後：何も入力がなければそのまま倒れ、移動・ガード・攻撃・ドッジ入力があれば即キャンセル
	if localStunnedUntil == 0 and localBundle then
		local staggerTrack = localBundle.hitReactTracks.FaceCrumple
		if staggerTrack and staggerTrack.IsPlaying then
			local character = localPlayer.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local hasMoveInput = isAnyMovementKeyDown() or (humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.05)
			if isLocalGuarding or isRightClickHeld() or hasMoveInput or activeLunge ~= nil or now < localAttackEndTime or now < localDodgeEndTime then
				stopLocalStaggerAnimation(0.10)
			end
		end
	end

	-- スプリント（ラン）中の速度維持・進行方向向き制御・スタミナ消費ループ
	if isLocalSprinting then
		local staminaCfg = CombatConfig.STAMINA_SETTINGS
		local character = localPlayer.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if
			not character
			or not rootPart
			or not rootPart:IsA("BasePart")
			or not humanoid
			or humanoid.Health <= 0
			or not canUseCombatInput()
			or isLocalGuarding
			or activeLunge ~= nil
			or not isShiftDown()
			or StaminaManager.IsBurnout()
			or not StaminaManager.CanConsume(staminaCfg.SPRINT_STAMINA_COST)
		then
			stopLocalSprint(true)
		else
			if humanoid.WalkSpeed ~= CombatConfig.SPRINT_SPEED then
				humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
			end

			-- スプリント中は進行方向にヒューマノイドを向ける (Orient Rotation to Movement)
			local moveDir = humanoid.MoveDirection
			local flatDir = Vector3.new(moveDir.X, 0, moveDir.Z)
			if flatDir.Magnitude > 0.05 then
				local targetRot = CFrame.lookAt(rootPart.Position, rootPart.Position + flatDir.Unit)
				rootPart.CFrame = rootPart.CFrame:Lerp(targetRot, math.clamp(dt * 25, 0, 1))
			end

			-- 移動中・静止中に関わらず 0.8秒ごとに 1 スタミナを消費
			sprintStaminaTimer += dt
			if sprintStaminaTimer >= staminaCfg.SPRINT_STAMINA_INTERVAL then
				local count = math.floor(sprintStaminaTimer / staminaCfg.SPRINT_STAMINA_INTERVAL)
				sprintStaminaTimer -= (count * staminaCfg.SPRINT_STAMINA_INTERVAL)

				local consume = count * staminaCfg.SPRINT_STAMINA_COST
				local success, remaining = StaminaManager.Consume(consume)
				if not success or remaining <= 0 then
					stopLocalSprint(true)
				end
			end
		end
	end

	if queuedNextAttack and now >= localCanChainAt and canUseCombatInput() and isMeleeCameraMode() then
		if queuedNextAttack == "SpinKick" or (isRightClickHeld() and localComboStep == 2) then
			executeLocalSpinKick(now)
		elseif queuedNextAttack == "MmaKick" or (isRightClickHeld() and localComboStep == 1) then
			executeLocalMmaKick(now)
		elseif queuedNextAttack == "Kick" or isRightClickHeld() then
			executeLocalFrontKick(now)
		elseif not isLocalGuarding and localComboStep > 0 and localComboStep < CombatConfig.MAX_COMBO_STEP then
			executeLocalComboStep(localComboStep + 1, now)
		else
			queuedNextAttack = nil
		end
	end

	if localAttackEndTime > 0 and now >= localAttackEndTime then
		localAttackEndTime = 0
		isLocalKicking = false
		if localComboStep >= CombatConfig.MAX_COMBO_STEP then
			localComboStep = 0
		end
		if not activeLunge and not isLocalSprinting and isRightClickHeld() and isMeleeCameraMode() and canUseCombatInput() then
			setLocalGuardState(true)
		end
	end

	updateActiveLunge(now, dt)
	updateHeartLockVisuals()

	for character, window in activeTrails do
		if not character.Parent then
			activeTrails[character] = nil
			continue
		end

		local cfg = CombatConfig.getAttackConfig(window.step)
		local totalDur = window.duration or cfg.DURATION
		local startRatio = window.startRatio or cfg.TRAIL_START_RATIO
		local endRatio = window.endRatio or cfg.TRAIL_END_RATIO
		local elapsed = now - window.startTime
		if elapsed >= totalDur then
			setCharacterSwordTrail(character, false)
			activeTrails[character] = nil
		else
			local progress = elapsed / totalDur
			local enabled = progress >= startRatio and progress <= endRatio
			setCharacterSwordTrail(character, enabled)
		end
	end
end)
