# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users
O técnico de som de uma igreja. Ele mixa ao vivo numa Yamaha TF5 e, durante o culto, controla pelo celular ou tablet (navegador) o REAPER que roda num PC ao lado da mesa. Usa o controle em pé, andando pela igreja, em ambiente escuro.

## Product Purpose
Controle remoto do REAPER no estilo do app TF StageMix: faders, ON (mute), CUE (solo), pan, envios para os buses de efeito (ROOM, VERB, DELAY…) e parâmetros dos plugins desses buses (principalmente o Valhalla Supermassive). Sucesso é ajustar o som no meio do culto com a mesma confiança e rapidez de quem usa o StageMix na TF5.

## Positioning
Tem a cara e o fluxo do TF StageMix que o técnico já conhece da TF5, mas controla o REAPER, incluindo os parâmetros de plugins VST que a API web nativa do REAPER não alcança (via a ponte igreja_remote.lua).

## Operating Context
- REAPER 7.x no Windows serve a página pela interface web (porta 8080) na rede local da igreja; também acessível por Tailscale.
- Projeto com ~40 tracks: canais de entrada com nome começando por número ("25 - MINISTRO"), buses de grupo (BANDA, BATERA, VOX ALL, PASTOR…) e buses de efeito identificados pelo nome (ROOM, VERB, LONG VERB, DELAY, BAND VERB).
- Uso ao vivo, com som tocando: um toque errado é ouvido por todos.

## Capabilities and Constraints
- Página HTML única com CSS e JS inline, sem build e sem CDN (a rede da igreja pode estar sem internet).
- Comunicação: `fetch("/_/CMD;CMD")` da API web do REAPER. Parâmetros de plugin passam pela ExtState `IGREJA` (`state` para leitura, `in` para comandos com confirmação `A|cliente|seq` e reenvio até confirmar).
- Não sobrescrever um controle enquanto o usuário mexe nele (hold) e coalescer comandos.
- Volume enviado em escala linear (1.0 = 0 dB); a curva do fader é só visual.
- Tem que funcionar em celular (vertical e horizontal) e tablet, sem scroll horizontal na página.

## Brand Commitments
Referência visual obrigatória: o app Yamaha TF StageMix (tela HOME, SENDS ON FADER e FX), conforme o manual oficial "TF StageMix V4.5 User's Guide". Interface em português do Brasil, mantendo os rótulos do StageMix (ON, CUE, HOME, EDIT, SEND, Exit).

## Product Principles
- Familiar antes de original: se o StageMix faz de um jeito, faça igual.
- Nada de toque acidental: arrasto relativo, direção travada, trava de tela.
- Resposta imediata: o comando sai na hora e o estado do REAPER volta rápido.
- Legível no escuro, à distância de um braço.

## Accessibility & Inclusion
Ambiente escuro e uso com uma mão em pé: alvos de toque grandes e contraste alto nos valores e nomes.
