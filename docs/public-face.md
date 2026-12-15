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

## Whose keys

The claim is worth as much as the binding behind its keys. Each key should be formed by a person's own
gesture, not be just any key that was loaded, and someone should have authorized it.

- **A pile gains keys over its life.** Adding them is part of the lifecycle, not an exception: a sender
  pinned on `keys/drop.signers`, an inbox key made for someone else, a person who brings their own key to a
  Tell instead of having it managed for them, a pile handed to a new holder (`bin/rekey`).
- **A team authorizes its own members.** The owner is not a master key that has to be present for everything
  downstream, and nothing manages keys over people's heads the way a cloud admin key does. A member who was
  authorized can authorize the next, in the shape of the `you` engine's staff registry and team invites.
- **Each person's root is private and offline.** It is their offline-origin identity (anecdote.channel's
  offline system), solicited by itself on its own device and trusted because there is one of it and it can
  be proven again whenever asked. That is self-signed trust, the inverse of an account a cloud vouches for.
- **The canon `you` site is a public proof, not the root.** A `you.<apex>` keeper (anecdote.channel D12;
  first instance `you.discoverywritten.com`) shows that a passkey can be used when asked. It replaces little,
  and it never outranks the private origin.

What the tools carry today:

- **anecdote:** `composer/age-mint.mjs` mints a recipient on the device and can gesture-attest it
  (`attestRecipient`, `anecdote.age-recipient/v1`).
- **The `you` engine:** `bottle/you-key.mjs` derives age identities from the passkey's `prf`, salted by
  purpose. `staff/` keeps a public registry of registrations, each signed by its own passkey and
  re-verifiable by anyone. `team/` adds members by presence, through a one-time invite.
- **data-pile:** it pins every added signer by hand (`keys/*.signers`), takes any `--recipient`
  (`bin/pile-new`), and records only a `provisioner:` stamp.

Not mapped yet, and not data-pile's to map: how a member's approval of a new key is recorded and checked, what
an approved key may do, and how a key leaves. Those are the `you` engine's primitives. They are needed with
or without a pile, and a pile attaches to the same authority that makes those moves rather than keeping a
key list of its own. What a pile will read from it is recorded here first, before any code (AGENTS.md,
invariant 6).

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
