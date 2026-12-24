--!strict
--[[
	GroundAoeTelegraph.luau

	【機能概要】
	- 傾斜・起伏（尾根・谷）のあるローポリ地形／地面に追従する範囲攻撃（AoE）予兆エフェクト共通モジュール
	- 円（Circle）・扇型（Sector：4方向塗り）・矩形（Rectangle：位置引数なし・正面0°基準角度）の 3 形状に対応
	- 外周 Beam 吸着枠＋内部チャージ面のハイブリッド方式、出現時 1 回のみ Raycast、形状別オブジェクトプール、
	  単一 RenderStepped 更新ループにより複数同時展開でも軽量に動作
	- 時間管理はすべて FRAME_RATE = 60（60F = 1秒）の整数フレーム単位
]]

-- 1. サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- 2. モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 3. 親オブジェクト経由の取得
local localPlayer = Players.LocalPlayer

-- 4. 定数
local FRAME_RATE = CombatConfig.FRAME_RATE

local DEFAULTS = {
	COLOR = Color3.fromRGB(255, 50, 50),
	FILL_COLOR = Color3.fromRGB(255, 78, 65),
	RING_COLOR = Color3.fromRGB(255, 50, 50),
	FLASH_COLOR = Color3.fromRGB(255, 225, 200),
	BASE_TRANSPARENCY = 0.78,
	FILL_TRANSPARENCY = 0.45,
	RING_WIDTH = 0.35,
	SURFACE_OFFSET = 0.08,
	FILL_LAYER_OFFSET = 0.02,
	DISK_THICKNESS = 0.10,
	WEDGE_THICKNESS = 0.08,
	RECT_THICKNESS = 0.10,
	CIRCLE_SEGMENTS = 16,
	SECTOR_ARC_SEGMENTS = 12,
	SECTOR_SIDE_DIVISIONS = 3,
	SECTOR_SLICE_COUNT = 12,
	RECT_LONG_DIVISIONS = 6,
	RECT_SHORT_DIVISIONS = 2,
	FADE_OUT_FRAMES = 8, -- [F]
	FLASH_FRAMES = 3, -- [F]
	MAX_POOL_SIZE = 20,
	EFFECTS_FOLDER_NAME = "GroundAoeTelegraphEffects",
}

-- 型定義
export type SectorFillDirection = "Radial" | "LeftToRight" | "RightToLeft" | "MiddleOut"
export type RectangleFillDirection = "FrontToBack" | "BackToFront" | "MiddleOut"

export type TelegraphOptions = {
	color: Color3?,
	fillColor: Color3?,
	ringColor: Color3?,
	baseTransparency: number?,
	fillTransparency: number?,
	ringWidth: number?,
	segmentCount: number?,
	fadeOutFrames: number?,
	onComplete: (() -> ())?,
	caster: Model?,
}

export type SectorOptions = TelegraphOptions & {
	direction: Vector3?,
	angleOffsetDeg: number?,
}

export type RectangleOptions = TelegraphOptions & {
	fillDirection: RectangleFillDirection?,
	startOffset: number?,
	_overrideOrigin: Vector3?,
	_overrideDirection: Vector3?,
}

export type TelegraphHandle = {
	Cancel: (self: TelegraphHandle) -> (),
	IsActive: (self: TelegraphHandle) -> boolean,
}

export type CasterBoundTelegraph = {
	playCircle: (
		self: CasterBoundTelegraph,
		center: Vector3,
		radius: number,
		durationFrames: number,
		options: TelegraphOptions?
	) -> TelegraphHandle,
	play: (
		self: CasterBoundTelegraph,
		center: Vector3,
		radius: number,
		durationFrames: number,
		options: TelegraphOptions?
	) -> TelegraphHandle,
	playSector: (
		self: CasterBoundTelegraph,
		center: Vector3,
		radius: number,
		durationFrames: number,
		angleDeg: number,
		fillDirection: SectorFillDirection,
		options: SectorOptions?
	) -> TelegraphHandle,
	playRectangle: (
		self: CasterBoundTelegraph,
		length: number,
		width: number,
		angleOffsetDeg: number,
		durationFrames: number,
		options: RectangleOptions?
	) -> TelegraphHandle,
}

type BeamRingPool = {
	anchorPart: BasePart,
	attachments: { Attachment },
	beams: { Beam },
	activeBeamCount: number,
}

type CircleVisual = {
	rootModel: Model,
	ring: BeamRingPool,
	baseDisk: Part,
	fillDisk: Part,
}

type SectorWedgePair = {
	left: WedgePart,
	right: WedgePart,
}

type SectorVisual = {
	rootModel: Model,
	ring: BeamRingPool,
	basePairs: { SectorWedgePair },
	fillPairs: { SectorWedgePair },
	activeSliceCount: number,
}

type RectangleVisual = {
	rootModel: Model,
	ring: BeamRingPool,
	basePart: Part,
	fillPart: Part,
}

type ActiveTelegraph = {
	shape: "Circle" | "Sector" | "Rectangle",
	active: boolean,
	completed: boolean,
	cancelled: boolean,
	startTime: number,
	durationSec: number,
	fadeOutSec: number,
	flashSec: number,
	completeTime: number,
	baseColor: Color3,
	fillColor: Color3,
	ringColor: Color3,
	baseTransparency: number,
	fillTransparency: number,
	onComplete: (() -> ())?,
	-- 形状別ランタイムデータ
	circleVisual: CircleVisual?,
	circleRadius: number,
	circleFillCFrame: CFrame?,
	sectorVisual: SectorVisual?,
	sectorOrigin: Vector3?,
	sectorUp: Vector3?,
	sectorFwd: Vector3?,
	sectorRight: Vector3?,
	sectorRadius: number,
	sectorHalfAngleRad: number,
	sectorSliceCount: number,
	sectorFillDir: SectorFillDirection,
	rectVisual: RectangleVisual?,
	rectPlaneCenter: Vector3?,
	rectFrontCenter: Vector3?,
	rectBackCenter: Vector3?,
	rectUp: Vector3?,
	rectFwd: Vector3?,
	rectRight: Vector3?,
	rectLength: number,
	rectWidth: number,
	rectFillDir: RectangleFillDirection,
}

-- 5. ファイル内の変数
local GroundAoeTelegraph = {}
local effectsFolder: Folder? = nil
local circlePool: { CircleVisual } = {}
local sectorPool: { SectorVisual } = {}
local rectanglePool: { RectangleVisual } = {}
local activeTelegraphs: { ActiveTelegraph } = {}
local renderConn: RBXScriptConnection? = nil

--------------------------------------------------------------------------------
-- 共通ユーティリティ
--------------------------------------------------------------------------------

local function getOrCreateEffectsFolder(): Folder
	local existing: Instance?
	local folder: Folder

	if effectsFolder and effectsFolder.Parent == workspace then
		return effectsFolder
	end
	existing = workspace:FindFirstChild(DEFAULTS.EFFECTS_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		effectsFolder = existing
		return existing
	end
	folder = Instance.new("Folder")
	folder.Name = DEFAULTS.EFFECTS_FOLDER_NAME
	folder.Parent = workspace
	effectsFolder = folder
	return folder
end

local function configureSurfacePart(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
end

local function createBeamAnchorPart(parent: Instance): BasePart
	local anchor = Instance.new("Part")
	anchor.Name = "BeamAnchor"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.identity
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Parent = parent
	return anchor
end

local function ensureBeamRingCapacity(ring: BeamRingPool, pointCount: number)
	local idx: number
	local att: Attachment
	local beam: Beam

	for idx = #ring.attachments + 1, pointCount do
		att = Instance.new("Attachment")
		att.Name = "RingAtt_" .. tostring(idx)
		att.Parent = ring.anchorPart
		ring.attachments[idx] = att
	end

	for idx = #ring.beams + 1, pointCount do
		beam = Instance.new("Beam")
		beam.Name = "RingBeam_" .. tostring(idx)
		beam.FaceCamera = false
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Segments = 1
		beam.CurveSize0 = 0
		beam.CurveSize1 = 0
		beam.Enabled = false
		beam.Parent = ring.anchorPart
		ring.beams[idx] = beam
	end
end

local function hideBeamRing(ring: BeamRingPool)
	for _, beam in ring.beams do
		beam.Enabled = false
	end
	ring.activeBeamCount = 0
end

local function buildGroundRaycastParams(): RaycastParams
	local excludeList: { Instance } = {}
	local params = RaycastParams.new()
	local folder = getOrCreateEffectsFolder()

	table.insert(excludeList, folder)
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(excludeList, player.Character)
		end
	end
	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
			table.insert(excludeList, child)
		end
	end

	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excludeList
	params.IgnoreWater = true
	return params
end

local function sampleGroundPoint(
	sampleX: number,
	sampleZ: number,
	baseY: number,
	rayUpOffset: number,
	rayDownLength: number,
	rayParams: RaycastParams,
	fallbackY: number,
	fallbackNormal: Vector3
): (Vector3, Vector3)
	local origin = Vector3.new(sampleX, baseY + rayUpOffset, sampleZ)
	local direction = Vector3.new(0, -rayDownLength, 0)
	local result = workspace:Raycast(origin, direction, rayParams)
	if result then
		local n = result.Normal
		if n.Magnitude > 1e-4 then
			return result.Position, n.Unit
		end
		return result.Position, Vector3.new(0, 1, 0)
	end
	return Vector3.new(sampleX, fallbackY, sampleZ), fallbackNormal
end

local function projectUnitOnPlane(vec: Vector3, normal: Vector3, fallbackAxis: Vector3): Vector3
	local projected = vec - normal * vec:Dot(normal)
	if projected.Magnitude > 1e-4 then
		return projected.Unit
	end
	local alt = fallbackAxis - normal * fallbackAxis:Dot(normal)
	if alt.Magnitude > 1e-4 then
		return alt.Unit
	end
	local ortho = normal:Cross(Vector3.new(1, 0, 0))
	if ortho.Magnitude <= 1e-4 then
		ortho = normal:Cross(Vector3.new(0, 0, 1))
	end
	return ortho.Unit
end

local function applyBeamRing(
	ring: BeamRingPool,
	points: { Vector3 },
	normals: { Vector3 },
	ringColor: Color3,
	ringWidth: number,
	transparency: number
)
	local n = #points
	local colorSeq = ColorSequence.new(ringColor)
	local transSeq = NumberSequence.new(transparency)
	local i: number

	if n < 3 then
		hideBeamRing(ring)
		return
	end

	ensureBeamRingCapacity(ring, n)
	ring.activeBeamCount = n

	for i = 1, n do
		local prevIdx = if i == 1 then n else (i - 1)
		local nextIdx = if i == n then 1 else (i + 1)
		local up = normals[i]
		local rawTangent = points[nextIdx] - points[prevIdx]
		local tangent = projectUnitOnPlane(rawTangent, up, points[nextIdx] - points[i])
		local widthDir = up:Cross(tangent)
		if widthDir.Magnitude > 1e-4 then
			widthDir = widthDir.Unit
		else
			widthDir = Vector3.new(1, 0, 0)
		end
		local pos = points[i] + up * DEFAULTS.SURFACE_OFFSET
		ring.attachments[i].WorldCFrame = CFrame.fromMatrix(pos, tangent, widthDir, up)
	end

	for i = 1, n do
		local nextIdx = if i == n then 1 else (i + 1)
		local beam = ring.beams[i]
		beam.Attachment0 = ring.attachments[i]
		beam.Attachment1 = ring.attachments[nextIdx]
		beam.Color = colorSeq
		beam.Transparency = transSeq
		beam.Width0 = ringWidth
		beam.Width1 = ringWidth
		beam.Enabled = true
	end

	for i = n + 1, #ring.beams do
		ring.beams[i].Enabled = false
	end
end

local function setBeamRingAppearance(ring: BeamRingPool, color: Color3, transparency: number)
	local colorSeq = ColorSequence.new(color)
	local transSeq = NumberSequence.new(math.clamp(transparency, 0, 1))
	local i: number

	for i = 1, ring.activeBeamCount do
		local beam = ring.beams[i]
		beam.Color = colorSeq
		beam.Transparency = transSeq
	end
end

local function resolveCasterModel(options: TelegraphOptions?): Model?
	if options and options.caster and options.caster.Parent then
		return options.caster
	end
	if localPlayer and localPlayer.Character and localPlayer.Character.Parent then
		return localPlayer.Character
	end
	return nil
end

local function resolveCasterTransform(caster: Model?): (Vector3, Vector3)
	local rootPart: Instance? = nil
	local lookXZ: Vector3

	if caster then
		rootPart = caster:FindFirstChild("HumanoidRootPart") or caster.PrimaryPart
	end
	if rootPart and rootPart:IsA("BasePart") then
		lookXZ = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
		if lookXZ.Magnitude > 1e-4 then
			return rootPart.Position, lookXZ.Unit
		end
		return rootPart.Position, Vector3.new(0, 0, -1)
	end
	return Vector3.zero, Vector3.new(0, 0, -1)
end

local function rotateHorizontalDirection(dirXZ: Vector3, angleOffsetDeg: number): Vector3
	local flat = Vector3.new(dirXZ.X, 0, dirXZ.Z)
	local base = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
	if angleOffsetDeg == 0 then
		return base
	end
	-- 正面 0° 基準：+ 右回転（時計回り）／ - 左回転（反時計回り）
	local rotated = CFrame.Angles(0, -math.rad(angleOffsetDeg), 0):VectorToWorldSpace(base)
	return Vector3.new(rotated.X, 0, rotated.Z).Unit
end

local function computeAverageNormalAndHeight(points: { Vector3 }, normals: { Vector3 }): (Vector3, number)
	local sumNormal = Vector3.zero
	local sumY = 0
	local count = #points
	local i: number

	if count == 0 then
		return Vector3.new(0, 1, 0), 0
	end
	for i = 1, count do
		sumNormal += normals[i]
		sumY += points[i].Y
	end
	local avgNormal = if sumNormal.Magnitude > 1e-4 then sumNormal.Unit else Vector3.new(0, 1, 0)
	return avgNormal, sumY / count
end

--------------------------------------------------------------------------------
-- 形状別オブジェクトプール生成・取得・返却
--------------------------------------------------------------------------------

local function acquireCircleVisual(): CircleVisual
	local reused = table.remove(circlePool)
	if reused and reused.rootModel.Parent then
		return reused
	end

	local folder = getOrCreateEffectsFolder()
	local model = Instance.new("Model")
	model.Name = "CircleAoeTelegraph"
	model.Parent = folder

	local anchor = createBeamAnchorPart(model)
	local ring: BeamRingPool = {
		anchorPart = anchor,
		attachments = {},
		beams = {},
		activeBeamCount = 0,
	}

	local baseDisk = Instance.new("Part")
	baseDisk.Name = "BaseDisk"
	baseDisk.Shape = Enum.PartType.Cylinder
	configureSurfacePart(baseDisk)
	baseDisk.Transparency = 1
	baseDisk.Parent = model

	local fillDisk = Instance.new("Part")
	fillDisk.Name = "FillDisk"
	fillDisk.Shape = Enum.PartType.Cylinder
	configureSurfacePart(fillDisk)
	fillDisk.Transparency = 1
	fillDisk.Parent = model

	return {
		rootModel = model,
		ring = ring,
		baseDisk = baseDisk,
		fillDisk = fillDisk,
	}
end

local function releaseCircleVisual(visual: CircleVisual)
	hideBeamRing(visual.ring)
	visual.baseDisk.Transparency = 1
	visual.fillDisk.Transparency = 1
	if #circlePool < DEFAULTS.MAX_POOL_SIZE and visual.rootModel.Parent then
		table.insert(circlePool, visual)
	else
		visual.rootModel:Destroy()
	end
end

local function createWedgePair(parent: Instance, prefix: string, index: number): SectorWedgePair
	local leftWedge = Instance.new("WedgePart")
	leftWedge.Name = prefix .. "_L_" .. tostring(index)
	configureSurfacePart(leftWedge)
	leftWedge.Transparency = 1
	leftWedge.Parent = parent

	local rightWedge = Instance.new("WedgePart")
	rightWedge.Name = prefix .. "_R_" .. tostring(index)
	configureSurfacePart(rightWedge)
	rightWedge.Transparency = 1
	rightWedge.Parent = parent

	return {
		left = leftWedge,
		right = rightWedge,
	}
end

local function ensureSectorSliceCapacity(visual: SectorVisual, sliceCount: number)
	local idx: number
	for idx = #visual.basePairs + 1, sliceCount do
		visual.basePairs[idx] = createWedgePair(visual.rootModel, "BaseSlice", idx)
	end
	for idx = #visual.fillPairs + 1, sliceCount do
		visual.fillPairs[idx] = createWedgePair(visual.rootModel, "FillSlice", idx)
	end
end

local function acquireSectorVisual(): SectorVisual
	local reused = table.remove(sectorPool)
	if reused and reused.rootModel.Parent then
		return reused
	end

	local folder = getOrCreateEffectsFolder()
	local model = Instance.new("Model")
	model.Name = "SectorAoeTelegraph"
	model.Parent = folder

	local anchor = createBeamAnchorPart(model)
	local ring: BeamRingPool = {
		anchorPart = anchor,
		attachments = {},
		beams = {},
		activeBeamCount = 0,
	}

	return {
		rootModel = model,
		ring = ring,
		basePairs = {},
		fillPairs = {},
		activeSliceCount = 0,
	}
end

local function releaseSectorVisual(visual: SectorVisual)
	hideBeamRing(visual.ring)
	for _, pair in visual.basePairs do
		pair.left.Transparency = 1
		pair.right.Transparency = 1
	end
	for _, pair in visual.fillPairs do
		pair.left.Transparency = 1
		pair.right.Transparency = 1
	end
	visual.activeSliceCount = 0
	if #sectorPool < DEFAULTS.MAX_POOL_SIZE and visual.rootModel.Parent then
		table.insert(sectorPool, visual)
	else
		visual.rootModel:Destroy()
	end
end

local function acquireRectangleVisual(): RectangleVisual
	local reused = table.remove(rectanglePool)
	if reused and reused.rootModel.Parent then
		return reused
	end

	local folder = getOrCreateEffectsFolder()
	local model = Instance.new("Model")
	model.Name = "RectangleAoeTelegraph"
	model.Parent = folder

	local anchor = createBeamAnchorPart(model)
	local ring: BeamRingPool = {
		anchorPart = anchor,
		attachments = {},
		beams = {},
		activeBeamCount = 0,
	}

	local basePart = Instance.new("Part")
	basePart.Name = "BaseRect"
	basePart.Shape = Enum.PartType.Block
	configureSurfacePart(basePart)
	basePart.Transparency = 1
	basePart.Parent = model

	local fillPart = Instance.new("Part")
	fillPart.Name = "FillRect"
	fillPart.Shape = Enum.PartType.Block
	configureSurfacePart(fillPart)
	fillPart.Transparency = 1
	fillPart.Parent = model

	return {
		rootModel = model,
		ring = ring,
		basePart = basePart,
		fillPart = fillPart,
	}
end

local function releaseRectangleVisual(visual: RectangleVisual)
	hideBeamRing(visual.ring)
	visual.basePart.Transparency = 1
	visual.fillPart.Transparency = 1
	if #rectanglePool < DEFAULTS.MAX_POOL_SIZE and visual.rootModel.Parent then
		table.insert(rectanglePool, visual)
	else
		visual.rootModel:Destroy()
	end
end

--------------------------------------------------------------------------------
-- 形状別の更新描画（扇スライス配置／矩形チャージ更新）
--------------------------------------------------------------------------------

-- 角度区間 [a0, a1]・半径 radius の扇スライスを対称 WedgePart ペアで隙間なく配置する
local function placeSectorWedgePair(
	pair: SectorWedgePair,
	origin: Vector3,
	up: Vector3,
	fwd: Vector3,
	right: Vector3,
	a0: number,
	a1: number,
	radius: number,
	color: Color3,
	transparency: number
)
	local span = a1 - a0
	if span <= 1e-4 or radius <= 0.02 or transparency >= 0.999 then
		pair.left.Transparency = 1
		pair.right.Transparency = 1
		return
	end

	local mid = (a0 + a1) * 0.5
	local half = span * 0.5
	local midDir = fwd * math.cos(mid) + right * math.sin(mid)
	local midRight = right * math.cos(mid) - fwd * math.sin(mid)
	local depth = math.max(0.02, radius * math.cos(half))
	local halfWidth = math.max(0.02, radius * math.sin(half))
	local wedgeSize = Vector3.new(DEFAULTS.WEDGE_THICKNESS, halfWidth, depth)
	local centerR = origin + midDir * (depth * 0.5) + midRight * (halfWidth * 0.5)
	local centerL = origin + midDir * (depth * 0.5) - midRight * (halfWidth * 0.5)

	pair.right.Size = wedgeSize
	pair.right.CFrame = CFrame.fromMatrix(centerR, up, midRight, midDir)
	pair.right.Color = color
	pair.right.Transparency = transparency

	pair.left.Size = wedgeSize
	pair.left.CFrame = CFrame.fromMatrix(centerL, -up, -midRight, midDir)
	pair.left.Color = color
	pair.left.Transparency = transparency
end

local function updateSectorFillVisual(
	entry: ActiveTelegraph,
	progress: number,
	fillColor: Color3,
	fillTransparency: number
)
	local visual = entry.sectorVisual
	local origin = entry.sectorOrigin
	local up = entry.sectorUp
	local fwd = entry.sectorFwd
	local right = entry.sectorRight
	if not visual or not origin or not up or not fwd or not right then
		return
	end

	local fillOrigin = origin + up * DEFAULTS.FILL_LAYER_OFFSET
	local sliceCount = entry.sectorSliceCount
	local halfAngle = entry.sectorHalfAngleRad
	local totalAngle = halfAngle * 2
	local stepAngle = totalAngle / sliceCount
	local radius = entry.sectorRadius
	local dirMode = entry.sectorFillDir
	local i: number

	if dirMode == "Radial" then
		local curRadius = math.max(0.03, radius * progress)
		for i = 1, sliceCount do
			local a0 = -halfAngle + (i - 1) * stepAngle
			local a1 = a0 + stepAngle
			placeSectorWedgePair(visual.fillPairs[i], fillOrigin, up, fwd, right, a0, a1, curRadius, fillColor, fillTransparency)
		end
	elseif dirMode == "LeftToRight" then
		local covered = progress * sliceCount
		for i = 1, sliceCount do
			local a0 = -halfAngle + (i - 1) * stepAngle
			local a1 = a0 + stepAngle
			local frac = math.clamp(covered - (i - 1), 0, 1)
			if frac <= 1e-4 then
				visual.fillPairs[i].left.Transparency = 1
				visual.fillPairs[i].right.Transparency = 1
			else
				placeSectorWedgePair(visual.fillPairs[i], fillOrigin, up, fwd, right, a0, a0 + stepAngle * frac, radius, fillColor, fillTransparency)
			end
		end
	elseif dirMode == "RightToLeft" then
		local covered = progress * sliceCount
		for i = 1, sliceCount do
			local a0 = -halfAngle + (i - 1) * stepAngle
			local a1 = a0 + stepAngle
			local revIdx = sliceCount - i
			local frac = math.clamp(covered - revIdx, 0, 1)
			if frac <= 1e-4 then
				visual.fillPairs[i].left.Transparency = 1
				visual.fillPairs[i].right.Transparency = 1
			else
				placeSectorWedgePair(visual.fillPairs[i], fillOrigin, up, fwd, right, a1 - stepAngle * frac, a1, radius, fillColor, fillTransparency)
			end
		end
	else
		-- MiddleOut：中央軸から左右対称に外端へ展開（sliceCount は偶数）
		local halfCount = math.max(1, math.floor(sliceCount / 2))
		local coveredHalf = progress * halfCount
		for i = 1, sliceCount do
			local a0 = -halfAngle + (i - 1) * stepAngle
			local a1 = a0 + stepAngle
			if i <= halfCount then
				-- 左半分：中央側（a1）から左端（a0）へ向かって広げる
				local distFromCenter = halfCount - i
				local frac = math.clamp(coveredHalf - distFromCenter, 0, 1)
				if frac <= 1e-4 then
					visual.fillPairs[i].left.Transparency = 1
					visual.fillPairs[i].right.Transparency = 1
				else
					placeSectorWedgePair(visual.fillPairs[i], fillOrigin, up, fwd, right, a1 - stepAngle * frac, a1, radius, fillColor, fillTransparency)
				end
			else
				-- 右半分：中央側（a0）から右端（a1）へ向かって広げる
				local distFromCenter = (i - halfCount) - 1
				local frac = math.clamp(coveredHalf - distFromCenter, 0, 1)
				if frac <= 1e-4 then
					visual.fillPairs[i].left.Transparency = 1
					visual.fillPairs[i].right.Transparency = 1
				else
					placeSectorWedgePair(visual.fillPairs[i], fillOrigin, up, fwd, right, a0, a0 + stepAngle * frac, radius, fillColor, fillTransparency)
				end
			end
		end
	end
end

local function updateRectangleFillVisual(
	entry: ActiveTelegraph,
	progress: number,
	fillColor: Color3,
	fillTransparency: number
)
	local visual = entry.rectVisual
	local planeCenter = entry.rectPlaneCenter
	local frontCenter = entry.rectFrontCenter
	local backCenter = entry.rectBackCenter
	local up = entry.rectUp
	local fwd = entry.rectFwd
	local right = entry.rectRight
	if not visual or not planeCenter or not frontCenter or not backCenter or not up or not fwd or not right then
		return
	end

	local fillPart = visual.fillPart
	local fillDir = entry.rectFillDir
	local fullLen = entry.rectLength
	local fullWidth = entry.rectWidth
	local thickness = DEFAULTS.RECT_THICKNESS
	local layerOffset = up * DEFAULTS.FILL_LAYER_OFFSET

	fillPart.Color = fillColor
	fillPart.Transparency = fillTransparency

	if fillDir == "FrontToBack" then
		local curLen = math.max(0.05, fullLen * progress)
		local pos = frontCenter + fwd * (curLen * 0.5) + layerOffset
		fillPart.Size = Vector3.new(fullWidth, thickness, curLen)
		fillPart.CFrame = CFrame.fromMatrix(pos, right, up, -fwd)
	elseif fillDir == "BackToFront" then
		local curLen = math.max(0.05, fullLen * progress)
		local pos = backCenter - fwd * (curLen * 0.5) + layerOffset
		fillPart.Size = Vector3.new(fullWidth, thickness, curLen)
		fillPart.CFrame = CFrame.fromMatrix(pos, right, up, -fwd)
	else
		local curWidth = math.max(0.05, fullWidth * progress)
		local pos = planeCenter + layerOffset
		fillPart.Size = Vector3.new(curWidth, thickness, fullLen)
		fillPart.CFrame = CFrame.fromMatrix(pos, right, up, -fwd)
	end
end

--------------------------------------------------------------------------------
-- 共通 1 本の RenderStepped 更新ループ＆終了・キャンセル処理
--------------------------------------------------------------------------------

local function releaseTelegraphEntry(entry: ActiveTelegraph)
	if entry.circleVisual then
		releaseCircleVisual(entry.circleVisual)
		entry.circleVisual = nil
	end
	if entry.sectorVisual then
		releaseSectorVisual(entry.sectorVisual)
		entry.sectorVisual = nil
	end
	if entry.rectVisual then
		releaseRectangleVisual(entry.rectVisual)
		entry.rectVisual = nil
	end
end

local function updateSingleTelegraph(entry: ActiveTelegraph, now: number): boolean
	if not entry.active or entry.cancelled then
		releaseTelegraphEntry(entry)
		return false
	end

	local elapsed = now - entry.startTime
	local progress = if entry.durationSec > 0 then math.clamp(elapsed / entry.durationSec, 0, 1) else 1

	if not entry.completed then
		if entry.shape == "Circle" and entry.circleVisual and entry.circleFillCFrame then
			local curDiam = math.max(0.05, entry.circleRadius * 2 * progress)
			entry.circleVisual.fillDisk.Size = Vector3.new(DEFAULTS.DISK_THICKNESS, curDiam, curDiam)
			entry.circleVisual.fillDisk.CFrame = entry.circleFillCFrame
		elseif entry.shape == "Sector" then
			updateSectorFillVisual(entry, progress, entry.fillColor, entry.fillTransparency)
		elseif entry.shape == "Rectangle" then
			updateRectangleFillVisual(entry, progress, entry.fillColor, entry.fillTransparency)
		end

		if progress >= 1 then
			entry.completed = true
			entry.completeTime = now
			if entry.onComplete then
				local cb = entry.onComplete
				entry.onComplete = nil
				task.spawn(cb)
			end
		end
		return true
	end

	-- 完了後：一瞬フラッシュ強調 → fadeOutSec かけて透過度 1.0 へフェードアウト
	local afterElapsed = now - entry.completeTime
	local totalPostSec = entry.flashSec + entry.fadeOutSec
	if afterElapsed >= totalPostSec then
		entry.active = false
		releaseTelegraphEntry(entry)
		return false
	end

	local isFlashing = afterElapsed < entry.flashSec
	local fadeAlpha = if isFlashing
		then 0
		elseif entry.fadeOutSec > 0 then math.clamp((afterElapsed - entry.flashSec) / entry.fadeOutSec, 0, 1)
		else 1

	local curBaseColor = if isFlashing then entry.baseColor:Lerp(DEFAULTS.FLASH_COLOR, 0.55) else entry.baseColor
	local curFillColor = if isFlashing then entry.fillColor:Lerp(DEFAULTS.FLASH_COLOR, 0.70) else entry.fillColor
	local curRingColor = if isFlashing then entry.ringColor:Lerp(DEFAULTS.FLASH_COLOR, 0.75) else entry.ringColor
	local curBaseTrans = entry.baseTransparency + (1 - entry.baseTransparency) * fadeAlpha
	local curFillTrans = if isFlashing
		then math.max(0.18, entry.fillTransparency * 0.55)
		else (entry.fillTransparency + (1 - entry.fillTransparency) * fadeAlpha)
	local curRingTrans = fadeAlpha

	if entry.shape == "Circle" and entry.circleVisual then
		entry.circleVisual.baseDisk.Color = curBaseColor
		entry.circleVisual.baseDisk.Transparency = curBaseTrans
		entry.circleVisual.fillDisk.Color = curFillColor
		entry.circleVisual.fillDisk.Transparency = curFillTrans
		setBeamRingAppearance(entry.circleVisual.ring, curRingColor, curRingTrans)
	elseif entry.shape == "Sector" and entry.sectorVisual then
		local i: number
		for i = 1, entry.sectorVisual.activeSliceCount do
			local basePair = entry.sectorVisual.basePairs[i]
			basePair.left.Color = curBaseColor
			basePair.right.Color = curBaseColor
			basePair.left.Transparency = curBaseTrans
			basePair.right.Transparency = curBaseTrans
		end
		updateSectorFillVisual(entry, 1, curFillColor, curFillTrans)
		setBeamRingAppearance(entry.sectorVisual.ring, curRingColor, curRingTrans)
	elseif entry.shape == "Rectangle" and entry.rectVisual then
		entry.rectVisual.basePart.Color = curBaseColor
		entry.rectVisual.basePart.Transparency = curBaseTrans
		updateRectangleFillVisual(entry, 1, curFillColor, curFillTrans)
		setBeamRingAppearance(entry.rectVisual.ring, curRingColor, curRingTrans)
	end

	return true
end

local function ensureRenderLoopRunning()
	if renderConn then
		return
	end
	renderConn = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local i = #activeTelegraphs
		while i >= 1 do
			local entry = activeTelegraphs[i]
			if not updateSingleTelegraph(entry, now) then
				table.remove(activeTelegraphs, i)
			end
			i -= 1
		end
		if #activeTelegraphs == 0 and renderConn then
			renderConn:Disconnect()
			renderConn = nil
		end
	end)
end

local function createHandle(entry: ActiveTelegraph): TelegraphHandle
	local handle: TelegraphHandle = {
		Cancel = function(_self: TelegraphHandle)
			if not entry.active then
				return
			end
			entry.active = false
			entry.cancelled = true
			entry.onComplete = nil
			releaseTelegraphEntry(entry)
		end,
		IsActive = function(_self: TelegraphHandle): boolean
			return entry.active and not entry.cancelled
		end,
	}
	return handle
end

local function resolveCommonVisualOptions(options: TelegraphOptions?)
	local color = if options and options.color then options.color else DEFAULTS.COLOR
	local fillColor = if options and options.fillColor
		then options.fillColor
		else (if options and options.color then options.color:Lerp(Color3.new(1, 1, 1), 0.14) else DEFAULTS.FILL_COLOR)
	local ringColor = if options and options.ringColor then options.ringColor else color
	local baseTransparency = if options and options.baseTransparency ~= nil then options.baseTransparency else DEFAULTS.BASE_TRANSPARENCY
	local fillTransparency = if options and options.fillTransparency ~= nil then options.fillTransparency else DEFAULTS.FILL_TRANSPARENCY
	local ringWidth = if options and options.ringWidth ~= nil then options.ringWidth else DEFAULTS.RING_WIDTH
	local fadeOutFrames = if options and options.fadeOutFrames ~= nil
		then math.max(0, math.floor(options.fadeOutFrames + 0.5))
		else DEFAULTS.FADE_OUT_FRAMES
	local onComplete = if options then options.onComplete else nil

	return color, fillColor, ringColor, baseTransparency, fillTransparency, ringWidth, fadeOutFrames, onComplete
end

--------------------------------------------------------------------------------
-- 公開 API：1. 円（Circle）
--------------------------------------------------------------------------------

function GroundAoeTelegraph.playCircle(
	center: Vector3,
	radius: number,
	durationFrames: number,
	options: TelegraphOptions?
): TelegraphHandle
	local safeRadius = math.max(0.25, radius)
	local safeDurationFrames = math.max(1, math.floor(durationFrames + 0.5))
	local segCount = if options and options.segmentCount
		then math.clamp(math.floor(options.segmentCount + 0.5), 8, 32)
		else DEFAULTS.CIRCLE_SEGMENTS
	local color, fillColor, ringColor, baseTrans, fillTrans, ringWidth, fadeOutFrames, onComplete =
		resolveCommonVisualOptions(options)

	local rayParams = buildGroundRaycastParams()
	local rayUpOffset = math.max(safeRadius * 1.5, 20)
	local rayDownLength = rayUpOffset + math.max(safeRadius * 2.0, 40)
	local centerPos, centerNormal = sampleGroundPoint(
		center.X,
		center.Z,
		center.Y,
		rayUpOffset,
		rayDownLength,
		rayParams,
		center.Y,
		Vector3.new(0, 1, 0)
	)

	local ringPoints: { Vector3 } = {}
	local ringNormals: { Vector3 } = {}
	local allPoints: { Vector3 } = { centerPos }
	local allNormals: { Vector3 } = { centerNormal }
	local i: number

	for i = 1, segCount do
		local theta = ((i - 1) / segCount) * math.pi * 2
		local px = center.X + math.cos(theta) * safeRadius
		local pz = center.Z + math.sin(theta) * safeRadius
		local gPos, gNorm = sampleGroundPoint(px, pz, centerPos.Y, rayUpOffset, rayDownLength, rayParams, centerPos.Y, centerNormal)
		ringPoints[i] = gPos
		ringNormals[i] = gNorm
		table.insert(allPoints, gPos)
		table.insert(allNormals, gNorm)
	end

	local avgNormal, avgY = computeAverageNormalAndHeight(allPoints, allNormals)
	local planeCenter = Vector3.new(centerPos.X, math.max(centerPos.Y, avgY), centerPos.Z) + avgNormal * DEFAULTS.SURFACE_OFFSET
	local tangentAxis = projectUnitOnPlane(Vector3.new(0, 0, -1), avgNormal, Vector3.new(1, 0, 0))
	local rightAxis = tangentAxis:Cross(avgNormal).Unit
	local planeCFrame = CFrame.fromMatrix(planeCenter, rightAxis, avgNormal, -tangentAxis)
	local diskRotation = CFrame.Angles(0, 0, math.rad(90))
	local baseCFrame = planeCFrame * diskRotation
	local fillCFrame = (planeCFrame + avgNormal * DEFAULTS.FILL_LAYER_OFFSET) * diskRotation

	local visual = acquireCircleVisual()
	applyBeamRing(visual.ring, ringPoints, ringNormals, ringColor, ringWidth, 0)

	visual.baseDisk.Color = color
	visual.baseDisk.Transparency = baseTrans
	visual.baseDisk.Size = Vector3.new(DEFAULTS.DISK_THICKNESS, safeRadius * 2, safeRadius * 2)
	visual.baseDisk.CFrame = baseCFrame

	visual.fillDisk.Color = fillColor
	visual.fillDisk.Transparency = fillTrans
	visual.fillDisk.Size = Vector3.new(DEFAULTS.DISK_THICKNESS, 0.05, 0.05)
	visual.fillDisk.CFrame = fillCFrame

	local entry: ActiveTelegraph = {
		shape = "Circle",
		active = true,
		completed = false,
		cancelled = false,
		startTime = os.clock(),
		durationSec = safeDurationFrames / FRAME_RATE,
		fadeOutSec = fadeOutFrames / FRAME_RATE,
		flashSec = DEFAULTS.FLASH_FRAMES / FRAME_RATE,
		completeTime = 0,
		baseColor = color,
		fillColor = fillColor,
		ringColor = ringColor,
		baseTransparency = baseTrans,
		fillTransparency = fillTrans,
		onComplete = onComplete,
		circleVisual = visual,
		circleRadius = safeRadius,
		circleFillCFrame = fillCFrame,
		sectorVisual = nil,
		sectorOrigin = nil,
		sectorUp = nil,
		sectorFwd = nil,
		sectorRight = nil,
		sectorRadius = 0,
		sectorHalfAngleRad = 0,
		sectorSliceCount = 0,
		sectorFillDir = "Radial",
		rectVisual = nil,
		rectPlaneCenter = nil,
		rectFrontCenter = nil,
		rectBackCenter = nil,
		rectUp = nil,
		rectFwd = nil,
		rectRight = nil,
		rectLength = 0,
		rectWidth = 0,
		rectFillDir = "FrontToBack",
	}

	table.insert(activeTelegraphs, entry)
	ensureRenderLoopRunning()
	return createHandle(entry)
end

GroundAoeTelegraph.play = GroundAoeTelegraph.playCircle

--------------------------------------------------------------------------------
-- 公開 API：2. 扇型（Sector）
--------------------------------------------------------------------------------

function GroundAoeTelegraph.playSector(
	center: Vector3,
	radius: number,
	durationFrames: number,
	angleDeg: number,
	fillDirection: SectorFillDirection,
	options: SectorOptions?
): TelegraphHandle
	if angleDeg >= 360 then
		return GroundAoeTelegraph.playCircle(center, radius, durationFrames, options)
	end

	local safeRadius = math.max(0.25, radius)
	local safeDurationFrames = math.max(1, math.floor(durationFrames + 0.5))
	local clampedDeg = math.clamp(angleDeg, 1, 359)
	local halfAngleRad = math.rad(clampedDeg * 0.5)
	local color, fillColor, ringColor, baseTrans, fillTrans, ringWidth, fadeOutFrames, onComplete =
		resolveCommonVisualOptions(options)

	local arcSegs = if options and options.segmentCount
		then math.clamp(math.floor(options.segmentCount + 0.5), 6, 20)
		else math.clamp(math.floor((clampedDeg / 12) + 0.5), 6, DEFAULTS.SECTOR_ARC_SEGMENTS)
	-- MiddleOut の左右対称展開を保証するため、スライス数は常に偶数にする
	local sliceCount = if options and options.segmentCount
		then math.clamp(math.floor(options.segmentCount / 2) * 2, 6, 20)
		else DEFAULTS.SECTOR_SLICE_COUNT
	if sliceCount % 2 ~= 0 then
		sliceCount += 1
	end

	-- 扇型の中心向きを決定（options.direction 優先 → 未指定時は発生側の正面＋angleOffsetDeg）
	local baseDirXZ: Vector3
	if options and options.direction and Vector3.new(options.direction.X, 0, options.direction.Z).Magnitude > 1e-4 then
		baseDirXZ = Vector3.new(options.direction.X, 0, options.direction.Z).Unit
	else
		local caster = resolveCasterModel(options)
		local _, casterLook = resolveCasterTransform(caster)
		local offsetDeg = if options and options.angleOffsetDeg ~= nil then options.angleOffsetDeg else 0
		baseDirXZ = rotateHorizontalDirection(casterLook, offsetDeg)
	end
	local worldRightXZ = Vector3.new(-baseDirXZ.Z, 0, baseDirXZ.X).Unit

	local rayParams = buildGroundRaycastParams()
	local rayUpOffset = math.max(safeRadius * 1.5, 20)
	local rayDownLength = rayUpOffset + math.max(safeRadius * 2.0, 40)
	local centerPos, centerNormal = sampleGroundPoint(
		center.X,
		center.Z,
		center.Y,
		rayUpOffset,
		rayDownLength,
		rayParams,
		center.Y,
		Vector3.new(0, 1, 0)
	)

	-- 閉じた輪郭点列を構築：中心 → 左辺 → 円弧（左→右） → 右辺 → （中心へ閉じる）
	local ringPoints: { Vector3 } = { centerPos }
	local ringNormals: { Vector3 } = { centerNormal }
	local leftDirXZ = baseDirXZ * math.cos(-halfAngleRad) + worldRightXZ * math.sin(-halfAngleRad)
	local rightDirXZ = baseDirXZ * math.cos(halfAngleRad) + worldRightXZ * math.sin(halfAngleRad)
	local sideDivs = DEFAULTS.SECTOR_SIDE_DIVISIONS
	local i: number

	for i = 1, sideDivs - 1 do
		local dist = safeRadius * (i / sideDivs)
		local p = center + leftDirXZ * dist
		local gPos, gNorm = sampleGroundPoint(p.X, p.Z, centerPos.Y, rayUpOffset, rayDownLength, rayParams, centerPos.Y, centerNormal)
		table.insert(ringPoints, gPos)
		table.insert(ringNormals, gNorm)
	end

	for i = 0, arcSegs do
		local theta = -halfAngleRad + (i / arcSegs) * (halfAngleRad * 2)
		local dirXZ = baseDirXZ * math.cos(theta) + worldRightXZ * math.sin(theta)
		local p = center + dirXZ * safeRadius
		local gPos, gNorm = sampleGroundPoint(p.X, p.Z, centerPos.Y, rayUpOffset, rayDownLength, rayParams, centerPos.Y, centerNormal)
		table.insert(ringPoints, gPos)
		table.insert(ringNormals, gNorm)
	end

	for i = sideDivs - 1, 1, -1 do
		local dist = safeRadius * (i / sideDivs)
		local p = center + rightDirXZ * dist
		local gPos, gNorm = sampleGroundPoint(p.X, p.Z, centerPos.Y, rayUpOffset, rayDownLength, rayParams, centerPos.Y, centerNormal)
		table.insert(ringPoints, gPos)
		table.insert(ringNormals, gNorm)
	end

	local avgNormal, avgY = computeAverageNormalAndHeight(ringPoints, ringNormals)
	local planeOrigin = Vector3.new(centerPos.X, math.max(centerPos.Y, avgY), centerPos.Z) + avgNormal * DEFAULTS.SURFACE_OFFSET
	local planeFwd = projectUnitOnPlane(baseDirXZ, avgNormal, Vector3.new(0, 0, -1))
	local planeRight = planeFwd:Cross(avgNormal).Unit

	local visual = acquireSectorVisual()
	ensureSectorSliceCapacity(visual, sliceCount)
	visual.activeSliceCount = sliceCount
	applyBeamRing(visual.ring, ringPoints, ringNormals, ringColor, ringWidth, 0)

	local stepAngle = (halfAngleRad * 2) / sliceCount
	for i = 1, sliceCount do
		local a0 = -halfAngleRad + (i - 1) * stepAngle
		local a1 = a0 + stepAngle
		placeSectorWedgePair(visual.basePairs[i], planeOrigin, avgNormal, planeFwd, planeRight, a0, a1, safeRadius, color, baseTrans)
		visual.fillPairs[i].left.Transparency = 1
		visual.fillPairs[i].right.Transparency = 1
	end
	for i = sliceCount + 1, #visual.basePairs do
		visual.basePairs[i].left.Transparency = 1
		visual.basePairs[i].right.Transparency = 1
		visual.fillPairs[i].left.Transparency = 1
		visual.fillPairs[i].right.Transparency = 1
	end

	local entry: ActiveTelegraph = {
		shape = "Sector",
		active = true,
		completed = false,
		cancelled = false,
		startTime = os.clock(),
		durationSec = safeDurationFrames / FRAME_RATE,
		fadeOutSec = fadeOutFrames / FRAME_RATE,
		flashSec = DEFAULTS.FLASH_FRAMES / FRAME_RATE,
		completeTime = 0,
		baseColor = color,
		fillColor = fillColor,
		ringColor = ringColor,
		baseTransparency = baseTrans,
		fillTransparency = fillTrans,
		onComplete = onComplete,
		circleVisual = nil,
		circleRadius = 0,
		circleFillCFrame = nil,
		sectorVisual = visual,
		sectorOrigin = planeOrigin,
		sectorUp = avgNormal,
		sectorFwd = planeFwd,
		sectorRight = planeRight,
		sectorRadius = safeRadius,
		sectorHalfAngleRad = halfAngleRad,
		sectorSliceCount = sliceCount,
		sectorFillDir = fillDirection,
		rectVisual = nil,
		rectPlaneCenter = nil,
		rectFrontCenter = nil,
		rectBackCenter = nil,
		rectUp = nil,
		rectFwd = nil,
		rectRight = nil,
		rectLength = 0,
		rectWidth = 0,
		rectFillDir = "FrontToBack",
	}

	table.insert(activeTelegraphs, entry)
	ensureRenderLoopRunning()
	return createHandle(entry)
end

--------------------------------------------------------------------------------
-- 公開 API：3. 矩形（Rectangle）※位置引数なし・発生側の位置と正面を自動取得
--------------------------------------------------------------------------------

function GroundAoeTelegraph.playRectangle(
	length: number,
	width: number,
	angleOffsetDeg: number,
	durationFrames: number,
	options: RectangleOptions?
): TelegraphHandle
	local safeLength = math.max(0.3, length)
	local safeWidth = math.max(0.3, width)
	local safeDurationFrames = math.max(1, math.floor(durationFrames + 0.5))
	local fillDir: RectangleFillDirection = if options and options.fillDirection then options.fillDirection else "FrontToBack"
	local startOffset = if options and options.startOffset ~= nil then options.startOffset else 0
	local color, fillColor, ringColor, baseTrans, fillTrans, ringWidth, fadeOutFrames, onComplete =
		resolveCommonVisualOptions(options)

	local originPos: Vector3
	local baseFwdXZ: Vector3
	if options and options._overrideOrigin and options._overrideDirection then
		originPos = options._overrideOrigin
		baseFwdXZ = rotateHorizontalDirection(options._overrideDirection, 0)
	else
		local caster = resolveCasterModel(options)
		local casterPos, casterLook = resolveCasterTransform(caster)
		originPos = casterPos
		baseFwdXZ = rotateHorizontalDirection(casterLook, angleOffsetDeg)
	end
	local rightXZ = Vector3.new(-baseFwdXZ.Z, 0, baseFwdXZ.X).Unit
	local frontOrigin = originPos + baseFwdXZ * startOffset
	local halfWidth = safeWidth * 0.5

	local maxExtent = math.max(safeLength, safeWidth)
	local rayParams = buildGroundRaycastParams()
	local rayUpOffset = math.max(maxExtent * 1.5, 20)
	local rayDownLength = rayUpOffset + math.max(maxExtent * 2.0, 40)

	local frontGround, frontNormal = sampleGroundPoint(
		frontOrigin.X,
		frontOrigin.Z,
		frontOrigin.Y,
		rayUpOffset,
		rayDownLength,
		rayParams,
		frontOrigin.Y,
		Vector3.new(0, 1, 0)
	)
	local midWorld = frontOrigin + baseFwdXZ * (safeLength * 0.5)
	local midGround, midNormal = sampleGroundPoint(
		midWorld.X,
		midWorld.Z,
		frontGround.Y,
		rayUpOffset,
		rayDownLength,
		rayParams,
		frontGround.Y,
		frontNormal
	)

	-- 閉じた長方形輪郭をサンプリング：手前左 → 左辺 → 奥左 → 奥辺 → 奥右 → 右辺 → 手前右 → 手前辺
	local longDivs = if options and options.segmentCount
		then math.clamp(math.floor(options.segmentCount + 0.5), 2, 14)
		else DEFAULTS.RECT_LONG_DIVISIONS
	local shortDivs = DEFAULTS.RECT_SHORT_DIVISIONS
	local ringPoints: { Vector3 } = {}
	local ringNormals: { Vector3 } = {}
	local allPoints: { Vector3 } = { midGround }
	local allNormals: { Vector3 } = { midNormal }
	local i: number

	local function pushBoundarySample(worldPt: Vector3)
		local gPos, gNorm = sampleGroundPoint(
			worldPt.X,
			worldPt.Z,
			frontGround.Y,
			rayUpOffset,
			rayDownLength,
			rayParams,
			frontGround.Y,
			frontNormal
		)
		table.insert(ringPoints, gPos)
		table.insert(ringNormals, gNorm)
		table.insert(allPoints, gPos)
		table.insert(allNormals, gNorm)
	end

	-- 左辺：手前左 (0) → 奥左 (longDivs - 1)
	for i = 0, longDivs - 1 do
		local t = i / longDivs
		pushBoundarySample(frontOrigin - rightXZ * halfWidth + baseFwdXZ * (safeLength * t))
	end
	-- 奥辺：奥左 (0) → 奥右 (shortDivs - 1)
	for i = 0, shortDivs - 1 do
		local t = i / shortDivs
		pushBoundarySample(frontOrigin + baseFwdXZ * safeLength + rightXZ * (-halfWidth + safeWidth * t))
	end
	-- 右辺：奥右 (0) → 手前右 (longDivs - 1)
	for i = 0, longDivs - 1 do
		local t = 1 - (i / longDivs)
		pushBoundarySample(frontOrigin + rightXZ * halfWidth + baseFwdXZ * (safeLength * t))
	end
	-- 手前辺：手前右 (0) → 手前左 (shortDivs - 1)
	for i = 0, shortDivs - 1 do
		local t = 1 - (i / shortDivs)
		pushBoundarySample(frontOrigin + rightXZ * (-halfWidth + safeWidth * t))
	end

	local avgNormal, avgY = computeAverageNormalAndHeight(allPoints, allNormals)
	local planeFwd = projectUnitOnPlane(baseFwdXZ, avgNormal, Vector3.new(0, 0, -1))
	local planeRight = planeFwd:Cross(avgNormal).Unit
	local planeCenter = Vector3.new(midGround.X, math.max(midGround.Y, avgY), midGround.Z) + avgNormal * DEFAULTS.SURFACE_OFFSET
	local planeFrontCenter = planeCenter - planeFwd * (safeLength * 0.5)
	local planeBackCenter = planeCenter + planeFwd * (safeLength * 0.5)

	local visual = acquireRectangleVisual()
	applyBeamRing(visual.ring, ringPoints, ringNormals, ringColor, ringWidth, 0)

	visual.basePart.Color = color
	visual.basePart.Transparency = baseTrans
	visual.basePart.Size = Vector3.new(safeWidth, DEFAULTS.RECT_THICKNESS, safeLength)
	visual.basePart.CFrame = CFrame.fromMatrix(planeCenter, planeRight, avgNormal, -planeFwd)

	local entry: ActiveTelegraph = {
		shape = "Rectangle",
		active = true,
		completed = false,
		cancelled = false,
		startTime = os.clock(),
		durationSec = safeDurationFrames / FRAME_RATE,
		fadeOutSec = fadeOutFrames / FRAME_RATE,
		flashSec = DEFAULTS.FLASH_FRAMES / FRAME_RATE,
		completeTime = 0,
		baseColor = color,
		fillColor = fillColor,
		ringColor = ringColor,
		baseTransparency = baseTrans,
		fillTransparency = fillTrans,
		onComplete = onComplete,
		circleVisual = nil,
		circleRadius = 0,
		circleFillCFrame = nil,
		sectorVisual = nil,
		sectorOrigin = nil,
		sectorUp = nil,
		sectorFwd = nil,
		sectorRight = nil,
		sectorRadius = 0,
		sectorHalfAngleRad = 0,
		sectorSliceCount = 0,
		sectorFillDir = "Radial",
		rectVisual = visual,
		rectPlaneCenter = planeCenter,
		rectFrontCenter = planeFrontCenter,
		rectBackCenter = planeBackCenter,
		rectUp = avgNormal,
		rectFwd = planeFwd,
		rectRight = planeRight,
		rectLength = safeLength,
		rectWidth = safeWidth,
		rectFillDir = fillDir,
	}

	updateRectangleFillVisual(entry, 0, fillColor, fillTrans)
	table.insert(activeTelegraphs, entry)
	ensureRenderLoopRunning()
	return createHandle(entry)
end

--------------------------------------------------------------------------------
-- 公開 API：4. 発生主体バインドヘルパー（敵 NPC・他キャラ用）
--------------------------------------------------------------------------------

local function mergeCasterOption<T>(caster: Model, options: T?): T
	local merged: { [string]: any } = {}
	if options then
		for k, v in pairs(options :: any) do
			merged[k] = v
		end
	end
	if merged.caster == nil then
		merged.caster = caster
	end
	return merged :: any
end

function GroundAoeTelegraph.forCaster(casterModel: Model): CasterBoundTelegraph
	local bound: CasterBoundTelegraph = {
		playCircle = function(
			_self: CasterBoundTelegraph,
			center: Vector3,
			radius: number,
			durationFrames: number,
			options: TelegraphOptions?
		): TelegraphHandle
			return GroundAoeTelegraph.playCircle(center, radius, durationFrames, mergeCasterOption(casterModel, options))
		end,
		play = function(
			_self: CasterBoundTelegraph,
			center: Vector3,
			radius: number,
			durationFrames: number,
			options: TelegraphOptions?
		): TelegraphHandle
			return GroundAoeTelegraph.playCircle(center, radius, durationFrames, mergeCasterOption(casterModel, options))
		end,
		playSector = function(
			_self: CasterBoundTelegraph,
			center: Vector3,
			radius: number,
			durationFrames: number,
			angleDeg: number,
			fillDirection: SectorFillDirection,
			options: SectorOptions?
		): TelegraphHandle
			return GroundAoeTelegraph.playSector(
				center,
				radius,
				durationFrames,
				angleDeg,
				fillDirection,
				mergeCasterOption(casterModel, options)
			)
		end,
		playRectangle = function(
			_self: CasterBoundTelegraph,
			length: number,
			width: number,
			angleOffsetDeg: number,
			durationFrames: number,
			options: RectangleOptions?
		): TelegraphHandle
			return GroundAoeTelegraph.playRectangle(
				length,
				width,
				angleOffsetDeg,
				durationFrames,
				mergeCasterOption(casterModel, options)
			)
		end,
	}
	return bound
end

return GroundAoeTelegraph
