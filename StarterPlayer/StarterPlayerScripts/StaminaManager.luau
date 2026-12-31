--!strict
--[[
	StaminaManager.luau

	【機能概要】
	- プレイヤーのスタミナ値およびスタミナ状態をクライアント側で一元管理するモジュール
	- ドッジ・スプリントだけでなく、今後の攻撃・ガード・アビリティ等のアクションからも共通利用可能

	【状態管理 (State)】
	- "Normal": 通常状態。スタミナ残量に応じてアクション実行・スタミナ消費が可能。
	- "Burnout": バーンアウト状態。
	  ※重要: バーンアウト中は完全に回復（解除）されるまでスタミナ消費アクションは一切使用不可。
]]

-- サービスの取得
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- モジュールスクリプトの取得
local CombatConfig = require(ReplicatedStorage:WaitForChild("CombatConfig"))

-- 親オブジェクト経由の取得
local LocalPlayer = Players.LocalPlayer

-- 定数
local STAMINA_CFG = CombatConfig.STAMINA_SETTINGS

local CONFIG = {
	MaxStamina = STAMINA_CFG.MAX_STAMINA,
	InitialStamina = STAMINA_CFG.INITIAL_STAMINA,

	Attributes = {
		Stamina = "Stamina",
		Burnout = "burnout",
		BurnoutAlt = "Burnout",
		IsBurnout = "IsBurnout",
	},

	RemoteEventName = "DashStaminaEvent",
}

-- 型定義
export type StaminaStateType = "Normal" | "Burnout"

-- ファイル内の変数
local StaminaManager = {}

local currentStamina: number = CONFIG.InitialStamina
local currentBurnout: number = 100
local isBurnout: boolean = false
local currentState: StaminaStateType = "Normal"

-- イベントリスナー
local staminaChangedCallbacks: { (stamina: number, maxStamina: number) -> () } = {}
local stateChangedCallbacks: { (newState: StaminaStateType, oldState: StaminaStateType) -> () } = {}
local burnoutChangedCallbacks: { (burnout: number) -> () } = {}

StaminaManager.StateType = {
	Normal = "Normal" :: StaminaStateType,
	Burnout = "Burnout" :: StaminaStateType,
}

--------------------------------------------------------------------------------
-- 通信用 RemoteEvent の取得
--------------------------------------------------------------------------------
local function getRemoteEvent(): RemoteEvent?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if remotes then
		local event = remotes:FindFirstChild(CONFIG.RemoteEventName)
		if event and event:IsA("RemoteEvent") then
			return event
		end
	end
	local fallback = ReplicatedStorage:FindFirstChild(CONFIG.RemoteEventName)
	if fallback and fallback:IsA("RemoteEvent") then
		return fallback
	end
	return nil
end

--------------------------------------------------------------------------------
-- UI（StaminaBar）への通知ヘルパー
--------------------------------------------------------------------------------
local function notifyUI(stamina: number, burnout: number, burnoutActive: boolean)
	local gUpdate = (_G :: any).update
	local sUpdate = (shared :: any).update
	if typeof(gUpdate) == "table" and typeof(gUpdate.staminaBar) == "function" then
		(gUpdate.staminaBar :: (number, number, boolean) -> ())(stamina, burnout, burnoutActive)
	elseif typeof(sUpdate) == "table" and typeof(sUpdate.staminaBar) == "function" then
		(sUpdate.staminaBar :: (number, number, boolean) -> ())(stamina, burnout, burnoutActive)
	end
end

--------------------------------------------------------------------------------
-- 内部状態の同期 & 更新
--------------------------------------------------------------------------------
local function updateInternalState(newStamina: number, newBurnout: number, newIsBurnout: boolean)
	local oldStamina = currentStamina
	local oldBurnout = currentBurnout
	local oldState = currentState

	currentStamina = math.clamp(newStamina, 0, CONFIG.MaxStamina)
	currentBurnout = math.clamp(newBurnout, 0, 100)
	isBurnout = newIsBurnout
	currentState = newIsBurnout and StaminaManager.StateType.Burnout or StaminaManager.StateType.Normal

	if oldStamina ~= currentStamina then
		for _, cb in ipairs(staminaChangedCallbacks) do
			task.spawn(cb, currentStamina, CONFIG.MaxStamina)
		end
	end

	if oldBurnout ~= currentBurnout then
		for _, cb in ipairs(burnoutChangedCallbacks) do
			task.spawn(cb, currentBurnout)
		end
	end

	if oldState ~= currentState then
		for _, cb in ipairs(stateChangedCallbacks) do
			task.spawn(cb, currentState, oldState)
		end
	end

	notifyUI(currentStamina, currentBurnout, isBurnout)
end

--------------------------------------------------------------------------------
-- サーバー属性 (Attributes) の同期監視
--------------------------------------------------------------------------------
local function pullFromAttributes()
	local sAttr = LocalPlayer:GetAttribute(CONFIG.Attributes.Stamina)
	local bAttr = LocalPlayer:GetAttribute(CONFIG.Attributes.Burnout)
		or LocalPlayer:GetAttribute(CONFIG.Attributes.BurnoutAlt)
	local isBAttr = LocalPlayer:GetAttribute(CONFIG.Attributes.IsBurnout)

	local s = typeof(sAttr) == "number" and sAttr or currentStamina
	local b = typeof(bAttr) == "number" and bAttr or 100
	local isB = false
	if typeof(isBAttr) == "boolean" then
		isB = isBAttr
	else
		isB = (b < 100)
	end

	updateInternalState(s, b, isB)
end

LocalPlayer:GetAttributeChangedSignal(CONFIG.Attributes.Stamina):Connect(pullFromAttributes)
LocalPlayer:GetAttributeChangedSignal(CONFIG.Attributes.Burnout):Connect(pullFromAttributes)
LocalPlayer:GetAttributeChangedSignal(CONFIG.Attributes.BurnoutAlt):Connect(pullFromAttributes)
LocalPlayer:GetAttributeChangedSignal(CONFIG.Attributes.IsBurnout):Connect(pullFromAttributes)

pullFromAttributes()

--------------------------------------------------------------------------------
-- 公開 API: 状態取得
--------------------------------------------------------------------------------

function StaminaManager.GetState(): StaminaStateType
	return currentState
end

function StaminaManager.IsBurnout(): boolean
	if isBurnout then
		return true
	end
	local isB = LocalPlayer:GetAttribute(CONFIG.Attributes.IsBurnout)
	if typeof(isB) == "boolean" and isB then
		return true
	end
	local bAttr = LocalPlayer:GetAttribute(CONFIG.Attributes.Burnout)
		or LocalPlayer:GetAttribute(CONFIG.Attributes.BurnoutAlt)
	if typeof(bAttr) == "number" and bAttr < 100 then
		return true
	end
	return false
end

function StaminaManager.HasStamina(): boolean
	if StaminaManager.IsBurnout() then
		return false
	end
	return StaminaManager.GetStamina() > 0
end

function StaminaManager.GetStamina(): number
	local attr = LocalPlayer:GetAttribute(CONFIG.Attributes.Stamina)
	if typeof(attr) == "number" then
		currentStamina = attr
		return attr
	end
	return currentStamina
end

function StaminaManager.GetMaxStamina(): number
	local attr = LocalPlayer:GetAttribute("MaxStamina")
	if typeof(attr) == "number" then
		return attr
	end
	return CONFIG.MaxStamina
end

function StaminaManager.GetBurnout(): number
	local bAttr = LocalPlayer:GetAttribute(CONFIG.Attributes.Burnout)
		or LocalPlayer:GetAttribute(CONFIG.Attributes.BurnoutAlt)
	if typeof(bAttr) == "number" then
		currentBurnout = bAttr
		return bAttr
	end
	return currentBurnout
end

function StaminaManager.GetStaminaPercent(): number
	local max = StaminaManager.GetMaxStamina()
	if max <= 0 then
		return 0
	end
	return math.clamp(StaminaManager.GetStamina() / max, 0, 1)
end

function StaminaManager.GetBurnoutPercent(): number
	return math.clamp(StaminaManager.GetBurnout() / 100, 0, 1)
end

--------------------------------------------------------------------------------
-- 公開 API: 消費可否判定
--------------------------------------------------------------------------------

function StaminaManager.CanConsume(amount: number?): boolean
	local cost = amount or 1
	if StaminaManager.IsBurnout() then
		return false
	end
	return StaminaManager.GetStamina() >= cost
end

function StaminaManager.CanConsumePartial(_amount: number?): boolean
	if StaminaManager.IsBurnout() then
		return false
	end
	return StaminaManager.GetStamina() > 0
end

--------------------------------------------------------------------------------
-- 公開 API: スタミナ消費 & 設定
--------------------------------------------------------------------------------

function StaminaManager.SetStamina(newStamina: number)
	local clamped = math.floor(math.clamp(newStamina, 0, CONFIG.MaxStamina))
	local willBurnout = (clamped <= 0)

	LocalPlayer:SetAttribute(CONFIG.Attributes.Stamina, clamped)

	if willBurnout then
		LocalPlayer:SetAttribute(CONFIG.Attributes.IsBurnout, true)
		LocalPlayer:SetAttribute(CONFIG.Attributes.Burnout, 0)
		LocalPlayer:SetAttribute(CONFIG.Attributes.BurnoutAlt, 0)
		updateInternalState(0, 0, true)
		notifyUI(0, 0, true)
	else
		updateInternalState(clamped, currentBurnout, isBurnout)
		notifyUI(clamped, currentBurnout, isBurnout)
	end

	local remoteEvent = getRemoteEvent()
	if remoteEvent then
		remoteEvent:FireServer(clamped)
	end
end

function StaminaManager.Consume(amount: number): (boolean, number)
	if StaminaManager.IsBurnout() then
		return false, StaminaManager.GetStamina()
	end

	local current = StaminaManager.GetStamina()
	if current <= 0 then
		return false, 0
	end

	local nextStamina = math.max(0, current - amount)
	StaminaManager.SetStamina(nextStamina)
	return true, nextStamina
end

--------------------------------------------------------------------------------
-- 公開 API: イベントリスナー登録
--------------------------------------------------------------------------------

function StaminaManager.OnStaminaChanged(callback: (stamina: number, maxStamina: number) -> ()): () -> ()
	table.insert(staminaChangedCallbacks, callback)
	return function()
		local idx = table.find(staminaChangedCallbacks, callback)
		if idx then
			table.remove(staminaChangedCallbacks, idx)
		end
	end
end

function StaminaManager.OnStateChanged(callback: (newState: StaminaStateType, oldState: StaminaStateType) -> ()): () -> ()
	table.insert(stateChangedCallbacks, callback)
	return function()
		local idx = table.find(stateChangedCallbacks, callback)
		if idx then
			table.remove(stateChangedCallbacks, idx)
		end
	end
end

function StaminaManager.OnBurnoutChanged(callback: (burnout: number) -> ()): () -> ()
	table.insert(burnoutChangedCallbacks, callback)
	return function()
		local idx = table.find(burnoutChangedCallbacks, callback)
		if idx then
			table.remove(burnoutChangedCallbacks, idx)
		end
	end
end

--------------------------------------------------------------------------------
-- グローバルアクセス共有 (_G / shared)
--------------------------------------------------------------------------------
_G.StaminaManager = StaminaManager
shared.StaminaManager = StaminaManager

return StaminaManager
