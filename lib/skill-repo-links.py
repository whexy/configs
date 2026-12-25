"""Bring along what the skills a repository published link to outside themselves.

Usage: skill-repo-links.py SRC SHARE, where SRC is the repository and
SHARE/skills holds the skills the `skills` CLI installed from it.

The CLI copies each skill directory alone, but a skill may link by relative
path to a file beside the skills/ folder it came from, as pstack's do to
../../docs/harness/claude-code.md. Each such target is copied to SHARE at
the same place relative to skills/, and the link rewritten to that absolute
path. Agents read a skill through its own skills root, where some resolve
`..` lexically and others through the link into the skill tree, so only an
absolute path names the same file both ways.
"""

import os
import shutil
import sys
from pathlib import Path

from skill_links import links

src = Path(sys.argv[1])
share = Path(sys.argv[2])
skills = share / "skills"
errors = []


def files_under(path):
    if path.is_file():
        return [path]
    return sorted(p for p in path.rglob("*", recurse_symlinks=True) if p.is_file())


def same(a, b):
    def contents(root):
        return {p.relative_to(root): p.read_bytes() for p in files_under(root)}

    return a.is_dir() == b.is_dir() and contents(a) == contents(b)


# The CLI records no source path, so a skill came from whichever directory of
# that name holds exactly what it installed.
published = {}
for directory, _, files in os.walk(src):
    if "SKILL.md" in files:
        published.setdefault(Path(directory).name, []).append(Path(directory))

brought = set()
# Path under SHARE -> the file copied there. Skills published from different
# folders share SHARE, so two files may claim one path.
copied = {}


def bring(base, rel):
    """Copy base/rel to share/rel with what its Markdown links to beside it."""
    for file in files_under(base / rel):
        if file in brought:
            continue
        brought.add(file)
        dest = share / file.relative_to(base)
        first = copied.setdefault(dest, file)
        if first is file:
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(file, dest)
        elif first.read_bytes() != file.read_bytes():
            errors.append(f"skills link to both {first} and {file}, which differ")
            continue
        if file.suffix != ".md":
            continue
        for _, _, path in links(file.read_text()):
            if path.startswith("/"):
                continue
            nested = Path(os.path.normpath(file.parent.relative_to(base) / path))
            # A doc's links to skills are the skill set's concern, not a doc's.
            if nested.parts[:1] in ((), ("..",), ("skills",)) or not (base / nested).exists():
                continue
            bring(base, nested)


def destination(skill, doc, origins, target, path):
    """The absolute path a link should name, or None to leave it alone."""
    if path.startswith("/"):
        return None
    # Relative to the folder holding skills/.
    rel = Path(os.path.normpath(Path("skills") / skill.name / doc.parent.relative_to(skill) / path))
    if rel.parts[:1] == ("skills",):
        return None
    if rel.parts[:1] in ((), ("..",)):
        errors.append(f"skill {skill.name}: {target} is not inside the folder holding skills/")
        return None
    found = [d.parent.parent for d in origins if (d.parent.parent / rel).exists()]
    if not found:
        errors.append(f"skill {skill.name}: {target} is not in {src}")
        return None
    if any(not same(found[0] / rel, base / rel) for base in found[1:]):
        errors.append(
            f"skill {skill.name}: {target} differs between the copies it may come from: "
            + ", ".join(str(base / rel) for base in found)
        )
        return None
    bring(found[0], rel)
    return str(share / rel) + target[len(target.split("#", 1)[0]) :]


for skill in sorted(skills.iterdir()):
    origins = [d for d in published.get(skill.name, []) if same(d, skill)]
    if not origins:
        errors.append(f"skill {skill.name} matches no directory in {src}")
        continue
    for doc in sorted(skill.rglob("*.md")):
        text = doc.read_text()
        new, end = "", 0
        for offset, target, path in links(text):
            to = destination(skill, doc, origins, target, path)
            if to is not None:
                new += text[end:offset] + to
                end = offset + len(target)
        if end:
            doc.write_text(new + text[end:])

if errors:
    for error in errors:
        print(f"error: {error}", file=sys.stderr)
    sys.exit(1)
