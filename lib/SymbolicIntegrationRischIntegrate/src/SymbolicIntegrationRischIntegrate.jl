"""
    SymbolicIntegrationRischIntegrate

[RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl) (by
jverzani and contributors, MIT) vendored as an optional backend for
`SymbolicIntegration.jl`, selected explicitly with
[`VendoredRischIntegrateMethod`](@ref).

# Example

```julia
using SymbolicIntegration, Symbolics, SymbolicIntegrationRischIntegrate

@variables x
integrate(exp(x) / (exp(x) + 1)^2, x, VendoredRischIntegrateMethod())
```
"""
module SymbolicIntegrationRischIntegrate

import SymbolicUtils
import Symbolics

import SymbolicIntegration: AbstractIntegrationMethod, integrate, unevaluated_integral

# The vendored engine: the `RischIntegrate` submodule, MIT-licensed,
# by jverzani and contributors. See VENDORING.md next to this file.
include("vendor/RischIntegrate.jl")

export VendoredRischIntegrateMethod

for fn in (RischIntegrate.sinhint, RischIntegrate.coshint, RischIntegrate.clausen2)
    @eval begin
        SymbolicUtils.promote_symtype(::typeof($fn), ::SymbolicUtils.TypeT) = Real
        function SymbolicUtils.promote_shape(::typeof($fn), @nospecialize(s1::SymbolicUtils.ShapeT))
            return SymbolicUtils.ShapeVecT()
        end
    end
end

SymbolicUtils.promote_symtype(::typeof(RischIntegrate.clausen), ::SymbolicUtils.TypeT, ::SymbolicUtils.TypeT) = Real
function SymbolicUtils.promote_shape(
        ::typeof(RischIntegrate.clausen),
        @nospecialize(s1::SymbolicUtils.ShapeT), @nospecialize(s2::SymbolicUtils.ShapeT)
    )
    return SymbolicUtils.ShapeVecT()
end

for fn in (RischIntegrate.repolylog, RischIntegrate.impolylog)
    @eval begin
        function SymbolicUtils.promote_symtype(
                ::typeof($fn),
                ::SymbolicUtils.TypeT, ::SymbolicUtils.TypeT, ::SymbolicUtils.TypeT
            )
            return Real
        end
        function SymbolicUtils.promote_shape(
                ::typeof($fn),
                @nospecialize(s1::SymbolicUtils.ShapeT),
                @nospecialize(s2::SymbolicUtils.ShapeT),
                @nospecialize(s3::SymbolicUtils.ShapeT)
            )
            return SymbolicUtils.ShapeVecT()
        end
    end
end

for fn in (RischIntegrate.rehyp2f1, RischIntegrate.imhyp2f1)
    @eval begin
        function SymbolicUtils.promote_symtype(
                ::typeof($fn),
                ::SymbolicUtils.TypeT, ::SymbolicUtils.TypeT,
                ::SymbolicUtils.TypeT, ::SymbolicUtils.TypeT
            )
            return Real
        end
        function SymbolicUtils.promote_shape(
                ::typeof($fn),
                @nospecialize(s1::SymbolicUtils.ShapeT),
                @nospecialize(s2::SymbolicUtils.ShapeT),
                @nospecialize(s3::SymbolicUtils.ShapeT),
                @nospecialize(s4::SymbolicUtils.ShapeT)
            )
            return SymbolicUtils.ShapeVecT()
        end
    end
end

"""
    VendoredRischIntegrateMethod(; catch_errors=true)

Integration backend using the vendored RischIntegrate.jl engine by
jverzani and contributors (MIT), which implements the Risch algorithm
and related methods directly on `TermInterface` terms.

The engine works on unwrapped `SymbolicUtils` terms: a
`Symbolics.Num` is not itself a term (`iscall` is `false` for it), so
this method unwraps the integrand and variable before the call and
wraps real-valued results back into a `Symbolics.Num`.

# Keyword Arguments

- `catch_errors::Bool=true`: When `true`, the engine's own failure
  signals (`RischNotImplemented`, `NotElementary`, `TimedOut` and
  `RischError` from the vendored `RischIntegrate` submodule),
  `IntegralWithRootSums` results, and outputs without a real
  `Symbolics.Num` representation (such as complex-valued symbolic
  terms or custom `build`/`lift` outputs) return an unevaluated
  integral. When `false`, engine failures propagate,
  `IntegralWithRootSums` throws `RischIntegrate.RischNotImplemented`,
  and other unrepresentable outputs throw `ArgumentError`.

# Fields

- `catch_errors::Bool`: Value of `catch_errors`.

# Examples

```jldoctest
julia> using SymbolicIntegration, Symbolics, SymbolicIntegrationRischIntegrate

julia> @variables x;

julia> f = exp(x) / (exp(x) + 1)^2;

julia> F = integrate(f, x, VendoredRischIntegrateMethod());

julia> dF = expand_derivatives(Differential(x)(F));

julia> F isa Num && iszero(simplify(dF - f; expand = true))
true
```
"""
struct VendoredRischIntegrateMethod <: AbstractIntegrationMethod
    catch_errors::Bool

    function VendoredRischIntegrateMethod(; catch_errors::Bool = true)
        return new(catch_errors)
    end
end

const ENGINE_FAILURES = (
    RischIntegrate.RischNotImplemented, RischIntegrate.NotElementary,
    RischIntegrate.TimedOut, RischIntegrate.RischError,
)

"""
    integrate(f, x, method::VendoredRischIntegrateMethod; kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x` using
the vendored RischIntegrate.jl engine.

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.
- `method::VendoredRischIntegrateMethod`: Backend configuration.

# Keyword Arguments

- `kwargs...`: Forwarded to the engine's `integrate` (for example its
  `signs` keyword for parameters of known sign). Custom `build` and
  `lift` callbacks must produce a result representable as a
  `Symbolics.Num`.

# Returns

A `Symbolics.Num` antiderivative, or an unevaluated integral when
`method.catch_errors` is `true` and the engine fails, returns an
`IntegralWithRootSums`, or produces an output without a real
`Symbolics.Num` representation. With `catch_errors = false`, engine
failures propagate, `IntegralWithRootSums` raises
`RischIntegrate.RischNotImplemented`, and other unrepresentable
results raise `ArgumentError`; call the vendored
`RischIntegrate.integrate` on unwrapped terms directly for those
outputs.

# Examples

```julia
using SymbolicIntegration, Symbolics, SymbolicIntegrationRischIntegrate

@variables x
integrate(exp(x) / x, x, VendoredRischIntegrateMethod())
```
"""
function integrate(
        f::Symbolics.Num, x::Symbolics.Num, method::VendoredRischIntegrateMethod; kwargs...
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
    candidate = result isa Complex && iszero(imag(result)) ? real(result) : result
    value = candidate isa Symbolics.Num ? SymbolicUtils.unwrap(candidate) : candidate
    if applicable(Symbolics.Num, value) && SymbolicUtils.symtype(value) <: Real
        return Symbolics.Num(value)
    end
    method.catch_errors && return unevaluated_integral(f, x)
    throw(
        ArgumentError(
            "RischIntegrate returned a result of type $(typeof(result)) that cannot be " *
                "represented as a Symbolics.Num; call RischIntegrate.integrate on the " *
                "unwrapped terms for other output formats"
        )
    )
end

end # module
