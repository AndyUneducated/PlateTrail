#!/usr/bin/env python3
"""Would adding up a plate's views beat counting its sure ones? Tried on saved views, without a replay.

    python fuse.py            chooses on the tuning clips, confirms on the held-out ones

count   as the app does in "As many as possible": the first number read surely (0.9 on every character) on three views
fuse    each slot's log-probabilities are added over the views so far, times `weight` (views of one track are not
        independent); recorded at three views or more once the least sure slot passes `bar`

right   plates of the answer sheet recorded rightly on some track     wrong   tracks of such plates recorded as another number
other   tracks that are no plate of the sheet, recorded as something: readable or not, nobody has looked
"""
import collections
import numpy as np, torch
from compare import prepared, run
from data import BLANK, decode, ALPHABET
from model import Reader


def tracks(sets, net, device, least=80):
    for clip, rows, pictures, labels in sets:
        p = run(net, pictures, device)
        by = collections.defaultdict(list)
        for i, r in enumerate(rows):
            if r['width'] >= least: by[r['track']].append(i)
        for t, ix in by.items(): yield clip, labels[t], p[ix]


def count(p, n=3, bar=0.9):
    seen = collections.Counter()
    for text, c in decode(p):
        if c >= bar and len(text) >= 2:
            seen[text] += 1
            if seen[text] >= n: return text


def fuse(p, weight, bar, floor=1e-3, n=3):
    if len(p) < n: return None
    total = np.cumsum(np.log(np.maximum(p, floor)), 0) * weight
    q = np.exp(total - total.max(-1, keepdims=True)); q /= q.sum(-1, keepdims=True)
    for text, c in decode(q[n - 1:]):
        if c >= bar and len(text) >= 2: return text


def tally(items, rule):
    right, wrong, other = set(), 0, 0
    for clip, label, p in items:
        text = rule(p)
        if text is None: continue
        if label is None: other += 1
        elif text == label: right.add((clip, label))
        else: wrong += 1
    return len(right), wrong, other


def main():
    device = 'mps' if torch.backends.mps.is_available() else 'cpu'
    net = Reader().eval().to(device)
    data = {w: list(tracks(prepared(w, net, device), net, device)) for w in ('training', 'held-out')}
    for w in data: print(w, 'count', tally(data[w], count), 'of', len({(c, l) for c, l, _ in data[w] if l}), flush=True)
    for weight in (.15, .25, .35, .5, .75, 1):
        for bar in (.8, .9, .95, .98, .995):
            rule = lambda p: fuse(p, weight, bar)
            print(f'fuse {weight} {bar}', *(f'{w} {tally(data[w], rule)}' for w in data), flush=True)


if __name__ == '__main__':
    main()
