#!/usr/bin/env python3
"""Proposes answers for footage nobody has read yet, from the views saved of it (`plate-bench run ... --views`).

    python label.py <clip>...           writes TestData/private/reader/labels/<clip>.json and prints a summary
    python label.py --check             how good the proposals are on the held-out clips, whose answers are known

  sure    at least eight sure readings of one number on a track, at least nine in ten of its sure readings, and a
          view that is large enough: may be trained on as they are
  look    read now and then, or two ways: for a person to settle, the widest views first

A proposal is the present reader's own opinion. Training on it teaches the views in which the reader fails between the
ones in which it does not; it can teach nothing about plates it always reads wrongly. Those are among "look".
"""
import collections, json, os, sys
import torch
from compare import FOLDERS, run
from data import PRIVATE, close, decode, truth, views
from model import Reader

SURE, LEAST, SHARE, WIDTH = 0.9, 8, 0.9, 100


def propose(rows, readings):
    tracks = collections.defaultdict(list)
    for i, row in enumerate(rows):
        tracks[row['track']].append(i)
    out = []
    for track, indices in tracks.items():
        sure = collections.Counter(readings[i][0] for i in indices if readings[i][1] >= SURE)
        if not sure:
            continue
        text, n = sure.most_common(1)[0]
        times, width = [rows[i]['time'] for i in indices], max(rows[i]['width'] for i in indices)
        enough = n >= LEAST and n >= SHARE * sum(sure.values()) and width >= WIDTH
        if enough or (n >= 2 and width >= WIDTH):
            out.append(dict(text=text, track=track, first=min(times), last=max(times), width=round(width), readings=n, looks=len(indices),
                            kind='sure' if enough else 'look', others=[t for t, _ in sure.most_common(4)[1:]]))
    return sorted(out, key=lambda p: -p['width'])


def main():
    check = sys.argv[1:] == ['--check']
    known = truth(FOLDERS['held-out']) if check else {}
    device = 'mps' if torch.backends.mps.is_available() else 'cpu'
    net = Reader().eval().to(device)
    tally, wrong, found = collections.Counter(), [], set()
    for clip in (sorted(known) if check else sys.argv[1:]):
        rows, pictures = views(clip)
        proposals = propose(rows, decode(run(net, pictures, device)))
        if check:
            for p in proposals:
                if p['kind'] != 'sure': tally['look'] += 1; continue
                near = [t['text'] for t in known[clip] if close(p['text'], t['text'])]
                verdict = 'right' if p['text'] in near else 'wrong' if near else 'not on the sheet'
                tally[verdict] += 1
                if verdict == 'right': found.add((clip, p['text']))
                if verdict == 'wrong': wrong.append((clip, p['text'], near, p['readings']))
            continue
        folder = os.path.join(PRIVATE, 'reader', 'labels'); os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, clip + '.json'), 'w') as f: json.dump(proposals, f, indent=1)
        kinds = collections.Counter(p['kind'] for p in proposals)
        print(f"{clip}: {kinds['sure']} sure, {kinds['look']} to look at")
    if check:
        print(dict(tally), f"{len(found)} of {sum(map(len, known.values()))} plates labelled")
        for w in wrong: print('  wrong:', *w)


if __name__ == '__main__':
    main()
