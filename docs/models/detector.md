# PlateDetector

*Card revision 2 · 2026-12-19 · describes model v1, shipped since app v0.2.0*

**Job.** Mark every licence plate in a camera frame with a box. Everything later in the pipeline only looks inside these boxes.

**What it is.** A YOLO object detector trained with Create ML, one class, 32 MB, shown squares of 608 pixels. It is never run on the whole 4K frame at once. On every other frame it does a full search: a glance at the frame shrunk to a third, and a few full-size tiles in turn. On every frame it looks at a small window around each plate it already knows. A frame costs four to five runs of the model.

## Versions

| Version | Trained on | Training | Validation mAP50 | State |
|---|---|---|---|---|
| v0 | 2,039 Open Images photographs | 1,500 iterations, 50 min | 0.62 | Shipped in v0.1.0 only |
| **v1** | 7,363 photographs, 10,327 plate boxes | 5,000 iterations, 2 h 39 min | **0.72** | In the app since v0.2.0 |

## How good it is

- On 600 unseen photographs it marks 668 of 836 labelled plates (80%). Most of the ones it leaves are tiny.
- On the 112-plate road set, 3 plates are never found. Finding plates is not where plates are lost.
- It is not choosy. In the eight test clips it followed 5,815 different things; a few hundred were plates. Guard rails, street signs, shop fronts, windows, bumper lettering and van sides are all marked.

## Lessons

- **Its confidence says nothing about "plate or not".** A white rectangular sticker scores as high as a plate. Raising the confidence threshold loses plates and keeps stickers. That job was given to a second model (the verifier).
- **Its boxes are loose around plates in frames.** A dealer's frame makes the box nearly square; a rule on box shape then threw the plate away. The rule was loosened (aspect 1.05 to 3.0), not the model retrained.
- More data moved mAP50 from 0.62 to 0.72 and changed little downstream: once a plate is 100 pixels wide both versions find it.

- **How its runs are spent matters as much as how good it is.** To save time, the app ran it on every other frame and repeated the last answer in between. Replayed at ten frames a second, the phone's rate in traffic, that recorded 32 of 134 readable plates: a plate was being read inside the box it had a fifth of a second earlier. Still following known plates on the frames in between, one or two runs where a full search is eight, recorded 56, and cutting the full search from eight runs to five paid for it. The model did not change.
- **The bench hid this for a week.** The test bench ran the detector on every frame at fifteen frames a second; the app ran it on every other at ten. Every figure before 2026-12-19 was measured the bench's way.

## Limits and what would improve it

- Trained on photographs of plates from many countries, mostly in daylight. Night, rain and motion blur have not been measured separately.
- The cheapest gain is still speed, not accuracy. Finding plates takes 41 to 48 ms a frame on the phone, about half of each frame, and frame rate decides how many plates are recorded: the same settings record 40% of readable plates at ten frames a second, 53% at fifteen and 66% at thirty. A smaller input or a lighter network has not been tried since v1.
- Retraining with driving footage would cut the false marks, but the verifier already deals with those at 0.9 MB.

Training: `Training/train-detector.swift`. Data and commands: [data.md](data.md), [reproduce.md](reproduce.md).
