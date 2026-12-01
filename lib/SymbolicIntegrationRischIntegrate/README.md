# SymbolicIntegrationRischIntegrate.jl

Optional backend for [SymbolicIntegration.jl](https://github.com/JuliaSymbolics/SymbolicIntegration.jl)
that vendors [RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl)
by jverzani and contributors (MIT; see `LICENSE` and `src/VENDORING.md`).

```julia
using Symbolics, SymbolicIntegrationRischIntegrate

@variables x
integrate(exp(x) / (exp(x) + 1)^2, x, RischIntegrateMethod())
```

The vendored engine requires Julia 1.12 or later, which is why it ships
as a `lib/` subpackage instead of inside the main package (which still
supports Julia 1.10). It is not yet registered; add it by path, as with
`lib/SymbolicIntegrationMaxima`.
