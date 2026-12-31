"""Recognize exact original XCResult names; never convert diagnostics to captures."""
import re

# XCResult actual exporter inserts _ordinal_UUID before the first dot.
TOKEN = r"_(?:0|[1-9][0-9]*)_[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"

def exact_iphone_attachment_name(actual, expected, extension):
    if not isinstance(actual, str) or not isinstance(expected, str):
        return False
    if actual == expected:
        return True
    # Keep the exact preexisting non-dotted selector behavior.
    if "." not in expected:
        return actual.startswith(expected + "_")
    # Preserve legitimate fully formed names with a suffix after the label.
    # Do not let a new wrong suffix/diagnostic alias match a canonical frame.
    if re.fullmatch(re.escape(expected) + TOKEN + "(?:" + re.escape(extension) + ")?", actual):
        return True
    head, tail = expected.split(".", 1)
    return bool(re.fullmatch(re.escape(head) + TOKEN + re.escape("." + tail), actual))
