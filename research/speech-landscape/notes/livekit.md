# LiveKit signal (read 2026-12-08 via LiveKit docs MCP: /agents/models/stt, /agents/models/tts, pricing)
Sources: https://docs.livekit.io/agents/models/stt/ , https://docs.livekit.io/agents/models/tts/ , https://livekit.com/pricing/inference
Inference: zero data retention on all plans; one LiveKit key.

STT Inference ($/min, Build): AssemblyAI Universal-Streaming 0.0025 (+Multilingual 0.0025), Universal-3.5/3.6 Pro Streaming 0.0075, STT 3.7 Realtime Agent 0.0075;
Cartesia Ink Whisper 0.003, Ink 2 0.009; Deepgram Flux 0.0065 (multi 0.0078), Nova-3 0.0048 (multi 0.0058), Nova-2 0.0058;
Google Gemini 3.5 Transcribe Live 0.0095; Inworld STT 1 0.0025; Meta Muse Voice Transcribe 1.0 0.003; OpenAI GPT-Live Transcribe 0.017;
Speechmatics Linden-1 0.005, Oak-1 0.00383 (Enhanced/Standard retired 2026-10-05); xAI stt-1/stt-2 0.00333.
STT plugins (Python; Node ✓ where noted): Amazon Transcribe, AssemblyAI(N), Azure AI Speech, Azure OpenAI, Baseten, Cartesia, Clova, Deepgram(N), ElevenLabs(N), fal, Gemini, Gladia, Gnani, Google Cloud, Gradium, Groq, Inworld(N), Meta(N), Microsoft AI, Mistral AI(N), Nabrah, Nvidia, OpenAI(N), OVHCloud(N), Sarvam(N), Simplismart, Smallest AI, Soniox(N), SpaceXAI(N), Speechmatics, Spitch, Zoom; SLNG deprecated. (32 active)
NOT in STT Inference: ElevenLabs, Soniox, Gladia, Groq, Mistral, Rev (Rev has no plugin at all), Cohere (no plugin).

TTS Inference ($/1M chars, Build): AssemblyAI TTS 1 $15; Cartesia Sonic 3 / 3.5 / 3.6 $50; Deepgram Aura-2 $30, Flux TTS $45; Fish Audio S2 Pro/S2.1 Pro/S3 Pro $15, Drama 3 $10;
Google Gemini 3.8 Flash TTS $24, Flash-Lite TTS $16; Gradium $48; Inworld TTS 2.0 $25, 2.0 Flash $15 (1.5 retires 2026-12-15); Rime Coda $50, Mist v3 $30 (Arcana retired 2026-08-19); xAI tts-1 $15.
TTS plugins: Amazon Polly, AssemblyAI(N), AsyncAI, Azure AI Speech, Azure OpenAI, Baseten, Bland, Camb.ai, Cartesia(N), Deepgram(N), ElevenLabs(N), Fish Audio, Gemini, Gnani, Google Cloud, Gradium, Groq, Inworld(N), Kokoro, LMNT, Microsoft AI, MiniMax, Mistral AI(N), Murf AI, Neuphonic(N), Nvidia, OpenAI(N), Resemble AI(N), Respeecher, Rime(N), Sarvam(N), Simplismart, Smallest AI, Soniox(N), SpaceXAI, Speechify(N), Speechmatics, Spitch, Vakyam; SLNG deprecated. (39 active)
NOT in TTS Inference: ElevenLabs, OpenAI, Hume (no plugin listed at all!), PlayHT (no plugin), Azure, Google Cloud Chirp.
Realtime (s2s) on Inference: Gemini 3.8 Live / 4 Live, OpenAI GPT-Live 1/1.1 ($0.05/min), GPT Realtime 2.1 (+mini), Rime Prism, xAI Grok Voice 3.0.
