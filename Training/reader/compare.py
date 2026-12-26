#!/usr/bin/env python3
"""Scores a reader on saved views, without a replay: minutes instead of a quarter of an hour, for choosing what to replay.

    python compare.py <held-out|training|fresh> [state.pt ...]        "original" is always scored first

  plates    plates with three sure (0.9) and right readings on one track: about what a mode asks for
  right     sure and right views of plates, in %
  wrong     sure and wrong views of plates, per 100 sure ones
  other     sure views on tracks that are no plate of the answer sheet, in %
"""
import collections, os, sys
import numpy as np, torch
from data import truth, views, label_tracks, decode, PRIVATE
from model import Reader

FOLDERS = {'training': 'truth-road2', 'held-out': 'truth-road', 'fresh': 'truth-road3'}
SURE = 0.9


def run(net, pictures, device, batch=256):
    out = []
    with torch.no_grad():
        for i in range(0, len(pictures), batch):
            x = torch.from_numpy(np.array(pictures[i:i + batch])).to(device).permute(0, 3, 1, 2).float()
            out.append(net(x)[0].cpu().numpy())
    return np.concatenate(out)


def prepared(which, original, device):
    """[(clip, rows, pictures, labels)], labelled once, by the original reader's readings."""
    out = []
    for clip, plates in sorted(truth(FOLDERS[which]).items()):
        try:
            rows, pictures = views(clip)
        except FileNotFoundError:
            print(f'NO VIEWS of {clip}: left out', flush=True)
            continue
        if rows:
            out.append((clip, rows, pictures, label_tracks(rows, decode(run(original, pictures, device)), plates)))
    return out


def readings(net, sets, device):
    return [decode(run(net, pictures, device)) for _, _, pictures, _ in sets]


def score(read, sets, sure_at=SURE):
    plates = set()
    sure_right = sure_wrong = seen = other = other_sure = 0
    for (clip, rows, _, labels), readings_ in zip(sets, read):
        per_track = collections.Counter()
        for row, (text, confidence) in zip(rows, readings_):
            label = labels[row['track']]
            if row['width'] < 80:
                continue
            sure = confidence >= sure_at
            if label is None:
                other += 1; other_sure += sure
                continue
            seen += 1
            if sure and text == label:
                sure_right += 1; per_track[(row['track'], label)] += 1
            elif sure:
                sure_wrong += 1
        plates |= {(clip, label) for (track, label), n in per_track.items() if n >= 3}
    return dict(plates=len(plates), right=100 * sure_right / max(1, seen), wrong=100 * sure_wrong / max(1, sure_right + sure_wrong),
                other=100 * other_sure / max(1, other), views=seen, at=sure_at)


def matched(read, sets, bar):
    """At the lowest bar that lets no more wrong through than the original does at its own: how sure a network says it
    is depends on how it was trained, so the same bar means different things for two of them."""
    for at in np.arange(0.40, 0.996, 0.01):
        s = score(read, sets, float(at))
        if s['wrong'] <= bar['wrong'] and s['other'] <= bar['other']:
            return s
    return s


def show(name, s):
    print(f"{name:28} plates {s['plates']:3}  bar {s['at']:.2f}  right {s['right']:5.1f}%  wrong {s['wrong']:5.2f}  other {s['other']:5.1f}%  of {s['views']} views", flush=True)


def main():
    device = 'mps' if torch.backends.mps.is_available() else 'cpu'
    original = Reader().eval().to(device)
    sets = prepared(sys.argv[1], original, device)
    bar = score(readings(original, sets, device), sets)
    print(sum(len({l for l in labels.values() if l}) for *_, labels in sets), 'plates have a track the original reads at least nearly: the most a score can reach')
    show('original', bar)
    for path in sys.argv[2:]:
        net = Reader(); net.load_state_dict(torch.load(path, map_location='cpu')); net.eval().to(device)
        read = readings(net, sets, device)
        show(os.path.basename(path), score(read, sets))
        show('  as many errors as original', matched(read, sets, bar))


if __name__ == '__main__':
    main()
