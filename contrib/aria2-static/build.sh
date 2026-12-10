#!/bin/sh
# Build a fully static aria2c (musl/Alpine, amd64) from the patched fork,
# so raria2's --aria2-session-size restart workaround is not needed.
#
# Usage: contrib/aria2-static/build.sh [output-dir]
#
# Output: <output-dir>/aria2c-static-linux-amd64 (+ .sha256)
# Note: keep the output dir separate from GoReleaser's dist/ - it is
# wiped by `goreleaser release --clean`. Default: aria2-dist/
#
# Env overrides:
#   ARIA2_REPO    git repository (default: patched fork)
#   ARIA2_REF     branch, tag or commit SHA (default: 832a9d7f97ee3edc636ff38e4b3446f6b614ec58)
#   OPENSSL_VER   OpenSSL release (default: 3.5.10)
#   OPENSSL_SHA256 tarball digest (default: pinned for OPENSSL_VER)
#   ALPINE_IMAGE  build container (default: alpine:3.24)
#   WORK_DIR      build workspace (default: .aria2-build, cacheable)
#
# Requires: docker, git, sha256sum.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
OUT_DIR=${1:-aria2-dist}

ARIA2_REPO=${ARIA2_REPO:-https://github.com/smeinecke/aria2.git}
ARIA2_REF=${ARIA2_REF:-832a9d7f97ee3edc636ff38e4b3446f6b614ec58}
OPENSSL_VER=${OPENSSL_VER:-3.5.10}
ALPINE_IMAGE=${ALPINE_IMAGE:-alpine:3.24}
WORK_DIR=${WORK_DIR:-.aria2-build}

mkdir -p "$OUT_DIR" "$WORK_DIR"
OUT_DIR=$(cd "$OUT_DIR" && pwd)
WORK_DIR=$(cd "$WORK_DIR" && pwd)

SRC="$WORK_DIR/src"
OSSL_ROOT="$WORK_DIR/openssl-root"
mkdir -p "$WORK_DIR/logs" "$WORK_DIR/out"

repair_workdir_ownership() {
    docker run --rm --platform linux/amd64 \
        -v "$WORK_DIR:/src" \
        "$ALPINE_IMAGE" sh -c 'uid=$(stat -c %u /src 2>/dev/null || echo 0); gid=$(stat -c %g /src 2>/dev/null || echo 0); if [ "$uid" != 0 ]; then chown -R "$uid:$gid" /src 2>/dev/null || true; fi'
}

# 1. aria2 sources at the requested ref (fetch by ref handles branch/tag/SHA).
if [ ! -d "$SRC/.git" ]; then
    git init -q "$SRC"
fi
if git -C "$SRC" remote get-url origin >/dev/null 2>&1; then
    git -C "$SRC" remote set-url origin "$ARIA2_REPO"
else
    git -C "$SRC" remote add origin "$ARIA2_REPO"
fi
git -C "$SRC" fetch -q --depth 1 origin "$ARIA2_REF"
# -f + clean -x: previous in-tree builds leave autoreconf output and
# (gitignored) object files behind, which can link stale code after a
# ref change
git -C "$SRC" checkout -q -f FETCH_HEAD
repair_workdir_ownership
git -C "$SRC" clean -fdxq
echo "== aria2 source: $(git -C "$SRC" rev-parse --short HEAD) ($ARIA2_REF)"

# 2. OpenSSL, static, providers compiled in (no-module: a static binary
#    cannot dlopen provider modules). Cached in WORK_DIR between builds.
openssl_built=""
if [ -f "$OSSL_ROOT/.openssl-version" ]; then
    openssl_built=$(cat "$OSSL_ROOT/.openssl-version")
fi
deps_checksum=$(sha256sum "$HERE/container-deps.sh")
deps_checksum=${deps_checksum%% *}
openssl_build_id="$OPENSSL_VER:$ALPINE_IMAGE:$deps_checksum"
if [ ! -f "$OSSL_ROOT/usr/local/openssl/lib64/libcrypto.a" ] || [ "$openssl_built" != "$openssl_build_id" ]; then
    echo "== building OpenSSL $OPENSSL_VER (static)"
    docker run --rm --platform linux/amd64 \
        -e OPENSSL_VER="$OPENSSL_VER" \
        -e OPENSSL_SHA256="${OPENSSL_SHA256:-}" \
        -e ALPINE_IMAGE="$ALPINE_IMAGE" \
        -v "$HERE:/scripts:ro" \
        -v "$WORK_DIR:/src" \
        "$ALPINE_IMAGE" sh /scripts/container-deps.sh
fi

# 3. aria2 static build. OpenSSL is bind-mounted at the prefix its .pc
#    files were generated for.
echo "== building aria2c (static)"
docker run --rm --platform linux/amd64 \
    -v "$HERE:/scripts:ro" \
    -v "$WORK_DIR:/src" \
    -v "$OSSL_ROOT/usr/local/openssl:/usr/local/openssl:ro" \
    "$ALPINE_IMAGE" sh /scripts/container-aria2.sh
repair_workdir_ownership

# 4. Package.
cp "$WORK_DIR/out/aria2c" "$OUT_DIR/aria2c-static-linux-amd64"
(cd "$OUT_DIR" && sha256sum aria2c-static-linux-amd64 > aria2c-static-linux-amd64.sha256)

echo "== done: $OUT_DIR/aria2c-static-linux-amd64"
ls -lh "$OUT_DIR/aria2c-static-linux-amd64"
