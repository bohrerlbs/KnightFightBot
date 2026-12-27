# Registra a tarefa KFBot_AutoStart (roda no boot, mesmo sem login). Precisa de administrador.
# Remover: Unregister-ScheduledTask KFBot_AutoStart
$ErrorActionPreference = 'Stop'
$b = $PSScriptRoot
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}
try {
    $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$b\autostart.ps1`"" -WorkingDirectory $b
    $t = New-ScheduledTaskTrigger -AtStartup
    $t.Delay = 'PT1M'
    # S4U = roda sem ninguem logado e sem guardar senha
    $p = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType S4U -RunLevel Limited
    $s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -Priority 5
    Register-ScheduledTask -TaskName 'KFBot_AutoStart' -Action $a -Trigger $t -Principal $p -Settings $s -Force -Description 'Liga o launcher e os bots KnightFight (fila escalonada) quando o PC liga, mesmo sem login' | Out-Null
    Write-Host 'Tarefa KFBot_AutoStart instalada. Testando...'
    Start-ScheduledTask 'KFBot_AutoStart'
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1
        if ((Get-ScheduledTask 'KFBot_AutoStart').State -ne 'Running') { break }
    }
    Get-Content "$b\autostart.log" -Tail 4
} catch { Write-Host "FALHOU: $($_.Exception.Message)" -ForegroundColor Red }
Read-Host 'Enter para fechar'
