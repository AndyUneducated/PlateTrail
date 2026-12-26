#!/usr/bin/env python3
"""Records nobody has judged yet: their pictures on sheets, and the verdicts given by eye.

    python3 -I Evaluation/judge.py sheets <run folder>...     sheets of 12, four across, in the order printed
    python3 -I Evaluation/judge.py set TEXT=verdict...        right | wrong:<the plate> | unsure | notplate

Judge from the picture alone, before looking at which run a record came from. Needs ffmpeg for the sheets.
"""
import glob, json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from score import PRIVATE, answers, load, verdicts  # noqa: E402

VERDICTS = os.path.join(PRIVATE, 'answers', 'verdicts.json')


def sheets(folders):
    judged, truth, todo = verdicts(), {**answers('tuning'), **answers('fresh')}, {}
    for folder in folders:
        for path in sorted(glob.glob(os.path.join(folder, '*.json'))):
            clip = os.path.basename(path)[:-5]
            if clip not in truth:
                continue
            plates = {t['text'] for t in truth[clip]}
            for r in load(path)['confirmations']:
                if r['text'] not in plates and r['text'] not in judged and r['text'] not in todo and r.get('picture'):
                    todo[r['text']] = os.path.join(folder, 'pics', r['picture'])
    out = tempfile.mkdtemp(prefix='judge-')
    items = sorted(todo.items(), key=lambda kv: os.path.basename(kv[1]))
    for start in range(0, len(items), 12):
        with tempfile.TemporaryDirectory() as t:
            for i, (_, picture) in enumerate(items[start:start + 12]):
                subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', picture, '-vf',
                                'scale=470:290:force_original_aspect_ratio=decrease,pad=476:296:(ow-iw)/2:(oh-ih)/2:color=0x202020',
                                '%s/%03d.png' % (t, i)], check=True)
            sheet = '%s/%02d.jpg' % (out, start // 12)
            subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', t + '/%03d.png', '-vf', 'tile=4x3:padding=4:color=0xff00ff',
                            '-frames:v', '1', '-q:v', '2', sheet], check=True)
        print(sheet, [text for text, _ in items[start:start + 12]])
    print(len(items), 'to judge')


def give(pairs):
    judged = verdicts()
    for pair in pairs:
        text, verdict = pair.split('=', 1)
        if verdict.split(':')[0] not in ('right', 'wrong', 'unsure', 'notplate'):
            sys.exit('not a verdict: ' + verdict)
        judged[text] = verdict
    with open(VERDICTS, 'w') as f:
        json.dump(judged, f, indent=1, sort_keys=True)
    print(len(judged), 'verdicts')


if __name__ == '__main__':
    if len(sys.argv) < 3 or sys.argv[1] not in ('sheets', 'set'):
        sys.exit(__doc__)
    sheets(sys.argv[2:]) if sys.argv[1] == 'sheets' else give(sys.argv[2:])
