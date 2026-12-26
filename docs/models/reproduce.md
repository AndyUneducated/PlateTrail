# Appendix: rebuilding the models and the measurements

*Revision 2 · 2026-12-26*

macOS with Xcode. Run from the repository root. Each script's header says what it reads and writes; this page gives the order. `plate-bench` is built with `swift build -c release --product plate-bench`.

## Detector

```
python3 Training/prepare-openimages.py          # fetch photographs and labels into TestData/private/oi
xcrun swift Training/train-detector.swift 5000  # about 2 h 40 min; writes Models/PlateDetector.mlmodel
```

## Verifier

1. Cut-outs from photographs: `plate-bench false-finds <photos> --boxes <open-images csv> --model Models/PlateDetector.mlmodel --lettering --dump <folder>`, and the same with `--no-plates` over the photographs fetched by `Training/fetch-other-photos.py`.
2. Cut-outs from driving clips: `plate-bench harvest <video> --model Models/PlateDetector.mlmodel --dump <folder> --out rows.json`, once per training clip.
3. Sort the road cut-outs by eye into `plate` and `other`. One cut-out per clip and reading, on contact sheets, is enough: 998 groups took about an hour.
4. Put both kinds in `<data>/dataset/plate` and `<data>/dataset/other`, at most about 8,000 pictures in all.
5. `xcrun swift Training/train-verifier.swift 60 <data> Models/PlateVerifier.mlmodel 2 256` (two minutes).
6. Score it on cut-outs it has not seen: `plate-bench look <folder>... --verifier Models/PlateVerifier.mlmodel`.

Copy the model to `App/PlateTrail/PlateVerifier.mlmodel` to ship it.

## Plate reader

The network is not ours; it can be trained further on road footage. Everything is in `Training/reader`; it needs Python with `torch`, `onnx`, `onnx2torch`, `coremltools` and `Pillow`.

1. Save what the reader is shown in every clip: `plate-bench run <video> --app most ... --views <folder>` writes `<clip>.rgb` (128 by 64 pixels, three bytes each) and `<clip>.json` (track, time, width). The scripts look in `TestData/private/reader/views`.
2. `python train.py <out.pt>` learns from the seventeen tuning clips and from collectors' sheets. A view gets its number from the answer sheet by the track it belongs to, so the views read wrongly are learnt from too. The eight held-out clips are never touched.
3. `python compare.py held-out <out.pt>` compares it with the original on the held-out clips in minutes, without a replay. Only a candidate that is clearly better there is worth a replay.
4. `model.to_coreml` writes the Core ML model; `Evaluation/replay.sh <run> most --reader <model>` runs the whole pipeline with it.

## Measurements

The app and the bench take their settings from one place (`SessionProfile`) and share what is done with each frame (`PlateFollowing`), so a replay is the app's own behaviour, not a copy of it. All of this is in `Evaluation/`; each script's header says the rest.

| Question | Command |
|---|---|
| How does this version of the code do? | `Evaluation/replay.sh <run> most`, and again with `steady`: 35 clips as the phone runs, then the score |
| How would another setting do? | `plate-bench profile most > try.json`, edit, `Evaluation/replay.sh <run> try.json` |
| Score a run again, record by record | `python3 -I Evaluation/score.py -v <run folder>` |
| Judge records nobody has looked at | `python3 -I Evaluation/judge.py sheets <run folder>`, look, `judge.py set TEXT=verdict` |
| Why was each plate missed? | `python3 -I Evaluation/misses.py -v <run folder>` |
| Keep the answers safe | `Evaluation/backup.sh <folder on another disk>` |
| Right, wrong, missed on photographs | `plate-bench approach <photos> --truth <json> --detector attentive --model <detector> --rectify --verifier <verifier> --verifier-confidence 0.7` |
| Which things in a new clip are plates a person can read? | `plate-bench harvest <video> --tracks --model <detector> --dump <folder> --out <json>`, then read the sheets |

What makes two runs comparable: the same Mac, the same kind of processor (`UNITS=cpu` or not; the Neural Engine rounds differently), the same clips. A run copies the tool and the models into its own folder first, so a build halfway changes nothing. With several clips at once the Neural Engine now and then refuses one (`e5rt` in the log); starting the same command again runs only what is missing. Twice the same code gives the same records on the Neural Engine to within a plate or two.

## Footage from the phone

Settings, About, "Keep camera footage" keeps what the camera saw during a trip, ten frames a second, beside the trip's debug log (`footage-1.mov`, ...). About 8 GB an hour; it stops by itself when less than 5 GB is free, and is deleted with the trip. Films are not in an exported trip; copy them with Xcode or `devicectl`, and give them to `harvest` and `replay.sh` like any other clip.

## Rules for anyone changing a model

- Decide which clips or photographs are held out before looking at any of them, and write the list down ([data.md](data.md)).
- Judge a change by the records the whole pipeline makes, not by a score on cut-outs.
- Check new records against their saved pictures by eye. A reading that looks like a plate number is not evidence that it is one.
- Add a row to the model's version table and a line to [CHANGELOG.md](CHANGELOG.md), whether the model ships or not.
