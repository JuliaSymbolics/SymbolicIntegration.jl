# Integrate radicals whose radicands contain transcendental generators by
# rewriting the integrand as an algebraic function of one generator and
# integrating that function with the existing rational and radical solvers.

function fresh_radical_symbol()
    return SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:radgen); type = Real)
end

function radical_unwrap(f)
    return SymbolicUtils.unwrap(f)
end

function as_rational_coeff(c)
    c = SymbolicUtils.unwrap_const(radical_unwrap(c))
    c = radical_unwrap(c)
    c isa Bool && return nothing
    # Custom integer leaves used by scan tests subtype Integer but are not
    # convertible through the usual BigInt path.
    try
        c isa Integer && return Rational{BigInt}(c)
        c isa Rational && !iszero(denominator(c)) && return Rational{BigInt}(c)
    catch
        return nothing
    end
    return nothing
end

function linear_coefficient(arg, x)
    slope, intercept, linear = Symbolics.linear_expansion(radical_unwrap(arg), radical_unwrap(x))
    linear === true || return nothing
    b = as_rational_coeff(intercept)
    (b !== nothing && iszero(b)) || return nothing
    return as_rational_coeff(slope)
end

function depends_on_symbol(expr, x)
    xu = radical_unwrap(x)
    return any(v -> isequal(v, xu), Symbolics.get_variables(expr))
end

function rebuild_term(e, op, args)
    # `maketerm(^, base, p//q)` evaluates constant fractional powers to
    # Float64. Keep those powers exact so later radical solvers still see them.
    if op === (^) && length(args) == 2
        expo = as_rational_coeff(args[2])
        if expo !== nothing && !isone(denominator(expo))
            return symbolic_power(args[1], expo)
        end
    end
    try
        return maketerm(typeof(e), op, args, metadata(e))
    catch
        # Array-shaped or opaque nodes can fail shape promotion on rebuild.
        return e
    end
end

function map_expr(e, f)
    e = radical_unwrap(e)
    e isa Number && return f(e)
    SymbolicUtils.issym(e) && return f(e)
    iscall(e) || return f(e)
    op, args = operation(e), arguments(e)
    rebuilt = rebuild_term(e, op, map(a -> map_expr(a, f), args))
    return f(rebuilt)
end

function walk_nodes(e, f)
    e = radical_unwrap(e)
    f(e)
    e isa Number && return nothing
    SymbolicUtils.issym(e) && return nothing
    iscall(e) || return nothing
    for arg in arguments(e)
        walk_nodes(arg, f)
    end
    return nothing
end

function radical_radicand(node)
    iscall(node) || return nothing
    op = operation(node)
    args = arguments(node)
    if (op === sqrt || op === cbrt) && length(args) == 1
        return only(args)
    elseif op === (^) && length(args) == 2
        expo = as_rational_coeff(args[2])
        (expo !== nothing && !isone(denominator(expo))) || return nothing
        return args[1]
    end
    return nothing
end

function collect_linear_coeffs!(coeffs, expr, x, ops)
    map_expr(
        expr, function (node)
            if iscall(node) && operation(node) in ops && length(arguments(node)) == 1
                c = linear_coefficient(only(arguments(node)), x)
                c !== nothing && push!(coeffs, c)
            end
            return node
        end
    )
    return coeffs
end

function commensurate_scale(coeffs)
    isempty(coeffs) && return nothing
    k = foldl(gcd, coeffs)
    return iszero(k) ? nothing : k
end

const _HYPERBOLIC_OPS = (sinh, cosh, tanh, sech, coth, csch)
const _TRIG_OPS = (sin, cos, tan, cot, sec, csc)

function rewrite_hyperbolic_to_exp(e)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(rewrite_hyperbolic_to_exp, args)
    if op === sinh
        a = only(newargs)
        return (exp(a) - exp(-a)) / 2
    elseif op === cosh
        a = only(newargs)
        return (exp(a) + exp(-a)) / 2
    elseif op === tanh
        a = only(newargs)
        return (exp(a) - exp(-a)) / (exp(a) + exp(-a))
    elseif op === sech
        a = only(newargs)
        return 2 / (exp(a) + exp(-a))
    elseif op === coth
        a = only(newargs)
        return (exp(a) + exp(-a)) / (exp(a) - exp(-a))
    elseif op === csch
        a = only(newargs)
        return 2 / (exp(a) - exp(-a))
    end
    return rebuild_term(e, op, newargs)
end

function rewrite_exp_generator(e, x, k, t)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op === exp
        a = rewrite_exp_generator(only(args), x, k, t)
        c = linear_coefficient(a, x)
        if c !== nothing
            return t^(c / k)
        end
        return exp(a)
    end
    newargs = map(a -> rewrite_exp_generator(a, x, k, t), args)
    return rebuild_term(e, op, newargs)
end

function tan_multiple(n, u)
    n == 0 && return zero(u)
    n < 0 && return -tan_multiple(-n, u)
    n == 1 && return u
    prev = tan_multiple(n - 1, u)
    return (prev + u) / (1 - prev * u)
end

function sincos_multiple(n, s, c)
    n == 0 && return zero(s), one(c)
    if n < 0
        sn, cn = sincos_multiple(-n, s, c)
        return -sn, cn
    end
    n == 1 && return s, c
    sn1, cn1 = sincos_multiple(n - 1, s, c)
    return sn1 * c + cn1 * s, cn1 * c - sn1 * s
end

function rewrite_trig_call(op, n, s, c)
    sn, cn = sincos_multiple(n, s, c)
    op === sin && return sn
    op === cos && return cn
    op === tan && return sn / cn
    op === cot && return cn / sn
    op === sec && return 1 / cn
    op === csc && return 1 / sn
    return nothing
end

function rewrite_weierstrass_generator(e, x, k, t)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op in _TRIG_OPS
        c = linear_coefficient(only(args), x)
        if c !== nothing
            n = c / k
            if denominator(n) == 1
                s1 = 2t / (1 + t^2)
                c1 = (1 - t^2) / (1 + t^2)
                rewritten = rewrite_trig_call(op, Int(n), s1, c1)
                rewritten !== nothing && return rewritten
            end
        end
    end
    newargs = map(a -> rewrite_weierstrass_generator(a, x, k, t), args)
    return rebuild_term(e, op, newargs)
end

function rewrite_tan_generator(e, x, k, u)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op in _TRIG_OPS
        c = linear_coefficient(only(args), x)
        if c !== nothing
            n = c / k
            if denominator(n) == 1
                tn = tan_multiple(Int(n), u)
                op === tan && return tn
                op === cot && return 1 / tn
                # Build sin(nx) and cos(nx) from sin(x) and cos(x), not from
                # tan(nx). Principal branch on (-π/2, π/2): cos > 0.
                s = u / sqrt(1 + u^2)
                coss = 1 / sqrt(1 + u^2)
                rewritten = rewrite_trig_call(op, Int(n), s, coss)
                rewritten !== nothing && return rewritten
            end
        end
    end
    newargs = map(a -> rewrite_tan_generator(a, x, k, u), args)
    return rebuild_term(e, op, newargs)
end

function rewrite_cot_generator(e, x, k, u)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op in _TRIG_OPS
        c = linear_coefficient(only(args), x)
        if c !== nothing
            n = c / k
            if denominator(n) == 1
                op === cot && return Int(n) == 1 ? u : 1 / tan_multiple(Int(n), 1 / u)
                op === tan && return Int(n) == 1 ? 1 / u : tan_multiple(Int(n), 1 / u)
                # |sin| = 1 / sqrt(1 + cot^2) on the principal real branch of the square root.
                s = 1 / sqrt(1 + u^2)
                coss = u / sqrt(1 + u^2)
                rewritten = rewrite_trig_call(op, Int(n), s, coss)
                rewritten !== nothing && return rewritten
            end
        end
    end
    newargs = map(a -> rewrite_cot_generator(a, x, k, u), args)
    return rebuild_term(e, op, newargs)
end

function rewrite_sincos_generator(e, x, k, u, which)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op in _TRIG_OPS
        c = linear_coefficient(only(args), x)
        if c !== nothing
            n = c / k
            if denominator(n) == 1
                if which === :sin
                    s1, c1 = u, sqrt(1 - u^2)
                else
                    s1, c1 = sqrt(1 - u^2), u
                end
                rewritten = rewrite_trig_call(op, Int(n), s1, c1)
                rewritten !== nothing && return rewritten
            end
        end
    end
    newargs = map(a -> rewrite_sincos_generator(a, x, k, u, which), args)
    return rebuild_term(e, op, newargs)
end

function rewrite_log_generator(e, x, t)
    e = radical_unwrap(e)
    e isa Number && return e
    if SymbolicUtils.issym(e)
        return isequal(e, radical_unwrap(x)) ? exp(t) : e
    end
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op === log
        a = rewrite_log_generator(only(args), x, t)
        if iscall(a) && operation(a) === exp && isequal(only(arguments(a)), t)
            return t
        end
        if isequal(a, exp(t))
            return t
        end
        return log(a)
    end
    newargs = map(a -> rewrite_log_generator(a, x, t), args)
    return rebuild_term(e, op, newargs)
end

function contains_inexact_float(e)
    found = false
    map_expr(
        e, function (node)
            node isa AbstractFloat && (found = true)
            c = try
                SymbolicUtils.unwrap_const(node)
            catch
                node
            end
            c isa AbstractFloat && (found = true)
            return node
        end
    )
    return found
end

function simplify_radical_expr(e)
    original = radical_unwrap(e)
    wrapped = Symbolics.wrap(original)
    simplified = try
        # `expand = true` rewrites `abs(p)` back into `sqrt(p^2)` and can
        # hide square factors that the algebraic solvers need.
        Symbolics.simplify(wrapped; expand = false)
    catch
        wrapped
    end
    result = radical_unwrap(simplified)
    # `simplify(sqrt(2))` evaluates the constant root to Float64. Keep the
    # exact radical so later algebraic solvers still see a square root.
    if contains_inexact_float(result) && !contains_inexact_float(original)
        return original
    end
    return result
end

function is_symbolic_zero(e)
    e = radical_unwrap(e)
    c = try
        SymbolicUtils.unwrap_const(e)
    catch
        e
    end
    c isa Number && return iszero(c)
    return isequal(e, 0)
end

function radical_iszero(e)
    e = radical_unwrap(e)
    is_symbolic_zero(e) && return true
    s = simplify_radical_expr(e)
    is_symbolic_zero(s) && return true
    expanded = try
        radical_unwrap(Symbolics.simplify(Symbolics.wrap(e); expand = true))
    catch
        s
    end
    is_symbolic_zero(expanded) && return true
    vars = collect(Symbolics.get_variables(e))
    length(vars) == 1 || return false
    matches = 0
    for point in _VERIFY_POINTS
        v = real_sample_value(e, only(vars), point)
        v === nothing && continue
        abs(v) > 1.0e-8 && return false
        matches += 1
    end
    return matches >= 2
end

function exact_constant_rational_power(base, expo)
    expo_r = as_rational_coeff(expo)
    expo_r === nothing && return nothing
    c = as_rational_coeff(base)
    c === nothing && return nothing
    isone(denominator(expo_r)) && return radical_unwrap(c^numerator(expo_r))
    c < 0 && iseven(denominator(expo_r)) && return nothing
    whole = fld(numerator(expo_r), denominator(expo_r))
    leftover = expo_r - whole
    value = iszero(whole) ? 1 : c^whole
    wrapped_value = Symbolics.wrap(value)
    if leftover == 1 // 2
        return radical_unwrap(wrapped_value * sqrt(Symbolics.wrap(c)))
    elseif leftover == -1 // 2
        return radical_unwrap(wrapped_value / sqrt(Symbolics.wrap(c)))
    elseif denominator(leftover) == 2
        root = sqrt(Symbolics.wrap(c))
        powered = integer_power_base(root, Int(numerator(leftover)))
        return radical_unwrap(wrapped_value * Symbolics.wrap(powered))
    elseif leftover == 1 // 3
        return radical_unwrap(wrapped_value * cbrt(Symbolics.wrap(c)))
    elseif leftover == -1 // 3
        return radical_unwrap(wrapped_value / cbrt(Symbolics.wrap(c)))
    elseif denominator(leftover) == 3
        root = cbrt(Symbolics.wrap(c))
        powered = integer_power_base(root, Int(numerator(leftover)))
        return radical_unwrap(wrapped_value * Symbolics.wrap(powered))
    end
    kept = branch_preserving_power(radical_unwrap(Symbolics.wrap(c)), leftover)
    kept isa AbstractFloat && return nothing
    return radical_unwrap(wrapped_value * Symbolics.wrap(kept))
end

function symbolic_power(base, expo)
    wrapped = Symbolics.wrap(base)
    expo_r = as_rational_coeff(expo)
    if expo_r == 1 // 2
        return radical_unwrap(sqrt(wrapped))
    elseif expo_r == -1 // 2
        return radical_unwrap(1 / sqrt(wrapped))
    elseif expo_r == 1 // 3
        return radical_unwrap(cbrt(wrapped))
    end
    if expo_r !== nothing && isone(denominator(expo_r))
        return radical_unwrap(integer_power_base(wrapped, Int(numerator(expo_r))))
    end
    # `Num^(p//q)` evaluates constant roots to Float64; keep the exact power.
    if expo_r !== nothing && isempty(Symbolics.get_variables(wrapped))
        exact = exact_constant_rational_power(radical_unwrap(wrapped), expo_r)
        exact !== nothing && return exact
        kept = branch_preserving_power(radical_unwrap(wrapped), expo_r)
        kept isa AbstractFloat || return radical_unwrap(kept)
    end
    powered = wrapped^expo
    # `Num^(p//q)` evaluates constant roots to Float64; keep those exact.
    if powered isa Number && !(powered isa Integer) && !(powered isa Rational)
        expo_r === nothing && return radical_unwrap(powered)
        exact = exact_constant_rational_power(radical_unwrap(wrapped), expo_r)
        exact !== nothing && return exact
        return radical_unwrap(branch_preserving_power(radical_unwrap(wrapped), expo_r))
    end
    return radical_unwrap(powered)
end

function reduce_constant_sqrt_power(base, expo)
    expo_r = as_rational_coeff(expo)
    expo_r === nothing && return nothing
    isempty(Symbolics.get_variables(base)) || return nothing
    rad = nothing
    if iscall(base) && operation(base) === sqrt
        rad = only(arguments(base))
    elseif iscall(base) && operation(base) === (^)
        p = as_rational_coeff(arguments(base)[2])
        p == 1 // 2 && (rad = arguments(base)[1])
    end
    rad === nothing && return nothing
    c = as_rational_coeff(rad)
    c === nothing && return nothing
    # sqrt(c)^n = c^{n/2}, kept as an integer times a remaining square root.
    total = expo_r / 2
    whole = fld(numerator(total), denominator(total))
    leftover = total - whole
    value = symbolic_power(c, whole)
    if leftover == 1 // 2
        value = radical_unwrap(Symbolics.wrap(value) * sqrt(Symbolics.wrap(c)))
    elseif leftover == -1 // 2
        value = radical_unwrap(Symbolics.wrap(value) / sqrt(Symbolics.wrap(c)))
    elseif !iszero(leftover)
        value = radical_unwrap(Symbolics.wrap(value) * Symbolics.wrap(symbolic_power(c, leftover)))
    end
    return value
end

function integer_power_base(base, n)
    n == 0 && return one(base)
    n < 0 && return 1 / integer_power_base(base, -n)
    return base^n
end

function normalize_radical_nodes(e, active = Set{SymbolicUtils.BasicSymbolic}())
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    e in active && return e
    push!(active, e)
    try
        return normalize_radical_call(e, active)
    finally
        delete!(active, e)
    end
end

function normalize_radical_call(e, active)
    op, args = operation(e), arguments(e)
    newargs = map(arg -> normalize_radical_nodes(arg, active), args)
    node = rebuild_term(e, op, newargs)
    if op === (^)
        reduced_const = reduce_constant_sqrt_power(newargs[1], newargs[2])
        reduced_const !== nothing && return reduced_const
        n = as_rational_coeff(newargs[2])
        if n !== nothing && isone(denominator(n))
            base = newargs[1]
            if iscall(base)
                inner_op = operation(base)
                if inner_op === sqrt
                    return normalize_radical_nodes(symbolic_power(only(arguments(base)), numerator(n) // 2), active)
                elseif inner_op === cbrt
                    return normalize_radical_nodes(symbolic_power(only(arguments(base)), numerator(n) // 3), active)
                elseif inner_op === (^)
                    inner_expo = as_rational_coeff(arguments(base)[2])
                    if inner_expo !== nothing
                        if isone(denominator(inner_expo)) && iseven(numerator(inner_expo))
                            return node
                        end
                        return normalize_radical_nodes(
                            symbolic_power(arguments(base)[1], inner_expo * numerator(n)), active
                        )
                    end
                end
            end
        end
    end

    radicand = nothing
    expo = nothing
    if op === sqrt
        radicand = only(newargs)
        expo = 1 // 2
    elseif op === cbrt
        radicand = only(newargs)
        expo = 1 // 3
    elseif op === (^)
        p = as_rational_coeff(newargs[2])
        if p !== nothing && !isone(denominator(p))
            radicand = newargs[1]
            expo = p
        end
    end
    radicand === nothing && return node

    # Flatten nested roots, but keep (a^even)^r so a later cosine
    # substitution still sees a power of 1-u^2 rather than a^3.
    if iscall(radicand)
        inner_op = operation(radicand)
        if inner_op === sqrt
            return normalize_radical_nodes(symbolic_power(only(arguments(radicand)), expo / 2), active)
        elseif inner_op === cbrt
            return normalize_radical_nodes(symbolic_power(only(arguments(radicand)), expo / 3), active)
        elseif inner_op === (^)
            b, p = arguments(radicand)
            n = as_rational_coeff(p)
            if n !== nothing
                if isone(denominator(n))
                    combined = numerator(n) * expo
                    # (a^even)^r = |a|^{even*r}. Flatten only when the
                    # combined exponent is an even integer, so the even
                    # power is preserved. Perfect powers such as
                    # cbrt((1+u^2)^6) = (1+u^2)^2 are exact.
                    if iseven(numerator(n)) && !isone(denominator(expo))
                        integer_even = combined isa Rational &&
                            isone(denominator(combined)) &&
                            iseven(numerator(combined))
                        if !integer_even
                            # Odd roots of even powers stay real:
                            # cbrt(u^2) = cbrt(u)^2. Keep that form so the
                            # radical is a root of u rather than of u^2.
                            if isodd(denominator(expo))
                                return normalize_radical_nodes(
                                    symbolic_power(symbolic_power(b, expo), numerator(n)), active
                                )
                            end
                            return node
                        end
                    end
                    return normalize_radical_nodes(symbolic_power(b, combined), active)
                end
                return normalize_radical_nodes(symbolic_power(b, n * expo), active)
            end
        elseif inner_op === (*)
            constants = Any[]
            rest = Any[]
            for factor in arguments(radicand)
                if isempty(Symbolics.get_variables(factor))
                    push!(constants, factor)
                else
                    push!(rest, factor)
                end
            end
            if !isempty(constants) && !isempty(rest)
                coeff = constants[1]
                for factor in constants[2:end]
                    coeff = radical_unwrap(Symbolics.wrap(coeff) * Symbolics.wrap(factor))
                end
                leftover = rest[1]
                for factor in rest[2:end]
                    leftover = radical_unwrap(Symbolics.wrap(leftover) * Symbolics.wrap(factor))
                end
                distributed = radical_unwrap(
                    Symbolics.wrap(symbolic_power(coeff, expo)) *
                        Symbolics.wrap(symbolic_power(leftover, expo))
                )
                return normalize_radical_nodes(distributed, active)
            end
            # (a*b)^r = a^r * b^r, then flatten perfect powers such as
            # cbrt((1+u^2)^6) = (1+u^2)^2.
            if length(arguments(radicand)) >= 2
                distributed = 1
                for factor in arguments(radicand)
                    distributed = radical_unwrap(
                        Symbolics.wrap(distributed) * Symbolics.wrap(symbolic_power(factor, expo))
                    )
                end
                return normalize_radical_nodes(distributed, active)
            end
        end
    end

    # Clear a rational radicand: (P/Q)^r = P^r / Q^r.
    if iscall(radicand) && operation(radicand) === (/)
        num, den = arguments(radicand)
        return normalize_radical_nodes(symbolic_power(num, expo), active) /
            normalize_radical_nodes(symbolic_power(den, expo), active)
    end

    # Pull a perfect square out of a square root when the leftover is a single factor.
    if expo == 1 // 2 && iscall(radicand) && operation(radicand) === (*)
        squares = one(radicand)
        rest = one(radicand)
        changed = false
        for factor in arguments(radicand)
            if iscall(factor) && operation(factor) === (^)
                b, p = arguments(factor)
                n = as_rational_coeff(p)
                if n !== nothing && isone(denominator(n)) && iseven(numerator(n))
                    squares *= symbolic_power(b, div(numerator(n), 2))
                    changed = true
                    continue
                end
            end
            rest *= factor
        end
        if changed
            leftover = isequal(rest, 1) ? 1 : symbolic_power(rest, 1 // 2)
            return squares * leftover
        end
    end

    reduced = reduce_polynomial_radical(radicand, expo)
    reduced !== nothing && return reduced

    if op === sqrt
        return symbolic_power(radicand, 1 // 2)
    elseif op === cbrt
        return symbolic_power(radicand, 1 // 3)
    end
    return symbolic_power(radicand, expo)
end

function univariate_variable(e)
    vars = collect(Symbolics.get_variables(e))
    length(vars) == 1 || return nothing
    return only(vars)
end

function polynomial_factorization(radicand)
    x = univariate_variable(radicand)
    x === nothing && return nothing
    _, z = polynomial_ring(Nemo.QQ, :z)
    try
        frac = transform_symtree_to_mpoly(radical_unwrap(radicand), [radical_unwrap(x)], [z]) // one(z)
        isone(denominator(frac)) || return nothing
        return x, numerator(frac)
    catch
        return nothing
    end
end

function mpoly_to_symbolic(poly, x)
    z = gen(parent(poly))
    expr = 0
    for (i, c) in enumerate(coefficients(poly))
        iszero(c) && continue
        term = Rational{BigInt}(c) * symbolic_power(x, i - 1)
        expr = isequal(expr, 0) ? term : expr + term
    end
    return radical_unwrap(Symbolics.wrap(expr))
end

function reduce_polynomial_radical(radicand, expo)
    fact = polynomial_factorization(radicand)
    fact === nothing && return nothing
    x, poly = fact
    degree(poly) < 2 && return nothing
    fac = try
        factor(poly)
    catch
        return nothing
    end
    content = Rational{BigInt}(constant_coefficient(fac.unit))
    # A negative unit would turn a real square root into `sqrt(-1)`. Fold the
    # sign into the leftover factor so the reduced root stays real.
    if content < 0
        content = -content
    end
    if expo == 1 // 2 && all(iseven(m) for (_, m) in fac)
        square = one(poly)
        for (p, m) in fac
            square *= p^div(m, 2)
        end
        root_expr = mpoly_to_symbolic(square, x)
        croot = symbolic_power(content, 1 // 2)
        return radical_unwrap(Symbolics.wrap(croot) * abs(Symbolics.wrap(root_expr)))
    end
    expo == 1 // 2 || return nothing
    square = one(poly)
    rest = one(poly)
    extracted = false
    for (p, m) in fac
        if m >= 2
            square *= p^div(m, 2)
            extracted = true
        end
        isodd(m) && (rest *= p)
    end
    extracted || return nothing
    if Rational{BigInt}(constant_coefficient(fac.unit)) < 0
        rest = -rest
    end
    pieces = Any[symbolic_power(content, 1 // 2)]
    !isone(square) && push!(pieces, abs(Symbolics.wrap(mpoly_to_symbolic(square, x))))
    !isone(rest) && push!(pieces, symbolic_power(mpoly_to_symbolic(rest, x), 1 // 2))
    expr = pieces[1]
    for p in pieces[2:end]
        expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(p))
    end
    return expr
end

function is_always_nonnegative_radical(e)
    e = radical_unwrap(e)
    c = as_rational_coeff(e)
    c !== nothing && return c >= 0
    is_certified_positive(e) && return true
    iscall(e) || return false
    op, args = operation(e), arguments(e)
    op === abs && return true
    if op === (^)
        n = as_rational_coeff(args[2])
        return n !== nothing && isone(denominator(n)) && iseven(numerator(n))
    elseif op === (*)
        return all(is_always_nonnegative_radical, args)
    elseif op === (+)
        return all(is_always_nonnegative_radical, args)
    end
    return false
end

function replace_abs_nodes(e)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(replace_abs_nodes, args)
    if op === abs
        arg = only(newargs)
        if is_always_nonnegative_radical(arg)
            return arg
        end
        # Keep the nonnegative branch: dropping `abs` changes the sign of
        # odd Weierstrass integrands such as those from `sec(x)`.
        return radical_unwrap(sqrt(Symbolics.wrap(arg)^2))
    end
    return rebuild_term(e, op, newargs)
end

function cancel_radical_quotient(e)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(cancel_radical_quotient, args)
    node = rebuild_term(e, op, newargs)
    if op === (/)
        cancelled_powers = cancel_matching_powers(node)
        if cancelled_powers !== nothing && !isequal(cancelled_powers, node)
            return cancelled_powers
        end
        num, den = newargs
        sqrt_den = nothing
        den_rest = 1
        if iscall(den) && operation(den) === sqrt
            sqrt_den = only(arguments(den))
        elseif iscall(den) && operation(den) === (*)
            rest = Any[]
            sqrt_rads = Any[]
            for a in arguments(den)
                if iscall(a) && operation(a) === sqrt
                    push!(sqrt_rads, only(arguments(a)))
                else
                    push!(rest, a)
                end
            end
            if !isempty(sqrt_rads)
                sqrt_den = sqrt_rads[1]
                for r in sqrt_rads[2:end]
                    sqrt_den = radical_unwrap(Symbolics.wrap(sqrt_den) * Symbolics.wrap(r))
                end
            end
            if !isempty(rest)
                den_rest = rest[1]
                for a in rest[2:end]
                    den_rest = radical_unwrap(Symbolics.wrap(den_rest) * Symbolics.wrap(a))
                end
            end
        end
        signed_num = num
        sign_factor = 1
        if iscall(num) && operation(num) === (*)
            rest_num = Any[]
            sqrt_num = nothing
            for a in arguments(num)
                if sqrt_num === nothing && iscall(a) && operation(a) === sqrt
                    sqrt_num = a
                elseif as_rational_coeff(a) !== nothing && as_rational_coeff(a) < 0
                    sign_factor *= as_rational_coeff(a)
                else
                    push!(rest_num, a)
                end
            end
            if sqrt_num !== nothing && isempty(rest_num)
                signed_num = sqrt_num
            end
        end
        if iscall(signed_num) && operation(signed_num) === sqrt && sqrt_den !== nothing
            combined = simplify_radical_expr(symbolic_power(only(arguments(signed_num)) / sqrt_den, 1 // 2))
            combined = normalize_radical_nodes(combined)
            result = radical_unwrap(Symbolics.wrap(combined) / Symbolics.wrap(den_rest))
            isequal(sign_factor, 1) && return result
            return radical_unwrap(Symbolics.wrap(sign_factor) * Symbolics.wrap(result))
        end
        if iscall(den) && operation(den) === (^)
            base, p = arguments(den)
            expo = as_rational_coeff(p)
            if expo !== nothing && iscall(num) && operation(num) === sqrt
                combined = simplify_radical_expr(symbolic_power(only(arguments(num)) / symbolic_power(base, 2expo), 1 // 2))
                return normalize_radical_nodes(combined)
            end
        end
        # sqrt(a) / a^n = a^(1/2 - n)
        if iscall(num) && operation(num) === sqrt
            rad = only(arguments(num))
            if isequal(simplify_radical_expr(rad - den), 0) || isequal(rad, den)
                return symbolic_power(rad, -1 // 2)
            end
            if iscall(den) && operation(den) === (^)
                base, p = arguments(den)
                expo = as_rational_coeff(p)
                if expo !== nothing && (isequal(base, rad) || isequal(simplify_radical_expr(base - rad), 0))
                    return symbolic_power(rad, 1 // 2 - expo)
                end
            end
        end
        if iscall(den) && operation(den) === (*)
            for (i, factor) in enumerate(arguments(den))
                if iscall(num) && operation(num) === sqrt && (
                        isequal(only(arguments(num)), factor) ||
                            (iscall(factor) && operation(factor) === (^) && isequal(arguments(factor)[1], only(arguments(num))))
                    )
                    rest = Any[arguments(den)[j] for j in 1:length(arguments(den)) if j != i]
                    reduced_den = isempty(rest) ? 1 : rest[1]
                    for r in rest[2:end]
                        reduced_den = radical_unwrap(Symbolics.wrap(reduced_den) * Symbolics.wrap(r))
                    end
                    reduced_num = if iscall(factor) && operation(factor) === (^)
                        symbolic_power(only(arguments(num)), 1 // 2 - as_rational_coeff(arguments(factor)[2]))
                    else
                        symbolic_power(only(arguments(num)), -1 // 2)
                    end
                    return cancel_radical_quotient(radical_unwrap(Symbolics.wrap(reduced_num) / Symbolics.wrap(reduced_den)))
                end
            end
        end
    end
    # Combine nested radicals such as sqrt(a * sqrt(b)).
    if op === sqrt
        rad = only(newargs)
        if iscall(rad) && operation(rad) === (*)
            powers = Any[]
            rest = Any[]
            for a in arguments(rad)
                if iscall(a) && operation(a) === (^)
                    push!(powers, a)
                elseif iscall(a) && operation(a) === sqrt
                    push!(powers, symbolic_power(only(arguments(a)), 1 // 2))
                else
                    push!(rest, a)
                end
            end
            if !isempty(powers)
                expr = 1
                for p in powers
                    if iscall(p) && operation(p) === (^)
                        expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(symbolic_power(arguments(p)[1], as_rational_coeff(arguments(p)[2]) / 2)))
                    else
                        expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(p))
                    end
                end
                for r in rest
                    expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(symbolic_power(r, 1 // 2)))
                end
                return normalize_radical_nodes(expr)
            end
        end
        # sqrt((1-u)(1+u)) = sqrt(1-u^2) is already fine; split (1-u^2)=(1-u)(1+u) when useful.
        if iscall(rad) && operation(rad) === (+)
            # leave sums
        end
    end
    # (1-u)^(3/2) * sqrt(1-u^2) = (1-u)^2 * sqrt(1+u)
    if op === (*)
        pow_nodes = Any[]
        sqrt_nodes = Any[]
        rest = Any[]
        for a in newargs
            if iscall(a) && operation(a) === (^) && as_rational_coeff(arguments(a)[2]) !== nothing
                push!(pow_nodes, a)
            elseif iscall(a) && operation(a) === sqrt
                push!(sqrt_nodes, a)
            else
                push!(rest, a)
            end
        end
        if length(pow_nodes) == 1 && length(sqrt_nodes) == 1
            base, p = arguments(pow_nodes[1])
            expo = as_rational_coeff(p)
            srad = only(arguments(sqrt_nodes[1]))
            if expo !== nothing
                fact = polynomial_factorization(srad)
                if fact !== nothing
                    _, poly = fact
                    # Detect (1-u^2) against base (1-u) or (1+u).
                    try
                        xvar = univariate_variable(srad)
                        if xvar !== nothing
                            _, z = polynomial_ring(Nemo.QQ, :z)
                            bpoly = numerator(transform_symtree_to_mpoly(radical_unwrap(base), [radical_unwrap(xvar)], [z]) // one(z))
                            if iszero(rem(poly, bpoly))
                                other = divexact(poly, bpoly)
                                other_expr = mpoly_to_symbolic(other, xvar)
                                combined_expo = expo + 1 // 2
                                whole = floor(Int, combined_expo)
                                leftover = combined_expo - whole
                                piece = symbolic_power(base, whole)
                                if leftover == 1 // 2
                                    piece = radical_unwrap(Symbolics.wrap(piece) * sqrt(Symbolics.wrap(base)))
                                elseif !iszero(leftover)
                                    piece = radical_unwrap(Symbolics.wrap(piece) * Symbolics.wrap(symbolic_power(base, leftover)))
                                end
                                piece = radical_unwrap(Symbolics.wrap(piece) * sqrt(Symbolics.wrap(other_expr)))
                                expr = piece
                                for r in rest
                                    expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(r))
                                end
                                return normalize_radical_nodes(expr)
                            end
                        end
                    catch
                    end
                end
            end
        end
    end
    if op === (*)
        sqrts = Any[]
        rest = Any[]
        for a in newargs
            if iscall(a) && operation(a) === sqrt
                push!(sqrts, only(arguments(a)))
            else
                push!(rest, a)
            end
        end
        if length(sqrts) >= 2
            prod_rad = sqrts[1]
            for r in sqrts[2:end]
                prod_rad = radical_unwrap(Symbolics.wrap(prod_rad) * Symbolics.wrap(r))
            end
            combined = symbolic_power(simplify_radical_expr(prod_rad), 1 // 2)
            expr = combined
            for r in rest
                expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(r))
            end
            return normalize_radical_nodes(expr)
        end
    end
    cancelled_powers = cancel_matching_powers(node)
    cancelled_powers !== nothing && return cancelled_powers
    return node
end

function power_base_exponent(node)
    node = radical_unwrap(node)
    if iscall(node) && operation(node) === sqrt
        return only(arguments(node)), 1 // 2
    elseif iscall(node) && operation(node) === cbrt
        return only(arguments(node)), 1 // 3
    elseif iscall(node) && operation(node) === (^)
        expo = as_rational_coeff(arguments(node)[2])
        expo === nothing && return node, 1 // 1
        return arguments(node)[1], expo
    end
    return node, 1 // 1
end

function collect_mul_factors(e)
    e = radical_unwrap(e)
    if iscall(e) && operation(e) === (*)
        return collect(arguments(e))
    end
    return Any[e]
end

function cancel_matching_powers(e)
    e = radical_unwrap(e)
    iscall(e) && operation(e) === (/) || return nothing
    num, den = arguments(e)
    num_factors = collect_mul_factors(num)
    den_factors = collect_mul_factors(den)
    num_powers = Dict{Any, Rational{BigInt}}()
    den_powers = Dict{Any, Rational{BigInt}}()
    num_rest = Any[]
    den_rest = Any[]
    for factor in num_factors
        base, expo = power_base_exponent(factor)
        c = as_rational_coeff(factor)
        if c !== nothing
            push!(num_rest, factor)
        else
            num_powers[base] = get(num_powers, base, 0 // 1) + expo
        end
    end
    for factor in den_factors
        base, expo = power_base_exponent(factor)
        c = as_rational_coeff(factor)
        if c !== nothing
            push!(den_rest, factor)
        else
            den_powers[base] = get(den_powers, base, 0 // 1) + expo
        end
    end
    changed = false
    for (base, expo) in den_powers
        if haskey(num_powers, base)
            cancelled = min(num_powers[base], expo)
            if cancelled > 0
                num_powers[base] -= cancelled
                den_powers[base] -= cancelled
                changed = true
            end
        end
    end
    # sqrt(1+u) / sqrt((1-u)(1+u)) = 1 / sqrt(1-u)
    for (nbase, nexpo) in collect(num_powers)
        nexpo == 1 // 2 || continue
        for (dbase, dexpo) in collect(den_powers)
            dexpo == 1 // 2 || continue
            fact = polynomial_factorization(dbase)
            fact === nothing && continue
            xvar, poly = fact
            try
                _, z = polynomial_ring(Nemo.QQ, :z)
                npoly = numerator(transform_symtree_to_mpoly(radical_unwrap(nbase), [radical_unwrap(xvar)], [z]) // one(z))
                if !iszero(npoly) && iszero(rem(poly, npoly))
                    other = divexact(poly, npoly)
                    delete!(num_powers, nbase)
                    delete!(den_powers, dbase)
                    other_expr = mpoly_to_symbolic(other, xvar)
                    den_powers[other_expr] = get(den_powers, other_expr, 0 // 1) + 1 // 2
                    changed = true
                end
            catch
            end
        end
    end
    changed || return nothing
    function rebuild_side(powers, rest)
        factors = copy(rest)
        for (base, expo) in powers
            iszero(expo) && continue
            push!(factors, expo == 1 ? base : symbolic_power(base, expo))
        end
        isempty(factors) && return 1
        expr = factors[1]
        for factor in factors[2:end]
            expr = radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(factor))
        end
        return expr
    end
    rebuilt_num = rebuild_side(num_powers, num_rest)
    rebuilt_den = rebuild_side(den_powers, den_rest)
    isequal(rebuilt_den, 1) && return rebuilt_num
    return radical_unwrap(Symbolics.wrap(rebuilt_num) / Symbolics.wrap(rebuilt_den))
end

function reduce_algebraic_integrand(g)
    g = simplify_radical_expr(g)
    g = normalize_radical_nodes(g)
    g = cancel_radical_quotient(g)
    g = normalize_radical_nodes(g)
    g = replace_abs_nodes(g)
    g = simplify_radical_expr(g)
    g = normalize_radical_nodes(g)
    return g
end

function split_constant_root_factor(e)
    e = radical_unwrap(e)
    function split(node)
        node = radical_unwrap(node)
        node isa Number && return node, 1
        SymbolicUtils.issym(node) && return node, 1
        iscall(node) || return node, 1
        op, args = operation(node), arguments(node)
        if op === (*)
            stripped_args = Any[]
            coeff = 1
            for a in args
                stripped, factor = split(a)
                coeff = radical_unwrap(Symbolics.wrap(coeff) * Symbolics.wrap(factor))
                push!(stripped_args, stripped)
            end
            stripped = isempty(stripped_args) ? 1 : stripped_args[1]
            for a in stripped_args[2:end]
                stripped = radical_unwrap(Symbolics.wrap(stripped) * Symbolics.wrap(a))
            end
            return stripped, coeff
        elseif op === (/)
            num, ncoeff = split(args[1])
            den, dcoeff = split(args[2])
            coeff = radical_unwrap(Symbolics.wrap(ncoeff) / Symbolics.wrap(dcoeff))
            return radical_unwrap(Symbolics.wrap(num) / Symbolics.wrap(den)), coeff
        elseif op === sqrt || op === cbrt || (op === (^) && as_rational_coeff(args[2]) !== nothing)
            rad = op === (^) ? args[1] : only(args)
            expo = if op === sqrt
                1 // 2
            elseif op === cbrt
                1 // 3
            else
                as_rational_coeff(args[2])
            end
            if isempty(Symbolics.get_variables(node))
                reduced = op === (^) ? reduce_constant_sqrt_power(rad, args[2]) : nothing
                constant = reduced === nothing ? node : reduced
                return 1, constant
            end
            if isempty(Symbolics.get_variables(rad))
                c = as_rational_coeff(rad)
                if c !== nothing && expo !== nothing
                    # Keep algebraic constants exact; `c^expo` is a Float64 for many rationals.
                    return 1, symbolic_power(c, expo)
                end
            end
        end
        stripped_args = Any[]
        coeff = 1
        for a in args
            stripped, factor = split(a)
            # Nested non-product nodes keep inner coefficients only when they
            # factor out of the whole node; otherwise leave the node intact.
            if !isequal(factor, 1)
                return node, 1
            end
            push!(stripped_args, stripped)
        end
        return rebuild_term(node, op, stripped_args), coeff
    end
    return split(e)
end

function restore_constant_root_factor(expr, coeff)
    isequal(coeff, 1) && return expr
    # Keep the constant exact: `coeff` may be a rational power such as 2^(1//2).
    return radical_unwrap(Symbolics.wrap(expr) * Symbolics.wrap(coeff))
end

function back_substitute_generator(expr, u, gen)
    wrapped = Symbolics.wrap(radical_unwrap(expr))
    dict = Dict(Symbolics.wrap(u) => Symbolics.wrap(gen))
    for fold in (Val(false), Val(true))
        try
            replaced = substitute(wrapped, dict; fold)
            return radical_unwrap(replaced)
        catch
        end
    end
    throw(ArgumentError("generator back-substitution failed"))
end

const _VERIFY_POINTS = (
    -6.0, -5.0, -4.0, -3.0, -2.5, -2.2, -1.2, -0.8, -0.4, -0.2,
    0.2, 0.4, 0.6, 0.8, 1.0, 1.2, 2.0, 3.0, 4.0,
)

function real_sample_value(expr, x, point)
    try
        wrapped = Symbolics.wrap(expr)
        substituted = substitute(wrapped, Dict(Symbolics.wrap(x) => point); fold = Val(true))
        v = try
            Symbolics.value(substituted)
        catch
            substituted
        end
        if v isa Complex
            abs(imag(v)) < 1.0e-8 || return nothing
            v = real(v)
        end
        v isa Real && isfinite(v) || return nothing
        return Float64(v)
    catch
        return nothing
    end
end

function has_unsafe_log_radical_denominator(f, x, result)
    f = radical_unwrap(f)
    iscall(f) && operation(f) === (/) || return false
    x = radical_unwrap(x)
    logx = log(x)
    return SymbolicUtils.query(arguments(f)[2]) do node
        iscall(node) && operation(node) === (+) || return false
        return any(arguments(node)) do term
            radicand = radical_radicand(term)
            radicand === nothing && return false
            slope, offset, affine = Symbolics.linear_expansion(radicand, logx)
            a, b = as_rational_coeff(slope), as_rational_coeff(offset)
            affine && a !== nothing && !iszero(a) && b !== nothing || return false
            return !is_derivative_safe_substitution(result, f, radicand, radicand, x)
        end
    end
end

function radical_node_exponent(node)
    op = operation(node)
    op === sqrt && return 1 // 2
    op === cbrt && return 1 // 3
    return as_rational_coeff(arguments(node)[2])
end

# Replace each radical by a power of a fresh symbol s with s^n = radicand,
# innermost radicals first, and return the relations (s, n, radicand).
function eliminate_radicals(e)
    relations = Tuple{Any, Int, Any}[]
    while true
        target = nothing
        walk_nodes(
            e, function (node)
                if target === nothing && radical_radicand(node) !== nothing &&
                        !contains_radical_node(radical_radicand(node))
                    target = radical_radicand(node)
                end
                return nothing
            end
        )
        target === nothing && return e, relations
        n = 1
        walk_nodes(
            e, function (node)
                radicand = radical_radicand(node)
                if radicand !== nothing && isequal(radicand, target)
                    n = lcm(n, Int(denominator(radical_node_exponent(node))))
                end
                return nothing
            end
        )
        s = fresh_radical_symbol()
        e = map_expr(
            e, function (node)
                radicand = radical_radicand(node)
                (radicand !== nothing && isequal(radicand, target)) || return node
                m = radical_node_exponent(node) * n
                q, rem = fldmod(Int(numerator(m)), n)
                return radical_unwrap(Symbolics.wrap(target)^q * Symbolics.wrap(s)^rem)
            end
        )
        push!(relations, (s, n, target))
    end
    return e, relations
end

function reduce_radical_relations(e, relations)
    e = radical_unwrap(Symbolics.expand(Symbolics.wrap(e)))
    present = Set{Tuple{Any, Any}}()
    walk_nodes(
        e, function (node)
            iscall(node) && length(arguments(node)) == 1 &&
                push!(present, (operation(node), only(arguments(node))))
            return nothing
        end
    )
    return map_expr(
        e, function (node)
            iscall(node) && operation(node) === (^) || return node
            base, expo = arguments(node)
            k = as_rational_coeff(expo)
            (k !== nothing && isone(denominator(k)) && k >= 2) || return node
            k = Int(numerator(k))
            for (s, n, radicand) in relations
                if isequal(base, s) && k >= n
                    return radical_unwrap(
                        Symbolics.wrap(radicand)^(k ÷ n) * Symbolics.wrap(s)^(k % n)
                    )
                end
            end
            if iscall(base) && length(arguments(base)) == 1 && operation(base) in (cos, cosh)
                arg = only(arguments(base))
                sin_like, sign = operation(base) === cos ? (sin, -1) : (sinh, 1)
                any(p -> p[1] === sin_like && isequal(p[2], arg), present) || return node
                partner = radical_unwrap(sin_like(Symbolics.wrap(arg)))
                return radical_unwrap(
                    (1 + sign * Symbolics.wrap(partner)^2)^(k ÷ 2) * Symbolics.wrap(base)^(k % 2)
                )
            end
            return node
        end
    )
end

function derivative_equals_integrand(f, derivative)
    return try
        residual = radical_unwrap(Symbolics.wrap(derivative) - Symbolics.wrap(f))
        is_symbolic_zero(Symbolics.simplify(Symbolics.wrap(residual); expand = true)) && return true
        reduced, relations = eliminate_radicals(residual)
        for _ in 1:8
            previous = reduced
            fraction = radical_unwrap(Symbolics.simplify_fractions(Symbolics.wrap(reduced)))
            numerator_part = iscall(fraction) && operation(fraction) === (/) ? arguments(fraction)[1] : fraction
            reduced = reduce_radical_relations(numerator_part, relations)
            is_symbolic_zero(reduced) && return true
            isequal(reduced, previous) && break
        end
        false
    catch
        false
    end
end

function candidate_matches_integrand(f, x, F; proof = false)
    F === nothing && return false
    contains_int(F) && return false
    has_unsafe_log_radical_denominator(f, x, F) && return false
    derivative = try
        Symbolics.expand_derivatives(Symbolics.derivative(Symbolics.wrap(F), Symbolics.wrap(x)))
    catch
        return false
    end
    proof && return derivative_equals_integrand(f, derivative)
    matches = 0
    for point in _VERIFY_POINTS
        iv = real_sample_value(f, x, point)
        dv = real_sample_value(derivative, x, point)
        (iv === nothing || dv === nothing) && continue
        isapprox(iv, dv; rtol = 1.0e-6, atol = 1.0e-6) || return false
        matches += 1
    end
    return matches >= 2
end

function simple_rational_approx(cf, tol; max_den = 64)
    rq = Base.rationalize(cf; tol = min(tol, 1.0e-12))
    denominator(rq) <= max_den || return nothing
    abs(cf - Float64(rq)) <= tol || return nothing
    return isone(denominator(rq)) ? numerator(rq) : rq
end

function recognize_algebraic_float(c)
    c isa AbstractFloat || return nothing
    isfinite(c) || return nothing
    cf = Float64(c)
    tol = 1.0e-10 * max(1.0, abs(cf))
    simple = simple_rational_approx(cf, tol)
    simple !== nothing && return simple
    sq = cf^2
    sq_rat = simple_rational_approx(sq, 1.0e-10 * max(1.0, abs(sq)); max_den = 64)
    if sq_rat !== nothing
        root = sqrt(Symbolics.wrap(sq_rat))
        return radical_unwrap(cf < 0 ? -root : root)
    end
    for n in 2:15
        root = sqrt(Float64(n))
        scaled = cf * root
        rq = simple_rational_approx(scaled, 1.0e-10 * max(1.0, abs(scaled)); max_den = 64)
        if rq !== nothing
            return radical_unwrap(Symbolics.wrap(rq) / sqrt(Symbolics.wrap(n)))
        end
        scaled = cf / root
        rq = simple_rational_approx(scaled, 1.0e-10 * max(1.0, abs(scaled)); max_den = 64)
        if rq !== nothing
            return radical_unwrap(Symbolics.wrap(rq) * sqrt(Symbolics.wrap(n)))
        end
    end
    return nothing
end

function exactify_inexact_constants(e)
    e = radical_unwrap(e)
    c = try
        SymbolicUtils.unwrap_const(e)
    catch
        e
    end
    if c isa AbstractFloat
        recognized = recognize_algebraic_float(c)
        return recognized === nothing ? e : recognized
    end
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(exactify_inexact_constants, args)
    return rebuild_term(e, op, newargs)
end

function verified_candidate(f, x, F; proof = false)
    F = realify_if_needed(F)
    candidate_matches_integrand(f, x, F; proof) || return nothing
    if contains_inexact_float(F)
        exact = exactify_inexact_constants(F)
        if !isequal(radical_unwrap(exact), radical_unwrap(F)) &&
                candidate_matches_integrand(f, x, exact; proof)
            return exact
        end
    end
    return F
end

function strip_constant_sqrts(g)
    stripped, coeff = split_constant_root_factor(normalize_radical_nodes(radical_unwrap(g)))
    return stripped, coeff
end

function try_risch_algebraic(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    g = rewrite_hyperbolic_to_exp(radical_unwrap(g))
    stripped, coeff = strip_constant_sqrts(g)
    try
        result = integrate_risch(
            stripped, radical_unwrap(u);
            useQQBar, max_radical_residue_degree = max_residue_degree, radical_subst_depth,
            catchNotImplementedError = false, catchAlgorithmFailedError = false
        )
        contains_int(result) && return nothing
        return restore_constant_root_factor(result, coeff)
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError, DomainError} || rethrow()
        return nothing
    end
end

function prepare_algebraic_integrand(g)
    g = reduce_algebraic_integrand(g)
    stripped, coeff = split_constant_root_factor(g)
    stripped = reduce_algebraic_integrand(stripped)
    return stripped, coeff
end

function try_algebraic_solvers(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    result = try_risch_algebraic(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    if result === nothing
        result = try_even_radical_substitution(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if result === nothing
        result = try_quadratic_hyperbolic_substitution(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if result === nothing
        result = try_monomial_power_substitution(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if result === nothing
        result = try_radical_inversion(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if result === nothing
        result = try_abs_even_substitution(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if result === nothing
        result = try_binomial_power_substitution(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    end
    return result
end

function try_integrate_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    stripped, coeff = prepare_algebraic_integrand(g)
    result = try_algebraic_solvers(stripped, u; useQQBar, max_residue_degree, radical_subst_depth)
    # Square-root reduction writes `sqrt(t^2)` as `abs(t)`. Exponential
    # generators are positive, so the positive chart `abs(t) = t` is valid
    # and is checked later against the original integrand.
    if result === nothing && contains_abs_or_square_root(stripped, u)
        positive = replace_abs_with_positive(stripped, u)
        if !isequal(radical_unwrap(positive), radical_unwrap(stripped))
            result = try_algebraic_solvers(
                positive, u; useQQBar, max_residue_degree, radical_subst_depth
            )
        end
    end
    result === nothing && return nothing
    return restore_constant_root_factor(result, coeff)
end

function try_binomial_power_substitution(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    # u^m (a + b u^n)^r becomes a rational power of t = u^n, then of a + b t.
    g = reduce_algebraic_integrand(g)
    found = find_radicals(radical_unwrap(g), radical_unwrap(u))
    found === nothing && return nothing
    g0, radicals = found
    length(radicals) == 1 || return nothing
    radical_node, (radicand, exponent) = first(radicals)
    fact = polynomial_factorization(radicand)
    fact === nothing && return nothing
    _, poly = fact
    nonzero = Tuple{Int, Rational{BigInt}}[]
    for (i, c) in enumerate(coefficients(poly))
        iszero(c) || push!(nonzero, (i - 1, Rational{BigInt}(c)))
    end
    length(nonzero) == 2 || return nothing
    degrees = first.(nonzero)
    0 in degrees || return nothing
    n = maximum(degrees)
    n >= 2 || return nothing
    xu = radical_unwrap(u)
    function monomial_power(ratio)
        ratio = simplify_radical_expr(ratio)
        m = 0
        coeff = 1
        if iscall(ratio) && operation(ratio) === (^) && isequal(radical_unwrap(arguments(ratio)[1]), xu)
            m_r = as_rational_coeff(arguments(ratio)[2])
            (m_r === nothing || !isone(denominator(m_r))) && return nothing
            return Int(numerator(m_r)), 1
        elseif isequal(radical_unwrap(ratio), xu)
            return 1, 1
        elseif iscall(ratio) && operation(ratio) === (*)
            for factor in arguments(ratio)
                if isequal(radical_unwrap(factor), xu)
                    m += 1
                elseif iscall(factor) && operation(factor) === (^) && isequal(radical_unwrap(arguments(factor)[1]), xu)
                    m_r = as_rational_coeff(arguments(factor)[2])
                    (m_r === nothing || !isone(denominator(m_r))) && return nothing
                    m += Int(numerator(m_r))
                elseif isempty(Symbolics.get_variables(factor))
                    coeff = radical_unwrap(Symbolics.wrap(coeff) * Symbolics.wrap(factor))
                else
                    return nothing
                end
            end
            return m, coeff
        elseif isempty(Symbolics.get_variables(ratio))
            return 0, ratio
        end
        return nothing
    end
    signed_exponent = exponent
    parsed = monomial_power(radical_unwrap(g0) / radical_node)
    if parsed === nothing
        parsed = monomial_power(radical_unwrap(g0) * radical_node)
        parsed === nothing && return nothing
        signed_exponent = -exponent
    end
    m, coeff = parsed
    (m + 1) % n == 0 || return nothing
    t = fresh_radical_symbol()
    power = div(m + 1, n) - 1
    # Prefer the exact binomial in t: a + b t.
    a = 0
    b = 0
    for (deg, c) in nonzero
        deg == 0 ? (a = c) : (b = c)
    end
    integrand = radical_unwrap(
        Symbolics.wrap(coeff) * symbolic_power(Symbolics.wrap(t), power) *
            symbolic_power(a + b * Symbolics.wrap(t), signed_exponent) / n
    )
    integral = try_risch_algebraic(integrand, t; useQQBar, max_residue_degree, radical_subst_depth)
    if integral === nothing
        integral = try_monomial_power_substitution(integrand, t; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if integral === nothing
        # t^p (a+bt)^r with a further w = a+bt substitution when p is integer.
        w = fresh_radical_symbol()
        tw = (Symbolics.wrap(w) - a) / b
        gw = radical_unwrap(
            Symbolics.wrap(coeff) * symbolic_power(tw, power) * symbolic_power(Symbolics.wrap(w), signed_exponent) / (n * b)
        )
        integral = try_risch_algebraic(gw, w; useQQBar, max_residue_degree, radical_subst_depth)
        if integral === nothing
            integral = try_monomial_power_substitution(gw, w; useQQBar, max_residue_degree, radical_subst_depth)
        end
        integral === nothing && return nothing
        restored_w = back_substitute_generator(integral, w, radical_unwrap(a + b * Symbolics.wrap(t)))
        restored = back_substitute_generator(restored_w, t, radical_unwrap(Symbolics.wrap(xu)^n))
        return verified_candidate(g, u, restored)
    end
    restored = back_substitute_generator(integral, t, radical_unwrap(Symbolics.wrap(xu)^n))
    return verified_candidate(g, u, restored)
end

function contains_abs_or_square_root(e, u)
    found = false
    xu = radical_unwrap(u)
    map_expr(
        e, function (node)
            if iscall(node)
                op = operation(node)
                if op === abs && isequal(radical_unwrap(only(arguments(node))), xu)
                    found = true
                elseif op === sqrt && isequal(radical_unwrap(only(arguments(node))), radical_unwrap(xu^2))
                    found = true
                elseif op === sqrt
                    rad = radical_unwrap(only(arguments(node)))
                    if iscall(rad) && operation(rad) === (^) && isequal(radical_unwrap(arguments(rad)[1]), xu)
                        n = as_rational_coeff(arguments(rad)[2])
                        n == 2 && (found = true)
                    end
                end
            end
            return node
        end
    )
    return found
end

function replace_abs_with_positive(e, u)
    e = radical_unwrap(e)
    xu = radical_unwrap(u)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op === abs && isequal(radical_unwrap(only(args)), xu)
        return xu
    end
    if op === sqrt
        rad = radical_unwrap(only(args))
        if isequal(rad, radical_unwrap(Symbolics.wrap(xu)^2))
            return xu
        end
        if iscall(rad) && operation(rad) === (^) && isequal(radical_unwrap(arguments(rad)[1]), xu)
            n = as_rational_coeff(arguments(rad)[2])
            n == 2 && return xu
        end
    end
    newargs = map(a -> replace_abs_with_positive(a, u), args)
    return rebuild_term(e, op, newargs)
end

function try_abs_even_substitution(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    g = reduce_algebraic_integrand(g)
    contains_abs_or_square_root(g, u) || return nothing
    xu = radical_unwrap(u)
    gpos = replace_abs_with_positive(g, u)
    v = fresh_radical_symbol()
    rewritten = radical_unwrap(
        substitute(Symbolics.wrap(gpos), Dict(Symbolics.wrap(xu) => sqrt(Symbolics.wrap(v))); fold = Val(true))
    )
    rewritten = reduce_algebraic_integrand(rewritten / (2 * sqrt(Symbolics.wrap(v))))
    depends_on_symbol(rewritten, u) && return nothing
    integral = try_risch_algebraic(rewritten, v; useQQBar, max_residue_degree, radical_subst_depth)
    if integral === nothing
        integral = try_even_radical_substitution(rewritten, v; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if integral === nothing
        integral = try_quadratic_hyperbolic_substitution(rewritten, v; useQQBar, max_residue_degree, radical_subst_depth)
    end
    if integral === nothing
        integral = try_radical_inversion(rewritten, v; useQQBar, max_residue_degree, radical_subst_depth)
    end
    integral === nothing && return nothing
    restored = back_substitute_generator(integral, v, radical_unwrap(Symbolics.wrap(xu)^2))
    # The even integrand has an odd primitive: H(u^2) works for u>0 and
    # -H(u^2) works for u<0.
    signed = radical_unwrap(sign(Symbolics.wrap(xu)) * Symbolics.wrap(restored))
    verified = verified_candidate(g, u, signed)
    verified !== nothing && return verified
    return verified_candidate(g, u, restored)
end

function try_radical_inversion(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    # ∫ du / (u sqrt(c + u^n)) becomes ∫ 2 dt / (n (t^2 - c)) after t = sqrt(c + u^n).
    g = reduce_algebraic_integrand(g)
    found = find_radicals(radical_unwrap(g), radical_unwrap(u))
    found === nothing && return nothing
    g0, radicals = found
    length(radicals) == 1 || return nothing
    radicand, exponent = first(values(radicals))
    exponent == -1 // 2 || exponent == 1 // 2 || return nothing
    fact = polynomial_factorization(radicand)
    fact === nothing && return nothing
    _, poly = fact
    degree(poly) < 2 && return nothing
    constant = Rational{BigInt}(constant_coefficient(poly))
    # Require a binomial radicand c + b u^n.
    nonzero = 0
    for (i, c) in enumerate(coefficients(poly))
        iszero(c) || (nonzero += 1)
    end
    nonzero == 2 || return nothing
    iszero(constant) && return nothing
    n = degree(poly)
    t = fresh_radical_symbol()
    # The original integrand must be a multiple of 1/(u sqrt(radicand)).
    target = radical_unwrap(1 / (Symbolics.wrap(u) * sqrt(Symbolics.wrap(radicand))))
    ratio = simplify_radical_expr(radical_unwrap(g0) / target)
    depends_on_symbol(ratio, u) && return nothing
    # g = ratio / (u sqrt) , times du. After t = sqrt(c + b u^n) the radical cancels.
    integrand = radical_unwrap(Symbolics.wrap(ratio) * 2 / (n * (Symbolics.wrap(t)^2 - constant)))
    integral = try_risch_algebraic(integrand, t; useQQBar, max_residue_degree, radical_subst_depth)
    integral === nothing && return nothing
    restored = back_substitute_generator(integral, t, symbolic_power(radicand, 1 // 2))
    return verified_candidate(g, u, restored)
end

function try_verified_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    # Substituted variables such as exp(kx) are positive, so sample-point
    # checks against the substituted integrand reject valid primitives.
    return try_integrate_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
end

function try_generator_integral(f, x, rewritten, jacobian, generator, u; useQQBar, max_residue_degree, radical_subst_depth)
    depends_on_symbol(rewritten, x) && return nothing
    g = rewritten * jacobian
    integral = try_verified_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    integral === nothing && return nothing
    try
        restored = back_substitute_generator(integral, u, generator)
        for form in candidate_restored_forms(restored, x, generator)
            verified = verified_candidate(f, x, form)
            verified !== nothing && return verified
        end
        return nothing
    catch
        return nothing
    end
end

function rewrite_one_minus_sine_root(e)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(rewrite_one_minus_sine_root, args)
    node = rebuild_term(e, op, newargs)
    radicand = nothing
    if op === sqrt
        radicand = only(newargs)
    elseif op === (^)
        expo = as_rational_coeff(newargs[2])
        expo == 1 // 2 && (radicand = newargs[1])
    end
    radicand === nothing && return node
    # sqrt(1 - sin(a)) = cos(a) / sqrt(1 + sin(a)) on the branch used by
    # the sine substitution restore.
    if iscall(radicand) && operation(radicand) === (+) && length(arguments(radicand)) == 2
        a, b = arguments(radicand)
        sine = nothing
        if as_rational_coeff(a) == 1
            sine = b
        elseif as_rational_coeff(b) == 1
            sine = a
        end
        if sine !== nothing && iscall(sine) && operation(sine) === (*)
            factors = collect(arguments(sine))
            if length(factors) == 2 && (as_rational_coeff(factors[1]) == -1 || as_rational_coeff(factors[2]) == -1)
                trig = as_rational_coeff(factors[1]) == -1 ? factors[2] : factors[1]
                if iscall(trig) && operation(trig) === sin
                    arg = only(arguments(trig))
                    return radical_unwrap(cos(Symbolics.wrap(arg)) / sqrt(1 + sin(Symbolics.wrap(arg))))
                end
            end
        elseif sine !== nothing && iscall(sine) && operation(sine) === sin
            # 1 + (-sin(a)) may also appear as 1 - sin(a) after simplify.
        end
    end
    if iscall(radicand) && operation(radicand) === (-) && length(arguments(radicand)) == 2
        a, b = arguments(radicand)
        if as_rational_coeff(a) == 1 && iscall(b) && operation(b) === sin
            arg = only(arguments(b))
            return radical_unwrap(cos(Symbolics.wrap(arg)) / sqrt(1 + sin(Symbolics.wrap(arg))))
        end
    end
    return node
end

function generator_angle(generator)
    generator = radical_unwrap(generator)
    iscall(generator) || return nothing
    operation(generator) in _TRIG_OPS || return nothing
    return only(arguments(generator))
end

function candidate_restored_forms(F, x, generator = nothing)
    forms = Any[radical_unwrap(F)]
    rewritten = rewrite_one_minus_sine_root(F)
    isequal(rewritten, radical_unwrap(F)) || push!(forms, rewritten)
    angle = generator === nothing ? radical_unwrap(x) : generator_angle(generator)
    if angle !== nothing
        # Tan and cosine charts use a principal square root, so the restored
        # primitive can pick up the opposite sign where cos or sin is negative.
        push!(forms, radical_unwrap(sign(cos(Symbolics.wrap(angle))) * Symbolics.wrap(F)))
        push!(forms, radical_unwrap(sign(sin(Symbolics.wrap(angle))) * Symbolics.wrap(F)))
    end
    return forms
end

function try_strategy(f)
    try
        return f()
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError, DomainError, ArgumentError} || rethrow()
        return nothing
    end
end

function try_exp_radical_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    coeffs = Rational{BigInt}[]
    collect_linear_coeffs!(coeffs, f, x, (exp,))
    k = commensurate_scale(coeffs)
    k === nothing && return nothing
    t = fresh_radical_symbol()
    rewritten = rewrite_exp_generator(f, x, k, t)
    jacobian = 1 / (k * t)
    return try_generator_integral(
        f, x, rewritten, jacobian, exp(k * radical_unwrap(x)), t;
        useQQBar, max_residue_degree, radical_subst_depth
    )
end

function try_log_radical_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    has_log = false
    map_expr(
        f, function (node)
            if iscall(node) && operation(node) === log
                has_log = true
            end
            return node
        end
    )
    has_log || return nothing
    t = fresh_radical_symbol()
    rewritten = rewrite_log_generator(f, x, t)
    rewritten = radical_unwrap(substitute(Symbolics.wrap(rewritten), Dict(log(exp(Symbolics.wrap(t))) => Symbolics.wrap(t)); fold = Val(true)))
    jacobian = exp(t)
    return try_generator_integral(
        f, x, rewritten, jacobian, log(radical_unwrap(x)), t;
        useQQBar, max_residue_degree, radical_subst_depth
    )
end

function trig_scale(f, x)
    coeffs = Rational{BigInt}[]
    collect_linear_coeffs!(coeffs, f, x, _TRIG_OPS)
    return commensurate_scale(coeffs)
end

function candidate_trig_scales(f, x)
    k = trig_scale(f, x)
    k === nothing && return Rational{BigInt}[]
    scales = Rational{BigInt}[k]
    if denominator(k) == 1 && numerator(k) > 1
        n = Int(numerator(k))
        for d in 2:n
            n % d == 0 || continue
            push!(scales, k // d)
        end
    end
    return unique(scales)
end

function try_trig_radical_substitutions_at_scale(f, x, k; useQQBar, max_residue_degree, radical_subst_depth)
    xu = radical_unwrap(x)

    u = fresh_radical_symbol()
    rewritten = rewrite_tan_generator(f, x, k, u)
    result = try_strategy() do
        try_generator_integral(
            f, x, rewritten, 1 / (k * (1 + u^2)), tan(k * xu), u;
            useQQBar, max_residue_degree, radical_subst_depth
        )
    end
    result !== nothing && return result

    u = fresh_radical_symbol()
    rewritten = rewrite_sincos_generator(f, x, k, u, :sin)
    result = try_strategy() do
        try_generator_integral(
            f, x, rewritten, 1 / (k * sqrt(1 - u^2)), sin(k * xu), u;
            useQQBar, max_residue_degree, radical_subst_depth
        )
    end
    result !== nothing && return result

    u = fresh_radical_symbol()
    rewritten = rewrite_sincos_generator(f, x, k, u, :cos)
    result = try_strategy() do
        try_generator_integral(
            f, x, rewritten, -1 / (k * sqrt(1 - u^2)), cos(k * xu), u;
            useQQBar, max_residue_degree, radical_subst_depth
        )
    end
    result !== nothing && return result

    u = fresh_radical_symbol()
    rewritten = rewrite_cot_generator(f, x, k, u)
    result = try_strategy() do
        try_generator_integral(
            f, x, rewritten, -1 / (k * (1 + u^2)), cot(k * xu), u;
            useQQBar, max_residue_degree, radical_subst_depth
        )
    end
    result !== nothing && return result

    t = fresh_radical_symbol()
    rewritten = rewrite_weierstrass_generator(f, x, k, t)
    return try_strategy() do
        try_generator_integral(
            f, x, rewritten, 2 / (k * (1 + t^2)), tan(k * xu / 2), t;
            useQQBar, max_residue_degree, radical_subst_depth
        )
    end
end

function try_trig_radical_substitutions(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    for k in candidate_trig_scales(f, x)
        result = try_trig_radical_substitutions_at_scale(
            f, x, k; useQQBar, max_residue_degree, radical_subst_depth
        )
        result !== nothing && return result
    end
    return nothing
end

function polynomial_degree_in(radicand, x)
    _, z = polynomial_ring(Nemo.QQ, :z)
    try
        poly = transform_symtree_to_mpoly(radical_unwrap(radicand), [radical_unwrap(x)], [z])
        isone(denominator(poly // one(z))) || return nothing
        return degree(numerator(poly // one(z)))
    catch
        return nothing
    end
end

function try_even_radical_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    found = find_radicals(radical_unwrap(f), radical_unwrap(x))
    found === nothing && return nothing
    f, radicals = found
    radicand, _ = first(values(radicals))
    for (base, _) in values(radicals)
        isequal(base, radicand) || return nothing
    end
    deg = polynomial_degree_in(radicand, x)
    (deg === nothing || deg < 2 || isodd(deg)) && return nothing
    # Only even radicands in x are rewritten by v = x^2.
    even = true
    map_expr(
        radicand, function (node)
            if isequal(node, radical_unwrap(x))
                even = false
            end
            return node
        end
    )
    # Check evenness by substituting -x.
    negated = radical_unwrap(substitute(Symbolics.wrap(radicand), Dict(Symbolics.wrap(x) => -Symbolics.wrap(x)); fold = Val(true)))
    radical_iszero(negated - radicand) || radical_iszero(negated + radicand) || isequal(simplify_radical_expr(negated), radicand) || return nothing

    v = fresh_radical_symbol()
    # f(x) dx: require f(-x) = -f(x) so the integrand is odd and becomes a function of v times dv/(2x)?
    # For g(x) = x * R(x^2), ∫ g(x) dx = (1/2) ∫ R(v) dv.
    ratio = simplify_radical_expr(f / radical_unwrap(x))
    rewritten = radical_unwrap(
        substitute(Symbolics.wrap(ratio), Dict(Symbolics.wrap(x)^2 => Symbolics.wrap(v), Symbolics.wrap(x) => sqrt(Symbolics.wrap(v))); fold = Val(true))
    )
    rewritten = reduce_algebraic_integrand(rewritten)
    depends_on_symbol(rewritten, x) && return nothing
    # Confirm the original integrand is odd: f(-x) + f(x) == 0.
    fneg = radical_unwrap(substitute(Symbolics.wrap(f), Dict(Symbolics.wrap(x) => -Symbolics.wrap(x)); fold = Val(true)))
    radical_iszero(fneg + f) || return nothing
    integral = try_verified_prepared(rewritten / 2, v; useQQBar, max_residue_degree, radical_subst_depth)
    integral === nothing && return nothing
    restored = back_substitute_generator(integral, v, radical_unwrap(x)^2)
    return verified_candidate(f, x, restored)
end

function quadratic_coefficients(radicand, x)
    _, z = polynomial_ring(Nemo.QQ, :z)
    try
        frac = transform_symtree_to_mpoly(radical_unwrap(radicand), [radical_unwrap(x)], [z]) // one(z)
        isone(denominator(frac)) || return nothing
        p = numerator(frac)
        degree(p) == 2 || return nothing
        c, b, a = Rational{BigInt}.(coefficients(p))
        return a, b, c
    catch
        return nothing
    end
end

function try_quadratic_hyperbolic_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    found = find_radicals(radical_unwrap(f), radical_unwrap(x))
    found === nothing && return nothing
    f0, radicals = found
    for (_, exponent) in values(radicals)
        denominator(exponent) == 2 || return nothing
    end
    radicand, _ = first(values(radicals))
    for (base, _) in values(radicals)
        isequal(base, radicand) || return nothing
    end
    coeffs = quadratic_coefficients(radicand, x)
    coeffs === nothing && return nothing
    a, b, c = coeffs
    iszero(a) && return nothing
    center = -b / (2a)
    vertex = c + b * center / 2
    xu = radical_unwrap(x)

    w = fresh_radical_symbol()
    inverse_kind = :none
    if a > 0 && vertex < 0
        # a (x - center)^2 + vertex = a d (cosh(w)^2 - 1) with d = -vertex/a
        d = -vertex / a
        scale = symbolic_power(d, 1 // 2)
        x_of_w = center + Symbolics.wrap(scale) * cosh(w)
        root = Symbolics.wrap(symbolic_power(a * d, 1 // 2)) * sinh(w)
        inverse_kind = :cosh
    elseif a > 0 && vertex > 0
        # Euler substitution can decline a positive quadratic; sinh still applies.
        d = vertex / a
        scale = symbolic_power(d, 1 // 2)
        x_of_w = center + Symbolics.wrap(scale) * sinh(w)
        root = Symbolics.wrap(symbolic_power(a * d, 1 // 2)) * cosh(w)
        inverse_kind = :sinh
    elseif a < 0 && vertex > 0
        d = vertex / (-a)
        scale = symbolic_power(d, 1 // 2)
        x_of_w = center + Symbolics.wrap(scale) * sin(w)
        root = Symbolics.wrap(symbolic_power((-a) * d, 1 // 2)) * cos(w)
        inverse_kind = :sin
    else
        return nothing
    end

    replacements = Dict{typeof(xu), typeof(xu)}()
    for (radical, (base, exponent)) in radicals
        replacements[radical] = radical_unwrap(root)^Int(numerator(exponent))
    end
    replacements[xu] = radical_unwrap(x_of_w)
    rewritten = radical_unwrap(substitute(Symbolics.wrap(f0), replacements; fold = Val(true)))
    jacobian = radical_unwrap(Symbolics.derivative(Symbolics.wrap(x_of_w), Symbolics.wrap(w)))
    g = rewritten * jacobian
    integrals = Any[]
    risch_integral = try_risch_algebraic(
        simplify_radical_expr(g), w; useQQBar, max_residue_degree, radical_subst_depth
    )
    risch_integral !== nothing && push!(integrals, risch_integral)
    prepared_integral = try_integrate_prepared(g, w; useQQBar, max_residue_degree, radical_subst_depth)
    prepared_integral !== nothing && push!(integrals, prepared_integral)
    if isempty(integrals) || any(has_complex_constant, integrals)
        weier = try_weierstrass_after_hyperbolic(g, w; useQQBar, max_residue_degree, radical_subst_depth)
        weier !== nothing && push!(integrals, weier)
    end
    isempty(integrals) && return nothing
    scale_u = radical_unwrap(scale)
    inverse = if inverse_kind === :cosh
        acosh((xu - center) / scale_u)
    elseif inverse_kind === :sinh
        asinh((xu - center) / scale_u)
    else
        asin((xu - center) / scale_u)
    end
    for integral in integrals
        try
            restored = back_substitute_generator(integral, w, inverse)
            verified = verified_candidate(f, x, restored)
            verified !== nothing && return verified
        catch
        end
    end
    return nothing
end

function candidate_derivative_kernels(f, x)
    kernels = Any[]
    map_expr(
        f, function (node)
            if iscall(node)
                op = operation(node)
                if op === sqrt || op === cbrt || op === log ||
                        (op === (^) && as_rational_coeff(arguments(node)[2]) !== nothing)
                    push!(kernels, op === (^) || op === sqrt || op === cbrt ? arguments(node)[1] : node)
                end
            end
            return node
        end
    )
    xu = radical_unwrap(x)
    for k in candidate_trig_scales(f, x)
        wrapped = Symbolics.wrap(k) * Symbolics.wrap(xu)
        push!(kernels, radical_unwrap(sin(wrapped) + cos(wrapped)))
        push!(kernels, radical_unwrap(sin(wrapped) - cos(wrapped)))
    end
    return unique(kernels)
end

function kernel_argument(kernel, x)
    kernel = radical_unwrap(kernel)
    iscall(kernel) || return nothing
    operation(kernel) in (_TRIG_OPS ∪ _HYPERBOLIC_OPS) || return nothing
    arg = only(arguments(kernel))
    depends_on_symbol(arg, x) || return nothing
    return operation(kernel), arg
end

function rewrite_kernel_identities(expr, kernel, x)
    expr = radical_unwrap(expr)
    info = kernel_argument(kernel, x)
    info === nothing && return expr
    op, arg = info
    wrapped_arg = Symbolics.wrap(arg)
    rules = Dict{Any, Any}()
    if op === sech
        rules[Symbolics.wrap(tanh(wrapped_arg)^2)] = 1 - Symbolics.wrap(kernel)^2
        rules[Symbolics.wrap(tanh(wrapped_arg)^4)] = (1 - Symbolics.wrap(kernel)^2)^2
        rules[Symbolics.wrap(cosh(wrapped_arg))] = 1 / Symbolics.wrap(kernel)
    elseif op === cosh
        rules[Symbolics.wrap(sinh(wrapped_arg)^2)] = Symbolics.wrap(kernel)^2 - 1
        rules[Symbolics.wrap(cosh(2 * wrapped_arg))] = 2 * Symbolics.wrap(kernel)^2 - 1
        rules[Symbolics.wrap(sinh(2 * wrapped_arg))] = 2 * sinh(wrapped_arg) * Symbolics.wrap(kernel)
    elseif op === sinh
        rules[Symbolics.wrap(cosh(wrapped_arg)^2)] = 1 + Symbolics.wrap(kernel)^2
        rules[Symbolics.wrap(sinh(2 * wrapped_arg))] = 2 * Symbolics.wrap(kernel) * cosh(wrapped_arg)
        rules[Symbolics.wrap(cosh(2 * wrapped_arg))] = 1 + 2 * Symbolics.wrap(kernel)^2
    elseif op === tanh
        rules[Symbolics.wrap(sech(wrapped_arg)^2)] = 1 - Symbolics.wrap(kernel)^2
        rules[Symbolics.wrap(cosh(wrapped_arg)^2)] = 1 / (1 - Symbolics.wrap(kernel)^2)
    elseif op === sec
        rules[Symbolics.wrap(tan(wrapped_arg)^2)] = Symbolics.wrap(kernel)^2 - 1
        rules[Symbolics.wrap(cos(wrapped_arg))] = 1 / Symbolics.wrap(kernel)
    elseif op === csc
        rules[Symbolics.wrap(cot(wrapped_arg)^2)] = Symbolics.wrap(kernel)^2 - 1
    elseif op === sin
        rules[Symbolics.wrap(cos(wrapped_arg)^2)] = 1 - Symbolics.wrap(kernel)^2
        rules[Symbolics.wrap(sin(2 * wrapped_arg))] = 2 * Symbolics.wrap(kernel) * cos(wrapped_arg)
    elseif op === cos
        rules[Symbolics.wrap(sin(wrapped_arg)^2)] = 1 - Symbolics.wrap(kernel)^2
        rules[Symbolics.wrap(cos(2 * wrapped_arg))] = 2 * Symbolics.wrap(kernel)^2 - 1
    elseif op === tan
        rules[Symbolics.wrap(sec(wrapped_arg)^2)] = 1 + Symbolics.wrap(kernel)^2
        rules[Symbolics.wrap(cos(wrapped_arg)^2)] = 1 / (1 + Symbolics.wrap(kernel)^2)
    elseif op === cot
        rules[Symbolics.wrap(csc(wrapped_arg)^2)] = 1 + Symbolics.wrap(kernel)^2
    end
    isempty(rules) && return expr
    rewritten = Symbolics.wrap(expr)
    for _ in 1:4
        next = try
            substitute(rewritten, rules; fold = Val(true))
        catch
            rewritten
        end
        isequal(Symbolics.unwrap(next), Symbolics.unwrap(rewritten)) && break
        rewritten = next
    end
    return radical_unwrap(rewritten)
end

function rewrite_sumdiff_kernel_identities(expr, kernel, x)
    expr = radical_unwrap(expr)
    kernel = radical_unwrap(kernel)
    iscall(kernel) && operation(kernel) in (+, -) || return expr
    args = collect(arguments(kernel))
    length(args) == 2 || return expr
    all(iscall, args) || return expr
    ops = operation.(args)
    all(op -> op in (sin, cos), ops) || return expr
    sin_arg = nothing
    cos_arg = nothing
    for arg in args
        operation(arg) === sin && (sin_arg = only(arguments(arg)))
        operation(arg) === cos && (cos_arg = only(arguments(arg)))
    end
    (sin_arg === nothing || cos_arg === nothing || !isequal(sin_arg, cos_arg)) && return expr
    wrapped_kernel = Symbolics.wrap(kernel)
    # (sin θ + cos θ)^2 = 1 + sin(2θ), (sin θ - cos θ)^2 = 1 - sin(2θ).
    sine_double = Symbolics.wrap(sin(2 * Symbolics.wrap(sin_arg)))
    replacement = operation(kernel) === (+) ? wrapped_kernel^2 - 1 : 1 - wrapped_kernel^2
    rewritten = try
        substitute(Symbolics.wrap(expr), Dict(sine_double => replacement); fold = Val(true))
    catch
        return expr
    end
    return radical_unwrap(rewritten)
end

function try_derivative_kernel_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    xu = radical_unwrap(x)
    for kernel in candidate_derivative_kernels(f, x)
        depends_on_symbol(kernel, x) || continue
        gp = radical_unwrap(Symbolics.derivative(Symbolics.wrap(kernel), Symbolics.wrap(x)))
        isequal(gp, 0) && continue
        ratio = simplify_radical_expr(radical_unwrap(f) / gp)
        ratio = rewrite_kernel_identities(ratio, kernel, x)
        ratio = rewrite_sumdiff_kernel_identities(ratio, kernel, x)
        u = fresh_radical_symbol()
        rewritten = radical_unwrap(
            substitute(Symbolics.wrap(ratio), Dict(Symbolics.wrap(kernel) => Symbolics.wrap(u)); fold = Val(true))
        )
        rewritten = simplify_radical_expr(rewritten)
        depends_on_symbol(rewritten, x) && continue
        integral = try_verified_prepared(rewritten, u; useQQBar, max_residue_degree, radical_subst_depth)
        integral === nothing && continue
        try
            restored = back_substitute_generator(integral, u, kernel)
            verified = verified_candidate(f, x, restored)
            verified !== nothing && return verified
        catch
            continue
        end
    end
    return nothing
end

function integrate_sum_terms(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    f = radical_unwrap(f)
    iscall(f) && operation(f) === (+) || return nothing
    total = 0
    for term in arguments(f)
        piece = try_risch_algebraic(term, x; useQQBar, max_residue_degree, radical_subst_depth)
        if piece === nothing
            piece = integrate_transcendental_radicals(
                term, x; useQQBar, max_residue_degree, radical_subst_depth
            )
        end
        piece === nothing && return nothing
        total += piece
    end
    return verified_candidate(f, x, total)
end

const _TRANSCENDENTAL_OPS = (exp, log, sinh, cosh, tanh, sech, coth, csch, sin, cos, tan, cot, sec, csc)

function contains_transcendental_node(f)
    found = false
    walk_nodes(
        f, function (node)
            if iscall(node) && operation(node) in _TRANSCENDENTAL_OPS
                found = true
            end
            return nothing
        end
    )
    return found
end

function contains_radical_node(f)
    found = false
    walk_nodes(
        f, function (node)
            radical_radicand(node) !== nothing && (found = true)
            return nothing
        end
    )
    return found
end

function contains_transcendental_radical(f)
    found = false
    walk_nodes(
        f, function (node)
            radicand = radical_radicand(node)
            if radicand !== nothing && contains_transcendental_node(radicand)
                found = true
            end
            return nothing
        end
    )
    return found
end

function rewrite_one_plus_minus_cos(e)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(rewrite_one_plus_minus_cos, args)
    node = rebuild_term(e, op, newargs)
    if op === (+) && length(newargs) == 2
        a, b = newargs
        # 1 ± cos(θ) = 2 sin(θ/2)^2 or 2 cos(θ/2)^2.
        for (constant, trig) in ((a, b), (b, a))
            c = as_rational_coeff(constant)
            c == 1 || continue
            sign = 1
            term = trig
            if iscall(trig) && operation(trig) === (*)
                factors = collect(arguments(trig))
                if length(factors) == 2
                    if as_rational_coeff(factors[1]) == -1
                        sign = -1
                        term = factors[2]
                    elseif as_rational_coeff(factors[2]) == -1
                        sign = -1
                        term = factors[1]
                    end
                end
            end
            if iscall(term) && operation(term) === cos
                arg = only(arguments(term))
                half = Symbolics.wrap(arg) / 2
                if sign == 1
                    return radical_unwrap(2 * cos(half)^2)
                else
                    return radical_unwrap(2 * sin(half)^2)
                end
            end
        end
    end
    return node
end

function rewrite_half_angle_powers(e)
    e = radical_unwrap(e)
    rewritten = rewrite_one_plus_minus_cos(e)
    rewritten = radical_unwrap(rewritten)
    rewritten isa Number && return rewritten
    SymbolicUtils.issym(rewritten) && return rewritten
    iscall(rewritten) || return rewritten
    op, args = operation(rewritten), arguments(rewritten)
    newargs = map(rewrite_half_angle_powers, args)
    node = rebuild_term(rewritten, op, newargs)
    radicand = nothing
    expo = nothing
    if op === sqrt
        radicand = only(newargs)
        expo = 1 // 2
    elseif op === cbrt
        radicand = only(newargs)
        expo = 1 // 3
    elseif op === (^)
        expo = as_rational_coeff(newargs[2])
        expo !== nothing && !isone(denominator(expo)) && (radicand = newargs[1])
    end
    radicand === nothing && return node
    half = rewrite_one_plus_minus_cos(radicand)
    isequal(radical_unwrap(half), radical_unwrap(radicand)) && return node
    return symbolic_power(half, expo)
end

function rewrite_exp_powers(e)
    e = radical_unwrap(e)
    e isa Number && return e
    SymbolicUtils.issym(e) && return e
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    newargs = map(rewrite_exp_powers, args)
    node = rebuild_term(e, op, newargs)
    expo = nothing
    base = nothing
    if op === sqrt
        base = only(newargs)
        expo = 1 // 2
    elseif op === cbrt
        base = only(newargs)
        expo = 1 // 3
    elseif op === (^)
        expo = as_rational_coeff(newargs[2])
        base = newargs[1]
    end
    expo === nothing && return node
    if iscall(base) && operation(base) === exp
        return radical_unwrap(exp(Symbolics.wrap(expo) * Symbolics.wrap(only(arguments(base)))))
    end
    return node
end

function fractional_power_index(f, x)
    dens = Int[]
    map_expr(
        f, function (node)
            if iscall(node)
                op = operation(node)
                if (op === sqrt || op === cbrt || op === (^))
                    base = op === (^) ? arguments(node)[1] : only(arguments(node))
                    if isequal(radical_unwrap(base), radical_unwrap(x))
                        if op === sqrt
                            push!(dens, 2)
                        elseif op === cbrt
                            push!(dens, 3)
                        else
                            p = as_rational_coeff(arguments(node)[2])
                            p !== nothing && push!(dens, Int(denominator(p)))
                        end
                    end
                end
            end
            return node
        end
    )
    isempty(dens) && return nothing
    q = foldl(lcm, dens)
    return q <= 1 ? nothing : q
end

function rewrite_monomial_power(e, x, q, u)
    e = radical_unwrap(e)
    e isa Number && return e
    if SymbolicUtils.issym(e)
        return isequal(e, radical_unwrap(x)) ? radical_unwrap(Symbolics.wrap(u)^q) : e
    end
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if isequal(e, radical_unwrap(x))
        return radical_unwrap(Symbolics.wrap(u)^q)
    end
    if op === sqrt && isequal(radical_unwrap(only(args)), radical_unwrap(x))
        return radical_unwrap(Symbolics.wrap(u)^(div(q, 2)))
    elseif op === cbrt && isequal(radical_unwrap(only(args)), radical_unwrap(x))
        return radical_unwrap(Symbolics.wrap(u)^(div(q, 3)))
    elseif op === (^) && isequal(radical_unwrap(args[1]), radical_unwrap(x))
        p = as_rational_coeff(args[2])
        if p !== nothing
            return radical_unwrap(Symbolics.wrap(u)^(Int(numerator(p) * q / denominator(p))))
        end
    end
    newargs = map(a -> rewrite_monomial_power(a, x, q, u), args)
    rebuilt = rebuild_term(e, op, newargs)
    if isequal(rebuilt, radical_unwrap(x))
        return radical_unwrap(Symbolics.wrap(u)^q)
    end
    return rebuilt
end

function try_monomial_power_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    q = fractional_power_index(f, x)
    q === nothing && return nothing
    u = fresh_radical_symbol()
    rewritten = rewrite_monomial_power(f, x, q, u)
    jacobian = q * radical_unwrap(Symbolics.wrap(u)^(q - 1))
    g = rewritten * jacobian
    depends_on_symbol(g, x) && return nothing
    integral = try_verified_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
    integral === nothing && return nothing
    try
        restored = back_substitute_generator(integral, u, symbolic_power(radical_unwrap(x), 1 // q))
        return verified_candidate(f, x, restored)
    catch
        return nothing
    end
end

function trig_power_scale(radicand, x)
    k = nothing
    which = nothing
    sign = 1
    map_expr(
        radicand, function (node)
            if iscall(node) && operation(node) in (sin, cos) && length(arguments(node)) == 1
                c = linear_coefficient(only(arguments(node)), x)
                if c !== nothing
                    k = c
                    which = operation(node)
                end
            end
            return node
        end
    )
    return k, which
end

function try_one_plus_trig_radical(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    # (1 ± sin(kx))^r and (1 ± cos(kx))^r become half-angle powers, then a
    # globally valid combination of cos(kx) times powers of the original radical.
    f = radical_unwrap(f)
    radicand = nothing
    expo = nothing
    if iscall(f) && operation(f) === (^)
        radicand = arguments(f)[1]
        expo = as_rational_coeff(arguments(f)[2])
    elseif iscall(f) && operation(f) === sqrt
        radicand = only(arguments(f))
        expo = 1 // 2
    end
    (radicand === nothing || expo === nothing) && return nothing
    k, which = trig_power_scale(radicand, x)
    (k === nothing || which === nothing) && return nothing
    # Confirm the radicand is 1 ± trig.
    xu = radical_unwrap(x)
    trig = which(Symbolics.wrap(k) * Symbolics.wrap(xu))
    matched = false
    sgn = 1
    for s in (1, -1)
        candidate = 1 + s * trig
        if radical_iszero(radicand - candidate) || isequal(simplify_radical_expr(radicand), simplify_radical_expr(Symbolics.unwrap(candidate)))
            matched = true
            sgn = s
            break
        end
    end
    matched || return nothing

    # Build F = cofactor(kx) * sum_j a_j * radicand^{expo - j} by matching derivatives.
    cofactor = which === sin ? cos(Symbolics.wrap(k) * Symbolics.wrap(xu)) : sin(Symbolics.wrap(k) * Symbolics.wrap(xu))
    if which === sin && sgn == 1
        cofactor = -cofactor
    elseif which === cos && sgn == -1
        cofactor = -cofactor
    end
    max_terms = 6
    basis = Any[]
    powers = Rational{BigInt}[]
    p = expo
    for _ in 1:max_terms
        push!(powers, p)
        push!(basis, radical_unwrap(Symbolics.wrap(cofactor) * Symbolics.wrap(symbolic_power(radicand, p))))
        p -= 1
        p < -4 && break
    end
    isempty(basis) && return nothing

    samples = Float64[]
    targets = Float64[]
    rows = Vector{Float64}[]
    for point in _VERIFY_POINTS
        iv = real_sample_value(f, xu, point)
        iv === nothing && continue
        row = Float64[]
        good = true
        for term in basis
            dterm = Symbolics.expand_derivatives(Symbolics.derivative(Symbolics.wrap(term), Symbolics.wrap(xu)))
            dv = real_sample_value(dterm, xu, point)
            if dv === nothing
                good = false
                break
            end
            push!(row, dv)
        end
        good || continue
        push!(rows, row)
        push!(targets, iv)
        length(rows) >= length(basis) + 2 && break
    end
    length(rows) >= length(basis) && !isempty(targets) || return nothing
    A = reduce(vcat, (permutedims(r) for r in rows))
    coeffs = try
        A \ targets
    catch
        return nothing
    end
    F = 0
    for (c, term) in zip(coeffs, basis)
        abs(c) < 1.0e-10 && continue
        # Recover a nearby rational coefficient from the fitted value.
        rq = Base.rationalize(c; tol = 1.0e-8)
        F = radical_unwrap(Symbolics.wrap(F) + Symbolics.wrap(rq) * Symbolics.wrap(term))
    end
    isequal(F, 0) && return nothing
    return verified_candidate(f, xu, F; proof = true)
end

function realify_if_needed(F)
    F === nothing && return nothing
    has_imag = false
    map_expr(
        F, function (node)
            if node isa Complex || (iscall(node) && operation(node) === complex)
                has_imag = true
            end
            c = SymbolicUtils.unwrap_const(node)
            c isa Complex && !iszero(imag(c)) && (has_imag = true)
            return node
        end
    )
    has_imag || return F
    simplified = try
        radical_unwrap(Symbolics.simplify(Symbolics.wrap(F); expand = true))
    catch
        F
    end
    return simplified
end

function try_mixed_radical_ansatz(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    xu = radical_unwrap(x)
    kernels = candidate_derivative_kernels(f, x)
    isempty(kernels) && return nothing
    basis = Any[xu, radical_unwrap(log(Symbolics.wrap(xu)))]
    exponents = Dict{Any, Vector{Rational{BigInt}}}()
    map_expr(
        f, function (node)
            if iscall(node)
                op = operation(node)
                if op === sqrt || op === cbrt || (op === (^) && as_rational_coeff(arguments(node)[2]) !== nothing)
                    kernel = arguments(node)[1]
                    expo = op === sqrt ? 1 // 2 : op === cbrt ? 1 // 3 : as_rational_coeff(arguments(node)[2])
                    bucket = get!(exponents, kernel, Rational{BigInt}[])
                    push!(bucket, expo)
                    push!(bucket, 1 - expo)
                end
            end
            return node
        end
    )
    for kernel in kernels
        depends_on_symbol(kernel, x) || continue
        isequal(kernel, xu) && continue
        expos = get(exponents, kernel, Rational{BigInt}[1 // 2, 2 // 3, 1 // 3])
        for expo in unique(expos)
            term = symbolic_power(kernel, expo)
            push!(basis, term)
            push!(basis, radical_unwrap(Symbolics.wrap(xu) * Symbolics.wrap(term)))
        end
        push!(basis, kernel)
        push!(basis, radical_unwrap(Symbolics.wrap(xu) * Symbolics.wrap(kernel)))
    end
    unique!(basis)
    rows = Vector{Float64}[]
    targets = Float64[]
    for point in _VERIFY_POINTS
        iv = real_sample_value(f, xu, point)
        iv === nothing && continue
        row = Float64[]
        good = true
        for term in basis
            dterm = try
                Symbolics.expand_derivatives(Symbolics.derivative(Symbolics.wrap(term), Symbolics.wrap(xu)))
            catch
                good = false
                break
            end
            dv = real_sample_value(dterm, xu, point)
            if dv === nothing
                good = false
                break
            end
            push!(row, dv)
        end
        good || continue
        push!(rows, row)
        push!(targets, iv)
        length(rows) >= length(basis) + 2 && break
    end
    length(rows) >= length(basis) || return nothing
    A = reduce(vcat, (permutedims(r) for r in rows))
    coeffs = try
        A \ targets
    catch
        return nothing
    end
    F = 0
    for (c, term) in zip(coeffs, basis)
        abs(c) < 1.0e-8 && continue
        rq = Base.rationalize(c; tol = 1.0e-6)
        F = radical_unwrap(Symbolics.wrap(F) + Symbolics.wrap(rq) * Symbolics.wrap(term))
    end
    isequal(F, 0) && return nothing
    return verified_candidate(f, xu, F; proof = true)
end

function try_weierstrass_after_hyperbolic(g, w; useQQBar, max_residue_degree, radical_subst_depth)
    t = fresh_radical_symbol()
    rewritten = rewrite_weierstrass_generator(radical_unwrap(g), radical_unwrap(w), 1 // 1, t)
    depends_on_symbol(rewritten, w) && return nothing
    gw = rewritten * 2 / (1 + t^2)
    integral = try_risch_algebraic(
        reduce_algebraic_integrand(gw), t; useQQBar, max_residue_degree, radical_subst_depth
    )
    integral === nothing && return nothing
    restored = back_substitute_generator(integral, t, tan(Symbolics.wrap(w) / 2))
    return realify_if_needed(restored)
end

function try_radical_strategies(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    depth = radical_subst_depth + 1
    strategies = (
        () -> integrate_sum_terms(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_one_plus_trig_radical(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_derivative_kernel_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_exp_radical_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_log_radical_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_trig_radical_substitutions(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_even_radical_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_quadratic_hyperbolic_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_monomial_power_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
        () -> try_mixed_radical_ansatz(f, x; useQQBar, max_residue_degree, radical_subst_depth = depth),
    )
    for strategy in strategies
        result = try_strategy(strategy)
        result !== nothing && return result
    end
    return nothing
end

function integrate_transcendental_radicals(f, x; useQQBar, max_residue_degree, radical_subst_depth = 0)
    radical_subst_depth >= 3 && return nothing
    SymbolicUtils.issym(radical_unwrap(x)) || return nothing
    contains_transcendental_radical(f) || return nothing
    # Keep hyperbolic and trigonometric kernels intact on the first pass so a
    # derivative substitution such as u = cosh(x) can still see them.
    result = try_radical_strategies(
        radical_unwrap(f), x; useQQBar, max_residue_degree, radical_subst_depth
    )
    result !== nothing && return result
    half = rewrite_half_angle_powers(f)
    if !isequal(radical_unwrap(half), radical_unwrap(f))
        result = try_radical_strategies(
            half, x; useQQBar, max_residue_degree, radical_subst_depth
        )
        verified = verified_candidate(radical_unwrap(f), radical_unwrap(x), result)
        verified !== nothing && return verified
    end
    f0 = rewrite_exp_powers(rewrite_hyperbolic_to_exp(f))
    if !isequal(radical_unwrap(f0), radical_unwrap(f))
        if !contains_radical_node(f0)
            rewritten_result = try_risch_algebraic(f0, x; useQQBar, max_residue_degree, radical_subst_depth)
            verified = verified_candidate(radical_unwrap(f), radical_unwrap(x), rewritten_result)
            verified !== nothing && return verified
        end
        result = try_radical_strategies(
            f0, x; useQQBar, max_residue_degree, radical_subst_depth
        )
        result !== nothing && return result
    end
    return nothing
end
