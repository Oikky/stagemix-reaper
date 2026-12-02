# StageMix REAPER

Controle do REAPER pelo celular/tablet com a cara do Yamaha TF StageMix (`stagemix.html` + ponte `reaper/igreja_remote.lua`).

## PC do REAPER (recepção)
Primeira vez (só precisa do Git):

```powershell
git clone https://github.com/Oikky/stagemix-reaper "C:\REAPER SITE"; & "C:\REAPER SITE\atualizar.ps1" -Agendar
```

Depois disso ele confere o GitHub a cada 15 min e publica sozinho. Pra forçar na hora: `& "C:\REAPER SITE\atualizar.ps1" -Forcar`.

## PC de desenvolvimento
Editar aqui, testar (`python dev\test_bridge.py`, `python dev\mock_aprisco.py 8097`) e dar push. `claude\` guarda o CLAUDE.md, o RTK.md e a memória do projeto que o outro PC recebe.
