# The VibeSurround sound card (3.0)

A virtual 12-channel (7.1.4), 48 kHz output for macOS. It has no input, so macOS shows no microphone icon:
the sound goes to VibeSurround through private shared memory. Since 3.0 it also takes undecoded Dolby Digital and Dolby
Digital Plus (with Atmos), as an AV receiver does, and hands the bytes over as they are.

A modified version of [BlackHole](https://github.com/ExistentialAudio/BlackHole), based on commit
`fd80bb03a7e64de91f95698acff67168d28ab195`, GPL-3.0 (`LICENSE`). Changed by the VibeSDR project in December 2026.
It is not BlackHole and is not made or supported by Existential Audio; the BlackHole name and logo are theirs.

- `BlackHole.c`: their driver with our changes (search for STEER)
- `SteerShare.h`: the shared memory, and the check of who may have the sound. `CardFeed` in `tools/steer/Core.swift`
  is the other half: change both or neither
- `build.sh <folder>`: builds and signs the card; installs nothing
- `restart-rule.sh`: goes in every installer's postinstall. Each restart of coreaudiod doubles its AirPlay entries until
  the Mac reboots, so it is restarted once per boot at most; after that the Mac has to be restarted
- `tests/`: a stand-in host, a client, a sandbox probe, the stress test and `raw.c`, the undecoded side. Sign the tests as
  `net.vibesdr.vibesurround.cardtest`: the card gives its sound to nobody else

The signature check asks the kernel (`csops`), because the Security framework does not work in the driver's sandbox.
VibeSurround must be signed with the hardened runtime, or the card refuses it.
