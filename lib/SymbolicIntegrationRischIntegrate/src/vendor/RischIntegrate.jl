# Vendored verbatim from RischIntegrate.jl (MIT, Copyright (c) 2026
# jverzani <jverzani@gmail.com> and contributors), upstream commit
# 1d293b9e9786703e990f65dbad9d0c2fb89cfaa4. The only local edit to the
# vendored tree is this header replacing the upstream module docstring,
# which read the upstream README at load time. See ../VENDORING.md.
"""
    RischIntegrate

Vendored Risch integration engine by jverzani and contributors (MIT).
See `../VENDORING.md` for provenance. The public entry point of this
subpackage is `SymbolicIntegrationRischIntegrate.RischIntegrateMethod`.
"""
module RischIntegrate

# Write your package code here.
using TermInterface: iscall, operation, arguments, maketerm
using SpecialFunctions: expinti, sinint, cosint, erf, erfi
using PolyLog: li2
import PolyLog
using PrecompileTools: @setup_workload, @compile_workload

include("core.jl")
include("polynomials.jl")
include("fractions.jl")
include("cf_type.jl")
include("factoring.jl")
include("number_fields.jl")
include("hermite_reduction.jl")
include("call_state.jl")
include("rothstein_trager.jl")
include("log_to_atan.jl")
include("quartic_residues.jl")
include("term_input.jl")
include("term_output.jl")
include("tower.jl")
include("constant_fields.jl")
include("flat_constants.jl")
include("structure_theorems.jl")
include("tower_terms.jl")
include("rde_base.jl")
include("risch_de.jl")
include("parametric_rde.jl")
include("monomial_integration.jl")
include("dilogarithms.jl")
include("exp_trig_polynomials.jl")
include("special_functions.jl")
include("real_form.jl")
include("radicals.jl")
include("euler_substitutions.jl")
include("hyperelliptic.jl")
include("kummer.jl")
include("rootsum.jl")
include("tower_real_forms.jl")
include("tower_rootsums.jl")
include("rootsum_numerics.jl")
include("bioche.jl")
include("sturm.jl")
include("inverse_trig.jl")
include("u_substitution.jl")
include("risch_integrate.jl")
include("biquadratic.jl")
include("denest.jl")
include("nested.jl")
include("hypergeometric.jl")
include("gamma_terms.jl")
include("param_radicals.jl")
include("sign_facts.jl")
include("clausen.jl")
include("exp_polylog.jl")
include("log_powers.jl")
include("atanh_subst.jl")
include("polylog_parts.jl")
include("hyp_symbolic.jl")
include("exp_trig_hyp.jl")
include("linearity.jl")
include("nested_subst.jl")
include("constant_scaling.jl")
include("reciprocal_subst.jl")
include("tower_radicals.jl")
include("special_fallback.jl")
include("quartic_split.jl")
include("gaussian_trig.jl")
include("gaussian_symbolic.jl")
include("sqrt_atom.jl")
include("erf_inputs.jl")
include("arg_normalize.jl")
include("trig_products.jl")
include("lambertw.jl")
include("monomial_radicals.jl")
include("kummer_logs.jl")
include("real_log_arguments.jl")
include("integrate_macro.jl")

export integrate, @integrate, TimedOut, sinhint, coshint, clausen2, clausen, repolylog, impolylog, rehyp2f1, imhyp2f1

"""
    integrate(ex, x, ys...; build = nothing, lift = nothing, signs = (), sign = nothing)

Indefinite integral of a symbolic expression over variable x. Iterative integrals are possible.

The keywords control how the answer is rebuilt as a term: `build(op, args...)` makes the term
for the operation `op` (a function such as `+`, `sqrt` or `log`) applied to `args`, and `lift(n)`
turns a Julia number into a term. By default operations are called as functions (for
SymbolicUtils terms, constants such as `sqrt(2)` are built with `TermInterface.maketerm`). See the
README for SymbolicUtils.jl and Symbolics.jl.

Where the form of the answer depends on the sign of an expression in the parameters, `signs`
(pairs such as `a => :positive`) or `sign` (a function) decide it; see [`risch_integrate`](@ref).
"""
# (@nospecializeinfer: a call from compiled code, such as the definite integral below or a user's function,
# is inferred with the argument types as declared, not through the whole integrator for the term type)
Base.@nospecializeinfer integrate(@nospecialize(ex), @nospecialize(x); kw...) = risch_integrate(ex, x; kw...)

function integrate(ex, a, bs...; kw...)
    f = integrate(ex, a; kw...)
    for b in bs
        f = integrate(f, b; kw...)
    end
    return f
end

"""
    integrate(ex, xabs::Tuple)

Definite integral of a symbolic expression over variable `x` from `a` to `b`.

## Example
```julia
@symbolic x
out = integrate(sin(x), (x, 0, pi))
out, simplify(out)
```
"""
function integrate(ex, xabs::Tuple...; kw...)
    isempty(xabs) && throw(ArgumentError("integrate: no variable of integration (integrate(ex, x) or integrate(ex, (x, a, b)))"))
    val = ex
    for (x, a, b) in xabs
        ∫f = integrate(val, x; kw...)
        # (a Julia number, the antiderivative of 0 or 0.0, SymPy #18631: constant in x, so 0; not a symbolic Number such
        # as SymEngine's Basic x, the antiderivative of 1)
        val = ∫f isa RealOrComplex ? zero(∫f) : ∫f(x => b) - ∫f(x => a)
    end
    return val
end

# no variable of integration (integrate(sin(x)) returned sin(x)): an error, not a guess of the variable
integrate(ex; kw...) = throw(ArgumentError("integrate: no variable of integration (integrate(ex, x) or integrate(ex, (x, a, b)))"))

include("precompile.jl")

end
