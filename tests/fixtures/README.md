# Test fixtures

## What is in this folder?

Synthetic files only: a test CA, two test signers, a test TSA, a signed text and its
signatures and time stamp. No real signed document is here: real documents carry personal data
and stay on the Windows PC in `tests/corpus/` (git-ignored). No private key is here either.
"Which test data do we use?" in `docs/design.md` lists the cases to cover. Beside this file,
the folder holds only what the script makes.

| File | What it is |
|---|---|
| `ca.cer` | the test CA "SignSpector Test CA", RSA 2048, DER |
| `signer-rsa.cer` | the signer "Mario Rossi Test", RSA 2048, issued by the CA, DER |
| `signer-ec.cer` | the signer "Maria Rossi Test", ECDSA P-256, issued by the CA, DER |
| `tsa.cer` | the test TSA "SignSpector Test TSA", RSA 2048, issued by the CA, DER |
| `document.txt` | the signed content: two lines of plain text, LF line ends |
| `document.txt.p7m` | attached CAdES-BES signature of `document.txt` by `signer-rsa` |
| `document.txt.p7s` | detached CAdES-BES signature of `document.txt` by `signer-ec` |
| `cosigned.txt.p7m` | the same content, signed by both signers (parallel signatures) |
| `document.txt.p7m.tst` | RFC 3161 time-stamp token of `document.txt.p7m` by the test TSA |

## Which identities do they hold?

Only fake ones. Organisation `SignSpector Test`, country `IT`. The signers are
`Mario Rossi Test` (`mario.rossi.test@example.com`, serial number `TINIT-RSSMRA00Z00Z000Z`)
and `Maria Rossi Test` (`maria.rossi.test@example.com`, `TINIT-RSSMRA00Z00Z001Z`). These
codici fiscali are invalid on purpose. The token's policy is `2.999.1`, in the arc for
examples.

## How were they made?

On 2026-12-09, with OpenSSL 3.5.9 (Homebrew `openssl@3`), by this command:

```sh
sh scripts/make-fixtures.sh tests/fixtures
```

The script refuses a folder that is not empty, so this file was moved out during the run and
put back after it. The script makes the private keys in a private temporary folder and removes
them at exit. Each run makes new keys, so a new run gives other bytes. Its tests
(`sh scripts/run-fixture-tests.sh`) check these files too: no other file, no key, and that
`openssl cms -verify` and `openssl ts -verify` still accept them.

## When do the certificates expire?

The CA in 2056 (valid 30 years, to 2056-12-09). The signers and the TSA in 2046 (valid 20
years, to 2046-12-09). All of them start on 2026-12-09, the time of the signatures and of the
time stamp.
