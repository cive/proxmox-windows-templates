# 確認状況

**日本語** | [English](test-status.md)

このリポジトリのテンプレートを、実機でどこまで確かめたかの記録です。手順は [README](../README.ja.md) と「[クローンの作り方と最初の接続](clones.ja.md)」にあります。

## 確かめた環境

| もの | 版 |
|---|---|
| Proxmox VE | 9.3.1（カーネル 7.0.14-30-pve） |
| Packer | 1.15.4（Proxmox プラグイン 1.2.4） |
| Packer の端末、管理用の端末 | Ubuntu 24.04（WSL 2） |
| Windows Server 2025 | Datacenter の評価版 26100.32230（日本語） |
| Windows 11 Enterprise | 評価版 26300.9457（日本語） |
| virtio-win | 0.1.302 |
| cloudbase-init | 1.1.9 |
| Ansible（2026-12-20 の確認） | ansible-core 2.21.7、pywinrm 0.5.0、ansible.windows 3.9.2 |
| Terraform（2026-12-20 の確認） | Terraform 1.15.7、bpg/proxmox 0.127.0 |
| ISO の加工（2026-12-21〜23 の確認） | xorriso 1.5.6、7-Zip 23.01、wimlib-imagex 1.14.4 |

Proxmox VE は、Hyper-V の中で入れ子にして動かしました。メモリ 32 GB（固定）、プロセッサ 12 個、ディスク 400 GB で、入れ子の仮想化と MAC アドレスのスプーフィングを有効にした Hyper-V の VM です。Proxmox のない PC でも、同じ形で試せます。ノードのブリッジは `vmbr0` だけ（VLAN なし）です。

## テンプレートごとに 1 台の複製（以前の記録）

2 つのテンプレートから 1 台ずつ複製して確かめた、以前の記録です。下の「[2026-12-20 の確認](#2026-12-20-の確認)」とは分けて記録しています。

| 手順 | 結果 |
|---|---|
| メディアの取得 | `host/fetch-cloudbase-init.sh` で GitHub から取得した MSI でビルドしました。再実行、ハッシュの違うファイルがあるとき、照合の失敗、Ctrl+C も確かめました |
| ビルド | `host/build.sh` で 2 つをビルド。VM の作成からテンプレートになるまで、Windows Server 2025 が約 11〜12 分、Windows 11 が約 13〜14 分（2 つを同時に動かしても、ほぼ同じ）。Sysprep の開始から VM が止まるまで 1 分前後。`host/build.sh` の一時フォルダーはビルドのあとに残りません。失敗と Ctrl+C のときも消えることは、Packer の代わりの小さなスクリプトで確かめました |
| 複製と初回起動 | `qm clone`、`qm set`、`qm start` で 2 つのテンプレートを複製。起動から約 1 分半で固定アドレスが付き、ゲストエージェントを通して Proxmox にも表示されました。ビルド用の証明書、リスナー、ファイアウォール規則、応答ファイル、Sysprep のタスク、Packer の一時ファイルが残っていないこと、有効なアカウントが Administrator だけであること（Windows 11 では `defaultuser0` を消したこと）を確かめました。最初の接続（HTTP 5985、NTLM、暗号化あり）で Administrator としてサインインでき、暗号化なしの接続と違うパスワードは拒否されます。最初の接続の前に再起動しても、アドレスとパスワードは変わりません |
| 構成管理ツールからの構成 | 以前の版のテンプレートのクローン 3 台に、最初の接続から Ansible で Active Directory を構築（HTTPS への切り替え、cloudbase-init の無効化、ドメイン参加）。そのあと `cipassword` と Cloud-Init のドライブを外して再起動し、構成の再実行で変更なし（`changed=0`）、検証も成功。今の版では、まだ通していません |
| 評価版の毎時シャットダウン | Windows 11 Enterprise 評価版 26300.9457 は、評価期間の終わりを過ぎたビルドで、起動のたびに約 1 時間で電源が切れました（[うまくいかないとき](../TROUBLESHOOTING.ja.md#評価版の毎時シャットダウン)） |

## 2026-12-20 の確認

上の環境で、このリポジトリでビルドした Windows 11 Enterprise 評価版のテンプレート（`tmpl-win11-eval`、説明の `Built` は 2026-12-19 15:12 UTC）を使いました。時刻は日本時間です。

### 2 台のクローン

同じテンプレートから 2 台を完全に複製し、別々の固定 IP と初期パスワードを入れて、VM ID ごとに確かめました。手順、記録、背景（Proxmox フォーラムの 2020 年の報告との関係）は「[2 台のクローンの試験](clone-test.ja.md)」にあります。

| 合格の条件 | VM A | VM B |
|---|---|---|
| ① ゲストエージェントが指定の IP を報告する | 合格（起動から 1 分 30 秒） | 合格（起動から 1 分 31 秒） |
| ② その VM の資格情報で `win_ping` が通る | 合格 | 合格 |
| ③ 再起動のあとも ① と ② が通る | 合格 | 合格 |

- もう一方の VM のパスワードは、どちらも拒否されました
- 再起動の直後の `win_ping` は、WinRM が遅れて開くため、2 台とも時間切れで失敗しました。約 2 分後にやり直して通りました（「[再起動のあとの WinRM](clones.ja.md#再起動のあとの-winrm)」）
- Windows のホスト名は、どちらも Windows が付けた `WIN-` で始まる名前で、VM 名とは一致しません（合否に入れていません）

### Terraform

bpg/proxmox で、同じテンプレートから複製しました。値を直接書いた構成と、[`docs/examples/terraform`](examples/terraform/) のサンプルそのものを使っています。

| 構成 | 確かめたこと | 結果 |
|---|---|---|
| 値を直接書いた構成 | `terraform apply` | 1 分 32 秒で完了。そのときには WinRM にも届き、`cipassword` のパスワードで `win_ping` が通った |
| 値を直接書いた構成 | `interface` を書かない構成（起動はしない） | テンプレートの `ide0` が使われ、2 つ目の Cloud-Init のドライブはできなかった |
| サンプル | `terraform test` | 合格。VM を作ってから消すまで 2 分 25 秒 |
| サンプル | `terraform apply`（`ipv4_gateway` あり）、`terraform plan`、`terraform destroy` | apply は 2 分 14 秒。5 秒後に `win_ping` が通り、別のパスワードは拒否された。Windows のデフォルト ゲートウェイは `ipv4_gateway` の値。plan は「No changes」、destroy は 8 秒 |

サンプルの apply のあと、IP の報告から約 20 秒後の `qm guest exec` が `got timeout` で失敗し、24 秒後のやり直しで答えました。下の「[最初の起動と、ゲストの中の読み方](#最初の起動とゲストの中の読み方)」と同じ現象です。理由は「[ゲストエージェントが一時的に答えない理由](#ゲストエージェントが一時的に答えない理由)」にあります。

テンプレートの設定が残ること、`on_boot` の既定、state のパスワードなどは「[Terraform で複製する](clones.ja.md#terraform-で複製する)」にあります。

### 後片づけと、cloudbase-init のやり直し

- README の後片づけの 2（cloudbase-init を止めて無効にする）と 5（VM を止めて `cipassword` と Cloud-Init のドライブを外す）を、この順で行いました。起動し直したあとも同じパスワードで `win_ping` が通り、cloudbase-init は無効で止まったままでした
- cloudbase-init を有効にしたまま Cloud-Init の値を変えたときに、パスワードがどうなるかを確かめました。`cipassword` だけを外すと、乱数のパスワードになりました。前に使った値に戻しても、cloudbase-init はやり直しませんでした。VM 名を変えると、`cipassword` に戻りました。表は「[cloudbase-init が処理をやり直すとき](clones.ja.md#cloudbase-init-が処理をやり直すとき)」にあります
- WinRM のサービスは「自動（遅延開始）」で、再起動のあと Windows の起動から 128 秒で動き出しました（2 台とも）

### 最初の起動と、ゲストの中の読み方

別のクローンで、「[うまくいかないとき](../TROUBLESHOOTING.ja.md#ゲストの中を読む)」の `ga_text`、ふつうの状態の出力、WinRM のリスナーとファイアウォール規則を確かめました。このクローンには `cipassword` を入れず、WinRM には接続していません。

最初の起動の流れは次のとおりでした。ノードの時刻と Windows の時刻（イベント ログとログ ファイル）は、数秒ずれていることがあります。

1. 16:22:01（ノード）: `qm start`
2. 16:22:07（Windows）: Windows が起動。16:22:40〜16:22:55 に、Windows のセットアップが Windows の中で 1 回再起動
3. 16:23:05（Windows）: QEMU ゲストエージェントが起動
4. 16:23:15〜16:23:19（Windows）: `Initialize-Clone.ps1` が、ビルド用の設定を消し、WinRM のリスナーを開き、cloudbase-init を起動
5. 16:23:22〜16:23:24（Windows）: cloudbase-init が、パスワード、IP、ボリュームを処理して止まる
6. 16:23:29（ノード）: 待機のループが IP を確認

IP を確かめた直後の `qm guest exec` は `got timeout` で失敗し、そのあと約 20 秒、`QEMU guest agent is not running` が続きました。ゲストエージェントのログでは、`guest-exec` を受け取ってから（16:23:27、Windows）次の問い合わせに答えるまで（16:23:51、Windows）約 24 秒あき、その間もプロセスは動き続けていました。その間の 16:23:39（Windows）に、System ログには `wdcp.microsoft.com` の名前解決の時間切れ（DNS Client のイベント 1014）が残っていました。理由は、次の節で確かめました。

### ゲストエージェントが一時的に答えない理由

上の「Terraform」と「最初の起動と、ゲストの中の読み方」で見た、ゲストエージェントがしばらく答えない現象を、捨てるクローンで調べました（Windows 11 Enterprise 評価版 3 台、Windows Server 2025 Datacenter 評価版 1 台）。この環境では、クローンの DNS サーバーが問い合わせに答えません。

| クローン | 条件 | 実行したもの | ゲストエージェント |
|---|---|---|---|
| Windows 11 (1) | IP が出てから 2 分後。それまでの `ping` 49 回にはすべて応答 | 最初の `qm guest exec`（`cmd.exe`） | 12.1 秒止まる |
| Windows 11 (1) | 続けて | 署名のない新しいプログラム | 12.6 秒止まる |
| Windows 11 (1) | DNS サーバーを 127.0.0.1 に変える（名前解決がすぐ失敗する） | 署名のない新しいプログラム | 止まらない |
| Windows 11 (1) | DNS サーバーを戻して再起動 | 再起動のあとの最初の `qm guest exec` | 止まらない |
| Windows 11 (1) | スマート アプリ コントロールを Off にして再起動 | 署名のない新しいプログラム | 止まらない |
| Windows 11 (2) | Cloud-Init の `nameserver` を 127.0.0.1 にする | 最初の `qm guest exec` | 止まらない |
| Windows 11 (3) | 何も変えない | 最初の `qm guest exec`。評価モードのまま再起動したあとの、署名のない新しいプログラム | 止まらない（問い合わせが 1 秒以内に失敗） |
| Windows 11 (3) | スマート アプリ コントロールを Off にして再起動 | 署名のない新しいプログラム | 止まらない |
| Windows Server 2025 | 何も変えない | 最初の `qm guest exec`。署名のない新しいプログラム | 止まらない |

分かったこと:

- クローン (1) で止まった 2 回とも、ゲストエージェントが `guest-exec` を受け取った直後に、Defender のクラウド保護（MAPS）への問い合わせが始まり、名前を解決できないエラー（0x80072ee7）で終わりました。その時刻に、Defender の記録（イベント 5007 の `LastMAPSFailureTime`）が更新され、ゲストエージェントは、ためていた `ping` にまとめて答えました。2 回目は DNS クライアントのログも取り、Defender（`MsMpEng.exe`）によるクラウド保護の宛先 `wdcp.microsoft.com` の名前解決が、DNS サーバーが答えないため 12.0 秒で時間切れになったことを確かめました。続く `wdcpalt.microsoft.com` の名前解決は、数ミリ秒で失敗しました
- この Windows 11 のテンプレートでは、スマート アプリ コントロールが評価モード（`Get-MpComputerStatus` の `SmartAppControlState` が `Eval`）です。スマート アプリ コントロールは、アプリを実行するとき、その情報を Microsoft の Defender のクラウド サービスに送ります（[Microsoft のサポート](https://support.microsoft.com/en-us/topic/what-is-smart-app-control-285ea03d-fa88-4d56-882e-6698afdb7003)）。評価モードの Windows 11 では、署名のない新しいプログラムを起動すると Defender がクラウドに問い合わせましたが、Off にした Windows 11 と、スマート アプリ コントロールが Off の Windows Server 2025 では問い合わせませんでした
- ゲストエージェントがコマンドを起動するときに使う補助プログラム（`C:\Program Files\Qemu-ga\gspawn-win64-helper-console.exe`）には、署名がありません。クローンで最初の `qm guest exec` のときだけ止まり、2 回目からと再起動のあとは止まらないことから、問い合わせはこの補助プログラムの初めての起動で起き、その結果は再起動のあとも残ると考えられます（問い合わせたファイルの名前は、ログに残っていません）
- 止まる長さは、名前解決が時間切れを待つかどうかで変わります。名前解決がすぐ失敗したとき（127.0.0.1 のときと、クローン (3)）は止まらず、クローン (1) では時間切れ 1 回分の 12 秒でした。クローン (3) で名前解決がすぐ失敗した理由は、確かめていません。前の節の、24 秒止まったクローンでは、`guest-exec` の 12 秒後に `wdcp.microsoft.com` の名前解決の時間切れが記録されていましたが、残りの 12 秒に何を待っていたかは、記録に残っていません
- 同じ理由で、DNS サーバーが答えない環境の Windows 11 のクローンでは、署名のないプログラムを初めて起動するときにも、待たされることがあります（確かめたのは、ゲストエージェントから起動したときです）
- Terraform のサンプルの `terraform apply` と `terraform test` は、この現象に当たらずに終わりました。止まったのは、そのあとの最初の `qm guest exec` です
- スマート アプリ コントロールを Off にしたテンプレートのクローンでは、止まりませんでした（次の節）

### スマート アプリ コントロールを Off にしたテンプレート

`disable_smart_app_control = true` を付けて、Windows 11 Enterprise 評価版のテンプレートをビルドしました。そこから 1 台を完全に複製して確かめました。クローンの DNS サーバーは、上と同じく問い合わせに答えません。

| 確かめたこと | 結果 |
|---|---|
| ビルド | 13 分 51 秒で完了。ビルドのログに `Turned Smart App Control off (VerifiedAndReputablePolicyState was 2, now 0).` が出た |
| クローンの状態 | `SmartAppControlState` は `Off`、`VerifiedAndReputablePolicyState` は 0。クローンの 2 回の起動（セットアップ中と、そのあと）は、どちらもスマート アプリ コントロールのポリシーを読み込まなかった（CodeIntegrity のイベント 3099）。ビルド中の起動では、`VerifiedAndReputableDesktopEvaluation` を読み込んでいた |
| 最初の `qm guest exec` | IP が出た直後に実行し、1.5 秒で終わった。2 回目と同じ時間で、止まらなかった（評価モードのクローン (1) では、12.1 秒止まった） |
| 署名のない新しいプログラム | 2 つ起動し、1.6 秒と 1.5 秒で終わった。ゲストエージェントは、どちらも約 30 ミリ秒後に次の `ping` に答えた。2 つ目は、ほかの問い合わせが残っていないときに起動し、そのあと約 27 秒、Defender の名前解決とクラウド保護の失敗は 0 件だった |
| Microsoft Defender ウイルス対策 | `AntivirusEnabled` と `RealTimeProtectionEnabled` は `True` のまま |
| 最初の接続 | `cipassword` のパスワードで `win_ping` が通った |

- Defender のクラウドへの問い合わせが、すべてなくなるわけではありません。1 つ目のプログラムを作る PowerShell の実行中に、Defender が `wdcp.microsoft.com` の名前解決を始め、時間切れになりました（イベント 5007 も記録）。きっかけは確かめていません。その間もゲストエージェントは答え続け、途中で起動した 1 つ目のプログラムも待たされませんでした

### パスワードの扱い

- `qm config` は `cipassword` を `**********` と伏せ、`qm set` は `-cipassword <hidden>` と出します。`qm pending` にも出ません
- `/etc/pve/qemu-server/<VM ID>.conf`、`qm cloudinit dump <VM ID> user`、Cloud-Init のドライブの `meta_data.json` と `user_data` には、平文で入ります。`qm cloudinit dump` の `meta` と `network` には入りません
- この確認の記録には、パスワードとトークンの秘密が入っていないことを、`grep -F -f`（値をファイルで渡す形）で確かめました

### スクリプトと設定

- `host/fetch-cloudbase-init.sh`: 同じハッシュのファイルがすでにあるため取得せず、正常に終了しました
- `host/fetch-virtio-win.sh`: `Sys.AccessNetwork` のないトークンでは、HTTP 403 と、足りない権限を示す表示で止まりました。README の手順 1 の `WindowsTemplateMedia` を付けると、Proxmox が既存のファイルのハッシュを確かめて（「no need to download」）、正常に終了しました。`pveum acl delete` で元に戻ることも確かめました
- `packer validate`: Windows Server 2025・2022・2019 と Windows 11 Enterprise の評価版の変数ファイルで、エラーなし（Windows 11 は `-var disable_smart_app_control=true` を付けたときも）
- README の待機のループ: IP が出ていれば、すぐに終わりました。違うアドレスを指定すると、時間切れで「did not report」を出しました

### 評価版のライセンス

クローンの `SoftwareLicensingProduct` は、`Name` が `Windows(R), EnterpriseEval edition`、`LicenseStatus` が 5（Notification）、`GracePeriodRemaining` が 0 でした。クローンは起動から 1 時間以内に消したため、毎時シャットダウンそのものは、この確認では見ていません。

## 2026-12-21〜23 の確認

報告のあった 2 つの件を、評価版の ISO で確かめました。報告のあった ISO（Visual Studio サブスクリプションの Windows 11 Enterprise の 12 月版と、正規ライセンスの Windows Server 2025）では試していません（「[まだ確かめていないこと](#まだ確かめていないこと)」）。

| 確かめたこと | メディア | 結果 | 記録 |
|---|---|---|---|
| Sysprep の前の再起動待ち | Windows 11 Enterprise 評価版 26300.9457 | 上限を 3 回に固定していた版で、再起動が要らない、再起動で消える、上限まで残る、Windows が付けたフラグの 4 つの経路とも期待どおりだった。再起動で消える経路のテンプレートのクローンで、IP の報告と `win_ping` も通った。今の版（`max_pending_restarts`）は、手順の並びと値の範囲を Proxmox につながずに確かめ、実機では下のビルドで、再起動が要らない経路だけを通した | [Sysprep の前の再起動待ちの試験](pending-restart-test.ja.md) |
| キー入力のいらない起動 ISO（`host/make-noprompt-iso.sh`） | Windows Server 2025 Datacenter 評価版 26100.32230 | `install.wim` を 2 つの `.swm` に分け、UEFI の起動イメージを `efisys_noprompt.bin` にした ISO で、キーを送らずにセットアップが始まり、イメージを適用し、仮想ディスクから起動して、ビルドが最後まで通った（変更前の版で 1 回、今の版で 2 回）。3 回目は作業用の写しを使わず、README のクイックスタートのとおり、変数 `windows_iso_noprompt = true` と、端末から ISO を送る `windows_iso_path` で通した。元の ISO は、キーを送らないと起動しなかった | [キー入力のいらない起動 ISO の試験](noprompt-iso-test.ja.md) |

## 2026-12-28 の確認

Windows 11 のクローンに、コンソールから Administrator としてサインインすると、OOBE の「このデバイスを使うのはだれですか?」が出ました。インターネットにつながらない環境でも同じでした。[`clear-pending-oobe.yml`](examples/ansible/clear-pending-oobe.yml) を実行すると、出なくなりました（「[うまくいかないとき](../TROUBLESHOOTING.ja.md#サインインのあとに-oobe-のアカウント作成の画面が出る)」）。これより前の記録には、コンソールからのサインインがありません。

## Windows Server 2025 と Windows 11 の製品版の設定検証

Windows Server 2025 Datacenter（デスクトップ エクスペリエンス、Server Core）と Windows 11 Enterprise の 3 種類で `sh host/validate-profiles.sh --samples` と `sh host/validate-profiles.sh --private` を実行し、全件で `packer validate` が成功しました。`--private` では、一時ディレクトリに作った設定で Proxmox 上の ISO を指定しました。Windows ISO や実機は使っていません。[実行手順](../README.ja.md#3-種類の設定をまとめて検証する)

## まだ確かめていないこと

- Windows Server 2025 Datacenter の Server Core、Windows Server 2022・2019、Windows 10 Enterprise（22H2、LTSC 2021・2019）のビルド、Sysprep、テンプレートの複製と初回起動
- Visual Studio サブスクリプションで配布される ISO（Windows 11 Enterprise の business editions のメディアなど）と、ボリューム ライセンスの ISO からのビルド。サンプル（`*.pkrvars.hcl.sample`）と、`setup_product_key` と `product_key` の分け方は、`packer validate` と応答ファイルの生成までです。Packer の端末から ISO を送る `windows_iso_path` は、評価版から作ったキー入力のいらない ISO で 1 回だけ試しました
- 報告のあった 2 つの件。Visual Studio サブスクリプションの Windows 11 Enterprise の 12 月版の ISO で、Sysprep の前に再起動待ちが残る件と、正規ライセンスの Windows Server 2025 の ISO で、Windows Boot Manager の「Windows Setup [EMS Enabled]」で止まる件です。どちらも評価版でだけ試し、その結果をこれらの ISO での確認とはしていません。再現の手順は、それぞれの記録の「未検証のこと」（[再起動待ち](pending-restart-test.ja.md#未検証のこと)、[起動 ISO](noprompt-iso-test.ja.md#未検証のこと)）にあります
- ライセンス認証（MAK、KMS、Visual Studio サブスクリプションのキー）。上のビルドとは別の項目です。テンプレートは自動の認証を止めていて（`SkipAutoActivation`）、認証の方法は「[ビルドの詳細](build.ja.md#プロダクトキー)」に書いた説明だけです
- NIC が 2 枚以上のクローン、`vmbr0` 以外のブリッジ、VLAN タグ、DHCP、リンク クローン
- DNS サーバーは答えるがインターネットに出られない環境と、インターネットに出られる環境での、ゲストエージェントの一時的な停止（確かめたのは、DNS サーバーが答えない環境と、名前解決がすぐ失敗する環境です）
- `disable_smart_app_control` を、評価版でない Windows 11 のメディアや、スマート アプリ コントロールのない Windows（Windows Server、Windows 10）のビルドで使うこと。Off にしたクローンで、スマート アプリ コントロールを On に戻すこと
- Terraform で使うトークンの、必要最小限の権限
- Terraform のサンプルを、Terraform 1.15.7 以外の版や、Linux（WSL）以外の端末から使うこと
- 今の版のテンプレートでの、Ansible による Active Directory の構築（以前の版では確かめています）
- Proxmox VE 6.1 などの古い版。フォーラムで報告された不具合を、このリポジトリが直したとは言えません（「[2 台のクローンの試験](clone-test.ja.md#背景)」）
- 最初の起動で OOBE の値を片づける、今の版の `Initialize-Clone.ps1`。実機で確かめたのは、同じ値を片づけるプレイブックだけです。この版でビルドした Windows 11 のテンプレートを複製し、コンソールからサインインして確かめる必要があります

## 静的なテスト

Proxmox がなくても実行できる検査です。変更したときに実行します。

```bash
python3 -m unittest tests/test_template.py
packer fmt -check .
```

ゲストのスクリプトは、Windows PowerShell 5.1 の構文解析にかけます（Windows か WSL で実行します。WSL で `powershell.exe` が見つからないときは、`/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe` を使います）。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Test-PowerShellSyntax.ps1
```

`packer validate` は、Proxmox につながずに実行できます。`PROXMOX_TOKEN` に形式の合う値（例: `00000000-0000-0000-0000-000000000000`）を入れ、ビルドと同じように変数ファイルを 2 つ渡します。`cloudbase_init_msi` のファイルは Packer の端末に必要です（設定 CD に入れるファイルとして確かめられます）。Windows の ISO はなくても通ります。

Terraform のサンプルは、次のように確かめます。`terraform init` は、プロバイダーをレジストリから取得します。

```bash
terraform -chdir=docs/examples/terraform fmt -check
terraform -chdir=docs/examples/terraform init
terraform -chdir=docs/examples/terraform validate
```

2026-12-20 に PowerShell 5.1 の構文解析（8 ファイル）と Terraform のサンプルの `fmt -check` と `validate` が通りました。Server Core の設定例を追加したあと、`tests/test_template.py`（25 件）と `packer fmt -check .` が通りました。2026-12-22 に、今の版で `tests/test_template.py`（28 件）、`packer fmt -check .`、PowerShell 5.1 の構文解析（9 ファイル）、`sh host/validate-profiles.sh --samples` が通りました。
