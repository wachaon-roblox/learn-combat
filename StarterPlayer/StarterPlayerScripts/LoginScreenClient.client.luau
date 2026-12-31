--!strict
-- タイトル／ログイン画面を表示し、ログイン後に自身のアバターでゲームへ遷移するクライアント処理

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

-- 親オブジェクト経由の取得
local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))
local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local requestLoginEvent = remotesFolder:WaitForChild("RequestLogin") :: RemoteEvent

-- 型定義
type SkillOption = {
	id: string,
	displayName: string,
	shortCode: string,
	accentColor: Color3,
}

type SkillButtonEntry = {
	option: SkillOption,
	button: TextButton,
	stroke: UIStroke,
	slotBadge: TextLabel,
	accentBar: Frame,
	titleLabel: TextLabel,
	codeLabel: TextLabel,
}

-- 定数
local MAX_SELECTED_SKILLS = 2
local SKILL_OPTIONS: { SkillOption } = {
	{
		id = "SlashSkill",
		displayName = "スラッシュ",
		shortCode = "SLASH",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.SlashSkill,
	},
	{
		id = "Tackle",
		displayName = "タックル",
		shortCode = "TACKLE",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.Tackle,
	},
	{
		id = "BodySlam",
		displayName = "ボディスラム",
		shortCode = "SLAM",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.BodySlam,
	},
	{
		id = "Blow",
		displayName = "ブロウ",
		shortCode = "BLOW",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.Blow,
	},
	{
		id = "Smite",
		displayName = "スマイト",
		shortCode = "SMITE",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.Smite,
	},
	{
		id = "Ichimonji",
		displayName = "一文字斬り",
		shortCode = "ICHIMONJI",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.Ichimonji,
	},
	{
		id = "Stab",
		displayName = "スタブ",
		shortCode = "STAB",
		accentColor = CombatConfig.SKILL_GAUGE_COLORS.Stab,
	},
}

-- ファイル内の変数
local isLoggingIn = false
local hasEnteredGame = false
local loginGui: ScreenGui? = nil
local loginBackdrop: Frame? = nil
local cameraLockConn: RBXScriptConnection? = nil
local selectedSkills: { string } = {}

local function stopLobbyCamera()
	if cameraLockConn then
		cameraLockConn:Disconnect()
		cameraLockConn = nil
	end
end

local function restorePlayerCamera(_character: Model)
	-- ログイン後のカメラ制御は CameraController に引き継ぐため、ロビーカメラのロックのみ解除する
	stopLobbyCamera()
end

-- 既にログイン済みの場合はログイン画面を出さずロビーカメラのロックのみ解除する（通常カメラ制御は CameraController 側で実施）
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

local function createLoginGui(): (ScreenGui, Frame)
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
	card.Size = UDim2.fromOffset(468, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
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
	padding.PaddingTop = UDim.new(0, 22)
	padding.PaddingBottom = UDim.new(0, 20)
	padding.PaddingLeft = UDim.new(0, 24)
	padding.PaddingRight = UDim.new(0, 24)
	padding.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 10)
	layout.Parent = card

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.LayoutOrder = 1
	titleLabel.Size = UDim2.new(1, 0, 0, 34)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Text = "LEARN COMBAT"
	titleLabel.TextColor3 = Color3.fromRGB(244, 247, 255)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 26
	titleLabel.Parent = card

	local subtitleLabel = Instance.new("TextLabel")
	subtitleLabel.Name = "SubtitleLabel"
	subtitleLabel.LayoutOrder = 2
	subtitleLabel.Size = UDim2.new(1, 0, 0, 18)
	subtitleLabel.BackgroundTransparency = 1
	subtitleLabel.Text = "自身のアバターでゲームに入ります"
	subtitleLabel.TextColor3 = Color3.fromRGB(168, 182, 210)
	subtitleLabel.Font = Enum.Font.Gotham
	subtitleLabel.TextSize = 13
	subtitleLabel.Parent = card

	local avatarFrame = Instance.new("Frame")
	avatarFrame.Name = "AvatarFrame"
	avatarFrame.LayoutOrder = 3
	avatarFrame.Size = UDim2.fromOffset(96, 96)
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
	playerNameLabel.Size = UDim2.new(1, 0, 0, 32)
	playerNameLabel.BackgroundTransparency = 1
	playerNameLabel.Text = string.format("%s\n@%s", localPlayer.DisplayName, localPlayer.Name)
	playerNameLabel.TextColor3 = Color3.fromRGB(230, 236, 248)
	playerNameLabel.Font = Enum.Font.GothamMedium
	playerNameLabel.TextSize = 14
	playerNameLabel.TextYAlignment = Enum.TextYAlignment.Center
	playerNameLabel.Parent = card

	local loginButton = Instance.new("TextButton")
	loginButton.Name = "LoginButton"
	loginButton.LayoutOrder = 5
	loginButton.Size = UDim2.new(1, 0, 0, 44)
	loginButton.BackgroundColor3 = Color3.fromRGB(56, 128, 255)
	loginButton.AutoButtonColor = false
	loginButton.BorderSizePixel = 0
	loginButton.Text = "ログインしてゲームに入る"
	loginButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	loginButton.Font = Enum.Font.GothamBold
	loginButton.TextSize = 15
	loginButton.Parent = card

	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 10)
	buttonCorner.Parent = loginButton

	local skillSection = Instance.new("Frame")
	skillSection.Name = "SkillSelectionSection"
	skillSection.LayoutOrder = 6
	skillSection.Size = UDim2.new(1, 0, 0, 0)
	skillSection.AutomaticSize = Enum.AutomaticSize.Y
	skillSection.BackgroundTransparency = 1
	skillSection.Parent = card

	local skillSectionLayout = Instance.new("UIListLayout")
	skillSectionLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	skillSectionLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	skillSectionLayout.SortOrder = Enum.SortOrder.LayoutOrder
	skillSectionLayout.Padding = UDim.new(0, 8)
	skillSectionLayout.Parent = skillSection

	local skillHintLabel = Instance.new("TextLabel")
	skillHintLabel.Name = "SkillHintLabel"
	skillHintLabel.LayoutOrder = 1
	skillHintLabel.Size = UDim2.new(1, 0, 0, 18)
	skillHintLabel.BackgroundTransparency = 1
	skillHintLabel.Text = "この中からスキルを最大2つ選べます"
	skillHintLabel.TextColor3 = Color3.fromRGB(190, 206, 234)
	skillHintLabel.Font = Enum.Font.GothamMedium
	skillHintLabel.TextSize = 13
	skillHintLabel.Parent = skillSection

	local skillGrid = Instance.new("Frame")
	skillGrid.Name = "SkillGrid"
	skillGrid.LayoutOrder = 2
	skillGrid.Size = UDim2.new(1, 0, 0, 0)
	skillGrid.AutomaticSize = Enum.AutomaticSize.Y
	skillGrid.BackgroundTransparency = 1
	skillGrid.Parent = skillSection

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.32, 0, 0, 44)
	gridLayout.CellPadding = UDim2.new(0.02, 0, 0, 8)
	gridLayout.FillDirection = Enum.FillDirection.Horizontal
	gridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = skillGrid

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "StatusLabel"
	statusLabel.LayoutOrder = 7
	statusLabel.Size = UDim2.new(1, 0, 0, 18)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Text = ""
	statusLabel.TextColor3 = Color3.fromRGB(160, 196, 255)
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.TextSize = 12
	statusLabel.Parent = card

	local defaultButtonColor = Color3.fromRGB(56, 128, 255)
	local hoverButtonColor = Color3.fromRGB(78, 146, 255)
	local loadingButtonColor = Color3.fromRGB(70, 86, 118)
	local skillIdleBgColor = Color3.fromRGB(30, 38, 56)
	local skillHoverBgColor = Color3.fromRGB(40, 50, 74)
	local skillSelectedBgColor = Color3.fromRGB(42, 56, 84)
	local skillIdleStrokeColor = Color3.fromRGB(74, 90, 124)

	local skillEntries: { SkillButtonEntry } = {}

	local function getSelectedSlotIndex(skillId: string): number?
		for i, id in ipairs(selectedSkills) do
			if id == skillId then
				return i
			end
		end
		return nil
	end

	local function refreshSkillButtons()
		for _, entry in ipairs(skillEntries) do
			local slotIndex = getSelectedSlotIndex(entry.option.id)
			if slotIndex then
				entry.button.BackgroundColor3 = skillSelectedBgColor
				entry.stroke.Color = entry.option.accentColor
				entry.stroke.Thickness = 2
				entry.stroke.Transparency = 0
				entry.accentBar.BackgroundTransparency = 0
				entry.slotBadge.Visible = true
				entry.slotBadge.Text = if slotIndex == 1 then "E" else "R"
				entry.slotBadge.BackgroundColor3 = entry.option.accentColor
				entry.titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
				entry.codeLabel.TextColor3 = entry.option.accentColor
			else
				entry.button.BackgroundColor3 = skillIdleBgColor
				entry.stroke.Color = skillIdleStrokeColor
				entry.stroke.Thickness = 1
				entry.stroke.Transparency = 0.25
				entry.accentBar.BackgroundTransparency = 0.35
				entry.slotBadge.Visible = false
				entry.titleLabel.TextColor3 = Color3.fromRGB(224, 232, 248)
				entry.codeLabel.TextColor3 = Color3.fromRGB(148, 164, 194)
			end
			entry.button.Active = not isLoggingIn
		end

		if not isLoggingIn then
			if #selectedSkills == 0 then
				skillHintLabel.Text = "この中からスキルを最大2つ選べます"
			else
				skillHintLabel.Text = string.format("この中からスキルを最大2つ選べます (%d/2)", #selectedSkills)
			end
		end
	end

	local function submitLogin()
		if isLoggingIn then
			return
		end
		isLoggingIn = true
		loginButton.Active = false
		loginButton.Text = "ログイン中..."
		TweenService:Create(loginButton, TweenInfo.new(0.15), { BackgroundColor3 = loadingButtonColor }):Play()
		if #selectedSkills >= MAX_SELECTED_SKILLS then
			statusLabel.Text = "選択したスキルでアバターを読み込んでいます..."
		else
			statusLabel.Text = "不足スキルをランダム決定して読み込んでいます..."
		end
		refreshSkillButtons()
		requestLoginEvent:FireServer(table.clone(selectedSkills))
	end

	for index, option in ipairs(SKILL_OPTIONS) do
		local btn = Instance.new("TextButton")
		btn.Name = "SkillButton_" .. option.id
		btn.LayoutOrder = index
		btn.BackgroundColor3 = skillIdleBgColor
		btn.AutoButtonColor = false
		btn.BorderSizePixel = 0
		btn.Text = ""
		btn.Parent = skillGrid

		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 8)
		btnCorner.Parent = btn

		local btnStroke = Instance.new("UIStroke")
		btnStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		btnStroke.Color = skillIdleStrokeColor
		btnStroke.Thickness = 1
		btnStroke.Transparency = 0.25
		btnStroke.Parent = btn

		local accentBar = Instance.new("Frame")
		accentBar.Name = "AccentBar"
		accentBar.Position = UDim2.new(0, 0, 0, 6)
		accentBar.Size = UDim2.new(0, 3, 1, -12)
		accentBar.BackgroundColor3 = option.accentColor
		accentBar.BackgroundTransparency = 0.35
		accentBar.BorderSizePixel = 0
		accentBar.Parent = btn

		local accentCorner = Instance.new("UICorner")
		accentCorner.CornerRadius = UDim.new(1, 0)
		accentCorner.Parent = accentBar

		local skillTitle = Instance.new("TextLabel")
		skillTitle.Name = "TitleLabel"
		skillTitle.Position = UDim2.new(0, 9, 0, 5)
		skillTitle.Size = UDim2.new(1, -30, 0, 18)
		skillTitle.BackgroundTransparency = 1
		skillTitle.Font = Enum.Font.GothamBold
		skillTitle.TextSize = 12
		skillTitle.TextXAlignment = Enum.TextXAlignment.Left
		skillTitle.TextTruncate = Enum.TextTruncate.AtEnd
		skillTitle.Text = option.displayName
		skillTitle.TextColor3 = Color3.fromRGB(224, 232, 248)
		skillTitle.Parent = btn

		local skillCode = Instance.new("TextLabel")
		skillCode.Name = "CodeLabel"
		skillCode.Position = UDim2.new(0, 9, 0, 23)
		skillCode.Size = UDim2.new(1, -14, 0, 14)
		skillCode.BackgroundTransparency = 1
		skillCode.Font = Enum.Font.RobotoMono
		skillCode.TextSize = 10
		skillCode.TextXAlignment = Enum.TextXAlignment.Left
		skillCode.Text = option.shortCode
		skillCode.TextColor3 = Color3.fromRGB(148, 164, 194)
		skillCode.Parent = btn

		local slotBadge = Instance.new("TextLabel")
		slotBadge.Name = "SlotBadge"
		slotBadge.AnchorPoint = Vector2.new(1, 0)
		slotBadge.Position = UDim2.new(1, -6, 0, 5)
		slotBadge.Size = UDim2.fromOffset(18, 16)
		slotBadge.BackgroundColor3 = option.accentColor
		slotBadge.BorderSizePixel = 0
		slotBadge.Font = Enum.Font.GothamBold
		slotBadge.TextSize = 10
		slotBadge.Text = "E"
		slotBadge.TextColor3 = Color3.fromRGB(16, 20, 28)
		slotBadge.Visible = false
		slotBadge.Parent = btn

		local badgeCorner = Instance.new("UICorner")
		badgeCorner.CornerRadius = UDim.new(0, 4)
		badgeCorner.Parent = slotBadge

		table.insert(skillEntries, {
			option = option,
			button = btn,
			stroke = btnStroke,
			slotBadge = slotBadge,
			accentBar = accentBar,
			titleLabel = skillTitle,
			codeLabel = skillCode,
		})

		btn.MouseEnter:Connect(function()
			if isLoggingIn or getSelectedSlotIndex(option.id) ~= nil then
				return
			end
			TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = skillHoverBgColor }):Play()
		end)

		btn.MouseLeave:Connect(function()
			if isLoggingIn or getSelectedSlotIndex(option.id) ~= nil then
				return
			end
			TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = skillIdleBgColor }):Play()
		end)

		btn.Activated:Connect(function()
			if isLoggingIn then
				return
			end
			local existingIndex = getSelectedSlotIndex(option.id)
			if existingIndex then
				table.remove(selectedSkills, existingIndex)
				refreshSkillButtons()
				return
			end

			if #selectedSkills < MAX_SELECTED_SKILLS then
				table.insert(selectedSkills, option.id)
				refreshSkillButtons()
				if #selectedSkills >= MAX_SELECTED_SKILLS then
					submitLogin()
				end
			end
		end)
	end

	refreshSkillButtons()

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

	loginButton.Activated:Connect(submitLogin)

	screenGui.Parent = playerGui
	return screenGui, backdrop
end

startLobbyCamera()
loginGui, loginBackdrop = createLoginGui()

local function enterGameWithCharacter(character: Model)
	if localPlayer:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	-- リスポーン時も含めてロビーカメラのロックを確実に解除する（通常カメラ制御は CameraController 側で実施）
	restorePlayerCamera(character)

	if hasEnteredGame then
		return
	end
	hasEnteredGame = true

	if loginGui and loginGui.Parent and loginBackdrop then
		local fadeOut = TweenService:Create(loginBackdrop, TweenInfo.new(0.3), { BackgroundTransparency = 1 })
		fadeOut:Play()
		fadeOut.Completed:Once(function()
			if loginGui then
				loginGui:Destroy()
				loginGui = nil
			end
			loginBackdrop = nil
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
