

# RetroTuneFPC

**RetroTuneFPC** is a standalone audio playback engine and class library written in pure **Free Pascal (FPC)** for retro game music, chiptunes, tracker modules, MIDI / General MIDI, and digital audio formats.

The project is based on and ported from the audio engine and decoder codebase of [RetroMul](https://github.com/HemulGM/RetroMul) — a cross-platform, extendable multi-emulator written in Delphi FMX.

Designed for seamless integration into Free Pascal and Lazarus applications, RetroTuneFPC handles hardware sound chip emulation, module parsing, and audio decoding natively—**requiring zero external DLLs, shared libraries, or third-party dependencies**.

## Key Features

* **100% Pure Free Pascal:** Self-contained codebase with no external C/C++ binaries or system-specific audio library dependencies.
* **Comprehensive Retro Hardware Emulation:** Accurate playback of sound chips across classic home computers and consoles (AY-3-8910 / YM2149F, Yamaha FM OPL2/OPL3/OPN/OPNA/OPL4, MOS 6581/8580 SID, Nintendo 2A03/APU, Sony SPC700, Philips SAA1099, Atari POKEY, Sega AICA, and more).
* **Wide Format Coverage:** Supports **87 file extensions** spanning console rips, tracker modules, register dumps, disk/tape images, General MIDI, and standard compressed/uncompressed audio.
* **Built-in Containers & Archives:** Reads tracks directly from ZX Spectrum disk images (`.trd`, `.scl`), tape images (`.tap`), and multi-chip containers (`.ts`, `.mtc`, `.minidsf`).

---

## Supported Formats (87 Extensions)

### 1. Video Game Consoles & Arcade

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.nsfe` | Extended Nintendo Sound Format | Extended NSF container supporting per-track titles, durations, and metadata tags |
| `.nsf` | Nintendo Sound Format | Music rip (6502 code + 2A03/APU register writes) for NES / Famicom |
| `.nsf2` | Nintendo Sound Format 2 | Enhanced NSF specification with IRQ support and extended metadata |
| `.spc` | Super Nintendo SPC | Sony SPC700 sound processor state and 64 KB audio RAM dump for SNES |
| `.hes` | PC Engine HES | Music rip (HuC6280 code + audio data) for NEC PC Engine / TurboGrafx-16 |
| `.gbs` | Game Boy Sound | Music rip (Z80/LR35902 code + register data) for Nintendo Game Boy |
| `.kss` | MSX / Sega Master System KSS | Music rip (Z80 code) for MSX home computers and Sega Master System / Game Gear |
| `.vgm` | Video Game Music | High-precision streaming sound chip command log for consoles and arcade systems |
| `.vgz` | Compressed Video Game Music | GZip-compressed VGM file |
| `.xgm` | Mega Drive XGM / XGM2 | Optimized VGM stream for Sega Mega Drive (YM2612 + SN76489 + 4 PCM channels) |
| `.xgm2` | Mega Drive XGM2 | Improved XGM format with higher compression and Z80 driver optimizations |
| `.xgc` | Compiled Mega Drive XGM2 | Compiled binary XGM2 stream ready for direct playback by the Mega Drive driver |
| `.gym` | Mega Drive GYM | Streaming register log of YM2612 and SN76489 chips for Sega Mega Drive / Genesis |
| `.dsf` | Dreamcast Sound Format | Music rip (ARM7 code + AICA sound chip data) from Sega Dreamcast games |
| `.minidsf` | Dreamcast Sound Format (shared libraries) | Compact DSF track referencing a shared sample/driver library (`.dsflib`) |

### 2. ZX Spectrum — AY/YM Tracker Modules & Containers

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.pt3` | Pro Tracker 3 / TurboSound | De facto standard for compiled 3-channel (and 6-channel TS) AY modules on ZX Spectrum |
| `.pt2` | Pro Tracker 2 | Compiled AY module from Pro Tracker 2.1 / 2.4 (ZX Spectrum) |
| `.pt1` | Pro Tracker 1 | Compiled AY module from the first release of Pro Tracker 1.x (ZX Spectrum) |
| `.psc` | Pro Sound Creator | Compiled AY module from Pro Sound Creator by E-Mage (ZX Spectrum) |
| `.psm` | Pro Sound Maker | Compiled AY module from Pro Sound Maker by Dexus / Team V (ZX Spectrum) |
| `.asc` | ASC Sound Master | Compiled AY module from ASC Sound Master versions `1.xx`–`2.xx` |
| `.as0` | ASC Sound Master 0 | Compiled AY module from early ASC Sound Master versions (`0.xx`) |
| `.stc` | Sound Tracker | Classic compiled AY module from the original Sound Tracker 1.x (ZX Spectrum) |
| `.zxs` | Sound Tracker | Alternative file extension for compiled Sound Tracker 1.x modules |
| `.st1` | Sound Tracker editor | Uncompiled (working) AY module from the original Sound Tracker 1.x editor |
| `.st3` | Sound Tracker 3 compilation | Recompiled Sound Tracker module processed by KSA's S.T. Rec++ utility |
| `.stp` | Sound Tracker Pro | Compiled AY module from Sound Tracker Pro by KSA Software |
| `.s` | Sound Tracker editor | Single-letter TR-DOS extension for uncompiled Sound Tracker 1.x modules or samples |
| `.sqt` | SQ-Tracker | Compiled AY module from the Czech SQ-Tracker by Proxima Software (ZX Spectrum) |
| `.ftc` | Fast Tracker | Compiled AY module from Digital Reality's Fast Tracker (ZX Spectrum) |
| `.gtr` | Global Tracker | Compiled AY module from Global Tracker by Global Corporation (ZX Spectrum) |
| `.txt` | Vortex Tracker text module | Human-readable INI-style project format for Vortex Tracker II (AY/YM) |
| `.ts` | TurboSound container | 6-channel AY music container combining two 3-channel modules for ZX Spectrum |
| `.mtc` | Multitrack audio container | ZXTune multi-device container for synchronized playback of heterogeneous modules (e.g., TSFM) |
| `.fur` | Furnace (AY only) | Module from the modern multi-system Furnace chiptune tracker (AY chip playback) |

### 3. AY/YM Streaming Register Dumps

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.debugay` | AY text register dump | Human-readable ASCII frame-by-frame dump of all 14 AY/YM registers for debugging |
| `.psg` | AY register log | Uncompressed binary streaming log of AY-3-8910 / YM2149 register writes |
| `.ym` | ST Sound YM | LHA-compressed YM2149F register dump supporting Atari ST effects (Digi-drums, SID-voice) |
| `.vtx` | VTX AY/YM | LHA-compressed AY/YM register dump with metadata and stereo layout settings (Vortex Tracker) |
| `.ayc` | CPC AYC | Compact compressed per-register AY-3-8912 dump for Amstrad CPC |

### 4. ZX Spectrum — Digital (Sample-Based) Trackers

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.chi` | Chip Tracker | 4-channel digital sample module for ZX Spectrum (AY, Covox, SounDrive output) |
| `.dmm` | Digital Music Maker | 3-channel digital module for ZX Spectrum 128K with real-time effects (AY / SounDrive) |
| `.dst` | Digital Studio | 3-channel digital sample module for ZX Spectrum 128K (AY, Covox, SounDrive, DMA) |
| `.sqd` | SQ Digital Tracker | 4-channel digital module designed for Scorpion ZS-256 and SounDrive DAC |
| `.str` | Sample Tracker | 3-channel digital module for ZX Spectrum (Beeper, AY, Covox, SounDrive output) |
| `.et1` | Extreme Tracker | 4-channel digital sample module for ZX Spectrum and SounDrive (v1.x) |
| `.pdt` | ProDigiTracker | 4-channel digital module supporting expanded RAM (up to 512 KB) and SounDrive |
| `.d` | Extreme Tracker | Single-letter TR-DOS extension for Extreme Tracker v1.x digital modules |
| `.m` | Extreme / ProDigiTracker | Single-letter TR-DOS extension for Extreme Tracker or ProDigiTracker modules |

### 5. ZX Spectrum / SAM Coupé — Philips SAA1099 & Media Images

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.sng` | SAM Coupe E-Tracker / SAA1099 | Uncompiled E-Tracker project module for the 6-channel Philips SAA1099 sound chip |
| `.cop` | E-Tracker / SAA1099 | Compiled 6-channel E-Tracker module for the SAA1099 chip (SAM Coupé / ZX Spectrum) |
| `.etc` | E-Tracker / SAA1099 | Alternative extension for compiled E-Tracker modules (E-Tracker Compiled) |
| `.tap` | Spectrum tape with E-Tracker music | ZX Spectrum cassette tape image containing an E-Tracker (SAA1099) music module |
| `.trd` | TR-DOS disk image | Sector-level TR-DOS floppy disk image (ZX Spectrum) containing music files |
| `.scl` | SINCLAIR disk archive | Compact TR-DOS disk archive (ZX Spectrum) stripped of empty sectors |

### 6. FM Synthesis: TurboFM, MSX MoonBlaster & PC AdLib / OPL

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.tf0` | TFM Music Maker 0.1–1.2 | Source module from early TFM Music Maker versions for YM2203 chips (TurboSound FM) |
| `.tfe` | TFM Music Maker 1.3+ | Source module from modern TFM Music Maker versions (YM2203 / TurboSound FM) |
| `.tfc` | TurboFM Compiled | Compiled 6-channel FM module for the TurboSound FM sound card (2 × YM2203) |
| `.tfd` | TurboFM Dump | Frame-by-frame register stream dump of dual YM2203 FM chips (TurboSound FM) |
| `.mbm` | MoonBlaster 1.4 | Classic MSX FM tracker module (YM2413 / Y8950 chips) |
| `.mwm` | MoonBlaster Wave | MoonBlaster for MoonSound module combining FM and PCM samples (OPL4 / YMF278B) |
| `.mfm` | MoonBlaster FM | FM-only module from MoonBlaster for MoonSound (OPL4 / YMF278B) on MSX |
| `.imf` | id Software AdLib IMF (700 Hz) | Streaming OPL2 (AdLib) FM register dump used in classic id Software games |
| `.wlf` | id Software AdLib IMF(WLF) (700 Hz) | Wolfenstein 3D variant of the 700 Hz IMF register dump format |
| `.dro` | DOSBox RAW OPL | Raw OPL2 / Dual OPL2 / OPL3 FM register capture generated by DOSBox |

### 7. Atari XL/XE & Commodore 64

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.d15` | Atari MPT 15 kHz sample bank | 15 kHz digitized sample bank for Music ProTracker on 8-bit Atari XL/XE |
| `.md1` | Atari Music ProTracker with samples | 4-channel Music ProTracker module with embedded samples for Atari XL/XE |
| `.sap` | Atari SAP | Streaming music rip (6502 code + POKEY register writes) for 8-bit Atari systems |
| `.rmt` | Raster Music Tracker | Cross-platform tracker module targeting the Atari XL/XE POKEY sound chip |
| `.sid` | SID / Commodore 64 (PSID) | Music rip (6510 code + MOS 6581/8580 SID register writes) for Commodore 64 |

### 8. Commodore Amiga & PC Trackers

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| .mod | Amiga SoundTracker / ProTracker MOD | Classic 4-channel (and multi-channel) sample-based module for Commodore Amiga |
| .xm | FastTracker II XM | Multi-channel Extended Module with instrument envelopes for PC |
| .fc | Future Composer | Synthesized chiptune module from Jochen Hippel's Future Composer on Amiga |
| .fc13 | Future Composer 1.0-1.3 | Module from early Future Composer versions (1.0–1.3) identified by the SMOD header |
| .fc14 | Future Composer 1.4 | Module from Future Composer 1.4 featuring custom waveform tables (FC14 header) |
| .smod | Future Composer (SMOD) | Alternative extension for Future Composer 1.0–1.3 modules (SMOD signature) |
| .ahx | Amiga AHX | Synthesized SID-style chiptune music for Commodore Amiga (4 channels) |
| .hvl | HivelyTracker | Extended successor to AHX for PC/Amiga (up to 16 channels, stereo panning, ring modulation) |

### 9. Standard Audio & MIDI

| Extension | Format Name | Description |
| :--- | :--- | :--- |
| `.wav` | Wave audio (PCM / IEEE Float) | Standard RIFF WAVE audio container supporting uncompressed PCM and IEEE Float |
| `.mp3` | MPEG Layer III | Ubiquitous lossy compressed audio format (MPEG-1/2 Audio Layer III) |
| `.flac` | FLAC mono / stereo | Free Lossless Audio Codec for bit-perfect audio compression |
| `.ogg` | OGG Vorbis | Open-source lossy compressed audio format inside an Ogg container |
| `.qoa` | Quite OK Audio | Fast, simple fixed-bitrate lossy audio codec (3.2 bits per sample) |
| `.mid` | Standard MIDI File / General MIDI | Standard MIDI sequence file containing note and controller events |
| `.midi` | Standard MIDI File / General MIDI | Four-letter file extension variant for Standard MIDI Files |
| `.rmi` | RIFF MIDI / General MIDI | Standard MIDI file wrapped inside a Windows RIFF multimedia container |
| `.kar` | MIDI karaoke (audio) | MIDI file with embedded synchronized lyric metadata for karaoke playback |




