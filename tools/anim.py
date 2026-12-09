"""Додає в atlas.json анімації та точку ніг (foot_x) для кожного кадру."""
import json, numpy as np
from PIL import Image
P = 'assets/sprites/'
raw = json.load(open(P + 'atlas.json'))
frames = raw['frames'] if isinstance(raw, dict) else raw
for f in frames:
    a = np.array(Image.open(P + 's%03d.png' % f['i']).convert('RGBA'))[:, :, 3] > 0
    h, w = a.shape
    # стопи: нижні 12% рядків, що мають пікселі
    rows = np.where(a.any(axis=1))[0]
    lo = rows.max()
    band = a[max(0, lo - max(2, h // 8)):lo + 1]
    cols = np.where(band.any(axis=0))[0]
    f['foot_x'] = float(cols.mean())
    f['foot_y'] = int(lo)
    top = int(rows.min())
    hc = np.where(a[top:top + 4].any(axis=0))[0]
    f['head_x'] = float(hc.mean())
    f['head_y'] = top

# --- кінчик кінцівки (точка колізії) і прив'язка по тулубу для ходьби ---
def torso_x(i):
    im = np.array(Image.open(P + 's%03d.png' % i).convert('RGBA')).astype(int)
    a = im[:, :, 3] > 0
    h = a.shape[0]
    white = (im[:, :, 0] > 170) & (im[:, :, 1] > 170) & (im[:, :, 2] > 170) & a
    ys, xs = np.where(white[int(h * 0.28):int(h * 0.55)])
    return float(xs.mean()) if len(xs) else None
for f in frames:
    a = np.array(Image.open(P + 's%03d.png' % f['i']).convert('RGBA'))[:, :, 3] > 0
    cols = np.where(a.any(axis=0))[0]
    tx = int(cols.max())
    rows = np.where(a[:, max(0, tx - 1):tx + 1].any(axis=1))[0]
    f['tip_x'] = float(tx)
    f['tip_y'] = float(rows.mean())
    f['anchor_x'] = f['foot_x']

anims = {
    'idle': [0], 'walk': [0, 1, 2, 3], 'punch': [19, 20], 'kick': [15, 16], 'low': [12, 14],
    'sweep': [21], 'block': [58], 'lunge': [18], 'bow': [27], 'uppercut': [19, 24], 'hit': [40], 'fall': [36, 37, 38, 39, 41, 42, 43], 'getup': [39, 36], 'dazed': [36, 38, 39], 'fall2': [44, 45, 46, 47], 'fall3': [36, 54, 55, 56, 57],
    'roll': [28, 4, 11, 10, 9, 8, 5], 'flykick': [69], 'down': [43], 'down_alt': [47],
    'enemy_red': [76], 'enemy_blue': [77], 'bonus_sign': [63],
}
# ходьба: тулуб стоїть на місці, рухаються ноги (прив'язка по центру тулуба відносно кадру 0)
_walk = anims['walk']
_t0 = torso_x(_walk[0])
_off = frames[_walk[0]]['foot_x'] - _t0
for _i in _walk:
    _t = torso_x(_i)
    if _t is not None:
        frames[_i]['anchor_x'] = _t + _off
json.dump({'frames': frames, 'animations': anims}, open(P + 'atlas.json', 'w'), indent=1)
print(len(frames), 'frames')
