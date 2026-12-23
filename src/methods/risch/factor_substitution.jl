@inline is_exact_finite_number(c)::Bool = (c isa Integer || c isa Rational) && isfinite(c)

@inline is_same_symbol(f, x)::Bool = f === x || (hash(f) == hash(x) && isequal(f, x))

@inline function is_simple_factor(f)::Bool
    SymbolicUtils.isconst(f) && return false
    iscall(f) || return true
    op = operation(f)
    return op !== (*) && op !== (/)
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

function match_monomial_derivative(radicand, factor, inverted::Bool, x)
    f = radicand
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
    coeff_node = nothing
    if iscall(f) && operation(f) === (*)
        args = arguments(f)
        length(args) == 2 || return nothing
        a = args[1]
        if SymbolicUtils.isconst(a)
            c = unwrap_const(a)
            is_exact_finite_number(c) && !iszero(c) || return nothing
            coeff_node = a
            f = args[2]
        else
            return nothing
        end
    end
    degree = substitution_monomial_degree(f, x)
    degree === nothing && return nothing
    if inverted || factor === nothing
        return false
    end
    factor_degree = substitution_monomial_degree(factor, x)
    factor_degree === nothing || factor_degree != degree - 1 ? (return false) : nothing
    coefficient = coeff_node === nothing ? Rational{BigInt}(1) : Rational{BigInt}(unwrap_const(coeff_node))
    return coefficient * degree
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
            p = numerator(power)
            # For these positive powers, the cube-root primitive's derivative has a removable pole at zero.
            if inverse ? p < 0 && mod(p, 3) == 2 : p > 0 && mod(p, 3) == 1
                return nothing
            end
            return args[1]
        end
    end
    return nothing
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
    radicand = substitution_radicand(f, inverse)
    return radicand !== nothing && iscall(radicand) && substitution_argument(radicand, x) ? 1 : 0
end

function substitution_scale(factors, derivative_factors, x)
    length(factors) == length(derivative_factors) || return nothing
    remaining = copy(factors)
    scale = Rational{BigInt}(1)
    for (factor, inverse) in derivative_factors
        index = findfirst(t -> t[2] == inverse && isequal(t[1], factor), remaining)
        if index === nothing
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

function integrate_substituted_radical(radical, radicand, inverse::Bool, coefficient, x; max_residue_degree)
    t = substitute(radical, Dict(radicand => x); fold = Val(true))
    transformed = inverse ? coefficient / t : coefficient * t
    result = try
        integrate_linear_radicals(transformed, x; max_residue_degree)
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError} || rethrow()
        nothing
    end
    result === nothing && return nothing
    result = SymbolicUtils.Rewriters.Postwalk(format_substitution_primitive)(result)
    return substitute(result, Dict(x => radicand); fold = Val(true))
end

function widen_substitution_constant(s)
    c = unwrap_const(s)
    return c isa Union{Integer, Rational} ? big(c) : nothing
end

function widen_substitution_constants(t, x)
    filter = SymbolicUtils.issym(x) ? Returns(true) : node -> !isequal(node, x)
    return SymbolicUtils.Rewriters.Postwalk(widen_substitution_constant; filter)(t)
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
            d = Symbolics.derivative(Symbolics.wrap(widen_substitution_constants(radicand, x)), Symbolics.wrap(x))
            if derivative_factors === nothing
                derivative_factors = empty(factors)
            else
                empty!(derivative_factors)
            end
            derivative_scalar = substitution_factors!(derivative_factors, Symbolics.unwrap(d))
            derivative_scalar === nothing && continue
            prefactor = [factors[j] for j in eachindex(factors) if j != i]
            scale = substitution_scale(prefactor, derivative_factors, x)
            scale === nothing && continue
        end

        result = integrate_substituted_radical(
            radical, radicand, inverse, scalar * scale / derivative_scalar, x; max_residue_degree
        )
        result !== nothing && return result
    end
    return nothing
end
