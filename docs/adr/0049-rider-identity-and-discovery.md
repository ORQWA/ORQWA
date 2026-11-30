# ADR 0049 — Rider identity, profile transfer and serverless discovery

- Status: proposed
- Date: 2026-11-30
- Requirements: none yet (Stage 5 and Stage 6 of
  [open-world-proposal.md](../open-world-proposal.md) ask for IDs when the scope is agreed)
- Related: [ADR 0002](0002-sync-safe-storage.md) (sync-safe files),
  [ADR 0035](0035-group-rides.md) (group rides), [ADR 0043](0043-signed-licensed-worlds.md)
  (signatures and keys) and [ADR 0048](0048-open-world.md) (open-world direction)

## Context

ORQWA has local rider profiles and per-ride group networking, but no way to recognize the same
rider across sessions or devices. A profile is `profiles/<id>/profile.toml` in the data
directory, synced by whatever file-sync tool the rider uses (ADR 0002). A group ride
authenticates a fresh per-ride certificate; it does not name a rider. Nothing carries a stable
identity, and nothing moves a profile to another device except copying the whole data
directory.

The open world makes this visible. Riders meet in an area, want to ride together again, and
want the same name, avatar and profile on a new computer. They also want to find each other
without an ORQWA account, a directory or a server the project has to run and moderate.

## Decision

### Identity is a local key, not an account

- Each profile gets an **Ed25519 key pair** the first time it is used. The private key lives in
  `profiles/<id>/identity.toml` with owner-only permissions where the platform supports them.
  The data directory is already the rider's trust boundary: it holds training-platform tokens
  and ride history. A rider who syncs that directory syncs the key too; a device without the
  sync uses the encrypted export below.
- `RiderId` is the SHA-256 of the public key, shown as a short base32 fingerprint. It is stable
  across devices when the profile is moved. No registry assigns, reserves or resolves it.
- A **rider card** is a small signed document:

  ```
  version, suite, RiderId, public key, display name, avatar, optional mass
  ```

  It carries no FTP, heart rate, birth year, training accounts, rides or location. It is a
  label, not a credential. A `RiderId` is a stable pseudonym, not a real name; it links a
  rider's sessions, so a rider who does not want that joins as a guest or shares a card only
  with friends.
- A card **never admits a rider to a session**. Admission stays with the per-ride certificate
  and invite of ADR 0035. A rider may put the card and a presence attestation
  `(RideId, certificate fingerprint, RiderId)` in the reply, so the host can check a block
  before admitting and peers can check that the card belongs to the link. Without it, the card
  is fetched after admission and a block applies then. The attestation is optional; riding
  works without an identity.
- The reply is a bounded text code. The card is compact (a version, a 32-byte key, a short name,
  an avatar, optional mass and a 64-byte signature); if it would make the code too long, it is
  sent after admission instead.
- Ed25519, not the hybrid Ed25519 + ML-DSA-65 suite of ADR 0043, because a card must fit a QR
  code and be cheap to verify on a phone. Cards carry a suite name, so a later post-quantum
  card format can be added without guessing which one a file uses.
- Existing profiles get a key on first use. No migration is required to ride; a profile without
  a card is local only.

### Profile transfer

The profile already holds body and bike mass, drivetrain, power and heart-rate zones, units and
display choices; the export carries them, so a new device starts with the same bike and zones,
not only the name.

- **Move to another device**: export an encrypted `.oqrider` file with `profile.toml`, the
  identity key and, optionally, rider settings and HUD layout; never the training accounts or
  computer settings. Encryption reuses primitives already in the tree (PBKDF2-HMAC-SHA-512 and
  AES-256-GCM, ADR 0043); the passphrase never leaves the rider.
- **Share a card**: export only the public card, as a file or a QR code. It cannot be used to
  join as the rider and reveals only what the rider chose to show.
- **Import** verifies the format and signature, shows what will be created or merged, and never
  overwrites an existing profile silently. Two profiles with the same `RiderId` offer a merge;
  a different key is a different rider.
- Transport is the rider's choice: the existing file sync, a USB stick, a messenger or a QR
  code in person. ORQWA uploads nothing.

### Friends, blocks and reports

- `friends.toml` and `blocks.toml` are local lists of `RiderId`s with pet names and dates.
  There is no global friends graph and no friend request that needs a server.
- A block refuses admission when the reply carries that card with a valid attestation and hides
  the rider's card; otherwise the host removes the rider when the card arrives. It is a
  convenience, not a security boundary: a determined rider can make a new key.
- Without a hosted service there is no in-app report channel. **Report** means block locally and
  optionally export the session details for the maintainers. The UI says so instead of
  promising a report that goes nowhere.

### Discovery: the invite is the rendezvous

- **First version: no directory.** A host shares a code or QR through any private channel. The
  code already carries the host's certificate pin, ride identifier, addresses and, in a world
  session, the `AreaKey`. No account, directory or presence service is involved.
- **Same network: an optional local beacon.** A host can announce a session on the LAN or
  hotspot, opt-in, with no internet. A bounded UDP broadcast needs no new dependency;
  mDNS/DNS-SD is nicer but is a new crate and needs approval. The beacon carries the same signed
  session record as an invite, never ride state.
- **Different homes: direct QUIC with STUN, no relay.** This is the existing ADR 0035 model.
  STUN is a lookup, not a service the ride depends on: riders can name their own servers, and
  LAN or hotspot needs none. Some networks, especially carrier-grade NAT, cannot connect. The
  app says so and offers a local network, IPv6, port forwarding, or waiting for a later
  rider-provided relay. A relay is a role a club or a technical rider can run; it is not a
  project service, and it sees only ciphertext and connection metadata.
- **Public discovery is not in the first version.** Finding strangers nearby needs hosting,
  moderation and a privacy story the project does not have. If it comes later, the options are
  a community-run directory of signed records, DNS records published by hosts, or a DHT; none
  is an ORQWA-operated service. “Nearby” is a coarse area chosen by the rider, never a device
  location.
- **Scheduled meetups** put a start time and time zone in the invite. Riders' clocks differ, so
  the app shows a countdown and allows a bounded late join; there is no time server.

### Distribution: content-addressed, peer-first

- Two names keep request and result apart:
  - `AreaKey` is the request: bounds, source snapshot date, zoom, generator version, road graph
    version and format version.
  - `BuildId` is the result: the hash of the manifest and its chunk list.
- Chunks are content-addressed. A chunk store shares chunks between neighbouring areas, so a
  new area downloads only what it lacks. Whole-area bundles remain useful for export and for
  devices that cannot build.
- Sources, in order: local cache, an admitted peer over the session link, HTTP mirrors, optional
  IPFS, then local generation. Every result is verified by hash before use.
- Map and elevation tiles still come from their public sources or a mirror; ORQWA does not
  proxy them. A prepared area is offline.
- Peer seeding is opt-in and bounded: admitted riders only, a byte budget, a stop control, and
  no seeding of paid or licensed worlds.
- A hash proves integrity, not authorship. A publisher can sign a manifest with its own key;
  maintainer worlds keep the hybrid signature of ADR 0043. Neither is a central authority.
- A hash is also a fingerprint of a place. Private areas travel only over authenticated peer
  links; public manifests use coarse bounds and never the rider's exact start or home.
- Attribution and source dates travel with the manifest and are shown in the app and in
  exports.
- An area is a snapshot. A newer map or elevation extract makes a new `AreaKey`; chunks from
  different keys are never mixed. Updating keeps the old area until the new build is complete.

## Consequences

- `orqwa-storage` gains an identity file, card export/import, friends and blocks. `orqwa-net`
  gains an optional card exchange in the reply or after admission; it does not gain
  identity-based admission.
- A profile is portable without a service, but losing the private key means a new `RiderId`.
  There is no recovery, and friends re-add the new card.
- A block is not a security boundary; a new key is a new rider. The guide says so.
- Some networks still cannot connect without a relay. The app states the limit rather than
  promising a connection.
- Public discovery, public area publishing and a project-run relay remain separate decisions.
- No new external crate is required: `aws-lc-rs` supplies Ed25519 and the encryption primitives,
  and `fast_qr` already draws QR codes. A LAN beacon can use the standard library; mDNS would
  need its own decision.
- Card exchange and a world session need a protocol version bump and fresh codes, as every
  previous group-ride change did.

## Alternatives considered

- **An account on an ORQWA server.** Solves recognition and discovery, but needs hosting,
  moderation, privacy and a budget the project does not have. Rejected.
- **A central directory for sessions and areas.** Same cost, and it learns who rides where.
  Rejected for the first version; a community-run directory can come later.
- **A DHT now.** Decentralized, but a new dependency, unreliable on mobile networks, and it
  leaks the area being fetched. Not yet.
- **IPFS as the only distribution.** Content addressing is useful, but pinning and gateways are
  not a guarantee; peers, mirrors and local generation stay.
- **TURN or a project relay.** Would connect more networks, but centralizes traffic and cost.
  A rider- or club-run relay is the later option.
- **Copying `profile.toml` only.** Moves the name and settings but not the identity; friends see
  a new rider. The encrypted `.oqrider` file is the move, the card is the introduction.
- **A hybrid post-quantum card.** Too large for a QR code today. The suite name leaves room for
  a later format.
