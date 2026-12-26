--!strict
-- 中央エリアに設置された一方通行ポータル（Workspace.BlueBasePortal）から
-- 青い屋根の拠点（Workspace.ThreeLaneMap.BlueBaseSpawn）へワープさせるサーバー処理

-- サービスの取得
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

-- 親オブジェクト経由の取得
local playerEnteredMapEvent = ServerStorage:FindFirstChild("ThreeLanePlayerEntered") :: BindableEvent
if not playerEnteredMapEvent or not playerEnteredMapEvent:IsA("BindableEvent") then
	local bindable = Instance.new("BindableEvent")
	bindable.Name = "ThreeLanePlayerEntered"
	bindable.Parent = ServerStorage
	playerEnteredMapEvent = bindable
end

-- 定数
local PORTAL_MODEL_NAME = "BlueBasePortal"
local PORTAL_TRIGGER_NAME = "PortalTrigger"
local MAP_MODEL_NAME = "ThreeLaneMap"
local DEST_PART_NAME = "BlueBaseWarpDestination"
local WARP_COOLDOWN_SECONDS = 1.5
local FALLBACK_DEST_CFRAME = CFrame.lookAt(Vector3.new(0, 4.5, -296), Vector3.new(0, 4.5, -350))

-- ファイル内の変数
local lastWarpAt: { [Player]: number } = {}
local boundTriggers: { [BasePart]: boolean } = {}

local function getDestinationCFrame(): CFrame
	local mapModel = Workspace:FindFirstChild(MAP_MODEL_NAME)
	local destPart = if mapModel then mapModel:FindFirstChild(DEST_PART_NAME, true) else nil
	if destPart and destPart:IsA("BasePart") then
		return destPart.CFrame + Vector3.new(0, 3.5, 0)
	end
	return FALLBACK_DEST_CFRAME
end

local function onPortalTouched(hit: BasePart)
	local character = hit:FindFirstAncestorOfClass("Model")
	if not character then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") then
		return
	end

	local now = os.clock()
	local prev = lastWarpAt[player]
	if prev and (now - prev) < WARP_COOLDOWN_SECONDS then
		return
	end
	lastWarpAt[player] = now

	local destCF = getDestinationCFrame()
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	character:PivotTo(destCF)
	playerEnteredMapEvent:Fire(player)
end

local function tryBindPortal(portalModel: Instance)
	if not portalModel or portalModel.Name ~= PORTAL_MODEL_NAME then
		return
	end
	local trigger = portalModel:FindFirstChild(PORTAL_TRIGGER_NAME, true)
	if trigger and trigger:IsA("BasePart") and not boundTriggers[trigger] then
		boundTriggers[trigger] = true
		trigger.Touched:Connect(onPortalTouched)
	end
end

local existingPortal = Workspace:FindFirstChild(PORTAL_MODEL_NAME)
if existingPortal then
	tryBindPortal(existingPortal)
end

Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == PORTAL_MODEL_NAME then
		task.defer(function()
			tryBindPortal(child)
		end)
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	lastWarpAt[player] = nil
end)
