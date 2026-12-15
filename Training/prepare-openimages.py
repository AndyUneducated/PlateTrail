#!/usr/bin/env python3
"""Builds a Create ML object-detection dataset of vehicle registration plates from Open Images.

Open Images annotations are (c) Google LLC, CC BY 4.0; the images are listed as CC BY 2.0.
Nothing downloaded here is committed: everything goes under TestData/private/oi/.

usage: prepare-openimages.py [--max-train N]
"""
import collections, csv, json, os, subprocess, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "TestData", "private", "oi")
PLATE = "/m/01jfm_"
BASE = "https://storage.googleapis.com/openimages"
SOURCES = {
    "train": BASE + "/v6/oidv6-train-annotations-bbox.csv",
    "validation": BASE + "/v5/validation-annotations-bbox.csv",
    "test": BASE + "/v5/test-annotations-bbox.csv",
}
SHORT = {"train": "train", "validation": "val", "test": "test"}


def plate_rows(split):
    path = os.path.join(ROOT, f"{SHORT[split]}-plates.csv")
    if not os.path.exists(path):
        # The training file is over 2 GB; keep only the plate rows.
        command = f"curl -sL {SOURCES[split]} | grep '{PLATE}' > '{path}'"
        subprocess.run(command, shell=True, check=True)
    return list(csv.reader(open(path)))


def fetch(split, ids):
    directory = os.path.join(ROOT, "img", split)
    os.makedirs(directory, exist_ok=True)
    missing = [i for i in ids if not os.path.exists(os.path.join(directory, i + ".jpg"))]
    if missing:
        listing = "\n".join(missing).encode()
        command = ["xargs", "-P", "24", "-I{}", "sh", "-c",
                   f"curl -sL --max-time 60 -o '{directory}/{{}}.jpg' https://open-images-dataset.s3.amazonaws.com/{split}/{{}}.jpg"]
        subprocess.run(command, input=listing, check=False)
    return directory


def build(name, splits, limit=None):
    """Writes TestData/private/oi/<name>/ with symlinked images and annotations.json in Create ML's format."""
    out = os.path.join(ROOT, name)
    os.makedirs(out, exist_ok=True)
    entries, boxes = [], 0
    for split in splits:
        by_image = collections.defaultdict(list)
        for row in plate_rows(split):
            image, _, _, _, xmin, xmax, ymin, ymax, _, _, group, depiction, _ = row[:13]
            if group == "1" or depiction == "1":
                continue  # "a pile of plates" and drawings of plates are not what the camera will see
            xmin, xmax, ymin, ymax = map(float, (xmin, xmax, ymin, ymax))
            if xmax - xmin < 0.012 or ymax - ymin < 0.006:
                continue  # too small to learn from
            by_image[image].append({"label": "plate", "coordinates": {
                "x": (xmin + xmax) / 2, "y": (ymin + ymax) / 2, "width": xmax - xmin, "height": ymax - ymin}})
        ids = sorted(by_image)[:limit] if limit else sorted(by_image)
        directory = fetch(split, ids)
        for image in ids:
            source = os.path.join(directory, image + ".jpg")
            if not os.path.exists(source) or os.path.getsize(source) < 2000:
                continue
            link = os.path.join(out, image + ".jpg")
            if not os.path.exists(link):
                os.symlink(source, link)
            entries.append({"image": image + ".jpg", "annotations": by_image[image]})
            boxes += len(by_image[image])
    json.dump(entries, open(os.path.join(out, "annotations.json"), "w"))
    print(f"{name}: {len(entries)} images, {boxes} boxes")


if __name__ == "__main__":
    limit = int(sys.argv[sys.argv.index("--max-train") + 1]) if "--max-train" in sys.argv else None
    os.makedirs(ROOT, exist_ok=True)
    build("dataset-validation", ["validation"])
    build("dataset-train", ["test", "train"], limit)
