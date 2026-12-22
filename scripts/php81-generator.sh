#!/bin/sh
# Stands in for "php" while build-php.sh builds PHP 8.1. REAL_PHP is the php that it runs.
#
# static-php-cli patches PHP 8.1, which gets no more security fixes. The patch takes effect only when php generates
# zend_vm_execute.h again. PHP 8.5 has its own ZEND_VM_KIND constant, and that breaks the old generator: it writes an
# empty value and the build fails. So this script renames the constant in the generator, but not in the C code that
# the generator writes.
set -eu
case "${1:-}" in *zend_vm_gen.php)
    sed -i '' -E -e 's/\[ZEND_VM_KIND\]/[GEN_VM_KIND]/g' \
        -e '/"# *(if|define) /!s/ZEND_VM_KIND([^_A-Z]|$)/GEN_VM_KIND\1/g' "$1" ;;
esac
exec "$REAL_PHP" "$@"
