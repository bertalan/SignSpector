#!/bin/sh
# Tests for scripts/make-fixtures.sh, in a throw-away folder: sh scripts/test-make-fixtures.sh
# They also check the committed files in tests/fixtures/ against a new run (read only).
# They need OpenSSL 3.2 or later, chosen as the script chooses it: $OPENSSL, else Homebrew
# openssl@3, else openssl in PATH. Without it the run stops with exit 2: it never passes
# without checking.
set -u
# Byte-wise sorting and matching: the file list below is compared in this order.
export LC_ALL=C
# Isolation: hooks run with GIT_INDEX_FILE and other GIT_* variables pointing at the real
# repository; the throw-away repository below must never see them.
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
    [ ! -d "$work/noread/out" ] || chmod 700 "$work/noread/out" # mode 300 there: see noread
    rm -rf "$work"
    if [ "$reached_end" != yes ]; then echo "FAIL: the run stopped before its end" >&2; exit 2; fi
    exit "$rc"
}
trap on_exit EXIT

passed=0
failed=0
ok()  { passed=$((passed + 1)); }
bad() { failed=$((failed + 1)); printf 'FAIL: %s\n' "$1" >&2; }
check() { if eval "$2"; then ok; else bad "$1"; fi; } # check <description> <shell condition>

# The OpenSSL of the checks: the same choice as the script makes.
if [ -z "${OPENSSL:-}" ]; then
    prefix=$(brew --prefix openssl@3 2>/dev/null) && [ -x "$prefix/bin/openssl" ] &&
        OPENSSL=$prefix/bin/openssl || OPENSSL=openssl
fi
case $("$OPENSSL" version 2>/dev/null) in
    "OpenSSL 3."[2-9]*|"OpenSSL 3."[1-9][0-9]*|"OpenSSL "[4-9]*|"OpenSSL "[1-9][0-9]*) ;;
    *) echo "Error: cannot test: OpenSSL 3.2 or later is needed, not found as '$OPENSSL'" >&2
       exit 2 ;;
esac
real=$(command -v "$OPENSSL") || exit 2
# The script must choose its own OpenSSL in the runs below: an exported OPENSSL never reaches it.
o=$OPENSSL; unset OPENSSL; OPENSSL=$o
# The checks never read the system configuration either.
OPENSSL_CONF=/dev/null; export OPENSSL_CONF

# wrapper <path> <version text or ""> <subcommand that fails or ""> [<subcommand that signals>
# [<signal>]]: an openssl that logs each call to <path>.log, answers "version" with the text,
# fails on the first subcommand, sends the signal (TERM if none) to its caller on the second, and
# runs the real one for the rest. When PLANT names a path, its first ts call puts something
# there, as another program could while the script runs: by PLANT_AS, a file with "theirs" in
# it (file, the default), an empty folder (dir), or a link to the folder PLANT_TO (link).
# After each genpkey it logs the folder it ran in and the modes of the key file and its folder.
wrapper() {
    mkdir -p "$(dirname "$1")"
    cat > "$1" <<EOF
#!/bin/sh
echo "\$*" >> "$1.log"
if [ "\$1" = version ] && [ -n "$2" ]; then echo "$2"; exit 0; fi
if [ "\$1" = "$3" ]; then echo "openssl stub: \$1 fails" >&2; exit 1; fi
if [ "\$1" = "${4:-}" ]; then kill -${5:-TERM} \$PPID; fi
if [ "\$1" = ts ] && [ -n "\${PLANT:-}" ] && [ ! -e "\$PLANT" ] && [ ! -L "\$PLANT" ]; then
    mkdir -p "\$(dirname "\$PLANT")"
    case \${PLANT_AS:-file} in
        dir) mkdir "\$PLANT" ;;
        link) ln -s "\$PLANT_TO" "\$PLANT" ;;
        *) echo theirs > "\$PLANT" ;;
    esac
fi
"$real" "\$@" || exit \$?
if [ "\$1" = genpkey ]; then
    echo "dir: \$(pwd -P)" >> "$1.modes"
    prev=
    for a in "\$@"; do
        if [ "\$prev" = -out ]; then ls -ld "\$(dirname "\$a")" "\$a" >> "$1.modes"; fi
        prev=\$a
    done
fi
EOF
    chmod +x "$1"
}

# run <name> <out> [VAR=value...]: runs the script with OUT=<out>, in an empty current folder,
# HOME and TMPDIR, without the system OpenSSL configuration. Sets rc; output in $work/<name>/.
# The shell is $ut: sh, unless a check sets it. $shells: sh, and dash when there is one.
# env starts the script here and in some checks below. It may reopen a closed descriptor 0, 1
# or 2, but it leaves open ones as they are, and none of these runs closes one. So only the
# closed-descriptor checks start the script without env (see there).
ut=sh
shells=sh; if command -v dash > /dev/null; then shells="sh dash"; fi
[ "$shells" != sh ] || echo "note: dash not found: the checks for each shell run under sh only" >&2
run() {
    d=$work/$1; o=$2; shift 2
    mkdir -p "$d/cwd" "$d/home" "$d/tmp"
    (cd "$d/cwd" && env HOME="$d/home" TMPDIR="$d/tmp" OPENSSL_CONF="$work/no-such.cnf" "$@" \
        "$ut" "$src/make-fixtures.sh" "$o" > "$d/stdout" 2> "$d/stderr")
    rc=$?
}
empty() { [ -d "$1" ] && [ -z "$(ls -A "$1")" ]; }

# --- Usage and refusals -----------------------------------------------------------------------
# The OUT grid. A folder named . or .. would stop the walk that removes the folders made for OUT,
# and a newline would hide a folder from it. Such an OUT is refused with exit 2 and a message,
# before anything is made: the current folder stays empty, and no key is made. Other names with
# dots, or a dot at the start or the end of a name, are not refused. The expectation is written
# another way: split on /, look for a component . or .., or a newline. The wrapper fails at
# genpkey, so an OUT that is not refused stops there, with genpkey in its log, before OUT is made.
# ABS stands for an absolute folder in the work folder; \n for a newline.
nl='
'
refusal() { # refusal <OUT>: prints newline, dot or no
    case $1 in *"$nl"*) echo newline; return ;; esac
    (IFS=/; set -f; for c in $1; do case $c in .|..) echo dot; exit ;; esac; done; echo no)
}
grid_n=0; refused_n=0
for ut in $shells; do
    gi=0
    for raw in . .. ./x ../x x/./y x/../y x/. x/.. x/./ x/../ \
               /. /.. /./x /../x ABS/./y ABS/../y ABS/. ABS/.. \
               'a\n/b' 'a/b\n' 'a\nb/c' '\n' 'ABS/a\nb' \
               a.b .a a. ..a a.. ... x/.../y x/.a/y ABS/.a ABS/a..b; do
        gi=$((gi + 1)); gd=grid-$ut-$gi
        p=$(printf '%bX' "$raw"); p=${p%X}
        case $p in ABS*) p=$work/gabs${p#ABS} ;; esac
        wrapper "$work/$gd/bin/openssl" "" genpkey
        run "$gd" "$p" OPENSSL="$work/$gd/bin/openssl"
        case $(refusal "$p") in
            dot) why='folder named \.\. or \.' ;;
            newline) why='a newline in a folder name' ;;
            *) why= ;;
        esac
        if [ -n "$why" ]; then
            refused_n=$((refused_n + 1))
            check "$ut, OUT '$raw': refused, exit 2, says why, nothing made" '[ "$rc" -eq 2 ] && grep -q "$why" "$work/$gd/stderr" && empty "$work/$gd/cwd" && ! grep -q genpkey "$work/$gd/bin/openssl.log" 2>/dev/null'
        else
            check "$ut, OUT '$raw': not refused, it reaches OpenSSL" 'grep -q "^genpkey" "$work/$gd/bin/openssl.log"'
        fi
        grid_n=$((grid_n + 1))
    done
done
check "OUT grid: 33 cases under each shell, 23 of them refused" '[ "$grid_n" -eq $((33 * $(echo $shells | wc -w))) ] && [ "$refused_n" -eq $((23 * $(echo $shells | wc -w))) ]'
ut=sh
wrapper "$work/bin/openssl" "" ""
mkdir -p "$work/args"
(cd "$work/args" && env OPENSSL="$work/bin/openssl" sh "$src/make-fixtures.sh" \
    > /dev/null 2> "$work/noarg.err"); rc=$?
check "no argument: exit 2 and usage"           '[ "$rc" -eq 2 ] && grep -q "^usage:" "$work/noarg.err"'
(cd "$work/args" && env OPENSSL="$work/bin/openssl" sh "$src/make-fixtures.sh" a b \
    > /dev/null 2> "$work/twoargs.err"); rc=$?
check "two arguments: exit 2 and usage"         '[ "$rc" -eq 2 ] && grep -q "^usage:" "$work/twoargs.err"'
(cd "$work/args" && env OPENSSL="$work/bin/openssl" sh "$src/make-fixtures.sh" "" \
    > /dev/null 2> "$work/emptyarg.err"); rc=$?
check "an empty argument: exit 2 and usage"     '[ "$rc" -eq 2 ] && grep -q "^usage:" "$work/emptyarg.err"'
check "wrong arguments: nothing made"           'empty "$work/args" && ! grep -q genpkey "$work/bin/openssl.log" 2>/dev/null'

mkdir -p "$work/full/out"; echo keep > "$work/full/out/keep.txt"
run full "$work/full/out" OPENSSL="$work/bin/openssl"
check "folder not empty: exit 2"                '[ "$rc" -eq 2 ] && grep -q "not empty" "$work/full/stderr"'
check "folder not empty: left as it was"        '[ "$(ls -A "$work/full/out")" = keep.txt ] && [ "$(cat "$work/full/out/keep.txt")" = keep ]'
# An OUT it cannot list (mode 300: write and enter, no read) may hold files. It is refused, and
# left as it was. The mode is restored right after the run, and again in on_exit. Root reads every
# folder, so as root these two checks are skipped, with a note (CI runners are not root).
if [ "$(id -u)" -eq 0 ]; then
    echo "note: 2 checks of an OUT it cannot read skipped: root reads every folder" >&2
else
    mkdir -p "$work/noread/out"; echo keep > "$work/noread/out/keep.txt"
    chmod 300 "$work/noread/out"
    run noread "$work/noread/out" OPENSSL="$work/bin/openssl"
    chmod 700 "$work/noread/out"
    check "an OUT it cannot read: exit 2, says so" '[ "$rc" -eq 2 ] && grep -q "cannot read" "$work/noread/stderr" && ! grep -q "^made:" "$work/noread/stdout"'
    check "an OUT it cannot read: left as it was" '[ "$(ls -A "$work/noread/out")" = keep.txt ] && [ "$(cat "$work/noread/out/keep.txt")" = keep ]'
fi
mkdir -p "$work/dot/out"; echo keep > "$work/dot/out/.hidden"
run dot "$work/dot/out" OPENSSL="$work/bin/openssl"
check "folder with a hidden file: exit 2"       '[ "$rc" -eq 2 ] && [ "$(ls -A "$work/dot/out")" = .hidden ]'
mkdir -p "$work/file"; echo keep > "$work/file/out"
run file "$work/file/out" OPENSSL="$work/bin/openssl"
check "a file in place of the folder: exit 2"   '[ "$rc" -eq 2 ] && grep -q "is not a folder" "$work/file/stderr" && [ "$(cat "$work/file/out")" = keep ]'
# OUT is / or //: never empty, so refused before any key is made. Under each shell.
for ut in $shells; do
    for c in "root /" "root2 //"; do
        rn=${c% *}-$ut; rp=${c#* }
        wrapper "$work/$rn/bin/openssl" "" ""
        run "$rn" "$rp" OPENSSL="$work/$rn/bin/openssl"
        check "$ut, OUT $rp: exit 2, not empty, no key made" '[ "$rc" -eq 2 ] && grep -q "not empty" "$work/$rn/stderr" && ! grep -q genpkey "$work/$rn/bin/openssl.log" 2>/dev/null'
    done
done
ut=sh
# TMPDIR is OUT, by the same path or through a link: the folder of the keys would be made inside
# OUT. Refused before any key is made, OUT and TMPDIR left as they were. Under each shell.
for ut in $shells; do
    for how in same link; do
        tq=tmpout-$ut-$how; mkdir -p "$work/$tq/fx"
        wrapper "$work/$tq/bin/openssl" "" ""
        if [ "$how" = same ]; then t=$work/$tq/fx; else t=$work/$tq/to-fx; ln -s fx "$t"; fi
        run "$tq" "$work/$tq/fx" OPENSSL="$work/$tq/bin/openssl" TMPDIR="$t"
        check "$ut, TMPDIR is OUT ($how): exit 2, says so, no key made, OUT left empty" '[ "$rc" -eq 2 ] && grep -q "TMPDIR" "$work/$tq/stderr" && ! grep -q genpkey "$work/$tq/bin/openssl.log" 2>/dev/null && empty "$work/$tq/fx" && { [ "$how" = same ] || [ -L "$t" ]; }'
    done
done
ut=sh

for v in "LibreSSL 3.3.6" "OpenSSL 3.0.13 30 Jan 2024" "OpenSSL 3.1.4 24 Oct 2023" "OpenSSL 1.1.1w"; do
    n=$(printf '%s' "$v" | tr -c 'A-Za-z0-9' '-')
    wrapper "$work/ver-$n/bin/openssl" "$v" ""
    run "ver-$n" "$work/ver-$n/out" OPENSSL="$work/ver-$n/bin/openssl"
    check "refuses '$v': exit 2, OUT not made"  '[ "$rc" -eq 2 ] && [ ! -e "$work/ver-$n/out" ]'
    check "refuses '$v': says what is needed"   'grep -q "OpenSSL 3.2 or later" "$work/ver-$n/stderr"'
    check "refuses '$v': makes no key"          '! grep -q genpkey "$work/ver-$n/bin/openssl.log" 2>/dev/null'
done
wrapper "$work/nossl/bin/openssl" "" version
run nossl "$work/nossl/out" OPENSSL="$work/nossl/bin/openssl"
check "an openssl that does not run: exit 2"    '[ "$rc" -eq 2 ] && grep -q "does not run" "$work/nossl/stderr" && [ ! -e "$work/nossl/out" ]'

# A step that fails stops the run: exit 2, OUT not made, the temporary folder removed.
wrapper "$work/tsfail/bin/openssl" "" ts
run tsfail "$work/tsfail/out" OPENSSL="$work/tsfail/bin/openssl"
check "a failing step: exit 2"                  '[ "$rc" -eq 2 ] && grep -q "^Error:" "$work/tsfail/stderr"'
check "a failing step: shows the OpenSSL log"   'grep -qx "openssl stub: ts fails" "$work/tsfail/stderr"'
check "a failing step: OUT not made"            '[ ! -e "$work/tsfail/out" ]'
check "a failing step: temporary folder removed" 'empty "$work/tsfail/tmp"'
check "a failing step: the steps before it ran" 'grep -q "^cms -sign" "$work/tsfail/bin/openssl.log"'
wrapper "$work/cmsfail/bin/openssl" "" cms
mkdir -p "$work/cmsfail/out"
run cmsfail "$work/cmsfail/out" OPENSSL="$work/cmsfail/bin/openssl"
check "a failing step: an empty OUT stays empty" '[ "$rc" -eq 2 ] && empty "$work/cmsfail/out"'
# stub <folder> <name> <body>: a command <name> in <folder>, put first in PATH by the runs below.
stub() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$3" > "$1/$2"; chmod +x "$1/$2"; }
# mktemp fails, or names a folder that does not exist: exit 2, no key made, nothing written.
stub "$work/mkfail/stub" mktemp 'exit 1'
stub "$work/mkghost/stub" mktemp "echo '$work/mkghost/no-such-folder'"
for c in mkfail mkghost; do
    wrapper "$work/$c/bin/openssl" "" ""
    run "$c" "$work/$c/out" OPENSSL="$work/$c/bin/openssl" PATH="$work/$c/stub:$PATH"
    check "$c: exit 2, no key made"             '[ "$rc" -eq 2 ] && grep -q "^Error:" "$work/$c/stderr" && ! grep -q genpkey "$work/$c/bin/openssl.log"'
    check "$c: nothing written"                 'empty "$work/$c/cwd" && empty "$work/$c/tmp" && [ ! -e "$work/$c/out" ]'
done
# The second mktemp fails, the one for the private folder in OUT: exit 2, the message names it,
# OUT and TMPDIR left empty, nothing made. Under each shell.
for ut in $shells; do
    m2=mk2fail-$ut; mkdir -p "$work/$m2/out"
    stub "$work/$m2/stub" mktemp "echo x >> '$work/$m2/calls'; [ \$(grep -c . '$work/$m2/calls') -eq 2 ] && exit 1; exec $(command -v mktemp) \"\$@\""
    run "$m2" "$work/$m2/out" OPENSSL="$work/bin/openssl" PATH="$work/$m2/stub:$PATH"
    check "$ut, the second mktemp fails: exit 2, says so, nothing left" '[ "$rc" -eq 2 ] && grep -q "mktemp failed in" "$work/$m2/stderr" && empty "$work/$m2/out" && empty "$work/$m2/tmp" && ! grep -q "^made:" "$work/$m2/stdout"'
done
ut=sh
# cat fails on the files it copies into OUT: exit 2, nothing made, and OUT left as it was. Once
# in an empty OUT that exists; once in an OUT whose parent does not exist either: both folders
# the script made are removed again, and the empty folder above them stays.
for c in catpre catnew; do
    stub "$work/$c/stub" cat "case \$1 in out/*) exit 1 ;; esac; exec $(command -v cat) \"\$@\""
    o=$work/$c/out; [ "$c" = catnew ] && o="$work/$c/keep/new parent/out" && mkdir -p "$work/$c/keep"
    [ "$c" = catpre ] && mkdir -p "$o"
    run "$c" "$o" OPENSSL="$work/bin/openssl" PATH="$work/$c/stub:$PATH"
    check "$c: a failing copy: exit 2, nothing made" '[ "$rc" -eq 2 ] && grep -q "^Error:" "$work/$c/stderr" && ! grep -q "^made:" "$work/$c/stdout"'
    check "$c: temporary folder removed"        'empty "$work/$c/tmp"'
done
check "catpre: OUT left as it was, empty"       'empty "$work/catpre/out"'
check "catnew: the folders it made are removed" '[ ! -e "$work/catnew/keep/new parent" ] && empty "$work/catnew/keep"'
# A signal ignored when this suite started stays ignored in every shell it starts: POSIX sh
# cannot undo that. The script then never sees the signal, so its checks cannot test anything.
# They fail and say why; they never pass. ignored <signal>: true when the signal is ignored here.
ignored() { (sh -c "kill -$1 \$\$; exit 0"; r=$?; exit "$r") 2> /dev/null; }
sigcheck() { # sigcheck <signal> <description> <shell condition>
    if ignored "$1"; then bad "$2: cannot test, $1 was ignored when this suite started"
    else check "$2" "$3"; fi
}
# The signals the script traps, read from its signals= line: a signal added there is checked
# too. The nine its header names must be among them.
sigs=$(sed -n "s/^signals='\([^']*\)'.*/\1/p" "$src/make-fixtures.sh")
has_nine() {
    for s in HUP INT QUIT ABRT ALRM PIPE TERM USR1 USR2; do
        case " $1 " in *" $s "*) ;; *) return 1 ;; esac
    done
}
check "the signals it traps: read from the script, the nine of its header among them" 'has_nine "$sigs"'
# Stopped by a signal while it stamps: exit 2, no OUT, no OpenSSL step after the signal, the
# temporary folder and its keys removed. Each signal the script traps, under sh and under dash
# when there is one: dash runs no exit trap on a signal unless the script traps that signal.
for ut in $shells; do
    for sig in $sigs; do
        sd=sig-$ut-$sig
        wrapper "$work/$sd/bin/openssl" "" "" ts "$sig"
        run "$sd" "$work/$sd/out" OPENSSL="$work/$sd/bin/openssl"
        sigcheck "$sig" "$ut, stopped by $sig: exit 2, OUT not made" '[ "$rc" -eq 2 ] && [ ! -e "$work/$sd/out" ] && grep -q "^ts " "$work/$sd/bin/openssl.log"'
        sigcheck "$sig" "$ut, stopped by $sig: no OpenSSL step after it" '[ "$(grep -c "^ts " "$work/$sd/bin/openssl.log")" -eq 1 ]'
        sigcheck "$sig" "$ut, stopped by $sig: temporary folder removed" 'empty "$work/$sd/tmp"'
    done
done
ut=sh
# A signal while the files go into OUT: ln links the third file, then signals the script. The
# script ends with exit 2, and nothing it wrote stays in OUT, not even that third file.
for ut in $shells; do
    for sig in TERM INT HUP; do
        ld=ln-$ut-$sig
        stub "$work/$ld/stub" ln "$(command -v ln) \"\$@\" || exit \$?
echo x >> '$work/$ld/calls'; [ \$(grep -c . '$work/$ld/calls') -eq 3 ] && kill -$sig \$PPID; exit 0"
        mkdir -p "$work/$ld/out"
        run "$ld" "$work/$ld/out" OPENSSL="$work/bin/openssl" PATH="$work/$ld/stub:$PATH"
        sigcheck "$sig" "$ut, $sig while linking: exit 2, OUT left empty" '[ "$rc" -eq 2 ] && [ "$(grep -c . "$work/$ld/calls")" -ge 3 ] && empty "$work/$ld/out" && ! grep -q "^made:" "$work/$ld/stdout"'
    done
done
# Ctrl-C reaches the whole process group: ln can die of it after it made the link, before the
# script recorded the name. Here ln links the third file, signals the script and fails as a
# killed ln would. Nothing it linked stays in OUT.
for ut in $shells; do
    ld=lnkill-$ut
    stub "$work/$ld/stub" ln "$(command -v ln) \"\$@\" || exit \$?
echo x >> '$work/$ld/calls'; [ \$(grep -c . '$work/$ld/calls') -eq 3 ] && kill -INT \$PPID && exit 130; exit 0"
    mkdir -p "$work/$ld/out"
    run "$ld" "$work/$ld/out" OPENSSL="$work/bin/openssl" PATH="$work/$ld/stub:$PATH"
    sigcheck INT "$ut, ln killed after it linked: exit 2, OUT left empty" '[ "$rc" -eq 2 ] && empty "$work/$ld/out" && ! grep -q "^made:" "$work/$ld/stdout"'
done
ut=sh

# A reader that closes before the script prints its made: lines (here, true has already ended).
# The print fails, so the run fails: exit 2, OUT left as it was (empty), no key left in TMPDIR.
# Once with PIPE trapped by the script; once with PIPE ignored from the start, where the print
# fails with an error instead of the signal.
for ut in $shells; do
    for how in trapped ignored; do
        pd=pipe-$ut-$how
        mkdir -p "$work/$pd/out" "$work/$pd/tmp" "$work/$pd/home" "$work/$pd/cwd"
        (cd "$work/$pd/cwd" && { [ "$how" = trapped ] || trap '' PIPE
            { env HOME="$work/$pd/home" TMPDIR="$work/$pd/tmp" OPENSSL_CONF="$work/no-such.cnf" \
                OPENSSL="$work/bin/openssl" "$ut" "$src/make-fixtures.sh" "$work/$pd/out" \
                2> "$work/$pd/stderr"; echo $? > "$work/$pd/rc"; } | true; })
        sigcheck PIPE "$ut, PIPE $how, a reader that closes early: exit 2, OUT empty, no key left" '[ "$(cat "$work/$pd/rc")" -eq 2 ] && empty "$work/$pd/out" && empty "$work/$pd/tmp"'
    done
done

# The checks below run under sh, and under dash when there is one.
for ut in $shells; do
    # A signal while mktemp makes a private folder: that folder is still removed. The mktemp stub
    # makes the folder, then signals the script before it gives the name. First call: the folder of
    # the keys, in TMPDIR. Second call: the private folder in OUT.
    for k in 1 2; do
        mt=mktemp-sig-$ut-$k
        stub "$work/$mt/stub" mktemp "r=\$($(command -v mktemp) \"\$@\") || exit \$?
    echo x >> '$work/$mt/calls'; [ \$(grep -c . '$work/$mt/calls') -eq $k ] && kill -TERM \$PPID; echo \"\$r\""
        mkdir -p "$work/$mt/out"
        run "$mt" "$work/$mt/out" OPENSSL="$work/bin/openssl" PATH="$work/$mt/stub:$PATH"
        sigcheck TERM "$ut, TERM while mktemp makes folder $k: exit 2, nothing left" '[ "$rc" -eq 2 ] && empty "$work/$mt/tmp" && empty "$work/$mt/out"'
    done

    # A file put in OUT while the script runs is never replaced. The script stops, and the files
    # it wrote before are removed again: OUT holds only the other program's file. Once in an empty
    # OUT that exists, the clash in the middle of the files; once in an OUT that does not exist when
    # the script starts, the clash on the last file. There the planting at the ts step makes OUT, so
    # the script finds OUT already made by another program.
    for c in "pre document.txt.p7s" "new tsa.cer"; do
        rd=race-$ut-${c% *}; f=${c#* }
        [ "${c% *}" = pre ] && mkdir -p "$work/$rd/out"
        run "$rd" "$work/$rd/out" OPENSSL="$work/bin/openssl" PLANT="$work/$rd/out/$f"
        check "$rd: a file put in OUT: exit 2, never replaced" '[ "$rc" -eq 2 ] && [ "$(cat "$work/$rd/out/$f")" = theirs ] && grep -q "never replaced" "$work/$rd/stderr"'
        check "$rd: the files written before are removed" '[ "$(ls -A "$work/$rd/out")" = "$f" ]'
        check "$rd: says it made nothing"            '! grep -q "^made:" "$work/$rd/stdout"'
        check "$rd: temporary folder removed"        'empty "$work/$rd/tmp"'
    done

    # A folder, or a link to a folder outside OUT, put in OUT under a fixture's name: nothing stays
    # in it or behind it. Put there at the ts step, the script finds the name before it links. Put
    # there by an ln stub just before the script links that name (also a file, then), the script
    # finds it after. Either way it stops with exit 2, says it made nothing, and OUT holds only what
    # was put there.
    for c in "ts dir ca.cer" "ts link tsa.cer" "ts dangling signer-rsa.cer" "ln dir document.txt" \
             "ln link signer-ec.cer" "ln file document.txt.p7s"; do
        set -- $c; rk=put-$ut-$1-$2; f=$3
        mkdir -p "$work/$rk/out" "$work/$rk/outside"
        if [ "$1" = ts ]; then
            # dangling: a link to a folder that does not exist
            to=$work/$rk/outside; as=$2; [ "$2" = dangling ] && to=$work/$rk/nowhere && as=link
            run "$rk" "$work/$rk/out" OPENSSL="$work/bin/openssl" PLANT="$work/$rk/out/$f" \
                PLANT_AS="$as" PLANT_TO="$to"
        else
            case $2 in
                dir) put="mkdir \"\$2\"" ;;
                link) put="$(command -v ln) -s '$work/$rk/outside' \"\$2\"" ;;
                *) put="echo theirs > \"\$2\"" ;;
            esac
            stub "$work/$rk/stub" ln "case \$2 in */$f) $put ;; esac; exec $(command -v ln) \"\$@\""
            run "$rk" "$work/$rk/out" OPENSSL="$work/bin/openssl" PATH="$work/$rk/stub:$PATH"
        fi
        if [ "$1" = ts ]; then why="exists"; else why="not the file it made|cannot create"; fi
        check "$rk: exit 2, says why and that it made nothing" '[ "$rc" -eq 2 ] && grep -Eq "$why" "$work/$rk/stderr" && ! grep -q "^made:" "$work/$rk/stdout"'
        check "$rk: OUT holds only what was put there" '[ "$(ls -A "$work/$rk/out")" = "$f" ] && { [ -L "$work/$rk/out/$f" ] || empty "$work/$rk/out/$f" || [ "$(cat "$work/$rk/out/$f")" = theirs ]; }'
        check "$rk: nothing written outside OUT"    'empty "$work/$rk/outside"'
    done
    # A file system without hard links (FAT, some network shares): ln always fails. Exit 2, the
    # message names hard links, nothing left in OUT.
    stub "$work/nolink-$ut/stub" ln 'exit 1'
    mkdir -p "$work/nolink-$ut/out"
    run nolink-$ut "$work/nolink-$ut/out" OPENSSL="$work/bin/openssl" PATH="$work/nolink-$ut/stub:$PATH"
    check "$ut, no hard links: exit 2, says so, OUT left empty" '[ "$rc" -eq 2 ] && grep -q "hard links" "$work/nolink-$ut/stderr" && empty "$work/nolink-$ut/out"'
    # Another program writes a file with the same bytes under a fixture's name, just before the
    # script links it: an ln stub copies the staged document.txt there, then runs the real ln,
    # which fails. finish removes only its own files, so that copy stays.
    sc=put-same-$ut; mkdir -p "$work/$sc/out"
    stub "$work/$sc/stub" ln "case \$2 in */document.txt) cp \"\$1\" \"\$2\" ;; esac; exec $(command -v ln) \"\$@\""
    run "$sc" "$work/$sc/out" OPENSSL="$work/bin/openssl" PATH="$work/$sc/stub:$PATH"
    check "$ut, a copy with the same bytes put in OUT: exit 2, the copy stays" '[ "$rc" -eq 2 ] && [ "$(ls -A "$work/$sc/out")" = document.txt ] && ! grep -q "^made:" "$work/$sc/stdout"'
    # The script makes OUT and its parent itself, then an ln stub puts another program's file in OUT
    # just before the third link. The script removes its own two files, and keeps OUT and its parent:
    # they are not empty.
    nw=$work/put-newout-$ut; o="$nw/keep/new parent/out"; mkdir -p "$nw/keep"
    stub "$nw/stub" ln "case \$2 in */document.txt) echo theirs > \"\$2\" ;; esac; exec $(command -v ln) \"\$@\""
    run "put-newout-$ut" "$o" OPENSSL="$work/bin/openssl" PATH="$nw/stub:$PATH"
    check "$ut, put-newout: exit 2, says it made nothing" '[ "$rc" -eq 2 ] && ! grep -q "^made:" "$nw/stdout"'
    check "$ut, put-newout: the other file and its folders stay, its own files are gone" '[ "$(ls -A "$o")" = document.txt ] && [ "$(cat "$o/document.txt")" = theirs ] && [ "$(ls -A "$nw/keep")" = "new parent" ]'
done
ut=sh

# A signal while finish cleans up: finish ignores it and ends its work. An rm stub sends the
# signal to the script once, at its first call, then runs the real rm. After a run that made the
# files: exit 0, the nine files, no key left in TMPDIR. After a failure (ln fails on the third
# file): exit 2, nothing left in OUT or TMPDIR. Each signal the script traps, under each shell.
for ut in $shells; do
    for sig in $sigs; do
        for path in made failed; do
            fd=finish-$ut-$sig-$path
            stub "$work/$fd/stub" rm "[ -e '$work/$fd/signalled' ] || { : > '$work/$fd/signalled'; kill -$sig \$PPID; }
exec $(command -v rm) \"\$@\""
            if [ "$path" = failed ]; then
                stub "$work/$fd/stub" ln "echo x >> '$work/$fd/calls'; [ \$(grep -c . '$work/$fd/calls') -eq 3 ] && exit 1; exec $(command -v ln) \"\$@\""
            fi
            mkdir -p "$work/$fd/out"
            run "$fd" "$work/$fd/out" OPENSSL="$work/bin/openssl" PATH="$work/$fd/stub:$PATH"
            if [ "$path" = made ]; then
                sigcheck "$sig" "$ut, $sig while finish removes the keys: exit 0, nine files, no key left" '[ "$rc" -eq 0 ] && [ -e "$work/$fd/signalled" ] && [ "$(ls -A "$work/$fd/out" | grep -c .)" -eq 9 ] && empty "$work/$fd/tmp"'
            else
                sigcheck "$sig" "$ut, $sig while finish cleans up a failure: exit 2, nothing left" '[ "$rc" -eq 2 ] && [ -e "$work/$fd/signalled" ] && empty "$work/$fd/out" && empty "$work/$fd/tmp"'
            fi
        done
    done
done
ut=sh

# An OUT that mkdir -p cannot make: it makes new1 and new2, then fails on a name too long. The
# folders it made are removed again; the folder above them stays.
long=$(printf '%0300d' 0 | tr 0 x)
mkdir -p "$work/mkpart/keep"
run mkpart "$work/mkpart/keep/new1/new2/$long" OPENSSL="$work/bin/openssl"
check "mkpart: exit 2, the folders it made are removed" '[ "$rc" -eq 2 ] && empty "$work/mkpart/keep"'

# 3.2 itself and newer versions are accepted; an empty folder is accepted.
for v in "OpenSSL 3.2.0 23 Nov 2023" "OpenSSL 3.9.1 1 Jan 2029" "OpenSSL 3.10.0 1 Jan 2030" "OpenSSL 4.0.0 1 Jan 2031" "OpenSSL 10.0.0 1 Jan 2040"; do
    n=$(printf '%s' "$v" | tr -c 'A-Za-z0-9' '-')
    wrapper "$work/ver-$n/bin/openssl" "$v" ""
    mkdir -p "$work/ver-$n/out"
    run "ver-$n" "$work/ver-$n/out" OPENSSL="$work/ver-$n/bin/openssl"
    check "accepts '$v' and an empty folder"    '[ "$rc" -eq 0 ] && [ -f "$work/ver-$n/out/document.txt.p7m" ]'
done

# A relative OPENSSL with a slash is relative to the current folder, also after the script
# enters its private folder.
wrapper "$work/relssl/cwd/tools/openssl" "" ""
run relssl "$work/relssl/out" OPENSSL=./tools/openssl
check "a relative OPENSSL: found from the current folder" '[ "$rc" -eq 0 ] && [ -f "$work/relssl/out/document.txt.p7m" ] && grep -q "^genpkey" "$work/relssl/cwd/tools/openssl.log"'

# A relative OUT is relative to the current folder.
run rel "rel/fx" OPENSSL="$work/bin/openssl"
check "relative OUT: made in the current folder" '[ "$rc" -eq 0 ] && [ -f "$work/rel/cwd/rel/fx/document.txt.p7m" ] && [ "$(ls -A "$work/rel/cwd")" = rel ]'

# A relative TMPDIR is relative to the current folder, also after the script enters its private
# folder: the configuration is found, and the keys are removed at exit. Once a run that works, once
# a run whose ts step fails. Under sh, and under dash when there is one.
for ut in $shells; do
    for c in ok fail; do
        rt=reltmp-$ut-$c; mkdir -p "$work/$rt/cwd/tmp"
        if [ "$c" = ok ]; then ssl=$work/bin/openssl; else ssl=$work/$rt/bin/openssl; wrapper "$ssl" "" ts; fi
        run "$rt" "$work/$rt/out" OPENSSL="$ssl" TMPDIR=tmp
        if [ "$c" = ok ]; then
            check "$ut, a relative TMPDIR: exit 0, nine files" '[ "$rc" -eq 0 ] && [ "$(ls -A "$work/$rt/out" | grep -c .)" -eq 9 ]'
        else
            check "$ut, a relative TMPDIR and a failing step: exit 2" '[ "$rc" -eq 2 ] && grep -q "openssl ts failed" "$work/$rt/stderr"'
        fi
        check "$ut, a relative TMPDIR, $c: no key left, the private folder removed" 'empty "$work/$rt/cwd/tmp" && [ "$(ls -A "$work/$rt/cwd")" = tmp ]'
    done
done
ut=sh

# A backslash in OUT is printed as it is in the made: lines, under each shell.
for ut in $shells; do
    bs=$work/bs-$ut/o\\tx
    run "bs-$ut" "$bs" OPENSSL="$work/bin/openssl"
    check "$ut, a backslash in OUT: printed as it is" '[ "$rc" -eq 0 ] && grep -qxF "made: $bs/ca.cer" "$work/bs-$ut/stdout"'
    run "bs-$ut-err" "$bs" OPENSSL="$work/bin/openssl"
    check "$ut, a backslash in OUT: printed as it is in an error" '[ "$rc" -eq 2 ] && grep -qF "$bs is not empty" "$work/bs-$ut-err/stderr"'
done
ut=sh

# Standard output or standard error closed: refused at the start, before any key is made. A
# file the script opens could otherwise get that descriptor, and a line meant for it would go
# into the file. With standard output closed, openssl could open a private key file on it.
# Standard output closed: exit 2, the message says the made: lines cannot be printed, OUT not
# made, no made: line in standard error. Standard error closed: exit 2, OUT not made, no made:
# line. Under each shell.
# These two checks start the script with no launcher in between: the variables are assignments
# before "$ut", not arguments of env. A launcher can reopen a closed descriptor before the
# script starts. Programs built with Rust open /dev/null on a closed descriptor 0, 1 or 2 when
# they start, and env on Ubuntu 26.04 is one (uutils coreutils). There the script never saw a
# closed descriptor, and these checks failed in the Linux job of CI (run 48258339280).
for ut in $shells; do
    sc=closed-$ut; mkdir -p "$work/$sc/cwd" "$work/$sc/tmp" "$work/$sc/home"
    wrapper "$work/$sc/bin/openssl" "" ""
    (cd "$work/$sc/cwd" && HOME="$work/$sc/home" TMPDIR="$work/$sc/tmp" \
        OPENSSL_CONF="$work/no-such.cnf" OPENSSL="$work/$sc/bin/openssl" \
        "$ut" "$src/make-fixtures.sh" "$work/$sc/out" >&- 2> "$work/$sc/stderr"); rc=$?
    check "$ut, standard output closed: exit 2, refused before any key, OUT not made, no made: line" '[ "$rc" -eq 2 ] && [ ! -e "$work/$sc/out" ] && grep -q "standard output is closed: cannot print" "$work/$sc/stderr" && ! grep -q "made:" "$work/$sc/stderr" && ! grep -q genpkey "$work/$sc/bin/openssl.log" 2>/dev/null'
    se=closed2-$ut; mkdir -p "$work/$se/cwd" "$work/$se/tmp" "$work/$se/home"
    wrapper "$work/$se/bin/openssl" "" ""
    (cd "$work/$se/cwd" && HOME="$work/$se/home" TMPDIR="$work/$se/tmp" \
        OPENSSL_CONF="$work/no-such.cnf" OPENSSL="$work/$se/bin/openssl" \
        "$ut" "$src/make-fixtures.sh" "$work/$se/out" > "$work/$se/stdout" 2>&-); rc=$?
    check "$ut, standard error closed: exit 2, refused before any key, OUT not made, no made: line" '[ "$rc" -eq 2 ] && [ ! -e "$work/$se/out" ] && ! grep -q "made:" "$work/$se/stdout" && ! grep -q genpkey "$work/$se/bin/openssl.log" 2>/dev/null'
done
ut=sh

# Its own configuration, never the caller's or the system one. OPENSSL_CONF is not in the
# environment here, so only the script can set it. An openssl stub logs, per call, the subcommand
# and the OPENSSL_CONF it sees. The version check sees /dev/null; each of the 20 calls after it
# sees openssl.cnf in the private folder. Under each shell.
for ut in $shells; do
    cf=conf-$ut; mkdir -p "$work/$cf/cwd" "$work/$cf/tmp" "$work/$cf/home" "$work/$cf/bin"
    printf '#!/bin/sh\necho "$1 ${OPENSSL_CONF-UNSET}" >> "%s"\nexec "%s" "$@"\n' \
        "$work/$cf/conf.log" "$real" > "$work/$cf/bin/openssl"
    chmod +x "$work/$cf/bin/openssl"
    (unset OPENSSL_CONF; cd "$work/$cf/cwd" && env HOME="$work/$cf/home" TMPDIR="$work/$cf/tmp" \
        OPENSSL="$work/$cf/bin/openssl" "$ut" "$src/make-fixtures.sh" "$work/$cf/out" \
        > "$work/$cf/stdout" 2> "$work/$cf/stderr"); rc=$?
    conf_ok() { # conf_ok <log> <TMPDIR>: version with /dev/null first, then 20 calls with its own
        n=0; first=yes
        while read -r sub conf; do
            if [ "$first" = yes ]; then
                first=no; [ "$sub $conf" = "version /dev/null" ] || return 1
            else
                case $conf in "$2"/make-fixtures.*/openssl.cnf) n=$((n + 1)) ;; *) return 1 ;; esac
            fi
        done < "$1"
        [ "$n" -eq 20 ]
    }
    check "$ut, no OPENSSL_CONF given: version with /dev/null, 20 calls with its own" '[ "$rc" -eq 0 ] && conf_ok "$work/$cf/conf.log" "$work/$cf/tmp"'
done
ut=sh

# The files go into OUT from a private folder inside OUT, on the same file system: an ln stub logs
# each source and target, then runs the real ln. Each of the nine sources is
# OUT/.make-fixtures.*/<name>, and its target is OUT/<name>. The stub also logs, at each call,
# what the source's folder holds: exactly the nine files, never a key. Under each shell.
nine='ca.cer cosigned.txt.p7m document.txt document.txt.p7m document.txt.p7m.tst document.txt.p7s signer-ec.cer signer-rsa.cer tsa.cer'
for ut in $shells; do
    sl=stage-$ut; mkdir -p "$work/$sl/out"
    stub "$work/$sl/stub" ln "echo \"\$1 \$2\" >> '$work/$sl/ln.log'
ls -A \"\$(dirname \"\$1\")\" | LC_ALL=C sort | paste -s -d ' ' - >> '$work/$sl/ls.log'
exec $(command -v ln) \"\$@\""
    run "$sl" "$work/$sl/out" OPENSSL="$work/bin/openssl" PATH="$work/$sl/stub:$PATH"
    stage_ok() { # stage_ok <log> <OUT>: nine links, each from the private folder in OUT
        n=0
        while read -r from to; do
            name=${to##*/}
            [ "$to" = "$2/$name" ] || return 1
            case $from in "$2"/.make-fixtures.*/"$name") n=$((n + 1)) ;; *) return 1 ;; esac
        done < "$1"
        [ "$n" -eq 9 ]
    }
    check "$ut, the nine files linked from a private folder inside OUT" '[ "$rc" -eq 0 ] && stage_ok "$work/$sl/ln.log" "$work/$sl/out"'
    check "$ut, that folder holds exactly the nine files at each link, no key" '[ "$(grep -c . "$work/$sl/ls.log")" -eq 9 ] && ! grep -vxF "$nine" "$work/$sl/ls.log" >&2'
done
ut=sh

# An OUT given with a slash at the end: the made: lines name each file with one slash between
# OUT and its name. Under each shell.
for ut in $shells; do
    run "slash-$ut" "$work/slash-$ut/out/" OPENSSL="$work/bin/openssl"
    check "$ut, OUT with a slash at the end: made: lines without //" '[ "$rc" -eq 0 ] && [ "$(grep -c "^made: " "$work/slash-$ut/stdout")" -eq 9 ] && ! grep -q "//" "$work/slash-$ut/stdout"'
done
ut=sh

# TMPDIR not set, the normal case on Linux: the keys are made in /tmp. These runs use the real
# /tmp. run_notmp <name> <out> [VAR=value...]: as run, with TMPDIR removed from the environment.
run_notmp() {
    d=$work/$1; o=$2; shift 2
    mkdir -p "$d/cwd" "$d/home"
    (unset TMPDIR; cd "$d/cwd" && env HOME="$d/home" OPENSSL_CONF="$work/no-such.cnf" "$@" \
        "$ut" "$src/make-fixtures.sh" "$o" > "$d/stdout" 2> "$d/stderr")
    rc=$?
}
ptmp=$(cd /tmp && pwd -P)
# notmp_dirs <modes log>: the folders the keys were made in, as logged after each genpkey.
notmp_dirs() { sed -n 's/^dir: //p' "$1" | sort -u; }
# notmp_ok <modes log>: four keys, all in one folder in /tmp, and that folder gone.
notmp_ok() {
    [ "$(grep -c '^dir: ' "$1")" -eq 4 ] && [ "$(notmp_dirs "$1" | grep -c .)" -eq 1 ] &&
        case $(notmp_dirs "$1") in "$ptmp"/make-fixtures.*) ;; *) false ;; esac &&
        [ ! -e "$(notmp_dirs "$1")" ]
}
# notmp_clean <modes log>: removes a folder left in /tmp, so nothing stays there if a check fails.
notmp_clean() {
    for nd in $(notmp_dirs "$1"); do
        case $nd in "$ptmp"/make-fixtures.*) rm -rf "$nd" ;; esac
    done
}
# Once a run that works, once a run whose ts step fails. Under each shell.
for ut in $shells; do
    for c in ok fail; do
        nt=notmp-$ut-$c
        if [ "$c" = ok ]; then wrapper "$work/$nt/bin/openssl" "" ""; else wrapper "$work/$nt/bin/openssl" "" ts; fi
        run_notmp "$nt" "$work/$nt/out" OPENSSL="$work/$nt/bin/openssl"
        if [ "$c" = ok ]; then want=0; else want=2; fi
        check "$ut, TMPDIR not set, $c: keys made in /tmp, that folder removed, current folder empty" '[ "$rc" -eq "$want" ] && notmp_ok "$work/$nt/bin/openssl.modes" && empty "$work/$nt/cwd"'
        notmp_clean "$work/$nt/bin/openssl.modes"
    done
    # TMPDIR set but empty counts as not set: the keys are made in /tmp, never at the root.
    nt=notmp-$ut-empty
    wrapper "$work/$nt/bin/openssl" "" ""
    run_notmp "$nt" "$work/$nt/out" TMPDIR= OPENSSL="$work/$nt/bin/openssl"
    check "$ut, TMPDIR empty: keys made in /tmp, that folder removed, current folder empty" '[ "$rc" -eq 0 ] && notmp_ok "$work/$nt/bin/openssl.modes" && empty "$work/$nt/cwd"'
    notmp_clean "$work/$nt/bin/openssl.modes"
    # OUT is /tmp itself, with TMPDIR not set: refused as TMPDIR, before any key is made. /tmp is
    # only read.
    nt=notmp-$ut-out
    wrapper "$work/$nt/bin/openssl" "" ""
    run_notmp "$nt" /tmp OPENSSL="$work/$nt/bin/openssl"
    check "$ut, TMPDIR not set, OUT /tmp: refused as TMPDIR, no key made" '[ "$rc" -eq 2 ] && grep -q "TMPDIR is OUT" "$work/$nt/stderr" && ! grep -q genpkey "$work/$nt/bin/openssl.log" 2>/dev/null'
done
ut=sh

# Another program's file under a name in OUT: just before the script links tsa.cer, an ln stub
# puts there a link to a folder outside OUT, or a folder, each holding its own tsa.cer with
# "theirs" in it. The real ln then fails. finish removes only what the script linked, so that
# file stays. Under each shell.
for ut in $shells; do
    for how in link dir; do
        pn=nested-$ut-$how; mkdir -p "$work/$pn/out" "$work/$pn/outside"
        echo theirs > "$work/$pn/outside/tsa.cer"
        if [ "$how" = link ]; then
            put="$(command -v ln) -s '$work/$pn/outside' \"\$2\""; f=$work/$pn/outside/tsa.cer
        else
            put="mkdir \"\$2\" && echo theirs > \"\$2/tsa.cer\""; f=$work/$pn/out/tsa.cer/tsa.cer
        fi
        stub "$work/$pn/stub" ln "case \$2 in */tsa.cer) $put ;; esac; exec $(command -v ln) \"\$@\""
        run "$pn" "$work/$pn/out" OPENSSL="$work/bin/openssl" PATH="$work/$pn/stub:$PATH"
        check "$ut, another program's tsa.cer behind a $how in OUT: exit 2, that file stays" '[ "$rc" -eq 2 ] && [ "$(cat "$f")" = theirs ] && ! grep -q "^made:" "$work/$pn/stdout"'
    done
done
ut=sh

# A private folder that cannot be removed at exit: an rm stub fails for it and runs the real rm
# for the rest. The run then fails with exit 2, and says which folder is left. For the folder of
# the keys in TMPDIR it says the keys are still there; for the stage folder in OUT it names it.
# Under each shell.
for ut in $shells; do
    for which in keys stage; do
        rf=rmfail-$ut-$which; mkdir -p "$work/$rf/out"
        if [ "$which" = keys ]; then pat="*/make-fixtures.*"; else pat="*/.make-fixtures.*"; fi
        stub "$work/$rf/stub" rm "case \$* in $pat) exit 1 ;; esac; exec $(command -v rm) \"\$@\""
        run "$rf" "$work/$rf/out" OPENSSL="$work/bin/openssl" PATH="$work/$rf/stub:$PATH"
        if [ "$which" = keys ]; then
            check "$ut, the folder of the keys cannot be removed: exit 2, says the keys are left" '[ "$rc" -eq 2 ] && grep -q "cannot remove $work/$rf/tmp/make-fixtures\..*: the private keys are still there" "$work/$rf/stderr" && [ -n "$(ls -A "$work/$rf/tmp")" ]'
        else
            check "$ut, the stage folder cannot be removed: exit 2, names it" '[ "$rc" -eq 2 ] && grep -q "cannot remove $work/$rf/out/\.make-fixtures\." "$work/$rf/stderr" && empty "$work/$rf/tmp"'
        fi
    done
done
ut=sh

# Without $OPENSSL and without brew: openssl from PATH.
wrapper "$work/pathssl/bin/openssl" "" ""
run pathssl "$work/pathssl/out" PATH="$work/pathssl/bin:/usr/bin:/bin"
check "no OPENSSL, no brew: openssl from PATH"  '[ "$rc" -eq 0 ] && grep -q "^cms -sign" "$work/pathssl/bin/openssl.log"'

# brew is there, but openssl@3 is not installed: brew --prefix still names a folder, with no
# openssl in it. The script then takes openssl from PATH.
mkdir -p "$work/nobrewssl/brewbin" "$work/nobrewssl/prefix"
printf '#!/bin/sh\n[ "$*" = "--prefix openssl@3" ] && echo "%s"\n' "$work/nobrewssl/prefix" > "$work/nobrewssl/brewbin/brew"
chmod +x "$work/nobrewssl/brewbin/brew"
wrapper "$work/nobrewssl/bin/openssl" "" ""
run nobrewssl "$work/nobrewssl/out" PATH="$work/nobrewssl/brewbin:$work/nobrewssl/bin:/usr/bin:/bin"
check "brew without openssl@3: openssl from PATH" '[ "$rc" -eq 0 ] && grep -q "^cms -sign" "$work/nobrewssl/bin/openssl.log"'

# --- The fixtures -----------------------------------------------------------------------------
# Without $OPENSSL: Homebrew's openssl@3 (a brew stub names a prefix holding a wrapper). The
# folder has a space in its path, and its parent does not exist yet.
wrapper "$work/main/brewprefix/bin/openssl" "" ""
mkdir -p "$work/main/brewbin"
printf '#!/bin/sh\n[ "$*" = "--prefix openssl@3" ] && echo "%s"\n' "$work/main/brewprefix" > "$work/main/brewbin/brew"
chmod +x "$work/main/brewbin/brew"
out="$work/main/out dir/fixtures"
run main "$out" PATH="$work/main/brewbin:/usr/bin:/bin"
log=$work/main/brewprefix/bin/openssl.log
check "makes the fixtures: exit 0"              '[ "$rc" -eq 0 ]'
check "no OPENSSL: Homebrew openssl@3"          'grep -q "^cms -sign" "$log"'
names='ca.cer
cosigned.txt.p7m
document.txt
document.txt.p7m
document.txt.p7m.tst
document.txt.p7s
signer-ec.cer
signer-rsa.cer
tsa.cer'
check "exactly the nine files"                  '[ "$(cd "$out" && ls -A)" = "$names" ]'
check "says what it made"                       '[ "$(sort "$work/main/stdout")" = "$(printf "%s\n" "$names" | sed "s|^|made: $out/|")" ]'
check "nothing written outside OUT: TMPDIR"     'empty "$work/main/tmp"'
check "nothing written outside OUT: HOME"       'empty "$work/main/home"'
check "nothing written outside OUT: current folder" 'empty "$work/main/cwd"'
check "keys made: four"                         '[ "$(grep -c "^-" "$work/main/brewprefix/bin/openssl.modes")" -eq 4 ]'
check "keys made in a private folder"           '[ "$(grep -c "^d[-r]" "$work/main/brewprefix/bin/openssl.modes")" -eq 4 ] && ! grep "^d[-r]" "$work/main/brewprefix/bin/openssl.modes" | grep -qv "^drwx------"'
check "keys readable by the owner only"         '! grep "^-" "$work/main/brewprefix/bin/openssl.modes" | grep -qv "^-rw-------"'
check "keys made outside OUT"                   '! grep -qF "$out" "$work/main/brewprefix/bin/openssl.modes"'
tmpdir=$(cd "$work/main/tmp" && pwd -P)
check "keys made in a folder inside TMPDIR"     '[ "$(grep -c "^dir: $tmpdir/." "$work/main/brewprefix/bin/openssl.modes")" -eq 4 ]'

# No private key, no PEM or base64 (check-public.sh reads DER, not base64).
pem=0; key=0; n=0
for f in "$out"/*; do
    n=$((n + 1))
    if grep -aq -- "-----BEGIN" "$f"; then pem=$((pem + 1)); echo "PEM: $f" >&2; fi
    for form in DER PEM; do
        if "$OPENSSL" pkey -inform "$form" -in "$f" -noout 2>/dev/null; then
            key=$((key + 1)); echo "private key: $f" >&2
        fi
    done
done
check "no private key in OUT (9 files read)"    '[ "$key" -eq 0 ] && [ "$n" -eq 9 ]'
check "no PEM in OUT"                           '[ "$pem" -eq 0 ]'
check "no text that says PRIVATE KEY"           '! grep -rqa "PRIVATE KEY" "$out"'

# check-public.sh passes on the fixtures staged as tests/fixtures/.
repo=$work/repo
git init -q "$repo" && mkdir -p "$repo/tests/fixtures" && cp "$out"/* "$repo/tests/fixtures/" &&
    (cd "$repo" && git add tests/fixtures)
staged=$(cd "$repo" && git diff --cached --name-only | grep -c .)
(cd "$repo" && sh "$src/check-public.sh" --staged) > "$work/public.out" 2>&1; rc=$?
check "check-public.sh passes (9 files staged)" '[ "$rc" -eq 0 ] && [ "$staged" -eq 9 ]'
[ "$rc" -eq 0 ] || cat "$work/public.out" >&2

# The certificates: DER, the CA and its two signers and TSA.
for c in ca signer-rsa signer-ec tsa; do
    "$OPENSSL" x509 -inform DER -in "$out/$c.cer" -out "$work/$c.pem" 2>/dev/null; rc=$?
    check "$c.cer is a DER certificate"         '[ "$rc" -eq 0 ]'
done
subj() { "$OPENSSL" x509 -in "$work/$1.pem" -noout -subject -nameopt RFC2253 2>/dev/null; }
check "four different subjects"                 '[ "$(for c in ca signer-rsa signer-ec tsa; do subj $c; done | sort -u | grep -c .)" -eq 4 ]'
check "the CA is self-issued"                   '"$OPENSSL" verify -CAfile "$work/ca.pem" "$work/ca.pem" >/dev/null 2>&1'
for c in signer-rsa signer-ec tsa; do
    check "$c is issued by the test CA"         '"$OPENSSL" verify -CAfile "$work/ca.pem" -purpose any "$work/$c.pem" >/dev/null 2>&1'
done
text() { "$OPENSSL" x509 -in "$work/$1.pem" -noout -text 2>/dev/null; }
check "signer-rsa has an RSA key"               'text signer-rsa | grep -q "Public Key Algorithm: rsaEncryption"'
check "signer-ec has an EC P-256 key"           'text signer-ec | grep -q "NIST CURVE: P-256"'
check "CA, signer-rsa and TSA: RSA 2048"         '(for c in ca signer-rsa tsa; do text $c | grep -q "Public-Key: (2048 bit)" || exit 1; done)'
check "every certificate signed with SHA-256 and RSA" '[ "$(for c in ca signer-rsa signer-ec tsa; do text $c | sed -n "s/^ *Signature Algorithm: //p"; done | sort -u)" = sha256WithRSAEncryption ]'
check "four different serial numbers"           '[ "$(for c in ca signer-rsa signer-ec tsa; do "$OPENSSL" x509 -in "$work/$c.pem" -noout -serial; done | sort -u | grep -c .)" -eq 4 ]'
# ext_is <cert> <extension> <text>: the extension, as x509 -ext prints it, without its first line.
ext_is() { [ "$("$OPENSSL" x509 -in "$work/$1.pem" -noout -ext "$2" 2>/dev/null | sed 1d | sed 's/^ *//')" = "$3" ]; }
ext_head() { "$OPENSSL" x509 -in "$work/$1.pem" -noout -ext "$2" 2>/dev/null | head -n 1; }
check "CA: basic constraints critical, CA:TRUE" 'ext_is ca basicConstraints CA:TRUE && ext_head ca basicConstraints | grep -q critical'
check "CA: key usage critical, Certificate Sign, CRL Sign" 'ext_is ca keyUsage "Certificate Sign, CRL Sign" && ext_head ca keyUsage | grep -q critical'
ca_ski=$("$OPENSSL" x509 -in "$work/ca.pem" -noout -ext subjectKeyIdentifier 2>/dev/null | sed 1d | sed 's/^ *//')
check "CA: subject key identifier"              '[ -n "$ca_ski" ]'
for c in signer-rsa signer-ec tsa; do
    check "$c: basic constraints critical, CA:FALSE" 'ext_is $c basicConstraints CA:FALSE && ext_head $c basicConstraints | grep -q critical'
    check "$c: authority key identifier of the CA" '[ -n "$ca_ski" ] && ext_is $c authorityKeyIdentifier "$ca_ski"'
    check "$c: subject key identifier"          '[ -n "$(ext_head $c subjectKeyIdentifier)" ]'
done
for c in signer-rsa signer-ec; do
    check "$c: key usage critical, Non Repudiation only" 'ext_is $c keyUsage "Non Repudiation" && ext_head $c keyUsage | grep -q critical'
done
check "tsa: key usage critical, Digital Signature only" 'ext_is tsa keyUsage "Digital Signature" && ext_head tsa keyUsage | grep -q critical'
check "tsa: extended key usage critical, Time Stamping only" 'ext_is tsa extendedKeyUsage "Time Stamping" && ext_head tsa extendedKeyUsage | grep -q critical'
# Long validity: the fixtures may be kept for years. The CA is valid for 30 years (10958 days),
# the leaves for 20 (7305 days), counted from the run. Each ends within half a day of that many
# days from now: one day more or less fails. Each one ends no later than the CA.
ca_end=$("$OPENSSL" x509 -in "$work/ca.pem" -noout -enddate -dateopt iso_8601 2>/dev/null)
# checkend <cert> <seconds>: true when the certificate is still valid that many seconds from now.
checkend() { "$OPENSSL" x509 -in "$work/$1.pem" -noout -checkend "$2" >/dev/null 2>&1; }
for c in ca signer-rsa signer-ec tsa; do
    days=7305; [ "$c" = ca ] && days=10958
    check "$c valid for $days days"             'checkend "$c" "$((days * 86400 - 43200))" && ! checkend "$c" "$((days * 86400 + 43200))"'
    end=$("$OPENSSL" x509 -in "$work/$c.pem" -noout -enddate -dateopt iso_8601 2>/dev/null)
    check "$c ends no later than the CA"        '[ -n "$end" ] && printf "%s\n" "$end" "$ca_end" | sort -C'
done

# Every identity is synthetic: in the certificates of OUT and in those inside each envelope and
# token. Allowed: C=IT, a CN or O with the word Test, serialNumber TINIT- with a codice fiscale
# that is invalid (it does not match the pattern of check-public.sh), example.com addresses.
cf=$(sed -n "s/^codice_fiscale='\(.*\)'\$/\1/p" "$src/check-public.sh")
all=$work/all-certs.pem; : > "$all"
cat "$work"/ca.pem "$work"/signer-rsa.pem "$work"/signer-ec.pem "$work"/tsa.pem >> "$all"
for f in "$out"/*.p7m "$out"/*.p7s "$out"/*.tst; do
    "$OPENSSL" pkcs7 -inform DER -in "$f" -print_certs 2>/dev/null | sed -n '/^-----BEGIN/,/^-----END/p' >> "$all"
done
mkdir -p "$work/split"
awk -v d="$work/split" '/^-----BEGIN/ { n++ } { print > (d "/" n ".pem") }' "$all"
ncerts=$(ls "$work/split" | grep -c .)
names_bad=0; sans_bad=0; cf_bad=0; sans_n=0
for c in "$work"/split/*.pem; do
    lines=$("$OPENSSL" x509 -in "$c" -noout -subject -issuer -nameopt sep_multiline,sname,utf8 2>/dev/null |
        grep '^    ' | sed 's/^ *//')
    wrong=$(printf '%s\n' "$lines" | grep -Ev '^(C=IT|(CN|O)=(.* )?Test( .*)?|serialNumber=TINIT-[A-Z0-9]{16}|emailAddress=[a-z.]+@example\.com)$')
    if [ -n "$wrong" ]; then names_bad=$((names_bad + 1)); echo "not synthetic: $wrong" >&2; fi
    if printf '%s\n' "$lines" | grep -Eq "$cf"; then cf_bad=$((cf_bad + 1)); echo "valid-looking codice fiscale in $c" >&2; fi
    san=$("$OPENSSL" x509 -in "$c" -noout -ext subjectAltName 2>/dev/null | grep '^    ' | sed 's/^ *//' | tr ',' '\n' | sed 's/^ *//')
    if [ -n "$san" ]; then
        sans_n=$((sans_n + 1))
        if printf '%s\n' "$san" | grep -Evq '^email:[a-z.]+@example\.com$'; then sans_bad=$((sans_bad + 1)); echo "SAN not synthetic: $san" >&2; fi
    fi
done
check "identities: certificates read (at least 9)" '[ "$ncerts" -ge 9 ] && [ -n "$cf" ]'
check "identities: names synthetic"             '[ "$names_bad" -eq 0 ]'
check "identities: codici fiscali invalid"      '[ "$cf_bad" -eq 0 ]'
check "identities: e-mail addresses at example.com, one per signer" '[ "$sans_bad" -eq 0 ] && [ "$sans_n" -ge 2 ]'
check "signer-rsa: e-mail address mario.rossi.test@example.com" 'ext_is signer-rsa subjectAltName "email:mario.rossi.test@example.com"'
check "signer-ec: e-mail address maria.rossi.test@example.com" 'ext_is signer-ec subjectAltName "email:maria.rossi.test@example.com"'
check "identities: each signer has a serialNumber" '(for c in signer-rsa signer-ec; do subj $c | grep -q "serialNumber=TINIT-" || exit 1; done)'

# Every identity is pinned, not only checked for the word Test: the exact subject and issuer
# (RFC 2253), and the exact list of extensions with their values, of each of the four
# certificates. Every certificate inside the envelopes and the token must be one of the four.
# The extensions are read as -text shows them in OpenSSL 3, one line each, indentation and
# trailing spaces removed. The key identifiers are random, so each is written <keyid>; that the
# authority key identifier is the CA's own is checked above.
names_of() { "$OPENSSL" x509 -in "$1" -noout -subject -issuer -nameopt RFC2253 2>/dev/null | paste -s -d '|' -; }
exts_of() {
    "$OPENSSL" x509 -in "$1" -noout -text 2>/dev/null |
        awk '/^        X509v3 extensions:$/ { on = 1; next } on && !/^            / { on = 0 } on' |
        sed 's/^ *//; s/ *$//; s/^[0-9A-F][0-9A-F]\(:[0-9A-F][0-9A-F]\)*$/<keyid>/' | paste -s -d '|' -
}
pin_names() {
    case $1 in
        ca) echo 'subject=CN=SignSpector Test CA,O=SignSpector Test,C=IT|issuer=CN=SignSpector Test CA,O=SignSpector Test,C=IT' ;;
        signer-rsa) echo 'subject=serialNumber=TINIT-RSSMRA00Z00Z000Z,CN=Mario Rossi Test,O=SignSpector Test,C=IT|issuer=CN=SignSpector Test CA,O=SignSpector Test,C=IT' ;;
        signer-ec) echo 'subject=serialNumber=TINIT-RSSMRA00Z00Z001Z,CN=Maria Rossi Test,O=SignSpector Test,C=IT|issuer=CN=SignSpector Test CA,O=SignSpector Test,C=IT' ;;
        tsa) echo 'subject=CN=SignSpector Test TSA,O=SignSpector Test,C=IT|issuer=CN=SignSpector Test CA,O=SignSpector Test,C=IT' ;;
    esac
}
pin_exts() {
    case $1 in
        ca) echo 'X509v3 Basic Constraints: critical|CA:TRUE|X509v3 Key Usage: critical|Certificate Sign, CRL Sign|X509v3 Subject Key Identifier:|<keyid>' ;;
        signer-rsa) echo 'X509v3 Basic Constraints: critical|CA:FALSE|X509v3 Key Usage: critical|Non Repudiation|X509v3 Subject Key Identifier:|<keyid>|X509v3 Authority Key Identifier:|<keyid>|X509v3 Subject Alternative Name:|email:mario.rossi.test@example.com' ;;
        signer-ec) echo 'X509v3 Basic Constraints: critical|CA:FALSE|X509v3 Key Usage: critical|Non Repudiation|X509v3 Subject Key Identifier:|<keyid>|X509v3 Authority Key Identifier:|<keyid>|X509v3 Subject Alternative Name:|email:maria.rossi.test@example.com' ;;
        tsa) echo 'X509v3 Basic Constraints: critical|CA:FALSE|X509v3 Key Usage: critical|Digital Signature|X509v3 Extended Key Usage: critical|Time Stamping|X509v3 Subject Key Identifier:|<keyid>|X509v3 Authority Key Identifier:|<keyid>' ;;
    esac
}
for c in ca signer-rsa signer-ec tsa; do
    check "$c: subject and issuer exactly as pinned" '[ "$(names_of "$work/$c.pem")" = "$(pin_names "$c")" ]'
    check "$c: extensions exactly as pinned"       '[ "$(exts_of "$work/$c.pem")" = "$(pin_exts "$c")" ]'
done
inner_ok() { # every certificate inside the envelopes and the token is one of the four pinned
    n=0
    for c in "$work"/split/*.pem; do
        id="$(names_of "$c")#$(exts_of "$c")"
        hit=no
        for k in ca signer-rsa signer-ec tsa; do
            [ "$id" = "$(pin_names "$k")#$(pin_exts "$k")" ] && hit=yes
        done
        [ "$hit" = yes ] || { echo "not pinned: $id" >&2; return 1; }
        n=$((n + 1))
    done
    [ "$n" -ge 9 ]
}
check "identities: every certificate inside the envelopes and the token is one of the four" 'inner_ok'
printf 'Synthetic test document for SignSpector.\nIt is signed by test keys only.\n' > "$work/document.want"
check "document.txt: exactly its pinned text"   'cmp -s "$out/document.txt" "$work/document.want"'

# The signed content has LF line ends: a signature made without -binary would change them.
check "document.txt: LF line ends, no CR"       'grep -q . "$out/document.txt" && ! grep -q "$(printf "\r")" "$out/document.txt" && [ "$(grep -c . "$out/document.txt")" -ge 2 ]'

# Each .p7m: attached, CAdES-BES, verified against the test CA, with the content unchanged.
# pem_set <file>: the certificates of a PEM file, one line each, sorted.
pem_set() { awk '/^-----BEGIN/ { s = ""; next } /^-----END/ { print s; next } { s = s $0 }' "$1" | sort; }
# signed_by <PEM file> <name>...: it holds exactly the certificates <name>.cer of $cer_dir.
cer_dir=$out
signed_by() {
    got=$1; shift
    for c in "$@"; do "$OPENSSL" x509 -inform DER -in "$cer_dir/$c.cer" 2>/dev/null; done > "$work/want.pem"
    [ -s "$got" ] && [ "$(pem_set "$got")" = "$(pem_set "$work/want.pem")" ] &&
        [ "$(pem_set "$got" | grep -c .)" -eq "$#" ]
}
digests() { "$OPENSSL" cms -cmsout -print -inform DER -in "$1" 2>/dev/null | grep -A1 -i 'digestAlgorithm' | sed -n 's/^ *algorithm: //p' | sort -u; }
np7m=0
for f in "$out"/*.p7m; do
    [ -e "$f" ] || continue
    np7m=$((np7m + 1)); b=$(basename "$f")
    "$OPENSSL" cms -verify -binary -cades -inform DER -in "$f" -CAfile "$work/ca.pem" \
        -out "$work/$b.content" -signer "$work/$b.signers" > /dev/null 2>&1; rc=$?
    check "$b: openssl cms -verify -cades accepts it, no content given" '[ "$rc" -eq 0 ]'
    check "$b: the content is document.txt, unchanged" 'cmp -s "$work/$b.content" "$out/document.txt"'
    check "$b: digest SHA-256 only"             '[ "$(digests "$f")" = "sha256 (2.16.840.1.101.3.4.2.1)" ]'
done
check "two .p7m"                                '[ "$np7m" -eq 2 ]'
check "document.txt.p7m: signed by signer-rsa"  'signed_by "$work/document.txt.p7m.signers" signer-rsa'
check "cosigned.txt.p7m: signed by both signers" 'signed_by "$work/cosigned.txt.p7m.signers" signer-rsa signer-ec'

# Each .p7s: detached, beside the file it signs, verified with that file.
np7s=0
for f in "$out"/*.p7s; do
    [ -e "$f" ] || continue
    np7s=$((np7s + 1)); b=$(basename "$f"); content=${f%.p7s}
    check "$b: the signed file is beside it"    '[ -f "$content" ]'
    "$OPENSSL" cms -verify -binary -cades -inform DER -in "$f" -content "$content" \
        -CAfile "$work/ca.pem" -signer "$work/$b.signers" -out /dev/null > /dev/null 2>&1; rc=$?
    check "$b: openssl cms -verify -cades accepts it with its file" '[ "$rc" -eq 0 ]'
    "$OPENSSL" cms -verify -binary -inform DER -in "$f" -CAfile "$work/ca.pem" -out /dev/null > /dev/null 2>&1; rc=$?
    check "$b: detached (no content inside)"    '[ "$rc" -ne 0 ]'
    check "$b: digest SHA-256 only"             '[ "$(digests "$f")" = "sha256 (2.16.840.1.101.3.4.2.1)" ]'
done
check "one .p7s"                                '[ "$np7s" -eq 1 ]'
check "document.txt.p7s: signed by signer-ec"   'signed_by "$work/document.txt.p7s.signers" signer-ec'

# Each token: RFC 3161, of a signed file, verified against the test CA.
ntst=0
for f in "$out"/*.tst; do
    [ -e "$f" ] || continue
    ntst=$((ntst + 1)); b=$(basename "$f"); data=${f%.tst}
    check "$b: stamps a signed file beside it"  'case $data in *.p7m|*.p7s) [ -f "$data" ] ;; *) false ;; esac'
    "$OPENSSL" ts -verify -data "$data" -in "$f" -token_in -CAfile "$work/ca.pem" > /dev/null 2>&1; rc=$?
    check "$b: openssl ts -verify accepts it"   '[ "$rc" -eq 0 ]'
    info=$("$OPENSSL" ts -reply -in "$f" -token_in -text 2>/dev/null)
    check "$b: imprint SHA-256"                 'printf "%s\n" "$info" | grep -qx "Hash Algorithm: sha256"'
    check "$b: digest SHA-256 only"             '[ "$(digests "$f")" = "sha256 (2.16.840.1.101.3.4.2.1)" ]'
    check "$b: policy 2.999.1 (example arc)"    'printf "%s\n" "$info" | grep -qx "Policy OID: 2.999.1"'
    check "$b: ESS signing certificate v2"      '"$OPENSSL" cms -cmsout -print -inform DER -in "$f" 2>/dev/null | grep -q "id-smime-aa-signingCertificateV2"'
    check "$b: names the test TSA"              'printf "%s\n" "$info" | grep -qx "TSA: DirName:/C=IT/O=SignSpector Test/CN=SignSpector Test TSA"'
    "$OPENSSL" pkcs7 -inform DER -in "$f" -print_certs 2>/dev/null | sed -n '/^-----BEGIN/,/^-----END/p' > "$work/$b.certs"
    check "$b: holds the TSA certificate"       'signed_by "$work/$b.certs" tsa'
done
check "one token"                               '[ "$ntst" -eq 1 ]'

# --- The committed fixtures -------------------------------------------------------------------
# tests/fixtures/ holds what this script makes (roadmap 0.3): the nine files beside README.md,
# never a key. Keys, serial numbers, dates and signatures change in each run, so the committed
# files are compared with the ones made above in structure, not byte for byte: the same text,
# certificates of the same shape, and each envelope and token verified with the committed CA.
fx=$src/../tests/fixtures
check "committed: the nine files, and README.md" '[ -f "$fx/README.md" ] && [ "$(cd "$fx" 2>/dev/null && ls -A | grep -vx README.md)" = "$names" ]'
check "committed: README.md names each file"    '(for n in $names; do grep -qF "\`$n\`" "$fx/README.md" || exit 1; done)'
# README.md is text: printable ASCII and white space only (LC_ALL=C above). A key appended to it
# would not start a file, and check-public.sh reads only the start of each file.
check "committed: README.md is text only"       '[ -s "$fx/README.md" ] && ! grep -q "[^[:print:][:space:]]" "$fx/README.md"'

# key_in <file>: true when the file holds a private key in any form: PEM, DER (PKCS#8 or
# traditional), encrypted PKCS#8, PKCS#12, or the text form openssl prints (its first line, or a
# line with only the name of a private value, as in check-public.sh). It names what it found on
# stderr.
key_in() {
    if grep -aq -e "-----BEGIN" -e "PRIVATE KEY" "$1"; then echo "committed PEM or key marker: $1" >&2; return 0; fi
    if grep -aEq 'Private-[K]ey:( \(|[[:space:]]*$)|^[[:space:]]*(priv|privateExponent|prime[12]|private-key|seed|dk):[[:space:]]*$' "$1"; then
        echo "committed text form of a private key: $1" >&2; return 0
    fi
    for form in DER PEM; do
        if "$OPENSSL" pkey -inform "$form" -in "$1" -noout -passin pass: < /dev/null > /dev/null 2>&1; then
            echo "committed private key: $1" >&2; return 0
        fi
    done
    # DER that starts with an INTEGER (a version) is a private key (PKCS#8, RSA, EC) or a
    # PKCS#12 file: certificates and CMS envelopes never do. Encrypted PKCS#8 names its
    # encryption (PBES2, or an older pbeWith...) at the top.
    asn=$("$OPENSSL" asn1parse -inform DER -in "$1" 2>/dev/null)
    if printf '%s\n' "$asn" | sed -n 2p | grep -q 'd=1 .*prim: INTEGER ' ||
        printf '%s\n' "$asn" | grep -Eq ':(PBES2|pbeWith[A-Za-z0-9]*)$'; then
        echo "committed key, encrypted key or PKCS#12: $1" >&2; return 0
    fi
    return 1
}
fkey=0; fn=0
for f in "$fx"/*; do
    [ -f "$f" ] || continue
    fn=$((fn + 1))
    if key_in "$f"; then fkey=$((fkey + 1)); fi
done
check "committed: no private key, no PEM (10 files read)" '[ "$fkey" -eq 0 ] && [ "$fn" -eq 10 ]'
# der_whole <file>: one DER object, nothing after it (OpenSSL reads the first and ignores the rest).
der_whole() {
    hl=$("$OPENSSL" asn1parse -inform DER -in "$1" 2>/dev/null |
        sed -n '1s/^ *0:d=0 *hl=\([0-9][0-9]*\) *l= *\([0-9][0-9]*\) .*/\1 \2/p')
    [ -n "$hl" ] && [ $((${hl% *} + ${hl#* })) -eq $(($(wc -c < "$1"))) ]
}
# key_in and der_whole on a grid of small files, made here and removed with $work: each form of
# key, a PEM marker, the text form of a key, and files without a key; one DER object, with a
# byte after it, two objects, a long length, not DER, empty. Each case: file, expected key_in,
# expected der_whole.
kg=$work/keygrid; mkdir -p "$kg"
"$OPENSSL" genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$kg/k.pem" 2>/dev/null
"$OPENSSL" pkey -in "$kg/k.pem" -outform DER -out "$kg/pkcs8.der" 2>/dev/null
"$OPENSSL" ec -in "$kg/k.pem" -outform DER -out "$kg/sec1.der" 2>/dev/null
"$OPENSSL" pkcs8 -topk8 -in "$kg/k.pem" -outform DER -v2 aes-256-cbc -passout pass:x -out "$kg/enc.der" 2>/dev/null
"$OPENSSL" req -x509 -new -key "$kg/k.pem" -subj /CN=grid -days 1 -outform DER -out "$kg/cert.der" 2>/dev/null
"$OPENSSL" x509 -inform DER -in "$kg/cert.der" -out "$kg/cert.pem" 2>/dev/null
"$OPENSSL" pkcs12 -export -in "$kg/cert.pem" -inkey "$kg/k.pem" -passout pass:x -out "$kg/p12.der" 2>/dev/null
"$OPENSSL" pkey -in "$kg/k.pem" -pubout -outform DER -out "$kg/pub.der" 2>/dev/null
printf 'a PRIVATE KEY marker\n' > "$kg/marker.txt"; printf 'plain text\n' > "$kg/text.txt"
cat "$kg/cert.der" > "$kg/cert-byte.der"; printf 'x' >> "$kg/cert-byte.der"
cat "$kg/cert.der" "$kg/cert.der" > "$kg/cert-two.der"; : > "$kg/empty.der"
printf '\060\003\004\001a' > "$kg/short.der"; printf '\060\201\003\004\001a' > "$kg/long.der"
# The text form of a private key, as openssl prints it, without its first line, its first line
# with a public value only, and a text that only names its lines.
"$OPENSSL" pkey -in "$kg/k.pem" -text -noout > "$kg/text-ec.txt" 2>/dev/null
"$OPENSSL" genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$kg/rsa.pem" 2>/dev/null
"$OPENSSL" rsa -in "$kg/rsa.pem" -text -noout > "$kg/text-rsa.txt" 2>/dev/null
sed 1d "$kg/text-ec.txt" > "$kg/text-no-first.txt"; sed 3q "$kg/text-rsa.txt" > "$kg/text-first.txt"
printf 'The first line, Private-\113ey: here, comes before priv: or privateExponent:.\n' > "$kg/names.txt"
grid=0
for c in k.pem:key:no pkcs8.der:key:yes sec1.der:key:yes enc.der:key:yes p12.der:key:yes \
    marker.txt:key:no cert.der:none:yes pub.der:none:yes text.txt:none:no cert-byte.der:none:no \
    cert-two.der:none:no empty.der:none:no short.der:none:yes long.der:none:yes \
    text-ec.txt:key:no text-rsa.txt:key:no text-no-first.txt:key:no text-first.txt:key:no \
    names.txt:none:no; do
    f=${c%%:*}; r=${c#*:}; want_key=${r%%:*}; want_whole=${r#*:}; grid=$((grid + 1))
    [ -s "$kg/$f" ] || [ "$f" = empty.der ] || { bad "key grid: $f was not made"; continue; }
    if key_in "$kg/$f" 2>/dev/null; then got=key; else got=none; fi
    check "key_in: $f is $want_key" '[ "$got" = "$want_key" ]'
    if der_whole "$kg/$f"; then got=yes; else got=no; fi
    check "der_whole: $f is $want_whole" '[ "$got" = "$want_whole" ]'
done
check "key grid: 19 cases" '[ "$grid" -eq 19 ]'
err=$(key_in "$kg/pkcs8.der" 2>&1 >/dev/null)
check "key_in names what it found" '[ "$err" = "committed private key: $kg/pkcs8.der" ]'
for b in $names; do
    case $b in *.txt) continue ;; esac
    check "committed: $b is one DER object, nothing after it" 'der_whole "$fx/$b"'
done
# skeleton <DER file>: one line for each object that asn1parse lists: depth, prim or cons and tag.
# No offsets, lengths or values. An indefinite length adds an object, its end-of-contents (EOC).
# An extra object anywhere, such as an unsigned attribute holding a name or a key, changes it.
# UTCTime and GeneralizedTime count as one tag: a date after 2049 is a GeneralizedTime, as the
# leaves of a run after 2029 have.
skeleton() {
    "$OPENSSL" asn1parse -inform DER -in "$1" > "$work/asn1.txt" 2>/dev/null || return 1
    awk '{
        match($0, /d=[0-9]+/); d = substr($0, RSTART + 2, RLENGTH - 2)
        match($0, /(cons|prim): */); kind = substr($0, RSTART, 4); tag = substr($0, RSTART + RLENGTH)
        sub(/:.*/, "", tag); sub(/ *\[HEX DUMP\]/, "", tag); sub(/ +$/, "", tag)
        if (tag == "UTCTIME" || tag == "GENERALIZEDTIME") tag = "TIME"
        print d, kind, tag
    }' "$work/asn1.txt"
}
same_skeleton() { sk1=$(skeleton "$1") && sk2=$(skeleton "$2") && [ -n "$sk1" ] && [ "$sk1" = "$sk2" ]; }
# sizes <DER file>: the length of each primitive value, in the order asn1parse lists them. The
# skeleton does not see inside them: the TSTInfo of the token and the extensions of a certificate
# are such values.
sizes() {
    "$OPENSSL" asn1parse -inform DER -in "$1" > "$work/asn1.txt" 2>/dev/null || return 1
    awk '/ prim: / { match($0, / l= *[0-9]+/); v = substr($0, RSTART + 3, RLENGTH - 3)
        gsub(/ /, "", v); print v }' "$work/asn1.txt"
}
# near_sizes <file> <file>: as many primitive values, each within 8 bytes of the other. Between
# runs only the ECDSA signatures and the TSTInfo of the token (its nonce) change size. A P-256
# signature in DER is 72 bytes at most: 70 to 72 in most runs, 69 about once in 600, and 63 or
# less with a chance near 2^-56. A nonce is 9 bytes at most. The smallest private key in DER that
# OpenSSL reads is 30 bytes (secp112r1, no public key). The largest value here that no signature
# or other check binds is a 20-byte key identifier: 8 bytes more cannot hold such a key.
near_sizes() {
    sizes "$1" > "$work/sz1" && sizes "$2" > "$work/sz2" && [ -s "$work/sz1" ] &&
        [ "$(wc -l < "$work/sz1")" -eq "$(wc -l < "$work/sz2")" ] &&
        paste -d ' ' "$work/sz1" "$work/sz2" | awk '{ d = $1 - $2; if (d > 8 || d < -8) bad = 1 } END { exit bad }'
}
# The helpers on small DER files, written as octal escapes.
der() { printf "$2" > "$work/$1.der"; }
der t-utc '\060\017\027\015261209120000Z';  der t-gen '\060\021\030\01720261209120000Z'
der o-3 '\004\003abc';  der o-3b '\004\003\001\002\003';  der o-11 '\004\013abcdefghijk';  der o-12 '\004\014abcdefghijkl'
der d-1 '\060\005\060\000\004\001a';  der d-2 '\060\005\060\003\004\001a'
der c-cons '\240\000';  der c-prim '\200\000'
der i-def '\060\003\004\001a';  der i-inf '\060\200\004\001a\000\000'
der two '\060\006\004\002ab\004\000';  der one '\060\004\004\002ab'
printf 'not DER\n' > "$work/not.der"
check "skeleton: UTCTime and GeneralizedTime count as one tag" 'same_skeleton "$work/t-utc.der" "$work/t-gen.der"'
check "skeleton: an OCTET STRING printable or not, the same"   'same_skeleton "$work/o-3.der" "$work/o-3b.der"'
check "skeleton: an extra object differs"                      '! same_skeleton "$work/i-def.der" "$work/o-3.der"'
check "skeleton: an object at another depth differs"           '! same_skeleton "$work/d-1.der" "$work/d-2.der"'
check "skeleton: constructed and primitive differ"             '! same_skeleton "$work/c-cons.der" "$work/c-prim.der"'
check "skeleton: an indefinite length differs"                 '! same_skeleton "$work/i-def.der" "$work/i-inf.der"'
check "skeleton: a file that is not DER fails"                 '! same_skeleton "$work/not.der" "$work/not.der"'
der o-6 '\004\006abcdef'
check "value sizes: 3 bytes fewer pass, as a 69-byte ECDSA signature against a 72-byte one" 'near_sizes "$work/o-3.der" "$work/o-6.der"'
check "value sizes: 8 bytes more pass"                         'near_sizes "$work/o-11.der" "$work/o-3.der"'
check "value sizes: 9 bytes more fail"                         '! near_sizes "$work/o-12.der" "$work/o-3.der"'
check "value sizes: 9 bytes fewer fail"                        '! near_sizes "$work/o-3.der" "$work/o-12.der"'
check "value sizes: one value more fails"                      '! near_sizes "$work/two.der" "$work/one.der"'
check "value sizes: a file that is not DER fails"              '! near_sizes "$work/not.der" "$work/not.der"'
for b in $names; do
    case $b in *.txt) continue ;; esac
    check "committed: $b has the ASN.1 skeleton of the one made" 'same_skeleton "$fx/$b" "$out/$b"'
    check "committed: $b has the value sizes of the one made, within 8 bytes" 'near_sizes "$fx/$b" "$out/$b"'
done

check "committed: document.txt is the text the script signs" 'cmp -s "$fx/document.txt" "$out/document.txt"'
# shape <file.cer>: the certificate without serial, dates, key, signature and key identifiers.
shape() {
    "$OPENSSL" x509 -inform DER -in "$1" -noout -text -certopt no_serial,no_validity,no_sigdump,no_pubkey 2>/dev/null |
        awk '/Key Identifier:/ { print; getline; next } { print }'
    "$OPENSSL" x509 -inform DER -in "$1" -noout -text 2>/dev/null | grep -E '(Public Key Algorithm|Public-Key|NIST CURVE):'
}
# valid_for <file.cer>: notAfter minus notBefore, in seconds (dates as YYYY-MM-DD HH:MM:SSZ).
valid_for() {
    "$OPENSSL" x509 -inform DER -in "$1" -noout -startdate -enddate -dateopt iso_8601 2>/dev/null |
        awk -F'[=: -]' '
        function days(y, m, d) { if (m < 3) { y--; m += 12 }
            return 365 * y + int(y / 4) - int(y / 100) + int(y / 400) + int((153 * (m - 3) + 2) / 5) + d }
        { t = days($2, $3, $4) * 86400 + $5 * 3600 + $6 * 60 + $7 }
        /^notBefore=/ { b = t; nb++ } /^notAfter=/ { a = t; na++ }
        END { if (nb == 1 && na == 1) print a - b }'
}
for c in ca signer-rsa signer-ec tsa; do
    check "committed: $c.cer has the shape of the one made" '[ -n "$(shape "$out/$c.cer")" ] && [ "$(shape "$fx/$c.cer")" = "$(shape "$out/$c.cer")" ]'
    "$OPENSSL" x509 -inform DER -in "$fx/$c.cer" -out "$work/fx-$c.pem" 2>/dev/null
    days=7305; [ "$c" = ca ] && days=10958
    check "committed: $c.cer valid for $days days"  '[ "$(valid_for "$fx/$c.cer")" = "$((days * 86400))" ]'
done
check "committed: the CA is self-issued"         '"$OPENSSL" verify -CAfile "$work/fx-ca.pem" "$work/fx-ca.pem" > /dev/null 2>&1'
check "committed: signers and TSA issued by the committed CA" '(for c in signer-rsa signer-ec tsa; do "$OPENSSL" verify -CAfile "$work/fx-ca.pem" -purpose any "$work/fx-$c.pem" > /dev/null 2>&1 || exit 1; done)'
cer_dir=$fx
for b in document.txt.p7m cosigned.txt.p7m; do
    "$OPENSSL" cms -verify -binary -cades -inform DER -in "$fx/$b" -CAfile "$work/fx-ca.pem" \
        -out "$work/fx-$b.content" -signer "$work/fx-$b.signers" > /dev/null 2>&1; rc=$?
    check "committed: $b verified, with document.txt inside" '[ "$rc" -eq 0 ] && cmp -s "$work/fx-$b.content" "$fx/document.txt"'
done
check "committed: document.txt.p7m signed by signer-rsa" 'signed_by "$work/fx-document.txt.p7m.signers" signer-rsa'
check "committed: cosigned.txt.p7m signed by both signers" 'signed_by "$work/fx-cosigned.txt.p7m.signers" signer-rsa signer-ec'
"$OPENSSL" cms -verify -binary -cades -inform DER -in "$fx/document.txt.p7s" -content "$fx/document.txt" \
    -CAfile "$work/fx-ca.pem" -signer "$work/fx-p7s.signers" -out /dev/null > /dev/null 2>&1; rc=$?
check "committed: document.txt.p7s verified with document.txt" '[ "$rc" -eq 0 ]'
"$OPENSSL" cms -verify -binary -inform DER -in "$fx/document.txt.p7s" -CAfile "$work/fx-ca.pem" -out /dev/null > /dev/null 2>&1; rc=$?
check "committed: document.txt.p7s detached"     '[ -s "$fx/document.txt.p7s" ] && [ "$rc" -ne 0 ]'
check "committed: document.txt.p7s signed by signer-ec" 'signed_by "$work/fx-p7s.signers" signer-ec'
# -signer lists only the signers. Any other certificate in an envelope would be committed unread,
# with its names: each envelope holds exactly the certificates of its signers.
for b in document.txt.p7m:signer-rsa cosigned.txt.p7m:signer-rsa:signer-ec document.txt.p7s:signer-ec; do
    f=${b%%:*}; signers=$(printf '%s\n' "${b#*:}" | tr : ' ')
    "$OPENSSL" pkcs7 -inform DER -in "$fx/$f" -print_certs 2>/dev/null | sed -n '/^-----BEGIN/,/^-----END/p' > "$work/fx-$f.certs"
    check "committed: $f holds only the certificates of its signers" 'signed_by "$work/fx-$f.certs" $signers'
done
"$OPENSSL" ts -verify -data "$fx/document.txt.p7m" -in "$fx/document.txt.p7m.tst" -token_in \
    -CAfile "$work/fx-ca.pem" > /dev/null 2>&1; rc=$?
check "committed: the token stamps document.txt.p7m, verified" '[ "$rc" -eq 0 ]'
"$OPENSSL" pkcs7 -inform DER -in "$fx/document.txt.p7m.tst" -print_certs 2>/dev/null | sed -n '/^-----BEGIN/,/^-----END/p' > "$work/fx-tst.certs"
check "committed: the token holds the committed TSA certificate" 'signed_by "$work/fx-tst.certs" tsa'

echo "make-fixtures tests: $passed passed, $failed failed"
reached_end=yes
[ "$failed" -eq 0 ]
