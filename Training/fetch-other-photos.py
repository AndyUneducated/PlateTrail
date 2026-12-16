#!/usr/bin/env python3
"""Fetches Open Images photographs that have lettering in them and no vehicle, for teaching the plate verifier
what is not a plate: posters, signs, shop fronts, book covers, team shirts, boats.

Whatever the detector marks in these, and whatever lettering in them reads as a plate number, is not a plate.
Photographs with any vehicle are left out: an unlabelled plate would be taught as "not a plate".

Open Images annotations are (c) Google LLC, CC BY 4.0; the images are listed as CC BY 2.0.
Nothing downloaded here is committed: everything goes under TestData/private/oi/img/other-*/.

Needs TestData/private/oi/{val,test}-bbox.csv and classes.csv (see prepare-openimages.py for where they come from).
Validation photographs, and test photographs whose id starts 0-7, are for training; the rest of the test ones
are held back for scoring.
"""
import collections, csv, os, subprocess

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "TestData", "private", "oi"))
LETTERED = ["Poster", "Billboard", "Traffic sign", "Stop sign", "Convenience store", "Office building", "Street light",
            "Box", "Book", "Shelf", "Bottle", "Tin can", "Train", "Boat", "Whiteboard", "Scoreboard", "Football helmet",
            "Sports uniform", "Bicycle", "Tent", "Traffic light", "Parking meter", "Mobile phone", "Computer keyboard",
            "Calculator", "Clock", "Digital clock", "Envelope"]
PLENTIFUL = {"Building": 1500}  # a sample of these is enough
VEHICLES = ["Car", "Bus", "Truck", "Van", "Taxi", "Motorcycle", "Vehicle", "Land vehicle", "Ambulance", "Limousine",
            "Golf cart", "Vehicle registration plate"]


def chosen(split):
    code = {name: identifier for identifier, name in csv.reader(open(os.path.join(ROOT, "classes.csv")))}
    labels = collections.defaultdict(set)
    for row in csv.reader(open(os.path.join(ROOT, f"{split}-bbox.csv"))):
        labels[row[0]].add(row[2])
    vehicles = {code[name] for name in VEHICLES if name in code}
    clear = {image: found for image, found in labels.items() if not found & vehicles}
    picked = {image for image, found in clear.items() if found & {code[name] for name in LETTERED if name in code}}
    for name, limit in PLENTIFUL.items():
        picked |= set(sorted(image for image, found in clear.items() if code[name] in found)[:limit])
    return sorted(picked)


def fetch(split, ids, folder):
    directory = os.path.join(ROOT, "img", folder)
    os.makedirs(directory, exist_ok=True)
    missing = [i for i in ids if not os.path.exists(os.path.join(directory, i + ".jpg"))]
    command = ["xargs", "-P", "16", "-S", "4096", "-I{}", "sh", "-c",
               f"curl -sL --max-time 60 -o '{directory}/{{}}.jpg' https://open-images-dataset.s3.amazonaws.com/{split}/{{}}.jpg"]
    subprocess.run(command, input="\n".join(missing).encode(), check=False)
    print(folder, len(os.listdir(directory)))


if __name__ == "__main__":
    test = chosen("test")
    fetch("validation", chosen("val"), "other-train")
    fetch("test", [i for i in test if i[0] in "01234567"], "other-train")
    fetch("test", [i for i in test if i[0] not in "01234567"], "other-test")
