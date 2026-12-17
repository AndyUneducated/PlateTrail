# Model and rule changelog

Newest first. One line per change to a model or to a rule that decides what is recorded. App releases are on GitHub; the number in brackets is the first release that carries the change.

## 2026-12-16
- Verifier v3: road cut-outs from 17 clips added, hidden layer of 256. Non-plates let through on unseen clips 8.8% to 2.4%. [v0.6.1]
- Rule: readings that are words of the road (`EXIT 12`, `CAUTION`, `22ND`, `U-HAUL`) are refused. [v0.6.0]
- Rule: starting to read at 90 pixels instead of 100 was tried and dropped: one more right record, one more wrong.
- Rule: box shape loosened to 1.05 to 3.0, and the wider second reading given its own limits. 67 to 73 right of 112, wrong unchanged. [v0.6.0]

## 2026-12-15
- Rule: Steady mode reads a plate only once it is 100 pixels wide. Removes misreadings of small plates; costs plates. [v0.6.0]
- Verifier v2: five times the non-plate examples. First verifier in the app, at 0.7. [v0.5.0]
- Verifier v0 and v1: trained, not shipped.
- Rule: four digits that make a year (`2024`) are a sticker, not a plate, and are refused. [v0.5.0]
- State model v0 and v1, character reader v0 to v2: trained, not shipped. [experimental.md](experimental.md)

## 2026-12-14
- Reader: the plate is flattened before reading; three readings of one frame must agree in Steady mode. [v0.3.0]
- Detector v1: all 7,363 photographs. [v0.2.0]
- Detector v0: 2,039 photographs. First trained model, replacing the system's rectangle detector. [v0.1.0]
