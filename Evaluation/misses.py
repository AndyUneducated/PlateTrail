#!/usr/bin/env python3
"""Why readable plates were not recorded: for each, the first step at which it fell out.

    python3 -I Evaluation/misses.py [-v] <run folder> [tuning|fresh]

Reads the traces replay.sh writes. A look is taken to be at a plate when the plate reader's number is close to it.

  never read      no look read anything close to it
  few looks       close readings, but fewer looks than readings needed: gone before it was looked at enough
  few right       enough looks, too few counted readings of exactly the number
  split           enough right readings, but on different tracks
  not endorsed    a doubtful number the system's recogniser never agreed with
  other           enough right readings on one track, and still not recorded
"""
import collections, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from score import answers, load  # noqa: E402

COUNTED = ('endorsed', 'unendorsed', 'spared')


def common(a, b):
    d = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i, x in enumerate(a):
        for j, y in enumerate(b):
            d[i + 1][j + 1] = d[i][j] + 1 if x == y else max(d[i][j + 1], d[i + 1][j])
    return d[-1][-1]


def close(reading, plate):
    if not reading:
        return False
    reading, plate = reading.replace('O', '0'), plate.replace('O', '0')
    return abs(len(reading) - len(plate)) <= 2 and common(reading, plate) >= max(2, len(plate) - 2)


def main():
    args = [a for a in sys.argv[1:] if a != '-v']
    if not args:
        sys.exit(__doc__)
    folder, which = args[0], args[1] if len(args) > 1 else 'tuning'
    causes, by_time, found = collections.Counter(), collections.defaultdict(collections.Counter), 0
    for clip, truth in sorted(answers(which).items()):
        run_path, trace_path = (os.path.join(folder, clip + end) for end in ('.json', '.trace.json'))
        if not (os.path.exists(run_path) and os.path.exists(trace_path)):
            print('no trace for', clip)
            continue
        run, rows = load(run_path), load(trace_path)
        needed = (run.get('profile') or {}).get('reading', {}).get('agreeingReadings', 3)
        records = {r['text'] for r in run['confirmations']}
        for t in truth:
            if t['text'] in records:
                found += 1
                continue
            near = [r for r in rows if close(r.get('reader'), t['text'])]
            right = [r for r in near if r['reader'] == t['text'] and r.get('step') in COUNTED]
            tracks = collections.Counter(r['track'] for r in right)
            doubtful = not re.search('[A-Z]', t['text']) or re.search('[IOQ]', t['text'])
            if not near:
                cause = 'never read'
            elif len(near) < needed:
                cause = 'few looks'
            elif len(right) < needed:
                cause = 'few right'
            elif max(tracks.values()) < needed:
                cause = 'split'
            elif doubtful and not any(r['step'] == 'endorsed' for r in right):
                cause = 'not endorsed'
            else:
                cause = 'other'
            seconds = t['last'] - t['first']
            causes[cause] += 1
            by_time['<1 s' if seconds < 1 else '1-2 s' if seconds < 2 else '2-4 s' if seconds < 4 else '4 s+'][cause] += 1
            if '-v' in sys.argv:
                print('%-16s %-9s %3d px %5.1f s  looks %3d  right %2d  %s  %s' % (
                    clip, t['text'], t['width'], seconds, len(near), len(right), cause,
                    collections.Counter(r['reader'] for r in near).most_common(3)))
    print('found %d, missed %d' % (found, sum(causes.values())))
    for cause, n in causes.most_common():
        print('  %3d  %s' % (n, cause))
    for band in ('<1 s', '1-2 s', '2-4 s', '4 s+'):
        print('  %-6s %s' % (band, dict(by_time[band])))


if __name__ == '__main__':
    main()
