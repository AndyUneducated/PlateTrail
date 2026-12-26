#!/usr/bin/env python3
"""Trains the plate reader further, on what it is shown on the road.

    python train.py <out.pt> [--steps 1500] [--rate 3e-5] [--anchor 0.5] [--sheets 0.3]

Learns from the views of plates in the seventeen tuning clips (truth-road2), the views the present reader gets wrong
included, and from plates cut from collectors' sheets, spoilt the way the road spoils them. Never from the eight
held-out clips or the fresh ones: they are what the result is judged on. On views that are no known plate it is held to
what the original reader says ("anchor"), so that it does not grow surer of things nobody can read.
"""
import argparse, os, random, re, time
import numpy as np, torch, torch.nn.functional as F
from PIL import Image
from data import PRIVATE, SLOTS, H, W, encode, decode, load, close
from model import Reader
from compare import prepared, run


def sheets(original, device):
    """Plates from collectors' sheets, read left to right, 1985 and later; those the reader makes something else of are left out."""
    folder = os.path.join(PRIVATE, 'chars', 'real')
    names, texts = [], []
    for item in load(os.path.join(folder, 'annotations.json')):
        boxes = sorted(item['annotations'], key=lambda a: a['coordinates']['x'])
        year = re.search(r'-(19[89]\d|20\d\d)-', item['image'])
        ys = [b['coordinates']['y'] for b in boxes]
        if not year or int(year[1]) < 1985 or not 4 <= len(boxes) <= 8 or max(ys) - min(ys) > 0.12:
            continue
        names.append(item['image']); texts.append(''.join(b['label'] for b in boxes))
    pictures = np.stack([np.asarray(Image.open(os.path.join(folder, n)).convert('RGB').resize((W, H), Image.LANCZOS)) for n in names])
    readings = decode(run(original, pictures, device))
    keep = [i for i, (r, t) in enumerate(zip(readings, texts)) if close(r[0], t)]
    return pictures[keep], [texts[i] for i in keep]


def spoil(x, strong):
    """Box a little off, light, and for `strong` pictures small, smeared sideways and noisy. x: N x 3 x H x W, 0...255."""
    n, d = len(x), x.device
    r = lambda lo, hi: torch.rand(n, device=d) * (hi - lo) + lo
    theta = torch.zeros(n, 2, 3, device=d)
    theta[:, 0, 0], theta[:, 1, 1] = r(.94, 1.06), r(.92, 1.08)
    theta[:, 0, 1], theta[:, 1, 0] = r(-.03, .03), r(-.06, .06)
    theta[:, 0, 2], theta[:, 1, 2] = r(-.04, .04), r(-.06, .06)
    x = F.pad(x, (8, 8, 8, 8), mode='replicate')      # the GPU knows no border padding: a rim is added and cut off again
    x = F.grid_sample(x, F.affine_grid(theta, x.shape, align_corners=False), padding_mode='zeros', align_corners=False)[:, :, 8:-8, 8:-8]
    if strong:
        out = []
        for one in x.cpu():      # shrinking by area is not on the GPU
            one = one[None]
            w = random.randint(34, 110)
            one = F.interpolate(F.interpolate(one, (max(14, w // 2), w), mode='area'), (H, W), mode='bicubic', align_corners=False)
            k = random.choice([1, 1, 3, 5])
            if k > 1:
                one = F.avg_pool2d(F.pad(one, (k // 2, k // 2, 0, 0), mode='replicate'), (1, k), 1)
            out.append(one)
        x = torch.cat(out).to(d) + torch.randn_like(x) * r(0, 9)[:, None, None, None]
    x = (x.clamp(0, 255) / 255) ** r(.7, 1.45)[:, None, None, None]
    return ((x - .5) * r(.75, 1.2)[:, None, None, None] + .5).clamp(0, 1) * 255


def main():
    p = argparse.ArgumentParser(); p.add_argument('out'); p.add_argument('--steps', type=int, default=1500); p.add_argument('--rate', type=float, default=3e-5)
    p.add_argument('--anchor', type=float, default=.5); p.add_argument('--sheets', type=float, default=.3); p.add_argument('--batch', type=int, default=64)
    p.add_argument('--smooth', type=float, default=.05); p.add_argument('--seed', type=int, default=1)
    a = p.parse_args()
    random.seed(a.seed); np.random.seed(a.seed); torch.manual_seed(a.seed)
    device = 'mps' if torch.backends.mps.is_available() else 'cpu'
    original = Reader().eval().to(device)
    by_plate, unknown = {}, []
    for clip, rows, pictures, labels in prepared('training', original, device):
        for i, row in enumerate(rows):
            label = labels[row['track']]
            if row['width'] < 56:
                continue
            if label is None:
                unknown.append((pictures, i))
            else:
                by_plate.setdefault((clip, label), []).append((pictures, i))
    plates = sorted(by_plate)
    weights = np.array([len(by_plate[k]) ** .5 for k in plates]); weights /= weights.sum()
    sheet, sheet_texts = sheets(original, device)
    print(f"{len(plates)} plates, {sum(map(len, by_plate.values()))} views; {len(unknown)} views of other things; {len(sheet)} plates from sheets", flush=True)

    net = Reader().to(device).eval()      # nothing in it behaves differently in training
    frozen = {id(q) for q in net.stem()}
    for q in net.stem(): q.requires_grad_(False)
    params = [q for q in net.parameters() if id(q) not in frozen]
    optimiser = torch.optim.AdamW(params, lr=a.rate, weight_decay=1e-4)
    schedule = torch.optim.lr_scheduler.OneCycleLR(optimiser, a.rate, total_steps=a.steps, pct_start=.08)
    n_sheet = int(a.batch * a.sheets); n_other = a.batch // 5; n_road = a.batch - n_sheet - n_other
    tensor = lambda items: torch.from_numpy(np.stack([np.array(m[i]) for m, i in items])).to(device).permute(0, 3, 1, 2).float()
    began, total = time.time(), 0
    for step in range(1, a.steps + 1):
        chosen = [plates[i] for i in np.random.choice(len(plates), n_road, p=weights)]
        x = [spoil(tensor([random.choice(by_plate[k]) for k in chosen]), False)]
        y = [encode(k[1]) for k in chosen]
        if n_sheet:
            s = np.random.randint(len(sheet), size=n_sheet)
            x.append(spoil(torch.from_numpy(sheet[s]).to(device).permute(0, 3, 1, 2).float(), True)); y += [encode(sheet_texts[i]) for i in s]
        x.append(spoil(tensor(random.sample(unknown, n_other)), False))
        x = torch.cat(x); target = torch.from_numpy(np.stack(y)).to(device)
        with torch.no_grad(): before = original(x)[0].clamp_min(1e-7)
        now = net(x)[0].clamp_min(1e-7).log()
        known = len(target)
        learn = F.nll_loss(now[:known].reshape(-1, now.shape[-1]), target.reshape(-1)) * (1 - a.smooth) - a.smooth * now[:known].mean()
        hold = (before * (before.log() - now)).sum(-1).mean(-1)
        loss = learn + a.anchor * (hold[known:].mean() + .2 * hold[:known].mean())
        optimiser.zero_grad(); loss.backward()
        torch.nn.utils.clip_grad_norm_(params, 1.0)
        optimiser.step(); schedule.step(); total += float(loss)
        if step % 100 == 0:
            print(f"step {step}  loss {total / 100:.4f}  {time.time() - began:.0f} s", flush=True); total = 0
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    torch.save({k: v.cpu() for k, v in net.state_dict().items()}, a.out)


if __name__ == '__main__':
    main()
