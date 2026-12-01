# Vendoring record

The files in `vendor/` are a verbatim copy of the `src/` tree of
[RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl) by
jverzani and contributors, at upstream commit
`1d293b9e9786703e990f65dbad9d0c2fb89cfaa4` (version 1.5.1), under the MIT
licence in `../LICENSE`:

> MIT License — Copyright (c) 2026 jverzani <jverzani@gmail.com> and contributors

Local edits relative to upstream, kept minimal so the copy can be diffed
and re-synced against upstream:

1. `vendor/RischIntegrate.jl`: the upstream module docstring read the
   upstream `README.md` at load time; it is replaced by a short header
   pointing here. No other file is changed.

The vendored tree is excluded from Runic formatting (see
`.github/workflows/FormatCheck.yml`) and from the `typos` spell check
(see `.typos.toml`) so it stays byte-identical to upstream apart from the
edit above. Fixes to the engine should be made as small, separately
reviewed commits on top of this copy and recorded here.

Audit status at vendoring time: the upstream code is AI-written (per its
README) and was checked by its author numerically (derivative checks on
benchmark corpora). It has not had a line-by-line correctness audit in
this repository. The tests in `../test/` check antiderivatives by
numerical differentiation against the integrand, never against the
engine's own expected output.
