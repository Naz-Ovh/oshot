# Docs describe how things work, never decisions

`docs/feature/` describes how a feature works for the user. `docs/code/` and `docs/ARCHITECTURE.md` describe how it is built.

Never write decisions or their history in docs:
- no "agreed", "approved on <date>", "X was rejected because...", or "settled";
- no status banners about what was decided.

A decision is a one-time step taken while building with agents. Once it is made, it lives only in how the docs describe the behavior and the implementation.

Why: the user said "feature shouldn't never save decision, decision is just one time for building with agent. but decision lives in feature how it works and implemented."
