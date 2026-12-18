# The reader and its rules

*Card revision 4 · 2026-12-17 · describes app v0.7.0*

**Job.** Turn a marked region into a plate number, and decide when a number has been seen well enough to go into the trip's list.

**What it is.** Not a model of ours. The characters are read by the system's text recognition (Vision, accurate level, no language correction). Around it sit rules written for this app, and those rules decide most of what is recorded, missed and recorded wrongly.

## The steps, in order

1. **Shape and size.** The box must be between 1.05 and 3.0 times as wide as tall, and in Steady mode at least 100 pixels wide.
2. **Flatten.** The plate's four corners are found and the plate is straightened before reading.
3. **First reading.** The tallest line of text must fill enough of the crop and pass for a plate number: 4 to 8 letters and digits, not a year, not a word of the road (`EXIT 12`, `CAUTION`, `22ND`).
4. **Verifier.** See [verifier.md](verifier.md).
5. **A second reader.** The [plate reader](plate-reader.md) reads the same crop, and its reading is the one that counts when it is sure of every character; whether the system's recogniser read the same is noted. Until v0.7.0, and still when that model is missing, the frame was instead read twice more by the system's recogniser from a wider and a narrower crop, and all three had to agree.
6. **Agreement between frames.** Five readings of the same plate, each character agreed by four in five, settle it, provided the system's recogniser read the same number on three of them (one in "As many as possible" mode).
7. **Joining.** A number that is one end of another number recorded within twenty seconds is taken for the same plate, half hidden.

## How good it is

| Test | Recorded right | Recorded wrong | Missed |
|---|---|---|---|
| 112 North American plates in photographs, Steady | 93 | 0 | 19 |
| The same, "As many as possible" (before verifier v3) | 92 | 7 | 13 |
| 62 readable plates in eight unseen driving clips, about 15 frames a second | 30 | 1 | 31 |

## Where plates were lost before the second reader (eight clips, every frame, 38 plates missed)

Each missed plate was followed frame by frame (`plate-bench why-video`).

| What happened | Plates |
|---|---|
| Read right in five or more frames and still not recorded | 12 |
| Text recognition never produced anything like the number, in any frame. Eleven of these are in one soft 1080p clip | 12 |
| Read right in one to four frames | 9 |
| The three readings of a frame never agreed | 3 |
| Read, always as the same wrong number | 1 |
| Never accepted as a number | 1 |

Two further plates were recorded, wrongly: `AXW3377` as `AXH3377` and `JOY326` as `FJOY326`.

Of all frames in which a missed plate was 100 pixels wide or more and its text was seen: 529 were dropped because the three readings disagreed, 352 because the text did not pass for a number, 21 by the verifier, 147 gave a wrong number and 144 the right one.

## Mistakes and lessons

- **A rule that looked like a bug was a trade.** A region that fails to read is made to wait 1, 3, 7, then 15 frames before the next look, so that guard rails and signs do not use up the phone. A real plate fails half its frames (the three readings disagree), so it waits too, sometimes for longer than it stays in view: twelve plates read right five times and more were lost this way. Looking again at once recorded 37 plates where there had been 28, and 6 wrong numbers where there had been none. The plates that disagree with themselves most are the ones being misread, and the wait had been holding those back as well. The wait stays.
- **A rule that worked on photographs failed on the road.** "Settle only while 70% of a plate's looks were clean" gave the best photograph result so far (80 right, 1 wrong of 112) and lost six right plates on the clips while letting two wrong ones through. A photograph test replays each plate for 75 frames; a real plate at the phone's frame rate gives a dozen.
- **Replaying logged readings is not running the app.** Two rules were chosen on a replay and both did worse in a real run. The replay followed plates at the clips' full frame rate; the app at 15 frames a second loses track of them more often.
- **Clips at different frame rates were being compared as if they were the same.** "Every second frame" meant 12 a second for one clip and 30 for another. Every clip is now read at about 15.
- **Agreement between frames does not catch a consistent mistake.** `AXW3377` was read as `AXH3377` in 45 frames and right in 7. W becomes H, N or K; O and 0 are one shape; a picture in the middle of a plate is read as a letter; the edge of a recess becomes a leading `F`. More frames make these more certain, not less.
- **The 2% target was set against photographs.** On photographs about 4% of records are wrong. That number says little about a road: the first driving clips showed a kind of wrong record (signs) that photographs do not contain, and a miss rate twice as high.
- **Frame rate matters, and not only for the reader.** The eight test clips give 24 right records at their full rate and 17 at 15 frames a second, with two wrong records at the full rate and none at 15.
- Rules were loosened or dropped only when a test showed the cost: starting at 90 pixels instead of 100 added one right record and one wrong one, and was not adopted.

## A reader made for plates, tried on the bench

An open-source reader trained only on plates (fast-plate-ocr, 5 MB) was first run on the same crops and in the same pipeline on the Mac only, as a helper program. The agreeing combination is in the app since v0.7.0; its own page is [plate-reader.md](plate-reader.md).

| 25 clips at about 15 frames a second | Records | Right | Wrong or not a plate | Not judged |
|---|---|---|---|---|
| The app | 31 | 28 | 0 | 3 |
| Both readers must agree, plates followed more loosely | 51 | 48 | 0 | 3 |
| The plate reader alone (0.9), followed more loosely | 113 | 93 | 5 | 15 |

Per view of a plate it is right 82% of the time where the system's recogniser is right 43%. It also offers a number for nearly every plate too blurred for a person to read, which is why alone it gets about one record in twenty wrong. The two readers make different mistakes, so requiring them to agree keeps wrong records at none while recording 70% more plates. Details and licence: section 18 of the [measurement report](../reports/2026-12-m0-feasibility.md).

## Limits and what would improve it

- The system's recogniser cannot be retrained. What can change is what it is shown (sharper, larger crops), how often (frame rate), and what is done with its answers.
- Step 5 drops three readable frames in five. Whether two agreeing readings out of three would do, at what cost in wrong records, has not been measured.
- Several limits in following a plate are counted in frames (forgotten after 3 unseen frames, whole-frame glance every 3). At 15 to 19 frames a second those are longer gaps than at 30, and plates are lost between looks. Not yet measured.
- Text recognition returns several candidates for a line. Whether the right number is among them when the first is a steady misreading has not been looked at.
- A plate's state fixes its pattern (California `0AAA000`, Missouri `AA0 A0A`), which would settle O against 0. Not done.
- Soft or low-resolution footage is simply not read. Whether the phone's 2x lens at 4K gives crops the recogniser can read has not been measured: nothing here was filmed with the phone.
- A second, independent reader would catch the consistent mistakes. The one that was trained is not good enough ([experimental.md](experimental.md)).
