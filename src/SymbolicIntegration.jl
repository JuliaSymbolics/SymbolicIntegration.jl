__precompile__()

"""
    SymbolicIntegration

Symbolic antiderivatives for expressions built with `Symbolics.jl`.

The package provides the [`integrate`](@ref SymbolicIntegration.integrate)
interface and two built-in backends,
[`RuleBasedMethod`](@ref SymbolicIntegration.RuleBasedMethod) and
[`RischMethod`](@ref SymbolicIntegration.RischMethod). Backends are
selected automatically for the two-argument form or explicitly by passing a
method object. The
[`AbstractIntegrationMethod`](@ref SymbolicIntegration.AbstractIntegrationMethod)
interface can be
implemented by packages that provide another integration backend.

# Examples

```julia
using SymbolicIntegration, Symbolics

@variables x
integrate(exp(x), x)
integrate(1 / (x^2 + 1), x, RischMethod())
```
"""
module SymbolicIntegration

    using AbstractAlgebra: AbstractAlgebra
    using Elliptic: Elliptic, E, F, K
    using FresnelIntegrals: FresnelIntegrals
    using HypergeometricFunctions: HypergeometricFunctions
    using Logging: Logging
    using Nemo: Nemo, FieldElem, FieldElement, FracElem, FracField, MPolyRingElem,
        PolyRing, PolyRingElem, QQBarField, QQBarFieldElem, QQFieldElem, RingElem,
        RingElement, algebraic_closure, base_ring, coeff, coefficients, conjugates,
        constant_coefficient, content, data, degree, derivative, det, divexact,
        factor, fraction_field, gen, gens, hnf, integral, is_rational,
        leading_coefficient, map_coefficients, minpoly, modulus, nullspace, nvars,
        polynomial, polynomial_ring, pseudodivrem, residue_field, resultant, roots,
        solve, symbols, valuation, var, var_index, vars, zero_matrix
    using PolyLog: PolyLog
    using SpecialFunctions: SpecialFunctions
    using SymbolicUtils: SymbolicUtils, @rule, @syms, arguments, expand, iscall,
        operation, simplify, substitute, unwrap_const
    using Symbolics: Symbolics, @register_derivative, @register_symbolic, @variables, Num
    using PrecompileTools: @compile_workload, @setup_workload
    using TermInterface: maketerm, metadata
    using JSON: JSON

    # Include Risch method algorithm components
    include("methods/risch/general.jl")
    include("methods/risch/rational_functions.jl")
    include("methods/risch/differential_fields.jl")
    include("methods/risch/complex_fields.jl")
    include("methods/risch/transcendental_functions.jl")
    include("methods/risch/risch_diffeq.jl")
    include("methods/risch/parametric_problems.jl")
    include("methods/risch/coupled_differential_systems.jl")
    include("methods/risch/algebraic_functions.jl")
    include("methods/risch/frontend.jl")
    include("methods/risch/symbolic_parameters.jl")
    include("methods/risch/factor_substitution.jl")

    # include rule based method
    include("methods/rule_based/general.jl")
    include("methods/rule_based/frontend.jl")
    include("methods/rule_based/rules_utility_functions.jl")
    include("methods/rule_based/rules_loader.jl")
    include("methods/rule_based/rule2.jl")
    include("methods/rule_based/one_var_predicates.jl")
    include("methods/rule_based/osr.jl")

    # Add method dispatch system
    include("methods.jl")

    @setup_workload begin
        @variables x
        @compile_workload begin
            integrate(x, x)
            integrate(exp(x), x, RuleBasedMethod())
            integrate(1 / (x^2 + 1), x, RischMethod())
            integrate(1 / (1 + 2cos(x)), x, RischMethod())
            integrate(x * exp(x), x, RischMethod())
            integrate(log(x)^2, x, RischMethod())
            integrate(1 / (x^2 + 2), x, RischMethod())
            integrate(exp(x) * sin(x), x, RischMethod())
            integrate(cos(x) * exp(x) * x, x, RischMethod())
            integrate(cos(x) * log(sin(x)), x, RischMethod())
            integrate(log(x) + log(1 + x) + log(2 + x), x, RischMethod())
            integrate(exp(exp(x) + x), x, RischMethod())
            integrate(acot(cosh(x)) * cosh(x) / sinh(x)^4, x, RischMethod())
        end
    end

    # Export method interface and integrate function
    export AbstractIntegrationMethod, OSRRuleMethod, RischIntegrateMethod, RischMethod, RuleBasedMethod,
        integrate, reload_rules

end # module
