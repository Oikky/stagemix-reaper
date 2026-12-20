-- Igreja Remote: ponte entre as páginas web (stagemix.html / igreja.html) e os plugins do REAPER.
-- A API web nativa não controla parâmetros de FX; este script lê comandos via ExtState
-- e publica o estado dos plugins dos buses de efeito e do canal aberto na página.
-- Também cuida do analisador (RTA e medidores de entrada/GR/saída das telas de canal).

local SECTION = "IGREJA"

-- Buses de efeito (aba FX): nome com VERB/DELAY/ROOM... ou com um plugin de reverb/delay (nunca um canal "N - NOME").
-- Igual ao isFxBus da página.
local FX_NAME_PATTERNS = { "VERB", "DELAY", "ROOM", "ECHO", "HALL", "PLATE" }
local FX_PLUGIN_PATTERNS = { "supermassive", "h%-reverb", "h%-delay", "valhalla" }
-- Parâmetros que nunca vão pra página: os do próprio REAPER (Bypass/Delta), o banco de presets dos Waves
-- (trocar apaga a regulagem) e os de controle interno do Scheps Omni Channel ("Insert #1"… ~1600 deles).
local HIDDEN_PARAMS = { ["Bypass"]=true, ["Delta"]=true, ["Bank"]=true, ["Change Notify"]=true, ["Change Notify Insert"]=true }
local PUBLISH_INTERVAL = 0.1 -- parâmetros dos plugins 10x/s (na hora quando chega comando); medidores todo ciclo (~30x/s)

local SELF = ((debug.getinfo(1, "S") or {}).source or ""):gsub("^@", "")
local my_id = tostring(reaper.time_precise()) .. tostring(math.random(1e6))
reaper.SetExtState(SECTION, "owner", my_id, false)

-- Grupos de mute, cenas e links do site vindos do GitHub (preset/stagemix-config.ini, publicado ao lado deste arquivo).
-- Aplica uma vez por versão do arquivo: o que for mudado no site depois continua valendo até chegar uma versão nova.
local function import_cfg()
  local fh = io.open((SELF:match("^(.*)[/\\]") or ".") .. "/stagemix_config.ini", "rb")
  if fh then
    local s = fh:read("*a"); fh:close()
    local h = 0
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 4294967296 end
    local ver = #s .. ":" .. h
    if s ~= "" and reaper.GetExtState("STAGEMIX", "_importado") ~= ver then
      for k, v in s:gmatch("([^\r\n=]+)=([^\r\n]*)") do reaper.SetExtState("STAGEMIX", k, v, true) end
      reaper.SetExtState("STAGEMIX", "_importado", ver, true)
    end
  end
end
import_cfg()

local last_msg = reaper.GetExtState(SECTION, "in") -- ignora comando antigo que ficou na memória
local acks, ack_order = {}, {}
local last_publish = 0
local option_cache = {}

local function clean(s)
  return (tostring(s or ""):gsub("[|%^~]", " "))
end

local function is_fx_plugin(fxname)
  local low = fxname:lower()
  for _, pat in ipairs(FX_PLUGIN_PATTERNS) do if low:find(pat) then return true end end
  return false
end

local function is_fx_track(track)
  local _, name = reaper.GetTrackName(track)
  if name:find("^%d+%s*%-") or name:find("^StageMix ") then return false end
  local up = name:upper()
  for _, pat in ipairs(FX_NAME_PATTERNS) do if up:find(pat, 1, true) then return true end end
  for f = 0, reaper.TrackFX_GetCount(track) - 1 do
    local _, fxname = reaper.TrackFX_GetFXName(track, f, "")
    if is_fx_plugin(fxname) then return true end
  end
  return false
end

-- número da API web -> track (0 = master)
local function track_of(n)
  if n == 0 then return reaper.GetMasterTrack(0) end
  return n and reaper.GetTrack(0, n - 1)
end

-- Lista dos parâmetros de verdade de cada plugin (calculada uma vez por plugin).
-- Os VST3 da Waves trazem ~130 parâmetros falsos de MIDI CC ("Control 14", "Sustain Pedal"...) que não mostram
-- valor nenhum; o Scheps Omni Channel tem 1951 parâmetros. Fora isso, o lado R de parâmetros duplicados
-- ("Gate:Threshold R") some quando o L existe: com o Link ligado o plugin acompanha sozinho.
local param_lists = {}
local function real_params(track, f)
  local n = reaper.TrackFX_GetNumParams(track, f)
  local key = reaper.TrackFX_GetFXGUID(track, f) .. "|" .. n
  local list = param_lists[key]
  if list then return list end
  list = {}
  local names, byname = {}, {}
  for p = 0, n - 1 do
    local _, name = reaper.TrackFX_GetParamName(track, f, p, "")
    names[p] = name
    if not HIDDEN_PARAMS[name] and not name:find("^Insert") then
      local _, a = reaper.TrackFX_FormatParamValueNormalized(track, f, p, 0, "")
      local _, b = reaper.TrackFX_FormatParamValueNormalized(track, f, p, 1, "")
      if a ~= "" or b ~= "" then byname[name] = true; list[#list + 1] = p end
    end
  end
  local out = {}
  for _, p in ipairs(list) do
    local name = names[p]
    if not (name:sub(-2) == " R" and byname[name:sub(1, -3)]) then out[#out + 1] = { p = p, name = name } end
  end
  param_lists[key] = out
  return out
end

-- número dentro do texto formatado de um parâmetro ("1203.6", "-0.3", "+0.0", "-inf", "1.2k")
local function fmt_number(s)
  if not s then return nil end
  -- "inf" antes dos dígitos: o Ratio do ReaComp mostra "inf :1" e o "1" virava o número (o Ratio não mexia)
  if s:lower():find("inf", 1, true) then return s:find("-", 1, true) and -math.huge or math.huge end
  local m = s:match("[-+]?%d+%.?%d*")
  local n = m and tonumber(m)
  if not n then return nil end
  if s:find("%d%s*[kK]") then n = n * 1000 end
  return n
end

-- Alguns VST3 (ex.: Mode do Supermassive) não informam o passo do parâmetro.
-- Nesse caso varre o parâmetro só formatando o texto (não muda o valor) e conta os textos distintos.
-- Só aceita se cada opção cair exatamente em i/(n-1), que é como a página envia.
local SCAN_STEPS = 240
local SCANS_PER_PUBLISH = 2 -- espalha a varredura por vários ciclos para não pesar no REAPER
local scan_budget = 0

local function scan_options(track, f, p)
  local labels, last = {}, nil
  for i = 0, SCAN_STEPS do
    local ok, txt = reaper.TrackFX_FormatParamValueNormalized(track, f, p, i / SCAN_STEPS, "")
    if not ok then return nil end
    if txt ~= last then
      if #labels >= 64 then return nil end -- contínuo
      labels[#labels + 1] = txt
      last = txt
    end
  end
  local n = #labels
  if n < 2 then return nil end
  for i = 0, n - 1 do
    local _, txt = reaper.TrackFX_FormatParamValueNormalized(track, f, p, i / (n - 1), "")
    if txt ~= labels[i + 1] then return nil end
  end
  for i = 1, n do labels[i] = clean(labels[i]) end
  return labels
end

-- Lista de opções para parâmetros discretos (ex.: Mode do Supermassive)
local function param_options(track, f, p, fxname)
  local key = reaper.GetTrackGUID(track) .. "|" .. f .. "|" .. p .. "|" .. fxname
  if option_cache[key] ~= nil then return option_cache[key] end
  local opts = ""
  local ok, step, _, _, istoggle = reaper.TrackFX_GetParameterStepSizes(track, f, p)
  if ok and not istoggle and step and step > 0 then
    -- o passo vem na unidade do parâmetro: nos JS (ex.: Time Adjustment Delay, -1000…1000 ms, passo 1) não é 0..1
    local _, mn, mx = reaper.TrackFX_GetParam(track, f, p)
    local range = (mn and mx and mx > mn) and (mx - mn) or 1
    local n = math.floor(range / step + 0.5) + 1
    if n >= 2 and n <= 64 then
      local list = {}
      for i = 0, n - 1 do
        local _, txt = reaper.TrackFX_FormatParamValueNormalized(track, f, p, i / (n - 1), "")
        list[#list + 1] = clean(txt)
      end
      opts = table.concat(list, "~")
    end
  else
    if scan_budget <= 0 then return "" end -- tenta no próximo ciclo
    scan_budget = scan_budget - 1
    local list = scan_options(track, f, p)
    if list then opts = table.concat(list, "~") end
  end
  option_cache[key] = opts
  return opts
end

-- Ajuste pelo valor mostrado (Hz, dB...): procura o valor normalizado que dá esse texto.
-- Usado pelas bolinhas do EQ, para o ponto seguir o dedo mesmo com escala não linear no plugin.
local function set_by_value(track, f, p, target)
  local function at(v)
    local ok, s = reaper.TrackFX_FormatParamValueNormalized(track, f, p, v, "")
    return ok and fmt_number(s) or nil
  end
  -- pontas sem número (o HP do SSL EV2 mostra "Out" no zero): a faixa útil começa no primeiro valor com número
  local n0, n1 = 0, 1
  for _, v in ipairs({ 0, 0.001, 0.005, 0.01, 0.02, 0.05 }) do if at(v) then n0 = v; break end end
  for _, v in ipairs({ 1, 0.999, 0.995, 0.99, 0.98, 0.95 }) do if at(v) then n1 = v; break end end
  local a, b = at(n0), at(n1)
  if not a or not b or a == b then return end
  local up = b > a
  if (up and target <= a) or (not up and target >= a) then reaper.TrackFX_SetParamNormalized(track, f, p, n0) return end
  if (up and target >= b) or (not up and target <= b) then reaper.TrackFX_SetParamNormalized(track, f, p, n1) return end
  -- primeiro ponto que mostra o alvo e primeiro que já passa dele: o meio dos dois mostra o alvo com folga
  local function first(pred)
    local lo, hi = n0, n1
    for _ = 1, 22 do
      local mid = (lo + hi) / 2
      local v = at(mid)
      if v == nil then return nil end
      if pred(v) then hi = mid else lo = mid end
    end
    return hi
  end
  local v1 = first(function(v) if up then return v >= target end return v <= target end)
  local v2 = first(function(v) if up then return v > target end return v < target end)
  if v1 and v2 then reaper.TrackFX_SetParamNormalized(track, f, p, (v1 + v2) / 2) end
end

local focus = {}          -- canal -> último pedido da página
local FOCUS_TIMEOUT = 6   -- segundos sem pedido e o canal para de ser publicado
local published = {}      -- canais com chave "c<N>" (plugins) publicada
local mpublished = {}     -- canais com chave "m<N>" (medidores) publicada
local publish_seq = 0     -- muda a cada publicação: a página sabe se a ponte está viva
local pk_hist = {}        -- slot -> picos exatos dos últimos HOLD_S segundos
local last_mr = {}        -- canal -> últimas linhas M e R (cópia na chave c<N> pra página antiga)
local HOLD_S = 0.3        -- a página lê pelo menos a cada 300 ms: nenhum pico se perde

-- ===== Analisador =====
-- Uma track escondida "StageMix RTA" com o JSFX stagemix_rta.jsfx recebe envios pré-FX e pós-FX
-- dos canais abertos na página (até 4 ao mesmo tempo). A cadeia de plugins dos canais não muda.
local RTA_NAME = "StageMix RTA"
local RTA_TAG = "rta"
local RTA_FX_NAMES = { "JS:IgrejaRemote/stagemix_rta.jsfx", "JS:IgrejaRemote/stagemix_rta", "JS:StageMix RTA (IgrejaRemote)" }
local RTA_SLOTS = 4
local RTA_BANDS = 61
reaper.gmem_attach("IgrejaRemote")
for s = 0, RTA_SLOTS - 1 do reaper.gmem_write(8 + s, 0) end
local slots = {}          -- slot (0..3) -> canal
local slot_gen = math.floor(reaper.gmem_read(16) or 0) + 100
local rta_tr, rta_fx_ok = nil, false
local last_beat, beat_at = -1, 0
local next_sync = 0
local HEX = {}
for i = 0, 255 do HEX[i] = string.format("%02x", i) end

local function guid(tr) return tr and reaper.GetTrackGUID(tr) or "" end

local function is_rta_track(tr)
  local ok, tag = reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:IgrejaRemote", "", false)
  return ok and tag == RTA_TAG
end

local function find_rta_track()
  if rta_tr and reaper.ValidatePtr2(0, rta_tr, "MediaTrack*") and is_rta_track(rta_tr) then return rta_tr end
  rta_tr = nil
  for t = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, t)
    if is_rta_track(tr) then rta_tr = tr; return tr end
  end
end

-- Reconhece o analisador pelo nome ou pelo arquivo (o nome mostrado pode ser o caminho do .jsfx). Se achar
-- mais de um, fica só o primeiro: na cantata (20/12/2026) a track tinha 21 cópias, todas calculando.
local function is_rta_fx(tr, f)
  local _, name = reaper.TrackFX_GetFXName(tr, f, "")
  local _, ident = reaper.TrackFX_GetNamedConfigParm(tr, f, "fx_ident")
  local s = (name or "") .. "|" .. (ident or "")
  return s:find("StageMix RTA", 1, true) or s:find("stagemix_rta", 1, true)
end
local function rta_fx_index(tr)
  local found = -1
  for f = reaper.TrackFX_GetCount(tr) - 1, 0, -1 do
    if is_rta_fx(tr, f) then
      if found >= 0 then reaper.TrackFX_Delete(tr, found) end
      found = f
    end
  end
  return found
end

local function ensure_rta_track()
  local tr = find_rta_track()
  if not tr then
    local idx = reaper.CountTracks(0) -- no fim: não muda a numeração dos canais
    reaper.PreventUIRefresh(1)
    reaper.InsertTrackAtIndex(idx, false)
    tr = reaper.GetTrack(0, idx)
    reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", RTA_NAME, true)
    reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:IgrejaRemote", RTA_TAG, true)
    reaper.SetMediaTrackInfo_Value(tr, "B_SHOWINTCP", 0)
    reaper.SetMediaTrackInfo_Value(tr, "B_SHOWINMIXER", 0)
    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    rta_tr = tr
  end
  local function want(key, v) if reaper.GetMediaTrackInfo_Value(tr, key) ~= v then reaper.SetMediaTrackInfo_Value(tr, key, v) end end
  if reaper.GetMediaTrackInfo_Value(tr, "I_NCHAN") < RTA_SLOTS * 4 then reaper.SetMediaTrackInfo_Value(tr, "I_NCHAN", RTA_SLOTS * 4) end
  want("B_MAINSEND", 0)    -- não sai som nenhum dessa track
  want("B_MUTE", 0)
  want("B_SOLO_DEFEAT", 1) -- solo de outro canal não cala o analisador
  local pf = math.floor(reaper.GetMediaTrackInfo_Value(tr, "I_PERFFLAGS"))
  if pf & 2 == 0 then reaper.SetMediaTrackInfo_Value(tr, "I_PERFFLAGS", pf | 2) end -- sem FX antecipado: medidor no tempo do som
  local f = rta_fx_index(tr)
  if f < 0 then
    for _, name in ipairs(RTA_FX_NAMES) do
      f = reaper.TrackFX_AddByName(tr, name, false, -1)
      if f >= 0 then break end
    end
  end
  if f >= 0 then
    if not reaper.TrackFX_GetEnabled(tr, f) then reaper.TrackFX_SetEnabled(tr, f, true) end
    if reaper.TrackFX_GetOffline(tr, f) then reaper.TrackFX_SetOffline(tr, f, false) end
  end
  return tr, f
end

local function make_send(src, dst, mode, dstchan)
  local i = reaper.CreateTrackSend(src, dst)
  if i < 0 then return end
  local function set(k, v) reaper.SetTrackSendInfo_Value(src, 0, i, k, v) end
  set("I_SENDMODE", mode) -- 1 = pré-FX, 3 = pós-FX (antes do fader)
  set("D_VOL", 1); set("D_PAN", 0); set("B_MUTE", 0); set("B_PHASE", 0); set("B_MONO", 0)
  set("I_SRCCHAN", 0); set("I_DSTCHAN", dstchan); set("I_MIDIFLAGS", 31)
end

-- canais em foco -> slots do analisador (estáveis enquanto o canal continua aberto)
local function assign_slots(now)
  local changed = false
  for s = 0, RTA_SLOTS - 1 do
    local n = slots[s]
    if n and not (focus[n] and now - focus[n] <= FOCUS_TIMEOUT) then slots[s] = nil; changed = true end
  end
  local have, list = {}, {}
  for s = 0, RTA_SLOTS - 1 do if slots[s] then have[slots[s]] = true end end
  for n, t0 in pairs(focus) do if not have[n] and now - t0 <= FOCUS_TIMEOUT then list[#list + 1] = { n = n, t = t0 } end end
  table.sort(list, function(a, b) return a.t > b.t end)
  for _, e in ipairs(list) do
    local free
    for s = 0, RTA_SLOTS - 1 do if not slots[s] then free = s; break end end
    if not free then -- todos ocupados: troca o que foi pedido há mais tempo
      local oldest
      for s = 0, RTA_SLOTS - 1 do
        local t0 = focus[slots[s]] or 0
        if t0 < e.t and (not oldest or t0 < (focus[slots[oldest]] or 0)) then oldest = s end
      end
      free = oldest
    end
    if free == nil then break end
    slots[free] = e.n; changed = true
    pk_hist[free] = nil
    slot_gen = slot_gen + 1
    reaper.gmem_write(16 + free, slot_gen)
  end
  for s = 0, RTA_SLOTS - 1 do reaper.gmem_write(8 + s, slots[s] or 0) end
  return changed
end

-- envios dos canais em foco para a track do analisador (o resto é removido)
local function sync_rta()
  local any = false
  for s = 0, RTA_SLOTS - 1 do if slots[s] then any = true end end
  local tr, f = find_rta_track(), nil
  if any then tr, f = ensure_rta_track(); rta_fx_ok = f >= 0 end
  if not tr then return end
  if not any then rta_fx_index(tr) end   -- tira cópias sobrando mesmo sem ninguém olhando um canal
  local wantmap = {}
  for s = 0, RTA_SLOTS - 1 do
    local src = slots[s] and reaper.GetTrack(0, slots[s] - 1)
    if src and src ~= tr then wantmap[guid(src)] = { s = s, tr = src } end
  end
  for i = reaper.GetTrackNumSends(tr, -1) - 1, 0, -1 do
    local src = reaper.GetTrackSendInfo_Value(tr, -1, i, "P_SRCTRACK")
    local w = type(src) == "userdata" and wantmap[guid(src)] or nil
    local mode = reaper.GetTrackSendInfo_Value(tr, -1, i, "I_SENDMODE")
    local dst = reaper.GetTrackSendInfo_Value(tr, -1, i, "I_DSTCHAN")
    local sch = reaper.GetTrackSendInfo_Value(tr, -1, i, "I_SRCCHAN")
    local ok = w and sch == 0 and reaper.GetTrackSendInfo_Value(tr, -1, i, "B_MUTE") == 0
    if ok and mode == 1 and dst == w.s * 4 and not w.pre then w.pre = true
    elseif ok and mode == 3 and dst == w.s * 4 + 2 and not w.post then w.post = true
    else reaper.RemoveTrackSend(tr, -1, i) end
  end
  for _, w in pairs(wantmap) do
    if not w.pre then make_send(w.tr, tr, 1, w.s * 4) end
    if not w.post then make_send(w.tr, tr, 3, w.s * 4 + 2) end
  end
end

local function rta_alive(now)
  local beat = reaper.gmem_read(1)
  if beat ~= last_beat then last_beat = beat; beat_at = now end
  return reaper.gmem_read(0) == 7301 and now - beat_at < 0.5
end

local function db10(x) -- linear -> dB x10, igual ao pico da API web
  if not x or x <= 0.0000001 then return -1500 end
  return math.floor(200 * math.log(x, 10) + 0.5)
end

local function band_hex(base)
  local out = {}
  for b = 0, RTA_BANDS - 1 do
    local v = math.floor((reaper.gmem_read(base + b) + 120) * 2 + 0.5)
    out[b + 1] = HEX[v < 0 and 0 or v > 255 and 255 or v]
  end
  return table.concat(out)
end

-- extra = true nos canais abertos na página: também manda a configuração das bandas do ReaEQ
-- only_fx = true (chave "state", que a página antiga igreja.html também lê): parâmetros só dos reverbs/delays;
-- dos outros plugins dos buses de efeito (de-esser, EQ) vai só o nome e o liga/desliga
local function add_track_fx(out, track, tnum, extra, only_fx)
  local _, tname = reaper.GetTrackName(track)
  if tnum == 0 then tname = "MASTER" end
  for f = 0, reaper.TrackFX_GetCount(track) - 1 do
    local _, fxname = reaper.TrackFX_GetFXName(track, f, "")
    local enabled = reaper.TrackFX_GetEnabled(track, f) and 1 or 0
    local pidx, pcount = reaper.TrackFX_GetPresetIndex(track, f)
    local _, pname = reaper.TrackFX_GetPreset(track, f, "")
    out[#out + 1] = table.concat({ "FX", tnum, f, clean(tname), clean(fxname), enabled, pidx, pcount, clean(pname) }, "|")
    local nfreq = 0
    local params = (only_fx and not is_fx_plugin(fxname)) and {} or real_params(track, f)
    for _, e in ipairs(params) do
      local p, name = e.p, e.name
      local v = reaper.TrackFX_GetParamNormalized(track, f, p)
      local _, fmt = reaper.TrackFX_GetFormattedParamValue(track, f, p, "")
      out[#out + 1] = table.concat({ "P", tnum, f, p, clean(name), string.format("%.5f", v), clean(fmt), param_options(track, f, p, fxname) }, "|")
      if name:find("^Freq%-") then nfreq = nfreq + 1 end
    end
    if extra then
      if nfreq > 0 and fxname:find("ReaEQ", 1, true) then
        local types, ens = {}, {}
        for x = 0, nfreq - 1 do
          local ok1, ty = reaper.TrackFX_GetNamedConfigParm(track, f, "BANDTYPE" .. x)
          local ok2, en = reaper.TrackFX_GetNamedConfigParm(track, f, "BANDENABLED" .. x)
          types[#types + 1] = ok1 and ty or ""
          ens[#ens + 1] = ok2 and en or ""
        end
        out[#out + 1] = "E|" .. tnum .. "|" .. f .. "|" .. table.concat(types, ",") .. "|" .. table.concat(ens, ",")
      end
    end
  end
end

local function publish()
  scan_budget = SCANS_PER_PUBLISH
  local out = {}
  for t = 0, reaper.CountTracks(0) - 1 do
    local track = reaper.GetTrack(0, t)
    if is_fx_track(track) then add_track_fx(out, track, t + 1, false, true) end -- mesma numeração da API web (0 = master)
  end
  for _, c in ipairs(ack_order) do out[#out + 1] = "A|" .. c .. "|" .. acks[c] end
  reaper.SetExtState(SECTION, "state", table.concat(out, "^"), false)

  -- plugins e medições do(s) canal(is) aberto(s) nas telas INPUT/EQ/GATE/COMP da página
  local now, cout = reaper.time_precise(), {}
  for n, t0 in pairs(focus) do
    if now - t0 > FOCUS_TIMEOUT then focus[n] = nil end
  end
  if assign_slots(now) or now >= next_sync then
    next_sync = now + 2
    sync_rta()
    reaper.SetExtState(SECTION, "debug", "undo=" .. tostring(reaper.Undo_CanUndo2(0)) .. " beat=" .. last_beat, false)
  end
  local alive = rta_alive(now)
  local status = not rta_tr and "off" or not rta_fx_ok and "nofx" or alive and "ok" or "noaudio"
  publish_seq = publish_seq + 1
  local z = "Z|" .. status .. "|" .. math.floor(reaper.gmem_read(2) or 0) .. "|" .. publish_seq
  -- cada canal aberto tem a sua chave ("c3", "c23"...): cada aparelho baixa só o canal que está vendo
  cout[1] = z
  for n in pairs(focus) do
    local track = track_of(n)
    if track then
      local one = { z, "C|" .. n }
      add_track_fx(one, track, n, true)
      if last_mr[n] then one[#one + 1] = last_mr[n][1]; one[#one + 1] = last_mr[n][2] end
      reaper.SetExtState(SECTION, "c" .. n, table.concat(one, "^"), false)
      published[n] = true
      for k = 2, #one do cout[#cout + 1] = one[k] end -- "chan" com tudo, pra página antiga que ainda estiver aberta
    end
  end
  for n in pairs(published) do
    if not focus[n] then reaper.DeleteExtState(SECTION, "c" .. n, false); published[n] = nil end
  end
  reaper.SetExtState(SECTION, "chan", table.concat(cout, "^"), false)
end

-- Medidores do canal aberto (chave "m<N>", pequena, todo ciclo): pico com queda pra barra, pico exato dos
-- últimos 300 ms pro número, redução de ganho dos plugins e espectro do RTA.
local meter_seq = 0
local function publish_meters(now)
  local alive = rta_alive(now)
  local status = not rta_tr and "off" or not rta_fx_ok and "nofx" or alive and "ok" or "noaudio"
  meter_seq = meter_seq + 1
  local z = "Z|" .. status .. "|" .. math.floor(reaper.gmem_read(2) or 0) .. "|m" .. meter_seq
  local slot_of = {}
  for s = 0, RTA_SLOTS - 1 do if slots[s] then slot_of[slots[s]] = s end end
  for n in pairs(focus) do
    local track = track_of(n)
    if track then
      local one = { z }
      local s = slot_of[n]
      if s and alive then
        local base = 100 + s * 200
        local xpre, xpost = reaper.gmem_read(base + 3), reaper.gmem_read(base + 4)
        reaper.gmem_write(24 + s, reaper.gmem_read(24 + s) + 1) -- leu: o JSFX começa outra janela
        local h = pk_hist[s] or {}
        pk_hist[s] = h
        h[#h + 1] = { now, xpre, xpost }
        while h[1] and now - h[1][1] > HOLD_S do table.remove(h, 1) end
        local mpre, mpost = 0, 0
        for _, e in ipairs(h) do
          if e[2] > mpre then mpre = e[2] end
          if e[3] > mpost then mpost = e[3] end
        end
        one[#one + 1] = string.format("M|%d|%d|%d|%d|%d", n, db10(reaper.gmem_read(base)), db10(reaper.gmem_read(base + 1)), db10(mpre), db10(mpost))
        one[#one + 1] = "R|" .. n .. "|" .. band_hex(base + 10) .. "|" .. band_hex(base + 80)
        last_mr[n] = { one[#one - 1], one[#one] }
      else
        last_mr[n] = nil
      end
      for f = 0, reaper.TrackFX_GetCount(track) - 1 do
        local ok, gr = reaper.TrackFX_GetNamedConfigParm(track, f, "GainReduction_dB")
        local grv = ok and (tonumber(gr) or (tostring(gr):find("inf", 1, true) and 150))
        if grv then one[#one + 1] = string.format("G|%d|%d|%.2f", n, f, math.max(-150, math.min(150, grv))) end
      end
      reaper.SetExtState(SECTION, "m" .. n, table.concat(one, "^"), false)
      mpublished[n] = true
    end
  end
  for n in pairs(mpublished) do
    if not focus[n] then reaper.DeleteExtState(SECTION, "m" .. n, false); mpublished[n] = nil; last_mr[n] = nil end
  end
end

-- ===== Escuta pelo site (master e CUE) =====
-- O som que vai pro NDI/Listento não muda: o master ganha um ReaStream no fim (só copia o áudio) e o CUE
-- manda o canal, pós-plugins e antes do fader, pra uma track escondida "StageMix MON" (sem saída pro master).
-- Os dois ReaStreams mandam pro próprio PC no 127.0.0.2 (o 0.0.0.0:58710 o próprio REAPER ocupa), onde o
-- stagemix_audio.py entrega pro navegador.
local MON_NAME, MON_TAG = "StageMix MON", "mon"
local mon_tr = nil
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64enc(s)
  return ((s:gsub(".", function(x)
    local r, b = "", x:byte()
    for i = 8, 1, -1 do r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and "1" or "0") end
    return r
  end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
    if #x < 6 then return "" end
    local c = 0
    for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
    return B64:sub(c + 1, c + 1)
  end) .. ({ "", "==", "=" })[#s % 3 + 1])
end
-- configuração do ReaStream: modo enviar, 2 canais, identificador, IP de destino
local function reastream_chunk(ident)
  return b64enc(string.pack("<i4i4i4", 1, 2, 1) .. ident .. string.rep("\0", 32 - #ident) .. "127.0.0.2" .. string.rep("\0", 128 - 9))
end
local function ensure_reastream(tr, ident)
  local want = reastream_chunk(ident)
  for f = 0, reaper.TrackFX_GetCount(tr) - 1 do
    local _, name = reaper.TrackFX_GetFXName(tr, f, "")
    if name:find("ReaStream", 1, true) then
      local _, c = reaper.TrackFX_GetNamedConfigParm(tr, f, "vst_chunk")
      if c == want then return f end
      if c:sub(1, 56) == want:sub(1, 56) then reaper.TrackFX_SetNamedConfigParm(tr, f, "vst_chunk", want); return f end   -- mesmo identificador: só acerta o resto
    end
  end
  local f = reaper.TrackFX_AddByName(tr, "ReaStream (Cockos)", false, -1)   -- no fim da cadeia
  if f >= 0 then reaper.TrackFX_SetNamedConfigParm(tr, f, "vst_chunk", want) end
  return f
end
local function find_mon_track()
  if mon_tr and reaper.ValidatePtr2(0, mon_tr, "MediaTrack*") then return mon_tr end
  mon_tr = nil
  for t = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, t)
    local ok, tag = reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:IgrejaRemote", "", false)
    if ok and tag == MON_TAG then mon_tr = tr; return tr end
  end
end
local function ensure_mon()
  reaper.PreventUIRefresh(1)
  local tr = find_mon_track()
  if not tr then
    local idx = reaper.CountTracks(0)   -- no fim: não muda a numeração dos canais
    reaper.InsertTrackAtIndex(idx, false)
    tr = reaper.GetTrack(0, idx)
    reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", MON_NAME, true)
    reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:IgrejaRemote", MON_TAG, true)
    reaper.SetMediaTrackInfo_Value(tr, "B_SHOWINTCP", 0)
    reaper.SetMediaTrackInfo_Value(tr, "B_SHOWINMIXER", 0)
    mon_tr = tr
  end
  if reaper.GetMediaTrackInfo_Value(tr, "B_MAINSEND") ~= 0 then reaper.SetMediaTrackInfo_Value(tr, "B_MAINSEND", 0) end   -- nunca vai pro master/NDI
  if reaper.GetMediaTrackInfo_Value(tr, "B_SOLO_DEFEAT") ~= 1 then reaper.SetMediaTrackInfo_Value(tr, "B_SOLO_DEFEAT", 1) end
  -- armada só pra monitorar (modo de gravação "desligado"): sem isso o REAPER não processa a track com o transporte parado
  local function want(key, v) if reaper.GetMediaTrackInfo_Value(tr, key) ~= v then reaper.SetMediaTrackInfo_Value(tr, key, v) end end
  want("I_RECMODE", 2); want("I_RECINPUT", -1); want("I_RECMON", 1); want("I_RECARM", 1)
  ensure_reastream(tr, "monitor")
  ensure_reastream(reaper.GetMasterTrack(0), "master")
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  return tr
end
local function start_audio_server()
  local dir = SELF:match("^(.*)[/\\]") or ""
  local script = dir .. "\\stagemix_audio.py"
  if not reaper.file_exists(script) then return end
  local appdata = os.getenv("LOCALAPPDATA") or ""
  for _, py in ipairs({ "C:\\Python314\\pythonw.exe", appdata .. "\\Programs\\Python\\Python311\\pythonw.exe", appdata .. "\\Python\\bin\\pythonw.exe" }) do
    if reaper.file_exists(py) then reaper.ExecProcess('"' .. py .. '" "' .. script .. '"', -2); return end
  end
  reaper.ExecProcess('pythonw.exe "' .. script .. '"', -2)
end
local audio_started = false
-- CUE: liga/desliga o envio do canal pra track de monitoração (pós-plugins, antes do fader)
local function set_cue(track, on)
  local mon = ensure_mon()
  if track == mon then return end
  local found = -1
  for s = 0, reaper.GetTrackNumSends(track, 0) - 1 do
    if reaper.GetTrackSendInfo_Value(track, 0, s, "P_DESTTRACK") == mon then found = s end
  end
  if on and found < 0 then
    local i = reaper.CreateTrackSend(track, mon)
    if i >= 0 then
      reaper.SetTrackSendInfo_Value(track, 0, i, "I_SENDMODE", 3)
      reaper.SetTrackSendInfo_Value(track, 0, i, "D_VOL", 1)
    end
  elseif not on and found >= 0 then
    reaper.RemoveTrackSend(track, 0, found)
  end
end

-- ===== Player (Utility) =====
-- Toca músicas e fundos da pasta PL_DIR numa track "StageMix PLAYER" que vai pro master (entra na mix como um canal).
-- Sem SWS não há como tocar arquivo fora do transporte, então quem toca é o ReaSamplOmatic5000 (nativo), disparado
-- por uma nota no canal 16 do teclado virtual (a track fica armada só pra monitorar, como a MON).
-- O RS5K não informa a posição: a ponte conta o tempo. Pausa = nota solta + guarda a posição; continuar = nota de
-- novo com "Sample start offset" na posição. Dar play no transporte do REAPER corta o RS5K: a ponte religa na hora.
local PL_DIR = (os.getenv("USERPROFILE") or [[C:\Users\ikkys]]) .. [[\Downloads\Musicas do Pendrive]]   -- Downloads do usuário de cada PC
local PL_NAME, PL_TAG = "StageMix PLAYER", "player"
local PL_EXT = { wav = 1, mp3 = 1, flac = 1, ogg = 1, m4a = 1, aac = 1, aif = 1, aiff = 1, wma = 1, opus = 1 }
local PL_INPUT = 4096 + (62 << 5) + 16   -- teclado virtual, canal 16 (MIDI da mesa/controladora não dispara)
local P_VOL, P_OBEY, P_LOOP, P_START = 0, 11, 12, 13
local pl_tr, pl_list, pl_ver, pl_lens, next_scan = nil, {}, "", {}, 0
-- st: tocando/pausado/parado, arquivo, início (s) e hora do disparo, ganho do fade
local st = { s = "stop", f = "", q = "", len = 0, base = 0, t0 = 0, pos = 0, loop = false, auto = false, gain = 1, g0 = 1, g1 = 1, gt0 = 0, gdur = 0, after = "" }

local function pl_save()   -- sobrevive à ponte se recarregar (não sobrevive a fechar o REAPER: aí o RS5K também parou)
  local t = {}
  for k, v in pairs(st) do t[#t + 1] = k .. "\1" .. type(v):sub(1, 1) .. tostring(v) end
  reaper.SetExtState(SECTION, "plmem", table.concat(t, "\2"), false)
end
do
  local mem = reaper.GetExtState(SECTION, "plmem")
  for kv in mem:gmatch("[^\2]+") do
    local k, ty, v = kv:match("^(.-)\1(.)(.*)$")
    if k and st[k] ~= nil then st[k] = ty == "n" and tonumber(v) or ty == "b" and v == "true" or ty == "s" and v or st[k] end
  end
end

local function find_pl_track()
  if pl_tr and reaper.ValidatePtr2(0, pl_tr, "MediaTrack*") then return pl_tr end
  pl_tr = nil
  for t = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, t)
    local ok, tag = reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:IgrejaRemote", "", false)
    if ok and tag == PL_TAG then pl_tr = tr; return tr end
  end
end
-- O RS5K troca o próprio nome pelo da música carregada ("Hino (RS5K)"): reconhece pelo tipo (original_name).
-- Fica só um na track; se sobrar outro (ex.: versão antiga da ponte), apaga, senão todos tocam juntos com a nota.
local function is_rs5k(tr, f)
  local ok, on = reaper.TrackFX_GetNamedConfigParm(tr, f, "original_name")
  if ok and on ~= "" then return on:find("ReaSamplOmatic", 1, true) ~= nil end
  local _, name = reaper.TrackFX_GetFXName(tr, f, "")
  return name:find("ReaSamplOmatic", 1, true) ~= nil or name:find("(RS5K)", 1, true) ~= nil
end
local pl_fx
function pl_fx(tr)
  local list = {}
  for f = 0, reaper.TrackFX_GetCount(tr) - 1 do if is_rs5k(tr, f) then list[#list + 1] = f end end
  if #list > 1 then   -- fica o último (o que tem a música atual)
    for i = #list - 1, 1, -1 do reaper.TrackFX_Delete(tr, list[i]) end
    return pl_fx(tr)
  end
  if list[1] then return list[1] end
  local f = reaper.TrackFX_AddByName(tr, "ReaSamplOmatic5000 (Cockos)", false, -1)
  if f >= 0 then
    reaper.TrackFX_SetNamedConfigParm(tr, f, "MODE", "1")          -- toca o arquivo como está (ignora a nota)
    reaper.TrackFX_SetParamNormalized(tr, f, P_OBEY, 1)           -- soltar a nota para
    reaper.TrackFX_SetParamNormalized(tr, f, 8, 0)                -- 1 voz
  end
  return f
end
local function ensure_pl()
  reaper.PreventUIRefresh(1)
  local tr = find_pl_track()
  if not tr then
    local idx = reaper.CountTracks(0)   -- no fim: não muda a numeração dos canais
    reaper.InsertTrackAtIndex(idx, false)
    tr = reaper.GetTrack(0, idx)
    reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", PL_NAME, true)
    reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:IgrejaRemote", PL_TAG, true)
    reaper.SetMediaTrackInfo_Value(tr, "B_SHOWINTCP", 0)   -- no mixer aparece: dá pra parar/mutar pelo REAPER se a página cair
    pl_tr = tr
  end
  local function want(key, v) if reaper.GetMediaTrackInfo_Value(tr, key) ~= v then reaper.SetMediaTrackInfo_Value(tr, key, v) end end
  want("I_RECMODE", 2); want("I_RECINPUT", PL_INPUT); want("I_RECMON", 1); want("I_RECARM", 1); want("B_MAINSEND", 1)
  local f = pl_fx(tr)
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  return tr, f
end

-- Lista a pasta e as subpastas (cada subpasta é uma lista: "Pasta\musica.mp3"). A duração é lida aos poucos
-- (abrir 300 mp3 de uma vez travaria a tela do REAPER); enquanto não lê, vai como -1.
local function pl_walk(dir, rel, out, depth)
  local i = 0
  reaper.EnumerateFiles(dir, -1)   -- esquece o cache do REAPER (arquivos novos na pasta)
  while true do
    local fn = reaper.EnumerateFiles(dir, i)
    if not fn then break end
    local ext = fn:match("%.([^.]+)$")
    if ext and PL_EXT[ext:lower()] then out[#out + 1] = rel .. fn end
    i = i + 1
  end
  if depth >= 3 then return end
  i = 0
  reaper.EnumerateSubdirectories(dir, -1)
  while true do
    local d = reaper.EnumerateSubdirectories(dir, i)
    if not d then break end
    pl_walk(dir .. "\\" .. d, rel .. d .. "\\", out, depth + 1)
    i = i + 1
  end
end
local function pl_publish_list()
  local out = {}
  for _, fn in ipairs(pl_list) do out[#out + 1] = clean(fn) .. "|" .. string.format("%.1f", pl_lens[fn] or -1) end
  local s = table.concat(out, "^")
  if s ~= pl_ver then pl_ver = s; reaper.SetExtState(SECTION, "pll", PL_DIR .. "^" .. s, false) end
end
local function pl_len_of(fn)
  if not pl_lens[fn] then
    local src = reaper.PCM_Source_CreateFromFile(PL_DIR .. "\\" .. fn)
    pl_lens[fn] = src and reaper.GetMediaSourceLength(src) or 0   -- 0 = o REAPER não conseguiu ler
    if src then reaper.PCM_Source_Destroy(src) end
  end
  return pl_lens[fn]
end
local function pl_scan()
  local names = {}
  pl_walk(PL_DIR, "", names, 0)
  table.sort(names, function(a, b)   -- arquivos soltos primeiro, depois cada pasta
    local da, db = a:find("\\") and 1 or 0, b:find("\\") and 1 or 0
    if da ~= db then return da < db end
    return a:lower() < b:lower()
  end)
  pl_list = names
  pl_publish_list()
end
local function pl_lens_step(now)   -- lê durações por até ~8 ms por ciclo
  local t = reaper.time_precise()
  local any = false
  for _, fn in ipairs(pl_list) do
    if not pl_lens[fn] then pl_len_of(fn); any = true; if reaper.time_precise() - t > 0.008 then break end end
  end
  if any then pl_publish_list() end
end
local pl_dirof = function(fn) return fn:match("^(.*)\\") or "" end

local function pl_pos(now)
  if st.s ~= "play" then return st.pos end
  local p = st.base + (now - st.t0)
  if st.loop and st.base == 0 and st.len > 0 then p = p % st.len end
  return p
end
local function pl_gain(tr, f, g)
  st.gain = g
  reaper.TrackFX_SetParam(tr, f, P_VOL, g)   -- ganho linear (1 = 0 dB)
end
local function pl_trigger(from)   -- toca o arquivo atual a partir de "from" segundos
  local tr, f = ensure_pl()
  if f < 0 or st.len <= 0 then return end
  reaper.StuffMIDIMessage(0, 0x8F, 60, 0)
  from = math.max(0, math.min(from, st.len - 0.05))
  reaper.TrackFX_SetParamNormalized(tr, f, P_START, from / st.len)
  reaper.TrackFX_SetParamNormalized(tr, f, P_LOOP, (st.loop and from == 0) and 1 or 0)   -- loop do RS5K volta pro início do trecho
  reaper.StuffMIDIMessage(0, 0x9F, 60, 127)
  st.s, st.base, st.t0 = "play", from, reaper.time_precise()
end
local function pl_load(fn)
  local tr, f = ensure_pl()
  if f < 0 then return false end
  reaper.StuffMIDIMessage(0, 0x8F, 60, 0)
  reaper.TrackFX_SetNamedConfigParm(tr, f, "FILE0", PL_DIR .. "\\" .. fn)
  reaper.TrackFX_SetNamedConfigParm(tr, f, "DONE", "")
  st.f, st.len, st.pos, st.s = fn, pl_len_of(fn), 0, "stop"
  return st.len > 0
end
local function pl_fade(to, dur, after)   -- after: "" (continua), "stop" ou "pause" quando chegar no fim do fade
  st.g0, st.g1, st.gt0, st.gdur, st.after = st.gain, to, reaper.time_precise(), math.max(dur, 0.05), after or ""
end
local function pl_halt(how)   -- para de verdade: "pause" guarda a posição, "stop" volta pro início
  local now = reaper.time_precise()
  st.pos = how == "pause" and pl_pos(now) or 0
  st.s = how
  st.gdur = 0
  reaper.StuffMIDIMessage(0, 0x8F, 60, 0)
end
local function pl_index(fn) for i, x in ipairs(pl_list) do if x == fn then return i end end end
local function pl_step(d)   -- próxima/anterior da lista; devolve se achou
  local i = pl_index(st.f)
  local j = (i or 0) + d
  while pl_list[j] and pl_dirof(pl_list[j]) == pl_dirof(st.f) do   -- a sequência fica dentro da pasta
    if pl_len_of(pl_list[j]) > 0 then return pl_load(pl_list[j]) end
    j = j + d
  end
  return false
end

local pl_seen = 0   -- a página está com o player aberto (manda "y.on" de tempos em tempos)
local pl_ids, pl_id_order = {}, {}
local function pl_cmd(addr, val)
  -- "nome.id": a página reenvia o comando até a ponte confirmar; o id evita fazer duas vezes (ex.: pular 2 músicas)
  local name, id = addr:match("^(%a+)%.(%w+)$")
  if id then
    if pl_ids[id] then return end
    pl_ids[id] = true; pl_id_order[#pl_id_order + 1] = id
    if #pl_id_order > 64 then pl_ids[table.remove(pl_id_order, 1)] = nil end
    addr = name
  end
  if addr == "on" then
    if reaper.time_precise() - pl_seen > 5 then next_scan = 0 end
    pl_seen = reaper.time_precise(); return
  end
  pl_seen = reaper.time_precise()
  local tr, f = ensure_pl()
  local now = reaper.time_precise()
  if addr == "load" or addr == "play" or addr == "queue" then   -- val = nome do arquivo (codificado)
    local fn = val:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
    if not pl_index(fn) then pl_scan() end
    if not pl_index(fn) then return end
    if addr == "queue" then st.q = fn; pl_save(); return end   -- toca quando a atual acabar (ou no "próxima")
    local same = fn == st.f
    if not same and not pl_load(fn) then return end
    if addr == "play" then pl_gain(tr, f, 1); st.gdur = 0; pl_trigger(same and st.s == "pause" and st.pos or 0) end
  elseif addr == "go" then   -- play / continuar
    if st.f == "" and pl_list[1] then pl_load(pl_list[1]) end
    if st.s ~= "play" then pl_gain(tr, f, 1); st.gdur = 0; pl_trigger(st.s == "pause" and st.pos or 0) end
  elseif addr == "pause" then
    if st.s == "play" then pl_halt("pause") end
  elseif addr == "stop" then
    pl_halt("stop")
  elseif addr == "fin" then   -- entra suave (do ponto onde estava)
    if st.f == "" and pl_list[1] then pl_load(pl_list[1]) end
    if st.s ~= "play" then pl_gain(tr, f, 0); pl_trigger(st.s == "pause" and st.pos or 0) end
    pl_fade(1, tonumber(val) or 3)
  elseif addr == "fout" then   -- sai suave e para
    if st.s == "play" then pl_fade(0, tonumber(val) or 3, "stop") end
  elseif addr == "loop" then
    local pos = pl_pos(now)
    st.loop = val == "1"
    if st.s == "play" and st.base == 0 then
      reaper.TrackFX_SetParamNormalized(tr, f, P_LOOP, st.loop and 1 or 0)   -- o RS5K aceita mudar tocando
      st.t0 = now - pos   -- relógio dentro da volta atual
    end   -- (veio de uma pausa: o fim do trecho é tratado no relógio)
  elseif addr == "auto" then
    st.auto = val == "1"
  elseif addr == "unqueue" then
    st.q = ""
  elseif addr == "next" or addr == "prev" then
    local was = st.s == "play"
    local ok
    if addr == "next" and st.q ~= "" then ok = pl_load(st.q); st.q = "" else ok = pl_step(addr == "next" and 1 or -1) end
    if ok and was then pl_gain(tr, f, 1); st.gdur = 0; pl_trigger(0) end
  elseif addr == "seek" then
    local p = tonumber(val) or 0
    if st.s == "play" then pl_trigger(p) else st.pos = math.max(0, math.min(p, st.len)); if st.s == "stop" and p > 0 then st.s = "pause" end end
  end
  pl_save()
end

local pl_last_play, pl_last_pub = -1, ""
local function pl_tick(now)
  local active = now - pl_seen < 5
  if now >= next_scan and active then next_scan = now + 10; pl_scan() end
  if active then pl_lens_step(now) end
  if not active and st.s ~= "play" then return end
  local tr = find_pl_track()
  local f = tr and pl_fx(tr) or -1
  if st.s == "play" and tr and f >= 0 then
    -- play/gravar no transporte reinicia os plugins e corta o RS5K: religa na mesma posição
    local ps = reaper.GetPlayState() & 5
    if pl_last_play == 0 and ps ~= 0 then pl_trigger(pl_pos(now)) end
    pl_last_play = ps
    if st.gdur > 0 then
      local k = math.min(1, (now - st.gt0) / st.gdur)
      local e = st.g1 > st.g0 and k * k or 1 - (1 - k) * (1 - k)   -- curva suave nos dois sentidos
      pl_gain(tr, f, st.g0 + (st.g1 - st.g0) * e)
      if k >= 1 then st.gdur = 0; if st.after ~= "" then pl_halt(st.after); pl_gain(tr, f, 1) end; pl_save() end
    end
    if st.s == "play" and st.base + (now - st.t0) >= st.len then   -- chegou no fim do trecho
      if st.loop and st.base == 0 then
        -- o RS5K está repetindo sozinho
      elseif st.loop then pl_trigger(0)
      elseif st.q ~= "" then local q = st.q; st.q = ""; if pl_load(q) then pl_trigger(0) end
      elseif st.auto and pl_step(1) then pl_trigger(0)
      else pl_halt("stop") end
      pl_save()
    end
  else
    pl_last_play = reaper.GetPlayState() & 5
  end
  local pub = table.concat({ st.s, clean(st.f), string.format("%.2f", pl_pos(now)), string.format("%.2f", st.len),
    st.loop and 1 or 0, st.auto and 1 or 0, st.gdur > 0 and (st.g1 > st.g0 and 1 or -1) or 0, tr and 1 or 0, clean(st.q) }, "|")
  if pub ~= pl_last_pub then pl_last_pub = pub; reaper.SetExtState(SECTION, "pl", pub, false) end
end

-- Comandos: "cliente:seq|p.t.f.i=v,v.t.f.i=valor,b.t.f=0,r.t.f=idx,f.t=1"
-- (p = valor normalizado, v = valor mostrado em Hz/dB, f = canal aberto na página)
local function apply(cmds)
  for cmd in cmds:gmatch("[^,]+") do
    local kind, rest = cmd:match("^(%a)%.(.+)$")
    local addr, val = (rest or ""):match("^(.-)=(.+)$")
    if kind == "f" then
      local n = tonumber(addr)
      if n then focus[n] = reaper.time_precise() end
    elseif kind == "x" and addr == "rta" then -- recarrega o JSFX do analisador (depois de atualizar o arquivo)
      local tr = find_rta_track()
      local fx = tr and rta_fx_index(tr) or -1
      if fx >= 0 then reaper.TrackFX_Delete(tr, fx); next_sync = 0 end
    elseif kind == "l" then   -- a página quer escutar: prepara monitoração e abre o programa de áudio
      ensure_mon()
      if not audio_started or val == "2" then audio_started = true; start_audio_server() end
    elseif kind == "y" and addr and val then   -- player do Utility
      pl_cmd(addr, val)
    elseif kind == "q" then   -- CUE de um canal (número da track na API web)
      local tr = tonumber(addr) and reaper.GetTrack(0, tonumber(addr) - 1)
      if tr then set_cue(tr, val == "1") end
    end
    if kind == "q" or kind == "l" or kind == "y" then goto continue end
    local nums = {}
    for n in (addr or ""):gmatch("[^.]+") do nums[#nums + 1] = tonumber(n) end
    local track = nums[1] and track_of(nums[1])
    local f = nums[2]
    if track and f and val then
      if kind == "p" and nums[3] then
        reaper.TrackFX_SetParamNormalized(track, f, nums[3], tonumber(val) or 0)
      elseif kind == "v" and nums[3] then
        local target = tonumber(val) or (val == "inf" and math.huge) or (val == "-inf" and -math.huge)
        if target then set_by_value(track, f, nums[3], target) end
      elseif kind == "b" then
        reaper.TrackFX_SetEnabled(track, f, val == "1")
      elseif kind == "r" then
        reaper.TrackFX_SetPresetByIndex(track, f, tonumber(val) or 0)
      end
    end
    ::continue::
  end
end

-- Recarrega sozinho quando este arquivo é salvo de novo (não precisa reiniciar no REAPER)
local function read_self()
  local fh = SELF ~= "" and io.open(SELF, "rb")
  if not fh then return nil end
  local s = fh:read("*a")
  fh:close()
  return s
end
local my_src, bad_src, next_reload = read_self(), nil, 0

local function loop()
  if reaper.GetExtState(SECTION, "owner") ~= my_id then return end -- outra instância assumiu

  local msg = reaper.GetExtState(SECTION, "in")
  if msg ~= "" then
    local client, seq, cmds = msg:match("^([%w]+):(%d+)|(.*)$")
    if client and msg ~= last_msg then
      last_msg = msg
      apply(cmds)
      if not acks[client] then
        ack_order[#ack_order + 1] = client
        if #ack_order > 8 then acks[table.remove(ack_order, 1)] = nil end
      end
      acks[client] = seq
      last_publish = 0
    end
  end

  local now = reaper.time_precise()
  if now - last_publish >= PUBLISH_INTERVAL then
    last_publish = now
    publish()
  end
  publish_meters(now)
  pl_tick(now)

  if now >= next_reload then
    next_reload = now + 1.5
    import_cfg()
    local src = read_self()
    if src and my_src and src ~= my_src and src ~= bad_src then
      local chunk = load(src, "@" .. SELF)
      local ok = chunk and pcall(chunk)
      if ok then return end -- a versão nova já está rodando
      bad_src = src
      reaper.SetExtState(SECTION, "owner", my_id, false)
    end
  end
  reaper.defer(loop)
end

loop()
