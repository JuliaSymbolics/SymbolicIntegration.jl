# RUBI's integration rules from OpenSymbolicRules (OSR) JSON files, loaded into the rule
# engine of `RuleBasedMethod` (`rule3`, `apply_rule`, `repeated_prewalk`).
#
# Each OSR rule has a pattern (`["Int", integrand, "x_symbol"]`), a list of constraints
# and a result, written as MathJSON-like arrays `[head, args...]`. A rule becomes the
# same `pattern => condition ? result : nothing` pair as the translated rules in
# `rules2/`: pattern variables `a_` are `~a`, defaults `a.` are `~!a`, the integration
# variable is `~x`, constraints and results call the utility functions of
# `rules_utility_functions.jl`. A rule that uses a head without a translation here, or a
# utility the package does not define for that number of arguments, is skipped, and the
# head is counted in `OSRRuleSet.unsupported`.
#
# OSR keeps `rules/` exactly as converted from RUBI and publishes corrections in
# `docs/rubi-errata.json`; they are applied when the rules are loaded. Rule files are
# tried in RUBI's load order (`osr_load_order.txt`), which sets rule priority.

"""
    OSRRuleSet

Rules loaded from an OpenSymbolicRules Integration checkout by [`load_osr_rules`](@ref).

# Fields

- `dir::String`: The checkout the rules were read from.
- `rules::Vector{Pair{Expr, Expr}}`: Two host steps (a constant integrand, constant
  factors), then the translated rules in RUBI's load order.
- `identifiers::Vector{String}`: `"<rule file>#<rule id>"` for each rule.
- `skipped::Vector{Tuple{String, String}}`: `(identifier, reason)` for each rule not loaded.
- `unsupported::Dict{String, Int}`: Heads without a translation, and how many rules use each.
- `errata::Vector{String}`: Identifiers of the rules changed or added by OSR's errata.
"""
struct OSRRuleSet
    dir::String
    rules::Vector{Pair{Expr, Expr}}
    identifiers::Vector{String}
    skipped::Vector{Tuple{String, String}}
    unsupported::Dict{String, Int}
    errata::Vector{String}
end

function Base.show(io::IO, rs::OSRRuleSet)
    return print(io, "OSRRuleSet(", length(rs.rules), " rules, ", length(rs.skipped), " skipped, from ", rs.dir, ")")
end

struct OSRUnsupported <: Exception
    head::String
end

# functions: OSR head => the Julia name used in results and patterns
const OSR_FUNCTIONS = Dict{String, Any}(
    "Sqrt" => :sqrt, "Exp" => :exp,
    "Sin" => :sin, "Cos" => :cos, "Tan" => :tan, "Cot" => :cot, "Sec" => :sec, "Csc" => :csc,
    # RUBI's inert trig functions
    "sin" => :sin, "cos" => :cos, "tan" => :tan, "cot" => :cot, "sec" => :sec, "csc" => :csc,
    "Sinh" => :sinh, "Cosh" => :cosh, "Tanh" => :tanh, "Coth" => :coth, "Sech" => :sech, "Csch" => :csch,
    "Asin" => :asin, "Acos" => :acos, "Atan" => :atan, "Acot" => :acot, "Asec" => :asec, "Acsc" => :acsc,
    "Asinh" => :asinh, "Acosh" => :acosh, "Atanh" => :atanh, "Acoth" => :acoth, "Asech" => :asech, "Acsch" => :acsch,
    "Abs" => :abs, "Sign" => :sign,
    "Erf" => :(SpecialFunctions.erf), "Erfi" => :(SpecialFunctions.erfi),
    "Gamma" => :(SpecialFunctions.gamma), "LogGamma" => :(SpecialFunctions.loggamma),
    "ExpIntegralEi" => :(SpecialFunctions.expinti), "ExpIntegralE" => :(SpecialFunctions.expint),
    "SinIntegral" => :(SpecialFunctions.sinint), "CosIntegral" => :(SpecialFunctions.cosint),
    "SinhIntegral" => :sinhintegral, "CoshIntegral" => :coshintegral,
    "PolyLog" => :(PolyLog.reli),
    "FresnelS" => :(FresnelIntegrals.fresnels), "FresnelC" => :(FresnelIntegrals.fresnelc),
    "EllipticE" => :elliptic_e, "EllipticF" => :elliptic_f, "EllipticPi" => :elliptic_pi,
    "Hypergeometric2F1" => :hypergeometric2f1, "AppellF1" => :appell_f1,
    "BesselJ" => :(SpecialFunctions.besselj), "BesselY" => :(SpecialFunctions.bessely),
    "BesselI" => :(SpecialFunctions.besseli), "BesselK" => :(SpecialFunctions.besselk),
)

# predicates and utilities: OSR head => (Julia function, negated)
const OSR_UTILITIES = Dict{String, Tuple{Symbol, Bool}}(
    "EqQ" => (:eq, false), "NeQ" => (:eq, true), "Equal" => (:eq, false), "Unequal" => (:eq, true),
    "IntegerQ" => (:ext_isinteger, false), "IntegersQ" => (:ext_isinteger, false),
    "IGtQ" => (:igt, false), "IGeQ" => (:ige, false), "ILtQ" => (:ilt, false), "ILeQ" => (:ile, false),
    "GtQ" => (:gt, false), "GeQ" => (:ge, false), "LtQ" => (:lt, false), "LeQ" => (:le, false),
    "PosQ" => (:pos, false), "NegQ" => (:neg, false),
    "RationalQ" => (:isrational, false), "FractionQ" => (:isfraction, false),
    "HalfIntegerQ" => (:half_integer, false), "OddQ" => (:ext_isodd, false), "EvenQ" => (:ext_iseven, false),
    "PolyQ" => (:poly, false), "PolynomialQ" => (:poly, false),
    "LinearQ" => (:linear, false), "LinearMatchQ" => (:linear_without_simplify, false),
    "LinearPairQ" => (:linear_pair, false),
    "QuadraticQ" => (:quadratic, false), "QuadraticMatchQ" => (:quadratic_without_simplify, false),
    "BinomialQ" => (:isbinomial, false), "BinomialMatchQ" => (:isbinomial_without_simplify, false),
    "GeneralizedBinomialQ" => (:generalized_binomial, false),
    "TrinomialQ" => (:trinomial, false), "TrinomialMatchQ" => (:trinomial_without_simplify, false),
    "GeneralizedTrinomialQ" => (:generalized_trinomial, false),
    "GeneralizedTrinomialMatchQ" => (:generalized_trinomial_without_simplify, false),
    "SumQ" => (:issum, false), "NonsumQ" => (:issum, true), "ProductQ" => (:isprod, false),
    "PowerQ" => (:ispow, false), "AtomQ" => (:atom, false),
    "SimplerQ" => (:simpler, false), "SumSimplerQ" => (:sumsimpler, false),
    "InverseFunctionFreeQ" => (:contains_inverse_function, true),
    "IntegralFreeQ" => (:contains_int, true),
    "ComplexFreeQ" => (:complexfree, false), "TrigQ" => (:istrig, false),
    "RationalFunctionQ" => (:rational_function, false), "AlgebraicFunctionQ" => (:algebraic_function, false),
    "FunctionOfExponentialQ" => (:function_of_exponential, false),
    "PerfectSquareQ" => (:perfect_square, false), "NiceSqrtQ" => (:nice_sqrt, false),
    "IntLinearQ" => (:int_linear, false), "IntBinomialQ" => (:int_binomial, false),
    "IntQuadraticQ" => (:int_quadratic, false), "MonomialQ" => (:monomial, false),
    "Rt" => (:rt, false), "Dist" => (:dist, false), "Simp" => (:simp, false),
    "D" => (:derivative, false),
    "FreeFactors" => (:free_factors, false), "NonfreeFactors" => (:nonfree_factors, false),
    "FreeTerms" => (:free_addednds, false), "NonfreeTerms" => (:nonfree_addends, false),
    "FracPart" => (:fracpart, false), "IntPart" => (:intpart, false), "Together" => (:together, false),
    "Numerator" => (:ext_num, false), "Numer" => (:ext_num, false),
    "Denominator" => (:ext_den, false), "Denom" => (:ext_den, false),
    "Simplify" => (:simplify, false), "FullSimplify" => (:simplify, false),
    "SimplifyIntegrand" => (:ext_simplify, false),
    "Coefficient" => (:ext_coeff, false), "Coeff" => (:ext_coeff, false),
    "ExpandIntegrand" => (:ext_expand, false), "ExpandTrig" => (:ext_expand, false),
    "Expand" => (:ext_expand, false), "ExpandToSum" => (:expand_to_sum, false),
    "ExpandLinearProduct" => (:expand_linear_product, false),
    "ExpandTrigReduce" => (:expand_trig_reduce, false),
    "PolynomialRemainder" => (:poly_remainder, false), "PolynomialQuotient" => (:poly_quotient, false),
    "PolynomialDivide" => (:polynomial_divide, false),
    "Expon" => (:exponent_of, false), "Exponent" => (:exponent_of, false),
    "LeafCount" => (:expression_node_count, false),
    "BinomialDegree" => (:binomial_degree, false),
    "GeneralizedBinomialDegree" => (:generalized_binomial_degree, false),
    "TrinomialDegree" => (:trinomial_degree, false),
    "GeneralizedTrinomialDegree" => (:generalized_trinomial_degree, false),
    "Mod" => (:mod, false), "Floor" => (:floor, false), "Quotient" => (:div, false),
    "Factorial" => (:factorial, false), "GCD" => (:gcd, false),
    "Greater" => (:>, false), "Less" => (:<, false),
    "GreaterEqual" => (:>=, false), "LessEqual" => (:<=, false),
)

const OSR_CONSTANTS = Dict{String, Any}(
    "Pi" => :π, "E" => :ℯ, "ImaginaryI" => :im, "I" => :im,
    "True" => true, "False" => false, "\$UseGamma" => :USE_GAMMA,
)

_osr_app(n) = n isa AbstractVector && !isempty(n) && n[1] isa AbstractString
_osr_head(n) = _osr_app(n) ? n[1] : nothing

# the value of a node with only numbers in it, exactly, or nothing
function _osr_number(n)
    n isa Integer && return n
    _osr_app(n) || return nothing
    h = n[1]
    h in ("Add", "Multiply", "Power", "Rational") || return nothing
    as = Any[_osr_number(a) for a in n[2:end]]
    any(isnothing, as) && return nothing
    h == "Add" && return sum(as)
    h == "Multiply" && return prod(as)
    h == "Rational" && return as[1] // as[2]
    b, e = as
    e isa Integer || return nothing
    e >= 0 && return big(b)^e
    iszero(b) && return nothing
    return 1 // big(b)^(-e)
end
_osr_small(v::Rational) = isone(denominator(v)) ? _osr_small(numerator(v)) : Rational{Int}(v)
_osr_small(v::Integer) = typemin(Int) <= v <= typemax(Int) ? Int(v) : v

_osr_slot(s) = Expr(:call, :~, Symbol(s))
_osr_defslot(s) = Expr(:call, :~, Expr(:call, :!, Symbol(s)))

# ---- patterns

function osr_pattern(n)
    v = _osr_number(n)
    v === nothing || return _osr_small(v)
    n isa AbstractFloat && return n
    if n isa AbstractString
        endswith(n, "_") && return _osr_slot(n[1:(end - 1)])
        endswith(n, "_.") && return _osr_defslot(n[1:(end - 2)])
        endswith(n, ".") && return _osr_defslot(n[1:(end - 1)])
        n == "E" && return :ℯ
        n == "Pi" && return π
        throw(OSRUnsupported("pattern literal $n"))
    end
    _osr_app(n) || throw(OSRUnsupported("pattern node"))
    h, as = n[1], n[2:end]
    if h == "Multiply"
        fs = Any[osr_pattern(a) for a in as if a != 1]
        isempty(fs) && return 1
        length(fs) == 1 && return fs[1]
        return Expr(:call, :*, fs...)
    elseif h == "Add"
        return Expr(:call, :+, map(osr_pattern, as)...)
    elseif h == "Power"
        return Expr(:call, :^, osr_pattern(as[1]), osr_pattern(as[2]))
    elseif h == "Log" && length(as) == 1
        return Expr(:call, :log, osr_pattern(as[1]))
    elseif haskey(OSR_FUNCTIONS, h)
        f = OSR_FUNCTIONS[h]
        f isa Symbol || (f = f.args[end].value)     # match by the function's name
        return Expr(:call, f, map(osr_pattern, as)...)
    end
    throw(OSRUnsupported(h))
end

# ---- constraints and results

mutable struct _OSRContext
    locals::Set{String}
    id::String
end

_osr_conj(cs) = isempty(cs) ? true : foldl((a, b) -> Expr(:&&, a, b), cs)

function _osr_freeq(as, c)
    us = _osr_head(as[1]) == "List" ? as[1][2:end] : Any[as[1]]
    return Expr(:call, :!, Expr(:call, :contains_var, (osr_expr(u, c) for u in us)..., osr_expr(as[2], c)))
end

function _osr_with(as, c)
    _osr_head(as[1]) == "List" || throw(OSRUnsupported("With without a list"))
    c = _OSRContext(copy(c.locals), c.id)
    block = Any[]
    for b in as[1][2:end]
        (_osr_head(b) == "Set" && b[2] isa AbstractString) || throw(OSRUnsupported("With binding"))
        push!(block, Expr(:(=), Symbol(b[2]), osr_expr(b[3], c)))
        push!(c.locals, b[2])
    end
    push!(block, osr_expr(as[2], c))
    return Expr(:let, Expr(:block), Expr(:block, block...))
end

function osr_expr(n, c::_OSRContext)
    v = _osr_number(n)
    v === nothing || return _osr_small(v)
    n isa AbstractFloat && return n
    n isa Bool && return n
    if n isa AbstractString
        n in c.locals && return Symbol(n)
        haskey(OSR_CONSTANTS, n) && return OSR_CONSTANTS[n]
        occursin(r"^[A-Za-z][A-Za-z0-9]*$", n) || throw(OSRUnsupported("name $n"))
        return _osr_slot(n)
    end
    _osr_app(n) || throw(OSRUnsupported("node"))
    h, as = n[1], n[2:end]
    tr(a) = osr_expr(a, c)
    if h == "Multiply"
        fs = Any[tr(a) for a in as if a != 1]
        isempty(fs) && return 1
        length(fs) == 1 && return fs[1]
        return Expr(:call, :*, fs...)
    elseif h == "Add"
        return Expr(:call, :+, map(tr, as)...)
    elseif h == "Power"
        e = _osr_number(as[2])
        if e isa Integer && e < 0
            d = e == -1 ? tr(as[1]) : Expr(:call, :^, tr(as[1]), _osr_small(-e))
            return Expr(:call, :⨸, 1, d)
        end
        return Expr(:call, :^, tr(as[1]), tr(as[2]))
    elseif h == "Log"
        length(as) == 1 && return Expr(:call, :log, tr(as[1]))
        return Expr(:call, :⨸, Expr(:call, :log, tr(as[2])), Expr(:call, :log, tr(as[1])))
    elseif h == "And"
        return _osr_conj(map(tr, as))
    elseif h == "Or"
        return foldl((a, b) -> Expr(:||, a, b), map(tr, as))
    elseif h == "Not"
        return Expr(:call, :!, tr(as[1]))
    elseif h == "FreeQ"
        return _osr_freeq(as, c)
    elseif h == "MemberQ" && _osr_head(as[1]) == "List"
        return Expr(:call, :in, tr(as[2]), Expr(:vect, map(tr, as[1][2:end])...))
    elseif h == "TrueQ" && as[1] == "\$UseGamma"
        return :USE_GAMMA
    elseif h == "SimplerSqrtQ"
        return Expr(:call, :simpler, Expr(:call, :rt, tr(as[1]), 2), Expr(:call, :rt, tr(as[2]), 2))
    elseif h == "RemoveContent"
        return tr(as[1])
    elseif h == "Star" || (h == "Dist" && length(as) == 2)
        return Expr(:call, :dist, tr(as[1]), tr(as[2]), _osr_slot("x"))
    elseif h == "IntSum" && length(as) == 2
        return Expr(:call, :_osr_int_sum, tr(as[1]), tr(as[2]))
    elseif h == "Simp" && length(as) == 1
        return Expr(:call, :simplify, tr(as[1]))
    elseif h == "Erfc"
        return Expr(:call, :-, 1, Expr(:call, :(SpecialFunctions.erf), tr(as[1])))
    elseif h == "Int" || h == "IntHide"
        return Expr(:call, :∫, tr(as[1]), tr(as[2]))
    elseif h == "Subst" && _osr_head(as[1]) == "Int"
        i = as[1]
        return Expr(:call, :int_and_subst, tr(i[2]), tr(i[3]), tr(as[2]), tr(as[3]), c.id)
    elseif h == "Subst"
        return Expr(:call, :substitute, tr(as[1]), Expr(:call, :Dict, Expr(:call, :(=>), tr(as[2]), tr(as[3]))))
    elseif h == "With" || h == "Module"
        return _osr_with(as, c)
    elseif h == "Condition"
        return Expr(:if, tr(as[2]), tr(as[1]), :nothing)
    elseif h == "If" && length(as) == 3
        return Expr(:if, tr(as[1]), tr(as[2]), tr(as[3]))
    elseif h == "HypergeometricPFQ" && all(a -> _osr_head(a) == "List", as[1:2])
        return Expr(:call, :hypergeometricpFq, Expr(:vect, map(tr, as[1][2:end])...), Expr(:vect, map(tr, as[2][2:end])...), tr(as[3]))
    elseif haskey(OSR_FUNCTIONS, h)
        return Expr(:call, OSR_FUNCTIONS[h], map(tr, as)...)
    elseif haskey(OSR_UTILITIES, h)
        f, negated = OSR_UTILITIES[h]
        _osr_has_method(f, length(as)) || throw(OSRUnsupported("$h/$(length(as))"))
        call = Expr(:call, f === :derivative ? :(Symbolics.derivative) : f, map(tr, as)...)
        return negated ? Expr(:call, :!, call) : call
    end
    throw(OSRUnsupported(h))
end

function _osr_has_method(f::Symbol, n::Int)
    g = f === :derivative ? Symbolics.derivative : isdefined(@__MODULE__, f) ? getglobal(@__MODULE__, f) : nothing
    g === nothing && return false
    return any(m -> m.nargs - 1 == n || (m.isva && m.nargs - 2 <= n), methods(g))
end

"""
    osr_rule(rule, identifier) -> Pair{Expr, Expr}

Translate one OSR rule (a parsed JSON object with `pattern`, `constraints` and `result`)
into a rule for the rule engine. Throws `OSRUnsupported` for a rule using a head
without a translation.
"""
function osr_rule(r, identifier::AbstractString)
    p = r["pattern"]
    (_osr_head(p) == "Int" && length(p) == 3) || throw(OSRUnsupported("pattern without Int"))
    c = _OSRContext(Set{String}(), identifier)
    res = r["result"]
    for h in ("Unintegrable", "CannotIntegrate")
        occursin("\"$h\"", _osr_json_string(res)) && throw(OSRUnsupported(h))
    end
    lhs = osr_pattern(p[2])
    conds = Any[osr_expr(k, c) for k in r["constraints"]]
    rhs = osr_expr(res, c)
    body = isempty(conds) ? rhs : Expr(:if, _osr_conj(conds), rhs, :nothing)
    return lhs => :(
        try
            $body
        catch err
            _osr_rule_failed(err)
        end
    )
end

# A rule whose condition or result throws (a utility given arguments it has no method
# for, or returning `nothing` inside an expression) is passed over: the engine goes on
# to the next rule, as for a rule whose condition is false.
_osr_rule_failed(err) = err isa InterruptException ? rethrow() : nothing

_osr_json_string(n) = sprint(io -> JSON.print(io, n))

# IntSum[u, x]: the integral of a sum, term by term, the terms free of x integrated at once
function _osr_int_sum(u, x)
    u = SymbolicUtils.unwrap(u)
    terms = issum(u) ? arguments(u) : Any[u]
    result = sum((t for t in terms if !contains_var(t, x)); init = 0) * x
    for t in terms
        contains_var(t, x) && (result += ∫(t, x))
    end
    return result
end

# Steps RUBI takes outside its rule files, tried before the rules: a constant integrand,
# and constant factors kept outside the integral (RUBI's results keep them outside, so
# its rules never see them; SymbolicUtils' products put them back in). RUBI's own rule
# for a constant integrand is in "9.1 Integrand simplification rules", which its load
# order leaves out.
const OSR_HOST_RULES = [
    "host#constant" => (:(~u) => :(!contains_var(~u, ~x) ? (~u) * (~x) : nothing)),
    "host#factor" => (
        :(~u) => :(
            let c = free_factors(~u, ~x)
                !eq(c, 1) ? dist(c, ∫(nonfree_factors(~u, ~x), ~x), ~x) : nothing
            end
        )
    ),
]

# RUBI's trig rules are stated for sin, tan and csc; its DeactivateTrig (4.1.0.1 #25)
# writes an integrand in cos, cot or sec of linear arguments in those terms with shifted
# arguments (UnifyInertTrigFunction). This stand-in does it for integrands with no sin,
# tan or csc: cos(w) = sin(w + π/2), sec(w) = csc(w + π/2), cot(w) = -tan(w + π/2).
function _osr_unify_trig(u, x)
    u = SymbolicUtils.unwrap(u)
    any(op -> contains_op(op, u), (sin, tan, csc)) && return nothing
    shift = SymbolicUtils.unwrap(Symbolics.Num(π)) / 2
    changed = false
    walk = SymbolicUtils.Postwalk() do t
        (iscall(t) && length(arguments(t)) == 1) || return t
        w = arguments(t)[1]
        (contains_var(w, x) && linear(w, x)) || return t
        op = operation(t)
        op === cos && (changed = true; return sin(w + shift))
        op === sec && (changed = true; return csc(w + shift))
        op === cot && (changed = true; return -tan(w + shift))
        return t
    end
    v = walk(u)
    return changed ? v : nothing
end

const OSR_HOST_SUBSTITUTES = Dict(
    "4.1.0.1#25" => (
        :(~u) => :(
            let v = _osr_unify_trig(~u, ~x)
                v === nothing ? nothing : ∫(v, ~x)
            end
        )
    ),
)

const OSR_LOAD_ORDER = filter!(l -> !isempty(l) && !startswith(l, '#'), readlines(joinpath(@__DIR__, "osr_load_order.txt")))

# a rule file's RUBI name ("1.1.1.1 (a+b x)^m") from its OSR identity
_osr_rubi_name(identity) = identity isa AbstractString ? last(split(identity, '/')) : nothing

function _osr_apply_errata!(rs, identity, recs, file, applied)
    for e in recs
        get(e, "file_identity", nothing) == identity || continue
        id, act = e["rule_id"], get(e, "action", "")
        at = findfirst(r -> r["id"] == id, rs)
        if act == "replace" && at !== nothing
            new = e["replacement"]
            rs[at] = merge(Dict{String, Any}(rs[at]), Dict{String, Any}(k => new[k] for k in ("constraints", "pattern", "result") if haskey(new, k)))
            push!(applied, "$file#$id")
        elseif act == "enable" && at === nothing
            before = findfirst(r -> r["id"] == e["insert_before"], rs)
            before === nothing && continue
            insert!(rs, before, merge(Dict{String, Any}(e["rule"]), Dict{String, Any}("id" => id)))
            push!(applied, "$file#$id")
        end
    end
    return rs
end

"""
    load_osr_rules(dir) -> OSRRuleSet

Load RUBI's integration rules from a checkout of
[OpenSymbolicRules/Integration](https://github.com/OpenSymbolicRules/Integration)
(MIT license) at `dir`: the rule files RUBI 4.16 loads, in its load order, with the
corrections of `docs/rubi-errata.json` applied. Rules that use a head without a
translation are skipped; see the `skipped` and `unsupported` fields.
"""
function load_osr_rules(dir::AbstractString)
    root = joinpath(dir, "rules")
    isdir(root) || throw(ArgumentError("$dir is not an OpenSymbolicRules Integration checkout (no rules/ directory)"))
    byname = Dict{String, String}()
    for (d, _, fs) in walkdir(root), f in fs
        (endswith(f, ".json") && f != "meta.json") || continue
        path = joinpath(d, f)
        name = _osr_rubi_name(get(JSON.parsefile(path), "identity", nothing))
        name === nothing || (byname[name] = path)
    end
    errfile = joinpath(dir, "docs", "rubi-errata.json")
    recs = isfile(errfile) ? collect(JSON.parsefile(errfile)) : Any[]
    rules, ids = Pair{Expr, Expr}[last(r) for r in OSR_HOST_RULES], String[first(r) for r in OSR_HOST_RULES]
    skipped, unsupported, applied = Tuple{String, String}[], Dict{String, Int}(), String[]
    for name in OSR_LOAD_ORDER
        path = get(byname, name, nothing)
        path === nothing && continue
        data = JSON.parsefile(path)
        file = first(split(name, ' '))
        rs = _osr_apply_errata!(collect(Any, data["rules"]), data["identity"], recs, file, applied)
        for r in rs
            identifier = "$file#$(r["id"])"
            if haskey(OSR_HOST_SUBSTITUTES, identifier)
                push!(rules, OSR_HOST_SUBSTITUTES[identifier])
                push!(ids, identifier)
                continue
            end
            rule = try
                osr_rule(r, identifier)
            catch err
                err isa OSRUnsupported || rethrow()
                unsupported[err.head] = get(unsupported, err.head, 0) + 1
                push!(skipped, (identifier, err.head))
                continue
            end
            push!(rules, rule)
            push!(ids, identifier)
        end
    end
    return OSRRuleSet(abspath(dir), rules, ids, skipped, unsupported, applied)
end

const _OSR_RULESETS = Dict{String, OSRRuleSet}()

"""
    osr_rules(dir = ENV["SYMBOLICINTEGRATION_OSR_DIR"]) -> OSRRuleSet

The rules of [`load_osr_rules`](@ref) for `dir`, loaded once per session.
"""
function osr_rules(dir::AbstractString = get(ENV, "SYMBOLICINTEGRATION_OSR_DIR", ""))
    isempty(dir) && throw(ArgumentError("OSRRuleMethod needs a checkout of OpenSymbolicRules/Integration: pass `rules_dir` or set ENV[\"SYMBOLICINTEGRATION_OSR_DIR\"]"))
    return get!(() -> load_osr_rules(dir), _OSR_RULESETS, abspath(dir))
end
