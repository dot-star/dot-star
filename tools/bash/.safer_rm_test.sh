SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

source ".safer_rm.sh"

# Build the fixture files outside the checkout and remove them on exit, so a run leaves the tree clean.
work="$(command mktemp -d)"
trap 'command rm -rf "${work}"' EXIT

run_test() {
    cd "${work}"
    fn="${1}"
    echo "================================================================================" &&
        echo "fn: ${fn}" &&
        mkdir --parents "testdir/" &&
        mkdir --parents "testdir/Some Folder/" &&
        mkdir --parents "testdir/somedir/" &&
        touch "testdir/Some Folder/file inside folder.txt" &&
        touch "testdir/anotherfile.txt" &&
        touch "testdir/file.txt" &&
        touch "testdir/notes.txt" &&
        touch "testdir/notes2.txt" &&
        touch "testdir/notes3.txt" &&
        touch "testdir/table of contents.txt" &&
        cd "testdir/" &&
        eval "${fn}"
}

test_all() {
    set -x

    run_test 'rm "file.txt"'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    run_test 'rm * my\ file.txt'
    if [[ "$?" != 1 ]]; then
        return 1
    fi

    run_test 'rm "file.txt" table\ of\ contents.txt'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    run_test 'rm "file.txt" table\ of\ contents.txt *'
    if [[ "$?" != 1 ]]; then
        return 1
    fi

    run_test 'rm *'
    if [[ "$?" != 1 ]]; then
        return 1
    fi

    run_test 'rm file.txt'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    run_test 'rm notes*.txt'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    run_test 'rm notes*.txt file.txt'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    run_test 'rm notes*.txt file.txt table\ of\ contents.txt'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    run_test 'rm --verbose notes*.txt file.txt table\ of\ contents.txt'
    if [[ "$?" != 0 ]]; then
        return 1
    fi

    set +x
}

test_all
if [[ $? -eq 0 ]]; then
    echo "pass"
else
    echo "fail"
    exit 1
fi

cd "${SCRIPT_DIR}"
