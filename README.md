# VibeSurround

A macOS menu bar app that plays the Mac's sound through a virtual 7.1.4 room on headphones: Atmos and 5.1 as they are, stereo upmixed.

![YouTube in Safari, upmixed from stereo to 7.1.4 on headphones, with the VibeSurround menu and room view open](docs/youtube.jpg)

*A stereo YouTube video in Safari, upmixed to 7.1.4 on headphones. It works with whatever the Mac plays: YouTube, Apple Music, films in the TV app, and more.*

The menu shows what each speaker is playing, and every app keeps its own volume trim. The room view shows where the sounds are around you, coloured from bass (red) to treble (blue).

![The VibeSurround menu and the room view, close up](docs/panels.png)

## What is in here

- `tools/vibesurround/`: the menu bar app; `card/` is its sound card (a modified BlackHole, GPL-3.0)
- `tools/steer/`: the engine, and Settings (the room tuner)
- `resources/`: the rooms, the head measurements, icons, Info.plists
- `installer/`: the app installer's scripts
- `VERSION`: version and build number
- `./build.sh`: builds and signs everything into `build/<version>/`; installs nothing

Before this is public or given out: check the licences of the head measurements (`hrir*.bin`, from SADIE II and KEMAR) and the
room files, add a licence for the app, sign the installers and notarise.
