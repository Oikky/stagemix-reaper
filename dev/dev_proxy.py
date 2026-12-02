# Servidor de desenvolvimento: serve C:\REAPER SITE direto (edições aparecem na hora)
# e repassa /_/ para a API web do REAPER em 127.0.0.1:8080.
import http.server, socketserver, urllib.request

ROOT = r"C:\REAPER SITE"
REAPER = "http://127.0.0.1:8080"
PORT = 8098

class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=ROOT, **k)
    def log_message(self, *a): pass
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()
    def do_GET(self):
        if self.path.startswith("/_/"):
            try:
                with urllib.request.urlopen(REAPER + self.path, timeout=3) as r:
                    body = r.read()
                self.send_response(200)
                self.send_header("Content-Type", "text/plain")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers(); self.wfile.write(body)
            except Exception:
                self.send_response(502); self.end_headers()
            return
        return super().do_GET()

socketserver.ThreadingTCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("0.0.0.0", PORT), H) as s:
    print("dev proxy on", PORT, flush=True); s.serve_forever()
