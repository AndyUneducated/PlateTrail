# Models that were trained and are not in the app

*Card revision 1 · 2026-12-16*

Two models were built to fix known weaknesses. Both work on clean pictures and fail on plates as the camera sees them. They stay in the repository's training scripts as a record and a starting point.

## PlateCharacters: a second reader

**Why.** The system's text recognition misreads some characters the same way in every frame, so agreement between frames cannot catch it. A second, independent reader that must agree would.

**What it is.** An object detector with 36 classes (letters and digits) run on a flattened plate; the marks read left to right are the number. 33 MB.

| Version | Trained on | Right alone, of 416 single views | Both readers agree: right / wrong |
|---|---|---|---|
| v0 | 10,000 plates drawn by a script | 88 | not measured |
| v1 | 16,000 drawn plates, more of the confusable characters | 107 | 96 / 0 |
| v2 | v1 plus 2,192 real plates, each in 6 worn copies | 157 | 132 / 0 |

(The system's reader alone: 267 right, 13 wrong.)

**Result.** Whenever both readers agreed the number was right, 132 times of 132. But requiring agreement in the pipeline recorded 26 of 71 plates where the system reader alone records 64. No wrong records, and two plates in three lost.

**Lessons.**
- A second opinion is only worth having from a reader that is nearly as good as the first. At 157 of 416 it vetoes far more right readings than wrong ones.
- Drawn plates do not teach real plates; 2,192 real ones did more than 16,000 drawn ones.
- The real plates were labelled by the system's own reader, so v2 is not truly independent of it.

**What it would take.** Several thousand real plates, cut out by the detector as the app cuts them, with labels checked by a person.

## PlateStates: the state from a plate's look

**Why.** The app names a plate's state only when it can read the state's name. Most plates on the road are too small for that.

**What it is.** An image classifier over plate pictures, 0.3 MB, trained on collector reference sheets cut into single plates.

| Way of telling the state | Answered, of 166 | Right |
|---|---|---|
| Reading the words (in the app) | 107 | 104 (97%) |
| Looks, v0 (2,441 plates) | 166 | 107 (64%) |
| Looks, v0, only when 0.95 sure | 102 | 92 (90%) |
| Looks, v1 (same plates, extra worn copies) | 166 | 96 (58%) |

On flat, clean photographs v0 is right 70 times of 71 when sure. On plates found on vehicles it is right 28 times of 74.

**Lessons.**
- About 48 plates per state, all flat and clean, is a collection and not a sample of the road.
- Making worn copies of the same plates made it worse: it learned those plates harder and saw no new ones.

**What it would take.** A few hundred photographs per state of plates on vehicles. No such source has been found.
