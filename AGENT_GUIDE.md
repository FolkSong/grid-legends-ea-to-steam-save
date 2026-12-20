# Agent handoff: GRID Legends EA App → Steam profile

Use this with private save copies supplied by the player. The public repository must contain no save files, account IDs, Steam userdata paths with real account numbers, game executables, memory dumps, decrypted payloads, or logs from a player.

## Proven observation

In one Windows test, changing the EA account ID to the player's SteamID64 while retaining the EA **outer object key** reached `CONTENT NOT INSTALLED`. Changing that outer key to the value found around the account record in a clean Steam save made the EA progress load. The game reached the main menu and wrote a new, decoder-valid Steam pair. Treat this as one confirmed case, not proof that every build uses the same key values.

## Inputs and handling

- EA pair: `QKRHMYXE`, `NXDSMWW.BWW`.
- Clean Steam pair: `savegame@profile#QKRHMYXE`, `savegame@profile#NXDSMWW.BWW` (rename copies to short names for `convert.ps1`).
- Never edit source copies. Stage output in a separate folder. Back up the existing Steam pair before any installation.
- Do not hardcode a player's SteamID64 or account-object key. Read both from their clean Steam save.

## Format and transformation

The current script implements these observed structures:

1. Both files are AES-256 ECB encrypted, without a per-file IV at that layer. The runtime-derived key is `825A1FD4381F49882B690239A8BD5236AF2B9DABBDC3E6750DE6F72748827E90` (hex). File lengths are multiples of 16.
2. Decrypted `NXDSMWW.BWW` starts with a 24-byte wrapper. The little-endian compressed-stream offset is at `+0x04`; the expanded payload length is at `+0x10`. The stream is zlib. Preserve the other wrapper fields.
3. Find exactly one occurrence of the account-record prefix `A5E272D817130000000000000033BF8DCA0001CDE6C75C08` in **each** expanded payload. The next eight bytes are the account ID. Copy those eight bytes from the clean Steam payload into the EA payload.
4. The prefix begins 13 bytes into its enclosing tagged object. At `prefix_offset - 13`, check that byte `+4` is `0x17` and the following little-endian eight-byte outer size is `45`. Copy only the object's first four key bytes from the clean Steam object to the EA object. Derive the target from the user's clean Steam payload; do not assume another person's key value applies.
5. Recompress the modified EA payload with zlib. Keep the first 24 decrypted NXDSM wrapper bytes, append the compressed stream, and pad the plaintext to a multiple of 16 before AES encryption. The QKR's logical data length is `24 + compressed_length`, excluding AES padding.
6. Decrypt the clean Steam `QKRHMYXE`. In the observed one-record layout, `+0x104` is record count `1`, the record starts at `+0x108`, its data length is at `+0x10C`, and its data CRC is at `+0x110`. Write the new logical NXDSM length and CRC. The CRC32 uses polynomial `0xEDB88320` and initial seed `0xAF6D87D2`; compute it over decrypted NXDSM bytes up to the logical length. Recompute the QKR integrity CRC over bytes `[0,0x100)` and then `[0x104,end)`, chaining the first result as the seed, and store it at `+0x100`. Encrypt QKR again.

`convert.ps1` stages this transformation but does not install it. It assumes the observed layout and stops if the account record or QKR count differs. If it stops, inspect the format rather than forcing offsets.

## Verification before an in-game test

- Independently decrypt and decompress the candidate. Verify that expanded length matches its wrapper and the account ID matches the clean Steam save.
- Compare the expanded EA source and candidate: differences should be confined to the eight-byte account ID and four-byte enclosing object key. Some positions within those ranges may already match.
- Verify the candidate QKR CRC and that its stored logical NXDSM length and data CRC match the candidate.
- Confirm that the candidate files are installed under Steam's **full** `savegame@profile#...` names, with the game closed and originals backed up.

The earlier account-ID-only candidate passed offline checks but failed in-game. Only a title-screen load and progress inspection establishes acceptance. If accepted, preserve the game's own rewritten pair as the working backup. If rejected, restore the clean Steam pair and document the exact first screen and candidate hashes without publishing account IDs or save bytes.
