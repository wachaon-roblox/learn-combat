--!strict
-- 戦闘アクションのダメージ・当たり判定・ガード有利・やられモーション・SFX・NPC AI・スタミナ/バーンアウト・移動/ドッジ/スプリント・アニメーションID設定モジュール
-- ※ このファイル冒頭の設定テーブルの数値を変更するだけで、攻撃力・ガードバック・有利硬直・当たり判定等を自由に調整できます
-- ※ 技・アクション・当たり判定・硬直・ガード・フェード・クールダウン等の時間は整数フレーム（FRAME_RATE = 60F = 1秒）で管理しています

export type SoundEffectConfig = {
	SOUND_ID: string,
	VOLUME: number,
	PLAYBACK_SPEED: number,
	PITCH_VARIATION: number,
}

export type HitReactionKey = "Small" | "Medium" | "Large" | "FaceCrumple" | "Stagger" | "Blowback" | "BlowbackProne"

export type HitReactionConfig = {
	NAME: string,
	ANIMATION_ID: string,
	DURATION: number,
	STUN_DURATION: number,
	COUNTER_STUN_DURATION: number,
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
	UNBLOCKABLE: boolean?,
	PIERCE_INVINCIBILITY: boolean?,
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
	EXTRA_RECOVERY: number,
	COOLDOWN: number,
	FADE_TIME: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type MmaKickAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	PLAYBACK_SPEED: number,
	EXTRA_RECOVERY: number,
	COOLDOWN: number,
	FADE_TIME: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type MovementAnimationSettings = {
	BASE_SPEED_COEFFICIENT: number,
	RUN_SPEED_COEFFICIENT: number,
	JUMP_SPEED: number,
	FADE_TIME: number,
	JUMP_FADE_TIME: number,
	MOVE_THRESHOLD: number,
	ANIMATION_IDS: { [string]: string },
}

export type KickHeartEffectConfig = {
	ENABLED: boolean,
	SIZE_STUDS: number,
	TORSO_OFFSET: Vector3,
	HOLD_DURATION: number,
	FADE_OUT_DURATION: number,
	FILL_COLOR: Color3,
	OUTLINE_COLOR: Color3,
	LOCK_FILL_COLOR: Color3,
	LOCK_OUTLINE_COLOR: Color3,
	LOCK_SCALE_MULTIPLIER: number,
	OUTLINE_THICKNESS: number,
	POP_IN_DURATION: number,
	POP_START_SCALE: number,
}

export type BreakShotAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	COOLDOWN: number,
	FADE_TIME: number,
	MAX_RANGE: number,
	AIM_TOLERANCE_MULTIPLIER: number,
	MIN_AIM_PIXEL_RADIUS: number,
	SLASH_LINE_ANGLE_DEG: number,
	SLASH_LINE_WIDTH_RATIO: number,
	SLASH_LINE_MIN_WIDTH_PX: number,
	SLASH_LINE_MAX_WIDTH_PX: number,
	DEFAULT_SLIT_WIDTH_SCALE: number,
	OVERLAY_EDGE_SOFT_WIDTH_PX: number,
	OVERLAY_DARK_TRANSPARENCY: number,
	OVERLAY_FADE_IN_DURATION: number,
	OVERLAY_FADE_OUT_DURATION: number,
	TRAIL_START_RATIO: number,
	TRAIL_END_RATIO: number,
	LUNGE_STOP_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type ParryAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	INPUT_WINDOW: number,
	DURATION: number,
	PLAYBACK_SPEED: number,
	COOLDOWN: number,
	FADE_TIME: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type DashAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	COOLDOWN: number,
	FADE_TIME: number,
	TRAIL_START_RATIO: number,
	TRAIL_END_RATIO: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type BackFollowupAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	TRIGGER_DELAY: number,
	DURATION: number,
	PLAYBACK_SPEED: number,
	COOLDOWN: number,
	FADE_TIME: number,
	TRAIL_START_RATIO: number,
	TRAIL_END_RATIO: number,
	LUNGE_STOP_DISTANCE: number,
	LUNGE_MIN_DISTANCE: number,
	LUNGE_MAX_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type JumpSlashAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	HOLD_FRAME: number,
	AIR_PLAYBACK_SPEED: number,
	LAND_PLAYBACK_SPEED: number,
	LAND_ACTIVE_FRAMES: number,
	MAX_AIR_DURATION: number,
	COOLDOWN: number,
	FADE_TIME: number,
	TRAIL_START_FRAME: number,
	TRAIL_END_FRAME: number,
}

export type SlashSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	WINDUP_FRAMES: number,
	WINDUP_PLAYBACK_SPEED: number,
	SLASH_PLAYBACK_SPEED: number,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
	TRAIL_START_RATIO: number,
	TRAIL_END_RATIO: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
	GUARD_RECOIL_STUN: number,
	GUARD_RECOIL_PUSHBACK_SPEED: number,
	GUARD_RECOIL_PUSHBACK_DURATION: number,
	SKILL_CANCEL_HIT_GRACE: number,
	SKILL_CANCEL_GUARD_WINDOW: number,
	SKILL_CANCEL_MEDIUM_HIT_DELAY: number,
	SKILL_CANCEL_LARGE_HIT_DELAY: number,
}

export type GunShieldStanceConfig = {
	NAME: string,
	ANIMATION_ID: string,
	FADE_IN_TIME: number,
	FADE_OUT_TIME: number,
	AIM_PITCH_ENABLED: boolean,
	MAX_PITCH_UP_DEG: number,
	MAX_PITCH_DOWN_DEG: number,
	PITCH_FOLLOW_MULTIPLIER: number,
	NECK_EXTRA_PITCH_RATIO: number,
	WAIST_PIVOT_Y: number,
	PITCH_LERP_SPEED: number,
	PITCH_SYNC_INTERVAL_FRAMES: number,
}

export type RangedSpreadModeConfig = {
	MIN_HALF_PX: number,
	MAX_HALF_PX: number,
	SHOT_ADD_PX: number,
	SHRINK_PX_PER_SEC: number,
	CORNER_LENGTH_MIN_PX: number,
	CORNER_LENGTH_MAX_PX: number,
	BAR_LENGTH_MIN_PX: number,
	BAR_LENGTH_MAX_PX: number,
	BAR_GAP_PX: number,
}

export type RangedRecoilConfig = {
	KICK_FRAMES: number,
	PITCH_MIN_DEG: number,
	PITCH_MAX_DEG: number,
	YAW_MAX_DEG: number,
	SNIPER_MULTIPLIER: number,
}

export type RangedCombatConfig = {
	MAX_AMMO: number,
	FIRE_INTERVAL: number,
	AMMO_REGEN_DELAY: number,
	AMMO_REGEN_INTERVAL: number,
	MIN_DAMAGE: number,
	MAX_DAMAGE: number,
	HEADSHOT_MULTIPLIER: number,
	FALLOFF_START_DISTANCE: number,
	MAX_RANGE: number,
	MIN_DAMAGE_MULTIPLIER: number,
	SHIELD_BLOCK_DAMAGE_MULTIPLIER: number,
	BULLET_SPEED: number,
	BULLET_GRAVITY: number,
	MUZZLE_FLASH_DURATION: number,
	IMPACT_FX_DURATION: number,
	MAX_MUZZLE_ORIGIN_OFFSET: number,
	BARREL_LOCAL_OFFSETS: { Vector3 },
	FALLBACK_MUZZLE_OFFSET: Vector3,
	DOT_SIZE_PX: number,
	LINE_THICKNESS_PX: number,
	OUTLINE_THICKNESS_PX: number,
	MODE_LERP_FRAMES: number,
	SPREAD: {
		range: RangedSpreadModeConfig,
		sniper: RangedSpreadModeConfig,
	},
	RECOIL: RangedRecoilConfig,
}

local CombatConfig = {
	-- ========================================
	-- 基準フレームレート設定（60F = 1秒・技やアクションの時間はすべて整数フレームで格納）
	-- ========================================
	FRAME_RATE = 60,

	-- ========================================
	-- 戦闘効果音（SFX）設定テーブル（SoundId・音量・再生速度をここで調整できます）
	-- ========================================
	SOUND_SETTINGS = {
		-- 剣を振ったときの風切り音
		SwordSwing = {
			SOUND_ID = "rbxassetid://125914564702009",
			VOLUME = 0.45,
			PLAYBACK_SPEED = 1.15,
			PITCH_VARIATION = 0.06,
		},
		-- 剣で切りつけてヒットしたときの音
		SwordHit = {
			SOUND_ID = "rbxassetid://138293953015099",
			VOLUME = 0.85,
			PLAYBACK_SPEED = 1.0,
			PITCH_VARIATION = 0.05,
		},
		-- 蹴り（前蹴り・回転蹴り・飛び回し蹴り）が当たったときの音
		KickHit = {
			SOUND_ID = "rbxassetid://96359585058783",
			VOLUME = 0.95,
			PLAYBACK_SPEED = 1.05,
			PITCH_VARIATION = 0.04,
		},
		-- 剣撃を盾でガードされたときの金属音
		GuardBlock = {
			SOUND_ID = "rbxassetid://9119072660",
			VOLUME = 0.90,
			PLAYBACK_SPEED = 1.0,
			PITCH_VARIATION = 0.05,
		},
		-- ガンシールド射撃音（アサルトライフル発射音）
		GunShot = {
			SOUND_ID = "rbxassetid://96359585058783",
			VOLUME = 0.65,
			PLAYBACK_SPEED = 2.05,
			PITCH_VARIATION = 0.06,
		},
		-- 銃弾が壁・地形に着弾したときの音
		BulletImpact = {
			SOUND_ID = "rbxassetid://9119072660",
			VOLUME = 0.45,
			PLAYBACK_SPEED = 1.65,
			PITCH_VARIATION = 0.10,
		},
		-- 銃弾が敵キャラクターへ通常命中したときの音
		BulletHit = {
			SOUND_ID = "rbxassetid://138293953015099",
			VOLUME = 0.65,
			PLAYBACK_SPEED = 1.35,
			PITCH_VARIATION = 0.06,
		},
		-- 銃弾が敵キャラクターへヘッドショット命中したときの強調音
		BulletHeadshot = {
			SOUND_ID = "rbxassetid://9119072660",
			VOLUME = 0.90,
			PLAYBACK_SPEED = 1.95,
			PITCH_VARIATION = 0.04,
		},
	} :: { [string]: SoundEffectConfig },

	-- ========================================
	-- 全キャラクター共通の最大HP設定
	-- ========================================
	DEFAULT_MAX_HEALTH = 200,

	-- ========================================
	-- 蹴りヒット時（ハートブレイク状態）の心臓ハートエフェクト設定（白枠・赤中身、Torso追従）
	-- ========================================
	KICK_HEART_EFFECT = {
		ENABLED = true,
		SIZE_STUDS = 0.975, -- ハートの大きさ（ワールド空間のスタッド単位・初期0.65の縦横1.5倍）
		TORSO_OFFSET = Vector3.new(-0.30, 0.28, -0.10), -- キャラ左胸（心臓位置）の Torso ローカルオフセット
		HOLD_DURATION = 78, -- ハートブレイク表示維持時間 [F]（フェードアウト 12F 込みでひるみ 90F と一致）
		FADE_OUT_DURATION = 12, -- フェードアウト時間 [F]
		FILL_COLOR = Color3.fromRGB(255, 255, 255), -- ブレイクショット条件未達成時の中身色（白）
		OUTLINE_COLOR = Color3.fromRGB(45, 45, 55), -- 条件未達成時の枠色（白ハートが視認しやすい暗色）
		LOCK_FILL_COLOR = Color3.fromRGB(235, 35, 55), -- 10°ラインかすめ成立時の中身色（赤）
		LOCK_OUTLINE_COLOR = Color3.fromRGB(255, 255, 255), -- 10°ラインかすめ成立時の枠色（白）
		LOCK_SCALE_MULTIPLIER = 1.18, -- クロスヘア照準一致時の強調拡大倍率
		OUTLINE_THICKNESS = 3.5, -- 白枠の太さ
		POP_IN_DURATION = 6, -- 出現時の軽いポップイン時間 [F]
		POP_START_SCALE = 0.65, -- 出現開始時のスケール倍率
	} :: KickHeartEffectConfig,

	-- ========================================
	-- ガード防御・ガードバック・ガード側有利フレーム設定テーブル
	-- ========================================
	GUARD_SETTINGS = {
		BLOCK_DAMAGE_MULTIPLIER = 0, -- 剣撃ガード時のダメージ倍率（0 = 完全防御）
		GUARD_ANGLE_DOT = 0.2, -- 正面ガードが成立する角度しきい値（1 = 真正面のみ, 0 = 左右90度まで）
		-- ガード側（防御成功した側）への微量ガードバック＆短い硬直
		GUARD_PUSHBACK_SPEED = 10, -- ガードした瞬間の微量ガードバック速度 [studs/sec]
		GUARD_PUSHBACK_DURATION = 5, -- ガードバック継続時間 [F]（約 0.83 スタッド後退）
		DEFENDER_GUARD_STUN = 25, -- ガード側の硬直時間 [F]（反撃の反応がしやすいよう +15F 延長）
		-- 攻撃側（剣撃をガードされた側）への弾かれ硬直＆軽い反動（ATTACKER > DEFENDER でガード側有利！）
		ATTACKER_RECOIL_STUN = 48, -- 攻撃側の弾かれ硬直時間 [F]（ガード側より 23F 長く不利になる）
		ATTACKER_RECOIL_REACTION = "Small" :: HitReactionKey, -- 弾かれた側のモーション
		ATTACKER_RECOIL_PUSHBACK_SPEED = 8, -- 弾かれた側の軽い反動速度 [studs/sec]
		ATTACKER_RECOIL_PUSHBACK_DURATION = 6, -- 反動継続時間 [F]
		-- ジャストガード設定（ガード操作開始から JUST_GUARD_WINDOW 以内にガードすると発動）
		JUST_GUARD_WINDOW = 5, -- ジャストガード成立ウィンドウ [F]
		JUST_GUARD_DEFENDER_EXTRA_STUN = 10, -- ジャストガード時の防御側（ガード側）追加硬直 [F]（通常 25F ＋ 10F ＝ 計 35F）
		JUST_GUARD_HITSTOP_FRAMES = 10, -- ジャストガード時に攻撃側へ設ける振りかぶりヒットストップ時間 [F]
		JUST_GUARD_HITSTOP_PULLBACK_FRAMES = 4, -- ヒットストップ冒頭で攻撃モーションをわずかに振りかぶり方向へ戻す時間 [F]（残り 6F は完全停止）
		JUST_GUARD_HITSTOP_PULLBACK_SPEED = -0.35, -- 振りかぶり逆再生の速度倍率
		JUST_GUARD_ATTACKER_EXTRA_STUN = 10, -- ジャストガード時の攻撃側追加硬直 [F]（ヒットストップ 10F ＋ 通常弾かれ 48F ＋ 追加 10F ＝ 計 68F）
		JUST_GUARD_FORCE_SLASH_WINDOW = 20, -- ジャストガード後にパリィ未派生の場合、防御側硬直(35F)終了後から右クリック押下に関わらず斬りになる猶予 [F]
		JUST_GUARD_FLASH_DURATION = 18, -- ジャストガード成功時にガード側が軽く光る演出時間 [F]
	},

	-- ========================================
	-- 背後攻撃（よろけ：2歩の千鳥足ふらつき）設定テーブル [単位: F]
	-- ========================================
	BACK_ATTACK_SETTINGS = {
		ENABLED = true, -- 背後から通常剣撃・ダッシュ攻撃を受けたときに「よろけ」を発生させる
		BACK_ANGLE_DOT = 0.50, -- 背後判定しきい値（targetLook:Dot(toAttacker) <= -0.50 ＝ 背後左右60度・後方120度）
		STEP_COUNT = 2, -- 千鳥足の歩数（2歩：左→右へ蛇行しながらふらつく）
		FORWARD_DISTANCE = 4.5, -- 千鳥足全体での前方ふらつき移動距離 [studs]
		LATERAL_SWAY_SPEED = 5.5, -- 左右の千鳥足ふらつき横速度ピーク [studs/sec]
		MOVE_DURATION = 41, -- 千鳥足の移動継続時間 [F]（硬直 46F のうち 2歩目踏みとどまりの 41F までフラつく）
	},

	-- ========================================
	-- ダメージ・当たり判定設定テーブル（ここを変更して調整できます）
	-- ========================================
	SHOW_HITBOX_DEBUG = false, -- true にすると攻撃の当たり判定ボックスを赤い半透明で可視化します

	ATTACK_HITBOXES = {
		-- 1撃目（右上→左下振り下ろし）
		Slash1 = {
			DAMAGE = 10, -- 与えるダメージ
			REACTION = "Small", -- やられモーション: "Small" / "Medium" / "Large" / "FaceCrumple" / "Stagger" / "Blowback"
			HITBOX_SIZE = Vector3.new(4.8, 4.5, 5.2), -- 当たり判定ボックスの大きさ [studs]
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2), -- キャラ正面基準のオフセット
			ACTIVE_START = 7, -- 当たり判定の開始フレーム [F]
			ACTIVE_END = 18, -- 当たり判定の終了フレーム [F]
			GUARD_BREAK = false, -- 盾ガードで防げる剣撃
		},
		-- 2撃目（左→右水平斬り）
		Slash2 = {
			DAMAGE = 20,
			REACTION = "Medium",
			HITBOX_SIZE = Vector3.new(5.6, 4.0, 5.2),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 6, -- 当たり判定の開始フレーム [F]
			ACTIVE_END = 18, -- 当たり判定の終了フレーム [F]
			GUARD_BREAK = false,
		},
		-- 3撃目（回転水平斬り）
		Slash3 = {
			DAMAGE = 50,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(5.8, 5.0, 5.8),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.5),
			ACTIVE_START = 20, -- 当たり判定の開始フレーム [F]（水平一閃の正面到達）
			ACTIVE_END = 27, -- 当たり判定の終了フレーム [F]（右振り抜き終了）
			GUARD_BREAK = false,
		},
		-- 前蹴り（右クリック押下中 + 左クリック）
		Kick = {
			DAMAGE = 10,
			REACTION = "FaceCrumple", -- 蹴りヒット時は「ひるみ」
			HITBOX_SIZE = Vector3.new(3.8, 4.2, 4.6),
			HITBOX_OFFSET = CFrame.new(0, -0.2, -2.8),
			ACTIVE_START = 25, -- 当たり判定の開始フレーム [F]
			ACTIVE_END = 37, -- 当たり判定の終了フレーム [F]（持続 12F）
			GUARD_BREAK = true, -- 前蹴りは盾ガードを崩す
		},
		-- コンボ2発目派生：回転蹴り（1撃目後、右クリック押下中 + 左クリックで派生・2連撃で終了）
		MmaKick = {
			DAMAGE = 10,
			REACTION = "FaceCrumple", -- 蹴りヒット時は「ひるみ」
			HITBOX_SIZE = Vector3.new(5.2, 4.6, 5.6),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 17, -- 元アニメ基準の開始フレーム [F]（1.5x再生時 約 11F）
			ACTIVE_END = 43, -- 元アニメ基準の終了フレーム [F]（1.5x再生時 約 29F）
			GUARD_BREAK = true, -- 蹴り派生のため盾ガードを崩す
		},
		-- コンボ3発目派生：飛び回し蹴り（剣2連撃後、右クリック押下中 + 左クリックで派生・3連撃で終了）
		SpinKick = {
			DAMAGE = 10,
			REACTION = "FaceCrumple", -- 他の蹴りと同じくヒット時は「ひるみ」
			HITBOX_SIZE = Vector3.new(5.6, 5.0, 5.8),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.4),
			ACTIVE_START = 78, -- 元アニメ基準の開始フレーム [F]（地上溜め +15F 込み、2.5x再生時 約 31F）
			ACTIVE_END = 108, -- 元アニメ基準の終了フレーム [F]（2.5x再生時 約 43F）
			GUARD_BREAK = true, -- 他の蹴りと同じく盾ガードを崩す
		},
		-- ブレイクショット（ハートブレイク中のハートへクロスヘア中心を合わせて左クリック・回転袈裟斬り）
		BreakShot = {
			DAMAGE = 100, -- ブレイクショットの大ダメージ
			REACTION = "Blowback", -- 攻撃側→被弾側HRP線状に12スタッド仰向けふっとび
			HITBOX_SIZE = Vector3.new(6.4, 5.2, 6.4),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.5),
			ACTIVE_START = 35, -- 回転振り上げ後の袈裟斬り振り下ろし開始 [F]
			ACTIVE_END = 44, -- 斬り抜き終了 [F]
			GUARD_BREAK = true,
			UNBLOCKABLE = true, -- ガード不能
			PIERCE_INVINCIBILITY = true, -- ドッジ（ダッシュ）無敵も無効化してヒット
		},
		-- 前方ダッシュ攻撃：突き
		DashThrust = {
			DAMAGE = 20,
			REACTION = "Medium",
			HITBOX_SIZE = Vector3.new(4.2, 4.2, 6.2),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.6),
			ACTIVE_START = 8, -- 当たり判定の開始フレーム [F]
			ACTIVE_END = 20, -- 当たり判定の終了フレーム [F]
			GUARD_BREAK = false, -- 盾ガードで防げる剣撃
		},
		-- 左右ダッシュ攻撃：回転足払い
		DashSweep = {
			DAMAGE = 25,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(6.2, 4.4, 5.8),
			HITBOX_OFFSET = CFrame.new(0, -0.3, -3.4),
			ACTIVE_START = 21, -- 当たり判定の開始フレーム [F]
			ACTIVE_END = 32, -- 当たり判定の終了フレーム [F]
			GUARD_BREAK = false, -- 盾ガードで防げる剣撃
		},
		-- 後方ダッシュ攻撃：回転斬り上げ
		DashUppercut = {
			DAMAGE = 30,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(5.4, 5.6, 5.6),
			HITBOX_OFFSET = CFrame.new(0, 0.4, -3.4),
			ACTIVE_START = 22, -- 当たり判定の開始フレーム [F]
			ACTIVE_END = 33, -- 当たり判定の終了フレーム [F]
			GUARD_BREAK = false, -- 盾ガードで防げる剣撃
		},
		-- 背面ヒット自動追撃：回転斬り上げ（バックダッシュ攻撃モーション・吹っ飛び属性）
		BackFollowup = {
			DAMAGE = 30,
			REACTION = "Blowback", -- 吹っ飛び属性（正面なら仰向け吹っ飛び、背面ならうつ伏せ吹っ飛び）
			HITBOX_SIZE = Vector3.new(6.0, 5.6, 6.2),
			HITBOX_OFFSET = CFrame.new(0, 0.4, -3.5),
			ACTIVE_START = 22, -- 元アニメ基準の開始フレーム [F]（1.45x再生時 約 15F）
			ACTIVE_END = 34, -- 元アニメ基準の終了フレーム [F]（1.45x再生時 約 23F）
			GUARD_BREAK = true,
		},
		-- ジャンプ斬り（ジャンプ上昇中に左クリック→頂点から再生・頭高さ付近で判定発生し着地まで継続・ヒット後攻撃側有利・ガード可）
		JumpSlash = {
			DAMAGE = 30,
			REACTION = "Large", -- 硬直 35F（着地硬直 16F に対して攻撃側 +17F〜+19F 有利）
			HITBOX_SIZE = Vector3.new(5.6, 6.2, 5.8),
			HITBOX_OFFSET = CFrame.new(0, -0.6, -3.2),
			ACTIVE_START = 42, -- 元アニメ基準の開始フレーム [F]（3.0x 再生時 14F＝攻撃側 HRP が相手頭部高さ付近で発生）
			ACTIVE_END = 48, -- 元アニメ基準のホールド位置 [F]（未着地時はこのまま落下・判定継続）
			GUARD_BREAK = false, -- 盾ガード可能
		},
		-- パリィ（ジャストガード成功後 5F 以内に攻撃ボタンで発動・ガード不能・ひるみ付与・剣撃モーション中にもヒット可能）
		Parry = {
			DAMAGE = 10,
			REACTION = "FaceCrumple", -- 蹴りと同様にヒット時は「ひるみ（90F ハートブレイク）」
			HITBOX_SIZE = Vector3.new(5.4, 4.6, 5.6),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 16, -- 元アニメ基準の開始フレーム [F]（1.5x再生時 約 11F）
			ACTIVE_END = 36, -- 元アニメ基準の終了フレーム [F]（1.5x再生時 約 24F）
			GUARD_BREAK = true,
			UNBLOCKABLE = true, -- ガード不能
		},
		-- 格闘スキル：スラッシュ（Eキー・20F予備動作→24スタッド高速突進斬り・40ダメージ＋ひるみ）
		SlashSkill = {
			DAMAGE = 40,
			REACTION = "FaceCrumple", -- 蹴り・パリィと同じひるみ（90F硬直＋ハートブレイク→ブレイクショット派生可）
			HITBOX_SIZE = Vector3.new(5.8, 4.8, 6.4),
			HITBOX_OFFSET = CFrame.new(0, 0.1, -3.5),
			ACTIVE_START = 20, -- 20F 予備動作終了と同時に攻撃判定発生 [F]
			ACTIVE_END = 34, -- 高速突進（20F〜32F）終了直後まで持続 [F]
			GUARD_BREAK = false, -- 正面の盾ガードで防げる（ドッジ無敵で回避可能）
		},
	} :: { [string]: AttackHitboxConfig },

	-- ========================================
	-- コンボ前進時の通り抜け防止・軽い正面追尾設定テーブル
	-- ========================================
	LUNGE_CONTACT_SETTINGS = {
		ENABLE_TARGET_STOPPER = true, -- 敵に近づきすぎたら前進を止めて通り抜けを防ぐ
		STOP_DISTANCE = 2.8, -- 敵との水平中心距離がこの値以下になったら前進を停止 [studs]
		STOP_CONE_DOT = 0.25, -- 前進ストッパーが反応する正面コーン角度（0.25 ≈ 左右75度まで）
		ENABLE_SOFT_MAGNET = true, -- 攻撃開始時に正面付近の敵へ前進方向を軽く合わせる
		MAGNET_RANGE = 8.5, -- 軽い追尾が反応する最大距離 [studs]
		MAGNET_CONE_DOT = 0.50, -- 軽い追尾が反応する正面コーン角度（0.50 = 左右60度まで）
	},

	-- ========================================
	-- やられモーション（小・中・大・ひるみ・よろけ・ふっとび）設定テーブル [単位: F]
	-- ※ 1発目(Small) STUN 24F > 1→2間隔 20F（最速2発目が連続ヒット）
	-- ※ 2発目(Medium) 通常 STUN 31F（持続後半ヒット時も37F基準に揃え、最速3発目40Fに対してガード開始約3Fでジャストガード成立）
	-- ※ 2発目(Medium) カウンター STUN 41F > 2→3間隔 34F（最速2発目カウンターから3発目が連続ヒット）
	-- ========================================
	HIT_REACTIONS = {
		Small = {
			NAME = "HitReact_Small",
			ANIMATION_ID = "rbxassetid://130184290550544",
			DURATION = 18, -- 元モーション長さ [F]
			STUN_DURATION = 24, -- 通常被弾時の硬直時間 [F]（最速2発目が連続ヒット）
			COUNTER_STUN_DURATION = 35, -- カウンターヒット時の延長硬直時間 [F]
			KNOCKBACK_SPEED = 20, -- 押し戻し速度 [studs/sec]（1撃目前進4.0の約80% = 約3.3スタッド）
			KNOCKBACK_DURATION = 10, -- 押し戻し時間 [F]
		},
		Medium = {
			NAME = "HitReact_Medium",
			ANIMATION_ID = "rbxassetid://110066931672621",
			DURATION = 28, -- 元モーション長さ [F]
			STUN_DURATION = 31, -- 通常被弾時の硬直時間 [F]（3発目にガードが間に合い、最速ガードでジャストガード成立）
			COUNTER_STUN_DURATION = 41, -- カウンターヒット時の延長硬直時間 [F]（3発目が連続ヒット）
			KNOCKBACK_SPEED = 20, -- 2撃目前進4.5の約80% = 約3.7スタッド
			KNOCKBACK_DURATION = 11, -- 押し戻し時間 [F]
		},
		Large = {
			NAME = "HitReact_Large",
			ANIMATION_ID = "rbxassetid://76064191171145",
			DURATION = 41, -- 元モーション長さ [F]
			STUN_DURATION = 35, -- 通常被弾時の硬直時間 [F]
			COUNTER_STUN_DURATION = 49, -- カウンターヒット時の延長硬直時間 [F]
			KNOCKBACK_SPEED = 22, -- 3撃目前進5.5の80% = 4.4スタッド
			KNOCKBACK_DURATION = 12, -- 押し戻し時間 [F]
		},
		-- ひるみ（ブレイクショット発動可能）：蹴り・パリィヒット時の専用やられモーション
		-- 90F 以内は完全硬直（この間に追撃を喰らうとひるみ解除＆ノーマルヒット扱い）
		-- 90F 経過後は操作がなければそのまま倒れ、移動やガード入力があれば即座に行動へ移行可能
		FaceCrumple = {
			NAME = "HitReact_FaceCrumple",
			ANIMATION_ID = "rbxassetid://120874821664777",
			DURATION = 165, -- 全モーション長さ [F]（ひるみ→倒れ→起き上がり）
			STUN_DURATION = 90, -- ひるみ完全硬直時間 [F]（90F 経過後は移動・ガード等でキャンセル可）
			COUNTER_STUN_DURATION = 90,
			KNOCKBACK_SPEED = 6, -- 追撃しやすいよう、その場付近で崩れる軽めの押し戻し [studs/sec]
			KNOCKBACK_DURATION = 7, -- 押し戻し時間 [F]
		},
		-- よろけ：背後から攻撃を受けたときの専用やられモーション（2歩千鳥足でふらつく）
		Stagger = {
			NAME = "よろけ",
			ANIMATION_ID = "rbxassetid://138082713723379",
			DURATION = 50, -- 全モーション長さ [F]（背中被弾→2歩千鳥足→体勢立て直し）
			STUN_DURATION = 46, -- よろけ硬直時間 [F]（千鳥足でふらついている間は操作・ガード不可）
			COUNTER_STUN_DURATION = 46,
			KNOCKBACK_SPEED = 6.6, -- 千鳥足移動の基本前方速度（蛇行詳細は BACK_ATTACK_SETTINGS を参照）
			KNOCKBACK_DURATION = 41, -- 押し出し時間 [F]
		},
		-- ふっとび（仰向け）：吹っ飛び属性攻撃を正面から被弾したときの専用やられモーション（12スタッド仰向け吹き飛び）
		Blowback = {
			NAME = "HitReact_Blowback",
			ANIMATION_ID = "rbxassetid://75380648565057",
			DURATION = 93, -- 全モーション長さ [F]（仰向け吹き飛び→着地→起き上がり）
			STUN_DURATION = 87, -- ふっとび硬直時間 [F]
			COUNTER_STUN_DURATION = 87,
			KNOCKBACK_SPEED = 30, -- 30 studs/sec × 24F = 12.0 スタッド（攻撃側→被弾側HRP線状）
			KNOCKBACK_DURATION = 24, -- 押し戻し時間 [F]
		},
		-- ふっとび（うつ伏せ）：吹っ飛び属性攻撃を背面から被弾したときの専用やられモーション（12スタッドうつ伏せ吹き飛び）
		BlowbackProne = {
			NAME = "HitReact_BlowbackProne",
			ANIMATION_ID = "rbxassetid://73660772197365",
			DURATION = 93, -- 全モーション長さ [F]（うつ伏せ吹き飛び→腹着地→手をついて起き上がり）
			STUN_DURATION = 87, -- ふっとび硬直時間 [F]
			COUNTER_STUN_DURATION = 87,
			KNOCKBACK_SPEED = 30, -- 30 studs/sec × 24F = 12.0 スタッド（攻撃側→被弾側HRP線状）
			KNOCKBACK_DURATION = 24, -- 押し出し時間 [F]
		},
	} :: { [HitReactionKey]: HitReactionConfig },

	-- ========================================
	-- 死亡・リスポーン設定（練習用ダミー・プレイヤー共通）
	-- ========================================
	RESPAWN_DELAY = 2, -- 体力が0になって死亡してから復活するまでの時間 [秒]（Players.RespawnTime と共有・120F相当）

	-- ========================================
	-- 戦闘 NPC（敵 / IsCombatNPC=true）AI 設定テーブル（間合い・攻撃/ガード・蹴り傾向・増員設定を調整できます）
	-- ========================================
	NPC_AI_SETTINGS = {
		WAIT_FOR_PLAYER_HIT_TO_START = true, -- ゲーム開始直後は待機し、プレイヤーが攻撃をヒットさせてから行動開始する
		DETECT_RANGE = 45, -- プレイヤーを検知して対面行動を始める距離 [studs]
		WALK_SPEED = 11.5, -- 通常（15スタッド以遠）の歩行速度 [studs/sec]
		WALK_ANIMATION_ID = "rbxassetid://180426354", -- R6 標準歩行アニメーション
		OPEN_STRAIGHT_RANGE = 15.0, -- これより遠い間はガードせずまっすぐプレイヤーへ向かう [studs]
		GUARD_STRAIGHT_RANGE = 10.0, -- 15〜10スタッドの間はガードしてまっすぐプレイヤーへ向かう [studs]
		CLOSE_COMBAT_RANGE = 5.0, -- 10〜5スタッドは盾ガード／ノーガード混在の前後左右ランダム移動＋突然2連撃、5スタッド以内で近接戦闘 [studs]
		ENGAGE_RANGE = 5.5, -- 剣撃が届く近接戦闘間合い [studs]
		KICK_RANGE = 5.2, -- プレイヤーが継続ガードしているときに前蹴りを打つ射程 [studs]
		KICK_STUFF_RANGE = 6.5, -- ガード接近中にプレイヤーのキックを剣撃コンボで潰せる反応距離 [studs]
		KICK_STUFF_CHANCE = 1 / 3, -- ガード接近中にプレイヤーがキックしてきた際、剣撃コンボで潰す確率（約3回に1回）
		PLAYER_GUARD_KICK_DELAY_MIN = 84, -- プレイヤーがガードし続けていたら前蹴りを打つまでの最小時間 [F]
		PLAYER_GUARD_KICK_DELAY_MAX = 144, -- プレイヤーがガードし続けていたら前蹴りを打つまでの最大時間 [F]
		KICK_COOLDOWN = 168, -- 前蹴りを打った後の再使用クールダウン [F]（たまに打つ頻度調整）
		AFTER_SLASH2_GUARD_CHANCE = 0.50, -- プレイヤーの連撃を2発目まで喰らった後にガードを選ぶ確率（残り50%は2連撃）
		AFTER_SLASH2_GUARD_DURATION = 54, -- 2発目被弾後にガードを選んだ場合のガード維持時間 [F]
		AFTER_RECOIL_NO_GUARD_CHANCE = 0.50, -- 敵の剣撃がプレイヤーにガードされた後、ガードせず様子見または剣撃暴れを選ぶ確率（50%）
		AFTER_RECOIL_ABARE_CHANCE = 0.50, -- 上記非ガード選択時のうち、剣撃による暴れを選ぶ割合（残り50%はノーガード様子見）
		AFTER_RECOIL_NO_GUARD_DURATION = 45, -- 弾かれ後にノーガード様子見を選んだ際の非ガード維持時間 [F]
		SLASH3_GUARD_CHANCE = 0.80, -- プレイヤーの3撃目剣撃（Slash3）に対してガードを試みる確率（80%）
		SLASH3_GUARD_REACT_RANGE = 11.0, -- 3撃目剣撃にガード反応する射程 [studs]
		SLASH3_GUARD_DURATION = 51, -- 3撃目剣撃を防ぐためのガード維持時間 [F]
		STRAFE_SWITCH_MIN = 33, -- 前後左右のランダム移動を切り替える最小間隔 [F]
		STRAFE_SWITCH_MAX = 69, -- 前後左右のランダム移動を切り替える最大間隔 [F]
		DECISION_INTERVAL_MIN = 51, -- 近距離で通常の剣撃を仕掛ける最小間隔 [F]
		DECISION_INTERVAL_MAX = 99, -- 近距離で通常の剣撃を仕掛ける最大間隔 [F]
		NEUTRAL_SLASH_CHANCE = 0.45, -- ガード接近で間合いを詰めた後に通常剣撃を仕掛ける確率（ガード維持と駆け引き）
		COUNTER_SLASH_CHANCE = 0.75, -- プレイヤーの剣撃をガード成功した直後に反撃剣撃を出す確率
		COMBO2_CHANCE = 0.55, -- 通常剣撃で1撃目から2撃目へ連撃する確率
		COMBO3_CHANCE = 0.35, -- 通常剣撃で2撃目から3撃目へ連撃する確率
		MID_NO_GUARD_CHANCE = 0.45, -- 10〜5スタッドのランダム移動で盾を構えずに歩く割合
		MID_SUDDEN_COMBO_INTERVAL_MIN = 96, -- 10〜5スタッドで突然2連撃を仕掛ける最小間隔 [F]
		MID_SUDDEN_COMBO_INTERVAL_MAX = 180, -- 10〜5スタッドで突然2連撃を仕掛ける最大間隔 [F]
		MID_SUDDEN_COMBO_CHANCE = 0.55, -- 間隔到来時に突然2連撃を仕掛ける確率
		MID_COMBO_THIRD_HIT_CHANCE = 0.30, -- 突然2連撃後：ヒットしていたら3撃目まで出す確率（30%）
		MID_COMBO_KICK_CHANCE = 0.40, -- 突然2連撃後：前蹴りを出す確率（40%）
		MID_COMBO_RETREAT_CHANCE = 0.30, -- 突然2連撃後：後ろに3スタッド下がる確率（30%）
		MID_RETREAT_DISTANCE = 3.0, -- 後ろに下がる距離 [studs]
		MID_RETREAT_SPEED = 14.0, -- 後ろに下がるスピード [studs/sec]
		-- 敵 NPC 拡張アクション（回転蹴り／飛び回し蹴り／ブレイクショット／ドッジ／ダッシュ攻撃／ダッシュキャンセル／スプリント）
		MMA_KICK_BRANCH_CHANCE = 0.28, -- 1撃目後に回転蹴り（1.5x）へ派生する基本確率（プレイヤーがガード中なら引き上げ）
		MMA_KICK_BRANCH_GUARD_CHANCE = 0.50, -- プレイヤーがガード中に1撃目から回転蹴りへ派生する確率
		SPIN_KICK_BRANCH_CHANCE = 0.30, -- 2撃目後に飛び回し蹴り（2.5x）へ派生する基本確率
		SPIN_KICK_BRANCH_GUARD_CHANCE = 0.50, -- プレイヤーがガード中に2撃目から飛び回し蹴りへ派生する確率
		BREAK_SHOT_FOLLOWUP_CHANCE = 0.50, -- 蹴りでプレイヤーをハートブレイクにした際、ブレイクショットを狙う確率（残り50%は3連撃）
		DODGE_REACT_SLASH_CHANCE = 0.25, -- プレイヤーの剣撃・ダッシュ攻撃を見てドッジ回避する確率
		DODGE_REACT_RANGE = 9.0, -- プレイヤーの攻撃にドッジ反応する最大距離 [studs]
		DODGE_NEUTRAL_CHANCE = 0.22, -- 中〜近距離の間合い調整・差し込みで自らドッジを使う確率
		DODGE_COOLDOWN_EXTRA = 45, -- ドッジ基本CD（39F）に加える敵AI用の追加クールダウン [F]（計 84F）
		DASH_ATTACK_AFTER_DODGE_CHANCE = 0.60, -- ドッジ中に方向別ダッシュ攻撃（突き／回転足払い／回転斬り上げ）へ派生する確率
		DASH_ATTACK_TRIGGER_DELAY_MIN = 5, -- ドッジ開始からダッシュ攻撃へ転換する最小フレーム [F]
		DASH_ATTACK_TRIGGER_DELAY_MAX = 13, -- ドッジ開始からダッシュ攻撃へ転換する最大フレーム [F]（ドッジ15F以内）
		SLASH_DASH_CANCEL_CHANCE = 0.22, -- 通常3連撃の判定終了後にダッシュキャンセルする確率
		RECOIL_DASH_CANCEL_CHANCE = 0.35, -- 3連撃をガードされて弾かれた直後にダッシュキャンセルする確率
		SPRINT_APPROACH_RANGE = 16.0, -- これより遠い間はスタミナに余裕があればスプリントで距離を詰める [studs]
		SPRINT_MIN_STAMINA = 45, -- スプリント接近を行う最小残スタミナ（ドッジ1回分35を残す余裕）
		PARRY_AFTER_JUST_GUARD_CHANCE = 0.55, -- ジャストガード成功後 5F 以内にパリィを発動する確率
		-- 敵 NPC 追加アクション（スラッシュ／ジャンプ斬り／ガンシールド射撃）＆対射撃モード 5 戦術
		RANGED_DETECT_RANGE = 120, -- プレイヤーが射撃モード時・または戦闘起動済み時の拡張検知距離 [studs]
		SLASH_SKILL_ENGAGE_RANGE = 22.0, -- スラッシュ（突進 24 スタッド）を発動する間合い [studs]
		SLASH_SKILL_NEUTRAL_CHANCE = 0.25, -- 中距離での通常差し込みとしてスラッシュを選ぶ確率
		SLASH_SKILL_HIT_CANCEL_CHANCE = 0.30, -- 剣撃ヒット後の解禁タイミングでスラッシュキャンセルを狙う確率
		SLASH_SKILL_RECOIL_CANCEL_CHANCE = 0.35, -- 剣撃が通常ガードされた直後に弾かれ硬直をスラッシュキャンセルする確率
		JUMP_SLASH_MIN_RANGE = 6.5, -- ジャンプ斬りを仕掛ける最小距離 [studs]
		JUMP_SLASH_MAX_RANGE = 14.0, -- ジャンプ斬りを仕掛ける最大距離 [studs]
		JUMP_SLASH_CHANCE = 0.22, -- 中距離でジャンプ斬りを差し込む確率
		JUMP_SLASH_COOLDOWN = 240, -- ジャンプ斬り後の再使用クールダウン [F]（4秒）
		ANTI_RANGED_REDECIDE_MIN = 180, -- 対射撃モード 5 戦術を切り替える最小間隔 [F]（3秒）
		ANTI_RANGED_REDECIDE_MAX = 300, -- 対射撃モード 5 戦術を切り替える最大間隔 [F]（5秒）
		ANTI_RANGED_DASH_TRIGGER_RANGE = 15.0, -- 被弾覚悟ダッシュ攻撃戦術でドッジ→ダッシュ攻撃を開始する間合い [studs]
		RANGED_HIT_CHANCE = 0.30, -- 敵 NPC ガンシールド射撃の命中率（約 30%）
		RANGED_MISS_OFFSET_MIN = 2.4, -- 外し弾でプレイヤー中心から逸らす最小距離 [studs]
		RANGED_MISS_OFFSET_MAX = 4.5, -- 外し弾でプレイヤー中心から逸らす最大距離 [studs]
		RANGED_AIM_JITTER_RADIUS = 0.55, -- 当たり判定弾での狙い微ブレ半径 [studs]
		RANGED_BURST_SHOTS_MIN = 5, -- 1 バーストで連射する最小弾数
		RANGED_BURST_SHOTS_MAX = 11, -- 1 バーストで連射する最大弾数
		RANGED_BURST_PAUSE_MIN = 36, -- バースト間の小休止最小時間 [F]
		RANGED_BURST_PAUSE_MAX = 72, -- バースト間の小休止最大時間 [F]
		RANGED_PREFERRED_MIN_RANGE = 14.0, -- ガンシールド射撃時の理想距離下限 [studs]
		RANGED_PREFERRED_MAX_RANGE = 42.0, -- ガンシールド射撃時の理想距離上限 [studs]
		-- 「敵」が 2 体以上いる状態で復活する毎に 1/5 で出現する紫 Torso の遠距離型「敵」（20〜30スタッド維持＋射撃/ガード使い分け・接近時格闘）
		PURPLE_RANGED_SPAWN_CHANCE = 0.20, -- 敵が 2 体以上いる状態で倒れて復活する毎に紫 Torso の遠距離型が出現する確率（1/5 = 20%）
		PURPLE_RANGED_KEEP_MIN = 20.0, -- 遠距離型が維持しようとする最小距離 [studs]
		PURPLE_RANGED_KEEP_MAX = 30.0, -- 遠距離型が維持しようとする最大距離 [studs]
		PURPLE_RANGED_MELEE_ENTER_RANGE = 9.0, -- プレイヤーに近づかれて格闘モードへ移行する距離 [studs]
		PURPLE_RANGED_MELEE_EXIT_RANGE = 14.0, -- 格闘モードから遠距離型モードへ戻る距離 [studs]
		PURPLE_RANGED_GUARD_MIN = 48, -- 盾ガードフェーズの最小継続時間 [F]
		PURPLE_RANGED_GUARD_MAX = 108, -- 盾ガードフェーズの最大継続時間 [F]
		PURPLE_RANGED_FIRE_PHASE_MIN = 90, -- 射撃フェーズの最小継続時間 [F]
		PURPLE_RANGED_FIRE_PHASE_MAX = 180, -- 射撃フェーズの最大継続時間 [F]
		MAX_NPC_COUNT = 8, -- 無傷撃破で増える戦闘 NPC の最大同時存在数
		NO_DAMAGE_DEATHS_TO_MULTIPLY = 1, -- プレイヤーにダメージを与えられずに死亡した際、増殖するまでの必要回数（1回無傷撃破で増殖）
		EXTRA_NPC_SPAWN_SPACING = 5.0, -- 増員された NPC 同士が重ならないようずらす配置間隔 [studs]
		TURN_RESPONSIVENESS = 14, -- プレイヤーの方向へ向き直す補間スピード
	},

	-- ========================================
	-- 移動速度設定（camera 基準）
	-- ========================================
	DEFAULT_WALK_SPEED = 12.8, -- 通常時の移動速度（デフォルト16の80%）
	SPRINT_SPEED = 21.12, -- スプリント（ラン）時の移動速度（19.2の110%）
	GUARD_SPEED_MULTIPLIER = 0.5, -- 盾ガード中の移動速度倍率（0.5 = 通常の半分 = 6.4）

	-- ========================================
	-- 8方向移動・走行・ジャンプアニメーション設定（カメラ基準の移動角度で自動切り替え）
	-- ========================================
	MOVEMENT_ANIMATIONS = {
		BASE_SPEED_COEFFICIENT = 1.8, -- 通常歩行モーションの基準再生速度倍率
		RUN_SPEED_COEFFICIENT = 1.62, -- 走行（Run*）モーションの再生速度倍率（1.8の90%）
		JUMP_SPEED = 1.0, -- ジャンプモーションの再生速度倍率
		FADE_TIME = 7, -- 歩行・走行モーション切替時のフェード時間 [F]
		JUMP_FADE_TIME = 5, -- ジャンプモーション再生時のフェード時間 [F]
		MOVE_THRESHOLD = 0.05, -- 移動中とみなす MoveDirection.Magnitude のしきい値
		ANIMATION_IDS = {
			WalkBackward = "rbxassetid://81434554840682",
			WalkBackwardLeft = "rbxassetid://115804539000790",
			WalkBackwardRight = "rbxassetid://131167114929389",
			WalkForward = "rbxassetid://75633726636980",
			WalkForwardLeft = "rbxassetid://122967208874096",
			WalkForwardRight = "rbxassetid://103740428568084",
			WalkLeft = "rbxassetid://97450761873876",
			WalkRight = "rbxassetid://112965410363510",

			RunForward = "rbxassetid://131540000484059",
			RunForwardLeft = "rbxassetid://131540000484059",
			RunForwardRight = "rbxassetid://131540000484059",
			RunLeft = "rbxassetid://131540000484059",
			RunRight = "rbxassetid://131540000484059",

			-- ジャンプ
			Jump = "rbxassetid://108024147582174",
		},
	} :: MovementAnimationSettings,

	-- ========================================
	-- スタミナ・バーンアウト設定（camera プロジェクト準拠・StaminaServer と共有）
	-- ========================================
	STAMINA_SETTINGS = {
		MAX_STAMINA = 100,
		INITIAL_STAMINA = 100,
		REGEN_ENABLED = true,
		REGEN_RATE_PER_SECOND = 7.5, -- 通常回復速度（毎秒）
		REGEN_DELAY_AFTER_CONSUME = 5.0, -- 消費後に回復開始するまでの待機時間 [秒]（StaminaServer 共有）
		BURNOUT_TOTAL_RECOVERY_TIME = 25.0, -- バーンアウト完全回復までのトータル時間 [秒]（StaminaServer 共有）
		BURNOUT_START_DELAY = 0.0, -- バーンアウト突入後の回復開始待機時間 [秒]（StaminaServer 共有）
		DASH_STAMINA_COST = 35, -- ドッジ1回のスタミナ消費量（35未満で発動時は0になりバーンアウト）
		SPRINT_STAMINA_COST = 1, -- スプリント時の消費量
		SPRINT_STAMINA_INTERVAL = 0.8, -- スプリント消費間隔 [秒]（48F相当）
	},

	-- ========================================
	-- 盾ガードアニメーション設定 [時間単位: F]
	-- ========================================
	GUARD_ANIMATION_ID = "rbxassetid://89016941449322", -- ShieldGuard
	GUARD_FADE_IN_TIME = 7, -- [F]
	GUARD_FADE_OUT_TIME = 8, -- [F]

	-- ========================================
	-- ガンシールド構えアニメーション設定（腰撃ち range / 狙撃 sniper カメラモード連動）[時間単位: F]
	-- ========================================
	GUN_SHIELD_STANCE = {
		NAME = "GunShieldStance",
		ANIMATION_ID = "rbxassetid://113345081295614", -- 左手前・盾表面上向き・右手中間支え（脚ウェイト0・歩行合成対応）
		FADE_IN_TIME = 8, -- [F]
		FADE_OUT_TIME = 8, -- [F]
		AIM_PITCH_ENABLED = true, -- ガンシールド構え中にカメラ上下角に合わせて上半身をのけぞらせ／下向きにする
		MAX_PITCH_UP_DEG = 50, -- 上向き（のけぞり）の最大角度 [度]
		MAX_PITCH_DOWN_DEG = 55, -- 下向き（前屈み）の最大角度 [度]
		PITCH_FOLLOW_MULTIPLIER = 1.0, -- カメラ上下角に対する上半身追従倍率（1.0 = 銃口と照準上下が一致）
		NECK_EXTRA_PITCH_RATIO = 0.15, -- 首への追加ピッチ比率（視線をより自然に照準方向へ向ける）
		WAIST_PIVOT_Y = -1.0, -- 上半身を傾ける支点の Y オフセット [studs]（股関節中心と一致させ脚のズレを防止）
		PITCH_LERP_SPEED = 16, -- 上下傾き・直立復帰の補間スピード
		PITCH_SYNC_INTERVAL_FRAMES = 4, -- 他プレイヤーへ上下角度を同期する最小送信間隔 [F]
	} :: GunShieldStanceConfig,

	-- ========================================
	-- 射撃モード（アサルトライフル想定：フルオート・拡散・反動・残弾自動回復・実体弾）[時間単位: F]
	-- ========================================
	RANGED_COMBAT = {
		MAX_AMMO = 100, -- 最大残弾数（スポーン／リスポーン時 100 発）
		FIRE_INTERVAL = 6, -- 連射間隔 [F]（6F = 毎秒 10 発 / 600 RPM）
		AMMO_REGEN_DELAY = 120, -- 射撃モード中に自動回復を開始するまでの未射撃時間 [F]（120F = 2 秒）
		AMMO_REGEN_INTERVAL = 3, -- 1 発あたりの自動回復間隔 [F]（3F × 100 = 300F = 5 秒で全回復）
		MIN_DAMAGE = 7, -- 基本ダメージ最小値
		MAX_DAMAGE = 9, -- 基本ダメージ最大値
		HEADSHOT_MULTIPLIER = 1.5, -- ヘッドショット時のダメージ倍率
		FALLOFF_START_DISTANCE = 80, -- 距離減衰の開始距離 [studs]
		MAX_RANGE = 180, -- 最大射程 [studs]（超過すると弾が消滅）
		MIN_DAMAGE_MULTIPLIER = 0.5, -- 最大射程到達時の最低ダメージ倍率
		SHIELD_BLOCK_DAMAGE_MULTIPLIER = 0, -- 正面の盾ガード成立時のダメージ倍率（0 = 完全防御）
		BULLET_SPEED = 360, -- 実体弾の弾速 [studs/sec]
		BULLET_GRAVITY = 0, -- 実体弾の重力落下加速度 [studs/sec^2]（0 = 直線弾道）
		MUZZLE_FLASH_DURATION = 3, -- マズルフラッシュ表示時間 [F]
		IMPACT_FX_DURATION = 12, -- 着弾火花エフェクト表示時間 [F]
		MAX_MUZZLE_ORIGIN_OFFSET = 10.0, -- サーバー側で許容するキャラ位置からの銃口距離上限 [studs]
		BARREL_LOCAL_OFFSETS = {
			Vector3.new(-0.28, -1.42, -0.35), -- 左銃身マズル位置（MedievalShield ローカル座標）
			Vector3.new(0.28, -1.42, -0.35), -- 右銃身マズル位置（MedievalShield ローカル座標）
		},
		FALLBACK_MUZZLE_OFFSET = Vector3.new(-0.35, 0.45, -2.2), -- 盾取得不可時の HRP 基準フォールバック銃口
		DOT_SIZE_PX = 4, -- 射撃クロスヘア中央ドット直径 [px]
		LINE_THICKNESS_PX = 2, -- 射撃クロスヘア本体ライン幅 [px]
		OUTLINE_THICKNESS_PX = 1, -- 射撃クロスヘア外側黒枠幅 [px]
		MODE_LERP_FRAMES = 6, -- range ↔ sniper 切替時の拡散範囲補間基準時間 [F]
		SPREAD = {
			range = {
				MIN_HALF_PX = 16,
				MAX_HALF_PX = 64,
				SHOT_ADD_PX = 7,
				SHRINK_PX_PER_SEC = 48,
				CORNER_LENGTH_MIN_PX = 10,
				CORNER_LENGTH_MAX_PX = 14,
				BAR_LENGTH_MIN_PX = 10,
				BAR_LENGTH_MAX_PX = 20,
				BAR_GAP_PX = 5,
			},
			sniper = {
				MIN_HALF_PX = 8,
				MAX_HALF_PX = 34,
				SHOT_ADD_PX = 4,
				SHRINK_PX_PER_SEC = 56,
				CORNER_LENGTH_MIN_PX = 8,
				CORNER_LENGTH_MAX_PX = 11,
				BAR_LENGTH_MIN_PX = 8,
				BAR_LENGTH_MAX_PX = 16,
				BAR_GAP_PX = 4,
			},
		},
		RECOIL = {
			KICK_FRAMES = 3, -- 1 発の反動を加算し切る短いキック補間時間 [F]（自動復帰なし）
			PITCH_MIN_DEG = 1.1, -- 腰撃ち時の上反動最小 [度/発]
			PITCH_MAX_DEG = 1.5, -- 腰撃ち時の上反動最大 [度/発]
			YAW_MAX_DEG = 0.75, -- 腰撃ち時の左右ランダム反動最大振幅 [度/発]
			SNIPER_MULTIPLIER = 0.65, -- 狙撃モード時の反動軽減倍率
		},
	} :: RangedCombatConfig,

	-- ========================================
	-- ドッジ（シフト＋WASD 滑走ステップ回避）設定 [時間単位: F]
	-- ========================================
	DODGE_SETTINGS = {
		DISTANCE = 8.0, -- 滑るようにステップする距離 [studs]
		SPEED = 32.0, -- 移動スピード [studs/sec]
		DURATION = 15, -- 基準ステップ時間 [F]（通常は DISTANCE / SPEED から自動計算 = 15F）
		INVINCIBLE_DURATION = 30, -- 移動開始から打撃・蹴りを喰らわない無敵時間 [F]
		COOLDOWN = 39, -- 次のドッジを出せるようになるまでのクールダウン [F]
		SLASH_CANCEL_GRACE_FRAMES = 5, -- 通常3連撃の攻撃判定終了後（およびガード弾かれ直後）にダッシュキャンセルできる猶予 [F]
		EASING_STYLE = Enum.EasingStyle.Quad, -- 滑走ステップのイージング種類
		EASING_DIRECTION = Enum.EasingDirection.Out, -- 初速が速く滑らかに減速
		ANIMATION_FADE_TIME = 3, -- ドッジモーションのフェード時間 [F]
		ANIMATION_IDS = {
			Forward = "rbxassetid://87888590656366", -- Dodge_Forward（前方）
			Backward = "rbxassetid://116516114768638", -- Dodge_Backward（後方）
			Left = "rbxassetid://132438616504584", -- Dodge_Left（左）
			Right = "rbxassetid://133252285621741", -- Dodge_Right（右）
		},
	},

	-- ========================================
	-- 前蹴り（右クリック押下中 + 左クリック）モーション・前進設定 [時間単位: F]
	-- ========================================
	KICK_ATTACK = {
		NAME = "FrontKick",
		HIT_KEY = "Kick",
		ANIMATION_ID = "rbxassetid://118714307877423",
		DURATION = 51, -- [F]（発生 25F に合わせた溜め延長版）
		EXTRA_RECOVERY = 17, -- 蹴り後の追加後隙 [F]（+10F延長：全体硬直 68F）
		COOLDOWN = 9, -- [F]
		FADE_TIME = 4, -- [F]
		LUNGE_DISTANCE = 3.5,
		LUNGE_SPEED = 16.0,
		LUNGE_START_DELAY = 20, -- [F]（蹴り出し直前から踏み込み開始）
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: KickAttackConfig,

	-- ========================================
	-- コンボ2発目派生：回転蹴り モーション・前進設定（2連撃で終了）[時間単位: F]
	-- ========================================
	MMA_KICK_ATTACK = {
		NAME = "回転蹴り",
		HIT_KEY = "MmaKick",
		ANIMATION_ID = "rbxassetid://79750874069174",
		DURATION = 92, -- 元アニメ基準 [F]（1.5x再生時 約 61F）
		PLAYBACK_SPEED = 1.5, -- 再生速度（1.5 = 150%、変更すると硬直時間・当たり判定時間も連動します）
		EXTRA_RECOVERY = 7, -- 蹴り後の追加後隙 [F]（実時間 7F）
		COOLDOWN = 9, -- [F]
		FADE_TIME = 5, -- [F]
		LUNGE_DISTANCE = 4.5,
		LUNGE_SPEED = 12.0,
		LUNGE_START_DELAY = 4, -- 元アニメ基準 [F]
		LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: MmaKickAttackConfig,

	-- ========================================
	-- コンボ3発目派生：飛び回し蹴り モーション・前進設定（剣2連撃後→蹴りで派生・3連撃で終了）[時間単位: F]
	-- ========================================
	SPIN_KICK_ATTACK = {
		NAME = "飛び回し蹴り",
		HIT_KEY = "SpinKick",
		ANIMATION_ID = "rbxassetid://72156021666551",
		DURATION = 147, -- 元アニメ基準 [F]（2.5x再生時 約 59F）
		PLAYBACK_SPEED = 2.5, -- 再生速度（2.5 = 250%、変更すると硬直時間・当たり判定時間も連動します）
		EXTRA_RECOVERY = 7, -- 蹴り後の追加後隙 [F]（実時間 7F）
		COOLDOWN = 9, -- [F]
		FADE_TIME = 5, -- [F]
		LUNGE_DISTANCE = 5.5,
		LUNGE_SPEED = 14.0,
		LUNGE_START_DELAY = 57, -- 元アニメ基準 [F]（2.5x再生時 約 23F）
		LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: MmaKickAttackConfig,

	-- ========================================
	-- ブレイクショット（ひるみ暗転中の10度傾きラインがハートをかすめた後に左クリックで発動・回転袈裟斬り）設定 [時間単位: F]
	-- ========================================
	BREAK_SHOT = {
		NAME = "回転袈裟斬り",
		HIT_KEY = "BreakShot",
		ANIMATION_ID = "rbxassetid://107554826494893",
		DURATION = 51, -- [F]
		COOLDOWN = 15, -- [F]
		FADE_TIME = 4, -- [F]
		MAX_RANGE = 8.0, -- 近接間合い（8スタッド以内）でのみ暗転表示・発動可能
		AIM_TOLERANCE_MULTIPLIER = 1.0, -- ハートの見かけ半径に対するかすめ許容倍率
		MIN_AIM_PIXEL_RADIUS = 18, -- かすめ判定の最小ハート半径 [px]
		SLASH_LINE_ANGLE_DEG = 10, -- クロスヘア中央基準の暗転解除ライン傾き角度 [度]（時計回り・右上→左下）
		SLASH_LINE_WIDTH_RATIO = 0.055, -- 画面高さに対する暗転解除ライン基準幅の比率
		SLASH_LINE_MIN_WIDTH_PX = 42, -- 暗転解除ラインの基準最小幅 [px]
		SLASH_LINE_MAX_WIDTH_PX = 84, -- 暗転解除ラインの基準最大幅 [px]
		DEFAULT_SLIT_WIDTH_SCALE = 1.0, -- ステータス Attribute（BreakShotSlitWidthScale）未設定時の幅倍率
		OVERLAY_EDGE_SOFT_WIDTH_PX = 14, -- 暗転境界のぼかし幅 [px]
		OVERLAY_DARK_TRANSPARENCY = 0.48, -- 暗転部分の黒透過率（低いほど暗い）
		OVERLAY_FADE_IN_DURATION = 5, -- 暗転フェードイン時間 [F]
		OVERLAY_FADE_OUT_DURATION = 8, -- 暗転フェードアウト時間 [F]
		TRAIL_START_RATIO = 0.64,
		TRAIL_END_RATIO = 0.88,
		LUNGE_STOP_DISTANCE = 2.8, -- ターゲット手前 2.8 スタッドまで踏み込む
		LUNGE_SPEED = 24.0,
		LUNGE_START_DELAY = 4, -- [F]
		LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: BreakShotAttackConfig,

	-- ========================================
	-- ダッシュ攻撃（ドッジ中に左クリックで派生・転換した瞬間に無敵解除）[時間単位: F]
	-- ========================================
	DASH_ATTACKS = {
		-- 前方ダッシュ攻撃：突き（6スタッド前進）
		Forward = {
			NAME = "突き",
			HIT_KEY = "DashThrust",
			ANIMATION_ID = "rbxassetid://101722036737899",
			DURATION = 44, -- [F]
			COOLDOWN = 12, -- [F]
			FADE_TIME = 4, -- [F]
			TRAIL_START_RATIO = 0.16,
			TRAIL_END_RATIO = 0.50,
			LUNGE_DISTANCE = 6.0,
			LUNGE_SPEED = 20.0,
			LUNGE_START_DELAY = 4, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		-- 左ダッシュ攻撃：回転足払い（12スタッド前進）
		Left = {
			NAME = "回転足払い",
			HIT_KEY = "DashSweep",
			ANIMATION_ID = "rbxassetid://140543421281636",
			DURATION = 42, -- [F]
			COOLDOWN = 12, -- [F]
			FADE_TIME = 4, -- [F]
			TRAIL_START_RATIO = 0.42,
			TRAIL_END_RATIO = 0.74,
			LUNGE_DISTANCE = 12.0,
			LUNGE_SPEED = 24.0,
			LUNGE_START_DELAY = 6, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		-- 右ダッシュ攻撃：回転足払い（12スタッド前進）
		Right = {
			NAME = "回転足払い",
			HIT_KEY = "DashSweep",
			ANIMATION_ID = "rbxassetid://140543421281636",
			DURATION = 42, -- [F]
			COOLDOWN = 12, -- [F]
			FADE_TIME = 4, -- [F]
			TRAIL_START_RATIO = 0.42,
			TRAIL_END_RATIO = 0.74,
			LUNGE_DISTANCE = 12.0,
			LUNGE_SPEED = 24.0,
			LUNGE_START_DELAY = 6, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		-- 後方ダッシュ攻撃：回転斬り上げ（10スタッド前進）
		Backward = {
			NAME = "回転斬り上げ",
			HIT_KEY = "DashUppercut",
			ANIMATION_ID = "rbxassetid://96581418252142",
			DURATION = 46, -- [F]
			COOLDOWN = 12, -- [F]
			FADE_TIME = 4, -- [F]
			TRAIL_START_RATIO = 0.44,
			TRAIL_END_RATIO = 0.74,
			LUNGE_DISTANCE = 10.0,
			LUNGE_SPEED = 22.0,
			LUNGE_START_DELAY = 6, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
	} :: { [string]: DashAttackConfig },

	-- ========================================
	-- 背面ヒット（よろけ発生）時の自動素早い追撃（バックダッシュ攻撃モーション：回転斬り上げ）[時間単位: F]
	-- ========================================
	BACK_FOLLOWUP = {
		NAME = "回転斬り上げ",
		HIT_KEY = "BackFollowup",
		ANIMATION_ID = "rbxassetid://96581418252142",
		TRIGGER_DELAY = 6, -- 背面ヒット確認から自動追撃へ移行する短い繋ぎ間 [F]
		DURATION = 46, -- 元アニメ基準 [F]（1.45x再生時 約 32F）
		PLAYBACK_SPEED = 1.45, -- 素早く追撃する再生速度倍率
		COOLDOWN = 12, -- 追撃後のクールダウン [F]
		FADE_TIME = 3, -- [F]
		TRAIL_START_RATIO = 0.40,
		TRAIL_END_RATIO = 0.76,
		LUNGE_STOP_DISTANCE = 2.8, -- 千鳥足中の相手の手前 2.8 スタッドまで自動追尾踏み込み
		LUNGE_MIN_DISTANCE = 2.0, -- 最低踏み込み距離 [studs]
		LUNGE_MAX_DISTANCE = 10.0, -- 最大踏み込み距離 [studs]
		LUNGE_SPEED = 26.0, -- 素早く距離を詰める踏み込み速度 [studs/sec]
		LUNGE_START_DELAY = 3, -- 元アニメ基準 [F]
		LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: BackFollowupAttackConfig,

	-- ========================================
	-- ジャンプ斬り（ジャンプ上昇中に左クリック→頂点から再生・48Fホールド落下・着地攻撃）[時間単位: F]
	-- ========================================
	JUMP_SLASH_ATTACK = {
		NAME = "ジャンプ斬り",
		HIT_KEY = "JumpSlash",
		ANIMATION_ID = "rbxassetid://87204580852517",
		DURATION = 90, -- 元アニメ全長 [F]
		HOLD_FRAME = 48, -- 落下継続時にポーズ固定＆判定継続するキーフレーム [F]（11番目・0.800s）
		AIR_PLAYBACK_SPEED = 3.0, -- 頂点→平地着地（約 16F）に合わせて 0F→48F を再生する速度倍率
		LAND_PLAYBACK_SPEED = 2.625, -- 着地後の 48F→90F（42F）を約 16F で再生（Large 35F 硬直に対して攻撃側有利）
		LAND_ACTIVE_FRAMES = 6, -- 着地瞬間に攻撃判定を維持・発生させる時間 [F]
		MAX_AIR_DURATION = 300, -- 高所落下時の安全上限時間 [F]（5秒）
		COOLDOWN = 0, -- 着地硬直明けにすぐ有利フレームから追撃可能 [F]
		FADE_TIME = 3, -- [F]
		TRAIL_START_FRAME = 36, -- 剣閃トレイル開始フレーム [F]
		TRAIL_END_FRAME = 60, -- 着地後の剣閃トレイル終了フレーム [F]
	} :: JumpSlashAttackConfig,

	-- ========================================
	-- 格闘スキル「スラッシュ（Eキー）」設定（20F 予備動作 → 24 スタッド高速突進斬り・CT 900F）[時間単位: F]
	-- ========================================
	SLASH_SKILL = {
		NAME = "スラッシュ",
		HIT_KEY = "SlashSkill",
		ANIMATION_ID = "rbxassetid://81515148249618", -- スラッシュ（元アニメ 29F：0F〜8F 振りかぶり / 8F〜29F 斬り抜き＆残心）
		DURATION = 41, -- 実再生全長 [F]（0F〜20F 溜め 0.40x ＋ 20F〜41F 斬り抜き 1.0x）
		WINDUP_FRAMES = 20, -- 予備動作フレーム [F]（この間その場再生・前進なし・判定なし）
		WINDUP_PLAYBACK_SPEED = 0.40, -- 0F〜20F で元アニメの 0F〜8F を溜め再生する速度倍率
		SLASH_PLAYBACK_SPEED = 1.0, -- 20F 到達時に元アニメ 8F〜29F を一気に斬り抜く速度倍率
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- スキル終了直後の連打硬直マージン [F]
		FADE_TIME = 3, -- [F]
		TRAIL_START_RATIO = 20 / 41, -- 20F の突進開始から剣閃トレイルを表示
		TRAIL_END_RATIO = 36 / 41, -- 36F で剣閃トレイルを終了
		LUNGE_DISTANCE = 24.0, -- 突進距離 [studs]
		LUNGE_SPEED = 120.0, -- 突進速度 [studs/sec]（24 / 120 = 12F 間で高速突進）
		LUNGE_START_DELAY = 20, -- 突進開始ディレイ [F]（ACTIVE_START = 20F と同期）
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		GUARD_RECOIL_STUN = 30, -- 通常ガードされたときの攻撃側硬直 [F]（防御側 25F に対し -5F 不利、最速 Slash1 発生 7F に対しガード間に合う）
		GUARD_RECOIL_PUSHBACK_SPEED = 7, -- 通常ガードされたときの軽い押し戻し速度 [studs/sec]
		GUARD_RECOIL_PUSHBACK_DURATION = 5, -- 通常ガードされたときの押し戻し時間 [F]
		SKILL_CANCEL_HIT_GRACE = 8, -- 対象剣撃ヒット後、攻撃終了時刻に加えてスキルキャンセルを受け付ける猶予 [F]
		SKILL_CANCEL_GUARD_WINDOW = 18, -- 対象剣撃が通常ガードされた後、弾かれ硬直をキャンセルしてスキル発動できる受付時間 [F]
		SKILL_CANCEL_MEDIUM_HIT_DELAY = 14, -- Medium 剣撃（DashThrust）ヒット後にキャンセル解禁するまでの待機 [F]（31F硬直に対し+3FでJG可能）
		SKILL_CANCEL_LARGE_HIT_DELAY = 18, -- Large 剣撃（Slash3/DashSweep/DashUppercut/JumpSlash）ヒット後の解禁待機 [F]（35F硬直に対し+3FでJG可能）
	} :: SlashSkillConfig,

	-- ========================================
	-- パリィ（ジャストガード成功後 5F 以内に左クリックで発動）[時間単位: F]
	-- ========================================
	PARRY_ATTACK = {
		NAME = "パリィ",
		HIT_KEY = "Parry",
		ANIMATION_ID = "rbxassetid://88199350799690",
		INPUT_WINDOW = 5, -- ジャストガード成功後のパリィ受付時間 [F]
		DURATION = 76, -- 元アニメ基準 [F]（1.5x再生時 約 51F）
		PLAYBACK_SPEED = 1.5, -- 再生速度（1.5 = 150%、キレ良く発動＆ブレイクショット追撃可能）
		COOLDOWN = 9, -- [F]
		FADE_TIME = 3, -- [F]
		LUNGE_DISTANCE = 3.5, -- ガードバック後でも確実に届く軽い踏み込み [studs]
		LUNGE_SPEED = 18.0,
		LUNGE_START_DELAY = 4, -- 元アニメ基準 [F]
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: ParryAttackConfig,

	-- ========================================
	-- 連撃（コンボ）共通設定 [時間単位: F]
	-- ========================================
	MAX_COMBO_STEP = 3,
	COMBO_RESET_WINDOW = 0, -- [F]（ディレイ入力禁止：CANCEL_TIME 経過後の遅延連撃は不可）
	COMBO_FINISH_COOLDOWN = 21, -- [F]
	COMBO_BUFFER_RATIO = 0.20, -- 先行入力受付開始比率（1撃目 6F〜21F / 2撃目 6F〜20F の 14〜15F 間で受付）
	SLASH_FADE_TIME = 4, -- [F]
	SLASH_LOCK_JUMP = true,

	-- ========================================
	-- 連撃ごとのアニメーションID・自動前進（踏み込み）設定 [時間単位: F]
	-- ========================================
	COMBO_ATTACKS = {
		[1] = {
			NAME = "Slash1_DownLeft",
			HIT_KEY = "Slash1",
			ANIMATION_ID = "rbxassetid://101202697548986",
			DURATION = 30, -- [F]
			CANCEL_TIME = 21, -- [F]
			TRAIL_START_RATIO = 0.24,
			TRAIL_END_RATIO = 0.62,
			LUNGE_DISTANCE = 4.0,
			LUNGE_SPEED = 18.0,
			LUNGE_START_DELAY = 5, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		[2] = {
			NAME = "Slash2_HorizontalRight",
			HIT_KEY = "Slash2",
			ANIMATION_ID = "rbxassetid://94207046690937",
			DURATION = 29, -- [F]
			CANCEL_TIME = 20, -- [F]
			TRAIL_START_RATIO = 0.22,
			TRAIL_END_RATIO = 0.66,
			LUNGE_DISTANCE = 4.5,
			LUNGE_SPEED = 20.0,
			LUNGE_START_DELAY = 4, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		[3] = {
			NAME = "回転水平斬り",
			HIT_KEY = "Slash3",
			ANIMATION_ID = "rbxassetid://119427418420578",
			DURATION = 42, -- [F]
			CANCEL_TIME = 42, -- [F]
			TRAIL_START_RATIO = 0.42,
			TRAIL_END_RATIO = 0.67,
			LUNGE_DISTANCE = 5.5,
			LUNGE_SPEED = 15.0,
			LUNGE_START_DELAY = 6, -- [F]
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
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.getAttackConfig(step)
	local lungeEnd = (cfg.LUNGE_START_DELAY / frameRate) + CombatConfig.getLungeDuration(step)
	return math.max(cfg.DURATION / frameRate, lungeEnd)
end

function CombatConfig.getKickLungeDuration(): number
	local cfg = CombatConfig.KICK_ATTACK
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getKickMoveLockDuration(): number
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.KICK_ATTACK
	local lungeEnd = (cfg.LUNGE_START_DELAY / frameRate) + CombatConfig.getKickLungeDuration()
	return math.max(cfg.DURATION / frameRate, lungeEnd) + ((cfg.EXTRA_RECOVERY or 0) / frameRate)
end

function CombatConfig.getMmaKickDuration(): number
	local cfg = CombatConfig.MMA_KICK_ATTACK
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return cfg.DURATION / (CombatConfig.FRAME_RATE * speed)
end

function CombatConfig.getMmaKickLungeDuration(): number
	local cfg = CombatConfig.MMA_KICK_ATTACK
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return (cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED) / speed
end

function CombatConfig.getMmaKickMoveLockDuration(): number
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.MMA_KICK_ATTACK
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	local lungeEnd = (cfg.LUNGE_START_DELAY / (frameRate * speed)) + CombatConfig.getMmaKickLungeDuration()
	return math.max(CombatConfig.getMmaKickDuration(), lungeEnd) + ((cfg.EXTRA_RECOVERY or 0) / frameRate)
end

function CombatConfig.getSpinKickDuration(): number
	local cfg = CombatConfig.SPIN_KICK_ATTACK
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return cfg.DURATION / (CombatConfig.FRAME_RATE * speed)
end

function CombatConfig.getSpinKickLungeDuration(): number
	local cfg = CombatConfig.SPIN_KICK_ATTACK
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return (cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED) / speed
end

function CombatConfig.getSpinKickMoveLockDuration(): number
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.SPIN_KICK_ATTACK
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	local lungeEnd = (cfg.LUNGE_START_DELAY / (frameRate * speed)) + CombatConfig.getSpinKickLungeDuration()
	return math.max(CombatConfig.getSpinKickDuration(), lungeEnd) + ((cfg.EXTRA_RECOVERY or 0) / frameRate)
end

function CombatConfig.getDodgeDuration(): number
	local cfg = CombatConfig.DODGE_SETTINGS
	if cfg.DISTANCE > 0 and cfg.SPEED > 0 then
		return cfg.DISTANCE / cfg.SPEED
	end
	return cfg.DURATION / CombatConfig.FRAME_RATE
end

function CombatConfig.getDashAttackConfig(dirKey: string): DashAttackConfig
	return CombatConfig.DASH_ATTACKS[dirKey] or CombatConfig.DASH_ATTACKS.Forward
end

function CombatConfig.getDashAttackLungeDuration(dirKey: string): number
	local cfg = CombatConfig.getDashAttackConfig(dirKey)
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getDashAttackMoveLockDuration(dirKey: string): number
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.getDashAttackConfig(dirKey)
	local lungeEnd = (cfg.LUNGE_START_DELAY / frameRate) + CombatConfig.getDashAttackLungeDuration(dirKey)
	return math.max(cfg.DURATION / frameRate, lungeEnd)
end

function CombatConfig.getParryDuration(): number
	local cfg = CombatConfig.PARRY_ATTACK
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return cfg.DURATION / (CombatConfig.FRAME_RATE * speed)
end

function CombatConfig.getParryLungeDuration(): number
	local cfg = CombatConfig.PARRY_ATTACK
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return (cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED) / speed
end

function CombatConfig.getParryMoveLockDuration(): number
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.PARRY_ATTACK
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	local lungeEnd = (cfg.LUNGE_START_DELAY / (frameRate * speed)) + CombatConfig.getParryLungeDuration()
	return math.max(CombatConfig.getParryDuration(), lungeEnd)
end

function CombatConfig.getBackFollowupDuration(): number
	local cfg = CombatConfig.BACK_FOLLOWUP
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	return cfg.DURATION / (CombatConfig.FRAME_RATE * speed)
end

function CombatConfig.getBackFollowupMoveLockDuration(lungeDistance: number?): number
	local frameRate = CombatConfig.FRAME_RATE
	local cfg = CombatConfig.BACK_FOLLOWUP
	local speed = if cfg.PLAYBACK_SPEED > 0 then cfg.PLAYBACK_SPEED else 1
	local dist = if lungeDistance and lungeDistance > 0 then lungeDistance else cfg.LUNGE_MIN_DISTANCE
	local lungeDur = if cfg.LUNGE_SPEED > 0 then (dist / cfg.LUNGE_SPEED) else 0
	local lungeEnd = (cfg.LUNGE_START_DELAY / (frameRate * speed)) + lungeDur
	return math.max(CombatConfig.getBackFollowupDuration(), lungeEnd)
end

function CombatConfig.getJumpSlashLandRecoveryDuration(): number
	local cfg = CombatConfig.JUMP_SLASH_ATTACK
	local remainFrames = math.max(0, cfg.DURATION - cfg.HOLD_FRAME)
	local speed = if cfg.LAND_PLAYBACK_SPEED > 0 then cfg.LAND_PLAYBACK_SPEED else 1
	return remainFrames / (CombatConfig.FRAME_RATE * speed)
end

function CombatConfig.getSlashSkillLungeDuration(): number
	local cfg = CombatConfig.SLASH_SKILL
	if cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getSlashSkillMoveLockDuration(): number
	local cfg = CombatConfig.SLASH_SKILL
	local animDuration = cfg.DURATION / CombatConfig.FRAME_RATE
	local lungeEnd = (cfg.LUNGE_START_DELAY / CombatConfig.FRAME_RATE) + CombatConfig.getSlashSkillLungeDuration()
	return math.max(animDuration, lungeEnd)
end

return CombatConfig
