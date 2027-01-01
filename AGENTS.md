# Orientation

This repository is one **data-pile**: a tank meant to be copied — an encrypted mailbox plus a
reader, the durable system of record. It is a pure consumer: it pulls sealed digests from its
Tell's own surface, verifies the signed chain, and persists them onto `feed/**`. Only its owner
can read what it holds — until the owner chooses to prove it, publicly and verifiably.

## Where the truth is, in reading order

1. **Demos before docs.** The constellation's capability index is the demo shelf in
   [`anecdote.channel`](https://github.com/FCCN-ANTIBODY/anecdote.channel) (`composer/*-demo.html`,
   `viewer/`, `git-enough/`, `reducer/demo.mjs` — its `AGENTS.md` carries the table). The
   browser-minted `age` identity, the answered-polls trove, and the offline registration exchange
   this pile depends on are demoed there. Before designing a capability, look for its demo. This
   repo's own executable truth is `test/run.sh` (+ `test/make-fixtures.sh`) and the `bin/` tools.
2. **Open issues are urgent** — a live problem with the current implementation, ahead of the
   deferred backlog. Roadmapping does *not* live in issues; it lives in the documents
   (`ROADMAP.md` in `notes/`, civic-node `VISION.md`), off the public issue surface.
3. **The deferred half lives in one place** — civic-node
   [`OPEN-QUESTIONS.md`](https://github.com/DiscoveryWritten/notes/blob/civic-node/civic-node/study/OPEN-QUESTIONS.md).
   Record a deferral there rather than threading a caveat through the law or the spec. The drop
   channel and whole-pile transfer are specified (not built) in `notes/data-pile/study/transfer.md` (§G there).
4. **The law, then the wire.** `CONSTITUTION.md` binds; `CONTRACT.md` covers the interface with
   Tell (and the provisioner attestation).

## Two postures: the template, and the engine

This repo is usable **standing alone** (fork it; the checkout IS the pile — the original posture,
unchanged) or **mounted at a site's `.pile-engine/`**, where the pile is the mounting site one
level up and this repo holds only machinery. The second exists because a journal that keeps its
own exhibits *is* a pile, and a pile whose verifier is not inside it fails the replication test —
a stranger who clones the journal should be able to run `bin/verify` on it without first learning
that a second repository exists.

`dp_site` in `bin/lib.sh` resolves which is which, by the **mount name** (`.pile-engine`, matching
every other engine in the constellation) rather than by hunting for a `pile.yml` — that hunt would
find the engine's own template file and quietly operate on the wrong repository. `DP_SITE`
overrides. When mounted, `bin/check-custody` deliberately straddles: the custody declaration and
the workflows reading secrets are the **site's**, the bins being audited are the **engine's**.

## The offline origin is the destination

Capability is migrating off GitHub and down to the operator's device — the anecdote.channel PWA,
where signing happens and where a pile's `age` identity can now be minted without any VPS
(`age-mint.mjs`, byte-interoperable with the real tool; the identity never leaves the device).
The workflows here (`ingest.yml`, `provision.yml`, `setup.yml`) are being **kept as a declarative
definition of the pipeline** — a configuration input an operator or the offline origin can read
and mirror — not as the presumed runtime. Whether or not GitHub holds the secrets to run a
workflow, the offline origin does.

## Invariants — violate these and you're building the wrong system

1. **Neighbors, not a graph.** A pile answers to its owner's key, nobody else.
2. **Verify-from-anyone; trust decides *action*, not *admission*.** The signed manifest is the
   sole integrity anchor and travels with the bytes; `keys/*.signers` decides whose deliveries you
   act on. Nothing is trusted until `bin/verify` passes.
3. **Witness, not judge.** The pile judges nothing as a round; governance happens upstream at Tell
   or owner-side after decrypt. Don't bake an aggregation model into the template — `bin/report`
   is a deliberate stub.
4. **Sign ≠ decrypt — the custody line.** The token creates the tank; only the owner ever holds
   what opens it. A `--provisioner` never touches the identity (`--provisioner` ⊥ `--keygen`,
   enforced; `bin/check-custody` guards the boundary in CI).
5. **Honest defaults fire nothing.** Disclosure (`bin/prove`) is owner-initiated and forward-only;
   the master identity is never surrendered.
6. **Attest before you run.** New conduct is declared in words before it is coded.
7. **Content commitments are `ratchet_pub`/`this_hash`** under the signed `head.digest`. Reuse
   `bin/lib.sh` primitives; don't invent hashing.
8. **No new cryptography without cause.** `age` (X25519), `openssl` aes-ctr, `ssh-keygen -Y`
   (namespaced: `data-pile` for the Tell feed, `data-pile-drop` for the drop channel), `sha256`.
   A new channel is a *source*, not a relaxed verifier.

## Where intuition goes wrong here

- **The tank collects; nothing reaches into it.** The pile **pulls** from Tell's public surface;
  Tell never reads the pile back and never writes into it. The signed manifest — not the
  transport — is what makes a delivery trustworthy, so no producer ever needs a credential here.
- **`main` is the clean face; `feed/**` is the log.** The encrypted append-log never lands on
  `main`; no workflow commits `inbox/**` to `main`.
- **Two decryption paths, on purpose.** The `age` identity (owner-only, everything) and the hash
  ratchet (scoped, publishable) are independent — proving the past must never require revealing
  the master identity.
- **Privacy is the floor.** If a change weakens "leaks nothing until the owner decides," it is
  wrong.
- **Published is the point, not the risk.** A pile's public face is a dated, signed claim of what its
  owner sealed, and each key it discloses stays disclosed. Don't treat a served `pile.yml`, manifest or
  `core.json` as a leak to hide. `notes/data-pile/study/public-face.md` has the why and the commands
  for each party.

## Built here — reuse, don't rebuild

`bin/pile-new` (one-gesture provision: `--recipient` absent-owner / `--keygen` owns-it; `.mjs`
port fills on-device), `bin/pile-poll` (reserve a poll's SHOWN anchor on the tank — `polls/<poll>.json`,
`qr:null` until signing, `governed_by` the Tell; **`.mjs` leads**, bash mirrors byte-for-byte — see
`CONTRACT.md` "The poll anchor"), `bin/ingest` + `bin/verify` (pull + verify a signed feed; `--partial` verifies the smaller claim
for a reader holding only some blocks, and reports a distinct sentinel so it can never pass as a
full verification; `--extends OLD` checks the chain only grew from a manifest held earlier), `bin/prove` (commit-and-reveal — a
key-less party verifies against the signed manifest; this *is* the public-husk backing; `--from` for
a forward-only tail, `--seqs` for an arbitrary interior set on drop feeds),
`bin/revealed` (the disclosure ledger — what this pile has ever let out and what it must never,
kept SEPARATE from the proof bundles because a bundle records a disclosure *by carrying the keys*
while the ledger is an account of it that survives the bundle being pruned; holds no key material,
so it is safe to commit. `bin/prove` consults it on a drop feed, `--seqs` and `--from` alike: names
what is newly going out, and REFUSES where a block was deliberately withheld),
`bin/rekey` (move a drop feed to a new key pair in place: every `.kage` re-wrapped after a commitment
check, the head re-signed over the same digest, no block touched), `drop-pack --name-by-hash --pad Q`
(blocks named by their own hash; pad/v1 length padding, unpadded by every reader),
`notes/data-pile/study/tail.md` (a pile holding a repository: append a base, reveal the tail from it, never squash),
`bin/report` (documented stub — aggregation is deliberately undecided, owner's to define),
`keys/custody.yml` + `bin/check-custody`.

House test style: bash, `age` + `openssl` + `jq`, `test/run.sh` — ssh-optional by design
(`DP_ALLOW_UNSIGNED` auto-skips the signature leg where `ssh-keygen` is absent). Verify locally;
CI exercises the signature.

## Notes, at `notes/`

Design notes, research, plans and experiments go in `notes/`, not in this repo. It is the private
[DiscoveryWritten/notes](https://github.com/DiscoveryWritten/notes) on its `data-pile` branch; follow its
`CONVENTIONS.md`. Fill it with `git submodule update --init --checkout notes`, then switch to a branch before
you write. `update = none` keeps CI, and anyone who mounts this repo, from trying to fetch it.

A comment or a data file here that names `docs/x.md` or `ROADMAP` means the file of that name in `notes/data-pile/study/`.

Comments in code and config are one line. Anything longer goes in `notes/data-pile/comments/`, one note per source file at
the same path, which is where the long comments that used to be here went.
