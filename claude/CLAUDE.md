# Instruções globais (valem em qualquer projeto)

## Comunicação
- Responder sempre em português do Brasil, mesmo quando o contexto técnico estiver em inglês. Isso vale para respostas, perguntas, resumos, mensagens de commit e textos de interface (a menos que o projeto peça outro idioma).
- Tom direto e informal, sem enrolação. Explicar decisões técnicas em linguagem simples.
- Decisões de produto (fluxos, regras de negócio, o que cobrar, o que mostrar ao cliente) são minhas: perguntar antes de decidir sozinho.

## Ambiente
- Windows 11, PowerShell como shell principal (Git Bash também disponível).
- Commits curtos em pt-BR no formato `Área: o que mudou` (ex.: `Site: taxa de entrega na revisão do pedido`).

## Navegador (Playwright)
- Playwright **sempre no Microsoft Edge**. Usar o MCP `playwright-chrome` (apesar do nome, abre o meu Edge real com as contas logadas, via extensão). Não usar o `plugin:playwright` (Chromium sem login) nem o `playwright-loja` (Chrome).
- Em scripts e testes próprios: `channel: "msedge"` / `--browser msedge`.

## Início de projeto
Todo projeto novo começa olhando o que dá pra aproveitar do repositório https://github.com/soumatheusgomes/vibe-coding-toolkit/tree/main (prompts, regras, configs, templates, skills). Listar o que serve pro projeto e perguntar antes de copiar/instalar.

## Baixar músicas (Spotify)
Quando eu disser que quero baixar músicas/playlists, usar o Sunnify (CLI já instalada em `%LOCALAPPDATA%\Sunnify\sunnify.exe`, no PATH como `sunnify`).
- Uma URL por vez: `sunnify download "<url>" --out "<pasta>" --format mp3 --quality 320`. Cada playlist/álbum vira uma subpasta; rodar de novo retoma o que faltou.
- Para várias, pedir a lista de links e a pasta de destino, e rodar em sequência (não em paralelo).
- Tem uma interface web local (PWA instalável) em `C:\Users\ikkys\Apps\sunnify-web`, servida em http://127.0.0.1:8765. O servidor liga sozinho no login (atalho na pasta Inicializar); se estiver fora, `Abrir Sunnify.bat`.
- Problemas: `sunnify doctor`. Referência: https://github.com/sunnypatell/sunnify-spotify-downloader/blob/main/docs/CLI.md

## Design e front-end
Antes de qualquer trabalho de UI, ler a skill correspondente em `~/.claude/skills/`:
- Qualidade de design (criar, revisar, polir, cor, tipografia, layout, acessibilidade): `impeccable/SKILL.md` primeiro; ele direciona para `impeccable/reference/<comando>.md`.
- Polimento e princípios de UI: `emil-design-eng`.
- Animação: `animate` (criar), `review-animations` (revisar), `improve-animations` (auditar), `find-animation-opportunities` (onde animar), `animation-vocabulary` (nomes de efeitos), `apple-design` (gestos e movimento físico).
- Direção visual de sites e landing pages: `design-taste-frontend`, `high-end-visual-design`, `minimalist-ui`, `redesign-existing-projects`.
- Celular: `mobile-native`.

Regras que sigo nos meus sites:
- Mobile e desktop sempre: testar nos dois tamanhos.
- Cenas animadas presas na rolagem nunca podem parecer travadas: nas pausas tem que ter algo se mexendo (giro lento, parallax, micro-animação, indicador de progresso), para a pessoa sentir que está no controle. Respeitar "reduzir movimento" com uma versão mais calma.
- Conferir o resultado visualmente (Playwright: screenshot em desktop e celular) antes de dizer que está pronto.

# graphify
- **graphify** (`~/.claude/skills/graphify/SKILL.md`) - any input to knowledge graph. Trigger: `/graphify`
When the user types `/graphify`, use the installed graphify skill or instructions before doing anything else.

@RTK.md
