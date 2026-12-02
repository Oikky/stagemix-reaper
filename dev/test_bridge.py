# Testa o igreja_remote.lua fora do REAPER: roda o script no Lua 5.4 (lupa) com uma API "reaper" falsa.
# Uso: python dev/test_bridge.py
import os, re, sys, math, shutil, tempfile
from lupa.lua54 import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "reaper", "igreja_remote.lua")

class Track:
    def __init__(self, name, fx=()):
        self.name, self.fx, self.info, self.ext, self.sends = name, list(fx), {"I_NCHAN": 2, "B_MAINSEND": 1, "I_PERFFLAGS": 0, "B_MUTE": 0, "B_SOLO_DEFEAT": 0}, {}, []
        self.guid = "{%08X}" % (id(self) & 0xffffffff)

class FX:
    def __init__(self, name, params, enabled=True, gr=None, bands=None):
        self.name, self.params, self.enabled, self.offline, self.gr, self.bands = name, params, enabled, False, gr, bands

class P:
    def __init__(self, name, v, fmt):  # fmt: função normalizado -> texto
        self.name, self.v, self.fmt = name, v, fmt

def f_freq(v): return "%.1f" % (20 * (1200 ** (v ** 0.8)))
def f_gain(v): return "-inf" if v <= 0 else "%.1f" % (24 * (2 * v - 1) ** 3)
def f_bw(v): return "%.2f" % (0.1 + 3.9 * v)
def f_db(lo, hi): return lambda v: "%.1f" % (lo + (hi - lo) * v)
def f_ms(v): return "%d" % round(v * 500)
def f_wet(v): return "-inf" if v <= 0 else "%+.1f" % (20 * math.log10(2 * v))

def reaeq():
    ps = []
    for b in ["Low Shelf", "Band 2", "Band 3", "High Shelf 4", "High Pass 5"]:
        ps += [P("Freq-" + b, 0.3, f_freq), P("Gain-" + b, 0.5, f_gain), P("BW-" + b, 0.2, f_bw)]
    ps += [P("Global Gain", 0.5, f_gain), P("Bypass", 0, f_ms), P("Wet", 1, lambda v: "%d" % round(v * 100))]
    return FX("VST: ReaEQ (Cockos)", ps, bands=[("0", "1"), ("8", "1"), ("8", "1"), ("1", "1"), ("4", "0")])

def reagate():
    return FX("VST: ReaGate (Cockos)", [P("Threshold", 0.3, f_db(-60, 0)), P("Attack", 0.01, f_ms), P("Release", 0.1, f_ms), P("Hold", 0, f_ms),
              P("Dry", 0, f_wet), P("Wet", 0.5, f_wet), P("Hysteresis", 0.5, f_db(-6, 6)), P("Bypass", 0, f_ms), P("Wet", 1, lambda v: "%d" % round(v * 100))], gr=12.5)

def reacomp():
    return FX("VST: ReaComp (Cockos)", [P("Threshold", 0.6, f_db(-60, 0)), P("Ratio", 0.2, lambda v: "%.1f" % (1 + 99 * v)), P("Attack", 0, f_ms),
              P("Release", 0.1, f_ms), P("Knee", 0.2, f_db(0, 24)), P("Wet", 0.5, f_wet), P("Bypass", 0, f_ms), P("Wet", 1, lambda v: "%d" % round(v * 100))], gr=-3.25)

# Waves VST3: Bypass/Bank do plugin, parâmetros de verdade e ~130 falsos de MIDI CC (sem texto nenhum)
CC = lambda: [P("Control %d" % k, 0, lambda v: "") for k in range(130)]
TAIL = lambda: [P("Bypass", 0, lambda v: "normal"), P("Wet", 1, lambda v: "%d" % round(v * 100)), P("Delta", 0, lambda v: "normal")]
def f_hp(v): return "Out Hz" if v <= 0 else "%.1f Hz" % (20 + 330 * v)
def f_khz(v): return "%.2f kHz" % (0.2 + 2.3 * v)
def ssl_ev2():
    return FX("VST3: SSL EV2 Channel Mono (Waves)", [P("Bypass", 0, lambda v: "Off"), P("Bank", 0, lambda v: "Full Reset"), P("HP", 0, f_hp),
              P("HP On/Off", 0, lambda v: " "), P("LMF Freq", 0, f_khz), P("Comp Threshold", 0.2, f_db(10, -20))] + CC() + TAIL(), gr=-2.5)
def scheps():
    return FX("VST3: Scheps Omni Channel 2 Stereo (Waves)", [P("Bypass", 0, lambda v: "Off"), P("Gate:Threshold", 0.5, f_db(-144, 0)), P("Gate:Threshold R", 0.5, f_db(-144, 0)),
              P("Pre:Saturation On/Off ", 1, lambda v: "On "), P("Pre:Saturation On/Off  R", 1, lambda v: "On "), P("Change Notify", 0, lambda v: " ")] +
              [P("Insert #%d" % k, 0, lambda v: " ") for k in range(1, 50)] + TAIL())
def waves_l2(): return FX("VST3: L2 Stereo (Waves)", [P("Bypass", 0, lambda v: "Off"), P("Thresh Slider", 0.8, f_db(-30, 0))] + CC() + TAIL(), gr=-1.5)
def supermassive(): return FX("VST3: ValhallaSupermassive (Valhalla DSP, LLC)", [P("Mix", 1, lambda v: "%.1f %%" % (v * 100))])
def hreverb(): return FX("VST3: H-Reverb Stereo (Waves)", [P("Bypass", 0, lambda v: "Off"), P("Dry/Wet", 0.5, lambda v: "%d %%" % round(v * 100))] + CC() + TAIL())
def deesser(): return FX("VST3: RDeEsser Mono (Waves)", [P("Bypass", 0, lambda v: "Off"), P("Freq", 0.5, lambda v: "%d Hz" % round(2000 + 14000 * v))] + TAIL())
def timeadj(): return FX("JS: Time Adjustment Delay", [P("Delay Amount (ms)", 0.5, f_db(-1000, 1000))])

class World:
    def __init__(self):
        self.t = 1000.0
        self.ext = {}
        self.gmem = {}
        self.deferred = []
        self.tracks = [Track("BANDA"), Track("1 - BUMBO", [reaeq(), reagate(), reacomp()]), Track("2 - CAIXA", [reagate(), reaeq(), reacomp()]),
                       Track("3 - TOM", [reaeq()]), Track("ROOM", [deesser(), supermassive()]),
                       Track("4 - TOM 1", [timeadj(), ssl_ev2()]), Track("BATERA", [scheps()]), Track("DRUM VERB", [supermassive()]), Track("GATE VERB", [hreverb()])]
        self.master = Track("MASTER", [waves_l2()])
        self.jsfx_ok = True
        self.adds = []

    def api(self):
        W = self
        def tr_of(i): return W.tracks[int(i)] if 0 <= int(i) < len(W.tracks) else None
        def sendlist(tr, cat):
            if cat == 0: return tr.sends
            return [s for t in W.tracks for s in t.sends if s["dst"] is tr]
        def fxp(tr, f, p): return tr.fx[int(f)].params[int(p)]
        A = {
            "time_precise": lambda: W.t,
            "SetExtState": lambda sec, k, v, persist: W.ext.__setitem__((sec, k), v),
            "GetExtState": lambda sec, k: W.ext.get((sec, k), ""),
            "GetTrackName": lambda tr: (True, tr.name),
            "GetTrackGUID": lambda tr: tr.guid,
            "GetMasterTrack": lambda proj: W.master,
            "TrackFX_GetFXGUID": lambda tr, f: "%s-%d" % (tr.guid, id(tr.fx[int(f)]) & 0xffff),
            "TrackFX_GetCount": lambda tr: len(tr.fx),
            "TrackFX_GetFXName": lambda tr, f, buf: (True, tr.fx[int(f)].name),
            "TrackFX_GetEnabled": lambda tr, f: tr.fx[int(f)].enabled,
            "TrackFX_SetEnabled": lambda tr, f, e: setattr(tr.fx[int(f)], "enabled", bool(e)),
            "TrackFX_GetOffline": lambda tr, f: tr.fx[int(f)].offline,
            "TrackFX_SetOffline": lambda tr, f, e: setattr(tr.fx[int(f)], "offline", bool(e)),
            "TrackFX_GetPresetIndex": lambda tr, f: (-1, 0),
            "TrackFX_GetPreset": lambda tr, f, buf: (False, ""),
            "TrackFX_SetPresetByIndex": lambda tr, f, i: True,
            "TrackFX_GetNumParams": lambda tr, f: len(tr.fx[int(f)].params),
            "TrackFX_GetParamName": lambda tr, f, p, buf: (True, fxp(tr, f, p).name),
            "TrackFX_GetParamNormalized": lambda tr, f, p: fxp(tr, f, p).v,
            "TrackFX_SetParamNormalized": lambda tr, f, p, v: setattr(fxp(tr, f, p), "v", float(v)),
            "TrackFX_GetFormattedParamValue": lambda tr, f, p, buf: (True, fxp(tr, f, p).fmt(fxp(tr, f, p).v)),
            "TrackFX_FormatParamValueNormalized": lambda tr, f, p, v, buf: (True, fxp(tr, f, p).fmt(float(v))),
            "TrackFX_GetParameterStepSizes": lambda tr, f, p: (True, 1.0, 0, 0, False) if tr.fx[int(f)].name.startswith("JS:") else (False, 0, 0, 0, False),
            "TrackFX_GetParam": lambda tr, f, p: (fxp(tr, f, p).v, -1000.0, 1000.0) if tr.fx[int(f)].name.startswith("JS:") else (fxp(tr, f, p).v, 0.0, 1.0),
            "TrackFX_GetNamedConfigParm": W.named,
            "TrackFX_AddByName": W.addfx,
            "TrackFX_Delete": lambda tr, f: tr.fx.pop(int(f)) and True,
            "gmem_attach": lambda name: None,
            "gmem_read": lambda i: W.gmem.get(int(i), 0),
            "gmem_write": lambda i, v: W.gmem.__setitem__(int(i), v),
            "CountTracks": lambda proj: len(W.tracks),
            "GetTrack": lambda proj, i: tr_of(i),
            "GetSetMediaTrackInfo_String": W.trstr,
            "ValidatePtr2": lambda proj, ptr, typ: ptr in W.tracks or ptr is W.master,
            "InsertTrackAtIndex": lambda i, d: W.tracks.insert(int(i), Track("")),
            "GetMediaTrackInfo_Value": lambda tr, k: tr.info.get(k, 0),
            "SetMediaTrackInfo_Value": lambda tr, k, v: tr.info.__setitem__(k, v),
            "PreventUIRefresh": lambda n: None,
            "TrackList_AdjustWindows": lambda b: None,
            "CreateTrackSend": W.mksend,
            "GetTrackNumSends": lambda tr, cat: len(sendlist(tr, cat)),
            "GetTrackSendInfo_Value": lambda tr, cat, i, k: W.sendget(sendlist(tr, cat)[int(i)], k),
            "SetTrackSendInfo_Value": lambda tr, cat, i, k, v: sendlist(tr, cat)[int(i)].__setitem__(k, v),
            "RemoveTrackSend": W.rmsend,
            "Undo_CanUndo2": lambda proj: None,
            "DeleteExtState": lambda sec, k, persist: W.ext.pop((sec, k), None) and None,
            "defer": lambda fn: W.deferred.append(fn),
        }
        return A

    def named(self, tr, f, name):
        fx = tr.fx[int(f)]
        if name == "GainReduction_dB" and fx.gr is not None: return (True, "%.3f" % fx.gr)
        m = re.match(r"BAND(TYPE|ENABLED)(\d+)$", name)
        if m and fx.bands and int(m.group(2)) < len(fx.bands):
            return (True, fx.bands[int(m.group(2))][0 if m.group(1) == "TYPE" else 1])
        return (False, "")

    def addfx(self, tr, name, rec, inst):
        self.adds.append(name)
        if not self.jsfx_ok or not name.startswith("JS:IgrejaRemote/stagemix_rta"): return -1
        tr.fx.append(FX("JS: StageMix RTA (IgrejaRemote)", []))
        return len(tr.fx) - 1

    def trstr(self, tr, key, val, set_):
        if key == "P_NAME":
            if set_: tr.name = val
            return (True, tr.name)
        if key.startswith("P_EXT:"):
            if set_: tr.ext[key] = val
            return (key in tr.ext, tr.ext.get(key, ""))
        return (False, "")

    def mksend(self, src, dst):
        src.sends.append({"src": src, "dst": dst, "I_SENDMODE": 0, "D_VOL": 0.5, "I_SRCCHAN": 0, "I_DSTCHAN": 0, "B_MUTE": 0})
        return len(src.sends) - 1

    def sendget(self, s, k):
        if k == "P_SRCTRACK": return s["src"]
        if k == "P_DESTTRACK": return s["dst"]
        return s.get(k, 0)

    def rmsend(self, tr, cat, i):
        if cat == 0: tr.sends.pop(int(i)); return True
        s = [s for t in self.tracks for s in t.sends if s["dst"] is tr][int(i)]
        s["src"].sends.remove(s); return True

def run(world, lua, steps=3, dt=0.035):
    for _ in range(steps):
        world.t += dt
        world.gmem[1] = world.gmem.get(1, 0) + 1  # JSFX vivo
        q, world.deferred = world.deferred, []
        for fn in q: fn()

def chan(world):   # "chan" + as chaves de cada canal aberto ("c3", "c23"...)
    out = [l for l in world.ext.get(("IGREJA", "chan"), "").split("^") if l.startswith("Z|")]
    for (sec, k), v in sorted(world.ext.items()):
        if sec == "IGREJA" and re.match(r"m\d+$", k): out += [l for l in v.split("^") if not l.startswith("Z|")]
        if sec == "IGREJA" and re.match(r"c\d+$", k): out += [l for l in v.split("^") if l[:2] not in ("Z|", "M|", "R|")]
    return out

def send_cmd(world, seq, cmds): world.ext[("IGREJA", "in")] = "cltest:%d|%s" % (seq, cmds)

def main():
    tmp = tempfile.mkdtemp()
    path = os.path.join(tmp, "igreja_remote.lua")
    shutil.copy(SRC, path)
    cfgfile = os.path.join(tmp, "stagemix_config.ini")
    with open(cfgfile, "w", encoding="utf-8") as fh: fh.write('g=@1\ng~1=[{"n":"INPUT","m":["c1"],"on":1}]\nsl=[]\n')
    W = World()
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.globals().reaper = lua.table_from(W.api())
    W.gmem[0] = 7301; W.gmem[2] = 48000
    lua.execute('dofile(...)', path.replace("\\", "/"))
    ok = True
    def check(cond, msg):
        nonlocal ok
        print(("OK   " if cond else "FAIL ") + msg)
        ok = ok and cond

    run(W, lua)
    st = W.ext.get(("IGREJA", "state"), "")
    check("FX|5|0|ROOM" in st, "state publica o bus ROOM")
    check(not any(t.ext.get("P_EXT:IgrejaRemote") for t in W.tracks), "sem canal aberto não cria a track do analisador")

    send_cmd(W, 1, "f.2=1")
    run(W, lua)
    rt = [t for t in W.tracks if t.ext.get("P_EXT:IgrejaRemote") == "rta"]
    check(len(rt) == 1 and W.tracks[-1] is rt[0], "cria a track 'StageMix RTA' no fim")
    rt = rt[0]
    check(rt.name == "StageMix RTA" and rt.info["I_NCHAN"] == 16 and rt.info["B_MAINSEND"] == 0 and rt.info["I_PERFFLAGS"] & 2 and rt.info["B_SOLO_DEFEAT"] == 1,
          "track do analisador: 16 canais, sem saída, sem FX antecipado, solo defeat")
    check(len(rt.fx) == 1 and "StageMix RTA" in rt.fx[0].name, "JSFX inserido")
    bumbo = W.tracks[1]
    snd = sorted((s["I_SENDMODE"], s["I_DSTCHAN"], s["D_VOL"]) for s in bumbo.sends if s["dst"] is rt)
    check(snd == [(1, 0, 1), (3, 2, 1)], "BUMBO manda pré-FX (1/2) e pós-FX (3/4) pro analisador: %s" % snd)
    check(W.gmem.get(8) == 2, "slot 0 = canal 2 no gmem")

    # JSFX "medindo"
    W.gmem[100] = 0.5; W.gmem[101] = 0.25; W.gmem[103] = 0.6; W.gmem[104] = 0.3
    for b in range(61): W.gmem[110 + b] = -40 - b * 0.5; W.gmem[180 + b] = -30
    run(W, lua)
    c = chan(W)
    m = [x for x in c if x.startswith("M|2|")]
    check(m == ["M|2|-60|-120|-44|-105"], "linha M: picos pré/pós com queda e exatos, em dB x10: %s" % m)
    seq0 = W.gmem.get(24, 0); run(W, lua, steps=3)
    check(W.gmem.get(24, 0) == seq0 + 3, "a ponte avisa o JSFX a cada leitura (contador gmem[24])")
    W.gmem[103] = 0.05
    run(W, lua, steps=4, dt=0.035)
    m = [x for x in chan(W) if x.startswith("M|2|")]
    check(m and m[0].split("|")[4] == "-44", "pico exato fica 300 ms mesmo se o JSFX zerar: %s" % m)
    run(W, lua, steps=12, dt=0.035)
    m = [x for x in chan(W) if x.startswith("M|2|")]
    check(m and m[0].split("|")[4] == "-260", "depois de 300 ms vale o pico novo (-26 dB): %s" % m)
    check(("IGREJA", "m2") in W.ext and "M|2|" in W.ext[("IGREJA", "m2")] and "G|2|" not in W.ext[("IGREJA", "c2")], "medidores na chave m2 (a c2 só leva cópia de M/R pra página antiga)")
    r = [x for x in c if x.startswith("R|2|")]
    check(len(r) == 1 and len(r[0].split("|")[2]) == 122 and r[0].split("|")[2][:2] == "a0" and r[0].split("|")[3][:2] == "b4",
          "linha R com 61 bandas em hex (pré começa em -40 dB = a0, pós -30 dB = b4)")
    g = sorted(x for x in c if x.startswith("G|2|"))
    check(g == ["G|2|1|12.50", "G|2|2|-3.25"], "GR do ReaGate e ReaComp: %s" % g)
    e = [x for x in c if x.startswith("E|2|")]
    check(e == ["E|2|0|0,8,8,1,4|1,1,1,1,0"], "bandas do ReaEQ: %s" % e)
    check(any(x.startswith("Z|ok|48000|") for x in c), "status do analisador ok")
    check(("IGREJA", "c2") in W.ext and "P|2|0|0|Freq-Low Shelf" in W.ext[("IGREJA", "c2")], "dados do canal na chave c2")
    check("P|2|0|0|Freq-Low Shelf" in W.ext[("IGREJA", "chan")] and "C|2" in W.ext[("IGREJA", "chan")], "chave antiga 'chan' continua completa (página antiga)")

    # ajuste por valor (Hz) com escala não linear
    send_cmd(W, 2, "v.2.0.3=440")
    run(W, lua)
    hz = float(bumbo.fx[0].params[3].fmt(bumbo.fx[0].params[3].v))
    check(abs(hz - 440) < 1, "v.2.0.3=440 deixa a Freq-Band 2 em %.1f Hz" % hz)
    send_cmd(W, 3, "v.2.0.1=-6")
    run(W, lua)
    gdb = float(bumbo.fx[0].params[1].fmt(bumbo.fx[0].params[1].v))
    check(abs(gdb + 6) < 0.15, "v.2.0.1=-6 deixa o Gain-Low Shelf em %.1f dB" % gdb)
    send_cmd(W, 4, "v.2.0.1=99")
    run(W, lua)
    check(bumbo.fx[0].params[1].v == 1, "valor acima do máximo vai pro fim da escala")
    send_cmd(W, 41, "v.2.2.1=inf,v.2.1.4=-inf")
    run(W, lua)
    check(bumbo.fx[2].params[1].v == 1 and bumbo.fx[1].params[4].v == 0, "v=inf leva a razão ao máximo e v=-inf leva o Dry a -inf")
    send_cmd(W, 42, "v.2.2.1=4")
    run(W, lua)
    check(abs(float(bumbo.fx[2].params[1].fmt(bumbo.fx[2].params[1].v)) - 4) < 0.06, "razão 4:1 por valor")

    # troca de canal: o antigo continua até o tempo de foco acabar
    send_cmd(W, 5, "f.3=1")
    run(W, lua)
    check(W.gmem.get(8) == 2 and W.gmem.get(9) == 3, "canal 3 ganha o slot 1 e o 2 continua no 0")
    caixa = W.tracks[2]
    check(sorted((s["I_SENDMODE"], s["I_DSTCHAN"]) for s in caixa.sends if s["dst"] is rt) == [(1, 4), (3, 6)], "CAIXA manda para os canais 5-8")
    for i in range(6, 12):
        send_cmd(W, i, "f.3=1")
        run(W, lua, steps=30, dt=0.035)
    check(W.gmem.get(8) == 0 and not any(s["dst"] is rt for s in bumbo.sends), "depois de 6 s sem pedido, o BUMBO sai do analisador")
    check(any(s["dst"] is rt for s in caixa.sends), "CAIXA continua")
    check(("IGREJA", "c2") not in W.ext and ("IGREJA", "c3") in W.ext, "chave c2 apagada quando o canal sai de foco")
    check(("IGREJA", "m2") not in W.ext and ("IGREJA", "m3") in W.ext, "chave m2 apagada junto")

    # recarregar o JSFX do analisador
    n_add = len(W.adds)
    send_cmd(W, 30, "x.rta=1")
    run(W, lua, steps=3)
    check(len(W.adds) == n_add + 1 and len(rt.fx) == 1, "x.rta=1 apaga e insere o JSFX de novo")

    # usuário mexeu no envio: a ponte conserta
    for s in caixa.sends:
        if s["dst"] is rt: s["B_MUTE"] = 1
    run(W, lua, steps=70)
    check(sorted((s["I_SENDMODE"], s["I_DSTCHAN"], s["B_MUTE"]) for s in caixa.sends if s["dst"] is rt) == [(1, 4, 0), (3, 6, 0)], "envio mutado é refeito")

    # JSFX não carrega
    W2 = World(); W2.jsfx_ok = False
    lua2 = LuaRuntime(unpack_returned_tuples=True)
    lua2.globals().reaper = lua2.table_from(W2.api())
    lua2.execute('dofile(...)', path.replace("\\", "/"))
    send_cmd(W2, 1, "f.2=1"); run(W2, lua2)
    check(any(x.startswith("Z|nofx") for x in chan(W2)), "sem o JSFX: status nofx (%s)" % [x for x in chan(W2) if x.startswith("Z|")])

    # preset novo (Waves)
    st = W.ext.get(("IGREJA", "state"), "")
    check("FX|8|0|DRUM VERB" in st and "FX|9|0|GATE VERB" in st, "buses DRUM VERB (Supermassive) e GATE VERB (H-Reverb) entram nos efeitos")
    check("|4 - TOM 1|" not in st and "|BATERA|" not in st, "canal com Time Adjustment Delay e bus BATERA não viram efeito")
    check("FX|5|0|ROOM|VST3: RDeEsser" in st and "P|5|0|" not in st and "P|5|1|0|Mix" in st, "state: de-esser do ROOM sem parâmetros, Supermassive com")
    check("P|9|0|1|Dry/Wet" in st and "Control 3" not in st, "state: H-Reverb sem os parâmetros falsos de MIDI CC")
    send_cmd(W, 50, "f.6=1,f.7=1,f.0=1"); run(W, lua)
    c6 = W.ext.get(("IGREJA", "c6"), "")
    ps = [l.split("|")[4] for l in c6.split("^") if l.startswith("P|6|1|")]
    check(ps == ["HP", "HP On/Off", "LMF Freq", "Comp Threshold", "Wet"], "SSL EV2: só os parâmetros de verdade (%s)" % ps)
    ta = [l for l in c6.split("^") if l.startswith("P|6|0|0|")]
    check(ta and ta[0].endswith("|"), "Time Adjustment Delay (JS, passo 1 ms em -1000…1000) não vira chave de 2 posições: %s" % ta)
    c7 = W.ext.get(("IGREJA", "c7"), "")
    ps = [l.split("|")[4] for l in c7.split("^") if l.startswith("P|7|0|")]
    check(ps == ["Gate:Threshold", "Pre:Saturation On/Off ", "Wet"], "Scheps: sem Insert #, Change Notify e lado R duplicado (%s)" % ps)
    c0 = W.ext.get(("IGREJA", "c0"), "")
    check("FX|0|0|MASTER|VST3: L2 Stereo" in c0 and "P|0|0|1|Thresh Slider" in c0, "f.0 publica os plugins do master na chave c0")
    check("G|0|0|-1.50" in W.ext.get(("IGREJA", "m0"), ""), "GR do L2 no master (m0)")
    tom = W.tracks[5]
    send_cmd(W, 51, "v.6.1.2=120"); run(W, lua)
    hz = tom.fx[1].params[2].fmt(tom.fx[1].params[2].v)
    check(abs(float(hz.split()[0]) - 120) < 1, "HP do SSL (zero = 'Out') ajusta por valor: %s" % hz)
    send_cmd(W, 52, "v.6.1.2=5"); run(W, lua)
    check(tom.fx[1].params[2].fmt(tom.fx[1].params[2].v) != "Out Hz", "valor abaixo do mínimo para no primeiro número (não desliga o HP)")
    send_cmd(W, 53, "v.6.1.4=820"); run(W, lua)
    khz = tom.fx[1].params[4].fmt(tom.fx[1].params[4].v)
    check(abs(float(khz.split()[0]) - 0.82) < 0.006, "frequência em kHz por valor: %s" % khz)
    send_cmd(W, 54, "p.0.0.1=0.5"); run(W, lua)
    check(abs(W.master.fx[0].params[1].v - 0.5) < 1e-6, "p.0.… mexe no plugin do master")

    # grupos/cenas vindos do GitHub
    check(W.ext.get(("STAGEMIX", "g")) == "@1" and W.ext.get(("STAGEMIX", "g~1")) == '[{"n":"INPUT","m":["c1"],"on":1}]', "stagemix_config.ini aplicado no ExtState STAGEMIX")
    W.ext[("STAGEMIX", "g")] = "@2"; run(W, lua, steps=60)
    check(W.ext[("STAGEMIX", "g")] == "@2", "mudança feita no site depois não é desfeita pelo mesmo arquivo")
    with open(cfgfile, "a", encoding="utf-8") as fh: fh.write("lk=[1]\n")
    run(W, lua, steps=60)
    check(W.ext[("STAGEMIX", "g")] == "@1" and W.ext.get(("STAGEMIX", "lk")) == "[1]", "versão nova do arquivo é aplicada sem reiniciar")

    # recarga automática quando o arquivo muda
    owner = W.ext[("IGREJA", "owner")]
    with open(path, "a", encoding="utf-8") as fh: fh.write("\n-- teste\n")
    run(W, lua, steps=60)
    check(W.ext[("IGREJA", "owner")] != owner, "arquivo salvo de novo: a versão nova assume sozinha")
    n_loops = len(W.deferred)
    check(n_loops == 1, "só um loop rodando depois da recarga (%d)" % n_loops)
    send_cmd(W, 20, "f.3=1"); run(W, lua, steps=5)
    check(any(x.startswith("M|3|") for x in chan(W)), "versão nova publica as medições")

    # arquivo com erro de sintaxe: continua a versão atual
    owner = W.ext[("IGREJA", "owner")]
    with open(path, "a", encoding="utf-8") as fh: fh.write("\nlocal x = = 1\n")
    run(W, lua, steps=60)
    check(W.ext[("IGREJA", "owner")] == owner and len(W.deferred) == 1, "arquivo com erro: segue rodando a versão anterior")
    print("\nTUDO OK" if ok else "\nFALHOU")
    sys.exit(0 if ok else 1)

main()
