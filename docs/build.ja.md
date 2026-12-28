# ビルドの詳細

**日本語**（この文書には英語版がありません。英語の手順は [README.md](../README.md) にあります）

[README](../README.ja.md) の手順 1〜4（API トークン、変数ファイル、メディア、ビルド）の補足です。ふだんのビルドは README の手順だけで足ります。

## テンプレートの中身

| 項目 | 内容 |
|---|---|
| QEMU ゲストエージェント | virtio-win 0.1.302 の `qemu-ga-x86_64.msi`。Proxmox の VM の概要に IP アドレスが出ます |
| VirtIO ドライバー | 同じ ISO の `virtio-win-gt-x64.msi`（SCSI、ネットワーク、シリアル、バルーンなど） |
| cloudbase-init 1.1.9 | LocalSystem で動くサービス（専用のローカルアカウントは作りません）。設定ドライブだけを読み、パスワード、IP アドレス、ボリュームの拡張の順に処理します。テンプレートでは手動起動・停止のままです |
| 初回起動の処理 | `SetupComplete.cmd` から `Initialize-Clone.ps1` が動き、WinRM の HTTP リスナーを用意してから cloudbase-init を起動します |
| 組み込み Administrator | 有効。パスワードはビルドごとの乱数で、誰も知りません。複製した VM では cloudbase-init が `cipassword` に変えます |
| スマート アプリ コントロール（Windows 11） | 既定では Windows のセットアップのまま（新しいインストールでは評価モード）。`disable_smart_app_control = true` でビルドすると Off にします（[スマート アプリ コントロール](#スマート-アプリ-コントロール)） |
| WinRM | 複製した VM の初回起動で、HTTP 5985、Negotiate（NTLM）、Basic・CredSSP・暗号化なしの通信は無効。ファイアウォールは `bootstrap_winrm_remote_address`（既定は同じサブネット）からだけ許可します |

テンプレートには、パスワード、プロダクトキー、秘密鍵を平文では残しません。プロダクトキーは Windows のライセンス情報として入ります。キーとビルド用のパスワードが平文で入る応答ファイルの写しは、ビルドの最後に消し、消せなければビルドを止めます。

## API トークンの権限

README の手順 1 のロールについての補足です。

- `/storage/local` の `local` は、`iso_storage_pool` に指定するストレージです。Packer はビルドの最後に、アップロードした設定 CD をそのストレージから消します。ボリュームの削除には `Datastore.Allocate` が必要なため、このストレージにだけ付けます。消せないと、テンプレートができていてもビルドは失敗になります
- Proxmox VE では、より具体的なパス（`/storage/local`）の ACL が `/` から受け継ぐ権限を置き換えます。そのため `WindowsTemplatePackerIso` には、このストレージで要る権限（アップロードの `Datastore.AllocateTemplate`、ISO を VM につなぐための `Datastore.Audit`）も入れます
- VM のディスクも同じストレージに置く（`vm_storage_pool` と `iso_storage_pool` が同じ）ときは、`WindowsTemplatePackerIso` の `--privs` に `Datastore.AllocateSpace` も足します。システムディスク、EFI ディスク、TPM の領域を作るのに要るためです（Cloud-Init のドライブは、この権限を調べずに作られます。qemu-server の `PVE/API2/Qemu.pm` で確かめました）。そのストレージには、内容として ISO イメージとディスクイメージの両方を許しておきます
- `VM.Console` は、インストーラーの「Press any key」にキーを送るために使います
- Proxmox VE 9 では `VM.Monitor` がなくなりました。Packer はビルド中の VM のアドレスをゲストエージェントに聞かず `build_ip` に接続するため、`VM.GuestAgent.*` の権限も要りません
- トークンは `--privsep 0` で、ユーザー `packer@pve` と同じ権限になります
- このトークンには `VM.Clone` も `VM.GuestAgent.Audit` もありません。Terraform などで複製するときは、別のトークンを使います（「[Terraform で複製する](clones.ja.md#terraform-で複製する)」）

`host/fetch-virtio-win.sh` のための `WindowsTemplateMedia` について:

- Proxmox の URL からのダウンロード（API の download-url）には、ISO 置き場の `Datastore.AllocateTemplate`（`WindowsTemplatePackerIso` にあります）と、ノードの `Sys.AccessNetwork` が要ります。`Sys.AccessNetwork` は、ノードから任意の URL へ接続させる権限です。代わりに `/` の `Sys.Audit` と `Sys.Modify` でも許されますが、`Sys.Modify` はノードの設定を変えられる権限なので、使いません
- `pve01` はノード名（`proxmox_node`）です。ノードのパスに付けた ACL は `/` から受け継ぐ権限を置き換えるため、`WindowsTemplatePacker` も同じパスに付けます
- `Sys.AccessNetwork` で使えるようになるのは、URL からストレージへのダウンロード、URL の情報（サイズ、名前、種類）の問い合わせ、OCI レジストリのタグの問い合わせとイメージの取得です（pve-storage の `PVE/API2/Storage/Status.pm`、pve-manager の `PVE/API2/Nodes.pm`）。トークンを持つ人が、ノードを経由して、ノードから届く任意の宛先（Packer の端末からは届かない管理用のネットワークなど）に HTTP の要求を出せるようになります
- Proxmox はこの権限を、`Sys.Modify` や `Sys.PowerMgmt` と同じ、もっとも強い組に分類しています。組み込みのロールで持っているのは `Administrator` だけで、`PVEAdmin` にもありません（pve-access-control の `PVE/AccessControl.pm`。Proxmox VE 9.3.1 で確かめました）
- virtio-win の取得は版ごとに 1 回です。本番では、取得する間だけ付けて終わったら外す（README の手順 1 の `pveum acl delete`）か、付けずに下の「[メディアの詳細](#メディアの詳細)」の `pvesh` を root で実行することをすすめます

## メディアの詳細

virtio-win の配布元はチェックサムを公開していないため、HTTPS で取得した ISO のハッシュを記録しています。取得のスクリプトが照合に使う値（`variables.pkr.hcl` の `virtio_iso_sha256` と `cloudbase_init_msi_sha256`）も、README の表と同じです。ISO の中の 2 つの MSI はゲストの中でもハッシュを確かめてから入れます（`variables.pkr.hcl` の `*_sha256`）。

取得のスクリプトの動き:

- `fetch-cloudbase-init.sh` は、GitHub のリリースから、`cloudbase_init_msi` のパスに保存します。リポジトリの中に置くなら `media/` を使います（git の管理対象外です）。たとえば `cloudbase_init_msi = "media/CloudbaseInitSetup_1_1_9_x64.msi"` と書くと、リポジトリの直下で実行したときの `media/` を指します。照合するハッシュは、リリースのページに載っている値です。同じハッシュのファイルがすでにあれば何もせず、違うファイルがあればそのままにして失敗します
- `fetch-virtio-win.sh` は、Proxmox に URL からのダウンロードを頼み、`virtio_iso_file` の名前で保存させます。照合は Proxmox がします。同じハッシュのファイルがすでにあれば、Proxmox はダウンロードしません。同じ名前で中身の違うファイルがあれば、上書きせずに失敗します
- `fetch-virtio-win.sh` は Proxmox の API に curl でつなぎます。端末が API の証明書を信頼していないときは、README の手順 4 のとおり、先に `export SSL_CERT_FILE=<クラスターの CA>` を設定します（設定しないと、要求を送る前に証明書の検証で止まります）
- `fetch-virtio-win.sh` には、README の手順 1 の追加の権限と、ノードからインターネットへの接続が要ります。データセンターの設定に `http_proxy` があれば、Proxmox はそれを使います。ISO は約 840 MiB です。待つのをやめても（Ctrl+C）、Proxmox のダウンロードは続きます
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

`host/make-noprompt-iso.sh` は、UEFI で「Press any key to boot from CD or DVD」を出さない Windows の ISO の写しを作ります。その写しを使うときは、メディアの変数ファイルに `windows_iso_noprompt = true` を書きます。Packer は起動のときにキーを送らず、`boot_wait` も使いません。手順は README の「[Windows の ISO に合わせる](../README.ja.md#windows-の-iso-に合わせる)」にあります。

- 確かめたのは、Windows Server 2025 の評価版の ISO だけです。キーを送らないビルドは 3 回通り、3 回目は README の手順（`windows_iso_path` と `windows_iso_noprompt = true`）のとおりです（「[キー入力のいらない起動 ISO の試験](noprompt-iso-test.ja.md)」）。ボリュームライセンスや VS サブスクリプションの ISO、Windows 11 の ISO では試していません
- 写しは ISO 9660（Joliet、Rock Ridge）で、元の ISO の UDF はありません。ファイルはすべて写し、変えるのは CD の起動エントリだけです。4 GiB 以上の `sources/install.wim` は、中身を変えずに `install.swm`、`install2.swm` などに分けます
- 中身の展開には、新しい ISO と同じフォルダーの作業用のフォルダーを使い、終わると消します。元の ISO の 2 倍ほどの空きが要ります
- `efisys_noprompt.bin` のない ISO では、何も書かずに止まります（終了コード 65）
- 元の ISO で `windows_iso_noprompt = true` にすると、セットアップが始まりません。Packer は `winrm_timeout` まで WinRM を待ちます。反対に、写しにキーを送っても（既定の `false`）、評価版ではセットアップが進みました

Windows Server 2022 と 2019 の評価版は、Microsoft Evaluation Center から日本語の 64 ビット ISO を取得できます。評価版の変数ファイルをそのまま使うときは、対応する ISO を Proxmox の `local` に `windows-server-2022-eval.iso` または `windows-server-2019-eval.iso` という名前で置きます。元のファイル名や別のストレージを使うときは、変数ファイルを `private/` に写して `windows_iso_file` を合わせます。[Windows Server 2022 評価版](https://www.microsoft.com/ja-jp/evalcenter/download-windows-server-2022)・[Windows Server 2019 評価版](https://www.microsoft.com/ja-jp/evalcenter/download-windows-server-2019)

Windows 10 Enterprise のサンプルには、README の手順 2 の表で選んだエディションとリリースの日本語 x64 ISO を用意します。契約で利用できるメディアは Microsoft 365 管理センターで確認できます。[ボリュームライセンス製品のダウンロード](https://learn.microsoft.com/ja-jp/microsoft-365/commerce/download-vl-products)

## 変数ファイルの詳細

Windows 10 の ISO を選ぶときは、エディションとリリースを README の手順 2 の表に合わせます。22H2 の `Edition ID` は `Enterprise`、LTSC 2021 と LTSC 2019 はどちらも `EnterpriseS` です。LTSC の 2 つは、ビルド番号も確かめます。Windows 10 Enterprise 22H2 の通常のサポートは終了しています。ESU に登録したデバイスは、対象のセキュリティ更新を引き続き受け取れます。[Windows 10 のリリース情報](https://learn.microsoft.com/ja-jp/windows/release-health/release-information)・[Windows 10 の拡張セキュリティ更新プログラム（ESU）](https://learn.microsoft.com/ja-jp/windows/whats-new/extended-security-updates)

評価版でないメディアは、`.sample` を `private/` に写して使います。ISO を `windows_iso_path` の場所に置き、ファイルの最後の `product_key` の行の先頭の `#` を外してキーを書けば、そのままビルドできます。その前に、イメージ番号と言語がメディアと合っているかを確かめます（下の表のあと）。

```bash
cp windows-server-2025.pkrvars.hcl.sample private/windows-server-2025.pkrvars.hcl
chmod 600 private/windows-server-2025.pkrvars.hcl
# ISO を /srv/packer/media/windows-server-2025.iso に置き、最後の product_key の行の # を外してキーを書く
```

メディアのファイルの値は次のとおりです。

| 変数 | 内容 |
|---|---|
| `windows_iso_path`、`windows_iso_file` | ISO の場所（「[メディアの詳細](#メディアの詳細)」） |
| `windows_image_index` | `sources\install.wim` の中のイメージ番号 |
| `windows_edition_id` | そのイメージの EditionID（例: `ServerDatacenter`、`Enterprise`）。入れたあとに一致しなければビルドを止めます |
| `windows_installation_type` | インストールの種類（`Server`、`Server Core`、`Client`）。インストール後の Windows と照合します |
| `windows_build_number` | 更新番号を除いた OS のビルド番号（Windows Server 2022 は `20348`、Windows Server 2019 は `17763`、Windows 10 は README の手順 2 の表）。値を指定した場合はインストール後に照合します |
| `virtio_driver_os` | virtio-win ISO にあるドライバーのフォルダー名。Server 2025・2022・2019 は `2k25`・`2k22`・`2k19`、Windows 11・10 は `w11`・`w10` |
| `template_name` | テンプレートの名前 |
| `setup_product_key`、`product_key` | プロダクトキー（下の「[プロダクトキー](#プロダクトキー)」） |
| `ui_language` | 表示言語。既定は `ja-JP` で、メディアに入っている言語にします。英語のメディアなら `en-US`（サンプルにコメントで書いてあります） |

イメージ番号、EditionID、インストールの種類、言語は、ISO の中の `sources/install.wim` で確かめます。Packer の端末（Linux）では、ISO をマウントして `wiminfo` で見ます（`sudo apt install wimtools`）。`install.wim` を取り出す必要はありません。

```bash
sudo mount -o loop,ro /srv/packer/media/windows-11-enterprise.iso /mnt
wiminfo /mnt/sources/install.wim   # イメージごとに Index、Edition ID、Installation Type、Languages が出ます
sudo umount /mnt
```

Windows では、ISO をマウントして `Get-WindowsImage -ImagePath E:\sources\install.wim -Index 4` で確かめられます。

- `Index` を `windows_image_index` に、`Edition ID` を `windows_edition_id` に、`Installation Type` を `windows_installation_type` に書きます。EditionID が違うと、インストールが終わって Packer が接続したところでビルドが止まります
- Windows Server 2025 Datacenter の製品版では、[デスクトップ エクスペリエンスと Server Core](https://learn.microsoft.com/windows-server/get-started/install-options-server-core-desktop-experience) のどちらも `Edition ID` が `ServerDatacenter` です。`Installation Type` が `Server` なら `windows-server-2025.pkrvars.hcl.sample`、`Server Core` なら `windows-server-2025-core.pkrvars.hcl.sample` を使います。後者は GUI のない構成です。どちらも `windows_image_index` でイメージを選び、Sysprep の前に `scripts/Assert-WindowsBuild.ps1` がインストールの種類を照合します
- 同じエディションでも、イメージの並び順はメディアによって違います。サンプルのイメージ番号は目安です
- `Languages` が `ja-JP` でなければ、`ui_language` をその言語にします。メディアにない言語を指定したときの動きは Microsoft の文書に書かれていないため、合わせておきます

ビルド時の Proxmox のゲスト OS 種別は、Windows Server 2019 と Windows 10 が `win10`、Windows Server 2025・2022 と Windows 11 が `win11` です。どちらも、cloudbase-init が読む `configdrive2` 形式になります。[Proxmox VE のゲスト OS 種別](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer.pm)・[Cloud-Init の形式](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer/Cloudinit.pm)

Windows Server の版とエディションごとの設定は、VMware が公開している vSphere 用 Packer の定義を参考にしています。各 ISO のイメージ番号と VirtIO のフォルダー名を変数ファイルで指定し、共通の Proxmox ビルドに渡します。[vSphere 用 Packer の Windows Server 定義](https://github.com/vmware/packer-examples-for-vsphere/tree/develop/builds/windows/server)

## プロダクトキー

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

## スマート アプリ コントロール

Windows 11 の新しいインストールでは、スマート アプリ コントロールが評価モードになります。テンプレートも、既定ではそのままです。評価モードの Windows 11 では、署名のない新しいプログラムを起動すると、Microsoft Defender がクラウドに問い合わせ、起動はその答えを待ちます。クローンの DNS サーバーが問い合わせに答えない環境では、名前解決が時間切れになるまで待たされます。QEMU ゲストエージェントの最初の `qm guest exec` も、そのあいだ答えません（「[確認状況](test-status.ja.md#ゲストエージェントが一時的に答えない理由)」）。

`disable_smart_app_control = true` でビルドすると、Sysprep の前にスマート アプリ コントロールを Off にします（`HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy` の `VerifiedAndReputablePolicyState` を 0 にします）。Windows はこの値を起動のときに読むため、クローンは最初の起動から Off です。

```bash
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-11-enterprise-eval.pkrvars.hcl -var disable_smart_app_control=true
```

- 既定は `false` で、何も変えません。リポジトリの変数ファイルには書きません（書くと `tests/test_template.py` が失敗します）。ビルドのときに `-var` で渡すか、`private/` に写したメディアのファイルに `disable_smart_app_control = true` と書きます
- Off にすると、信頼できないアプリや署名のないアプリを止める保護が、テンプレートとそのクローンからなくなります。Microsoft Defender ウイルス対策は、そのまま動きます
- Microsoft のサポートによれば、最近の Windows の更新で、入れ直さずに On に戻せるようになりました。組織が管理するデバイスでは、スマート アプリ コントロールはもともと Off です（[スマート アプリ コントロールの FAQ](https://support.microsoft.com/en-us/topic/what-is-smart-app-control-285ea03d-fa88-4d56-882e-6698afdb7003)）
- この値がない Windows（スマート アプリ コントロールのない Windows）では何も変えず、ビルドのログに `Smart App Control is not part of this image` と出ます
- クローンの状態は、`Get-MpComputerStatus` の `SmartAppControlState` で確かめられます。評価モードなら `Eval`、Off なら `Off` です。ネットワークで届かなくても、ノードから「[ゲストの中を読む](../TROUBLESHOOTING.ja.md#ゲストの中を読む)」の方法で読めます

確かめたことは「[確認状況](test-status.ja.md#スマート-アプリ-コントロールを-off-にしたテンプレート)」にあります。

## クライアント版の OOBE 用アカウント

Windows 10 と Windows 11（`windows_installation_type = "Client"`）のビルドでは、応答ファイルが OOBE で一時的なローカル管理者 `pwtbuild` を作ります。パスワードは組み込み Administrator と同じ、ビルドごとの乱数です。Packer は今までどおり組み込み Administrator で接続し、`pwtbuild` には誰もサインインしません。最後の `Complete-WindowsTemplate.ps1` が、Sysprep の前にこのアカウントと（あれば）プロファイルを消すので、テンプレートとクローンには残りません。Windows Server のビルドでは作りません。

アカウントを作るのは、クライアント版では OOBE のアカウント作成の画面を応答ファイルで隠せず、ユーザーを作らないと OOBE がそこで止まるためです。Microsoft のページは予告なく移動することがあるので、確かめた日と引用を残します（2026-12-26 に確認）。

- [HideLocalAccountScreen](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hidelocalaccountscreen): 「This setting applies only to the Windows Server editions.」
- [Automate OOBE](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/automate-oobe): 「OOBE screens that aren't configured in Unattend will display when a user goes through OOBE.」「Don't use the SkipMachineOOBE setting to automate OOBE. Instead, use the above unattend settings.」。このページは、OOBE で作るアカウントを `UserAccounts` で指定する設定として挙げています
- [LocalAccount の Group](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-useraccounts-localaccounts-localaccount-group): `Administrators` などの英語のグループ名を「recognizes the following English group names and sets the appropriate localized group name, regardless of the default language of the Windows image」。日本語の Windows でも `Administrators` と書きます
- Windows 10 で同じ症状の報告（Microsoft Q&A、[How to skip local user creation on Win10 install](https://learn.microsoft.com/en-us/answers/questions/968571/how-to-skip-local-user-creation-on-win10-install-s)）: HideLocalAccountScreen を設定しても「I tested this but the installation still asks user account」という利用者の報告と、応答ファイルでローカル管理者を作って抜けたという質問者の報告があります。どちらも Microsoft の回答ではありません

`SkipMachineOOBE` と `SkipUserOOBE` は、ビルドの応答ファイルでは使いません。クローン用の `unattend-clone.xml` では、Windows Server が generalize のあとに出す Administrator のパスワードの画面を飛ばすために使っています（cloudbase-init の応答ファイルと同じ）。Windows 11 では、この 2 つを付けてもクローンに OOBE の続きが残るため、`Initialize-Clone.ps1` が最初の起動で片づけます（「[最初の起動で起きること](clones.ja.md#最初の起動で起きること)」）。

## Sysprep の前の再起動待ち

Sysprep は、再起動を待っている Windows では動きません。ビルドは、cloudbase-init を入れたあとの再起動に続けて、次の 2 つのフラグを確かめます。ISO ごとの分岐はなく、どのビルドでも同じように動きます。

- `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending`
- `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired`

`max_pending_restarts` は追加再起動の上限です。既定は 3 回で、0〜10 の整数を指定できます。cloudbase-init を入れたあとの初回再起動はこの回数に含みません。`0` なら初回再起動のあと、追加の再起動をせずに最終確認に進みます。

たとえば Windows 11 Enterprise のビルドだけ上限を 5 回にするには、`private/windows-11-enterprise.pkrvars.hcl` に `max_pending_restarts = 5` と書くか、次のように実行します。

```bash
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl \
  -var-file=private/windows-11-enterprise.pkrvars.hcl -var max_pending_restarts=5
```

`windows.pkr.hcl` は設定した回数分の `windows-restart` を生成し、同じ上限を `Resolve-PendingRestart.ps1` に渡します。各回でフラグを読み、残っている場合だけ再起動します。フラグが消えても残りの確認は実行するため、上限を大きくするとその分の待ち時間が増えます。再起動後は Packer が WinRM で接続し直してから次の確認に進みます。実際の追加再起動の回数は `HKLM\SOFTWARE\ProxmoxWindowsTemplates\Build` の `PendingRestarts` に記録します。

そのあとの `Assert-WindowsBuild.ps1` は、フラグが残っていればビルドを止め、次の形で出します。

```text
A restart is still pending: <フラグ> at <レジストリのキー> [<キーの中の項目>]; OS build <ビルド番号>.<UBR>; restarts for pending flags: <再起動した回数>
```

- フラグは読むだけで、消しません。インストールもやり直しません
- 1 回ごとに Windows が戻るのを `restart_timeout`（30 分）まで待ち、過ぎるとビルドは止まります
- 各回の出力は `No restart pending` または `Restart pending: ...` です。`Restarting (n of N, OS build ...)` の `n` は追加再起動の回数、`N` は設定した上限です
- 送ったスクリプトは、Sysprep の前に `Complete-WindowsTemplate.ps1` が消します。`PendingRestarts` は、クローンの最初の起動で `Build` のキーごと消えます

上限を 3 回に固定していたときの実機試験は「[Sysprep の前の再起動待ちの試験](pending-restart-test.ja.md)」にあります。

## 始める前に確かめること

原因によっては、Packer はビルド中の VM の WinRM を `winrm_timeout`（既定 3 時間）まで待ち続けます。次の点は、ビルドの前に確かめられます。

メディアとキー:

- イメージ番号、EditionID、インストールの種類、言語が、変数ファイルと合っていること（「[変数ファイルの詳細](#変数ファイルの詳細)」の `wiminfo`）
- キーのエディションが、イメージと同じであること。Datacenter と Standard、Enterprise と Pro は別のキーです。合わないキーを応答ファイルに書くと、セットアップが失敗します

Packer の端末:

- プロキシの環境変数（`HTTPS_PROXY`、`https_proxy` など）がないこと。あれば、`NO_PROXY` と `no_proxy` に Proxmox のアドレスと `build_ip` を足すか、ビルドするシェルで `unset` します。設定したままだと、Packer は Proxmox の API、ISO のアップロード、ビルド中の VM への WinRM をプロキシに送ります。`host/build.sh` は、設定されていると注意を出します
- `build_ip` と同じサブネットにいること。ビルド中の VM には既定ゲートウェイがなく、WinRM のファイアウォールも既定（`build_winrm_remote_address = "LocalSubnet"`）では同じサブネットからだけ受け付けます。別のサブネットからつなぐときは、`build_gateway` と `build_winrm_remote_address` を指定します
- `build_ip` をほかの機器が使っていないこと。`ping -c 2 <build_ip>` のあとに `ip neigh show <build_ip>` を実行し、MAC アドレス（`lladdr`）が出なければ空いています（ping に応えない機器もあるため、ARP の結果で見ます）。DHCP の範囲の外であることも確かめます
- `windows_iso_path` がシンボリックリンクなら、リンク先のファイル名が英数字と `_.-` だけであること。Proxmox はそれ以外の文字を `_` に変えて保存しますが、プラグインはリンク先の元の名前で ISO を探すため、VM を作るところで失敗します

Proxmox:

- `windows_iso_path` を使うときは、ノードの `/var/tmp` と ISO 置き場の両方に、ISO 1 つ分の空きがあること（`df -h /var/tmp /var/lib/vz`）。Proxmox は受け取った ISO をいったん `/var/tmp` に書き、ISO 置き場へコピーしてから消すため、コピーの間は両方にあります。`local` は多くの場合ルートと同じ領域なので、2 つ分要ります。2 つ同時にビルドするときは、さらに 2 倍です
- `iso_storage_pool` が、内容に「ISO イメージ」を許したファイルのストレージ（Directory、NFS、CIFS など）であること。`local-lvm` には置けません。README の手順 1 の ACL（`/storage/local`）も、このストレージに合わせます
- 同じ名前の ISO をつないで動いている VM がないこと。Proxmox は同じ名前のファイルを、その場で上書きします
- アップロードのあと、Proxmox がコピーを終えるまで `task_timeout`（既定 10 分）待ちます。ISO 置き場が遅いストレージなら延ばします
- `host/fetch-virtio-win.sh` を使うときは、ノードからインターネットに出られること（プロキシが要るなら、データセンターの設定の `http_proxy`）

この節の Packer と Proxmox の動きは、次のソースで確かめました: プラグイン 1.2.4（`builder/proxmox/common/client.go`、`step_upload_iso.go`）、その依存の proxmox-api-go（`Upload`）と masterzen/winrm（`http.go`）、Packer プラグイン SDK 0.6.10（`tmp/tmp.go`、`multistep/commonsteps/step_create_cdrom.go`、`step_download.go`）、Proxmox VE（pve-http-server の `PVE/APIServer/AnyEvent.pm`、pve-storage の `PVE/API2/Storage/Status.pm` と `PVE/Storage.pm`）。

## 実行の補足

- `host/build.sh` は、引数をそのまま `packer build` に渡します（最後にこのフォルダーを足します）。Packer の一時ファイルを、そのビルドだけの、自分しか読めないフォルダーに作らせ、Packer が終わったら消します。一時ファイルには、応答ファイル（ビルド用のパスワードとキーが平文で入ります）を置く `packer_to_cdrom*` と、設定 CD の `packer<数字>.iso` があります。`packer build ... .` を直接実行してもビルドできますが、一時ファイルは `/tmp` に作られ、設定 CD は通常の umask（022）では端末のほかのユーザーも読める権限（644）になります（xorriso で確かめました。`host/build.sh` の中では 600）
- Proxmox の API の証明書が端末に信頼されていない場合は、クラスターの CA（ノードの `/etc/pve/pve-root-ca.pem`）を端末に写し、`export SSL_CERT_FILE=<そのファイル>` を指定します。`proxmox_skip_tls_verify = true` は最後の手段です
- 2 つを同時にビルドするときは、`build_ip` を別々にします
- 評価版でないメディアでは、2 つ目の `-var-file` を、`private/` に写したメディアのファイルにします。Windows 10 は、使う ISO に合わせて 22H2、LTSC 2021、LTSC 2019 のいずれかのファイルを渡します
- 失敗すると、Packer は VM と設定 CD を消します。調べるために残したいときは、`-on-error=abort` を付けて実行します（`sh host/build.sh -on-error=abort -var-file=...`）
- キーを渡したビルドを `-on-error=abort` で止めると、Proxmox の ISO 置き場に設定 CD（`packer<数字>.iso`）が残ります。中の応答ファイルにキーとビルド用のパスワードが平文で入っているので、調べ終わったら VM と一緒に消します。`packer build` を直接実行したときは、端末の `/tmp` に残った `packer_to_cdrom*` と `packer<数字>.iso` も消します。`host/build.sh` を強制終了（`kill -9`）したときは、`/tmp/pwt-packer.*` が残ります

## ビルドの中で起きること

1. Packer が VM（UEFI、TPM 2.0、Secure Boot、VirtIO SCSI、VirtIO の NIC 1 枚）を作り、Windows の ISO、virtio-win の ISO、ビルドごとの設定 CD をつないで起動します。設定 CD には、応答ファイル、ゲスト用のスクリプト、cloudbase-init の MSI が入ります。起動から `boot_wait`（既定 3 秒）たつと、ISO の「Press any key to boot from CD or DVD」に答える Space を、1 秒おきに 15 回送ります（`windows_iso_noprompt = true` のときは送りません）
2. Windows Setup が、virtio-win の SCSI とネットワークのドライバーを読み込んでインストールします。組み込み Administrator のパスワードは、Packer がビルドごとに作る乱数です。Windows 10 と Windows 11 では、OOBE を止めないために一時的なローカル管理者 `pwtbuild` も作ります（「[クライアント版の OOBE 用アカウント](#クライアント版の-oobe-用アカウント)」）
3. 初回起動の最後に `Initialize-PackerBuild.ps1` が SYSTEM で動き、ドライバーとゲストエージェントを入れ（MSI のハッシュを確認）、NIC に `build_ip` を付け、WinRM の HTTPS リスナーを開きます
4. Packer が HTTPS と NTLM で接続し、cloudbase-init を入れて再起動します。再起動待ちが残っていれば、さらに再起動します（「[Sysprep の前の再起動待ち](#sysprep-の前の再起動待ち)」）。そのあと、エディションやサービスを確かめます
5. 最後に `Complete-WindowsTemplate.ps1` が後片付けをして、Sysprep（`/generalize /oobe /quit`）を SYSTEM のスケジュールタスクで始めます。タスクの `Invoke-TemplateSysprep.ps1` は、Sysprep が成功してイメージが OOBE 待ちになったことを確かめてから、VM をシャットダウンします
6. Packer の端末では `host/wait-vm-stopped.sh` が、VM が止まるのを Proxmox の API で待ちます（既定で 60 分、`sysprep_timeout_minutes`）。止まったら Packer が VM をテンプレートに変え、ISO と設定 CD を外し、Cloud-Init のドライブを付けます

Sysprep を WinRM の接続から切り離すのは、`/generalize` が実行中にネットワークアダプターを取り外すためです（入れ子の Proxmox で確かめました）。WinRM で Sysprep の終わりを待つと、接続が切れてビルドが失敗します。VM が止まるのは Sysprep が成功したときだけなので、失敗するとビルドは時間切れで止まり、VM はテンプレートになりません。

ビルド中だけ HTTPS を使うのは、Packer の WinRM クライアントが NTLM の認証はできても、メッセージを暗号化できないためです。HTTP では、WinRM に暗号化なしの通信を許す必要があります。HTTPS の証明書はゲストの中で作る自己署名のもの（7 日で期限切れ）で、Packer は検証できません（`winrm_insecure`）。ビルド専用のリスナー、証明書（秘密鍵ごと）、ファイアウォール規則は、Packer の接続が終わったあと、Sysprep の直前に Sysprep のタスクが消します。Sysprep のあとでは証明書の秘密鍵を開けず（「キー セットがありません」）、鍵を消せなくなるためです。
