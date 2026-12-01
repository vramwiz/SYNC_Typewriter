# ライセンスと由来

タイプライター演出（SYNC_Typewriter）: Copyright (c) 2026 VRAMの魔術師

ソースコードはGNU General Public License v3.0（GPL-3.0-only）です。全文は [LICENSE](LICENSE) にあります。

## AviUtl ExEdit2 Plugin SDK

- Copyright (c) 2025 Kenkun / MIT License
- 公式配布物として保存した `ThirdParty/SDKReference` のヘッダー・サンプル・履歴に適用します。Delphi用の共通SDKは自作です。
- 全文: [ThirdParty/LICENSE.AviUtl2-SDK.txt](ThirdParty/LICENSE.AviUtl2-SDK.txt)
- 公式配布元: [AviUtlのお部屋](https://spring-fragrance.mints.ne.jp/aviutl/)

## 共通基盤

- **SYNC_AutoWriting**: 直接の参照元。プロジェクト設定、SDK型定義、項目登録、ビルド後イベント、所有権と検証の方針を流用しました。自動筆記の描画・解析・学習・筆順UIは含めません。
- **SYNC_WeatherFX / SYNC_AquaFX / SYNC_ParticleFX / SYNC_Mine / SYNC_PhotoShot / SYNC_Nicomea**: 参照元を経由した共通基盤とビルド設定の由来。
- **Syncroh2 / SYNC_Lyrics**: `PluginFilterTable.pas` の登録基盤の由来。
- **Aul2AudioFilter**: 対象エフェクトの通常項目へ設定を反映する方式の由来。

配布ZIP作成処理はSYNC_AutoWritingの形式を参考にし、SYNC_Typewriter用の本体・説明書・ライセンスを梱包します。

## MP3デコーダー

- 直接の参照元は `SYNC_RhythmShooter/Source/Shared/Audio/MP3Decoder`。
- minimp3のDelphi移植（`gustavoeenriquez/delphi-libraries`、commit `849dbaf1892486a6dc5f1ebb555c949a6c4dd4d9`）をRhythmShooter側で修正したものです。CoreはCC0-1.0、出典・原典・ライセンスを `ThirdParty/MP3Decoder` に保存しています。
- 参照元のMP3Decoderラッパーについては [MITライセンス](ThirdParty/MP3Decoder/LICENSE.SYNC_RhythmShooter.txt) も同梱します。
- 本プロジェクトではメモリストリーム入力を追加し、未使用の代入2か所を除去しました。復号方式は変更していません。詳細は [変更記録](ThirdParty/MP3Decoder/TYPEWRITER_CHANGES.md)。
- 上流: [minimp3](https://github.com/lieff/minimp3)、[CC0ライセンス](https://github.com/lieff/minimp3/blob/master/LICENSE)。

## フォント設定のUI部品

独自横型スライダー、ダークコンボ、暗色テーマの補助コードは同階層のSYNC_Graphからコピーしました。スライダーはMapRaku由来の部品です。出典・元のハッシュ・本プロジェクトでの変更は、ソース内のThirdParty/UIControlsに記録しています。

Windows Modern DarkはDelphi付属のVCLスタイルをAUF2へ内蔵して使用します。

## 効果音素材

`Sounds/typewriter_key.mp3` と `Sounds/typewriter_return.mp3` はユーザーが専用AIで作成・提供した効果音です。元ファイルを保持し、使用区間の抽出と短い端点フェードをPCM上で行います。これらの音声素材をMP3デコーダーのCC0素材と扱うことはしません。

機械の図形は本プロジェクトのコードで描画します。サンプルGIF・画像・音声は実際のAUF2出力から生成します。

Delphi RTL/VCLとWindows GDIを使用します。AviUtl2本体・Delphi開発環境・フォントファイルは同梱しません。
