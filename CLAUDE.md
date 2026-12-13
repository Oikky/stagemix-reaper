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
- Se o `git pull` travar por mudança local ou commit feito aqui, o `atualizar.ps1` guarda a mudança (`git stash list`), atualiza com rebase e envia commits locais. Só sem internet ele desiste e tenta em 15 min.

## Conserto automático (pessoas sem conhecimento técnico usam este PC)
Ninguém deve precisar digitar comando. Os `.ps1` com acento ficam salvos em UTF-8 **com BOM**, senão o PowerShell 5 embaralha as mensagens.
- **Vigia** (`dev\vigia.ps1`, tarefa "StageMix - vigia", criada pelo `atualizar.ps1`): roda o tempo todo, sem janela; a tarefa religa ele no login e a cada 5 min. Log em `vigia.log`. A cada 15 s, só com o REAPER aberto há mais de 3 min e respondendo:
  - site mudo 2 vezes seguidas → fecha o `stagemix_audio.py` e o WebView órfão dos Waves, que podem ter herdado a porta 8080. Programa de fora na porta: só registra.
  - contador da ponte (`IGREJA/chan`, linha `Z|…|seq`) parado 2 vezes seguidas → roda a ação `_RS…` do `igreja_remote.lua` (o ID vem do `reaper-kb.ini`). Testado: volta em ~35 s.
  - Wi-Fi desconectado → `netsh wlan connect` na última rede (guardada em `vigia.estado`).
  - Nunca fecha nem abre o REAPER sozinho.
- **Atalho "Consertar StageMix"** na área de trabalho (`vigia.ps1 -Agora`): faz uma passada na hora e explica em janelas. Com o REAPER fechado, pergunta se abre. Se estiver travado há mais de 4 min, pergunta se fecha e reabre. Se ainda estiver abrindo, manda esperar. No fim mostra "Tudo certo" com o endereço do site, ou o que fez. `-Agora -Teste` escreve no console sem abrir janelas.
- Os avisos do site mandam pro atalho quando a espera passa do normal.

## REAPER demora pra abrir (medido em 13/12/2026)
Abrindo o preset com Waves, o REAPER fica "Não está respondendo" por ~50 s (de ~12 s a ~61 s depois de abrir). O servidor web (8080) e a ponte só sobem no fim, então o site fica fora nesse tempo. Os travamentos "AppHang reaper.exe" no log do Windows (02/12, 09/12, 13/12) eram alguém fechando o REAPER nessa espera. Depois de aberto fica estável. O L4 do master deixa o projeto [modified] logo ao abrir.
- A página agora mostra, sem conexão: "REAPER abrindo o projeto… leva ~1 min, não feche" com contador; passou de 3 min vira o aviso vermelho de sem resposta.

## Abertura e Modo culto (feito em 13/12/2026)
- Ao abrir a página: **celular** (tela com lado menor que 600 px) entra sempre no Modo culto, sem opção de sair. **Tablet/PC** vê a abertura ("Mesa completa" ou "Modo culto"), com "Lembrar neste tablet". Troca: menu de 3 barras do trilho → Mesa completa; da Mesa completa → UTILITY → "Modo culto · Abrir".
- A "Mesa completa" é a página StageMix de sempre. O modo culto fica no fim do script do `stagemix.html` (procure "MODO CULTO"), num shadow DOM por cima da página, no estilo do layout E ("Painel") da Mesa; fontes Inter/Plex Mono/Silkscreen em `pwa/` (vão pra raiz do servidor web).
- Botões (pads) ficam no REAPER em `STAGEMIX/pd` (vão junto no `exportar_config.ps1`). Grupo de mute = um dos 6 grupos do UTILITY; cena = uma cena do UTILITY (toque duas vezes pra chamar); player = fade in/out, parar ou próxima. Segurar um botão edita; segurar "apagar" 1 s apaga; "Novo botão" no menu. Sem `pd` salvo, monta um botão por grupo com canais, um por cena e um FADE OUT.
- Player: o trilho lista as pastas de "Musicas do Pendrive"; tocar numa abre o player "lista ao lado" (tocar numa música toca agora, o botão de fila põe como próxima).
- Rascunho de referência: `dev/rascunhos/rascunhos-mesa.html` (com `python dev\mock_reaper.py 8799`; a página de verdade fica em http://127.0.0.1:8799/stagemix.html).
