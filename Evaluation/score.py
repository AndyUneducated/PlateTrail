#!/usr/bin/env python3
"""Scores whole runs of the pipeline against the by-eye answers.

    python3 -I Evaluation/score.py [-v] [--json] <run folder>...

A run folder holds one JSON per clip, as Evaluation/replay.sh writes them. The answers stay in TestData/private
(PLATE_PRIVATE to move them): truth-road and truth-road2 are the clips settings are tuned on, truth-road3 the fresh
clips nothing may be tuned on, truth-wall the drawn plate walls.

found    a readable plate recorded exactly
misread  not found, and a record is one character from it
missed   neither
wrong    a record that is one character from a readable plate, or was judged wrong or no plate by eye
unsure   a record nobody can judge from its picture; unchecked: nobody has looked yet (Evaluation/judge.py)
"""
import collections, glob, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PRIVATE = os.environ.get('PLATE_PRIVATE', os.path.join(HERE, '..', 'TestData', 'private'))
SETS = {'tuning': ('truth-road', 'truth-road2'), 'fresh': ('truth-road3',)}
RED_LINES = {'most': 10.0, 'steady': 2.0, 'confirmedOnly': 2.0}


def load(path, missing=None):
    if not os.path.exists(path) and missing is not None:
        return missing
    with open(path) as f:
        return json.load(f)


def answers(name):
    clips = {}
    for folder in SETS[name]:
        clips.update(load(os.path.join(PRIVATE, folder, 'truth.json'), {'clips': {}})['clips'])
    return clips


def verdicts():
    return load(os.path.join(PRIVATE, 'answers', 'verdicts.json'), {})


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        new = [i]
        for j, y in enumerate(b, 1):
            new.append(min(row[j] + 1, new[j - 1] + 1, row[j - 1] + (x != y)))
        row = new
    return row[-1]


def run_file(folder, clip):
    path = os.path.join(folder, clip + '.json')
    return load(path) if os.path.exists(path) else None


def score_clips(folder, name, judged):
    total, details, unchecked = collections.Counter(), [], []
    for clip, truth in answers(name).items():
        run = run_file(folder, clip)
        if run is None:
            total['clips missing'] += 1
            continue
        records = [r['text'] for r in run['confirmations']]
        plates = {t['text'] for t in truth}
        for t in truth:
            near = any(distance(t['text'], r) == 1 for r in records if r not in plates)
            kind = 'found' if t['text'] in records else 'misread' if near else 'missed'
            total[kind] += 1
            if kind != 'found':
                details.append((clip, t['text'], kind, '%d px' % t['width'], '%.1f s' % (t['last'] - t['first'])))
        for r in records:
            verdict = judged.get(r, 'unchecked').split(':')[0]
            if r in plates or (verdict == 'right' and not any(distance(p, r) == 1 for p in plates)):
                total['right'] += 1
                continue
            kind = 'wrong' if verdict in ('wrong', 'notplate') or any(distance(p, r) == 1 for p in plates) else verdict
            total[kind] += 1
            details.append((clip, r, 'record ' + kind))
            if kind == 'unchecked':
                unchecked.append((clip, r))
    readable = total['found'] + total['misread'] + total['missed']
    known = total['right'] + total['wrong']
    return {'readable': readable, 'found': total['found'], 'misread': total['misread'], 'missed': total['missed'],
            'right': total['right'], 'wrong': total['wrong'], 'wrongPercent': round(100 * total['wrong'] / max(1, known), 1),
            'unsure': total['unsure'], 'unchecked': total['unchecked'], 'clipsMissing': total['clips missing']}, details


def score_wall(folder):
    total = collections.Counter()
    for path in sorted(glob.glob(os.path.join(PRIVATE, 'truth-wall', '*.json'))):
        run = run_file(folder, os.path.basename(path)[:-5])
        if run is None:
            total['clipsMissing'] += 1
            continue
        truth = load(path)
        readable, every = set(truth['readable']), set(truth['all'])
        records = {c['text'] for c in run['confirmations']}
        total['readable'] += len(readable)
        total['found'] += len(records & readable)
        for r in records - every:
            total['misread' if min(distance(r, p) for p in every) <= 2 else 'wrong'] += 1
    return {k: total[k] for k in ('readable', 'found', 'misread', 'wrong', 'clipsMissing')}


def made_with(folder):
    """The mode, and a complaint when the clips of one run were not all made the same way."""
    seen = set()
    for path in glob.glob(os.path.join(folder, '*.json')):
        if path.endswith(('.trace.json', '.tmp.json')):
            continue
        run = load(path)
        if run.get('profile'):
            seen.add((run['profile']['name'], json.dumps(run['profile'], sort_keys=True), json.dumps(run.get('models'), sort_keys=True),
                      json.dumps(run.get('environment'), sort_keys=True)))
        else:
            seen.add((None, '', '', ''))
    if len(seen) > 1:
        return None, 'MIXED: the clips of this run were not all made with the same settings, models or variables'
    mode = next(iter(seen))[0] if seen else None
    return mode, None if mode else 'made before runs recorded their settings: check by hand what it stands for'


def main():
    verbose, as_json = '-v' in sys.argv, '--json' in sys.argv
    judged, out = verdicts(), {}
    for folder in [a for a in sys.argv[1:] if not a.startswith('-')]:
        name = os.path.basename(os.path.normpath(folder))
        mode, note = made_with(folder)
        entry = {'mode': mode, 'note': note}
        details = {}
        for which in SETS:
            entry[which], details[which] = score_clips(folder, which, judged)
        entry['wall'] = score_wall(folder)
        out[name] = entry
        if as_json:
            continue
        print('%s  [%s]%s' % (name, mode or 'mode not recorded', '  ! ' + note if note else ''))
        for which in SETS:
            s = entry[which]
            line = '  %-7s found %3d of %3d (%2.0f%%)  misread %2d  missed %3d | records right %3d  wrong %2d (%.1f%%)  unsure %d  unchecked %d' % (
                which, s['found'], s['readable'], 100 * s['found'] / max(1, s['readable']), s['misread'], s['missed'],
                s['right'], s['wrong'], s['wrongPercent'], s['unsure'], s['unchecked'])
            if s['clipsMissing']:
                line += '  CLIPS MISSING %d' % s['clipsMissing']
            if mode in RED_LINES and s['wrongPercent'] > RED_LINES[mode]:
                line += '  OVER THE RED LINE (%g%%)' % RED_LINES[mode]
            print(line)
            if verbose:
                for d in details[which]:
                    print('      ', *d)
        w = entry['wall']
        print('  wall    found %3d of %3d  misread %d  wrong %d%s' % (w['found'], w['readable'], w['misread'], w['wrong'],
              '  CLIPS MISSING %d' % w['clipsMissing'] if w['clipsMissing'] else ''))
    if as_json:
        print(json.dumps(out, indent=1))


if __name__ == '__main__':
    main()
