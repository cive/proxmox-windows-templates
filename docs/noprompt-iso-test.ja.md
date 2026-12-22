# キー入力のいらない起動 ISO の試験

**日本語** | [English](noprompt-iso-test.md)

`host/make-noprompt-iso.sh` で作った Windows の ISO で、Packer がキーを送らなくても Windows のセットアップが始まり、ビルドが最後まで通るかを確かめた記録です。試したのは Windows Server 2025 の評価版の ISO だけです。正規ライセンスの ISO では試していません。3 回目のビルドでは、作業用の写しを使わず、README の手順のとおりに、変数 `windows_iso_noprompt = true` と、端末から ISO を送る `windows_iso_path` を使いました（「[変数を使ったビルド](#変数を使ったビルド)」）。

## 背景

- 報告: 評価版の ISO は、今の手順で通りました。今の手順では、Packer が起動の 3 秒後から Space を 1 秒ごとに 15 回送ります。正規ライセンスの ISO では、Space のあと Windows Boot Manager の「Windows Setup [EMS Enabled]」で止まり、Enter を押すと続きました。キーの連打や起動のタイミングの差が原因の候補ですが、確かめられていません
- キーは、ISO の「Press any key to boot from CD or DVD」に答えるためのものです。Windows の ISO の `efi/microsoft/boot/` には、`efisys.bin` と並んで `efisys_noprompt.bin` があります。`host/make-noprompt-iso.sh` は、元の ISO を読むだけで、El Torito の UEFI の起動エントリを `efisys_noprompt.bin` にした写しを作ります。Windows のホストや ADK は使いません
- この方法で変わるのは、CD から起動するところだけです。Windows Boot Manager が読む BCD（`efi/microsoft/boot/bcd`）は変えません。報告のメニューがこの方法で出なくなるかは、分かっていません（「[未検証のこと](#未検証のこと)」）

## 結果

**2026-12-22 に、Windows Server 2025 評価版の ISO で、加工した ISO は ①②③ とも合格しました。** 元の ISO は、同じ設定でキーを送らないと、セットアップが始まりませんでした。秒は、VM が動き始めてからの時間です。画面と ISO の読み出し量を、最初の 1 分は約 2〜3 秒ごと、そのあとは約 12 秒ごとに記録しました。

| 合格の条件 | 元の ISO（キーなし） | 加工した ISO（キーなし） |
|---|---|---|
| ① キーなしでセットアップが始まる | 始まらない。6 秒に「Press any key to boot from CD or DVD...」、12 秒から「BdsDxe: No bootable option or device was found.」が出たまま、297 秒まで変わらなかった。ISO（`sata0`）の読み出しは、12 秒から 3,467,264 バイトのまま | 始まった。0〜20 秒の 9 枚の画面に「Press any key」はなかった。5 秒で ISO から 686,401,536 バイトを読み（`boot.wim` は 655,101,724 バイト）、23 秒に「Windows Server のインストール中 7% 完了しました」 |
| ② イメージの適用が終わる | 対象外（セットアップが始まらない） | 終わった。172 秒までに ISO から 8,139,986,944 バイトを読み、257〜269 秒の間に、セットアップの画面から再起動した。インストールされた Windows は `ServerDatacenterEval`、`Server`、26100.32230 で、ビルドの確認（`Assert-WindowsBuild.ps1`）に合格した |
| ③ 最初の再起動で ISO に戻らず、仮想ディスクから起動する | 対象外 | 仮想ディスクから起動した。再起動のあと、ビルドが終わるまでの ISO の読み出しは、合わせて 432,128 バイトだった（`boot.wim` は読み直していない）。セットアップの画面には戻らず、起動から 7 分 5 秒で `build_ip` の WinRM につながった |
| ビルド | 5 分見たあと、Packer を SIGINT（Ctrl+C と同じ）で止めた。Packer が VM と設定 CD を消した | 成功（11 分 10 秒）。テンプレートに `template: 1`、`agent: 1`、`ide0` の `cloudinit` があった |

- ③ が通るのは、テンプレートの起動順が `order=scsi0;sata0`（仮想ディスクが先）だからです。最初の起動ではディスクが空なので、ファームウェアは ISO から起動します。ISO を先にすると、加工した ISO は再起動のたびにセットアップを始めます（試していません）
- 加工した ISO に、今のテンプレートのまま 15 回の Space を送る試験もしました（キーは VM が動き始めてから約 5〜20 秒）。0〜15 秒の 6 枚の画面に Windows Boot Manager のメニューは出ず、18 秒にセットアップの画面（「準備をしています」）、25 秒にインストールの画面になりました。2 分 43 秒で止めました。評価版では、報告の止まり方を再現できていません
- 加工した ISO のビルドでも、Sysprep の前の再起動待ちの確認（3 回）は、すべて「No restart pending」でした（「[Sysprep の前の再起動待ちの試験](pending-restart-test.ja.md)」）

### 今の版でのやり直し

同じ 2026-12-22 の夜に、今のリポジトリ（Sysprep の前の再起動の回数を `max_pending_restarts` で決める版）で、ISO を作るところからやり直しました。加工した ISO は、キーを送らずに、もう一度ビルドの最後まで通りました。秒は VM が動き始めてからの時間で、読み出し量は、最初の 1 分は約 6 秒ごと、そのあとは約 30 秒ごとに記録しました。

| 確かめたこと | 結果 |
|---|---|
| ISO を作る | 同じ元の ISO（SHA-256 `75731fed…`）から、今の `host/make-noprompt-iso.sh` で作り、終了コード 0（289 秒）。`install.swm` と `install2.swm` の大きさ、4 つのイメージ、2 つの BCD の SHA-256 は上と同じ。ほかの 1168 個のファイルは、元の ISO と名前と大きさが同じだった。できた ISO の SHA-256 は `015f0646…` で、上の ISO（`ddeed34f…`）とは違った |
| ① キーなしでセットアップが始まる | 始まった。ビルドの出力に `Typing the boot command` の行はなかった。6 秒の画面はファームウェアのロゴだけで、「Press any key」はなかった。46 秒の画面は「Windows Server のインストール中 18% 完了しました」。6 秒で ISO から 686,401,536 バイトを読んだ |
| ② イメージの適用が終わる | 終わった。176 秒までに ISO から 8,140,605,440 バイトを読み、264 秒まで増えなかった。インストールされた Windows は `ServerDatacenterEval`、`Server`、26100.32230 で、`Assert-WindowsBuild.ps1` に合格した |
| ③ 仮想ディスクから起動する | 起動した。264 秒のあと、ビルドが終わるまでの ISO の読み出しは、上の試験と同じ 432,128 バイトだった（`boot.wim` は読み直していない）。起動から 6 分 55 秒で WinRM につながった |
| ビルド | 成功（12 分 38 秒、終了コード 0）。再起動待ちの確認は 3 回とも `No restart pending`。テンプレートに `template: 1`、`agent: 1`、`ide0` の `cloudinit` があり、説明の `Windows:` の行は、加工した ISO と `image 4 (ServerDatacenterEval)` だった |

### 変数を使ったビルド

2026-12-22 の夜から 23 日にかけて、README の「[Windows の ISO に合わせる](../README.ja.md#windows-の-iso-に合わせる)」の手順で、ISO を作るところからやり直しました。作業用の写しは使わず、リポジトリのままです。評価版の変数ファイルに、README の 3 行（`windows_iso_path`、`windows_iso_checksum`、`windows_iso_noprompt = true`）を書いた変数ファイルを重ねました。加工した ISO は、キーを送らずにビルドの最後まで通りました。秒は VM が動き始めてからの時間で、ISO の読み出し量は、最初の 1 分は約 2 秒ごと、そのあとは約 12 秒ごとに記録しました。画面は、決めた秒（4、7、11、16、21、30、47、60 秒など）に 1 枚ずつ残しました。

| 確かめたこと | 結果 |
|---|---|
| ISO を作る | 同じ元の ISO（SHA-256 `75731fed…`）から作り、終了コード 0（238 秒）。分ける前と後の 4 つのイメージは同じ。大きさは 3 回とも 8,278,065,152 バイトで、SHA-256（`693f700d…`）は前の 2 回と違った |
| 端末から送る | Packer は `?checksum=sha256…` を付けて ISO を読み、約 3 秒後に `=>` の行を出した。そのあと約 16 秒で、ISO 用のストレージ（`local`）に送った。テンプレートの説明の `Windows:` の行は `<新しい ISO> from the Packer host, sha256:693f…, image 4 (ServerDatacenterEval)` だった |
| キーを送らない | ビルドの出力に `Waiting 3s for boot` と `Typing the boot command` の行はなかった。`Starting VM` の 2 秒後に `Waiting for WinRM to become available...` が出た |
| ① キーなしでセットアップが始まる | 始まった。4 秒の画面は「Start boot option」、7 秒はファームウェアのロゴだけで、「Press any key」はなかった。7 秒で ISO から 686,401,536 バイトを読み、16 秒に「Windows Server セットアップ」の窓、47 秒に「Windows Server のインストール中 19% 完了しました」が出た。0〜21 秒の 5 枚の画面に、Windows Boot Manager のメニューは出なかった |
| ② イメージの適用が終わる | 終わった。170 秒までに ISO から 8,140,519,424 バイトを読み、256 秒まで増えなかった。インストールされた Windows は `ServerDatacenterEval`、`Server`、26100.32230 で、`Assert-WindowsBuild.ps1` に合格した |
| ③ 仮想ディスクから起動する | 起動した。256 秒のあと、ビルドが終わるまでの ISO の読み出しは、前の 2 回と同じ 432,128 バイトだった（`boot.wim` は読み直していない）。起動から 6 分 46 秒で WinRM につながった |
| ビルド | 成功（Packer の表示で 12 分 51 秒、終了コード 0）。再起動待ちの確認は 3 回とも `No restart pending`。テンプレートに `template: 1`、`agent: 1`、`ide0` の `cloudinit` があった |

- `windows_iso_noprompt` が変えるのは `boot_command` だけで、ISO の置き場所（`windows_iso_file` か `windows_iso_path`）にはかかわりません。`packer console` で、既定と `false` では Space が 15 回、`true` では 0 回になることも確かめました（`tests/test_template.py` でも確かめます）
- ISO の SHA-256 は、作るたびに変わりました。変数ファイルには、そのとき表示された値を書きます
- この試験の間、端末（WSL 2）の時計は約 30 秒ごとに合わせ直されていました（`systemd-resolved` の「Clock change detected」）。Packer が表示した所要時間と、同じビルドを `date` で測った時間は 69 秒違いました。表の ①②③ の秒は、ノードで測った VM の経過時間です。Packer の出力の時刻どうしの差は、数秒ずれることがあります

## 環境

| もの | 値 |
|---|---|
| Proxmox VE | `pve-manager/9.3.1`（カーネル 7.0.14-30-pve）。Hyper-V の中の入れ子 |
| Packer | 1.15.4、Proxmox プラグイン 1.2.4 |
| Packer の端末 | Ubuntu 24.04.5 LTS（WSL 2）。xorriso 1.5.6（パッケージ `1:1.5.6-1.1ubuntu3`）、7-Zip 23.01（`7zip 23.01+dfsg-11`。`p7zip-full` は、これを入れる移行用のパッケージ）、wimlib-imagex 1.14.4（`wimtools 1.14.4-1.1build2`） |
| 元の ISO | `26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso`（Windows Server 2025 評価版 26100.32230、日本語）。8,313,868,288 バイト、SHA-256 `75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331` |
| 加工した ISO | 8,278,065,152 バイト、SHA-256 `ddeed34f7bade8e77d730f8fcbe8a87b2c7e6dbc4487f3c079f78ede64c16f03`（最初の試験のもの。あとの 2 回で作った ISO は、大きさが同じで SHA-256 が違う。「[5. 今の版でのやり直し](#5-今の版でのやり直し)」「[6. 変数を使ったビルド](#6-変数を使ったビルド)」） |
| VM（どのビルドでも同じ） | テンプレートのとおり。q35（`pc-q35-11.1`）、OVMF（Secure Boot。`efidisk0` は `efitype=4m,ms-cert=2023k,pre-enrolled-keys=1`）、TPM 2.0、4 コア（`x86-64-v2-AES`）、メモリ 8 GB。起動順 `order=scsi0;sata0`。Windows の ISO は `sata0`、virtio-win は `sata1`、設定 CD は `sata2` |
| 変数ファイル | `windows-server-2025-eval.pkrvars.hcl`（image 4、`ServerDatacenterEval`、`Server`）。変数を使ったビルドでは、README の 3 行を書いた変数ファイルを重ねた |

最初の試験の 2 つのビルドの違いは、Windows の ISO（`windows_iso_file`）だけです。2 つを同時に動かすため、`vm_id`、`build_ip`、`template_name` も別の値にしました。

## 加工した ISO

| | 元の ISO | 加工した ISO |
|---|---|---|
| ファイルシステム | UDF（ISO 9660 から見えるのは `README.TXT` だけ） | ISO 9660、Joliet、Rock Ridge。UDF はない |
| El Torito の BIOS の起動エントリ | `boot/etfsboot.com` | `/boot/etfsboot.com`（LBA 370） |
| El Torito の UEFI の起動エントリ | ファイルとして見えない起動イメージ | `/efi/microsoft/boot/efisys_noprompt.bin`（LBA 372） |
| `sources/` のイメージ | `install.wim`（7,369,286,480 バイト） | `install.swm`（3,972,517,967 バイト）と `install2.swm`（3,365,166,676 バイト） |
| イメージの中身 | 4 つ: 1 `ServerStandardEval` Server Core、2 `ServerStandardEval` Server、3 `ServerDatacenterEval` Server Core、4 `ServerDatacenterEval` Server | 同じ 4 つ（wimlib-imagex の `info` で、分ける前と後を比べた） |
| BCD | UEFI 用 `efi/microsoft/boot/bcd`、BIOS 用 `boot/bcd` | 同じ（SHA-256 が一致: UEFI 用 `a52ed94192bc7de1bcb06d3595adadf1006b427048bb9c0856f5783d55bd3b45`、BIOS 用 `c16066ec8b606755d65455595955ac4290de817075a74c4ab9fad79cfbab4f5f`） |

- ISO 9660 は、4 GiB 以上のファイルを 1 つの範囲に置けません。そのため、`install.wim` を wimlib で 3800 MiB ごとに分けました。Windows のセットアップは、分けたイメージから image 4 を入れました（②）
- 元の ISO の UDF は残りません。UDF を前提にする使い方は試していません
- 元の ISO の SHA-256 は、加工の前後で同じでした

## 手順と出力

出力は、記録から抜き出したものです。検証環境に固有の値は置き換えました。作業用のフォルダーのパスは `<作業用>`、ISO のファイル名は `<元の ISO>` と `<新しい ISO>`、VM ID は `<VM ID>` です。ほかは出力のままです。記録の全体（画面の画像を含む）は、リポジトリに入れていません。

### 1. ISO を作る（Packer の端末）

道具は Ubuntu のパッケージ（`apt`）で入れました。元の ISO は、Proxmox のノードから作業用のフォルダーに写し（SHA-256 がノードと同じことを確認）、読み取り専用（`chmod 444`）にしてから使いました。

```bash
sudo apt install xorriso p7zip-full wimtools
sh host/make-noprompt-iso.sh <元の ISO> <新しい ISO>
```

出力（進み具合の行などを `…` にしました）:

```text
Extracting <作業用>/<元の ISO> (read only).
Images in sources/install.wim:
Image Count:    4
Index:                  1
Name:                   Windows Server 2025 SERVERSTANDARDCORE
Edition ID:             ServerStandardEval
Installation Type:      Server Core
（Index 2〜4 は上の表のとおり）
Splitting sources/install.wim (7369286480 bytes) into parts of 3800 MiB.
…
Finished splitting "<作業用>/.noprompt-iso.6xrrv3KR/tree/sources/install.wim"
Images in sources/install.swm:
Image Count:    4
（Index 1〜4 は分ける前と同じ）
Writing <作業用>/<新しい ISO> (UEFI boot entry: efi/microsoft/boot/efisys_noprompt.bin; BIOS boot entry: boot/etfsboot.com).
xorriso 1.5.6 : RockRidge filesystem manipulator, libburnia project.
…
xorriso : WARNING : -volid text is too long for Joliet (21 > 16)
xorriso : WARNING : -volid text does not comply to ISO 9660 / ECMA 119 rules
…
ISO image produced: 4042024 sectors
Written to medium : 4042024 sectors at LBA 0
Writing to 'stdio:<作業用>/<新しい ISO>.part' completed successfully.

El Torito catalog  : 369  1
El Torito cat path : /boot.catalog
El Torito images   :   N  Pltf  B   Emul  Ld_seg  Hdpt  Ldsiz         LBA
El Torito boot img :   1  BIOS  y   none  0x0000  0x00      8         370
El Torito boot img :   2  UEFI  y   none  0x0000  0x00   2880         372
El Torito img path :   1  /boot/etfsboot.com
El Torito img path :   2  /efi/microsoft/boot/efisys_noprompt.bin
SHA-256 of the original: 75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331
SHA-256 of <作業用>/<新しい ISO>: ddeed34f7bade8e77d730f8fcbe8a87b2c7e6dbc4487f3c079f78ede64c16f03
```

- xorriso の 2 つの警告は、ボリューム名 `SSS_X64FREE_JA-JP_DV9`（元の ISO のもの）の長さと文字についてです。xorriso はそのまま書き、セットアップには影響しませんでした
- この実行のあと、`Writing` の行に UDF がないことを書き足しました。変えたのは表示だけです

止まる場合も確かめました。どれも、何も書かずに止まります。

| 条件 | 終了コード | 表示 |
|---|---|---|
| `efisys_noprompt.bin` のない ISO（試験用に作った小さな ISO） | 65 | `<ISO> has no efi/microsoft/boot/efisys_noprompt.bin; this ISO cannot boot without the prompt this way. Nothing was written.` |
| `install.wim` が 4 GiB 以上で、wimlib-imagex がない（`PATH` から外した） | 69 | `sources/install.wim is 7369286480 bytes, too large for ISO 9660 in one piece, and wimlib-imagex is missing: sudo apt install wimtools` |
| 出力のファイルがすでにある | 73 | `<出力> exists; give a new file name.` |

この 3 つは `tests/test_template.py` でも確かめます（代わりの `7z` と `xorriso` を使い、ISO は使いません）。

### 2. Proxmox に置く

SSH でノードに root で入り、ISO 用のストレージのフォルダー（既定の `local` なら `/var/lib/vz/template/iso/`）に一時的な名前で写してから名前を変え、ノードで SHA-256 を確かめました（`ddeed34f…`、端末と同じ）。

### 3. ビルドする（Packer の端末）

作業用の写し（`private/`、`media/`、`docs/` を除く）で、`windows.pkr.hcl` の `boot_command` を `boot_command = []` にしました。ほかは変えていません。今のリポジトリでは、変数ファイルに `windows_iso_noprompt = true` を書くと、同じ設定になります（「[6. 変数を使ったビルド](#6-変数を使ったビルド)」）。トークンの秘密は、ファイルから環境変数 `PROXMOX_TOKEN` に読み込み、表示していません。`$REPO` はリポジトリのパスです。`<VM ID>`、`<build_ip>`、`<テンプレート名>` には、2 つのビルドで別々の値を入れました。

```bash
export SSL_CERT_FILE=<Proxmox の CA 証明書>   # 端末が API の証明書を信頼していないとき
# 元の ISO（変数ファイルの windows_iso_file のまま）
sh host/build.sh -timestamp-ui -var-file=$REPO/private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl \
  -var cloudbase_init_msi=$REPO/media/CloudbaseInitSetup_1_1_9_x64.msi \
  -var vm_id=<VM ID> -var build_ip=<build_ip> -var template_name=<テンプレート名>
# 加工した ISO
sh host/build.sh -timestamp-ui -var-file=$REPO/private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl \
  -var cloudbase_init_msi=$REPO/media/CloudbaseInitSetup_1_1_9_x64.msi \
  -var windows_iso_file=local:iso/<新しい ISO> \
  -var vm_id=<VM ID> -var build_ip=<build_ip> -var template_name=<テンプレート名>
```

Packer の出力（抜粋）。どちらにも、ふだんのビルドにある `Waiting 3s for boot` と `Typing the boot command` の行はありません。

```text
# 元の ISO
2026-12-22T00:22:07+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T00:22:12+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
Cancelling build after receiving interrupt
2026-12-22T00:29:34+09:00: ==> windows.proxmox-iso.windows: Stopping VM
2026-12-22T00:29:36+09:00: ==> windows.proxmox-iso.windows: Deleting VM
2026-12-22T00:29:38+09:00: ==> windows.proxmox-iso.windows: Deleted generated ISO from local:iso/packer4124736730.iso
2026-12-22T00:29:38+09:00: Build 'windows.proxmox-iso.windows' errored after 7 minutes 9 seconds: build was cancelled

# 加工した ISO
2026-12-22T00:24:05+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T00:24:09+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
2026-12-22T00:31:10+09:00: ==> windows.proxmox-iso.windows: Connected to WinRM!
2026-12-22T00:33:35+09:00: ==> windows.proxmox-iso.windows: 2026-12-21T15:33:27.0838181Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T00:34:10+09:00: ==> windows.proxmox-iso.windows: ServerDatacenterEval Server build 26100.32230: the checks passed.
2026-12-22T00:34:29+09:00: ==> windows.proxmox-iso.windows: 2026-12-21T15:34:20.7144032Z Sysprep runs in a scheduled task; the VM shuts down when it succeeds.
2026-12-22T00:35:58+09:00: Build 'windows.proxmox-iso.windows' finished after 11 minutes 10 seconds.
<sensitive> windows.proxmox-iso.windows: A template was created: <VM ID>
```

元の ISO のビルドは、Packer の子プロセス（`packer build` が起動する、もう 1 つの `packer build`）に SIGINT を送って止めました。親のプロセスに送った SIGINT では、止まりませんでした。端末で Ctrl+C を押すと、両方に届きます。

### 4. 画面と ISO の読み出しを記録する（ノードの root）

VM が動き始めてから、次の 2 つを繰り返し記録しました。

```bash
VMID=<VM ID>   # Packer が作った VM
# 画面を PPM で書き出す（端末で PNG に変換して見た）
printf 'screendump /tmp/pwt-shot.ppm\n' | qm monitor "$VMID"
# ドライブごとの読み出し量（QMP の query-blockstats）。sata0 が Windows の ISO、scsi0 が仮想ディスク
perl -MPVE::QemuServer::Monitor -e '
  my $r = PVE::QemuServer::Monitor::mon_cmd(shift, "query-blockstats");
  print join(" ", map { "$_->{qdev} rd=$_->{stats}{rd_bytes}" } grep { ($_->{qdev} // "") =~ /^(sata0|scsi0)$/ } @$r), "\n"' "$VMID"
```

`qm monitor` の `info blockstats` は、この版ではドライブの名前を出さないため、QMP で読みました。

加工した ISO の、ISO の読み出し量（抜粋）:

| 秒 | `sata0` の読み出し（バイト） | 画面 |
|---|---|---|
| 3 | 40,960 | Proxmox のロゴ、「Start boot option」 |
| 5 | 686,401,536 | Proxmox のロゴ（`boot.wim` の大きさを超えた） |
| 23 | 985,872,384 | 「Windows Server のインストール中 7% 完了しました」 |
| 172 | 8,139,986,944 | 「… 60% 完了しました」 |
| 257 | 8,139,986,944 | インストールの画面 |
| 269 | 8,140,027,904 | 黒い画面（再起動） |
| 283 | 8,140,062,720 | 黒い画面に回転する印（セットアップの画面ではない） |
| 695 | 8,140,419,072 | （Sysprep のあと、VM が止まる直前） |

### 5. 今の版でのやり直し

手順 1〜4 と同じで、ビルドは加工した ISO の 1 つだけです。作業用の写しは今のリポジトリから作り、`boot_command = []` だけを変えました。ISO を作るコマンドは、289 秒かかり、終了コード 0 で終わりました。ISO をノードに置いたあとの SHA-256 は、端末と同じでした（`015f0646…`）。

ISO を作ったときの出力（抜粋）:

```text
Splitting sources/install.wim (7369286480 bytes) into parts of 3800 MiB.
Writing <作業用>/<新しい ISO> as ISO 9660 with Joliet and Rock Ridge; unlike the original, it has no UDF file system (UEFI boot entry: efi/microsoft/boot/efisys_noprompt.bin; BIOS boot entry: boot/etfsboot.com).
xorriso : WARNING : -volid text is too long for Joliet (21 > 16)
xorriso : WARNING : -volid text does not comply to ISO 9660 / ECMA 119 rules
El Torito img path :   1  /boot/etfsboot.com
El Torito img path :   2  /efi/microsoft/boot/efisys_noprompt.bin
SHA-256 of the original: 75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331
SHA-256 of <作業用>/<新しい ISO>: 015f06466d0a8536eef43bcfdbf693e053d1814bcb6fc53cf83077bc270e8b81
```

Packer の出力（抜粋）:

```text
2026-12-22T22:54:29+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T22:54:31+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
2026-12-22T23:01:24+09:00: ==> windows.proxmox-iso.windows: Connected to WinRM!
2026-12-22T23:03:37+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:03:35.3109073Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T23:03:45+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:03:43.3006312Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T23:03:51+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:03:51.2250345Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T23:04:10+09:00: ==> windows.proxmox-iso.windows: ServerDatacenterEval Server build 26100.32230: the checks passed.
2026-12-22T23:04:28+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:04:27.4707076Z Sysprep runs in a scheduled task; the VM shuts down when it succeeds.
2026-12-22T23:05:55+09:00: ==> windows.proxmox-iso.windows: VM <VM ID> has shut down.
2026-12-22T23:05:55+09:00: ==> windows.proxmox-iso.windows: Converting VM to template
2026-12-22T23:05:59+09:00: Build 'windows.proxmox-iso.windows' finished after 12 minutes 38 seconds.
<sensitive> windows.proxmox-iso.windows: A template was created: <VM ID>
```

ISO の読み出し量（抜粋）:

| 秒 | `sata0` の読み出し（バイト） |
|---|---|
| 6 | 686,401,536 |
| 176 | 8,140,605,440 |
| 264 | 8,140,605,440 |
| 293 | 8,140,763,136 |
| 659 | 8,141,037,568（Sysprep のあと、VM が止まる前の最後の記録） |

### 6. 変数を使ったビルド

ISO は、手順 1 と同じく作りました。元の ISO は、ノードから作業用のフォルダーに写し、SHA-256 がノードと同じこと（`75731fed…`）を確かめ、読み取り専用にしてから使いました。ISO を作るコマンドは、238 秒かかり、終了コード 0 で終わりました。手順 2 と 3 の代わりに、README の「[Windows の ISO に合わせる](../README.ja.md#windows-の-iso-に合わせる)」のとおり、Packer に ISO を送らせました。

ISO を作ったときの出力（抜粋）:

```text
Splitting sources/install.wim (7369286480 bytes) into parts of 3800 MiB.
Writing <作業用>/<新しい ISO> as ISO 9660 with Joliet and Rock Ridge; unlike the original, it has no UDF file system (UEFI boot entry: efi/microsoft/boot/efisys_noprompt.bin; BIOS boot entry: boot/etfsboot.com).
xorriso : WARNING : -volid text is too long for Joliet (21 > 16)
xorriso : WARNING : -volid text does not comply to ISO 9660 / ECMA 119 rules
ISO image produced: 4042024 sectors
El Torito img path :   1  /boot/etfsboot.com
El Torito img path :   2  /efi/microsoft/boot/efisys_noprompt.bin
SHA-256 of the original: 75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331
SHA-256 of <作業用>/<新しい ISO>: 693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3
```

評価版の変数ファイルに重ねた、3 行の変数ファイル（SHA-256 は、上の出力の最後の行の値）:

```hcl
windows_iso_path     = "<作業用>/<新しい ISO>"
windows_iso_checksum = "sha256:693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3"
windows_iso_noprompt = true
```

リポジトリの直下で実行しました。作業用の写しは使っていません。トークンの秘密は、ファイルから環境変数 `PROXMOX_TOKEN` に読み込み、表示していません。

```bash
export SSL_CERT_FILE=<Proxmox の CA 証明書>   # 端末が API の証明書を信頼していないとき
export CHECKPOINT_DISABLE=1                   # Packer の更新の確認を止める
sh host/build.sh -timestamp-ui \
  -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl \
  -var-file=<3 行の変数ファイル> \
  -var=vm_id=<VM ID> -var=template_name=<テンプレート名>
```

Packer の出力（抜粋）。`Starting VM` と `Waiting for WinRM to become available...` の間に、`Waiting 3s for boot` と `Typing the boot command` の行はありません。

```text
2026-12-22T23:56:42+09:00: ==> windows.proxmox-iso.windows: Retrieving ISO
2026-12-22T23:56:42+09:00: ==> windows.proxmox-iso.windows: Trying <作業用>/<新しい ISO>
2026-12-22T23:56:42+09:00: ==> windows.proxmox-iso.windows: Trying <作業用>/<新しい ISO>?checksum=sha256%3A693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3
2026-12-22T23:56:45+09:00: ==> windows.proxmox-iso.windows: <作業用>/<新しい ISO>?checksum=sha256%3A693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3 => <作業用>/<新しい ISO>
2026-12-22T23:57:01+09:00: ==> windows.proxmox-iso.windows: Uploaded ISO to local:iso/<新しい ISO>
2026-12-22T23:57:05+09:00: ==> windows.proxmox-iso.windows: Creating VM
2026-12-22T23:57:07+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T23:57:09+09:00: ==> windows.proxmox-iso.windows: Using WinRM communicator to connect: <build_ip>
2026-12-22T23:57:09+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
2026-12-23T00:03:53+09:00: ==> windows.proxmox-iso.windows: Connected to WinRM!
2026-12-23T00:06:02+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:00.2733715Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-23T00:06:08+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:08.1459313Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-23T00:06:16+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:16.0247469Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-23T00:06:34+09:00: ==> windows.proxmox-iso.windows: ServerDatacenterEval Server build 26100.32230: the checks passed.
2026-12-23T00:06:52+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:51.2287518Z Sysprep runs in a scheduled task; the VM shuts down when it succeeds.
2026-12-23T00:08:18+09:00: ==> windows.proxmox-iso.windows: VM <VM ID> has shut down.
2026-12-23T00:08:18+09:00: ==> windows.proxmox-iso.windows: Converting VM to template
2026-12-23T00:08:22+09:00: Build 'windows.proxmox-iso.windows' finished after 12 minutes 51 seconds.
<sensitive> windows.proxmox-iso.windows: A template was created: <VM ID>
```

画面と ISO の読み出し量は、手順 4 と同じ方法で記録しました（間隔は「[変数を使ったビルド](#変数を使ったビルド)」のとおり）。

ISO の読み出し量（抜粋）:

| 秒 | `sata0` の読み出し（バイト） |
|---|---|
| 7 | 686,401,536 |
| 170 | 8,140,519,424 |
| 256 | 8,140,519,424 |
| 268 | 8,140,595,200 |
| 657 | 8,140,951,552（Sysprep のあと、VM が止まる前の最後の記録） |

## 未検証のこと

### 正規ライセンスの Windows Server 2025 の ISO

報告のあった ISO での ①②③ と、その ISO で止まった理由は、確かめていません。この検証環境に、その ISO がないためです。評価版での合格を、正規版での確認とはしません。

再現の手順:

1. README の「[イメージ番号と言語の確認](../README.ja.md#イメージ番号と言語の確認)」のとおり、ISO の image 番号を確かめ、`private/` の変数ファイルを用意します
2. `sh host/make-noprompt-iso.sh <正規版の ISO> <新しい ISO>` を実行します。終了コード 65（`efisys_noprompt.bin` がない）なら、この方法は使えません。出力の `El Torito img path : 2 UEFI` が `/efi/microsoft/boot/efisys_noprompt.bin` であること、分ける前と後のイメージの一覧が同じことを記録します
3. README の「[Windows の ISO に合わせる](../README.ja.md#windows-の-iso-に合わせる)」のとおり、変数ファイルで新しい ISO と SHA-256 を指定し、`windows_iso_noprompt = true` を書きます
4. 比べるための元の ISO のビルドでも、`windows_iso_noprompt = true` にして、キーを送らないようにします
5. 元の ISO と新しい ISO を 1 つずつビルドします。上の手順 4 で、画面と `sata0` の読み出し量を記録します
6. 合格の条件は ①②③ です。元の ISO は、比べるために、セットアップが始まらないことを確かめたら止めます
7. Windows Boot Manager のメニューが出たら、その画面を残し、自動で進むまでの秒数が出ているか、キーなしで進むかを記録します。BCD を、下の評価版の値と比べます

### そのほか

- `windows_iso_checksum` が ISO と合わないときに、送る前に止まること。変数を使ったビルドでは、合う値だけを使いました。確かめるには、値を 1 文字変えて手順 6 のコマンドを実行し、`Uploaded ISO` の行より前に止まるかを見ます
- BIOS（SeaBIOS）での起動。加工した ISO にも BIOS の起動エントリを残しましたが、テンプレートは UEFI だけなので、試していません
- Windows 11 の ISO の加工
- UDF のない ISO を、Windows のセットアップ以外で使うこと

## 評価版の ISO の BCD

正規版の ISO と比べるために、評価版の ISO の UEFI 用の BCD（`efi/microsoft/boot/bcd`）を、読み取りだけの小さなスクリプトで読みました（リポジトリには入れていません）。要素の名前は、Microsoft の BCD の資料（[BcdBootMgrElementTypes](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/bcd/bcdbootmgrelementtypes)、[BcdOSLoaderElementTypes](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/bcd/bcdosloaderelementtypes)、[BcdLibraryElementTypes](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/bcd/bcdlibraryelementtypes)）によります。

| オブジェクト | 要素 | 値 |
|---|---|---|
| Windows Boot Manager | `BcdBootMgrObjectList_DisplayOrder`（`0x24000001`） | Windows Setup の 1 つだけ |
| Windows Boot Manager | `BcdBootMgrObject_DefaultObject`（`0x23000003`） | Windows Setup |
| Windows Boot Manager | `BcdBootMgrInteger_Timeout`（`0x25000004`） | 30（秒） |
| Windows Boot Manager | `BcdBootMgrBoolean_DisplayBootMenu`（`0x26000020`） | なし |
| Windows Setup | `BcdLibraryString_Description`（`0x12000004`） | `Windows Setup` |
| Windows Setup | `BcdOSLoaderBoolean_EmsEnabled`（`0x260000B0`） | 1 |
| Windows Setup | `BcdOSLoaderBoolean_WinPEMode`（`0x26000022`） | 1 |
| EMS の設定（`{0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9}`） | `BcdLibraryBoolean_EmsEnabled`（`0x16000020`） | 1 |

- 評価版でも、Windows Setup のエントリは EMS が有効でした。報告の画面の「[EMS Enabled]」だけでは、正規版の BCD が違うとは言えません
- 評価版では、表示する項目は Windows Setup の 1 つだけで、メニューを必ず出す要素（`DisplayBootMenu`）はありませんでした。この評価版では、キーを送ってもメニューは出ませんでした（上の「結果」）
- BCD は `7z x <ISO> efi/microsoft/boot/bcd` で取り出せます。中身は、レジストリのハイブを読む道具（例: `libhivex-bin` の `hivexregedit --export`。この記録では使っていません）で読めます

## 記録に載せないもの

- トークンの秘密、ビルドのパスワード、プロダクトキー。Packer の出力では、ビルドのパスワードは出ず、成果物の行は `<sensitive>` になります。この記録とリポジトリ（`private/` を除く）にトークンの秘密がないことを、`grep -F -f`（値をファイルで渡す形）で確かめました
- 検証環境に固有の値（VM ID、IP アドレス、ファイルの名前と置き場所）。出力では `<VM ID>` などに置き換えました
- 評価版でない ISO の中身やキー（この記録では使っていません）
