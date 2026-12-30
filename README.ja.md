# Omarchy IPU6 Camera

[English](README.md)

**Dell XPS 14 9440** の内蔵カメラを、Omarchy で快適に使えるようにします。Intel 純正の画像処理を通した
1080p・60fps の映像に、背景ぼかし、視線補正、自動フレーミングをかけて、どのアプリでも使えます。

> **実機で検証できているのは Dell XPS 14 9440 の 1 台だけです。** 同じプロセッサーとセンサーを積んだ
> いくつかの Dell 製機種では動く可能性がありますが、このリポジトリを使った実機確認はできていません。
> 導入する前に [対応機種](#対応機種) を確認してください。

Linux でも libcamera のソフトウェア処理で映像は出ますが、画質は Windows に大きく劣ります。このリポジトリは、
Intel IPU6 の画像処理ドライバー、処理ライブラリー、調整データをパッケージにして、
[omarchy-broadcast](https://github.com/rsd/omarchy-broadcast) につなぎます。アプリからは
**Omarchy Broadcast** という 1 台のカメラに見えます。

## 対応機種

### 実機検証済み

| | |
| --- | --- |
| 機種 | **Dell XPS 14 9440**（実機検証はこの端末のみ） |
| 画像処理プロセッサー | Meteor Lake IPU6、PCI ID `8086:7d19` |
| センサー | OV02C10、ACPI ID `OVTI02C1`、CSI ポート 4 |
| 確認した環境 | Omarchy 4.6.3、`linux-omarchy` 7.3.11 |

### 対応できる可能性がある機種（すべて未検証）

以下の機種は、同じ画像処理プロセッサー（`8086:7d19`）を搭載しており、カメラセンサーが `OVTI02C1` の構成であれば
候補になります。**いずれもこのリポジトリでの実機検証は行えていません。** 同じ機種名でも販売構成によって別のセンサーが
載っていることがあるため、先に自分の端末を確認してください。

| 機種 | 分かっていること |
| --- | --- |
| Dell XPS 16 9640 | `8086:7d19` と `OVTI02C1` の搭載報告あり。サスペンド復帰後にカメラが止まる報告があります（[intel/ipu6-drivers#464](https://github.com/intel/ipu6-drivers/issues/464)）。 |
| Dell XPS 13 9340 | `8086:7d19` と `OVTI02C1` の搭載報告あり（[intel/ipu6-drivers#428](https://github.com/intel/ipu6-drivers/issues/428)）。この報告ではカーネル側でセンサーが接続されていませんでした。構成によって異なります。 |
| Dell 14 Premium DA14250 | `8086:7d19` と `OVTI02C1` の搭載報告あり（[Launchpad #2138991](https://bugs.launchpad.net/ubuntu/+source/linux/+bug/2138991)）。センサーが別の Intel 中継チップ（CVS）越しにつながっているため、カーネルにそのドライバーがある場合のみ認識されます。構成によって異なります。 |
| Dell Latitude 7450 | `OVTI02C1` を搭載した構成のみ候補になります。確認できた報告には `8086:7d19` と [別のセンサー OV02E10](https://github.com/ciozzaman/dell-latitude-7450-intel-ipu6-camera) の組み合わせもあり、そちらは動きません。 |

同じ 2 つの ID を持っていても、次の 3 点が XPS 14 9440 に固定されているため、そのままでは映らない、色がおかしい、
上下が逆になることがあります。

- **CSI ポート番号**が 4 に固定されています（`ov02c10-uf-4`）。
- **色調整データ**が 1 種類のカメラモジュール（`OV02C10_CIFME14_ADL`）に固定されています。
- **映像を常に 180 度反転**しています（XPS 14 9440 のセンサーが逆さに付いているため）。

該当しそうな他機種で試す手順:

1. `./doctor.sh` を実行します（システムは一切変更しません）。`Hardware` の欄に `8086:7d19` と `OVTI02C1`
   が出ていることを確認してください。カーネルがセンサーを認識していれば CSI ポート番号も表示されます。
2. `./install.sh --force` を実行します。`--force` が省略するのは機種名の確認だけです。`8086:7d19` と
   `OVTI02C1` が見つからない機種では必ず止まります。
3. ポート番号、色味、上下の向きが合わないときは、`/etc/camera/ipu6epmtl/` のファイルを編集し、
   `systemctl --user restart omarchy-broadcastd` で再起動します。
   - `libcamhal_profile.xml`: `availableSensors` の末尾の数字が CSI ポート番号です。
   - `sensors/ov02c10-uf.xml`: `V4L2_CID_VFLIP` と `V4L2_CID_HFLIP` が映像の反転、`supportedTuningConfig`
     が色調整データです。パッケージには 1 種類の調整データしか入れていません。同じセンサー向けのほかの調整データは
     [Intel のリポジトリ](https://github.com/intel/ipu6-camera-hal/tree/main/config/linux/ipu6epmtl) にあります。

この 2 つのファイルは pacman の保護対象（`backup`）になっているため、更新しても変更は消えません。パッケージ側にも
変更が入った場合は新しい版が `.pacnew` として隣に保存されるので、差分を見比べて取り込んでください。削除したときは
編集済みのファイルが `.pacsave` として残ります。他機種で試した結果は、動いても動かなくても Issue で共有いただけると
助かります。

### 非対応

| ハードウェア | 理由 |
| --- | --- |
| `8086:7d19` 以外の IPU6（Alder Lake、Raptor Lake など） | Intel ライブラリーの別ビルド（`ipu6ep`）が必要です。このリポジトリは Meteor Lake 用（`ipu6epmtl`）です。 |
| OV02C10 以外のセンサー（OV02E10、OV08X40、HI556 など） | OV02C10 の設定と調整データしか同梱していません。 |
| IPU7（Lunar Lake、Panther Lake。例: Dell XPS 13 9350） | ドライバーもライブラリーも別の仕組みです。 |
| 一般的な USB（UVC）カメラ | このリポジトリなしで動作します。 |

## 導入前の確認

- **OS:** Omarchy、または PipeWire・WirePlumber・systemd を使う Arch Linux。実機確認は Omarchy のみです。
- **カーネル:** Linux 7.3 または 7.4。カメラでの実機確認は 7.3 のみです。7.4 は内部構造の変更に合わせてビルドできる
  状態にしてありますが、実機では未検証です。それ以外のカーネル（古い `linux-lts` などを含む）ではドライバーがビルドされません。
- **事前のシステム更新:** 先に `omarchy update`（Arch Linux では `sudo pacman -Syu`）を実行して再起動し、
  実行中のカーネルとヘッダーの版を揃えてください。
- **Secure Boot:** 無効にしてください。DKMS が手元でビルドするドライバーにはファームウェアが信頼する署名がないため、
  カーネルが読み込みを拒むことがあります。Secure Boot を使う場合は、自分で登録した鍵で DKMS モジュールに署名する
  必要があります（未検証）。`install.sh` は警告を出しますが、導入自体は止めません。
- **所要時間と空き容量:** Core Ultra 7 155H では、ダウンロードを除いてビルドに約 4 分かかりました。性能の低い PC では
  さらに時間がかかります。空き容量は 5 GB ほど確保してください（ほとんどはビルド後に解放されます）。
- **PC の全ユーザーへの影響:** WirePlumber の規則（libcamera 監視の無効化）と systemd の追加設定（WirePlumber と
  一緒に `omarchy-broadcastd` を起動する設定）は、`intel-ipu6-camera-ov02c10` パッケージがシステム全体へ配置します。
  複数ユーザーで使う PC で別ユーザーが無効にしたい場合は、
  [一時的に標準のカメラ（libcamera）へ戻す](#一時的に標準のカメラlibcameraへ戻す) の手順で個別に無効化できます。

## 導入

```sh
git clone https://github.com/yu1sh/omarchy-ipu6-camera
cd omarchy-ipu6-camera
./doctor.sh      # 任意: 設定を変更せずに機種や状態を確認します
./install.sh
```

機種を確認し、手元でパッケージをビルドしたあと、パスワードを求めて導入します。先にブラウザーやカメラを使うアプリを
閉じてください。パッケージの入れ替え中は一時的に音が止まることがあります。終わったら再起動し、アプリのカメラで
**Omarchy Broadcast** を選びます。

| コマンド | 動作 |
| --- | --- |
| `./install.sh` | 新規導入、またはこのフォルダーの版へ更新 |
| `./install.sh --force` | 同じ画像処理プロセッサーとセンサーを持つ未検証機種で続行 |
| `./install.sh --reinstall` | 版が変わっていなくてもパッケージを入れ直す |
| `./install.sh -- --nodeps` | `makepkg` に引数を渡す（rustup で入れた Rust を使うときなど）。`--nodeps` はすべての依存確認を省略するため、Rust 以外のビルド依存を先に入れておく必要があります |
| `./uninstall.sh` | [導入されるもの](#導入されるもの) のパッケージを取り除く |

**更新するとき**は `git pull` のあとに `./install.sh` を実行します。途中でビルドに失敗しても、導入済みのパッケージや
前回の `dist/` はそのまま残ります。なお、`./install.sh` を実行すると、手動で無効化していた `omarchy-broadcastd.service`
も再度有効になります。Intel のソースと omarchy-broadcast の版は固定しているため、更新はこのリポジトリを通してだけ届きます。

**`./uninstall.sh` のあとに残るもの:** `~/.config/omarchy-broadcast/`、Arch / Omarchy の公式リポジトリから入った
パッケージ（`dkms`、`onnxruntime-cpu`、v4l2loopback など）、自分で作成した `/etc/modprobe.d/` の設定、編集した
カメラ設定の `.pacsave`（`/etc/camera/ipu6epmtl/`）はそのまま残ります。

### ブラウザーの設定

Chrome、Chromium、Brave は PipeWire を通してカメラを見つけます。`~/.config/chrome-flags.conf`、
`~/.config/chromium-flags.conf`、`~/.config/brave-flags.conf` のいずれかで `--enable-features=` の一覧に
`WebRtcPipeWireCamera` を足してください。一覧がなければ次の行を足し、ブラウザーを再起動します。

```
--enable-features=WebRtcPipeWireCamera
```

## 使い方

トップバーから操作するのが簡単です。プラグイン
[omarchy-camera-effects](https://github.com/yu1sh/omarchy-camera-effects) を追加してください。

```sh
omarchy plugin add https://github.com/yu1sh/omarchy-camera-effects --enable --yes
```

![背景、視線補正、自動フレーミングの設定が並ぶ、プラグインのパネル](https://raw.githubusercontent.com/yu1sh/omarchy-camera-effects/main/docs/panel.png)

同じ設定は、端末からも変えられます。

```sh
omarchy-broadcast effect blur --strength 0.7
omarchy-broadcast effect replace --image ~/Pictures/office.jpg
omarchy-broadcast effect none
omarchy-broadcast settings set effect.eye_contact.enabled on
omarchy-broadcast settings set effect.eye_contact.strength 80
omarchy-broadcast settings set effect.auto_frame.enabled on
omarchy-broadcast settings set effect.auto_frame.framing wide   # medium、tight も選べます
omarchy-broadcast status
```

センサーは、アプリがカメラを使っている間だけ動きます。効果はすべて CPU で処理するため、NVIDIA の GPU や登録は
要りません。使用中は、ぼかしで約 2 コア、3 つ同時ではもう少し多く使い、電池の減りが早くなります。確認した機種では、
3 つ同時で約 59fps でした。

**視線補正**は、カメラの少し下の画面を見ている視線をカメラ目線に直します。大きく横を見たときはそのままにします。
目が不自然に見えるときは強さを下げてください。土台の [icontact](https://github.com/berkayozdemr/icontact) は新しく、
試した人が少ないため、メガネや暗い部屋ではうまく働かないことがあります。**自動フレーミング**は、顔を中心に最大 1.5 倍まで
拡大し、ゆっくり追います。どちらも最初はオフです。

### 複数のアプリで同時に使う

v4l2loopback を直接開けるアプリは同時に 1 つまでです。PipeWire を通すアプリ同士なら共有できます。2 つ目のアプリに
映像が出ないときは、1 つ目を閉じるか、両方が PipeWire を使うようにしてください。これは v4l2loopback の制限です。

## OBS などほかの仮想カメラとの共存

このカメラも OBS の仮想カメラも `v4l2loopback` カーネルモジュールを使い、設定は 1 つしか有効になりません。別の設定
ファイルが既にある場合、`install.sh` はそのファイル名を示して止まります。両方を使う手順は次のとおりです。

1. `/etc/modprobe.d/intel-ipu6-camera.conf` を作り、両方のカメラを 1 行にまとめます。

   ```
   options v4l2loopback devices=2 video_nr=60,61 card_label="Omarchy Broadcast,OBS Virtual Camera" exclusive_caps=1,1 max_buffers=4
   ```

   `Omarchy Broadcast` という名前と番号 60 は残してください。名前はまとめて 1 組の引用符に入れます。番号 0〜47 は
   IPU6 ドライバーが使います。
2. `install.sh` が示した既存ファイルから `options v4l2loopback` の行を取り除きます。
3. まだ導入していなければ `./install.sh` を実行し、PC を再起動します。

このファイルはパッケージ側の同名ファイルを上書きし、`install.sh` もそのまま維持します。1 台に戻すときはこのファイルを
削除してください。OBS との併用自体は実機未検証です。

## 一時的に標準のカメラ（libcamera）へ戻す

2 つのプログラムが同時にセンサーを開けないため、パッケージは libcamera 側のカメラを無効にしています。ホームフォルダーに
同じ名前の空ファイルを置くと、パッケージ側の 2 つの設定を一時的に無効にできます（自分で編集した同名ファイルがある場合は
先に退避してください）。

```sh
conf=${XDG_CONFIG_HOME:-$HOME/.config}
mkdir -p "$conf/wireplumber/wireplumber.conf.d" "$conf/systemd/user/wireplumber.service.d"
: > "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"
: > "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf"
systemctl --user disable --now omarchy-broadcastd
systemctl --user daemon-reload
systemctl --user restart wireplumber
```

`/dev/null` へのシンボリックリンクは WirePlumber に無視されるため、必ず空ファイルにしてください。アプリを再起動して
内蔵カメラを選びます（`pipewire-libcamera` パッケージが必要です）。**Omarchy Broadcast** に戻すときは次を実行します
（退避していた独自設定がある場合は必要に応じて戻してください）。

```sh
conf=${XDG_CONFIG_HOME:-$HOME/.config}
rm "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"
rm "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf"
systemctl --user daemon-reload
systemctl --user enable --now omarchy-broadcastd
systemctl --user restart wireplumber
```

## カーネルの更新

カーネルが新しくなると、DKMS がドライバーを自動でビルドし直します。ビルドできない場合でも pacman のシステム更新自体は
完了し、このリポジトリが入れたチェックが `WARNING: the built-in camera will not work with kernel …` と理由を表示します。
カメラ以外の機能はそのまま動きます。

| 理由 | 対処 |
| --- | --- |
| 7.4 より新しいカーネルになった | ブートメニューのスナップショットなどから古いカーネルで起動するか、このリポジトリが対応したあとで `git pull` と `./install.sh` を実行する |
| 7.3 より古いカーネルを使っている | 7.3 または 7.4 のカーネルで起動する |
| ヘッダーがない | そのカーネルの `-headers` パッケージを入れ、`sudo dkms autoinstall -k <カーネル名>` を実行する |
| ビルドに失敗した | `sudo dkms autoinstall -k <カーネル名>` でログの場所を確認し、Issue で報告する |

`intel-ipu6-camera-ov02c10` の 1.0.0-5 以前も Linux 7.4 でビルドできますが、内部構造が合わず PC が不安定になる
おそれがあります。7.4 に上げる前に更新してください。

## 困ったとき・不具合の報告

```sh
./doctor.sh
./doctor.sh --logs   # 任意: 直近の警告ログ行も含めて表示します
```

ハードウェア、ドライバー、パッケージ、サービス、設定をまとめて確認します。システムやユーザーの設定は変更せず（検査用の
一時ファイルのみ作成して終了時に削除します）、`sudo` も使わず、カメラも開きません。既定では生のログ行ではなく警告の件数
のみを表示します。主な確認ポイントは次のとおりです。

| `doctor.sh` の表示 | 意味と対処 |
| --- | --- |
| 実行中カーネルの `dkms` に `installed` がない | ドライバーが入っていません。[カーネルの更新](#カーネルの更新) を確認してください |
| `intel_ipu6_psys` が未ロードで Secure Boot が on | カーネルが未署名モジュールを拒んでいる可能性があります（DKMS の状態とカーネルログも確認してください）。[導入前の確認](#導入前の確認) を参照してください |
| `/dev/video60` がない、または "Omarchy Broadcast" でない | 別の `v4l2loopback` 設定と競合しているか、まだ再起動していません |
| `omarchy-broadcastd.service` が active でない | `systemctl --user enable --now omarchy-broadcastd` を実行してください |
| すべて正常なのにアプリにカメラが出ない | アプリが PipeWire のカメラに対応しているか確認し、アプリを再起動してください |

デーモンの詳しいログは `journalctl --user -u omarchy-broadcastd -b` で確認できます。

不具合を報告するときは、[Issue](https://github.com/yu1sh/omarchy-ipu6-camera/issues) に次の情報を添えてください。

- `./doctor.sh` の出力（警告が出ている場合は `./doctor.sh --logs` の該当箇所も）。ユーザー名・ホスト名・パス等の
  匿名化を試みますが完全ではないため、投稿前に必ず目を通してください
- 行った操作、期待した動作、実際に起きたこと、使ったアプリ名
- 更新、スリープ、設定変更などの直後から起きたかどうか
- ほかの機種で試した場合: 映像が出るか、色味や上下の向きが合っているか

## 導入されるもの

| パッケージ | 中身 |
| --- | --- |
| `intel-ipu6-camera-ov02c10` | Intel の画像処理ドライバー（DKMS）、処理ライブラリー、GStreamer の入力部品、OV02C10 の調整データ、udev・モジュール・WirePlumber・systemd の設定、カーネル更新後のチェック |
| `omarchy-broadcast-git` | 仮想カメラの本体。IPU6 カメラを直接読む変更を加えています |
| `omarchy-broadcast-onnx-git` | 背景を切り抜く部品 |
| `omarchy-broadcast-face-effects` | 視線補正と自動フレーミング。icontact を土台にここで書いたものです。IPU6 用のパッケージは不要で、映像をシステムメモリーで扱う omarchy-broadcast があれば動きます |
| `omarchy-onnx-model-mediapipe-landscape` | 映像から人物を見つけるモデル |

ホームフォルダーに置くのは `~/.config/omarchy-broadcast/config.toml`（まだないときだけ）のみです。WirePlumber 規則と
systemd の追加設定は `intel-ipu6-camera-ov02c10` がシステム全体へ配置するため、パッケージ削除時に全ユーザー分が
きれいに片付きます。以前の版がホームに置いていた未編集の通常ファイルは `install.sh` が自動で削除し、編集済みファイルや
シンボリックリンクは残して警告します。

## 解決した問題

- **60fps でのコマ落ち**: センサーは USB の中継部品（LJCA、`8086:0b63`）を通して操作します。この部品は 10 ミリ秒で
  休止し、復帰に 100 ミリ秒以上かかるため、露出を変えるたびに映像が止まっていました。udev の規則で休止を止めます。
- **2 つのプログラムが開くと壊れたままになる**: 処理ライブラリーが、開くのに失敗したカメラをプロセスが終わるまで
  「開いている」と扱っていました。`hal-failed-open.patch` で直しました。
- **開き直すと落ちる**: `icamerasrc` が解放済みの文字列を参照していました。`icamerasrc-device-name-lifetime.patch`
  で直しました。
- **1 つのセンサーの奪い合い**: WirePlumber は同じセンサーを libcamera 経由でも公開します。そのカメラと生の IPU6
  デバイスを一覧から隠します。
- **上下が逆さま**: センサーは 180 度回して取り付けられています。libcamera は補正しますが Intel の処理ライブラリーは
  補正しないため、センサーの設定で反転させます。

## 分かっている制限

- カメラが動いている間は、スリープに失敗して電源が入ったままになることがあります。スリープする前やふたを閉じる前に、
  カメラを使うアプリを閉じて数秒待ってください。
- スリープから復帰したあと、再起動するまでカメラが止まることがあります
  （[intel/ipu6-drivers#464](https://github.com/intel/ipu6-drivers/issues/464)）。似た Dell の機種で報告されています。
  XPS 14 9440 で試した 1 回のスリープでは起きませんでした。
- USB 中継部品（LJCA）の休止を止める udev 規則は、カメラを使っていない間も常時効きます。電池の消費がわずかに増える
  可能性がありますが、差は計測していません。
- Linux 7.4 はドライバー側で対応していますが、実機のカメラではまだ試していません。
- 導入中はほかのプログラムが libcamera でこのカメラを使えません。必要なときは
  [一時的に標準のカメラ（libcamera）へ戻す](#一時的に標準のカメラlibcameraへ戻す) の手順を使ってください。

## ライセンス

ここで書いたスクリプト、設定、レシピは MIT です（[LICENSE](LICENSE)）。パッチは変更するコードと同じライセンスです
（ドライバーは GPL-2.0、処理ライブラリーは Apache-2.0、`icamerasrc` は LGPL-2.1、omarchy-broadcast は MIT または
Apache-2.0）。`psys.mk` は GPL-2.0-only です。`packages/omarchy-broadcast-ipu6/PKGBUILD` は公式のレシピを変更した
ものです（[著作権表示](LICENSES/omarchy-broadcast-MIT)）。

`omarchy-broadcast-face-effects` は icontact（MIT または Apache-2.0）と、Google MediaPipe のモデル 2 つ（Apache-2.0）を
含みます。各パッケージは含まれるコードとモデルのライセンスを `/usr/share/licenses/` に導入します。

Intel、Dell、NVIDIA のバイナリーは含みません。Intel のライブラリーはビルド時に
[Intel のリポジトリ](https://github.com/intel/ipu6-camera-bins) から、Intel のライセンスのもとで取得します。
ビルドしたパッケージを再配布するときは、先にそのライセンスを確認してください。

Intel、Dell、Omarchy とは関係のない、個人のプロジェクトです。
