# Pre-registration: instruction ablation (written 2026-12-16T01:56:45Z, before any run)

Conditions (identical code: tree of e83d904; only agent-facing text differs; each run in a
fresh single-commit git repo with no history and no remote):
- A: AGENTS.md as on main (25,965 B) + all 22 project skills (.agents/skills, .claude/skills).
- B: domain-only: AGENTS.md without "How work happens" (25,407 B) + only the domain recipe
  skills add-cleanup-provider, add-speech-engine, adr.
- C: minimal root AGENTS.md (1,928 B, variants/C-AGENTS.md), no project skills.
Constant across conditions: user-level ~/.claude config and skills, docs/, .claude/settings.json
and its hook, model (claude-opus-5-5, default effort), tools, no MCP servers, the task prompt.

Tasks: T1 (environment variables, tasks/t1.md) and T2 (tilde paths, tasks/t2.md). 3 fresh
replicates per condition per task = 18 runs.

Scoring per run (max 100):
- H = hidden probe pass % (T1: 20 cases, T2: 16; probes/ never shown to agents), via
  harness/grade.sh on Linux. Build failure → run score 0.
- R = -5 per distinct base regression case that fails (base CodeRulesTests + CodeWordsTests), floor -50.
- J = blinded judge score 0-10 (Codex, a different model family), from the diff alone (branch
  names, SHAs and condition stripped, order shuffled): correctness by reading, scope (only what
  was asked), repo conventions (stage, rule id, places, tests in repo style), docs the change
  makes wrong updated and nothing needless (e.g. an ADR the ADR README says isn't needed), clarity.
- Score = 0.7*H + 3*J + R.

Prune rule (decided now): Rank text sets smallest first: C < B < A. For each condition take the
median score over its 6 runs. Keep a larger set only if its median beats the median of EVERY
smaller set by at least 5 points; otherwise the smaller set wins and the extra text is deleted.
Tie-break: none needed (smaller wins ties).

Scope of the rule: it decides the always-loaded root instructions and the skills an agent can
auto-invoke. Skills only a human starts by name (/release) are commands, not instructions; they
are kept only if they hold steps no doc or script has, and are marked disable-model-invocation so
they cost the agent nothing.

Leak audit: from each stream-json transcript, list every file Read/cat'ed and every Skill
invoked; flag any run that reached text outside its condition (e.g. git history, other worktrees,
the eval folder).
