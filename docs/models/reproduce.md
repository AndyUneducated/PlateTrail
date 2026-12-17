# Appendix: rebuilding the models and the measurements

*Revision 1 · 2026-12-16*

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

## Measurements

| Question | Command |
|---|---|
| What does the app record from a clip? | `plate-bench run <video> --pipeline --stride 2 --detector attentive --model <detector> --rectify --verifier <verifier> --pictures <folder> --out <json>` |
| Right, wrong, missed on the road photographs | `plate-bench approach <photos> --truth <json> --detector attentive --model <detector> --rectify --verifier <verifier> --verifier-confidence 0.7` |
| Which things in a clip are plates a person can read? | `plate-bench harvest <video> --tracks --model <detector> --dump <folder> --out <json>`, then read the sheets |
| Where is a plate lost? | `plate-bench why-video <video> --model <detector> --verifier <verifier> --out <json>` |

Choose `--stride` from the clip's own frame rate so that about 15 frames a second are read (2 for a 24 to 30 fps clip, 4 for 60): the phone manages about 19, and clips read at different rates are not comparable. `plate-bench config` prints the app's settings as JSON; edit a copy and pass it with `--config` to try a rule.

## Rules for anyone changing a model

- Decide which clips or photographs are held out before looking at any of them, and write the list down ([data.md](data.md)).
- Judge a change by the records the whole pipeline makes, not by a score on cut-outs.
- Check new records against their saved pictures by eye. A reading that looks like a plate number is not evidence that it is one.
- Add a row to the model's version table and a line to [CHANGELOG.md](CHANGELOG.md), whether the model ships or not.
