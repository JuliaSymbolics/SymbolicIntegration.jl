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

function substitution_radicand(f, inverse)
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
    if denominator(power) == 3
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
    return radicand !== nothing && !isequal(radicand, x) && iscall(radicand) && substitution_argument(radicand, x)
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

function widen_substitution_constant(s)
    c = unwrap_const(s)
    return c isa Union{Integer, Rational} ? big(c) : nothing
end

function widen_substitution_constants(t, x)
    if SymbolicUtils.issym(x)
        widen = SymbolicUtils.Rewriters.Postwalk() do s
            c = unwrap_const(s)
            return c isa Union{Integer, Rational} ? big(c) : nothing
        end
        return widen(t)
    end
    isequal(t, x) && return t
    widened = widen_substitution_constant(t)
    widened === nothing || return widened
    iscall(t) || return t
    return maketerm(
        typeof(t), operation(t),
        map(a -> widen_substitution_constants(a, x), arguments(t)),
        metadata(t),
    )
end

function integrate_factor_substitution(f, x; max_residue_degree)
    is_risch_variable(x) && has_substitution_radicand(f, x) || return nothing
    factors = Tuple{typeof(x), Bool}[]
    scalar = substitution_factors!(factors, f)
    (scalar === nothing || length(factors) < 2) && return nothing

    derivative_factors = empty(factors)
    scalar_widen = if SymbolicUtils.issym(x)
        SymbolicUtils.Rewriters.Postwalk() do t
            c = unwrap_const(t)
            return c isa Union{Integer, Rational} ? big(c) : nothing
        end
    else
        nothing
    end
    placeholder = SymbolicUtils.issym(x) ? x : SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:factor); type = Real)
    for (i, (radical, inverse)) in pairs(factors)
        radicand = substitution_radicand(radical, inverse)
        radicand === nothing && continue
        !isequal(radicand, x) && iscall(radicand) || continue

        monomial = substitution_monomial_slope(radicand, x)
        if monomial === nothing
            substitution_argument(radicand, x) || continue
            widened = scalar_widen === nothing ? widen_substitution_constants(radicand, x) : scalar_widen(radicand)
            d = Symbolics.derivative(Symbolics.wrap(widened), Symbolics.wrap(x))
            empty!(derivative_factors)
            derivative_scalar = substitution_factors!(derivative_factors, Symbolics.unwrap(d))
            derivative_scalar === nothing && continue
            prefactor = [factors[j] for j in eachindex(factors) if j != i]
            scale = substitution_scale(prefactor, derivative_factors, x)
            scale === nothing && continue
        else
            coefficient, degree = monomial
            length(factors) == 2 || continue
            factor, inverted = factors[3 - i]
            !inverted && substitution_monomial_degree(factor, x) == degree - 1 || continue
            derivative_scalar = Rational{BigInt}(coefficient) * degree
            scale = 1
        end

        t = substitute(radical, Dict(radicand => placeholder); fold = Val(true))
        c = scalar * scale / derivative_scalar
        transformed = inverse ? c / t : c * t
        result = try
            integrate_linear_radicals(transformed, placeholder; max_residue_degree)
        catch e
            e isa Union{NotImplementedError, AlgorithmFailedError} || rethrow()
            nothing
        end
        result === nothing && continue
        result = SymbolicUtils.Rewriters.Postwalk(format_substitution_primitive)(result)
        return substitute(result, Dict(placeholder => radicand); fold = Val(true))
    end
    return nothing
end
