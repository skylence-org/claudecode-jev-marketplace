#!/usr/bin/env python3
"""Keep the CLAUDE.md guidelines template in step with XVE starter's rule files.

The one source of the guideline text is XVE-BV/claude-marketplace,
plugins/starter/skills/setup/assets/rules/starter-{advisor,chat,coding,writing}.md.
The template here is those four files in that order inside the core:guidelines
fence, with one addition: the herdr agent-org advisor sentence (HERDR below),
which XVE's team setup leaves out because it runs no herdr org.

  python3 tools/sync-guidelines.py TEMPLATE          check, exit 1 on drift
  python3 tools/sync-guidelines.py TEMPLATE --write  regenerate TEMPLATE

STARTER_RULES=<dir> reads the rule files from a local checkout instead of
GitHub (main).
"""
import os
import sys
import urllib.request

RAW = "https://raw.githubusercontent.com/XVE-BV/claude-marketplace/main/plugins/starter/skills/setup/assets/rules/"
FILES = ["starter-advisor.md", "starter-chat.md", "starter-coding.md", "starter-writing.md"]
ANCHOR = "Without an advisor() tool, run the same checkpoints as explicit self-review."
HERDR = (
    "In a herdr agent-org session the ORG is the advisor: route approach checks to your "
    "orchestrator through the board todo (a [BLOCKER] comment) plus relay_send, and never "
    "burn turns hunting for an advisor tool. With neither, run the same checkpoints as "
    "explicit self-review."
)


def rule(name):
    local = os.environ.get("STARTER_RULES")
    if local:
        with open(os.path.join(local, name), encoding="utf-8") as f:
            return f.read()
    with urllib.request.urlopen(RAW + name, timeout=30) as r:
        return r.read().decode("utf-8")


def expected():
    parts = [rule(n).replace("\r\n", "\n").strip("\n") for n in FILES]
    if parts[0].count(ANCHOR) != 1:
        sys.exit("sync-guidelines: starter-advisor.md no longer holds the anchor sentence; update ANCHOR/HERDR here")
    parts[0] = parts[0].replace(ANCHOR, HERDR)
    return "<!-- BEGIN core:guidelines -->\n" + "\n".join(parts) + "\n<!-- END core:guidelines -->\n"


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    path, want = sys.argv[1], expected()
    if "--write" in sys.argv[2:]:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(want)
        print(f"wrote {path}")
        return
    with open(path, encoding="utf-8") as f:
        have = f.read()
    if have != want:
        sys.exit(f"guidelines drift: {path} differs from XVE starter's rule files; run python3 tools/sync-guidelines.py {path} --write")
    print(f"guidelines: {path} in sync with XVE starter")


main()
