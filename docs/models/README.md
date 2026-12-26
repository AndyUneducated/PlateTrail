# How PlateTrail recognises a plate, and how well

*Revision 6 · 2026-12-26 · describes the code after app 0.9.2 (not released)*

This folder is the short account of the recognition system: what each part does, how good it is, what went wrong on the way and where the limits are. It is written to be read in ten minutes. The day-by-day record, with every experiment, is the [measurement report](../reports/2026-12-m0-feasibility.md).

## The parts

```mermaid
flowchart LR
    A[Camera frame] --> B[Detector<br/>marks plates,<br/>follows them between searches]
    B --> D[Verifier<br/>plate, or a sign?]
    D --> C[Plate reader<br/>reads the number]
    C --> G[System text recognition<br/>asked to agree]
    G --> E[Agreement<br/>over several frames]
    E --> F[Trip list]
    B -. best pictures kept .-> P[Read again after<br/>the plate has left]
    P --> F
```

| Part | What it is | Trained here? | Page |
|---|---|---|---|
| Detector | YOLO object detector, 32 MB | Yes, v1 | [detector.md](detector.md) |
| Reader and rules | Apple's text recognition, and the rules around it | No model of ours | [reader.md](reader.md) |
| Plate reader | A network trained only on plates, 5 MB | No: open source (fast-plate-ocr), converted | [plate-reader.md](plate-reader.md) |
| Verifier | Small image classifier, 0.9 MB | Yes, v3 | [verifier.md](verifier.md) |
| Second reader, state-by-look | Trained, measured, not shipped | Yes | [experimental.md](experimental.md) |

## Where it stands

One number leads: of the plates a person can read in driving footage, how many are recorded correctly. It is kept, with its red lines, on the [scoreboard](../SCOREBOARD.md).

| Replayed as the phone runs in traffic (10 frames a second) | Steady | "As many as possible" |
|---|---|---|
| Recorded right, of 134 readable plates in 25 clips | 68 (51%) | 88 (66%) |
| Wrong among judged records there | 2 of 82 (2.4%) | 7 of 125 (5.6%) |
| Recorded right, of 48 in eight clips nothing was tuned on | 15 (31%) | 27 (56%) |
| Wrong there | 0 of 15 | 2 of 33 (6.1%) |
| Red line for wrong records | 2% | 10% |
| 112 plates in photographs: right, wrong (2026-12-19) | 100, 1 | 99, 1 |

The last release (v0.7.3) gives 32 in either mode; before the plate reader (v0.6.2) Steady recorded 17 of the 62 plates then on the answer sheet.

## What matters most

1. **The models are the replaceable part.** Those trained here used Apple's tools on public pictures and the largest takes under three hours to rebuild; the one that helped most was not trained here at all. What is hard to replace is a test that tells the truth, and the list of things already tried.
2. **Most errors and most misses are in the reader**, which is the one part that cannot be retrained. The detector finds nearly every plate and the verifier now refuses nearly every sign.
3. **A score on single pictures has misled twice.** The first verifier scored well on cut-outs and changed nothing in the app; the settings that looked equal on photographs were far apart on road footage. Only records from the whole pipeline, checked against their pictures by eye, are trusted.
4. **Photographs are not the road.** Photographs said a quarter to a third of plates are missed and 4% of records are wrong. The first real clips showed a miss rate more than twice that, and a kind of wrong record (signs, trucks) that photographs do not contain.
5. **What looked like a bug was a trade.** A rule that makes a failing region wait was found to cost twelve readable plates. Removing it found nine more plates and six wrong numbers. See [reader.md](reader.md).
6. **A replay is not a run.** Rules tried on logged readings looked better than they were, twice in one evening. Mixed frame rates between clips had made earlier figures incomparable too.
7. **The second opinion was mostly silence.** Steady waited for the system's recogniser to agree three times. Logged look by look, it offered nothing at all on half the looks where the plate reader was sure; one plate was read rightly 54 times and never endorsed. Agreement between two readers is a strong check only on plates both can read.
8. **The bench was kinder than the phone, and nobody had written down how.** Fifteen frames a second with the detector on every frame, against ten with the detector on every other. The same settings record 53% one way and 24% the other. A test has to state the conditions it stands in for.
9. **Frame rate is recall.** 40% of readable plates at ten frames a second, 53% at fifteen, 66% at thirty. No rule tried this month is worth as much as five frames a second.

## Where the limits are now

| Limit | What would move it |
|---|---|
| Nothing on the answer sheets was filmed with the phone | Ten minutes of 4K from the phone, read by eye; the app can now keep it. The largest unknown |
| A third of the missed plates are large enough to read for under a second | Frame rate on the phone: the detector's runs and the system's recogniser are nearly all of each frame |
| In "As many as possible", 27 of the 46 plates missed are looked at often enough and not read rightly and surely often enough; only 12 are gone too soon | A reader trained on road footage; the one in the app is the largest of its family and was not. Tried on 2026-12-26: see [plate-reader.md](plate-reader.md) |
| The wrong records left are single characters a state's pattern would settle (Missouri `AA0 A0A`) or that nobody can settle from the picture (O against Q) | Knowing the state before settling the number |
| 134 plates is few, and all from other people's dash cameras | More clips read the same way |
| A plate's state is known only when its name can be read | Road photographs per state, which no source found so far provides |

## How these pages are kept

- Each page carries a revision number, a date and the model version it describes. A page is revised when its model or its numbers change; old versions stay in the version table.
- Every change to a model or to a rule gets one line in [CHANGELOG.md](CHANGELOG.md), with the app release that first carried it.
- Numbers and sources: [data.md](data.md). Commands: [reproduce.md](reproduce.md).
