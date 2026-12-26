# Appendix: data and test sets

*Revision 3 · 2026-12-26*

No picture, video or plate number is in this repository. Everything below is fetched to `TestData/private/` (ignored by git) by the scripts named, or was sorted by eye on the machine where it was fetched.

## Training data

| Used for | Source | Size | Licence and terms |
|---|---|---|---|
| Detector | Open Images, class "Vehicle registration plate" | 7,363 photographs, 10,327 boxes | Annotations © Google LLC, CC BY 4.0; images listed as CC BY 2.0 |
| Verifier, plates | The detector's marks on labelled plates in those photographs | 7,464 cut-outs, 3,000 used | as above |
| Verifier, non-plates from photographs | False marks, lettering that reads as a number, and 8,071 photographs with no vehicle in them | 3,375 cut-outs | as above |
| Verifier, from the road | Everything that reads as a number in 17 driving clips, sorted by eye | 387 plates, 1,060 others | CC BY videos; local use only |
| Character reader | Plates drawn by a script; plates cut from collector sheets | 16,000 drawn, 2,192 real | Sheets: local training only, not redistributed |
| State model | Collector sheets cut into single plates | 2,441 plates, about 48 a state | as above |

## Test sets

| Name | What | Size | Used to measure |
|---|---|---|---|
| Size experiment | Photographs of plates, each replayed as a car coming closer | 22, later 71 | Early approaches. Retired: mostly head-on close-ups, easier than the road |
| Road photographs | Plates on vehicles in unseen Open Images photographs, numbers read by eye | 112 North American, 513 other | Records right, wrong and missed, per recording mode |
| False-find photographs | Unseen Open Images photographs | 2,065 with plates, 3,264 with no vehicle | What is marked or read that is not a plate |
| Fresh clips | Eight more clips, fetched after the settings were chosen. For checking only: nothing may be tuned on them | 8 clips, 48 readable plates | Whether a gain is real |
| Plate walls | Made-up plates drawn side by side, with cuts (`plate-bench wall-video`) | 2 films, 616 readable plates | Crowds, and pictures given to the wrong plate |
| State photographs | Recent plates from Wikimedia Commons | 166 | State recognition |
| Driving clips | Four-minute stretches of 4K driving videos under CC BY | 25 clips | Records checked one by one against their saved pictures |
| Held-out clips | Eight of the 25, chosen before any training on clips | 8 clips, 62 readable plates | Verifier v3; confirming a rule chosen on the tuning clips |
| Tuning clips | The other seventeen. The verifier was trained on cut-outs from them, so they say nothing about the verifier | 17 clips, 72 readable plates | Choosing rules and settings |

**Held-out clips** (YouTube ids): `6p9JYMxRvtA`, `AzVMRFIaLzw`, `PTAstT0L_eg`, `IxUs37AxYYw`, `-fURblm-MjA`, `AlgphWiiibo`, `4pTpXpy7SoM`, `T7zoxYpCB_Y`. Nothing from these may be used for training. The other seventeen are in section 15 of the [measurement report](../reports/2026-12-m0-feasibility.md).

**How the 62 readable plates were counted.** Every mark of the detector was followed through each clip (every third frame). Things 100 pixels wide or more, marked in three or more visited frames and not flatly refused by the verifier, were put on contact sheets at their widest view: 491 of them. A plate counts when its number can be read with confidence in that view. 141 views were plates too blurred to read and are left out. Plates the detector never marks are not in the count, so the miss rate is a floor.

## Known weaknesses of the data

- Nothing on the answer sheets was filmed with the phone. All footage is wide-angle and compressed; the app uses the 2x lens. The app can now keep its own footage ([reproduce.md](reproduce.md)).
- Clips come from a handful of cities (New York, Milwaukee, Denver, Kansas City, Los Angeles, Dallas among them), in daylight.
- The road photographs were labelled by one reader, by eye, once.
- Open Images labels dealers' and show plates as plates. About ten of the "plates" the verifier refuses on photographs are those.
- YouTube now asks for a sign-in before download, which this project does not work around. New footage has to come from the phone.

## The readable plates: the answer sheet behind the north star

The [scoreboard](../SCOREBOARD.md) asks how many of the plates a person could read get recorded. The answer sheet is made the same way for every clip:

1. Every mark the detector makes is followed through the clip on every third frame, and one cut-out is kept of each followed thing at its widest (`plate-bench harvest --tracks`).
2. Things 100 pixels wide or more, seen on three or more of those frames and not flatly refused by the verifier, go onto contact sheets.
3. Each cut-out is read by eye. A plate whose every character can be read is a readable plate; one that cannot is set aside and counts for nothing, neither missed nor found.

| | Clips | Things looked at | Readable plates | Plates set aside as unreadable |
|---|---|---|---|---|
| Held-out | 8 | 491 | 62 | not counted separately |
| Tuning | 17 | 846 | 72 | 78 views |

Limits of the sheet, all of which make the score kinder than the truth: a plate the detector never marked is not on it; a plate never 100 pixels wide is not on it; and the reading is one person's, from one cut-out. Three plates could be read two ways (`8MOB188` or `8MQB188`, `DNGB33` or `DNG833`, `ELYY94` or `ELY194`); the first two are counted as read, the third set aside. One of the 25 clips is a night drive in Japan and has no plate this app reads; two are night drives in the United States with none readable.

A record that matches no readable plate is judged against its own saved picture: right, wrong, not a plate, or cannot be told. 230 such verdicts are kept beside the answer sheets.
