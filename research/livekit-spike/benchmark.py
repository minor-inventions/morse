"""Benchmark 20 spoken questions per variant ('bare' and 'screen') against the deployed LiveKit Cloud agent.

Streams real synthesized speech over WebRTC to LiveKit Cloud, captures LiveKit's
built-in per-turn agent metrics (ChatMessage.metrics + per-plugin LLM/TTS/STT metrics),
and computes median (p50), slowest 10% (p90), and cost per minute.

Usage:
    uv run python benchmark.py --variants bare screen
"""

from __future__ import annotations

import argparse
import asyncio
import json
import math
import os
import statistics
import struct
import time
import urllib.request
from pathlib import Path
from typing import Any

from dotenv import load_dotenv
from livekit import api, rtc

from questions import QUESTIONS
from screen_context import count_tokens

load_dotenv()

AGENT_NAME = "morse-livekit-spike"
SAMPLE_RATE = 24000
NUM_CHANNELS = 1
FRAME_MS = 20
SAMPLES_PER_FRAME = SAMPLE_RATE * FRAME_MS // 1000  # 480 samples = 960 bytes
AUDIO_CACHE_DIR = Path(__file__).parent / ".bench-audio"
RESULTS_DIR = Path(__file__).parent / "results"

# Published Build/Ship pricing (USD) as of December 2026:
# - LiveKit Cloud agent session hosting: $0.0100 / min
# - LiveKit Inference STT (deepgram/nova-3 monolingual): $0.0048 / min
# - LiveKit Inference TurnDetector (hosted on LiveKit Cloud): $0.0000 (included)
# - LiveKit Inference TTS (inworld/inworld-tts-2-flash): $15.00 / 1M chars
# - OpenAI GPT-6 Luna (direct API): $0.10 / 1M input tokens, $0.50 / 1M output tokens
#   (cached input tokens billed at 50% discount: $0.05 / 1M if cached)
PRICE_HOSTING_PER_MIN = 0.0100
PRICE_STT_PER_MIN = 0.0048
PRICE_TTS_PER_CHAR = 15.00 / 1_000_000
PRICE_LLM_INPUT_PER_TOKEN = 0.10 / 1_000_000
PRICE_LLM_CACHED_INPUT_PER_TOKEN = 0.05 / 1_000_000
PRICE_LLM_OUTPUT_PER_TOKEN = 0.50 / 1_000_000


def frame_rms(pcm_bytes: bytes) -> float:
    n = len(pcm_bytes) // 2
    if n == 0:
        return 0.0
    samples = struct.unpack(f"<{n}h", pcm_bytes[: n * 2])
    return math.sqrt(sum(s * s for s in samples) / n)


def trim_silence(pcm: bytes, threshold: float = 180.0) -> bytes:
    """Trim leading and trailing silent 20ms frames so speech_ended_at is accurate."""
    step = SAMPLES_PER_FRAME * 2
    frames = [pcm[i : i + step] for i in range(0, len(pcm) - step + 1, step)]
    start = 0
    while start < len(frames) and frame_rms(frames[start]) < threshold:
        start += 1
    end = len(frames)
    while end > start and frame_rms(frames[end - 1]) < threshold:
        end -= 1
    return b"".join(frames[start:end])


def synthesize_question(index: int, text: str, openai_key: str) -> bytes:
    """Synthesize a question to 24 kHz mono 16-bit PCM using OpenAI TTS (cached locally)."""
    AUDIO_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cache_path = AUDIO_CACHE_DIR / f"q{index:02d}.pcm"
    if cache_path.exists():
        return cache_path.read_bytes()

    body = json.dumps(
        {
            "model": "tts-1",
            "voice": "alloy",
            "input": text,
            "response_format": "pcm",
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        "https://api.openai.com/v1/audio/speech",
        data=body,
        headers={
            "Authorization": f"Bearer {openai_key}",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        raw = resp.read()
    trimmed = trim_silence(raw)
    cache_path.write_bytes(trimmed)
    return trimmed


def percentile(values: list[float], p: float) -> float:
    """Linear-interpolated percentile (e.g. p=50 for median, p=90 for slowest 10%)."""
    if not values:
        return float("nan")
    s = sorted(values)
    k = (len(s) - 1) * (p / 100.0)
    lo = math.floor(k)
    hi = math.ceil(k)
    if lo == hi:
        return s[lo]
    return s[lo] + (s[hi] - s[lo]) * (k - lo)


async def run_batch(
    variant: str,
    batch_idx: int,
    questions: list[tuple[int, str, bytes]],
    lk_url: str,
    lk_key: str,
    lk_secret: str,
    warmup_pcm: bytes,
) -> list[dict[str, Any]]:
    room_name = f"spike-{variant}-b{batch_idx}-{int(time.time())}"
    lk_api = api.LiveKitAPI(url=lk_url, api_key=lk_key, api_secret=lk_secret)

    await lk_api.room.create_room(api.CreateRoomRequest(name=room_name))
    await lk_api.agent_dispatch.create_dispatch(
        api.CreateAgentDispatchRequest(
            room=room_name,
            agent_name=AGENT_NAME,
            metadata=json.dumps({"variant": variant}),
        )
    )

    token = (
        api.AccessToken(lk_key, lk_secret)
        .with_identity("bench-user")
        .with_name("Benchmark User")
        .with_grants(api.VideoGrants(room_join=True, room=room_name))
        .to_jwt()
    )

    room = rtc.Room()
    agent_audio_ready = asyncio.Event()
    agent_audio_queue: asyncio.Queue[tuple[float, float]] = asyncio.Queue()
    metrics_events: list[dict[str, Any]] = []
    assistant_turn_event = asyncio.Event()

    async def _consume_audio(track: rtc.Track) -> None:
        stream = rtc.AudioStream(track, sample_rate=SAMPLE_RATE, num_channels=NUM_CHANNELS)
        async for ev in stream:
            pcm = bytes(ev.frame.data)
            rms = frame_rms(pcm)
            await agent_audio_queue.put((time.perf_counter(), rms))

    @room.on("track_subscribed")
    def _on_track_subscribed(
        track: rtc.Track,
        publication: rtc.RemoteTrackPublication,
        participant: rtc.RemoteParticipant,
    ) -> None:
        if track.kind == rtc.TrackKind.KIND_AUDIO:
            agent_audio_ready.set()
            asyncio.create_task(_consume_audio(track))

    @room.on("data_received")
    def _on_data(dp: rtc.DataPacket) -> None:
        if dp.topic != "spike.metrics":
            return
        try:
            payload = json.loads(dp.data.decode("utf-8"))
        except Exception:
            return
        metrics_events.append(payload)
        if payload.get("kind") == "turn_metrics" and payload.get("role") == "assistant":
            assistant_turn_event.set()

    await room.connect(lk_url, token)

    source = rtc.AudioSource(SAMPLE_RATE, NUM_CHANNELS)
    local_track = rtc.LocalAudioTrack.create_audio_track("bench-mic", source)
    await room.local_participant.publish_track(
        local_track, rtc.TrackPublishOptions(source=rtc.TrackSource.SOURCE_MICROPHONE)
    )

    # Background silence/speech pump so the audio track continuously sends 20ms frames.
    speech_queue: asyncio.Queue[bytes | asyncio.Event] = asyncio.Queue()
    stop_pump = asyncio.Event()
    silence_frame = bytes(SAMPLES_PER_FRAME * 2)

    async def _audio_pump() -> None:
        next_t = time.perf_counter()
        while not stop_pump.is_set():
            chunk = silence_frame
            while not speech_queue.empty():
                item = speech_queue.get_nowait()
                if isinstance(item, asyncio.Event):
                    item.set()
                    continue
                chunk = item
                break
            frame = rtc.AudioFrame(
                data=chunk,
                sample_rate=SAMPLE_RATE,
                num_channels=NUM_CHANNELS,
                samples_per_channel=SAMPLES_PER_FRAME,
            )
            await source.capture_frame(frame)
            next_t += FRAME_MS / 1000.0
            sleep_for = next_t - time.perf_counter()
            if sleep_for > 0:
                await asyncio.sleep(sleep_for)

    pump_task = asyncio.create_task(_audio_pump())

    async def _speak_and_measure(q_idx: int, q_text: str, pcm: bytes, is_warmup: bool) -> dict[str, Any]:
        # Drain any stale audio queue items
        while not agent_audio_queue.empty():
            agent_audio_queue.get_nowait()
        assistant_turn_event.clear()
        ev_start_idx = len(metrics_events)

        # Queue the spoken PCM in 20ms frames, followed by an end-of-speech marker.
        step = SAMPLES_PER_FRAME * 2
        for i in range(0, len(pcm) - step + 1, step):
            speech_queue.put_nowait(pcm[i : i + step])
        speech_done = asyncio.Event()
        speech_queue.put_nowait(speech_done)

        await speech_done.wait()
        speech_ended_at = time.perf_counter()

        # Wait for first non-silent audio frame from the agent, then wait until agent stops talking.
        first_audio_at: float | None = None
        last_loud_at: float | None = None
        deadline = speech_ended_at + 20.0

        while time.perf_counter() < deadline:
            try:
                ts, rms = await asyncio.wait_for(agent_audio_queue.get(), timeout=0.25)
            except asyncio.TimeoutError:
                if first_audio_at is not None and last_loud_at is not None:
                    if time.perf_counter() - last_loud_at > 1.2 and assistant_turn_event.is_set():
                        break
                continue
            if ts < speech_ended_at - 0.05:
                continue
            if rms > 200.0:
                if first_audio_at is None:
                    first_audio_at = ts
                last_loud_at = ts
            elif first_audio_at is not None and last_loud_at is not None:
                if ts - last_loud_at > 1.2 and assistant_turn_event.is_set():
                    break

        # Give metrics data channel a brief moment if audio finished first
        if not assistant_turn_event.is_set():
            try:
                await asyncio.wait_for(assistant_turn_event.wait(), timeout=3.0)
            except asyncio.TimeoutError:
                pass

        # Small pause before next turn so VAD resets cleanly
        await asyncio.sleep(0.5)

        turn_events = metrics_events[ev_start_idx:]
        user_turn = next(
            (e for e in turn_events if e.get("kind") == "turn_metrics" and e.get("role") == "user"),
            None,
        )
        asst_turn = next(
            (e for e in reversed(turn_events) if e.get("kind") == "turn_metrics" and e.get("role") == "assistant"),
            None,
        )
        llm_evs = [e for e in turn_events if e.get("kind") == "llm"]
        tts_evs = [e for e in turn_events if e.get("kind") == "tts"]

        asst_m = (asst_turn or {}).get("metrics", {})
        user_m = (user_turn or {}).get("metrics", {})
        webrtc_e2e_s = (first_audio_at - speech_ended_at) if first_audio_at else None

        rec = {
            "question_index": q_idx,
            "variant": variant,
            "question": q_text,
            "user_transcript": (user_turn or {}).get("text"),
            "assistant_reply": (asst_turn or {}).get("text"),
            "user_speech_s": round(len(pcm) / (SAMPLE_RATE * 2), 3),
            "webrtc_e2e_s": round(webrtc_e2e_s, 4) if webrtc_e2e_s is not None else None,
            "lk_e2e_latency_s": asst_m.get("e2e_latency"),
            "lk_end_of_turn_delay_s": user_m.get("end_of_turn_delay"),
            "lk_transcription_delay_s": user_m.get("transcription_delay"),
            "lk_llm_node_ttft_s": asst_m.get("llm_node_ttft"),
            "lk_llm_node_ttfs_s": asst_m.get("llm_node_ttfs"),
            "lk_tts_node_ttfb_s": asst_m.get("tts_node_ttfb"),
            "lk_playback_latency_s": asst_m.get("playback_latency"),
            "llm_prompt_tokens": sum(e.get("prompt_tokens", 0) for e in llm_evs),
            "llm_cached_tokens": sum(e.get("prompt_cached_tokens", 0) for e in llm_evs),
            "llm_completion_tokens": sum(e.get("completion_tokens", 0) for e in llm_evs),
            "llm_calls": len(llm_evs),
            "tts_characters": sum(e.get("characters_count", 0) for e in tts_evs),
            "tts_audio_duration_s": round(sum(e.get("audio_duration", 0.0) for e in tts_evs), 3),
        }
        tag = "WARMUP" if is_warmup else f"Q{q_idx:02d}"
        print(
            f"[{variant}][{tag}] lk_e2e={rec['lk_e2e_latency_s']}s "
            f"webrtc_e2e={rec['webrtc_e2e_s']}s "
            f"eou={rec['lk_end_of_turn_delay_s']}s "
            f"ttft={rec['lk_llm_node_ttft_s']}s "
            f"tts_ttfb={rec['lk_tts_node_ttfb_s']}s "
            f"prompt_tok={rec['llm_prompt_tokens']} "
            f"cached_tok={rec['llm_cached_tokens']} "
            f"tts_chars={rec['tts_characters']}",
            flush=True,
        )
        return rec

    # Wait for the deployed LiveKit Cloud agent to join & publish audio (or up to 25s).
    # Note: Agent may only publish its audio track once it starts speaking, so wait for
    # the agent participant to appear in room.remote_participants first.
    wait_start = time.perf_counter()
    while time.perf_counter() - wait_start < 25.0:
        if len(room.remote_participants) > 0:
            break
        await asyncio.sleep(0.2)
    await asyncio.sleep(1.5)

    results: list[dict[str, Any]] = []
    try:
        # 1 warmup turn (discarded) to warm up STT/LLM/TTS connections in this room
        await _speak_and_measure(0, "Hello, are you ready?", warmup_pcm, is_warmup=True)
        for q_idx, q_text, q_pcm in questions:
            rec = await _speak_and_measure(q_idx, q_text, q_pcm, is_warmup=False)
            results.append(rec)
    finally:
        stop_pump.set()
        pump_task.cancel()
        await room.disconnect()
        try:
            await lk_api.room.delete_room(api.DeleteRoomRequest(room=room_name))
        except Exception:
            pass
        await lk_api.aclose()

    return results


def summarize_variant(variant: str, rows: list[dict[str, Any]]) -> dict[str, Any]:
    lk_e2e = [r["lk_e2e_latency_s"] for r in rows if isinstance(r.get("lk_e2e_latency_s"), (int, float))]
    webrtc_e2e = [r["webrtc_e2e_s"] for r in rows if isinstance(r.get("webrtc_e2e_s"), (int, float))]
    eou = [r["lk_end_of_turn_delay_s"] for r in rows if isinstance(r.get("lk_end_of_turn_delay_s"), (int, float))]
    ttft = [r["lk_llm_node_ttft_s"] for r in rows if isinstance(r.get("lk_llm_node_ttft_s"), (int, float))]
    tts_ttfb = [r["lk_tts_node_ttfb_s"] for r in rows if isinstance(r.get("lk_tts_node_ttfb_s"), (int, float))]

    # Active conversation duration across the 20 turns (user speech + latency + agent speech + 1.5s natural gap per turn)
    total_user_s = sum(r.get("user_speech_s", 0.0) for r in rows)
    total_agent_s = sum(r.get("tts_audio_duration_s", 0.0) for r in rows)
    total_wait_s = sum(r.get("lk_e2e_latency_s") or r.get("webrtc_e2e_s") or 0.0 for r in rows)
    total_active_min = (total_user_s + total_agent_s + total_wait_s + len(rows) * 1.5) / 60.0

    total_prompt_tok = sum(r.get("llm_prompt_tokens", 0) for r in rows)
    total_cached_tok = sum(r.get("llm_cached_tokens", 0) for r in rows)
    total_uncached_tok = max(0, total_prompt_tok - total_cached_tok)
    total_comp_tok = sum(r.get("llm_completion_tokens", 0) for r in rows)
    total_tts_chars = sum(r.get("tts_characters", 0) for r in rows)

    llm_cost = (
        total_uncached_tok * PRICE_LLM_INPUT_PER_TOKEN
        + total_cached_tok * PRICE_LLM_CACHED_INPUT_PER_TOKEN
        + total_comp_tok * PRICE_LLM_OUTPUT_PER_TOKEN
    )
    tts_cost = total_tts_chars * PRICE_TTS_PER_CHAR
    hosting_cost = total_active_min * PRICE_HOSTING_PER_MIN
    stt_cost = total_active_min * PRICE_STT_PER_MIN
    total_cost = hosting_cost + stt_cost + llm_cost + tts_cost
    cost_per_min = total_cost / total_active_min if total_active_min > 0 else 0.0

    return {
        "variant": variant,
        "turns_measured": len(lk_e2e),
        "turns_total": len(rows),
        "lk_e2e_p50_ms": round(percentile(lk_e2e, 50) * 1000, 1) if lk_e2e else None,
        "lk_e2e_p90_ms": round(percentile(lk_e2e, 90) * 1000, 1) if lk_e2e else None,
        "lk_e2e_min_ms": round(min(lk_e2e) * 1000, 1) if lk_e2e else None,
        "lk_e2e_max_ms": round(max(lk_e2e) * 1000, 1) if lk_e2e else None,
        "webrtc_e2e_p50_ms": round(percentile(webrtc_e2e, 50) * 1000, 1) if webrtc_e2e else None,
        "webrtc_e2e_p90_ms": round(percentile(webrtc_e2e, 90) * 1000, 1) if webrtc_e2e else None,
        "eou_p50_ms": round(percentile(eou, 50) * 1000, 1) if eou else None,
        "llm_ttft_p50_ms": round(percentile(ttft, 50) * 1000, 1) if ttft else None,
        "tts_ttfb_p50_ms": round(percentile(tts_ttfb, 50) * 1000, 1) if tts_ttfb else None,
        "avg_prompt_tokens": round(statistics.mean([r["llm_prompt_tokens"] for r in rows]), 1) if rows else 0,
        "avg_cached_tokens": round(statistics.mean([r["llm_cached_tokens"] for r in rows]), 1) if rows else 0,
        "avg_completion_tokens": round(statistics.mean([r["llm_completion_tokens"] for r in rows]), 1) if rows else 0,
        "avg_tts_chars": round(statistics.mean([r["tts_characters"] for r in rows]), 1) if rows else 0,
        "estimated_active_minutes": round(total_active_min, 2),
        "turns_per_minute": round(len(rows) / total_active_min, 2) if total_active_min > 0 else 0,
        "cost_per_min_usd": round(cost_per_min, 4),
        "cost_breakdown_per_min_usd": {
            "livekit_hosting": round(PRICE_HOSTING_PER_MIN, 4),
            "livekit_stt": round(PRICE_STT_PER_MIN, 4),
            "openai_llm": round(llm_cost / total_active_min, 5) if total_active_min > 0 else 0,
            "livekit_tts": round(tts_cost / total_active_min, 5) if total_active_min > 0 else 0,
        },
    }


async def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--variants",
        nargs="+",
        default=["bare", "screen", "morse-shaped"],
        choices=["bare", "screen", "morse-shaped"],
    )
    parser.add_argument("--batch-size", type=int, default=5, help="Questions per LiveKit room session")
    args = parser.parse_args()

    lk_url = os.environ["LIVEKIT_URL"]
    lk_key = os.environ["LIVEKIT_API_KEY"]
    lk_secret = os.environ["LIVEKIT_API_SECRET"]
    openai_key = os.environ["OPENAI_API_KEY"]

    print(f"Screen context size: {count_tokens()} tokens (o200k_base)")
    print("Synthesizing/loading 20 spoken question clips...")
    warmup_pcm = synthesize_question(0, "Hello, are you ready?", openai_key)
    clips = [
        (idx, q, synthesize_question(idx, q, openai_key))
        for idx, q in enumerate(QUESTIONS, start=1)
    ]

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    summaries: list[dict[str, Any]] = []

    for variant in args.variants:
        print(f"\n=== Running variant: {variant} ({len(clips)} questions) ===", flush=True)
        all_rows: list[dict[str, Any]] = []
        for b_idx, start in enumerate(range(0, len(clips), args.batch_size), start=1):
            batch = clips[start : start + args.batch_size]
            print(f"--- Batch {b_idx} (Q{batch[0][0]:02d}-Q{batch[-1][0]:02d}) ---", flush=True)
            rows = await run_batch(
                variant=variant,
                batch_idx=b_idx,
                questions=batch,
                lk_url=lk_url,
                lk_key=lk_key,
                lk_secret=lk_secret,
                warmup_pcm=warmup_pcm,
            )
            all_rows.extend(rows)

        summary = summarize_variant(variant, all_rows)
        summaries.append(summary)
        out_path = RESULTS_DIR / f"{variant}.json"
        out_path.write_text(
            json.dumps({"summary": summary, "turns": all_rows}, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"\nSummary ({variant}): {json.dumps(summary, indent=2)}", flush=True)

    summary_path = RESULTS_DIR / "summary.json"
    summary_path.write_text(json.dumps(summaries, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved summaries to {summary_path}")


if __name__ == "__main__":
    asyncio.run(main())
