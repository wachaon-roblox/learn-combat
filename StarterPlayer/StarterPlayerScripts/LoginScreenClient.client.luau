--!strict
-- タイトル／ログイン画面を表示し、ログイン後に自身のアバターでゲームへ遷移するクライアント処理

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local requestLoginEvent = remotesFolder:WaitForChild("RequestLogin") :: RemoteEvent

local isLoggingIn = false
local hasEnteredGame = false
local loginGui: ScreenGui? = nil
local cameraLockConn: RBXScriptConnection? = nil

local function stopLobbyCamera()
	if cameraLockConn then
		cameraLockConn:Disconnect()
		cameraLockConn = nil
	end
end

local function restorePlayerCamera(character: Model)
	stopLobbyCamera()

	local function applyCameraToCharacter()
		if localPlayer.Character ~= character or not character.Parent then
			return
		end
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		camera.CameraType = Enum.CameraType.Custom
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end

	-- まず即時設定し、Humanoid の生成待ち・次フレームでも念押し適用して CameraModule との競合を防ぐ
	applyCameraToCharacter()
	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			applyCameraToCharacter()
		end
		task.defer(applyCameraToCharacter)
		task.delay(0.15, applyCameraToCharacter)
	end)
end

-- 既にログイン済みの場合はログイン画面を出さずカメラだけ確実に復元する
if localPlayer:GetAttribute("IsLoggedIn") == true then
	hasEnteredGame = true
	if localPlayer.Character then
		restorePlayerCamera(localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(restorePlayerCamera)
	return
end

local function getLobbyCameraCFrame(): CFrame
	local spawnLocation = workspace:FindFirstChildOfClass("SpawnLocation")
	local focusPos = if spawnLocation then spawnLocation.Position + Vector3.new(0, 3, 0) else Vector3.new(0, 3, 0)
	local camPos = focusPos + Vector3.new(0, 12, 26)
	return CFrame.lookAt(camPos, focusPos)
end

local function startLobbyCamera()
	local targetCFrame = getLobbyCameraCFrame()
	stopLobbyCamera()

	-- ログイン完了までロビーカメラを維持する（ログイン完了を検知したら自動停止）
	cameraLockConn = RunService.RenderStepped:Connect(function()
		if hasEnteredGame or localPlayer:GetAttribute("IsLoggedIn") == true then
			stopLobbyCamera()
			return
		end
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		camera.CFrame = targetCFrame
	end)
end

local function createLoginGui(): (ScreenGui, TextButton, TextLabel, Frame)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "LoginScreenGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 10

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(14, 18, 28)
	backdrop.BackgroundTransparency = 0.25
	backdrop.BorderSizePixel = 0
	backdrop.Parent = screenGui

	local backdropGradient = Instance.new("UIGradient")
	backdropGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(10, 14, 24)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(24, 32, 52)),
	})
	backdropGradient.Rotation = 90
	backdropGradient.Parent = backdrop

	local card = Instance.new("Frame")
	card.Name = "LoginCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(380, 420)
	card.BackgroundColor3 = Color3.fromRGB(22, 28, 42)
	card.BackgroundTransparency = 0.05
	card.BorderSizePixel = 0
	card.Parent = backdrop

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 16)
	cardCorner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = Color3.fromRGB(72, 92, 136)
	cardStroke.Thickness = 1.5
	cardStroke.Transparency = 0.35
	cardStroke.Parent = card

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 28)
	padding.PaddingBottom = UDim.new(0, 24)
	padding.PaddingLeft = UDim.new(0, 28)
	padding.PaddingRight = UDim.new(0, 28)
	padding.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 14)
	layout.Parent = card

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.LayoutOrder = 1
	titleLabel.Size = UDim2.new(1, 0, 0, 38)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Text = "LEARN COMBAT"
	titleLabel.TextColor3 = Color3.fromRGB(244, 247, 255)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 28
	titleLabel.Parent = card

	local subtitleLabel = Instance.new("TextLabel")
	subtitleLabel.Name = "SubtitleLabel"
	subtitleLabel.LayoutOrder = 2
	subtitleLabel.Size = UDim2.new(1, 0, 0, 20)
	subtitleLabel.BackgroundTransparency = 1
	subtitleLabel.Text = "自身のアバターでゲームに入ります"
	subtitleLabel.TextColor3 = Color3.fromRGB(168, 182, 210)
	subtitleLabel.Font = Enum.Font.Gotham
	subtitleLabel.TextSize = 14
	subtitleLabel.Parent = card

	local avatarFrame = Instance.new("Frame")
	avatarFrame.Name = "AvatarFrame"
	avatarFrame.LayoutOrder = 3
	avatarFrame.Size = UDim2.fromOffset(132, 132)
	avatarFrame.BackgroundColor3 = Color3.fromRGB(32, 42, 64)
	avatarFrame.BorderSizePixel = 0
	avatarFrame.Parent = card

	local avatarCorner = Instance.new("UICorner")
	avatarCorner.CornerRadius = UDim.new(1, 0)
	avatarCorner.Parent = avatarFrame

	local avatarStroke = Instance.new("UIStroke")
	avatarStroke.Color = Color3.fromRGB(98, 154, 255)
	avatarStroke.Thickness = 2
	avatarStroke.Parent = avatarFrame

	local avatarImage = Instance.new("ImageLabel")
	avatarImage.Name = "AvatarImage"
	avatarImage.Size = UDim2.fromScale(1, 1)
	avatarImage.BackgroundTransparency = 1
	avatarImage.Image = ""
	avatarImage.Parent = avatarFrame

	local avatarImageCorner = Instance.new("UICorner")
	avatarImageCorner.CornerRadius = UDim.new(1, 0)
	avatarImageCorner.Parent = avatarImage

	task.spawn(function()
		if localPlayer.UserId <= 0 then
			return
		end
		local ok, content = pcall(function()
			return Players:GetUserThumbnailAsync(
				localPlayer.UserId,
				Enum.ThumbnailType.AvatarBust,
				Enum.ThumbnailSize.Size420x420
			)
		end)
		if ok and typeof(content) == "string" and avatarImage.Parent then
			avatarImage.Image = content
		end
	end)

	local playerNameLabel = Instance.new("TextLabel")
	playerNameLabel.Name = "PlayerNameLabel"
	playerNameLabel.LayoutOrder = 4
	playerNameLabel.Size = UDim2.new(1, 0, 0, 36)
	playerNameLabel.BackgroundTransparency = 1
	playerNameLabel.Text = string.format("%s\n@%s", localPlayer.DisplayName, localPlayer.Name)
	playerNameLabel.TextColor3 = Color3.fromRGB(230, 236, 248)
	playerNameLabel.Font = Enum.Font.GothamMedium
	playerNameLabel.TextSize = 15
	playerNameLabel.TextYAlignment = Enum.TextYAlignment.Center
	playerNameLabel.Parent = card

	local loginButton = Instance.new("TextButton")
	loginButton.Name = "LoginButton"
	loginButton.LayoutOrder = 5
	loginButton.Size = UDim2.new(1, 0, 0, 48)
	loginButton.BackgroundColor3 = Color3.fromRGB(56, 128, 255)
	loginButton.AutoButtonColor = false
	loginButton.BorderSizePixel = 0
	loginButton.Text = "ログインしてゲームに入る"
	loginButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	loginButton.Font = Enum.Font.GothamBold
	loginButton.TextSize = 16
	loginButton.Parent = card

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 10)
	buttonCorner.Parent = loginButton

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "StatusLabel"
	statusLabel.LayoutOrder = 6
	statusLabel.Size = UDim2.new(1, 0, 0, 20)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Text = ""
	statusLabel.TextColor3 = Color3.fromRGB(160, 196, 255)
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.TextSize = 13
	statusLabel.Parent = card

	local defaultButtonColor = Color3.fromRGB(56, 128, 255)
	local hoverButtonColor = Color3.fromRGB(78, 146, 255)
	local loadingButtonColor = Color3.fromRGB(70, 86, 118)

	loginButton.MouseEnter:Connect(function()
		if not isLoggingIn then
			TweenService:Create(loginButton, TweenInfo.new(0.15), { BackgroundColor3 = hoverButtonColor }):Play()
		end
	end)

	loginButton.MouseLeave:Connect(function()
		if not isLoggingIn then
			TweenService:Create(loginButton, TweenInfo.new(0.15), { BackgroundColor3 = defaultButtonColor }):Play()
		end
	end)

	loginButton.Activated:Connect(function()
		if isLoggingIn then
			return
		end
		isLoggingIn = true
		loginButton.Active = false
		loginButton.Text = "ログイン中..."
		TweenService:Create(loginButton, TweenInfo.new(0.15), { BackgroundColor3 = loadingButtonColor }):Play()
		statusLabel.Text = "アバターを読み込んでいます..."
		requestLoginEvent:FireServer()
	end)

	screenGui.Parent = playerGui
	return screenGui, loginButton, statusLabel, backdrop
end

startLobbyCamera()
local gui, _, _, backdrop = createLoginGui()
loginGui = gui

local function enterGameWithCharacter(character: Model)
	if localPlayer:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	-- リスポーン時も含めて毎回カメラをプレイヤーの Humanoid に追従させる
	restorePlayerCamera(character)

	if hasEnteredGame then
		return
	end
	hasEnteredGame = true

	if loginGui and loginGui.Parent then
		local fadeOut = TweenService:Create(backdrop, TweenInfo.new(0.3), { BackgroundTransparency = 1 })
		fadeOut:Play()
		fadeOut.Completed:Once(function()
			if loginGui then
				loginGui:Destroy()
				loginGui = nil
			end
		end)
	end
end

localPlayer.CharacterAdded:Connect(enterGameWithCharacter)

localPlayer:GetAttributeChangedSignal("IsLoggedIn"):Connect(function()
	if localPlayer:GetAttribute("IsLoggedIn") == true then
		stopLobbyCamera()
		if localPlayer.Character then
			enterGameWithCharacter(localPlayer.Character)
		end
	end
end)
