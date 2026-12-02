---
name: projeto-01v96-stagemix
description: "Ponte StageMix -> Yamaha 01V96 por USB-MIDI (sem REAPER), pasta C:\\01V96 StageMix; o que falta conferir na mesa real"
metadata:
  node_type: memory
  type: project
  originSessionId: 7512083d-72e4-4897-9aaa-f92b0e878da2
  modified: 2026-10-08T00:18:20.426Z
---

Criado em 2026-10-06: `C:\01V96 StageMix` (separado do projeto REAPER). `servidor.py` imita a API web do REAPER + ponte igreja_remote e traduz para SysEx da 01V96, então `stagemix.html` é uma cópia da página do REAPER com poucos ajustes (AUX 1-8 = tracks 33-40 como destinos, SCENE no lugar do transporte, sem Width). EQ/GATE/COMP da mesa viram "plugins" falsos no protocolo c<N>/m<N>. Python portátil em `python\`, driver Yamaha USB-MIDI 3.1.5 já instalado neste PC, simulador com `--simular`. Protocolo tirado da planilha oficial (cópia em `referencia\`, vinda do projeto kryops/remote-mixer, MIT).

Não testado com a mesa real (o usuário ia levar no dia 2026-10-07). Coisas para conferir: nome da porta MIDI; Fader Resolution (HIGH = 0-1023, que é o padrão; `--fader-low` = 0-255, que os projetos de referência usavam); formato do medidor de GR (o palpite é ganho com 0 dB = sem redução; ver `/diag`); se a 01V96 aceita vários pedidos de medidor ao mesmo tempo.

Desde 2026-10-07 é repositório Git privado: github.com/Oikky/01v96-stagemix (conta GitHub "Oikky", gh em `C:\Program Files\GitHub CLI\gh.exe`). O contexto do projeto está em `CLAUDE.md` na pasta, pra ser usado em outro PC (o da mesa). Antes de mexer aqui, rodar `git pull`: o outro PC pode ter enviado mudanças.

**Why:** o usuário quer controlar uma 01V96 pelo celular com o mesmo visual do StageMix, sem o REAPER.
**How to apply:** ver [[projeto-stagemix-reaper]] para a página original; mudanças na página do REAPER podem ser portadas reaplicando as trocas de texto (script de trocas no histórico da sessão).
