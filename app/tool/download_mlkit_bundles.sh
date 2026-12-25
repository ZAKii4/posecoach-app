#!/bin/sh
# Downloads the ML Kit pose models that the Swift Package Manager build does not embed
# (about 12 MB). Run once after cloning, and again if the ML Kit version changes.
# Source and version are the ones required by google_mlkit_pose_detection 1.0.3.
set -eu
VERSION=9.0.3
BASE="https://github.com/d-date/google-mlkit-swiftpm/releases/download/$VERSION"
DEST="$(cd "$(dirname "$0")/.." && pwd)/ios/mlkit_bundles"
mkdir -p "$DEST"
for BUNDLE in MLKitPoseDetectionFastResources MLKitPoseDetectionAccurateResources \
  MLKitPoseDetectionCommonResources MLKitXenoResources; do
  TMP="$(mktemp -d)"
  curl -fsSL -o "$TMP/bundle.zip" "$BASE/$BUNDLE.bundle.zip"
  rm -rf "${DEST:?}/$BUNDLE.bundle"
  unzip -q -o "$TMP/bundle.zip" -d "$DEST"
  rm -rf "$TMP"
  test -d "$DEST/$BUNDLE.bundle" || { echo "missing $BUNDLE.bundle" >&2; exit 1; }
  echo "ok $BUNDLE.bundle"
done
