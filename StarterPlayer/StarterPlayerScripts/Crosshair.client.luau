--!strict
--[[
	Crosshair.client.luau

	【機能概要】
	- 画面中央に配置される高精度ベクター型クロスヘア（カメラモード連動）
	- 格闘モード（melee）: 従来の中央ドット + 4分割の円弧（サークルブラケット）を維持
	- 射撃モード（range）／狙撃モード（sniper）:
	  - 中央ドット（4px + 外側1px黒枠）
	  - 矩形領域の4隅を表す L 字コーナーブラケット（4個・本体2px + 外側1px黒枠）
	  - 上下左右の4本の直線バー（本体2px + 外側1px黒枠）
	  - 2レイヤー構造（OutlineLayer背面 / FillLayer前面）で L 字結合部への黒線食い込みを防止
	  - 射撃ごとの動的拡大（ブルーム）＆未射撃時の滑らかな縮小、range ↔ sniper の滑らかな範囲補間
	- 色: マゼンタ (Color3.fromRGB(255, 0, 255)) / 縁取り: 黒 (Color3.fromRGB(0, 0, 0))
	- ホットキー（[ と ]）で格闘モード時のサイズ調整可能
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- 定数
local FRAME_RATE = CombatConfig.FRAME_RATE
local RANGED_CFG = CombatConfig.RANGED_COMBAT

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

-- 型定義
export type CrosshairMode = "melee" | "range" | "sniper"

type CornerBracketRefs = {
	sx: number,
	sy: number,
	outlineH: Frame,
	outlineV: Frame,
	fillH: Frame,
	fillV: Frame,
}

type DirectionBarRefs = {
	axis: "Top" | "Bottom" | "Left" | "Right",
	outline: Frame,
	fill: Frame,
}

type RangedVisualRefs = {
	container: Frame,
	outlineLayer: Frame,
	fillLayer: Frame,
	dotOutline: Frame,
	dotFill: Frame,
	corners: { CornerBracketRefs },
	bars: { DirectionBarRefs },
}

-- ファイル内の変数
local Crosshair = {}
local screenGui = Instance.new("ScreenGui")
local crosshairFrame = Instance.new("Frame")
local meleeGroup = Instance.new("Frame")
local rangedRefs: RangedVisualRefs? = nil
local currentMode: CrosshairMode = "melee"
local currentSpreadHalfPx: number = RANGED_CFG.SPREAD.range.MIN_HALF_PX
local currentMinHalfPx: number = RANGED_CFG.SPREAD.range.MIN_HALF_PX
local currentMaxHalfPx: number = RANGED_CFG.SPREAD.range.MAX_HALF_PX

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
crosshairFrame.Size = UDim2.fromOffset(CONFIG.Size, CONFIG.Size)
crosshairFrame.BackgroundTransparency = 1
crosshairFrame.Visible = (LocalPlayer:GetAttribute("IsLoggedIn") == true) and CONFIG.Visible
crosshairFrame.Parent = screenGui

meleeGroup.Name = "MeleeCrosshairGroup"
meleeGroup.AnchorPoint = Vector2.new(0.5, 0.5)
meleeGroup.Position = UDim2.fromScale(0.5, 0.5)
meleeGroup.Size = UDim2.fromScale(1, 1)
meleeGroup.BackgroundTransparency = 1
meleeGroup.Parent = crosshairFrame

--------------------------------------------------------------------------------
-- 補助関数
--------------------------------------------------------------------------------

local function resolveCrosshairMode(rawMode: unknown): CrosshairMode
	if rawMode == "range" then
		return "range"
	elseif rawMode == "sniper" then
		return "sniper"
	end
	return "melee"
end

local function getSpreadConfigForMode(mode: CrosshairMode): CombatConfig.RangedSpreadModeConfig
	if mode == "sniper" then
		return RANGED_CFG.SPREAD.sniper
	end
	return RANGED_CFG.SPREAD.range
end

local function createFlatRect(name: string, parent: Instance, color: Color3, zIndex: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex
	frame.Parent = parent
	return frame
end

--------------------------------------------------------------------------------
-- 格闘モード（melee）クロスヘア描画（従来の円弧＋中央ドットを維持）
--------------------------------------------------------------------------------

local function renderMeleeCrosshair()
	local currentSize = CONFIG.Size
	local radius = currentSize * CONFIG.RadiusRatio
	local arcSpan = (360 - (CONFIG.GapAngle * 4)) / 4
	local outlineFolder: Folder
	local fillFolder: Folder
	local arcCenters = { 45, 135, 225, 315 }
	local dotOutline: Frame
	local outlineDotSize: number
	local dotOutlineCorner: UICorner
	local dotFill: Frame
	local dotFillCorner: UICorner

	meleeGroup:ClearAllChildren()
	meleeGroup.Size = UDim2.fromOffset(currentSize, currentSize)

	outlineFolder = Instance.new("Folder")
	outlineFolder.Name = "OutlineLayer"
	outlineFolder.Parent = meleeGroup

	fillFolder = Instance.new("Folder")
	fillFolder.Name = "FillLayer"
	fillFolder.Parent = meleeGroup

	-- 4つの円弧の中心角度（右上:45°, 右下:135°, 左下:225°, 左上:315°）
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
	dotOutline = Instance.new("Frame")
	dotOutline.Name = "CenterDotOutline"
	dotOutline.AnchorPoint = Vector2.new(0.5, 0.5)
	dotOutline.Position = UDim2.fromScale(0.5, 0.5)
	outlineDotSize = CONFIG.DotSize + (CONFIG.OutlineThickness * 2)
	dotOutline.Size = UDim2.fromOffset(outlineDotSize, outlineDotSize)
	dotOutline.BackgroundColor3 = CONFIG.OutlineColor
	dotOutline.BorderSizePixel = 0

	dotOutlineCorner = Instance.new("UICorner")
	dotOutlineCorner.CornerRadius = UDim.new(1, 0)
	dotOutlineCorner.Parent = dotOutline
	dotOutline.Parent = outlineFolder

	dotFill = Instance.new("Frame")
	dotFill.Name = "CenterDotFill"
	dotFill.AnchorPoint = Vector2.new(0.5, 0.5)
	dotFill.Position = UDim2.fromScale(0.5, 0.5)
	dotFill.Size = UDim2.fromOffset(CONFIG.DotSize, CONFIG.DotSize)
	dotFill.BackgroundColor3 = CONFIG.Color
	dotFill.BorderSizePixel = 0

	dotFillCorner = Instance.new("UICorner")
	dotFillCorner.CornerRadius = UDim.new(1, 0)
	dotFillCorner.Parent = dotFill
	dotFill.Parent = fillFolder
end

--------------------------------------------------------------------------------
-- 射撃／狙撃モード（range / sniper）動的クロスヘア構築・更新
--------------------------------------------------------------------------------

local function buildRangedCrosshair(): RangedVisualRefs
	local container = Instance.new("Frame")
	local outlineLayer = Instance.new("Frame")
	local fillLayer = Instance.new("Frame")
	local dotOutline: Frame
	local dotOutlineCorner: UICorner
	local dotFill: Frame
	local dotFillCorner: UICorner
	local corners: { CornerBracketRefs } = {}
	local bars: { DirectionBarRefs } = {}
	local cornerDefs = {
		{ name = "TL", sx = -1, sy = -1 },
		{ name = "TR", sx = 1, sy = -1 },
		{ name = "BL", sx = -1, sy = 1 },
		{ name = "BR", sx = 1, sy = 1 },
	}
	local barAxes: { "Top" | "Bottom" | "Left" | "Right" } = { "Top", "Bottom", "Left", "Right" }

	container.Name = "RangedCrosshairGroup"
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Position = UDim2.fromScale(0.5, 0.5)
	container.Size = UDim2.fromOffset(220, 220)
	container.BackgroundTransparency = 1
	container.Visible = false
	container.Parent = crosshairFrame

	outlineLayer.Name = "OutlineLayer"
	outlineLayer.Size = UDim2.fromScale(1, 1)
	outlineLayer.BackgroundTransparency = 1
	outlineLayer.ZIndex = 1
	outlineLayer.Parent = container

	fillLayer.Name = "FillLayer"
	fillLayer.Size = UDim2.fromScale(1, 1)
	fillLayer.BackgroundTransparency = 1
	fillLayer.ZIndex = 2
	fillLayer.Parent = container

	-- 1. 中央ドット（4px + 外側1px黒枠）
	dotOutline = createFlatRect("CenterDotOutline", outlineLayer, CONFIG.OutlineColor, 1)
	dotOutline.AnchorPoint = Vector2.new(0.5, 0.5)
	dotOutline.Position = UDim2.fromScale(0.5, 0.5)
	dotOutlineCorner = Instance.new("UICorner")
	dotOutlineCorner.CornerRadius = UDim.new(1, 0)
	dotOutlineCorner.Parent = dotOutline

	dotFill = createFlatRect("CenterDotFill", fillLayer, CONFIG.Color, 2)
	dotFill.AnchorPoint = Vector2.new(0.5, 0.5)
	dotFill.Position = UDim2.fromScale(0.5, 0.5)
	dotFillCorner = Instance.new("UICorner")
	dotFillCorner.CornerRadius = UDim.new(1, 0)
	dotFillCorner.Parent = dotFill

	-- 2. 4隅 L 字コーナーブラケット（背面黒・前面本体色の2レイヤー構成で結合部に黒線が食い込まない）
	for _, def in ipairs(cornerDefs) do
		local anchor = Vector2.new(if def.sx < 0 then 0 else 1, if def.sy < 0 then 0 else 1)
		local oH = createFlatRect("CornerOutlineH_" .. def.name, outlineLayer, CONFIG.OutlineColor, 1)
		local oV = createFlatRect("CornerOutlineV_" .. def.name, outlineLayer, CONFIG.OutlineColor, 1)
		local fH = createFlatRect("CornerFillH_" .. def.name, fillLayer, CONFIG.Color, 2)
		local fV = createFlatRect("CornerFillV_" .. def.name, fillLayer, CONFIG.Color, 2)
		oH.AnchorPoint = anchor
		oV.AnchorPoint = anchor
		fH.AnchorPoint = anchor
		fV.AnchorPoint = anchor
		table.insert(corners, {
			sx = def.sx,
			sy = def.sy,
			outlineH = oH,
			outlineV = oV,
			fillH = fH,
			fillV = fV,
		})
	end

	-- 3. 上下左右 4 本の直線バー（12時・6時・9時・3時）
	for _, axis in ipairs(barAxes) do
		local oBar = createFlatRect("BarOutline_" .. axis, outlineLayer, CONFIG.OutlineColor, 1)
		local fBar = createFlatRect("BarFill_" .. axis, fillLayer, CONFIG.Color, 2)
		if axis == "Top" then
			oBar.AnchorPoint = Vector2.new(0.5, 1)
			fBar.AnchorPoint = Vector2.new(0.5, 1)
		elseif axis == "Bottom" then
			oBar.AnchorPoint = Vector2.new(0.5, 0)
			fBar.AnchorPoint = Vector2.new(0.5, 0)
		elseif axis == "Left" then
			oBar.AnchorPoint = Vector2.new(1, 0.5)
			fBar.AnchorPoint = Vector2.new(1, 0.5)
		else
			oBar.AnchorPoint = Vector2.new(0, 0.5)
			fBar.AnchorPoint = Vector2.new(0, 0.5)
		end
		table.insert(bars, {
			axis = axis,
			outline = oBar,
			fill = fBar,
		})
	end

	return {
		container = container,
		outlineLayer = outlineLayer,
		fillLayer = fillLayer,
		dotOutline = dotOutline,
		dotFill = dotFill,
		corners = corners,
		bars = bars,
	}
end

local function updateRangedCrosshairColors()
	local refs = rangedRefs
	if not refs then
		return
	end
	refs.dotOutline.BackgroundColor3 = CONFIG.OutlineColor
	refs.dotFill.BackgroundColor3 = CONFIG.Color
	for _, corner in ipairs(refs.corners) do
		corner.outlineH.BackgroundColor3 = CONFIG.OutlineColor
		corner.outlineV.BackgroundColor3 = CONFIG.OutlineColor
		corner.fillH.BackgroundColor3 = CONFIG.Color
		corner.fillV.BackgroundColor3 = CONFIG.Color
	end
	for _, bar in ipairs(refs.bars) do
		bar.outline.BackgroundColor3 = CONFIG.OutlineColor
		bar.fill.BackgroundColor3 = CONFIG.Color
	end
end

local function updateRangedCrosshairLayout()
	local refs = rangedRefs
	local spreadCfg = getSpreadConfigForMode(currentMode)
	local t = RANGED_CFG.LINE_THICKNESS_PX
	local o = RANGED_CFG.OUTLINE_THICKNESS_PX
	local dotSize = RANGED_CFG.DOT_SIZE_PX
	local half = math.floor(currentSpreadHalfPx + 0.5)
	local span = math.max(1, currentMaxHalfPx - currentMinHalfPx)
	local ratio = math.clamp((currentSpreadHalfPx - currentMinHalfPx) / span, 0, 1)
	local cornerLen = math.floor(
		spreadCfg.CORNER_LENGTH_MIN_PX + (spreadCfg.CORNER_LENGTH_MAX_PX - spreadCfg.CORNER_LENGTH_MIN_PX) * ratio + 0.5
	)
	local barLen = math.floor(
		spreadCfg.BAR_LENGTH_MIN_PX + (spreadCfg.BAR_LENGTH_MAX_PX - spreadCfg.BAR_LENGTH_MIN_PX) * ratio + 0.5
	)
	local barGap = spreadCfg.BAR_GAP_PX

	if not refs then
		return
	end

	refs.dotOutline.Size = UDim2.fromOffset(dotSize + (o * 2), dotSize + (o * 2))
	refs.dotFill.Size = UDim2.fromOffset(dotSize, dotSize)

	for _, corner in ipairs(refs.corners) do
		local fx = corner.sx * half
		local fy = corner.sy * half
		local ox = corner.sx * (half + o)
		local oy = corner.sy * (half + o)

		corner.fillH.Position = UDim2.new(0.5, fx, 0.5, fy)
		corner.fillH.Size = UDim2.fromOffset(cornerLen, t)
		corner.fillV.Position = UDim2.new(0.5, fx, 0.5, fy)
		corner.fillV.Size = UDim2.fromOffset(t, cornerLen)

		corner.outlineH.Position = UDim2.new(0.5, ox, 0.5, oy)
		corner.outlineH.Size = UDim2.fromOffset(cornerLen + (o * 2), t + (o * 2))
		corner.outlineV.Position = UDim2.new(0.5, ox, 0.5, oy)
		corner.outlineV.Size = UDim2.fromOffset(t + (o * 2), cornerLen + (o * 2))
	end

	for _, bar in ipairs(refs.bars) do
		local dist = half + barGap
		if bar.axis == "Top" then
			bar.fill.Position = UDim2.new(0.5, 0, 0.5, -dist)
			bar.fill.Size = UDim2.fromOffset(t, barLen)
			bar.outline.Position = UDim2.new(0.5, 0, 0.5, -(dist - o))
			bar.outline.Size = UDim2.fromOffset(t + (o * 2), barLen + (o * 2))
		elseif bar.axis == "Bottom" then
			bar.fill.Position = UDim2.new(0.5, 0, 0.5, dist)
			bar.fill.Size = UDim2.fromOffset(t, barLen)
			bar.outline.Position = UDim2.new(0.5, 0, 0.5, dist - o)
			bar.outline.Size = UDim2.fromOffset(t + (o * 2), barLen + (o * 2))
		elseif bar.axis == "Left" then
			bar.fill.Position = UDim2.new(0.5, -dist, 0.5, 0)
			bar.fill.Size = UDim2.fromOffset(barLen, t)
			bar.outline.Position = UDim2.new(0.5, -(dist - o), 0.5, 0)
			bar.outline.Size = UDim2.fromOffset(barLen + (o * 2), t + (o * 2))
		else
			bar.fill.Position = UDim2.new(0.5, dist, 0.5, 0)
			bar.fill.Size = UDim2.fromOffset(barLen, t)
			bar.outline.Position = UDim2.new(0.5, dist - o, 0.5, 0)
			bar.outline.Size = UDim2.fromOffset(barLen + (o * 2), t + (o * 2))
		end
	end
end

local function applyModeVisibility()
	local isRanged = (currentMode == "range" or currentMode == "sniper")
	meleeGroup.Visible = not isRanged
	if rangedRefs then
		rangedRefs.container.Visible = isRanged
	end
end

--------------------------------------------------------------------------------
-- API・操作関数
--------------------------------------------------------------------------------

function Crosshair:SetSize(newSize: number)
	CONFIG.Size = math.clamp(newSize, CONFIG.MinSize, CONFIG.MaxSize)
	crosshairFrame.Size = UDim2.fromOffset(CONFIG.Size, CONFIG.Size)
	renderMeleeCrosshair()
end

function Crosshair:SetColor(color: Color3, outlineColor: Color3?)
	CONFIG.Color = color
	if outlineColor then
		CONFIG.OutlineColor = outlineColor
	end
	renderMeleeCrosshair()
	updateRangedCrosshairColors()
end

function Crosshair:SetVisible(visible: boolean)
	CONFIG.Visible = visible
	crosshairFrame.Visible = visible
end

function Crosshair:SetMode(mode: CrosshairMode)
	local resolved = resolveCrosshairMode(mode)
	local prevMode = currentMode
	local targetCfg: CombatConfig.RangedSpreadModeConfig

	currentMode = resolved
	applyModeVisibility()

	-- melee → range/sniper へ入った直後はそのモードの最小拡散サイズから開始する
	if prevMode == "melee" and (resolved == "range" or resolved == "sniper") then
		targetCfg = getSpreadConfigForMode(resolved)
		currentMinHalfPx = targetCfg.MIN_HALF_PX
		currentMaxHalfPx = targetCfg.MAX_HALF_PX
		currentSpreadHalfPx = targetCfg.MIN_HALF_PX
		updateRangedCrosshairLayout()
	end
end

function Crosshair:AddShotSpread(mode: ("range" | "sniper")?)
	local effectiveMode: CrosshairMode = if mode == "sniper" or mode == "range"
		then mode
		else currentMode
	local spreadCfg = getSpreadConfigForMode(effectiveMode)

	currentSpreadHalfPx = math.clamp(
		currentSpreadHalfPx + spreadCfg.SHOT_ADD_PX,
		spreadCfg.MIN_HALF_PX,
		spreadCfg.MAX_HALF_PX
	)
	updateRangedCrosshairLayout()
end

function Crosshair:GetSpreadRectHalfSizePx(): Vector2
	return Vector2.new(currentSpreadHalfPx, currentSpreadHalfPx)
end

--------------------------------------------------------------------------------
-- 初期化・モード監視・毎フレーム縮小更新
--------------------------------------------------------------------------------

renderMeleeCrosshair()
rangedRefs = buildRangedCrosshair()
Crosshair:SetMode(resolveCrosshairMode(LocalPlayer:GetAttribute("CameraMode")))
updateRangedCrosshairLayout()

LocalPlayer:GetAttributeChangedSignal("CameraMode"):Connect(function()
	Crosshair:SetMode(resolveCrosshairMode(LocalPlayer:GetAttribute("CameraMode")))
end)

RunService.RenderStepped:Connect(function(dt: number)
	local isRanged = (currentMode == "range" or currentMode == "sniper")
	local spreadCfg: CombatConfig.RangedSpreadModeConfig
	local modeLerpSec: number
	local alpha: number

	if not isRanged then
		return
	end

	spreadCfg = getSpreadConfigForMode(currentMode)
	modeLerpSec = math.max(1, RANGED_CFG.MODE_LERP_FRAMES) / FRAME_RATE
	alpha = math.clamp(dt / modeLerpSec, 0, 1)

	currentMinHalfPx = currentMinHalfPx + (spreadCfg.MIN_HALF_PX - currentMinHalfPx) * alpha
	currentMaxHalfPx = currentMaxHalfPx + (spreadCfg.MAX_HALF_PX - currentMaxHalfPx) * alpha

	if currentSpreadHalfPx > currentMinHalfPx then
		currentSpreadHalfPx = math.max(currentMinHalfPx, currentSpreadHalfPx - spreadCfg.SHRINK_PX_PER_SEC * dt)
	else
		currentSpreadHalfPx = currentSpreadHalfPx + (currentMinHalfPx - currentSpreadHalfPx) * alpha
	end
	currentSpreadHalfPx = math.min(currentSpreadHalfPx, currentMaxHalfPx)

	updateRangedCrosshairLayout()
end)

_G.Crosshair = Crosshair
shared.Crosshair = Crosshair

--------------------------------------------------------------------------------
-- ホットキー（キーボードの [ と ] で格闘クロスヘアのサイズ微調整）
--------------------------------------------------------------------------------
if CONFIG.EnableHotkeys then
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or LocalPlayer:GetAttribute("IsLoggedIn") ~= true then
			return
		end
		if currentMode ~= "melee" then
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
