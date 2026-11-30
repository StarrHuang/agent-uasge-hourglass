#!/bin/bash
set -euo pipefail
project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"
app='dist/Agent uasge Hourglass.app'
codesign --verify --deep --strict "$app"
xcrun lipo "$app/Contents/MacOS/CodexReset" -verify_arch arm64 x86_64
archive='AgentUasgeHourglass-macOS-universal.zip'
# Package only the signed product and its public resources.
python3 - "$app" "dist/$archive" <<'PYTHON'
from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZipFile
root = Path(sys.argv[1])
allowed = {"Contents/Info.plist", "Contents/MacOS/CodexReset", "Contents/_CodeSignature/CodeResources"}
allowed.update("Contents/Resources/" + name for name in ("AppIcon.icns", "LICENSE", "en.json", "ja.json", "ko.json", "antigravity-local.pem"))
actual = set()
for path in root.rglob("*"):
    if path.is_symlink():
        raise SystemExit("Unexpected symlink in release app")
    if not path.is_dir():
        actual.add(path.relative_to(root).as_posix())
if actual != allowed:
    raise SystemExit("App contents do not match the public release manifest")
# The archive uses UTF-8 filenames and preserves the executable mode.
with ZipFile(sys.argv[2], "w", compression=ZIP_DEFLATED) as archive:
    for name in sorted(allowed):
        source = Path("LICENSE") if name == "Contents/Resources/LICENSE" else root / name
        archive.write(source, root.name + "/" + name)
PYTHON
(cd dist && shasum -a 256 "$archive" > SHA256SUMS)
printf '%s\n' "dist/$archive" 'dist/SHA256SUMS'
