# Save-transfer checks

Run the Lua import cases with Lua 5.4:

    lua tests/test_import.lua mod/ue4ss/Mods/LastCaretakerCoop/Scripts/save_import.lua

On Windows with Windows PowerShell, run the real bridge loopback cases using your own save copies:

    python tests/test_bridge.py --oodle-save PATH_TO_OODLE_COPY --mixed-save PATH_TO_MIXED_COPY

The fixture saves remain unchanged. Output and guest staging are written under `test-results/`.
No actual game is launched. The fixture overrides only the process name used for the running-game guard.
The running-guest cases use the fixture's own PowerShell process to exercise that
guard. They verify both peers return ONLINE, no import/autoload/backup is created,
and a gameplay message is forwarded after the skipped save negotiation. Normal
transfers and real transfer/storage failures remain covered by the other cases.

The real-game native import and a two-player gameplay session require separate game testing.
Never commit personal saves, credentials or runtime logs.
