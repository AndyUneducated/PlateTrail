# Scoreboard

*One page, updated at every release. Everything else in the project is judged by whether it moves these numbers.*

## The north star

> **Of the plates a person could read in real driving footage, how many does the app record correctly?**

A plate counts as readable when its clearest view is 100 pixels wide or more and a person can read every character from that view. The answer sheet is read by eye and kept off the repository, with the footage.

## The red lines

A change that crosses a red line is not adopted, whatever it does for the north star.

| Mode | What the user is promised | Red line: wrong among records |
|---|---|---|
| **Steady** (accuracy first, the default) | What is in the list can be trusted | no more than **2%** |
| **As many as possible** (fewest missed) | As few plates as possible get away; a few records will be wrong | no more than **10%** |

A wrong record is a number in the trip list that is not the number on the plate, or is not a plate at all.

## Where it stands

*Measured 2026-12-26 on the code released as v0.10.0; not yet tried on a drive with the phone.*

Every figure is a run of the app's whole pipeline with the app's own settings, as the phone runs in traffic: ten frames a second, the detector's full search on every other frame, only the part of the picture the app searches. Every record was checked against its picture.

| | Steady: recorded right | Steady: wrong among records | Most: recorded right | Most: wrong among records |
|---|---|---|---|---|
| **Tuning clips** (25 clips, 134 readable plates) | **51%** (68) | 2.4% (2 of 82), just over the line | **66%** (88) | 5.6% (7 of 125) |
| **Fresh clips** (8 clips, 48 readable plates, nothing tuned on them) | **31%** (15) | 0 of 15 | **56%** (27) | 6.1% (2 of 33) |
| Plate walls (616 made-up plates) | 31% (189) | 0 | 49% (299) | 0 |

The fresh row is the honest one: the settings were chosen on the others. A step of one plate is 0.75 points on the tuning clips and 2 points on the fresh ones; differences of one or two plates mean nothing.

Repeat it with `Evaluation/replay.sh <name> most` ([how](models/reproduce.md)).

## How it got here

Two ways of replaying the clips were used until 2026-12-20, and they differ by a factor of two:

- **Bench**: fifteen frames a second, the detector run on every frame.
- **As the phone runs in traffic**: as above. Ten is what the phone managed with ten to twenty plates in view; on an empty road it manages about nineteen, so this is the hard end.

| Release | Replay | Steady: recorded right | Steady: wrong among records | Most: recorded right | Most: wrong among records |
|---|---|---|---|---|---|
| v0.7.3 (2026-12-17) | Bench | 43% (57) | 2.8% (2 of 72) | 51% (68) | 3.5% (3 of 86) |
| v0.7.3 | As the phone runs in traffic | 24% (32) | 2 of 36 | 24% (32) | 2 of 37 |
| 2026-12-19 | Bench | 57% (76) | 2.2% (2 of 93) | 68% (91) | 5.3% (8 of 151) |
| 2026-12-19 | As the phone runs in traffic | 46% (62) | 2 of 68 | 62% (83) | 5 of 113 |
| 0.9.0 (2026-12-20) | As the phone runs in traffic, Mac CPU and GPU | 50% (67) | 1 of 81 | 63% (84) | 5 of 118 |
| **v0.10.0** (measured 2026-12-26) | As the phone runs in traffic, Neural Engine, the app's exact settings | **51%** (68) | 2 of 82 | **66%** (88) | 7 of 125 |

Rows measured on different processors, or before 2026-12-25 with the bench's own copy of the settings, are close to comparable, not exactly.

Steady is at its red line, not under it. Its wrong records are `8MQB188` and `DNG833`, on plates where a person looking at the saved picture cannot settle O against Q or B against 8 either; at more frames a second two more of the same kind appear. Both readers agree on every one of them.

Yesterday's version of this page said 48%. That was the 62 held-out plates alone; the other 72 are harder.

The first run of the new code on the phone, in traffic, came to about six frames a second, not ten: the "as the phone runs" rows are kinder than the phone was that day. Two changes made since then to win the time back are not in these rows; replayed, they record as many plates (65 and 83).

The rows of 2026-12-19 are the best of some thirty settings tried on these same 25 clips in one night, so they flatter themselves: the held-out clips were looked at along with the rest and no longer confirm anything. On footage nobody has tuned on, expect less.

### The first fresh check, 2026-12-20

Eight more clips (Atlanta, Denver, Omaha; Creative Commons, 4K), fetched and read by eye after the settings above were chosen: 48 plates a person can read. Nothing has been tuned on them. Replayed as the phone runs in traffic, the code of 2026-12-20 (0.9.0, not yet run on a phone):

| | Steady: recorded right | Steady: wrong | Most: recorded right | Most: wrong |
|---|---|---|---|---|
| Without pictures read after a plate leaves | 23% (11) | 1 of 13 | 46% (22) | 2 of 26 |
| With them, as 0.9.0 reads them | 29% (14) | 1 of 16 | 48% (23) | 3 of 28 |

Far below the 25 clips the settings were tuned on, and both modes over their red lines, if by a record or two. The wrong records are a ONE WAY sign read as `ONEDAY` (the list of sign words matches whole words only), a mailbox number and a misread plate. The present figures for these clips are at the top.

The same eight clips replayed again that evening on the Mac's CPU alone (its Neural Engine had failed again), before and after 0.9.1's picture checks: the same records either way, Steady 31% (15) and 1 wrong of 17, "As many as possible" 60% (29) and 5 wrong of 36 (13.9%). The difference from the table above is the CPU's arithmetic, not a change in the rules: the models' outputs move a little with where they run, and a few plates on the edge go one way or the other. "As many as possible" is over its red line either way; two of its wrong records are new on the CPU, a small plate missing a character (`TBF887`) and an ALL WAY sign under a stop sign (`ALLWAY`).

### A wall of plates, 2026-12-20

From the phone: pointed at a video of a wall of plates, 0.9.0 gave many numbers the picture of a neighbouring plate. A wall drawn by the bench (672 made-up plates side by side, eight 4-second shots with cuts, two walls; 616 plates readable in all), replayed as the phone runs on the Mac's CPU. "Picture of another plate": the picture the record would show, read by the system's recogniser, is not that number.

| | Steady: found | Steady: pictures not read | Steady: picture of another plate | Most: found | Most: pictures not read | Most: picture of another plate |
|---|---|---|---|---|---|---|
| 0.9.0 | 23% (143) | 366 | 27% (39 of 145) | 47% (288) | 38 | 17% (55 of 322) |
| 0.9.1 | 34% (208) | 137 | 0 of 233 | 51% (314) | 25 | 0.3% (1 of 379) |

The only records of no wall plate, either way, are plates beginning with a 0 that both readers take for an O.

## What the numbers cannot yet say

| Gap | Why it matters | What closes it |
|---|---|---|
| None of the footage on the answer sheet is from the phone | Dash cameras are wider and softer than the phone's 1x and 2x lenses, and every "as the phone runs" figure is a replay on a Mac | Ten minutes filmed with the phone, read by eye. The app can now keep what its camera sees during a trip (Settings, About, "Keep camera footage"). **The largest gap** |
| The phone's frame rate is assumed, not measured, for the new settings | Frame rate is recall: one set of rules recorded 40% at ten frames a second, 53% at fifteen and 66% at thirty | The app's own timings (`steps.txt`) from one trip with the new build |
| 134 plates is still few | One plate is 0.75 points; a wrong-record rate of 2% is two or three records | More clips, read the same way |
| The answer sheet holds only plates the detector marked at 100 pixels or wider | A plate never marked, or never that large, is not counted as missed | Reading whole frames by eye, which nobody has done |

## How a change earns its place

1. Before starting: what it should gain, how that will be measured, and what result means dropping it.
2. Tried on the clips used for tuning; confirmed on the clips held out and on the photographs.
3. Run on the phone.
4. Only then released, and this page updated.

Supporting figures (frame rate, time from first sight to record, what each step costs) are in the [model pages](models/README.md) and the [measurement report](reports/2026-12-m0-feasibility.md).
