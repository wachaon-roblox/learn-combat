--!strict
--[[
	GroundAoeServer.luau

	【機能概要】
	- サーバー側から地形追従 AoE 予兆（円・扇型・矩形）を全クライアントへ一斉同期配信する共通モジュール
	- 矩形や向き未指定の扇型はサーバー側で発生主体の位置・正面方向を確定して配信し、クライアント間の位置ズレを防止
	- 指定フレーム数（60F = 1秒）後にサーバー側 onComplete コールバック（攻撃判定等）を実行、途中キャンセル時は中断配信＆発火抑止
]]

-- 1. サービスの取得
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- 2. モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))
local GroundAoeTelegraph = require(ReplicatedStorage:WaitForChild("GroundAoeTelegraph"))

-- 3. 親オブジェクト経由の取得
local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local combatActionEvent = remotesFolder:WaitForChild("CombatAction") :: RemoteEvent

-- 4. 定数
local FRAME_RATE = CombatConfig.FRAME_RATE

-- 型定義
export type SectorFillDirection = GroundAoeTelegraph.SectorFillDirection
export type RectangleFillDirection = GroundAoeTelegraph.RectangleFillDirection

export type ServerTelegraphOptions = {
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

export type ServerSectorOptions = ServerTelegraphOptions & {
	direction: Vector3?,
	angleOffsetDeg: number?,
}

export type ServerRectangleOptions = ServerTelegraphOptions & {
	fillDirection: RectangleFillDirection?,
	startOffset: number?,
}

export type ServerAoeHandle = {
	Id: string,
	Cancel: (self: ServerAoeHandle) -> (),
	IsActive: (self: ServerAoeHandle) -> boolean,
}

export type CasterBoundServerAoe = {
	spawnCircle: (
		self: CasterBoundServerAoe,
		center: Vector3,
		radius: number,
		durationFrames: number,
		options: ServerTelegraphOptions?
	) -> ServerAoeHandle,
	spawnSector: (
		self: CasterBoundServerAoe,
		center: Vector3,
		radius: number,
		durationFrames: number,
		angleDeg: number,
		fillDirection: SectorFillDirection,
		options: ServerSectorOptions?
	) -> ServerAoeHandle,
	spawnRectangle: (
		self: CasterBoundServerAoe,
		length: number,
		width: number,
		angleOffsetDeg: number,
		durationFrames: number,
		options: ServerRectangleOptions?
	) -> ServerAoeHandle,
}

type ActiveServerAoe = {
	id: string,
	active: boolean,
	cancelled: boolean,
}

-- 5. ファイル内の変数
local GroundAoeServer = {}
local nextAoeSeq = 0
local activeServerAoes: { [string]: ActiveServerAoe } = {}

--------------------------------------------------------------------------------
-- 内部ヘルパー
--------------------------------------------------------------------------------

local function generateAoeId(): string
	nextAoeSeq += 1
	return "GroundAoe_" .. tostring(nextAoeSeq)
end

local function extractVisualOptionsPayload(options: ServerTelegraphOptions?): { [string]: any }
	local payload: { [string]: any } = {}
	if not options then
		return payload
	end
	if options.color ~= nil then
		payload.color = options.color
	end
	if options.fillColor ~= nil then
		payload.fillColor = options.fillColor
	end
	if options.ringColor ~= nil then
		payload.ringColor = options.ringColor
	end
	if options.baseTransparency ~= nil then
		payload.baseTransparency = options.baseTransparency
	end
	if options.fillTransparency ~= nil then
		payload.fillTransparency = options.fillTransparency
	end
	if options.ringWidth ~= nil then
		payload.ringWidth = options.ringWidth
	end
	if options.segmentCount ~= nil then
		payload.segmentCount = options.segmentCount
	end
	if options.fadeOutFrames ~= nil then
		payload.fadeOutFrames = options.fadeOutFrames
	end
	if options.caster ~= nil then
		payload.caster = options.caster
	end
	return payload
end

local function resolveModelTransform(caster: Model?): (Vector3, Vector3)
	local rootPart: Instance? = nil
	if caster then
		rootPart = caster:FindFirstChild("HumanoidRootPart") or caster.PrimaryPart
	end
	if rootPart and rootPart:IsA("BasePart") then
		local look = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z)
		if look.Magnitude > 1e-4 then
			return rootPart.Position, look.Unit
		end
		return rootPart.Position, Vector3.new(0, 0, -1)
	end
	return Vector3.zero, Vector3.new(0, 0, -1)
end

local function rotateHorizontal(dirXZ: Vector3, angleOffsetDeg: number): Vector3
	local flat = Vector3.new(dirXZ.X, 0, dirXZ.Z)
	local base = if flat.Magnitude > 1e-4 then flat.Unit else Vector3.new(0, 0, -1)
	if angleOffsetDeg == 0 then
		return base
	end
	local rotated = CFrame.Angles(0, -math.rad(angleOffsetDeg), 0):VectorToWorldSpace(base)
	return Vector3.new(rotated.X, 0, rotated.Z).Unit
end

local function registerAndSchedule(
	payload: { [string]: any },
	durationFrames: number,
	onComplete: (() -> ())?
): ServerAoeHandle
	local safeDurationFrames = math.max(1, math.floor(durationFrames + 0.5))
	local id = generateAoeId()
	local state: ActiveServerAoe = {
		id = id,
		active = true,
		cancelled = false,
	}

	payload.id = id
	payload.durationFrames = safeDurationFrames
	activeServerAoes[id] = state

	combatActionEvent:FireAllClients("SpawnGroundAoe", payload)

	task.delay(safeDurationFrames / FRAME_RATE, function()
		if not state.active or state.cancelled then
			return
		end
		state.active = false
		activeServerAoes[id] = nil
		if onComplete then
			onComplete()
		end
	end)

	local handle: ServerAoeHandle = {
		Id = id,
		Cancel = function(_self: ServerAoeHandle)
			GroundAoeServer.cancel(id)
		end,
		IsActive = function(_self: ServerAoeHandle): boolean
			return state.active and not state.cancelled
		end,
	}
	return handle
end

--------------------------------------------------------------------------------
-- 公開 API
--------------------------------------------------------------------------------

function GroundAoeServer.cancel(aoeId: string)
	local state = activeServerAoes[aoeId]
	if not state or not state.active then
		return
	end
	state.active = false
	state.cancelled = true
	activeServerAoes[aoeId] = nil
	combatActionEvent:FireAllClients("CancelGroundAoe", aoeId)
end

function GroundAoeServer.spawnCircle(
	center: Vector3,
	radius: number,
	durationFrames: number,
	options: ServerTelegraphOptions?
): ServerAoeHandle
	local payload: { [string]: any } = {
		shape = "Circle",
		center = center,
		radius = radius,
		options = extractVisualOptionsPayload(options),
	}
	return registerAndSchedule(payload, durationFrames, if options then options.onComplete else nil)
end

function GroundAoeServer.spawnSector(
	center: Vector3,
	radius: number,
	durationFrames: number,
	angleDeg: number,
	fillDirection: SectorFillDirection,
	options: ServerSectorOptions?
): ServerAoeHandle
	local optPayload = extractVisualOptionsPayload(options)
	local dirXZ: Vector3

	if options and options.direction and Vector3.new(options.direction.X, 0, options.direction.Z).Magnitude > 1e-4 then
		dirXZ = Vector3.new(options.direction.X, 0, options.direction.Z).Unit
	else
		local _, lookXZ = resolveModelTransform(if options then options.caster else nil)
		local offsetDeg = if options and options.angleOffsetDeg ~= nil then options.angleOffsetDeg else 0
		dirXZ = rotateHorizontal(lookXZ, offsetDeg)
	end
	optPayload.direction = dirXZ

	local payload: { [string]: any } = {
		shape = "Sector",
		center = center,
		radius = radius,
		angleDeg = angleDeg,
		fillDirection = fillDirection,
		options = optPayload,
	}
	return registerAndSchedule(payload, durationFrames, if options then options.onComplete else nil)
end

function GroundAoeServer.spawnRectangle(
	length: number,
	width: number,
	angleOffsetDeg: number,
	durationFrames: number,
	options: ServerRectangleOptions?
): ServerAoeHandle
	local optPayload = extractVisualOptionsPayload(options)
	local originPos, lookXZ = resolveModelTransform(if options then options.caster else nil)
	local dirXZ = rotateHorizontal(lookXZ, angleOffsetDeg)

	if options and options.fillDirection then
		optPayload.fillDirection = options.fillDirection
	end
	if options and options.startOffset ~= nil then
		optPayload.startOffset = options.startOffset
	end
	optPayload._overrideOrigin = originPos
	optPayload._overrideDirection = dirXZ

	local payload: { [string]: any } = {
		shape = "Rectangle",
		length = length,
		width = width,
		angleOffsetDeg = angleOffsetDeg,
		options = optPayload,
	}
	return registerAndSchedule(payload, durationFrames, if options then options.onComplete else nil)
end

local function mergeServerCaster<T>(caster: Model, options: T?): T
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

function GroundAoeServer.forCaster(casterModel: Model): CasterBoundServerAoe
	local bound: CasterBoundServerAoe = {
		spawnCircle = function(
			_self: CasterBoundServerAoe,
			center: Vector3,
			radius: number,
			durationFrames: number,
			options: ServerTelegraphOptions?
		): ServerAoeHandle
			return GroundAoeServer.spawnCircle(center, radius, durationFrames, mergeServerCaster(casterModel, options))
		end,
		spawnSector = function(
			_self: CasterBoundServerAoe,
			center: Vector3,
			radius: number,
			durationFrames: number,
			angleDeg: number,
			fillDirection: SectorFillDirection,
			options: ServerSectorOptions?
		): ServerAoeHandle
			return GroundAoeServer.spawnSector(
				center,
				radius,
				durationFrames,
				angleDeg,
				fillDirection,
				mergeServerCaster(casterModel, options)
			)
		end,
		spawnRectangle = function(
			_self: CasterBoundServerAoe,
			length: number,
			width: number,
			angleOffsetDeg: number,
			durationFrames: number,
			options: ServerRectangleOptions?
		): ServerAoeHandle
			return GroundAoeServer.spawnRectangle(
				length,
				width,
				angleOffsetDeg,
				durationFrames,
				mergeServerCaster(casterModel, options)
			)
		end,
	}
	return bound
end

return GroundAoeServer
