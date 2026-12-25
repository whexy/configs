"""The links in a skill's Markdown.

lib/skill-repo-links.py and modules/home/agents/skill-tree/build.py import it
through PYTHONPATH.
"""

import re

LINK = re.compile(r"\]\(\s*<?([^)\s<>]+)|^\s*\[[^\]]+\]:\s*<?([^\s<>]+)", re.MULTILINE)
# Markdown reads no links in code, where CSS such as `[popover]:is(...)`
# looks like one.
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,}).*?(?:^ {0,3}\1[`~]*[ \t]*$|\Z)", re.MULTILINE | re.DOTALL)
CODE_SPAN = re.compile(r"(`+).+?\1", re.DOTALL)


def links(text):
    """Yield (offset, target, path) of each link that names a path."""

    # Blanked rather than removed, so offsets hold in the original text.
    def blank(code):
        return re.sub(r"[^\n]", " ", code.group(0))

    for match in LINK.finditer(CODE_SPAN.sub(blank, FENCE.sub(blank, text))):
        group = 1 if match.group(1) else 2
        target = match.group(group)
        if target.startswith(("#", "~")) or re.match(r"[a-zA-Z][a-zA-Z0-9+.-]*:", target):
            continue
        path = target.split("#", 1)[0].split("?", 1)[0]
        if path:
            yield match.start(group), target, path
