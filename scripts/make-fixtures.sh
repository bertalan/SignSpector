#!/bin/sh
# Makes the synthetic fixtures of the tests: sh scripts/make-fixtures.sh OUT
#   OUT is a folder that does not exist yet, or is empty. Nothing in it is ever replaced. OUT as
#   given may not hold a folder named . or .., nor a newline: give a plain path.
# It writes these files into OUT: document.txt in plain text, the eight others in DER
# (check-public.sh reads DER, not base64):
#   ca.cer                test CA "SignSpector Test CA"
#   signer-rsa.cer        signer "Mario Rossi Test", RSA 2048
#   signer-ec.cer         signer "Maria Rossi Test", ECDSA P-256
#   tsa.cer               test TSA "SignSpector Test TSA"
#   document.txt          the signed content, with LF line ends
#   document.txt.p7m      attached CAdES-BES signature of document.txt by signer-rsa
#   document.txt.p7s      detached CAdES-BES signature of document.txt by signer-ec
#   cosigned.txt.p7m      the same content, signed by both signers (parallel signatures)
#   document.txt.p7m.tst  RFC 3161 time-stamp token of document.txt.p7m by the test TSA
# The .tsd fixture is made by Rust test helpers, not here (roadmap 0.3).
# Private keys exist only in a private temporary folder, removed at exit: never in OUT.
# Needs OpenSSL 3.2 or later (for -cades): $OPENSSL, else Homebrew openssl@3, else openssl in
# PATH. It uses its own configuration file, never the caller's or the system one: the version
# check runs with OPENSSL_CONF=/dev/null, and every later call with its own openssl.cnf.
# OUT must be on a file system with hard links: the files go into OUT with ln.
# Exit 0 made, 2 cannot make (usage, OUT not empty or not readable, TMPDIR is OUT, OpenSSL
# missing or too old, a failed step, a private folder that cannot be removed, standard output
# or standard error closed).
# OUT is made only after every OpenSSL step has worked. On failure or a signal, nothing it wrote
# stays: its files in OUT are removed, and so are the folders it made for OUT, if empty. It traps
# HUP INT QUIT ABRT ALRM PIPE TERM USR1 USR2: the signals a person or a program sends to stop a
# run; sh and dash both accept these names. The run counts as made only when done=yes is set,
# after its made: lines are printed. Until then, a failure or a signal removes the nine files,
# also during the last print. So a reader that closes early (PIPE, or an error when PIPE is
# ignored) fails the run too, and OUT is left as it was. A signal between done=yes and the first
# command of finish still gives exit 2, but the nine files then stay: they are complete.
# Known limits: KILL cannot be caught. After one, the keys stay in the private folder. A KILL
# while the files go into OUT also leaves there the stage folder (.make-fixtures.XXXXXX) and the
# files already linked. Another program can make a missing folder for OUT between the check for it
# and the mkdir. That folder then counts as made by the script: after a failure it is removed, if
# empty. A second signal before finish's first command can cut the cleanup short; no test can time
# that. STOP cannot be caught either, but it only pauses the run. Signals the kernel sends for a
# fault or a resource limit (ILL TRAP EMT BUS FPE SEGV SYS XCPU XFSZ) and profiling timers (VTALRM
# PROF) are not trapped: no one sends them to stop a run. Nor are IO and PWR: the system sends
# them for input and power events. Ctrl-C reaches the whole process group, mktemp too. It can stop
# mktemp after mktemp made its folder but before it printed the name. That empty folder then
# stays.
set -u

cannot() { printf 'Error: cannot make the fixtures: %s\n' "$1" >&2; exit 2; }
# Standard error and standard output must be open. A file the script opens could otherwise get
# the closed descriptor, and an error or a made: line would go into that file.
(exec 3>&2) || exit 2 # standard error closed: no message can be shown
(exec 3>&1) 2> /dev/null || cannot "standard output is closed: cannot print what it made"

[ "$#" -eq 1 ] && [ -n "$1" ] || { printf 'usage: %s OUT\n' "$0" >&2; exit 2; }
# A . or .. folder name would stop the walk in finish that removes the folders made for OUT. A
# newline would hide a folder from it: $(dirname) drops a trailing newline.
case /$1/ in */./*|*/../*) cannot "OUT has a folder named .. or . ($1): give a plain path" ;; esac
case $1 in *"
"*) cannot "OUT has a newline in a folder name: give a plain path" ;; esac
out=$1
case $out in /*) ;; *) out=$PWD/$out ;; esac
# Slashes at the end are dropped, so each made: line has one slash before the name. / stays.
while :; do case $out in /) break ;; */) out=${out%/} ;; *) break ;; esac; done
# The folder of the keys is made in tmp: if tmp is OUT, also through a link, the keys would be
# made inside OUT. A tmp inside OUT makes OUT not empty, so only this case is left. It is checked
# before the emptiness of OUT, so that this message is the one given.
tmp=${TMPDIR:-/tmp}
if [ "$out" -ef "$tmp" ]; then
    cannot "TMPDIR is OUT ($out): the keys would be made inside OUT; give another TMPDIR or OUT"
fi
if [ -e "$out" ]; then
    [ -d "$out" ] || cannot "$out exists and is not a folder"
    # A listing that fails says nothing: OUT may hold files, so it is refused too.
    entries=$(ls -A "$out") || cannot "cannot read $out: nothing in it is ever replaced"
    [ -z "$entries" ] || cannot "$out is not empty: nothing in it is ever replaced"
fi

if [ -z "${OPENSSL:-}" ]; then
    prefix=$(brew --prefix openssl@3 2>/dev/null) && [ -x "$prefix/bin/openssl" ] &&
        OPENSSL=$prefix/bin/openssl || OPENSSL=openssl
fi
# A path with a slash is relative to this folder: made absolute before the cd into the private one.
case $OPENSSL in /*) ;; */*) OPENSSL=$PWD/$OPENSSL ;; esac
# The version check reads no configuration: its own is made later, in the private folder.
version=$(OPENSSL_CONF=/dev/null "$OPENSSL" version 2>/dev/null) ||
    cannot "OpenSSL 3.2 or later is needed: '$OPENSSL' does not run"
case $version in
    "OpenSSL 3."[2-9]*|"OpenSSL 3."[1-9][0-9]*|"OpenSSL "[4-9]*|"OpenSSL "[1-9][0-9]*) ;;
    *) cannot "OpenSSL 3.2 or later is needed, found: $version" ;;
esac

# At exit, finish removes the private folders. On failure (done is not yes) it first removes each
# file it linked into OUT: only a name that is the same file as its copy in stage, so never
# another program's file. A file linked into a folder put under that name is removed the same way.
# After stage, it removes the folders it made for OUT, from OUT up to new, the highest one, if
# they are empty; a level that was never made is skipped. A folder it cannot remove (stage, or
# work with the keys) is named in an error, and the run exits 2, even after done=yes.
done=no; written=; new=; stage=; work=; left=
signals='HUP INT QUIT ABRT ALRM PIPE TERM USR1 USR2' # the signals it traps (header)
finish() {
    trap '' $signals # a signal now would stop finish before it removed the keys
    if [ "$done" != yes ]; then
        for n in $written; do
            for p in "$out/$n" "$out/$n/$n"; do
                if [ "$p" -ef "$stage/$n" ]; then rm -f "$p"; fi
            done
        done
    fi
    if [ -n "$stage" ] && ! rm -rf "$stage"; then
        printf 'Error: cannot remove %s: remove that folder from OUT\n' "$stage" >&2; left=yes
    fi
    if [ "$done" != yes ]; then
        d=$out
        while [ -n "$new" ]; do
            if [ -d "$d" ]; then rmdir "$d" 2> /dev/null || break; fi
            [ "$d" != "$new" ] || break
            d=$(dirname "$d")
        done
    fi
    if [ -n "$work" ] && ! rm -rf "$work"; then
        printf 'Error: cannot remove %s: the private keys are still there; remove that folder\n' \
            "$work" >&2; left=yes
    fi
    [ -z "$left" ] || exit 2
}
trap finish EXIT
# Set before the first folder is made. The shell runs a trap between commands, so each name is
# assigned before a signal stops the run, and finish can remove what it names.
trap 'exit 2' $signals

# The private keys live here, and nowhere else. mktemp -d makes it readable by the owner only.
work=$(mktemp -d "$tmp/make-fixtures.XXXXXX") || cannot "mktemp failed"
# A relative TMPDIR gives a relative name: made absolute before the cd, so that the configuration
# is found and finish removes the keys.
case $work in /*) ;; *) work=$PWD/$work ;; esac
cd "$work" || cannot "cannot enter $work"
mkdir out || cannot "mkdir failed"

# Our own configuration: names, extensions and the TSA. Paths are relative to $work.
OPENSSL_CONF=$work/openssl.cnf; export OPENSSL_CONF
cat > openssl.cnf <<'EOF' || cannot "cannot write the configuration"
[ req_ca ]
prompt = no
distinguished_name = dn_ca
[ dn_ca ]
C = IT
O = SignSpector Test
CN = SignSpector Test CA

[ req_signer_rsa ]
prompt = no
distinguished_name = dn_signer_rsa
[ dn_signer_rsa ]
C = IT
O = SignSpector Test
CN = Mario Rossi Test
# An invalid codice fiscale: Z is no month letter.
serialNumber = TINIT-RSSMRA00Z00Z000Z

[ req_signer_ec ]
prompt = no
distinguished_name = dn_signer_ec
[ dn_signer_ec ]
C = IT
O = SignSpector Test
CN = Maria Rossi Test
serialNumber = TINIT-RSSMRA00Z00Z001Z

[ req_tsa ]
prompt = no
distinguished_name = dn_tsa
[ dn_tsa ]
C = IT
O = SignSpector Test
CN = SignSpector Test TSA

[ ext_ca ]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
[ ext_signer_rsa ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, nonRepudiation
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
subjectAltName = email:mario.rossi.test@example.com
[ ext_signer_ec ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, nonRepudiation
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
subjectAltName = email:maria.rossi.test@example.com
[ ext_tsa ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, timeStamping
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid

[ tsa ]
default_tsa = tsa_config
[ tsa_config ]
serial = tsa-serial
signer_cert = tsa.pem
signer_key = tsa.key
signer_digest = sha256
# 2.999 is the OID arc for examples (ITU-T X.660).
default_policy = 2.999.1
digests = sha256
tsa_name = yes
ess_cert_id_alg = sha256
EOF

# Each OpenSSL step logs here; a failed step shows the log and stops.
ossl() { "$OPENSSL" "$@" >> log 2>&1 || { cat log >&2; cannot "openssl $1 failed"; }; }

# The CA: RSA 2048, 30 years. The leaves: 20 years, so they end before the CA.
ossl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out ca.key
ossl req -new -x509 -config openssl.cnf -section req_ca -extensions ext_ca \
    -key ca.key -days 10958 -sha256 -out ca.pem
# leaf <name> <genpkey options...>: key, request, and certificate issued by the CA.
leaf() {
    name=$1; section=$(printf '%s' "$1" | tr '-' '_'); shift
    ossl genpkey -quiet "$@" -out "$name.key"
    ossl req -new -config openssl.cnf -section "req_$section" -key "$name.key" -out "$name.csr"
    ossl x509 -req -in "$name.csr" -CA ca.pem -CAkey ca.key -set_serial "$serial" -days 7305 \
        -sha256 -extfile openssl.cnf -extensions "ext_$section" -out "$name.pem"
}
serial=4097; leaf signer-rsa -algorithm RSA -pkeyopt rsa_keygen_bits:2048
serial=4098; leaf signer-ec -algorithm EC -pkeyopt ec_paramgen_curve:P-256
serial=4099; leaf tsa -algorithm RSA -pkeyopt rsa_keygen_bits:2048
for c in ca signer-rsa signer-ec tsa; do ossl x509 -in "$c.pem" -outform DER -out "out/$c.cer"; done

# The content has LF line ends. -binary signs its bytes as they are (no MIME line ends).
printf 'Synthetic test document for SignSpector.\nIt is signed by test keys only.\n' \
    > out/document.txt || cannot "cannot write document.txt"
ossl cms -sign -binary -nodetach -cades -md sha256 -signer signer-rsa.pem -inkey signer-rsa.key \
    -in out/document.txt -outform DER -out out/document.txt.p7m
ossl cms -sign -binary -cades -md sha256 -signer signer-ec.pem -inkey signer-ec.key \
    -in out/document.txt -outform DER -out out/document.txt.p7s
ossl cms -sign -binary -nodetach -cades -md sha256 -signer signer-rsa.pem -inkey signer-rsa.key \
    -signer signer-ec.pem -inkey signer-ec.key -in out/document.txt -outform DER \
    -out out/cosigned.txt.p7m

# The time stamp of the signed file, with the TSA certificate inside the token.
ossl ts -query -data out/document.txt.p7m -sha256 -cert -out request.tsq
ossl ts -reply -config openssl.cnf -queryfile request.tsq -token_out -out out/document.txt.p7m.tst

# All made: only now OUT gets the files. They are copied into a private folder inside OUT, on
# the same file system, then each one is linked to its name. A name already in OUT, of any kind,
# stops the run. ln follows a link to a folder, and puts its file into a folder: so after each
# ln the name must be the same file as its copy. Otherwise the run stops and finish removes what
# was linked. Nothing in OUT is replaced, and nothing stays in a folder put there.
d=$out; while [ ! -d "$d" ]; do new=$d; d=$(dirname "$d"); done
mkdir -p "$out" || cannot "cannot make $out"
stage=$(mktemp -d "$out/.make-fixtures.XXXXXX") || cannot "mktemp failed in $out"
for f in out/*; do cat "$f" > "$stage/${f#out/}" || cannot "cannot write into $out"; done
for f in out/*; do
    n=${f#out/}
    if [ -e "$out/$n" ] || [ -L "$out/$n" ]; then
        cannot "$out/$n exists: a file in OUT is never replaced"
    fi
    written="$written $n" # before ln: an ln stopped after it linked leaves a file finish knows
    ln "$stage/$n" "$out/$n" 2> /dev/null ||
        cannot "cannot create $out/$n: it is there already, or OUT's file system has no hard links"
    [ "$out/$n" -ef "$stage/$n" ] ||
        cannot "$out/$n is not the file it made: a link or a folder was put there"
done
# Made only when done=yes is set: until then, a failed print or a signal removes the nine files.
# In a subshell: bash keeps a line it failed to print, and the next print to stderr would show it.
( for n in $written; do printf 'made: %s\n' "$out/$n" || exit 1; done ) ||
    cannot "cannot print what it made"
done=yes
