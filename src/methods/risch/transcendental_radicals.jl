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

function rewrite_trig_generator(transform, e, x, k)
    e = radical_unwrap(e)
    iscall(e) || return e
    op, args = operation(e), arguments(e)
    if op in _TRIG_OPS
        scale = linear_coefficient(only(args), x)
        if scale !== nothing
            n = exact_integer_exponent(scale / k)
            n !== nothing && return transform(op, n)
        end
    end
    return rebuild_term(e, op, map(a -> rewrite_trig_generator(transform, a, x, k), args))
end

function rewrite_weierstrass_generator(e, x, k, t)
    return rewrite_trig_generator(e, x, k) do op, n
        rewrite_trig_call(op, n, 2t / (1 + t^2), (1 - t^2) / (1 + t^2))
    end
end

function rewrite_tan_generator(e, x, k, u)
    return rewrite_trig_generator(e, x, k) do op, n
        op === tan && return tan_multiple(n, u)
        op === cot && return 1 / tan_multiple(n, u)
        root = sqrt(1 + u^2)
        return rewrite_trig_call(op, n, u / root, 1 / root)
    end
end

function rewrite_cot_generator(e, x, k, u)
    return rewrite_trig_generator(e, x, k) do op, n
        op === cot && return n == 1 ? u : 1 / tan_multiple(n, 1 / u)
        op === tan && return n == 1 ? 1 / u : tan_multiple(n, 1 / u)
        root = sqrt(1 + u^2)
        return rewrite_trig_call(op, n, 1 / root, u / root)
    end
end

function rewrite_sincos_generator(e, x, k, u, which)
    return rewrite_trig_generator(e, x, k) do op, n
        root = sqrt(1 - u^2)
        s, c = which === :sin ? (u, root) : (root, u)
        return rewrite_trig_call(op, n, s, c)
    end
end

function rewrite_log_generator(e, x, t)
    return map_expr(
        e, function (node)
            isequal(node, x) && return exp(t)
            if iscall(node) && operation(node) === log && isequal(only(arguments(node)), exp(t))
                return t
            end
            return node
        end
    )
end

# The symbolic query visits AddMul keys. Check its arguments as well for
# numeric coefficients and power exponents encoded in the dictionary values.
function query_radical_arguments(predicate, e)
    return SymbolicUtils.query(radical_unwrap(e)) do node
        return predicate(node) || (
            iscall(node) && operation(node) in (+, *) && any(predicate, arguments(node))
        )
    end
end

contains_inexact_float(e) = query_radical_arguments(node -> unwrap_const(node) isa AbstractFloat, e)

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
    elseif leftover == 1 // 3
        return radical_unwrap(wrapped_value * cbrt(Symbolics.wrap(c)))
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

function integer_power_base(base, n)
    n == 0 && return one(base)
    n < 0 && return 1 / integer_power_base(base, -n)
    return base^n
end

function normalized_radical_power(base, exponent)
    if iscall(base)
        op = operation(base)
        if op === (*) || op === (/)
            return normalized_radical_product(base, exponent)
        elseif op === sqrt || op === cbrt || op === (^)
            inner, power = power_base_exponent(base)
            if !isequal(inner, base)
                combined = power * exponent
                if isinteger(power) && iseven(numerator(power)) && !isinteger(exponent)
                    if isodd(denominator(exponent)) || isinteger(combined) && iseven(numerator(combined))
                        return symbolic_power(inner, combined)
                    end
                    return symbolic_power(base, exponent)
                end
                return symbolic_power(inner, combined)
            end
        end
    end
    reduced = reduce_polynomial_radical(base, exponent)
    return reduced === nothing ? symbolic_power(base, exponent) : reduced
end

function radical_product_powers!(powers, node, exponent)
    if iscall(node)
        op = operation(node)
        if op === (*)
            for term in arguments(node)
                radical_product_powers!(powers, term, exponent)
            end
            return
        elseif op === (/)
            num, den = arguments(node)
            radical_product_powers!(powers, num, exponent)
            radical_product_powers!(powers, den, -exponent)
            return
        end
    end
    base, power = power_base_exponent(node)
    if isinteger(power) || isinteger(exponent)
        if !(isinteger(power) && iseven(numerator(power)) && !isinteger(exponent))
            powers[base] = get(powers, base, 0 // 1) + exponent * power
            return
        end
    end
    powers[node] = get(powers, node, 0 // 1) + exponent
    return
end

function cancel_common_root_factors!(powers)
    for (base, exponent) in collect(powers)
        exponent == 1 // 2 || continue
        fact = polynomial_factorization(base)
        fact === nothing && continue
        x, polynomial = fact
        z = gen(parent(polynomial))
        for (other, power) in collect(powers)
            power == -1 // 2 || continue
            denominator = to_univariate_qq_poly(other, x, z)
            denominator === nothing && continue
            common = gcd(polynomial, denominator)
            degree(common) > 0 || continue
            delete!(powers, base)
            delete!(powers, other)
            p = mpoly_to_symbolic(divexact(polynomial, common), x)
            q = mpoly_to_symbolic(divexact(denominator, common), x)
            powers[p] = get(powers, p, 0 // 1) + exponent
            powers[q] = get(powers, q, 0 // 1) + power
            break
        end
    end
    return powers
end

function normalized_radical_product(node, exponent)
    powers = Dict{typeof(node), Rational{BigInt}}()
    radical_product_powers!(powers, node, exponent)
    cancel_common_root_factors!(powers)
    positive, negative = one(node), one(node)
    for (base, power) in powers
        if power > 0
            positive *= symbolic_power(base, power)
        elseif power < 0
            negative *= symbolic_power(base, -power)
        end
    end
    return positive / negative
end

function normalize_radical_nodes(e)
    return map_expr(
        e, function (node)
            iscall(node) || return node
            op = operation(node)
            if op === (*) || op === (/)
                return normalized_radical_product(node, 1 // 1)
            end
            base, exponent = power_base_exponent(node)
            return isequal(base, node) ? node : normalized_radical_power(base, exponent)
        end
    )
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

function reduce_algebraic_integrand(g)
    g = simplify_radical_expr(g)
    g = normalize_radical_nodes(g)
    g = replace_abs_nodes(g)
    g = simplify_radical_expr(g)
    g = normalize_radical_nodes(g)
    return g
end

function split_constant_root_factor(node)
    node = radical_unwrap(node)
    iscall(node) || return node, 1
    op, args = operation(node), arguments(node)
    if op === (*)
        stripped, coefficient = one(node), one(node)
        for arg in args
            term, scale = split_constant_root_factor(arg)
            stripped *= term
            coefficient *= scale
        end
        return stripped, coefficient
    elseif op === (/)
        num, ncoeff = split_constant_root_factor(args[1])
        den, dcoeff = split_constant_root_factor(args[2])
        return num / den, ncoeff / dcoeff
    elseif radical_radicand(node) !== nothing && isempty(Symbolics.get_variables(node))
        return one(node), node
    end
    return node, 1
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

function verified_candidate(f, x, F; proof = false)
    F = realify_if_needed(F)
    candidate_matches_integrand(f, x, F; proof) || return nothing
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

function try_binomial_power_substitution(g, u; kwargs...)
    found = find_radicals(g, radical_unwrap(u))
    found === nothing && return nothing
    _, radicals = found
    length(radicals) == 1 || return nothing
    radicand, _ = only(values(radicals))
    data = polynomial_factorization(radicand)
    data === nothing && return nothing
    _, p = data
    n = degree(p)
    n > 2 && all(i -> iszero(coeff(p, i)), 1:(n - 1)) || return nothing
    # Substitute t = u^n only if every power left after dividing by dt/du
    # is a multiple of n.
    t = fresh_radical_symbol()
    ratio = reduce_algebraic_integrand(g / (n * u^(n - 1)))
    transformed = rewrite_monomial_power(ratio, u, 1 // n, t)
    depends_on(transformed, u) && return nothing
    primitive = try_risch_algebraic(transformed, t; kwargs...)
    primitive === nothing && return nothing
    return verified_candidate(g, u, back_substitute_generator(primitive, t, u^n))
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

function is_abs_coordinate(node, u)
    iscall(node) || return false
    op = operation(node)
    op === abs && return isequal(only(arguments(node)), u)
    op === sqrt || return false
    base, exponent = power_base_exponent(only(arguments(node)))
    return exponent == 2 && isequal(base, u)
end

contains_abs_or_square_root(e, u) =
    SymbolicUtils.query(node -> is_abs_coordinate(node, u), radical_unwrap(e))

replace_abs_with_positive(e, u) = map_expr(e, node -> is_abs_coordinate(node, u) ? u : node)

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
    depends_on(rewritten, u) && return nothing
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
    depends_on(ratio, u) && return nothing
    # g = ratio / (u sqrt) , times du. After t = sqrt(c + b u^n) the radical cancels.
    integrand = radical_unwrap(Symbolics.wrap(ratio) * 2 / (n * (Symbolics.wrap(t)^2 - constant)))
    integral = try_risch_algebraic(integrand, t; useQQBar, max_residue_degree, radical_subst_depth)
    integral === nothing && return nothing
    restored = back_substitute_generator(integral, t, symbolic_power(radicand, 1 // 2))
    return verified_candidate(g, u, restored)
end

function try_generator_integral(f, x, rewritten, jacobian, generator, u; useQQBar, max_residue_degree, radical_subst_depth)
    depends_on(rewritten, x) && return nothing
    g = rewritten * jacobian
    integral = try_integrate_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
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
    return map_expr(
        e, function (node)
            iscall(node) || return node
            base, exponent = power_base_exponent(node)
            exponent == 1 // 2 || return node
            parts = split_substitution_radicand(base)
            parts === nothing && return node
            stem, coefficient, offset = parts
            offset == 1 && coefficient == -1 && iscall(stem) && operation(stem) === sin || return node
            angle = only(arguments(stem))
            return cos(angle) / sqrt(1 + stem)
        end
    )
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
    SymbolicUtils.query(node -> iscall(node) && operation(node) === log, radical_unwrap(f)) || return nothing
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
    depends_on(rewritten, x) && return nothing
    # Confirm the original integrand is odd: f(-x) + f(x) == 0.
    fneg = radical_unwrap(substitute(Symbolics.wrap(f), Dict(Symbolics.wrap(x) => -Symbolics.wrap(x)); fold = Val(true)))
    radical_iszero(fneg + f) || return nothing
    integral = try_integrate_prepared(rewritten / 2, v; useQQBar, max_residue_degree, radical_subst_depth)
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
    depends_on(arg, x) || return nothing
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
        depends_on(kernel, x) || continue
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
        depends_on(rewritten, x) && continue
        integral = try_integrate_prepared(rewritten, u; useQQBar, max_residue_degree, radical_subst_depth)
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

contains_transcendental_node(f) =
    SymbolicUtils.query(node -> iscall(node) && operation(node) in _TRANSCENDENTAL_OPS, radical_unwrap(f))

contains_radical_node(f) = query_radical_arguments(node -> radical_radicand(node) !== nothing, f)

function contains_transcendental_radical(f)
    return query_radical_arguments(f) do node
        radicand = radical_radicand(node)
        return radicand !== nothing && contains_transcendental_node(radicand)
    end
end

function rewrite_half_angle_powers(e)
    return map_expr(
        e, function (node)
            iscall(node) && operation(node) === (+) || return node
            parts = split_substitution_radicand(node)
            parts === nothing && return node
            stem, coefficient, offset = parts
            offset == 1 && abs(coefficient) == 1 && iscall(stem) && operation(stem) === cos || return node
            half = only(arguments(stem)) / 2
            return 2 * (coefficient == 1 ? cos(half)^2 : sin(half)^2)
        end
    )
end

function rewrite_exp_powers(e)
    return map_expr(
        e, function (node)
            iscall(node) || return node
            base, exponent = power_base_exponent(node)
            if !isequal(base, node) && iscall(base) && operation(base) === exp
                return exp(exponent * only(arguments(base)))
            end
            return node
        end
    )
end

function fractional_power_index(f, x)
    q = 1
    walk_nodes(
        f, function (node)
            if isequal(radical_radicand(node), x)
                q = lcm(q, Int(denominator(radical_node_exponent(node))))
            end
            return nothing
        end
    )
    return q == 1 ? nothing : q
end

function rewrite_monomial_power(e, x, q, u)
    e = radical_unwrap(e)
    base, exponent = power_base_exponent(e)
    if isequal(base, x)
        power = exact_integer_exponent(q * exponent)
        power !== nothing && return u^power
    end
    iscall(e) || return e
    return rebuild_term(e, operation(e), map(a -> rewrite_monomial_power(a, x, q, u), arguments(e)))
end

function try_monomial_power_substitution(f, x; useQQBar, max_residue_degree, radical_subst_depth)
    q = fractional_power_index(f, x)
    q === nothing && return nothing
    u = fresh_radical_symbol()
    rewritten = rewrite_monomial_power(f, x, q, u)
    jacobian = q * radical_unwrap(Symbolics.wrap(u)^(q - 1))
    g = rewritten * jacobian
    depends_on(g, x) && return nothing
    integral = try_integrate_prepared(g, u; useQQBar, max_residue_degree, radical_subst_depth)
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
    has_complex = SymbolicUtils.query(radical_unwrap(F)) do node
        return unwrap_const(node) isa Complex || (iscall(node) && operation(node) === complex)
    end
    has_complex || return F
    return try
        radical_unwrap(Symbolics.simplify(Symbolics.wrap(F); expand = true))
    catch
        F
    end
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
        depends_on(kernel, x) || continue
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
    depends_on(rewritten, w) && return nothing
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
