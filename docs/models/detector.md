# PlateDetector

*Card revision 1 · 2026-12-16 · describes model v1, shipped since app v0.2.0*

**Job.** Mark every licence plate in a camera frame with a box. Everything later in the pipeline only looks inside these boxes.

**What it is.** A YOLO object detector trained with Create ML, one class, 32 MB. It runs through Vision on a downscaled view of the whole frame every few frames, and on small tiles around plates already found on every frame.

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

## Limits and what would improve it

- Trained on photographs of plates from many countries, mostly in daylight. Night, rain and motion blur have not been measured separately.
- The cheapest gain is speed, not accuracy: finding plates takes about 41 ms a frame on the phone, and frame rate decides how many plates are recorded (see the reader's card). A smaller input or a lighter network has not been tried since v1.
- Retraining with driving footage would cut the false marks, but the verifier already deals with those at 0.9 MB.

Training: `Training/train-detector.swift`. Data and commands: [data.md](data.md), [reproduce.md](reproduce.md).
