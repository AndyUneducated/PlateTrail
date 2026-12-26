# The reader and its rules

*Card revision 6 · 2026-12-26 · describes the code after app 0.9.2 (not released)*

**Job.** Turn a marked region into a plate number, and decide when a number has been seen well enough to go into the trip's list.

**Where the settings are.** One place, `SessionProfile`, for the app and the bench alike; `plate-bench profile steady` prints them. What happens to a followed plate on each frame is one piece of code too, `PlateFollowing`.

**What it is.** Not a model of ours. The characters are read by the system's text recognition (Vision, accurate level, no language correction). Around it sit rules written for this app, and those rules decide most of what is recorded, missed and recorded wrongly.

## The steps, in order

1. **Shape and size.** The box must be between 1.05 and 3.0 times as wide as tall, and in Steady mode at least 100 pixels wide.
2. **Flatten.** The plate's four corners are found and the plate is straightened before reading.
3. **First reading.** The tallest line of text must fill enough of the crop and pass for a plate number: 2 to 8 letters and digits, not four digits that make a recent year (a sticker), not a word of the road (`EXIT 12`, `CAUTION`, `22ND`). A plate of letters only or digits only is as good as any other: apart from those two lists, what a plate says is no reason to refuse it. (Until 2026-12-25 the least was four characters, which shut out personal plates of two and three.)
4. **Verifier.** See [verifier.md](verifier.md).
5. **A second reader.** The [plate reader](plate-reader.md) reads the same crop, and its reading is the one that counts when it is sure of every character. The system's recogniser is then shown the plate with room around it and asked whether it reads the same; a reading it agrees with is *endorsed*. Without the plate-reader model the frame is instead read three times by the system's recogniser, and all three must agree.
6. **Agreement between frames.** Steady: four readings of the same plate, each character agreed by four in five, settle it once three of them are endorsed, or once eight readings in the window say exactly the same and nearly nothing else was read. "As many as possible": three readings, no endorsement, and plates are read from 80 pixels wide. In both, a *doubtful* number (all digits, or with an I, O or Q) needs its endorsements whatever else: three in Steady, one in "As many as possible".
7. **Joining.** A number that is one end of another number recorded within twenty seconds is taken for the same plate, half hidden. That includes ends of two characters.
8. **Pictures.** A plate that leaves without a number is read from its kept pictures; two must agree. See the [changelog](CHANGELOG.md), 2026-12-20.

## How good it is

*Figures of 2026-12-19. The present ones, measured with the app's exact settings, are on the [scoreboard](../SCOREBOARD.md).*

| Test | Recorded right | Recorded wrong | Missed |
|---|---|---|---|
| 134 readable plates in 25 driving clips, bench, Steady | 76 | 1 misread; 2 of 93 judged records wrong | 57 |
| The same, "As many as possible" | 91 | 5 misread; 8 of 151 | 38 |
| The same replayed as the phone runs in traffic, Steady | 62 | 2 of 68 | 71 |
| The same replayed as the phone runs in traffic, "As many as possible" | 83 | 5 of 113 | 48 |
| 112 North American plates in photographs, Steady | 100 | 1 | 11 |
| The same, "As many as possible" | 99 | 1 | 12 |

## Where plates are lost now (25 clips, Steady as released in v0.7.3, 77 plates not recorded)

Every look at every plate was logged with what each reader made of it (`plate-bench run --trace`).

| What happened | Plates |
|---|---|
| 100 pixels wide or more in fewer than 8 of the frames read | 25 |
| Read right and surely five times or more; the system's recogniser did not agree three times | 21 |
| Wide enough for 8 frames or more, looked at in fewer than half: made to wait after a failed look | 14 |
| The plate reader read some other number most of the time | 10 |
| Read right five times or more, never surely enough | 3 |
| Right readings split between two tracks, or never read at all | 4 |

The second row is what the eight-alike rule and the roomier crop are for; the first is frame rate, and four agreeing frames instead of five.

## Where plates were lost before the second reader (eight clips, every frame, 38 plates missed; kept for the record)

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

- **Asked how often the second reader answers, not only how often it is right.** The system's recogniser endorsed 77 of 545 looks on which the plate reader was sure, read another number on 79, and on 274 offered nothing. A rule that waits for its agreement waits for ever on the plates it cannot see. Its later offers for a line were logged too and are no use: the right number is almost never among them.
- **The numbers most often wrong can be named.** All digits (a sign, a telephone number) and anything with an I, O or Q: 8 right records and 5 wrong at thirty frames a second, where every other number gave 123 and 4. They now need the second opinion whatever else. The rule was written after seeing all 25 clips, so it has not been confirmed on anything.
- **Most of what was tried to win plates back did not pay**: a shorter wait after a failed look, reading from 80 pixels, three agreeing frames in Steady. Each bought one to three plates for one wrong record. They are in the [changelog](CHANGELOG.md) so that they are not tried again by accident.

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
