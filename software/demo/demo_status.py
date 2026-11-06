"""Status lines for the Python side: "(HH:MM:SS)[TAG] text".

Tag colors come from status_palette.def, the same table the C program and
the shell scripts use. Colors are added only on a capable terminal; logs and
the wire protocol stay plain text.
"""
import builtins
import datetime
import os
import re
import sys
from pathlib import Path

PALETTE_ENTRY = re.compile(r'^DEMO_TAG\("([A-Z_]+)", "([0-9;]+)"\)$')
# A tag at the start of a line, optionally after a relay's line-clearing prefix.
TAG = re.compile(r"(?m)^(?P<clear>\r(?:\x1b\[2K| *\r)?)?\[(?P<tag>[A-Z_]+)\]")


def load_palette(path):
    colors = {}
    for line in path.read_text().splitlines():
        match = PALETTE_ENTRY.fullmatch(line)
        if match:
            colors[match[1]] = match[2]
    return colors


COLORS = load_palette(Path(__file__).with_name("status_palette.def"))


def colors_enabled(stream):
    return stream.isatty() and "NO_COLOR" not in os.environ and os.environ.get("TERM", "dumb") != "dumb"


def colorize(text, stream):
    """Adds a timestamp before every known tag, colored when stream allows."""
    colored = colors_enabled(stream)

    def decorate(match):
        tag = match["tag"]
        if tag not in COLORS:
            return match[0]
        timestamp = datetime.datetime.now().strftime("(%H:%M:%S)")
        label = f"[{tag}]"
        if colored:
            timestamp = f"\033[1;34m{timestamp}\033[0m"
            label = f"\033[{COLORS[tag]}m{label}\033[0m"
        return (match["clear"] or "") + timestamp + label

    return TAG.sub(decorate, text)


def status_print(*values, **kwargs):
    """Drop-in print() that decorates status tags."""
    stream = kwargs.get("file") or sys.stdout
    builtins.print(*(colorize(str(value), stream) for value in values), **kwargs)
