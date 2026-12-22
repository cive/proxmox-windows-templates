# Sysprep の前の再起動待ちの試験

**日本語** | [English](pending-restart-test.md)

Sysprep の直前に再起動待ちのフラグが残っていたとき、ビルドが再起動して確かめ直す処理を、Windows 11 Enterprise 評価版で確かめた記録です。報告のあった Visual Studio サブスクリプションの 12 月版の ISO では試していません。

| 経路 | 期待する動き |
|---|---|
| A. 再起動が要らない | 再起動せずに Sysprep へ進む |
| B. 再起動で消える | 1 回再起動し、WinRM で接続し直したあとの確認でフラグがなく、Sysprep へ進む |
| C. 上限まで残る | 3 回再起動しても残り、残ったフラグ、見つけた場所、OS のビルドを出して止まる |
| D. Windows が付けたフラグ | B と同じ。試験用のキーではなく、Windows が付けたフラグで確かめる |

## 背景

- 報告: Visual Studio サブスクリプションから入手した Windows 11 Enterprise の 12 月版の ISO では、Sysprep の直前に再起動待ちのフラグが残り、それまでのチェックがビルドを止めました。評価版では通っていました。月例更新が原因かは、確かめられていません
- それまでのビルドは、cloudbase-init を入れたあとに 1 回だけ再起動し、`Assert-WindowsBuild.ps1` が 2 つのフラグのどちらかを見つけると止めていました。再起動して処理を再開する変更は、このリポジトリにはまだ入っていなかったため、2026-12-21 に入れました
- 入れた処理は「[ビルドの詳細](build.ja.md#sysprep-の前の再起動待ち)」にあります。ISO ごとの分岐ではない、Sysprep の前の共通の処理です。フラグがあれば再起動し、WinRM で接続し直してから確かめ直します。3 回まで再起動し、残ればフラグ、見つけた場所、OS のビルドを出して止めます。フラグは消さず、インストールもやり直しません
- 2026-12-22 に、3 つ並べていた `windows-restart` を、`max_pending_restarts`（既定 3、0〜10 の整数）と `dynamic` ブロックに書き換えました。各回の判定と再起動は変わらず、Restart モードでは `-MaxRestarts` を必ず渡します。下の実機の試験は、書き換える前の版（上限は 3 回に固定）です。今の版で確かめたことは「[回数を変数にした今の版](#回数を変数にした今の版)」にあります

## 結果

**2026-12-21〜22 に、上限を 3 回に固定していた版で、4 つの経路とも期待どおりに動きました。** 使ったのは評価版の ISO だけです（「[未検証のこと](#未検証のこと)」）。Windows が出した時刻は UTC、ほかは日本時間です。

| 経路 | 用意したフラグ | 3 回の確認 | ビルドの前の確認（`Assert-WindowsBuild.ps1`） | ビルド |
|---|---|---|---|---|
| A | なし | 3 回とも `No restart pending`（再起動 0 回）。3 回で 21 秒 | 合格 | 成功（18 分 31 秒）。テンプレートができた |
| B | 再起動で消える試験用のキー（Windows Update の `RebootRequired`） | 1 回目に `Restart pending` と `Restarting (1 of 3, ...)`。2・3 回目は `No restart pending`（再起動 1 回） | 合格 | 成功（20 分 18 秒）。テンプレートができた |
| C | 再起動しても残る試験用のキー（同じ `RebootRequired`） | 3 回とも `Restart pending` と `Restarting (n of 3, ...)` | 失敗。フラグ、キー、OS のビルド 26300.9457、再起動 3 回を出した | 失敗（23 分 17 秒、終了コード 1）。Packer が VM と設定 CD を消した |
| D | Windows が付けたフラグ（Component Based Servicing の `RebootPending`） | 1 回目に `Restart pending` と `Restarting (1 of 3, ...)`。2・3 回目は `No restart pending`（再起動 1 回） | 合格 | 成功（16 分 39 秒）。テンプレートができた |

- テンプレートには、どれも `template: 1`、`agent: 1`、`ide0` の `cloudinit` がありました
- B のテンプレートを 1 台複製し、初回の起動を確かめました。ゲストエージェントは起動から 1 分 49 秒で指定の IP を報告し、`cipassword` のパスワードで `win_ping` が通りました（HTTP 5985、NTLM、暗号化あり）。クローンには、送ったスクリプト（`C:\Windows\Temp\pwt-Resolve-PendingRestart.ps1`）、回数を数えた `HKLM\SOFTWARE\ProxmoxWindowsTemplates\Build`、2 つのフラグのどれも残っていませんでした
- Windows Server 2025 評価版（26100.32230）のビルドでも、3 回とも `No restart pending` でした（「[キー入力のいらない起動 ISO の試験](noprompt-iso-test.ja.md)」のビルド）
- 再起動しない回は、10 秒ほどで終わりました。Packer の `windows-restart` は、再起動したかどうかを `shutdown /r /f /t 60` で確かめ、再起動していなければ `shutdown /a` で取り消します。そのため、再起動しない回にも `<ホスト名> restarted.` と出ます。再起動したかは、スクリプトの `Restarting (n of 3, ...)` の行と、Packer の `A system shutdown has already been scheduled.(1190)` の行で分かります

### 回数を変数にした今の版

今の版（`max_pending_restarts`）で 2026-12-22 に確かめたのは、次のとおりです。経路 B、C と、上限を 3 以外にした場合は、実機では試していません。

- 実機: 加工した ISO からの Windows Server 2025 評価版のビルド（既定の 3 回）で、3 回とも `No restart pending` になり、`Assert-WindowsBuild.ps1` に合格して、テンプレートができました（経路 A に当たります。「[キー入力のいらない起動 ISO の試験](noprompt-iso-test.ja.md#今の版でのやり直し)」）
- `packer inspect` の手順の並び: 既定では、cloudbase-init のあとの再起動、スクリプトの送付、3 回の `windows-restart`、`Assert-WindowsBuild.ps1` の順でした。`-var max_pending_restarts=0` では確認の回がなく、`1` では 1 回でした（`tests/test_template.py` は 0、1、3、5、10 を確かめます）
- `packer validate`: 0 と 10 は通り、11、-1、2.5 は `The value of max_pending_restarts must be a whole number from 0 to 10.` で止まりました
- 単体テスト 28 件、`packer fmt -check .`、PowerShell 5.1 の構文解析（9 ファイル）、3 種類の設定の `packer validate`（`sh host/validate-profiles.sh --samples`）が通りました

## 試験用のフラグ

作業用の写し（`private/`、`media/`、`docs/` を除く）の `windows.pkr.hcl` で、スクリプトを送る `provisioner "file"` の直前に、試験だけの手順を 1 つ足しました。ほかは変えていません（A はリポジトリと同じ）。

```hcl
# B: 再起動で消える（揮発性の）キー
provisioner "powershell" {
  inline = ["[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey('SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\WindowsUpdate\\Auto Update\\RebootRequired', [Microsoft.Win32.RegistryKeyPermissionCheck]::Default, [Microsoft.Win32.RegistryOptions]::Volatile).Close(); Write-Output 'TEST ONLY: created a volatile Windows Update RebootRequired key (gone after a restart)'"]
}
# C: 再起動しても残るキー
provisioner "powershell" {
  inline = ["[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey('SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\WindowsUpdate\\Auto Update\\RebootRequired').Close(); Write-Output 'TEST ONLY: created a persistent Windows Update RebootRequired key'"]
}
# D: 再起動が要るオプション機能を有効にする
provisioner "powershell" {
  inline = [
    "$f = Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Windows-Subsystem-Linux -NoRestart -WarningAction SilentlyContinue",
    "Write-Output ('TEST ONLY: enabled Microsoft-Windows-Subsystem-Linux; RestartNeeded={0}; CBS RebootPending present={1}' -f $f.RestartNeeded, (Test-Path -LiteralPath 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Component Based Servicing\\RebootPending'))",
  ]
}
```

- B と C のキーは、試験のために作ったもので、Windows が付けたフラグではありません。B は揮発性のキー（`RegistryOptions.Volatile`）で、Windows を再起動すると消えます
- Component Based Servicing の `RebootPending` は、SYSTEM でも作れませんでした（アクセス拒否）。そこで D では、再起動の要るオプション機能を有効にして、Windows に付けさせました。D のテンプレートでは、その機能が有効のままです

## 環境

| もの | 値 |
|---|---|
| Proxmox VE | `pve-manager/9.3.1`（カーネル 7.0.14-30-pve）。Hyper-V の中の入れ子 |
| Packer | 1.15.4、Proxmox プラグイン 1.2.4。端末は Ubuntu 24.04.5 LTS（WSL 2） |
| Windows の ISO | `26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso`（Windows 11 Enterprise 評価版 26300.9457、日本語）。変数ファイルは `windows-11-enterprise-eval.pkrvars.hcl`（image 1、`EnterpriseEval`） |
| そのほか | virtio-win 0.1.302、cloudbase-init 1.1.9 |

## 実行したコマンド

4 つとも同じ形で、作業用の写しの直下で実行しました（A、B、C は同時に、D はそのあと）。トークンの秘密は、ファイルから環境変数 `PROXMOX_TOKEN` に読み込み、表示していません。`$REPO` はリポジトリのパスです。A、B、C は同時に動かしたため、`<VM ID>`、`<build_ip>`、`<テンプレート名>` には経路ごとに別の値を入れました。

```bash
export SSL_CERT_FILE=<Proxmox の CA 証明書>   # 端末が API の証明書を信頼していないとき
sh host/build.sh -var-file=$REPO/private/proxmox.pkrvars.hcl -var-file=windows-11-enterprise-eval.pkrvars.hcl \
  -var cloudbase_init_msi=$REPO/media/CloudbaseInitSetup_1_1_9_x64.msi \
  -var vm_id=<VM ID> -var build_ip=<build_ip> -var template_name=<テンプレート名>
```

## 出力（抜粋）

Packer の出力から、スクリプトを送ったあとの行を抜き出しました。作業用の写しのパスは `<作業用>` に、Windows が付けたホスト名（`WIN-` で始まる名前）は `<ホスト名>` に置き換えました。ほかは出力のままです。出力の全体は、リポジトリに入れていません。

A（再起動が要らない）:

```text
==> windows.proxmox-iso.windows: Uploading <作業用>/scripts/Resolve-PendingRestart.ps1 => C:/Windows/Temp/pwt-Resolve-PendingRestart.ps1
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:14:50.9596827Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 0).
==> windows.proxmox-iso.windows: <ホスト名> restarted.
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:15:01.4413725Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 0).
==> windows.proxmox-iso.windows: <ホスト名> restarted.
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:15:11.7266265Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 0).
==> windows.proxmox-iso.windows: <ホスト名> restarted.
==> windows.proxmox-iso.windows: EnterpriseEval Client build 26300.9457: the checks passed.
Build 'windows.proxmox-iso.windows' finished after 18 minutes 31 seconds.
```

B（再起動で消える）:

```text
==> windows.proxmox-iso.windows: TEST ONLY: created a volatile Windows Update RebootRequired key (gone after a restart)
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:14:51.5537376Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:14:51.5537376Z Restarting (1 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: A system shutdown has already been scheduled.(1190)
==> windows.proxmox-iso.windows: <ホスト名> restarted.
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:17:39.6330538Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:17:51.3013606Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: EnterpriseEval Client build 26300.9457: the checks passed.
Build 'windows.proxmox-iso.windows' finished after 20 minutes 18 seconds.
```

C（上限まで残る）:

```text
==> windows.proxmox-iso.windows: TEST ONLY: created a persistent Windows Update RebootRequired key
==> windows.proxmox-iso.windows: 2026-12-21T15:15:04.3416554Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:15:04.3416554Z Restarting (1 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: 2026-12-21T15:17:48.3030038Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:17:48.3030038Z Restarting (2 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: 2026-12-21T15:20:26.6986441Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:20:26.6986441Z Restarting (3 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: A system shutdown has already been scheduled.(1190)
==> windows.proxmox-iso.windows: <ホスト名> restarted.
==> windows.proxmox-iso.windows: Provisioning with powershell script: <作業用>/scripts/Assert-WindowsBuild.ps1
==> windows.proxmox-iso.windows: The build is not ready for Sysprep:
==> windows.proxmox-iso.windows: A restart is still pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpd
==> windows.proxmox-iso.windows: ate\Auto Update\RebootRequired [(empty key)]; OS build 26300.9457; restarts for pending flags: 3
（PowerShell のエラーの続きは省略）
==> windows.proxmox-iso.windows: Provisioning step had errors: Running the cleanup provisioner, if present...
==> windows.proxmox-iso.windows: Stopping VM
==> windows.proxmox-iso.windows: Deleting VM
==> windows.proxmox-iso.windows: Deleted generated ISO from local:iso/packer1383566830.iso
Build 'windows.proxmox-iso.windows' errored after 23 minutes 17 seconds: Script exited with non-zero exit status: 1. Allowed exit codes are: [0]
```

- 止まったときのメッセージは、PowerShell が 120 文字ほどで折り返します（`WindowsUpd` / `ate`）
- 3 回目に再起動したあとは、確認の回がもうないため、`Still pending after ...` の行は出ません。Assert のメッセージの `restarts for pending flags: 3` が、上限まで再起動したことを示します

D（Windows が付けたフラグ）:

```text
==> windows.proxmox-iso.windows: TEST ONLY: enabled Microsoft-Windows-Subsystem-Linux; RestartNeeded=True; CBS RebootPending present=True
==> windows.proxmox-iso.windows: 2026-12-21T15:47:10.7314205Z Restart pending: Component Based Servicing RebootPending at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:47:10.7314205Z Restarting (1 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: A system shutdown has already been scheduled.(1190)
==> windows.proxmox-iso.windows: 2026-12-21T15:49:55.3634171Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: 2026-12-21T15:50:04.5706269Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: EnterpriseEval Client build 26300.9457: the checks passed.
Build 'windows.proxmox-iso.windows' finished after 16 minutes 39 seconds.
```

- D の抜粋は、ビルド中に `grep` で拾った行だけです（`Restarting Machine` と `<ホスト名> restarted.` の行は拾っていません）

B のテンプレートのクローンの中（ノードからゲストエージェントで実行）:

```text
Uploaded restart script in C:\Windows\Temp : False
HKLM\SOFTWARE\ProxmoxWindowsTemplates\Build : False
Windows Update RebootRequired               : False
CBS RebootPending                           : False
Clone status                                : ready
OS build                                    : 26300.9457 EnterpriseEval
```

## 未検証のこと

### Visual Studio サブスクリプションの 12 月版の ISO

報告のあった ISO で、どのフラグがなぜ残ったのか、この処理で再起動のあとに消えるのかは、確かめていません。この検証環境に、その ISO がないためです。月例更新が原因かも分かりません。評価版での結果を、その ISO での確認とはしません。

再現の手順:

1. README の「[イメージ番号と言語の確認](../README.ja.md#イメージ番号と言語の確認)」のとおり、ISO の image 番号を確かめ、`private/windows-11-enterprise.pkrvars.hcl` を用意します。`wimlib-imagex info <ISO の sources/install.wim>` の `Build` と `Service Pack Build` も記録します（ISO のイメージのビルド番号です）
2. 今のリポジトリで、ふだんどおりにビルドします（`sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-11-enterprise.pkrvars.hcl`）
3. ビルドの出力から、`Restart pending:`、`Restarting (n of 3, OS build ...)`、`No restart pending (...)`、`A restart is still pending: ...` の行を記録します。どのフラグが、どのキーに、何回の再起動で消えたか（または残ったか）が分かります
4. 止まったときは、`-on-error=abort` を付けてもう一度ビルドし、残った VM で、メッセージのキーの中身と `C:\Windows\Logs\CBS\CBS.log` を確かめます。メッセージの OS のビルド（`CurrentBuildNumber.UBR`）と、手順 1 の ISO のビルド番号を比べると、ビルドの中で更新が入ったかの手がかりになります。調べ終わったら、VM と設定 CD を消します（キーとパスワードが入っています）

### そのほか

- 2 つのフラグ以外の、再起動待ちを示す値（たとえば `PendingFileRenameOperations`）。確かめるフラグは、それまでのチェックと同じ 2 つです
- 1 回の再起動では消えず、2 回目や 3 回目で消えるフラグ。試したのは、1 回で消える場合（B、D）と、消えない場合（C）です
- Windows が `restart_timeout`（30 分）までに戻らない場合
- Windows Server 2025 で、フラグがある場合（試したのは、フラグがない場合だけです）
- 今の版での経路 B、C と、上限を 3 以外にした場合の実機のビルド。上の「試験用のフラグ」を足した作業用の写しで、`-var max_pending_restarts=<回数>` を付けてビルドすると試せます

## 記録に載せないもの

- トークンの秘密、ビルドのパスワード、クローンのパスワード。クローンのパスワードは乱数をファイルに置き、ノードには標準入力で渡しました
- この記録とリポジトリ（`private/` を除く）にトークンの秘密がないことを、`grep -F -f`（値をファイルで渡す形）で確かめました。クローンのパスワードは、その形（長さと文字の種類）に合う文字列を文書から探し、入っていないことを確かめました
- 検証環境に固有の値（VM ID、IP アドレス、ホスト名）。出力では `<ホスト名>` などに置き換えました
