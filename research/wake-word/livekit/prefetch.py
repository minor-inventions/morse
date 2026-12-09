"""Download what training needs that doesn't touch LiveKit: the pretrained encoders, the
noise and room recordings, and the lists of public speech shards streamed during
training. No credentials, no TTS. `train.sh` runs it first; it's quick once cached
(~/.cache/livekit-wakeword).

    research/wake-word/livekit/.venv/bin/python -I research/wake-word/livekit/prefetch.py
"""

import logging

from livekit.wakeword_train import data, loop
from livekit.wakeword_train.encoders import encoder_dir

logging.basicConfig(level=logging.INFO, format="%(message)s")
for noisy in ("httpx", "huggingface_hub", "urllib3", "filelock"):
    logging.getLogger(noisy).setLevel(logging.WARNING)

print("encoders:", encoder_dir("standard").parent, flush=True)
print("noise:", data.noise_pool().shape, flush=True)
print("rooms:", data.rir_pool().shape, flush=True)
print("background speech shards:", len(data.negative_speech_files()), flush=True)
print("calibration speech shards:", len(loop.calibration_speech_files()), flush=True)
