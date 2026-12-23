function substitution_factors!(factors, f, inverse = false)
    f = unwrap_const(f)
    if f isa Number
        f isa Union{Integer, Rational} && isfinite(f) && !iszero(f) || return nothing
        scalar = Rational{BigInt}(f)
        return inverse ? inv(scalar) : scalar
    end
    if iscall(f)
        op, args = operation(f), arguments(f)
        if op === (*)
            scalar = 1 // 1
            for arg in args
                c = substitution_factors!(factors, arg, inverse)
                c === nothing && return nothing
                scalar *= c
            end
            return scalar
        elseif op === (/)
            a = substitution_factors!(factors, args[1], inverse)
            b = substitution_factors!(factors, args[2], !inverse)
            (a === nothing || b === nothing) && return nothing
            return a * b
        end
    end
    push!(factors, (f, inverse))
    return 1 // 1
end

function substitution_factor_ratio(f, d, x)
    iscall(f) && operation(f) === (+) && iscall(d) && operation(d) === (+) || return nothing
    a, b, affine = Symbolics.linear_expansion(f, x)
    c, e, derivative_affine = Symbolics.linear_expansion(d, x)
    affine && derivative_affine || return nothing
    a, b, c, e = map(unwrap_const, (a, b, c, e))
    all(v -> v isa Union{Integer, Rational} && isfinite(v), (a, b, c, e)) || return nothing
    iszero(c) && return nothing
    ratio = Rational{BigInt}(a) / c
    # A power-of-two scale preserves the cancellation near an affine factor's zero.
    ispow2(abs(numerator(ratio))) && ispow2(denominator(ratio)) || return nothing
    return b == ratio * e ? ratio : nothing
end

function substitution_monomial_degree(f, x)
    isequal(f, x) && return 1
    iscall(f) && operation(f) === (^) || return nothing
    base, exponent = arguments(f)
    n = unwrap_const(exponent)
    return isequal(base, x) && n isa Integer && n > 0 ? n : nothing
end

function substitution_monomial_slope(f, x)
    if operation(f) === (+)
        terms = arguments(f)
        length(terms) == 2 || return nothing
        a, b = terms
        constant = unwrap_const(a)
        if constant isa Union{Integer, Rational}
            f = b
        else
            constant, f = unwrap_const(b), a
        end
        constant isa Union{Integer, Rational} && isfinite(constant) || return nothing
    end
    coefficient = 1
    if iscall(f) && operation(f) === (*)
        args = arguments(f)
        length(args) == 2 || return nothing
        a, f = args
        coefficient = unwrap_const(a)
        coefficient isa Union{Integer, Rational} && isfinite(coefficient) && !iszero(coefficient) || return nothing
    end
    degree = substitution_monomial_degree(f, x)
    degree === nothing && return nothing
    return coefficient, degree
end

function substitution_argument(f, x)
    f = unwrap_const(f)
    f isa Union{Integer, Rational} && return isfinite(f)
    isequal(f, x) && return true
    iscall(f) || return false
    op, args = operation(f), arguments(f)
    op === (^) && !(unwrap_const(args[2]) isa Integer) && return false
    op in (+, *, /, ^, sqrt, cbrt, sin, cos, exp, log) || return false
    return all(a -> substitution_argument(a, x), args)
end

function substitution_radicand(f, inverse = nothing)
    iscall(f) || return nothing
    op, args = operation(f), arguments(f)
    op === sqrt && return args[1]
    power = if op === cbrt
        1 // 3
    elseif op === (^)
        unwrap_const(args[2])
    else
        return nothing
    end
    power isa Rational && denominator(power) in (2, 3) || return nothing
    if inverse !== nothing && denominator(power) == 3
        p = numerator(power)
        # For these positive powers, the cube-root primitive's derivative has a removable pole at zero.
        if inverse ? p < 0 && mod(p, 3) == 2 : p > 0 && mod(p, 3) == 1
            return nothing
        end
    end
    return args[1]
end

function has_substitution_radicand(f, x, inverse = false)
    iscall(f) || return false
    op, args = operation(f), arguments(f)
    if op === (*)
        return any(a -> has_substitution_radicand(a, x, inverse), args)
    elseif op === (/)
        return has_substitution_radicand(args[1], x, inverse) ||
            has_substitution_radicand(args[2], x, !inverse)
    end
    radicand = substitution_radicand(f, inverse)
    return radicand !== nothing && iscall(radicand) && substitution_argument(radicand, x)
end

function match_substitution_factors!(remaining, derivative_factors, x; allow_affine = false)
    scale = Rational{BigInt}(1)
    for (factor, inverse) in derivative_factors
        index = findfirst(t -> t[2] == inverse && isequal(t[1], factor), remaining)
        if index === nothing && allow_affine
            for (i, (candidate, inverted)) in pairs(remaining)
                inverted == inverse || continue
                ratio = substitution_factor_ratio(candidate, factor, x)
                ratio === nothing && continue
                scale *= inverse ? inv(ratio) : ratio
                index = i
                break
            end
        end
        index === nothing && return nothing
        deleteat!(remaining, index)
    end
    return scale
end

function widen_substitution_constant(s)
    c = unwrap_const(s)
    return c isa Union{Integer, Rational} ? big(c) : nothing
end

function widen_substitution_constants(t, x)
    filter = SymbolicUtils.issym(x) ? Returns(true) : node -> !isequal(node, x)
    return SymbolicUtils.Rewriters.Postwalk(widen_substitution_constant; filter)(t)
end

function substitution_derivative_factors!(factors, radicand, x)
    d = Symbolics.derivative(Symbolics.wrap(widen_substitution_constants(radicand, x)), Symbolics.wrap(x))
    empty!(factors)
    return substitution_factors!(factors, Symbolics.unwrap(d))
end

function format_substitution_primitive(f)
    c = unwrap_const(f)
    if c isa BigInt && typemin(Int) < c <= typemax(Int)
        return Int(c)
    elseif c isa Rational{BigInt}
        n, d = numerator(c), denominator(c)
        if typemin(Int) < n <= typemax(Int) && d <= typemax(Int)
            return Int(n) // Int(d)
        end
    end
    if iscall(f) && operation(f) === (^)
        base, exponent = arguments(f)
        n = unwrap_const(exponent)
        if n isa Integer && n >= 3 && isodd(n) && iscall(base) && operation(base) === sqrt
            # Differentiating the half power avoids a removable division by zero.
            return arguments(base)[1]^(n // 2)
        end
    end
    return nothing
end

function substitution_primitive(transformed, t, radicand; max_residue_degree, rational = false, quadratic_scope = false)
    result = try
        integrate_linear_radicals(
            transformed, t; max_residue_degree, decline_zero_denominator = rational, decline_nonnegative_poles = quadratic_scope
        )
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError} || rethrow()
        return nothing
    end
    result === nothing && return nothing
    result = SymbolicUtils.Rewriters.Postwalk(format_substitution_primitive)(result)
    return substitute(result, Dict(t => radicand); fold = Val(true))
end

function integrate_single_radical_substitution(factors, scalar, x; max_residue_degree)
    derivative_factors = empty(factors)
    for (i, (radical, inverse)) in pairs(factors)
        radicand = substitution_radicand(radical, inverse)
        radicand === nothing && continue
        iscall(radicand) || continue

        monomial = substitution_monomial_slope(radicand, x)
        if monomial === nothing
            substitution_argument(radicand, x) || continue
            derivative_scalar = substitution_derivative_factors!(derivative_factors, radicand, x)
            derivative_scalar === nothing && continue
            prefactor = [factors[j] for j in eachindex(factors) if j != i]
            length(prefactor) == length(derivative_factors) || continue
            scale = match_substitution_factors!(prefactor, derivative_factors, x; allow_affine = true)
            scale === nothing && continue
        else
            coefficient, degree = monomial
            length(factors) == 2 || continue
            factor, inverted = factors[3 - i]
            !inverted && substitution_monomial_degree(factor, x) == degree - 1 || continue
            derivative_scalar = Rational{BigInt}(coefficient) * degree
            scale = 1
        end

        t = substitute(radical, Dict(radicand => x); fold = Val(true))
        c = scalar * scale / derivative_scalar
        transformed = inverse ? c / t : c * t
        result = substitution_primitive(transformed, x, radicand; max_residue_degree)
        result === nothing || return result
    end
    return nothing
end

function substitution_offset(radicand)
    operation(radicand) === (+) || return 0
    return sum((big(unwrap_const(a)) for a in arguments(radicand) if unwrap_const(a) isa Number); init = 0)
end

function split_substitution_radicand(radicand)
    offset = 0
    if iscall(radicand) && operation(radicand) === (+)
        has_offset = false
        non_numeric_count = 0
        single_non_numeric = radicand
        for arg in arguments(radicand)
            c = unwrap_const(arg)
            if c isa Number
                c isa Union{Integer, Rational} && isfinite(c) || return nothing
                if has_offset
                    offset = big(offset) + big(c)
                else
                    offset = c
                    has_offset = true
                end
            else
                non_numeric_count += 1
                single_non_numeric = arg
            end
        end
        non_numeric_count == 0 && return nothing
        stem = non_numeric_count == 1 ? single_non_numeric : radicand - offset
    else
        stem = radicand
    end
    coefficient = 1
    if iscall(stem) && operation(stem) === (*)
        args = arguments(stem)
        if length(args) == 2
            c1 = unwrap_const(args[1])
            if c1 isa Union{Integer, Rational} && isfinite(c1) && !iszero(c1)
                coefficient = c1
                stem = args[2]
            else
                c2 = unwrap_const(args[2])
                if c2 isa Union{Integer, Rational} && isfinite(c2) && !iszero(c2)
                    coefficient = c2
                    stem = args[1]
                end
            end
        end
    end
    return stem, coefficient, offset
end

function direct_radical_radicand(term)
    radicand = substitution_radicand(term)
    radicand === nothing || return radicand
    iscall(term) || return nothing
    op, args = operation(term), arguments(term)
    if op === (*) && length(args) == 2
        c1 = unwrap_const(args[1])
        if c1 isa Union{Integer, Rational} && isfinite(c1) && !iszero(c1)
            return substitution_radicand(args[2])
        end
        c2 = unwrap_const(args[2])
        if c2 isa Union{Integer, Rational} && isfinite(c2) && !iszero(c2)
            return substitution_radicand(args[1])
        end
    elseif op === (/)
        c1 = unwrap_const(args[1])
        if c1 isa Union{Integer, Rational} && isfinite(c1) && !iszero(c1)
            return substitution_radicand(args[2])
        end
    end
    return nothing
end

function collect_incompatible_stems!(stem_signatures, incompatible_stems, f, x)
    function record!(rad)
        rad !== nothing && iscall(rad) && substitution_argument(rad, x) || return
        parts = split_substitution_radicand(rad)
        parts === nothing && return
        stem, coefficient, offset = parts
        stem in incompatible_stems && return
        previous = get(stem_signatures, stem, nothing)
        if previous === nothing
            stem_signatures[stem] = (coefficient, offset)
        elseif previous[1] != coefficient || previous[2] != offset
            push!(incompatible_stems, stem)
        end
        return
    end

    direct = direct_radical_radicand(f)
    if direct !== nothing
        record!(direct)
    elseif iscall(f) && operation(f) === (+)
        for arg in arguments(f)
            record!(direct_radical_radicand(arg))
        end
    end
    return
end

function collect_substitution_radicands!(radicands, f, x, incompatible_stems = nothing)
    iscall(f) || return true
    op, args = operation(f), arguments(f)
    radicand = substitution_radicand(f)
    if radicand !== nothing
        iscall(radicand) && substitution_argument(radicand, x) || return true
        if op === sqrt || (op === (^) && denominator(unwrap_const(args[2])) == 2)
            monomial = substitution_monomial_slope(radicand, x)
            if monomial !== nothing
                coefficient, degree = monomial
                coefficient < 0 && iseven(degree) && substitution_offset(radicand) <= 0 && return false
            end
        end
        if incompatible_stems !== nothing && !isempty(incompatible_stems)
            parts = split_substitution_radicand(radicand)
            parts !== nothing && parts[1] in incompatible_stems && return true
        end
        push!(radicands, radicand)
    elseif op in (+, *, /, ^)
        return all(arg -> collect_substitution_radicands!(radicands, arg, x, incompatible_stems), args)
    end
    return true
end

function rational_substitution_candidates(factors, x)
    stem_signatures = Dict{typeof(x), Tuple{Any, Any}}()
    incompatible_stems = Set{typeof(x)}()
    for (factor, _) in factors
        collect_incompatible_stems!(stem_signatures, incompatible_stems, factor, x)
    end
    radicands = typeof(x)[]
    for (factor, _) in factors
        collect_substitution_radicands!(radicands, factor, x, incompatible_stems) || return nothing
    end
    return unique!(radicands)
end

function integrate_rational_factor_substitution(factors, scalar, x; max_residue_degree, quadratic_scope = false)
    candidates = rational_substitution_candidates(factors, x)
    (candidates === nothing || isempty(candidates)) && return nothing
    derivative_factors = empty(factors)
    for radicand in candidates
        derivative_scalar = substitution_derivative_factors!(derivative_factors, radicand, x)
        derivative_scalar === nothing && continue
        remaining = copy(factors)
        match_substitution_factors!(remaining, derivative_factors, x) === nothing && continue
        isempty(remaining) && continue
        # A lone radical uses the domain checks in the single-radical substitution.
        if length(remaining) == 1 && substitution_radicand(only(remaining)[1]) !== nothing
            continue
        end

        t = Symbolics.unwrap(Symbolics.variable(gensym(:u)))
        replacements = Dict(radicand => t)
        offset = substitution_offset(radicand)
        stem = radicand - offset
        shifted = t - offset
        replacements[stem] = shifted
        stem_factors = empty!(derivative_factors)
        coefficient = substitution_factors!(stem_factors, stem)
        if coefficient !== nothing && length(stem_factors) == 1
            factor, inverse = only(stem_factors)
            inverse || (replacements[factor] = shifted / coefficient)
        end

        transformed = scalar / derivative_scalar
        for (factor, inverse) in remaining
            g = substitute(factor, replacements; fold = Val(true))
            transformed = inverse ? transformed / g : transformed * g
        end
        result = substitution_primitive(transformed, t, radicand; max_residue_degree, rational = true, quadratic_scope)
        result === nothing || return result
    end
    return nothing
end

function integrate_factor_substitution(f, x; max_residue_degree)
    SymbolicUtils.issym(x) || return nothing
    factors = Tuple{typeof(x), Bool}[]
    scalar = substitution_factors!(factors, f)
    (scalar === nothing || length(factors) < 2) && return nothing

    if has_substitution_radicand(f, x)
        result = integrate_single_radical_substitution(factors, scalar, x; max_residue_degree)
        result === nothing || return result
    end
    # The quadratic Euler primitive keeps its centered factors and pole guards for clustered poles,
    # so a quadratic radical integrand is substituted only when every pole is real and negative.
    quadratic_scope = quadratic_radical_scope(f, x) !== nothing
    return integrate_rational_factor_substitution(factors, scalar, x; max_residue_degree, quadratic_scope)
end
