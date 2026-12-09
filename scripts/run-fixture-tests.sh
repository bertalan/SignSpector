#!/bin/sh
# Starts the fixture generator tests with PIPE at its default action:
#   sh scripts/run-fixture-tests.sh
# git starts its hooks, and GitHub Actions its steps, with PIPE ignored. A sh cannot reset a
# signal ignored on entry, and scripts/test-make-fixtures.sh fails its PIPE checks when PIPE
# starts ignored. perl sets PIPE back to its default action, then starts the tests. Only PIPE:
# another trapped signal ignored at the start still makes the tests fail, and say why.
# The pre-commit hook and CI both use this script, so the two cannot drift apart. perl comes
# with macOS, most Linux systems and Git for Windows.
# Exit: the status of the tests; 2 when perl does not run.
if ! perl -e 1 2>/dev/null; then
    echo "Error: cannot run perl: it is not in PATH, or it does not start. It is needed to start the fixture tests with PIPE at its default action." >&2
    exit 2
fi
exec perl -e '$SIG{PIPE} = "DEFAULT"; exec @ARGV or die "cannot run @ARGV: $!\n"' \
    sh "$(dirname "$0")/test-make-fixtures.sh"
