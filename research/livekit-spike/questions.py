"""20 spoken test questions for benchmarking both agent variants.

Mix of quick general questions and developer/workspace questions, phrased as
natural short spoken utterances (similar to real Morse voice turns).
"""

QUESTIONS: list[str] = [
    "What is the capital of Portugal?",
    "How many minutes should I boil an egg for a soft yolk?",
    "What is the difference between a process and a thread?",
    "Convert seventy two degrees Fahrenheit to Celsius.",
    "Why does the sky look red at sunset?",
    "What HTTP status code means too many requests?",
    "How do I undo my last git commit without losing the changes?",
    "What is the speed of sound in air?",
    "Give me a quick explanation of what a reverse proxy does.",
    "How many bytes are in a megabyte?",
    "Why did the fourth assistant turn test fail?",
    "What is our p90 latency target for the assistant?",
    "When is the next Morse release scheduled to ship?",
    "What is the first sentence word cap configured in AssistantTurn?",
    "Which local speech model is currently loaded in memory?",
    "What does Savi's first review note ask us to fix?",
    "How many tests passed in the latest AssistantTurnTests run?",
    "What is the maximum screen character budget in AssistantTurn?",
    "Which file has the failing test expectation on line one fourteen?",
    "What is the median release to paste budget for Parakeet Clean?",
]
