FROM ghcr.io/astral-sh/uv:python3.12-bookworm-slim

ENV PYTHONUNBUFFERED=1

WORKDIR /app

COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev

COPY agent.py screen_context.py questions.py screen_1568.jpg ./

RUN uv run -m livekit.agents download-files

CMD ["uv", "run", "agent.py", "start"]
