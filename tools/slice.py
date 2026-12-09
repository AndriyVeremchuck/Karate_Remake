import sys, json
import numpy as np
from PIL import Image
from scipy import ndimage as ndi
src, out = sys.argv[1], 'assets/sprites'
im = Image.open(src).convert('RGBA'); a = np.array(im)
white = (a[..., :3] == 255).all(-1)
# фон = білі пікселі, зв'язані з краєм (біле кімоно всередині лишається)
lab, _ = ndi.label(white)
edge = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
bg = np.isin(lab, list(edge))
a[bg, 3] = 0
fg = ~bg
# групуємо шматки одного спрайта (голова/руки/ноги) розширенням
grp, n = ndi.label(ndi.binary_dilation(fg, iterations=1))
boxes = []
for i, sl in enumerate(ndi.find_objects(grp), 1):
    m = fg[sl] & (grp[sl] == i)
    if m.sum() < 15: continue
    boxes.append([sl[1].start, sl[0].start, sl[1].stop, sl[0].stop])
# порядок: рядки зверху вниз, зліва направо
boxes.sort(key=lambda b: (b[1] + b[3]) // 2)
rows, cur = [], [boxes[0]]
for b in boxes[1:]:
    if abs((b[1]+b[3])/2 - np.mean([(c[1]+c[3])/2 for c in cur])) > 45: rows.append(cur); cur = [b]
    else: cur.append(b)
rows.append(cur)
meta, k = [], 0
for r, row in enumerate(rows):
    for b in sorted(row):
        # зберігаємо піксельні знизу-центр для єдиної "точки ніг"
        Image.fromarray(a).crop(b).save(f'{out}/s{k:03d}.png')
        meta.append({'i': k, 'row': r, 'x': b[0], 'y': b[1], 'w': b[2]-b[0], 'h': b[3]-b[1]}); k += 1
json.dump(meta, open(f'{out}/atlas.json', 'w'), indent=1)
print(k, 'sprites;', [len(r) for r in rows])
