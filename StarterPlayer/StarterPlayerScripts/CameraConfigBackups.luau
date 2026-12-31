--!strict
--[[
	CameraConfigBackups.luau

	【機能概要】
	- カメラ設定（CameraConfig.luau）の一時退避・履歴保存用モジュール
	- 「以前のカメラモードに戻して」と指示された際は、その時点の CameraConfig を
	  別エントリへ退避した上で、ここから復元できるように保持する
]]

local BACKUPS = {
	-- 2026-12-30 変更前の初期設定（melee:12.0 / range:7.5 / sniper:4.2）
	Previous_20261230 = {
		MouseSensitivity = 0.003,
		MinPitch = math.rad(-75),
		MaxPitch = math.rad(75),
		DampingSpeed = 14,
		FocusHeightOffset = 1.8,
		Collision = {
			Enabled = true,
			CameraRadius = 0.5,
		},
		Recoil = {
			KickFrames = 3,
		},
		Modes = {
			melee = {
				Name = "Melee",
				Distance = 12.0,
				Offset = Vector3.new(2.2, 0.4, 0),
				FieldOfView = 70,
				FirstPerson = false,
			},
			range = {
				Name = "Range",
				Distance = 7.5,
				Offset = Vector3.new(2.0, 0.4, 0),
				FieldOfView = 70,
				FirstPerson = false,
			},
			sniper = {
				Name = "Sniper",
				Distance = 4.2,
				Offset = Vector3.new(1.8, 0.3, 0),
				FieldOfView = 70,
				FirstPerson = false,
			},
		},
		MeleeCamera = {
			Enabled = true,
			DeadZone = {
				Left = 1.2,
				Right = 2.4,
				Vertical = 0.8,
			},
			SoftZone = {
				Left = 3.6,
				Right = 7.0,
				Vertical = 2.4,
			},
			BaseFollowSpeed = 5.0,
			MaxFollowSpeed = 16.0,
			VerticalDampingMultiplier = 0.75,
			PostDashReturnSpeed = 3.5,
			ReturnDelay = 2.0,
			ReturnSpeed = 1.0,
		},
	},
}

return BACKUPS
