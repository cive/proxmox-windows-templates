# クローンの作り方と最初の接続

**日本語** | [English](clones.md)

README の「[5. テンプレートの使い方](../README.ja.md#5-テンプレートの使い方)」と「[6. 最初の接続のあと](../README.ja.md#6-最初の接続のあと)」の詳しい版です。例は、テンプレートの VM ID が 9000、新しい VM の VM ID が 190、IP が 192.168.56.90 です。「確かめました」と書いたものは、2026-12-20 に Proxmox VE 9.3.1 で確かめた結果です（「[確認状況](test-status.ja.md)」）。

## 複製のときに渡す値

| 値 | 要否 | 内容 |
|---|---|---|
| `ipconfig0` | 必須 | 固定 IP。例: `ip=192.168.56.90/24`。ほかのサブネットから接続するなら、`,gw=192.168.56.1` のようにゲートウェイも付けます |
| `cipassword` | 必須 | 組み込み Administrator のパスワード。その Windows のパスワードのポリシーに合うもの |
| `nameserver`、`searchdomain` | 省略可 | 省くと、Proxmox のノードの DNS の設定（`/etc/resolv.conf`）が使われます |
| `net0` | 省略可 | テンプレートのブリッジと VLAN を受け継ぎます。変えるなら、最初の起動の前に変えます |

- `cipassword` は、VM の `ostype` が Windows（テンプレートから受け継ぐ `win11` か `win10`）のまま入れます。Windows 以外の `ostype` で入れると、Proxmox はハッシュにして保存し、cloudbase-init はそのハッシュをパスワードにします（[Proxmox VE のドキュメント](https://pve.proxmox.com/pve-docs/chapter-qm.html)の Cloud-Init on Windows）
- `cipassword` を入れずに起動すると、cloudbase-init は Administrator に、誰も知らない乱数のパスワードを付けます（確かめました）
- ユーザー名（`ciuser`、Terraform の `user_account` の `username`）は指定しません。cloudbase-init は組み込み Administrator のパスワードだけを変え、ユーザーを作るプラグインは使いません
- `nameserver` を省いたクローンには、ノードの `/etc/resolv.conf` の DNS サーバーが入りました（確かめました）
- ゲートウェイを付けないと、Windows のネットワークの種類は Public のままですが、同じサブネットからの WinRM の接続はできます（確かめました）
- `net0` は、たとえば `qm set 190 --net0 virtio,bridge=vmbr1,tag=20` で変えます。確かめた環境にはブリッジが `vmbr0` しかないため、別のブリッジや VLAN では試していません。NIC を 2 枚以上にしたときの割り当ては「[うまくいかないとき](../TROUBLESHOOTING.ja.md#指定した-ip-が出ない)」の 5 にあります（これも試していません）
- DHCP（`ip=dhcp`）とリンク クローンは試していません。確かめたのは、固定 IP と完全なクローンです
- Windows のホスト名は、Windows が自動で付けます（`WIN-` で始まる名前）。Proxmox の VM 名とは一致しません

## 最初の起動で起きること

1. Windows のセットアップが動きます（OOBE の画面は出しません）。途中で 1 回、Windows の中で再起動します
2. `SetupComplete.cmd` から `Initialize-Clone.ps1` が動き、ビルド専用の WinRM の設定が残っていれば消してから、HTTP 5985 のリスナーとファイアウォール規則を作り、最後に cloudbase-init を起動します。Windows 11 では、OOBE が使う一時的なローカル管理者 `defaultuser0`（パスワード不要）も消します。OOBE でユーザーを作らないため、Windows が自分では消さず、有効なまま Administrators に残るからです。次のサインインで OOBE を始めるためのレジストリの値も片づけます。残っていると、コンソールからサインインしたあとに「このデバイスを使うのはだれですか?」が出ます（この処理が入る前のテンプレートから作ったクローンの直し方は「[うまくいかないとき](../TROUBLESHOOTING.ja.md#サインインのあとに-oobe-のアカウント作成の画面が出る)」）
3. cloudbase-init が、Administrator のパスワードを `cipassword` に変え、`ipconfig0` のアドレスを付け、ディスクの領域を広げます。終わると、cloudbase-init のサービスは止まります

そのため、ふつうは IP が出たときには、最初の接続ができます。ただし、cloudbase-init はパスワードの設定に失敗しても次の処理に進み、IP を付けます（cloudbase-init 1.1.9 のソースから読める動き）。IP が出ても接続できないときは、「[うまくいかないとき](../TROUBLESHOOTING.ja.md#資格情報が通らない)」を見ます。

確かめた環境（Windows 11 Enterprise 評価版のテンプレート）では、起動から約 1 分半で IP が出ました。

## qm で複製する

1. Proxmox のノードで、root として（SSH か、Web UI の「シェル」で）テンプレートを複製し、固定 IP と初期パスワードを入れて起動します。Bash で実行します。パスワードは画面に出ません。テンプレートの VM ID は、`qm list` で名前（`template_name`。例: `tmpl-ws2025-eval`）の横に出ます。新しい VM ID は空いているものを使います（`qm status <VM ID>` が、設定ファイルが存在しない（does not exist）と答えれば空いています）

   ```bash
   (
     set -e
     qm clone 9000 190 --name srv01 --full
     qm set 190 --ipconfig0 ip=192.168.56.90/24
     read -r -s -p 'VM 190 の初期パスワード: ' PW
     printf '\n'
     qm set 190 --cipassword "$PW"
     unset PW
     qm start 190
   )
   ```

   - `--full` がないと、テンプレートからはリンク クローンになります
   - 確かめた環境では、64 GiB のテンプレートの完全な複製は約 50 秒でした
   - パスワードは Web UI の「Cloud-Init」でも入れられます

2. テンプレートに入っている QEMU ゲストエージェントが、指定した IP を報告するまで待ちます。VM の状態が `running` になっただけでは、Windows の準備はできていません。ゲストエージェントが動き出すまでは `qm guest cmd` が失敗するため、次のループで 10 秒ごとに、最長 15 分まで確かめ直します。Proxmox の VM の概要にも、同じアドレスが出ます

   ```bash
   timeout 900 sh -c 'until qm guest cmd 190 network-get-interfaces 2>/dev/null | grep -qF "\"192.168.56.90\""; do sleep 10; done' \
     && echo 'VM 190 reports 192.168.56.90' || echo 'VM 190 did not report 192.168.56.90 within 15 minutes'
   ```

3. 管理用の端末から接続します（次の「[WinRM で接続する](#winrm-で接続する)」）

## Terraform で複製する

[`docs/examples/terraform/`](examples/terraform/) に、[bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest/docs/resources/virtual_environment_vm) プロバイダーでテンプレートから 1 台を作るサンプルがあります。Terraform 1.15.7 と bpg/proxmox 0.127.0 で、このまま動かして確かめました。

| ファイル | 内容 |
|---|---|
| [`main.tf`](examples/terraform/main.tf) | テンプレートを完全に複製し、固定 IP（`ipconfig0`）と初期パスワード（`cipassword`）を入れて起動する構成。プロバイダーの版は 0.127.0 に固定しています |
| [`clone.tftest.hcl`](examples/terraform/clone.tftest.hcl) | `terraform test` の定義。VM を作り、ゲストエージェントが指定の IP を報告するかを確かめ、VM を消します |
| [`terraform.tfvars.example`](examples/terraform/terraform.tfvars.example) | 環境に合わせる値の例 |
| [`.terraform.lock.hcl`](examples/terraform/.terraform.lock.hcl) | プロバイダーのハッシュ。`terraform init` が、取得したプロバイダーと突き合わせます |

### 準備

1. Proxmox のノードで、root として、Terraform 用のユーザーとトークンを作ります。README の手順 1 の Packer 用のトークンは、`VM.Clone` と `VM.GuestAgent.Audit` がないため使えません

   ```sh
   pveum user add terraform@pve
   pveum acl modify / --users terraform@pve --roles PVEVMAdmin,PVEDatastoreUser,PVESDNUser
   pveum user token add terraform@pve clone --privsep 0
   ```

   - 確かめたときの権限です。`/` に付けるため、このトークンでノードのすべての VM を操作できます。必要最小限の権限は確かめていません
   - 最後のコマンドが表示する `value` が、トークンの秘密です。あとから表示し直すことはできません

2. 管理用の端末で、値のファイルを作ります。`terraform.tfvars` は Git の対象外にしてあります（`.gitignore`）

   ```bash
   cd docs/examples/terraform
   cp terraform.tfvars.example terraform.tfvars
   ```

   | 変数 | 例 | 内容 |
   |---|---|---|
   | `proxmox_endpoint` | `https://pve01.lab.internal:8006/` | Proxmox の API の URL。Packer の `proxmox_url` と違い、`/api2/json` を付けません |
   | `node_name` | `pve01` | テンプレートのあるノード |
   | `template_vm_id` | `9000` | テンプレートの VM ID |
   | `vm_id` | `190` | 新しい VM の VM ID。空いているもの |
   | `vm_name` | `srv01` | Proxmox の VM 名。Windows のホスト名にはなりません |
   | `ipv4_address` | `192.168.56.90/24` | 固定 IP とプレフィックス長 |
   | `ipv4_gateway` | `192.168.56.1` | 省略可。ほかのサブネットから接続するときに付けます |

   ネットワーク（ブリッジと VLAN タグ）は、テンプレートの `net0` を受け継ぎます（確かめたのは、タグのない `vmbr0` です）。

3. 秘密は、ファイルに書かずに環境変数で渡します。`read` の行では、値を入れて Enter を押します（画面には出ません）

   ```bash
   read -rs PROXMOX_VE_API_TOKEN && export PROXMOX_VE_API_TOKEN     # terraform@pve!clone=<トークンの秘密>
   read -rs TF_VAR_admin_password && export TF_VAR_admin_password   # Administrator の初期パスワード
   export SSL_CERT_FILE="$HOME/pve-root-ca.pem"                     # 端末が API の証明書を信頼していないとき
   ```

   `SSL_CERT_FILE` には、ノードの `/etc/pve/pve-root-ca.pem`（クラスターの CA）を端末に写したファイルを指定します。設定したままでも、`terraform init` はプロバイダーを取得できました（Ubuntu 24.04 の WSL で確かめました）。

### 実行

```bash
terraform init
terraform test    # 試す: VM を作り、IP の報告を確かめ、VM を消す
terraform apply   # 使う: VM を作って残す
```

`terraform test` が通ると、次のように出ます。

```text
clone.tftest.hcl... in progress
  run "clone_reports_static_address"... pass
clone.tftest.hcl... tearing down
clone.tftest.hcl... pass

Success! 1 passed, 0 failed.
```

- `terraform test` は、`terraform.tfvars` の VM ID と IP で VM を作り、終わると消します。`terraform apply` で作った VM と同じ値のまま実行しないでください。テストの state はファイルに残りません
- `terraform test` が確かめるのは、ゲストエージェントが指定の IP を報告するところまでです。WinRM とパスワードは、`terraform apply` で作った VM に、下の「[WinRM で接続する](#winrm-で接続する)」の `win_ping` で確かめます
- `terraform apply` は、ゲストエージェントが IP を報告するまで待ちます。終わると `ipv4_addresses` にアドレスが出て、そのときには WinRM にも接続できました
- `terraform apply` の state（`terraform.tfstate` と `terraform.tfstate.backup`）には、パスワードが平文で入ります。Git の対象外にしてありますが、置き場所と読める人に注意し、最初の接続のあとでパスワードを変えます。Proxmox の VM の設定（`/etc/pve/qemu-server/<VM ID>.conf`）にも、平文で残ります
- 作った VM は、`terraform destroy` で消します

### 確かめたこと

2026-12-20 に、Windows 11 Enterprise 評価版のテンプレートで確かめました。最初に値を直接書いた同じ形の構成で、次にこのサンプルそのもので動かしています（「[確認状況](test-status.ja.md#terraform)」）。

- `terraform test` は合格し、VM を作ってから消すまで 2 分 25 秒でした。終わったあと、VM とディスクは残っていませんでした
- `terraform apply` は、1 分 32 秒と 2 分 14 秒で終わりました。どちらも、そのあとすぐ `cipassword` のパスワードで `win_ping` が通り、別のパスワードは拒否されました
- `ipv4_gateway` を付けると、VM の `ipconfig0` は `gw=<ipv4_gateway>,ip=<ipv4_address>` の形になり、Windows のデフォルト ゲートウェイも `ipv4_gateway` の値になりました
- テンプレートの UEFI（`bios: ovmf`）、`ostype: win11`、SCSI のコントローラー（`virtio-scsi-single`）、Cloud-Init のドライブ（`ide0`）、ネットワーク（`virtio`、`bridge=vmbr0`）は、そのまま残りました。MAC アドレスは新しくなります。`terraform plan` と state には `bios = "seabios"` や `scsi_hardware = "virtio-scsi-pci"` などの既定値が出ますが、作った VM の設定は変わりません。適用したあとの `terraform plan` は「No changes」でした
- `interface` を書かなくても、テンプレートの `ide0` が使われ、2 つ目の Cloud-Init のドライブはできませんでした。適用したあとの `terraform plan` も「No changes」でした（値を直接書いた構成で確かめました）
- `on_boot` の既定は `true` で、テンプレートの `onboot: 0` は `onboot: 1` になりました。ノードの起動で VM を起動させたくなければ、`main.tf` に `on_boot = false` を足します
- `agent` は `enabled=1,fstrim_cloned_disks=0,type=virtio` になりました（テンプレートは `agent: 1`）
- `terraform destroy` は 8 秒で終わり、VM、ディスク、Cloud-Init のドライブが消えました

## WinRM で接続する

`bootstrap_winrm_remote_address` が許す管理用の端末（既定では、クローンと同じサブネット）から、Ansible の `win_ping` で接続します。ユーザーは `Administrator`、パスワードはその VM の `cipassword` です。Ansible と同じ Python 環境の `pywinrm` と、`ansible.windows` コレクションが要ります。

```bash
pipx inject ansible pywinrm      # pipx で入れた Ansible のとき。pip なら python3 -m pip install pywinrm
ansible-galaxy collection install ansible.windows
ansible -i '192.168.56.90,' all -m ansible.windows.win_ping -u Administrator --ask-pass \
  -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
```

- `--ask-pass` は、WinRM でも `SSH password:` と聞きます。そこにクローンの `cipassword` を入れます
- `SUCCESS` と `"ping": "pong"` が出れば、WinRM で Windows のモジュールを動かせています。IP に届くことだけを確かめたのではありません
- 確かめた版: ansible-core 2.21.7、pywinrm 0.5.0、ansible.windows 3.9.2

## 再起動のあとの WinRM

WinRM のサービスは「自動（遅延開始）」です。確かめた環境では、VM を再起動すると、ゲストエージェントは 15〜22 秒で IP を報告しましたが、WinRM が動き出したのは Windows の起動から 128 秒あとでした。その間の接続は、30 秒待ってから `ConnectTimeoutError` で失敗します。再起動のあとは、5985 に届くまで待ってから接続します。

```bash
timeout 600 bash -c 'until timeout 3 bash -c "</dev/tcp/192.168.56.90/5985" 2>/dev/null; do sleep 5; done' \
  && echo '192.168.56.90:5985 accepts connections' || echo '192.168.56.90:5985 did not answer within 10 minutes'
```

Ansible のプレイブックなら、`ansible.builtin.wait_for_connection` でも待てます（ここでは試していません）。最初の起動では、IP が出たときには WinRM が開いているので、待つ必要はありません。

## 最初の接続のあと

### 最初の接続のための設定（一時的）

クローンの最初の起動で、テンプレートが次の設定を作ります。どれも、最初の構成のためのものです。

| 項目 | 内容 |
|---|---|
| アカウント | 組み込みの `Administrator`。パスワードは `cipassword` |
| WinRM | HTTP 5985 のリスナー。認証は Negotiate（NTLM）で、メッセージの暗号化が必須（Basic、CredSSP、暗号化なしの通信は無効） |
| ファイアウォール | 規則 `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In`。`bootstrap_winrm_remote_address`（既定は同じサブネット）からの 5985/TCP だけを許可 |
| cloudbase-init | サービス `cloudbase-init` は自動起動のまま。Cloud-Init の値が変わると、次の起動で処理をやり直します（下の「[cloudbase-init が処理をやり直すとき](#cloudbase-init-が処理をやり直すとき)」） |
| Proxmox | `cipassword` は、VM の設定（`/etc/pve/qemu-server/<VM ID>.conf`）と Cloud-Init のドライブ（`meta_data.json` と `user_data`。VM の中のユーザーも読めます）に平文で残ります。`qm config` は `**********` と伏せて出します |

HTTP の 5985 は、最初の構成のためだけのものです。NTLM のメッセージの暗号化は必須ですが、証明書で相手を確かめる HTTPS の代わりにはなりません。`bootstrap_winrm_remote_address` を信頼できる管理用の端末に絞り、外に公開しないでください。

### 後片づけ（運用に入れる前）

構成管理ツールで、次の順に行います。

1. より安全な管理経路（例: HTTPS とクライアント証明書の認証）を作り、そちらに切り替える
2. cloudbase-init（サービス名 `cloudbase-init`）を止めて、無効にする
3. Administrator のパスワードを変える
4. HTTP 5985 のリスナーと、ファイアウォール規則 `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In` を消す
5. 都合のよいとき（たとえば構成の検証のあと）に、VM を止めて、`cipassword` と Cloud-Init のドライブを外す

パスワードを変えたあとは、`cipassword` を使いません。Cloud-Init のドライブは、`qm config 190` で `cloudinit` と表示される `ide0` です。VM が動いている間の変更は保留になり、ゲストの中からの再起動では反映されないため、VM を止めてから外します。

```sh
qm shutdown 190
qm set 190 --delete cipassword,ide0
qm start 190
```

この順で 2 と 5 を行い、起動し直したあとも、同じパスワードで `win_ping` が通り、cloudbase-init は無効で止まったままでした（確かめました）。

cloudbase-init を無効にする前に、Cloud-Init のドライブを残したまま `cipassword` だけを外さないでください。cloudbase-init は次の起動でパスワードの処理をやり直し、`admin_pass` がないため、乱数のパスワードを付けます。確かめたときは、それまでのパスワードも元の `cipassword` も通らなくなりました。

試験のために作った VM は、この後片づけではなく、VM ごと消します（「[2 台のクローンの試験](clone-test.ja.md#片づけ)」）。

### cloudbase-init が処理をやり直すとき

cloudbase-init は、終えたプラグインを instance-id ごとに記録し、同じ instance-id では動かし直しません。Proxmox は instance-id を、Cloud-Init のユーザーデータ（VM 名や `cipassword` を含みます）とネットワークの設定から作ります（[qemu-server の `Cloudinit.pm`](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer/Cloudinit.pm)、[cloudbase-init の `init.py`](https://github.com/cloudbase/cloudbase-init/blob/1.1.9/cloudbaseinit/init.py)）。そのため、パスワードとネットワークの処理をやり直すのは、生成されるデータが、その VM でまだ処理していない組み合わせになったときだけです。

cloudbase-init を有効にしたまま、Cloud-Init のドライブを付けた VM で確かめた結果です。どれも、VM を止めてから起動しました。

| 変えたこと | cloudbase-init | 起動したあとの Administrator のパスワード |
|---|---|---|
| 何も変えない（Proxmox からの再起動） | やり直さない | そのまま |
| `nameserver` に、ノードの DNS と同じ値を入れる | やり直さない（データが変わらないため） | Windows の中で変えたパスワードのまま |
| `cipassword` だけを外す | やり直す | 誰も知らない乱数 |
| そのあと `cipassword` を、最初の起動と同じ値に戻す | やり直さない（最初の起動と同じデータに戻ったため） | 乱数のまま |
| VM 名を変える | やり直す | `cipassword` |

やり直したときは、`cloudbase-init.log` に `Executing plugin 'SetUserPasswordPlugin'` が出ます。やり直さないときは、起動のたびの `Skipping password reset, service running as a built-in account: LocalSystem` だけです（読み方は「[うまくいかないとき](../TROUBLESHOOTING.ja.md#ゲストの中を読む)」）。

最初の接続のあとでパスワードを変えたら、cloudbase-init を無効にするまで、VM 名を含む Cloud-Init の値を変えないでください。
