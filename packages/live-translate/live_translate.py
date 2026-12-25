"""Live speech -> Simplified Chinese translation in the terminal.

See README.md beside this file for the two passes it runs and for usage.
"""

import argparse
import asyncio
import base64
import contextlib
import io
import json
import os
import ssl
import sys
import time
import wave
from dataclasses import dataclass, field
from pathlib import Path

import certifi
import websockets
from openai import AsyncOpenAI
from rich.console import Console, Group
from rich.live import Live
from rich.text import Text

RATE = 24000  # Realtime API pcm16 input rate
BYTES_PER_MS = RATE * 2 // 1000
CHUNK_MS = 100
CHUNK_BYTES = BYTES_PER_MS * CHUNK_MS
KEEP_AUDIO_MS = 120_000  # longest utterance the live pass can re-transcribe

# The language tag comes first so it can be split off while the rest streams.
SYSTEM_PROMPT = (
    "You are a live interpreter. The user message is a speech-recognition "
    "transcript in any language; it may contain recognition errors or be a "
    "sentence fragment. Reply in exactly this format:\n"
    "<ISO 639-1 code of the source language>|<natural Simplified Chinese translation>\n"
    "Translate the intended meaning. If the source is already Chinese, give it "
    "back in Simplified Chinese with obvious recognition errors fixed. "
    "Output nothing else."
)
PARTIAL_NOTE = (
    " The speaker is still mid-sentence: translate only what has been said so "
    "far, without guessing how it ends."
)


def split_tagged(raw: str) -> tuple[str, str]:
    head, sep, rest = raw.partition("|")
    if sep and len(head) <= 8:
        return head.strip(), rest.strip()
    # Tag not seen yet: hide what is probably a partial tag.
    return "", ("" if len(raw) <= 8 else raw.strip())


@dataclass
class Segment:
    start_ms: int | None = None
    live_src: str = ""  # provisional, from the live pass
    live_raw: str = ""
    src: str = ""  # final transcript
    raw: str = ""  # final translation, "lang|translation"
    src_done: bool = False
    zh_done: bool = False
    started: float = field(default_factory=time.time)

    @property
    def lang(self) -> str:
        return split_tagged(self.raw)[0] or split_tagged(self.live_raw)[0]

    @property
    def zh(self) -> str:
        return split_tagged(self.raw)[1]

    @property
    def live_zh(self) -> str:
        return split_tagged(self.live_raw)[1]


class App:
    def __init__(self, args):
        self.args = args
        self.console = Console()
        self.client = AsyncOpenAI()
        self.segments: dict[str, Segment] = {}
        self.order: list[str] = []
        self.history: list[tuple[str, str]] = []  # recent final (src, raw) for context
        self.status = "connecting…"
        self.live_error = ""  # of the latest live pass
        self.active: Segment | None = None  # utterance currently being spoken
        self.last_event = time.time()
        # Audio already sent to the server, aligned with its audio_start_ms clock.
        self.audio = bytearray()
        self.audio_base_ms = 0
        self.log = Path(args.log) if args.log else None
        self.live: Live | None = None

    # ---------- display ----------
    def seg(self, item_id: str) -> Segment:
        if item_id not in self.segments:
            self.segments[item_id] = Segment()
            self.order.append(item_id)
        return self.segments[item_id]

    def render_seg(self, s: Segment) -> Text:
        t = Text()
        tag = (s.lang or self.args.lang or "··")[:2].upper()
        t.append(f"{tag} ", style="bold cyan")
        if s.src_done:
            t.append(s.src, style="cyan")
        elif s.live_src:
            t.append(s.live_src, style="italic dim cyan")
        else:
            t.append("…", style="dim cyan")
        t.append("\n")
        t.append("中 ", style="bold yellow")
        # The streaming final replaces the provisional text only once it has
        # caught up, so the line never shrinks back mid-utterance.
        if s.zh_done or (s.zh and len(s.zh) >= len(s.live_zh)):
            t.append(s.zh, style="bold white" if s.zh_done else "white")
        elif s.live_zh:
            t.append(s.live_zh, style="italic dim white")
        elif s.src_done:
            t.append("…", style="dim")
        return t

    def refresh(self):
        self.live.update(self.render())

    def flush_done(self):
        # Finished segments at the head of the queue leave the live area and
        # become permanent scrollback, so the redraw region stays small.
        while self.order and self.segments[self.order[0]].zh_done:
            s = self.segments.pop(self.order.pop(0))
            if s.src:
                self.live.console.print(self.render_seg(s))
                self.live.console.print()

    def render(self) -> Group:
        parts = [self.render_seg(self.segments[i]) for i in self.order]
        dot = "[bold red]●[/]" if self.active else "[dim]○[/]"
        line = Text.from_markup(f"{dot} [dim]{self.status}[/]")
        parts.append(line.append(self.live_error, style="red"))
        return Group(*parts)

    # ---------- audio sources ----------
    async def mic_chunks(self, q: asyncio.Queue):
        import numpy as np
        import sounddevice as sd

        loop = asyncio.get_running_loop()
        device = self.args.device
        if device is not None and device.isdigit():
            device = int(device)

        def open_stream(rate):
            def cb(indata, frames, t, status):
                x = indata[:, 0]
                if rate != RATE:
                    n = int(len(x) * RATE / rate)
                    x = np.interp(np.linspace(0, len(x) - 1, n), np.arange(len(x)), x)
                pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
                loop.call_soon_threadsafe(q.put_nowait, pcm)

            return sd.InputStream(
                samplerate=rate,
                channels=1,
                dtype="float32",
                blocksize=int(rate * CHUNK_MS / 1000),
                device=device,
                callback=cb,
            )

        try:
            stream = open_stream(RATE)
        except sd.PortAudioError:
            native = int(sd.query_devices(device, "input")["default_samplerate"])
            stream = open_stream(native)
        with stream:
            await asyncio.Event().wait()

    async def stdin_chunks(self, q: asyncio.Queue):
        # Paced to real time so a file behaves like a live stream; a live pipe
        # arrives at real time anyway and is never delayed.
        loop = asyncio.get_running_loop()
        t0, sent = time.monotonic(), 0
        while True:
            data = await loop.run_in_executor(None, sys.stdin.buffer.read, CHUNK_BYTES)
            if not data:
                await q.put(None)
                return
            await q.put(data)
            sent += len(data)
            ahead = sent / (BYTES_PER_MS * 1000) - (time.monotonic() - t0)
            if ahead > 0:
                await asyncio.sleep(ahead)

    def record(self, chunk: bytes):
        self.audio += chunk
        excess = len(self.audio) - KEEP_AUDIO_MS * BYTES_PER_MS
        if excess > 0:
            excess -= excess % 2
            del self.audio[:excess]
            self.audio_base_ms += excess // BYTES_PER_MS

    def audio_since(self, start_ms: int) -> bytes:
        off = max(0, (start_ms - self.audio_base_ms) * BYTES_PER_MS)
        return bytes(self.audio[off - off % 2 :])

    # ---------- translation ----------
    def messages(self, text: str, partial: bool) -> list[dict]:
        msgs = [{"role": "system", "content": SYSTEM_PROMPT + (PARTIAL_NOTE if partial else "")}]
        for src, raw in self.history[max(0, len(self.history) - self.args.context) :]:
            msgs += [{"role": "user", "content": src}, {"role": "assistant", "content": raw}]
        msgs.append({"role": "user", "content": text})
        return msgs

    async def translate_final(self, s: Segment):
        error = None
        try:
            stream = await self.client.chat.completions.create(
                model=self.args.model,
                messages=self.messages(s.src, False),
                stream=True,
                temperature=0.2,
            )
            async for chunk in stream:
                if chunk.choices and chunk.choices[0].delta.content:
                    s.raw += chunk.choices[0].delta.content
                    self.refresh()
        except Exception as e:
            error = str(e)
            s.raw = f"{s.lang}|{s.zh or s.live_zh} [translation error: {e}]"
        s.zh_done = True
        self.last_event = time.time()
        if error is None:
            self.history.append((s.src, s.raw.strip()))
        if self.log:
            rec = {"t": s.started, "lang": s.lang, "src": s.src, "zh": s.zh}
            if error is not None:
                rec["error"] = error
            with self.log.open("a", encoding="utf-8") as f:
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        self.flush_done()
        self.refresh()

    async def live_pass(self, s: Segment):
        pcm = self.audio_since(s.start_ms)
        if len(pcm) < BYTES_PER_MS * 600:
            return
        buf = io.BytesIO()
        with wave.open(buf, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm)
        kw = {"language": self.args.lang} if self.args.lang else {}
        tr = await self.client.audio.transcriptions.create(
            model=self.args.live_asr_model,
            file=("live.wav", buf.getvalue()),
            **kw,
        )
        text = tr.text.strip()
        if s.src_done or not text:
            return
        s.live_src = text
        self.refresh()
        resp = await self.client.chat.completions.create(
            model=self.args.model,
            messages=self.messages(text, True),
            temperature=0.2,
        )
        if not s.src_done:
            s.live_raw = resp.choices[0].message.content or ""
            if self.args.debug:
                self.live.console.print(
                    f"[dim]live {len(pcm) // BYTES_PER_MS}ms: {text} → {s.live_raw}[/]"
                )
            self.refresh()

    async def live_loop(self):
        while True:
            await asyncio.sleep(self.args.live_interval)
            s = self.active
            if s is None or s.src_done:
                continue
            try:
                await self.live_pass(s)
                self.live_error = ""
            except Exception as e:
                # The final pass still translates the utterance.
                self.live_error = f" · live pass failed: {e}"
            self.refresh()

    # ---------- realtime session ----------
    async def run(self):
        url = "wss://api.openai.com/v1/realtime?intent=transcription"
        headers = {"Authorization": f"Bearer {os.environ['OPENAI_API_KEY']}"}
        transcription = {"model": self.args.asr_model}
        if self.args.lang:
            transcription["language"] = self.args.lang
        session = {
            "type": "session.update",
            "session": {
                "type": "transcription",
                "audio": {
                    "input": {
                        "format": {"type": "audio/pcm", "rate": RATE},
                        "noise_reduction": {"type": self.args.noise},
                        "transcription": transcription,
                        "turn_detection": {
                            "type": "server_vad",
                            "silence_duration_ms": self.args.silence_ms,
                        },
                    }
                },
            },
        }
        q: asyncio.Queue = asyncio.Queue()
        tasks: set[asyncio.Task] = set()
        # The openai SDK already verifies against certifi; the websocket uses
        # the same bundle so both connections trust the same roots on every host.
        tls = ssl.create_default_context(cafile=certifi.where())

        with Live(self.render(), console=self.console, refresh_per_second=15) as live:
            self.live = live
            async with websockets.connect(
                url, additional_headers=headers, max_size=None, ssl=tls
            ) as ws:
                await ws.send(json.dumps(session))
                lang = self.args.lang or "auto-detect"
                self.status = f"listening · {lang} → 中文 · Ctrl-C to quit"
                self.refresh()

                async def sender():
                    while True:
                        chunk = await q.get()
                        last = chunk is None
                        if last:
                            # Trailing silence, longer than the pause VAD
                            # waits for, lets it close the final turn.
                            chunk = b"\0" * (BYTES_PER_MS * (self.args.silence_ms + 500))
                            self.status = "input ended, finishing…"
                        self.record(chunk)
                        await ws.send(
                            json.dumps(
                                {
                                    "type": "input_audio_buffer.append",
                                    "audio": base64.b64encode(chunk).decode(),
                                }
                            )
                        )
                        if last:
                            self.refresh()
                            return

                async def receiver():
                    async for raw in ws:
                        ev = json.loads(raw)
                        typ = ev.get("type", "")
                        self.last_event = time.time()
                        if self.args.debug and not typ.endswith(".delta"):
                            live.console.print(f"[dim]event {typ} {ev.get('error') or ''}[/]")
                        if typ == "input_audio_buffer.speech_started":
                            s = self.seg(ev["item_id"])
                            s.start_ms = ev["audio_start_ms"]
                            self.active = s
                        elif typ == "input_audio_buffer.speech_stopped":
                            self.active = None
                        elif typ == "conversation.item.input_audio_transcription.completed":
                            s = self.seg(ev["item_id"])
                            s.src = ev["transcript"].strip()
                            s.src_done = True
                            if s.src:
                                t = asyncio.create_task(self.translate_final(s))
                                tasks.add(t)
                                t.add_done_callback(tasks.discard)
                            else:
                                s.zh_done = True
                                self.flush_done()
                        elif typ == "conversation.item.input_audio_transcription.failed":
                            s = self.seg(ev["item_id"])
                            s.src, s.src_done, s.zh_done = "[transcription failed]", True, True
                            self.flush_done()
                        elif typ == "error":
                            live.console.print(f"[red]API error:[/] {ev.get('error')}")
                        self.refresh()

                source = self.stdin_chunks(q) if self.args.stdin else self.mic_chunks(q)
                workers = [asyncio.create_task(c) for c in (source, sender(), receiver())]
                if self.args.live_interval > 0:
                    workers.append(asyncio.create_task(self.live_loop()))
                src_task, send_task, recv_task = workers[:3]
                try:
                    if self.args.stdin:
                        waiting = {src_task, send_task, recv_task}
                        while not send_task.done():
                            done, waiting = await asyncio.wait(
                                waiting, return_when=asyncio.FIRST_COMPLETED
                            )
                            for t in done:
                                t.result()
                            if recv_task in done:
                                break
                        # Wait for the server to go quiet and translations to drain.
                        deadline = time.time() + 60
                        while time.time() < deadline and not recv_task.done():
                            idle = time.time() - self.last_event
                            pending = tasks or any(not s.zh_done for s in self.segments.values())
                            if idle > 3 and not pending:
                                break
                            await asyncio.sleep(0.2)
                    else:
                        done, _ = await asyncio.wait(workers, return_when=asyncio.FIRST_COMPLETED)
                        for t in done:
                            t.result()
                    if recv_task.done():
                        recv_task.result()
                        sent_all = send_task.done()
                        src_task.cancel()
                        send_task.cancel()
                        if tasks:
                            await asyncio.wait(tasks, timeout=60)
                        if not sent_all or self.segments:
                            sys.exit("live-translate: the server closed the session")
                finally:
                    for t in workers:
                        t.cancel()


def main():
    p = argparse.ArgumentParser(
        prog="live-translate",
        description="Live speech → Simplified Chinese translation (OpenAI)",
    )
    p.add_argument(
        "--lang", help="pin source language as ISO 639-1 code (e.g. tr); default auto-detect"
    )
    p.add_argument("--device", help="input device name or index (see --list-devices)")
    p.add_argument("--list-devices", action="store_true")
    p.add_argument("--stdin", action="store_true", help="read raw s16le 24kHz mono PCM from stdin")
    p.add_argument(
        "--model", default="gpt-4.1-mini", help="translation model (default: %(default)s)"
    )
    p.add_argument("--asr-model", default="gpt-4o-transcribe", help="final transcription model")
    p.add_argument(
        "--live-asr-model",
        default="gpt-4o-mini-transcribe",
        help="transcription model for the provisional live pass",
    )
    p.add_argument(
        "--live-interval",
        type=float,
        default=1.0,
        help="seconds between provisional updates while speaking (0 disables)",
    )
    p.add_argument(
        "--silence-ms", type=int, default=500, help="pause length that ends an utterance"
    )
    p.add_argument(
        "--noise",
        default="near_field",
        choices=["near_field", "far_field"],
        help="noise reduction: near_field (headset) / far_field (laptop mic, room)",
    )
    p.add_argument(
        "--context", type=int, default=4, help="previous utterances sent as translation context"
    )
    p.add_argument("--log", help="append JSONL transcript+translation to this file")
    p.add_argument("--debug", action="store_true", help="print realtime API events")
    args = p.parse_args()

    if args.list_devices:
        import sounddevice as sd

        print(sd.query_devices())
        return
    if not os.environ.get("OPENAI_API_KEY"):
        sys.exit("OPENAI_API_KEY is not set")
    with contextlib.suppress(KeyboardInterrupt):
        asyncio.run(App(args).run())


if __name__ == "__main__":
    main()
