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
local COUNTER_COMBO3_RECOIL_GUARD_DURATION = 0.5

export type NpcCombatHooks = {
	startNpcHitbox: (npcModel: Model, hitKey: string, attackToken: number) -> (),
	broadcastNpcSlash: (npcModel: Model, step: number) -> (),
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
	prevProgress: number,
	attachment: Attachment,
	linearVelocity: LinearVelocity,
}

type NpcAgent = {
	model: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	alignAttachment: Attachment,
	alignOrientation: AlignOrientation,
	walkTrack: AnimationTrack?,
	guardTrack: AnimationTrack?,
	kickTrack: AnimationTrack?,
	slashTracks: { [number]: AnimationTrack },
	activeAttackTrack: AnimationTrack?,
	attackToken: number,
	isActivated: boolean,
	isCounterCombo3Dummy: boolean,
	pendingCounterCombo3: boolean,
	pendingCounterCombo3Guard: boolean,
	state: "Idle" | "ApproachOpen" | "ApproachGuard" | "Slashing" | "Kicking" | "Retreating" | "Stunned",
	isGuarding: boolean,
	comboStep: number,
	targetComboMax: number,
	isSuddenMidCombo: boolean,
	comboLandedHit: boolean,
	canChainAt: number,
	attackEndTime: number,
	retreatEndTime: number,
	slashWindowEndAt: number,
	forcedGuardUntil: number,
	forcedNoGuardUntil: number,
	stunEndTime: number,
	guardStunEndTime: number,
	pendingCounterSlash: boolean,
	pendingFollowupCombo3: boolean,
	pendingAfterSlash2: boolean,
	pendingSlash3Guard: ("Guard" | "NoGuard")?,
	playerGuardTime: number,
	playerGuardKickThreshold: number,
	kickCooldownUntil: number,
	nextDecisionAt: number,
	nextMidSuddenAt: number,
	nextStrafeSwitchAt: number,
	midWalkNoGuard: boolean,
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
	if not lunge then
		return
	end
	agent.activeLunge = nil

	if lunge.linearVelocity.Parent then
		lunge.linearVelocity:Destroy()
	end
	if lunge.attachment.Parent then
		lunge.attachment:Destroy()
	end
	if agent.rootPart.Parent then
		local v = agent.rootPart.AssemblyLinearVelocity
		agent.rootPart.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
end

local function setNpcGuard(agent: NpcAgent, wantGuard: boolean)
	if agent.isGuarding == wantGuard then
		return
	end
	agent.isGuarding = wantGuard
	agent.model:SetAttribute("IsGuarding", wantGuard)

	local guardTrack = agent.guardTrack
	if guardTrack then
		if wantGuard then
			if not guardTrack.IsPlaying then
				guardTrack:Play(CombatConfig.GUARD_FADE_IN_TIME)
			end
		else
			if guardTrack.IsPlaying then
				guardTrack:Stop(CombatConfig.GUARD_FADE_OUT_TIME)
			end
		end
	end
end

local function setWalkAnimPlaying(agent: NpcAgent, shouldPlay: boolean, speedRatio: number?)
	local track = agent.walkTrack
	if not track then
		return
	end
	if shouldPlay then
		if not track.IsPlaying then
			track:Play(0.15)
		end
		track:AdjustSpeed(speedRatio or 1)
	else
		if track.IsPlaying then
			track:Stop(0.15)
		end
	end
end

local function findNearestPlayerTarget(agent: NpcAgent): (Model?, BasePart?, number)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local myPos = agent.rootPart.Position
	local bestChar: Model? = nil
	local bestRoot: BasePart? = nil
	local bestDist = aiCfg.DETECT_RANGE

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
		if dist < bestDist then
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
	easingDirection: Enum.EasingDirection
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
	if elapsed < lunge.startDelay or lunge.lungeDuration <= 0 or lunge.totalDistance <= 0 then
		lunge.linearVelocity.PlaneVelocity = Vector2.zero
		return
	end

	local lungeElapsed = elapsed - lunge.startDelay
	local safeDt = math.max(dt, 1 / 240)
	if lungeElapsed >= lunge.lungeDuration then
		if lunge.prevProgress < 1 then
			local remaining = 1 - lunge.prevProgress
			lunge.prevProgress = 1
			local stepDist = clampNpcLungeStep(agent, lunge.directionXZ, lunge.totalDistance * remaining, targetRoot)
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
		local stepDist = clampNpcLungeStep(agent, lunge.directionXZ, lunge.totalDistance * deltaProg, targetRoot)
		local v = lunge.directionXZ * (stepDist / safeDt)
		lunge.linearVelocity.PlaneVelocity = Vector2.new(v.X, v.Z)
	end
end

local function startNpcSlashStep(agent: NpcAgent, step: number, faceDirXZ: Vector3, now: number, isSuddenMid: boolean?)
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

	agent.attackToken += 1
	local token = agent.attackToken
	agent.state = "Slashing"
	agent.comboStep = step
	agent.canChainAt = now + cfg.CANCEL_TIME
	agent.attackEndTime = now + lockDuration
	agent.slashWindowEndAt = now + hitCfg.ACTIVE_END
	agent.model:SetAttribute("IsSlashing", true)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", step)

	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(CombatConfig.SLASH_FADE_TIME)
	end
	local track = agent.slashTracks[step]
	if track then
		track:Play(CombatConfig.SLASH_FADE_TIME, 1, 1)
		agent.activeAttackTrack = track
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		cfg.LUNGE_START_DELAY,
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
	agent.pendingFollowupCombo3 = false
	agent.attackEndTime = now + lockDuration
	agent.kickCooldownUntil = now + lockDuration + aiCfg.KICK_COOLDOWN
	agent.playerGuardTime = 0
	agent.playerGuardKickThreshold = randRange(aiCfg.PLAYER_GUARD_KICK_DELAY_MIN, aiCfg.PLAYER_GUARD_KICK_DELAY_MAX)

	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", true)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)

	agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDirXZ)

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(kickCfg.FADE_TIME)
	end
	if agent.kickTrack then
		agent.kickTrack:Play(kickCfg.FADE_TIME, 1, 1)
		agent.activeAttackTrack = agent.kickTrack
	end

	startNpcLungeCustom(
		agent,
		faceDirXZ,
		now,
		kickCfg.LUNGE_START_DELAY,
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

local function startNpcRetreat(agent: NpcAgent, faceDirXZ: Vector3, distance: number, now: number)
	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local speed = math.max(1, aiCfg.MID_RETREAT_SPEED)
	local duration = math.max(0.08, distance / speed)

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
		agent.activeAttackTrack:Stop(0.08)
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
	agent.nextStrafeSwitchAt = now + randRange(aiCfg.STRAFE_SWITCH_MIN, aiCfg.STRAFE_SWITCH_MAX)
	agent.midWalkNoGuard = (math.random() < aiCfg.MID_NO_GUARD_CHANCE)

	-- 前後左右へ揺さぶりながら間合いを詰める
	local roll = math.random()
	if roll < 0.45 then
		agent.strafeSign = -1
	elseif roll < 0.90 then
		agent.strafeSign = 1
	else
		agent.strafeSign = 0
	end

	local depthRoll = math.random()
	if depthRoll < 0.62 then
		agent.depthBias = 0.72 -- じわっと前進して間合いを詰める
	elseif depthRoll < 0.82 then
		agent.depthBias = 0.25 -- 横歩きしつつわずかに詰める
	else
		agent.depthBias = -0.35 -- 時々わずかに引いて様子を伺う
	end
end

local function cleanupAgent(model: Model)
	local agent = agents[model]
	if not agent then
		return
	end
	agent.dead = true
	agent.attackToken += 1
	agent.slashWindowEndAt = 0
	stopNpcLunge(agent)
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
	if not agent or agent.dead or agent.state ~= "Slashing" then
		return false
	end
	return os.clock() <= agent.slashWindowEndAt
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
		if not agent.isActivated or agent.isCounterCombo3Dummy then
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
		if not agent.isActivated or agent.isCounterCombo3Dummy then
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
				agent.forcedGuardUntil = now + aiCfg.SLASH3_GUARD_DURATION
				setNpcGuard(agent, true)
			else
				agent.forcedGuardUntil = 0
				agent.forcedNoGuardUntil = now + aiCfg.SLASH3_GUARD_DURATION
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
			end
		end
	end
end

-- プレイヤーの攻撃が敵 NPC にヒットしたときに戦闘 AI を起動する
-- （一度起動したら、その後のリスポーン・増員された敵も即座に行動を開始する）
function CombatNpcAI.notifyPlayerHitNpc(_npcModel: Model?)
	if combatEngaged then
		return
	end
	combatEngaged = true
	for _, agent in agents do
		if not agent.dead and agent.model.Parent then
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

-- NPC の剣撃がプレイヤーにヒットしたとき、連撃ヒットフラグを記録する
function CombatNpcAI.onNpcSlashLanded(npcModel: Model, _hitKey: string?)
	local agent = agents[npcModel]
	if not agent or agent.dead then
		return
	end
	if agent.state == "Slashing" then
		agent.comboLandedHit = true
	end
end

function CombatNpcAI.onStunned(model: Model, stunDuration: number, hitKey: string?)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end

	local now = os.clock()
	agent.attackToken += 1 -- 実行中の当たり判定を即座に中断
	agent.slashWindowEndAt = 0
	stopNpcLunge(agent)
	setNpcGuard(agent, false)
	setWalkAnimPlaying(agent, false)
	agent.pendingCounterSlash = false
	agent.pendingFollowupCombo3 = false
	agent.forcedGuardUntil = 0
	agent.forcedNoGuardUntil = 0
	agent.pendingSlash3Guard = nil
	if agent.isCounterCombo3Dummy then
		-- NPC_3連撃:
		-- ・自分の攻撃がガードされて弾かれた場合（"Recoil"）: 硬直解除直後に 0.5 秒だけガードする
		-- ・プレイヤーから攻撃を当てられた場合（hitKey ~= nil）: 硬直解除直後に 1 回だけ 3 連撃を返す
		if hitKey == "Recoil" then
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
	else
		-- プレイヤーの連撃を2発目まで喰らった場合のみ、硬直明けの50%ガード/50%2連撃分岐を予約する
		agent.pendingAfterSlash2 = (hitKey == "Slash2")
	end
	agent.comboStep = 0
	agent.isSuddenMidCombo = false
	agent.comboLandedHit = false
	agent.state = "Stunned"
	-- よろけ中 1.5 秒以内に追撃を喰らった場合も、よろけを解除して新しい攻撃の硬直時間で上書きする
	agent.stunEndTime = now + stunDuration
	agent.model:SetAttribute("IsSlashing", false)
	agent.model:SetAttribute("IsKicking", false)
	agent.model:SetAttribute("IsRetreating", false)
	agent.model:SetAttribute("ComboStep", 0)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0

	if agent.activeAttackTrack and agent.activeAttackTrack.IsPlaying then
		agent.activeAttackTrack:Stop(0.05)
	end
end

function CombatNpcAI.onGuardBlocked(model: Model, guardStun: number)
	local agent = agents[model]
	if not agent or agent.dead then
		return
	end

	local aiCfg = CombatConfig.NPC_AI_SETTINGS
	local now = os.clock()
	agent.guardStunEndTime = math.max(agent.guardStunEndTime, now + guardStun)
	agent.humanoid:Move(Vector3.zero, false)
	agent.humanoid.WalkSpeed = 0
	setWalkAnimPlaying(agent, false)

	if agent.isCounterCombo3Dummy then
		-- NPC_3連撃: 0.5 秒ガード中にプレイヤーの剣撃をガード成功したら、ガード硬直明けにそのまま 3 連撃で反撃する
		agent.pendingCounterCombo3 = true
		agent.pendingCounterCombo3Guard = false
		agent.forcedGuardUntil = 0
		return
	end

	-- ガード成功時の有利フレームを活かし、高確率で反撃の剣撃を狙う
	if math.random() < aiCfg.COUNTER_SLASH_CHANCE then
		agent.pendingCounterSlash = true
	end
end

function CombatNpcAI.register(model: Model)
	local isCombatNpc = model:GetAttribute("IsCombatNPC") == true
	local isCounterCombo3Dummy = model:GetAttribute("CounterCombo3Dummy") == true
	if (not isCombatNpc and not isCounterCombo3Dummy) or agents[model] then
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

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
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
	local guardTrack = loadTrack(animator, CombatConfig.GUARD_ANIMATION_ID, Enum.AnimationPriority.Action2, true)
	local kickTrack = loadTrack(animator, CombatConfig.KICK_ATTACK.ANIMATION_ID, Enum.AnimationPriority.Action3, false)

	local alignAtt = Instance.new("Attachment")
	alignAtt.Name = "NpcFaceAttachment"
	alignAtt.Parent = rootPart

	local alignOri = Instance.new("AlignOrientation")
	alignOri.Name = "NpcFaceOrientation"
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = alignAtt
	alignOri.MaxTorque = 100000
	alignOri.Responsiveness = aiCfg.TURN_RESPONSIVENESS
	alignOri.CFrame = rootPart.CFrame.Rotation
	alignOri.Parent = rootPart

	local now = os.clock()
	local startActivated = if isCounterCombo3Dummy then true else ((not aiCfg.WAIT_FOR_PLAYER_HIT_TO_START) or combatEngaged)
	if not startActivated or isCounterCombo3Dummy then
		humanoid.WalkSpeed = 0
	end
	local agent: NpcAgent = {
		model = model,
		humanoid = humanoid,
		rootPart = rootPart,
		alignAttachment = alignAtt,
		alignOrientation = alignOri,
		walkTrack = walkTrack,
		guardTrack = guardTrack,
		kickTrack = kickTrack,
		slashTracks = slashTracks,
		activeAttackTrack = nil,
		attackToken = 0,
		isActivated = startActivated,
		isCounterCombo3Dummy = isCounterCombo3Dummy,
		pendingCounterCombo3 = false,
		pendingCounterCombo3Guard = false,
		state = "Idle",
		isGuarding = false,
		comboStep = 0,
		targetComboMax = 1,
		isSuddenMidCombo = false,
		comboLandedHit = false,
		canChainAt = 0,
		attackEndTime = 0,
		retreatEndTime = 0,
		slashWindowEndAt = 0,
		forcedGuardUntil = 0,
		forcedNoGuardUntil = 0,
		stunEndTime = 0,
		guardStunEndTime = 0,
		pendingCounterSlash = false,
		pendingFollowupCombo3 = false,
		pendingAfterSlash2 = false,
		pendingSlash3Guard = nil,
		playerGuardTime = 0,
		playerGuardKickThreshold = randRange(aiCfg.PLAYER_GUARD_KICK_DELAY_MIN, aiCfg.PLAYER_GUARD_KICK_DELAY_MAX),
		kickCooldownUntil = 0,
		nextDecisionAt = now + 0.8,
		nextMidSuddenAt = now + randRange(aiCfg.MID_SUDDEN_COMBO_INTERVAL_MIN, aiCfg.MID_SUDDEN_COMBO_INTERVAL_MAX),
		nextStrafeSwitchAt = now + 0.5,
		midWalkNoGuard = (math.random() < aiCfg.MID_NO_GUARD_CHANCE),
		strafeSign = 1,
		depthBias = 0.65,
		activeLunge = nil,
		heartbeatConn = nil,
		dead = false,
	}
	agents[model] = agent

	model:SetAttribute("NpcActivated", startActivated)
	model:SetAttribute("IsGuarding", false)
	model:SetAttribute("IsSlashing", false)
	model:SetAttribute("IsKicking", false)
	model:SetAttribute("IsRetreating", false)
	model:SetAttribute("ComboStep", 0)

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

		-- 0. ゲーム開始直後の待機状態（プレイヤーが攻撃をヒットさせるまで行動しない）
		if not agent.isActivated and agent.state ~= "Stunned" then
			setNpcGuard(agent, false)
			setWalkAnimPlaying(agent, false)
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			return
		end

		-- 0.5. NPC_3連撃（CounterCombo3Dummy）専用ループ：
		-- ・攻撃を当てられたとき: 硬直明けに 1 回だけ 3 連撃を出し、終了後は待機に戻る
		-- ・自分の攻撃をガードされたとき: 弾かれ硬直が切れた瞬間に 0.5 秒だけガードする
		-- ・その 0.5 秒ガード中にプレイヤーの剣撃をガード成功したとき: ガード硬直明けにそのまま 3 連撃で反撃する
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
					agent.humanoid:Move(Vector3.zero, false)
					agent.humanoid.WalkSpeed = 0
					return
				end
				if hooks and hooks.stopHitReaction then
					hooks.stopHitReaction(agent.model, 0.10)
				end
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getCounterDummyFaceDir(targetRoot)
				if agent.pendingCounterCombo3Guard then
					agent.pendingCounterCombo3Guard = false
					agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)
					agent.state = "ApproachGuard"
					agent.forcedGuardUntil = curNow + COUNTER_COMBO3_RECOIL_GUARD_DURATION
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
				-- 0.5 秒ガード成功後の短いガード硬直中
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				setWalkAnimPlaying(agent, false)
				setNpcGuard(agent, true)
				return
			elseif agent.pendingCounterCombo3 then
				-- 0.5 秒ガードでプレイヤーの剣撃をガード成功した直後：そのまま 3 連撃で反撃
				agent.pendingCounterCombo3 = false
				local _, targetRoot = findNearestPlayerTarget(agent)
				local fDir = getCounterDummyFaceDir(targetRoot)
				agent.targetComboMax = CombatConfig.MAX_COMBO_STEP
				startNpcSlashStep(agent, 1, fDir, curNow, false)
				return
			elseif curNow < agent.forcedGuardUntil then
				-- 弾かれ硬直明けの 0.5 秒間ガード維持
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

		-- 1. 被弾・弾かれ硬直中
		if agent.state == "Stunned" then
			if curNow < agent.stunEndTime then
				agent.humanoid:Move(Vector3.zero, false)
				agent.humanoid.WalkSpeed = 0
				return
			end

			-- 硬直解除：再生中のよろけ・やられモーションを停止し、3撃目（Slash3）への 80% ガード試行を最優先で処理
			if hooks and hooks.stopHitReaction then
				hooks.stopHitReaction(agent.model, 0.10)
			end
			local targetChar, targetRoot, dist = findNearestPlayerTarget(agent)
			if agent.pendingSlash3Guard ~= nil then
				local slash3Decision = agent.pendingSlash3Guard
				agent.pendingSlash3Guard = nil
				agent.pendingAfterSlash2 = false
				if targetChar and targetRoot then
					local toT = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
					local fDir = if toT.Magnitude > 1e-4 then toT.Unit else Vector3.new(0, 0, -1)
					agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, fDir)

					if slash3Decision == "Guard" then
						-- 80%: 即座にガードして3撃目の剣撃を防ぐ
						agent.forcedNoGuardUntil = 0
						agent.state = "ApproachGuard"
						agent.forcedGuardUntil = curNow + cfg.SLASH3_GUARD_DURATION
						setNpcGuard(agent, true)
						return
					else
						-- 20%: ガードせず3撃目に備えない（無防備状態）
						agent.forcedGuardUntil = 0
						agent.forcedNoGuardUntil = curNow + cfg.SLASH3_GUARD_DURATION
						agent.state = "ApproachOpen"
						setNpcGuard(agent, false)
						agent.nextDecisionAt = curNow + 0.35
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
						agent.forcedGuardUntil = curNow + cfg.AFTER_SLASH2_GUARD_DURATION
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

			agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
			agent.nextDecisionAt = curNow + 0.35
		end

		local targetChar, targetRoot, dist = findNearestPlayerTarget(agent)
		if not targetChar or not targetRoot then
			stopNpcLunge(agent)
			setNpcGuard(agent, false)
			setWalkAnimPlaying(agent, false)
			agent.playerGuardTime = 0
			agent.isSuddenMidCombo = false
			agent.comboLandedHit = false
			agent.state = "Idle"
			agent.model:SetAttribute("IsRetreating", false)
			agent.humanoid:Move(Vector3.zero, false)
			return
		end

		local toTarget = Vector3.new(targetRoot.Position.X - rootPart.Position.X, 0, targetRoot.Position.Z - rootPart.Position.Z)
		local faceDir = if toTarget.Magnitude > 1e-4 then toTarget.Unit else Vector3.new(0, 0, -1)

		-- 2. 前蹴りモーション中
		if agent.state == "Kicking" then
			updateNpcLunge(agent, curNow, dt, targetRoot)
			if curNow >= agent.attackEndTime then
				stopNpcLunge(agent)
				agent.model:SetAttribute("IsKicking", false)

				-- プレイヤーが蹴りで崩れたら、そのまま3連撃まで追撃する！
				if agent.pendingFollowupCombo3 then
					agent.pendingFollowupCombo3 = false
					agent.targetComboMax = 3
					startNpcSlashStep(agent, 1, faceDir, curNow)
					return
				end

				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX)
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX)
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 3. 斬撃モーション＆連撃中
		if agent.state == "Slashing" then
			updateNpcLunge(agent, curNow, dt, targetRoot)

			-- 10〜5スタッドからの突然2連撃：2撃目のチェインタイミングで 30%/40%/30% 分岐
			if agent.isSuddenMidCombo and agent.comboStep == 2 and curNow >= agent.canChainAt then
				agent.isSuddenMidCombo = false
				local roll = math.random()
				if roll < cfg.MID_COMBO_THIRD_HIT_CHANCE then
					-- 30%: ヒットしていたら3撃目まで出す
					if agent.comboLandedHit then
						agent.targetComboMax = 3
						startNpcSlashStep(agent, 3, faceDir, curNow, false)
						return
					end
				elseif roll < cfg.MID_COMBO_THIRD_HIT_CHANCE + cfg.MID_COMBO_KICK_CHANCE then
					-- 40%: 前蹴りを出す
					startNpcKick(agent, faceDir, curNow)
					return
				else
					-- 30%: 後ろに3スタッド下がる
					startNpcRetreat(agent, faceDir, cfg.MID_RETREAT_DISTANCE, curNow)
					return
				end
			end

			-- 連撃派生チェック（1→2→3）
			local maxChainDist = if agent.isSuddenMidCombo then (cfg.GUARD_STRAIGHT_RANGE + 2.0) else (cfg.ENGAGE_RANGE + 3.0)
			if agent.comboStep < agent.targetComboMax and curNow >= agent.canChainAt and dist <= maxChainDist then
				startNpcSlashStep(agent, agent.comboStep + 1, faceDir, curNow, agent.isSuddenMidCombo)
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
				agent.state = if dist <= cfg.OPEN_STRAIGHT_RANGE then "ApproachGuard" else "ApproachOpen"
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX)
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX)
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
				agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX)
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX)
				pickNewFootwork(agent, curNow)
			end
			return
		end

		-- 常時プレイヤーの方へ滑らかに向き直す
		agent.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, faceDir)

		-- 4. ガード硬直中（プレイヤーの剣撃を受けた直後の短い硬直）
		if curNow < agent.guardStunEndTime then
			agent.humanoid:Move(Vector3.zero, false)
			agent.humanoid.WalkSpeed = 0
			setWalkAnimPlaying(agent, false)
			return
		end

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

		-- 5. 距離に応じた4段階の接近・間合い調整・戦闘アルゴリズム
		if curNow >= agent.nextStrafeSwitchAt then
			pickNewFootwork(agent, curNow)
		end

		local rightDir = Vector3.new(-faceDir.Z, 0, faceDir.X)

		if dist > cfg.OPEN_STRAIGHT_RANGE and curNow >= agent.forcedGuardUntil then
			-- 【15スタッド以遠】ガードせずにまっすぐプレイヤーへ向かう
			agent.state = "ApproachOpen"
			setNpcGuard(agent, false)
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED
			agent.humanoid:Move(faceDir, false)
			setWalkAnimPlaying(agent, true, 0.95)
			return
		end

		if dist > cfg.GUARD_STRAIGHT_RANGE and curNow >= agent.forcedNoGuardUntil then
			-- 【15〜10スタッド】ガードしてまっすぐプレイヤーへ向かう
			agent.state = "ApproachGuard"
			setNpcGuard(agent, true)
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
			agent.humanoid:Move(faceDir, false)
			setWalkAnimPlaying(agent, true, 0.55)
			return
		end

		if dist > cfg.CLOSE_COMBAT_RANGE and curNow >= agent.forcedGuardUntil then
			-- 【10〜5スタッド】前後左右ランダム移動（盾ガード／ノーガード歩行を混在）＋突然の2連撃
			if curNow >= agent.nextMidSuddenAt and curNow >= agent.forcedNoGuardUntil then
				agent.nextMidSuddenAt = curNow + randRange(cfg.MID_SUDDEN_COMBO_INTERVAL_MIN, cfg.MID_SUDDEN_COMBO_INTERVAL_MAX)
				if math.random() < cfg.MID_SUDDEN_COMBO_CHANCE then
					agent.targetComboMax = 2
					startNpcSlashStep(agent, 1, faceDir, curNow, true)
					return
				end
			end

			local walkAnimSpeed = 0.55
			if agent.midWalkNoGuard or curNow < agent.forcedNoGuardUntil then
				-- 盾を構えないで前後左右にランダム移動
				agent.state = "ApproachOpen"
				setNpcGuard(agent, false)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED
				walkAnimSpeed = 0.90
			else
				-- 盾を構えながら前後左右にランダム移動
				agent.state = "ApproachGuard"
				setNpcGuard(agent, true)
				agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
			end

			local midMove = faceDir * agent.depthBias + rightDir * (agent.strafeSign * 0.78)
			if midMove.Magnitude > 0.1 then
				agent.humanoid:Move(midMove.Unit, false)
				setWalkAnimPlaying(agent, true, walkAnimSpeed)
			else
				agent.humanoid:Move(Vector3.zero, false)
				setWalkAnimPlaying(agent, false)
			end
			return
		end

		-- 【5〜0スタッド】ガードしながら相手の方を向き、前後左右にランダム移動しつつ戦闘アルゴリズムを実行
		if curNow < agent.forcedNoGuardUntil then
			agent.state = "ApproachOpen"
			setNpcGuard(agent, false)
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED
		else
			agent.state = "ApproachGuard"
			setNpcGuard(agent, true)
			agent.humanoid.WalkSpeed = cfg.WALK_SPEED * CombatConfig.GUARD_SPEED_MULTIPLIER
		end

		if curNow >= agent.forcedGuardUntil then
			-- プレイヤーがずっとガードし続けている場合は、たまに前蹴りを打つ
			if
				playerGuarding
				and dist <= cfg.KICK_RANGE
				and agent.playerGuardTime >= agent.playerGuardKickThreshold
				and curNow >= agent.kickCooldownUntil
			then
				startNpcKick(agent, faceDir, curNow)
				return
			end

			-- 剣撃が届く間合いに入ったら一定間隔で通常剣撃も仕掛ける（ガード維持との駆け引き）
			local playerAttacking = targetChar:GetAttribute("IsSlashing") == true
				or targetChar:GetAttribute("IsKicking") == true
			if dist <= cfg.ENGAGE_RANGE and not playerAttacking and curNow >= agent.nextDecisionAt then
				if math.random() < cfg.NEUTRAL_SLASH_CHANCE then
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
					agent.nextDecisionAt = curNow + randRange(cfg.DECISION_INTERVAL_MIN, cfg.DECISION_INTERVAL_MAX)
				end
			end
		end

		-- 5〜0スタッド：ガードしながら前後左右ランダムにじわじわ間合いを詰める
		local creepForward = agent.depthBias
		if dist < CombatConfig.LUNGE_CONTACT_SETTINGS.STOP_DISTANCE then
			-- 体にめり込まない最小距離（2.8スタッド）を下回ったら軽く引いて間合いを保つ
			creepForward = -0.30
		elseif creepForward > 0 then
			-- 5〜0スタッドの間は急接近しすぎず、じわじわ詰める
			creepForward = math.min(creepForward, 0.55)
		end

		local guardMove = faceDir * creepForward + rightDir * (agent.strafeSign * 0.78)
		if guardMove.Magnitude > 0.1 then
			agent.humanoid:Move(guardMove.Unit, false)
			setWalkAnimPlaying(agent, true, 0.55)
		else
			agent.humanoid:Move(Vector3.zero, false)
			setWalkAnimPlaying(agent, false)
		end
	end)
end

return CombatNpcAI
