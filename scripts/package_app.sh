#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/dist/build"
APP_DIR="${ROOT_DIR}/dist/Mudsnote.app"
CANDIDATE_ONLY=0
if [[ "${1:-}" == "--candidate-only" ]]; then
    CANDIDATE_ONLY=1
elif [[ $# -gt 0 ]]; then
    echo "Usage: $0 [--candidate-only]" >&2
    exit 2
fi
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

"${ROOT_DIR}/scripts/check_macos_install_scope.sh" "${ROOT_DIR}"
if [[ -n "$(git -C "${ROOT_DIR}" status --porcelain)" ]]; then
    echo "ERROR: commit source changes before packaging a versioned candidate." >&2
    exit 2
fi

# Use the versioned icon assets; packaging must not dirty its source checkout.
[[ -f "${ROOT_DIR}/assets/generated/MudsnoteAppIcon.icns" ]]
[[ -f "${ROOT_DIR}/assets/generated/MudsnoteStatusTemplate.png" ]]

swift build -c release --scratch-path "${BUILD_DIR}"
BIN_DIR="$(swift build -c release --scratch-path "${BUILD_DIR}" --show-bin-path)"

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_DIR}/mudsnote" "${MACOS_DIR}/Mudsnote"
chmod +x "${MACOS_DIR}/Mudsnote"
cp "${ROOT_DIR}/assets/generated/MudsnoteAppIcon.icns" "${RESOURCES_DIR}/MudsnoteAppIcon.icns"
cp "${ROOT_DIR}/assets/generated/MudsnoteStatusTemplate.png" "${RESOURCES_DIR}/MudsnoteStatusTemplate.png"
cp "${ROOT_DIR}/scripts/macos_update_check.py" "${RESOURCES_DIR}/macos_update_check.py"
for lproj in en.lproj zh-Hans.lproj; do
    mkdir -p "${RESOURCES_DIR}/${lproj}"
    printf 'CFBundleDisplayName = "Mnote";\nCFBundleName = "Mnote";\n' > "${RESOURCES_DIR}/${lproj}/InfoPlist.strings"
done

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh-Hans</string>
    <key>CFBundleDisplayName</key>
    <string>Mnote</string>
    <key>LSHasLocalizedDisplayName</key>
    <true/>
    <key>CFBundleExecutable</key>
    <string>Mudsnote</string>
    <key>CFBundleIconFile</key>
    <string>MudsnoteAppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>local.codex.mudsnote</string>
    <key>MudsnoteInstanceProtocol</key>
    <integer>1</integer>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Mnote</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Markdown Document</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>net.daringfireball.markdown</string>
            </array>
        </dict>
    </array>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.text</string>
            </array>
            <key>UTTypeDescription</key>
            <string>Markdown Document</string>
            <key>UTTypeIdentifier</key>
            <string>net.daringfireball.markdown</string>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>md</string>
                    <string>markdown</string>
                </array>
                <key>public.mime-type</key>
                <string>text/markdown</string>
            </dict>
        </dict>
    </array>
</dict>
</plist>
PLIST

xattr -cr "${APP_DIR}" || true
SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development:/ { print $2; exit }')"
if [[ -z "${SIGN_IDENTITY}" ]]; then
    SIGN_IDENTITY="-"
fi
# Record the exact source version, build number, and revision before signing the final bundle.
APP_VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
APP_BUILD="$(git -C "${ROOT_DIR}" rev-list --count HEAD 2>/dev/null || echo 1)"
REVISION="$(git -C "${ROOT_DIR}" rev-parse HEAD)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${APP_VERSION}" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${APP_BUILD}" "${CONTENTS_DIR}/Info.plist"
/usr/libexec/PlistBuddy -c "Add :MudsnoteSourceRevision string ${REVISION}" "${CONTENTS_DIR}/Info.plist"
codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_DIR}" >/dev/null
codesign --verify --deep --strict "${APP_DIR}"

if [[ "${CANDIDATE_ONLY}" == 0 ]]; then
    python3 "${ROOT_DIR}/scripts/macos_update.py" install-candidate "${APP_DIR}" --quit --launch
fi

echo "Verified candidate at: ${APP_DIR}"
