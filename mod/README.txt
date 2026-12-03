NOT THE LAST CARETAKER - co-op mod for The Last Caretaker (unofficial, 2 players, beta)
Game version 0.8.5.651027

INSTALL (both players)
1. Install "UE4SS for The Last Caretaker":
   https://www.nexusmods.com/thelastcaretaker/mods/4
2. Extract this zip into:  <game folder>\Voyage\Binaries\Win64
   The folder "Launcher" must end up next to VoyageSteam-Win64-Shipping.exe

PLAY
1. Close the game on both PCs and open Launcher\NotTheLastCaretaker.exe.
   Same password for both, any name you like.
2. The host picks the save and presses Host.
3. The friend presses Join next to the host's name, or the host presses Invite.
   Not in the list? Type the host's address or invite code and press Join.
4. When you are connected the game starts and loads the save by itself.
   Keep the launcher open while you play.
If Windows asks, allow the launcher on private networks: that is how friends find each other.

Not on the same Wi-Fi? Use a VPN: with Hamachi or Radmin you appear in each other's list,
with Tailscale use the invite code.
"Play Coop.bat" still works without the launcher.

PROBLEMS
- Never connected: check the password; on the host allow TCP port 27015 in the firewall.
- "Different mod versions": press Update in the launcher on both PCs.
- "Different game versions": update the game on both PCs.
- "Game already open: save not updated": close the game before you connect.
- You see different things: you did not load the same save.
- Did you use an old version? Delete ue4ss\Mods\MultiplayerSync

GOOD TO KNOW
- Not shared yet: backpacks, quests, building. Monsters always chase the host on the host's PC.
- The friend starts with a copy of the host's character and backpack.
- Old saves replaced by the mod are kept in the folder coop_backups.
- Uninstall: delete ue4ss\Mods\LastCaretakerCoop, the Launcher folder, "Play Coop.bat" and CoopBridge.ps1
