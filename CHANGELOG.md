# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/ja/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/lang/ja/).

## [Unreleased]

## [0.2.0] - 2026-12-14

### Added

- **コンボ2発目からの MMA キック派生**
  - 1撃目の後に右クリック押下中＋左クリックで `Mma Kick_R6_Custom`（`rbxassetid://107515427290006`）へ派生し、2連撃でコンボ終了する仕組みを追加（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - 再生速度を 150%（`PLAYBACK_SPEED = 1.5`）に設定し、当たり判定区間・移動ロック・自動前進タイミングを再生速度に連動させ、`AdjustSpeed` で確実に反映するように実装
  - `animations/Mma Kick_R6_Custom.rbxm` を追加
- **鉄拳7風「崩れダウン（顔）」モーション**
  - 顔面直撃ののけぞり → 約1秒のゆっくり脱力ハング（追撃可能区間）→ 膝崩れ → 仰向け崩れダウン → 起き上がりで構成した `HitReact_FaceCrumple`（`rbxassetid://120874821664777`）を作成し、前蹴り・MMAキックのヒット時（ガード崩し含む）に適用
  - `animations/HitReact_FaceCrumple.rbxm` を追加
- **戦闘効果音（SFX）**
  - `CombatConfig.SOUND_SETTINGS` に剣の素振り・剣ヒット・蹴りヒット・盾ガード金属音の設定テーブルを追加し、事前プリロードと 3D 空間再生を実装
- **死亡時のラグドール転倒と2秒後復活**
  - 体力が 0 になると `BreakJointsOnDeath = false`＋`BallSocketConstraint` によりバラバラにならずとどめ方向へ床へ倒れ、2秒後（`RESPAWN_DELAY = 2.0`）に復活する処理を練習用ダミー2体およびプレイヤーへ実装（`CombatServer.server.luau`, `LoginSpawnServer.server.luau`）
- **コンボ通り抜け防止（接触ストッパー・軽い正面追尾）**
  - `CombatConfig.LUNGE_CONTACT_SETTINGS` を追加し、前進時の敵との距離クランプ（ストッパー）および攻撃開始時の軽い正面追尾を実装（`CombatClient.client.luau`）

### Changed

- 連撃のヒットバック距離を攻撃側の前進距離の約 80%（1撃目: 3.2 / 2撃目: 3.6 / 3撃目: 4.4 スタッド）へ調整し、ヒットバック方向を攻撃側の正面方向へ整列するよう変更
- 蹴り技後のクールダウンを `0.15` 秒へ短縮し、`CombatAnimationRig_Guard` のガード崩し復帰時間を `3.0` 秒へ延長して崩れダウン中の追撃が安定して入るように調整

### Fixed

- テストプレイ実行時に `CombatAnimationRig` が固定（`Anchored = true`）のままノックバックしなかった問題を、実行時のみアンカー解除（Edit モード上は固定維持）することで修正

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

[Unreleased]: https://github.com/wachaon-roblox/learn-combat/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/wachaon-roblox/learn-combat/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/wachaon-roblox/learn-combat/releases/tag/v0.1.0
