# VibeSurround

A macOS menu bar app that plays the Mac's sound through a virtual 7.1.4 room on headphones: Atmos and 5.1 as they are, stereo upmixed.

- `tools/vibesurround/`: the menu bar app; `card/` is its sound card (a modified BlackHole, GPL-3.0)
- `tools/steer/`: the engine, and Settings (the room tuner)
- `resources/`: the rooms, the head measurements, icons, Info.plists
- `installer/`: the app installer's scripts
- `VERSION`: version and build number
- `./build.sh`: builds and signs everything into `build/<version>/`; installs nothing

Before this is public or given out: check the licences of the head measurements (`hrir*.bin`, from SADIE II and KEMAR) and the
room files, add a licence for the app, sign the installers and notarise.
