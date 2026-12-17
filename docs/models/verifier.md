# PlateVerifier

*Card revision 1 · 2026-12-16 · describes model v3, shipped since app v0.6.1*

**Job.** A second look at anything the reader has accepted as a plate number: is this a licence plate at all, or a sign, a sticker, lettering on a truck?

**What it is.** An image classifier (Create ML, Apple's fixed "scene print" features, one hidden layer of 256 units), 0.9 MB. It sees the marked region with its surroundings, 1.5 times as wide and 1.8 times as tall, because what is around a plate (frame, bolts, recess) separates it from a sticker better than the lettering does. A reading is kept when it says "plate" with 0.7 or more.

## Versions

| Version | What changed | Examples (plate / other) | Result | State |
|---|---|---|---|---|
| v0 | The marked region alone | 1,500 / 487 | Good on single cut-outs, useless in the pipeline: lost 3 plates, caught nothing | Dropped |
| v1 | Region with surroundings | 2,000 / 681 | Caught the one sticker in the test, lost 2 plates of 53: within noise | Not shipped |
| v2 | Five times the "other" examples: lettering mined from photographs, and photographs with no vehicle | 4,478 / 3,375 | Refused 79% of non-plates that read as a number, 4.5% of plates | Shipped v0.5.0 and v0.6.0 |
| **v3** | Cut-outs from 17 driving clips, sorted by eye; hidden layer | 3,387 / 4,435 | See below | In the app since v0.6.1 |

## How good it is (v3, threshold 0.7)

| Unseen test | Non-plates let through | Plates kept |
|---|---|---|
| Driving clips (8 clips never used in training) | 49 of 2,077 (2.4%); v2: 182 | 1,355 of 1,359; v2: 1,353 |
| Photographs | 17 of 643 (2.6%); v2: 49 | 2,046 of 2,322 (88%); v2: 91% |

In the whole pipeline on those eight clips the three records that were not plates disappeared and all 16 right records stayed. The 112-plate photograph test is unchanged (73 right, 3 wrong).

## Mistakes and lessons

- **v0 was judged on the wrong measure.** It scored well on cut-outs and did nothing for the list of recorded plates. Since then a verifier is only accepted on whole-pipeline records.
- **It was trained on photographs and used on a road.** v2 looked finished (1.5% non-plates left on photographs). Fourteen new clips with freeway signs and trucks then showed that 7 of 25 records were not plates. The examples that matter are the ones the camera will actually see.
- **A conclusion from one test set did not hold on another.** On photographs, four classifier shapes came within a point of each other, and the note said "the feature extractor is the limit". With road examples added, the hidden layer let through half as many non-plates as logistic regression (49 against 101).
- **The useful negatives had to be mined.** Photographs with plates give two false readable marks per hundred. Lettering found anywhere in a frame that reads as a number, and frames known to hold no plate, gave thousands.
- Create ML fails above about 8,000 pictures on this machine ("Failed to create CVPixelBufferPool"). Plates, the easy class, are thinned to fit.

## Limits and what would improve it

- **The test is small.** Eight clips held three bad records between them. "None left" is three out of three.
- It keeps fewer plates on photographs than v2 did (88% against 91%). No record was lost on the photograph test, but some plates on the road will be.
- It still passes lettering on a plate frame with the plate under it (`CCBONO`) and a fleet number painted on a van.
- It cannot run in the iOS simulator, so UI tests run without it. On the phone the live screen shows `+verifier` after the detector's name when it is at work.
- Every clip so far is wide-angle footage from the web. The next real gain is footage from the phone itself, harvested and sorted the same way (`plate-bench harvest`).

Training: `Training/train-verifier.swift`. Data and commands: [data.md](data.md), [reproduce.md](reproduce.md).
