@inline is_exact_finite_number(c)::Bool = (c isa Integer || c isa Rational) && isfinite(c)

@inline exact_big_integer(n::Integer)::BigInt = BigInt(n)

function exact_rational_coefficient(c)::Union{Nothing, Rational{BigInt}}
    c isa Integer && return Rational{BigInt}(c)
    c isa Rational && return Rational{BigInt}(c)
    return nothing
end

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
        return isequal(f, x) ? 1 : nothing
    end
    iscall(f) && operation(f) === (^) || return nothing
    args = arguments(f)
    base = args[1]
    SymbolicUtils.issym(base) && isequal(base, x) || return nothing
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
    raw_coefficient, degree = monomial
    coefficient = exact_rational_coefficient(raw_coefficient)
    coefficient === nothing && return nothing
    degree isa Integer || return nothing
    factor_degree = substitution_monomial_degree(factor, x)
    factor_degree === nothing && return false
    factor_degree isa Integer || return false
    degree_big = exact_big_integer(degree)
    exact_big_integer(factor_degree) == degree_big - 1 || return false
    return coefficient * degree_big
end

function substitution_argument(f::Number, x)::Bool
    return is_exact_finite_number(f)
end

function substitution_argument(f, x)::Bool
    if SymbolicUtils.isconst(f)
        return is_exact_finite_number(unwrap_const(f))
    end
    if SymbolicUtils.issym(f)
        return isequal(f, x)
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

function to_univariate_qq_poly(expr::Number, x, z; max_degree::Int = 64)
    return is_exact_finite_number(expr) ? parent(z)(Nemo.QQ(Rational{BigInt}(expr))) : nothing
end

function to_univariate_qq_poly(expr, x, z; max_degree::Int = 64)
    if SymbolicUtils.isconst(expr)
        c = unwrap_const(expr)
        return is_exact_finite_number(c) ? parent(z)(Nemo.QQ(Rational{BigInt}(c))) : nothing
    end
    if SymbolicUtils.issym(expr)
        return isequal(expr, x) ? z : nothing
    end
    iscall(expr) || return nothing
    op, args = operation(expr), arguments(expr)
    if op === (+)
        acc = zero(z)
        for arg in args
            q = to_univariate_qq_poly(arg, x, z; max_degree)
            q === nothing && return nothing
            acc += q
        end
        return acc
    elseif op === (*)
        acc = one(z)
        for arg in args
            q = to_univariate_qq_poly(arg, x, z; max_degree)
            q === nothing && return nothing
            if !iszero(acc) && !iszero(q) && degree(acc) + degree(q) > max_degree
                return nothing
            end
            acc *= q
        end
        return acc
    elseif op === (/)
        length(args) == 2 || return nothing
        den = args[2]
        SymbolicUtils.isconst(den) || return nothing
        c = unwrap_const(den)
        is_exact_finite_number(c) && !iszero(c) || return nothing
        num = to_univariate_qq_poly(args[1], x, z; max_degree)
        num === nothing && return nothing
        return num * inv(Nemo.QQ(Rational{BigInt}(c)))
    elseif op === (^)
        length(args) == 2 || return nothing
        SymbolicUtils.isconst(args[2]) || return nothing
        n = exact_integer_value(unwrap_const(args[2]))
        (n === nothing || n < 0 || n > max_degree) && return nothing
        base = to_univariate_qq_poly(args[1], x, z; max_degree)
        base === nothing && return nothing
        if degree(base) > 0 && big(n) * degree(base) > max_degree
            return nothing
        end
        return base^Int(n)
    end
    return nothing
end

function normalize_sturm_poly(q)
    iszero(q) && return q
    lc = leading_coefficient(q)
    return q * inv(lc > 0 ? lc : -lc)
end

function polynomial_has_no_real_zeros(p)::Bool
    iszero(p) && return false
    degree(p) == 0 && return true
    isodd(degree(p)) && return false
    sf = divexact(p, gcd(p, derivative(p)))
    isodd(degree(sf)) && return false
    degree(sf) == 0 && return true
    p0 = normalize_sturm_poly(sf)
    p1 = normalize_sturm_poly(derivative(p0))
    seq = [p0, p1]
    while degree(seq[end]) > 0
        r = -rem(seq[end - 1], seq[end])
        iszero(r) && break
        push!(seq, normalize_sturm_poly(r))
    end
    neg_changes = 0
    pos_changes = 0
    prev_neg = 0
    prev_pos = 0
    for q in seq
        s_pos = leading_coefficient(q) > 0 ? 1 : -1
        s_neg = iseven(degree(q)) ? s_pos : -s_pos
        prev_pos != 0 && s_pos != prev_pos && (pos_changes += 1)
        prev_neg != 0 && s_neg != prev_neg && (neg_changes += 1)
        prev_pos = s_pos
        prev_neg = s_neg
    end
    return neg_changes == pos_changes
end

function polynomial_is_empty_real_domain(p)::Bool
    return !iszero(p) && iseven(degree(p)) && leading_coefficient(p) < 0 && polynomial_has_no_real_zeros(p)
end

function is_nonnegative_radicand(expr::Number, x, z)::Bool
    return is_exact_finite_number(expr) && expr >= 0
end

function is_nonnegative_radicand(expr, x, z)::Bool
    if SymbolicUtils.isconst(expr)
        c = unwrap_const(expr)
        return is_exact_finite_number(c) && c >= 0
    end
    if iscall(expr)
        op, args = operation(expr), arguments(expr)
        if op === sqrt
            return is_nonnegative_radicand(args[1], x, z)
        elseif op === exp
            return true
        elseif op === (^)
            if length(args) == 2 && SymbolicUtils.isconst(args[2])
                n = exact_integer_value(unwrap_const(args[2]))
                if n !== nothing
                    n > 0 && iseven(n) && return true
                    n >= 0 && is_nonnegative_radicand(args[1], x, z) && return true
                    n < 0 && is_strictly_positive_radicand(args[1], x, z) && return true
                end
            end
        elseif op === (+) || op === (*)
            all(a -> is_nonnegative_radicand(a, x, z), args) && return true
        elseif op === (/)
            length(args) == 2 && is_nonnegative_radicand(args[1], x, z) &&
                is_strictly_positive_radicand(args[2], x, z) && return true
        end
    end
    p = to_univariate_qq_poly(expr, x, z)
    return p !== nothing && (iszero(p) || (leading_coefficient(p) > 0 && polynomial_has_no_real_zeros(p)))
end

function is_strictly_positive_radicand(expr::Number, x, z)::Bool
    return is_exact_finite_number(expr) && expr > 0
end

function is_strictly_positive_radicand(expr, x, z)::Bool
    if SymbolicUtils.isconst(expr)
        c = unwrap_const(expr)
        return is_exact_finite_number(c) && c > 0
    end
    p = to_univariate_qq_poly(expr, x, z)
    if p !== nothing
        return !iszero(p) && leading_coefficient(p) > 0 && polynomial_has_no_real_zeros(p)
    end
    if iscall(expr)
        op, args = operation(expr), arguments(expr)
        if op === exp
            return true
        elseif op === sqrt
            return is_strictly_positive_radicand(args[1], x, z)
        elseif op === (+)
            return all(a -> is_nonnegative_radicand(a, x, z), args) &&
                any(a -> is_strictly_positive_radicand(a, x, z), args)
        elseif op === (*) || op === (/)
            return all(a -> is_strictly_positive_radicand(a, x, z), args)
        elseif op === (^)
            if length(args) == 2 && SymbolicUtils.isconst(args[2])
                exact_integer_value(unwrap_const(args[2])) !== nothing &&
                    return is_strictly_positive_radicand(args[1], x, z)
            end
        end
    end
    return false
end

function radicand_has_no_real_zeros(radicand, x, z)::Bool
    p = to_univariate_qq_poly(radicand, x, z)
    return p !== nothing ? polynomial_has_no_real_zeros(p) : is_strictly_positive_radicand(radicand, x, z)
end

function radicand_has_simple_zeros(radicand, x, z)::Bool
    if iscall(radicand) && operation(radicand) === (^)
        args = arguments(radicand)
        if length(args) == 2 && SymbolicUtils.isconst(args[2])
            n = exact_integer_value(unwrap_const(args[2]))
            n !== nothing && n >= 2 && return false
        end
    end
    p = to_univariate_qq_poly(radicand, x, z)
    p === nothing && return true
    return !iszero(p) && !polynomial_is_empty_real_domain(p) && degree(gcd(p, derivative(p))) == 0
end

@inline is_sqrt_of_t(f, t)::Bool = iscall(f) && operation(f) === sqrt && isequal(only(arguments(f)), t)

function has_zero_derivative_singularity(expr, t)::Bool
    iscall(expr) || return false
    op, args = operation(expr), arguments(expr)
    if op === sqrt
        return isequal(only(args), t) || has_zero_derivative_singularity(only(args), t)
    elseif op === cbrt
        return isequal(only(args), t) || has_zero_derivative_singularity(only(args), t)
    elseif op === (^)
        base, exponent = args
        if iscall(base) && operation(base) === cbrt && isequal(only(arguments(base)), t)
            if SymbolicUtils.isconst(exponent)
                n = exact_integer_value(unwrap_const(exponent))
                return !(n !== nothing && n >= 5 && mod(n, 3) == 2)
            end
            return true
        elseif iscall(base) && operation(base) === sqrt && isequal(only(arguments(base)), t)
            if SymbolicUtils.isconst(exponent)
                n = exact_integer_value(unwrap_const(exponent))
                return !(n !== nothing && n >= 2 && iseven(n))
            end
            return true
        elseif isequal(base, t) && SymbolicUtils.isconst(exponent)
            p = unwrap_const(exponent)
            if p isa Rational && !isone(denominator(p))
                return !(p > 1)
            end
        end
    end
    return any(a -> has_zero_derivative_singularity(a, t), args)
end

function has_even_root_in_t(expr, t)::Bool
    iscall(expr) || return false
    op, args = operation(expr), arguments(expr)
    if op === sqrt && isequal(only(args), t)
        return true
    elseif op === (^)
        base, exponent = args
        if iscall(base) && operation(base) === sqrt && isequal(only(arguments(base)), t)
            return true
        elseif isequal(base, t) && SymbolicUtils.isconst(exponent)
            p = unwrap_const(exponent)
            p isa Rational && iseven(denominator(p)) && return true
        end
    end
    return any(a -> has_even_root_in_t(a, t), args)
end

function is_linear_sqrt_term(term, t)::Bool
    is_sqrt_of_t(term, t) && return true
    iscall(term) || return false
    op, args = operation(term), arguments(term)
    if op === (*)
        sqrt_count = 0
        for arg in args
            if is_sqrt_of_t(arg, t)
                sqrt_count += 1
            elseif !(SymbolicUtils.isconst(arg) && is_exact_finite_number(unwrap_const(arg)))
                return false
            end
        end
        return sqrt_count == 1
    elseif op === (/)
        length(args) == 2 || return false
        den = args[2]
        return is_linear_sqrt_term(args[1], t) && SymbolicUtils.isconst(den) &&
            is_exact_finite_number(unwrap_const(den)) && !iszero(unwrap_const(den))
    end
    return false
end

function has_only_linear_sqrt_singularity(result, t)::Bool
    if iscall(result) && operation(result) === (+)
        return all(term -> !has_zero_derivative_singularity(term, t) || is_linear_sqrt_term(term, t), arguments(result))
    end
    return is_linear_sqrt_term(result, t)
end

function has_denominator_sqrt_factor(transformed, t, inverse::Bool = false)::Bool
    iscall(transformed) || return false
    op, args = operation(transformed), arguments(transformed)
    if op === (*)
        return any(a -> has_denominator_sqrt_factor(a, t, inverse), args)
    elseif op === (/)
        length(args) == 2 || return false
        return has_denominator_sqrt_factor(args[1], t, inverse) ||
            has_denominator_sqrt_factor(args[2], t, !inverse)
    elseif op === sqrt
        return inverse && isequal(only(args), t)
    elseif op === (^)
        base, exponent = args
        if isequal(base, t) && SymbolicUtils.isconst(exponent)
            p = unwrap_const(exponent)
            if p isa Rational
                return (inverse && p == 1 // 2) || (!inverse && p == -1 // 2)
            end
        end
    end
    return false
end

function is_derivative_safe_substitution(result, transformed, t, radicand, var)::Bool
    _, z = polynomial_ring(Nemo.QQ, :z)
    even_root = has_even_root_in_t(result, t)
    if even_root
        p = to_univariate_qq_poly(radicand, var, z)
        p !== nothing && polynomial_is_empty_real_domain(p) && return false
    end
    has_zero_derivative_singularity(result, t) || return true
    if even_root
        is_strictly_positive_radicand(radicand, var, z) && return true
        return has_only_linear_sqrt_singularity(result, t) &&
            has_denominator_sqrt_factor(transformed, t) &&
            radicand_has_simple_zeros(radicand, var, z)
    end
    return radicand_has_no_real_zeros(radicand, var, z)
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

function substitution_primitive(transformed, t, radicand; max_residue_degree, rational = false, quadratic_scope = false, var = t)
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
    if rational && !quadratic_scope && !is_derivative_safe_substitution(result, transformed, t, radicand, var)
        return nothing
    end
    return substitute(result, Dict(t => radicand); fold = Val(true))
end

function integrate_substituted_radical(radical, radicand, inverse::Bool, coefficient, x; max_residue_degree)
    t = substitute(radical, Dict(radicand => x); fold = Val(true))
    transformed = inverse ? coefficient / t : coefficient * t
    return substitution_primitive(transformed, x, radicand; max_residue_degree)
end

function substitution_call_radicand(radical, inverse::Bool)
    radicand = substitution_radicand(radical, inverse)
    (radicand === nothing || !iscall(radicand)) && return nothing
    return radicand
end

function integrate_single_radical_substitution(factors, scalar, x; max_residue_degree)
    derivative_factors = nothing
    for (i, (radical, inverse)) in pairs(factors)
        radicand = substitution_call_radicand(radical, inverse)
        radicand === nothing && continue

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
        result = substitution_primitive(transformed, t, radicand; max_residue_degree, rational = true, quadratic_scope, var = x)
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
                    for (radical, inverse, other, other_inverted) in (
                            (f1, false, f2, inv2), (f2, inv2, f1, false),
                        )
                        radicand = substitution_call_radicand(radical, inverse)
                        if radicand !== nothing
                            monomial = match_monomial_derivative(
                                radicand, other, other_inverted, x
                            )
                            if monomial isa Rational{BigInt}
                                result = integrate_substituted_radical(
                                    radical, radicand, inverse, inv(monomial), x;
                                    max_residue_degree
                                )
                                result !== nothing && return result
                            elseif monomial === nothing && substitution_argument(radicand, x)
                                need_general = true
                                break
                            end
                        elseif substitution_radicand(radical, inverse) === nothing &&
                                has_rational_radicand(radical, x, inverse)
                            need_general = true
                            break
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
