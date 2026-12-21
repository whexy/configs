# live-translate

Translates speech into Simplified Chinese in the terminal while people talk.
The source language is auto-detected. While someone speaks, a dim provisional
line is re-transcribed and re-translated about once a second. At each pause,
OpenAI Realtime transcription closes the utterance, and its streamed
translation replaces the provisional line.

`dotfiles.desktop.liveTranslate` installs it with the home's
`openai-api-key` agenix secret.

```sh
live-translate                    # default microphone, auto-detect
live-translate --lang tr          # pin the source language
live-translate --list-devices
live-translate --device BlackHole # audio playing on this Mac
live-translate --log talk.jsonl   # keep a transcript
```

`--stdin` reads raw s16le 24 kHz mono PCM and paces it at real time, so a
recording plays back like live speech. `--debug` prints the Realtime events
and each provisional pass.

## Audio playing on a Mac

macOS cannot record its own output. Install a loopback device with
`brew install blackhole-2ch`, create a Multi-Output Device of the speakers
and BlackHole 2ch in Audio MIDI Setup, make it the output, and pass
`--device BlackHole`. The first run asks for the terminal's microphone
permission.
