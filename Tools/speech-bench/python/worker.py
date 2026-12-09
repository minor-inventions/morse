"""Runs one Python speech model for `just speech-bench`, timing itself.

    .venv/bin/python -I worker.py <model> [--stream]

Prints READY once the model is loaded and warmed up, then for each WAV path read from
stdin prints one JSON line: {"text", "final_ms", "first_ms"}. final_ms is end of audio
to final text. With --stream the clip is fed at real-time speed, as a microphone would,
and first_ms is start of the clip to the first words shown.

Weights come only from the model makers' own repos, at pinned revisions (below).
Set HF_HOME and MOONSHINE_VOICE_CACHE to keep downloads out of the repo
(`just speech-bench` puts them under .build/).
"""

import json
import sys
import threading
import time

import numpy as np
import soundfile

REVISIONS = {
    # Apache-2.0. The transformers-format repo; `qwen-asr`'s own package is CUDA-first.
    "Qwen/Qwen3-ASR-1.7B-hf": "bcd2b5b7f32b480ab5790554cfa8347f246a14f3",
    # Apache-2.0. Only model.safetensors (transformers) is fetched, not the vLLM copy.
    "mistralai/Voxtral-Mini-4B-Realtime-2602": "2769294da9567371363522aac9bbcfdd19447add",
}


def now():
    return time.perf_counter()


def ms(seconds):
    return seconds * 1000.0


def read(path):
    audio, rate = soundfile.read(path, dtype="float32")
    assert rate == 16000, f"{path} is {rate} Hz"
    return audio


def paced(audio, chunk):
    """Yields (chunk, index) as a mic would: each chunk once its last sample was spoken."""
    start = now()
    for index in range(0, len(audio), chunk):
        piece = audio[index : index + chunk]
        due = start + (index + len(piece)) / 16000
        wait = due - now()
        if wait > 0:
            time.sleep(wait)
        yield piece


class Qwen:
    def __init__(self):
        import torch
        from transformers import AutoModelForMultimodalLM, AutoProcessor

        repo = "Qwen/Qwen3-ASR-1.7B-hf"
        self.torch = torch
        self.processor = AutoProcessor.from_pretrained(repo, revision=REVISIONS[repo])
        self.model = AutoModelForMultimodalLM.from_pretrained(
            repo, revision=REVISIONS[repo], device_map="mps", dtype=torch.float16
        )

    def run(self, path, stream):
        audio = read(path)
        started = now()
        inputs = self.processor.apply_transcription_request(audio=audio).to(self.model.device, self.model.dtype)
        with self.torch.inference_mode():
            out = self.model.generate(**inputs, max_new_tokens=256, do_sample=False)
        text = self.processor.decode(
            out[:, inputs["input_ids"].shape[1] :], return_format="transcription_only"
        )[0]
        self.torch.mps.synchronize()
        return {"text": text.strip(), "final_ms": ms(now() - started), "first_ms": None}


class Voxtral:
    def __init__(self):
        import torch
        from transformers import AutoProcessor, VoxtralRealtimeForConditionalGeneration

        repo = "mistralai/Voxtral-Mini-4B-Realtime-2602"
        self.torch = torch
        self.processor = AutoProcessor.from_pretrained(repo, revision=REVISIONS[repo])
        self.model = VoxtralRealtimeForConditionalGeneration.from_pretrained(
            repo, revision=REVISIONS[repo], device_map="mps", dtype=torch.bfloat16
        )

    def run(self, path, stream):
        audio = read(path)
        if not stream:
            started = now()
            inputs = self.processor(audio, return_tensors="pt").to(self.model.device, self.model.dtype)
            with self.torch.inference_mode():
                out = self.model.generate(**inputs, max_new_tokens=256)
            text = self.processor.batch_decode(out, skip_special_tokens=True)[0]
            return {"text": text.strip(), "final_ms": ms(now() - started), "first_ms": None}
        return self.stream(audio)

    def stream(self, audio):
        """Follows the streaming example in transformers' voxtral_realtime docs: overlapping
        windows, each fed once its last real sample has been "spoken"; the right padding
        the model needs is silence, fed at once on release."""
        from transformers import TextIteratorStreamer

        processor = self.processor
        hop = processor.feature_extractor.hop_length
        win = processor.feature_extractor.win_length
        padded = np.pad(audio, (0, processor.num_right_pad_tokens * processor.raw_audio_length_per_tok))
        clip_samples = len(audio)
        started = now()
        timeline = {"end": None}

        def due(sample):
            if sample <= clip_samples:
                wait = started + sample / 16000 - now()
                if wait > 0:
                    time.sleep(wait)
            elif timeline["end"] is None:
                wait = started + clip_samples / 16000 - now()
                if wait > 0:
                    time.sleep(wait)
                timeline["end"] = now()

        due(processor.num_samples_first_audio_chunk)
        first = processor(
            padded[: processor.num_samples_first_audio_chunk],
            is_streaming=True,
            is_first_audio_chunk=True,
            return_tensors="pt",
        )
        first = first.to(self.model.device, self.model.dtype)

        def features():
            yield first.input_features
            frame = processor.num_mel_frames_first_audio_chunk
            begin = frame * hop - win // 2
            while (stop := begin + processor.num_samples_per_audio_chunk) < len(padded):
                due(stop)
                inputs = processor(padded[begin:stop], is_streaming=True, is_first_audio_chunk=False, return_tensors="pt")
                yield inputs.input_features.to(self.model.device, self.model.dtype)
                frame += processor.audio_length_per_tok
                begin = frame * hop - win // 2
            due(len(padded))

        streamer = TextIteratorStreamer(processor.tokenizer, skip_special_tokens=True, clean_up_tokenization_spaces=True)
        kwargs = dict(
            input_ids=first.input_ids,
            input_features=features(),
            num_delay_tokens=first.num_delay_tokens,
            streamer=streamer,
        )
        thread = threading.Thread(target=lambda: self.model.generate(**kwargs))
        thread.start()
        text, first_at = "", None
        for piece in streamer:
            if piece.strip() and first_at is None:
                first_at = now()
            text += piece
        thread.join()
        done = now()
        end = timeline["end"] or (started + clip_samples / 16000)
        return {
            "text": text.strip(),
            "final_ms": ms(done - end),
            "first_ms": ms(first_at - started) if first_at else None,
        }


class Moonshine:
    def __init__(self):
        from moonshine_voice import ModelArch, Transcriber, get_model_for_language

        path, arch = get_model_for_language("en", ModelArch.MEDIUM_STREAMING)
        self.Transcriber = Transcriber
        self.path, self.arch = path, arch
        self.transcriber = Transcriber(model_path=path, model_arch=arch)

    def run(self, path, stream):
        audio = read(path)
        if not stream:
            started = now()
            result = self.transcriber.transcribe_without_streaming(audio, 16000)
            text = " ".join(line.text for line in result.lines)
            return {"text": text.strip(), "final_ms": ms(now() - started), "first_ms": None}

        from moonshine_voice import TranscriptEventListener

        state = {"first": None, "lines": {}}
        started = now()

        class Listener(TranscriptEventListener):
            def on_line_text_changed(self, event):
                if event.line.text.strip() and state["first"] is None:
                    state["first"] = now()
                state["lines"][event.line.line_id] = event.line.text

            def on_line_completed(self, event):
                state["lines"][event.line.line_id] = event.line.text

        transcriber = self.transcriber
        listener = Listener()
        transcriber.add_listener(listener)
        transcriber.start()
        for piece in paced(audio, 1600):
            transcriber.add_audio(piece, 16000)
        end = now()
        transcriber.stop()
        done = now()
        transcriber.remove_listener(listener)
        text = " ".join(state["lines"].values())
        return {
            "text": text.strip(),
            "final_ms": ms(done - end),
            "first_ms": ms(state["first"] - started) if state["first"] else None,
        }


# Cohere Transcribe 2: read from research/asr-cohere/fetch.py's pinned, hash-checked copies,
# never downloaded here. Named py:cohere-<hf|mlx>-<nano|2b>-<clean|verbatim>[-auto].
COHERE = {
    ("hf", "nano"): "CohereLabs/cohere-transcribe-2.0-nano/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8",
    ("hf", "2b"): "CohereLabs/cohere-transcribe-2.0/48365bd792a8542f8a833ee468c261106a9dc80d",
    ("mlx", "nano"): "mlx-community/cohere-transcribe-2.0-nano-8bit/a672c2ff33b580749bd81473b4526a1a0b021e9f",
    ("mlx", "2b"): "mlx-community/cohere-transcribe-2.0-8bit/062c60e1cbad7fdb2591235b569fb8ba6b709f8b",
}


def cohere_folder(runtime, size):
    import os
    from pathlib import Path

    root = Path(os.environ.get("MORSE_CALLER_DIR", "."))
    folder = root / ".build/speech-bench/models/pinned" / COHERE[(runtime, size)]
    if not (folder / "config.json").exists():
        raise FileNotFoundError(f"{folder}: run python3 -I research/asr-cohere/fetch.py {runtime}-{size}")
    return str(folder)


class CohereHF:
    """The reference: transformers' own implementation (cohere_asr_v2), on the GPU (MPS)."""

    def __init__(self, size, mode, language):
        import torch
        from transformers import AutoModelForSpeechSeq2Seq, AutoProcessor

        folder = cohere_folder("hf", size)
        self.torch = torch
        self.mode, self.language = mode, language
        self.processor = AutoProcessor.from_pretrained(folder)
        self.model = AutoModelForSpeechSeq2Seq.from_pretrained(folder, device_map="mps", dtype=torch.float16)

    def run(self, path, stream):
        audio = read(path)
        started = now()
        inputs = self.processor.apply_transcription_request(
            audio, language=self.language, transcript_mode=self.mode
        ).to(self.model.device, dtype=self.model.dtype)
        with self.torch.inference_mode():
            out = self.model.generate(**inputs)
        text = self.processor.decode(out, skip_special_tokens=True, audio_chunk_index=inputs["audio_chunk_index"])[0]
        self.torch.mps.synchronize()
        return {"text": text.strip(), "final_ms": ms(now() - started), "first_ms": None}


class CohereMLX:
    """mlx-audio's port, on the mlx-community 8-bit builds."""

    def __init__(self, size, mode, language):
        from mlx_audio.stt import load

        self.mode, self.language = mode, language or "auto"
        self.model = load(cohere_folder("mlx", size))

    def run(self, path, stream):
        audio = read(path)
        started = now()
        result = self.model.generate(audio, language=self.language, transcript_mode=self.mode, sample_rate=16000)
        return {"text": result.text.strip(), "final_ms": ms(now() - started), "first_ms": None}


MLX_MODELS = {
    # name: (mlx-community repo, revision, generate() keyword arguments). docs/research/speech-landscape.md
    "parakeet-v3": ("mlx-community/parakeet-tdt-0.6b-v3", "ed2b7e8c15f9aaa0b5772e2efb986255eaef7e15", {}),
    "parakeet-v2": ("mlx-community/parakeet-tdt-0.6b-v2", "8ae155301e23d820d82aa60d24817c900e69e487", {}),
    "qwen3-asr-0.6b": ("mlx-community/Qwen3-ASR-0.6B-8bit", "89e96d92ba34aca20b3e29fb10cc284097d1219f", {"language": "English"}),
    "qwen3-asr-1.7b": ("mlx-community/Qwen3-ASR-1.7B-8bit", "a8379a2e2f9e313c9292cdf1af4055ab56d50d55", {"language": "English"}),
    "granite-1b": ("mlx-community/granite-4.0-1b-speech-8bit", "5ed3098fb331d0131cb2aeafdbacc19841359736", {}),
}


class MLX:
    """Any mlx-audio speech model from MLX_MODELS, batch: starts at release, like Parakeet."""

    def __init__(self, key):
        from mlx_audio.stt import load

        repo, revision, self.kwargs = MLX_MODELS[key]
        # The repo name, not the snapshot folder: mlx-audio reads the model type from it.
        self.model = load(repo, revision=revision)

    def run(self, path, stream):
        import mlx.core as mx

        audio = mx.array(read(path))
        started = now()
        result = self.model.generate(audio, **self.kwargs)
        text = result.text if hasattr(result, "text") else str(result)
        return {"text": text.strip(), "final_ms": ms(now() - started), "first_ms": None}


def cohere(name):
    """cohere-hf-nano-clean -> CohereHF("nano", "clean", "en"); a trailing -auto detects the language."""
    parts = name.split("-")
    runtime, size, mode = parts[1], parts[2], parts[3]
    language = None if parts[-1] == "auto" else "en"
    return {"hf": CohereHF, "mlx": CohereMLX}[runtime](size, mode, language)


def main():
    name = sys.argv[1]
    stream = "--stream" in sys.argv
    base = name.removesuffix("-stream")
    try:
        if base.startswith("cohere-"):
            engine = cohere(base)
        elif base.startswith("mlx-"):
            engine = MLX(base.removeprefix("mlx-"))
        else:
            engine = {"qwen3-asr": Qwen, "voxtral": Voxtral, "moonshine": Moonshine}[base]()
    except Exception as error:  # noqa: BLE001 - report any load failure to the bench
        print(f"ERROR loading {name}: {error!r}", flush=True)
        return
    print("READY", flush=True)
    for line in sys.stdin:
        path = line.strip()
        if not path:
            continue
        try:
            reply = engine.run(path, stream)
        except Exception as error:  # noqa: BLE001
            reply = {"text": "", "final_ms": 0, "first_ms": None, "error": repr(error)}
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    main()
