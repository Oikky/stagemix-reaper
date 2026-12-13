# Servidor falso que imita a API web do REAPER + a ponte Lua, com os dados reais do projeto.
# Serve os arquivos de C:\REAPER SITE em http://127.0.0.1:8099/
import http.server, socketserver, urllib.parse, time, random, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))  # snapshots do projeto real ficam ao lado deste arquivo
ROOT = r"C:\REAPER SITE"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8099
BRIDGE = os.environ.get("BRIDGE", "1") == "1"

tracks = []
for line in open(os.path.join(HERE, "snap_tracks.txt"), encoding="utf-8"):
    t = line.rstrip("\n").split("\t")
    if t[0] != "TRACK": continue
    tracks.append(dict(num=int(t[1]), name=t[2], flags=int(t[3]), vol=float(t[4]), pan=float(t[5]),
                       width=t[8], panmode=t[9], sendcnt=int(t[10]), recvcnt=int(t[11]), hw=int(t[12]), color=int(t[13])))
sends = {}
for line in open(os.path.join(HERE, "snap_sends.txt"), encoding="utf-8"):
    t = line.rstrip("\n").split("\t")
    sends[(int(t[1]), int(t[2]))] = dict(flags=int(t[3]), vol=float(t[4]), pan=float(t[5]), other=int(t[6]))
# alguns envios com valor pra ficar mais real
for (tn, y), s in sends.items():
    if s["other"] in (33, 34, 35) and not s["flags"] & 8:
        s["vol"] = random.choice([0.0, 0.18, 0.32, 0.5])

MODES = ["Gemini", "Hydra", "Centaurus", "Sagittarius", "Great Annihilator", "Andromeda", "Lyra", "Capricorn",
         "Large Magellanic Cloud", "Triangulum", "Cirrus Minor", "Cirrus Major", "Aquarius Dry", "Pisces",
         "Scorpio", "Aquarius", "Libra", "Leo", "Virgo", "Pegasus", "Orion", "Fornax", "Hercules", "Draco", "Cassiopeia"]
SYNC = ["Free", "Msec", "Note", "Dotted", "Triplet"]

fx = []  # {t,f,track,name,enabled,params:[{i,name,v,fmt,opts}]}
raw = open(os.path.join(HERE, "snap_state.txt"), encoding="utf-8").read().rstrip("\n").split("\t", 3)[3]
cur = None
for ln in raw.split("^"):
    f = ln.split("|")
    if f[0] == "FX":
        cur = dict(t=int(f[1]), f=int(f[2]), track=f[3], name=f[4], enabled=f[5] == "1", params=[])
        fx.append(cur)
    elif f[0] == "P" and cur:
        p = dict(i=int(f[3]), name=f[4], v=float(f[5]), fmt=f[6], opts="")
        if BRIDGE and p["name"] == "Mode": p["opts"] = "~".join(MODES)
        if BRIDGE and p["name"] == "DelaySync": p["opts"] = "~".join(SYNC)
        cur["params"].append(p)

def fmt_param(p):
    v, n = p["v"], p["name"]
    if p["opts"]:
        o = p["opts"].split("~"); return o[round(v * (len(o) - 1))]
    if n == "Mode": return MODES[round(v * 24)]
    if n == "DelaySync": return SYNC[round(v * 4)]
    if n == "Delay_Ms": return "%.1f ms" % (v * 750)
    if n == "LowCut": return "%d Hz" % (10 * (2000 ** v))
    if n == "HighCut": return "%d Hz" % (200 * (100 ** v))
    if n == "ModRate": return "%.2f Hz" % (0.01 * (1000 ** v))
    if n == "DelayNote": return ["1/64", "1/32", "1/16", "1/8", "1/4", "1/2", "1/1"][min(6, int(v * 7))]
    if n == "Wet": return "%d" % round(v * 100)
    return "%.1f %%" % (v * 100)

acks, ack_order = {}, []
focus = {}
phase_state = {}
CH_PLUGS = {}
# Plugins dos canais com os nomes reais (lidos do REAPER em 2026-10-04: canal 1 - BUMBO = ReaEQ, ReaGate, ReaComp)
EQ_BANDS = [("Low Shelf", 0.14144, 0.5, 0.2), ("Band 2", 0.28951, 0.5, 0.5), ("Band 3", 0.50588, 0.48532, 0.245), ("High Shelf 4", 0.73935, 0.5, 0.2), ("High Pass 5", 0.19674, 0.5, 0.5)]
EQ_TYPES = ["0", "8", "8", "1", "4"]
def ch_plugins(n):
    if n not in CH_PLUGS:
        mk = lambda names: [dict(i=k, name=nm, v=val, opts="") for k, (nm, val) in enumerate(names)]
        eq = []
        for lab, fq, g, bw in EQ_BANDS: eq += [("Freq-" + lab, fq), ("Gain-" + lab, g), ("BW-" + lab, bw)]
        eq += [("Global Gain", 0.5), ("Wet", 1.0)]
        gate = mk([("Threshold", 0.045), ("Attack", 0.006), ("Release", 0.1), ("Pre-open", 0), ("Hold", 0.02), ("Lowpass", 1), ("Hipass", 0), ("SignIn", 0), ("AudIn", 0),
                   ("Dry", 0), ("Wet", 0.5), ("Noise level", 0), ("Hysteresis", 0.5), ("RMS size", 0), ("Wet", 1)])
        for q in gate:
            if q["name"] == "Wet" and q["i"] == 14: q["i"] = 22
        comp = mk([("Threshold", 0.1), ("Ratio", 0.0303), ("Attack", 0.006), ("Release", 0.1), ("Pre-comp", 0), ("resvd", 0), ("Lowpass", 1), ("Hipass", 0), ("SignIn", 0), ("AudIn", 0),
                   ("Dry", 0), ("Wet", 0.5), ("RMS size", 0.005), ("Knee", 0.25), ("Auto Make Up Gain", 0), ("Wet", 1)])
        for q in comp:
            if q["name"] == "Wet" and q["i"] == 15: q["i"] = 22
        order = [("VST: ReaEQ (Cockos)", mk(eq)), ("VST: ReaGate (Cockos)", gate), ("VST: ReaComp (Cockos)", comp)]
        if n % 2: order = [order[1], order[0], order[2]]   # canais ímpares: gate antes do EQ
        CH_PLUGS[n] = [dict(t=n, f=k, name=nm, enabled=not (nm.endswith("EQ (Cockos)") and False), params=ps) for k, (nm, ps) in enumerate(order)]
        for f in CH_PLUGS[n]:
            if "ReaEQ" in f["name"]: f["bon"] = ["1", "1", "1", "1", "1" if n == 4 else "0"]
    return CH_PLUGS[n]
EQF = [(0, 20.0), (0.14144, 100.0), (0.19674, 155.0), (0.28951, 300.0), (0.50588, 1203.6), (0.73935, 5000.0), (1, 24000.0)]
def eq_freq(v):
    for (v1, f1), (v2, f2) in zip(EQF, EQF[1:]):
        if v <= v2: return f1 * (f2 / f1) ** ((v - v1) / (v2 - v1))
    return 24000.0
def amp_db(v): return -math.inf if v <= 0 else 20 * math.log10(2 * v)
def ch_fmt(fxname, p, v=None):
    n = p["name"]; v = p["v"] if v is None else v
    sgn = lambda x, fmt="%+.1f": "-inf" if x == -math.inf else fmt % x
    if n.startswith("Freq-"): return "%.1f" % eq_freq(v)
    if n.startswith("Gain-") or n == "Global Gain": return sgn(amp_db(v), "%.1f")
    if n.startswith("BW-"): return "%.2f" % (4 * v)
    if n == "Threshold": return sgn(amp_db(v), "%.1f")
    if n in ("Wet", "Dry", "Hysteresis", "Noise level"):
        return "%d" % round(v * 100) if p["i"] == 22 or (n == "Wet" and "ReaEQ" in fxname) else sgn(amp_db(v))
    if n == "Ratio": return "inf" if v >= 1 else "%.1f" % (1 + 99 * v)
    if n in ("Attack", "Release", "Hold", "Pre-open"): return "%d" % round(v * 500)
    if n == "Knee": return "%.1f" % (v * 24)
    if n == "RMS size": return "%.1f" % (v * 1000)
    return "%d" % round(v)
def set_by_value(fxname, p, target):
    num = lambda v: (lambda s: -math.inf if "inf" in s and "-" in s else math.inf if "inf" in s else float(s))(ch_fmt(fxname, p, v))
    a, b = num(0), num(1)
    up = b > a
    if (up and target <= a) or (not up and target >= a): p["v"] = 0.0; return
    if (up and target >= b) or (not up and target <= b): p["v"] = 1.0; return
    def first(pred):
        lo, hi = 0.0, 1.0
        for _ in range(22):
            mid = (lo + hi) / 2
            if pred(num(mid)): hi = mid
            else: lo = mid
        return hi
    v1 = first(lambda x: x >= target if up else x <= target)
    v2 = first(lambda x: x > target if up else x < target)
    p["v"] = (v1 + v2) / 2
RTA_F = [20 * 2 ** (k / 6) for k in range(61)]
def fake_level(n):   # nível de entrada do canal (dB): segue o "play" e varia como música
    if play["state"] != 1: return -150.0
    now = time.time()
    return -18 + 7 * math.sin(now * 2.3 + n) + 5 * math.sin(now * 7.1 + 2 * n) * (0.5 + 0.5 * math.sin(now * 0.7)) + random.uniform(-2, 2)
def fake_spec(n, lvl):
    now = time.time(); out = []
    for k, f in enumerate(RTA_F):
        tilt = -3.0 * math.log2(f / 1000)                     # rosa
        body = 8 * math.exp(-((math.log2(f / (60 + 40 * (n % 3))) / 1.2) ** 2))  # peso nos graves
        roll = -max(0, math.log2(f / 9000)) * 18
        out.append(lvl - 16 + tilt * 0.4 + body + roll + 3 * math.sin(now * 3 + k * 0.7) + random.uniform(-1.5, 1.5))
    return out
def hexb(vals): return "".join("%02x" % max(0, min(255, int(round((v + 120) * 2)))) for v in vals)
ZSEQ = [0]
def chan_string(only=None):
    ZSEQ[0] += 1
    out = ["Z|ok|48000|%d" % ZSEQ[0] if BRIDGE else ""]
    now = time.time()
    for n, t0 in list(focus.items()):
        if now - t0 > 6: del focus[n]; continue
        if only is not None and n != only: continue
        out.append("C|%d" % n)
        lvl = fake_level(n)
        g = lvl
        for f in ch_plugins(n):
            out.append("|".join(map(str, ["FX", n, f["f"], "", f["name"], 1 if f["enabled"] else 0, -1, 0, ""])))
            for p in f["params"]:
                out.append("|".join(map(str, ["P", n, f["f"], p["i"], p["name"], "%.5f" % p["v"], ch_fmt(f["name"], p), ""])))
            if "ReaEQ" in f["name"]:
                out.append("E|%d|%d|%s|%s" % (n, f["f"], ",".join(EQ_TYPES), ",".join(f["bon"])))
            par = {p["name"]: p for p in reversed(f["params"])}
            if "ReaGate" in f["name"]:
                thr = amp_db(par["Threshold"]["v"])
                gr = 0 if g >= thr else 90
                out.append("G|%d|%d|%.2f" % (n, f["f"], gr)); g -= gr
            if "ReaComp" in f["name"]:
                thr = amp_db(par["Threshold"]["v"]); rp = par["Ratio"]["v"]; ratio = math.inf if rp >= 1 else 1 + 99 * rp
                gr = max(0.0, (g - thr) * (1 - 1 / ratio)) if g > thr else 0.0
                out.append("G|%d|%d|%.2f" % (n, f["f"], -gr)); g -= gr
        sp = fake_spec(n, lvl)
        out.append("M|%d|%d|%d|%d|%d" % (n, round(lvl * 10), round(max(-150, g) * 10), round((lvl + 1.5) * 10), round((max(-150, g) + 1.5) * 10)))
        out.append("R|%d|%s|%s" % (n, hexb(sp), hexb([v + (g - lvl) for v in sp])))
    return "^".join(out)
play = {"state": 0, "pos": 0.0, "t": time.time()}
peaks = {t["num"]: -150.0 for t in tracks}

def track_line(t):
    now = time.time()
    if play["state"] == 1 and not (t["flags"] & 8) and t["vol"] > 0:
        base = -14 + 6 * math.sin(now * 1.7 + t["num"]) + random.uniform(-4, 4) + 20 * math.log10(max(t["vol"], 1e-6))
        if t["num"] % 5 == 0: base -= 30
        peaks[t["num"]] = max(-150, min(3, base))
    else:
        peaks[t["num"]] = max(-150, peaks[t["num"]] - 6)
    pk = int(peaks[t["num"]] * 10)
    return "\t".join(map(str, ["TRACK", t["num"], t["name"], t["flags"], "%.6f" % t["vol"], "%.6f" % t["pan"], pk, pk,
                               t["width"], t["panmode"], t["sendcnt"], t["recvcnt"], t["hw"], t["color"]]))

def state_string():
    out = []
    if not BRIDGE: return ""
    for f in fx:
        out.append("|".join(map(str, ["FX", f["t"], f["f"], f["track"], f["name"], 1 if f["enabled"] else 0, -1, 0, ""])))
        for p in f["params"]:
            out.append("|".join(map(str, ["P", f["t"], f["f"], p["i"], p["name"], "%.5f" % p["v"], fmt_param(p), p["opts"]])))
    for c in ack_order: out.append("A|%s|%s" % (c, acks[c]))
    return "^".join(out)

def tr(n): return next((t for t in tracks if t["num"] == n), None)

extp = {}  # SET/EXTSTATEPERSIST (grupos de mute e cenas da página)
# começa com os grupos/cenas/botões do GitHub (preset/stagemix-config.ini), como a ponte faz
_ini = os.path.join(HERE, "..", "preset", "stagemix-config.ini")
if os.path.exists(_ini):
    for _l in open(_ini, encoding="utf-8"):
        if "=" in _l: _k, _v = _l.rstrip("\r\n").split("=", 1); extp[("STAGEMIX", _k)] = _v
def handle(cmd):
    if cmd.startswith("SET/EXTSTATEPERSIST/") or (cmd.startswith("SET/EXTSTATE/") and not cmd.startswith("SET/EXTSTATE/IGREJA")):
        _, _, sec, key, val = cmd.split("/", 4)
        extp[(sec, key)] = urllib.parse.unquote(val); return ""
    if cmd.startswith("GET/EXTSTATE/") and not cmd.startswith("GET/EXTSTATE/IGREJA"):
        _, _, sec, key = cmd.split("/", 3)
        return "EXTSTATE	%s	%s	%s" % (sec, key, extp.get((sec, key), ""))
    parts = cmd.split("/")
    if cmd == "TRACK": return "\n".join(track_line(t) for t in tracks)
    if cmd == "TRANSPORT":
        if play["state"] == 1: play["pos"] += time.time() - play["t"]
        play["t"] = time.time()
        p = play["pos"]
        return "TRANSPORT\t%d\t%.6f\t0\t%d.%d.%02d\t%d.%d.%02d" % (play["state"], p, int(p / 2) + 1, int(p * 2) % 4 + 1, 0, int(p / 2) + 1, 1, 0)
    if cmd in ("1007", "1016"):
        play["state"] = 1 if cmd == "1007" else 0; play["t"] = time.time(); return ""
    if parts[0] == "GET" and parts[1] == "TRACK" and len(parts) == 5 and parts[3] == "SEND":
        tn, y = int(parts[2]), int(parts[4])
        s = sends.get((tn, y))
        if not s: return "SEND\t%d\t%d\t0\t0.000000\t0.000000\t-1" % (tn, y)
        return "SEND\t%d\t%d\t%d\t%.6f\t%.6f\t%d" % (tn, y, s["flags"], s["vol"], s["pan"], s["other"])
    if cmd.startswith("GET/EXTSTATE/IGREJA/chan"):
        return "EXTSTATE	IGREJA	chan	" + (chan_string() if BRIDGE else "")
    mc = __import__("re").match(r"^GET/EXTSTATE/IGREJA/([cm])(\d+)$", cmd)
    if mc:   # c<N> = plugins do canal; m<N> = medidores (M, R, G)
        k, n = mc.group(1), int(mc.group(2))
        if not (BRIDGE and n in focus): return "EXTSTATE	IGREJA	%s%d	" % (k, n)
        lines = chan_string(n).split("^")
        keep = (lambda l: l[:2] in ("Z|", "M|", "R|", "G|")) if k == "m" else (lambda l: l[:2] not in ("M|", "R|", "G|"))
        return "EXTSTATE	IGREJA	%s%d	" % (k, n) + "^".join(l for l in lines if keep(l))
    m = __import__("re").match(r"^(GET|SET)/TRACK/(\d+)/B_PHASE(?:/(\d))?$", cmd)
    if m:
        if m.group(1) == "SET": phase_state[int(m.group(2))] = int(m.group(3)); return ""
        return "GET/TRACK/%s/B_PHASE	%d" % (m.group(2), phase_state.get(int(m.group(2)), 0))
    if cmd.startswith("GET/EXTSTATE/IGREJA/state"):
        return "EXTSTATE\tIGREJA\tstate\t" + state_string()
    if cmd.startswith("SET/EXTSTATE/IGREJA/in/"):
        if not BRIDGE: return ""
        msg = urllib.parse.unquote(cmd[len("SET/EXTSTATE/IGREJA/in/"):])
        if os.environ.get("LOGCMD") and any(not c.startswith("f.") for c in msg.partition("|")[2].split(",") if c): print("CMD", msg, flush=True)
        head, _, cmds = msg.partition("|")
        client, _, seq = head.partition(":")
        for c in filter(None, cmds.split(",")):
            kind, rest = c.split(".", 1)
            addr, val = rest.split("=")
            nums = [int(x) for x in addr.split(".")]
            if kind == "f": focus[nums[0]] = time.time(); continue
            for f in fx + [x for n in CH_PLUGS for x in CH_PLUGS[n]]:
                if f["t"] == nums[0] and f["f"] == nums[1]:
                    if kind == "p":
                        for p in f["params"]:
                            if p["i"] == nums[2]: p["v"] = float(val)
                    elif kind == "v":
                        for p in f["params"]:
                            if p["i"] == nums[2]: set_by_value(f["name"], p, float(val))
                    elif kind == "b": f["enabled"] = val == "1"
        if client not in acks: ack_order.append(client)
        acks[client] = seq
        return ""
    if parts[0] == "SET" and parts[1] == "TRACK":
        t = tr(int(parts[2]))
        if not t: return ""
        if parts[3] == "VOL": t["vol"] = float(parts[4].rstrip("eg"))
        elif parts[3] == "PAN": t["pan"] = float(parts[4].rstrip("eg"))
        elif parts[3] == "WIDTH": t["width"] = "%.6f" % float(parts[4].rstrip("eg"))
        elif parts[3] == "MUTE":
            v = parts[4]
            if v == "-1": t["flags"] ^= 8
            elif v == "1": t["flags"] |= 8
            else: t["flags"] &= ~8
        elif parts[3] == "SOLO": t["flags"] ^= 16
        elif parts[3] == "SEND":
            s = sends.get((t["num"], int(parts[4])))
            if s and parts[5] == "VOL": s["vol"] = float(parts[6].rstrip("eg"))
            elif s and parts[5] == "MUTE": s["flags"] ^= 8
        return ""
    return ""

class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=ROOT, **k)
    def log_message(self, *a): pass
    def translate_path(self, path):   # no REAPER os arquivos de pwa/ ficam na raiz do servidor
        p = super().translate_path(path)
        alt = os.path.join(ROOT, "pwa", os.path.basename(p))
        return alt if not os.path.exists(p) and os.path.exists(alt) else p
    def do_GET(self):
        if self.path.startswith("/_/"):
            cmds = self.path[3:].split(";")
            body = "\n".join(filter(None, (handle(urllib.parse.unquote(c) if not c.startswith("SET/EXTSTATE") else c) for c in cmds))) + "\n"
            b = body.encode("utf-8")
            self.send_response(200); self.send_header("Content-Type", "text/plain"); self.send_header("Content-Length", str(len(b)))
            self.end_headers(); self.wfile.write(b); return
        return super().do_GET()

socketserver.ThreadingTCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("127.0.0.1", PORT), H) as s:
    print("mock on", PORT, "bridge", BRIDGE); s.serve_forever()
