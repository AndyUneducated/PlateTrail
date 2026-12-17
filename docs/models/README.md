# How PlateTrail recognises a plate, and how well

*Revision 3 · 2026-12-17 · describes app v0.6.2*

This folder is the short account of the recognition system: what each part does, how good it is, what went wrong on the way and where the limits are. It is written to be read in ten minutes. The day-by-day record, with every experiment, is the [measurement report](../reports/2026-12-m0-feasibility.md).

## The parts

```mermaid
flowchart LR
    A[Camera frame] --> B[Detector<br/>marks plates]
    B --> C[Reader<br/>system text recognition<br/>plus this app's rules]
    C --> D[Verifier<br/>plate, or a sign?]
    D --> E[Agreement<br/>over several frames]
    E --> F[Trip list]
```

| Part | What it is | Trained here? | Page |
|---|---|---|---|
| Detector | YOLO object detector, 32 MB | Yes, v1 | [detector.md](detector.md) |
| Reader and rules | Apple's text recognition, and the rules around it | No model of ours | [reader.md](reader.md) |
| Verifier | Small image classifier, 0.9 MB | Yes, v3 | [verifier.md](verifier.md) |
| Second reader, state-by-look | Trained, measured, not shipped | Yes | [experimental.md](experimental.md) |

## Where it stands

Steady mode, the default.

| Test | Recorded right | Recorded wrong | Missed |
|---|---|---|---|
| 112 North American plates in photographs | 82 | 3 | 28 (25%) |
| 62 readable plates in eight unseen driving clips, at about 15 frames a second | 17 | 0 | 45 (73%) |
| The same clips, every frame (24 to 60 a second) | 24 | 2 | 36 (58%) |
| All 25 clips at about 15 frames a second: 31 records | 28 | 0 | not counted; 3 records could not be judged |

The target is that no more than 2% of records are wrong. It is not shown to be met: photographs give about 4%, and the clips are too few to say.

## What matters most

1. **The models are the replaceable part.** All four were trained with Apple's tools on public pictures; the largest takes under three hours to rebuild. What is hard to replace is a test that tells the truth, and the list of things already tried.
2. **Most errors and most misses are in the reader**, which is the one part that cannot be retrained. The detector finds nearly every plate and the verifier now refuses nearly every sign.
3. **A score on single pictures has misled twice.** The first verifier scored well on cut-outs and changed nothing in the app; the settings that looked equal on photographs were far apart on road footage. Only records from the whole pipeline, checked against their pictures by eye, are trusted.
4. **Photographs are not the road.** Photographs said a quarter to a third of plates are missed and 4% of records are wrong. The first real clips showed a miss rate more than twice that, and a kind of wrong record (signs, trucks) that photographs do not contain.
5. **What looked like a bug was a trade.** A rule that makes a failing region wait was found to cost twelve readable plates. Removing it found nine more plates and six wrong numbers. See [reader.md](reader.md).
6. **A replay is not a run.** Rules tried on logged readings looked better than they were, twice in one evening. Mixed frame rates between clips had made earlier figures incomparable too.

## Where the limits are now

| Limit | What would move it |
|---|---|
| Three plates in four are missed on real footage, because too few clean frames are read while a plate is in view | Following plates better at the phone's frame rate; telling a plate that is misread from one that is merely blurred |
| The system's recogniser makes the same mistake in every frame (W as H, O as 0) | A second reader that makes different mistakes. One was tried on the bench: requiring the two to agree recorded 48 plates for the app's 28, with no wrong record ([reader.md](reader.md)). It is a third-party model and is not in the app |
| Nothing has been filmed with the phone | A few 4K clips from the 2x lens. This is the largest unknown |
| The test for wrong records is small | More held-out clips, each record checked by eye |
| A plate's state is known only when its name can be read | Road photographs per state, which no source found so far provides |

## How these pages are kept

- Each page carries a revision number, a date and the model version it describes. A page is revised when its model or its numbers change; old versions stay in the version table.
- Every change to a model or to a rule gets one line in [CHANGELOG.md](CHANGELOG.md), with the app release that first carried it.
- Numbers and sources: [data.md](data.md). Commands: [reproduce.md](reproduce.md).
