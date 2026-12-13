--!strict
-- ゲーム参加（ログイン完了）後、常にシフトロック状態とキャラクター追従カメラを維持するクライアント処理

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- Roblox 標準シフトロックと同じ右肩越しオフセット
local SHIFT_LOCK_OFFSET = Vector3.new(1.75, 0, 0)
local FIRST_PERSON_THRESHOLD = 1.2
local OFFSET_LERP_SPEED = 18

local currentCharacter: Model? = nil
local currentHumanoid: Humanoid? = nil
local currentRootPart: BasePart? = nil
local currentHead: BasePart? = nil

local function createCrosshairGui(): (ScreenGui, Frame)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "ShiftLockCrosshairGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 5

	local container = Instance.new("Frame")
	container.Name = "Crosshair"
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Position = UDim2.fromScale(0.5, 0.5)
	container.Size = UDim2.fromOffset(18, 18)
	container.BackgroundTransparency = 1
	container.Visible = false
	container.Parent = screenGui

	local outerRing = Instance.new("Frame")
	outerRing.Name = "OuterRing"
	outerRing.AnchorPoint = Vector2.new(0.5, 0.5)
	outerRing.Position = UDim2.fromScale(0.5, 0.5)
	outerRing.Size = UDim2.fromOffset(16, 16)
	outerRing.BackgroundTransparency = 1
	outerRing.Parent = container

	local outerCorner = Instance.new("UICorner")
	outerCorner.CornerRadius = UDim.new(1, 0)
	outerCorner.Parent = outerRing

	local outerStroke = Instance.new("UIStroke")
	outerStroke.Color = Color3.fromRGB(255, 255, 255)
	outerStroke.Thickness = 1.8
	outerStroke.Transparency = 0.1
	outerStroke.Parent = outerRing

	local centerDot = Instance.new("Frame")
	centerDot.Name = "CenterDot"
	centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
	centerDot.Position = UDim2.fromScale(0.5, 0.5)
	centerDot.Size = UDim2.fromOffset(4, 4)
	centerDot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	centerDot.BorderSizePixel = 0
	centerDot.Parent = container

	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = centerDot

	local dotStroke = Instance.new("UIStroke")
	dotStroke.Color = Color3.fromRGB(0, 0, 0)
	dotStroke.Thickness = 1
	dotStroke.Transparency = 0.35
	dotStroke.Parent = centerDot

	screenGui.Parent = playerGui
	return screenGui, container
end

local _, crosshairContainer = createCrosshairGui()

local function bindCharacter(character: Model)
	currentCharacter = character
	currentHumanoid = nil
	currentRootPart = nil
	currentHead = nil

	local humanoid = character:WaitForChild("Humanoid", 10)
	local rootPart = character:WaitForChild("HumanoidRootPart", 10)
	local head = character:FindFirstChild("Head")

	if currentCharacter ~= character then
		return
	end

	if humanoid and humanoid:IsA("Humanoid") then
		currentHumanoid = humanoid
	end
	if rootPart and rootPart:IsA("BasePart") then
		currentRootPart = rootPart
	end
	if head and head:IsA("BasePart") then
		currentHead = head
	end
end

if localPlayer.Character then
	task.spawn(bindCharacter, localPlayer.Character)
end

localPlayer.CharacterAdded:Connect(bindCharacter)

localPlayer.CharacterRemoving:Connect(function(character: Model)
	if currentCharacter == character then
		currentCharacter = nil
		currentHumanoid = nil
		currentRootPart = nil
		currentHead = nil
	end
end)

local function shouldEnableShiftLock(): boolean
	if localPlayer:GetAttribute("IsLoggedIn") ~= true then
		return false
	end
	if localPlayer:GetAttribute("ShiftLockPaused") == true then
		return false
	end
	if GuiService.MenuIsOpen then
		return false
	end
	if not currentCharacter or not currentHumanoid or not currentRootPart then
		return false
	end
	return true
end

RunService:BindToRenderStep("AlwaysShiftLock", Enum.RenderPriority.Character.Value + 1, function(dt: number)
	local active = shouldEnableShiftLock()

	if not active then
		crosshairContainer.Visible = false
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		if not UserInputService.MouseIconEnabled then
			UserInputService.MouseIconEnabled = true
		end
		if currentHumanoid then
			currentHumanoid.AutoRotate = true
			currentHumanoid.CameraOffset = currentHumanoid.CameraOffset:Lerp(
				Vector3.zero,
				math.clamp(dt * OFFSET_LERP_SPEED, 0, 1)
			)
		end
		return
	end

	local camera = workspace.CurrentCamera
	local humanoid = currentHumanoid
	local rootPart = currentRootPart
	if not camera or not humanoid or not rootPart then
		return
	end

	-- ログイン済みでカメラが通常追従（Custom / Humanoid）になっていない場合は自動で復旧する
	if camera.CameraType ~= Enum.CameraType.Custom then
		camera.CameraType = Enum.CameraType.Custom
	end
	if camera.CameraSubject ~= humanoid then
		camera.CameraSubject = humanoid
	end

	-- マウスを画面中央に固定し、クロスヘアを表示する
	UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
	UserInputService.MouseIconEnabled = false
	crosshairContainer.Visible = true

	-- 一人称ズーム時はオフセットを 0 に、三人称時は右肩越しオフセットを適用する
	local referencePos = if currentHead then currentHead.Position else rootPart.Position
	local cameraDistance = (camera.CFrame.Position - referencePos).Magnitude
	local targetOffset = if cameraDistance < FIRST_PERSON_THRESHOLD then Vector3.zero else SHIFT_LOCK_OFFSET
	humanoid.CameraOffset = humanoid.CameraOffset:Lerp(targetOffset, math.clamp(dt * OFFSET_LERP_SPEED, 0, 1))

	-- 生存中かつ着席・PlatformStand していないときのみ、カメラの水平方向へキャラクターを向ける
	if humanoid.Health > 0 and not humanoid.Sit and not humanoid.PlatformStand then
		humanoid.AutoRotate = false
		local lookVector = camera.CFrame.LookVector
		local horizontalLook = Vector3.new(lookVector.X, 0, lookVector.Z)
		if horizontalLook.Magnitude > 1e-4 then
			local position = rootPart.Position
			rootPart.CFrame = CFrame.lookAt(position, position + horizontalLook)
		end
	else
		humanoid.AutoRotate = true
	end
end)
