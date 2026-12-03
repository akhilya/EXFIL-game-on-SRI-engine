# genaudio.py — процедурный синтез звуков EXFIL. WAV 44100Hz 16-bit mono.
# Звуки строятся из шума/синусов с огибающими — достаточно для семестрового проекта, ноль лицензий.
import math, os, random, struct, wave

random.seed(42)
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'exfil', 'content', 'audio')
SR = 44100
os.makedirs(OUT, exist_ok=True)

def write(name, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = min(1.0, 0.9 / peak)  # нормализация с запасом от клиппинга
    def clamp(v):
        return max(-32768, min(32767, int(v * 32767 * scale)))
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', clamp(s)) for s in samples))
    print(name, '%.2fs' % (len(samples) / SR))

def noise(): return random.uniform(-1, 1)

def env_exp(t, attack, decay):
    if t < attack: return t / attack
    return math.exp(-(t - attack) / decay)

def lowpass(samples, alpha):
    out, prev = [], 0.0
    for s in samples:
        prev = prev + alpha * (s - prev)
        out.append(prev)
    return out

def shot(dur, attack, decay, lp, thump_freq=None):
    n = int(SR * dur)
    raw = [noise() * env_exp(i / SR, attack, decay) for i in range(n)]
    raw = lowpass(raw, lp)
    if thump_freq:  # низкочастотный удар под шумом
        for i in range(n):
            t = i / SR
            raw[i] += 0.9 * math.sin(2 * math.pi * thump_freq * t) * env_exp(t, 0.001, decay * 0.6)
    return raw

def click(dur=0.06, freq=2200):
    n = int(SR * dur)
    return [noise() * 0.4 + math.sin(2 * math.pi * freq * i / SR) * env_exp(i / SR, 0.001, dur / 3) for i in range(n)]

def thump(dur, freq, decay):
    n = int(SR * dur)
    return [math.sin(2 * math.pi * freq * i / SR) * env_exp(i / SR, 0.002, decay) + noise() * 0.3 * env_exp(i / SR, 0.001, decay * 0.5) for i in range(n)]

def concat(*parts):
    out = []
    for p in parts: out.extend(p)
    return out

def silence(dur): return [0.0] * int(SR * dur)

# выстрелы: пистолет — сухой хлопок, винтовка — глубже и длиннее
write('shot_pistol.wav', shot(0.35, 0.001, 0.045, 0.35, 160))
write('shot_rifle.wav', shot(0.55, 0.001, 0.07, 0.25, 110))
write('shot_generic.wav', shot(0.45, 0.001, 0.055, 0.3, 130))  # для ИИ

# шаги: короткий приглушённый шлепок, 3 вариации высоты
for i, lp in enumerate((0.12, 0.15, 0.18)):
    n = int(SR * 0.14)
    raw = [noise() * env_exp(j / SR, 0.004, 0.03) for j in range(n)]
    write('step%d.wav' % (i + 1), lowpass(raw, lp))

# перезарядка: щелчок-задержка-лязг
write('reload.wav', concat(click(0.05, 1800), silence(0.35), click(0.07, 1200)))
write('empty_click.wav', click(0.05, 2600))

# удары
write('hit_flesh.wav', thump(0.18, 90, 0.05))
write('death.wav', concat(thump(0.2, 80, 0.06), lowpass([noise() * env_exp(j / SR, 0.01, 0.12) for j in range(int(SR * 0.35))], 0.1)))
write('hit_player.wav', thump(0.25, 70, 0.08))

# пуля рядом: короткий высокий щелчок-свист (near miss crack)
n = int(SR * 0.11)
raw = [noise() * env_exp(j / SR, 0.0005, 0.018) for j in range(n)]
lp = lowpass(raw, 0.18)
crack = [(raw[j] - lp[j] * 0.65) + math.sin(2 * math.pi * 3400 * j / SR) * env_exp(j / SR, 0.0005, 0.012) * 0.35 for j in range(n)]
write('bullet_crack.wav', crack)

# удар пули в поверхность: короткий сухой шорох/тук
write('bullet_impact.wav', concat(click(0.035, 900), lowpass([noise() * env_exp(j / SR, 0.002, 0.045) for j in range(int(SR * 0.12))], 0.22)))

# эвакуация: восходящий перезвон
n = int(SR * 1.2)
ext = []
for j in range(n):
    t = j / SR
    f = 440 * (1 + t * 0.8)
    ext.append((math.sin(2 * math.pi * f * t) * 0.5 + math.sin(2 * math.pi * f * 1.5 * t) * 0.25) * env_exp(t, 0.05, 0.5))
write('extract_done.wav', ext)

# UI
write('ui_click.wav', click(0.04, 3000))
write('buy.wav', concat(click(0.05, 2400), silence(0.06), click(0.08, 3200)))
write('stash_close.wav', click(0.06, 900))

# ветер: коричневый шум с медленной модуляцией, луп 8с (кроссфейд концов)
dur = 8.0
n = int(SR * dur)
brown, last = [], 0.0
for j in range(n):
    last = (last + 0.02 * noise()) / 1.02
    brown.append(last * 8)
mod = [brown[j] * (0.6 + 0.4 * math.sin(2 * math.pi * j / SR / 3.5)) for j in range(n)]
mod = lowpass(mod, 0.08)
xf = int(SR * 0.5)  # кроссфейд для бесшовного лупа
for j in range(xf):
    a = j / xf
    mod[j] = mod[j] * a + mod[n - xf + j] * (1 - a)
write('ambient_wind.wav', mod[:n - xf + 1] if False else mod)
print('all synthesized')
