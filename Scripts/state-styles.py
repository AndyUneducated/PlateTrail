#!/usr/bin/env python3
"""Reads the fetched state pages and lists each state's plates that are still valid:
sample number, year introduced, colours, the words printed on the plate, and notes.

usage: state-styles.py <directory fetch-state-plates.py wrote> <output.json>
"""
import html, json, pathlib, re, sys

def clean(fragment):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", fragment))).strip()

def styles(page):
    start = re.search(r'(?i)<A NAME="GI">', page)
    end = re.search(r'(?i)<A NAME="PH">', page)
    section = page[start.end() if start else 0 : end.start() if end else len(page)]
    section = re.sub(r"<!--.*?-->", "", section, flags=re.S)
    rows = []
    for row in re.findall(r"(?is)<tr[^>]*>(.*?)</tr>", section):
        cells = re.findall(r"(?is)<td[^>]*>(.*?)</td>", row)
        if len(cells) < 3 or not re.fullmatch(r"\d{4}", clean(cells[1])[:4] or "x"): continue
        note = cells[3] if len(cells) > 3 else ""
        # The site prints in red the words that appear on the plate itself.
        printed = [clean(x) for x in re.findall(r"(?is)<font color=\"?red\"?>(.*?)</font>", note)]
        rows.append({"sample": clean(cells[0]), "year": int(clean(cells[1])[:4]), "colours": clean(cells[2]),
                     "printed": [p for p in printed if p], "note": clean(note)})
    pictures = re.findall(r'(?i)<IMG SRC="\.\./jpglps/([A-Za-z0-9_]+\.jpg)"', section)
    return rows, pictures

def main(source, output):
    result = {}
    for file in sorted(pathlib.Path(source, "pages").glob("US_??XX.html")):
        code = file.name[3:5]
        rows, pictures = styles(file.read_text(errors="replace"))
        result[code] = {"styles": rows, "pictures": pictures}
    pathlib.Path(output).write_text(json.dumps(result, indent=1, ensure_ascii=False))
    print(len(result), "states,", sum(len(v["styles"]) for v in result.values()), "valid styles,",
          sum(1 for v in result.values() if not v["styles"]), "states with none parsed")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
