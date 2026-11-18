# SYNC_Typewriterへの組み込み

参照元: `D:\DelphiProg\MyApp\SYNC_RhythmShooter\Source\Shared\Audio\MP3Decoder`。参照元は変更していません。

- `MP3Decoder.pas`: `DecodeMP3Stream` を追加し、既存のファイル版はストリーム版を呼びます。ストリームは呼出側所有で解放しません。RCDATAをメモリから直接読み、テンポラリファイルや外部プロセスは使用しません。
- `Core/MP3ScaleFactors.pas`: while内ですぐ上書きされる未使用の `modprod := 1` を1か所削除。
- `Core/MP3Layer3.pas`: 計算後に参照されない `sr_idx` ローカル変数とその代入を削除。
- 上記の未使用処理の除去はMSBuildのH2077警告を解消するためであり、MP3復号の出力計算は変更していません。
- その他のCore4ユニットは参照元とバイト単位で同じです。ライセンス、provenance、既存のintegrationとCORE_CHANGES、比較用Originalを保存しています。`typewriter-integration.json` にコピー元と現行のハッシュを記録します。

本体には7つの復号ユニットを静的にリンクします。Windowsの外部コーデックやFFmpeg、BASS、デコーダーDLLを配布する必要はありません。デコーダーはsigned PCM16を生成し、共有効果音バンクでfloatへ変換します。

利用する区間は、ユーザーが許可した1回分の抽出です。音源の最大振幅の50%以上となる最初の打撃の3ms前から0.1秒、次の独立打撃も0.1秒、改行音は0.5秒を抽出します。開始0.5ms・終了3msだけフェードし、音量を正規化しません。元のMP3は変更しません。
