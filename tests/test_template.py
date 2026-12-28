"""Static contracts for the Proxmox Windows template build."""

from __future__ import annotations

import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = pathlib.Path(__file__).parents[1]
IMAGE = ROOT
SCRIPTS = IMAGE / "scripts"
HOST = IMAGE / "host"

# Public KMS client setup keys that Microsoft publishes for these editions
# (learn.microsoft.com/windows-server/get-started/kms-client-activation-keys).
# A sample may carry only these; a MAK belongs in a Git-ignored copy.
PUBLIC_KMS_CLIENT_SETUP_KEYS = {
    "D764K-2NDRG-47T6Q-P8T8W-YP6DF",  # Windows Server 2025 Datacenter
    "WX4NM-KYWYW-QJJR4-XV3QB-6VM33",  # Windows Server 2022 Datacenter
    "WMDGN-G9PQG-XVVXX-R3X43-63DFG",  # Windows Server 2019 Datacenter
    "NPPR9-FWDCX-D2C8J-H872K-2YT43",  # Windows 10/11 Enterprise
    "M7XTQ-FN8P6-TTKYV-9D4CC-J462D",  # Windows 10 Enterprise LTSC 2019/2021
}


def read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


def hcl_block(text: str, header: str) -> str:
    """The body of the first block that starts with header, braces balanced."""
    start = text.index(header)
    depth, quote, index = 0, False, text.index("{", start)
    while index < len(text):
        char = text[index]
        if quote:
            if char == "\\":
                index += 1
            elif char == '"':
                quote = False
        elif char == '"':
            quote = True
        elif char == "#":
            index = text.index("\n", index)
            continue
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return text[start : index + 1]
        index += 1
    raise AssertionError(f"unbalanced block {header}")


def assignment(block: str, name: str) -> str:
    match = re.search(rf"(?m)^\s*{re.escape(name)}\s*=\s*(.+?)\s*$", block)
    if match is None:
        raise AssertionError(f"{name} is not set")
    return match.group(1)


class ProxmoxWindowsImageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.variables = read(IMAGE / "variables.pkr.hcl")
        cls.build = read(IMAGE / "windows.pkr.hcl")
        cls.source = hcl_block(cls.build, 'source "proxmox-iso" "windows"')
        cls.autounattend = read(IMAGE / "answer" / "autounattend.xml.pkrtpl")
        cls.clone_unattend = read(IMAGE / "answer" / "unattend-clone.xml.pkrtpl")
        cls.bootstrap = read(SCRIPTS / "Initialize-PackerBuild.ps1")
        cls.cloudbase = read(SCRIPTS / "Install-CloudbaseInit.ps1")
        cls.complete = read(SCRIPTS / "Complete-WindowsTemplate.ps1")
        cls.sysprep = read(SCRIPTS / "Invoke-TemplateSysprep.ps1")
        cls.wait = read(HOST / "wait-vm-stopped.sh")
        cls.clone = read(SCRIPTS / "Initialize-Clone.ps1")
        cls.setup = read(SCRIPTS / "pwt-setup.cmd")

    def test_secrets_are_sensitive_and_never_come_from_repository_files(self) -> None:
        token = hcl_block(self.variables, 'variable "proxmox_token"')
        self.assertIn('default     = env("PROXMOX_TOKEN")', token)
        self.assertIn("sensitive   = true", token)
        self.assertIn("sensitive   = true", hcl_block(self.variables, 'variable "product_key"'))
        self.assertIn("sensitive   = true", hcl_block(self.variables, 'variable "setup_product_key"'))
        password = hcl_block(self.build, 'local "build_password"')
        self.assertIn("uuidv4()", password)
        self.assertIn("sensitive  = true", password)
        self.assertIn("sensitive = true", hcl_block(self.build, 'local "autounattend"'))
        self.assertEqual(assignment(self.source, "winrm_password"), "local.build_password")
        self.assertEqual(assignment(self.source, "token"), "var.proxmox_token")
        # Failure messages name the file and the variable, never a value: a
        # failing run must not print a key that someone put in the wrong file.
        secret_keys = re.compile(r"(?im)^\s*(proxmox_token|token|winrm_password|password)\s*=")
        key_lines = re.compile(r"(?m)^\s*(setup_product_key|product_key)\s*=\s*(.*?)\s*$")
        for path in list(IMAGE.glob("*.pkrvars.hcl")) + list(IMAGE.glob("*.example")):
            text = read(path)
            self.assertFalse(bool(secret_keys.search(text)), f"{path.name} sets a secret")
            self.assertTrue(all(value == '""' for _, value in key_lines.findall(text)), f"{path.name} sets a product key")
        # Evaluation media take no key. Set empty, a PKR_VAR_product_key exported
        # for another build cannot reach theirs: a var file wins over the environment.
        for path in sorted(IMAGE.glob("*-eval.pkrvars.hcl")):
            names = sorted(name for name, _ in key_lines.findall(read(path)))
            self.assertEqual(names, ["product_key", "setup_product_key"], path.name)
        for path in sorted(IMAGE.glob("*.pkrvars.hcl.sample")):
            sample = read(path)
            # A product_key line, even an empty one, would override
            # PKR_VAR_product_key (a var file wins over the environment). The
            # user removes the "#" in a Git-ignored copy.
            self.assertFalse(bool(re.search(r"(?m)^\s*product_key\s*=", sample)), f"{path.name}: product_key must stay a comment")
            self.assertTrue(
                bool(re.search(r'(?m)^# product_key = "XXXXX-XXXXX-XXXXX-XXXXX-XXXXX"$', sample)),
                f"{path.name}: the commented product_key example is missing",
            )
            self.assertFalse(
                bool(re.search(r"(?im)^\s*(proxmox_token|token|winrm_password|password)\s*=", sample)),
                f"{path.name} sets a secret",
            )
            self.assertTrue(
                assignment(sample, "setup_product_key").strip('"') in PUBLIC_KMS_CLIENT_SETUP_KEYS,
                f"{path.name}: setup_product_key is not a public KMS client setup key",
            )
        gitignore = read(ROOT / ".gitignore").splitlines()
        self.assertIn("private/", gitignore)
        self.assertIn("media/", gitignore)

    def test_answer_files_only_carry_secrets_through_placeholders(self) -> None:
        self.assertEqual(re.findall(r"<Value>([^<]*)</Value>", self.autounattend)[-1], "${administrator_password}")
        windows_pe = self.autounattend[self.autounattend.index('<settings pass="windowsPE">') :]
        windows_pe = windows_pe[: windows_pe.index("</settings>")]
        self.assertIn('%{ if setup_product_key != "" ~}', windows_pe)
        self.assertIn("<Key>${setup_product_key}</Key>", windows_pe)
        specialize = self.autounattend[self.autounattend.index('<settings pass="specialize">') :]
        shell_setup = specialize[specialize.index('name="Microsoft-Windows-Shell-Setup"') :]
        shell_setup = shell_setup[: shell_setup.index("</component>")]
        self.assertIn('%{ if product_key != "" ~}', shell_setup)
        self.assertIn("<ProductKey>${product_key}</ProductKey>", shell_setup)
        self.assertEqual(self.autounattend.count("${product_key}"), 1)
        self.assertIn(
            'setup_product_key      = var.setup_product_key != "" ? var.setup_product_key : var.product_key',
            self.build,
        )
        # Clones get their password from cloudbase-init, never from a file.
        self.assertNotIn("Password", self.clone_unattend.replace("password page", ""))
        self.assertIn("<SkipMachineOOBE>true</SkipMachineOOBE>", self.clone_unattend)
        self.assertIn("Enable-BuiltinAdministrator.ps1", self.clone_unattend)
        # Both answer files keep their own copy of the activation setting.
        for text in (self.autounattend, self.clone_unattend):
            self.assertIn("<SkipAutoActivation>true</SkipAutoActivation>", text)
            self.assertIn("<ComputerName>*</ComputerName>", text)

    def test_client_builds_create_an_oobe_account_and_delete_it_before_sysprep(self) -> None:
        # Windows 11 OOBE stops on its account pages unless a user exists.
        self.assertEqual(assignment(self.build, "is_client"), 'var.windows_installation_type == "Client"')
        self.assertEqual(assignment(self.build, "client_oobe_account"), '"pwtbuild"')
        answer = hcl_block(self.build, 'local "autounattend"')
        self.assertEqual(assignment(answer, "is_client"), "local.is_client")
        self.assertEqual(assignment(answer, "client_oobe_account"), "local.client_oobe_account")
        settings = hcl_block(self.build, "guest_settings =")
        self.assertEqual(
            assignment(settings, "ClientOobeAccount"), 'local.is_client ? local.client_oobe_account : ""'
        )
        oobe_system = self.autounattend[self.autounattend.index('<settings pass="oobeSystem">') :]
        accounts = oobe_system[oobe_system.index("%{ if is_client ~}") : oobe_system.index("</UserAccounts>")]
        self.assertIn("<LocalAccounts>", accounts)
        self.assertIn("<Value>${administrator_password}</Value>", accounts)
        self.assertIn("<Group>Administrators</Group>", accounts)
        self.assertIn("<Name>${client_oobe_account}</Name>", accounts)
        self.assertIn("%{ endif ~}", accounts)
        self.assertNotIn("<LocalAccounts>", self.clone_unattend)
        # The account goes before the Sysprep task is registered.
        leftovers = self.complete[self.complete.index("# 3. Leftovers") : self.complete.index("# 4. Generalize")]
        self.assertIn("$settings.PSObject.Properties['ClientOobeAccount']", leftovers)
        self.assertIn("Remove-LocalUser -InputObject $oobeAccount", leftovers)
        self.assertIn("Win32_UserProfile", leftovers)

    def test_build_enables_the_builtin_administrator_again_after_oobe(self) -> None:
        # OOBE may disable it once the client OOBE account exists; Packer logs on with it.
        setup_complete = read(SCRIPTS / "SetupComplete-Build.cmd")
        enable = setup_complete.index("Enable-BuiltinAdministrator.ps1")
        bootstrap = setup_complete.index("Initialize-PackerBuild.ps1")
        self.assertLess(enable, bootstrap)
        self.assertIn("Enable-BuiltinAdministrator.ps1", read(SCRIPTS / "pwt-setup.cmd"))

    def test_packer_uses_tls_because_its_ntlm_client_cannot_encrypt(self) -> None:
        self.assertIn('version = "= 1.2.4"', self.build)
        expected = {
            "communicator": '"winrm"',
            "winrm_host": "var.build_ip",
            "winrm_port": "5986",
            "winrm_use_ssl": "true",
            "winrm_use_ntlm": "true",
            "winrm_username": '"Administrator"',
        }
        for name, value in expected.items():
            self.assertEqual(assignment(self.source, name), value, name)
        self.assertIn("-LocalPort 5986", self.bootstrap)
        self.assertIn("Transport = 'HTTPS'", self.bootstrap)
        self.assertIn("-KeyExportPolicy NonExportable", self.bootstrap)
        self.assertIn("-NotAfter ([DateTime]::Now.AddDays(7))", self.bootstrap)
        # Neither the build nor the clones relax the WinRM service itself.
        for text in (self.bootstrap, self.clone, self.complete):
            self.assertNotRegex(text, r"AllowUnencrypted\s*=\s*'true'")
            self.assertNotRegex(text, r"Basic\s*=\s*'true'")

    def test_media_are_checked_against_pinned_hashes_before_installing(self) -> None:
        for name in ("virtio_win_gt_msi_sha256", "qemu_ga_msi_sha256", "cloudbase_init_msi_sha256"):
            default = assignment(hcl_block(self.variables, f'variable "{name}"'), "default")
            self.assertRegex(default, r'^"[0-9a-f]{64}"$', name)
        for text in (self.bootstrap, self.cloudbase):
            self.assertLess(text.index("Get-FileHash"), text.index("msiexec.exe"))
            self.assertIn("-cne", text)
        self.assertIn("RUN_SERVICE_AS_LOCAL_SYSTEM=1", self.cloudbase)

    def test_cloudbase_init_sets_the_password_before_the_address(self) -> None:
        plugins = re.search(r"(?m)^plugins=(.+)$", self.cloudbase).group(1).split(",")
        self.assertEqual(
            plugins,
            [
                "cloudbaseinit.plugins.common.setuserpassword.SetUserPasswordPlugin",
                "cloudbaseinit.plugins.common.networkconfig.NetworkConfigPlugin",
                "cloudbaseinit.plugins.windows.extendvolumes.ExtendVolumesPlugin",
            ],
        )
        for line in (
            "metadata_services=cloudbaseinit.metadata.services.configdrive.ConfigDriveService",
            "inject_user_password=true",
            "first_logon_behaviour=no",
            "allow_reboot=false",
            "debug=false",
        ):
            self.assertRegex(self.cloudbase, rf"(?m)^{re.escape(line)}$")
        self.assertIn("Set-Service -Name $serviceName -StartupType Manual", self.cloudbase)

    def test_clone_opens_the_bootstrap_path_before_cloudbase_init_runs(self) -> None:
        body = self.clone[self.clone.index("try {") :]
        order = [
            "Remove-NetFirewallRule",
            "Start-Service -Name WinRM",
            "Remove-WSManInstance",
            "-DeleteKey",
            "-LocalPort 5985",
            "GetValue('DefaultAccountSID')",
            "Remove-LocalUser -InputObject $user",
            "-Name 'LaunchUserOOBE' -Value 0 -Type DWord",
            "Remove-ItemProperty -LiteralPath $oobeKey",
            "Remove-Item -LiteralPath $buildKey",
            "Start-Service -Name 'cloudbase-init'",
            "Set-CloneStatus -Value 'ready'",
        ]
        positions = [body.index(item) for item in order]
        self.assertEqual(positions, sorted(positions))
        # A failure never reaches cloudbase-init.
        self.assertNotIn("cloudbase-init", body[body.rindex("} catch {") :])
        # Windows 11 OOBE leaves its temporary administrator (defaultuser0);
        # only the account OOBE recorded goes, never a built-in one.
        self.assertIn("[int64]$Matches[1] -ge 1000", body)
        self.assertNotIn("'defaultuser0'", body)
        # Windows client editions refuse any write to the WinRM service while
        # the network is Public, as a clone's is before cloudbase-init runs, so
        # each write happens only when a value differs.
        writes = list(
            re.finditer(r"(?m)^[ \t]*Set-WSManInstance -ResourceURI winrm/config/service\b", body)
        )
        self.assertEqual(len(writes), 2)
        for write in writes:
            previous = body[: write.start()].rstrip().splitlines()[-1]
            self.assertRegex(previous, r"^\s*if \(.+\) \{$")
        # A template made before the pre-Sysprep clean-up still carries the
        # certificate, whose key no longer opens after /generalize.
        self.assertIn("Remove-Item -LiteralPath $certificatePath -DeleteKey -Force", self.clone)
        self.assertRegex(
            self.clone,
            r"-DeleteKey -Force\s*\}\s*catch \{[^}]*Remove-Item -LiteralPath \$certificatePath -Force",
        )

    def test_new_and_existing_clones_clear_the_same_pending_oobe_values(self) -> None:
        # Left behind, they bring up OOBE's account page after the first
        # sign-in at the console of a Windows 11 clone.
        key = r"HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE"
        record = ["DefaultAccountAction", "DefaultAccountSAMName", "DefaultAccountSID"]
        self.assertIn(f"$oobeKey = '{key}'", self.clone)
        self.assertIn("@('" + "', '".join(record) + "')", self.clone)
        sample = read(ROOT / "docs" / "examples" / "ansible" / "clear-pending-oobe.yml")
        self.assertIn(f"oobe_key: {key}\n", sample)
        self.assertRegex(sample, r"name: LaunchUserOOBE\n\s+data: 0\n\s+type: dword\n")
        self.assertEqual(re.findall(r"(?m)^\s+- (DefaultAccount\w+)$", sample), record)
        # Windows restarts only through the handler, after a change.
        self.assertGreater(sample.index("win_reboot:"), sample.index("  handlers:"))
        self.assertEqual(sample.count("notify: Restart Windows"), 2)

    def test_template_is_generalized_last_outside_the_winrm_session(self) -> None:
        # Sysprep /generalize removes the network adapter while it runs
        # (seen on the nested Proxmox, 2026-12-18), so the guest generalizes
        # in a SYSTEM task and shuts itself down, and the Packer host waits
        # for the VM to stop.
        provisioners = re.findall(r'provisioner "([a-z-]+)" \{\s*(?:script\s*=\s*"([^"]+)")?', self.build)
        self.assertEqual(
            provisioners[-2:],
            [
                ("powershell", "${local.root}/scripts/Complete-WindowsTemplate.ps1"),
                ("shell-local", "${local.root}/host/wait-vm-stopped.sh"),
            ],
        )
        self.assertIn(("windows-restart", ""), provisioners)
        self.assertNotIn("Sysprep.exe", self.complete)
        self.assertIn("'S-1-5-18'", self.complete)
        self.assertIn("-LogonType ServiceAccount -RunLevel Highest", self.complete)
        self.assertIn("Start-ScheduledTask -TaskName $taskName", self.complete)
        self.assertIn("Set-Service -Name WinRM -StartupType Manual", self.complete)
        self.assertIn("powercfg.exe /hibernate off", self.complete)
        # Packer deletes its own uploaded files after the script returns.
        self.assertIn("$_.Name -notlike 'packer-*' -and $_.Name -notlike 'script-*.ps1'", self.complete)
        # Setup's cached answer files hold the product key; the build stops if
        # one is left anywhere under Panther.
        cleanup = self.complete[self.complete.index("$panther = Join-Path $env:SystemRoot 'Panther'") :]
        cleanup = cleanup[: cleanup.index("# 4. Generalize")]
        self.assertEqual(cleanup.count("-Filter '*unattend*.xml' -File -Recurse -Force"), 2)
        self.assertIn("Remove-Item -Force", cleanup)
        self.assertIn("throw", cleanup[cleanup.index("$cachedAnswerFiles") :])

        self.assertIn("@('/generalize', '/oobe', '/quit', '/quiet', \"/unattend:$unattend\")", self.sysprep)
        self.assertNotIn("/mode:vm", self.sysprep)
        body = self.sysprep[: self.sysprep.rindex("} catch {")]
        # The build-only WinRM path goes after the Packer session and before
        # Sysprep, while the certificate's private key still opens.
        order = [
            "Start-Sleep -Seconds 30",
            "Remove-WSManInstance",
            "Remove-Item -LiteralPath $certificatePath -DeleteKey -Force",
            "Remove-NetFirewallRule",
            "Sysprep.exe",
            "IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE",
            "Stop-Computer -Force",
        ]
        positions = [body.index(item) for item in order]
        self.assertEqual(positions, sorted(positions))
        # A failure leaves the VM running, so the host side never converts it.
        self.assertEqual(self.sysprep.count("Stop-Computer"), 1)
        self.assertIn("exit 1", self.sysprep[self.sysprep.rindex("} catch {") :])

        # The clones delete the task and its script.
        self.assertIn("Get-ScheduledTask -TaskName 'ProxmoxWindowsTemplates-Sysprep'", self.clone)
        self.assertIn("Unregister-ScheduledTask -Confirm:$false", self.clone)
        self.assertIn("'Invoke-TemplateSysprep.ps1'", self.clone)

    def test_host_wait_keeps_the_token_off_command_lines(self) -> None:
        wait_block = hcl_block(self.build, 'provisioner "shell-local"')
        self.assertNotIn("proxmox_token", wait_block)
        self.assertIn('"PWT_VM_ID=${build.ID}"', wait_block)
        self.assertIn("token=${PROXMOX_TOKEN:-${PKR_VAR_proxmox_token:-}}", self.wait)
        self.assertIn("--config -", self.wait)
        self.assertNotRegex(self.wait, r"(?m)^[^#]*(\s-H\s|--header)")
        self.assertIn("401 | 403)", self.wait)
        subprocess.run(["sh", "-n", str(HOST / "wait-vm-stopped.sh")], check=True)

    def test_build_wrapper_keeps_plaintext_answer_files_private_and_short_lived(self) -> None:
        # The plugin writes the answer file (build password, product key) to
        # TMPDIR/packer_to_cdrom* and the setup CD to TMPDIR/packer*.iso; a
        # build stopped with -on-error=abort leaves both behind.
        wrapper = read(HOST / "build.sh")
        order = [
            "umask 077",
            'work=$(mktemp -d "${TMPDIR:-/tmp}/pwt-packer.XXXXXXXX")',
            "trap 'rm -rf -- \"$work\"' EXIT",
            "trap 'exit 130' INT",
            "TMPDIR=$work",
            "export TMPDIR",
            'packer build "$@" "$image"',
        ]
        positions = [wrapper.index(item) for item in order]
        self.assertEqual(positions, sorted(positions))
        # The proxy note names the variables, never their values.
        note = [line for line in wrapper.splitlines() if line.strip().startswith("echo")]
        self.assertEqual(len(note), 1)
        self.assertNotIn("$", note[0])
        subprocess.run(["sh", "-n", str(HOST / "build.sh")], check=True)

    def test_samples_pair_each_edition_with_its_setup_key_and_drivers(self) -> None:
        # Setup fails when the key does not match the image it installs.
        expected = {
            "windows-server-2025.pkrvars.hcl.sample": (
                "D764K-2NDRG-47T6Q-P8T8W-YP6DF", "ServerDatacenter", "Server", "2k25", 4, None,
            ),
            "windows-server-2025-core.pkrvars.hcl.sample": (
                "D764K-2NDRG-47T6Q-P8T8W-YP6DF", "ServerDatacenter", "Server Core", "2k25", 3, None,
            ),
            "windows-server-2022.pkrvars.hcl.sample": (
                "WX4NM-KYWYW-QJJR4-XV3QB-6VM33", "ServerDatacenter", "Server", "2k22", 4, "20348",
            ),
            "windows-server-2019.pkrvars.hcl.sample": (
                "WMDGN-G9PQG-XVVXX-R3X43-63DFG", "ServerDatacenter", "Server", "2k19", 4, "17763",
            ),
            "windows-11-enterprise.pkrvars.hcl.sample": (
                "NPPR9-FWDCX-D2C8J-H872K-2YT43", "Enterprise", "Client", "w11", 3, None,
            ),
            "windows-10-enterprise-ltsc-2021.pkrvars.hcl.sample": (
                "M7XTQ-FN8P6-TTKYV-9D4CC-J462D", "EnterpriseS", "Client", "w10", 1, "19044",
            ),
            "windows-10-enterprise-ltsc-2019.pkrvars.hcl.sample": (
                "M7XTQ-FN8P6-TTKYV-9D4CC-J462D", "EnterpriseS", "Client", "w10", 1, "17763",
            ),
            "windows-10-enterprise-22h2.pkrvars.hcl.sample": (
                "NPPR9-FWDCX-D2C8J-H872K-2YT43", "Enterprise", "Client", "w10", 3, "19045",
            ),
        }
        self.assertEqual(sorted(path.name for path in IMAGE.glob("*.pkrvars.hcl.sample")), sorted(expected))
        for name, (key, edition, installation, driver, index, build_number) in expected.items():
            sample = read(IMAGE / name)
            self.assertTrue(assignment(sample, "setup_product_key") == f'"{key}"', f"{name}: setup_product_key")
            self.assertEqual(assignment(sample, "windows_edition_id"), f'"{edition}"', name)
            self.assertEqual(assignment(sample, "windows_installation_type"), f'"{installation}"', name)
            self.assertEqual(assignment(sample, "virtio_driver_os"), f'"{driver}"', name)
            self.assertEqual(assignment(sample, "windows_image_index"), str(index), name)
            if build_number is not None:
                self.assertEqual(assignment(sample, "windows_build_number"), f'"{build_number}"', name)

    def test_subscription_samples_map_two_isos_to_three_template_names(self) -> None:
        desktop = read(IMAGE / "windows-server-2025.pkrvars.hcl.sample")
        core = read(IMAGE / "windows-server-2025-core.pkrvars.hcl.sample")
        client = read(IMAGE / "windows-11-enterprise.pkrvars.hcl.sample")
        self.assertEqual(assignment(desktop, "template_name"), '"tmpl-ws2025"')
        self.assertEqual(assignment(core, "template_name"), '"tmpl-ws2025-core"')
        self.assertEqual(assignment(client, "template_name"), '"tmpl-win11"')
        self.assertEqual(assignment(core, "windows_iso_path"), assignment(desktop, "windows_iso_path"))
        self.assertNotEqual(assignment(client, "windows_iso_path"), assignment(desktop, "windows_iso_path"))

    def test_profile_validator_checks_all_three_even_when_core_fails(self) -> None:
        profiles = ["windows-server-2025", "windows-server-2025-core", "windows-11-enterprise"]
        # Run without downloads, private settings or the Packer plugin.
        # The stub rejects unexpected commands and fails the Core validation.
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "host").mkdir()
            (root / "host/validate-profiles.sh").write_text(read(HOST / "validate-profiles.sh"))
            (root / "host/fetch-cloudbase-init.sh").write_text("exit 0\n")
            for sample in ["proxmox.pkrvars.hcl.example", *(f"{p}.pkrvars.hcl.sample" for p in profiles)]:
                (root / sample).write_text(read(IMAGE / sample))
            packer = root / "packer"
            packer.write_text(
                """#!/bin/sh
set -eu
test "$PROXMOX_TOKEN" = 00000000-0000-0000-0000-000000000000
test -z "${PKR_VAR_product_key:-}"
if [ "$1" = init ]; then exit 0; fi
test "$1" = validate
test -r "${2#-var-file=}"
file=${3#-var-file=}
test -r "$file"
basename "$file" .pkrvars.hcl >> checked
case "$file" in *-core.pkrvars.hcl) exit 1 ;; esac
"""
            )
            packer.chmod(0o700)
            env = {
                "PATH": f"{tmp}:{os.environ['PATH']}",
                "TMPDIR": tmp,
                "PROXMOX_TOKEN": "unused",
                "PKR_VAR_product_key": "unused",
            }
            result = subprocess.run(
                ["sh", "host/validate-profiles.sh", "--samples"], cwd=root, env=env, text=True, capture_output=True,
            )
            self.assertEqual(result.returncode, 1)
            self.assertEqual(read(root / "checked").splitlines(), profiles)
            self.assertIn("windows-server-2025-core", result.stderr)
            self.assertFalse((root / "private").exists())
            self.assertFalse(list(root.glob("pwt-validate.*")))

    def test_setup_selects_the_image_and_the_guest_checks_its_installation_type(self) -> None:
        # Both Datacenter images have the same EditionID and setup key. The
        # index selects the image and InstallationType catches a wrong index.
        variable = hcl_block(self.variables, 'variable "windows_installation_type"')
        condition = assignment(variable, "condition")
        self.assertRegex(condition, r"^contains\(\[.*\],\s*var\.windows_installation_type\)$")
        self.assertCountEqual(re.findall(r'"([^"]+)"', condition), ["Server", "Server Core", "Client"])
        answer = hcl_block(self.build, 'local "autounattend"')
        self.assertEqual(assignment(answer, "image_index"), "var.windows_image_index")
        self.assertRegex(self.autounattend, r"<Key>/IMAGE/INDEX</Key>\s*<Value>\$\{image_index\}</Value>")
        settings = hcl_block(self.build, "guest_settings =")
        self.assertEqual(assignment(settings, "InstallationType"), "var.windows_installation_type")
        self.assertEqual(assignment(self.source, '"pwt-build.json"'), "jsonencode(local.guest_settings)")
        assertion = read(SCRIPTS / "Assert-WindowsBuild.ps1")
        self.assertRegex(
            assertion,
            r"if \(\[string\]\$version\.InstallationType -cne \[string\]\$settings\.InstallationType\) \{\s*"
            r"\$failures\.Add\(",
        )
        self.assertRegex(assertion, r"if \(\$failures\.Count -ne 0\) \{\s*throw\b")

    def test_evaluation_profiles_select_the_expected_images(self) -> None:
        expected = {
            "windows-server-2025-eval": ("ServerDatacenterEval", "Server", "2k25", 4, None),
            "windows-server-2022-eval": ("ServerDatacenterEval", "Server", "2k22", 4, "20348"),
            "windows-server-2019-eval": ("ServerDatacenterEval", "Server", "2k19", 4, "17763"),
            "windows-11-enterprise-eval": ("EnterpriseEval", "Client", "w11", 1, None),
        }
        self.assertEqual(
            sorted(path.name for path in IMAGE.glob("*-eval.pkrvars.hcl")),
            sorted(f"{name}.pkrvars.hcl" for name in expected),
        )
        for name, (edition, installation, driver, index, build_number) in expected.items():
            profile = read(IMAGE / f"{name}.pkrvars.hcl")
            self.assertEqual(assignment(profile, "windows_edition_id"), f'"{edition}"', name)
            self.assertEqual(assignment(profile, "windows_installation_type"), f'"{installation}"', name)
            self.assertEqual(assignment(profile, "virtio_driver_os"), f'"{driver}"', name)
            self.assertEqual(assignment(profile, "windows_image_index"), str(index), name)
            if build_number is not None:
                self.assertEqual(assignment(profile, "windows_build_number"), f'"{build_number}"', name)
                self.assertEqual(assignment(profile, "windows_iso_file"), f'"local:iso/{name}.iso"', name)

    def test_build_can_check_the_windows_release_before_sysprep(self) -> None:
        build_number = hcl_block(self.variables, 'variable "windows_build_number"')
        self.assertEqual(assignment(build_number, "type"), "string")
        self.assertEqual(assignment(build_number, "default"), '""')
        self.assertEqual(assignment(self.build, "WindowsBuildNumber"), "var.windows_build_number")
        build_assertion = read(SCRIPTS / "Assert-WindowsBuild.ps1")
        self.assertIn("$settings.PSObject.Properties['WindowsBuildNumber']", build_assertion)
        self.assertRegex(
            build_assertion,
            r"\$null -ne \$expectedBuild -and \$expectedBuild\.Value -and\s+"
            r"\[string\]\$version\.CurrentBuildNumber -cne \[string\]\$expectedBuild\.Value",
        )
        self.assertLess(self.build.index("Assert-WindowsBuild.ps1"), self.build.index("Complete-WindowsTemplate.ps1"))

    @unittest.skipUnless(shutil.which("packer"), "Packer is needed to expand dynamic provisioners")
    def test_packer_expands_one_initial_restart_and_the_configured_rounds(self) -> None:
        # Inspect without user credentials. No plugin, Windows media or VM is needed.
        env = {"PATH": os.environ["PATH"], "HOME": str(pathlib.Path.home()), "CHECKPOINT_DISABLE": "1"}
        for limit in (None, 0, 1, 5, 10):
            with self.subTest(limit=limit):
                args = [] if limit is None else ["-var", f"max_pending_restarts={limit}"]
                result = subprocess.run(
                    ["packer", "inspect", *args, "."], cwd=IMAGE, env=env,
                    text=True, capture_output=True,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                steps = [line.strip() for line in result.stdout.splitlines()]
                count = 3 if limit is None else limit
                self.assertEqual(steps.count("windows-restart"), 1 + count)
                upload = steps.index("file")
                self.assertEqual(steps[upload - 1], "windows-restart")
                self.assertEqual(steps[upload + 1:upload + 2 + count], ["windows-restart"] * count + ["powershell"])

    def test_pending_restart_limit_is_shared_and_flags_are_never_cleared(self) -> None:
        limit = hcl_block(self.variables, 'variable "max_pending_restarts"')
        self.assertEqual(assignment(limit, "type"), "number")
        self.assertEqual(assignment(limit, "default"), "3")
        condition = assignment(limit, "condition")
        self.assertIn("var.max_pending_restarts >= 0", condition)
        self.assertIn("var.max_pending_restarts <= 10", condition)
        self.assertIn("floor(var.max_pending_restarts) == var.max_pending_restarts", condition)
        build = self.build[self.build.index("build {") :]
        rounds = hcl_block(build, 'dynamic "provisioner"')
        self.assertEqual(assignment(rounds, "for_each"), "range(var.max_pending_restarts)")
        self.assertEqual(assignment(rounds, "labels"), '["windows-restart"]')
        self.assertIn("-File ${local.pending_restart_script} -Mode Restart -MaxRestarts ${var.max_pending_restarts}", rounds)
        self.assertEqual(assignment(rounds, "restart_timeout"), '"30m"')
        self.assertLess(build.index('provisioner "windows-restart"'), build.index('provisioner "file"'))
        self.assertLess(build.index('provisioner "file"'), build.index(rounds))
        self.assertLess(build.index(rounds), build.index('script = "${local.root}/scripts/Assert-WindowsBuild.ps1"'))
        self.assertIn("C:\\\\Windows\\\\Temp\\\\pwt-Resolve-PendingRestart.ps1", self.build)
        script = read(SCRIPTS / "Resolve-PendingRestart.ps1")
        for key in ("Component Based Servicing\\RebootPending", "WindowsUpdate\\Auto Update\\RebootRequired"):
            self.assertIn(key, script)
        # Flags are read, never removed or overwritten.
        self.assertNotRegex(script, r"Remove-Item|Remove-ItemProperty|DeleteSubKey|DeleteValue")
        self.assertEqual(script.count("shutdown.exe /r"), 1)
        self.assertLess(script.index("if ($pending.Count -eq 0)"), script.index("$restarts++"))
        self.assertLess(script.index("if ($restarts -ge $MaxRestarts)"), script.index("shutdown.exe /r"))
        assertion = read(SCRIPTS / "Assert-WindowsBuild.ps1")
        self.assertIn("'scripts\\Resolve-PendingRestart.ps1') -Mode Report", assertion)
        self.assertIn("A restart is still pending", assertion)
        # The counter lives in the build record, which every clone deletes.
        self.assertIn("$buildKey = 'HKLM:\\SOFTWARE\\ProxmoxWindowsTemplates\\Build'", script)

    def test_noprompt_iso_only_reads_the_original_and_changes_only_the_boot_entries(self) -> None:
        # host/make-noprompt-iso.sh copies a Windows ISO with efisys_noprompt.bin
        # as its UEFI boot entry (docs/noprompt-iso-test.md). Setup, editions
        # and licensing stay as they are; a missing file stops it unwritten.
        path = HOST / "make-noprompt-iso.sh"
        script = read(path)
        subprocess.run(["sh", "-n", str(path)], check=True)
        self.assertTrue(script.isascii())
        self.assertIn("noprompt=efi/microsoft/boot/efisys_noprompt.bin", script)
        self.assertIn('-e "$noprompt" -no-emul-boot', script)
        self.assertIn("-extract_boot_images", script)
        self.assertNotRegex(script.lower(), r"ei\.cfg|pid\.txt|unattend|bcdedit|hivex")
        self.assertNotRegex(script, r'(>|-outdev|-dev |mv |rm |cp )[^\n]*"\$src"')
        self.assertIn("no UDF", script)
        part_mib = int(re.search(r"^part_mib=(\d+)$", script, re.M).group(1))
        self.assertLess(part_mib * 1024**2, 4 * 1024**3)
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            tools = root / "bin"
            tools.mkdir()
            # Only these commands, so wimlib-imagex is missing even where it is installed.
            for name in ("awk", "cat"):
                (tools / name).symlink_to(shutil.which(name))
            (tools / "7z").write_text('#!/bin/sh\nset -eu\ntest "$1 $2 $3" = "l -slt --"\ncat "$LISTING"\n')
            (tools / "xorriso").write_text("#!/bin/sh\nexit 99\n")
            for name in ("7z", "xorriso"):
                (tools / name).chmod(0o700)
            original = root / "original.iso"
            original.write_bytes(b"ISO")
            original.chmod(0o444)
            listing = root / "listing"
            entry = "Path = {}\nFolder = -\nSize = {}\n\n"

            def run(dest: str) -> subprocess.CompletedProcess[str]:
                return subprocess.run(
                    [shutil.which("sh"), str(path), str(original), str(root / dest)],
                    env={"PATH": str(tools), "LISTING": str(listing)}, text=True, capture_output=True,
                )

            listing.write_text(entry.format("efi/microsoft/boot/efisys.bin", 1474560))
            result = run("new.iso")
            self.assertEqual(result.returncode, 65, result.stderr)
            self.assertIn("has no efi/microsoft/boot/efisys_noprompt.bin", result.stderr)
            listing.write_text(
                entry.format("efi/microsoft/boot/efisys_noprompt.bin", 1474560)
                + entry.format("sources/install.wim", 4 * 1024**3)
            )
            result = run("new.iso")
            self.assertEqual(result.returncode, 69, result.stderr)
            self.assertIn("sudo apt install wimtools", result.stderr)
            (root / "taken.iso").write_bytes(b"")
            self.assertEqual(run("taken.iso").returncode, 73)
            self.assertEqual(original.read_bytes(), b"ISO")
            self.assertEqual(sorted(p.name for p in root.iterdir()), ["bin", "listing", "original.iso", "taken.iso"])

    def test_smart_app_control_is_turned_off_only_when_the_build_asks(self) -> None:
        # Smart App Control holds each new unsigned program until Defender's
        # cloud lookup ends, which stalls clones whose DNS server does not
        # answer (docs/test-status.md). Turning it off removes a protection.
        variable = hcl_block(self.variables, 'variable "disable_smart_app_control"')
        self.assertEqual(assignment(variable, "type"), "bool")
        self.assertEqual(assignment(variable, "default"), "false")
        self.assertEqual(assignment(self.build, "DisableSmartAppControl"), "var.disable_smart_app_control")
        for path in sorted(IMAGE.glob("*.pkrvars.hcl")) + sorted(IMAGE.glob("*.pkrvars.hcl.sample")):
            self.assertNotRegex(read(path), r"(?m)^\s*disable_smart_app_control\s*=", path.name)
        # The value is written once, before Sysprep, and only under the option;
        # an image without it keeps its registry as it is.
        settings = self.complete[self.complete.index("# 2. Template settings") : self.complete.index("# 3. Leftovers")]
        option = settings.index("$settings.PSObject.Properties['DisableSmartAppControl']")
        probe = settings.index("GetValue('VerifiedAndReputablePolicyState', $null)")
        write = settings.index("-Name 'VerifiedAndReputablePolicyState' -Value 0 -Type DWord")
        self.assertLess(option, probe)
        self.assertLess(probe, write)
        self.assertEqual(self.complete.count("-Name 'VerifiedAndReputablePolicyState'"), 1)

    def test_windows_iso_is_on_proxmox_or_uploaded_from_the_packer_host(self) -> None:
        boot = hcl_block(self.source, "boot_iso {")
        self.assertEqual(assignment(boot, "iso_file"), 'var.windows_iso_path == "" ? var.windows_iso_file : null')
        self.assertEqual(assignment(boot, "iso_url"), 'var.windows_iso_path == "" ? null : var.windows_iso_path')
        self.assertEqual(assignment(boot, "iso_checksum"), 'var.windows_iso_path == "" ? null : var.windows_iso_checksum')
        self.assertEqual(assignment(boot, "iso_storage_pool"), 'var.windows_iso_path == "" ? null : var.iso_storage_pool')
        self.assertEqual(assignment(hcl_block(self.variables, 'variable "windows_iso_checksum"'), "default"), '"none"')
        declared = set(re.findall(r'(?m)^variable "([a-z0-9_]+)"', self.variables))
        for path in sorted(IMAGE.glob("*.pkrvars.hcl")) + sorted(IMAGE.glob("*.pkrvars.hcl.sample")):
            names = set(re.findall(r"(?m)^([a-z0-9_]+)\s*=", read(path)))
            self.assertLessEqual(names, declared, path.name)
            self.assertEqual(len({"windows_iso_file", "windows_iso_path"} & names), 1, path.name)

    def test_boot_keys_are_left_out_only_for_a_noprompt_iso(self) -> None:
        # An unmodified Windows ISO starts Setup only after a key press; one made
        # with host/make-noprompt-iso.sh needs none. The samples name unmodified
        # ISOs, so they keep the keys.
        variable = hcl_block(self.variables, 'variable "windows_iso_noprompt"')
        self.assertEqual(assignment(variable, "type"), "bool")
        self.assertEqual(assignment(variable, "default"), "false")
        self.assertEqual(assignment(self.build, "boot_command"), "var.windows_iso_noprompt ? [] : [")
        self.assertEqual(assignment(self.source, "boot_command"), "local.boot_command")
        setting = re.compile(r"(?m)^\s*windows_iso_noprompt\s*=")
        for path in sorted(IMAGE.glob("*.pkrvars.hcl")) + sorted(IMAGE.glob("*.pkrvars.hcl.sample")):
            self.assertFalse(bool(setting.search(read(path))), f"{path.name} sets windows_iso_noprompt")

    @unittest.skipUnless(shutil.which("packer"), "Packer is needed to evaluate the boot keys")
    def test_packer_sends_fifteen_space_presses_unless_the_iso_has_no_prompt(self) -> None:
        # Evaluate without user credentials. No plugin, Windows media or VM is needed.
        env = {"PATH": os.environ["PATH"], "HOME": str(pathlib.Path.home()), "CHECKPOINT_DISABLE": "1"}
        for value, presses in ((None, 15), ("false", 15), ("true", 0)):
            with self.subTest(windows_iso_noprompt=value):
                args = [] if value is None else ["-var", f"windows_iso_noprompt={value}"]
                result = subprocess.run(
                    ["packer", "console", *args, "."], cwd=IMAGE, env=env, text=True, capture_output=True,
                    input='length(regexall("<spacebar>", join("", local.boot_command)))\n',
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), str(presses))

    def test_drives_leave_an_ide_slot_for_the_cloud_init_drive(self) -> None:
        indexes = re.findall(r'type\s*=\s*"sata"\s*\n\s*index\s*=\s*"(\d)"', self.source)
        self.assertEqual(indexes, ["0", "1", "2"])
        self.assertEqual(assignment(self.source, "cloud_init"), "true")
        self.assertEqual(assignment(self.source, "cloud_init_disk_type"), '"ide"')
        self.assertEqual(assignment(self.source, "boot"), '"order=scsi0;sata0"')
        self.assertEqual(
            assignment(self.source, "os"),
            'contains(["2k19", "w10"], var.virtio_driver_os) ? "win10" : "win11"',
        )
        self.assertEqual(assignment(self.source, "qemu_agent"), "true")

    def test_every_file_the_guest_copies_is_shipped(self) -> None:
        names = set(re.findall(r'%SRC%([A-Za-z-]+\.(?:cmd|ps1))', self.setup))
        names |= set(re.findall(r"scripts\\([A-Za-z-]+\.(?:cmd|ps1))", self.complete))
        names |= set(re.findall(r"'([A-Za-z-]+\.ps1)'", self.complete))
        self.assertGreaterEqual(len(names), 5)
        for name in names:
            self.assertTrue((SCRIPTS / name).is_file(), name)
        for name in ("autounattend.xml", "pwt-build.json", "unattend-clone.xml"):
            self.assertIn(f'"{name}"', self.source)

    def test_guest_files_are_ascii_and_batch_files_use_crlf(self) -> None:
        paths = list(SCRIPTS.iterdir()) + list((IMAGE / "answer").iterdir()) + list(IMAGE.glob("*.hcl"))
        paths += list(IMAGE.glob("*.sample"))
        for path in paths + list(HOST.iterdir()):
            data = path.read_bytes()
            self.assertTrue(data.isascii(), path.name)
            if path.suffix == ".cmd":
                self.assertEqual(data.count(b"\n"), data.count(b"\r\n"), path.name)
            if path.suffix == ".sh":
                self.assertNotIn(b"\r", data, path.name)
        attributes = read(ROOT / ".gitattributes")
        self.assertIn("scripts/*.cmd text eol=crlf", attributes)
        self.assertIn("host/*.sh text eol=lf", attributes)

    def test_powershell_syntax_test_covers_the_scripts(self) -> None:
        text = read(ROOT / "tests" / "Test-PowerShellSyntax.ps1")
        self.assertIn("(Join-Path $repoRoot 'scripts')", text)

    def test_clone_contract_names_stay_stable(self) -> None:
        # Configuration tools rely on these names (README.md): they stop and
        # disable cloudbase-init after the first connection.
        self.assertIn("$serviceName = 'cloudbase-init'", self.cloudbase)
        self.assertIn("Set-Service -Name 'cloudbase-init' -StartupType Automatic", self.clone)
        self.assertIn("-LocalPort 5985", self.clone)

    def test_media_hashes_live_in_one_place(self) -> None:
        # The fetch scripts read URL and hash from variables.pkr.hcl, and the
        # README table shows the same values.
        readme = read(IMAGE / "README.md")
        for name, file in (
            ("virtio_iso_sha256", "virtio-win-0.1.302.iso"),
            ("cloudbase_init_msi_sha256", "CloudbaseInitSetup_1_1_9_x64.msi"),
        ):
            value = re.search(r'default\s*=\s*"([0-9a-f]{64})"', hcl_block(self.variables, f'variable "{name}"')).group(1)
            self.assertRegex(readme, rf"\| `{re.escape(file)}` \| `{value}`")
        for name in ("virtio_iso_url", "cloudbase_init_msi_url"):
            self.assertRegex(hcl_block(self.variables, f'variable "{name}"'), r'default\s*=\s*"https://')
        for script in ("fetch-cloudbase-init.sh", "fetch-virtio-win.sh"):
            text = read(HOST / script)
            self.assertIsNone(re.search(r"[0-9a-f]{64}", text), script)
            self.assertIn("packer console \"$@\" \"$image\"", text)
            self.assertIn("'<unknown>'", text)
            subprocess.run(["sh", "-n", str(HOST / script)], check=True)

    def test_cloudbase_init_download_is_checked_before_it_is_kept(self) -> None:
        fetch = read(HOST / "fetch-cloudbase-init.sh")
        self.assertIn("--proto '=https' --proto-redir '=https'", fetch)
        order = [
            'part=$(mktemp "$dir/.cloudbase-init.XXXXXXXX")',
            "trap 'rm -f -- \"$part\"' EXIT",
            'actual=$(sha256sum <"$part" | cut -d \' \' -f 1)',
            'if [ "$actual" != "$expected" ]; then',
            'mv -f -- "$part" "$dest"',
        ]
        positions = [fetch.index(item) for item in order]
        self.assertEqual(positions, sorted(positions))

    def test_virtio_download_runs_on_proxmox_with_the_token_on_stdin(self) -> None:
        fetch = read(HOST / "fetch-virtio-win.sh")
        self.assertIn('"$api/nodes/$node/storage/$storage/download-url"', fetch)
        self.assertIn('--data-urlencode "checksum=$sha256"', fetch)
        self.assertIn("--data-urlencode checksum-algorithm=sha256", fetch)
        self.assertIn("set -- --silent --show-error --max-time 30 --config -", fetch)
        # Every request sends the header through curl's config on stdin.
        header = "printf 'header = \"Authorization: PVEAPIToken=%s=%s\"\\n' \"$token_id\" \"$token\" |"
        self.assertEqual(fetch.count(header), fetch.count('curl "$@"'))
        # The secret appears only there and in the check that it is set.
        self.assertEqual(len(re.findall(r"\$\{?token\b(?!_)", fetch)), fetch.count(header) + 1)
        readme = read(IMAGE / "README.md")
        self.assertIn('pveum role add WindowsTemplateMedia --privs "Sys.AccessNetwork"', readme)
        self.assertIn("--roles WindowsTemplatePacker,WindowsTemplateMedia", readme)


if __name__ == "__main__":
    unittest.main()
