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
	-- FirstPerson: true のときは一人称（FPS）視点として自キャラを透明化
	Modes = {
		melee = {
			Name = "Melee",
			Distance = 7.5, -- 体がギリギリ入る距離（旧 range 相当）
			Offset = Vector3.new(2.0, 0.4, 0), -- プレイヤーを画面左寄りに配置するオフセット
			FieldOfView = 70,
			FirstPerson = false,
		},
		range = {
			Name = "Range",
			Distance = 4.2, -- 腰から上が収まる肩越し距離（旧 sniper 相当）
			Offset = Vector3.new(1.8, 0.3, 0),
			FieldOfView = 70,
			FirstPerson = false,
		},
		sniper = {
			Name = "Sniper",
			Distance = 0.0, -- FPS 一人称視点
			Offset = Vector3.new(0, 0, 0),
			FieldOfView = 58, -- 狙撃ズーム用 FOV
			FirstPerson = true,
		},
	},

	-- 【格闘モード専用カメラワーク設定 (ドッジ・スプリント時限定の遅延追従・デッドゾーン・ソフトゾーン)】
	-- 距離 7.5 に合わせて、体が画面外へ切れない範囲へスケーリング調整
	MeleeCamera = {
		Enabled = true,

		-- 1. デッドゾーン（Dead Zone）: ドッジ／スプリント中のカメラローカル無反応エリア (studs)
		-- 通常の歩き・ガード移動は 1:1 で追従し、ドッジ／スプリント中のみこの範囲内でカメラを固定する
		DeadZone = {
			Left = 0.7,
			Right = 1.4, -- 右側のデッドゾーン（右移動の初動に遊びを持たせる）
			Vertical = 0.5,
		},

		-- 2. ソフトゾーン（Soft Zone / 緩衝エリア）: 境界限界サイズ (studs)
		-- デッドゾーン外〜この境界の間で、追従速度が滑らかに加速
		-- この枠の端に接触した瞬間にバウンディングボックス追従で即座に押し出される
		SoftZone = {
			Left = 2.2,
			Right = 4.2, -- 右側のソフトゾーン限界（距離 7.5 でも体が画面内に収まる範囲）
			Vertical = 1.5,
		},

		-- 3. 遅延追従（Lazy Camera）スピード
		BaseFollowSpeed = 6.0, -- ソフトゾーン突入時の初速追従スピード
		MaxFollowSpeed = 18.0, -- 境界付近での最大追従スピード

		-- 4. 垂直方向 (Y) のダンピング倍率 (上下動による画面酔いを軽減)
		VerticalDampingMultiplier = 0.75,

		-- 5. ドッジ／スプリント終了時の緩やかなデフォルト視点復帰設定
		PostDashReturnSpeed = 4.5, -- ドッジ／スプリント終了直後にデフォルト視点へ戻る緩やかな復帰スピード
		ReturnDelay = 2.0,
		ReturnSpeed = 1.0,
	},
}

return CONFIG
