#!/usr/bin/env python3
"""Keeps Groundwork's string tables in step with the code.

The compiler lists every `L10n.string("…")` key with its format (`%@`, `%lld`); en.lproj is
written from that list, and ru.lproj and uk.lproj are checked to hold exactly those keys.
Exit 1 when a translation is missing or left over.

    Scripts/localize.py          # write en.lproj, check ru and uk
"""
import glob, json, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESOURCES = os.path.join(ROOT, "Sources/GroundworkCore/Resources")
LANGUAGES = ["ru", "uk"]


def keys():
    out = tempfile.mkdtemp(prefix="groundwork-strings")
    subprocess.run(["swift", "build", "--force-resolved-versions", "-Xswiftc", "-emit-localized-strings",
                    "-Xswiftc", "-emit-localized-strings-path",
                    "-Xswiftc", out], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    found = {}
    own = os.path.realpath(os.path.join(ROOT, "Sources")) + os.sep
    for path in sorted(glob.glob(out + "/*.stringsdata")):
        data = json.load(open(path))
        # Only Groundwork's own strings: BobukKit is built from .build/checkouts.
        if not os.path.realpath(data["source"]).startswith(own):
            continue
        for entry in data["tables"].get("Localizable", []):
            found.setdefault(entry["key"], os.path.basename(data["source"]))
    return found


def quote(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


LINE = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$')


def unquote(text):
    return re.sub(r"\\(.)", lambda m: {"n": "\n"}.get(m.group(1), m.group(1)), text)


def read(language):
    table = {}
    for line in open(os.path.join(RESOURCES, f"{language}.lproj/Localizable.strings"), encoding="utf-8"):
        match = LINE.match(line.strip())
        if match:
            table[unquote(match.group(1))] = unquote(match.group(2))
    return table


def write(language, table, order, header):
    lines = [f"/* {header} */"]
    source = None
    for key in order:
        if order[key] != source:
            source = order[key]
            lines.append(f"\n/* {source} */")
        lines.append(f"{quote(key)} = {quote(table[key])};")
    with open(os.path.join(RESOURCES, f"{language}.lproj/Localizable.strings"), "w", encoding="utf-8") as file:
        file.write("\n".join(lines) + "\n")


def main():
    order = keys()
    write("en", {key: key for key in order}, order, "Groundwork in English: written by Scripts/localize.py from the code.")
    failed = False
    for language in LANGUAGES:
        table = read(language)
        missing = [key for key in order if key not in table]
        extra = [key for key in table if key not in order]
        for key in missing:
            print(f"{language}: missing {key!r} ({order[key]})")
        spec = re.compile(r"%(?:lld|@)")
        for key in order:
            if key in table and sorted(spec.findall(key)) != sorted(spec.findall(table[key])):
                print(f"{language}: placeholders differ in {key!r}")
                failed = True
        for key in extra:
            print(f"{language}: no longer in the code {key!r}")
        if not missing and not extra:
            names = {"ru": "Groundwork по-русски", "uk": "Groundwork українською"}
            write(language, table, order, names[language])
        failed = failed or bool(missing or extra)
    print(f"{len(order)} strings")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
