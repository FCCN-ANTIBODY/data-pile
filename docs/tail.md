# A repository in a pile: append the base, reveal the tail

A pile that holds a git repository's bytes never needs a squash. `test/tail.test.sh` proves each
claim below against the tools as they are.

## The shape

- A **base** is a bundle with no prerequisites (`git bundle create - main`). An **amendment** is an
  incremental bundle on the last sealed tip (`git bundle create - main ^<tip>`). Each is one drop
  block under its own key (`drop-pack --name-by-hash`).
- An amendment alone rebuilds nothing, so a tail starts at a base.
- When holders should stop carrying the old checkpoints, **append** a new base. Nothing before it
  changes.
- The latest material is the **tail from the newest base**. Reveal it with `bin/prove --from N`,
  N being that base, and each amendment after it as it lands (`--seqs`). The tail moves; the chain
  only grows. Both shapes go through the disclosure ledger.

## What a holder does

- Fetches the manifest and the tail's blocks, nothing else. `bin/verify --partial` reports the
  smaller claim (`verified-partial 2/5`), `bin/prove --check` checks the published keys, and
  `git fetch` of the base and then each amendment gives the repository at its head: the same commit.
- A holder who held the pile before runs `bin/verify --extends OLD`, OLD being the `manifest.json`
  it held. It passes only if this chain grew from that one.

## Why not squash

A squash re-chains the surviving blocks: new seqs, new `prev_hash`, a new signature. The blocks
stay byte-identical, so it sheds nothing a tail holder carries. What it breaks, and nothing flags,
because the squashed chain verifies on its own:

- **Every earlier holder.** Its head is no longer a prefix; `--extends` refuses.
- **Every published proof bundle.** `block_keys` are filed by seq, and the seqs moved.
- **The disclosure ledger.** Its events and withhold marks are by seq, so after a squash it vouches
  "never disclosed" for a block that a published key opens.

Naming blocks by hash keeps a journal's `core.json` valid through a squash. It does not save the
seq-keyed things above.

## The cost, and its bound

Each appended base costs the pile's home one more copy of the history. Re-base when the checkpoints
a new holder would skip cost more than a base does. If the home itself must shed bytes, archive the
intact chain and start a new one whose genesis is the newest base: a new lifetime that says so,
with the old chain still verifiable, never an edit of a signed one (`CONTRACT.md`, history
bounding; `docs/transfer.md` §D).

## Choosing the base

- **A full bundle** carries the history: the tail reveals it too, and commit ids stay the same.
- **One parentless commit over the same tree** (`git commit-tree HEAD^{tree}`) when the tail should
  show the latest tree and nothing before it. Its tree id is the repository's, so the sealed
  history, if it is ever revealed, proves the base came from it. Amendments after it go on its line.

On a **ratchet** feed, `--from N` publishes `K_N`, which opens every later block as well, forever:
the tail extends itself. That fits only a feed where everything after N is meant to be public as
it lands.
