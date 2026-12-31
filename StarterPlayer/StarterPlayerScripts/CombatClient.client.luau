--!strict
-- 左クリック（melee モード時）: 3連撃コンボ（右クリックが押されていない場合）
-- 1撃目後、2発目に右クリック押下中 + 左クリック（melee モード時）: 回転蹴り 派生（2連撃で終了・ガード崩し）
-- 剣2連撃後、3発目に右クリック押下中 + 左クリック（melee モード時）: 飛び回し蹴り 派生（3連撃で終了・ガード崩し）
-- ニュートラル時に右クリック押下中 + 左クリック（melee モード時）: 前蹴り（FrontKick・ガード崩し）
-- 右クリック長押し（melee モード時）: 盾ガード（剣撃防御・微量ガードバック・ガード側有利フレーム・移動速度半分／開始5F以内はジャストガードで発光＆相手硬直+10F＆ダッシュキャンセル不可）
-- ジャストガード成功後5F以内に左クリック（melee モード時）: パリィ発動（ガード不能・ダメージ10・ひるみ発生・剣撃モーション中にもヒット可能）
-- シフト / Q（＋WASD）: 8スタッド滑走ステップ（ドッジ・スタミナ35消費・移動開始から30Fは打撃・蹴り無敵／方向キー無入力は後方ドッジ／前方・左右は継続入力でスプリント移行、バーンアウト中は不可）
-- ドッジ中に左クリック（melee モード時）: ダッシュ攻撃へ派生（前方: 突き6スタッド／左右: 回転足払い12スタッド／後方: 回転斬り上げ10スタッド・転換時に無敵即解除）
-- 通常3連撃の攻撃判定開始〜終了+5F（ガード弾かれ直後も含む）にシフト / Q: 剣撃／弾かれモーションをキャンセルしてドッジへ移行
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
local GroundAoeTelegraph = require(ReplicatedStorage:WaitForChild("GroundAoeTelegraph"))
local StaminaManager = require(script.Parent:WaitForChild("StaminaManager"))

-- 親オブジェクト経由の取得
local localPlayer = Players.LocalPlayer
local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local combatActionEvent = remotesFolder:WaitForChild("CombatAction") :: RemoteEvent

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE

-- 型定義
type CharacterTrackBundle = {
	character: Model,
	slashTracks: { [number]: AnimationTrack },
	kickTrack: AnimationTrack?,
	mmaKickTrack: AnimationTrack?,
	spinKickTrack: AnimationTrack?,
	parryTrack: AnimationTrack?,
	breakShotTrack: AnimationTrack?,
	slashSkillTrack: AnimationTrack?,
	tackleTrack: AnimationTrack?,
	dropKickTrack: AnimationTrack?,
	tacklePostWalkTrack: AnimationTrack?,
	bodySlamGrabTrack: AnimationTrack?,
	bodySlamThrowTrack: AnimationTrack?,
	bodySlamVictimTrack: AnimationTrack?,
	smiteTrack: AnimationTrack?,
	ichimonjiTrack: AnimationTrack?,
	stabTrack: AnimationTrack?,
	burnPanicTrack: AnimationTrack?,
	guardTrack: AnimationTrack?,
	gunShieldStanceTrack: AnimationTrack?,
	dodgeTracks: { [string]: AnimationTrack },
	dashAttackTracks: { [string]: AnimationTrack },
	jumpSlashTrack: AnimationTrack?,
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
	isInRange: boolean,
	hasBeenGrazed: boolean,
	prevSignedDist: number?,
	isFading: boolean,
	attrConn: RBXScriptConnection?,
}

type BreakShotOverlayRefs = {
	gui: ScreenGui,
	rotContainer: Frame,
	leftDark: Frame,
	rightDark: Frame,
	leftSoftEdge: Frame,
	rightSoftEdge: Frame,
	isVisible: boolean,
	lastViewportSize: Vector2,
	lastSlitWidthPx: number,
	fadeToken: number,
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
	isSkillLunge: boolean?,
	stopOnContactLock: boolean?,
}

type LocalTackleState = {
	character: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	phase: "Running" | "PostWalking",
	startTime: number,
	runEndTime: number,
	postWalkEndTime: number,
	dirXZ: Vector3,
	attachment: Attachment,
	linearVelocity: LinearVelocity,
	alignOrientation: AlignOrientation,
	prevAutoRotate: boolean,
	prevJumpEnabled: boolean,
}

type LocalBodySlamArcState = {
	character: Model,
	rootPart: BasePart,
	startTime: number,
	startPos: Vector3,
	endPos: Vector3,
	fwdUnit: Vector3,
	jumpStartDelay: number,
	jumpEndDelay: number,
	peakHeight: number,
	anchoredActive: boolean,
	prevAnchored: boolean,
}

type LocalSmiteArcState = {
	character: Model,
	rootPart: BasePart,
	startTime: number,
	startPos: Vector3,
	endPos: Vector3,
	fwdUnit: Vector3,
	takeoffDelay: number,
	apexDelay: number,
	impactDelay: number,
	peakHeight: number,
	anchoredActive: boolean,
	prevAnchored: boolean,
}

type ActiveLungeState = {
	character: Model,
	rootPart: BasePart,
	humanoid: Humanoid,
	startTime: number,
	startPos: Vector3,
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
	isSkillLunge: boolean,
	stopOnContactLock: boolean,
	stoppedOnContact: boolean,
	wasdHeldContinuously: boolean,
	prevProgress: number,
	attachment: Attachment,
	linearVelocity: LinearVelocity,
	jumpWasEnabled: boolean,
}

type LocalJumpSlashState = {
	character: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	track: AnimationTrack?,
	startTime: number,
	holdingPose: boolean,
	landed: boolean,
	landEndTime: number,
	trailEnabled: boolean,
}

type PitchRigEntry = {
	rootJoint: Motor6D,
	baseRootC0: CFrame,
	neck: Motor6D?,
	baseNeckC0: CFrame?,
	leftHip: Motor6D?,
	baseLeftHipC0: CFrame?,
	rightHip: Motor6D?,
	baseRightHipC0: CFrame?,
	currentPitch: number,
}

type VisualBullet = {
	part: BasePart,
	position: Vector3,
	velocity: Vector3,
	distanceTraveled: number,
	maxRange: number,
	raycastParams: RaycastParams,
}

type LocalJumpBoostState = {
	character: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	dirXZ: Vector3,
	speed: number,
	startTime: number,
	sawAirborne: boolean,
	attachment: Attachment,
	linearVelocity: LinearVelocity,
}

-- ファイル内の変数
local localBundle: CharacterTrackBundle? = nil
local activeTrails: { [Model]: TrailWindow } = {}
local activeHearts: { [Model]: HeartEffectEntry } = {}
local characterPitchRigs: { [Model]: PitchRigEntry } = {}
local activeVisualBullets: { VisualBullet } = {}
local breakShotOverlay: BreakShotOverlayRefs? = nil

local isLeftMouseDown = false
local isRightMouseDown = false
local isLocalGuarding = false
local isLocalGunShieldStance = false
local isLocalRangedModeSent = false
local isLocalSniperAiming = false
local localLastShotTime = 0
local localBarrelIndex = 1
local lastSentGunShieldPitch = 0
local lastGunShieldPitchSyncAt = 0
local isLocalSprinting = false
local sprintStaminaTimer = 0.0
local activeLunge: ActiveLungeState? = nil
local activeJumpBoost: LocalJumpBoostState? = nil
local savedJumpEnabledBeforeLunge: boolean? = nil
local localBaseJumpPower = 50
local localBaseJumpHeight = 7.2

local localComboStep = 0
local localAttackStartTime = 0
local localAttackEndTime = 0
local localCanChainAt = 0 -- ターゲットコンボ次段専用キャンセル時刻
local localKickCanChainAt = 0 -- 蹴り派生（MmaKick / SpinKick）専用キャンセル時刻
local localComboResetAt = 0
local localKickComboResetAt = 0
local localFinishCooldownUntil = 0
local localStunnedUntil = 0
local localHitReactToken = 0
local localPushbackToken = 0
local localPushbackConn: RBXScriptConnection? = nil
local isLocalRecoilStunned = false
local localGuardStunnedUntil = 0
local localParryWindowUntil = 0
local localJustGuardForceSlashUntil = 0
local localDodgeEndTime = 0
local localDodgeCooldownUntil = 0
local localSlashDodgeCancelStartAt = 0 -- ドッジ（回避）キャンセル専用ウィンドウ開始
local localSlashDodgeCancelUntil = 0 -- ドッジ（回避）キャンセル専用ウィンドウ終了
local localSlashSkillCancelStartAt = 0 -- 剣撃からのスキルキャンセル（空振り含む）専用開始
local localSlashSkillCancelUntil = 0 -- 剣撃からのスキルキャンセル（空振り含む）専用終了
local localSkillCancelStartAt = 0 -- ヒット／通常ガード弾かれ時のサーバー付与スキルキャンセル開始
local localSkillCancelUntil = 0 -- ヒット／通常ガード弾かれ時のサーバー付与スキルキャンセル終了
local localBreakShotCancelStartAt = 0
local localBreakShotCancelUntil = 0
local localSlashSkillCooldownUntil = 0
local localSlashSkillToken = 0
local localTackleCooldownUntil = 0
local activeTackle: LocalTackleState? = nil
local localBodySlamCooldownUntil = 0
local localBodySlamEndTime = 0
local localBodySlamToken = 0
local isLocalBodySlamming = false
local localBlowCooldownUntil = 0
local localBlowEndTime = 0
local localBlowToken = 0
local isLocalBlowing = false
local smiteState: {
	cooldownUntil: number,
	endTime: number,
	token: number,
	active: boolean,
	prevAutoRotate: boolean,
	prevJumpEnabled: boolean,
	arc: LocalSmiteArcState?,
} = {
	cooldownUntil = 0,
	endTime = 0,
	token = 0,
	active = false,
	prevAutoRotate = true,
	prevJumpEnabled = true,
	arc = nil,
}
local smiteApi: { [string]: any } = {}
local ichimonji: { [string]: any } = {
	cooldownUntil = 0,
	endTime = 0,
	token = 0,
	active = false,
	flameSessions = {} :: { [Model]: number },
}
local stab: { [string]: any } = {
	cooldownUntil = 0,
	startTime = 0,
	endTime = 0,
	token = 0,
	active = false,
	stoppedOnContact = false,
	dirXZ = Vector3.new(0, 0, -1),
	prevDist = 0,
	att = nil :: Attachment?,
	vel = nil :: LinearVelocity?,
}
local burn: { [string]: any } = {
	active = nil :: any,
	fxSessions = {} :: { [Model]: number },
}
local knockdown: { [string]: any } = {
	active = false,
	canUkemi = false,
	phase = "None", -- "None" | "Airborne" | "Down" | "Getup"
	landedAt = 0,
	lastUkemiPressAt = 0,
	bufferedAction = nil :: any,
	animTrack = nil :: AnimationTrack?,
	token = 0,
}
local bodySlamPrevAutoRotate = true
local bodySlamPrevJumpEnabled = true
local activeBodySlamArc: LocalBodySlamArcState? = nil
local isLocalGrabbed = false
local localGrabbedEndTime = 0
local grabbedPrevAutoRotate = true
local grabbedPrevJumpEnabled = true
local activeGrabbedArc: LocalBodySlamArcState? = nil
local queuedSkillAction: ("SlashSkill" | "Tackle" | "BodySlam" | "Blow" | "Smite" | "Ichimonji" | "Stab")? = nil
local isLocalKicking = false
local queuedNextAttack: ("Slash" | "Kick" | "MmaKick" | "SpinKick")? = nil
local queuedBreakShotTarget: Model? = nil
local queuedJumpSlash = false
local queuedLandingSlash3 = false
local queuedLandingDodge = false
local activeJumpSlash: LocalJumpSlashState? = nil
local serverGroundAoeHandles: { [string]: GroundAoeTelegraph.TelegraphHandle } = {}

type PreInputAction = {
	kind: "Attack" | "Skill" | "Dodge" | "StanceSwitch",
	skillName: string?,
	dodgeDirXZ: Vector3?,
	dodgeDirKey: string?,
	fromDoubleTap: boolean?,
	doubleTapKey: Enum.KeyCode?,
	targetMode: ("melee" | "range")?,
	queuedAt: number,
}

local preInputBuffer: PreInputAction? = nil
local inputState: { [string]: any } = {
	stanceSwitchUntil = 0,
	stanceSwitchPrevJumpEnabled = nil :: boolean?,
	pendingStanceSwitchMode = nil :: ("melee" | "range")?,
	wasdLastReleasedAt = {} :: { [Enum.KeyCode]: number },
	activeDoubleTapSprintKey = nil :: Enum.KeyCode?,
}

function inputState.isMovementKeyCode(keyCode: Enum.KeyCode): boolean
	return keyCode == Enum.KeyCode.W
		or keyCode == Enum.KeyCode.A
		or keyCode == Enum.KeyCode.S
		or keyCode == Enum.KeyCode.D
end

localPlayer:SetAttribute("IsDashing", false)
localPlayer:SetAttribute("IsSprinting", false)
localPlayer:SetAttribute("IsSmiting", false)
if localPlayer:GetAttribute("BreakShotSlitWidthScale") == nil then
	localPlayer:SetAttribute("BreakShotSlitWidthScale", CombatConfig.BREAK_SHOT.DEFAULT_SLIT_WIDTH_SCALE)
end

local function isRightClickHeld(): boolean
	return isRightMouseDown or inputState.isTouchRightDown == true or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
end

local function isMeleeCameraMode(): boolean
	local mode = localPlayer:GetAttribute("CameraMode")
	return mode == nil or mode == "melee"
end

-- 腰撃ち（range）／狙撃（sniper）カメラモード中はガンシールド構え対象とする
local function isGunShieldCameraMode(): boolean
	local mode = localPlayer:GetAttribute("CameraMode")
	return mode == "range" or mode == "sniper"
end

-- スナイパー（狙撃ズーム）モード中か判定する
local function isSniperCameraMode(): boolean
	return localPlayer:GetAttribute("CameraMode") == "sniper"
end

-- 現在の状態に応じた目標歩行速度（盾ガード中・スナイパーモード中は通常の GUARD_SPEED_MULTIPLIER 倍）
local function getDesiredLocalWalkSpeed(): number
	if isLocalGuarding or isSniperCameraMode() then
		return CombatConfig.DEFAULT_WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
	elseif isLocalSprinting then
		return CombatConfig.SPRINT_SPEED
	end
	return CombatConfig.DEFAULT_WALK_SPEED
end

local function isDodgeKeyCode(keyCode: Enum.KeyCode): boolean
	return keyCode == Enum.KeyCode.LeftShift
		or keyCode == Enum.KeyCode.RightShift
		or keyCode == Enum.KeyCode.Q
end

local function isDodgeKeyDown(): boolean
	if inputState.isTouchDodgeDown == true then
		return true
	end
	if UserInputService:GetFocusedTextBox() then
		return false
	end
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
		or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		or UserInputService:IsKeyDown(Enum.KeyCode.Q)
end

local function isDodgeOrDoubleTapKeyDown(): boolean
	if UserInputService:GetFocusedTextBox() then
		return false
	end
	if isDodgeKeyDown() then
		return true
	end
	if inputState.activeDoubleTapSprintKey ~= nil then
		return UserInputService:IsKeyDown(Enum.KeyCode.W)
			or UserInputService:IsKeyDown(Enum.KeyCode.A)
			or UserInputService:IsKeyDown(Enum.KeyCode.S)
			or UserInputService:IsKeyDown(Enum.KeyCode.D)
	end
	return false
end

local function isAnyMovementKeyDown(): boolean
	if not UserInputService:GetFocusedTextBox() then
		if
			UserInputService:IsKeyDown(Enum.KeyCode.W)
			or UserInputService:IsKeyDown(Enum.KeyCode.A)
			or UserInputService:IsKeyDown(Enum.KeyCode.S)
			or UserInputService:IsKeyDown(Enum.KeyCode.D)
		then
			return true
		end
	end
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.MoveDirection.Magnitude > 0.05 then
		return true
	end
	return false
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
	local parryTrack = loadTrack(animator, CombatConfig.PARRY_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local breakShotTrack = loadTrack(animator, CombatConfig.BREAK_SHOT.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local slashSkillTrack = loadTrack(animator, CombatConfig.SLASH_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local tackleTrack = loadTrack(animator, CombatConfig.TACKLE_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, true)
	local dropKickTrack = loadTrack(animator, CombatConfig.DROP_KICK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local tacklePostWalkTrack = loadTrack(
		animator,
		CombatConfig.MOVEMENT_ANIMATIONS.ANIMATION_IDS.WalkForward or "",
		Enum.AnimationPriority.Action2,
		true
	)
	local bodySlamGrabTrack = loadTrack(animator, CombatConfig.BODY_SLAM_SKILL.GRAB_ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local bodySlamThrowTrack = loadTrack(animator, CombatConfig.BODY_SLAM_SKILL.THROW_ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local bodySlamVictimTrack = loadTrack(animator, CombatConfig.BODY_SLAM_SKILL.VICTIM_ANIMATION_ID, Enum.AnimationPriority.Action4, false)
	local smiteTrack = loadTrack(animator, CombatConfig.SMITE_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local ichimonjiTrack = loadTrack(animator, CombatConfig.ICHIMONJI_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local stabTrack = loadTrack(animator, CombatConfig.STAB_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local burnPanicTrack = loadTrack(animator, CombatConfig.ELEMENT_STATUS.BURN.ANIMATION_ID, Enum.AnimationPriority.Action4, true)
	local guardTrack = loadTrack(animator, CombatConfig.GUARD_ANIMATION_ID, Enum.AnimationPriority.Action2, true)
	local gunShieldStanceTrack = loadTrack(animator, CombatConfig.GUN_SHIELD_STANCE.ANIMATION_ID, Enum.AnimationPriority.Action2, true)

	local dodgeTracks: { [string]: AnimationTrack } = {}
	for dirKey, animId in pairs(CombatConfig.DODGE_SETTINGS.ANIMATION_IDS :: { [string]: string }) do
		local track = loadTrack(animator, animId, Enum.AnimationPriority.Action3, false)
		if track then
			dodgeTracks[dirKey] = track
		end
	end

	local dashAttackTracks: { [string]: AnimationTrack } = {}
	for dirKey, dashCfg in CombatConfig.DASH_ATTACKS do
		local track = loadTrack(animator, dashCfg.ANIMATION_ID, Enum.AnimationPriority.Action, false)
		if track then
			dashAttackTracks[dirKey] = track
		end
	end

	local jumpSlashTrack = loadTrack(animator, CombatConfig.JUMP_SLASH_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)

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
		parryTrack = parryTrack,
		breakShotTrack = breakShotTrack,
		slashSkillTrack = slashSkillTrack,
		tackleTrack = tackleTrack,
		dropKickTrack = dropKickTrack,
		tacklePostWalkTrack = tacklePostWalkTrack,
		bodySlamGrabTrack = bodySlamGrabTrack,
		bodySlamThrowTrack = bodySlamThrowTrack,
		bodySlamVictimTrack = bodySlamVictimTrack,
		smiteTrack = smiteTrack,
		ichimonjiTrack = ichimonjiTrack,
		stabTrack = stabTrack,
		burnPanicTrack = burnPanicTrack,
		guardTrack = guardTrack,
		gunShieldStanceTrack = gunShieldStanceTrack,
		dodgeTracks = dodgeTracks,
		dashAttackTracks = dashAttackTracks,
		jumpSlashTrack = jumpSlashTrack,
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
	if character:GetAttribute("IsStunned") == true or character:GetAttribute("IsGuardStunned") == true or character:GetAttribute("IsBurning") == true or burn.active ~= nil then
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
			bundle.guardTrack:Play(CombatConfig.GUARD_FADE_IN_TIME / FRAME_RATE)
		end
	else
		if bundle.guardTrack.IsPlaying then
			bundle.guardTrack:Stop(CombatConfig.GUARD_FADE_OUT_TIME / FRAME_RATE)
		end
	end
end

-- ひるみ硬直（90F）解除後、移動・ガード・攻撃・ドッジ入力があった際にひるみ（倒れ）モーションを即座にキャンセルする
local function stopLocalFlinchAnimation(fadeTime: number?)
	local bundle = localBundle
	local flinchTrack: AnimationTrack?
	if not bundle then
		return
	end
	flinchTrack = bundle.hitReactTracks.FaceCrumple
	if flinchTrack and flinchTrack.IsPlaying then
		flinchTrack:Stop(fadeTime or (6 / FRAME_RATE))
	end
end

local function setLocalGuardState(wantGuard: boolean, suppressServerNotify: boolean?)
	if isLocalGuarding == wantGuard then
		return
	end
	isLocalGuarding = wantGuard
	if wantGuard then
		stopLocalFlinchAnimation(5 / FRAME_RATE)
		-- 1撃目・2撃目直後のコンボ／蹴り派生受付中は右クリック→左クリックの蹴り派生（MmaKick / SpinKick）を成立させるため comboStep を維持する
		if not ((localComboStep == 1 or localComboStep == 2) and os.clock() <= math.max(localComboResetAt, localKickComboResetAt)) then
			localComboStep = 0
			localComboResetAt = 0
			localKickComboResetAt = 0
		end
		queuedNextAttack = nil
	elseif not suppressServerNotify then
		localComboStep = 0
		localComboResetAt = 0
		localKickComboResetAt = 0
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
			humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
end

-- スナイパーモード（sniper）の歩行速度（盾ガードと同速）をクライアント・サーバー間で同期する
local function syncLocalSniperAimState(suppressServerNotify: boolean?)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local wantSniper = isSniperCameraMode()
		and localPlayer:GetAttribute("IsLoggedIn") == true
		and not GuiService.MenuIsOpen
		and character ~= nil
		and humanoid ~= nil
		and humanoid.Health > 0
	local now = os.clock()

	if isLocalSniperAiming ~= wantSniper then
		isLocalSniperAiming = wantSniper
		if not suppressServerNotify then
			combatActionEvent:FireServer(if wantSniper then "SniperAimStart" else "SniperAimEnd")
		end
	end

	if humanoid and humanoid.Health > 0 and not activeLunge and not activeJumpSlash and now >= localAttackEndTime and now >= localDodgeEndTime and now >= localStunnedUntil and now >= localGuardStunnedUntil then
		local desiredSpeed = getDesiredLocalWalkSpeed()
		if math.abs(humanoid.WalkSpeed - desiredSpeed) > 1e-3 then
			humanoid.WalkSpeed = desiredSpeed
		end
	end
end

-- サーバー側へ射撃モード（range / sniper）の滞在状態を同期する（残弾自動回復および射撃許可の基準）
local function syncLocalRangedModeState()
	local wantRanged = isGunShieldCameraMode() and (localPlayer:GetAttribute("IsLoggedIn") == true)
	if isLocalRangedModeSent ~= wantRanged then
		isLocalRangedModeSent = wantRanged
		combatActionEvent:FireServer(if wantRanged then "RangedModeStart" else "RangedModeEnd")
	end
end

-- ガンシールド構えアニメーション（左腕前・盾表面上向き・右手中間支え・脚ウェイト0で歩行合成対応）の再生／停止を同期する
local function syncGunShieldStanceAnimation(active: boolean)
	local bundle = localBundle
	local stanceCfg = CombatConfig.GUN_SHIELD_STANCE
	if not bundle or not bundle.gunShieldStanceTrack then
		return
	end

	if active then
		if not bundle.gunShieldStanceTrack.IsPlaying then
			bundle.gunShieldStanceTrack:Play(stanceCfg.FADE_IN_TIME / FRAME_RATE)
		end
	else
		if bundle.gunShieldStanceTrack.IsPlaying then
			bundle.gunShieldStanceTrack:Stop(stanceCfg.FADE_OUT_TIME / FRAME_RATE)
		end
	end
end

-- クライアント側でも即時（遅延ゼロ）で装備モデル（剣・盾）の表示／非表示を切り替える（サーバー側と同期）
local function setLocalEquipmentVisible(modelName: string, visible: boolean)
	local character = localPlayer.Character
	local equip = character and character:FindFirstChild(modelName)
	local parts: { BasePart } = {}

	if not equip then
		return
	end

	if equip:IsA("BasePart") then
		table.insert(parts, equip)
	else
		for _, descendant in equip:GetDescendants() do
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

local function setLocalSwordVisible(visible: boolean)
	setLocalEquipmentVisible("EquippedMedievalSword", visible)
end

local function setLocalShieldVisible(visible: boolean)
	setLocalEquipmentVisible("EquippedMedievalShield", visible)
end

local function syncLocalWeaponVisibility()
	setLocalSwordVisible((not isLocalGunShieldStance) and (not isLocalBodySlamming))
	setLocalShieldVisible((not isLocalBodySlamming) and (not isLocalBlowing))
end

local function setLocalGunShieldStance(wantStance: boolean, suppressServerNotify: boolean?)
	if isLocalGunShieldStance == wantStance then
		syncGunShieldStanceAnimation(wantStance)
		return
	end

	isLocalGunShieldStance = wantStance
	if wantStance then
		stopLocalFlinchAnimation(5 / FRAME_RATE)
		if isLocalGuarding then
			setLocalGuardState(false, true)
		end
	end

	syncGunShieldStanceAnimation(wantStance)
	syncLocalWeaponVisibility()
	if not wantStance then
		lastSentGunShieldPitch = 0
		lastGunShieldPitchSyncAt = 0
	end
	if not suppressServerNotify then
		combatActionEvent:FireServer(if wantStance then "GunShieldStanceStart" else "GunShieldStanceEnd")
	end
end

-- カメラ上下角（Pitch）に合わせて上半身（RootJoint・Neck）を傾け、両脚（Left Hip / Right Hip）で打ち消すためのリグ情報を取得する
local function getOrCreatePitchRig(character: Model): PitchRigEntry?
	local existing = characterPitchRigs[character]
	local hrp: Instance?
	local torso: Instance?
	local rootJoint: Instance?
	local neck: Instance?
	local leftHip: Instance?
	local rightHip: Instance?
	local entry: PitchRigEntry

	if existing then
		if existing.rootJoint.Parent ~= nil then
			return existing
		end
		characterPitchRigs[character] = nil
	end

	hrp = character:FindFirstChild("HumanoidRootPart")
	torso = character:FindFirstChild("Torso")
	if not hrp or not torso then
		return nil
	end
	rootJoint = hrp:FindFirstChild("RootJoint")
	if not rootJoint or not rootJoint:IsA("Motor6D") then
		return nil
	end

	neck = torso:FindFirstChild("Neck")
	leftHip = torso:FindFirstChild("Left Hip")
	rightHip = torso:FindFirstChild("Right Hip")

	entry = {
		rootJoint = rootJoint,
		baseRootC0 = rootJoint.C0,
		neck = if neck and neck:IsA("Motor6D") then neck else nil,
		baseNeckC0 = if neck and neck:IsA("Motor6D") then neck.C0 else nil,
		leftHip = if leftHip and leftHip:IsA("Motor6D") then leftHip else nil,
		baseLeftHipC0 = if leftHip and leftHip:IsA("Motor6D") then leftHip.C0 else nil,
		rightHip = if rightHip and rightHip:IsA("Motor6D") then rightHip else nil,
		baseRightHipC0 = if rightHip and rightHip:IsA("Motor6D") then rightHip.C0 else nil,
		currentPitch = 0,
	}
	characterPitchRigs[character] = entry

	character.AncestryChanged:Connect(function(_, parent)
		if not parent then
			characterPitchRigs[character] = nil
		end
	end)

	return entry
end

-- 上半身ピッチ回転を R6 Motor6D.C0 へ適用する（腰支点回転＋両脚打ち消し＋首の自然な追従）
local function applyCharacterAimPitch(entry: PitchRigEntry, pitch: number)
	local stanceCfg = CombatConfig.GUN_SHIELD_STANCE
	local pivot: Vector3
	local torsoPitchCF: CFrame
	local hipCancelRot: CFrame
	local neckExtraRot: CFrame

	if math.abs(pitch) < 1e-4 then
		entry.rootJoint.C0 = entry.baseRootC0
		if entry.leftHip and entry.baseLeftHipC0 and entry.leftHip.Parent then
			entry.leftHip.C0 = entry.baseLeftHipC0
		end
		if entry.rightHip and entry.baseRightHipC0 and entry.rightHip.Parent then
			entry.rightHip.C0 = entry.baseRightHipC0
		end
		if entry.neck and entry.baseNeckC0 and entry.neck.Parent then
			entry.neck.C0 = entry.baseNeckC0
		end
		return
	end

	pivot = Vector3.new(0, stanceCfg.WAIST_PIVOT_Y, 0)
	torsoPitchCF = CFrame.new(pivot) * CFrame.Angles(pitch, 0, 0) * CFrame.new(-pivot)
	hipCancelRot = CFrame.Angles(-pitch, 0, 0)
	neckExtraRot = CFrame.Angles(pitch * stanceCfg.NECK_EXTRA_PITCH_RATIO, 0, 0)

	entry.rootJoint.C0 = torsoPitchCF * entry.baseRootC0
	if entry.leftHip and entry.baseLeftHipC0 and entry.leftHip.Parent then
		entry.leftHip.C0 = CFrame.new(entry.baseLeftHipC0.Position) * hipCancelRot * entry.baseLeftHipC0.Rotation
	end
	if entry.rightHip and entry.baseRightHipC0 and entry.rightHip.Parent then
		entry.rightHip.C0 = CFrame.new(entry.baseRightHipC0.Position) * hipCancelRot * entry.baseRightHipC0.Rotation
	end
	if entry.neck and entry.baseNeckC0 and entry.neck.Parent then
		entry.neck.C0 = CFrame.new(entry.baseNeckC0.Position) * neckExtraRot * entry.baseNeckC0.Rotation
	end
end

-- 自分および他プレイヤーのガンシールド構え時上下傾きを毎フレーム滑らかに更新する
local function updateAllGunShieldAimPitches(dt: number)
	local stanceCfg = CombatConfig.GUN_SHIELD_STANCE
	local now = os.clock()
	local alpha: number
	local maxUp: number
	local maxDown: number
	local syncIntervalSec: number

	if not stanceCfg.AIM_PITCH_ENABLED then
		return
	end

	alpha = math.clamp(dt * stanceCfg.PITCH_LERP_SPEED, 0, 1)
	maxUp = math.rad(stanceCfg.MAX_PITCH_UP_DEG)
	maxDown = math.rad(stanceCfg.MAX_PITCH_DOWN_DEG)
	syncIntervalSec = stanceCfg.PITCH_SYNC_INTERVAL_FRAMES / FRAME_RATE

	-- 1. ローカルプレイヤーの上下傾き更新＋軽量同期送信
	do
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and humanoid and humanoid.Health > 0 then
			local targetPitch = 0
			if isLocalGunShieldStance then
				local camera = workspace.CurrentCamera
				if camera then
					local camPitch = math.asin(math.clamp(camera.CFrame.LookVector.Y, -1, 1))
					targetPitch = math.clamp(camPitch * stanceCfg.PITCH_FOLLOW_MULTIPLIER, -maxDown, maxUp)
				end
				if (now - lastGunShieldPitchSyncAt) >= syncIntervalSec and math.abs(targetPitch - lastSentGunShieldPitch) >= 0.015 then
					lastSentGunShieldPitch = targetPitch
					lastGunShieldPitchSyncAt = now
					combatActionEvent:FireServer("GunShieldPitch", targetPitch)
				end
			end

			local existing = characterPitchRigs[character]
			if targetPitch ~= 0 or (existing and math.abs(existing.currentPitch) > 1e-4) then
				local entry = existing or getOrCreatePitchRig(character)
				if entry then
					local nextPitch = entry.currentPitch + (targetPitch - entry.currentPitch) * alpha
					if math.abs(nextPitch) < 1e-3 and targetPitch == 0 then
						nextPitch = 0
					end
					entry.currentPitch = nextPitch
					applyCharacterAimPitch(entry, nextPitch)
				end
			end
		elseif character then
			characterPitchRigs[character] = nil
		end
	end

	-- 2. 他プレイヤーの上下傾き反映（属性 IsGunShieldStance / GunShieldAimPitch を参照）
	for _, otherPlayer in Players:GetPlayers() do
		if otherPlayer == localPlayer then
			continue
		end
		local otherChar = otherPlayer.Character
		if not otherChar then
			continue
		end
		local otherHum = otherChar:FindFirstChildOfClass("Humanoid")
		if not otherHum or otherHum.Health <= 0 then
			characterPitchRigs[otherChar] = nil
			continue
		end

		local isOtherAiming = otherChar:GetAttribute("IsGunShieldStance") == true
		local rawAttr = otherChar:GetAttribute("GunShieldAimPitch")
		local targetPitch = if isOtherAiming and typeof(rawAttr) == "number"
			then math.clamp(rawAttr, -maxDown, maxUp)
			else 0
		local existing = characterPitchRigs[otherChar]
		if targetPitch ~= 0 or (existing and math.abs(existing.currentPitch) > 1e-4) then
			local entry = existing or getOrCreatePitchRig(otherChar)
			if entry then
				local nextPitch = entry.currentPitch + (targetPitch - entry.currentPitch) * alpha
				if math.abs(nextPitch) < 1e-3 and targetPitch == 0 then
					nextPitch = 0
				end
				entry.currentPitch = nextPitch
				applyCharacterAimPitch(entry, nextPitch)
			end
		end
	end

	-- 3. 戦闘 NPC（敵）のガンシールド構え時上下傾き反映
	for _, child in workspace:GetChildren() do
		if not child:IsA("Model") or child:GetAttribute("IsCombatNPC") ~= true then
			continue
		end
		local npcHum = child:FindFirstChildOfClass("Humanoid")
		if not npcHum or npcHum.Health <= 0 then
			characterPitchRigs[child] = nil
			continue
		end
		local isNpcAiming = child:GetAttribute("IsGunShieldStance") == true
		local rawAttr = child:GetAttribute("GunShieldAimPitch")
		local targetPitch = if isNpcAiming and typeof(rawAttr) == "number"
			then math.clamp(rawAttr, -maxDown, maxUp)
			else 0
		local existing = characterPitchRigs[child]
		if targetPitch ~= 0 or (existing and math.abs(existing.currentPitch) > 1e-4) then
			local entry = existing or getOrCreatePitchRig(child)
			if entry then
				local nextPitch = entry.currentPitch + (targetPitch - entry.currentPitch) * alpha
				if math.abs(nextPitch) < 1e-3 and targetPitch == 0 then
					nextPitch = 0
				end
				entry.currentPitch = nextPitch
				applyCharacterAimPitch(entry, nextPitch)
			end
		end
	end
end

-- 現在の状態がガンシールド構え（腰撃ち／狙撃モード）を維持できるか判定する
local function canPlayLocalGunShieldStance(now: number): boolean
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not isGunShieldCameraMode() then
		return false
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return false
	end
	if not character or not humanoid or humanoid.Health <= 0 then
		return false
	end
	if
		isLocalGuarding
		or isLocalSprinting
		or activeLunge ~= nil
		or activeJumpSlash ~= nil
		or activeTackle ~= nil
		or isLocalBodySlamming
		or isLocalBlowing
		or smiteState.active
		or ichimonji.active
		or stab.active
		or burn.active ~= nil
		or isLocalGrabbed
		or now < localAttackEndTime
		or now < localDodgeEndTime
		or now < localStunnedUntil
		or now < localGuardStunnedUntil
	then
		return false
	end
	return true
end

function inputState.clearStanceSwitchLock(restoreJump: boolean)
	inputState.stanceSwitchUntil = 0
	if restoreJump and inputState.stanceSwitchPrevJumpEnabled ~= nil then
		local prev = inputState.stanceSwitchPrevJumpEnabled :: boolean
		inputState.stanceSwitchPrevJumpEnabled = nil
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Parent and humanoid.Health > 0 and not activeLunge and not activeTackle and not isLocalBodySlamming and not isLocalBlowing and not smiteState.active and not ichimonji.active and not stab.active then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, prev)
		end
	elseif not restoreJump then
		inputState.stanceSwitchPrevJumpEnabled = nil
	end
end

function inputState.startStanceSwitchLock(now: number)
	local lockFrames = CombatConfig.INPUT_SETTINGS.STANCE_SWITCH_LOCK_FRAMES
	inputState.stanceSwitchUntil = now + lockFrames / FRAME_RATE
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		if inputState.stanceSwitchPrevJumpEnabled == nil then
			inputState.stanceSwitchPrevJumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
		end
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end
end

-- 現在の全硬直のうち最も遅い終了時刻を返す（スキル／ダッシュ時は構え移行隙を除外可能）
function inputState.getActiveLockEndTime(now: number, excludeStanceLock: boolean?): number
	local maxEnd = 0
	if localAttackEndTime > maxEnd then
		maxEnd = localAttackEndTime
	end
	if localFinishCooldownUntil > maxEnd then
		maxEnd = localFinishCooldownUntil
	end
	if localDodgeEndTime > maxEnd then
		maxEnd = localDodgeEndTime
	end
	if localStunnedUntil > maxEnd then
		maxEnd = localStunnedUntil
	end
	if localGuardStunnedUntil > maxEnd then
		maxEnd = localGuardStunnedUntil
	end
	if not excludeStanceLock and inputState.stanceSwitchUntil > maxEnd then
		maxEnd = inputState.stanceSwitchUntil
	end
	if activeLunge then
		local lungeEnd = activeLunge.startTime + activeLunge.lockDuration
		if lungeEnd > maxEnd then
			maxEnd = lungeEnd
		end
	end
	if activeTackle then
		local tackleEnd = activeTackle.postWalkEndTime
		if tackleEnd > maxEnd then
			maxEnd = tackleEnd
		end
	end
	return maxEnd
end

-- 硬直終了（0F）に対して -10F 以内なら先行入力として記録（最後の入力で上書き）
function inputState.tryBufferPreInput(action: PreInputAction, now: number, excludeStanceLock: boolean?): boolean
	if activeJumpSlash ~= nil or isLocalGrabbed or burn.active ~= nil or isLocalBodySlamming or isLocalBlowing or smiteState.active or ichimonji.active or stab.active then
		return false
	end
	local lockEnd = inputState.getActiveLockEndTime(now, excludeStanceLock)
	if lockEnd <= now then
		return false
	end
	local windowSec = CombatConfig.INPUT_SETTINGS.PRE_INPUT_WINDOW_FRAMES / FRAME_RATE
	if (lockEnd - now) <= windowSec then
		action.queuedAt = now
		preInputBuffer = action
		return true
	end
	return false
end

-- クライアント側（ネットワークオーナー）での即時押し戻し・放物線吹っ飛び／浮かし・叩きつけ（着地後バウンド対応）
local function applyLocalPushback(
	directionXZ: Vector3,
	speed: number,
	duration: number,
	arcHeight: number?,
	isSlam: boolean?,
	onLandedCallback: (() -> ())?
)
	local character: Model?
	local humanoid: Humanoid?
	local rootPart: Instance?
	local myToken: number
	local oldVel: Instance?
	local oldAtt: Instance?
	local flat: Vector3
	local att: Attachment
	local lv: LinearVelocity
	local safeHeight = if arcHeight and arcHeight > 0 then arcHeight else 0
	local slamMode = (isSlam == true)
	local hasMotion = (speed > 0 and duration > 0) or (safeHeight > 0 and duration > 0)

	if not hasMotion and not slamMode then
		return
	end
	character = localPlayer.Character
	humanoid = character and character:FindFirstChildOfClass("Humanoid")
	rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") or rootPart.Anchored then
		return
	end

	localPushbackToken += 1
	myToken = localPushbackToken
	if localPushbackConn then
		localPushbackConn:Disconnect()
		localPushbackConn = nil
	end

	oldVel = rootPart:FindFirstChild("LocalPushbackVelocity")
	if oldVel then
		oldVel:Destroy()
	end
	oldAtt = rootPart:FindFirstChild("LocalPushbackAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end
	for _, child in rootPart:GetChildren() do
		if
			child:IsA("LinearVelocity")
			and (
				child.Name == "SlashLungeVelocity"
				or child.Name == "JumpBoostVelocity"
				or child.Name == "TackleMoveVelocity"
				or child.Name == "StabMoveVelocity"
				or child.Name == "SmiteJumpVelocity"
			)
		then
			child:Destroy()
		end
	end
	do
		local curV = rootPart.AssemblyLinearVelocity
		rootPart.AssemblyLinearVelocity = Vector3.new(0, curV.Y, 0)
	end

	flat = Vector3.new(directionXZ.X, 0, directionXZ.Z)
	if flat.Magnitude > 1e-4 then
		flat = flat.Unit
	else
		flat = Vector3.new(0, 0, -1)
	end

	local function cleanupLocalPushback(zeroHorizontal: boolean)
		if localPushbackConn then
			localPushbackConn:Disconnect()
			localPushbackConn = nil
		end
		if rootPart and rootPart.Parent then
			local vObj = rootPart:FindFirstChild("LocalPushbackVelocity")
			if vObj then
				vObj:Destroy()
			end
			local aObj = rootPart:FindFirstChild("LocalPushbackAttachment")
			if aObj then
				aObj:Destroy()
			end
			if zeroHorizontal and localPushbackToken == myToken then
				local curVel = (rootPart :: BasePart).AssemblyLinearVelocity
				;(rootPart :: BasePart).AssemblyLinearVelocity = Vector3.new(0, curVel.Y, 0)
			end
		end
	end

	-- 水平押し戻しのみ（高さ 0 かつ 非叩きつけ）：最軽量 Plane モード
	if safeHeight <= 0 and not slamMode then
		if speed <= 0 or duration <= 0 then
			return
		end
		att = Instance.new("Attachment")
		att.Name = "LocalPushbackAttachment"
		att.Parent = rootPart

		lv = Instance.new("LinearVelocity")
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
			if localPushbackToken == myToken then
				cleanupLocalPushback(true)
				if onLandedCallback then
					onLandedCallback()
				end
			end
		end)
		return
	end

	-- 放物線（吹っ飛び／浮かし）または叩きつけ（空中落下→着地後バウンド）
	local vecAtt = Instance.new("Attachment")
	vecAtt.Name = "LocalPushbackAttachment"
	vecAtt.Parent = rootPart

	local vecLv = Instance.new("LinearVelocity")
	vecLv.Name = "LocalPushbackVelocity"
	vecLv.Attachment0 = vecAtt
	vecLv.RelativeTo = Enum.ActuatorRelativeTo.World
	vecLv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	vecLv.MaxForce = 100000
	vecLv.VectorVelocity = Vector3.zero
	vecLv.Parent = rootPart

	local slamDef = CombatConfig.SLAM_DEFAULTS
	local maxFallSec = slamDef.MAX_FALL_FRAMES / FRAME_RATE
	local isAirborneNow = (humanoid ~= nil) and (humanoid.FloorMaterial == Enum.Material.Air)
	local phase: "SlamFall" | "Arc" = if slamMode and isAirborneNow then "SlamFall" else "Arc"
	local phaseStart = os.clock()
	local horizVel = flat * speed

	local function beginArcPhase()
		if not hasMotion then
			(rootPart :: BasePart).AssemblyLinearVelocity = Vector3.zero
			cleanupLocalPushback(true)
			return
		end
		phase = "Arc"
		phaseStart = os.clock()
		local vy0 = if safeHeight > 0 then (4 * safeHeight / duration) else 0
		if safeHeight > 0 and humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
			humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
		end
		local initVel = Vector3.new(horizVel.X, vy0, horizVel.Z)
		vecLv.VectorVelocity = initVel
		;(rootPart :: BasePart).AssemblyLinearVelocity = initVel
	end

	if phase == "SlamFall" then
		local fallVel = Vector3.new(0, -slamDef.DOWN_SPEED, 0)
		vecLv.VectorVelocity = fallVel
		;(rootPart :: BasePart).AssemblyLinearVelocity = fallVel
	else
		beginArcPhase()
		if localPushbackToken ~= myToken then
			return
		end
	end

	localPushbackConn = RunService.Stepped:Connect(function()
		if localPushbackToken ~= myToken or not rootPart or not rootPart.Parent or (rootPart :: BasePart).Anchored or not vecLv.Parent then
			cleanupLocalPushback(false)
			return
		end

		local elapsed = os.clock() - phaseStart
		if phase == "SlamFall" then
			local landed = (humanoid ~= nil and humanoid.FloorMaterial ~= Enum.Material.Air)
			if landed or elapsed >= maxFallSec then
				beginArcPhase()
			else
				vecLv.VectorVelocity = Vector3.new(0, -slamDef.DOWN_SPEED, 0)
			end
			return
		end

		if elapsed >= duration then
			cleanupLocalPushback(true)
			if onLandedCallback then
				onLandedCallback()
			end
			return
		end
		if safeHeight > 0 and elapsed >= duration * 0.55 and humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
			cleanupLocalPushback(true)
			if onLandedCallback then
				onLandedCallback()
			end
			return
		end

		local vy = if safeHeight > 0
			then (4 * safeHeight / duration) * (1 - 2 * (elapsed / duration))
			else (rootPart :: BasePart).AssemblyLinearVelocity.Y
		vecLv.VectorVelocity = Vector3.new(horizVel.X, vy, horizVel.Z)
	end)
end

-- クライアント側（ネットワークオーナー）での背後「よろけ」2歩千鳥足ふらつき移動
local function applyLocalStaggerWalk(directionXZ: Vector3)
	local backCfg = CombatConfig.BACK_ATTACK_SETTINGS
	local duration = backCfg.MOVE_DURATION / FRAME_RATE
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local flat: Vector3
	local forwardDir: Vector3
	local rightDir: Vector3
	local myToken: number
	local oldVel: Instance?
	local oldAtt: Instance?
	local att: Attachment
	local lv: LinearVelocity
	local startTime: number
	local avgForwardSpeed: number
	local stepCount: number
	local lateralPeak: number
	local conn: RBXScriptConnection?

	if duration <= 0 or not rootPart or not rootPart:IsA("BasePart") or rootPart.Anchored then
		return
	end

	flat = Vector3.new(directionXZ.X, 0, directionXZ.Z)
	if flat.Magnitude <= 1e-4 then
		return
	end
	forwardDir = flat.Unit
	rightDir = Vector3.new(-forwardDir.Z, 0, forwardDir.X)

	localPushbackToken += 1
	myToken = localPushbackToken

	oldVel = rootPart:FindFirstChild("LocalPushbackVelocity")
	if oldVel then
		oldVel:Destroy()
	end
	oldAtt = rootPart:FindFirstChild("LocalPushbackAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end
	for _, child in rootPart:GetChildren() do
		if
			child:IsA("LinearVelocity")
			and (
				child.Name == "SlashLungeVelocity"
				or child.Name == "JumpBoostVelocity"
				or child.Name == "TackleMoveVelocity"
				or child.Name == "StabMoveVelocity"
				or child.Name == "SmiteJumpVelocity"
			)
		then
			child:Destroy()
		end
	end
	do
		local curV = rootPart.AssemblyLinearVelocity
		rootPart.AssemblyLinearVelocity = Vector3.new(0, curV.Y, 0)
	end

	att = Instance.new("Attachment")
	att.Name = "LocalPushbackAttachment"
	att.Parent = rootPart

	lv = Instance.new("LinearVelocity")
	lv.Name = "LocalPushbackVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = 90000
	lv.PlaneVelocity = Vector2.zero
	lv.Parent = rootPart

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
		local curVel: Vector3

		if
			localPushbackToken ~= myToken
			or not rootPart.Parent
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
			if localPushbackToken == myToken and rootPart.Parent then
				curVel = rootPart.AssemblyLinearVelocity
				rootPart.AssemblyLinearVelocity = Vector3.new(0, curVel.Y, 0)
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

local function stopLocalSprint(applyCooldown: boolean?, suppressServerNotify: boolean?)
	if not isLocalSprinting then
		return
	end

	isLocalSprinting = false
	sprintStaminaTimer = 0.0
	localPlayer:SetAttribute("IsSprinting", false)

	if applyCooldown then
		localDodgeCooldownUntil = math.max(localDodgeCooldownUntil, os.clock() + CombatConfig.DODGE_SETTINGS.COOLDOWN / FRAME_RATE)
	end

	if not suppressServerNotify then
		combatActionEvent:FireServer("SprintEnd")
	end

	local now = os.clock()
	if not activeLunge and now >= localStunnedUntil and now >= localGuardStunnedUntil then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
end

local function startLocalSprint(): boolean
	local staminaCfg = CombatConfig.STAMINA_SETTINGS
	if isLocalSprinting or isLocalGuarding or activeTackle ~= nil or isLocalBodySlamming or isLocalBlowing or smiteState.active or ichimonji.active or stab.active or burn.active ~= nil or isLocalGrabbed or isSniperCameraMode() or not canUseCombatInput() then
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
	if not isDodgeOrDoubleTapKeyDown() then
		return false
	end
	if isLocalGuarding or isSniperCameraMode() or not canUseCombatInput() then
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

local function stopActiveJumpBoost(zeroHorizontal: boolean?)
	local jb = activeJumpBoost
	if not jb then
		return
	end
	activeJumpBoost = nil

	if jb.linearVelocity.Parent then
		jb.linearVelocity:Destroy()
	end
	if jb.attachment.Parent then
		jb.attachment:Destroy()
	end
	if zeroHorizontal and jb.rootPart.Parent then
		local curVel = jb.rootPart.AssemblyLinearVelocity
		jb.rootPart.AssemblyLinearVelocity = Vector3.new(0, curVel.Y, 0)
	end
end

local function startLocalJumpBoost(character: Model, humanoid: Humanoid, rootPart: BasePart, dirXZ: Vector3, speed: number, now: number)
	local flat: Vector3
	local unitDir: Vector3
	local attachment: Attachment
	local linearVelocity: LinearVelocity

	stopActiveJumpBoost(false)
	if speed <= 0 or rootPart.Anchored then
		return
	end

	flat = Vector3.new(dirXZ.X, 0, dirXZ.Z)
	if flat.Magnitude <= 1e-4 then
		local look = rootPart.CFrame.LookVector
		flat = Vector3.new(look.X, 0, look.Z)
	end
	unitDir = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)

	attachment = Instance.new("Attachment")
	attachment.Name = "JumpBoostAttachment"
	attachment.Parent = rootPart

	linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Name = "JumpBoostVelocity"
	linearVelocity.Attachment0 = attachment
	linearVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	linearVelocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	linearVelocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	linearVelocity.MaxForce = 90000
	local initXZ = unitDir * speed
	linearVelocity.PlaneVelocity = Vector2.new(initXZ.X, initXZ.Z)
	linearVelocity.Parent = rootPart

	activeJumpBoost = {
		character = character,
		humanoid = humanoid,
		rootPart = rootPart,
		dirXZ = unitDir,
		speed = speed,
		startTime = now,
		sawAirborne = false,
		attachment = attachment,
		linearVelocity = linearVelocity,
	}
end

local function stopActiveLunge(keepMovementLocked: boolean?, wasNaturalCompletion: boolean?)
	local lunge = activeLunge
	local restoreJumpEnabled: boolean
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
		-- ダッシュ攻撃やダッシュキャンセル等で直後に次の踏み込みへ切り替える際も、元のジャンプ有効状態を失わないよう退避する
		if savedJumpEnabledBeforeLunge == nil then
			savedJumpEnabledBeforeLunge = lunge.jumpWasEnabled
		end
		return
	end

	restoreJumpEnabled = if savedJumpEnabledBeforeLunge ~= nil then savedJumpEnabledBeforeLunge else lunge.jumpWasEnabled
	savedJumpEnabledBeforeLunge = nil

	if lunge.humanoid.Parent and lunge.humanoid.Health > 0 then
		if CombatConfig.SLASH_LOCK_JUMP then
			lunge.humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, restoreJumpEnabled)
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
			lunge.humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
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
	local nowCheck = os.clock()
	if nowCheck < localStunnedUntil or nowCheck < localGuardStunnedUntil or knockdown.active then
		return
	end
	local prevJumpEnabled: boolean? = nil
	local rootPart: Instance?
	local humanoid: Humanoid?
	if activeLunge and activeLunge.character == character then
		prevJumpEnabled = activeLunge.jumpWasEnabled
	elseif savedJumpEnabledBeforeLunge ~= nil then
		prevJumpEnabled = savedJumpEnabledBeforeLunge
	end
	stopActiveLunge(true)
	stopActiveJumpBoost(false)
	savedJumpEnabledBeforeLunge = nil

	rootPart = character:FindFirstChild("HumanoidRootPart")
	humanoid = character:FindFirstChildOfClass("Humanoid")
	if not rootPart or not rootPart:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		if humanoid and humanoid.Parent and humanoid.Health > 0 and prevJumpEnabled ~= nil and CombatConfig.SLASH_LOCK_JUMP then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, prevJumpEnabled)
		end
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
		startPos = rootPart.Position,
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
		isSkillLunge = params.isSkillLunge == true,
		stopOnContactLock = params.stopOnContactLock == true,
		stoppedOnContact = false,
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

	-- 地上踏み込み（ドッジ・通常剣撃・ダッシュ攻撃・スキル突進）中の物理反発・接触乗り上げによる上方向跳ね上がりを抑制する
	local curVel = lunge.rootPart.AssemblyLinearVelocity
	if curVel.Y > 0 then
		lunge.rootPart.AssemblyLinearVelocity = Vector3.new(curVel.X, 0, curVel.Z)
	end

	-- スキル突進・ドッジ等で敵へ接触／ヒット／ガードした後は再加速せずその場で停止を維持する（乗り上げ・すり抜け防止）
	if lunge.stoppedOnContact then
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

-- 3D空間（他キャラ位置）またはSoundService上（自キャラは肩越しカメラの左右偏り防止のため2D均等再生）で戦闘効果音を再生する
local function playCombatSound(soundKey: string, targetModel: Model?, pitchOffset: number?)
	local sfxCfg = CombatConfig.SOUND_SETTINGS[soundKey]
	if not sfxCfg or sfxCfg.SOUND_ID == "" or sfxCfg.VOLUME <= 0 then
		return
	end

	local parentInst: Instance = SoundService
	local isLocalChar = (targetModel ~= nil and targetModel == localPlayer.Character)
	if not isLocalChar and targetModel and targetModel.Parent then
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
	local startTime = if sfxCfg.START_TIME and sfxCfg.START_TIME > 0 then sfxCfg.START_TIME else 0
	if startTime > 0 then
		sound.TimePosition = startTime
	end
	sound:Play()

	sound.Ended:Connect(function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
	Debris:AddItem(sound, 4)
end

-- 剣撃の当たり判定発生（ACTIVE_START）に風切り音のピーク（再生開始＋8F）が一致するようタイミングを合わせて再生する
local function scheduleSwordSwingSound(character: Model, hitKey: string, pitchOffset: number?, speedScale: number?)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local scale = if speedScale and speedScale > 0 then speedScale else 1
	local activeStartFrames = hitCfg.ACTIVE_START / scale
	local delaySec = math.max(0, activeStartFrames - 8) / FRAME_RATE

	if delaySec <= 0 then
		playCombatSound("SwordSwing", character, pitchOffset)
		return
	end

	local isLocalChar = (character == localPlayer.Character)
	local capturedHitReactToken = localHitReactToken
	local capturedAttackStart = localAttackStartTime
	task.delay(delaySec, function()
		if not character.Parent then
			return
		end
		local hum = character:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			return
		end
		if isLocalChar then
			if localHitReactToken ~= capturedHitReactToken or localAttackStartTime ~= capturedAttackStart then
				return
			end
		elseif character:GetAttribute("IsStunned") == true then
			return
		end
		playCombatSound("SwordSwing", character, pitchOffset)
	end)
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
	if hitKind == "JustBlocked" then
		-- ジャストガード成功: ガード側が分かりやすく軽く光る金白色フラッシュ＋控えめな光輪
		local flashDuration = CombatConfig.GUARD_SETTINGS.JUST_GUARD_FLASH_DURATION / FRAME_RATE
		highlight.FillColor = Color3.fromRGB(255, 245, 165)
		highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
		highlight.FillTransparency = 0.22
		highlight.OutlineTransparency = 0
		highlight.Parent = targetModel
		TweenService:Create(highlight, TweenInfo.new(flashDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			FillTransparency = 1,
			OutlineTransparency = 1,
		}):Play()
		Debris:AddItem(highlight, flashDuration + 2 / FRAME_RATE)

		local lightHost = targetModel:FindFirstChild("Torso")
			or targetModel:FindFirstChild("HumanoidRootPart")
			or targetModel.PrimaryPart
		if lightHost and lightHost:IsA("BasePart") then
			local oldLight = lightHost:FindFirstChild("JustGuardGlow")
			if oldLight then
				oldLight:Destroy()
			end
			local glow = Instance.new("PointLight")
			glow.Name = "JustGuardGlow"
			glow.Color = Color3.fromRGB(255, 245, 185)
			glow.Brightness = 2.4
			glow.Range = 10
			glow.Parent = lightHost
			local lightDuration = math.max(10 / FRAME_RATE, flashDuration - 3 / FRAME_RATE)
			TweenService:Create(glow, TweenInfo.new(lightDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Brightness = 0,
			}):Play()
			Debris:AddItem(glow, lightDuration + 2 / FRAME_RATE)
		end
	else
		highlight.FillColor = if hitKind == "Blocked"
			then Color3.fromRGB(110, 195, 255)
			elseif hitKind == "Dodged" then Color3.fromRGB(120, 255, 240)
			elseif hitKind == "JustRecoil" then Color3.fromRGB(255, 185, 70)
			elseif hitKind == "Recoil" then Color3.fromRGB(255, 220, 120)
			elseif hitKind == "BreakShot" then Color3.fromRGB(255, 45, 90)
			elseif hitKind == "Parry" then Color3.fromRGB(255, 235, 110)
			elseif hitKind == "BackFollowup" then Color3.fromRGB(255, 85, 55)
			elseif hitKind == "BackStagger" then Color3.fromRGB(255, 145, 45)
			elseif hitKind == "GuardBreak" then Color3.fromRGB(255, 175, 45)
			elseif hitKind == "Headshot" then Color3.fromRGB(255, 200, 40)
			elseif hitKind == "CounterHit" then Color3.fromRGB(255, 210, 40)
			elseif hitKind == "BurnTick" then Color3.fromRGB(255, 115, 25)
			else Color3.fromRGB(255, 75, 75)
		highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
		highlight.FillTransparency = 0.45
		highlight.OutlineTransparency = 0.1
		highlight.Parent = targetModel
		Debris:AddItem(highlight, 8 / FRAME_RATE)
	end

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

	if hitKind == "JustBlocked" then
		label.Text = if damage > 0 then string.format("JUST GUARD! -%d", damage) else "JUST GUARD!"
		label.TextColor3 = Color3.fromRGB(255, 245, 130)
		label.TextSize = 26
	elseif hitKind == "Blocked" then
		label.Text = if damage > 0 then string.format("GUARD -%d", damage) else "GUARD!"
		label.TextColor3 = Color3.fromRGB(130, 210, 255)
		label.TextSize = 22
	elseif hitKind == "Dodged" then
		label.Text = "DODGE!"
		label.TextColor3 = Color3.fromRGB(125, 255, 240)
		label.TextSize = 23
	elseif hitKind == "JustRecoil" then
		label.Text = "RECOIL!!"
		label.TextColor3 = Color3.fromRGB(255, 195, 75)
		label.TextSize = 24
	elseif hitKind == "Recoil" then
		label.Text = "RECOIL!"
		label.TextColor3 = Color3.fromRGB(255, 225, 120)
		label.TextSize = 21
	elseif hitKind == "BreakShot" then
		label.Text = string.format("BREAK SHOT! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 70, 110)
		label.TextSize = 28
	elseif hitKind == "BurnTick" then
		label.Text = string.format("BURN -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 130, 35)
		label.TextSize = 20
	elseif hitKind == "Parry" then
		label.Text = string.format("PARRY! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 240, 120)
		label.TextSize = 27
	elseif hitKind == "BackFollowup" then
		label.Text = string.format("BLOWBACK! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 110, 65)
		label.TextSize = 26
	elseif hitKind == "BackStagger" then
		label.Text = string.format("STAGGER! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 165, 55)
		label.TextSize = 25
	elseif hitKind == "GuardBreak" then
		label.Text = string.format("BREAK! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 200, 70)
		label.TextSize = 25
	elseif hitKind == "Headshot" then
		label.Text = string.format("HEADSHOT! -%d", damage)
		label.TextColor3 = Color3.fromRGB(255, 220, 65)
		label.TextSize = 27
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

	TweenService:Create(billboard, TweenInfo.new(39 / FRAME_RATE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffsetWorldSpace = billboard.StudsOffsetWorldSpace + Vector3.new(0, 2.0, 0),
	}):Play()
	TweenService:Create(label, TweenInfo.new(39 / FRAME_RATE, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	Debris:AddItem(billboard, 42 / FRAME_RATE)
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
	local popInDuration: number
	local holdDuration: number
	local fadeOutDuration: number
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
	popInDuration = cfg.POP_IN_DURATION / FRAME_RATE
	holdDuration = cfg.HOLD_DURATION / FRAME_RATE
	fadeOutDuration = cfg.FADE_OUT_DURATION / FRAME_RATE
	totalLifetime = holdDuration + fadeOutDuration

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

	local newEntry: HeartEffectEntry = {
		model = targetModel,
		attachment = attachment,
		billboard = billboard,
		heartLabel = heartLabel,
		stroke = stroke,
		isLocked = false,
		isInRange = false,
		hasBeenGrazed = false,
		prevSignedDist = nil,
		isFading = false,
		attrConn = nil,
	}
	entry = newEntry
	activeHearts[targetModel] = newEntry

	-- ハートブレイクが追撃・ブレイクショット・死亡で解除された場合は即座にハートを消す
	newEntry.attrConn = targetModel:GetAttributeChangedSignal("IsHeartbreak"):Connect(function()
		if targetModel:GetAttribute("IsHeartbreak") ~= true and activeHearts[targetModel] == newEntry then
			destroyHeartEffect(targetModel)
		end
	end)

	if popInDuration > 0 then
		TweenService:Create(billboard, TweenInfo.new(popInDuration, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(cfg.SIZE_STUDS, cfg.SIZE_STUDS),
		}):Play()
	else
		billboard.Size = UDim2.fromScale(cfg.SIZE_STUDS, cfg.SIZE_STUDS)
	end

	task.delay(holdDuration, function()
		if activeHearts[targetModel] ~= entry or not attachment.Parent then
			return
		end
		entry.isFading = true
		local fadeInfo = TweenInfo.new(fadeOutDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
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

	Debris:AddItem(attachment, totalLifetime + 30 / FRAME_RATE)
end

-- 暗転解除ライン（中央クロスヘアから 10° 傾き）の画面幅 [px] をステータス Attribute／CombatConfig から動的に算出する
-- ・BreakShotSlitWidthPx（数値 > 0）が Character または Player に設定されている場合はそのピクセル幅を直接適用
-- ・BreakShotSlitWidthScale（数値 > 0）が設定されている場合は基準幅へ乗算して適用
local function computeBreakShotSlitWidthPx(viewportSize: Vector2): number
	local breakCfg = CombatConfig.BREAK_SHOT
	local character = localPlayer.Character
	local directPxAttr: unknown = nil
	local scaleAttr: unknown = nil
	local baseWidthPx: number
	local widthScale: number

	if character then
		directPxAttr = character:GetAttribute("BreakShotSlitWidthPx")
		scaleAttr = character:GetAttribute("BreakShotSlitWidthScale")
	end
	if typeof(directPxAttr) ~= "number" or directPxAttr <= 0 then
		directPxAttr = localPlayer:GetAttribute("BreakShotSlitWidthPx")
	end
	if typeof(directPxAttr) == "number" and directPxAttr > 0 then
		return math.max(4, directPxAttr)
	end

	if typeof(scaleAttr) ~= "number" or scaleAttr <= 0 then
		scaleAttr = localPlayer:GetAttribute("BreakShotSlitWidthScale")
	end
	widthScale = if typeof(scaleAttr) == "number" and scaleAttr > 0
		then scaleAttr
		else breakCfg.DEFAULT_SLIT_WIDTH_SCALE

	baseWidthPx = math.clamp(
		viewportSize.Y * breakCfg.SLASH_LINE_WIDTH_RATIO,
		breakCfg.SLASH_LINE_MIN_WIDTH_PX,
		breakCfg.SLASH_LINE_MAX_WIDTH_PX
	)
	return math.max(4, baseWidthPx * widthScale)
end

-- ひるみ（ハートブレイク）発生時の画面暗転＆10°傾き暗転解除ライン UI を生成・取得する
local function getOrCreateBreakShotOverlay(viewportSize: Vector2): BreakShotOverlayRefs?
	local breakCfg = CombatConfig.BREAK_SHOT
	local playerGui: Instance?
	local gui: ScreenGui
	local rotContainer: Frame
	local leftDark: Frame
	local rightDark: Frame
	local leftSoftEdge: Frame
	local rightSoftEdge: Frame
	local leftGrad: UIGradient
	local rightGrad: UIGradient
	local slitWidthPx: number
	local halfSlitPx: number
	local softEdgePx: number
	local diag: number
	local panelHeight: number

	if breakShotOverlay and breakShotOverlay.gui.Parent then
		return breakShotOverlay
	end

	playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return nil
	end

	local old = playerGui:FindFirstChild("BreakShotOverlayGui")
	if old then
		old:Destroy()
	end

	slitWidthPx = computeBreakShotSlitWidthPx(viewportSize)
	halfSlitPx = math.floor(slitWidthPx * 0.5 + 0.5)
	softEdgePx = math.min(breakCfg.OVERLAY_EDGE_SOFT_WIDTH_PX, halfSlitPx)
	diag = math.ceil(math.sqrt(viewportSize.X * viewportSize.X + viewportSize.Y * viewportSize.Y)) + 240
	panelHeight = math.ceil(diag * 1.35)

	gui = Instance.new("ScreenGui")
	gui.Name = "BreakShotOverlayGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 5
	gui.Enabled = false
	gui.Parent = playerGui

	rotContainer = Instance.new("Frame")
	rotContainer.Name = "TiltedSlitContainer"
	rotContainer.AnchorPoint = Vector2.new(0.5, 0.5)
	rotContainer.Position = UDim2.fromScale(0.5, 0.5)
	rotContainer.Size = UDim2.fromOffset(diag, diag)
	rotContainer.Rotation = breakCfg.SLASH_LINE_ANGLE_DEG
	rotContainer.BackgroundTransparency = 1
	rotContainer.BorderSizePixel = 0
	rotContainer.Parent = gui

	leftDark = Instance.new("Frame")
	leftDark.Name = "LeftDarkPanel"
	leftDark.AnchorPoint = Vector2.new(1, 0.5)
	leftDark.Position = UDim2.new(0.5, -halfSlitPx, 0.5, 0)
	leftDark.Size = UDim2.fromOffset(diag, panelHeight)
	leftDark.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	leftDark.BackgroundTransparency = 1
	leftDark.BorderSizePixel = 0
	leftDark.ZIndex = 1
	leftDark.Parent = rotContainer

	rightDark = Instance.new("Frame")
	rightDark.Name = "RightDarkPanel"
	rightDark.AnchorPoint = Vector2.new(0, 0.5)
	rightDark.Position = UDim2.new(0.5, halfSlitPx, 0.5, 0)
	rightDark.Size = UDim2.fromOffset(diag, panelHeight)
	rightDark.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	rightDark.BackgroundTransparency = 1
	rightDark.BorderSizePixel = 0
	rightDark.ZIndex = 1
	rightDark.Parent = rotContainer

	leftSoftEdge = Instance.new("Frame")
	leftSoftEdge.Name = "LeftSoftEdge"
	leftSoftEdge.AnchorPoint = Vector2.new(0, 0.5)
	leftSoftEdge.Position = UDim2.new(0.5, -halfSlitPx, 0.5, 0)
	leftSoftEdge.Size = UDim2.fromOffset(softEdgePx, panelHeight)
	leftSoftEdge.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	leftSoftEdge.BackgroundTransparency = 1
	leftSoftEdge.BorderSizePixel = 0
	leftSoftEdge.ZIndex = 2
	leftSoftEdge.Parent = rotContainer

	leftGrad = Instance.new("UIGradient")
	leftGrad.Rotation = 0
	leftGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	leftGrad.Parent = leftSoftEdge

	rightSoftEdge = Instance.new("Frame")
	rightSoftEdge.Name = "RightSoftEdge"
	rightSoftEdge.AnchorPoint = Vector2.new(1, 0.5)
	rightSoftEdge.Position = UDim2.new(0.5, halfSlitPx, 0.5, 0)
	rightSoftEdge.Size = UDim2.fromOffset(softEdgePx, panelHeight)
	rightSoftEdge.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	rightSoftEdge.BackgroundTransparency = 1
	rightSoftEdge.BorderSizePixel = 0
	rightSoftEdge.ZIndex = 2
	rightSoftEdge.Parent = rotContainer

	rightGrad = Instance.new("UIGradient")
	rightGrad.Rotation = 0
	rightGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 0),
	})
	rightGrad.Parent = rightSoftEdge

	breakShotOverlay = {
		gui = gui,
		rotContainer = rotContainer,
		leftDark = leftDark,
		rightDark = rightDark,
		leftSoftEdge = leftSoftEdge,
		rightSoftEdge = rightSoftEdge,
		isVisible = false,
		lastViewportSize = viewportSize,
		lastSlitWidthPx = slitWidthPx,
		fadeToken = 0,
	}
	return breakShotOverlay
end

-- 暗転＆10°解除ラインの表示・非表示および幅の動的変化を更新する
local function setBreakShotOverlayState(visible: boolean, viewportSize: Vector2)
	local breakCfg = CombatConfig.BREAK_SHOT
	local overlay = if visible then getOrCreateBreakShotOverlay(viewportSize) else breakShotOverlay
	local slitWidthPx: number
	local halfSlitPx: number
	local softEdgePx: number
	local diag: number
	local panelHeight: number
	local fadeInSec: number
	local fadeOutSec: number
	local darkTrans: number
	local myToken: number

	if not overlay or not overlay.gui.Parent then
		return
	end

	if visible then
		slitWidthPx = computeBreakShotSlitWidthPx(viewportSize)
		if
			(overlay.lastViewportSize - viewportSize).Magnitude > 0.5
			or math.abs(overlay.lastSlitWidthPx - slitWidthPx) > 0.5
		then
			overlay.lastViewportSize = viewportSize
			overlay.lastSlitWidthPx = slitWidthPx
			halfSlitPx = math.floor(slitWidthPx * 0.5 + 0.5)
			softEdgePx = math.min(breakCfg.OVERLAY_EDGE_SOFT_WIDTH_PX, halfSlitPx)
			diag = math.ceil(math.sqrt(viewportSize.X * viewportSize.X + viewportSize.Y * viewportSize.Y)) + 240
			panelHeight = math.ceil(diag * 1.35)

			overlay.rotContainer.Size = UDim2.fromOffset(diag, diag)
			overlay.rotContainer.Rotation = breakCfg.SLASH_LINE_ANGLE_DEG

			overlay.leftDark.Position = UDim2.new(0.5, -halfSlitPx, 0.5, 0)
			overlay.leftDark.Size = UDim2.fromOffset(diag, panelHeight)

			overlay.rightDark.Position = UDim2.new(0.5, halfSlitPx, 0.5, 0)
			overlay.rightDark.Size = UDim2.fromOffset(diag, panelHeight)

			overlay.leftSoftEdge.Position = UDim2.new(0.5, -halfSlitPx, 0.5, 0)
			overlay.leftSoftEdge.Size = UDim2.fromOffset(softEdgePx, panelHeight)

			overlay.rightSoftEdge.Position = UDim2.new(0.5, halfSlitPx, 0.5, 0)
			overlay.rightSoftEdge.Size = UDim2.fromOffset(softEdgePx, panelHeight)
		end
	end

	darkTrans = breakCfg.OVERLAY_DARK_TRANSPARENCY

	if overlay.isVisible ~= visible then
		overlay.isVisible = visible
		overlay.fadeToken += 1
		myToken = overlay.fadeToken

		if visible then
			overlay.gui.Enabled = true
			fadeInSec = breakCfg.OVERLAY_FADE_IN_DURATION / FRAME_RATE
			local fadeInInfo = TweenInfo.new(fadeInSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			TweenService:Create(overlay.leftDark, fadeInInfo, { BackgroundTransparency = darkTrans }):Play()
			TweenService:Create(overlay.rightDark, fadeInInfo, { BackgroundTransparency = darkTrans }):Play()
			TweenService:Create(overlay.leftSoftEdge, fadeInInfo, { BackgroundTransparency = darkTrans }):Play()
			TweenService:Create(overlay.rightSoftEdge, fadeInInfo, { BackgroundTransparency = darkTrans }):Play()
		else
			fadeOutSec = breakCfg.OVERLAY_FADE_OUT_DURATION / FRAME_RATE
			local fadeOutInfo = TweenInfo.new(fadeOutSec, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			TweenService:Create(overlay.leftDark, fadeOutInfo, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(overlay.rightDark, fadeOutInfo, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(overlay.leftSoftEdge, fadeOutInfo, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(overlay.rightSoftEdge, fadeOutInfo, { BackgroundTransparency = 1 }):Play()
			task.delay(fadeOutSec + 1 / FRAME_RATE, function()
				if overlay.fadeToken == myToken and not overlay.isVisible and overlay.gui.Parent then
					overlay.gui.Enabled = false
				end
			end)
		end
	end
end

-- 暗転解除された 10° 傾きラインと各ハートの重なり・横切り（かすめ）を更新し、
-- (射程内ハートブレイク有無, かすめ済み最優先ターゲット) を返す
local function evaluateBreakShotSlitTargets(): (boolean, Model?)
	local breakCfg = CombatConfig.BREAK_SHOT
	local heartCfg = CombatConfig.KICK_HEART_EFFECT
	local character = localPlayer.Character
	local myRoot = character and character:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	local viewportSize: Vector2
	local viewportCenter: Vector2
	local halfFovTan: number
	local halfHeight: number
	local halfSlitPx: number
	local rad: number
	local cosRad: number
	local sinRad: number
	local hasNearbyHeartbreak = false
	local bestGrazedTarget: Model? = nil
	local bestGrazedDist3D = math.huge

	if localPlayer:GetAttribute("IsLoggedIn") ~= true or not isMeleeCameraMode() or not character or not myRoot or not myRoot:IsA("BasePart") or not camera then
		return false, nil
	end

	viewportSize = camera.ViewportSize
	viewportCenter = viewportSize * 0.5
	halfFovTan = math.tan(math.rad(camera.FieldOfView * 0.5))
	halfHeight = viewportSize.Y * 0.5
	halfSlitPx = computeBreakShotSlitWidthPx(viewportSize) * 0.5
	rad = math.rad(breakCfg.SLASH_LINE_ANGLE_DEG)
	cosRad = math.cos(rad)
	sinRad = math.sin(rad)

	for model, entry in pairs(activeHearts) do
		local hum: Humanoid?
		local targetRoot: Instance?
		local dist3D: number
		local heartPos: Vector3
		local screenPos: Vector3
		local onScreen: boolean
		local delta: Vector2
		local signedDist: number
		local apparentRadiusPx: number
		local hitHalfWidthPx: number
		local isOverlapping: boolean
		local crossedLine: boolean

		if not model.Parent or not entry.attachment.Parent then
			destroyHeartEffect(model)
			continue
		end
		if model == character or model:GetAttribute("IsHeartbreak") ~= true or model:GetAttribute("IsDowned") == true then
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
			entry.isInRange = false
			entry.prevSignedDist = nil
			continue
		end

		entry.isInRange = true
		hasNearbyHeartbreak = true

		heartPos = entry.attachment.WorldPosition
		screenPos, onScreen = camera:WorldToViewportPoint(heartPos)
		if onScreen and screenPos.Z > 0.1 then
			delta = Vector2.new(screenPos.X, screenPos.Y) - viewportCenter
			signedDist = delta.X * cosRad + delta.Y * sinRad
			apparentRadiusPx = ((heartCfg.SIZE_STUDS * 0.5) / math.max(screenPos.Z * halfFovTan, 0.01)) * halfHeight
			hitHalfWidthPx = halfSlitPx + math.max(breakCfg.MIN_AIM_PIXEL_RADIUS, apparentRadiusPx * breakCfg.AIM_TOLERANCE_MULTIPLIER)

			isOverlapping = math.abs(signedDist) <= hitHalfWidthPx
			crossedLine = (entry.prevSignedDist ~= nil) and (entry.prevSignedDist * signedDist <= 0)
			if isOverlapping or crossedLine then
				entry.hasBeenGrazed = true
			end
			entry.prevSignedDist = signedDist
		else
			entry.prevSignedDist = nil
		end

		if entry.hasBeenGrazed and dist3D < bestGrazedDist3D then
			bestGrazedDist3D = dist3D
			bestGrazedTarget = model
		end
	end

	return hasNearbyHeartbreak, bestGrazedTarget
end

-- 10° 暗転解除ラインが一度でもかすめたハートブレイク中の相手（8スタッド以内）を返す
local function findBreakShotTarget(): Model?
	local _, grazedTarget = evaluateBreakShotSlitTargets()
	return grazedTarget
end

-- ひるみ暗転＋10°解除ライン演出および、ラインがかすめたハートの強調表示を毎フレーム更新する
local function updateHeartLockVisuals()
	local heartCfg = CombatConfig.KICK_HEART_EFFECT
	local camera = workspace.CurrentCamera
	local viewportSize = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local hasNearbyHeartbreak = evaluateBreakShotSlitTargets()

	setBreakShotOverlayState(hasNearbyHeartbreak, viewportSize)

	for model, entry in pairs(activeHearts) do
		if not model.Parent or not entry.attachment.Parent then
			destroyHeartEffect(model)
			continue
		end
		if entry.isFading then
			continue
		end

		local wantLocked = hasNearbyHeartbreak and entry.isInRange and entry.hasBeenGrazed
		if entry.isLocked ~= wantLocked then
			entry.isLocked = wantLocked
			if wantLocked then
				entry.heartLabel.TextColor3 = heartCfg.LOCK_FILL_COLOR
				entry.stroke.Color = heartCfg.LOCK_OUTLINE_COLOR
				entry.stroke.Thickness = heartCfg.OUTLINE_THICKNESS + 1.5
				local lockedSize = heartCfg.SIZE_STUDS * heartCfg.LOCK_SCALE_MULTIPLIER
				TweenService:Create(entry.billboard, TweenInfo.new(5 / FRAME_RATE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromScale(lockedSize, lockedSize),
				}):Play()
			else
				entry.heartLabel.TextColor3 = heartCfg.FILL_COLOR
				entry.stroke.Color = heartCfg.OUTLINE_COLOR
				entry.stroke.Thickness = heartCfg.OUTLINE_THICKNESS
				TweenService:Create(entry.billboard, TweenInfo.new(5 / FRAME_RATE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromScale(heartCfg.SIZE_STUDS, heartCfg.SIZE_STUDS),
				}):Play()
			end
		end
	end
end

local function onLocalCharacterAdded(character: Model)
	stopActiveLunge(false)
	stopActiveJumpBoost(false)
	savedJumpEnabledBeforeLunge = nil
	stopLocalSprint(false, true)
	localPlayer:SetAttribute("IsDashing", false)
	localPlayer:SetAttribute("IsSmiting", false)
	do
		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum then
			if hum.JumpPower > 0 then
				localBaseJumpPower = hum.JumpPower
			end
			if hum.JumpHeight > 0 then
				localBaseJumpHeight = hum.JumpHeight
			end
		end
	end
	localBundle = nil
	isLeftMouseDown = false
	isLocalGuarding = false
	isLocalGunShieldStance = false
	isLocalRangedModeSent = false
	isLocalSniperAiming = false
	isLocalSprinting = false
	sprintStaminaTimer = 0.0
	localPlayer:SetAttribute("IsSprinting", false)
	localLastShotTime = 0
	lastSentGunShieldPitch = 0
	lastGunShieldPitchSyncAt = 0
	isLocalKicking = false
	localComboStep = 0
	localAttackStartTime = 0
	localAttackEndTime = 0
	localCanChainAt = 0
	localKickCanChainAt = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localFinishCooldownUntil = 0
	localStunnedUntil = 0
	localHitReactToken += 1
	localPushbackToken += 1
	knockdown.token += 1
	knockdown.active = false
	knockdown.canUkemi = false
	knockdown.phase = "None"
	knockdown.landedAt = 0
	knockdown.lastUkemiPressAt = 0
	knockdown.bufferedAction = nil
	knockdown.animTrack = nil
	isLocalRecoilStunned = false
	localGuardStunnedUntil = 0
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localDodgeEndTime = 0
	localDodgeCooldownUntil = 0
	preInputBuffer = nil
	inputState.pendingStanceSwitchMode = nil
	inputState.clearStanceSwitchLock(false)
	table.clear(inputState.wasdLastReleasedAt)
	inputState.activeDoubleTapSprintKey = nil
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	localBreakShotCancelStartAt = 0
	localBreakShotCancelUntil = 0
	localSlashSkillCooldownUntil = 0
	localSlashSkillToken += 1
	localTackleCooldownUntil = 0
	if activeTackle then
		if activeTackle.linearVelocity.Parent then
			activeTackle.linearVelocity:Destroy()
		end
		if activeTackle.alignOrientation.Parent then
			activeTackle.alignOrientation:Destroy()
		end
		if activeTackle.attachment.Parent then
			activeTackle.attachment:Destroy()
		end
		activeTackle = nil
	end
	localBodySlamCooldownUntil = 0
	localBodySlamEndTime = 0
	localBodySlamToken += 1
	isLocalBodySlamming = false
	localBlowCooldownUntil = 0
	localBlowEndTime = 0
	localBlowToken += 1
	isLocalBlowing = false
	smiteState.cooldownUntil = 0
	smiteState.endTime = 0
	smiteState.token += 1
	smiteState.active = false
	if smiteState.arc then
		if smiteState.arc.anchoredActive and smiteState.arc.rootPart.Parent then
			smiteState.arc.rootPart.Anchored = smiteState.arc.prevAnchored
		end
		smiteState.arc = nil
	end
	ichimonji.cooldownUntil = 0
	ichimonji.endTime = 0
	ichimonji.token += 1
	ichimonji.active = false
	ichimonji.stopFlame(character)
	stab.cooldownUntil = 0
	stab.startTime = 0
	stab.endTime = 0
	stab.token += 1
	stab.active = false
	stab.stoppedOnContact = false
	if stab.vel and stab.vel.Parent then stab.vel:Destroy() end
	stab.vel = nil
	if stab.att and stab.att.Parent then stab.att:Destroy() end
	stab.att = nil
	stab.prevDist = 0
	burn.stopLocal(false)
	burn.stopBodyFlame(character)
	if activeBodySlamArc then
		if activeBodySlamArc.anchoredActive and activeBodySlamArc.rootPart.Parent then
			activeBodySlamArc.rootPart.Anchored = activeBodySlamArc.prevAnchored
		end
		activeBodySlamArc = nil
	end
	isLocalGrabbed = false
	localGrabbedEndTime = 0
	if activeGrabbedArc then
		if activeGrabbedArc.anchoredActive and activeGrabbedArc.rootPart.Parent then
			activeGrabbedArc.rootPart.Anchored = activeGrabbedArc.prevAnchored
		end
		activeGrabbedArc = nil
	end
	queuedSkillAction = nil
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false
	queuedLandingDodge = false
	if activeJumpSlash then
		if activeJumpSlash.track and activeJumpSlash.track.IsPlaying then
			activeJumpSlash.track:Stop(0)
		end
		activeJumpSlash = nil
	end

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

local function executeLocalComboStep(step: number, now: number, remoteActionName: string?)
	local character = localPlayer.Character
	if not character then
		return
	end

	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	local cfg = CombatConfig.getAttackConfig(step)
	local hitCfg = CombatConfig.getHitboxConfig(cfg.HIT_KEY)
	local moveLockDuration = CombatConfig.getMoveLockDuration(step)
	local comboCancelFrames = CombatConfig.getComboCancelTime(step)
	local kickCancelFrames = CombatConfig.getKickCancelTime(step)
	local skillCancelFrames = CombatConfig.getSkillCancelTime(step)

	isLocalKicking = false
	isLocalRecoilStunned = false
	localBreakShotCancelStartAt = 0
	localBreakShotCancelUntil = 0
	localComboStep = step
	localAttackStartTime = now
	localAttackEndTime = now + cfg.DURATION / FRAME_RATE
	-- 4系統のキャンセル枠をそれぞれ独立管理（ターゲットコンボ／蹴り派生／スキルキャンセル／ドッジキャンセル）
	localCanChainAt = now + comboCancelFrames / FRAME_RATE
	localKickCanChainAt = now + kickCancelFrames / FRAME_RATE
	localSlashDodgeCancelStartAt = now + hitCfg.ACTIVE_START / FRAME_RATE
	localSlashDodgeCancelUntil = now + (hitCfg.ACTIVE_END + CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES) / FRAME_RATE
	localSlashSkillCancelStartAt = now + skillCancelFrames / FRAME_RATE
	localSlashSkillCancelUntil = now + cfg.DURATION / FRAME_RATE
	-- ディレイ入力禁止：各系統の専用キャンセルフレーム到達時の最速派生のみ可能
	localComboResetAt = localCanChainAt
	localKickComboResetAt = localKickCanChainAt
	if step >= CombatConfig.MAX_COMBO_STEP then
		localFinishCooldownUntil = now + moveLockDuration + CombatConfig.COMBO_FINISH_COOLDOWN / FRAME_RATE
	else
		localFinishCooldownUntil = 0
	end
	queuedNextAttack = nil
	queuedSkillAction = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(CombatConfig.SLASH_FADE_TIME / FRAME_RATE)
		end
		local track = bundle.slashTracks[step]
		if track then
			track:Play(CombatConfig.SLASH_FADE_TIME / FRAME_RATE, 1, 1)
			bundle.activeAttackTrack = track
		end
	end

	activeTrails[character] = {
		character = character,
		step = step,
		startTime = now,
	}
	scheduleSwordSwingSound(character, cfg.HIT_KEY, (step - 1) * 0.05)

	startLocalLunge(character, {
		startDelay = cfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration = CombatConfig.getLungeDuration(step),
		lockDuration = moveLockDuration,
		totalDistance = cfg.LUNGE_DISTANCE,
		easingStyle = cfg.LUNGE_EASING_STYLE,
		easingDirection = cfg.LUNGE_EASING_DIRECTION,
	}, now)

	if remoteActionName then
		combatActionEvent:FireServer(remoteActionName)
	else
		combatActionEvent:FireServer("Slash", step)
	end
end

local function isCharacterAirborne(humanoid: Humanoid): boolean
	local st = humanoid:GetState()
	if st == Enum.HumanoidStateType.Jumping then
		return true
	end
	return humanoid.FloorMaterial == Enum.Material.Air and st == Enum.HumanoidStateType.Freefall
end

local function cancelLocalJumpSlash(stopTrack: boolean?)
	local js = activeJumpSlash
	queuedJumpSlash = false
	queuedLandingSlash3 = false
	if not js then
		return
	end
	activeJumpSlash = nil
	if stopTrack and js.track and js.track.IsPlaying then
		js.track:Stop(3 / FRAME_RATE)
	end
	if js.character.Parent then
		js.character:SetAttribute("IsJumpSlashing", false)
		local swordModel = js.character:FindFirstChild("EquippedMedievalSword")
		local trail = swordModel and swordModel:FindFirstChild("SlashTrail", true)
		if trail and trail:IsA("Trail") then
			trail.Enabled = false
		end
	end
end

-- タックル／後隙歩き中の物理移動・向き拘束・モーションを解放する
local function stopLocalTackle(restoreMovement: boolean)
	local state = activeTackle
	if not state then
		return
	end
	activeTackle = nil

	if state.linearVelocity.Parent then
		state.linearVelocity:Destroy()
	end
	if state.alignOrientation.Parent then
		state.alignOrientation:Destroy()
	end
	if state.attachment.Parent then
		state.attachment:Destroy()
	end
	if localBundle and localBundle.character == state.character then
		if localBundle.tackleTrack and localBundle.tackleTrack.IsPlaying then
			localBundle.tackleTrack:Stop(CombatConfig.TACKLE_SKILL.FADE_TIME / FRAME_RATE)
		end
		if localBundle.tacklePostWalkTrack and localBundle.tacklePostWalkTrack.IsPlaying then
			localBundle.tacklePostWalkTrack:Stop(CombatConfig.MOVEMENT_ANIMATIONS.FADE_TIME / FRAME_RATE)
		end
	end
	if state.rootPart.Parent then
		local v = state.rootPart.AssemblyLinearVelocity
		state.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
	if state.humanoid.Parent then
		state.humanoid.AutoRotate = state.prevAutoRotate
		state.humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, state.prevJumpEnabled)
		if restoreMovement and state.humanoid.Health > 0 and os.clock() >= localStunnedUntil and os.clock() >= localGuardStunnedUntil then
			state.humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
end

-- ボディスラム（掴み・投げ）終了／中断時に移動ロック・放物線ジャンプ固定・向き制御・剣と盾表示を復元する
local function finishLocalBodySlamArc(snapToLanding: boolean)
	local arc = activeBodySlamArc
	if not arc then
		return
	end
	activeBodySlamArc = nil
	if arc.rootPart.Parent then
		if snapToLanding then
			arc.rootPart.CFrame = CFrame.lookAt(arc.endPos, arc.endPos + arc.fwdUnit)
		end
		if arc.anchoredActive then
			arc.rootPart.Anchored = arc.prevAnchored
		end
		arc.rootPart.AssemblyLinearVelocity = Vector3.zero
		arc.rootPart.AssemblyAngularVelocity = Vector3.zero
	end
end

local function finishLocalGrabbedArc(snapToLanding: boolean)
	local arc = activeGrabbedArc
	if not arc then
		return
	end
	activeGrabbedArc = nil
	if arc.rootPart.Parent then
		if snapToLanding then
			arc.rootPart.CFrame = CFrame.lookAt(arc.endPos, arc.endPos + arc.fwdUnit)
		end
		if arc.anchoredActive then
			arc.rootPart.Anchored = arc.prevAnchored
		end
		arc.rootPart.AssemblyLinearVelocity = Vector3.zero
		arc.rootPart.AssemblyAngularVelocity = Vector3.zero
	end
end

local function stopLocalBodySlam(restoreMovement: boolean)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local fadeTime = CombatConfig.BODY_SLAM_SKILL.FADE_TIME / FRAME_RATE

	finishLocalBodySlamArc(false)
	if not isLocalBodySlamming then
		if restoreMovement and humanoid and humanoid.Parent and humanoid.Health > 0 then
			humanoid.AutoRotate = bodySlamPrevAutoRotate
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, bodySlamPrevJumpEnabled)
			if os.clock() >= localStunnedUntil and os.clock() >= localGuardStunnedUntil and not isLocalGrabbed then
				humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
			end
		end
		return
	end
	isLocalBodySlamming = false
	localBodySlamEndTime = 0
	localBodySlamToken += 1

	if localBundle and localBundle.character == character then
		if localBundle.bodySlamGrabTrack and localBundle.bodySlamGrabTrack.IsPlaying then
			localBundle.bodySlamGrabTrack:Stop(fadeTime)
		end
		if localBundle.bodySlamThrowTrack and localBundle.bodySlamThrowTrack.IsPlaying then
			localBundle.bodySlamThrowTrack:Stop(fadeTime)
		end
	end

	syncLocalWeaponVisibility()

	if humanoid and humanoid.Parent then
		humanoid.AutoRotate = bodySlamPrevAutoRotate
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, bodySlamPrevJumpEnabled)
		if restoreMovement and humanoid.Health > 0 and os.clock() >= localStunnedUntil and os.clock() >= localGuardStunnedUntil then
			humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
end

-- ブロウ終了／中断時にシールド表示とトークンを復元する
local function stopLocalBlow()
	if not isLocalBlowing then
		return
	end
	isLocalBlowing = false
	localBlowEndTime = 0
	localBlowToken += 1
	syncLocalWeaponVisibility()
end

-- スマイト跳躍軌道（22F〜62F）終了／中断時に Anchored と速度を確実に復元する
function smiteApi.finishArc(snapToLanding: boolean)
	local arc = smiteState.arc
	if not arc then
		return
	end
	smiteState.arc = nil
	if arc.rootPart.Parent then
		if snapToLanding then
			arc.rootPart.CFrame = CFrame.lookAt(arc.endPos, arc.endPos + arc.fwdUnit)
		end
		if arc.anchoredActive then
			arc.rootPart.Anchored = arc.prevAnchored
		end
		arc.rootPart.AssemblyLinearVelocity = Vector3.zero
		arc.rootPart.AssemblyAngularVelocity = Vector3.zero
	end
end

-- スマイト終了／中断時に物理固定・AutoRotate・ジャンプ・移動速度を復元する
function smiteApi.stop(restoreMovement: boolean)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local fadeTime = CombatConfig.SMITE_SKILL.FADE_TIME / FRAME_RATE

	smiteApi.finishArc(false)
	localPlayer:SetAttribute("IsSmiting", false)
	if not smiteState.active then
		return
	end
	smiteState.active = false
	smiteState.endTime = 0
	smiteState.token += 1

	if localBundle and localBundle.character == character then
		if localBundle.smiteTrack and localBundle.smiteTrack.IsPlaying then
			localBundle.smiteTrack:Stop(fadeTime)
		end
	end

	if humanoid and humanoid.Parent then
		humanoid.AutoRotate = smiteState.prevAutoRotate
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, smiteState.prevJumpEnabled)
		if restoreMovement and humanoid.Health > 0 and os.clock() >= localStunnedUntil and os.clock() >= localGuardStunnedUntil then
			humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
end

-- スマイト着地地点の壁めり込み防止＆地形高低差追従レイキャスト
function smiteApi.computeLandingPos(character: Model, startPos: Vector3, fwdUnit: Vector3): Vector3
	local smiteCfg = CombatConfig.SMITE_SKILL
	local rayParams = RaycastParams.new()
	local filterList: { Instance } = {}
	local forwardDist = smiteCfg.FORWARD_DISTANCE
	local wallRay: RaycastResult?
	local startFloorRay: RaycastResult?
	local endXZ: Vector3
	local endFloorRay: RaycastResult?
	local floorDeltaY = 0

	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
			table.insert(filterList, child)
		end
	end
	if not table.find(filterList, character) then
		table.insert(filterList, character)
	end
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = filterList

	wallRay = workspace:Raycast(startPos + Vector3.new(0, 1.0, 0), fwdUnit * (forwardDist + 1.4), rayParams)
	if wallRay then
		forwardDist = math.clamp(wallRay.Distance - 1.4, 0, smiteCfg.FORWARD_DISTANCE)
	end

	startFloorRay = workspace:Raycast(startPos + Vector3.new(0, 2.0, 0), Vector3.new(0, -14.0, 0), rayParams)
	endXZ = startPos + fwdUnit * forwardDist
	endFloorRay = workspace:Raycast(Vector3.new(endXZ.X, startPos.Y + 12.0, endXZ.Z), Vector3.new(0, -28.0, 0), rayParams)
	if startFloorRay and endFloorRay then
		floorDeltaY = math.clamp(endFloorRay.Position.Y - startFloorRay.Position.Y, -10.0, 10.0)
	end
	return Vector3.new(endXZ.X, startPos.Y + floorDeltaY, endXZ.Z)
end

-- スマイト着地時の金色／白金地面衝撃波リング＆砂塵バースト演出（半径 10.0 スタッド）
function smiteApi.spawnShockwaveVfx(impactCenter: Vector3, radius: number)
	local smiteCfg = CombatConfig.SMITE_SKILL
	local ringDuration = smiteCfg.SHOCKWAVE_RING_DURATION / FRAME_RATE
	local groundPos = Vector3.new(impactCenter.X, impactCenter.Y - 2.6, impactCenter.Z)
	local rayParams = RaycastParams.new()
	local filterList: { Instance } = {}

	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
			table.insert(filterList, child)
		end
	end
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = filterList

	local hitRay = workspace:Raycast(impactCenter + Vector3.new(0, 2.5, 0), Vector3.new(0, -14, 0), rayParams)
	if hitRay then
		groundPos = hitRay.Position + Vector3.new(0, 0.08, 0)
	end

	-- 広がる金色外輪衝撃波リング
	local ring = Instance.new("Part")
	ring.Name = "SmiteShockwaveRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(255, 224, 96)
	ring.Transparency = 0.2
	ring.Size = Vector3.new(0.32, 2.4, 2.4)
	ring.CFrame = CFrame.new(groundPos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = workspace

	local outerDiam = radius * 2
	TweenService:Create(
		ring,
		TweenInfo.new(ringDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, outerDiam, outerDiam),
			Transparency = 1,
		}
	):Play()
	Debris:AddItem(ring, ringDuration + 0.05)

	-- 中心の白金フラッシュ円盤＋金色粒子・砂塵バースト
	local core = Instance.new("Part")
	core.Name = "SmiteImpactCore"
	core.Shape = Enum.PartType.Cylinder
	core.Anchored = true
	core.CanCollide = false
	core.CanTouch = false
	core.CanQuery = false
	core.Material = Enum.Material.Neon
	core.Color = Color3.fromRGB(255, 250, 220)
	core.Transparency = 0.1
	core.Size = Vector3.new(0.42, 3.4, 3.4)
	core.CFrame = CFrame.new(groundPos + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.rad(90))
	core.Parent = workspace

	TweenService:Create(
		core,
		TweenInfo.new(ringDuration * 0.65, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.06, radius * 1.35, radius * 1.35),
			Transparency = 1,
		}
	):Play()

	local dust = Instance.new("ParticleEmitter")
	dust.Color = ColorSequence.new(Color3.fromRGB(255, 238, 165), Color3.fromRGB(190, 170, 125))
	dust.LightEmission = 0.45
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.5),
		NumberSequenceKeypoint.new(0.45, 2.6),
		NumberSequenceKeypoint.new(1, 0.4),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Speed = NumberRange.new(16, 34)
	dust.SpreadAngle = Vector2.new(82, 82)
	dust.Acceleration = Vector3.new(0, -34, 0)
	dust.Lifetime = NumberRange.new(0.30, 0.56)
	dust.Rate = 0
	dust.Parent = core
	dust:Emit(32)
	Debris:AddItem(core, 0.8)
end

-- キャラクターが装備中の剣パーツ（Model 内 MedievalSword / Handle または単体 MeshPart）を確実に取得する
function ichimonji.findSwordPart(character: Model): BasePart?
	local swordInst = character:FindFirstChild("EquippedMedievalSword") or character:FindFirstChild("MedievalSword")
	if not swordInst then
		return nil
	end
	if swordInst:IsA("BasePart") then
		return swordInst
	end
	local named = swordInst:FindFirstChild("MedievalSword", true) or swordInst:FindFirstChild("Handle", true)
	if named and named:IsA("BasePart") then
		return named
	end
	return swordInst:FindFirstChildWhichIsA("BasePart", true)
end

-- 一文字斬りの剣炎エフェクト（15F〜36F）を即座に消去・クリーンアップする
function ichimonji.stopFlame(character: Model?)
	if not character then
		return
	end
	local sessions = ichimonji.flameSessions :: { [Model]: number }
	sessions[character] = (sessions[character] or 0) + 1
	local swordPart = ichimonji.findSwordPart(character)
	if swordPart then
		for _, desc in swordPart:GetDescendants() do
			if
				desc.Name == "IchimonjiFlameFire"
				or desc.Name == "IchimonjiFlameEmitter"
				or desc.Name == "IchimonjiSparkEmitter"
				or desc.Name == "IchimonjiFlameLight"
				or desc.Name == "IchimonjiFlameTrail"
			then
				desc:Destroy()
			end
		end
	end
end

-- 一文字斬りの剣炎エフェクトを 15F 開始〜36F 終了で再生する（プレイヤー／他プレイヤー／NPC 共通）
function ichimonji.scheduleFlame(character: Model, isLocalOwner: boolean, localToken: number?)
	local ichiCfg = CombatConfig.ICHIMONJI_SKILL
	local startDelay = ichiCfg.FLAME_START_FRAME / FRAME_RATE
	local flameDuration = math.max(1 / FRAME_RATE, (ichiCfg.FLAME_END_FRAME - ichiCfg.FLAME_START_FRAME) / FRAME_RATE)
	local sessions = ichimonji.flameSessions :: { [Model]: number }

	ichimonji.stopFlame(character)
	local mySession = (sessions[character] or 0) + 1
	sessions[character] = mySession

	task.delay(startDelay, function()
		if sessions[character] ~= mySession or not character.Parent then
			return
		end
		local hum = character:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			return
		end
		if isLocalOwner then
			if not ichimonji.active or ichimonji.token ~= localToken then
				return
			end
		elseif character:GetAttribute("IsStunned") == true then
			return
		end

		local swordPart = ichimonji.findSwordPart(character)
		if not swordPart then
			return
		end

		-- 揺らめく本物の炎（Roblox Fire インスタンス）
		local fire = Instance.new("Fire")
		fire.Name = "IchimonjiFlameFire"
		fire.Color = Color3.fromRGB(255, 128, 24)
		fire.SecondaryColor = Color3.fromRGB(255, 242, 165)
		fire.Size = 2.6
		fire.Heat = 10
		fire.Enabled = true
		fire.Parent = swordPart

		-- 炎パーティクル（刀身から立ち上る鮮やかな炎）
		local flame = Instance.new("ParticleEmitter")
		flame.Name = "IchimonjiFlameEmitter"
		flame.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 248, 195)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 138, 32)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(230, 48, 14)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(90, 14, 8)),
		})
		flame.LightEmission = 1
		flame.LightInfluence = 0
		flame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.55),
			NumberSequenceKeypoint.new(0.45, 0.95),
			NumberSequenceKeypoint.new(1.0, 0.12),
		})
		flame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.15),
			NumberSequenceKeypoint.new(0.65, 0.35),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		flame.Lifetime = NumberRange.new(0.14, 0.28)
		flame.Rate = 120
		flame.Speed = NumberRange.new(2.5, 6.5)
		flame.SpreadAngle = Vector2.new(35, 35)
		flame.Acceleration = Vector3.new(0, 14, 0)
		flame.RotSpeed = NumberRange.new(-160, 160)
		flame.Rotation = NumberRange.new(0, 360)
		flame.LockedToPart = false
		flame.Parent = swordPart

		-- 火の粉パーティクル
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "IchimonjiSparkEmitter"
		sparks.Color = ColorSequence.new(Color3.fromRGB(255, 232, 130), Color3.fromRGB(255, 92, 24))
		sparks.LightEmission = 1
		sparks.LightInfluence = 0
		sparks.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.20),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		sparks.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.05),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		sparks.Lifetime = NumberRange.new(0.18, 0.36)
		sparks.Rate = 60
		sparks.Speed = NumberRange.new(5.0, 13.0)
		sparks.SpreadAngle = Vector2.new(60, 60)
		sparks.Acceleration = Vector3.new(0, -10, 0)
		sparks.LockedToPart = false
		sparks.Parent = swordPart

		-- 刀身オレンジ発光
		local light = Instance.new("PointLight")
		light.Name = "IchimonjiFlameLight"
		light.Color = Color3.fromRGB(255, 120, 32)
		light.Brightness = 2.6
		light.Range = 11
		light.Parent = swordPart

		-- 炎の剣閃トレイル（既存の TrailTop / TrailBottom を利用）
		local flameTrail: Trail? = nil
		local trailTop = swordPart:FindFirstChild("TrailTop")
		local trailBottom = swordPart:FindFirstChild("TrailBottom")
		if trailTop and trailTop:IsA("Attachment") and trailBottom and trailBottom:IsA("Attachment") then
			local t = Instance.new("Trail")
			t.Name = "IchimonjiFlameTrail"
			t.Attachment0 = trailTop
			t.Attachment1 = trailBottom
			t.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 248, 190)),
				ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 130, 30)),
				ColorSequenceKeypoint.new(1.0, Color3.fromRGB(215, 35, 12)),
			})
			t.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0.0, 0.08),
				NumberSequenceKeypoint.new(0.6, 0.38),
				NumberSequenceKeypoint.new(1.0, 1.0),
			})
			t.LightEmission = 1
			t.LightInfluence = 0
			t.Lifetime = 0.22
			t.MinLength = 0.05
			t.FaceCamera = true
			t.Enabled = true
			t.Parent = swordPart
			flameTrail = t
		end

		-- 36F 到達で炎放出・発光・トレイルを停止し、残粒子消滅後に破棄
		task.delay(flameDuration, function()
			if fire.Parent then
				fire.Enabled = false
			end
			if flame.Parent then
				flame.Enabled = false
			end
			if sparks.Parent then
				sparks.Enabled = false
			end
			if light.Parent then
				light:Destroy()
			end
			if flameTrail and flameTrail.Parent then
				flameTrail.Enabled = false
				Debris:AddItem(flameTrail, 0.30)
			end
			Debris:AddItem(fire, 0.45)
			Debris:AddItem(flame, 0.35)
			Debris:AddItem(sparks, 0.40)
		end)
	end)
end

-- 一文字斬り終了／中断時にフラグ・トークン・剣炎エフェクトをクリーンアップする
function ichimonji.stop()
	local character = localPlayer.Character
	if character then
		ichimonji.stopFlame(character)
	end
	if not ichimonji.active then
		return
	end
	ichimonji.active = false
	ichimonji.endTime = 0
	ichimonji.token += 1
end

-- 燃焼（体中炎エフェクト）をキャラクター全身から即座に消去する
function burn.stopBodyFlame(character: Model?)
	if not character then
		return
	end
	local sessions = burn.fxSessions :: { [Model]: number }
	sessions[character] = (sessions[character] or 0) + 1
	for _, desc in character:GetDescendants() do
		if
			desc.Name == "BurnBodyFire"
			or desc.Name == "BurnBodyFlameEmitter"
			or desc.Name == "BurnBodySparkEmitter"
			or desc.Name == "BurnBodyLight"
		then
			desc:Destroy()
		end
	end
end

-- 燃焼中の体中炎エフェクトを全身パーツ（頭・胴・両腕・両脚）へ装着する
function burn.startBodyFlame(character: Model, duration: number)
	if not character.Parent then
		return
	end
	burn.stopBodyFlame(character)
	local sessions = burn.fxSessions :: { [Model]: number }
	local mySession = (sessions[character] or 0) + 1
	sessions[character] = mySession

	local bodyPartNames: { [string]: boolean } = {
		["Head"] = true,
		["Torso"] = true,
		["Left Arm"] = true,
		["Right Arm"] = true,
		["Left Leg"] = true,
		["Right Leg"] = true,
		["UpperTorso"] = true,
		["LowerTorso"] = true,
		["LeftUpperArm"] = true,
		["RightUpperArm"] = true,
		["LeftUpperLeg"] = true,
		["RightUpperLeg"] = true,
	}
	local created: { Instance } = {}

	for _, child in character:GetChildren() do
		if child:IsA("BasePart") and bodyPartNames[child.Name] then
			local isTorso = (child.Name == "Torso" or child.Name == "UpperTorso")

			local fire = Instance.new("Fire")
			fire.Name = "BurnBodyFire"
			fire.Color = Color3.fromRGB(255, 120, 20)
			fire.SecondaryColor = Color3.fromRGB(255, 240, 145)
			fire.Size = if isTorso then 4.2 else 2.6
			fire.Heat = if isTorso then 14 else 9
			fire.Enabled = true
			fire.Parent = child
			table.insert(created, fire)

			local flame = Instance.new("ParticleEmitter")
			flame.Name = "BurnBodyFlameEmitter"
			flame.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 246, 185)),
				ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 128, 26)),
				ColorSequenceKeypoint.new(0.8, Color3.fromRGB(220, 40, 10)),
				ColorSequenceKeypoint.new(1.0, Color3.fromRGB(80, 10, 5)),
			})
			flame.LightEmission = 1
			flame.LightInfluence = 0
			flame.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0.0, if isTorso then 0.8 else 0.5),
				NumberSequenceKeypoint.new(0.5, if isTorso then 1.25 else 0.8),
				NumberSequenceKeypoint.new(1.0, 0.15),
			})
			flame.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0.0, 0.2),
				NumberSequenceKeypoint.new(1.0, 1.0),
			})
			flame.Lifetime = NumberRange.new(0.18, 0.36)
			flame.Rate = if isTorso then 55 else 28
			flame.Speed = NumberRange.new(2.0, 6.0)
			flame.SpreadAngle = Vector2.new(40, 40)
			flame.Acceleration = Vector3.new(0, 16, 0)
			flame.LockedToPart = false
			flame.Parent = child
			table.insert(created, flame)

			if isTorso then
				local sparks = Instance.new("ParticleEmitter")
				sparks.Name = "BurnBodySparkEmitter"
				sparks.Color = ColorSequence.new(Color3.fromRGB(255, 232, 130), Color3.fromRGB(255, 85, 20))
				sparks.LightEmission = 1
				sparks.LightInfluence = 0
				sparks.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0.0, 0.22),
					NumberSequenceKeypoint.new(1.0, 0.0),
				})
				sparks.Lifetime = NumberRange.new(0.25, 0.45)
				sparks.Rate = 45
				sparks.Speed = NumberRange.new(5.0, 12.0)
				sparks.SpreadAngle = Vector2.new(75, 75)
				sparks.Acceleration = Vector3.new(0, 6, 0)
				sparks.LockedToPart = false
				sparks.Parent = child
				table.insert(created, sparks)

				local light = Instance.new("PointLight")
				light.Name = "BurnBodyLight"
				light.Color = Color3.fromRGB(255, 115, 25)
				light.Brightness = 3.0
				light.Range = 14
				light.Parent = child
				table.insert(created, light)
			end
		end
	end

	task.delay(duration + 0.15, function()
		if sessions[character] == mySession then
			for _, inst in created do
				if inst.Parent then
					inst:Destroy()
				end
			end
		end
	end)
end

-- ローカルプレイヤーの燃えパニック走りを解放し、移動・向き・ジャンプを復元する
function burn.stopLocal(restoreMovement: boolean)
	local state = burn.active
	if not state then
		return
	end
	burn.active = nil

	if state.linearVelocity and state.linearVelocity.Parent then
		state.linearVelocity:Destroy()
	end
	if state.alignOrientation and state.alignOrientation.Parent then
		state.alignOrientation:Destroy()
	end
	if state.attachment and state.attachment.Parent then
		state.attachment:Destroy()
	end
	if localBundle and localBundle.character == state.character then
		if localBundle.burnPanicTrack and localBundle.burnPanicTrack.IsPlaying then
			localBundle.burnPanicTrack:Stop(CombatConfig.ELEMENT_STATUS.BURN.FADE_TIME / FRAME_RATE)
		end
	end
	if state.rootPart and state.rootPart.Parent then
		local v = state.rootPart.AssemblyLinearVelocity
		state.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
	if state.humanoid and state.humanoid.Parent then
		state.humanoid.AutoRotate = state.prevAutoRotate
		state.humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, state.prevJumpEnabled)
		if restoreMovement and state.humanoid.Health > 0 and os.clock() >= localStunnedUntil and os.clock() >= localGuardStunnedUntil then
			state.humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
end

-- ローカルプレイヤーの燃えパニック走り（3秒間・カメラ方向操作のみ可・WASD/攻撃/ガード/ドッジ/スキル全不可）を開始する
function burn.startLocal(duration: number)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") then
		return
	end

	local burnCfg = CombatConfig.ELEMENT_STATUS.BURN
	local now = os.clock()
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	-- 進行中の全アクション・硬直・押し戻しを強制終了して即パニック走りへ移行
	burn.stopLocal(false)
	stopActiveLunge(false)
	stopActiveJumpBoost(false)
	stopLocalTackle(false)
	stopLocalBodySlam(false)
	stopLocalBlow()
	smiteApi.stop(false)
	ichimonji.stop()
	stab.stop()
	cancelLocalJumpSlash(true)
	stopLocalSprint(false, true)
	stopLocalFlinchAnimation(0)
	isLeftMouseDown = false
	isLocalKicking = false
	localComboStep = 0
	localAttackEndTime = 0
	localStunnedUntil = 0
	localGuardStunnedUntil = 0
	localPushbackToken += 1
	knockdown.token += 1
	knockdown.active = false
	knockdown.canUkemi = false
	knockdown.phase = "None"
	knockdown.landedAt = 0
	knockdown.lastUkemiPressAt = 0
	knockdown.bufferedAction = nil
	knockdown.animTrack = nil
	queuedNextAttack = nil
	queuedSkillAction = nil
	queuedBreakShotTarget = nil
	queuedLandingDodge = false
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	if isLocalGunShieldStance then
		setLocalGunShieldStance(false)
	end

	local dirXZ = Vector3.new(0, 0, -1)
	local camera = workspace.CurrentCamera
	if camera then
		local flat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
		if flat.Magnitude > 1e-4 then
			dirXZ = flat.Unit
		end
	else
		local flat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
		if flat.Magnitude > 1e-4 then
			dirXZ = flat.Unit
		end
	end

	local prevJumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	local prevAutoRotate = humanoid.AutoRotate
	humanoid.AutoRotate = false
	humanoid.WalkSpeed = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	local att = Instance.new("Attachment")
	att.Name = "LocalBurnAttachment"
	att.Parent = rootPart

	local lv = Instance.new("LinearVelocity")
	lv.Name = "LocalBurnVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.new(dirXZ.X * burnCfg.RUN_SPEED, dirXZ.Z * burnCfg.RUN_SPEED)
	lv.Parent = rootPart

	local alignOri = Instance.new("AlignOrientation")
	alignOri.Name = "LocalBurnOrientation"
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = att
	alignOri.MaxTorque = 100000
	alignOri.Responsiveness = burnCfg.TURN_RESPONSIVENESS
	alignOri.CFrame = CFrame.lookAt(Vector3.zero, dirXZ)
	alignOri.Parent = rootPart

	burn.active = {
		character = character,
		humanoid = humanoid,
		rootPart = rootPart,
		endTime = now + duration,
		dirXZ = dirXZ,
		attachment = att,
		linearVelocity = lv,
		alignOrientation = alignOri,
		prevAutoRotate = prevAutoRotate,
		prevJumpEnabled = prevJumpEnabled,
	}

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(burnCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.burnPanicTrack then
			localBundle.burnPanicTrack:Play(burnCfg.FADE_TIME / FRAME_RATE, 1, burnCfg.PLAYBACK_SPEED)
			localBundle.burnPanicTrack:AdjustSpeed(burnCfg.PLAYBACK_SPEED)
			localBundle.activeAttackTrack = localBundle.burnPanicTrack
		end
	end
end

-- ボディスラム叩きつけ時の地面衝撃波リング＆砂塵バースト演出
local function spawnBodySlamShockwaveVfx(slamCenter: Vector3, radius: number)
	local slamCfg = CombatConfig.BODY_SLAM_SKILL
	local ringDuration = slamCfg.SHOCKWAVE_RING_DURATION / FRAME_RATE
	local groundPos = Vector3.new(slamCenter.X, slamCenter.Y - 2.6, slamCenter.Z)
	local rayParams = RaycastParams.new()
	local filterList: { Instance } = {}

	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
			table.insert(filterList, child)
		end
	end
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = filterList

	local hitRay = workspace:Raycast(slamCenter + Vector3.new(0, 2, 0), Vector3.new(0, -12, 0), rayParams)
	if hitRay then
		groundPos = hitRay.Position + Vector3.new(0, 0.08, 0)
	end

	-- 広がる地面衝撃波リング（外輪）
	local ring = Instance.new("Part")
	ring.Name = "BodySlamShockwaveRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(255, 190, 110)
	ring.Transparency = 0.25
	ring.Size = Vector3.new(0.28, 2.2, 2.2)
	ring.CFrame = CFrame.new(groundPos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = workspace

	local outerDiam = radius * 2
	TweenService:Create(
		ring,
		TweenInfo.new(ringDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, outerDiam, outerDiam),
			Transparency = 1,
		}
	):Play()
	Debris:AddItem(ring, ringDuration + 0.05)

	-- 中心クラックフラッシュ＋砂塵パーティクル
	local core = Instance.new("Part")
	core.Name = "BodySlamImpactCore"
	core.Shape = Enum.PartType.Cylinder
	core.Anchored = true
	core.CanCollide = false
	core.CanTouch = false
	core.CanQuery = false
	core.Material = Enum.Material.Neon
	core.Color = Color3.fromRGB(255, 240, 200)
	core.Transparency = 0.15
	core.Size = Vector3.new(0.35, 3.0, 3.0)
	core.CFrame = CFrame.new(groundPos + Vector3.new(0, 0.04, 0)) * CFrame.Angles(0, 0, math.rad(90))
	core.Parent = workspace

	TweenService:Create(
		core,
		TweenInfo.new(ringDuration * 0.6, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.05, radius * 1.15, radius * 1.15),
			Transparency = 1,
		}
	):Play()

	local dust = Instance.new("ParticleEmitter")
	dust.Color = ColorSequence.new(Color3.fromRGB(235, 210, 175), Color3.fromRGB(145, 130, 115))
	dust.LightEmission = 0.2
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.4),
		NumberSequenceKeypoint.new(0.5, 2.4),
		NumberSequenceKeypoint.new(1, 0.4),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Speed = NumberRange.new(14, 28)
	dust.SpreadAngle = Vector2.new(82, 82)
	dust.Acceleration = Vector3.new(0, -35, 0)
	dust.Lifetime = NumberRange.new(0.28, 0.52)
	dust.Rate = 0
	dust.Parent = core
	dust:Emit(26)
	Debris:AddItem(core, 0.75)
end

-- ジャンプ上昇中に左クリック予約されたジャンプ斬りを、最高高度（頂点）到達で開始する（通常ジャンプ軌道を維持）
local function startLocalJumpSlash(character: Model, now: number)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
	local fadeTime = jumpCfg.FADE_TIME / FRAME_RATE
	local bundle: CharacterTrackBundle?
	local track: AnimationTrack? = nil

	queuedJumpSlash = false
	queuedLandingSlash3 = false

	if not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") then
		return
	end
	if activeJumpSlash or activeLunge then
		return
	end
	if now < localFinishCooldownUntil or not canUseCombatInput() then
		return
	end

	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end

	isLocalKicking = false
	isLocalRecoilStunned = false
	localComboStep = 0
	localComboResetAt = 0
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	character:SetAttribute("IsJumpSlashing", true)

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(fadeTime)
		end
		track = bundle.jumpSlashTrack
		if track then
			track:Play(fadeTime, 1, jumpCfg.AIR_PLAYBACK_SPEED)
			track:AdjustSpeed(jumpCfg.AIR_PLAYBACK_SPEED)
			bundle.activeAttackTrack = track
		end
	end

	playCombatSound("SwordSwing", character, 0.06)
	combatActionEvent:FireServer("JumpSlashStart")

	activeJumpSlash = {
		character = character,
		humanoid = humanoid,
		rootPart = rootPart,
		track = track,
		startTime = now,
		holdingPose = false,
		landed = false,
		landEndTime = 0,
		trailEnabled = false,
	}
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
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localKickCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + kickCfg.COOLDOWN / FRAME_RATE
	local kickHitCfg = CombatConfig.getHitboxConfig(kickCfg.HIT_KEY)
	localBreakShotCancelStartAt = now + kickHitCfg.ACTIVE_START / FRAME_RATE
	localBreakShotCancelUntil = localFinishCooldownUntil
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(kickCfg.FADE_TIME / FRAME_RATE)
		end
		if bundle.kickTrack then
			bundle.kickTrack:Play(kickCfg.FADE_TIME / FRAME_RATE, 1, 1)
			bundle.activeAttackTrack = bundle.kickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = kickCfg.LUNGE_START_DELAY / FRAME_RATE,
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
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localKickCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + mmaCfg.COOLDOWN / FRAME_RATE
	local mmaHitCfg = CombatConfig.getHitboxConfig(mmaCfg.HIT_KEY)
	localBreakShotCancelStartAt = now + mmaHitCfg.ACTIVE_START / (FRAME_RATE * speed)
	localBreakShotCancelUntil = localFinishCooldownUntil
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(mmaCfg.FADE_TIME / FRAME_RATE)
		end
		if bundle.mmaKickTrack then
			bundle.mmaKickTrack:Play(mmaCfg.FADE_TIME / FRAME_RATE, 1, speed)
			bundle.mmaKickTrack:AdjustSpeed(speed)
			bundle.activeAttackTrack = bundle.mmaKickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = mmaCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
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
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localKickCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + spinCfg.COOLDOWN / FRAME_RATE
	local spinHitCfg = CombatConfig.getHitboxConfig(spinCfg.HIT_KEY)
	localBreakShotCancelStartAt = now + spinHitCfg.ACTIVE_START / (FRAME_RATE * speed)
	localBreakShotCancelUntil = localFinishCooldownUntil
	queuedNextAttack = nil

	local bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(spinCfg.FADE_TIME / FRAME_RATE)
		end
		if bundle.spinKickTrack then
			bundle.spinKickTrack:Play(spinCfg.FADE_TIME / FRAME_RATE, 1, speed)
			bundle.spinKickTrack:AdjustSpeed(speed)
			bundle.activeAttackTrack = bundle.spinKickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = spinCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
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
	local duration = breakCfg.DURATION / FRAME_RATE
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
	-- 蹴り・パリィ・スラッシュ等の後硬直キャンセル発動時、進行中の踏み込み・トレイル・遅延予約を確実に停止する
	stopActiveLunge(true)
	clearLocalSwordTrail(character)
	localSlashSkillToken += 1
	localBreakShotCancelStartAt = 0
	localBreakShotCancelUntil = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	queuedSkillAction = nil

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
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + duration
	localCanChainAt = now + duration
	localFinishCooldownUntil = now + duration + breakCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(breakCfg.FADE_TIME / FRAME_RATE)
		end
		if bundle.breakShotTrack then
			bundle.breakShotTrack:Play(breakCfg.FADE_TIME / FRAME_RATE, 1, 1)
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
	scheduleSwordSwingSound(character, breakCfg.HIT_KEY, -0.08)

	startLocalLunge(character, {
		startDelay = breakCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration = lungeDuration,
		lockDuration = duration,
		totalDistance = lungeDistance,
		easingStyle = breakCfg.LUNGE_EASING_STYLE,
		easingDirection = breakCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = lungeDir,
	}, now)

	destroyHeartEffect(targetModel)
	combatActionEvent:FireServer("BreakShot", targetModel)
end

-- ダッシュ攻撃（ドッジ中に左クリックで派生・転換した瞬間にドッジ滑走と無敵を即時解除する）
local function executeLocalDashAttack(dirKey: string, now: number)
	local character = localPlayer.Character
	local dashCfg = CombatConfig.getDashAttackConfig(dirKey)
	local moveLockDuration = CombatConfig.getDashAttackMoveLockDuration(dirKey)
	local fadeTime = dashCfg.FADE_TIME / FRAME_RATE
	local lungeDistance = dashCfg.LUNGE_DISTANCE
	local oldDodgeFx: Instance?
	local bundle: CharacterTrackBundle?
	local dashTrack: AnimationTrack?

	if not character then
		return
	end
	if now < localFinishCooldownUntil then
		return
	end
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	-- 後方ダッシュ攻撃など「ドッジ実測距離＋ボーナス距離」設定がある技は、発動タイミングに関わらず同一到達点になるよう前進距離を動的算出する
	if dashCfg.DODGE_RETURN_BONUS_DISTANCE ~= nil and activeLunge and activeLunge.isDodge then
		local rootPart = character:FindFirstChild("HumanoidRootPart")
		if rootPart and rootPart:IsA("BasePart") then
			local deltaXZ = Vector3.new(
				rootPart.Position.X - activeLunge.startPos.X,
				0,
				rootPart.Position.Z - activeLunge.startPos.Z
			)
			local dodgeTravelled = math.max(0, deltaXZ:Dot(activeLunge.directionXZ))
			lungeDistance = dodgeTravelled + dashCfg.DODGE_RETURN_BONUS_DISTANCE
		end
	end

	-- ドッジの滑走移動および無敵演出（シアンハイライト）を即座に終了させる
	stopActiveLunge(true)
	localDodgeEndTime = 0
	localPlayer:SetAttribute("IsDashing", false)
	oldDodgeFx = character:FindFirstChild("CombatDodgeFlash")
	if oldDodgeFx then
		oldDodgeFx:Destroy()
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end

	isLocalKicking = false
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localBreakShotCancelStartAt = 0
	localBreakShotCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + dashCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(fadeTime)
		end
		for _, oldTrack in bundle.dodgeTracks do
			if oldTrack.IsPlaying then
				oldTrack:Stop(fadeTime)
			end
		end
		dashTrack = bundle.dashAttackTracks[dirKey] or bundle.dashAttackTracks.Forward
		if dashTrack then
			dashTrack:Play(fadeTime, 1, 1)
			dashTrack:AdjustSpeed(1)
			bundle.activeAttackTrack = dashTrack
		end
	end

	activeTrails[character] = {
		character = character,
		step = 3,
		startTime = now,
		duration = dashCfg.DURATION / FRAME_RATE,
		startRatio = dashCfg.TRAIL_START_RATIO,
		endRatio = dashCfg.TRAIL_END_RATIO,
	}
	scheduleSwordSwingSound(character, dashCfg.HIT_KEY, 0.04)

	startLocalLunge(character, {
		startDelay = dashCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration = CombatConfig.getDashAttackLungeDuration(dirKey),
		lockDuration = moveLockDuration,
		totalDistance = lungeDistance,
		easingStyle = dashCfg.LUNGE_EASING_STYLE,
		easingDirection = dashCfg.LUNGE_EASING_DIRECTION,
		stopOnContactLock = true,
	}, now)

	combatActionEvent:FireServer("DashAttack", dirKey)
end

-- 背面ヒット（よろけ発生）後の自動素早い追撃（バックダッシュ攻撃モーション：回転斬り上げ・吹っ飛び属性）
local function executeLocalBackFollowup(targetModel: Model?, serverLungeDistance: number?)
	local character = localPlayer.Character
	local followupCfg = CombatConfig.BACK_FOLLOWUP
	local speed = if followupCfg.PLAYBACK_SPEED > 0 then followupCfg.PLAYBACK_SPEED else 1
	local fadeTime = followupCfg.FADE_TIME / FRAME_RATE
	local now = os.clock()
	local myRoot: Instance?
	local targetRoot: Instance?
	local lungeDir: Vector3? = nil
	local lungeDistance: number = followupCfg.LUNGE_MIN_DISTANCE
	local lungeDuration: number
	local moveLockDuration: number
	local oldDodgeFx: Instance?
	local bundle: CharacterTrackBundle?
	local dashTrack: AnimationTrack?

	if not character then
		return
	end
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	stab.stop()
	localDodgeEndTime = 0
	localPlayer:SetAttribute("IsDashing", false)
	oldDodgeFx = character:FindFirstChild("CombatDodgeFlash")
	if oldDodgeFx then
		oldDodgeFx:Destroy()
	end

	myRoot = character:FindFirstChild("HumanoidRootPart")
	if myRoot and myRoot:IsA("BasePart") then
		if targetModel and targetModel.Parent then
			targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
		end
		if targetRoot and targetRoot:IsA("BasePart") then
			local diff = Vector3.new(
				targetRoot.Position.X - myRoot.Position.X,
				0,
				targetRoot.Position.Z - myRoot.Position.Z
			)
			if diff.Magnitude > 1e-4 then
				lungeDir = diff.Unit
				myRoot.CFrame = CFrame.lookAt(myRoot.Position, myRoot.Position + lungeDir)
				lungeDistance = math.clamp(
					diff.Magnitude - followupCfg.LUNGE_STOP_DISTANCE,
					followupCfg.LUNGE_MIN_DISTANCE,
					followupCfg.LUNGE_MAX_DISTANCE
				)
			end
		end
	end
	if serverLungeDistance and serverLungeDistance > 0 then
		lungeDistance = math.clamp(serverLungeDistance, followupCfg.LUNGE_MIN_DISTANCE, followupCfg.LUNGE_MAX_DISTANCE)
	end

	lungeDuration = if followupCfg.LUNGE_SPEED > 0 and lungeDistance > 0 then lungeDistance / followupCfg.LUNGE_SPEED else 0
	moveLockDuration = CombatConfig.getBackFollowupMoveLockDuration(lungeDistance)

	isLocalKicking = false
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localBreakShotCancelStartAt = 0
	localBreakShotCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + followupCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	stopLocalTackle(true)
	cancelLocalJumpSlash(true)

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(fadeTime)
		end
		for _, oldTrack in bundle.dodgeTracks do
			if oldTrack.IsPlaying then
				oldTrack:Stop(fadeTime)
			end
		end
		dashTrack = bundle.dashAttackTracks.Backward or bundle.dashAttackTracks.Forward
		if dashTrack then
			dashTrack:Play(fadeTime, 1, speed)
			dashTrack:AdjustSpeed(speed)
			bundle.activeAttackTrack = dashTrack
		end
	end

	activeTrails[character] = {
		character = character,
		step = 3,
		startTime = now,
		duration = CombatConfig.getBackFollowupDuration(),
		startRatio = followupCfg.TRAIL_START_RATIO,
		endRatio = followupCfg.TRAIL_END_RATIO,
	}
	scheduleSwordSwingSound(character, followupCfg.HIT_KEY, 0.10, speed)

	startLocalLunge(character, {
		startDelay = followupCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
		lungeDuration = lungeDuration,
		lockDuration = moveLockDuration,
		totalDistance = lungeDistance,
		easingStyle = followupCfg.LUNGE_EASING_STYLE,
		easingDirection = followupCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = lungeDir,
	}, now)
end

-- ジャストガード成功後 5F 以内（ガード硬直中でも発動可）か判定する
local function canExecuteLocalParry(now: number): boolean
	local character: Model?
	local humanoid: Humanoid?
	if localParryWindowUntil <= 0 or now > localParryWindowUntil then
		return false
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return false
	end
	if now < localStunnedUntil or now < localDodgeEndTime or activeLunge ~= nil then
		return false
	end
	character = localPlayer.Character
	if not character then
		return false
	end
	humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end
	return true
end

-- ジャストガード成功後 5F 以内の左クリックで発動するパリィ（ガード不能・ダメージ10・ひるみ発生・剣撃中もヒット可能）
local function executeLocalParry(now: number)
	local character = localPlayer.Character
	local parryCfg: CombatConfig.ParryAttackConfig
	local speed: number
	local moveLockDuration: number
	local rootPart: Instance?
	local bundle: CharacterTrackBundle?

	if not character then
		return
	end
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	parryCfg = CombatConfig.PARRY_ATTACK
	speed = if parryCfg.PLAYBACK_SPEED > 0 then parryCfg.PLAYBACK_SPEED else 1
	moveLockDuration = CombatConfig.getParryMoveLockDuration()

	-- ガード硬直・ガード状態・ガードバック押し戻しを即座にキャンセルしてパリィを発動
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localGuardStunnedUntil = 0
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	clearLocalSwordTrail(character)

	rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		local lv = rootPart:FindFirstChild("LocalPushbackVelocity")
		if lv then
			lv:Destroy()
		end
		local att = rootPart:FindFirstChild("LocalPushbackAttachment")
		if att then
			att:Destroy()
		end
	end

	isLocalKicking = true
	isLocalRecoilStunned = false
	localSlashDodgeCancelStartAt = 0
	localSlashDodgeCancelUntil = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localKickCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + parryCfg.COOLDOWN / FRAME_RATE
	local parryHitCfg = CombatConfig.getHitboxConfig(parryCfg.HIT_KEY)
	localBreakShotCancelStartAt = now + parryHitCfg.ACTIVE_START / (FRAME_RATE * speed)
	localBreakShotCancelUntil = localFinishCooldownUntil
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false
	queuedLandingDodge = false
	if activeJumpSlash then
		if activeJumpSlash.track and activeJumpSlash.track.IsPlaying then
			activeJumpSlash.track:Stop(0)
		end
		activeJumpSlash = nil
	end

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(parryCfg.FADE_TIME / FRAME_RATE)
		end
		if bundle.parryTrack then
			bundle.parryTrack:Play(parryCfg.FADE_TIME / FRAME_RATE, 1, speed)
			bundle.parryTrack:AdjustSpeed(speed)
			bundle.activeAttackTrack = bundle.parryTrack
		end
	end

	playCombatSound("SwordSwing", character, 0.25)

	startLocalLunge(character, {
		startDelay = parryCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
		lungeDuration = CombatConfig.getParryLungeDuration(),
		lockDuration = moveLockDuration,
		totalDistance = parryCfg.LUNGE_DISTANCE,
		easingStyle = parryCfg.LUNGE_EASING_STYLE,
		easingDirection = parryCfg.LUNGE_EASING_DIRECTION,
	}, now)

	combatActionEvent:FireServer("Parry")
end

local function handleLocalAttackInput()
	if not canUseCombatInput() then
		return
	end

	local now = os.clock()
	local isForceSlashWindow = (localJustGuardForceSlashUntil > 0 and now <= localJustGuardForceSlashUntil)
	local wantKick = isRightClickHeld() and not isForceSlashWindow
	local isAttacking = (activeLunge ~= nil) or (now < localAttackEndTime)

	-- 10°暗転解除ラインがハートをかすめた後であれば、ブレイクショットを最優先発動
	-- 蹴り（前蹴り／回転蹴り／飛び回し蹴り）・パリィ・スラッシュなどの怯み誘発技の後硬直中でも入力を受け付け、成立時は硬直を即キャンセルして発動する
	local breakTarget = findBreakShotTarget()
	if breakTarget then
		local canCancelHeartbreakInducer = localBreakShotCancelStartAt > 0
			and now >= localBreakShotCancelStartAt
			and now <= localBreakShotCancelUntil
		if canCancelHeartbreakInducer or ((not isAttacking or (not isLocalKicking and now >= localCanChainAt)) and now >= localFinishCooldownUntil) then
			queuedBreakShotTarget = nil
			executeLocalBreakShot(breakTarget, now)
		else
			queuedBreakShotTarget = breakTarget
			queuedNextAttack = nil
		end
		return
	end

	if now < localFinishCooldownUntil then
		return
	end

	if isAttacking then
		if isLocalKicking then
			return
		end
		-- ディレイ入力禁止：ターゲットコンボ枠（COMBO_CANCEL_TIME）と蹴り派生枠（KICK_CANCEL_TIME）を独立判定して先行入力予約
		if localComboStep > 0 and localComboStep < CombatConfig.MAX_COMBO_STEP then
			local curCfg = CombatConfig.getAttackConfig(localComboStep)
			local elapsed = now - localAttackStartTime
			if elapsed >= (curCfg.DURATION / FRAME_RATE) * CombatConfig.COMBO_BUFFER_RATIO then
				if wantKick then
					if now < localKickCanChainAt then
						queuedNextAttack = if localComboStep == 1 then "MmaKick" else "SpinKick"
					end
				elseif now < localCanChainAt then
					queuedNextAttack = "Slash"
				end
			end
		end
		return
	end

	-- ニュートラル時（ディレイ入力不可のため常に前蹴り または 1撃目から開始）
	if wantKick then
		executeLocalFrontKick(now)
		return
	end

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	executeLocalComboStep(1, now)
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

	-- タッチデバイス等（WASD無入力）では Humanoid.MoveDirection から移動方向を算出
	if moveForward == 0 and moveRight == 0 then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local moveDir = humanoid.MoveDirection
			local flatMove = Vector3.new(moveDir.X, 0, moveDir.Z)
			if flatMove.Magnitude > 0.05 then
				local unitMove = flatMove.Unit
				local dotForward = unitMove:Dot(forwardXZ)
				local dotRight = unitMove:Dot(rightXZ)
				local dirKey = if math.abs(dotForward) >= math.abs(dotRight)
					then (if dotForward >= 0 then "Forward" else "Backward")
					else (if dotRight < 0 then "Left" else "Right")
				return unitMove, dirKey
			end
		end
	end

	-- 方向キー（W/A/S/D）およびスティック無入力のドッジは後方へステップ
	if moveForward == 0 and moveRight == 0 then
		return -forwardXZ, "Backward"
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
	return -forwardXZ, "Backward"
end

-- 通常3連撃の攻撃判定開始〜終了+5F、またはガード弾かれ直後の受付ウィンドウ内か判定する
local function canCancelSlashIntoDodge(now: number): boolean
	local character = localPlayer.Character
	local humanoid: Humanoid?
	if localSlashDodgeCancelUntil <= 0 then
		return false
	end
	if not character then
		return false
	end
	humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end
	if now < localGuardStunnedUntil or character:GetAttribute("IsGuardStunned") == true then
		return false
	end
	if isLocalRecoilStunned and now < localStunnedUntil then
		return now <= localSlashDodgeCancelUntil
	end
	if not isLocalKicking and localComboStep > 0 and (now < localAttackEndTime or activeLunge ~= nil) then
		return now >= localSlashDodgeCancelStartAt and now <= localSlashDodgeCancelUntil
	end
	return false
end

local function executeLocalDodge(isUkemi: boolean?, fallbackDirXZ: Vector3?, fallbackDirKey: string?)
	local now = os.clock()
	local ukemiMode = (isUkemi == true)
	local isSlashCancel = if ukemiMode then false else canCancelSlashIntoDodge(now)
	if isSniperCameraMode() then
		return
	end
	if isLocalSprinting or activeJumpSlash then
		return
	end
	if now < localDodgeEndTime or now < localDodgeCooldownUntil then
		return
	end
	if now < inputState.stanceSwitchUntil then
		inputState.clearStanceSwitchLock(true)
	end
	if not ukemiMode and not isSlashCancel and (now < localAttackEndTime or isLocalKicking or activeLunge) then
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
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or (not ukemiMode and isCharacterAirborne(humanoid)) then
		return
	end
	queuedLandingDodge = false
	stopActiveJumpBoost(false)

	local dodgeCfg = CombatConfig.DODGE_SETTINGS
	local dodgeDuration = CombatConfig.getDodgeDuration()
	local invincibleDuration = dodgeCfg.INVINCIBLE_DURATION / FRAME_RATE
	local animFadeTime = dodgeCfg.ANIMATION_FADE_TIME / FRAME_RATE
	local stepDirXZ, dirKey = computeDodgeDirectionAndKey(character)
	if not isAnyMovementKeyDown() and fallbackDirXZ and fallbackDirKey then
		stepDirXZ = fallbackDirXZ
		dirKey = fallbackDirKey
	end
	-- 前ダッシュ時は肩越しカメラのズレを補正し、画面中央（照準）の先へ自然に向かう（最大15°まで）
	if dirKey == "Forward" then
		local camera = workspace.CurrentCamera
		local rootPart = character:FindFirstChild("HumanoidRootPart")
		if camera and rootPart and rootPart:IsA("BasePart") then
			local baseFlat = Vector3.new(stepDirXZ.X, 0, stepDirXZ.Z)
			if baseFlat.Magnitude > 1e-4 then
				baseFlat = baseFlat.Unit
				local vpCenter = camera.ViewportSize * 0.5
				local centerRay = camera:ViewportPointToRay(vpCenter.X, vpCenter.Y)
				local aimOrigin = centerRay.Origin
				local aimDir = centerRay.Direction.Unit
				local camToRootDist = math.max(0, (rootPart.Position - aimOrigin):Dot(aimDir))
				local rayParams = RaycastParams.new()
				rayParams.FilterType = Enum.RaycastFilterType.Exclude
				rayParams.FilterDescendantsInstances = { character, camera }
				rayParams.IgnoreWater = true
				local hitRes = workspace:Raycast(aimOrigin, aimDir * (camToRootDist + 60.0), rayParams)
				local targetDist = if hitRes
					then math.max(camToRootDist + 12.0, (hitRes.Position - aimOrigin).Magnitude)
					else (camToRootDist + 32.0)
				local targetPt = aimOrigin + aimDir * targetDist
				local rawXZ = Vector3.new(targetPt.X - rootPart.Position.X, 0, targetPt.Z - rootPart.Position.Z)
				if rawXZ.Magnitude > 1e-4 then
					local desiredXZ = rawXZ.Unit
					local maxAngle = math.rad(15)
					local angle = math.acos(math.clamp(baseFlat:Dot(desiredXZ), -1, 1))
					if angle > maxAngle and angle > 1e-4 then
						local blended = baseFlat:Lerp(desiredXZ, maxAngle / angle)
						stepDirXZ = if blended.Magnitude > 1e-4 then blended.Unit else baseFlat
					else
						stepDirXZ = desiredXZ
					end
					rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + stepDirXZ)
				end
			end
		end
	end

	if isSlashCancel or ukemiMode then
		-- 剣撃モーション／踏み込み／剣閃トレイル／ガード弾かれ硬直／着地受け身時の吹っ飛びを即座にキャンセルする
		stopActiveLunge(true)
		clearLocalSwordTrail(character)
		localAttackEndTime = 0
		localCanChainAt = 0
		localKickCanChainAt = 0
		localStunnedUntil = 0
		isLocalRecoilStunned = false
		localSlashDodgeCancelStartAt = 0
		localSlashDodgeCancelUntil = 0
		localSlashSkillCancelStartAt = 0
		localSlashSkillCancelUntil = 0
		localPushbackToken += 1
		if localPushbackConn then
			localPushbackConn:Disconnect()
			localPushbackConn = nil
		end
		local oldPushVel = character:FindFirstChild("HumanoidRootPart")
		if oldPushVel and oldPushVel:IsA("BasePart") then
			local lv = oldPushVel:FindFirstChild("LocalPushbackVelocity")
			if lv then
				lv:Destroy()
			end
			local att = oldPushVel:FindFirstChild("LocalPushbackAttachment")
			if att then
				att:Destroy()
			end
			if ukemiMode then
				local curVel = oldPushVel.AssemblyLinearVelocity
				oldPushVel.AssemblyLinearVelocity = Vector3.new(0, math.min(0, curVel.Y), 0)
			end
		end
	end

	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	localParryWindowUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	queuedNextAttack = nil
	queuedSkillAction = nil
	queuedBreakShotTarget = nil
	stopLocalTackle(true)
	cancelLocalJumpSlash(true)
	localDodgeEndTime = now + dodgeDuration
	localDodgeCooldownUntil = now + dodgeCfg.COOLDOWN / FRAME_RATE
	localPlayer:SetAttribute("IsDashing", true)
	inputState.clearStaleActionAttributes(character, false, ukemiMode)

	-- 方向に応じたスタイリッシュなドッジモーションを再生
	local bundle = localBundle
	if bundle and bundle.character == character then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(animFadeTime)
		end
		if isSlashCancel or ukemiMode then
			for _, oldTrack in bundle.hitReactTracks do
				if oldTrack.IsPlaying then
					oldTrack:Stop(animFadeTime)
				end
			end
		end
		for _, oldTrack in bundle.dodgeTracks do
			if oldTrack.IsPlaying then
				oldTrack:Stop(animFadeTime)
			end
		end
		local dodgeTrack = bundle.dodgeTracks[dirKey] or bundle.dodgeTracks.Forward
		if dodgeTrack then
			local trackLen = dodgeTrack.Length
			local playSpeed = if trackLen > 0 and dodgeDuration > 0
				then math.clamp(trackLen / dodgeDuration, 0.35, 1.5)
				else 1
			dodgeTrack:Play(animFadeTime, 1, playSpeed)
			dodgeTrack:AdjustSpeed(playSpeed)
			bundle.activeAttackTrack = dodgeTrack
		end
	end

	-- 滑るようなステップ移動（DISTANCE / SPEED 連動のイージング滑走・敵手前ストッパー有効で乗り上げ・飛び越え防止）
	startLocalLunge(character, {
		startDelay = 0,
		lungeDuration = dodgeDuration,
		lockDuration = dodgeDuration,
		totalDistance = dodgeCfg.DISTANCE,
		easingStyle = dodgeCfg.EASING_STYLE,
		easingDirection = dodgeCfg.EASING_DIRECTION,
		overrideDirectionXZ = stepDirXZ,
		skipTargetStopper = false,
		isDodge = true,
		dodgeDirKey = dirKey,
		stopOnContactLock = true,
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
	TweenService:Create(dodgeHighlight, TweenInfo.new(invincibleDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		FillTransparency = 1,
		OutlineTransparency = 1,
	}):Play()
	Debris:AddItem(dodgeHighlight, invincibleDuration + 3 / FRAME_RATE)

	-- 残量35未満の最後の1回ドッジでサーバー側 IsBurnout 判定と競合しないよう、先にイベントを送信してからスタミナを消費する
	combatActionEvent:FireServer(if ukemiMode then "UkemiDodge" else "Dodge")
	StaminaManager.Consume(staminaCfg.DASH_STAMINA_COST)
end

-- ダウン状態クリア（新規被弾・受け身成立・燃焼・死亡・起き上がり完了時）
function knockdown.clear(stopAnim: boolean)
	knockdown.token += 1
	knockdown.active = false
	knockdown.canUkemi = false
	knockdown.phase = "None"
	knockdown.landedAt = 0
	knockdown.lastUkemiPressAt = 0
	knockdown.bufferedAction = nil
	if stopAnim and knockdown.animTrack and knockdown.animTrack.IsPlaying then
		knockdown.animTrack:Stop(3 / FRAME_RATE)
	end
	knockdown.animTrack = nil
end

-- ダウン中・起き上がり無敵中の最終入力を記録（1スロット上書き）
function knockdown.bufferAction(kind: string, skillName: string?)
	local entry: { [string]: any } = {
		kind = kind,
		skillName = skillName,
	}
	if kind == "Dodge" then
		local character = localPlayer.Character
		if character then
			local dirXZ, dirKey = computeDodgeDirectionAndKey(character)
			entry.dodgeDirXZ = dirXZ
			entry.dodgeDirKey = dirKey
		end
	end
	knockdown.bufferedAction = entry
end

-- 着地瞬間ダッシュ受け身（ダウン回避）を実行する
function knockdown.tryUkemiDodge(now: number): boolean
	if not knockdown.active or not knockdown.canUkemi then
		return false
	end
	if burn.active ~= nil or isLocalGrabbed or now < localDodgeCooldownUntil or now < localDodgeEndTime then
		return false
	end
	local staminaCfg = CombatConfig.STAMINA_SETTINGS
	if StaminaManager.IsBurnout() or not StaminaManager.CanConsumePartial(staminaCfg.DASH_STAMINA_COST) then
		return false
	end
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return false
	end

	localHitReactToken += 1
	knockdown.clear(true)
	executeLocalDodge(true)
	return true
end

-- 吹っ飛び／浮かし着地時の地上ダウン（30F 静止）→ 起き上がり再開（53F）制御
function knockdown.onLanded(expectedToken: number)
	if not knockdown.active or knockdown.token ~= expectedToken or knockdown.phase ~= "Airborne" then
		return
	end
	local now = os.clock()
	local kdCfg = CombatConfig.KNOCKDOWN_SETTINGS

	-- 着地前 6F 以内にダッシュが押されていた場合は着地瞬間ダッシュ受け身成立！
	if knockdown.canUkemi and knockdown.lastUkemiPressAt > 0 and (now - knockdown.lastUkemiPressAt) <= (kdCfg.UKEMI_PRE_LAND_WINDOW / FRAME_RATE) then
		if knockdown.tryUkemiDodge(now) then
			return
		end
	end

	knockdown.phase = "Down"
	knockdown.landedAt = now

	local holdPosSec = kdCfg.DOWN_HOLD_ANIM_FRAME / FRAME_RATE
	local getupStartPosSec = kdCfg.GETUP_ANIM_START_FRAME / FRAME_RATE
	local downStaySec = kdCfg.DOWN_STAY_FRAMES / FRAME_RATE
	local getupSec = kdCfg.GETUP_DURATION_FRAMES / FRAME_RATE
	local activeTrack = knockdown.animTrack

	if activeTrack then
		if not activeTrack.IsPlaying then
			activeTrack:Play(0, 1, 0)
		end
		activeTrack.TimePosition = holdPosSec
		activeTrack:AdjustSpeed(0)
	end

	-- サーバー側の起き上がり開始タイミング（localStunnedUntil - 34F）と同期して 53F から起き上がりモーションを再開
	local waitToGetup = math.max(0, math.min(downStaySec, (localStunnedUntil - getupSec) - now))
	if waitToGetup <= 0.01 then
		waitToGetup = downStaySec
	end
	task.delay(waitToGetup, function()
		if not knockdown.active or knockdown.token ~= expectedToken then
			return
		end
		knockdown.phase = "Getup"
		if activeTrack then
			if not activeTrack.IsPlaying then
				activeTrack:Play(0, 1, 1)
			end
			activeTrack.TimePosition = getupStartPosSec
			activeTrack:AdjustSpeed(1)
		end
	end)
end

--------------------------------------------------------------------------------
-- 射撃モード（アサルトライフル想定）：実体弾ビジュアル・マズルフラッシュ・着弾演出・フルオート発射
--------------------------------------------------------------------------------

-- ワールド空間の任意座標で戦闘効果音を再生する（着弾音等）
local function playWorldCombatSound(soundKey: string, worldPos: Vector3, pitchOffset: number?)
	local sfxCfg = CombatConfig.SOUND_SETTINGS[soundKey]
	local anchor: Attachment
	local sound: Sound
	local jitter: number

	if not sfxCfg or sfxCfg.SOUND_ID == "" or sfxCfg.VOLUME <= 0 then
		return
	end

	anchor = Instance.new("Attachment")
	anchor.Name = "CombatWorldSFX_" .. soundKey
	anchor.WorldPosition = worldPos
	anchor.Parent = workspace.Terrain

	sound = Instance.new("Sound")
	sound.SoundId = sfxCfg.SOUND_ID
	sound.Volume = sfxCfg.VOLUME
	sound.RollOffMinDistance = 10
	sound.RollOffMaxDistance = 85
	jitter = (math.random() * 2 - 1) * sfxCfg.PITCH_VARIATION
	sound.PlaybackSpeed = math.max(0.25, sfxCfg.PLAYBACK_SPEED + (pitchOffset or 0) + jitter)
	sound.Parent = anchor
	sound:Play()

	sound.Ended:Connect(function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
	Debris:AddItem(anchor, 3)
end

-- 発射時の銃口マズルフラッシュ（3F 閃光）
local function spawnMuzzleFlash(worldPos: Vector3, unitDir: Vector3)
	local duration = math.max(1, CombatConfig.RANGED_COMBAT.MUZZLE_FLASH_DURATION) / FRAME_RATE
	local flashPart = Instance.new("Part")
	local light = Instance.new("PointLight")

	flashPart.Name = "GunShieldMuzzleFlash"
	flashPart.Shape = Enum.PartType.Ball
	flashPart.Size = Vector3.new(0.45, 0.45, 0.75)
	flashPart.CFrame = CFrame.lookAt(worldPos, worldPos + unitDir)
	flashPart.Anchored = true
	flashPart.CanCollide = false
	flashPart.CanTouch = false
	flashPart.CanQuery = false
	flashPart.CastShadow = false
	flashPart.Material = Enum.Material.Neon
	flashPart.Color = Color3.fromRGB(255, 220, 120)
	flashPart.Transparency = 0.1
	flashPart.Parent = workspace

	light.Color = Color3.fromRGB(255, 210, 110)
	light.Brightness = 3.2
	light.Range = 9
	light.Parent = flashPart

	TweenService:Create(flashPart, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.85, 0.85, 1.1),
		Transparency = 1,
	}):Play()
	TweenService:Create(light, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = 0,
	}):Play()
	Debris:AddItem(flashPart, duration + 2 / FRAME_RATE)
end

-- 着弾時の小さな火花エフェクト
local function spawnBulletImpactSparks(hitPos: Vector3, hitNormal: Vector3, hitKind: string)
	local duration = math.max(2, CombatConfig.RANGED_COMBAT.IMPACT_FX_DURATION) / FRAME_RATE
	local sparkCount = if hitKind == "Headshot" then 6 elseif hitKind == "Blocked" then 5 else 4
	local sparkColor = if hitKind == "Headshot"
		then Color3.fromRGB(255, 215, 65)
		elseif hitKind == "Blocked" then Color3.fromRGB(130, 210, 255)
		elseif hitKind == "Hit" then Color3.fromRGB(255, 95, 85)
		else Color3.fromRGB(255, 215, 130)
	local baseDir = if hitNormal.Magnitude > 1e-4 then hitNormal.Unit else Vector3.new(0, 1, 0)

	for _ = 1, sparkCount do
		local spark = Instance.new("Part")
		local spread = Vector3.new(
			(math.random() - 0.5) * 1.4,
			(math.random() - 0.3) * 1.4,
			(math.random() - 0.5) * 1.4
		)
		local outDir = (baseDir + spread).Unit
		local dist = 0.7 + math.random() * 1.1

		spark.Name = "BulletImpactSpark"
		spark.Size = Vector3.new(0.10, 0.10, 0.35)
		spark.CFrame = CFrame.lookAt(hitPos, hitPos + outDir)
		spark.Anchored = true
		spark.CanCollide = false
		spark.CanTouch = false
		spark.CanQuery = false
		spark.CastShadow = false
		spark.Material = Enum.Material.Neon
		spark.Color = sparkColor
		spark.Transparency = 0
		spark.Parent = workspace

		TweenService:Create(spark, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = CFrame.lookAt(hitPos + outDir * dist, hitPos + outDir * (dist + 1)),
			Size = Vector3.new(0.02, 0.02, 0.05),
			Transparency = 1,
		}):Play()
		Debris:AddItem(spark, duration + 2 / FRAME_RATE)
	end
end

-- 視覚用の実体弾プロジェクタイルを生成して飛翔リストへ登録する
local function spawnVisualBullet(shooterChar: Model?, muzzlePos: Vector3, unitDir: Vector3)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local bulletPart = Instance.new("Part")
	local att0 = Instance.new("Attachment")
	local att1 = Instance.new("Attachment")
	local trail = Instance.new("Trail")
	local rayParams = RaycastParams.new()

	bulletPart.Name = "GunShieldBulletVisual"
	bulletPart.Size = Vector3.new(0.11, 0.11, 1.35)
	bulletPart.CFrame = CFrame.lookAt(muzzlePos, muzzlePos + unitDir)
	bulletPart.Anchored = true
	bulletPart.CanCollide = false
	bulletPart.CanTouch = false
	bulletPart.CanQuery = false
	bulletPart.CastShadow = false
	bulletPart.Material = Enum.Material.Neon
	bulletPart.Color = Color3.fromRGB(255, 232, 145)
	bulletPart.Parent = workspace

	att0.Position = Vector3.new(0, 0, -0.5)
	att0.Parent = bulletPart
	att1.Position = Vector3.new(0, 0, 0.5)
	att1.Parent = bulletPart

	trail.Attachment0 = att0
	trail.Attachment1 = att1
	trail.Lifetime = 4 / FRAME_RATE
	trail.MinLength = 0.05
	trail.FaceCamera = true
	trail.LightEmission = 1
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 175)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 145, 55)),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Parent = bulletPart

	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	if shooterChar then
		rayParams.FilterDescendantsInstances = { shooterChar }
	else
		rayParams.FilterDescendantsInstances = {}
	end
	rayParams.IgnoreWater = true

	table.insert(activeVisualBullets, {
		part = bulletPart,
		position = muzzlePos,
		velocity = unitDir * rangedCfg.BULLET_SPEED,
		distanceTraveled = 0,
		maxRange = rangedCfg.MAX_RANGE,
		raycastParams = rayParams,
	})
end

-- 視覚用実体弾を毎 RenderStepped でスイープ移動し、着弾／射程到達で即時消去する
local function updateVisualBullets(dt: number)
	local gravity = CombatConfig.RANGED_COMBAT.BULLET_GRAVITY
	local i = #activeVisualBullets

	while i >= 1 do
		local bullet = activeVisualBullets[i]
		local prevPos = bullet.position
		local vel = bullet.velocity
		local stepVec: Vector3
		local stepDist: number
		local remaining: number
		local result: RaycastResult?

		if not bullet.part.Parent then
			table.remove(activeVisualBullets, i)
			i -= 1
			continue
		end

		if gravity ~= 0 then
			vel = vel + Vector3.new(0, -gravity * dt, 0)
			bullet.velocity = vel
		end

		stepVec = vel * dt
		stepDist = stepVec.Magnitude
		remaining = bullet.maxRange - bullet.distanceTraveled
		if remaining <= 0 or stepDist <= 1e-5 then
			bullet.part:Destroy()
			table.remove(activeVisualBullets, i)
			i -= 1
			continue
		end
		if stepDist > remaining then
			stepVec = stepVec.Unit * remaining
			stepDist = remaining
		end

		result = workspace:Raycast(prevPos, stepVec, bullet.raycastParams)
		if result then
			bullet.part.CFrame = CFrame.lookAt(result.Position, result.Position + stepVec.Unit)
			bullet.part.Transparency = 1
			Debris:AddItem(bullet.part, 3 / FRAME_RATE)
			table.remove(activeVisualBullets, i)
		else
			local nextPos = prevPos + stepVec
			bullet.position = nextPos
			bullet.distanceTraveled += stepDist
			bullet.part.CFrame = CFrame.lookAt(nextPos, nextPos + stepVec.Unit)
			if bullet.distanceTraveled >= bullet.maxRange then
				bullet.part:Destroy()
				table.remove(activeVisualBullets, i)
			end
		end

		i -= 1
	end
end

-- ガンシールドの左右 2 連銃口位置（交互）を算出する（取得不可時は HRP 正面フォールバック）
local function computeLocalMuzzlePosition(character: Model): Vector3
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local shieldObj = character:FindFirstChild("EquippedMedievalShield")
	local shieldPart: BasePart? = nil
	local offsets = rangedCfg.BARREL_LOCAL_OFFSETS
	local rootPart: Instance?

	if shieldObj then
		if shieldObj:IsA("BasePart") then
			shieldPart = shieldObj
		elseif shieldObj:IsA("Model") then
			local found = shieldObj:FindFirstChild("MedievalShield") or shieldObj.PrimaryPart or shieldObj:FindFirstChildWhichIsA("BasePart", true)
			if found and found:IsA("BasePart") then
				shieldPart = found
			end
		end
	end

	if shieldPart and #offsets > 0 then
		local idx = ((localBarrelIndex - 1) % #offsets) + 1
		localBarrelIndex = (idx % #offsets) + 1
		local worldPos: Vector3 = shieldPart.CFrame:PointToWorldSpace(offsets[idx])
		return worldPos
	end

	rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		local worldPos: Vector3 = rootPart.CFrame:PointToWorldSpace(rangedCfg.FALLBACK_MUZZLE_OFFSET)
		return worldPos
	end
	return Vector3.zero
end

-- 描画中クロスヘア矩形領域内から一様ランダムに照準点を抽選し、銃口→着弾点の発射単位ベクトルを返す
local function computeRandomSpreadAimDirection(character: Model, muzzlePos: Vector3): Vector3
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local camera = workspace.CurrentCamera
	local halfRect: Vector2
	local crosshairApi: any = (_G :: any).Crosshair or (shared :: any).Crosshair
	local modeCfg = if isSniperCameraMode() then rangedCfg.SPREAD.sniper else rangedCfg.SPREAD.range
	local viewportCenter: Vector2
	local offsetX: number
	local offsetY: number
	local ray: Ray
	local rayParams: RaycastParams
	local hitResult: RaycastResult?
	local aimPoint: Vector3
	local rawDir: Vector3

	if not camera then
		local rootPart = character:FindFirstChild("HumanoidRootPart")
		if rootPart and rootPart:IsA("BasePart") then
			return rootPart.CFrame.LookVector
		end
		return Vector3.new(0, 0, -1)
	end

	if crosshairApi and typeof(crosshairApi.GetSpreadRectHalfSizePx) == "function" then
		halfRect = (crosshairApi.GetSpreadRectHalfSizePx :: (any) -> Vector2)(crosshairApi)
	else
		halfRect = Vector2.new(modeCfg.MIN_HALF_PX, modeCfg.MIN_HALF_PX)
	end

	viewportCenter = camera.ViewportSize * 0.5
	offsetX = (math.random() * 2 - 1) * halfRect.X
	offsetY = (math.random() * 2 - 1) * halfRect.Y
	ray = camera:ViewportPointToRay(viewportCenter.X + offsetX, viewportCenter.Y + offsetY)

	rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character, camera }
	rayParams.IgnoreWater = true

	hitResult = workspace:Raycast(ray.Origin, ray.Direction.Unit * rangedCfg.MAX_RANGE, rayParams)
	aimPoint = if hitResult then hitResult.Position else (ray.Origin + ray.Direction.Unit * rangedCfg.MAX_RANGE)

	rawDir = aimPoint - muzzlePos
	if rawDir.Magnitude <= 1e-4 or rawDir.Unit:Dot(ray.Direction.Unit) < 0.2 then
		return ray.Direction.Unit
	end
	return rawDir.Unit
end

-- 射撃モード（range / sniper）時の 1 発射撃を試みる（長押しフルオート対応）
local function tryFireLocalShot(now: number)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local fireIntervalSec = rangedCfg.FIRE_INTERVAL / FRAME_RATE
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local ammoAttr = localPlayer:GetAttribute("Ammo")
	local currentAmmo = if typeof(ammoAttr) == "number" then ammoAttr else rangedCfg.MAX_AMMO
	local modeName: "range" | "sniper"
	local muzzlePos: Vector3
	local shotDir: Vector3
	local crosshairApi: any
	local camApi: any
	local recoilCfg = rangedCfg.RECOIL
	local recoilScale: number
	local pitchDeg: number
	local yawDeg: number

	if not isGunShieldCameraMode() then
		return
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	if not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	if
		isLocalGuarding
		or activeLunge ~= nil
		or activeJumpSlash ~= nil
		or now < localAttackEndTime
		or now < localDodgeEndTime
		or now < localStunnedUntil
		or now < localGuardStunnedUntil
	then
		return
	end
	if currentAmmo < 1 then
		return
	end
	if now < localLastShotTime + fireIntervalSec then
		return
	end

	-- スプリント中に射撃した場合はスプリントを自動解除する
	if isLocalSprinting then
		stopLocalSprint(true)
	end

	syncLocalRangedModeState()
	localLastShotTime = now
	modeName = if isSniperCameraMode() then "sniper" else "range"
	muzzlePos = computeLocalMuzzlePosition(character)
	shotDir = computeRandomSpreadAimDirection(character, muzzlePos)

	-- クライアント即時レスポンス（実体弾・マズルフラッシュ・射撃音・拡散・反動）
	spawnVisualBullet(character, muzzlePos, shotDir)
	spawnMuzzleFlash(muzzlePos, shotDir)
	playCombatSound("GunShot", character)

	crosshairApi = (_G :: any).Crosshair or (shared :: any).Crosshair
	if crosshairApi and typeof(crosshairApi.AddShotSpread) == "function" then
		(crosshairApi.AddShotSpread :: (any, string) -> ())(crosshairApi, modeName)
	end

	camApi = (_G :: any).CameraController or (shared :: any).CameraController
	if camApi and typeof(camApi.AddRecoil) == "function" then
		recoilScale = if modeName == "sniper" then recoilCfg.SNIPER_MULTIPLIER else 1.0
		pitchDeg = (recoilCfg.PITCH_MIN_DEG + math.random() * (recoilCfg.PITCH_MAX_DEG - recoilCfg.PITCH_MIN_DEG)) * recoilScale
		yawDeg = ((math.random() * 2 - 1) * recoilCfg.YAW_MAX_DEG) * recoilScale
		;(camApi.AddRecoil :: (number, number) -> ())(math.rad(pitchDeg), math.rad(yawDeg))
	end

	combatActionEvent:FireServer("FireShot", muzzlePos, shotDir)
end

inputState.rangedDashToken = 0

function inputState.spawnRangedDashChargeVfx(character: Model, durationSec: number)
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return
	end
	local muzzlePos = computeLocalMuzzlePosition(character)
	local localOffset = rootPart.CFrame:PointToObjectSpace(muzzlePos)

	local att = Instance.new("Attachment")
	att.Name = "RangedDashChargeAttachment"
	att.Position = localOffset
	att.Parent = rootPart

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 195, 70)
	light.Brightness = 3.2
	light.Range = 11
	light.Parent = att

	local rdCfg = CombatConfig.RANGED_DASH_ATTACK
	local chargeSpeed = rdCfg.ANIM_PLAYBACK_SPEED or 2.0
	local chargeFlame = Instance.new("ParticleEmitter")
	chargeFlame.Name = "ChargeFlame"
	chargeFlame.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 225)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 185, 50)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 95, 20)),
	})
	chargeFlame.LightEmission = 0.95
	chargeFlame.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.3),
		NumberSequenceKeypoint.new(1, 0.15),
	})
	chargeFlame.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	chargeFlame.Lifetime = NumberRange.new(0.10 / chargeSpeed, 0.18 / chargeSpeed)
	chargeFlame.Rate = 120 * chargeSpeed
	chargeFlame.Speed = NumberRange.new(2 * chargeSpeed, 6 * chargeSpeed)
	chargeFlame.SpreadAngle = Vector2.new(180, 180)
	chargeFlame.Parent = att

	local chargeSparks = Instance.new("ParticleEmitter")
	chargeSparks.Name = "ChargeSparks"
	chargeSparks.Color = ColorSequence.new(Color3.fromRGB(255, 240, 160), Color3.fromRGB(255, 140, 30))
	chargeSparks.LightEmission = 1
	chargeSparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.28),
		NumberSequenceKeypoint.new(1, 0),
	})
	chargeSparks.Lifetime = NumberRange.new(0.10, 0.16)
	chargeSparks.Rate = 90
	chargeSparks.Speed = NumberRange.new(5, 11)
	chargeSparks.SpreadAngle = Vector2.new(180, 180)
	chargeSparks.Parent = att

	task.delay(durationSec, function()
		chargeFlame.Enabled = false
		chargeSparks.Enabled = false
		light.Brightness = 0
		Debris:AddItem(att, 0.25)
	end)
end

function inputState.spawnRangedDashBlastVfx(_character: Model?, muzzlePos: Vector3, aimDir: Vector3)
	local rdCfg = CombatConfig.RANGED_DASH_ATTACK
	local dir = if aimDir.Magnitude > 1e-4 then aimDir.Unit else Vector3.new(0, 0, -1)
	local range = rdCfg.RANGE
	local travelSec = rdCfg.BLAST_DURATION
	local endPos = muzzlePos + dir * range
	local startCF = CFrame.lookAt(muzzlePos, muzzlePos + dir)

	local container = Instance.new("Part")
	container.Name = "RangedDashBlastProjectile"
	container.Shape = Enum.PartType.Ball
	container.Size = Vector3.new(1.3, 1.3, 2.2)
	container.CFrame = startCF
	container.Anchored = true
	container.CanCollide = false
	container.CanTouch = false
	container.CanQuery = false
	container.CastShadow = false
	container.Material = Enum.Material.Neon
	container.Color = Color3.fromRGB(255, 255, 235)
	container.Transparency = 0.05
	container.Parent = workspace

	-- 外殻の黄色〜オレンジ炎オーラ
	local outerAura = Instance.new("Part")
	outerAura.Name = "BlastOuterAura"
	outerAura.Shape = Enum.PartType.Ball
	outerAura.Size = Vector3.new(2.2, 2.2, 3.2)
	outerAura.CFrame = startCF * CFrame.new(0, 0, 0.4)
	outerAura.Anchored = true
	outerAura.CanCollide = false
	outerAura.CanTouch = false
	outerAura.CanQuery = false
	outerAura.CastShadow = false
	outerAura.Material = Enum.Material.Neon
	outerAura.Color = Color3.fromRGB(255, 145, 30)
	outerAura.Transparency = 0.35
	outerAura.Parent = container

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 190, 75)
	light.Brightness = 4.5
	light.Range = 16
	light.Parent = container

	-- 後方へ吹き出す炎・黒煙・スパーク用の向き付きアタッチメント（+Z が後方なので Back 面から噴射）
	local backAtt = Instance.new("Attachment")
	backAtt.Position = Vector3.new(0, 0, 0.5)
	backAtt.Parent = container

	local flameEmitter = Instance.new("ParticleEmitter")
	flameEmitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 220)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 200, 55)),
		ColorSequenceKeypoint.new(0.75, Color3.fromRGB(255, 105, 15)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 45, 10)),
	})
	flameEmitter.LightEmission = 0.9
	flameEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.4),
		NumberSequenceKeypoint.new(0.4, 1.8),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	flameEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	flameEmitter.EmissionDirection = Enum.NormalId.Back
	flameEmitter.SpreadAngle = Vector2.new(22, 22)
	flameEmitter.Lifetime = NumberRange.new(0.14, 0.24)
	flameEmitter.Rate = 200
	flameEmitter.Speed = NumberRange.new(14, 28)
	flameEmitter.Parent = backAtt

	local smokeEmitter = Instance.new("ParticleEmitter")
	smokeEmitter.Color = ColorSequence.new(Color3.fromRGB(70, 70, 75), Color3.fromRGB(35, 35, 40))
	smokeEmitter.LightEmission = 0
	smokeEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.5),
		NumberSequenceKeypoint.new(1, 2.6),
	})
	smokeEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.52),
		NumberSequenceKeypoint.new(1, 1),
	})
	smokeEmitter.EmissionDirection = Enum.NormalId.Back
	smokeEmitter.SpreadAngle = Vector2.new(26, 26)
	smokeEmitter.Lifetime = NumberRange.new(0.18, 0.30)
	smokeEmitter.Rate = 95
	smokeEmitter.Speed = NumberRange.new(8, 16)
	smokeEmitter.Parent = backAtt

	local sparkLineEmitter = Instance.new("ParticleEmitter")
	sparkLineEmitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 195)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 180, 45)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 95, 10)),
	})
	sparkLineEmitter.LightEmission = 1
	sparkLineEmitter.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparkLineEmitter.Squash = NumberSequence.new(1.8)
	sparkLineEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.24),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkLineEmitter.EmissionDirection = Enum.NormalId.Back
	sparkLineEmitter.SpreadAngle = Vector2.new(24, 24)
	sparkLineEmitter.Lifetime = NumberRange.new(0.14, 0.25)
	sparkLineEmitter.Rate = 280
	sparkLineEmitter.Speed = NumberRange.new(26, 48)
	sparkLineEmitter.Parent = backAtt

	local dotSparkEmitter = Instance.new("ParticleEmitter")
	dotSparkEmitter.Color = ColorSequence.new(Color3.fromRGB(255, 240, 160), Color3.fromRGB(255, 130, 25))
	dotSparkEmitter.LightEmission = 1
	dotSparkEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 0),
	})
	dotSparkEmitter.EmissionDirection = Enum.NormalId.Back
	dotSparkEmitter.SpreadAngle = Vector2.new(28, 28)
	dotSparkEmitter.Lifetime = NumberRange.new(0.12, 0.24)
	dotSparkEmitter.Rate = 180
	dotSparkEmitter.Speed = NumberRange.new(18, 36)
	dotSparkEmitter.Parent = backAtt

	flameEmitter:Emit(18)
	sparkLineEmitter:Emit(28)
	dotSparkEmitter:Emit(18)

	local startT = os.clock()
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - startT
		local alpha = math.clamp(elapsed / travelSec, 0, 1)
		local pos = muzzlePos:Lerp(endPos, alpha)
		local cf = CFrame.lookAt(pos, pos + dir)
		container.CFrame = cf
		outerAura.CFrame = cf * CFrame.new(0, 0, 0.4)
		if alpha >= 1 then
			if conn then
				conn:Disconnect()
				conn = nil
			end
			flameEmitter:Emit(16)
			sparkLineEmitter:Emit(24)
			smokeEmitter:Emit(10)
			flameEmitter.Enabled = false
			smokeEmitter.Enabled = false
			sparkLineEmitter.Enabled = false
			dotSparkEmitter.Enabled = false
			TweenService:Create(container, TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Transparency = 1,
				Size = Vector3.new(2.0, 2.0, 2.8),
			}):Play()
			TweenService:Create(outerAura, TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Transparency = 1,
				Size = Vector3.new(3.2, 3.2, 3.8),
			}):Play()
			TweenService:Create(light, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Brightness = 0,
			}):Play()
			Debris:AddItem(container, 0.38)
		end
	end)
end

function inputState.executeLocalRangedDashShot(now: number)
	local rdCfg = CombatConfig.RANGED_DASH_ATTACK
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local ammoAttr = localPlayer:GetAttribute("Ammo")
	local currentAmmo = if typeof(ammoAttr) == "number" then ammoAttr else rangedCfg.MAX_AMMO
	local windupSec = rdCfg.WINDUP_FRAMES / FRAME_RATE
	local totalDuration = (rdCfg.WINDUP_FRAMES + rdCfg.RECOVERY_FRAMES) / FRAME_RATE

	if not isGunShieldCameraMode() then
		return
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	if not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	if isLocalGuarding or now < localFinishCooldownUntil or now < localStunnedUntil or now < localGuardStunnedUntil then
		return
	end
	if currentAmmo < 1 then
		return
	end

	-- ダッシュ（ドッジ）の移動・無敵・アニメーションは止めずそのまま継続する
	inputState.rangedDashToken += 1
	local myToken = inputState.rangedDashToken

	localLastShotTime = now
	localFinishCooldownUntil = now + totalDuration + rdCfg.COOLDOWN / FRAME_RATE

	local function fireShotNow()
		if inputState.rangedDashToken ~= myToken then
			return
		end
		local curChar = localPlayer.Character
		local curHum = curChar and curChar:FindFirstChildOfClass("Humanoid")
		if not curChar or not curHum or curHum.Health <= 0 then
			return
		end
		if os.clock() < localStunnedUntil or os.clock() < localGuardStunnedUntil then
			return
		end
		if not isGunShieldCameraMode() or localPlayer:GetAttribute("IsLoggedIn") ~= true then
			return
		end

		local muzzlePos = computeLocalMuzzlePosition(curChar)
		local camera = workspace.CurrentCamera
		local curRoot = curChar:FindFirstChild("HumanoidRootPart")
		local aimOrigin: Vector3
		local aimDir: Vector3
		local tanHalfX = rdCfg.REF_HALF_WIDTH / rdCfg.REF_DISTANCE
		local tanHalfY = rdCfg.REF_HALF_HEIGHT / rdCfg.REF_DISTANCE
		local modeName: "range" | "sniper" = if isSniperCameraMode() then "sniper" else "range"
		local crosshairApi: any = (_G :: any).Crosshair or (shared :: any).Crosshair

		if camera then
			local viewportCenter = camera.ViewportSize * 0.5
			local centerRay = camera:ViewportPointToRay(viewportCenter.X, viewportCenter.Y)
			aimOrigin = centerRay.Origin
			aimDir = centerRay.Direction.Unit
		else
			aimOrigin = if curRoot and curRoot:IsA("BasePart") then curRoot.Position else muzzlePos
			aimDir = if curRoot and curRoot:IsA("BasePart") then curRoot.CFrame.LookVector else Vector3.new(0, 0, -1)
		end

		-- カメラ位置→銃口位置のパララックス（ズレ）を通常射撃と同じレイキャストで補正
		local camToMuzzleDist = math.max(0, (muzzlePos - aimOrigin):Dot(aimDir))
		local maxCamRayDist = camToMuzzleDist + rdCfg.RANGE
		local camRayParams = RaycastParams.new()
		camRayParams.FilterType = Enum.RaycastFilterType.Exclude
		camRayParams.FilterDescendantsInstances = if camera then { curChar, camera } else { curChar }
		camRayParams.IgnoreWater = true
		local camHit = workspace:Raycast(aimOrigin, aimDir * maxCamRayDist, camRayParams)
		local targetPoint = if camHit then camHit.Position else (aimOrigin + aimDir * maxCamRayDist)

		local rawBlastDir = targetPoint - muzzlePos
		local blastDir: Vector3
		if rawBlastDir.Magnitude <= 1e-4 or rawBlastDir.Unit:Dot(aimDir) < 0.2 then
			blastDir = aimDir
		else
			blastDir = rawBlastDir.Unit
		end

		combatActionEvent:FireServer("RangedDashShotFire", muzzlePos, aimOrigin, aimDir, Vector2.new(tanHalfX, tanHalfY))

		-- 図のようなエフェクトを纏った弾を発射（12studs先までエフェクトのみ飛翔）
		inputState.spawnRangedDashBlastVfx(curChar, muzzlePos, blastDir)
		playCombatSound("GunShot", curChar, -0.15)

		if crosshairApi and typeof(crosshairApi.AddShotSpread) == "function" then
			(crosshairApi.AddShotSpread :: (any, string) -> ())(crosshairApi, modeName)
		end

		local camApi: any = (_G :: any).CameraController or (shared :: any).CameraController
		if camApi and typeof(camApi.AddRecoil) == "function" then
			local recoilCfg = rangedCfg.RECOIL
			local recoilScale = (if modeName == "sniper" then recoilCfg.SNIPER_MULTIPLIER else 1.0) * 1.5
			local pitchDeg = recoilCfg.PITCH_MAX_DEG * recoilScale
			;(camApi.AddRecoil :: (number, number) -> ())(math.rad(pitchDeg), 0)
		end
	end

	if windupSec <= 0 then
		fireShotNow()
	else
		inputState.spawnRangedDashChargeVfx(character, windupSec)
		task.delay(windupSec, fireShotNow)
	end
end

--------------------------------------------------------------------------------
-- 格闘スキル「スラッシュ（Eキー）」：ニュートラル発動＋剣撃ヒット/通常ガード後キャンセル発動
--------------------------------------------------------------------------------

local function isSlashSkillReady(now: number): boolean
	local endServerTime = localPlayer:GetAttribute("SlashSkillCooldownEndServerTime")
	if now < localSlashSkillCooldownUntil then
		return false
	end
	if typeof(endServerTime) == "number" and endServerTime > workspace:GetServerTimeNow() then
		return false
	end
	return true
end

-- 全スキル（スラッシュ E／タックル R／ボディスラム G）共通の剣撃キャンセル・通常ガード弾かれキャンセル・ダッシュ（ドッジ）キャンセル可否判定
local function evaluateLocalSkillActivation(
	now: number,
	isReady: boolean,
	respectSlashHitDelay: boolean
): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local isStunned = now < localStunnedUntil
	local isDodging = (activeLunge ~= nil and activeLunge.isDodge == true) or (now < localDodgeEndTime)
	local isAttacking = (not isDodging) and ((activeLunge ~= nil) or (activeJumpSlash ~= nil) or (now < localAttackEndTime))
	local canCancelDodge: boolean
	local canCancelRecoil: boolean
	local canCancelAttack: boolean
	local inHitCancel: boolean
	local inSlashCancel: boolean
	local waitingHitCancelDelay: boolean

	if not isMeleeCameraMode() then
		return false, false, false, false
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return false, false, false, false
	end
	if not character or not humanoid or humanoid.Health <= 0 then
		return false, false, false, false
	end
	if not isReady then
		return false, false, false, false
	end
	if isLocalKicking or now < localGuardStunnedUntil then
		return false, false, false, false
	end
	if activeLunge and activeLunge.isSkillLunge then
		return false, false, false, false
	end
	if activeTackle ~= nil or isLocalBodySlamming or isLocalBlowing or smiteState.active or ichimonji.active or stab.active or burn.active ~= nil or isLocalGrabbed then
		return false, false, false, false
	end

	canCancelDodge = isDodging and not isStunned
	-- 通常ガード弾かれからのスキルキャンセルはドッジ枠から独立したスキルキャンセル専用枠（localSkillCancelUntil）のみで判定する
	canCancelRecoil = isStunned
		and isLocalRecoilStunned
		and localSkillCancelUntil > 0
		and now >= localSkillCancelStartAt
		and now <= localSkillCancelUntil
	inHitCancel = localSkillCancelUntil > 0
		and now >= localSkillCancelStartAt
		and now <= localSkillCancelUntil
	waitingHitCancelDelay = respectSlashHitDelay
		and localSkillCancelUntil > 0
		and now < localSkillCancelStartAt
	-- 剣撃（空振り含む）からのスキルキャンセルはドッジキャンセル枠を流用せず、独立した SKILL_CANCEL_TIME 専用枠のみで判定する
	inSlashCancel = (not isLocalKicking)
		and localComboStep > 0
		and localSlashSkillCancelUntil > 0
		and now >= localSlashSkillCancelStartAt
		and now <= localSlashSkillCancelUntil
		and not waitingHitCancelDelay
	canCancelAttack = isAttacking and (inHitCancel or inSlashCancel)

	if isStunned and not canCancelRecoil then
		return false, false, false, false
	end
	if isAttacking and not canCancelAttack then
		return false, false, false, false
	end
	if not canCancelAttack and not canCancelRecoil and not canCancelDodge and now < localFinishCooldownUntil then
		return false, false, false, false
	end

	return true, canCancelAttack, canCancelRecoil, canCancelDodge
end

-- スキル発動時の剣撃／弾かれ硬直／ダッシュ（ドッジ）キャンセル共通クリーンアップ
local function clearStateForLocalSkillCancel(
	character: Model,
	canCancelAttack: boolean,
	canCancelRecoil: boolean,
	canCancelDodge: boolean
)
	local oldDodgeFx: Instance?
	local hrp: Instance?
	if canCancelDodge then
		stopActiveLunge(true)
		localDodgeEndTime = 0
		localPlayer:SetAttribute("IsDashing", false)
		oldDodgeFx = character:FindFirstChild("CombatDodgeFlash")
		if oldDodgeFx then
			oldDodgeFx:Destroy()
		end
		if localBundle then
			for _, oldTrack in localBundle.dodgeTracks do
				if oldTrack.IsPlaying then
					oldTrack:Stop(3 / FRAME_RATE)
				end
			end
		end
	end
	if canCancelAttack or canCancelRecoil then
		stopActiveLunge(true)
		cancelLocalJumpSlash(true)
		clearLocalSwordTrail(character)
		localStunnedUntil = 0
		isLocalRecoilStunned = false
		localAttackEndTime = 0
		localCanChainAt = 0
		localKickCanChainAt = 0
		localComboResetAt = 0
		localKickComboResetAt = 0
		localSlashDodgeCancelStartAt = 0
		localSlashDodgeCancelUntil = 0
		localSlashSkillCancelStartAt = 0
		localSlashSkillCancelUntil = 0
		localSkillCancelStartAt = 0
		localSkillCancelUntil = 0
		localBreakShotCancelStartAt = 0
		localBreakShotCancelUntil = 0
		localPushbackToken += 1
		hrp = character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			local lv = hrp:FindFirstChild("LocalPushbackVelocity")
			if lv then
				lv:Destroy()
			end
			local att = hrp:FindFirstChild("LocalPushbackAttachment")
			if att then
				att:Destroy()
			end
		end
		if localBundle then
			for _, oldTrack in localBundle.hitReactTracks do
				if oldTrack.IsPlaying then
					oldTrack:Stop(2 / FRAME_RATE)
				end
			end
		end
	end
end

local function canExecuteLocalSlashSkill(now: number): (boolean, boolean, boolean, boolean)
	return evaluateLocalSkillActivation(now, isSlashSkillReady(now), true)
end

-- 剣撃のスキルキャンセル解禁時刻（SKILL_CANCEL_TIME / ヒット解禁待機）到達前の先行入力を予約できるか判定する
local function tryQueueLocalSkillCancel(skillName: "SlashSkill" | "Tackle" | "BodySlam" | "Blow" | "Smite" | "Ichimonji" | "Stab", now: number, isReady: boolean)
	if
		not isMeleeCameraMode()
		or localPlayer:GetAttribute("IsLoggedIn") ~= true
		or GuiService.MenuIsOpen
		or not isReady
		or isLocalKicking
		or now < localDodgeEndTime
		or now < localGuardStunnedUntil
		or now < localStunnedUntil
		or activeTackle ~= nil
		or isLocalBodySlamming
		or isLocalBlowing
		or smiteState.active
		or ichimonji.active
		or stab.active
		or burn.active ~= nil
		or isLocalGrabbed
	then
		return
	end
	local isInCancelableSlash = (activeLunge ~= nil and not activeLunge.isDodge and not activeLunge.isSkillLunge)
		or activeJumpSlash ~= nil
		or now < localAttackEndTime
	if not isInCancelableSlash then
		return
	end
	local waitingHit = localSkillCancelUntil > 0
		and now < localSkillCancelStartAt
		and localSkillCancelStartAt <= localSkillCancelUntil
	local waitingSlashSkill = localComboStep > 0
		and localSlashSkillCancelUntil > 0
		and now < localSlashSkillCancelStartAt
		and localSlashSkillCancelStartAt <= localSlashSkillCancelUntil
	if waitingHit or waitingSlashSkill then
		queuedSkillAction = skillName
		queuedNextAttack = nil
	end
end

local function executeLocalSlashSkill(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = canExecuteLocalSlashSkill(now)
	local isCancel = (canCancelAttack or canCancelRecoil or canCancelDodge)
	local character = localPlayer.Character
	local rootPart: Instance?
	local skillCfg = CombatConfig.SLASH_SKILL
	local timing = CombatConfig.getSlashSkillTiming(isCancel)
	local moveLockDuration = CombatConfig.getSlashSkillMoveLockDuration(isCancel)
	local lungeDuration = CombatConfig.getSlashSkillLungeDuration()
	local faceDir = Vector3.new(0, 0, -1)
	local camera = workspace.CurrentCamera
	local bundle: CharacterTrackBundle?
	local mySkillToken: number

	if not ok or not character then
		-- 剣撃のスキルキャンセル解禁時刻（SKILL_CANCEL_TIME / 14F / 18F）前の先行入力を予約し、解禁フレームで最速発動する
		tryQueueLocalSkillCancel("SlashSkill", now, isSlashSkillReady(now))
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	-- スプリント中・盾ガード中は自動解除して即発動
	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end

	-- 剣撃／通常ガード弾かれ硬直／ダッシュ（ドッジ）からのキャンセル時は進行中の動作・無敵・押し戻しを即クリア
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)

	rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		if camera then
			local camLook = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
			if camLook.Magnitude > 1e-4 then
				faceDir = camLook.Unit
			end
		else
			local rLook = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
			if rLook.Magnitude > 1e-4 then
				faceDir = rLook.Unit
			end
		end
		faceDir = findSoftMagnetDirection(character, rootPart, faceDir)
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + faceDir)
	end

	localSlashSkillToken += 1
	mySkillToken = localSlashSkillToken
	isLocalKicking = false
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	queuedSkillAction = nil
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localKickCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + skillCfg.FINISH_COOLDOWN / FRAME_RATE
	localBreakShotCancelStartAt = now + timing.activeStartFrames / FRAME_RATE
	localBreakShotCancelUntil = localFinishCooldownUntil
	localSlashSkillCooldownUntil = now + skillCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false

	bundle = localBundle
	if bundle then
		if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
			bundle.activeAttackTrack:Stop(skillCfg.FADE_TIME / FRAME_RATE)
		end
		for _, oldTrack in bundle.hitReactTracks do
			if oldTrack.IsPlaying then
				oldTrack:Stop(2 / FRAME_RATE)
			end
		end
		if bundle.slashSkillTrack then
			-- 通常発動は 0F〜14F（8/14x）、キャンセル発動は 0F〜20F（0.40x）で溜め再生し、突進開始と同時に 1.0x へ加速して一気に斬り抜く
			bundle.slashSkillTrack:Play(skillCfg.FADE_TIME / FRAME_RATE, 1, timing.windupPlaybackSpeed)
			bundle.slashSkillTrack:AdjustSpeed(timing.windupPlaybackSpeed)
			bundle.activeAttackTrack = bundle.slashSkillTrack
			task.delay(timing.windupFrames / FRAME_RATE, function()
				if localSlashSkillToken == mySkillToken and bundle and bundle.slashSkillTrack and bundle.slashSkillTrack.IsPlaying then
					bundle.slashSkillTrack:AdjustSpeed(skillCfg.SLASH_PLAYBACK_SPEED)
				end
			end)
			local swingDelaySec = math.max(0, timing.windupFrames - 8) / FRAME_RATE
			task.delay(swingDelaySec, function()
				if localSlashSkillToken == mySkillToken and character.Parent then
					playCombatSound("SwordSwing", character, -0.06)
				end
			end)
		end
	end

	activeTrails[character] = {
		character = character,
		step = 3,
		startTime = now,
		duration = moveLockDuration,
		startRatio = timing.trailStartRatio,
		endRatio = timing.trailEndRatio,
	}

	startLocalLunge(character, {
		startDelay = timing.lungeStartDelayFrames / FRAME_RATE,
		lungeDuration = lungeDuration,
		lockDuration = moveLockDuration,
		totalDistance = skillCfg.LUNGE_DISTANCE,
		easingStyle = skillCfg.LUNGE_EASING_STYLE,
		easingDirection = skillCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = faceDir,
		skipTargetStopper = false,
		isSkillLunge = true,
		stopOnContactLock = true,
	}, now)

	combatActionEvent:FireServer("SlashSkill", isCancel)
end

local function isTackleSkillReady(now: number): boolean
	local endServerTimeAttr = localPlayer:GetAttribute("TackleSkillCooldownEndServerTime")
	if typeof(endServerTimeAttr) == "number" and endServerTimeAttr > 0 then
		if workspace:GetServerTimeNow() < endServerTimeAttr - 0.03 then
			return false
		end
	end
	return now >= localTackleCooldownUntil
end

local function canExecuteLocalTackle(now: number): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false, false, false, false
	end
	return evaluateLocalSkillActivation(now, isTackleSkillReady(now), true)
end

local function executeLocalTackle(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = canExecuteLocalTackle(now)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local tackleCfg = CombatConfig.TACKLE_SKILL
	local runDuration = CombatConfig.getTackleRunDuration()
	local postWalkDuration = CombatConfig.getTacklePostWalkDuration()
	local camera = workspace.CurrentCamera
	local dirXZ = Vector3.new(0, 0, -1)
	local att: Attachment
	local lv: LinearVelocity
	local alignOri: AlignOrientation
	local prevAutoRotate: boolean
	local prevJumpEnabled: boolean

	if not ok or not character or not humanoid or not rootPart or not rootPart:IsA("BasePart") then
		tryQueueLocalSkillCancel("Tackle", now, isTackleSkillReady(now))
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)
	stopLocalFlinchAnimation(2 / FRAME_RATE)

	if camera then
		local flat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
		if flat.Magnitude > 1e-4 then
			dirXZ = flat.Unit
		end
	else
		local flat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
		if flat.Magnitude > 1e-4 then
			dirXZ = flat.Unit
		end
	end

	prevJumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	prevAutoRotate = humanoid.AutoRotate
	humanoid.AutoRotate = false
	humanoid.WalkSpeed = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	att = Instance.new("Attachment")
	att.Name = "LocalTackleAttachment"
	att.Parent = rootPart

	lv = Instance.new("LinearVelocity")
	lv.Name = "LocalTackleVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.new(dirXZ.X * tackleCfg.RUN_SPEED, dirXZ.Z * tackleCfg.RUN_SPEED)
	lv.Parent = rootPart

	alignOri = Instance.new("AlignOrientation")
	alignOri.Name = "LocalTackleOrientation"
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = att
	alignOri.MaxTorque = 100000
	alignOri.Responsiveness = tackleCfg.TURN_RESPONSIVENESS
	alignOri.CFrame = CFrame.lookAt(Vector3.zero, dirXZ)
	alignOri.Parent = rootPart

	activeTackle = {
		character = character,
		humanoid = humanoid,
		rootPart = rootPart,
		phase = "Running",
		startTime = now,
		runEndTime = now + runDuration,
		postWalkEndTime = now + runDuration + postWalkDuration,
		dirXZ = dirXZ,
		attachment = att,
		linearVelocity = lv,
		alignOrientation = alignOri,
		prevAutoRotate = prevAutoRotate,
		prevJumpEnabled = prevJumpEnabled,
	}

	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedSkillAction = nil
	localTackleCooldownUntil = now + tackleCfg.COOLDOWN / FRAME_RATE
	localFinishCooldownUntil = now + runDuration + postWalkDuration + tackleCfg.FINISH_COOLDOWN / FRAME_RATE

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(tackleCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.tackleTrack then
			localBundle.tackleTrack:Play(tackleCfg.FADE_TIME / FRAME_RATE, 1, tackleCfg.PLAYBACK_SPEED)
			localBundle.tackleTrack:AdjustSpeed(tackleCfg.PLAYBACK_SPEED)
			localBundle.activeAttackTrack = localBundle.tackleTrack
		end
	end

	playCombatSound("SwordSwing", character, -0.18)
	combatActionEvent:FireServer("TackleStart")
end

-- タックル走行中に左クリックで即座に派生するドロップキック
local function executeLocalDropKick(now: number)
	local state = activeTackle
	local dropCfg = CombatConfig.DROP_KICK
	local moveLockDuration = CombatConfig.getDropKickMoveLockDuration()
	local lungeDuration = CombatConfig.getDropKickLungeDuration()
	local camera = workspace.CurrentCamera
	local character: Model
	local rootPart: Instance?
	local faceDir: Vector3

	if not state or state.phase ~= "Running" then
		return
	end
	character = state.character
	faceDir = state.dirXZ
	if camera then
		local flat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
		if flat.Magnitude > 1e-4 then
			faceDir = flat.Unit
		end
	end

	stopLocalTackle(false)
	rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + faceDir)
	end
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	isLocalKicking = true
	localBreakShotCancelStartAt = 0
	localBreakShotCancelUntil = 0
	localComboStep = 0
	localComboResetAt = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + dropCfg.COOLDOWN / FRAME_RATE

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(dropCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.dropKickTrack then
			localBundle.dropKickTrack:Play(dropCfg.FADE_TIME / FRAME_RATE, 1, 1)
			localBundle.dropKickTrack:AdjustSpeed(1)
			localBundle.activeAttackTrack = localBundle.dropKickTrack
		end
	end

	startLocalLunge(character, {
		startDelay = dropCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration = lungeDuration,
		lockDuration = moveLockDuration,
		totalDistance = dropCfg.LUNGE_DISTANCE,
		easingStyle = dropCfg.LUNGE_EASING_STYLE,
		easingDirection = dropCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = faceDir,
		skipTargetStopper = false,
	}, now)

	playCombatSound("SwordSwing", character, 0.14)
	combatActionEvent:FireServer("DropKick")
end

local function isBodySlamSkillReady(now: number): boolean
	local endServerTimeAttr = localPlayer:GetAttribute("BodySlamSkillCooldownEndServerTime")
	if typeof(endServerTimeAttr) == "number" and endServerTimeAttr > 0 then
		if workspace:GetServerTimeNow() < endServerTimeAttr - 0.03 then
			return false
		end
	end
	return now >= localBodySlamCooldownUntil
end

local function canExecuteLocalBodySlam(now: number): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false, false, false, false
	end
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = evaluateLocalSkillActivation(now, isBodySlamSkillReady(now), true)
	-- スラムは剣撃キャンセル（および弾かれキャンセル）で発動不可（ニュートラル／ドッジキャンセルのみ可）
	if not ok or canCancelAttack or canCancelRecoil then
		return false, false, false, false
	end
	return true, false, false, canCancelDodge
end

-- 格闘投げ技スキル「ボディスラム（Gキー）」：剣＋盾を即時非表示にし掴みモーションを再生してサーバーへ要求
local function executeLocalBodySlam(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = canExecuteLocalBodySlam(now)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local slamCfg = CombatConfig.BODY_SLAM_SKILL
	local grabDuration = CombatConfig.getBodySlamGrabDuration()
	local camera = workspace.CurrentCamera
	local faceDir = Vector3.new(0, 0, -1)

	if not ok or not character or not humanoid or not rootPart or not rootPart:IsA("BasePart") then
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)
	stopLocalFlinchAnimation(2 / FRAME_RATE)

	if camera then
		local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
		if camFlat.Magnitude > 1e-4 then
			faceDir = camFlat.Unit
		end
	else
		local rFlat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
		if rFlat.Magnitude > 1e-4 then
			faceDir = rFlat.Unit
		end
	end
	rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + faceDir)

	bodySlamPrevAutoRotate = humanoid.AutoRotate
	bodySlamPrevJumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	humanoid.AutoRotate = false
	humanoid.WalkSpeed = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	localBodySlamToken += 1
	isLocalBodySlamming = true
	localBodySlamEndTime = now + grabDuration
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedSkillAction = nil
	localAttackStartTime = now
	localAttackEndTime = now + grabDuration
	localCanChainAt = now + grabDuration
	localFinishCooldownUntil = now + grabDuration + slamCfg.FINISH_COOLDOWN / FRAME_RATE
	localBodySlamCooldownUntil = now + slamCfg.COOLDOWN / FRAME_RATE

	syncLocalWeaponVisibility()

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(slamCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.bodySlamGrabTrack then
			localBundle.bodySlamGrabTrack:Play(slamCfg.FADE_TIME / FRAME_RATE, 1, 1)
			localBundle.bodySlamGrabTrack:AdjustSpeed(1)
			localBundle.activeAttackTrack = localBundle.bodySlamGrabTrack
		end
	end

	playCombatSound("SwordSwing", character, -0.22)
	combatActionEvent:FireServer("BodySlamStart")
end

local function isBlowSkillReady(now: number): boolean
	local endServerTimeAttr = localPlayer:GetAttribute("BlowSkillCooldownEndServerTime")
	if typeof(endServerTimeAttr) == "number" and endServerTimeAttr > 0 then
		if workspace:GetServerTimeNow() < endServerTimeAttr - 0.03 then
			return false
		end
	end
	return now >= localBlowCooldownUntil
end

local function canExecuteLocalBlow(now: number): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false, false, false, false
	end
	return evaluateLocalSkillActivation(now, isBlowSkillReady(now), true)
end

-- 格闘スキル「ブロウ」：パリィモーションを 16F 発生で再生し、発動中シールド非表示・0F〜32Fスーパーアーマーで近距離の相手を大吹っ飛びさせる
local function executeLocalBlow(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = canExecuteLocalBlow(now)
	local character = localPlayer.Character
	local rootPart: Instance?
	local blowCfg = CombatConfig.BLOW_SKILL
	local moveLockDuration = CombatConfig.getBlowMoveLockDuration()
	local lungeDuration = CombatConfig.getBlowLungeDuration()
	local camera = workspace.CurrentCamera
	local faceDir = Vector3.new(0, 0, -1)
	local myBlowToken: number

	if not ok or not character then
		tryQueueLocalSkillCancel("Blow", now, isBlowSkillReady(now))
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)
	stopLocalFlinchAnimation(2 / FRAME_RATE)

	rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		if camera then
			local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
			if camFlat.Magnitude > 1e-4 then
				faceDir = camFlat.Unit
			end
		else
			local rFlat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
			if rFlat.Magnitude > 1e-4 then
				faceDir = rFlat.Unit
			end
		end
		faceDir = findSoftMagnetDirection(character, rootPart, faceDir)
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + faceDir)
	end

	localBlowToken += 1
	myBlowToken = localBlowToken
	isLocalBlowing = true
	localBlowEndTime = now + moveLockDuration
	isLocalKicking = false
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + blowCfg.FINISH_COOLDOWN / FRAME_RATE
	localBlowCooldownUntil = now + blowCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false

	syncLocalWeaponVisibility()

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(blowCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.parryTrack then
			-- 0F〜32F を 1.0x（16F発生）で再生し、32F 到達後に残心戻りを 2.0x へ加速して 54F で終了する
			localBundle.parryTrack:Play(blowCfg.FADE_TIME / FRAME_RATE, 1, blowCfg.ACTIVE_PLAYBACK_SPEED)
			localBundle.parryTrack:AdjustSpeed(blowCfg.ACTIVE_PLAYBACK_SPEED)
			localBundle.activeAttackTrack = localBundle.parryTrack
			task.delay(blowCfg.RECOVERY_START_FRAME / FRAME_RATE, function()
				if localBlowToken == myBlowToken and localBundle and localBundle.parryTrack and localBundle.parryTrack.IsPlaying then
					localBundle.parryTrack:AdjustSpeed(blowCfg.RECOVERY_PLAYBACK_SPEED)
				end
			end)
		end
	end

	local blowHitCfg = CombatConfig.getHitboxConfig(blowCfg.HIT_KEY)
	task.delay(math.max(0, blowHitCfg.ACTIVE_START - 8) / FRAME_RATE, function()
		if localBlowToken == myBlowToken and character.Parent then
			playCombatSound("SwordSwing", character, -0.14)
		end
	end)

	startLocalLunge(character, {
		startDelay = blowCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration = lungeDuration,
		lockDuration = moveLockDuration,
		totalDistance = blowCfg.LUNGE_DISTANCE,
		easingStyle = blowCfg.LUNGE_EASING_STYLE,
		easingDirection = blowCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = faceDir,
		skipTargetStopper = false,
	}, now)

	combatActionEvent:FireServer("BlowStart")
end

function smiteApi.isReady(now: number): boolean
	local endServerTimeAttr = localPlayer:GetAttribute("SmiteSkillCooldownEndServerTime")
	if typeof(endServerTimeAttr) == "number" and endServerTimeAttr > 0 then
		if workspace:GetServerTimeNow() < endServerTimeAttr - 0.03 then
			return false
		end
	end
	return now >= smiteState.cooldownUntil
end

function smiteApi.canExecute(now: number): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false, false, false, false
	end
	return evaluateLocalSkillActivation(now, smiteApi.isReady(now), true)
end

-- 格闘スキル「スマイト」：0F〜22F 地上溜め→22F〜50F イーズアウト上昇（高さ 10.1 スタッド）→50F〜62F 急降下着地（前方 10.0 スタッド＆半径 10.0 スタッド衝撃波）→62F〜86F 後隙
function smiteApi.execute(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = smiteApi.canExecute(now)
	local character = localPlayer.Character
	local humanoid: Humanoid?
	local rootPart: Instance?
	local smiteCfg = CombatConfig.SMITE_SKILL
	local moveLockDuration = CombatConfig.getSmiteMoveLockDuration()
	local camera = workspace.CurrentCamera
	local faceDir = Vector3.new(0, 0, -1)
	local mySmiteToken: number
	local startPos: Vector3
	local endPos: Vector3

	if not ok or not character then
		tryQueueLocalSkillCancel("Smite", now, smiteApi.isReady(now))
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)
	stopLocalFlinchAnimation(2 / FRAME_RATE)

	humanoid = character:FindFirstChildOfClass("Humanoid")
	rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or not rootPart:IsA("BasePart") then
		return
	end

	if camera then
		local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
		if camFlat.Magnitude > 1e-4 then
			faceDir = camFlat.Unit
		end
	else
		local rFlat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
		if rFlat.Magnitude > 1e-4 then
			faceDir = rFlat.Unit
		end
	end
	faceDir = findSoftMagnetDirection(character, rootPart, faceDir)
	startPos = rootPart.Position
	endPos = smiteApi.computeLandingPos(character, startPos, faceDir)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	rootPart.CFrame = CFrame.lookAt(startPos, startPos + faceDir)

	smiteState.prevAutoRotate = humanoid.AutoRotate
	smiteState.prevJumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	humanoid.AutoRotate = false
	humanoid.WalkSpeed = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	smiteState.token += 1
	mySmiteToken = smiteState.token
	smiteState.active = true
	smiteState.endTime = now + moveLockDuration
	localPlayer:SetAttribute("IsSmiting", true)
	isLocalKicking = false
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + smiteCfg.FINISH_COOLDOWN / FRAME_RATE
	smiteState.cooldownUntil = now + smiteCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false

	smiteApi.finishArc(false)
	smiteState.arc = {
		character = character,
		rootPart = rootPart,
		startTime = now,
		startPos = startPos,
		endPos = endPos,
		fwdUnit = faceDir,
		takeoffDelay = smiteCfg.TAKEOFF_FRAME / FRAME_RATE,
		apexDelay = smiteCfg.APEX_FRAME / FRAME_RATE,
		impactDelay = smiteCfg.IMPACT_FRAME / FRAME_RATE,
		peakHeight = smiteCfg.PEAK_HEIGHT,
		anchoredActive = false,
		prevAnchored = rootPart.Anchored,
	}

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(smiteCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.smiteTrack then
			localBundle.smiteTrack:Play(smiteCfg.FADE_TIME / FRAME_RATE, 1, 1)
			localBundle.smiteTrack:AdjustSpeed(1)
			localBundle.activeAttackTrack = localBundle.smiteTrack
		end
	end

	-- 離陸開始（22F = Leap_Ascent）に合わせて跳躍風切り音を再生
	task.delay(smiteCfg.TAKEOFF_FRAME / FRAME_RATE, function()
		if smiteState.token == mySmiteToken and character.Parent then
			playCombatSound("SwordSwing", character, 0.08)
		end
	end)

	combatActionEvent:FireServer("SmiteStart", faceDir)
end

function ichimonji.isReady(now: number): boolean
	local endServerTimeAttr = localPlayer:GetAttribute("IchimonjiSkillCooldownEndServerTime")
	if typeof(endServerTimeAttr) == "number" and endServerTimeAttr > 0 then
		if workspace:GetServerTimeNow() < endServerTimeAttr - 0.03 then
			return false
		end
	end
	return now >= ichimonji.cooldownUntil
end

function ichimonji.canExecute(now: number): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false, false, false, false
	end
	return evaluateLocalSkillActivation(now, ichimonji.isReady(now), true)
end

-- 格闘スキル「一文字斬り」：25F発生・15F〜26Fで4スタッド前進・15F〜36F剣に炎エフェクト・50ダメージ・スーパーアーマーなし
function ichimonji.execute(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = ichimonji.canExecute(now)
	local character = localPlayer.Character
	local rootPart: Instance?
	local ichiCfg = CombatConfig.ICHIMONJI_SKILL
	local moveLockDuration = CombatConfig.getIchimonjiMoveLockDuration()
	local lungeDuration = CombatConfig.getIchimonjiLungeDuration()
	local camera = workspace.CurrentCamera
	local faceDir = Vector3.new(0, 0, -1)
	local myToken: number

	if not ok or not character then
		tryQueueLocalSkillCancel("Ichimonji", now, ichimonji.isReady(now))
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)
	stopLocalFlinchAnimation(2 / FRAME_RATE)

	rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		if camera then
			local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
			if camFlat.Magnitude > 1e-4 then
				faceDir = camFlat.Unit
			end
		else
			local rFlat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
			if rFlat.Magnitude > 1e-4 then
				faceDir = rFlat.Unit
			end
		end
		faceDir = findSoftMagnetDirection(character, rootPart, faceDir)
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + faceDir)
	end

	ichimonji.token += 1
	myToken = ichimonji.token
	ichimonji.active = true
	ichimonji.endTime = now + moveLockDuration
	isLocalKicking = false
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + ichiCfg.FINISH_COOLDOWN / FRAME_RATE
	ichimonji.cooldownUntil = now + ichiCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(ichiCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.ichimonjiTrack then
			localBundle.ichimonjiTrack:Play(ichiCfg.FADE_TIME / FRAME_RATE, 1, 1)
			localBundle.ichimonjiTrack:AdjustSpeed(1)
			localBundle.activeAttackTrack = localBundle.ichimonjiTrack
		end
	end

	-- 15F〜36F 剣に炎エフェクトを表示
	ichimonji.scheduleFlame(character, true, myToken)

	-- 25F 攻撃発生の 8F 前（17F）に風切り音を再生
	local ichiHitCfg = CombatConfig.getHitboxConfig(ichiCfg.HIT_KEY)
	task.delay(math.max(0, ichiHitCfg.ACTIVE_START - 8) / FRAME_RATE, function()
		if ichimonji.token == myToken and ichimonji.active and character.Parent then
			playCombatSound("SwordSwing", character, -0.10)
		end
	end)

	-- 15F〜26F（11F 間）に 4.0 スタッド前進
	startLocalLunge(character, {
		startDelay = ichiCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration = lungeDuration,
		lockDuration = moveLockDuration,
		totalDistance = ichiCfg.LUNGE_DISTANCE,
		easingStyle = ichiCfg.LUNGE_EASING_STYLE,
		easingDirection = ichiCfg.LUNGE_EASING_DIRECTION,
		overrideDirectionXZ = faceDir,
		skipTargetStopper = false,
	}, now)

	combatActionEvent:FireServer("IchimonjiStart")
end

function stab.stopMove()
	if stab.vel and stab.vel.Parent then
		stab.vel:Destroy()
	end
	stab.vel = nil
	if stab.att and stab.att.Parent then
		stab.att:Destroy()
	end
	stab.att = nil
	stab.prevDist = 0
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		local v = rootPart.AssemblyLinearVelocity
		rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
end

function stab.stop()
	stab.stopMove()
	if not stab.active then
		return
	end
	stab.active = false
	stab.stoppedOnContact = false
	stab.endTime = 0
	stab.token += 1
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 and os.clock() >= localStunnedUntil and os.clock() >= localGuardStunnedUntil then
		humanoid.AutoRotate = true
		humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
	end
	if localBundle and localBundle.stabTrack and localBundle.stabTrack.IsPlaying then
		localBundle.stabTrack:Stop(CombatConfig.STAB_SKILL.FADE_TIME / FRAME_RATE)
	end
end

function stab.isReady(now: number): boolean
	local endServerTimeAttr = localPlayer:GetAttribute("StabSkillCooldownEndServerTime")
	if typeof(endServerTimeAttr) == "number" and endServerTimeAttr > 0 then
		if workspace:GetServerTimeNow() < endServerTimeAttr - 0.03 then
			return false
		end
	end
	return now >= stab.cooldownUntil
end

function stab.canExecute(now: number): (boolean, boolean, boolean, boolean)
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false, false, false, false
	end
	return evaluateLocalSkillActivation(now, stab.isReady(now), true)
end

function stab.execute(now: number)
	local ok, canCancelAttack, canCancelRecoil, canCancelDodge = stab.canExecute(now)
	local character = localPlayer.Character
	local stabCfg = CombatConfig.STAB_SKILL
	local moveLockDuration = CombatConfig.getStabMoveLockDuration()
	local camera = workspace.CurrentCamera
	local faceDir = Vector3.new(0, 0, -1)

	if not ok or not character then
		tryQueueLocalSkillCancel("Stab", now, stab.isReady(now))
		return
	end
	queuedSkillAction = nil
	if not localBundle or localBundle.character ~= character then
		loadLocalCharacterTracks(character)
	end

	if isLocalSprinting then
		stopLocalSprint(false, true)
	end
	if isLocalGuarding then
		setLocalGuardState(false, true)
	end
	clearStateForLocalSkillCancel(character, canCancelAttack, canCancelRecoil, canCancelDodge)
	stopLocalFlinchAnimation(2 / FRAME_RATE)

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		if camera then
			local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
			if camFlat.Magnitude > 1e-4 then
				faceDir = camFlat.Unit
			end
		else
			local rFlat = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
			if rFlat.Magnitude > 1e-4 then
				faceDir = rFlat.Unit
			end
		end
		faceDir = findSoftMagnetDirection(character, rootPart, faceDir)
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + faceDir)

		stab.stopMove()
		local att = Instance.new("Attachment")
		att.Name = "StabMoveAttachment"
		att.Parent = rootPart
		local lv = Instance.new("LinearVelocity")
		lv.Name = "StabMoveVelocity"
		lv.Attachment0 = att
		lv.RelativeTo = Enum.ActuatorRelativeTo.World
		lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
		lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
		lv.MaxForce = math.huge
		lv.PlaneVelocity = Vector2.zero
		lv.Parent = rootPart
		stab.att = att
		stab.vel = lv
	end

	stab.token += 1
	local myToken = stab.token
	stab.active = true
	stab.stoppedOnContact = false
	stab.startTime = now
	stab.endTime = now + moveLockDuration
	stab.dirXZ = faceDir
	stab.prevDist = 0
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0
	end
	isLocalKicking = false
	localComboStep = 0
	localComboResetAt = 0
	localKickComboResetAt = 0
	localSlashSkillCancelStartAt = 0
	localSlashSkillCancelUntil = 0
	localSkillCancelStartAt = 0
	localSkillCancelUntil = 0
	localParryWindowUntil = 0
	localJustGuardForceSlashUntil = 0
	localAttackStartTime = now
	localAttackEndTime = now + moveLockDuration
	localCanChainAt = now + moveLockDuration
	localFinishCooldownUntil = now + moveLockDuration + stabCfg.FINISH_COOLDOWN / FRAME_RATE
	stab.cooldownUntil = now + stabCfg.COOLDOWN / FRAME_RATE
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	queuedJumpSlash = false
	queuedLandingSlash3 = false

	if localBundle then
		if localBundle.activeAttackTrack and localBundle.activeAttackTrack.IsPlaying then
			localBundle.activeAttackTrack:Stop(stabCfg.FADE_TIME / FRAME_RATE)
		end
		if localBundle.stabTrack then
			localBundle.stabTrack:Play(stabCfg.FADE_TIME / FRAME_RATE, 1, 1)
			localBundle.stabTrack:AdjustSpeed(1)
			localBundle.activeAttackTrack = localBundle.stabTrack
		end
	end

	task.delay(2 / FRAME_RATE, function()
		if stab.token == myToken and stab.active and character.Parent then
			playCombatSound("SwordSwing", character, 0.15)
		end
	end)

	task.delay(moveLockDuration + 0.05, function()
		if stab.token == myToken and stab.active then
			stab.stop()
		end
	end)

	combatActionEvent:FireServer("StabStart")
end

function inputState.executeLocalStanceSwitch(targetMode: "melee" | "range", now: number, skipSwitchLock: boolean?)
	local currentMode = localPlayer:GetAttribute("CameraMode")
	if currentMode == targetMode then
		return
	end
	local camApi: any = (shared :: any).CameraController or (_G :: any).CameraController
	if camApi and typeof(camApi.SetMode) == "function" then
		if camApi.State then
			camApi.State.IsAiming = false
		end
		(camApi.SetMode :: (string) -> ())(targetMode)
	else
		localPlayer:SetAttribute("CameraMode", targetMode)
	end
	-- サーバー側へ即座に RangedModeStart / RangedModeEnd を同期（ダッシュ切替直後のダッシュ攻撃を確実に通す）
	syncLocalRangedModeState()
	if not skipSwitchLock then
		inputState.startStanceSwitchLock(now)
	end
end

function inputState.executePreInputAction(action: PreInputAction, now: number)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	if burn.active ~= nil or isLocalGrabbed then
		return
	end

	local kind = action.kind
	if kind == "Dodge" then
		if action.fromDoubleTap and isAnyMovementKeyDown() then
			inputState.activeDoubleTapSprintKey = action.doubleTapKey
		end
		executeLocalDodge(false, action.dodgeDirXZ, action.dodgeDirKey)
	elseif kind == "Attack" then
		if isGunShieldCameraMode() then
			isLeftMouseDown = inputState.isTouchLeftDown == true or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
			tryFireLocalShot(now)
		elseif isMeleeCameraMode() then
			handleLocalAttackInput()
		end
	elseif kind == "Skill" then
		if isMeleeCameraMode() then
			local skillName = action.skillName
			if skillName == "SlashSkill" then
				executeLocalSlashSkill(now)
			elseif skillName == "Tackle" then
				executeLocalTackle(now)
			elseif skillName == "BodySlam" then
				executeLocalBodySlam(now)
			elseif skillName == "Blow" then
				executeLocalBlow(now)
			elseif skillName == "Smite" then
				smiteApi.execute(now)
			elseif skillName == "Ichimonji" then
				ichimonji.execute(now)
			elseif skillName == "Stab" then
				stab.execute(now)
			end
		end
	elseif kind == "StanceSwitch" then
		if action.targetMode then
			inputState.executeLocalStanceSwitch(action.targetMode, now)
		end
	end
end

shared.CombatRequestStanceSwitch = function(targetMode: "melee" | "range")
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	local currentMode = localPlayer:GetAttribute("CameraMode")
	local isBlocked = (
		burn.active ~= nil
		or isLocalGrabbed
		or activeJumpSlash ~= nil
		or isLocalBodySlamming
		or isLocalBlowing
		or smiteState.active
		or ichimonji.active
		or stab.active
		or not canUseCombatInput()
	)
	local now = os.clock()
	local isPureDodging = (
		burn.active == nil
		and not isLocalGrabbed
		and activeJumpSlash == nil
		and not isLocalBodySlamming
		and not isLocalBlowing
		and not smiteState.active
		and not ichimonji.active
		and not stab.active
		and activeLunge ~= nil
		and activeLunge.isDodge == true
		and now >= localStunnedUntil
		and now >= localGuardStunnedUntil
	)
	if isPureDodging then
		inputState.pendingStanceSwitchMode = nil
		if currentMode == targetMode then
			return
		end
		-- ダッシュ中は移動を継続したまま構え移行ロック無しで即切替する
		inputState.executeLocalStanceSwitch(targetMode, now, true)
		return
	end
	if not isBlocked and inputState.getActiveLockEndTime(now, true) <= now then
		inputState.pendingStanceSwitchMode = nil
		if currentMode == targetMode then
			return
		end
		inputState.executeLocalStanceSwitch(targetMode, now)
		return
	end
	-- 全ての硬直中は他の先行入力（preInputBuffer）と分離した専用枠に保存（現在モードと同じ指定なら予約解除）
	if currentMode == targetMode then
		inputState.pendingStanceSwitchMode = nil
		return
	end
	inputState.pendingStanceSwitchMode = targetMode
end

inputState.isTouchLeftDown = false
inputState.isTouchRightDown = false
inputState.isTouchDodgeDown = false

function inputState.clearStaleActionAttributes(character: Model, clearDashing: boolean?, clearStunned: boolean?)
	if clearDashing then
		localPlayer:SetAttribute("IsDashing", false)
	end
	character:SetAttribute("IsSlashing", false)
	character:SetAttribute("IsJumpSlashing", false)
	character:SetAttribute("IsTackling", false)
	character:SetAttribute("IsTacklePostWalking", false)
	character:SetAttribute("IsDropKicking", false)
	character:SetAttribute("IsBodySlamming", false)
	character:SetAttribute("IsKicking", false)
	character:SetAttribute("IsParrying", false)
	if clearStunned then
		character:SetAttribute("IsStunned", false)
		character:SetAttribute("IsGuardStunned", false)
		character:SetAttribute("IsGrabbed", false)
	end
end

shared.CombatIsLocalActionActive = function(): boolean
	local now = os.clock()
	return (activeLunge ~= nil and activeLunge.isDodge)
		or activeTackle ~= nil
		or activeJumpSlash ~= nil
		or isLocalBodySlamming
		or isLocalBlowing
		or smiteState.active
		or ichimonji.active
		or stab.active
		or isLocalGrabbed
		or isLocalKicking
		or now < localAttackEndTime
		or now < localDodgeEndTime
		or now < localStunnedUntil
		or now < localGuardStunnedUntil
end

function inputState.handleMouseButton2Began()
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	if not isMeleeCameraMode() or burn.active ~= nil then
		return
	end
	isRightMouseDown = true
	queuedLandingDodge = false
	if isLocalSprinting then
		stopLocalSprint(true)
	end
	if queuedNextAttack == "Slash" then
		queuedNextAttack = nil
	end
	if knockdown.active and os.clock() < localStunnedUntil and (knockdown.phase == "Down" or knockdown.phase == "Getup") then
		knockdown.bufferAction("Guard", nil)
		return
	end
	if canUseCombatInput() and not activeLunge and not activeTackle and not isLocalBodySlamming and not isLocalBlowing and not smiteState.active and not ichimonji.active and not isLocalGrabbed and os.clock() >= localAttackEndTime and os.clock() >= localDodgeEndTime then
		setLocalGuardState(true)
	else
		combatActionEvent:FireServer("GuardStart")
	end
end

function inputState.handleMouseButton2Ended()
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

function inputState.handleDodgeInputBegan()
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	if isSniperCameraMode() then
		return
	end
	local now = os.clock()
	-- 吹っ飛び／浮かし・ダウン中のドッジ入力：空中は着地瞬間受け身判定、着地直後 4F も受け身判定、以降は残り10F以内のみ先行入力
	if knockdown.active and now < localStunnedUntil then
		local kdCfg = CombatConfig.KNOCKDOWN_SETTINGS
		if knockdown.phase == "Airborne" then
			knockdown.lastUkemiPressAt = now
		elseif
			knockdown.phase == "Down"
			and knockdown.canUkemi
			and knockdown.landedAt > 0
			and (now - knockdown.landedAt) <= (kdCfg.UKEMI_POST_LAND_WINDOW / FRAME_RATE)
		then
			if not knockdown.tryUkemiDodge(now) then
				local dodgeEntry: PreInputAction = { kind = "Dodge", queuedAt = now }
				local character = localPlayer.Character
				if character then
					local dirXZ, dirKey = computeDodgeDirectionAndKey(character)
					dodgeEntry.dodgeDirXZ = dirXZ
					dodgeEntry.dodgeDirKey = dirKey
				end
				inputState.tryBufferPreInput(dodgeEntry, now, true)
			end
		else
			local dodgeEntry: PreInputAction = { kind = "Dodge", queuedAt = now }
			local character = localPlayer.Character
			if character then
				local dirXZ, dirKey = computeDodgeDirectionAndKey(character)
				dodgeEntry.dodgeDirXZ = dirXZ
				dodgeEntry.dodgeDirKey = dirKey
			end
			inputState.tryBufferPreInput(dodgeEntry, now, true)
		end
		return
	end
	if activeTackle ~= nil or isLocalBodySlamming or isLocalBlowing or smiteState.active or ichimonji.active or stab.active or burn.active ~= nil or isLocalGrabbed then
		local dodgeEntry: PreInputAction = { kind = "Dodge", queuedAt = now }
		local character = localPlayer.Character
		if character then
			local dirXZ, dirKey = computeDodgeDirectionAndKey(character)
			dodgeEntry.dodgeDirXZ = dirXZ
			dodgeEntry.dodgeDirKey = dirKey
		end
		inputState.tryBufferPreInput(dodgeEntry, now, true)
		return
	end
	if canUseCombatInput() or canCancelSlashIntoDodge(now) or now < inputState.stanceSwitchUntil then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if character and humanoid and rootPart and rootPart:IsA("BasePart") and isCharacterAirborne(humanoid) then
			-- ジャンプ上昇中はダッシュを受け付けない。降下中は着地後にダッシュするよう予約する
			if activeJumpSlash or queuedJumpSlash or isLocalSprinting then
				return
			end
			if rootPart.AssemblyLinearVelocity.Y > 0 then
				return
			end
			queuedLandingDodge = true
			queuedLandingSlash3 = false
			return
		end
		executeLocalDodge()
	else
		local dodgeEntry: PreInputAction = { kind = "Dodge", queuedAt = now }
		local character = localPlayer.Character
		if character then
			local dirXZ, dirKey = computeDodgeDirectionAndKey(character)
			dodgeEntry.dodgeDirXZ = dirXZ
			dodgeEntry.dodgeDirKey = dirKey
		end
		inputState.tryBufferPreInput(dodgeEntry, now, true)
	end
end

function inputState.handleDodgeInputEnded()
	if isLocalSprinting and not isDodgeOrDoubleTapKeyDown() then
		stopLocalSprint(true)
	end
end

function inputState.handleSkillInputBegan(slotAttr: "EquippedSkillE" | "EquippedSkillR")
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	if UserInputService:GetFocusedTextBox() or burn.active ~= nil then
		return
	end
	if isMeleeCameraMode() then
		local equippedSkill = localPlayer:GetAttribute(slotAttr)
		local now = os.clock()
		if typeof(equippedSkill) ~= "string" then
			return
		end
		if knockdown.active and now < localStunnedUntil then
			inputState.tryBufferPreInput({
				kind = "Skill",
				skillName = equippedSkill,
				queuedAt = now,
			}, now, true)
			return
		end
		if now < inputState.stanceSwitchUntil then
			inputState.clearStanceSwitchLock(true)
		end
		if equippedSkill == "SlashSkill" then
			executeLocalSlashSkill(now)
		elseif equippedSkill == "Tackle" then
			executeLocalTackle(now)
		elseif equippedSkill == "BodySlam" then
			executeLocalBodySlam(now)
		elseif equippedSkill == "Blow" then
			executeLocalBlow(now)
		elseif equippedSkill == "Smite" then
			smiteApi.execute(now)
		elseif equippedSkill == "Ichimonji" then
			ichimonji.execute(now)
		elseif equippedSkill == "Stab" then
			stab.execute(now)
		end
		-- 即時発動も既存キャンセル予約もされず硬直中なら、-10F 以内の先行入力として登録する
		if inputState.getActiveLockEndTime(now, true) > now and queuedSkillAction == nil then
			inputState.tryBufferPreInput({
				kind = "Skill",
				skillName = equippedSkill,
				queuedAt = now,
			}, now, true)
		end
	end
end

function inputState.handleMouseButton1Began()
	local now = os.clock()
	if burn.active ~= nil or isLocalGrabbed then
		return
	end
	if isLocalBodySlamming or isLocalBlowing or smiteState.active or ichimonji.active or stab.active then
		inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
		return
	end
	-- 構え移行隙中（12F）は攻撃不可（残り10F以内なら先行入力へ登録）
	if now < inputState.stanceSwitchUntil then
		inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
		return
	end
	-- ダウン中・起き上がり無敵中の左クリック：残り10F以内のみ先行入力として登録
	if knockdown.active and now < localStunnedUntil then
		inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
		return
	end
	-- タックル走行中に左クリックするとドロップキックへ派生（後隙歩き中は先行入力チェックへ）
	if activeTackle then
		if activeTackle.phase == "Running" and isMeleeCameraMode() then
			executeLocalDropKick(now)
		else
			inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
		end
		return
	end
	if isGunShieldCameraMode() then
		if localPlayer:GetAttribute("IsLoggedIn") == true and not GuiService.MenuIsOpen then
			isLeftMouseDown = true
			if activeLunge and activeLunge.isDodge then
				inputState.executeLocalRangedDashShot(now)
			elseif inputState.getActiveLockEndTime(now) > now then
				inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
			else
				tryFireLocalShot(now)
			end
		end
		return
	end
	if isMeleeCameraMode() and canExecuteLocalParry(now) then
		executeLocalParry(now)
		return
	end

	if not canUseCombatInput() then
		if localPlayer:GetAttribute("IsLoggedIn") == true and not GuiService.MenuIsOpen and burn.active == nil and not isLocalGrabbed then
			inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
		end
		return
	end

	if not isMeleeCameraMode() or burn.active ~= nil then
		return
	end
	if now < inputState.stanceSwitchUntil then
		inputState.tryBufferPreInput({ kind = "Attack", queuedAt = now }, now)
		return
	end
	-- ドッジ（ダッシュ）中に攻撃ボタンを押すと方向別のダッシュ攻撃へ即座に派生する
	if activeLunge and activeLunge.isDodge then
		executeLocalDashAttack(activeLunge.dodgeDirKey or "Forward", now)
		return
	end
	if now < localDodgeEndTime then
		return
	end
	if activeJumpSlash then
		return
	end
	-- 飛び回し蹴り等の怯み誘発技の後硬直中にブレイクショット条件を満たしている場合は、空中分岐より優先して即キャンセル発動する
	if
		localBreakShotCancelStartAt > 0
		and now >= localBreakShotCancelStartAt
		and now <= localBreakShotCancelUntil
		and findBreakShotTarget() ~= nil
	then
		handleLocalAttackInput()
		return
	end
	-- ジャンプ中（空中）の左クリック分岐：
	-- ・上昇中：通常ジャンプ軌道のまま頂点から「ジャンプ斬り」を発動予約
	-- ・下降中：着地直後に 3 連斬りの 3 発目（回転水平斬り）を発動予約
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if character and humanoid and rootPart and rootPart:IsA("BasePart") and isCharacterAirborne(humanoid) then
		if now < localFinishCooldownUntil then
			return
		end
		if isLocalSprinting then
			stopLocalSprint(true)
		end
		local vy = rootPart.AssemblyLinearVelocity.Y
		if vy > 0 then
			queuedJumpSlash = true
			queuedLandingSlash3 = false
			queuedLandingDodge = false
		else
			if not queuedJumpSlash then
				queuedLandingSlash3 = true
				queuedLandingDodge = false
			end
		end
		return
	end
	if isLocalSprinting then
		stopLocalSprint(true)
	end
	handleLocalAttackInput()
end

function inputState.handleMouseButton1Ended()
	isLeftMouseDown = false
end

function inputState.handleJumpInput(triggerNormalJump: boolean)
	local boostCfg = CombatConfig.JUMP_BOOST_SETTINGS
	local now = os.clock()
	local character: Model?
	local humanoid: Humanoid?
	local rootPart: Instance?
	local heightMult: number

	if not boostCfg.ENABLED then
		if triggerNormalJump then
			local ch = localPlayer.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				hum.Jump = true
			end
		end
		return
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen then
		return
	end
	if activeTackle ~= nil or isLocalBodySlamming or isLocalGrabbed or activeJumpSlash ~= nil then
		return
	end
	if now < inputState.stanceSwitchUntil then
		return
	end
	if now < localStunnedUntil or now < localGuardStunnedUntil then
		return
	end

	character = localPlayer.Character
	humanoid = character and character:FindFirstChildOfClass("Humanoid")
	rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") or rootPart.Anchored then
		return
	end
	if isCharacterAirborne(humanoid) then
		return
	end

	heightMult = math.max(0.5, boostCfg.HEIGHT_MULTIPLIER)

	-- 1. ダッシュ（ドッジ）中のジャンプ：ドッジ滑走をキャンセルしてダッシュ方向へロングジャンプ（残り無敵 30F は維持）
	if activeLunge and activeLunge.isDodge then
		local dodgeDir = activeLunge.directionXZ
		stopActiveLunge(false)
		localDodgeEndTime = 0
		queuedLandingDodge = false

		if localBundle and localBundle.character == character then
			local fadeSec = CombatConfig.DODGE_SETTINGS.ANIMATION_FADE_TIME / FRAME_RATE
			for _, oldTrack in localBundle.dodgeTracks do
				if oldTrack.IsPlaying then
					oldTrack:Stop(fadeSec)
				end
			end
		end

		if humanoid.JumpPower <= 0 then
			humanoid.JumpPower = localBaseJumpPower * math.sqrt(heightMult)
		elseif math.abs(heightMult - 1.0) > 1e-4 then
			humanoid.JumpPower = localBaseJumpPower * math.sqrt(heightMult)
		end
		if humanoid.JumpHeight <= 0 then
			humanoid.JumpHeight = localBaseJumpHeight * heightMult
		elseif math.abs(heightMult - 1.0) > 1e-4 then
			humanoid.JumpHeight = localBaseJumpHeight * heightMult
		end

		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		inputState.clearStaleActionAttributes(character, true, false)
		combatActionEvent:FireServer("DodgeJump")
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		startLocalJumpBoost(character, humanoid, rootPart, dodgeDir, boostCfg.DODGE_HORIZONTAL_SPEED, now)
		return
	end

	-- 2. スプリント中のジャンプ：進行方向へ水平ブーストを付与し、空中で Shift を離しても慣性を維持して遠くへ跳ぶ
	if isLocalSprinting and activeLunge == nil and canUseCombatInput() then
		local moveDir = humanoid.MoveDirection
		local launchDir = Vector3.new(moveDir.X, 0, moveDir.Z)
		if launchDir.Magnitude <= 0.05 then
			local look = rootPart.CFrame.LookVector
			launchDir = Vector3.new(look.X, 0, look.Z)
		end
		startLocalJumpBoost(character, humanoid, rootPart, launchDir, boostCfg.SPRINT_HORIZONTAL_SPEED, now)
	end

	if canUseCombatInput() then
		inputState.clearStaleActionAttributes(character, false, false)
	end

	if triggerNormalJump then
		humanoid.Jump = true
	end
end

shared.CombatTouchActions = {
	ActionBegan = function()
		inputState.isTouchLeftDown = true
		inputState.handleMouseButton1Began()
	end,
	ActionEnded = function()
		inputState.isTouchLeftDown = false
		inputState.handleMouseButton1Ended()
	end,
	AssistBegan = function()
		inputState.isTouchRightDown = true
		local camCtrl = (shared :: any).CameraController
		if typeof(camCtrl) == "table" and typeof(camCtrl.SetTouchAiming) == "function" then
			(camCtrl.SetTouchAiming :: (boolean) -> ())(true)
		end
		inputState.handleMouseButton2Began()
	end,
	AssistEnded = function()
		inputState.isTouchRightDown = false
		local camCtrl = (shared :: any).CameraController
		if typeof(camCtrl) == "table" and typeof(camCtrl.SetTouchAiming) == "function" then
			(camCtrl.SetTouchAiming :: (boolean) -> ())(false)
		end
		inputState.handleMouseButton2Ended()
	end,
	SkillPress = function(slot: "E" | "R")
		local slotAttr: "EquippedSkillE" | "EquippedSkillR" = if slot == "E" then "EquippedSkillE" else "EquippedSkillR"
		inputState.handleSkillInputBegan(slotAttr)
	end,
	DodgeBegan = function()
		inputState.isTouchDodgeDown = true
		inputState.handleDodgeInputBegan()
	end,
	DodgeEnded = function()
		inputState.isTouchDodgeDown = false
		inputState.handleDodgeInputEnded()
	end,
	JumpPress = function()
		inputState.handleJumpInput(true)
	end,
}

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end

	-- 右クリック長押し状態は被弾硬直中でもサーバーへ伝えておき、硬直解除フレームで遅延なくガード復帰できるようにする
	-- ※ 射撃 (range) / 狙撃 (sniper) カメラモード時は CameraController 側の狙撃ズーム専用とし、盾ガード・蹴りは無効化する
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		inputState.handleMouseButton2Began()
		return
	end

	if isDodgeKeyCode(input.KeyCode) then
		inputState.handleDodgeInputBegan()
		return
	end

	-- WASD 20F以内の「離す→押す」でダッシュ＆押し続けでスプリント移行
	if inputState.isMovementKeyCode(input.KeyCode) then
		if localPlayer:GetAttribute("IsLoggedIn") ~= true or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then
			return
		end
		if isSniperCameraMode() then
			return
		end
		local now = os.clock()
		local lastReleased = inputState.wasdLastReleasedAt[input.KeyCode]
		local doubleTapWindowSec = CombatConfig.INPUT_SETTINGS.WASD_DOUBLE_TAP_WINDOW_FRAMES / FRAME_RATE
		if lastReleased and (now - lastReleased) <= doubleTapWindowSec then
			inputState.wasdLastReleasedAt[input.KeyCode] = nil
			local function makeDoubleTapEntry(): PreInputAction
				local entry: PreInputAction = {
					kind = "Dodge",
					fromDoubleTap = true,
					doubleTapKey = input.KeyCode,
					queuedAt = now,
				}
				local character = localPlayer.Character
				if character then
					local dirXZ, dirKey = computeDodgeDirectionAndKey(character)
					entry.dodgeDirXZ = dirXZ
					entry.dodgeDirKey = dirKey
				end
				return entry
			end

			if knockdown.active and now < localStunnedUntil then
				inputState.tryBufferPreInput(makeDoubleTapEntry(), now, true)
				return
			end
			if activeTackle ~= nil or isLocalBodySlamming or isLocalBlowing or smiteState.active or ichimonji.active or stab.active or burn.active ~= nil or isLocalGrabbed then
				inputState.tryBufferPreInput(makeDoubleTapEntry(), now, true)
				return
			end
			if canUseCombatInput() or canCancelSlashIntoDodge(now) or now < inputState.stanceSwitchUntil then
				local character = localPlayer.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local rootPart = character and character:FindFirstChild("HumanoidRootPart")
				if character and humanoid and rootPart and rootPart:IsA("BasePart") and isCharacterAirborne(humanoid) then
					if activeJumpSlash or queuedJumpSlash or isLocalSprinting then
						return
					end
					if rootPart.AssemblyLinearVelocity.Y > 0 then
						return
					end
					inputState.activeDoubleTapSprintKey = input.KeyCode
					queuedLandingDodge = true
					queuedLandingSlash3 = false
					return
				end
				inputState.activeDoubleTapSprintKey = input.KeyCode
				executeLocalDodge()
			else
				inputState.tryBufferPreInput(makeDoubleTapEntry(), now, true)
			end
		end
		return
	end

	if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.R then
		local slotAttr: "EquippedSkillE" | "EquippedSkillR" = if input.KeyCode == Enum.KeyCode.E then "EquippedSkillE" else "EquippedSkillR"
		inputState.handleSkillInputBegan(slotAttr)
		return
	end

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		inputState.handleMouseButton1Began()
		return
	end
end)

UserInputService.JumpRequest:Connect(function()
	inputState.handleJumpInput(false)
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if isDodgeKeyCode(input.KeyCode) then
		inputState.handleDodgeInputEnded()
	elseif inputState.isMovementKeyCode(input.KeyCode) then
		inputState.wasdLastReleasedAt[input.KeyCode] = os.clock()
		if inputState.activeDoubleTapSprintKey ~= nil and not isAnyMovementKeyDown() then
			inputState.activeDoubleTapSprintKey = nil
			if isLocalSprinting and not isDodgeKeyDown() then
				stopLocalSprint(true)
			end
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		inputState.handleMouseButton1Ended()
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		inputState.handleMouseButton2Ended()
	end
end)

localPlayer:GetAttributeChangedSignal("CameraMode"):Connect(function()
	local now = os.clock()
	if isSniperCameraMode() and isLocalSprinting then
		stopLocalSprint(false)
	end
	if not isMeleeCameraMode() then
		local wasDown = isRightMouseDown
		isRightMouseDown = false
		queuedNextAttack = nil
		queuedBreakShotTarget = nil
		if activeTackle then
			stopLocalTackle(true)
			localFinishCooldownUntil = 0
		end
		if isLocalGuarding then
			setLocalGuardState(false)
		elseif wasDown then
			combatActionEvent:FireServer("GuardEnd")
		end
		if canPlayLocalGunShieldStance(now) then
			setLocalGunShieldStance(true)
		end
	else
		isLeftMouseDown = false
		inputState.rangedDashToken += 1
		queuedSkillAction = nil
		if isLocalGunShieldStance then
			setLocalGunShieldStance(false)
		end
	end
	syncLocalRangedModeState()
	syncLocalSniperAimState()
end)

GuiService.MenuOpened:Connect(function()
	isLeftMouseDown = false
	isRightMouseDown = false
	inputState.isTouchLeftDown = false
	inputState.isTouchRightDown = false
	inputState.isTouchDodgeDown = false
	inputState.rangedDashToken += 1
	queuedSkillAction = nil
	queuedNextAttack = nil
	queuedBreakShotTarget = nil
	stopLocalTackle(true)
	cancelLocalJumpSlash(true)
	stopLocalSprint(false)
	setLocalGuardState(false)
	if isLocalGunShieldStance then
		setLocalGunShieldStance(false)
	end
	syncLocalSniperAimState()
end)

combatActionEvent.OnClientEvent:Connect(function(action: unknown, arg1: unknown, arg2: unknown, arg3: unknown, arg4: unknown, arg5: unknown, arg6: unknown, arg7: unknown)
	if action == "Slash" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		local step = if typeof(arg2) == "number" then arg2 else 1
		local stepCfg = CombatConfig.getAttackConfig(step)
		activeTrails[character] = {
			character = character,
			step = step,
			startTime = os.clock(),
		}
		scheduleSwordSwingSound(character, stepCfg.HIT_KEY, (step - 1) * 0.05)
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
			duration = breakCfg.DURATION / FRAME_RATE,
			startRatio = breakCfg.TRAIL_START_RATIO,
			endRatio = breakCfg.TRAIL_END_RATIO,
		}
		scheduleSwordSwingSound(character, breakCfg.HIT_KEY, -0.08)
	elseif action == "DashAttack" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		local dirKey = if typeof(arg2) == "string" then arg2 else "Forward"
		local dashCfg = CombatConfig.getDashAttackConfig(dirKey)
		activeTrails[character] = {
			character = character,
			step = 3,
			startTime = os.clock(),
			duration = dashCfg.DURATION / FRAME_RATE,
			startRatio = dashCfg.TRAIL_START_RATIO,
			endRatio = dashCfg.TRAIL_END_RATIO,
		}
		scheduleSwordSwingSound(character, dashCfg.HIT_KEY, 0.04)
	elseif action == "AutoBackFollowup" then
		local targetModel = if typeof(arg1) == "Instance" and arg1:IsA("Model") then arg1 else nil
		local lungeDist = if typeof(arg2) == "number" then arg2 else nil
		executeLocalBackFollowup(targetModel, lungeDist)
	elseif action == "BackFollowup" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		local followupCfg = CombatConfig.BACK_FOLLOWUP
		activeTrails[character] = {
			character = character,
			step = 3,
			startTime = os.clock(),
			duration = CombatConfig.getBackFollowupDuration(),
			startRatio = followupCfg.TRAIL_START_RATIO,
			endRatio = followupCfg.TRAIL_END_RATIO,
		}
		scheduleSwordSwingSound(character, followupCfg.HIT_KEY, 0.10, followupCfg.PLAYBACK_SPEED)
	elseif action == "SlashSkill" then
		-- 他プレイヤーのスラッシュスキル演出（通常14F／キャンセル20F の突進開始に合わせて風切り音＋剣閃トレイル）
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		local isCancel = (arg2 == true)
		local timing = CombatConfig.getSlashSkillTiming(isCancel)
		activeTrails[character] = {
			character = character,
			step = 3,
			startTime = os.clock(),
			duration = CombatConfig.getSlashSkillMoveLockDuration(isCancel),
			startRatio = timing.trailStartRatio,
			endRatio = timing.trailEndRatio,
		}
		task.delay(math.max(0, timing.windupFrames - 8) / FRAME_RATE, function()
			if character.Parent then
				playCombatSound("SwordSwing", character, -0.06)
			end
		end)
	elseif action == "TackleStart" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			playCombatSound("SwordSwing", arg1.Character, -0.18)
		end
	elseif action == "DropKick" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			playCombatSound("SwordSwing", arg1.Character, 0.14)
		end
	elseif action == "NpcTackle" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			playCombatSound("SwordSwing", arg1, -0.18)
		end
	elseif action == "NpcDropKick" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			playCombatSound("SwordSwing", arg1, 0.14)
		end
	elseif action == "BodySlamGrabStart" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			playCombatSound("SwordSwing", arg1.Character, -0.22)
		end
	elseif action == "BlowStart" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			local targetChar = arg1.Character
			local blowHitCfg = CombatConfig.getHitboxConfig(CombatConfig.BLOW_SKILL.HIT_KEY)
			task.delay(math.max(0, blowHitCfg.ACTIVE_START - 8) / FRAME_RATE, function()
				if targetChar and targetChar.Parent then
					playCombatSound("SwordSwing", targetChar, -0.14)
				end
			end)
		end
	elseif action == "NpcBlow" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local npcModel = arg1
			local blowHitCfg = CombatConfig.getHitboxConfig(CombatConfig.BLOW_SKILL.HIT_KEY)
			task.delay(math.max(0, blowHitCfg.ACTIVE_START - 8) / FRAME_RATE, function()
				if npcModel.Parent then
					playCombatSound("SwordSwing", npcModel, -0.14)
				end
			end)
		end
	elseif action == "SmiteStart" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			local targetChar = arg1.Character
			task.delay(CombatConfig.SMITE_SKILL.TAKEOFF_FRAME / FRAME_RATE, function()
				if targetChar and targetChar.Parent then
					playCombatSound("SwordSwing", targetChar, 0.08)
				end
			end)
		end
	elseif action == "NpcSmite" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local npcModel = arg1
			task.delay(CombatConfig.SMITE_SKILL.TAKEOFF_FRAME / FRAME_RATE, function()
				if npcModel.Parent then
					playCombatSound("SwordSwing", npcModel, 0.08)
				end
			end)
		end
	elseif action == "SmiteImpact" then
		local attackerModel = if typeof(arg1) == "Instance" and arg1:IsA("Model") then arg1 else nil
		local impactCenter = if typeof(arg2) == "Vector3" then arg2 else nil
		local radius = if typeof(arg3) == "number" then arg3 else CombatConfig.SMITE_SKILL.IMPACT_RADIUS
		if impactCenter then
			smiteApi.spawnShockwaveVfx(impactCenter, radius)
		end
		if attackerModel then
			playCombatSound("CounterHit", attackerModel, -0.06)
			playCombatSound("SwordHit", attackerModel, -0.30)
		end
	elseif action == "IchimonjiStart" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			local targetChar = arg1.Character
			local ichiHitCfg = CombatConfig.getHitboxConfig(CombatConfig.ICHIMONJI_SKILL.HIT_KEY)
			ichimonji.scheduleFlame(targetChar, false, nil)
			task.delay(math.max(0, ichiHitCfg.ACTIVE_START - 8) / FRAME_RATE, function()
				if targetChar and targetChar.Parent and targetChar:GetAttribute("IsStunned") ~= true then
					playCombatSound("SwordSwing", targetChar, -0.10)
				end
			end)
		end
	elseif action == "NpcStab" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local npcModel = arg1
			task.delay(2 / FRAME_RATE, function()
				if npcModel.Parent and npcModel:GetAttribute("IsStunned") ~= true then
					playCombatSound("SwordSwing", npcModel, 0.15)
				end
			end)
		end
	elseif action == "NpcIchimonji" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local npcModel = arg1
			local ichiHitCfg = CombatConfig.getHitboxConfig(CombatConfig.ICHIMONJI_SKILL.HIT_KEY)
			ichimonji.scheduleFlame(npcModel, false, nil)
			task.delay(math.max(0, ichiHitCfg.ACTIVE_START - 8) / FRAME_RATE, function()
				if npcModel.Parent and npcModel:GetAttribute("IsStunned") ~= true then
					playCombatSound("SwordSwing", npcModel, -0.10)
				end
			end)
		end
	elseif action == "BurnStart" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local targetModel = arg1
			local dur = if typeof(arg2) == "number" then arg2 else CombatConfig.getBurnDuration()
			burn.startBodyFlame(targetModel, dur)
			if targetModel == localPlayer.Character then
				burn.startLocal(dur)
			end
			playCombatSound("SwordSwing", targetModel, -0.25)
		end
	elseif action == "BurnEnd" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local targetModel = arg1
			burn.stopBodyFlame(targetModel)
			if targetModel == localPlayer.Character then
				burn.stopLocal(true)
			end
		end
	elseif action == "BodySlamThrowStart" then
		local throwDuration = if typeof(arg2) == "number" then arg2 else CombatConfig.getBodySlamThrowDuration()
		local arcPayload = if typeof(arg3) == "table" then arg3 :: { [string]: any } else nil
		local now = os.clock()
		local slamCfg = CombatConfig.BODY_SLAM_SKILL
		local character = localPlayer.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if character and isLocalBodySlamming then
			localBodySlamEndTime = now + throwDuration
			localAttackEndTime = now + throwDuration
			localCanChainAt = now + throwDuration
			localFinishCooldownUntil = now + throwDuration + slamCfg.FINISH_COOLDOWN / FRAME_RATE
			if
				arcPayload
				and rootPart
				and rootPart:IsA("BasePart")
				and typeof(arcPayload.startPos) == "Vector3"
				and typeof(arcPayload.endPos) == "Vector3"
				and typeof(arcPayload.fwdUnit) == "Vector3"
			then
				finishLocalBodySlamArc(false)
				activeBodySlamArc = {
					character = character,
					rootPart = rootPart,
					startTime = now,
					startPos = arcPayload.startPos,
					endPos = arcPayload.endPos,
					fwdUnit = arcPayload.fwdUnit,
					jumpStartDelay = if typeof(arcPayload.jumpStartDelay) == "number"
						then arcPayload.jumpStartDelay
						else CombatConfig.getBodySlamJumpStartDelay(),
					jumpEndDelay = if typeof(arcPayload.jumpEndDelay) == "number"
						then arcPayload.jumpEndDelay
						else CombatConfig.getBodySlamImpactDelay(),
					peakHeight = if typeof(arcPayload.peakHeight) == "number"
						then arcPayload.peakHeight
						else slamCfg.JUMP_PEAK_HEIGHT,
					anchoredActive = false,
					prevAnchored = rootPart.Anchored,
				}
			end
			if localBundle and localBundle.character == character then
				if localBundle.bodySlamGrabTrack and localBundle.bodySlamGrabTrack.IsPlaying then
					localBundle.bodySlamGrabTrack:Stop(2 / FRAME_RATE)
				end
				if localBundle.bodySlamThrowTrack then
					localBundle.bodySlamThrowTrack:Play(2 / FRAME_RATE, 1, 1)
					localBundle.bodySlamThrowTrack:AdjustSpeed(1)
					localBundle.activeAttackTrack = localBundle.bodySlamThrowTrack
				end
			end
			playCombatSound("SwordSwing", character, -0.32)
		end
	elseif action == "BodySlamThrowOther" then
		if typeof(arg1) == "Instance" and arg1:IsA("Player") and arg1.Character then
			playCombatSound("SwordSwing", arg1.Character, -0.32)
		end
	elseif action == "BodySlamGrabbed" then
		local targetCF = if typeof(arg1) == "CFrame" then arg1 else nil
		local totalDuration = if typeof(arg2) == "number" then arg2 else (CombatConfig.BODY_SLAM_SKILL.VICTIM_TOTAL_DURATION / FRAME_RATE)
		local arcPayload = if typeof(arg3) == "table" then arg3 :: { [string]: any } else nil
		local now = os.clock()
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		stopActiveLunge(false)
		stopActiveJumpBoost(false)
		stopLocalTackle(false)
		stopLocalBodySlam(false)
		stopLocalBlow()
		smiteApi.stop(false)
		ichimonji.stop()
	stab.stop()
		cancelLocalJumpSlash(true)
		stopLocalSprint(false, true)
		queuedLandingDodge = false
		if isLocalGuarding then
			setLocalGuardState(false, true)
		end
		isLocalGrabbed = true
		localGrabbedEndTime = now + totalDuration
		localStunnedUntil = math.max(localStunnedUntil, now + totalDuration)
		knockdown.clear(false)
		do
			local slamImpactDelay = CombatConfig.getBodySlamImpactDelay()
			local slamKdToken = knockdown.token
			task.delay(slamImpactDelay, function()
				if knockdown.token == slamKdToken and os.clock() < localStunnedUntil then
					knockdown.active = true
					knockdown.canUkemi = false
					knockdown.phase = "Down"
					knockdown.landedAt = os.clock()
				end
			end)
		end
		if humanoid then
			grabbedPrevAutoRotate = humanoid.AutoRotate
			grabbedPrevJumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
			humanoid.AutoRotate = false
			humanoid.WalkSpeed = 0
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end
		if targetCF and rootPart and rootPart:IsA("BasePart") then
			rootPart.AssemblyLinearVelocity = Vector3.zero
			rootPart.CFrame = targetCF
		end
		if
			arcPayload
			and character
			and rootPart
			and rootPart:IsA("BasePart")
			and typeof(arcPayload.startPos) == "Vector3"
			and typeof(arcPayload.endPos) == "Vector3"
			and typeof(arcPayload.fwdUnit) == "Vector3"
		then
			finishLocalGrabbedArc(false)
			activeGrabbedArc = {
				character = character,
				rootPart = rootPart,
				startTime = now,
				startPos = arcPayload.startPos,
				endPos = arcPayload.endPos,
				fwdUnit = arcPayload.fwdUnit,
				jumpStartDelay = if typeof(arcPayload.jumpStartDelay) == "number"
					then arcPayload.jumpStartDelay
					else CombatConfig.getBodySlamJumpStartDelay(),
				jumpEndDelay = if typeof(arcPayload.jumpEndDelay) == "number"
					then arcPayload.jumpEndDelay
					else CombatConfig.getBodySlamImpactDelay(),
				peakHeight = if typeof(arcPayload.peakHeight) == "number"
					then arcPayload.peakHeight
					else CombatConfig.BODY_SLAM_SKILL.JUMP_PEAK_HEIGHT,
				anchoredActive = false,
				prevAnchored = rootPart.Anchored,
			}
		end
		if character then
			if not localBundle or localBundle.character ~= character then
				loadLocalCharacterTracks(character)
			end
			if localBundle and localBundle.bodySlamVictimTrack then
				localBundle.bodySlamVictimTrack:Play(CombatConfig.BODY_SLAM_SKILL.FADE_TIME / FRAME_RATE, 1, 1)
				localBundle.bodySlamVictimTrack:AdjustSpeed(1)
			end
		end
	elseif action == "BodySlamReleased" then
		finishLocalGrabbedArc(false)
		if isLocalGrabbed then
			isLocalGrabbed = false
			localGrabbedEndTime = 0
			local character = localPlayer.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if localBundle and localBundle.bodySlamVictimTrack and localBundle.bodySlamVictimTrack.IsPlaying then
				localBundle.bodySlamVictimTrack:Stop(4 / FRAME_RATE)
			end
			if humanoid and humanoid.Parent then
				humanoid.AutoRotate = grabbedPrevAutoRotate
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, grabbedPrevJumpEnabled)
				if humanoid.Health > 0 and os.clock() >= localStunnedUntil then
					humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
				end
			end
		end
	elseif action == "BodySlamCancelled" then
		stopLocalBodySlam(true)
	elseif action == "BodySlamImpact" then
		local attackerModel = if typeof(arg1) == "Instance" and arg1:IsA("Model") then arg1 else nil
		local slamCenter = if typeof(arg2) == "Vector3" then arg2 else nil
		local radius = if typeof(arg3) == "number" then arg3 else CombatConfig.BODY_SLAM_SKILL.SHOCKWAVE_RADIUS
		if slamCenter then
			spawnBodySlamShockwaveVfx(slamCenter, radius)
		end
		if attackerModel then
			playCombatSound("SwordHit", attackerModel, -0.38)
		end
	elseif action == "SkillCancelWindow" then
		local windowDuration = if typeof(arg1) == "number" then arg1 else 0
		local startDelay = if typeof(arg2) == "number" then math.max(0, arg2) else 0
		if windowDuration > 0 then
			local startAt = os.clock() + startDelay
			localSkillCancelStartAt = startAt
			localSkillCancelUntil = math.max(localSkillCancelUntil, startAt + windowDuration)
		end
	elseif action == "StopSkillLunge" then
		-- サーバー側でスラッシュのヒット／ガードが成立した瞬間、前進を即時停止（すり抜け防止の二重ガード）
		if activeLunge and activeLunge.isSkillLunge then
			activeLunge.stoppedOnContact = true
			activeLunge.linearVelocity.PlaneVelocity = Vector2.zero
		end
		if stab.active then
			stab.stoppedOnContact = true
			stab.stopMove()
		end
	elseif action == "Parry" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		playCombatSound("SwordSwing", character, 0.25)
	elseif action == "JumpSlashStart" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		playCombatSound("SwordSwing", character, 0.06)
	elseif action == "JumpSlashLand" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local character = arg1.Character
		if not character then
			return
		end
		activeTrails[character] = {
			character = character,
			step = 3,
			startTime = os.clock(),
			duration = CombatConfig.getJumpSlashLandRecoveryDuration(),
			startRatio = 0,
			endRatio = 0.45,
		}
	elseif action == "NpcSlash" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		local step = if typeof(arg2) == "number" then arg2 else 1
		local stepCfg = CombatConfig.getAttackConfig(step)
		activeTrails[arg1] = {
			character = arg1,
			step = step,
			startTime = os.clock(),
		}
		scheduleSwordSwingSound(arg1, stepCfg.HIT_KEY, (step - 1) * 0.05)
	elseif action == "NpcDashAttack" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		local dirKey = if typeof(arg2) == "string" then arg2 else "Forward"
		local dashCfg = CombatConfig.getDashAttackConfig(dirKey)
		activeTrails[arg1] = {
			character = arg1,
			step = 3,
			startTime = os.clock(),
			duration = dashCfg.DURATION / FRAME_RATE,
			startRatio = dashCfg.TRAIL_START_RATIO,
			endRatio = dashCfg.TRAIL_END_RATIO,
		}
		scheduleSwordSwingSound(arg1, dashCfg.HIT_KEY, 0.04)
	elseif action == "NpcBreakShot" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		local breakCfg = CombatConfig.BREAK_SHOT
		activeTrails[arg1] = {
			character = arg1,
			step = 3,
			startTime = os.clock(),
			duration = breakCfg.DURATION / FRAME_RATE,
			startRatio = breakCfg.TRAIL_START_RATIO,
			endRatio = breakCfg.TRAIL_END_RATIO,
		}
		scheduleSwordSwingSound(arg1, breakCfg.HIT_KEY, -0.08)
	elseif action == "NpcSlashSkill" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		local npcModel = arg1
		local isCancel = (arg2 == true)
		local timing = CombatConfig.getSlashSkillTiming(isCancel)
		activeTrails[npcModel] = {
			character = npcModel,
			step = 3,
			startTime = os.clock(),
			duration = CombatConfig.getSlashSkillMoveLockDuration(isCancel),
			startRatio = timing.trailStartRatio,
			endRatio = timing.trailEndRatio,
		}
		task.delay(math.max(0, timing.windupFrames - 8) / FRAME_RATE, function()
			if npcModel.Parent then
				playCombatSound("SwordSwing", npcModel, -0.06)
			end
		end)
	elseif action == "NpcJumpSlashStart" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		playCombatSound("SwordSwing", arg1, 0.06)
	elseif action == "NpcJumpSlashLand" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		activeTrails[arg1] = {
			character = arg1,
			step = 3,
			startTime = os.clock(),
			duration = CombatConfig.getJumpSlashLandRecoveryDuration(),
			startRatio = 0,
			endRatio = 0.45,
		}
	elseif action == "NpcBulletFired" then
		-- 敵 NPC のガンシールド射撃演出（実体弾・マズルフラッシュ・射撃音）
		local npcChar = if typeof(arg1) == "Instance" and arg1:IsA("Model") then arg1 else nil
		local muzzlePos = if typeof(arg2) == "Vector3" then arg2 else nil
		local unitDir = if typeof(arg3) == "Vector3" and arg3.Magnitude > 1e-4 then arg3.Unit else nil
		if muzzlePos and unitDir then
			spawnVisualBullet(npcChar, muzzlePos, unitDir)
			spawnMuzzleFlash(muzzlePos, unitDir)
			if npcChar then
				playCombatSound("GunShot", npcChar)
			else
				playWorldCombatSound("GunShot", muzzlePos)
			end
		end
	elseif action == "NpcDodge" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") or not arg1.Parent then
			return
		end
		local invincibleDuration = if typeof(arg2) == "number" then arg2 else CombatConfig.DODGE_SETTINGS.INVINCIBLE_DURATION / FRAME_RATE
		local oldDodgeFx = arg1:FindFirstChild("CombatDodgeFlash")
		if oldDodgeFx then
			oldDodgeFx:Destroy()
		end
		local dodgeHighlight = Instance.new("Highlight")
		dodgeHighlight.Name = "CombatDodgeFlash"
		dodgeHighlight.FillColor = Color3.fromRGB(115, 240, 255)
		dodgeHighlight.OutlineColor = Color3.fromRGB(220, 255, 255)
		dodgeHighlight.FillTransparency = 0.65
		dodgeHighlight.OutlineTransparency = 0.2
		dodgeHighlight.Parent = arg1
		TweenService:Create(dodgeHighlight, TweenInfo.new(invincibleDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			FillTransparency = 1,
			OutlineTransparency = 1,
		}):Play()
		Debris:AddItem(dodgeHighlight, invincibleDuration + 3 / FRAME_RATE)
	elseif action == "NpcDodgeEnd" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") then
			return
		end
		local oldDodgeFx = arg1:FindFirstChild("CombatDodgeFlash")
		if oldDodgeFx then
			oldDodgeFx:Destroy()
		end
	elseif action == "KnockdownInvincible" then
		-- 吹っ飛びダウン〜立ち上がり無敵中の淡い白ハイライト表示（行動可能になる瞬間まで維持）
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") or not arg1.Parent then
			return
		end
		local targetModel = arg1
		local invDuration = if typeof(arg2) == "number" then math.max(0, arg2) else 0
		local oldFx = targetModel:FindFirstChild("CombatKnockdownInvincibleFx")
		if oldFx then
			oldFx:Destroy()
		end
		if invDuration <= 0 then
			return
		end
		local hl = Instance.new("Highlight")
		hl.Name = "CombatKnockdownInvincibleFx"
		hl.FillColor = Color3.fromRGB(235, 245, 255)
		hl.OutlineColor = Color3.fromRGB(255, 255, 255)
		hl.FillTransparency = 0.72
		hl.OutlineTransparency = 0.30
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.Parent = targetModel
		local fadeDur = math.min(6 / FRAME_RATE, invDuration * 0.25)
		task.delay(math.max(0, invDuration - fadeDur), function()
			if hl.Parent then
				TweenService:Create(hl, TweenInfo.new(fadeDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					FillTransparency = 1,
					OutlineTransparency = 1,
				}):Play()
			end
		end)
		Debris:AddItem(hl, invDuration + 2 / FRAME_RATE)
	elseif action == "SpawnGroundAoe" then
		-- サーバーから一斉配信された地形追従 AoE 予兆（円・扇型・矩形）を表示する
		if typeof(arg1) ~= "table" then
			return
		end
		local payload = arg1 :: { [string]: any }
		local aoeId = if typeof(payload.id) == "string" then payload.id else nil
		local shape = payload.shape
		local durationFrames = if typeof(payload.durationFrames) == "number" then payload.durationFrames else 60
		local rawOpts = if typeof(payload.options) == "table" then payload.options :: { [string]: any } else {}
		local opts: { [string]: any } = {}
		for k, v in pairs(rawOpts) do
			opts[k] = v
		end
		if aoeId then
			local prevHandle = serverGroundAoeHandles[aoeId]
			if prevHandle then
				prevHandle:Cancel()
				serverGroundAoeHandles[aoeId] = nil
			end
			opts.onComplete = function()
				if serverGroundAoeHandles[aoeId] then
					serverGroundAoeHandles[aoeId] = nil
				end
			end
		end

		local handle: GroundAoeTelegraph.TelegraphHandle? = nil
		if shape == "Circle" and typeof(payload.center) == "Vector3" and typeof(payload.radius) == "number" then
			handle = GroundAoeTelegraph.playCircle(payload.center, payload.radius, durationFrames, opts :: any)
		elseif
			shape == "Sector"
			and typeof(payload.center) == "Vector3"
			and typeof(payload.radius) == "number"
			and typeof(payload.angleDeg) == "number"
			and typeof(payload.fillDirection) == "string"
		then
			handle = GroundAoeTelegraph.playSector(
				payload.center,
				payload.radius,
				durationFrames,
				payload.angleDeg,
				payload.fillDirection :: GroundAoeTelegraph.SectorFillDirection,
				opts :: any
			)
		elseif
			shape == "Rectangle"
			and typeof(payload.length) == "number"
			and typeof(payload.width) == "number"
			and typeof(payload.angleOffsetDeg) == "number"
		then
			handle = GroundAoeTelegraph.playRectangle(
				payload.length,
				payload.width,
				payload.angleOffsetDeg,
				durationFrames,
				opts :: any
			)
		end

		if aoeId and handle then
			serverGroundAoeHandles[aoeId] = handle
		end
	elseif action == "CancelGroundAoe" then
		if typeof(arg1) ~= "string" then
			return
		end
		local existing = serverGroundAoeHandles[arg1]
		if existing then
			serverGroundAoeHandles[arg1] = nil
			existing:Cancel()
		end
	elseif action == "BodySlamBounce" then
		local pushDir = if typeof(arg1) == "Vector3" then arg1 else Vector3.zero
		local pushSpeed = if typeof(arg2) == "number" then arg2 else 0
		local pushDuration = if typeof(arg3) == "number" then arg3 else 0
		local arcHeight = if typeof(arg4) == "number" then arg4 else 0
		applyLocalPushback(pushDir, pushSpeed, pushDuration, arcHeight, true)
	elseif action == "HitReact" or action == "AttackRecoil" or action == "JustAttackRecoil" then
		-- 被弾 または 盾に弾かれたとき: 攻撃・前進・ガードを即座に中断して硬直＋モーション＋押し戻し／放物線／叩きつけ
		-- ※ ジャストガードされた場合（"JustAttackRecoil"）は 10F 振りかぶりヒットストップ＋弾かれ硬直（ダッシュキャンセル不可）
		local reactionKey = if typeof(arg1) == "string" then arg1 else "Small"
		local stunDuration = if typeof(arg2) == "number" then arg2 else 15 / FRAME_RATE
		local pushDir = if typeof(arg3) == "Vector3" then arg3 else Vector3.zero
		local pushSpeed = if typeof(arg4) == "number" then arg4 else 0
		local pushDuration = if typeof(arg5) == "number" then arg5 else 0
		local arcHeight = if typeof(arg6) == "number" then arg6 else 0
		local isSlam = (arg7 == true)
		local isJustRecoil = (action == "JustAttackRecoil")
		local guardCfg = CombatConfig.GUARD_SETTINGS
		local hitstopSec = if isJustRecoil then (guardCfg.JUST_GUARD_HITSTOP_FRAMES / FRAME_RATE) else 0
		local recoilAnimDuration = if isJustRecoil
			then math.max(6 / FRAME_RATE, stunDuration - hitstopSec)
			else stunDuration

		-- ひるみ中 90F 以内に追撃を喰らった場合も、ひるみを解除して新しい攻撃の硬直時間で上書きする
		local now = os.clock()
		localHitReactToken += 1
		localSlashSkillToken += 1
		inputState.rangedDashToken += 1
		local myHitReactToken = localHitReactToken
		localStunnedUntil = now + stunDuration
		knockdown.clear(false)
		local myKdToken = knockdown.token
		local isBlowback = (reactionKey == "Blowback" or reactionKey == "BlowbackProne")
		if isBlowback and action == "HitReact" then
			knockdown.active = true
			knockdown.canUkemi = (not isSlam) and (pushDuration > 0)
			knockdown.phase = if (not isSlam and pushDuration > 0) then "Airborne" else "Down"
			knockdown.landedAt = if knockdown.phase == "Down" then now else 0
		end
		localParryWindowUntil = 0
		localJustGuardForceSlashUntil = 0
		localBreakShotCancelStartAt = 0
		localBreakShotCancelUntil = 0
		if action ~= "AttackRecoil" then
			localSkillCancelStartAt = 0
			localSkillCancelUntil = 0
			queuedSkillAction = nil
		end
		isLocalRecoilStunned = (action == "AttackRecoil")
		localSlashSkillCancelStartAt = 0
		localSlashSkillCancelUntil = 0
		localKickCanChainAt = 0
		localKickComboResetAt = 0
		if action == "AttackRecoil" and localSlashDodgeCancelUntil > 0 then
			local graceSec = CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES / FRAME_RATE
			localSlashDodgeCancelStartAt = math.min(localSlashDodgeCancelStartAt, now)
			localSlashDodgeCancelUntil = math.max(localSlashDodgeCancelUntil, now + graceSec)
		else
			localSlashDodgeCancelStartAt = 0
			localSlashDodgeCancelUntil = 0
		end
		stopActiveLunge(false)
		stopActiveJumpBoost(false)
		stopLocalTackle(false)
		stopLocalBodySlam(false)
		stopLocalBlow()
		smiteApi.stop(false)
		ichimonji.stop()
	stab.stop()
		cancelLocalJumpSlash(true)
		stopLocalSprint(false, true)
		isLocalKicking = false
		localComboStep = 0
		localAttackEndTime = 0
		queuedNextAttack = nil
		queuedBreakShotTarget = nil
		queuedLandingDodge = false
		if isLocalGuarding then
			setLocalGuardState(false, true)
		end
		if isLocalGunShieldStance then
			setLocalGunShieldStance(false)
		end

		local character = localPlayer.Character
		if character then
			local hrp = character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				for _, child in hrp:GetChildren() do
					if
						child:IsA("LinearVelocity")
						and (
							child.Name == "SlashLungeVelocity"
							or child.Name == "JumpBoostVelocity"
							or child.Name == "TackleMoveVelocity"
							or child.Name == "StabMoveVelocity"
							or child.Name == "SmiteJumpVelocity"
						)
					then
						child:Destroy()
					end
				end
				local curVel = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(0, curVel.Y, 0)
			end
			activeTrails[character] = nil
			local swordModel = character:FindFirstChild("EquippedMedievalSword")
			local trail = swordModel and swordModel:FindFirstChild("SlashTrail", true)
			if trail and trail:IsA("Trail") then
				trail.Enabled = false
			end
		end

		local bundle = localBundle
		local animFadeTime = if isBlowback then 0 else (3 / FRAME_RATE)
		local function playRecoilReactionAndPushback()
			if localHitReactToken ~= myHitReactToken then
				return
			end
			if bundle then
				-- 吹っ飛び（仰向け／うつ伏せ）はひるみ後半の倒れモーションや他アクションより最優先でゼロ遅延割り込みさせる
				if isBlowback then
					local curChar = localPlayer.Character
					local curHum = curChar and curChar:FindFirstChildOfClass("Humanoid")
					local curAnimator = curHum and curHum:FindFirstChildOfClass("Animator")
					if curAnimator then
						for _, playingTrack in curAnimator:GetPlayingAnimationTracks() do
							playingTrack:Stop(0)
						end
					end
				end
				if bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying then
					bundle.activeAttackTrack:Stop(if isBlowback then 0 else (2 / FRAME_RATE))
				end
				for _, oldTrack in bundle.dodgeTracks do
					if oldTrack.IsPlaying then
						oldTrack:Stop(animFadeTime)
					end
				end
				for _, oldTrack in bundle.hitReactTracks do
					if oldTrack.IsPlaying then
						oldTrack:Stop(animFadeTime)
					end
				end
				local track = bundle.hitReactTracks[reactionKey]
				if track then
					local playSpeed = 1
					if isBlowback and not isSlam and pushDuration > 0 then
						local holdPosSec = CombatConfig.KNOCKDOWN_SETTINGS.DOWN_HOLD_ANIM_FRAME / FRAME_RATE
						playSpeed = math.clamp(holdPosSec / pushDuration, 0.35, 2.2)
						knockdown.animTrack = track
					elseif reactionKey ~= "FaceCrumple" and reactionKey ~= "Stagger" and reactionKey ~= "Nokezori" and reactionKey ~= "Blowback" and reactionKey ~= "BlowbackProne" then
						local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey :: CombatConfig.HitReactionKey)
						playSpeed = math.clamp((reactionCfg.DURATION / FRAME_RATE) / math.max(recoilAnimDuration, 6 / FRAME_RATE), 0.25, 1.37)
					end
					track:Play(animFadeTime, 1, playSpeed)
					track:AdjustSpeed(playSpeed)
				end
			end

			if reactionKey == "Stagger" then
				applyLocalStaggerWalk(pushDir)
			elseif reactionKey == "Nokezori" and pushSpeed > 0 and pushDuration > 0 then
				local nokeDelaySec = 10 / FRAME_RATE
				task.delay(nokeDelaySec, function()
					if localHitReactToken == myHitReactToken then
						applyLocalPushback(pushDir, pushSpeed, pushDuration, arcHeight, isSlam)
						task.delay(pushDuration, function()
							if localHitReactToken == myHitReactToken then
								applyLocalPushback(pushDir, 10, 12 / FRAME_RATE, 0, false)
							end
						end)
					end
				end)
			elseif (pushSpeed > 0 and pushDuration > 0) or (arcHeight > 0 and pushDuration > 0) or isSlam then
				local landCb = if (isBlowback and not isSlam and pushDuration > 0)
					then function()
						knockdown.onLanded(myKdToken)
					end
					else nil
				applyLocalPushback(pushDir, pushSpeed, pushDuration, arcHeight, isSlam, landCb)
			elseif isBlowback and not isSlam then
				knockdown.onLanded(myKdToken)
			end
		end

		if isJustRecoil and hitstopSec > 0 then
			-- 10F ヒットストップ風振りかぶり：冒頭 4F はわずかに逆再生（振りかぶり戻し）、残り 6F は完全静止してから通常弾かれへ移行
			local frozenTrack = if bundle and bundle.activeAttackTrack and bundle.activeAttackTrack.IsPlaying
				then bundle.activeAttackTrack
				else nil
			if frozenTrack then
				local pullbackSec = math.min(guardCfg.JUST_GUARD_HITSTOP_PULLBACK_FRAMES, guardCfg.JUST_GUARD_HITSTOP_FRAMES) / FRAME_RATE
				frozenTrack:AdjustSpeed(guardCfg.JUST_GUARD_HITSTOP_PULLBACK_SPEED)
				task.delay(pullbackSec, function()
					if localHitReactToken == myHitReactToken and frozenTrack.IsPlaying then
						frozenTrack:AdjustSpeed(0)
					end
				end)
			end
			task.delay(hitstopSec, playRecoilReactionAndPushback)
		else
			playRecoilReactionAndPushback()
		end
	elseif action == "HoldStunForBreakShot" then
		-- 相手のブレイクショットが確定した瞬間、ひるみ後半の起き上がり割り込みを防ぐため命中まで硬直を延長保持する
		local holdDuration = if typeof(arg1) == "number" then arg1 else 0
		if holdDuration > 0 then
			local now = os.clock()
			localStunnedUntil = math.max(localStunnedUntil, now + holdDuration)
			isLocalRecoilStunned = false
			localSlashDodgeCancelStartAt = 0
			localSlashDodgeCancelUntil = 0
			localParryWindowUntil = 0
			localJustGuardForceSlashUntil = 0
			stopActiveLunge(false)
			stopActiveJumpBoost(false)
			cancelLocalJumpSlash(true)
			stopLocalSprint(false, true)
			isLocalKicking = false
			localComboStep = 0
			localAttackEndTime = 0
			queuedNextAttack = nil
			queuedBreakShotTarget = nil
			queuedLandingDodge = false
			if isLocalGuarding then
				setLocalGuardState(false, true)
			end
		end
	elseif action == "GuardBlocked" then
		-- 盾ガード成功: 短いガード硬直＋微量のガードバック（ジャストガード時は 5F のパリィ受付を付与）
		local guardStun = if typeof(arg1) == "number" then arg1 else 10 / FRAME_RATE
		local pushDir = if typeof(arg2) == "Vector3" then arg2 else Vector3.zero
		local pushSpeed = if typeof(arg3) == "number" then arg3 else 10
		local pushDuration = if typeof(arg4) == "number" then arg4 else 5 / FRAME_RATE
		local isJustGuard = (arg5 == true)
		local now = os.clock()

		-- ガードが成立した時点で直前の被弾硬直は終了しているため、遅延同期によるパリィ誤拒否を防ぐため即時クリアする
		localStunnedUntil = 0
		isLocalRecoilStunned = false
		localSlashDodgeCancelStartAt = 0
		localSlashDodgeCancelUntil = 0
		localGuardStunnedUntil = math.max(localGuardStunnedUntil, now + guardStun)
		localParryWindowUntil = if isJustGuard
			then (now + CombatConfig.PARRY_ATTACK.INPUT_WINDOW / FRAME_RATE)
			else 0
		localJustGuardForceSlashUntil = if isJustGuard
			then (now + guardStun + CombatConfig.GUARD_SETTINGS.JUST_GUARD_FORCE_SLASH_WINDOW / FRAME_RATE)
			else 0
		applyLocalPushback(pushDir, pushSpeed, pushDuration)
	elseif action == "RangedDashCharge" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local otherChar = arg1.Character
		if otherChar then
			local windupSec = CombatConfig.RANGED_DASH_ATTACK.WINDUP_FRAMES / FRAME_RATE
			inputState.spawnRangedDashChargeVfx(otherChar, windupSec)
		end
	elseif action == "RangedDashFire" then
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local otherChar = arg1.Character
		local muzzlePos = if typeof(arg2) == "Vector3" then arg2 else nil
		local unitDir = if typeof(arg3) == "Vector3" and arg3.Magnitude > 1e-4 then arg3.Unit else nil
		if muzzlePos and unitDir then
			inputState.spawnRangedDashBlastVfx(otherChar, muzzlePos, unitDir)
			if otherChar then
				playCombatSound("GunShot", otherChar, -0.15)
			else
				playWorldCombatSound("GunShot", muzzlePos)
			end
		end
	elseif action == "BulletFired" then
		-- 他プレイヤーの銃弾発射演出（実体弾・マズルフラッシュ・射撃音）
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Player") then
			return
		end
		local otherChar = arg1.Character
		local muzzlePos = if typeof(arg2) == "Vector3" then arg2 else nil
		local unitDir = if typeof(arg3) == "Vector3" and arg3.Magnitude > 1e-4 then arg3.Unit else nil
		if muzzlePos and unitDir then
			spawnVisualBullet(otherChar, muzzlePos, unitDir)
			spawnMuzzleFlash(muzzlePos, unitDir)
			if otherChar then
				playCombatSound("GunShot", otherChar)
			else
				playWorldCombatSound("GunShot", muzzlePos)
			end
		end
	elseif action == "BulletHitEffect" then
		-- 全クライアント共通の着弾・ヒット・ヘッドショット・正面盾ガード・回避演出
		local hitPos = if typeof(arg1) == "Vector3" then arg1 else nil
		local hitNormal = if typeof(arg2) == "Vector3" then arg2 else Vector3.new(0, 1, 0)
		local hitKind = if typeof(arg3) == "string" then arg3 else "World"
		local targetModel = if typeof(arg4) == "Instance" and arg4:IsA("Model") then arg4 else nil
		local damage = if typeof(arg5) == "number" then arg5 else 0

		if hitPos then
			if hitKind == "World" then
				spawnBulletImpactSparks(hitPos, hitNormal, "World")
				playWorldCombatSound("BulletImpact", hitPos)
			elseif hitKind == "Headshot" then
				spawnBulletImpactSparks(hitPos, hitNormal, "Headshot")
				if targetModel then
					playCombatSound("BulletHeadshot", targetModel)
					playHitVisualEffect(targetModel, damage, "Small", "Headshot")
				else
					playWorldCombatSound("BulletHeadshot", hitPos)
				end
			elseif hitKind == "Hit" then
				spawnBulletImpactSparks(hitPos, hitNormal, "Hit")
				if targetModel then
					playCombatSound("BulletHit", targetModel)
					playHitVisualEffect(targetModel, damage, "Small", "Hit")
				else
					playWorldCombatSound("BulletHit", hitPos)
				end
			elseif hitKind == "Blocked" then
				spawnBulletImpactSparks(hitPos, hitNormal, "Blocked")
				if targetModel then
					playCombatSound("GuardBlock", targetModel)
					playHitVisualEffect(targetModel, damage, "Small", "Blocked")
				else
					playWorldCombatSound("GuardBlock", hitPos)
				end
			elseif hitKind == "Dodged" then
				if targetModel then
					playHitVisualEffect(targetModel, 0, "Small", "Dodged")
				end
			end
		end
	elseif action == "HitEffect" then
		if typeof(arg1) == "Instance" and arg1:IsA("Model") then
			local damage = if typeof(arg2) == "number" then arg2 else 0
			local reactionKey = if typeof(arg3) == "string" then arg3 else "Small"
			local hitKind = if typeof(arg4) == "string" then arg4 else "Hit"
			local attackKind = if typeof(arg5) == "string" then arg5 else "Slash"
			playHitVisualEffect(arg1, damage, reactionKey, hitKind)

			if hitKind == "JustBlocked" then
				playCombatSound("GuardBlock", arg1, 0.35)
			elseif hitKind == "Blocked" then
				playCombatSound("GuardBlock", arg1)
			elseif hitKind == "BreakShot" then
				playCombatSound("SwordHit", arg1, -0.10)
				playCombatSound("KickHit", arg1, -0.08)
			elseif hitKind == "BackFollowup" then
				playCombatSound("SwordHit", arg1, -0.04)
				playCombatSound("KickHit", arg1, -0.06)
			elseif hitKind == "Hit" or hitKind == "GuardBreak" or hitKind == "CounterHit" or hitKind == "BackStagger" or hitKind == "Parry" then
				if attackKind == "Parry" then
					playCombatSound("GuardBlock", arg1, 0.25)
					playCombatSound("KickHit", arg1, 0.05)
					if reactionKey == "FaceCrumple" then
						playKickHeartEffect(arg1)
					end
				elseif attackKind == "Kick" then
					playCombatSound("KickHit", arg1)
					if reactionKey == "FaceCrumple" then
						playKickHeartEffect(arg1)
					end
				elseif attackKind == "SlashSkill" then
					playCombatSound("SwordHit", arg1, -0.04)
					if reactionKey == "FaceCrumple" then
						playKickHeartEffect(arg1)
					end
				elseif attackKind == "Blow" then
					playCombatSound("CounterHit", arg1, 0.04)
					playCombatSound("KickHit", arg1, -0.12)
				elseif attackKind == "Smite" then
					playCombatSound("CounterHit", arg1, -0.04)
					playCombatSound("SwordHit", arg1, -0.22)
				elseif attackKind == "Ichimonji" then
					playCombatSound("CounterHit", arg1, 0.02)
					playCombatSound("SwordHit", arg1, -0.14)
				elseif hitKind == "CounterHit" then
					-- カウンターヒット時は重く痛烈な専用打撃音＋低ピッチ斬撃音を重ねて再生
					playCombatSound("CounterHit", arg1)
					playCombatSound("SwordHit", arg1, -0.12)
				else
					playCombatSound("SwordHit", arg1)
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

	-- 硬直・ガード硬直・構え移行隙終了時の移動速度復帰＆先行入力（-10F〜0F）の最短 0F 発動
	if inputState.stanceSwitchUntil > 0 and now >= inputState.stanceSwitchUntil then
		inputState.clearStanceSwitchLock(true)
	end
	if localStunnedUntil > 0 and now >= localStunnedUntil then
		localStunnedUntil = 0
		isLocalRecoilStunned = false
		localSlashDodgeCancelStartAt = 0
		localSlashDodgeCancelUntil = 0
		local hasBuffered = (preInputBuffer ~= nil)
		local wasKnockdown = knockdown.active
		if wasKnockdown then
			knockdown.clear(hasBuffered)
		end
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and not activeLunge and burn.active == nil then
			humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
		if wasKnockdown and hasBuffered and burn.active == nil and not isLocalGrabbed and humanoid and humanoid.Health > 0 then
			-- 起き上がり残余モーションを即停止し、先行入力を 0F 隙間で即実行する
			if localBundle and localBundle.character == character then
				for _, oldTrack in localBundle.hitReactTracks do
					if oldTrack.IsPlaying then
						oldTrack:Stop(2 / FRAME_RATE)
					end
				end
				if localBundle.bodySlamVictimTrack and localBundle.bodySlamVictimTrack.IsPlaying then
					localBundle.bodySlamVictimTrack:Stop(2 / FRAME_RATE)
				end
			end
		end
	end
	if localDodgeEndTime > 0 and now >= localDodgeEndTime then
		localDodgeEndTime = 0
	end
	if localGuardStunnedUntil > 0 and now >= localGuardStunnedUntil then
		localGuardStunnedUntil = 0
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and not activeLunge and now >= localStunnedUntil then
			humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
		end
	end
	-- 構えチェンジ専用の先行入力を、他の先行入力と分離して全硬直解除の瞬間（0F）に消費する
	if
		inputState.pendingStanceSwitchMode ~= nil
		and burn.active == nil
		and not isLocalGrabbed
		and activeJumpSlash == nil
		and not isLocalBodySlamming
		and not isLocalBlowing
		and not smiteState.active
		and not ichimonji.active
		and not stab.active
		and canUseCombatInput()
		and inputState.getActiveLockEndTime(now, true) <= now
	then
		local targetMode = inputState.pendingStanceSwitchMode :: ("melee" | "range")
		inputState.pendingStanceSwitchMode = nil
		inputState.executeLocalStanceSwitch(targetMode, now)
	end
	-- いずれかの硬直が切れた瞬間（0F）に先行入力バッファがあれば消費する（スキル／ダッシュは構え移行隙も即発動可）
	if preInputBuffer and burn.active == nil and not isLocalGrabbed and activeJumpSlash == nil then
		local excludeStance = (preInputBuffer.kind == "Skill" or preInputBuffer.kind == "Dodge")
		if inputState.getActiveLockEndTime(now, excludeStance) <= now then
			local bufferedAction = preInputBuffer
			preInputBuffer = nil
			inputState.executePreInputAction(bufferedAction, now)
		end
	end
	-- いずれかの硬直が解除された時点で右クリックが継続入力中なら即座にガードへ移行する
	if
		not isLocalGuarding
		and not isLocalSprinting
		and isRightClickHeld()
		and isMeleeCameraMode()
		and not activeLunge
		and not activeTackle
		and not isLocalBodySlamming
		and not isLocalBlowing
		and not smiteState.active
		and not ichimonji.active
		and burn.active == nil
		and not isLocalGrabbed
		and now >= localAttackEndTime
		and now >= localDodgeEndTime
		and now >= localStunnedUntil
		and now >= localGuardStunnedUntil
		and canUseCombatInput()
	then
		setLocalGuardState(true)
	end
	-- 腰撃ち（range）／狙撃（sniper）カメラモード中はガンシールド構えアニメーションを自動維持する（歩きながら構え可能）
	do
		local wantGunStance = canPlayLocalGunShieldStance(now)
		if wantGunStance ~= isLocalGunShieldStance then
			setLocalGunShieldStance(wantGunStance)
		elseif isLocalGunShieldStance then
			syncGunShieldStanceAnimation(true)
		end
	end
	syncLocalRangedModeState()
	syncLocalSniperAimState()
	-- 射撃／狙撃モード中の左クリック長押しによるフルオート連射
	if isLeftMouseDown and isGunShieldCameraMode() then
		tryFireLocalShot(now)
	end
	-- ひるみ硬直（90F）解除後：何も入力がなければそのまま倒れ、移動・ガード・攻撃・ドッジ入力があれば即キャンセル
	if localStunnedUntil == 0 and localBundle then
		local flinchTrack = localBundle.hitReactTracks.FaceCrumple
		if flinchTrack and flinchTrack.IsPlaying then
			local character = localPlayer.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local hasMoveInput = isAnyMovementKeyDown() or (humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.05)
			if isLocalGuarding or isRightClickHeld() or hasMoveInput or activeLunge ~= nil or now < localAttackEndTime or now < localDodgeEndTime then
				stopLocalFlinchAnimation(6 / FRAME_RATE)
			end
		end
	end

	-- ボディスラム（掴み・投げ）／被投げ中の放物線ジャンプ制御・移動ロック維持・終了復元
	if activeBodySlamArc then
		local arc = activeBodySlamArc
		local hum = arc.character:FindFirstChildOfClass("Humanoid")
		if not isLocalBodySlamming or not arc.character.Parent or not arc.rootPart.Parent or not hum or hum.Health <= 0 then
			finishLocalBodySlamArc(false)
		else
			local elapsed = now - arc.startTime
			if elapsed >= arc.jumpEndDelay then
				finishLocalBodySlamArc(true)
			elseif elapsed >= arc.jumpStartDelay then
				if not arc.anchoredActive then
					arc.prevAnchored = arc.rootPart.Anchored
					arc.rootPart.Anchored = true
					arc.anchoredActive = true
				end
				local span = math.max(1 / FRAME_RATE, arc.jumpEndDelay - arc.jumpStartDelay)
				local u = math.clamp((elapsed - arc.jumpStartDelay) / span, 0, 1)
				local arcY = 4 * arc.peakHeight * u * (1 - u)
				local curPos = arc.startPos:Lerp(arc.endPos, u) + Vector3.new(0, arcY, 0)
				arc.rootPart.AssemblyLinearVelocity = Vector3.zero
				arc.rootPart.AssemblyAngularVelocity = Vector3.zero
				arc.rootPart.CFrame = CFrame.lookAt(curPos, curPos + arc.fwdUnit)
			end
		end
	end
	if activeGrabbedArc then
		local arc = activeGrabbedArc
		local hum = arc.character:FindFirstChildOfClass("Humanoid")
		if not isLocalGrabbed or not arc.character.Parent or not arc.rootPart.Parent or not hum or hum.Health <= 0 then
			finishLocalGrabbedArc(false)
		else
			local elapsed = now - arc.startTime
			if elapsed >= arc.jumpEndDelay then
				finishLocalGrabbedArc(true)
			elseif elapsed >= arc.jumpStartDelay then
				if not arc.anchoredActive then
					arc.prevAnchored = arc.rootPart.Anchored
					arc.rootPart.Anchored = true
					arc.anchoredActive = true
				end
				local span = math.max(1 / FRAME_RATE, arc.jumpEndDelay - arc.jumpStartDelay)
				local u = math.clamp((elapsed - arc.jumpStartDelay) / span, 0, 1)
				local arcY = 4 * arc.peakHeight * u * (1 - u)
				local curPos = arc.startPos:Lerp(arc.endPos, u) + Vector3.new(0, arcY, 0)
				arc.rootPart.AssemblyLinearVelocity = Vector3.zero
				arc.rootPart.AssemblyAngularVelocity = Vector3.zero
				arc.rootPart.CFrame = CFrame.lookAt(curPos, curPos + arc.fwdUnit)
			end
		end
	end
	if isLocalBodySlamming then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not character or not humanoid or humanoid.Health <= 0 or now >= localBodySlamEndTime then
			stopLocalBodySlam(true)
		else
			humanoid.WalkSpeed = 0
		end
	end
	if isLocalBlowing then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not character or not humanoid or humanoid.Health <= 0 or now >= localBlowEndTime then
			stopLocalBlow()
		end
	end
	-- スマイト跳躍軌道（0F〜22F 地上溜め→22F〜50F イーズアウト上昇→50F〜62F イーズイン急降下着地→62F〜86F 地上後隙）
	if smiteState.arc then
		local arc = smiteState.arc
		local hum = arc.character:FindFirstChildOfClass("Humanoid")
		if not smiteState.active or not arc.character.Parent or not arc.rootPart.Parent or not hum or hum.Health <= 0 then
			smiteApi.finishArc(false)
		else
			local elapsed = now - arc.startTime
			if elapsed >= arc.impactDelay then
				smiteApi.finishArc(true)
			elseif elapsed >= arc.takeoffDelay then
				if not arc.anchoredActive then
					arc.prevAnchored = arc.rootPart.Anchored
					arc.rootPart.Anchored = true
					arc.anchoredActive = true
				end
				local flightSpan = math.max(1 / FRAME_RATE, arc.impactDelay - arc.takeoffDelay)
				local horizProgress = math.clamp((elapsed - arc.takeoffDelay) / flightSpan, 0, 1)
				local arcY: number
				if elapsed <= arc.apexDelay then
					local riseSpan = math.max(1 / FRAME_RATE, arc.apexDelay - arc.takeoffDelay)
					local u = math.clamp((elapsed - arc.takeoffDelay) / riseSpan, 0, 1)
					arcY = arc.peakHeight * (1 - (1 - u) * (1 - u))
				else
					local plungeSpan = math.max(1 / FRAME_RATE, arc.impactDelay - arc.apexDelay)
					local v = math.clamp((elapsed - arc.apexDelay) / plungeSpan, 0, 1)
					arcY = arc.peakHeight * (1 - v * v)
				end
				local curPos = arc.startPos:Lerp(arc.endPos, horizProgress) + Vector3.new(0, arcY, 0)
				arc.rootPart.AssemblyLinearVelocity = Vector3.zero
				arc.rootPart.AssemblyAngularVelocity = Vector3.zero
				arc.rootPart.CFrame = CFrame.lookAt(curPos, curPos + arc.fwdUnit)
			else
				-- 0F〜22F 地上予備動作中はその場固定
				arc.rootPart.AssemblyLinearVelocity = Vector3.new(0, arc.rootPart.AssemblyLinearVelocity.Y, 0)
			end
		end
	end
	if smiteState.active then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not character or not humanoid or humanoid.Health <= 0 or now >= smiteState.endTime then
			smiteApi.stop(true)
		else
			humanoid.WalkSpeed = 0
		end
	end
	if ichimonji.active then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not character or not humanoid or humanoid.Health <= 0 or now >= ichimonji.endTime then
			ichimonji.stop()
	stab.stop()
		end
	end

	-- 燃焼（燃えパニック走り：3秒間カメラ方向操作のみ・WASD無効）ループ
	if burn.active then
		local state = burn.active
		local burnCfg = CombatConfig.ELEMENT_STATUS.BURN
		if not state.character.Parent or state.humanoid.Health <= 0 or now >= state.endTime then
			burn.stopLocal(true)
		else
			local camera = workspace.CurrentCamera
			if camera then
				local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
				if camFlat.Magnitude > 1e-4 then
					local blend = math.clamp(dt * burnCfg.TURN_RESPONSIVENESS, 0, 1)
					local blended = state.dirXZ:Lerp(camFlat.Unit, blend)
					if blended.Magnitude > 1e-4 then
						state.dirXZ = blended.Unit
					end
				end
			end
			state.humanoid.WalkSpeed = 0
			state.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, state.dirXZ)
			state.linearVelocity.PlaneVelocity = Vector2.new(
				state.dirXZ.X * burnCfg.RUN_SPEED,
				state.dirXZ.Z * burnCfg.RUN_SPEED
			)
		end
	end
	if isLocalGrabbed then
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not character or not humanoid or humanoid.Health <= 0 or now >= localGrabbedEndTime then
			finishLocalGrabbedArc(false)
			isLocalGrabbed = false
			localGrabbedEndTime = 0
			if humanoid and humanoid.Parent then
				humanoid.AutoRotate = grabbedPrevAutoRotate
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, grabbedPrevJumpEnabled)
				if humanoid.Health > 0 and now >= localStunnedUntil then
					humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
				end
			end
		else
			humanoid.WalkSpeed = 0
		end
	end

	-- タックル走行（50スタッド）＆走り切り後の後隙歩き（60F）のカメラ方向追従・WASD無効ループ
	if activeTackle then
		local state = activeTackle
		local tackleCfg = CombatConfig.TACKLE_SKILL
		if
			not state.character.Parent
			or state.humanoid.Health <= 0
			or now < localStunnedUntil
			or not isMeleeCameraMode()
		then
			stopLocalTackle(true)
		else
			local camera = workspace.CurrentCamera
			if camera then
				local camFlat = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
				if camFlat.Magnitude > 1e-4 then
					local blend = math.clamp(dt * tackleCfg.TURN_RESPONSIVENESS, 0, 1)
					local blended = state.dirXZ:Lerp(camFlat.Unit, blend)
					if blended.Magnitude > 1e-4 then
						state.dirXZ = blended.Unit
					end
				end
			end
			state.humanoid.WalkSpeed = 0
			state.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, state.dirXZ)

			if state.phase == "Running" then
				state.linearVelocity.PlaneVelocity = Vector2.new(
					state.dirXZ.X * tackleCfg.RUN_SPEED,
					state.dirXZ.Z * tackleCfg.RUN_SPEED
				)
				if now >= state.runEndTime then
					state.phase = "PostWalking"
					if localBundle and localBundle.character == state.character then
						if localBundle.tackleTrack and localBundle.tackleTrack.IsPlaying then
							localBundle.tackleTrack:Stop(tackleCfg.FADE_TIME / FRAME_RATE)
						end
						if localBundle.tacklePostWalkTrack then
							localBundle.tacklePostWalkTrack:Play(
								CombatConfig.MOVEMENT_ANIMATIONS.FADE_TIME / FRAME_RATE,
								1,
								CombatConfig.MOVEMENT_ANIMATIONS.BASE_SPEED_COEFFICIENT
							)
						end
					end
				end
			else
				state.linearVelocity.PlaneVelocity = Vector2.new(
					state.dirXZ.X * tackleCfg.POST_WALK_SPEED,
					state.dirXZ.Z * tackleCfg.POST_WALK_SPEED
				)
				if now >= state.postWalkEndTime then
					stopLocalTackle(true)
				end
			end
		end
	end

	-- クライアント側移動拘束の自動回収ガード（割り込み等で残留した LinearVelocity / WalkSpeed=0 を確実に解消）
	do
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if
			character
			and humanoid
			and humanoid.Health > 0
			and rootPart
			and rootPart:IsA("BasePart")
			and activeLunge == nil
			and activeTackle == nil
			and activeJumpBoost == nil
			and not isLocalBodySlamming
			and not isLocalBlowing
			and not smiteState.active
			and not ichimonji.active
			and burn.active == nil
			and not isLocalGrabbed
			and now >= localStunnedUntil
			and now >= localGuardStunnedUntil
		then
			local serverLocked = character:GetAttribute("IsStunned") == true
				or character:GetAttribute("IsGuardStunned") == true
				or character:GetAttribute("IsSlashing") == true
				or character:GetAttribute("IsKicking") == true
				or character:GetAttribute("IsParrying") == true
				or character:GetAttribute("IsTackling") == true
				or character:GetAttribute("IsTacklePostWalking") == true
				or character:GetAttribute("IsDropKicking") == true
				or character:GetAttribute("IsBodySlamming") == true
				or character:GetAttribute("IsBlowing") == true
				or character:GetAttribute("IsSmiting") == true
				or character:GetAttribute("IsIchimonjiing") == true
				or character:GetAttribute("IsBurning") == true
				or character:GetAttribute("IsGrabbed") == true
				or character:GetAttribute("IsDodging") == true
			if not serverLocked then
				if localPlayer:GetAttribute("IsSmiting") == true then
					localPlayer:SetAttribute("IsSmiting", false)
				end
				for _, child in rootPart:GetChildren() do
					if
						child.Name == "SlashLungeVelocity"
						or child.Name == "SlashLungeAttachment"
						or child.Name == "LocalTackleVelocity"
						or child.Name == "LocalTackleAttachment"
						or child.Name == "LocalTackleOrientation"
						or child.Name == "LocalBurnVelocity"
						or child.Name == "LocalBurnAttachment"
						or child.Name == "LocalBurnOrientation"
						or child.Name == "TackleVelocity"
						or child.Name == "TackleAttachment"
						or child.Name == "TackleAlignOrientation"
						or child.Name == "JumpBoostVelocity"
						or child.Name == "JumpBoostAttachment"
					then
						child:Destroy()
					end
				end
				if humanoid.WalkSpeed <= 0.01 then
					humanoid.WalkSpeed = getDesiredLocalWalkSpeed()
				end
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
			or isSniperCameraMode()
			or activeLunge ~= nil
			or not isDodgeOrDoubleTapKeyDown()
			or StaminaManager.IsBurnout()
			or not StaminaManager.CanConsume(staminaCfg.SPRINT_STAMINA_COST)
		then
			stopLocalSprint(true)
		else
			if humanoid.WalkSpeed ~= CombatConfig.SPRINT_SPEED then
				humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
			end
			-- スプリント中の向き制御は CameraController の BindToRenderStep に一元化（競合防止）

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

	if stab.active then
		local stabCfg = CombatConfig.STAB_SKILL
		local elapsed = now - stab.startTime
		local t1 = stabCfg.PHASE1_END_FRAME / FRAME_RATE
		local t2 = stabCfg.PHASE2_END_FRAME / FRAME_RATE
		local t3 = stabCfg.PHASE3_END_FRAME / FRAME_RATE
		local targetDist = 0
		if elapsed > t1 and elapsed <= t2 then
			local a = math.clamp((elapsed - t1) / math.max(1 / 240, t2 - t1), 0, 1)
			targetDist = stabCfg.PHASE2_DISTANCE * a
		elseif elapsed > t2 and elapsed <= t3 then
			local a = math.clamp((elapsed - t2) / math.max(1 / 240, t3 - t2), 0, 1)
			local eased = 1 - (1 - a) ^ 4 -- easeOutQuart
			targetDist = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE * eased
		elseif elapsed > t3 then
			targetDist = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE
		end
		if not stab.stoppedOnContact and stab.vel and stab.vel.Parent then
			local safeDt = math.max(dt, 1 / 240)
			local rawStep = targetDist - stab.prevDist
			stab.prevDist = targetDist
			if rawStep > 0 then
				local stepDist = rawStep
				local curChar = localPlayer.Character
				local curRoot = curChar and curChar:FindFirstChild("HumanoidRootPart")
				if curChar and curRoot and curRoot:IsA("BasePart") then
					stepDist = clampLungeStepForTargets(curChar, curRoot, stab.dirXZ, rawStep)
				end
				if stepDist < rawStep - 1e-4 then
					stab.stoppedOnContact = true
				end
				if stepDist > 1e-4 then
					local v = stab.dirXZ * (stepDist / safeDt)
					stab.vel.PlaneVelocity = Vector2.new(v.X, v.Z)
				else
					stab.vel.PlaneVelocity = Vector2.zero
					stab.stopMove()
				end
			else
				stab.vel.PlaneVelocity = Vector2.zero
			end
		elseif stab.vel and stab.vel.Parent then
			stab.vel.PlaneVelocity = Vector2.zero
		end
		if now >= stab.endTime then
			stab.stop()
		end
	end

	if queuedBreakShotTarget then
		if not queuedBreakShotTarget.Parent or queuedBreakShotTarget:GetAttribute("IsHeartbreak") ~= true then
			queuedBreakShotTarget = nil
		elseif
			now >= localCanChainAt
			and now >= localFinishCooldownUntil
			and now >= localAttackEndTime
			and canUseCombatInput()
			and isMeleeCameraMode()
		then
			local bufferedTarget = queuedBreakShotTarget
			queuedBreakShotTarget = nil
			local confirmedTarget = findBreakShotTarget()
			if confirmedTarget == bufferedTarget then
				executeLocalBreakShot(bufferedTarget, now)
			elseif confirmedTarget then
				executeLocalBreakShot(confirmedTarget, now)
			end
		end
	end

	if queuedSkillAction then
		local isReady = if queuedSkillAction == "SlashSkill"
			then isSlashSkillReady(now)
			elseif queuedSkillAction == "Tackle" then isTackleSkillReady(now)
			elseif queuedSkillAction == "Blow" then isBlowSkillReady(now)
			elseif queuedSkillAction == "Smite" then smiteApi.isReady(now)
			elseif queuedSkillAction == "Ichimonji" then ichimonji.isReady(now)
			else isBodySlamSkillReady(now)
		local hasValidHitWindow = localSkillCancelUntil > 0 and now <= localSkillCancelUntil
		local hasValidSlashWindow = localComboStep > 0 and localSlashSkillCancelUntil > 0 and now <= localSlashSkillCancelUntil
		if
			not isMeleeCameraMode()
			or (not hasValidHitWindow and not hasValidSlashWindow)
			or not isReady
			or now < localStunnedUntil
			or now < localGuardStunnedUntil
		then
			queuedSkillAction = nil
		else
			local canTriggerHit = hasValidHitWindow and now >= localSkillCancelStartAt
			local waitingHit = hasValidHitWindow and now < localSkillCancelStartAt
			local canTriggerSlash = hasValidSlashWindow and (not waitingHit) and now >= localSlashSkillCancelStartAt
			if canTriggerHit or canTriggerSlash then
				local skillToRun = queuedSkillAction
				queuedSkillAction = nil
				if skillToRun == "SlashSkill" then
					executeLocalSlashSkill(now)
				elseif skillToRun == "Tackle" then
					executeLocalTackle(now)
				elseif skillToRun == "Blow" then
					executeLocalBlow(now)
				elseif skillToRun == "Smite" then
					smiteApi.execute(now)
				elseif skillToRun == "Ichimonji" then
					ichimonji.execute(now)
				elseif skillToRun == "Stab" then
					stab.execute(now)
				else
					executeLocalBodySlam(now)
				end
			end
		end
	end

	if queuedNextAttack and canUseCombatInput() and isMeleeCameraMode() then
		local isForceSlashWindow = (localJustGuardForceSlashUntil > 0 and now <= localJustGuardForceSlashUntil)
		if queuedNextAttack == "SpinKick" then
			if now >= localKickCanChainAt then
				executeLocalSpinKick(now)
			end
		elseif queuedNextAttack == "MmaKick" then
			if now >= localKickCanChainAt then
				executeLocalMmaKick(now)
			end
		elseif queuedNextAttack == "Kick" then
			if now >= localCanChainAt then
				executeLocalFrontKick(now)
			end
		elseif queuedNextAttack == "Slash" and now >= localCanChainAt then
			if isRightClickHeld() and not isForceSlashWindow and (localComboStep == 1 or localComboStep == 2) then
				-- コンボ予約から蹴り派生へ切替時は独立した蹴り派生枠（KICK_CANCEL_TIME）を尊重する
				local targetKick = if localComboStep == 1 then "MmaKick" else "SpinKick"
				if now >= localKickCanChainAt then
					if targetKick == "MmaKick" then
						executeLocalMmaKick(now)
					else
						executeLocalSpinKick(now)
					end
				else
					queuedNextAttack = targetKick
				end
			elseif (not isLocalGuarding or isForceSlashWindow) and localComboStep > 0 and localComboStep < CombatConfig.MAX_COMBO_STEP then
				if isLocalGuarding then
					setLocalGuardState(false, true)
				end
				executeLocalComboStep(localComboStep + 1, now)
			else
				queuedNextAttack = nil
			end
		end
	end

	if localAttackEndTime > 0 and now >= localAttackEndTime then
		localAttackEndTime = 0
		isLocalKicking = false
		localComboStep = 0
		localComboResetAt = 0
		localKickComboResetAt = 0
		localSlashSkillCancelStartAt = 0
		localSlashSkillCancelUntil = 0
		queuedNextAttack = nil
		queuedSkillAction = nil
		if not activeLunge and not isLocalSprinting and isRightClickHeld() and isMeleeCameraMode() and canUseCombatInput() then
			setLocalGuardState(true)
		end
	end

	updateActiveLunge(now, dt)

	-- ダッシュ・スプリントジャンプ中の水平慣性ブースト維持（着地・被弾・他アクションで自動解除）
	do
		local jb = activeJumpBoost
		if jb then
			local boostCfg = CombatConfig.JUMP_BOOST_SETTINGS
			local elapsed = now - jb.startTime
			local minAirCheckSec = boostCfg.MIN_AIR_CHECK_FRAMES / FRAME_RATE
			local maxDurSec = boostCfg.MAX_DURATION_FRAMES / FRAME_RATE
			if
				not jb.character.Parent
				or not jb.rootPart.Parent
				or jb.humanoid.Health <= 0
				or jb.rootPart.Anchored
				or now < localStunnedUntil
				or activeLunge ~= nil
				or activeTackle ~= nil
				or isLocalBodySlamming
				or isLocalGrabbed
			then
				stopActiveJumpBoost(false)
			elseif activeJumpSlash and activeJumpSlash.landed then
				stopActiveJumpBoost(true)
			else
				local airborneNow = isCharacterAirborne(jb.humanoid)
				if airborneNow then
					jb.sawAirborne = true
				end
				if (jb.sawAirborne and not airborneNow) or (elapsed >= minAirCheckSec and not airborneNow) or elapsed >= maxDurSec then
					stopActiveJumpBoost(false)
				else
					local moveFlat = Vector3.new(jb.humanoid.MoveDirection.X, 0, jb.humanoid.MoveDirection.Z)
					if moveFlat.Magnitude > 0.05 then
						local moveUnit = moveFlat.Unit
						if jb.dirXZ:Dot(moveUnit) < -0.25 then
							jb.speed = math.max(boostCfg.MIN_BRAKE_SPEED, jb.speed - boostCfg.AIR_BRAKE_RATE * dt)
						end
						local steerAlpha = math.clamp(boostCfg.AIR_STEER_RATE * dt, 0, 1)
						local blended = jb.dirXZ:Lerp(moveUnit, steerAlpha)
						if blended.Magnitude > 1e-4 then
							jb.dirXZ = blended.Unit
						end
					end
					local velXZ = jb.dirXZ * jb.speed
					jb.linearVelocity.PlaneVelocity = Vector2.new(velXZ.X, velXZ.Z)
				end
			end
		end
	end

	-- ジャンプ上昇中予約（頂点到達でジャンプ斬り発動）・下降中予約（着地で3連斬り3発目／ダッシュ発動）・ジャンプ斬り本体の更新
	do
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")

		if queuedJumpSlash then
			if not character or not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") or not canUseCombatInput() then
				queuedJumpSlash = false
			elseif not isCharacterAirborne(humanoid) then
				-- 頂点前に着地した（段差上など）場合はそのままキャンセル
				queuedJumpSlash = false
			elseif rootPart.AssemblyLinearVelocity.Y <= 0 then
				-- 通常ジャンプの最高高度（頂点）到達：ジャンプ斬り開始！
				startLocalJumpSlash(character, now)
			end
		elseif queuedLandingSlash3 then
			if not character or not humanoid or humanoid.Health <= 0 or not canUseCombatInput() then
				queuedLandingSlash3 = false
			elseif not isCharacterAirborne(humanoid) then
				queuedLandingSlash3 = false
				if not activeLunge and not activeJumpSlash and now >= localFinishCooldownUntil and isMeleeCameraMode() then
					if isLocalGuarding then
						setLocalGuardState(false, true)
					end
					executeLocalComboStep(3, now, "LandingSlash3")
				end
			end
		elseif queuedLandingDodge then
			if not character or not humanoid or humanoid.Health <= 0 or not canUseCombatInput() then
				queuedLandingDodge = false
			elseif not isCharacterAirborne(humanoid) then
				queuedLandingDodge = false
				stopActiveJumpBoost(false)
				if not activeLunge and not activeJumpSlash and not isLocalSprinting then
					executeLocalDodge()
				end
			end
		end

		local js = activeJumpSlash
		if js then
			local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
			local holdTimeSec = jumpCfg.HOLD_FRAME / FRAME_RATE
			local trailStartSec = jumpCfg.TRAIL_START_FRAME / FRAME_RATE
			local trailEndSec = jumpCfg.TRAIL_END_FRAME / FRAME_RATE
			local maxAirSec = jumpCfg.MAX_AIR_DURATION / FRAME_RATE

			if not js.character.Parent or not js.rootPart.Parent or js.humanoid.Health <= 0 or now < localStunnedUntil then
				cancelLocalJumpSlash(true)
			elseif not js.landed then
				if (now - js.startTime) > maxAirSec then
					cancelLocalJumpSlash(true)
				else
					if js.track then
						if not js.holdingPose and js.track.IsPlaying and js.track.TimePosition >= holdTimeSec then
							-- 未着地で 58F（選択ポーズ）に到達：このポーズで固定して落下＆攻撃判定を継続する
							js.holdingPose = true
							js.track.TimePosition = holdTimeSec
							js.track:AdjustSpeed(0)
						elseif js.holdingPose then
							if not js.track.IsPlaying then
								js.track:Play(0, 1, 0)
							end
							js.track.TimePosition = holdTimeSec
							js.track:AdjustSpeed(0)
						end
						if not js.trailEnabled and (js.holdingPose or js.track.TimePosition >= trailStartSec) then
							js.trailEnabled = true
							setCharacterSwordTrail(js.character, true)
						end
					end

					if not isCharacterAirborne(js.humanoid) then
						-- 着地：着地攻撃判定を継続させ、58F→110F の着地フォロースルー（約 16F）を再生
						local landRecovery = CombatConfig.getJumpSlashLandRecoveryDuration()
						js.landed = true
						js.holdingPose = false
						js.landEndTime = now + landRecovery
						localAttackStartTime = now
						localAttackEndTime = js.landEndTime
						localCanChainAt = js.landEndTime
						localFinishCooldownUntil = js.landEndTime + jumpCfg.COOLDOWN / FRAME_RATE
						js.humanoid.WalkSpeed = 0

						if js.track then
							if not js.track.IsPlaying then
								js.track:Play(0, 1, jumpCfg.LAND_PLAYBACK_SPEED)
							end
							if js.track.TimePosition < holdTimeSec then
								js.track.TimePosition = holdTimeSec
							end
							js.track:AdjustSpeed(jumpCfg.LAND_PLAYBACK_SPEED)
						end
						if not js.trailEnabled then
							js.trailEnabled = true
							setCharacterSwordTrail(js.character, true)
						end
						combatActionEvent:FireServer("JumpSlashLand")
					end
				end
			else
				js.humanoid.WalkSpeed = 0
				if js.trailEnabled and ((js.track and js.track.TimePosition >= trailEndSec) or now >= js.landEndTime) then
					js.trailEnabled = false
					setCharacterSwordTrail(js.character, false)
				end
				if now >= js.landEndTime then
					local finishedChar = js.character
					local finishedHum = js.humanoid
					cancelLocalJumpSlash(false)
					if finishedChar.Parent and finishedHum.Parent and finishedHum.Health > 0 and now >= localStunnedUntil and now >= localGuardStunnedUntil then
						if isRightClickHeld() and isMeleeCameraMode() and canUseCombatInput() then
							setLocalGuardState(true)
						end
						finishedHum.WalkSpeed = getDesiredLocalWalkSpeed()
					end
				end
			end
		end
	end

	updateHeartLockVisuals()

	for character, window in activeTrails do
		if not character.Parent then
			activeTrails[character] = nil
			continue
		end

		local cfg = CombatConfig.getAttackConfig(window.step)
		local totalDur = window.duration or (cfg.DURATION / FRAME_RATE)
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

-- カメラ更新直後・描画直前にカメラ上下角（Pitch）へ連動した上半身ののけぞり・下向き、および視覚用実体弾の飛翔を 1フレーム遅延なく更新する
RunService:BindToRenderStep("GunShieldAimPitch", Enum.RenderPriority.Camera.Value + 5, function(dt: number)
	updateAllGunShieldAimPitches(dt)
	updateVisualBullets(dt)
end)
