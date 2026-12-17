# PlateReader

*Card revision 1 · 2026-12-17 · describes the model shipped since app v0.7.0*

**Job.** Read the number on a flattened plate, as a second reader beside the system's text recognition. In Steady mode a frame counts only when the two give the same number.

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
| **Both readers agree, plates followed more loosely (app v0.7.0)** | 51 | 47 | 1 | 3 | 22 |
| PlateReader alone, 0.9 on every character (not shipped) | 113 | 93 | 5 | 15 | 43 |

On 112 photographed North American plates the shipped combination records 84 right and none wrong (82 and 2 before).

## Mistakes and lessons

- **It does not know when it cannot see.** Of 1,618 views of plates too blurred for a person, it offers a number for 1,473. Alone it gets about one record in twenty wrong. It is used only where the system's recogniser, which mostly says nothing when it cannot read, has to say the same.
- **The two readers fail differently, and that is the whole value.** The system reads `W` as `H`; this one reads a Missouri `1` as `I` and a `B` as `8`. Agreement between two different readers does what three readings by one reader were meant to do, and lets many more frames through.
- **One wrong record came with it.** A New Jersey plate, `XHZS43`, is recorded as `XHZ543`: both readers take the `S` for a `5`. With the reader run from its original ONNX file both took it for an `S`; the difference is how the crop is resized. One character in 48 records, and a reminder that agreement is not proof.
- **Measured as a helper first.** The reader was run as a separate program beside the test bench for a night before any conversion or app code was written. Had it been no better, nothing would have needed undoing.

## Limits and what would improve it

- Everything above is web footage. Nothing has been filmed with the phone.
- Agreement still misses 40 of the 62 readable plates: the system's recogniser has to read the plate too, and often cannot.
- Alone, the reader would record twice as many plates again. Its wrong records cluster where a state's pattern fixes letter or digit (Missouri `AA0 A0A`), which a rule could settle. Not done; "As many as possible" mode does not use it yet.
- It also names the plate's country, which the app does not use.
- The weights' licence rests on the author's statements, not on a licence file. If that changes, the model has to come out; the app then falls back to three readings by the system's recogniser, which is still in the code.
