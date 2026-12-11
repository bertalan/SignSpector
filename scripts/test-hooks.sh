#!/bin/sh
# End-to-end tests of the git hooks: real pushes and commits in throw-away repositories,
# through .githooks/pre-commit (cargo stubbed), .githooks/commit-msg and .githooks/pre-push.
# Run: sh scripts/test-hooks.sh
# Sensitive-looking data is written with octal escapes (\143 = c) so that this file does
# not match the patterns it tests.
set -u
export LC_ALL=C   # git's scissors warning line is matched in English
for v in $(env | sed -n 's/^\(GIT_[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$v"; done
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

top=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d) || exit 2
# bash 3.2, the sh of macOS, ends a script with exit status 0 when set -u stops it inside $(( )).
# So the exit trap fails a run that did not reach its end: reached_end is set on the line before
# the last one.
reached_end=no
on_exit() {
    rc=$?
    rm -rf "$work"
    if [ "$reached_end" != yes ]; then echo "FAIL: the run stopped before its end" >&2; exit 2; fi
    exit "$rc"
}
trap on_exit EXIT

passed=0
failed=0
expect() { # expect <description> <expected exit> <actual exit>
    if [ "$2" -eq "$3" ]; then passed=$((passed + 1)); else
        failed=$((failed + 1)); echo "FAIL: $1 (expected exit $2, got $3)" >&2; fi
}

leak=$(printf 'mario.rossi@gmail.\143om')

# A repository with the real hooks and scripts, two bare remotes, an audit as first commit.
new_repo() {
    rm -rf "$work/r" "$work/origin.git" "$work/backup.git"
    git init -q --bare "$work/origin.git"; git init -q --bare "$work/backup.git"
    mkdir -p "$work/r" && cd "$work/r" || exit 2
    git init -q -b main
    mkdir -p scripts .githooks docs/audits
    cp "$top/scripts/check-public.sh" "$top/scripts/audit-status.sh" "$top/scripts/run-fixture-tests.sh" scripts/
    cp "$top/.githooks/pre-push" "$top/.githooks/commit-msg" "$top/.githooks/pre-commit" .githooks/
    echo audit > docs/audits/0001.md
    git add -A && git commit -qm initial
    git remote add origin "$work/origin.git"; git remote add backup "$work/backup.git"
    git config core.hooksPath .githooks
    git push -q origin main >/dev/null 2>&1
}
# Commit without hooks (pre-commit would need cargo); the pushes below use the real hooks.
raw_commit() { git -c core.hooksPath=/dev/null commit -q "$@"; }
# Commit through the real hooks, with cargo replaced by a stub (pre-commit runs cargo).
stub_cargo() {
    mkdir -p "$work/cargo-stub"
    printf '#!/bin/sh\nexit 0\n' > "$work/cargo-stub/cargo"; cp "$work/cargo-stub/cargo" "$work/cargo-stub/cargo-nextest"
    chmod +x "$work/cargo-stub/cargo" "$work/cargo-stub/cargo-nextest"
}
stub_cargo
hook_commit() { PATH="$work/cargo-stub:$PATH" git -c core.hooksPath=.githooks commit -q "$@" >/dev/null 2>&1; }
add_doc() { printf '%s\n' "$2" > "docs/$1.md"; git add docs; raw_commit -m "$1"; }

# --- pre-push ----------------------------------------------------------------------------------
new_repo
add_doc clean "nothing personal"
git push -q origin main >/dev/null 2>&1;               expect "clean push allowed" 0 $?

new_repo
git switch -q -c topic
add_doc leak "$leak"; git rm -q docs/leak.md; raw_commit -m "remove"
git push -q origin topic >/dev/null 2>&1;              expect "new branch: leak added then removed refused" 1 $?

new_repo
add_doc leak "$leak"
git push -q origin main >/dev/null 2>&1;               expect "existing branch: leak refused" 1 $?

# A commit pushed elsewhere first (no hook there) is still checked when it goes to origin.
new_repo
git switch -q -c topic
add_doc leak "$leak"; git rm -q docs/leak.md; raw_commit -m "remove"
git push -q --no-verify backup topic >/dev/null 2>&1
git push -q origin topic >/dev/null 2>&1;              expect "second remote does not hide commits" 1 $?

new_repo
git tag -a v0 -m "release by $leak"
git push -q origin v0 >/dev/null 2>&1;                 expect "annotated tag message scanned" 1 $?

# Nested annotated tags: the inner tag's message and tagger are published with the outer tag.
new_repo
git tag -a inner -m "clean inner"; git tag -a outer -m "clean outer" inner 2>/dev/null
git push -q origin outer >/dev/null 2>&1;              expect "nested tags, all clean: push allowed" 0 $?
new_repo
git tag -a inner -m "release by $leak"; git tag -a outer -m "clean outer" inner 2>/dev/null
sh scripts/check-public.sh --range tip outer >/dev/null 2>&1; expect "nested tags: inner message scanned" 1 $?
git push -q origin outer >/dev/null 2>&1;              expect "nested tags: push with a leak in the inner tag refused" 1 $?
# Three levels: the leak sits in the innermost tag, two tags below the one that is pushed.
new_repo
git tag -a t1 -m "clean t1"; git tag -a t2 -m "clean t2" t1 2>/dev/null; git tag -a t3 -m "clean t3" t2 2>/dev/null
sh scripts/check-public.sh --range tip t3 >/dev/null 2>&1; expect "three nested tags, all clean: check passes" 0 $?
git push -q origin t3 >/dev/null 2>&1;                 expect "three nested tags, all clean: push allowed" 0 $?
new_repo
git tag -a t1 -m "release by $leak"; git tag -a t2 -m "clean t2" t1 2>/dev/null; git tag -a t3 -m "clean t3" t2 2>/dev/null
sh scripts/check-public.sh --range tip t3 >/dev/null 2>&1; expect "three nested tags: innermost message scanned" 1 $?
git push -q origin t3 >/dev/null 2>&1;                 expect "three nested tags: push with a leak in the innermost tag refused" 1 $?

new_repo
git switch -q -c gone; git push -q origin gone >/dev/null 2>&1
git push -q origin --delete gone >/dev/null 2>&1;      expect "branch deletion allowed" 0 $?

new_repo
for i in 1 2 3 4 5 6; do add_doc "c$i" "commit $i"; done
git push -q origin main >/dev/null 2>&1;               expect "past the audit cadence refused" 1 $?

# An already-published branch: a leak added then removed in the pushed commits.
new_repo
add_doc leak "$leak"; git rm -q docs/leak.md; raw_commit -m "remove"
git push -q origin main >/dev/null 2>&1;               expect "existing branch: leak added then removed refused" 1 $?

# Several refs in one push: each is checked.
new_repo
git switch -q -c good; add_doc fine "fine"; git switch -q main
git switch -q -c bad; add_doc leak "$leak"; git switch -q main
git push -q origin good bad >/dev/null 2>&1;           expect "multi-ref push with one leaking ref refused" 1 $?

# A scissors line typed by hand does not hide what follows; pre-push still checks the message.
new_repo
echo z > docs/z.md; git add docs
printf 'fix\n# ------------------------ >8 ------------------------\ncontact %s\n' "$leak" > "$work/msg"
hook_commit -F "$work/msg"; expect "hand-made scissors line: commit refused" 1 $?
raw_commit -F "$work/msg"
git push -q origin main >/dev/null 2>&1;               expect "hand-made scissors line: push refused" 1 $?

# A hand-typed copy of git's whole scissors block (two lines) cannot be told apart from git's
# own: commit-msg cuts it (documented limit), pre-push still refuses the commit.
new_repo
echo w > docs/w.md; git add docs
printf 'fix\n# ------------------------ >8 ------------------------\n# Do not modify or remove the line above.\ncontact %s\n' "$leak" > "$work/msg"
hook_commit -F "$work/msg";                            expect "two-line scissors block: commit-msg cuts it (known limit)" 0 $?
git push -q origin main >/dev/null 2>&1;               expect "two-line scissors block: push refused" 1 $?

# --- refusals and crashes ----------------------------------------------------------------------
# Does a hook refuse when its check finds a problem, and when the check crashes? git reports
# exit 1 for any hook failure, so each hook is also run directly: its own exit must be non-zero.
refused() { # refused <description> <actual exit>: any non-zero exit is a refusal
    if [ "$2" -ne 0 ]; then passed=$((passed + 1)); else
        failed=$((failed + 1)); echo "FAIL: $1 (expected a non-zero exit, got 0)" >&2; fi
}
# Runs .githooks/pre-push as `git push origin main` would.
pre_push() {
    printf 'refs/heads/main %s refs/heads/main %s\n' "$(git rev-parse HEAD)" "$(git rev-parse origin/main)" \
        | sh .githooks/pre-push origin "$work/origin.git" >/dev/null 2>&1
}
pre_commit() { PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit >/dev/null 2>&1; }
remote_main() { git --git-dir="$work/origin.git" rev-parse main; }

new_repo
add_doc clean "nothing personal"
pre_push;                                              expect "pre-push run directly: clean push allowed" 0 $?
add_doc leak "$leak"
pre_push;                                              refused "pre-push run directly: leak refused" $?

new_repo
add_doc clean "nothing personal"
was=$(remote_main)
rm scripts/check-public.sh
pre_push;                                              refused "pre-push: check-public.sh missing refused" $?
git push -q origin main >/dev/null 2>&1;               refused "pre-push: push without check-public.sh refused" $?
[ "$(remote_main)" = "$was" ];                         expect "pre-push: nothing reached the remote without the check" 0 $?
printf 'if then\n' > scripts/check-public.sh           # cannot run: syntax error
pre_push;                                              refused "pre-push: check-public.sh that cannot run refused" $?
git checkout -q -- scripts/check-public.sh
printf 'if then\n' > scripts/audit-status.sh           # cannot run: syntax error
pre_push;                                              refused "pre-push: audit-status.sh that cannot run refused" $?
git checkout -q -- scripts/audit-status.sh
rm scripts/audit-status.sh
pre_push;                                              refused "pre-push: audit-status.sh missing refused" $?

new_repo
echo x > docs/x.md; git add docs
pre_commit;                                            expect "pre-commit run directly: clean commit allowed" 0 $?
rm scripts/check-public.sh
pre_commit;                                            refused "pre-commit: check-public.sh missing refused" $?
printf 'if then\n' > scripts/check-public.sh
pre_commit;                                            refused "pre-commit: check-public.sh that cannot run refused" $?
git checkout -q -- scripts/check-public.sh
printf 'if then\n' > scripts/audit-status.sh           # cannot run: syntax error
pre_commit;                                            refused "pre-commit: audit-status.sh that cannot run refused" $?
git checkout -q -- scripts/audit-status.sh
rm scripts/audit-status.sh
pre_commit;                                            refused "pre-commit: audit-status.sh missing refused" $?
git checkout -q -- scripts/audit-status.sh

echo "clean message" > "$work/msg"
sh .githooks/commit-msg "$work/msg" >/dev/null 2>&1;   expect "commit-msg run directly: clean message allowed" 0 $?
rm scripts/check-public.sh
sh .githooks/commit-msg "$work/msg" >/dev/null 2>&1;   refused "commit-msg: check-public.sh missing refused" $?
printf 'if then\n' > scripts/check-public.sh
sh .githooks/commit-msg "$work/msg" >/dev/null 2>&1;   refused "commit-msg: check-public.sh that cannot run refused" $?
git checkout -q -- scripts/check-public.sh

# --- pre-commit (cargo replaced by a stub: the rule steps are what is tested here) ---------
new_repo
printf '%s\n' "$leak" > docs/leak.md; git add docs
hook_commit -m "add";                                  expect "pre-commit: staged leak refused" 1 $?
git reset -q; rm -f docs/leak.md
echo ok > docs/ok.md; git add docs
hook_commit -m "clean";                                expect "pre-commit: clean commit allowed" 0 $?
for i in 1 2 3 4; do add_doc "p$i" "commit $i"; done
echo more > docs/more.md; git add docs
hook_commit -m "sixth";                                expect "pre-commit: past the audit cadence refused" 1 $?
# Changes to scripts/ run the script tests (stubbed here: they leave a marker).
new_repo
printf '#!/bin/sh\ntouch "%s/ran-$(basename "$0")"\n' "$work" > scripts/test-scripts.sh
for t in test-cleanup.sh test-hooks.sh test-make-fixtures.sh; do cp scripts/test-scripts.sh "scripts/$t"; done
git add scripts; rm -f "$work"/ran-*
hook_commit -m "touch scripts";                        expect "pre-commit: commit touching scripts allowed" 0 $?
[ -f "$work/ran-test-scripts.sh" ] && [ -f "$work/ran-test-cleanup.sh" ] && [ -f "$work/ran-test-hooks.sh" ] &&
    [ -f "$work/ran-test-make-fixtures.sh" ]
expect "pre-commit: all script tests run when scripts change" 0 $?
rm -f "$work"/ran-*
# GUI git clients, editors and agents may start the hook without Homebrew's folders in PATH.
# The fixture tests find openssl@3 through brew, so the hook adds those folders before the
# script tests. The stub records the PATH that the fixture tests see.
# nobrew_path <PATH>: the PATH of that hook run. $work/cargo-stub comes first. Entries that hold
# a brew go, and so do /opt/homebrew/bin and /usr/local/bin, so that neither "sees" check can
# pass because the folder was there already; empty entries go too. The rest stays, in order: git
# is found on every system (Git for Windows keeps it in /mingw64/bin and /cmd, not /usr/bin).
nobrew_path() (
    set -f; IFS=:; np=$work/cargo-stub
    for e in $1; do
        case $e in ''|/opt/homebrew/bin|/opt/homebrew/bin/|/usr/local/bin|/usr/local/bin/) continue ;; esac
        if [ -x "$e/brew" ]; then continue; fi
        np=$np:$e
    done
    printf '%s\n' "$np"
)
mkdir -p "$work/brew-stub" "$work/win/mingw64/bin" "$work/win/cmd"
printf '#!/bin/sh\nexit 0\n' > "$work/brew-stub/brew"; chmod +x "$work/brew-stub/brew"
got=$(nobrew_path "$work/win/mingw64/bin:$work/win/cmd::$work/brew-stub:/opt/homebrew/bin:/usr/local/bin/:/usr/bin")
[ "$got" = "$work/cargo-stub:$work/win/mingw64/bin:$work/win/cmd:/usr/bin" ]
expect "PATH without brew: the other entries stay, in order (Git for Windows: /mingw64/bin, /cmd)" 0 $?
tp=$(nobrew_path "$work/brew-stub:/opt/homebrew/bin:/usr/local/bin:$PATH")
(PATH=$tp; ! command -v brew && command -v git) >/dev/null
expect "PATH without brew: the hook run below finds git and no brew" 0 $?
case ":$tp:" in *:/opt/homebrew/bin:*|*:/usr/local/bin:*) r=1 ;; *) r=0 ;; esac
expect "PATH without brew: the hook run below has neither Homebrew folder" 0 $r
cp scripts/test-make-fixtures.sh "$work/marker-stub"
printf '#!/bin/sh\nprintf "%%s\\n" "$PATH" > "%s/path-seen"\n' "$work" > scripts/test-make-fixtures.sh
git add scripts
PATH=$tp sh .githooks/pre-commit >/dev/null 2>&1
expect "pre-commit without brew in PATH: allowed" 0 $?
case ":$(cat "$work/path-seen" 2>/dev/null):" in *:/opt/homebrew/bin:*) r=0 ;; *) r=1 ;; esac
expect "pre-commit without brew in PATH: the fixture tests see /opt/homebrew/bin" 0 $r
case ":$(cat "$work/path-seen" 2>/dev/null):" in *:/usr/local/bin:*) r=0 ;; *) r=1 ;; esac
expect "pre-commit without brew in PATH: the fixture tests see /usr/local/bin (Intel Macs)" 0 $r
cp "$work/marker-stub" scripts/test-make-fixtures.sh; git add scripts
rm -f "$work"/ran-* "$work/path-seen"
echo "# note" >> .githooks/commit-msg; git add .githooks
hook_commit -m "touch hooks";                          expect "pre-commit: commit touching hooks allowed" 0 $?
[ -f "$work/ran-test-scripts.sh" ];                    expect "pre-commit: script tests run when hooks change" 0 $?
[ -f "$work/ran-test-make-fixtures.sh" ];              expect "pre-commit: fixture tests run when hooks change" 0 $?
rm -f "$work"/ran-*
# Other changes: a doc, and a test outside tests/fixtures/.
echo z > docs/z2.md; mkdir -p tests; echo 'fn x() {}' > tests/x.rs; git add docs tests
hook_commit -m "docs and a test outside tests/fixtures"
[ ! -e "$work/ran-test-scripts.sh" ];                  expect "pre-commit: no script tests for other changes" 0 $?
[ ! -e "$work/ran-test-make-fixtures.sh" ];            expect "pre-commit: no fixture tests for other changes" 0 $?
# A change to tests/fixtures/ runs the fixture tests only (owner's decision, 2026-12-08).
mkdir -p tests/fixtures; echo fixture > tests/fixtures/x.txt; git add tests
hook_commit -m "touch fixtures";                       expect "pre-commit: commit touching tests/fixtures allowed" 0 $?
[ -f "$work/ran-test-make-fixtures.sh" ];              expect "pre-commit: fixture tests run when tests/fixtures changes" 0 $?
[ ! -e "$work/ran-test-scripts.sh" ];                  expect "pre-commit: no script tests when only tests/fixtures changes" 0 $?
rm -f "$work"/ran-*
# The index check belongs to the fixture tests: a commit that does not run them (a doc only) is
# allowed even when tests/fixtures/ has a change not staged and an untracked file.
echo changed > tests/fixtures/x.txt; echo new > tests/fixtures/u.txt; echo d > docs/d3.md; git add docs
PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit > /dev/null 2>&1
expect "pre-commit: a doc only, tests/fixtures/ not as in the index, allowed" 0 $?
[ ! -e "$work/ran-test-make-fixtures.sh" ];            expect "pre-commit: a doc only, tests/fixtures/ not as in the index, no fixture tests" 0 $?
git checkout -q -- tests/fixtures/x.txt; rm -f tests/fixtures/u.txt docs/d3.md; git reset -q -- docs; rm -f "$work"/ran-*
# The real fixture tests on a machine without OpenSSL 3.2: they cannot run, so the commit is
# refused, and the message says what is missing. A skip would let a change pass unchecked.
cp "$top/scripts/test-make-fixtures.sh" scripts/; git add scripts
err=$(OPENSSL="$work/no-openssl" PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit: fixture tests without OpenSSL 3.2 refused" $?
case $err in *"OpenSSL 3.2 or later is needed"*) r=0 ;; *) r=1 ;; esac
expect "pre-commit: without OpenSSL 3.2 the message names it" 0 $r
(OPENSSL="$work/no-openssl"; export OPENSSL; hook_commit -m "no openssl")
expect "pre-commit: commit without OpenSSL 3.2 refused" 1 $?
# No openssl in PATH at all, and a brew without openssl@3: the hook must not skip the fixture
# tests, so the commit is refused and the message names OpenSSL. noossl_path <PATH> prints that
# PATH: Homebrew's folders and entries with a brew go, as in nobrew_path. Each other entry that
# holds an openssl becomes a folder of links to its files, without openssl. The brew stub, which
# fails, comes first, so the hook adds no Homebrew folder. This needs symbolic links: Git for
# Windows copies files instead, so there the checks are skipped with a note. Outside Windows
# (OS is not Windows_NT) a skip counts as a failure.
noossl_path() (
    set -f; IFS=:; np=$work/cargo-stub:$work/brew-fail; i=0
    for e in $1; do
        case $e in ''|/opt/homebrew/bin|/opt/homebrew/bin/|/usr/local/bin|/usr/local/bin/) continue ;; esac
        if [ -x "$e/brew" ]; then continue; fi
        if [ -e "$e/openssl" ] || [ -e "$e/openssl.exe" ]; then
            i=$((i + 1)); f=$work/noossl/$i; mkdir -p "$f"
            (set +f; ln -s "$e"/* "$f"/ 2>/dev/null); rm -f "$f/openssl" "$f/openssl.exe"; e=$f
        fi
        np=$np:$e
    done
    printf '%s\n' "$np"
)
mkdir -p "$work/brew-fail"; printf '#!/bin/sh\nexit 1\n' > "$work/brew-fail/brew"; chmod +x "$work/brew-fail/brew"
# noossl_skip: the 3 checks below cannot run. On Windows a note; elsewhere a failure. Checked
# first under both values of OS, so a broken guard shows on every system.
noossl_skip() {
    if [ "${OS:-}" = Windows_NT ]; then
        echo "note: 3 checks of a PATH without openssl skipped: no symbolic links here" >&2
    else
        failed=$((failed + 1)); echo "FAIL: 3 checks of a PATH without openssl skipped outside Windows" >&2
    fi
}
(OS=Windows_NT; failed=0; noossl_skip 2>/dev/null; [ "$failed" -eq 0 ])
expect "skip of a PATH without openssl, on Windows: a note, no failure" 0 $?
(OS=Darwin; failed=0; noossl_skip 2>/dev/null; [ "$failed" -eq 1 ])
expect "skip of a PATH without openssl, outside Windows: one failure" 0 $?
touch "$work/link-target"
if ln -s "$work/link-target" "$work/link-probe" 2>/dev/null && [ -L "$work/link-probe" ]; then
    np=$(noossl_path "$PATH")
    (unset OPENSSL; PATH=$np; ! command -v openssl && command -v git && command -v perl) >/dev/null
    expect "PATH without openssl: the hook run below finds git and perl, and no openssl" 0 $?
    err=$(unset OPENSSL; PATH=$np; sh .githooks/pre-commit 2>&1 >/dev/null)
    refused "pre-commit without openssl in PATH: refused" $?
    case $err in *"OpenSSL 3.2 or later is needed, not found as 'openssl'"*) r=0 ;; *) r=1 ;; esac
    expect "pre-commit without openssl in PATH: the message names OpenSSL 3.2" 0 $r
else
    noossl_skip
fi

# git runs its hooks with PIPE ignored, and a sh cannot reset a signal ignored on entry. The
# fixture tests fail when PIPE starts ignored, so the hook must start them with PIPE at its
# default action. Checked through a real git commit: the stub records the exit status of a
# child sh that sends itself PIPE (above 128 when PIPE killed it, 0 when it was ignored).
new_repo
printf '#!/bin/sh\ntouch "%s/ran-$(basename "$0")"\n' "$work" > scripts/test-scripts.sh
for t in test-cleanup.sh test-hooks.sh; do cp scripts/test-scripts.sh "scripts/$t"; done
printf '#!/bin/sh\nsh -c '"'"'kill -PIPE $$; exit 0'"'"' 2>/dev/null; echo $? > "%s/pipe-status"\n' "$work" \
    > scripts/test-make-fixtures.sh
git add scripts; rm -f "$work/pipe-status"
hook_commit -m "touch scripts";                        expect "pre-commit through git commit: allowed" 0 $?
[ "$(cat "$work/pipe-status" 2>/dev/null || echo none)" -gt 128 ] 2>/dev/null
expect "pre-commit through git commit: the fixture tests start with PIPE at its default action" 0 $?
# perl restores PIPE. A hook without a perl that runs refuses the commit and names perl.
mkdir -p "$work/perl-stub"; printf '#!/bin/sh\nexit 127\n' > "$work/perl-stub/perl"
chmod +x "$work/perl-stub/perl"
echo "# note" >> scripts/test-scripts.sh; git add scripts
err=$(PATH="$work/perl-stub:$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit without a perl that runs: refused" $?
case $err in *"Error: "*perl*) r=0 ;; *) r=1 ;; esac
expect "pre-commit without a perl that runs: the message names perl" 0 $r
rm -f "$work"/ran-* "$work/pipe-status"

# A file renamed out of tests/fixtures/ or scripts/ changes them too: git lists a rename under
# its new name only, so the hook must ask for both names.
new_repo
printf '#!/bin/sh\ntouch "%s/ran-$(basename "$0")"\n' "$work" > scripts/test-scripts.sh
for t in test-cleanup.sh test-hooks.sh test-make-fixtures.sh; do cp scripts/test-scripts.sh "scripts/$t"; done
mkdir -p tests/fixtures; echo "fixtures" > tests/fixtures/README.md; echo "# extra" > scripts/extra.sh
git add scripts tests; raw_commit -m "fixtures and an extra script"; rm -f "$work"/ran-*
git mv tests/fixtures/README.md docs/fixtures-readme.md
hook_commit -m "rename out of tests/fixtures";        expect "pre-commit: rename out of tests/fixtures allowed" 0 $?
[ -f "$work/ran-test-make-fixtures.sh" ];              expect "pre-commit: fixture tests run for a rename out of tests/fixtures" 0 $?
rm -f "$work"/ran-*
git mv scripts/extra.sh docs/extra.md
hook_commit -m "rename out of scripts";               expect "pre-commit: rename out of scripts allowed" 0 $?
[ -f "$work/ran-test-scripts.sh" ];                    expect "pre-commit: script tests run for a rename out of scripts" 0 $?
rm -f "$work"/ran-*
# The fixture tests read the working tree, not the index: when tests/fixtures/ differs from the
# index, a staged file would be committed untested. So the hook refuses, and says why.
index_refusal() { # index_refusal <stderr>: true when it holds the three lines of the refusal
    case $1 in
        *"tests/fixtures/ differs from the index"*"would not test what is committed."*"Stage these changes or remove them, then commit again."*) return 0 ;;
    esac
    return 1
}
echo "staged" > tests/fixtures/x.txt; git add tests; echo "not staged" > tests/fixtures/x.txt
err=$(PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit: tests/fixtures/ with a change not staged refused" $?
index_refusal "$err"; r=$?
expect "pre-commit: tests/fixtures/ not staged, the message says so" 0 $r
echo "staged" > tests/fixtures/x.txt; echo "new" > tests/fixtures/y.txt
err=$(PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit: tests/fixtures/ with an untracked file refused" $?
index_refusal "$err"; r=$?
expect "pre-commit: tests/fixtures/ untracked, the message says so" 0 $r
# Also when only scripts/ is staged: the fixture tests run, and read the same folder.
git reset -q -- tests; echo "# note" >> scripts/test-scripts.sh; git add scripts
err=$(PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit: scripts staged, tests/fixtures/ untracked files refused" $?
rm -f tests/fixtures/x.txt tests/fixtures/y.txt
hook_commit -m "scripts, tests/fixtures/ as in the index"
expect "pre-commit: tests/fixtures/ as in the index allowed" 0 $?
rm -f "$work"/ran-*
# A staged file of tests/fixtures/ removed from the working tree, or replaced there by a
# symbolic link, differs from the index too: refused, with the same message.
echo "c" > tests/fixtures/new.der; git add tests; rm tests/fixtures/new.der
echo "# note d" >> scripts/test-scripts.sh; git add scripts
err=$(PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit: a staged file of tests/fixtures/ removed from the working tree refused" $?
index_refusal "$err"; r=$?
expect "pre-commit: tests/fixtures/ file removed, the message says so" 0 $r
git reset -q -- tests/fixtures/new.der
echo "t" > tests/fixtures/t.der; git add tests
rm tests/fixtures/t.der; ln -s ../../docs/fixtures-readme.md tests/fixtures/t.der
err=$(PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit 2>&1 >/dev/null)
refused "pre-commit: a file of tests/fixtures/ replaced by a symbolic link refused" $?
index_refusal "$err"; r=$?
expect "pre-commit: tests/fixtures/ file now a link, the message says so" 0 $r
rm tests/fixtures/t.der; git reset -q -- tests/fixtures/t.der; rm -f "$work"/ran-*
# Only tests/fixtures/ must match the index: a change not staged elsewhere, or a file there that
# git ignores (never committed), is no reason to refuse.
echo "# note 2" >> scripts/test-scripts.sh; git add scripts; echo "changed" >> docs/fixtures-readme.md
PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit > /dev/null 2>&1
expect "pre-commit: a change not staged outside tests/fixtures/ allowed" 0 $?
[ -f "$work/ran-test-make-fixtures.sh" ];              expect "pre-commit: a change not staged outside tests/fixtures/, fixture tests run" 0 $?
git checkout -q -- docs/fixtures-readme.md; rm -f "$work"/ran-*
printf '*.log\n' > .git/info/exclude; echo "log" > tests/fixtures/run.log
PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit > /dev/null 2>&1
expect "pre-commit: a file git ignores in tests/fixtures/ allowed" 0 $?
rm -f tests/fixtures/run.log .git/info/exclude "$work"/ran-*
echo "draft" > docs/untracked.md
PATH="$work/cargo-stub:$PATH" sh .githooks/pre-commit > /dev/null 2>&1
expect "pre-commit: an untracked file outside tests/fixtures/ allowed" 0 $?
[ -f "$work/ran-test-make-fixtures.sh" ];              expect "pre-commit: an untracked file outside tests/fixtures/, fixture tests run" 0 $?
rm -f docs/untracked.md "$work"/ran-*

# --- commit-msg --------------------------------------------------------------------------------
new_repo
echo x > docs/x.md; git add docs
hook_commit -m "contact $leak"; expect "email in message refused" 1 $?
hook_commit -m "clean message"; expect "clean message allowed" 0 $?
# Real `git commit -v`: the diff git appends below its scissors line is not the message.
printf '%s\n' "$leak" > docs/old.md; git add docs; raw_commit -m "old"
git rm -q docs/old.md
GIT_EDITOR=true hook_commit -v -e -m "Remove a path" >/dev/null 2>&1
expect "git commit -v with a leak in the diff allowed" 0 $?

echo "hooks tests: $passed passed, $failed failed"
reached_end=yes
[ "$failed" -eq 0 ]
