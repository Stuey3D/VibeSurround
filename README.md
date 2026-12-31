# VibeSurround

VibeSurround is an alternative Spatial Audio renderer for macOS. It plays your Mac's audio on a virtual 7.1.4 home cinema system in a virtual room, then sends it to your headphones as binaural stereo, which replicates the way your ears actually hear speakers in a given space.

![YouTube in Safari, upmixed from stereo to 7.1.4 on headphones, with the VibeSurround menu and room view open](docs/youtube.jpg)

*A stereo YouTube video in Safari, upmixed to 7.1.4 on headphones. It works with whatever the Mac plays: YouTube, Apple Music, films in the TV app, and more.*

The menu shows what each speaker is playing, and every app keeps its own volume trim and every pair of headphones its own bass and treble. The room view shows where the sounds are around you, coloured from bass (red) to treble (blue).

![The VibeSurround menu and the room view, close up](docs/panels.png)

## Old games, too

![Soul Blade's intro on the PlayStation, upmixed from stereo to 7.1.4, with the VibeSurround menu and room view open](docs/soulblade.jpg)

*Soul Blade on the PlayStation, running in DuckStation, on the sub-£50 SteelSeries headset. Its stereo soundtrack is upmixed to 7.1.4, and with Game mode on, VibeSurround and the wired headset add just 63 ms of delay.*

> "I've never heard a 30 year old game sound so good."

That was me, playing it with the arranged soundtrack. The snare drum has a clarity I had never heard before, the commentator stays locked in the middle, and the echoes roll away around you.

## Any headphones

The best thing is you are no longer limited to AirPods or Beats. VibeSurround is headphone agnostic and should work with most standard stereo headphones, however they connect. I have personally tested it on two polar opposites:

- **AirPods Max (2nd gen):** £500 high-end consumer Bluetooth headphones
- **SteelSeries Arctis Nova 1:** a sub-£50 wired gaming headset

With VibeSurround they perform very similarly for room feel and sound positioning. Both feel big and spacious, with that nice ear-tickling subwoofer rumble on heavy bass, such as the lobby scene in *The Matrix*.

To my ears the AirPods edge it for overall clarity, as the SteelSeries have a dip around 4 kHz that is noticeable on some songs. The measurements agree. Both dip there, but the SteelSeries dip starts lower and goes deeper:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/headphones-dark.svg">
  <img src="docs/headphones-light.svg" alt="Frequency response from 1 to 12 kHz against the Harman target curve: the SteelSeries Arctis Nova 1 dip 15 dB at 4.6 kHz, the AirPods Max 11 dB at 5.2 kHz">
</picture>

*Measured by RTINGS, data from [AutoEq](https://github.com/jaakkopasanen/AutoEq). The line at 0 is the Harman over-ear 2018 target for the SteelSeries, and the Harman-like target AutoEq uses for the newer test head the AirPods Max were measured on. I found no open data for the 2nd gen AirPods Max, so this is the 1st gen; [SoundGuys](https://www.soundguys.com/apple-airpods-max-2-vs-airpods-max-should-you-upgrade-155522/) say the same dip around 5 kHz is still there.*

So for stereo I use +5 dB of Treble on the SteelSeries, against the default +3 dB, which is based on my AirPods. VibeSurround remembers it for each pair. If I wasn't comparing the two side by side you wouldn't notice, and after a few minutes of listening you forget about it.

No promises, but I am thinking of adding an EQ alongside Bass and Treble, so you can really dive in and fix things like that dip. For now I am just enjoying how VibeSurround sounds on both.

## What it does with your sound

Multichannel audio from apps such as Apple Music and Apple TV plays as it comes, and whatever it leaves empty is filled in, as a home cinema receiver does. Atmos is left alone, 7.1 gets the heights, and 5.1 and quadraphonic have their surrounds shared between the sides and the rears, and get the heights. Stereo is upmixed to the full 7.1.4, or you can choose Passthrough and leave it alone.

The upmixer is heavily inspired by the matrix-style upmixers built into home cinema receivers. It doesn't just stick a couple of speakers in a virtual room and call it done. It steers the sound frequency by frequency, and picks out the out-of-phase audio too, so song harmonies that would normally just be in both ears now feel like they are wrapping around you, like they do on a real home cinema system. A lot of songs end up sounding like they were mixed in full surround, and then you look and they are just stereo, given room to breathe.

This is not a simple EQ. All the virtual speakers are time aligned and have their own equalisation, and the mix is positioned around you using a proper Head Related Transfer Function (HRTF). That simulates how your ears perceive direction at different frequencies, to give you a real sense of direction and an out-of-head feel.

## A virtual AV receiver

To your Mac, VibeSurround looks like an AV receiver. A player that can pass Dolby through sends it undecoded, and VibeSurround decodes it: Dolby Digital, Dolby Digital Plus and Dolby Digital Plus with Atmos, whose sounds are placed among the twelve speakers. The display at the top of the menu shows what is coming in, as a receiver's does. Players that decode the sound themselves work just as well, and send all twelve channels of an Atmos soundtrack.

**In Apple's TV app, turn passthrough off.** You still get the Atmos soundtrack. With it on, on macOS 27, each time you skip in a film the sound can end up to half a second late.

TrueHD and DTS cannot be decoded here: let the player do it, by turning its passthrough off.

## Make it yours

The default is a 7.1.4 home cinema with the speakers very close to the Dolby recommended layout for Atmos, just with wider front speakers. They are in a small, partially treated room, like a mixing room in a studio. There is just enough reflection and reverb to make you feel that you are in a room with speakers, but not so much that you get echo on movie dialogue or DJs talking.

This is my preference. It isn't yours, and that is why VibeSurround lets you tailor the sound exactly how you want it. Choose a room, place your speakers and configure your AV receiver. If the default HRTF doesn't work for you, and everything sounds lifeless and in your head, choose another: there are five heads to pick from. Tweak and tune to your heart's content, until your content starts giving you goosebumps by how epic it sounds.

## Needs

- A Mac with Apple silicon. Tested on an M5 Pro MacBook Pro with macOS 27; it may work on others from macOS 13, but nobody has tried yet
- Headphones, wired or Bluetooth, with their own spatial audio turned off
- Your Mac password once, for the installer

## Installing it

1. Download the `.pkg` from [Releases](https://github.com/Stuey3D/VibeSurround/releases) and open it. It is signed and checked by Apple.
2. Restart the Mac if the installer asks you to.
3. Connect your headphones, open VibeSurround from Applications and play something. It lives in the menu bar.

This is experimental free software, which I made for my own ears and am sharing in case you like it too. It comes with no warranty. If something goes wrong, open an [issue](https://github.com/Stuey3D/VibeSurround/issues) and say which Mac, macOS and headphones you have.

## Delay

The menu shows whose delay is whose, for example *63 ms VibeSurround + 144 ms Bluetooth*. Upmixing takes about 43 ms of that, as it has to listen slightly ahead. Video players are told about it and keep the picture in step. For games, turn on Game mode in the menu; wired headphones avoid the Bluetooth part.

**Is it good for games?** For most, yes: with Game mode on and wired headphones it adds about 63 ms, and I can't notice it. Turn it off for rhythm games such as Rocksmith, where you play along with what you hear. If a game has its own 3D audio for headphones, use one or the other, not both.

## Power

About 0.2 W and 7 % of one processor core while playing, measured on an M5 Pro MacBook Pro with all twelve speakers, the reflections and the room tail on. It sleeps when nothing plays.

## Removing it

Open the menu, choose More, then Uninstall VibeSurround. It takes away the app, the sound card and the settings, keeps your saved rooms if you want, and asks you to restart the Mac.

## How it came about

VibeSurround started off as an experiment to add Spatial Audio to [VibeSDR](https://github.com/Stuey3D/VibeSDR), my Software Defined Radio app. On macOS, Apple's Spatialise Stereo option wasn't available to use with VibeSDR, and I rather liked how it improved the sound of the lower quality DAB+ radio stations when I used it on iOS. I attempted to get VibeSDR on the Mac to output in a way that would allow the option to be present, but for some reason it caused random audio breakups, which I was not happy with. So I thought I'd add my own, and it is from those experiments that VibeSurround was born.

I fast realised that adding it to VibeSDR itself wasn't going to work: I'd get it sounding great when tuning on the desktop, but then it would sound poor inside VibeSDR. So in the end I decided to build it as a virtual sound card that intercepts the audio, spatialises it and then outputs it, and this is what VibeSurround is today.

It is also heavily inspired by my love of home cinema, which started all the way back in the late 90s with my first Aiwa stereo with Dolby Pro Logic. I blew that up with a bootleg recording of The Prodigy's Breathe, recorded live with mega heavy bass. I replaced it with a Kenwood home cinema system in the early 00s, hooked my PS2 up to it and played Metal Gear Solid 2 in 5.1 (although cutscenes only, the game was Pro Logic). That opening bridge jump in 5.1 is absolutely epic!

Fast forward to today and I have two full 5.1.2 Dolby Atmos systems that I love to play everything through, including one that surrounds my bed, where all my games consoles are set up. I always keep the Dolby Surround upmixer enabled, as it gives everything a real sense of space, and gives music a real live feel as the sound hits you from all angles. That is what I have tried to replicate with VibeSurround, and I believe I have achieved that.

## How it was tuned

By ear. I have spent the best part of 100 hours listening, tuning and fettling, on two very different pairs of headphones, and scrutinised every tiny detail. This is some of what it was tuned with:

- **Music, in Atmos and stereo:** thrash, nu metal, speed metal, progressive death metal, grunge, pop, old skool hip hop and gangsta rap. Busta Rhymes' *Break Ya Neck* is pretty intense: almost mono, then the big emphasised bits reach out into the room and behind you, and that is from a stereo recording.
- **Nirvana's Devonshire Mixes of *Nevermind*:** a highlight, and the ones that showed me what still needed work. They are rawer than the finished album, with a lot of boxy room in the recording, and my virtual room was adding to it. I spent a long time balancing the two, so that a real room inside a virtual one doesn't sound overblown.
- **Atmos films:** above all the Times Square scene in *The Amazing Spider-Man 2*, an incredible and slightly unsettling demo with Electro's inner dialogue swirling around your head. The work there was keeping voices clear and even wherever they are, with no sudden change of tone as they leave the centre.
- **Games and their soundtracks:** the *NieR Replicant* and *NieR:Automata* soundtracks feel even more epic with sound placed all around you. Gray Fox's death in *Metal Gear Solid* gave me goosebumps, with the huge feel of the room you fight Rex in and Snake screaming "FOX!", and that was from an old 240p YouTube video. *Soul Blade* and *Tekken 3* sounded huge in DuckStation.

## What is in here

- `tools/vibesurround/`: the menu bar app; `card/` is its sound card (a modified BlackHole, GPL-3.0)
- `tools/receiver/`: takes the undecoded sound; `openjoc-build.sh` builds the Dolby Atmos decoder
- `tools/steer/`: the engine, and Settings (the room tuner)
- `resources/`: the rooms, the head measurements, icons, Info.plists
- `installer/`: the app installer's scripts
- `licences/`: other people's licences
- `VERSION`: version and build number
- `./build.sh`: builds and signs everything into `build/<version>/`; installs nothing. Needs Xcode, and Rust for the decoder

## Licence

VibeSurround is free software under the [GNU GPL, version 3](LICENSE), with no warranty. It is not made, approved or supported by Apple or Dolby.

- The sound card is a modified version of [BlackHole](https://github.com/ExistentialAudio/BlackHole) by Existential Audio, GPL-3.0. They did not make this version and do not support it.
- The Dolby Atmos decoder is [OpenJOC](https://github.com/chyinan/OpenJOC), [Apache License 2.0](licences/OpenJOC.txt), with the small changes in `tools/receiver/openjoc.patch`.
- The head measurements (`resources/settings/hrir*.bin`) are adapted from the [SADIE II database](https://zenodo.org/records/12092466), University of York, [Apache License 2.0](licences/SADIE-II.txt): made symmetrical left to right, and repacked.
