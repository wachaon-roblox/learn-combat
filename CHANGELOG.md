# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/ja/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/lang/ja/).

## [Unreleased]

## [0.1.0] - 2026-12-13

### Added

- **ログイン・スポーン・シフトロック**
  - ログイン画面からプレイヤー自身のアバター（R6）でスポーンする仕組みを追加（`ServerScriptService/LoginSpawnServer.server.luau`, `StarterPlayer/StarterPlayerScripts/LoginScreenClient.client.luau`）
  - ログイン後の常時シフトロック機能・クロスヘア表示・カメラ追従の自動復元処理を追加（`StarterPlayer/StarterPlayerScripts/AlwaysShiftLockClient.client.luau`）
- **中世の剣・盾装備**
  - キャラクタースポーン時に中世の剣（`MedievalSword`）と盾（`MedievalShield`）を自動装備する処理を追加（`ServerScriptService/EquipmentServer.server.luau`）
- **戦闘アクション・当たり判定・ガードシステム**
  - ダメージ値（30）・当たり判定・ガードバック・ガード側有利硬直・やられモーション・前進パラメータを冒頭テーブルで一括管理できる設定モジュールを追加（`ReplicatedStorage/CombatConfig.luau`）
  - 左クリックの3連撃コンボ（右上→左下振り下ろし / 左→右水平斬り / 時計回り回転→左上→右下振り下ろし）および各攻撃のスクリプト制御による自動前進を実装（`StarterPlayer/StarterPlayerScripts/CombatClient.client.luau`）
  - 右クリック押下中の盾ガード（移動速度半減）および右クリック押下中＋左クリックによるガード崩し技「前蹴り」を実装
  - サーバー権威の当たり判定・ダメージ処理・剣撃ガード時の微量ガードバックと攻撃側の弾かれ硬直（ガード側有利）・前蹴りによるガード崩し・やられモーション（小・中・大）を実装（`ServerScriptService/CombatServer.server.luau`）
  - `AutoGuardDummy` / `IsTrainingDummy` 属性を持つ練習用ガードダミーの自動盾ガードループ・ガード崩しからの自動復帰・HP自動回復処理を追加
- **アニメーションアセット**
  - 戦闘用キーフレームシーケンス（`.rbxm`）8種を `animations/` に追加（`Slash1_DownLeft`, `Slash2_HorizontalRight`, `Slash3_SpinDownRight`, `ShieldGuard`, `FrontKick`, `HitReact_Small`, `HitReact_Medium`, `HitReact_Large`）

[Unreleased]: https://github.com/wachaon-roblox/learn-combat/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/wachaon-roblox/learn-combat/releases/tag/v0.1.0
