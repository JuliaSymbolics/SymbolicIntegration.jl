# Method dispatch system for SymbolicIntegration.jl

"""
    AbstractIntegrationMethod

Abstract interface for symbolic integration backends.

A concrete method must subtype `AbstractIntegrationMethod` and provide an
`integrate(f, x, method; kwargs...)` dispatch for symbolic `f` and `x`. The
method owns backend-specific keyword arguments; callers can use the two-argument
form when the backend is selected automatically, or pass a concrete method to
select one implementation explicitly. Implementations should return a
`Symbolics.Num` antiderivative or an unevaluated symbolic integral when the
backend cannot solve the problem.

# Minimal interface

```julia
struct MyMethod <: AbstractIntegrationMethod end

function integrate(f::Symbolics.Num, x::Symbolics.Num, ::MyMethod; kwargs...)
    # Return a symbolic antiderivative or an unevaluated integral.
end
```

The generic interface is intentionally based on dispatch rather than a
registration table. Do not mutate the built-in method types or rely on
internal rule functions when implementing a backend.

# Interface rules

1. Define a concrete subtype with only configuration state needed by the
   backend.
2. Add an `integrate(f, x, method; kwargs...)` method; do not replace the
   generic two-argument dispatch.
3. Accept symbolic integrands and variables as `Symbolics.Num` values and
   return a symbolic result, including an unevaluated integral when the backend
   cannot solve the input.
4. Keep backend-specific keywords on the concrete method and forward only
   keywords that the backend understands.

# Generic usage

```julia
struct MyMethod <: AbstractIntegrationMethod end

function integrate(f::Symbolics.Num, x::Symbolics.Num, ::MyMethod; kwargs...)
    return f * x
end

@variables x
integrate(x, x, MyMethod())
```
"""
abstract type AbstractIntegrationMethod end

"""
    RischMethod(; use_algebraic_closure=false, catch_errors=true)

Configure the Risch algorithm for symbolic integration of elementary functions.

See [Symbolic parameters](@ref) for the supported parameterized shapes.

# Keyword Arguments

- `use_algebraic_closure::Bool=false`: Whether algebraic roots may be computed
  in an algebraic closure when needed.
- `catch_errors::Bool=true`: Whether recoverable algorithm failures should be
  caught and returned as an unevaluated integral.

# Fields

- `use_algebraic_closure::Bool`: Value of `use_algebraic_closure`.
- `catch_errors::Bool`: Value of `catch_errors`.

# Examples

```julia
method = RischMethod(catch_errors=false)
integrate(1 / (x^2 + 1), x, method)
```
"""
struct RischMethod <: AbstractIntegrationMethod
    use_algebraic_closure::Bool
    catch_errors::Bool

    function RischMethod(; use_algebraic_closure::Bool = false, catch_errors::Bool = true)
        return new(use_algebraic_closure, catch_errors)
    end
end

"""
    RuleBasedMethod(; use_gamma=false, verbose=false)

Configure the rule-based symbolic integration backend.

# Keyword Arguments

- `use_gamma::Bool=false`: Allow gamma-function forms in rule results.
- `verbose::Bool=false`: Print each rule application while integrating.

# Fields

- `use_gamma::Bool`: Value of `use_gamma`.
- `verbose::Bool`: Value of `verbose`.

# Examples

```julia
method = RuleBasedMethod(verbose=true)
integrate(sqrt(1 + x), x, method)
```
"""
struct RuleBasedMethod <: AbstractIntegrationMethod
    use_gamma::Bool
    verbose::Bool

    function RuleBasedMethod(; use_gamma::Bool = false, verbose::Bool = false)
        return new(use_gamma, verbose)
    end
end

"""
    OSRRuleMethod(; rules_dir=ENV["SYMBOLICINTEGRATION_OSR_DIR"], verbose=false)

Integrate with RUBI's rules as published by
[OpenSymbolicRules/Integration](https://github.com/OpenSymbolicRules/Integration)
(MIT license), loaded from their JSON files into the rule engine of
[`RuleBasedMethod`](@ref) in place of the package's own rule files. The rules are read
from a local checkout of that repository, once per session (see
[`load_osr_rules`](@ref)). The automatic method selection never uses this method.

The method installs its rules in the rule engine's global rule table for the length
of the call, so it must not run at the same time as another rule-based integration
in a different task or thread.

# Keyword Arguments

- `rules_dir::AbstractString`: The OpenSymbolicRules Integration checkout. Defaults to
  `ENV["SYMBOLICINTEGRATION_OSR_DIR"]`.
- `verbose::Bool=false`: Print each rule application while integrating.

# Fields

- `rules_dir::String`: Value of `rules_dir`.
- `verbose::Bool`: Value of `verbose`.

# Examples

```julia
using SymbolicIntegration, Symbolics
@variables x a b
integrate((a + b * x)^3, x, OSRRuleMethod(rules_dir = "path/to/Integration"))
```
"""
struct OSRRuleMethod <: AbstractIntegrationMethod
    rules_dir::String
    verbose::Bool

    function OSRRuleMethod(; rules_dir::AbstractString = get(ENV, "SYMBOLICINTEGRATION_OSR_DIR", ""), verbose::Bool = false)
        return new(String(rules_dir), verbose)
    end
end

"""
    RischIntegrateMethod(; catch_errors=true)

Integrate with [RischIntegrate.jl](https://github.com/jverzani/RischIntegrate.jl)
(MIT, by jverzani and contributors), to compare it with [`RischMethod`](@ref) on
the same inputs. The automatic method selection never uses it.

The method is provided by a package extension: RischIntegrate.jl, which needs
Julia 1.12 or later, must be installed and loaded with `import RischIntegrate`.
RischIntegrate.jl also exports a function called `integrate`, so `using RischIntegrate`
makes the unqualified name ambiguous.

# Keyword Arguments

- `catch_errors::Bool=true`: Whether to return an unevaluated integral for
  exceptions defined by RischIntegrate.jl (including `NotElementary`,
  `RischNotImplemented` and `TimedOut`) and for answers without a `Symbolics.Num`
  representation, such as complex-valued symbolic terms and root sums.
  When `false`, the backend exception propagates and an unrepresentable answer
  raises an `ArgumentError`. Exceptions from other modules always propagate.

# Fields

- `catch_errors::Bool`: Value of `catch_errors`.

# Examples

```julia
using SymbolicIntegration, Symbolics
import RischIntegrate

@variables x
integrate(x / sqrt(x^2 + 1), x, RischIntegrateMethod())
```
"""
struct RischIntegrateMethod <: AbstractIntegrationMethod
    catch_errors::Bool

    function RischIntegrateMethod(; catch_errors::Bool = true)
        return new(catch_errors)
    end
end

"""
    integrate(f, x; verbose=false, kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x`, trying the
available rule-based and Risch backends in order.

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.

# Keyword Arguments

- `verbose::Bool=false`: Print backend and rule progress.
- `kwargs...`: Forwarded to the selected backend implementations.

# Returns

A symbolic antiderivative, or an unevaluated integral when no backend can
complete the calculation.

# Examples

```julia
using SymbolicIntegration, Symbolics
@variables x
integrate(2x, x)
integrate(exp(x), x)
```
"""
function integrate(f::Symbolics.Num, x::Symbolics.Num; verbose = false, kwargs...)
    result = integrate_rule_based(f.val, x.val; verbose = verbose, kwargs...)
    !contains_int(result) && return wrap_scalar_result(result)

    verbose && printstyled(" > RuleBasedMethod(use_gamma=false, verbose=$verbose) failed, returning $result \n"; color = :red)
    verbose && printstyled(" > Trying with RischMethod(use_algebraic_closure=false, catch_errors=true)...\n\n"; color = :red)

    result = integrate_risch(f.val, x.val; kwargs...)
    !contains_int(result) && return wrap_scalar_result(result)

    verbose && printstyled("\n > RischMethod(use_algebraic_closure=false, catch_errors=true) failed, returning $result \n"; color = :red)
    verbose && printstyled(" > Sorry we cannot integrate this expression :(\n\n"; color = :red)

    return Symbolics.Num(∫(f, x))
end

"""
    integrate(f::Symbolics.Num, method=nothing; kwargs...)

Integrate a symbolic expression without explicitly passing its variable.

This overload is valid only when `f` contains exactly one symbolic variable.
That variable is selected and the call is forwarded to
`integrate(f, variable, method)`. Expressions with zero or multiple variables
return `nothing` after emitting a warning.

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `method`: `nothing` for automatic selection or an
  [`AbstractIntegrationMethod`](@ref) instance.

# Keyword Arguments

- `kwargs...`: Forwarded to the selected integration method.

# Returns

A symbolic antiderivative when `f` has exactly one variable, or `nothing` with
a warning when it has zero or multiple variables.

# Examples

```julia
@variables x
integrate(exp(x))
```
"""
function integrate(f::Symbolics.Num, method::M = nothing; kwargs...) where {M <: Union{AbstractIntegrationMethod, Nothing}}
    vars = Symbolics.get_variables(f)
    if length(vars) > 1
        @warn "Multiple symbolic variables detect. Please pass the integration variable to the `integrate` function as second argument."
        return nothing
    elseif length(vars) == 1
        integration_variable = first(vars)
    else
        @warn "No integration variable provided"
        return nothing
    end

    method === nothing && return integrate(f, Num(integration_variable); kwargs...)
    return integrate(f, Num(integration_variable), method; kwargs...)
end

"""
    integrate(f, x, method::RischMethod; kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x` using the Risch
algorithm and the configuration in `method`.

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.
- `method::RischMethod`: Risch configuration.

# Keyword Arguments

- `max_radical_residue_degree::Integer=4`: For radicals of one linear radicand
  and square roots of one quadratic radicand, the largest degree of an
  irreducible polynomial defining the residues of the transformed rational
  function. Larger residue degrees raise
  `NotImplementedError`, which `catch_errors=true` turns into an unevaluated
  integral.
- `kwargs...`: Additional backend options forwarded to the Risch implementation.

# Returns

A symbolic antiderivative or an unevaluated integral.

# Examples

```julia
using SymbolicIntegration, Symbolics
@variables x
method = RischMethod(catch_errors=false)
integrate(1 / (x^2 + 1), x, method)
```
"""
function integrate(f::Symbolics.Num, x::Symbolics.Num, method::RischMethod; kwargs...)
    # Call renamed Risch function with method options
    return integrate_risch(
        f, x;
        useQQBar = method.use_algebraic_closure,
        catchNotImplementedError = method.catch_errors,
        catchAlgorithmFailedError = method.catch_errors,
        kwargs...
    )
end

# Symbolics.wrap leaves values of symtype Number unwrapped: unevaluated integrals and
# results built from `Number`-typed parameters.
function wrap_scalar_result(result)
    wrapped = Symbolics.wrap(result)
    wrapped isa SymbolicUtils.BasicSymbolic && SymbolicUtils.symtype(wrapped) <: Number &&
        return Symbolics.Num(wrapped)
    return wrapped
end

"""
    integrate(f, x, method::RuleBasedMethod; kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x` using the
rule-based backend and the configuration in `method`.

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.
- `method::RuleBasedMethod`: Rule-based configuration.

# Keyword Arguments

- `kwargs...`: Additional backend options forwarded to the rule engine.

# Returns

A symbolic antiderivative or an unevaluated integral.

# Examples

```julia
using SymbolicIntegration, Symbolics
@variables x
method = RuleBasedMethod(verbose=true)
integrate(1 / sqrt(1 + x), x, method)
```
"""
function integrate(f::Symbolics.Num, x::Symbolics.Num, method::RuleBasedMethod; kwargs...)
    result = integrate_rule_based(f.val, x.val; verbose = method.verbose, use_gamma = method.use_gamma, kwargs...)
    return wrap_scalar_result(result)
end

"""
    integrate(f, x, method::OSRRuleMethod; kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x` with the
OpenSymbolicRules rules of `method.rules_dir`; see [`OSRRuleMethod`](@ref).

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.
- `method::OSRRuleMethod`: Rule source and options.

# Keyword Arguments

- `kwargs...`: Additional backend options forwarded to the rule engine.

# Returns

A symbolic antiderivative or an unevaluated integral.
"""
function integrate(f::Symbolics.Num, x::Symbolics.Num, method::OSRRuleMethod; kwargs...)
    rs = osr_rules(method.rules_dir)
    previous = RULE_TABLE[]
    RULE_TABLE[] = (rs.rules, rs.identifiers)
    result = try
        integrate_rule_based(f.val, x.val; verbose = method.verbose, kwargs...)
    finally
        RULE_TABLE[] = previous
    end
    return wrap_scalar_result(result)
end

"""
    integrate(f, x, method::RischIntegrateMethod; kwargs...)

Compute the symbolic antiderivative of `f` with respect to `x` using
RischIntegrate.jl, which must be loaded; see [`RischIntegrateMethod`](@ref).

# Arguments

- `f::Symbolics.Num`: Symbolic integrand.
- `x::Symbolics.Num`: Symbolic integration variable.
- `method::RischIntegrateMethod`: Backend configuration.

# Keyword Arguments

- `kwargs...`: Forwarded to `RischIntegrate.integrate`, for example `timeout`
  or `signs`. Custom `build` and `lift` callbacks must produce a result that can
  be represented as a `Symbolics.Num`. For other output formats, call
  `RischIntegrate.integrate` directly on the unwrapped terms.

# Returns

A `Symbolics.Num` antiderivative or an unevaluated integral.

# Examples

```julia
using SymbolicIntegration, Symbolics
import RischIntegrate

@variables x
integrate(exp(x) / x, x, RischIntegrateMethod())
```
"""
function integrate(f::Symbolics.Num, x::Symbolics.Num, method::RischIntegrateMethod; kwargs...)
    return integrate_rischintegrate(f, x, method; kwargs...)
end

# The extension adds the more specific `::RischIntegrateMethod` method.
function integrate_rischintegrate(f, x, ::AbstractIntegrationMethod; kwargs...)
    throw(
        ArgumentError(
            "RischIntegrateMethod requires RischIntegrate.jl: add it to your environment " *
                "and run `import RischIntegrate` (needs Julia 1.12 or later)."
        )
    )
end
