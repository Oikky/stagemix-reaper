---
name: feedback-abrir-rascunho
description: "Ao terminar um rascunho (ou mudança visual), abrir ele no navegador do usuário sem ele pedir"
metadata:
  node_type: memory
  type: feedback
  originSessionId: f482b3b9-e0ce-42f0-aaef-8542168d13c9
  modified: 2026-12-13T13:00:18.374Z
---

Sempre que terminar um rascunho ou uma mudança visual, abrir a página no navegador dele (`Start-Process "<url>"`), não só mandar o print ou o link.

**Why:** pedido dele em 13/12/2026 ("abre pra mim o rascunho, sempre quando terminar").

**How to apply:** os rascunhos do StageMix precisam de servidor: `python dev\mock_reaper.py 8799` (serve o repo, e a "Mesa completa" do rascunho funciona com dados de teste) e abrir http://127.0.0.1:8799/dev/rascunhos/rascunhos-mesa.html. Confira se o servidor está no ar antes de abrir. Ver [[feedback-fidelidade-stagemix]].
