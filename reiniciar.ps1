# Reinicia o launcher e os bots KF que estavam ligados, um a cada $Intervalo segundos.
# Chamado pelo REINICIAR.bat (tarefa KFBot_RestartSemanal). Log: reiniciar.log
# So encerra processos desta pasta: outros programas Python do PC nao sao tocados.
# (somente ASCII: o PowerShell 5.1 le arquivo sem BOM como ANSI)
param([string]$Base = $PSScriptRoot, [int]$Port = 8764, [int]$Intervalo = 45, [switch]$SemTunel)

$api = "http://127.0.0.1:$Port"
function Write-Log($m) {
    $l = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
    Write-Host $l
    $l | Out-File (Join-Path $Base 'reiniciar.log') -Append -Encoding utf8
}
function Invoke-Api($rota, $corpo) {
    $b = [Text.Encoding]::UTF8.GetBytes(($corpo | ConvertTo-Json -Compress))
    Invoke-RestMethod "$api$rota" -Method Post -Body $b -ContentType 'application/json; charset=utf-8' -TimeoutSec 30
}
function Get-DonoPorta {
    (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1).OwningProcess
}
function Get-Bots {
    foreach ($p in Get-CimInstance Win32_Process -Filter "Name like 'python%'") {
        if ($p.CommandLine -notmatch '(bot_bg|bot)\.py"?\s+--workdir\s+"?([^"]+)') { continue }
        $script = $Matches[1]; $dir = $Matches[2].Trim().TrimEnd('\')
        if (-not [IO.Path]::IsPathRooted($dir)) { $dir = Join-Path $Base $dir }
        if ((Split-Path $dir -Parent) -ne (Join-Path $Base 'profiles')) { continue }
        [pscustomobject]@{ Id = $p.ProcessId; Nome = (Split-Path $dir -Leaf); BG = ($script -eq 'bot_bg') }
    }
}

# 1. Quem esta ligado (mais quem ainda espera na fila escalonada do launcher)
$bots  = @(Get-Bots)
$nomes = @($bots | Where-Object { -not $_.BG } | ForEach-Object { $_.Nome })
$bgs   = @($bots | Where-Object { $_.BG } | ForEach-Object { $_.Nome } | Sort-Object -Unique)
try {
    $perfis = Invoke-RestMethod "$api/api/profiles" -TimeoutSec 15
    $nomes += @($perfis | Where-Object { $_._running -or $_._na_fila } | ForEach-Object { $_._name })
    Invoke-Api '/api/start_all_cancel' @{} | Out-Null
} catch { Write-Log 'Launcher nao respondeu - usando so a lista de processos' }
$nomes = @($nomes | Sort-Object -Unique)
Write-Log "Ligados: $($nomes.Count) bots, $($bgs.Count) BG"

# 2. Encerra o launcher primeiro (pra nao religar nada) e depois os bots
$dono = Get-DonoPorta
if ($dono) {
    $cmd = (Get-CimInstance Win32_Process -Filter "ProcessId=$dono").CommandLine
    if ($cmd -notlike '*launcher.py*') { Write-Log "ERRO: porta $Port usada por outro programa (PID $dono) - nada foi encerrado"; exit 1 }
    Stop-Process -Id $dono -Force -ErrorAction SilentlyContinue
}
Get-Bots | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2
$sobrou = @(Get-Bots).Count
if ($sobrou -or (Get-DonoPorta)) { Write-Log "ERRO: $sobrou bot(s) ou o launcher nao encerraram - abortado pra nao duplicar"; exit 1 }

# 3. Tunel do launcher (so o "tunnel run kfbot"; os outros cloudflared ficam como estao)
if (-not $SemTunel -and (Test-Path "$Base\cloudflared.exe")) {
    Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" |
        Where-Object { $_.CommandLine -like '*tunnel run kfbot*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Process "$Base\cloudflared.exe" -ArgumentList 'tunnel run kfbot' -WorkingDirectory $Base -WindowStyle Hidden
}

# 4. Launcher novo
$env:KF_NO_BROWSER = '1'
Start-Process python -ArgumentList 'launcher.py' -WorkingDirectory $Base -WindowStyle Hidden
for ($i = 0; $i -lt 60 -and -not (Get-DonoPorta); $i++) { Start-Sleep -Seconds 1 }
if (-not (Get-DonoPorta)) { Write-Log 'ERRO: launcher nao respondeu em 60s'; exit 1 }
Write-Log 'Launcher no ar'

# 5. Religa so quem estava ligado, um por vez, esperando se o IP estiver bloqueado
function Wait-Ip {
    while ($true) {
        try { $ate = [double](Get-Content "$env:TEMP\kfbot_ip_block.json" -Raw -ErrorAction Stop | ConvertFrom-Json).ate } catch { return }
        if ($ate -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) { return }
        Start-Sleep -Seconds 5
    }
}
$fila = @($nomes | ForEach-Object { @{ n = $_; bg = $false } }) + @($bgs | ForEach-Object { @{ n = $_; bg = $true } })
for ($i = 0; $i -lt $fila.Count; $i++) {
    $f = $fila[$i]
    Wait-Ip
    try {
        if ($f.bg) { $r = Invoke-Api "/api/bg/start/$([Uri]::EscapeDataString($f.n))" @{} }
        else       { $r = Invoke-Api '/api/start' @{ name = $f.n } }
        $res = if ($r.ok) { 'ok' } else { "AVISO: $($r.error)" }
    } catch { $res = "ERRO: $($_.Exception.Message)" }
    Write-Log "$($i + 1)/$($fila.Count) $($f.n)$(if ($f.bg) { ' (BG)' }): $res"
    if ($i -lt $fila.Count - 1) { Start-Sleep -Seconds $Intervalo }
}
Write-Log 'Reinicio completo'
