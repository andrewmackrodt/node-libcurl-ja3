#!/usr/bin/env bash
set -euo pipefail
cd "$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)"

# Configuration variables
CURL_IMPERSONATE_DIR="$(dirname "$PWD")/deps/curl-impersonate"
BUILD_DIR="$CURL_IMPERSONATE_DIR/build"
CURL_OUT_DIR="$BUILD_DIR/curl-impersonate"
SRC_ARTIFACTS_FILE="$BUILD_DIR/curl-impersonate.src.tar.gz"
BUILD_ARTIFACTS_FILE="$BUILD_DIR/curl-impersonate.tar.gz"
OS=$(uname -s)

if [[ "$OS" != "Linux" ]] && [[ "$OS" != "Darwin" ]]; then
  echo "Unsupported operating system: $OS"
  exit 1
fi

# Configure CMake superbuild
configure_build() {
  cmake -S "$CURL_IMPERSONATE_DIR" -B "$BUILD_DIR" \
    -DCMAKE_INSTALL_PREFIX="$CURL_OUT_DIR" \
    -DUSE_LIBIDN2=OFF
}

# Build and install curl-impersonate
build_curl_impersonate() {
  cmake --build "$BUILD_DIR" --target install-all --parallel

  # Verify required features were compiled in
  local version_output
  version_output=$("$CURL_OUT_DIR/bin/curl-impersonate" -V)
  echo "$version_output"
  for feature in zlib zstd brotli nghttp2 BoringSSL proxy-HTTP3 c-ares; do
    if ! echo "$version_output" | grep -q "$feature"; then
      echo "error: expected feature '$feature' not found in curl-impersonate" >&2
      exit 1
    fi
  done

  # Remove shared libraries so native addon linking uses static archives only
  rm -f "$CURL_OUT_DIR/lib"/libcurl-impersonate*.so* \
        "$CURL_OUT_DIR/lib"/libcurl-impersonate*.dylib
}

# Copy the build sources to store as a ci artifact
archive_build_sources() {
  local tmpdir
  tmpdir=$(mktemp -d)
  mkdir -p "$tmpdir/curl-impersonate/build/deps"
  git -C "$CURL_IMPERSONATE_DIR" --work-tree="$tmpdir/curl-impersonate" checkout -fq HEAD
  if [[ -d "$BUILD_DIR/deps/src" ]]; then
    cp -r "$BUILD_DIR/deps/src" "$tmpdir/curl-impersonate/build/deps/src"
  fi
  GZ_OPT=-9 tar zcf "$SRC_ARTIFACTS_FILE" -C "$tmpdir" curl-impersonate
  rm -rf "$tmpdir"
}

# Copy the build output(s) to store as a ci artifact
archive_build_outputs() {
  tar zcf "$BUILD_ARTIFACTS_FILE" --exclude .gitignore -C "$CURL_IMPERSONATE_DIR" \
    "build/curl-impersonate"
}

# Main execution
main() {
  echo "Starting curl-impersonate build process..."

  mkdir -p "$BUILD_DIR"

  # Configure
  echo "Configuring build..."
  configure_build

  # Build and install curl-impersonate
  echo "Building curl-impersonate..."
  build_curl_impersonate

  # Copy build artifacts
  if [[ "${CI:-}" == "true" ]]; then
    if [[ "${ARCHIVE_SOURCES:-}" == "true" ]]; then
      echo "Archiving build sources..."
      archive_build_sources
    fi

    echo "Archiving build outputs..."
    archive_build_outputs
  fi

  echo "Build process completed successfully!"
}

main
