# フォント設定用UI部品

2026-11-28に同階層の `SYNC_Graph/Source/Lib/UI` からコピーした。参照元へのリンクでビルドせず、本プロジェクト内のコピーを使用する。参照元は変更していない。

- `HorizontalTrackBar`: 独自描画の横型スライダー本体・描画ユニット。
- `DarkComboBox`: 選択式のダークコンボ。
- `DarkEditor`: フォーム用テーマ、RC・RES・VSF。RESをAUF2へ内蔵するため、実行時の外部テーマファイルは不要。

コピー元のパス・SHA-256と、統合後のSHA-256は `provenance.json` に記録する。元のREADMEではスライダーの出典を `D:\DelphiProg\test\MapRaku\Lib\HorizontalTrackBar` としている。

統合時の変更は次の2点。その他の描画・操作ロジックは元のままとする。

- スライダーとコンボは適用済みの `PixelsPerInch` を使い、DPI変更中も寸法・描画・ヒット判定の倍率を一致させる。
- スライダーは `WM_GETDLGCODE` で矢印キーを受け取り、ダイアログ内でも値を調整できるようにする。Tabは通常のフォーカス移動へ渡す。

`Typewriter_FontForm` 側で0.1px刻みの範囲、読み取り専用の値表示、未編集小数の保持、プレビュー、テーマの復元を管理する。専用UI検査は実際の本番AUF2をロードする。
