# Fallback for radicals of linear-fractional radicands, several linear
# radicands, perfect-power radicands, and even binomial radicals.

const LINEAR_FRACTIONAL_RADICAL_DEPTH = Ref(0)
const LINEAR_FRACTIONAL_DEGREE_LIMIT = 16

function exact_rational(value)
    value = unwrap_const(value)
    value isa Integer && return Rational{BigInt}(value)
    value isa Rational && isfinite(value) && return Rational{BigInt}(value)
    return nothing
end

function affine_coefficients(expr, x)
    slope, intercept, linear = Symbolics.linear_expansion(expr, x)
    linear || return nothing
    a, b = exact_rational(slope), exact_rational(intercept)
    (a === nothing || b === nothing || iszero(a)) && return nothing
    return a, b
end

function rational_square_root(c::Rational{BigInt})
    c < 0 && return nothing
    n, d = numerator(c), denominator(c)
    sn, sd = isqrt(n), isqrt(d)
    sn * sn == n && sd * sd == d || return nothing
    return Rational{BigInt}(sn, sd)
end

function symbolic_square_root(c::Rational{BigInt})
    r = rational_square_root(c)
    r !== nothing && return isone(denominator(r)) ? numerator(r) : r
    c > 0 || return nothing
    return SymbolicUtils.term(sqrt, isone(denominator(c)) ? numerator(c) : c)
end

function mobius_coefficients(base, x)
    affine = affine_coefficients(base, x)
    affine !== nothing && return (affine[1], affine[2], zero(Rational{BigInt}), one(Rational{BigInt}))
    iscall(base) && operation(base) === (/) || return nothing
    num, den = arguments(base)
    n = affine_coefficients(num, x)
    d = affine_coefficients(den, x)
    (n === nothing || d === nothing) && return nothing
    return (n[1], n[2], d[1], d[2])
end

function same_mobius(p, q)
    a, b, c, d = p
    e, f, g, h = q
    return a * h == e * d && b * g == f * c && a * g == e * c && b * h == f * d
end

function reciprocal_mobius(p, q)
    return same_mobius(p, (q[3], q[4], q[1], q[2]))
end

function radical_root(base, n::Integer)
    n == 2 && return sqrt(base)
    n == 3 && return cbrt(base)
    isodd(n) && return sign(base) * abs(base)^(1 // n)
    return base^(1 // n)
end

function try_risch_integral(f, x; useQQBar, max_residue_degree)
    constant = unwrap_const(f)
    if constant isa Real && isfinite(constant)
        return constant * x
    end
    try
        result = integrate_risch(
            f, x; useQQBar, catchNotImplementedError = false,
            catchAlgorithmFailedError = false, max_radical_residue_degree = max_residue_degree
        )
        contains_int(result) && return nothing
        return result
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError} || rethrow()
        return nothing
    end
end

function polynomial_square_root(p)
    iszero(p) && return nothing
    try
        fac = factor(p)
        unit_coeff = exact_rational(Rational(coeff(AbstractAlgebra.unit(fac), 0)))
        unit_coeff === nothing && return nothing
        root_unit = rational_square_root(unit_coeff)
        root_unit === nothing && return nothing
        root = parent(p)(root_unit)
        for (q, m) in fac
            iseven(m) || return nothing
            root *= q^(m ÷ 2)
        end
        return root
    catch
        return nothing
    end
end

function polynomial_nonnegative(p)
    iszero(p) && return true
    try
        fac = factor(p)
        unit_coeff = exact_rational(Rational(coeff(AbstractAlgebra.unit(fac), 0)))
        (unit_coeff === nothing || unit_coeff < 0) && return false
        coeffs = exact_rational.(Rational.(coefficients(p)))
        if all(!isnothing, coeffs) && all(c -> c >= 0, coeffs) &&
                all(i -> iseven(i) || iszero(coeffs[i + 1]), 0:degree(p))
            return true
        end
        for (q, m) in fac
            iseven(m) && continue
            d = degree(q)
            d == 2 || return false
            a = exact_rational(Rational(coeff(q, 2)))
            b = exact_rational(Rational(coeff(q, 1)))
            c = exact_rational(Rational(coeff(q, 0)))
            any(isnothing, (a, b, c)) && return false
            (a > 0 && b^2 - 4a * c < 0) || return false
        end
        return true
    catch
        return false
    end
end

function cheap_rational_degree_bound(expr, x)
    expr = unwrap_const(expr)
    (expr isa Number || exact_rational(expr) !== nothing) && return (0, 0)
    isequal(expr, x) && return (1, 0)
    SymbolicUtils.issym(expr) && return nothing
    iscall(expr) || return nothing
    op, args = operation(expr), arguments(expr)
    if op === (+) || op === (*)
        bounds = Tuple{Int, Int}[]
        for arg in args
            bound = cheap_rational_degree_bound(arg, x)
            bound === nothing && return nothing
            push!(bounds, bound)
        end
        isempty(bounds) && return (0, 0)
        if op === (+)
            num, den = bounds[1]
            for (n, d) in @view bounds[2:end]
                num = max(num + d, n + den)
                den += d
            end
            return (num, den)
        end
        return (sum(bound[1] for bound in bounds), sum(bound[2] for bound in bounds))
    elseif op === (/)
        num = cheap_rational_degree_bound(args[1], x)
        den = cheap_rational_degree_bound(args[2], x)
        (num === nothing || den === nothing) && return nothing
        return (num[1] + den[2], num[2] + den[1])
    elseif op === (^)
        exponent = exact_rational(args[2])
        (exponent === nothing || !isinteger(exponent)) && return nothing
        power = numerator(exponent)
        abs(power) > 10_000 && return (10_001, 0)
        base = cheap_rational_degree_bound(args[1], x)
        base === nothing && return nothing
        k = Int(power)
        k == 0 && return (0, 0)
        k > 0 && return (k * base[1], k * base[2])
        return ((-k) * base[2], (-k) * base[1])
    end
    return nothing
end

function radicand_exceeds_degree_limit(base, x)
    bound = cheap_rational_degree_bound(base, x)
    bound === nothing && return false
    return max(bound[1], bound[2]) > LINEAR_FRACTIONAL_DEGREE_LIMIT
end

function nonnegative_square_root(base, x)
    radicand_exceeds_degree_limit(base, x) && return nothing
    _, z = polynomial_ring(Nemo.QQ, :z)
    rf = try
        transform_symtree_to_mpoly(base, [x], [z]) // one(z)
    catch
        return nothing
    end
    rn = polynomial_square_root(numerator(rf))
    rd = polynomial_square_root(denominator(rf))
    (rn === nothing || rd === nothing) && return nothing
    # Perfect powers with a real zero stay declined: rewriting `sqrt(x^4)` as
    # `x^2` would integrate guards that the earlier radical paths refuse.
    polynomial_has_no_real_zeros(numerator(rf)) || return nothing
    polynomial_nonnegative(rn) && polynomial_nonnegative(rd) || return nothing
    num = polynomial_to_symbolic(rn, x)
    den = polynomial_to_symbolic(rd, x)
    (num === nothing || den === nothing) && return nothing
    return num / den
end

function polynomial_to_symbolic(p, x)
    result = zero(x)
    for i in 0:degree(p)
        c = exact_rational(Rational(coeff(p, i)))
        c === nothing && return nothing
        iszero(c) && continue
        term = i == 0 ? (isone(denominator(c)) ? numerator(c) : c) :
            i == 1 ? c * x : c * x^i
        result += term
    end
    return result
end

function reduce_perfect_power_radicand(f, x; useQQBar, max_residue_degree)
    found = find_radicals(f, x)
    found === nothing && return nothing
    f, radicals = found
    replacements = Dict{typeof(x), typeof(x)}()
    for (radical, (base, exponent)) in radicals
        denominator(exponent) == 2 || return nothing
        root = nonnegative_square_root(base, x)
        root === nothing && return nothing
        replacements[radical] = root^Int(numerator(exponent))
    end
    isempty(replacements) && return nothing
    reduced = substitute(f, replacements; fold = Val(true))
    isequal(reduced, f) && return nothing
    return try_risch_integral(reduced, x; useQQBar, max_residue_degree)
end

function split_radical_terms(f)
    SymbolicUtils.isadd(f) && return collect(arguments(f))
    if iscall(f) && operation(f) === (/)
        num, den = arguments(f)
        SymbolicUtils.isadd(num) || return nothing
        return [term / den for term in arguments(num)]
    end
    expanded = SymbolicUtils.simplify(expand(f); expand = true)
    isequal(expanded, f) && return nothing
    SymbolicUtils.isadd(expanded) && return collect(arguments(expanded))
    if iscall(expanded) && operation(expanded) === (/)
        num, den = arguments(expanded)
        SymbolicUtils.isadd(num) || return nothing
        return [term / den for term in arguments(num)]
    end
    return nothing
end

function integrate_radical_sum(f, x; useQQBar, max_residue_degree)
    terms = split_radical_terms(f)
    (terms === nothing || length(terms) < 2) && return nothing
    integral = zero(x)
    for term in terms
        piece = try_risch_integral(term, x; useQQBar, max_residue_degree)
        piece === nothing && return nothing
        integral += piece
    end
    return integral
end

function integrate_one_mobius_radical(f, x, radicals; useQQBar, max_residue_degree)
    mobius = nothing
    n = 1
    for (_, (base, exponent)) in radicals
        parts = mobius_coefficients(base, x)
        parts === nothing && return nothing
        if mobius === nothing
            mobius = parts
        elseif !(same_mobius(parts, mobius) || reciprocal_mobius(parts, mobius))
            return nothing
        end
        n = lcm(n, denominator(exponent))
    end
    n <= typemax(Int) || return nothing
    n = Int(n)
    n >= 2 || return nothing
    a, b, c, d = mobius
    iszero(c) && return nothing
    ad_bc = a * d - b * c
    iszero(ad_bc) && return nothing
    u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:lf); type = Real)
    replacements = Dict{typeof(x), typeof(x)}()
    for (radical, (base, exponent)) in radicals
        parts = mobius_coefficients(base, x)
        power = numerator(n * exponent)
        -typemax(Int) <= power <= typemax(Int) || return nothing
        if same_mobius(parts, mobius)
            replacements[radical] = u^Int(power)
        elseif reciprocal_mobius(parts, mobius)
            replacements[radical] = u^Int(-power)
        else
            return nothing
        end
    end
    replaced = substitute(f, replacements; fold = Val(false))
    xofu = (d * u^n - b) / (a - c * u^n)
    dxdu = n * u^(n - 1) * ad_bc / (a - c * u^n)^2
    g = substitute(replaced, Dict(x => xofu); fold = Val(true)) * dxdu
    integral = try_risch_integral(g, u; useQQBar, max_residue_degree)
    integral === nothing && return nothing
    return substitute(integral, Dict(u => radical_root((a * x + b) / (c * x + d), n)); fold = Val(false))
end

function affine_radical_bases(radicals, x)
    bases = Tuple{Rational{BigInt}, Rational{BigInt}}[]
    for (_, (base, _)) in radicals
        affine = affine_coefficients(base, x)
        if affine !== nothing
            affine in bases || push!(bases, affine)
            continue
        end
        parts = mobius_coefficients(base, x)
        parts === nothing && return nothing
        num = (parts[1], parts[2])
        den = (parts[3], parts[4])
        num[1] != 0 && !(num in bases) && push!(bases, num)
        den[1] != 0 && !(den in bases) && push!(bases, den)
    end
    return bases
end

function integrate_two_affine_radicals(f, x, radicals; useQQBar, max_residue_degree)
    bases = affine_radical_bases(radicals, x)
    (bases === nothing || length(bases) != 2) && return nothing
    (a, b), (c, d) = bases
    n = 1
    for (_, (_, exponent)) in radicals
        n = lcm(n, denominator(exponent))
    end
    n <= typemax(Int) || return nothing
    n = Int(n)
    n >= 2 || return nothing
    ad_bc = a * d - b * c
    iszero(ad_bc) && return nothing
    u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:lf); type = Real)
    L2u = ad_bc / (a - c * u^n)
    L1u = u^n * L2u
    replacements = Dict{typeof(x), typeof(x)}()
    for (radical, (base, exponent)) in radicals
        affine = affine_coefficients(base, x)
        if affine !== nothing
            Lu = affine == (a, b) ? L1u : affine == (c, d) ? L2u : nothing
            Lu === nothing && return nothing
            replacements[radical] = Lu^exponent
            continue
        end
        parts = mobius_coefficients(base, x)
        parts === nothing && return nothing
        power = numerator(n * exponent)
        -typemax(Int) <= power <= typemax(Int) || return nothing
        if same_mobius(parts, (a, b, c, d))
            replacements[radical] = u^Int(power)
        elseif reciprocal_mobius(parts, (a, b, c, d))
            replacements[radical] = u^Int(-power)
        else
            return nothing
        end
    end
    replaced = substitute(f, replacements; fold = Val(false))
    xofu = (d * u^n - b) / (a - c * u^n)
    dxdu = n * u^(n - 1) * ad_bc / (a - c * u^n)^2
    g = substitute(replaced, Dict(x => xofu); fold = Val(true)) * dxdu
    integral = try_risch_integral(g, u; useQQBar, max_residue_degree)
    integral === nothing && return nothing
    root = radical_root((a * x + b) / (c * x + d), n)
    return substitute(integral, Dict(u => root); fold = Val(false))
end

function rewrite_two_affine_powers(f, x)
    found = find_radicals(f, x)
    found === nothing && return nothing
    f, radicals = found
    bases = affine_radical_bases(radicals, x)
    (bases === nothing || length(bases) != 2) && return nothing
    (a, b), (c, d) = bases
    L2 = c * x + d
    ratio = (a * x + b) / L2
    replacements = Dict{typeof(x), typeof(x)}()
    for (radical, (base, exponent)) in radicals
        affine = affine_coefficients(base, x)
        affine == (a, b) || continue
        replacements[radical] = L2^exponent * ratio^exponent
    end
    isempty(replacements) && return nothing
    rewritten = substitute(f, replacements; fold = Val(true))
    isequal(rewritten, f) && return nothing
    return rewritten
end

function integrate_linear_fractional_substitution(f, x; useQQBar, max_residue_degree)
    found = find_radicals(f, x)
    found === nothing && return nothing
    f, radicals = found
    result = integrate_one_mobius_radical(f, x, radicals; useQQBar, max_residue_degree)
    result !== nothing && return result
    return integrate_two_affine_radicals(f, x, radicals; useQQBar, max_residue_degree)
end

function quadratic_coefficients(radicand, x)
    _, z = polynomial_ring(Nemo.QQ, :z)
    quadratic = try
        transform_symtree_to_mpoly(radicand, [x], [z]) // one(z)
    catch
        return nothing
    end
    isone(denominator(quadratic)) && degree(numerator(quadratic)) == 2 || return nothing
    c, b, a = exact_rational.(Rational.(coefficients(numerator(quadratic))))
    any(isnothing, (a, b, c)) && return nothing
    return a, b, c
end

function rationalize_quadratic_radical(f, x; useQQBar, max_residue_degree)
    found = find_radicals(f, x)
    found === nothing && return nothing
    f, radicals = found
    all(((_, exponent),) -> denominator(exponent) == 2, values(radicals)) || return nothing
    radicand, _ = first(values(radicals))
    qc = quadratic_coefficients(radicand, x)
    qc === nothing && return nothing
    a, b, c = qc
    y = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:y); type = Real)
    replacements = Dict{typeof(x), typeof(x)}()
    for (radical, (base, exponent)) in radicals
        quadratic_coefficients(base, x) == qc || isequal(base, radicand) || return nothing
        replacements[radical] = y^Int(numerator(exponent))
    end
    rational_xy = substitute(f, replacements; fold = Val(true))
    s = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:s); type = Real)
    xofs, yofs, sofx = if iszero(b) && a < 0 && c > 0
        scale_x = symbolic_square_root(c / (-a))
        scale_y = symbolic_square_root(c)
        (scale_x === nothing || scale_y === nothing) && return nothing
        xs = scale_x * 2s / (1 + s^2)
        ys = scale_y * (1 - s^2) / (1 + s^2)
        (xs, ys, x / (scale_x * (1 + sqrt(radicand) / scale_y)))
    elseif c > 0
        sc = symbolic_square_root(c)
        sc === nothing && return nothing
        xs = (2 * sc * s - b) / (a - s^2)
        (xs, xs * s + sc, x / (sc + sqrt(radicand)))
    elseif a > 0
        sa = symbolic_square_root(a)
        sa === nothing && return nothing
        xs = (s^2 - c) / (b - 2 * sa * s)
        (xs, sa * xs + s, sqrt(radicand) - sa * x)
    else
        return nothing
    end
    dxds = substitute(Symbolics.derivative(Num(xofs), Num(s)).val, Dict{typeof(x), typeof(x)}(); fold = Val(true))
    g = substitute(rational_xy, Dict(x => xofs, y => yofs); fold = Val(true)) * dxds
    integral = try_risch_integral(g, s; useQQBar, max_residue_degree)
    integral === nothing && return nothing
    return substitute(integral, Dict(s => sofx); fold = Val(false))
end

function collect_square_root_bases!(bases, f, x)
    f = unwrap_const(f)
    iscall(f) || return true
    op, args = operation(f), arguments(f)
    if op === sqrt || (op === (^) && exact_rational(args[2]) !== nothing && denominator(exact_rational(args[2])) == 2)
        base = args[1]
        affine_coefficients(base, x) === nothing && return false
        any(existing -> isequal(existing, base), bases) || push!(bases, base)
    end
    return all(arg -> collect_square_root_bases!(bases, arg, x), args)
end

function integrate_two_linear_square_roots(f, x; useQQBar, max_residue_degree)
    bases = typeof(x)[]
    collect_square_root_bases!(bases, f, x) || return nothing
    length(bases) == 2 || return nothing
    L1 = bases[1]
    affine = affine_coefficients(L1, x)
    affine === nothing && return nothing
    a, b = affine
    u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real)
    replacements = Dict{typeof(x), typeof(x)}()
    found = find_radicals(f, x)
    found === nothing && return nothing
    f, radicals = found
    for (radical, (base, exponent)) in radicals
        denominator(exponent) == 2 || return nothing
        if isequal(base, L1) || affine_coefficients(base, x) == affine
            replacements[radical] = u^Int(numerator(exponent))
        end
    end
    replaced = substitute(f, replacements; fold = Val(false))
    xofu = (u^2 - b) / a
    g = substitute(replaced, Dict(x => xofu); fold = Val(true)) * (2u / a)
    integral = try_risch_integral(g, u; useQQBar, max_residue_degree)
    if integral === nothing
        integral = integrate_quadratic_radicals(g, u; max_residue_degree)
    end
    if integral === nothing
        integral = rationalize_quadratic_radical(g, u; useQQBar, max_residue_degree)
    end
    integral === nothing && return nothing
    return substitute(integral, Dict(u => sqrt(L1)); fold = Val(false))
end

function rewrite_square_root_products(f)
    f = unwrap_const(f)
    iscall(f) || return f
    op, args = operation(f), arguments(f)
    rewritten = map(rewrite_square_root_products, args)
    node = maketerm(typeof(f), op, rewritten, metadata(f))
    op === (*) || return node
    radicands = typeof(f)[]
    rest = typeof(f)[]
    for arg in rewritten
        if iscall(arg) && operation(arg) === sqrt
            push!(radicands, only(arguments(arg)))
        elseif iscall(arg) && operation(arg) === (^) && exact_rational(arguments(arg)[2]) == 1 // 2
            push!(radicands, arguments(arg)[1])
        else
            push!(rest, arg)
        end
    end
    length(radicands) < 2 && return node
    product = foldl(*, radicands)
    factors = isempty(rest) ? sqrt(product) : prod_with_root(rest, sqrt(product))
    return factors
end

function prod_with_root(rest, root)
    result = root
    for factor in rest
        result *= factor
    end
    return result
end

function rewrite_quadratic_product_radicals(f, x; useQQBar, max_residue_degree)
    expanded = SymbolicUtils.simplify(expand(f); expand = true)
    rewritten = rewrite_square_root_products(expanded)
    isequal(rewritten, expanded) && return nothing
    rewritten = SymbolicUtils.simplify(rewritten; expand = true)
    result = try_risch_integral(rewritten, x; useQQBar, max_residue_degree)
    result !== nothing && return result
    result = integrate_quadratic_radicals(rewritten, x; max_residue_degree)
    result !== nothing && return result
    result = rationalize_quadratic_radical(rewritten, x; useQQBar, max_residue_degree)
    result !== nothing && return result
    terms = split_radical_terms(rewritten)
    terms === nothing && return nothing
    integral = zero(x)
    for term in terms
        piece = try_risch_integral(term, x; useQQBar, max_residue_degree)
        if piece === nothing
            piece = integrate_quadratic_radicals(term, x; max_residue_degree)
        end
        if piece === nothing
            piece = rationalize_quadratic_radical(term, x; useQQBar, max_residue_degree)
        end
        piece === nothing && return nothing
        integral += piece
    end
    return integral
end

function integrand_is_even(f, x)
    reflected = substitute(f, Dict(x => -x); fold = Val(true))
    difference = SymbolicUtils.simplify(f - reflected; expand = true)
    return isequal(unwrap_const(difference), 0)
end

function integrate_even_radical(f, x; useQQBar, max_residue_degree)
    integrand_is_even(f, x) || return nothing
    t = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:t); type = Real)
    ft = substitute(f, Dict(x => sqrt(t)); fold = Val(true))
    g = ft / (2 * sqrt(t))
    integral_t = try_risch_integral(g, t; useQQBar, max_residue_degree)
    if integral_t === nothing
        integral_t = integrate_linear_fractional_substitution(g, t; useQQBar, max_residue_degree)
    end
    if integral_t === nothing
        found = find_radicals(g, t)
        if found !== nothing
            gt, radicals = found
            integral_t = integrate_two_affine_radicals(gt, t, radicals; useQQBar, max_residue_degree)
        end
    end
    integral_t === nothing && return nothing
    positive = substitute(integral_t, Dict(t => x^2); fold = Val(false))
    return x / sqrt(x^2) * positive
end

function fallback_radicand_supported(base, x)
    mobius_coefficients(base, x) !== nothing && return true
    radicand_exceeds_degree_limit(base, x) && return false
    return nonnegative_square_root(base, x) !== nothing
end

function polynomial_radicand_degree(base, x)
    radicand_exceeds_degree_limit(base, x) && return nothing
    _, z = polynomial_ring(Nemo.QQ, :z)
    rf = try
        transform_symtree_to_mpoly(base, [x], [z]) // one(z)
    catch
        return nothing
    end
    isone(denominator(rf)) || return nothing
    return degree(numerator(rf))
end

function even_substitution_supported(f, x)
    found = find_radicals(f, x)
    found === nothing && return false
    _, radicals = found
    any(((_, (base, _)),) -> radicand_exceeds_degree_limit(base, x), radicals) && return false
    all(
        ((_, (base, _)),) -> begin
            d = polynomial_radicand_degree(base, x)
            d !== nothing && d <= 2
        end, radicals
    ) && return false
    integrand_is_even(f, x) || return false
    t = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:t); type = Real)
    g = substitute(f, Dict(x => sqrt(t)); fold = Val(true)) / (2 * sqrt(t))
    transformed = find_radicals(g, t)
    transformed === nothing && return false
    return all(((_, (base, _)),) -> fallback_radicand_supported(base, t), transformed[2])
end

function transcendental_radicals(f, x)
    SymbolicUtils.issym(x) || return nothing
    radicals = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_radicals!(radicals, f, x, false, true) && !isempty(radicals) || return nothing
    return radicals
end

function integrate_linear_fractional_radicals(f, x; useQQBar = false, max_residue_degree::Integer = 4)
    SymbolicUtils.issym(x) || return nothing
    LINEAR_FRACTIONAL_RADICAL_DEPTH[] >= 4 && return nothing
    found = find_radicals(f, x)
    if found !== nothing
        supported = all(((_, (base, _)),) -> fallback_radicand_supported(base, x), found[2])
        supported || even_substitution_supported(f, x) || return nothing
    else
        radicals = transcendental_radicals(f, x)
        radicals === nothing && return nothing
        all(((_, (base, _)),) -> fallback_radicand_supported(base, x), radicals) || return nothing
        if !SymbolicUtils.isadd(f)
            mobius = nothing
            for (_, (base, _)) in radicals
                parts = mobius_coefficients(base, x)
                parts === nothing && return nothing
                if mobius === nothing
                    mobius = parts
                elseif !(same_mobius(parts, mobius) || reciprocal_mobius(parts, mobius))
                    return nothing
                end
            end
        end
    end
    LINEAR_FRACTIONAL_RADICAL_DEPTH[] += 1
    try
        result = reduce_perfect_power_radicand(f, x; useQQBar, max_residue_degree)
        result !== nothing && return result
        rewritten = rewrite_two_affine_powers(f, x)
        if rewritten !== nothing
            result = try_risch_integral(rewritten, x; useQQBar, max_residue_degree)
            result !== nothing && return result
        end
        result = integrate_radical_sum(f, x; useQQBar, max_residue_degree)
        result !== nothing && return result
        result = integrate_linear_fractional_substitution(f, x; useQQBar, max_residue_degree)
        result !== nothing && return result
        result = integrate_two_linear_square_roots(f, x; useQQBar, max_residue_degree)
        result !== nothing && return result
        result = rewrite_quadratic_product_radicals(f, x; useQQBar, max_residue_degree)
        result !== nothing && return result
        return integrate_even_radical(f, x; useQQBar, max_residue_degree)
    finally
        LINEAR_FRACTIONAL_RADICAL_DEPTH[] -= 1
    end
end
