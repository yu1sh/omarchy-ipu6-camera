# Omarchy IPU6 Camera

[English](README.md)

**Dell XPS 14 9440** の内蔵カメラを、Omarchy で快適に使えるようにします。Intel 純正の画像処理を通した
1080p・60fps の映像に、背景ぼかし、視線補正、自動フレーミングをかけて、どのアプリでも使えます。

Linux でも libcamera のソフトウェア処理で映像は出ますが、画質は Windows に大きく劣ります。このリポジトリは、
Intel IPU6 の画像処理ドライバー、処理ライブラリー、調整データをパッケージにして、
[omarchy-broadcast](https://github.com/rsd/omarchy-broadcast) につなぎます。アプリからは
**Omarchy Broadcast** という1台のカメラに見えます。

トップバーから効果を切り替えるには、
[omarchy-camera-effects](https://github.com/yu1sh/omarchy-camera-effects) を追加してください。

## 対応機種

| | |
| --- | --- |
| 確認済み | Dell XPS 14 9440（Meteor Lake の IPU6 `8086:7d19`、センサー OV02C10 / `OVTI02C1`） |
| 確認した環境 | Omarchy 4.6.3、`linux-omarchy` 7.3.11 |
| その他の機種 | 非対応です。同じプロセッサーとセンサーの機種は `./install.sh --force` で動く可能性がありますが、色はカメラ部品によって変わります。また、XPS のセンサーが逆さに付いているため、映像は必ず180度回ります。 |

## 導入

```sh
git clone https://github.com/yu1sh/omarchy-ipu6-camera
cd omarchy-ipu6-camera
./install.sh
```

機種を確認し、手元でパッケージをビルドして（Rust と C++ のコンパイルに数分かかります）、パスワードを求めたうえで
導入します。先にブラウザーを閉じてください。終わったら再起動し、アプリのカメラで **Omarchy Broadcast** を選びます。

Chrome と Chromium は、PipeWire を通してカメラを見つけます。`~/.config/chrome-flags.conf` または
`~/.config/chromium-flags.conf` の `--enable-features=` の一覧に `WebRtcPipeWireCamera` を足してください。一覧が
なければ次の行を足し、ブラウザーを再起動します。

```
--enable-features=WebRtcPipeWireCamera
```

更新するときは `git pull` のあとに `./install.sh` を、取り除くときは `./uninstall.sh` を実行します。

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
要りません。使用中は、ぼかしで約2コア、3つ同時ではもう少し多く使い、電池の減りが早くなります。確認した機種では、
3つ同時で約59fps でした。

**視線補正**は、カメラの少し下の画面を見ている視線を、カメラ目線に直します。大きく横を見たときは、そのままにします。
目が不自然に見えるときは、強さを下げてください。土台の [icontact](https://github.com/berkayozdemr/icontact) は新しく、
試した人が少ないため、メガネや暗い部屋ではうまく働かないことがあります。**自動フレーミング**は、顔を中心に最大1.5倍まで
拡大し、ゆっくり追います。どちらも、最初はオフです。

## 導入されるもの

| パッケージ | 中身 |
| --- | --- |
| `intel-ipu6-camera-ov02c10` | Intel の画像処理ドライバー（DKMS）、処理ライブラリー、GStreamer の入力部品、OV02C10 の調整データ、udev とモジュールの設定 |
| `omarchy-broadcast-git` | 仮想カメラの本体。IPU6 カメラを直接読む変更を加えています |
| `omarchy-broadcast-onnx-git` | 背景を切り抜く部品 |
| `omarchy-broadcast-face-effects` | 視線補正と自動フレーミング。icontact を土台に、ここで書いたものです。IPU6 用のパッケージは不要で、映像をシステムメモリーで扱う omarchy-broadcast があれば動きます |
| `omarchy-onnx-model-mediapipe-landscape` | 映像から人物を見つけるモデル |

ホームフォルダーでは、`~/.config` の下に `omarchy-broadcast/config.toml`（まだないときだけ）、WirePlumber の規則、
systemd の追加設定を置きます。

## 解決した問題

- **60fps でのコマ落ち**: センサーは USB の中継部品（LJCA、`8086:0b63`）を通して操作します。この部品は10ミリ秒で
  休止し、復帰に100ミリ秒以上かかるため、露出を変えるたびに映像が止まっていました。udev の規則で休止を止めます。
- **2つのプログラムが開くと、壊れたままになる**: 処理ライブラリーが、開くのに失敗したカメラを、プロセスが終わるまで
  「開いている」と扱っていました。`hal-failed-open.patch` で直しました。
- **開き直すと落ちる**: `icamerasrc` が、解放済みの文字列を参照していました。
  `icamerasrc-device-name-lifetime.patch` で直しました。
- **1つのセンサーの奪い合い**: WirePlumber は同じセンサーを libcamera 経由でも公開します。そのカメラと、生の IPU6
  デバイスを一覧から隠します。
- **上下が逆さま**: センサーは180度回して取り付けられています。libcamera は補正しますが、Intel の処理ライブラリーは
  補正しないため、センサーの設定で反転させます。

## 分かっている制限

- カメラが動いている間は、スリープに失敗して電源が入ったままになることがあります。スリープする前や、ふたを閉じる前に、
  カメラを使うアプリを閉じて数秒待ってください。
- スリープから復帰したあと、再起動するまでカメラが止まることがあります
  （[intel/ipu6-drivers#464](https://github.com/intel/ipu6-drivers/issues/464)）。似た Dell の機種で報告されています。
  XPS 14 9440 で試した1回のスリープでは起きませんでした。
- Linux 7.4 では、ドライバーが頼るカーネルの内部構造が変わりました。7.4 に合わせてあり、ビルドもできますが、
  実機のカメラではまだ試していません。7.5 以降ではビルドされず、このリポジトリを更新するまでカメラは使えません。
- `intel-ipu6-camera-ov02c10` の 1.0.0-5 以前も Linux 7.4 でビルドできますが、内部構造が合わず、PC が不安定になる
  おそれがあります。7.4 に上げる前に、1.0.0-6 以降へ更新してください。
- Intel のソースと omarchy-broadcast の版は固定しています。更新はこのリポジトリを通してだけ届きます。
- 導入中は、ほかのプログラムが libcamera でこのカメラを使えません。

## 困ったとき

```sh
omarchy-broadcast status                             # 直近のエラー
journalctl --user -u omarchy-broadcastd -b           # 本体の記録
dkms status intel-ipu6-psys                          # 今のカーネルで installed と出れば正常
cat /sys/class/video4linux/video60/name              # Omarchy Broadcast と出れば正常
```

アプリの一覧にカメラが出ないときは、そのアプリが PipeWire のカメラに対応しているかを確かめ、起動し直してください。

## ライセンス

ここで書いたスクリプト、設定、レシピは MIT です（[LICENSE](LICENSE)）。パッチは、変更するコードと同じライセンスです
（処理ライブラリーは Apache-2.0、`icamerasrc` は LGPL-2.1、omarchy-broadcast は MIT または Apache-2.0）。`psys.mk` は
GPL-2.0-only です。`packages/omarchy-broadcast-ipu6/PKGBUILD` は、公式のレシピを変更したものです
（[著作権表示](LICENSES/omarchy-broadcast-MIT)）。

`omarchy-broadcast-face-effects` は icontact（MIT または Apache-2.0）と、Google MediaPipe のモデル2つ（Apache-2.0）を
含みます。それぞれの著作権表示も導入します。

Intel、Dell、NVIDIA のバイナリーは含みません。Intel のライブラリーは、ビルド時に
[Intel のリポジトリ](https://github.com/intel/ipu6-camera-bins)から、Intel のライセンスのもとで取得します。
ビルドしたパッケージを再配布するときは、先にそのライセンスを確認してください。

Intel、Dell、Omarchy とは関係のない、個人のプロジェクトです。
