# Baixa a versão nova do GitHub e publica no REAPER deste PC (página, ponte, analisador, áudio)
# e deixa o Claude daqui com o mesmo CLAUDE.md, RTK.md e memória do projeto.
#   .\atualizar.ps1            atualiza agora (só publica se veio coisa nova)
#   .\atualizar.ps1 -Agendar   publica agora e cria a tarefa do Windows que repete a cada 15 min
param([switch]$Agendar, [switch]$Forcar)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$log = Join-Path $PSScriptRoot "atualizar.log"
function Log($m) { $l = "{0:dd/MM HH:mm:ss} {1}" -f (Get-Date), $m; Write-Output $l; Add-Content $log $l }

$antes = git rev-parse HEAD
git pull --ff-only --quiet
if ($LASTEXITCODE) { Log "git pull falhou (mudança local neste PC?). Nada publicado."; exit 1 }
$depois = git rev-parse HEAD
if ($antes -eq $depois -and -not ($Agendar -or $Forcar)) { exit 0 }   # nada novo: não mexe no REAPER

& (Join-Path $PSScriptRoot "dev\publicar.ps1") | Out-Null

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
  $acao = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  $quando = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 15)
  Register-ScheduledTask -TaskName "StageMix - atualizar do GitHub" -Action $acao -Trigger $quando -Force | Out-Null
  Log "Tarefa agendada: confere o GitHub a cada 15 min."
}
