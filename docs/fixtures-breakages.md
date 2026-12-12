# Which breakages proved the tests of step 0.3?

Every rule of `scripts/make-fixtures.sh` was broken on a copy. So were the rules of its test
suite, of `scripts/run-fixture-tests.sh`, of the pre-commit hook and of the CI step of this step,
and the detection of DER keys in `scripts/check-public.sh`. For each breakage a check failed.
The exceptions are listed at the end: breakages that change nothing, and windows that no test
can time. This file is the evidence for the last "Done when" item of roadmap 0.3 (owner's
decision, 2026-12-08).

## How was each breakage made?

On a copy of the repository files outside the repository, never in the working tree. One rule
was broken in the copy, then the copy's own suite ran: `scripts/test-make-fixtures.sh` under
`sh` and `dash`, or `scripts/test-scripts.sh`, or `scripts/test-hooks.sh`. A breakage counts as
noticed when at least one check failed. The tables give one failed check for each breakage, by
the name the suite printed at the time. They leave out the name of the shell, `sh, ` or `dash, `,
that `scripts/test-make-fixtures.sh` prints in front of most of its checks. The breakages ran in
the author's work and in the reviews of PR #6, from 2026-12-07 to 2026-12-11. Test keys for the
breakages were made in temporary folders and removed after the run.

Some checks were renamed later. A row whose breakage ran before the rename gives the old name;
a row whose breakage ran after it gives the new one. So the check on standard output closed has
its new name in the row "no check that standard output is open" and its old name in the row
"the made: lines printed outside a subshell". The old names and the names now:

- `OUT a/../b: exit 2, refused before anything is made` and
  `OUT with a newline: exit 2, refused before anything is made`: now one check for each form of
  a grid, `OUT '<form>': refused, exit 2, says why, nothing made`, such as `OUT 'x/../y'` and
  `OUT 'a\n/b'`;
- `standard output closed: exit 2, OUT not made, no made: line`: now
  `standard output closed: exit 2, refused before any key, OUT not made, no made: line`;
- `PATH without brew: the other entries stay, in order`: now
  `PATH without brew: the other entries stay, in order (Git for Windows: /mingw64/bin, /cmd)`;
- `run-fixture-tests.sh: started with PIPE ignored, the tests start with PIPE at its default
  action`: now the same name followed by `; their exit status is its own`.

A few cells name two checks in one, such as
`skip of a PATH without openssl, outside Windows: one failure (on Windows: a note)`, for
`..., outside Windows: one failure` and `..., on Windows: a note, no failure`. Others describe a
group of checks, such as "the skeleton check of the small DER files for that rule".

## Which breakages of the arguments and OUT did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| two arguments accepted | two arguments: exit 2 and usage |
| no argument accepted | no argument: exit 2 and usage |
| an empty argument accepted | an empty argument: exit 2 and usage |
| a relative OUT not made absolute | relative OUT: made in the current folder |
| a non-empty OUT accepted | folder not empty: exit 2 |
| hidden files not seen (`ls`, not `ls -A`) | folder with a hidden file: exit 2 |
| a file as OUT accepted | a file in place of the folder: exit 2 |
| a failed listing of OUT counts as empty | an OUT it cannot read: exit 2, says so |
| no refusal of `.` or `..` in OUT | OUT a/../b: exit 2, refused before anything is made |
| only `..` refused, not `.` | OUT '.': refused, exit 2, says why, nothing made |
| the `.` and `..` refusal without the slashes around `$1` | OUT '.': refused, exit 2, says why, nothing made |
| an OUT with a newline not refused | OUT with a newline: exit 2, refused before anything is made |
| the newline refusal only before a slash | OUT 'a/b\n': refused, exit 2, says why, nothing made |
| slashes at the end of OUT kept | OUT with a slash at the end: made: lines without // |
| `/` not kept when slashes are dropped | OUT /: exit 2, not empty, no key made |

## Which breakages of the choice of OpenSSL and its configuration did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| openssl from PATH by default, never Homebrew | makes the fixtures: exit 0 |
| `$OPENSSL` ignored | refuses 'LibreSSL 3.3.6': exit 2, OUT not made |
| any version accepted | refuses 'LibreSSL 3.3.6': exit 2, OUT not made |
| OpenSSL 3.0 and 3.1 accepted | refuses 'OpenSSL 3.0.13 30 Jan 2024': exit 2, OUT not made |
| the floor raised to 3.5 | accepts 'OpenSSL 3.2.0 23 Nov 2023' and an empty folder |
| OpenSSL 3.9 refused | accepts 'OpenSSL 3.9.1 1 Jan 2029' and an empty folder |
| OpenSSL 3.10 refused | accepts 'OpenSSL 3.10.0 1 Jan 2030' and an empty folder |
| OpenSSL 4 refused | accepts 'OpenSSL 4.0.0 1 Jan 2031' and an empty folder |
| OpenSSL 10 refused | accepts 'OpenSSL 10.0.0 1 Jan 2040' and an empty folder |
| an openssl that does not run accepted | an openssl that does not run: exit 2 |
| a Homebrew prefix taken without an openssl in it | brew without openssl@3: openssl from PATH |
| a relative `OPENSSL` kept relative | a relative OPENSSL: found from the current folder |
| the system OpenSSL configuration used | accepts 'OpenSSL 3.10.0 1 Jan 2030' and an empty folder |
| `OPENSSL_CONF` set but not exported | no OPENSSL_CONF given: version with /dev/null, 20 calls with its own |
| the version check reads the caller's configuration | no OPENSSL_CONF given: version with /dev/null, 20 calls with its own |
| failed steps ignored | a failing step: exit 2 |
| a failed step does not show the log | a failing step: shows the OpenSSL log |

## Which breakages of the keys and temporary folders did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| the temporary folder readable by all | keys made in a private folder |
| the temporary folder in the current folder | keys made in a folder inside TMPDIR |
| the temporary folder not removed | a failing step: temporary folder removed |
| a failing `mktemp` goes on | mkfail: exit 2, no key made |
| a failed second `mktemp` goes on | the second mktemp fails: exit 2, says so, nothing left |
| a failing `cd` goes on | mkghost: exit 2, no key made |
| a relative TMPDIR kept relative after the `cd` | a relative TMPDIR: exit 0, nine files |
| an empty TMPDIR taken as given | TMPDIR empty: keys made in /tmp, that folder removed, current folder empty |
| the current folder as the default temporary root | TMPDIR not set, ok: keys made in /tmp, that folder removed, current folder empty |
| the TMPDIR-is-OUT check with another default | TMPDIR not set, OUT /tmp: refused as TMPDIR, no key made |
| TMPDIR equal to OUT not refused | TMPDIR is OUT (same): exit 2, says so, no key made, OUT left empty |
| TMPDIR compared with OUT by path, not as a file | TMPDIR is OUT (link): exit 2, says so, no key made, OUT left empty |
| a private key copied into OUT | exactly the nine files |
| the CA key in DER written over `ca.cer` | no private key in OUT (9 files read) |
| the four keys, or only `ca.key`, copied into the stage folder | that folder holds exactly the nine files at each link, no key |
| the status of the removal of the folder of the keys ignored | the folder of the keys cannot be removed: exit 2, says the keys are left |

## Which breakages of the writing into OUT did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| OUT made before the steps | a failing step: OUT not made |
| a stray file in OUT (the request) | exactly the nine files |
| an existing file in OUT replaced (no `set -C`) | race-pre: a file put in OUT: exit 2, never replaced |
| on failure the files written are not removed | race-pre: the files written before are removed |
| each file reported as made before all are written | race-pre: says it made nothing |
| the files moved into OUT as in the first version | race-pre: a file put in OUT: exit 2, never replaced |
| `cp` replaces a file put in OUT | TERM while linking: exit 2, OUT left empty |
| a failing copy goes on | catpre: a failing copy: exit 2, nothing made |
| no check before `ln` that the name is free | race-pre: a file put in OUT: exit 2, never replaced |
| no check after `ln` that the name is the file it made | put-ln-dir: exit 2, says why and that it made nothing |
| a dangling link in OUT not refused before `ln` | put-ts-dangling: exit 2, says why and that it made nothing |
| the `ln` error does not name hard links | no hard links: exit 2, says so, OUT left empty |
| the stage folder made in the private folder, not in OUT | the nine files linked from a private folder inside OUT |
| the private folder left in OUT after a failure | catpre: OUT left as it was, empty |
| the status of the removal of the stage folder ignored | the stage folder cannot be removed: exit 2, names it |
| finish does not remove a file linked into a folder put there | put-ln-dir: OUT holds only what was put there |
| finish removes a name that is not its own file | put-ln-link: OUT holds only what was put there |
| finish removes a file with the same bytes, not only the same file | a copy with the same bytes put in OUT: exit 2, the copy stays |
| finish removes a file behind a same-named folder or link, without the `-ef` guard | another program's tsa.cer behind a link in OUT: exit 2, that file stays |
| finish prints the errors but does not exit 2 | the folder of the keys cannot be removed: exit 2, says the keys are left |
| the folders it made for OUT stay, or are not found | catnew: the folders it made are removed |
| `rmdir` goes above the folders it made | catnew: the folders it made are removed |
| `rmdir` stops at a level that was never made | mkpart: exit 2, the folders it made are removed |
| the folders made for OUT removed even when not empty | put-newout: the other file and its folders stay, its own files are gone |
| `echo` instead of `printf` for the made: lines | a backslash in OUT: printed as it is |
| errors printed with `echo` | a backslash in OUT: printed as it is in an error |
| no list of made files | says what it made |
| no check that standard output is open | standard output closed: exit 2, refused before any key, OUT not made, no made: line |
| no check that standard error is open | standard error closed: exit 2, refused before any key, OUT not made, no made: line |

## Which breakages of the signals and the end of a run did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| no signal trap | stopped by TERM: temporary folder removed, and the same check for each signal |
| HUP, INT, QUIT, ABRT, ALRM, PIPE, TERM, USR1 or USR2 left out of the signals it traps (one breakage each) | stopped by that signal: exit 2, OUT not made |
| USR2 left out of the signals it traps, as the suite reads them | the signals it traps: read from the script, the nine of its header among them |
| the `signals=` line in double quotes, so the suite reads nothing | the signals it traps: read from the script, the nine of its header among them |
| traps set after the first `mktemp` | TERM while mktemp makes folder 1: exit 2, nothing left |
| a signal while linking stops at once, or a held signal is never acted on | TERM while linking: exit 2, OUT left empty |
| a name recorded after `ln` | TERM while linking: exit 2, OUT left empty |
| on failure the files linked are not removed | TERM while linking: exit 2, OUT left empty |
| finish does not ignore the signals, or ignores only HUP INT TERM | TERM (QUIT) while finish removes the keys: exit 0, nine files, no key left |
| the exit 2 trap set only for HUP INT TERM | stopped by QUIT: exit 2, OUT not made |
| a failed print of the made: lines does not fail the run | PIPE ignored, a reader that closes early: exit 2, OUT empty, no key left |
| `done=yes` set before the made: lines are printed | PIPE trapped, a reader that closes early: exit 2, OUT empty, no key left |
| the made: lines printed outside a subshell | standard output closed: exit 2, OUT not made, no made: line |

## Which breakages of the fixtures the script makes did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| certificates in PEM, or `.p7m` in PEM | no PEM in OUT |
| `.p7m` detached (no `-nodetach`), or no `-cades` | document.txt.p7m: openssl cms -verify -cades accepts it, no content given |
| `.p7s` attached (`-nodetach`) | document.txt.p7s: detached (no content inside) |
| `.p7s` without `-binary` | document.txt.p7s: openssl cms -verify -cades accepts it with its file |
| `.p7m` without `-binary` | document.txt.p7m: the content is document.txt, unchanged |
| `.p7s` digest SHA-512 | document.txt.p7s: digest SHA-256 only |
| `.p7m` signed by the EC signer | document.txt.p7m: signed by signer-rsa |
| cosigned by one signer only | identities: certificates read (at least 9) |
| content with CRLF line ends | document.txt: LF line ends, no CR |
| `document.txt` names a real-looking person and company | document.txt: exactly its pinned text |
| the EC signer gets an RSA key | signer-ec has an EC P-256 key |
| the CA key RSA 3072 | CA, signer-rsa and TSA: RSA 2048 |
| the CA valid one day more or less | ca valid for 10958 days |
| the leaves valid one day more or less | signer-rsa valid for 7305 days |
| the leaves outlive the CA | signer-rsa ends no later than the CA |
| the CA with `CA:FALSE` | signer-rsa is issued by the test CA |
| the CA key usage without CRL Sign | CA: key usage critical, Certificate Sign, CRL Sign |
| the CA without subject key identifier (`subjectKeyIdentifier = none`) | CA: subject key identifier |
| the EC signer without basic constraints | signer-ec: basic constraints critical, CA:FALSE |
| a signer key usage with digitalSignature too, or not critical | signer-rsa: key usage critical, Non Repudiation only |
| the TSA key usage not critical | tsa: key usage critical, Digital Signature only |
| the TSA without authority key identifier (`authorityKeyIdentifier = none`) | tsa: authority key identifier of the CA |
| the TSA without extended key usage, or not critical | `openssl ts -reply` refuses it: every run fails |
| a signer name without Test, or an extra name attribute | identities: names synthetic |
| the second signer renamed, or the CA renamed | signer-ec (ca): subject and issuer exactly as pinned |
| a CRL distribution point with a real-looking host | signer-rsa: extensions exactly as pinned |
| an e-mail address outside `example.com` | identities: e-mail addresses at example.com, one per signer |
| no subjectAltName in a signer | signer-rsa (signer-ec): e-mail address ...test@example.com |
| a valid-looking codice fiscale | check-public.sh passes (9 files staged) |
| the token without the TSA name | document.txt.p7m.tst: names the test TSA |
| the token imprint SHA-512 | document.txt.p7m.tst: imprint SHA-256 |
| the token signed with SHA-512 | document.txt.p7m.tst: digest SHA-256 only |
| the token without the TSA certificate | identities: certificates read (at least 9) |
| the token of the content, not of the signed file | document.txt.p7m.tst: openssl ts -verify accepts it |
| the token with ESS signing certificate v1 (`ess_cert_id_alg = sha1`) | document.txt.p7m.tst: ESS signing certificate v2 |
| the token policy outside the example arc | document.txt.p7m.tst: policy 2.999.1 (example arc) |

## Which breakages of the committed fixtures did the tests notice?

The suite also checks the files in `tests/fixtures/`. Each breakage below changed the copy's
`tests/fixtures/`; the keys and the second run were made for the breakage only.

| Breakage on a copy | Check that failed |
|---|---|
| a file missing, an extra file, a hidden file, or no `README.md` | committed: the nine files, and README.md |
| `README.md` does not name `tsa.cer` | committed: README.md names each file |
| a DER key appended to `README.md` | committed: README.md is text only |
| a DER key (PKCS#8, RSA, EC), an encrypted PKCS#8 key or a PKCS#12 file over a certificate | committed: no private key, no PEM (10 files read) |
| a PEM key appended to `README.md`, or a DER key appended to `document.txt.p7s` | committed: no private key, no PEM (10 files read) |
| the text form of an EC key appended to `README.md` (`openssl pkey -text -noout`) | committed: no private key, no PEM (10 files read) |
| a byte appended to `signer-rsa.cer` | committed: signer-rsa.cer is one DER object, nothing after it |
| `document.txt` changed | committed: document.txt is the text the script signs |
| `ca.cer` or `signer-ec.cer` of another run | committed: signers and TSA issued by the committed CA |
| `signer-ec.cer` copied over `signer-rsa.cer` | committed: signer-rsa.cer has the shape of the one made |
| the nine files of a run with `-days 10957` (CA) and `-days 7304` (leaves) | committed: ca.cer valid for 10958 days, and the same for each leaf with 7305 |
| `document.txt.p7m` or `cosigned.txt.p7m` of another run | committed: ... verified, with document.txt inside |
| `cosigned.txt.p7m` copied over `document.txt.p7m` | committed: document.txt.p7m signed by signer-rsa |
| `document.txt.p7s` of another run | committed: document.txt.p7s verified with document.txt |
| `document.txt.p7m` copied over `document.txt.p7s` | committed: document.txt.p7s detached |
| the token of another run | committed: the token stamps document.txt.p7m, verified |
| the nine files of a run that adds a certificate with a fake subject (`-certfile`) to `document.txt.p7s` and `cosigned.txt.p7m` | committed: document.txt.p7s holds only the certificates of its signers, and the same for cosigned.txt.p7m |
| an unsigned attribute (OID 2.999.7) holding a made-up person and company appended to each SignerInfo of `document.txt.p7s`, `cosigned.txt.p7m` and the token, which still verify | committed: document.txt.p7s has the ASN.1 skeleton of the one made, and the same for the other two |
| the same attribute holding a throw-away EC private key in DER, in `document.txt.p7s` | committed: document.txt.p7s has the ASN.1 skeleton of the one made |
| the nine files of a run that puts a throw-away Ed25519 private key in DER (48 bytes) into the subject key identifier of `signer-ec.cer` | committed: signer-ec.cer has the value sizes of the one made, within 8 bytes |
| `skeleton` without the depth, without prim or cons, without one tag for both times, or keeping `[HEX DUMP]`; `same_skeleton` always true, or true for a file that is not DER | the skeleton check of the small DER files for that rule |
| `near_sizes` with a margin of 3 bytes (round 4), of 9 bytes, or of 2 bytes, without the count of values, or true for a file that is not DER | the value-size check of the small DER files for that rule; with 2 bytes, "value sizes: 3 bytes fewer pass, as a 69-byte ECDSA signature against a 72-byte one" |
| `key_in` without the PEM marker, without `pkey`, without the INTEGER at the top, without the encryption names, or always true | key_in: marker.txt is key; key_in names what it found; key_in: p12.der is key; key_in: enc.der is key; key_in: cert.der is none |
| `der_whole` reads the header length only | der_whole: pkcs8.der is yes (and each committed DER file) |
| `make-fixtures.sh` leaves its stage folder in OUT after a run | exactly the nine files |

## Which breakages of the test suite itself did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| a stop before the end does not fail, no exit trap, `reached_end=yes` set early, or the trap does not remove its folder | exit trap: 16 cases, a stop before the end fails |
| the `GIT_*` unset line removed, in each of the four suites | isolation: test-...sh unsets GIT_* before its first git command |
| `ignored()` always false | signal guard: a signal ignored at the start fails its check and says so |
| the root skip always taken | root skip: as another user, the two checks of an OUT it cannot read run |

## Which breakages of the hook, the helper and CI did the tests notice?

| Breakage on a copy | Check that failed |
|---|---|
| pre-commit does not run the fixture tests | pre-commit: all script tests run when scripts change |
| pre-commit runs them for every commit | pre-commit: no fixture tests for other changes |
| pre-commit runs them only for `scripts/`, not `.githooks/` | pre-commit: fixture tests run when hooks change |
| pre-commit does not run them when `tests/fixtures/` changes | pre-commit: fixture tests run when tests/fixtures changes |
| pre-commit runs the script tests too when only `tests/fixtures/` changes | pre-commit: no script tests when only tests/fixtures changes |
| the condition of the fixture tests widened from `tests/fixtures` to `tests` | pre-commit: no fixture tests for other changes |
| pre-commit ignores a failing run, or skips it without OpenSSL 3.2 | pre-commit: fixture tests without OpenSSL 3.2 refused |
| pre-commit hides their message | pre-commit: without OpenSSL 3.2 the message names it |
| pre-commit skips them when `command -v openssl` fails | pre-commit without openssl in PATH: refused |
| pre-commit adds no Homebrew folder without brew, adds it after the script tests, or adds only one of the two | pre-commit without brew in PATH: the fixture tests see /opt/homebrew/bin (or /usr/local/bin) |
| `nobrew_path` keeps brew entries, Homebrew folders or empty entries | PATH without brew: the other entries stay, in order |
| the skip of a PATH without openssl notes outside Windows, or fails on Windows | skip of a PATH without openssl, outside Windows: one failure (on Windows: a note) |
| the hook starts the suite with `sh` directly, not through the helper | pre-commit through git commit: the fixture tests start with PIPE at its default action |
| `run-fixture-tests.sh`: the PIPE reset removed, or applied to HUP | run-fixture-tests.sh: started with PIPE ignored, the tests start with PIPE at its default action |
| `run-fixture-tests.sh`: the check for a perl that runs removed | run-fixture-tests.sh: without a perl that runs, exit 2 and the message names perl |
| `run-fixture-tests.sh`: the old message, or its second sentence removed | run-fixture-tests.sh: a perl that does not start: the message says so |
| `ci.yml`: the step starts the suite directly | ci.yml: the fixture generator step runs scripts/run-fixture-tests.sh |
| `ci.yml`: the step condition `runner.os != 'Linux'`, or no condition | ci.yml: the fixture generator step runs on every system but Windows |
| pre-commit lists a rename under its new name only, for the script tests | pre-commit: script tests run for a rename out of scripts |
| pre-commit lists a rename under its new name only, for the fixture tests | pre-commit: fixture tests run for a rename out of tests/fixtures |
| pre-commit does not check `tests/fixtures/` for changes not staged | pre-commit: tests/fixtures/ with a change not staged refused |
| pre-commit does not check `tests/fixtures/` for untracked files | pre-commit: tests/fixtures/ with an untracked file refused |
| pre-commit prints the refusal but does not stop the commit | pre-commit: tests/fixtures/ with a change not staged refused |
| pre-commit checks the whole tree for changes not staged, not only `tests/fixtures/` | pre-commit: a change not staged outside tests/fixtures/ allowed |
| pre-commit lists untracked files without `--exclude-standard`, so files git ignores too | pre-commit: a file git ignores in tests/fixtures/ allowed |
| pre-commit lists untracked files in the whole tree, not only `tests/fixtures/` | pre-commit: an untracked file outside tests/fixtures/ allowed |
| pre-commit checks `tests/fixtures/` only for files changed in place (`--diff-filter=M`) | pre-commit: a staged file of tests/fixtures/ removed from the working tree refused; a file of tests/fixtures/ replaced by a symbolic link refused |
| pre-commit does not check `tests/fixtures/` for staged files removed from the working tree (`--diff-filter=d`) | pre-commit: a staged file of tests/fixtures/ removed from the working tree refused |
| pre-commit does not check `tests/fixtures/` for type changes (`--diff-filter=t`) | pre-commit: a file of tests/fixtures/ replaced by a symbolic link refused |
| pre-commit checks the index on every commit, before the condition of the fixture tests | pre-commit: a doc only, tests/fixtures/ not as in the index, allowed |
| the second line of the refusal removed | pre-commit: tests/fixtures/ not staged, the message says so (and the three other refusal cases) |
| the third line of the refusal removed | pre-commit: tests/fixtures/ not staged, the message says so (and the three other refusal cases) |

## Which breakages of the DER key rule in `check-public.sh` did the tests notice?

All 36 below. The rule reads the first 32 bytes of each file as hex. The tests stage the first
bytes of keys made by OpenSSL 3.5 under allowed names, some of them wrapped again with
indefinite (BER) lengths or lengths in 4 to 8 bytes, and the first bytes of files that must
pass. The first 26 breakages ran again together in the review of 2026-12-10, each on its own
copy; the next 8 on 2026-12-11, and the last 2 in the review of 2026-12-11.

| Breakage on a copy | Check that failed |
|---|---|
| no PKCS#8 form | DER, PKCS#8 RSA key |
| PKCS#8 version 0 only | DER, PKCS#8 v2 key, as .tst |
| no RSA (PKCS#1) form | DER, RSA key (PKCS#1), as .rs |
| RSA version 0 only | DER, RSA key, multi-prime |
| no EC (SEC 1) form | DER, EC key (SEC 1), as .md |
| no encrypted PKCS#8 | DER, encrypted PKCS#8 (PBES2) |
| no PKCS#12 PBE | DER, encrypted PKCS#8 (PKCS#12 PBE) |
| no PKCS#5 encryption | DER, encrypted PKCS#8 (PBES2), and (PBES1) |
| PKCS#5 narrowed to PBES2 | DER, encrypted PKCS#8 (PBES1) |
| PKCS#12 PBE narrowed to 3-key 3DES | DER, encrypted PKCS#8 (PKCS#12 PBE, 2-key 3DES) |
| no PKCS#12 form | DER, PKCS#12, password (and the seven other PKCS#12 checks) |
| PKCS#12 with the data content type only | DER, PKCS#12, signed data |
| no short length | DER, PKCS#8 RSA key (and 12 other checks) |
| no indefinite length (`80`) | DER, PKCS#8 EC key, indefinite length |
| no length in one, two, three or four bytes (`81` to `84`), one breakage each | a key with that length form, for example DER, PKCS#12, lengths in four bytes |
| short lengths only after the version of PKCS#8 | DER, PKCS#8 DSA key |
| short lengths only in the encrypted form | DER, encrypted PKCS#8, indefinite lengths |
| short lengths only after the version of PKCS#12 | DER, PKCS#12, password |
| the pattern not anchored at the start of the file | DER, CRL passes |
| od reads 22 bytes | DER, PKCS#12, lengths in three bytes |
| od reads 25 bytes | DER, PKCS#12, lengths in four bytes |
| the problem not reported | DER, PKCS#8 RSA key, and the message check |
| a failing `od` not stopped | an od that fails: exit 2, cannot check |
| no length in 5 bytes or more at the start | DER, PKCS#8 Ed25519 key, length in five bytes |
| no length in 5 bytes or more at the second length | DER, PKCS#8 key, inner length in five bytes |
| lengths in 5 bytes or more up to `8f` only | DER, length byte ff at the start |
| the second length checked after a version only | DER, encrypted PKCS#8, inner length in five bytes |
| SEC 1 narrowed to a 32-byte key (P-256 only) | DER, EC key (SEC 1), secp384r1 |
| the DER rule applied to texts too (messages, identities) | message that starts like a DER header passes |
| the DER rule not applied to file contents | DER, PKCS#8 RSA key (and every other DER check) |
| no PuTTY key marker | PuTTY key file, version 3 |
| the DER rule on staged files only, dropped from `--range` | range: DER key added then removed, and range: DER key in the tree of the tip |
| the DER rule dropped from the commits of a range, kept for the tree of the tip | range: DER key added then removed |

## Which breakages of the rule on the text form of a key did the tests notice?

All 21 below. `openssl pkey -text -noout` and `openssl rsa -text -noout` print a private key as
text: a first line that names the key, then each value under its name on a line of its own. The
rule in `check-public.sh` refuses that first line, or a line with only the name of a private
value. `key_in` in `scripts/test-make-fixtures.sh` finds the same form. The tests stage made-up
dumps with the line forms of OpenSSL 3.5, and the key grid prints real ones in a temporary
folder. They ran in the review of 2026-12-11, each on its own copy.

| Breakage on a copy | Check that failed |
|---|---|
| the text form left out of the `secret` pattern | OpenSSL text of an EC key (and the 11 other refusals of the text form) |
| the first line dropped | first line of the text form, then a public value |
| the first line only with a size in brackets | first line of the text form, with no size |
| the first line only with nothing after it | first line of the text form, then a public value |
| the first line matched by its name alone, whatever follows | text that names the private lines passes |
| the lines of private values dropped | EC text without its first line |
| `priv` dropped | EC text without its first line |
| `privateExponent` dropped | RSA text without its first line |
| `prime[12]` narrowed to `prime1` | RSA text, the second prime only |
| `private-key` dropped | DH text without its first line |
| `seed` dropped | ML-KEM text, the seed only |
| `dk` dropped | ML-KEM text, the private key only |
| no indentation allowed before the name | DH text without its first line |
| nothing allowed after the colon, so no CRLF | EC text saved with CRLF line ends |
| the start of the line not anchored | text that names the private lines passes |
| the end of the line not anchored | a name of a private value with its value on the line passes |
| a public key matched too (`P[a-z]+-Key`) | OpenSSL text of a public key passes |
| `key_in` without the text form | key_in: text-ec.txt is key |
| `key_in` with the first line only | key_in: text-no-first.txt is key |
| `key_in` with the lines of private values only | key_in: text-first.txt is key |
| `key_in` on any line that names `priv` | key_in: names.txt is none |

## Which breakages did no check notice, and why?

- Removing `subjectKeyIdentifier`, `authorityKeyIdentifier` or `ess_cert_id_alg` lines changes
  nothing: OpenSSL 3 adds the key identifiers and uses SHA-256 by default. The real breakages
  set them to `none` or `sha1`, and those were noticed (above).
- Adding VTALRM to the signals it traps changes no behaviour the tests forbid.
- The signal trap not ignoring the signals first opens a window that no test can time. Roadmap
  0.3 lists it as a known limit: a second signal can cut the cleanup short.
- In `check-public.sh`, the content type of PKCS#12 (`06092a864886f70d01070[12]`) replaced by
  any `06` changes nothing the tests see: it only refuses more files. Roadmap 0.3 lists it as a
  known limit, accepted by the owner on 2026-12-10.
- In `check-public.sh`, `der_huge` narrowed to `(8[5-9a-f]|ff)` (length bytes 90 to fe), or
  `(02010[013])?` narrowed to `(02010[03])?`, changes nothing the tests see: only keys made by
  hand, with such lengths, pass then. Roadmap 0.3 lists both as a known limit (owner's decision,
  2026-12-11).
- In `check-public.sh`, `od` without `-v` changes nothing the tests see, and shows no bug.
  Without `-v`, `od` prints `*` in place of a 16-byte line equal to the line before it. The rule
  reads only the first two lines (32 bytes), and those two lines of a key header are never equal.
  `-v` is kept so that the hex is always whole.
- A DER key placed after other bytes is not detected by `check-public.sh`, under any allowed
  path: it reads only the start of each file. Roadmap 0.3 lists this limit, accepted by the
  owner on 2026-12-10. In `tests/fixtures/` the fixture suite covers it: exactly the expected
  files, `README.md` text only, and each DER file one object with the ASN.1 skeleton and the
  value sizes (within 8 bytes) of the same file made by a fresh run (see "Which breakages of the
  committed fixtures did the tests notice?"). The suite reads the working tree, so the
  pre-commit hook refuses a commit when `tests/fixtures/` differs from the index (see "Which
  breakages of the hook, the helper and CI did the tests notice?").
- A private key re-encoded as text by a second tool was not tried as a breakage: an `openssl
  asn1parse` dump, a hex dump (`xxd`, `hexdump`, `od`), base64 of a DER key, a PEM body without
  its marker lines, or a JWK. Neither `check-public.sh` nor the fixture suite detects these
  forms in a text file. Roadmap 0.3 lists them as one general known limit, with no test
  (owner's decision, 2026-12-11: "General limit").
