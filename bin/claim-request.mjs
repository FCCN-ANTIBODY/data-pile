// the outbound half of the claim (claim.html).

export const SCHEMA = "data-pile.claim/v1";

const AGE_RECIPIENT = /^age1[ac-hj-np-z02-9]{58}$/;

export function claimRequest({ recipient, repoSlug = "", origin = "", rpId = "", at = null } = {}) {
  // Refuse to build a request around anything that is not a recipient.
  if (!AGE_RECIPIENT.test(String(recipient || ""))) {
    throw new Error("claim-request: not an age recipient (age1…): " + String(recipient).slice(0, 24));
  }
  // A secret key must never arrive here even by mistake.
  if (/AGE-SECRET-KEY-1/i.test(JSON.stringify(arguments[0]))) {
    throw new Error("claim-request: an identity was passed in; only the recipient may leave the device");
  }

  const when = at || new Date().toISOString();
  const title = "Claim: age recipient for this pile";
  const body = [
    "This pile was claimed from its own claim page. The identity was minted on the claimant's",
    "device and never left it. Only the public recipient is below — it seals TO this pile and",
    "cannot open it.",
    "",
    "    " + recipient,
    "",
    "To apply it:",
    "",
    "    bin/pile-new fill --dir . --recipient " + recipient,
    "",
    "---",
    "schema: " + SCHEMA,
    "origin: " + origin,
    "passkey scoped to: " + rpId,
    "claimed at: " + when,
  ].join("\n");

  const url = repoSlug
    ? "https://github.com/" + repoSlug + "/issues/new?title=" + encodeURIComponent(title) +
      "&body=" + encodeURIComponent(body)
    : "data:text/plain;charset=utf-8," + encodeURIComponent(body);

  return { title, body, url, recipient, at: when };
}
