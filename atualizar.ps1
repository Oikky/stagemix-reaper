# Baixa a versão nova do GitHub e publica no REAPER deste PC (página, ponte, analisador, áudio)
# e deixa o Claude daqui com o mesmo CLAUDE.md, RTK.md e memória do projeto.
#   .\atualizar.ps1            atualiza agora (só publica se veio coisa nova)
#   .\atualizar.ps1 -Agendar   publica agora e cria a tarefa do Windows que repete a cada 15 min
param([switch]$Agendar, [switch]$Forcar)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$log = Join-Path $PSScriptRoot "atualizar.log"
function Log($m) { $l = "{0:dd/MM HH:mm:ss} {1}" -f (Get-Date), $m; Write-Output $l; Add-Content $log $l -Encoding UTF8 }

$tarefa = "StageMix - atualizar do GitHub"
# roda sem janela nenhuma: o conhost --headless não abre console (o -WindowStyle Hidden sozinho ainda pisca a tela)
function Agendar-Tarefa {
  $args_ps = "--headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  $acao = New-ScheduledTaskAction -Execute "conhost.exe" -Argument $args_ps
  $quando = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 15)
  $cfg = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
  Register-ScheduledTask -TaskName $tarefa -Action $acao -Trigger $quando -Settings $cfg -Force | Out-Null
}
# tarefa antiga (powershell direto, piscava uma janela): troca sozinha pela versão sem janela
$atual = Get-ScheduledTask -TaskName $tarefa -ErrorAction SilentlyContinue
if ($atual -and $atual.Actions[0].Execute -ne "conhost.exe") { Agendar-Tarefa; Log "Tarefa trocada pela versão sem janela." }

# Vigia (dev\vigia.ps1): conserta sozinho porta 8080 presa, ponte parada e Wi-Fi caído. Roda o tempo todo, sem janela;
# a tarefa religa ele no login e a cada 5 min se tiver caído. E o atalho "Consertar StageMix" na área de trabalho.
function Preparar-Vigia {
  $vig = Join-Path $PSScriptRoot "dev\vigia.ps1"
  if (-not (Test-Path $vig)) { return }
  $nome = "StageMix - vigia"
  $args_v = "--headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$vig`""
  $t = Get-ScheduledTask -TaskName $nome -ErrorAction SilentlyContinue
  if (-not $t -or $t.Actions[0].Arguments -ne $args_v) {
    $acao = New-ScheduledTaskAction -Execute "conhost.exe" -Argument $args_v
    $gatilhos = @((New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"),
                  (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)))
    $cfg = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $nome -Action $acao -Trigger $gatilhos -Settings $cfg -Force | Out-Null
    Log "Tarefa do vigia criada/atualizada."
    $t = Get-ScheduledTask -TaskName $nome
  }
  if ($t.State -ne "Running") { Start-ScheduledTask -TaskName $nome }
  $lnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "Consertar StageMix.lnk"
  if (-not (Test-Path $lnk)) {
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = "$env:SystemRoot\System32\conhost.exe"
    $sc.Arguments = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$vig`" -Agora"
    $sc.WorkingDirectory = $PSScriptRoot
    $ico = "C:\Program Files\REAPER (x64)\reaper.exe"
    $sc.IconLocation = if (Test-Path $ico) { "$ico,0" } else { "$env:SystemRoot\System32\shell32.dll,22" }
    $sc.Description = "Se o site do celular não funciona: confere e conserta o REAPER, a ponte e a rede"
    $sc.Save()
    Log "Atalho 'Consertar StageMix' criado na área de trabalho."
  }
}
try { Preparar-Vigia } catch { Log "Não consegui preparar o vigia: $($_.Exception.Message)" }

$antes = git rev-parse HEAD
$ErrorActionPreference = "Continue"   # no PowerShell 5, o stderr do git com 2>&1 viraria erro fatal
$saida = git pull --ff-only --quiet 2>&1
$falhou = $LASTEXITCODE
if ($falhou) {
  $msg = ($saida | Out-String).Trim() -replace '\s+', ' '
  if ($msg -match 'resolve host|Could not resolve|unable to access|timed out|Connection') {
    Log "git pull falhou (sem internet agora; tenta de novo em 15 min): $msg"; exit 1
  }
  # mudança local ou commit feito aqui: guarda a mudança (git stash list) e atualiza por cima, sem precisar de ninguém
  git stash push --include-untracked --quiet -m ("atualizar automático {0:dd/MM HH:mm}" -f (Get-Date)) 2>&1 | Out-Null
  $guardou = -not $LASTEXITCODE -and (git stash list | Select-Object -First 1) -match "atualizar automático"
  $saida = git pull --rebase --quiet 2>&1
  if ($LASTEXITCODE) {
    git rebase --abort 2>&1 | Out-Null
    Log ("git pull falhou e não consegui destravar sozinho: " + (($saida | Out-String).Trim() -replace '\s+', ' ')); exit 1
  }
  if ($guardou) { Log "Tinha mudança local neste PC (motivo do travamento): guardei no git stash e atualizei." }
  if ((git status -sb | Select-Object -First 1) -match "ahead") { git push --quiet 2>&1 | Out-Null; Log "Tinha commit feito neste PC: enviei pro GitHub." }
}
$ErrorActionPreference = "Stop"
$depois = git rev-parse HEAD
if ($antes -eq $depois -and -not ($Agendar -or $Forcar)) { exit 0 }   # nada novo: não mexe no REAPER

& (Join-Path $PSScriptRoot "dev\publicar.ps1") | Out-Null

# presets dos plugins e o preset do culto. O .RPP vai pra Documentos\StageMix; se o de lá foi salvo com
# mudanças feitas neste PC, não sobrescreve: a versão do GitHub chega com outro nome.
$pr = Join-Path $PSScriptRoot "preset"
if (Test-Path "$pr\fx-presets") { Copy-Item "$pr\fx-presets\*.ini" (Join-Path $env:APPDATA "REAPER\presets") -Force }
$rpp = Join-Path $pr "START APRISCO CHURCH.RPP"
if (Test-Path $rpp) {
  $pasta = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "StageMix"
  New-Item -ItemType Directory -Force $pasta | Out-Null
  $dst = Join-Path $pasta "START APRISCO CHURCH.RPP"
  $marca = Join-Path $PSScriptRoot "preset\.ultimo-rpp"   # hash do último .RPP copiado
  $novo = (Get-FileHash $rpp).Hash
  $ultimo = if (Test-Path $marca) { Get-Content $marca } else { "" }
  if ($novo -ne $ultimo) {
    if ((Test-Path $dst) -and (Get-FileHash $dst).Hash -ne $ultimo) {
      $dst = Join-Path $pasta ("START APRISCO CHURCH (GitHub {0:dd-MM HHmm}).RPP" -f (Get-Date))
      Log "O preset de Documentos\StageMix foi mudado aqui; a versão do GitHub ficou em $dst"
    }
    Copy-Item $rpp $dst -Force
    if ($dst -like "*\START APRISCO CHURCH.RPP") { Set-Content $marca $novo }
  }
}

# ponte liga sozinha quando o REAPER abre
$startup = Join-Path $env:APPDATA "REAPER\Scripts\__startup.lua"
$linha = 'dofile(reaper.GetResourcePath() .. "/Scripts/IgrejaRemote/igreja_remote.lua") -- Igreja Remote (página igreja.html)'
if (-not (Test-Path $startup) -or -not (Select-String -Path $startup -SimpleMatch "IgrejaRemote/igreja_remote.lua" -Quiet)) { Add-Content $startup $linha }

# Claude: mesmas instruções globais e a memória do projeto (a do outro PC fica num .bak na primeira vez)
$cl = Join-Path $env:USERPROFILE ".claude"
$mem = Join-Path $cl ("projects\" + ($PSScriptRoot -replace '[:\\ ]', '-') + "\memory")
New-Item -ItemType Directory -Force $mem | Out-Null
foreach ($f in "CLAUDE.md", "RTK.md") {
  $dst = Join-Path $cl $f
  if ((Test-Path $dst) -and -not (Test-Path "$dst.antes-stagemix.bak")) { Copy-Item $dst "$dst.antes-stagemix.bak" }
  Copy-Item (Join-Path $PSScriptRoot "claude\$f") $dst -Force
}
Copy-Item (Join-Path $PSScriptRoot "claude\memory\*.md") $mem -Force

Log ("Publicado " + (git log -1 --format="%h %s"))

if ($Agendar) {
  Agendar-Tarefa
  Log "Tarefa agendada: confere o GitHub a cada 15 min."
}
