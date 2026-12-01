NOT THE LAST CARETAKER - co-op mod for The Last Caretaker (unofficial, 2 players, beta)
Game version 0.8.5.651027

INSTALL (both players)
1. Install "UE4SS for The Last Caretaker":
   https://www.nexusmods.com/thelastcaretaker/mods/4
2. Extract this zip into:  <game folder>\Voyage\Binaries\Win64
   "Play Coop.bat" must end up next to VoyageSteam-Win64-Shipping.exe

PLAY
1. Close the game on both PCs.
2. Both run "Play Coop.bat".
   - One picks Host and chooses the save to play.
   - The other picks Join and types the host's IP address.
   - Same password for both, any name you like.
3. The friend receives the save automatically, in a separate slot.
4. When the window says [ONLINE], start the game and load the slot it tells you.
   Never "New game". Keep the window open while you play.

Not on the same Wi-Fi? Use a VPN (Radmin VPN, Tailscale, Hamachi) and the IP it gives to the host.

PROBLEMS
- Never [ONLINE]: check password and IP; on the host allow TCP port 27015 in the firewall.
- "DIFFERENT MOD VERSIONS": install the same zip on both PCs.
- "Game already open: save not updated": close the game before running Play Coop.
- You see different things: you did not load the same save.
- Did you use an old version? Delete ue4ss\Mods\MultiplayerSync

GOOD TO KNOW
- Not shared yet: backpacks, crafting machines, quests, weather, building, some enemies.
- The friend starts with a copy of the host's character and backpack.
- Old saves replaced by the mod are kept in the folder coop_backups.
- Uninstall: delete ue4ss\Mods\LastCaretakerCoop, "Play Coop.bat" and CoopBridge.ps1
