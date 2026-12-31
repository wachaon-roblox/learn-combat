--!strict
--[[
	CameraController.client.luau

	【機能概要】
	- camera プロジェクト準拠のカスタムカメラコントローラー（learn-combat ログイン／戦闘連携版）
	- カメラ操作モード:
	  - `melee`  : 格闘モード（デフォルト。距離12。通常歩き・ガード移動は1:1追従、ドッジ／スプリント中のみデッドゾーン／ソフトゾーン／バウンディングボックス遅延追従し、終了時に緩やかにデフォルト視点へ復帰）
	               ※ 右クリックは盾ガード／蹴り（CombatClient）に使用
	  - `range`  : 射撃モード（距離7.5、高精度追従、剣撃・ガード・蹴り無効）
	  - `sniper` : 狙撃モード（距離4.2、rangeモード中に右クリック長押しでズーム、離すとrangeへ復帰）
	- 操作方法:
	  - マウスホイールを【前】に転がす: `melee`（格闘モード）に切り替え
	  - マウスホイールを【手前】に転がす: `range`（射撃モード）に切り替え
	  - `range` モード時に【右クリック長押し】: `sniper`（狙撃モード）へズーム
	- ログイン／メニュー連携:
	  - ログイン完了前 (IsLoggedIn ~= true) はロビーカメラ (LoginScreenClient) に干渉せず待機
	  - メニュー表示中 (GuiService.MenuIsOpen) や一時停止属性時はマウスロック解除・クロスヘア非表示
	- キャラクター向き制御:
	  - 通常時・攻撃・ガード・4方向ドッジ時はカメラの水平角（Yaw）に合わせる
	  - スプリント中 (IsSprinting == true) は CombatClient 側で進行方向へ向けるため上書きをスキップ
	- 障害物（壁）によるカメラめり込み防止（Raycast Occlusion）
]]

-- サービスの取得
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- モジュールスクリプトの取得
local CameraConfig = require(script.Parent:WaitForChild("CameraConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer

-- 定数
local CONFIG = CameraConfig
local FRAME_RATE = 60

-- 型定義
export type CameraMode = "melee" | "range" | "sniper"

-- ファイル内の変数
local State = {
	ActiveMode = "melee" :: CameraMode?,
	IsAiming = false, -- rangeモードから右クリックでsniper中かどうかのフラグ
	CurrentDistance = CONFIG.Modes.melee.Distance,
	CurrentOffset = CONFIG.Modes.melee.Offset,
	CurrentFov = CONFIG.Modes.melee.FieldOfView,

	Yaw = 0, -- 水平回転角（ラジアン）
	Pitch = math.rad(-10), -- 垂直回転角（ラジアン）

	-- 射撃反動の短いキック補間用（自動復帰は行わず、マウス操作による引き下げと自然合成する）
	PendingRecoilPitch = 0,
	PendingRecoilYaw = 0,
	RecoilRemainingTime = 0,

	-- Meleeカメラ遅延追従用の現在注視点
	MeleeFocusPosition = nil :: Vector3?,
	LastRawFocusPosition = nil :: Vector3?,
	LastNonCameraActionTime = os.clock(),
	WasControlActive = false,

	-- スマイト発動中の注視点 Y 軸ロック管理
	SmiteLockedFocusY = nil :: number?,
	WasSmiting = false,

	-- 一人称（FPS）モード時の自キャラ透明化管理
	FirstPersonHiddenChar = nil :: Model?,
}

local CameraControllerAPI: {
	Config: typeof(CONFIG),
	State: typeof(State),
	SetMode: ((modeName: CameraMode?, syncFromCharacter: boolean?) -> ())?,
	SetCrosshairVisible: ((visible: boolean) -> ())?,
	AddRecoil: ((pitchDeltaRad: number, yawDeltaRad: number) -> ())?,
	SetTouchAiming: ((aiming: boolean) -> ())?,
	AddTouchLookDelta: ((deltaX: number, deltaY: number) -> ())?,
} = {
	Config = CONFIG,
	State = State,
	SetMode = nil,
	SetCrosshairVisible = nil,
	AddRecoil = nil,
	SetTouchAiming = nil,
	AddTouchLookDelta = nil,
}

local function isTouchOnlyDevice(): boolean
	if GuiService:IsTenFootInterface() or not UserInputService.TouchEnabled then
		return false
	end
	if not UserInputService.MouseEnabled or not UserInputService.KeyboardEnabled then
		return true
	end
	return UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

local function isTouchOnGuiButton(pos: Vector2): boolean
	local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
	if not playerGui or not playerGui:IsA("BasePlayerGui") then
		return false
	end
	local guiObjects = playerGui:GetGuiObjectsAtPosition(pos.X, pos.Y)
	for _, obj in guiObjects do
		if obj:IsA("GuiButton") and obj.Visible then
			return true
		end
	end
	return false
end

local activeCameraTouch: InputObject? = nil
local lastCameraTouchPos: Vector2? = nil

LocalPlayer:SetAttribute("CameraMode", "melee")

--------------------------------------------------------------------------------
-- ユーティリティ & 補助関数
--------------------------------------------------------------------------------

local function getCamera(): Camera?
	return Workspace.CurrentCamera
end

local function getCharacterParts(): (Model?, BasePart?, Humanoid?)
	local character = LocalPlayer.Character
	if not character then
		return nil, nil, nil
	end
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return character, rootPart, humanoid
end

local function isCameraControlAllowed(): boolean
	if LocalPlayer:GetAttribute("IsLoggedIn") ~= true then
		return false
	end
	if LocalPlayer:GetAttribute("ShiftLockPaused") == true or LocalPlayer:GetAttribute("CameraControlPaused") == true then
		return false
	end
	if GuiService.MenuIsOpen then
		return false
	end
	return true
end

-- ドッジ（ダッシュ）またはスプリント中か判定（melee モードでデッドゾーン遅延追従を適用する条件）
local function isDashOrSprintActive(character: Model?): boolean
	if LocalPlayer:GetAttribute("IsDashing") == true or LocalPlayer:GetAttribute("IsSprinting") == true then
		return true
	end
	if character then
		if character:GetAttribute("IsDodging") == true or character:GetAttribute("IsSprinting") == true then
			return true
		end
	end
	return false
end

-- スマイト発動中か判定（発動中のみ注視点の Y 軸追従を固定する）
local function isSmitingActive(character: Model?): boolean
	if LocalPlayer:GetAttribute("IsSmiting") == true then
		return true
	end
	if character and character:GetAttribute("IsSmiting") == true then
		return true
	end
	return false
end

-- 一人称（FPS）視点時の自キャラ・装備のローカル透明化を適用／解除する
local function applyCharacterFirstPersonTransparency(character: Model, hidden: boolean)
	local modifier = if hidden then 1 else 0
	for _, desc in character:GetDescendants() do
		if desc:IsA("BasePart") or desc:IsA("Decal") then
			(desc :: any).LocalTransparencyModifier = modifier
		end
	end
end

local function syncFirstPersonTransparency(character: Model?, shouldHide: boolean)
	if State.FirstPersonHiddenChar and State.FirstPersonHiddenChar ~= character then
		if State.FirstPersonHiddenChar.Parent then
			applyCharacterFirstPersonTransparency(State.FirstPersonHiddenChar, false)
		end
		State.FirstPersonHiddenChar = nil
	end
	if not character or not character.Parent then
		State.FirstPersonHiddenChar = nil
		return
	end
	if shouldHide then
		if State.FirstPersonHiddenChar ~= character then
			applyCharacterFirstPersonTransparency(character, true)
			State.FirstPersonHiddenChar = character
		end
	elseif State.FirstPersonHiddenChar == character then
		applyCharacterFirstPersonTransparency(character, false)
		State.FirstPersonHiddenChar = nil
	end
end

-- クロスヘア（レティクル）の表示/非表示切り替えAPI
local function setCrosshairVisible(visible: boolean)
	local gCrosshair = (_G :: any).Crosshair
	local sCrosshair = (shared :: any).Crosshair
	if typeof(gCrosshair) == "table" and typeof(gCrosshair.SetVisible) == "function" then
		(gCrosshair.SetVisible :: (any, boolean) -> ())(gCrosshair, visible)
	elseif typeof(sCrosshair) == "table" and typeof(sCrosshair.SetVisible) == "function" then
		(sCrosshair.SetVisible :: (any, boolean) -> ())(sCrosshair, visible)
	else
		local pgui = LocalPlayer:FindFirstChild("PlayerGui")
		local cGui = pgui and pgui:FindFirstChild("CrosshairGui")
		local container = cGui and cGui:FindFirstChild("CrosshairContainer")
		if container and container:IsA("GuiObject") then
			container.Visible = visible
		end
	end
end

-- キャラクターの正面向きから Yaw / Pitch を初期化する（ログイン・リスポーン時用）
local function syncAnglesFromCharacter(rootPart: BasePart)
	local look = rootPart.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude > 1e-4 then
		-- CFrame.Angles(0, Yaw, 0).LookVector = (-sin(Yaw), 0, -cos(Yaw))
		State.Yaw = math.atan2(-flatLook.X, -flatLook.Z)
	else
		State.Yaw = 0
	end
	State.Pitch = math.clamp(math.rad(-10), CONFIG.MinPitch, CONFIG.MaxPitch)
end

-- 現在のカメラの向きから Yaw と Pitch を同期する
local function syncAnglesFromCurrentCamera()
	local camera = getCamera()
	if not camera then
		return
	end
	local currentCFrame = camera.CFrame
	local _, y, _ = currentCFrame:ToOrientation()
	local pitch = math.asin(math.clamp(currentCFrame.LookVector.Y, -1, 1))

	State.Yaw = y
	State.Pitch = math.clamp(pitch, CONFIG.MinPitch, CONFIG.MaxPitch)
end

-- 射撃反動を加算する（上方向 Pitch ＋ 左右方向 Yaw。自動復帰は行わずリコイルコントロールが必要）
local function addRecoil(pitchDeltaRad: number, yawDeltaRad: number)
	local kickFrames = if CONFIG.Recoil and typeof(CONFIG.Recoil.KickFrames) == "number"
		then math.max(1, math.floor(CONFIG.Recoil.KickFrames + 0.5))
		else 3
	State.PendingRecoilPitch += pitchDeltaRad
	State.PendingRecoilYaw += yawDeltaRad
	State.RecoilRemainingTime = kickFrames / FRAME_RATE
end

-- モード切り替え関数
local function setCameraMode(modeName: CameraMode?, syncFromCharacter: boolean?)
	local previousMode = State.ActiveMode
	if previousMode == modeName and modeName ~= nil and not syncFromCharacter then
		return
	end

	local _, rootPart, humanoid = getCharacterParts()
	local camera = getCamera()
	State.ActiveMode = modeName
	LocalPlayer:SetAttribute("CameraMode", modeName or "melee")

	if not isCameraControlAllowed() then
		setCrosshairVisible(false)
		return
	end

	if modeName ~= nil then
		local modeConfig = (CONFIG.Modes :: { [string]: any })[modeName]
		if not modeConfig then
			return
		end

		if syncFromCharacter and rootPart then
			syncAnglesFromCharacter(rootPart)
		elseif camera and camera.CameraType ~= Enum.CameraType.Scriptable then
			syncAnglesFromCurrentCamera()
		end

		if rootPart then
			State.MeleeFocusPosition = rootPart.Position + Vector3.new(0, CONFIG.FocusHeightOffset, 0)
			State.LastRawFocusPosition = State.MeleeFocusPosition
		end
		if syncFromCharacter then
			State.SmiteLockedFocusY = nil
			State.WasSmiting = false
		end

		if camera then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		if not isTouchOnlyDevice() then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		end
		UserInputService.MouseIconEnabled = false
		setCrosshairVisible(true)

		if humanoid and LocalPlayer:GetAttribute("IsSprinting") ~= true then
			humanoid.AutoRotate = false
		end
	else
		setCrosshairVisible(false)
		if camera then
			camera.CameraType = Enum.CameraType.Custom
			if humanoid then
				camera.CameraSubject = humanoid
			end
		end
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true

		if humanoid then
			humanoid.AutoRotate = true
		end
	end
end

--------------------------------------------------------------------------------
-- 入力処理
--------------------------------------------------------------------------------

-- 右クリック長押し操作:
-- 射撃モード (range) で右クリックを押している間のみ狙撃モード (sniper) になり、離すと射撃モードへ復帰
-- ※ 格闘モード (melee) での右クリックは CombatClient の盾ガード／蹴りに使用
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or not isCameraControlAllowed() then
		return
	end

	if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.MouseWheel then
		State.LastNonCameraActionTime = os.clock()
	end

	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		if State.ActiveMode == "range" then
			State.IsAiming = true
			setCameraMode("sniper")
		end
	end
end)

UserInputService.TouchStarted:Connect(function(input: InputObject, _gameProcessed: boolean)
	if not isCameraControlAllowed() or State.ActiveMode == nil or activeCameraTouch ~= nil then
		return
	end
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	local camera = getCamera()
	local viewportWidth = if camera then camera.ViewportSize.X else 1000
	if pos.X >= viewportWidth * 0.45 and not isTouchOnGuiButton(pos) then
		activeCameraTouch = input
		lastCameraTouchPos = pos
		State.LastNonCameraActionTime = os.clock()
	end
end)

local function addTouchLookDelta(deltaX: number, deltaY: number)
	if State.ActiveMode == nil or not isCameraControlAllowed() then
		return
	end
	local touchSens = CONFIG.MouseSensitivity * 1.4
	State.Yaw = State.Yaw - deltaX * touchSens
	State.Pitch = math.clamp(
		State.Pitch - deltaY * touchSens,
		CONFIG.MinPitch,
		CONFIG.MaxPitch
	)
end

UserInputService.TouchMoved:Connect(function(input: InputObject, _gameProcessed: boolean)
	if input ~= activeCameraTouch or State.ActiveMode == nil or not isCameraControlAllowed() then
		return
	end
	local currentPos = Vector2.new(input.Position.X, input.Position.Y)
	local prevPos = lastCameraTouchPos or currentPos
	local delta = currentPos - prevPos
	lastCameraTouchPos = currentPos

	addTouchLookDelta(delta.X, delta.Y)
end)

UserInputService.TouchEnded:Connect(function(input: InputObject, _gameProcessed: boolean)
	if input == activeCameraTouch then
		activeCameraTouch = nil
		lastCameraTouchPos = nil
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input == activeCameraTouch then
		activeCameraTouch = nil
		lastCameraTouchPos = nil
	end
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		if State.IsAiming or State.ActiveMode == "sniper" then
			State.IsAiming = false
			if State.ActiveMode == "sniper" then
				setCameraMode("range")
			end
		end
	end
end)

GuiService.MenuOpened:Connect(function()
	if State.IsAiming or State.ActiveMode == "sniper" then
		State.IsAiming = false
		State.ActiveMode = "range"
		LocalPlayer:SetAttribute("CameraMode", "range")
	end
end)

-- マウス移動 & マウスホイール操作
UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
	if State.ActiveMode == nil or not isCameraControlAllowed() then
		return
	end

	-- マウス移動による視点回転
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		local deltaX = input.Delta.X
		local deltaY = input.Delta.Y

		State.Yaw = State.Yaw - deltaX * CONFIG.MouseSensitivity
		State.Pitch = math.clamp(
			State.Pitch - deltaY * CONFIG.MouseSensitivity,
			CONFIG.MinPitch,
			CONFIG.MaxPitch
		)
	-- マウスホイール操作:
	-- 前に転がす（Position.Z > 0） -> "melee"（格闘モード）
	-- 手前に転がす（Position.Z < 0） -> "range"（射撃モード）
	elseif input.UserInputType == Enum.UserInputType.MouseWheel then
		if gameProcessed then
			return
		end

		local targetMode: CameraMode? = if input.Position.Z > 0
			then "melee"
			elseif input.Position.Z < 0 then "range"
			else nil
		if not targetMode then
			return
		end

		local requestSwitch = (shared :: any).CombatRequestStanceSwitch
		if typeof(requestSwitch) == "function" then
			(requestSwitch :: (CameraMode) -> ())(targetMode)
		else
			State.IsAiming = false
			setCameraMode(targetMode)
		end
	end
end)

--------------------------------------------------------------------------------
-- 毎フレームのカメラ更新 (RenderStep)
--------------------------------------------------------------------------------

local function updateCamera(dt: number)
	local allowed = isCameraControlAllowed()
	if not allowed then
		syncFirstPersonTransparency(LocalPlayer.Character, false)
		setCrosshairVisible(false)
		if State.WasControlActive then
			State.WasControlActive = false
			if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
			if not UserInputService.MouseIconEnabled then
				UserInputService.MouseIconEnabled = true
			end
		end
		return
	end

	if State.ActiveMode == nil then
		return
	end

	local camera = getCamera()
	local character, rootPart, humanoid = getCharacterParts()
	if not camera or not character or not rootPart or not humanoid or humanoid.Health <= 0 then
		syncFirstPersonTransparency(character, false)
		State.SmiteLockedFocusY = nil
		State.WasSmiting = false
		if State.WasControlActive then
			State.WasControlActive = false
			setCrosshairVisible(false)
			if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
			UserInputService.MouseIconEnabled = true
			if camera and humanoid then
				camera.CameraType = Enum.CameraType.Custom
				camera.CameraSubject = humanoid
			end
		end
		return
	end

	local targetConfig = (CONFIG.Modes :: { [string]: any })[State.ActiveMode]
	if not targetConfig then
		return
	end

	State.WasControlActive = true

	-- 0. カメラタイプとクロスヘアの維持
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	setCrosshairVisible(true)

	-- 1. マウスロックの維持（PC のみ。タッチデバイスは仮想スティックやスワイプを妨げない）
	if not isTouchOnlyDevice() then
		if UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		end
	end
	if UserInputService.MouseIconEnabled then
		UserInputService.MouseIconEnabled = false
	end

	-- 2. パラメータの補間（滑らかな切り替え）
	local lerpFactor = math.clamp(dt * CONFIG.DampingSpeed, 0, 1)
	State.CurrentDistance = State.CurrentDistance + (targetConfig.Distance - State.CurrentDistance) * lerpFactor
	State.CurrentOffset = State.CurrentOffset:Lerp(targetConfig.Offset, lerpFactor)
	State.CurrentFov = State.CurrentFov + (targetConfig.FieldOfView - State.CurrentFov) * lerpFactor
	camera.FieldOfView = State.CurrentFov

	local isFirstPersonMode = targetConfig.FirstPerson == true
	syncFirstPersonTransparency(character, isFirstPersonMode and State.CurrentDistance <= 0.8)

	-- 2.5. 射撃反動の短いキック加算（自動復帰なし、途中でマウス操作による引き下げと自然合成される）
	if State.RecoilRemainingTime > 0 then
		local stepRatio = math.clamp(dt / State.RecoilRemainingTime, 0, 1)
		local applyPitch = State.PendingRecoilPitch * stepRatio
		local applyYaw = State.PendingRecoilYaw * stepRatio
		State.PendingRecoilPitch -= applyPitch
		State.PendingRecoilYaw -= applyYaw
		State.RecoilRemainingTime = math.max(0, State.RecoilRemainingTime - dt)
		State.Pitch = math.clamp(State.Pitch + applyPitch, CONFIG.MinPitch, CONFIG.MaxPitch)
		State.Yaw += applyYaw
	end

	-- 3. キャラクター（HumanoidRootPart）の向き制御を一元化
	-- ・スプリント中 (IsSprinting == true): 進行方向 (MoveDirection) へ向ける
	-- ・通常移動中: カメラの水平角 (State.Yaw) へ向ける
	-- ・タックル／ボディスラム／掴まれ／被弾硬直中: 戦闘側が制御するため上書きをスキップ
	local isSprinting = LocalPlayer:GetAttribute("IsSprinting") == true
		or character:GetAttribute("IsSprinting") == true
	local suppressFacing = character:GetAttribute("IsTackling") == true
		or character:GetAttribute("IsTacklePostWalking") == true
		or character:GetAttribute("IsBodySlamming") == true
		or character:GetAttribute("IsGrabbed") == true
		or character:GetAttribute("IsStunned") == true
	if not suppressFacing and not humanoid.Sit and not humanoid.PlatformStand then
		humanoid.AutoRotate = false
		local rootCFrame = rootPart.CFrame
		if isSprinting then
			local moveDir = humanoid.MoveDirection
			local flatDir = Vector3.new(moveDir.X, 0, moveDir.Z)
			if flatDir.Magnitude > 0.05 then
				local targetCFrame = CFrame.lookAt(rootCFrame.Position, rootCFrame.Position + flatDir.Unit)
				rootPart.CFrame = rootCFrame:Lerp(targetCFrame, math.clamp(dt * 25, 0, 1))
			end
		else
			local targetCFrame = CFrame.new(rootCFrame.Position) * CFrame.Angles(0, State.Yaw, 0)
			rootPart.CFrame = rootCFrame:Lerp(targetCFrame, math.clamp(dt * 25, 0, 1))
		end
	end

	-- 4. カメラの回転行列
	local rotationCFrame = CFrame.Angles(0, State.Yaw, 0) * CFrame.Angles(State.Pitch, 0, 0)

	-- 5. 注視点 (Focus Position) の計算:
	--    格闘モード (melee) では、ドッジ／スプリント中のみ【デッドゾーン・ソフトゾーン・遅延追従・バウンディングボックス追従】を実行し、
	--    通常歩き・ガード移動・その他状態では 1:1 追従しつつ、ドッジ／スプリント終了時のズレを緩やかにデフォルト位置へ戻す
	--    スマイト発動中のみ注視点の Y 軸を開始時の高さで固定し、X/Z の水平追従とマウス視点操作（Yaw/Pitch）は通常どおり維持する
	local headPart = if isFirstPersonMode then character:FindFirstChild("Head") else nil
	local unclampedRawFocus = if headPart and headPart:IsA("BasePart")
		then headPart.Position
		else (rootPart.Position + Vector3.new(0, CONFIG.FocusHeightOffset, 0))
	local smitingActive = isSmitingActive(character)
	local rawFocusPosition = unclampedRawFocus

	if smitingActive then
		if State.SmiteLockedFocusY == nil then
			State.SmiteLockedFocusY = if State.MeleeFocusPosition then State.MeleeFocusPosition.Y else unclampedRawFocus.Y
		end
		rawFocusPosition = Vector3.new(unclampedRawFocus.X, State.SmiteLockedFocusY :: number, unclampedRawFocus.Z)
	elseif State.WasSmiting then
		-- スマイト解除直後：着地先との高低差を一括加算せず、LastRawFocusPosition の Y を整合させて既存復帰補間で滑らかに戻す
		State.SmiteLockedFocusY = nil
		if State.LastRawFocusPosition then
			State.LastRawFocusPosition = Vector3.new(
				State.LastRawFocusPosition.X,
				unclampedRawFocus.Y,
				State.LastRawFocusPosition.Z
			)
		end
	else
		State.SmiteLockedFocusY = nil
	end
	State.WasSmiting = smitingActive

	local focusPosition = rawFocusPosition

	local lastRaw = State.LastRawFocusPosition or rawFocusPosition
	local rawMovement = rawFocusPosition - lastRaw
	State.LastRawFocusPosition = rawFocusPosition

	-- テレポートや急激なリスポーンの場合は注視点を瞬時に同期
	if rawMovement.Magnitude > 15 then
		State.MeleeFocusPosition = rawFocusPosition
	end

	local dashOrSprintActive = isDashOrSprintActive(character)
	if dashOrSprintActive then
		State.LastNonCameraActionTime = os.clock()
	end

	if State.ActiveMode == "melee" and CONFIG.MeleeCamera and CONFIG.MeleeCamera.Enabled then
		if not State.MeleeFocusPosition then
			State.MeleeFocusPosition = rawFocusPosition
		end

		local currentFocus = State.MeleeFocusPosition :: Vector3
		local deltaWorld = rawFocusPosition - currentFocus

		-- カメラの視線基準ローカル空間（X: 画面左右、Y: 画面上下、Z: カメラ前後）に変換
		local deltaLocal = rotationCFrame:VectorToObjectSpace(deltaWorld)

		if dashOrSprintActive then
			-- 【ドッジ／スプリント中: デッドゾーン・ソフトゾーン・バウンディングボックスによる遅延追従】
			local deadZoneCfg = CONFIG.MeleeCamera.DeadZone
			local deadLeft = deadZoneCfg.Left or 1.2
			local deadRight = deadZoneCfg.Right or 2.4
			local deadY = deadZoneCfg.Vertical or 0.8

			local softZoneCfg = CONFIG.MeleeCamera.SoftZone
			local softLeft = softZoneCfg.Left or 3.6
			local softRight = softZoneCfg.Right or 7.0
			local softY = softZoneCfg.Vertical or 2.4

			local isRight = deltaLocal.X >= 0
			local deadX = if isRight then deadRight else deadLeft
			local softX = if isRight then softRight else softLeft

			local absX = math.abs(deltaLocal.X)
			local absY = math.abs(deltaLocal.Y)

			-- 【X軸 (画面横方向) の追従計算】
			local moveX = 0
			if absX > softX then
				-- ① バウンディングボックス追従 (Hard Push)
				local hardPush = (absX - softX) * math.sign(deltaLocal.X)
				local softSpan = softX - deadX
				local follow = softSpan * math.sign(deltaLocal.X) * math.clamp(dt * CONFIG.MeleeCamera.MaxFollowSpeed, 0, 1)
				moveX = hardPush + follow
			elseif absX > deadX then
				-- ② ソフトゾーン (緩衝エリア / 遅延加速追従)
				local t = (absX - deadX) / (softX - deadX)
				local smoothT = t * t
				local speed = CONFIG.MeleeCamera.BaseFollowSpeed
					+ (CONFIG.MeleeCamera.MaxFollowSpeed - CONFIG.MeleeCamera.BaseFollowSpeed) * smoothT
				local excess = (absX - deadX) * math.sign(deltaLocal.X)
				moveX = excess * math.clamp(dt * speed, 0, 1)
			else
				-- ③ デッドゾーン (無反応エリア)
				moveX = 0
			end

			-- 【Y軸 (画面縦方向) の追従計算】
			local moveY = 0
			local vDamping = CONFIG.MeleeCamera.VerticalDampingMultiplier
			if absY > softY then
				local hardPush = (absY - softY) * math.sign(deltaLocal.Y)
				local softSpan = softY - deadY
				local follow = softSpan * math.sign(deltaLocal.Y) * math.clamp(dt * CONFIG.MeleeCamera.MaxFollowSpeed * vDamping, 0, 1)
				moveY = hardPush + follow
			elseif absY > deadY then
				local t = (absY - deadY) / (softY - deadY)
				local smoothT = t * t
				local speed = (
					CONFIG.MeleeCamera.BaseFollowSpeed
					+ (CONFIG.MeleeCamera.MaxFollowSpeed - CONFIG.MeleeCamera.BaseFollowSpeed) * smoothT
				) * vDamping
				local excess = (absY - deadY) * math.sign(deltaLocal.Y)
				moveY = excess * math.clamp(dt * speed, 0, 1)
			else
				moveY = 0
			end

			-- 【Z軸 (カメラ奥行き方向) は距離がズレないよう即時追従】
			local moveZ = deltaLocal.Z

			local moveLocal = Vector3.new(moveX, moveY, moveZ)
			local moveWorld = rotationCFrame:VectorToWorldSpace(moveLocal)
			State.MeleeFocusPosition = currentFocus + moveWorld
			focusPosition = State.MeleeFocusPosition :: Vector3
		else
			-- 【通常歩き・ガード移動・静止時】
			-- 1. キャラクター自身の移動分（rawMovement）はデッドゾーンなしで 1:1 追従
			-- 2. ドッジ／スプリント終了時に残っていたズレは即座に緩やかにデフォルト視点へ復帰
			local movedFocus = currentFocus + rawMovement
			local remainingWorld = rawFocusPosition - movedFocus
			local remainingLocal = rotationCFrame:VectorToObjectSpace(remainingWorld)
			local returnSpeed = CONFIG.MeleeCamera.PostDashReturnSpeed or 3.5
			local factor = math.clamp(dt * returnSpeed, 0, 1)
			local moveX = if math.abs(remainingLocal.X) < 0.02 then remainingLocal.X else remainingLocal.X * factor
			local moveY = if math.abs(remainingLocal.Y) < 0.02 then remainingLocal.Y else remainingLocal.Y * factor
			local moveZ = remainingLocal.Z

			local recenterWorld = rotationCFrame:VectorToWorldSpace(Vector3.new(moveX, moveY, moveZ))
			State.MeleeFocusPosition = movedFocus + recenterWorld
			focusPosition = State.MeleeFocusPosition :: Vector3
		end
	else
		-- 射撃 (range) / 狙撃 (sniper) モード時は即時精密追従
		State.MeleeFocusPosition = rawFocusPosition
		focusPosition = rawFocusPosition
	end

	-- 6. 右オフセット適用（プレイヤーが画面左側に寄る構図）
	local worldOffset = rotationCFrame:VectorToWorldSpace(State.CurrentOffset)
	local cameraOrigin = focusPosition + worldOffset
	local desiredCameraPosition = cameraOrigin - (rotationCFrame.LookVector * State.CurrentDistance)

	-- 7. 壁・障害物の衝突検知 (Raycast Occlusion)
	local actualCameraPosition = desiredCameraPosition
	if CONFIG.Collision.Enabled and State.CurrentDistance > 0.15 then
		local rayDirection = desiredCameraPosition - cameraOrigin
		if rayDirection.Magnitude > 1e-4 then
			local raycastParams = RaycastParams.new()
			raycastParams.FilterType = Enum.RaycastFilterType.Exclude
			raycastParams.FilterDescendantsInstances = { character, camera }
			raycastParams.IgnoreWater = true

			local rayResult = Workspace:Raycast(cameraOrigin, rayDirection, raycastParams)

			if rayResult then
				local hitDistance = (rayResult.Position - cameraOrigin).Magnitude
				local safeDistance = math.max(0.5, hitDistance - CONFIG.Collision.CameraRadius)
				actualCameraPosition = cameraOrigin + (rayDirection.Unit * safeDistance)
			end
		end
	end

	-- 8. カメラのCFrameを設定
	camera.CFrame = CFrame.new(actualCameraPosition, actualCameraPosition + rotationCFrame.LookVector)
end

-- カメラ優先度直後で実行
RunService:BindToRenderStep("CustomCameraController", Enum.RenderPriority.Camera.Value + 1, updateCamera)

-- キャラクター初期化・リスポーン処理（デフォルトで melee を適用）
local function initCharacter(character: Model)
	if LocalPlayer:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
	local rootPart = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if humanoid and rootPart and LocalPlayer.Character == character then
		task.wait(0.05)
		State.IsAiming = false
		State.SmiteLockedFocusY = nil
		State.WasSmiting = false
		local targetMode: CameraMode = if State.ActiveMode == "range" then "range" else "melee"
		State.ActiveMode = nil
		setCameraMode(targetMode, true)
	end
end

if LocalPlayer.Character then
	task.spawn(initCharacter, LocalPlayer.Character)
end

LocalPlayer.CharacterAdded:Connect(initCharacter)

LocalPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(function()
	if LocalPlayer:GetAttribute("IsLoggedIn") == true then
		if LocalPlayer.Character then
			task.spawn(initCharacter, LocalPlayer.Character)
		end
	else
		setCrosshairVisible(false)
	end
end)

--------------------------------------------------------------------------------
-- 外部アクセス用 API
--------------------------------------------------------------------------------
local function setTouchAiming(aiming: boolean)
	if aiming then
		if not isCameraControlAllowed() then
			return
		end
		if State.ActiveMode == "range" then
			State.IsAiming = true
			setCameraMode("sniper")
		end
	else
		if State.IsAiming or State.ActiveMode == "sniper" then
			State.IsAiming = false
			if State.ActiveMode == "sniper" then
				setCameraMode("range")
			end
		end
	end
end

CameraControllerAPI.SetMode = setCameraMode
CameraControllerAPI.SetCrosshairVisible = setCrosshairVisible
CameraControllerAPI.AddRecoil = addRecoil
CameraControllerAPI.SetTouchAiming = setTouchAiming
CameraControllerAPI.AddTouchLookDelta = addTouchLookDelta

_G.CameraController = CameraControllerAPI
shared.CameraController = CameraControllerAPI

return CameraControllerAPI
