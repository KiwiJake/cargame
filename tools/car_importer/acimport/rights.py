"""The permission gate. Converting is only allowed when the user has written down who
gave permission, and any game studio named in the car's credits is covered by it.
This records the user's statement; it cannot check that the statement is true."""
import os
import re

from .carfiles import read_text

PERMISSION_FILE = "PERMISSION.txt"
REQUIRED = ("permission_from", "permission_details")
# Credit text -> words, one of which must appear in permission_from.
STUDIOS = {
    "Turn 10 (Forza)": (r"turn\s*10|\bforza\b", ("turn 10", "turn10", "microsoft", "xbox game studios")),
    "Playground Games (Forza Horizon)": (r"playground games", ("playground", "microsoft")),
    "Polyphony Digital (Gran Turismo)": (r"polyphony|gran\s*turismo|\bGT[567]\b", ("polyphony", "sony")),
    "Kunos Simulazioni": (r"\bkunos\b", ("kunos", "505 games")),
    "Electronic Arts / Criterion / Codemasters": (
        r"need for speed|criterion games|codemasters|electronic arts",
        ("electronic arts", "codemasters", "criterion")),
    "CarX Technologies": (r"\bcarx\b", ("carx",)),
}


def credit_flags(folder):
    """Searches the car's text files for game studios named in credits.
    Returns [(studio, file, line)]."""
    found = []
    for root, dirs, files in os.walk(folder.path):
        dirs[:] = [d for d in dirs if d.lower() not in ("sfx", "data")]
        for name in sorted(files):
            lower = name.lower()
            if name == PERMISSION_FILE or not lower.endswith((".json", ".txt", ".md", ".url")):
                continue
            path = os.path.join(root, name)
            text = read_text(path, 200_000).replace("<br>", "\n").replace("\\n", "\n")
            for line in text.splitlines():
                for studio, (pattern, _) in STUDIOS.items():
                    if re.search(pattern, line, re.IGNORECASE) \
                            and not any(f[0] == studio for f in found):
                        found.append((studio, os.path.relpath(path, folder.path), line.strip()[:160]))
    return found


def read_permission(folder):
    path = folder.find(PERMISSION_FILE)
    values = {}
    if path:
        for line in read_text(path).splitlines():
            if ":" in line and not line.lstrip().startswith("#"):
                key, value = line.split(":", 1)
                values[key.strip().lower()] = value.strip()
    return values


def check(folder):
    """Returns (allowed, reasons, permission, flags)."""
    permission, flags, reasons = read_permission(folder), credit_flags(folder), []
    missing = [key for key in REQUIRED if len(permission.get(key, "")) < 3]
    if missing:
        reasons.append("%s is missing or has an empty '%s' line" % (PERMISSION_FILE, "', '".join(missing)))
    granted = permission.get("permission_from", "").lower()
    for studio, path, line in flags:
        if not any(word in granted for word in STUDIOS[studio][1]):
            reasons.append("%s is credited (%s: \"%s\") and permission_from does not cover them"
                           % (studio, path, line))
    return not reasons, reasons, permission, flags
