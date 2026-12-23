@inline is_exact_finite_number(c)::Bool = (c isa Integer || c isa Rational) && isfinite(c)

@inline is_same_symbol(f, x)::Bool = f === x || (hash(f) == hash(x) && isequal(f, x))

@inline function is_simple_factor(f)::Bool
    SymbolicUtils.isconst(f) && return false
    iscall(f) || return true
    op = operation(f)
    return op !== (*) && op !== (/)
end

@inline function excluded_cube_root_power(p::Integer, inverse::Bool)::Bool
    # For these powers, the cube-root primitive's derivative has a removable pole at zero.
    return inverse ? p < 0 && mod(p, 3) == 2 : p > 0 && mod(p, 3) == 1
end

function substitution_factors!(factors, f::Number, inverse::Bool = false)
    is_exact_finite_number(f) && !iszero(f) || return nothing
    scalar = Rational{BigInt}(f)
    return inverse ? inv(scalar) : scalar
end

function substitution_factors!(factors, f, inverse::Bool = false)
    if SymbolicUtils.isconst(f)
        c = unwrap_const(f)
        is_exact_finite_number(c) && !iszero(c) || return nothing
        scalar = Rational{BigInt}(c)
        return inverse ? inv(scalar) : scalar
    end
    if iscall(f)
        op = operation(f)
        if op === (*)
            scalar = 1 // 1
            for arg in arguments(f)
                c = substitution_factors!(factors, arg, inverse)
                c === nothing && return nothing
                scalar *= c
            end
            return scalar
        elseif op === (/)
            args = arguments(f)
            a = substitution_factors!(factors, args[1], inverse)
            a === nothing && return nothing
            b = substitution_factors!(factors, args[2], !inverse)
            b === nothing && return nothing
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
    if SymbolicUtils.issym(f)
        return is_same_symbol(f, x) ? 1 : nothing
    end
    iscall(f) && operation(f) === (^) || return nothing
    args = arguments(f)
    base = args[1]
    SymbolicUtils.issym(base) && is_same_symbol(base, x) || return nothing
    exponent = args[2]
    SymbolicUtils.isconst(exponent) || return nothing
    n = exact_integer_value(unwrap_const(exponent))
    return n !== nothing && n > 0 ? n : nothing
end

function substitution_monomial_slope(f, x)
    if operation(f) === (+)
        terms = arguments(f)
        length(terms) == 2 || return nothing
        a, b = terms[1], terms[2]
        if SymbolicUtils.isconst(a)
            is_exact_finite_number(unwrap_const(a)) || return nothing
            f = b
        elseif SymbolicUtils.isconst(b)
            is_exact_finite_number(unwrap_const(b)) || return nothing
            f = a
        else
            return nothing
        end
    end
    coefficient = 1
    if iscall(f) && operation(f) === (*)
        args = arguments(f)
        length(args) == 2 || return nothing
        a = args[1]
        if SymbolicUtils.isconst(a)
            c = unwrap_const(a)
            is_exact_finite_number(c) && !iszero(c) || return nothing
            coefficient = c
            f = args[2]
        else
            return nothing
        end
    end
    degree = substitution_monomial_degree(f, x)
    degree === nothing && return nothing
    return coefficient, degree
end

function match_monomial_derivative(radicand, factor, inverted::Bool, x)
    monomial = substitution_monomial_slope(radicand, x)
    monomial === nothing && return nothing
    if inverted || factor === nothing
        return false
    end
    coefficient, degree = monomial
    factor_degree = substitution_monomial_degree(factor, x)
    factor_degree === nothing || factor_degree != degree - 1 ? (return false) : nothing
    return Rational{BigInt}(coefficient) * degree
end

function substitution_argument(f::Number, x)::Bool
    return is_exact_finite_number(f)
end

function substitution_argument(f, x)::Bool
    if SymbolicUtils.isconst(f)
        return is_exact_finite_number(unwrap_const(f))
    end
    if SymbolicUtils.issym(f)
        return is_same_symbol(f, x)
    end
    iscall(f) || return false
    op = operation(f)
    if op === (^)
        args = arguments(f)
        exponent = args[2]
        SymbolicUtils.isconst(exponent) && exact_integer_value(unwrap_const(exponent)) !== nothing || return false
        return substitution_argument(args[1], x)
    end
    if op === (+) || op === (*) || op === (/) ||
            op === sqrt || op === cbrt || op === sin || op === cos ||
            op === exp || op === log
        for arg in arguments(f)
            substitution_argument(arg, x) || return false
        end
        return true
    end
    return false
end

function radical_power(f)
    iscall(f) || return nothing
    op = operation(f)
    if op === sqrt
        return arguments(f)[1], 1 // 2
    elseif op === cbrt
        return arguments(f)[1], 1 // 3
    elseif op === (^)
        args = arguments(f)
        exponent = args[2]
        SymbolicUtils.isconst(exponent) || return nothing
        power = unwrap_const(exponent)
        if power isa Rational && denominator(power) in (2, 3)
            return args[1], power
        end
        n = exact_integer_value(power)
        if n !== nothing && !iszero(n)
            inner = radical_power(args[1])
            if inner !== nothing
                combined = big(inner[2]) * n
                denominator(combined) in (2, 3) && return inner[1], combined
            end
        end
    end
    return nothing
end

function substitution_radicand(f, inverse::Bool)
    iscall(f) || return nothing
    op = operation(f)
    if op === sqrt
        return arguments(f)[1]
    elseif op === cbrt
        return inverse ? arguments(f)[1] : nothing
    elseif op === (^)
        args = arguments(f)
        exponent = args[2]
        SymbolicUtils.isconst(exponent) || return nothing
        power = unwrap_const(exponent)
        power isa Rational || return nothing
        den = denominator(power)
        if den == 2
            return args[1]
        elseif den == 3
            excluded_cube_root_power(numerator(power), inverse) && return nothing
            return args[1]
        end
    end
    return nothing
end

function has_rational_radicand(f, x, inverse::Bool)::Bool
    iscall(f) || return false
    info = radical_power(f)
    if info !== nothing
        radicand, power = info
        if denominator(power) == 3 && excluded_cube_root_power(numerator(power), inverse)
            return false
        end
        return iscall(radicand) && substitution_argument(radicand, x)
    end
    op = operation(f)
    if op === (+) || op === (*)
        for arg in arguments(f)
            has_rational_radicand(arg, x, inverse) && return true
        end
        return false
    elseif op === (/)
        args = arguments(f)
        return has_rational_radicand(args[1], x, inverse) ||
            has_rational_radicand(args[2], x, !inverse)
    elseif op === (^)
        args = arguments(f)
        SymbolicUtils.isconst(args[2]) || return false
        n = exact_integer_value(unwrap_const(args[2]))
        n === nothing && return false
        return has_rational_radicand(args[1], x, n < 0 ? !inverse : inverse)
    end
    return false
end

function scan_substitution_structure(f, x, inverse::Bool = false, found::Bool = false)::Int
    if SymbolicUtils.isconst(f)
        c = unwrap_const(f)
        return is_exact_finite_number(c) && !iszero(c) ? Int(found) : -1
    end
    iscall(f) || return Int(found)
    op = operation(f)
    if op === (*)
        for arg in arguments(f)
            status = scan_substitution_structure(arg, x, inverse, found)
            status < 0 && return -1
            status > 0 && (found = true)
        end
        return Int(found)
    elseif op === (/)
        args = arguments(f)
        s1 = scan_substitution_structure(args[1], x, inverse, found)
        s1 < 0 && return -1
        s2 = scan_substitution_structure(args[2], x, !inverse, s1 > 0)
        s2 < 0 && return -1
        return s2
    end
    found && return 1
    return has_rational_radicand(f, x, inverse) ? 1 : 0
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

function has_cube_root_removable_pole(f)::Bool
    iscall(f) || return false
    op, args = operation(f), arguments(f)
    if op === (^)
        base, exponent = args
        if SymbolicUtils.isconst(exponent)
            n = exact_integer_value(unwrap_const(exponent))
            if n !== nothing && n >= 4 && mod(n, 3) == 1 && iscall(base) && operation(base) === cbrt
                return true
            end
        end
    end
    return any(has_cube_root_removable_pole, args)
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
    if rational && !quadratic_scope && has_cube_root_removable_pole(result)
        return nothing
    end
    return substitute(result, Dict(t => radicand); fold = Val(true))
end

function integrate_substituted_radical(radical, radicand, inverse::Bool, coefficient, x; max_residue_degree)
    t = substitute(radical, Dict(radicand => x); fold = Val(true))
    transformed = inverse ? coefficient / t : coefficient * t
    return substitution_primitive(transformed, x, radicand; max_residue_degree)
end

function integrate_single_radical_substitution(factors, scalar, x; max_residue_degree)
    derivative_factors = nothing
    for (i, (radical, inverse)) in pairs(factors)
        radicand = substitution_radicand(radical, inverse)
        radicand === nothing && continue
        iscall(radicand) || continue

        other_factor, other_inverted = length(factors) == 2 ? factors[3 - i] : (nothing, false)
        monomial = match_monomial_derivative(radicand, other_factor, other_inverted, x)
        if monomial === false
            continue
        elseif monomial isa Rational{BigInt}
            derivative_scalar = monomial
            scale = Rational{BigInt}(1)
        else
            substitution_argument(radicand, x) || continue
            if derivative_factors === nothing
                derivative_factors = empty(factors)
            end
            derivative_scalar = substitution_derivative_factors!(derivative_factors, radicand, x)
            derivative_scalar === nothing && continue
            prefactor = [factors[j] for j in eachindex(factors) if j != i]
            length(prefactor) == length(derivative_factors) || continue
            scale = match_substitution_factors!(prefactor, derivative_factors, x; allow_affine = true)
            scale === nothing && continue
        end

        result = integrate_substituted_radical(
            radical, radicand, inverse, scalar * scale / derivative_scalar, x; max_residue_degree
        )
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

function record_stem_signature!(stem_signatures, incompatible_stems, radicand)::Bool
    parts = split_substitution_radicand(radicand)
    parts === nothing && return true
    stem, coefficient, offset = parts
    stem in incompatible_stems && return false
    previous = get(stem_signatures, stem, nothing)
    if previous === nothing
        stem_signatures[stem] = (coefficient, offset)
        return true
    elseif previous[1] != coefficient || previous[2] != offset
        push!(incompatible_stems, stem)
        return false
    end
    return true
end

function collect_substitution_radicands!(radicands, stem_signatures, incompatible_stems, f, x, inverse::Bool, seen::IdDict{Any, UInt8})
    iscall(f) || return true
    bit = inverse ? 0x02 : 0x01
    prev = get(seen, f, 0x00)
    (prev & bit) != 0x00 && return true
    seen[f] = prev | bit

    info = radical_power(f)
    if info !== nothing
        radicand, power = info
        iscall(radicand) && substitution_argument(radicand, x) || return true
        den = denominator(power)
        if den == 2
            monomial = substitution_monomial_slope(radicand, x)
            if monomial !== nothing
                coefficient, degree = monomial
                if iseven(degree) && !(coefficient > 0 && substitution_offset(radicand) > 0)
                    return false
                end
            end
        elseif den == 3 && excluded_cube_root_power(numerator(power), inverse)
            return false
        end
        record_stem_signature!(stem_signatures, incompatible_stems, radicand) && push!(radicands, radicand)
        return true
    end

    op, args = operation(f), arguments(f)
    if op === (+) || op === (*)
        for arg in args
            collect_substitution_radicands!(radicands, stem_signatures, incompatible_stems, arg, x, inverse, seen) || return false
        end
    elseif op === (/)
        collect_substitution_radicands!(radicands, stem_signatures, incompatible_stems, args[1], x, inverse, seen) || return false
        collect_substitution_radicands!(radicands, stem_signatures, incompatible_stems, args[2], x, !inverse, seen) || return false
    elseif op === (^)
        if SymbolicUtils.isconst(args[2])
            n = exact_integer_value(unwrap_const(args[2]))
            if n !== nothing
                return collect_substitution_radicands!(
                    radicands, stem_signatures, incompatible_stems, args[1], x, n < 0 ? !inverse : inverse, seen
                )
            end
        end
        return collect_substitution_radicands!(radicands, stem_signatures, incompatible_stems, args[1], x, inverse, seen)
    end
    return true
end

function rational_substitution_candidates(factors, x)
    stem_signatures = Dict{typeof(x), Tuple{Any, Any}}()
    incompatible_stems = Set{typeof(x)}()
    radicands = typeof(x)[]
    seen = IdDict{Any, UInt8}()
    for (factor, inverse) in factors
        collect_substitution_radicands!(radicands, stem_signatures, incompatible_stems, factor, x, inverse, seen) || return nothing
    end
    if !isempty(incompatible_stems)
        filter!(radicands) do r
            parts = split_substitution_radicand(r)
            return parts === nothing || !(parts[1] in incompatible_stems)
        end
    end
    return unique!(radicands)
end

function integrate_rational_factor_substitution(f, factors, scalar, x; max_residue_degree)
    candidates = rational_substitution_candidates(factors, x)
    (candidates === nothing || isempty(candidates)) && return nothing
    derivative_factors = empty(factors)
    quadratic_checked = false
    quadratic_scope = false
    for radicand in candidates
        derivative_scalar = substitution_derivative_factors!(derivative_factors, radicand, x)
        derivative_scalar === nothing && continue
        remaining = copy(factors)
        match_substitution_factors!(remaining, derivative_factors, x) === nothing && continue
        isempty(remaining) && continue
        # A lone radical uses the domain checks in the single-radical substitution.
        if length(remaining) == 1 && radical_power(only(remaining)[1]) !== nothing
            continue
        end
        if !quadratic_checked
            quadratic_checked = true
            scope = quadratic_radical_scope(f, x)
            if scope !== nothing
                # Repeated-zero quadratics fall through to SplitQuadraticEuler;
                # distinct-zero and empty-domain quadratics decline.
                scope.a > 0 && scope.vertex > 0 || return nothing
                quadratic_scope = true
            end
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

    if iscall(f)
        op = operation(f)
        if op === (*) || op === (/)
            args = arguments(f)
            if length(args) == 2
                f1, f2 = args[1], args[2]
                if is_simple_factor(f1) && is_simple_factor(f2)
                    inv2 = op === (/)
                    need_general = false
                    r1 = substitution_radicand(f1, false)
                    if r1 !== nothing && iscall(r1)
                        m1 = match_monomial_derivative(r1, f2, inv2, x)
                        if m1 isa Rational{BigInt}
                            result = integrate_substituted_radical(f1, r1, false, inv(m1), x; max_residue_degree)
                            result !== nothing && return result
                        elseif m1 === nothing && substitution_argument(r1, x)
                            need_general = true
                        end
                    elseif r1 === nothing && has_rational_radicand(f1, x, false)
                        need_general = true
                    end
                    if !need_general
                        r2 = substitution_radicand(f2, inv2)
                        if r2 !== nothing && iscall(r2)
                            m2 = match_monomial_derivative(r2, f1, false, x)
                            if m2 isa Rational{BigInt}
                                result = integrate_substituted_radical(f2, r2, inv2, inv(m2), x; max_residue_degree)
                                result !== nothing && return result
                            elseif m2 === nothing && substitution_argument(r2, x)
                                need_general = true
                            end
                        elseif r2 === nothing && has_rational_radicand(f2, x, inv2)
                            need_general = true
                        end
                    end
                    need_general || return nothing
                end
            end
        end
    end

    scan_substitution_structure(f, x) > 0 || return nothing
    factors = Tuple{typeof(x), Bool}[]
    scalar = substitution_factors!(factors, f)
    (scalar === nothing || length(factors) < 2) && return nothing

    result = integrate_single_radical_substitution(factors, scalar, x; max_residue_degree)
    result === nothing || return result
    return integrate_rational_factor_substitution(f, factors, scalar, x; max_residue_degree)
end
