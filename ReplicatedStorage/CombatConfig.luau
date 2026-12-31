--!strict
-- 戦闘アクションのダメージ・当たり判定・ガード有利・やられモーション・SFX・NPC AI・スタミナ/バーンアウト・移動/ドッジ/スプリント・アニメーションID設定モジュール
-- ※ このファイル冒頭の設定テーブルの数値を変更するだけで、攻撃力・ガードバック・有利硬直・当たり判定等を自由に調整できます
-- ※ 技・アクション・当たり判定・硬直・ガード・フェード・クールダウン等の時間は整数フレーム（FRAME_RATE = 60F = 1秒）で管理しています

export type SoundEffectConfig = {
	SOUND_ID: string,
	VOLUME: number,
	PLAYBACK_SPEED: number,
	PITCH_VARIATION: number,
	START_TIME: number?,
}

export type HitReactionKey = "Small" | "Medium" | "Large" | "FaceCrumple" | "Stagger" | "Nokezori" | "Blowback" | "BlowbackProne"
export type ElementType = "Fire" | "Water" | "Earth" | "Poison" | "Wind"

export type ElementDamageConfig = {
	ELEMENT: ElementType,
	MIN: number,
	MAX: number,
}

export type BurnStatusConfig = {
	NAME: string,
	ANIMATION_ID: string,
	DURATION: number,
	TICK_INTERVAL: number,
	TICK_DAMAGE: number,
	RUN_SPEED: number,
	TURN_RESPONSIVENESS: number,
	PLAYBACK_SPEED: number,
	FADE_TIME: number,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
}

export type ElementStatusConfig = {
	ELEMENTS: { ElementType },
	THRESHOLD: number,
	BURN: BurnStatusConfig,
}

export type PushDirectionMode = "AttackerForward" | "FromOrigin" | "LateralAngle"
export type SlamOrientation = "Supine" | "Prone" | "Auto"

export type KnockbackConfig = {
	DISTANCE: number?,
	HEIGHT: number?,
	DURATION: number?,
	DIRECTION_MODE: PushDirectionMode?,
	ANGLE_DEG: number?,
}

export type ResolvedKnockbackConfig = {
	DISTANCE: number,
	HEIGHT: number,
	DURATION: number,
	DIRECTION_MODE: PushDirectionMode,
	ANGLE_DEG: number,
}

export type MoveHitConfig = {
	REACTION: HitReactionKey?,
	STUN: number?,
	COUNTER_STUN: number?,
	BLOWBACK: boolean?,
	SLAM: SlamOrientation?,
	HEAD_TOWARD_ATTACKER: boolean?,
	GETUP_INVINCIBLE_START: number?,
	KNOCKBACK: KnockbackConfig?,
}

export type ResolvedMoveHitConfig = {
	REACTION: HitReactionKey,
	STUN: number,
	COUNTER_STUN: number,
	BLOWBACK: boolean,
	SLAM: SlamOrientation?,
	HEAD_TOWARD_ATTACKER: boolean,
	GETUP_INVINCIBLE_START: number?,
	KNOCKBACK: ResolvedKnockbackConfig,
}

export type MoveGuardConfig = {
	DEFENDER_STUN: number?,
	ATTACKER_RECOIL_STUN: number?,
	NO_RECOIL: boolean?,
	GUARD_BACK: KnockbackConfig?,
	ATTACKER_PUSHBACK: KnockbackConfig?,
}

export type ResolvedMoveGuardConfig = {
	DEFENDER_STUN: number,
	ATTACKER_RECOIL_STUN: number,
	NO_RECOIL: boolean,
	GUARD_BACK: ResolvedKnockbackConfig,
	ATTACKER_PUSHBACK: ResolvedKnockbackConfig,
}

export type HitReactionConfig = {
	NAME: string,
	ANIMATION_ID: string,
	DURATION: number,
	STUN_DURATION: number,
	COUNTER_STUN_DURATION: number,
	KNOCKBACK_SPEED: number,
	KNOCKBACK_DURATION: number,
	GETUP_INVINCIBLE_START: number?,
}

export type AttackHitboxConfig = {
	DAMAGE: number,
	STAMINA_GAIN: number?,
	ELEMENT_DAMAGE: ElementDamageConfig?,
	REACTION: HitReactionKey,
	HITBOX_SIZE: Vector3,
	HITBOX_OFFSET: CFrame,
	ACTIVE_START: number,
	ACTIVE_END: number,
	GUARD_BREAK: boolean,
	UNBLOCKABLE: boolean?,
	PIERCE_INVINCIBILITY: boolean?,
	ALLOW_DOWN_HIT: boolean?,
	HIT: MoveHitConfig?,
	COUNTER_HIT: MoveHitConfig?,
	GUARD: MoveGuardConfig?,
	-- 旧フィールド（互換用・新規調整は HIT / GUARD テーブルを使用してください）
	GUARD_PUSHBACK_MULTIPLIER: number?,
	GUARD_PUSHBACK_SPEED_OVERRIDE: number?,
	GUARD_PUSHBACK_DURATION_OVERRIDE: number?,
	KNOCKBACK_SPEED_MULTIPLIER: number?,
	LATERAL_PUSH_WEIGHT: number?,
	FORWARD_PUSH_WEIGHT: number?,
	NO_RECOIL_ON_NORMAL_GUARD: boolean?,
}

export type ComboAttackConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	CANCEL_TIME: number, -- 互換フォールバック（各系統の専用キャンセル枠が未指定時に使用）
	COMBO_CANCEL_TIME: number?, -- ターゲットコンボ次段（Slash1→Slash2 / Slash2→Slash3）専用キャンセル開始 [F]
	KICK_CANCEL_TIME: number?, -- 蹴り派生（Slash1→MmaKick / Slash2→SpinKick）専用キャンセル開始 [F]
	SKILL_CANCEL_TIME: number?, -- スキルキャンセル（空振り／ヒット解禁）専用キャンセル開始 [F]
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

export type JumpBoostSettings = {
	ENABLED: boolean,
	SPRINT_HORIZONTAL_SPEED: number,
	DODGE_HORIZONTAL_SPEED: number,
	HEIGHT_MULTIPLIER: number,
	AIR_STEER_RATE: number,
	AIR_BRAKE_RATE: number,
	MIN_BRAKE_SPEED: number,
	MIN_AIR_CHECK_FRAMES: number,
	MAX_DURATION_FRAMES: number,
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
	DODGE_RETURN_BONUS_DISTANCE: number?,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number?,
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

export type SlashSkillTiming = {
	durationFrames: number,
	windupFrames: number,
	windupPlaybackSpeed: number,
	activeStartFrames: number,
	activeEndFrames: number,
	lungeStartDelayFrames: number,
	trailStartRatio: number,
	trailEndRatio: number,
}

export type SlashSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	WINDUP_FRAMES: number,
	WINDUP_PLAYBACK_SPEED: number,
	SLASH_PLAYBACK_SPEED: number,
	CANCEL_DURATION: number,
	CANCEL_WINDUP_FRAMES: number,
	CANCEL_WINDUP_PLAYBACK_SPEED: number,
	CANCEL_ACTIVE_START: number,
	CANCEL_ACTIVE_END: number,
	CANCEL_LUNGE_START_DELAY: number,
	CANCEL_TRAIL_START_RATIO: number,
	CANCEL_TRAIL_END_RATIO: number,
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
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
	GUARD_RECOIL_STUN: number,
	GUARD_RECOIL_PUSHBACK_SPEED: number,
	GUARD_RECOIL_PUSHBACK_DURATION: number,
	SKILL_CANCEL_HIT_GRACE: number,
	SKILL_CANCEL_GUARD_WINDOW: number,
	SKILL_CANCEL_MEDIUM_HIT_DELAY: number,
	SKILL_CANCEL_LARGE_HIT_DELAY: number,
}

export type TackleSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	RUN_DISTANCE: number,
	RUN_SPEED: number,
	RUN_DURATION: number,
	POST_WALK_FRAMES: number,
	POST_WALK_SPEED: number,
	MULTI_HIT_INTERVAL: number,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
	PLAYBACK_SPEED: number,
	TURN_RESPONSIVENESS: number,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
}

export type DropKickConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	SUPER_ARMOR_END_FRAME: number,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
	COOLDOWN: number,
	FADE_TIME: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type BodySlamSkillConfig = {
	NAME: string,
	GRAB_HIT_KEY: string,
	IMPACT_HIT_KEY: string,
	SHOCKWAVE_HIT_KEY: string,
	GRAB_ANIMATION_ID: string,
	THROW_ANIMATION_ID: string,
	VICTIM_ANIMATION_ID: string,
	GRAB_TOTAL_DURATION: number,
	THROW_DURATION: number,
	IMPACT_FRAME: number,
	VICTIM_TOTAL_DURATION: number,
	VICTIM_DOWN_DURATION: number,
	GRAB_FRONT_OFFSET: number,
	GRAB_MIN_WALL_OFFSET: number,
	JUMP_START_FRAME: number,
	JUMP_FORWARD_DISTANCE: number,
	JUMP_PEAK_HEIGHT: number,
	SHOCKWAVE_RADIUS: number,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
	SHOCKWAVE_RING_DURATION: number,
}

export type BlowSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	ACTIVE_PLAYBACK_SPEED: number,
	RECOVERY_START_FRAME: number,
	RECOVERY_PLAYBACK_SPEED: number,
	SUPER_ARMOR_END_FRAME: number,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
	LUNGE_DISTANCE: number,
	LUNGE_SPEED: number,
	LUNGE_START_DELAY: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
}

export type SmiteSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	TAKEOFF_FRAME: number,
	APEX_FRAME: number,
	IMPACT_FRAME: number,
	FORWARD_DISTANCE: number,
	PEAK_HEIGHT: number,
	IMPACT_RADIUS: number,
	IMPACT_MAX_HEIGHT_DIFF: number,
	SUPER_ARMOR_START_FRAME: number,
	SUPER_ARMOR_END_FRAME: number,
	SUPER_ARMOR_DAMAGE_MULTIPLIER: number,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
	SHOCKWAVE_RING_DURATION: number,
}

export type IchimonjiSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	FLAME_START_FRAME: number,
	FLAME_END_FRAME: number,
	LUNGE_DISTANCE: number,
	LUNGE_START_DELAY: number,
	LUNGE_DURATION_FRAMES: number,
	LUNGE_EASING_STYLE: Enum.EasingStyle,
	LUNGE_EASING_DIRECTION: Enum.EasingDirection,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
}

export type StabSkillConfig = {
	NAME: string,
	HIT_KEY: string,
	ANIMATION_ID: string,
	DURATION: number,
	PHASE1_END_FRAME: number,
	PHASE2_END_FRAME: number,
	PHASE2_DISTANCE: number,
	PHASE3_END_FRAME: number,
	PHASE3_DISTANCE: number,
	COOLDOWN: number,
	FINISH_COOLDOWN: number,
	FADE_TIME: number,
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

export type KnockdownSettingsConfig = {
	DOWN_STAY_FRAMES: number,
	DOWN_HOLD_ANIM_FRAME: number,
	GETUP_ANIM_START_FRAME: number,
	GETUP_DURATION_FRAMES: number,
	UKEMI_PRE_LAND_WINDOW: number,
	UKEMI_POST_LAND_WINDOW: number,
	UKEMI_SERVER_LATENCY_MARGIN: number,
}

export type RangedCombatConfig = {
	ALLOW_DOWN_HIT: boolean,
	MAX_AMMO: number,
	FIRE_INTERVAL: number,
	AMMO_REGEN_DELAY: number,
	AMMO_REGEN_INTERVAL: number,
	MIN_DAMAGE: number,
	MAX_DAMAGE: number,
	HIT_STAMINA_GAIN: number,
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
		-- 剣を振ったときの風切り音（先頭から自然に再生し、再生開始から約 8F でピーク到達）
		SwordSwing = {
			SOUND_ID = "rbxassetid://125914564702009",
			VOLUME = 0.50,
			PLAYBACK_SPEED = 1.25,
			PITCH_VARIATION = 0.06,
			START_TIME = 0,
		},
		-- 剣で切りつけてヒットしたときの音（アタック頭を削らないよう先頭から再生）
		SwordHit = {
			SOUND_ID = "rbxassetid://138293953015099",
			VOLUME = 0.85,
			PLAYBACK_SPEED = 1.0,
			PITCH_VARIATION = 0.05,
			START_TIME = 0,
		},
		-- カウンターヒット時の痛烈な重打撃音（先頭 0.04秒の無音をカットして即発音）
		CounterHit = {
			SOUND_ID = "rbxassetid://132574266219131",
			VOLUME = 1.05,
			PLAYBACK_SPEED = 0.92,
			PITCH_VARIATION = 0.04,
			START_TIME = 0.04,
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
	-- 全キャラクター共通の最大HP・敵撃破時HP回復・スキルゲージ色（SkillBar＆敵Torso色共有）
	-- ========================================
	DEFAULT_MAX_HEALTH = 200,
	ENEMY_KILL_HEAL_AMOUNT = 40, -- 戦闘 NPC「敵」を倒した際にプレイヤーが回復する HP 量
	SKILL_GAUGE_COLORS = {
		Tackle = Color3.fromRGB(255, 196, 95), -- タックルゲージ色
		SlashSkill = Color3.fromRGB(115, 230, 255), -- スラッシュゲージ色
		BodySlam = Color3.fromRGB(255, 130, 95), -- ボディスラムゲージ色
		Blow = Color3.fromRGB(110, 235, 145), -- ブロウゲージ色
		Smite = Color3.fromRGB(255, 240, 120), -- スマイトゲージ色
		Ichimonji = Color3.fromRGB(235, 242, 255), -- 一文字斬りゲージ色（白銀）
		Stab = Color3.fromRGB(255, 110, 175), -- スタブゲージ色（ローズピンク）
	} :: { [string]: Color3 },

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
		ATTACKER_RECOIL_REACTION = "Large" :: HitReactionKey, -- 弾かれた側のモーション（硬直48F/JG58Fまで途切れず動くようLargeを使用）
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
	-- のけぞり中（Nokezori）のくらい判定拡張設定（HumanoidRootPartは動かさず、のけぞり中の対象にのみ適用）
	-- ========================================
	NOKEZORI_HURTBOX_BONUS = {
		ENABLED = true,
		EXTRA_SIZE = Vector3.new(4.0, 2.5, 10.0), -- のけぞり中のみ加算する判定サイズ（左右, 上下, 前後）[studs]
	},

	-- ========================================
	-- 入力・先行入力・WASDダッシュ・構え移行隙設定 [時間単位: F]
	-- ========================================
	INPUT_SETTINGS = {
		PRE_INPUT_WINDOW_FRAMES = 10, -- 硬直終了 0F に対して -10F まで先行入力受付
		WASD_DOUBLE_TAP_WINDOW_FRAMES = 10, -- 同一WASDキーを離してから10F以内に押すとダッシュ
		STANCE_SWITCH_LOCK_FRAMES = 12, -- 構え移行の隙 [F]（12F = 0.20秒・移動/ガード/再切替/スキル/ダッシュキャンセル可・攻撃/ジャンプ不可）
	},

	-- ========================================
	-- ダウン維持・着地受け身・起き上がり先行入力設定（60F = 1秒・すべて整数フレーム）[時間単位: F]
	-- ========================================
	KNOCKDOWN_SETTINGS = {
		DOWN_STAY_FRAMES = 30, -- 着地後に地上ダウン状態を維持する時間 [F]
		DOWN_HOLD_ANIM_FRAME = 41, -- HitReact_Blowback / BlowbackProne で倒れ姿勢を一時停止する位置 [F]（Prone_Settle / 着地定着フレーム）
		GETUP_ANIM_START_FRAME = 53, -- 起き上がり再開位置 [F]（PushUp_Start）
		GETUP_DURATION_FRAMES = 34, -- 起き上がり開始〜行動可能（無敵終了）までの時間 [F]（既存 87F - 53F = 34F）
		UKEMI_PRE_LAND_WINDOW = 6, -- 着地瞬間ダッシュ受け身：着地前の先行受付ウィンドウ [F]
		UKEMI_POST_LAND_WINDOW = 4, -- 着地瞬間ダッシュ受け身：着地直後の猶予受付ウィンドウ [F]
		UKEMI_SERVER_LATENCY_MARGIN = 4, -- サーバー側の受け身・起き上がり予約受信の通信遅延許容幅 [F]
	} :: KnockdownSettingsConfig,

	-- ========================================
	-- 吹っ飛び・浮かし・叩きつけ・ガードのデフォルト値テーブル（技側 ATTACK_HITBOXES[hitKey].HIT / GUARD で上書き可能）
	-- ========================================
	BLOWBACK_DEFAULTS = {
		DISTANCE = 12.0, -- 吹っ飛びのデフォルト水平距離 [studs]
		HEIGHT = 2.0, -- 吹っ飛びのデフォルト放物線頂点高さ [studs]（今回から通常吹っ飛びも 2 studs 浮く）
		DURATION = 24, -- 放物線滞空フレーム [F]
		DIRECTION_MODE = "FromOrigin" :: PushDirectionMode,
		ANGLE_DEG = 0,
		GETUP_INVINCIBLE_START = 53, -- 起き上がりモーション（PushUp_Start）開始フレーム [F]（これ以前 0F〜53F は追撃可能）
	},

	SLAM_DEFAULTS = {
		DISTANCE = 0, -- 叩きつけのデフォルト水平跳ね返り距離 [studs]（0 = その場ダウン）
		HEIGHT = 0, -- 叩きつけのデフォルト跳ね返り高さ [studs]（>0 なら地面に叩きつけ後にバウンドして浮く）
		DURATION = 18, -- 跳ね返りバウンド時の滞空フレーム [F]
		DIRECTION_MODE = "FromOrigin" :: PushDirectionMode,
		ANGLE_DEG = 0,
		DOWN_SPEED = 75, -- 空中被弾時に地面へ叩きつける落下速度 [studs/sec]
		MAX_FALL_FRAMES = 18, -- 空中叩きつけ落下の最大待機フレーム [F]
	},

	GUARD_DEFAULTS = {
		DEFENDER_STUN = 25, -- ガードした側のデフォルト硬直 [F]（JG 時はこれに JUST_GUARD_DEFENDER_EXTRA_STUN を加算）
		ATTACKER_RECOIL_STUN = 48, -- ガードされた攻撃側のデフォルト弾かれ硬直 [F]（JG 時はこれにヒットストップ＋追加硬直を加算）
		NO_RECOIL = false,
		GUARD_BACK = {
			DISTANCE = 0.83, -- ガード側のデフォルト後退距離 [studs]（10 studs/sec × 5F 相当）
			HEIGHT = 0,
			DURATION = 5, -- ガードバック時間 [F]
			DIRECTION_MODE = "FromOrigin" :: PushDirectionMode,
			ANGLE_DEG = 0,
		},
		ATTACKER_PUSHBACK = {
			DISTANCE = 0.80, -- 弾かれた攻撃側のデフォルト反動距離 [studs]（8 studs/sec × 6F 相当）
			HEIGHT = 0,
			DURATION = 6, -- 反動継続時間 [F]
			DIRECTION_MODE = "FromOrigin" :: PushDirectionMode,
			ANGLE_DEG = 0,
		},
	},

	-- ========================================
	-- ダメージ・当たり判定・ヒット/ガード/吹っ飛び設定テーブル（技ごとにここで一元調整できます）
	-- ========================================
	SHOW_HITBOX_DEBUG = false, -- true にすると攻撃の当たり判定ボックスを赤い半透明で可視化します

	ATTACK_HITBOXES = {
		-- 1撃目（右上→左下振り下ろし）
		Slash1 = {
			DAMAGE = 10,
			STAMINA_GAIN = 5,
			REACTION = "Small",
			HITBOX_SIZE = Vector3.new(4.8, 4.5, 5.2),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 10,
			ACTIVE_END = 18,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Small",
				STUN = 24,
				COUNTER_STUN = 35,
				KNOCKBACK = { DISTANCE = 3.3, HEIGHT = 0, DURATION = 10, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 2撃目（左→右水平斬り・発生12F・1撃目COMBO_CANCEL_TIME 19Fと合わせトータル発生31F）
		Slash2 = {
			DAMAGE = 20,
			STAMINA_GAIN = 10,
			REACTION = "Medium",
			HITBOX_SIZE = Vector3.new(5.6, 4.0, 5.2),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 12,
			ACTIVE_END = 20,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Medium",
				STUN = 27,
				COUNTER_STUN = 41,
				KNOCKBACK = { DISTANCE = 3.7, HEIGHT = 0, DURATION = 11, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 3撃目（回転水平斬り）
		Slash3 = {
			DAMAGE = 50,
			STAMINA_GAIN = 25,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(5.8, 5.0, 5.8),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.5),
			ACTIVE_START = 20,
			ACTIVE_END = 27,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Large",
				STUN = 35,
				COUNTER_STUN = 49,
				KNOCKBACK = { DISTANCE = 4.4, HEIGHT = 0, DURATION = 12, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 前蹴り（右クリック押下中 + 左クリック）
		Kick = {
			DAMAGE = 10,
			STAMINA_GAIN = 5,
			REACTION = "FaceCrumple",
			HITBOX_SIZE = Vector3.new(3.8, 4.2, 5.2), -- 奥行 5.2 studs（手前 0.5 〜 先端 5.7 studs）
			HITBOX_OFFSET = CFrame.new(0, -0.2, -3.1),
			ACTIVE_START = 25,
			ACTIVE_END = 37,
			GUARD_BREAK = true,
			HIT = {
				REACTION = "FaceCrumple",
				STUN = 90,
				COUNTER_STUN = 90,
				KNOCKBACK = { DISTANCE = 0.7, HEIGHT = 0, DURATION = 7, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
		},
		-- コンボ2発目派生：回転蹴り
		MmaKick = {
			DAMAGE = 10,
			STAMINA_GAIN = 5,
			REACTION = "FaceCrumple",
			HITBOX_SIZE = Vector3.new(5.2, 4.6, 5.6),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 17,
			ACTIVE_END = 43,
			GUARD_BREAK = true,
			HIT = {
				REACTION = "FaceCrumple",
				STUN = 90,
				COUNTER_STUN = 90,
				KNOCKBACK = { DISTANCE = 0.7, HEIGHT = 0, DURATION = 7, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
		},
		-- コンボ3発目派生：飛び回し蹴り
		SpinKick = {
			DAMAGE = 10,
			STAMINA_GAIN = 5,
			REACTION = "FaceCrumple",
			HITBOX_SIZE = Vector3.new(5.6, 5.0, 5.8),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.4),
			ACTIVE_START = 78,
			ACTIVE_END = 108,
			GUARD_BREAK = true,
			HIT = {
				REACTION = "FaceCrumple",
				STUN = 90,
				COUNTER_STUN = 90,
				KNOCKBACK = { DISTANCE = 0.7, HEIGHT = 0, DURATION = 7, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
		},
		-- ブレイクショット（回転袈裟斬り・12スタッド・高さ2スタッド放物線吹っ飛び）
		BreakShot = {
			DAMAGE = 100,
			STAMINA_GAIN = 20,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(6.4, 5.2, 6.4),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.5),
			ACTIVE_START = 35,
			ACTIVE_END = 44,
			GUARD_BREAK = true,
			UNBLOCKABLE = true,
			PIERCE_INVINCIBILITY = true,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 12.0, HEIGHT = 2.0, DURATION = 24, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- 前方ダッシュ攻撃：突き
		DashThrust = {
			DAMAGE = 20,
			STAMINA_GAIN = 10,
			REACTION = "Medium",
			HITBOX_SIZE = Vector3.new(4.2, 4.2, 7.8),
			HITBOX_OFFSET = CFrame.new(0, 0, -4.4),
			ACTIVE_START = 10,
			ACTIVE_END = 20,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Medium",
				STUN = 31,
				COUNTER_STUN = 41,
				KNOCKBACK = { DISTANCE = 3.7, HEIGHT = 0, DURATION = 11, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			COUNTER_HIT = {
				REACTION = "Nokezori",
				STUN = 120,
				COUNTER_STUN = 120,
				KNOCKBACK = { DISTANCE = 25.0, HEIGHT = 0, DURATION = 88, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 左右ダッシュ攻撃：回転足払い（ダウン特性あり）
		DashSweep = {
			DAMAGE = 25,
			STAMINA_GAIN = 13,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(6.2, 4.4, 5.8),
			HITBOX_OFFSET = CFrame.new(0, -0.3, -3.4),
			ACTIVE_START = 21,
			ACTIVE_END = 32,
			GUARD_BREAK = false,
			ALLOW_DOWN_HIT = true,
			HIT = {
				REACTION = "Large",
				STUN = 35,
				COUNTER_STUN = 49,
				KNOCKBACK = { DISTANCE = 4.4, HEIGHT = 0, DURATION = 12, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 後方ダッシュ攻撃：回転斬り上げ（判定発生 22F までスーパーアーマー被ダメ -20%・カウンターヒット時は仰向け頭こちら側で高さ10・距離7スタッド浮かし）
		DashUppercut = {
			DAMAGE = 30,
			STAMINA_GAIN = 15,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(5.4, 5.6, 5.6),
			HITBOX_OFFSET = CFrame.new(0, 0.4, -3.4),
			ACTIVE_START = 22,
			ACTIVE_END = 33,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Large",
				STUN = 35,
				COUNTER_STUN = 49,
				KNOCKBACK = { DISTANCE = 4.4, HEIGHT = 0, DURATION = 12, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			COUNTER_HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				HEAD_TOWARD_ATTACKER = true, -- 仰向け（頭がこちら側／攻撃者側・足が奥側）で浮き着地ダウン
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 7.0, HEIGHT = 10.0, DURATION = 59, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 背面ヒット自動追撃：回転斬り上げ（吹っ飛び属性・高さ2スタッド放物線）
		BackFollowup = {
			DAMAGE = 30,
			STAMINA_GAIN = 15,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(6.0, 5.6, 6.2),
			HITBOX_OFFSET = CFrame.new(0, 0.4, -3.5),
			ACTIVE_START = 22,
			ACTIVE_END = 34,
			GUARD_BREAK = true,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 12.0, HEIGHT = 2.0, DURATION = 24, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- ジャンプ斬り（ダウン特性あり）
		JumpSlash = {
			DAMAGE = 30,
			STAMINA_GAIN = 15,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(5.6, 6.2, 5.8),
			HITBOX_OFFSET = CFrame.new(0, -0.6, -3.2),
			ACTIVE_START = 42,
			ACTIVE_END = 48,
			GUARD_BREAK = false,
			ALLOW_DOWN_HIT = true,
			HIT = {
				REACTION = "Large",
				STUN = 35,
				COUNTER_STUN = 49,
				KNOCKBACK = { DISTANCE = 4.4, HEIGHT = 0, DURATION = 12, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- パリィ（ガード不能・ひるみ付与）
		Parry = {
			DAMAGE = 10,
			STAMINA_GAIN = 5,
			REACTION = "FaceCrumple",
			HITBOX_SIZE = Vector3.new(5.4, 4.6, 5.6),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.2),
			ACTIVE_START = 16,
			ACTIVE_END = 36,
			GUARD_BREAK = true,
			UNBLOCKABLE = true,
			HIT = {
				REACTION = "FaceCrumple",
				STUN = 90,
				COUNTER_STUN = 90,
				KNOCKBACK = { DISTANCE = 0.7, HEIGHT = 0, DURATION = 7, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
		},
		-- 格闘スキル：スラッシュ（Eキー・通常14F／キャンセル時20F予備動作→24スタッド高速突進斬り・40ダメージ＋ひるみ）
		SlashSkill = {
			DAMAGE = 40,
			STAMINA_GAIN = 13,
			REACTION = "FaceCrumple",
			HITBOX_SIZE = Vector3.new(5.8, 4.8, 6.4),
			HITBOX_OFFSET = CFrame.new(0, 0.1, -3.5),
			ACTIVE_START = 14,
			ACTIVE_END = 28,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "FaceCrumple",
				STUN = 90,
				COUNTER_STUN = 90,
				KNOCKBACK = { DISTANCE = 0.7, HEIGHT = 0, DURATION = 7, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 30, -- 防御側 25F に対し -5F 不利（最速 Slash1 7F にガード間に合う）
				ATTACKER_PUSHBACK = { DISTANCE = 0.58, HEIGHT = 0, DURATION = 5, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- 格闘スキル：タックル（Rキー・走り部分のみダウン特性あり・左右60°/300°へ36スタッド・高さ2スタッド放物線吹っ飛び／ガード時左右60°/300°へ8スタッドガードバック）
		Tackle = {
			DAMAGE = 20,
			STAMINA_GAIN = 7,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(4.8, 4.6, 4.6),
			HITBOX_OFFSET = CFrame.new(0, 0, -2.6),
			ACTIVE_START = 4,
			ACTIVE_END = 118,
			GUARD_BREAK = false,
			ALLOW_DOWN_HIT = true,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 36.0, HEIGHT = 2.0, DURATION = 24, DIRECTION_MODE = "LateralAngle", ANGLE_DEG = 60 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
				NO_RECOIL = true, -- 通常ガードされても押し出しつつタックル継続（JG のみ弾かれ）
				GUARD_BACK = { DISTANCE = 8.0, HEIGHT = 0, DURATION = 10, DIRECTION_MODE = "LateralAngle", ANGLE_DEG = 60 },
			},
		},
		-- タックル派生：ドロップキック（50ダメージ・12スタッド高さ2スタッド吹っ飛び／ガード時5スタッドガードバック・ダウン特性なし）
		DropKick = {
			DAMAGE = 50,
			STAMINA_GAIN = 17,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(5.0, 4.6, 5.8),
			HITBOX_OFFSET = CFrame.new(0, 0.1, -3.2),
			ACTIVE_START = 10,
			ACTIVE_END = 24,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 12.0, HEIGHT = 2.0, DURATION = 24, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
				NO_RECOIL = true,
				GUARD_BACK = { DISTANCE = 5.0, HEIGHT = 0, DURATION = 8, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- 格闘スキル：ブロウ（16F発生・0F〜32Fスーパーアーマー被ダメ40%・50ダメージ・通常方向36スタッド大吹っ飛び／ガード時8スタッド長ガードバック）
		Blow = {
			DAMAGE = 50,
			STAMINA_GAIN = 17,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(5.8, 4.8, 6.0),
			HITBOX_OFFSET = CFrame.new(0, 0, -3.3),
			ACTIVE_START = 16,
			ACTIVE_END = 32,
			GUARD_BREAK = false,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 36.0, HEIGHT = 2.0, DURATION = 24, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 30,
				NO_RECOIL = false,
				GUARD_BACK = { DISTANCE = 8.0, HEIGHT = 0, DURATION = 10, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- 格闘スキル：スマイト（22F離陸→50F最高点→62F着地衝撃波・22F〜62Fスーパーアーマー被ダメ50%・半径12スタッド円形60ダメージ＋その場高さ8スタッド浮き・ダウン特性あり／ガード時8スタッド長ガードバック）
		Smite = {
			DAMAGE = 60,
			STAMINA_GAIN = 20,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(24.0, 12.0, 24.0), -- 半径は SMITE_SKILL.IMPACT_RADIUS (12.0) で制御
			HITBOX_OFFSET = CFrame.new(0, 0, 0),
			ACTIVE_START = 62,
			ACTIVE_END = 68,
			GUARD_BREAK = false,
			UNBLOCKABLE = false,
			ALLOW_DOWN_HIT = true,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				HEAD_TOWARD_ATTACKER = true, -- 浮き姿勢（仰向け・頭がこちら側／攻撃者側で真上浮き→着地ダウン）
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 0, HEIGHT = 8.0, DURATION = 36, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 30,
				NO_RECOIL = false,
				GUARD_BACK = { DISTANCE = 8.0, HEIGHT = 0, DURATION = 10, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- 格闘スキル：一文字斬り（25F発生・15F〜26Fで4スタッド前進・15F〜36F剣に炎エフェクト・50ダメージ・火属性90〜105・大やられ35F／ガード時6スタッド長ガードバック・スーパーアーマーなし）
		Ichimonji = {
			DAMAGE = 50,
			STAMINA_GAIN = 17,
			ELEMENT_DAMAGE = { ELEMENT = "Fire", MIN = 90, MAX = 105 },
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(6.2, 4.8, 6.4),
			HITBOX_OFFSET = CFrame.new(0, 0.1, -3.5),
			ACTIVE_START = 25,
			ACTIVE_END = 33,
			GUARD_BREAK = false,
			UNBLOCKABLE = false,
			HIT = {
				REACTION = "Large",
				STUN = 35,
				COUNTER_STUN = 49,
				KNOCKBACK = { DISTANCE = 5.0, HEIGHT = 0, DURATION = 12, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 30,
				NO_RECOIL = false,
				GUARD_BACK = { DISTANCE = 6.0, HEIGHT = 0, DURATION = 9, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- 格闘スキル：スタブ（0〜6F その場→6〜10F で4スタッド前進→10〜12F でさらに16スタッド前進・ヒット時のけぞり＋20Fで10スタッド後退・ガード可能）
		Stab = {
			DAMAGE = 35,
			STAMINA_GAIN = 13,
			REACTION = "Nokezori",
			HITBOX_SIZE = Vector3.new(5.6, 5.0, 8.0),
			HITBOX_OFFSET = CFrame.new(0, 0.2, -3.8),
			ACTIVE_START = 12,
			ACTIVE_END = 18,
			GUARD_BREAK = false,
			UNBLOCKABLE = false,
			HIT = {
				REACTION = "Nokezori",
				STUN = 120,
				COUNTER_STUN = 120,
				KNOCKBACK = { DISTANCE = 25.0, HEIGHT = 0, DURATION = 88, DIRECTION_MODE = "AttackerForward", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 30,
				NO_RECOIL = false,
			},
		},
		-- 格闘投げ技スキル：ボディスラム（掴み判定）
		BodySlamGrab = {
			DAMAGE = 0,
			STAMINA_GAIN = 0,
			REACTION = "Small",
			HITBOX_SIZE = Vector3.new(3.4, 4.2, 4.6), -- 奥行 4.6 studs（手前 0.4 〜 先端 5.0 studs・前蹴りより短め）
			HITBOX_OFFSET = CFrame.new(0, -0.1, -2.7),
			ACTIVE_START = 10,
			ACTIVE_END = 18,
			GUARD_BREAK = true,
			UNBLOCKABLE = true,
			PIERCE_INVINCIBILITY = true,
			HIT = {
				REACTION = "Small",
				STUN = 0,
				COUNTER_STUN = 0,
				KNOCKBACK = { DISTANCE = 0, HEIGHT = 0, DURATION = 0, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- ボディスラム叩きつけ（仰向け叩きつけ・距離0／高さ0＝その場ダウン・起き上がり 46F〜74F のみ無敵）
		BodySlamImpact = {
			DAMAGE = 60,
			STAMINA_GAIN = 20,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(3.4, 4.2, 3.2),
			HITBOX_OFFSET = CFrame.new(0, -0.1, -2.0),
			ACTIVE_START = 38,
			ACTIVE_END = 38,
			GUARD_BREAK = true,
			UNBLOCKABLE = true,
			PIERCE_INVINCIBILITY = true,
			HIT = {
				REACTION = "Blowback",
				STUN = 74,
				COUNTER_STUN = 74,
				SLAM = "Supine", -- 仰向け叩きつけ（DISTANCE/HEIGHT > 0 なら地面叩きつけ後に跳ね返りとして浮く）
				GETUP_INVINCIBLE_START = 46, -- 叩きつけ 38F から 46F 後（84F）〜74F 後（112F）の起き上がり中のみ無敵
				KNOCKBACK = { DISTANCE = 0, HEIGHT = 0, DURATION = 0, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
		},
		-- ボディスラム叩きつけ時の周囲巻き添え攻撃（外側へ 12 スタッド・高さ 2 スタッド放物線吹っ飛び）
		BodySlamShockwave = {
			DAMAGE = 30,
			STAMINA_GAIN = 10,
			REACTION = "Blowback",
			HITBOX_SIZE = Vector3.new(10.0, 5.5, 10.0), -- 半径は BODY_SLAM_SKILL.SHOCKWAVE_RADIUS で制御
			HITBOX_OFFSET = CFrame.new(0, 0, 0),
			ACTIVE_START = 38,
			ACTIVE_END = 38,
			GUARD_BREAK = false,
			UNBLOCKABLE = false,
			PIERCE_INVINCIBILITY = false,
			HIT = {
				REACTION = "Blowback",
				STUN = 87,
				COUNTER_STUN = 87,
				BLOWBACK = true,
				GETUP_INVINCIBLE_START = 53,
				KNOCKBACK = { DISTANCE = 12.0, HEIGHT = 2.0, DURATION = 24, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 48,
			},
		},
		-- 射撃モード専用ダッシュ攻撃：ショットガン風（幅9.5×高さ6.5×距離12studs）・即時発射・35ダメージ・ガード可能
		RangedDashShot = {
			DAMAGE = 35,
			STAMINA_GAIN = 10,
			REACTION = "Large",
			HITBOX_SIZE = Vector3.new(9.5, 6.5, 12.0),
			HITBOX_OFFSET = CFrame.new(0, 0, -6.0),
			ACTIVE_START = 0,
			ACTIVE_END = 0,
			GUARD_BREAK = false,
			UNBLOCKABLE = false,
			PIERCE_INVINCIBILITY = false,
			HIT = {
				REACTION = "Large",
				STUN = 30,
				COUNTER_STUN = 42,
				KNOCKBACK = { DISTANCE = 6.0, HEIGHT = 0, DURATION = 14, DIRECTION_MODE = "FromOrigin", ANGLE_DEG = 0 },
			},
			GUARD = {
				DEFENDER_STUN = 25,
				ATTACKER_RECOIL_STUN = 0,
				NO_RECOIL = true,
			},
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
	-- ※ 1発目(Small) STUN 24F > 1→2間隔 21F（1撃目10Fヒット→34F解除に対し2撃目トータル31Fが連続ヒット）
	-- ※ 2発目(Medium) 通常 STUN 27F（12F発生＋27F＝39F基準に揃え、最速3発目42Fに対してガード開始3Fでジャストガード成立）
	-- ※ 2発目(Medium) カウンター STUN 41F（12F＋41F＝53F > 最速3発目42Fで連続ヒット）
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
		-- のけぞり：スタブ等ヒット時の専用やられモーション（顔を押さえて後ろへよろける・88Fで25スタッド＋100Fまで追加2スタッド後退）
		Nokezori = {
			NAME = "のけぞり",
			ANIMATION_ID = "rbxassetid://118221738961241",
			DURATION = 120, -- 全モーション長さ [F]（2.0秒）
			STUN_DURATION = 120, -- のけぞり硬直時間 [F]
			COUNTER_STUN_DURATION = 120,
			KNOCKBACK_SPEED = 17.045, -- 1段目: 88F で 25 スタッド後退 [studs/sec]（2段目は 88〜100F の 12F で 2 スタッド = 10 studs/sec）
			KNOCKBACK_DURATION = 88, -- 1段目の後退時間 [F]
		},
		-- ふっとび（仰向け）：吹っ飛び属性攻撃を正面から被弾したときの専用やられモーション（デフォルト12スタッド・高さ2スタッド放物線）
		Blowback = {
			NAME = "HitReact_Blowback",
			ANIMATION_ID = "rbxassetid://75380648565057",
			DURATION = 93, -- 全モーション長さ [F]（仰向け吹き飛び→着地→起き上がり）
			STUN_DURATION = 87, -- ふっとび硬直時間 [F]
			COUNTER_STUN_DURATION = 87,
			KNOCKBACK_SPEED = 30, -- 旧互換（30 studs/sec × 24F = 12.0 スタッド）
			KNOCKBACK_DURATION = 24, -- 滞空押し戻し時間 [F]
			GETUP_INVINCIBLE_START = 53, -- 起き上がり開始フレーム [F]（53F〜87F のみ無敵）
		},
		-- ふっとび（うつ伏せ）：吹っ飛び属性攻撃を背面から被弾したときの専用やられモーション（デフォルト12スタッド・高さ2スタッド放物線）
		BlowbackProne = {
			NAME = "HitReact_BlowbackProne",
			ANIMATION_ID = "rbxassetid://73660772197365",
			DURATION = 93, -- 全モーション長さ [F]（うつ伏せ吹き飛び→腹着地→手をついて起き上がり）
			STUN_DURATION = 87, -- ふっとび硬直時間 [F]
			COUNTER_STUN_DURATION = 87,
			KNOCKBACK_SPEED = 30, -- 旧互換（30 studs/sec × 24F = 12.0 スタッド）
			KNOCKBACK_DURATION = 24, -- 滞空押し出し時間 [F]
			GETUP_INVINCIBLE_START = 53, -- 起き上がり開始フレーム [F]（53F〜87F のみ無敵）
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
		MAX_RESET_DISTANCE = 50.0, -- プレイヤーからこれ以上離れたら様子見（リセット）へ移行し、50スタッド未満で再行動する [studs]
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
		MID_NO_GUARD_CHANCE = 0.80, -- 10〜5スタッドのランダム移動で盾を構えずに歩く割合（80% ノーガード）
		FAR_NO_GUARD_CHANCE = 0.75, -- 15〜10スタッド帯で盾を構えずに移動する割合（75% ノーガード）
		CLOSE_NO_GUARD_CHANCE = 0.70, -- 5〜0スタッドの近距離帯で盾を構えずに立ち回る割合（70% ノーガード）
		CLOSE_MIN_SPACING = 2.6, -- 近距離で密着しすぎた際に少し引いて間合いを取り直す下限距離 [studs]
		POST_ATTACK_DISENGAGE_CHANCE = 0.0, -- 連撃・スキル終了時に後退離脱を行う確率（0%: 遠のき防止）
		POST_ATTACK_RETREAT_MIN = 2.5, -- 攻撃終了後の後退離脱最小距離 [studs]
		POST_ATTACK_RETREAT_MAX = 4.0, -- 攻撃終了後の後退離脱最大距離 [studs]
		SIDE_SPRINT_CHANCE = 0.18, -- フットワーク切替時にノーガード横走りを選ぶ確率（18%）
		SIDE_SPRINT_MIN_RANGE = 4.5, -- 横走り（ストレイフスプリント）を開始する最小距離 [studs]
		SIDE_SPRINT_MAX_RANGE = 17.0, -- 横走り（ストレイフスプリント）を開始する最大距離 [studs]
		SIDE_SPRINT_DURATION_MIN = 30, -- 横走りの最小継続時間 [F]
		SIDE_SPRINT_DURATION_MAX = 52, -- 横走りの最大継続時間 [F]
		SIDE_SPRINT_COOLDOWN = 110, -- 横走り終了後の再使用クールダウン [F]
		SIDE_SPRINT_MIN_STAMINA = 25, -- 横走りを開始・維持するための最小残スタミナ
		DASH_JUMP_SLASH_MIN_RANGE = 10.0, -- 前方ドッジ→ダッシュジャンプ斬りを仕掛ける最小距離 [studs]
		DASH_JUMP_SLASH_MAX_RANGE = 20.0, -- 前方ドッジ→ダッシュジャンプ斬りを仕掛ける最大距離 [studs]
		DASH_JUMP_SLASH_CHANCE = 0.45, -- 対象距離で前方ドッジ→ダッシュジャンプ斬りを選ぶ確率（45%）
		SPRINT_JUMP_SLASH_MIN_RANGE = 9.0, -- 横走り／スプリント中にダッシュジャンプ斬りへ派生する最小距離 [studs]
		SPRINT_JUMP_SLASH_MAX_RANGE = 17.5, -- 横走り／スプリント中にダッシュジャンプ斬りへ派生する最大距離 [studs]
		SPRINT_JUMP_SLASH_CHANCE = 0.50, -- 横走り／スプリント中に距離が合った際ダッシュジャンプ斬りへ派生する確率（50%）
		DASH_JUMP_SLASH_CHECK_INTERVAL = 36, -- ダッシュジャンプ斬りの専用判定間隔 [F]
		MID_SUDDEN_COMBO_INTERVAL_MIN = 96, -- 10〜5スタッドで突然2連撃を仕掛ける最小間隔 [F]
		MID_SUDDEN_COMBO_INTERVAL_MAX = 180, -- 10〜5スタッドで突然2連撃を仕掛ける最大間隔 [F]
		MID_SUDDEN_COMBO_CHANCE = 0.55, -- 間隔到来時に突然2連撃を仕掛ける確率
		MID_COMBO_THIRD_HIT_CHANCE = 0.45, -- 突然2連撃後：ヒットしていたら3撃目まで出す確率（45%）
		MID_COMBO_KICK_CHANCE = 0.55, -- 突然2連撃後：前蹴りを出す確率（55%）
		MID_COMBO_RETREAT_CHANCE = 0.0, -- 突然2連撃後：後ろに下がる確率（0%: 遠のき防止）
		MID_RETREAT_DISTANCE = 3.0, -- 後ろに下がる距離 [studs]
		MID_RETREAT_SPEED = 14.0, -- 後ろに下がるスピード [studs/sec]
		-- 敵 NPC 拡張アクション（回転蹴り／飛び回し蹴り／ブレイクショット／ドッジ／ダッシュ攻撃／ダッシュキャンセル／スプリント）
		MMA_KICK_BRANCH_CHANCE = 0.28, -- 1撃目後に回転蹴り（1.5x）へ派生する基本確率（プレイヤーがガード中なら引き上げ）
		MMA_KICK_BRANCH_GUARD_CHANCE = 0.50, -- プレイヤーがガード中に1撃目から回転蹴りへ派生する確率
		SPIN_KICK_BRANCH_CHANCE = 0.30, -- 2撃目後に飛び回し蹴り（2.5x）へ派生する基本確率
		SPIN_KICK_BRANCH_GUARD_CHANCE = 0.50, -- プレイヤーがガード中に2撃目から飛び回し蹴りへ派生する確率
		BREAK_SHOT_FOLLOWUP_CHANCE = 0.50, -- 蹴りでプレイヤーをハートブレイクにした際、ブレイクショットを狙う確率（残り50%は3連撃）
		SLASH_SKILL_BREAK_SHOT_CHANCE = 0.80, -- スラッシュヒットでプレイヤーをハートブレイクにした際、ブレイクショットを決める確率（80%）
		BURN_CHASE_MELEE_RANGE = 6.5, -- 炎で燃焼中のプレイヤーへ近接攻撃で即追撃する距離 [studs]
		BURN_CHASE_RANGED_MAX_RANGE = 95.0, -- 燃焼中のプレイヤーへ届かない場合に射撃（命中率30%）で追撃する最大距離 [studs]
		DODGE_REACT_SLASH_CHANCE = 0.25, -- プレイヤーの剣撃・ダッシュ攻撃を見てドッジ回避する確率
		DODGE_REACT_RANGE = 9.0, -- プレイヤーの攻撃にドッジ反応する最大距離 [studs]
		DODGE_NEUTRAL_CHANCE = 0.22, -- 中〜近距離の間合い調整・差し込みで自らドッジを使う確率
		DODGE_COOLDOWN_EXTRA = 45, -- ドッジ基本CD（39F）に加える敵AI用の追加クールダウン [F]（計 84F）
		DASH_ATTACK_AFTER_DODGE_CHANCE = 0.60, -- ドッジ中に方向別ダッシュ攻撃（突き／回転足払い／回転斬り上げ）へ派生する確率
		DASH_ATTACK_TRIGGER_DELAY_MIN = 5, -- ドッジ開始からダッシュ攻撃へ転換する最小フレーム [F]
		DASH_ATTACK_TRIGGER_DELAY_MAX = 26, -- ドッジ開始からダッシュ攻撃へ転換する最大フレーム [F]（ドッジ30F以内）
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
		TACKLE_ENGAGE_MIN_RANGE = 10.0, -- 敵 NPC がタックルを仕掛ける最小距離 [studs]
		TACKLE_ENGAGE_MAX_RANGE = 42.0, -- 敵 NPC がタックルを仕掛ける最大距離 [studs]
		TACKLE_NEUTRAL_CHANCE = 0.24, -- 中〜遠距離で敵 NPC がタックルを選ぶ確率
		TACKLE_DROPKICK_CHANCE = 0.60, -- タックル中に間合いへ入ったらドロップキックへ派生する確率
		TACKLE_DROPKICK_RANGE = 11.5, -- タックル中にドロップキックを繰り出す距離 [studs]
		BODY_SLAM_ENGAGE_RANGE = 4.8, -- 敵 NPC がボディスラム（掴みリーチ 4.6 studs）を仕掛ける間合い [studs]
		BODY_SLAM_NEUTRAL_CHANCE = 0.24, -- 近距離の通常駆け引きで敵 NPC がボディスラムを選ぶ確率
		BODY_SLAM_GUARD_BREAK_CHANCE = 0.45, -- プレイヤーが盾ガード中の近距離で敵 NPC がボディスラムを仕掛ける確率
		BLOW_ENGAGE_RANGE = 6.5, -- 敵 NPC がブロウを仕掛ける近距離間合い [studs]
		BLOW_NEUTRAL_CHANCE = 0.26, -- 近距離の駆け引きで敵 NPC がブロウを選ぶ確率
		SMITE_ENGAGE_MIN_RANGE = 6.0, -- 敵 NPC がスマイトを仕掛ける最小距離 [studs]
		SMITE_ENGAGE_MAX_RANGE = 15.0, -- 敵 NPC がスマイトを仕掛ける最大距離 [studs]
		SMITE_NEUTRAL_CHANCE = 0.25, -- 中距離の駆け引きで敵 NPC がスマイトを選ぶ確率
		ICHIMONJI_ENGAGE_RANGE = 8.5, -- 敵 NPC が一文字斬りを仕掛ける近〜中距離間合い [studs]
		ICHIMONJI_NEUTRAL_CHANCE = 0.26, -- 近〜中距離の駆け引きで敵 NPC が一文字斬りを選ぶ確率
		STAB_ENGAGE_MIN_RANGE = 6.0, -- 敵 NPC がスタブを仕掛ける最小距離 [studs]
		STAB_ENGAGE_MAX_RANGE = 22.0, -- 敵 NPC がスタブを仕掛ける最大距離 [studs]
		STAB_NEUTRAL_CHANCE = 0.25, -- 中距離の駆け引きで敵 NPC がスタブを選ぶ確率
		JUMP_SLASH_MIN_RANGE = 6.5, -- ジャンプ斬りを仕掛ける最小距離 [studs]
		JUMP_SLASH_MAX_RANGE = 14.0, -- ジャンプ斬りを仕掛ける最大距離 [studs]
		JUMP_SLASH_CHANCE = 0.22, -- 中距離でジャンプ斬りを差し込む確率
		JUMP_SLASH_COOLDOWN = 180, -- ジャンプ斬り／ダッシュジャンプ斬り後の再使用クールダウン [F]（3秒）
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
		REGEN_DELAY_AFTER_CONSUME = 2.0, -- 消費・被弾減少後に自然回復を開始するまでの待機時間 [秒]（StaminaServer / CombatNpcAI 共有）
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
	-- 3レーンマップ戦（タワー占領・回復ポーション・キング戦・残機）設定 [時間単位: F]
	-- ========================================
	THREE_LANE_MATCH = {
		TOWER_AGGRO_RANGE = 40.0, -- タワー敵がプレイヤー接近で攻撃態勢に入る距離 [studs]
		ACTIVATED_CHASE_RANGE = 240.0, -- 起動済みのタワー敵が射撃反撃などで追尾できる最大距離 [studs]
		KING_CHASE_RANGE = 900.0, -- 赤城解放後にキングがプレイヤーを追尾できる最大距離 [studs]
		KING_MAX_HEALTH = 600, -- キングの最大HP
		KING_SCALE = 1.2, -- キングのリグ拡大倍率（通常リグの1.2倍）
		MAX_PLAYER_DEATHS_ALLOWED = 2, -- 復活できる最大死亡回数（2回まで復活・3回目死亡でコンピューター勝利）
		POTION_LIFETIME_FRAMES = 3600, -- タワー占拠ポーションの自動消滅時間 [F]（3600F = 60秒）
		POTION_HEAL_AMOUNT = 50, -- ポーションの固定 HP 回復量（HP 満タン時はスタミナ全回復＋バーンアウト即時解除）
		GATE_OPEN_DURATION_FRAMES = 90, -- 赤城の木製ドア開放アニメーション時間 [F]（90F = 1.5秒）
		VICTORY_FANFARE_SOUND_ID = "rbxassetid://12222253", -- 勝利ファンファーレ音（Roblox公式Victory）
		TOWER_CAPTURE_SOUND_ID = "rbxassetid://12222058", -- タワー占領音（Roblox公式チャイム）
		POTION_HEAL_SOUND_ID = "rbxassetid://12221967", -- ポーション回復音（Roblox公式回復音）
		GATE_OPEN_SOUND_ID = "rbxassetid://12222095", -- 赤城ドア開放音
		DEFEAT_SOUND_ID = "rbxassetid://12222005", -- 敗北音
	},

	-- ========================================
	-- 射撃モード（アサルトライフル想定：フルオート・拡散・反動・残弾自動回復・実体弾・ダウン特性あり）[時間単位: F]
	-- ========================================
	RANGED_COMBAT = {
		ALLOW_DOWN_HIT = true, -- 地上ダウン維持中（30F）にも命中する（起き上がり無敵中は無効）
		MAX_AMMO = 30, -- 最大残弾数（スポーン／リスポーン時 30 発）
		FIRE_INTERVAL = 6, -- 連射間隔 [F]（6F = 毎秒 10 発 / 600 RPM）
		AMMO_REGEN_DELAY = 120, -- 射撃モード中に自動回復を開始するまでの未射撃時間 [F]（120F = 2 秒）
		AMMO_REGEN_INTERVAL = 6, -- 1 発あたりの自動回復間隔 [F]（6F × 30 = 180F = 3 秒で全回復）
		MIN_DAMAGE = 7, -- 基本ダメージ最小値
		MAX_DAMAGE = 9, -- 基本ダメージ最大値
		HIT_STAMINA_GAIN = 1, -- 射撃 1 発命中時の攻撃側スタミナ回復量（被弾側は半分・端数切り上げ = 1 減少）
		HEADSHOT_MULTIPLIER = 1.5, -- ヘッドショット時のダメージ倍率
		FALLOFF_START_DISTANCE = 50, -- 距離減衰の開始距離 [studs]
		MAX_RANGE = 80, -- 最大射程 [studs]（超過すると弾が消滅）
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
				MAX_HALF_PX = 32,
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
				MAX_HALF_PX = 19,
				SHOT_ADD_PX = 6,
				SHRINK_PX_PER_SEC = 48,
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
	-- 射撃モード中のダッシュ攻撃設定 [時間単位: F]
	-- ========================================
	RANGED_DASH_ATTACK = {
		HIT_KEY = "RangedDashShot",
		WINDUP_FRAMES = 0, -- 即時発射（横ダッシュ中の照準ズレを解消）
		RECOVERY_FRAMES = 6, -- 発射後の硬直時間 [F]（倍速化）
		RANGE = 12.0, -- 実際の攻撃判定の最大距離 [studs]
		REF_DISTANCE = 12.0,
		REF_HALF_WIDTH = 4.75,
		REF_HALF_HEIGHT = 3.25,
		MAGNET_CONE_DOT = 0.90, -- 軽い方向補正の正面コーン角度（約25度以内）
		ANIM_PLAYBACK_SPEED = 2.0, -- アニメーション再生速度（倍速）
		COOLDOWN = 6, -- 終了後の再行動マージン [F]
		MAX_TAN_HALF_ANGLE = 0.45,
		TARGET_RADIUS = 1.2,
		BLAST_DURATION = 0.06, -- 12studs を駆け抜けるエフェクト飛行時間 [秒]
	},

	-- ========================================
	-- ドッジ（シフト＋WASD 滑走ステップ回避）設定 [時間単位: F]
	-- ========================================
	DODGE_SETTINGS = {
		DISTANCE = 16.0, -- 滑るようにステップする距離 [studs]（SPEED 32.0 × 30F = 16.0 studs）
		SPEED = 32.0, -- 移動スピード [studs/sec]
		DURATION = 30, -- 基準ステップ時間 [F]（通常は DISTANCE / SPEED から自動計算 = 30F・ダッシュ攻撃受付も 30F）
		INVINCIBLE_DURATION = 30, -- 移動開始から打撃・蹴りを喰らわない無敵時間 [F]
		COOLDOWN = 54, -- 次のドッジを出せるようになるまでのクールダウン [F]（30F 終了後 24F 待ち）
		SLASH_CANCEL_GRACE_FRAMES = 10, -- 通常3連撃の攻撃判定終了後（およびガード弾かれ直後）にダッシュ／スキルキャンセルできる猶予 [F]（5F→10Fへ延長）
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
	-- ダッシュ・スプリント中のロングジャンプ（水平慣性ブースト）設定 [時間単位: F]
	-- ※ 通常ジャンプ飛距離（約 6.5 studs）基準：スプリント約 11 studs（約 1.7 倍）／ダッシュ約 13 studs（約 2.0 倍）
	-- ========================================
	JUMP_BOOST_SETTINGS = {
		ENABLED = true,
		SPRINT_HORIZONTAL_SPEED = 22.0, -- スプリント中ジャンプの水平速度 [studs/sec]（約 11 studs）
		DODGE_HORIZONTAL_SPEED = 26.0, -- ダッシュ（ドッジ）中ジャンプの水平速度 [studs/sec]（約 13 studs）
		HEIGHT_MULTIPLIER = 1.0, -- ジャンプ高さ倍率（1.0 = 通常ジャンプと同一高度・ジャンプ斬り頂点タイミング維持）
		AIR_STEER_RATE = 2.0, -- 空中での左右・斜め WASD による緩やかな方向修正レート
		AIR_BRAKE_RATE = 18.0, -- 空中で進行方向の逆側を入力したときの減速レート [studs/sec^2]
		MIN_BRAKE_SPEED = 12.8, -- 逆入力減速時の最低水平速度下限 [studs/sec]（DEFAULT_WALK_SPEED と同一）
		MIN_AIR_CHECK_FRAMES = 4, -- 跳躍直後に着地誤判定を防ぐ猶予フレーム [F]
		MAX_DURATION_FRAMES = 120, -- 高所落下時のフェイルセーフ最大持続フレーム [F]（120F = 2秒）
	} :: JumpBoostSettings,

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
		DURATION = 92, -- 元アニメ基準 [F]（1.7x再生時 約 54.1F）
		PLAYBACK_SPEED = 1.7, -- 再生速度（1.7 = 170%、変更すると硬直時間・当たり判定時間も連動します）
		EXTRA_RECOVERY = 0, -- 蹴り後の追加後隙 [F]（発生後硬直を通常蹴り相当 44F へ統一し、ひるみ→一文字斬りが連続ヒットするよう調整）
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
			ANIMATION_ID = "rbxassetid://88307614225646",
			DURATION = 44, -- [F]
			COOLDOWN = 12, -- [F]
			FADE_TIME = 4, -- [F]
			TRAIL_START_RATIO = 0.23,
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
		-- 後方ダッシュ攻撃：回転斬り上げ（後方ダッシュした実測距離＋5スタッド前進し、発動タイミングに関わらず元の位置＋前方5スタッドへ到達）
		Backward = {
			NAME = "回転斬り上げ",
			HIT_KEY = "DashUppercut",
			ANIMATION_ID = "rbxassetid://96581418252142",
			DURATION = 46, -- [F]
			COOLDOWN = 12, -- [F]
			FADE_TIME = 4, -- [F]
			TRAIL_START_RATIO = 0.44,
			TRAIL_END_RATIO = 0.74,
			LUNGE_DISTANCE = 10.0, -- 基準距離（LUNGE_SPEED との比から踏み込み時間 27F を算出）
			LUNGE_SPEED = 22.0,
			LUNGE_START_DELAY = 6, -- [F]
			LUNGE_EASING_STYLE = Enum.EasingStyle.Cubic,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
			DODGE_RETURN_BONUS_DISTANCE = 5.0, -- 後方ダッシュの実測移動距離に加算する前進距離 [studs]
			SUPER_ARMOR_DAMAGE_MULTIPLIER = 0.8, -- 攻撃判定発生（22F）までのスーパーアーマー中ダメージ倍率（-20%）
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
	-- 格闘スキル「スラッシュ（Eキー）」設定（通常 14F／キャンセル時 20F 予備動作 → 24 スタッド高速突進斬り・CT 900F）[時間単位: F]
	-- ========================================
	SLASH_SKILL = {
		NAME = "スラッシュ",
		HIT_KEY = "SlashSkill",
		ANIMATION_ID = "rbxassetid://81515148249618", -- スラッシュ（元アニメ 29F：0F〜8F 振りかぶり / 8F〜29F 斬り抜き＆残心）
		DURATION = 35, -- 通常発動時の実再生全長 [F]（0F〜14F 圧縮溜め 8/14x ＋ 14F〜35F 斬り抜き 1.0x）
		WINDUP_FRAMES = 14, -- 通常発動時の予備動作フレーム [F]（この間その場再生・前進なし・判定なし）
		WINDUP_PLAYBACK_SPEED = 8 / 14, -- 通常発動時：0F〜14F で元アニメの 0F〜8F を圧縮再生する速度倍率
		SLASH_PLAYBACK_SPEED = 1.0, -- 発生フレーム到達時に元アニメ 8F〜29F を一気に斬り抜く速度倍率
		CANCEL_DURATION = 41, -- キャンセル発動時の実再生全長 [F]（0F〜20F 溜め 0.40x ＋ 20F〜41F 斬り抜き 1.0x）
		CANCEL_WINDUP_FRAMES = 20, -- キャンセル発動時の予備動作フレーム [F]
		CANCEL_WINDUP_PLAYBACK_SPEED = 0.40, -- キャンセル発動時：0F〜20F で元アニメの 0F〜8F を溜め再生する速度倍率
		CANCEL_ACTIVE_START = 20, -- キャンセル発動時の攻撃判定発生 [F]
		CANCEL_ACTIVE_END = 34, -- キャンセル発動時の攻撃判定終了 [F]（持続 14F 維持）
		CANCEL_LUNGE_START_DELAY = 20, -- キャンセル発動時の突進開始ディレイ [F]
		CANCEL_TRAIL_START_RATIO = 20 / 41, -- キャンセル発動時の剣閃トレイル開始比率（20F）
		CANCEL_TRAIL_END_RATIO = 36 / 41, -- キャンセル発動時の剣閃トレイル終了比率（36F）
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- スキル終了直後の連打硬直マージン [F]
		FADE_TIME = 3, -- [F]
		TRAIL_START_RATIO = 14 / 35, -- 通常発動時：14F の突進開始から剣閃トレイルを表示
		TRAIL_END_RATIO = 30 / 35, -- 通常発動時：30F で剣閃トレイルを終了
		LUNGE_DISTANCE = 24.0, -- 突進距離 [studs]
		LUNGE_SPEED = 120.0, -- 突進速度 [studs/sec]（24 / 120 = 12F 間で高速突進）
		LUNGE_START_DELAY = 14, -- 通常発動時の突進開始ディレイ [F]（ACTIVE_START = 14F と同期）
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		SUPER_ARMOR_DAMAGE_MULTIPLIER = 1.0, -- 発動開始（0F）〜攻撃判定発生（通常14F／キャンセル20F）までのスーパーアーマー被ダメージ倍率（1.0 = 通常ダメージ・中断＆ノックバック無効）
		GUARD_RECOIL_STUN = 30, -- 通常ガードされたときの攻撃側硬直 [F]（防御側 25F に対し -5F 不利、最速 Slash1 発生 7F に対しガード間に合う）
		GUARD_RECOIL_PUSHBACK_SPEED = 7, -- 通常ガードされたときの軽い押し戻し速度 [studs/sec]
		GUARD_RECOIL_PUSHBACK_DURATION = 5, -- 通常ガードされたときの押し戻し時間 [F]
		SKILL_CANCEL_HIT_GRACE = 13, -- 対象剣撃ヒット後、攻撃終了時刻に加えてスキルキャンセルを受け付ける猶予 [F]（8F→13Fへ延長）
		SKILL_CANCEL_GUARD_WINDOW = 23, -- 対象剣撃が通常ガードされた後、弾かれ硬直をキャンセルしてスキル発動できる受付時間 [F]（18F→23Fへ延長）
		SKILL_CANCEL_MEDIUM_HIT_DELAY = 14, -- Medium 剣撃（DashThrust）ヒット後にキャンセル解禁するまでの待機 [F]（31F硬直に対し+3FでJG可能）
		SKILL_CANCEL_LARGE_HIT_DELAY = 18, -- Large 剣撃（Slash3/DashSweep/DashUppercut/JumpSlash）ヒット後の解禁待機 [F]（35F硬直に対し+3FでJG可能）
	} :: SlashSkillConfig,

	-- ========================================
	-- 格闘スキル「タックル（Rキー）」＆派生「ドロップキック（タックル中左クリック）」設定 [時間単位: F]
	-- ========================================
	TACKLE_SKILL = {
		NAME = "タックル",
		HIT_KEY = "Tackle",
		ANIMATION_ID = "rbxassetid://97542286163512", -- タックル走り（盾を前に掲げ前傾疾走・ループ）
		RUN_DISTANCE = 50.0, -- タックルで走る距離 [studs]
		RUN_SPEED = 25.344, -- 走るスピード（SPRINT_SPEED 21.12 の 1.2 倍） [studs/sec]
		RUN_DURATION = 118, -- 50 / 25.344 × 60F ≒ 118F（減速開始まで）
		POST_WALK_FRAMES = 60, -- 走り切り後の後隙歩き時間 [F]（WASD不可・カメラ操作で方向のみ変更可）
		POST_WALK_SPEED = 12.8, -- 後隙歩きの移動速度（DEFAULT_WALK_SPEED と同一） [studs/sec]
		MULTI_HIT_INTERVAL = 24, -- 同じ相手へ再ヒット可能になる最小間隔 [F]
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- 終了直後の連打マージン [F]
		FADE_TIME = 4, -- [F]
		PLAYBACK_SPEED = 1.38, -- 疾走ループの再生速度倍率（1.15 × 1.2）
		TURN_RESPONSIVENESS = 14, -- カメラ方向への滑らかな旋回速度
		SUPER_ARMOR_DAMAGE_MULTIPLIER = 1.0, -- タックル疾走中スーパーアーマーの被ダメージ倍率（1.0 = 通常ダメージ・中断＆ノックバック無効、後隙歩き中は対象外）
	} :: TackleSkillConfig,

	DROP_KICK = {
		NAME = "ドロップキック",
		HIT_KEY = "DropKick",
		ANIMATION_ID = "rbxassetid://119663359962940", -- ドロップキック（跳躍→空中水平両足突き出し→受け身着地→起き上がり・42F）
		DURATION = 42, -- [F]
		SUPER_ARMOR_END_FRAME = 28, -- 着地フレーム [F]（0F〜28F までスーパーアーマー、着地後の起き上がり 28F〜42F は対象外）
		SUPER_ARMOR_DAMAGE_MULTIPLIER = 1.0, -- ドロップキック着地前スーパーアーマーの被ダメージ倍率（1.0 = 通常ダメージ・中断＆ノックバック無効）
		COOLDOWN = 9, -- [F]
		FADE_TIME = 3, -- [F]
		LUNGE_DISTANCE = 14.4, -- 前方跳び込み距離（12.0 × 1.2） [studs]
		LUNGE_SPEED = 33.6, -- 前方跳び込み速度（28.0 × 1.2） [studs/sec]
		LUNGE_START_DELAY = 3, -- [F]
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: DropKickConfig,

	-- ========================================
	-- 格闘投げ技スキル「ボディスラム（Gキー）」設定（プレイヤー・敵共通）[時間単位: F]
	-- ========================================
	BODY_SLAM_SKILL = {
		NAME = "ボディスラム",
		GRAB_HIT_KEY = "BodySlamGrab",
		IMPACT_HIT_KEY = "BodySlamImpact",
		SHOCKWAVE_HIT_KEY = "BodySlamShockwave",
		GRAB_ANIMATION_ID = "rbxassetid://117531025876235", -- ボディスラム掴み（両腕広げ→前方掴み10F〜18F→投げスカり18F〜48F[30F]・計48F）
		THROW_ANIMATION_ID = "rbxassetid://72985759771165", -- ボディスラム投げ（抱え込み→持ち上げ→正面叩きつけ38F→復帰・64F）
		VICTIM_ANIMATION_ID = "rbxassetid://77257382426659", -- ボディスラム被投げ（同期持ち上げ→正面叩きつけ38F→その場ダウン→起き上がり・112F）
		GRAB_TOTAL_DURATION = 48, -- 失敗（空振り）時の全体硬直 [F]（掴み判定終了 18F ＋ 投げスカりモーション 30F）
		THROW_DURATION = 64, -- 掴み成立後の投げ側全体時間 [F]
		IMPACT_FRAME = 38, -- 掴み成立から地面叩きつけ（ダメージ＆周囲巻き添え発生）までのフレーム [F]
		VICTIM_TOTAL_DURATION = 112, -- 掴み成立から被投げ側の起き上がり完了までの全体時間 [F]
		VICTIM_DOWN_DURATION = 74, -- 叩きつけ後のその場ダウン硬直＆立ち上がり無敵時間 [F]（112F - 38F）
		GRAB_FRONT_OFFSET = 2.6, -- 位置関係維持のための正面拘束距離 [studs]
		GRAB_MIN_WALL_OFFSET = 1.6, -- 壁めり込み防止レイキャスト時の最小正面距離 [studs]
		JUMP_START_FRAME = 12, -- 掴み成立から放物線ジャンプ離陸までのフレーム [F]（12F〜38F で前方 4 / 上 3 の放物線軌道）
		JUMP_FORWARD_DISTANCE = 4.0, -- 投げジャンプの前方移動距離 [studs]
		JUMP_PEAK_HEIGHT = 3.0, -- 投げジャンプの放物線頂点高さ [studs]
		SHOCKWAVE_RADIUS = 5.0, -- 叩きつけ地点中心の周囲巻き添え攻撃半径 [studs]
		SUPER_ARMOR_DAMAGE_MULTIPLIER = 0.5, -- 投げ中スーパーアーマーの被ダメージ倍率（近接・銃撃ともに半減）
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- 終了直後の連打マージン [F]
		FADE_TIME = 4, -- [F]
		SHOCKWAVE_RING_DURATION = 22, -- 叩きつけ時の地面衝撃波エフェクト持続時間 [F]
	} :: BodySlamSkillConfig,

	-- ========================================
	-- 格闘吹き飛ばしスキル「ブロウ」設定（パリィモーション流用・発動中シールド非表示・16F発生・0F〜32Fスーパーアーマー被ダメ40%・50ダメージ）[時間単位: F]
	-- ========================================
	BLOW_SKILL = {
		NAME = "ブロウ",
		HIT_KEY = "Blow",
		ANIMATION_ID = "rbxassetid://88199350799690", -- パリィアニメーション流用（元 76F：0F〜32F を 1.0x で 16F 発生、32F〜76F を 2.0x で収めて実全長 54F）
		DURATION = 54, -- 実再生全長 [F]（0F〜32F [1.0x] ＋ 32F〜54F [2.0x]）
		ACTIVE_PLAYBACK_SPEED = 1.0, -- 0F〜32F の再生速度倍率（16F の振り出し開始と攻撃発生を一致）
		RECOVERY_START_FRAME = 32, -- 攻撃判定終了と同時に残心戻りを加速する切替フレーム [F]
		RECOVERY_PLAYBACK_SPEED = 2.0, -- 32F 以降（元アニメ 32F〜76F の 44F を 22F で再生）
		SUPER_ARMOR_END_FRAME = 32, -- スーパーアーマー終了フレーム [F]（0F〜攻撃判定終了 32F まで付与）
		SUPER_ARMOR_DAMAGE_MULTIPLIER = 0.40, -- スーパーアーマー中の被ダメージ倍率（通常ダメージの 40%）
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- 終了直後の連打マージン [F]
		FADE_TIME = 3, -- [F]
		LUNGE_DISTANCE = 4.0, -- 近距離で確実に当てる軽い踏み込み距離 [studs]
		LUNGE_SPEED = 18.0, -- 踏み込み速度 [studs/sec]
		LUNGE_START_DELAY = 4, -- 踏み込み開始ディレイ [F]
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
	} :: BlowSkillConfig,

	-- ========================================
	-- 格闘跳躍範囲スキル「スマイト」設定（22F離陸→50F頂点10.1スタッド→62F前方10スタッド着地＆半径12スタッド円形衝撃波・22F〜62Fスーパーアーマー被ダメ50%・60ダメージ）[時間単位: F]
	-- ========================================
	SMITE_SKILL = {
		NAME = "スマイト",
		HIT_KEY = "Smite",
		ANIMATION_ID = "rbxassetid://122932992372915", -- スマイト（86F：22F Leap_Ascent / 50F MidAir_HeroicPeak / 62F GroundSlam_Impact / 86F Rise_PullUp）
		DURATION = 86, -- 全体フレーム [F]
		TAKEOFF_FRAME = 22, -- 離陸開始フレーム [F]（Leap_Ascent）
		APEX_FRAME = 50, -- 最高到達点フレーム [F]（MidAir_HeroicPeak）
		IMPACT_FRAME = 62, -- 地面着地＆衝撃波発生フレーム [F]（GroundSlam_Impact）
		FORWARD_DISTANCE = 10.0, -- 前方跳躍移動距離 [studs]
		PEAK_HEIGHT = 10.08, -- 最高到達高さ [studs]（通常ジャンプ 7.2 × 1.4 = 10.08 ≒ 10.1）
		IMPACT_RADIUS = 12.0, -- 着地地点中心の円形衝撃波攻撃半径 [studs]（直径 24 スタッド）
		IMPACT_MAX_HEIGHT_DIFF = 6.0, -- 着地地点基準の高さ差許容範囲 [studs]
		SUPER_ARMOR_START_FRAME = 22, -- スーパーアーマー開始フレーム [F]（離陸と同時）
		SUPER_ARMOR_END_FRAME = 62, -- スーパーアーマー終了フレーム [F]（着地と同時・着地後隙 62F〜86F は対象外）
		SUPER_ARMOR_DAMAGE_MULTIPLIER = 0.50, -- 跳躍中スーパーアーマーの被ダメージ倍率（近接・銃撃ともに 50%）
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- 終了直後の連打マージン [F]
		FADE_TIME = 3, -- [F]
		SHOCKWAVE_RING_DURATION = 24, -- 着地時の金色衝撃波リング VFX 持続時間 [F]
	} :: SmiteSkillConfig,

	-- ========================================
	-- 属性ダメージ・状態異常設定（5属性：火 / 水 / 土 / 毒 / 風・蓄積100到達で固有効果発動＆0リセット）[時間単位: F]
	-- ========================================
	ELEMENT_STATUS = {
		ELEMENTS = { "Fire", "Water", "Earth", "Poison", "Wind" } :: { ElementType },
		THRESHOLD = 100, -- 蓄積値が 100 以上になると固有追加効果を発動し、超過分を持ち越さず 0 へリセット
		BURN = {
			NAME = "燃えパニック走り",
			ANIMATION_ID = "rbxassetid://115764162465906", -- 燃えパニック走り（ループ・48F）
			DURATION = 180, -- 燃焼持続時間 [F]（180F = 3 秒）
			TICK_INTERVAL = 20, -- 燃焼スリップダメージ間隔 [F]（20F ごとに 3 ダメージ）
			TICK_DAMAGE = 3, -- 1 ティックあたりの燃焼ダメージ
			RUN_SPEED = 21.12, -- 燃えパニック走りの走行速度（SPRINT_SPEED と同一）[studs/sec]
			TURN_RESPONSIVENESS = 14, -- カメラ方向への旋回追従速度
			PLAYBACK_SPEED = 1.15, -- 燃えパニック走りモーション再生速度倍率
			FADE_TIME = 4, -- [F]
			SUPER_ARMOR_DAMAGE_MULTIPLIER = 1.0, -- 燃焼中スーパーアーマーの被ダメージ倍率（1.0 = ダメージ軽減なし・ヒットバック＆中断無効）
		},
	} :: ElementStatusConfig,

	-- ========================================
	-- 格闘スキル「一文字斬り」設定（25F発生・15F〜26Fで4スタッド前進・15F〜36F剣炎エフェクト・50ダメージ・大やられ35F・ガードバック6スタッド・SAなし）[時間単位: F]
	-- ========================================
	ICHIMONJI_SKILL = {
		NAME = "一文字斬り",
		HIT_KEY = "Ichimonji",
		ANIMATION_ID = "rbxassetid://116053311555635", -- 一文字斬り（全長 60F・25F 攻撃発生・32F 以降の戻りを 60F まで延長）
		DURATION = 60, -- 全体フレーム [F]
		FLAME_START_FRAME = 15, -- 剣への炎エフェクト開始フレーム [F]
		FLAME_END_FRAME = 36, -- 剣への炎エフェクト終了フレーム [F]
		LUNGE_DISTANCE = 4.0, -- 15F〜26F の前進距離 [studs]
		LUNGE_START_DELAY = 15, -- 前進開始フレーム [F]
		LUNGE_DURATION_FRAMES = 11, -- 前進継続フレーム [F]（15F〜26F = 11F）
		LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
		LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- 終了直後の連打マージン [F]
		FADE_TIME = 3, -- [F]
	} :: IchimonjiSkillConfig,

	-- ========================================
	-- 格闘スキル「スタブ」設定（0〜6F その場→7〜11F で4スタッド→12〜24F でさらに20スタッド前進(easeOutQuart・計24スタッド)・ヒット時のけぞり＋88Fで20スタッド＋100Fまで追加2スタッド後退・ガード可能）[時間単位: F]
	-- ========================================
	STAB_SKILL = {
		NAME = "スタブ",
		HIT_KEY = "Stab",
		ANIMATION_ID = "rbxassetid://100202615821062", -- スタブ（全長 33F）
		DURATION = 33, -- 全体フレーム [F]
		PHASE1_END_FRAME = 6, -- 0〜6F: その場
		PHASE2_END_FRAME = 11, -- 7〜11F: 4スタッド前進
		PHASE2_DISTANCE = 4.0,
		PHASE3_END_FRAME = 24, -- 12〜24F: さらに20スタッド前進（easeOutQuart・計24スタッド）
		PHASE3_DISTANCE = 20.0,
		COOLDOWN = 900, -- スキルクールタイム [F]（900F = 15 秒）
		FINISH_COOLDOWN = 6, -- 終了直後の連打マージン [F]
		FADE_TIME = 2, -- [F]
	} :: StabSkillConfig,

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
	COMBO_RESET_WINDOW = 0, -- [F]（ディレイ入力禁止：各系統の専用キャンセルフレーム到達時の最速派生のみ可能）
	COMBO_FINISH_COOLDOWN = 21, -- [F]
	COMBO_BUFFER_RATIO = 0.20, -- 先行入力受付開始比率（1撃目 6F〜19F[コンボ]/21F[蹴り]、2撃目 6.2F〜22F）
	SLASH_FADE_TIME = 4, -- [F]
	SLASH_LOCK_JUMP = true,

	-- ========================================
	-- 連撃ごとのアニメーションID・独立キャンセル枠・自動前進（踏み込み）設定 [時間単位: F]
	-- ※ COMBO_CANCEL_TIME（ターゲットコンボ次段）／KICK_CANCEL_TIME（蹴り派生）／SKILL_CANCEL_TIME（スキルキャンセル）は完全独立
	-- ========================================
	COMBO_ATTACKS = {
		[1] = {
			NAME = "Slash1_DownLeft",
			HIT_KEY = "Slash1",
			ANIMATION_ID = "rbxassetid://123182158061597",
			DURATION = 30, -- [F]
			CANCEL_TIME = 21, -- [F]（互換デフォルト）
			COMBO_CANCEL_TIME = 19, -- [F]（2撃目発生12Fと合わせトータル発生31F＝旧21+10Fと一致）
			KICK_CANCEL_TIME = 21, -- [F]（回転蹴り派生専用：ターゲットコンボ変更の影響を受けない）
			SKILL_CANCEL_TIME = 21, -- [F]（スキルキャンセル専用：ターゲットコンボ・ドッジと独立）
			TRAIL_START_RATIO = 0.33,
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
			ANIMATION_ID = "rbxassetid://123852175267540", -- 12F発生・振り抜き22F・全体31F版
			DURATION = 31, -- [F]
			CANCEL_TIME = 22, -- [F]（互換デフォルト）
			COMBO_CANCEL_TIME = 22, -- [F]（3撃目発生20Fと合わせトータル61F・2撃目基準+3F JG猶予維持）
			KICK_CANCEL_TIME = 22, -- [F]（飛び回し蹴り派生専用：2撃目基準差＆トータル発生を維持）
			SKILL_CANCEL_TIME = 22, -- [F]（スキルキャンセル専用：2撃目通常ヒット39F明けに対し+3F JG可能を維持）
			TRAIL_START_RATIO = 0.39, -- 12F / 31F（12F発生と同期）
			TRAIL_END_RATIO = 0.68, -- 21F / 31F（持続終了20F＋残像1F）
			LUNGE_DISTANCE = 4.5,
			LUNGE_SPEED = 20.0,
			LUNGE_START_DELAY = 6, -- [F]（発生12Fの6F前から踏み込み開始）
			LUNGE_EASING_STYLE = Enum.EasingStyle.Quad,
			LUNGE_EASING_DIRECTION = Enum.EasingDirection.Out,
		},
		[3] = {
			NAME = "回転水平斬り",
			HIT_KEY = "Slash3",
			ANIMATION_ID = "rbxassetid://119427418420578",
			DURATION = 42, -- [F]
			CANCEL_TIME = 42, -- [F]
			COMBO_CANCEL_TIME = 42, -- [F]（最終段）
			KICK_CANCEL_TIME = 42, -- [F]（最終段）
			SKILL_CANCEL_TIME = 38, -- [F]（ACTIVE_START 20F + LARGE_HIT_DELAY 18F：空振り・ヒット共に独立管理）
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

-- ターゲットコンボ次段（Slash1→Slash2 / Slash2→Slash3）専用キャンセルフレーム [F]
function CombatConfig.getComboCancelTime(step: number): number
	local cfg = CombatConfig.getAttackConfig(step)
	return cfg.COMBO_CANCEL_TIME or cfg.CANCEL_TIME
end

-- 蹴り派生（Slash1→MmaKick / Slash2→SpinKick）専用キャンセルフレーム [F]
function CombatConfig.getKickCancelTime(step: number): number
	local cfg = CombatConfig.getAttackConfig(step)
	return cfg.KICK_CANCEL_TIME or cfg.CANCEL_TIME
end

-- ターゲットコンボ中のスキルキャンセル（空振り／ヒット解禁）専用フレーム [F]
function CombatConfig.getSkillCancelTime(step: number): number
	local cfg = CombatConfig.getAttackConfig(step)
	return cfg.SKILL_CANCEL_TIME or cfg.CANCEL_TIME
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

function CombatConfig.getSlashSkillTiming(isCancel: boolean?): SlashSkillTiming
	local cfg = CombatConfig.SLASH_SKILL
	local hitCfg = CombatConfig.ATTACK_HITBOXES.SlashSkill
	if isCancel == true then
		return {
			durationFrames = cfg.CANCEL_DURATION,
			windupFrames = cfg.CANCEL_WINDUP_FRAMES,
			windupPlaybackSpeed = cfg.CANCEL_WINDUP_PLAYBACK_SPEED,
			activeStartFrames = cfg.CANCEL_ACTIVE_START,
			activeEndFrames = cfg.CANCEL_ACTIVE_END,
			lungeStartDelayFrames = cfg.CANCEL_LUNGE_START_DELAY,
			trailStartRatio = cfg.CANCEL_TRAIL_START_RATIO,
			trailEndRatio = cfg.CANCEL_TRAIL_END_RATIO,
		}
	end
	return {
		durationFrames = cfg.DURATION,
		windupFrames = cfg.WINDUP_FRAMES,
		windupPlaybackSpeed = cfg.WINDUP_PLAYBACK_SPEED,
		activeStartFrames = hitCfg.ACTIVE_START,
		activeEndFrames = hitCfg.ACTIVE_END,
		lungeStartDelayFrames = cfg.LUNGE_START_DELAY,
		trailStartRatio = cfg.TRAIL_START_RATIO,
		trailEndRatio = cfg.TRAIL_END_RATIO,
	}
end

function CombatConfig.getSlashSkillLungeDuration(): number
	local cfg = CombatConfig.SLASH_SKILL
	if cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getSlashSkillMoveLockDuration(isCancel: boolean?): number
	local timing = CombatConfig.getSlashSkillTiming(isCancel)
	local animDuration = timing.durationFrames / CombatConfig.FRAME_RATE
	local lungeEnd = (timing.lungeStartDelayFrames / CombatConfig.FRAME_RATE) + CombatConfig.getSlashSkillLungeDuration()
	return math.max(animDuration, lungeEnd)
end

function CombatConfig.getTackleRunDuration(): number
	local cfg = CombatConfig.TACKLE_SKILL
	if cfg.RUN_SPEED > 0 and cfg.RUN_DISTANCE > 0 then
		return cfg.RUN_DISTANCE / cfg.RUN_SPEED
	end
	return cfg.RUN_DURATION / CombatConfig.FRAME_RATE
end

function CombatConfig.getTacklePostWalkDuration(): number
	return CombatConfig.TACKLE_SKILL.POST_WALK_FRAMES / CombatConfig.FRAME_RATE
end

function CombatConfig.getDropKickLungeDuration(): number
	local cfg = CombatConfig.DROP_KICK
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getDropKickMoveLockDuration(): number
	local cfg = CombatConfig.DROP_KICK
	local animDuration = cfg.DURATION / CombatConfig.FRAME_RATE
	local lungeEnd = (cfg.LUNGE_START_DELAY / CombatConfig.FRAME_RATE) + CombatConfig.getDropKickLungeDuration()
	return math.max(animDuration, lungeEnd)
end

function CombatConfig.getDropKickSuperArmorDuration(): number
	return CombatConfig.DROP_KICK.SUPER_ARMOR_END_FRAME / CombatConfig.FRAME_RATE
end

function CombatConfig.getBodySlamGrabDuration(): number
	return CombatConfig.BODY_SLAM_SKILL.GRAB_TOTAL_DURATION / CombatConfig.FRAME_RATE
end

function CombatConfig.getBodySlamThrowDuration(): number
	return CombatConfig.BODY_SLAM_SKILL.THROW_DURATION / CombatConfig.FRAME_RATE
end

function CombatConfig.getBodySlamImpactDelay(): number
	return CombatConfig.BODY_SLAM_SKILL.IMPACT_FRAME / CombatConfig.FRAME_RATE
end

function CombatConfig.getBodySlamJumpStartDelay(): number
	return CombatConfig.BODY_SLAM_SKILL.JUMP_START_FRAME / CombatConfig.FRAME_RATE
end

function CombatConfig.getBodySlamVictimDownDuration(): number
	return CombatConfig.BODY_SLAM_SKILL.VICTIM_DOWN_DURATION / CombatConfig.FRAME_RATE
end

function CombatConfig.getBlowLungeDuration(): number
	local cfg = CombatConfig.BLOW_SKILL
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_SPEED <= 0 then
		return 0
	end
	return cfg.LUNGE_DISTANCE / cfg.LUNGE_SPEED
end

function CombatConfig.getBlowMoveLockDuration(): number
	local cfg = CombatConfig.BLOW_SKILL
	local animDuration = cfg.DURATION / CombatConfig.FRAME_RATE
	local lungeEnd = (cfg.LUNGE_START_DELAY / CombatConfig.FRAME_RATE) + CombatConfig.getBlowLungeDuration()
	return math.max(animDuration, lungeEnd)
end

function CombatConfig.getSmiteMoveLockDuration(): number
	return CombatConfig.SMITE_SKILL.DURATION / CombatConfig.FRAME_RATE
end

function CombatConfig.getIchimonjiLungeDuration(): number
	local cfg = CombatConfig.ICHIMONJI_SKILL
	if cfg.LUNGE_DISTANCE <= 0 or cfg.LUNGE_DURATION_FRAMES <= 0 then
		return 0
	end
	return cfg.LUNGE_DURATION_FRAMES / CombatConfig.FRAME_RATE
end

function CombatConfig.getIchimonjiMoveLockDuration(): number
	local cfg = CombatConfig.ICHIMONJI_SKILL
	local animDuration = cfg.DURATION / CombatConfig.FRAME_RATE
	local lungeEnd = (cfg.LUNGE_START_DELAY / CombatConfig.FRAME_RATE) + CombatConfig.getIchimonjiLungeDuration()
	return math.max(animDuration, lungeEnd)
end

function CombatConfig.getStabMoveLockDuration(): number
	local cfg = CombatConfig.STAB_SKILL
	return math.max(cfg.DURATION, cfg.PHASE3_END_FRAME) / CombatConfig.FRAME_RATE
end

function CombatConfig.getBurnDuration(): number
	return CombatConfig.ELEMENT_STATUS.BURN.DURATION / CombatConfig.FRAME_RATE
end

-- 技（hitKey）ヒット時の攻撃側スタミナ回復量を返す（被弾側減少量は ceil(gain / 2)）
function CombatConfig.getMoveStaminaGain(hitKey: string): number
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	if hitCfg.STAMINA_GAIN ~= nil then
		return math.max(0, hitCfg.STAMINA_GAIN)
	end
	return math.floor(hitCfg.DAMAGE * 0.5 + 0.5)
end

-- 技（hitKey）ごとのヒット硬直・やられモーション・吹っ飛び/叩きつけ・放物線ノックバック設定をデフォルト込みで解決する（isCounterHit=true かつ COUNTER_HIT 定義時はそちらを優先）
function CombatConfig.resolveMoveHitConfig(hitKey: string, isCounterHit: boolean?): ResolvedMoveHitConfig
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local moveHit = if isCounterHit and hitCfg.COUNTER_HIT ~= nil then hitCfg.COUNTER_HIT else hitCfg.HIT
	local reactionKey: HitReactionKey = (moveHit and moveHit.REACTION) or hitCfg.REACTION or "Small"
	local reactionCfg = CombatConfig.getHitReactionConfig(reactionKey)
	local isSlam = moveHit ~= nil and moveHit.SLAM ~= nil
	local isBlowback = if moveHit and moveHit.BLOWBACK ~= nil
		then moveHit.BLOWBACK
		else ((not isSlam) and (reactionKey == "Blowback" or reactionKey == "BlowbackProne"))
	local kbRaw = if moveHit then moveHit.KNOCKBACK else nil
	local blowDef = CombatConfig.BLOWBACK_DEFAULTS
	local slamDef = CombatConfig.SLAM_DEFAULTS
	local defaultDistance: number
	local defaultHeight: number
	local defaultDuration: number
	local defaultDirMode: PushDirectionMode
	local defaultAngleDeg: number
	local getupStart: number?

	if isSlam then
		defaultDistance = slamDef.DISTANCE
		defaultHeight = slamDef.HEIGHT
		defaultDuration = slamDef.DURATION
		defaultDirMode = slamDef.DIRECTION_MODE
		defaultAngleDeg = slamDef.ANGLE_DEG
	elseif isBlowback then
		defaultDistance = blowDef.DISTANCE
		defaultHeight = blowDef.HEIGHT
		defaultDuration = blowDef.DURATION
		defaultDirMode = blowDef.DIRECTION_MODE
		defaultAngleDeg = blowDef.ANGLE_DEG
	else
		defaultDistance = reactionCfg.KNOCKBACK_SPEED * (reactionCfg.KNOCKBACK_DURATION / CombatConfig.FRAME_RATE)
		defaultHeight = 0
		defaultDuration = reactionCfg.KNOCKBACK_DURATION
		defaultDirMode = "AttackerForward"
		defaultAngleDeg = 0
	end

	local kbDuration = if kbRaw and kbRaw.DURATION ~= nil then kbRaw.DURATION else defaultDuration
	local resolvedStun = if moveHit and moveHit.STUN ~= nil then moveHit.STUN else reactionCfg.STUN_DURATION
	local resolvedCounterStun = if moveHit and moveHit.COUNTER_STUN ~= nil then moveHit.COUNTER_STUN else reactionCfg.COUNTER_STUN_DURATION

	if isBlowback and not isSlam then
		local kdCfg = CombatConfig.KNOCKDOWN_SETTINGS
		-- 吹っ飛び／浮かし共通タイムライン：着地(kbDuration) + 地上ダウン維持(30F) + 起き上がり無敵(34F)
		getupStart = kbDuration + kdCfg.DOWN_STAY_FRAMES
		resolvedStun = kbDuration + kdCfg.DOWN_STAY_FRAMES + kdCfg.GETUP_DURATION_FRAMES
		resolvedCounterStun = resolvedStun
	else
		getupStart = if moveHit and moveHit.GETUP_INVINCIBLE_START ~= nil
			then moveHit.GETUP_INVINCIBLE_START
			elseif isSlam then (reactionCfg.GETUP_INVINCIBLE_START or blowDef.GETUP_INVINCIBLE_START)
			else nil
	end

	return {
		REACTION = reactionKey,
		STUN = resolvedStun,
		COUNTER_STUN = resolvedCounterStun,
		BLOWBACK = isBlowback,
		SLAM = if moveHit then moveHit.SLAM else nil,
		HEAD_TOWARD_ATTACKER = if moveHit and moveHit.HEAD_TOWARD_ATTACKER == true then true else false,
		GETUP_INVINCIBLE_START = getupStart,
		KNOCKBACK = {
			DISTANCE = if kbRaw and kbRaw.DISTANCE ~= nil then kbRaw.DISTANCE else defaultDistance,
			HEIGHT = if kbRaw and kbRaw.HEIGHT ~= nil then kbRaw.HEIGHT else defaultHeight,
			DURATION = kbDuration,
			DIRECTION_MODE = if kbRaw and kbRaw.DIRECTION_MODE ~= nil then kbRaw.DIRECTION_MODE else defaultDirMode,
			ANGLE_DEG = if kbRaw and kbRaw.ANGLE_DEG ~= nil then kbRaw.ANGLE_DEG else defaultAngleDeg,
		},
	}
end

-- 技（hitKey）ごとのガード硬直・弾かれ硬直・ガードバック・反動設定をデフォルト込みで解決する
function CombatConfig.resolveMoveGuardConfig(hitKey: string): ResolvedMoveGuardConfig
	local hitCfg = CombatConfig.getHitboxConfig(hitKey)
	local moveGuard = hitCfg.GUARD
	local gDef = CombatConfig.GUARD_DEFAULTS
	local gbRaw = if moveGuard then moveGuard.GUARD_BACK else nil
	local apRaw = if moveGuard then moveGuard.ATTACKER_PUSHBACK else nil

	return {
		DEFENDER_STUN = if moveGuard and moveGuard.DEFENDER_STUN ~= nil then moveGuard.DEFENDER_STUN else gDef.DEFENDER_STUN,
		ATTACKER_RECOIL_STUN = if moveGuard and moveGuard.ATTACKER_RECOIL_STUN ~= nil then moveGuard.ATTACKER_RECOIL_STUN else gDef.ATTACKER_RECOIL_STUN,
		NO_RECOIL = if moveGuard and moveGuard.NO_RECOIL ~= nil then moveGuard.NO_RECOIL else gDef.NO_RECOIL,
		GUARD_BACK = {
			DISTANCE = if gbRaw and gbRaw.DISTANCE ~= nil then gbRaw.DISTANCE else gDef.GUARD_BACK.DISTANCE,
			HEIGHT = if gbRaw and gbRaw.HEIGHT ~= nil then gbRaw.HEIGHT else gDef.GUARD_BACK.HEIGHT,
			DURATION = if gbRaw and gbRaw.DURATION ~= nil then gbRaw.DURATION else gDef.GUARD_BACK.DURATION,
			DIRECTION_MODE = if gbRaw and gbRaw.DIRECTION_MODE ~= nil then gbRaw.DIRECTION_MODE else gDef.GUARD_BACK.DIRECTION_MODE,
			ANGLE_DEG = if gbRaw and gbRaw.ANGLE_DEG ~= nil then gbRaw.ANGLE_DEG else gDef.GUARD_BACK.ANGLE_DEG,
		},
		ATTACKER_PUSHBACK = {
			DISTANCE = if apRaw and apRaw.DISTANCE ~= nil then apRaw.DISTANCE else gDef.ATTACKER_PUSHBACK.DISTANCE,
			HEIGHT = if apRaw and apRaw.HEIGHT ~= nil then apRaw.HEIGHT else gDef.ATTACKER_PUSHBACK.HEIGHT,
			DURATION = if apRaw and apRaw.DURATION ~= nil then apRaw.DURATION else gDef.ATTACKER_PUSHBACK.DURATION,
			DIRECTION_MODE = if apRaw and apRaw.DIRECTION_MODE ~= nil then apRaw.DIRECTION_MODE else gDef.ATTACKER_PUSHBACK.DIRECTION_MODE,
			ANGLE_DEG = if apRaw and apRaw.ANGLE_DEG ~= nil then apRaw.ANGLE_DEG else gDef.ATTACKER_PUSHBACK.ANGLE_DEG,
		},
	}
end

return CombatConfig
