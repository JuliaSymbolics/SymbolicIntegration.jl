include("string_manipulation_helpers.jl")

# """
# Appends to the statistics file the identifier of the rule applied and
# the problem on which it was applied. This is used to know which rules
# are actually used and which are not.
# """
# function add_statistics(identifier::String, problem::String)
#     open("test/statistics/rules_statistics.txt", "a") do io
#         println(io, identifier, " ", problem)
#     end
# end

"""
    DECLINED

Returned by a rule whose condition holds but which cannot rewrite the integral.
`apply_rule` then stops without trying the remaining rules and reports the
integral as unmatched.
"""
struct Declined end
const DECLINED = Declined()

"""
Applies iteratively rules from the RULES array until a result is found.
Return the solution and rule identifier, or the original problem and
`nothing` if no rule applies or a rule declined.
"""
function apply_rule(problem)
    result = nothing
    a = arguments(problem); integrand = a[1]; integration_var = a[2]
    for (i, rule) in enumerate(RULES)
        result = rule3(rule, integrand, integration_var)
        if result === DECLINED
            VERBOSE && println("Rule $(IDENTIFIERS[i]) declined ", problem)
            return (problem, nothing)
        end
        if result !== nothing
            if result === problem
                VERBOSE && println("Infinite cycle created by rule $(IDENTIFIERS[i]) applied on ", problem)
                continue
            end
            # add_statistics(IDENTIFIERS[i], "$problem")
            if VERBOSE && !in(IDENTIFIERS[i], SILENCE)
                s = pretty_print_rule(rule, IDENTIFIERS[i])
                printstyled("┌-------Applied rule $(IDENTIFIERS[i]) on ")
                printstyled(string(problem); color = :light_red)
                for ss in split(s, '\n')
                    printstyled("\n| "); printstyled(ss; bold = true)
                end
                printstyled("\n└-------with result: ")
                printstyled(string(result), "\n"; color = :light_blue)
            end
            in(IDENTIFIERS[i], SILENCE) && pop!(SILENCE)
            return (result, IDENTIFIERS[i])
        end
    end

    VERBOSE && println("No rule found for ", problem)
    return (problem, nothing)
end

# """
# ins = inverse not simplified
#
# This function creates a term with negative power that doesnt simplify
# automatically to a division, like would happen with the ^ function
# ```
# julia> SymbolicIntegration.ins(Symbolics.unwrap(x))
# x^-1
#
# julia> SymbolicIntegration.ins(Symbolics.unwrap(x^3))
# x^-3
# ```
# """
# function ins(expr)
#     println("called ins with $expr, ",typeof(expr))
#     t = (@rule (~u)^(~m) => ~)(expr)
#     println("t is $t")
#     t!==nothing && return SymbolicUtils.Term{SymbolicUtils.SymReal}(^,[t[:u],-t[:m]])
#     tmp = SymbolicUtils.Term{SymReal}(^,[expr,-1])
#     println("the return is $tmp")
#     return SymbolicUtils.Term{SymbolicUtils.SymReal}(^,[expr,-1])
# end

"""
recursively visits the expression tree.
if it finds a symbol or a real (!iscall) stop the recursion
if it finds a ∫ operation call apply_rule
if it finds another operation continue the recursion in the arguments. (for cases
    like 1+∫(...) )

`visited` accumulates integrals already rewritten on the *current* linear
chain so multi-rule cycles (which `apply_rule`'s single-step identity
check cannot detect) terminate. Each sibling subtree gets a copy of the
ancestor set, so an integral reappearing among its own descendants is
caught while identical integrals in sibling positions stay independent.
"""
function _term_symbolic_factors(term)
    raw_factors = isprod(term) ? arguments(term) : (term,)
    numeric_factors = Any[]
    counts = Dict{Any, Int}()
    order = Any[]
    for f in raw_factors
        c = SymbolicUtils.unwrap_const(f)
        if c isa Number && !(c isa AbstractIrrational)
            push!(numeric_factors, f)
        elseif ispow(f)
            base, exp = arguments(f)
            e = SymbolicUtils.unwrap_const(exp)
            if e isa Integer && !(e isa Bool) && 1 <= e <= typemax(Int)
                mult = Int(e)
            else
                base = f
                mult = 1
            end
            haskey(counts, base) || push!(order, base)
            counts[base] = get(counts, base, 0) + mult
        else
            haskey(counts, f) || push!(order, f)
            counts[f] = get(counts, f, 0) + 1
        end
    end
    return (numeric_factors, counts, order)
end

function _factor_sum_constants(den, int_var)
    terms = arguments(den)
    length(terms) >= 2 || return nothing

    decomposed = map(_term_symbolic_factors, terms)
    (_, first_counts, first_order) = decomposed[1]
    common_order = Any[]
    common_counts = Dict{Any, Int}()
    for base in first_order
        contains_var(base, int_var) && continue
        push!(common_order, base)
        common_counts[base] = first_counts[base]
    end
    isempty(common_counts) && return nothing

    for (_, counts, _) in decomposed[2:end]
        for base in common_order
            haskey(common_counts, base) || continue
            m = get(counts, base, 0)
            if m == 0
                delete!(common_counts, base)
            else
                common_counts[base] = min(common_counts[base], m)
            end
        end
        isempty(common_counts) && return nothing
    end

    common_parts = Any[]
    for base in common_order
        haskey(common_counts, base) || continue
        mult = common_counts[base]
        push!(common_parts, mult == 1 ? base : base^mult)
    end
    common_factor = prod(common_parts)

    reduced_terms = map(decomposed) do (numeric_factors, counts, order)
        parts = copy(numeric_factors)
        for base in order
            rem_mult = counts[base] - get(common_counts, base, 0)
            rem_mult > 0 || continue
            push!(parts, rem_mult == 1 ? base : base^rem_mult)
        end
        isempty(parts) ? 1 : prod(parts)
    end
    reduced_den = sum(reduced_terms)
    symbolic_iszero(reduced_den) && return nothing

    return (common_factor, reduced_den)
end

"""
    factor_constant_denominator(expr)

Factor constant factors independent of the integration variable out of an
additive or multiplicative denominator of `∫(num / den, x)`, returning
`(1 / common_factor, ∫(num / reduced_den, x))` or `nothing` when no such
factor exists.
"""
function factor_constant_denominator(expr)
    iscall(expr) && operation(expr) === ∫ || return nothing
    integrand, int_var = arguments(expr)
    isdiv(integrand) || return nothing
    num, den = arguments(integrand)
    if !contains_var(den, int_var)
        symbolic_iszero(den) && return nothing
        c = SymbolicUtils.unwrap_const(den)
        c isa Number && !(c isa AbstractIrrational) && isone(c) && return nothing
        return (1 ⨸ den, ∫(num, int_var))
    elseif issum(den)
        res = _factor_sum_constants(den, int_var)
        res === nothing && return nothing
        common_factor, reduced_den = res
        return (1 ⨸ common_factor, ∫(num / reduced_den, int_var))
    elseif isprod(den)
        const_factors = Any[]
        var_factors = Any[]
        for f in arguments(den)
            if contains_var(f, int_var)
                push!(var_factors, f)
            else
                push!(const_factors, f)
            end
        end
        (isempty(const_factors) || isempty(var_factors)) && return nothing
        common_factor = prod(const_factors)
        symbolic_iszero(common_factor) && return nothing
        c = SymbolicUtils.unwrap_const(common_factor)
        c isa Number && !(c isa AbstractIrrational) && isone(c) && return nothing
        reduced_den = prod(var_factors)
        if issum(reduced_den)
            sub = _factor_sum_constants(reduced_den, int_var)
            if sub !== nothing
                sub_common, reduced_den = sub
                common_factor = common_factor * sub_common
            end
        end
        return (1 ⨸ common_factor, ∫(num / reduced_den, int_var))
    end
    return nothing
end

const _LINEARITY_RULES = ("0_1_0", "0_1_8", "0_1_12", "0_1_12_1", "0_1_12_2", "0_1_12_3")

function _resolve_rule_result(problem, rewritten, rule_id, visited, check_branches)
    # This rule integrates the logarithmic derivative of a quadratic.
    if check_branches && rule_id == "1_1_2_2_1"
        return substitute(rewritten, log => branch_log)
    end
    result = repeated_prewalk(rewritten; visited, check_branches)
    if !check_branches || !SymbolicUtils.query(_is_real_atanh_call, first(arguments(problem)))
        return result
    end
    if rule_id in _LINEARITY_RULES
        # Linearity checks each integral separately. Keep the original if none advanced.
        return isequal(result, rewritten) && contains_int(result) ? problem : result
    elseif _real_branch_pair_unsafe(result)
        return problem
    end
    return result
end

# TODO add threaded for speed?
function repeated_prewalk(expr; visited::Set = Set(), check_branches::Bool = false)
    !iscall(expr) && return expr # termination condition

    if operation(expr) === ∫
        if expr in visited
            return expr
        end
        push!(visited, expr)
        (new_expr, rule_id) = apply_rule(expr)
        # # r1 and r2 are needed bc of neim problem
        # if !success
        #     r2 = @rule ∫((~n)/*(~~d),~x) => ∫(~n*prod([ins(el) for el in ~~d]),~x)
        #     r2r = r2(expr)
        #     if r2r!==nothing
        #         VERBOSE && println("integration of ", expr, " failed, trying with this mathematically equivalent integrand:\n$r2r")
        #         (new_expr,success) = apply_rule(r2r)
        #         if success && new_expr===expr
        #             success=false
        #         end
        #     end
        # end
        # if !success
        #     r1 = @rule ∫((~n)/(~d),~x) => ∫(~n*ins(~d),~x)
        #     r1r = r1(expr)
        #     if r1r!==nothing
        #         VERBOSE && println("integration of ", expr, " failed, trying with this mathematically equivalent integrand:\n$r1r")
        #         (new_expr,success) = apply_rule(r1r)
        #         # if success we know r1r!=new_expr
        #         # but clud be new_expr==expr
        #         if success && new_expr===expr
        #             success=false
        #         end
        #     end
        # end
        if rule_id !== nothing
            # cannot directly return new_expr because even if a rule
            # is applied the result could still contain integrals
            return _resolve_rule_result(expr, new_expr, rule_id, visited, check_branches)
        else
            # TODO Can this be a bad idea sometimes?
            simplified_expr = simplify(expr, expand = true)
            if simplified_expr !== expr
                VERBOSE && println("integration of ", expr, " failed, trying with the expanded version:\n", simplified_expr)
                (new_expr, rule_id) = apply_rule(simplified_expr)
                if rule_id !== nothing
                    return _resolve_rule_result(expr, new_expr, rule_id, visited, check_branches)
                end
            end
            factored = factor_constant_denominator(simplified_expr)
            if factored !== nothing
                factor, reduced_expr = factored
                if !(reduced_expr in visited)
                    VERBOSE && println("integration of ", expr, " failed, trying with constant denominator factored:\n", factor, " * ", reduced_expr)
                    (factored_expr, factored_rule_id) = apply_rule(reduced_expr)
                    if factored_rule_id !== nothing
                        push!(visited, reduced_expr)
                        return factor * _resolve_rule_result(
                            reduced_expr, factored_expr, factored_rule_id, visited, check_branches
                        )
                    end
                end
            end
            return new_expr
        end
    end

    args = arguments(expr)
    rewritten_args = map(arg -> repeated_prewalk(arg; visited = copy(visited), check_branches), args)
    # Rebuilding unchanged non-arithmetic calls can discard their explicit
    # shape, while arithmetic operators still rebuild so held expressions simplify.
    unchanged = all(arg === rewritten for (arg, rewritten) in zip(args, rewritten_args))
    unchanged && !(operation(expr) in (+, -, *, /, ^)) && return expr
    return maketerm(typeof(expr), operation(expr), rewritten_args, metadata(expr))
end

function integrate_rule_based(integrand::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, int_var::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}; use_gamma::Bool = false, verbose::Bool = false, kwargs...)
    global VERBOSE
    VERBOSE = verbose
    folded = fold_zero_constants(integrand)
    check_branches = SymbolicUtils.query(_is_real_atanh_call, folded)
    return repeated_prewalk(∫(folded, int_var); check_branches)
end
