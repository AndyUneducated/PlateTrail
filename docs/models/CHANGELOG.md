# Model and rule changelog

Newest first. One line per change to a model or to a rule that decides what is recorded. App releases are on GitHub; the number in brackets is the first release that carries the change.

## 2026-12-19
Not released: these are in the code and wait for a run on the phone.
- First run on the phone (Steady, 137 frames in traffic): no stall, and about 6 frames a second where v0.7.3 managed 10. Finding plates took 86 ms a frame for 48: 6.9 detector runs a frame where the replays had said 4.3. Each call to the system's recogniser took 80 ms for 53, with the roomier picture at 400 pixels high. Two changes for it, both checked as the phone runs: that picture is 300 pixels high (64 of 134 recorded for 62), and on the frames between full searches only the four largest known plates are followed (65 for 64; two loses eight).
- The app keeps a debug log with each trip when asked (Settings, About): one line per frame, one per look at a plate, and where the time went. Text only, kept with the trip, deleted with it.
- Measurement: answer sheets for all 25 clips, 134 plates a person can read where there were 62. Steady as released records 43% of them, "As many as possible" 51%. The [scoreboard](../SCOREBOARD.md) now leads.
- Detector: on the frames between its full searches it still follows the plates it knows, with a budget of five looks a frame instead of eight. Replayed as the phone runs in traffic (ten frames a second), 56 of the 134 recorded where there were 32, for the same number of detector runs.
- Steady and "Confirmed only": the system's recogniser is shown the plate with 12% of room on every side; four agreeing frames settle a plate instead of five; eight readings that all say the same settle a plate that never gets its three endorsements; a doubtful number (all digits, or with an I, O or Q) settles only with the endorsements. 76 of 134 for 57, 2 wrong records in 93 for 2 in 72. As the phone runs in traffic, with the detector's change: 62 for 32.
- "As many as possible": three agreeing frames, no endorsement asked for except one for a doubtful number, the system's recogniser not asked where none is needed, and plates read from 80 pixels wide. 91 of 134 for 68, 8 wrong records in 151 (5.3%) for 3 in 86. As the phone runs in traffic: 83 for 32, 5 wrong records in 113. A third fewer calls to the system's recogniser.
- Tried and held back for Steady: reading from 80 or 90 pixels. As the phone runs, three to six more plates and no more wrong records at ten frames a second; at nineteen, and on the bench, a wrong record more for 80 and for 90 on the bench.
- Tried and not adopted: the detector's full search on every third or fourth frame (a fifth to a third fewer runs, two or three plates either way); for "As many as possible", believing the reader at 0.8 (three plates, three wrong records).
- Looked at in a replay and not built: adding the plate reader's probabilities over a plate's frames instead of counting whole readings. One more plate in 84, two fewer wrong records.
- Tried and not adopted for Steady: three agreeing frames (one more wrong record, nothing gained); a wait of at most two frames after a failed look (one plate, one wrong record, a third more time); reading from 80 pixels (three plates, one wrong record); asking the system's recogniser less after four failures running (same records, 8% fewer calls); counting its second to fifth offers as agreement (the right number is almost never among them).

## 2026-12-18
- Fix: v0.7.2 froze on the phone two seconds into a trip. With the reader leading, the verifier is asked first, for every plate in view at once; six requests at once (the phone has six cores) never came back. The verifier now takes one request at a time. Found from a record the app writes of which step is under way; the same record now gives time per step. [v0.7.3]

## 2026-12-17
- Steady and "Confirmed only": PlateReader leads here too, with three of the five frames read the same by the system's recogniser. 25 clips: 70 right records, 2 wrong, 4 not judged (47, 1, 3 with agreement on every frame). 112 photographs: 93 right, none wrong (84). Chosen by the owner knowing it adds one wrong record, `8MQB188`, on a plate whose picture does not settle O or Q. [v0.7.2]
- "As many as possible" mode: PlateReader leads (0.9 on every character), five frames agree, the system's recogniser has read the same number at least once; plates under 100 pixels are no longer read. 25 clips: 82 right records, 3 wrong, 8 not judged (Steady: 47, 1, 3). 112 photographs: 95 right, none wrong (92 and 7 before). [v0.7.1]
- Tried and not adopted for Steady: the same lead with one or two endorsements. Two more wrong records either way.
- Tried and not adopted: PlateReader first, the system's recogniser only when it is 0.4 sure (one right record lost, no time gained on the Mac); at most four reads a frame, taken in turn (four lost).
- PlateReader (fast-plate-ocr `cct-s-v2-global`, converted to Core ML) is in the app. Steady mode counts a frame when it and the system's recogniser read the same number, in place of three readings by the system's. [v0.7.0]
- Rule: a detection continues a followed plate within 1.2 plate-widths instead of 0.6. [v0.7.0] Together on 25 clips: 47 right records and 1 wrong, where there were 28 and 0; on 112 photographs 84 and 0, where there were 82 and 2.
- Tried on the bench, not in the app: an open-source plate reader (fast-plate-ocr) beside the system's. Both agreeing, with plates followed more loosely: 48 right records for 28 on 25 clips, none wrong. Alone: 93 right, 5 wrong.
- Tried on the bench, not adopted yet: a detection continues a followed plate within 1.2 plate-widths instead of 0.6. 33 right for 28, one wrong.
- App: a "Short exposure" setting caps exposure at 1/500 s. Off by default; not yet tried on a phone.

## 2026-12-16
- Rule: a plate still too small to read is no longer made to wait before the next look. [v0.6.2]
- Rule tried and not adopted: looking again at once after a frame whose readings disagree. 37 right records for 28 on 25 clips, and 6 wrong for none.
- Rule tried and not adopted: settling a plate only while 70% of its looks were clean. Best result on photographs, worse than the app on clips.
- Measurement: every clip is read at about 15 frames a second from now on. Earlier clip figures mixed 12 to 30.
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
