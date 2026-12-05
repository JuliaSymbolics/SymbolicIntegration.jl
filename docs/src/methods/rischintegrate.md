# RischIntegrate.jl backend

[RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl) is a symbolic integration
package by jverzani and contributors, released under the MIT license. A package extension makes
it available as `integrate(f, x, RischIntegrateMethod())`, so that its answers can be compared
with those of [`RischMethod`](@ref SymbolicIntegration.RischMethod) on the same inputs.
The two-argument form `integrate(f, x)` never uses it.

## Setup

The extension requires RischIntegrate.jl 1.6 or later and Julia 1.12 or later.

```julia
using Pkg
Pkg.add("RischIntegrate")
```

```julia
using SymbolicIntegration, Symbolics
import RischIntegrate

@variables x a

f = 1 / sqrt(x^2 + 1)
integrate(f, x, RischIntegrateMethod())
integrate(f, x, RischMethod())
```

Load it with `import RischIntegrate`. It exports its own `integrate`, so `using RischIntegrate`
makes the unqualified name ambiguous.

## Keywords and failures

Keywords given to `integrate` are passed on to `RischIntegrate.integrate`:

```julia
integrate(1 / (x^2 + a), x, RischIntegrateMethod(); signs = [a => :negative], timeout = 60)
```

The default antiderivative of `1/x` is `log(x)`, which is real-valued for `x > 0`.
On a negative interval, pass a `sign` callback that returns `-1` for `x` and `nothing` for
other expressions. This gives `log(-x)`.

```julia
integrate(
    1 / x, x, RischIntegrateMethod();
    sign = term -> isequal(term, Symbolics.unwrap(x)) ? -1 : nothing,
)
```

Custom `build` and `lift` callbacks must produce a result that can be represented as a
`Symbolics.Num`. For other output formats, call `RischIntegrate.integrate` directly on the
unwrapped terms.

The default method returns an unevaluated integral for exceptions defined by RischIntegrate.jl.
These include `NotElementary` when the backend finds no elementary or supported special-function
antiderivative, `RischNotImplemented` for unsupported integrands, and `TimedOut` when it runs past
`timeout`. With `RischIntegrateMethod(catch_errors = false)`, the backend exception propagates.
Exceptions from other modules always propagate.

The adapter returns an unevaluated integral for answers without a `Symbolics.Num` representation,
including complex-valued symbolic terms and sums over the roots of a polynomial. With
`catch_errors = false`, these answers raise an `ArgumentError`. Call `RischIntegrate.integrate`
directly to retrieve them:

```julia
RischIntegrate.integrate(Symbolics.unwrap(1 / (x^5 - x - 1)), Symbolics.unwrap(x))
```

Answers may contain special functions such as `expinti`, `sinint`, `erf` or `li2`.
