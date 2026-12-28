# うまくいかないとき

**日本語** | [English](TROUBLESHOOTING.md)

症状から、次に確かめることを引くための文書です。手順そのものは [README](README.ja.md) と「[クローンの作り方と最初の接続](docs/clones.ja.md)」にあります。

- [ビルド](#ビルド)
- [複製した VM](#複製した-vm)
  - [ゲストの中を読む](#ゲストの中を読む)
  - [ゲストエージェントが応答しない](#ゲストエージェントが応答しない)
  - [指定した IP が出ない](#指定した-ip-が出ない)
  - [WinRM に届かない](#winrm-に届かない)
  - [資格情報が通らない](#資格情報が通らない)
  - [サインインのあとに OOBE のアカウント作成の画面が出る](#サインインのあとに-oobe-のアカウント作成の画面が出る)
- [評価版の毎時シャットダウン](#評価版の毎時シャットダウン)

## ビルド

| 症状 | 見るところ |
|---|---|
| Packer が WinRM を待ち続ける | Proxmox のコンソールで、セットアップの画面で止まっていないか。ゲストの `C:\Windows\Setup\Scripts\Initialize-PackerBuild.log`。Packer の端末のプロキシの環境変数と、端末が `build_ip` と同じサブネットにいるか（「[ビルドの前に確かめること](docs/build.ja.md#始める前に確かめること)」） |
| ISO のアップロードが失敗する | ノードの `/var/tmp` と ISO 置き場の空き、`iso_storage_pool` の種類と内容、トークンの ACL（同上） |
| アップロードのあと、VM を作るところで ISO が見つからない | `windows_iso_path` のリンク先のファイル名。英数字と `_.-` 以外の文字があると、Proxmox が `_` に変えて保存しています |
| 「Press any key to boot from CD or DVD」を過ぎて UEFI の画面になる | `boot_wait` を変えます。キーは 15 秒ほど送り続けます。キー入力のいらない ISO を使う方法もあります（「[Windows の ISO に合わせる](README.ja.md#windows-の-iso-に合わせる)」） |
| Windows Boot Manager の「Windows Setup [EMS Enabled]」で止まる | 報告では、Enter を押すと続きました（この環境の評価版では再現していません）。キーを送らない方法（`host/make-noprompt-iso.sh` と `windows_iso_noprompt = true`）は、評価版でだけ確かめました。この画面が出なくなるかは分かっていません（「[キー入力のいらない起動 ISO の試験](docs/noprompt-iso-test.ja.md)」） |
| `windows_iso_noprompt = true` で WinRM を待ち続け、コンソールに「BdsDxe: No bootable option or device was found.」が出ている | 元の ISO を指定しています。キーを送らないと、元の ISO からはセットアップが始まりません。`host/make-noprompt-iso.sh` で作った ISO を指定するか、`windows_iso_noprompt` の行を消します |
| 「A restart is still pending: ...」でビルドが止まる | Sysprep 前の最終確認で再起動待ちのフラグが残っています。メッセージのフラグ、レジストリのキー、OS のビルド、追加再起動の回数を確認します。`Restarting (n of N, ...)` の `N` は `max_pending_restarts`（既定 3、0〜10）です。`-on-error=abort` で残した VM で、そのキーと `C:\Windows\Logs\CBS\CBS.log` を確かめます。フラグは手で消しません（「[Sysprep の前の再起動待ち](docs/build.ja.md#sysprep-の前の再起動待ち)」） |
| Windows 10 や Windows 11 のビルドが、OOBE のアカウントを作る画面で止まる | 応答ファイルの oobeSystem にアカウントがあるか。クライアント版では `HideLocalAccountScreen` が効かず、ユーザーを作らないと OOBE が進みません。このリポジトリは `windows_installation_type = "Client"` のときだけ `pwtbuild` を作ります。サンプルを写した変数ファイルで、`windows_installation_type` が `Client` になっているか確かめます（「[クライアント版の OOBE 用アカウント](docs/build.ja.md#クライアント版の-oobe-用アカウント)」） |
| 「The client OOBE account pwtbuild that the answer file creates is missing.」でビルドが止まる | 応答ファイルのアカウントが作られていません。`-on-error=abort` で残した VM の `C:\Windows\Panther\setupact.log` と `setuperr.log` で、oobeSystem の `Microsoft-Windows-Shell-Setup` の処理を確かめます（同上） |
| 「Waiting up to ... minutes for VM ... to shut down after Sysprep」のあと時間切れになる | Sysprep が失敗しています。`-on-error=abort` で残した VM の `C:\Windows\Setup\Scripts\Invoke-TemplateSysprep.log`（`setuperr.log` の末尾も写します）と `C:\Windows\System32\Sysprep\Panther\` |
| 「The Proxmox API refused the token」 | トークンの ID（`proxmox_username`）と秘密が合っているか。Sysprep のあとの待機と `host/fetch-virtio-win.sh` は、秘密を環境変数 `PROXMOX_TOKEN` から読みます。`-var` で渡したときも、同じ値を `PROXMOX_TOKEN` に入れます |
| `host/fetch-virtio-win.sh` が「The token may not do this (HTTP 403)」で止まる | トークンに、ノード（`/nodes/<ノード名>`）の `Sys.AccessNetwork` と、ISO 用のストレージの `Datastore.AllocateTemplate` があるか（README の手順 1 の `WindowsTemplateMedia`）。権限を足したくなければ、ノードの root で `pvesh` を使うか、ISO を手で置きます（「[メディアの詳細](docs/build.ja.md#メディアの詳細)」） |
| `host/fetch-virtio-win.sh` が「Could not connect to the Proxmox API」で止まる | その前に curl が理由を出しています。証明書のエラーなら、ビルドと同じく、`SSL_CERT_FILE` にクラスターの CA（ノードの `/etc/pve/pve-root-ca.pem`）を設定します |
| Windows 11 Enterprise 評価版のビルドの VM が途中で止まる | 「[評価版の毎時シャットダウン](#評価版の毎時シャットダウン)」。ビルドは、起動から 1 時間以内に終える必要があります |

## 複製した VM

README の「[5. テンプレートの使い方](README.ja.md#5-テンプレートの使い方)」のどこで止まったかで分け、上から順に確かめます。Terraform の `terraform apply` や `terraform test` が、IP を待ったまま終わらないときも同じです。例の VM ID は 190、IP は 192.168.56.90 です。

### ゲストの中を読む

VM にネットワークで届かなくても、ノードの root から、ゲストエージェントを通して、ゲストの中のレジストリとログを読めます。`qm guest exec` の出力の日本語は文字化けします（例: `イーサネット` が `C[Tlbg` と出ます）。次の `ga_text` を通すと、日本語の Windows の出力（コードページ 932）を読める形に直して出します。

```bash
ga_text() {  # ga_text <VM ID> <PowerShell のコマンド>: ゲストエージェントで実行し、日本語も読める形で出す
  qm guest exec "$1" -- powershell.exe -NoProfile -Command "$2" | python3 -c '
import json, sys
r = json.load(sys.stdin)
for key in ("out-data", "err-data"):
    sys.stdout.write(r.get(key, "").encode("latin-1").decode("cp932"))'
}
ga_text 190 "reg query 'HKLM\SOFTWARE\ProxmoxWindowsTemplates\Clone'"
ga_text 190 "Get-Content C:\Windows\Setup\Scripts\Initialize-Clone.log"
ga_text 190 "Select-String -Path 'C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\cloudbase-init.log' -Pattern 'failed with error'"
```

Windows 11 のクローンで最初に実行したときは、`got timeout` で失敗することがあります。30 秒ほど待ってから、やり直します（「[ゲストエージェントが応答しない](#ゲストエージェントが応答しない)」の 3）。

問題のないクローンでは、次のように出ます（Windows 11 Enterprise 評価版のクローンで確かめた例。時刻は UTC です）。`failed with error` の行は出ません。

```text
HKEY_LOCAL_MACHINE\SOFTWARE\ProxmoxWindowsTemplates\Clone
    Status    REG_SZ    ready
    Initialized    REG_SZ    2026-12-20T07:23:19.4758724Z

2026-12-20T07:23:15.0614043Z Removed the build firewall rule.
2026-12-20T07:23:16.8377328Z Removed the build HTTPS listener and its certificate.
2026-12-20T07:23:17.2972513Z Opened the bootstrap WinRM HTTP listener for LocalSubnet.
2026-12-20T07:23:18.6310577Z Removed the OOBE account defaultuser0.
2026-12-20T07:23:19.4778906Z Started cloudbase-init; the clone is ready once its static address appears.
```

- `Status` は、初回起動の処理の間は `running`、終われば `ready`、途中で止まれば `failed: <理由>` です
- `Removed the OOBE account defaultuser0.` は、そのアカウントがあったとき（Windows 11）だけ出ます
- 今の版は、OOBE の値を片づけたときに `Turned OOBE off for the next sign-in (LaunchUserOOBE was 1, now 0).` も出します。上の例は、この処理が入る前の記録です
- `cloudbase-init.log` の `Skipping password reset, service running as a built-in account: LocalSystem` は、起動のたびに出る行です。cloudbase-init のサービスのアカウントについてのもので、Administrator のパスワードとは関係ありません

### ゲストエージェントが応答しない

`qm guest cmd 190 ping` が失敗する（例: `QEMU guest agent is not running`）。

1. `qm status 190` で、VM が動いているか。Windows 11 Enterprise 評価版のクローンが、起動から約 1 時間で止まったなら、「[評価版の毎時シャットダウン](#評価版の毎時シャットダウン)」で、テンプレートの不具合ではありません
2. 初回起動の途中ではないか。起動から 1 分ほどは、Windows のセットアップが続いていて（途中で 1 回、Windows の中で再起動します）、ゲストエージェントはまだ動いていません。Web UI のコンソールで、セットアップの画面やエラーで止まっていないかも見ます
3. Windows 11 のクローンで、最初の `qm guest exec` の直後ではないか。クローンの DNS サーバーが問い合わせに答えない環境では、最初の `qm guest exec` のあと、ゲストエージェントが 12〜24 秒ほど、どの問い合わせにも答えないことがあります（`got timeout`、続けて `QEMU guest agent is not running`）。評価モードのスマート アプリ コントロールのために、コマンドの起動が Defender のクラウドへの問い合わせを待ち、その名前解決が時間切れになるまで待たされるためです。確かめた環境では、同じクローンの 2 回目からと、再起動のあとは起きませんでした。30 秒ほど待ってから、やり直します（「[確認状況](docs/test-status.ja.md#ゲストエージェントが一時的に答えない理由)」）。避けるには、`disable_smart_app_control = true` でビルドしたテンプレートを使います（「[ビルドの詳細](docs/build.ja.md#スマート-アプリ-コントロール)」）
4. `qm config 190` に `agent: 1` があるか（テンプレートから受け継ぎます）

### 指定した IP が出ない

ゲストエージェントは応答するが、169.254.x.x や別のアドレスしか出ない。

1. `qm config 190` で、`ipconfig0` があり、`ostype` が `win10` か `win11` で、`cloudinit` と表示されるドライブ（ふつうは `ide0`）があるか
2. VM が動いている間に変えた値は、保留のままです（`qm pending 190` で見えます）。`qm shutdown 190` のあと `qm start 190` で反映します。Windows の中からの再起動では反映されません
3. 「[ゲストの中を読む](#ゲストの中を読む)」の `Status` と `Initialize-Clone.log`。`running` のままなら、初回起動の処理の途中です。`failed: ...` なら、cloudbase-init を起動する前に止まっていて、その理由が書かれています
4. `cloudbase-init.log` の `failed with error` の行
5. NIC が 2 枚以上なら、cloudbase-init 1.1.9 は `ipconfigN` を、Windows のアダプター名の順で N 番目のアダプターに付けます。Proxmox が Windows に渡すネットワークの設定に、MAC アドレスがないためです（ソースから読める動きで、試していません）
6. Windows 11 のクローンの `Status` が「ネットワーク接続の種類の 1 つが Public に設定されているため、WinRM ファイアウォール例外は機能しません」で失敗するとき: クライアント版の Windows は、ネットワークが Public の間、WinRM のサービス設定（`winrm/config/service`）への書き込みを、今と同じ値でも拒否します。cloudbase-init が固定アドレスを付けるまで、クローンのネットワークは「識別されていないネットワーク」で Public です。`Initialize-Clone.ps1` は、値が違うときだけ書き込みます。スクリプトを変えたときは、無条件の書き込みを足していないか確かめます

### WinRM に届かない

Ansible が `UNREACHABLE!` と `HTTPConnectionPool(...): Max retries exceeded` を出し、そのあとに `Connection refused` か `timed out` が続く。

1. VM を再起動した直後ではないか。WinRM のサービスは「自動（遅延開始）」で、確かめた環境では、Windows の起動から約 2 分（128 秒）で開きました。ゲストエージェントは起動から 20 秒ほどで IP を報告するため、その間の接続は `ConnectTimeoutError`（`timed out`）で失敗します。5985 に届くまで待ってから、やり直します（待ち方は「[クローンの作り方と最初の接続](docs/clones.ja.md#再起動のあとの-winrm)」）。初回起動では、IP が出たときには開いています
2. 管理用の端末のアドレスが `bootstrap_winrm_remote_address` に入るか。既定の `LocalSubnet` は、クローンと同じサブネットからだけ許可します。ルーターや NAT の向こうからなら、VM から見える送り元のアドレスで決まります
3. 別のサブネットからなら、クローンにゲートウェイも要ります（例: `--ipconfig0 ip=192.168.56.90/24,gw=192.168.56.1`）
4. 管理用の端末のプロキシの環境変数（`http_proxy`、`HTTP_PROXY`）。設定されていると、pywinrm は HTTP をプロキシに送ります。`no_proxy` にクローンのアドレスを足します
5. ゲストの中の HTTP のリスナーと、ファイアウォール規則（「[ゲストの中を読む](#ゲストの中を読む)」の `ga_text` で読みます）

   ```bash
   ga_text 190 "winrm enumerate winrm/config/listener"
   ga_text 190 "(Get-NetFirewallRule -Name ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In | Get-NetFirewallAddressFilter).RemoteAddress"
   ```

   問題がなければ、リスナーは `Transport = HTTP`、`Port = 5985` で、`ListeningOn` に `ipconfig0` のアドレスがあります。規則の送り元は `bootstrap_winrm_remote_address`（既定は `LocalSubnet`）です

### 資格情報が通らない

Ansible が `the specified credentials were rejected by the server` を出す。pywinrm は、HTTP の 401 をすべてこの表示にします。

1. ユーザーは組み込みの `Administrator`（`ciuser` は使いません）、パスワードはその VM の `cipassword` か。2 台以上なら、取り違えていないか
2. transport が `ntlm`、メッセージの暗号化が `always` か。Basic と暗号化なしの通信は無効で、Basic で接続しても 401 になります
3. `qm config 190 | grep -c '^cipassword:'` が 1 か。`cipassword` がないまま起動すると、cloudbase-init は誰も知らない乱数のパスワードを付けます。VM を止めて `cipassword` を入れ、起動し直します。ただし、cloudbase-init がやり直すのは、Proxmox が作る Cloud-Init のデータが、その VM でまだ処理していない組み合わせのときだけです。前にその VM で使ったのと同じ値に戻しても、やり直しません。その VM でまだ使っていないパスワードにするか、VM 名などほかの値も変えます（「[cloudbase-init が処理をやり直すとき](docs/clones.ja.md#cloudbase-init-が処理をやり直すとき)」）
4. `cipassword` を入れたとき、`ostype` が Windows だったか。Windows 以外だと、ハッシュがパスワードになります。`ostype` を Windows に戻し、`cipassword` を入れ直して、VM を止めてから起動します
5. cloudbase-init がパスワードをどう処理したか。パスワードがその Windows のポリシー（長さや複雑さ）に合わないと設定に失敗しますが、cloudbase-init は次の処理に進んで IP を付けます。IP が出ていても、パスワードが入ったとは限りません

   ```bash
   ga_text 190 "Select-String -Path 'C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\cloudbase-init.log' -Pattern 'SetUserPasswordPlugin|admin_pass|succesfully updated|failed with error'"
   ```

   `Using admin_pass metadata user password` のあとに `Password succesfully updated for user Administrator`（ログの綴りのまま）があれば、`cipassword` が入っています。`admin_pass` の行がなく `Password succesfully updated` だけなら、乱数のパスワードです

6. 最初の接続のあとに、構成管理ツールでパスワードを変えていないか。また、cloudbase-init を無効にする前に Cloud-Init の値（VM 名を含む）を変えて起動すると、パスワードが `cipassword` に戻ります

### サインインのあとに OOBE のアカウント作成の画面が出る

Windows 11 のクローンで、コンソールから Administrator としてサインインすると「このデバイスを使うのはだれですか?」が出て、名前、パスワード、セキュリティの質問を聞かれる。インターネットにつながっているかどうかとは関係ありません。

以前の版の `Initialize-Clone.ps1` は、OOBE の一時的なアカウント `defaultuser0` を消しましたが、次のサインインで OOBE を始めるためのレジストリの値を残していました。今の版は、最初の起動でこの値も片づけます。

1. 値を確かめます。`LaunchUserOOBE` が `0x1` なら、この症状です

   ```bash
   ga_text 190 "reg query 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE'"
   ```

2. 今あるクローンは、プレイブックのサンプル [`clear-pending-oobe.yml`](docs/examples/ansible/clear-pending-oobe.yml) で直します。`LaunchUserOOBE` を 0 にし、`DefaultAccountAction`、`DefaultAccountSAMName`、`DefaultAccountSID` を消して、変更があったときだけ再起動します。`--check --diff` を付けると、変更せずに内容だけを見られます

   ```bash
   ansible-playbook -i '192.168.56.90,' -u Administrator --ask-pass \
     docs/examples/ansible/clear-pending-oobe.yml
   ```

3. これから作るクローンのために、今の版でテンプレートを作り直します

これらの値の説明は、Microsoft の文書では見つかっていません。

## 評価版の毎時シャットダウン

Microsoft は、Windows 11 Enterprise の評価版について、インストールのあとに認証しなかったとき、または評価期間（90 日）が切れたとき、デスクトップの背景が黒くなり、正規品でないという通知が出続け、PC が 1 時間ごとにシャットダウンすると書いています（[Windows 11 Enterprise | Microsoft Evaluation Center](https://www.microsoft.com/en-gb/evalcenter/download-windows-11-enterprise) の Installation Guidelines。原文は "the PC will shut down every hour"）。評価版のライセンスの動きで、テンプレートの不具合ではありません。

- このテンプレートのクローンは、自動の認証を止めてあるため（`SkipAutoActivation`）、未認証のまま起動します。既定ではゲートウェイも付けません。評価版のクローンを認証する手順は、このテンプレートに含まれず、確かめてもいません
- 確かめた環境の評価版 26300.9457 は、評価期間の終わりを過ぎたビルドです（`windows-11-enterprise-eval.pkrvars.hcl` のコメント）。以前の確認では、起動のたびに約 1 時間で電源が切れました。2026-12-20 の確認では、クローンのライセンスの状態は `LicenseStatus` 5（Notification）、`GracePeriodRemaining` 0 でした。そのときのクローンは 1 時間以内に消したため、停止そのものは見ていません
- ビルドも、各クローンでの作業も、起動から 1 時間以内に終える必要があります

VM が止まったら、次の 3 つで見分けます。

1. 最後の起動から約 1 時間で止まったか
2. その時刻に、Proxmox の停止のタスクがないか。ゲストが自分で止まったときは、タスクは残りません

   ```bash
   pvenode task list --vmid 190
   ```

3. VM を起動し直してから、Windows のシステム ログのイベント 1074（シャットダウンを求めたプロセスと理由）と、ライセンスの状態を読みます。`LicenseStatus` は 1 が Licensed（認証済み）、0 が Unlicensed で、2〜6 は猶予期間や通知の状態です。`GracePeriodRemaining` は、通知の状態に入るまでの残り時間（分）です（[SoftwareLicensingProduct クラス](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/sppwmi/softwarelicensingproduct)）

   ```bash
   ansible -i '192.168.56.90,' all -m ansible.windows.win_shell -u Administrator --ask-pass \
     -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always' \
     -a "Get-WinEvent -FilterHashtable @{LogName='System'; Id=1074} -MaxEvents 3 | Format-List TimeCreated, Message; Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' | Where-Object Name -like 'Windows*' | Format-List Name, LicenseStatus, GracePeriodRemaining"
   ```

   WinRM に届かないときは、同じ PowerShell のコマンドを「[ゲストの中を読む](#ゲストの中を読む)」の `ga_text` で実行できます。Proxmox から止めた（`qm shutdown` や `qm reboot`）ときのイベント 1074 は、確かめた環境では `wininit.exe` の「レガシ API シャットダウン」でした。評価版の停止のときの表示は、まだ見ていません

3 つがそろわないときは、原因を決めずに「原因未確認」とします。起動から数分のうちに IP が出ない、資格情報が通らない、といった失敗は、評価版の停止ではありません。
