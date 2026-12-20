# Proxmox 用 Windows テンプレート（Packer）

**日本語** | [English](README.md)

Proxmox VE の上で、Windows Server 2025・2022・2019、Windows 11 Enterprise、Windows 10 Enterprise（22H2、LTSC 2021・2019）の Sysprep 済みテンプレートを [Packer](https://developer.hashicorp.com/packer) の `proxmox-iso` で作ります。メディアに合う変数ファイルは手順 3、実際にビルドと複製を確かめた版は「確認状況」にあります。複製した VM は、Proxmox の Cloud-Init（`cipassword` と `ipconfig0`）で組み込み Administrator のパスワードと固定 IP を受け取り、WinRM の HTTP 5985（NTLM）で、構成管理ツール（Ansible など）からの最初の接続を待ちます（「6. 最初の接続のあとにすること」）。

**QEMU ゲストエージェントは組み込み済みです。** クローンの初回起動後、Windows が実際に取得した IP アドレスを Proxmox の VM 概要や API で確認できます。Windows のコンソールを開く必要はありません。

## テンプレートの中身

| 項目 | 内容 |
|---|---|
| QEMU ゲストエージェント | virtio-win 0.1.302 の `qemu-ga-x86_64.msi`。Proxmox の VM の概要に IP アドレスが出ます |
| VirtIO ドライバー | 同じ ISO の `virtio-win-gt-x64.msi`（SCSI、ネットワーク、シリアル、バルーンなど） |
| cloudbase-init 1.1.9 | LocalSystem で動くサービス（専用のローカルアカウントは作りません）。設定ドライブだけを読み、パスワード、IP アドレス、ボリュームの拡張の順に処理します。テンプレートでは手動起動・停止のままです |
| 初回起動の処理 | `SetupComplete.cmd` から `Initialize-Clone.ps1` が動き、WinRM の HTTP リスナーを用意してから cloudbase-init を起動します |
| 組み込み Administrator | 有効。パスワードはビルドごとの乱数で、誰も知りません。複製した VM では cloudbase-init が `cipassword` に変えます |
| WinRM | 複製した VM の初回起動で、HTTP 5985、Negotiate（NTLM）、Basic・CredSSP・暗号化なしの通信は無効。ファイアウォールは `bootstrap_winrm_remote_address`（既定は同じサブネット）からだけ許可します |

テンプレートには、パスワード、プロダクトキー、秘密鍵を平文では残しません。プロダクトキーは Windows のライセンス情報として入ります。キーとビルド用のパスワードが平文で入る応答ファイルの写しは、ビルドの最後に消し、消せなければビルドを止めます。

## 必要なもの

- Proxmox VE 9 と、Packer 用の API トークン（下の手順 1）
- Packer を動かす Linux（Ubuntu Server など）
  - Packer 1.11 以上。Proxmox プラグインは `packer init` で 1.2.4 を入れます
  - `xorriso`（設定 CD を作ります）。`sudo apt install xorriso`
  - `curl`（Sysprep のあとで VM が止まるのを Proxmox の API で待ちます）
- メディア（SHA-256 は下の表）
  - Windows の ISO（評価版、またはボリュームライセンスや Visual Studio サブスクリプションのもの。手順 2）
  - [virtio-win 0.1.302](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/) の `virtio-win-0.1.302.iso`
  - [cloudbase-init 1.1.9](https://github.com/cloudbase/cloudbase-init/releases/tag/1.1.9) の `CloudbaseInitSetup_1_1_9_x64.msi`（Packer の端末に置きます）
  - virtio-win と cloudbase-init は、手順 2 のスクリプトで取得することもできます
- ビルド中の VM に付ける固定 IPv4 アドレス。DHCP の範囲の外で、Packer の端末から 5986/TCP で届くこと
- インターネットへの接続は不要です。ビルド中の VM に既定ゲートウェイは付けません（`build_gateway` で付けられます）

| ファイル | SHA-256 |
|---|---|
| `26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso` | `75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331` |
| `26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso` | `8fb2cc19c8aee87a688c1cb73e726816c01f0c6ee9a17bb2fb73e4533837e698` |
| `virtio-win-0.1.302.iso` | `303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d` |
| `CloudbaseInitSetup_1_1_9_x64.msi` | `ffbf80515a7311ed00800276a6af7aab23b41d7acf13e79ce3d2d56844f638f7`（GitHub のリリースに載っている値） |

virtio-win の配布元はチェックサムを公開していないため、HTTPS で取得した ISO のハッシュを記録しています。取得のスクリプトが照合に使う値（`variables.pkr.hcl` の `virtio_iso_sha256` と `cloudbase_init_msi_sha256`）も、この表と同じです。ISO の中の 2 つの MSI はゲストの中でもハッシュを確かめてから入れます（`variables.pkr.hcl` の `*_sha256`）。

## 1. API トークン

Proxmox のノードで root として実行します。トークンの秘密はこのときに 1 回だけ表示されます。

```sh
pveum role add WindowsTemplatePacker --privs "Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.Audit VM.Allocate VM.Audit VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Console VM.PowerMgmt"
pveum role add WindowsTemplatePackerIso --privs "Datastore.Allocate Datastore.AllocateTemplate Datastore.Audit"
pveum user add packer@pve --comment "Packer: proxmox-windows-templates"
pveum acl modify / --users packer@pve --roles WindowsTemplatePacker
pveum acl modify /storage/local --users packer@pve --roles WindowsTemplatePackerIso
pveum user token add packer@pve windows-template --privsep 0
```

- `/storage/local` の `local` は、`iso_storage_pool` に指定するストレージです。Packer はビルドの最後に、アップロードした設定 CD をそのストレージから消します。ボリュームの削除には `Datastore.Allocate` が必要なため、このストレージにだけ付けます。消せないと、テンプレートができていてもビルドは失敗になります
- Proxmox VE では、より具体的なパス（`/storage/local`）の ACL が `/` から受け継ぐ権限を置き換えます。そのため `WindowsTemplatePackerIso` には、このストレージで要る権限（アップロードの `Datastore.AllocateTemplate`、ISO を VM につなぐための `Datastore.Audit`）も入れます
- VM のディスクも同じストレージに置く（`vm_storage_pool` と `iso_storage_pool` が同じ）ときは、`WindowsTemplatePackerIso` の `--privs` に `Datastore.AllocateSpace` も足します。システムディスク、EFI ディスク、TPM の領域を作るのに要るためです（Cloud-Init のドライブは、この権限を調べずに作られます。qemu-server の `PVE/API2/Qemu.pm` で確かめました）。そのストレージには、内容として ISO イメージとディスクイメージの両方を許しておきます
- `VM.Console` は、インストーラーの「Press any key」にキーを送るために使います
- Proxmox VE 9 では `VM.Monitor` がなくなりました。Packer はビルド中の VM のアドレスをゲストエージェントに聞かず `build_ip` に接続するため、`VM.GuestAgent.*` の権限も要りません
- トークンは `--privsep 0` で、ユーザー `packer@pve` と同じ権限になります

virtio-win の ISO を、手順 2 のスクリプト（`host/fetch-virtio-win.sh`）で Proxmox に取得させるときは、次も実行します。ISO を手で置くときは要りません。

```sh
pveum role add WindowsTemplateMedia --privs "Sys.AccessNetwork"
pveum acl modify /nodes/pve01 --users packer@pve --roles WindowsTemplatePacker,WindowsTemplateMedia
```

- Proxmox の URL からのダウンロード（API の download-url）には、ISO 置き場の `Datastore.AllocateTemplate`（`WindowsTemplatePackerIso` にあります）と、ノードの `Sys.AccessNetwork` が要ります。`Sys.AccessNetwork` は、ノードから任意の URL へ接続させる権限です。代わりに `/` の `Sys.Audit` と `Sys.Modify` でも許されますが、`Sys.Modify` はノードの設定を変えられる権限なので、使いません
- `pve01` はノード名（`proxmox_node`）です。ノードのパスに付けた ACL は `/` から受け継ぐ権限を置き換えるため、`WindowsTemplatePacker` も同じパスに付けます
- `Sys.AccessNetwork` で使えるようになるのは、URL からストレージへのダウンロード、URL の情報（サイズ、名前、種類）の問い合わせ、OCI レジストリのタグの問い合わせとイメージの取得です（pve-storage の `PVE/API2/Storage/Status.pm`、pve-manager の `PVE/API2/Nodes.pm`）。トークンを持つ人が、ノードを経由して、ノードから届く任意の宛先（Packer の端末からは届かない管理用のネットワークなど）に HTTP の要求を出せるようになります
- Proxmox はこの権限を、`Sys.Modify` や `Sys.PowerMgmt` と同じ、もっとも強い組に分類しています。組み込みのロールで持っているのは `Administrator` だけで、`PVEAdmin` にもありません（pve-access-control の `PVE/AccessControl.pm`。Proxmox VE 9.3.1 で確かめました）
- virtio-win の取得は版ごとに 1 回です。本番では、取得する間だけ付けて終わったら外すか、付けずに手順 2 の `pvesh` を root で実行することをすすめます。外すときは次のとおりです

```sh
pveum acl delete /nodes/pve01 --users packer@pve --roles WindowsTemplateMedia
```

## 2. メディアの配置

virtio-win の ISO と cloudbase-init の MSI は、スクリプトで取得できます。どちらも、`variables.pkr.hcl` に固定した URL と SHA-256 を使い、ハッシュが合わなければ置きません。リポジトリの直下で、手順 3 の変数ファイルを作ってから実行します。

```bash
packer init .
sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl
read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # トークンの秘密
sh host/fetch-virtio-win.sh -var-file=private/proxmox.pkrvars.hcl
```

- `fetch-cloudbase-init.sh` は、GitHub のリリースから、`cloudbase_init_msi` のパスに保存します。リポジトリの中に置くなら `media/` を使います（git の管理対象外です）。たとえば `cloudbase_init_msi = "media/CloudbaseInitSetup_1_1_9_x64.msi"` と書くと、リポジトリの直下で実行したときの `media/` を指します。照合するハッシュは、リリースのページに載っている値です。同じハッシュのファイルがすでにあれば何もせず、違うファイルがあればそのままにして失敗します
- `fetch-virtio-win.sh` は、Proxmox に URL からのダウンロードを頼み、`virtio_iso_file` の名前で保存させます。照合は Proxmox がします。同じハッシュのファイルがすでにあれば、Proxmox はダウンロードしません。同じ名前で中身の違うファイルがあれば、上書きせずに失敗します
- `fetch-virtio-win.sh` は Proxmox の API に curl でつなぎます。端末が API の証明書を信頼していないときは、手順 4 と同じく、先に `export SSL_CERT_FILE=<クラスターの CA>` を設定します（設定しないと、要求を送る前に証明書の検証で止まります）
- `fetch-virtio-win.sh` には、手順 1 の追加の権限と、ノードからインターネットへの接続が要ります。データセンターの設定に `http_proxy` があれば、Proxmox はそれを使います。ISO は約 840 MiB です。待つのをやめても（Ctrl+C）、Proxmox のダウンロードは続きます
- 権限を足したくないときは、ノードの上で root として同じことができます。Web UI のストレージの ISO イメージの画面にも、URL を指定してダウンロードする機能があり、ハッシュのアルゴリズム（SHA-256）と値を入れられます

```sh
pvesh create /nodes/pve01/storage/local/download-url --content iso --filename virtio-win-0.1.302.iso \
  --url https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/virtio-win-0.1.302.iso \
  --checksum 303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d --checksum-algorithm sha256
```

取得の動きは、Proxmox VE のソース（pve-storage の `PVE/API2/Storage/Status.pm` の download-url、pve-common の `PVE/Tools.pm` の `download_file_from_url`、pve-manager の `PVE/API2/Tasks.pm`、pve-access-control の `PVE/AccessControl.pm`）と、GitHub のリリースの API で確かめました。

手で置くときは、virtio-win の ISO を Proxmox の ISO 用ストレージ（例: `local`、`/var/lib/vz/template/iso/`）に置き、ノードの上でハッシュを確かめます。cloudbase-init の MSI は、Packer の端末の `cloudbase_init_msi` のパスに置きます。

```sh
sha256sum /var/lib/vz/template/iso/*.iso
```

Windows の ISO は、次のどちらかに置きます。

- **Packer の端末:** メディアのファイルの `windows_iso_path` に、ISO のパスを書きます。ビルドのたびに Packer が `iso_storage_pool` へ同じファイル名でアップロードし、同じ名前のファイルがあれば上書きします。アップロードした ISO は、ビルドのあとも Proxmox に残ります（Packer が消すのは、自分で作った設定 CD だけです）。数 GB を毎回送るので、回線によっては数分かかります。`windows_iso_checksum` に `sha256:<ダウンロードページの値>` を書くと、送る前に照合します。既定の `none` では照合しません
- **Proxmox:** virtio-win と同じ場所に置き、`windows_iso_file` に `local:iso/<ファイル名>` を書きます。評価版のファイルはこの書き方です

`windows_iso_path` を書いたときは、`windows_iso_file` は使いません。

Windows Server 2022 と 2019 の評価版は、Microsoft Evaluation Center から日本語の 64 ビット ISO を取得できます。手順 3 の評価版の変数ファイルをそのまま使うときは、対応する ISO を Proxmox の `local` に `windows-server-2022-eval.iso` または `windows-server-2019-eval.iso` という名前で置きます。元のファイル名や別のストレージを使うときは、変数ファイルを `private/` に写して `windows_iso_file` を合わせます。[Windows Server 2022 評価版](https://www.microsoft.com/ja-jp/evalcenter/download-windows-server-2022)・[Windows Server 2019 評価版](https://www.microsoft.com/ja-jp/evalcenter/download-windows-server-2019)

Windows 10 Enterprise のサンプルには、手順 3 で選んだエディションとリリースの日本語 x64 ISO を用意します。契約で利用できるメディアは Microsoft 365 管理センターで確認できます。[ボリュームライセンス製品のダウンロード](https://learn.microsoft.com/ja-jp/microsoft-365/commerce/download-vl-products)

## 3. 変数ファイル

```bash
mkdir -p private
cp proxmox.pkrvars.hcl.example private/proxmox.pkrvars.hcl
```

`private/` は Git の管理外です。ノード名、ストレージ、ブリッジ、ビルド用のアドレス、cloudbase-init の MSI のパスを書きます。トークンの秘密は書きません。

Windows のメディアごとの値は、別のファイルにあります。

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

Windows 10 の ISO を選ぶときは、エディションとリリースを上の表に合わせます。22H2 の `Edition ID` は `Enterprise`、LTSC 2021 と LTSC 2019 はどちらも `EnterpriseS` です。LTSC の 2 つは、ビルド番号も確かめます。Windows 10 Enterprise 22H2 の通常のサポートは終了しています。ESU に登録したデバイスは、対象のセキュリティ更新を引き続き受け取れます。[Windows 10 のリリース情報](https://learn.microsoft.com/ja-jp/windows/release-health/release-information)・[Windows 10 の拡張セキュリティ更新プログラム（ESU）](https://learn.microsoft.com/ja-jp/windows/whats-new/extended-security-updates)

評価版でないメディアは、`.sample` を `private/` に写して使います。ISO を `windows_iso_path` の場所に置き、ファイルの最後の `product_key` の行の先頭の `#` を外してキーを書けば、そのままビルドできます。その前に、イメージ番号と言語がメディアと合っているかを確かめます（下の表のあと）。

```bash
cp windows-server-2025.pkrvars.hcl.sample private/windows-server-2025.pkrvars.hcl
chmod 600 private/windows-server-2025.pkrvars.hcl
# ISO を /srv/packer/media/windows-server-2025.iso に置き、最後の product_key の行の # を外してキーを書く
```

メディアのファイルの値は次のとおりです。

| 変数 | 内容 |
|---|---|
| `windows_iso_path`、`windows_iso_file` | ISO の場所（「2. メディアの配置」） |
| `windows_image_index` | `sources\install.wim` の中のイメージ番号 |
| `windows_edition_id` | そのイメージの EditionID（例: `ServerDatacenter`、`Enterprise`）。入れたあとに一致しなければビルドを止めます |
| `windows_build_number` | 更新番号を除いた OS のビルド番号（Windows Server 2022 は `20348`、Windows Server 2019 は `17763`、Windows 10 は上の表）。値を指定した場合はインストール後に照合します |
| `virtio_driver_os` | virtio-win ISO にあるドライバーのフォルダー名。Server 2025・2022・2019 は `2k25`・`2k22`・`2k19`、Windows 11・10 は `w11`・`w10` |
| `template_name` | テンプレートの名前 |
| `setup_product_key`、`product_key` | プロダクトキー（下の「プロダクトキー」） |
| `ui_language` | 表示言語。既定は `ja-JP` で、メディアに入っている言語にします。英語のメディアなら `en-US`（サンプルにコメントで書いてあります） |

イメージ番号、EditionID、インストールの種類、言語は、ISO の中の `sources/install.wim` で確かめます。Packer の端末（Linux）では、ISO をマウントして `wiminfo` で見ます（`sudo apt install wimtools`）。`install.wim` を取り出す必要はありません。

```bash
sudo mount -o loop,ro /srv/packer/media/windows-11-enterprise.iso /mnt
wiminfo /mnt/sources/install.wim   # イメージごとに Index、Edition ID、Installation Type、Languages が出ます
sudo umount /mnt
```

Windows では、ISO をマウントして `Get-WindowsImage -ImagePath E:\sources\install.wim -Index 4` で確かめられます。

- `Index` を `windows_image_index` に、`Edition ID` を `windows_edition_id` に、`Installation Type` を `windows_installation_type` に書きます。EditionID が違うと、インストールが終わって Packer が接続したところでビルドが止まります
- Windows Server は「デスクトップ エクスペリエンス」のイメージ（`Installation Type` が `Server`）を選びます。Server Core（`Server Core`）には対応していません
- 同じエディションでも、イメージの並び順はメディアによって違います。サンプルのイメージ番号は目安です
- `Languages` が `ja-JP` でなければ、`ui_language` をその言語にします。メディアにない言語を指定したときの動きは Microsoft の文書に書かれていないため、合わせておきます

ビルド時の Proxmox のゲスト OS 種別は、Windows Server 2019 と Windows 10 が `win10`、Windows Server 2025・2022 と Windows 11 が `win11` です。どちらも、cloudbase-init が読む `configdrive2` 形式になります。[Proxmox VE のゲスト OS 種別](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer.pm)・[Cloud-Init の形式](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer/Cloudinit.pm)

Windows Server の版とエディションごとの設定は、VMware が公開している vSphere 用 Packer の定義を参考にしています。各 ISO のイメージ番号と VirtIO のフォルダー名を変数ファイルで指定し、共通の Proxmox ビルドに渡します。[vSphere 用 Packer の Windows Server 定義](https://github.com/vmware/packer-examples-for-vsphere/tree/develop/builds/windows/server)

### プロダクトキー

Windows の応答ファイルには、プロダクトキーを書く場所が 2 つあります。Microsoft の文書では、役割が次のように分かれています。

| 変数 | 応答ファイルの設定 | 役割 |
|---|---|---|
| `setup_product_key` | `Microsoft-Windows-Setup` の `UserData/ProductKey/Key`（windowsPE パス） | インストールするエディションを決めます。ボリュームライセンスのメディアでは、これがないとセットアップがキーの入力画面で止まります |
| `product_key` | `Microsoft-Windows-Shell-Setup` の `ProductKey`（specialize パス） | ライセンス認証に使うキーです。MAK はここに書く必要があります |

- サンプルの `setup_product_key` には、Microsoft が公開している KMS クライアント セットアップ キーを入れてあります。秘密ではありません。2 つのキーは別のものでかまいません
- `product_key` が空なら、テンプレートには `setup_product_key` のキーが残ります。`setup_product_key` が空なら、セットアップにも `product_key` を使います
- キーを書いたファイルは、`chmod 600` で自分だけが読めるようにします。キーは `private/` の中のファイルにだけ書きます。リポジトリ直下の変数ファイル（`*.pkrvars.hcl`、`*.sample`、`*.example`）に書くと、`tests/test_template.py` が失敗します（失敗の表示にキーは出ません）
- ファイルに書かずに、`PKR_VAR_product_key` 環境変数で渡すこともできます。そのときは `product_key` の行をコメントのままにします。値が空でも行があると、変数ファイルが環境変数より優先されるためです。次のように括弧の中で実行すると、キーは画面にもシェルの履歴にも残らず、そのビルドだけに渡ります

  ```bash
  ( read -rs PKR_VAR_product_key && export PKR_VAR_product_key && sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-server-2025.pkrvars.hcl )
  ```

- 評価版の変数ファイルは、2 つのキーを空に固定しています。環境変数が残っていても、評価版のビルドには渡りません（評価版のメディアに合わないキーを渡すと、セットアップが失敗します）
- Packer はキーをログに出しません。キーを間違えると、ビルドの途中でセットアップが失敗します
- 自動のライセンス認証は、ビルドと複製の応答ファイルの `SkipAutoActivation` で止めています。複製した VM は未認証で起動します。MAK の認証はインターネット経由（`slmgr /ato`）か電話（`slmgr /dti` でインストール ID を出し、受け取った確認 ID を `slmgr /atp <確認 ID>` で入れる）で、どちらも MAK の認証回数を使います。外に出られない検証環境には、VAMT のプロキシ認証もあります
- Sysprep の generalize のあとも入れたキーが残るかは、参照した Sysprep の文書には書かれていません。最初の複製で `slmgr /dli` を実行し、キーの種類（MAK なら `VOLUME_MAK`）を確かめてください
- コマンドラインの監査や PowerShell のログを有効にした VM では、キーをコマンドライン（`slmgr /ipk`）で入れないでください。ログにキーが残ります。入れ直すときは、設定の「ライセンス認証」の画面を使います

参照した公式ドキュメント:

- Microsoft: [UserData ProductKey](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-setup-userdata-productkey)、[Shell-Setup ProductKey](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-productkey)、[SkipAutoActivation](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-security-spp-ux-skipautoactivation)、[KMS クライアント セットアップ キー](https://learn.microsoft.com/ja-jp/windows-server/get-started/kms-client-activation-keys)、[slmgr.vbs のオプション](https://learn.microsoft.com/ja-jp/windows-server/get-started/activation-slmgr-vbs-options)、[VAMT による MAK の認証](https://learn.microsoft.com/en-us/windows/deployment/volume-activation/activate-windows-clients-vamt)、[Sysprep (Generalize)](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/sysprep--generalize--a-windows-installation)
- Packer: [Proxmox ISO ビルダー](https://developer.hashicorp.com/packer/integrations/hashicorp/proxmox/latest/components/builder/iso)（`boot_iso`）、[変数と変数ファイル](https://developer.hashicorp.com/packer/docs/templates/hcl_templates/variables)。アップロードした ISO を消さないことは、プラグイン 1.2.4 のソース（`builder/proxmox/common/step_upload_iso.go`）で、同じ名前のファイルを上書きすることは Proxmox VE のソース（`PVE/API2/Storage/Status.pm` の `upload`）で確かめました

## 4. ビルド

### 始める前に確かめること

原因によっては、Packer はビルド中の VM の WinRM を `winrm_timeout`（既定 3 時間）まで待ち続けます。次の点は、ビルドの前に確かめられます。

メディアとキー:

- イメージ番号、EditionID、インストールの種類、言語が、変数ファイルと合っていること（「3. 変数ファイル」の `wiminfo`）
- キーのエディションが、イメージと同じであること。Datacenter と Standard、Enterprise と Pro は別のキーです。合わないキーを応答ファイルに書くと、セットアップが失敗します

Packer の端末:

- プロキシの環境変数（`HTTPS_PROXY`、`https_proxy` など）がないこと。あれば、`NO_PROXY` と `no_proxy` に Proxmox のアドレスと `build_ip` を足すか、ビルドするシェルで `unset` します。設定したままだと、Packer は Proxmox の API、ISO のアップロード、ビルド中の VM への WinRM をプロキシに送ります。`host/build.sh` は、設定されていると注意を出します
- `build_ip` と同じサブネットにいること。ビルド中の VM には既定ゲートウェイがなく、WinRM のファイアウォールも既定（`build_winrm_remote_address = "LocalSubnet"`）では同じサブネットからだけ受け付けます。別のサブネットからつなぐときは、`build_gateway` と `build_winrm_remote_address` を指定します
- `build_ip` をほかの機器が使っていないこと。`ping -c 2 <build_ip>` のあとに `ip neigh show <build_ip>` を実行し、MAC アドレス（`lladdr`）が出なければ空いています（ping に応えない機器もあるため、ARP の結果で見ます）。DHCP の範囲の外であることも確かめます
- `windows_iso_path` がシンボリックリンクなら、リンク先のファイル名が英数字と `_.-` だけであること。Proxmox はそれ以外の文字を `_` に変えて保存しますが、プラグインはリンク先の元の名前で ISO を探すため、VM を作るところで失敗します

Proxmox:

- `windows_iso_path` を使うときは、ノードの `/var/tmp` と ISO 置き場の両方に、ISO 1 つ分の空きがあること（`df -h /var/tmp /var/lib/vz`）。Proxmox は受け取った ISO をいったん `/var/tmp` に書き、ISO 置き場へコピーしてから消すため、コピーの間は両方にあります。`local` は多くの場合ルートと同じ領域なので、2 つ分要ります。2 つ同時にビルドするときは、さらに 2 倍です
- `iso_storage_pool` が、内容に「ISO イメージ」を許したファイルのストレージ（Directory、NFS、CIFS など）であること。`local-lvm` には置けません。手順 1 の ACL（`/storage/local`）も、このストレージに合わせます
- 同じ名前の ISO をつないで動いている VM がないこと。Proxmox は同じ名前のファイルを、その場で上書きします
- アップロードのあと、Proxmox がコピーを終えるまで `task_timeout`（既定 10 分）待ちます。ISO 置き場が遅いストレージなら延ばします
- `host/fetch-virtio-win.sh` を使うときは、ノードからインターネットに出られること（プロキシが要るなら、データセンターの設定の `http_proxy`）

この節の Packer と Proxmox の動きは、次のソースで確かめました: プラグイン 1.2.4（`builder/proxmox/common/client.go`、`step_upload_iso.go`）、その依存の proxmox-api-go（`Upload`）と masterzen/winrm（`http.go`）、Packer プラグイン SDK 0.6.10（`tmp/tmp.go`、`multistep/commonsteps/step_create_cdrom.go`、`step_download.go`）、Proxmox VE（pve-http-server の `PVE/APIServer/AnyEvent.pm`、pve-storage の `PVE/API2/Storage/Status.pm` と `PVE/Storage.pm`）。

### 実行

リポジトリの直下で実行します。

```bash
packer init .
read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # トークンの秘密。画面にもシェルの履歴にも残りません
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-11-enterprise-eval.pkrvars.hcl -var build_ip=192.168.56.51
```

たとえば Windows Server 2022 の評価版をビルドするときは、2 つ目の変数ファイルを差し替えます。

```bash
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2022-eval.pkrvars.hcl
```

- `host/build.sh` は、引数をそのまま `packer build` に渡します（最後にこのフォルダーを足します）。Packer の一時ファイルを、そのビルドだけの、自分しか読めないフォルダーに作らせ、Packer が終わったら消します。一時ファイルには、応答ファイル（ビルド用のパスワードとキーが平文で入ります）を置く `packer_to_cdrom*` と、設定 CD の `packer<数字>.iso` があります。`packer build ... .` を直接実行してもビルドできますが、一時ファイルは `/tmp` に作られ、設定 CD は通常の umask（022）では端末のほかのユーザーも読める権限（644）になります（xorriso で確かめました。`host/build.sh` の中では 600）
- Proxmox の API の証明書が端末に信頼されていない場合は、クラスターの CA（ノードの `/etc/pve/pve-root-ca.pem`）を端末に写し、`export SSL_CERT_FILE=<そのファイル>` を指定します。`proxmox_skip_tls_verify = true` は最後の手段です
- 2 つを同時にビルドするときは、`build_ip` を別々にします
- 評価版でないメディアでは、2 つ目の `-var-file` を、`private/` に写したメディアのファイルにします。Windows 10 は、使う ISO に合わせて 22H2、LTSC 2021、LTSC 2019 のいずれかのファイルを渡します
- 失敗すると、Packer は VM と設定 CD を消します。調べるために残したいときは、`-on-error=abort` を付けて実行します（`sh host/build.sh -on-error=abort -var-file=...`）
- キーを渡したビルドを `-on-error=abort` で止めると、Proxmox の ISO 置き場に設定 CD（`packer<数字>.iso`）が残ります。中の応答ファイルにキーとビルド用のパスワードが平文で入っているので、調べ終わったら VM と一緒に消します。`packer build` を直接実行したときは、端末の `/tmp` に残った `packer_to_cdrom*` と `packer<数字>.iso` も消します。`host/build.sh` を強制終了（`kill -9`）したときは、`/tmp/pwt-packer.*` が残ります

### ビルドの中で起きること

1. Packer が VM（UEFI、TPM 2.0、Secure Boot、VirtIO SCSI、VirtIO の NIC 1 枚）を作り、Windows の ISO、virtio-win の ISO、ビルドごとの設定 CD をつないで起動します。設定 CD には、応答ファイル、ゲスト用のスクリプト、cloudbase-init の MSI が入ります
2. Windows Setup が、virtio-win の SCSI とネットワークのドライバーを読み込んでインストールします。組み込み Administrator のパスワードは、Packer がビルドごとに作る乱数です
3. 初回起動の最後に `Initialize-PackerBuild.ps1` が SYSTEM で動き、ドライバーとゲストエージェントを入れ（MSI のハッシュを確認）、NIC に `build_ip` を付け、WinRM の HTTPS リスナーを開きます
4. Packer が HTTPS と NTLM で接続し、cloudbase-init を入れ、再起動し、エディションやサービスを確かめます
5. 最後に `Complete-WindowsTemplate.ps1` が後片付けをして、Sysprep（`/generalize /oobe /quit`）を SYSTEM のスケジュールタスクで始めます。タスクの `Invoke-TemplateSysprep.ps1` は、Sysprep が成功してイメージが OOBE 待ちになったことを確かめてから、VM をシャットダウンします
6. Packer の端末では `host/wait-vm-stopped.sh` が、VM が止まるのを Proxmox の API で待ちます（既定で 60 分、`sysprep_timeout_minutes`）。止まったら Packer が VM をテンプレートに変え、ISO と設定 CD を外し、Cloud-Init のドライブを付けます

Sysprep を WinRM の接続から切り離すのは、`/generalize` が実行中にネットワークアダプターを取り外すためです（入れ子の Proxmox で確かめました）。WinRM で Sysprep の終わりを待つと、接続が切れてビルドが失敗します。VM が止まるのは Sysprep が成功したときだけなので、失敗するとビルドは時間切れで止まり、VM はテンプレートになりません。

ビルド中だけ HTTPS を使うのは、Packer の WinRM クライアントが NTLM の認証はできても、メッセージを暗号化できないためです。HTTP では、WinRM に暗号化なしの通信を許す必要があります。HTTPS の証明書はゲストの中で作る自己署名のもの（7 日で期限切れ）で、Packer は検証できません（`winrm_insecure`）。ビルド専用のリスナー、証明書（秘密鍵ごと）、ファイアウォール規則は、Packer の接続が終わったあと、Sysprep の直前に Sysprep のタスクが消します。Sysprep のあとでは証明書の秘密鍵を開けず（「キー セットがありません」）、鍵を消せなくなるためです。

## 5. 複製と初回起動

ノードの上で、テンプレートを複製して Cloud-Init の値を入れます。例は VMID 190（テンプレートの VMID 9000）です。テンプレートの VMID は Packer の出力か Web UI で確かめます（`vm_id` で固定することもできます）。

```sh
qm clone 9000 190 --name srv01 --full
qm set 190 --ipconfig0 ip=192.168.56.90/24 --nameserver 192.168.56.1
read -rs PW && qm set 190 --cipassword "$PW"; unset PW
qm start 190
```

- ゲートウェイは、要るときだけ付けます（例: `ip=192.168.56.90/24,gw=192.168.56.1`）。「確認状況」の構成では付けていません
- `nameserver` を省くと、Proxmox のノードの DNS 設定が使われます
- パスワードは Web UI の「Cloud-Init」でも入れられます。複数台に同じパスワードを入れると、最初の接続をまとめて行えます
- Terraform の Proxmox プロバイダー（bpg/proxmox など）で複製するときも、同じ Cloud-Init の値を入れます（bpg/proxmox では `initialization` の `ip_config`、`dns`、`user_account` の `password`）。ユーザー名は指定しません。cloudbase-init は組み込み Administrator のパスワードだけを変え、ユーザーを作るプラグインは無効にしてあります。パスワードは Terraform の state に平文で残ります。Terraform では、まだ試していません

初回起動では、Windows のセットアップ（OOBE は飛ばします）のあとに `Initialize-Clone.ps1` が動き、ビルド専用の WinRM の設定が残っていれば消してから、HTTP 5985 のリスナーを開き、最後に cloudbase-init を起動します。Windows 11 では、OOBE が使う一時的なローカル管理者 `defaultuser0`（パスワード不要）も消します。OOBE でユーザーを作らないため、Windows が自分では消さず、有効なまま Administrators に残るからです。cloudbase-init は Administrator のパスワードを `cipassword` に変えてから、`ipconfig0` のアドレスを付けます。そのため、Proxmox の VM の概要に `ipconfig0` のアドレスが表示されたら、最初の接続ができます。

## 6. 最初の接続のあとにすること

最初の接続のアカウントは `Administrator`、パスワードは `cipassword` です。接続は HTTP 5985 で、認証は Negotiate（NTLM）、メッセージの暗号化が必須です（Basic、CredSSP、暗号化なしの通信は無効）。ファイアウォールは `bootstrap_winrm_remote_address`（既定は同じサブネット）からだけ許可します。

この経路は最初の構成のためのものです。構成管理ツールで、次のことをします。

1. より安全な管理経路（例: HTTPS とクライアント証明書の認証）を作り、そちらに切り替える
2. cloudbase-init（サービス名 `cloudbase-init`）を止めて無効にする。cloudbase-init は、Proxmox の Cloud-Init の値（VM 名を含む）が変わると、次の起動で処理をやり直し、Administrator のパスワードを `cipassword` に戻すためです
3. Administrator のパスワードを変える
4. HTTP 5985 のリスナーと、ファイアウォール規則 `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In` を消す

パスワードを変えたあとは、`cipassword` を使いません。ただし、Proxmox の VM の設定と Cloud-Init のドライブ（VM の中のユーザーも読めます）に平文で残るので、都合のよいとき（たとえば構成の検証のあと）に外します。Cloud-Init のドライブは `qm config 190` で `cloudinit` と表示される `ide0` です。VM が動いている間の変更は保留になり、ゲストの中からの再起動では反映されないため、VM を止めてから外します。

```sh
qm shutdown 190
qm set 190 --delete cipassword,ide0
qm start 190
```

## うまくいかないとき

| 症状 | 見るところ |
|---|---|
| Packer が WinRM を待ち続ける | Proxmox のコンソール。セットアップの画面で止まっていないか。`C:\Windows\Setup\Scripts\Initialize-PackerBuild.log`。端末のプロキシの環境変数と、端末が `build_ip` と同じサブネットにいるか（「始める前に確かめること」） |
| ISO のアップロードが失敗する | ノードの `/var/tmp` と ISO 置き場の空き、`iso_storage_pool` の種類と内容、トークンの ACL（「始める前に確かめること」） |
| アップロードのあと、VM を作るところで ISO が見つからない | `windows_iso_path` のリンク先のファイル名。英数字と `_.-` 以外の文字があると、Proxmox が `_` に変えて保存しています |
| 「Press any key to boot from CD or DVD」を過ぎて UEFI の画面になる | `boot_wait` を変えます。キーは 15 秒ほど送り続けます |
| 「Waiting up to ... minutes for VM ... to shut down after Sysprep」のあと時間切れになる | Sysprep が失敗しています。`-on-error=abort` で残した VM の `C:\Windows\Setup\Scripts\Invoke-TemplateSysprep.log`（`setuperr.log` の末尾も写します）と `C:\Windows\System32\Sysprep\Panther\` |
| 「The Proxmox API refused the token」 | 待機の処理は、トークンの秘密を環境変数 `PROXMOX_TOKEN` から読みます。`-var` で渡したときも、同じ値を `PROXMOX_TOKEN` に入れます |
| 複製した VM に固定アドレスが付かない（169.254.x.x のまま） | 初回起動の処理が失敗すると、cloudbase-init を起動しません。レジストリ `HKLM\SOFTWARE\ProxmoxWindowsTemplates\Clone` の `Status`、`C:\Windows\Setup\Scripts\Initialize-Clone.log`、`C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\cloudbase-init.log` |
| Windows 11 のクローンの `Status` が「ネットワーク接続の種類の 1 つが Public に設定されているため、WinRM ファイアウォール例外は機能しません」で失敗する | クライアント版の Windows は、ネットワークが Public の間、WinRM のサービス設定（`winrm/config/service`）への書き込みを、今と同じ値でも拒否します。cloudbase-init が固定アドレスを付けるまで、クローンのネットワークは「識別されていないネットワーク」で Public です。`Initialize-Clone.ps1` は値が違うときだけ書き込みます。スクリプトを変えたときは、無条件の書き込みを足していないか確かめます |

VM にネットワークがなくても、ゲストエージェント経由でログを読めます（日本語の部分は文字化けします）。

```sh
qm guest exec 190 -- powershell.exe -NoProfile -Command "Get-Content C:\Windows\Setup\Scripts\Initialize-Clone.log"
```

評価版の Windows 11 Enterprise 26300.9457 は評価期間を過ぎたビルドで、起動のたびに 1 時間で電源が切れます。ビルドは再起動から 1 時間以内に終わる必要があります。

## 確認状況

### 確かめた環境

Hyper-V の中の入れ子の Proxmox（「検証用の入れ子の Proxmox」）で、評価版のメディアを使って確かめました。

| もの | 版 |
|---|---|
| Proxmox VE | 9.3.1 |
| Packer | 1.15.4（Proxmox プラグイン 1.2.4） |
| Packer の端末 | Ubuntu 24.04（WSL 2） |
| Windows Server 2025 | Datacenter の評価版 26100.32230（日本語） |
| Windows 11 Enterprise | 評価版 26300.9457（日本語） |
| virtio-win | 0.1.302 |
| cloudbase-init | 1.1.9 |

### 確かめたこと

| 手順 | 結果 |
|---|---|
| メディアの取得 | `host/fetch-cloudbase-init.sh` で GitHub から取得した MSI でビルドしました。再実行、ハッシュの違うファイルがあるとき、照合の失敗、Ctrl+C も確かめました |
| ビルド | `host/build.sh` で 2 つをビルド。VM の作成からテンプレートになるまで、Windows Server 2025 が約 11〜12 分、Windows 11 が約 13〜14 分（2 つを同時に動かしても、ほぼ同じ）。Sysprep の開始から VM が止まるまで 1 分前後。`host/build.sh` の一時フォルダーはビルドのあとに残りません。失敗と Ctrl+C のときも消えることは、Packer の代わりの小さなスクリプトで確かめました |
| 複製と初回起動 | 手順 5 のコマンドで 2 つのテンプレートを複製。起動から約 1 分半で固定アドレスが付き、ゲストエージェントを通して Proxmox にも表示されました。ビルド用の証明書、リスナー、ファイアウォール規則、応答ファイル、Sysprep のタスク、Packer の一時ファイルが残っていないこと、有効なアカウントが Administrator だけであること（Windows 11 では `defaultuser0` を消したこと）を確かめました。最初の接続（HTTP 5985、NTLM、暗号化あり）で Administrator としてサインインでき、暗号化なしの接続と違うパスワードは拒否されます。最初の接続の前に再起動しても、アドレスとパスワードは変わりません |
| 構成管理ツールからの構成 | 以前の版のテンプレートのクローン 3 台に、最初の接続から Ansible で Active Directory を構築（HTTPS への切り替え、cloudbase-init の無効化、ドメイン参加）。そのあと `cipassword` と Cloud-Init のドライブを外して再起動し、構成の再実行で変更なし（`changed=0`）、検証も成功。今の版では、まだ通していません |

### まだ確かめていないこと

- Windows Server 2022・2019 と Windows 10 Enterprise（22H2、LTSC 2021・2019）のビルド、Sysprep、テンプレートの複製と初回起動
- 製品版のメディア。Windows Server 2025 と Windows 11 Enterprise のサンプル、Packer の端末から ISO を送る `windows_iso_path`、`setup_product_key` と `product_key` の分け方は、`packer validate` と応答ファイルの生成までです
- 製品版のメディア。そのためのサンプル（`*.pkrvars.hcl.sample`）、Packer の端末から ISO を送る `windows_iso_path`、`setup_product_key` と `product_key` の分け方は、`packer validate` と応答ファイルの生成までです
- Terraform による複製

## テスト

Proxmox がなくても実行できる静的な検査です。

```bash
python3 -m unittest tests/test_template.py
packer fmt -check .
```

ゲストのスクリプトは、Windows PowerShell 5.1 の構文解析にかけます（Windows か WSL で実行します）。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Test-PowerShellSyntax.ps1
```

`packer validate` は、Proxmox につながずに実行できます。`PROXMOX_TOKEN` に形式の合う値（例: `00000000-0000-0000-0000-000000000000`）を入れ、ビルドと同じように変数ファイルを 2 つ渡します。`cloudbase_init_msi` のファイルは Packer の端末に必要です（設定 CD に入れるファイルとして確かめられます）。Windows の ISO はなくても通ります。

## 検証用の入れ子の Proxmox

Proxmox のない PC では、Hyper-V の中に Proxmox VE を入れ子で動かして試せます。「確認状況」の結果は、メモリ 32 GB（固定）、プロセッサ 12 個、ディスク 400 GB で、入れ子の仮想化と MAC アドレスのスプーフィングを有効にした Hyper-V の VM で得たものです。

## ライセンス

このリポジトリは [MIT ライセンス](LICENSE) のもとで提供します。
