#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 && ! -e "$1" ]] || { echo 'Usage: export-source.sh NEW_DESTINATION' >&2; exit 1; }
destination=$1
source tools/release-kit-sources.sh
mkdir -p "$destination/tools" "$destination/tests" "$destination/Resources"
mkdir -p "$destination/docs/demo"
mkdir -p "$destination/tools/publisher"
cp tools/publisher/IdentityMain.swift "$destination/tools/publisher/"
cp "${release_identity_sources[0]}" "$destination/tools/publisher/ProductSpec.swift"
cp "${release_identity_sources[1]}" "$destination/tools/publisher/Identity.swift"
cp ./*.swift README.md AGENTS.md CONTRIBUTING.md SECURITY.md CHANGES.md VERSION Justfile .gitignore "$destination/"
if [[ ${#release_kit_sources[@]} -gt 0 ]]; then for shared in ${release_kit_sources[@]+"${release_kit_sources[@]}"}; do name=${shared##*/}; cp "$shared" "$destination/${name#RK}"; done; fi
cp tools/release-kit-sources.sh "$destination/tools/"
cp tests/*.swift "$destination/tests/"
if [[ -f "$release_kit_root/tests/ArchiveSecurityTests.swift" ]]; then cp "$release_kit_root/tests/ArchiveSecurityTests.swift" "$destination/tests/ArchiveSecurityTests.swift"; fi
if [[ -f "$release_kit_root/tests/MaintainerFeedTests.swift" ]]; then cp "$release_kit_root/tests/MaintainerFeedTests.swift" "$destination/tests/MaintainerFeedTests.swift"; fi
if [[ -f "$release_kit_root/tests/MaintainerDestinationTests.swift" ]]; then cp "$release_kit_root/tests/MaintainerDestinationTests.swift" "$destination/tests/MaintainerDestinationTests.swift"; fi
if [[ -f "$release_kit_root/tests/PublishWatchTests.swift" ]]; then cp "$release_kit_root/tests/PublishWatchTests.swift" "$destination/tests/PublishWatchTests.swift"; fi
for file in build.sh install.sh install-release.sh update.sh Installer.swift test.sh test-search-editing.sh app-running.sh SearchEditingCapture.swift test-install.sh test-update.sh test-self-update.sh InstallTests.swift UpdateFixture.swift export-source.sh release.sh watch.mjs pin-dock.swift reinstall.sh readme-capture.sh ReadmeCapture.swift ReadmeInput.swift ReadmeStory.swift ReadmeRecorder.swift; do
    cp "tools/$file" "$destination/tools/"
done
cp docs/pull_request_template.md "$destination/docs/"
cp Resources/AppIcon.icns Resources/README.md "$destination/Resources/"
for file in README.md screenshot.png demo.gif costume-plan.png; do
    cp "docs/demo/$file" "$destination/docs/demo/"
done
[[ ! -f LICENSE ]] || cp LICENSE "$destination/"
[[ ! -f NOTICE ]] || cp NOTICE "$destination/"
echo "Portable MIT source prepared at $destination."
