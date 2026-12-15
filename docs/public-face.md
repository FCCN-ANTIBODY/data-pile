# Why a pile is published

A pile is made to go somewhere. Nobody has to put anything in one, but what goes in is on its way out, and
the public face is how it starts. It leaks nothing until its owner decides to disclose it, and it is useful
from the first push.

## What the public face gives its owner

- **A dated claim of intent.** The signed manifest commits to every block (`this_hash`, `ratchet_pub`
  under `head.digest`) with each entry's `created_at`. Once it has been pushed to a public host, or held
  by anyone, the owner can point at it: these bytes, sealed by this key, by then. The date is the signer's
  own, and the places it was seen back it up. Nobody has to verify it on the day for it to count later.
- **Disclosure that lasts.** A key that has been published stays published. `bin/prove` (and a journal's
  `core.json`) hand out keys forward only, and the disclosure ledger (`bin/revealed`) records what went
  out. Publishing a key is the publication.
- **A ratchet, not a single event.** A pile can be carried into another pile later: its repository as a
  base, amendments on top (`docs/tail.md`), with a new signature and a later date. Each pass records the
  owner's own preservation one step further, and no earlier pass is undone. `bin/verify --extends OLD`
  shows that the chain only grew.
- **The last mile, already done.** Whatever the owner later calls the real publication, maybe somewhere
  else entirely, this pile already serves as the proof that travels with it. A pile can be a pre-flight.

## Use it

| who | wants | runs |
| --- | --- | --- |
| anyone | check that a pile is what it claims | `bin/verify` (`--partial` with only some blocks) |
| anyone | read what the owner disclosed | `bin/prove --check`, `feed-open.mjs` with the published keys; a journal's `core.json` names them |
| an earlier holder | check that the pile only grew | `bin/verify --extends OLD` |
| the owner | disclose more | `bin/prove --from N` or `--seqs`, checked against `bin/revealed` |
| the owner | carry the pile forward into another | `docs/tail.md`: append a base, then amendments |
| a picker or an agent | see what a pile is for without opening it | `bin/describe.mjs` |

A public repository is the default (`README.md`), and hosting the public face anywhere else changes
nothing above.
