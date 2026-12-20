# 2 台のクローンの試験

**日本語** | [English](clone-test.md)

同じ Windows 11 Enterprise 評価版のテンプレートから 2 台を複製し、別々の固定 IP と初期パスワードを入れて、VM ID ごとに次の 3 つを記録する手順と、その結果です。「[クローンの作り方と最初の接続](clones.ja.md#qm-で複製する)」の `qm` の手順を、2 台と再起動まで広げたものです。

| | 合格の条件（VM ID ごと） |
|---|---|
| ① | ゲストエージェントが、その VM に指定した IPv4 アドレスとプレフィックス長を報告する |
| ② | その VM の資格情報（組み込みの `Administrator` と、その VM の `cipassword`）で、Ansible の `win_ping` が `pong` を返す |
| ③ | 再起動のあとも ① と ② が通る |

- 合否に入れないもの: Proxmox の VM 名と Windows のホスト名の一致。今の実装は、Windows に名前を自動で付けさせます（応答ファイルの `ComputerName` が `*` で、cloudbase-init のホスト名のプラグインは使いません）。DNS も合否に入れません
- 合否に入れずに記録するもの: もう一方の VM のパスワードが拒否されること。2 台に別々のパスワードが入ったことを確かめます

## 結果

**2026-12-20 に実施し、2 台とも ①②③ に合格しました。** 時刻は日本時間です。

| 項目 | VM 291（`pwt-test-a`） | VM 292（`pwt-test-b`） |
|---|---|---|
| `ipconfig0` | `ip=192.168.56.95/24` | `ip=192.168.56.96/24` |
| `net0` の MAC アドレス | `BC:24:11:9E:0E:AA` | `BC:24:11:36:43:C1` |
| 起動した時刻 | 15:48:55 | 15:48:56 |
| ① ゲストエージェントが報告した時刻 | 15:50:25。`192.168.56.95/24`、MAC は `net0` と同じ | 15:50:27。`192.168.56.96/24`、MAC は `net0` と同じ |
| ② `win_ping`（その VM のパスワード） | 15:50:55 `SUCCESS`、`"ping": "pong"` | 15:51:00 `SUCCESS`、`"ping": "pong"` |
| もう一方の VM のパスワード（拒否されること） | 15:51:04 拒否（`ntlm: the specified credentials were rejected by the server`） | 15:51:04 拒否（同じ表示） |
| 再起動した時刻（`qm reboot` が終わった時刻） | 15:51:27 | 15:51:34 |
| ③ 再起動のあとの ① | 15:51:48 報告（MAC は同じ） | 15:51:49 報告（MAC は同じ） |
| ③ 再起動のあとの ② | 15:51:51 は時間切れ（`ConnectTimeoutError`）。15:53:35 に `SUCCESS` | 15:52:21 は時間切れ（同じ）。15:53:50 に `SUCCESS` |
| 判定 | ①②③ 合格 | ①②③ 合格 |
| 備考 | Windows のホスト名 `WIN-88GMVCM911K`（合否に入れない）。評価版の停止はなし | Windows のホスト名 `WIN-BU2K5HH39SS`（合否に入れない）。評価版の停止はなし |

- ① では、どちらの VM も、ほかに 127.0.0.1 だけを報告しました。169.254.x.x やビルド用のアドレスは残っていません
- ③ の最初の `win_ping` の失敗は、WinRM のサービスが遅延開始で、Windows の起動から約 2 分（128 秒）で動き出すためです。手順 6 では、5985 に届くのを待ってから `win_ping` を実行します
- 完全な複製は 1 台あたり約 50 秒でした。`cipassword` は、どちらも `qm config` で 1 行（`**********`）でした

記録したほかの値:

| 項目 | 値 |
|---|---|
| Proxmox VE | `pve-manager/9.3.1`（カーネル 7.0.14-30-pve） |
| テンプレート | VM 101 `tmpl-win11-eval`。説明の `Built` は 2026-12-19 15:12 UTC。Windows は `26300.9457...CLIENTENTERPRISEEVAL...ja-jp.iso` の image 1（EnterpriseEval） |
| 管理用の端末 | Ubuntu 24.04（WSL 2）、ansible-core 2.21.7、pywinrm 0.5.0、ansible.windows 3.9.2。VM から見た送り元は 192.168.56.1（Hyper-V のホストの NAT） |
| パスワードの確認 | 公開する記録のファイルに、2 台のパスワードが入っていないことを、下の「[記録に載せないもの](#記録に載せないもの)」の方法で確かめました |

この試験のあと、同じ 2 台で、後片づけの手順と、Cloud-Init の値を変えたときの動きも確かめました（「[確認状況](test-status.ja.md#後片づけとcloudbase-init-のやり直し)」）。テンプレートごとに 1 台を複製した以前の確認は、この試験とは分けて、「[確認状況](test-status.ja.md#テンプレートごとに-1-台の複製以前の記録)」に記録しています。

## 背景

Proxmox フォーラムに、2020 年 4 月の投稿「[Cloudbase-init set DNS and Windows administrator password problem in PVE 6.1](https://forum.proxmox.com/threads/cloudbase-init-set-dns-and-windows-administrator-password-problem-in-pve-6-1.69026/)」があります。Proxmox VE 5.4 から 6.1 に上げたあと、Cloud-Init でクローンに Windows のパスワードが付かないという報告で、cloudbase-init のログには、パスワードが設定されていないという警告（`Cannot execute plugin as the password has not been set ...`）が出ていました。タイトルにある DNS や IP については本文に書かれておらず、解決の記録もありません。当時の Proxmox のスタッフの返信は、Windows の Cloud-Init は公式にはサポートしていない、というものでした。

この試験は、その報告の不具合を直したと示すものではありません。Proxmox VE 6.1 では試していません。今の構成（Proxmox VE 9.3.1、cloudbase-init 1.1.9、このリポジトリのテンプレート）で何が通るかを記録します。

この構成で期待される動きは、ソースからは次のように読めます。

- Proxmox VE は、VM の `ostype` が Windows のとき、`cipassword` を平文のまま設定ドライブ（configdrive2）の `meta_data.json` の `admin_pass` に書きます。ネットワークの設定は `ethN` ごとに書き、MAC アドレスは書きません（[qemu-server の `Cloudinit.pm`](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer/Cloudinit.pm)）
- `ostype` が Windows でないときに `cipassword` を入れると、Proxmox はハッシュにして保存し、cloudbase-init はそのハッシュをパスワードにします（[Proxmox VE のドキュメント](https://pve.proxmox.com/pve-docs/chapter-qm.html)の Cloud-Init on Windows）。テンプレートは `ostype` を `win11` にして作るので、クローンもそれを受け継ぎます
- cloudbase-init 1.1.9 は、`inject_user_password=true` のとき `admin_pass` を組み込み Administrator のパスワードにします。`admin_pass` がないと、乱数のパスワードを付けます（[`setuserpassword.py`](https://github.com/cloudbase/cloudbase-init/blob/1.1.9/cloudbaseinit/plugins/common/setuserpassword.py)）
- cloudbase-init は、実行を終えたプラグインを instance-id ごとに記録します。instance-id は `meta_data.json` の `uuid` で、Proxmox はこれをユーザーデータとネットワークの設定から作ります。Cloud-Init の値を変えなければ、再起動ではパスワードとネットワークのプラグインは動き直しません（[`init.py`](https://github.com/cloudbase/cloudbase-init/blob/1.1.9/cloudbaseinit/init.py)）。③ が通ると期待する理由です
- cloudbase-init は、あるプラグインが失敗しても次のプラグインを動かします。パスワードの設定が失敗しても IP は付くため、① だけで ② を判断できません

2026-12-20 の試験では、このうち ①②③ のほかに、`admin_pass` がないときの乱数のパスワードと、instance-id が変わらなければ動き直さないことも、実機で確かめました（「[cloudbase-init が処理をやり直すとき](clones.ja.md#cloudbase-init-が処理をやり直すとき)」）。VM 291 の最初の起動の cloudbase-init のログには、`Using admin_pass metadata user password` と `Password succesfully updated for user Administrator` が出ていました（VM 292 のログは読んでいません）。

## 用意するもの

- Windows 11 Enterprise 評価版のテンプレート（`windows-11-enterprise-eval.pkrvars.hcl` でビルドしたもの）
- Proxmox のノードのシェル（root）。root 以外の API トークンで同じことをするなら、テンプレートの `VM.Clone`、新しい VM の `VM.Allocate`、`VM.Config.Cloudinit`、`VM.PowerMgmt`、`VM.Audit`、ゲストエージェントに聞く `VM.GuestAgent.Audit`、ストレージの `Datastore.AllocateSpace`、ブリッジの `SDN.Use` が要ります（ソースから読んだもので、この組み合わせでは試していません）。README の手順 1 で作る Packer 用のトークンには、`VM.Clone` と `VM.GuestAgent.Audit` がありません
- 管理用の端末: Ansible（ansible-core）、同じ Python 環境の `pywinrm`、`ansible.windows` コレクション。`bootstrap_winrm_remote_address` が許すアドレス（既定ではクローンと同じサブネット）から接続します
- 使っていない VM ID 2 つと、DHCP の範囲の外で使っていない IPv4 アドレス 2 つ
- 2 台で別々の初期パスワード。その Windows のパスワードのポリシーに合うものにします。ファイルやコマンド行には書かず、聞かれたときに入れます
- 時間: 評価版のクローンは、起動から約 1 時間で電源が切れることがあります（「[評価版の毎時シャットダウンを見分ける](#評価版の毎時シャットダウンを見分ける)」）。1 台ごとの確認は、起動から 1 時間以内に終えます

例の値は、上の結果で使った値です。自分の環境の値に置き換えます。確かめた環境では、VM ID 191・192 とアドレス .91・.92 をほかの VM が使っていたため、291・292 と .95・.96 にしました。

| | VM A | VM B |
|---|---|---|
| テンプレートの VM ID | 101 | 101 |
| VM ID | 291 | 292 |
| Proxmox の VM 名 | `pwt-test-a` | `pwt-test-b` |
| `ipconfig0` | `ip=192.168.56.95/24` | `ip=192.168.56.96/24` |

## 手順

ノードのコマンドは root の Bash で、Ansible のコマンドは管理用の端末で実行します。コマンドが出す時刻（`date -Is`）を、そのまま記録に使います。

### 1. テンプレートと空きを確かめる（ノード）

```bash
TEMPLATE=101   # Windows 11 Enterprise 評価版のテンプレートの VM ID
pveversion
qm config "$TEMPLATE" | grep -E '^(name|ostype|template|agent|net0|ide[0-9]|description):'
qm status 291; qm status 292
grep -lE 'ip=192\.168\.56\.9[56]/' /etc/pve/nodes/*/qemu-server/*.conf
```

- テンプレートに `template: 1`、`ostype: win11`、`agent: 1` と、`cloudinit` と表示されるドライブがあること
- `qm status` がどちらも「does not exist」で終わること（その VM ID は空いています）
- 最後の `grep` が何も出さないこと（ほかの VM の `ipconfig` に使われていません）。あわせて、同じサブネットの端末で `ping -c 2 192.168.56.95` のあとに `ip neigh show 192.168.56.95` を実行し、MAC アドレス（`lladdr`）が出ないことを確かめます

### 2. 2 台を複製して値を入れる（ノード）

パスワードは、聞かれたときに VM ごとに別のものを入れます。画面には出ません。

```bash
(
  set -e
  for spec in '291 pwt-test-a 192.168.56.95/24' '292 pwt-test-b 192.168.56.96/24'; do
    set -- $spec
    qm clone "$TEMPLATE" "$1" --name "$2" --full
    qm set "$1" --ipconfig0 "ip=$3"
    read -r -s -p "VM $1 の初期パスワード: " PW
    printf '\n'
    qm set "$1" --cipassword "$PW"
    unset PW
  done
)
for id in 291 292; do
  echo "== VM $id"
  qm config "$id" | grep -E '^(name|ostype|ipconfig0|net0|agent|ide[0-9]):'
  qm config "$id" | grep -c '^cipassword:'
done
```

- テンプレートからの `qm clone` は、`--full` がないとリンク クローンになります
- 最後の数字が 1 なら、`cipassword` が入っています。`qm config` は値を `**********` と伏せて出します。`qm set` は `-cipassword <hidden>` と出します

### 3. 起動する（ノード）

```bash
for id in 291 292; do qm start "$id" && echo "$(date -Is) VM $id started"; done
```

### 4. ① ゲストエージェントが指定の IP を報告するか（ノード）

次の 2 つの関数を、同じシェルに読み込みます。

```bash
ga_ipv4() {  # ga_ipv4 <VM ID>: ゲストエージェントが報告する IPv4 を「アドレス/長さ、アダプター名、MAC」で 1 行ずつ出す
  local json
  json=$(qm guest cmd "$1" network-get-interfaces) || return
  printf '%s' "$json" | perl -CO -MJSON::PP -0777 -ne '
    for my $if (@{ decode_json($_) }) {
      for my $ip (@{ $if->{"ip-addresses"} || [] }) {
        next unless $ip->{"ip-address-type"} eq "ipv4";
        printf "%s/%s\t%s\t%s\n", $ip->{"ip-address"}, $ip->{prefix}, $if->{name}, $if->{"hardware-address"} // "-";
      }
    }'
}
wait_ga_ip() {  # wait_ga_ip <VM ID> <アドレス/長さ> [待つ秒数。既定 900]
  local deadline=$(( $(date +%s) + ${3:-900} ))
  while :; do
    if ga_ipv4 "$1" 2>/dev/null | cut -f1 | grep -qxF "$2"; then
      echo "$(date -Is) VM $1: the guest agent reports $2"
      return 0
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "$(date -Is) VM $1: $2 was not reported"
      return 1
    fi
    sleep 10
  done
}
```

```bash
wait_ga_ip 291 192.168.56.95/24; ga_ipv4 291; qm config 291 | grep '^net0:'
wait_ga_ip 292 192.168.56.96/24; ga_ipv4 292; qm config 292 | grep '^net0:'
```

`wait_ga_ip` が「reports」を出し、そのアドレスの行の MAC が `net0` の MAC と同じ（大文字と小文字の違いは無視します）なら、① は合格です。169.254.x.x やビルド用のアドレス（`build_ip`）が残っていないかも見ます。15 分待っても出ないときは、「[うまくいかないとき](../TROUBLESHOOTING.ja.md#指定した-ip-が出ない)」の「指定した IP が出ない」を見ます。

### 5. ② その VM の資格情報で win_ping（管理用の端末）

```bash
winrm_vars='ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
win_ping() {  # win_ping <IPv4>: パスワードを聞かれたら入れる
  date -Is
  ansible -i "$1," all -m ansible.windows.win_ping -u Administrator --ask-pass -e "$winrm_vars"
}
win_ping 192.168.56.95   # VM 291 のパスワードを入れる
win_ping 192.168.56.96   # VM 292 のパスワードを入れる
```

`--ask-pass` は、WinRM でも `SSH password:` と聞きます。`192.168.56.95 | SUCCESS` と `"ping": "pong"` が出れば、② は合格です。

続けて、もう一方の VM のパスワードが拒否されることを、1 台につき 1 回だけ確かめます（失敗を繰り返すと、アカウントがロックされることがあります）。

```bash
win_ping 192.168.56.95   # VM 292 のパスワードを入れる
win_ping 192.168.56.96   # VM 291 のパスワードを入れる
```

`UNREACHABLE!` と `ntlm: the specified credentials were rejected by the server` が出れば、期待どおりです。

### 6. ③ 再起動してから ① と ② をもう一度

ノードで、Proxmox から再起動します。`qm reboot` は、VM を止めてから起動し直します。

```bash
for id in 291 292; do qm reboot "$id" && echo "$(date -Is) VM $id rebooted"; done
wait_ga_ip 291 192.168.56.95/24; ga_ipv4 291
wait_ga_ip 292 192.168.56.96/24; ga_ipv4 292
```

WinRM のサービスは遅延開始で、IP が出てから約 2 分あとに動き出します。管理用の端末で、5985 に届くまで待ってから、それぞれの VM のパスワードで `win_ping` を実行します（手順 5 の最初の 2 行）。

```bash
wait_winrm() {  # wait_winrm <IPv4> [待つ秒数。既定 600]: 5985 に TCP で届くまで待つ
  if timeout "${2:-600}" bash -c "until timeout 3 bash -c '</dev/tcp/$1/5985' 2>/dev/null; do sleep 5; done"; then
    echo "$(date -Is) $1: 5985 accepts connections"
  else
    echo "$(date -Is) $1: 5985 did not answer"
    return 1
  fi
}
wait_winrm 192.168.56.95 && win_ping 192.168.56.95   # VM 291 のパスワードを入れる
wait_winrm 192.168.56.96 && win_ping 192.168.56.96   # VM 292 のパスワードを入れる
```

両方の VM で ① と ② が通れば、③ は合格です。Windows の中からの再起動でも試したときは、その方法を備考に書きます。

## 評価版の毎時シャットダウンを見分ける

Microsoft は、Windows 11 Enterprise の評価版について、インストールのあとに認証しなかったとき、または評価期間（90 日）が切れたとき、PC が 1 時間ごとにシャットダウンすると書いています（[Windows 11 Enterprise | Microsoft Evaluation Center](https://www.microsoft.com/en-gb/evalcenter/download-windows-11-enterprise) の Installation Guidelines。原文は "the PC will shut down every hour"）。このテンプレートのクローンは、自動の認証を止めてあるため（`SkipAutoActivation`）未認証のまま起動し、既定ではゲートウェイもありません。また、確かめた環境の評価版 26300.9457 は、評価期間の終わりを過ぎたビルドです（`windows-11-enterprise-eval.pkrvars.hcl` のコメント）。この停止はテンプレートの不具合ではないので、結果の表では合否と分けて、「評価版の停止」と備考に書きます。

VM が試験の途中で止まったら、次を確かめてから記録します。

1. 最後の起動から約 1 時間で止まったか（記録した時刻と比べます）
2. その時刻に、Proxmox の停止のタスクがないか。ゲストが自分で止まったときは、タスクは残りません。Proxmox から再起動したときは、`qmreboot` と `qmstart` のタスクが残ります

   ```bash
   pvenode task list --vmid 291
   ```

3. VM を起動し直してから、Windows のシステム ログのイベント 1074（シャットダウンを求めたプロセスと理由）と、ライセンスの状態を読みます。`LicenseStatus` は 1 が Licensed（認証済み）、0 が Unlicensed で、2〜6 は猶予期間や通知の状態です。`GracePeriodRemaining` は、通知の状態に入るまでの残り時間（分）です（[SoftwareLicensingProduct クラス](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/sppwmi/softwarelicensingproduct)）

   ```bash
   ansible -i '192.168.56.95,' all -m ansible.windows.win_shell -u Administrator --ask-pass -e "$winrm_vars" \
     -a "Get-WinEvent -FilterHashtable @{LogName='System'; Id=1074} -MaxEvents 3 | Format-List TimeCreated, Message; Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' | Where-Object Name -like 'Windows*' | Format-List Name, LicenseStatus, GracePeriodRemaining"
   ```

3 つがそろわないときは、原因を決めずに「原因未確認」と書きます。起動から数分のうちに IP が出ない、資格情報が通らない、といった失敗は、評価版の停止ではありません。

2026-12-20 の試験では、どちらの VM も止まらず（1 時間以内に消しました）、3 の結果は `LicenseStatus` 5（Notification）、`GracePeriodRemaining` 0 でした。イベント 1074 の最新は、手順 6 の `qm reboot` による `wininit.exe` の「レガシ API シャットダウン」でした。

## 記録に載せないもの

結果を公開するときは、次を載せません。

- パスワード。この手順は、パスワードをファイルにもコマンド行にも書かない形にしています
- `qm cloudinit dump <VM ID> user` の出力。Windows の VM では、`cipassword` が平文で入ります（`meta` と `network` には入りません）
- Cloud-Init のドライブの中身。`meta_data.json` と `user_data` に、`cipassword` が平文で入ります
- `/etc/pve/qemu-server/<VM ID>.conf` の中身。Windows の VM では、`cipassword` が平文で入ります（`qm config` は伏せて出します）
- Ansible のデバッグの出力（`-vvvv` 以上）。載せるなら、中身を確かめてからにします

載せてよいもの: `ga_ipv4` と `wait_ga_ip` の出力、手順 1・2 の `qm config` の行、`cipassword` の有無（`grep -c` の数）、Ansible の結果の行（`SUCCESS` か `UNREACHABLE!` と `msg`）、時刻、版。

公開する前に、記録のファイルにパスワードが入っていないことを確かめます。パスワードはコマンド行に出さず、`grep` にファイルとして渡します。`./records` は記録を置いたフォルダーです。

```bash
( read -r -s -p 'パスワード: ' PW && printf '\n' && [ -n "$PW" ] && grep -rlF -f <(printf '%s\n' "$PW") ./records; unset PW )
```

何も出なければ、入っていません。2 台のパスワードで、それぞれ実行します。

## 片づけ

試験の VM は、VM ごと消します。ディスクと、パスワードの入った Cloud-Init のドライブも消えます。「[最初の接続のあと](clones.ja.md#最初の接続のあと)」の後片づけは、運用に入れる VM のためのもので、ここでは要りません。

```bash
for id in 291 292; do qm stop "$id"; qm destroy "$id"; done
```

試験のために API のトークンやユーザーを作ったときは、それも消します（例: `pveum user delete pwt-test@pve`）。
