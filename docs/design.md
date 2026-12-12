# SignSpector: requirements and design

Status: draft, completed with the owner step by step. Open points are listed at the end, under
"What is still open?", each with the roadmap step that needs the answer.

Each rule is written once, in one requirement. Other places name that requirement in brackets
(R31) instead of repeating the rule.

## What is SignSpector for?

It saves opening signed files one by one. Offices receive and archive documents signed
digitally (CAdES `.p7m`, detached `.p7s`) and time-stamped (`.tsd`, `.m7m`, `.tsr`). They are
often nested: a `.p7m` inside a `.p7m`, a `.tsd` around a `.p7m`. Opening them one by one is slow
and tells little about the signatures.

SignSpector takes a folder and finds every such file. It opens all the layers and checks
signatures, certificates and time stamps. Then it writes a report anyone can read. On request it
saves the signed documents beside the originals, ready to open.

## What must it do?

### Which files does it look at?
- R1a. A name is an envelope when its extension is `.p7m`, `.p7s`, `.tsd`, `.m7m` or `.tsr`, in
  any letter case. The test is on the name only, and any bytes are allowed in the rest of the
  name (non-UTF-8 names on Linux). *(done: `is_envelope`, except `.tsr` and the bare names:
  roadmap 1.5)*
  - A file named exactly `.p7m`, with nothing before the dot, is an envelope too. Something
    probably renamed it badly, so its content decides: it is opened and processed like any
    `.p7m`, and the report flags its name. Content that is not an envelope is a problem line
    (R7). The owner decided this on 2026-12-10: "Analyse its content and process it, flag it
    in the report. Something probably renamed it badly."
  - The same holds for every bare name of the list, in any letter case: `.p7s`, `.tsd`,
    `.m7m`, `.tsr`, and `.P7M` too (owner's decision, 2026-12-10: "Yes, all of them, capitals
    included"). The flag is a warning only: it does not change the exit code (R13), so a valid
    signature still gives 0 (owner's decision, 2026-12-10: "No, it is only a warning").
- R1b. The folder is walked recursively. Only regular files are tested with R1a: a folder named
  `archivio.p7m` is not an envelope.
- R2. Some entries are not walked or not checked, and each is listed in the report, so nothing
  is left out silently:
  - an unreadable folder is reported and skipped, and the walk goes on;
  - a symbolic link met during the walk, to a file or to a folder, is not followed (a selected
    folder is different: R19);
  - a hidden folder (name starting with `.`) is skipped.

  These rules apply only to what the walk finds. A selected folder is always analysed: one
  whose name starts with `.`, one inside a hidden folder, and `check .` and `check ..`. A
  selected symbolic link is followed, and the plan shows the real path (R19). The owner decided
  this on 2026-12-10: "The selected folder is always analysed".

### How does it open an envelope?
- R3. It reads CMS SignedData in BER, including indefinite lengths (common in real files), and
  in base64 form.
- R4. It unwraps nested layers until the signed document is reached, and reports each layer.
- R5. It reads RFC 5544 TimeStampedData (`.tsd`) and `.m7m` (MIME with signature and time
  stamp). It also reads stand-alone RFC 3161 time-stamp responses (`.tsr`), an input format of
  `1.0.0` (owner's decision, 2026-12-10: "Yes, in 1.0"). Which file a `.tsr` stamps is still
  open ("Before 3.7").
- R6. For a detached `.p7s`, it looks for the signed file beside it.
- R7. A malformed file never stops the run. It becomes a "problem" line for that file (source
  text in English, translated per R27).

### What does it verify?
- R8. Each signature: the digest of the content, the signed attributes, and the signature (RSA
  PKCS#1 v1.5, RSA-PSS, ECDSA P-256/P-384/P-521; SHA-1/256/384/512).
- R9. The signer's certificate: validity at the reference time, key usage (non-repudiation),
  qualified and QSCD flags.
  - The reference time is a proved time only: the signature's time stamp, or the time stamp
    of a `.tsd` or `.m7m` that contains the file (R5, R12). Whether a `.tsr` beside the file
    proves its time is still open ("Before 3.7").
  - The signing-time attribute is written by the signer and proves nothing. Without a time
    stamp, the reference time is the time of the check, and the report shows the claimed time
    marked "claimed, not proved".
  - A signer's certificate that expired before the time of the check, when no time stamp
    proves an earlier time, gives a warning, not an invalid signature. The report says, with
    this English source text translated per R27: "The signer's certificate expired on <date>.
    Without a time stamp, the signature cannot be shown to predate the expiry." The signature
    itself is still checked and reported (owner's decision, 2026-12-11, translated: "Not
    verifiable now").
  - R48 and R49 use the same reference time.
- R10. The chain must reach a CA of a European trusted list (R44–R48): the national list of
  the certifier's country, reached through the EU List of Trusted Lists. Optionally it may reach
  the system trust store, labelled "recognised by the system" (translated per R27).
- R11. Countersignatures.
- R12. Time stamps (RFC 3161): the imprint matches, and the TSA signature and chain are valid.
- Revocation is R49.
- R50. Signatures inside a PDF. The document that R4 reaches may be a PDF with signatures of its
  own (PAdES). Before `2.0.0` they are not verified, but never passed over in silence:
  - for each such PDF, the console and the report say how many signatures it holds. They say
    in words that SignSpector did not verify them (R35, R36; translated per R27);
  - the layers of the envelope around it are verified as usual (R8–R12, R49);
  - a malformed PDF is a problem line for that file (R7), never a stop.

  Version `2.0.0` verifies the CMS signatures inside a PDF: the sub-filters `ETSI.CAdES.detached`,
  `adbe.pkcs7.detached` and `adbe.pkcs7.sha1` (roadmap, phase 7). The owner decided this on
  2026-11-26.

### What does it show and write after an analysis?
- R13. A console summary per file, in the user's language (R27), with colours (R35). Exit codes:
  0 all fine, 1 problems found, 2 cannot run or declined at a question (R30). The flag on a
  bare name (R1a) is a warning, not a problem.
- R14. An HTML report (one self-contained file) in each analysed folder, covering that folder
  only. With `--report <file>`, one file for the whole run instead. `--no-report` skips it;
  R16 says when it does not apply.
- R15. With `--json <file>`, a JSON file with the same information, for scripts.
- R16. What each command writes.
  - `check` (the default) writes no document. It writes only the HTML report (R14), the JSON
    file (R15) and the tool's own cache of trusted lists and CRLs (R47), with the index and the
    lock file of the cache folder (R31).
  - `extract` writes the signed documents beside the originals (`Relazione.pdf.p7m` ->
    `Relazione.pdf`) after the two confirmations of R28 and R29. Typing the number of documents
    is the safeguard.
  - An extraction always writes its own report, and its JSON file when `--json` is given, so
    that `undo` has the list of documents (R33). `--no-report` does not apply to it (owner's
    decision, 2026-11-23).
  - A `check` run writes documents in one case only: an extraction chosen at the interactive
    end of run (R20), which goes through R29.
  - How every file is created, and which files may ever be replaced, is R31.

### How does it name extracted documents?
- R17. Never overwrite. The same content already there: nothing to do. Different content:
  `Relazione (1).pdf`. Originals are never modified, moved or renamed.
- R18. A name without a usable extension gets one guessed from the content (PDF, ZIP-based
  office formats, XML, images).
- R32 has the rules for valid names.

### How is it used?
- R19. Command line. Commands: `check <dir>...` (default), `extract <dir>...`,
  `undo <report>`, `install-menu`, `uninstall-menu`, `uninstall`. There is no `--apply`,
  `--yes` or `--expect`.
  - Every command that changes files or the system shows the exact plan first and acts only
    after a person confirms. How a person confirms, at a terminal, in a dialog or not at all
    from a script, is R30. The one exception: `check` in an ordinary run from a script writes
    its report (HTML and JSON) and the cache with no question (R16, R30).
  - A number is typed only for files found in a folder: the files to process in a risky run
    (R28) and the documents to write (R29). `undo`, `install-menu`, `uninstall-menu` and
    `uninstall` change only what the tool itself made, and ask a yes/no question (R30).
  - Several folders. `check` and `extract` take one or more folders (several can be
    selected in the file manager). They are counted and confirmed together:
    - one summary with a row per folder (path, number of files to process, number of files of
      any kind) and the totals, and one question for all. The number typed is the total;
    - when the run is risky (R28), the summary says why: the kind of sensitive folder, or the
      10,000-file limit;
    - a folder with no envelopes is shown with 0; if all are empty, the run stops;
    - the same folder given twice (also spelt differently: letter case, a symbolic link, a
      trailing slash), or a folder inside another selected one, is counted once, under the
      outer folder. The summary says so, and its envelopes go in the outer folder's report;
    - a selected folder that is a symbolic link is resolved once, at the start, then counted
      and judged like any other folder (R28). The plan shows the real path (R2, R31).
  - `--interactive` says that a person is there even without a terminal: questions come in
    native dialogs (R30) and the run ends with the interactive end of run (R20). The
    context-menu entries and the Windows uninstall entry (R42) pass it. With a terminal, the
    questions stay in the terminal and R20 still applies. If no dialog can be shown (no
    desktop session), `--interactive` refuses with exit code 2, like a script.
  - `--plan` shows what the command would do and stops before doing it. It writes nothing,
    not even the report or the cache, and downloads nothing: it uses the embedded lists and
    those already in the cache. What it does with the lock file and the index of R31 is still
    open ("Before 1.7").
    - `check --plan` only counts (R28; no envelope is opened) and prints the summary. It asks
      no question and runs everywhere (R30).
    - `extract --plan` builds the write plan of R29, which opens every envelope. So it asks the
      R28 question first, and from a script it behaves like `check` (R30). It also says which
      trusted lists a real run would download (R45).
    - For the other commands it lists the items, with no question (R30).
  - Options: `--open`, `--report`, `--no-report`, `--report-lang <code>`, `--json <file>`,
    `--threads`, `--offline`, `--trust-lists <auto|all|codes>`, `--trust-list <file>`,
    `--lang <code>`, `--interactive`, `--plain`, `--no-color`, `--plan`. Help is translated
    (R27).
- R20. Interactive end of run (double-click on Windows, context menu, `--interactive`).
  After the analysis, the tool offers to view the report or to extract. An extraction goes
  through the write plan and its confirmation (R29) and reuses the analysis already done.
  - The first report is never rewritten. The extraction writes a second report beside it (next
    free name, R31) with the analysis and the documents written, and `undo` uses that one (R33).
  - With `--json`, it also writes a second JSON file beside the first.
  - After `check --no-report` there is no first report: the extraction report is the only one.
- R21. `install-menu` and `uninstall-menu` (plan, R19; yes/no question, R30) add and remove the
  file manager's context menu: Windows per-user registry keys (no admin, no PowerShell), macOS
  Quick Actions, a Linux Nautilus script and Dolphin service menu. Full removal: `uninstall`
  (R40–R43).

### How is it built and released?
- R22. One self-contained executable per platform, with pure Rust dependencies. The one
  exception, `ring`, is in "Which exceptions are recorded?".
- R23. Files are processed in parallel, and the output is printed in a stable order.
- R24. Targets: Windows x86_64, macOS arm64 + universal, Linux x86_64 static (musl).
- R25. Linux packages: `.deb`, `.rpm` and a generic `.tar.gz` (static musl binary, works on any
  distribution). They are built on the Mac from the musl binary with `cargo-deb` and
  `cargo-generate-rpm` (pure Rust, no dpkg or rpmbuild needed).
- R26. Versioning: SemVer starting from `0.1.0`. `0.x` while behaviour and options may still
  change; `1.0.0` when the tool is ready to replace the old one in production. The old tool's
  numbering is not continued. Every release is a git tag `vX.Y.Z`.

### Which languages does it speak?
- R27. The interface is translated: console messages, `--help`, HTML report, JSON field values
  meant for people, user guide.
  - The language is the one chosen with `--lang it`, otherwise the operating system's language,
    otherwise English.
  - No preference is saved. A command to save one can be added later, with its plan and
    question (R30).
  - Source language English; first translation Italian; more can be added without code
    changes.
  - The translations are Fluent `.ftl` files, one per language, embedded in the executable. A
    new language is one more file, with no code change. Each file also holds its language's
    date pattern and thousands separator; there is no ICU4X. The owner decided both on
    2026-12-10: "Embedded Fluent .ftl" and "Pattern in the .ftl files".
  - `--lang` with a code that has no translation is a usage error: exit code 2, and the message
    lists the languages available. An operating system language with no translation falls back
    to English, with no error. The owner decided this on 2026-12-10: "Refuse, exit 2". The same
    holds for `--report-lang` (owner's decision, 2026-12-10: "Yes, both with 2"). The crate that
    reads the operating system's language is `sys-locale`, the author's detail.
  - The report is written in the interface language by default. `--report-lang <code>` writes it
    in another one, for example to send it to an office abroad.

### How does it protect the user's files?
No folder is processed right after a person chooses it: the tool counts first and asks (R28).
No document is written without a second, separate confirmation on the full write plan (R29).
There is never an implicit yes: R30 says how each kind of run confirms, and what runs from a
script. R31 says how every file is created and which files may ever be replaced.

- R28. Confirm before analysing. After the folders are chosen, the tool only counts (no
  envelope is opened) and asks a yes/no question (R30).
  - The question shows: folder, number of files to process (the envelopes, R1a), number of
    files of any kind, total size, number of subfolders, unreadable folders that will be
    skipped. The interface calls the envelopes "files to process". Zero envelopes: it says so and
    stops.
  - A risky run gets a stronger warning, and the user must type the number of files to process. A
    run is risky when one chosen folder is a sensitive folder: the root of a drive or volume, the
    user's home, Desktop, Documents, a system folder (`C:\Windows`, `Program Files`, `/System`,
    `/usr`, `/etc`...) or a network share root. It is also risky when the folders hold more than
    10,000 files of any kind in all, subfolders included (owner's decision, 2026-11-23). A run
    that is not risky is an ordinary run. "Risky" and "ordinary" always describe the whole run,
    never one folder.
  - The 10,000 count covers the regular files of the folders the walk visits (R2). Files in
    hidden folders, behind symbolic links met during the walk, or in unreadable folders are not
    counted. A file in overlapping folders counts once.
  - Each kind of sensitive folder is judged on the path after resolving symbolic links.
- R29. Confirm before writing. An extraction first builds the complete write plan and shows
  it: new documents, documents already present with identical content (not rewritten),
  documents saved under an alternative name `x (1).pdf`, and "existing files modified: 0"
  (always zero, shown as a guarantee). The full list can be viewed. To proceed, the user types
  the number of documents to write (language-neutral, cannot be confirmed by a stray key). R30
  says when a typed number is the right one.
- R30. Three ways to confirm, never an implicit yes.
  - Terminal (`std::io::IsTerminal` on input and output): questions in the console (R19, R28,
    R29). "Terminal" means both input and output are a terminal. With output redirected
    (`| tee log`, `> file`) the run counts as a script. Yes/no questions default to No, and
    Enter alone cancels. A typed number confirms only if it is the right one. Any other answer
    (a wrong number, `y`, `n`, Enter alone) never confirms. This holds for the files to process
    of a risky run (R28) and for the documents to write (R29). The owner decided on 2026-11-23
    that only the right number confirms and that any other answer never confirms. The answers
    and the default are written out in words in the user's language (R35, R27).
    - After an answer that does not confirm, the question is not asked again. The run stops. It
      says that nothing was done and how to start it again, and ends with exit code 2 (R13).
      This holds for a typed number and for a yes/no question. The one exception is an
      extraction declined at the interactive end of a `check` run (R20): the run keeps the exit
      code of its check, 0 or 1. The owner decided this on 2026-12-10: "Stop, exit 2; at the
      end of a check the check's code stays".
    - A typed number is the right one when it has digits only and equals the count. Spaces
      before and after it are allowed, and so are leading zeros: `0012` confirms a count of 12.
      A separator (`12.345`, `12,345`, `12 345`) never confirms. The same rule holds in the text
      field of a dialog. The owner decided this on 2026-12-10: "Digits only, spaces at the
      sides allowed". The author's details: a digit is ASCII `0`–`9` only, and Unicode white
      space is trimmed at both ends.
  - Context menu (no terminal, started with `--interactive`): the same confirmations, with the
    same number to type and the same default, in a native dialog (R38), with a shorter summary
    than the console. A run declined in a dialog ends with exit code 2, as at the terminal, with
    the same exception (owner's decision, 2026-12-10: "Yes, both with 2").
    - The dialog lists every selected folder with its number of files to process (envelopes to
      analyse, R28; documents to write, R29), the total, the reason when the run is risky
      (R19) and the operation proposed. Then it asks the question.
    - When a number is required (risky run, R28; R29), it is typed in a text field, and Confirm
      accepts only the right number. Otherwise the dialog is a yes/no question.
    - In every dialog the focus starts on Cancel. Enter alone and closing the window cancel.
      There is no time limit.
  - Script (no terminal, no `--interactive`): `extract`, `undo`, `install-menu`,
    `uninstall-menu`, `uninstall`, and `check` in a risky run (R28) stop with exit code 2,
    write nothing, and say that a person must confirm. A `y` or a number arriving on a pipe is
    not a confirmation. Only these run: `check` in an ordinary run, `check --plan` (also in a
    risky run), `extract --plan` in an ordinary run, and `--plan` of `undo`, the menus and
    `uninstall` (a list).
- R31. Never overwrite, never write outside. This is the one place for these rules.
  - In code, writing a document requires a `ConfirmedPlan` that only the confirmation step can
    build (typestate): a path that writes without confirmation does not compile. Originals are
    held in a read-only `Original` type that write functions do not accept.
  - Every file the tool writes is created with `OpenOptions::create_new(true)`: documents,
    reports, JSON files, menu items and temporary files. The OS refuses if the name exists, even
    if the file appeared after the plan. A cache file, the manifest and an index are created
    that way under a temporary name, and reach their own name only by the rename described
    below, also the first time. The lock file is the one exception to this bullet: it is
    opened with create-if-missing and never written (below).
  - When the name is taken: a document, report or JSON file takes the next free name (`(1)`,
    `(2)`...); a menu item is reported and left (R41). How this applies to registry keys and
    `.workflow` folders is still open (question "Before 5.1").
  - Only three kinds of file are ever replaced: the tool's own cache files (R47), its install
    manifest (R41), and the index of each of its folders (below). They are replaced in two
    steps. The new content is written with `create_new` under a temporary name in the same
    folder; then that file is renamed over the old one. How temporary names are formed, so that
    a leftover from a stopped run blocks no later run, is still open ("Before 1.7"). The tool
    never follows a symbolic link there. Nothing is ever written in place.
  - A file at one of these names that the tool did not make is never used or replaced, on a
    later run either. A command that reads or writes there stops with exit code 2 and names the
    folder and the reason (owner's decision, 2026-12-11, translated: "Exit 2, never a
    fallback"). A name that exists and is not a regular file stops it the same way; which
    non-regular files count is still open ("Before 1.7"). No run goes on with a list held in
    memory instead (owner's decision, 2026-12-11, translated: "Yes, exit 2"). What `uninstall`
    and `uninstall-menu` do with a foreign file, with a listed file whose hash differs, and
    with a symbolic link or a folder at the manifest path is still open ("Before 5.3").
  - The tool tells its own files by an index. Each folder that holds the cache or the
    manifest holds an index with the name and the hash of every file the tool writes there.
    The hash is SHA-256 (the author's detail). A file that is not in the index, or whose hash
    differs, is foreign (owner's decision, 2026-12-11, translated: "Hash in an index"). The
    index is updated after each file the tool writes there. When the index is missing, every
    file at one of the tool's names in that folder is foreign; a folder with none of them gets
    a new index, made by the exclusive rename below. The owner confirmed these details on
    2026-12-11, translated: "Yes, all three": one index per folder, the update after each
    file, and the index as a third kind of replaced file.
  - A file and the index reach their names by two separate renames, so a run can stop between
    them: Ctrl+C, a power loss or a full disk. Before the tool renames a file to its name, it
    writes the file's new hash into the index as pending. Then it renames the file, and then it
    marks the hash done. A later run accepts a file whose hash matches the recorded hash or the
    pending one, and completes the index. Any other file stays foreign: exit code 2, and the
    file stays untouched. The same holds at a first creation: the index, with the pending
    hash, reaches its name before the file does (owner's decision, 2026-12-11, translated:
    "Pending hash").
  - Two runs may write in the same folder at once: the context menu starts one process for
    each selected folder. Each of the tool's folders, the cache folder and the folder of the
    manifest, holds a lock file: empty, with a fixed name, the same on every system. Before
    anything else in that folder, each run opens the lock file, creating it if it is missing,
    and locks it: `flock` on macOS and Linux, `LockFileEx` on Windows. Whether a symbolic link
    at that name, also one that points nowhere, is refused with exit code 2, and the lock file
    opened without following links, is still open ("Before 1.7"). The system frees the
    lock if the process dies. The lock file is never written, truncated or replaced. It must
    be an empty regular file; otherwise the tool stops with exit code 2 and names the folder
    and the reason. The rule that a missing index makes every file foreign does not apply to
    it: the index is made later, under the lock, and lists the lock file, but a lock file the
    index does not list is never foreign. So two first runs at once simply queue, and a
    run stopped after the lock file exists but before the index does leaves a folder the next
    run goes on in. A run keeps the lock until it has written in that folder for the last time
    (the author's detail). A second run waits for the lock, with no time limit:
    - a run with no dialog, at the terminal or from a script (R30), says in the console that it
      is waiting;
    - from the context menu it shows a native dialog (R38): it waits for another SignSpector
      run on that folder. The dialog has a Cancel button, with the focus on Cancel. Cancel
      stops the run with exit code 2, like any declined dialog (R30). When the lock is free,
      the run goes on by itself.

    The owner decided this on 2026-12-11, translated: "Lock, the second waits", then "Lock
    file, everywhere", "Dialog with Cancel" and "Create-or-open, before everything". What a
    run that only reads, such as `--plan` (R19), does with a missing lock file, a pending
    hash and a run writing at the same time is still open ("Before 1.7").
  - Processes that run as the user are outside what the tool defends against. They can
    already write anything in the private folders, so an index they replace, with hashes that
    match the files beside it, is not detected. This is a known limit, with no test and no
    other mechanism (owner's decision, 2026-12-11, translated: "Known limit").
  - Cache files and the manifest live in the tool's own folders: the cache folder and the
    folder of the manifest (R42). On Windows both are under `%LOCALAPPDATA%`. The rule holds
    for each folder that holds the cache or the manifest, on every system: its owner must be
    the user who runs the tool, and no one else may write to it (on Windows, through its ACLs).
    Otherwise the tool stops with exit code 2 and names the folder and the reason. What happens
    when one of these folders, or a folder above it, is a symbolic link is still open ("Before
    1.7").
    - "No one else" leaves out the system's own accounts: root on macOS and Linux; SYSTEM,
      Administrators and TrustedInstaller on Windows. Any other user or group with write access
      stops the tool. So the ACLs a folder inherits by default under `%LOCALAPPDATA%` are
      accepted.
    - On Windows the owner may also be Administrators or SYSTEM: a process run as administrator
      makes folders owned by Administrators. Any other owner stops the tool.
    - A folder that others may only read, such as mode `0755`, is accepted. A folder the tool
      makes gets mode `0700` on macOS and Linux.

    No other user can then change a name between its check and the rename. The first creation
    of a cache file, of the manifest or of an index is an exclusive rename, which fails when the
    name exists: `RENAME_NOREPLACE` on Linux, `RENAME_EXCL` on macOS, `MoveFileEx` without
    `MOVEFILE_REPLACE_EXISTING` on Windows. When the name is taken, the tool stops with exit
    code 2 and names the folder and the reason; the file at the name stays as it was. When the
    file system does not support the exclusive rename, the tool stops the same way. It never
    falls back to a plain rename.

    The owner decided this on 2026-12-10: "Private folder + exclusive rename", and for
    Windows: "Owner = user, no one else has write access; otherwise exit 2". On 2026-12-11 the
    owner decided, translated: "Only writing counts", the same test on every system; "No,
    like root", for the system's own accounts on Windows; "Yes, when elevated", for the owner
    Administrators or SYSTEM; "Exit 2, never a fallback", for a taken name and a file system
    without the exclusive rename; "Hash in an index", for how the tool tells its own files;
    "Yes, exit 2", for a refused cache name; "Pending hash", for a run stopped between two
    renames; "Lock, the second waits", "Lock file, everywhere", "Dialog with Cancel" and
    "Create-or-open, before everything", for two runs at once.
  - A partly written file (error, disk full) is removed, only if the tool created it.
  - Before writing, each original is re-checked against the analysis (size, mtime, SHA-256). If
    the folder changed, the plan is rebuilt and confirmed again.
  - Every document must stay inside the selected folder its envelope was found in, after
    resolving `..` and symbolic links.
  - A selected folder that is a symbolic link is resolved once, at the start. The plan shows
    the real path, and everything the run writes for that folder, documents and reports, goes
    into the real folder. The owner decided this on 2026-12-10: "In the real target, shown in
    the plan".
  - Free disk space is checked before starting. Ctrl+C finishes the current file, stops, and the
    report records what was done.
- R32. Portable file names. Names taken from envelopes (and the `(n)` variants) must be
  valid on Windows, macOS and Linux at the same time, and on FAT32, exFAT and HFS+, whatever
  system the tool runs on (archives move between systems). HFS+ is the file system of older
  Macs and of many external disks:
  - the rules run in the order below. The owner decided some points on 2026-12-02. They are
    the `_` prefix, the extension and its 32 bytes, and `document`. They are also the reserved
    names, the forbidden characters, the count of `_` for invalid UTF-8 and the place of
    `(n)`. On 2026-12-07 the owner decided the bidirectional controls, the letter case of
    reserved names and the limit of HFS+, with NFC after the uppercase in step 5 and standard
    NFD in step 6. The same day the owner confirmed the details the author had added, listed
    after the steps:
    1. each forbidden character becomes `_`: `/` `\` `:` `*` `?` `"` `<` `>` `|`, NUL and the
       control characters U+0000–U+001F and U+007F. `a:b.pdf` gives `a_b.pdf`. Invalid UTF-8
       becomes `_` too, one `_` for each invalid part as Rust's `String::from_utf8_lossy`
       counts them. The bytes `FF FE` are two parts and give `__`; `E2 82` is one part and
       gives `_`. On Windows a name is UTF-16. Each unpaired surrogate gives one `_`, one for
       each U+FFFD that `OsStr::to_string_lossy` gives. On other systems the same surrogate
       written as bytes (`ED A0 80`) is invalid UTF-8 and gives `___`. A valid U+FFFD in a
       name stays. The bidirectional controls become `_` too, one `_` for each. They are
       U+202A–U+202E and U+2066–U+2069, and they can disguise an extension in a file manager.
       Other format characters stay. The name is then stored in Unicode NFC;
    2. leading spaces, and trailing dots and spaces, are removed. A space, in every step of
       R32, is U+0020 only;
    3. a name left empty becomes `document`, fixed and in English on every system. `.` and
       `..` give `document`, and so does `. ` (what `. .p7m` leaves);
    4. a leading `-` or `.` gets a `_` before it. Shell commands take a leading `-` as an
       option, and macOS and Linux hide a name with a leading `.`. `-draft.pdf` gives
       `_-draft.pdf`, and `.hidden.pdf` gives `_.hidden.pdf`. The rest of the name is kept.
       A name that is only an extension keeps it. `.pdf`, left from `.pdf.p7m`, gives
       `_.pdf`, which still opens as a PDF. `.gitignore` gives `_.gitignore`;
    5. a reserved Windows name gets a `_` before it: `CON`, `PRN`, `AUX`, `NUL`, `CONIN$`,
       `CONOUT$`, `COM0`–`COM9`, `LPT0`–`LPT9`, in any case, also with the superscript digits
       `¹²³`. A name is judged by the part before its first dot, without its trailing spaces.
       A name with no dot is judged whole. `CON.pdf` gives `_CON.pdf`, `NUL.tar.gz` gives
       `_NUL.tar.gz`, and `CON .pdf` gives `_CON .pdf`. "In any case" means Unicode case,
       not ASCII only: the part is compared in Unicode uppercase, and `İ` (U+0130) counts as
       `I`. The dotless `ı` (U+0131) becomes `I` in uppercase, so `CONıN$` is reserved. `İ`
       stays `İ` in uppercase, and counts as `I`, so `CONİN$` is reserved too. NFC runs again
       after the uppercase (owner's decision, 2026-12-07: "Yes, NFC again"). So `coni`, U+0307
       and `n$` is reserved: its uppercase is `CONI`, U+0307 and `N$`, which NFC makes
       `CONİN$`;
    6. the name is cut to at most 255 UTF-8 bytes and 255 UTF-16 units, without breaking a
       character. A name within 255 bytes always has at most 255 units. HFS+ stores a name
       decomposed, in a variant of NFD, and its limit is 255 UTF-16 units of that form. So
       the name also has at most 255 UTF-16 units in NFD. `ǖ` (U+01D6) 127 times is 254 bytes
       in NFC and 381 units in NFD: it is cut to `ǖ` 85 times, 255 units in NFD. The
       extension is kept whole, and the part before it, the stem, is cut at its end until the
       name fits every limit. Here the extension is the part from the last dot on. It counts
       only when it has at most 32 UTF-8 bytes after its dot. A longer one is cut with the
       stem: `.` or `a.` followed by 300 letters is cut to the limit. The form counted is the
       standard NFD of Unicode, not the variant HFS+ stores (owner's decision, 2026-12-07:
       "Standard NFD"). On a name in NFC, NFD never has fewer units than that variant. For a
       few characters it has more, such as `↚` (U+219A), which HFS+ does not decompose. A
       name with them is cut more than HFS+ needs;
    7. after a cut, steps 2, 5 and 6 run again. A cut can leave a trailing dot or space, or a
       reserved name: `CON`, 300 spaces and `x` gives `_CON`.

    A name with its `_` no longer starts with `-` or `.`. It is not reserved either. So no
    name gets a second `_` before it.

    The author added eight details. The owner confirmed all eight on 2026-12-07:
    - the order of the steps, and step 7;
    - leading spaces, and trailing dots and spaces, are removed, not replaced by `_`;
    - one `_` for each unpaired surrogate on Windows;
    - NFC after the replacement and before the cut;
    - the extension from the last dot on, and the cut at the end of the stem;
    - a space is U+0020 only;
    - a valid U+FFFD stays;
    - `document` is never translated;
  - the `(n)` of R17 goes before the extension of step 6: `_.pdf` gives `_ (1).pdf`, and
    `_NUL.tar.gz` gives `_NUL.tar (1).gz`. A name with no such extension gets it at the end:
    `x` gives `x (1)`. A variant may pass the limits of step 6. Then the part before the
    ` (n)` is cut at its end, without breaking a character. The ` (n)` and the extension are
    kept whole. `x` 251 times and `.pdf` (255 bytes) gives `x` 247 times and ` (1).pdf`. The
    cut falls at the end: `a`, `x` 250 times and `.pdf` gives `a`, `x` 246 times and
    ` (1).pdf`. The owner confirmed this cut on 2026-12-07 ("Yes, cut at the end"). The name a
    variant comes from counts as taken, so a variant never equals it: `x` 247 times and
    ` (1).pdf` gives `x` 247 times and ` (2).pdf`;
  - collisions are checked case-insensitively and normalization-insensitively (NTFS and the
    APFS default are case-insensitive; APFS treats NFC and NFD as the same name), so two
    documents never compete for names that the file system sees as equal;
  - the original name, when changed, is shown in the report.
- R33. Undo. The report written by an extraction records every document written, with its
  SHA-256 (R16, R20). `signspector undo <report>` removes only files written by SignSpector
  whose content still matches that hash. Changed or missing files are listed and left alone;
  originals are never touched. It shows what it would remove and removes it after a yes/no
  question (R30); never from a script. On a report that records no document it removes
  nothing and says so.
- R34. Proof by tests. A shared test helper snapshots the whole folder (paths and SHA-256)
  before and after every end-to-end test: originals identical, nothing changed but the
  confirmed plan.
  - Writing and undo (R29, R31, R32, R33): at the count of documents (R29), an empty answer,
    `y`, `n` or a wrong number writes nothing. At the `undo` question, an empty answer or `n`
    removes nothing. Also tested:
    - a file appearing between plan and write;
    - names with `..`, reserved names, forbidden characters, NFC/NFD and case collisions,
      over-long names;
    - an envelope named `.pdf.p7m`, and one whose name starts with `-` (owner's decision,
      2026-12-07). The other cases of R32 are unit tests of roadmap steps 1.1 and 1.2;
    - a symbolic link pointing outside;
    - disk full (simulated);
    - `undo` with a modified file, and `undo` on a report that records no document.
  - Risky run at the terminal (R28, R30): an empty answer, `y`, `n` or a wrong number starts
    no analysis. The question is not asked again, and the run ends with exit code 2.
  - Typed numbers (R30): the right number confirms also with spaces before and after it, or
    with leading zeros. A number with a separator (`12.345`, `12,345`, `12 345`) does not
    confirm. An extraction declined at the interactive end of a `check` run keeps the check's
    exit code, 0 or 1; any other declined run ends with exit code 2, in a dialog too.
    `--report-lang` with a code that has no translation ends with exit code 2.
  - Scripts (R30): every changing command, `check` and `extract --plan` in a risky run, and
    `--interactive` without a desktop are refused with exit 2. `check` in an ordinary run,
    `check --plan` in any run, `extract --plan` in an ordinary run and `--plan` of `undo`, the
    menus and `uninstall` run without a question. Output redirected counts as a script.
    `--interactive` with a terminal keeps the questions in the terminal.
  - `--plan` (R19): it writes nothing, not even the report or the cache, and downloads nothing;
    `extract --plan` names the lists a real run would download.
  - What `check` writes (R16): only its report is added to the folder, and nothing with
    `--no-report`. An existing report or JSON file, also one named with `--report` or `--json`,
    is not replaced: the new one gets the next free name.
  - Extraction reports (R16, R20, R33): at the interactive end of run, documents are written
    only through R29: any answer other than the right number writes none (R30), and declining
    writes none. An extraction there writes a second report, and with `--json` a second JSON
    file, without touching the first. `undo` on the second report removes the documents.
    `extract --no-report`, with and without `--json f`, follows the open question on it
    ("Before 4.4"): either it writes the extraction report (and `f`), or it is refused with
    exit 2 and writes nothing.
  - Cache and manifest (R31, R47): end-to-end tests point the cache to a temporary folder,
    never the user's real one. A file in the cache folder under a name the tool does not derive
    is never replaced. A symbolic link, a folder or another non-regular file at one of the
    tool's own names (cache, manifest or index) is never followed: it stops the run with exit
    code 2. Which other non-regular files count is tested with the answer to "Before 1.7". A CA
    whose name holds `../` or a separator gives a cache file named only by the hash, inside the
    folder. A cache folder or a folder of the manifest that belongs to another user, or that
    other users may write to, stops the run with exit code 2 and names the folder and the
    reason. One that others may only read is accepted, and so are, on Windows, the ACLs a
    folder inherits by default and a folder owned by Administrators or by SYSTEM. If CI cannot
    make a folder owned by SYSTEM, the PR says so, and that case is checked by hand on the
    Windows PC (the author's detail). A foreign file that appears at a cache, manifest or index
    name before its first creation stops the run with exit code 2 and stays as it was; so does
    a file system without the exclusive rename (R31). On a later run of a command that reads
    or writes there, a file at one of the tool's names that is not in the index, and one whose
    hash differs from the index, each stop the run with exit code 2 and stay untouched; so
    does such a file when the index is missing. The tests for `uninstall` and `uninstall-menu`
    come with the answer to "Before 5.3". An index replaced by a process that runs as the user
    is a known limit of R31, with no test.
  - Interrupted writes and two runs at once (R31): a run stopped at each step of a replace, after
    the pending hash is written, after the file is renamed, and before the hash is marked done,
    leaves a folder the next run accepts, and that run completes the index. So does a first creation
    stopped at each step. A file whose hash is neither the recorded nor the pending one still stops
    the run with exit code 2 and stays untouched. The lock file is opened with create-if-missing and
    locked before anything else; it is never written or truncated, and `uninstall` removes it. Two
    first runs at once on a new folder: the second waits, then goes on. A run stopped after the lock
    file exists but before the index does: the next run goes on and makes the index. After the first
    run in a folder the index lists the lock file; a lock file the index does not list is still
    accepted. A file at the lock file's name that is not empty, or not a regular file, stops the run
    with exit code 2. A symbolic link at that name, also one that points nowhere, and the other
    non-regular files that count there, are tested with the answer to "Before 1.7". A leftover
    temporary file of a stopped run is tested with the same answer. A second run on the same folder
    waits for the lock, says in the console that it is waiting, at the terminal and from a script
    (R30), and goes on once the first run ends. A lock whose holder is killed is freed, and the
    waiting run goes on. From the context menu, the waiting run shows the dialog of R31 with the
    focus on Cancel; Cancel ends it with exit code 2, and with no answer it goes on by itself when
    the lock is free (step 5.2).
  - Snapshots of the cache folder and the folder of the manifest around `install-menu`,
    `uninstall-menu` and a list refresh show that only the manifest, the cache files and the
    indexes changed, and the lock file, created empty by the first run in a folder and never
    changed after. The cases of `--plan` with the lock and the index come with the answer to
    "Before 1.7".
  - Menu items (R41): `install-menu` run twice changes nothing. A foreign item with the same name
    is reported, left, never enters the manifest, and `uninstall` does not remove it. After a
    lost manifest, our marked items are recognised.
  - Counting (R19, R28): the summary shows both counts in each row and in the totals, and the
    reason for a risky run; the dialog shows the reason. More than 10,000 files of any kind
    (subfolders included) is risky even with few envelopes, and the number typed is the files to
    process: exactly 10,000 is not risky, 10,001 is, also as a total over several folders. Files
    in hidden folders, behind symbolic links met during the walk or in unreadable folders are not
    counted; a selected folder that is a symbolic link is resolved and counted; overlaps count
    once. A selected folder whose name starts with `.`, one inside a hidden folder, `check .`
    and `check ..` are analysed (R2). For a selected symbolic link, the plan shows the real
    path, and the report goes into the real folder (R31).
  - Several folders (R19, R28): the total is typed. One sensitive folder makes the whole run
    risky. All folders empty stop the run. Overlaps (also by letter case, symbolic link,
    trailing slash) are counted once. There is one report per selected folder that is not inside
    another. Each kind of sensitive folder makes the run risky, selected directly or through a
    symbolic link (owner's decision, 2026-11-24).
  - Time (R9): a back-dated signing-time attribute changes no verdict; without a time stamp the
    report says "claimed, not proved".
  - Yes/no questions (R30): Enter alone and `n` cancel, `y` on a pipe is refused, a number is
    not a yes.
  - Dialogs (R30, R38):
    - when a number is required, only the right one confirms;
    - a wrong number does not confirm;
    - yes/no dialogs default to Cancel;
    - in every dialog the focus starts on Cancel;
    - Enter alone and closing the window cancel;
    - every selected folder with its count, the total and the operation are shown;
    - a fake dialog helper placed first in `PATH` is not used;
    - a folder name with quotes or script code is shown as text, never run.

  How are confirmed runs tested without a bypass? The public confirmation has two constructors
  only, terminal and dialog, which take no input source: they open the terminal or the dialog
  themselves and check `IsTerminal` inside. The core that turns answers into a `ConfirmedPlan`
  is `pub(crate)`. The test answer source is a `#[cfg(test)]` item that calls it, so it exists
  only in the library's own unit tests (`tests/*.rs` cannot see it), and the compiler enforces
  R31. Cases that need confirmed writes (a file appearing between plan and write, disk full)
  are library unit tests or pseudo-terminal tests; the folder-snapshot helper serves both. The
  executable is tested end to end under a pseudo-terminal (Unix pty, Windows ConPTY) and for
  its refusals. The pty crate is `portable-pty` (MIT), a dev-dependency that covers both, and
  `deny.toml` must accept it. That crate is the author's detail: the author proposed it to the
  owner on 2026-12-10, and the owner raised no objection. The dialogs are tested through the OS
  accessibility interface where it can be driven, by hand otherwise (R39). There is no
  environment variable, hidden option or build flag that confirms.

### Which trusted lists does it use?
Signatures may come from any country on the EU List of Trusted Lists (LOTL,
`https://ec.europa.eu/tools/lotl/eu-lotl.xml`, signed by the European Commission): Italy,
Romania, France and the others. The LOTL points to each national trusted list and names the
certificates that sign it. Checked on 2026-11-22: LOTL no. 398, 43 pointers (EU-27, Iceland,
Liechtenstein, Norway, United Kingdom).

- R44. Chain of trust. The executable embeds the LOTL and the Commission's LOTL signing
  certificates (published in the Official Journal of the EU).
  - The LOTL is used only if it verifies against the embedded Commission certificates.
  - A national list is used only if its XAdES signature verifies against the certificates the
    LOTL names for that country. Italy is one country among the others.
  - The repository stores no trusted list. The release build downloads the current LOTL and the
    Italian list and embeds them, so the tool works offline out of the box. The tool refreshes
    them into its cache only when the `NextUpdate` of the embedded or cached copy has passed
    (R47), so a first run offline works with the embedded lists and no network call is made
    without need.
  - XAdES needs XML canonicalisation (exclusive C14N) and XML signature verification. No mature
    pure-Rust library exists, so we write it here, test first, as carefully as the BER reader.
- R45. Automatic choice. The analysis collects the country of every certifier found in the files
  (`C=` of the issuing CA) and loads only those lists: from the embedded copy or the cache,
  refreshed as R47 says; a list in neither is downloaded. The write plan (R29) and the report name
  them, for example "signatures from 3 countries: Italy, Romania, France; lists: Italy and France up
  to date, Romania downloaded now". The LOTL writes `EL` for Greece and `UK` for the United Kingdom,
  where certificates carry `GR` and `GB`: a fixed table of these two entries maps one to the other
  (owner's decision, 2026-12-11, translated: "Fixed map EL=GR, UK=GB").
- R46. Settable. `--trust-lists auto` (default), `all` or `it,ro,fr`; `el` and `gr`, `uk` and `gb`
  are both accepted (R45). `--trust-list <file>` loads a list by hand. `--offline` uses only the
  embedded copies and the cache. A missing list is reported as such ("list of Romania not
  available offline"), never as an invalid signature.
- R47. Cache. This is the one place for the cache rules.
  - Lists, and the CRLs of R49, are cached in the SignSpector cache folder. A list is refreshed
    only when the `NextUpdate` of its embedded or cached copy has passed (owner's decision,
    2026-12-11, translated: "NextUpdate passed"). Between an embedded and a cached list that
    verifies (R44), the higher sequence number wins; on a tie the cached one wins (owner's
    decision, 2026-12-11, translated: "Higher number wins"). The owner answered for the LOTL;
    applying the rule to every embedded list, the Italian one too, is the author's detail. A
    downloaded list over 50 MB, or slower than 60 seconds, is dropped with a warning, and the
    cached or embedded list is used (owner's decision, 2026-12-11, translated: "50 MB and 60 s
    per file"). Removing the cache is R40.
  - The cache folder is the operating system's standard one (R42); no option moves it. Tests move
    it only through the system's own variables (`HOME`, `XDG_CACHE_HOME`; Windows: question
    "Before 3.5", open).
  - The tool uses only names it derives itself: one fixed name per list, and for a CRL the
    SHA-256 of its CA certificate (partitioned CRLs: question "Before 3.9"). A name is never text
    taken from the input. A national list is named by its territory code from the LOTL, which
    is accepted only if it is exactly two ASCII letters; a list with any other code is skipped
    with a warning (owner's decision, 2026-12-11, translated: "Two letters, valid").
  - It never uses or replaces a file in that folder that the tool did not make: the index of
    R31 tells them apart. A cache file is replaced only as R31 says: a new file, its pending
    hash in the index, a rename, no symbolic link.
- R48. Verdicts. Qualified status is checked at the reference time (R9) using the service
  history in the list: a service withdrawn later still validates an earlier signature. A
  certifier on no list is reported as "not on a European trusted list", distinct from "invalid
  signature". Any country listed in the official LOTL is accepted, the United Kingdom included.
  The report names every list used (country, sequence number, issue date).
- R49. Revocation without a query per signature. Network traffic grows with the number of
  certificates, never with the number of files. There is one result per certificate: the same
  certificate in a thousand files is checked once. A CRL is fetched at most once per CA per
  run (partitioned CRLs: question "Before 3.9").
  - The reference time is the proved time of R9 (a time stamp), otherwise the time of the
    check.
  - Revocation data inside the signature (CAdES -LT/-LTA) is used only if its own signature
    verifies against the issuing CA or an authorised OCSP responder, and it was issued after
    the reference time. Otherwise it is ignored and the CA's CRL is used.
  - The CA's CRL is fetched only once the chain reaches a CA of a trusted list. It comes
    from its distribution point, `http` or `https` only (redirects too), with limits on size and
    time. Its signature and issuer are verified before it is used or cached. It answers when it
    was issued after the reference time. When the reference time is the time of the check, a
    CRL inside its validity (`thisUpdate` <= now < `nextUpdate`) answers. It is cached until its
    `nextUpdate` (R47). OCSP is used only when the CA publishes no CRL.
  - The verdicts are:
    - "not revoked";
    - "revoked on <date>", before a proved reference time (a time stamp): invalid;
    - "revoked on <date>", after the time stamp: valid when signed, and the report shows the
      revocation date;
    - revoked, but the signature has no time stamp: "cannot be determined: no proof the
      signature is older than the revocation" (as ETSI EN 319 102-1), never "invalid";
    - "cannot be determined" also when the certificate has expired and the CRL no longer lists
      expired certificates (a CRL answers for an expired certificate only if issued before its
      `notAfter` or marked ExpiredCertsOnCRL), and for a suspension (`certificateHold`) that a
      later CRL no longer shows;
    - "revocation not checked": no network, or no CRL fresh enough could be fetched.

    None of the last three is "invalid signature". `--offline` uses a cached CRL that still
    answers, otherwise "revocation not checked".

### Who must be able to use it, and how?
Legal frame (Italy and EU): Legge 4/2004 ("Legge Stanca", as amended by D.Lgs. 106/2018) and
the AgID guidelines on the accessibility of IT tools. They refer to the harmonised standard
EN 301 549 (ch. 11 software, ch. 12 documentation and support, ch. 9 web content = WCAG).
The European Accessibility Act (Directive 2019/882, D.Lgs. 82/2022) probably does not cover
this tool, but meeting EN 301 549 covers it too. Targets: EN 301 549 for the program and
WCAG 2.2 level AA for the HTML report and the user guide. Whoever deploys the tool in a
public administration checks the applicable obligations (for example an accessibility
statement).

- R35. Console.
  - Information is never conveyed by colour or symbols alone. Every status is a word ("OK",
    "Warning", "Error" in the user's language); colours only reinforce it, with sufficient
    contrast on both light and dark terminals, never red/green as the only difference. Colours
    are off with `NO_COLOR`, `--no-color`, or when output is not a terminal.
  - No box drawing, ASCII art or tables made of spaces for essential information: linear text,
    one fact per line, read well by NVDA, JAWS, Narrator, VoiceOver and Orca.
  - Progress does not flood screen readers: no spinners, no rewriting the same line many times
    a second. `--plain` (also `SIGNSPECTOR_PLAIN=1`) gives line-by-line output with a progress
    line at most every few seconds and a final summary.
  - Prompts: the full question on one line, with the possible answers and the default spelled
    out in words; keyboard only; no time limits on any prompt.
  - Messages in plain language. Every error says what happened, which file, and what the user
    can do.
- R36. HTML report (WCAG 2.2 AA).
  - `lang` set to the report language; a meaningful `<title>`; landmarks (`header`, `main`,
    `nav`) and a "skip to content" link; headings in order, no level skipped.
  - Real tables with `<caption>` and `<th scope>`. Status is shown as text (with an optional
    icon that has a text alternative), never by colour alone.
  - Contrast at least 4.5:1 for text and 3:1 for UI parts and icons, in light and dark mode
    (`prefers-color-scheme`); `prefers-reduced-motion` is respected.
  - Works at 200% zoom and reflows at 320 CSS px width without horizontal scrolling (except
    data tables, which scroll on their own).
  - Fully keyboard operable (`<details>` and `<summary>` for expandable parts), visible focus,
    no keyboard traps; works without JavaScript; descriptive link texts; prints readably.
- R37. Documentation and help (EN 301 549 ch. 12): `--help` and the user guide are plain text
  or HTML (no scanned or untagged PDF), translated, and include a section on the accessibility
  features (`--plain`, `--no-color`, keyboard use, screen readers).
- R38. Context menu and dialogs: only native OS menus and native dialogs, which inherit the
  OS accessibility (screen readers, keyboard), with clear labels in the user's language. The
  dialogs ask the confirmations of R30 for runs started from the context menu, and show the
  wait of a run for the lock of a folder, with Cancel (R31). No custom-drawn
  GUI, no PowerShell. Helper programs that show a dialog are run from fixed system paths
  (`/usr/bin/osascript`, `/usr/bin/zenity`...), never found through `PATH`. Folder names reach
  them as arguments, never spliced into script source or markup.
- R39. Verification. Automated: unit tests on the HTML structure (lang, headings, table
  headers, no colour-only status), an accessibility checker on sample reports in CI (for
  example `axe-core` or `pa11y`), and console tests with `NO_COLOR` and `--plain`. Manual
  before each release: NVDA on Windows, VoiceOver on macOS, Orca on Linux, keyboard only, 200%
  zoom, Windows high contrast. Results are recorded in `docs/accessibility.md`.

### How is it uninstalled?
- R40. `signspector uninstall` removes everything SignSpector added to the system, and only
  that: context menu entries, the Windows "Installed apps" entry (R42), the trust-list and CRL
  cache, the install manifest (R41), and the index and the lock file of each of the tool's
  folders (R31). In those folders it removes only the files the index lists, the index, the
  lock file and the tool's own temporary files, known by the tool's own naming pattern (how
  temporary files are named is still open: "Before 1.7"). Any other file there is listed and
  left, and a folder that is not empty then stays (owner's decision, 2026-12-11, translated:
  "Leave and list the foreign ones"). Whether `uninstall` then goes on or stops with exit
  code 2, as R31 makes the other commands do, and what it does with a listed file whose hash
  differs or with a symbolic link or a folder at the manifest path, is still open ("Before
  5.3"). SignSpector saves no preferences and keeps no log
  files; the record of written documents is in the report (R33). As every command that changes
  something (R19), it shows the exact list of what it would remove and removes it after a
  yes/no question; never from a script (R30); accessible like the rest (R35).
- R41. Only what we installed.
  - `install-menu` records every item it creates (path or registry key, plus a hash of the
    content) in a manifest in the folder of the manifest (R31, R42). `uninstall` removes only
    manifest items that still match; it reports changed or foreign items and leaves them.
  - If the manifest is lost, our items are recognised by an explicit SignSpector marker, never
    by guessing.
  - Each item is created as R31 says (registry keys and `.workflow` folders: still open,
    question "Before 5.1"). An item is foreign when it is not in the manifest and
    has no SignSpector marker. When a foreign item has the same name, `install-menu` reports it
    and leaves it, and it never enters the manifest, so `uninstall` never removes it (owner's
    decision, 2026-11-23).
  - An item of ours that already exists (in the manifest, or marked after a lost manifest) is
    left as it is if unchanged, and reported if changed.
    Running `install-menu` twice is harmless.
  - `install-menu` and `uninstall-menu` are the only commands that replace the manifest (R31);
    `uninstall` removes it (R40).
- R42. Per platform.
  - Windows: per-user, no admin. Registry keys under `HKCU`, plus an uninstall entry in
    `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\SignSpector`, so the user finds
    it in Settings -> Apps. Its `UninstallString` runs
    `signspector.exe uninstall --interactive`, which shows the list in a native dialog (R30). A
    running `.exe` cannot delete itself: the tool says where it is so the user can delete it
    (no PowerShell, no scheduled tricks). The cache and the manifest are in folders under
    `%LOCALAPPDATA%` (R31); their exact names are question "Before 3.5".
  - macOS: Quick Actions in `~/Library/Services`, the cache in `~/Library/Caches/SignSpector`,
    the manifest in `~/Library/Application Support/SignSpector`.
  - Linux: Nautilus script, Dolphin service menu, the cache in `~/.cache/signspector`, the
    manifest in `~/.config/signspector`. `.deb` and `.rpm` remove only system files they
    installed; the per-user items are removed by `signspector uninstall` (the package's removal
    message says so).
- R43. User data is never removed: originals, extracted documents and reports stay. A file in
  the tool's folders that the tool did not write stays too (R40); what else `uninstall` does
  then is still open ("Before 5.3"). At the end the tool lists what it left in place on
  purpose, those files and folders included, and where the executable is.

## How is the code organised?

A library crate with one module per concern; the executable only parses arguments and prints.
This is a proposal.

| Module | Role | Candidate crates |
|---|---|---|
| `names` | portable file names, collision keys, free names (R32, R17) | `unicode-normalization` |
| `i18n` | translation layer, language choice (R27) | Fluent (`.ftl`); crates picked in 1.4 |
| `confirm` | counts, questions, answers (typed count or yes/no), `ConfirmedPlan` (R28–R30) | `std::io::IsTerminal` |
| `ber` | BER/DER reader, indefinite lengths, own code (RustCrypto `der` is DER-only) | none |
| `cms` | SignedData, signer infos, attributes, countersignatures | `ber` |
| `tsp` | RFC 3161 tokens and `.tsr`, RFC 5544 `.tsd`, `.m7m` | `cms` |
| `pdf` | signatures inside a PDF found and counted, not verified (R50) | to decide (2.4) |
| `crypto` | digests and signature checks | `sha1`, `sha2`, `rsa`, `p256`, `p384`, `p521`, `ecdsa` |
| `x509` | certificates, names, extensions, chain building, revocation (R49) | `x509-parser` |
| `xmldsig` | exclusive C14N, XML signature verification (R44) | `roxmltree`, own code |
| `tsl` | LOTL and national lists: embedded copies, choice by country, refresh, cache (R44–R48) | `roxmltree`, `flate2`, `ureq` + rustls (macOS, Linux), WinHTTP (Windows), `directories` |
| `scan` | folder walk, per-file pipeline, parallelism | `std::thread::scope` |
| `extract` | safe writer, record of written documents in the report, `undo` (R31, R33), content type (R18) | `zip` |
| `report` | console, HTML, JSON | `serde_json`, `anstream` |
| `menu` | context-menu install, manifest, `uninstall` (R21, R40–R43) | `winreg` (Windows) |
| `main.rs` | arguments, help | `clap` |

The order of work is in `roadmap.md`: safety-critical, pure parts first.

## Which test data do we use?

- Synthetic fixtures in `tests/fixtures/`, generated by a script (Homebrew `openssl@3`:
  `openssl cms -sign`, `openssl ts`): RSA and ECDSA P-256 signatures and a time-stamp token.
  Rust test helpers make what the script does not: BER indefinite lengths, nested envelopes,
  `.tsd`, base64, RSA-PSS, countersignatures, tampered content, expired and untrusted
  certificates, a fake TSL listing the test CA.
- Not-yet-valid certificates: a signer's certificate whose validity starts after the time of
  the signature or of the check (owner's decision, 2026-12-08). The Rust test helpers make them
  at test time, with fixed dates, so no fixture expires or becomes valid with the calendar
  (owner's decision, 2026-12-11, translated: "Rust test helpers").
- A time-stamp response (`.tsr`, a `TimeStampResp`) for step 3.7. Who makes it is open: see
  "Before 3.7".
- Fuzzing of the `ber` and `cms` readers (`cargo fuzz`, needs nightly) once they exist: no
  input may panic or hang.
- Real documents stay on the Windows PC (`tests/corpus/`, git-ignored, personal data). They are
  used to check results by hand and, if useful, against the old tool's output.

## How do I build it on the Mac?

```sh
cargo build --release                                       # macOS, this machine
cargo build --release --target x86_64-apple-darwin          # macOS Intel
lipo -create -output dist/macos/signspector \
  target/aarch64-apple-darwin/release/signspector target/x86_64-apple-darwin/release/signspector
cargo build --release --target x86_64-pc-windows-gnu       # Windows (mingw-w64)
cargo zigbuild --release --target x86_64-unknown-linux-musl # Linux, static
x86_64-w64-mingw32-objdump -p target/x86_64-pc-windows-gnu/release/signspector.exe | grep 'DLL Name'
```

The Windows executable must import only system DLLs (checked: `KERNEL32`, `ntdll`,
`api-ms-win-*`). First milestone on the company PC: run the placeholder `.exe` from `cmd` to
confirm that antivirus, SmartScreen and AppLocker accept a mingw-built executable.

## Which exceptions are recorded?

- `ring` (C and assembly) is accepted as the crypto provider of rustls for the list refresh,
  the one exception to "pure Rust" (owner's decision, 2026-12-11, translated: "Yes, exception
  for ring"). Step 3.5 adds it as a dependency. `deny.toml` does not ban it; its comment
  there records the reason.
- Until the translation layer exists (roadmap 1.4), the placeholder message in `src/main.rs` is
  the only hard-coded user-facing text; it goes away with 1.4.

## What do we evaluate for version 2?

Version 2 is `2.0.0` (R26), after `1.0.0` (roadmap, phase 7). It verifies the CMS signatures
inside a PDF that R50 only reports. It also evaluates the formats and cases below, which no
requirement covers yet. Each item needs a requirement before any work starts.

The owner decided on 2026-11-25 to evaluate them for version 2. On 2026-11-26 the owner decided
that version 2 is `2.0.0`, and added signed PDF files on their own to the list.

R1a finds files by extension only, so a signed file with another extension is not seen at all.
Signatures inside a PDF found in an envelope are at least reported (R50). Signatures inside
other documents found in an envelope are not reported. Whether `2.0.0` reports them is part of
the evaluation.

- PEC messages and other S/MIME e-mail (`.eml`): the provider signs every message and every
  receipt (`postacert.eml`, `daticert.xml`).
- XAdES, signed XML: an electronic invoice signed inside the `.xml`. As `.xml.p7m` it is already
  an envelope (R1a). The XAdES code of the trusted lists (R44) could be reused.
- ASiC containers (`.asice`, `.sce`, `.asics`, `.scs`, and `.bdoc`, `.edoc`): a ZIP that holds
  CAdES or XAdES signatures.
- Office and ODF documents with signatures inside (`.docx`, `.xlsx`, `.odt`).
- Qualified electronic seals: the same formats, with a certificate issued to a legal person.
  R9 and R48 do not yet tell a seal from a signature.
- Ed25519 and SHA-3, allowed by the ETSI standards but not listed in R8. Brainpool curves are
  already a question below, "Before 3.1". Stand-alone time-stamp responses (`.tsr`) are not on
  this list: the owner made them an input of `1.0.0` on 2026-12-10 (R5).
- PDF signatures outside PAdES: the sub-filter `adbe.x509.rsa_sha1`. Roadmap step 7.1
  evaluates it. `2.0.0` verifies the other sub-filters (R50): `ETSI.CAdES.detached` of the PAdES
  baseline profiles, and `adbe.pkcs7.detached` and `adbe.pkcs7.sha1` of its CMS-based profile.
- Evidence records for long-term archives (RFC 4998, `.ers`).
- Signed PDF files on their own, not inside an envelope. R1a does not see them, so their
  signatures are neither verified nor reported. Roadmap step 7.1 evaluates them with PAdES.

## What is still open?

The owner closed requirement changes in roadmap step 0.4 on 2026-11-23. Decisions on
requirements taken after that date are listed in the same step, each with its date. Each
question below is answered before the roadmap step named in its heading; that step points back
here.

### Before 1.7 (the index, the lock and the temporary files)
- R31 makes every run open or create the lock file of a folder and complete an interrupted
  index, but `--plan` writes nothing (R19), also in `uninstall --plan` and `install-menu
  --plan` in the folder of the manifest. What does a run that only reads do with a missing
  lock file, with a pending hash in the index, and with a run that writes in the same folder at
  the same time? Recorded on 2026-12-11 under the owner's rule for the night.
- How are temporary files named (R31), so that a leftover from an interrupted refresh, or from
  an interrupted update of an index, does not block every later run? Is a temporary name one
  the tool derives (R47)? The pending hash of R31 settles only what a stop between two renames
  leaves at the names themselves, not the temporary files. `uninstall` (R40) and step 3.5 use
  the same answer. Moved here from "Before 3.5" on 2026-12-12 under the owner's rule for the
  night, because step 1.7 writes the temporary files.
- What if the cache folder or the folder of the manifest, or a folder above one of them, is a
  symbolic link (redirected profiles on company PCs)? Moved here from "Before 3.5" on
  2026-12-12 under the owner's rule for the night, and widened to the folder of the manifest,
  because step 1.7 checks the owner and the writers of both folders (R31).
- Which non-regular files count as "not a regular file" at a cache, manifest, index or lock
  file name: a FIFO, a socket, a device, a Windows junction or reparse point? Moved here from
  "Before 3.5" on 2026-12-12 under the owner's rule for the night, because step 1.7 makes the
  check.
- R31 opens the lock file with create-if-missing. A symbolic link at its name, also one that
  points nowhere, would be followed, and the open could create a file outside the folder. Is a
  symbolic link at the lock file's name refused with exit code 2, and the lock file opened
  without following links (`O_NOFOLLOW` on macOS and Linux, `FILE_FLAG_OPEN_REPARSE_POINT` on
  Windows)? Recorded on 2026-12-12 under the owner's rule for the night.

### Before 2.4 (signatures inside a PDF)
- How is a PDF signature found: by reading the form fields of the PDF, or by a search for
  signature dictionaries in its bytes? With which crate, or with own code? Which misses and
  false alarms are acceptable (R50)?
- Which exit code (R13) does a run give when a PDF holds signatures that were not verified?
  Which one when the PDF inside a valid envelope is malformed?
- Does R50 also cover the file that a detached `.p7s` signs (R6)?
- Does R50 count every signature found in the PDF, whatever its kind? Does that include document
  time stamps, certification signatures and every `adbe.*` sub-filter?
- How are the synthetic PDFs for the tests made, signed and negative (roadmap 2.4)? The
  fixture script of roadmap 0.3 uses `openssl`, which cannot sign a PDF. Does a Rust test
  helper make them, as for the other cases the script does not make ("Which test data do
  we use?")?

### Before 3.1 (crypto)
- Brainpool curves: are they needed by the real files? The owner chose, on 2026-12-11,
  translated: "Check on the corpus". A run on the Windows PC over `tests/corpus/` counts the
  curves the real files use, and reports the counts only, no data. The question stays open
  until that run.

### Before 3.2 (certificates)
- R9 makes a certificate expired at the time of the check, with no time stamp proving an
  earlier time, a warning. Which exit code does a run with that warning give (R13)? Recorded on
  2026-12-11 under the owner's rule for the night.

### Before 3.5 (lists, download, cache)
- On Windows the list refresh goes through WinHTTP, which uses the system proxy and the
  integrated login (NTLM or Kerberos) by itself; macOS and Linux use rustls (owner's decision,
  2026-12-11, translated: "Don't know, plan WinHTTP"). Still open: does the company proxy need
  that login to reach the trusted lists (`ec.europa.eu` for the LOTL, `eidas.agid.gov.it` and
  the other national addresses)?
- Which subfolders of `%LOCALAPPDATA%` hold the cache and the manifest on Windows (R31 puts
  them under it), and how do tests move them? The candidate crate `directories` asks the system
  (`SHGetKnownFolderPath`) and ignores `LOCALAPPDATA` (audit 0007, F2), so the test rule of R47
  cannot work with it as is. Tests of `install-menu` must also move the manifest folder; which
  variable does that on each OS is to be checked.
- Whether the cache folder or the folder of the manifest, or a folder above one of them, may
  be a symbolic link is asked once, under "Before 1.7".
- Is a list given with `--trust-list <file>` cached at all? (Its fixed name, for a list from the
  LOTL, is decided in R47.)
- How temporary files are named, and which non-regular files count at the tool's names, are
  asked once, under "Before 1.7"; step 3.5 uses the answers.

### Before 3.6 (chains)
- The download of missing intermediates (AIA): is it needed by the real files?
- R10 says the chain may optionally reach the system trust store. Which option turns it on?

### Before 3.7 (countersignatures and time stamps)
- Which time stamp counts when there are several?
- Which file does a `.tsr` stamp (R5): the file beside it with the same name less `.tsr`, as
  for a `.p7s` (R6)? What does the report say when that file is missing, or when the imprint
  does not match? Is a bare time-stamp token (`TimeStampToken`, not `TimeStampResp`) under the
  name `.tsr` accepted too?
- Does a `.tsr` beside a file give that file a proved time (R9), as the time stamp of a `.tsd`
  or `.m7m` does?
- What is the output name of a `.tsr` (R16, R32), or does it have none? A time-stamp response
  holds no document, only the imprint of the file it stamps.
- A bare `.p7s` or `.tsr` (R1a) leaves no name for the file beside it (R6). Which file does it
  sign or stamp, if any, and what does the report say?
- Who makes the time-stamp response fixture (`.tsr`, a `TimeStampResp`) that step 3.7 needs:
  `scripts/make-fixtures.sh`, which now writes only a token, or the Rust test helpers?

### Before 3.9 (revocation)
- What is the verdict when the revocation time equals the time stamp? How are the revocation
  reasons `removeFromCRL` and `keyCompromise` treated? Settled together with the tests.
- Which values do the CRL limits on size and time take (R49)?
- A CA that publishes partitioned CRLs has several CRLs. Is each file named by the hash of the CA
  and of the distribution point, or is one kept? R47 and R49 change with the answer.

### Before 4.2 (HTML report)
- Layout and content of the report: do we start from the old tool's report as a sketch?
- Which accessibility checker runs in CI (R39: `axe-core`, `pa11y`, or another)?

### Before 4.4 (command line)
- What do `--open` and `--threads` do? (R23 asks for parallel work, not an option.)
- Is `extract --no-report` refused as a usage error (exit 2, nothing written), or accepted with a
  message saying that the extraction report is written anyway (R16)?
- How is a double-click on Windows detected (R20), and which folder does it analyse?

### Before 5.1 (install manifest)
- How does "created with `create_new`" (R31) apply to a registry key (for example
  `RegCreateKeyEx`, accepted only when the key was created new, also for the
  `Uninstall\SignSpector` key) and to a macOS Quick Action, which is a `.workflow` folder?
- An item of ours that matches the manifest but not what the current version would write (after
  an update or a moved executable): is it updated or reported? If updated, R31, R34 and the
  README change, since today a menu item is never replaced.
- After a lost manifest, what is a marked item compared with, and does it enter the new
  manifest?
- A symbolic link or a folder at the manifest path: `install-menu` should refuse before it
  creates any item. What `uninstall-menu` and `uninstall` do there is asked once, under
  "Before 5.3".
- How do tests move the Windows `HKCU` keys (the menu keys and the `Uninstall\SignSpector`
  key), which no variable moves, and how do the R34 snapshots cover them? Which variable moves
  the menu folders on macOS and Linux is to be checked.

### Before 5.2 (context menu and dialogs)
- R30 says Enter alone cancels a dialog. In a dialog number field, what does Enter do after the
  right number: confirm, or cancel because the focus is on Cancel? After a wrong number, does
  Enter do nothing (the dialog stays open) or cancel? The same question for Confirm after a
  wrong or empty number.
- What must the shorter dialog summary still show: unreadable folders, alternative names,
  "existing files modified: 0", a way to see the full list, and the list for `undo`, the menus
  and `uninstall`?
- Does the dialog of R30 also show the count of files of any kind, as the console summary does
  (R19)?
- Native dialogs (R30, R38) need a folder list, a text field for the number and the focus on
  Cancel. Windows has no stock dialog with a text field (MessageBox and TaskDialog have none):
  an own Win32 dialog in Rust, no PowerShell. macOS: AppleScript `display dialog` (text field,
  default button Cancel). Linux: `zenity` or `kdialog`, which may be missing; then a
  context-menu run refuses (R30). Which crate or code per OS? Whatever is chosen follows R38.
- Several folders selected in Windows Explorer start one process each with plain registry
  verbs. One summary needs a multi-selection entry (`IExecuteCommand`, a drop target, or one
  instance collecting the others).

### Before 5.3 (uninstall)
- R31 makes a command that reads or writes in the tool's folders stop with exit code 2 at a
  file the tool did not make, at a listed file whose hash differs, and at a name that is not a
  regular file. R40 and R43 make `uninstall` list a foreign file and leave it (owner's decision,
  2026-12-11, translated: "Leave and list the foreign ones"). Does `uninstall` then go on
  removing the rest, or stop with exit code 2? What do `uninstall` and `uninstall-menu` do
  with a listed file whose hash differs, and with a symbolic link or a folder at the manifest
  path (a question moved here from "Before 5.1")? Recorded on 2026-12-12 under the owner's
  rule for the night.
- `uninstall` removes the lock file of each of the tool's folders (R40). On macOS and Linux a
  run waiting for the lock then gets it on the removed file while a new run creates a new lock
  file, so both write at once. On Windows the removal fails while a waiting run holds the file
  open. How does `uninstall` remove the lock file safely? Recorded on 2026-12-11 under the
  owner's rule for the night.

### Before 7.1 (PAdES verification, version `2.0.0`)
- Which PAdES levels are verified (R50)? Does `2.0.0` also verify document time stamps
  (`/DocTimeStamp`) and certification signatures, which limit later changes? PAdES defines the
  first and allows the second, but R50 does not yet say whether it covers them. For a
  certification signature, are its limits on later changes checked too?
- What does the report say when a signature does not cover the whole file, or when the PDF was
  changed after it was signed?
- Does the sub-filter `adbe.x509.rsa_sha1`, outside PAdES and listed in "What do we evaluate
  for version 2?", come with it?
- Does `2.0.0` also find signed PDF files on their own, outside an envelope (a change to R1a)?
