#!/usr/bin/env bash
# Tests for install_apt_packages in post_install.sh.
#
# Sources just that function (the rest of the script changes the machine) and
# stubs apt-get and sudo on PATH, so no package is ever installed.
#
# Run: bash script/post_install_test.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
POST_INSTALL="${SCRIPT_DIR}/post_install.sh"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

# Pull the function body out of post_install.sh.
awk '/^install_apt_packages\(\) \{$/,/^}$/' "${POST_INSTALL}" >"${work}/install_apt_packages.sh"
source "${work}/install_apt_packages.sh"

passes=0
fails=0

check() {
    local label="${1}"
    local actual="${2}"
    local expected="${3}"

    if [ "${actual}" = "${expected}" ]; then
        passes=$((passes + 1))
        printf "  PASS  %s\n" "${label}"
    else
        fails=$((fails + 1))
        printf "  FAIL  %s\n" "${label}"
        diff <(echo "${expected}") <(echo "${actual}")
    fi
}

warn() {
    echo "warn: ${1}" >>"${CALLS}"
}

stub="${work}/stub"
mkdir -p "${stub}"
export CALLS="${work}/calls"
export LISTS="${work}/lists"
export PUBLISHED="${work}/published"
export UPDATE_STATUS=0

cat >"${stub}/sudo" <<'STUB'
#!/bin/sh
printf 'sudo ' >>"${CALLS}"
exec "$@"
STUB

# Find a package only in the downloaded lists, as apt does; a successful update downloads what's published.
cat >"${stub}/apt-get" <<'STUB'
#!/bin/sh
case "$*" in
    *--simulate*)
        for package in "$@"; do :; done
        exec grep -qx "${package}" "${LISTS}"
        ;;
esac
echo "apt-get $*" >>"${CALLS}"
if [ "$1" = "update" ]; then
    if [ "${UPDATE_STATUS}" = "0" ]; then
        cp "${PUBLISHED}" "${LISTS}"
    fi
    exit "${UPDATE_STATUS}"
fi
STUB
/bin/chmod +x "${stub}/sudo" "${stub}/apt-get"
PATH="${stub}:${PATH}"

# Empty the call log and the package lists, as on a new machine.
reset_machine() {
    : >"${CALLS}"
    : >"${LISTS}"
}

printf '%s\n' "foo" "bar" >"${PUBLISHED}"

reset_machine
install_apt_packages "foo" "bar"
check "installs everything in one batch, starting from empty lists" "$(cat "${CALLS}")" 'sudo apt-get update
sudo apt-get install --yes foo bar'

reset_machine
install_apt_packages "foo" "unpublished" "bar"
check "skips an unpublished package by name and installs the rest" "$(cat "${CALLS}")" 'sudo apt-get update
warn: Skipped "unpublished": apt can'\''t install it on this release.
sudo apt-get install --yes foo bar'

reset_machine
install_apt_packages "unpublished"
check "installs nothing when no package is published" "$(cat "${CALLS}")" 'sudo apt-get update
warn: Skipped "unpublished": apt can'\''t install it on this release.'

reset_machine
echo "foo" >"${LISTS}"
UPDATE_STATUS=100
install_apt_packages "foo"
check "installs from the lists on hand when the refresh fails" "$(cat "${CALLS}")" 'sudo apt-get update
warn: Failed to refresh apt'\''s package lists; some packages may not install.
sudo apt-get install --yes foo'

echo ""
echo "${passes} passed, ${fails} failed"

if [ "${fails}" -gt 0 ]; then
    exit 1
fi
