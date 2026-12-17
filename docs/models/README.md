# How PlateTrail recognises a plate, and how well

*Revision 4 · 2026-12-17 · describes app v0.7.0*

This folder is the short account of the recognition system: what each part does, how good it is, what went wrong on the way and where the limits are. It is written to be read in ten minutes. The day-by-day record, with every experiment, is the [measurement report](../reports/2026-12-m0-feasibility.md).

## The parts

```mermaid
flowchart LR
    A[Camera frame] --> B[Detector<br/>marks plates]
    B --> C[Two readers that must agree<br/>system text recognition<br/>and a plate reader]
    C --> D[Verifier<br/>plate, or a sign?]
    D --> E[Agreement<br/>over several frames]
    E --> F[Trip list]
```

| Part | What it is | Trained here? | Page |
|---|---|---|---|
| Detector | YOLO object detector, 32 MB | Yes, v1 | [detector.md](detector.md) |
| Reader and rules | Apple's text recognition, and the rules around it | No model of ours | [reader.md](reader.md) |
| Plate reader | A network trained only on plates, 5 MB | No: open source (fast-plate-ocr), converted | [plate-reader.md](plate-reader.md) |
| Verifier | Small image classifier, 0.9 MB | Yes, v3 | [verifier.md](verifier.md) |
| Second reader, state-by-look | Trained, measured, not shipped | Yes | [experimental.md](experimental.md) |

## Where it stands

Steady mode, the default.

| Test | Recorded right | Recorded wrong | Missed |
|---|---|---|---|
| 112 North American plates in photographs | 84 | 0 | 28 (25%) |
| 62 readable plates in eight unseen driving clips, at about 15 frames a second | 22 | 1 | 39 (63%) |
| All 25 clips at about 15 frames a second: 51 records | 47 | 1 | not counted; 3 records could not be judged |

Before the plate reader (app v0.6.2) the same rows were 82 and 3 wrong records; 17, 0 and 45; and 28 right of 31 records.

The target is that no more than 2% of records are wrong. Photographs now give none in 84 and the clips one in 48; that is at the target and far too few records to call it met.

## What matters most

1. **The models are the replaceable part.** Those trained here used Apple's tools on public pictures and the largest takes under three hours to rebuild; the one that helped most was not trained here at all. What is hard to replace is a test that tells the truth, and the list of things already tried.
2. **Most errors and most misses are in the reader**, which is the one part that cannot be retrained. The detector finds nearly every plate and the verifier now refuses nearly every sign.
3. **A score on single pictures has misled twice.** The first verifier scored well on cut-outs and changed nothing in the app; the settings that looked equal on photographs were far apart on road footage. Only records from the whole pipeline, checked against their pictures by eye, are trusted.
4. **Photographs are not the road.** Photographs said a quarter to a third of plates are missed and 4% of records are wrong. The first real clips showed a miss rate more than twice that, and a kind of wrong record (signs, trucks) that photographs do not contain.
5. **What looked like a bug was a trade.** A rule that makes a failing region wait was found to cost twelve readable plates. Removing it found nine more plates and six wrong numbers. See [reader.md](reader.md).
6. **A replay is not a run.** Rules tried on logged readings looked better than they were, twice in one evening. Mixed frame rates between clips had made earlier figures incomparable too.

## Where the limits are now

| Limit | What would move it |
|---|---|
| Three plates in four are missed on real footage, because too few clean frames are read while a plate is in view | Following plates better at the phone's frame rate; telling a plate that is misread from one that is merely blurred |
| Agreement needs the system's recogniser to read the plate too, and it often cannot | Using the plate reader alone where a rule can check it (a state's letter and digit pattern); measured at twice as many plates again, with one record in twenty wrong |
| Nothing has been filmed with the phone | A few 4K clips from the 2x lens. This is the largest unknown |
| The test for wrong records is small | More held-out clips, each record checked by eye |
| A plate's state is known only when its name can be read | Road photographs per state, which no source found so far provides |

## How these pages are kept

- Each page carries a revision number, a date and the model version it describes. A page is revised when its model or its numbers change; old versions stay in the version table.
- Every change to a model or to a rule gets one line in [CHANGELOG.md](CHANGELOG.md), with the app release that first carried it.
- Numbers and sources: [data.md](data.md). Commands: [reproduce.md](reproduce.md).
