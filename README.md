# GRID Legends EA App → Steam save research

This folder documents one successful Windows conversion of a GRID Legends profile from EA App to Steam. The converted profile reached the Steam main menu with the EA progress present. GRID Legends then wrote its own valid Steam save. This is a single observed success, so keep backups and verify your own result in-game.

The key finding was a **two-part account record** in `NXDSMWW.BWW`. Replacing its eight-byte account ID alone still produced `CONTENT NOT INSTALLED`. Replacing the four-byte key of the object enclosing that ID with the value from a clean Steam save made the same profile load. The script derives both target values from *your own* clean Steam save. It does not contain anyone's account ID.

## What to provide

- An EA App profile pair: `QKRHMYXE` and `NXDSMWW.BWW`.
- A **clean, working Steam** profile pair from the same GRID Legends installation. In Steam's `userdata/<account-folder>/1307710/remote` folder, these normally have full names `savegame@profile#QKRHMYXE` and `savegame@profile#NXDSMWW.BWW`.
- PowerShell 7 on Windows.

Keep all four save files outside this repository. Save files contain account identifiers and game history. Do not upload them, decrypted payloads, process dumps, game executables, test logs, or the output pair to GitHub.

## Stage a candidate

1. Close GRID Legends. Back up both original EA files and both working Steam files somewhere private. **Temporarily turn off Steam Cloud for GRID Legends** before replacing save files so it cannot restore the old profile during the test.
2. Make two private input folders. Copy the EA pair to one folder. Copy the clean Steam pair to the other, renaming the two copies to the short names `QKRHMYXE` and `NXDSMWW.BWW`.
3. Run from this folder, substituting your own private paths:

   ```powershell
   pwsh -File .\convert.ps1 -EaInputDirectory "C:\private\grid-ea" -SteamInputDirectory "C:\private\grid-steam" -OutputDirectory "C:\private\grid-candidate"
   ```

The script reads the source folders and writes `QKRHMYXE`, `NXDSMWW.BWW`, and `README.txt` to the output folder. It does **not** install anything into Steam. It checks that each input has one recognizable account record, copies the Steam account ID and its enclosing object key into the EA payload, recompresses and encrypts it, and updates the Steam QKR metadata for the new data file.

This public script was tested offline against preserved EA and Steam save copies: its output decrypted, decompressed, and passed the QKR CRC checks. The in-game success used the same two payload edits, but this cleaned-up public script has not been separately tested in-game.

## Test in Steam

With GRID Legends closed, copy the two candidate files into Steam's `remote` folder under the **full** names `savegame@profile#QKRHMYXE` and `savegame@profile#NXDSMWW.BWW`. Replace only those two files. Launch the game, interact with the title screen to start loading, and check that your progress appears. After the game saves, preserve a private backup of the game-written pair; that native rewrite is preferable to the staged input. Once you have verified that the new save still loads, you can turn Steam Cloud back on.

If the game reports an error, close it and restore the clean Steam pair you backed up. The script's offline checks do not guarantee in-game acceptance for another account or build.

## For an agent helping with another save

Give the agent [AGENT_GUIDE.md](AGENT_GUIDE.md) and the four private save files through a private workspace. Ask it to stage and validate a candidate, explain each payload change, and keep the originals untouched. It should derive the target account ID and outer object key from the clean Steam save, then test only a copy. Do not give it a process dump unless the simple conversion fails and further reverse engineering is needed.

## Scope of the evidence

The two save files use AES-256 ECB around a zlib-compressed, tagged payload with CRC metadata. The successful diagnostic changed only the account ID and its enclosing object key in the decoded EA payload. Other EA/Steam differences in event and progress arrays were left intact. The exact internal reason the game labels the old account-object key as missing content was not captured.
