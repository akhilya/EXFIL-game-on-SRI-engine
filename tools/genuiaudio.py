# genuiaudio.py — процедурный синтез UI и переходных звуков EXFIL.
# Выход: exfil/content/audio/ui/*.wav (44100 Гц, 16-bit mono).
# Не трогает существующие боевые/эмбиент-звуки в exfil/content/audio/.
import math
import os
import random
import struct
import wave

random.seed(1337)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'exfil', 'content', 'audio', 'ui')
SR = 44100
os.makedirs(OUT, exist_ok=True)


def write_wav(name, samples, target_peak=0.88):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = target_peak / peak
    def clamp(v):
        return max(-32768, min(32767, int(v * 32767.0 * scale)))
    path = os.path.join(OUT, name)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', clamp(s)) for s in samples))
    print(f'{name}: {len(samples) / SR:.2f}s')


def lowpass(samples, alpha):
    out = []
    prev = 0.0
    for s in samples:
        prev = prev + alpha * (s - prev)
        out.append(prev)
    return out


def highpass(samples, alpha):
    out = []
    prev_x = 0.0
    prev_y = 0.0
    for s in samples:
        y = alpha * (prev_y + s - prev_x)
        prev_x = s
        prev_y = y
        out.append(y)
    return out


def add_reverb(samples, wet=0.35, decay=0.45):
    taps_ms = [29, 43, 61, 89, 127, 173]
    out = list(samples)
    n = len(samples)
    for idx, ms in enumerate(taps_ms):
        delay = int(SR * ms / 1000.0)
        gain = wet * (decay ** (idx * 0.55)) / len(taps_ms) * 2.1
        for i in range(delay, n):
            out[i] += samples[i - delay] * gain
    return out


def env_adsr(t, dur, a, d, s_lvl, r):
    if t < a:
        return t / max(1e-5, a)
    if t < a + d:
        u = (t - a) / max(1e-5, d)
        return 1.0 - (1.0 - s_lvl) * u
    if t < dur - r:
        return s_lvl
    u = max(0.0, (dur - t) / max(1e-5, r))
    return s_lvl * u


def env_exp(t, attack, decay):
    if t < attack:
        return t / max(1e-5, attack)
    return math.exp(-(t - attack) / max(1e-5, decay))


def synth_banner_level():
    # Церемониальный удар Dark Souls + низкий минорно-квинтовый хор/медь + глубокий хвост
    dur = 2.60
    n = int(SR * dur)
    raw = []
    air = []
    freqs = [(55.0, 0.90, 1.35), (110.0, 0.55, 1.10), (164.81, 0.42, 0.95), (220.0, 0.25, 0.85), (261.63, 0.16, 0.72)]
    for i in range(n):
        t = i / SR
        # саб-удар в начале с лёгким падением питча
        sub_f = 52.0 + 36.0 * math.exp(-t / 0.08)
        v = math.sin(2.0 * math.pi * sub_f * t) * env_exp(t, 0.015, 0.55) * 0.75
        for f, amp, dec in freqs:
            vib = 1.0 + 0.0025 * math.sin(2.0 * math.pi * 4.2 * t)
            v += math.sin(2.0 * math.pi * f * vib * t) * amp * env_exp(t, 0.06, dec)
        raw.append(v)
        air.append(random.uniform(-1.0, 1.0) * env_exp(t, 0.08, 0.85))
    air = lowpass(air, 0.05)
    mix = [raw[i] + air[i] * 0.35 for i in range(n)]
    mix = add_reverb(mix, wet=0.48, decay=0.58)
    write_wav('banner_level.wav', mix, 0.85)


def synth_banner_zone():
    # Мягкий атмосферный гонг + квинтовый отзвук для районов и крыльев убежища
    dur = 1.90
    n = int(SR * dur)
    raw = []
    air = []
    freqs = [(73.42, 0.72, 0.95), (146.83, 0.48, 0.80), (220.0, 0.32, 0.65), (329.63, 0.14, 0.50)]
    for i in range(n):
        t = i / SR
        v = 0.0
        for f, amp, dec in freqs:
            v += math.sin(2.0 * math.pi * f * t) * amp * env_exp(t, 0.05, dec)
        raw.append(v)
        air.append(random.uniform(-1.0, 1.0) * env_exp(t, 0.06, 0.45))
    air = lowpass(air, 0.07)
    mix = [raw[i] + air[i] * 0.28 for i in range(n)]
    mix = add_reverb(mix, wet=0.42, decay=0.50)
    write_wav('banner_zone.wav', mix, 0.78)


def synth_banner_interior():
    # Глухой комнатный резонанс + лёгкий металлический отклик при входе в здание
    dur = 1.60
    n = int(SR * dur)
    raw = []
    for i in range(n):
        t = i / SR
        v = (
            math.sin(2.0 * math.pi * 82.41 * t) * 0.65 * env_exp(t, 0.02, 0.55)
            + math.sin(2.0 * math.pi * 123.47 * t) * 0.42 * env_exp(t, 0.03, 0.48)
            + math.sin(2.0 * math.pi * 246.94 * t) * 0.22 * env_exp(t, 0.04, 0.40)
            + math.sin(2.0 * math.pi * 493.88 * t) * 0.09 * env_exp(t, 0.02, 0.26)
        )
        raw.append(v)
    mix = add_reverb(raw, wet=0.45, decay=0.48)
    write_wav('banner_interior.wav', mix, 0.75)


def synth_door_transition():
    # Тяжёлая дверная защёлка + глухой деревянно-металлический толчок
    dur = 0.75
    n = int(SR * dur)
    latch = []
    thud = []
    for i in range(n):
        t = i / SR
        # 1) щелчок ручки в 0.0с
        c1 = (random.uniform(-1.0, 1.0) * 0.5 + math.sin(2.0 * math.pi * 1450 * t) * 0.5) * env_exp(t, 0.002, 0.022)
        # 2) глухой стук полотна в 0.14с
        t2 = max(0.0, t - 0.14)
        c2 = (math.sin(2.0 * math.pi * (88.0 + 40.0 * math.exp(-t2 / 0.03)) * t2) * 0.8 + random.uniform(-1.0, 1.0) * 0.25) * (1.0 if t >= 0.14 else 0.0) * env_exp(t2, 0.004, 0.09)
        latch.append(c1)
        thud.append(c2)
    thud = lowpass(thud, 0.22)
    mix = [latch[i] * 0.55 + thud[i] * 0.90 for i in range(n)]
    mix = add_reverb(mix, wet=0.30, decay=0.40)
    write_wav('door_transition.wav', mix, 0.82)


def synth_deploy_horn():
    # Пневматический шлюз бункера + низкий гудок высадки
    dur = 1.80
    n = int(SR * dur)
    hiss = [random.uniform(-1.0, 1.0) * env_exp(i / SR, 0.04, 0.35) for i in range(n)]
    hiss = highpass(lowpass(hiss, 0.35), 0.75)
    horn = []
    for i in range(n):
        t = i / SR
        f = 65.41 + 12.0 * math.exp(-t / 0.25)
        v = (
            math.sin(2.0 * math.pi * f * t) * 0.75
            + math.sin(2.0 * math.pi * f * 1.5 * t) * 0.35
            + math.sin(2.0 * math.pi * f * 2.0 * t) * 0.20
        ) * env_adsr(t, dur, 0.14, 0.30, 0.45, 0.75)
        horn.append(v)
    mix = [hiss[i] * 0.35 + horn[i] * 0.85 for i in range(n)]
    mix = add_reverb(mix, wet=0.42, decay=0.52)
    write_wav('deploy_horn.wav', mix, 0.84)


def synth_ui_open():
    # Мягкое открытие панели/рюкзака: глухой толчок + восходящий PS1-двутон
    dur = 0.22
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        f = 360.0 + 180.0 * min(1.0, t / 0.10)
        v = math.sin(2.0 * math.pi * f * t) * 0.48 * env_exp(t, 0.006, 0.07)
        v += math.sin(2.0 * math.pi * 120.0 * t) * 0.45 * env_exp(t, 0.003, 0.035)
        v += random.uniform(-1.0, 1.0) * 0.18 * env_exp(t, 0.002, 0.025)
        out.append(v)
    out = lowpass(out, 0.42)
    write_wav('ui_open.wav', out, 0.72)


def synth_ui_close():
    # Мягкое закрытие окна: нисходящий тон + короткий щелчок
    dur = 0.18
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        f = 480.0 - 190.0 * min(1.0, t / 0.09)
        v = math.sin(2.0 * math.pi * f * t) * 0.46 * env_exp(t, 0.005, 0.055)
        v += random.uniform(-1.0, 1.0) * 0.16 * env_exp(t, 0.001, 0.02)
        out.append(v)
    out = lowpass(out, 0.38)
    write_wav('ui_close.wav', out, 0.68)


def synth_ui_hover():
    # Лёгкий тактильный тик наведения
    dur = 0.05
    n = int(SR * dur)
    out = [
        (math.sin(2.0 * math.pi * 1100.0 * (i / SR)) * 0.45 + random.uniform(-1.0, 1.0) * 0.15)
        * env_exp(i / SR, 0.001, 0.012)
        for i in range(n)
    ]
    write_wav('ui_hover.wav', lowpass(out, 0.50), 0.50)


def synth_ui_select():
    # Отчётливый выбор ячейки/пункта меню
    dur = 0.08
    n = int(SR * dur)
    out = [
        (math.sin(2.0 * math.pi * 680.0 * (i / SR)) * 0.55 + math.sin(2.0 * math.pi * 1360.0 * (i / SR)) * 0.20 + random.uniform(-1.0, 1.0) * 0.22)
        * env_exp(i / SR, 0.002, 0.022)
        for i in range(n)
    ]
    write_wav('ui_select.wav', lowpass(out, 0.55), 0.70)


def synth_ui_equip():
    # Двухфазный металлический лязг экипировки/смены ствола
    dur = 0.26
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        p1 = (math.sin(2.0 * math.pi * 420.0 * t) * 0.4 + random.uniform(-1.0, 1.0) * 0.45) * env_exp(t, 0.002, 0.03)
        t2 = max(0.0, t - 0.09)
        p2 = (math.sin(2.0 * math.pi * 880.0 * t2) * 0.55 + random.uniform(-1.0, 1.0) * 0.35) * (1.0 if t >= 0.09 else 0.0) * env_exp(t2, 0.001, 0.045)
        out.append(p1 + p2)
    write_wav('ui_equip.wav', lowpass(out, 0.48), 0.80)


def synth_ui_move():
    # Мягкий шелест сумки + лёгкий стук перекладывания предмета
    dur = 0.11
    n = int(SR * dur)
    rustle = [random.uniform(-1.0, 1.0) * env_exp(i / SR, 0.01, 0.032) for i in range(n)]
    rustle = highpass(lowpass(rustle, 0.40), 0.60)
    thump = [math.sin(2.0 * math.pi * 210.0 * (i / SR)) * 0.42 * env_exp(i / SR, 0.003, 0.028) for i in range(n)]
    write_wav('ui_move.wav', [rustle[i] * 0.7 + thump[i] for i in range(n)], 0.70)


def synth_ui_error():
    # Глухой двойной сигнал отказа (недостаточно денег/недоступно)
    dur = 0.24
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        b1 = math.sin(2.0 * math.pi * 170.0 * t) * env_exp(t, 0.004, 0.04) if t < 0.11 else 0.0
        t2 = max(0.0, t - 0.11)
        b2 = math.sin(2.0 * math.pi * 135.0 * t2) * env_exp(t2, 0.004, 0.055) if t >= 0.11 else 0.0
        out.append((b1 + b2) * 0.7)
    write_wav('ui_error.wav', lowpass(out, 0.35), 0.76)


def synth_ui_heal():
    # Тёплое мягкое трезвучие завершения лечения/отдыха
    dur = 0.50
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        v = (
            math.sin(2.0 * math.pi * 329.63 * t) * 0.50 * env_exp(t, 0.02, 0.18)
            + math.sin(2.0 * math.pi * 493.88 * t) * 0.38 * env_exp(max(0.0, t - 0.04), 0.02, 0.20) * (1.0 if t >= 0.04 else 0.0)
            + math.sin(2.0 * math.pi * 659.25 * t) * 0.26 * env_exp(max(0.0, t - 0.08), 0.02, 0.24) * (1.0 if t >= 0.08 else 0.0)
        )
        out.append(v)
    write_wav('ui_heal.wav', add_reverb(out, wet=0.35, decay=0.45), 0.76)


def synth_ui_death():
    # Тёмный нисходящий колокол гибели
    dur = 2.40
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        f = 110.0 * (1.0 - 0.32 * min(1.0, t / 1.8))
        v = (
            math.sin(2.0 * math.pi * f * t) * 0.75 * env_exp(t, 0.015, 0.95)
            + math.sin(2.0 * math.pi * (f * 1.06) * t) * 0.32 * env_exp(t, 0.02, 0.85)
            + math.sin(2.0 * math.pi * (f * 0.5) * t) * 0.65 * env_exp(t, 0.01, 1.15)
        )
        out.append(v)
    write_wav('ui_death.wav', add_reverb(out, wet=0.50, decay=0.56), 0.84)


def main():
    synth_banner_level()
    synth_banner_zone()
    synth_banner_interior()
    synth_door_transition()
    synth_deploy_horn()
    synth_ui_open()
    synth_ui_close()
    synth_ui_hover()
    synth_ui_select()
    synth_ui_equip()
    synth_ui_move()
    synth_ui_error()
    synth_ui_heal()
    synth_ui_death()
    print('ui audio synthesized: 14 files in', OUT)


if __name__ == '__main__':
    main()
