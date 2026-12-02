# Copia a página, a ponte e o analisador para as pastas do REAPER.
# A ponte (igreja_remote.lua) se recarrega sozinha em ~2 s quando o arquivo muda.
# Depois de trocar o JSFX, mande recarregar o analisador: abra a página e o REAPER refaz na próxima troca de canal,
# ou rode:  Invoke-WebRequest "http://127.0.0.1:8080/_/SET/EXTSTATE/IGREJA/in/dev%3A1%7Cx.rta%3D1"
$ErrorActionPreference = "Stop"
$site = Split-Path $PSScriptRoot -Parent
$reaper = Join-Path $env:APPDATA "REAPER"
foreach ($d in "Effects\IgrejaRemote", "Scripts\IgrejaRemote", "reaper_www_root") { New-Item -ItemType Directory -Force (Join-Path $reaper $d) | Out-Null }
# página sem o script do Impeccable Live (se ele estiver ligado durante o desenvolvimento)
$html = [IO.File]::ReadAllText((Join-Path $site "stagemix.html"), [Text.Encoding]::UTF8)
$html = [regex]::Replace($html, '\r?\n?<!-- impeccable-live-start -->.*?<!-- impeccable-live-end -->', '', 'Singleline')
[IO.File]::WriteAllText((Join-Path $reaper "reaper_www_root\stagemix.html"), $html, (New-Object Text.UTF8Encoding $false))
Copy-Item (Join-Path $site "reaper\igreja_remote.lua") (Join-Path $reaper "Scripts\IgrejaRemote\igreja_remote.lua")
Copy-Item (Join-Path $site "reaper\stagemix_audio.py") (Join-Path $reaper "Scripts\IgrejaRemote\stagemix_audio.py")
Copy-Item (Join-Path $site "reaper\stagemix_rta.jsfx") (Join-Path $reaper "Effects\IgrejaRemote\stagemix_rta.jsfx")
# grupos de mute / cenas do site (a ponte aplica quando o arquivo muda)
$cfg = Join-Path $site "preset\stagemix-config.ini"
if (Test-Path $cfg) { Copy-Item $cfg (Join-Path $reaper "Scripts\IgrejaRemote\stagemix_config.ini") }
# app instalável: manifesto, ícones e service worker na raiz do servidor web do REAPER
Get-ChildItem (Join-Path $site "pwa") -File | Copy-Item -Destination (Join-Path $reaper "reaper_www_root")
Write-Output "Publicado: página, ponte, analisador e áudio da escuta."
