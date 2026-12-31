# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/ja/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/lang/ja/).

## [Unreleased]

## [0.13.0] - 2026-12-31

### Added

- **タッチデバイス（スマホ・タブレット）対応 UI（`TouchControls.client.luau`）**
  - タッチ端末専用に右側 7 ボタン（攻撃・アシスト・スキル 1/2・構えチェンジトグル・ジャンプ・ダッシュ）を表示する UI を追加し、ATK ボタン 1.5 倍・他ボタン 0.8 倍・接近配置、標準 `JumpButton` の無効化、攻撃／アシストボタンのスライド照準回転に対応（`TouchControls.client.luau`, `CameraController.client.luau`, `CombatClient.client.luau`）
- **射撃モード専用ダッシュ攻撃（`RangedDashShot`）**
  - ダッシュ移動を継続したまま即時発射（残弾 1 消費・ダメージ `35`・ガード可能・距離 `12` スタッド・白熱コア＋炎＋煙＋黄金スパークライン弾エフェクト）するショットガン風攻撃を追加。`RangedDashShotFire` の 1 イベント構成に統合し、カメラ位置→銃口位置のパララックス補正付き 3×3 マルチレイキャスト（横 `±10°`・縦 `±7°`）で見た目と判定の誤差を最小化（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **3 レーンマップ戦の敵人数連動＆宝箱・ポーション報酬**
  - ログイン人数に応じて手前 3 タワー（人数分）・奥 3 タワー（人数+1）・キング登場時護衛（人数分）を生成するよう変更（`ThreeLaneMatchServer.server.luau`）
  - 敵撃破時に 60 秒で消滅する宝箱をドロップし、PC（`F 宝箱を開ける`）／タッチ（ボタン）で開封すると `90F`（1.5 秒）取得不可・60 秒消滅のポーションが 7（緑: HP+50）: 2（青: スタミナ全回復＆バーンアウト解除）: 1（赤: ライフ+1）の割合で出現するよう実装（`ThreeLaneMatchServer.server.luau`, `MatchHudClient.client.luau`）
- **構えチェンジ専用の先行入力＆ダッシュ中即時切替**
  - 攻撃・スキル・ダッシュの `preInputBuffer` とは完全分離した `inputState.pendingStanceSwitchMode` を新設し、全ての硬直中で時間制限なく先行入力できるよう対応。さらにダッシュ（ドッジ）中は移動を継続したままロック無しで即時構え切替＆サーバー `RangedMode` 即時同期を行い、「主→ダッシュ→副→攻撃」「副→ダッシュ→主→攻撃」の連携に対応（`CombatClient.client.luau`）
- **Rojo 設定・バックアップファイル**
  - `default.project.json`, `sourcemap.json`, `StarterPlayer/StarterPlayerScripts/CameraConfigBackups.luau` を追加

### Changed

- **前ダッシュ時の照準方向パララックス補正**
  - 前ダッシュ（`dirKey == "Forward"`）時のみ、画面中央レイキャストの着弾点へ向かって移動方向と初動のキャラ向きを補正（最大補正角 `15°`）（`CombatClient.client.luau`）
- **狙撃モード（`sniper`）中のダッシュ入力無効化**
  - 狙撃モードカメラ中はダッシュ入力（Shift／タッチボタン／WASD ダブルタップ）および実行（`executeLocalDodge`）を受け付けないよう変更（`CombatClient.client.luau`）
- **近接ヒットボックスの高速化（後ろ `30` スタッド方式の扇形・四角錐台判定）**
  - `GetPartBoundsInBox` を廃止し、`cachedCombatModels` を用いた距離＋X/Y 角度計算（中央 `Z=0` で元の `HITBOX_SIZE.X / Y` に一致）へ移行（`CombatServer.server.luau`）
- **`FireAllClients` の距離カリング導入**
  - `CombatServer` に `fireNearbyClients` ヘルパーを導入し、近接 `180` スタッド／遠距離 `260` スタッド以内のプレイヤーのみへ配信するよう最適化（`CombatServer.server.luau`）
- **技バランス・AI・UI 調整**
  - 前ダッシュ攻撃（`DashThrust`）のカウンターヒットを `Nokezori` に変更（`CombatConfig.luau`）
  - 射撃の距離減衰開始を `50` スタッド・最大射程を `80` スタッド、ボディスラム衝撃波半径を `5.0` スタッドへ変更（`CombatConfig.luau`）
  - キングおよび敵が全 7 スキル（`Tackle`, `SlashSkill`, `BodySlam`, `Blow`, `Smite`, `Ichimonji`, `Stab`）を使用・ランダム抽選できるよう更新（`CombatNpcAI.luau`, `CombatServer.server.luau`）
  - ポップアップやボタンの `UIStroke` に `ApplyStrokeMode = Enum.ApplyStrokeMode.Border` を設定し、文字の輪郭発光による視認性低下を解消（`MatchHudClient.client.luau`, `LoginScreenClient.client.luau`, `TouchControls.client.luau`）

### Fixed

- **タブレット表示・操作・ラグの修正**
  - タブレットで `KeyboardEnabled == true` の場合に UI が出ずカメラも回らない不具合、および `TouchControls` の `DescendantAdded` 多重接続・`CameraController` の毎フレーム `GetDescendants()` によるラグを修正（`TouchControls.client.luau`, `CameraController.client.luau`）
- **アニメーション残留フラグ・被弾時移動の不具合修正**
  - ダッシュ・ジャンプ・被弾開始時の残留フラグクリア、`MovementAnimation` の自動解除と着地取りこぼし対策、被弾時の残存 `LinearVelocity` 破棄・水平速度リセットを実装（`CombatClient.client.luau`, `MovementAnimation.client.luau`）
- **ローカル `CombatClient.client.luau` の重複参照修正**
  - `inputState.inputState.` となっていた 5 箇所を `inputState.` へ修正（`CombatClient.client.luau`）

## [0.12.0] - 2026-12-30

### Added

- **格闘スキル「スタブ（`Stab`）」＆やられモーション「のけぞり（`Nokezori`）」**
  - スキル抽選プール（`E` / `R`）に `Stab`（`rbxassetid://100202615821062`・全長 `33F`・CT `900F`・ガード可能・ダメージ `35`・`0〜6F` その場 → `7〜11F` で `4` スタッド → `12〜24F` でさらに `20` スタッド `easeOutQuart` 前進・計 `24` スタッド・判定 `12F〜18F`）を追加（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `SkillBar.client.luau`）
  - ヒット時の専用やられモーション `Nokezori`（`rbxassetid://118221738961241`・全長 `120F`・`0〜88F` で `25` スタッド＋`88〜100F` で追加 `2` スタッド後退・計 `27` スタッド）を追加し、`のけぞり` 中の追撃および硬直中の `Stab` 連続ヒット時は吹っ飛び＆ダメージ `70`、背面ヒット時は通常剣撃と同様に `BackFollowup`（自動追撃）が発動するよう実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **新スキル・状態異常関連のアニメーション＆連携更新**
  - `animations/スマイト.rbxm`、`animations/一文字斬り.rbxm`、`animations/燃えパニック走り.rbxm` を追加し、`animations/ボディスラム掴み.rbxm` を更新
  - 戦闘 NPC（`IsCombatNPC`）に `50` スタッド以上離れた際の様子見（状態リセット）と再接近時の再行動処理を追加（`CombatConfig.luau`, `CombatNpcAI.luau`）

### Changed

- **敵 AI の間合い・後退バランス調整（こちらを向いたまま遠のく問題の改善）**
  - `CLOSE_MIN_SPACING` を `5.2 → 2.6`、`POST_ATTACK_DISENGAGE_CHANCE` / `MID_COMBO_RETREAT_CHANCE` を `0.0` に変更し、通常歩行 `depthBias` から後退値を撤廃、横走り（`sideSprintDepthBias`）を前寄り（`0.15〜0.45`）に変更、戦闘中ドッジから `"Backward"` を除外（`CombatConfig.luau`, `CombatNpcAI.luau`）
  - 距離帯分岐（`15` / `10` / `5` スタッド）からガード強制フラグ条件を分離し、別距離帯へのすり抜けを解消（`CombatNpcAI.luau`）
- **ガード弾かれモーションの棒立ち解消・回転蹴り硬直調整・ダッシュ攻撃調整**
  - `GUARD_SETTINGS.ATTACKER_RECOIL_REACTION` を `"Small"`（`18F`）→ `"Large"`（`41F`）に変更し、再生速度クランプを `0.50〜1.25` → `0.25〜1.37` に広げて弾かれ硬直終了までモーションが途切れないよう改善（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - `MMA_KICK_ATTACK`（回転蹴り）を `PLAYBACK_SPEED: 1.5 → 1.7` / `EXTRA_RECOVERY: 7 → 0` に調整し、斬り→蹴り後のひるみから一文字斬りが連続ヒットするよう通常蹴り相当の発生後硬直へ統一（`CombatConfig.luau`）
  - `DashUppercut`（後方ダッシュ攻撃）カウンターヒット時の浮かしを `HEIGHT = 10.0` / `DISTANCE = 7.0` / `DURATION = 59F` に調整し、`DashThrust`（前方ダッシュ攻撃）の判定を `HITBOX_SIZE.Z: 6.2 → 7.8` / `HITBOX_OFFSET.Z: -3.6 → -4.4` へ延長（`CombatConfig.luau`）
  - `updateLocalLunge` の接触停止を毎フレーム距離再計算（追従）に変更し、のけぞり等で後退する相手にも前進攻撃が当たるよう改善（`CombatClient.client.luau`）

### Fixed

- **スタブの接触飛び・キャンセル同期・背面自動追撃割り込み時の状態残留を修正**
  - `Stab` 移動への `clampLungeStepForTargets` 適用およびサーバー `StopSkillLunge` 送信、`StartActiveHitbox` での理論到達位置（`easeOutQuart`）併用判定、クライアント `stab.canExecute` の `evaluateLocalSkillActivation` 統一、`executeLocalBackFollowup` での `stab.stop()` 呼び出し、`StabStart` 終了時トークン解除条件の緩和を実装（`CombatServer.server.luau`, `CombatClient.client.luau`）

## [0.11.1] - 2026-12-26

### Changed

- **`Slash1_DownLeft`・`Slash2_HorizontalRight`・`突き` のモーション更新と攻撃発生 `10F` 統一**
  - 更新された 3 モーションをエクスポート・パブリッシュ（`Slash1_DownLeft`: `rbxassetid://123182158061597`、`Slash2_HorizontalRight`: `rbxassetid://116241811465350`、`突き`: `rbxassetid://88307614225646`）し、`ATTACK_HITBOXES` の発生フレーム（`ACTIVE_START`）を 3 技とも `10F` に変更（`ACTIVE_END` は従来の `18F` / `18F` / `20F` を維持）（`CombatConfig.luau`, `animations/Slash1_DownLeft.rbxm`, `animations/Slash2_HorizontalRight.rbxm`, `animations/突き.rbxm`）
  - 3 技のトレイル開始比率（`TRAIL_START_RATIO`: `0.33` / `0.34` / `0.23`）を `10F` 発生に合わせて調整し、`Slash2.HIT.STUN` を `31F → 27F` に調整して 2→3 撃目のガード／JG 猶予およびカウンター時連続ヒット関係を維持（`CombatConfig.luau`）

### Fixed

- **戦闘効果音のブツ切りクリックノイズ・タイミングズレ・左右音量偏りを修正**
  - `SwordSwing`（`START_TIME: 0.30 → 0`）および `SwordHit`（`START_TIME: 0.02 → 0`）の途中再生カットを解除し、`:Play()` 直後の二重 `TimePosition` 代入を削除して再生開始時のポップ／クリック雑音と頭欠けを解消（`CombatConfig.luau`, `CombatClient.client.luau`）
  - `scheduleSwordSwingSound` の先行リードを `6F → 8F` に調整して自然な風切り立ち上がりのピークを `ACTIVE_START` と一致させ、ローカルプレイヤー自身の攻撃音は `SoundService`（2D 均等再生）とすることで肩越しカメラによる左耳偏りを解消（`CombatClient.client.luau`）

## [0.11.0] - 2026-12-26

### Added

- **格闘スキル「タックル」＆派生「ドロップキック」**
  - 盾を前に掲げて `50` スタッド疾走（`25.344 studs/sec`・`118F`・疾走中スーパーアーマー・ダメージ `20`・左右 `60°/300°` 方向へ `36` スタッド吹っ飛び・ガード時左右 `8` スタッドガードバック）し、走り切り後は `60F` 後隙歩き（WASD 不可・カメラ旋回のみ）へ移行するスキル「タックル」と、疾走中左クリックで派生する「ドロップキック」（`42F`・着地 `28F` までスーパーアーマー・ダメージ `50`・ガードバック `5` スタッド）を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `CombatNpcAI.luau`, `animations/タックル走り.rbxm`, `animations/ドロップキック.rbxm`）
- **格闘投げ技スキル「ボディスラム」**
  - ガード不能・ドッジ無敵貫通の掴み判定（リーチ `4.6` スタッド・空振り時 `30F` スカりモーション）から、前方 `4` スタッド／上 `3` スタッドの放物線ジャンプで相手を地面に叩きつけ（ダメージ `60`・投げ中スーパーアーマー被ダメ半減）、周囲へ衝撃波（半径 `8.5` スタッド・ダメージ `30`）を発生させるスキル「ボディスラム」を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `CombatNpcAI.luau`, `animations/ボディスラム掴み.rbxm`, `animations/ボディスラム投げ.rbxm`, `animations/ボディスラム被投げ.rbxm`）
- **3レーンマップ戦システム・回復ポーション・ボス「キング」・勝敗演出**
  - 中央エリアから青城広場へ一方通行ワープするポータル処理（`MapPortalServer.server.luau`）および、全 6 タワー赤化・手前 3 タワー 1 体／奥 3 タワー 2 体の敵配置（`40` スタッド索敵＆射撃被弾時の同一タワー連携）・占領青化・占領時回復ポーション出現（`3600F`＝60 秒自動消滅・接触で固定 HP `+50`、HP 満タン時はスタミナ全回復＆バーンアウト即時解除）を実装（`ThreeLaneMatchServer.server.luau`, `StaminaServer.server.luau`, `CombatNpcAI.luau`）
  - 全 6 タワー青化で赤城の木製両開きドアが開き、通常リグ `1.2` 倍・金の王冠装着・HP `600`・全スキル使用可能なボス「キング」が出撃するギミック、残機管理（`2` 回まで青拠点へ復活・`3` 回目死亡で敗北）、およびタワー／残機／キング HP バー・勝利ファンファーレ＆花火・紙吹雪演出・リトライ UI（`MatchHudClient.client.luau`, `LoginSpawnServer.server.luau`）を実装
- **プレイヤー出現毎のスキル 2 種ランダム抽選（`E` / `R` 動的 2 スロット）**
  - ログインおよび死亡リスポーン毎に 3 種スキルから重複なし 2 種をランダム抽選し、`E` / `R` キーと動的 2 スロット HUD で発動・表示する仕組みを実装（`CombatServer.server.luau`, `CombatClient.client.luau`, `SkillBar.client.luau`）
- **技データ駆動のヒット／ガード／放物線吹っ飛び・浮かし・叩きつけ計算＆ロングジャンプ＆ヒット時スタミナ増減**
  - 各技の `HIT` / `COUNTER_HIT` / `GUARD` テーブルに硬直・やられ・吹っ飛び距離／高さ／滞空フレーム／方角・叩きつけを集約し、スプリント／ドッジ中の水平ロングジャンプおよび攻撃命中時のスタミナ回復／被弾側減少（半分切り上げ）を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `StaminaServer.server.luau`, `CombatNpcAI.luau`, `MovementAnimation.client.luau`）
- **状態フラグ一括クリア関数＆期限ベース自動回収ウォッチドッグ**
  - 割り込み・キャンセル時のフラグ消し漏れによる移動不能を防ぐため、サーバー側の一括クリア関数 `clearAllCombatActionFlags`＋`Heartbeat` 期限自動回収（`+10F` 猶予）と、クライアント側の残留物理拘束・`WalkSpeed=0` 自動回収ガードを実装（`CombatServer.server.luau`, `CombatClient.client.luau`）

### Changed

- **ガンシールド最大弾数 `30` 発化＆クロスヘア調整**
  - `RANGED_COMBAT.MAX_AMMO` を `100 → 30` 発（自動回復 `6F`/発）へ変更し `AmmoBar` を 2 桁表示化。格闘モードのクロスヘアを中央ドットのみにし、射撃・狙撃モードの最大拡散幅を調整（`CombatConfig.luau`, `AmmoBar.client.luau`, `Crosshair.client.luau`）
- **ドッジ `30F` 延長・後方ダッシュ攻撃強化・スタミナ回復待機短縮**
  - ドッジを `30F`・`16` スタッドへ延長しダッシュ攻撃受付も `30F` へ拡大。後方ダッシュ攻撃を「実測移動距離＋`5` スタッド」の動的踏み込み・判定発生（`22F`）までスーパーアーマー（被ダメ `-20%`）・カウンターヒット時に高さ `10`／距離 `6` スタッド仰向け浮かし＆重打撃音へ強化（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `CombatNpcAI.luau`）
  - スタミナ消費後の自然回復待機を `3.0` 秒 → `2.0` 秒へ短縮し、前蹴りリーチ `5.2` スタッド・スラッシュ発生前スーパーアーマー・怯み誘発技硬直中のブレイクショットキャンセル・剣撃／ダッシュからのスキルキャンセル受付 `+5F` 延長を反映（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **敵 AI ロードアウト・練習場撃破回復・立ち上がり振り向き・プレイヤー向き制御一元化**
  - 練習場の敵撃破時 HP `+40` 回復（マップ戦敵はポーション回復のみ）、敵 1 体 1 スキル抽選＆ゲージ色 Torso、ダウン立ち上がり無敵時間中のターゲット振り向きを実装（`CombatServer.server.luau`, `CombatNpcAI.luau`）
  - プレイヤーの通常歩行・スプリント時の向き制御を `CameraController` の `BindToRenderStep` へ一元化し、スプリント中は常に `RunForward` を再生するよう統一（`CameraController.client.luau`, `CombatClient.client.luau`, `MovementAnimation.client.luau`）

### Fixed

- **戦闘・物理・マップ敵の不具合修正**
  - 3 連撃 2 発目ヒット後前ダッシュ時の相手乗り上げ防止、後方ダッシュ攻撃浮かし時の攻撃側跳ね上がり防止（上昇中ペア非衝突＆地上踏み込み Y 速度クランプ）、斬撃効果音の発音タイミング同期を修正（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - 3 レーンマップ敵の雛形複製時に `AlignOrientation` が二重化して横向き歩行になる不具合を修正し、`ModelStreamingMode = Atomic` を適用。スキル入力の変数名誤記（`localPlayer`）およびマップイベント音声 ID を修正（`ThreeLaneMatchServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`, `CombatConfig.luau`）

## [0.10.0] - 2026-12-25

### Added

- **射撃戦闘モード（フルオート・拡散・反動・残弾自動回復・実体弾）＆残弾 HUD**
  - 腰撃ち（`range`）／狙撃（`sniper`）モード時のフルオート連射（`6F` 間隔・600 RPM・最大残弾 `100` 発・未射撃 `120F` 後から `3F`/発で全回復 `300F`＝5 秒、`melee` 滞在中は自動回復停止）およびスイープ Raycast 実体弾（`360 studs/sec`・ダメージ `7〜9`・ヘッドショット `1.5` 倍・`80〜180` スタッド距離減衰・正面盾ガード完全防御・ドッジ無敵有効）を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - 射撃・狙撃モード用の 2 層 9 パーツ動的拡散クロスヘア（`Crosshair.client.luau`）、自動復帰なしのカメラ反動（`CameraConfig.luau`, `CameraController.client.luau`）、および 100 発対応のプログレスバー付き残弾 HUD（`AmmoBar.client.luau`）を追加
- **格闘専用スキル「スラッシュ（`E` キー）」＆スキルクールタイム HUD**
  - `melee` モード限定で発動する高速突進斬り（`20F` 溜め `0.40x` → `24` スタッド高速突進 `120 studs/sec`・`1.0x`・ダメージ `40`・`FaceCrumple` ひるみ付与・CT `900F`＝15 秒・ヒット／ガード接触時の突進即時停止・対象剣撃のヒット後および通常ガード弾かれ後のスキルキャンセル対応）を実装し、`animations/スラッシュ.rbxm`（`rbxassetid://81515148249618`）およびスキルバー HUD（`SkillBar.client.luau`）を追加（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `SkillBar.client.luau`）
- **練習用 NPC「喰らいガード」の追加**
  - 通常時は待機し、近接被弾または銃弾被弾を受けると最短で盾ガードを試み、`120F`（2 秒）後にガードを解除する練習用ダミー「喰らいガード」（`HitGuardDummy = true`）を追加（`CombatServer.server.luau`）
- **「敵（`IsCombatNPC`）」へのプレイヤー同等アクション追加・対射撃 5 戦術・紫 Torso 遠距離型個体**
  - 敵 AI に「スラッシュ（CT `900F`・ヒット／弾かれキャンセル含む）」「ジャンプ斬り」「ガンシールド構え＆連射（命中率約 `30%`・上半身ピッチ追従）」を追加（`CombatConfig.luau`, `CombatNpcAI.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - プレイヤーが射撃モードになった際、「ガード接近」「被弾覚悟スプリント→スラッシュ」「被弾覚悟スプリント→ダッシュ攻撃」「ガンシールド構え射撃」「従来行動」の 5 戦術を `180F〜300F` ごとにランダム切替する対射撃アルゴリズムを実装
  - フィールド上に「敵」が 2 体以上いる状態で倒れて復活する毎に `1/5`（20%）の確率で出現する紫 Torso の遠距離型「敵」（`20〜30` スタッド維持＋射撃／盾ガード使い分け・`9` スタッド以内へ接近されたら格闘モードへ切替、`14` スタッド以遠で遠距離型へ復帰）を実装
- **吹っ飛びダウン〜立ち上がり完了までの完全無敵化**
  - ブレイクショットや背面自動追撃による吹っ飛びダウン（`Blowback` / `BlowbackProne`）発生から行動可能になる硬直終了（`87F`）まで、スラッシュ・ブレイクショット・銃撃を含む全攻撃を無効化する立ち上がり無敵と淡い白ハイライト表示を実装（`CombatServer.server.luau`, `CombatClient.client.luau`）
- **地形追従 範囲攻撃（AoE）予兆エフェクト共通モジュール（円・扇型・矩形）**
  - ローポリ地形の傾斜・起伏に吸着するハイブリッド AoE 予兆モジュール `GroundAoeTelegraph.luau`（円・扇型 4 方向塗り・矩形 3 方向塗り・`forCaster`・出現時 1 回 Raycast・形状別オブジェクトプール・単一 `RenderStepped` 更新）、サーバー一斉配信モジュール `GroundAoeServer.luau`、およびクライアント受信連携を追加（`GroundAoeTelegraph.luau`, `GroundAoeServer.luau`, `CombatClient.client.luau`）

### Changed

- **スラッシュのヒットキャンセル解禁タイミング調整＆先行入力予約**
  - 対象剣撃の通常ヒットからスラッシュが確定連続ヒットしないよう、キャンセル解禁を `Slash1`/`Slash2` は `CANCEL_TIME`（`21F` / `20F`）、`DashThrust` は `+14F`、`Large` 剣撃は `+18F` へ遅延させ、2 段目通常ヒット→スラッシュを最速ガードでジャストガード可能（`+3F`）に調整（通常ガード弾かれ時は `0F` 即時維持・解禁待ち中の `E` 先行入力予約対応）（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **ガード後の双方硬直 `+15F` 延長＆敵の弾かれ後 50% 非ガード分岐**
  - ガード後の反撃反応猶予を広げるため、通常ガード（防御 `25F`／攻撃 `48F`）、ジャストガード（防御 `35F`／攻撃 `68F`）、スラッシュ通常ガード（攻撃 `30F`）の硬直を双方 `+15F` 延長（有利フレーム差は維持）（`CombatConfig.luau`）
  - 「敵」の剣撃がプレイヤーにガードされた硬直明けに、`50%` の確率でガードを `45F` 封印してノーガード様子見（`25%`）または剣撃暴れ（1〜2 連撃、`25%`）を行うよう調整（`CombatConfig.luau`, `CombatNpcAI.luau`）
- **「敵」増殖条件を 1 回無傷撃破へ復元**
  - `NO_DAMAGE_DEATHS_TO_MULTIPLY` を `2 → 1` へ変更し、1 回のノーダメージ撃破で増員するよう復元（`CombatConfig.luau`, `CombatServer.server.luau`）

## [0.9.0] - 2026-12-23

### Added

- **ガンシールド構えアニメーション（`GunShieldStance`）＆腰撃ち／狙撃カメラモード連動**
  - 左手を前に出して盾の表面を上向き・2 連銃口を正面水平に構え、右手で盾の中間あたりを支えるループアニメーション **`GunShieldStance`**（`rbxassetid://113345081295614`・`animations/GunShieldStance.rbxm`・`Priority = Action2`・両脚ウェイト `0` で 8 方向歩行と合成可能）を作成・追加（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - マウスホイールを手前に回して格闘モード（`melee`）から腰撃ちモード（`range`・右クリックズーム `sniper` 含む）へ切り替えたときに自動で構えアニメーションを再生し、構え中は盾との干渉を防ぐため右手の剣（`EquippedMedievalSword`）を一時的に非表示（解除・死亡時に再表示）とする同期処理を実装
- **ガンシールド構え時のカメラ上下角（Pitch）連動上半身傾き＆マルチプレイ同期**
  - 腰撃ち／狙撃のガンシールド構え中、カメラの上下角に合わせて股関節支点（`WAIST_PIVOT_Y = -1.0`）で `RootJoint`・`Neck` を滑らかに傾け（上向き最大 `50°`・下向き最大 `55°`）、`Left Hip` / `Right Hip` へ逆回転を掛けて両脚を地面に真っ直ぐ保ったまま上半身とガンシールドを一体でのけぞらせ／下向きにできる処理を実装（`CombatConfig.luau`, `CombatClient.client.luau`）
  - `4F` 間隔の軽量属性同期（`IsGunShieldStance` / `GunShieldAimPitch`）により、他プレイヤー視点からも上下の傾きが見えるよう実装（`CombatServer.server.luau`, `CombatClient.client.luau`）

### Changed

- **スナイパーモード（`sniper`）時の歩行スピードおよび歩行モーション速度を盾ガード時と同速へ変更**
  - スナイパーモード中の移動速度を盾ガード時と同じ `GUARD_SPEED_MULTIPLIER`（`0.5` 倍・`6.4 studs/sec`）へ変更し、スプリント開始抑止・自動解除およびサーバー側速度管理（`SniperAimStart` / `SniperAimEnd`）を統一（`CombatServer.server.luau`, `CombatClient.client.luau`）
  - スナイパーモード歩行中の 8 方向歩行アニメーション再生速度も `GUARD_SPEED_MULTIPLIER`（`0.5` 倍）へ補正し、移動速度と足運びが一致するよう調整（`MovementAnimation.client.luau`）

### Fixed

- **ブレイクショットをひるみ後半（`55F〜90F`）に当てても吹っ飛びが発生しない不具合を修正**
  - ひるみ終了直後の通信遅延猶予 `6F`（`BREAK_SHOT_HEARTBREAK_GRACE_FRAMES`）を追加し、終了間際のブレイクショット入力がサーバー側でサイレント棄却されないよう修正（`CombatServer.server.luau`）
  - ブレイクショット成立直後に対象（プレイヤー／`CombatNpcAI`／`AutoGuardDummy`）の硬直を `ACTIVE_END`（`44F`）まで延長保持（`extendTargetStunForBreakShot` / `HoldStunForBreakShot`）し、発動側へ吹っ飛び以外で中断されないスーパーアーマーを付与（`CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）
  - 吹っ飛び（`Blowback` / `BlowbackProne`）発生時は再生中の全トラックを `Stop(0)`・`fadeTime = 0` で最優先割り込み再生し、NPC 被弾時は `AlignOrientation` を吹っ飛び姿勢へ同期するよう修正（`CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）

## [0.8.0] - 2026-12-22

### Added

- **背後攻撃による「よろけ（2 歩千鳥足）」＆自動追撃（永久コンボ防止）**
  - 背後左右 `60°` 以内（後方 `120°`）から通常剣撃・ダッシュ攻撃を受けたときに発生する新規やられ状態 **「よろけ（`Stagger`）」**（`50F`・硬直 `46F`・左→右へ 2 歩蛇行しながら `4.5` スタッドふらつく千鳥足移動・`STAGGER!` 表示）を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - 背面ヒットで相手を「よろけ」にした際、永久よろけコンボを防ぐため攻撃側（プレイヤー・敵 NPC 双方）が `6F` 後に自動で素早くバックダッシュ攻撃モーション（`回転斬り上げ`・`1.45x` 速・ダメージ `30`・吹っ飛び属性）で追尾追撃し相手を吹き飛ばす `BACK_FOLLOWUP` を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）
- **吹っ飛び属性の正面（仰向け）／背面（うつ伏せ）分岐**
  - 吹っ飛び属性（`REACTION = "Blowback"`：ブレイクショット・背面自動追撃）を正面（背面以外）で受けると仰向け吹っ飛び（`HitReact_Blowback`）、背面で受けるとうつ伏せ吹っ飛び（`HitReact_BlowbackProne`・`93F`・硬直 `87F`・`12` スタッド直線吹き飛び）へ自動分岐するよう統一（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **ジャンプ斬り＆ジャンプ下降中の着地 3 連斬り 3 発目**
  - ジャンプ上昇中の左クリックで通常ジャンプ軌道のまま最高高度（頂点）から **`ジャンプ斬り`**（`90F`・`AIR_PLAYBACK_SPEED = 3.0`・ホールド位置 `48F`）を発動し、攻撃側 HRP が相手頭部高さ付近（`14F`）に来たタイミングから着地後 `6F` まで判定を継続する空中攻撃を実装（未着地時は `48F` ポーズ固定で落下＆判定継続・ダメージ `30`・ガード可・着地硬直 `16F` でヒット時攻撃側有利）（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`, `MovementAnimation.client.luau`）
  - ジャンプ下降中の左クリックで着地直後に 3 連斬りの 3 発目（`Slash3`：`回転水平斬り`）を発動する `LandingSlash3` を実装
- **ジャストガード未パリィ後の `20F` 斬り固定ウィンドウ**
  - ジャストガード成功後にパリィへ派生しなかった場合、防御側硬直（`20F`）終了後から `20F` 間（成立から `40F` まで）は右クリック押下状態に関わらず左クリックでガードを自動解除して斬り（`Slash`）が発動する `JUST_GUARD_FORCE_SLASH_WINDOW = 20` を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **アニメーションアセット追加**
  - `animations/よろけ.rbxm`（`rbxassetid://138082713723379`）、`animations/HitReact_BlowbackProne.rbxm`（`rbxassetid://73660772197365`）、`animations/ジャンプ斬り.rbxm`（`rbxassetid://87204580852517`）を追加

### Changed

- **従来のブレイクショット対象「よろけ」を「ひるみ」へ名称変更**
  - 蹴り・パリィヒットで発生するブレイクショット可能状態（`FaceCrumple` / `90F` ハートブレイク）の名称・コメント・関連関数名を「ひるみ」へ統一（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）
- **ジャストガード双方硬直 `+10F` 延長＆パリィ命中表示追加**
  - ジャストガード成立時のみ防御側硬直を `10F → 20F`（`JUST_GUARD_DEFENDER_EXTRA_STUN = 10`）、攻撃側硬直を `43F → 53F`（ヒットストップ `10F`＋弾かれ `43F`）へ延長（通常ガードは変更なし）（`CombatConfig.luau`, `CombatServer.server.luau`）
  - パリィ命中時に専用の `PARRY! -10` ポップアップおよび金白色ハイライトを表示するよう追加（`CombatServer.server.luau`, `CombatClient.client.luau`）
- **通常蹴り（`FrontKick`）の発生 `25F` 化および後隙 `+10F` 延長**
  - `FrontKick` アニメーションの溜めを延長（全長 `34F → 51F`・`rbxassetid://118714307877423`・`animations/FrontKick.rbxm` 更新）し、当たり判定を `ACTIVE_START = 25`・`ACTIVE_END = 37`、`LUNGE_START_DELAY = 20`、追加後隙を `EXTRA_RECOVERY = 17`（全体硬直 `68F`）へ調整（`CombatConfig.luau`）

### Fixed

- **ジャンプ斬り背面自動追撃後に攻撃判定が消失する不具合を修正**
  - `schedulePlayerBackFollowup` で `isJumpSlashing` / `IsJumpSlashing` が解除されないまま `attackToken` が更新され、以降の全攻撃がサーバー側で拒否されていた不具合を修正（`CombatServer.server.luau`, `CombatClient.client.luau`）
- **ジャストガード直後に直前被弾硬直の同期遅延でパリィが誤拒否される不具合を修正**
  - `GuardBlocked` 受信時に `localStunnedUntil = 0` を即時クリアし、`canExecuteLocalParry` が遅延した `IsStunned` 属性でパリィを弾かないように修正（`CombatClient.client.luau`）

## [0.7.2] - 2026-12-21

### Changed

- **ジャストガード時の攻撃側弾かれ演出を `10F` 振りかぶりヒットストップ化**
  - ジャストガードされた側の総硬直（`43F`）は変えず、増加分 `10F` を攻撃モーションの振りかぶりヒットストップ（`4F` 逆再生 `-0.35x` ＋ `6F` 停止 `0x`）に割り当て、その後通常の弾かれモーション `33F`（`HitReact_Small`＋押し戻し）へ遷移するよう変更（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）
  - パリィ等の追撃を受けた際はヒットストップをトークン管理で即時中断し、プレイヤー・NPC 双方へ適用

### Fixed

- **ダッシュ攻撃およびダッシュキャンセル後にジャンプ不能になる不具合を修正**
  - `executeLocalDashAttack` および剣撃からのダッシュキャンセル時に `stopActiveLunge(true)` を先行呼び出しした際、元のジャンプ有効状態（`Enum.HumanoidStateType.Jumping`）が失われてリスポーンまでジャンプ不可になっていた問題を、`savedJumpEnabledBeforeLunge` による退避・復元処理で修正（`CombatClient.client.luau`）

## [0.7.1] - 2026-12-20

### Added

- **シールド＋ 2 連装フリントロック銃融合モデル（ガンシールド）**
  - デフォルメ・超ローポリ（`990` 三角形・1 パーツ一体型）のガンシールドメッシュを新規作成し、`ReplicatedStorage/Equipment/MedievalShield.rbxm` を追加
  - 銃身の太さを約 1.5 倍にし、2 本の銃身の間に銃口 1 本分程度の隙間を設けて盾下端の左右からコンパクトに銃口が突き出すシルエットへ調整
  - 盾プレート表面を亀の甲羅のように中央へ軽く隆起させ、左右の縁が腕側へ緩やかに湾曲する凸曲面加工を適用（`MeshId: rbxassetid://124966658927113` / `TextureID: rbxassetid://100500411012672`）

### Changed

- **ゲーム内のすべての盾を新ガンシールドへ置き換え**
  - 盾本体を縦横 1.2 倍（全体サイズ `2.02 × 2.70 × 1.02` スタッド）へ調整し、`GripAttachment` / `ShieldMotor6D.C1` の向き（Y 軸 `180°`）・位置を補正して、`ReplicatedStorage.Equipment.MedievalShield` および `Workspace` 全 4 体（`敵`・`ガードのみ`・`アニメーション再生`・`NPC_3連撃`）の盾を差し替え

## [0.7.0] - 2026-12-20

### Added

- **方向別ダッシュ攻撃＆ 3 連撃／ガード弾かれダッシュキャンセル**
  - ドッジ（ダッシュ）中に左クリックで転換時の無敵を即解除して発動する方向別ダッシュ攻撃を実装（前方: `突き` `6.0` スタッド前進・`44F`・ダメージ `20`／左右: `回転足払い` `12.0` スタッド前進・`42F`・ダメージ `25`／後方: `回転斬り上げ` `10.0` スタッド前進・`46F`・ダメージ `30`）（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - 通常 3 連撃の攻撃判定開始〜判定終了後 `5F`（およびガード弾かれ直後 `5F`）のダッシュキャンセルを実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **ジャストガード（`5F` 受付・発光・硬直延長）＆ パリィ（`5F` 反撃・ガード不能・よろけ）**
  - 非ガードからガード移行後 `5F` 以内に技を防ぐと **ジャストガード** が発動し、ガード側が金白色で軽く発光（`18F`）・高めの金属音＋`JUST GUARD!` 表示、攻撃側の弾かれ硬直を通常 `33F` から `+10F`（計 `43F`）へ延長かつダッシュキャンセル不可とする仕様を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）
  - 3 連撃の 2 発目通常ヒット硬直（`Medium.STUN_DURATION`）を `31F`（持続後半ヒット時も `37F` 基準へ補正）に調整し、最速 3 撃目（`40F`）に対する硬直明け最速ガードが確実に `5F` 以内のジャストガードになるよう調整（2 発目カウンターヒット `41F` からの 3 撃目連続ヒットは維持）
  - ジャストガード成功後 `5F` 以内の左クリックでガード硬直・ガード状態を即キャンセルして発動する **パリィ**（`パリィ` `rbxassetid://88199350799690` / `1.5x` 約 `51F` / 判定 `11F〜24F` / ダメージ `10` / ガード不能 / よろけ `90F` ハートブレイク付与 / 剣撃モーション中にもヒット可能）を実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`, `MovementAnimation.client.luau`）
- **ブレイクショットの画面暗転＆ `10°` 傾き解除ライン・かすめ発動システム**
  - 射程内（`8.0` スタッド以内）の相手によろけが発生している間、画面全体を暗転（フェードイン `5F`／フェードアウト `8F`）し、中央クロスヘアから時計回り `10°` 傾けたラインのみ暗転解除する UI（`BreakShotOverlayGui`）を実装（`CombatConfig.luau`, `CombatClient.client.luau`）
  - 暗転解除ライン幅のハードコードを廃止し、Player／Character のステータス Attribute（`BreakShotSlitWidthScale` / `BreakShotSlitWidthPx`）から見た目と判定幅を動的に変更可能に
  - `10°` 解除ラインがハートをかすめた（重なり／素早い横切り通過）後にハートが白→赤へ切り替わり、通り過ぎた後や重ねた状態でも左クリックでブレイクショットが発動するかすめ判定および蹴り・パリィ硬直中の先行入力予約を実装
- **戦闘 NPC（`敵`）のプレイヤーアクション全対応**
  - `敵` NPC が `回転蹴り`・`飛び回し蹴り`・`ブレイクショット`・4 方向ドッジ（スタミナ／バーンアウト管理含む）・方向別ダッシュ攻撃・剣撃／弾かれダッシュキャンセル・ジャストガード後パリィ・8 方向歩行＆スプリント接近を使用できるよう拡張（`CombatConfig.luau`, `CombatNpcAI.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
- **アニメーションアセット追加**
  - `animations/回転蹴り.rbxm`, `animations/ジャンプ蹴り.rbxm`, `animations/回転足払い.rbxm`, `animations/突き.rbxm`, `animations/回転斬り上げ.rbxm`, `animations/パリィ.rbxm` を追加

### Changed

- **全戦闘スクリプトの 60F 整数フレーム管理化**
  - `CombatConfig.FRAME_RATE = 60` を基準に、技・アクション・当たり判定・硬直・ガード・フェード・クールダウン・AI 待機などの時間設定を秒から整数フレームへ統一し、`フレーム数 / FRAME_RATE`（再生速度倍率ありは `FRAME_RATE * speed`）で計算するよう全面改修（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`, `MovementAnimation.client.luau`）
- **モーション差し替え・名称変更**
  - 3 連撃の 3 段目（`Slash3`）を新 `回転水平斬り`（`rbxassetid://119427418420578` / `42F` / 判定 `20F〜27F`）へ差し替え、`animations/回転水平斬り.rbxm` を更新
  - 旧 `Mma Kick_R6_Custom` を `回転蹴り`、旧 `Kicking_R6_Custom` を `ジャンプ蹴り`、旧 `回転水平斬り` を `回転足払い` へ改称
- **ドッジ（ダッシュ）の操作拡張**
  - `Q` キー（`Enum.KeyCode.Q`）でもドッジ発動・ダッシュキャンセル・長押しスプリントを行えるように対応し、方向キー無入力時のドッジ方向を前方から後方（`Backward`）へ変更（`CombatClient.client.luau`）
- **3 連撃・蹴り派生のディレイ入力禁止**
  - `COMBO_RESET_WINDOW = 0`・`COMBO_BUFFER_RATIO = 0.20`（1 撃目 `15F` / 2 撃目 `14F` 受付）とし、`CANCEL_TIME` 到達前の先行入力のみ次段（剣連撃・回転蹴り・飛び回し蹴り）へ繋がり、遅延入力での連撃継続を不可に変更（`CombatConfig.luau`, `CombatClient.client.luau`, `CombatServer.server.luau`）
- **`敵` NPC の増殖条件変更**
  - プレイヤーにダメージを与えられずに死亡した際の増殖条件を「1 回」から「2 回連続（`NO_DAMAGE_DEATHS_TO_MULTIPLY = 2`）」へ変更（`CombatConfig.luau`, `CombatServer.server.luau`）

### Removed

- `animations/Mma Kick_R6_Custom.rbxm`（`animations/回転蹴り.rbxm` への改称・置換のため削除）

## [0.6.0] - 2026-12-19

### Added

- **カスタムカメラ・クロスヘア・スタミナ＆バーンアウトシステム**
  - `melee` / `range` / `sniper` の 3 モード対応カスタムカメラ（`CameraConfig.luau`, `CameraController.client.luau`）および画面中央ベクタークロスヘア（`Crosshair.client.luau`）を追加
  - `melee` カメラで通常歩行・ガード移動は 1:1 追従し、ドッジ／スプリント中のみデッドゾーン遅延追従・終了時に緩やかにデフォルト視点へ復帰する追従仕様を実装
  - サーバー／クライアント連携のスタミナ・バーンアウト・スプリント管理（`StaminaServer.server.luau`, `StaminaManager.luau`, `StaminaBar.client.luau`）を追加
- **カメラ基準の 8 方向移動・走行・ジャンプアニメーション切り替え**
  - `StarterPlayer/StarterPlayerScripts/MovementAnimation.client.luau` および `CombatConfig.MOVEMENT_ANIMATIONS` を追加し、既存シフトロック・速度・戦闘アクション制御を維持したまま移動角度に応じた 8 方向歩行・走行・ジャンプモーションを自動切り替え
  - ガード歩行時は移動速度に合わせて再生速度を半減、走行モーションは 90%（`1.62`）・走行移動速度は 110%（`21.12`）に調整
- **ハートブレイク（よろけ 1.5 秒）＆ ブレイクショット（回転袈裟斬り）＆ ふっとび（`HitReact_Blowback`）**
  - 蹴りヒットによるよろけ発生時にサーバー権威の `IsHeartbreak`（1.5 秒）を付与し、相手の心臓位置（左胸 `Torso` 追従）に白枠・赤中身のハートエフェクトを表示（クロスヘア照準一致時に強調表示）（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - ハートブレイク中のハート（8 スタッド以内）へクロスヘア中心を合わせて左クリックで発動する **ブレイクショット**（`回転袈裟斬り` `rbxassetid://107554826494893` / 判定 `0.58s〜0.74s` / ダメージ `100` / ガード不能＆ドッジ無敵貫通）を実装
  - ブレイクショット専用の仰向け吹き飛びモーション **`HitReact_Blowback`**（`rbxassetid://75380648565057`、攻撃側→被弾側 `HumanoidRootPart` 直線方向へ 12 スタッド）を追加
  - `animations/回転袈裟斬り.rbxm` および `animations/HitReact_Blowback.rbxm` を追加
- **練習用キャラクター `NPC_3連撃`（`CounterCombo3Dummy`）**
  - 攻撃を当てると被弾硬直明けに 1 回だけ 3 連撃を返し、自分の攻撃をガードされた際は弾かれ硬直明けに 0.5 秒ガードし、そのガード成功時に 3 連撃で反撃する練習用 NPC モードを実装（`CombatNpcAI.luau`, `CombatServer.server.luau`）

### Changed

- **全キャラクターの最大 HP を 200 に引き上げ**
  - `CombatConfig.DEFAULT_MAX_HEALTH = 200` を追加し、プレイヤー（ログイン・リスポーン時）および全 NPC／ダミーの最大 HP・初期 HP を `100 → 200` に統一（`CombatConfig.luau`, `CombatServer.server.luau`, `LoginSpawnServer.server.luau`）
- **ダメージ値・3 撃目発生・蹴り後隙のバランス調整**
  - コンボ 1 撃目 `10`・2 撃目 `20`・3 撃目 `50`・蹴り全般 `10` に変更（`CombatConfig.luau`）
  - 3 撃目（`Slash3`）の攻撃判定を `0.38s〜0.60s`、2 撃目カウンター硬直を `0.68s` に調整し、2 撃目ノーマルヒット時はどの持続フレームでも 3 撃目がガード可能・2 撃目カウンターヒット時は 3 撃目連続ヒットとなるよう改善
  - 全 3 種の蹴り（前蹴り・MMA キック・飛び回し蹴り）に後隙延長 `EXTRA_RECOVERY = 0.12` 秒を追加（`CombatConfig.luau`, `CombatClient.client.luau`）
- **よろけ 1.5 秒ルール・よろけ中蹴り扱い・継続ガード即時移行**
  - よろけ（`FaceCrumple`）の完全硬直を `1.50s` に統一し、1.5 秒以内の追撃（蹴り含む）はよろけを解除してノーマルヒット扱い（`Small` 等で硬直上書き）に変更。1.5 秒経過後は入力がなければそのまま倒れ、移動・ガード等の入力でキャンセル可能に（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatNpcAI.luau`, `CombatClient.client.luau`）
  - 被弾・よろけ・ガード硬直・ドッジ・剣撃・蹴りのすべての硬直解除フレームで、右クリック継続入力中なら遅延ゼロで即座にガードへ移行するよう統一
- **敵 NPC ＆ `ガードのみ` の防御行動強化**
  - `敵` NPC がプレイヤーの 3 撃目剣撃に対して 80% の確率でガードを試みるように拡張（`CombatConfig.luau`, `CombatNpcAI.luau`, `CombatServer.server.luau`）
  - `ガードのみ`（`AutoGuardDummy`）が通常の戦闘ガードルールに従いつつ最寄りプレイヤー方向へ振り向いて常時ガードを試み、硬直解除と同時に即ガード復帰するよう改善（`CombatServer.server.luau`）
- **Luau コーディング規約への統一とコメント同期**
  - 全スクリプトの宣言順序（サービス → モジュール → 親オブジェクト → 定数 → 型定義・ファイル内変数）およびコメントを実装と一致するよう整理

### Removed

- `StarterPlayer/StarterPlayerScripts/AlwaysShiftLockClient.client.luau`（`CameraController.client.luau` へ統合のため削除）

## [0.5.0] - 2026-12-18

### Added

- **剣 2 連撃後からの 3 撃目キック派生「飛び回し蹴り」（`SpinKick`）**
  - 剣 1 撃目→剣 2 撃目のあとに右クリック押下中＋左クリックで `飛び回し蹴り`（`rbxassetid://72156021666551`）へ派生し、3 連撃フィニッシュで終了する仕組みを実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）
  - 再生速度を 250%（`PLAYBACK_SPEED = 2.5`）に設定し、跳躍前の両足接地しゃがみ溜めを実時間 +0.10 秒（元尺 `2.45s` / 実尺 `0.98s`）追加。他の蹴りと同じくダメージ 30・ガード崩し・崩れダウン（顔）・蹴り SFX・剣撃との相性ルール・NPC キック潰し反応に対応
  - `animations/飛び回し蹴り.rbxm` を追加
- **ゲーム開始直後の敵 AI 待機・初回ヒット起動機能**
  - `CombatConfig.NPC_AI_SETTINGS.WAIT_FOR_PLAYER_HIT_TO_START = true` を追加し、ゲームスタート直後は敵がその場で待機し、プレイヤーが攻撃を 1 発ヒットさせてから初めて戦闘 AI が起動するよう実装（一度起動後は復活・増員された敵も即座に行動開始）（`CombatNpcAI.luau`, `CombatServer.server.luau`）
- **アニメーションアセット**
  - `animations/回転水平斬り.rbxm` を追加

### Changed

- **3 連撃目の剣撃モーションを「回転水平斬り」へ差し替え**
  - `COMBO_ATTACKS[3]` を `Slash3_SpinDownRight` から `回転水平斬り`（`rbxassetid://140543421281636` / `0.70s`）へ変更し、既存の攻撃発生（`0.30s〜0.54s`）・前進・トレイル・連撃フレーム条件を維持したままプレイヤーと敵 NPC 双方へ適用（`CombatConfig.luau`）
- **コンボ 2 撃目キック派生「MMA キック」の発生高速化**
  - `Mma Kick_R6_Custom`（`rbxassetid://79750874069174`）の蹴りはじめ予備動作を 0.50 秒短縮し、1.5 倍速再生時の実発生を約 `0.52s → 約 0.19s` へ高速化、`animations/Mma Kick_R6_Custom.rbxm` と `CombatConfig.luau` の当たり判定・踏み込みタイミングを同期更新
- **練習用リグ・NPC の日本語名称対応**
  - `Workspace` 上のアバター 3 体を `アニメーション再生` / `ガードのみ` / `敵` へリネームしたことに合わせ、`CombatServer.server.luau` の `PROTECTED_TRAINING_RIG_NAME` を更新

### Fixed

- `CombatServer.server.luau` の `setGuarding` で右クリック押下時に `comboStep == 2` がリセットされて 3 撃目キック派生（`SpinKick`）のサーバー側当たり判定が起動しなかった不具合を修正

## [0.4.0] - 2026-12-17

### Added

- **シフト＋`WASD` ドッジ（滑走ステップ回避）と 4 方向スタイリッシュモーション**
  - シフトのみ / `W`＋シフト（前方）、`A`＋シフト（左）、`D`＋シフト（右）、`S`＋シフト（後ろ）で **6 スタッド・通常歩行の 2 倍速（32 studs/sec）** の滑走ステップを行うドッジ機能を実装（`CombatConfig.luau`, `CombatClient.client.luau`, `CombatServer.server.luau`）
  - ドッジ開始から **0.50 秒間**、剣撃（打撃）および蹴り（前蹴り・MMA キック）のすべてを無効化するサーバー権威の無敵判定と、シアンハイライトおよび回避成功時の `DODGE!` ポップアップ演出を追加
  - 前後左右 4 方向のスタイリッシュな R6 ドッジモーションを作成・アップロードし、`animations/` に保存
    - `Dodge_Forward`（`rbxassetid://87888590656366` / `animations/Dodge_Forward.rbxm`）
    - `Dodge_Backward`（`rbxassetid://116516114768638` / `animations/Dodge_Backward.rbxm`）
    - `Dodge_Left`（`rbxassetid://132438616504584` / `animations/Dodge_Left.rbxm`）
    - `Dodge_Right`（`rbxassetid://133252285621741` / `animations/Dodge_Right.rbxm`）
- **戦闘 NPC 無傷撃破時の自動増員機能**
  - 戦闘 NPC（`CombatNPC`）がプレイヤーへ 1 ダメージも与えずに倒された場合、2 秒後のリスポーンと同時に戦闘 NPC をさらに 1 体追加スポーンする仕組みを実装（同時存在上限 `MAX_NPC_COUNT = 8`・重なり防止の配置間隔 `EXTRA_NPC_SPAWN_SPACING = 5.0`）（`CombatConfig.luau`, `CombatServer.server.luau`）

### Changed

- **戦闘 NPC の 10〜5 スタッド帯 AI アルゴリズム拡張**
  - 10〜5 スタッドでのランダム移動に「盾を構えない通常速度歩行（`MID_NO_GUARD_CHANCE`）」を混在させるよう変更（`CombatConfig.luau`, `CombatNpcAI.luau`）
  - 10〜5 スタッドから突然 2 連撃（1 撃目→2 撃目）を仕掛け、2 撃目のチェインタイミングで **ヒット時のみ 3 撃目（30%） / 前蹴り（40%） / 後ろへ 3 スタッド後退（30%）** へ分岐する処理を追加（`CombatNpcAI.luau`, `CombatServer.server.luau`）

## [0.3.0] - 2026-12-15

### Added

- **戦闘 NPC（`Workspace.CombatNPC`）と AI アルゴリズム**
  - `CombatAnimationRig` と同一外観の戦闘用 NPC を制御する AI モジュールを追加（`ServerScriptService/CombatNpcAI.luau`, `ReplicatedStorage/CombatConfig.luau`）
  - プレイヤーとの距離に応じた 4 段階の接近・間合い調整アルゴリズムを実装
    - 15 スタッド以遠：ガードせず通常速度でまっすぐ接近
    - 15〜10 スタッド：盾ガードしながら半速でまっすぐ接近
    - 10〜5 スタッド：盾ガードしながら正対し、前後左右にランダム移動しつつじわじわ間合いを詰める
    - 5〜0 スタッド：ガード＋ランダム移動でじわじわ詰めつつ近接戦闘ロジックを実行
  - 近接戦闘ロジックを実装（ガード接近中のプレイヤーのキックを約 1/3 で剣撃コンボで潰す、継続ガードに対して前蹴り、蹴り崩し成功時に 3 連撃まで追撃、プレイヤーの連撃 2 発目被弾後に 50% ガード / 50% 2 連撃、ガード成功後の反撃剣撃）
  - NPC の剣撃に合わせて斬撃トレイル・素振り SFX をクライアント側へ同期再生する仕組みを追加（`CombatServer.server.luau`, `CombatClient.client.luau`）
- **カウンターヒットシステム**
  - 剣撃モーション開始〜攻撃判定終了（`0 .. ACTIVE_END`）の間に相手の剣撃を受けるとカウンターヒット扱いとなり、喰らい硬直時間を延長（`COUNTER_STUN_DURATION`）し、`COUNTER! -30` ポップアップを表示するよう実装（`CombatConfig.luau`, `CombatServer.server.luau`, `CombatClient.client.luau`）

### Changed

- **蹴り技と剣撃の相性ルール**
  - 相手が剣撃モーション開始〜攻撃判定終了までの間は、前蹴り・MMA キックの攻撃判定が発生してもヒットしない（一方的に剣撃に負ける）よう変更（`CombatServer.server.luau`, `CombatNpcAI.luau`）
- **連撃フレームとガード復帰の調整**
  - 1 発目ヒットからの最速 2 発目は連続ヒット、2 発目がノーマルヒットの場合は 3 発目がガード間に合うようにし、2 発目がカウンターヒットの場合は 3 発目も連続ヒットするよう各硬直時間・キャンセルタイミングを調整（`CombatConfig.luau`）
  - 被弾硬直中に右クリックを押しっぱなしにしていた場合、硬直終了フレームで遅延なくガードへ復帰するようサーバー側ガード入力保持処理を追加（`CombatServer.server.luau`, `CombatClient.client.luau`）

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

[Unreleased]: https://github.com/wachaon-roblox/learn-combat/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/wachaon-roblox/learn-combat/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/wachaon-roblox/learn-combat/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/wachaon-roblox/learn-combat/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/wachaon-roblox/learn-combat/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/wachaon-roblox/learn-combat/releases/tag/v0.1.0
