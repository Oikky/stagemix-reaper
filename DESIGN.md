---
name: StageMix REAPER
description: Controle remoto do REAPER com a cara do Yamaha TF StageMix
colors:
  frame: "#141414"
  meter-bar: "#1d1d1d"
  meter-block: "#2b2b2b"
  processing: "#3a3b3d"
  strip: "#262424"
  divider: "#151515"
  name-plate: "#d4d3d5"
  name-plate-low: "#bdbcbf"
  ink: "#1b1b1b"
  text: "#e8e8e8"
  text-muted: "#a9abae"
  tick: "#8f9194"
  on-lit-high: "#e6edf1"
  on-lit-low: "#b8c4cb"
  cue-lit-high: "#ffc35a"
  cue-lit-low: "#f08f00"
  meter-green: "#63c22b"
  meter-yellow: "#f0a92e"
  meter-red: "#e8352e"
  connect-green: "#75c43a"
  pan-orange: "#f08a24"
  stereo-red: "#c8262e"
  fx-panel: "#1d2a1d"
typography:
  value:
    fontFamily: "DIN Alternate, DIN Condensed, Bahnschrift, Roboto Condensed, Arial Narrow, system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.2
  button:
    fontFamily: "DIN Alternate, DIN Condensed, Bahnschrift, Roboto Condensed, Arial Narrow, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 700
    lineHeight: 1
    letterSpacing: "0.02em"
  channel-name:
    fontFamily: "DIN Alternate, DIN Condensed, Bahnschrift, Roboto Condensed, Arial Narrow, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 700
    lineHeight: 1.1
  label:
    fontFamily: "DIN Alternate, DIN Condensed, Bahnschrift, Roboto Condensed, Arial Narrow, system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 400
    letterSpacing: "0.08em"
  title:
    fontFamily: "DIN Alternate, DIN Condensed, Bahnschrift, Roboto Condensed, Arial Narrow, system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: 700
rounded:
  plate: "3px"
  button: "4px"
  panel: "6px"
  pill: "16px"
spacing:
  gap: "2px"
  sm: "6px"
  md: "10px"
components:
  button-on:
    backgroundColor: "#3a3c3f"
    textColor: "#8d9195"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    height: "32px"
    width: "66px"
  button-on-lit:
    backgroundColor: "{colors.on-lit-low}"
    textColor: "{colors.ink}"
    rounded: "{rounded.pill}"
  button-cue:
    backgroundColor: "#4a4e52"
    textColor: "#d2d5d8"
    rounded: "{rounded.pill}"
    height: "32px"
  button-cue-lit:
    backgroundColor: "{colors.cue-lit-low}"
    textColor: "{colors.ink}"
  toolbar-button:
    backgroundColor: "#4a4c4f"
    textColor: "#e6e6e6"
    rounded: "{rounded.panel}"
    height: "44px"
  toolbar-button-lit:
    backgroundColor: "#c9c9c9"
    textColor: "{colors.ink}"
  name-plate:
    backgroundColor: "{colors.name-plate}"
    textColor: "{colors.ink}"
    typography: "{typography.channel-name}"
    height: "64px"
---

# Design System: StageMix REAPER

## Overview
Cópia fiel do Yamaha TF StageMix (manual V4.5): um equipamento, não um site. Fundo quase preto, canais cinza-escuros lado a lado com divisórias finas, botões em pílula que "acendem", fader com capa metálica, e uma etiqueta clara embaixo de cada canal com a cor da track. Tudo pensado pra leitura no escuro e toque com o polegar.

## Colors
### Primary
- **ON aceso** (`on-lit-high` → `on-lit-low`): degradê cinza-azulado claro com texto escuro. É o estado normal de um canal ligado.
- **CUE aceso** (`cue-lit-high` → `cue-lit-low`): laranja-âmbar. Também usado no LOCK ativo.

### Neutral
`frame`, `meter-bar`, `strip`, `processing` e `divider` montam as camadas escuras; `name-plate` é a única superfície clara.

### Named Rules
- Meter verde até −21 dB, amarelo até −3 dB, vermelho acima (como a TF).
- A cor da track aparece só na barra de baixo da etiqueta, nos envios e nas listas — nunca no fundo do canal.
- Verde `connect-green` só no texto ONLINE e no botão verde de tipo de efeito.

## Typography
Uma família condensada estilo DIN (DIN Alternate no iOS, Bahnschrift no Windows). Números sempre tabulares. Rótulos em caixa alta como no StageMix (ON, CUE, HOME, EDIT).

## Layout
Topo: área de meters (CONNECT/ONLINE, LOCK, blocos de 8 canais com moldura branca no trecho visível). Meio: até 8 canais + coluna SEND + canal Stereo. Rodapé: transporte, HOME/SEND, pílulas de efeito com EDIT. No celular: 4 canais, SEND vira popover.

## Elevation & Depth
Botões com brilho interno de 1px no topo e sombra curta embaixo (aparência de botão físico). Capa do fader com sombra projetada. Sem sombras decorativas em painéis.

## Shapes
Pílulas (16px) para ON/CUE/EDIT/Sync/Bypass; 4–6px em botões e painéis; etiqueta reta.

## Components
### Buttons
ON, CUE, toolbar e EDIT conforme os tokens; estado aceso = degradê claro com texto escuro.
### Channel strip
Área de processamento (knob de envio + plaquinha do efeito + bolinhas de página), ON/CUE, fader com meter à esquerda e escala 10/0/10/20/40/60/∞ à direita, valor "-10.70", etiqueta com pan (C/L33/R63), número e nome.
### FX screen
Título com onda, botão verde do tipo de efeito, pílulas Sync/Bypass, painel com brilho verde, sliders com bolinha branca, Mix vertical, páginas 1/2/3 e canal de retorno à direita.

## Do's and Don'ts
### Do:
- Seguir o StageMix em posição, rótulo e estado de cada controle.
- Manter alvos de toque ≥ 32px de altura.
### Don't:
- Inventar enfeites (degradês coloridos, glass, ícones emoji).
- Mudar rótulos do StageMix para outros nomes.
