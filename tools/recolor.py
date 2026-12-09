"""Перефарбовує кімоно (білі/сірі пікселі) в червоний (r###.png) і синій (b###.png)."""
import json, numpy as np
from PIL import Image
P = 'assets/sprites/'
anims = json.load(open(P + 'atlas.json'))['animations']
ids = sorted({i for k, v in anims.items() if not k.startswith(('enemy', 'bonus')) for i in v})
TINT = {'r': (1.0, 0.15, 0.15), 'b': (0.2, 0.35, 1.0)}
BELT = {'r': (255, 120, 200), 'b': (255, 220, 0)}
for i in ids:
    im = np.array(Image.open(P + 's%03d.png' % i).convert('RGBA')).astype(float)
    rgb = im[:, :, :3]; a = im[:, :, 3]
    mx = rgb.max(axis=2); mn = rgb.min(axis=2)
    gi = (a > 0) & (mx - mn < 30) & (mx > 60)
    belt = (a > 0) & (rgb[:, :, 0] > 150) & (rgb[:, :, 1] < 90) & (rgb[:, :, 2] < 90)
    for k in TINT:
        o = im.copy()
        lum = rgb.mean(axis=2) / 255
        for c in range(3):
            o[:, :, c] = np.where(gi, np.clip(lum * 255 * TINT[k][c] * 1.1, 0, 255), o[:, :, c])
            o[:, :, c] = np.where(belt, BELT[k][c], o[:, :, c])
        Image.fromarray(o.astype('uint8'), 'RGBA').save(P + '%s%03d.png' % (k, i))
print(len(ids), 'кадрів x2')
