# RischIntegrate.jl backend

[RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl) is a symbolic integration
package by jverzani and contributors, released under the MIT license. A package extension makes
it available as `integrate(f, x, RischIntegrateMethod())`, so that its answers can be compared
with those of [`RischMethod`](@ref SymbolicIntegration.RischMethod) on the same inputs.
The two-argument form `integrate(f, x)` never uses it.

## Setup

RischIntegrate.jl needs Julia 1.12 or later.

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

An unevaluated integral is returned when RischIntegrate.jl proves that there is no elementary
(or supported special-function) antiderivative, does not implement the integrand, or runs past
`timeout`. With `RischIntegrateMethod(catch_errors = false)` its `NotElementary`,
`RischNotImplemented` or `TimedOut` exception is thrown instead.

Some of its answers are sums over the roots of a polynomial, which have no `Symbolics.Num` form.
These also give an unevaluated integral (an `ArgumentError` with `catch_errors = false`), so when
comparing methods, call `RischIntegrate.integrate` directly to tell them apart from failures:

```julia
RischIntegrate.integrate(Symbolics.unwrap(1 / (x^5 - x - 1)), Symbolics.unwrap(x))
```

Answers may contain special functions such as `expinti`, `sinint`, `erf` or `li2`.
