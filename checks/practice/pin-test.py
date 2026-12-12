"""Extract and run the MealMirror practice and pin checks on macOS.

Use --prepare-only to assemble the test input without invoking the compiler.
The host test does not build or install an app.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
SOURCES = ["PracticeSkills.swift", "PhotoPins.swift", "PhotoNameReview.swift",
           "MealCore/CheckedAmount.swift", "ContentView.swift"]


def digest(data):
    return hashlib.sha256(data).hexdigest()


def section(text, marker, end, *, include=False):
    if text.count(marker) != 1:
        raise ValueError(f"Expected one source anchor {marker!r}, found {text.count(marker)}")
    start = text.index(marker)
    stop = text.index(end, start + len(marker))
    return text[start if include else start + len(marker):stop]


def prepare(source):
    pin = source["PhotoPins.swift"]
    practice = source["PracticeSkills.swift"]
    content = source["ContentView.swift"]
    # All named types and action bodies below are taken from this checkout.
    # Plain host properties replace SwiftUI bindings and view state. Dismissal
    # and apply are test spies. Tests write preferences only in a disposable suite.
    blocks = {
        "progress": section(practice, "@MainActor\nfinal class PracticeProgress", "struct PracticeSkillsView:", include=True),
        "models": section(pin, "struct MealPin:", "struct PhotoPinsView:", include=True),
        "amount": source["MealCore/CheckedAmount.swift"],
        "names": source["PhotoNameReview.swift"],
        "roles": section(content, "private enum MealPhotoRole", "private struct MealPhoto:", include=True),
        "join": section(content, "var names = PhotoNameReview()", "photoNameReview = names", include=True),
        "start": section(pin, "_working = State(initialValue: ", ")\n    }\n\n    private var full:"),
        "limit": section(pin, "private var full: Bool", "\n", include=True),
        "change": section(pin, "private func otherFoods(except", "/// Both the image", include=True),
        "position": section(pin, "private func spot(", "private func pinButton(", include=True),
        "save": section(pin, "save: { revised in", "}, remove: {"),
        "remove": section(pin, "}, remove: {", "})\n"),
        "undo": section(pin, "if let previous = undoStack.popLast()", "\n", include=True),
        "all": section(pin, 'Button(localization.text("Mark all")) {', " }"),
        "done": section(pin, 'Button(localization.text("Done")) {', "\n            }"),
        "cancel": section(pin, "Button { dismiss() } label:", " {", include=True),
        "commit": section(pin, "private func commit()", "\n}", include=True),
    }
    if "others: otherFoods(except: item)" not in pin or "otherPins: mealPhotos.filter" not in content:
        raise ValueError("Missing cross-photo duplicate check")
    if pin.count("pins = working") != 1 or pin.count("apply(working)") != 1:
        raise ValueError("Expected one name write and apply point in the pin sheet")
    if "photoNameReview = names" not in content or "photos.map(\\.pins) == other.photos.map(\\.pins)" not in content:
        raise ValueError("Missing photo pin review handoff or draft comparison")
    if "UserDefaults" in pin or "LocalReviewStore" in pin:
        raise ValueError("Pin view has a persistence dependency")
    if blocks["cancel"] != "Button { dismiss() } label:":
        raise ValueError("Cancel no longer dismisses without a commit")
    blocks["cancel"] = blocks["cancel"][len("Button { "):-len(" } label:")]
    tests = (HERE / "PinProgressTests.swift").read_text()
    for key, text in blocks.items():
        token = "/*@" + key + "*/"
        if tests.count(token) != 1 or not text.strip():
            raise ValueError(f"Bad source insertion {key}")
        tests = tests.replace(token, text)
    if "/*@" in tests:
        raise ValueError("Not all source blocks were provided")
    return tests.encode(), {key: digest(value.encode()) for key, value in blocks.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prepare-only", action="store_true", help="Extract in memory without compilation")
    args = parser.parse_args()
    app = HERE.parents[1] / "MealMirror.swiftpm"
    data = {name: (app / name).read_bytes() for name in SOURCES}
    assembly, parts = prepare({key: value.decode() for key, value in data.items()})
    print(json.dumps({"phase": "prepared", "files": {k: digest(v) for k, v in data.items()},
                      "test": digest((HERE / "PinProgressTests.swift").read_bytes()),
                      "runner": digest(Path(__file__).read_bytes()), "blocks": parts,
                      "assembly": digest(assembly)}, sort_keys=True), flush=True)
    if args.prepare_only:
        return
    with tempfile.TemporaryDirectory(prefix="MealMirror-PinProgress-") as tmp:
        directory = Path(tmp)
        source = directory / "Host.swift"
        program = directory / "Host"
        source.write_bytes(assembly)
        subprocess.run(["/usr/bin/xcrun", "--sdk", "macosx", "swiftc", "-j1", "-swift-version", "6",
                        "-parse-as-library", str(source), "-o", str(program)], check=True, cwd=directory)
        subprocess.run([str(program)], check=True, cwd=directory)
    if any((app / k).read_bytes() != v for k, v in data.items()):
        raise ValueError("App source changed while the host check was running")
    print(json.dumps({"phase": "passed_host_only", "assembly": digest(assembly)}))


if __name__ == "__main__":
    main()
