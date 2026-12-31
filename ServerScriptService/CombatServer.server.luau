--!strict
-- 3連撃コンボ・前蹴り/回転蹴り/飛び回し蹴り・盾ガード・ドッジ無敵・スプリントの状態管理、
-- サーバー権威の当たり判定・カウンターヒット・ガード有利硬直・死亡ラグドール＆2秒復活・無傷撃破時NPC増員制御
-- ※ ダメージ値（1撃目10・2撃目20・3撃目50・蹴り10）・ガード設定・当たり判定サイズは ReplicatedStorage.CombatConfig 冒頭のテーブルで変更できます

-- サービスの取得
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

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

local function getModelWorldPosition(model: Model?): Vector3?
	if not model or not model.Parent then
		return nil
	end
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function fireNearbyClients(
	originPos: Vector3?,
	maxRange: number,
	mustIncludeModelA: Model?,
	mustIncludeModelB: Model?,
	...: any
)
	if not originPos then
		combatActionEvent:FireAllClients(...)
		return
	end
	local maxRangeSq = maxRange * maxRange
	local playerA = if mustIncludeModelA then Players:GetPlayerFromCharacter(mustIncludeModelA) else nil
	local playerB = if mustIncludeModelB then Players:GetPlayerFromCharacter(mustIncludeModelB) else nil

	for _, recipient in Players:GetPlayers() do
		if recipient == playerA or recipient == playerB then
			combatActionEvent:FireClient(recipient, ...)
		else
			local pos = getModelWorldPosition(recipient.Character)
			if pos then
				local diff = pos - originPos
				if (diff.X * diff.X + diff.Y * diff.Y + diff.Z * diff.Z) <= maxRangeSq then
					combatActionEvent:FireClient(recipient, ...)
				end
			end
		end
	end
end

local staminaModifyEvent = ServerStorage:FindFirstChild("CombatStaminaModify") :: BindableEvent
if not staminaModifyEvent or not staminaModifyEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "CombatStaminaModify"
	bindable.Parent = ServerStorage
	staminaModifyEvent = bindable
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
local NEARBY_EFFECT_RANGE = 180
local NEARBY_RANGED_EFFECT_RANGE = 260
local SECTOR_HITBOX_BACK_OFFSET = 30
local TARGET_HURTBOX_RADIUS = 1.2
local AUTO_GUARD_DUMMY_TURN_RANGE = 45
local AUTO_GUARD_DUMMY_TURN_RESPONSIVENESS = 16
local AUTO_GUARD_DUMMY_MAX_ANGULAR_VEL = 14
local HIT_GUARD_DUMMY_DURATION = 120 -- [F]（喰らいガード NPC の被弾後ガード維持時間：2 秒）
local PURPLE_RANGED_TORSO_COLOR = Color3.fromRGB(138, 43, 226) -- 増員時に 1/5 で出現する遠距離型「敵」の紫 Torso 色
local NPC_ASSIGNABLE_SKILLS: { string } = { "Tackle", "SlashSkill", "BodySlam", "Blow", "Smite", "Ichimonji", "Stab" } -- 敵 1 体に 1 つ抽選するスキル一覧（プレイヤーのランダム2種抽選にも共用）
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
	isSlashSkillSuperArmor: boolean,
	isDashUppercutSuperArmor: boolean,
	isTackling: boolean,
	isTacklePostWalking: boolean,
	isDropKicking: boolean,
	isDropKickSuperArmor: boolean,
	isBodySlamming: boolean,
	isGrabSuperArmor: boolean,
	isGrabbed: boolean,
	isBlowing: boolean,
	isBlowSuperArmor: boolean,
	isSmiting: boolean,
	isSmiteSuperArmor: boolean,
	isIchimonjiing: boolean,
	isStabbing: boolean,
	isBurning: boolean,
	burnEndAt: number,
	burnToken: number,
	jumpSlashLanded: boolean,
	jumpSlashLandedAt: number,
	isKicking: boolean,
	isParrying: boolean,
	isDodging: boolean,
	isSprinting: boolean,
	isStunned: boolean,
	isDownStun: boolean,
	canUkemi: boolean,
	knockbackStartAt: number,
	knockbackExpectedLandAt: number,
	isRecoilStunned: boolean,
	isGuardStunned: boolean,
	comboStep: number,
	attackToken: number,
	pendingRangedDashToken: number,
	pendingRangedDashUntil: number,
	stunToken: number,
	guardStunToken: number,
	dodgeToken: number,
	lastAttackStartTime: number,
	slashWindowEndAt: number,
	slashDodgeCancelStartAt: number,
	slashDodgeCancelUntil: number,
	slashSkillCancelStartAt: number,
	slashSkillCancelUntil: number,
	parryWindowUntil: number,
	justGuardForceSlashUntil: number,
	dodgeEndAt: number,
	invincibleUntil: number,
	dodgeCooldownUntil: number,
	canChainAt: number,
	kickCanChainAt: number,
	comboResetAt: number,
	kickComboResetAt: number,
	finishCooldownUntil: number,
	currentAttackEndAt: number,
	stunEndAt: number,
	guardStunEndAt: number,
	slashSkillCooldownUntil: number,
	tackleCooldownUntil: number,
	tackleRunEndAt: number,
	bodySlamCooldownUntil: number,
	bodySlamToken: number,
	blowCooldownUntil: number,
	blowToken: number,
	smiteCooldownUntil: number,
	smiteToken: number,
	ichimonjiCooldownUntil: number,
	ichimonjiToken: number,
	stabCooldownUntil: number,
	stabToken: number,
	skillCancelStartAt: number,
	skillCancelUntil: number,
	breakShotCancelStartAt: number,
	breakShotCancelUntil: number,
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

type ActiveBodySlamSession = {
	token: number,
	attackerPlayer: Player?,
	attackerChar: Model,
	attackerRoot: BasePart,
	attackerPrevAnchored: boolean,
	victimModel: Model,
	victimPlayer: Player?,
	victimRoot: BasePart,
	victimPrevAnchored: boolean,
	victimTrack: AnimationTrack?,
	noCollisions: { NoCollisionConstraint },
	conns: { RBXScriptConnection },
	impacted: boolean,
	released: boolean,
}

type NonAiBurnSession = {
	token: number,
	conn: RBXScriptConnection?,
	att: Attachment?,
	lv: LinearVelocity?,
	alignOri: AlignOrientation?,
	track: AnimationTrack?,
	prevWalkSpeed: number,
	prevAutoRotate: boolean,
}

-- ファイル内の変数
local combatStates: { [Player]: PlayerCombatState } = {}
local elementBuildup: { [Model]: { [CombatConfig.ElementType]: number } } = {}
local burnTokens: { [Model]: number } = {}
local nonAiBurnSessions: { [Model]: NonAiBurnSession } = {}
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
local npcKnockbackConns: { [BasePart]: RBXScriptConnection } = {}
local npcJustRecoilTokens: { [Model]: number } = {}
local heartbreakTokens: { [Model]: number } = {}
local nokezoriUntil: { [Model]: number } = {}
local hitStunUntilByTarget: { [Model]: number } = {}
local heartbreakEndedAt: { [Model]: number } = {}
local knockdownInvincibleUntil: { [Model]: number } = {}
local knockdownInvincibleTokens: { [Model]: number } = {}
local downedUntil: { [Model]: number } = {}
local downedTokens: { [Model]: number } = {}
local npcDownAnimTokens: { [Model]: number } = {}
local playerBackFollowupTokens: { [Player]: number } = {}
local activeServerBullets: { ServerBullet } = {}
local activeBodySlamSessions: { [Model]: ActiveBodySlamSession } = {}
local grabbedTargetToAttacker: { [Model]: Model } = {}
local startActiveHitbox: (attackerPlayer: Player, attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?, activeOffsetFrames: number?) -> ()
local cleanupBodySlamSession: (attackerChar: Model, aborted: boolean) -> ()
local stopCharacterBurn: (model: Model) -> ()
local setDownedState: (targetModel: Model, duration: number, startDelay: number?) -> ()
local setCharacterShieldVisible: (character: Model, visible: boolean) -> ()

local function resetElementalBuildup(model: Model)
	elementBuildup[model] = nil
end

local function isProtectedTrainingRig(model: Model): boolean
	return model.Name == PROTECTED_TRAINING_RIG_NAME or model:GetAttribute("IsTrainingDummy") == true
end

local function applyTorsoColor(npcModel: Model, color: Color3)
	local bodyColors = npcModel:FindFirstChildOfClass("BodyColors")
	if bodyColors then
		bodyColors.TorsoColor3 = color
	end
	for _, partName in { "Torso", "UpperTorso", "LowerTorso" } do
		local torsoPart = npcModel:FindFirstChild(partName)
		if torsoPart and torsoPart:IsA("BasePart") then
			torsoPart.Color = color
		end
	end
end

-- 「敵」が 2 体以上いる状態で復活する毎に 1/5 の確率で出現する遠距離型「敵」（紫 Torso・スキルなし）の見た目と属性を適用する
local function applyPurpleRangedVariant(npcModel: Model)
	npcModel:SetAttribute("NpcArchetype", "RangedPurple")
	npcModel:SetAttribute("NpcSkill", "None")
	applyTorsoColor(npcModel, PURPLE_RANGED_TORSO_COLOR)
end

-- 戦闘 NPC「敵」の出現時ロードアウト抽選：
-- 1) 先に紫（遠距離型）の抽選を行い、紫になった場合はスキルなし（Torso は紫）
-- 2) 紫にならなかった場合はプレイヤーと同じ 3 スキルから 1 つを抽選し、そのスキルのゲージ色と同一の Torso 色にする
local function rollAndApplyCombatNpcLoadout(npcModel: Model, allowPurpleRoll: boolean)
	if
		npcModel:GetAttribute("IsCombatNPC") ~= true
		or npcModel:GetAttribute("CounterCombo3Dummy") == true
		or npcModel:GetAttribute("BlowCounterDummy") == true
	then
		return
	end
	if allowPurpleRoll and math.random() < CombatConfig.NPC_AI_SETTINGS.PURPLE_RANGED_SPAWN_CHANCE then
		applyPurpleRangedVariant(npcModel)
		return
	end
	local chosenSkill = NPC_ASSIGNABLE_SKILLS[math.random(1, #NPC_ASSIGNABLE_SKILLS)]
	local gaugeColor = CombatConfig.SKILL_GAUGE_COLORS[chosenSkill]
	npcModel:SetAttribute("NpcArchetype", "Standard")
	npcModel:SetAttribute("NpcSkill", chosenSkill)
	if gaugeColor then
		applyTorsoColor(npcModel, gaugeColor)
	end
end

-- 戦闘 NPC「敵」を倒したプレイヤーの HP を回復する（全攻撃手段共通・二重発動防止のため prevHealth > 0 を確認）
-- ※ 3レーンマップ戦の敵（IsThreeLaneMapEnemy=true）はタワー占領ポーションのみで回復するため対象外
local function tryHealPlayerOnEnemyKill(
	attackerPlayer: Player?,
	targetModel: Model,
	prevHealth: number,
	targetHumanoid: Humanoid
)
	if not attackerPlayer or prevHealth <= 0 or targetHumanoid.Health > 0 then
		return
	end
	if targetModel:GetAttribute("IsCombatNPC") ~= true then
		return
	end
	if targetModel:GetAttribute("IsThreeLaneMapEnemy") == true then
		return
	end
	local attackerChar = attackerPlayer.Character
	if not attackerChar then
		return
	end
	local attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
	if not attackerHum or attackerHum.Health <= 0 then
		return
	end
	local healAmount = CombatConfig.ENEMY_KILL_HEAL_AMOUNT
	if healAmount > 0 then
		attackerHum.Health = math.min(attackerHum.MaxHealth, attackerHum.Health + healAmount)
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

	if
		state.isStunned
		or state.isGuardStunned
		or state.isSlashing
		or state.isKicking
		or state.isParrying
		or state.isTackling
		or state.isTacklePostWalking
		or state.isDropKicking
		or state.isBodySlamming
		or state.isGrabbed
		or state.isBlowing
		or state.isSmiting
		or state.isIchimonjiing
		or state.isStabbing
		or state.isBurning
	then
		humanoid.WalkSpeed = 0
		if CombatConfig.SLASH_LOCK_JUMP then
			humanoid.JumpPower = 0
			humanoid.JumpHeight = 0
		end
	elseif state.isDodging then
		-- ドッジ中は地上移動をロックしつつ、ダッシュジャンプへ遅延ゼロで移行できるよう JumpPower / JumpHeight は維持する
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = state.baseJumpPower
		humanoid.JumpHeight = state.baseJumpHeight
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

-- 全アクション／スキル／スーパーアーマー／拘束フラグおよび対応する Character Attribute を一括で false へ戻す唯一の共通関数
-- ※ 割り込み・キャンセル・スタン・死亡時の消し漏れを構造的に防止する
local function clearAllCombatActionFlags(player: Player, character: Model?, preserveDodge: boolean?)
	local state = combatStates[player]
	if not state then
		return
	end
	local wasShieldHiddenByBlow = state.isBlowing
	state.isSlashing = false
	state.isJumpSlashing = false
	state.isBreakShotting = false
	state.isSlashSkilling = false
	state.isSlashSkillSuperArmor = false
	state.isDashUppercutSuperArmor = false
	state.isTackling = false
	state.isTacklePostWalking = false
	state.isDropKicking = false
	state.isDropKickSuperArmor = false
	state.isBodySlamming = false
	state.isGrabSuperArmor = false
	state.isGrabbed = false
	state.isBlowing = false
	state.isBlowSuperArmor = false
	state.isSmiting = false
	state.isSmiteSuperArmor = false
	state.isIchimonjiing = false
	state.isStabbing = false
	state.jumpSlashLanded = false
	state.jumpSlashLandedAt = 0
	state.isKicking = false
	state.isParrying = false
	state.isGuarding = false
	state.isSprinting = false
	state.tackleRunEndAt = 0
	state.slashWindowEndAt = 0
	state.currentAttackEndAt = 0
	state.pendingRangedDashToken = 0
	state.pendingRangedDashUntil = 0
	if not preserveDodge then
		state.isDodging = false
		state.dodgeEndAt = 0
		state.invincibleUntil = 0
	end

	local char = character or player.Character
	if char and char.Parent then
		char:SetAttribute("IsGuarding", false)
		char:SetAttribute("GuardStartedAt", 0)
		char:SetAttribute("IsSprinting", false)
		char:SetAttribute("IsSlashing", false)
		char:SetAttribute("IsJumpSlashing", false)
		char:SetAttribute("IsSlashSkilling", false)
		char:SetAttribute("IsSlashSkillSuperArmor", false)
		char:SetAttribute("IsDashUppercutSuperArmor", false)
		char:SetAttribute("IsTackling", false)
		char:SetAttribute("IsTacklePostWalking", false)
		char:SetAttribute("IsDropKicking", false)
		char:SetAttribute("IsDropKickSuperArmor", false)
		char:SetAttribute("IsBodySlamming", false)
		char:SetAttribute("IsGrabSuperArmor", false)
		char:SetAttribute("IsGrabbed", false)
		char:SetAttribute("IsBlowing", false)
		char:SetAttribute("IsBlowSuperArmor", false)
		char:SetAttribute("IsSmiting", false)
		char:SetAttribute("IsSmiteSuperArmor", false)
		char:SetAttribute("IsIchimonjiing", false)
		char:SetAttribute("IsStabbing", false)
		char:SetAttribute("IsKicking", false)
		char:SetAttribute("IsParrying", false)
		if not preserveDodge then
			char:SetAttribute("IsDodging", false)
			char:SetAttribute("IsInvincible", false)
		end
		if wasShieldHiddenByBlow then
			setCharacterShieldVisible(char, true)
		end
	end
end

local function canEnterGuard(state: PlayerCombatState): boolean
	return not state.isStunned
		and not state.isGuardStunned
		and not state.isSlashing
		and not state.isJumpSlashing
		and not state.isTackling
		and not state.isTacklePostWalking
		and not state.isDropKicking
		and not state.isBodySlamming
		and not state.isGrabbed
		and not state.isBlowing
		and not state.isSmiting
		and not state.isIchimonjiing
		and not state.isStabbing
		and not state.isBurning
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
		-- 1撃目・2撃目直後のコンボ／蹴り派生受付中（右クリック＋左クリックで MmaKick / SpinKick に派生する猶予中）は comboStep を保持する
		if not ((state.comboStep == 1 or state.comboStep == 2) and os.clock() <= math.max(state.comboResetAt, state.kickComboResetAt)) then
			state.comboStep = 0
			state.comboResetAt = 0
			state.kickComboResetAt = 0
		end
	else
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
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

-- 装備モデル（剣・盾）の一時非表示／元透明度復元（OriginalTransparency 属性保存方式）
local function setCharacterEquipmentVisible(character: Model, modelName: string, visible: boolean)
	local equip = character:FindFirstChild(modelName)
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

-- ガンシールド構え中（腰撃ち／狙撃モード）は右手の剣を一時的に非表示にし、解除時に元の透明度へ戻す
local function setCharacterSwordVisible(character: Model, visible: boolean)
	setCharacterEquipmentVisible(character, "EquippedMedievalSword", visible)
end

-- ボディスラム発動中は左手の盾も一時的に非表示にし、終了・中断時に元の透明度へ戻す
setCharacterShieldVisible = function(character: Model, visible: boolean)
	setCharacterEquipmentVisible(character, "EquippedMedievalShield", visible)
end

-- プレイヤーの現在状態（ガンシールド構え・ボディスラム・ブロウ）に応じて剣・盾の表示を競合なく再評価する
local function syncPlayerWeaponVisibility(player: Player)
	local state = combatStates[player]
	local character = player.Character
	if not state or not character then
		return
	end
	local showSword = (not state.isGunShieldStance) and (not state.isBodySlamming)
	local showShield = (not state.isBodySlamming) and (not state.isBlowing)
	setCharacterSwordVisible(character, showSword)
	setCharacterShieldVisible(character, showShield)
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
		syncPlayerWeaponVisibility(player)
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
		if state.isTackling or state.isTacklePostWalking or state.isDropKicking then
			state.attackToken += 1
			state.isTackling = false
			state.isTacklePostWalking = false
			state.isDropKicking = false
			state.isDropKickSuperArmor = false
			state.isKicking = false
			state.tackleRunEndAt = 0
			state.currentAttackEndAt = 0
			state.finishCooldownUntil = 0
			if character then
				character:SetAttribute("IsTackling", false)
				character:SetAttribute("IsTacklePostWalking", false)
				character:SetAttribute("IsDropKicking", false)
				character:SetAttribute("IsDropKickSuperArmor", false)
				character:SetAttribute("IsKicking", false)
			end
			updateMovementStats(player)
		end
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

-- タックルスキル（Rキー）のクールタイム（900F = 15秒）をサーバー時刻基準でクライアントへ同期する
local function syncTackleSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.TACKLE_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("TackleSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"TackleSkillCooldownEndServerTime",
		if cooldownRemainingSec > 0 then (workspace:GetServerTimeNow() + cooldownRemainingSec) else 0
	)
end

-- ボディスラムスキル（Gキー）のクールタイム（900F = 15秒）をサーバー時刻基準でクライアントへ同期する
local function syncBodySlamSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.BODY_SLAM_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("BodySlamSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"BodySlamSkillCooldownEndServerTime",
		if cooldownRemainingSec > 0 then (workspace:GetServerTimeNow() + cooldownRemainingSec) else 0
	)
end

-- ブロウスキルのクールタイム（900F = 15秒）をサーバー時刻基準でクライアントへ同期する
local function syncBlowSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.BLOW_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("BlowSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"BlowSkillCooldownEndServerTime",
		if cooldownRemainingSec > 0 then (workspace:GetServerTimeNow() + cooldownRemainingSec) else 0
	)
end

-- スマイトスキルのクールタイム（900F = 15秒）をサーバー時刻基準でクライアントへ同期する
local function syncSmiteSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.SMITE_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("SmiteSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"SmiteSkillCooldownEndServerTime",
		if cooldownRemainingSec > 0 then (workspace:GetServerTimeNow() + cooldownRemainingSec) else 0
	)
end

-- 一文字斬りスキルのクールタイム（900F = 15秒）をサーバー時刻基準でクライアントへ同期する
local function syncIchimonjiSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.ICHIMONJI_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("IchimonjiSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"IchimonjiSkillCooldownEndServerTime",
		if cooldownRemainingSec > 0 then (workspace:GetServerTimeNow() + cooldownRemainingSec) else 0
	)
end

local function syncStabSkillCooldownAttributes(player: Player, cooldownRemainingSec: number)
	local totalSec = CombatConfig.STAB_SKILL.COOLDOWN / FRAME_RATE
	player:SetAttribute("StabSkillCooldownDuration", totalSec)
	player:SetAttribute(
		"StabSkillCooldownEndServerTime",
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
	if reactionKey == "FaceCrumple" or reactionKey == "Stagger" or reactionKey == "Nokezori" or reactionKey == "Blowback" or reactionKey == "BlowbackProne" then
		return 1
	end
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	return math.clamp((reactionCfg.DURATION / FRAME_RATE) / math.max(appliedStunDuration, 6 / FRAME_RATE), 0.25, 1.37)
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
	appliedStunDuration: number?,
	landDuration: number?,
	isSlam: boolean?
)
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	local existingAnimator = targetHumanoid:FindFirstChildOfClass("Animator")
	local animator: Animator
	if existingAnimator then
		animator = existingAnimator
	else
		local created = Instance.new("Animator")
		created.Parent = targetHumanoid
		animator = created
	end

	npcDownAnimTokens[targetModel] = (npcDownAnimTokens[targetModel] or 0) + 1
	local myDownAnimToken = npcDownAnimTokens[targetModel]

	local cache = npcTrackCache[targetModel]
	if not cache then
		cache = {}
		npcTrackCache[targetModel] = cache
		targetModel.AncestryChanged:Connect(function(_, parent)
			if not parent then
				npcTrackCache[targetModel] = nil
				npcDownAnimTokens[targetModel] = nil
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
		if isBlowback and not isSlam and landDuration and landDuration > 0 then
			-- 吹っ飛び／浮かし：着地までに 41F（倒れ定着）へ到達 → 30F 地上ダウン静止 → 53F（PushUp_Start）から起き上がり再開
			local kdCfg = CombatConfig.KNOCKDOWN_SETTINGS
			local holdPosSec = kdCfg.DOWN_HOLD_ANIM_FRAME / FRAME_RATE
			local getupStartPosSec = kdCfg.GETUP_ANIM_START_FRAME / FRAME_RATE
			local downStaySec = kdCfg.DOWN_STAY_FRAMES / FRAME_RATE
			local airSpeed = math.clamp(holdPosSec / landDuration, 0.35, 2.2)
			local activeTrack = track

			activeTrack:Play(0, 1, airSpeed)
			activeTrack:AdjustSpeed(airSpeed)

			task.delay(landDuration, function()
				if npcDownAnimTokens[targetModel] ~= myDownAnimToken or not targetModel.Parent or targetHumanoid.Health <= 0 then
					return
				end
				if not activeTrack.IsPlaying then
					activeTrack:Play(0, 1, 0)
				end
				activeTrack.TimePosition = holdPosSec
				activeTrack:AdjustSpeed(0)
			end)

			task.delay(landDuration + downStaySec, function()
				if npcDownAnimTokens[targetModel] ~= myDownAnimToken or not targetModel.Parent or targetHumanoid.Health <= 0 then
					return
				end
				if not activeTrack.IsPlaying then
					activeTrack:Play(0, 1, 1)
				end
				activeTrack.TimePosition = getupStartPosSec
				activeTrack:AdjustSpeed(1)
			end)
		else
			playSpeed = if appliedStunDuration
				then computeHitReactPlaybackSpeed(reactionKey, appliedStunDuration)
				else 1
			track:Play(fadeTime, 1, playSpeed)
			track:AdjustSpeed(playSpeed)
		end
	end
end

-- R6 キャラクターをバラバラにせず、とどめ方向へ自然に倒れるラグドールへ切り替える
local function applyRagdollDeath(model: Model, isNpc: boolean)
	if ragdolledModels[model] or not model.Parent then
		return
	end
	ragdolledModels[model] = true
	npcDownAnimTokens[model] = (npcDownAnimTokens[model] or 0) + 1
	setDownedState(model, 0)
	resetElementalBuildup(model)
	stopCharacterBurn(model)
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			ragdolledModels[model] = nil
			lastHitDirection[model] = nil
			heartbreakEndedAt[model] = nil
			elementBuildup[model] = nil
			burnTokens[model] = nil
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

-- プレイヤー出現時に E / R スロットへスキルを割り当てる（ログイン画面で選択済みの場合は維持し、未設定時のみランダム抽選）
local function rollPlayerTwoSkills(player: Player)
	local currentE = player:GetAttribute("EquippedSkillE")
	local currentR = player:GetAttribute("EquippedSkillR")
	local isValidE = typeof(currentE) == "string" and table.find(NPC_ASSIGNABLE_SKILLS, currentE) ~= nil
	local isValidR = typeof(currentR) == "string" and table.find(NPC_ASSIGNABLE_SKILLS, currentR) ~= nil
	if isValidE and isValidR and currentE ~= currentR then
		return
	end

	local pool = table.clone(NPC_ASSIGNABLE_SKILLS)
	for i = #pool, 2, -1 do
		local j = math.random(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	player:SetAttribute("EquippedSkillE", pool[1])
	player:SetAttribute("EquippedSkillR", pool[2])
end

local function isPlayerSkillEquipped(player: Player, skillName: string): boolean
	return player:GetAttribute("EquippedSkillE") == skillName
		or player:GetAttribute("EquippedSkillR") == skillName
end

-- 3レーンマップ戦の敵（タワー敵・キング）の初期設定＆死亡時ラグドール処理（自動復活・増殖なし）
local function setupThreeLaneMapEnemy(model: Model)
	if model:GetAttribute("IsThreeLaneMapEnemy") ~= true or trainingRigRespawnBound[model] then
		return
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	trainingRigRespawnBound[model] = true
	humanoid.BreakJointsOnDeath = false
	humanoid.AutoRotate = false

	local customHpAttr = model:GetAttribute("CustomMaxHealth")
	local targetMaxHp = if typeof(customHpAttr) == "number" and customHpAttr > 0
		then customHpAttr
		else CombatConfig.DEFAULT_MAX_HEALTH
	humanoid.MaxHealth = targetMaxHp
	humanoid.Health = targetMaxHp

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			pcall(function()
				desc:SetNetworkOwner(nil)
			end)
		end
	end

	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			trainingRigRespawnBound[model] = nil
		end
	end)

	local diedHandled = false
	humanoid.Died:Connect(function()
		if diedHandled then
			return
		end
		diedHandled = true
		model:SetAttribute("IsGuarding", false)
		model:SetAttribute("GuardStartedAt", 0)
		setHeartbreakState(model, false)
		applyRagdollDeath(model, true)
		task.delay(4, function()
			if model.Parent then
				model:Destroy()
			end
		end)
	end)
end

-- 練習用ダミー（アニメーション再生 / IsTrainingDummy=true）が体力0で死亡したあと、RESPAWN_DELAY秒後に元位置へ復活させる
local function setupTrainingRigRespawn(model: Model)
	if model:GetAttribute("IsThreeLaneMapEnemy") == true then
		setupThreeLaneMapEnemy(model)
		return
	end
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
		-- 初回出現個体（NpcSkill 未設定）にもスキル 1 種抽選＆ゲージ色 Torso を適用（原型テンプレート保存後のため雛形は汚染しない）
		if model:GetAttribute("NpcSkill") == nil then
			rollAndApplyCombatNpcLoadout(model, false)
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
				-- 先に紫抽選（2体以上時の復活毎に 1/5・紫ならスキルなし）、外れたら全 6 スキルから 1 種抽選＆ゲージ色 Torso を適用
				rollAndApplyCombatNpcLoadout(fresh, hadMultipleCombatNpcs)
			end
			rigSpawnCFrames[fresh] = mySpawnCFrame
			fresh:PivotTo(mySpawnCFrame)
			fresh.Parent = workspace

			-- プレイヤーにダメージを与えられずに倒された場合は戦闘 NPC をさらに1体増やす（増員個体にもスキル 1 種抽選＆ゲージ色 Torso を適用）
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
				rollAndApplyCombatNpcLoadout(extraNpc, false)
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
	local anim: Animation
	local ok: boolean
	local loadedTrack: AnimationTrack?
	local alignAtt: Attachment
	local alignOri: AlignOrientation
	local dummy: AutoGuardDummyState

	if not isAlwaysGuard and not isHitGuard then
		return
	end
	if autoGuardDummies[model] then
		return
	end

	local foundHumanoid = model:FindFirstChildOfClass("Humanoid")
	local foundRoot = model:FindFirstChild("HumanoidRootPart")
	if not foundHumanoid or not foundRoot or not foundRoot:IsA("BasePart") then
		return
	end
	local humanoid: Humanoid = foundHumanoid
	local rootPart: BasePart = foundRoot

	-- サーバー側で物理・アニメーションを安定制御するため、未固定パーツの NetworkOwner をサーバーに固定する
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
		local newAnimator = Instance.new("Animator")
		newAnimator.Parent = humanoid
		animator = newAnimator
	end

	anim = Instance.new("Animation")
	anim.AnimationId = CombatConfig.GUARD_ANIMATION_ID
	ok, loadedTrack = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	anim:Destroy()

	if not ok or not loadedTrack then
		return
	end
	local track: AnimationTrack = loadedTrack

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

	local newDummy: AutoGuardDummyState = {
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
	dummy = newDummy
	autoGuardDummies[model] = newDummy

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

-- 技設定（DIRECTION_MODE / ANGLE_DEG）に基づいて水平押し出し方向ベクトルを算出する
local function resolveMovePushDirection(
	mode: CombatConfig.PushDirectionMode,
	angleDeg: number,
	fromOriginDir: Vector3,
	attackerForwardDir: Vector3,
	rawDiff: Vector3
): Vector3
	local baseDir = if mode == "AttackerForward" then attackerForwardDir else fromOriginDir
	if baseDir.Magnitude <= 1e-4 then
		baseDir = Vector3.new(0, 0, -1)
	else
		baseDir = Vector3.new(baseDir.X, 0, baseDir.Z).Unit
	end

	if mode == "LateralAngle" then
		local fwd = if attackerForwardDir.Magnitude > 1e-4 then attackerForwardDir.Unit else baseDir
		local rightFlat = fwd:Cross(Vector3.yAxis)
		local rightUnit = if rightFlat.Magnitude > 1e-4 then rightFlat.Unit else Vector3.new(1, 0, 0)
		local sideDot = rawDiff:Dot(rightUnit)
		local sideSign = if math.abs(sideDot) > 0.05
			then (if sideDot >= 0 then 1 else -1)
			else (if math.random() < 0.5 then 1 else -1)
		local rad = math.rad(angleDeg)
		local combined = rightUnit * (sideSign * math.sin(rad)) + fwd * math.cos(rad)
		return if combined.Magnitude > 1e-4 then combined.Unit else fwd
	end

	if math.abs(angleDeg) > 1e-4 then
		local rotated = CFrame.Angles(0, math.rad(angleDeg), 0):VectorToWorldSpace(baseDir)
		local flatRot = Vector3.new(rotated.X, 0, rotated.Z)
		if flatRot.Magnitude > 1e-4 then
			return flatRot.Unit
		end
	end
	return baseDir
end

-- 浮かし／吹っ飛びの上昇中（0〜頂点）のみ「攻撃側 ↔ 浮かされた対象」ペア間の衝突を一時無効化する
-- ※ 喰らった側の床・壁・他キャラクターとの衝突は通常通り維持される
local function disablePairCollisionDuringAscent(attackerChar: Model, targetModel: Model, ascentDuration: number)
	if ascentDuration <= 0 or not attackerChar.Parent or not targetModel.Parent or attackerChar == targetModel then
		return
	end

	local existing = targetModel:FindFirstChild("LaunchAscentNoCollision")
	if existing then
		existing:Destroy()
	end

	local function collectCollidableBodyParts(model: Model): { BasePart }
		local parts: { BasePart } = {}
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") and (child.CanCollide or child.Name == "Torso" or child.Name == "Head" or child.Name == "HumanoidRootPart") then
				table.insert(parts, child)
			end
		end
		return parts
	end

	local attackerParts = collectCollidableBodyParts(attackerChar)
	local targetParts = collectCollidableBodyParts(targetModel)
	if #attackerParts == 0 or #targetParts == 0 then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = "LaunchAscentNoCollision"
	for _, aPart in attackerParts do
		for _, tPart in targetParts do
			local ncc = Instance.new("NoCollisionConstraint")
			ncc.Part0 = aPart
			ncc.Part1 = tPart
			ncc.Enabled = true
			ncc.Parent = folder
		end
	end
	folder.Parent = targetModel

	task.delay(ascentDuration, function()
		if folder.Parent then
			folder:Destroy()
		end
	end)
end

-- NPC（サーバー所有オブジェクト）向けの押し戻し・放物線吹っ飛び／浮かし・叩きつけ（着地後バウンド対応）
local function applyServerKnockback(
	targetRoot: BasePart,
	directionXZ: Vector3,
	speed: number,
	duration: number,
	arcHeight: number?,
	isSlam: boolean?
)
	local safeHeight = if arcHeight and arcHeight > 0 then arcHeight else 0
	local slamMode = (isSlam == true)
	local hasMotion = (speed > 0 and duration > 0) or (safeHeight > 0 and duration > 0)
	if targetRoot.Anchored or (not hasMotion and not slamMode) then
		return
	end

	local flat = Vector3.new(directionXZ.X, 0, directionXZ.Z)
	if flat.Magnitude > 1e-4 then
		flat = flat.Unit
	else
		flat = Vector3.new(0, 0, -1)
	end

	local token = (npcKnockbackTokens[targetRoot] or 0) + 1
	npcKnockbackTokens[targetRoot] = token

	local oldConn = npcKnockbackConns[targetRoot]
	if oldConn then
		oldConn:Disconnect()
		npcKnockbackConns[targetRoot] = nil
	end
	local oldVel = targetRoot:FindFirstChild("HitKnockbackVelocity")
	if oldVel then
		oldVel:Destroy()
	end
	local oldAtt = targetRoot:FindFirstChild("HitKnockbackAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end

	local parentModel = targetRoot.Parent
	local targetHum = if parentModel and parentModel:IsA("Model") then parentModel:FindFirstChildOfClass("Humanoid") else nil

	local function cleanupKnockback(zeroHorizontal: boolean)
		local c = npcKnockbackConns[targetRoot]
		if c then
			c:Disconnect()
			npcKnockbackConns[targetRoot] = nil
		end
		if targetRoot.Parent then
			local vObj = targetRoot:FindFirstChild("HitKnockbackVelocity")
			if vObj then
				vObj:Destroy()
			end
			local aObj = targetRoot:FindFirstChild("HitKnockbackAttachment")
			if aObj then
				aObj:Destroy()
			end
			if zeroHorizontal and npcKnockbackTokens[targetRoot] == token then
				local endVel = targetRoot.AssemblyLinearVelocity
				targetRoot.AssemblyLinearVelocity = Vector3.new(0, endVel.Y, 0)
			end
		end
		if npcKnockbackTokens[targetRoot] == token then
			npcKnockbackTokens[targetRoot] = nil
		end
	end

	-- 水平押し戻しのみ（高さ 0 かつ 非叩きつけ）：従来どおり最軽量の Plane モード
	if safeHeight <= 0 and not slamMode then
		if speed <= 0 or duration <= 0 then
			return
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

		local curVel = targetRoot.AssemblyLinearVelocity
		targetRoot.AssemblyLinearVelocity = Vector3.new(v.X, curVel.Y, v.Z)

		task.delay(duration, function()
			if npcKnockbackTokens[targetRoot] == token then
				cleanupKnockback(true)
			end
		end)
		return
	end

	-- 放物線（吹っ飛び／浮かし）または叩きつけ（空中落下→着地後バウンド）
	local att = Instance.new("Attachment")
	att.Name = "HitKnockbackAttachment"
	att.Parent = targetRoot

	local lv = Instance.new("LinearVelocity")
	lv.Name = "HitKnockbackVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge
	lv.VectorVelocity = Vector3.zero
	lv.Parent = targetRoot

	local slamDef = CombatConfig.SLAM_DEFAULTS
	local maxFallSec = slamDef.MAX_FALL_FRAMES / FRAME_RATE
	local isAirborneNow = (targetHum ~= nil) and (targetHum.FloorMaterial == Enum.Material.Air)
	local phase: "SlamFall" | "Arc" = if slamMode and isAirborneNow then "SlamFall" else "Arc"
	local phaseStart = os.clock()
	local horizVel = flat * speed

	local function beginArcPhase()
		if not hasMotion then
			targetRoot.AssemblyLinearVelocity = Vector3.zero
			cleanupKnockback(true)
			return
		end
		phase = "Arc"
		phaseStart = os.clock()
		local vy0 = if safeHeight > 0 then (4 * safeHeight / duration) else 0
		if safeHeight > 0 and targetHum and targetHum.FloorMaterial ~= Enum.Material.Air then
			targetHum:ChangeState(Enum.HumanoidStateType.Freefall)
		end
		local initVel = Vector3.new(horizVel.X, vy0, horizVel.Z)
		lv.VectorVelocity = initVel
		targetRoot.AssemblyLinearVelocity = initVel
	end

	if phase == "SlamFall" then
		local fallVel = Vector3.new(0, -slamDef.DOWN_SPEED, 0)
		lv.VectorVelocity = fallVel
		targetRoot.AssemblyLinearVelocity = fallVel
	else
		beginArcPhase()
		if npcKnockbackTokens[targetRoot] ~= token then
			return
		end
	end

	npcKnockbackConns[targetRoot] = RunService.Heartbeat:Connect(function()
		if npcKnockbackTokens[targetRoot] ~= token or not targetRoot.Parent or targetRoot.Anchored or not lv.Parent then
			cleanupKnockback(false)
			return
		end

		local elapsed = os.clock() - phaseStart
		if phase == "SlamFall" then
			local landed = (targetHum ~= nil and targetHum.FloorMaterial ~= Enum.Material.Air)
			if landed or elapsed >= maxFallSec then
				beginArcPhase()
			else
				lv.VectorVelocity = Vector3.new(0, -slamDef.DOWN_SPEED, 0)
			end
			return
		end

		if elapsed >= duration then
			cleanupKnockback(true)
			return
		end
		if safeHeight > 0 and elapsed >= duration * 0.55 and targetHum and targetHum.FloorMaterial ~= Enum.Material.Air then
			cleanupKnockback(true)
			return
		end

		local vy = if safeHeight > 0
			then (4 * safeHeight / duration) * (1 - 2 * (elapsed / duration))
			else targetRoot.AssemblyLinearVelocity.Y
		lv.VectorVelocity = Vector3.new(horizVel.X, vy, horizVel.Z)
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
		latest.attackToken += 1
		currentToken = latest.attackToken
		clearAllCombatActionFlags(player, character, false)
		latest.isSlashing = true
		latest.lastAttackStartTime = now
		latest.slashWindowEndAt = now + hitCfg.ACTIVE_END / (FRAME_RATE * speed)
		latest.slashDodgeCancelStartAt = 0
		latest.slashDodgeCancelUntil = 0
		latest.comboStep = 0
		latest.comboResetAt = 0
		latest.canChainAt = now + moveLockDuration
		latest.currentAttackEndAt = now + moveLockDuration
		latest.finishCooldownUntil = now + moveLockDuration + followupCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(player)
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
	eventName: string,
	arcHeight: number?,
	isSlam: boolean?
)
	local state = combatStates[player]
	local now = os.clock()
	local myStunToken: number
	local isRecoil = (eventName == "AttackRecoil")
	if not state then
		return
	end
	-- ボディスラム投げ中・燃焼（燃えパニック走り）中のスーパーアーマー：HP 0 で死亡しない限り一切のスタン・ノックバックで中断させない
	if state.isGrabSuperArmor or state.isBurning then
		return
	end
	-- タックル疾走中・ドロップキック着地前（28Fまで）・スラッシュ判定発生前・後方ダッシュ攻撃判定発生前・ブロウ判定終了前（32Fまで）・スマイト跳躍中（22F〜62F）のスーパーアーマー：ジャストガード弾かれ以外は中断させない
	if (state.isTackling or state.isDropKickSuperArmor or state.isSlashSkillSuperArmor or state.isDashUppercutSuperArmor or state.isBlowSuperArmor or state.isSmiteSuperArmor) and eventName ~= "JustAttackRecoil" then
		return
	end
	-- ブレイクショット発動中は吹っ飛び以外の通常反撃で中断させない（スーパーアーマー）
	if state.isBreakShotting and reactionKey ~= "Blowback" and reactionKey ~= "BlowbackProne" then
		return
	end

	if state.isBodySlamming then
		cleanupBodySlamSession(character, true)
	end

	state.stunToken += 1
	myStunToken = state.stunToken
	state.attackToken += 1 -- 実行中の攻撃・判定・連撃を即座に中断
	state.dodgeToken += 1
	clearAllCombatActionFlags(player, character, false)
	state.isGuardStunned = false
	state.guardStunEndAt = 0
	state.isStunned = true
	state.stunEndAt = now + stunDuration
	local isDownStun = (reactionKey == "Blowback" or reactionKey == "BlowbackProne")
	state.isDownStun = isDownStun
	state.canUkemi = isDownStun and (isSlam ~= true) and pushDuration > 0
	state.knockbackStartAt = now
	state.knockbackExpectedLandAt = now + pushDuration
	state.isRecoilStunned = isRecoil
	state.parryWindowUntil = 0
	state.justGuardForceSlashUntil = 0
	state.breakShotCancelStartAt = 0
	state.breakShotCancelUntil = 0
	if not isRecoil then
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
	end
	state.slashSkillCancelStartAt = 0
	state.slashSkillCancelUntil = 0
	-- 3連撃をガードされて弾かれた場合のみ、元のダッシュキャンセル受付時間（最低でもガード直後 10F）を引き継ぐ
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
	state.kickComboResetAt = 0

	character:SetAttribute("IsGuardStunned", false)
	syncPlayerWeaponVisibility(player)
	character:SetAttribute("IsStunned", true)
	character:SetAttribute("ComboStep", 0)
	updateMovementStats(player)

	combatActionEvent:FireClient(player, eventName, reactionKey, stunDuration, pushDir, pushSpeed, pushDuration, arcHeight or 0, isSlam == true)

	task.delay(stunDuration, function()
		local latest = combatStates[player]
		if latest and latest.stunToken == myStunToken then
			latest.isStunned = false
			latest.isDownStun = false
			latest.canUkemi = false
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
		local resolvedTargetPlayer: Player = targetPlayer
		targetState = combatStates[resolvedTargetPlayer]
		if not targetState then
			return
		end
		targetState.stunToken += 1
		myStunToken = targetState.stunToken
		targetState.attackToken += 1
		targetState.dodgeToken += 1
		clearAllCombatActionFlags(resolvedTargetPlayer, targetModel, false)
		targetState.isGuardStunned = false
		targetState.guardStunEndAt = 0
		targetState.isStunned = true
		targetState.stunEndAt = os.clock() + holdDuration
		targetState.isRecoilStunned = false
		targetState.slashDodgeCancelStartAt = 0
		targetState.slashDodgeCancelUntil = 0
		targetState.parryWindowUntil = 0
		targetState.justGuardForceSlashUntil = 0
		targetState.comboStep = 0
		targetState.comboResetAt = 0

		targetModel:SetAttribute("IsGuardStunned", false)
		targetModel:SetAttribute("IsStunned", true)
		targetModel:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(resolvedTargetPlayer)
		updateMovementStats(resolvedTargetPlayer)

		combatActionEvent:FireClient(resolvedTargetPlayer, "HoldStunForBreakShot", holdDuration)

		task.delay(holdDuration, function()
			local latest = combatStates[resolvedTargetPlayer]
			if latest and latest.stunToken == myStunToken then
				latest.isStunned = false
				latest.isRecoilStunned = false
				if targetModel.Parent then
					targetModel:SetAttribute("IsStunned", false)
				end
				tryResumeHeldGuard(resolvedTargetPlayer)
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

-- 地上ダウン維持（着地後 30F 間／ボディスラム叩きつけ後の地上ダウン区間）の付与・予約（ダウン特性攻撃のみヒット許可）
setDownedState = function(targetModel: Model, duration: number, startDelay: number?)
	local token = (downedTokens[targetModel] or 0) + 1
	downedTokens[targetModel] = token

	local function clearNow()
		downedUntil[targetModel] = nil
		if targetModel.Parent then
			targetModel:SetAttribute("IsDowned", false)
		end
	end

	local function activateFor(downSec: number)
		if downedTokens[targetModel] ~= token or not targetModel.Parent then
			return
		end
		local hum = targetModel:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			clearNow()
			return
		end
		downedUntil[targetModel] = os.clock() + downSec
		targetModel:SetAttribute("IsDowned", true)
		task.delay(downSec, function()
			if downedTokens[targetModel] ~= token then
				return
			end
			downedUntil[targetModel] = nil
			if targetModel.Parent then
				targetModel:SetAttribute("IsDowned", false)
			end
		end)
	end

	if duration <= 0 then
		clearNow()
		return
	end

	local safeDelay = if startDelay and startDelay > 0 then startDelay else 0
	if safeDelay > 0 then
		downedUntil[targetModel] = nil
		if targetModel.Parent then
			targetModel:SetAttribute("IsDowned", false)
		end
		task.delay(safeDelay, function()
			activateFor(duration)
		end)
	else
		activateFor(duration)
	end
end

local function isTargetDowned(targetModel: Model): boolean
	local untilAt = downedUntil[targetModel]
	if untilAt and os.clock() < untilAt then
		return true
	end
	return targetModel:GetAttribute("IsDowned") == true
end

-- 起き上がり無敵の付与・予約（startDelay > 0 の場合は起き上がり開始フレーム到達時にのみ無敵化。空中・ダウン中の追撃時はトークン更新で予約自動解除）
local function setKnockdownInvincibility(targetModel: Model, duration: number, startDelay: number?)
	local token = (knockdownInvincibleTokens[targetModel] or 0) + 1
	knockdownInvincibleTokens[targetModel] = token

	local function clearNow()
		knockdownInvincibleUntil[targetModel] = nil
		if targetModel.Parent then
			targetModel:SetAttribute("IsKnockdownInvincible", false)
			combatActionEvent:FireAllClients("KnockdownInvincible", targetModel, 0)
		end
	end

	local function activateFor(invincSec: number)
		if knockdownInvincibleTokens[targetModel] ~= token or not targetModel.Parent then
			return
		end
		local hum = targetModel:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			clearNow()
			return
		end
		knockdownInvincibleUntil[targetModel] = os.clock() + invincSec
		targetModel:SetAttribute("IsKnockdownInvincible", true)
		combatActionEvent:FireAllClients("KnockdownInvincible", targetModel, invincSec)
		task.delay(invincSec, function()
			if knockdownInvincibleTokens[targetModel] ~= token then
				return
			end
			knockdownInvincibleUntil[targetModel] = nil
			if targetModel.Parent then
				targetModel:SetAttribute("IsKnockdownInvincible", false)
			end
		end)
	end

	if duration <= 0 then
		clearNow()
		return
	end

	local safeDelay = if startDelay and startDelay > 0 then startDelay else 0
	if safeDelay > 0 then
		-- 空中〜ダウン着地中は無敵にせず（追撃可能）、起き上がりモーション開始フレーム到達で無敵を付与する
		knockdownInvincibleUntil[targetModel] = nil
		if targetModel.Parent then
			targetModel:SetAttribute("IsKnockdownInvincible", false)
			combatActionEvent:FireAllClients("KnockdownInvincible", targetModel, 0)
		end
		task.delay(safeDelay, function()
			activateFor(duration)
		end)
	else
		activateFor(duration)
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

-- スーパーアーマー判定：該当状態なら被ダメージ倍率を返し、非スーパーアーマー時は nil を返す
-- ・ボディスラム投げ中（IsGrabSuperArmor）：0.5 倍
-- ・タックル疾走中（IsTackling、後隙歩行 IsTacklePostWalking は対象外）：1.0 倍
-- ・ドロップキック着地まで（IsDropKickSuperArmor、0F〜28F）：1.0 倍
-- ・スラッシュ攻撃判定発生まで（IsSlashSkillSuperArmor、0F〜20F）：1.0 倍
-- ・後方ダッシュ攻撃判定発生まで（IsDashUppercutSuperArmor、0F〜22F）：0.8 倍（ダメージ -20%）
local function getSuperArmorDamageMultiplier(targetModel: Model): number?
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if targetPlayer then
		local targetState = combatStates[targetPlayer]
		if targetState then
			if targetState.isGrabSuperArmor then
				return CombatConfig.BODY_SLAM_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
			if targetState.isTackling then
				return CombatConfig.TACKLE_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
			if targetState.isDropKickSuperArmor then
				return CombatConfig.DROP_KICK.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
			if targetState.isSlashSkillSuperArmor then
				return CombatConfig.SLASH_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
			if targetState.isDashUppercutSuperArmor then
				return CombatConfig.DASH_ATTACKS.Backward.SUPER_ARMOR_DAMAGE_MULTIPLIER or 0.8
			end
			if targetState.isBlowSuperArmor then
				return CombatConfig.BLOW_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
			if targetState.isSmiteSuperArmor then
				return CombatConfig.SMITE_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
			if targetState.isBurning then
				return CombatConfig.ELEMENT_STATUS.BURN.SUPER_ARMOR_DAMAGE_MULTIPLIER
			end
		end
	end
	if targetModel:GetAttribute("IsBurning") == true then
		return CombatConfig.ELEMENT_STATUS.BURN.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	if targetModel:GetAttribute("IsGrabSuperArmor") == true then
		return CombatConfig.BODY_SLAM_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	if targetModel:GetAttribute("IsTackling") == true then
		return CombatConfig.TACKLE_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	if targetModel:GetAttribute("IsDropKickSuperArmor") == true then
		return CombatConfig.DROP_KICK.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	if targetModel:GetAttribute("IsSlashSkillSuperArmor") == true then
		return CombatConfig.SLASH_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	if targetModel:GetAttribute("IsDashUppercutSuperArmor") == true then
		return CombatConfig.DASH_ATTACKS.Backward.SUPER_ARMOR_DAMAGE_MULTIPLIER or 0.8
	end
	if targetModel:GetAttribute("IsBlowSuperArmor") == true then
		return CombatConfig.BLOW_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	if targetModel:GetAttribute("IsSmiteSuperArmor") == true then
		return CombatConfig.SMITE_SKILL.SUPER_ARMOR_DAMAGE_MULTIPLIER
	end
	return nil
end

-- 攻撃ヒット時のスタミナ増減（攻撃側は STAMINA_GAIN 分回復、被弾側は回復分の半分・端数切り上げ分減少）
local function applyCombatHitStaminaExchange(
	attackerPlayer: Player?,
	attackerChar: Model,
	targetModel: Model,
	gainAmount: number
)
	if gainAmount <= 0 then
		return
	end

	local drainAmount = math.ceil(gainAmount / 2)
	if attackerPlayer then
		staminaModifyEvent:Fire(attackerPlayer, gainAmount)
	else
		CombatNpcAI.modifyStamina(attackerChar, gainAmount)
	end

	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if targetPlayer then
		staminaModifyEvent:Fire(targetPlayer, -drainAmount)
	else
		CombatNpcAI.modifyStamina(targetModel, -drainAmount)
	end
end

-- 練習用ダミー等の非 AI NPC 向け「燃えパニック走り」終了・物理拘束解放
local function stopNonAiBurn(model: Model)
	local session = nonAiBurnSessions[model]
	if not session then
		return
	end
	nonAiBurnSessions[model] = nil
	if session.conn then
		session.conn:Disconnect()
		session.conn = nil
	end
	if session.lv and session.lv.Parent then
		session.lv:Destroy()
	end
	if session.alignOri and session.alignOri.Parent then
		session.alignOri:Destroy()
	end
	if session.att and session.att.Parent then
		session.att:Destroy()
	end
	if session.track and session.track.IsPlaying then
		session.track:Stop(CombatConfig.ELEMENT_STATUS.BURN.FADE_TIME / FRAME_RATE)
	end
	if model.Parent then
		local root = model:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local v = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.AutoRotate = session.prevAutoRotate
			if hum.Health > 0 then
				hum.WalkSpeed = session.prevWalkSpeed
			end
		end
	end
end

-- 練習用ダミー等の非 AI NPC 向け「燃えパニック走り」開始
local function startNonAiBurn(model: Model, humanoid: Humanoid, duration: number, myToken: number)
	stopNonAiBurn(model)
	local burnCfg = CombatConfig.ELEMENT_STATUS.BURN
	local root = model:FindFirstChild("HumanoidRootPart")
	local prevWalkSpeed = humanoid.WalkSpeed
	local prevAutoRotate = humanoid.AutoRotate
	local track: AnimationTrack? = nil
	local att: Attachment? = nil
	local lv: LinearVelocity? = nil
	local alignOri: AlignOrientation? = nil
	local conn: RBXScriptConnection? = nil

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = burnCfg.ANIMATION_ID
	local ok, loaded = pcall(function()
		return (animator :: Animator):LoadAnimation(anim)
	end)
	anim:Destroy()
	if ok and loaded then
		loaded.Priority = Enum.AnimationPriority.Action4
		loaded.Looped = true
		loaded:Play(burnCfg.FADE_TIME / FRAME_RATE, 1, burnCfg.PLAYBACK_SPEED)
		loaded:AdjustSpeed(burnCfg.PLAYBACK_SPEED)
		track = loaded
	end

	if root and root:IsA("BasePart") and not root.Anchored then
		local look = root.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		local dirXZ = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
		local nextTurnAt = os.clock() + 0.45
		local endAt = os.clock() + duration
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { model }

		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0

		local a = Instance.new("Attachment")
		a.Name = "BurnPanicAttachment"
		a.Parent = root
		att = a

		local v = Instance.new("LinearVelocity")
		v.Name = "BurnPanicVelocity"
		v.Attachment0 = a
		v.RelativeTo = Enum.ActuatorRelativeTo.World
		v.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		v.PrimaryTangentAxis = Vector3.new(1, 0, 0)
		v.SecondaryTangentAxis = Vector3.new(0, 0, 1)
		v.MaxForce = math.huge
		v.PlaneVelocity = Vector2.new(dirXZ.X * burnCfg.RUN_SPEED, dirXZ.Z * burnCfg.RUN_SPEED)
		v.Parent = root
		lv = v

		local ao = Instance.new("AlignOrientation")
		ao.Name = "BurnPanicOrientation"
		ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
		ao.Attachment0 = a
		ao.MaxTorque = 100000
		ao.Responsiveness = burnCfg.TURN_RESPONSIVENESS
		ao.CFrame = CFrame.lookAt(Vector3.zero, dirXZ)
		ao.Parent = root
		alignOri = ao

		conn = RunService.Heartbeat:Connect(function()
			local nowSec = os.clock()
			if burnTokens[model] ~= myToken or not model.Parent or not root.Parent or humanoid.Health <= 0 or nowSec >= endAt then
				stopNonAiBurn(model)
				return
			end
			local wallHit = workspace:Raycast(root.Position + Vector3.new(0, 1.0, 0), dirXZ * 4.5, rayParams)
			if wallHit or nowSec >= nextTurnAt then
				local turnRad = if wallHit then math.rad(math.random(110, 175) * (if math.random() < 0.5 then -1 else 1)) else math.rad(math.random(-85, 85))
				local rotated = (CFrame.Angles(0, turnRad, 0):VectorToWorldSpace(dirXZ))
				local flatRot = Vector3.new(rotated.X, 0, rotated.Z)
				if flatRot.Magnitude > 1e-4 then
					dirXZ = flatRot.Unit
				end
				nextTurnAt = nowSec + 0.35 + math.random() * 0.45
			end
			v.PlaneVelocity = Vector2.new(dirXZ.X * burnCfg.RUN_SPEED, dirXZ.Z * burnCfg.RUN_SPEED)
			ao.CFrame = CFrame.lookAt(Vector3.zero, dirXZ)
		end)
	end

	nonAiBurnSessions[model] = {
		token = myToken,
		conn = conn,
		att = att,
		lv = lv,
		alignOri = alignOri,
		track = track,
		prevWalkSpeed = prevWalkSpeed,
		prevAutoRotate = prevAutoRotate,
	}
end

-- 燃焼（燃えパニック走り）の終了・フラグ＆エフェクト解放
stopCharacterBurn = function(model: Model)
	local wasBurning = (model:GetAttribute("IsBurning") == true) or (nonAiBurnSessions[model] ~= nil)
	local targetPlayer = Players:GetPlayerFromCharacter(model)
	if targetPlayer then
		local st = combatStates[targetPlayer]
		if st and st.isBurning then
			wasBurning = true
			st.isBurning = false
			st.burnEndAt = 0
			st.burnToken += 1
		end
	end

	burnTokens[model] = (burnTokens[model] or 0) + 1
	if model.Parent then
		model:SetAttribute("IsBurning", false)
	end
	stopNonAiBurn(model)
	if not targetPlayer then
		CombatNpcAI.onBurnEnded(model)
	else
		updateMovementStats(targetPlayer)
		tryResumeHeldGuard(targetPlayer)
	end
	if wasBurning then
		combatActionEvent:FireAllClients("BurnEnd", model)
	end
end

-- 火属性 100 到達時の追加効果「燃焼（燃えパニック走り・180F・20F毎に3ダメ・SA軽減なし）」を開始する
local function startCharacterBurn(
	attackerPlayer: Player?,
	attackerChar: Model,
	targetModel: Model,
	targetHumanoid: Humanoid
)
	if targetHumanoid.Health <= 0 or not targetModel.Parent then
		return
	end
	local burnCfg = CombatConfig.ELEMENT_STATUS.BURN
	local burnDuration = CombatConfig.getBurnDuration()
	local tickInterval = burnCfg.TICK_INTERVAL / FRAME_RATE
	local tickDamage = burnCfg.TICK_DAMAGE
	local totalTicks = math.floor(burnCfg.DURATION / burnCfg.TICK_INTERVAL)
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	local nowSec = os.clock()

	burnTokens[targetModel] = (burnTokens[targetModel] or 0) + 1
	local myToken = burnTokens[targetModel]

	targetModel:SetAttribute("IsBurning", true)
	npcDownAnimTokens[targetModel] = (npcDownAnimTokens[targetModel] or 0) + 1
	setHeartbreakState(targetModel, false)
	setDownedState(targetModel, 0)
	setKnockdownInvincibility(targetModel, 0)

	if targetPlayer then
		local tState = combatStates[targetPlayer]
		if tState then
			cleanupBodySlamSession(targetModel, true)
			tState.attackToken += 1
			tState.stunToken += 1
			tState.guardStunToken += 1
			tState.dodgeToken += 1
			tState.burnToken += 1
			clearAllCombatActionFlags(targetPlayer, targetModel, false)
			tState.isStunned = false
			tState.isDownStun = false
			tState.canUkemi = false
			tState.isRecoilStunned = false
			tState.isGuardStunned = false
			tState.stunEndAt = 0
			tState.guardStunEndAt = 0
			tState.isBurning = true
			tState.burnEndAt = nowSec + burnDuration
			targetModel:SetAttribute("IsStunned", false)
			targetModel:SetAttribute("IsGuardStunned", false)
			targetModel:SetAttribute("IsBurning", true)
			syncPlayerWeaponVisibility(targetPlayer)
			updateMovementStats(targetPlayer)
		end
	else
		cleanupBodySlamSession(targetModel, true)
		npcJustRecoilTokens[targetModel] = (npcJustRecoilTokens[targetModel] or 0) + 1
		stopNpcHitReaction(targetModel, 0)
		local handledByAi = CombatNpcAI.onBurnStarted(targetModel, burnDuration)
		if not handledByAi then
			startNonAiBurn(targetModel, targetHumanoid, burnDuration, myToken)
		end
	end

	-- 周囲クライアントへ全身炎エフェクト＋対象プレイヤーのパニック走り開始を通知
	fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "BurnStart", targetModel, burnDuration)

	-- 20F ごとに 3 ダメージを与える燃焼スリップダメージループ
	task.spawn(function()
		for _ = 1, totalTicks do
			task.wait(tickInterval)
			if burnTokens[targetModel] ~= myToken or not targetModel.Parent or targetHumanoid.Health <= 0 then
				break
			end
			local prevHealth = targetHumanoid.Health
			targetHumanoid:TakeDamage(tickDamage)
			tryHealPlayerOnEnemyKill(attackerPlayer, targetModel, prevHealth, targetHumanoid)
			if not attackerPlayer and targetPlayer and attackerChar.Parent and attackerChar:GetAttribute("IsCombatNPC") == true then
				npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + tickDamage
			end
			fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, tickDamage, "Small", "BurnTick", "Fire")
			if targetHumanoid.Health <= 0 then
				stopCharacterBurn(targetModel)
				break
			end
		end
	end)

	-- 3 秒（180F）経過で燃焼を確実に終了する
	task.delay(burnDuration, function()
		if burnTokens[targetModel] == myToken then
			stopCharacterBurn(targetModel)
		end
	end)
end

-- 属性蓄積が 100 に達した際の固有追加効果ディスパッチャ（現在は火＝燃焼のみ実装・残り4属性は今後の拡張枠）
local function triggerElementalEffect(
	element: CombatConfig.ElementType,
	attackerPlayer: Player?,
	attackerChar: Model,
	targetModel: Model,
	targetHumanoid: Humanoid
): boolean
	if element == "Fire" then
		startCharacterBurn(attackerPlayer, attackerChar, targetModel, targetHumanoid)
		return true
	end
	return false
end

-- 攻撃ヒット時の属性ダメージ蓄積（100 以上到達で固有効果を発動し、超過分を持ち越さず 0 へリセット）
local function applyElementalDamage(
	attackerPlayer: Player?,
	attackerChar: Model,
	targetModel: Model,
	targetHumanoid: Humanoid,
	hitCfg: CombatConfig.AttackHitboxConfig
): boolean
	local elemCfg = hitCfg.ELEMENT_DAMAGE
	if not elemCfg or targetHumanoid.Health <= 0 or not targetModel.Parent then
		return false
	end
	-- 燃焼中は火属性を再蓄積しない
	if elemCfg.ELEMENT == "Fire" and targetModel:GetAttribute("IsBurning") == true then
		return false
	end

	local buildup = elementBuildup[targetModel]
	if not buildup then
		buildup = {
			Fire = 0,
			Water = 0,
			Earth = 0,
			Poison = 0,
			Wind = 0,
		}
		elementBuildup[targetModel] = buildup
	end

	local addAmount = if elemCfg.MAX > elemCfg.MIN then math.random(elemCfg.MIN, elemCfg.MAX) else elemCfg.MIN
	local nextVal = (buildup[elemCfg.ELEMENT] or 0) + addAmount
	if nextVal >= CombatConfig.ELEMENT_STATUS.THRESHOLD then
		buildup[elemCfg.ELEMENT] = 0
		return triggerElementalEffect(elemCfg.ELEMENT, attackerPlayer, attackerChar, targetModel, targetHumanoid)
	end
	buildup[elemCfg.ELEMENT] = nextVal
	return false
end

local function canAttackTarget(attackerPlayer: Player?, attackerChar: Model, targetModel: Model): boolean
	if targetModel == attackerChar then
		return false
	end
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	-- 「敵」「キング」（および NPC 攻撃者）の攻撃はプレーヤーにしか当たらない
	if not attackerPlayer then
		return targetPlayer ~= nil
	end
	-- ゲート（BlueBasePortal）を通ったプレーヤーの攻撃は他のプレーヤーには当たらない
	if attackerPlayer:GetAttribute("InThreeLaneMatch") == true and targetPlayer ~= nil then
		return false
	end
	return true
end

local function applyHitToTarget(
	attackerPlayer: Player?,
	attackerChar: Model,
	targetModel: Model,
	targetHumanoid: Humanoid,
	hitCfg: CombatConfig.AttackHitboxConfig,
	hitKey: string,
	hitActiveOffset: number?,
	overrideOriginPos: Vector3?
)
	if not canAttackTarget(attackerPlayer, attackerChar, targetModel) then
		return
	end
	if targetHumanoid.Health <= 0 then
		return
	end

	local attackKind = if hitKey == "BreakShot"
		then "BreakShot"
		elseif hitKey == "Parry" then "Parry"
		elseif hitKey == "SlashSkill" then "SlashSkill"
		elseif hitKey == "Blow" then "Blow"
		elseif hitKey == "Smite" then "Smite"
		elseif hitKey == "Ichimonji" then "Ichimonji"
		elseif hitKey == "Stab" then "Stab"
		elseif hitKey == "BodySlamImpact" or hitKey == "BodySlamShockwave" then "BodySlam"
		elseif hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick" or hitKey == "Tackle" or hitKey == "DropKick" then "Kick"
		else "Slash"

	-- 1. 起き上がり無敵中（34F）はダウン特性を持つ技を含め全攻撃を無効化（回避扱い）
	if isTargetKnockdownInvincible(targetModel) then
		fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, 0, "Small", "Dodged", attackKind)
		return
	end

	-- 2. 地上ダウン維持中（30F／ボディスラム叩きつけ後）はダウン特性（ALLOW_DOWN_HIT = true）を持つ 4 技のみヒット可（それ以外は空振り素通り）
	if isTargetDowned(targetModel) and hitCfg.ALLOW_DOWN_HIT ~= true then
		return
	end

	-- ドッジ開始からの無敵時間（30F）中は剣撃・蹴りを無効化する（ブレイクショットは無敵貫通）
	if not hitCfg.PIERCE_INVINCIBILITY and isTargetInvincible(targetModel) then
		fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, 0, "Small", "Dodged", attackKind)
		return
	end

	-- スーパーアーマー（ボディスラム投げ中 0.5 倍／タックル疾走中・ドロップキック着地まで・スラッシュ判定発生前 1.0 倍）：中断・ノックバック完全無効
	local superArmorDmgMult = getSuperArmorDamageMultiplier(targetModel)
	if superArmorDmgMult ~= nil then
		local saDamage = if hitCfg.DAMAGE > 0 then math.max(1, math.floor(hitCfg.DAMAGE * superArmorDmgMult + 0.5)) else 0
		if saDamage > 0 then
			local prevHealth = targetHumanoid.Health
			targetHumanoid:TakeDamage(saDamage)
			tryHealPlayerOnEnemyKill(attackerPlayer, targetModel, prevHealth, targetHumanoid)
			local targetPlayerSa = Players:GetPlayerFromCharacter(targetModel)
			if not attackerPlayer and targetPlayerSa and attackerChar:GetAttribute("IsCombatNPC") == true then
				npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + saDamage
			end
		end
		applyCombatHitStaminaExchange(attackerPlayer, attackerChar, targetModel, CombatConfig.getMoveStaminaGain(hitKey))
		fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, saDamage, "Small", "Hit", attackKind)
		if targetHumanoid.Health > 0 then
			applyElementalDamage(attackerPlayer, attackerChar, targetModel, targetHumanoid, hitCfg)
		end
		return
	end

	local guardCfg = CombatConfig.GUARD_SETTINGS
	local moveGuard = CombatConfig.resolveMoveGuardConfig(hitKey)
	local attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
	local targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel.PrimaryPart
	local pushDir = Vector3.new(0, 0, -1)
	local hitPushDir = Vector3.new(0, 0, -1)
	local rawFlatDiff = Vector3.new(0, 0, -1)
	if targetRoot and targetRoot:IsA("BasePart") and (overrideOriginPos or (attackerRoot and attackerRoot:IsA("BasePart"))) then
		local originPos = if overrideOriginPos then overrideOriginPos else (attackerRoot :: BasePart).Position
		local diff = targetRoot.Position - originPos
		local flat = Vector3.new(diff.X, 0, diff.Z)
		rawFlatDiff = flat
		if flat.Magnitude > 1e-4 then
			pushDir = flat.Unit
		end

		local attackerLook = if not overrideOriginPos and attackerRoot and attackerRoot:IsA("BasePart")
			then Vector3.new(attackerRoot.CFrame.LookVector.X, 0, attackerRoot.CFrame.LookVector.Z)
			else flat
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
	-- 技別ガード設定（moveGuard）＋共通 JG ボーナスによるガード処理
	-- =========================================================================
	if blocked then
		local guardStartedAt = targetModel:GetAttribute("GuardStartedAt")
		local justGuardWindow = guardCfg.JUST_GUARD_WINDOW / FRAME_RATE
		local isJustGuard = (typeof(guardStartedAt) == "number")
			and (guardStartedAt > 0)
			and ((os.clock() - guardStartedAt) <= justGuardWindow)
		local defenderGuardStun = (
			moveGuard.DEFENDER_STUN
			+ (if isJustGuard then guardCfg.JUST_GUARD_DEFENDER_EXTRA_STUN else 0)
		) / FRAME_RATE
		local gbCfg = moveGuard.GUARD_BACK
		local guardPushbackDuration = gbCfg.DURATION / FRAME_RATE
		local defenderGuardPushSpeed = if guardPushbackDuration > 0 and gbCfg.DISTANCE > 0
			then (gbCfg.DISTANCE / guardPushbackDuration)
			else 0
		local defenderGuardPushDir = resolveMovePushDirection(
			gbCfg.DIRECTION_MODE,
			gbCfg.ANGLE_DEG,
			pushDir,
			hitPushDir,
			rawFlatDiff
		)
		local hitstopDuration = if isJustGuard
			then (guardCfg.JUST_GUARD_HITSTOP_FRAMES / FRAME_RATE)
			else 0
		local skillCfg = CombatConfig.SLASH_SKILL
		local baseRecoilStun = (
			moveGuard.ATTACKER_RECOIL_STUN
			+ (if isJustGuard then guardCfg.JUST_GUARD_ATTACKER_EXTRA_STUN else 0)
		) / FRAME_RATE
		local attackerRecoilStun = baseRecoilStun + hitstopDuration
		local apCfg = moveGuard.ATTACKER_PUSHBACK
		local attackerRecoilPushbackDuration = apCfg.DURATION / FRAME_RATE
		local attackerRecoilPushbackSpeed = if attackerRecoilPushbackDuration > 0 and apCfg.DISTANCE > 0
			then (apCfg.DISTANCE / attackerRecoilPushbackDuration)
			else 0
		local recoilEventName = if isJustGuard then "JustAttackRecoil" else "AttackRecoil"
		local npcRecoilKey = if isJustGuard then "JustRecoil" else "Recoil"
		local defenderHitKind = if isJustGuard then "JustBlocked" else "Blocked"
		local attackerHitKind = if isJustGuard then "JustRecoil" else "Recoil"
		local chipDamage = math.floor(hitCfg.DAMAGE * guardCfg.BLOCK_DAMAGE_MULTIPLIER + 0.5)
		if chipDamage > 0 then
			local prevHealth = targetHumanoid.Health
			targetHumanoid:TakeDamage(chipDamage)
			tryHealPlayerOnEnemyKill(attackerPlayer, targetModel, prevHealth, targetHumanoid)
			if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
				npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + chipDamage
			end
		end

		-- スラッシュ／スタブがガードされた瞬間、突進移動を即時停止させる
		if hitKey == "SlashSkill" or hitKey == "Stab" then
			if attackerPlayer then
				combatActionEvent:FireClient(attackerPlayer, "StopSkillLunge")
			elseif hitKey == "SlashSkill" then
				CombatNpcAI.onNpcSlashSkillContact(attackerChar)
			end
		end

		-- 1. ガード側へ技別のガードバックとガード硬直を適用（ジャストガード成功時は 5F のパリィ受付を付与）
		if targetPlayer then
			local targetState = combatStates[targetPlayer]
			if targetState then
				targetState.guardStunToken += 1
				local myGuardToken = targetState.guardStunToken
				targetState.isGuardStunned = true
				targetState.guardStunEndAt = os.clock() + defenderGuardStun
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
					defenderGuardPushDir,
					defenderGuardPushSpeed,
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
			applyServerKnockback(targetRoot, defenderGuardPushDir, defenderGuardPushSpeed, guardPushbackDuration, gbCfg.HEIGHT, false)
			CombatNpcAI.onGuardBlocked(targetModel, defenderGuardStun, isJustGuard)
			onAutoGuardDummyBlocked(targetModel, defenderGuardStun)
		end

		-- 2. 攻撃側を弾き、技別の弾かれ硬直を適用（NO_RECOIL の技は通常ガード時に弾かれず押し切り、JG のみ弾かれ）
		local skipAttackerRecoil = (not isJustGuard) and moveGuard.NO_RECOIL
		if skipAttackerRecoil then
			-- 通常ガード時は防御側へガードバックを与えつつ攻撃側の突進・動作を継続する
		elseif attackerPlayer then
			applyStunToPlayer(
				attackerPlayer,
				attackerChar,
				guardCfg.ATTACKER_RECOIL_REACTION,
				attackerRecoilStun,
				-pushDir,
				attackerRecoilPushbackSpeed,
				attackerRecoilPushbackDuration,
				recoilEventName,
				0,
				false
			)
			-- 対象剣撃が通常ガードされた場合のみ、弾かれ硬直をスキルキャンセルできる受付を付与（ジャストガード時は不可）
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
						attackerRecoilPushbackSpeed,
						attackerRecoilPushbackDuration,
						0,
						false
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

		fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, chipDamage, "Small", defenderHitKind, attackKind)
		fireNearbyClients(getModelWorldPosition(attackerChar), NEARBY_EFFECT_RANGE, attackerChar, targetModel, "HitEffect", attackerChar, 0, guardCfg.ATTACKER_RECOIL_REACTION, attackerHitKind, attackKind)
		return
	end

	-- =========================================================================
	-- 技別ヒット設定（moveHit）による通常ヒット / カウンター / 吹っ飛び / 浮かし / 叩きつけ / 背後よろけ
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
	local moveHit = CombatConfig.resolveMoveHitConfig(hitKey, isCounterHit)
	local wasFlinched = targetModel:GetAttribute("IsHeartbreak") == true
	local nowHit = os.clock()
	local wasNokezori = (nokezoriUntil[targetModel] ~= nil and nowHit < nokezoriUntil[targetModel])
	local wasInHitStun = (hitStunUntilByTarget[targetModel] ~= nil and nowHit < hitStunUntilByTarget[targetModel])
	local isStabComboBlowback = (hitKey == "Stab" and wasInHitStun)
	local triggerNokezoriBlowback = wasNokezori or isStabComboBlowback
	nokezoriUntil[targetModel] = nil
	local finalDamage = hitCfg.DAMAGE
	local isSlamHit = moveHit.SLAM ~= nil
	local isBlowbackHit = moveHit.BLOWBACK
	local reactionKey: CombatConfig.HitReactionKey
	if triggerNokezoriBlowback then
		-- のけぞり中のヒット、またはスタブが硬直中に連続ヒットした場合は吹っ飛び＆ダメージ70
		finalDamage = 70
		isSlamHit = false
		isBlowbackHit = true
		reactionKey = if isBackAttack then "BlowbackProne" else "Blowback"
	elseif isSlamHit then
		if moveHit.SLAM == "Prone" then
			reactionKey = "BlowbackProne"
		elseif moveHit.SLAM == "Supine" then
			reactionKey = "Blowback"
		else
			reactionKey = if isBackAttack then "BlowbackProne" else "Blowback"
		end
	elseif isBlowbackHit then
		reactionKey = if moveHit.HEAD_TOWARD_ATTACKER then "Blowback" elseif isBackAttack then "BlowbackProne" else "Blowback"
	elseif isBackAttack and attackKind == "Stab" then
		reactionKey = "Stagger"
	elseif moveHit.REACTION == "FaceCrumple" and not wasFlinched then
		reactionKey = "FaceCrumple"
	elseif moveHit.REACTION == "FaceCrumple" and wasFlinched then
		reactionKey = "Small"
	elseif isBackAttack and attackKind == "Slash" then
		reactionKey = "Stagger"
	elseif guardBroken then
		reactionKey = "Large"
	else
		reactionKey = moveHit.REACTION
	end

	-- 背後よろけ・ひるみ中追撃（Small 化）・のけぞり／連続ヒットスタブ追撃（吹っ飛び化）・ガード崩し変化時は変化先モーションの硬直／押し戻しを使用、それ以外は技側（moveHit）の値をそのまま使用
	local usedOverrideReaction = triggerNokezoriBlowback
		or (reactionKey == "Stagger")
		or (moveHit.REACTION == "FaceCrumple" and wasFlinched)
		or (guardBroken and moveHit.REACTION ~= "FaceCrumple" and not isBlowbackHit and not isSlamHit)
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	local appliedStunDuration: number
	local knockbackDuration: number
	local appliedKnockbackSpeed: number
	local appliedArcHeight: number
	local appliedPushDir: Vector3

	if usedOverrideReaction then
		appliedStunDuration = (if isCounterHit
			then reactionCfg.COUNTER_STUN_DURATION
			else reactionCfg.STUN_DURATION) / FRAME_RATE
		knockbackDuration = reactionCfg.KNOCKBACK_DURATION / FRAME_RATE
		appliedKnockbackSpeed = reactionCfg.KNOCKBACK_SPEED
		appliedArcHeight = if triggerNokezoriBlowback then CombatConfig.BLOWBACK_DEFAULTS.HEIGHT else 0
		appliedPushDir = if reactionKey == "Stagger" then pushDir else hitPushDir
	else
		appliedStunDuration = (if isCounterHit then moveHit.COUNTER_STUN else moveHit.STUN) / FRAME_RATE
		local kbCfg = moveHit.KNOCKBACK
		knockbackDuration = kbCfg.DURATION / FRAME_RATE
		appliedKnockbackSpeed = if knockbackDuration > 0 and kbCfg.DISTANCE > 0
			then (kbCfg.DISTANCE / knockbackDuration)
			else 0
		appliedArcHeight = kbCfg.HEIGHT
		appliedPushDir = resolveMovePushDirection(
			kbCfg.DIRECTION_MODE,
			kbCfg.ANGLE_DEG,
			pushDir,
			hitPushDir,
			rawFlatDiff
		)
	end

	-- 3連撃2発目（Slash2：発生12F・硬直27F）の通常ヒット時は持続後半で当たっても硬直解除を 39F 基準へ揃え、
	-- 最速3撃目（42F）に対して硬直明けガードが確実に 5F 以内（+3F ジャストガード）になるよう補正する（背後よろけ時は適用しない）
	if hitKey == "Slash2" and not isCounterHit and reactionKey ~= "Stagger" and hitActiveOffset and hitActiveOffset > 0 then
		appliedStunDuration = math.max(12 / FRAME_RATE, appliedStunDuration - hitActiveOffset)
	end

	if finalDamage > 0 then
		local prevHealth = targetHumanoid.Health
		lastHitDirection[targetModel] = appliedPushDir
		targetHumanoid:TakeDamage(finalDamage)
		tryHealPlayerOnEnemyKill(attackerPlayer, targetModel, prevHealth, targetHumanoid)
		if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
			npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + finalDamage
		end
	end
	applyCombatHitStaminaExchange(attackerPlayer, attackerChar, targetModel, CombatConfig.getMoveStaminaGain(hitKey))

	local targetAlive = targetHumanoid.Health > 0
	if targetAlive then
		hitStunUntilByTarget[targetModel] = os.clock() + appliedStunDuration
		if reactionKey == "Nokezori" then
			nokezoriUntil[targetModel] = os.clock() + appliedStunDuration
		end
	else
		hitStunUntilByTarget[targetModel] = nil
		nokezoriUntil[targetModel] = nil
	end
	-- 属性ダメージ蓄積：100 到達で燃焼（燃えパニック走り）が発動した場合は、通常ヒットバック／硬直を上書きして即パニック走りへ移行
	local elementalEffectTriggered = if targetAlive
		then applyElementalDamage(attackerPlayer, attackerChar, targetModel, targetHumanoid, hitCfg)
		else false
	if elementalEffectTriggered then
		if attackerPlayer and not targetPlayer and targetModel:GetAttribute("IsCombatNPC") == true then
			CombatNpcAI.notifyPlayerHitNpc(targetModel)
		end
		local elemHitKind = if isCounterHit then "CounterHit" else "Hit"
		fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, finalDamage, reactionKey, elemHitKind, attackKind)
		return
	end

	if targetAlive and reactionKey == "FaceCrumple" then
		-- 蹴り・パリィによるひるみ発生時：90F のハートブレイク状態を付与
		setHeartbreakState(targetModel, true, appliedStunDuration)
	else
		-- ひるみ中の追撃・ブレイクショット・死亡時はハートブレイク状態を即時解除
		setHeartbreakState(targetModel, false)
	end

	-- 地上ダウン（30F）および起き上がり無敵（34F）の制御：
	-- ・吹っ飛び／浮かし：0F〜landFrame 空中（全攻撃可）→ landFrame〜+30F 地上ダウン（IsDowned=true・ダウン特性のみ可）→ +30F〜+64F 起き上がり無敵（完全無敵）
	-- ・叩きつけ（Slam）：叩きつけ直後〜GETUP_INVINCIBLE_START を IsDowned=true、以降を起き上がり無敵
	-- ・通常ヒット・空中追撃・ダウン特性引き起こしが当たった時点で、前のダウン状態＆無敵予約は即リセットされる
	if targetAlive and isBlowbackHit and not isSlamHit then
		local kdCfg = CombatConfig.KNOCKDOWN_SETTINGS
		local downStaySec = kdCfg.DOWN_STAY_FRAMES / FRAME_RATE
		local getupDelay = knockbackDuration + downStaySec
		local invincDur = math.max(0, appliedStunDuration - getupDelay)
		setDownedState(targetModel, downStaySec, knockbackDuration)
		if invincDur > 0 then
			setKnockdownInvincibility(targetModel, invincDur, getupDelay)
		else
			setKnockdownInvincibility(targetModel, 0)
		end
	elseif targetAlive and isSlamHit and moveHit.GETUP_INVINCIBLE_START ~= nil then
		local getupDelay = moveHit.GETUP_INVINCIBLE_START / FRAME_RATE
		local invincDur = math.max(0, appliedStunDuration - getupDelay)
		setDownedState(targetModel, getupDelay, 0)
		if invincDur > 0 then
			setKnockdownInvincibility(targetModel, invincDur, getupDelay)
		else
			setKnockdownInvincibility(targetModel, 0)
		end
	else
		setDownedState(targetModel, 0)
		setKnockdownInvincibility(targetModel, 0)
	end

	-- 吹っ飛び・叩きつけ姿勢の向き合わせ：
	-- ・仰向け（Blowback）：通常は攻撃者側向き（頭が奥・足が手前）、HEAD_TOWARD_ATTACKER 指定時は反転して仰向け（頭がこちら側・足が奥側）
	-- ・うつ伏せ（BlowbackProne）：押し出し方向へ揃え、うつ伏せ姿勢で吹き飛ばす／叩きつける
	if targetAlive and targetRoot and targetRoot:IsA("BasePart") and appliedPushDir.Magnitude > 1e-4 then
		if reactionKey == "Blowback" then
			if moveHit.HEAD_TOWARD_ATTACKER then
				targetRoot.CFrame = CFrame.lookAt(targetRoot.Position, targetRoot.Position + appliedPushDir)
			else
				targetRoot.CFrame = CFrame.lookAt(targetRoot.Position, targetRoot.Position - appliedPushDir)
			end
		elseif reactionKey == "BlowbackProne" then
			targetRoot.CFrame = CFrame.lookAt(targetRoot.Position, targetRoot.Position + appliedPushDir)
		end
	end

	-- 浮かし／吹っ飛びの上昇中（0〜頂点）は「攻撃側 ↔ 浮かされた対象」ペア間の衝突を一時無効化し、攻撃側のすくい上げ跳ねを防ぐ
	if targetAlive and appliedArcHeight > 0 and knockbackDuration > 0 then
		disablePairCollisionDuringAscent(attackerChar, targetModel, knockbackDuration * 0.5)
	end

	if targetPlayer then
		if targetAlive then
			applyStunToPlayer(
				targetPlayer,
				targetModel,
				reactionKey,
				appliedStunDuration,
				appliedPushDir,
				appliedKnockbackSpeed,
				knockbackDuration,
				"HitReact",
				appliedArcHeight,
				isSlamHit
			)
			-- NPC の攻撃ヒットを NPC AI 側へ通知する（スラッシュ→80%ブレイクショット、蹴り・パリィ→ブレイクショット/3連撃追撃、剣撃→ヒット確認分岐）
			if not attackerPlayer then
				if hitKey == "SlashSkill" and reactionKey == "FaceCrumple" then
					CombatNpcAI.onNpcSlashSkillLanded(attackerChar)
				elseif (attackKind == "Kick" or attackKind == "Parry") and reactionKey == "FaceCrumple" then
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
				elseif reactionKey == "Nokezori" then
					local nokePushToken = npcJustRecoilTokens[targetModel]
					local nokeDelaySec = 10 / FRAME_RATE
					task.delay(nokeDelaySec, function()
						if npcJustRecoilTokens[targetModel] == nokePushToken and targetModel.Parent and targetHumanoid.Health > 0 and targetRoot.Parent then
							applyServerKnockback(targetRoot, appliedPushDir, appliedKnockbackSpeed, knockbackDuration, appliedArcHeight, isSlamHit)
							task.delay(knockbackDuration, function()
								if npcJustRecoilTokens[targetModel] == nokePushToken and targetModel.Parent and targetHumanoid.Health > 0 and targetRoot.Parent then
									applyServerKnockback(targetRoot, appliedPushDir, 10, 12 / FRAME_RATE, 0, false)
								end
							end)
						end
					end)
				else
					applyServerKnockback(targetRoot, appliedPushDir, appliedKnockbackSpeed, knockbackDuration, appliedArcHeight, isSlamHit)
				end
			end
			playNpcHitReaction(
				targetModel,
				targetHumanoid,
				reactionKey,
				appliedStunDuration,
				if isBlowbackHit and not isSlamHit then knockbackDuration else nil,
				isSlamHit
			)
		end
	end

	-- スラッシュ／スタブがヒットした瞬間、突進移動を即時停止させる（すり抜け防止）
	if hitKey == "SlashSkill" or hitKey == "Stab" then
		if attackerPlayer then
			combatActionEvent:FireClient(attackerPlayer, "StopSkillLunge")
		elseif hitKey == "SlashSkill" then
			CombatNpcAI.onNpcSlashSkillContact(attackerChar)
		end
	end

	-- 対象剣撃（通常3連撃・ダッシュ攻撃・ジャンプ斬り）ヒット時、ターゲットコンボ枠と独立したスキルキャンセル解禁時刻を付与
	-- ・Slash1 / Slash2：各段の SKILL_CANCEL_TIME（21F / 22F）から解禁（Slash2 通常ヒット 39F 明けに対し 42F 到達＝+3F で JG 可）
	-- ・DashThrust：ヒット後 14F から解禁 / Slash3・DashSweep・DashUppercut・JumpSlash：ヒット後 18F から解禁
	if attackerPlayer and SKILL_CANCEL_ELIGIBLE_HIT_KEYS[hitKey] then
		local attackerState = combatStates[attackerPlayer]
		if attackerState then
			local nowSec = os.clock()
			local skillCfg = CombatConfig.SLASH_SKILL
			local startDelay: number
			if hitKey == "Slash1" or hitKey == "Slash2" then
				startDelay = math.max(0, attackerState.slashSkillCancelStartAt - nowSec)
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
	fireNearbyClients(getModelWorldPosition(targetModel), NEARBY_EFFECT_RANGE, targetModel, attackerChar, "HitEffect", targetModel, finalDamage, reactionKey, hitKind, attackKind)
end

-- ヒットボックス判定用の生存キャラクター／NPC キャッシュ（GetPartBoundsInBox を使わず高速判定する）
local cachedCombatModels: { [Model]: BasePart } = {}

local function trackCombatModel(inst: Instance)
	if inst:IsA("Humanoid") then
		local model = inst.Parent
		if model and model:IsA("Model") then
			local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			if root and root:IsA("BasePart") then
				cachedCombatModels[model] = root
			else
				task.defer(function()
					if model.Parent then
						local delayedRoot = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
						if delayedRoot and delayedRoot:IsA("BasePart") then
							cachedCombatModels[model] = delayedRoot
						end
					end
				end)
			end
		end
	end
end

for _, desc in workspace:GetDescendants() do
	trackCombatModel(desc)
end
workspace.DescendantAdded:Connect(trackCombatModel)
workspace.DescendantRemoving:Connect(function(inst: Instance)
	if inst:IsA("Model") then
		cachedCombatModels[inst] = nil
	elseif inst:IsA("Humanoid") and inst.Parent and inst.Parent:IsA("Model") then
		cachedCombatModels[inst.Parent] = nil
	end
end)

-- 後ろ 30 studs を頂点とする扇形（台形コーン）座標判定（のけぞり時のみ奥行き・幅を拡張）
local function collectHitPartsWithNokezoriBonus(
	boxCF: CFrame,
	hitboxSize: Vector3,
	overlapParams: OverlapParams
): { BasePart }
	local results: { BasePart } = {}
	local excludedList = overlapParams.FilterDescendantsInstances
	local bonusCfg = CombatConfig.NOKEZORI_HURTBOX_BONUS
	local bonusEnabled = bonusCfg ~= nil and bonusCfg.ENABLED == true
	local extraSize = if bonusEnabled and bonusCfg then bonusCfg.EXTRA_SIZE else Vector3.zero
	local now = os.clock()

	local baseHalfX = hitboxSize.X * 0.5
	local baseHalfY = hitboxSize.Y * 0.5
	local baseHalfZ = hitboxSize.Z * 0.5

	for model, rootPart in cachedCombatModels do
		if not model.Parent or not rootPart.Parent then
			cachedCombatModels[model] = nil
			continue
		end

		local isExcluded = false
		for _, excluded in excludedList do
			if model == excluded or model:IsDescendantOf(excluded) then
				isExcluded = true
				break
			end
		end
		if isExcluded then
			continue
		end

		local halfX = baseHalfX
		local halfY = baseHalfY
		local halfZ = baseHalfZ
		if bonusEnabled then
			local endTime = nokezoriUntil[model]
			if endTime and now < endTime then
				halfX += extraSize.X * 0.5
				halfY += extraSize.Y * 0.5
				halfZ += extraSize.Z * 0.5
			end
		end

		local localPos = boxCF:PointToObjectSpace(rootPart.Position)
		local zMax = halfZ
		local zMin = -halfZ
		if localPos.Z <= zMax + TARGET_HURTBOX_RADIUS and localPos.Z >= zMin - TARGET_HURTBOX_RADIUS then
			local apexLocalZ = zMax + SECTOR_HITBOX_BACK_OFFSET
			local distFromApex = math.max(0, apexLocalZ - localPos.Z)
			local centerDistFromApex = halfZ + SECTOR_HITBOX_BACK_OFFSET
			-- 矩形中央(Z=0)で元の halfX / halfY と一致するよう技ごとの左右・上下角度(tan)を算出
			local tanHalfAngleX = halfX / centerDistFromApex
			local tanHalfAngleY = halfY / centerDistFromApex
			local allowedHalfX = distFromApex * tanHalfAngleX + TARGET_HURTBOX_RADIUS
			local allowedHalfY = distFromApex * tanHalfAngleY + TARGET_HURTBOX_RADIUS
			if math.abs(localPos.X) <= allowedHalfX and math.abs(localPos.Y) <= allowedHalfY then
				table.insert(results, rootPart)
			end
		end
	end

	return results
end

startActiveHitbox = function(attackerPlayer: Player, attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?, activeOffsetFrames: number?)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local isKickAttack = (hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick")
	local scale = if timeScale and timeScale > 0 then timeScale else 1
	local offsetFrames = activeOffsetFrames or 0
	local activeStart = (hitCfg.ACTIVE_START + offsetFrames) / (FRAME_RATE * scale)
	local activeEnd = (hitCfg.ACTIVE_END + offsetFrames) / (FRAME_RATE * scale)
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false
	local stabStartPos: Vector3? = nil
	local stabDirXZ: Vector3? = nil
	local stabStoppedAtWall = false
	if hitKey == "Stab" then
		local initRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if initRoot and initRoot:IsA("BasePart") then
			stabStartPos = initRoot.Position
			local lv = initRoot.CFrame.LookVector
			local flat = Vector3.new(lv.X, 0, lv.Z)
			stabDirXZ = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
		end
	end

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

		local parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		if hitKey == "Stab" and stabStartPos and stabDirXZ and not stabStoppedAtWall then
			local stabCfg = CombatConfig.STAB_SKILL
			local t1 = stabCfg.PHASE1_END_FRAME / FRAME_RATE
			local t2 = stabCfg.PHASE2_END_FRAME / FRAME_RATE
			local t3 = stabCfg.PHASE3_END_FRAME / FRAME_RATE
			local expectedDist = 0
			if elapsed > t1 and elapsed <= t2 then
				expectedDist = stabCfg.PHASE2_DISTANCE * math.clamp((elapsed - t1) / math.max(1 / 240, t2 - t1), 0, 1)
			elseif elapsed > t2 and elapsed <= t3 then
				local a = math.clamp((elapsed - t2) / math.max(1 / 240, t3 - t2), 0, 1)
				expectedDist = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE * (1 - (1 - a) ^ 4)
			elseif elapsed > t3 then
				expectedDist = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE
			end
			if expectedDist > 0 then
				local predPos = stabStartPos + stabDirXZ * expectedDist
				local predCF = CFrame.lookAt(predPos, predPos + stabDirXZ) * hitCfg.HITBOX_OFFSET
				for _, p in collectHitPartsWithNokezoriBonus(predCF, hitCfg.HITBOX_SIZE, overlapParams) do
					table.insert(parts, p)
				end
			end
		end
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			if not canAttackTarget(attackerPlayer, attackerChar, model) then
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
					local activeConn = conn
					if activeConn then
						activeConn:Disconnect()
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

		parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			local targetHum: Humanoid?
			local latest: PlayerCombatState?
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			if not canAttackTarget(attackerPlayer, attackerChar, model) then
				continue
			end

			targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				hitTargets[model] = true
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, jumpCfg.HIT_KEY)
				latest = combatStates[attackerPlayer]
				if not latest or latest.attackToken ~= attackToken then
					local activeConn = conn
					if activeConn then
						activeConn:Disconnect()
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
		if lockedTarget.Parent and not hitTargets[lockedTarget] and canAttackTarget(attackerPlayer, attackerChar, lockedTarget) then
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

		parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			if not canAttackTarget(attackerPlayer, attackerChar, model) then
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
local function startNpcActiveHitbox(attackerChar: Model, hitKey: string, attackToken: number, timeScale: number?, activeOffsetFrames: number?)
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local isKickAttack = (hitKey == "Kick" or hitKey == "MmaKick" or hitKey == "SpinKick")
	local scale = if timeScale and timeScale > 0 then timeScale else 1
	local offsetFrames = activeOffsetFrames or 0
	local activeStart = (hitCfg.ACTIVE_START + offsetFrames) / (FRAME_RATE * scale)
	local activeEnd = (hitCfg.ACTIVE_END + offsetFrames) / (FRAME_RATE * scale)
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local debugShown = false
	local stabStartPos: Vector3? = nil
	local stabDirXZ: Vector3? = nil
	local stabStoppedAtWall = false
	if hitKey == "Stab" then
		local initRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if initRoot and initRoot:IsA("BasePart") then
			stabStartPos = initRoot.Position
			local lv = initRoot.CFrame.LookVector
			local flat = Vector3.new(lv.X, 0, lv.Z)
			stabDirXZ = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
		end
	end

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

		local parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		if hitKey == "Stab" and stabStartPos and stabDirXZ and not stabStoppedAtWall then
			local stabCfg = CombatConfig.STAB_SKILL
			local t1 = stabCfg.PHASE1_END_FRAME / FRAME_RATE
			local t2 = stabCfg.PHASE2_END_FRAME / FRAME_RATE
			local t3 = stabCfg.PHASE3_END_FRAME / FRAME_RATE
			local expectedDist = 0
			if elapsed > t1 and elapsed <= t2 then
				expectedDist = stabCfg.PHASE2_DISTANCE * math.clamp((elapsed - t1) / math.max(1 / 240, t2 - t1), 0, 1)
			elseif elapsed > t2 and elapsed <= t3 then
				local a = math.clamp((elapsed - t2) / math.max(1 / 240, t3 - t2), 0, 1)
				expectedDist = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE * (1 - (1 - a) ^ 4)
			elseif elapsed > t3 then
				expectedDist = stabCfg.PHASE2_DISTANCE + stabCfg.PHASE3_DISTANCE
			end
			if expectedDist > 0 then
				local predPos = stabStartPos + stabDirXZ * expectedDist
				local predCF = CFrame.lookAt(predPos, predPos + stabDirXZ) * hitCfg.HITBOX_OFFSET
				for _, p in collectHitPartsWithNokezoriBonus(predCF, hitCfg.HITBOX_SIZE, overlapParams) do
					table.insert(parts, p)
				end
			end
		end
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
					local activeConn = conn
					if activeConn then
						activeConn:Disconnect()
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

		parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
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

		parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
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
					local activeConn = conn
					if activeConn then
						activeConn:Disconnect()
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

	fireNearbyClients(muzzlePos, NEARBY_RANGED_EFFECT_RANGE, attackerChar, nil, "NpcBulletFired", attackerChar, muzzlePos, unitDir)
end

-- タックル専用サーバー権威多段ヒットボックス（プレイヤー／NPC 共通・同一対象へ MULTI_HIT_INTERVAL 間隔で複数ヒット可能）
local function startTackleMultiHitbox(attackerPlayer: Player?, attackerChar: Model, attackToken: number)
	local tackleCfg = CombatConfig.TACKLE_SKILL
	local hitCfg = CombatConfig.getHitboxConfig(tackleCfg.HIT_KEY)
	local activeStart = hitCfg.ACTIVE_START / FRAME_RATE
	local activeEnd = CombatConfig.getTackleRunDuration()
	local multiHitInterval = tackleCfg.MULTI_HIT_INTERVAL / FRAME_RATE
	local startTime = os.clock()
	local lastHitAt: { [Model]: number } = {}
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
		local boxCF: CFrame
		local parts: { BasePart }

		if attackerPlayer then
			local state = combatStates[attackerPlayer]
			if not state or state.attackToken ~= attackToken or not state.isTackling or not attackerChar.Parent then
				if conn then
					conn:Disconnect()
				end
				return
			end
		else
			if CombatNpcAI.getAttackToken(attackerChar) ~= attackToken or not attackerChar.Parent then
				if conn then
					conn:Disconnect()
				end
				return
			end
		end

		attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
		if not attackerHum or attackerHum.Health <= 0 or not attackerRoot or not attackerRoot:IsA("BasePart") then
			if conn then
				conn:Disconnect()
			end
			return
		end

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

		parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar then
				continue
			end
			if not canAttackTarget(attackerPlayer, attackerChar, model) then
				continue
			end
			local prevAt = lastHitAt[model]
			if prevAt and (now - prevAt) < multiHitInterval then
				continue
			end
			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if targetHum and targetHum.Health > 0 then
				lastHitAt[model] = now
				applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, tackleCfg.HIT_KEY)
				if attackerPlayer then
					local latestState = combatStates[attackerPlayer]
					if not latestState or latestState.attackToken ~= attackToken then
						local activeConn = conn
						if activeConn then
							activeConn:Disconnect()
						end
						return
					end
				elseif CombatNpcAI.getAttackToken(attackerChar) ~= attackToken then
					local activeConn = conn
					if activeConn then
						activeConn:Disconnect()
					end
					return
				end
			end
		end
	end)
end

local function startNpcTackleHitbox(attackerChar: Model, attackToken: number)
	startTackleMultiHitbox(nil, attackerChar, attackToken)
end

-- ボディスラムの拘束・衝突無効化・スーパーアーマー・装備非表示を安全に解除する
local function releaseBodySlamVictimConstraint(session: ActiveBodySlamSession)
	if session.released then
		return
	end
	session.released = true
	for _, nc in ipairs(session.noCollisions) do
		if nc.Parent then
			nc:Destroy()
		end
	end
	table.clear(session.noCollisions)
	if session.victimRoot.Parent then
		session.victimRoot.Anchored = session.victimPrevAnchored
		session.victimRoot.AssemblyLinearVelocity = Vector3.zero
		session.victimRoot.AssemblyAngularVelocity = Vector3.zero
	end
	if grabbedTargetToAttacker[session.victimModel] == session.attackerChar then
		grabbedTargetToAttacker[session.victimModel] = nil
	end
	if session.victimModel.Parent then
		session.victimModel:SetAttribute("IsGrabbed", false)
	end
end

cleanupBodySlamSession = function(attackerChar: Model, aborted: boolean)
	local session = activeBodySlamSessions[attackerChar]
	local attackerPlayer = Players:GetPlayerFromCharacter(attackerChar)
	local attackerState = if attackerPlayer then combatStates[attackerPlayer] else nil

	if session then
		activeBodySlamSessions[attackerChar] = nil
		for _, conn in ipairs(session.conns) do
			conn:Disconnect()
		end
		table.clear(session.conns)
		releaseBodySlamVictimConstraint(session)
		if not session.attackerPlayer and session.attackerRoot.Parent then
			session.attackerRoot.Anchored = session.attackerPrevAnchored
			session.attackerRoot.AssemblyLinearVelocity = Vector3.zero
			session.attackerRoot.AssemblyAngularVelocity = Vector3.zero
		end

		if aborted and not session.impacted then
			if session.victimTrack and session.victimTrack.IsPlaying then
				session.victimTrack:Stop(4 / FRAME_RATE)
			end
			if session.victimPlayer then
				local vState = combatStates[session.victimPlayer]
				if vState then
					vState.isGrabbed = false
					vState.isStunned = false
					vState.stunEndAt = 0
					vState.stunToken += 1
					if session.victimModel.Parent then
						session.victimModel:SetAttribute("IsGrabbed", false)
						session.victimModel:SetAttribute("IsStunned", false)
					end
					updateMovementStats(session.victimPlayer)
				end
				combatActionEvent:FireClient(session.victimPlayer, "BodySlamReleased")
			else
				CombatNpcAI.onGrabReleased(session.victimModel, 0)
				local dummy = autoGuardDummies[session.victimModel]
				if dummy then
					dummy.stunEndTime = 0
					dummy.alignOrientation.Enabled = true
				end
			end
		end
	end

	if attackerState then
		attackerState.isBodySlamming = false
		attackerState.isGrabSuperArmor = false
		attackerState.currentAttackEndAt = 0
		if aborted then
			attackerState.canChainAt = 0
			attackerState.finishCooldownUntil = 0
		end
		if attackerChar.Parent then
			attackerChar:SetAttribute("IsBodySlamming", false)
			attackerChar:SetAttribute("IsGrabSuperArmor", false)
		end
		if attackerPlayer then
			syncPlayerWeaponVisibility(attackerPlayer)
			if aborted then
				combatActionEvent:FireClient(attackerPlayer, "BodySlamCancelled")
			end
			tryResumeHeldGuard(attackerPlayer)
		end
	elseif attackerChar.Parent then
		attackerChar:SetAttribute("IsBodySlamming", false)
		attackerChar:SetAttribute("IsGrabSuperArmor", false)
		setCharacterSwordVisible(attackerChar, true)
		setCharacterShieldVisible(attackerChar, true)
		CombatNpcAI.onNpcBodySlamFinished(attackerChar, aborted)
	end
end

-- NPC の被投げ専用ペアアニメーションをサーバー側 Animator で再生する
local function playNpcBodySlamVictimAnimation(victimModel: Model, victimHum: Humanoid): AnimationTrack?
	local animator = victimHum:FindFirstChildOfClass("Animator")
	local slamCfg = CombatConfig.BODY_SLAM_SKILL
	local anim: Animation
	local track: AnimationTrack? = nil

	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = victimHum
	end
	stopNpcHitReaction(victimModel, 0)
	local ok, loaded = pcall(function()
		anim = Instance.new("Animation")
		anim.AnimationId = slamCfg.VICTIM_ANIMATION_ID
		local t = (animator :: Animator):LoadAnimation(anim)
		anim:Destroy()
		return t
	end)
	if ok and loaded then
		loaded.Priority = Enum.AnimationPriority.Action4
		loaded.Looped = false
		loaded:Play(slamCfg.FADE_TIME / FRAME_RATE, 1, 1)
		track = loaded
	end
	return track
end

-- ボディスラム掴み成立：位置関係維持のまま正面拘束→スーパーアーマー付与→12F〜38F放物線ジャンプ→38F叩きつけ＆周囲巻き添え→64F投げ完了（プレイヤー／敵NPC共通）
local function beginBodySlamThrow(
	attackerPlayer: Player?,
	attackerChar: Model,
	victimModel: Model,
	victimHum: Humanoid,
	attackToken: number,
	bodySlamToken: number
)
	local state = if attackerPlayer then combatStates[attackerPlayer] else nil
	local slamCfg = CombatConfig.BODY_SLAM_SKILL
	local attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
	local attackerRoot = attackerChar:FindFirstChild("HumanoidRootPart")
	local victimRoot = victimModel:FindFirstChild("HumanoidRootPart") or victimModel.PrimaryPart
	local throwDuration = CombatConfig.getBodySlamThrowDuration()
	local impactDelay = CombatConfig.getBodySlamImpactDelay()
	local jumpStartDelay = CombatConfig.getBodySlamJumpStartDelay()
	local victimTotalDuration = slamCfg.VICTIM_TOTAL_DURATION / FRAME_RATE
	local victimDownDuration = CombatConfig.getBodySlamVictimDownDuration()
	local now = os.clock()

	if attackerPlayer then
		if not state or state.attackToken ~= attackToken or state.bodySlamToken ~= bodySlamToken then
			return
		end
	else
		if attackerChar:GetAttribute("IsBodySlamming") ~= true or attackerChar:GetAttribute("IsGrabSuperArmor") == true then
			return
		end
	end

	if
		not attackerHum
		or attackerHum.Health <= 0
		or not attackerRoot
		or not attackerRoot:IsA("BasePart")
		or not victimRoot
		or not victimRoot:IsA("BasePart")
		or victimHum.Health <= 0
	then
		if not attackerPlayer and attackerChar.Parent then
			attackerChar:SetAttribute("IsBodySlamming", false)
			attackerChar:SetAttribute("IsGrabSuperArmor", false)
			setCharacterSwordVisible(attackerChar, true)
			setCharacterShieldVisible(attackerChar, true)
			CombatNpcAI.onNpcBodySlamFinished(attackerChar, true)
		end
		return
	end

	-- 攻撃者の正面ベクトルを基準に、壁めり込み防止レイキャストで拘束距離・前方 4 スタッドジャンプ距離・着地高さを算出
	local attackerStartPos = attackerRoot.Position
	local fwdFlat = Vector3.new(attackerRoot.CFrame.LookVector.X, 0, attackerRoot.CFrame.LookVector.Z)
	local fwdUnit = if fwdFlat.Magnitude > 1e-4 then fwdFlat.Unit else Vector3.new(0, 0, -1)
	local frontOffset = slamCfg.GRAB_FRONT_OFFSET
	local jumpForwardDist = slamCfg.JUMP_FORWARD_DISTANCE
	local wallParams = RaycastParams.new()
	wallParams.FilterType = Enum.RaycastFilterType.Exclude
	wallParams.FilterDescendantsInstances = { attackerChar, victimModel }
	local wallRay = workspace:Raycast(attackerStartPos + Vector3.new(0, 1.0, 0), fwdUnit * (frontOffset + jumpForwardDist + 1.4), wallParams)
	if wallRay then
		local usableReach = math.max(slamCfg.GRAB_MIN_WALL_OFFSET, wallRay.Distance - 1.2)
		frontOffset = math.clamp(usableReach, slamCfg.GRAB_MIN_WALL_OFFSET, slamCfg.GRAB_FRONT_OFFSET)
		jumpForwardDist = math.clamp(usableReach - frontOffset, 0, slamCfg.JUMP_FORWARD_DISTANCE)
	end

	-- 地形高低差への追従（開始地点と着地地点の床高差を加算）
	local startFloorRay = workspace:Raycast(attackerStartPos + Vector3.new(0, 2.0, 0), Vector3.new(0, -14.0, 0), wallParams)
	local attackerEndXZ = attackerStartPos + fwdUnit * jumpForwardDist
	local endFloorRay = workspace:Raycast(Vector3.new(attackerEndXZ.X, attackerStartPos.Y + 6.0, attackerEndXZ.Z), Vector3.new(0, -20.0, 0), wallParams)
	local floorDeltaY = if startFloorRay and endFloorRay then (endFloorRay.Position.Y - startFloorRay.Position.Y) else 0
	local attackerEndPos = Vector3.new(attackerEndXZ.X, attackerStartPos.Y + floorDeltaY, attackerEndXZ.Z)

	local victimPos = Vector3.new(
		attackerStartPos.X + fwdUnit.X * frontOffset,
		attackerStartPos.Y,
		attackerStartPos.Z + fwdUnit.Z * frontOffset
	)
	local victimEndPos = Vector3.new(
		attackerEndPos.X + fwdUnit.X * frontOffset,
		attackerEndPos.Y,
		attackerEndPos.Z + fwdUnit.Z * frontOffset
	)
	local victimTargetCFrame = CFrame.lookAt(victimPos, Vector3.new(attackerStartPos.X, victimPos.Y, attackerStartPos.Z))
	local attackerArcData = {
		startPos = attackerStartPos,
		endPos = attackerEndPos,
		fwdUnit = fwdUnit,
		jumpStartDelay = jumpStartDelay,
		jumpEndDelay = impactDelay,
		peakHeight = slamCfg.JUMP_PEAK_HEIGHT,
	}
	local victimArcData = {
		startPos = victimPos,
		endPos = victimEndPos,
		fwdUnit = -fwdUnit,
		jumpStartDelay = jumpStartDelay,
		jumpEndDelay = impactDelay,
		peakHeight = slamCfg.JUMP_PEAK_HEIGHT,
	}

	-- 物理干渉防止用 NoCollisionConstraint（HRP／Torso 間）＋正面スナップ固定
	local noCollisions: { NoCollisionConstraint } = {}
	local attackerTorso = attackerChar:FindFirstChild("Torso")
	local victimTorso = victimModel:FindFirstChild("Torso")
	local pairsToDisable = {
		{ attackerRoot, victimRoot },
		{ attackerTorso, victimTorso },
		{ attackerRoot, victimTorso },
		{ attackerTorso, victimRoot },
	}
	for _, pair in ipairs(pairsToDisable) do
		local p0 = pair[1]
		local p1 = pair[2]
		if p0 and p0:IsA("BasePart") and p1 and p1:IsA("BasePart") then
			local nc = Instance.new("NoCollisionConstraint")
			nc.Name = "BodySlamNoCollision"
			nc.Part0 = p0
			nc.Part1 = p1
			nc.Parent = attackerRoot
			table.insert(noCollisions, nc)
		end
	end

	local attackerPrevAnchored = attackerRoot.Anchored
	local victimPrevAnchored = victimRoot.Anchored
	local victimPlayer = Players:GetPlayerFromCharacter(victimModel)
	local session: ActiveBodySlamSession = {
		token = bodySlamToken,
		attackerPlayer = attackerPlayer,
		attackerChar = attackerChar,
		attackerRoot = attackerRoot,
		attackerPrevAnchored = attackerPrevAnchored,
		victimModel = victimModel,
		victimPlayer = victimPlayer,
		victimRoot = victimRoot,
		victimPrevAnchored = victimPrevAnchored,
		victimTrack = nil,
		noCollisions = noCollisions,
		conns = {},
		impacted = false,
		released = false,
	}
	activeBodySlamSessions[attackerChar] = session

	victimRoot.AssemblyLinearVelocity = Vector3.zero
	victimRoot.AssemblyAngularVelocity = Vector3.zero
	victimRoot.CFrame = victimTargetCFrame
	victimRoot.Anchored = true
	if not attackerPlayer then
		attackerRoot.AssemblyLinearVelocity = Vector3.zero
		attackerRoot.AssemblyAngularVelocity = Vector3.zero
		attackerRoot.CFrame = CFrame.lookAt(attackerStartPos, attackerStartPos + fwdUnit)
		attackerRoot.Anchored = true
	end

	-- 攻撃側へボディスラム専用スーパーアーマーを付与（中断・ノックバック無効＋ダメージ半減）
	local setupOk, setupErr = pcall(function()
		if state then
			state.isGrabSuperArmor = true
			state.currentAttackEndAt = now + throwDuration
			state.canChainAt = now + throwDuration
			state.finishCooldownUntil = now + throwDuration + slamCfg.FINISH_COOLDOWN / FRAME_RATE
		else
			CombatNpcAI.onNpcBodySlamConnected(attackerChar, attackToken, throwDuration)
		end
		attackerChar:SetAttribute("IsGrabSuperArmor", true)

		-- 被掴み側を拘束状態にし、AI・アクションを完全停止
		grabbedTargetToAttacker[victimModel] = attackerChar
		victimModel:SetAttribute("IsGrabbed", true)
		setHeartbreakState(victimModel, false)

		if victimPlayer then
			local vState = combatStates[victimPlayer]
			if vState then
				vState.attackToken += 1
				vState.stunToken += 1
				vState.dodgeToken += 1
				clearAllCombatActionFlags(victimPlayer, victimModel, false)
				vState.isGuardStunned = false
				vState.guardStunEndAt = 0
				vState.isGrabbed = true
				vState.isStunned = true
				vState.stunEndAt = now + victimTotalDuration
				victimModel:SetAttribute("IsGuardStunned", false)
				victimModel:SetAttribute("IsGrabbed", true)
				victimModel:SetAttribute("IsStunned", true)
				syncPlayerWeaponVisibility(victimPlayer)
				updateMovementStats(victimPlayer)
			end
			combatActionEvent:FireClient(victimPlayer, "BodySlamGrabbed", victimTargetCFrame, victimTotalDuration, victimArcData)
		else
			npcJustRecoilTokens[victimModel] = (npcJustRecoilTokens[victimModel] or 0) + 1
			CombatNpcAI.onGrabbed(victimModel, victimTotalDuration)
			onAutoGuardDummyStunned(victimModel, victimTotalDuration)
			session.victimTrack = playNpcBodySlamVictimAnimation(victimModel, victimHum)
		end
	end)
	if not setupOk then
		warn(string.format("[CombatServer][BodySlam] Failed to start throw: %s", tostring(setupErr)))
		cleanupBodySlamSession(attackerChar, true)
		return
	end

	-- 異常終了（途中死亡・削除）時の安全クリーンアップ監視
	table.insert(session.conns, attackerHum.Died:Connect(function()
		if activeBodySlamSessions[attackerChar] == session then
			cleanupBodySlamSession(attackerChar, true)
		end
	end))
	table.insert(session.conns, victimHum.Died:Connect(function()
		if activeBodySlamSessions[attackerChar] == session and not session.impacted then
			cleanupBodySlamSession(attackerChar, true)
		end
	end))
	table.insert(session.conns, victimModel.AncestryChanged:Connect(function(_, parent)
		if not parent and activeBodySlamSessions[attackerChar] == session then
			cleanupBodySlamSession(attackerChar, true)
		end
	end))
	table.insert(session.conns, attackerChar.AncestryChanged:Connect(function(_, parent)
		if not parent and activeBodySlamSessions[attackerChar] == session then
			cleanupBodySlamSession(attackerChar, true)
		end
	end))

	-- 12F〜38F の間、被投げ側（および NPC 投げ手）を前方 4 スタッド・高さ 3 スタッドの放物線軌道で同期移動させる
	local throwStartTime = os.clock()
	local jumpSpan = math.max(1 / FRAME_RATE, impactDelay - jumpStartDelay)
	table.insert(session.conns, RunService.Heartbeat:Connect(function()
		if activeBodySlamSessions[attackerChar] ~= session or session.impacted or session.released or not victimRoot.Parent then
			return
		end
		local elapsed = os.clock() - throwStartTime
		if elapsed < jumpStartDelay then
			victimRoot.CFrame = victimTargetCFrame
			if not attackerPlayer and attackerRoot.Parent then
				attackerRoot.CFrame = CFrame.lookAt(attackerStartPos, attackerStartPos + fwdUnit)
			end
			return
		end
		local u = math.clamp((elapsed - jumpStartDelay) / jumpSpan, 0, 1)
		local arcY = 4 * slamCfg.JUMP_PEAK_HEIGHT * u * (1 - u)
		local curVictimPos = victimPos:Lerp(victimEndPos, u) + Vector3.new(0, arcY, 0)
		victimRoot.CFrame = CFrame.lookAt(curVictimPos, curVictimPos - fwdUnit)
		if not attackerPlayer and attackerRoot.Parent then
			local curAttackerPos = attackerStartPos:Lerp(attackerEndPos, u) + Vector3.new(0, arcY, 0)
			attackerRoot.CFrame = CFrame.lookAt(curAttackerPos, curAttackerPos + fwdUnit)
		end
	end))

	-- 攻撃側クライアント＆全クライアントへ投げ開始（＋放物線ジャンプ軌道データ）を通知
	if attackerPlayer then
		combatActionEvent:FireClient(attackerPlayer, "BodySlamThrowStart", victimTargetCFrame, throwDuration, attackerArcData)
		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= attackerPlayer and otherPlayer ~= victimPlayer then
				combatActionEvent:FireClient(otherPlayer, "BodySlamThrowOther", attackerPlayer)
			end
		end
	end

	-- 叩きつけインパクトフレーム（38F）：着地位置へスナップ→拘束解除→本人60ダメ＆その場ダウン（立ち上がり無敵）→周囲巻き添え30ダメ＋吹っ飛び＋衝撃波演出
	task.delay(impactDelay, function()
		if activeBodySlamSessions[attackerChar] ~= session or session.token ~= bodySlamToken then
			return
		end
		if not attackerChar.Parent or attackerHum.Health <= 0 then
			cleanupBodySlamSession(attackerChar, true)
			return
		end

		session.impacted = true
		if victimRoot.Parent then
			victimRoot.CFrame = CFrame.lookAt(victimEndPos, victimEndPos - fwdUnit)
		end
		if not attackerPlayer and attackerRoot.Parent then
			attackerRoot.CFrame = CFrame.lookAt(attackerEndPos, attackerEndPos + fwdUnit)
		end
		local slamCenter = victimEndPos
		releaseBodySlamVictimConstraint(session)

		-- 7.1 投げられた本人への大ダメージ（60）＆その場ダウン＋立ち上がり無敵（74F）
		local impactHitCfg = CombatConfig.getHitboxConfig(slamCfg.IMPACT_HIT_KEY)
		if victimModel.Parent and victimHum.Health > 0 then
			local prevVictimHealth = victimHum.Health
			lastHitDirection[victimModel] = fwdUnit
			victimHum:TakeDamage(impactHitCfg.DAMAGE)
			tryHealPlayerOnEnemyKill(attackerPlayer, victimModel, prevVictimHealth, victimHum)
			if not attackerPlayer and victimPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
				npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + impactHitCfg.DAMAGE
			end
			applyCombatHitStaminaExchange(attackerPlayer, attackerChar, victimModel, CombatConfig.getMoveStaminaGain(slamCfg.IMPACT_HIT_KEY))
			setHeartbreakState(victimModel, false)
			fireNearbyClients(getModelWorldPosition(victimModel), NEARBY_EFFECT_RANGE, victimModel, attackerChar, "HitEffect", victimModel, impactHitCfg.DAMAGE, "Blowback", "Hit", "BodySlam")

			if victimHum.Health > 0 then
				local impactMoveHit = CombatConfig.resolveMoveHitConfig(slamCfg.IMPACT_HIT_KEY)
				local impactGetupDelay = if impactMoveHit.GETUP_INVINCIBLE_START ~= nil
					then (impactMoveHit.GETUP_INVINCIBLE_START / FRAME_RATE)
					else 0
				local impactInvincDur = math.max(0, victimDownDuration - impactGetupDelay)
				if impactGetupDelay > 0 then
					setDownedState(victimModel, impactGetupDelay, 0)
				else
					setDownedState(victimModel, 0)
				end
				if impactInvincDur > 0 then
					setKnockdownInvincibility(victimModel, impactInvincDur, impactGetupDelay)
				else
					setKnockdownInvincibility(victimModel, 0)
				end
				if victimRoot.Parent then
					victimRoot.AssemblyLinearVelocity = Vector3.zero
				end
				-- BodySlamImpact の叩きつけ設定に跳ね返り（HEIGHT / DISTANCE）が設定されている場合はバウンドさせる
				local impactKb = impactMoveHit.KNOCKBACK
				if impactKb.HEIGHT > 0 or impactKb.DISTANCE > 0 then
					local bounceDur = math.max(1 / FRAME_RATE, impactKb.DURATION / FRAME_RATE)
					local bounceSpeed = impactKb.DISTANCE / bounceDur
					if victimPlayer then
						combatActionEvent:FireClient(victimPlayer, "BodySlamBounce", fwdUnit, bounceSpeed, bounceDur, impactKb.HEIGHT)
					elseif victimRoot.Parent then
						applyServerKnockback(victimRoot, fwdUnit, bounceSpeed, bounceDur, impactKb.HEIGHT, true)
					end
				end
				if victimPlayer then
					local resolvedVictimPlayer: Player = victimPlayer
					combatActionEvent:FireClient(resolvedVictimPlayer, "BodySlamReleased")
					local vState = combatStates[resolvedVictimPlayer]
					if vState then
						vState.isGrabbed = false
						vState.stunToken += 1
						local downToken = vState.stunToken
						vState.isStunned = true
						vState.isDownStun = true
						vState.canUkemi = false
						vState.stunEndAt = os.clock() + victimDownDuration
						victimModel:SetAttribute("IsGrabbed", false)
						victimModel:SetAttribute("IsStunned", true)
						updateMovementStats(resolvedVictimPlayer)
						task.delay(victimDownDuration, function()
							local latestV = combatStates[resolvedVictimPlayer]
							if latestV and latestV.stunToken == downToken then
								latestV.isStunned = false
								latestV.isDownStun = false
								latestV.canUkemi = false
								latestV.stunEndAt = 0
								if victimModel.Parent then
									victimModel:SetAttribute("IsStunned", false)
								end
								tryResumeHeldGuard(resolvedVictimPlayer)
							end
						end)
					end
				else
					if victimModel:GetAttribute("IsCombatNPC") == true then
						CombatNpcAI.notifyPlayerHitNpc(victimModel)
					end
					CombatNpcAI.onGrabReleased(victimModel, victimDownDuration)
					onAutoGuardDummyStunned(victimModel, victimDownDuration)
				end
			else
				setDownedState(victimModel, 0)
				setKnockdownInvincibility(victimModel, 0)
				if victimModel.Parent then
					victimModel:SetAttribute("IsGrabbed", false)
				end
				if victimPlayer then
					combatActionEvent:FireClient(victimPlayer, "BodySlamReleased")
					local vState = combatStates[victimPlayer]
					if vState then
						vState.isGrabbed = false
					end
				end
			end
		end

		-- 7.2 叩きつけ地点中心の周囲巻き添え攻撃（30ダメージ＋外側へ吹っ飛び）＆地面衝撃波演出
		fireNearbyClients(slamCenter, NEARBY_EFFECT_RANGE, attackerChar, victimModel, "BodySlamImpact", attackerChar, slamCenter, slamCfg.SHOCKWAVE_RADIUS)

		local shockwaveHitCfg = CombatConfig.getHitboxConfig(slamCfg.SHOCKWAVE_HIT_KEY)
		local aoeParams = OverlapParams.new()
		aoeParams.FilterType = Enum.RaycastFilterType.Exclude
		aoeParams.FilterDescendantsInstances = { attackerChar, victimModel }
		local aoeParts = workspace:GetPartBoundsInRadius(slamCenter, slamCfg.SHOCKWAVE_RADIUS, aoeParams)
		local hitAoeModels: { [Model]: boolean } = {}
		for _, part in aoeParts do
			local aoeModel = part:FindFirstAncestorOfClass("Model")
			if not aoeModel or aoeModel == attackerChar or aoeModel == victimModel or hitAoeModels[aoeModel] then
				continue
			end
			if not canAttackTarget(attackerPlayer, attackerChar, aoeModel) then
				continue
			end
			local aoeHum = aoeModel:FindFirstChildOfClass("Humanoid")
			if aoeHum and aoeHum.Health > 0 then
				hitAoeModels[aoeModel] = true
				applyHitToTarget(
					attackerPlayer,
					attackerChar,
					aoeModel,
					aoeHum,
					shockwaveHitCfg,
					slamCfg.SHOCKWAVE_HIT_KEY,
					nil,
					slamCenter
				)
			end
		end
	end)

	-- 投げ完了（64F）：スーパーアーマー＆装備非表示を解除して行動可能へ復帰
	task.delay(throwDuration, function()
		if activeBodySlamSessions[attackerChar] == session and session.token == bodySlamToken then
			cleanupBodySlamSession(attackerChar, false)
		end
	end)
end

-- ボディスラム掴み判定ループ（10F〜18F・前蹴りより短いリーチ・ガード不能＆ドッジ無敵貫通・最近接 1 体を選択・プレイヤー／敵NPC共通）
local function startBodySlamGrabHitbox(
	attackerPlayer: Player?,
	attackerChar: Model,
	attackToken: number,
	bodySlamToken: number
)
	local slamCfg = CombatConfig.BODY_SLAM_SKILL
	local hitCfg = CombatConfig.getHitboxConfig(slamCfg.GRAB_HIT_KEY)
	local activeStart = hitCfg.ACTIVE_START / FRAME_RATE
	local activeEnd = hitCfg.ACTIVE_END / FRAME_RATE
	local startTime = os.clock()
	local debugShown = false
	local overlapParams = OverlapParams.new()
	local conn: RBXScriptConnection? = nil

	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { attackerChar }

	conn = RunService.Heartbeat:Connect(function()
		if attackerPlayer then
			local state = combatStates[attackerPlayer]
			if
				not state
				or state.attackToken ~= attackToken
				or state.bodySlamToken ~= bodySlamToken
				or not state.isBodySlamming
				or state.isGrabSuperArmor
				or not attackerChar.Parent
			then
				if conn then
					conn:Disconnect()
				end
				return
			end
		else
			if
				not attackerChar.Parent
				or attackerChar:GetAttribute("IsBodySlamming") ~= true
				or attackerChar:GetAttribute("IsGrabSuperArmor") == true
				or not CombatNpcAI.isNpcBodySlamGrabActive(attackerChar, attackToken)
			then
				if conn then
					conn:Disconnect()
				end
				return
			end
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

		local parts = collectHitPartsWithNokezoriBonus(boxCF, hitCfg.HITBOX_SIZE, overlapParams)
		local checked: { [Model]: boolean } = {}
		local bestModel: Model? = nil
		local bestHum: Humanoid? = nil
		local bestDistSq = math.huge

		for _, part in parts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or checked[model] then
				continue
			end
			checked[model] = true
			-- NPC からの掴みはプレイヤーのみ、ゲート通過プレイヤーの掴みは他プレイヤーを除外する
			if not canAttackTarget(attackerPlayer, attackerChar, model) then
				continue
			end

			local targetHum = model:FindFirstChildOfClass("Humanoid")
			local targetRoot = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			if not targetHum or targetHum.Health <= 0 or not targetRoot or not targetRoot:IsA("BasePart") then
				continue
			end
			-- 起き上がり無敵中・地上ダウン中・既に掴まれている対象・投げ実行中の対象は除外（BodySlamGrab はダウン特性なし）
			if
				isTargetKnockdownInvincible(model)
				or isTargetDowned(model)
				or model:GetAttribute("IsGrabbed") == true
				or model:GetAttribute("IsBodySlamming") == true
				or grabbedTargetToAttacker[model] ~= nil
			then
				continue
			end
			local dx = targetRoot.Position.X - attackerRoot.Position.X
			local dz = targetRoot.Position.Z - attackerRoot.Position.Z
			local distSq = dx * dx + dz * dz
			if distSq < bestDistSq then
				bestDistSq = distSq
				bestModel = model
				bestHum = targetHum
			end
		end

		if bestModel and bestHum then
			if conn then
				conn:Disconnect()
			end
			beginBodySlamThrow(attackerPlayer, attackerChar, bestModel, bestHum, attackToken, bodySlamToken)
		end
	end)
end

local function startNpcBodySlamGrab(npcModel: Model, attackToken: number)
	startBodySlamGrabHitbox(nil, npcModel, attackToken, attackToken)
end

-- スマイトの壁めり込み防止＆地形高低差追従による着地予定座標算出（3レーンマップの起伏対応）
local function computeSmiteLandingPosition(attackerChar: Model, startPos: Vector3, fwdUnit: Vector3): Vector3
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
	if not table.find(filterList, attackerChar) then
		table.insert(filterList, attackerChar)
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

-- スマイト着地地点中心の円形（円柱）範囲攻撃（62F〜68F・半径 12.0 スタッド・高さ差 ±6.0 スタッド・同一対象 1 回のみヒット）
local function startSmiteImpactHitbox(attackerPlayer: Player?, attackerChar: Model, attackToken: number, impactCenter: Vector3)
	local smiteCfg = CombatConfig.SMITE_SKILL
	local hitCfg = CombatConfig.getHitboxConfig(smiteCfg.HIT_KEY)
	local activeDuration = math.max(0, (hitCfg.ACTIVE_END - hitCfg.ACTIVE_START) / FRAME_RATE)
	local impactRadius = smiteCfg.IMPACT_RADIUS
	local maxHeightDiff = smiteCfg.IMPACT_MAX_HEIGHT_DIFF
	local queryRadius = math.sqrt((impactRadius + 1.5) * (impactRadius + 1.5) + maxHeightDiff * maxHeightDiff)
	local startTime = os.clock()
	local hitTargets: { [Model]: boolean } = {}
	local aoeParams = OverlapParams.new()
	local conn: RBXScriptConnection? = nil

	aoeParams.FilterType = Enum.RaycastFilterType.Exclude
	aoeParams.FilterDescendantsInstances = { attackerChar }

	-- 周囲クライアントへ金色衝撃波リング VFX＆重打撃 SE を配信
	fireNearbyClients(impactCenter, NEARBY_EFFECT_RANGE, attackerChar, nil, "SmiteImpact", attackerChar, impactCenter, impactRadius)

	local function isTokenStillValid(): boolean
		if not attackerChar.Parent then
			return false
		end
		local attackerHum = attackerChar:FindFirstChildOfClass("Humanoid")
		if not attackerHum or attackerHum.Health <= 0 then
			return false
		end
		if attackerPlayer then
			local curState = combatStates[attackerPlayer]
			return curState ~= nil and curState.attackToken == attackToken
		end
		return CombatNpcAI.getAttackToken(attackerChar) == attackToken
	end

	local function scanImpact(elapsed: number): boolean
		if not isTokenStillValid() then
			return false
		end
		local aoeParts = workspace:GetPartBoundsInRadius(impactCenter, queryRadius, aoeParams)
		for _, part in aoeParts do
			local model = part:FindFirstAncestorOfClass("Model")
			if not model or model == attackerChar or hitTargets[model] then
				continue
			end
			if not canAttackTarget(attackerPlayer, attackerChar, model) then
				continue
			end
			local targetHum = model:FindFirstChildOfClass("Humanoid")
			local targetRoot = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			if not targetHum or targetHum.Health <= 0 or not targetRoot or not targetRoot:IsA("BasePart") then
				continue
			end
			local horizDist = Vector3.new(targetRoot.Position.X - impactCenter.X, 0, targetRoot.Position.Z - impactCenter.Z).Magnitude
			local heightDiff = math.abs(targetRoot.Position.Y - impactCenter.Y)
			if horizDist > impactRadius + 1.0 or heightDiff > maxHeightDiff then
				continue
			end
			hitTargets[model] = true
			applyHitToTarget(attackerPlayer, attackerChar, model, targetHum, hitCfg, smiteCfg.HIT_KEY, elapsed, impactCenter)
			if not isTokenStillValid() then
				return false
			end
		end
		return true
	end

	if not scanImpact(0) or activeDuration <= 0 then
		return
	end

	conn = RunService.Heartbeat:Connect(function()
		local elapsed = os.clock() - startTime
		if elapsed > activeDuration or not scanImpact(elapsed) then
			if conn then
				conn:Disconnect()
				conn = nil
			end
		end
	end)
end

local function startNpcSmiteImpact(npcModel: Model, attackToken: number, impactCenter: Vector3)
	startSmiteImpactHitbox(nil, npcModel, attackToken, impactCenter)
end

CombatNpcAI.init({
	startNpcHitbox = startNpcActiveHitbox,
	startNpcBreakShotHitbox = startNpcBreakShotHitbox,
	startNpcJumpSlashHitbox = startNpcJumpSlashHitbox,
	startNpcTackleHitbox = startNpcTackleHitbox,
	startNpcBodySlamGrab = startNpcBodySlamGrab,
	startNpcSmiteImpact = startNpcSmiteImpact,
	cleanupNpcBodySlam = cleanupBodySlamSession,
	fireNpcRangedShot = fireNpcRangedShot,
	setNpcSwordVisible = setCharacterSwordVisible,
	setNpcShieldVisible = setCharacterShieldVisible,
	consumeHeartbreak = function(targetModel: Model)
		setHeartbreakState(targetModel, false)
	end,
	holdTargetForBreakShot = extendTargetStunForBreakShot,
	broadcastNpcSlash = function(npcModel: Model, step: number)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcSlash", npcModel, step)
	end,
	broadcastNpcDashAttack = function(npcModel: Model, dirKey: string)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcDashAttack", npcModel, dirKey)
	end,
	broadcastNpcBreakShot = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcBreakShot", npcModel)
	end,
	broadcastNpcSlashSkill = function(npcModel: Model, isCancel: boolean?)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcSlashSkill", npcModel, isCancel == true)
	end,
	broadcastNpcTackle = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcTackle", npcModel)
	end,
	broadcastNpcDropKick = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcDropKick", npcModel)
	end,
	broadcastNpcBlow = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcBlow", npcModel)
	end,
	broadcastNpcSmite = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcSmite", npcModel)
	end,
	broadcastNpcIchimonji = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcIchimonji", npcModel)
	end,
	broadcastNpcStab = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcStab", npcModel)
	end,
	broadcastNpcJumpSlashStart = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcJumpSlashStart", npcModel)
	end,
	broadcastNpcJumpSlashLand = function(npcModel: Model)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcJumpSlashLand", npcModel)
	end,
	broadcastNpcDodge = function(npcModel: Model, invincibleDuration: number)
		fireNearbyClients(getModelWorldPosition(npcModel), NEARBY_EFFECT_RANGE, npcModel, nil, "NpcDodge", npcModel, invincibleDuration)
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
		fireNearbyClients(hitPos, NEARBY_RANGED_EFFECT_RANGE, attackerChar, nil, "BulletHitEffect", hitPos, hitNormal, "World", nil, 0)
		return
	end

	-- NPC 発射弾はプレイヤーのみ、ゲート通過プレイヤーの発射弾は他プレイヤーを除外する
	local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
	if not canAttackTarget(attackerPlayer, attackerChar, targetModel) then
		return
	end

	if targetHumanoid.Health <= 0 then
		return
	end

	-- 1. 立ち上がり無敵中・ドッジ無敵中は回避扱い
	if isTargetKnockdownInvincible(targetModel) or isTargetInvincible(targetModel) then
		fireNearbyClients(hitPos, NEARBY_RANGED_EFFECT_RANGE, attackerChar, targetModel, "BulletHitEffect", hitPos, hitNormal, "Dodged", targetModel, 0)
		return
	end
	-- 1.5. 地上ダウン維持中：RANGED_COMBAT.ALLOW_DOWN_HIT = true のため命中可（ダウン状態・無敵予約は解除しない）
	if isTargetDowned(targetModel) and rangedCfg.ALLOW_DOWN_HIT ~= true then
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
				local prevHealth = targetHumanoid.Health
				lastHitDirection[targetModel] = pushDir
				targetHumanoid:TakeDamage(blockedDamage)
				tryHealPlayerOnEnemyKill(attackerPlayer, targetModel, prevHealth, targetHumanoid)
				if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
					npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + blockedDamage
				end
			end
			if attackerPlayer and targetModel:GetAttribute("IsCombatNPC") == true then
				CombatNpcAI.notifyPlayerHitNpc(targetModel)
			end
			fireNearbyClients(hitPos, NEARBY_RANGED_EFFECT_RANGE, attackerChar, targetModel, "BulletHitEffect", hitPos, hitNormal, "Blocked", targetModel, blockedDamage)
			return
		end
	end

	-- 4. 通常ヒット／ヘッドショット適用（スーパーアーマー中のダメージ倍率を適用）
	local bulletSuperArmorMult = getSuperArmorDamageMultiplier(targetModel)
	if bulletSuperArmorMult ~= nil and bulletSuperArmorMult < 1 then
		finalDamage = math.max(1, math.floor(finalDamage * bulletSuperArmorMult + 0.5))
	end
	local prevHealth = targetHumanoid.Health
	lastHitDirection[targetModel] = pushDir
	targetHumanoid:TakeDamage(finalDamage)
	tryHealPlayerOnEnemyKill(attackerPlayer, targetModel, prevHealth, targetHumanoid)
	if not attackerPlayer and targetPlayer and attackerChar:GetAttribute("IsCombatNPC") == true then
		npcDamageDealtToPlayers[attackerChar] = (npcDamageDealtToPlayers[attackerChar] or 0) + finalDamage
	end
	applyCombatHitStaminaExchange(attackerPlayer, attackerChar, targetModel, CombatConfig.RANGED_COMBAT.HIT_STAMINA_GAIN)

	if targetHumanoid.Health > 0 then
		onAutoGuardDummyBulletHit(targetModel)
	end
	if attackerPlayer and targetModel:GetAttribute("IsCombatNPC") == true then
		CombatNpcAI.notifyPlayerHitNpc(targetModel)
	end

	local hitKind = if isHeadshot then "Headshot" else "Hit"
	fireNearbyClients(hitPos, NEARBY_RANGED_EFFECT_RANGE, attackerChar, targetModel, "BulletHitEffect", hitPos, hitNormal, hitKind, targetModel, finalDamage)
end

-- サーバー側の残弾自動回復（射撃モード限定：120F 未射撃 → 15F ごとに 1 発回復）＆実体弾スイープ衝突判定
RunService.Heartbeat:Connect(function(dt: number)
	local rangedCfg = CombatConfig.RANGED_COMBAT
	local maxAmmo = rangedCfg.MAX_AMMO
	local regenDelaySec = rangedCfg.AMMO_REGEN_DELAY / FRAME_RATE
	local regenIntervalSec = rangedCfg.AMMO_REGEN_INTERVAL / FRAME_RATE
	local gravity = rangedCfg.BULLET_GRAVITY
	local i = #activeServerBullets

	-- 1. 残弾自動回復（射撃モード滞在中の未射撃時間のみカウント）＆期限ベース状態フラグ自動回収（ウォッチドッグ）
	local now = os.clock()
	local watchdogGrace = 10 / FRAME_RATE
	for player, state in pairs(combatStates) do
		if not player.Parent then
			continue
		end
		local character = player.Character
		local hum = getHumanoid(player)
		local alive = (hum ~= nil and hum.Health > 0)
		local loggedIn = (player:GetAttribute("IsLoggedIn") == true)

		if loggedIn and alive and character and character.Parent then
			local recovered = false
			local hasActiveBodySlamSession = (activeBodySlamSessions[character] ~= nil)

			-- (A) 攻撃・スキル系フラグの期限超過回収
			local anyActionFlag = state.isSlashing
				or state.isJumpSlashing
				or state.isBreakShotting
				or state.isSlashSkilling
				or state.isSlashSkillSuperArmor
				or state.isDashUppercutSuperArmor
				or state.isTackling
				or state.isTacklePostWalking
				or state.isDropKicking
				or state.isDropKickSuperArmor
				or state.isBodySlamming
				or state.isGrabSuperArmor
				or state.isBlowing
				or state.isBlowSuperArmor
				or state.isSmiting
				or state.isSmiteSuperArmor
				or state.isIchimonjiing
		or state.isStabbing
				or state.isKicking
				or state.isParrying
			if anyActionFlag and hasActiveBodySlamSession and now > (state.currentAttackEndAt + watchdogGrace + 1.0) then
				cleanupBodySlamSession(character, true)
				hasActiveBodySlamSession = false
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered expired body-slam session for %s", player.Name))
			end
			if anyActionFlag and not hasActiveBodySlamSession and now > (state.currentAttackEndAt + watchdogGrace) then
				clearAllCombatActionFlags(player, character, true)
				syncPlayerWeaponVisibility(player)
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered leaked action flags for %s", player.Name))
			end

			-- (B) スタン硬直フラグの期限超過回収
			if state.isStunned and not state.isGrabbed and now > (state.stunEndAt + watchdogGrace) then
				state.isStunned = false
				state.isRecoilStunned = false
				state.stunEndAt = 0
				character:SetAttribute("IsStunned", false)
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered leaked stun flag for %s", player.Name))
			end

			-- (C) ガード硬直フラグの期限超過回収
			if state.isGuardStunned and now > (state.guardStunEndAt + watchdogGrace) then
				state.isGuardStunned = false
				state.guardStunEndAt = 0
				character:SetAttribute("IsGuardStunned", false)
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered leaked guard-stun flag for %s", player.Name))
			end

			-- (C2) 燃焼フラグの期限超過回収
			if state.isBurning and now > (state.burnEndAt + watchdogGrace) then
				stopCharacterBurn(character)
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered leaked burn flag for %s", player.Name))
			end

			-- (D) ドッジフラグの期限超過回収
			if state.isDodging and now > (state.dodgeEndAt + watchdogGrace) then
				state.isDodging = false
				state.dodgeEndAt = 0
				state.invincibleUntil = 0
				character:SetAttribute("IsDodging", false)
				character:SetAttribute("IsInvincible", false)
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered leaked dodge flag for %s", player.Name))
			end

			-- (E) 被掴みフラグの孤立状態回収（対応する拘束セッションが存在しない場合）
			if (state.isGrabbed or character:GetAttribute("IsGrabbed") == true) and grabbedTargetToAttacker[character] == nil then
				state.isGrabbed = false
				character:SetAttribute("IsGrabbed", false)
				recovered = true
				warn(string.format("[CombatServer][Watchdog] Recovered orphaned grabbed flag for %s", player.Name))
			end

			if recovered then
				tryResumeHeldGuard(player)
				updateMovementStats(player)
			else
				-- (F) 全ロックフラグが false なのに WalkSpeed が 0 のまま残留していた場合は即座に復帰
				local anyMovementLock = state.isStunned
					or state.isGuardStunned
					or state.isSlashing
					or state.isKicking
					or state.isParrying
					or state.isTackling
					or state.isTacklePostWalking
					or state.isDropKicking
					or state.isBodySlamming
					or state.isGrabbed
					or state.isBlowing
					or state.isSmiting
					or state.isIchimonjiing
		or state.isStabbing
					or state.isBurning
					or state.isDodging
				if not anyMovementLock and hum and hum.WalkSpeed <= 0.01 then
					updateMovementStats(player)
				end
			end
		end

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
		isSlashSkillSuperArmor = false,
		isDashUppercutSuperArmor = false,
		isTackling = false,
		isTacklePostWalking = false,
		isDropKicking = false,
		isDropKickSuperArmor = false,
		isBodySlamming = false,
		isGrabSuperArmor = false,
		isGrabbed = false,
		isBlowing = false,
		isBlowSuperArmor = false,
		isSmiting = false,
		isSmiteSuperArmor = false,
		isIchimonjiing = false,
		isStabbing = false,
		isBurning = false,
		burnEndAt = 0,
		burnToken = 0,
		jumpSlashLanded = false,
		jumpSlashLandedAt = 0,
		isKicking = false,
		isParrying = false,
		isDodging = false,
		isSprinting = false,
		isStunned = false,
		isDownStun = false,
		canUkemi = false,
		knockbackStartAt = 0,
		knockbackExpectedLandAt = 0,
		isRecoilStunned = false,
		isGuardStunned = false,
		comboStep = 0,
		attackToken = 0,
		pendingRangedDashToken = 0,
		pendingRangedDashUntil = 0,
		stunToken = 0,
		guardStunToken = 0,
		dodgeToken = 0,
		lastAttackStartTime = 0,
		slashWindowEndAt = 0,
		slashDodgeCancelStartAt = 0,
		slashDodgeCancelUntil = 0,
		slashSkillCancelStartAt = 0,
		slashSkillCancelUntil = 0,
		parryWindowUntil = 0,
		justGuardForceSlashUntil = 0,
		dodgeEndAt = 0,
		invincibleUntil = 0,
		dodgeCooldownUntil = 0,
		canChainAt = 0,
		kickCanChainAt = 0,
		comboResetAt = 0,
		kickComboResetAt = 0,
		finishCooldownUntil = 0,
		currentAttackEndAt = 0,
		stunEndAt = 0,
		guardStunEndAt = 0,
		slashSkillCooldownUntil = 0,
		tackleCooldownUntil = 0,
		tackleRunEndAt = 0,
		bodySlamCooldownUntil = 0,
		bodySlamToken = 0,
		blowCooldownUntil = 0,
		blowToken = 0,
		smiteCooldownUntil = 0,
		smiteToken = 0,
		ichimonjiCooldownUntil = 0,
		ichimonjiToken = 0,
		stabCooldownUntil = 0,
		stabToken = 0,
		skillCancelStartAt = 0,
		skillCancelUntil = 0,
		breakShotCancelStartAt = 0,
		breakShotCancelUntil = 0,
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
	syncTackleSkillCooldownAttributes(player, 0)
	syncBodySlamSkillCooldownAttributes(player, 0)
	syncBlowSkillCooldownAttributes(player, 0)
	syncSmiteSkillCooldownAttributes(player, 0)
	syncIchimonjiSkillCooldownAttributes(player, 0)
	rollPlayerTwoSkills(player)

	player.CharacterAdded:Connect(function(character: Model)
		rollPlayerTwoSkills(player)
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
			state.isSlashSkillSuperArmor = false
	state.isDashUppercutSuperArmor = false
			state.isTackling = false
			state.isTacklePostWalking = false
			state.isDropKicking = false
			state.isDropKickSuperArmor = false
			state.isBodySlamming = false
			state.isGrabSuperArmor = false
			state.isGrabbed = false
			state.isBlowing = false
			state.isBlowSuperArmor = false
			state.isSmiting = false
			state.isSmiteSuperArmor = false
			state.isIchimonjiing = false
	state.isStabbing = false
			state.isBurning = false
			state.burnEndAt = 0
			state.burnToken += 1
			state.jumpSlashLanded = false
			state.jumpSlashLandedAt = 0
			state.isKicking = false
			state.isParrying = false
			state.isDodging = false
			state.isSprinting = false
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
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
			state.slashSkillCancelStartAt = 0
			state.slashSkillCancelUntil = 0
			state.parryWindowUntil = 0
			state.justGuardForceSlashUntil = 0
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			state.dodgeCooldownUntil = 0
			state.canChainAt = 0
			state.kickCanChainAt = 0
			state.comboResetAt = 0
			state.kickComboResetAt = 0
			state.finishCooldownUntil = 0
			state.currentAttackEndAt = 0
			state.stunEndAt = 0
			state.guardStunEndAt = 0
			state.slashSkillCooldownUntil = 0
			state.tackleCooldownUntil = 0
			state.tackleRunEndAt = 0
			state.bodySlamCooldownUntil = 0
			state.bodySlamToken += 1
			state.blowCooldownUntil = 0
			state.blowToken += 1
			state.smiteCooldownUntil = 0
			state.smiteToken += 1
			state.ichimonjiCooldownUntil = 0
			state.ichimonjiToken += 1
			state.stabCooldownUntil = 0
			state.stabToken += 1
			state.skillCancelStartAt = 0
			state.skillCancelUntil = 0
			state.breakShotCancelStartAt = 0
			state.breakShotCancelUntil = 0
			state.ammo = CombatConfig.RANGED_COMBAT.MAX_AMMO
			state.lastShotTime = 0
			state.rangedIdleTime = 0
			state.ammoRegenAccum = 0
			state.isAmmoRegening = false
			syncPlayerAmmoAttributes(player, state)
			syncSlashSkillCooldownAttributes(player, 0)
			syncTackleSkillCooldownAttributes(player, 0)
			syncBodySlamSkillCooldownAttributes(player, 0)
			syncBlowSkillCooldownAttributes(player, 0)
			syncSmiteSkillCooldownAttributes(player, 0)
			syncIchimonjiSkillCooldownAttributes(player, 0)
			syncStabSkillCooldownAttributes(player, 0)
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
		character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", false)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsGrabbed", false)
		character:SetAttribute("IsBlowing", false)
		character:SetAttribute("IsBlowSuperArmor", false)
		character:SetAttribute("IsSmiting", false)
		character:SetAttribute("IsSmiteSuperArmor", false)
		character:SetAttribute("IsIchimonjiing", false)
		character:SetAttribute("IsBurning", false)
		character:SetAttribute("IsKicking", false)
		resetElementalBuildup(character)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsDowned", false)
		character:SetAttribute("IsKnockdownInvincible", false)
		setDownedState(character, 0)
		setKnockdownInvincibility(character, 0)
		character:SetAttribute("IsStunned", false)
		character:SetAttribute("IsGuardStunned", false)
		character:SetAttribute("IsHeartbreak", false)
		character:SetAttribute("ComboStep", 0)

		character.ChildAdded:Connect(function(child: Instance)
			if child.Name == "EquippedMedievalSword" then
				local latestState = combatStates[player]
				if latestState and (latestState.isGunShieldStance or latestState.isBodySlamming) then
					setCharacterSwordVisible(character, false)
				end
			elseif child.Name == "EquippedMedievalShield" then
				local latestState = combatStates[player]
				if latestState and latestState.isBodySlamming then
					setCharacterShieldVisible(character, false)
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
					state.isSlashSkillSuperArmor = false
	state.isDashUppercutSuperArmor = false
					state.isTackling = false
					state.isTacklePostWalking = false
					state.isDropKicking = false
					state.isDropKickSuperArmor = false
					state.isBodySlamming = false
					state.isGrabSuperArmor = false
					state.isGrabbed = false
					state.isBlowing = false
					state.isBlowSuperArmor = false
					state.isSmiting = false
					state.isSmiteSuperArmor = false
					state.isIchimonjiing = false
	state.isStabbing = false
					state.isBurning = false
					state.burnEndAt = 0
					state.burnToken += 1
					state.tackleRunEndAt = 0
					state.bodySlamToken += 1
					state.blowToken += 1
					state.smiteToken += 1
					state.ichimonjiToken += 1
					state.jumpSlashLanded = false
					state.jumpSlashLandedAt = 0
					state.isKicking = false
					state.isParrying = false
					state.isDodging = false
					state.isSprinting = false
					state.isStunned = false
					state.isDownStun = false
					state.canUkemi = false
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
					state.breakShotCancelStartAt = 0
					state.breakShotCancelUntil = 0
					state.currentAttackEndAt = 0
					syncPlayerAmmoAttributes(player, state)
				end
				character:SetAttribute("IsDodging", false)
				character:SetAttribute("IsJumpSlashing", false)
				character:SetAttribute("IsSlashSkilling", false)
				character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
				character:SetAttribute("IsTackling", false)
				character:SetAttribute("IsTacklePostWalking", false)
				character:SetAttribute("IsDropKicking", false)
				character:SetAttribute("IsDropKickSuperArmor", false)
				character:SetAttribute("IsBodySlamming", false)
				character:SetAttribute("IsGrabSuperArmor", false)
				character:SetAttribute("IsGrabbed", false)
				character:SetAttribute("IsBlowing", false)
				character:SetAttribute("IsBlowSuperArmor", false)
				character:SetAttribute("IsSmiting", false)
				character:SetAttribute("IsSmiteSuperArmor", false)
				character:SetAttribute("IsIchimonjiing", false)
				character:SetAttribute("IsBurning", false)
				character:SetAttribute("IsGunShieldStance", false)
				character:SetAttribute("IsSniperAiming", false)
				character:SetAttribute("GunShieldAimPitch", 0)
				character:SetAttribute("IsSprinting", false)
				character:SetAttribute("IsInvincible", false)
				cleanupBodySlamSession(character, true)
				local grabberChar = grabbedTargetToAttacker[character]
				if grabberChar then
					cleanupBodySlamSession(grabberChar, true)
				end
				setCharacterSwordVisible(character, true)
				setCharacterShieldVisible(character, true)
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
	local char = player.Character
	if char then
		resetElementalBuildup(char)
		stopCharacterBurn(char)
		cleanupBodySlamSession(char, true)
		local grabberChar = grabbedTargetToAttacker[char]
		if grabberChar then
			cleanupBodySlamSession(grabberChar, true)
		end
	end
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

combatActionEvent.OnServerEvent:Connect(function(player: Player, action: unknown, requestedStep: unknown, extraArg: unknown, arg4: unknown, arg5: unknown)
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
	-- 燃焼（燃えパニック走り）中はカメラで走る方向を決める以外の一切の戦闘・移動アクションを不可にする
	if state.isBurning then
		if action == "GuardEnd" then
			state.holdingGuard = false
		end
		return
	end
	if action == "GuardStart" then
		state.holdingGuard = true
		local kdMargin = CombatConfig.KNOCKDOWN_SETTINGS.UKEMI_SERVER_LATENCY_MARGIN / FRAME_RATE
		if state.isStunned and state.isDownStun and (os.clock() + kdMargin >= state.stunEndAt) then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.stunEndAt = 0
			character:SetAttribute("IsStunned", false)
			setDownedState(character, 0)
			setKnockdownInvincibility(character, 0)
		end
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
			or state.isTackling
			or state.isTacklePostWalking
			or state.isDropKicking
			or state.isBodySlamming
			or state.isGrabbed
			or state.isBlowing
			or state.isSmiting
			or state.isIchimonjiing
		or state.isStabbing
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
	elseif action == "DodgeJump" then
		-- ダッシュ（ドッジ）中にジャンプへ移行：ドッジの地上移動ロックを即時解除しつつ、残り無敵時間（最大 30F）はそのまま維持する
		if state.isDodging then
			state.isDodging = false
			state.dodgeEndAt = 0
			character:SetAttribute("IsDodging", false)
			updateMovementStats(player)
		end
		return
	end
	local now = os.clock()
	local latencyMargin = 3 / FRAME_RATE
	local kdCfg = CombatConfig.KNOCKDOWN_SETTINGS
	local kdLatencyMargin = kdCfg.UKEMI_SERVER_LATENCY_MARGIN / FRAME_RATE

	-- 着地瞬間ダッシュ受け身（UkemiDodge）：空中吹っ飛び着地ウィンドウ内で地上ダウンをスキップして即通常ドッジ（無敵 30F）へ移行
	if action == "UkemiDodge" then
		if
			not state.isStunned
			or not state.canUkemi
			or state.isGrabbed
			or state.isBurning
			or state.isDodging
			or player:GetAttribute("IsBurnout") == true
		then
			return
		end
		if now + kdLatencyMargin < state.dodgeCooldownUntil then
			return
		end
		local expectedLand = state.knockbackExpectedLandAt
		local halfAirAt = state.knockbackStartAt + math.max(0, expectedLand - state.knockbackStartAt) * 0.5
		local minLandAt = math.min(
			expectedLand - (kdCfg.UKEMI_PRE_LAND_WINDOW + kdCfg.UKEMI_SERVER_LATENCY_MARGIN) / FRAME_RATE,
			halfAirAt
		)
		local maxLandAt = expectedLand + (kdCfg.UKEMI_POST_LAND_WINDOW + kdCfg.UKEMI_SERVER_LATENCY_MARGIN) / FRAME_RATE
		if now < minLandAt or now > maxLandAt then
			return
		end

		local dodgeCfg = CombatConfig.DODGE_SETTINGS
		local dodgeDuration = CombatConfig.getDodgeDuration()
		local invincibleDuration = dodgeCfg.INVINCIBLE_DURATION / FRAME_RATE

		state.stunToken += 1
		state.attackToken += 1
		state.isStunned = false
		state.isDownStun = false
		state.canUkemi = false
		state.isRecoilStunned = false
		state.stunEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		character:SetAttribute("IsStunned", false)
		setDownedState(character, 0)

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
		setKnockdownInvincibility(character, 0)
		updateMovementStats(player)

		task.delay(dodgeDuration, function()
			local latest = combatStates[player]
			if latest and latest.dodgeToken == myDodgeToken and latest.isDodging then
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

	-- ダウン系硬直終了直前の先行予約入力許容（4F 遅延マージン）：起き上がり無敵明け最短 0F 接続を保証
	local canWakeupBuffer = state.isStunned and state.isDownStun and (now + kdLatencyMargin >= state.stunEndAt)
	local consumedWakeupForDodge = false
	if canWakeupBuffer then
		state.stunToken += 1
		state.isStunned = false
		state.isDownStun = false
		state.canUkemi = false
		state.isRecoilStunned = false
		state.stunEndAt = 0
		character:SetAttribute("IsStunned", false)
		setDownedState(character, 0)
		if action == "Dodge" then
			-- ドッジ予約時はドッジ無敵（30F）を先に付与してから起き上がり無敵を解除し、無敵隙間 0F で連続接続する
			consumedWakeupForDodge = true
		else
			setKnockdownInvincibility(character, 0)
		end
	end

	local isSkillAction = (action == "SlashSkill" or action == "TackleStart" or action == "BodySlamStart" or action == "BlowStart" or action == "SmiteStart" or action == "IchimonjiStart" or action == "StabStart")
	local canCancelRecoilWithDodge = (action == "Dodge")
		and state.isStunned
		and state.isRecoilStunned
		and state.slashDodgeCancelUntil > 0
		and now <= state.slashDodgeCancelUntil + latencyMargin
	local canCancelRecoilWithSkill = isSkillAction
		and action ~= "BodySlamStart"
		and state.isStunned
		and state.isRecoilStunned
		and state.skillCancelUntil > 0
		and now + latencyMargin >= state.skillCancelStartAt
		and now <= state.skillCancelUntil + latencyMargin

	if state.isStunned and not canCancelRecoilWithDodge and not canCancelRecoilWithSkill then
		return
	end
	-- クライアント終了時刻とサーバー側 task.delay の数フレーム誤差を吸収し、直後のスラッシュ／剣撃が無言破棄されるのを防ぐ
	if state.isTacklePostWalking and now + latencyMargin >= state.currentAttackEndAt then
		state.isTacklePostWalking = false
		character:SetAttribute("IsTacklePostWalking", false)
		updateMovementStats(player)
	end
	if state.isDropKicking and now + latencyMargin >= state.currentAttackEndAt then
		state.isDropKicking = false
		state.isDropKickSuperArmor = false
		state.isKicking = false
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsKicking", false)
		updateMovementStats(player)
	end
	local canAcceptDropKickDuringTackle = (action == "DropKick")
		and (state.isTackling or (state.isTacklePostWalking and now <= state.tackleRunEndAt + latencyMargin))
	if state.isBodySlamming or state.isGrabbed or state.isSmiting or state.isIchimonjiing then
		return
	end
	if (state.isTackling or state.isTacklePostWalking or state.isDropKicking) and not canAcceptDropKickDuringTackle then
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
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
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
		if consumedWakeupForDodge or isTargetKnockdownInvincible(character) then
			setKnockdownInvincibility(character, 0)
		end
		updateMovementStats(player)

		task.delay(dodgeDuration, function()
			local latest = combatStates[player]
			if latest and latest.dodgeToken == myDodgeToken and latest.isDodging then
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
		state.isDashUppercutSuperArmor = (dirKey == "Backward")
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
		character:SetAttribute("IsDashUppercutSuperArmor", dirKey == "Backward")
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

		-- 後方ダッシュ攻撃は攻撃判定発生（ACTIVE_START = 22F）までスーパーアーマーを付与する（ダメージ -20%）
		if dirKey == "Backward" then
			task.delay(hitCfg.ACTIVE_START / FRAME_RATE, function()
				local saState = combatStates[player]
				if saState and saState.attackToken == currentToken and saState.isDashUppercutSuperArmor then
					saState.isDashUppercutSuperArmor = false
					if character.Parent then
						character:SetAttribute("IsDashUppercutSuperArmor", false)
					end
				end
			end)
		end

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				currentState.isDashUppercutSuperArmor = false
				currentState.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					character:SetAttribute("IsDashUppercutSuperArmor", false)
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
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + parryCfg.COOLDOWN / FRAME_RATE
		local parrySpeed = if parryCfg.PLAYBACK_SPEED > 0 then parryCfg.PLAYBACK_SPEED else 1
		local parryHitCfg = CombatConfig.getHitboxConfig(parryCfg.HIT_KEY)
		state.breakShotCancelStartAt = now + parryHitCfg.ACTIVE_START / (FRAME_RATE * parrySpeed)
		state.breakShotCancelUntil = state.finishCooldownUntil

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
		state.slashSkillCancelStartAt = now + CombatConfig.getSkillCancelTime(3) / FRAME_RATE
		state.slashSkillCancelUntil = now + attackConfig.DURATION / FRAME_RATE
		state.canChainAt = now + CombatConfig.getComboCancelTime(3) / FRAME_RATE
		state.kickCanChainAt = now + CombatConfig.getKickCancelTime(3) / FRAME_RATE
		state.currentAttackEndAt = now + moveLockDuration
		state.comboResetAt = state.canChainAt
		state.kickComboResetAt = state.kickCanChainAt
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
				currentState.slashSkillCancelStartAt = 0
				currentState.slashSkillCancelUntil = 0
				currentState.comboStep = 0
				currentState.comboResetAt = 0
				currentState.kickComboResetAt = 0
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

		local comboCancelFrames = CombatConfig.getComboCancelTime(nextStep)
		local kickCancelFrames = CombatConfig.getKickCancelTime(nextStep)
		local skillCancelFrames = CombatConfig.getSkillCancelTime(nextStep)

		state.attackToken += 1
		local currentToken = state.attackToken
		state.isSprinting = false
		state.comboStep = nextStep
		state.isSlashing = true
		state.isKicking = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitConfig.ACTIVE_END / FRAME_RATE
		-- 4系統のキャンセル枠を独立管理（ターゲットコンボ／蹴り派生／スキルキャンセル／ドッジキャンセル）
		state.slashDodgeCancelStartAt = now + hitConfig.ACTIVE_START / FRAME_RATE
		state.slashDodgeCancelUntil = now + (hitConfig.ACTIVE_END + CombatConfig.DODGE_SETTINGS.SLASH_CANCEL_GRACE_FRAMES) / FRAME_RATE
		state.slashSkillCancelStartAt = now + skillCancelFrames / FRAME_RATE
		state.slashSkillCancelUntil = now + attackConfig.DURATION / FRAME_RATE
		state.canChainAt = now + comboCancelFrames / FRAME_RATE
		state.kickCanChainAt = now + kickCancelFrames / FRAME_RATE
		state.currentAttackEndAt = now + moveLockDuration
		-- ディレイ入力禁止：各系統の専用キャンセルフレーム到達時の最速派生のみ許可
		state.comboResetAt = state.canChainAt
		state.kickComboResetAt = state.kickCanChainAt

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
				currentState.slashSkillCancelStartAt = 0
				currentState.slashSkillCancelUntil = 0
				currentState.comboStep = 0
				currentState.comboResetAt = 0
				currentState.kickComboResetAt = 0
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
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + kickCfg.COOLDOWN / FRAME_RATE
		local kickHitCfg = CombatConfig.getHitboxConfig(kickCfg.HIT_KEY)
		state.breakShotCancelStartAt = now + kickHitCfg.ACTIVE_START / FRAME_RATE
		state.breakShotCancelUntil = state.finishCooldownUntil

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
		-- 1撃目のあとに右クリック押下中＋左クリックで派生する2発目フィニッシュ（2連撃で終了・独立した KICK_CANCEL_TIME で判定）
		if state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.kickCanChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.comboStep ~= 1 or now > state.kickComboResetAt + latencyMargin then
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
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + mmaCfg.COOLDOWN / FRAME_RATE
		local mmaSpeed = if mmaCfg.PLAYBACK_SPEED > 0 then mmaCfg.PLAYBACK_SPEED else 1
		local mmaHitCfg = CombatConfig.getHitboxConfig(mmaCfg.HIT_KEY)
		state.breakShotCancelStartAt = now + mmaHitCfg.ACTIVE_START / (FRAME_RATE * mmaSpeed)
		state.breakShotCancelUntil = state.finishCooldownUntil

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
		-- 剣2連撃のあとに右クリック押下中＋左クリックで派生する3発目フィニッシュ（飛び回し蹴り・3連撃で終了・独立した KICK_CANCEL_TIME で判定）
		if state.isKicking or state.isParrying or state.isDodging or state.isGuardStunned then
			return
		end
		if state.isSlashing and now + latencyMargin < state.kickCanChainAt then
			return
		end
		if now + latencyMargin < state.finishCooldownUntil then
			return
		end
		if state.comboStep ~= 2 or now > state.kickComboResetAt + latencyMargin then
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
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.lastAttackStartTime = now
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + spinCfg.COOLDOWN / FRAME_RATE
		local spinSpeed = if spinCfg.PLAYBACK_SPEED > 0 then spinCfg.PLAYBACK_SPEED else 1
		local spinHitCfg = CombatConfig.getHitboxConfig(spinCfg.HIT_KEY)
		state.breakShotCancelStartAt = now + spinHitCfg.ACTIVE_START / (FRAME_RATE * spinSpeed)
		state.breakShotCancelUntil = state.finishCooldownUntil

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

		local bulletExcludeList: { Instance } = { character }
		if player:GetAttribute("InThreeLaneMatch") == true then
			for _, otherPlayer in Players:GetPlayers() do
				if otherPlayer ~= player and otherPlayer.Character then
					table.insert(bulletExcludeList, otherPlayer.Character)
				end
			end
		end

		rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = bulletExcludeList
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
	elseif action == "RangedDashShotFire" then
		-- 射撃モード中のダッシュ攻撃（即時発射：残弾1消費・カメラ照準→銃口のパララックス補正付きマルチレイキャスト距離12studs・35ダメージ・ガード可能）
		local rdCfg = CombatConfig.RANGED_DASH_ATTACK
		local rangedCfg = CombatConfig.RANGED_COMBAT
		local hitCfg = CombatConfig.getHitboxConfig(rdCfg.HIT_KEY)
		local attackerRoot = character:FindFirstChild("HumanoidRootPart")

		if not state.isRangedMode then
			return
		end
		if state.isStunned or state.isGuardStunned or state.isSlashing or state.isKicking or state.isParrying or state.isGuarding then
			return
		end
		if not state.isDodging and now > state.dodgeEndAt + latencyMargin + 0.15 then
			return
		end
		if state.ammo < 1 then
			return
		end
		if not attackerRoot or not attackerRoot:IsA("BasePart") then
			return
		end

		state.ammo -= 1
		state.lastShotTime = now
		state.rangedIdleTime = 0
		state.ammoRegenAccum = 0
		state.isAmmoRegening = false
		syncPlayerAmmoAttributes(player, state)

		local muzzlePos: Vector3
		if typeof(requestedStep) == "Vector3" and (requestedStep - attackerRoot.Position).Magnitude <= rangedCfg.MAX_MUZZLE_ORIGIN_OFFSET then
			muzzlePos = requestedStep
		else
			muzzlePos = attackerRoot.CFrame:PointToWorldSpace(rangedCfg.FALLBACK_MUZZLE_OFFSET)
		end

		local unitAimDir: Vector3
		if typeof(arg4) == "Vector3" and arg4.Magnitude > 1e-4 then
			unitAimDir = arg4.Unit
		else
			unitAimDir = attackerRoot.CFrame.LookVector
		end

		-- カメラ位置→銃口位置のパララックス（ズレ）を通常射撃と同じレイキャストで補正
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { character }
		rayParams.IgnoreWater = true

		local range = rdCfg.RANGE
		local baseDir: Vector3
		if typeof(extraArg) == "Vector3" and (extraArg - attackerRoot.Position).Magnitude <= 30 then
			local camOrigin = extraArg
			local camToMuzzleDist = math.max(0, (muzzlePos - camOrigin):Dot(unitAimDir))
			local maxCamRayDist = camToMuzzleDist + range
			local camHit = workspace:Raycast(camOrigin, unitAimDir * maxCamRayDist, rayParams)
			local aimTarget = if camHit then camHit.Position else (camOrigin + unitAimDir * maxCamRayDist)
			local rawShotDir = aimTarget - muzzlePos
			if rawShotDir.Magnitude <= 1e-4 or rawShotDir.Unit:Dot(unitAimDir) < 0.2 then
				baseDir = unitAimDir
			else
				baseDir = rawShotDir.Unit
			end
		else
			baseDir = unitAimDir
		end

		-- 照準方向を中心にショットガン風の 3×3 マルチレイキャストで距離 12 studs 判定（見た目と誤差最小＆横ダッシュでも当てやすい）
		local baseCF = CFrame.lookAt(muzzlePos, muzzlePos + baseDir)
		local rightVec = baseCF.RightVector
		local upVec = baseCF.UpVector
		local tanX = math.tan(math.rad(10))
		local tanY = math.tan(math.rad(7))
		local spreadOffsets = {
			{ 0, 0 },
			{ -tanX * 0.5, 0 },
			{ tanX * 0.5, 0 },
			{ 0, -tanY * 0.5 },
			{ 0, tanY * 0.5 },
			{ -tanX, -tanY },
			{ tanX, -tanY },
			{ -tanX, tanY },
			{ tanX, tanY },
		}

		local hitTargets: { [Model]: boolean } = {}
		for _, off in spreadOffsets do
			local rayDir = (baseDir + rightVec * off[1] + upVec * off[2]).Unit
			local hitResult = workspace:Raycast(muzzlePos, rayDir * range, rayParams)
			if not hitResult or not hitResult.Instance then
				continue
			end
			local model = hitResult.Instance:FindFirstAncestorOfClass("Model")
			if not model or model == character or hitTargets[model] then
				continue
			end
			if not canAttackTarget(player, character, model) then
				continue
			end
			local targetHum = model:FindFirstChildOfClass("Humanoid")
			if not targetHum or targetHum.Health <= 0 then
				continue
			end
			hitTargets[model] = true
			applyHitToTarget(player, character, model, targetHum, hitCfg, rdCfg.HIT_KEY)
		end

		local rangeSq = NEARBY_RANGED_EFFECT_RANGE * NEARBY_RANGED_EFFECT_RANGE
		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				local oPos = getModelWorldPosition(otherPlayer.Character)
				if oPos and ((oPos - muzzlePos).Magnitude ^ 2 <= rangeSq) then
					combatActionEvent:FireClient(otherPlayer, "RangedDashFire", player, muzzlePos, baseDir)
				end
			end
		end
		return
	elseif action == "SlashSkill" then
		-- 格闘スキル「スラッシュ（Eキー）」：格闘モード専用・CT 900F・通常14F／キャンセル時20F 予備動作→24 スタッド高速突進斬り（40ダメージ＋ひるみ）
		-- ニュートラル発動に加え、剣撃（空振り／ヒット／通常ガード弾かれ）およびダッシュ（ドッジ）からのキャンセル発動にも対応
		local skillCfg = CombatConfig.SLASH_SKILL
		local hitCfg = CombatConfig.getHitboxConfig(skillCfg.HIT_KEY)
		local cooldownSec = skillCfg.COOLDOWN / FRAME_RATE
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local waitingHitDelay: boolean
		local isCancel: boolean
		local timing: CombatConfig.SlashSkillTiming
		local moveLockDuration: number
		local currentToken: number

		if state.isRangedMode or not isPlayerSkillEquipped(player, "SlashSkill") then
			return
		end
		if state.isKicking or state.isParrying or state.isGuardStunned or state.isBreakShotting or state.isSlashSkilling then
			return
		end
		if now + latencyMargin < state.slashSkillCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		waitingHitDelay = state.skillCancelUntil > 0 and now + latencyMargin < state.skillCancelStartAt
		canCancelAttack = (
			(state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin
		) or (
			state.isSlashing
			and not waitingHitDelay
			and state.slashSkillCancelUntil > 0
			and now + latencyMargin >= state.slashSkillCancelStartAt
			and now <= state.slashSkillCancelUntil + latencyMargin
		)

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack and not canCancelDodge then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		isCancel = (canCancelAttack or canCancelRecoilWithSkill or canCancelDodge or requestedStep == true)
		timing = CombatConfig.getSlashSkillTiming(isCancel)
		moveLockDuration = CombatConfig.getSlashSkillMoveLockDuration(isCancel)

		-- キャンセル成立時は進行中の剣撃・通常ガード弾かれ硬直・ドッジ無敵を即座にクリア
		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = true
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = true
		state.isSlashSkillSuperArmor = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + timing.activeEndFrames / FRAME_RATE
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + skillCfg.FINISH_COOLDOWN / FRAME_RATE
		state.breakShotCancelStartAt = now + timing.activeStartFrames / FRAME_RATE
		state.breakShotCancelUntil = state.finishCooldownUntil
		state.slashSkillCooldownUntil = now + cooldownSec
		syncSlashSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", true)
		character:SetAttribute("IsSlashSkillSuperArmor", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startActiveHitbox(player, character, skillCfg.HIT_KEY, currentToken, 1, timing.activeStartFrames - hitCfg.ACTIVE_START)
		CombatNpcAI.onPlayerAttackStarted(character, "SlashSkill")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "SlashSkill", player, isCancel)
			end
		end

		-- 攻撃判定発生フレーム（通常14F／キャンセル20F）到達でスラッシュのスーパーアーマーを解除
		task.delay(timing.activeStartFrames / FRAME_RATE, function()
			local saState = combatStates[player]
			if saState and saState.attackToken == currentToken and saState.isSlashSkillSuperArmor then
				saState.isSlashSkillSuperArmor = false
				if character.Parent then
					character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
				end
			end
		end)

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isSlashing = false
				currentState.isSlashSkilling = false
				currentState.isSlashSkillSuperArmor = false
				currentState.slashWindowEndAt = 0
				if character.Parent then
					character:SetAttribute("IsSlashing", false)
					character:SetAttribute("IsSlashSkilling", false)
					character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "TackleStart" then
		-- 格闘専用スキル「タックル（Rキー）」：盾を前に掲げて 50 スタッド疾走（20ダメージ＋吹っ飛び＋3倍ガードバック＋同一相手複数ヒット可）
		-- 走り切ると後隙として 60F 歩きへ移行（タックル中・後隙歩き中は WASD 不可・カメラ操作のみ有効）
		-- ニュートラル発動に加え、剣撃およびダッシュ（ドッジ）からのキャンセル発動にも対応
		local tackleCfg = CombatConfig.TACKLE_SKILL
		local runDuration = CombatConfig.getTackleRunDuration()
		local postWalkDuration = CombatConfig.getTacklePostWalkDuration()
		local cooldownSec = tackleCfg.COOLDOWN / FRAME_RATE
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local currentToken: number

		if state.isRangedMode or not isPlayerSkillEquipped(player, "Tackle") then
			return
		end
		if
			state.isKicking
			or state.isParrying
			or state.isGuardStunned
			or state.isBreakShotting
			or state.isSlashSkilling
		then
			return
		end
		if now + latencyMargin < state.tackleCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		local waitingHitDelay = state.skillCancelUntil > 0 and now + latencyMargin < state.skillCancelStartAt
		canCancelAttack = (
			(state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin
		) or (
			state.isSlashing
			and not waitingHitDelay
			and state.slashSkillCancelUntil > 0
			and now + latencyMargin >= state.slashSkillCancelStartAt
			and now <= state.slashSkillCancelUntil + latencyMargin
		)

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack and not canCancelDodge then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
	state.isDashUppercutSuperArmor = false
		state.isTackling = true
		state.isTacklePostWalking = false
		state.isDropKicking = false
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + runDuration + postWalkDuration
		state.currentAttackEndAt = now + runDuration + postWalkDuration
		state.tackleRunEndAt = now + runDuration
		state.finishCooldownUntil = now + runDuration + postWalkDuration + tackleCfg.FINISH_COOLDOWN / FRAME_RATE
		state.tackleCooldownUntil = now + cooldownSec
		syncTackleSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", true)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		updateMovementStats(player)

		startTackleMultiHitbox(player, character, currentToken)
		CombatNpcAI.onPlayerAttackStarted(character, "Tackle")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "TackleStart", player)
			end
		end

		task.delay(runDuration, function()
			local midState = combatStates[player]
			if not midState or midState.attackToken ~= currentToken or not midState.isTackling then
				return
			end
			midState.isTackling = false
			midState.isTacklePostWalking = true
			if character.Parent then
				character:SetAttribute("IsTackling", false)
				character:SetAttribute("IsTacklePostWalking", true)
			end
		end)
		task.delay(runDuration + postWalkDuration, function()
			local endState = combatStates[player]
			if endState and endState.attackToken == currentToken and (endState.isTackling or endState.isTacklePostWalking) then
				endState.isTackling = false
				endState.isTacklePostWalking = false
				endState.tackleRunEndAt = 0
				if character.Parent then
					character:SetAttribute("IsTackling", false)
					character:SetAttribute("IsTacklePostWalking", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "DropKick" then
		-- タックル走行中に左クリックで派生するドロップキック（50ダメージ＋吹っ飛び＋3倍ガードバック＋着地28Fまでスーパーアーマー）
		local dropCfg = CombatConfig.DROP_KICK
		local moveLockDuration = CombatConfig.getDropKickMoveLockDuration()
		local superArmorDuration = CombatConfig.getDropKickSuperArmorDuration()
		local currentToken: number

		if not canAcceptDropKickDuringTackle or state.isRangedMode then
			return
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.isGuarding = false
		state.isSprinting = false
		state.isTackling = false
		state.isTacklePostWalking = false
		state.isDropKicking = true
		state.isDropKickSuperArmor = true
		state.isKicking = true
		state.tackleRunEndAt = 0
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.canChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + dropCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", true)
		character:SetAttribute("IsDropKickSuperArmor", true)
		character:SetAttribute("IsKicking", true)
		updateMovementStats(player)

		startActiveHitbox(player, character, dropCfg.HIT_KEY, currentToken, 1)
		CombatNpcAI.onPlayerAttackStarted(character, "DropKick")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "DropKick", player)
			end
		end

		-- 着地フレーム（28F）到達でスーパーアーマーのみ先に解除する（28F〜42F の起き上がりは通常被弾）
		task.delay(superArmorDuration, function()
			local saState = combatStates[player]
			if saState and saState.attackToken == currentToken and saState.isDropKickSuperArmor then
				saState.isDropKickSuperArmor = false
				if character.Parent then
					character:SetAttribute("IsDropKickSuperArmor", false)
				end
			end
		end)

		task.delay(moveLockDuration, function()
			local currentState = combatStates[player]
			if currentState and currentState.attackToken == currentToken then
				currentState.isDropKicking = false
				currentState.isDropKickSuperArmor = false
				currentState.isKicking = false
				if character.Parent then
					character:SetAttribute("IsDropKicking", false)
					character:SetAttribute("IsDropKickSuperArmor", false)
					character:SetAttribute("IsKicking", false)
				end
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "BodySlamStart" then
		-- 格闘投げ技スキル「ボディスラム（Gキー）」：剣＋盾非表示→前蹴りより短いリーチでガード不能・ドッジ無敵貫通の掴み判定
		-- ニュートラル発動に加え、剣撃およびダッシュ（ドッジ）からのキャンセル発動にも対応
		local slamCfg = CombatConfig.BODY_SLAM_SKILL
		local grabDuration = CombatConfig.getBodySlamGrabDuration()
		local cooldownSec = slamCfg.COOLDOWN / FRAME_RATE
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local currentToken: number
		local myBodySlamToken: number

		if state.isRangedMode or not isPlayerSkillEquipped(player, "BodySlam") then
			return
		end
		if
			state.isKicking
			or state.isParrying
			or state.isGuardStunned
			or state.isBreakShotting
			or state.isSlashSkilling
		then
			return
		end
		if now + latencyMargin < state.bodySlamCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		-- スラムは剣撃キャンセル（および弾かれキャンセル）不可（ニュートラル／ドッジキャンセルのみ可）
		canCancelAttack = false

		if (state.isSlashing or state.isJumpSlashing) and not canCancelDodge then
			return
		end
		if not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.bodySlamToken += 1
		myBodySlamToken = state.bodySlamToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
	state.isDashUppercutSuperArmor = false
		state.isTackling = false
		state.isTacklePostWalking = false
		state.isDropKicking = false
		state.isDropKickSuperArmor = false
		state.isBodySlamming = true
		state.isGrabSuperArmor = false
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + grabDuration
		state.currentAttackEndAt = now + grabDuration
		state.finishCooldownUntil = now + grabDuration + slamCfg.FINISH_COOLDOWN / FRAME_RATE
		state.bodySlamCooldownUntil = now + cooldownSec
		syncBodySlamSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", true)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(player)
		updateMovementStats(player)

		startBodySlamGrabHitbox(player, character, currentToken, myBodySlamToken)
		CombatNpcAI.onPlayerAttackStarted(character, "BodySlam")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "BodySlamGrabStart", player)
			end
		end

		-- 空振り時の終了クリーンアップ（掴み成立時は isGrabSuperArmor = true になっており throwDuration 側で解除される）
		task.delay(grabDuration, function()
			local endState = combatStates[player]
			if
				endState
				and endState.attackToken == currentToken
				and endState.bodySlamToken == myBodySlamToken
				and endState.isBodySlamming
				and not endState.isGrabSuperArmor
			then
				endState.isBodySlamming = false
				if character.Parent then
					character:SetAttribute("IsBodySlamming", false)
				end
				syncPlayerWeaponVisibility(player)
				tryResumeHeldGuard(player)
			end
		end)
	elseif action == "BlowStart" then
		-- 格闘スキル「ブロウ」：格闘モード専用・CT 900F・発動中シールド非表示・16F発生・0F〜32Fスーパーアーマー（被ダメ40%）・50ダメージ・36スタッド大吹っ飛び／ガード時8スタッドガードバック
		local blowCfg = CombatConfig.BLOW_SKILL
		local hitCfg = CombatConfig.getHitboxConfig(blowCfg.HIT_KEY)
		local moveLockDuration = CombatConfig.getBlowMoveLockDuration()
		local cooldownSec = blowCfg.COOLDOWN / FRAME_RATE
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local waitingHitDelay: boolean
		local currentToken: number
		local myBlowToken: number

		if state.isRangedMode or not isPlayerSkillEquipped(player, "Blow") then
			return
		end
		if
			state.isKicking
			or state.isParrying
			or state.isGuardStunned
			or state.isBreakShotting
			or state.isSlashSkilling
			or state.isTackling
			or state.isTacklePostWalking
			or state.isDropKicking
			or state.isBodySlamming
			or state.isGrabbed
			or state.isBlowing
			or state.isSmiting
			or state.isIchimonjiing
		or state.isStabbing
		then
			return
		end
		if now + latencyMargin < state.blowCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		waitingHitDelay = state.skillCancelUntil > 0 and now + latencyMargin < state.skillCancelStartAt
		canCancelAttack = (
			(state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin
		) or (
			state.isSlashing
			and not waitingHitDelay
			and state.slashSkillCancelUntil > 0
			and now + latencyMargin >= state.slashSkillCancelStartAt
			and now <= state.slashSkillCancelUntil + latencyMargin
		)

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack and not canCancelDodge then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.blowToken += 1
		myBlowToken = state.blowToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
		state.isDashUppercutSuperArmor = false
		state.isTackling = false
		state.isTacklePostWalking = false
		state.isDropKicking = false
		state.isDropKickSuperArmor = false
		state.isBodySlamming = false
		state.isGrabSuperArmor = false
		state.isBlowing = true
		state.isBlowSuperArmor = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + blowCfg.FINISH_COOLDOWN / FRAME_RATE
		state.blowCooldownUntil = now + cooldownSec
		syncBlowSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
		character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", false)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsBlowing", true)
		character:SetAttribute("IsBlowSuperArmor", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(player)
		updateMovementStats(player)

		startActiveHitbox(player, character, blowCfg.HIT_KEY, currentToken, 1)
		CombatNpcAI.onPlayerAttackStarted(character, "Blow")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "BlowStart", player)
			end
		end

		-- 攻撃判定終了（32F = SUPER_ARMOR_END_FRAME）到達でブロウのスーパーアーマーを解除する
		task.delay(blowCfg.SUPER_ARMOR_END_FRAME / FRAME_RATE, function()
			local saState = combatStates[player]
			if saState and saState.attackToken == currentToken and saState.blowToken == myBlowToken and saState.isBlowSuperArmor then
				saState.isBlowSuperArmor = false
				if character.Parent then
					character:SetAttribute("IsBlowSuperArmor", false)
				end
			end
		end)

		-- モーション終了（54F）でフラグ解除・シールド再表示・移動復帰
		task.delay(moveLockDuration, function()
			local endState = combatStates[player]
			if endState and endState.attackToken == currentToken and endState.blowToken == myBlowToken and endState.isBlowing then
				endState.isBlowing = false
				endState.isBlowSuperArmor = false
				if character.Parent then
					character:SetAttribute("IsBlowing", false)
					character:SetAttribute("IsBlowSuperArmor", false)
				end
				syncPlayerWeaponVisibility(player)
				tryResumeHeldGuard(player)
				updateMovementStats(player)
			end
		end)
	elseif action == "SmiteStart" then
		-- 格闘スキル「スマイト」：格闘モード専用・CT 900F・22F離陸→50F頂点10.1スタッド→62F前方10スタッド着地＆半径10スタッド衝撃波（60ダメ）・22F〜62Fスーパーアーマー（被ダメ50%）
		local smiteCfg = CombatConfig.SMITE_SKILL
		local moveLockDuration = CombatConfig.getSmiteMoveLockDuration()
		local cooldownSec = smiteCfg.COOLDOWN / FRAME_RATE
		local attackerRoot = character:FindFirstChild("HumanoidRootPart")
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local waitingHitDelay: boolean
		local currentToken: number
		local mySmiteToken: number
		local fwdUnit: Vector3
		local expectedEndPos: Vector3

		if state.isRangedMode or not isPlayerSkillEquipped(player, "Smite") then
			return
		end
		if not attackerRoot or not attackerRoot:IsA("BasePart") then
			return
		end
		if
			state.isKicking
			or state.isParrying
			or state.isGuardStunned
			or state.isBreakShotting
			or state.isSlashSkilling
			or state.isTackling
			or state.isTacklePostWalking
			or state.isDropKicking
			or state.isBodySlamming
			or state.isGrabbed
			or state.isBlowing
			or state.isSmiting
			or state.isIchimonjiing
		or state.isStabbing
		then
			return
		end
		if now + latencyMargin < state.smiteCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		waitingHitDelay = state.skillCancelUntil > 0 and now + latencyMargin < state.skillCancelStartAt
		canCancelAttack = (
			(state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin
		) or (
			state.isSlashing
			and not waitingHitDelay
			and state.slashSkillCancelUntil > 0
			and now + latencyMargin >= state.slashSkillCancelStartAt
			and now <= state.slashSkillCancelUntil + latencyMargin
		)

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack and not canCancelDodge then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		if typeof(requestedStep) == "Vector3" then
			local flatDir = Vector3.new(requestedStep.X, 0, requestedStep.Z)
			if flatDir.Magnitude > 1e-4 then
				fwdUnit = flatDir.Unit
			else
				local rootFlat = Vector3.new(attackerRoot.CFrame.LookVector.X, 0, attackerRoot.CFrame.LookVector.Z)
				fwdUnit = if rootFlat.Magnitude > 1e-4 then rootFlat.Unit else Vector3.new(0, 0, -1)
			end
		else
			local rootFlat = Vector3.new(attackerRoot.CFrame.LookVector.X, 0, attackerRoot.CFrame.LookVector.Z)
			fwdUnit = if rootFlat.Magnitude > 1e-4 then rootFlat.Unit else Vector3.new(0, 0, -1)
		end
		expectedEndPos = computeSmiteLandingPosition(character, attackerRoot.Position, fwdUnit)

		state.attackToken += 1
		currentToken = state.attackToken
		state.smiteToken += 1
		mySmiteToken = state.smiteToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
		state.isDashUppercutSuperArmor = false
		state.isTackling = false
		state.isTacklePostWalking = false
		state.isDropKicking = false
		state.isDropKickSuperArmor = false
		state.isBodySlamming = false
		state.isGrabSuperArmor = false
		state.isBlowing = false
		state.isBlowSuperArmor = false
		state.isSmiting = true
		state.isSmiteSuperArmor = false -- 0F〜22F 地上溜めはスーパーアーマーなし
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + smiteCfg.FINISH_COOLDOWN / FRAME_RATE
		state.smiteCooldownUntil = now + cooldownSec
		syncSmiteSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
		character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", false)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsBlowing", false)
		character:SetAttribute("IsBlowSuperArmor", false)
		character:SetAttribute("IsSmiting", true)
		character:SetAttribute("IsSmiteSuperArmor", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(player)
		updateMovementStats(player)

		CombatNpcAI.onPlayerAttackStarted(character, "Smite")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "SmiteStart", player)
			end
		end

		-- 離陸開始（22F = SUPER_ARMOR_START_FRAME）でスーパーアーマー付与（被ダメ 50%）
		task.delay(smiteCfg.SUPER_ARMOR_START_FRAME / FRAME_RATE, function()
			local saState = combatStates[player]
			if saState and saState.attackToken == currentToken and saState.smiteToken == mySmiteToken and saState.isSmiting then
				saState.isSmiteSuperArmor = true
				if character.Parent then
					character:SetAttribute("IsSmiteSuperArmor", true)
				end
			end
		end)

		-- 地面着地（62F = IMPACT_FRAME）でスーパーアーマー解除＆着地地点中心の半径 10.0 スタッド衝撃波攻撃を発動
		task.delay(smiteCfg.IMPACT_FRAME / FRAME_RATE, function()
			local impState = combatStates[player]
			if impState and impState.attackToken == currentToken and impState.smiteToken == mySmiteToken and impState.isSmiting then
				impState.isSmiteSuperArmor = false
				if character.Parent then
					character:SetAttribute("IsSmiteSuperArmor", false)
				end
				local impactCenter = expectedEndPos
				local curRoot = character:FindFirstChild("HumanoidRootPart")
				if curRoot and curRoot:IsA("BasePart") then
					local horizErr = Vector3.new(curRoot.Position.X - expectedEndPos.X, 0, curRoot.Position.Z - expectedEndPos.Z).Magnitude
					if horizErr <= 4.5 then
						impactCenter = Vector3.new(curRoot.Position.X, expectedEndPos.Y, curRoot.Position.Z)
					end
				end
				startSmiteImpactHitbox(player, character, currentToken, impactCenter)
			end
		end)

		-- モーション終了（86F）でフラグ解除・移動復帰
		task.delay(moveLockDuration, function()
			local endState = combatStates[player]
			if endState and endState.attackToken == currentToken and endState.smiteToken == mySmiteToken and endState.isSmiting then
				endState.isSmiting = false
				endState.isSmiteSuperArmor = false
				if character.Parent then
					character:SetAttribute("IsSmiting", false)
					character:SetAttribute("IsSmiteSuperArmor", false)
				end
				syncPlayerWeaponVisibility(player)
				tryResumeHeldGuard(player)
				updateMovementStats(player)
			end
		end)
	elseif action == "IchimonjiStart" then
		-- 格闘スキル「一文字斬り」：格闘モード専用・CT 900F・25F発生・15F〜26Fで4スタッド前進・15F〜36F剣炎エフェクト・50ダメージ・大やられ35F・ガードバック6スタッド・スーパーアーマーなし
		local ichiCfg = CombatConfig.ICHIMONJI_SKILL
		local moveLockDuration = CombatConfig.getIchimonjiMoveLockDuration()
		local cooldownSec = ichiCfg.COOLDOWN / FRAME_RATE
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local waitingHitDelay: boolean
		local currentToken: number
		local myIchimonjiToken: number

		if state.isRangedMode or not isPlayerSkillEquipped(player, "Ichimonji") then
			return
		end
		if
			state.isKicking
			or state.isParrying
			or state.isGuardStunned
			or state.isBreakShotting
			or state.isSlashSkilling
			or state.isTackling
			or state.isTacklePostWalking
			or state.isDropKicking
			or state.isBodySlamming
			or state.isGrabbed
			or state.isBlowing
			or state.isSmiting
			or state.isIchimonjiing
		or state.isStabbing
		then
			return
		end
		if now + latencyMargin < state.ichimonjiCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		waitingHitDelay = state.skillCancelUntil > 0 and now + latencyMargin < state.skillCancelStartAt
		canCancelAttack = (
			(state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin
		) or (
			state.isSlashing
			and not waitingHitDelay
			and state.slashSkillCancelUntil > 0
			and now + latencyMargin >= state.slashSkillCancelStartAt
			and now <= state.slashSkillCancelUntil + latencyMargin
		)

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack and not canCancelDodge then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.ichimonjiToken += 1
		myIchimonjiToken = state.ichimonjiToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
		state.isDashUppercutSuperArmor = false
		state.isTackling = false
		state.isTacklePostWalking = false
		state.isDropKicking = false
		state.isDropKickSuperArmor = false
		state.isBodySlamming = false
		state.isGrabSuperArmor = false
		state.isBlowing = false
		state.isBlowSuperArmor = false
		state.isSmiting = false
		state.isSmiteSuperArmor = false
		state.isIchimonjiing = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + ichiCfg.FINISH_COOLDOWN / FRAME_RATE
		state.ichimonjiCooldownUntil = now + cooldownSec
		syncIchimonjiSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
		character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", false)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsBlowing", false)
		character:SetAttribute("IsBlowSuperArmor", false)
		character:SetAttribute("IsSmiting", false)
		character:SetAttribute("IsSmiteSuperArmor", false)
		character:SetAttribute("IsIchimonjiing", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(player)
		updateMovementStats(player)

		startActiveHitbox(player, character, ichiCfg.HIT_KEY, currentToken, 1)
		CombatNpcAI.onPlayerAttackStarted(character, "Ichimonji")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "IchimonjiStart", player)
			end
		end

		-- モーション終了（45F）でフラグ解除・移動復帰
		task.delay(moveLockDuration, function()
			local endState = combatStates[player]
			if endState and endState.attackToken == currentToken and endState.ichimonjiToken == myIchimonjiToken and endState.isIchimonjiing then
				endState.isIchimonjiing = false
				if character.Parent then
					character:SetAttribute("IsIchimonjiing", false)
				end
				syncPlayerWeaponVisibility(player)
				tryResumeHeldGuard(player)
				updateMovementStats(player)
			end
		end)
	elseif action == "StabStart" then
		-- 格闘スキル「スタブ」：格闘モード専用・CT 900F・0〜6Fその場→6〜10Fで4スタッド→10〜12Fでさらに16スタッド前進・ヒット時のけぞり＆20Fで10スタッド後退・ガード可能
		local stabCfg = CombatConfig.STAB_SKILL
		local moveLockDuration = CombatConfig.getStabMoveLockDuration()
		local cooldownSec = stabCfg.COOLDOWN / FRAME_RATE
		local canCancelDodge: boolean
		local canCancelAttack: boolean
		local waitingHitDelay: boolean
		local currentToken: number
		local myStabToken: number

		if state.isRangedMode or not isPlayerSkillEquipped(player, "Stab") then
			return
		end
		if
			state.isKicking
			or state.isParrying
			or state.isGuardStunned
			or state.isBreakShotting
			or state.isSlashSkilling
			or state.isTackling
			or state.isTacklePostWalking
			or state.isDropKicking
			or state.isBodySlamming
			or state.isGrabbed
			or state.isBlowing
			or state.isSmiting
			or state.isIchimonjiing
			or state.isStabbing
		then
			return
		end
		if now + latencyMargin < state.stabCooldownUntil then
			return
		end

		canCancelDodge = state.isDodging
		waitingHitDelay = state.skillCancelUntil > 0 and now + latencyMargin < state.skillCancelStartAt
		canCancelAttack = (
			(state.isSlashing or state.isJumpSlashing)
			and state.skillCancelUntil > 0
			and now + latencyMargin >= state.skillCancelStartAt
			and now <= state.skillCancelUntil + latencyMargin
		) or (
			state.isSlashing
			and not waitingHitDelay
			and state.slashSkillCancelUntil > 0
			and now + latencyMargin >= state.slashSkillCancelStartAt
			and now <= state.slashSkillCancelUntil + latencyMargin
		)

		if (state.isSlashing or state.isJumpSlashing) and not canCancelAttack and not canCancelDodge then
			return
		end
		if not canCancelAttack and not canCancelRecoilWithSkill and not canCancelDodge and now + latencyMargin < state.finishCooldownUntil then
			return
		end

		if canCancelAttack or canCancelRecoilWithSkill then
			state.stunToken += 1
			state.isStunned = false
			state.isDownStun = false
			state.canUkemi = false
			state.knockbackStartAt = 0
			state.knockbackExpectedLandAt = 0
			state.isRecoilStunned = false
			character:SetAttribute("IsStunned", false)
		end
		if canCancelDodge then
			state.dodgeToken += 1
			state.isDodging = false
			state.dodgeEndAt = 0
			state.invincibleUntil = 0
			character:SetAttribute("IsDodging", false)
			character:SetAttribute("IsInvincible", false)
		end

		state.attackToken += 1
		currentToken = state.attackToken
		state.stabToken += 1
		myStabToken = state.stabToken
		state.isGuarding = false
		state.isSprinting = false
		state.isSlashing = false
		state.isJumpSlashing = false
		state.isBreakShotting = false
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
		state.isDashUppercutSuperArmor = false
		state.isTackling = false
		state.isTacklePostWalking = false
		state.isDropKicking = false
		state.isDropKickSuperArmor = false
		state.isBodySlamming = false
		state.isGrabSuperArmor = false
		state.isBlowing = false
		state.isBlowSuperArmor = false
		state.isSmiting = false
		state.isSmiteSuperArmor = false
		state.isIchimonjiing = false
		state.isStabbing = true
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = 0
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.kickCanChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + stabCfg.FINISH_COOLDOWN / FRAME_RATE
		state.stabCooldownUntil = now + cooldownSec
		syncStabSkillCooldownAttributes(player, cooldownSec)

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("GuardStartedAt", 0)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsDodging", false)
		character:SetAttribute("IsInvincible", false)
		character:SetAttribute("IsSlashing", false)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
		character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", false)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsBlowing", false)
		character:SetAttribute("IsBlowSuperArmor", false)
		character:SetAttribute("IsSmiting", false)
		character:SetAttribute("IsSmiteSuperArmor", false)
		character:SetAttribute("IsIchimonjiing", false)
		character:SetAttribute("IsStabbing", true)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
		character:SetAttribute("ComboStep", 0)
		syncPlayerWeaponVisibility(player)
		updateMovementStats(player)

		startActiveHitbox(player, character, stabCfg.HIT_KEY, currentToken, 1)
		CombatNpcAI.onPlayerAttackStarted(character, "Stab")

		for _, otherPlayer in Players:GetPlayers() do
			if otherPlayer ~= player then
				combatActionEvent:FireClient(otherPlayer, "StabStart", player)
			end
		end

		task.delay(moveLockDuration, function()
			local endState = combatStates[player]
			if endState and endState.stabToken == myStabToken and endState.isStabbing then
				endState.isStabbing = false
				if character.Parent then
					character:SetAttribute("IsStabbing", false)
				end
				syncPlayerWeaponVisibility(player)
				tryResumeHeldGuard(player)
				updateMovementStats(player)
			end
		end)
	elseif action == "BreakShot" then
		-- ハートブレイク中のハートにクロスヘアを合わせて左クリックで発動するブレイクショット（回転袈裟斬り・100ダメージ・ガード不能＆無敵貫通）
		-- 蹴り（前蹴り／回転蹴り／飛び回し蹴り）・パリィ・スラッシュなどの怯み誘発技の後硬直中でも入力を受け付け、成立時は硬直をキャンセルして発動する
		local canCancelHeartbreakInducer = state.breakShotCancelStartAt > 0
			and now + latencyMargin >= state.breakShotCancelStartAt
			and now <= state.breakShotCancelUntil + latencyMargin
			and not state.isDropKicking
			and not state.isTackling
			and not state.isTacklePostWalking
			and not state.isBodySlamming
			and not state.isBlowing
			and not state.isSmiting
			and not state.isIchimonjiing
		and not state.isStabbing
			and not state.isBreakShotting
		if state.isDodging or state.isGuardStunned or state.isBreakShotting then
			return
		end
		if not canCancelHeartbreakInducer then
			if state.isKicking or state.isParrying then
				return
			end
			if state.isSlashing and now + latencyMargin < state.canChainAt then
				return
			end
			if now + latencyMargin < state.finishCooldownUntil then
				return
			end
		end
		if typeof(requestedStep) ~= "Instance" or not requestedStep:IsA("Model") or requestedStep == character then
			return
		end

		local targetModel = requestedStep
		if not canAttackTarget(player, character, targetModel) then
			return
		end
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
		state.isSlashSkilling = false
		state.isSlashSkillSuperArmor = false
	state.isDashUppercutSuperArmor = false
		state.jumpSlashLanded = false
		state.jumpSlashLandedAt = 0
		state.isKicking = false
		state.isParrying = false
		state.lastAttackStartTime = now
		state.slashWindowEndAt = now + hitCfg.ACTIVE_END / FRAME_RATE
		state.slashDodgeCancelStartAt = 0
		state.slashDodgeCancelUntil = 0
		state.slashSkillCancelStartAt = 0
		state.slashSkillCancelUntil = 0
		state.skillCancelStartAt = 0
		state.skillCancelUntil = 0
		state.breakShotCancelStartAt = 0
		state.breakShotCancelUntil = 0
		state.comboStep = 0
		state.comboResetAt = 0
		state.kickComboResetAt = 0
		state.canChainAt = now + moveLockDuration
		state.currentAttackEndAt = now + moveLockDuration
		state.finishCooldownUntil = now + moveLockDuration + breakCfg.COOLDOWN / FRAME_RATE

		character:SetAttribute("IsGuarding", false)
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsSlashing", true)
		character:SetAttribute("IsJumpSlashing", false)
		character:SetAttribute("IsSlashSkilling", false)
		character:SetAttribute("IsSlashSkillSuperArmor", false)
	character:SetAttribute("IsDashUppercutSuperArmor", false)
		character:SetAttribute("IsTackling", false)
		character:SetAttribute("IsTacklePostWalking", false)
		character:SetAttribute("IsDropKicking", false)
		character:SetAttribute("IsDropKickSuperArmor", false)
		character:SetAttribute("IsBodySlamming", false)
		character:SetAttribute("IsGrabSuperArmor", false)
		character:SetAttribute("IsGrabbed", false)
		character:SetAttribute("IsKicking", false)
		character:SetAttribute("IsParrying", false)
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
