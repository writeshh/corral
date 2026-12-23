#!/bin/sh
# Builds static PHP (cli + fpm) for Corral with static-php-cli, the same tool Herd uses.
# Usage: scripts/build-php.sh 8.4
# Output: .deps/php-dist/php-<version>-macos-<arch>.tar.gz and a .sha256 file next to it.
set -eu
cd "$(dirname "$0")/.."

MINOR="${1:?usage: scripts/build-php.sh <minor version, for example 8.4>}"
SPC_VERSION=3.0.1
SPC_SHA=a69cdcfa0386dcc95e1899a9dcc35af5cb50ee520fc522f36886214efbdf4a47  # spc-macos-aarch64.tar.gz

# Herd's set, without sqlsrv and pdo_sqlsrv: they need Microsoft's ODBC driver. imagick and mongodb are shared, see below.
# mysqli is the one that matters: WordPress needs it, and static-php-cli's "common" builds lack it.
EXTS="bcmath,bz2,calendar,ctype,curl,dba,dom,exif,ffi,fileinfo,filter,ftp,gd,gmp,iconv,igbinary,imap,intl,ldap,lz4,mbregex,mbstring,mysqli,mysqlnd,opcache,openssl,pcntl,pdo,pdo_mysql,pdo_pgsql,pdo_sqlite,pgsql,phar,posix,readline,redis,session,shmop,simplexml,soap,sockets,sodium,sqlite3,sysvmsg,sysvsem,sysvshm,tokenizer,xml,xmlreader,xmlwriter,xsl,zip,zlib"
LIBS="freetype,libjpeg,libwebp"

# Shared extensions: a .so next to php. Corral loads every one of them, except xdebug.so, which it loads only
# in the debug pool, like Herd. imagick and mongodb are large and pull in many libraries, so they stay out of the binary.
SHARED="imagick,mongodb,xdebug"
# Xdebug 3.5.x supports PHP 8.0 to 8.5. For PHP 8.6 there is only an alpha version.
XDEBUG=3.5.3; XDEBUG_SHA=f073de91bea046106abf4d6071c963ea71e58571df6ce58948ceca89d121cb2d
if [ "$MINOR" = "8.6" ]; then
    XDEBUG=3.6.0alpha1; XDEBUG_SHA=5f464dfbba2f2aec384f9a10cb42cbfb2b3c07274b70491c46080b707271fcde
fi
XDEBUG_URL=https://xdebug.org/files/xdebug-$XDEBUG.tgz
if [ "$MINOR" = "8.1" ]; then
    # The last version for PHP 8.1. mongodb 2.6 needs PHP 8.2.
    MONGODB_URL=https://pecl.php.net/get/mongodb-2.5.11.tgz; MONGODB_SHA=0c68e831b0a881c9030b606c794ddd89ed1eade5893e8e5822959fbbf89c8d7e
fi
# static-php-cli takes imagick from GitHub, where its version is only "@PACKAGE_VERSION@". Composer needs the number.
IMAGICK_URL=https://pecl.php.net/get/imagick-3.8.1.tgz; IMAGICK_SHA=3a3587c0a524c17d0dad9673a160b90cd776e836838474e173b549ed864352ee

# static-php-cli takes lz4 from the master branch. This is the newest release.
LZ4=0.8.2

# static-php-cli builds every library from its newest source, but it takes OpenSSL 4.
# Corral stays on the 3.5 LTS line, the same as nginx in build-deps.sh.
OPENSSL=3.5.9; OPENSSL_SHA=603f5602e2eef00d77fbd429d34dcd5822bb301757a1bc9cdb24c670f1eb859a
OPENSSL_URL=https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL/openssl-$OPENSSL.tar.gz

ARCH=$(uname -m | sed 's/arm64/aarch64/')
[ "$ARCH" = aarch64 ] || { echo "Only Apple silicon builds are set up." >&2; exit 1; }

WORK="$PWD/.deps/php-build"
DIST="$PWD/.deps/php-dist"
mkdir -p "$WORK" "$DIST"
cd "$WORK"

SPC="./spc-$SPC_VERSION"
if [ ! -x "$SPC" ]; then
    rm -rf spc* downloads pkgroot # another version of static-php-cli cannot use these
    curl -fsSL -o spc.tar.gz "https://github.com/crazywhalecc/static-php-cli/releases/download/$SPC_VERSION/spc-macos-aarch64.tar.gz"
    echo "$SPC_SHA  spc.tar.gz" | shasum -a 256 -c - >/dev/null
    tar xzf spc.tar.gz && rm spc.tar.gz && mv spc "$SPC"
fi

# A build for another version leaves its sources behind, and static-php-cli would reuse them.
# The download cache stays, except for the PHP source. The cache holds one PHP version, and it would
# also hide new patch releases from the weekly build.
rm -rf source buildroot

# Installs missing build tools with Homebrew (for example bison and re2c).
"$SPC" doctor --auto-fix --no-interaction
# pinned <url> <sha256>: downloads a file, checks it, and prints the address of the local copy for static-php-cli.
# The parallel download of static-php-cli sometimes cut a file short without an error.
pinned() {
    FILE="$WORK/pinned/$(basename "$1")"
    curl -fsSL --retry 3 --create-dirs -o "$FILE" "$1"
    echo "$2  $FILE" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch: $1" >&2; exit 1; }
    echo "file://$FILE"
}
XDEBUG_URL=$(pinned "$XDEBUG_URL" "$XDEBUG_SHA")
OPENSSL_URL=$(pinned "$OPENSSL_URL" "$OPENSSL_SHA")
IMAGICK_URL=$(pinned "$IMAGICK_URL" "$IMAGICK_SHA")
[ -z "${MONGODB_URL:-}" ] || MONGODB_URL=$(pinned "$MONGODB_URL" "$MONGODB_SHA")
"$SPC" download --with-php="$MINOR" --for-extensions="$EXTS,$SHARED" --for-libs="$LIBS" --without-suggests --parallel=6 --retry=3 \
    --ignore-cache=php-src,ext-xdebug,ext-imagick,ext-redis,ext-mongodb,ext-lz4,openssl --custom-url="ext-xdebug:$XDEBUG_URL" --custom-url="ext-imagick:$IMAGICK_URL" --custom-url="openssl:$OPENSSL_URL" \
    --custom-git="ext-lz4:$LZ4:https://github.com/kjdev/php-ext-lz4.git" ${MONGODB_URL:+--custom-url="ext-mongodb:$MONGODB_URL"} --no-interaction
# The bcmath code in PHP 8.1 uses old K&R C. Newer compilers default to C23 and reject it.
if [ "$MINOR" = "8.1" ]; then
    export SPC_CMD_VAR_PHP_MAKE_EXTRA_CFLAGS="-g -fstack-protector-strong -fpic -fpie -fvisibility=hidden -Werror=unknown-warning-option --target=arm64-apple-darwin -O3 -std=gnu17"
    # The security patches for PHP 8.1 need a working "php" during the build. See php81-generator.sh.
    command -v php >/dev/null || brew install --quiet php
    REAL_PHP=$(command -v php); export REAL_PHP
    mkdir -p php81-tools && ln -sf ../../../scripts/php81-generator.sh php81-tools/php
    export PATH="$PWD/php81-tools:$PATH"
fi
# Corral passes php.ini with -c. An empty scan folder stops PHP from reading /usr/local/etc/php/conf.d.
# The newest Xcode linker removes every function that PHP itself does not call. The .so extensions need them.
export SPC_CMD_VAR_PHP_MAKE_EXTRA_LDFLAGS="-Wl,-export_dynamic"
"$SPC" build:php "$EXTS" --build-shared="$SHARED" --with-packages="$LIBS" --build-cli --build-fpm --no-download \
    --with-config-file-path=/usr/local/etc/corral-php --with-config-file-scan-dir= --no-interaction

if [ "$MINOR" = "8.1" ] && ! grep -q zend_mm_safe_error_ex source/php-src/Zend/zend_vm_execute.h; then
    echo "The security patch for PHP 8.1 is not in the build." >&2; exit 1
fi
VERSION=$(buildroot/bin/php -n -r 'echo PHP_VERSION;')
case "$VERSION" in "$MINOR".*) ;; *) echo "Built $VERSION, expected $MINOR.x" >&2; exit 1 ;; esac
# Each shared extension must load into the static binaries, or the build is not usable.
for EXT in $(echo "$SHARED" | tr , ' '); do
    KIND=extension; [ "$EXT" = xdebug ] && KIND=zend_extension
    buildroot/bin/php -n -d "$KIND=$PWD/buildroot/modules/$EXT.so" -r "exit(extension_loaded('$EXT') ? 0 : 1);" \
        || { echo "$EXT.so does not load." >&2; exit 1; }
done
# The binary must link the pinned OpenSSL.
FOUND=$(buildroot/bin/php -n -r 'echo OPENSSL_VERSION_TEXT;')
case "$FOUND" in "OpenSSL $OPENSSL "*) ;; *) echo "Unexpected library: $FOUND" >&2; exit 1 ;; esac

STAGE=$(mktemp -d)
SOS=$(echo "$SHARED" | tr , '\n' | sed 's/$/.so/')
cp buildroot/bin/php buildroot/bin/php-fpm "$STAGE/"
for SO in $SOS; do cp "buildroot/modules/$SO" "$STAGE/"; done
NAME="php-$VERSION-macos-$ARCH.tar.gz"
tar czf "$DIST/$NAME" -C "$STAGE" php php-fpm $SOS
rm -rf "$STAGE"
(cd "$DIST" && shasum -a 256 "$NAME" > "$NAME.sha256")
echo "Built $DIST/$NAME"
