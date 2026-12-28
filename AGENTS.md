# Proxmox 用 Windows テンプレートの検証

ここでは Visual Studio（VS）サブスクリプションの Windows Server 2025 Datacenter と Windows 11 Enterprise の設定を扱う。対象の OS と検証範囲はユーザーの依頼に合わせる。Packer 端末のコマンドはリポジトリ直下で Bash を使って実行する。

最初に [クイックスタート](README.ja.md#クイックスタート) と [過去の確認状況](docs/test-status.ja.md) を読む。評価版と VS の ISO は Edition ID とキーの扱いが異なる。実機で確認したメディアを区別して報告する。

## 1. Proxmox に接続せずに検証する

コードの変更や初回の動作確認では、まず次を実行する。

```bash
python3 -m unittest tests/test_template.py
packer fmt -check .
```

ゲストの PowerShell を変更した場合は、[静的なテスト](docs/test-status.ja.md#静的なテスト) の Windows PowerShell 5.1 構文検査も行う。

[3 種類の設定](README.ja.md#3-種類の設定をまとめて検証する) を検証する。目的に合わせてコマンドを選ぶ。

| 対象 | コマンド |
|---|---|
| リポジトリのサンプル | `sh host/validate-profiles.sh --samples` |
| `private/` に用意した Proxmox 設定と 3 種類の Windows 設定 | `sh host/validate-profiles.sh --private` |

- 既存の `private/` の設定を上書きしない。1 種類だけ用意した場合は、下の例の 2 つ目の変数ファイルを対象に合わせる。
- どちらのモードも初回にプラグインと Cloudbase-Init の MSI を取得する。実トークンと環境変数のプロダクトキーは使わない。サンプルの `windows_iso_checksum = "none"` では警告が出る。実際に端末から ISO を送る場合は [チェックサムを設定する](README.ja.md#windows-の-iso-に合わせる)。
- 3 件の `The configuration is valid.` と終了コード 0 を確認する。検証が 1 件でも失敗したら、失敗した設定名を報告する。Windows ISO の有無や中身、API の認証・権限、ネットワーク、ライセンス認証はこの段階では判定できない。

1 種類だけを検証する例（Server Core）

```bash
packer init . &&
sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl &&
PROXMOX_TOKEN=00000000-0000-0000-0000-000000000000 \
  packer validate -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-server-2025-core.pkrvars.hcl .
```

## 2. 実機ビルドの前に確認する

- [イメージ番号と言語](README.ja.md#イメージ番号と言語の確認) を実際の ISO の `wiminfo` で照合する。Datacenter の 2 種類は Edition ID が同じなので、Installation Type も見て Index を選ぶ。
- Proxmox 上の ISO を使う場合は `windows_iso_file` を指定し、`windows_iso_path` の行を外す。`windows_iso_path` は優先され、ビルドごとに Proxmox の同名 ISO を上書きする。virtio-win の ISO があることと、ストレージの空き容量も確認する。
- [API トークンの権限](README.ja.md#1-api-トークン)、ノード、ストレージ、ブリッジ、API 証明書の信頼設定（必要なら `SSL_CERT_FILE`）を確認する。社内プロキシを使う場合は API ホストと `build_ip` を `NO_PROXY` と `no_proxy` の両方に含める。
- `build_ip` は DHCP 範囲外の未使用 IP を選ぶ。Packer 端末からビルド中の VM に TCP 5986 で接続できる経路を確認する。別サブネットなら `build_gateway` と `build_winrm_remote_address` を設定する。[ビルド前の確認事項](docs/build.ja.md#始める前に確かめること) も参照する。

## 3. 依頼された範囲で実機を検証する

トークン、認証用キー、パスワードをチャットやログに出さない。`private/` の中身や環境変数を丸ごと表示しない。実トークンは実行環境の `PROXMOX_TOKEN` から渡す。認証用キーを `PKR_VAR_product_key` で渡す場合は、変数ファイルの `product_key` をコメントのままにする。[キーの渡し方](README.ja.md#認証用キーの渡し方) を参照する。

ビルドには、一時ファイルを保護する `host/build.sh` を使う。次の例は Server Core の VM を Proxmox に作成する。対象に合わせて 2 つ目の変数ファイルを変更する。`build_ip` を共用する場合や同名の ISO を送る場合は 1 つずつビルドする。

| メディア | 変数ファイル（`private/` 内） | Installation Type | サンプルのテンプレート名 |
|---|---|---|---|
| Windows Server 2025 Datacenter（デスクトップ エクスペリエンス） | `windows-server-2025.pkrvars.hcl` | `Server` | `tmpl-ws2025` |
| Windows Server 2025 Datacenter（Server Core） | `windows-server-2025-core.pkrvars.hcl` | `Server Core` | `tmpl-ws2025-core` |
| Windows 11 Enterprise（business editions） | `windows-11-enterprise.pkrvars.hcl` | `Client` | `tmpl-win11` |

```bash
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-server-2025-core.pkrvars.hcl
```

ビルド後は Packer が返した VM ID を使う。Proxmox ノードで `qm list` と `qm config <VM ID>` を確認する。README の VM ID や IP は例なので、実機にそのまま流用しない。

| 検証項目 | 合格の条件 |
|---|---|
| テンプレート作成 | ビルドが成功し、`qm config` に指定した名前、`template: 1`、有効なゲストエージェント、`cloudinit` ドライブがある。 |
| [クローンの初回起動](docs/clones.ja.md#qm-で複製する) | 未使用の VM ID で複製し、初回起動前に `ipconfig0` と `cipassword` を設定する。ゲストエージェントが指定した IP を報告する。 |
| [WinRM 接続](docs/clones.ja.md#winrm-で接続する) | 管理端末からクローンの TCP 5985 に NTLM とメッセージ暗号化で接続し、`win_ping` が `pong` を返す。 |
| コンソールからのサインイン（Windows 11） | Proxmox のコンソールで `Administrator` としてサインインし、OOBE の画面を挟まずにデスクトップが出る。 |

ビルド用トークンには複製やゲストエージェントへの問い合わせ権限がない。ライセンスの自動認証は無効。クローンの検証とライセンス認証はそれぞれ依頼の範囲に含まれる場合に行う。

## 結果の報告

対象の OS・メディア、実行した検査、成功・失敗・未実施の項目を簡潔に伝える。失敗時は [症状別の確認手順](TROUBLESHOOTING.ja.md) に沿って、失敗した段階と次に調べる箇所を示す。`-on-error=abort` で中断すると、パスワードやキーを含む設定 CD が残る。残った VM や ISO は今回作成したものを特定し、既存の資産と区別する。
