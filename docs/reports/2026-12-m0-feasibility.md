# M0 Measurement Report: Is Approach B (System Rectangle Detection → Text Reading) Feasible?

Date: 2026-12-14 · Conclusion: **Neither of the two training-free routes, approach B and text-first, reached the decision line; the first version of approach C (a trained detection model) has crossed the decision line.**

This report contains only summary numbers and no real plate text. The raw data is on the local machine in `TestData/private/` (not in the repository); for the sources see `TestData/manifest.json`.

## 1. Conclusion

| Question | Answer |
|---|---|
| Is the read rate of approach B high enough? | No. The single-frame read rate is 32%–45%, and the decision line is 60%. |
| Where is the bottleneck? | In the "find the plate" step, not in "reading the text". The system rectangle detector can frame only about 40% of plates; relaxing the parameters gives 55%–68%, but misreads rise with it. |
| Does text reading itself work? | Yes. When the true position of the plate is handed straight to the text reading step, 68%–77% are read when the plate is ≥ 90 pixels wide. |
| Will it record wrongly? | On about 35 minutes, nearly 2000 frames, of real driving footage with no readable plates, it produced no "repeated reading" at all, which means it would produce no wrong records. Single-frame misreads exist (about 5% of photos) and need multi-frame voting to remove them. |
| Can online driving videos be used for evaluation? | No. See section 2. |

## 2. Why online driving videos cannot be used

8 videos were downloaded and checked (4 daytime highway including 3 in 4K, 2 daytime city, 1 night, 1 rain, about 50 minutes in total). They were scanned second by second with "full-frame text reading", and the picture was then checked by eye:

- At a normal following distance (about 15 metres), a plate in a 1080p picture is only about 35 pixels wide with characters about 7 pixels high, and **cannot be read by eye even with the picture paused**.
- Dashcams generally have ultra-wide lenses, and 4K does not help either.
- In all the material, no more than 1 plate can be read by a person, so the denominator of the read rate is almost zero.

So these videos are used for only two things: measuring per-frame time, and verifying that "nothing is recorded at random when there is no plate".

## 3. The method used instead: the plate size experiment

22 photos of real vehicles with plates were taken from Wikimedia Commons (California, New York, Texas, New Jersey; several styles including yellow on black, yellow on blue, white background and yellow background; including plate frames, tilt and shadows). Each photo was scaled so that the plate had a given pixel width, pasted into the centre of a 3840×2160 picture, and run through the full "detection → text reading". The plate text in the photos was checked by hand, photo by photo.

Two references were measured at the same time:
- **Perfect detection**: the true position of the plate is handed straight to the text reading step. This is the upper limit for any detector (including approach C) under the current text reading rules.
- **Text-first**: the system's fast text detection is used on a tiled picture to find text boxes. This is the detection upper limit for the route "find the text first, then verify whether what surrounds it is a plate".

### Results (single frame, 22 photos)

| Plate width | B found | B read correctly | B relaxed found | B relaxed read correctly | B relaxed read wrongly | Perfect detection read correctly | Text-first found |
|---|---|---|---|---|---|---|---|
| 50 px | 5% | 5% | 55% | 14% | 14% | 36% | 5% |
| 70 px | 36% | 18% | 64% | 36% | 9% | 55% | 18% |
| 90 px | 36% | 27% | 55% | 23% | 9% | 68% | 50% |
| 120 px | 36% | 32% | 68% | 45% | 0% | 77% | 73% |
| 160 px | 41% | 32% | 59% | 36% | 9% | 73% | 77% |
| 220 px | 36% | 32% | 64% | 45% | 9% | 68% | 86% |
| 300 px | 43% | 33% | 48% | 33% | 0% | 76% | 86% |

"B" is tiled (640×360) detection with the initial parameters; full-frame detection is worse (it finds not a single plate below 120 pixels wide, because the system first downscales the whole frame). "B relaxed" is an aspect ratio of 1.3–3.0, no lower limit on confidence, and a right-angle tolerance of 45°.

### How to read this

1. The detection rate of B tops out at around 40% and is basically unrelated to plate size. This is a limitation of the detector itself: with plate frames, rounded corners, or low contrast against the bumper, it cannot frame a rectangle.
2. Relaxing the parameters finds a few more, but single-frame wrong readings rise to about 9%, so the loss outweighs the gain.
3. Text reading is not the bottleneck. A plate ≥ 90 pixels wide can be read, and reading is stable above 120 pixels.
4. The detection upper limit of text-first (86%) is clearly higher than that of rectangle detection (43%–68%).

## 4. The lens conclusion that follows

The plate width needs to be ≥ 90 pixels (120 to be safe). A plate is really about 30.5 centimetres wide. Estimated for 4K video on the iPhone 17 Pro Max (the focal lengths are equivalent values and the fields of view are approximate):

| Lens | 10 m | 15 m | 20 m | 30 m | Farthest readable distance (≥ 90 px) |
|---|---|---|---|---|---|
| Main camera 1× (24 mm) | 79 px | 52 px | 39 px | 26 px | About 9 m |
| Main camera 2× (48 mm) | 159 px | 106 px | 79 px | 53 px | About 18 m |
| Telephoto 4× (100 mm) | 325 px | 217 px | 163 px | 108 px | About 36 m |

**With the 1× main camera, only the vehicle in front while stopped at a light can be read.** To read the vehicle in front while moving, at least 2× is needed. 2× covers both your own lane and the adjacent lanes; 4× reads farther but has a narrow field of view. This is where the original design ("rear main camera") needs to change.

## 5. Other data

- Per-frame time (Mac, M5 Max, full-frame rectangle detection plus text reading): about 24 milliseconds for both 1080p and 4K. Tiled detection multiplies this by the number of tiles, so on the phone the search area needs to be limited. Real-device data awaits M2.
- False records: the three clips florida, kokomo and nv95-a, 1991 frames in total, produced 4 isolated single-frame readings and 0 candidates that "repeat 3 times within 1 second".

## 6. Problems found during testing and already fixed

1. The "25" in the road sign "EXIT 25" was framed on its own as a plate shape by the rectangle detector. A rule has been added: the number must fill the width and be centred, with margins above and below, and have at least 4 characters.
2. A state emblem or star in the middle of a plate number is read by text recognition as an arbitrary symbol (`~ ^ × + •`), which the original validator would reject. Changed to: any single symbol counts as a separator, at most two.
3. Single-frame text recognition reads 8 as B, 1 as I, and M as H. Errors of this kind can only be removed by multi-frame voting, which confirms the design decision of "no automatic correction; rely on voting".

## 7. Limitations of this measurement

- The sample is only 22 photos, so the percentages have a wide margin of error (one photo is about 4.5 percentage points).
- These are scaled static photos, with no motion blur, compression artefacts or night-time noise. Real driving can only be worse.
- These are single-frame results. In real use a plate appears for dozens of frames, and multiple frames raise the probability of "reading it correctly at least several times"; but most of B's missed detections are systematic misses caused by the plate style, where the same plate is not found in any frame, so multiple frames help only a little. This cannot be confirmed without video.
- There is no valid data for night or rain. The night and rain material that was found likewise contains no readable plates.

## 8. Supplementary experiment: text-first (find the text first, then verify the backing panel)

You chose to try this route first. Method: on tiles, use the system text detection to find lines of text, then grow a rectangle outward from the text box, continuing as long as the pixels keep the colour of the backing panel, and use this to judge whether the text sits on a backing panel that has a boundary and is shaped like a plate (`TextFirstRegionDetector`, `PanelVerifier`).

Single-frame results on the same set of 22 photos:

| Plate width | Found | Read correctly | Read wrongly |
|---|---|---|---|
| 90 px | 32% | 18% | 9% |
| 120 px | 41% | 32% | 9% |
| 160 px | 45% | 36% | 5% |
| 220 px | 55% | 45% | 9% |
| 300 px | 52% | 43% | 10% |

On real city footage (kokomo, 27 minutes, one frame every 0.5 seconds): 96 readings, the great majority of them words on shop signs and road signs, with the same word appearing again and again (EXPRESS, STOP, ALLWAY, SPEED, SCHOOL, 4 to 7 times each). Run at the real frame rate, all of these would be confirmed by multi-frame voting and recorded as plates.

**Conclusion: text-first is not feasible either.** Its read rate is about the same as relaxed approach B and still below 60%; and it would systematically record short road signs as plates, which directly violates "must not record wrongly". There are two reasons:

1. When a black-background plate is mounted on a dark vehicle body, the colour of the backing panel cannot be told apart from the body, and the boundary cannot be found.
2. For plates with a plate frame, the proportions of the visible backing panel range all the way from 1.5:1 to 3.5:1. To accept them the shape requirement has to be relaxed, and once it is relaxed short road signs fit as well.

Hand-written rules cannot tell a "plate" from "a small sign with a few characters printed on it", and this is exactly where a trained model is needed.

A calibration obtained along the way: the text boxes given by text recognition are on the loose side, and on real plates the main number takes up 50%–100% of the height of the cropped image, so the rule "character height no more than 72%" does not hold for real plates, and the text reading step of approach C cannot use it.

## 9. First-version model for approach C (2026-12-14)

After you agreed, training used the "Vehicle registration plate" annotations from Open Images. First a short version was trained on 2039 of the images (Create ML, YOLO, 1500 iterations, 50 minutes; validation set mAP50 0.62) to get the whole chain running. The final version is trained on all 7363 images and 10327 plate boxes.

### Results of the first version on the same set of 22 photos (single frame)

| Plate width | Found | Read correctly | Read wrongly |
|---|---|---|---|
| 90 px | 82% | 23% | 0% |
| 120 px | 91% | 50% | 5% |
| 160 px | 100% | 68% | 0% |
| 220 px | 100% | 82% | 0% |
| 300 px | 100% | 48% | 0% |

Counted per plate (a vehicle goes through every size as it approaches): 18 of the 22 (82%) were read correctly at one size at least, and 16 were read correctly at two or more sizes; only 1 had a single wrong reading; 4 could never be read.

**This is the first approach to cross the 60% decision line**, and wrong readings are close to zero.

### Why the read-correctly rate does not rise with size

To push wrong readings down, the text reading step is now very conservative and would rather give no result for a frame:

- Each region is read twice (at two sizes, the second with the area enlarged by one ring), and the two results must be exactly the same. Text recognition will very confidently read 8 as B and 0 as O, but it rarely makes the same mistake at two sizes. This pushes single-frame wrong readings down from 5%–19% to 0%–5%, at the cost of the read-correctly rate falling by about 10–20 percentage points.
- If the detection box cuts off a character, the read that is enlarged by one ring reads one more character, the two reads disagree, and the result is discarded.
- Regions touching the edge of the picture are not read, to avoid a plate that is only half visible being read as a short number.
- The aspect ratio of a region must be within 1.3–3.0, so 4:1 road signs cannot get in.

In real driving a plate appears for dozens of consecutive frames, and it is recorded as soon as 5 of them give the same reading, so a single-frame read-correctly rate of 50% is already enough; a wrong record, on the other hand, cannot be undone.

### The whole pipeline with multi-frame voting: a vehicle from far to near

Each photo was made into a continuous sequence: the plate grows gradually from 60 pixels wide to 320 pixels, 75 frames in all, with random jitter in the picture and slight blur on about one third of the frames. The full pipeline (detection, tracking, text reading, 5-frame agreement voting) runs on it, and the final result for each plate is examined.

| Search method | Recorded correctly | Recorded wrongly | Missed | Plate width at first record (median) |
|---|---|---|---|---|
| Scan the whole picture every frame | 14 / 22 (64%) | 0 | 8 | 129 px |
| Discover first, then watch (used by the app) | 15 / 22 (68%) | 0 | 7 | 120 px |

Before this round of testing, the "watch" mode had produced 2 wrong records: in one, the edge of a plate frame was read as an extra "1" in front of the number; in the other, M was read steadily as H on a photo that was itself very blurred. For this a third read was added: narrow the region by 6% on the left and on the right and read again, and all three reads must agree. After that both modes had zero wrong records.

**What must be stated honestly**: zero wrong records in 22 plates only shows that the wrong-record rate is "not high"; it does not show that it is below 2%. At this sample size, the upper limit of the true wrong-record rate could still be in the teens of percent. The 2% hard target has to be verified with several hundred plates from the real-device road test.

A plate has to be about 120 pixels wide before it is recorded, larger than the 90 pixels at which a single frame is readable, because 5 frames must agree. By the conversion in section 4 of M0, with the 2× lens this is within about 13 metres.

### The 4 that could never be read

All of them are plates that text recognition itself reads wrongly and steadily at every size (M read as H, 8 read as B, K read as R). In the earlier approaches they would have been recorded as wrong plates; now they become missed plates.

### False record check

- About 1800 frames of real driving footage with no readable plates: 0 records.
- Synthetic demo video (two plates, two road signs, lettering on a truck body): exactly the two plates were recorded. The first-version model had framed the "EXIT 25" road sign in it as a plate, and it was stopped by the aspect ratio rule above.

### Speed

Scanning the entire 4K picture every frame takes 198 milliseconds (Mac). After changing to "discover first, then watch" it is 24 milliseconds: plates already discovered are tracked in place every frame, every few frames there is one look at the whole picture downscaled, and two small tiles are scanned in detail every frame. The speed on a real device is still to be measured.

### What is still not known

- The sample is still those 22 static photos. There is no data for motion blur, night or rain.
- "Record only when 5 frames agree" has been tested only on the continuous sequences made from photos (see above), and not on real driving video with readable plates.
- Which kinds of real objects the model mistakes for plates has to be found out in the real-device road test.

## 10. The final model and the three recording modes (evening of 2026-12-14)

The final model was trained on all 7363 images and 10327 plate boxes, for 5000 iterations, taking 2 hours 39 minutes.

| | First version | Final version |
|---|---|---|
| Validation set mAP50 | 0.62 | 0.72 |
| Validation set mAP (stricter overlap standard) | 0.32 | 0.37 |

The test set was enlarged to 71 plates: the original 22, plus a second batch of 49 (mostly front-on close-ups of plates from various states over the years, easier to read than plates on the road). The method is still to play each photo as a continuous "far to near" sequence and run the full pipeline.

### Steady mode (three reads per frame must agree; recorded only when 5 frames agree)

| Model | Recorded correctly | Recorded wrongly | Missed |
|---|---|---|---|
| First version | 57 (80%) | 2 | 12 |
| Final version | 59 (83%) | 3 | 9 |

### As many as possible mode (one read per frame; recorded when 3 frames agree)

| Model | Recorded correctly | Recorded wrongly | Missed |
|---|---|---|---|
| First version | 59 | 6 | 6 |
| Final version | 61 (86%) | 6 | 4 |

### How to read this

- The final version recorded 2 more correctly and missed 3 fewer. In Steady mode there was 1 more recorded wrongly, which is within sample variation; all three wrong records came from text recognition, not from detection.
- **The wrong-record rate of Steady mode is about 5% (3 of 62 records), and of As many as possible mode about 9% (6 of 67).** Neither reached the 2% target.
- The kinds of wrong record: easily confused characters (D read as 0, M read as H), a small character left out, and the plate border read as an extra digit. The three reads in Steady mode stop most of the last kind; As many as possible mode cannot stop them.
- These errors are wrong in the same way on every frame, so multi-frame voting cannot correct them. "Do not record when text recognition itself is unsure" (looking at the alternative results it gives) was tried and had no effect: it is very confident in the wrong result, and the correct answer is not among the alternatives. A real cure needs a dedicated plate text recognition model, which is on hold for now.

### False record check (final version, full pipeline)

| Footage | Frames | Records |
|---|---|---|
| Florida city traffic | 1540 | 0 |
| Nevada highway 4K | 300 | 0 |
| Indiana city (27 minutes) | 16224 | 0 |
| Synthetic demo (two plates, two road signs, truck lettering) | 420 | Exactly the two plates |

This real footage has no plates readable by eye, so what "0 records" shows is that road signs, shop signs and vehicle body lettering are not recorded as plates.

### Real-device data (iPhone 17 Pro Max, first-version model)

19 frames per second; finding plates takes 41 milliseconds per frame, and reading one plate (three reads in parallel) takes 50 milliseconds.

## 11. Flattening, speed-ups and Chinese plates (night of 2026-12-14)

### Flatten the plate before reading it

The model gives an upright, axis-aligned box. Inside the box, the system rectangle detector is used to find the four corners of the plate, and the plate is read after perspective correction. 71 plates, Steady mode:

| Condition | Before correction: recorded correctly / recorded wrongly | After correction: recorded correctly / recorded wrongly |
|---|---|---|
| Facing straight on | 59 / 3 | 61 / 3 |
| Rotated 8 degrees | 53 / 1 | 60 / 1 |
| Rotated 15 degrees | 50 / 1 | 56 / 1 |
| Side view | 54 / 1 | 56 / 1 |
| Rotated 12 degrees plus side view | 52 / 1 | 51 / 2 |

The improvement is clear with rotation and smaller with a side view, and there is no improvement in the extreme case where both occur together. Adopted.

### Two speed-ups

| Setting | Recorded correctly | Recorded wrongly | Missed | Time per frame (Mac, demo video) |
|---|---|---|---|---|
| As is | 61 | 3 | 7 | 36.7 ms |
| The three reads take turns across adjacent frames | 64 | 2 | 5 | 35.2 ms |
| Run the detection model every other frame | 61 | 1 | 9 | 29.4 ms |
| Both on | 64 | 2 | 5 | 22.5 ms |

With both on, the time falls by about 40%, and 3 more are recorded correctly and 1 fewer recorded wrongly. The reason taking turns with the reads is more accurate is presumably that each frame has one fewer "all three reads must agree" gate, so a frame holds up more easily, while both checks are still carried out over a few consecutive frames. All enabled. The frame rate on a real device is still to be measured.

### Final numbers for the two recording modes (current full flow)

With the final model, flattening and both speed-ups all enabled, 71 plates:

| Recording mode | Recorded correctly | Recorded wrongly | Missed | Numbers accurate | Plates recorded |
|---|---|---|---|---|---|
| Steady (5 frames, multiple reads) | 64 | 2 | 5 | 97% | 93% |
| Steady, after the code review fixes (section 12) | 64 | 3 | 4 | 96% | 94% |
| As many as possible (3 frames, one read) | 63 | 4 | 4 | 94% | 94% |

"Numbers accurate" is the share of recorded numbers that were read correctly, and "Plates recorded" is the share of all plates for which a number was recorded. These two sets of numbers are what the settings screen shows. The wrong-record rate of Steady mode is about 3%, still above the 2% target; the gap between the two modes is smaller than measured earlier, because flattening and more accurate boxes make a single read more reliable too.

### Chinese plates (measured only; the app was not changed)

An MIT-licensed subset of the CCPD dataset was used, with 397 photos sampled evenly; the file names carry the plate position and number.

| Category | Photos | Framed by the model | All letters and digits correct given the true position | Province character read correctly |
|---|---|---|---|---|
| Ordinary | 210 | 93% | 30% | 12% |
| New-energy green plates | 12 | 83% | 67% | 50% |
| Tilted | 29 | 59% | 3% | 7% |
| Rotated | 19 | 63% | 21% | 5% |
| Blurred | 28 | 25% | 0% | 0% |
| Hard | 51 | 78% | 0% | 0% |
| All | 397 | 78% | 21% | 9% |

- **Plate finding can be used directly**: a model that has not seen many Chinese plates still frames 93% in ordinary scenes.
- **Text reading is very poor**, but the main cause is this dataset itself: 720×1160 phone photos, heavily compressed, with plates about 120 to 250 pixels wide and blocky artefacts, and the province character is hard to make out even by eye. The green-plate subset, which has better image quality, has a clearly higher read-correctly rate (67%). So this set of numbers reflects "system text recognition cannot read Chinese plates at low image quality" and does not represent performance on real iPhone 4K footage, for which there is no data.
- Letters and digits and the Chinese character have to be read in two separate passes: requesting Chinese and English recognition at the same time makes the letters and digits worse.
- Conclusion: detection does not need to be redone; text reading cannot count on system text recognition, especially for the province character, and needs a dedicated plate text recognition model. CCPD has 250,000 photos with answers, which is just right for training and evaluation.

## 12. A second reader, state recognition and a code review (night of 2026-12-14 to 15)

### Plate character reader (`PlateCharacters`)

The remaining wrong records all come from the system's text recognition misreading a character the same way in every frame, so voting cannot repair them. A second reader was trained that does nothing but mark each letter and digit on a flattened plate (Create ML object detector, 36 classes); the marks read left to right are the number.

| Version | Trained on | Alone: right of 416 | System alone | Both agree: right / wrong |
|---|---|---|---|---|
| v0 | 10,000 made-up plates | 88 | 267 right, 13 wrong | not measured |
| v1 | 16,000 made-up plates, more 1/I/W/M, smaller and darker plates | 107 | 267 right, 13 wrong | 96 / 0 |
| v2 | v1's data plus 2,192 real plates from collector sheets, each in 6 worn copies | 157 | 267 right, 13 wrong | 132 / 0 |

(416 single-frame trials: the 71 photographs at up to six plate widths, the plate cut out at its true place.)

- Real plates helped (107 to 157), but **alone the reader is far worse than the system's**: its own answer is wrong more often than right.
- The real plates were labelled by the system's recognition (boxes from the v1 reader), so v2 is not fully independent of it. The 71 test plates are from a different source than the training plates.
- **Whenever the two readers agreed, the number was right: 132 of 132.** All 13 of the system's wrong single-frame readings were disagreed with.
- Softer rules, where the second reader only vetoes a near-miss (one or two characters different), throw away 63 to 99 right readings to remove 3 to 8 wrong ones. Not worth it.

**In the whole pipeline the agreement rule costs far too much.** The plate reader can now be given the character reader and count a frame only when both read the same number (`PlateTextRecognizer(config:agreeingWith:)`, `plate-bench approach --characters`). On the 71 approaching plates, Steady mode:

| | Recorded correctly | Recorded wrongly | Missed |
|---|---|---|---|
| System reader only (in the app) | 64 | 3 | 4 |
| Both readers must agree | 26 | 0 | 45 |

No wrong records, but only 37% of plates recorded. Five agreeing frames are needed, and on crops that come from the detector rather than from the true position the character reader is right too seldom for that. **The rule is not switched on in the app.** The reader has to become much better on its own first: more real plates, cut out by the detector as the app would cut them, and labels checked by hand rather than taken from the system's reader.

### State recognition

Tested on 166 photographs of recent plates from Wikimedia Commons, a different source from anything used for training.

| Way | Answered | Right |
|---|---|---|
| Words on the plate (in the app) | 107 of 166 | 104 (97%) |
| Looks, v0 (2,441 recent plates cut from collector sheets) | all 166 | 107 (64%) |
| Looks, v0, only answers with confidence of 0.95 or more | 102 | 92 (90%) |
| Looks, v1 (same plates, extra worn copies) | all 166 | 96 (58%), and 30% wrong at 0.95 or more |

- Reading the words improved from 102/106 after two fixes: a state name split over two lines ("WEST" above "VIRGINIA"), and "Washington DC" no longer taken for Washington state.
- The looks model is good on flat, clean photographs (70 of 71 at 0.95 or more) and poor on plates found on vehicles (28 of 74). Worn copies of the same 48 or so plates per state made it worse: it memorised those plates more firmly without seeing more kinds of real ones.
- **It is not used by the app.** It needs a few hundred real road photographs per state, not more processing of the same sheets.

### Code review

An independent review of the whole code base found 24 issues. 17 were fixed, among them: a trip could keep running after the camera failed; GPS ran outside trips; an imported file could claim impossible counts or picture sizes; a plate met again was counted once per frame; the state lookup retried without limit; import blocked the main thread.

After the fixes the pipeline on the 71 plates, Steady mode: **64 correct, 3 wrong, 4 missed** (before: 64 / 2 / 5). One more wrong and one fewer missed; within the noise of 71 plates, and not an improvement.

Left as they are, knowingly:

- A plate kept as a picture is read later with weaker checks than a live reading (one read, not three).
- Exporting every trip at once builds the whole file in memory.
- The outline can sit slightly off the plate while the phone's rotation lock holds the screen in portrait.
- The store's actor is created on the main thread.
- If the detector model cannot be loaded, the app falls back to rectangle detection without telling the person.
- A file can be imported while a trip is running.
- Correcting a number to the same number marks it as checked by hand; this is intended.

## 13. A road test set, and what it shows (2026-12-15)

### The 71 photographs were not the road

Looking again at the three plates recorded wrongly, two were Florida plates from 1945 and 1947. Of the 71 test plates, 49 come from a collector's photographs and are mostly antique plates: five or six digits, sometimes with one small letter. They are real plates, and none of them is on a car in traffic. The 4% figure in section 12 says little about a drive today.

### A new set: plates on vehicles, read by eye

- Source: the Open Images **test** split, boxes labelled "Vehicle registration plate". The detector was trained on the train split and tuned on the validation split; it has not seen these.
- Kept: boxes at least 170 pixels wide, not occluded, not truncated: 260 boxes. Each was cut out and read by eye, without looking at what text recognition makes of it. Blank or blurred plates, dealer placards and plates whose characters cannot be told apart by eye (O or 0, I or 1) were left out.
- Result: **53 North American plates** (US and Ontario) and **97 from elsewhere**. The answers stay off the repository, as all plate numbers do.
- Bias to know about: only plates a person can read at that size are in the set, so it is easier than the road.

Played as approaching vehicles through the whole pipeline, Steady mode:

| Set | Plates | Recorded correctly | Recorded wrongly | Missed | Recorded numbers that are wrong |
|---|---|---|---|---|---|
| Collector and close-up photographs (the old set) | 71 | 62 | 3 | 6 | 5% |
| **Road, North America** | 53 | 42 | 5 | 6 | **11%** |
| Road, elsewhere | 97 | 46 | 6 | 45 | 12% |

The old set is run again here and gives 62 / 3 / 6 where section 12 has 64 / 3 / 4: the same code, and a different run. Two plates either way is the noise of this measurement.

European plates are missed in numbers because they are about 4.7 times as wide as they are tall, and regions wider than 3:1 are refused as road signs. That is as intended for an app for US roads.

### What the wrong records are

| Kind | North America | Elsewhere | Example |
|---|---|---|---|
| Text that is not a plate | 2 | 1 | A bumper sticker, a year on a sticker, the maker's name on a plate frame |
| A picture in the middle of the plate read as a character | 2 | 1 | A tree read as E, a snake as A, the blue EU band as 1 |
| O and 0, I and 1 | 0 | 4 | Three British plates with 0 read as O |
| Misread while still small | 1 | 0 | W read as H at 71 pixels wide |

The first row is the one that matters most. The app's promise is that what it records was on a plate, and a white rectangular bumper sticker is being marked as a plate by the detector and then read faithfully. No amount of care in reading can catch that; the detector has to learn it.

### Two cheap changes tried, on the 53 North American plates

| Change | Recorded correctly | Recorded wrongly | Missed |
|---|---|---|---|
| As the app is | 42 | 5 | 6 |
| Detector confidence at least 0.6 | 43 | 5 | 5 |
| No plate read below 100 pixels wide | 45 | 4 | 4 |
| Detector confidence at least 0.75, and four-digit years refused | 42 | 2 | 9 |

The last row looks like a fix and is not one. The detector is as sure of a sticker as of a plate: of the nine non-plates below, two score above 0.8. A threshold that happens to remove one sticker in 53 photographs will not remove the next.

One rule is kept because it stands on its own: **a reading of exactly four digits that make a year from 1950 to 2049 is refused.** Registration stickers and campaign stickers carry years; a four-digit plate number in that range is far rarer than either.

### How often something that is not a plate would be recorded

`plate-bench false-finds` runs the detector over photographs whose plates are labelled and counts the marks that fall on no label.

| In 600 test photographs | |
|---|---|
| Labelled plates | 836 |
| Labelled plates the detector marks | 668 |
| Marks on something not labelled | 84 |
| Of those, read as a plate number by the reader | **9** |

All nine were looked at, and none is a plate: lettering on a police car, sponsor stickers on racing cars, a house number, a dealer's placard, a bumper sticker. Of the other 75 marks, 48 were looked at: headlamps, shop and street signs, logos, web addresses on bodywork, and about four real plates nobody had labelled. The reader's own checks already refuse all 75.

### A verifier: a second look at each mark (`PlateVerifier`)

The detector's confidence cannot tell a sticker from a plate, so a small classifier was trained to: a cut-out in, "plate" or "other" out. Its examples are the detector's own marks on Open Images train and validation photographs, sorted by whether a person had labelled a plate there (`plate-bench false-finds --dump`, then `Training/train-verifier.swift`). Training takes under a minute.

| Version | Shown | Examples (plate / other) | Non-plates that read as a number, refused (test, of 9) | Real plates refused (test, of 668 marks) |
|---|---|---|---|---|
| v0 | The marked region alone | 1,500 / 487 | 9 | 89 |
| v1 | The region with its surroundings, 1.5 by 1.8 times | 2,000 / 681 | 7 | 91 |

Most of the 668 marks on real plates are too small or blurred to be read anyway, so the last column overstates what is lost. What counts is the whole pipeline, on the 53 North American plates, with the year rule on:

| | Recorded correctly | Recorded wrongly | Missed |
|---|---|---|---|
| No verifier | 43 | 4 | 6 |
| v0, "plate" at least 0.5 | 40 | 4 | 9 |
| v0, "plate" at least 0.3 | 40 | 4 | 9 |
| v1, "plate" at least 0.5 | 42 | 3 | 8 |

- v0 did well on single cut-outs and did nothing useful in the pipeline: it let the one bumper sticker in this set through and cost three plates. Lettering alone does not separate a sticker from a plate.
- v1 sees what is around the mark (a frame, bolts, a recess, the state's name) and refuses that sticker, at the cost of two plates.
- **It is not in the app.** One sticker caught and two plates lost, in 53, is within the noise of this measurement (two plates either way between identical runs). It is kept as an option that is off (`PlateTextRecognizer(verifiedBy:)`, `plate-bench approach --verifier`).

A larger count, on all 2,065 test photographs (`plate-bench false-finds --verifier`), looking only at marks the reader accepts as a plate number, since only those can be recorded:

| | Marks | v1 refuses at 0.3 | at 0.5 | at 0.7 |
|---|---|---|---|---|
| On something not labelled as a plate | 26 | 12 | 15 | 16 |
| On a labelled plate | 471 | 16 | 26 | 35 |

- Without a verifier, 26 of 497 readable marks are not plates: **about 5% of what one frame offers for recording is not a plate.** (The nine from the first 600 photographs were all checked by eye; the other seventeen were not, and a few may be plates nobody labelled.)
- At 0.5 the verifier brings that to 11 of 456, about 2.4%, and gives up 5.5% of real plates. It is a real effect and not yet a good trade: it still passes four in ten.

What would improve it: several times as many "other" examples (all of the train split gives about a thousand; photographs of bumper stickers and dealer placards would give more), and a test set with enough non-plates in it to count them in tens, not ones.

### The verifier with five times the "other" examples (v2), now in the app

Photographs with plates give few false marks: about fourteen per hundred photographs, and two that read as a number. Two more sources were added (`plate-bench false-finds --lettering` and `--no-plates`):

- **Lettering the detector did not mark.** Every line of text in a photograph that is nowhere near a labelled plate, boxed as the detector would box a plate around it, and kept when the reader accepts it as a plate number: POLICE on a van, TOYOTA on a boot lid, a bus's fleet number, a street sign.
- **Photographs with no vehicle in them.** 11,335 Open Images photographs with posters, signs, shop fronts, book covers, team shirts or boats and no vehicle of any kind (`Training/fetch-other-photos.py`). Whatever the detector marks in these, and whatever lettering reads as a number, is not a plate. Photographs with vehicles were left out because an unlabelled plate would be taught as "not a plate". 8,071 are for training; the 3,264 test photographs whose id starts 8 to f are held back.

| | v1 | v2 |
|---|---|---|
| "Other" examples | 681 | 3,375 |
| Plate examples | 2,000 | 4,478 |
| Feature extractor | Create ML's default | The same (scene print, revision 2) |

Of 96 mined pieces of lettering looked at by eye, one was a real plate nobody had labelled. Create ML's image classifier failed with more than about 8,000 pictures on this machine ("Failed to create CVPixelBufferPool"), which is why 4,478 of the 7,464 plate cut-outs were used.

The test is larger too. All counts are of things the reader accepts as a plate number, since only those can be recorded:

| Unseen photographs | What | Count | v1 refuses at 0.5 | v1 at 0.7 | v2 at 0.5 | **v2 at 0.7** |
|---|---|---|---|---|---|---|
| 2,065 with plates | Detector's marks that are not on a labelled plate | 26 | 15 | 16 | 14 | **19** |
| | Other lettering | 80 | 50 | 54 | 60 | **66** |
| | Marks on labelled plates (refusing these is the cost) | 471 | 26 | 35 | 15 | **21** |
| 3,264 with no vehicle | Detector's marks | 73 | 42 | 47 | 49 | **59** |
| | Other lettering | 464 | 334 | 361 | 421 | **439** |

- At 0.7, v2 refuses 78 of the 99 things the detector marked that read as a number and were not plates (79%), against 63 for v1, and 21 of 471 plates (4.5%), against 35.
- Of those 21 "plates", about ten read LOWPRICE, AMERICAR, 1SERIES, C63AMG, PRIUS, ALLION, SLCLASS, SKLASSE, SPORT1, YARRA: by their text these are dealers' and show plates in the plate's place, which Open Images labels as plates and which are not registration numbers. (Judged from the text; the pictures were not looked at.) The loss of real registrations is nearer 2%.
- What it still passes: 1121, 2226, YOKOHAMA, IZOD, ALVOLINE, HARTGEO, ZAA598.
- With v2 at 0.7, 7 of the 457 marks left on the 2,065 photographs are not plates: **1.5%, from 5.2%.**

Four classifier settings on the same data came within a point of each other on unseen cut-outs (logistic regression or a small network, scene print revision 1 or 2; revision 1 was clearly worse). The fixed feature extractor is the limit now, not the number of examples.

The whole pipeline, on the road set:

| | Recorded correctly | Recorded wrongly | Missed |
|---|---|---|---|
| North America, 53 plates, no verifier | 43 | 4 | 6 |
| with v2 at 0.5 or at 0.7 | 43 | **3** | 7 |
| Other countries, 97 plates, no verifier | 46 | 6 | 45 |
| with v2 at 0.7 | 47 | **4** | 46 |
| North America, "As many as possible", no verifier | 47 | 5 | 1 |
| with v2 at 0.7 | 47 | **4** | 2 |

- Both records in the 150 that were not plates at all (the RON PAUL bumper sticker, SUBARU on a boot lid) are gone. One plate read correctly before is no longer recorded (BUNCLE, a vanity plate), and one that was read wrongly is no longer recorded either (PK09 DUH).
- **Every wrong record left on the road set is a misreading of a real plate**: a picture read as a character, O for 0, I for 1. The verifier cannot help with those.
- On the demo video the same plates are confirmed with and without it, and the time per frame on the Mac is unchanged (34 against 35 ms).

**v2 is in the app**, at 0.7, in every recording mode (`RecognitionSession.makeVerifier`). It adds 7 KB. Without the model file, or where the model cannot run, the app records as before, and the detector's name on the live screen and in the trip says which: it ends in `+verifier` when the second look is at work. **In the iOS simulator it cannot run** (Core ML fails with "Failed to create espresso context" on the system feature extractor the classifier is built on), so the UI tests exercise the app without it; whether it runs on the phone has not been checked yet. Not verified: its cost per frame on the phone, and plates read later from saved pictures, which are not shown to it (the saved picture has no surroundings).

### Where this leaves the 2% target

On plates on vehicles, Steady mode without the verifier records 43 of 53 correctly and 4 wrongly: **9% of what it records is wrong**, against 5% on the old set and a target of 2%. With the verifier it is 43 and 3: **7%**. The three left are two pictures in the middle of a plate read as a letter and one letter misread at 71 pixels wide. None of them is the look-alike pair (8 and B, D and 0) that section 12 took for the whole problem.

"As many as possible" mode with the verifier records 47 correctly, 4 wrongly and misses 2: 8% wrong against 7%, and 96% of plates recorded against 87%. On plates on vehicles the careful mode buys little accuracy for the plates it gives up; most of what goes wrong is not something more agreeing frames can fix. The figures on the settings screen come from these runs (Steady 93% right, 87% recorded; As many as possible 92%, 96%).

### Also changed today

- When the trained detector cannot be loaded, the live screen now says so ("Plate detector unavailable, most plates will be missed"). Before, the app fell back to the rectangle detector without a word; this was one of the review findings left open in section 12.
- Xcode updated itself to 27.3 during the session and its simulator and device support stopped loading for some hours; they were working again by the evening. The 188 unit tests and the 8 UI tests pass with the verifier in the app.

### Real driving footage, and a new kind of wrong record (evening of 2026-12-15)

Until now no footage with readable plates was to hand. Two sources were tried; nothing downloaded is in the repository.

- **Free stock footage (Pexels), 36 clips in 2K or 4K, 22 minutes.** Ten numbers read in all, most of them from clips filmed abroad. The clips are overhead views of traffic, empty roads and wide dashboard shots with nothing close ahead. Not useful.
- **Driving videos on YouTube under a Creative Commons Attribution licence, 4K**, three minutes (from 3:00 to 6:00) of each of eleven: Los Angeles freeways (`2igW3VLyINw`, `QX770a-BDD4`, channel Roadscapes), Manhattan (`-fURblm-MjA`, Between The Lines Adventures), New Jersey to New York (`4pTpXpy7SoM`, xtreme Recon), Queens (`Bs0meGU4j8s`, TechNYC; `AlgphWiiibo`, PonyDrive), Newark to LaGuardia (`OUc4IOV_91c`, PonyDrive), Dallas (`EZj5oKSjN0M`, RGRVA), Des Moines (`6K0U6C2ZR8Y`, Trek Wanders), Omaha at night (`5mmQwz52T5w`, Trek Wanders), rain at night (`M9KXG8jCq2U`, Sunconia). Each video's licence field was checked before it was fetched.

The whole pipeline with the verifier, every second frame, on those 33 minutes:

| | |
|---|---|
| Numbers recorded | 17, in 7 of the 11 clips |
| Tracks the detector started that never became a record | about 1,000 to 3,000 per clip |
| Certainly wrong | 1 (`NORTH`, in Manhattan) |
| Doubtful | 2 (`6934` and `8940`, four digits, in the rain at night) |

- **These are the first numbers read from real driving footage**, and their shapes fit where they were filmed (`7TVD898` and `9RTU950` in Los Angeles; `T731835C`, a taxi's, in Manhattan). **None has been checked against the picture yet**, so this says the pipeline records something plausible, not that it is right.
- **One record every two minutes** is far below what the photographs suggested. The detector marks plates all the time and almost none is ever large enough to read: these are wide-angle recordings, compressed, with plates a few tens of pixels across. Small plates were listed as a weakness; on real footage they are most of what there is.
- This footage is not what the phone will see either (the app uses the 2x lens, uncompressed), so it is a lower bound, not a forecast.

**A plate half hidden behind another vehicle is recorded as a shorter number.** Found while drawing a denser clip for the README: `3YFG582` with its left half behind a car was recorded as `G582`, `KJE4424` as `E4424`, `WPY7444` as `PY7444`: 3 or 4 of 14 records in that scene. The detector marks the part that shows, the reader reads what is there, and a four- or five-character number is a valid plate. Two things were tried and neither helps: requiring blank space between the number and the sides of the region (the cut side still has some, from the other car's body), and the verifier (it passes them; a half plate still looks like a plate). The README's clip is laid out so that plates are either in full view or wholly hidden; the weakness itself is open.

## 14. Checked against the picture (night of 2026-12-15)

### The seventeen records from real footage, looked at one by one

The video run now saves a picture of every record, with the plate's width at the moment it was recorded, and of every track that went away without one. Each of the 17 records was compared with its picture.

| Clip | Records | Right | Wrong | |
|---|---|---|---|---|
| Manhattan | 6 | 3 | 3 | `T` read as `1`; `V` read as `Y`; a road sign (`NORTH`) |
| Los Angeles, two clips | 4 | 4 | 0 | |
| Queens | 3 | 3 | 0 | |
| Dallas | 1 | 1 | 0 | |
| Des Moines | 1 | | | last character cannot be made out in the picture |
| Rain at night | 2 | | | filmed in Japan: the large digits of two Japanese plates, not US plates |

**Of the 15 records in the US clips, 11 are right, 3 wrong and 1 cannot be judged: about one in five wrong.** That is far worse than the photographs say (5% to 7%), and it is the nearest thing to real use measured so far.

Width of the plate when it was recorded:

| Width | Records | |
|---|---|---|
| 107 pixels or more | 9 | all right |
| 88 pixels | 1 | right |
| 68 to 80 pixels | 4 | 3 wrong, 1 cannot be judged |

A small plate in compressed footage reads cleanly and wrongly, the same way in every frame, so five agreeing frames are no protection. The approach test does not show this: its small plates are sharp photographs scaled down, and there the records made below 80 pixels were no worse than the rest (2 wrong of 37 against 2 of 45).

**Section 13 said the detector "marks plates all the time and almost none is ever large enough to read". That was wrong.** The pictures of the widest unread tracks are road signs, guard rails, telephone numbers on vans and whole cars. The detector marks a great many things in a street scene that are not plates; the reader and the verifier keep them from being recorded. How many readable plates the footage holds, and so how many were missed, has not been counted.

### Steady now waits for a plate 100 pixels wide

`PlateConfig.minimumReadingWidth`: a region narrower than this is not read yet. 100 in Steady and "Confirmed plates only", none in "As many as possible". The same eleven clips, before and after:

| US clips | Before | After |
|---|---|---|
| Records | 15 | 10 |
| Right | 11 | 10 |
| Wrong | 3 | 0 |
| Cannot be judged | 1 | 0 |

One right record is lost (`9KGU190`, recorded at 88 pixels before) and so is the one that could not be judged. Fifteen records are few: this shows the direction, not a rate.

### A larger set of photographs

728 more labelled plate positions, drawn at random from the 832 unused ones at least 130 pixels wide in the unseen Open Images photographs and read by eye:

- 475 plates with a number. Only 59 are North American; this source is mostly European.
- 253 holders with **no number to read**: blank or blurred-out plates, dealers' and makers' name plates ("Audi A7", a dealer's telephone number), plates cut off by the picture's edge. Recording anything from one of these is wrong. The approach test now counts them.

With the earlier 150 that makes 112 North American plates and 37 holders without a number, and 513 plates and 216 holders from elsewhere. The target of 300 North American plates was not reached.

North American set, 112 plates and 37 holders, with the verifier:

| | Right | Wrong | Missed | Holders recorded | Wrong among records |
|---|---|---|---|---|---|
| Steady, before the width rule | 78 | 3 | 31 | 1 | 4 of 82, 4.9% |
| **Steady, 100 pixels (now)** | 67 | 2 | 43 | 1 | 3 of 70, 4.3% |
| As many as possible (reads small plates) | 88 | 7 | 17 | 1 | 8 of 96, 8.3% |

The width rule costs eleven right records here and removes one wrong one. It is adopted on the strength of the real footage, where the photographs are known to mislead.

### Where a single clear view is lost

`plate-bench why` takes each plate at its largest, one sharp frame, and says at which step it is lost (112 plates):

| Step | Plates |
|---|---|
| Read correctly, all readings agreeing | 57 |
| The extra readings disagree with the first | 30 |
| Not read as a plate number at all | 10 |
| The box is the wrong shape (1.09 to 1.26 wide for its height, with a plate frame; one 3.12) | 6 |
| Refused by the verifier | 5 |
| Not found by the detector | 3 |
| Read wrongly, all readings agreeing | 1 |

The thirty disagreements are the triple reading doing its work and overdoing it: in some the second reading differs (`8975TP` against `897E5TP`), in about a dozen the wider crop reads nothing at all. That, and the plates in frames that come out nearly square, is where missed plates can be won back.

### A piece of a number folds into the whole plate

`PartialPlates`: when a number is one end of another recorded within twenty seconds (at least three characters, at most four missing), the two are one plate. A piece recorded first is folded into the whole number when it arrives (`PlateStore.absorb`, which keeps the earlier first sighting); a piece arriving after the whole number is that plate again. This answers the half-hidden plate of section 13 only when the plate is also seen whole. It did not fire once in the eleven clips; it is covered by unit tests and nothing else.

## 15. Winning back missed plates, and what others have done (night of 2026-12-16)

### Two rules loosened, one trial dropped

Section 14 named two places where plates are lost for no good reason. Both are now changed in the default settings.

- **The wider reading allows for its own margin.** Each frame is read three ways; the second reads a crop 12% wider on every side. The reader then asked that the text come close to the sides of that wider crop, by the same limit as for the tight one, and so refused correct readings. The limits are now scaled by the padding (`wideOpinionAllowsForPadding`).
- **Shape.** A plate in a dealer's frame is boxed with the frame and comes out 1.1 to 1.25 wide for its height. The lower limit is 1.05 where it was 1.3.

North American set (112 plates, 37 holders with no number), Steady mode:

| Settings | Right | Wrong | Missed | Holders recorded | Wrong among records |
|---|---|---|---|---|---|
| Section 14 (100 pixel rule) | 67 | 2 | 43 | 1 | 4.3% |
| Margin allowed for | 70 | 2 | 40 | 1 | 4.1% |
| Shape loosened | 70 | 2 | 40 | 1 | 4.1% |
| **Both (adopted)** | **73** | **2** | **37** | **1** | **3.9%** |
| Wider reading may abstain when it reads nothing | 73 | 3 | 36 | 1 | 5.2% |

The last row was dropped: it adds a wrong record (`DAWG` recorded as `DANG`), which is the misreading the wider crop exists to catch. A reading that finds nothing is still an objection.

"As many as possible" mode with the same two changes: 92 right, 7 wrong, 13 missed, one holder recorded; 8 of 100 records wrong. It was 88, 7, 17.

The price is paid abroad. On the 513 plates and 216 holders from other countries the two changes give 103 right, 15 wrong, 395 missed and ten holders recorded, where it was 97, 11, 405 and six. Four of the new wrong records are `I` for `1` on British plates; the new holders are plates cut off by the edge of the photograph and one maker's badge. The app is for North American plates and that set did not get worse, so the change stands, but it is not free.

On the eleven clips of section 13 the adopted settings add one record, `XHZS43`, a New Jersey plate in a dealer's frame, checked against the picture and right. Eleven records on American clips, eleven right.

The reader also accepts look-alike Cyrillic and Greek capitals (text recognition sometimes answers `КС7IIВ` for `KC7IIB`) when they are at most half the characters, where the limit was two.

### What others have done

Looked up on the night of 2026-12-15.

| Question | Found | Use here |
|---|---|---|
| Telling the state from the look of the plate | No established paper or benchmark. Course projects and two patents classify the whole plate picture; the public sets are a few thousand clean, flat pictures in 51 classes | Same method as section 12 and the same weakness: nothing photographed on the road |
| Small plates in video | MF-LPR² (2025) aligns neighbouring frames of one plate and restores a single picture before reading; UFPR-SR-Plates votes character by character over five frames | The vote is what `PlateVoter` already does. Restoring from several frames was tried below |
| Training a reader on drawn plates | Laroca and others (2026): a mix of drawn and real plates beats either alone | Agrees with section 12, where 2,192 real plates lifted the reader from 107 to 157 of 416 |
| A ready-made reader | `fast-plate-ocr`: small open models, weights under MIT, trained on data that is not for commercial use | Would be the first thing in the app not made here. Left for the owner to decide; not downloaded |

- MF-LPR²: <https://arxiv.org/pdf/2508.14797v1>
- UFPR-SR-Plates: <https://arxiv.org/pdf/2505.06393>
- Low-resolution video recognition: <https://cmp.felk.cvut.cz/~xfrancv/pages/lprlowres.html>
- Drawn and real data together: <https://arxiv.org/pdf/2601.07671>
- `fast-plate-ocr`: <https://github.com/ankandrew/fast-plate-ocr>

### More footage

Fourteen more clips, four minutes each, 2160p, every one checked for a Creative Commons Attribution licence before it was fetched (`Scripts/fetch-driving-clips.sh`). Kept on the development machine only.

| Id | Channel | Where |
|---|---|---|
| `IxUs37AxYYw` | Roadscapes | Winnetka to Newbury Park, California |
| `HRTbUZw95hk` | JCB Relax | Los Angeles, evening |
| `YWh36vWH9AI` | America with Mike | Downtown Dallas |
| `T7zoxYpCB_Y` | America with Mike | Harris County, Texas |
| `2zzh1WyJ2MU` | Trek Wanders | Liberty to Kansas City |
| `IIa1PP4qsSU` | Trek Wanders | I-435, Kansas and Missouri |
| `VbQkW1DgRcY` | Trek Wanders | Kansas City to Olathe |
| `PTAstT0L_eg` | Trek Wanders | State Line Road, Kansas City |
| `AzVMRFIaLzw` | Trek Wanders | Denver |
| `FUo7ckpw4E8` | Trek Wanders | Glendale to Aurora, Colorado |
| `WPFWABq6730` | Trek Wanders | Lone Tree to Denver, I-25 |
| `6p9JYMxRvtA` | America with Mike | Milwaukee |
| `FTCXC_Ab8N8` | Driving The South | Gainesville to Suwanee, Georgia |
| `Q30O-bGuQKI` | Driving The South | US 76, Georgia |

A second batch of thirty fetched nothing: the site began asking this machine to sign in to show that it is not a bot. That check is not to be got round, so the footage stops at twenty-five clips, about 89 minutes.

### Averaging several frames before reading: worse, not better

`plate-bench stack` reads each view of a plate three ways: alone, averaged with the two views before it, and averaged with the four before it, each shifted onto the newest by `VNTranslationalImageRegistrationRequest`. Five clips; the answer to compare with is the number a track settles on once it is 120 pixels wide (34 tracks).

| Plate width | Views | One view: answered, right | Three averaged | Five averaged |
|---|---|---|---|---|
| 60 to 70 | 274 | 38, 23 | 31, 12 | 36, 14 |
| 70 to 80 | 332 | 103, 62 | 71, 26 | 76, 32 |
| 80 to 90 | 543 | 273, 187 | 231, 117 | 248, 115 |
| 90 to 100 | 236 | 52, 43 | 35, 11 | 36, 8 |
| 100 to 120 | 870 | 392, 341 | 288, 144 | 263, 115 |
| 120 and over | 2548 | 1992, 1881 | 1257, 773 | 1125, 682 |

Averaging answers less often and is right less often at every width, the large ones included. A plate changes size and slant from frame to frame, a shift alone does not lay one view on another, and the average is a blur. The published methods align with learned optical flow and restore with a trained network; that is a model to train, not a filter to add. Not adopted. The tool stays in the bench.

### The 100 pixel rule stays

Three checks of whether Steady could start reading at 90 pixels.

**Single readings by width**, from `plate-bench readings` on all 25 clips, against the number each track settles on once it is 120 pixels wide (29 tracks, a few of which are not plates):

| Plate width | Readings that gave a number | Right |
|---|---|---|
| 60 to 70 | 10 | 10 |
| 70 to 80 | 10 | 8 |
| 80 to 90 | 51 | 41 (80%) |
| 90 to 100 | 117 | 110 (94%) |
| 100 to 110 | 109 | 105 (96%) |
| 110 to 120 | 222 | 220 (99%) |

**Photographs** (112 plates, 37 holders): at 90 pixels 75 right, 2 wrong, 35 missed, against 73, 2, 37 at 100. Two more plates and no new wrong record.

**The 25 clips**, every second frame as in section 13, every record compared with its saved picture:

| | Records | Right | Wrong | Not a plate | Could not be judged |
|---|---|---|---|---|---|
| 100 pixels | 38 | 28 | 0 | 7 | 3 |
| 90 pixels | 40 | 29 | 1 | 7 | 3 |

Ninety pixels adds two records. One is right (`KP53W`). The other is a Texas plate, `SWD5729`, recorded as `SKD5729` at 96 pixels. On every frame instead of every second one the same comparison on the fourteen new clips gives six more records, two of them wrong (the same plate, and an exit sign). One wrong record for each right one is not a trade this app makes: **100 stays.**

### What the new footage shows: things that are not plates

The eleven clips of section 13 gave eleven records and eleven right. The fourteen new ones, from Kansas City, Denver, Milwaukee, Dallas and Los Angeles, do not. With the settings as they stood, every second frame:

| | Records | Right | Wrong | Not a plate | Could not be judged |
|---|---|---|---|---|---|
| Eleven old clips | 13 | 11 | 0 | 0 | 2 |
| Fourteen new clips | 25 | 17 | 0 | 7 | 1 |

On every frame the fourteen clips give 53 records: 35 right, 4 misread, 13 not a plate, 1 not judged. **A third of what was recorded there is wrong, and three quarters of the wrong records are not plates at all.**

| Recorded | What it is |
|---|---|
| `EXIT`, `EXIT12` | Green exit signs |
| `22ND`, `123RDST`, `MINORDR` | Street name signs |
| `CAUTION`, `UHAUL`, `EWILSON`, `MKEREC` | Words on the backs of trucks and trailers |
| `P5230069`, `1424788` | Fleet numbers painted on trailers |
| `MIRON` | A contractor's name on a concrete barrier |
| `FORLEASE` | An estate agent's board (seen in the Los Angeles clip, on every frame only) |
| `CCBONO`, `COLOSPGS` | Lettering on a plate frame, with the plate below it |

The four misreadings: `BE0G8N` as `BEOG8N` (Missouri, O for 0), `AXW3377` as `AXH3377`, `JOY326` as `FJOY326` (the edge of the plate's recess read as a letter), and an Illinois plate with a small `FP` stacked at the left recorded without the `P`.

The detector marks these things, the verifier (trained on photographs, not on road footage) passes them, and a sign reads more cleanly than any plate. The cities of the first eleven clips have few freeway signs in view, which is why this did not show before.

### Words of the road

`RoadWords` (on in both model settings, `PlateConfig.refusesRoadWords`): a reading that is a road-sign word (EXIT, CAUTION, SPEED and about fifty more), `EXIT` followed by a number, a numbered street (`22ND`, `W 123RD ST`), or a hauler's name (`UHAUL`, `PENSKE`) is not a plate number. A personalised plate that spells one of them is lost with them.

- It refuses 7 of the 15 different non-plate records the 25 clips have produced in any run, and none of the records checked as right.
- None of the 928 plate numbers in the answer files of the photograph sets is refused.
- Run on the 25 clips, every second frame: 35 records where there were 38. `CAUTION`, `22ND` and `UHAUL` are gone and nothing else changed: 28 right, none misread, 4 not a plate (`MIRON`, `MINORDR`, `CCBONO`, `COLOSPGS`), 3 not judged. **About one record in nine is still not a plate.** The photograph sets were not run again, since none of their numbers is refused.
- It does nothing for a fleet number, a trailer maker's name or a contractor's barrier. Those need the verifier to have seen road footage, which it has not.

### Frames per second matter as much as any rule

The same fourteen clips, the same settings, 100 pixels:

| Frames read | Records | Right |
|---|---|---|
| Every frame (30 a second) | 53 | 35 |
| Every second frame (15 a second) | 25 | 17 |

**Correction (2026-12-16, evening):** eight of these fourteen clips run at 60 frames a second, five at 30 and one at 24, so the two rows are roughly "30 to 60 a second" and "15 to 30", not 30 and 15, and the phone at 19 is below both for most of them. Section 17 measures all clips at one rate. The last sentence of the paragraph below also did not hold up: more frames bring more wrong records too.

Half the frames, half the plates. A plate is wide enough to read for a second or two, and five agreeing frames are needed in that time. The phone runs at about 19 frames a second, between the two rows. Making each frame cheaper is therefore a way to miss fewer plates that costs nothing in wrong records, and it has not been tried since section 11.

## 16. The verifier learns the road (2026-12-16)

### Cut-outs from the clips

`plate-bench harvest` walks a video and keeps the verifier's own view of everything that reads as a plate number: regions the detector marked, and lettering found anywhere else in the frame. Every sixth frame of the 25 clips gave 6,046 cut-outs of 998 different things (a clip and a reading). One cut-out of each was put on contact sheets and sorted by eye: 288 plates, 709 that are not (exit and street signs, shop fronts, lettering and fleet numbers on trucks, billboards), 1 left out as unclear.

Eight clips were set aside before any of this was looked at, three of them holding the non-plate records that were left (`MIRON`, `MINORDR`, `COLOSPGS`): `6p9JYMxRvtA`, `AzVMRFIaLzw`, `PTAstT0L_eg`, `IxUs37AxYYw`, `-fURblm-MjA`, `AlgphWiiibo`, `4pTpXpy7SoM`, `T7zoxYpCB_Y`. Nothing from them is in the training set. From the other seventeen, at most eight cut-outs of any one thing: 387 plates and 1,060 others, added to the photograph cut-outs of section 12.

Create ML fails with "Failed to create CVPixelBufferPool" when the folder holds more than about 8,000 pictures, so the photograph plates were thinned to 3,000 at random. Plates are the easy class.

### Four shapes of classifier

Same data, same threshold (0.7). "Road" is the eight clips kept back, "photographs" the unseen Open Images cut-outs of section 12.

| Verifier | Road: non-plates let through (of 2,077) | Road: plates kept (of 1,359) | Photographs: non-plates let through (of 643) | Photographs: plates kept (of 2,322) |
|---|---|---|---|---|
| The one shipped until now | 182 | 1,353 | 49 | 2,120 |
| Same shape, road cut-outs added | 101 | 1,356 | 40 | 2,083 |
| Older feature print, logistic | 31 | 998 | 11 | 1,492 |
| **Feature print 2, one hidden layer of 256** | **49** | **1,355** | **17** | **2,046** |
| Older feature print, hidden layer | 63 | 1,001 | 12 | 1,736 |

Adding the road cut-outs to the same logistic model nearly halves what gets through; a hidden layer halves it again. The older feature print refuses a quarter of the real plates and is no use. The price of the chosen one is on photographs: it keeps 88% of plates where the old one kept 91%.

### The whole pipeline

| | Records | Right | Wrong | Not a plate | Not judged |
|---|---|---|---|---|---|
| Eight clips kept back, every second frame, old verifier | 20 | 16 | 0 | 3 | 1 |
| The same, new verifier | 17 | 16 | 0 | 0 | 1 |
| Eight clips kept back, every frame, old verifier | 36 | 28 | 2 | 4 | 2 |
| The same, new verifier | 33 | 28 | 2 | 1 | 2 |
| Seventeen training clips, every second frame, old | 15 | 12 | 0 | 1 | 2 |
| The same, new | 15 | 12 | 0 | 1 | 2 |
| 112 North American plates in photographs, old | 76 | 73 | 3 | | |
| The same, new | 76 | 73 | 3 | | |

- On the clips it never saw, `MIRON`, `MINORDR`, `COLOSPGS` and `MKEREC` are gone and not one right record is lost. What is left on every frame is `1424788`, a fleet number on a white van, and the two misreadings (`AXH3377`, `FJOY326`), which are plates and not the verifier's to catch.
- On the training clips nothing changed. `CCBONO`, lettering on a plate frame with the plate under it, is still recorded although its cut-outs were in the training set: the verifier sees a plate holder, and it is one.
- The photograph set records the same 73 right and 3 wrong. The plates the new verifier refuses more often on single photograph cut-outs did not cost a record there.
- All 25 clips, every second frame: 32 records, 28 right, none misread, 1 not a plate, 3 not judged. Seventeen of those clips taught the verifier, so the eight are the honest figure, and eight clips with three bad records between them are a small test.

The model in the app is now this one (0.9 MB where it was 7 KB).

## 17. What is missed on real footage, and a change that was not made (2026-12-16, evening)

### One frame rate for every clip

The 25 clips run at 24, 25, 30 or 60 frames a second. "Every second frame" was therefore 12 a second for some and 30 for others, and results between clips and against the phone (about 19) were not comparable. From here on a clip is read at about 15 a second: every second frame of a 24 to 30 fps clip, every fourth of a 60 fps one (`stride = rate / 15`, rounded). Fifteen is a little under the phone, on purpose.

All 25 clips at that rate, as the app is: **31 records, 28 right, none misread, none that is not a plate, 3 not judged.**

### The plates a person can read

For the eight clips kept back from training, every mark of the detector was followed through the clip (`plate-bench harvest --tracks`, every third frame) and the widest view of each thing saved. Things 100 pixels wide or more, marked in three or more visited frames and given at least 0.1 by the verifier: 491. Read by eye on contact sheets, **62 are plates whose number can be read with confidence**; 141 more views are plates too blurred to read and are left out. Plates the detector never marks are not counted, so what follows is a floor.

| The eight clips | Recorded right | Recorded wrongly | Missed |
|---|---|---|---|
| About 15 frames a second, as the app is | 17 | 0 | 45 (73%) |
| Every frame of each clip (24 to 60 a second) | 24 | 2 | 36 (58%) |

Photographs said about a third of plates are missed. The road says nearly three quarters.

### Where the 38 are lost (every frame)

`plate-bench why-video` gives, for every marked region in every frame, the step at which the reader gave it up and the tallest line of text it saw. A frame is taken to show a missed plate when that line is within two characters of its number.

| What happened to the plate | Plates |
|---|---|
| Read right in five or more frames, and not recorded | 12 |
| Text recognition never produced anything like its number. Eleven are in one soft 1080p clip | 12 |
| Read right in one to four frames | 9 |
| The three readings of a frame never agreed | 3 |
| Read, always as the same wrong number | 1 |
| Never accepted as a number | 1 |

Of the frames in which a missed plate was 100 pixels wide and its text was seen: 529 were dropped because the frame's three readings disagreed, 352 because the text did not pass for a number, 21 by the verifier; 147 gave a wrong number and 144 the right one.

### Why twelve plates read right five times were not recorded, and why that was left alone

A region that fails to read is made to wait before the next look: 1 frame, then 3, 7, and 15. The rule was written so that guard rails and signs would not use up the phone. A real plate fails too, in about half its frames, because the three readings of a frame disagree; after two or three such frames in a row it waits longer than it stays in view.

So the reader was changed to say why it failed (`Attempt`: read, nearly, not yet, nothing), and three ways of going on were compared on all 25 clips at about 15 frames a second, every new record checked against its picture:

| | Records | Right | Misread | Not judged | Of the 62 readable, recorded |
|---|---|---|---|---|---|
| Wait after any failure (the app) | 31 | 28 | 0 | 3 | 17 |
| Look again at once after a near miss | 46 | 37 | 6 | 3 | 22 |
| The same, and settle only while 70% of a plate's looks were clean | 27 | 22 | 2 | 3 | 14 |

- Looking again at once finds nine more plates and six wrong numbers: `AWR1182` as `ANR1182`, `FFV3698` as `FFY3698`, `AXW3377` as `AXH3377`, an O for a 0, an M for a 1. The plates that near-miss most are the ones being misread, so the wait had been holding back misreadings as well as plates. It was not a mistake with a free fix; it is a trade, and the app's side of it is the one this project chose.
- The share rule came from that observation: `AXW3377` reads cleanly in 29% of its frames, most right plates in more than half. On the photograph test it was the best result so far (80 right and 1 wrong of 112, against 73 and 3). On the clips it lost six right plates and still let two wrong ones through. A photograph replays each plate for 75 frames; at 15 frames a second a real plate gives a dozen looks, and a share of a dozen is noise.
- A replay of the logged readings (`plate-bench readings`, then a script) through stricter voting, such as more agreeing frames or a larger lead over the runner-up, removed right and wrong records in the same proportion. Steady misreadings agree with themselves.
- The replay was also too kind by half: it followed plates at the clips' full frame rate and then thinned the readings, and reported 43 right where the real run at 15 a second gives 28. **Following a plate from frame to frame is itself worse at a low frame rate**, which a replay does not show. Only whole runs are quoted above.

What was kept: a plate still too small to read is no longer made to wait (it costs nothing to find out, and it is growing). On the 112 photographs that alone records 82 right where there were 73, with the same 2 wrong (3 wrong records of 85, 3.5%); on the 25 clips at 15 frames a second it is part of the first row above. Also kept: the reasons for failure, the share rule and the "look again at once" switch are in the code, off (`PlateConfig.minimumCleanShare`, `waitsAfterNearMisses`); and the tools (`harvest --tracks`, `why-video`, `readings` with every look, `config`).

## 18. A reader made for plates, tried beside the system's (night of 2026-12-16 to 17)

Everything in this section was run on the Mac only. The other reader is not in the app and not in this repository.

### Following plates a little more loosely

A detection continues a plate already being followed when the boxes overlap or the centres are within 0.6 plate-widths. At 15 frames a second a plate moves further between frames, starts a new track, and loses the readings it had. With 1.2 widths (`PlateConfig.trackCentreShift`), on the 25 clips at about 15 frames a second: **33 right records where there were 28**, none lost, one wrong (`46219Z3` as `4621973`, a steady misreading that now collects its five frames). Keeping an unseen plate for 0.8 s instead of 0.4 changed nothing.

### Text recognition offers no second guess

With language correction off, the system's recogniser returns one candidate for a line, so there is no runner-up to check a doubtful `W` or `0` against.

### The same crops, two readers

[fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr) is an open-source reader trained only on plates (the `cct-s-v2-global` model: 5 MB, 64 by 128 pixels in, up to ten characters out, each with a probability). Every view 100 pixels wide or more of every followed thing in the eight held-out clips was saved as the reader is shown it (`plate-bench harvest --tracks --every-look`): 4,333 views of the 62 plates read by eye.

| Per view | Right | Wrong | Nothing |
|---|---|---|---|
| System text recognition, tallest line | 43% | 27% | 29% |
| The plate reader | 82% | 17% | under 1% |
| The plate reader, when it gives every character 0.9 or more | 72% | 2% | 26% |
| Both read the same | 42% | 0.4% | 58% |

On 1,618 views of plates too blurred for a person to read, the plate reader still offers a number 1,473 times, and with 0.9 on every character 219 times. It does not know when it cannot see.

### The whole pipeline

The reader runs as a helper program beside `plate-bench` (`ExternalReader`, set by `PLATE_OTHER_READER`), either **instead** of the system's recogniser, when it is sure enough, or in **agreement**: the system's first reading counts only when the plate reader reads the same number, and the frame's second and third system readings are not taken. All 25 clips at about 15 frames a second, every record not seen before checked against its picture:

| | Records | Right | Misread | Not a plate | Not judged | Of the 62 readable |
|---|---|---|---|---|---|---|
| The app as it is | 31 | 28 | 0 | 0 | 3 | 17 |
| The app, looser following | 37 | 33 | 1 | 0 | 3 | 17 |
| Both readers agree | 38 | 36 | 0 | 0 | 2 | 20 |
| **Both readers agree, looser following** | **51** | **48** | **0** | **0** | **3** | **23** |
| Plate reader instead, 0.9 | 84 | 69 | 4 | 1 | 10 | 38 |
| Plate reader instead, 0.7 | 101 | 81 | 6 | 1 | 13 | 43 |
| Plate reader instead, 0.9, looser following | 113 | 93 | 4 | 1 | 15 | 43 |

On the 112 photographs: the app 82 right and 2 wrong; both readers agreeing 84 right and **none wrong**; the plate reader instead at 0.9, 90 right and 3 wrong; at 0.7, 99 and 3. With looser following the agreeing pair gives the same 84 and none. On the 513 plates from other countries the pair records 129 right and 2 wrong, plus something from 9 of 216 holders that carry no number (11 wrong records of 140, 7.9%); the last figure for the app alone on that set, from before several rule changes, was 103 right and 25 wrong records of 128.

- **Two readers that must agree record 48 plates where the app records 28, and still no wrong one.** They make different mistakes: the system reads `W` as `H`, the plate reader reads a Missouri `1` as `I`. Agreement between them does what three readings by one reader were meant to do, and lets more frames through.
- **The plate reader alone records three times as many plates (93) and gets about one in twenty wrong.** Its wrong records: `NM2M1G` as `NM2MIG` and `VB6K1R` as `VB6KIR` (Missouri's fixed pattern has a digit there), `DNGB33` as `DNG833`, `8MOB188` as `8MQB188`, and a street sign's block number, `2200`, that the verifier let through. More of its records could not be judged from their pictures (15) than for any other row.
- Time per frame on the Mac is unchanged (43 ms against 42) with the helper program; in the app it would be a Core ML model of 5 MB.
- The licence: the code is MIT. The weights carry no licence file; the author has answered in the project's issues that "code and weights are MIT" and may be used commercially. The training data is described only as a custom dataset and synthetic plates.

Not done: the model has not been converted to Core ML or run on the phone; the 62 readable plates are still the only count of what is missed, and they come from eight clips.

### Into the app (2026-12-17)

The reader was converted from ONNX to Core ML by way of PyTorch (`Training/third-party/convert-plate-reader.py`), unchanged otherwise: 5 MB, 81% of views right where the original gives 82%. `PlateNumberReader` runs it; `PlateConfig.secondReader = .agree` and `trackCentreShift = 1.2` are now the settings for Steady mode. Run again with the Core ML model and the app's own settings:

| | Records | Right | Wrong | Not judged | Of the 62 readable |
|---|---|---|---|---|---|
| As a helper program (above) | 51 | 48 | 0 | 3 | 23 |
| As the Core ML model in the app's pipeline | 51 | 47 | 1 | 3 | 22 |

The same 51 records but one: `XHZS43`, right before, is now `XHZ543`, both readers taking the `S` for a `5` once the crop is resized by Core Graphics instead of OpenCV. The 112 photographs give 84 right and none wrong either way. "As many as possible" mode is unchanged and does not use the reader. Without the model file the app reads each frame three times with the system's recogniser, as before.

## 19. Fewer misses: who has to agree, and how often (2026-12-17, afternoon)

On the phone the reader loads (`+reader` on the live screen), plates are recorded sooner, and with ten to twenty plates in view the rate falls to about ten frames a second. A readout of "1000 frames a second" with nothing in view was the readout's own fault (it averaged rates, not intervals) and is fixed.

Steady misses 39 of 62 readable plates because every counted frame needs the system's recogniser to read the plate too, and it reads 43% of views where PlateReader reads 82%. So: let PlateReader lead. A frame counts when PlateReader is at least 0.9 sure of every character; the plate is recorded after five such frames agree, provided the system's recogniser read the same number on at least N of them. Same 25 clips at about 15 frames a second, same 112 photographs, every new record checked against its picture.

| | Records | Right | Wrong | Not judged | Of 62 readable | Photographs: right / wrong of 112 |
|---|---|---|---|---|---|---|
| Both agree on every frame (Steady, v0.7.0) | 51 | 47 | 1 | 3 | 22 | 84 / 0 |
| PlateReader leads, N = 3 | 76 | 70 | 2 | 4 | 30 | 93 / 0 |
| PlateReader leads, N = 2 | 80 | 72 | 3 | 5 | 32 | 94 / 0 |
| **PlateReader leads, N = 1 ("As many as possible" from v0.7.1)** | 93 | 82 | 3 | 8 | 36 | 95 / 0 |
| PlateReader alone (section 18) | 113 | 93 | 5 | 15 | 43 | 90 / 3 |

- **Not for Steady.** Both leads add the same two wrong records, `8MQB188` for `8MOB188` and `NM2MIG` for Missouri's `NM2M1G`; the system's recogniser made the same mistake on two frames or more, so a second endorsement buys nothing. Three wrong in 85 judged is 3.5%, against one in 48. With N = 3 the Missouri plate goes and `8MQB188` stays: 70 right for Steady's 47, two wrong for one (2.8% of 72 judged against 2.1% of 48). In the saved picture that plate's third character could be either letter, so the second "wrong" may not be one. Left as a choice for the owner; Steady is unchanged.
- **For "As many as possible", clearly.** That mode read each region once with the system's recogniser, small plates included, and recorded 92 of the 112 photographed plates with 7 wrong. The lead records 95 with none wrong, and on the clips misses 25 of the 62 readable plates (40%) where Steady misses 39. The mode now uses it, with five agreeing frames instead of three and the same 100-pixel floor as Steady; without the model in the app it falls back to what it was.
- **The frame rate with many plates in view was not improved.** Two things were tried on the Mac: PlateReader first, with the system's recogniser called only when PlateReader is at least 0.4 (or 0.6) sure of every character; and at most four reads a frame, regions taking turns. The cap lost four right records of 47, because most regions on a road are not plates and the plates queue behind them. The floor alone lost one (`OASISPA`, a personalised plate the reader is unsure of) and the busiest clip took 65 and 70 ms a frame with and without it, run side by side: no gain to weigh against the loss. The Mac does not show the phone's slow-down (its busiest clip averages under two reads a frame), so this needs measuring on the phone, not here.

**Later the same day: Steady takes N = 3.** Shown the table, the owner chose three endorsements for Steady and "Confirmed only": 70 right records for 47 and two wrong for one, the added one being `8MQB188`, where the picture does not settle O or Q. Of the 62 readable plates in the eight unseen clips, 30 are now recorded rightly, one wrongly and 31 missed (50%, from 63%). Not run on the phone yet.

**The freeze (2026-12-18).** v0.7.2 stopped dead on the phone about two seconds into every trip. It had passed every test on the Mac and in the simulator, and was released without being run on the phone. Two guesses at the cause were wrong (the progress outline; the plate reader's blocking call). What settled it was a record the app keeps of which step is under way, read back from the phone after a freeze: six verifier requests open, none finished, nothing else moving. Agreement on every frame had asked the verifier only after the system's recogniser had read a number, so rarely for two plates at once; the lead asks it first, for every plate in view. The phone has six cores and Swift's tasks share six threads. The verifier now takes one request at a time, as do the two other models run the same way. Not explained: why six such requests at once never return; only that they do not, and that one at a time does.

Lessons: a rule that changes the order of the steps changes how many run at once, which no accuracy figure shows; nothing is released before it has run on the phone; and a stall is diagnosed from a record, not from a guess.

## 20. A north star, a bigger ruler, and what the ruler showed (night of 2026-12-18 to 19)

**The north star.** From now on one number leads: of the plates a person could read in real driving footage, how many the app records correctly. Each mode has a red line for wrong records, 2% for Steady and "Confirmed only", 10% for "As many as possible". They are kept on the [scoreboard](../SCOREBOARD.md).

**The ruler.** Until tonight the answer sheet covered the eight held-out clips: 62 readable plates, twenty of them from one clip, one plate worth 1.6 points. The other seventeen clips now have one too, made the same way ([data.md](../models/data.md)): 846 followed things looked at, 72 readable plates. On all 134:

| As the app is (v0.7.3), 15 frames a second | Readable | Recorded right | Misread | Missed | Wrong among judged records |
|---|---|---|---|---|---|
| Steady, the eight held-out clips | 62 | 30 (48%) | 1 | 31 | 1 of 39 |
| Steady, the seventeen tuning clips | 72 | 27 (38%) | 1 | 44 | 1 of 33 |
| **Steady, all 25** | 134 | **57 (43%)** | 2 | 75 | 2 of 72 (2.8%) |
| **"As many as possible", all 25** | 134 | **68 (51%)** | 2 | 64 | 3 of 86 (3.5%) |

So the figure quoted yesterday, 48%, was the kinder half. The seventeen clips are harder: more plates that are large for under a second.

### Why plates are missed

Every look at every plate was logged with what each reader made of it (`plate-bench run --trace`), in Steady mode, and each of the 77 plates not recorded was traced through its looks.

| What happened to a missed plate | Plates |
|---|---|
| It was 100 pixels wide or more in fewer than 8 of the frames read | 25 |
| The plate reader read it right and surely five times or more; the system's recogniser did not agree three times | 21 |
| It was wide enough for 8 frames or more and was looked at in fewer than half of them, having been made to wait after a look that failed | 14 |
| The plate reader read some other number most of the time | 10 |
| Read right five times or more, never surely enough | 3 |
| The right readings were split between two tracks, or no track ever read near it | 4 |

- **The system's recogniser is not a second opinion on half the plates; it is silence.** Of 545 looks where the plate reader was sure, the system's recogniser endorsed 77, read another number on 79, offered something that did not pass for a number on 115, and offered nothing at all on 274. One Texas plate was read rightly and surely by the plate reader in 54 frames while the system's recogniser saw no text in any of them. Its first five offers were logged as well: the right number is almost never among the later ones, so counting those as agreement would gain nothing.
- **Showing it the plate with room around it helps a little.** General text recognition does better with a margin; the plate reader wants none. With 12% added on every side, at 400 pixels high, two clips went from 8 of their 31 readable plates to 11, and the one misread they had (`XHZ543`) came right. With 25% it did no better.
- **Most of the rest is time.** A third of the missed plates are readable for well under a second.

### What others do

A search of published work on reading plates in video ([Laroca et al. 2018](https://arxiv.org/abs/1802.09567), [Laroca et al. 2019](https://arxiv.org/abs/1909.01754), a 2025 comparison of ways to fuse five frames, the 2026 low-resolution competition) says the same thing in several ways: vote position by position over the frames of one vehicle, which this app's voter already does; the best entries add the readers' probabilities over the frames instead of counting whole readings; and fixed letter-or-digit patterns are used to settle `B` against `8` only where the layout is fixed, which American plates as a whole are not. Nobody publishes a rule for deciding when a track's reading may be trusted at a stated error rate; that has to be measured on one's own footage. fast-plate-ocr has no larger model than the one in the app. No openly licensed dash-camera footage of American plates with their numbers was found; the nearest thing is 222 still photographs in the OpenALPR benchmark (AGPL).

### Trials

Every row is a whole run of the pipeline over the 25 clips, each new record judged against its picture. The plan was to choose on the seventeen tuning clips and confirm on the eight held out. That is not what happened: every run was scored on all 25 and the choices were made looking at both columns. The held-out column is given so that it can be seen to move the same way, and it does, but nothing here has been confirmed on footage that was not looked at. Some thirty settings were run; the ones kept are the best of them on these clips, and will do less well on others.

| Steady and "Confirmed only" | Recorded right, of 134 | Of the 62 held out | Wrong among judged records | Kept? |
|---|---|---|---|---|
| As the app is (v0.7.3) | 57 (43%) | 30 | 2 of 72 (2.8%) | |
| + the system's recogniser sees the plate with room around it; twelve readings that all say the same settle a plate without its endorsements | 67 (50%) | 40 | 2 of 81 (2.5%) | yes |
| + four agreeing frames instead of five | **71 (53%)** | 41 | 2 of 88 (2.3%) | **yes** |
| + three agreeing frames | 71 | 41 | 3 of 90 (3.3%) | no: one more wrong, nothing gained |
| + a failed look waits at most two frames instead of fifteen | 68 of 132 | 41 | 3 of 83 (3.6%) | no: one plate for one wrong record, and a third more time per frame |
| + plates read from 80 pixels wide instead of 100 | 70 | 40 | 3 of 93 (3.2%) | no |
| + the system's recogniser asked every fourth look after four failures running | 67 | 40 | 2 of 81 | no: the same records, 8% fewer calls |
| + a number that is all digits or holds an I, O or Q needs the endorsements (below) | 71 (53%) | 41 | 2 of 88 (2.3%) | yes: nothing lost at 15 frames a second, and it holds the line where frames are plentiful |
| + eight readings that all say the same instead of twelve (chosen as the phone runs, below) | **76 (57%)** | 44 | 2 of 93 (2.2%) | **yes** |

| "As many as possible" | Recorded right, of 134 | Of the 62 held out | Wrong among judged records | Kept? |
|---|---|---|---|---|
| As the app is (v0.7.3): five frames, the system's recogniser agreeing once | 68 (51%) | 36 | 3 of 86 (3.5%) | |
| No endorsement asked for | 79 (59%) | 43 | 5 of 103 (4.9%) | |
| + three agreeing frames | 88 (66%) | 45 | 7 of 131 (5.3%) | |
| + doubtful numbers need one endorsement | **88 (66%)** | 45 | 5 of 129 (3.9%) | **yes** |
| + the system's recogniser not asked where no endorsement is needed | 88 (66%) | 45 | 5 of 129 | yes: the same records, a third fewer calls to the slowest step |
| + plates read from 80 pixels wide instead of 100 (chosen as the phone runs, below) | **91 (68%)** | 47 | 8 of 151 (5.3%) | **yes** |

The photographs agree: of 112 North American plates Steady now records 100 rightly and one wrongly, where it recorded 93 and none; "As many as possible" 99 and one, where it recorded 95 and none. The wrong one is the same in both, a personalised plate, `GO2HAL`, recorded with a zero.

**Doubtful numbers.** Replayed at 30 frames a second the twelve-in-a-row rule is met twice as easily, and the wrong records it lets in are of two kinds: numbers with an `I`, `O` or `Q` in them (`NM2MIG` and `RJIP7Z` for Missouri's `NM2M1G` and `RJ1P7Z`, `8MQB188`), and numbers that are all digits and not plates at all (`2200` from a sign, `7572020` from a telephone number on a wall). Numbers of those two kinds were 8 right records and 5 wrong; every other number, 123 right and 4 wrong. So they are believed only with the system's recogniser behind them: three endorsements in Steady, one in "As many as possible". The rule was written after looking at both halves of the clips, so nothing here confirms it; the next footage will.

**Adding up probabilities, looked at and not built.** The best published systems add the reader's probabilities over a vehicle's frames instead of counting whole readings. To see what that would be worth here, every plate was read on every frame without ever being settled, as the phone runs in traffic, with the plate reader's ten slots of probabilities logged (`cfg/n-never.json`, `out/sim-pool.py`), and the looks were replayed through both ways of deciding:

| Replay of the same looks, 134 plates | Recorded right | Wrong among judged records |
|---|---|---|
| Three frames the reader is sure of, as "As many as possible" does now | 84 | 5 of 102 |
| Probabilities added over three frames or more, every slot's winner ahead by a factor of 20 a frame | 85 | 3 of 101, and 3 nobody has judged |
| The same, ahead by a factor of 7 | 87 | 6 of 108, and 12 not judged |

One more plate and two fewer wrong records at the strict setting, in a replay, and replays have flattered rules twice before. It is not built. The reason it gains so little is probably that this reader is rarely half-sure: its frames are mostly either sure and right, or unsure and wrong.

### The bench is kinder than the phone

Two differences between the test bench and the phone had been sitting in plain sight. The bench reads fifteen frames a second and runs the detector on every one, over the whole picture; the phone, with ten plates in view, manages about ten frames a second, runs the detector on every other, and searches the lower three quarters. The same settings replayed at different rates:

| Steady, new rules, all 25 clips | Recorded right, of 134 | Wrong among judged records | Detector runs a frame |
|---|---|---|---|
| 30 frames a second, detector on every frame | 89 (66%) | 7 of 135 (5.2%; before the doubtful-number rule) | |
| 15 frames a second, detector on every frame (the bench until now) | 71 (53%) | 2 of 88 | 8.9 |
| 10 frames a second, detector on every frame | 54 (40%) | 2 of 59 | |
| 10 frames a second, detector on every other frame, the app's part of the picture: **as the phone runs with plates all round it** | **32 (24%)** | 1 of 35 | 4.2 |
| The same, as the app was (v0.7.3 rules) | 32 (24%) | 2 of 36 | 4.2 |

Two things in that table matter more than everything in the trials above. Sixteen points lie between ten frames a second and fifteen, and thirteen more between fifteen and thirty. And the new rules, worth ten points on the bench, are worth nothing as the phone runs in traffic: when frames are that scarce, a plate is gone before any rule can be met.

**Running the detector on every other frame was the expensive saving.** It was introduced in v0.6 to buy frame rate. On the frames in between, the detector repeated its last answer, so a plate was read inside the box it had a frame ago, a fifth of a second earlier at ten frames a second. A car alongside has moved out of that box. Following the plates already known on those frames as well, which is one or two small looks of the detector where the full search is eight, changes the picture:

| 10 frames a second, the app's part of the picture | Recorded right, of 134 | Detector runs a frame |
|---|---|---|
| Detector on every other frame, last answer repeated in between (the app until v0.7.3) | 32 (24%) | 4.2 |
| The same with a budget of five looks instead of eight | 33 (25%) | 3.2 |
| **Known plates followed in between** | **56 (42%)** | 5.4 |
| **Known plates followed in between, budget of five (the app from now)** | **56 (42%)** | 4.3 |

The last row costs the detector what it cost before and records three plates for every two. It is in the app, and it has not yet run on the phone. Running the full search on every third or fourth frame instead, with the following in between, saves a fifth to a third of the detector's runs and moved the count by two or three plates either way (58 and 54 for Steady's 56; 74 for the other mode's 78); it stays at every other frame until the phone says what a run costs.

**Choosing as the phone runs.** With the detector settled, the last two choices were made at ten frames a second instead of on the bench, and checked at nineteen, which is about what the phone manages on an emptier road:

| As the phone runs, 134 plates | 10 frames a second | 19 frames a second |
|---|---|---|
| Steady, twelve alike | 56 (42%), 2 wrong of 62 | 77 (57%), 4 wrong of 98 |
| **Steady, eight alike** | **62 (46%)**, 2 wrong of 68 | **80 (60%)**, 4 wrong of 102 |
| "As many as possible", read from 100 pixels | 78 (58%), 4 wrong of 92 | |
| **"As many as possible", read from 80 pixels** | **83 (62%)**, 5 wrong of 113 | |
| "As many as possible", the reader believed at 0.8 instead of 0.9 | 81, 7 wrong of 101 | not kept |
| Steady, eight alike, read from 80 pixels | 68 (51%), 1 wrong of 77 | 83 (62%), 5 wrong of 116 |
| Steady, eight alike, read from 90 pixels | 65 (49%), 1 wrong of 71 | 83 (62%), 4 wrong of 110 |

Reading from 80 pixels in Steady too is the nearest thing to a free gain left on the table: six more plates and one wrong record fewer at ten frames a second. At nineteen it is three more plates and one more wrong record, a small plate misread (`770MHV`), and Steady is the mode that promises a list to be trusted; "As many as possible" already reads from 80. From 90 pixels it is three more plates at either rate and no more wrong records; on the bench, one more plate and one more wrong record (3 in 98), and on the photographs 98 right for 100. Both are left out until footage from the phone can say which of these conditions the phone is nearest to. They are the first thing to try then.

Twelve frames at ten a second is more than a second, longer than a third of the missed plates are readable for. A replay of logged looks (`out/sim-steady.py`) had put eight at 54 plates to twelve's 40 with the same one wrong record, and six at 58 with two; the real runs gave eight a smaller gain, as replays do, and the same wrong records.

**Steady is not under its red line.** Two wrong records in 93 on the bench is 2.2%; as the phone runs it is 2 in 68 and 4 in 102. The four are `8MQB188` (the plate says `8MOB188` or that; the picture does not settle it for a person), `DNG833` (`DNGB33` or that, likewise), `BEOG8N` for Missouri's `BE0G8N`, and `1424788`, digits on the side of a truck that the system's recogniser endorsed three times. Both readers agree on all four. No rule about agreement will remove them; knowing the state would remove one.

**Frame rate is recall.** This is now the largest single thing between the app and its north star, and it can only be measured on the phone.

The settings measured are the settings shipped: `plate-bench config` and `plate-bench config --most` print what the app uses, and they were compared key by key with the files the runs used. One difference remains between the bench and the app that is not in those files: the bench keeps detector marks from a confidence of 0.3, the app from 0.35.

### What is still missed

The two modes as they now stand were run once more as the phone runs in traffic, traced, and every plate still not recorded was followed through its looks (`out/why-final.py`).

| What happened to a plate still missed | Steady (72 of 134) | "As many as possible" (51 of 134) |
|---|---|---|
| Large enough to read in no more frames than the mode needs | 31 | 10 |
| The plate reader read some other number most of the time | 12 | 20 |
| Read right and surely often enough, and still not settled: no endorsements and no run of eight | 10 | 1 |
| Read right often enough, the reader never sure | 3 | 7 |
| Made to wait after a failed look for most of its time in view | 5 | 6 |
| Right readings split between two tracks | 3 | 4 |
| Never marked, never read as anything like its number, or hardly read at all | 8 | 3 |

The two modes now have different problems. Steady's is still time: nearly half of what it misses is large enough to read (100 pixels) in four frames or fewer at ten frames a second. "As many as possible" reads from 80 pixels and needs three frames, and what it misses most is plates the reader gets wrong more often than right. For that mode the next gain is a better reader, not a looser rule.

## 21. Next

In order.

1. **Run the new build on the phone.** Nothing in section 20 has. One trip gives the app's own timings (`steps.txt`): whether following between searches costs what the bench says, and what the roomier crop costs the system's recogniser.
2. **Ten minutes filmed with the phone**, 1x and 2x, read by eye into an answer sheet. Every "as the phone runs" figure is a replay of somebody else's dash camera on a Mac.
3. **Frame rate.** Ten frames a second records 40% of readable plates, fifteen 53%, thirty 66%. The detector's runs and the system's recogniser are nearly all of each frame.
4. **Fewer frames for Steady where the readers agree with themselves**, measured as the phone runs, not on the bench (section 20).
5. **A better plate reader for soft and small views.** Twenty of the 51 plates "As many as possible" still misses are read as some other number most of the time. The model in the app is the largest of its family and was not trained on road footage; its training code is open.
6. **The state before the number.** Missouri's pattern would settle `NM2MIG`, `VB6KIR` and `RJIP7Z`; nothing settles `8MQB188` but a sharper picture.

Older notes, still open:

- The verifier has now seen seventeen clips. Fresh footage, from other cities and above all from the phone, is the test that counts; each new batch can be harvested and sorted the same way. A plate frame's lettering (`CCBONO`) and a fleet number on a van still pass.
- (Done in section 19, with one endorsement.) **The plate reader alone, for "As many as possible".** Twice as many plates again, one record in twenty wrong, and the wrong ones cluster where a state's pattern fixes letter or digit. Try the reader alone with that check, in the relaxed mode.
- (Done: it loads.) **Check the reader on the phone**: that it loads (the live screen shows `+reader`), and what it costs per frame.
- **Following plates at the phone's frame rate.** The same clips give 24 of 62 plates at their full rate and 17 at 15 a second, and several limits are counted in frames, not seconds (a followed region is forgotten after 3 frames, the whole frame is glanced at every 3). Whether those cost plates at 15 to 19 a second has not been measured. Also: where the 41 ms to find and 50 ms to read go, and whether the three readings of a frame can be spread differently.
- The steady misreadings (W as H, N or K; V as Y; D as O; O as 0) are now the only wrong records on the clips and the reason plates cannot be read more eagerly. Text recognition offers several candidates for a line; whether the right one is among them when the first is wrong has not been looked at.
- Misreadings that agreement between frames does not catch: W as K or H on Texas and Wisconsin plates, O for 0 where the state's pattern would settle it (Missouri `AA0 A0A`, California `0AAA000`), the edge of a recess read as a leading letter.
- A picture in the middle of a plate (a tree, a snake, a star) is read as a character. Three examples in 112 plates.
- A plate half hidden and never seen whole is still recorded as the shorter number.
- More North American plates on vehicles: 112 is still few.
- Real-device road test (`docs/testing/road-test-checklist.md`), and 4K driving videos with the 2× lens. Whether 100 pixels is the right width for the phone's own camera can only be settled there.
- Still open from section 12: the character reader, and road photographs per state for the looks model.
