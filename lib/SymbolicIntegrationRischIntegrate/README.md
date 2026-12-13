# SymbolicIntegrationRischIntegrate.jl

Optional backend for [SymbolicIntegration.jl](https://github.com/JuliaSymbolics/SymbolicIntegration.jl)
that vendors [RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl)
by jverzani and contributors (MIT; see `LICENSE` and `src/VENDORING.md`).

The backend requires Julia 1.12 or later and SymbolicIntegration.jl 3.12 or later.
From the root of a SymbolicIntegration.jl checkout, run the following in your
active project to install the backend and the direct dependencies of the example.

```julia
using Pkg
Pkg.develop([
    PackageSpec(path = pwd()),
    PackageSpec(path = "lib/SymbolicIntegrationRischIntegrate"),
])
Pkg.add("Symbolics")
```

```julia
using SymbolicIntegration, Symbolics, SymbolicIntegrationRischIntegrate

@variables x
integrate(exp(x) / (exp(x) + 1)^2, x, VendoredRischIntegrateMethod())
```
