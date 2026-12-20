#Requires -Version 5.1
# Parses (never runs) the PowerShell of this repository with the Windows
# PowerShell 5.1 parser, the version the guest runs: the guest scripts and the
# tests.

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$sourceRoots = @(
    (Join-Path $repoRoot 'scripts'),
    (Join-Path $repoRoot 'tests')
)

# powershell.exe -File leaves $PSScriptRoot empty while Windows PowerShell 5.1
# evaluates parameter defaults, so the script location belongs in the body.
function Get-ScriptLocationDefault {
    param([Management.Automation.Language.ScriptBlockAst]$Ast)

    if ($null -eq $Ast.ParamBlock) { return }
    foreach ($parameter in $Ast.ParamBlock.Parameters) {
        if ($null -eq $parameter.DefaultValue) { continue }
        $uses = @($parameter.DefaultValue.FindAll({
            param($node)
            $node -is [Management.Automation.Language.VariableExpressionAst] -and
                $node.VariablePath.UserPath -in @('PSScriptRoot', 'PSCommandPath', 'MyInvocation')
        }, $true))
        if ($uses.Count -ne 0) {
            "$($parameter.Extent.StartLineNumber): the default of $($parameter.Name) uses the script location, which powershell.exe -File leaves empty"
        }
    }
}

$failures = [Collections.Generic.List[string]]::new()
$sourceCount = 0

foreach ($root in $sourceRoots) {
    $files = @(
        Get-ChildItem -LiteralPath $root -Recurse -File |
            Where-Object { $_.Extension -in @('.ps1', '.psm1', '.psd1') }
    )
    foreach ($file in $files) {
        $tokens = $null
        $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile(
            $file.FullName,
            [ref]$tokens,
            [ref]$errors
        )
        $sourceCount++
        foreach ($parseError in @($errors)) {
            $failures.Add(
                "$($file.FullName):$($parseError.Extent.StartLineNumber): $($parseError.Message)"
            )
        }
        foreach ($problem in @(Get-ScriptLocationDefault -Ast $ast)) {
            $failures.Add("$($file.FullName):$problem")
        }
    }
}

if ($failures.Count -ne 0) {
    throw ($failures -join [Environment]::NewLine)
}

[pscustomobject]@{
    Status = 'OK'
    PowerShellSourceCount = $sourceCount
    ParserVersion = [string]$PSVersionTable.PSVersion
}
