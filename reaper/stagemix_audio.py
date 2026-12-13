# StageMix: escuta pelo site.
# Recebe o áudio do ReaStream (UDP 127.0.0.2:58710) e entrega pro navegador por WebSocket (porta 8081).
# Dois streams: "master" (ReaStream no fim do master, depois do NDI) e "monitor" (track StageMix MON com os canais em CUE).
# Só biblioteca padrão. A ponte igreja_remote.lua abre este programa sozinha; se já estiver aberto, a cópia nova sai.
import base64, hashlib, os, socket, struct, sys, threading, time

UDP_PORT = 58710
WS_PORT = 8081
GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

clients = []          # [Client]
lock = threading.Lock()


class Client:
    def __init__(self, sock):
        self.sock = sock
        self.want = "master"
        self.alive = True
        self.slock = threading.Lock()

    def send(self, payload, opcode=2):
        n = len(payload)
        if n < 126: head = struct.pack("!BB", 0x80 | opcode, n)
        elif n < 65536: head = struct.pack("!BBH", 0x80 | opcode, 126, n)
        else: head = struct.pack("!BBQ", 0x80 | opcode, 127, n)
        try:
            with self.slock: self.sock.sendall(head + payload)
        except OSError:
            self.alive = False


def read_exact(sock, n):
    buf = b""
    while len(buf) < n:
        part = sock.recv(n - len(buf))
        if not part: raise OSError("fechou")
        buf += part
    return buf


def serve_client(conn):
    conn.settimeout(10)
    try:
        req = b""
        while b"\r\n\r\n" not in req:
            part = conn.recv(4096)
            if not part: return
            req += part
            if len(req) > 16384: return
        head = req.split(b"\r\n\r\n", 1)[0].decode("latin-1")
        lines = head.split("\r\n")
        hdr = {k.strip().lower(): v.strip() for k, v in (l.split(":", 1) for l in lines[1:] if ":" in l)}
        if hdr.get("upgrade", "").lower() != "websocket":   # página de teste: diz que está no ar
            body = b"stagemix_audio ok\n"
            conn.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nAccess-Control-Allow-Origin: *\r\nContent-Length: %d\r\n\r\n" % len(body) + body)
            return
        accept = base64.b64encode(hashlib.sha1(hdr["sec-websocket-key"].encode() + GUID).digest())
        conn.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + b"\r\n\r\n")
        conn.settimeout(None)
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        c = Client(conn)
        with lock: clients.append(c)
        while c.alive:   # mensagens da página: "master" / "monitor"
            b1, b2 = read_exact(conn, 2)
            op, masked, n = b1 & 0x0F, b2 & 0x80, b2 & 0x7F
            if n == 126: n = struct.unpack("!H", read_exact(conn, 2))[0]
            elif n == 127: n = struct.unpack("!Q", read_exact(conn, 8))[0]
            mask = read_exact(conn, 4) if masked else b"\0\0\0\0"
            data = bytes(b ^ mask[i % 4] for i, b in enumerate(read_exact(conn, n)))
            if op == 8: break
            if op == 9: c.send(data, 10); continue
            if op == 1: c.want = data.decode("utf-8", "replace").strip()
        c.alive = False
    except (OSError, KeyError, ValueError):
        pass
    finally:
        with lock:
            for c in [x for x in clients if x.sock is conn]: c.alive = False; clients.remove(c)
        try: conn.close()
        except OSError: pass


def ws_server(srv):
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=serve_client, args=(conn,), daemon=True).start()


def udp_loop():
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    u.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    u.bind(("127.0.0.2", UDP_PORT))   # o 0.0.0.0:58710 o próprio REAPER ocupa
    pend = {}   # identificador -> (taxa, amostras): junta ~20 ms antes de mandar (o ReaStream manda pacotes de ~3 ms)
    while True:
        pkt, _ = u.recvfrom(65536)
        # MRSR | tamanho u32 | identificador 32 bytes | canais u8 | taxa u32 | bytes de áudio u16 | float32 por canal (um bloco por canal)
        if len(pkt) < 47 or pkt[:4] != b"MRSR": continue
        ident = pkt[8:40].split(b"\0", 1)[0].decode("latin-1")
        ch, sr, nbytes = pkt[40], struct.unpack_from("<I", pkt, 41)[0], struct.unpack_from("<H", pkt, 45)[0]
        if not ch: continue
        with lock: targets = [c for c in clients if c.alive and c.want == ident]
        if not targets: continue
        n = nbytes // 4 // ch
        data = pkt[47:47 + n * ch * 4]
        if len(data) < n * ch * 4: continue
        fl = struct.unpack("<%df" % (n * ch), data)
        left, right = fl[0:n], (fl[n:2 * n] if ch > 1 else fl[0:n])
        sr0, pcm = pend.get(ident, (sr, []))
        if sr0 != sr: pcm = []
        for a, b in zip(left, right):
            pcm.append(max(-32767, min(32767, int(a * 32767))))
            pcm.append(max(-32767, min(32767, int(b * 32767))))
        if len(pcm) < 2 * sr // 50:
            pend[ident] = (sr, pcm)
            continue
        pend[ident] = (sr, [])
        payload = struct.pack("<I", sr) + struct.pack("<%dh" % len(pcm), *pcm)
        for c in targets: c.send(payload)


def relancar_solto():
    # O REAPER abre este programa passando os handles dele, inclusive a porta 8080 do servidor web.
    # Se o REAPER fecha com a gente aberto, a 8080 fica presa aqui: o REAPER novo sobe, mas ninguém responde
    # o celular (aconteceu em 13/12/2026). Então esta cópia só abre outra SEM herdar nada e sai na hora.
    import subprocess
    subprocess.Popen([sys.executable, os.path.abspath(__file__), "--solto", str(os.getppid())], close_fds=True,
                     creationflags=subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP | 0x08000000)


def vigiar_reaper(pid):
    # sai quando o REAPER que abriu a gente fechar: o próximo REAPER abre um servidor novo
    import ctypes
    k32 = ctypes.windll.kernel32
    h = k32.OpenProcess(0x00100000, False, pid)   # SYNCHRONIZE
    if not h: os._exit(0)
    while k32.WaitForSingleObject(h, 5000) == 0x102: pass   # 0x102 = ainda aberto; 0 = fechou; outro = erro
    os._exit(0)


def main():
    if sys.platform == "win32":
        if "--solto" not in sys.argv:
            relancar_solto()
            return
        pid = int(sys.argv[sys.argv.index("--solto") + 1])
        if pid > 0: threading.Thread(target=vigiar_reaper, args=(pid,), daemon=True).start()
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        srv.bind(("0.0.0.0", WS_PORT))   # já tem outro aberto: sai quieto
    except OSError:
        sys.exit(0)
    srv.listen(8)
    threading.Thread(target=ws_server, args=(srv,), daemon=True).start()
    while True:
        try: udp_loop()
        except OSError: time.sleep(1)


if __name__ == "__main__":
    main()
