# The inbound digest contract

This document defines the interface between **Tell** (the producer of digests) and a
**data-pile** (the durable tank that receives them) — the *inbound, full-fidelity, encrypted*
channel: Tell → pile. Tell's side of it is specified in
[`tell.anecdote.channel/CONTRACT.md`](https://github.com/FCCN-ANTIBODY/tell.anecdote.channel/blob/main/CONTRACT.md).
A separate, *outbound, coarse, public* map a pile may also place onto **Atlas** (the public index)
is specified in
[`atlas.anecdote.channel/CONTRACT.md`](https://github.com/FCCN-ANTIBODY/atlas.anecdote.channel/blob/main/CONTRACT.md).

A data-pile is a replicable template. You fork it, deploy it (a **public** repo is the intended
default), and it becomes a tank: an append-only, hash-linked, **encrypted-at-rest** log of digests
Tell delivers. Everything is private by default even though the repo is public, because only the
pile owner holds the key that decrypts it. Later, the owner can publish keys to **prove** the data
is real and is the exact version Tell delivered — and can build reports from it.

Tell never reads the tank back. The pile owner does. Tell only writes.

## The crypto model

Privacy by default, tamper-evidence always, and provable public disclosure when the owner chooses —
built from a hash ratchet, symmetric encryption, an `age`-wrapped seed, and a signed hash chain.
Nothing secret is ever committed to the public repo.

The unifying idea: a **forward hash ratchet** does the encryption *and* enables disclosure. A seed
`K_0` is drawn once; `K_{seq+1} = sha256("ratchet:" || K_seq)`. Each digest block `seq` is
symmetric-encrypted under `K_seq`, so each digest is independently keyed and the key advances every
delivery (the "new key each digest" rotation). Because the ratchet is one-way, revealing `K_n`
discloses blocks `seq ≥ n` and **never** the blocks before it.

### Layer 1 — encryption at rest (ratchet + `age`-wrapped seed)

- At setup the pile generates an [`age`](https://github.com/FiloSottile/age) keypair. The
  **recipient public key** is committed at `keys/pile.age.pub`. It can only encrypt, so it is safe
  in a public repo. The **private identity is never committed** — it lives with the owner as the
  GitHub secret `PILE_AGE_IDENTITY` and/or offline.
- Tell symmetric-encrypts each block under its ratchet key `K_seq`
  (`aes-256-ctr`, IV = `sha256("iv:" || K_seq)[:16]`). The ciphertext is committed as
  `inbox/<seq>.enc`. Ciphertext integrity comes from the signed manifest (Layer 2), not from an
  AEAD tag.
- At genesis Tell delivers the seed `K_0` **`age`-encrypted to the committed recipient** as
  `inbox/seed.age`. The owner is the only party who can unwrap it; from `K_0` they derive every
  `K_seq` and decrypt the whole tank.
- Result: only the owner can read the tank, even though the world can clone it.

### Layer 2 — integrity (signed, hash-linked manifest)

`inbox/manifest.json` is an append-only chain. Each entry:

```json
{
  "seq": 0,
  "created_at": "2026-06-25T00:00:00Z",
  "source": "tell",
  "block": "000000.enc",
  "this_hash": "sha256:…",   // sha256 of the ciphertext block file
  "prev_hash": null,          // this_hash of seq-1; null at genesis
  "ratchet_pub": "sha256:…"   // public commitment to this block's ratchet key (Layer 3)
}
```

The manifest is `{ "version", "source", "entries": [ … ], "head": { "seq", "digest", "sig" } }`,
where `digest = sha256(canonical_json(entries))` and `sig` is a signature over that digest.

- The manifest **head is signed** by Tell's delivery key — an ordinary SSH signing key
  (`ssh-keygen -Y sign`), not a GitHub App. `bin/verify` recomputes `digest` and checks `sig`
  against the registered signer (`keys/<source>.signers`, an SSH allowed-signers file whose
  fingerprint must equal `pile.yml`'s `signer`). The pile pins that key by hand from Tell's
  published `keys/tell.fpr`, confirmed out-of-band / IRL (see the handshake). The signed head is the
  single "header" from which a verifier walks and validates the entire chain — and it is the **sole**
  integrity anchor: it travels with the data, so it holds no matter how the bytes were transported.
- Dropping or altering any past block changes `digest` (and breaks `prev_hash` continuity), failing
  verification.
- When the pile persists a pulled delivery, its own `bin/ingest` commit onto the source's local feed
  branch is the local, owner-held audit log of what verified and when.

### Layer 3 — disclosure (the same ratchet)

The ratchet that encrypts blocks also governs disclosure. The manifest stores only
`ratchet_pub = sha256("pub:" || K_seq)` — a commitment, never the key.

- To take the tank (or part of it) public, the owner runs `bin/prove` and publishes a **checkpoint
  key** `K_n`. Anyone can then derive `K_n, K_{n+1}, …`, decrypt every committed block from
  `seq = n` onward, and confirm each plaintext hashes to what the **signed** manifest already
  committed — proving the published data is exactly what Tell delivered.
- Publishing genesis `K_0` proves the whole history. Publishing a later checkpoint proves only from
  that point forward (scoped disclosure).
- The owner never has to reveal `PILE_AGE_IDENTITY` — which would also expose all future
  deliveries — to prove the past. The ratchet gives forward-only disclosure.

### Drop entries: names, padding, re-keying

Three properties of a drop entry that a journal keeping its own text relies on (a journal is a pile
with one drop source per piece; its chunks are small and its published disclosures name blocks):

- **A block's name is whatever its entry says.** `block` and `key` are file names relative to `inbox/`;
  every verifier reads them from the manifest. `drop-pack --name-by-hash` names a block
  `<sha256 of its ciphertext>.enc` (key `<same>.kage`), so a squash or re-chain, which renumbers seqs,
  never renames a block that something outside the pile published by name. A pile never needs a
  squash, though: everything filed by seq (proof bundles, the ledger, an earlier holder's head) breaks
  under one, and appending a base does the same job ([`docs/tail.md`](https://github.com/FCCN-ANTIBODY/data-pile/blob/7baa619a1d6658f85cd6054bfa2240573c5f7a04/docs/tail.md)).
- **`pad: Q` means pad/v1.** The sealed plaintext is a 4-byte big-endian true length, the artifact,
  then zeros up to a multiple of `Q`. AES-CTR keeps lengths exactly; without the pad a withheld
  short chunk would disclose its length to the byte. `pad` is inside the signed entries.
  `bin/decrypt`, `feed-open.mjs openFeed`, and `openDisclosed` (one block, a disclosed key, no
  identity) all unpad, so every reader gets the artifact that was sealed.
- **Re-keying changes no entry.** `bin/rekey` opens every `.kage` with the current identity, checks
  the key against its entry's `ratchet_pub`, wraps it again to the new recipient, and signs the head
  again over the same digest. Blocks, hashes, commitments and every key ever disclosed are unchanged,
  so published disclosures keep verifying. This is the owner-to-owner handoff of
  `docs/transfer.md` §C, done in place.

## The feed protocol (pull, not push)

Tell **never reaches into this repo** — the exact mirror of the outbound rule, where a pile places
onto Tell and Tell never pulls. Here Tell *publishes* and the pile *pulls*:

- **Tell side.** Tell produces each pile's chain at `piles/<id>/feed/*` in its **own** repo's
  served tree (disk path == URL path) and serves it on its own domain as plain static files —
  no gateway worker, no feed branches. Per digest Tell appends `inbox/<seq>.enc`
  (symmetric-encrypted under `K_seq`; at genesis also `inbox/seed.age`, the `age`-wrapped ratchet
  seed for the owner), updates and **re-signs** `inbox/manifest.json`. The encrypted payload is safe
  to serve openly.
- **Pile side.** `bin/ingest` (hourly, no credential) pulls `manifest.json` + every block + `seed.age`
  from the source's gateway `url`, runs `bin/verify`, and only on success commits the blocks into the
  pile's **own** `feed/<source>` branch (e.g. `feed/tell`) — the durable, owner-held tank — and folds
  the manifest into `state/`. **One source per branch**, so the pile always knows which channel added
  which blocks.
- `main` carries only the template, `pile.yml`, `keys/` (public), and any reports the owner chooses
  to publish — **never the encrypted log**. The log lives on the pile's `feed/**`. This keeps `main`
  clean and any site build narrow (mirrors Tell's "a placement never triggers a rebuild").
- **History bounding** reuses Tell's `prune-pile-history.yml` approach: archive the intact signed
  chain to `archive/feed/<source>@<stamp>`, reset the live ref lean, never rewrite signed commits.

## What the pile is — and is not

The pile is a **pure consumer**: an encrypted mailbox plus a reader. It **collects nothing** (no
Issue intake), it **mints no QR** and holds **no *governing* poll definition** — those live on
Tell; it **judges nothing as a round** (Tell attaches the delegated verdict before sealing; the
owner may re-judge by hand), and it holds **no key that seals** — only its *public* `age` recipient
(`keys/pile.age.pub`, encrypt-only) and, as a repo secret, the *private* identity that **decrypts**.
Everything inbound is already ciphertext produced by Tell; the pile verifies and stores it. Keep it
that way: anything that would have the pile ingest, encrypt, or originate data belongs on a Tell,
not here.

The one thing a pile *may* carry about a poll is its **shown anchor** (`polls/<poll>.json`, below) —
a display copy of what a respondent is shown, with the QR slot reserved until signing. It is
**not** a governing definition (the Tell's constitution governs) and it is **not** a minted QR
(`qr: null`); it is legibility, so "a poll is a data pile with the question attached" is literally
true on the tank the poll belongs to.

> **Second channel (specified, not yet built): Tell-less out-of-band contribution.** This document
> governs **channel 1** — the inbound Tell ratchet feed. Because `keys/pile.age.pub` is public, a
> contributor *could* encrypt a payload to the pile directly, without any Tell. What is missing is an
> ingest path for it: today's chain is a one-way ratchet whose seed only Tell holds, so an
> out-of-band drop needs a separate, non-ratcheted **`feed/drop`** channel (age-to-recipient,
> independently anchored, signed in its own namespace). That deliberate second ingest mode — plus the
> sendable whole-pile bundle and the archive-and-reset *clear-space* gesture — is now specified in
> [`docs/transfer.md`](https://github.com/FCCN-ANTIBODY/data-pile/blob/7baa619a1d6658f85cd6054bfa2240573c5f7a04/docs/transfer.md); it solves storage and encryption out of band, *not* by
> borrowing Tell's key. Tracked as
> [`OPEN-QUESTIONS.md` → "G. Tell-less pile ingest"](https://github.com/FCCN-ANTIBODY/civic-node/blob/424c81708e32866ff1ecf3eac1835eb881aa3c21/OPEN-QUESTIONS.md#g-tell-less-pile-ingest).

## The handshake (owner-initiated)

1. **Deploy.** Fork the template (public). `setup.yml` generates the `age` keypair, commits
   `keys/pile.age.pub`, stores `PILE_AGE_IDENTITY` as a repo secret, and fills `pile.yml`.
2. **Owner → PR on Tell.** `handshake.yml` opens a registration PR adding the pile's entry to
   `tell.anecdote.channel/_data/piles.yml` (id, scope, the pile's `age_recipient`, the repo URL;
   Tell serves the chain at `piles/<id>/feed/*`, derived from the id). This PR is the consent signal — and all it grants Tell is *where
   to wrap digests for* this pile. It does **not** grant Tell any write access.
3. **Pin Tell's signer (by hand).** Copy Tell's published `keys/tell.signers` into this pile's
   `keys/tell.signers` and its `keys/tell.fpr` value into `pile.yml` `signer`. **Confirm the
   fingerprint out-of-band / IRL** — a local vouching for the key a local will trust. This is the
   whole trust handoff; there is no app to install and no token to issue.
4. **Tell publishes; the pile pulls.** Once registered, Tell produces the encrypted feed on its own
   `feed/<scope>/<id>` branch and serves it at `/piles/<id>/feed/*`. This pile's `ingest.yml` pulls,
   verifies, and persists into its own feed branch. Tell never touches this repo.

## The provisioner attestation (spec-or-attested)

A pile stood up **by someone other than its owner** says so, in its own metadata — so that a
managed pile is distinguishable from a hand-built one **by anything that talks to it**, and it is
not *possible* to manage piles invisibly. Two optional `pile.yml` fields carry it:

```yaml
provisioner: "owner/repo"                   # WHO stood this pile up (absent = self-service)
provisioner_spec: "data-pile/pile-new/v1"   # WHAT they speak — this spec's id, or homebrew:<id>
```

- **Our tooling always stamps both** (`bin/pile-new --provisioner`, and therefore `provision.yml`).
- **A homebrew manager attests** `provisioner_spec: "homebrew:<its-name>"` — the rule is
  spec-or-attested, never silent. `bin/ingest` prints a notice (never a hard failure — the pile
  still works) when `provisioner` is present without a `provisioner_spec`.
- **The attestation travels**: the handshake entry (and `bin/pile-new`'s printed entry) carries
  both fields when present, so the Tell's `_data/piles.yml` — the registry anything consults —
  shows which of its piles are managed, and by what. The provisioner held the *create* credential
  only; the custody rule stands (it never touched the identity — see `keys/custody.yml`).

## The poll anchor (shown, not governing)

"A poll is a data pile with the question attached"
([tell `docs/solicitation.md`](https://github.com/FCCN-ANTIBODY/tell.anecdote.channel/blob/957d9e93d2fd4968785d28bea4dfad4ef959c264/docs/solicitation.md)):
the pile is stood up first, and a poll is *reserved* on it — the question riding on the tank it
belongs to, "there to be called up." That reservation is a `polls/<poll>.json` **anchor**, written
by `bin/pile-poll` (bash, Computer-side) or `bin/pile-poll.mjs` (**the lead** — the offline origin,
pure fs, no shell). Both emit the same bytes.

```json
{
  "schema": "data-pile.poll-anchor/v1",
  "pile": "cd04-q1", "poll": "budget", "shown": true,
  "type": "multichoice", "text": "Cut or keep the library budget?",
  "options": ["Cut", "Keep"], "accept_writein": false,
  "guidance": "One of the listed options. Write-ins are not counted for this poll.",
  "round": 1,
  "qr": null,
  "governed_by": "tell:_data/constitutions/cd04-q1/budget.json"
}
```

- **`shown: true`** — this is the display copy, what a respondent is shown; it **governs nothing**.
- **`governed_by`** — where the rule *does* live: the Tell's per-poll constitution
  (`tell bin/poll` authors it; the judge reads it, tell `docs/per-poll-registry.md` Layer 1).
- **`qr: null`** — the slot is **reserved**, not filled. Minting the QR (Layer 2, `tell bin/qr`) is
  the act of declaring the poll shareable, so it is deferred to signing.
- **The solicitation invariant holds here too** — a `multichoice` anchor must carry at least one
  prefab answer (the signal of solicitation); a payload with none is an anecdote, not a poll.

The anchor originates nothing and seals nothing — it is legibility on the tank, consistent with
"What the pile is — and is not" above.

## The ask anchor (shown, not governing)

An **ask** is the other anchor a pile can wear. Where a poll is an anecdote *with* prefab answers
(a solicitation), an ask is an anecdote *without* them — "here is a thing; do you need this?
citation required." It is exactly the case the poll invariant points at: *a payload with no prefab
answer is an anecdote, not a poll.* `bin/pile-ask` (bash) / `bin/pile-ask.mjs` (**the lead**, the
offline origin) reserve it as an `asks/<ask>.json` **anchor**. Both emit the same bytes.

```json
{
  "schema": "data-pile.ask-anchor/v1",
  "pile": "cd04", "ask": "water-main", "shown": true,
  "intent": "ask",
  "to": { "kind": "url", "url": "https://city.example/agenda" },
  "text": "Third break this month on Elm.",
  "guidance": "Cite this, or add what you can — an open ask: anything abides, nothing is auto-rejected.",
  "round": 1,
  "qr": null,
  "governed_by": "tell:_data/constitutions/cd04/water-main.json"
}
```

- **`intent: "ask"`** — selects how replies read: not answers to be tallied but **citations** (or
  derivatives, or more hearsay) appended to the tank. One anchor family, dispatched by intent.
- **`to` / `text`** — an ask must point at SOMETHING: an object reference (`to`, the anecdote's
  `to.url`), a statement (`text`, the anecdote's `body[0]`), or both. It carries **no `options`** —
  a prefab answer would make it a solicitation (a poll), so `--opts` is refused.
- **`governed_by`** — an **OPEN** constitution ("citation required": admits anything, auto-rejects
  nothing, but keeps the vouch/origin stamp), authored on the Tell. The anchor is the shown copy; it
  governs nothing.
- **`shown` / `qr`** — as for the poll anchor: the display copy, with the QR slot reserved until
  signing.

The design rationale — a pile wears an anchor anecdote, `poll` and `ask` being two intents over one
schema family — is in [`docs/anchored-piles.md`](https://github.com/FCCN-ANTIBODY/data-pile/blob/7baa619a1d6658f85cd6054bfa2240573c5f7a04/docs/anchored-piles.md).

## What the pile requires of Tell

The pile depends only on this. How Tell stages digests internally (e.g. batching) is Tell's
concern.

- Each block MUST be `age`-encrypted to the pile's committed recipient.
- Each block MUST be hashed into the signed `manifest.json` chain and carry a `ratchet_pub`
  commitment.
- The manifest head MUST be signed by a key matching the Tell `signer` fingerprint the pile pinned.
- The feed MUST be reachable at the gateway `url` the pile registered.

Because the **signed manifest** is the integrity anchor, the transport is untrusted: it does not
matter that the bytes arrived over a plain public fetch. `bin/verify` rejects anything that violates
the above and fails closed; a failed `ingest.yml` run is the alarm.

### Partial holdings — `bin/verify --partial`

An ingesting pile holds every block, so absent bytes are a failed delivery and stay fatal. A
**reader** may legitimately hold only some: a published excerpt, an ejected piece, a player that has
fetched eight chunks of ninety-three. `--partial` (`verifyFeed({ partial: true })`) serves that
reader by verifying a strictly **smaller claim** — it is not a relaxed verifier, and it does not
lower the bar for anyone who holds the whole feed.

The manifest splits cleanly into what needs bytes and what does not:

| checked | needs block bytes? | what it establishes |
| --- | --- | --- |
| head digest over canonical entries | no | the entries array is the one that was signed |
| signature over that digest | no | the registered signer stands behind it |
| `seq` order + `prev_hash` linkage | no | the order is the signed order; nothing inserted or removed |
| `ratchet_pub` shape, `key` named (drop) | no | every entry commits to a key and names its wrapper |
| block hash vs `this_hash` | **yes**, per block held | *these* bytes are the block committed at seq K |

The first four together mean *"the signer committed to this exact ordered list of N block hashes."*
The fifth is checked once per block the reader actually has. **Both halves together are exactly the
full check**, so fetching lazily gives up nothing — it defers.

A partial run MUST NOT be reportable as a full one. `bin/verify --partial` prints
`verified-partial <held>/<n>` (never the bare `verified`) and logs the unchecked seqs as ranges;
`verifyFeed` returns `complete`, `held` and `notHeld`. Holding every block under `--partial` reports
the full result, so the flag can be passed unconditionally by a caller that does not know yet.

A reader who held the pile before checks that it only grew: `bin/verify --extends OLD`, OLD being the
`manifest.json` it held, passes only when this chain's first entries are OLD's under OLD's own signed
digest. A chain cut or re-chained since is refused by name.

## Producer-side checklist (lives in the pile repo)

1. **Verify** every delivery (`bin/verify`) — chain continuity, signature against the registered
   signer, and ratchet commitments. A producer always holds the whole feed, so it never passes
   `--partial`; that flag is for readers (see "Partial holdings" above).
2. **Ingest** verified blocks into owner-side state (`bin/ingest`).
3. **Decrypt** when you want to read (`bin/decrypt`, needs `PILE_AGE_IDENTITY`).
4. **Report** from verified state (`bin/report` — aggregation is yours to define; its role as the
   *backing* behind the Atlas-pooled report is sketched in [`docs/lifecycle.md`](https://github.com/FCCN-ANTIBODY/data-pile/blob/7baa619a1d6658f85cd6054bfa2240573c5f7a04/docs/lifecycle.md)).
5. **Prove** if and when you take it public (`bin/prove`). Two disclosure shapes, and the feed
   decides which is available:
   - `--from N` — a forward-only tail. On a ratchet feed this is the *only* shape possible, because
     revealing `K_N` necessarily derives `K_{N+1}..`; on a drop feed it reveals each block's own key
     for `seq >= N`.
   - `--seqs 0,30-36,41` — an **arbitrary set**, drop feeds only. This is what an interior quote
     needs: a published excerpt is a handful of blocks from the middle, and everything outside the
     set stays sealed. Refused on a ratchet feed *with that reason*, rather than silently widened.

   Both write a bundle any key-less party checks with `bin/prove --check`. `--seqs` states what it
   disclosed (`DISCLOSES 4 of 8 block(s): seq 0,3-5`) because a disclosure that under-reports its
   own size is the one mistake here that cannot be taken back. On a drop feed both consult the
   disclosure ledger first, refuse a withheld block, and record what went out. A pile holding a
   repository reveals the tail from its newest base this way ([`docs/tail.md`](https://github.com/FCCN-ANTIBODY/data-pile/blob/7baa619a1d6658f85cd6054bfa2240573c5f7a04/docs/tail.md)).
