# Liga o launcher e todos os perfis (fila escalonada) no boot do Windows.
# Chamado pela tarefa agendada "KFBot_AutoStart". Log: autostart.log
# (somente ASCII: o PowerShell 5.1 le arquivo sem BOM como ANSI)
param([string]$Base = $PSScriptRoot, [int]$Port = 8764)

$log = Join-Path $Base 'autostart.log'
function Write-Log($m) {
    "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" | Out-File $log -Append -Encoding utf8
}
function Test-Tcp($h, $p) {
    $c = New-Object Net.Sockets.TcpClient
    try { return ($c.ConnectAsync($h, $p).Wait(3000) -and $c.Connected) }
    catch { return $false } finally { $c.Close() }
}

Write-Log "Inicio (usuario $env:USERNAME, TEMP $env:TEMP)"

# Depois de uma queda de luz o roteador demora mais que o PC. moonid.net nao e o host do jogo,
# entao este teste nao conta pro limite do WAF.
$avisou = $false
while (-not (Test-Tcp 'moonid.net' 443)) {
    if (-not $avisou) { Write-Log 'Sem internet - aguardando'; $avisou = $true }
    Start-Sleep -Seconds 15
}
Write-Log 'Internet OK'

if (Test-Tcp '127.0.0.1' $Port) {
    Write-Log 'Launcher ja estava aberto'
} else {
    # Launcher novo nao enxerga bots ja abertos: ligar de novo duplicaria os processos
    $soltos = Get-CimInstance Win32_Process -Filter "Name like 'python%'" |
        Where-Object { $_.CommandLine -like "*$Base\bot.py*" }
    if ($soltos) { Write-Log "Ha $(@($soltos).Count) bot(s) rodando sem launcher - abortado"; exit 1 }
    $env:KF_NO_BROWSER = '1'
    $p = Start-Process python -ArgumentList 'launcher.py' -WorkingDirectory $Base -WindowStyle Hidden -PassThru
    Write-Log "Launcher iniciado (PID $($p.Id))"
    $ok = $false
    for ($i = 0; $i -lt 60 -and -not $ok; $i++) {
        Start-Sleep -Seconds 1
        $ok = Test-Tcp '127.0.0.1' $Port
    }
    if (-not $ok) { Write-Log 'ERRO: launcher nao respondeu em 60s'; exit 1 }
}

try {
    $r = Invoke-RestMethod "http://127.0.0.1:$Port/api/start_all" -Method Post -Body '{}' -ContentType 'application/json' -TimeoutSec 30
    if ($r.ok) { Write-Log "Fila escalonada: $($r.total) perfis, 1 a cada $($r.intervalo)s" }
    else { Write-Log "start_all: $($r.error)" }
} catch { Write-Log "ERRO start_all: $($_.Exception.Message)"; exit 1 }
