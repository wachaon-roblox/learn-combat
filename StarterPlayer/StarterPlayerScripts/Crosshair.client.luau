--!strict
--[[
	Crosshair.client.luau

	【機能概要】
	- 画面中央に配置される高精度ベクター型クロスヘア
	- 中央ドット + 4分割の円弧（サークルブラケット）
	- 色: マゼンタ (Color3.fromRGB(255, 0, 255))
	- 縁取り: 黒 (Color3.fromRGB(0, 0, 0))
	- ログイン完了後 (IsLoggedIn == true) に CameraController から表示制御
	- ホットキー（[ と ]）でゲーム中にサイズ調整可能
]]

-- サービスの取得
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- 定数
local CONFIG = {
	Size = 56,

	Color = Color3.fromRGB(255, 0, 255), -- マゼンタ
	OutlineColor = Color3.fromRGB(0, 0, 0), -- 黒の縁取り

	OutlineThickness = 1.5,
	ArcThickness = 3.5,
	DotSize = 5.0,

	RadiusRatio = 0.42,
	GapAngle = 36,
	SegmentsPerArc = 12,

	Visible = true,

	EnableHotkeys = true,
	SizeStep = 4,
	MinSize = 24,
	MaxSize = 120,
}

-- ファイル内の変数
local Crosshair = {}
local screenGui = Instance.new("ScreenGui")
local crosshairFrame = Instance.new("Frame")

--------------------------------------------------------------------------------
-- UIの初期化
--------------------------------------------------------------------------------
screenGui.Name = "CrosshairGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true -- TopBarの影響を受けず画面中央に正確に配置
screenGui.DisplayOrder = 100
screenGui.Parent = PlayerGui

crosshairFrame.Name = "CrosshairContainer"
crosshairFrame.AnchorPoint = Vector2.new(0.5, 0.5)
crosshairFrame.Position = UDim2.fromScale(0.5, 0.5)
crosshairFrame.BackgroundTransparency = 1
crosshairFrame.Visible = (LocalPlayer:GetAttribute("IsLoggedIn") == true) and CONFIG.Visible
crosshairFrame.Parent = screenGui

--------------------------------------------------------------------------------
-- クロスヘア再描画関数
--------------------------------------------------------------------------------

local function renderCrosshair()
	crosshairFrame:ClearAllChildren()

	local currentSize = CONFIG.Size
	crosshairFrame.Size = UDim2.fromOffset(currentSize, currentSize)

	local radius = currentSize * CONFIG.RadiusRatio
	local arcSpan = (360 - (CONFIG.GapAngle * 4)) / 4

	local outlineFolder = Instance.new("Folder")
	outlineFolder.Name = "OutlineLayer"
	outlineFolder.Parent = crosshairFrame

	local fillFolder = Instance.new("Folder")
	fillFolder.Name = "FillLayer"
	fillFolder.Parent = crosshairFrame

	-- 4つの円弧の中心角度（右上:45°, 右下:135°, 左下:225°, 左上:315°）
	local arcCenters = { 45, 135, 225, 315 }

	for _, centerDeg in ipairs(arcCenters) do
		local startDeg = centerDeg - (arcSpan / 2)
		local endDeg = centerDeg + (arcSpan / 2)
		local stepDeg = (endDeg - startDeg) / (CONFIG.SegmentsPerArc - 1)

		local stepRad = math.rad(stepDeg)
		local segmentLength = (radius * stepRad) * 1.35

		for i = 0, CONFIG.SegmentsPerArc - 1 do
			local currentDeg = startDeg + (i * stepDeg)
			local rad = math.rad(currentDeg)

			local posX = math.cos(rad) * radius
			local posY = math.sin(rad) * radius

			-- 1. 黒の縁取りセグメント（背面）
			local outlineSeg = Instance.new("Frame")
			outlineSeg.AnchorPoint = Vector2.new(0.5, 0.5)
			outlineSeg.Position = UDim2.new(0.5, posX, 0.5, posY)
			outlineSeg.Size = UDim2.fromOffset(
				segmentLength + (CONFIG.OutlineThickness * 2),
				CONFIG.ArcThickness + (CONFIG.OutlineThickness * 2)
			)
			outlineSeg.Rotation = currentDeg + 90
			outlineSeg.BackgroundColor3 = CONFIG.OutlineColor
			outlineSeg.BorderSizePixel = 0

			local outlineCorner = Instance.new("UICorner")
			outlineCorner.CornerRadius = UDim.new(1, 0)
			outlineCorner.Parent = outlineSeg
			outlineSeg.Parent = outlineFolder

			-- 2. マゼンタの塗りセグメント（前面）
			local fillSeg = Instance.new("Frame")
			fillSeg.AnchorPoint = Vector2.new(0.5, 0.5)
			fillSeg.Position = UDim2.new(0.5, posX, 0.5, posY)
			fillSeg.Size = UDim2.fromOffset(segmentLength, CONFIG.ArcThickness)
			fillSeg.Rotation = currentDeg + 90
			fillSeg.BackgroundColor3 = CONFIG.Color
			fillSeg.BorderSizePixel = 0

			local fillCorner = Instance.new("UICorner")
			fillCorner.CornerRadius = UDim.new(1, 0)
			fillCorner.Parent = fillSeg
			fillSeg.Parent = fillFolder
		end
	end

	-- 3. 中央ドットの描画
	local dotOutline = Instance.new("Frame")
	dotOutline.Name = "CenterDotOutline"
	dotOutline.AnchorPoint = Vector2.new(0.5, 0.5)
	dotOutline.Position = UDim2.fromScale(0.5, 0.5)
	local outlineDotSize = CONFIG.DotSize + (CONFIG.OutlineThickness * 2)
	dotOutline.Size = UDim2.fromOffset(outlineDotSize, outlineDotSize)
	dotOutline.BackgroundColor3 = CONFIG.OutlineColor
	dotOutline.BorderSizePixel = 0

	local dotOutlineCorner = Instance.new("UICorner")
	dotOutlineCorner.CornerRadius = UDim.new(1, 0)
	dotOutlineCorner.Parent = dotOutline
	dotOutline.Parent = outlineFolder

	local dotFill = Instance.new("Frame")
	dotFill.Name = "CenterDotFill"
	dotFill.AnchorPoint = Vector2.new(0.5, 0.5)
	dotFill.Position = UDim2.fromScale(0.5, 0.5)
	dotFill.Size = UDim2.fromOffset(CONFIG.DotSize, CONFIG.DotSize)
	dotFill.BackgroundColor3 = CONFIG.Color
	dotFill.BorderSizePixel = 0

	local dotFillCorner = Instance.new("UICorner")
	dotFillCorner.CornerRadius = UDim.new(1, 0)
	dotFillCorner.Parent = dotFill
	dotFill.Parent = fillFolder
end

--------------------------------------------------------------------------------
-- API・操作関数
--------------------------------------------------------------------------------

function Crosshair:SetSize(newSize: number)
	CONFIG.Size = math.clamp(newSize, CONFIG.MinSize, CONFIG.MaxSize)
	renderCrosshair()
end

function Crosshair:SetColor(color: Color3, outlineColor: Color3?)
	CONFIG.Color = color
	if outlineColor then
		CONFIG.OutlineColor = outlineColor
	end
	renderCrosshair()
end

function Crosshair:SetVisible(visible: boolean)
	CONFIG.Visible = visible
	crosshairFrame.Visible = visible
end

renderCrosshair()

_G.Crosshair = Crosshair
shared.Crosshair = Crosshair

--------------------------------------------------------------------------------
-- ホットキー（キーボードの [ と ] でサイズ微調整）
--------------------------------------------------------------------------------
if CONFIG.EnableHotkeys then
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or LocalPlayer:GetAttribute("IsLoggedIn") ~= true then
			return
		end

		if input.KeyCode == Enum.KeyCode.LeftBracket then
			Crosshair:SetSize(CONFIG.Size - CONFIG.SizeStep)
		elseif input.KeyCode == Enum.KeyCode.RightBracket then
			Crosshair:SetSize(CONFIG.Size + CONFIG.SizeStep)
		end
	end)
end

return Crosshair
