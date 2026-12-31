--!strict
-- プレイヤーのスポーン時に中世の剣（右手）と盾（左手）を自動装備するサーバー処理
-- ※ アニメーションのボーン名（MedievalSword / MedievalShield）と一致させて Motor6D 接続する

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- 型定義
type EquipmentSlot = {
	assetName: string,
	equippedName: string,
	partName: string,
	armNames: { string },
	armOffset: CFrame,
	jointName: string,
}

-- 定数
local EQUIPMENT_FOLDER_NAME = "Equipment"

-- 剣の向き: 刃先(+Y)を前方(-Z)から15度上向き、クロスガード幅(+X)を上下(+Y)方向へ揃える
local SWORD_BASE_ROT = CFrame.fromMatrix(
	Vector3.zero,
	Vector3.new(0, 1, 0),
	Vector3.new(0, 0, -1),
	Vector3.new(-1, 0, 0)
)
local SWORD_ARM_OFFSET = CFrame.new(0, -1.0, -0.15) * CFrame.Angles(math.rad(15), 0, 0) * SWORD_BASE_ROT

-- 盾の向き: 盾の表(-Z)を左腕の外側(-X)からやや前向き(20度)に構える
local SHIELD_ARM_OFFSET = CFrame.new(-0.52, -0.35, -0.10) * CFrame.Angles(0, math.rad(70), 0)

local EQUIPMENT_SLOTS: { EquipmentSlot } = {
	{
		assetName = "MedievalSword",
		equippedName = "EquippedMedievalSword",
		partName = "MedievalSword",
		armNames = { "Right Arm", "RightHand" },
		armOffset = SWORD_ARM_OFFSET,
		jointName = "SwordMotor6D",
	},
	{
		assetName = "MedievalShield",
		equippedName = "EquippedMedievalShield",
		partName = "MedievalShield",
		armNames = { "Left Arm", "LeftHand" },
		armOffset = SHIELD_ARM_OFFSET,
		jointName = "ShieldMotor6D",
	},
}

local function findArmPart(character: Model, armNames: { string }): BasePart?
	for _, name in armNames do
		local found = character:FindFirstChild(name)
		if found and found:IsA("BasePart") then
			return found
		end
	end
	return nil
end

local function prepareEquipmentPart(instance: Instance, targetPartName: string): BasePart?
	local primaryPart: BasePart? = nil

	if instance:IsA("BasePart") then
		primaryPart = instance
	elseif instance:IsA("Model") then
		primaryPart = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
		if primaryPart then
			instance.PrimaryPart = primaryPart
		end
	end

	if not primaryPart then
		return nil
	end

	-- AnimationTrack の Pose 名（MedievalSword / MedievalShield）と一致させる
	primaryPart.Name = targetPartName

	local parts: { BasePart } = {}
	if instance:IsA("BasePart") then
		table.insert(parts, instance)
	else
		for _, descendant in instance:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(parts, descendant)
			end
		end
	end

	for _, part in parts do
		part.Anchored = false
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true

		if part ~= primaryPart then
			local weld = Instance.new("WeldConstraint")
			weld.Name = "EquipmentInternalWeld"
			weld.Part0 = primaryPart
			weld.Part1 = part
			weld.Parent = part
		end
	end

	return primaryPart
end

local function equipSlot(character: Model, equipmentFolder: Instance, slot: EquipmentSlot)
	if character:FindFirstChild(slot.equippedName) then
		return
	end

	local template = equipmentFolder:FindFirstChild(slot.assetName)
	if not template then
		warn(
			string.format(
				"[EquipmentServer] Equipment asset '%s' not found in ReplicatedStorage.%s",
				slot.assetName,
				EQUIPMENT_FOLDER_NAME
			)
		)
		return
	end

	local armPart: BasePart? = findArmPart(character, slot.armNames)
	if not armPart then
		local waited = character:WaitForChild(slot.armNames[1], 5)
		if waited and waited:IsA("BasePart") then
			armPart = waited
		end
	end
	if not armPart then
		warn(string.format("[EquipmentServer] Could not find arm part for %s on %s", slot.assetName, character.Name))
		return
	end

	local clone = template:Clone()
	clone.Name = slot.equippedName

	local primaryPart = prepareEquipmentPart(clone, slot.partName)
	if not primaryPart then
		clone:Destroy()
		return
	end

	local gripAttachment = primaryPart:FindFirstChild("GripAttachment")
	local c0 = slot.armOffset
	local c1 = if gripAttachment and gripAttachment:IsA("Attachment")
		then gripAttachment.CFrame
		else CFrame.new()

	local targetWorldCFrame = armPart.CFrame * c0 * c1:Inverse()
	if clone:IsA("Model") then
		clone:PivotTo(targetWorldCFrame)
	elseif clone:IsA("BasePart") then
		clone.CFrame = targetWorldCFrame
	end

	clone.Parent = character

	local motor = Instance.new("Motor6D")
	motor.Name = slot.jointName
	motor.Part0 = armPart
	motor.Part1 = primaryPart
	motor.C0 = c0
	motor.C1 = c1
	motor.Parent = armPart
end

local function equipCharacter(player: Player, character: Model)
	if player:GetAttribute("IsLoggedIn") ~= true then
		return
	end

	local equipmentFolder = ReplicatedStorage:FindFirstChild(EQUIPMENT_FOLDER_NAME)
	if not equipmentFolder then
		equipmentFolder = ReplicatedStorage:WaitForChild(EQUIPMENT_FOLDER_NAME, 10)
	end
	if not equipmentFolder then
		warn("[EquipmentServer] ReplicatedStorage.Equipment folder not found")
		return
	end

	for _, slot in EQUIPMENT_SLOTS do
		equipSlot(character, equipmentFolder, slot)
	end
end

local function setupPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		task.defer(function()
			if character.Parent and player.Character == character then
				equipCharacter(player, character)
			end
		end)
	end)

	if player.Character then
		task.defer(function()
			if player.Character and player.Character.Parent then
				equipCharacter(player, player.Character)
			end
		end)
	end
end

for _, player in Players:GetPlayers() do
	setupPlayer(player)
end

Players.PlayerAdded:Connect(setupPlayer)
