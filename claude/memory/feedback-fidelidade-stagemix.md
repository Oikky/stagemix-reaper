---
name: feedback-fidelidade-stagemix
description: "Visual do site: em 13/12/2026 abertura e modo culto no estilo do projeto Mesa dele; a mesa completa continua StageMix como está (Steam Deck rejeitado); rascunhos em dev/rascunhos/rascunhos-mesa.html aguardando escolha"
metadata:
  node_type: memory
  type: feedback
  originSessionId: c4293aed-2b5b-4fba-a2b2-3cc4076bd8d6
  modified: 2026-12-13T12:42:23.011Z
---

Até 12/2026 a regra era copiar o TF StageMix peça por peça (o site atual ainda é assim). Em 13/12/2026 ele pediu visual estilo Steam Deck; os rascunhos desse estilo ele chamou de "ridículos" e mandou apagar (canvas apagado). Depois esclareceu: **só a parte nova (tela de abertura com a escolha do modo + Modo culto)** fica no estilo do projeto **Mesa** dele; a "Mesa completa" continua a página StageMix de hoje, do jeito que já está (não redesenhar). Estilo Mesa = o layout E ("Painel") da Mesa DE HOJE, não o DESIGN.md (ele está desatualizado e descreve um visual só preto e branco). O primeiro refazer copiou o DESIGN.md e ele perguntou "onde isso se parece com a minha mesa?". O que conta: cartão de canal (ícone, nome, chip, pan, fader com capa clara, mudo), cartão grande da capa com brilho da cor dela, pads coloridos tipo Stream Deck (fundos prontos vermelho/laranja/verde/azul/roxo/âmbar/marfim/grafite com ícone grande e rótulo embaixo), trilho escuro na direita com capas e menu de 3 barras. Fonte: `web/styles.css`, seção "E · Painel" (~linha 840+).

Escolha (13/12/2026): layout B sem a capa na tela: canal do player | pads | trilho de listas; a capa da música abre por cima ao tocar numa capa do trilho.

**Why:** ele já tem uma linguagem visual própria que gosta; estilos "inspirados" genéricos não servem.
**How to apply:** rascunhos no formato dele: um HTML solto `rascunhos-*.html`, seletor de pílulas no topo (A/B/C), moldura do aparelho em tamanho real escalada, nota "rascunho · …" embaixo; copiar as peças do CSS da Mesa em vez de inventar. Rascunho atual `dev/rascunhos/rascunhos-mesa.html` (3 layouts do modo culto; "Mesa completa" lá é a página atual num iframe, servida por `dev/mock_reaper.py 8799`). Não implementar antes de ele escolher; página continua sem CDN. Ver [[referencias-tf-stagemix]] só para o comportamento dos controles.

**Feito (13/12/2026):** abertura + modo culto foram pro stagemix.html de verdade (ver CLAUDE.md, seção "Abertura e Modo culto"). Celular é obrigatório no modo culto, sem opção de sair.
