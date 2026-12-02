// Service worker do StageMix: só existe pra o navegador oferecer "Instalar app".
// Não guarda nada em cache: a página sempre vem do REAPER (sem REAPER não tem o que controlar).
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));
self.addEventListener("fetch", e => {
  if (e.request.mode !== "navigate") return;   // comandos /_/ e o resto passam direto, sem atraso
  e.respondWith(fetch(e.request).catch(() => new Response(
    '<meta charset="utf-8"><meta name="viewport" content="width=device-width"><body style="background:#000;color:#ddd;font:18px system-ui;display:grid;place-items:center;height:100vh;margin:0;text-align:center">Sem conexão com o REAPER.<br>Confira o Wi-Fi e se o REAPER está aberto.</body>',
    { headers: { "Content-Type": "text/html; charset=utf-8" } })));
});
