# Vigia do StageMix: roda escondido no PC do REAPER e conserta sozinho os problemas que já aconteceram,
# pra ninguém precisar digitar comando.
#   (sem parâmetro)  fica rodando (tarefa do Windows "StageMix - vigia", criada pelo atualizar.ps1)
#   -Agora           uma passada só, com janelas explicando: é o atalho "Consertar StageMix" da área de trabalho
# O que ele conserta:
#   - site mudo com o REAPER aberto: porta 8080 presa por um programa que o REAPER abriu (escuta, WebView dos Waves)
#   - ponte (igreja_remote.lua) parada: manda o REAPER rodar ela de novo
#   - Wi-Fi caído: liga o rádio se alguém desligou o Wi-Fi no Windows e tenta reconectar na última rede
# Nunca fecha o REAPER sozinho. Só o botão pergunta, e só se ele estiver travado há muito tempo ou fechado.
param([switch]$Agora, [switch]$Teste)   # -Teste (com -Agora): escreve no console em vez de abrir janelas e não fecha nada perguntando
$ErrorActionPreference = "Continue"
$raiz = Split-Path $PSScriptRoot -Parent
$log = Join-Path $raiz "vigia.log"
$estado = Join-Path $raiz "vigia.estado"
$script:feito = @()

function Log($m) {
  if ((Test-Path $log) -and (Get-Item $log).Length -gt 512KB) { Move-Item $log "$log.antigo" -Force }
  Add-Content $log ("{0:dd/MM HH:mm:ss} {1}" -f (Get-Date), $m) -Encoding UTF8
  $script:feito += $m
}
function Pedir($cmd) {   # API web do REAPER; $null = não respondeu
  try { (Invoke-WebRequest "http://127.0.0.1:8080/_/$cmd" -UseBasicParsing -TimeoutSec 4).Content } catch { $null }
}
function Reaper { Get-Process reaper -ErrorAction SilentlyContinue | Select-Object -First 1 }
function Seq($chan) {   # contador da ponte: "Z|status|taxa|seq" sobe 10x por segundo enquanto ela roda
  if ($chan -match 'Z\|[^|]*\|[^|]*\|(\d+)') { [long]$Matches[1] } else { $null }
}
function Pergunta($texto) {
  if ($Teste) { Write-Output "[PERGUNTA, respondida Não] $texto"; return $false }
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.MessageBox]::Show($texto, "Consertar StageMix", "YesNo", "Question") -eq "Yes"
}
function Aviso($texto, $icone = "Information") {
  if ($Teste) { Write-Output "[AVISO] $texto"; return }
  Add-Type -AssemblyName System.Windows.Forms
  [void][System.Windows.Forms.MessageBox]::Show($texto, "Consertar StageMix", "OK", $icone)
}

# --- porta 8080 presa ---
# Programa aberto pelo REAPER herda a porta do servidor web. Se aquele REAPER fechou, a porta fica com o programa
# e o REAPER novo sobe "por cima" sem ninguém responder (13/12/2026). Fecha só programas nossos ou órfãos do REAPER.
function ConsertarPorta($r, [switch]$perguntar) {
  $vivos = @{}; Get-Process | ForEach-Object { $vivos[$_.Id] = $_.ProcessName }
  $procs = Get-CimInstance Win32_Process
  $alvos = $procs | Where-Object {
    ($_.Name -eq "pythonw.exe" -or $_.Name -eq "python.exe") -and $_.CommandLine -match "stagemix_audio" -or
    ($_.Name -eq "msedgewebview2.exe" -and $_.CommandLine -match "webview-exe-name=reaper\.exe" -and $_.CommandLine -notmatch "--type=" -and $vivos[[int]$_.ParentProcessId] -ne "reaper")
  }
  foreach ($p in $alvos) {
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    Log "Site mudo: fechei $($p.Name) ($($p.ProcessId)) que podia estar prendendo a porta 8080."
  }
  # outro programa (que não é nosso) na porta: não fecha sem perguntar
  $donos = Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique
  foreach ($id in $donos) {
    if ($r -and $id -eq $r.Id) { continue }
    $nome = $vivos[[int]$id]
    if (-not $nome) { continue }   # dono já morreu: fechar os herdeiros acima resolve
    if ($perguntar -and (Pergunta "O programa '$nome' está usando a porta do site (8080) e o celular não consegue entrar.`n`nFechar esse programa?")) {
      Stop-Process -Id $id -Force -ErrorAction SilentlyContinue; Log "Fechei '$nome' que ocupava a porta 8080 (autorizado no botão)."
    } else { Log "A porta 8080 está com o programa '$nome' (não fechei)." }
  }
}

# --- ponte parada ---
function ConsertarPonte {
  $kb = Join-Path $env:APPDATA "REAPER\reaper-kb.ini"
  $linha = if (Test-Path $kb) { Select-String -Path $kb -Pattern 'IgrejaRemote/igreja_remote\.lua' | Select-Object -First 1 }
  if ($linha -and $linha.Line -match '^SCR \d+ \d+ (\S+)') {
    $null = Pedir ("_" + $Matches[1])
    Log "Ponte parada: mandei o REAPER rodar o igreja_remote.lua de novo."
  } else { Log "Ponte parada e a ação dela não está na lista do REAPER (ela volta quando o REAPER reabrir)." }
}

# --- Wi-Fi ---
# Wi-Fi desligado no Windows (botão do Wi-Fi ou modo avião): o rádio fica "software Desativado" e o
# "netsh wlan connect" não faz nada (20/12/2026). Liga o rádio pela API de rádios do Windows (só no PowerShell 5).
function LigarRadioWifi {
  try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    $esperar = { param($op, [Type]$t) $task = $asTask.MakeGenericMethod($t).Invoke($null, @($op)); $null = $task.Wait(10000); $task.Result }
    $null = [Windows.Devices.Radios.Radio, Windows.System.Devices, ContentType = WindowsRuntime]
    $null = & $esperar ([Windows.Devices.Radios.Radio]::RequestAccessAsync()) ([Windows.Devices.Radios.RadioAccessStatus])
    $radios = & $esperar ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])
    $wifi = $radios | Where-Object { $_.Kind -eq 'WiFi' } | Select-Object -First 1
    if (-not $wifi) { return $false }
    $res = & $esperar ($wifi.SetStateAsync('On')) ([Windows.Devices.Radios.RadioAccessStatus])
    return "$res" -eq 'Allowed'
  } catch { return $false }
}
function CuidarWifi {
  $sai = netsh wlan show interfaces
  if ($sai | Select-String -Pattern '^\s+software\s+(Desativado|Off)\s*$') {
    if (LigarRadioWifi) {
      Log "Wi-Fi estava desligado no Windows: liguei de novo."
      Start-Sleep 10   # o Windows reconecta sozinho na rede conhecida
      $sai = netsh wlan show interfaces
    } else { Log "Wi-Fi está desligado no Windows e não consegui ligar (ligue no ícone do Wi-Fi, perto do relógio)." }
  }
  $conectado = $sai | Select-String -Pattern '^\s+(Estado|State)\s+:\s+(conectado|connected)\s*$'
  $perfil = ($sai | Select-String -Pattern '^\s+(Perfil|Profile)\s+:\s+(.+?)\s*$' | Select-Object -First 1)
  if ($conectado -and $perfil) { Set-Content $estado $perfil.Matches[0].Groups[2].Value -Encoding UTF8; return $true }
  if (-not ($sai | Select-String -Pattern '^\s+(Nome|Name)\s+:')) { return $true }   # PC sem Wi-Fi (cabo): nada a fazer
  $rede = if (Test-Path $estado) { (Get-Content $estado -Encoding UTF8 | Select-Object -First 1).Trim() }
  if ($rede) { netsh wlan connect name="$rede" | Out-Null; Log "Wi-Fi caído: pedi pra reconectar na rede '$rede'." }
  return $false
}

# --- som falhando com o REAPER em segundo plano ---
# Notebook no Windows 11: programa fora da frente perde prioridade e entra no "modo de eficiência" (EcoQoS),
# e o Windows ignora o pedido de timer fino dele. O áudio do REAPER engasga (20/12/2026). Uma vez por REAPER aberto:
# prioridade Alta e sem economia de energia. Não precisa de administrador.
function AcelerarReaper($r) {
  if (-not $r -or $script:acelerado -eq $r.Id) { return }
  try {
    if ($r.PriorityClass -ne "High") { $r.PriorityClass = "High" }
    if (-not ("StageMix.Energia" -as [type])) {
      Add-Type -Namespace StageMix -Name Energia -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint acesso, bool herda, int pid);
[DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetProcessInformation(IntPtr h, int classe, int[] info, int tam);
[DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
'@
    }
    $h = [StageMix.Energia]::OpenProcess(0x0200, $false, $r.Id)   # PROCESS_SET_INFORMATION
    # ProcessPowerThrottling (4): versão 1; controla EXECUTION_SPEED (1) e IGNORE_TIMER_RESOLUTION (4); estado 0 = desligado
    $ok = $h -ne [IntPtr]::Zero -and [StageMix.Energia]::SetProcessInformation($h, 4, [int[]](1, 5, 0), 12)
    if ($h -ne [IntPtr]::Zero) { [void][StageMix.Energia]::CloseHandle($h) }
    $script:acelerado = $r.Id
    Log ("REAPER ({0}): prioridade Alta{1}." -f $r.Id, $(if ($ok) { " e sem modo de eficiência" } else { " (modo de eficiência: o Windows não deixou)" }))
  } catch { Log "Não consegui dar prioridade ao REAPER: $($_.Exception.Message)" }
}

# Modo de energia "Melhor desempenho" do Windows 11. O Windows guarda um pra tomada e outro pra bateria e o
# comando só vale pra fonte atual, por isso o vigia repete a cada minuto (pega a tomada quando ligarem).
function ModoDesempenho {
  powercfg /overlaysetactive ded574b5-45a0-4f42-8737-46345c09c238 2>$null | Out-Null
}

function Endereco {
  $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.PrefixOrigin -eq "Dhcp" -or $_.PrefixOrigin -eq "Manual" } | Where-Object { $_.IPAddress -notlike "169.254.*" -and $_.IPAddress -ne "127.0.0.1" } | Select-Object -First 1
  if ($ip) { "http://$($ip.IPAddress):8080/stagemix.html" } else { "(PC sem rede)" }
}

# ================= botão "Consertar StageMix": uma passada, explicando =================
if ($Agora) {
  $wifi = CuidarWifi
  $r = Reaper
  if (-not $r) {
    if (Pergunta "O REAPER está fechado, por isso o site não funciona.`n`nAbrir o REAPER agora? (leva cerca de 1 minuto pra ficar pronto; não feche se aparecer 'Não está respondendo')") {
      $exe = "C:\Program Files\REAPER (x64)\reaper.exe"
      if (-not (Test-Path $exe)) { $exe = "reaper.exe" }
      Start-Process $exe; Log "REAPER aberto pelo botão."
      Aviso "Abrindo o REAPER. Espere cerca de 1 minuto e abra o site no celular:`n`n$(Endereco)"
    }
    exit
  }
  $idade = (Get-Date) - $r.StartTime
  if (-not $r.Responding) {
    Start-Sleep 5; $r = Reaper
    if ($r -and -not $r.Responding) {
      if ($idade.TotalMinutes -lt 4) { Aviso "O REAPER ainda está abrindo o projeto (aberto há $([int]$idade.TotalSeconds) s). Isso leva cerca de 1 minuto.`n`nNão feche o REAPER. Espere e tente o site de novo."; exit }
      if (Pergunta "O REAPER está travado ('Não está respondendo') e aberto há $([int]$idade.TotalMinutes) min.`n`nFechar e abrir de novo? Mudanças não salvas no projeto se perdem.") {
        $exe = $r.Path; Stop-Process -Id $r.Id -Force; Start-Sleep 3; Start-Process $exe; Log "REAPER travado: fechado e reaberto pelo botão."
        Aviso "Reabrindo o REAPER. Espere cerca de 1 minuto e abra o site no celular:`n`n$(Endereco)"
      }
      exit
    }
  }
  # REAPER aberto e respondendo: site e ponte
  AcelerarReaper $r; ModoDesempenho
  if ($null -eq (Pedir "GET/EXTSTATE/IGREJA/owner")) {
    ConsertarPorta $r -perguntar
    Start-Sleep 2
  }
  $c1 = Seq (Pedir "GET/EXTSTATE/IGREJA/chan"); Start-Sleep 2; $c2 = Seq (Pedir "GET/EXTSTATE/IGREJA/chan")
  if ($null -eq $c2 -or $c1 -eq $c2) { ConsertarPonte; Start-Sleep 4; $c2 = Seq (Pedir "GET/EXTSTATE/IGREJA/chan") }
  $site = $null -ne (Pedir "GET/EXTSTATE/IGREJA/owner")
  $c3 = Seq (Pedir "GET/EXTSTATE/IGREJA/chan")
  $ponte = $null -ne $c3 -and $c3 -ne $c2
  $msg = if ($site -and $ponte) { "Tudo certo. O site está no ar:`n`n$(Endereco)" }
         elseif ($site) { "O site está no ar, mas a ponte dos plugins não voltou. Feche e abra o REAPER quando não estiver no meio do culto.`n`n$(Endereco)" }
         else { "O site ainda não responde. Feche e abra o REAPER (quando não estiver no meio do culto). Se continuar, chame quem cuida do sistema." }
  if (-not $wifi) { $msg += "`n`nO Wi-Fi deste PC está desconectado: confira o roteador." }
  if ($script:feito.Count) { $msg += "`n`nO que eu fiz:`n- " + ($script:feito -join "`n- ") }
  Aviso $msg $(if ($site -and $ponte) { "Information" } else { "Warning" })
  exit
}

# ================= vigia contínuo =================
$mtx = New-Object System.Threading.Mutex($false, "Local\StageMixVigia")
if (-not $mtx.WaitOne(0)) { exit }   # já tem um rodando
$ultEnergia = [datetime]::MinValue
$falhasSite = 0; $paradas = 0; $ultimaSeq = $null; $ultPorta = [datetime]::MinValue; $ultPonte = [datetime]::MinValue; $ultWifi = [datetime]::MinValue
Log "Vigia ligado."
while ($true) {
  try {
    if (((Get-Date) - $ultWifi).TotalSeconds -ge 60) { if (-not (CuidarWifi)) { $ultWifi = Get-Date } }
    if (((Get-Date) - $ultEnergia).TotalSeconds -ge 60) { ModoDesempenho; $ultEnergia = Get-Date }
    $r = Reaper
    AcelerarReaper $r
    # só mexe com o REAPER aberto há 3 min (abrir o projeto trava ~1 min) e respondendo
    if ($r -and $r.Responding -and ((Get-Date) - $r.StartTime).TotalSeconds -gt 180) {
      $chan = Pedir "GET/EXTSTATE/IGREJA/chan"
      if ($null -eq $chan) {
        $falhasSite++; $ultimaSeq = $null; $paradas = 0
        if ($falhasSite -ge 2 -and ((Get-Date) - $ultPorta).TotalSeconds -ge 60) { ConsertarPorta $r; $ultPorta = Get-Date; $falhasSite = 0 }
      } else {
        $falhasSite = 0
        $s = Seq $chan
        if ($null -eq $s -or $s -eq $ultimaSeq) { $paradas++ } else { $paradas = 0 }
        $ultimaSeq = $s
        if ($paradas -ge 2 -and ((Get-Date) - $ultPonte).TotalSeconds -ge 120) { ConsertarPonte; $ultPonte = Get-Date; $paradas = 0 }
      }
    } else { $falhasSite = 0; $paradas = 0; $ultimaSeq = $null }
  } catch { Log "Erro no vigia: $($_.Exception.Message)" }
  Start-Sleep 15
}
