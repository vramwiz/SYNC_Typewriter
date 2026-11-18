# SYNC_Typewriter のZIP配布

`make_release_zip.bat`を実行すると、Release版の`SYNC_Typewriter.auf2`を`SYNC_Typewriter.zip`へ梱包し、`SYNC_Typewriter.catalog.json`の末尾バージョンへ本体のXXH3-128を設定します。出力先はこのSetupフォルダーです。

## 作成前の準備

- Win64 Release構成の本体を用意します。標準の参照先は`C:\ProgramData\aviutl2\Plugin\SYNC_Typewriter`です。
- 初回の正式バージョンは**v1.0.0**です。本体の表示、ファイルバージョン1.0.0.0、製品バージョン1.0.0、README、JSONを合わせます。JSONの`release_date`は実際の公開日に合わせてください。コピー元や開発版の履歴は引き継ぎません。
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

本体の製品名・ファイル情報・READMEとJSONのバージョン、展開先、全ファイルの削除対象を照合します。不一致やDebug版の場合はZIPとJSONを更新せず停止します。作成途中の一時ファイルは終了時に削除し、入力AUF2は変更しません。

BATは梱包だけを行います。GitHubへの公開は別操作です。公開時はリリースタグを`v1.0.0`に合わせ、`SYNC_Typewriter.zip`と`SYNC_Typewriter.catalog.json`を添付します。
