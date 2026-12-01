#!/bin/sh
# Tests for scripts/cleanup.sh, in throw-away repositories: sh scripts/test-cleanup.sh
set -u
# Isolation: hooks run with GIT_INDEX_FILE and other GIT_* variables pointing at the real
# repository; the throw-away repositories below must never see them.
for v in $(env | sed -n 's/^\(GIT_[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$v"; done
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

src=$(cd "$(dirname "$0")" && pwd)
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
# The developer's real gh must never run here: a broken script would act on GitHub. A stub
# comes first in PATH (not signed in), and gh's own settings are cleared.
unset GH_REPO GH_HOST GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN
mkdir -p "$work/ghstub"
printf '#!/bin/sh\necho "$*" >> "%s/gh-stub.log"\nexit 1\n' "$work" > "$work/ghstub/gh"
chmod +x "$work/ghstub/gh"
PATH="$work/ghstub:$PATH"; export PATH

passed=0
failed=0
ok()  { passed=$((passed + 1)); }
bad() { failed=$((failed + 1)); echo "FAIL: $1" >&2; }
check() { if eval "$2"; then ok; else bad "$1"; fi; } # check <description> <shell condition>
# Windows (Git Bash): "\" is a path separator, and a read-only folder does not stop rm; the
# tests that need those are skipped there, and counted.
skipped=0
skip() { skipped=$((skipped + $1)); echo "SKIP ($1 checks): $2" >&2; }
# Skips are for Windows only: read the system a second way (Windows sets OS=Windows_NT, also
# in Git Bash), so a broken switch cannot turn the safety checks off everywhere.
skips_allowed() { [ "${OS:-}" = Windows_NT ] || [ "$skipped" -eq 0 ]; }
on_windows=0
case $(uname -s) in MINGW*|MSYS*|CYGWIN*) on_windows=1 ;; esac
# A block that cannot run on Windows:
#   if off_windows <checks> <reason>; then ...; end_off_windows; fi
# On Windows it counts <checks> as skipped. Elsewhere the block runs, and end_off_windows
# fails if the block did not run exactly <checks> checks: a wrong skip count is noticed. A block
# is open until end_off_windows; the summary checks that none is left open (blocks_closed).
blocks_open=0
off_windows() {
    if [ "$on_windows" -eq 1 ]; then skip "$1" "$2"; return 1; fi
    blocks_open=$((blocks_open + 1)); block_checks=$1; block_start=$((passed + failed)); return 0
}
end_off_windows() {
    blocks_open=$((blocks_open - 1)); ran=$((passed + failed - block_start))
    [ "$ran" -eq "$block_checks" ] || bad "skip count: the block says $block_checks checks, it ran $ran"
}
blocks_closed() { [ "$blocks_open" -eq 0 ]; }

git init -q --bare "$work/remote.git"
mkdir -p "$work/r/scripts" && cd "$work/r" || exit 2
git init -q -b main
cp "$src/cleanup.sh" scripts/
printf '/target/\n/tests/corpus/\n/dist/\n' > .gitignore
echo tracked > kept.orig                      # tracked: never deleted, even with a junk name
git add -A && git commit -qm initial
git remote add origin "$work/remote.git" && git push -q origin main 2>/dev/null
git remote set-head origin main               # origin/HEAD exists in real clones

# Untracked files: only unambiguous junk outside ignored folders may go.
echo junk > a.orig; echo junk > b.rej; echo junk > .DS_Store
echo mine > c.bak; echo mine > 'd~'; mkdir -p sub && echo mine > sub/e.swp   # backups, editor files
echo mine > 'notes~old.txt'                   # not junk: "~" inside the name
echo "my notes" > notes.txt                   # unknown untracked file: user work
mkdir -p tests/corpus && echo real > tests/corpus/verbale.orig   # ignored: real documents
echo real > tests/corpus/contratto.pdf.p7m.bak
mkdir -p target dist && echo build > target/old.bak && echo build > dist/a.orig
# Branches.
git switch -q -c old && echo o > o.txt && git add o.txt && git commit -qm old
git switch -q main && git merge -q --ff-only old  # "old" is merged
git push -q origin main old 2>/dev/null          # merged branch also on the remote
git switch -q -c wa && git switch -q main        # merged, but checked out in a worktree below
git switch -q -c wip && echo w > w.txt && git add w.txt && git commit -qm wip
git switch -q main                               # "wip" is not merged
# Worktrees: never removed, whatever their state.
git worktree add -q "$work/wt-clean" wa 2>/dev/null
git worktree add -q --detach "$work/wt-detached" main 2>/dev/null
mkdir -p "$work/wt-clean/tests/corpus" && echo real > "$work/wt-clean/tests/corpus/doc.p7m"

# Dry run: lists, deletes nothing.
out=$(sh scripts/cleanup.sh --plan 2>&1); r=$?
check "dry run exits 0"                       '[ $r -eq 0 ]'
check "dry run lists junk files"              'printf "%s" "$out" | grep -q "a.orig"'
check "dry run lists merged branch"           'printf "%s" "$out" | grep -q "branch (merged): old"'
check "dry run lists backups for review"      'printf "%s" "$out" | grep -q "review.*c.bak"'
check "dry run lists unknown file for review" 'printf "%s" "$out" | grep -q "review.*notes.txt"'
check "--plan removes nothing it reports"     '! printf "%s" "$out" | grep -q "^removed "'
check "dry run deletes nothing"               '[ -f a.orig ] && git rev-parse -q --verify refs/heads/old >/dev/null'
check "dry run lists unmerged branch as kept" 'printf "%s" "$out" | grep -q "keep local branch (not merged): wip"'

# No confirmation options: the script removes junk files and merged branches and says what it did.
for opt in --yes "--yes --expect 3" "--expect 3" --apply "--plan --yes" "--plan x" "x --plan"; do
    sh scripts/cleanup.sh $opt >/dev/null 2>&1; r=$?
    check "$opt refused, nothing removed"     '[ $r -eq 2 ] && [ -f a.orig ] && git rev-parse -q --verify refs/heads/old >/dev/null'
done

# Never a question, also at a terminal: the script reads no input and does not look for one.
# (A "| while read" loop reads a pipe, not the keyboard.)
check "cleanup.sh reads no input"             '! grep -E "(^|[^a-z_])(read|head|cat|dd|tty)( |$)|sed [0-9]*q|-t [0-2]|/dev/(tty|stdin)" scripts/cleanup.sh | grep -v "| while IFS= read" | grep -q .'
# The read-only coherence auditor (and any agent) may only run the dry run, exactly.
calls=$(grep -oh "cleanup\.sh[^\`]*" "$src"/../.claude/agents/*.md 2>/dev/null)
check "agent prompts: cleanup.sh calls found"  '[ -n "$calls" ]'
check "agent prompts run cleanup.sh only with --plan" '! printf "%s\n" "$calls" | grep -vx "cleanup\.sh --plan" | grep -q .'

# Removal without a terminal and without a question.
out=$(sh scripts/cleanup.sh </dev/null 2>&1); r=$?
check "run exits 0"                         '[ $r -eq 0 ]'
# Every line is a report line: a question ("Proceed? [Y/n]", "Type 3 ...") would not match.
known='^(would remove|removed|keep|review|worktree|on GitHub|nothing to remove)'
check "no question asked: only report lines"  '! printf "%s\n" "$out" | grep -Ev "$known" | grep -q .'
check "removal run: no 'would remove' lines"   '! printf "%s" "$out" | grep -q "^would remove"'
check "says what it removed"                  'printf "%s" "$out" | grep -q "removed junk file: a.orig" && printf "%s" "$out" | grep -q "removed local branch (merged): old"'
check "junk files removed"                    '[ ! -e a.orig ] && [ ! -e b.rej ] && [ ! -e .DS_Store ]'
check "backups and editor files kept"         '[ -f c.bak ] && [ -f "d~" ] && [ -f sub/e.swp ] && [ -f "notes~old.txt" ]'
check "tracked file kept"                     '[ -f kept.orig ]'
check "unknown untracked file kept"           '[ -f notes.txt ]'
check "ignored folders untouched"             '[ -f tests/corpus/verbale.orig ] && [ -f tests/corpus/contratto.pdf.p7m.bak ] && [ -f target/old.bak ] && [ -f dist/a.orig ]'
check "merged local branch deleted"           '! git rev-parse -q --verify refs/heads/old >/dev/null'
check "unmerged branch kept"                  'git rev-parse -q --verify refs/heads/wip >/dev/null'
check "branch checked out in a worktree kept" 'git rev-parse -q --verify refs/heads/wa >/dev/null'
check "worktrees never removed"               '[ -f "$work/wt-clean/tests/corpus/doc.p7m" ] && [ -d "$work/wt-detached" ]'
check "worktrees listed"                      'printf "%s" "$out" | grep -q "worktree.*wt-detached"'
check "remote branch never deleted"           'git --git-dir="$work/remote.git" rev-parse -q --verify refs/heads/old >/dev/null'
check "remote merged branch reported as kept" 'printf "%s" "$out" | grep -q "on GitHub, merged (kept, nothing is deleted on GitHub): origin/old"'
check "no advice to delete on GitHub"         '! printf "%s" "$out" | grep -qi "delete it on GitHub"'
check "origin/HEAD is not a branch"           '! printf "%s" "$out" | grep -Eq "merged.*: origin(/HEAD)?\$"'

# An answer on standard input changes nothing: no question is read, removal still happens.
echo junk > n.orig
printf 'n\n' | sh scripts/cleanup.sh >/dev/null 2>&1
check "an 'n' on stdin is not read as an answer" '[ ! -e n.orig ]'
out=$(sh scripts/cleanup.sh 2>&1)
check "says when there is nothing to remove"  'printf "%s" "$out" | grep -q "^nothing to remove$"'
# GitHub is only read: with gh available and signed in, only "auth status" and "pr list" run.
mkdir -p "$work/ghshim"
printf '#!/bin/sh\necho "$*" >> "%s/gh.log"\necho "prompt=${GH_PROMPT_DISABLED:-} stdin=$(cat)" >> "%s/gh.log"\n[ "$1" = pr ] && echo "on GitHub, draft PR (not closed here): #1"\nexit 0\n' "$work" "$work" > "$work/ghshim/gh"
chmod +x "$work/ghshim/gh"; rm -f "$work/gh.log"
echo junk > q.orig
echo typed | PATH="$work/ghshim:$PATH" sh scripts/cleanup.sh >/dev/null 2>&1
check "gh called"                             '[ -s "$work/gh.log" ]'
check "gh only reads (auth status, pr list)"  '! grep -v "^prompt=" "$work/gh.log" | grep -Ev "^(auth status|pr list )" | grep -q .'
check "gh can never ask: no prompt, no stdin" '! grep "^prompt=" "$work/gh.log" | grep -vx "prompt=1 stdin=" | grep -q .'
check "the test stub stands in for the real gh" 'grep -q "^auth status" "$work/gh-stub.log"'

# Names git prints as they are (non-ASCII) or that look like options are removed whole.
echo junk > "citt$(printf '\303\240').orig"; echo junk > ./-x.orig
sh scripts/cleanup.sh >/dev/null 2>&1
check "non-ASCII junk name removed"           '[ ! -e "citt$(printf "\303\240").orig" ]'
check "junk name starting with - removed"     '[ ! -e ./-x.orig ]'

# A tag with the same name as a branch does not confuse the branch names.
git switch -q -c twin && echo t > t.txt && git add t.txt && git commit -qm twin
git switch -q main && git merge -q --ff-only twin && git tag twin && git tag main
git switch -q -c elsewhere
out=$(sh scripts/cleanup.sh 2>&1); r=$?
check "same-named tag: merged branch removed" '[ $r -eq 0 ] && ! git rev-parse -q --verify refs/heads/twin >/dev/null'
check "same-named tag: main kept"             'git rev-parse -q --verify refs/heads/main >/dev/null && ! printf "%s" "$out" | grep -q "heads/"'
git switch -q main; git branch -q -D elsewhere; git tag -d twin main >/dev/null
# A tag "main" on an unmerged commit must not make that commit count as merged, and an
# unmerged branch with a same-named tag is still listed by its name.
git switch -q -c feat && echo f > f.txt && git add f.txt && git commit -qm feat
git tag main feat && git tag wip wip && git switch -q main
out=$(sh scripts/cleanup.sh --plan 2>&1)
check "tag main elsewhere: unmerged branch kept" 'printf "%s" "$out" | grep -q "keep local branch (not merged): feat"'
check "tag main elsewhere: no ambiguity"      '! printf "%s" "$out" | grep -qi "ambiguous"'
check "unmerged branch with same-named tag"   'printf "%s" "$out" | grep -q "keep local branch (not merged): wip$"'
git tag -d main wip >/dev/null; git branch -q -D feat
# The current branch keeps its name when a tag has the same name.
git switch -q -c cur && git tag cur
out=$(sh scripts/cleanup.sh --plan 2>&1)
check "same-named tag: current branch said as checked out here" 'printf "%s" "$out" | grep -q "keep branch (checked out here): cur$"'
git switch -q main; git branch -q -D cur; git tag -d cur >/dev/null

# Names git has to quote (backslash, double quote): never removed, listed on one line.
if off_windows 4 "names with a backslash cannot exist on Windows"; then
echo mine > 'odd\nname.txt'; echo junk > 'odd\name.orig'
out=$(sh scripts/cleanup.sh 2>&1)
check "quoted name: junk not removed"         '[ -f "odd\\name.orig" ]'
check "quoted name: not reported as removed"  '! printf "%s\n" "$out" | grep -q "^removed junk file: .*odd"'
check "quoted name: listed for review"        'printf "%s\n" "$out" | grep -q "^review (special characters, not removed): .*odd.*name.orig"'
check "quoted name: printed on one line"      'printf "%s\n" "$out" | grep -q "^review.*odd.*nname.txt"'
rm -f 'odd\nname.txt' 'odd\name.orig'
end_off_windows
fi

# Names that must not be expanded, split or matched loosely.
echo junk > 'my file.orig'; echo mine > plan.orig.txt; echo junk > '*.orig'
sh scripts/cleanup.sh >/dev/null 2>&1
check "name with a space removed whole"       '[ ! -e "my file.orig" ] && [ ! -e my ]'
check "junk rule anchored at the end"         '[ -f plan.orig.txt ]'
check "star name not expanded to tracked files" '[ -f kept.orig ] && [ ! -e "*.orig" ]'
# tests/corpus/ is protected even when its ignore line is missing (old checkout, rebase).
mkdir -p tests/out
echo real > tests/out/report.orig; echo build > target/b.orig
printf '\n' > .gitignore
# Names git has to quote, inside protected folders: not even printed (reports are public).
# (On Windows these names are stored differently and git's quoting is not exercised; the
# check still runs there.)
for d in tests/corpus tests/out target; do echo real > "$d/Mario \"Rossi\" Test.p7m"; done
out=$(sh scripts/cleanup.sh --plan 2>&1)
check "quoted names in protected folders not printed" '! printf "%s" "$out" | grep -Eq "tests/corpus|tests/out|target/"'
out=$(sh scripts/cleanup.sh 2>&1)
check "protected folders not printed in a removal run" '! printf "%s" "$out" | grep -Eq "tests/corpus|tests/out|target/"'
check "corpus protected without the ignore line" '[ -f tests/corpus/verbale.orig ]'
check "tests/out protected without the ignore line" '[ -f tests/out/report.orig ]'
check "target protected without the ignore line" '[ -f target/b.orig ]'
git checkout -q -- .gitignore
# Detached HEAD: no garbage branch names, no failure.
git switch -q --detach main
out=$(sh scripts/cleanup.sh --plan 2>&1); r=$?
check "detached HEAD: exit 0"                 '[ $r -eq 0 ]'
check "detached HEAD: no fake branch"         '! printf "%s" "$out" | grep -q "(HEAD"'
git switch -q main

# The branch checked out here is not "in a worktree".
git branch fresh main
git switch -q fresh
out=$(sh scripts/cleanup.sh --plan 2>&1)
check "current branch: said as checked out here" 'printf "%s" "$out" | grep -q "keep branch (checked out here): fresh"'
git switch -q main

# Run from another branch: main is never deleted.
git switch -q wip
sh scripts/cleanup.sh >/dev/null 2>&1
check "main kept when run from another branch" 'git rev-parse -q --verify refs/heads/main >/dev/null'
git switch -q main

# A branch just created at main, with no commit of its own, is removed (audit 0003, F6). It
# looks the same as a branch fast-forwarded into main, and it holds no commit that main lacks.
git branch born main
out=$(sh scripts/cleanup.sh --plan 2>&1)
check "branch created at main: listed for removal" 'printf "%s\n" "$out" | grep -q "^would remove local branch (merged): born$"'
out=$(sh scripts/cleanup.sh 2>&1); r=$?
check "branch created at main: removed"       '[ $r -eq 0 ] && printf "%s\n" "$out" | grep -q "^removed local branch (merged): born$" && ! git rev-parse -q --verify refs/heads/born >/dev/null'

# Detached HEAD at a commit that no branch holds: cleanup.sh does not touch HEAD or that
# commit, lists only real branches as not merged, and still removes merged branches.
git switch -q --detach main && echo d > d.txt && git add d.txt && git commit -qm detached
head=$(git rev-parse HEAD)
git branch gone main
out=$(sh scripts/cleanup.sh 2>&1); r=$?
check "detached unmerged HEAD: exit 0, merged branch removed" '[ $r -eq 0 ] && ! git rev-parse -q --verify refs/heads/gone >/dev/null'
check "detached unmerged HEAD: HEAD and its commit kept" '! git symbolic-ref -q HEAD >/dev/null && [ "$(git rev-parse HEAD)" = "$head" ] && [ -f d.txt ]'
check "detached unmerged HEAD: only real branches listed" 'printf "%s\n" "$out" | grep -q "^keep local branch (not merged): wip$" && ! printf "%s\n" "$out" | grep -q "(HEAD"'
git switch -q main

# Inside a hook (temporary index): refuse, delete nothing.
echo junk > f.orig
# env: a variable put before a shell function would stay set for the rest of this file.
env GIT_INDEX_FILE="$work/other-index" sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
check "refuses with an inherited GIT_INDEX_FILE" '[ $r -eq 2 ] && [ -f f.orig ]'
env GIT_DIR="$work/r/.git" sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
check "refuses with an inherited GIT_DIR"     '[ $r -eq 2 ] && [ -f f.orig ]'
env GIT_WORK_TREE="$work/r" sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
check "refuses with an inherited GIT_WORK_TREE" '[ $r -eq 2 ] && [ -f f.orig ]'
check "no git variable left set by the tests" '[ -z "${GIT_DIR:-}${GIT_INDEX_FILE:-}${GIT_WORK_TREE:-}" ]'
(cd "$work" && sh "$work/r/scripts/cleanup.sh" >/dev/null 2>&1); r=$?
check "outside a repository: exit 2"          '[ $r -eq 2 ]'
check "unknown option refused"                '! sh scripts/cleanup.sh --force >/dev/null 2>&1'

# A removal that fails is reported in the exit status.
if off_windows 1 "a read-only folder does not stop rm on Windows"; then
mkdir -p locked && echo junk > locked/g.orig && chmod 555 locked
sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
chmod 755 locked
check "failed removal: exit 1"                '[ $r -eq 1 ] && [ -f locked/g.orig ]'
end_off_windows
fi
rm -rf locked f.orig

# A branch merged into main is removed even when HEAD is on a branch that lacks it.
git switch -q -c side main~1 2>/dev/null || git switch -q -c side main
git switch -q -c merged-later main && echo m > m.txt && git add m.txt && git commit -qm m
git switch -q main && git merge -q --ff-only merged-later && git switch -q side
out=$(sh scripts/cleanup.sh 2>&1); r=$?
check "merged into main, not into HEAD: removed" '[ $r -eq 0 ] && ! git rev-parse -q --verify refs/heads/merged-later >/dev/null'
git switch -q main

# Race: a branch merged when listed gets a new commit before it is deleted. It is checked
# again just before deletion, so it is kept. The listing comes before the GitHub section and
# the deletion after it, so a gh stand-in adds the commit in between: no seam in cleanup.sh.
# Variant 2 adds a tag with the branch's name at main and a tag "main" at the new commit: a
# check with short names would read the tags and delete the branch.
mkdir -p "$work/raceshim"
cat > "$work/raceshim/gh" <<'SHIM'
#!/bin/sh
# Signed in. On "pr list", move the branch named in RACE_BRANCH to a new commit.
[ "$1" = pr ] || exit 0
b=$RACE_BRANCH
new=$(git commit-tree -p "refs/heads/$b" -m race "refs/heads/$b^{tree}") || exit 1
git update-ref "refs/heads/$b" "$new" || exit 1
if [ "$RACE_TAGS" -eq 1 ]; then git tag "$b" refs/heads/main && git tag main "$new"; fi
exit 0
SHIM
chmod +x "$work/raceshim/gh"
for variant in 1 2; do
    git branch "racer$variant" main
    out=$(env RACE_BRANCH="racer$variant" RACE_TAGS=$((variant - 1)) PATH="$work/raceshim:$PATH" sh scripts/cleanup.sh 2>&1); r=$?
    check "race $variant: listed as merged, then kept" 'printf "%s\n" "$out" | grep -q "^keep branch (no longer merged into main, or git refused): racer$variant$"'
    check "race $variant: not removed, exit 1"   '[ $r -eq 1 ] && ! printf "%s\n" "$out" | grep -q "^removed local branch (merged): racer$variant$"'
    check "race $variant: new commit still on the branch" '[ "$(git log -1 --format=%s "refs/heads/racer$variant" 2>/dev/null)" = race ]'
    git branch -q -D "racer$variant"; git tag -d "racer$variant" main >/dev/null 2>&1
done

# Without a local main there is nothing to compare with: stop before removing anything.
git branch -q -m main trunk
echo junk > h.orig
sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
check "no local main: exit 2, nothing removed" '[ $r -eq 2 ] && [ -f h.orig ]'
git branch -q -m trunk main; rm -f h.orig
# A tag called "main" is not the branch main: without the branch, stop.
git branch -q -m main trunk; git tag main trunk
echo junk > h.orig
sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
check "only a tag main: exit 2, nothing removed" '[ $r -eq 2 ] && [ -f h.orig ]'
git tag -d main >/dev/null; git branch -q -m trunk main; rm -f h.orig

# Case-insensitive file systems (macOS, Windows): a protected folder spelled differently on
# disk is still protected. Fresh repository, so the folder exists only in that spelling.
mkdir -p "$work/c" && cd "$work/c" && git init -q -b main && mkdir -p scripts && cp "$src/cleanup.sh" scripts/
git add -A && git commit -qm init
mkdir -p tests/Corpus tests/OUT TARGET && echo real > tests/Corpus/x.orig && echo real > tests/OUT/r.orig && echo build > TARGET/b.orig
echo junk > y.orig
sh scripts/cleanup.sh >/dev/null 2>&1; r=$?
check "case test: the cleanup really ran"     '[ $r -eq 0 ] && [ ! -e y.orig ]'
check "protection ignores letter case"        '[ -f tests/Corpus/x.orig ] && [ -f tests/OUT/r.orig ] && [ -f TARGET/b.orig ]'

# Ignored .DS_Store files (owner's decision, 2026-12-01, audit 0014, F4): removed outside ignored
# and protected folders, also in untracked ones; kept under any ignored or protected folder, also
# one that holds a tracked file. Fresh repository, where .gitignore names .DS_Store.
mkdir -p "$work/d" && cd "$work/d" && git init -q -b main && mkdir -p scripts
cp "$src/cleanup.sh" scripts/
printf '.DS_Store\n*.DS_Store\n_DS_Store\n/build/\n/sub/cache/\n/starred/*\n*.log\n' > .gitignore
mkdir -p sub/cache tests/out tests/corpus Target build/x fresh mixed keep starred
echo t > sub/t; echo t > tests/out/t; echo t > tests/corpus/t; echo t > Target/t; echo t > keep/t
echo t > build/x/t
git add -A && git add -f build/x/t && git commit -qm init   # a tracked file in an ignored folder
for d in . sub sub/cache tests/out tests/corpus Target build build/x fresh mixed starred; do
    echo junk > "$d/.DS_Store"
done
echo mine > fresh/x.log                       # a folder of ignored files only
echo mine > sub/notes.DS_Store                # ignored, the name ends in .DS_Store
echo mine > sub/.DS_Store.log                 # ignored, the name starts with .DS_Store
echo mine > sub/_DS_Store                     # ignored, another first character
echo mine > mixed/notes.txt                   # an untracked folder with other files
mkdir "caff$(printf '\303\250')" ./-x           # a name git prints as it is; one like an option
echo junk > "caff$(printf '\303\250')/.DS_Store"; echo junk > ./-x/.DS_Store
mkdir keep/.DS_Store && echo mine > keep/.DS_Store/x   # a folder of that name, beside tracked files
out=$(sh scripts/cleanup.sh --plan 2>&1); r=$?
check "ignored .DS_Store: --plan lists them"  '[ $r -eq 0 ] &&
    printf "%s\n" "$out" | grep -qx "would remove junk file: .DS_Store" &&
    printf "%s\n" "$out" | grep -qx "would remove junk file: sub/.DS_Store"'
check "ignored .DS_Store: --plan removes none" '[ -f .DS_Store ] && [ -f sub/.DS_Store ]'
out=$(sh scripts/cleanup.sh 2>&1); r=$?
check "ignored .DS_Store: removed beside tracked files" '[ $r -eq 0 ] && [ ! -e .DS_Store ] && [ ! -e sub/.DS_Store ]'
check "ignored .DS_Store: the removal is said" 'printf "%s\n" "$out" | grep -qx "removed junk file: sub/.DS_Store"'
check "ignored .DS_Store: removed in a folder of ignored files only" '[ ! -e fresh/.DS_Store ] && [ -f fresh/x.log ]'
check "ignored .DS_Store: removed in an untracked folder" '[ ! -e mixed/.DS_Store ] && [ -f mixed/notes.txt ]'
check "ignored .DS_Store: removed under a non-ASCII name" '[ ! -e "caff$(printf "\303\250")/.DS_Store" ]'
check "ignored .DS_Store: removed under a name starting with -" '[ ! -e ./-x/.DS_Store ]'
check "ignored .DS_Store: kept in an ignored folder" '[ -f build/.DS_Store ]'
check "ignored .DS_Store: kept in an ignored folder with a tracked file" '[ -f build/x/.DS_Store ]'
check "ignored .DS_Store: kept in protected folders" '[ -f tests/out/.DS_Store ] &&
    [ -f tests/corpus/.DS_Store ] && [ -f Target/.DS_Store ]'
check "ignored .DS_Store: a folder of that name is kept" '[ -f keep/.DS_Store/x ]'
check "ignored .DS_Store: other ignored names are kept" '[ -f sub/notes.DS_Store ] && [ -f sub/.DS_Store.log ] &&
    [ -f sub/_DS_Store ]'
check "ignored .DS_Store: kept in an ignored folder under a tracked one" '[ -f sub/cache/.DS_Store ]'
check "ignored .DS_Store: kept in a folder whose contents are ignored" '[ -f starred/.DS_Store ]'
# When git check-ignore fails (not 0, not 1), the file stays, is listed for review, and the run
# ends with exit 1.
real_git=$(command -v git)
mkdir -p "$work/cishim"
printf '#!/bin/sh\ncase "$1" in check-ignore) exit 128 ;; esac\nexec "%s" "$@"\n' "$real_git" \
    > "$work/cishim/git"
chmod +x "$work/cishim/git"
echo junk > sub/.DS_Store; echo junk > .DS_Store   # the top file needs no check-ignore: removed
out=$(PATH="$work/cishim:$PATH" sh scripts/cleanup.sh 2>&1); r=$?
check "ignored .DS_Store: kept when check-ignore fails, exit 1" '[ $r -eq 1 ] && [ -f sub/.DS_Store ] &&
    [ ! -e .DS_Store ] &&
    printf "%s\n" "$out" | grep -qx "review (git check-ignore failed, not removed): sub/.DS_Store"'
echo junk > .DS_Store                         # something to remove too: --plan ends after its list
r=$(PATH="$work/cishim:$PATH" sh scripts/cleanup.sh --plan >/dev/null 2>&1; echo $?)
check "ignored .DS_Store: --plan says exit 1 when check-ignore fails" '[ "$r" = 1 ] && [ -f sub/.DS_Store ] &&
    [ -f .DS_Store ]'
rm -f sub/.DS_Store .DS_Store
# When git ls-files fails, nothing it listed is removed: a review line, exit 1. The stand-in fails
# the listing of ignored files, or of untracked files, after it prints the listing.
mkdir -p "$work/lsshim"
cat > "$work/lsshim/git" <<SHIM
#!/bin/sh
ls=no; ig=no
for a in "\$@"; do case "\$a" in ls-files) ls=yes ;; --ignored) ig=yes ;; esac; done
# It prints the real listing first, so the script must drop what a failed run printed.
[ "\$ls" = yes ] && [ "\$ig" = "\$LS_FAIL" ] && { "$real_git" "\$@"; exit 128; }
exec "$real_git" "\$@"
SHIM
chmod +x "$work/lsshim/git"
echo junk > sub/.DS_Store
out=$(LS_FAIL=yes PATH="$work/lsshim:$PATH" sh scripts/cleanup.sh 2>&1); r=$?
check "ignored .DS_Store: a failing listing of ignored files, exit 1" '[ $r -eq 1 ] && [ -f sub/.DS_Store ] &&
    printf "%s\n" "$out" | grep -qx "review (git ls-files failed, ignored files not checked)"'
echo junk > sub/a.orig
out=$(LS_FAIL=no PATH="$work/lsshim:$PATH" sh scripts/cleanup.sh 2>&1); r=$?
check "junk: a failing listing of untracked files, exit 1" '[ $r -eq 1 ] && [ -f sub/a.orig ] &&
    printf "%s\n" "$out" | grep -qx "review (git ls-files failed, untracked files not checked)"'
rm -f sub/.DS_Store sub/a.orig
if off_windows 1 "a colon is not valid in a Windows name"; then
    # git check-ignore reads a pathspec: a folder name starting with : is asked as ./:x/.
    printf '/:x/\n' >> .gitignore && mkdir -p :x && echo mine > :x/data && echo junk > :x/.DS_Store
    sh scripts/cleanup.sh >/dev/null 2>&1
    check "ignored .DS_Store: kept in an ignored folder named :x" '[ -f :x/.DS_Store ]'
    end_off_windows
fi
if off_windows 1 "names with a double quote cannot exist on Windows"; then
    # A name git quotes inside a protected folder is not even printed (reports are public).
    for d in 'tests/corpus/p"q1' 'tests/Out/p"q2' 'Target/p"q3'; do
        mkdir -p "$d" && echo junk > "$d/.DS_Store"
    done
    out=$(sh scripts/cleanup.sh --plan 2>&1; sh scripts/cleanup.sh 2>&1)
    check "ignored .DS_Store: quoted names in protected folders not printed" '[ -f "Target/p\"q3/.DS_Store" ] &&
        ! printf "%s\n" "$out" | grep -qF "p\\\"q"'
    end_off_windows
fi
if off_windows 2 "names with a double quote cannot exist on Windows"; then
    mkdir -p 'q"d' && echo junk > 'q"d/.DS_Store'
    out=$(sh scripts/cleanup.sh 2>&1)
    check "ignored .DS_Store: a quoted name is kept, and no removal is said" '[ -f "q\"d/.DS_Store" ] &&
        ! printf "%s\n" "$out" | grep -q "^removed junk file:.*q"'
    check "ignored .DS_Store: a quoted name is listed for review" 'printf "%s\n" "$out" |
        grep -qxF "review (special characters, not removed): \"q\\\"d/.DS_Store\""'
    end_off_windows
fi

# skip itself, on every system: it adds the number of checks it is given.
# The self-tests below print what they check, or their exit status, as their last command. On
# macOS, sh is bash 3.2. It ends a subshell with status 0 when set -u stops it inside $(( )). A
# subshell that stops early prints nothing, so it is never read as a pass.
r=$( skipped=4; skip 3 "self-test" 2>/dev/null; [ "$skipped" -eq 7 ]; echo $? )
check "skip adds the checks it is given"      '[ "$r" = 0 ]'
# off_windows and end_off_windows, on every system. On Windows off_windows skips the block and
# counts its checks; elsewhere the block runs and is open until end_off_windows. end_off_windows
# fails a block that ran another number of checks than it states, and a failed check counts as
# run. Before these tests, removing its count check left every run green (audit 0014, F1).
got=$( on_windows=1; skipped=1; blocks_open=2; off_windows 3 "self-test" 2>/dev/null
       echo "$? $skipped $blocks_open" )
check "off_windows on Windows skips the block" '[ "$got" = "1 4 2" ]'
got=$( on_windows=0; skipped=0; blocks_open=0; off_windows 3 "self-test" 2>/dev/null
       echo "$? $skipped $blocks_open" )
check "off_windows elsewhere opens the block" '[ "$got" = "0 0 1" ]'
got=$( on_windows=0; blocks_open=2; off_windows 3 "self-test" 2>/dev/null; echo "$blocks_open" )
check "off_windows: a block inside two makes three" '[ "$got" = 3 ]'
# off_case <stated> <passed in the block> <failed in the block> <earlier passed> <earlier failed>
#          <blocks open before>: prints the failures added and the change of the open count
off_case() {
    ( on_windows=0; passed=$4; failed=$5; blocks_open=$6; off_windows "$1" "self-test"
      [ "$blocks_open" -eq $(($6 + 1)) ] || echo "off_windows: $6 open became $blocks_open" >&2
      passed=$((passed + $2)); failed=$((failed + $3)); end_off_windows 2>/dev/null
      echo "$((failed - $3 - $5)) $((blocks_open - $6))" )
}
check "end_off_windows: the stated number passes" '[ "$(off_case 3 3 0 0 0 0)" = "0 0" ]'
check "end_off_windows: fewer checks fail"    '[ "$(off_case 3 2 0 0 0 0)" = "1 0" ]'
check "end_off_windows: more checks fail"     '[ "$(off_case 3 4 0 0 0 0)" = "1 0" ]'
check "end_off_windows: a failed check counts" '[ "$(off_case 2 1 1 5 3 0)" = "0 0" ]'
check "end_off_windows: inside a block, it stays open" '[ "$(off_case 3 3 0 0 0 1)" = "0 0" ]'
check "end_off_windows: with no block open, -1 is left" '[ "$(off_case 3 3 0 0 0 -1)" = "0 0" ]'
# This records the assumption about the shell that the self-tests rely on.
r=$( f() { exit 0; }; f; echo 0 )
check "self-tests: the shell prints nothing from a subshell that stops early" '[ "$r" != 0 ]'
# The same over a grid, against an expectation written another way; the cases are counted.
grid_bad=0; grid_n=0
for bs in 0 1 2 3; do for bp in 0 1 2 3 4; do for bf in 0 1; do for be in 0 5; do for bk in 0 3; do
for bo in -1 0 2; do
    grid_n=$((grid_n + 1))
    if [ "$((bp + bf))" = "$bs" ]; then want="0 0"; else want="1 0"; fi
    got=$(off_case "$bs" "$bp" "$bf" "$be" "$bk" "$bo" 2>"$work/off.err")
    if [ "$got" != "$want" ] || [ -s "$work/off.err" ]; then
        grid_bad=$((grid_bad + 1))
        echo "end_off_windows grid: stated=$bs ran=$bp+$bf earlier=$be/$bk/$bo gives $got" >&2
    fi
done; done; done; done; done; done
check "end_off_windows: 480 cases of the grid" '[ $grid_bad -eq 0 ] && [ $grid_n -eq 480 ]'
# The FAIL message names both counts.
( on_windows=0; passed=0; failed=0; off_windows 3 "self-test"; passed=2
  end_off_windows 2>"$work/off.err" )
printf '%s\n' 'FAIL: skip count: the block says 3 checks, it ran 2' | cmp -s - "$work/off.err"; r=$?
check "end_off_windows: the FAIL message names the counts" '[ "$r" = 0 ]'
# blocks_closed, on every system: a block left open, or closed twice, fails the run.
r=$( blocks_open=0; blocks_closed; echo $? )
check "blocks: none open passes"              '[ "$r" = 0 ]'
r=$( blocks_open=1; blocks_closed; echo $? )
check "blocks: a block left open fails"       '[ "$r" = 1 ]'
r=$( blocks_open=-1; blocks_closed; echo $? )
check "blocks: a block closed twice fails"    '[ "$r" = 1 ]'
grid_bad=0; grid_n=0
for go in -2 -1 0 1 2; do
    grid_n=$((grid_n + 1))
    r=$( blocks_open=$go; blocks_closed; echo $? )
    case "$go" in 0) want=0 ;; *) want=1 ;; esac
    if [ "$r" != "$want" ]; then
        grid_bad=$((grid_bad + 1)); echo "blocks grid: open=$go gives $r" >&2
    fi
done
check "blocks: 5 cases of the grid"           '[ $grid_bad -eq 0 ] && [ $grid_n -eq 5 ]'

# The guard of the summary, on every system: it fails a skip outside Windows and passes one on
# Windows. On macOS and Linux OS is not set at all.
r=$( unset OS; skipped=1; skips_allowed; echo $? )
check "guard: a skip with OS unset fails"     '[ "$r" = 1 ]'
r=$( OS=; skipped=1; skips_allowed; echo $? )
check "guard: a skip outside Windows fails"   '[ "$r" = 1 ]'
r=$( OS=; skipped=5; skips_allowed; echo $? )
check "guard: five skips outside Windows fail" '[ "$r" = 1 ]'
r=$( OS=Linux; skipped=1; skips_allowed; echo $? )
check "guard: a skip on another system fails" '[ "$r" = 1 ]'
r=$( OS=Windows_NT; skipped=1; skips_allowed; echo $? )
check "guard: a skip on Windows passes"       '[ "$r" = 0 ]'
r=$( OS=; skipped=0; skips_allowed; echo $? )
check "guard: no skip passes"                 '[ "$r" = 0 ]'
# The same over a grid of values, against an expectation written another way; the cases are
# counted.
grid_bad=0; grid_n=0
for gk in 0 1 2 5; do for gs in unset '' Linux Windows Windows_NT; do
    grid_n=$((grid_n + 1))
    r=$( skipped=$gk; if [ "$gs" = unset ]; then unset OS; else OS=$gs; fi
         skips_allowed; echo $? )
    case "$gk,$gs" in 0,*|*,Windows_NT) want=0 ;; *) want=1 ;; esac
    if [ "$r" != "$want" ]; then
        grid_bad=$((grid_bad + 1)); echo "guard grid: skipped=$gk OS=$gs gives $r" >&2
    fi
done; done
check "guard: 20 cases of the grid"           '[ $grid_bad -eq 0 ] && [ $grid_n -eq 20 ]'
# The exit trap of test-scripts.sh, which checks the traps of all three script tests. A run
# cannot check its own trap: if that trap kept status 0, its run would exit 0 even with a FAIL.
# So this suite checks it too, with the lines of test-scripts.sh, as test-scripts.sh does.
grid_bad=0; grid_n=0
for eb in 'exit 0' 'exit 1' 'failed=0; reached_end=yes; [ "$failed" -eq 0 ]' \
          'failed=1; reached_end=yes; [ "$failed" -eq 0 ]'; do
    grid_n=$((grid_n + 1))
    case "$eb" in exit*) want=2 ;; failed=0*) want=0 ;; *) want=1 ;; esac
    mkdir -p "$work/ec"
    { echo 'set -u'; echo "work='$work/ec'"
      grep -x 'reached_end=no' "$src/test-scripts.sh"
      awk '/^on_exit\(\) \{$/ { on = 1 } on { print } on && /^\}$/ { on = 0 }' \
          "$src/test-scripts.sh"
      grep '^trap ' "$src/test-scripts.sh"; printf '%s\n' "$eb"; } > "$work/exit_case.sh"
    r=$(sh "$work/exit_case.sh" 2>/dev/null; r=$?
        if [ -d "$work/ec" ]; then echo "$r kept"; else echo "$r"; fi)
    if [ "$r" != "$want" ]; then
        grid_bad=$((grid_bad + 1)); echo "exit grid: body '$eb' gives $r" >&2
    fi
done
check "exit trap of test-scripts.sh: 4 cases"  '[ $grid_bad -eq 0 ] && [ $grid_n -eq 4 ]'
# The same self-read checks as test-scripts.sh runs on each suite, here on test-scripts.sh: a
# second on_exit there would replace the trap of the run that checks it.
es="$src/test-scripts.sh"
r=$( [ "$(tail -n 2 "$es" | head -n 1)" = reached_end=yes ] &&
     [ "$(grep -cx 'reached_end=yes' "$es")" = 1 ] && [ "$(grep -cx 'reached_end=no' "$es")" = 1 ] &&
     [ "$(grep -c '^[[:space:]]*trap[[:space:]]' "$es")" = 1 ] &&
     [ "$(grep -c 'on_exit *()' "$es")" = 1 ] && [ "$(grep -c '^trap on_exit EXIT$' "$es")" = 1 ]
     echo $? )
check "exit trap of test-scripts.sh: one on_exit, one trap, reached_end=yes last" '[ "$r" = 0 ]'
# The summary runs them: the last two checks before the summary line are the guards. A run
# cannot see its own summary, so this reads the script.
last=$(awk '/^echo "cleanup tests:/ { print before; print last } NF { before = last; last = $0 }' \
    "$src/test-cleanup.sh")
want="check \"every block ended in end_off_windows\" 'blocks_closed'
check \"no skipped checks outside Windows\"     'skips_allowed'"
check "guard: the summary runs them"          '[ "$last" = "$want" ]'
# The last line turns failures into the exit status, which the hooks and CI read.
end=$(tail -n 1 "$src/test-cleanup.sh")
check "the last line gives the exit status"   '[ "$end" = "[ \"\$failed\" -eq 0 ]" ]'

check "every block ended in end_off_windows" 'blocks_closed'
check "no skipped checks outside Windows"     'skips_allowed'

echo "cleanup tests: $passed passed, $failed failed, $skipped skipped"
reached_end=yes
[ "$failed" -eq 0 ]
