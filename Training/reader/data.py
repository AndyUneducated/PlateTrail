"""Labelled pictures for training and scoring the plate reader. Shared by train.py and compare.py.

Pictures are what `plate-bench run ... --views` saves: exactly what the reader is shown, 128 by 64.
"""
import collections, json, os, sys
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
PRIVATE = os.environ.get('PLATE_PRIVATE', os.path.join(ROOT, 'TestData', 'private'))
sys.path.insert(0, os.path.join(ROOT, 'Evaluation'))
from misses import close  # noqa: E402

ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_'
SLOTS, H, W = 10, 64, 128
BLANK = ALPHABET.index('_')


def encode(text):
    return np.array([ALPHABET.index(c) for c in text.ljust(SLOTS, '_')[:SLOTS]], np.int64)


def decode(probabilities):
    """As PlateNumberReader.decode: the most probable character of each slot, and the least of their probabilities."""
    best, value = probabilities.argmax(-1), probabilities.max(-1)
    out = []
    for b, v in zip(best, value):
        keep = b != BLANK
        out.append((''.join(ALPHABET[i] for i in b[keep]), float(v[keep].min()) if keep.any() else 0.0))
    return out


def load(path):
    with open(path) as f:
        return json.load(f)


def truth(folder):
    """clip -> [{text, first, last, ...}]. truth-road2: the clips that may be trained on; truth-road: held out; truth-road3: fresh."""
    return load(os.path.join(PRIVATE, folder, 'truth.json'))['clips']


def views(clip, folder='views'):
    base = os.path.join(PRIVATE, 'reader', folder, clip)
    rows = load(base + '.json')
    return rows, np.memmap(base + '.rgb', np.uint8, 'r').reshape(-1, H, W, 3)


def label_tracks(rows, readings, plates):
    """track -> text, or None for a track that is no plate on the answer sheet.

    A track belongs to a plate when, within the time the plate is in view, at least two and at least a third of its
    readings come close to the plate's number, more than for any other plate. All its views then get the plate's number,
    the ones the present reader gets wrong included: those are what there is to learn from.
    """
    tracks = collections.defaultdict(list)
    for i, row in enumerate(rows):
        tracks[row['track']].append(i)
    labels = {}
    for track, indices in tracks.items():
        votes = collections.Counter()
        for i in indices:
            for p in plates:
                if p['first'] - 1 <= rows[i]['time'] <= p['last'] + 1 and close(readings[i][0], p['text']):
                    votes[p['text']] += 1
        top = votes.most_common(2)
        sure = top and top[0][1] >= max(2, len(indices) / 3) and (len(top) == 1 or top[0][1] >= 2 * top[1][1])
        labels[track] = top[0][0] if sure else None
    return labels
