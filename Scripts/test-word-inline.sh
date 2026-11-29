#!/bin/sh
# Requires desktop Word. Exercises a disposable copy, a local prediction fixture and
# the real Carbon handler. No API connection or permission to post system keys is needed.
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d /tmp/office-word-inline.XXXXXX)
doc="$scratch/Public-${scratch##*.}.docx"
cleanup() {
    /usr/bin/osascript -l JavaScript -e 'function run([p]) {
        const word=Application("com.microsoft.Word");
        if (!word.running()) return;
        for (const d of word.documents()) {
            if (String(d.posixFullName()).replace(/^\/private\/tmp\//,"/tmp/") === p) { d.close({saving:"no"}); break; }
        }
    }' "$doc" >/dev/null 2>&1 && rm -rf "$scratch"
}
trap cleanup EXIT
swift build --product OfficeCursor
bin=$(swift build --show-bin-path)
awk '!/\/CursorApp.build\/main.swift.o$/' "$bin/OfficeCursor.product/Objects.LinkFileList" > "$scratch/objects"
swiftc -I "$bin/Modules" Scripts/fixtures/WordInlineCheck.swift -Xlinker -filelist -Xlinker "$scratch/objects" -o "$scratch/check"
cp Examples/Word-Demo.docx "$doc"
cat > "$scratch/fixture-cli" <<'PY'
#!/usr/bin/env python3
import json, sys
from pathlib import Path
context = json.loads(sys.stdin.read().splitlines()[-1])
old = context["paragraphs"][0]["text"].rstrip("\r")
after = "Reviewed in Word"
edits = []
if old != after:
    if not context["recentlyDismissed"]:
        after = "Skipped in Word"
    edits = [dict(operation="replaceText", paragraphStart=context["paragraphs"][0]["start"], before=old, after=after)]
target = Path(sys.argv[sys.argv.index("--output-last-message") + 1])
target.write_text(json.dumps(dict(summary=after, edits=edits)))
PY
chmod +x "$scratch/fixture-cli"
open -a 'Microsoft Word' "$doc"
"$scratch/check" "$doc" "$scratch/fixture-cli"
