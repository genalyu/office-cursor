#!/bin/sh
# Native, interactive test. Uses two disposable sample documents and a local model fixture.
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d /tmp/office-follow.XXXXXX)
doc="$scratch/Public-Follow.docx"
slide="$scratch/Public-Follow.pptx"
bundle="io.github.genalyu.followtest.${scratch##*.}"
app="$scratch/Office Follow Test.app"
cleanup() {
    /usr/bin/osascript -l JavaScript -e 'function run([doc,slide]) {
        for (const [id, path] of [["com.microsoft.Word", doc], ["com.microsoft.Powerpoint", slide]]) {
            const app = Application(id);
            if (!app.running()) continue;
            const word = id.endsWith("Word");
            for (const d of word ? app.documents() : app.presentations()) {
                const full = word ? d.posixFullName() : d.fullName();
                if (String(full).replace(/^\/private\/tmp\//, "/tmp/") === path) d.close({saving:"no"});
            }
        }
    }' "$doc" "$slide" >/dev/null 2>&1 || true
    defaults delete "$bundle" >/dev/null 2>&1 || true
    rm -rf "$scratch"
}
trap cleanup EXIT
./Scripts/build-app.sh "$app" >/dev/null
swift build --product OfficeCursor >/dev/null
bin=$(swift build --show-bin-path)
# Preserve the app runner and native resource bundles. Only the controller entry point
# changes so the test can provide a local model executable and check window visibility.
cp Scripts/fixtures/ForegroundFollowCheck.swift "$scratch/main.swift"
swiftc -I "$bin/Modules" "$scratch/main.swift" -Xlinker -filelist -Xlinker "$bin/OfficeCursor.product/Objects.LinkFileList" -o "$app/Contents/MacOS/OfficeCursor"
/usr/libexec/PlistBuddy -c "Set CFBundleIdentifier $bundle" "$app/Contents/Info.plist"
codesign -f -s - "$app"
cp Examples/Word-Demo.docx "$doc"
cp Examples/Tab-Demo.pptx "$slide"
cat > "$scratch/codex" <<'PY'
#!/usr/bin/env python3
import json
import sys
from pathlib import Path

context = json.loads(sys.stdin.read().splitlines()[-1])
if "paragraphs" in context:
    counter = "word-requests"
    paragraph = context["paragraphs"][0]
    before = paragraph["text"].rstrip("\r")
    edits = [] if before == "Reviewed in Word" else [
        dict(operation="replaceText", paragraphStart=paragraph["start"], before=before, after="Reviewed in Word")]
    proposal = dict(summary="Reviewed in Word", edits=edits)
else:
    counter = "slide-requests"
    shape = next(shape for shape in context["shapes"] if "text" in shape["textEditFields"])
    proposal = dict(summary="Review first label", replaceID=shape["replaceID"], drawing="",
                    textEdit=dict(text="Reviewed", fontSize=None, textBold=None, textItalic=None),
                    referenceID=None, placement=None, imageSearch=None, shapeInsert=None)
with Path(__file__).with_name(counter).open("a") as record:
    record.write("1")
target = Path(sys.argv[sys.argv.index("--output-last-message") + 1])
target.write_text(json.dumps(proposal))
PY
chmod +x "$scratch/codex"
# Ensure no unrelated document is foreground when the controller starts.
open -b com.apple.finder "$scratch"
"$app/Contents/MacOS/OfficeCursor" "$scratch" --verbose
