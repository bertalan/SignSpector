#!/bin/sh
# The repository is PUBLIC: refuse anything that may carry personal or sensitive data.
#   scripts/check-public.sh --staged          files in the index (pre-commit hook)
#   scripts/check-public.sh --range BASE TIP  every commit of a push (pre-push hook, CI):
#       BASE = a commit     commits in BASE..TIP
#       BASE = remote:NAME  commits of TIP not on any branch of that remote (new branch);
#                           other remotes never hide commits
#       BASE = tip          TIP only (scheduled runs)
#     For each commit: the files it adds or changes, its message, author and committer;
#     then the whole tree of TIP, and when TIP is an annotated tag, the message and tagger of
#     that tag and of every tag it points to through other tags.
#     Shallow clones are refused (exit 2): they cannot see the history.
#   scripts/check-public.sh --message FILE    a commit message being written (commit-msg hook)
# Exit 0 clean, 1 content blocked, 2 cannot check (bad revision, git error): never a silent pass.
# A false positive is solved by changing this script in a reviewed commit, never with --no-verify.
#
# Known limits (not detected): names of people, phone numbers, host names, IP addresses,
# lower-case codici fiscali, text stored as UTF-16 (BMPString) or base64 (base64 envelopes:
# fixtures must be DER), a private key in DER form that does not start its file (any allowed path;
# in tests/fixtures/ the fixture suite covers it: each DER file there must have the ASN.1 skeleton
# and the value sizes of the same file made by a fresh run, and the pre-commit hook runs the suite
# with that folder as in the index, roadmap 0.3), a private key in any form other than DER, PEM,
# OpenSSH, PuTTY or the text form of openssl (such as PVK, MSBLOB, a binary GnuPG secret key, a
# JKS keystore, an age key line; owner's decisions of 2026-12-11), a key header made by hand with
# lengths that are not minimal inside it (such as the version as 02 81 01 00), a private key
# re-encoded as text by a second tool (asn1parse, a hex dump such as xxd, hexdump or od, base64 of
# DER, a PEM body without its marker lines, JWK; owner's decision of 2026-12-11), branch names;
# at commit time, text below a hand-typed copy of git's scissors block (pre-push catches it).
# Review remains necessary.
# Refused although they hold no key: bare CMS CompressedData, EncryptedData or DigestedData (no
# ContentInfo around them) start 30 L 020100 30 L 06, as PKCS#8 does; a file with a length in 5
# bytes or more at the start, or where a key header has its second length (no tool writes one);
# a file of explicit EC parameters (ecparam -param_enc explicit) starts 30 L 020101 30, as PKCS#8
# version 1 does; a text file that starts as a key header does (0 and an accented letter: 30 c3);
# a text line that holds only the name of a private value of openssl's text form, such as a YAML
# key "seed:" or "dk:" with its value on the lines below.
set -uf
# Byte-wise matching: binary files (real .p7m) carry names and codici fiscali in clear text.
export LC_ALL=C

cannot() { echo "Error: cannot check: $1" >&2; exit 2; }

tmp=$(mktemp) || cannot "mktemp failed"
trap 'rm -f "$tmp"' EXIT

# 1. Allowlist of paths: anything else needs a deliberate change here.
allowed='^(LICENSE|(README|CLAUDE|CHANGELOG|CONTRIBUTING|SECURITY)\.md|Cargo\.(toml|lock)|(rust-toolchain|clippy|deny|bacon|rustfmt)\.toml'
allowed="$allowed"'|\.git(ignore|attributes)|\.githooks/[a-z-]+|\.cargo/config\.toml|\.config/nextest\.toml'
allowed="$allowed"'|\.github/[A-Za-z0-9_/-]+\.ya?ml|\.claude/agents/[a-z0-9-]+\.md|scripts/[a-z0-9-]+\.sh'
allowed="$allowed"'|src/[A-Za-z0-9_/]+\.rs|tests/[a-z0-9_]+\.rs|tests/fixtures/[A-Za-z0-9_./-]+|docs/(audits/)?[a-z0-9-]+\.md)$'
# Key material is never committed, not even test keys (the fixture generator makes them in a
# temporary folder and removes them at exit).
denied='\.(p12|pfx|key|pem)$'

# 2. Content that must never appear. [x] brackets keep this file from matching itself.
#    Trusted lists are never stored here: the release build downloads them (design R44).
email='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
# Whole addresses that may appear: fake test domains and no-reply addresses.
email_ok='^([^@]+@(example\.(com|org|net)|[a-z0-9.-]+\.(test|invalid|example))|noreply@[a-z0-9.-]+|[0-9]+\+[A-Za-z0-9-]+@users\.noreply\.github\.com)$'
# User folders: macOS, Linux, Windows (also as written in source strings, or with forward slashes).
local_path='/[U]sers/[^/[:space:]]+|/home/[A-Za-z][^/[:space:]]*|[A-Za-z]:[\\/]+([U]sers|Documents and Settings)[\\/]'
# No word boundaries: inside DER the next byte is often a tag such as 0x30/0x31 ("0"/"1").
codice_fiscale='[A-Z]{6}[0-9LMNPQRSTUV]{2}[A-EHLMPRST][0-9LMNPQRSTUV]{2}[A-Z][0-9LMNPQRSTUV]{3}[A-Z]'
# The text form of a private key (openssl pkey -text, openssl rsa -text): its first line, or a
# line that holds only the name of a private value, as a dump without its first line has.
key_text='Private-[K]ey:( \(|[[:space:]]*$)|^[[:space:]]*(priv|privateExponent|prime[12]|private-key|seed|dk):[[:space:]]*$'
secret="BEGIN [A-Z ]*PRIVATE KEY|P[u]TTY-User-Key-File-[0-9]+:|$key_text|"'ghp_[A-Za-z0-9]{20,}|github_[p]at_|sk-[a]nt-|AKIA[0-9A-Z]{16}|xox[bp]-'
# A private key in DER form, read from the first bytes of a file as hex. After the SEQUENCE
# header: version 0 or 1 and an algorithm (PKCS#8), version 0 or 1 and an INTEGER (RSA, also
# multi-prime RSA and DSA), version 1 and an OCTET STRING (EC, SEC 1), an encryption algorithm
# of PKCS#5 or PKCS#12 (encrypted PKCS#8), or version 3 and a data or signed-data content
# (PKCS#12). Certificates, CMS envelopes, time-stamp requests and tokens, public keys and CRLs
# start in other ways. A length is short, indefinite (80, BER) or long, in 1 to 4 bytes. The
# longest header, PKCS#12 with lengths in four bytes, is 26 bytes: od reads 32. A length in 5
# bytes or more (85 to ff) is padded with zero bytes, which no tool writes but OpenSSL reads: at
# the start, or where a key header has its second length, it refuses the file.
der_len='([0-7][0-9a-f]|80|81[0-9a-f]{2}|82[0-9a-f]{4}|83[0-9a-f]{6}|84[0-9a-f]{8})'
der_huge='(8[5-9a-f]|[9a-f][0-9a-f])'
der_key="^30$der_len(02010[01]30$der_len""06|02010[01]02|02010104|30$der_len""06(092a864886f70d0105|0a2a864886f70d010c01)"
der_key="$der_key|02010330$der_len""06092a864886f70d01070[12])|^30$der_huge|^30$der_len(02010[013])?30$der_huge"

fail=0
problem() { echo "  $1: $2" >&2; fail=1; }

# The DER rule, on file contents only: a message, an identity or a list of names is text, and
# may start with the same bytes. $1 names the file in messages.
scan_der() {
    head=$(od -An -v -tx1 -N 32 "$tmp") || cannot "od failed on $1"
    if printf '%s\n' "$head" | tr -d ' \t\n' | grep -Eq "$der_key"; then problem "$1" "private key in DER form"; fi
}

# Scans the file $tmp; $1 names it in messages.
scan_tmp() {
    content=$(grep -aE "$secret|$local_path|$codice_fiscale|$email" "$tmp")
    rc=$?
    [ "$rc" -eq 1 ] && return 0          # no match
    [ "$rc" -eq 0 ] || cannot "grep failed on $1"
    known=0                              # did the match fall in a known category?
    if printf '%s\n' "$content" | grep -aEq "$secret"; then problem "$1" "private key or token"; known=1; fi
    if printf '%s\n' "$content" | grep -aEq "$local_path"; then problem "$1" "local path with a user name"; known=1; fi
    if printf '%s\n' "$content" | grep -aEq "$codice_fiscale"; then problem "$1" "possible codice fiscale"; known=1; fi
    if printf '%s\n' "$content" | grep -aEq "$email"; then
        known=1                          # allowed addresses (example.com, noreply) are fine
        printf '%s\n' "$content" | grep -aEo "$email" | grep -aEvq "$email_ok" && problem "$1" "email address"
    fi
    # The combined pattern matched but no category did (e.g. a NUL inside the match): block.
    [ "$known" -eq 1 ] || problem "$1" "unrecognised match, check by hand"
    return 0
}

scan_text() { printf '%s\n' "$2" > "$tmp"; scan_tmp "$1"; }

# check_files PREFIX FILES: paths and contents; PREFIX is ":" (index) or "REV:".
check_files() {
    old_ifs=$IFS
    IFS='
'
    for f in $2; do
        if ! printf '%s\n' "$f" | grep -aEq "$allowed"; then
            problem "$f" "path not allowed in the public repository"
            continue
        fi
        if printf '%s\n' "$f" | grep -aEq "$denied"; then
            problem "$f" "key material is never committed"
            continue
        fi
        git show "$1$f" > "$tmp" || cannot "cannot read $1$f"
        scan_der "$f"
        scan_tmp "$f"
    done
    IFS=$old_ifs
    scan_text "file names" "$2"
}

verify_commit() { git rev-parse --verify --quiet "$1^{commit}" >/dev/null || cannot "not a commit: $1"; }

# Message, author and committer of a commit: all published.
check_meta() {
    meta=$(git log -1 --format='%an <%ae>%n%cn <%ce>%n%B' "$1") || cannot "git log failed on $1"
    scan_text "commit $(git rev-parse --short "$1") (identity or message)" "$meta"
}

# Files a commit adds or changes (whole tree for merges).
commit_files() {
    line=$(git rev-list --parents -n 1 "$1") || cannot "git rev-list failed on $1"
    parents=$(printf '%s\n' "$line" | wc -w)
    if [ "$parents" -gt 2 ]; then
        git -c core.quotepath=off ls-tree -r --name-only "$1" || cannot "git ls-tree failed on $1"
    else
        git -c core.quotepath=off diff-tree --root -r --no-commit-id --name-only --diff-filter=ACMRT "$1" \
            || cannot "git diff-tree failed on $1"
    fi
}

tree_files() { git -c core.quotepath=off ls-tree -r --name-only "$1" || cannot "git ls-tree failed on $1"; }

case "${1:-}" in
    --staged)
        files=$(git -c core.quotepath=off diff --cached --name-only --diff-filter=ACMRT) || cannot "git diff failed"
        check_files ":" "$files" ;;
    --range)
        base=${2:-}; tip=${3:-}
        [ -n "$base" ] && [ -n "$tip" ] || cannot "usage: --range BASE TIP"
        verify_commit "$tip"
        [ "$(git rev-parse --is-shallow-repository)" = false ] || cannot "shallow clone: fetch the full history"
        case "$base" in
            tip)      commits="" ;;
            remote:*) commits=$(git rev-list "$tip" --not --remotes="${base#remote:}") || cannot "git rev-list failed" ;;
            *)       verify_commit "$base"
                     commits=$(git rev-list "$base..$tip") || cannot "git rev-list failed" ;;
        esac
        n=0
        for c in $commits; do
            files=$(commit_files "$c") || exit 2
            check_files "$c:" "$files"
            check_meta "$c"
            n=$((${n:?} + 1))
        done
        files=$(tree_files "$tip") || exit 2
        check_files "$tip:" "$files"
        check_meta "$tip"
        # A tag can point to another tag: every message and tagger down the chain is published.
        obj=$tip
        while :; do
            kind=$(git cat-file -t "$obj") || cannot "cannot read object $obj"
            [ "$kind" = tag ] || break
            git cat-file tag "$obj" > "$tmp" || cannot "cannot read tag $obj"
            scan_tmp "tag $obj"
            obj=$(sed -n '1s/^object //p' "$tmp")   # if empty, the next cat-file -t fails: exit 2
        done
        echo "public check: $n commits and the tree of $(git rev-parse --short "$tip") scanned" ;;
    --message)
        [ -f "${2:-}" ] && [ -r "$2" ] || cannot "message file missing or not a file"
        # Comment lines are scanned too (`git commit -m` keeps them), but not the diff that
        # `git commit -v` appends: the text is cut at git's scissors block (the scissors line
        # followed by git's warning line). A lone scissors line is not cut. Known limit: a
        # hand-typed copy of the whole block looks the same and is cut here too; pre-push
        # scans the stored message and refuses it (tested in test-hooks.sh).
        awk -v sc='# ------------------------ >8 ------------------------' \
            -v warn='# Do not modify or remove the line above.' '
            held { if ($0 == warn) exit; print sc; held = 0 }
            $0 == sc { held = 1; next }
            { print }' "$2" > "$tmp" \
            || cannot "cannot read $2"
        scan_tmp "commit message" ;;
    *) echo "usage: $0 --staged | --range BASE|remote:NAME|tip TIP | --message FILE" >&2; exit 2 ;;
esac

if [ "$fail" -ne 0 ]; then
    echo "Error: the repository is public, content blocked (see above)." >&2
    exit 1
fi
