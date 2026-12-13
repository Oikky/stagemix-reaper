# StageMix REAPER

Controle do REAPER pelo celular/tablet com a cara do Yamaha TF StageMix: página `stagemix.html` + ponte Lua `reaper/igreja_remote.lua` (roda dentro do REAPER) + analisador `reaper/stagemix_rta.jsfx` + escuta `reaper/stagemix_audio.py`.

## Dois PCs
- **PC de desenvolvimento:** edita, testa (`python dev\test_bridge.py`, `python dev\mock_aprisco.py 8097`), faz commit e push pro GitHub (`Oikky/stagemix-reaper`, público).
- **PC do REAPER da recepção:** só recebe. A tarefa do Windows "StageMix - atualizar do GitHub" roda `atualizar.ps1` a cada 15 min (pull → `dev\publicar.ps1` → copia `claude\` pro ~/.claude). Não edite código aqui: mudança local trava o `git pull` (o motivo fica em `atualizar.log`). Forçar na hora: `& "C:\REAPER SITE\atualizar.ps1" -Forcar`.

## Configs e presets (pasta `preset/`)
- Geradas no PC de desenvolvimento com `dev\exportar_config.ps1` (salvar o projeto e fechar o REAPER antes), depois commit + push.
- `START APRISCO CHURCH.RPP`: o preset do culto. O `atualizar.ps1` copia pra `Documentos\StageMix\` do PC do REAPER; se o de lá foi salvo com mudanças locais, a versão nova chega como "START APRISCO CHURCH (GitHub data).RPP" e nada é sobrescrito. As gravações (`Media\*.wav`) não vão junto: o REAPER avisa que faltam mídias ao abrir, pode ignorar.
- `fx-presets/`: presets dos plugins (Waves, ReaEQ…), copiados pra `%APPDATA%\REAPER\presets`.
- `stagemix-config.ini`: grupos de mute, cenas e links do site. A ponte aplica sozinha quando o arquivo muda (o que for mudado no site depois vale até chegar uma versão nova).
- `REAPER config.ReaperConfigZip`: export de configuração do REAPER (atalhos, menus, plugins favoritos, preferências). É manual e uma vez só: no REAPER, Options → Preferences → General → Import configuration… Depois de importar, rode `atualizar.ps1 -Forcar` (o zip tem uma versão antiga da página e da ponte). Não importe sem perguntar: ele também traz as preferências de áudio deste PC.

## Músicas do player (UTILITY → Player)
A ponte toca o que estiver em `%USERPROFILE%\Downloads\Musicas do Pendrive` (cada subpasta vira uma lista). As músicas NÃO vão pelo GitHub (3,8 GB e direitos autorais): vêm num pendrive, na pasta `Musicas do Pendrive` da raiz dele.
- No PC do REAPER, com o pendrive conectado, ache a letra dele (`Get-CimInstance Win32_LogicalDisk | Where DriveType -eq 2`) e copie:
  `robocopy "<letra>:\Musicas do Pendrive" "$env:USERPROFILE\Downloads\Musicas do Pendrive" /E`
  (código de saída do robocopy abaixo de 8 = deu certo). Rodar de novo só copia o que mudou.
- Não apague nada que já esteja na pasta de destino sem perguntar.
- O player vê as músicas novas sozinho em até 10 s depois de abrir o UTILITY no site.

## Regras do PC do REAPER
- Nunca feche, reinicie nem salve o projeto do REAPER sem perguntar (pode ser hora de culto).
- O servidor web do REAPER usa a porta 8080 (Ctrl+P → Control/OSC/web). Se outro programa estiver nela, avise antes de parar qualquer coisa.
- O contexto completo do projeto está na memória (`claude\memory\`), copiada pro ~/.claude pelo `atualizar.ps1`.
- No PC do REAPER (CALDEIRA) o repositório fica em `C:\stagemix-reaper` e, desde 13/12/2026, tem login do GitHub (conta Oikky, `gh` portátil em `%LOCALAPPDATA%\Programs\gh`): dá pra fazer push daqui, mas o normal é editar no PC de desenvolvimento.
- A tarefa de atualização roda via `conhost.exe --headless powershell.exe ...` (sem janela). O `-WindowStyle Hidden` sozinho piscava um console na tela.

## REAPER demora pra abrir (medido em 13/12/2026)
Abrindo o preset com Waves, o REAPER fica "Não está respondendo" por ~50 s (de ~12 s a ~61 s depois de abrir). O servidor web (8080) e a ponte só sobem no fim, então o site fica fora nesse tempo. Os travamentos "AppHang reaper.exe" no log do Windows (02/12, 09/12, 13/12) eram alguém fechando o REAPER nessa espera. Depois de aberto fica estável. O L4 do master deixa o projeto [modified] logo ao abrir.
- A página agora mostra, sem conexão: "REAPER abrindo o projeto… leva ~1 min, não feche" com contador; passou de 3 min vira o aviso vermelho de sem resposta.

## Pendente (pedido em 13/12/2026, fazer no PC de desenvolvimento)
1. **Escolha do modo ao abrir a página:** "Mesa completa" (faders, EQ, plugins… tudo de hoje) ou "Modo culto" (só a tela do UTILITY: mute dos grupos, cenas e player). No celular a escolha é obrigatória sempre que abre; no tablet é opcional. Dá pra trocar de modo depois pelo menu.
2. **Novo visual estilo Steam Deck, só na horizontal** (o usuário decidiu largar a cópia fiel do TF StageMix). Rascunhos já feitos com 3 direções, cada uma com mesa completa e modo culto: https://claude.ai/artifact/HcBWsT2655V4nrYZJLiby3
   - A "Biblioteca": abas no topo com L1/R1, faixas de canal em cartões, barra de dicas embaixo; tem também a tela de abertura com a escolha do modo.
   - B "Acesso rápido": trilho de ícones na esquerda, faders deitados em linhas, painel do canal na direita.
   - C "Grade": blocos grandes com cor do grupo e brilho no canal em foco.
   - O usuário ainda não escolheu. Refazer/ajustar com as skills de design do PC de desenvolvimento (lá estão instaladas).
   - A página continua sem CDN: a fonte dos rascunhos (Figtree, Google Fonts) não pode ir pro site; usar fonte do sistema ou embutir.
