# Junta em preset\ as configs deste PC pra subir pro GitHub (o PC do REAPER recebe pelo atualizar.ps1):
#   preset do culto (.RPP), presets dos plugins, grupos de mute / cenas / links do site e o export de configuração do REAPER.
# Salve o projeto no REAPER antes. Os grupos/cenas saem do reaper-extstate.ini, que o REAPER grava ao fechar.
param([string]$Projeto = "$env:USERPROFILE\Downloads\START APRISCO CHURCH\START APRISCO CHURCH\START APRISCO CHURCH - corrigido.RPP")
$ErrorActionPreference = "Stop"
$r = Join-Path $env:APPDATA "REAPER"
$p = Join-Path (Split-Path $PSScriptRoot -Parent) "preset"
New-Item -ItemType Directory -Force (Join-Path $p "fx-presets") | Out-Null
Copy-Item $Projeto (Join-Path $p "START APRISCO CHURCH.RPP")
Copy-Item (Join-Path $r "presets\*.ini") (Join-Path $p "fx-presets") -Force
$zip = Get-ChildItem (Join-Path $r "Configurations") -Filter *.ReaperConfigZip -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
if ($zip) { Copy-Item $zip.FullName (Join-Path $p "REAPER config.ReaperConfigZip") }
# seção [STAGEMIX] sem as chaves vazias ("teste=", pedaços apagados)
$in = $false
$cfg = Get-Content (Join-Path $r "reaper-extstate.ini") -Encoding UTF8 | Where-Object {
  if ($_ -match '^\[') { $in = $_ -eq '[STAGEMIX]'; return $false }
  $in -and $_ -match '^[^=]+=\S' -and $_ -notmatch '^teste='
}
[IO.File]::WriteAllLines((Join-Path $p "stagemix-config.ini"), [string[]]$cfg, (New-Object Text.UTF8Encoding $false))
Write-Output ("preset\: projeto, {0} presets de plugin, {1} chaves de grupos/cenas{2}" -f (Get-ChildItem (Join-Path $p "fx-presets")).Count, $cfg.Count, $(if ($zip) { ", export do REAPER" } else { "" }))
