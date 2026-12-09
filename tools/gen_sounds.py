"""Синтезує прості звуки (WAV 16-bit mono) в assets/audio/."""
import wave, struct, math, random
R = 22050
def save(name, f0, f1, dur, noise=0.0, vol=0.5):
    n = int(R * dur); out = []; ph = 0
    for i in range(n):
        t = i / n; f = f0 + (f1 - f0) * t; ph += 2 * math.pi * f / R
        s = (1 - noise) * math.sin(ph) + noise * random.uniform(-1, 1)
        out.append(int(32767 * vol * s * (1 - t) ** 2))
    w = wave.open('assets/audio/%s.wav' % name, 'wb')
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
    w.writeframes(b''.join(struct.pack('<h', v) for v in out)); w.close()
save('swing', 600, 200, 0.12, 0.6, 0.3)
save('hit_half', 220, 90, 0.12, 0.4)
save('hit_full', 160, 50, 0.22, 0.5, 0.7)
save('block', 900, 700, 0.07, 0.3, 0.4)
save('knockdown', 120, 30, 0.5, 0.5, 0.8)
save('round', 440, 880, 0.4, 0.0, 0.4)
save('bonus', 600, 1200, 0.3, 0.0, 0.4)

def seq(name, notes, dur=0.12, vol=0.4):
    out = []
    for f in notes:
        n = int(R * dur)
        for i in range(n):
            t = i / n
            out.append(int(32767 * vol * math.sin(2 * math.pi * f * i / R) * (1 - t) ** 1.5))
    w = wave.open('assets/audio/%s.wav' % name, 'wb')
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
    w.writeframes(b''.join(struct.pack('<h', v) for v in out)); w.close()
def warble(name, base, dur, rate=9, vol=0.4):
    n = int(R * dur); ph = 0; out = []
    for i in range(n):
        t = i / n; f = base + 150 * math.sin(2 * math.pi * rate * t * dur)
        ph += 2 * math.pi * f / R
        out.append(int(32767 * vol * math.sin(ph) * (1 - t)))
    w = wave.open('assets/audio/%s.wav' % name, 'wb')
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
    w.writeframes(b''.join(struct.pack('<h', v) for v in out)); w.close()
save('roll', 150, 500, 0.25, 0.5, 0.3)
save('fly', 300, 900, 0.3, 0.4, 0.3)
save('getup', 200, 320, 0.18, 0.2, 0.3)
save('tick', 1000, 1000, 0.05, 0.0, 0.3)
save('gong', 180, 120, 0.8, 0.1, 0.6)
warble('dizzy', 700, 0.6)
seq('win', [523, 659, 784, 1047], 0.15)
seq('lose', [392, 330, 262, 196], 0.18)
