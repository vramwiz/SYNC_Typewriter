# SYNC_Typewriter 作業ノート

## 前提

- プロジェクト: `D:\DelphiProg\MyApp\SYNC_Typewriter`。日本語名「タイプライター演出」、グループ「SYNC」。
- 直接の参照元: `D:\DelphiProg\MyApp\SYNC_AutoWriting`。SDK型、項目登録、ビルド設定、所有権・例外・文字コード・検証上の注意を流用した。自動筆記の解析・学習・UI・Git履歴・IDE個人設定・AUP2はコピーしない。
- 仕様: `docs/SPECIFICATION.md`。実装・検証: `docs/IMPLEMENTATION.md`。操作: `README.md`。
- 現在の開発版v0.2.0。正式初版はv1.0.0から。コピー元setupの公開履歴を引き継がない。
- ユーザー指示により `setup` の5ファイル（ZIPを含む）をバイト単位でそのままコピーした。WeatherFX名・ハッシュ・公開履歴が残るが、変更・実行・公開しない。

## ビルド

Delphi 37.0 / Win64 / VCL。既存の1つのDPROJからDebug・Releaseを構築する。

```powershell
New-Item -ItemType Directory -Path Win64\LatestVerification -Force | Out-Null
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Typewriter.dproj /t:Rebuild /p:Config=Debug /p:Platform=Win64 /fl /flp:"logfile=Win64\LatestVerification\DebugBuild.log;verbosity=normal;encoding=UTF-8"'
.\Tests\run_tests.ps1 -OutputDirectory (Join-Path $PWD 'Win64\LatestVerification\DebugImages')
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Typewriter.dproj /t:Rebuild /p:Config=Release /p:Platform=Win64 /fl /flp:"logfile=Win64\LatestVerification\ReleaseBuild.log;verbosity=normal;encoding=UTF-8"'
.\Tests\run_tests.ps1 -OutputDirectory (Join-Path $PWD 'Win64\LatestVerification\ReleaseImages') -Demo
```

- **出力先は両構成とも `C:\ProgramData\aviutl2\Plugin\SYNC_Typewriter\`**。参照元のAutoWritingフォルダーには出力しない。
- DLLを同名AUF2へコピーし、成功後DLLを削除する。ReleaseはRSMも削除する。最後にReleaseを残す。
- ビルド後イベントは参照元と同じ1行の `copy ... && del ...`。条件文の中へ後続コマンドを取り込む連結に変更しない。
- DCU: `Win64/Debug/DCU`・`Win64/Release/DCU`。ログ・画像・音声: `Win64/LatestVerification`。
- デバッガーホストは `D:\aviutl2_v2.1.16\aviutl2.exe`。依頼なく変更しない。
- Windowsのバージョン情報はDPROJの `VerInfo_*` で管理し、MSBuildが `.res` を生成する。手動の同名RC/RESを上書き管理しない。
- 効果音だけは別の `Sounds/Typewriter_Sounds.rc` と `.res` を使う。ビルド前イベントがSounds内でbrcc32を実行し、元MP3をRCDATAとして再生成する。本番DPRでこのRESを取り込む。プロジェクト自身の自動生成RESとは別管理。
- 新規ユニットはDPRの `in` とDPROJの `DCCReference` に登録。検索パスは `Source/Common`、`Source/Lib`、`Source/Lib/FilterTable`、`Source/Plugin/Filter`、`Source/UI`。
- `.pas`・`.dpr`・`.ps1` はUTF-8 BOM付き・CRLF。`setup` のファイルを一括整形の対象にしない。
- プラグインがホストにロードされていて出力できない場合は、一時出力先へのMSBuild上書きで検証し、終了の連絡を受けてから通常位置へ配置する。ホストを勝手に終了しない。

## SDK

- 最低バージョンは2011600（2.1.16）。4エクスポートとフラグ27（VIDEO・AUDIO・FILTER・USERDATA）。
- 公式 `https://spring-fragrance.mints.ne.jp/aviutl/aviutl2_sdk.zip`（2026/11/14版）を確認。参照ヘッダー・サンプル・履歴は `ThirdParty/SDKReference`。互換性のあるプレフィックスだけ参照する。
- 既存SDK定義へ複数行 `text` と音声コールバックの型を追加。`FILTER_PROC_AUDIO.UserData` のオフセットはWin64で72。末尾の新しいaudiobuffer APIは使用しない。
- 構造体のフィールド順・アラインメントを変えない。映像のホスト幅・高さを維持する。

## 責務

- `Typewriter_Types`: 設定、フォントJSON、Unicode入力単位、決定論的なハッシュ。
- `Typewriter_Text`: 半角ルビ・エスケープを本文とルビ範囲へ分離する。全角と不正記法は本文に保持する。
- `Typewriter_Timeline`: 解析した本文の共通印字・改行イベント。最初の文字は印字間隔後、完成時刻は本文文字数×印字間隔＋改行数×改行間隔。ルビと記法は時間・音数へ含めない。
- `Typewriter_Layout`: 本文とルビの2フォントを所有し、親文字への配置・横揃え・幅調整・Yオフセット・行送り・全体範囲・追従焦点を共通計算する。
- `Typewriter_Camera`: 完成時の倍率・移動量に応じた時間、画面座標の補間、ゼロ倍率を含む連続したカメラ評価。
- `Typewriter_Fonts`: Unicode GDIの白黒マスクと文字キャッシュ。DC・フォント・DIBを所有。外部フォントを保存しない。
- `Typewriter_Drawing`: RGBAのsource-over、アンチエイリアス付き図形。
- `Typewriter_Renderer`: 共通文字配置、追従カメラ、拡大切替、印字質感、本体と用紙。機械式の局所機構描画はv0.1.1で削除。
- `Typewriter_SoundBank`: 内蔵MP3の初回復号・打鍵2種と改行1種の抽出・不変PCMのDLL単位共有。
- `Typewriter_Audio`: 2打鍵は印字完了時刻、改行音は改行開始時刻でサンプル区間へ混合。元のステレオを保持。
- `Source/Lib/MP3Decoder`: RhythmShooter由来の純Delphiデコーダー。ストリーム入力の追加と未使用処理2か所の除去のみ。原典・ライセンス・差分はThirdParty/MP3Decoder。
- `Typewriter_FontForm`: メイン・ルビ別フォントの専用UI。共通レンダラーによる静止プレビュー、OK時だけフォントを反映。
- `Typewriter_Parameters`: 標準パラメータ登録、値の複製、対象エフェクトへのフォント設定保存。
- `SYNC_Typewriter_FilterPlugin`: エフェクト単位の映像・音声所有状態と別々のロック、ホスト入出力。
- `Tests/Typewriter_Tests.dpr`: 本番AUF2をロードする検査EXE。IDE・AviUtl2は起動しない。テストのフォントフォームだけ自動開閉する。

## 守ること

- オブジェクトの長さから速度を自動計算しない。毎フレームの乱数や「前回表示文字数」を使わない。
- 視覚の有無と効果音の有無は独立。音量は **0.00～100.00／0.01刻み／初期値50.00**、100.00=1.0倍の線形倍率。2音へ共通適用する。
- 映像・音声は同じタイムライン時刻を使う。音声は開始サンプル位置から直接評価し、OSのPlaySoundなどで再生しない。
- フォント・文章・組版が同じなら文字マスクや配置を再生成しない。X/Y・倍率・速度・音量を配置キーへ混ぜない。
- ホスト所有ポインターを保持しない。フォントUIの編集APIはコールバック中だけ使う。全C境界で例外を捕捉する。
- UIで変更していない通常パラメータや中間点を書き戻さない。フォントの変更がないOKも何も書き込まない。
- 参照元、ユーザーAUP2、他プラグイン、setupを変更しない。IDE・AviUtl2の起動やGit操作・公開は別途依頼時だけ。

## 2026-11-18 初期制作

- 新しいGUIDでSYNC_Typewriterを作成し、プロジェクト名・出力先を変更。setup5ファイルは参照元とSHA-256一致。
- 文字のみ／全体、フォント6項目、印字／改行間隔、追従・完成時ズーム、3種打鍵、かすれ・ずれ、色・透明度を実装。
- 音量追加仕様を反映。2種類の独自合成音を内蔵し、サンプル単位で混合。外部音声素材への依存なし。
- 本番AUF2を使い、時刻境界・逆シーク・完成保持・文字種・音量の線形性・各サンプリング周波数での分割一致・専用UIの6項目反映とキャンセルを検査。
- 設定画面の検査画像でプレビューの上下反転を見つけ、VCLのScanLineの行順を修正した。
- 最終ビルド・ハッシュ・検査数は `docs/IMPLEMENTATION.md` と `Win64/LatestVerification` を参照。実ホストの操作感とFPSは未確認。

## 初期版の最終確認

- Debug／Releaseとも警告0・エラー0、検査成功。動画PNG9枚と打鍵音WAV1本は構成間でSHA-256一致。フォント6項目の保存・キャンセル・変更なしのOKと、映像／音声の同時呼出しも検査した。
- Setup5ファイルのバイト一致、ソース14ファイルのBOM／CRLF、本番11ユニットのDPR／DPROJ登録を確認。
- 作業中のホスト読み込みにより一時的にAUF2がロックされた。Debugは `Win64/Staging/Debug` へMSBuildの出力上書きで検証し、ユーザーの「終了しました」の連絡後、通常位置へReleaseをビルド・検査した。DPROJの通常出力先は変更していない。
- 配置済みReleaseは4,153,856バイト、PEバージョン0.1.0.0。SHA-256: `5167E277B1C4BC07130FBFB37B4207612D0E6572058F9ECE8907150D161978A8`。出力先はAUF2のみ、DLL／RSMなし。
- サンプルの再生成は `Tests/run_tests.ps1 -Demo` の後、Python＋Pillowで `Tests/make_demo.py Win64/LatestVerification/ReleaseImages Sample` を実行する。Pythonは検査用サンプル加工だけに使用し、本体には不要。
- IDE・AviUtl2の起動や画面操作、ユーザーAUP2の変更、Git操作、公開、Setupの配布処理は行っていない。

## v0.1.1 操作性と初期色の修正（2026-11-18）

- ユーザー指示により打鍵演出から「機械式」を削除。文字のみのリボン／タイプバー描画も削除し、「なし／簡易」の2択にした。タイプライター全体表示は維持する。旧数値2を受けた場合は簡易へ丸める。
- 速度は秒であることを確認。0.1→0.2秒で文字速度が半分になるため、印字・改行とも0.001秒刻みに変更。初期値は0.100秒／0.500秒を維持する。印字の最小値は0.001秒。
- 公式SDKのtrack2を追加し、印字のSliderRatioを0.02、改行を0.05にして感度を下げた。設定グループに「速度は秒単位」と明示し、保存済み項目名・値の秒単位は維持した。
- 初期文字色を白RGB(255,255,255)へ変更。専用フォントプレビューの背景も暗くした。既存オブジェクトの保存済み文字色は保持する。
- Debug／Releaseとも警告0・エラー0。本番AUF2で0.101秒の印字・0.202秒の2文字目、1msの下限、track2の64バイトABI・設定刻み・倍率、2択の終端、白色初期値、旧値の簡易への移行を検査した。
- Debug 1,194,063項目／Release 1,194,667項目が成功。動画PNG9枚とWAV1本は構成間でSHA-256一致。今回のログ・検査出力は `Win64/TimingAndDefaults`。
- 配置済みReleaseは4,152,320バイト、PEバージョン0.1.1.0、SHA-256 `278038BAB97E667AFB92FE3F0C3C78BB49499C1D8D65B8EC7B3FF547FB189DB0`。
- SampleのGIF・一覧・音声も現版で更新した。全体表示のサンプルは、明るい用紙で読めるよう文字色を黒へ設定している。Setupは変更していない。

## v0.1.2 完成時の滑らかな全体表示（2026-11-18）

- ユーザーの「拡大率などを考慮してスムーズに」へ対応。拡大切替時間0を「自動」に変更し、倍率比・画面内の移動距離から0.75～4秒の所要時間を決める。正の値は指定秒数。
- `Typewriter_Camera.pas` を追加し、DPR／DPROJの両方へ登録。正の倍率は対数で補間し、画面上の変換全体を同じ割合で補間する。倍率とワールド中心を独立補間したときの揺り戻しを防ぐ。5次補間で開始・終了の速度と加速度をゼロにする。
- 最後の文字の直前の焦点から全体へ移行し、印字完了の瞬間にカメラが1文字分飛ばないようにした。ゼロ倍率・追従OFF・末尾改行・逆シークにも対応する。
- Debug／Releaseとも警告0・エラー0。倍率の25組合せを120段階で検査し、画面内の直線経路・逆行なし・端点一致・逆シーク一致を確認。本番AUF2でも最後の文字／末尾改行の位置連続と自動移行を検査した。
- Debug 1,304,561項目、Release 1,305,165項目が成功。動画PNG14枚とWAV1本は構成間でSHA-256一致。ログ・出力は `Win64/CompletionTransition`。
- 起動中ホストのAUF2ロックを確認し、ユーザーの「終了しました」の連絡後に検証済みReleaseを配置した。4,155,904バイト、PEバージョン0.1.2.0、SHA-256 `05C4090244C68FB10BE373C06AB55EE1FEBCE48061CCA62CF8C4599E9480499C`。
- 本番12ユニットの登録、ソース15ファイルのBOM／CRLF、Setup5ファイルの不変を確認。Sampleを自動移行の現版から再生成した。ホストの画面操作は行っていない。

## v0.1.3 MP3効果音とネイティブデコーダー（2026-11-18）

- ユーザー指定のSYNC_RhythmShooterで純DelphiのMP3Decoderを発見。7ユニットをSource/Lib/MP3Decoderへ流用し、出典・CC0/MITライセンス・比較用原典と変更記録をThirdParty/MP3Decoderへ保存。参照元は変更していない。
- MP3Decoderに借用ストリーム入力を追加し、Coreの未使用代入2か所を削除して警告を解消した。修正前後で提供MP3全体のPCMがSHA-256一致し、復号計算の不変を確認した。
- ユーザー提供のSounds/typewriter_key.mp3（5秒）とtypewriter_return.mp3（3秒）をRCDATAで内蔵。元MP3はバイト単位で保持し、外部デコーダーDLL・一時ファイル・実行時の外部音源を不要にした。
- ユーザーの抽出許可に従い、キーは2745フレーム／15212フレームから各4410フレーム、改行は12088フレームから22050フレームを抽出（元レート44100Hz、ステレオ）。開始0.5ms・終了3msのフェードだけを適用し、正規化しない。
- 初回作成時だけデコードし、DLL所有の不変PCMを共有する。打鍵2種は交互、改行音は改行開始時刻、すべて共通音量を適用。入力音声への加算・左右保持・逆シーク・区間分割の再現性を維持する。
- Debug／Releaseとも警告0・エラー0。Debug 1,401,382項目、Release 1,401,986項目が成功。実AUF2の音声と復号・抽出PCMが全サンプル一致し、音量倍率・音の重なり・44.1/48/96kHzの区間分割・不正MP3の拒否・ストリーム所有権も検査した。
- 動画PNG14枚とWAV4本は構成間でSHA-256一致。動画はv0.1.2の14枚とも一致。ログ・比較・原音SHA・抽出区間・ライブラリ比較はWin64/MP3AudioとThirdParty/MP3Decoder/typewriter-integration.json。
- 配置済みReleaseは6,041,088バイト、PEバージョン0.1.3.0、SHA-256 `0C8A079FEF186E0AA370888422021CCD4E88D844149BEF56804EA5D25E4A7154`。通常の配置先はAUF2だけ。
- 本番20ユニットのDPR/DPROJ登録、対象ソース24ファイルのBOM/CRLFを確認。Setupは初回コピーの保存済みSHA-256と一致。参照元AutoWritingのsetupは別途更新されていたため、現時点の参照元へ追随せず初回コピーを維持した。
- Sample/key_01.wav、key_02.wav、carriage_return.wavで抽出音を確認できる。デモ音声も現版に更新。実ホストでの聴感・音量バランスの受け入れはユーザー確認と区別する。

## v0.2.0 ルビと完成演出（2026-11-18）

- `海(うみ)` は直前の漢字1文字、`[漢字](かんじ)` は複数文字全体のルビとして解析する。全角括弧は通常文字、半角括弧とバックスラッシュはバックスラッシュでエスケープする。不完全・空・入れ子・改行をまたぐ指定は本文に保持する。
- `Typewriter_Text` を映像・音声で共用。ルビと括弧は印字時間や音数へ含めない。ユーザー合意により、一文字ずつ印字する段階でもグループの最初の親文字から読み全体を表示する。
- メイン・ルビのフォント名／サイズ／太字／斜体／字間とメイン行間を専用UIで編集し、従来の本文JSONと互換な形式で保存する。標準項目でルビ表示、Yオフセット、横揃え、幅調整を行う。ルビを含む行送り・全文範囲・追従焦点は新しいLayoutが計算する。
- 完成時演出にスムーズ移行（初期値）／飛び込み縮小を用意し、4方向・完成倍率に対する開始倍率（初期4倍）を指定可能にした。切替時間を共用し、最後の印字を短く保持してから画面外の全文を縮小して入れる。用紙・本体を含む場合も画面外から開始する。
- Debug／Releaseとも警告0・エラー0。検査はDebug 1,401,882項目、Release 1,402,786項目成功。ルビ記法・エスケープ・不正入力、本文とルビの配置、字体の独立保存・キャンセル、本文のみとの音声一致、逆シーク、4方向の開始位置と最終位置を確認した。
- 画像22枚と音声4本がDebug/Release間でSHA-256一致。ルビなしの旧版画像14枚と音声4本もv0.1.3から一致。デモはルビ付き文章へ変更したため、デモ音声だけは新しい本文の時刻となる。
- 検証済みReleaseを通常位置へ配置し、ハッシュ一致を確認。6,142,464バイト、PEバージョン0.2.0.0、SHA-256 `4C7820B7787DB8DB822A1AE1DB6FCB184B0D2AA443117E29821C296F5FCF088A`。本番22ユニット・対象ソース26ファイルの登録とBOM/CRLF、Setup5ファイルとMP3原本2本の不変を確認した。
- 証跡はWin64/RubyAndEffects。最新のVerificationSummary／ReleaseArtifactはWin64/LatestVerificationへ反映。Sample/ruby_completion_demo.gifで2演出を比較できる。IDE・AviUtl2の起動やユーザーAUP2の変更は行っていない。
