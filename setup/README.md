# SYNC_Typewriter のZIP配布

`make_release_zip.bat`を実行すると、**v1.0.1のRelease版**の`SYNC_Typewriter.auf2`を`SYNC_Typewriter.zip`へ梱包し、`SYNC_Typewriter.catalog.json`のv1.0.1へ本体のXXH3-128を設定します。出力先はこのsetupフォルダーです。バッチはどの作業フォルダーからでも実行できます。

## 作成前の準備

- Win64 Release構成の本体を用意します。標準の参照先は`C:\ProgramData\aviutl2\Plugin\SYNC_Typewriter`です。
- 現在の正式バージョンは**v1.0.1**です。本体の表示、ファイルバージョン1.0.1.0、製品バージョン1.0.1、README、JSONを合わせます。カタログの既存v1.0.0を保持し、末尾にv1.0.1を追記します。JSONの`release_date`は実際の公開日に合わせてください。コピー元や開発版の履歴は引き継ぎません。
- ハッシュ計算には`xxhsum.exe`を使用します。今回の環境には`Win64\Dependencies\xxHash-0.8.4\xxhsum.exe`へ配置済みです。別環境では同じ場所またはPATHへ配置するか、`-XxhsumPath`で指定します。

```bat
setup\make_release_zip.bat
```

参照先を明示する場合:

```bat
setup\make_release_zip.bat -ReleaseDirectory "D:\Release\SYNC_Typewriter" -XxhsumPath "D:\Tools\xxhsum.exe"
```

## ZIPの内容

```text
SYNC_Typewriter/
  SYNC_Typewriter.auf2
  README.md
  LICENSE
  THIRD_PARTY_NOTICES.md
  ThirdParty/
    LICENSE.AviUtl2-SDK.txt
    MP3Decoder/
      LICENSE.md
      LICENSE.minimp3.txt
      LICENSE.SYNC_RhythmShooter.txt
      TYPEWRITER_CHANGES.md
  Sample/
    ruby_completion_demo.gif
```

同梱READMEはプロジェクトルートの利用者向け`README.md`を使用します。比較GIFとライセンス類も同梱するため、README内の相対リンクをZIP内で開けます。全10ファイルをJSONのアンインストール対象へ登録します。

本体の製品名・ファイル情報・READMEとJSONのバージョン、展開先、全ファイルの削除対象を照合します。ZIP作成後は全10ファイルを読み戻し、入力とSHA-256が一致することを確かめてからZIPとJSONを確定します。不一致やDebug版、v1.0.1以外、作成中のAUF2変更では更新せず停止します。作成途中の一時ファイルは終了時に削除し、入力AUF2は変更しません。

ZIP内の時刻は公開日の00:00に統一します。同じ入力ファイル・カタログ・圧縮環境なら、再作成したZIPのSHA-256も一致します。成功時はAUF2のXXH3-128とSHA-256、ZIPのSHA-256を表示します。失敗時はバッチも終了コードを返します。

BATは梱包だけを行います。GitHubへの公開は別操作です。公開時はリリースタグを`v1.0.1`に合わせ、`SYNC_Typewriter.zip`と`SYNC_Typewriter.catalog.json`を添付します。
