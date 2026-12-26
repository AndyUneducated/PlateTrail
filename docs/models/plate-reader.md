# PlateReader

*Card revision 5 · 2026-12-26 · describes the model shipped since app v0.7.0, leading in every mode since v0.7.2; its rules as in the code after v0.7.3*

**Job.** Read the number on a flattened plate. It leads: its own reading counts when it is sure of every character (0.9). What settles a plate after that, and where the system's text recognition still has to agree, is in [reader.md](reader.md). In v0.7.0 and v0.7.1 Steady instead counted a frame only when both readers gave the same number; until v0.7.3 every plate needed the system's recogniser to agree on three frames (Steady) or one ("As many as possible").

**What it is.** Not trained here. It is `cct-s-v2-global` from [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr) by ankandrew, a small convolution-and-transformer network trained only on plates, converted from ONNX to Core ML without retraining (`Training/third-party/convert-plate-reader.py`). 5 MB. In: the crop stretched to 128 by 64 pixels. Out: ten character slots, each a probability over 36 characters and padding. Licence and provenance: [THIRD-PARTY-NOTICES.md](../../THIRD-PARTY-NOTICES.md).

## Why a second reader, and why this one

The system's recogniser misreads some plates the same way in every frame, so more frames do not help. The reader trained here for the purpose was right on 157 of 416 views against the system's 267, too weak to be worth asking ([experimental.md](experimental.md)). This one was measured on the same crops as the system's before anything was built around it.

## How good it is

4,333 views of the 62 plates read by eye in eight driving clips, each cut as the app cuts it:

| Per view | Right | Wrong | Nothing |
|---|---|---|---|
| System text recognition | 43% | 27% | 29% |
| PlateReader | 82% | 17% | under 1% |
| Both read the same | 42% | 0.4% | 58% |

The conversion keeps the accuracy: 81% right on a third of those views as a Core ML model, 82% as the original.

In the whole pipeline, 25 clips at about 15 frames a second, every record checked against its picture:

| | Records | Right | Wrong | Not judged | Of 62 readable plates |
|---|---|---|---|---|---|
| Three readings by the system's recogniser (app v0.6.2) | 31 | 28 | 0 | 3 | 17 |
| Both readers agree, plates followed more loosely (Steady in app v0.7.0 and v0.7.1) | 51 | 47 | 1 | 3 | 22 |
| **PlateReader leads, the system's agrees on one frame of the five ("As many as possible", app v0.7.1)** | 93 | 82 | 3 | 8 | 36 |
| The same, two frames of the five (not shipped) | 80 | 72 | 3 | 5 | 32 |
| **The same, three frames of the five (Steady from app v0.7.2)** | 76 | 70 | 2 | 4 | 30 |
| PlateReader alone, 0.9 on every character (not shipped) | 113 | 93 | 5 | 15 | 43 |

On 112 photographed North American plates, agreement on every frame records 84 right and none wrong (82 and 2 before); the reader leading records 95 and none wrong (92 and 7 for the old "As many as possible").

## Mistakes and lessons

- **It does not know when it cannot see.** Of 1,618 views of plates too blurred for a person, it offers a number for 1,473. Alone it gets about one record in twenty wrong. It is used only where the system's recogniser, which mostly says nothing when it cannot read, has to say the same.
- **The two readers fail differently, and that is the whole value.** The system reads `W` as `H`; this one reads a Missouri `1` as `I` and a `B` as `8`. Agreement between two different readers does what three readings by one reader were meant to do, and lets many more frames through.
- **One wrong record came with it.** A New Jersey plate, `XHZS43`, is recorded as `XHZ543`: both readers take the `S` for a `5`. With the reader run from its original ONNX file both took it for an `S`; the difference is how the crop is resized. One character in 48 records, and a reminder that agreement is not proof.
- **One endorsement is nearly as good as none for the errors that matter, and much better for the rest.** Letting the reader lead adds two wrong records to Steady's one: `8MOB188` as `8MQB188` and Missouri's `NM2M1G` as `NM2MIG`. The system's recogniser made the same mistake on at least two frames of each, so asking for two endorsements removes neither and costs ten right records. What the single endorsement does remove is the reader's guesses at things nobody can read: 15 records that could not be judged fall to 8, and a street number disappears. Three endorsements remove the Missouri record and keep `8MQB188`, where the saved picture does not settle O or Q for a person either: 70 right records for 47, two wrong for one. The owner chose that for Steady, counting a missed plate as nearly as bad as a wrong one.
- **Asking the cheap reader first did not pay on the Mac.** Reading with PlateReader first and calling the system's recogniser only when it was at least 0.4 sure of every character lost one right record (`OASISPA`, a personalised plate it is unsure of) and made no measurable difference to time per frame. Capping reads at four a frame lost four. Neither is in the app. The phone's slow-down with ten or more plates in view has not been reproduced on the Mac.
- **Measured as a helper first.** The reader was run as a separate program beside the test bench for a night before any conversion or app code was written. Had it been no better, nothing would have needed undoing.

- **Its own agreement with itself turned out to be worth something after all.** Alone on five frames it gets one record in twenty wrong. Asked for eight frames that all say the same, and never believed alone on a number that is all digits or holds an I, O or Q, it is most of what took Steady from 57 of 134 plates to 76 with no new wrong record (2026-12-19).

## Training it further: tried, not adopted (2026-12-26)

The network was trained on from its published weights with what it is shown on the road: 4,846 views of 50 plates in the seventeen tuning clips, the views it reads wrongly included, 671 plates from collectors' sheets spoilt to look like the road, and 26,747 views of other things on which it was held to its old answers. Judged on the eight held-out clips, 4,579 views of the 49 plates the original reads at least nearly:

| | Plates read surely and rightly on three views | Views read surely and rightly | Of the sure views, wrong |
|---|---|---|---|
| **Original, in the app** | 43 | 72.2% | 3.2% |
| First candidate, at its best bar (0.69) | 44 | 71.7% | 2.1% |
| Second candidate, at its best bar (0.89) | 43 | 65.9% | 2.8% |

One plate is chance, and the best bar was found on the same clips. The rule set beforehand was "clearly better here, or no replay", so neither was replayed. What it says:

- **Fifty plates are too few.** Thousands of views of fifty plates are still fifty plates. Some 300 to 500, from the phone's own camera, across states and light, is the next sensible size. `Training/reader/label.py` proposes the answers: on the held-out clips 44 of the 45 proposals that could be checked were right (11 more are not on the answer sheet), covering 36 of 62 plates.
- **This test has little room to show a gain.** It holds only plates the original nearly reads: 43 of a possible 49. The hard ones have to be labelled by hand.
- **How sure a network says it is depends on how it was trained.** The first candidate looked far worse at the app's bar of 0.9 (32 plates) and equal at its own.

## Limits and what would improve it

- Everything above is web footage. Nothing has been filmed with the phone.
- Its wrong records cluster where a state's pattern fixes letter or digit (Missouri `AA0 A0A`), which only knowing the state would settle.
- Each frame is still judged alone: a frame on which it is 0.85 sure counts for nothing. Adding its ten slots of probabilities up over a plate's frames, as the best published systems do, was replayed on logged looks and gained one plate in 84; tried again on 2026-12-26 on every saved view, it recorded nearly twice as many wrong numbers for no more plates. Not built.
- There is no larger model in the same family to move to.
- It also names the plate's country, which the app does not use.
- The weights' licence rests on the author's statements, not on a licence file. If that changes, the model has to come out; the app then falls back to three readings by the system's recogniser, which is still in the code.
