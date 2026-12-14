#!/bin/bash
release_kit_sources=()
release_kit_root="$(pwd)/../../unimagic/src/release-kit"
if [[ -f "$release_kit_root/RKReleaseConfiguration.swift" ]]; then
    for file in "$release_kit_root"/*.swift; do release_kit_sources+=("$file"); done
fi
release_publisher_sources=()
release_identity_sources=()
if [[ -f "$release_kit_root/publisher/ProductSpec.swift" ]]; then
    release_identity_sources=("$release_kit_root/publisher/ProductSpec.swift" "$release_kit_root/publisher/PIdentity.swift")
    release_publisher_sources=("$release_kit_root/RKPublishLimits.swift" "$release_kit_root/RKUpdateModel.swift" "$release_kit_root/RKUpdateArchiveValidation.swift" "$release_kit_root/publisher/"*.swift)
else
    release_identity_sources=(tools/publisher/ProductSpec.swift tools/publisher/Identity.swift)
fi
