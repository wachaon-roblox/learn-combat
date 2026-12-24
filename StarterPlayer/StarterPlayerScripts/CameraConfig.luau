--!strict
--[[
	CameraConfig.luau

	【機能概要】
	- カメラ設定モジュール (StarterPlayer > StarterPlayerScripts > CameraConfig)
	- 各カメラモード（格闘 melee / 射撃 range / 狙撃 sniper）の距離・オフセット・視野角、
	  マウス感度、補間速度、衝突判定、および格闘モード専用の遅延追従設定を定義
]]

local CONFIG = {
	-- マウス操作
	MouseSensitivity = 0.003, -- マウス視点移動の感度
	MinPitch = math.rad(-75), -- 見上げ制限（ラジアン）
	MaxPitch = math.rad(75), -- 見下ろし制限（ラジアン）

	-- 補間スピード（値が大きいほど素早く追従）
	DampingSpeed = 14,

	-- キャラクター追従基準点（足元からの高さオフセット）
	FocusHeightOffset = 1.8,

	-- 壁などの遮蔽物判定
	Collision = {
		Enabled = true,
		CameraRadius = 0.5, -- 壁とのマージン
	},

	-- 射撃時のカメラ反動（自動復帰なし・短いキック補間時間 [F]）
	Recoil = {
		KickFrames = 3, -- [F]（60F = 1秒）
	},

	-- カメラモード定義（melee, range, sniper）
	-- Offset: Vector3.new(X, Y, Z)
	--   X > 0: カメラが右へズレる ＝ プレイヤーは画面の「左側」に見える
	--   Y > 0: カメラが上下にズレる
	Modes = {
		melee = {
			Name = "Melee",
			Distance = 12.0, -- 全身（足元まで）がしっかり収まる距離
			Offset = Vector3.new(2.2, 0.4, 0), -- プレイヤーを画面左寄りに配置するオフセット
			FieldOfView = 70,
		},
		range = {
			Name = "Range",
			Distance = 7.5, -- 近づいて足先がギリギリ切れる距離
			Offset = Vector3.new(2.0, 0.4, 0),
			FieldOfView = 70,
		},
		sniper = {
			Name = "Sniper",
			Distance = 4.2, -- 腰から上がしっかり収まる肩越し距離
			Offset = Vector3.new(1.8, 0.3, 0),
			FieldOfView = 70,
		},
	},

	-- 【格闘モード専用カメラワーク設定 (ドッジ・スプリント時限定の遅延追従・デッドゾーン・ソフトゾーン)】
	MeleeCamera = {
		Enabled = true,

		-- 1. デッドゾーン（Dead Zone）: ドッジ／スプリント中のカメラローカル無反応エリア (studs)
		-- 通常の歩き・ガード移動は 1:1 で追従し、ドッジ／スプリント中のみこの範囲内でカメラを固定する
		-- ※ 格闘モードは元々キャラが左寄りに配置されているため、Right を広げることで右側への遊びが大きくなります
		DeadZone = {
			Left = 1.2,
			Right = 2.4, -- 右側のデッドゾーン（右移動の初動に遊びを持たせる）
			Vertical = 0.8,
		},

		-- 2. ソフトゾーン（Soft Zone / 緩衝エリア）: 境界限界サイズ (studs)
		-- デッドゾーン外〜この境界の間で、追従速度が滑らかに加速
		-- この枠の端に接触した瞬間にバウンディングボックス追従で即座に押し出される
		SoftZone = {
			Left = 3.6,
			Right = 7.0, -- 右側のソフトゾーン限界（キャラクターが画面右側へ深く踏み込める）
			Vertical = 2.4,
		},

		-- 3. 遅延追従（Lazy Camera）スピード
		BaseFollowSpeed = 5.0, -- ソフトゾーン突入時の初速追従スピード
		MaxFollowSpeed = 16.0, -- 境界付近での最大追従スピード

		-- 4. 垂直方向 (Y) のダンピング倍率 (上下動による画面酔いを軽減)
		VerticalDampingMultiplier = 0.75,

		-- 5. ドッジ／スプリント終了時の緩やかなデフォルト視点復帰設定
		-- ドッジ・スプリントが終了した時点で、残ったズレを緩やかにデフォルト位置へ戻す（通常歩き・ガード移動は 1:1 追従）
		PostDashReturnSpeed = 3.5, -- ドッジ／スプリント終了直後にデフォルト視点へ戻る緩やかな復帰スピード
		ReturnDelay = 2.0,
		ReturnSpeed = 1.0,
	},
}

return CONFIG
