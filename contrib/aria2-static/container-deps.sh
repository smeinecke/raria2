#!/bin/sh
# Runs INSIDE the Alpine container. Builds static OpenSSL into
# /src/openssl-root (DESTDIR of prefix /usr/local/openssl).
set -e

apk add -q --no-cache build-base perl linux-headers wget ca-certificates

if [ -z "${OPENSSL_SHA256:-}" ]; then
    case "$OPENSSL_VER" in
        3.5.10)
            OPENSSL_SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
            ;;
        *)
            echo "OPENSSL_SHA256 must be set when building OpenSSL $OPENSSL_VER" >&2
            exit 1
            ;;
    esac
fi

cd /src
rm -rf /src/openssl-src /src/openssl-root
rm -f "openssl-${OPENSSL_VER}.tar.gz"
wget -q "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VER}/openssl-${OPENSSL_VER}.tar.gz"
printf '%s  %s\n' "$OPENSSL_SHA256" "openssl-${OPENSSL_VER}.tar.gz" | sha256sum -c -
tar xzf "openssl-${OPENSSL_VER}.tar.gz"
mv "openssl-${OPENSSL_VER}" openssl-src
cd openssl-src

./Configure linux-x86_64 no-shared no-module no-tests --prefix=/usr/local/openssl \
    > /src/logs/openssl-conf.log 2>&1
make -j"$(nproc)" > /src/logs/openssl-make.log 2>&1 || {
    tail -30 /src/logs/openssl-make.log
    exit 1
}
make install_sw DESTDIR=/src/openssl-root > /src/logs/openssl-install.log 2>&1
deps_checksum=$(sha256sum /scripts/container-deps.sh)
deps_checksum=${deps_checksum%% *}
printf '%s:%s:%s\n' "$OPENSSL_VER" "$ALPINE_IMAGE" "$deps_checksum" > /src/openssl-root/.openssl-version

ls /src/openssl-root/usr/local/openssl/lib64/libcrypto.a
