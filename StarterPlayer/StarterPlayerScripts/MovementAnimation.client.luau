--!strict
--[[
	MovementAnimation.client.luau

	【機能概要】
	- カメラ基準の移動角度に応じて 8 方向の歩行・走行アニメーションを自動切り替えする
	- ジャンプ時の専用アニメーションを再生する
	- 既存のシフトロック制御（CameraController）、移動速度・スプリント・ドッジ・ガード・スタミナ制御（CombatClient / CombatServer / StaminaServer）をそのまま維持し、状態属性に連動してモーションのみ制御する
	  - スプリント中（IsSprinting == true）: Run 系モーション
	  - 通常歩行・ガード歩行中: Walk 系モーション（ガード歩行中は移動速度に合わせて再生速度を半分に補正）
	  - 攻撃・蹴り・ドッジ・硬直中: 移動・ジャンプモーションを自動停止
	- ログイン後スポーンおよび死亡後リスポーンのたびにアニメーションを再バインドする
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local localPlayer = Players.LocalPlayer

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local MOVEMENT_CFG = CombatConfig.MOVEMENT_ANIMATIONS
local ANIMATION_IDS = MOVEMENT_CFG.ANIMATION_IDS
local MOVE_FADE_TIME = MOVEMENT_CFG.FADE_TIME / FRAME_RATE
local JUMP_FADE_TIME = MOVEMENT_CFG.JUMP_FADE_TIME / FRAME_RATE

-- 型定義
type LoadedTrackEntry = {
	track: AnimationTrack,
	anim: Animation,
}

type CharacterLocomotionBundle = {
	character: Model,
	humanoid: Humanoid,
	tracks: { [string]: LoadedTrackEntry },
}

-- ファイル内の変数
local activeBundle: CharacterLocomotionBundle? = nil
local currentAnimName: string? = nil
local currentAnimSpeed: number = 0
local isJumping: boolean = false
local jumpStartedAt: number = 0
local staleBlockStartAt: number? = nil
local stateChangedConn: RBXScriptConnection? = nil

local function clearStaleCombatFlags(character: Model)
	if localPlayer:GetAttribute("IsDashing") == true then
		localPlayer:SetAttribute("IsDashing", false)
	end
	for _, attr in {
		"IsSlashing",
		"IsJumpSlashing",
		"IsTackling",
		"IsTacklePostWalking",
		"IsDropKicking",
		"IsBodySlamming",
		"IsGrabbed",
		"IsKicking",
		"IsParrying",
		"IsStunned",
		"IsGuardStunned",
	} do
		if character:GetAttribute(attr) == true then
			character:SetAttribute(attr, false)
		end
	end
end

--------------------------------------------------------------------------------
-- ヘルパー関数
--------------------------------------------------------------------------------

local function getOrCreateAnimator(humanoid: Humanoid): Animator
	local existing = humanoid:FindFirstChildOfClass("Animator")
	if existing then
		return existing
	end
	local animator = Instance.new("Animator")
	animator.Parent = humanoid
	return animator
end

-- シフトロック判定（既存の CameraController によるマウスロック制御を参照）
local function isShiftLocked(): boolean
	return UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		or not UserInputService.MouseIconEnabled
end

-- カメラ基準の移動角度取得（0〜360度）
local function getMoveAngle(moveDir: Vector3, camera: Camera): number
	local angle = math.deg(
		math.atan2(moveDir.X, moveDir.Z)
			- math.atan2(camera.CFrame.LookVector.X, camera.CFrame.LookVector.Z)
	)
	return (angle + 360) % 360
end

-- 攻撃・蹴り・ドッジ・硬直中など、移動・ジャンプモーションを抑止すべき状態か判定
local function isCombatActionBlockingMovement(character: Model, humanoid: Humanoid): boolean
	if humanoid.Health <= 0 or humanoid.Sit or humanoid.PlatformStand then
		return true
	end
	if localPlayer:GetAttribute("IsLoggedIn") ~= true then
		return true
	end
	if localPlayer:GetAttribute("IsDashing") == true then
		return true
	end
	if
		character:GetAttribute("IsSlashing") == true
		or character:GetAttribute("IsJumpSlashing") == true
		or character:GetAttribute("IsTackling") == true
		or character:GetAttribute("IsTacklePostWalking") == true
		or character:GetAttribute("IsDropKicking") == true
		or character:GetAttribute("IsBodySlamming") == true
		or character:GetAttribute("IsGrabbed") == true
		or character:GetAttribute("IsKicking") == true
		or character:GetAttribute("IsParrying") == true
		or character:GetAttribute("IsStunned") == true
		or character:GetAttribute("IsGuardStunned") == true
	then
		return true
	end
	if humanoid.WalkSpeed <= 0.01 then
		return true
	end
	return false
end

local function isPlayerSprinting(character: Model): boolean
	return localPlayer:GetAttribute("IsSprinting") == true
		or character:GetAttribute("IsSprinting") == true
end

local function isPlayerGuarding(character: Model): boolean
	return character:GetAttribute("IsGuarding") == true
end

local function isPlayerSlowAiming(character: Model): boolean
	return localPlayer:GetAttribute("CameraMode") == "sniper"
		or character:GetAttribute("IsSniperAiming") == true
end

local function stopCurrentMovementAnim(fadeTime: number?)
	local bundle = activeBundle
	if currentAnimName and bundle then
		local entry = bundle.tracks[currentAnimName]
		if entry and entry.track.IsPlaying then
			entry.track:Stop(fadeTime or MOVE_FADE_TIME)
		end
	end
	currentAnimName = nil
	currentAnimSpeed = 0
end

local function stopJumpAnim(fadeTime: number?)
	local bundle = activeBundle
	if bundle then
		local jumpEntry = bundle.tracks.Jump
		if jumpEntry and jumpEntry.track.IsPlaying then
			jumpEntry.track:Stop(fadeTime or JUMP_FADE_TIME)
		end
	end
end

local function resolveDirectionalAnimName(moveDir: Vector3, camera: Camera, shiftLocked: boolean, isRunning: boolean): string
	-- スプリント中はキャラクターの体が進行方向を向くため、常に前方走行（RunForward）を再生する
	if isRunning then
		return "RunForward"
	end
	if not shiftLocked then
		return "WalkForward"
	end

	local angle = getMoveAngle(moveDir, camera)

	if angle >= 337.5 or angle < 22.5 then
		return "WalkForward"
	elseif angle < 67.5 then
		return "WalkForwardRight"
	elseif angle < 112.5 then
		return "WalkRight"
	elseif angle < 157.5 then
		return "WalkBackwardRight"
	elseif angle < 202.5 then
		return "WalkBackward"
	elseif angle < 247.5 then
		return "WalkBackwardLeft"
	elseif angle < 292.5 then
		return "WalkLeft"
	else
		return "WalkForwardLeft"
	end
end

local function cleanupBundle()
	stopCurrentMovementAnim(0)
	stopJumpAnim(0)
	isJumping = false

	if stateChangedConn then
		stateChangedConn:Disconnect()
		stateChangedConn = nil
	end

	local bundle = activeBundle
	activeBundle = nil
	if bundle then
		for _, entry in pairs(bundle.tracks) do
			if entry.track.IsPlaying then
				entry.track:Stop(0)
			end
			entry.anim:Destroy()
		end
	end
end

local function bindCharacter(character: Model)
	cleanupBundle()

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	if localPlayer.Character ~= character then
		return
	end

	local animator = getOrCreateAnimator(humanoid)
	local tracks: { [string]: LoadedTrackEntry } = {}

	for name, animId in pairs(ANIMATION_IDS) do
		if animId ~= "" then
			local anim = Instance.new("Animation")
			anim.Name = "Locomotion_" .. name
			anim.AnimationId = animId

			local ok, track = pcall(function()
				return animator:LoadAnimation(anim)
			end)

			if ok and track then
				if name == "Jump" then
					track.Priority = Enum.AnimationPriority.Action
					track.Looped = false
				else
					track.Priority = Enum.AnimationPriority.Movement
					track.Looped = true
				end

				tracks[name] = {
					track = track,
					anim = anim,
				}
			else
				anim:Destroy()
				warn(string.format("[MovementAnimation] Failed to load %s (%s): %s", name, animId, tostring(track)))
			end
		end
	end

	if localPlayer.Character ~= character then
		for _, entry in pairs(tracks) do
			entry.anim:Destroy()
		end
		return
	end

	activeBundle = {
		character = character,
		humanoid = humanoid,
		tracks = tracks,
	}

	-- ジャンプ状態管理
	stateChangedConn = humanoid.StateChanged:Connect(function(_, newState: Enum.HumanoidStateType)
		local bundle = activeBundle
		if not bundle or bundle.character ~= character then
			return
		end

		if newState == Enum.HumanoidStateType.Jumping then
			if isCombatActionBlockingMovement(character, humanoid) then
				return
			end

			isJumping = true
			jumpStartedAt = os.clock()
			stopCurrentMovementAnim(JUMP_FADE_TIME)

			local jumpEntry = bundle.tracks.Jump
			if jumpEntry then
				jumpEntry.track:Play(JUMP_FADE_TIME)
				jumpEntry.track:AdjustSpeed(MOVEMENT_CFG.JUMP_SPEED)
			end
		elseif
			newState == Enum.HumanoidStateType.Landed
			or newState == Enum.HumanoidStateType.Running
			or newState == Enum.HumanoidStateType.RunningNoPhysics
			or newState == Enum.HumanoidStateType.Climbing
			or newState == Enum.HumanoidStateType.Swimming
			or newState == Enum.HumanoidStateType.Seated
			or newState == Enum.HumanoidStateType.Dead
		then
			isJumping = false
		end
	end)
end

--------------------------------------------------------------------------------
-- キャラクター監視・メインループ
--------------------------------------------------------------------------------

if localPlayer.Character then
	task.spawn(bindCharacter, localPlayer.Character)
end

localPlayer.CharacterAdded:Connect(function(character: Model)
	task.spawn(bindCharacter, character)
end)

localPlayer.CharacterRemoving:Connect(function(character: Model)
	if activeBundle and activeBundle.character == character then
		cleanupBundle()
	end
end)

RunService.RenderStepped:Connect(function()
	local bundle = activeBundle
	if not bundle then
		return
	end

	local character = bundle.character
	local humanoid = bundle.humanoid
	if not character.Parent or not humanoid.Parent then
		cleanupBundle()
		return
	end

	-- 攻撃・蹴り・ドッジ・硬直中などは移動/ジャンプモーションを停止
	if isCombatActionBlockingMovement(character, humanoid) then
		-- フェイルセーフ: クライアント側のアクション／硬直が終了しているのに属性フラグだけ 0.25 秒以上残っている場合は自動解除
		local isLocalActionActiveFn = (shared :: any).CombatIsLocalActionActive
		local canCheckStale = humanoid.Health > 0
			and not humanoid.Sit
			and not humanoid.PlatformStand
			and humanoid.WalkSpeed > 0.01
			and localPlayer:GetAttribute("IsLoggedIn") == true
			and typeof(isLocalActionActiveFn) == "function"
			and not (isLocalActionActiveFn :: () -> boolean)()
		if canCheckStale then
			local now = os.clock()
			if staleBlockStartAt == nil then
				staleBlockStartAt = now
			elseif now - (staleBlockStartAt :: number) >= 0.25 then
				clearStaleCombatFlags(character)
				staleBlockStartAt = nil
			end
		else
			staleBlockStartAt = nil
		end

		if isCombatActionBlockingMovement(character, humanoid) then
			stopCurrentMovementAnim(JUMP_FADE_TIME)
			if isJumping then
				isJumping = false
				stopJumpAnim(JUMP_FADE_TIME)
			end
			return
		end
	else
		staleBlockStartAt = nil
	end

	-- 着地イベント取りこぼし対策: ジャンプ開始から 0.15 秒以上経過して地面に接地していたら isJumping を解除
	if isJumping then
		if humanoid.FloorMaterial ~= Enum.Material.Air and (os.clock() - jumpStartedAt) >= 0.15 then
			isJumping = false
			stopJumpAnim(JUMP_FADE_TIME)
		else
			return
		end
	end

	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local moveDir = humanoid.MoveDirection
	if moveDir.Magnitude > MOVEMENT_CFG.MOVE_THRESHOLD then
		local shiftLocked = isShiftLocked()
		local isRunning = isPlayerSprinting(character)
		local isGuarding = isPlayerGuarding(character)
		local isSlowAiming = isPlayerSlowAiming(character)
		local animName = resolveDirectionalAnimName(moveDir, camera, shiftLocked, isRunning)

		-- 走行（Run*）は専用速度倍率（90%）、ガード歩行・スナイパー歩行中は移動速度倍率（0.5倍）に合わせて補正
		local targetSpeed = if string.sub(animName, 1, 3) == "Run"
			then MOVEMENT_CFG.RUN_SPEED_COEFFICIENT
			else MOVEMENT_CFG.BASE_SPEED_COEFFICIENT
		if (isGuarding or isSlowAiming) and not isRunning then
			targetSpeed *= CombatConfig.GUARD_SPEED_MULTIPLIER
		end

		local entry = bundle.tracks[animName]
		if not entry then
			stopCurrentMovementAnim(MOVE_FADE_TIME)
			return
		end

		if currentAnimName ~= animName or not entry.track.IsPlaying then
			stopCurrentMovementAnim(MOVE_FADE_TIME)
			currentAnimName = animName
			currentAnimSpeed = targetSpeed
			entry.track:Play(MOVE_FADE_TIME, 1, targetSpeed)
			entry.track:AdjustWeight(1)
		elseif math.abs(currentAnimSpeed - targetSpeed) > 1e-3 then
			currentAnimSpeed = targetSpeed
			entry.track:AdjustSpeed(targetSpeed)
		end
	else
		stopCurrentMovementAnim(MOVE_FADE_TIME)
	end
end)
