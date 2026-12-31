--!strict
-- 戦闘 NPC（敵 / IsCombatNPC=true）の AI モジュール
-- ・ゲーム開始直後: プレイヤーが攻撃をヒットさせるまでその場で待機（WAIT_FOR_PLAYER_HIT_TO_START）
-- ・15スタッド以遠: ガードせずまっすぐプレイヤーへ向かう
-- ・15〜10スタッド: 盾ガードしながらまっすぐプレイヤーへ向かう
-- ・10〜5スタッド: 前後左右のランダム移動（盾ガード／ノーガード歩行を混在）に加え、突然2連撃を仕掛ける
--   - 突然2連撃後: ヒットしていれば3撃目(30%) / 前蹴り(40%) / 後ろへ3スタッド下がる(30%)
-- ・5〜0スタッド（剣・蹴りの射程内）: ガード＋前後左右のランダム移動で間合いを詰めつつ以下の戦闘アルゴリズムを実行
--   - ガード接近中にプレイヤーが蹴ってきた場合: 約1/3で剣撃コンボを出して蹴りを潰す
--   - プレイヤーがずっとガードしている場合: 近距離でたまに前蹴りを打つ
--   - 蹴りでプレイヤーが崩れたら: そのまま3連撃まで追撃する
--   - プレイヤーの連撃を2発目まで喰らった場合: 硬直明けに50%でガード / 50%で2連撃まで出す

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local COUNTER_COMBO3_RECOIL_GUARD_DURATION = 30 -- [F]（弾かれ硬直明けの 30F ガード）
local MOVE_CFG = CombatConfig.MOVEMENT_ANIMATIONS
local LOCO_FADE_TIME = MOVE_CFG.FADE_TIME / FRAME_RATE
local SKILL_CANCEL_ELIGIBLE_HIT_KEYS: { [string]: boolean } = {
	Slash1 = true,
	Slash2 = true,
	Slash3 = true,
	DashThrust = true,
	DashSweep = true,
	DashUppercut = true,
	JumpSlash = true,
}

export type AntiRangedTactic =
	"GuardAdvance"
	| "RushSlashSkill"
	| "RushSmite"
	| "RushDashAttack"
	| "RushTackle"
	| "GunShieldFire"
	| "ClassicBehavior"

export type NpcCombatHooks = {
	startNpcHitbox: (npcModel: Model, hitKey: string, attackToken: number, timeScale: number?, activeOffsetFrames: number?) -> (),
	startNpcBreakShotHitbox: ((npcModel: Model, targetChar: Model, attackToken: number) -> ())?,
	startNpcJumpSlashHitbox: ((npcModel: Model, attackToken: number) -> ())?,
	startNpcTackleHitbox: ((npcModel: Model, attackToken: number) -> ())?,
	startNpcBodySlamGrab: ((npcModel: Model, attackToken: number) -> ())?,
	startNpcSmiteImpact: ((npcModel: Model, attackToken: number, impactCenter: Vector3) -> ())?,
	cleanupNpcBodySlam: ((npcModel: Model, aborted: boolean) -> ())?,
	fireNpcRangedShot: ((npcModel: Model, muzzlePos: Vector3, unitDir: Vector3) -> ())?,
	setNpcSwordVisible: ((npcModel: Model, visible: boolean) -> ())?,
	setNpcShieldVisible: ((npcModel: Model, visible: boolean) -> ())?,
	consumeHeartbreak: ((targetModel: Model) -> ())?,
	holdTargetForBreakShot: ((targetModel: Model, holdDuration: number) -> ())?,
	broadcastNpcSlash: (npcModel: Model, step: number) -> (),
	broadcastNpcDashAttack: ((npcModel: Model, dirKey: string) -> ())?,
	broadcastNpcBreakShot: ((npcModel: Model) -> ())?,
	broadcastNpcSlashSkill: ((npcModel: Model, isCancel: boolean?) -> ())?,
	broadcastNpcTackle: ((npcModel: Model) -> ())?,
	broadcastNpcDropKick: ((npcModel: Model) -> ())?,
	broadcastNpcBlow: ((npcModel: Model) -> ())?,
	broadcastNpcSmite: ((npcModel: Model) -> ())?,
	broadcastNpcIchimonji: ((npcModel: Model) -> ())?,
	broadcastNpcJumpSlashStart: ((npcModel: Model) -> ())?,
	broadcastNpcJumpSlashLand: ((npcModel: Model) -> ())?,
	broadcastNpcDodge: ((npcModel: Model, invincibleDuration: number) -> ())?,
	broadcastNpcDodgeEnd: ((npcModel: Model) -> ())?,
	stopHitReaction: ((npcModel: Model, fadeTime: number?) -> ())?,
}

type NpcLungeState = {
	startTime: number,
	startDelay: number,
	lungeDuration: number,
	lockDuration: number,
	totalDistance: number,
	easingStyle: Enum.EasingStyle,
	easingDirection: Enum.EasingDirection,
	directionXZ: Vector3,
	skipTargetStopper: boolean,
	isSkillLunge: boolean,
	stoppedOnContact: boolean,
	prevProgress: number,
	attachment: Attachment,
	linearVelocity: LinearVelocity,
}

type NpcSmiteArcState = {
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
	impactTriggered: boolean,
	superArmorApplied: boolean,
}

type NpcAgent = {
	model: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	alignAttachment: Attachment,
	alignOrientation: AlignOrientation,
	walkTrack: AnimationTrack?,
	locomotionTracks: { [string]: AnimationTrack },
	currentLocoName: string?,
	currentLocoSpeed: number,
	guardTrack: AnimationTrack?,
	gunShieldStanceTrack: AnimationTrack?,
	jumpTrack: AnimationTrack?,
	kickTrack: AnimationTrack?,
	mmaKickTrack: AnimationTrack?,
	spinKickTrack: AnimationTrack?,
	parryTrack: AnimationTrack?,
	breakShotTrack: AnimationTrack?,
	slashSkillTrack: AnimationTrack?,
	tackleTrack: AnimationTrack?,
	dropKickTrack: AnimationTrack?,
	bodySlamGrabTrack: AnimationTrack?,
	bodySlamThrowTrack: AnimationTrack?,
	smiteTrack: AnimationTrack?,
	ichimonjiTrack: AnimationTrack?,
	stabTrack: AnimationTrack?,
	burnPanicTrack: AnimationTrack?,
	jumpSlashTrack: AnimationTrack?,
	slashTracks: { [number]: AnimationTrack },
	dodgeTracks: { [string]: AnimationTrack },
	dashAttackTracks: { [string]: AnimationTrack },
	activeAttackTrack: AnimationTrack?,
	attackToken: number,
	dodgeToken: number,
	stunToken: number,
	slashSkillToken: number,
	isActivated: boolean,
	isCounterCombo3Dummy: boolean,
	isBlowCounterDummy: boolean,
	isPurpleRanged: boolean,
	isMapEnemy: boolean,
	isKingBoss: boolean,
	towerId: string?,
	assignedSkill: "None" | "Tackle" | "SlashSkill" | "BodySlam" | "Blow" | "Smite" | "Ichimonji" | "Stab" | "All",
	purpleInMeleeMode: boolean,
	purplePhase: "Fire" | "Guard",
	purplePhaseUntil: number,
	pendingCounterCombo3: boolean,
	pendingCounterCombo3Guard: boolean,
	pendingCounterBlow: boolean,
	state: "Idle"
		| "ApproachOpen"
		| "ApproachGuard"
		| "Slashing"
		| "SlashSkilling"
		| "Tackling"
		| "TacklePostWalking"
		| "DropKicking"
		| "BodySlamming"
		| "Blowing"
		| "Smiting"
		| "Ichimonjiing"
		| "Stabbing"
		| "Burning"
		| "JumpSlashing"
		| "Kicking"
		| "Parrying"
		| "Dodging"
		| "DashAttacking"
		| "BreakShotting"
		| "RangedFiring"
		| "Retreating"
		| "Stunned",
	isGuarding: boolean,
	isGunShieldStance: boolean,
	isSprinting: boolean,
	comboStep: number,
	targetComboMax: number,
	isSuddenMidCombo: boolean,
	comboLandedHit: boolean,
	canChainAt: number,
	kickCanChainAt: number,
	slashSkillCancelStartAt: number,
	plannedKickBranch: ("MmaKick" | "SpinKick")?,
	attackEndTime: number,
	retreatEndTime: number,
	slashWindowEndAt: number,
	slashDodgeCancelStartAt: number,
	slashDodgeCancelUntil: number,
	plannedSlashCancelAt: number,
	slashSkillCooldownUntil: number,
	slashSkillSuperArmorEndAt: number,
	tackleCooldownUntil: number,
	tackleEndAt: number,
	tacklePostWalkEndAt: number,
	tackleDirXZ: Vector3,
	tackleWantDropKick: boolean,
	tackleMoveAtt: Attachment?,
	tackleMoveVel: LinearVelocity?,
	dropKickSuperArmorEndAt: number,
	bodySlamCooldownUntil: number,
	blowCooldownUntil: number,
	blowToken: number,
	blowSuperArmorEndAt: number,
	smiteCooldownUntil: number,
	smiteToken: number,
	smiteSuperArmorEndAt: number,
	smiteArc: NpcSmiteArcState?,
	ichimonjiCooldownUntil: number,
	stabCooldownUntil: number,
	burnEndAt: number,
	burnDirXZ: Vector3,
	burnNextTurnAt: number,
	burnMoveAtt: Attachment?,
	burnMoveVel: LinearVelocity?,
	bodySlamThrowing: boolean,
	plannedSkillCancelAt: number,
	plannedRecoilSkillCancelAt: number,
	skillCancelUntil: number,
	jumpSlashPhase: "None" | "Ascending" | "AirSlash" | "Landed",
	jumpSlashStartAt: number,
	jumpSlashApexAt: number,
	jumpSlashHolding: boolean,
	jumpSlashLandedAt: number,
	jumpSlashEndAt: number,
	jumpSlashCooldownUntil: number,
	jumpBoostSpeed: number,
	jumpBoostDirXZ: Vector3,
	jumpBoostAtt: Attachment?,
	jumpBoostVel: LinearVelocity?,
	plannedDashJumpSlashAt: number,
	ammo: number,
	lastShotTime: number,
	rangedIdleTime: number,
	ammoRegenAccum: number,
	barrelIndex: number,
	rangedBurstRemaining: number,
	rangedNextBurstAt: number,
	lastPitchSyncAt: number,
	lastSyncedPitch: number,
	antiRangedTactic: AntiRangedTactic?,
	antiRangedNextSwitchAt: number,
	wasTargetRanged: boolean,
	isRecoilStunned: boolean,
	plannedRecoilCancelAt: number,
	dodgeDirKey: string,
	dodgeStartPos: Vector3,
	dodgeMoveDirXZ: Vector3,
	dodgeEndTime: number,
	dodgeCooldownUntil: number,
	invincibleUntil: number,
	plannedDashAttackAt: number,
	stamina: number,
	isBurnout: boolean,
	lastStaminaConsumeTime: number,
	sprintStaminaTimer: number,
	forcedGuardUntil: number,
	forcedNoGuardUntil: number,
	stunEndTime: number,
	guardStunEndTime: number,
	plannedParryAt: number,
	pendingCounterSlash: boolean,
	pendingFollowupCombo3: boolean,
	pendingSlashSkillBreakShot: boolean,
	pendingAfterSlash2: boolean,
	pendingAfterRecoil: boolean,
	pendingSlash3Guard: ("Guard" | "NoGuard")?,
	playerGuardTime: number,
	playerGuardKickThreshold: number,
	kickCooldownUntil: number,
	nextDecisionAt: number,
	nextMidSuddenAt: number,
	nextDashJumpCheckAt: number,
	nextStrafeSwitchAt: number,
	midWalkNoGuard: boolean,
	farWalkNoGuard: boolean,
	closeWalkNoGuard: boolean,
	sideSprintEndAt: number,
	sideSprintCooldownUntil: number,
	sideSprintDirSign: number,
	sideSprintDepthBias: number,
	strafeSign: number,
	depthBias: number,
	activeLunge: NpcLungeState?,
	heartbeatConn: RBXScriptConnection?,
	dead: boolean,
}

local CombatNpcAI = {}

local hooks: NpcCombatHooks? = nil
local agents: { [Model]: NpcAgent } = {}
local combatEngaged = false

local function randRange(minVal: number, maxVal: number): number
	return minVal + math.random() * (maxVal - minVal)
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
	return nil
end

local function stopNpcLunge(agent: NpcAgent)
	local lunge = agent.activeLunge
	agent.activeLunge = nil

	if lunge then
		if lunge.linearVelocity.Parent then
			lunge.linearVelocity:Destroy()
		end
		if lunge.attachment.Parent then
			lunge.attachment:Destroy()
		end
	end
	if agent.rootPart.Parent then
		for _, child in agent.rootPart:GetChildren() do
			if child.Name == "NpcSlashLungeVelocity" or child.Name == "NpcSlashLungeAttachment" then
				child:Destroy()
			end
		end
		if not agent.rootPart:FindFirstChild("HitKnockbackVelocity") then
			local v = agent.rootPart.AssemblyLinearVelocity
			agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
		end
	end
end

local function enforceNpcStunStop(agent: NpcAgent)
	if agent.activeLunge then
		stopNpcLunge(agent)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
	if agent.rootPart.Parent and not agent.rootPart:FindFirstChild("HitKnockbackVelocity") then
		local v = agent.rootPart.AssemblyLinearVelocity
		if math.abs(v.X) > 0.05 or math.abs(v.Z) > 0.05 then
			agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
		end
	end
end

local function setNpcGunShieldStance(agent: NpcAgent, wantStance: boolean)
	local stanceCfg = CombatConfig.GUN_SHIELD_STANCE
	local stanceTrack = agent.gunShieldStanceTrack
	if agent.isGunShieldStance == wantStance then
		return
	end
	agent.isGunShieldStance = wantStance
	agent.model:SetAttribute("IsGunShieldStance", wantStance)
	if not wantStance then
		agent.lastSyncedPitch = 0
		agent.model:SetAttribute("GunShieldAimPitch", 0)
	end
	if hooks and hooks.setNpcSwordVisible then
		hooks.setNpcSwordVisible(agent.model, not wantStance)
	end
	if stanceTrack then
		if wantStance then
			if not stanceTrack.IsPlaying then
				stanceTrack:Play(stanceCfg.FADE_IN_TIME / FRAME_RATE)
			end
		else
			if stanceTrack.IsPlaying then
				stanceTrack:Stop(stanceCfg.FADE_OUT_TIME / FRAME_RATE)
			end
		end
	end
end

local function setNpcGuard(agent: NpcAgent, wantGuard: boolean)
	if wantGuard and agent.isGunShieldStance then
		setNpcGunShieldStance(agent, false)
	end
	if agent.isGuarding == wantGuard then
		return
	end
	agent.isGuarding = wantGuard
	agent.model:SetAttribute("IsGuarding", wantGuard)
	agent.model:SetAttribute("GuardStartedAt", if wantGuard then os.clock() else 0)

	local guardTrack = agent.guardTrack
	if guardTrack then
		if wantGuard then
			if not guardTrack.IsPlaying then
				guardTrack:Play(CombatConfig.GUARD_FADE_IN_TIME / FRAME_RATE)
			end
		else
			if guardTrack.IsPlaying then
				guardTrack:Stop(CombatConfig.GUARD_FADE_OUT_TIME / FRAME_RATE)
			end
		end
	end
end

local function stopNpcLocomotion(agent: NpcAgent, fadeTime: number?)
	local fade = fadeTime or LOCO_FADE_TIME
	if agent.currentLocoName then
		local track = agent.locomotionTracks[agent.currentLocoName]
		if track and track.IsPlaying then
			track:Stop(fade)
		end
		agent.currentLocoName = nil
		agent.currentLocoSpeed = 0
	end
	if agent.walkTrack and agent.walkTrack.IsPlaying then
		agent.walkTrack:Stop(fade)
	end
	if agent.isSprinting then
		agent.isSprinting = false
		agent.sprintStaminaTimer = 0
		agent.model:SetAttribute("IsSprinting", false)
	end
end

local function setWalkAnimPlaying(agent: NpcAgent, shouldPlay: boolean, speedRatio: number?)
	if not shouldPlay then
		stopNpcLocomotion(agent, 9 / FRAME_RATE)
		return
	end
	local track = agent.walkTrack
	if not track then
		return
	end
	if not track.IsPlaying then
		track:Play(9 / FRAME_RATE)
	end
	track:AdjustSpeed(speedRatio or 1)
end

-- キャラクターの向き基準で 8 方向歩行またはスプリント（RunForward）モーションを自動切替する
local function updateNpcLocomotion(agent: NpcAgent, moveDirWorld: Vector3, faceDirXZ: Vector3, isRunning: boolean, isGuarding: boolean)
	local flatMove = Vector3.new(moveDirWorld.X, 0, moveDirWorld.Z)
	if flatMove.Magnitude <= 0.05 then
		stopNpcLocomotion(agent, LOCO_FADE_TIME)
		return
	end

	local unitMove = flatMove.Unit
	local angle = math.deg(
		math.atan2(unitMove.X, unitMove.Z) - math.atan2(faceDirXZ.X, faceDirXZ.Z)
	)
	angle = (angle + 360) % 360

	local animName: string
	if isRunning then
		animName = "RunForward"
	else
		if angle >= 337.5 or angle < 22.5 then
			animName = "WalkForward"
		elseif angle < 67.5 then
			animName = "WalkForwardRight"
		elseif angle < 112.5 then
			animName = "WalkRight"
		elseif angle < 157.5 then
			animName = "WalkBackwardRight"
		elseif angle < 202.5 then
			animName = "WalkBackward"
		elseif angle < 247.5 then
			animName = "WalkBackwardLeft"
		elseif angle < 292.5 then
			animName = "WalkLeft"
		else
			animName = "WalkForwardLeft"
		end
	end

	local track = agent.locomotionTracks[animName]
	if not track then
		-- 8方向モーション未ロード時は標準歩行へフォールバック
		setWalkAnimPlaying(agent, true, if isRunning then 1.25 elseif isGuarding then 0.55 else 0.95)
		return
	end

	local targetSpeed = if isRunning then MOVE_CFG.RUN_SPEED_COEFFICIENT else MOVE_CFG.BASE_SPEED_COEFFICIENT
	if isGuarding and not isRunning then
		targetSpeed *= CombatConfig.GUARD_SPEED_MULTIPLIER
	end

	if agent.walkTrack and agent.walkTrack.IsPlaying then
		agent.walkTrack:Stop(LOCO_FADE_TIME)
	end

	if agent.currentLocoName ~= animName or not track.IsPlaying then
		if agent.currentLocoName then
			local prev = agent.locomotionTracks[agent.currentLocoName]
			if prev and prev.IsPlaying then
				prev:Stop(LOCO_FADE_TIME)
			end
		end
		agent.currentLocoName = animName
		agent.currentLocoSpeed = targetSpeed
		track:Play(LOCO_FADE_TIME, 1, targetSpeed)
		track:AdjustWeight(1)
	elseif math.abs(agent.currentLocoSpeed - targetSpeed) > 1e-3 then
		agent.currentLocoSpeed = targetSpeed
		track:AdjustSpeed(targetSpeed)
	end
end

-- NPC のスタミナ消費（プレイヤーと同じバーンアウト仕様）
local function consumeNpcStamina(agent: NpcAgent, amount: number, curNow: number)
	local sCfg = CombatConfig.STAMINA_SETTINGS
	agent.lastStaminaConsumeTime = curNow
	agent.stamina = math.max(0, agent.stamina - amount)
	if agent.stamina <= 0 then
		agent.stamina = 0
		agent.isBurnout = true
		agent.model:SetAttribute("IsBurnout", true)
	end
	agent.model:SetAttribute("Stamina", math.floor(agent.stamina))
	if agent.stamina > sCfg.MAX_STAMINA then
		agent.stamina = sCfg.MAX_STAMINA
	end
end

local function updateNpcStamina(agent: NpcAgent, curNow: number, dt: number)
	local sCfg = CombatConfig.STAMINA_SETTINGS
	if not sCfg.REGEN_ENABLED then
		return
	end
	if agent.isBurnout then
		if (curNow - agent.lastStaminaConsumeTime) >= sCfg.BURNOUT_START_DELAY then
			local burnoutRate = sCfg.MAX_STAMINA / math.max(0.1, sCfg.BURNOUT_TOTAL_RECOVERY_TIME - sCfg.BURNOUT_START_DELAY)
			agent.stamina = math.min(sCfg.MAX_STAMINA, agent.stamina + burnoutRate * dt)
			if agent.stamina >= sCfg.MAX_STAMINA then
				agent.stamina = sCfg.MAX_STAMINA
				agent.isBurnout = false
				agent.model:SetAttribute("IsBurnout", false)
			end
			agent.model:SetAttribute("Stamina", math.floor(agent.stamina))
		end
	elseif agent.stamina < sCfg.MAX_STAMINA then
		if (curNow - agent.lastStaminaConsumeTime) >= sCfg.REGEN_DELAY_AFTER_CONSUME then
			agent.stamina = math.min(sCfg.MAX_STAMINA, agent.stamina + sCfg.REGEN_RATE_PER_SECOND * dt)
			agent.model:SetAttribute("Stamina", math.floor(agent.stamina))
		end
	end
end

local function canNpcUseDodge(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isBlowCounterDummy then
		return false
	end
	if agent.isBurnout or agent.stamina <= 0 then
		return false
	end
	if curNow < agent.dodgeCooldownUntil then
		return false
	end
	return true
end

local function stopNpcTackleMove(agent: NpcAgent)
	if agent.tackleMoveVel then
		if agent.tackleMoveVel.Parent then
			agent.tackleMoveVel:Destroy()
		end
		agent.tackleMoveVel = nil
	end
	if agent.tackleMoveAtt then
		if agent.tackleMoveAtt.Parent then
			agent.tackleMoveAtt:Destroy()
		end
		agent.tackleMoveAtt = nil
	end
	if agent.rootPart.Parent then
		local v = agent.rootPart.AssemblyLinearVelocity
		agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
end

local function stopNpcBurnMove(agent: NpcAgent)
	if agent.burnMoveVel and agent.burnMoveVel.Parent then
		agent.burnMoveVel:Destroy()
	end
	agent.burnMoveVel = nil
	if agent.burnMoveAtt and agent.burnMoveAtt.Parent then
		agent.burnMoveAtt:Destroy()
	end
	agent.burnMoveAtt = nil
	if agent.rootPart.Parent then
		local v = agent.rootPart.AssemblyLinearVelocity
		agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
end

local function stopNpcJumpBoost(agent: NpcAgent)
	agent.jumpBoostSpeed = 0
	if agent.jumpBoostVel and agent.jumpBoostVel.Parent then
		agent.jumpBoostVel:Destroy()
	end
	agent.jumpBoostVel = nil
	if agent.jumpBoostAtt and agent.jumpBoostAtt.Parent then
		agent.jumpBoostAtt:Destroy()
	end
	agent.jumpBoostAtt = nil
	if agent.rootPart.Parent then
		local v = agent.rootPart.AssemblyLinearVelocity
		agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
end

local function canNpcUseSlashSkill(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "SlashSkill" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.slashSkillCooldownUntil
end

local function canNpcUseTackle(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "Tackle" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.tackleCooldownUntil
end

local function canNpcUseBodySlam(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "BodySlam" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.bodySlamCooldownUntil
end

local function canNpcUseBlow(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "Blow" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.blowCooldownUntil
end

local function canNpcUseSmite(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "Smite" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.smiteCooldownUntil
end

local function canNpcUseIchimonji(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "Ichimonji" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.ichimonjiCooldownUntil
end

local function canNpcUseStab(agent: NpcAgent, curNow: number): boolean
	if agent.isCounterCombo3Dummy or agent.isPurpleRanged or (agent.assignedSkill ~= "Stab" and agent.assignedSkill ~= "All") then
		return false
	end
	return curNow >= agent.stabCooldownUntil
end

local function isPlayerTargetInRangedMode(targetChar: Model): boolean
	return targetChar:GetAttribute("IsRangedMode") == true
		or targetChar:GetAttribute("IsGunShieldStance") == true
end

local function updateNpcAmmo(agent: NpcAgent, dt: number, isRangedActive: boolean)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local maxAmmo = rangedCfg.MAX_AMMO
	local regenDelaySec = rangedCfg.AMMO_REGEN_DELAY / FRAME_RATE
	local regenIntervalSec = rangedCfg.AMMO_REGEN_INTERVAL / FRAME_RATE

	if isRangedActive and agent.ammo < maxAmmo then
		agent.rangedIdleTime += dt
		if agent.rangedIdleTime >= regenDelaySec then
			agent.ammoRegenAccum += dt
			while agent.ammoRegenAccum >= regenIntervalSec and agent.ammo < maxAmmo do
				agent.ammoRegenAccum -= regenIntervalSec
				agent.ammo += 1
			end
			if agent.ammo >= maxAmmo then
				agent.ammo = maxAmmo
				agent.rangedIdleTime = 0
				agent.ammoRegenAccum = 0
			end
		end
	elseif not isRangedActive and agent.ammo < maxAmmo then
		-- 非射撃戦術中も一定時間経過後は緩やかに補給し、次回射撃戦術での弾切れ固定を防ぐ
		agent.rangedIdleTime += dt
		if agent.rangedIdleTime >= (regenDelaySec * 2) then
			agent.ammoRegenAccum += dt
			while agent.ammoRegenAccum >= regenIntervalSec and agent.ammo < maxAmmo do
				agent.ammoRegenAccum -= regenIntervalSec
				agent.ammo += 1
			end
		end
	end
end

-- 敵 NPC のガンシールド左右 2 連銃口位置を交互に算出する
local function computeNpcMuzzlePosition(agent: NpcAgent): Vector3
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local shieldObj = agent.model:FindFirstChild("EquippedMedievalShield")
	local shieldPart: BasePart? = nil
	local offsets = rangedCfg.BARREL_LOCAL_OFFSETS

	if shieldObj then
		if shieldObj:IsA("BasePart") then
			shieldPart = shieldObj
		elseif shieldObj:IsA("Model") then
			local found = shieldObj:FindFirstChild("MedievalShield")
				or shieldObj.PrimaryPart
				or shieldObj:FindFirstChildWhichIsA("BasePart", true)
			if found and found:IsA("BasePart") then
				shieldPart = found
			end
		end
	end

	if shieldPart and #offsets > 0 then
		local idx = ((agent.barrelIndex - 1) % #offsets) + 1
		agent.barrelIndex = (idx % #offsets) + 1
		local worldPos: Vector3 = shieldPart.CFrame:PointToWorldSpace(offsets[idx])
		return worldPos
	end

	local fallbackPos: Vector3 = agent.rootPart.CFrame:PointToWorldSpace(rangedCfg.FALLBACK_MUZZLE_OFFSET)
	return fallbackPos
end

-- 敵 NPC のガンシールド構え時、ターゲットとの高低差に応じた上半身ピッチ角を同期する
local function updateNpcGunShieldAimPitch(agent: NpcAgent, targetRoot: BasePart, curNow: number)
	local stanceCfg = CombatConfig.GUN_SHIELD_STANCE
	local syncIntervalSec = stanceCfg.PITCH_SYNC_INTERVAL_FRAMES / FRAME_RATE
	local diff = targetRoot.Position - agent.rootPart.Position
	local horiz = math.max(1e-3, Vector3.new(diff.X, 0, diff.Z).Magnitude)
	local rawPitch = math.atan2(diff.Y, horiz)
	local maxUp = math.rad(stanceCfg.MAX_PITCH_UP_DEG)
	local maxDown = math.rad(stanceCfg.MAX_PITCH_DOWN_DEG)
	local targetPitch = math.clamp(rawPitch * stanceCfg.PITCH_FOLLOW_MULTIPLIER, -maxDown, maxUp)

	if (curNow - agent.lastPitchSyncAt) >= syncIntervalSec and math.abs(targetPitch - agent.lastSyncedPitch) >= 0.015 then
		agent.lastPitchSyncAt = curNow
		agent.lastSyncedPitch = targetPitch
		agent.model:SetAttribute("GunShieldAimPitch", targetPitch)
	end
end

-- 敵 NPC の射撃方向を算出する（距離に依存せず命中率約 30% になるよう当たり弾とシルエット外し弾を振り分け）
local function computeNpcAimShotDirection(agent: NpcAgent, muzzlePos: Vector3, targetChar: Model, targetRoot: BasePart): Vector3
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local aimPart: BasePart = targetRoot
	local isHitRoll = (math.random() < aiCfg.RANGED_HIT_CHANCE)
	local aimPos: Vector3
	local toAim: Vector3
	local baseDir: Vector3

	if isHitRoll then
		if math.random() < 0.18 then
			local head = targetChar:FindFirstChild("Head")
			if head and head:IsA("BasePart") then
				aimPart = head
			end
		else
			local torso = targetChar:FindFirstChild("Torso") or targetChar:FindFirstChild("UpperTorso")
			if torso and torso:IsA("BasePart") then
				aimPart = torso
			end
		end
		local jitter = Vector3.new(
			randRange(-aiCfg.RANGED_AIM_JITTER_RADIUS, aiCfg.RANGED_AIM_JITTER_RADIUS),
			randRange(-aiCfg.RANGED_AIM_JITTER_RADIUS, aiCfg.RANGED_AIM_JITTER_RADIUS),
			randRange(-aiCfg.RANGED_AIM_JITTER_RADIUS, aiCfg.RANGED_AIM_JITTER_RADIUS)
		)
		aimPos = aimPart.Position + jitter
	else
		local rawVec = targetRoot.Position - muzzlePos
		local fwd = if rawVec.Magnitude > 1e-4 then rawVec.Unit else agent.rootPart.CFrame.LookVector
		local worldUp = Vector3.new(0, 1, 0)
		local side = fwd:Cross(worldUp)
		if side.Magnitude <= 1e-4 then
			side = Vector3.new(1, 0, 0)
		else
			side = side.Unit
		end
		local up = side:Cross(fwd).Unit
		local missRadius = randRange(aiCfg.RANGED_MISS_OFFSET_MIN, aiCfg.RANGED_MISS_OFFSET_MAX)
		local angle = math.random() * math.pi * 2
		local verticalOffset = math.sin(angle) * missRadius
		if verticalOffset < -1.2 then
			verticalOffset = math.abs(verticalOffset) * 0.65
		end
		aimPos = targetRoot.Position + side * (math.cos(angle) * missRadius) + up * verticalOffset
	end

	toAim = aimPos - muzzlePos
	baseDir = if toAim.Magnitude > 1e-4 then toAim.Unit else agent.rootPart.CFrame.LookVector
	return baseDir
end

-- 対射撃モード 5 戦術をランダム抽選する（CT 中／ドッジ不可の戦術は自動除外）
local function pickAntiRangedTactic(agent: NpcAgent, curNow: number): AntiRangedTactic
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local candidates: { AntiRangedTactic } = {
		"GuardAdvance",
		"GunShieldFire",
		"ClassicBehavior",
	}
	if canNpcUseSlashSkill(agent, curNow) then
		table.insert(candidates, "RushSlashSkill" :: AntiRangedTactic)
	end
	if canNpcUseSmite(agent, curNow) then
		table.insert(candidates, "RushSmite" :: AntiRangedTactic)
	end
	if canNpcUseTackle(agent, curNow) then
		table.insert(candidates, "RushTackle" :: AntiRangedTactic)
	end
	if canNpcUseDodge(agent, curNow) then
		table.insert(candidates, "RushDashAttack" :: AntiRangedTactic)
	end

	local filtered: { AntiRangedTactic } = {}
	if agent.antiRangedTactic ~= nil and #candidates > 1 then
		for _, tactic in candidates do
			if tactic ~= agent.antiRangedTactic then
				table.insert(filtered, tactic)
			end
		end
	end
	local pool = if #filtered > 0 then filtered else candidates
	local chosen = pool[math.random(1, #pool)]

	agent.antiRangedTactic = chosen
	agent.antiRangedNextSwitchAt = curNow + randRange(aiCfg.ANTI_RANGED_REDECIDE_MIN, aiCfg.ANTI_RANGED_REDECIDE_MAX) / FRAME_RATE
	if chosen == "GunShieldFire" then
		agent.rangedBurstRemaining = math.random(aiCfg.RANGED_BURST_SHOTS_MIN, aiCfg.RANGED_BURST_SHOTS_MAX)
		agent.rangedNextBurstAt = curNow + 10 / FRAME_RATE
	end
	return chosen
end

local function findNearestPlayerTarget(agent: NpcAgent): (Model?, BasePart?, number)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local myPos = agent.rootPart.Position
	local bestChar: Model? = nil
	local bestRoot: BasePart? = nil
	local bestDist = math.huge

	for _, player in Players:GetPlayers() do
		if player:GetAttribute("IsLoggedIn") ~= true then
			continue
		end
		local char = player.Character
		if not char or not char.Parent then
			continue
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		local root = char:FindFirstChild("HumanoidRootPart")
		if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
			continue
		end
		local diff = Vector3.new(root.Position.X - myPos.X, 0, root.Position.Z - myPos.Z)
		local dist = diff.Magnitude
		local maxRange: number
		if agent.isKingBoss then
			maxRange = if agent.isActivated then CombatConfig.THREE_LANE_MATCH.KING_CHASE_RANGE else 0
		elseif agent.isMapEnemy then
			maxRange = if agent.isActivated
				then CombatConfig.THREE_LANE_MATCH.ACTIVATED_CHASE_RANGE
				else CombatConfig.THREE_LANE_MATCH.TOWER_AGGRO_RANGE
		else
			maxRange = if isPlayerTargetInRangedMode(char) or agent.isActivated or agent.isPurpleRanged
				then math.max(aiCfg.DETECT_RANGE, aiCfg.RANGED_DETECT_RANGE)
				else aiCfg.DETECT_RANGE
		end
		if dist <= maxRange and dist < bestDist then
			bestDist = dist
			bestChar = char
			bestRoot = root
		end
	end

	return bestChar, bestRoot, bestDist
end

-- NPC の前進時にもプレイヤーを通り抜けないよう距離クランプを適用する
local function clampNpcLungeStep(agent: NpcAgent, dirXZ: Vector3, desiredStep: number, targetRoot: BasePart?): number
	local contactCfg = CombatConfig.LUNGE_CONTACT_SETTINGS
	if not contactCfg.ENABLE_TARGET_STOPPER or desiredStep <= 0 or not targetRoot or not targetRoot.Parent then
		return desiredStep
	end

	local stopDist = contactCfg.STOP_DISTANCE
	local stopDistSq = stopDist * stopDist
	local myPos = agent.rootPart.Position
	local toTarget = Vector3.new(targetRoot.Position.X - myPos.X, 0, targetRoot.Position.Z - myPos.Z)
	local dist = toTarget.Magnitude
	if dist <= 1e-4 then
		return 0
	end
	if (toTarget / dist):Dot(dirXZ) < contactCfg.STOP_CONE_DOT then
		return desiredStep
	end
	if dist <= stopDist then
		return 0
	end

	local along = toTarget:Dot(dirXZ)
	local perpSq = math.max(0, dist * dist - along * along)
	if perpSq < stopDistSq then
		local maxStep = math.max(0, along - math.sqrt(stopDistSq - perpSq))
		return math.min(desiredStep, maxStep)
	end
	return desiredStep
end

local function startNpcLungeCustom(
	agent: NpcAgent,
	dirXZ: Vector3,
	now: number,
	startDelay: number,
	lungeDuration: number,
	lockDuration: number,
	totalDistance: number,
	easingStyle: Enum.EasingStyle,
	easingDirection: Enum.EasingDirection,
	skipTargetStopper: boolean?,
	isSkillLunge: boolean?
)
	stopNpcLunge(agent)

	local att = Instance.new("Attachment")
	att.Name = "NpcSlashLungeAttachment"
	att.Parent = agent.rootPart

	local lv = Instance.new("LinearVelocity")
	lv.Name = "NpcSlashLungeVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.zero
	lv.Parent = agent.rootPart

	agent.activeLunge = {
		startTime = now,
		startDelay = startDelay,
		lungeDuration = lungeDuration,
		lockDuration = lockDuration,
		totalDistance = totalDistance,
		easingStyle = easingStyle,
		easingDirection = easingDirection,
		directionXZ = dirXZ,
		skipTargetStopper = skipTargetStopper == true,
		isSkillLunge = isSkillLunge == true,
		stoppedOnContact = false,
		prevProgress = 0,
		attachment = att,
		linearVelocity = lv,
	}
end

local function updateNpcLunge(agent: NpcAgent, curNow: number, dt: number, targetRoot: BasePart?)
	local lunge = agent.activeLunge
	if not lunge then
		return
	end
	local elapsed = curNow - lunge.startTime
	if elapsed >= lunge.lockDuration then
		stopNpcLunge(agent)
		return
	end
	if agent.state == "Dodging" and agent.rootPart.Parent then
		local curVel = agent.rootPart.AssemblyLinearVelocity
		if curVel.Y > 0 then
			agent.rootPart.AssemblyLinearVelocity = Vector3.new(curVel.X, 0, curVel.Z)
		end
	end
	if lunge.stoppedOnContact or elapsed < lunge.startDelay or lunge.lungeDuration <= 0 or lunge.totalDistance <= 0 then
		lunge.linearVelocity.PlaneVelocity = Vector2.zero
		return
	end

	local lungeElapsed = elapsed - lunge.startDelay
	local safeDt = math.max(dt, 1 / 240)
	if lungeElapsed >= lunge.lungeDuration then
		if lunge.prevProgress < 1 then
			local remaining = 1 - lunge.prevProgress
			lunge.prevProgress = 1
			local rawDist = lunge.totalDistance * remaining
			local stepDist = if lunge.skipTargetStopper
				then rawDist
				else clampNpcLungeStep(agent, lunge.directionXZ, rawDist, targetRoot)
			if agent.state == "Dodging" and not lunge.skipTargetStopper and stepDist < rawDist - 1e-4 then
				lunge.stoppedOnContact = true
			end
			local v = lunge.directionXZ * (stepDist / safeDt)
			lunge.linearVelocity.PlaneVelocity = Vector2.new(v.X, v.Z)
		else
			lunge.linearVelocity.PlaneVelocity = Vector2.zero
		end
	else
		local alpha = math.clamp(lungeElapsed / lunge.lungeDuration, 0, 1)
		local eased = TweenService:GetValue(alpha, lunge.easingStyle, lunge.easingDirection)
		local deltaProg = eased - lunge.prevProgress
		lunge.prevProgress = eased
		local rawDist = lunge.totalDistance * deltaProg
		local stepDist = if lunge.skipTargetStopper
			then rawDist
			else clampNpcLungeStep(agent, lunge.directionXZ, rawDist, targetRoot)
		if agent.state == "Dodging" and not lunge.skipTargetStopper and stepDist < rawDist - 1e-4 then
			lunge.stoppedOnContact = true
		end
		local v = lunge.directionXZ * (stepDist / safeDt)
		lunge.linearVelocity.PlaneVelocity = Vector2.new(v.X, v.Z)
	end
end

local function startNpcSlashStep(agent: NpcAgent, step: number, faceDirXZ: Vector3, now: number, isSuddenMid: boolean?)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	setWalkAnimPlaying(agent, false)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	if step == 1 then
		agent.comboLandedHit = false
		agent.isSuddenMidCombo = (isSuddenMid == true)
	end

	local cfg = CombatConfig.getAttackConfig(step)
	local hitCfg = CombatConfig.getHitboxConfig(cfg.HIT_KEY)
	local lockDuration = CombatConfig.getMoveLockDuration(step)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local graceFrames = CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES

	agent.attackToken += 1
	local token = agent.attackToken
	agent.state = "Slashing"
	agent.comboStep = step
	agent.canChainAt = now + CombatConfig.getComboCancelTime(step) / FRAME_RATE
	agent.kickCanChainAt = now + CombatConfig.getKickCancelTime(step) / FRAME_RATE
	agent.slashSkillCancelStartAt = now + CombatConfig.getSkillCancelTime(step) / FRAME_RATE
	agent.plannedKickBranch = nil
	agent.attackEndTime = now + lockDuration
	agent.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
	agent.slashDodgeCancelStartAt = now + hitCfg.ACTIVE_START / FRAME_RATE
	agent.slashDodgeCancelUntil = now + (hitCfg.ACTIVE_END + graceFrames) / FRAME_RATE
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	-- 通常3連撃の最終段予定なら、一定確率で判定終了直後のダッシュキャンセルを予約する
	if not agent.isCounterCombo3Dummy and step >= agent.targetComboMax and canNpcUseDodge(agent, now) then
		if math.random() < aiCfg.SLASH_DASH_CANCEL_CHANCE then
			agent.plannedSlashCancelAt = now + (hitCfg.ACTIVE_END + randRange(1, graceFrames)) / FRAME_RATE
		end
	end
	agent.model:SetAttribute("IsSlashing", true)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", step)

	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(CombatConfig.SLASH_FADE_TIME / FRAME_RATE)
	end
	local track = agent.slashTracks[step]
	if track then
		track:Play(CombatConfig.SLASH_FADE_TIME / FRAME_RATE, 1, 1)
		agent.activeAttackTrack = track
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		cfg.LUNGE_START_DELAY / FRAME_RATE,
		CombatConfig.getLungeDuration(step),
		lockDuration,
		cfg.LUNGE_DISTANCE,
		cfg.LUNGE_EASING_STYLE,
		cfg.LUNGE_EASING_DIRECTION
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, cfg.HIT_KEY, token)
		hooks.broadcastNpcSlash(agent.model, step)
	end
end

local function startNpcKick(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	setWalkAnimPlaying(agent, false)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	local kickCfg = CombatConfig.KICK_ATTACK
	local lockDuration = CombatConfig.getKickMoveLockDuration()
	local aiCfg = CombatConfig.NPC_AI_SETTINGS

	agent.attackToken += 1
	local token = agent.attackToken
	agent.state = "Kicking"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.pendingFollowupCombo3 = false
	agent.attackEndTime = now + lockDuration
	agent.kickCooldownUntil = now + lockDuration + aiCfg.KICK_COOLDOWN / FRAME_RATE
	agent.playerGuardTime = 0
	agent.playerGuardKickThreshold = randRange(aiCfg.PLAYER_GUARD_KICK_DELAY_MIN, aiCfg.PLAYER_GUARD_KICK_DELAY_MAX) / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", true)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)

	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(kickCfg.FADE_TIME / FRAME_RATE)
	end
	if agent.kickTrack then
		agent.kickTrack:Play(kickCfg.FADE_TIME / FRAME_RATE, 1, 1)
		agent.activeAttackTrack = agent.kickTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		kickCfg.LUNGE_START_DELAY / FRAME_RATE,
		CombatConfig.getKickLungeDuration(),
		lockDuration,
		kickCfg.LUNGE_DISTANCE,
		kickCfg.LUNGE_EASING_STYLE,
		kickCfg.LUNGE_EASING_DIRECTION
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, kickCfg.HIT_KEY, token)
	end
end

-- ジャストガード成功後 5F 以内に発動する NPC パリィ（ガード不能・ひるみ付与・剣撃モーション中にもヒット可能）
local function startNpcParry(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local parryCfg = CombatConfig.PARRY_ATTACK
	local speed = if parryCfg.PLAYBACK_SPEED > 0 then parryCfg.PLAYBACK_SPEED else 1
	local lockDuration = CombatConfig.getParryMoveLockDuration()
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	setWalkAnimPlaying(agent, false)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.guardStunEndTime = 0
	agent.plannedParryAt = 0
	agent.pendingCounterSlash = false
	agent.forcedGuardUntil = 0
	agent.state = "Parrying"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.pendingFollowupCombo3 = false
	agent.attackEndTime = now + lockDuration

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", true)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)

	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(parryCfg.FADE_TIME / FRAME_RATE)
	end
	if agent.parryTrack then
		agent.parryTrack:Play(parryCfg.FADE_TIME / FRAME_RATE, 1, speed)
		agent.parryTrack:AdjustSpeed(speed)
		agent.activeAttackTrack = agent.parryTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		parryCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
		CombatConfig.getParryLungeDuration(),
		lockDuration,
		parryCfg.LUNGE_DISTANCE,
		parryCfg.LUNGE_EASING_STYLE,
		parryCfg.LUNGE_EASING_DIRECTION
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, parryCfg.HIT_KEY, token, parryCfg.PLAYBACK_SPEED)
	end
end

-- コンボ2段目派生：回転蹴り（1.5x再生・ガード崩し＆ひるみ）
local function startNpcMmaKick(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local mmaCfg = CombatConfig.MMA_KICK_ATTACK
	local speed = if mmaCfg.PLAYBACK_SPEED > 0 then mmaCfg.PLAYBACK_SPEED else 1
	local lockDuration = CombatConfig.getMmaKickMoveLockDuration()
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, 6 / FRAME_RATE)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.state = "Kicking"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.pendingFollowupCombo3 = false
	agent.attackEndTime = now + lockDuration
	agent.kickCooldownUntil = now + lockDuration + aiCfg.KICK_COOLDOWN / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", true)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(mmaCfg.FADE_TIME / FRAME_RATE)
	end
	if agent.mmaKickTrack then
		agent.mmaKickTrack:Play(mmaCfg.FADE_TIME / FRAME_RATE, 1, speed)
		agent.mmaKickTrack:AdjustSpeed(speed)
		agent.activeAttackTrack = agent.mmaKickTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		mmaCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
		CombatConfig.getMmaKickLungeDuration(),
		lockDuration,
		mmaCfg.LUNGE_DISTANCE,
		mmaCfg.LUNGE_EASING_STYLE,
		mmaCfg.LUNGE_EASING_DIRECTION,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, mmaCfg.HIT_KEY, token, speed)
	end
end

-- コンボ3段目派生：飛び回し蹴り（2.5x再生・ガード崩し＆ひるみ）
local function startNpcSpinKick(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local spinCfg = CombatConfig.SPIN_KICK_ATTACK
	local speed = if spinCfg.PLAYBACK_SPEED > 0 then spinCfg.PLAYBACK_SPEED else 1
	local lockDuration = CombatConfig.getSpinKickMoveLockDuration()
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, 6 / FRAME_RATE)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.state = "Kicking"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.pendingFollowupCombo3 = false
	agent.attackEndTime = now + lockDuration
	agent.kickCooldownUntil = now + lockDuration + aiCfg.KICK_COOLDOWN / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", true)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(spinCfg.FADE_TIME / FRAME_RATE)
	end
	if agent.spinKickTrack then
		agent.spinKickTrack:Play(spinCfg.FADE_TIME / FRAME_RATE, 1, speed)
		agent.spinKickTrack:AdjustSpeed(speed)
		agent.activeAttackTrack = agent.spinKickTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		spinCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
		CombatConfig.getSpinKickLungeDuration(),
		lockDuration,
		spinCfg.LUNGE_DISTANCE,
		spinCfg.LUNGE_EASING_STYLE,
		spinCfg.LUNGE_EASING_DIRECTION,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, spinCfg.HIT_KEY, token, speed)
	end
end

-- ブレイクショット（回転袈裟斬り・100ダメージ・ガード不能・無敵貫通・12スタッド仰向けふっとび）
local function startNpcBreakShot(agent: NpcAgent, targetChar: Model, targetRoot: BasePart, faceDirXZ: Vector3, now: number)
	local breakCfg = CombatConfig.BREAK_SHOT
	local hitCfg = CombatConfig.getHitboxConfig(breakCfg.HIT_KEY)
	local duration = breakCfg.DURATION / FRAME_RATE
	local dist = (Vector3.new(targetRoot.Position.X - agent.rootPart.Position.X, 0, targetRoot.Position.Z - agent.rootPart.Position.Z)).Magnitude
	local lungeDistance = math.max(0, dist - breakCfg.LUNGE_STOP_DISTANCE)
	local lungeDuration = if breakCfg.LUNGE_SPEED > 0 and lungeDistance > 0 then lungeDistance / breakCfg.LUNGE_SPEED else 0
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, 5 / FRAME_RATE)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	if hooks and hooks.consumeHeartbreak then
		hooks.consumeHeartbreak(targetChar)
	end
	if hooks and hooks.holdTargetForBreakShot then
		hooks.holdTargetForBreakShot(targetChar, hitCfg.ACTIVE_END / FRAME_RATE)
	end

	agent.attackToken += 1
	token = agent.attackToken
	agent.state = "BreakShotting"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingFollowupCombo3 = false
	agent.pendingSlashSkillBreakShot = false
	agent.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.attackEndTime = now + duration

	agent.model:SetAttribute("IsSlashing", true)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(breakCfg.FADE_TIME / FRAME_RATE)
	end
	if agent.breakShotTrack then
		agent.breakShotTrack:Play(breakCfg.FADE_TIME / FRAME_RATE, 1, 1)
		agent.breakShotTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.breakShotTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		breakCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration,
		duration,
		lungeDistance,
		breakCfg.LUNGE_EASING_STYLE,
		breakCfg.LUNGE_EASING_DIRECTION,
		false
	)

	if hooks then
		if hooks.startNpcBreakShotHitbox then
			hooks.startNpcBreakShotHitbox(agent.model, targetChar, token)
		else
			hooks.startNpcHitbox(agent.model, breakCfg.HIT_KEY, token)
		end
		if hooks.broadcastNpcBreakShot then
			hooks.broadcastNpcBreakShot(agent.model)
		end
	end
end

-- 格闘スキル「スラッシュ」（通常14F／キャンセル時20F 溜め → 24 スタッド高速突進斬り 1.0x・40ダメージ・ひるみ付与・CT 900F）
local function startNpcSlashSkill(agent: NpcAgent, faceDirXZ: Vector3, now: number, isCancel: boolean?)
	local skillCfg = CombatConfig.SLASH_SKILL
	local hitCfg = CombatConfig.getHitboxConfig(skillCfg.HIT_KEY)
	local cancelFlag = (isCancel == true)
	local timing = CombatConfig.getSlashSkillTiming(cancelFlag)
	local lockDuration = CombatConfig.getSlashSkillMoveLockDuration(cancelFlag)
	local lungeDuration = CombatConfig.getSlashSkillLungeDuration()
	local windupSec = timing.windupFrames / FRAME_RATE
	local fadeTime = skillCfg.FADE_TIME / FRAME_RATE
	local token: number
	local mySkillToken: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.slashSkillToken += 1
	mySkillToken = agent.slashSkillToken
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.stunEndTime = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.state = "SlashSkilling"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingFollowupCombo3 = false
	agent.pendingSlashSkillBreakShot = false
	agent.slashWindowEndAt = now + timing.activeEndFrames / FRAME_RATE
	agent.attackEndTime = now + lockDuration
	agent.slashSkillCooldownUntil = now + skillCfg.COOLDOWN / FRAME_RATE
	agent.slashSkillSuperArmorEndAt = now + timing.activeStartFrames / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", true)
	agent.model:SetAttribute("IsSlashSkilling", true)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", true)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if agent.slashSkillTrack then
		agent.slashSkillTrack:Play(fadeTime, 1, timing.windupPlaybackSpeed)
		agent.slashSkillTrack:AdjustSpeed(timing.windupPlaybackSpeed)
		agent.activeAttackTrack = agent.slashSkillTrack
		task.delay(windupSec, function()
			if
				not agent.dead
				and agent.slashSkillToken == mySkillToken
				and agent.state == "SlashSkilling"
				and agent.slashSkillTrack
				and agent.slashSkillTrack.IsPlaying
			then
				agent.slashSkillTrack:AdjustSpeed(skillCfg.SLASH_PLAYBACK_SPEED)
			end
		end)
	end

	-- 攻撃判定発生（通常14F／キャンセル20F）到達でスラッシュのスーパーアーマーを解除する
	task.delay(timing.activeStartFrames / FRAME_RATE, function()
		if not agent.dead and agent.attackToken == token and agent.slashSkillToken == mySkillToken then
			agent.slashSkillSuperArmorEndAt = 0
			if agent.model.Parent then
				agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
			end
		end
	end)

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		timing.lungeStartDelayFrames / FRAME_RATE,
		lungeDuration,
		lockDuration,
		skillCfg.LUNGE_DISTANCE,
		skillCfg.LUNGE_EASING_STYLE,
		skillCfg.LUNGE_EASING_DIRECTION,
		false,
		true
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, skillCfg.HIT_KEY, token, 1, timing.activeStartFrames - hitCfg.ACTIVE_START)
		if hooks.broadcastNpcSlashSkill then
			hooks.broadcastNpcSlashSkill(agent.model, cancelFlag)
		end
	end
end

-- 格闘スキル「ブロウ」（パリィモーション流用・発動中シールド非表示・16F発生・0F〜32Fスーパーアーマー被ダメ40%・50ダメージ・36スタッド吹っ飛び・CT 900F）
local function startNpcBlow(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local blowCfg = CombatConfig.BLOW_SKILL
	local lockDuration = CombatConfig.getBlowMoveLockDuration()
	local lungeDuration = CombatConfig.getBlowLungeDuration()
	local fadeTime = blowCfg.FADE_TIME / FRAME_RATE
	local token: number
	local myBlowToken: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.blowToken += 1
	myBlowToken = agent.blowToken
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.stunEndTime = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.state = "Blowing"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingFollowupCombo3 = false
	agent.slashWindowEndAt = 0
	agent.attackEndTime = now + lockDuration
	agent.blowCooldownUntil = now + blowCfg.COOLDOWN / FRAME_RATE
	agent.blowSuperArmorEndAt = now + blowCfg.SUPER_ARMOR_END_FRAME / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", true)
	agent.model:SetAttribute("IsBlowSuperArmor", true)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if hooks and hooks.setNpcShieldVisible then
		hooks.setNpcShieldVisible(agent.model, false)
	end

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if agent.parryTrack then
		agent.parryTrack:Play(fadeTime, 1, blowCfg.ACTIVE_PLAYBACK_SPEED)
		agent.parryTrack:AdjustSpeed(blowCfg.ACTIVE_PLAYBACK_SPEED)
		agent.activeAttackTrack = agent.parryTrack
		task.delay(blowCfg.RECOVERY_START_FRAME / FRAME_RATE, function()
			if
				not agent.dead
				and agent.blowToken == myBlowToken
				and agent.state == "Blowing"
				and agent.parryTrack
				and agent.parryTrack.IsPlaying
			then
				agent.parryTrack:AdjustSpeed(blowCfg.RECOVERY_PLAYBACK_SPEED)
			end
		end)
	end

	-- 攻撃判定終了（32F = SUPER_ARMOR_END_FRAME）到達でブロウのスーパーアーマーを解除する
	task.delay(blowCfg.SUPER_ARMOR_END_FRAME / FRAME_RATE, function()
		if not agent.dead and agent.attackToken == token and agent.blowToken == myBlowToken then
			agent.blowSuperArmorEndAt = 0
			if agent.model.Parent then
				agent.model:SetAttribute("IsBlowSuperArmor", false)
			end
		end
	end)

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		blowCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration,
		lockDuration,
		blowCfg.LUNGE_DISTANCE,
		blowCfg.LUNGE_EASING_STYLE,
		blowCfg.LUNGE_EASING_DIRECTION,
		false,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, blowCfg.HIT_KEY, token)
		if hooks.broadcastNpcBlow then
			hooks.broadcastNpcBlow(agent.model)
		end
	end
end

-- スマイト跳躍軌道の物理拘束を確実に解放する
local function finishNpcSmiteArc(agent: NpcAgent, snapToLanding: boolean)
	local arc = agent.smiteArc
	if not arc then
		return
	end
	agent.smiteArc = nil
	if agent.rootPart.Parent then
		if snapToLanding then
			agent.rootPart.CFrame = CFrame.lookAt(arc.endPos, arc.endPos + arc.fwdUnit)
		end
		if arc.anchoredActive then
			agent.rootPart.Anchored = arc.prevAnchored
		end
		agent.rootPart.AssemblyLinearVelocity = Vector3.zero
		agent.rootPart.AssemblyAngularVelocity = Vector3.zero
	end
	if agent.alignOrientation.Parent then
		agent.alignOrientation.Enabled = true
	end
end

-- NPC 用スマイト着地地点レイキャスト（壁めり込み防止＆地形起伏追従）
local function computeNpcSmiteLandingPosition(agent: NpcAgent, startPos: Vector3, fwdUnit: Vector3): Vector3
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
	if not table.find(filterList, agent.model) then
		table.insert(filterList, agent.model)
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

-- 格闘スキル「スマイト」（22F離陸→50F最高点→62F前方10スタッド着地衝撃波・22F〜62Fスーパーアーマー被ダメ50%・60ダメージ・CT 900F）
local function startNpcSmite(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local smiteCfg = CombatConfig.SMITE_SKILL
	local lockDuration = CombatConfig.getSmiteMoveLockDuration()
	local fadeTime = smiteCfg.FADE_TIME / FRAME_RATE
	local startPos = agent.rootPart.Position
	local endPos = computeNpcSmiteLandingPosition(agent, startPos, faceDirXZ)

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcBurnMove(agent)
	stopNpcJumpBoost(agent)
	finishNpcSmiteArc(agent, false)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	agent.smiteToken += 1
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.stunEndTime = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.state = "Smiting"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingFollowupCombo3 = false
	agent.slashWindowEndAt = 0
	agent.attackEndTime = now + lockDuration
	agent.smiteCooldownUntil = now + smiteCfg.COOLDOWN / FRAME_RATE
	agent.smiteSuperArmorEndAt = 0 -- 0F〜22F 地上溜めはスーパーアーマーなし

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", false)
	agent.model:SetAttribute("IsBlowSuperArmor", false)
	agent.model:SetAttribute("IsSmiting", true)
	agent.model:SetAttribute("IsSmiteSuperArmor", false)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)
	agent.rootPart.AssemblyLinearVelocity = Vector3.zero
	agent.rootPart.AssemblyAngularVelocity = Vector3.zero

	agent.smiteArc = {
		startTime = now,
		startPos = startPos,
		endPos = endPos,
		fwdUnit = faceDirXZ,
		takeoffDelay = smiteCfg.TAKEOFF_FRAME / FRAME_RATE,
		apexDelay = smiteCfg.APEX_FRAME / FRAME_RATE,
		impactDelay = smiteCfg.IMPACT_FRAME / FRAME_RATE,
		peakHeight = smiteCfg.PEAK_HEIGHT,
		anchoredActive = false,
		prevAnchored = agent.rootPart.Anchored,
		impactTriggered = false,
		superArmorApplied = false,
	}

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if agent.smiteTrack then
		agent.smiteTrack:Play(fadeTime, 1, 1)
		agent.smiteTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.smiteTrack
	end

	if hooks and hooks.broadcastNpcSmite then
		hooks.broadcastNpcSmite(agent.model)
	end
end

-- 格闘スキル「一文字斬り」（25F発生・15F〜26Fで4スタッド前進・15F〜36F剣炎エフェクト・50ダメージ・大やられ35F・SAなし・CT 900F）
local function startNpcIchimonji(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local ichiCfg = CombatConfig.ICHIMONJI_SKILL
	local lockDuration = CombatConfig.getIchimonjiMoveLockDuration()
	local lungeDuration = CombatConfig.getIchimonjiLungeDuration()
	local fadeTime = ichiCfg.FADE_TIME / FRAME_RATE
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.stunEndTime = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.state = "Ichimonjiing"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingFollowupCombo3 = false
	agent.slashWindowEndAt = 0
	agent.attackEndTime = now + lockDuration
	agent.ichimonjiCooldownUntil = now + ichiCfg.COOLDOWN / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", false)
	agent.model:SetAttribute("IsBlowSuperArmor", false)
	agent.model:SetAttribute("IsSmiting", false)
	agent.model:SetAttribute("IsSmiteSuperArmor", false)
	agent.model:SetAttribute("IsIchimonjiing", true)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if agent.ichimonjiTrack then
		agent.ichimonjiTrack:Play(fadeTime, 1, 1)
		agent.ichimonjiTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.ichimonjiTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		ichiCfg.LUNGE_START_DELAY / FRAME_RATE,
		lungeDuration,
		lockDuration,
		ichiCfg.LUNGE_DISTANCE,
		ichiCfg.LUNGE_EASING_STYLE,
		ichiCfg.LUNGE_EASING_DIRECTION,
		false,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, ichiCfg.HIT_KEY, token)
		if hooks.broadcastNpcIchimonji then
			hooks.broadcastNpcIchimonji(agent.model)
		end
	end
end

-- 格闘スキル「スタブ」（高速突進突き・ヒット時のけぞり＋CT 900F）
local function startNpcStab(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local stabCfg = CombatConfig.STAB_SKILL
	local lockDuration = CombatConfig.getStabMoveLockDuration()
	local fadeTime = stabCfg.FADE_TIME / FRAME_RATE
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.stunEndTime = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.state = "Stabbing"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingFollowupCombo3 = false
	agent.slashWindowEndAt = 0
	agent.attackEndTime = now + lockDuration
	agent.stabCooldownUntil = now + stabCfg.COOLDOWN / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", false)
	agent.model:SetAttribute("IsBlowSuperArmor", false)
	agent.model:SetAttribute("IsSmiting", false)
	agent.model:SetAttribute("IsSmiteSuperArmor", false)
	agent.model:SetAttribute("IsIchimonjiing", false)
	agent.model:SetAttribute("IsStabbing", true)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if agent.stabTrack then
		agent.stabTrack:Play(fadeTime, 1, 1)
		agent.stabTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.stabTrack
	end

	local startDelay = stabCfg.PHASE1_END_FRAME / FRAME_RATE
	local lungeDuration = math.max(1 / FRAME_RATE, (stabCfg.PHASE3_END_FRAME - stabCfg.PHASE1_END_FRAME) / FRAME_RATE)
	local totalDistance = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE
	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		startDelay,
		lungeDuration,
		lockDuration,
		totalDistance,
		Enum.EasingStyle.Quart,
		Enum.EasingDirection.Out,
		false,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, stabCfg.HIT_KEY, token)
		if hooks.broadcastNpcStab then
			hooks.broadcastNpcStab(agent.model)
		end
	end
end

-- 格闘スキル「タックル」（盾を前に掲げ 50 スタッド疾走・20ダメージ＋吹っ飛び＋3倍ガードバック・走り切り後 60F 歩き）
local function startNpcTackle(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local tackleCfg = CombatConfig.TACKLE_SKILL
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local runDuration = CombatConfig.getTackleRunDuration()
	local fadeTime = tackleCfg.FADE_TIME / FRAME_RATE
	local token: number
	local att: Attachment
	local lv: LinearVelocity

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.state = "Tackling"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.tackleDirXZ = faceDirXZ
	agent.tackleEndAt = now + runDuration
	agent.tacklePostWalkEndAt = 0
	agent.tackleCooldownUntil = now + tackleCfg.COOLDOWN / FRAME_RATE
	agent.tackleWantDropKick = (math.random() < aiCfg.TACKLE_DROPKICK_CHANCE)

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsTackling", true)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	if agent.tackleTrack then
		agent.tackleTrack:Play(fadeTime, 1, tackleCfg.PLAYBACK_SPEED)
		agent.tackleTrack:AdjustSpeed(tackleCfg.PLAYBACK_SPEED)
		agent.activeAttackTrack = agent.tackleTrack
	end

	att = Instance.new("Attachment")
	att.Name = "NpcTackleAttachment"
	att.Parent = agent.rootPart
	lv = Instance.new("LinearVelocity")
	lv.Name = "NpcTackleVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.new(faceDirXZ.X * tackleCfg.RUN_SPEED, faceDirXZ.Z * tackleCfg.RUN_SPEED)
	lv.Parent = agent.rootPart
	agent.tackleMoveAtt = att
	agent.tackleMoveVel = lv

	if hooks then
		if hooks.startNpcTackleHitbox then
			hooks.startNpcTackleHitbox(agent.model, token)
		end
		if hooks.broadcastNpcTackle then
			hooks.broadcastNpcTackle(agent.model)
		end
	end
end

-- タックル派生「ドロップキック」（50ダメージ＋吹っ飛び＋3倍ガードバック＋同一相手ヒット可）
local function startNpcDropKick(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local dropCfg = CombatConfig.DROP_KICK
	local lockDuration = CombatConfig.getDropKickMoveLockDuration()
	local fadeTime = dropCfg.FADE_TIME / FRAME_RATE
	local token: number

	stopNpcTackleMove(agent)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.state = "DropKicking"
	agent.tackleEndAt = 0
	agent.tacklePostWalkEndAt = 0
	agent.tackleWantDropKick = false
	agent.dropKickSuperArmorEndAt = now + CombatConfig.getDropKickSuperArmorDuration()
	agent.attackEndTime = now + lockDuration

	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", true)
	agent.model:SetAttribute("IsDropKickSuperArmor", true)
	agent.model:SetAttribute("IsKicking", true)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	if agent.dropKickTrack then
		agent.dropKickTrack:Play(fadeTime, 1, 1)
		agent.dropKickTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.dropKickTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		dropCfg.LUNGE_START_DELAY / FRAME_RATE,
		CombatConfig.getDropKickLungeDuration(),
		lockDuration,
		dropCfg.LUNGE_DISTANCE,
		dropCfg.LUNGE_EASING_STYLE,
		dropCfg.LUNGE_EASING_DIRECTION,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, dropCfg.HIT_KEY, token)
		if hooks.broadcastNpcDropKick then
			hooks.broadcastNpcDropKick(agent.model)
		end
	end
end

-- ジャンプ斬り／ダッシュジャンプ斬り（ジャンプ上昇 → 頂点から落下斬り＋48Fホールド落下 → 着地攻撃）
-- boostSpeed > 0 を指定すると、プレイヤーの JUMP_BOOST_SETTINGS と同様にドッジ／スプリント水平ブースト付きのロングジャンプ斬りになる
local function startNpcJumpSlash(agent: NpcAgent, faceDirXZ: Vector3, now: number, boostSpeed: number?)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
	local fadeTime = jumpCfg.FADE_TIME / FRAME_RATE
	local horizontalBoost = if boostSpeed and boostSpeed > 0 then boostSpeed else 0

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	stopNpcLunge(agent)
	stopNpcJumpBoost(agent)

	agent.attackToken += 1
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.plannedDashJumpSlashAt = 0
	agent.sideSprintEndAt = 0
	if agent.isSprinting then
		agent.isSprinting = false
		agent.sprintStaminaTimer = 0
		agent.model:SetAttribute("IsSprinting", false)
	end
	agent.state = "JumpSlashing"
	agent.jumpSlashPhase = "Ascending"
	agent.jumpSlashStartAt = now
	agent.jumpSlashApexAt = 0
	agent.jumpSlashHolding = false
	agent.jumpSlashLandedAt = 0
	agent.jumpSlashEndAt = 0
	agent.jumpSlashCooldownUntil = now + aiCfg.JUMP_SLASH_COOLDOWN / FRAME_RATE
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsJumpSlashing", true)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if agent.jumpTrack then
		agent.jumpTrack:Play(MOVE_CFG.JUMP_FADE_TIME / FRAME_RATE, 1, MOVE_CFG.JUMP_SPEED)
	end

	if horizontalBoost > 0 then
		agent.jumpBoostSpeed = horizontalBoost
		agent.jumpBoostDirXZ = faceDirXZ
		local att = Instance.new("Attachment")
		att.Name = "NpcJumpBoostAttachment"
		att.Parent = agent.rootPart
		local lv = Instance.new("LinearVelocity")
		lv.Name = "NpcJumpBoostVelocity"
		lv.Attachment0 = att
		lv.RelativeTo = Enum.ActuatorRelativeTo.World
		lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
		lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
		lv.MaxForce = math.huge
		lv.PlaneVelocity = Vector2.new(faceDirXZ.X * horizontalBoost, faceDirXZ.Z * horizontalBoost)
		lv.Parent = agent.rootPart
		agent.jumpBoostAtt = att
		agent.jumpBoostVel = lv
		agent.humanoid.WalkSpeed = aiCfg.WALK_SPEED
	else
		agent.humanoid.WalkSpeed = aiCfg.WALK_SPEED * 1.15
	end
	agent.humanoid:Move(faceDirXZ, false)
	agent.humanoid.Jump = true
end

-- ドッジ（4方向滑走・無敵 30F・スタミナ 35 消費・確率でダッシュ攻撃またはダッシュジャンプ斬りへ派生）
local function startNpcDodge(
	agent: NpcAgent,
	dirKey: string,
	faceDirXZ: Vector3,
	now: number,
	allowDashAttack: boolean,
	forceDashAttack: boolean?,
	planDashJumpSlash: boolean?
)
	local dodgeCfg = CombatConfig.DODGE_SETTINGS
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local sCfg = CombatConfig.STAMINA_SETTINGS
	local dodgeDuration = CombatConfig.getDodgeDuration()
	local invincibleDuration = dodgeCfg.INVINCIBLE_DURATION / FRAME_RATE
	local fadeTime = dodgeCfg.ANIMATION_FADE_TIME / FRAME_RATE
	local rightDir = Vector3.new(-faceDirXZ.Z, 0, faceDirXZ.X)
	local stepDirXZ: Vector3
	local myDodgeToken: number
	local dodgeTrack: AnimationTrack?

	if dirKey == "Backward" then
		stepDirXZ = -faceDirXZ
	elseif dirKey == "Left" then
		stepDirXZ = -rightDir
	elseif dirKey == "Right" then
		stepDirXZ = rightDir
	else
		stepDirXZ = faceDirXZ
	end

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	consumeNpcStamina(agent, sCfg.DASH_STAMINA_COST, now)

	agent.attackToken += 1
	agent.dodgeToken += 1
	myDodgeToken = agent.dodgeToken
	agent.state = "Dodging"
	agent.dodgeDirKey = dirKey
	agent.dodgeStartPos = agent.rootPart.Position
	agent.dodgeMoveDirXZ = stepDirXZ
	agent.dodgeEndTime = now + dodgeDuration
	agent.invincibleUntil = now + invincibleDuration
	agent.dodgeCooldownUntil = now + (dodgeCfg.COOLDOWN + aiCfg.DODGE_COOLDOWN_EXTRA) / FRAME_RATE
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.stunEndTime = 0

	agent.sideSprintEndAt = 0
	if planDashJumpSlash then
		agent.plannedDashAttackAt = 0
		agent.plannedDashJumpSlashAt = now + randRange(6, 14) / FRAME_RATE
	elseif forceDashAttack or (allowDashAttack and math.random() < aiCfg.DASH_ATTACK_AFTER_DODGE_CHANCE) then
		agent.plannedDashAttackAt = now + randRange(aiCfg.DASH_ATTACK_TRIGGER_DELAY_MIN, aiCfg.DASH_ATTACK_TRIGGER_DELAY_MAX) / FRAME_RATE
		agent.plannedDashJumpSlashAt = 0
	else
		agent.plannedDashAttackAt = 0
		agent.plannedDashJumpSlashAt = 0
	end

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("IsDodging", true)
	agent.model:SetAttribute("IsInvincible", true)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	dodgeTrack = agent.dodgeTracks[dirKey] or agent.dodgeTracks.Forward
	if dodgeTrack then
		local trackLen = dodgeTrack.Length
		local playSpeed = if trackLen > 0 and dodgeDuration > 0
			then math.clamp(trackLen / dodgeDuration, 0.35, 1.5)
			else 1
		dodgeTrack:Play(fadeTime, 1, playSpeed)
		dodgeTrack:AdjustSpeed(playSpeed)
		agent.activeAttackTrack = dodgeTrack
	end

	startNpcLungeCustom(
		agent,
		stepDirXZ,
		now,
		0,
		dodgeDuration,
		dodgeDuration,
		dodgeCfg.DISTANCE,
		dodgeCfg.EASING_STYLE,
		dodgeCfg.EASING_DIRECTION,
		false
	)

	if hooks and hooks.broadcastNpcDodge then
		hooks.broadcastNpcDodge(agent.model, invincibleDuration)
	end

	task.delay(invincibleDuration, function()
		if not agent.dead and agent.dodgeToken == myDodgeToken and agent.model.Parent then
			agent.invincibleUntil = 0
			agent.model:SetAttribute("IsInvincible", false)
		end
	end)
end

-- ダッシュ攻撃（ドッジ中から派生・転換した瞬間に無敵を即時解除する）
local function startNpcDashAttack(agent: NpcAgent, dirKey: string, faceDirXZ: Vector3, now: number)
	local dashCfg = CombatConfig.getDashAttackConfig(dirKey)
	local hitCfg = CombatConfig.getHitboxConfig(dashCfg.HIT_KEY)
	local lockDuration = CombatConfig.getDashAttackMoveLockDuration(dirKey)
	local fadeTime = dashCfg.FADE_TIME / FRAME_RATE
	local lungeDistance = dashCfg.LUNGE_DISTANCE
	local token: number
	local dashTrack: AnimationTrack?

	if dashCfg.DODGE_RETURN_BONUS_DISTANCE ~= nil then
		local deltaXZ = Vector3.new(
			agent.rootPart.Position.X - agent.dodgeStartPos.X,
			0,
			agent.rootPart.Position.Z - agent.dodgeStartPos.Z
		)
		local dodgeTravelled = math.max(0, deltaXZ:Dot(agent.dodgeMoveDirXZ))
		lungeDistance = dodgeTravelled + dashCfg.DODGE_RETURN_BONUS_DISTANCE
	end

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	-- 転換した瞬間にドッジ無敵を即時解除する
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	if hooks and hooks.broadcastNpcDodgeEnd then
		hooks.broadcastNpcDodgeEnd(agent.model)
	end

	agent.attackToken += 1
	token = agent.attackToken
	agent.state = "DashAttacking"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.attackEndTime = now + lockDuration

	agent.model:SetAttribute("IsSlashing", true)
	agent.model:SetAttribute("IsDashUppercutSuperArmor", dirKey == "Backward")
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if dirKey == "Backward" then
		task.delay(hitCfg.ACTIVE_START / FRAME_RATE, function()
			if agent.attackToken == token and agent.model.Parent then
				agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
			end
		end)
	end

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	dashTrack = agent.dashAttackTracks[dirKey] or agent.dashAttackTracks.Forward
	if dashTrack then
		dashTrack:Play(fadeTime, 1, 1)
		dashTrack:AdjustSpeed(1)
		agent.activeAttackTrack = dashTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		dashCfg.LUNGE_START_DELAY / FRAME_RATE,
		CombatConfig.getDashAttackLungeDuration(dirKey),
		lockDuration,
		lungeDistance,
		dashCfg.LUNGE_EASING_STYLE,
		dashCfg.LUNGE_EASING_DIRECTION,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, dashCfg.HIT_KEY, token)
		if hooks.broadcastNpcDashAttack then
			hooks.broadcastNpcDashAttack(agent.model, dirKey)
		end
	end
end

-- 背面ヒット（よろけ発生）後の自動素早い追撃（バックダッシュ攻撃モーション：回転斬り上げ・吹っ飛び属性）
local function startNpcBackFollowup(agent: NpcAgent, targetModel: Model, now: number)
	local followupCfg = CombatConfig.BACK_FOLLOWUP
	local hitCfg = CombatConfig.getHitboxConfig(followupCfg.HIT_KEY)
	local speed = if followupCfg.PLAYBACK_SPEED > 0 then followupCfg.PLAYBACK_SPEED else 1
	local fadeTime = followupCfg.FADE_TIME / FRAME_RATE
	local targetRoot: Instance?
	local diff: Vector3
	local faceDirXZ: Vector3
	local lungeDistance: number
	local lungeDuration: number
	local lockDuration: number
	local token: number
	local dashTrack: AnimationTrack?

	if agent.dead or not agent.model.Parent or not targetModel.Parent then
		return
	end
	targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	if not targetRoot or not targetRoot:IsA("BasePart") then
		return
	end

	diff = Vector3.new(
		targetRoot.Position.X - agent.rootPart.Position.X,
		0,
		targetRoot.Position.Z - agent.rootPart.Position.Z
	)
	faceDirXZ = if diff.Magnitude > 1e-4 then diff.Unit else agent.rootPart.CFrame.LookVector
	lungeDistance = math.clamp(
		diff.Magnitude - followupCfg.LUNGE_STOP_DISTANCE,
		followupCfg.LUNGE_MIN_DISTANCE,
		followupCfg.LUNGE_MAX_DISTANCE
	)
	lungeDuration = if followupCfg.LUNGE_SPEED > 0 and lungeDistance > 0 then lungeDistance / followupCfg.LUNGE_SPEED else 0
	lockDuration = CombatConfig.getBackFollowupMoveLockDuration(lungeDistance)

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)

	agent.attackToken += 1
	token = agent.attackToken
	agent.state = "DashAttacking"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = now + hitCfg.ACTIVE_END / (FRAME_RATE * speed)
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.attackEndTime = now + lockDuration

	agent.model:SetAttribute("IsSlashing", true)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	dashTrack = agent.dashAttackTracks.Backward or agent.dashAttackTracks.Forward
	if dashTrack then
		dashTrack:Play(fadeTime, 1, speed)
		dashTrack:AdjustSpeed(speed)
		agent.activeAttackTrack = dashTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		followupCfg.LUNGE_START_DELAY / (FRAME_RATE * speed),
		lungeDuration,
		lockDuration,
		lungeDistance,
		followupCfg.LUNGE_EASING_STYLE,
		followupCfg.LUNGE_EASING_DIRECTION,
		false
	)

	if hooks then
		hooks.startNpcHitbox(agent.model, followupCfg.HIT_KEY, token, speed)
		if hooks.broadcastNpcDashAttack then
			hooks.broadcastNpcDashAttack(agent.model, "Backward")
		end
	end
end

local function startNpcRetreat(agent: NpcAgent, faceDirXZ: Vector3, distance: number, now: number)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local speed = math.max(1, aiCfg.MID_RETREAT_SPEED)
	local duration = math.max(5 / FRAME_RATE, distance / speed)

	agent.attackToken += 1
	agent.state = "Retreating"
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.retreatEndTime = now + duration
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(5 / FRAME_RATE)
	end

	setNpcGuard(agent, true)
	setWalkAnimPlaying(agent, true, -0.95)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)
	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", true)
	agent.model:SetAttribute("ComboStep", 0)

	startNpcLungeCustom(
		agent,
		-faceDirXZ,
		now,
		0,
		duration,
		duration,
		distance,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)
end

local function pickNewFootwork(agent: NpcAgent, now: number)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	agent.nextStrafeSwitchAt = now + randRange(aiCfg.STRAFE_SWITCH_MIN, aiCfg.STRAFE_SWITCH_MAX) / FRAME_RATE
	agent.midWalkNoGuard = (math.random() < aiCfg.MID_NO_GUARD_CHANCE)
	agent.farWalkNoGuard = (math.random() < aiCfg.FAR_NO_GUARD_CHANCE)
	agent.closeWalkNoGuard = (math.random() < aiCfg.CLOSE_NO_GUARD_CHANCE)

	-- 左右への揺さぶりを主軸にしつつ、前進・維持・後退をバランス良く織り交ぜて間合いを保つ
	local roll = math.random()
	if roll < 0.46 then
		agent.strafeSign = -1
	elseif roll < 0.92 then
		agent.strafeSign = 1
	else
		agent.strafeSign = 0
	end

	local depthRoll = math.random()
	if depthRoll < 0.65 then
		agent.depthBias = 0.75 -- 積極的に間合いを詰める
	else
		agent.depthBias = 0.30 -- 横移動で距離が開かないよう微前進しながら間合いをキープ
	end
end

local function resetNpcToWatchState(agent: NpcAgent, curNow: number)
	local cfg = CombatConfig.NPC_AI_SETTINGS
	local wasActiveState = (agent.state ~= "Idle")
		or agent.isGuarding
		or agent.isGunShieldStance
		or agent.isSprinting
		or agent.activeLunge ~= nil
		or agent.tackleMoveVel ~= nil
		or agent.jumpBoostVel ~= nil
		or agent.smiteArc ~= nil

	if not wasActiveState then
		agent.humanoid:Move(Vector3.zero, false)
		agent.humanoid.WalkSpeed = 0
		return
	end

	agent.attackToken += 1
	agent.dodgeToken += 1
	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcJumpBoost(agent)
	if agent.smiteArc then
		finishNpcSmiteArc(agent, false)
	end
	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(LOCO_FADE_TIME)
	end
	agent.activeAttackTrack = nil

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, LOCO_FADE_TIME)

	agent.state = "Idle"
	agent.isSprinting = false
	agent.sprintStaminaTimer = 0
	agent.comboStep = 0
	agent.targetComboMax = 1
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.plannedRecoilCancelAt = 0
	agent.plannedDashAttackAt = 0
	agent.plannedDashJumpSlashAt = 0
	agent.plannedParryAt = 0
	agent.plannedKickBranch = nil
	agent.skillCancelUntil = 0
	agent.pendingCounterSlash = false
	agent.pendingFollowupCombo3 = false
	agent.pendingSlashSkillBreakShot = false
	agent.pendingAfterSlash2 = false
	agent.pendingAfterRecoil = false
	agent.pendingSlash3Guard = nil
	agent.forcedGuardUntil = 0
	agent.forcedNoGuardUntil = 0
	agent.sideSprintEndAt = 0
	agent.attackEndTime = 0
	agent.retreatEndTime = 0
	agent.dodgeEndTime = 0
	agent.invincibleUntil = 0
	agent.tackleEndAt = 0
	agent.tacklePostWalkEndAt = 0
	agent.bodySlamThrowing = false
	agent.jumpSlashPhase = "None"
	agent.jumpSlashLandedAt = 0
	agent.jumpSlashEndAt = 0
	agent.isRecoilStunned = false
	agent.playerGuardTime = 0
	agent.antiRangedTactic = nil
	agent.wasTargetRanged = false
	agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
	agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
	pickNewFootwork(agent, curNow)

	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsDropKickSuperArmor", false)
	agent.model:SetAttribute("IsBodySlamming", false)
	agent.model:SetAttribute("IsGrabSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", false)
	agent.model:SetAttribute("IsBlowSuperArmor", false)
	agent.model:SetAttribute("IsSmiting", false)
	agent.model:SetAttribute("IsSmiteSuperArmor", false)
	agent.model:SetAttribute("IsIchimonjiing", false)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsSprinting", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
end

-- 格闘投げ技スキル「ボディスラム」（剣＋盾非表示→ガード不能・ドッジ無敵貫通掴み→放物線ジャンプ→38F叩きつけ＆衝撃波・CT 900F）
local function startNpcBodySlam(agent: NpcAgent, faceDirXZ: Vector3, now: number)
	local slamCfg = CombatConfig.BODY_SLAM_SKILL
	local grabDuration = CombatConfig.getBodySlamGrabDuration()
	local fadeTime = slamCfg.FADE_TIME / FRAME_RATE
	local token: number

	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	if hooks and hooks.stopHitReaction then
		hooks.stopHitReaction(agent.model, fadeTime)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	agent.attackToken += 1
	token = agent.attackToken
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.state = "BodySlamming"
	agent.bodySlamThrowing = false
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.slashWindowEndAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.attackEndTime = now + grabDuration
	agent.bodySlamCooldownUntil = now + slamCfg.COOLDOWN / FRAME_RATE

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsDropKickSuperArmor", false)
	agent.model:SetAttribute("IsBodySlamming", true)
	agent.model:SetAttribute("IsGrabSuperArmor", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if hooks then
		if hooks.setNpcSwordVisible then
			hooks.setNpcSwordVisible(agent.model, false)
		end
		if hooks.setNpcShieldVisible then
			hooks.setNpcShieldVisible(agent.model, false)
		end
	end

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	if agent.bodySlamGrabTrack then
		agent.bodySlamGrabTrack:Play(fadeTime, 1, 1)
		agent.bodySlamGrabTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.bodySlamGrabTrack
	end

	if hooks and hooks.startNpcBodySlamGrab then
		hooks.startNpcBodySlamGrab(agent.model, token)
	end
end

-- 攻撃・スキル終了後に一定確率で後退または横走り離脱を行い、べったり張り付き続けないよう間合いを取り直す
local function tryPostAttackDisengage(agent: NpcAgent, faceDir: Vector3, dist: number, curNow: number): boolean
	local cfg = CombatConfig.NPC_AI_SETTINGS
	if agent.isCounterCombo3Dummy or dist > 8.0 or curNow < agent.forcedGuardUntil then
		return false
	end
	if math.random() >= cfg.POST_ATTACK_DISENGAGE_CHANCE then
		return false
	end
	if not agent.isBurnout and agent.stamina >= cfg.SIDE_SPRINT_MIN_STAMINA and curNow >= agent.sideSprintCooldownUntil and math.random() < 0.50 then
		agent.sideSprintDirSign = if math.random() < 0.5 then -1 else 1
		agent.sideSprintDepthBias = -0.10
		agent.sideSprintEndAt = curNow + randRange(cfg.SIDE_SPRINT_DURATION_MIN, cfg.SIDE_SPRINT_DURATION_MAX) / FRAME_RATE
		agent.state = "ApproachOpen"
		setNpcGuard(agent, false)
		return true
	end
	startNpcRetreat(agent, faceDir, randRange(cfg.POST_ATTACK_RETREAT_MIN, cfg.POST_ATTACK_RETREAT_MAX), curNow)
	return true
end

-- 現在の距離で発動可能かつ CT 明けのスキル候補から均等ランダム選出して発動する（キングの全 6 スキル均等活用＆燃焼追撃共用）
local function tryStartNpcSkillInRange(
	agent: NpcAgent,
	dist: number,
	faceDir: Vector3,
	curNow: number,
	guaranteeTrigger: boolean,
	playerGuarding: boolean
): boolean
	local cfg = CombatConfig.NPC_AI_SETTINGS
	local candidates: { { name: string, chance: number } } = {}

	if canNpcUseSlashSkill(agent, curNow) and dist <= cfg.SLASH_SKILL_ENGAGE_RANGE then
		table.insert(candidates, { name = "SlashSkill", chance = cfg.SLASH_SKILL_NEUTRAL_CHANCE })
	end
	if canNpcUseSmite(agent, curNow) and dist >= cfg.SMITE_ENGAGE_MIN_RANGE and dist <= cfg.SMITE_ENGAGE_MAX_RANGE then
		table.insert(candidates, { name = "Smite", chance = cfg.SMITE_NEUTRAL_CHANCE })
	end
	if canNpcUseIchimonji(agent, curNow) and dist <= cfg.ICHIMONJI_ENGAGE_RANGE then
		table.insert(candidates, { name = "Ichimonji", chance = cfg.ICHIMONJI_NEUTRAL_CHANCE })
	end
	if canNpcUseStab(agent, curNow) and dist <= (CombatConfig.STAB_SKILL.PHASE2_DISTANCE + CombatConfig.STAB_SKILL.PHASE3_DISTANCE) then
		table.insert(candidates, { name = "Stab", chance = cfg.ICHIMONJI_NEUTRAL_CHANCE })
	end
	if canNpcUseTackle(agent, curNow) and dist >= cfg.TACKLE_ENGAGE_MIN_RANGE and dist <= cfg.TACKLE_ENGAGE_MAX_RANGE then
		table.insert(candidates, { name = "Tackle", chance = cfg.TACKLE_NEUTRAL_CHANCE })
	end
	if canNpcUseBlow(agent, curNow) and dist <= cfg.BLOW_ENGAGE_RANGE then
		table.insert(candidates, { name = "Blow", chance = cfg.BLOW_NEUTRAL_CHANCE })
	end
	if canNpcUseBodySlam(agent, curNow) and dist <= cfg.BODY_SLAM_ENGAGE_RANGE then
		local slamChance = if playerGuarding then cfg.BODY_SLAM_GUARD_BREAK_CHANCE else cfg.BODY_SLAM_NEUTRAL_CHANCE
		table.insert(candidates, { name = "BodySlam", chance = slamChance })
	end

	if #candidates == 0 then
		return false
	end

	local chosen = candidates[math.random(1, #candidates)]
	if not guaranteeTrigger and math.random() >= chosen.chance then
		return false
	end

	if chosen.name == "SlashSkill" then
		startNpcSlashSkill(agent, faceDir, curNow, false)
	elseif chosen.name == "Smite" then
		startNpcSmite(agent, faceDir, curNow)
	elseif chosen.name == "Ichimonji" then
		startNpcIchimonji(agent, faceDir, curNow)
	elseif chosen.name == "Stab" then
		startNpcStab(agent, faceDir, curNow)
	elseif chosen.name == "Tackle" then
		startNpcTackle(agent, faceDir, curNow)
	elseif chosen.name == "Blow" then
		startNpcBlow(agent, faceDir, curNow)
	elseif chosen.name == "BodySlam" then
		startNpcBodySlam(agent, faceDir, curNow)
	else
		return false
	end
	return true
end

local function cleanupAgent(model: Model)
	local agent = agents[model]
	if not agent then
		return
	end
	agent.dead = true
	agent.attackToken += 1
	agent.slashSkillToken += 1
	agent.smiteToken += 1
	agent.slashWindowEndAt = 0
	agent.slashSkillSuperArmorEndAt = 0
	agent.smiteSuperArmorEndAt = 0
	agent.bodySlamThrowing = false
	finishNpcSmiteArc(agent, false)
	if model.Parent then
		model:SetAttribute("IsSlashSkillSuperArmor", false)
	model:SetAttribute("IsDashUppercutSuperArmor", false)
		model:SetAttribute("IsBodySlamming", false)
		model:SetAttribute("IsGrabSuperArmor", false)
		model:SetAttribute("IsBlowing", false)
		model:SetAttribute("IsBlowSuperArmor", false)
		model:SetAttribute("IsSmiting", false)
		model:SetAttribute("IsSmiteSuperArmor", false)
		model:SetAttribute("IsIchimonjiing", false)
	end
	if hooks and hooks.cleanupNpcBodySlam then
		hooks.cleanupNpcBodySlam(model, true)
	end
	setNpcGunShieldStance(agent, false)
	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcBurnMove(agent)
	stopNpcJumpBoost(agent)
	if agent.burnPanicTrack and agent.burnPanicTrack.IsPlaying then
		agent.burnPanicTrack:Stop(0)
	end
	if agent.heartbeatConn then
		agent.heartbeatConn:Disconnect()
		agent.heartbeatConn = nil
	end
	if agent.alignOrientation.Parent then
		agent.alignOrientation:Destroy()
	end
	if agent.alignAttachment.Parent then
		agent.alignAttachment:Destroy()
	end
	agents[model] = nil
end

function CombatNpcAI.init(combatHooks: NpcCombatHooks)
	hooks = combatHooks
end

function CombatNpcAI.getAttackToken(model: Model): number
	local agent = agents[model]
	return if agent then agent.attackToken else -1
end

-- 剣撃モーションの最初からその剣撃の攻撃判定終了（ACTIVE_END）までにあるか判定する
function CombatNpcAI.isInSlashWindow(model: Model): boolean
	local agent = agents[model]
	if not agent or agent.dead then
		return false
	end
	if
		agent.state ~= "Slashing"
		and agent.state ~= "DashAttacking"
		and agent.state ~= "BreakShotting"
		and agent.state ~= "SlashSkilling"
		and agent.state ~= "JumpSlashing"
	then
		return false
	end
	return os.clock() <= agent.slashWindowEndAt
end

-- NPC のスラッシュ突進中にヒット／ガードが成立した瞬間、前進を即時停止させる
function CombatNpcAI.onNpcSlashSkillContact(npcModel: Model)
	local agent = agents[npcModel]
	if not agent or agent.dead then
		return
	end
	if agent.activeLunge and agent.activeLunge.isSkillLunge then
		agent.activeLunge.stoppedOnContact = true
		agent.activeLunge.linearVelocity.PlaneVelocity = Vector2.zero
	end
end

-- NPC のジャンプ斬り着地時刻を取得する（未着地は 0）
function CombatNpcAI.getJumpSlashLandedAt(npcModel: Model): number
	local agent = agents[npcModel]
	if not agent or agent.dead or agent.state ~= "JumpSlashing" then
		return 0
	end
	return agent.jumpSlashLandedAt
end

-- NPC の対象剣撃が通常ガードで弾かれたとき、スラッシュ CT 明けなら一定確率で弾かれ硬直をスラッシュキャンセル予約する
function CombatNpcAI.onNpcNormalGuardRecoiled(npcModel: Model, hitKey: string)
	local agent = agents[npcModel]
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local skillCfg = CombatConfig.SLASH_SKILL
	local now = os.clock()

	if not agent or agent.dead or agent.isCounterCombo3Dummy or agent.isBlowCounterDummy then
		return
	end
	if not SKILL_CANCEL_ELIGIBLE_HIT_KEYS[hitKey] or not canNpcUseSlashSkill(agent, now) then
		return
	end
	agent.skillCancelUntil = math.max(agent.skillCancelUntil, now + skillCfg.SKILL_CANCEL_GUARD_WINDOW / FRAME_RATE)
	if math.random() < aiCfg.SLASH_SKILL_RECOIL_CANCEL_CHANCE then
		agent.plannedRecoilSkillCancelAt = now + randRange(2, 10) / FRAME_RATE
	end
end

-- プレイヤーが剣撃・ダッシュ攻撃を開始した際、射程内の敵 NPC が一定確率でドッジ回避（→ダッシュ攻撃反撃）を試みる
function CombatNpcAI.onPlayerAttackStarted(playerChar: Model, _attackKind: string?)
	local pRoot = playerChar:FindFirstChild("HumanoidRootPart")
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local now = os.clock()

	if not pRoot or not pRoot:IsA("BasePart") then
		return
	end

	for _, agent in agents do
		local diff: Vector3
		local dist: number
		local faceDir: Vector3
		local dirRoll: number
		local dodgeDirKey: string

		if agent.dead or not agent.model.Parent or agent.humanoid.Health <= 0 then
			continue
		end
		if not agent.isActivated or agent.isCounterCombo3Dummy or agent.isBlowCounterDummy then
			continue
		end
		if agent.state ~= "Idle" and agent.state ~= "ApproachOpen" and agent.state ~= "ApproachGuard" then
			continue
		end
		if now < agent.stunEndTime or now < agent.guardStunEndTime or not canNpcUseDodge(agent :: NpcAgent, now) then
			continue
		end

		diff = Vector3.new(pRoot.Position.X - agent.rootPart.Position.X, 0, pRoot.Position.Z - agent.rootPart.Position.Z)
		dist = diff.Magnitude
		if dist > aiCfg.DODGE_REACT_RANGE or dist <= 1e-4 then
			continue
		end

		if math.random() < aiCfg.DODGE_REACT_SLASH_CHANCE then
			faceDir = diff / dist
			dodgeDirKey = if math.random() < 0.5 then "Left" else "Right"
			agent.forcedGuardUntil = 0
			startNpcDodge(agent :: NpcAgent, dodgeDirKey, faceDir, now, true)
		end
	end
end

-- ガード接近中にプレイヤーがキック（FrontKick / MmaKick / SpinKick）を出した瞬間、約1/3で剣撃コンボで潰す
function CombatNpcAI.onPlayerKickStarted(playerChar: Model)
	local pRoot = playerChar:FindFirstChild("HumanoidRootPart")
	if not pRoot or not pRoot:IsA("BasePart") then
		return
	end
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local now = os.clock()

	for _, agent in agents do
		if agent.dead or not agent.model.Parent or agent.humanoid.Health <= 0 then
			continue
		end
		if not agent.isActivated or agent.isCounterCombo3Dummy or agent.isBlowCounterDummy then
			continue
		end
		-- ガード接近中（15スタッド以内）かつ硬直していない場合のみ反応
		if agent.state ~= "ApproachGuard" or not agent.isGuarding then
			continue
		end
		if now < agent.stunEndTime or now < agent.guardStunEndTime then
			continue
		end

		local diff = Vector3.new(pRoot.Position.X - agent.rootPart.Position.X, 0, pRoot.Position.Z - agent.rootPart.Position.Z)
		local dist = diff.Magnitude
		if dist > aiCfg.KICK_STUFF_RANGE or dist <= 1e-4 then
			continue
		end

		if math.random() < aiCfg.KICK_STUFF_CHANCE then
			local faceDir = diff / dist
			-- キックを潰す剣撃コンボ（2〜3連撃）を即座に出す
			agent.targetComboMax = if math.random() < aiCfg.COMBO3_CHANCE then 3 else 2
			agent.forcedGuardUntil = 0
			startNpcSlashStep(agent, 1, faceDir, now)
		end
	end
end

-- プレイヤーがコンボ3撃目の剣撃（Slash3）を開始した際、射程内の敵 NPC が 80% の確率でガードを試みる
function CombatNpcAI.notifyPlayerSlash3(playerChar: Model)
	local pRoot = playerChar:FindFirstChild("HumanoidRootPart")
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local now = os.clock()

	if not pRoot or not pRoot:IsA("BasePart") then
		return
	end

	for _, agent in agents do
		local diff: Vector3
		local dist: number
		local faceDir: Vector3
		local willGuard: boolean

		if agent.dead or not agent.model.Parent or agent.humanoid.Health <= 0 then
			continue
		end
		if not agent.isActivated or agent.isCounterCombo3Dummy or agent.isBlowCounterDummy then
			continue
		end

		diff = Vector3.new(pRoot.Position.X - agent.rootPart.Position.X, 0, pRoot.Position.Z - agent.rootPart.Position.Z)
		dist = diff.Magnitude
		if dist > aiCfg.SLASH3_GUARD_REACT_RANGE or dist <= 1e-4 then
			continue
		end

		faceDir = diff / dist
		willGuard = math.random() < aiCfg.SLASH3_GUARD_CHANCE

		if agent.state == "Stunned" then
			-- 2撃目被弾などで硬直中の場合、硬直解除直後に 80% でガード / 20% で非ガードを選択する
			agent.pendingSlash3Guard = if willGuard then "Guard" else "NoGuard"
		elseif agent.state == "Idle" or agent.state == "ApproachOpen" or agent.state == "ApproachGuard" then
			if willGuard then
				agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDir)
				agent.pendingCounterSlash = false
				agent.forcedNoGuardUntil = 0
				agent.state = "ApproachGuard"
				agent.forcedGuardUntil = now + aiCfg.SLASH3_GUARD_DURATION / FRAME_RATE
				setNpcGuard(agent, true)
			else
				agent.forcedGuardUntil = 0
				agent.forcedNoGuardUntil = now + aiCfg.SLASH3_GUARD_DURATION / FRAME_RATE
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
			end
		end
	end
end

-- プレイヤーの攻撃が敵 NPC にヒットしたときに戦闘 AI を起動する
-- ・3レーンマップのタワー配属敵: 同一 TowerId の敵全員を即座に攻撃態勢へ移行する（他タワー・練習場には影響しない）
-- ・練習場の「敵」: 一度起動したらリスポーン・増員個体も即座に行動を開始する
function CombatNpcAI.notifyPlayerHitNpc(npcModel: Model?)
	if npcModel and npcModel:GetAttribute("IsThreeLaneMapEnemy") == true then
		if npcModel:GetAttribute("IsKingBoss") == true then
			if npcModel:GetAttribute("KingSealed") == true then
				return
			end
			local kingAgent = agents[npcModel]
			if kingAgent and not kingAgent.dead then
				kingAgent.isActivated = true
				kingAgent.model:SetAttribute("NpcActivated", true)
			end
			return
		end
		local towerId = npcModel:GetAttribute("TowerId")
		for _, agent in agents do
			if not agent.dead and agent.model.Parent and agent.isMapEnemy and not agent.isKingBoss then
				if (towerId ~= nil and agent.towerId == towerId) or agent.model == npcModel then
					agent.isActivated = true
					agent.model:SetAttribute("NpcActivated", true)
				end
			end
		end
		return
	end

	if combatEngaged then
		return
	end
	combatEngaged = true
	for _, agent in agents do
		if not agent.dead and agent.model.Parent and not agent.isMapEnemy then
			agent.isActivated = true
			agent.model:SetAttribute("NpcActivated", true)
		end
	end
end

-- NPC の前蹴りがプレイヤーにヒットして崩したとき、そのまま3連撃まで追撃するフラグを立てる
function CombatNpcAI.onNpcKickLanded(npcModel: Model)
	local agent = agents[npcModel]
	if not agent or agent.dead then
		return
	end
	agent.pendingFollowupCombo3 = true
end

-- NPC のスラッシュスキルがプレイヤーにヒットしてひるませたとき、終了直後に 80% でブレイクショット追撃するフラグを立てる
function CombatNpcAI.onNpcSlashSkillLanded(npcModel: Model)
	local agent = agents[npcModel]
	if not agent or agent.dead then
		return
	end
	agent.pendingSlashSkillBreakShot = true
end

-- NPC の剣撃がプレイヤーにヒットしたとき、連撃ヒットフラグおよびスラッシュキャンセル予約を記録する
function CombatNpcAI.onNpcSlashLanded(npcModel: Model, hitKey: string?)
	local agent = agents[npcModel]
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local skillCfg = CombatConfig.SLASH_SKILL
	local now = os.clock()

	if not agent or agent.dead then
		return
	end
	if agent.state == "Slashing" then
		agent.comboLandedHit = true
	end
	if
		not agent.isCounterCombo3Dummy
		and not agent.isBlowCounterDummy
		and hitKey ~= nil
		and SKILL_CANCEL_ELIGIBLE_HIT_KEYS[hitKey]
		and canNpcUseSlashSkill(agent, now)
		and agent.plannedSkillCancelAt <= 0
	then
		local startDelay: number
		if hitKey == "Slash1" or hitKey == "Slash2" then
			startDelay = math.max(0, agent.slashSkillCancelStartAt - now)
		elseif hitKey == "DashThrust" then
			startDelay = skillCfg.SKILL_CANCEL_MEDIUM_HIT_DELAY / FRAME_RATE
		else
			startDelay = skillCfg.SKILL_CANCEL_LARGE_HIT_DELAY / FRAME_RATE
		end
		local startAt = now + startDelay
		local endRef = if agent.state == "JumpSlashing" and agent.jumpSlashEndAt > 0 then agent.jumpSlashEndAt else agent.attackEndTime
		local remainAfterStart = math.max(0, endRef - startAt)
		agent.skillCancelUntil = math.max(agent.skillCancelUntil, startAt + remainAfterStart + skillCfg.SKILL_CANCEL_HIT_GRACE / FRAME_RATE)
		if math.random() < aiCfg.SLASH_SKILL_HIT_CANCEL_CHANCE then
			agent.plannedSkillCancelAt = startAt + randRange(0, 4) / FRAME_RATE
		end
	end
end

-- NPC の背面攻撃で「よろけ」を発生させたとき、自動で素早く吹っ飛び追撃（回転斬り上げ）へ移行する
function CombatNpcAI.onNpcBackStaggerLanded(npcModel: Model, targetModel: Model)
	local agent = agents[npcModel]
	local triggerDelay = CombatConfig.BACK_FOLLOWUP.TRIGGER_DELAY / FRAME_RATE
	local expectedStunToken: number

	if not agent or agent.dead or agent.isCounterCombo3Dummy or agent.isBlowCounterDummy then
		return
	end
	expectedStunToken = agent.stunToken
	task.delay(triggerDelay, function()
		local latest = agents[npcModel]
		local targetHum: Humanoid?
		if not latest or latest.dead or latest.stunToken ~= expectedStunToken or latest.state == "Stunned" then
			return
		end
		if not targetModel.Parent then
			return
		end
		targetHum = targetModel:FindFirstChildOfClass("Humanoid")
		if not targetHum or targetHum.Health <= 0 then
			return
		end
		startNpcBackFollowup(latest, targetModel, os.clock())
	end)
end

function CombatNpcAI.onStunned(model: Model, stunDuration: number, hitKey: string?)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end
	-- ボディスラム投げ中・燃焼（燃えパニック走り）中のスーパーアーマー：中断させない
	if model:GetAttribute("IsGrabSuperArmor") == true or model:GetAttribute("IsBurning") == true then
		return
	end
	-- タックル疾走中・ドロップキック着地前・スラッシュ判定発生前（0F〜20F）・後方ダッシュ攻撃判定発生前（0F〜22F）・ブロウ判定終了前（32Fまで）・スマイト跳躍中（22F〜62F）のスーパーアーマー：JG弾かれ以外は中断させない
	if
		(
			model:GetAttribute("IsTackling") == true
			or model:GetAttribute("IsDropKickSuperArmor") == true
			or model:GetAttribute("IsSlashSkillSuperArmor") == true
			or model:GetAttribute("IsDashUppercutSuperArmor") == true
			or model:GetAttribute("IsBlowSuperArmor") == true
			or model:GetAttribute("IsSmiteSuperArmor") == true
		)
		and hitKey ~= "JustRecoil"
	then
		return
	end
	-- ブレイクショット発動中は吹っ飛び以外の通常反撃で中断させない（スーパーアーマー）
	if agent.state == "BreakShotting" and hitKey ~= "BreakShot" and hitKey ~= "BackFollowup" then
		return
	end
	-- ボディスラム掴み空振り中またはブロウ中に中断された場合は武器・盾を再表示する
	if agent.state == "BodySlamming" then
		agent.bodySlamThrowing = false
		agent.alignOrientation.Enabled = true
		model:SetAttribute("IsBodySlamming", false)
		if hooks then
			if hooks.setNpcSwordVisible then
				hooks.setNpcSwordVisible(model, true)
			end
			if hooks.setNpcShieldVisible then
				hooks.setNpcShieldVisible(model, true)
			end
		end
	elseif agent.state == "Blowing" then
		agent.blowToken += 1
		agent.blowSuperArmorEndAt = 0
		model:SetAttribute("IsBlowing", false)
		model:SetAttribute("IsBlowSuperArmor", false)
		if hooks and hooks.setNpcShieldVisible then
			hooks.setNpcShieldVisible(model, true)
		end
	elseif agent.state == "Smiting" then
		finishNpcSmiteArc(agent, false)
		agent.smiteToken += 1
		agent.smiteSuperArmorEndAt = 0
		model:SetAttribute("IsSmiting", false)
		model:SetAttribute("IsSmiteSuperArmor", false)
	elseif agent.state == "Ichimonjiing" then
		model:SetAttribute("IsIchimonjiing", false)
	elseif agent.state == "Stabbing" then
		model:SetAttribute("IsStabbing", false)
	end

	local now = os.clock()
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local guardCfg = CombatConfig.GUARD_SETTINGS
	local graceSec = CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES / FRAME_RATE
	local prevCancelUntil = agent.slashDodgeCancelUntil
	agent.attackToken += 1 -- 実行中の当たり判定を即座に中断
	agent.dodgeToken += 1
	agent.slashSkillToken += 1
	agent.slashSkillSuperArmorEndAt = 0
	agent.stunToken += 1
	local myStunToken = agent.stunToken
	-- 被弾側で設定された吹っ飛び向き（仰向け／うつ伏せ）を AlignOrientation が元の向きへ引き戻さないよう水平（Yawのみ）で同期する
	if agent.rootPart.Parent then
		local look = agent.rootPart.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude > 1e-4 then
			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, flatLook.Unit)
		end
	end
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.plannedParryAt = 0
	agent.slashWindowEndAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.jumpSlashPhase = "None"
	agent.jumpSlashLandedAt = 0
	agent.jumpSlashEndAt = 0
	agent.jumpSlashHolding = false
	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcBurnMove(agent)
	stopNpcJumpBoost(agent)
	finishNpcSmiteArc(agent, false)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, 5 / FRAME_RATE)
	agent.pendingCounterSlash = false
	agent.pendingFollowupCombo3 = false
	agent.forcedGuardUntil = 0
	agent.forcedNoGuardUntil = 0
	agent.pendingSlash3Guard = nil
	if agent.isCounterCombo3Dummy then
		-- NPC_3連撃:
		-- ・自分の攻撃がガードされて弾かれた場合（"Recoil" / "JustRecoil"）: 硬直解除直後に 30F だけガードする
		-- ・プレイヤーから攻撃を当てられた場合（hitKey ~= nil）: 硬直解除直後に 1 回だけ 3 連撃を返す
		if hitKey == "Recoil" or hitKey == "JustRecoil" then
			agent.pendingCounterCombo3 = false
			agent.pendingCounterCombo3Guard = true
		elseif hitKey ~= nil then
			agent.pendingCounterCombo3 = true
			agent.pendingCounterCombo3Guard = false
		else
			agent.pendingCounterCombo3 = false
			agent.pendingCounterCombo3Guard = false
		end
		agent.pendingAfterSlash2 = false
		agent.pendingAfterRecoil = false
		agent.isRecoilStunned = false
		agent.slashDodgeCancelStartAt = 0
		agent.slashDodgeCancelUntil = 0
		agent.plannedRecoilCancelAt = 0
	elseif agent.isBlowCounterDummy then
		-- ぶっとばし:
		-- ・自分のブロウがガードで弾かれた場合（"Recoil" / "JustRecoil"）: 無限ループ防止のため通常ガードへ戻る
		-- ・プレイヤーの攻撃を喰らった場合（hitKey ~= nil）: 被弾硬直解除直後にブロウで反撃する
		if hitKey == "Recoil" or hitKey == "JustRecoil" then
			agent.pendingCounterBlow = false
		elseif hitKey ~= nil then
			agent.pendingCounterBlow = true
		else
			agent.pendingCounterBlow = false
		end
		agent.pendingAfterSlash2 = false
		agent.pendingAfterRecoil = false
		agent.isRecoilStunned = false
		agent.slashDodgeCancelStartAt = 0
		agent.slashDodgeCancelUntil = 0
		agent.plannedRecoilCancelAt = 0
	else
		-- プレイヤーの連撃を2発目まで喰らった場合のみ、硬直明けの50%ガード/50%2連撃分岐を予約する
		agent.pendingAfterSlash2 = (hitKey == "Slash2")
		-- 敵の剣撃がプレイヤーにガードされて弾かれた場合、硬直明けに50%でガードせず様子見または剣撃暴れを行う分岐を予約する
		agent.pendingAfterRecoil = (hitKey == "Recoil" or hitKey == "JustRecoil")
		-- 敵の3連撃を通常ガードで弾かれた場合のみ、確率で弾かれモーションをダッシュキャンセルする（ジャストガード "JustRecoil" はキャンセル不可）
		if hitKey == "Recoil" and prevCancelUntil > 0 then
			agent.isRecoilStunned = true
			agent.slashDodgeCancelStartAt = math.min(agent.slashDodgeCancelStartAt, now)
			agent.slashDodgeCancelUntil = math.max(prevCancelUntil, now + graceSec)
			if canNpcUseDodge(agent, now) and math.random() < aiCfg.RECOIL_DASH_CANCEL_CHANCE then
				agent.plannedRecoilCancelAt = now + randRange(1, CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES) / FRAME_RATE
			else
				agent.plannedRecoilCancelAt = 0
			end
		else
			agent.isRecoilStunned = false
			agent.slashDodgeCancelStartAt = 0
			agent.slashDodgeCancelUntil = 0
			agent.plannedRecoilCancelAt = 0
		end
	end
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingSlashSkillBreakShot = false
	agent.state = "Stunned"
	-- ひるみ中 90F 以内に追撃を喰らった場合も、ひるみを解除して新しい攻撃の硬直時間で上書きする
	agent.stunEndTime = now + stunDuration
	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsDropKickSuperArmor", false)
	agent.model:SetAttribute("IsBodySlamming", false)
	agent.model:SetAttribute("IsGrabSuperArmor", false)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	if agent.jumpTrack and agent.jumpTrack.IsPlaying then
		agent.jumpTrack:Stop(3 / FRAME_RATE)
	end
	if hooks and hooks.broadcastNpcDodgeEnd then
		hooks.broadcastNpcDodgeEnd(agent.model)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		if hitKey == "JustRecoil" and guardCfg.JUST_GUARD_HITSTOP_FRAMES > 0 then
			-- ジャストガード時は攻撃モーションを即停止せず、10F 間の振りかぶりヒットストップ（4F逆戻し→6F停止）後に停止する
			local frozenTrack = agent.activeAttackTrack
			local hitstopSec = guardCfg.JUST_GUARD_HITSTOP_FRAMES / FRAME_RATE
			local pullbackSec = math.min(guardCfg.JUST_GUARD_HITSTOP_PULLBACK_FRAMES, guardCfg.JUST_GUARD_HITSTOP_FRAMES) / FRAME_RATE
			frozenTrack:AdjustSpeed(guardCfg.JUST_GUARD_HITSTOP_PULLBACK_SPEED)
			task.delay(pullbackSec, function()
				if not agent.dead and agent.stunToken == myStunToken and frozenTrack.IsPlaying then
					frozenTrack:AdjustSpeed(0)
				end
			end)
			task.delay(hitstopSec, function()
				if not agent.dead and agent.stunToken == myStunToken and frozenTrack.IsPlaying then
					frozenTrack:Stop(2 / FRAME_RATE)
				end
			end)
		else
			agent.activeAttackTrack:Stop(3 / FRAME_RATE)
		end
	end
end

function CombatNpcAI.onGuardBlocked(model: Model, guardStun: number, isJustGuard: boolean?)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end

	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local now = os.clock()
	agent.guardStunEndTime = math.max(agent.guardStunEndTime, now + guardStun)
	agent.plannedParryAt = 0
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
	setWalkAnimPlaying(agent, false)

	if agent.isCounterCombo3Dummy then
		-- NPC_3連撃: 30F ガード中にプレイヤーの剣撃をガード成功したら、ガード硬直明けにそのまま 3 連撃で反撃する
		agent.pendingCounterCombo3 = true
		agent.pendingCounterCombo3Guard = false
		agent.forcedGuardUntil = 0
		return
	end
	if agent.isBlowCounterDummy then
		-- ぶっとばし: 攻撃をガードしたら、ガード硬直明けに即座にブロウで反撃する
		agent.pendingCounterBlow = true
		agent.forcedGuardUntil = 0
		return
	end

	-- ジャストガード成功時は一定確率で 5F 以内にパリィを発動する
	if isJustGuard and math.random() < aiCfg.PARRY_AFTER_JUST_GUARD_CHANCE then
		agent.plannedParryAt = now + randRange(1, CombatConfig.PARRY_ATTACK.INPUT_WINDOW) / FRAME_RATE
		agent.pendingCounterSlash = false
		return
	end

	-- ガード成功時の有利フレームを活かし、高確率で反撃の剣撃を狙う
	if math.random() < aiCfg.COUNTER_SLASH_CHANCE then
		agent.pendingCounterSlash = true
	end
end

-- ブレイクショットが成立した瞬間、対象 NPC の硬直を命中終了（ACTIVE_END）まで延長保持し、ひるみ後半の起き上がり割り込みを防ぐ
function CombatNpcAI.extendStunForBreakShot(model: Model, holdDuration: number)
	local agent = agents[model]
	if not agent or agent.dead or holdDuration <= 0 then
		return
	end

	local now = os.clock()
	agent.attackToken += 1
	agent.dodgeToken += 1
	agent.slashSkillToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.plannedParryAt = 0
	agent.slashWindowEndAt = 0
	agent.slashDodgeCancelStartAt = 0
	agent.slashDodgeCancelUntil = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.jumpSlashPhase = "None"
	agent.jumpSlashLandedAt = 0
	agent.jumpSlashEndAt = 0
	agent.jumpSlashHolding = false
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.pendingCounterSlash = false
	agent.pendingFollowupCombo3 = false
	agent.pendingCounterCombo3 = false
	agent.pendingCounterCombo3Guard = false
	agent.pendingCounterBlow = false
	agent.pendingAfterSlash2 = false
	agent.pendingAfterRecoil = false
	agent.pendingSlash3Guard = nil
	agent.forcedGuardUntil = 0
	agent.forcedNoGuardUntil = 0
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingSlashSkillBreakShot = false
	agent.state = "Stunned"
	agent.stunEndTime = math.max(agent.stunEndTime, now + holdDuration)

	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcBurnMove(agent)
	stopNpcJumpBoost(agent)
	finishNpcSmiteArc(agent, false)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, 0)
	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(0)
	end
	if agent.jumpTrack and agent.jumpTrack.IsPlaying then
		agent.jumpTrack:Stop(0)
	end
	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsDropKickSuperArmor", false)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	if hooks and hooks.broadcastNpcDodgeEnd then
		hooks.broadcastNpcDodgeEnd(agent.model)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
end

-- ボディスラム等で相手が掴まれた際に、AI の移動・攻撃・ガード・向き補間（AlignOrientation）を完全に一時停止する
function CombatNpcAI.onGrabbed(model: Model, holdDuration: number)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end

	local now = os.clock()
	agent.attackToken += 1
	agent.dodgeToken += 1
	agent.invincibleUntil = 0
	agent.dodgeEndTime = 0
	agent.plannedDashAttackAt = 0
	agent.plannedSlashCancelAt = 0
	agent.plannedSkillCancelAt = 0
	agent.plannedRecoilSkillCancelAt = 0
	agent.skillCancelUntil = 0
	agent.slashWindowEndAt = 0
	agent.jumpSlashEndAt = 0
	agent.jumpSlashHolding = false
	agent.isRecoilStunned = false
	agent.plannedRecoilCancelAt = 0
	agent.pendingCounterSlash = false
	agent.pendingFollowupCombo3 = false
	agent.pendingCounterCombo3 = false
	agent.pendingCounterCombo3Guard = false
	agent.pendingCounterBlow = false
	agent.pendingAfterSlash2 = false
	agent.pendingAfterRecoil = false
	agent.pendingSlash3Guard = nil
	agent.forcedGuardUntil = 0
	agent.forcedNoGuardUntil = 0
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.pendingSlashSkillBreakShot = false
	agent.state = "Stunned"
	agent.stunEndTime = math.max(agent.stunEndTime, now + holdDuration)

	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcBurnMove(agent)
	stopNpcJumpBoost(agent)
	finishNpcSmiteArc(agent, false)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, 0)
	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(0)
	end
	if agent.jumpTrack and agent.jumpTrack.IsPlaying then
		agent.jumpTrack:Stop(0)
	end
	agent.alignOrientation.Enabled = false
	agent.slashSkillSuperArmorEndAt = 0
	agent.smiteToken += 1
	agent.smiteSuperArmorEndAt = 0
	agent.bodySlamThrowing = false
	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsDropKickSuperArmor", false)
	agent.model:SetAttribute("IsBodySlamming", false)
	agent.model:SetAttribute("IsGrabSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", false)
	agent.model:SetAttribute("IsBlowSuperArmor", false)
	agent.model:SetAttribute("IsSmiting", false)
	agent.model:SetAttribute("IsSmiteSuperArmor", false)
	agent.model:SetAttribute("IsIchimonjiing", false)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("IsGuardStunned", false)
	agent.model:SetAttribute("ComboStep", 0)
	if hooks and hooks.broadcastNpcDodgeEnd then
		hooks.broadcastNpcDodgeEnd(agent.model)
	end
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
end

-- ボディスラムの異常中断・解放時に残りダウン硬直時間を再設定し、硬直終了後に AlignOrientation を復帰させる
function CombatNpcAI.onGrabReleased(model: Model, remainingStunDuration: number)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end

	local now = os.clock()
	if remainingStunDuration > 0 then
		agent.state = "Stunned"
		agent.stunEndTime = now + remainingStunDuration
		agent.alignOrientation.Enabled = false
		agent.humanoid:Move(Vector3.zero, false)
		agent.humanoid.WalkSpeed = 0
	else
		agent.stunEndTime = 0
		agent.alignOrientation.Enabled = true
	end
end

-- 敵 NPC の燃焼（燃えパニック走り：180F・攻撃ガード不可・スーパーアーマー）開始
function CombatNpcAI.onBurnStarted(model: Model, duration: number): boolean
	local agent = agents[model]
	if not agent or agent.dead then
		return false
	end
	local burnCfg = CombatConfig.ELEMENT_STATUS.BURN
	local fadeTime = burnCfg.FADE_TIME / FRAME_RATE
	local now = os.clock()

	agent.attackToken += 1
	agent.dodgeToken += 1
	agent.slashSkillToken += 1
	agent.blowToken += 1
	agent.smiteToken += 1
	agent.stunToken += 1
	agent.isActivated = true
	agent.model:SetAttribute("NpcActivated", true)

	stopNpcLunge(agent)
	stopNpcTackleMove(agent)
	stopNpcBurnMove(agent)
	stopNpcJumpBoost(agent)
	finishNpcSmiteArc(agent, false)
	setNpcGunShieldStance(agent, false)
	setNpcGuard(agent, false)
	stopNpcLocomotion(agent, fadeTime)
	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(fadeTime)
	end
	for _, oldTrack in agent.dodgeTracks do
		if oldTrack.IsPlaying then
			oldTrack:Stop(fadeTime)
		end
	end
	if hooks and hooks.setNpcShieldVisible then
		hooks.setNpcShieldVisible(agent.model, true)
	end
	if hooks and hooks.setNpcSwordVisible then
		hooks.setNpcSwordVisible(agent.model, true)
	end

	agent.state = "Burning"
	agent.burnEndAt = now + duration
	agent.stunEndTime = 0
	agent.isRecoilStunned = false
	agent.slashWindowEndAt = 0
	agent.slashSkillSuperArmorEndAt = 0
	agent.blowSuperArmorEndAt = 0
	agent.smiteSuperArmorEndAt = 0
	agent.bodySlamThrowing = false
	agent.comboStep = 0
	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsSlashSkilling", false)
	agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsTackling", false)
	agent.model:SetAttribute("IsTacklePostWalking", false)
	agent.model:SetAttribute("IsDropKicking", false)
	agent.model:SetAttribute("IsDropKickSuperArmor", false)
	agent.model:SetAttribute("IsBodySlamming", false)
	agent.model:SetAttribute("IsGrabSuperArmor", false)
	agent.model:SetAttribute("IsBlowing", false)
	agent.model:SetAttribute("IsBlowSuperArmor", false)
	agent.model:SetAttribute("IsSmiting", false)
	agent.model:SetAttribute("IsSmiteSuperArmor", false)
	agent.model:SetAttribute("IsIchimonjiing", false)
	agent.model:SetAttribute("IsJumpSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsParrying", false)
	agent.model:SetAttribute("IsDodging", false)
	agent.model:SetAttribute("IsInvincible", false)
	agent.model:SetAttribute("IsBurning", true)
	agent.model:SetAttribute("ComboStep", 0)

	local look = agent.rootPart.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	agent.burnDirXZ = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
	agent.burnNextTurnAt = now + 0.35 + math.random() * 0.35

	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
	agent.alignOrientation.Enabled = true
	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, agent.burnDirXZ)

	local att = Instance.new("Attachment")
	att.Name = "NpcBurnPanicAttachment"
	att.Parent = agent.rootPart
	local lv = Instance.new("LinearVelocity")
	lv.Name = "NpcBurnPanicVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = math.huge
	lv.PlaneVelocity = Vector2.new(agent.burnDirXZ.X * burnCfg.RUN_SPEED, agent.burnDirXZ.Z * burnCfg.RUN_SPEED)
	lv.Parent = agent.rootPart
	agent.burnMoveAtt = att
	agent.burnMoveVel = lv

	if agent.burnPanicTrack then
		agent.burnPanicTrack:Play(fadeTime, 1, burnCfg.PLAYBACK_SPEED)
		agent.burnPanicTrack:AdjustSpeed(burnCfg.PLAYBACK_SPEED)
		agent.activeAttackTrack = agent.burnPanicTrack
	end
	return true
end

-- 敵 NPC の燃焼終了・通常行動復帰
function CombatNpcAI.onBurnEnded(model: Model)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end
	stopNpcBurnMove(agent)
	if agent.burnPanicTrack and agent.burnPanicTrack.IsPlaying then
		agent.burnPanicTrack:Stop(CombatConfig.ELEMENT_STATUS.BURN.FADE_TIME / FRAME_RATE)
	end
	agent.burnEndAt = 0
	if model.Parent then
		model:SetAttribute("IsBurning", false)
	end
	if agent.state == "Burning" then
		agent.state = "ApproachOpen"
		agent.nextDecisionAt = os.clock() + 18 / FRAME_RATE
	end
end

-- 敵 NPC のボディスラム掴み判定がまだ有効かどうかを返す
function CombatNpcAI.isNpcBodySlamGrabActive(model: Model, expectedToken: number): boolean
	local agent = agents[model]
	if not agent or agent.dead then
		return false
	end
	return agent.state == "BodySlamming" and (not agent.bodySlamThrowing) and agent.attackToken == expectedToken
end

-- 敵 NPC のボディスラム掴み成立：投げモーション（64F）へ切り替え、サーバー側放物線移動のため向き補間を一時停止する
function CombatNpcAI.onNpcBodySlamConnected(model: Model, expectedToken: number, throwDuration: number)
	local agent = agents[model]
	if not agent or agent.dead or agent.attackToken ~= expectedToken then
		return
	end
	agent.state = "BodySlamming"
	agent.bodySlamThrowing = true
	agent.attackEndTime = os.clock() + throwDuration
	agent.alignOrientation.Enabled = false
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
	if agent.bodySlamGrabTrack and agent.bodySlamGrabTrack.IsPlaying then
		agent.bodySlamGrabTrack:Stop(2 / FRAME_RATE)
	end
	if agent.bodySlamThrowTrack then
		agent.bodySlamThrowTrack:Play(2 / FRAME_RATE, 1, 1)
		agent.bodySlamThrowTrack:AdjustSpeed(1)
		agent.activeAttackTrack = agent.bodySlamThrowTrack
	end
end

-- 敵 NPC のボディスラム投げ完了・中断時に通常行動へ復帰させる
function CombatNpcAI.onNpcBodySlamFinished(model: Model, _aborted: boolean)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end
	local fadeTime = CombatConfig.BODY_SLAM_SKILL.FADE_TIME / FRAME_RATE
	agent.bodySlamThrowing = false
	agent.alignOrientation.Enabled = true
	if agent.bodySlamGrabTrack and agent.bodySlamGrabTrack.IsPlaying then
		agent.bodySlamGrabTrack:Stop(fadeTime)
	end
	if agent.bodySlamThrowTrack and agent.bodySlamThrowTrack.IsPlaying then
		agent.bodySlamThrowTrack:Stop(fadeTime)
	end
	if agent.state == "BodySlamming" then
		local curNow = os.clock()
		local cfg = CombatConfig.NPC_AI_SETTINGS
		agent.state = "ApproachGuard"
		agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
		pickNewFootwork(agent, curNow)
	end
end

function CombatNpcAI.register(model: Model)
	local isCombatNpc = model:GetAttribute("IsCombatNPC") == true
	local isCounterCombo3Dummy = model:GetAttribute("CounterCombo3Dummy") == true
	local isBlowCounterDummy = model:GetAttribute("BlowCounterDummy") == true
	if (not isCombatNpc and not isCounterCombo3Dummy and not isBlowCounterDummy) or agents[model] then
		return
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local rootPart = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or not rootPart:IsA("BasePart") then
		return
	end

	humanoid.AutoRotate = false
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	humanoid.WalkSpeed = aiCfg.WALK_SPEED

	-- サーバー側で踏み込み・被弾停止を安定制御するため、未固定パーツの NetworkOwner をサーバーに固定する
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") and not desc.Anchored then
			pcall(function()
				desc:SetNetworkOwner(nil)
			end)
		end
	end

	local existingAnimator = humanoid:FindFirstChildOfClass("Animator")
	local animator: Animator
	if existingAnimator then
		animator = existingAnimator
	else
		local created = Instance.new("Animator")
		created.Parent = humanoid
		animator = created
	end

	local slashTracks: { [number]: AnimationTrack } = {}
	for step = 1, CombatConfig.MAX_COMBO_STEP do
		local cfg = CombatConfig.getAttackConfig(step)
		local track = loadTrack(animator, cfg.ANIMATION_ID, Enum.AnimationPriority.Action, false)
		if track then
			slashTracks[step] = track
		end
	end

	local walkTrack = loadTrack(animator, aiCfg.WALK_ANIMATION_ID, Enum.AnimationPriority.Movement, true)
	local locomotionTracks: { [string]: AnimationTrack } = {}
	for name, animId in MOVE_CFG.ANIMATION_IDS do
		if name ~= "Jump" then
			local track = loadTrack(animator, animId, Enum.AnimationPriority.Movement, true)
			if track then
				locomotionTracks[name] = track
			end
		end
	end
	local guardTrack = loadTrack(animator, CombatConfig.GUARD_ANIMATION_ID, Enum.AnimationPriority.Action2, true)
	local gunShieldStanceTrack = loadTrack(animator, CombatConfig.GUN_SHIELD_STANCE.ANIMATION_ID, Enum.AnimationPriority.Action2, true)
	local jumpTrack = loadTrack(animator, MOVE_CFG.ANIMATION_IDS.Jump or "", Enum.AnimationPriority.Movement, false)
	local kickTrack = loadTrack(animator, CombatConfig.KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local mmaKickTrack = loadTrack(animator, CombatConfig.MMA_KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local spinKickTrack = loadTrack(animator, CombatConfig.SPIN_KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local parryTrack = loadTrack(animator, CombatConfig.PARRY_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local breakShotTrack = loadTrack(animator, CombatConfig.BREAK_SHOT.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local slashSkillTrack = loadTrack(animator, CombatConfig.SLASH_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local tackleTrack = loadTrack(animator, CombatConfig.TACKLE_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, true)
	local dropKickTrack = loadTrack(animator, CombatConfig.DROP_KICK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local bodySlamGrabTrack = loadTrack(animator, CombatConfig.BODY_SLAM_SKILL.GRAB_ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local bodySlamThrowTrack = loadTrack(animator, CombatConfig.BODY_SLAM_SKILL.THROW_ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local smiteTrack = loadTrack(animator, CombatConfig.SMITE_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local ichimonjiTrack = loadTrack(animator, CombatConfig.ICHIMONJI_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local stabTrack = loadTrack(animator, CombatConfig.STAB_SKILL.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
	local burnPanicTrack = loadTrack(animator, CombatConfig.ELEMENT_STATUS.BURN.ANIMATION_ID, Enum.AnimationPriority.Action4, true)
	local jumpSlashTrack = loadTrack(animator, CombatConfig.JUMP_SLASH_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)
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

	-- テンプレート複製等で古い向き制御が残っていた場合は必ず除去してから 1 つだけ生成する
	for _, existing in rootPart:GetChildren() do
		if existing.Name == "NpcFaceOrientation" or existing.Name == "NpcFaceAttachment" or existing:IsA("AlignOrientation") then
			existing:Destroy()
		end
	end

	local initLook = rootPart.CFrame.LookVector
	local initFlatLook = Vector3.new(initLook.X, 0, initLook.Z)
	local initRot = if initFlatLook.Magnitude > 1e-4 then CFrame.lookAt(Vector3.zero, initFlatLook.Unit) else CFrame.identity

	local alignAtt = Instance.new("Attachment")
	alignAtt.Name = "NpcFaceAttachment"
	alignAtt.Parent = rootPart

	local alignOri = Instance.new("AlignOrientation")
	alignOri.Name = "NpcFaceOrientation"
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = alignAtt
	alignOri.MaxTorque = 100000
	alignOri.Responsiveness = aiCfg.TURN_RESPONSIVENESS
	alignOri.CFrame = initRot
	alignOri.Parent = rootPart

	local now = os.clock()
	local isPurpleRanged = (not isCounterCombo3Dummy and not isBlowCounterDummy) and (model:GetAttribute("NpcArchetype") == "RangedPurple")
	local isMapEnemy = (model:GetAttribute("IsThreeLaneMapEnemy") == true)
	local isKingBoss = (model:GetAttribute("IsKingBoss") == true)
	local rawTowerId = model:GetAttribute("TowerId")
	local towerId: string? = if typeof(rawTowerId) == "string" then rawTowerId else nil
	local skillAttr = model:GetAttribute("NpcSkill")
	local assignedSkill: "None" | "Tackle" | "SlashSkill" | "BodySlam" | "Blow" | "Smite" | "Ichimonji" | "Stab" | "All" = "None"
	if isBlowCounterDummy then
		assignedSkill = "Blow"
	elseif not isCounterCombo3Dummy and not isPurpleRanged then
		if skillAttr == "Tackle" or skillAttr == "SlashSkill" or skillAttr == "BodySlam" or skillAttr == "Blow" or skillAttr == "Smite" or skillAttr == "Ichimonji" or skillAttr == "Stab" or skillAttr == "All" then
			assignedSkill = skillAttr
		end
	end
	local startActivated: boolean
	if isCounterCombo3Dummy or isBlowCounterDummy then
		startActivated = true
	elseif isMapEnemy then
		startActivated = (model:GetAttribute("ForceActivated") == true)
	else
		startActivated = (not aiCfg.WAIT_FOR_PLAYER_HIT_TO_START) or combatEngaged
	end
	if not startActivated or isCounterCombo3Dummy or isBlowCounterDummy then
		humanoid.WalkSpeed = 0
	end
	local agent: NpcAgent = {
		model = model,
		humanoid = humanoid,
		rootPart = rootPart,
		alignAttachment = alignAtt,
		alignOrientation = alignOri,
		walkTrack = walkTrack,
		locomotionTracks = locomotionTracks,
		currentLocoName = nil,
		currentLocoSpeed = 0,
		guardTrack = guardTrack,
		gunShieldStanceTrack = gunShieldStanceTrack,
		jumpTrack = jumpTrack,
		kickTrack = kickTrack,
		mmaKickTrack = mmaKickTrack,
		spinKickTrack = spinKickTrack,
		parryTrack = parryTrack,
		breakShotTrack = breakShotTrack,
		slashSkillTrack = slashSkillTrack,
		tackleTrack = tackleTrack,
		dropKickTrack = dropKickTrack,
		bodySlamGrabTrack = bodySlamGrabTrack,
		bodySlamThrowTrack = bodySlamThrowTrack,
		smiteTrack = smiteTrack,
		ichimonjiTrack = ichimonjiTrack,
		stabTrack = stabTrack,
		burnPanicTrack = burnPanicTrack,
		jumpSlashTrack = jumpSlashTrack,
		slashTracks = slashTracks,
		dodgeTracks = dodgeTracks,
		dashAttackTracks = dashAttackTracks,
		activeAttackTrack = nil,
		attackToken = 0,
		dodgeToken = 0,
		stunToken = 0,
		slashSkillToken = 0,
		isActivated = startActivated,
		isCounterCombo3Dummy = isCounterCombo3Dummy,
		isBlowCounterDummy = isBlowCounterDummy,
		isPurpleRanged = isPurpleRanged,
		isMapEnemy = isMapEnemy,
		isKingBoss = isKingBoss,
		towerId = towerId,
		assignedSkill = assignedSkill,
		purpleInMeleeMode = false,
		purplePhase = "Fire",
		purplePhaseUntil = now + randRange(aiCfg.PURPLE_RANGED_FIRE_PHASE_MIN, aiCfg.PURPLE_RANGED_FIRE_PHASE_MAX) / FRAME_RATE,
		pendingCounterCombo3 = false,
		pendingCounterCombo3Guard = false,
		pendingCounterBlow = false,
		state = "Idle",
		isGuarding = false,
		isGunShieldStance = false,
		isSprinting = false,
		comboStep = 0,
		targetComboMax = 1,
		isSuddenMidCombo = false,
		comboLandedHit = false,
		canChainAt = 0,
		kickCanChainAt = 0,
		slashSkillCancelStartAt = 0,
		plannedKickBranch = nil,
		attackEndTime = 0,
		retreatEndTime = 0,
		slashWindowEndAt = 0,
		slashDodgeCancelStartAt = 0,
		slashDodgeCancelUntil = 0,
		plannedSlashCancelAt = 0,
		slashSkillCooldownUntil = 0,
		slashSkillSuperArmorEndAt = 0,
		tackleCooldownUntil = 0,
		tackleEndAt = 0,
		tacklePostWalkEndAt = 0,
		tackleDirXZ = Vector3.new(0, 0, -1),
		tackleWantDropKick = false,
		tackleMoveAtt = nil,
		tackleMoveVel = nil,
		dropKickSuperArmorEndAt = 0,
		bodySlamCooldownUntil = 0,
		blowCooldownUntil = 0,
		blowToken = 0,
		blowSuperArmorEndAt = 0,
		smiteCooldownUntil = 0,
		smiteToken = 0,
		smiteSuperArmorEndAt = 0,
		smiteArc = nil,
		ichimonjiCooldownUntil = 0,
		stabCooldownUntil = 0,
		burnEndAt = 0,
		burnDirXZ = Vector3.new(0, 0, -1),
		burnNextTurnAt = 0,
		burnMoveAtt = nil,
		burnMoveVel = nil,
		bodySlamThrowing = false,
		plannedSkillCancelAt = 0,
		plannedRecoilSkillCancelAt = 0,
		skillCancelUntil = 0,
		jumpSlashPhase = "None",
		jumpSlashStartAt = 0,
		jumpSlashApexAt = 0,
		jumpSlashHolding = false,
		jumpSlashLandedAt = 0,
		jumpSlashEndAt = 0,
		jumpSlashCooldownUntil = 0,
		jumpBoostSpeed = 0,
		jumpBoostDirXZ = Vector3.new(0, 0, -1),
		jumpBoostAtt = nil,
		jumpBoostVel = nil,
		plannedDashJumpSlashAt = 0,
		ammo = CombatConfig.RANGED_COMBAT.MAX_AMMO,
		lastShotTime = 0,
		rangedIdleTime = 0,
		ammoRegenAccum = 0,
		barrelIndex = 1,
		rangedBurstRemaining = 0,
		rangedNextBurstAt = 0,
		lastPitchSyncAt = 0,
		lastSyncedPitch = 0,
		antiRangedTactic = nil,
		antiRangedNextSwitchAt = 0,
		wasTargetRanged = false,
		isRecoilStunned = false,
		plannedRecoilCancelAt = 0,
		dodgeDirKey = "Forward",
		dodgeStartPos = Vector3.zero,
		dodgeMoveDirXZ = Vector3.new(0, 0, -1),
		dodgeEndTime = 0,
		dodgeCooldownUntil = 0,
		invincibleUntil = 0,
		plannedDashAttackAt = 0,
		stamina = CombatConfig.STAMINA_SETTINGS.INITIAL_STAMINA,
		isBurnout = false,
		lastStaminaConsumeTime = 0,
		sprintStaminaTimer = 0,
		forcedGuardUntil = 0,
		forcedNoGuardUntil = 0,
		stunEndTime = 0,
		guardStunEndTime = 0,
		plannedParryAt = 0,
		pendingCounterSlash = false,
		pendingFollowupCombo3 = false,
		pendingSlashSkillBreakShot = false,
		pendingAfterSlash2 = false,
		pendingAfterRecoil = false,
		pendingSlash3Guard = nil,
		playerGuardTime = 0,
		playerGuardKickThreshold = randRange(aiCfg.PLAYER_GUARD_KICK_DELAY_MIN, aiCfg.PLAYER_GUARD_KICK_DELAY_MAX) / FRAME_RATE,
		kickCooldownUntil = 0,
		nextDecisionAt = now + 48 / FRAME_RATE,
		nextMidSuddenAt = now + randRange(aiCfg.MID_SUDDEN_COMBO_INTERVAL_MIN, aiCfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE,
		nextDashJumpCheckAt = now + aiCfg.DASH_JUMP_SLASH_CHECK_INTERVAL / FRAME_RATE,
		nextStrafeSwitchAt = now + 30 / FRAME_RATE,
		midWalkNoGuard = (math.random() < aiCfg.MID_NO_GUARD_CHANCE),
		farWalkNoGuard = (math.random() < aiCfg.FAR_NO_GUARD_CHANCE),
		closeWalkNoGuard = (math.random() < aiCfg.CLOSE_NO_GUARD_CHANCE),
		sideSprintEndAt = 0,
		sideSprintCooldownUntil = 0,
		sideSprintDirSign = if math.random() < 0.5 then -1 else 1,
		sideSprintDepthBias = 0,
		strafeSign = 1,
		depthBias = 0.65,
		activeLunge = nil,
		heartbeatConn = nil,
		dead = false,
	}
	agents[model] = agent

	model:SetAttribute("NpcActivated", startActivated)
	model:SetAttribute("IsGuarding", false)
	model:SetAttribute("GuardStartedAt", 0)
	model:SetAttribute("IsGunShieldStance", false)
	model:SetAttribute("GunShieldAimPitch", 0)
	model:SetAttribute("IsSlashing", false)
	model:SetAttribute("IsSlashSkilling", false)
	model:SetAttribute("IsTackling", false)
	model:SetAttribute("IsTacklePostWalking", false)
	model:SetAttribute("IsDropKicking", false)
	model:SetAttribute("IsDropKickSuperArmor", false)
	model:SetAttribute("IsJumpSlashing", false)
	model:SetAttribute("IsKicking", false)
	model:SetAttribute("IsParrying", false)
	model:SetAttribute("IsDodging", false)
	model:SetAttribute("IsInvincible", false)
	model:SetAttribute("IsSprinting", false)
	model:SetAttribute("IsRetreating", false)
	model:SetAttribute("Stamina", CombatConfig.STAMINA_SETTINGS.INITIAL_STAMINA)
	model:SetAttribute("IsBurnout", false)
	model:SetAttribute("ComboStep", 0)

	if isMapEnemy then
		model:GetAttributeChangedSignal("ForceActivated"):Connect(function()
			if not agent.dead and model:GetAttribute("ForceActivated") == true then
				agent.isActivated = true
				model:SetAttribute("NpcActivated", true)
			end
		end)
	end

	humanoid.Died:Connect(function()
		cleanupAgent(model)
	end)
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			cleanupAgent(model)
		end
	end)

	agent.heartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
		if agent.dead or not model.Parent or humanoid.Health <= 0 then
			cleanupAgent(model)
			return
		end

		local curNow = os.clock()
		local cfg = CombatConfig.NPC_AI_SETTINGS

		-- 0.0. 燃焼（燃えパニック走り：180F・攻撃ガード不可・スーパーアーマー）最優先ループ
		if agent.state == "Burning" then
			local burnCfg = CombatConfig.ELEMENT_STATUS.BURN
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			if curNow >= agent.burnEndAt then
				CombatNpcAI.onBurnEnded(agent.model)
				return
			end
			local rayParams = RaycastParams.new()
			rayParams.FilterType = Enum.RaycastFilterType.Exclude
			rayParams.FilterDescendantsInstances = { agent.model }
			local wallHit = workspace:Raycast(agent.rootPart.Position + Vector3.new(0, 1.0, 0), agent.burnDirXZ * 5.0, rayParams)
			if wallHit or curNow >= agent.burnNextTurnAt then
				local turnRad = if wallHit
					then math.rad(math.random(110, 175) * (if math.random() < 0.5 then -1 else 1))
					else math.rad(math.random(-85, 85))
				local rotated = CFrame.Angles(0, turnRad, 0):VectorToWorldSpace(agent.burnDirXZ)
				local flatRot = Vector3.new(rotated.X, 0, rotated.Z)
				if flatRot.Magnitude > 1e-4 then
					agent.burnDirXZ = flatRot.Unit
				end
				agent.burnNextTurnAt = curNow + 0.35 + math.random() * 0.45
			end
			agent.alignOrientation.Enabled = true
			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, agent.burnDirXZ)
			if agent.burnMoveVel and agent.burnMoveVel.Parent then
				agent.burnMoveVel.PlaneVelocity = Vector2.new(
					agent.burnDirXZ.X * burnCfg.RUN_SPEED,
					agent.burnDirXZ.Z * burnCfg.RUN_SPEED
				)
			end
			return
		end

		-- 0. 初期待機状態：
		-- ・3レーンマップのタワー敵: プレイヤーが 40 スタッド以内に入ったら攻撃態勢へ移行（キングは赤城解放まで待機）
		-- ・練習場の敵: プレイヤーが攻撃をヒットさせるまで待機
		if not agent.isActivated and agent.state ~= "Stunned" then
			if agent.isMapEnemy and not agent.isKingBoss then
				local aggroRange = CombatConfig.THREE_LANE_MATCH.TOWER_AGGRO_RANGE
				local myPos = agent.rootPart.Position
				for _, player in Players:GetPlayers() do
					if player:GetAttribute("IsLoggedIn") ~= true then
						continue
					end
					local pChar = player.Character
					local pHum = pChar and pChar:FindFirstChildOfClass("Humanoid")
					local pRoot = pChar and pChar:FindFirstChild("HumanoidRootPart")
					if pHum and pHum.Health > 0 and pRoot and pRoot:IsA("BasePart") then
						local horizDist = Vector3.new(pRoot.Position.X - myPos.X, 0, pRoot.Position.Z - myPos.Z).Magnitude
						if horizDist <= aggroRange then
							agent.isActivated = true
							agent.model:SetAttribute("NpcActivated", true)
							break
						end
					end
				end
			end
			if not agent.isActivated then
				setNpcGuard(agent, false)
				setWalkAnimPlaying(agent, false)
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				return
			end
		end

		-- 0.5. NPC_3連撃（CounterCombo3Dummy）専用ループ：
		-- ・攻撃を当てられたとき: 硬直明けに 1 回だけ 3 連撃を出し、終了後は待機に戻る
		-- ・自分の攻撃をガードされたとき: 弾かれ硬直が切れた瞬間に 30F だけガードする
		-- ・その 30F ガード中にプレイヤーの剣撃をガード成功したとき: ガード硬直明けにそのまま 3 連撃で反撃する
		if agent.isCounterCombo3Dummy then
			local function getCounterDummyFaceDir(targetRoot: BasePart?): Vector3
				local fDir = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
				if targetRoot then
					local toT = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
					if toT.Magnitude > 1e-4 then
						return toT.Unit
					end
				end
				if fDir.Magnitude > 1e-4 then
					return fDir.Unit
				end
				return Vector3.new(0, 0, -1)
			end

			if agent.state == "Stunned" then
				if curNow < agent.stunEndTime then
					if agent.model:GetAttribute("IsKnockdownInvincible") == true then
						local _, tRoot = findNearestPlayerTarget(agent)
						if tRoot then
							local fDir = getCounterDummyFaceDir(tRoot)
							agent.alignOrientation.Enabled = true
							agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
						end
					end
					enforceNpcStunStop(agent)
					return
				end
				if hooks and hooks.stopHitReaction then
					hooks.stopHitReaction(agent.model, 6 / FRAME_RATE)
				end
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getCounterDummyFaceDir(targetRoot)
				if agent.pendingCounterCombo3Guard then
					agent.pendingCounterCombo3Guard = false
					agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
					agent.state = "ApproachGuard"
					agent.forcedGuardUntil = curNow + COUNTER_COMBO3_RECOIL_GUARD_DURATION / FRAME_RATE
					setNpcGuard(agent, true)
					return
				end
				if agent.pendingCounterCombo3 then
					agent.pendingCounterCombo3 = false
					agent.targetComboMax = CombatConfig.MAX_COMBO_STEP
					startNpcSlashStep(agent, 1, fDir, curNow, false)
					return
				end
				agent.state = "Idle"
				return
			elseif agent.state == "Slashing" then
				local _, targetRoot = findNearestPlayerTarget(agent)
				updateNpcLunge(agent, curNow, dt, targetRoot)
				if agent.comboStep < agent.targetComboMax and curNow >= agent.canChainAt then
					local fDir = getCounterDummyFaceDir(targetRoot)
					startNpcSlashStep(agent, agent.comboStep + 1, fDir, curNow, false)
					return
				end
				if curNow >= agent.attackEndTime then
					stopNpcLunge(agent)
					agent.comboStep = 0
					agent.isSuddenMidCombo = false
					agent.comboLandedHit = false
					agent.slashWindowEndAt = 0
					agent.model:SetAttribute("IsSlashing", false)
					agent.model:SetAttribute("ComboStep", 0)
					agent.state = "Idle"
				end
				return
			elseif curNow < agent.guardStunEndTime then
				-- 30F ガード成功後の短いガード硬直中
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				setWalkAnimPlaying(agent, false)
				setNpcGuard(agent, true)
				return
			elseif agent.pendingCounterCombo3 then
				-- 30F ガードでプレイヤーの剣撃をガード成功した直後：そのまま 3 連撃で反撃
				agent.pendingCounterCombo3 = false
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getCounterDummyFaceDir(targetRoot)
				agent.targetComboMax = CombatConfig.MAX_COMBO_STEP
				startNpcSlashStep(agent, 1, fDir, curNow, false)
				return
			elseif curNow < agent.forcedGuardUntil then
				-- 弾かれ硬直明けの 30F ガード維持
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getCounterDummyFaceDir(targetRoot)
				agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
				agent.state = "ApproachGuard"
				setNpcGuard(agent, true)
				setWalkAnimPlaying(agent, false)
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				return
			end

			agent.state = "Idle"
			setNpcGuard(agent, false)
			setWalkAnimPlaying(agent, false)
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			return
		end

		-- 0.55. ぶっとばし（BlowCounterDummy）専用ループ：
		-- ・通常時はその場で常にガード姿勢を維持し、プレイヤーの方へ向き直る
		-- ・攻撃をガードしたとき、または攻撃を喰らったとき：硬直明けに即座にブロウを撃ち、終了後はガードへ戻る
		if agent.isBlowCounterDummy then
			local function getBlowDummyFaceDir(targetRoot: BasePart?): Vector3
				local fDir = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
				if targetRoot then
					local toT = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
					if toT.Magnitude > 1e-4 then
						return toT.Unit
					end
				end
				if fDir.Magnitude > 1e-4 then
					return fDir.Unit
				end
				return Vector3.new(0, 0, -1)
			end

			if agent.state == "Stunned" then
				if curNow < agent.stunEndTime then
					if agent.model:GetAttribute("IsKnockdownInvincible") == true then
						local _, tRoot = findNearestPlayerTarget(agent)
						if tRoot then
							local fDir = getBlowDummyFaceDir(tRoot)
							agent.alignOrientation.Enabled = true
							agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
						end
					end
					enforceNpcStunStop(agent)
					return
				end
				if hooks and hooks.stopHitReaction then
					hooks.stopHitReaction(agent.model, 6 / FRAME_RATE)
				end
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getBlowDummyFaceDir(targetRoot)
				if agent.pendingCounterBlow then
					agent.pendingCounterBlow = false
					agent.blowCooldownUntil = 0
					startNpcBlow(agent, fDir, curNow)
					return
				end
				agent.alignOrientation.Enabled = true
				agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
				agent.state = "ApproachGuard"
				setNpcGuard(agent, true)
				return
			elseif agent.state == "Blowing" then
				local _, targetRoot = findNearestPlayerTarget(agent)
				if agent.blowSuperArmorEndAt > 0 and curNow >= agent.blowSuperArmorEndAt then
					agent.blowSuperArmorEndAt = 0
					agent.model:SetAttribute("IsBlowSuperArmor", false)
				end
				updateNpcLunge(agent, curNow, dt, targetRoot)
				if curNow >= agent.attackEndTime then
					stopNpcLunge(agent)
					agent.blowSuperArmorEndAt = 0
					agent.model:SetAttribute("IsSlashing", false)
					agent.model:SetAttribute("IsBlowing", false)
					agent.model:SetAttribute("IsBlowSuperArmor", false)
					agent.model:SetAttribute("ComboStep", 0)
					if hooks and hooks.setNpcShieldVisible then
						hooks.setNpcShieldVisible(agent.model, true)
					end
					agent.state = "ApproachGuard"
					setNpcGuard(agent, true)
				end
				return
			elseif curNow < agent.guardStunEndTime then
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				setWalkAnimPlaying(agent, false)
				setNpcGuard(agent, true)
				return
			elseif agent.pendingCounterBlow then
				agent.pendingCounterBlow = false
				agent.blowCooldownUntil = 0
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getBlowDummyFaceDir(targetRoot)
				startNpcBlow(agent, fDir, curNow)
				return
			end

			local _, targetRoot = findNearestPlayerTarget(agent)
			if targetRoot then
				local fDir = getBlowDummyFaceDir(targetRoot)
				agent.alignOrientation.Enabled = true
				agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
			end
			agent.state = "ApproachGuard"
			setNpcGuard(agent, true)
			setWalkAnimPlaying(agent, false)
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			return
		end

		-- 1. 被弾・弾かれ硬直中（スタミナ自然回復は毎フレーム更新）
		updateNpcStamina(agent, curNow, dt)
		if agent.state == "Stunned" then
			-- 対象剣撃を通常ガードで弾かれた直後：予約があれば弾かれモーションをスラッシュでキャンセルする
			if
				agent.plannedRecoilSkillCancelAt > 0
				and curNow >= agent.plannedRecoilSkillCancelAt
				and curNow <= agent.skillCancelUntil
				and canNpcUseSlashSkill(agent, curNow)
			then
				agent.plannedRecoilSkillCancelAt = 0
				local _, tRoot = findNearestPlayerTarget(agent)
				if tRoot then
					local toT = Vector3.new(tRoot.Position.X - rootPart.Position.X, 0, tRoot.Position.Z - rootPart.Position.Z)
					local fDir = if toT.Magnitude > 1e-4 then toT.Unit else Vector3.new(0, 0, -1)
					startNpcSlashSkill(agent, fDir, curNow, true)
					return
				end
			end
			-- 3連撃をガードされて弾かれた直後：予約があれば弾かれモーションをダッシュキャンセルする
			if
				agent.isRecoilStunned
				and agent.plannedRecoilCancelAt > 0
				and curNow >= agent.plannedRecoilCancelAt
				and curNow <= agent.slashDodgeCancelUntil
				and canNpcUseDodge(agent, curNow)
			then
				agent.plannedRecoilCancelAt = 0
				local _, tRoot = findNearestPlayerTarget(agent)
				if tRoot then
					local toT = Vector3.new(tRoot.Position.X - rootPart.Position.X, 0, tRoot.Position.Z - rootPart.Position.Z)
					local fDir = if toT.Magnitude > 1e-4 then toT.Unit else Vector3.new(0, 0, -1)
					local dKey = if math.random() < 0.5 then "Left" else "Right"
					startNpcDodge(agent, dKey, fDir, curNow, true)
					return
				end
			end
			if curNow < agent.stunEndTime then
				-- ダウンからの立ち上がり無敵時間中は、起き上がりながらターゲット（プレイヤー）の方へ向き直す
				if agent.model:GetAttribute("IsKnockdownInvincible") == true then
					local _, tRoot = findNearestPlayerTarget(agent)
					if tRoot then
						local toT = Vector3.new(tRoot.Position.X - rootPart.Position.X, 0, tRoot.Position.Z - rootPart.Position.Z)
						if toT.Magnitude > 1e-4 then
							agent.alignOrientation.Enabled = true
							agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, toT.Unit)
						end
					end
				end
				enforceNpcStunStop(agent)
				return
			end
			agent.isRecoilStunned = false
			agent.plannedRecoilCancelAt = 0
			agent.slashDodgeCancelStartAt = 0
			agent.slashDodgeCancelUntil = 0
			agent.alignOrientation.Enabled = true

			-- 硬直解除：再生中のひるみ・よろけ・やられモーションを停止し、3撃目（Slash3）への 80% ガード試行を最優先で処理
			if hooks and hooks.stopHitReaction then
				hooks.stopHitReaction(agent.model, 6 / FRAME_RATE)
			end
			local targetChar, targetRoot, dist = findNearestPlayerTarget(agent)
			if agent.pendingSlash3Guard ~= nil then
				local slash3Decision = agent.pendingSlash3Guard
				agent.pendingSlash3Guard = nil
				agent.pendingAfterSlash2 = false
				agent.pendingAfterRecoil = false
				if targetChar and targetRoot then
					local toT = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
					local fDir = if toT.Magnitude > 1e-4 then toT.Unit else Vector3.new(0, 0, -1)
					agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)

					if slash3Decision == "Guard" then
						-- 80%: 即座にガードして3撃目の剣撃を防ぐ
						agent.forcedNoGuardUntil = 0
						agent.state = "ApproachGuard"
						agent.forcedGuardUntil = curNow + cfg.SLASH3_GUARD_DURATION / FRAME_RATE
						setNpcGuard(agent, true)
						return
					else
						-- 20%: ガードせず3撃目に備えない（無防備状態）
						agent.forcedGuardUntil = 0
						agent.forcedNoGuardUntil = curNow + cfg.SLASH3_GUARD_DURATION / FRAME_RATE
						agent.state = "ApproachOpen"
						setNpcGuard(agent, false)
						agent.nextDecisionAt = curNow + 21 / FRAME_RATE
						return
					end
				end
			end

			if agent.pendingAfterSlash2 then
				agent.pendingAfterSlash2 = false
				if targetChar and targetRoot then
					local toT = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
					local fDir = if toT.Magnitude > 1e-4 then toT.Unit else Vector3.new(0, 0, -1)
					agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)

					if math.random() < cfg.AFTER_SLASH2_GUARD_CHANCE then
						-- 50%: 即座にガードして3発目を防ぐ
						agent.state = "ApproachGuard"
						agent.forcedGuardUntil = curNow + cfg.AFTER_SLASH2_GUARD_DURATION / FRAME_RATE
						setNpcGuard(agent, true)
						return
					else
						-- 50%: 連撃を2発まで出す
						agent.targetComboMax = 2
						startNpcSlashStep(agent, 1, fDir, curNow)
						return
					end
				end
			end

			if agent.pendingAfterRecoil then
				agent.pendingAfterRecoil = false
				if targetChar and targetRoot then
					local toT = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
					local fDir = if toT.Magnitude > 1e-4 then toT.Unit else Vector3.new(0, 0, -1)
					agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)

					if math.random() < cfg.AFTER_RECOIL_NO_GUARD_CHANCE then
						-- 50%: ガードせず、様子見（ノーガード歩行）または剣撃による暴れ（1〜2連撃）を選択
						agent.forcedGuardUntil = 0
						agent.forcedNoGuardUntil = curNow + cfg.AFTER_RECOIL_NO_GUARD_DURATION / FRAME_RATE
						if math.random() < cfg.AFTER_RECOIL_ABARE_CHANCE and dist <= cfg.ENGAGE_RANGE + 1.5 then
							agent.targetComboMax = if math.random() < cfg.COMBO2_CHANCE then 2 else 1
							startNpcSlashStep(agent, 1, fDir, curNow, false)
							return
						else
							agent.state = "ApproachOpen"
							setNpcGuard(agent, false)
							agent.nextDecisionAt = curNow + randRange(24, 42) / FRAME_RATE
							return
						end
					else
						-- 50%: ガードへ移行
						agent.forcedNoGuardUntil = 0
						agent.state = "ApproachGuard"
						setNpcGuard(agent, true)
						agent.nextDecisionAt = curNow + 21 / FRAME_RATE
						return
					end
				end
			end

			agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
			agent.nextDecisionAt = curNow + 21 / FRAME_RATE
		end

		local targetChar, targetRoot, dist = findNearestPlayerTarget(agent)
		if not targetChar or not targetRoot then
			resetNpcToWatchState(agent, curNow)
			return
		end

		-- 常に距離を監視し、50 スタッド以上離れたら様子見（状態リセット）へ移行し、近づかれたら再行動する
		if not agent.isMapEnemy and not agent.isKingBoss and dist >= cfg.MAX_RESET_DISTANCE then
			resetNpcToWatchState(agent, curNow)
			return
		end

		local targetIsRanged = isPlayerTargetInRangedMode(targetChar)
		local targetIsBurning = targetChar:GetAttribute("IsBurning") == true
		local targetIsDowned = targetChar:GetAttribute("IsDowned") == true
		updateNpcAmmo(agent, dt, agent.isGunShieldStance or targetIsRanged or targetIsBurning or targetIsDowned or (agent.isPurpleRanged and not agent.purpleInMeleeMode))

		local toTarget = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
		local faceDir = if toTarget.Magnitude > 1e-4 then toTarget.Unit else Vector3.new(0, 0, -1)

		-- 2. 蹴り・パリィモーション中（前蹴り・回転蹴り・飛び回し蹴り・パリィ）
		if agent.state == "Kicking" or agent.state == "Parrying" then
			updateNpcLunge(agent, curNow, dt, targetRoot)
			if curNow >= agent.attackEndTime then
				stopNpcLunge(agent)
				agent.model:SetAttribute("IsKicking", false)
				agent.model:SetAttribute("IsParrying", false)

				-- プレイヤーが蹴りでひるみ（ハートブレイク）になったら、50%でブレイクショット／50%で3連撃追撃！
				if agent.pendingFollowupCombo3 then
					agent.pendingFollowupCombo3 = false
					if
						targetChar:GetAttribute("IsHeartbreak") == true
						and dist <= CombatConfig.BREAK_SHOT.MAX_RANGE
						and math.random() < cfg.BREAK_SHOT_FOLLOWUP_CHANCE
					then
						startNpcBreakShot(agent, targetChar, targetRoot, faceDir, curNow)
						return
					end
					agent.targetComboMax = 3
					startNpcSlashStep(agent, 1, faceDir, curNow)
					return
				end

				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 2.5. ドッジ滑走中（予約があればダッシュジャンプ斬り または 方向別のダッシュ攻撃へ転換し無敵即時解除）
		if agent.state == "Dodging" then
			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDir)
			updateNpcLunge(agent, curNow, dt, nil)
			if
				agent.plannedDashJumpSlashAt > 0
				and curNow >= agent.plannedDashJumpSlashAt
				and curNow >= agent.jumpSlashCooldownUntil
			then
				startNpcJumpSlash(agent, faceDir, curNow, CombatConfig.JUMP_BOOST_SETTINGS.DODGE_HORIZONTAL_SPEED)
				return
			end
			if agent.plannedDashAttackAt > 0 and curNow >= agent.plannedDashAttackAt and dist <= 18.0 then
				startNpcDashAttack(agent, agent.dodgeDirKey, faceDir, curNow)
				return
			end
			if curNow >= agent.dodgeEndTime then
				stopNpcLunge(agent)
				agent.plannedDashAttackAt = 0
				agent.plannedDashJumpSlashAt = 0
				agent.model:SetAttribute("IsDodging", false)
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 2.6. ダッシュ攻撃 / ブレイクショット / スラッシュスキル / ブロウ / 一文字斬り / スタブ中
		if agent.state == "DashAttacking" or agent.state == "BreakShotting" or agent.state == "SlashSkilling" or agent.state == "Blowing" or agent.state == "Ichimonjiing" or agent.state == "Stabbing" then
			if agent.state == "SlashSkilling" and agent.slashSkillSuperArmorEndAt > 0 and curNow >= agent.slashSkillSuperArmorEndAt then
				agent.slashSkillSuperArmorEndAt = 0
				agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
	agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
			end
			if agent.state == "Blowing" and agent.blowSuperArmorEndAt > 0 and curNow >= agent.blowSuperArmorEndAt then
				agent.blowSuperArmorEndAt = 0
				agent.model:SetAttribute("IsBlowSuperArmor", false)
			end
			updateNpcLunge(agent, curNow, dt, targetRoot)
			if
				agent.state == "DashAttacking"
				and agent.plannedSkillCancelAt > 0
				and curNow >= agent.plannedSkillCancelAt
				and curNow <= agent.skillCancelUntil
				and canNpcUseSlashSkill(agent, curNow)
			then
				agent.plannedSkillCancelAt = 0
				startNpcSlashSkill(agent, faceDir, curNow, true)
				return
			end
			if curNow >= agent.attackEndTime then
				local wasSlashSkill = (agent.state == "SlashSkilling")
				local wasSkill = (agent.state == "SlashSkilling" or agent.state == "Blowing" or agent.state == "Ichimonjiing" or agent.state == "Stabbing")
				local wasBlow = (agent.state == "Blowing")
				local wantSlashBreakShot = wasSlashSkill and agent.pendingSlashSkillBreakShot
				agent.pendingSlashSkillBreakShot = false
				stopNpcLunge(agent)
				agent.slashWindowEndAt = 0
				agent.slashSkillSuperArmorEndAt = 0
				agent.blowSuperArmorEndAt = 0
				agent.plannedSkillCancelAt = 0
				agent.skillCancelUntil = 0
				agent.model:SetAttribute("IsSlashing", false)
				agent.model:SetAttribute("IsSlashSkilling", false)
				agent.model:SetAttribute("IsSlashSkillSuperArmor", false)
				agent.model:SetAttribute("IsBlowing", false)
				agent.model:SetAttribute("IsBlowSuperArmor", false)
				agent.model:SetAttribute("IsIchimonjiing", false)
				agent.model:SetAttribute("IsStabbing", false)
				agent.model:SetAttribute("IsDashUppercutSuperArmor", false)
				agent.model:SetAttribute("ComboStep", 0)
				if wasBlow and hooks and hooks.setNpcShieldVisible then
					hooks.setNpcShieldVisible(agent.model, true)
				end
				if wasSkill and targetIsRanged then
					agent.antiRangedNextSwitchAt = 0
				end
				-- スラッシュヒットでひるませた直後は 80% の確率でブレイクショットを決める
				if
					wantSlashBreakShot
					and targetChar:GetAttribute("IsHeartbreak") == true
					and dist <= (CombatConfig.BREAK_SHOT.MAX_RANGE + 2.0)
					and math.random() < cfg.SLASH_SKILL_BREAK_SHOT_CHANCE
				then
					startNpcBreakShot(agent, targetChar, targetRoot, faceDir, curNow)
					return
				end
				if not targetIsBurning and tryPostAttackDisengage(agent, faceDir, dist, curNow) then
					return
				end
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 2.61. スマイト（0F〜22F 地上溜め→22F〜50F イーズアウト上昇→50F〜62F 急降下着地衝撃波→62F〜86F 着地後隙）中
		if agent.state == "Smiting" then
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			local arc = agent.smiteArc
			if arc then
				local elapsed = curNow - arc.startTime
				if elapsed >= arc.takeoffDelay and not arc.superArmorApplied and not arc.impactTriggered then
					arc.superArmorApplied = true
					agent.smiteSuperArmorEndAt = arc.startTime + arc.impactDelay
					agent.model:SetAttribute("IsSmiteSuperArmor", true)
				end
				if elapsed >= arc.impactDelay then
					local impactCenter = arc.endPos
					local shouldTrigger = not arc.impactTriggered
					arc.impactTriggered = true
					finishNpcSmiteArc(agent, true)
					agent.smiteSuperArmorEndAt = 0
					agent.model:SetAttribute("IsSmiteSuperArmor", false)
					if shouldTrigger and hooks and hooks.startNpcSmiteImpact then
						hooks.startNpcSmiteImpact(agent.model, agent.attackToken, impactCenter)
					end
				elseif elapsed >= arc.takeoffDelay then
					if not arc.anchoredActive then
						arc.prevAnchored = agent.rootPart.Anchored
						agent.rootPart.Anchored = true
						arc.anchoredActive = true
						agent.alignOrientation.Enabled = false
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
					agent.rootPart.AssemblyLinearVelocity = Vector3.zero
					agent.rootPart.AssemblyAngularVelocity = Vector3.zero
					agent.rootPart.CFrame = CFrame.lookAt(curPos, curPos + arc.fwdUnit)
				else
					agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, agent.rootPart.AssemblyLinearVelocity.Y, 0)
				end
			end
			if curNow >= agent.attackEndTime then
				finishNpcSmiteArc(agent, false)
				agent.smiteSuperArmorEndAt = 0
				agent.model:SetAttribute("IsSmiting", false)
				agent.model:SetAttribute("IsSmiteSuperArmor", false)
				if targetIsRanged then
					agent.antiRangedNextSwitchAt = 0
				end
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 2.62. ボディスラム（掴み・投げ）中
		if agent.state == "BodySlamming" then
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			local grabTimeout = (not agent.bodySlamThrowing and curNow >= agent.attackEndTime)
			local throwTimeout = (agent.bodySlamThrowing and curNow >= agent.attackEndTime + 0.5)
			if grabTimeout or throwTimeout then
				-- 掴み空振り終了、または投げ完了通知漏れのフェイルセーフ：武器・盾と向き補間を復元して通常行動へ復帰
				agent.bodySlamThrowing = false
				agent.alignOrientation.Enabled = true
				agent.model:SetAttribute("IsBodySlamming", false)
				agent.model:SetAttribute("IsGrabSuperArmor", false)
				if hooks then
					if hooks.setNpcSwordVisible then
						hooks.setNpcSwordVisible(agent.model, true)
					end
					if hooks.setNpcShieldVisible then
						hooks.setNpcShieldVisible(agent.model, true)
					end
				end
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
				if throwTimeout and hooks and hooks.cleanupNpcBodySlam then
					hooks.cleanupNpcBodySlam(agent.model, true)
				end
			end
			return
		end

		-- 2.65. タックル走行中／後隙歩き中（60F）／ドロップキック中
		if agent.state == "Tackling" then
			local tackleCfg = CombatConfig.TACKLE_SKILL
			local blend = math.clamp(dt * 5.0, 0, 1)
			local nextDir = agent.tackleDirXZ:Lerp(faceDir, blend)
			if nextDir.Magnitude > 1e-4 then
				agent.tackleDirXZ = nextDir.Unit
			end
			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, agent.tackleDirXZ)
			if agent.tackleMoveVel then
				agent.tackleMoveVel.PlaneVelocity = Vector2.new(
					agent.tackleDirXZ.X * tackleCfg.RUN_SPEED,
					agent.tackleDirXZ.Z * tackleCfg.RUN_SPEED
				)
			end
			-- 間合い内なら確率予約に応じてドロップキックへ派生
			if agent.tackleWantDropKick and dist <= cfg.TACKLE_DROPKICK_RANGE then
				startNpcDropKick(agent, faceDir, curNow)
				return
			end
			-- 50スタッド走り切ったら後隙の代わりに 60F 歩きへ移行
			if curNow >= agent.tackleEndAt then
				if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
					agent.activeAttackTrack:Stop(tackleCfg.FADE_TIME / FRAME_RATE)
				end
				agent.state = "TacklePostWalking"
				agent.tacklePostWalkEndAt = curNow + CombatConfig.getTacklePostWalkDuration()
				agent.model:SetAttribute("IsTackling", false)
				agent.model:SetAttribute("IsTacklePostWalking", true)
				updateNpcLocomotion(agent, agent.tackleDirXZ, agent.tackleDirXZ, false, false)
			end
			return
		end

		if agent.state == "TacklePostWalking" then
			local tackleCfg = CombatConfig.TACKLE_SKILL
			local blend = math.clamp(dt * 4.5, 0, 1)
			local nextDir = agent.tackleDirXZ:Lerp(faceDir, blend)
			if nextDir.Magnitude > 1e-4 then
				agent.tackleDirXZ = nextDir.Unit
			end
			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, agent.tackleDirXZ)
			if agent.tackleMoveVel then
				agent.tackleMoveVel.PlaneVelocity = Vector2.new(
					agent.tackleDirXZ.X * tackleCfg.POST_WALK_SPEED,
					agent.tackleDirXZ.Z * tackleCfg.POST_WALK_SPEED
				)
			end
			updateNpcLocomotion(agent, agent.tackleDirXZ, agent.tackleDirXZ, false, false)
			if curNow >= agent.tacklePostWalkEndAt then
				stopNpcTackleMove(agent)
				stopNpcLocomotion(agent, LOCO_FADE_TIME)
				agent.model:SetAttribute("IsTacklePostWalking", false)
				if targetIsRanged then
					agent.antiRangedNextSwitchAt = 0
				end
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		if agent.state == "DropKicking" then
			if agent.dropKickSuperArmorEndAt > 0 and curNow >= agent.dropKickSuperArmorEndAt then
				agent.dropKickSuperArmorEndAt = 0
				agent.model:SetAttribute("IsDropKickSuperArmor", false)
			end
			updateNpcLunge(agent, curNow, dt, targetRoot)
			if curNow >= agent.attackEndTime then
				stopNpcLunge(agent)
				agent.dropKickSuperArmorEndAt = 0
				agent.model:SetAttribute("IsDropKicking", false)
				agent.model:SetAttribute("IsDropKickSuperArmor", false)
				agent.model:SetAttribute("IsKicking", false)
				if targetIsRanged then
					agent.antiRangedNextSwitchAt = 0
				end
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 2.7. ジャンプ斬り／ダッシュジャンプ斬り中（上昇 → 頂点落下斬り＆48Fホールド → 着地攻撃）
		if agent.state == "JumpSlashing" then
			local jumpCfg = CombatConfig.JUMP_SLASH_ATTACK
			local airSpeed = if jumpCfg.AIR_PLAYBACK_SPEED > 0 then jumpCfg.AIR_PLAYBACK_SPEED else 1
			local landSpeed = if jumpCfg.LAND_PLAYBACK_SPEED > 0 then jumpCfg.LAND_PLAYBACK_SPEED else 1
			local holdSec = jumpCfg.HOLD_FRAME / FRAME_RATE
			local maxAirSec = jumpCfg.MAX_AIR_DURATION / FRAME_RATE

			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDir)
			if agent.jumpSlashPhase == "Ascending" then
				local elapsed = curNow - agent.jumpSlashStartAt
				if agent.jumpBoostSpeed > 0 and agent.jumpBoostVel and agent.jumpBoostVel.Parent then
					local blended = agent.jumpBoostDirXZ:Lerp(faceDir, math.clamp(dt * 2.5, 0, 1))
					if blended.Magnitude > 1e-4 then
						agent.jumpBoostDirXZ = blended.Unit
					end
					if dist <= CombatConfig.LUNGE_CONTACT_SETTINGS.STOP_DISTANCE + 0.8 then
						agent.jumpBoostVel.PlaneVelocity = Vector2.zero
					else
						agent.jumpBoostVel.PlaneVelocity = Vector2.new(
							agent.jumpBoostDirXZ.X * agent.jumpBoostSpeed,
							agent.jumpBoostDirXZ.Z * agent.jumpBoostSpeed
						)
					end
				else
					agent.humanoid:Move(faceDir, false)
				end
				if elapsed >= 6 / FRAME_RATE and rootPart.AssemblyLinearVelocity.Y <= 0 then
					agent.jumpSlashPhase = "AirSlash"
					agent.jumpSlashApexAt = curNow
					agent.jumpSlashHolding = false
					agent.slashWindowEndAt = curNow + maxAirSec
					agent.model:SetAttribute("IsSlashing", true)
					if agent.jumpTrack and agent.jumpTrack.IsPlaying then
						agent.jumpTrack:Stop(jumpCfg.FADE_TIME / FRAME_RATE)
					end
					if agent.jumpSlashTrack then
						agent.jumpSlashTrack:Play(jumpCfg.FADE_TIME / FRAME_RATE, 1, airSpeed)
						agent.jumpSlashTrack:AdjustSpeed(airSpeed)
						agent.activeAttackTrack = agent.jumpSlashTrack
					end
					if hooks then
						if hooks.startNpcJumpSlashHitbox then
							hooks.startNpcJumpSlashHitbox(agent.model, agent.attackToken)
						end
						if hooks.broadcastNpcJumpSlashStart then
							hooks.broadcastNpcJumpSlashStart(agent.model)
						end
					end
				elseif elapsed >= 20 / FRAME_RATE and agent.humanoid.FloorMaterial ~= Enum.Material.Air then
					stopNpcJumpBoost(agent)
					agent.jumpSlashPhase = "None"
					agent.model:SetAttribute("IsJumpSlashing", false)
					agent.model:SetAttribute("IsSlashing", false)
					agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
					agent.nextDecisionAt = curNow + 18 / FRAME_RATE
				end
			elseif agent.jumpSlashPhase == "AirSlash" then
				if agent.jumpBoostSpeed > 0 and agent.jumpBoostVel and agent.jumpBoostVel.Parent then
					if dist <= CombatConfig.LUNGE_CONTACT_SETTINGS.STOP_DISTANCE + 0.8 then
						agent.jumpBoostVel.PlaneVelocity = Vector2.zero
					else
						local airBoost = agent.jumpBoostSpeed * 0.88
						agent.jumpBoostVel.PlaneVelocity = Vector2.new(
							agent.jumpBoostDirXZ.X * airBoost,
							agent.jumpBoostDirXZ.Z * airBoost
						)
					end
				else
					agent.humanoid:Move(faceDir * 0.75, false)
				end
				if
					not agent.jumpSlashHolding
					and agent.jumpSlashTrack
					and agent.jumpSlashTrack.IsPlaying
					and agent.jumpSlashTrack.TimePosition >= holdSec
				then
					agent.jumpSlashHolding = true
					agent.jumpSlashTrack.TimePosition = holdSec
					agent.jumpSlashTrack:AdjustSpeed(0)
				end
				if
					(agent.humanoid.FloorMaterial ~= Enum.Material.Air and rootPart.AssemblyLinearVelocity.Y <= 2)
					or (curNow - agent.jumpSlashApexAt) >= maxAirSec
				then
					stopNpcJumpBoost(agent)
					local landRecovery = CombatConfig.getJumpSlashLandRecoveryDuration()
					agent.jumpSlashPhase = "Landed"
					agent.jumpSlashLandedAt = curNow
					agent.jumpSlashEndAt = curNow + landRecovery
					agent.slashWindowEndAt = curNow + jumpCfg.LAND_ACTIVE_FRAMES / FRAME_RATE
					agent.humanoid:Move(Vector3.zero, false)
					agent.humanoid.WalkSpeed = 0
					if agent.jumpSlashTrack then
						if not agent.jumpSlashTrack.IsPlaying then
							agent.jumpSlashTrack:Play(0, 1, landSpeed)
						end
						agent.jumpSlashTrack.TimePosition = holdSec
						agent.jumpSlashTrack:AdjustSpeed(landSpeed)
					end
					if hooks and hooks.broadcastNpcJumpSlashLand then
						hooks.broadcastNpcJumpSlashLand(agent.model)
					end
				end
			elseif agent.jumpSlashPhase == "Landed" then
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				if
					agent.plannedSkillCancelAt > 0
					and curNow >= agent.plannedSkillCancelAt
					and curNow <= agent.skillCancelUntil
					and canNpcUseSlashSkill(agent, curNow)
				then
					agent.plannedSkillCancelAt = 0
					agent.jumpSlashPhase = "None"
					startNpcSlashSkill(agent, faceDir, curNow, true)
					return
				end
				if curNow >= agent.jumpSlashEndAt then
					agent.jumpSlashPhase = "None"
					agent.jumpSlashLandedAt = 0
					agent.jumpSlashEndAt = 0
					agent.slashWindowEndAt = 0
					agent.plannedSkillCancelAt = 0
					agent.skillCancelUntil = 0
					agent.model:SetAttribute("IsJumpSlashing", false)
					agent.model:SetAttribute("IsSlashing", false)
					agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
					agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
					pickNewFootwork(agent, curNow)
				end
			end
			return
		end

		-- 3. 斬撃モーション＆連撃中
		if agent.state == "Slashing" then
			updateNpcLunge(agent, curNow, dt, targetRoot)

			-- 剣撃ヒット後の解禁タイミングでスラッシュキャンセル予約を実行
			if
				agent.plannedSkillCancelAt > 0
				and curNow >= agent.plannedSkillCancelAt
				and curNow <= agent.skillCancelUntil
				and canNpcUseSlashSkill(agent, curNow)
			then
				agent.plannedSkillCancelAt = 0
				startNpcSlashSkill(agent, faceDir, curNow, true)
				return
			end

			-- 3連撃の判定終了〜+5F でのダッシュキャンセル予約を実行
			if
				agent.plannedSlashCancelAt > 0
				and curNow >= agent.plannedSlashCancelAt
				and curNow >= agent.slashDodgeCancelStartAt
				and curNow <= agent.slashDodgeCancelUntil
				and canNpcUseDodge(agent, curNow)
			then
				agent.plannedSlashCancelAt = 0
				local dKey = if math.random() < 0.5 then "Left" else "Right"
				startNpcDodge(agent, dKey, faceDir, curNow, true)
				return
			end

			-- 10〜5スタッドからの突然2連撃：2撃目のチェインタイミングで 3撃目／蹴り 分岐
			if agent.isSuddenMidCombo and agent.comboStep == 2 and curNow >= agent.canChainAt then
				agent.isSuddenMidCombo = false
				local roll = math.random()
				if roll < cfg.MID_COMBO_THIRD_HIT_CHANCE and agent.comboLandedHit then
					agent.targetComboMax = 3
					startNpcSlashStep(agent, 3, faceDir, curNow, false)
					return
				elseif roll < cfg.MID_COMBO_THIRD_HIT_CHANCE + cfg.MID_COMBO_KICK_CHANCE then
					if math.random() < 0.5 then
						startNpcSpinKick(agent, faceDir, curNow)
					else
						startNpcKick(agent, faceDir, curNow)
					end
					return
				elseif cfg.MID_COMBO_RETREAT_CHANCE > 0 then
					startNpcRetreat(agent, faceDir, cfg.MID_RETREAT_DISTANCE, curNow)
					return
				end
			end

			-- 連撃派生チェック（ターゲットコンボ枠 COMBO_CANCEL_TIME と蹴り派生枠 KICK_CANCEL_TIME を独立制御）
			local maxChainDist = if agent.isSuddenMidCombo then (cfg.GUARD_STRAIGHT_RANGE + 2.0) else (cfg.ENGAGE_RANGE + 3.0)
			if agent.plannedKickBranch then
				if curNow >= agent.kickCanChainAt then
					local branch = agent.plannedKickBranch
					agent.plannedKickBranch = nil
					if dist <= maxChainDist then
						if branch == "MmaKick" then
							startNpcMmaKick(agent, faceDir, curNow)
						else
							startNpcSpinKick(agent, faceDir, curNow)
						end
						return
					end
				end
			elseif agent.comboStep < agent.targetComboMax and curNow >= agent.canChainAt and dist <= maxChainDist then
				local pGuard = targetChar:GetAttribute("IsGuarding") == true
				if not agent.isSuddenMidCombo and agent.comboStep == 1 and curNow >= agent.kickCooldownUntil then
					local mmaChance = if pGuard then cfg.MMA_KICK_BRANCH_GUARD_CHANCE else cfg.MMA_KICK_BRANCH_CHANCE
					if math.random() < mmaChance then
						if curNow >= agent.kickCanChainAt then
							startNpcMmaKick(agent, faceDir, curNow)
						else
							agent.plannedKickBranch = "MmaKick"
						end
						return
					end
				elseif not agent.isSuddenMidCombo and agent.comboStep == 2 and curNow >= agent.kickCooldownUntil then
					local spinChance = if pGuard then cfg.SPIN_KICK_BRANCH_GUARD_CHANCE else cfg.SPIN_KICK_BRANCH_CHANCE
					if math.random() < spinChance then
						if curNow >= agent.kickCanChainAt then
							startNpcSpinKick(agent, faceDir, curNow)
						else
							agent.plannedKickBranch = "SpinKick"
						end
						return
					end
				end
				startNpcSlashStep(agent, agent.comboStep + 1, faceDir, curNow, agent.isSuddenMidCombo)
				return
			end

			if curNow >= agent.attackEndTime then
				stopNpcLunge(agent)
				agent.comboStep = 0
				agent.isSuddenMidCombo = false
				agent.comboLandedHit = false
				agent.slashWindowEndAt = 0
				agent.slashDodgeCancelStartAt = 0
				agent.slashDodgeCancelUntil = 0
				agent.plannedSlashCancelAt = 0
				agent.model:SetAttribute("IsSlashing", false)
				agent.model:SetAttribute("ComboStep", 0)
				if not targetIsBurning and tryPostAttackDisengage(agent, faceDir, dist, curNow) then
					return
				end
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 3.5. 後退アクション中（2連撃後に後ろへ3スタッド下がる）
		if agent.state == "Retreating" then
			agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDir)
			updateNpcLunge(agent, curNow, dt, nil)
			if curNow >= agent.retreatEndTime then
				stopNpcLunge(agent)
				setWalkAnimPlaying(agent, false)
				agent.model:SetAttribute("IsRetreating", false)
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 常時プレイヤーの方へ滑らかに向き直す（通常戦闘中は向き制御が必ず有効であることを保証）
		if not agent.alignOrientation.Enabled then
			agent.alignOrientation.Enabled = true
		end
		agent.humanoid.AutoRotate = false
		agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDir)

		-- 4. ガード硬直中（プレイヤーの剣撃を受けた直後の短い硬直／ジャストガード後 5F 以内ならパリィ発動可）
		if curNow < agent.guardStunEndTime then
			if agent.plannedParryAt > 0 and curNow >= agent.plannedParryAt then
				agent.plannedParryAt = 0
				if dist <= cfg.ENGAGE_RANGE + 2.5 then
					startNpcParry(agent, faceDir, curNow)
					return
				end
			end
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			setWalkAnimPlaying(agent, false)
			return
		end
		agent.plannedParryAt = 0

		-- ガード成功直後の反撃剣撃
		if agent.pendingCounterSlash then
			agent.pendingCounterSlash = false
			if dist <= cfg.ENGAGE_RANGE + 1.5 then
				agent.targetComboMax = if math.random() < cfg.COMBO2_CHANCE then 2 else 1
				startNpcSlashStep(agent, 1, faceDir, curNow)
				return
			end
		end

		-- プレイヤーの連続ガード時間を計測（ずっとガードしていたらたまに蹴りを打つため）
		local playerGuarding = targetChar:GetAttribute("IsGuarding") == true
		if playerGuarding and dist <= cfg.KICK_RANGE + 2.0 then
			agent.playerGuardTime += dt
		else
			agent.playerGuardTime = 0
		end

		-- 5. 距離に応じた接近・間合い調整・対射撃モード 5 戦術・戦闘アルゴリズム
		local footworkSwitched = false
		if curNow >= agent.nextStrafeSwitchAt then
			pickNewFootwork(agent, curNow)
			footworkSwitched = true
		end

		local rightDir = Vector3.new(-faceDir.Z, 0, faceDir.X)

		-- 4.8. 炎でプレイヤーが燃焼（燃えパニック走り）中：
		-- ・届く間合いならガードせず即座に近接攻撃／所持スキル／前方ダッシュ攻撃で追撃
		-- ・届かなそうな距離ならガンシールド射撃（命中率 30%）で追撃する
		if targetIsBurning then
			setNpcGuard(agent, false)
			if dist <= cfg.BURN_CHASE_MELEE_RANGE then
				setNpcGunShieldStance(agent, false)
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end
				if math.random() < 0.55 and tryStartNpcSkillInRange(agent, dist, faceDir, curNow, true, false) then
					return
				end
				agent.targetComboMax = 3
				startNpcSlashStep(agent, 1, faceDir, curNow, false)
				return
			end
			if tryStartNpcSkillInRange(agent, dist, faceDir, curNow, true, false) then
				setNpcGunShieldStance(agent, false)
				return
			end
			if dist <= 13.0 and canNpcUseDodge(agent, curNow) then
				setNpcGunShieldStance(agent, false)
				startNpcDodge(agent, "Forward", faceDir, curNow, true, true)
				return
			end
			-- 近接・スキルが届かない距離：残弾があればガンシールド射撃（命中率 30%）で追撃
			if dist <= cfg.BURN_CHASE_RANGED_MAX_RANGE and agent.ammo > 0 then
				local rangedCfg = CombatConfig.RANGED_COMBAT
				local fireIntervalSec = rangedCfg.FIRE_INTERVAL / FRAME_RATE
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end
				agent.state = "RangedFiring"
				setNpcGunShieldStance(agent, true)
				updateNpcGunShieldAimPitch(agent, targetRoot, curNow)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
				agent.humanoid:Move(faceDir, false)
				updateNpcLocomotion(agent, faceDir, faceDir, false, false)

				if agent.rangedBurstRemaining <= 0 then
					agent.rangedBurstRemaining = math.random(cfg.RANGED_BURST_SHOTS_MIN, cfg.RANGED_BURST_SHOTS_MAX)
				end
				if curNow >= agent.rangedNextBurstAt and (curNow - agent.lastShotTime) >= fireIntervalSec then
					local muzzlePos = computeNpcMuzzlePosition(agent)
					local shotDir = computeNpcAimShotDirection(agent, muzzlePos, targetChar, targetRoot)
					agent.ammo -= 1
					agent.lastShotTime = curNow
					agent.rangedIdleTime = 0
					agent.ammoRegenAccum = 0
					agent.rangedBurstRemaining -= 1
					if hooks and hooks.fireNpcRangedShot then
						hooks.fireNpcRangedShot(agent.model, muzzlePos, shotDir)
					end
					if agent.rangedBurstRemaining <= 0 then
						agent.rangedBurstRemaining = math.random(cfg.RANGED_BURST_SHOTS_MIN, cfg.RANGED_BURST_SHOTS_MAX)
						agent.rangedNextBurstAt = curNow + randRange(20, 42) / FRAME_RATE
					end
				end
				return
			else
				-- 残弾切れまたは射程外：スプリント／歩行で追い詰める
				setNpcGunShieldStance(agent, false)
				local sCfg = CombatConfig.STAMINA_SETTINGS
				local wantSprint = not agent.isBurnout and agent.stamina >= 10
				agent.state = "ApproachOpen"
				if wantSprint then
					agent.isSprinting = true
					agent.model:SetAttribute("IsSprinting", true)
					agent.humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
					agent.sprintStaminaTimer += dt
					if agent.sprintStaminaTimer >= sCfg.SPRINT_STAMINA_INTERVAL then
						local count = math.floor(agent.sprintStaminaTimer / sCfg.SPRINT_STAMINA_INTERVAL)
						agent.sprintStaminaTimer -= count * sCfg.SPRINT_STAMINA_INTERVAL
						consumeNpcStamina(agent, count * sCfg.SPRINT_STAMINA_COST, curNow)
					end
					agent.humanoid:Move(faceDir, false)
					updateNpcLocomotion(agent, faceDir, faceDir, true, false)
				else
					if agent.isSprinting then
						agent.isSprinting = false
						agent.sprintStaminaTimer = 0
						agent.model:SetAttribute("IsSprinting", false)
					end
					agent.humanoid.WalkSpeed = cfg.WALK_SPEED
					agent.humanoid:Move(faceDir, false)
					updateNpcLocomotion(agent, faceDir, faceDir, false, false)
				end
				return
			end
		end

		-- 4.85. プレイヤーが地上ダウン維持中（30F）：
		-- ダウン特性（ALLOW_DOWN_HIT = true）を持つ 4 技（Smite / Tackle / JumpSlash / 左右 DashSweep）または射撃のみ追い打ちし、
		-- 当たらない通常近接技・掴みの無駄撃ちを避けて起き上がりに備える
		if targetIsDowned and not targetIsBurning then
			setNpcGuard(agent, false)
			if curNow >= agent.nextDecisionAt then
				if canNpcUseSmite(agent, curNow) and dist >= cfg.SMITE_ENGAGE_MIN_RANGE and dist <= cfg.SMITE_ENGAGE_MAX_RANGE and math.random() < 0.55 then
					setNpcGunShieldStance(agent, false)
					startNpcSmite(agent, faceDir, curNow)
					return
				end
				if canNpcUseTackle(agent, curNow) and dist >= cfg.TACKLE_ENGAGE_MIN_RANGE and dist <= cfg.TACKLE_ENGAGE_MAX_RANGE and math.random() < 0.45 then
					setNpcGunShieldStance(agent, false)
					startNpcTackle(agent, faceDir, curNow)
					return
				end
				if curNow >= agent.jumpSlashCooldownUntil and dist >= cfg.JUMP_SLASH_MIN_RANGE and dist <= cfg.JUMP_SLASH_MAX_RANGE and math.random() < 0.45 then
					setNpcGunShieldStance(agent, false)
					startNpcJumpSlash(agent, faceDir, curNow)
					return
				end
				if canNpcUseDodge(agent, curNow) and dist <= 12.0 and math.random() < 0.40 then
					setNpcGunShieldStance(agent, false)
					local sideKey = if math.random() < 0.5 then "Left" else "Right"
					startNpcDodge(agent, sideKey, faceDir, curNow, true, true)
					return
				end
				agent.nextDecisionAt = curNow + 18 / FRAME_RATE
			end
			-- 紫遠距離型や離れている場合はダウン中へ射撃追い打ち、近距離なら起き上がり待ちの間合い調整
			if (agent.isPurpleRanged or dist > 9.0) and dist <= cfg.BURN_CHASE_RANGED_MAX_RANGE and agent.ammo > 0 then
				local rangedCfg = CombatConfig.RANGED_COMBAT
				local fireIntervalSec = rangedCfg.FIRE_INTERVAL / FRAME_RATE
				agent.state = "RangedFiring"
				setNpcGunShieldStance(agent, true)
				updateNpcGunShieldAimPitch(agent, targetRoot, curNow)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
				agent.humanoid:Move(rightDir * (agent.strafeSign * 0.65), false)
				updateNpcLocomotion(agent, rightDir * (agent.strafeSign * 0.65), faceDir, false, false)
				if (curNow - agent.lastShotTime) >= fireIntervalSec then
					local muzzlePos = computeNpcMuzzlePosition(agent)
					local shotDir = computeNpcAimShotDirection(agent, muzzlePos, targetChar, targetRoot)
					agent.ammo -= 1
					agent.lastShotTime = curNow
					agent.rangedIdleTime = 0
					agent.ammoRegenAccum = 0
					if hooks and hooks.fireNpcRangedShot then
						hooks.fireNpcRangedShot(agent.model, muzzlePos, shotDir)
					end
				end
				return
			end
			setNpcGunShieldStance(agent, false)
			agent.state = "ApproachOpen"
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED
			local waitDepth = if dist < 5.5 then -0.45 elseif dist > 8.0 then 0.55 else 0
			local waitMove = faceDir * waitDepth + rightDir * (agent.strafeSign * 0.75)
			if waitMove.Magnitude > 0.1 then
				agent.humanoid:Move(waitMove.Unit, false)
				updateNpcLocomotion(agent, waitMove.Unit, faceDir, false, false)
			else
				agent.humanoid:Move(Vector3.zero, false)
				stopNpcLocomotion(agent, LOCO_FADE_TIME)
			end
			return
		end

		-- 4.9. 紫 Torso の遠距離型「敵」専用アルゴリズム：
		-- ・基本は 20〜30 スタッドの間合いをキープしながらガンシールド射撃（命中率 30%）と盾ガードを使い分ける
		-- ・プレイヤーに 9 スタッド以内へ近づかれたら格闘モードへ移行して剣も使い、14 スタッド以遠へ離れたら遠距離型へ戻る
		if agent.isPurpleRanged then
			if not agent.purpleInMeleeMode and dist <= cfg.PURPLE_RANGED_MELEE_ENTER_RANGE then
				agent.purpleInMeleeMode = true
				setNpcGunShieldStance(agent, false)
			elseif agent.purpleInMeleeMode and dist >= cfg.PURPLE_RANGED_MELEE_EXIT_RANGE then
				agent.purpleInMeleeMode = false
				agent.purplePhase = if agent.ammo > 0 then "Fire" else "Guard"
				agent.purplePhaseUntil = curNow
					+ randRange(
						if agent.purplePhase == "Fire" then cfg.PURPLE_RANGED_FIRE_PHASE_MIN else cfg.PURPLE_RANGED_GUARD_MIN,
						if agent.purplePhase == "Fire" then cfg.PURPLE_RANGED_FIRE_PHASE_MAX else cfg.PURPLE_RANGED_GUARD_MAX
					)
					/ FRAME_RATE
				agent.rangedBurstRemaining = math.random(cfg.RANGED_BURST_SHOTS_MIN, cfg.RANGED_BURST_SHOTS_MAX)
				agent.rangedNextBurstAt = curNow + 10 / FRAME_RATE
			end

			if not agent.purpleInMeleeMode then
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end

				-- 射撃フェーズと盾ガードフェーズの使い分け（残弾切れ時はガードして回復待ち）
				if agent.ammo <= 0 then
					agent.purplePhase = "Guard"
				elseif curNow >= agent.purplePhaseUntil then
					if agent.purplePhase == "Fire" then
						agent.purplePhase = "Guard"
						agent.purplePhaseUntil = curNow + randRange(cfg.PURPLE_RANGED_GUARD_MIN, cfg.PURPLE_RANGED_GUARD_MAX) / FRAME_RATE
					elseif agent.ammo >= 6 then
						agent.purplePhase = "Fire"
						agent.purplePhaseUntil = curNow + randRange(cfg.PURPLE_RANGED_FIRE_PHASE_MIN, cfg.PURPLE_RANGED_FIRE_PHASE_MAX) / FRAME_RATE
						agent.rangedBurstRemaining = math.random(cfg.RANGED_BURST_SHOTS_MIN, cfg.RANGED_BURST_SHOTS_MAX)
						agent.rangedNextBurstAt = curNow + 8 / FRAME_RATE
					end
				end

				-- 20〜30 スタッドをキープする前後左右移動ベクトル
				local depthMove = 0
				if dist > cfg.PURPLE_RANGED_KEEP_MAX then
					depthMove = 0.85
				elseif dist < cfg.PURPLE_RANGED_KEEP_MIN then
					depthMove = -0.85
				else
					depthMove = agent.depthBias * 0.20
				end
				local keepMove = faceDir * depthMove + rightDir * (agent.strafeSign * 0.80)

				local wantPurpleGuard = (agent.purplePhase == "Guard") or (curNow < agent.forcedGuardUntil)
				if wantPurpleGuard and curNow >= agent.forcedNoGuardUntil then
					agent.state = "ApproachGuard"
					setNpcGunShieldStance(agent, false)
					setNpcGuard(agent, true)
					agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
					if keepMove.Magnitude > 0.1 then
						agent.humanoid:Move(keepMove.Unit, false)
						updateNpcLocomotion(agent, keepMove.Unit, faceDir, false, true)
					else
						agent.humanoid:Move(Vector3.zero, false)
						stopNpcLocomotion(agent, LOCO_FADE_TIME)
					end
				else
					local rangedCfg = CombatConfig.RANGED_COMBAT
					local fireIntervalSec = rangedCfg.FIRE_INTERVAL / FRAME_RATE
					agent.state = "RangedFiring"
					setNpcGuard(agent, false)
					setNpcGunShieldStance(agent, true)
					updateNpcGunShieldAimPitch(agent, targetRoot, curNow)
					agent.humanoid.WalkSpeed = cfg.WALK_SPEED
					if keepMove.Magnitude > 0.1 then
						agent.humanoid:Move(keepMove.Unit, false)
						updateNpcLocomotion(agent, keepMove.Unit, faceDir, false, false)
					else
						agent.humanoid:Move(Vector3.zero, false)
						stopNpcLocomotion(agent, LOCO_FADE_TIME)
					end

					if
						agent.ammo > 0
						and curNow >= agent.rangedNextBurstAt
						and (curNow - agent.lastShotTime) >= fireIntervalSec
					then
						local muzzlePos = computeNpcMuzzlePosition(agent)
						local shotDir = computeNpcAimShotDirection(agent, muzzlePos, targetChar, targetRoot)
						agent.ammo -= 1
						agent.lastShotTime = curNow
						agent.rangedIdleTime = 0
						agent.ammoRegenAccum = 0
						agent.rangedBurstRemaining -= 1
						if hooks and hooks.fireNpcRangedShot then
							hooks.fireNpcRangedShot(agent.model, muzzlePos, shotDir)
						end
						if agent.rangedBurstRemaining <= 0 then
							agent.rangedBurstRemaining = math.random(cfg.RANGED_BURST_SHOTS_MIN, cfg.RANGED_BURST_SHOTS_MAX)
							agent.rangedNextBurstAt = curNow + randRange(cfg.RANGED_BURST_PAUSE_MIN, cfg.RANGED_BURST_PAUSE_MAX) / FRAME_RATE
						end
					end
				end
				return
			else
				-- 近づかれた格闘モード中：ガンシールド構えを解除し、以下の近接戦闘（剣・蹴り・ガード等）へ合流
				if agent.isGunShieldStance then
					setNpcGunShieldStance(agent, false)
				end
			end
		end

		-- 5.0. プレイヤーが射撃モード（range / sniper）のときの 5 戦術ランダム切替
		if targetIsRanged and not agent.isPurpleRanged then
			if (not agent.wasTargetRanged) or agent.antiRangedTactic == nil or curNow >= agent.antiRangedNextSwitchAt then
				pickAntiRangedTactic(agent, curNow)
			end
			agent.wasTargetRanged = true

			local tactic = agent.antiRangedTactic
			if tactic == "GuardAdvance" then
				setNpcGunShieldStance(agent, false)
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end
				if dist > cfg.CLOSE_COMBAT_RANGE and curNow >= agent.forcedNoGuardUntil then
					agent.state = "ApproachGuard"
					setNpcGuard(agent, true)
					agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
					agent.humanoid:Move(faceDir, false)
					updateNpcLocomotion(agent, faceDir, faceDir, false, true)
					return
				end
			elseif tactic == "RushSlashSkill" then
				setNpcGunShieldStance(agent, false)
				if not canNpcUseSlashSkill(agent, curNow) then
					pickAntiRangedTactic(agent, curNow)
				elseif dist <= cfg.SLASH_SKILL_ENGAGE_RANGE then
					agent.antiRangedNextSwitchAt = 0
					startNpcSlashSkill(agent, faceDir, curNow, false)
					return
				else
					-- 被弾覚悟でノーガードスプリント（スタミナ不足時は通常速度）してスラッシュ間合いまで一気に詰める
					local sCfg = CombatConfig.STAMINA_SETTINGS
					local canSprint = not agent.isBurnout and agent.stamina >= 10
					agent.state = "ApproachOpen"
					setNpcGuard(agent, false)
					if canSprint then
						agent.isSprinting = true
						agent.model:SetAttribute("IsSprinting", true)
						agent.humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
						agent.sprintStaminaTimer += dt
						if agent.sprintStaminaTimer >= sCfg.SPRINT_STAMINA_INTERVAL then
							local count = math.floor(agent.sprintStaminaTimer / sCfg.SPRINT_STAMINA_INTERVAL)
							agent.sprintStaminaTimer -= count * sCfg.SPRINT_STAMINA_INTERVAL
							consumeNpcStamina(agent, count * sCfg.SPRINT_STAMINA_COST, curNow)
						end
						agent.humanoid:Move(faceDir, false)
						updateNpcLocomotion(agent, faceDir, faceDir, true, false)
					else
						if agent.isSprinting then
							agent.isSprinting = false
							agent.sprintStaminaTimer = 0
							agent.model:SetAttribute("IsSprinting", false)
						end
						agent.humanoid.WalkSpeed = cfg.WALK_SPEED
						agent.humanoid:Move(faceDir, false)
						updateNpcLocomotion(agent, faceDir, faceDir, false, false)
					end
					return
				end
			elseif tactic == "RushSmite" then
				setNpcGunShieldStance(agent, false)
				if not canNpcUseSmite(agent, curNow) then
					pickAntiRangedTactic(agent, curNow)
				elseif dist >= cfg.SMITE_ENGAGE_MIN_RANGE and dist <= cfg.SMITE_ENGAGE_MAX_RANGE then
					agent.antiRangedNextSwitchAt = 0
					startNpcSmite(agent, faceDir, curNow)
					return
				else
					local sCfg = CombatConfig.STAMINA_SETTINGS
					local canSprint = not agent.isBurnout and agent.stamina >= 10
					agent.state = "ApproachOpen"
					setNpcGuard(agent, false)
					if canSprint then
						agent.isSprinting = true
						agent.model:SetAttribute("IsSprinting", true)
						agent.humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
						agent.sprintStaminaTimer += dt
						if agent.sprintStaminaTimer >= sCfg.SPRINT_STAMINA_INTERVAL then
							local count = math.floor(agent.sprintStaminaTimer / sCfg.SPRINT_STAMINA_INTERVAL)
							agent.sprintStaminaTimer -= count * sCfg.SPRINT_STAMINA_INTERVAL
							consumeNpcStamina(agent, count * sCfg.SPRINT_STAMINA_COST, curNow)
						end
						agent.humanoid:Move(faceDir, false)
						updateNpcLocomotion(agent, faceDir, faceDir, true, false)
					else
						if agent.isSprinting then
							agent.isSprinting = false
							agent.sprintStaminaTimer = 0
							agent.model:SetAttribute("IsSprinting", false)
						end
						agent.humanoid.WalkSpeed = cfg.WALK_SPEED
						agent.humanoid:Move(faceDir, false)
						updateNpcLocomotion(agent, faceDir, faceDir, false, false)
					end
					return
				end
			elseif tactic == "RushTackle" then
				setNpcGunShieldStance(agent, false)
				if not canNpcUseTackle(agent, curNow) then
					pickAntiRangedTactic(agent, curNow)
				elseif dist <= cfg.TACKLE_ENGAGE_MAX_RANGE then
					agent.antiRangedNextSwitchAt = 0
					startNpcTackle(agent, faceDir, curNow)
					return
				else
					agent.state = "ApproachOpen"
					setNpcGuard(agent, false)
					agent.humanoid.WalkSpeed = cfg.WALK_SPEED
					agent.humanoid:Move(faceDir, false)
					updateNpcLocomotion(agent, faceDir, faceDir, false, false)
					return
				end
			elseif tactic == "RushDashAttack" then
				setNpcGunShieldStance(agent, false)
				if not canNpcUseDodge(agent, curNow) then
					pickAntiRangedTactic(agent, curNow)
				elseif dist <= cfg.ANTI_RANGED_DASH_TRIGGER_RANGE then
					local dRoll = math.random()
					local dKey = if dRoll < 0.60 then "Forward" elseif dRoll < 0.80 then "Left" else "Right"
					agent.antiRangedNextSwitchAt = 0
					startNpcDodge(agent, dKey, faceDir, curNow, true, true)
					return
				else
					-- 被弾覚悟でノーガードスプリントし、ダッシュ攻撃間合いまで詰める
					local sCfg = CombatConfig.STAMINA_SETTINGS
					local canSprint = not agent.isBurnout and agent.stamina >= (sCfg.DASH_STAMINA_COST + 5)
					agent.state = "ApproachOpen"
					setNpcGuard(agent, false)
					if canSprint then
						agent.isSprinting = true
						agent.model:SetAttribute("IsSprinting", true)
						agent.humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
						agent.sprintStaminaTimer += dt
						if agent.sprintStaminaTimer >= sCfg.SPRINT_STAMINA_INTERVAL then
							local count = math.floor(agent.sprintStaminaTimer / sCfg.SPRINT_STAMINA_INTERVAL)
							agent.sprintStaminaTimer -= count * sCfg.SPRINT_STAMINA_INTERVAL
							consumeNpcStamina(agent, count * sCfg.SPRINT_STAMINA_COST, curNow)
						end
						agent.humanoid:Move(faceDir, false)
						updateNpcLocomotion(agent, faceDir, faceDir, true, false)
					else
						if agent.isSprinting then
							agent.isSprinting = false
							agent.sprintStaminaTimer = 0
							agent.model:SetAttribute("IsSprinting", false)
						end
						agent.humanoid.WalkSpeed = cfg.WALK_SPEED
						agent.humanoid:Move(faceDir, false)
						updateNpcLocomotion(agent, faceDir, faceDir, false, false)
					end
					return
				end
			elseif tactic == "GunShieldFire" then
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end
				if dist > cfg.CLOSE_COMBAT_RANGE then
					local rangedCfg = CombatConfig.RANGED_COMBAT
					local fireIntervalSec = rangedCfg.FIRE_INTERVAL / FRAME_RATE
					local depthMove = 0
					if dist > cfg.RANGED_PREFERRED_MAX_RANGE then
						depthMove = 0.75
					elseif dist < cfg.RANGED_PREFERRED_MIN_RANGE then
						depthMove = -0.55
					else
						depthMove = agent.depthBias * 0.25
					end
					local strafeMove = faceDir * depthMove + rightDir * (agent.strafeSign * 0.85)

					agent.state = "RangedFiring"
					setNpcGuard(agent, false)
					setNpcGunShieldStance(agent, true)
					updateNpcGunShieldAimPitch(agent, targetRoot, curNow)
					agent.humanoid.WalkSpeed = cfg.WALK_SPEED
					if strafeMove.Magnitude > 0.1 then
						agent.humanoid:Move(strafeMove.Unit, false)
						updateNpcLocomotion(agent, strafeMove.Unit, faceDir, false, false)
					else
						agent.humanoid:Move(Vector3.zero, false)
						stopNpcLocomotion(agent, LOCO_FADE_TIME)
					end

					if
						agent.ammo > 0
						and curNow >= agent.rangedNextBurstAt
						and (curNow - agent.lastShotTime) >= fireIntervalSec
					then
						local muzzlePos = computeNpcMuzzlePosition(agent)
						local shotDir = computeNpcAimShotDirection(agent, muzzlePos, targetChar, targetRoot)
						agent.ammo -= 1
						agent.lastShotTime = curNow
						agent.rangedIdleTime = 0
						agent.ammoRegenAccum = 0
						agent.rangedBurstRemaining -= 1
						if hooks and hooks.fireNpcRangedShot then
							hooks.fireNpcRangedShot(agent.model, muzzlePos, shotDir)
						end
						if agent.rangedBurstRemaining <= 0 then
							agent.rangedBurstRemaining = math.random(cfg.RANGED_BURST_SHOTS_MIN, cfg.RANGED_BURST_SHOTS_MAX)
							agent.rangedNextBurstAt = curNow + randRange(cfg.RANGED_BURST_PAUSE_MIN, cfg.RANGED_BURST_PAUSE_MAX) / FRAME_RATE
						end
					end
					return
				else
					-- 近接距離まで詰まられたらガンシールド構えを解除して近接戦へ移行
					setNpcGunShieldStance(agent, false)
				end
			else
				-- ClassicBehavior：ガンシールド構えは解除して従来の4段階行動を実行
				setNpcGunShieldStance(agent, false)
			end
		else
			if agent.wasTargetRanged then
				agent.wasTargetRanged = false
				agent.antiRangedTactic = nil
			end
			if agent.isGunShieldStance then
				setNpcGunShieldStance(agent, false)
			end
		end

		-- 5.05. フットワーク切替時の独立横走り抽選（近〜中距離 4.5〜17 スタッドからノーガードで横に走る）
		if
			footworkSwitched
			and agent.sideSprintEndAt == 0
			and curNow >= agent.sideSprintCooldownUntil
			and curNow >= agent.forcedGuardUntil
			and not agent.isBurnout
			and agent.stamina >= cfg.SIDE_SPRINT_MIN_STAMINA
			and dist >= cfg.SIDE_SPRINT_MIN_RANGE
			and dist <= cfg.SIDE_SPRINT_MAX_RANGE
			and math.random() < cfg.SIDE_SPRINT_CHANCE
		then
			agent.sideSprintDirSign = if math.random() < 0.5 then -1 else 1
			agent.sideSprintDepthBias = randRange(0.15, 0.45)
			agent.sideSprintEndAt = curNow + randRange(cfg.SIDE_SPRINT_DURATION_MIN, cfg.SIDE_SPRINT_DURATION_MAX) / FRAME_RATE
		end

		-- 5.1. 横走り（ストレイフスプリント）継続中：ノーガードで左右へ走りつつ、距離が合えばダッシュジャンプ斬りへ飛び込む
		if agent.sideSprintEndAt > 0 then
			local sCfg = CombatConfig.STAMINA_SETTINGS
			local canKeepSideSprint = (curNow < agent.sideSprintEndAt)
				and (curNow >= agent.forcedGuardUntil)
				and (not agent.isBurnout)
				and (agent.stamina >= cfg.SIDE_SPRINT_MIN_STAMINA)
				and (dist >= 2.2 and dist <= 21.0)
			if canKeepSideSprint then
				-- 横走り中に距離が合えば専用判定でスプリント発進のダッシュジャンプ斬りへ派生
				if
					curNow >= agent.nextDashJumpCheckAt
					and curNow >= agent.jumpSlashCooldownUntil
					and dist >= cfg.SPRINT_JUMP_SLASH_MIN_RANGE
					and dist <= cfg.SPRINT_JUMP_SLASH_MAX_RANGE
				then
					agent.nextDashJumpCheckAt = curNow + cfg.DASH_JUMP_SLASH_CHECK_INTERVAL / FRAME_RATE
					if math.random() < cfg.SPRINT_JUMP_SLASH_CHANCE then
						startNpcJumpSlash(agent, faceDir, curNow, CombatConfig.JUMP_BOOST_SETTINGS.SPRINT_HORIZONTAL_SPEED)
						return
					end
				end
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
				agent.isSprinting = true
				agent.model:SetAttribute("IsSprinting", true)
				agent.humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
				agent.sprintStaminaTimer += dt
				if agent.sprintStaminaTimer >= sCfg.SPRINT_STAMINA_INTERVAL then
					local count = math.floor(agent.sprintStaminaTimer / sCfg.SPRINT_STAMINA_INTERVAL)
					agent.sprintStaminaTimer -= count * sCfg.SPRINT_STAMINA_INTERVAL
					consumeNpcStamina(agent, count * sCfg.SPRINT_STAMINA_COST, curNow)
				end
				local sideVec = rightDir * agent.sideSprintDirSign + faceDir * agent.sideSprintDepthBias
				local moveUnit = if sideVec.Magnitude > 1e-4 then sideVec.Unit else rightDir
				agent.humanoid:Move(moveUnit, false)
				updateNpcLocomotion(agent, moveUnit, faceDir, true, false)
				return
			else
				agent.sideSprintEndAt = 0
				agent.sideSprintCooldownUntil = curNow + cfg.SIDE_SPRINT_COOLDOWN / FRAME_RATE
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end
				pickNewFootwork(agent, curNow)
			end
		end

		if dist > cfg.OPEN_STRAIGHT_RANGE then
			-- 【15スタッド以遠】ガードせず（強制ガード中のみガード）まっすぐプレイヤーへ向かう
			local sCfg = CombatConfig.STAMINA_SETTINGS
			local wantSprint = dist >= cfg.SPRINT_APPROACH_RANGE
				and not agent.isBurnout
				and agent.stamina >= cfg.SPRINT_MIN_STAMINA
			if
				wantSprint
				and curNow >= agent.nextDashJumpCheckAt
				and curNow >= agent.jumpSlashCooldownUntil
				and dist >= cfg.SPRINT_JUMP_SLASH_MIN_RANGE
				and dist <= cfg.SPRINT_JUMP_SLASH_MAX_RANGE
			then
				agent.nextDashJumpCheckAt = curNow + cfg.DASH_JUMP_SLASH_CHECK_INTERVAL / FRAME_RATE
				if math.random() < cfg.SPRINT_JUMP_SLASH_CHANCE then
					startNpcJumpSlash(agent, faceDir, curNow, CombatConfig.JUMP_BOOST_SETTINGS.SPRINT_HORIZONTAL_SPEED)
					return
				end
			end
			agent.state = "ApproachOpen"
			setNpcGuard(agent, false)
			if wantSprint then
				agent.isSprinting = true
				agent.model:SetAttribute("IsSprinting", true)
				agent.humanoid.WalkSpeed = CombatConfig.SPRINT_SPEED
				agent.sprintStaminaTimer += dt
				if agent.sprintStaminaTimer >= sCfg.SPRINT_STAMINA_INTERVAL then
					local count = math.floor(agent.sprintStaminaTimer / sCfg.SPRINT_STAMINA_INTERVAL)
					agent.sprintStaminaTimer -= count * sCfg.SPRINT_STAMINA_INTERVAL
					consumeNpcStamina(agent, count * sCfg.SPRINT_STAMINA_COST, curNow)
				end
				agent.humanoid:Move(faceDir, false)
				updateNpcLocomotion(agent, faceDir, faceDir, true, false)
			else
				if agent.isSprinting then
					agent.isSprinting = false
					agent.sprintStaminaTimer = 0
					agent.model:SetAttribute("IsSprinting", false)
				end
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
				agent.humanoid:Move(faceDir, false)
				updateNpcLocomotion(agent, faceDir, faceDir, false, false)
			end
			return
		end

		if agent.isSprinting then
			agent.isSprinting = false
			agent.sprintStaminaTimer = 0
			agent.model:SetAttribute("IsSprinting", false)
		end

		-- 5.2. 10〜20 スタッド帯での独立ダッシュジャンプ斬り専用判定（nextMidSuddenAt に邪魔されず確実に狙う）
		if
			curNow >= agent.forcedGuardUntil
			and curNow >= agent.nextDashJumpCheckAt
			and curNow >= agent.jumpSlashCooldownUntil
			and canNpcUseDodge(agent, curNow)
			and dist >= cfg.DASH_JUMP_SLASH_MIN_RANGE
			and dist <= cfg.DASH_JUMP_SLASH_MAX_RANGE
		then
			agent.nextDashJumpCheckAt = curNow + cfg.DASH_JUMP_SLASH_CHECK_INTERVAL / FRAME_RATE
			if math.random() < cfg.DASH_JUMP_SLASH_CHANCE then
				startNpcDodge(agent, "Forward", faceDir, curNow, false, false, true)
				return
			end
		end

		if dist > cfg.GUARD_STRAIGHT_RANGE then
			-- 【15〜10スタッド】ノーガード多めで移動しつつ、スキル・ジャンプ斬り差し込みを織り交ぜる
			if curNow >= agent.nextMidSuddenAt and curNow >= agent.forcedGuardUntil then
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				if tryStartNpcSkillInRange(agent, dist, faceDir, curNow, false, playerGuarding) then
					return
				end
				if
					curNow >= agent.jumpSlashCooldownUntil
					and dist >= cfg.JUMP_SLASH_MIN_RANGE
					and dist <= cfg.JUMP_SLASH_MAX_RANGE
					and math.random() < cfg.JUMP_SLASH_CHANCE
				then
					startNpcJumpSlash(agent, faceDir, curNow)
					return
				end
			end
			local isFarGuarding = (curNow < agent.forcedGuardUntil) or (not agent.farWalkNoGuard and curNow >= agent.forcedNoGuardUntil)
			if isFarGuarding then
				agent.state = "ApproachGuard"
				setNpcGuard(agent, true)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
			else
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
			end
			local farMove = faceDir * 0.80 + rightDir * (agent.strafeSign * 0.55)
			if farMove.Magnitude > 0.1 then
				agent.humanoid:Move(farMove.Unit, false)
				updateNpcLocomotion(agent, farMove.Unit, faceDir, false, isFarGuarding)
			else
				agent.humanoid:Move(faceDir, false)
				updateNpcLocomotion(agent, faceDir, faceDir, false, isFarGuarding)
			end
			return
		end

		if dist > cfg.CLOSE_COMBAT_RANGE then
			-- 【10〜5スタッド】ノーガード多めの前後左右ランダム移動＋突然の2連撃／ドッジ／スキル／ジャンプ斬り差し込み
			if curNow >= agent.nextMidSuddenAt and curNow >= agent.forcedNoGuardUntil then
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX) / FRAME_RATE
				if tryStartNpcSkillInRange(agent, dist, faceDir, curNow, false, playerGuarding) then
					return
				end
				if
					curNow >= agent.jumpSlashCooldownUntil
					and dist >= cfg.JUMP_SLASH_MIN_RANGE
					and dist <= cfg.JUMP_SLASH_MAX_RANGE
					and math.random() < cfg.JUMP_SLASH_CHANCE
				then
					startNpcJumpSlash(agent, faceDir, curNow)
					return
				end
				if canNpcUseDodge(agent, curNow) and math.random() < cfg.DODGE_NEUTRAL_CHANCE then
					local dRoll = math.random()
					local dKey = if dRoll < 0.45 then "Forward" elseif dRoll < 0.72 then "Left" else "Right"
					startNpcDodge(agent, dKey, faceDir, curNow, true)
					return
				end
				if math.random() < cfg.MID_SUDDEN_COMBO_CHANCE then
					agent.targetComboMax = 2
					startNpcSlashStep(agent, 1, faceDir, curNow, true)
					return
				end
			end

			local isMidGuarding = not (agent.midWalkNoGuard or curNow < agent.forcedNoGuardUntil)
			if not isMidGuarding then
				-- 盾を構えないで前後左右にランダム移動
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
			else
				-- 盾を構えながら前後左右にランダム移動
				agent.state = "ApproachGuard"
				setNpcGuard(agent, true)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
			end

			local midMove = faceDir * agent.depthBias + rightDir * (agent.strafeSign * 0.60)
			if midMove.Magnitude > 0.1 then
				agent.humanoid:Move(midMove.Unit, false)
				updateNpcLocomotion(agent, midMove.Unit, faceDir, false, isMidGuarding)
			else
				agent.humanoid:Move(Vector3.zero, false)
				stopNpcLocomotion(agent, LOCO_FADE_TIME)
			end
			return
		end

		-- 【5〜0スタッド】ノーガードとガードを混ぜて相手の方を向き、近づきすぎないよう間合いを取りながら戦闘アルゴリズムを実行
		local isCloseGuarding = (curNow < agent.forcedGuardUntil) or (not agent.closeWalkNoGuard and curNow >= agent.forcedNoGuardUntil)
		if not isCloseGuarding then
			agent.state = "ApproachOpen"
			setNpcGuard(agent, false)
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED
		else
			agent.state = "ApproachGuard"
			setNpcGuard(agent, true)
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
		end

		if curNow >= agent.forcedGuardUntil then
			-- プレイヤーがハートブレイク中なら 50% でブレイクショットを発動
			if targetChar:GetAttribute("IsHeartbreak") == true and dist <= CombatConfig.BREAK_SHOT.MAX_RANGE and curNow >= agent.nextDecisionAt then
				if math.random() < cfg.BREAK_SHOT_FOLLOWUP_CHANCE then
					startNpcBreakShot(agent, targetChar, targetRoot, faceDir, curNow)
					return
				end
			end

			-- プレイヤーがずっとガードし続けている場合は、ボディスラム保持時はガード不能掴み、そうでなければ前蹴りを狙う
			if
				playerGuarding
				and dist <= cfg.BODY_SLAM_ENGAGE_RANGE
				and canNpcUseBodySlam(agent, curNow)
				and curNow >= agent.nextDecisionAt
				and math.random() < cfg.BODY_SLAM_GUARD_BREAK_CHANCE
			then
				startNpcBodySlam(agent, faceDir, curNow)
				return
			end
			if
				playerGuarding
				and dist <= cfg.KICK_RANGE
				and agent.playerGuardTime >= agent.playerGuardKickThreshold
				and curNow >= agent.kickCooldownUntil
			then
				startNpcKick(agent, faceDir, curNow)
				return
			end

			-- 剣撃が届く間合いに入ったら一定間隔で通常剣撃・所持スキル・ドッジ駆け引きを仕掛ける
			local playerAttacking = targetChar:GetAttribute("IsSlashing") == true
				or targetChar:GetAttribute("IsKicking") == true
			if curNow >= agent.nextDecisionAt and tryStartNpcSkillInRange(agent, dist, faceDir, curNow, false, playerGuarding) then
				return
			end
			if dist <= cfg.ENGAGE_RANGE and not playerAttacking and curNow >= agent.nextDecisionAt then
				if canNpcUseDodge(agent, curNow) and math.random() < (cfg.DODGE_NEUTRAL_CHANCE * 0.6) then
					local dKey = if math.random() < 0.5 then "Left" else "Right"
					startNpcDodge(agent, dKey, faceDir, curNow, true)
					return
				elseif math.random() < cfg.NEUTRAL_SLASH_CHANCE then
					local maxStep = 1
					if math.random() < cfg.COMBO2_CHANCE then
						maxStep = 2
						if math.random() < cfg.COMBO3_CHANCE then
							maxStep = 3
						end
					end
					agent.targetComboMax = maxStep
					startNpcSlashStep(agent, 1, faceDir, curNow, false)
					return
				else
					agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX) / FRAME_RATE
				end
			end
		end

		-- 5〜0スタッド：超密着（2.6 スタッド未満）時のみ軽く引き、それ以外は横揺さぶりしつつ微前進して間合いを保つ
		local creepForward = math.max(0.25, agent.depthBias * 0.6)
		if dist < cfg.CLOSE_MIN_SPACING then
			creepForward = -0.30
			if curNow >= agent.forcedGuardUntil and isCloseGuarding then
				isCloseGuarding = false
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
			end
		end

		local guardMove = faceDir * creepForward + rightDir * (agent.strafeSign * 0.78)
		if guardMove.Magnitude > 0.1 then
			agent.humanoid:Move(guardMove.Unit, false)
			updateNpcLocomotion(agent, guardMove.Unit, faceDir, false, isCloseGuarding)
		else
			agent.humanoid:Move(Vector3.zero, false)
			stopNpcLocomotion(agent, LOCO_FADE_TIME)
		end
	end)
end

-- 外部（CombatServer）から戦闘 NPC の攻撃ヒット回復・被弾減少を適用する（バーンアウト中は回復無効、被弾で 0 到達時はバーンアウト突入）
function CombatNpcAI.modifyStamina(model: Model, delta: number)
	local agent = agents[model]
	if not agent or agent.dead or delta == 0 then
		return
	end
	if agent.isBurnout then
		return
	end
	local sCfg = CombatConfig.STAMINA_SETTINGS
	if delta > 0 then
		agent.stamina = math.min(sCfg.MAX_STAMINA, agent.stamina + delta)
		agent.model:SetAttribute("Stamina", math.floor(agent.stamina))
	else
		consumeNpcStamina(agent, -delta, os.clock())
	end
end

return CombatNpcAI
