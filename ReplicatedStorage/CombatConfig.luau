--!strict
-- 戦闘アクションのダメージ・当たり判定・ガード有利・やられモーション・移動・前進・アニメーションID設定モジュール
-- ※ このファイル冒頭の設定テーブルの数値を変更するだけで、攻撃力・ガードバック・有利硬直・当たり判定等を自由に調整できます

export type HitReactionKey = "Small" | "Medium" | "Large"

export type HitReactionConfig = {
	NAME: string,
	ANIMATION_ID: string,
	DURATION: number,
	STUN_DURATION: number,
	KNOCKBACK_SPEED: number,
	KNOCKBACK_DURATION: number,
}

export type AttackHitboxConfig = {
	DAMAGE: number,
	REACTION: HitReactionKey,
	HITBOX_SIZE: Vector3,
	HITBOX_OFFSET: CFrame,
	ACTIVE_START: number,
	ACTIVE_END: number,
	GUARD_BREAK: boolean,
}

export type ComboAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	CANCEL_TIME: number,
	TRAIL_START_RATIO: number,
	TRAIL_END_RATIO: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type KickAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	COOLDOWN: number,
	FADE_TIME: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

local CombatConfig = {
	-- ========================================
	-- ガード防御・ガードバック・ガード側有利フレーム設定テーブル
	-- ========================================
	GUARD_SETTINGS = {
		BLOCK_DAMAGE_MULTIPLIER = 0, -- 剣撃ガード時のダメージ倍率（0 = 完全防御）
		GUARD_ANGLE_DOT = 0.2, -- 正面ガードが成立する角度しきい値（1 = 真正面のみ, 0 = 左右90度まで）
		-- ガード側（防御成功した側）への微量ガードバック＆短い硬直
		GUARD_PUSHBACK_SPEED = 10, -- ガードした瞬間の微量ガードバック速度 [studs/sec]
		GUARD_PUSHBACK_DURATION = 0.09, -- ガードバック継続時間 [秒]（約 0.9 スタッド後退）
		DEFENDER_GUARD_STUN = 0.16, -- ガード側の硬直時間 [秒]（短め）
		-- 攻撃側（剣撃をガードされた側）への弾かれ硬直＆軽い反動（ATTACKER > DEFENDER でガード側有利！）
		ATTACKER_RECOIL_STUN = 0.55, -- 攻撃側の弾かれ硬直時間 [秒]（ガード側より約 0.39 秒長く不利になる）
		ATTACKER_RECOIL_REACTION = "Small" :: HitReactionKey, -- 弾かれた側のモーション
		ATTACKER_RECOIL_PUSHBACK_SPEED = 8, -- 弾かれた側の軽い反動速度 [studs/sec]
		ATTACKER_RECOIL_PUSHBACK_DURATION = 0.10, -- 反動継続時間 [秒]
	},

	-- ========================================
	-- ダメージ・当たり判定設定テーブル（ここを変更して調整できます）
	-- ========================================
	SHOW_HITBOX_DEBUG = false, -- true にすると攻撃の当たり判定ボックスを赤い半透明で可視化します

	ATTACK_HITBOXES = {
		-- 1撃目（右上→左下振り下ろし）
		Slash1 = {
			DAMAGE = 30, -- 与えるダメージ
			REACTION = "Small", -- やられモーション: "Small" / "Medium" / "Large"
			HITBOX_SIZE = Vector3.new(4.8, 4.5, 5.2), -- 当たり判定ボックスの大きさ [studs]
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2), -- キャラ正面基準のオフセット
			ACTIVE_START = 0.12, -- 当たり判定の開始時間 [秒]
			ACTIVE_END = 0.30, -- 当たり判定の終了時間 [秒]
			GUARD_BREAK = false, -- 盾ガードで防げる剣撃
		},
		-- 2撃目（左→右水平斬り）
		Slash2 = {
			DAMAGE = 30,
			REACTION = "Medium",
			HITBOX_SIZE = Vector3.new(5.6, 4.0, 5.2),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 0.10,
			ACTIVE_END = 0.30,
			GUARD_BREAK = false,
		},
		-- 3撃目（時計回り回転→左上→右下振り下ろし）
		Slash3 = {
			DAMAGE = 30,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(5.8, 5.0, 5.8),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.5),
			ACTIVE_START = 0.30,
			ACTIVE_END = 0.54,
			GUARD_BREAK = false,
		},
		-- 前蹴り（右クリック押下中 + 左クリック）
		Kick = {
			DAMAGE = 30,
			REACTION = "Medium",
			HITBOX_SIZE = Vector3.new(3.8, 4.2, 4.6),
			HITBOX_OFFSET = CFrame.new(0, -0.2, -2.8),
			ACTIVE_START = 0.14,
			ACTIVE_END = 0.34,
			GUARD_BREAK = true, -- 前蹴りは盾ガードを崩す
		},
	} :: { [string]: AttackHitboxConfig },

	-- ========================================
	-- やられモーション（小・中・大）設定テーブル
	-- ========================================
	HIT_REACTIONS = {
		Small = {
			NAME = "HitReact_Small",
			ANIMATION_ID = "rbxassetid://130184290550544",
			DURATION = 0.30, -- モーション長さ [秒]
			STUN_DURATION = 0.22, -- 被弾時の硬直時間 [秒]
			KNOCKBACK_SPEED = 10, -- 押し戻し速度 [studs/sec]
			KNOCKBACK_DURATION = 0.12, -- 押し戻し時間 [秒]
		},
		Medium = {
			NAME = "HitReact_Medium",
			ANIMATION_ID = "rbxassetid://110066931672621",
			DURATION = 0.46,
			STUN_DURATION = 0.38,
			KNOCKBACK_SPEED = 18,
			KNOCKBACK_DURATION = 0.16,
		},
		Large = {
			NAME = "HitReact_Large",
			ANIMATION_ID = "rbxassetid://76064191171145",
			DURATION = 0.68,
			STUN_DURATION = 0.58,
			KNOCKBACK_SPEED = 28,
			KNOCKBACK_DURATION = 0.22,
		},
	} :: { [HitReactionKey]: HitReactionConfig },

	-- ========================================
	-- 移動速度設定
	-- ========================================
	DEFAULT_WALK_SPEED = 16, -- 通常時の移動速度
	GUARD_SPEED_MULTIPLIER = 0.5, -- 盾ガード中の移動速度倍率（0.5 = 通常の半分）

	-- ========================================
	-- 盾ガードアニメーション設定
	-- ========================================
	GUARD_ANIMATION_ID = "rbxassetid://89016941449322", -- ShieldGuard
	GUARD_FADE_IN_TIME = 0.12,
	GUARD_FADE_OUT_TIME = 0.14,

	-- ========================================
	-- 前蹴り（右クリック押下中 + 左クリック）モーション・前進設定
	-- ========================================
	KICK_ATTACK = {
		NAME = "FrontKick",
		HIT_KEY = "Kick",
		ANIMATION_ID = "rbxassetid://103069933952935",
		DURATION = 0.56,
		COOLDOWN = 0.25,
		FADE_TIME = 0.06,
		LUNGE_DISTANCE = 3.5,
		LUNGE_SPEED = 16.0,
		LUNGE_START_DELAY = 0.08,
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: KickAttackConfig,

	-- ========================================
	-- 連撃（コンボ）共通設定
	-- ========================================
	MAX_COMBO_STEP = 3,
	COMBO_RESET_WINDOW = 0.55,
	COMBO_FINISH_COOLDOWN = 0.35,
	COMBO_BUFFER_RATIO = 0.35,
	SLASH_FADE_TIME = 0.06,
	SLASH_LOCK_JUMP = true,

	-- ========================================
	-- 連撃ごとのアニメーションID・自動前進（踏み込み）設定
	-- ========================================
	COMBO_ATTACKS = {
		[1] = {
			NAME = "Slash1_DownLeft",
			HIT_KEY = "Slash1",
			ANIMATION_ID = "rbxassetid://101202697548986",
			DURATION = 0.50,
			CANCEL_TIME = 0.35,
			TRAIL_START_RATIO = 0.24,
			TRAIL_END_RATIO = 0.62,
			LUNGE_DISTANCE = 4.0,
			LUNGE_SPEED = 18.0,
			LUNGE_START_DELAY = 0.08,
			LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		[2] = {
			NAME = "Slash2_HorizontalRight",
			HIT_KEY = "Slash2",
			ANIMATION_ID = "rbxassetid://94207046690937",
			DURATION = 0.48,
			CANCEL_TIME = 0.33,
			TRAIL_START_RATIO = 0.22,
			TRAIL_END_RATIO = 0.66,
			LUNGE_DISTANCE = 4.5,
			LUNGE_SPEED = 20.0,
			LUNGE_START_DELAY = 0.06,
			LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		[3] = {
			NAME = "Slash3_SpinDownRight",
			HIT_KEY = "Slash3",
			ANIMATION_ID = "rbxassetid://107136286986640",
			DURATION = 0.72,
			CANCEL_TIME = 0.72,
			TRAIL_START_RATIO = 0.38,
			TRAIL_END_RATIO = 0.72,
			LUNGE_DISTANCE = 5.5,
			LUNGE_SPEED = 15.0,
			LUNGE_START_DELAY = 0.10,
			LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
	} :: { [number]: ComboAttackConfig },
}

function CombatConfig.getAttackConfig(step: number): ComboAttackConfig
	return CombatConfig.COMBO_ATTACKS[step] or CombatConfig.COMBO_ATTACKS[1]
end

function CombatConfig.getHitboxConfig(hitKey: string): AttackHitboxConfig
	return CombatConfig.ATTACK_HITBOXES[hitKey] or CombatConfig.ATTACK_HITBOXES.Slash1
end

function CombatConfig.getHitReactionConfig(key: HitReactionKey): HitReactionConfig
	return CombatConfig.HIT_REACTIONS[key] or CombatConfig.HIT_REACTIONS.Small
end

function CombatConfig.getLungeDuration(step: number): number
	local cfg = CombatConfig.getAttackConfig(step)
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getMoveLockDuration(step: number): number
	local cfg = CombatConfig.getAttackConfig(step)
	local lungeEnd = cfg.LUNGE_START_DELAY + CombatConfig.getLungeDuration(step)
	return math.max(cfg.DURATION, lungeEnd)
end

function CombatConfig.getKickLungeDuration(): number
	local cfg = CombatConfig.KICK_ATTACK
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getKickMoveLockDuration(): number
	local cfg = CombatConfig.KICK_ATTACK
	local lungeEnd = cfg.LUNGE_START_DELAY + CombatConfig.getKickLungeDuration()
	return math.max(cfg.DURATION, lungeEnd)
end

return CombatConfig
