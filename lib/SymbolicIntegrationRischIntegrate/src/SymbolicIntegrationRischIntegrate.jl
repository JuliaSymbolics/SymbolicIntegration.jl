"""
    SymbolicIntegrationRischIntegrate

[RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl) (by
jverzani and contributors, MIT) vendored as an optional backend for
`SymbolicIntegration.jl`, selected explicitly with
[`RischIntegrateMethod`](@ref).

# Example

```julia
using SymbolicIntegration: integrate
using Symbolics, SymbolicIntegrationRischIntegrate

@variables x
integrate(exp(x) / (exp(x) + 1)^2, x, RischIntegrateMethod())
```
"""
module SymbolicIntegrationRischIntegrate

import SymbolicUtils
import Symbolics

import SymbolicIntegration: AbstractIntegrationMethod, integrate, unevaluated_integral

# The vendored engine: the `RischIntegrate` submodule, MIT-licensed,
# by jverzani and contributors. See VENDORING.md next to this file.
include("vendor/RischIntegrate.jl")

export RischIntegrateMethod

"""
    RischIntegrateMethod(; catch_errors=true)

Integration backend using the vendored RischIntegrate.jl engine by
jverzani and contributors (MIT), which implements the Risch algorithm
and related methods directly on `TermInterface` terms.

The engine works on unwrapped `SymbolicUtils` terms: a
`Symbolics.Num` is not itself a term (`iscall` is `false` for it), so
this method unwraps the integrand and variable before the call and
wraps the result back into a `Symbolics.Num`.

# Keyword Arguments

- `catch_errors::Bool=true`: When `true`, the engine's own failure
  signals (`RischNotImplemented`, `NotElementary`, `TimedOut` and
  `RischError` from the vendored `RischIntegrate` submodule) are
  caught and an unevaluated integral is returned. When `false`, they
  propagate to the caller.

# Fields

- `catch_errors::Bool`: Value of `catch_errors`.

# Examples

```jldoctest
julia> using SymbolicIntegration: integrate

julia> using Symbolics, SymbolicIntegrationRischIntegrate

julia> @variables x;

julia> f = exp(x) / (exp(x) + 1)^2;

julia> F = integrate(f, x, RischIntegrateMethod());

julia> dF = expand_derivatives(Differential(x)(F));

julia> F isa Num && iszero(simplify(dF - f; expand = true))
true
```
"""
struct RischIntegrateMethod <: AbstractIntegrationMethod
    catch_errors::Bool

    function RischIntegrateMethod(; catch_errors::Bool = true)
        return new(catch_errors)
    end
end

const ENGINE_FAILURES = (
    RischIntegrate.RischNotImplemented, RischIntegrate.NotElementary,
    RischIntegrate.TimedOut, RischIntegrate.RischError,
)

"""
    integrate(f, x, method::RischIntegrateMethod; kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x` using
the vendored RischIntegrate.jl engine.

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.
- `method::RischIntegrateMethod`: Backend configuration.

# Keyword Arguments

- `kwargs...`: Forwarded to the engine's `integrate` (for example its
  `signs` keyword for parameters of known sign).

# Returns

A `Symbolics.Num` antiderivative, or an unevaluated integral when the
engine cannot solve the problem and `method.catch_errors` is `true`.
Answers the engine can only express as an `IntegralWithRootSums`
(RootSum and numeric hypergeometric terms, which have no
`Symbolics.Num` form yet) also take the unevaluated path; call the
vendored `RischIntegrate.integrate` on unwrapped terms to get that
callable form directly.

# Examples

```julia
using SymbolicIntegration: integrate
using Symbolics, SymbolicIntegrationRischIntegrate

@variables x
integrate(exp(x) / x, x, RischIntegrateMethod())
```
"""
function integrate(
        f::Symbolics.Num, x::Symbolics.Num, method::RischIntegrateMethod; kwargs...
    )
    result = try
        RischIntegrate.integrate(
            SymbolicUtils.unwrap(f), SymbolicUtils.unwrap(x); kwargs...
        )
    catch err
        if method.catch_errors && any(T -> err isa T, ENGINE_FAILURES)
            return unevaluated_integral(f, x)
        end
        rethrow()
    end
    if result isa RischIntegrate.IntegralWithRootSums
        method.catch_errors && return unevaluated_integral(f, x)
        throw(
            RischIntegrate.RischNotImplemented(
                "the antiderivative is an IntegralWithRootSums, which has " *
                    "no Symbolics.Num form yet; call RischIntegrate.integrate " *
                    "on unwrapped terms for the callable form"
            )
        )
    end
    return result isa Number ? Symbolics.Num(result) : Symbolics.wrap(result)
end

end # module
