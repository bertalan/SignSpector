# SignSpector: roadmap

## How does a step get done?

Each step is test-driven: red, green, refactor. A new `fable-reviewer` agent reviews the changes of
each commit before they are committed; the audit report is the one exception (`CLAUDE.md`). A step
is done when every item of its "Done when" list has its evidence. Its last changes must also be
APPROVED, and CI green on all four jobs on its last commit. Only then is its PR merged (owner's
decision, 2026-11-24). Before the merge, `sh scripts/merge-ready.sh <PR number>` must say ready.
Every step not yet done of a phase that has started has that list (`CLAUDE.md`). Each step writes
the tests of R34 for the commands and modules it introduces, as soon as they can be tested. R34 is
the only list of these tests; the review of each step checks the step against it (owner's decision,
2026-11-24). Mark the step done here (`[x]`) in the PR that completes it; the coherence audit checks
that the mark is true. Requirements (R…) are in `docs/design.md`.

## Why this order?

Two ideas set it:

1. Safety first. The parts that decide what gets written (names, collisions, confirmation) come
   before the parts that read envelopes. They are pure functions, easy to test exhaustively.
2. A thin end-to-end slice early. As soon as envelopes can be opened, the whole path works on
   simple files: count, confirm, plan, confirm, write, report, undo. This comes before the long
   verification work, so problems in the flow show up early.

## Phase 0: what must be in place before the code?

The repository, CI, the writing guide and the fixture generator. Then a list of the known gaps
in the script tests, and the changes to the way of working adopted on 2026-11-25.

- [x] 0.1 First commit and push to `main`, after a review of the file list. From then on: one
  branch and one draft PR per step, a coherence audit every 5 commits, merges by local
  fast-forward (`CLAUDE.md`).
- [x] 0.2 GitHub Actions CI (`.github/workflows/ci.yml`) on Windows, macOS and Linux, on the
  shipped targets (windows-gnu, linux-musl, macOS arm64 + x86_64 build). It runs fmt, clippy,
  nextest, doctests, the release build, cargo deny (also weekly) and the tests of the rule
  scripts on all three systems. It scans every new commit for the public repository
  (`check-public.sh --range`) and checks the audit cadence on the PR head. Branch protection on
  `main`: all jobs green, linear history, no force-push. CI is an alarm; the local hooks are the
  barrier.
- [x] 0.2.1 Confirmation rules simplified:
  - the number is typed only for files found in a folder (R28, R29);
  - `undo`, menus and `uninstall` ask yes/no;
  - from the context menu the same confirmations come in a native dialog;
  - from a script nothing that changes anything runs, except `check` in an ordinary run, which
    writes its report and the cache (R30);
  - `check` and `extract` take several folders (a row each, the total typed);
  - revocation without a query per signature (R49);
  - no `--yes` or `--expect`;
  - `scripts/cleanup.sh` removes its safe leftovers without asking.
- [x] 0.3 Fixture generator `scripts/make-fixtures.sh` (Homebrew `openssl@3`, OpenSSL 3.2 or later):
  test CA, signers, simple `.p7m`/`.p7s`, a test TSA and its RFC 3161 tokens (`openssl ts`).
  Synthetic identities only: `Mario Rossi Test` and `Maria Rossi Test`. Private keys are never
  committed. The script makes them in a private temporary folder and removes them at exit; they are
  never kept, not even in `target/`. Its output is committed in `tests/fixtures/`: the signed text
  and eight DER files, no key. Its tests run in the pre-commit hook when `scripts/`, `.githooks/`
  or `tests/fixtures/` change (owner's decision for `tests/fixtures/`, 2026-12-08), and in the
  macOS and Linux jobs of CI. They also check the committed fixtures: the files, no key, and that
  they still verify. Without OpenSSL 3.2 the hook refuses the commit and says what is missing
  (owner's decision, 2026-12-07). The script and its tests find `openssl@3`
  through `brew`. A hook started without `brew` in PATH, as from a GUI git client, an editor or an
  agent, first adds `/opt/homebrew/bin` and `/usr/local/bin` to PATH. git runs its hooks, and GitHub
  Actions its steps, with PIPE ignored. So the hook and CI start the tests through
  `scripts/run-fixture-tests.sh`, which sets PIPE back to its default action with `perl`; without a
  `perl` that runs, it stops with exit 2 and names it. The `.tsd` fixture is made by Rust test
  helpers, as `docs/design.md` says, not by this script (owner's decision, 2026-11-28). Roadmap
  0.4 records the owner's other decisions on this step, with their dates.
  - Known limits:
    - the Windows job does not run the tests. Their checks of folder and key file modes
      (`drwx------`, `-rw-------`) assume POSIX modes, which NTFS does not have; nobody ran them on
      Windows. The pre-commit hook still runs them on Windows when `scripts/`, `.githooks/` or
      `tests/fixtures/` change, so a commit of those files from Windows is likely to be refused;
    - Ctrl-C reaches the whole process group, `mktemp` too. It can stop `mktemp` after `mktemp` made
      its folder but before it printed the name. That empty folder then stays, in `TMPDIR` or in
      OUT;
    - the script traps HUP, INT, QUIT, ABRT, ALRM, PIPE, TERM, USR1 and USR2. KILL cannot be
      trapped. After one, the keys stay in `TMPDIR`. A KILL while the files go into OUT also leaves
      there the stage folder (`.make-fixtures.XXXXXX`) and the files already linked;
    - STOP cannot be trapped either, but it only pauses the run;
    - fault, resource and profiling signals (such as SEGV, XCPU and PROF) are not trapped: no one
      sends them to stop a run;
    - a second signal before the first command of `finish` can cut the cleanup short; no test can
      time that;
    - another program can make a missing folder for OUT between the script's check for it and its
      `mkdir`. That folder then counts as made by the script: after a failure it is removed, if
      empty;
    - the run counts as made only when `done=yes` is set. A signal between that and the first
      command of `finish` still gives exit 2, but the nine files stay. No test covers that window;
    - the suite chooses its own OpenSSL as the script does, and no test checks that choice. A wrong
      choice makes the suite stop with exit 2; it never makes it pass;
    - the suite fails when it starts with a signal ignored that the script traps: from a background
      job (`&`), or from a harness that ignores INT or QUIT. The hook then refuses the commit, and
      the failures say "cannot test". git ignores PIPE in its hooks, and GitHub Actions in its
      steps: `scripts/run-fixture-tests.sh` sets PIPE back to its default action before it starts
      the suite, so only the other signals count here;
    - the refusal of a newline reads OUT as given: with a relative OUT, a newline at the end of
      the current folder's name is not refused. The run works, and after a failure the folders it
      made are still removed;
    - an OUT that holds only files whose names are newlines counts as empty. The nine files are
      added beside them, and nothing is replaced;
    - the `|| exit 1` after each `made:` line has no test. Only a print that fails before a later
      one works would show it, and no test can make that;
    - the drop of the slashes at the end of OUT is tested with one slash only. A script that
      dropped only one would print `//` in the `made:` lines of an OUT given with two; nothing else
      changes, and no test shows it;
    - an `openssl` found through a relative entry of PATH is looked up again after the script
      enters its private folder. Another `openssl` may then run, without the version check; the
      run fails or uses it. Give `OPENSSL` as a path to avoid it;
    - on Windows only, the 3 hook checks of a PATH without `openssl` are skipped with a note. They
      need symbolic links, and Git for Windows copies files instead. The macOS and Linux jobs run
      them, and there a skip counts as a failure. The owner confirmed this limit on 2026-12-09;
    - `check-public.sh` finds a private key in DER form only at the start of a file. A key placed
      after other bytes passes, under any allowed path: the allowlist checks names, not content.
      A search of the whole file would refuse v2 CRLs, which hold the same bytes after their start.
      In `tests/fixtures/` the fixture suite covers the gap, and the hook runs it on every change
      there. The suite reads the working tree, so the hook refuses a commit when that folder has
      changes not staged or untracked files: the suite then checks what is committed. It checks
      that the folder holds exactly the expected files and that `README.md` is text only. Each DER
      file must be one object, with the ASN.1 skeleton of the same file made by a fresh run (depth
      and tag of each object), and the sizes of its values within 8 bytes. The margin covers the
      ECDSA signatures, which change size between runs; the smallest private key in DER that
      OpenSSL reads is 30 bytes. So an extra object anywhere, such as an unsigned attribute
      holding a name or a key, or a value grown to hold a key, fails. The owner accepted this
      limit on 2026-12-10, as an exception to the hybrid rule (roadmap 0.4);
    - in `check-public.sh`, no test notices the content type of PKCS#12
      (`06092a864886f70d01070[12]`) replaced by any `06`. That change only refuses more files.
      The owner accepted this limit on 2026-12-10 (roadmap 0.4);
    - `check-public.sh` does not detect a private key in a binary form that is not DER, such as
      PVK or MSBLOB (Microsoft formats), which `openssl rsa -outform PVK` or `-outform MSBLOB`
      writes. In `tests/fixtures/` the fixture suite refuses any file beyond the nine; under the
      other allowed paths such a key needs a text name chosen on purpose (owner's decision,
      2026-12-11: "Known limit", translated, roadmap 0.4);
    - `check-public.sh` refuses a file of explicit EC parameters, with no key (`openssl ecparam
      -name prime256v1 -param_enc explicit -outform DER`, which starts `3081f7020101302c`): it
      starts as PKCS#8 version 1 does. A false refusal, in the safe direction (owner's decision,
      2026-12-10: "Yes, drop 'rare'", translated);
    - a key header made by hand with lengths that are not minimal inside it passes
      `check-public.sh`, for PKCS#8 and SEC 1: the version as `02 81 01 00`, or the length of the
      algorithm OID. No test notices `der_huge` narrowed to `(8[5-9a-f]|ff)` (bytes 90 to fe), or
      `(02010[013])?` narrowed to `(02010[03])?`. Only forms made by hand pass then (owner's
      decision, 2026-12-11: "Fix these, then limit", translated);
    - a private key re-encoded as text by a second tool is not detected in any text file, by
      `check-public.sh` or by the fixture suite (`key_in`, README text only): an `openssl
      asn1parse` dump of a key, a hex dump (`xxd`, `hexdump`, `od`), base64 of a DER key, a PEM
      body without its marker lines (also pasted into `tests/fixtures/README.md`), or a JWK.
      Other re-encodings found later are this limit too, with no new round (owner's decision,
      2026-12-11: "General limit", translated, roadmap 0.4);
    - the committed fixtures were made with OpenSSL 3.5.9, and the skeleton comparison was
      checked with 3.5.9 and 3.5.5 only. Another OpenSSL 3.2 or later that writes another
      skeleton makes the hook and CI refuse the fixtures: a failure in the safe direction, fixed
      by making the fixtures again (owner's decision, 2026-12-10: "Yes, drop 'rare'",
      translated);
    - in `scripts/test-make-fixtures.sh`, `same_skeleton` and `near_sizes` compare only the
      tags and the sizes of the values. A value replaced by other bytes of the same size, such
      as text in a 20-byte key identifier or other TSTInfo fields, passes when the set is
      re-signed on purpose with keys made by hand (owner's decision, 2026-12-11: "Fix these,
      then limit", translated);
    - a file of `tests/fixtures/` marked on purpose with `git update-index --assume-unchanged`
      or `--skip-worktree` hides its changes from `git diff --quiet -- tests/fixtures`. The
      pre-commit hook then lets the fixture tests read the file in the working tree while the
      commit takes the staged one (owner's decision, 2026-12-11: "Fix these, then limit",
      translated);
    - from 2026-12-11, a form that no tool produces, and that someone must build on purpose to
      get past a check, is a known limit: it is listed here, with no new review round. Real keys
      and real data made by ordinary tools stay strict (owner's decision, 2026-12-11, roadmap
      0.4).
  - Done when:
    - the script makes a test CA, signers, a `.p7m`, and a `.p7s` beside the file it signs;
    - it makes a test TSA and a time-stamp token for a signed file;
    - its tests were written first;
    - `openssl cms -verify` accepts each `.p7m` and `.p7s` it makes, the `.p7s` with its file;
    - `openssl ts -verify` accepts each token it makes;
    - every identity it writes is synthetic: `Mario Rossi Test`, `Maria Rossi Test`,
      `example.com`, invalid codici fiscali;
    - the nine files it makes are committed in `tests/fixtures/`, with no key;
    - no private key is in the tree, and `check-public.sh` passes;
    - `check-public.sh` detects a private key in DER form too, with a test (owner's decision,
      2026-12-08);
    - the pre-commit hook runs the generator tests when `tests/fixtures/` changes, with a test
      (owner's decision, 2026-12-08);
    - "Which test data do we use?" in `docs/design.md` lists not-yet-valid certificates (owner's
      decision, 2026-12-08);
    - each of its rules was broken on a copy, and a test failed. The summary file
      `docs/fixtures-breakages.md`, committed with no local path, is the evidence (owner's
      decision, 2026-12-08).
- [x] 0.4 Writing guide (`docs/writing.md`). Texts answer the reader's questions, with the
  answer first and short sentences. Code and commands stay verbatim. Texts use no machine-made
  patterns (after Wikipedia's "Signs of AI writing"). Rewrite README, design, roadmap,
  `CLAUDE.md` and the agent prompts with it. Also in this step:
  - a comment in `rust-toolchain.toml`: targets and R25, how to update the pinned version;
  - a "Rust" section in the session report (`scripts/audit-status.sh`) that names a newer stable
    Rust when one exists;
  - owner's decisions on requirements, recorded in `docs/design.md`. Those without a date were
    taken in the reviews of this step, on 2026-11-23. Later ones carry their date:
    - what `check` writes (R16);
    - risky runs counted on files of any kind (R28);
    - reports never replaced, and the second report (R16, R20, R31, R33);
    - `--plan` writes and downloads nothing (R19);
    - at the terminal, any answer other than the right number never confirms (R30);
    - the cache (R47);
    - no saved preference (R27);
    - `--no-report` (R14, R16);
    - foreign menu items (R41);
    - R34 also tests each kind of sensitive folder selected directly (R28), decided on
      2026-11-24;
    - signatures inside a signed PDF are found and reported as not verified (R50), decided on
      2026-11-25. Their verification was decided on 2026-11-25 too, and its version, `2.0.0`,
      on 2026-11-26. Also on 2026-11-26 the owner decided which ones `2.0.0` verifies: the
      sub-filters `ETSI.CAdES.detached`, `adbe.pkcs7.detached` and `adbe.pkcs7.sha1`;
    - other signed formats and cases are evaluated for version `2.0.0`, decided on 2026-11-25
      and 2026-11-26. Signed PDF files on their own joined the list on 2026-11-26. The same day
      `adbe.pkcs7.detached` and `adbe.pkcs7.sha1` left it; only `adbe.x509.rsa_sha1` stays. The
      list is in `docs/design.md`, "What do we evaluate for version 2?";
    - the rules of portable names (R32), decided on 2026-12-02. A leading `-` or `.` gets a `_`
      before it, and so does a reserved Windows name. A name that is only an extension keeps it:
      `.pdf` gives `_.pdf`. An extension is kept whole only up to 32 bytes after its dot. A name
      left empty becomes `document`. Each forbidden character becomes `_`, and invalid UTF-8 gives
      one `_` for each invalid part. `CON .pdf`, `CONIN$` and `CONOUT$` are reserved too. The
      `(n)` of R17 goes before the extension: `_.pdf` gives `_ (1).pdf`.
    - the fixture generator of step 0.3, decided on 2026-12-07. The answers are translated from
      Italian. Where do the fixtures live? "Committed in tests/fixtures/": the nine files it makes,
      never a key. Where do its tests run? "Only the macOS job + pre-commit on the Mac". The
      question said that `ubuntu-latest` had OpenSSL 3.0; it has 3.5. Asked again the same day:
      "macOS and Linux". The floor stays OpenSSL 3.2. The token file: "`.tst`, token only". Does the
      pre-commit hook run the tests? "Yes, when scripts/ changes", under the same condition as the
      other script tests. Algorithms: "RSA 2048, P-256, SHA-256". Validity: "CA 30 years, leaves
      20". The second fake name, `Maria Rossi Test`, is accepted. Are the keys kept? "No, removed at
      exit". The owner also confirmed that without OpenSSL 3.2 the pre-commit hook refuses the
      commit and says what is missing. Is the CI change committed and pushed alone first, so that
      its run shows the red? "Yes, two commits and two pushes". `docs/design.md` listed ECDSA among
      what the Rust test helpers make, but the script makes the ECDSA P-256 signatures. The owner
      chose "Align the doc to the code": "Which test data do we use?" in `docs/design.md` now says
      that the script makes them, and the Rust test helpers no longer list ECDSA.
    - review findings on step 0.3, decided on 2026-12-08. The owner chose the "Hybrid rule":
      "Bugs and missing tests that touch private keys, personal data, files written outside OUT,
      or the hooks are always fixed and tested. Rare edge cases of the developer script with none
      of those risks are listed as known limits in roadmap 0.3, with no test." On 2026-12-09 the
      owner decided that the rule goes into `CLAUDE.md` and into the reviewer prompt. The same
      day the owner set its scope, translated from Italian: "All the development scripts", in
      every step. A known limit goes into the roadmap step that finds it;
    - the fixtures commit of step 0.3, decided on 2026-12-08. `check-public.sh` detects DER
      private keys too. The pre-commit hook runs the generator tests when `tests/fixtures/`
      changes. Not-yet-valid certificates go into "Which test data do we use?" in
      `docs/design.md`. The evidence of the breakages on copies is kept as a summary file. All
      four come in the fixtures commit;
    - closed standard output and standard error, decided on 2026-12-09. `scripts/make-fixtures.sh`
      still refuses them, though audit 0016 (F1) found that the refusal did not fix the red Linux
      job. With standard output closed, `openssl` could open a private key file on descriptor 1,
      and text meant for the screen would go into it;
    - the 3 hook checks of a PATH without `openssl`, decided on 2026-12-09. Translated from
      Italian: "Known limit, Windows only". They are skipped on Windows only, as a known limit
      in 0.3. Outside Windows a skip makes the suite fail;
    - moved points, decided on 2026-12-09. Points moved after the third minor round may pass over
      an unplanned fix commit of the same PR. They then go to the next planned commit (audit
      0016, F3);
    - where the answers on portable names (R32, R34), given on 2026-12-07, are committed,
      decided on 2026-12-09: separately in PR #6, after the fixtures commit. That commit also
      updates "Before 1.1" in `docs/design.md`, and step 1.1, which says it waits for the owner;
    - a DER private key that does not start its file, decided on 2026-12-10. Translated from
      Italian: "Known limit, covered by the fixtures". `check-public.sh` keeps reading only the
      start of each file: a search of the whole file would refuse v2 CRLs. In `tests/fixtures/`
      the fixture suite covers the gap: each DER file must have the ASN.1 skeleton and the value
      sizes of a fresh run, and the hook runs the suite with that folder as in the index. Roadmap
      0.3 lists the limit. The hybrid rule always tests private keys: this limit is an exception
      to it, decided by the owner;
    - a missing test of `check-public.sh`, decided on 2026-12-10. Translated from Italian: "Yes,
      drop 'rare'". No test notices the PKCS#12 content type replaced by any `06`, a change that
      only refuses more files. Roadmap 0.3 lists it as a known limit, with no test;
    - forms built by hand, decided on 2026-12-11. Translated from Italian: "Fix these, then
      limit". The findings of round 5 of the review of the fixtures commit are fixed. From round
      6 on, a form that no tool produces, and that someone must build on purpose to get past a
      check, becomes a known limit in roadmap 0.3, with no new round. Real keys and real data
      made by ordinary tools stay strict;
    - private keys in PVK or MSBLOB form, decided on 2026-12-11. Translated from Italian: "Known
      limit". `check-public.sh` does not detect these Microsoft binary forms, though `openssl rsa`
      writes them with ordinary options. In `tests/fixtures/` the fixture suite refuses any file
      beyond the nine; elsewhere such a key needs a text name chosen on purpose. Roadmap 0.3
      lists the limit, with no test;
    - private keys re-encoded as text by a second tool, decided on 2026-12-11. Translated from
      Italian: "General limit". An `openssl asn1parse` dump of a key, a hex dump such as `xxd`,
      `hexdump` or `od`, base64 of a DER key, a PEM body without its marker lines, or a JWK is
      not detected in any text file, by `check-public.sh` or by the fixture suite. Roadmap 0.3
      lists one general limit, with no test. Findings of other re-encodings are classified as
      this limit, with no new round. The hybrid rule always tests private keys: this limit is
      an exception to it, decided by the owner.

  The questions these decisions opened are in "What is still open?" in `docs/design.md`. Each
  names the roadmap step that needs the answer: 1.1, 1.2, 1.4, 1.5, 1.6, 1.7, 2.4, 3.1, 3.2,
  3.5, 3.6, 3.7, 3.9, 4.2, 4.4, 5.1, 5.2, 5.3, 7.1.
- [x] 0.5 Remaining gaps in the rule-script tests. The reviews of PR #1, PR #2 and PR #3 found
  them. This step closed the ones below that are not listed as known limits. The owner marked
  the step done with these limits listed (2026-11-25). Each known limit needs a test before the
  code it names changes, except in the "Rust" section (below).
  - Closed in this step, test first:
    - `check-public.sh`: a failing `git show`, `ls-tree`, `diff-tree`, `cat-file`, `log`,
      `rev-list` or `diff` stops the check with exit 2. Two of them passed in silence before:
      `rev-list --parents` on a merge commit and `cat-file -t` on a tag. Nested annotated tags
      are scanned to the innermost one;
    - hooks: a check that finds a problem, is missing or cannot run makes every hook refuse;
    - `cleanup.sh`: the "still merged into main" check just before deletion, a branch created
      at `main` (audit 0003, F6), a detached HEAD at an unmerged commit, checked skip counts;
    - `audit-status.sh`, what counts as red: everything that is not green, and only the latest
      attempt of each check (owner's decisions, 2026-11-24 and 2026-11-25). NEUTRAL and SKIPPED
      are green, as in GitHub's branch protection: the report flags what would block a merge;
    - `audit-status.sh`, other tests: uncommitted changes, stashes and the unpushed and
      not-pulled counts now have tests. A test that checks a line is absent now fails when its
      section prints nothing, except in the "Rust" section (below);
    - `audit-status.sh`, failures said: a failing `gh` call prints "not read" for open pull
      requests, their checks, the CI runs and the interaction limit. `core.hooksPath` may be the
      absolute path of this repository's `.githooks`, in POSIX or drive-letter form.
  - Known limits of `check-public.sh`: the list is in the header of the script, "Known limits"
    (for example names of people, phone numbers and IPs are not detected).
  - Known limits of `cleanup.sh`:
    - on Windows 5 checks are skipped: names with `\` cannot exist there, and a read-only folder
      does not stop `rm`. Those rules are tested on macOS and Linux only;
    - on Windows the double-quote check runs but does not exercise git's quoting;
    - the GitHub section duplicates `audit-status.sh`;
    - "never asks" is checked on the script's text (a word list) and with input on a pipe, never
      at a real terminal;
    - nothing checks that every `off_windows` block ends with `end_off_windows`;
    - a commit that only a detached HEAD holds is not mentioned in any report. Nothing removes
      it.
  - Known limits of `audit-status.sh`:
    - the `jq` projection inside the `gh` call is not tested: the stub returns its output;
    - `gh` gives no event for a check. Two runs of the same workflow and job on one head count
      as one check. Example: a green manual `workflow_dispatch` run hides a failed
      `pull_request` run;
    - start times are compared as strings, which holds for GitHub's whole-second times;
    - a check name with a backslash is printed with the backslash doubled (`@tsv` escapes it);
    - `gh pr list` reads at most 30 open pull requests, its default;
    - the exit status of the `awk` that selects the red checks is not checked;
    - "Rust" section: the owner decided (2026-11-23) that a breakage of this section that shows
      no bug is listed here, not tested. These are listed:
      - `rustup check` has no time limit. It runs only in report mode, after the hook gates;
      - its negative tests pass on a section that prints nothing;
      - three rules are correct today, but breaking them on a copy leaves all tests green
        (review of 40e2d4c):
        - unescaping the first dot of the x.y.z check (`1x100.0` would then pass);
        - accepting only a single digit for the major and patch numbers (`10.0.0` would then
          be "not x.y.z");
        - letting the captured rustup version start with a dot.
  - Known limits of the hooks:
    - the first push to a new remote scans the whole history and stops on the accepted exception
      `cd3620d` (`CLAUDE.md`). Encode the exception if a second remote is ever added;
    - `core.commentChar` other than `#`: `git commit -v` is refused (fails closed).

- [x] 0.6 Way of working: the four changes the owner adopted on 2026-11-25, after one point
  closed first.
  - Closed first, test first: the marker search of `audit-status.sh` says when `find` or `grep`
    fails, never "none". Markers found before the failure are still listed. The report names a
    root that is a symbolic link on a line of its own and does not follow it. Printing "none"
    when `find` or `grep` fails had been a known limit of 0.5. The review of the commit that
    closes audit 0011 added it there, after the owner marked that step done. Two limits remain:
    - when `find` or `grep` fails, the report does not say which file or folder could not be
      read;
    - a symbolic link inside a searched root is not followed, and the report skips it without a
      line.

    One limit of its tests: on Windows, 8 checks of the marker search may be skipped. That happens
    when Git Bash's `ln -s` makes a copy instead of a link. They are the test of links into the
    corpus (2 checks) and the six linked-root tests (6 checks). Those rules are then tested on macOS
    and Linux only. `test-scripts.sh` counts the skipped checks and prints the number, as
    `test-cleanup.sh` does. Each block states its number of checks once. A block that runs a
    different number fails the run, and so does any skip outside Windows (owner's decision,
    2026-11-27, audit 0012, F1). Self-tests run on every system. A self-test of `skip` checks that
    it adds the checks of its block. Self-tests of `block_end` check that it fails a block that runs
    more or fewer checks than it states. `test-cleanup.sh` has the same self-tests, for `skip`,
    `off_windows` and `end_off_windows`. Until the commit that closes audit 0014, F1, removing the
    count check left every run green. That commit also makes `test-cleanup.sh` count the blocks left
    open, as `test-scripts.sh` does. `blocks_closed` then fails the run if a block is left open. The
    end-of-run checks have tests of their own: `summary_guards` in `test-scripts.sh`, and
    `skips_allowed` and `blocks_closed` in `test-cleanup.sh`. They run on every system, over a grid
    of counts, and of `OS` values where the check reads `OS`. Each grid checks against an
    expectation written another way. Each grid counts its cases, so a loop that runs none fails. A
    named test checks the counts in the FAIL messages. Each script also reads itself, to check that
    its summary runs them and that its last line gives the exit status. Before df73163, removing any
    of the three checks that existed then left every run green on macOS and Linux. Known limit: the
    checks that read a script look at single lines. They read the lines just before the summary
    line, and the last line of the file. What runs before them is not noticed: for example a
    function defined again, a condition put before the call, or the counters reset to zero. A run
    that stops before its end fails. On macOS, `sh` is bash 3.2. It ends a script with exit status 0
    when `set -u` stops it inside `$(( ))`. So the exit trap of each script test, `on_exit`, turns a
    stop before the line `reached_end=yes` into exit 2. `test-scripts.sh` runs the trap of each
    suite in a small script, and checks that each suite has that one trap. A run cannot check its
    own trap, so `test-cleanup.sh` checks the trap of `test-scripts.sh` too. The self-tests print
    what they check as their last command, so a subshell that stops early is never read as a pass.
    The trap also removes the temporary folder, which those small scripts check. Known limit: these
    checks read exact lines. Another spelling of `reached_end=yes`, or a trap set after another
    command on one line, is not noticed.
  - "Done when" for every step not yet done of a phase that has started: a list of checks that
    prove the step is done. The PR description maps each item to its evidence: a test, a commit
    or a file. The reviewer and the auditor check that list. Steps 0.3, 0.6 and 1.1 to 1.7 get
    theirs in this step. Each later phase gets its lists in the first PR that starts it (owner's
    decision, 2026-11-27). The first commit of that PR gives them, before any code (owner's
    decision, 2026-11-30).
  - `scripts/merge-ready.sh`, test first. It waits until the four CI jobs are green on the
    exact head of the PR, and stops if the head moves. It also checks that the last verdict
    comment is APPROVED and quotes the tree of that head. The merge goes ahead only after it.
    Known limits:
    - the tests' `gh` stand-in returns the output of the `--jq` projections, not GitHub's JSON.
      So the projections are not tested. They pick the last verdict, and the name, result and
      start time of each check. A wrong projection shows only on a real pull request;
    - the author of the verdict comment is not checked. Only collaborators may comment while
      the interaction limit lasts (`CLAUDE.md`);
    - checks are told apart by name only. A run started by hand on the same head
      (`workflow_dispatch`) replaces the pull request run of the job with the same name. A
      finished attempt with no start time counts as the oldest. So it is ignored when a timed
      attempt of the same name exists, even when it is red;
    - the local branch is not compared with the head of the pull request. A local branch that
      differs from it, ahead or behind, is not noticed. When it is ahead, the protection of
      `main` refuses the push;
    - an audit report has no verdict of its own. It is never pushed alone (`CLAUDE.md`, step 5),
      so a head that is an audit report does not occur;
    - only the last verdict counts. A verdict of a commit not yet pushed makes an approved head
      "not ready" until that commit is pushed.
  - Model by risk. Sonnet writes routine code. Opus writes the code for cryptography and for
    R28–R34. The rule scripts and the hooks protect, so Opus writes them too (owner's decision,
    2026-11-27). `CLAUDE.md` says so. Reviews and audits stay on Fable. A PR holds about 400
    changed lines; a bigger step is split into slices, and the PR says what is left.
  - `docs/lessons.md`: lessons learnt on the way of working, each with its date, its source and
    what to do. Agents never watch CI themselves; only the main session does, so that GitHub's
    API limit is not used up. The first lessons come from audit 0011:
    - post each review verdict on the PR when its round ends, not together with the commit (F4);
    - give the owner's decisions in English in PR texts and comments (F5).
  - Two rules the owner added on 2026-11-26 (audit 0013), now in `CLAUDE.md`:
    - a session that must end commits only an APPROVED tree with no point that never moves;
      any other work stays uncommitted, with a state comment on the PR (F1);
    - owner's decisions on requirements taken while a step is open go into that step's branch
      (F3).
  - Two decisions of the owner on audit 0014, on 2026-12-01:
    - a round that is APPROVED but holds a point that never moves is not a minor round; it is
      treated as a CHANGES NEEDED round. `CLAUDE.md` says so (F3);
    - `scripts/cleanup.sh` also removes the `.DS_Store` files that git ignores, outside ignored
      and protected folders, also in untracked ones. A file under an ignored folder stays, even
      when that folder holds a tracked file. `CLAUDE.md` says so (F4).
  - The review of the commit that closes audit 0014, F1, found this. Three rule scripts use `set -u`
    and `$(( ))`: `check-public.sh`, `audit-status.sh` and `merge-ready.sh`. On macOS, an unset name
    inside `$(( ))` ended them with exit status 0. For `check-public.sh`, exit 0 means "nothing
    found". Under dash the name read as 0. Now every name inside `$(( ))` is written `${name:?}`,
    which stops both shells with an error status. A test in `test-scripts.sh` checks it in every
    file under `scripts/` but the script tests, and in the hooks. Known limits: arithmetic written
    another way (`let`, `expr`) is not checked; no rule script uses it. The shell in
    `.github/workflows/ci.yml` is not read; it has no `$(( ))`. A value that is itself a name
    (`zz=yy`) still ends bash 3.2 with status 0. The values today come from `git rev-list --count`,
    `date +%s` and a literal 0.
  - Known limit, found in the review of b246b09: the `gh` calls of `scripts/cleanup.sh`,
    `scripts/audit-status.sh` and `scripts/merge-ready.sh` have no time limit. In
    `merge-ready.sh`, `MERGE_READY_TIMEOUT` bounds the wait loop, not a single call. On
    2026-12-01 one run of `cleanup.sh --plan` waited 15 minutes after its lines on merged remote
    branches. That is where it calls `gh auth status` and `gh pr list`. On 2026-12-02 it did not
    happen again: three runs took 3 to 4 seconds. macOS has no `timeout` command, so a time
    limit needs one written for these scripts, with its tests. No step plans it. The author
    proposed to list the limit. The owner agreed on 2026-12-02 (translated from Italian:
    "let's proceed according to plan"). If the stall comes back, a step for it goes into this
    roadmap. The hooks never stall on it: `audit-status.sh --gate-commit` and `--gate-push`
    exit before any `gh` call. A run that waits can be stopped with Ctrl-C. `cleanup.sh` removes
    files only after its `gh` calls, so a stopped run has removed nothing.
  - Questions for the owner, from audit 0012 and from one review. The owner answered them on
    2026-11-27:
    - F1: the linked-root and corpus-link tests stay skipped on Windows, and `test-scripts.sh`
      counts its skips, as `test-cleanup.sh` does;
    - F2: a test is missing when a rule of the code can be broken on a copy with every test
      still green. `CLAUDE.md` says so;
    - F3: the delegation of 2026-11-25 applied to audit 0011 only. The choices an audit leaves
      to the owner stay with the owner;
    - from the review of `scripts/merge-ready.sh`: an audit report is never pushed alone. It
      goes with a reviewed commit, so the head always has a verdict. `CLAUDE.md` says so.
  - Audit 0012 left a note, not a finding. Four of the five commits in its range mainly close
    minor points moved from the commit before. The owner closed it on 2026-12-02 and kept the
    rules as they are, PRs of about 400 changed lines included.
  - Done when:
    - the point closed first is done: a0fba6d, 9e356e9;
    - `docs/lessons.md` holds its first lessons: 09c56df, 3d5286d;
    - `scripts/merge-ready.sh` is done, with its tests and breakages: d0dcdc1, 87735e6;
    - the model by risk, the missing-test rule and the owner's answers are in `CLAUDE.md` and
      here: 3219a83;
    - `CLAUDE.md` and both agent prompts state the "Done when" rule: 7fb3c5a, df73163;
    - steps 0.3, 0.6 and 1.1 to 1.7 have their lists: 7fb3c5a;
    - the findings of audits 0012 and 0013 are closed: 2a245c9, bbb6797, b773d1b, 3219a83;
    - the end-of-run checks against a skip outside Windows (both script tests) and against a
      block left open (`scripts/test-scripts.sh`) have tests, with their breakages: df73163;
    - the count check of each block has tests in both script tests: ff76c2e;
    - `blocks_closed` checks that no block of `scripts/test-cleanup.sh` is left open: ff76c2e.
      The PR description quotes the breakages of both;
    - the three script tests fail a run that stops before its end, with their breakages:
      ff76c2e;
    - the rule scripts that use `set -u` and `$(( ))` fail a stop inside it too, test first:
      b246b09;
    - the findings of audit 0014 are closed: 72ee6d8 (the report), ff76c2e (F1, F2, F3, F6),
      b246b09 (F4), the PR description (F5), CI run 46539410213, its four jobs green on
      df73163 (F7).

## Phase 1: how do we write files safely, before any cryptography?

With pure functions for names and confirmation, and a writer that never overwrites.

- [x] 1.0 Envelope names (`is_envelope`, R1a): delivered with the project setup (0.1).
- [ ] 1.1 Portable names (`names` module, R32):
  `portable_name(raw) -> PortableName { name, changed }`.
  - Tests, one per rule of R32, in its order:
    - forbidden characters, control characters and invalid UTF-8, each becoming `_` (`a:b.pdf` gives
      `a_b.pdf`; in a run each one gives its `_`: `a:*b.pdf` gives `a__b.pdf`). Every character of
      the list in R32 is tested, as a grid, each giving `_`. At the boundaries, U+001F and U+007F
      give `_`; U+0020 inside a name and U+0080 stay. Invalid UTF-8 gives one `_` per invalid part:
      the bytes `FF FE` give `__`, `E2 82` gives `_`, and `ED A0 80` gives `___`. These byte tests
      run on macOS and Linux (`cfg(unix)`): on Windows safe Rust cannot build a name from them;
    - on Windows (`cfg(windows)`), an unpaired surrogate, which gives one `_`;
    - a valid U+FFFD, which stays;
    - NFC, after the replacement and before the cut. An NFD name becomes NFC. `a<`, U+0338 and
      `b` gives `a_`, U+0338 and `b`, not `a≮b`. U+0958 85 times (255 bytes, 510 in NFC) is
      cut to 255 bytes;
    - leading spaces, and trailing dots and spaces, removed; a leading or a trailing U+00A0
      stays. Mixed endings are removed whole: `x. .` gives `x`;
    - an empty result, which gives `document`; `.`, `..` and `. ` give `document` too;
    - leading `-` and `.`, which get a `_` before them, after leading spaces and trailing dots
      and spaces are removed (` -x.pdf`, `.pdf.`, `-x.pdf ` with a space at the end);
    - a name that is only an extension, which keeps it (`.pdf` gives `_.pdf`);
    - reserved Windows names, which get a `_` before them. They are judged in any case, with
      superscript digits, by the part before the first dot without its trailing spaces. They are
      judged after leading spaces are removed: ` CON.pdf` gives `_CON.pdf`. `CONIN$` and `CONOUT$`
      are reserved too. Examples: `CON.pdf`, `NUL.tar.gz`, `CON .pdf`. `CON.` followed by 33
      letters gives `_CON.` and the 33 letters. `CON` followed by 300 spaces and `.pdf` gives
      `_CON`, 247 spaces and `.pdf`, 255 bytes. Every name of the list in R32 is tested, as
      a grid. Names near a reserved one stay unchanged, with `changed` false: `CONTRACT.pdf`,
      `COM10.pdf`, `LPT10.pdf`, `COM⁴.pdf`, `x.CON.pdf`, and `CON`, U+00A0 and `.pdf` (a space is
      U+0020 only);
    - the 255-byte limit, without breaking a character or the extension. The extension is the
      part from the last dot on: `x` 300 times and `.tar.gz` gives `x` 252 times and `.gz`. A
      cut inside a character steps back: `é` 200 times and `.pdf` gives `é` 125 times and
      `.pdf`, 254 bytes;
    - an extension of more than 32 bytes after its dot, cut with the stem (`.` or `a.`
      followed by 300 letters). In a name long enough to be cut: 32 bytes kept whole, 33 cut.
      The limit counts bytes, not characters: `x` 300 times, `.` and `é` 17 times (34 bytes
      after the dot) gives `x` 255 times;
    - a cut that leaves a trailing dot or space, or a reserved name (`CON`, 300 spaces and
      `x` gives `_CON`);
    - a `_` after a cut that needs a second cut: `CON`, 300 spaces and `x.pdf` gives `_CON`,
      247 spaces and `.pdf`, 255 bytes.
  - Property tests (`proptest`): the output is always valid on all three systems, and idempotent
    (`portable(portable(x)) == portable(x)`).
  - The owner answered eleven questions on 2026-12-02. What does a leading `-` or `.` become?
    What does a name that is only an extension become? How long can an extension be, and does
    its dot count? What does an empty name become? What does a reserved name become, which
    names are reserved, and do trailing spaces before the dot count? What does a forbidden
    character become, and how many `_` does invalid UTF-8 give? Where does the `(n)` of R17
    go? R32 in `docs/design.md` holds the answers, with the order of its rules. "Before 1.1"
    in "What is still open?" in `docs/design.md` waits for the owner. It asks about the
    details the author added, the letter case of reserved names, format characters, HFS+ and the
    cases of R34.
  - Done when:
    - R32 in `docs/design.md` holds the owner's eleven answers of 2026-12-02;
    - the owner answered "Before 1.1", and R32, R34 or the roadmap holds each answer;
    - each rule above has a unit test, seen red first;
    - `changed` is true exactly when the name differs from the input (R32);
    - both property tests pass;
    - the file-name cases R34 lists that this module can test on its own have tests;
    - the PR names the R34 cases left and the step that tests them.
- [ ] 1.2 Collision key and free name (R17, R32): `collision_key` ignores case and
  normalization. `next_free_name("x.pdf", taken)` gives `x (1).pdf`, `x (2).pdf`..., still
  within the length limit. How a variant at the limit is cut waits for the owner: "Before 1.2"
  in "What is still open?" in `docs/design.md`.
  - Done when:
    - the owner answered "Before 1.2", and R32 holds the answer;
    - `collision_key` gives one key for names that differ only in case or normalization;
    - `next_free_name` gives `(1)`, `(2)` in order, keeping the extension, within the length
      limit. The `(n)` goes before the extension of R32, the part from the last dot on:
      `_.pdf` gives `_ (1).pdf`, and `_NUL.tar.gz` gives `_NUL.tar (1).gz`. A name with no dot
      gets it at the end: `x` gives `x (1)`. So does a name whose extension has more than 32
      bytes after its dot. At the boundary, `x.` and 32 letters gives `x (1).` and the 32
      letters. `x.` and 33 letters gives `x.`, the 33 letters and ` (1)`. An extension of 16 `é`
      (32 bytes) counts as one. `x.` and 17 `é` (34 bytes) gives `x.`, the 17 `é` and ` (1)`;
    - a variant that would pass the limits is cut before its ` (n)`: `x` 251 times and `.pdf`
      (255 bytes) gives `x` 247 times and ` (1).pdf`, 255 bytes. The cut falls at the end: `a`,
      `x` 250 times and `.pdf` gives `a`, `x` 246 times and ` (1).pdf`. A 255-byte name with no
      extension gives a 255-byte variant that ends in ` (1)`. The cut never breaks a character:
      `é` 125 times and `.pdf` gives `é` 123 times and ` (1).pdf`, 254 bytes. It makes room for
      a longer `(n)`: `x` 251 times and `.pdf`, with `(10)`, gives `x` 246 times and
      ` (10).pdf`, 255 bytes;
    - the name a variant comes from counts as taken: `x` 247 times and ` (1).pdf` gives `x` 247
      times and ` (2).pdf`;
    - each `(n)` variant is a portable name (R32);
    - a property test shows that its result never has the `collision_key` of a taken name;
    - the NFC/NFD and case collisions R34 lists have tests at unit level;
    - the PR names the R34 cases left and the step that tests them.
- [ ] 1.3 Output name from the envelope name (R16; R18 without content sniffing for now):
  `Relazione.pdf.p7m` -> `Relazione.pdf`, nested `.pdf.p7m.tsd`, uppercase extensions.
  - Done when:
    - each of the three cases has a test;
    - an envelope name with a forbidden character gives a portable output name (1.1);
    - a name left with no extension (`x.p7m` gives `x`) has a test: it gets no extension until
      content sniffing (R18, step 3.8);
    - a name whose stem is empty after stripping (`.pdf.p7m`) has a test. The output is
      `_.pdf`: it keeps `.pdf` as its extension and does not start with `.` (R32);
    - `.m7m` names have a test too (R1a);
    - the PR names the R34 cases left and the step that tests them.
- [ ] 1.4 i18n skeleton (R27): pick the mechanism (Fluent or `rust-i18n`, decided with the
  user), English and Italian, `--lang`, OS language detection. Needed before any message below.
  First decide the questions "Before 1.4" in `docs/design.md`.
  - Done when:
    - the owner's choice of mechanism and the answers "Before 1.4" are in `docs/design.md`;
    - tests cover `--lang`, the OS language and the English fallback (R27);
    - a test covers `--lang` with a code that has no translation, as "Before 1.4" decides;
    - a test fails when a source string has no Italian translation;
    - a test loads a language from its translation files alone, with no code change (R27);
    - a run with `--lang` saves no preference: it writes nothing but its own output (R27);
    - the placeholder message of `src/main.rs` is gone.
- [ ] 1.5 Walk and count (R1b, R2, R19, R28). First decide the questions "Before 1.5" in
  `docs/design.md`.
  - One or more folders, a row per folder and the total.
  - Regular files only. Symbolic links met during the walk are not followed (a selected one is
    resolved), and hidden folders are skipped; both are listed in the report. Unreadable folders
    are listed.
  - Two counts (files to process, files of any kind), total size, subfolders.
  - Detection of sensitive folders: drive roots, home, Desktop, Documents, system folders,
    network share roots.
  - Detection of a risky run: a sensitive folder, or more than 10,000 files of any kind over all
    the folders, subfolders included.
  - Done when:
    - the answers "Before 1.5" are in `docs/design.md`;
    - each bullet above has a test;
    - each kind of sensitive folder is tested selected directly and through a symbolic link
      (R34);
    - the risky-run limit is tested at 10,000 and 10,001 files, also as a total over several
      folders;
    - overlapping folders count once, also by letter case, symbolic link or trailing slash;
    - all folders empty stop the run;
    - the PR names the R34 cases left and the step that tests them.
- [ ] 1.6 Confirmation logic (R28–R30). First decide the questions "Before 1.6" in
  `docs/design.md`.
  - Pure functions turn the counts, the folder, the way the run started (terminal, dialog via
    `--interactive`, or script) and `--plan` into the question to ask. They also parse the
    answer.
  - The question is a typed count (R28 risky run, R29) or a yes/no question with default No
    (R30). Typestate `ConfirmedPlan`.
  - The dialogs themselves come with the menus (5.2).
  - Done when:
    - the answers "Before 1.6" are in `docs/design.md`;
    - tests cover each way a run starts, for each command, in an ordinary and in a risky run,
      with and without `--plan`;
    - only the right typed number confirms; any other answer never does (R30);
    - a yes/no question defaults to No;
    - a `ConfirmedPlan` can be built only from a confirmed answer;
    - the confirmation cases R34 lists that these functions can test on their own have tests;
    - the PR names the R34 cases left and the step that tests them.
- [ ] 1.7 Safe writer (R31). First decide the questions "Before 1.7" in `docs/design.md`.
  - `create_new`, the next free name on a race, removal of partial files.
  - The two-step replace of cache files and the manifest: a temporary file, then a rename.
  - Writing stays inside the folder (`..`, symbolic links); free-space check; re-check of
    originals.
  - The folder snapshot test helper (R34) is introduced here and used from now on.
  - Done when:
    - the answers "Before 1.7" are in `docs/design.md`;
    - each bullet above has a test;
    - an existing file is never overwritten, also in a race;
    - no write leaves the folder through `..` or a symbolic link;
    - a symbolic link or another non-regular file at a cache or manifest name is refused;
    - a partly written file is removed only if the tool created it;
    - when the folder changed after the plan, the plan is rebuilt and confirmed again;
    - Ctrl+C finishes the current file and stops; the report records it from step 2.3 on;
    - when the same content is already at the name, nothing is written, not even a `(1)` copy
      (R17);
    - a document is written only from a `ConfirmedPlan`; write functions take no `Original`;
    - the snapshot helper exists and has its own tests;
    - the writing, cache and manifest cases R34 lists that the writer can test on its own have
      tests;
    - the PR names the R34 cases left and the step that tests them.

## Phase 2: how do we open envelopes end to end?

With a BER reader, a CMS parser, one thin run of the whole flow, and a count of the signatures
inside a PDF.

- [ ] 2.1 `ber` reader: definite and indefinite lengths, limits on depth and size, checked
  arithmetic; fuzz target.
- [ ] 2.2 `cms` SignedData parsing: encapsulated content, certificates, signer infos (no
  verification yet); base64 envelopes; nested layers (R3, R4, R7).
- [ ] 2.3 End-to-end slice: `check` and `extract` on simple fixtures through the real flow.
  - Minimal console output with `--plain` and `--no-color` (R35); minimal JSON (R15).
  - Written documents recorded in the report with SHA-256, and `undo` (R33). An extraction
    stopped with Ctrl+C still writes its report with the documents written so far, and `undo`
    removes them (R31).
  - The first end-to-end tests in `tests/*.rs` use `assert_cmd` and `predicates`, declared in
    `Cargo.toml` since 0.1 (audit 0001, F12).
- [ ] 2.4 Signatures inside a signed PDF are found and counted (R50). Until 4.1 and 4.2 exist,
  the count and "not verified" go into the minimal output of 2.3. First decide the questions
  "Before 2.4" in `docs/design.md`. Negative tests: a malformed PDF, a PDF with no signature,
  and a document that only looks like a PDF.

## Phase 3: how do we verify signatures and time stamps?

One layer at a time: cryptography, certificates, trusted lists, chains, time stamps, revocation.

- [ ] 3.1 `crypto`: digests, RSA PKCS#1 v1.5, RSA-PSS, ECDSA P-256/P-384/P-521 (R8). First
  decide the question "Before 3.1" in `docs/design.md`.
- [ ] 3.2 `x509`: certificate fields, key usage, qualified/QSCD statements, validity (R9). First
  decide the question "Before 3.2" in `docs/design.md`.
- [ ] 3.3 `xmldsig`: exclusive C14N and XML signature verification (R44), test first, fuzzed
  like `ber`.
- [ ] 3.4 `tsl`: LOTL and national lists, signatures verified, embedded LOTL and Italian list,
  service history (R44, R48).
- [ ] 3.5 Choice of lists from the certifiers' countries, download, cache, `--trust-lists`,
  `--offline` (R45–R47). First decide the questions "Before 3.5" in `docs/design.md`.
- [ ] 3.6 Chain building against the TSL and the system store (R10). First decide the questions
  "Before 3.6" in `docs/design.md`.
- [ ] 3.7 Countersignatures (R11); `tsp`: RFC 3161, `.tsd`, `.m7m` (R5, R12); detached `.p7s`
  (R6). First decide the question "Before 3.7" in `docs/design.md`.
  - A time stamp is a proved time (R9) only if it verifies per R12, with a chain to a
    trusted-list TSA.
  - Negative test: a forged or untrusted time stamp changes no verdict.
- [ ] 3.8 Content sniffing for names without a usable extension (R18).
- [ ] 3.9 Revocation (R49). First decide the questions "Before 3.9" in `docs/design.md`.
  - Data embedded in the signature, a CRL per CA with cache, one check per certificate,
    "revocation not checked" offline.
  - Negative tests:
    - revoked before and after the time stamp;
    - revoked with no time stamp (cannot be determined, never invalid);
    - stale or forged embedded data;
    - a forged or oversized CRL;
    - a CRL older than the reference time;
    - an expired certificate no longer listed;
    - a distribution point outside `http`/`https`.
  - Also: an embedded CRL older than the reference time when the CA's CRL cannot be fetched
    ("revocation not checked").

## Phase 4: what does the user see?

A console summary, an accessible HTML report, JSON and a translated command line.

- [ ] 4.1 Console summary, colours with contrast, exit codes (R13, R35), with the line on PDF
  signatures not verified (R50).
- [ ] 4.2 Accessible HTML report, WCAG 2.2 AA (R14, R36), with the PDF signatures not verified
  (R50), checker in CI (R39). It is written in the interface language, or in the one of
  `--report-lang` (R27). First decide the questions "Before 4.2" in `docs/design.md`.
- [ ] 4.3 Full `--json` (R15), with the PDF signatures not verified (R50); parallel processing
  with a stable output order (R23).
- [ ] 4.4 Command line and translated help, interactive end of run (R19, R20, R37). First decide
  `--open`, `--threads`, `extract --no-report` and double-click detection (questions "Before
  4.4" in `docs/design.md`).

## Phase 5: how does it fit into the system?

Through a context menu with native dialogs, recorded in a manifest so that `uninstall` can
remove it.

- [ ] 5.1 Install manifest (R41). First decide how `create_new` applies to registry keys and
  `.workflow` folders, and the other questions "Before 5.1" in `docs/design.md`.
- [ ] 5.2 Context menu per OS (R21, R38) with the confirmation dialogs (R30); Windows "Installed
  apps" entry (R42). First decide the questions "Before 5.2" in `docs/design.md`: Enter in a
  number field, what the shorter dialog summary must show, and the other questions.
- [ ] 5.3 `uninstall` (R40–R43). First decide what happens to a file in the cache folder that
  the tool did not write (questions "Before 5.3" in `docs/design.md`).

## Phase 6: how do we release it?

As one self-contained executable per platform, tested on the company PC before `1.0.0`.

- [ ] 6.1 Builds for all targets; `.deb`, `.rpm`, `.tar.gz` (R24, R25); one self-contained
  executable per platform, pure Rust (R22, enforced by `cargo deny`); version tag (R26).
- [ ] 6.2 Test on the company Windows PC (antivirus, SmartScreen, AppLocker) with the real
  corpus.
- [ ] 6.3 Manual accessibility checks, `docs/accessibility.md` (R39); user guide (R37).
- [ ] 6.4 `1.0.0` when ready to replace the old tool. Before it, every case of R34 has a test.

## Phase 7: what comes in version `2.0.0`?

Version `2.0.0` (R26) comes after `1.0.0`. It verifies the CMS signatures inside a PDF that R50
only reports. It also evaluates the formats of "What do we evaluate for version 2?" in
`docs/design.md`.

- [ ] 7.1 PAdES: the signatures inside a signed PDF are verified with the CMS verification of
  phase 3 (R8–R12, R49). First the owner decides the questions "Before 7.1" in
  `docs/design.md` and updates R50.
- [ ] 7.2 The other formats and cases of "What do we evaluate for version 2?". Each one the
  owner keeps gets a requirement first, then its own step.
