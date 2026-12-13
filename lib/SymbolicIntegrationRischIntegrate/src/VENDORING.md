# Vendoring record

The files in `vendor/` are a copy of the `src/` tree of
[RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl) by
jverzani and contributors, at upstream commit
`1d293b9e9786703e990f65dbad9d0c2fb89cfaa4` (version 1.5.1), under the MIT
licence in `../LICENSE`:

> MIT License — Copyright (c) 2026 jverzani <jverzani@gmail.com> and contributors

Local changes relative to upstream, kept minimal so the copy can be diffed
and re-synced against upstream:

1. Formatting: every file in `vendor/` is formatted with
   [Runic](https://github.com/fredrikekre/Runic.jl) (1.13.0), as the rest of
   this repository is. To re-sync, apply the changes below to the upstream
   `src/` tree and run
   `julia --project=@runic -m Runic --inplace lib/SymbolicIntegrationRischIntegrate/src/vendor`.
   Runic only reflows code and adds explicit `return` on the last expression
   of a function; it does not rename or reorder anything.
2. `vendor/RischIntegrate.jl` points to this record and imports
   `SpecialFunctions.erfc` for callable identity matching.
3. `vendor/term_input.jl`, `vendor/term_output.jl`, and
   `vendor/integrate_macro.jl` preserve the identity of callable operations.
4. `vendor/polylog_parts.jl`, `vendor/term_output.jl`, and
   `vendor/special_fallback.jl` use a dedicated primitive for multiples of
   `u / (exp(u) - 1)` with affine `u`. The primitive pairs the principal
   logarithm and dilogarithm for complex inputs off the real axis. For
   `abs(exp(-u)) < 1/2`, both forms evaluate the logarithm with
   `log1p(-exp(-u))` to retain the small contribution. Real inputs,
   including either sign of imaginary zero, use the real part of
   `Li₂(exp(-u))` and evaluate the logarithm as `log(abs(-expm1(-u)))`
   near zero.
5. `vendor/erf_inputs.jl` embeds the generated `π` as an irrational
   number so it lifts as a numeric leaf in the caller's term type.
6. `vendor/term_output.jl`, `vendor/special_functions.jl`,
   `vendor/clausen.jl`, and `vendor/exp_trig_hyp.jl` construct calls to
   real-valued special operations (`sinhint`, `coshint`, `clausen`,
   `clausen2`, `repolylog`, `impolylog`, `rehyp2f1`, `imhyp2f1`) with
   `type = Real` when `maketerm` accepts that keyword.

The vendored tree is excluded from the `typos` spell check (see
`.typos.toml` and `_typos.toml`) because upstream spellings are kept as they
are. Fixes to the engine should be made as small, separately reviewed
commits on top of this copy and recorded here.

Audit status at vendoring time: the upstream code is AI-written (per its
README) and was checked by its author numerically (derivative checks on
benchmark corpora). It has not had a line-by-line correctness audit in
this repository. The tests in `../test/` check antiderivatives by
numerical differentiation against the integrand, never against the
engine's own expected output.
