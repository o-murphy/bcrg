"""pyfiglet -> bitmap helper: renders text with any FIGlet font into a 0/1 matrix."""

import pyfiglet


def figlet_matrix(text: str, font: str = "standard") -> list[list[int]]:
    """Rows of the FIGlet rendering: 1 where a glyph has ink, 0 where it is blank.

    The rows are padded to the same width; empty trailing lines are dropped.
    """
    lines = pyfiglet.Figlet(font=font).renderText(text).split("\n")
    while lines and not lines[-1].strip():
        lines.pop()
    if not lines:
        return []
    width = max(len(line) for line in lines)
    return [[0 if ch == " " else 1 for ch in line.ljust(width)] for line in lines]
