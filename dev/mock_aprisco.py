# Servidor falso com o preset "START APRISCO CHURCH" (plugins Waves): imita a API web do REAPER + a ponte Lua.
# Tracks, cores, volumes e envios saem do .RPP; os plugins e parâmetros (nomes, textos e valores reais) saem de
# snap_aprisco_fx.txt, que a ponte gravou direto do REAPER em 2026-10-24.
# Uso: python dev/mock_aprisco.py [porta]   (serve C:\REAPER SITE em http://127.0.0.1:<porta>/)
import http.server, socketserver, urllib.parse, time, random, math, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8097
RPP = os.environ.get("RPP", r"C:\Users\ikkys\Downloads\START APRISCO CHURCH\START APRISCO CHURCH\START APRISCO CHURCH - corrigido.RPP")

# ---------- tracks do .RPP ----------
tracks, recv = [], []   # recv: (destino, origem, volume)
cur = None
for line in open(RPP, encoding="utf-8", errors="replace"):
    s = line.strip()
    if line.startswith("  <TRACK"):
        cur = dict(num=len(tracks) + 1, name="", flags=0, vol=1.0, pan=0.0, width="1.000000", color=0, sendcnt=0, recvcnt=0, mainsend=1)
        tracks.append(cur)
    elif cur is None: continue
    elif line.startswith("    NAME "): cur["name"] = s[5:].strip('"')
    elif line.startswith("    PEAKCOL "): cur["color"] = int(s.split()[1])
    elif line.startswith("    VOLPAN "): v = s.split(); cur["vol"], cur["pan"] = float(v[1]), float(v[2])
    elif line.startswith("    MUTESOLO "): cur["flags"] |= 8 if s.split()[1] == "1" else 0
    elif line.startswith("    SHOWINMIX "): cur["show"] = s.split()[1] == "1"
    elif line.startswith("    AUXRECV "): v = s.split(); recv.append((cur["num"], int(v[1]) + 1, float(v[3])))
    elif line.startswith("    MAINSEND "): cur["mainsend"] = int(s.split()[1])
    elif line.startswith("      <VST") or line.startswith("      <JS"): cur["flags"] |= 4
tracks = [t for t in tracks if t["name"] != "StageMix RTA"]   # a ponte cria quando precisa
for i, t in enumerate(tracks): t["oldnum"] = t["num"]; t["num"] = i + 1
renum = {t["oldnum"]: t["num"] for t in tracks if t["oldnum"]}
sends = {}
for dst, src, vol in recv:
    if src not in renum or dst not in renum: continue
    s, d = next(t for t in tracks if t["num"] == renum[src]), next(t for t in tracks if t["num"] == renum[dst])
    sends[(s["num"], s["sendcnt"])] = dict(flags=0, vol=vol, pan=0.0, other=d["num"])
    s["sendcnt"] += 1; d["recvcnt"] += 1
master = dict(num=0, name="MASTER", flags=516, vol=1.0, pan=0.0, width="1.000000", color=0, sendcnt=0, recvcnt=0, mainsend=0)

# ---------- plugins (dump do REAPER) ----------
num_re = re.compile(r"[-+]?\d+(?:\.\d+)?")
def numof(s):
    if re.search(r"inf", s, re.I): return -math.inf if "-" in s else math.inf
    m = num_re.search(s)
    if not m: return None
    v = float(m.group(0))
    if re.search(r"\d\s*[kK]", s): v *= 1000
    return v
HIDDEN = {"Bypass", "Delta", "Bank", "Change Notify", "Change Notify Insert"}
plugs = {}   # num da track (0 = master) -> [fx]
by_name = {t["name"]: t["num"] for t in tracks}
cur = None
for line in open(os.path.join(HERE, "snap_aprisco_fx.txt"), encoding="utf-8", errors="replace"):
    c = line.rstrip("\n").split("\t")
    if c[0] == "FX":
        tn = 0 if c[1] == "0" else by_name.get(c[2])
        if tn is None or c[2] == "StageMix RTA": cur = None; continue
        cur = dict(t=tn, f=int(c[3]), name=c[4], enabled=c[5] == "en=true", gr=c[6][3:], params=[])
        plugs.setdefault(tn, []).append(cur)
    elif c[0] == "P" and cur is not None:
        i, name, v, fmt = int(c[1]), c[2], float(c[3]), c[4][1:-1]
        a, mid, b = c[5][2:], c[6][3:], c[7][2:]
        step = c[8][5:].split()[0]
        if name in HIDDEN or name.startswith("Insert") or (a == "" and b == ""): continue
        p = dict(i=i, name=name, v=v, fmt0=fmt, v0=v, a=a, mid=mid, b=b, opts="")
        if step not in ("-",) and float(step) > 0 and (not cur["name"].startswith("JS:") or "TOG" in c[8]):
            n = round(1 / float(step)) + 1
            if 2 <= n <= 64:
                lab = [None] * n; lab[0] = a; lab[-1] = b
                if n % 2: lab[n // 2] = mid
                if lab[round(v * (n - 1))] is None: lab[round(v * (n - 1))] = fmt
                p["opts"] = "~".join(x if x is not None else "Opção %d" % (k + 1) for k, x in enumerate(lab))
        cur["params"].append(p)
for fl in plugs.values():   # lado R duplicado some (igual à ponte)
    for f in fl:
        names = {p["name"] for p in f["params"]}
        f["params"] = [p for p in f["params"] if not (p["name"].endswith(" R") and p["name"][:-2] in names)]

def fmt_of(p, v=None):
    v = p["v"] if v is None else v
    if p["opts"]:
        o = p["opts"].split("~"); return o[round(v * (len(o) - 1))]
    if abs(v - p["v0"]) < 1e-6: return p["fmt0"]
    pts = [(0, p["a"]), (0.5, p["mid"]), (1, p["b"]), (p["v0"], p["fmt0"])]
    pts = sorted((x, numof(s), s) for x, s in pts if numof(s) is not None and math.isfinite(numof(s)))
    if len(pts) < 2: return p["fmt0"]
    for (x1, n1, s1), (x2, n2, s2) in zip(pts, pts[1:]):
        if v <= x2 or (x2, n2, s2) == pts[-1]:
            k = 0 if x2 == x1 else (v - x1) / (x2 - x1)
            val = n1 * (n2 / n1) ** k if n1 > 0 and n2 > 0 and max(n1, n2) / min(n1, n2) > 8 else n1 + (n2 - n1) * k
            unit = re.sub(r"^[-+]?[\d.]+\s*", "", s2) if num_re.search(s2) else ""
            if re.search(r"\d\s*k", s2): val /= 1000
            dec = len((re.search(r"\.(\d+)", s2) or [None, ""])[1]) if re.search(r"\.(\d+)", s2) else 0
            return ("%." + str(dec) + "f") % val + (" " + unit.strip() if unit.strip() else " ")
    return p["fmt0"]
def set_by_value(p, target):
    num = lambda v: numof(fmt_of(p, v))
    lo, hi = 0.0, 1.0
    while num(lo) is None and lo < 0.06: lo += 0.001
    a, b = num(lo), num(hi)
    if a is None or b is None or a == b: return
    up = b > a
    if (up and target <= a) or (not up and target >= a): p["v"] = lo; return
    if (up and target >= b) or (not up and target <= b): p["v"] = hi; return
    for _ in range(24):
        mid = (lo + hi) / 2; x = num(mid)
        if x is None: return
        if (x < target) == up: lo = mid
        else: hi = mid
    p["v"] = (lo + hi) / 2

# ---------- estado ----------
acks, ack_order, focus, phase_state = {}, [], {}, {}
play = {"state": 1, "pos": 0.0, "t": time.time()}
peaks = {}
FX_NAME = re.compile(r"VERB|DELAY|ROOM|ECHO|HALL|PLATE", re.I)
FX_PLUG = re.compile(r"supermassive|h-reverb|h-delay|valhalla", re.I)
def is_fx_track(t): return not re.match(r"^\d+\s*-", t["name"]) and (FX_NAME.search(t["name"]) or any(FX_PLUG.search(f["name"]) for f in plugs.get(t["num"], [])))
def tr(n): return master if n == 0 else next((t for t in tracks if t["num"] == n), None)

RTA_F = [20 * 2 ** (k / 6) for k in range(61)]
def fake_level(n):
    if play["state"] != 1 or (tr(n) or {}).get("flags", 0) & 8 and n: return -150.0
    now = time.time()
    return -16 + 6 * math.sin(now * 2.3 + n) + 4 * math.sin(now * 7.1 + 2 * n) * (0.5 + 0.5 * math.sin(now * 0.7)) + random.uniform(-2, 2)
def fake_spec(n, lvl):
    now = time.time(); out = []
    for k, f in enumerate(RTA_F):
        tilt = -3.0 * math.log2(f / 1000); body = 8 * math.exp(-((math.log2(f / (60 + 40 * (n % 3))) / 1.2) ** 2)); roll = -max(0, math.log2(f / 9000)) * 18
        out.append(lvl - 16 + tilt * 0.4 + body + roll + 3 * math.sin(now * 3 + k * 0.7) + random.uniform(-1.5, 1.5))
    return out
def hexb(vals): return "".join("%02x" % max(0, min(255, int(round((v + 120) * 2)))) for v in vals)
ZSEQ = [0]
def fx_lines(n, with_params=True, only_fx=False):
    out = []
    tname = "MASTER" if n == 0 else tr(n)["name"]
    for f in plugs.get(n, []):
        out.append("|".join(map(str, ["FX", n, f["f"], tname, f["name"], 1 if f["enabled"] else 0, -1, 0, ""])))
        if not with_params or (only_fx and not FX_PLUG.search(f["name"])): continue
        for p in f["params"]:
            out.append("|".join(map(str, ["P", n, f["f"], p["i"], p["name"], "%.5f" % p["v"], fmt_of(p), p["opts"]])))
    return out
def chan_key(k, n):
    ZSEQ[0] += 1
    z = "Z|ok|44100|%d" % ZSEQ[0]
    if k == "c": return "^".join([z, "C|%d" % n] + fx_lines(n))
    lvl = fake_level(n) if n else -150
    out = [z]
    g = lvl
    for f in plugs.get(n, []):
        try: gr = float(f["gr"])
        except ValueError: continue
        if gr: gr = -abs(gr) * (0.6 + 0.4 * math.sin(time.time() * 3 + f["f"]))
        out.append("G|%d|%d|%.2f" % (n, f["f"], gr))
    if n:
        sp = fake_spec(n, lvl)
        out.append("M|%d|%d|%d|%d|%d" % (n, round(lvl * 10), round((g - 3) * 10), round((lvl + 1.5) * 10), round((g - 1.5) * 10)))
        out.append("R|%d|%s|%s" % (n, hexb(sp), hexb([v - 3 for v in sp])))
    return "^".join(out)

def track_line(t):
    now = time.time()
    if play["state"] == 1 and not (t["flags"] & 8) and t["vol"] > 0:
        base = -14 + 6 * math.sin(now * 1.7 + t["num"]) + random.uniform(-4, 4) + 20 * math.log10(max(t["vol"], 1e-6))
        peaks[t["num"]] = max(-150, min(3, base))
    else:
        peaks[t["num"]] = max(-150, peaks.get(t["num"], -150) - 6)
    pk = int(peaks[t["num"]] * 10)
    return "\t".join(map(str, ["TRACK", t["num"], t["name"], t["flags"], "%.6f" % t["vol"], "%.6f" % t["pan"], pk, pk, t["width"], 3, t["sendcnt"], t["recvcnt"], 0, t["color"]]))

def state_string():
    out = []
    for t in tracks:
        if is_fx_track(t): out += fx_lines(t["num"], True, True)
    for c in ack_order: out.append("A|%s|%s" % (c, acks[c]))
    return "^".join(out)

extp = {}
def handle(cmd):
    if cmd.startswith("SET/EXTSTATEPERSIST/") or (cmd.startswith("SET/EXTSTATE/") and not cmd.startswith("SET/EXTSTATE/IGREJA")):
        _, _, sec, key, val = cmd.split("/", 4); extp[(sec, key)] = urllib.parse.unquote(val); return ""
    if cmd.startswith("GET/EXTSTATE/") and not cmd.startswith("GET/EXTSTATE/IGREJA"):
        _, _, sec, key = cmd.split("/", 3); return "EXTSTATE\t%s\t%s\t%s" % (sec, key, extp.get((sec, key), ""))
    parts = cmd.split("/")
    if cmd == "TRACK": return "\n".join(track_line(t) for t in [master] + tracks)
    if cmd == "TRANSPORT":
        if play["state"] == 1: play["pos"] += time.time() - play["t"]
        play["t"] = time.time(); p = play["pos"]
        return "TRANSPORT\t%d\t%.6f\t0\t%d.%d.%02d\t%d.%d.%02d" % (play["state"], p, int(p / 2) + 1, int(p * 2) % 4 + 1, 0, int(p / 2) + 1, 1, 0)
    if cmd in ("1007", "1016"): play["state"] = 1 if cmd == "1007" else 0; play["t"] = time.time(); return ""
    if parts[0] == "GET" and parts[1] == "TRACK" and len(parts) == 5 and parts[3] == "SEND":
        tn, y = int(parts[2]), int(parts[4]); s = sends.get((tn, y))
        if not s: return "SEND\t%d\t%d\t0\t0.000000\t0.000000\t-1" % (tn, y)
        return "SEND\t%d\t%d\t%d\t%.6f\t%.6f\t%d" % (tn, y, s["flags"], s["vol"], s["pan"], s["other"])
    m = re.match(r"^GET/TRACK/(\d+)/B_MAINSEND$", cmd)
    if m: t = tr(int(m.group(1))); return "GET/TRACK/%s/B_MAINSEND\t%d" % (m.group(1), t["mainsend"] if t else 1)
    mc = re.match(r"^GET/EXTSTATE/IGREJA/([cm])(\d+)$", cmd)
    if mc:
        k, n = mc.group(1), int(mc.group(2))
        if n not in focus or time.time() - focus[n] > 6: return "EXTSTATE\tIGREJA\t%s%d\t" % (k, n)
        return "EXTSTATE\tIGREJA\t%s%d\t" % (k, n) + chan_key(k, n)
    m = re.match(r"^(GET|SET)/TRACK/(\d+)/B_PHASE(?:/(\d))?$", cmd)
    if m:
        if m.group(1) == "SET": phase_state[int(m.group(2))] = int(m.group(3)); return ""
        return "GET/TRACK/%s/B_PHASE\t%d" % (m.group(2), phase_state.get(int(m.group(2)), 0))
    if cmd.startswith("GET/EXTSTATE/IGREJA/state"): return "EXTSTATE\tIGREJA\tstate\t" + state_string()
    if cmd.startswith("GET/EXTSTATE/IGREJA/"): return "EXTSTATE\tIGREJA\t%s\t" % cmd.split("/")[-1]
    if cmd.startswith("SET/EXTSTATE/IGREJA/in/"):
        msg = urllib.parse.unquote(cmd[len("SET/EXTSTATE/IGREJA/in/"):])
        if os.environ.get("LOGCMD") and any(not c.startswith(("f.", "y.on")) for c in msg.partition("|")[2].split(",") if c): print("CMD", msg, flush=True)
        head, _, cmds = msg.partition("|"); client, _, seq = head.partition(":")
        for c in filter(None, cmds.split(",")):
            kind, rest = c.split(".", 1)
            addr, _, val = rest.partition("=")
            if kind in ("y", "l", "x", "q"): continue
            nums = [int(x) for x in addr.split(".")]
            if kind == "f": focus[nums[0]] = time.time(); continue
            for f in plugs.get(nums[0], []):
                if f["f"] != nums[1]: continue
                if kind == "b": f["enabled"] = val == "1"
                for p in f["params"]:
                    if len(nums) > 2 and p["i"] == nums[2]:
                        if kind == "p": p["v"] = float(val)
                        elif kind == "v": set_by_value(p, math.inf if val == "inf" else -math.inf if val == "-inf" else float(val))
        if client not in acks: ack_order.append(client)
        acks[client] = seq
        return ""
    if parts[0] == "SET" and parts[1] == "TRACK":
        t = tr(int(parts[2]))
        if not t: return ""
        if parts[3] == "VOL": t["vol"] = float(parts[4].rstrip("eg"))
        elif parts[3] == "PAN": t["pan"] = float(parts[4].rstrip("eg"))
        elif parts[3] == "WIDTH": t["width"] = "%.6f" % float(parts[4].rstrip("eg"))
        elif parts[3] == "MUTE": t["flags"] ^= 8
        elif parts[3] == "SEND":
            s = sends.get((t["num"], int(parts[4])))
            if s and parts[5] == "VOL": s["vol"] = float(parts[6].rstrip("eg"))
            elif s and parts[5] == "MUTE": s["flags"] ^= 8
    return ""

class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=ROOT, **k)
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path.startswith("/_/"):
            cmds = self.path[3:].split(";")
            body = "\n".join(filter(None, (handle(urllib.parse.unquote(c) if not c.startswith("SET/EXTSTATE") else c) for c in cmds))) + "\n"
            b = body.encode("utf-8")
            self.send_response(200); self.send_header("Content-Type", "text/plain; charset=utf-8"); self.send_header("Content-Length", str(len(b)))
            self.end_headers(); self.wfile.write(b); return
        return super().do_GET()

socketserver.ThreadingTCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("127.0.0.1", PORT), H) as s:
    print("mock aprisco on", PORT, "-", len(tracks), "tracks,", sum(len(v) for v in plugs.values()), "plugins", flush=True); s.serve_forever()
