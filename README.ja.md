# Proxmox 用 Windows テンプレート（Packer）

**日本語** | [English](README.md)

手元の Windows の ISO から、[Packer](https://developer.hashicorp.com/packer) の `proxmox-iso` で、Proxmox VE 用の Sysprep 済みテンプレートを作ります。テンプレートは、Proxmox の `qm`、Web UI、Terraform などで複製して使います。複製するときに Cloud-Init で固定 IP（`ipconfig0`）と組み込み Administrator のパスワード（`cipassword`）を渡すと、複製した VM はその IP で WinRM（HTTP 5985、NTLM）の最初の接続を待ちます。

対象は Windows Server 2025・2022・2019 Datacenter（デスクトップ エクスペリエンス）、Windows 11 Enterprise、Windows 10 Enterprise（22H2、LTSC 2021・2019）で、いずれも x64 です。実機で確かめた版と環境は「[確認状況](docs/test-status.ja.md)」にあります。

## 要約（TL;DR）

1. **Proxmox のノード**（root）: Packer 用のロール、ユーザー、API トークンを作ります（[1. API トークン](#1-api-トークン)）
2. **Packer の端末**（リポジトリの直下）: `proxmox.pkrvars.hcl.example` を `private/proxmox.pkrvars.hcl` に写し、自分の環境の値を書きます（[環境に合わせる値](#環境に合わせる値)）
3. **メディアとビルド**（Packer の端末）: Windows の ISO を Proxmox の ISO 用のストレージに置いてから（[3. メディア](#3-メディア)）、次を実行します

   ```bash
   packer init .
   sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl
   read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # トークンの秘密
   sh host/fetch-virtio-win.sh -var-file=private/proxmox.pkrvars.hcl   # 権限の追加が要ります。ISO を手で置いてもかまいません
   sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl
   ```

できたテンプレートを複製するときに渡す値と、複製した VM が用意するものは「[5. テンプレートの使い方](#5-テンプレートの使い方)」にあります。

## 環境に合わせる値

`private/proxmox.pkrvars.hcl` に書きます。例は `proxmox.pkrvars.hcl.example` の値です。

| 変数 | 例 | 合わせ方 |
|---|---|---|
| `proxmox_url` | `https://pve01.lab.internal:8006/api2/json` | Proxmox の API の URL。端末が API の証明書を信頼していないときは、`SSL_CERT_FILE` も設定します（[4. ビルド](#4-ビルド)） |
| `proxmox_username` | `packer@pve!windows-template` | 手順 1 で作るトークンの ID |
| `proxmox_node` | `pve01` | ビルドする Proxmox のノード名 |
| `vm_storage_pool` | `local-lvm` | テンプレートのディスクを置くストレージ。ディレクトリ型のストレージなら、`disk_format = "qcow2"` も書きます |
| `iso_storage_pool` | `local` | ISO を置けるファイル型のストレージ（内容に「ISO イメージ」を許したもの）。ビルドのたびに、設定 CD をここへ送ります |
| `virtio_iso_file` | `local:iso/virtio-win-0.1.302.iso` | virtio-win の ISO の場所（`<ストレージ>:iso/<ファイル名>`） |
| `bridge`、`vlan_tag` | `vmbr0`、なし | ビルド中の VM の NIC をつなぐブリッジと VLAN タグ。ノードにあるブリッジの名前（Web UI のノードの「システム」→「ネットワーク」）を書きます。テンプレートと、そこから複製した VM は、この NIC を受け継ぎます（複製ごとに変えるには「[5. テンプレートの使い方](#5-テンプレートの使い方)」） |
| `build_ip`、`build_prefix_length` | `192.168.56.50`、`24` | ビルド中だけ VM に付ける固定 IP。そのブリッジのネットワークで空いていて、DHCP の範囲の外のアドレスにします。2 つを同時にビルドするなら、別々のアドレスにします |
| `build_gateway`、`build_winrm_remote_address` | なし、`LocalSubnet` | Packer の端末が `build_ip` と別のサブネットにあるときだけ、ゲートウェイと、ビルド中の WinRM（5986）を許す端末のアドレスか CIDR を書きます |
| `bootstrap_winrm_remote_address` | `LocalSubnet`（省略時） | 複製した VM の WinRM（5985）に接続してよい送り元。テンプレートに書き込まれるため、最初の接続までは複製ごとに変えられません。Ansible などを動かす端末のアドレスか CIDR を、ビルドの前に決めます |
| `cloudbase_init_msi` | `/srv/packer/media/CloudbaseInitSetup_1_1_9_x64.msi` | Packer の端末の上の、cloudbase-init の MSI のパス |

ほかに、テンプレートの VM ID（`vm_id`。既定では Proxmox が空いている番号を選びます）、リソースプール（`proxmox_pool`）、CPU の種類（`cpu_type`。既定は `x86-64-v2-AES`）、コア数、メモリ、ディスクの大きさ（`cores`、`memory`、`disk_size`）、言語、地域、タイムゾーン（`ui_language`、`input_locale`、`system_locale`、`user_locale`、`time_zone`。既定は日本語と東京）を変えられます。Windows 11 では、スマート アプリ コントロールを Off にしたテンプレートも作れます（`disable_smart_app_control`。既定は `false` で、変えません。理由と注意は「[ビルドの詳細](docs/build.ja.md#スマート-アプリ-コントロール)」）。すべての変数と説明は [variables.pkr.hcl](variables.pkr.hcl) にあります。

あわせて、次も自分の環境の名前にします。

- 手順 1 のコマンドの `pve01`（`proxmox_node`）と、`/storage/local` の `local`（`iso_storage_pool`）
- メディアの変数ファイルの `windows_iso_file`。評価版の変数ファイルは `local:iso/...` を指しています。ほかのストレージやファイル名にするときは、`private/` に写して直します（[2. 変数ファイル](#2-変数ファイル)）
- 複製ごとの IP、パスワード、ゲートウェイ、DNS（[5. テンプレートの使い方](#5-テンプレートの使い方)）

## 必要なもの

- Proxmox VE 9。ノードの root で、手順 1 のコマンドを実行できること
- Packer を動かす Linux（Ubuntu Server など）
  - Packer 1.11 以上。Proxmox プラグイン 1.2.4 は `packer init` で入ります
  - `xorriso`（設定 CD を作ります）と `curl`。`sudo apt install xorriso curl`
- Windows の ISO（評価版、ボリュームライセンス、Visual Studio サブスクリプションのもの）、virtio-win 0.1.302 の ISO、cloudbase-init 1.1.9 の MSI（[3. メディア](#3-メディア)）
- ビルド中の VM に付ける固定 IPv4 アドレス（`build_ip`）。ビルドに、インターネットへの接続は要りません

## 1. API トークン

Proxmox のノードで root として実行します。`pve01` と `local` は、自分のノード名と ISO 用のストレージ（`iso_storage_pool`）に変えます。トークンの秘密は、最後のコマンドのときに 1 回だけ表示されます。ファイルには書かず、ビルドのたびに環境変数 `PROXMOX_TOKEN` に入れます。

```sh
pveum role add WindowsTemplatePacker --privs "Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.Audit VM.Allocate VM.Audit VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Console VM.PowerMgmt"
pveum role add WindowsTemplatePackerIso --privs "Datastore.Allocate Datastore.AllocateTemplate Datastore.Audit"
pveum user add packer@pve --comment "Packer: proxmox-windows-templates"
pveum acl modify / --users packer@pve --roles WindowsTemplatePacker
pveum acl modify /storage/local --users packer@pve --roles WindowsTemplatePackerIso
pveum user token add packer@pve windows-template --privsep 0
```

- VM のディスクも ISO と同じストレージに置く（`vm_storage_pool` と `iso_storage_pool` が同じ）ときは、`WindowsTemplatePackerIso` に `Datastore.AllocateSpace` も足します
- このトークンでは、VM の複製も、ゲストエージェントへの問い合わせもできません。Terraform などで複製するときは、別のトークンを使います
- それぞれの権限が要る理由は「[ビルドの詳細](docs/build.ja.md#api-トークンの権限)」にあります

virtio-win の ISO を `host/fetch-virtio-win.sh` で Proxmox に取得させるときだけ、次も実行します。`Sys.AccessNetwork` は、ノードから任意の URL へ接続させる権限なので、取得が終わったら外します。ISO を手で置くなら要りません。

```sh
pveum role add WindowsTemplateMedia --privs "Sys.AccessNetwork"
pveum acl modify /nodes/pve01 --users packer@pve --roles WindowsTemplatePacker,WindowsTemplateMedia
# 取得が終わったら
pveum acl delete /nodes/pve01 --users packer@pve --roles WindowsTemplateMedia
```

## 2. 変数ファイル

```bash
mkdir -p private
cp proxmox.pkrvars.hcl.example private/proxmox.pkrvars.hcl
```

`private/` は Git の管理外です。「[環境に合わせる値](#環境に合わせる値)」のとおりに書きます。トークンの秘密は書きません。

Windows のメディアごとの値は、2 つ目の変数ファイルにあります。ビルドのときに、Proxmox 用のファイルと一緒に渡します。

| ファイル | メディア |
|---|---|
| `windows-server-2025-eval.pkrvars.hcl` | Windows Server 2025 Datacenter（デスクトップ エクスペリエンス）の評価版 |
| `windows-server-2022-eval.pkrvars.hcl` | Windows Server 2022 Datacenter（デスクトップ エクスペリエンス）の評価版 |
| `windows-server-2019-eval.pkrvars.hcl` | Windows Server 2019 Datacenter（デスクトップ エクスペリエンス）の評価版 |
| `windows-11-enterprise-eval.pkrvars.hcl` | Windows 11 Enterprise の評価版 |
| `windows-server-2025.pkrvars.hcl.sample` | Windows Server 2025 Datacenter（デスクトップ エクスペリエンス）の製品版 |
| `windows-server-2022.pkrvars.hcl.sample` | Windows Server 2022 Datacenter（デスクトップ エクスペリエンス）の製品版 |
| `windows-server-2019.pkrvars.hcl.sample` | Windows Server 2019 Datacenter（デスクトップ エクスペリエンス）の製品版 |
| `windows-11-enterprise.pkrvars.hcl.sample` | Windows 11 Enterprise（ボリュームライセンス、Visual Studio サブスクリプションの business editions のメディア） |
| `windows-10-enterprise-22h2.pkrvars.hcl.sample` | Windows 10 Enterprise 22H2（一般提供チャネル、ビルド `19045`）の製品版 |
| `windows-10-enterprise-ltsc-2021.pkrvars.hcl.sample` | Windows 10 Enterprise LTSC 2021（21H2、ビルド `19044`）の製品版 |
| `windows-10-enterprise-ltsc-2019.pkrvars.hcl.sample` | Windows 10 Enterprise LTSC 2019（1809、ビルド `17763`）の製品版 |

評価版のファイルは、そのまま使えます（ISO を決まった名前で置くだけです。[3. メディア](#3-メディア)）。評価版でないメディアは、`.sample` を `private/` に写し、ISO の場所とプロダクトキーを書きます。

```bash
cp windows-server-2025.pkrvars.hcl.sample private/windows-server-2025.pkrvars.hcl
chmod 600 private/windows-server-2025.pkrvars.hcl   # キーを書くので、自分だけが読めるようにします
```

| 変数 | 内容 |
|---|---|
| `windows_iso_path` か `windows_iso_file` | ISO の場所。Packer の端末のパス（ビルドのたびに Proxmox へ送ります）か、Proxmox の `<ストレージ>:iso/<ファイル名>` |
| `windows_image_index` | `sources/install.wim` の中のイメージ番号 |
| `windows_edition_id`、`windows_installation_type` | そのイメージの EditionID とインストールの種類（`Server` か `Client`）。入れたあとの Windows と違えば、ビルドを止めます |
| `windows_build_number` | 入れたあとに照合するビルド番号（省略可） |
| `virtio_driver_os` | virtio-win のドライバーのフォルダー（`2k25`、`2k22`、`2k19`、`w11`、`w10`） |
| `template_name` | テンプレートの名前 |
| `setup_product_key`、`product_key` | セットアップでエディションを選ぶキーと、ライセンス認証に使うキー（MAK など） |
| `ui_language` | 表示言語。メディアの言語に合わせます（英語のメディアなら `en-US`） |

- イメージ番号、EditionID、インストールの種類、言語は、メディアによって違います。ビルドの前に `wiminfo` で確かめます

  ```bash
  sudo mount -o loop,ro /srv/packer/media/windows-11-enterprise.iso /mnt
  wiminfo /mnt/sources/install.wim   # イメージごとに Index、Edition ID、Installation Type、Languages が出ます
  sudo umount /mnt
  ```

- キーは `private/` の中のファイルか、環境変数 `PKR_VAR_product_key` にだけ書きます。リポジトリ直下の変数ファイルに書くと、`tests/test_template.py` が失敗します
- テンプレートは自動のライセンス認証を止めています（`SkipAutoActivation`）。複製した VM は未認証で起動します
- 値ごとの詳しい説明、キーの渡し方、ライセンス認証の方法は「[ビルドの詳細](docs/build.ja.md#変数ファイルの詳細)」にあります

## 3. メディア

| ファイル | SHA-256 | 置く場所 |
|---|---|---|
| `26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso` | `75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331` | Proxmox の ISO 用のストレージ（Windows Server 2025 評価版） |
| `26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso` | `8fb2cc19c8aee87a688c1cb73e726816c01f0c6ee9a17bb2fb73e4533837e698` | Proxmox の ISO 用のストレージ（Windows 11 Enterprise 評価版） |
| `virtio-win-0.1.302.iso` | `303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d` | Proxmox の ISO 用のストレージ |
| `CloudbaseInitSetup_1_1_9_x64.msi` | `ffbf80515a7311ed00800276a6af7aab23b41d7acf13e79ce3d2d56844f638f7` | Packer の端末（`cloudbase_init_msi` のパス） |

- **Windows の ISO:** Web UI のストレージの「ISO イメージ」→「アップロード」で置きます。評価版の変数ファイルを使うときは、上の表の元のファイル名のまま置きます（Windows Server 2022・2019 の評価版は `windows-server-2022-eval.iso`・`windows-server-2019-eval.iso`）。Packer の端末にある ISO を、ビルドのたびに Packer に送らせることもできます（`windows_iso_path`）
- **virtio-win と cloudbase-init:** 要約（TL;DR）の 2 つのスクリプトが、`variables.pkr.hcl` に固定した URL から取得し、SHA-256 が合うときだけ置きます。同じハッシュのファイルがすでにあれば、取得しません。手で置いてもかまいません
- 置き方の詳細（権限を足さずに `pvesh` で取得する方法、評価版の入手先など）は「[ビルドの詳細](docs/build.ja.md#メディアの詳細)」にあります

## 4. ビルド

リポジトリの直下で実行します。

```bash
packer init .
read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # トークンの秘密。画面にもシェルの履歴にも残りません
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl
```

- ほかの版は、2 つ目の変数ファイルを差し替えます（例: `-var-file=windows-11-enterprise-eval.pkrvars.hcl`）。2 つを同時にビルドするときは、`-var build_ip=192.168.56.51` のように別のアドレスにします
- 端末が Proxmox の API の証明書を信頼していないときは、ノードの `/etc/pve/pve-root-ca.pem` を端末に写し、`export SSL_CERT_FILE=<そのファイル>` を設定してから実行します
- 終わると、`template_name`（例: `tmpl-ws2025-eval`）のテンプレートができます。VM ID は、Packer の出力か、ノードの `qm list` で確かめます
- Windows 11 Enterprise の評価版は、評価期間が終わっていると、起動から約 1 時間で電源が切れます。ビルドはその前に終える必要があります（[評価版の毎時シャットダウン](TROUBLESHOOTING.ja.md#評価版の毎時シャットダウン)）
- ビルドの前に確かめること、ビルドの中で起きること、失敗した VM を残して調べる方法は「[ビルドの詳細](docs/build.ja.md)」に、症状ごとの見どころは「[うまくいかないとき](TROUBLESHOOTING.ja.md#ビルド)」にあります

## 5. テンプレートの使い方

テンプレートを複製し、最初に起動する前に、Cloud-Init の値を入れます。

| 値 | 要否 | 内容 |
|---|---|---|
| `ipconfig0` | 必須 | 固定 IP。例: `ip=192.168.56.90/24`。ほかのサブネットから接続するなら、`,gw=192.168.56.1` のようにゲートウェイも付けます |
| `cipassword` | 必須 | 組み込み Administrator のパスワード。その Windows のパスワードのポリシーに合うもの |
| `nameserver`、`searchdomain` | 省略可 | 省くと、Proxmox のノードの DNS の設定（`/etc/resolv.conf`）が使われます |
| `net0` | 省略可 | テンプレートのブリッジと VLAN を受け継ぎます。変えるなら、最初の起動の前に変えます（例: `qm set 190 --net0 virtio,bridge=vmbr1,tag=20`） |

複製した VM は、最初の起動で次のようになります。

- cloudbase-init が、Administrator のパスワードを `cipassword` にし、`ipconfig0` の IP を付けます。QEMU ゲストエージェントが、その IP を Proxmox に報告します（VM の概要、`qm guest cmd <VM ID> network-get-interfaces`）
- IP が出たときには、WinRM の HTTP 5985 が、`bootstrap_winrm_remote_address` からの `Administrator` の接続（NTLM、メッセージの暗号化あり）を待っています。VM を再起動したあとは、WinRM が開くのは IP が出てから約 2 分あとです
- Windows のホスト名は、Windows が自動で付けます。Proxmox の VM 名とは一致しません

`qm` での例（ノードの root。テンプレート 9000 から VM 190 を作ります）:

```bash
qm clone 9000 190 --name srv01 --full
qm set 190 --ipconfig0 ip=192.168.56.90/24
read -rs PW && qm set 190 --cipassword "$PW"; unset PW   # パスワードを入れて Enter（画面には出ません）
qm start 190
```

Terraform の [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest/docs/resources/virtual_environment_vm) プロバイダーでの例:

```hcl
resource "proxmox_virtual_environment_vm" "srv01" {
  node_name = "pve01"
  name      = "srv01"

  clone {
    vm_id = 9000
    full  = true
  }

  agent {
    enabled = true
  }

  initialization {
    interface = "ide0" # テンプレートの Cloud-Init のドライブ
    ip_config {
      ipv4 {
        address = "192.168.56.90/24"
      }
    }
    user_account {
      password = var.admin_password # Terraform の state に平文で残ります
    }
  }
}
```

プロバイダーの設定と変数を含む全体は、[docs/examples/terraform](docs/examples/terraform/) にあります。そこで `terraform test` を実行すると、複製から IP の報告までを確かめられます。

接続の確認（管理用の端末。Ansible と、同じ Python 環境の `pywinrm`、`ansible.windows` コレクションが要ります）:

```bash
ansible -i '192.168.56.90,' all -m ansible.windows.win_ping -u Administrator --ask-pass \
  -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
```

`--ask-pass` は WinRM でも `SSH password:` と聞きます。そこに `cipassword` を入れます。`SUCCESS` と `"ping": "pong"` が出れば、接続できています。

IP が出るまで待つ方法、Terraform のサンプルの使い方と注意（トークンの権限、`on_boot` の既定値、state）、Cloud-Init の値の注意は「[クローンの作り方と最初の接続](docs/clones.ja.md)」に、うまくいかないときは「[うまくいかないとき](TROUBLESHOOTING.ja.md#複製した-vm)」にあります。

## 6. 最初の接続のあと

最初の接続のための設定（`cipassword` の Administrator、HTTP 5985 のリスナー、動いたままの cloudbase-init）は一時的なものです。HTTP 5985 は、NTLM のメッセージの暗号化が必須でも、証明書で相手を確かめる HTTPS の代わりにはなりません。`bootstrap_winrm_remote_address` を信頼できる管理用の端末に絞り、外に公開しないでください。

運用に入れる前に、構成管理ツールで次の順に片づけます。

1. より安全な管理経路（例: HTTPS とクライアント証明書の認証）を作り、そちらに切り替える
2. サービス `cloudbase-init` を止めて、無効にする
3. Administrator のパスワードを変える
4. HTTP 5985 のリスナーと、ファイアウォール規則 `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In` を消す
5. VM を止めてから、`cipassword` と Cloud-Init のドライブを外す（例: `qm set 190 --delete cipassword,ide0`）

手順 2 より前に Cloud-Init の値（VM 名を含む）を変えて起動すると、cloudbase-init がパスワードの処理をやり直し、Administrator のパスワードを `cipassword` に戻します。`cipassword` だけを外したときは、誰も知らない乱数のパスワードになります。詳しくは「[クローンの作り方と最初の接続](docs/clones.ja.md#最初の接続のあと)」にあります。

## もっと詳しく

| 文書 | 内容 |
|---|---|
| [ビルドの詳細](docs/build.ja.md) | テンプレートの中身、トークンの権限の理由、メディアと変数ファイルの詳細、プロダクトキー、ビルドの前に確かめること、ビルドの中で起きること |
| [クローンの作り方と最初の接続](docs/clones.ja.md) | `qm` と Terraform での複製、IP と WinRM の待ち方、Cloud-Init の値の注意、最初の接続のあとの後片づけ |
| [Terraform のサンプル](docs/examples/terraform/) | テンプレートから 1 台を作る構成と、それを確かめる `terraform test`。使い方は「クローンの作り方と最初の接続」にあります |
| [うまくいかないとき](TROUBLESHOOTING.ja.md) | ビルドの失敗、複製した VM の症状ごとの確かめ方、評価版の毎時シャットダウン |
| [確認状況](docs/test-status.ja.md) | 確かめた版と環境、実機での結果、まだ確かめていないこと、静的なテスト |
| [2 台のクローンの試験](docs/clone-test.ja.md) | 同じテンプレートから 2 台を複製して確かめる手順と、その結果 |

## ライセンス

このリポジトリは [MIT ライセンス](LICENSE) のもとで提供します。Windows のメディアとライセンスは、各自で用意します。
