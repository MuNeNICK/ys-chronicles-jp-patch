# Ys I & II Chronicles+ 日本語化パッチ

Steam 版 [Ys I & II Chronicles+](https://store.steampowered.com/app/223810/Ys_I__II_Chronicles/) を、お手元の日本語版アセット（DMM / DLsite / パッケージ版『イースI＆IIクロニクルズ』）を使って日本語化する PowerShell スクリプトです。

> [!CAUTION]
> **本パッチの利用は自己責任です。** 適用によりゲームが起動しなくなる、セーブデータが破損する、Steam 実績が解除されない等の問題が発生しても、作者は一切の責任を負いません。重要なセーブデータは事前にバックアップしてください。

> [!IMPORTANT]
> **正規の日本語版を所有している人**のみ利用してください。日本語版アセット（`ys1data.dat` 等）は本リポジトリには同梱されておらず、配布もしていません。お手元の正規購入品から各自で用意する必要があります。

---

## 概要

Steam で販売されている `Ys I & II Chronicles+` は、日本のゲームでありながら **日本語が削除された状態**で配信されています（おま国状態）。一方、日本語版『イースI＆IIクロニクルズ』は DMM・DLsite 等で別途販売されています。

本パッチは、日本語版に含まれているテキストデータを Steam 版へ流し込むことで、Steam 版を日本語表示にします。

### 対応範囲

| ゲーム | 会話・ストーリー | アイテム説明 | アイテム名 | マップ名 |
|---|---|---|---|---|
| Ys I  | 日本語化 | 日本語化 | 英語(大文字、原作仕様) | — |
| Ys II | 日本語化 | 日本語化 | 英語のまま | 英語のまま |

Ys II のアイテム名は `ys2plus.exe` に、マップ名は `monde.ys2` の暗号化インデックスにそれぞれ格納されており、本パッチでは未対応です。

---

## 必要なもの

1. **Windows + PowerShell 5.1 以降** (Windows 10 / 11 標準搭載)
2. **Steam 版 `Ys I & II Chronicles+`** (インストール済み)
3. **日本語版アセット**（次のいずれか）
   - DMM 版『イースI＆IIクロニクルズ』
   - DLsite 版
   - パッケージ版

   いずれの場合も、最終的に次のフォルダ構成にアクセスできれば OK：

   ```
   イースI&IIクロニクルズ/
   └── YsC/
       ├── DATA2/
       │   ├── libre.ys2
       │   ├── lilia.dat
       │   ├── lilian.dat
       │   ├── se.dat
       │   ├── vo_pack.dat
       │   ├── ys2ed*.dat / ys2op*.dat
       │   └── ...
       ├── ys1data.dat
       └── (その他 DATA, DATAL, DLL, BGM 等)
   ```

---

## 適用方法

### 1. 本リポジトリを取得

```powershell
git clone https://github.com/MuNeNICK/ys-chronicles-jp-patch.git
cd ys-chronicles-jp-patch
```

### 2. 日本語アセットを配置

`イースI&IIクロニクルズ` フォルダ（`YsC` を含む方）を、本リポジトリのルートに置きます。

最終的に次のような状態になるようにしてください:

```
ys-chronicles-jp-patch/
├── apply_ys1.ps1
├── apply_ys2.ps1
├── README.md
└── イースI&IIクロニクルズ/
    └── YsC/
        ├── DATA2/
        ├── ys1data.dat
        └── ...
```

> [!NOTE]
> 別の場所に置いている場合は、後述のコマンドで `-TargetRoot` の値を実際のパスに合わせて変更してください。

### 3. Steam 版のインストール先を確認

Steam の `Ys I & II Chronicles+` は **「Ys I」「Ys II」 という 2 つの別フォルダ** としてインストールされます。それぞれの**フルパス**を確認してください。例:

- `E:\SteamLibrary\steamapps\common\Ys I`
- `E:\SteamLibrary\steamapps\common\Ys II`

> [!TIP]
> Steam クライアント上でゲームを右クリック → 管理 → ローカルファイルを閲覧 でも開けます。

### 4. パッチ適用

PowerShell を開き、本リポジトリのフォルダに移動して実行します。

#### Ys I を日本語化

```powershell
powershell -ExecutionPolicy Bypass -File .\apply_ys1.ps1 `
  -GameDir "E:\SteamLibrary\steamapps\common\Ys I" `
  -TargetRoot ".\イースI&IIクロニクルズ\YsC"
```

#### Ys II を日本語化

```powershell
powershell -ExecutionPolicy Bypass -File .\apply_ys2.ps1 `
  -GameDir "E:\SteamLibrary\steamapps\common\Ys II" `
  -TargetRoot ".\イースI&IIクロニクルズ\YsC"
```

> [!TIP]
> `-DryRun` を付けると実際にはファイルを書き換えず、何が起きるかだけ表示します。初回は `-DryRun` で確認してから本適用すると安全です。

### 5. 動作確認

Steam を起動して `Ys I` または `Ys II` を起動し、会話・アイテム説明等が日本語になっていることを確認してください。

---

## 元に戻す（復元）

各スクリプトに `-Revert` フラグを付けて実行すると、`<GameDir>\backup\` 配下のバックアップから自動復元します。

```powershell
# Ys I を復元
powershell -ExecutionPolicy Bypass -File .\apply_ys1.ps1 -GameDir "E:\SteamLibrary\steamapps\common\Ys I" -Revert

# Ys II を復元
powershell -ExecutionPolicy Bypass -File .\apply_ys2.ps1 -GameDir "E:\SteamLibrary\steamapps\common\Ys II" -Revert
```

> [!NOTE]
> Steam の "ゲームファイルの整合性を確認" でも復元できます。

---

## 仕組み

- **Ys II**: `<target>/DATA2/` 内の 18 ファイルを Steam の `Ys II/release/` にコピー。一部はリネーム（`libre.ys2` → `ys2_libre.ys2` 等）。
- **Ys I**: Steam の `data_ys1.na/.ni`（NNI 暗号化書庫）内の `etc/scena.dat.z`（zlib 圧縮テキスト）スロットだけを置換。
  - 日本語版 `ys1data.dat` から SCENA.DAT を取り出し
  - エントリ数差（日本語版 2820 / Steam 2818）を空きパターンで整合
  - 再 zlib 圧縮 + Falcom 形式 8 バイトヘッダ付与
  - `data_ys1.na` の元スロットへゼロパディングで上書き
  - `data_ys1.ni` の TOC はサイズ 4 バイトのみ部分再暗号化
- Windows PowerShell 5.1 / .NET Framework 4.x のみで動作（外部依存なし）。

---

## トラブルシューティング

| 症状 | 対処 |
|---|---|
| `Cannot be loaded because running scripts is disabled` | `-ExecutionPolicy Bypass` を付けて実行 |
| `Could not find a part of the path 'イース...'` | `-TargetRoot` のパスにバックスラッシュではなく `\` を使う、またはパスを引用符で囲む |
| 日本語が文字化けする | Steam 版が最新ビルドか確認。古いセーブとの互換性問題があるかもしれない。`-Revert` で戻すこと |
| `etc/scena.dat.z not found` | Steam 版の `data_ys1.na/.ni` がすでに別パッチで改変されている可能性。`-Revert` または Steam で整合性確認後に再試行 |

---

## ライセンス・免責

- 本リポジトリのスクリプトは MIT ライセンスで公開します。
- 日本語アセット（`ys1data.dat`, `libre.ys2` 等）の権利は日本ファルコム株式会社に帰属します。本リポジトリには含まれません。
- 利用には Steam 版と日本語版の両方の正規所有が前提です。
- Falcom 公式が販売・配布する製品ではありません。Falcom 社へのサポート問い合わせはおやめください。
- 本パッチの適用によって生じた損害（ゲームが起動しない、セーブが消えた、実績が解除されない等）について作者は責任を負いません。

> [!WARNING]
> 配信・実況等で本パッチ適用後の画面を映す場合は、各社の規約・慣習を確認のうえ自己責任で行ってください。

---

## 参考

- [Steam版『Ys I & II Chronicles+』を日本語化してみた｜さきな](https://note.com/yzrh_skn/n/n1e2165bcfc9f)
- [Steam版イースの日本語化について](http://alchemy-software.cocolog-nifty.com/blog/2022/05/post-bc3833.html)
- [Kyuuhachi/nani.py](https://gist.github.com/Kyuuhachi/42b6acd38a99f7cc8d924286617a9c02) — NNI 書庫フォーマット
- [Darkmet98/AdolTranslator](https://github.com/Darkmet98/AdolTranslator) — SCENA.DAT 形式
