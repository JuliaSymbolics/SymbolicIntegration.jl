# Elementary integrals of radicals of polynomials of degree 3 or more.
# The public quadratic Euler handler is left unchanged, so a direct quadratic
# integrand such as `1/sqrt(1-x^2)` is still declined unless it appears after a
# higher-degree reduction.

const _HIGHER_RADICAL_MAX_DEPTH = 6
const _HIGHER_RADICAL_MAX_DEGREE = 24

function fresh_higher_symbol(name::Symbol)
    return SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(name); type = Real)
end

function higher_unwrap(x)
    return x isa Symbolics.Num ? Symbolics.unwrap(x) : x
end

function qq_rational(expr, x)
    try
        e = unwrap_const(higher_unwrap(expr))
        _, z = polynomial_ring(Nemo.QQ, :z)
        p = transform_symtree_to_mpoly(e, [higher_unwrap(x)], [z])
        return (zero(z) + p) // one(z)
    catch
        return nothing
    end
end

function qq_poly(expr, x)
    r = qq_rational(expr, x)
    r === nothing && return nothing
    Nemo.isone(denominator(r)) || return nothing
    return numerator(r)
end

function poly_degree_qq(expr, x)
    p = qq_poly(expr, x)
    p === nothing && return nothing
    return Nemo.degree(p)
end

function poly_to_num(p, x)
    return sum((Rational{BigInt}(Nemo.coeff(p, i)) * Num(x)^i for i in 0:Nemo.degree(p)); init = 0)
end

function qqbar_to_rational(c)
    try
        Nemo.degree(c) == 1 && Nemo.isreal(c) || return nothing
        return Rational{BigInt}(c)
    catch
        return nothing
    end
end

function real_nth_root(base, n::Integer)
    n == 2 && return sqrt(Num(base))
    n == 3 && return cbrt(Num(base))
    if isodd(n)
        return sign(Num(base)) * abs(Num(base))^(1 // n)
    end
    return Num(base)^(1 // n)
end

function radical_power(base, exponent)
    d = denominator(exponent)
    n = numerator(exponent)
    d == 1 && return Num(base)^n
    return real_nth_root(base, d)^n
end

function higher_root_number(arg, ::Type{T}) where {T <: AbstractFloat}
    if arg isa Nemo.QQBarFieldElem
        T === BigFloat && return algebraic_root_value(arg)
        return T(Float64(arg))
    end
    return T(arg)
end

function evaluate_higher_numeric(expr, x, point)
    value = substitute(Num(expr), Dict(higher_unwrap(x) => point); fold = Val(true))
    T = point isa BigFloat ? BigFloat : Float64
    walker = SymbolicUtils.Postwalk() do term
        if SymbolicUtils.iscall(term)
            op = SymbolicUtils.operation(term)
            if isequal(op, Root)
                root = unwrap_const(only(arguments(term))).value
                return higher_root_number(root, T)
            elseif op === algebraic_real || op === algebraic_imag
                arg = SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term)))
                return T(op(arg))
            end
        end
        return term
    end
    value = walker(Symbolics.unwrap(value))
    return Symbolics.value(value)
end

function evaluate_higher_big(expr, x, point)
    return evaluate_higher_numeric(expr, x, BigFloat(point))
end

function higher_sample_points(f, x)
    neg = Float64[]
    pos = Float64[]
    at_zero = finite_higher_value(f, x, 0.0) !== nothing
    for t in (2.2, 1.8, 1.3, 0.9, 0.6, 0.4, 0.3)
        value = finite_higher_value(f, x, -t)
        value !== nothing && abs(value) <= big(10)^20 && push!(neg, -t)
        length(neg) == 4 && break
    end
    for t in (0.3, 0.4, 0.6, 0.7, 0.8, 0.9, 1.1, 1.2, 1.4, 1.8, 2.2, 2.8, 3.5, 4.0, 4.6)
        value = finite_higher_value(f, x, t)
        value !== nothing && abs(value) <= big(10)^20 && push!(pos, t)
        length(pos) == 4 && break
    end
    at_zero && push!(neg, 0.0)
    return append!(neg, pos)
end

function higher_deriv_matches(F, f, x, pts)
    F === nothing && return false
    length(pts) >= 2 || return false
    d = Symbolics.derivative(Num(F), higher_unwrap(x))
    matched = 0
    for (points, allow_zero_derivative) in ((pts, false), (higher_radicand_rational_roots(f, x), true))
        for point in points
            expected = finite_higher_value(f, x, point)
            expected === nothing && continue
            matched += !allow_zero_derivative
            finite_higher_value(F, x, point) === nothing && return false
            actual = finite_higher_value(d, x, point)
            if actual === nothing
                allow_zero_derivative && abs(expected) <= big(1.0e-12) || return false
            else
                isapprox(actual, expected; rtol = big(1.0e-12), atol = big(1.0e-14)) || return false
            end
        end
    end
    return matched >= min(3, length(pts))
end

function finite_higher_value(expr, x, point)
    try
        value = evaluate_higher_big(expr, x, point)
        return value isa Real && isfinite(value) ? value : nothing
    catch e
        e isa Union{DomainError, DivideError} || rethrow()
        return nothing
    end
end

function higher_radicand_rational_roots(f, x)
    found = find_radicals(higher_unwrap(f), higher_unwrap(x))
    found === nothing && return Float64[]
    _, radicals = found
    roots = Float64[]
    for (base, _) in values(radicals)
        p = qq_poly(base, x)
        p === nothing && continue
        fac = Nemo.factor(p)
        for (L, _) in fac
            Nemo.degree(L) == 1 || continue
            a1 = Nemo.coeff(L, 1)
            Nemo.iszero(a1) && continue
            push!(roots, Float64(Rational{BigInt}(-Nemo.coeff(L, 0) // a1)))
        end
    end
    return unique(roots)
end

function accept_higher_primitive(F, f, x)
    F === nothing && return nothing
    pts = higher_sample_points(f, x)
    isempty(pts) && return nothing
    higher_deriv_matches(F, f, x, pts) && return F
    higher_deriv_matches(-Num(F), f, x, pts) && return -Num(F)
    return nothing
end

function cheap_poly_degree(expr, x)
    e = higher_unwrap(expr)
    xu = higher_unwrap(x)
    (e isa Number || SymbolicUtils.isconst(e)) && return 0
    isequal(e, xu) && return 1
    SymbolicUtils.iscall(e) || return nothing
    op = SymbolicUtils.operation(e)
    args = SymbolicUtils.arguments(e)
    if op === (+) || op === (-)
        dmax = 0
        for a in args
            d = cheap_poly_degree(a, x)
            d === nothing && return nothing
            dmax = max(dmax, d)
        end
        return dmax
    elseif op === (*)
        s = 0
        for a in args
            d = cheap_poly_degree(a, x)
            d === nothing && return nothing
            s += d
        end
        return s
    elseif op === (^)
        length(args) == 2 || return nothing
        expo = args[2]
        ev = expo isa Number ? expo : (SymbolicUtils.isconst(expo) ? unwrap_const(expo) : nothing)
        ev isa Integer || (ev isa Rational && isone(denominator(ev)) && (ev = numerator(ev)))
        ev isa Integer || return nothing
        ev < 0 && return nothing
        bd = cheap_poly_degree(args[1], x)
        bd === nothing && return nothing
        return bd * Int(ev)
    end
    return nothing
end

function has_higher_polynomial_radical(f, x)
    SymbolicUtils.issym(higher_unwrap(x)) || return false
    found = find_radicals(higher_unwrap(f), higher_unwrap(x))
    found === nothing && return false
    _, radicals = found
    for (base, _) in values(radicals)
        d = cheap_poly_degree(base, x)
        d === nothing && continue
        3 <= d <= _HIGHER_RADICAL_MAX_DEGREE && return true
    end
    return false
end

function collect_higher_radicals(f, x)
    found = find_radicals(higher_unwrap(f), higher_unwrap(x))
    found === nothing && return nothing
    f0, radicals = found
    higher = Dict{Any, Any}()
    for (radical, (base, exponent)) in radicals
        d = poly_degree_qq(base, x)
        d === nothing && return nothing
        d >= 3 && (higher[radical] = (base, exponent))
    end
    return f0, radicals, higher
end

function higher_radical_scope(f, x, order)
    found = find_radicals(higher_unwrap(f), higher_unwrap(x))
    found === nothing && return nothing
    integrand, radicals = found
    base = first(first(values(radicals)))
    all(((p, e),) -> isequal(p, base) && denominator(e) == order, values(radicals)) || return nothing
    polynomial = qq_poly(base, x)
    polynomial === nothing && return nothing
    return (; integrand, radicals, base, polynomial)
end

function integrate_existing_risch(f, x; useQQBar, max_residue_degree)
    try
        F = integrate_risch(
            higher_unwrap(Num(f)), higher_unwrap(x);
            useQQBar, catchNotImplementedError = false, catchAlgorithmFailedError = false,
            max_radical_residue_degree = max_residue_degree, skip_higher_radicals = true
        )
        contains_int(F) && return nothing
        rewrite = SymbolicUtils.Postwalk() do node
            root = real_risch_root(node)
            root === nothing || return root
            iscall(node) && operation(node) === log || return nothing
            arg = only(arguments(node))
            real_arg = real_log_argument(arg)
            return isequal(real_arg, arg) ? nothing : log(real_arg)
        end
        return rewrite(F)
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError, DomainError, DivideError} || rethrow()
        return nothing
    end
end

function try_higher_integrate(f, x; useQQBar, max_residue_degree, depth)
    F = integrate_existing_risch(f, x; useQQBar, max_residue_degree)
    F !== nothing && return F
    F = quadratic_euler_extended(f, x; max_residue_degree)
    F !== nothing && return F
    # A substitution that leaves a rational or quadratic integrand should not
    # re-enter the higher-radical driver: that path can recurse into expensive
    # substitutions and symbolic gcds on forms the earlier handlers already own.
    has_higher_polynomial_radical(higher_unwrap(Num(f)), higher_unwrap(x)) || return nothing
    return integrate_higher_radicals(f, x; useQQBar, max_residue_degree, depth = depth + 1)
end

function finish_higher_subst(F_t, back, t, f, x)
    F_t === nothing && return nothing
    F = substitute(Num(F_t), Dict(higher_unwrap(t) => back); fold = Val(true))
    return accept_higher_primitive(F, f, x)
end

# ---------------------------------------------------------------------------
# Extended quadratic Euler, used only after a higher-degree reduction
# ---------------------------------------------------------------------------

function quadratic_euler_extended(f, x; max_residue_degree)
    xu = higher_unwrap(x)
    found = find_radicals(higher_unwrap(Num(f)), xu)
    found === nothing && return nothing
    f0, radicals = found
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    radicand, _ = first(values(radicals))
    q = qq_poly(radicand, x)
    q === nothing && return nothing
    Nemo.degree(q) == 2 || return nothing
    a = Nemo.coeff(q, 2)
    b = Nemo.coeff(q, 1)
    c = Nemo.coeff(q, 0)
    disc = b^2 - 4a * c
    Nemo.iszero(disc) && return nothing

    ysym = fresh_higher_symbol(:y)
    replacements = Dict{typeof(xu), Any}()
    for (radical, (base, exponent)) in radicals
        pb = qq_poly(base, x)
        pb == q || (pb !== nothing && Nemo.degree(Nemo.gcd(pb, q)) == 2) || return nothing
        replacements[radical] = ysym^Int(numerator(exponent))
    end
    rational_expression = substitute(f0, replacements; fold = Val(true))

    rts = Nemo.roots(Nemo.algebraic_closure(Nemo.QQ), q)
    real_roots = unique(Nemo.QQBarFieldElem[r for r in rts if Nemo.isreal(r)])
    if length(real_roots) == 2
        return euler_two_real_roots(rational_expression, radicand, q, real_roots, xu, ysym, x; max_residue_degree)
    elseif a > 0
        return euler_positive_leading(rational_expression, radicand, a, b, c, xu, ysym, x; max_residue_degree)
    end
    return nothing
end

function integrate_rational_parameter(rational_t, t_expr; max_residue_degree)
    integral = IntegrateRationalFunction(rational_t; max_residue_degree)
    return subst_tower(integral, [higher_unwrap(t_expr)]; real_logs = true)
end

function euler_two_real_roots(expr, radicand, q, real_roots, xu, ysym, x; max_residue_degree)
    r, s = real_roots
    rr, ss = rationalize_if_possible(r), rationalize_if_possible(s)
    field = rr isa Rational && ss isa Rational ? Nemo.QQ : Nemo.algebraic_closure(Nemo.QQ)
    _, t = polynomial_ring(field, :t)
    a = field(Nemo.coeff(q, 2))
    xparam = (a * ss - rr * t^2) // (a - t^2)
    yparam = t * (xparam - rr)
    back = sqrt(Num(radicand)) / (Num(x) - Num(euler_coefficient(r)))
    return integrate_euler_parameter(expr, xu, ysym, field, xparam, yparam, back; max_residue_degree)
end

function euler_positive_leading(expr, radicand, a, b, c, xu, ysym, x; max_residue_degree)
    algebraic = Nemo.algebraic_closure(Nemo.QQ)
    scale = rationalize_if_possible(sqrt(algebraic(a)))
    field = scale isa Rational ? Nemo.QQ : algebraic
    _, t = polynomial_ring(field, :t)
    xparam = (t^2 - field(c)) // (2 * scale * t + field(b))
    yparam = t - scale * xparam
    back = sqrt(Num(radicand)) + Num(to_symb(scale)) * Num(x)
    return integrate_euler_parameter(expr, xu, ysym, field, xparam, yparam, back; max_residue_degree)
end

function integrate_euler_parameter(expr, x, y, field, xparam, yparam, back; max_residue_degree)
    _, vars = polynomial_ring(field, [:x, :y])
    rational = transform_symtree_to_mpoly(unwrap_const(expr), [x, y], vars) // one(first(vars))
    val_num = numerator(rational)(xparam, yparam)
    val_den = denominator(rational)(xparam, yparam)
    iszero(val_den) && return nothing
    return integrate_rational_parameter((val_num // val_den) * Nemo.derivative(xparam), back; max_residue_degree)
end

# ---------------------------------------------------------------------------
# Splitting, cancellation and derivative factors
# ---------------------------------------------------------------------------

function integrate_higher_termwise(f, x; useQQBar, max_residue_degree, depth)
    original = higher_unwrap(f)
    num, den = if SymbolicUtils.isdiv(original)
        SymbolicUtils.arguments(original)
    else
        original, 1
    end
    expanded = higher_unwrap(Symbolics.expand(Num(num)))
    SymbolicUtils.isadd(expanded) || return nothing
    total = Num(0)
    for term in SymbolicUtils.arguments(expanded)
        F = try_higher_integrate(Num(term) / Num(den), x; useQQBar, max_residue_degree, depth)
        F === nothing && return nothing
        total += Num(F)
    end
    return total
end

function higher_derivative_factor(f, x; useQQBar, max_residue_degree)
    found = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
    found === nothing && return nothing
    _, radicals = found
    bases = unique(first.(values(radicals)))
    length(bases) == 1 || return nothing
    P = Num(only(bases))
    dP = Symbolics.derivative(P, higher_unwrap(x))
    isequal(Symbolics.simplify(dP), 0) && return nothing
    ratio = Symbolics.simplify(Num(f) / dP; expand = true)
    found2 = find_radicals(higher_unwrap(ratio), higher_unwrap(x))
    if found2 === nothing
        vars = Symbolics.get_variables(Symbolics.unwrap(ratio))
        any(v -> isequal(v, higher_unwrap(x)), vars) && return nothing
        return accept_higher_primitive(ratio * P, f, x)
    end
    _, rads = found2
    all(b -> isequal(qq_poly(b, x), qq_poly(only(bases), x)), first.(values(rads))) || return nothing
    pts = higher_sample_points(f, x)
    trials = unique(num // d for d in 1:8 for num in -12:12)
    for trial in trials
        rest = ratio / P^trial
        constant_val = nothing
        matched = 0
        constant = true
        for pt in pts
            rv = try
                evaluate_higher_numeric(rest, x, pt)
            catch
                continue
            end
            rv isa Number && isfinite(real(rv)) || continue
            if constant_val === nothing
                constant_val = rv
            elseif !isapprox(rv, constant_val; rtol = 1.0e-8, atol = 1.0e-10)
                constant = false
                break
            end
            matched += 1
        end
        constant && matched >= 2 || continue
        rest = Symbolics.simplify(rest; expand = true)
        vars = Symbolics.get_variables(Symbolics.unwrap(rest))
        if !any(v -> isequal(v, higher_unwrap(x)), vars)
            trial == -1 && return accept_higher_primitive(rest * log(abs(P)), f, x)
            return accept_higher_primitive(rest * P^(trial + 1) / (trial + 1), f, x)
        end
    end
    _ = (useQQBar, max_residue_degree)
    return nothing
end

function reduce_square_factor(f, x; useQQBar, max_residue_degree, depth)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    f0, radicals, higher = info
    isempty(higher) && return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base, _ = first(values(radicals))
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    p = qq_poly(base, x)
    p === nothing && return nothing
    fac = Nemo.factor(p)
    square = one(p)
    rest = Nemo.leading_coefficient(p) * one(p)
    changed = false
    for (facp, mult) in fac
        if mult >= 2
            square *= facp^(mult ÷ 2)
            changed = true
        end
        rest *= facp^(mult % 2)
    end
    changed || return nothing
    Nemo.degree(square) >= 1 || return nothing
    rest_sym = poly_to_num(rest, x)
    square_sym = poly_to_num(square, x)
    for root_factor in (square_sym, abs(square_sym))
        replacements = Dict()
        for (radical, (_, exponent)) in radicals
            replacements[radical] = (root_factor * sqrt(rest_sym))^Int(numerator(exponent))
        end
        g = Num(substitute(f0, replacements; fold = Val(true)))
        F = try_higher_integrate(g, x; useQQBar, max_residue_degree, depth)
        acc = accept_higher_primitive(F, f, x)
        acc !== nothing && return acc
    end
    return nothing
end

function reduce_perfect_power_radicand(f, x; useQQBar, max_residue_degree, depth)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    f0, radicals, _ = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    p = qq_poly(base, x)
    p === nothing && return nothing
    fac = Nemo.factor(p)
    g = 0
    for (_, mult) in fac
        g = gcd(g, mult)
    end
    g >= 2 || return nothing
    inner = Nemo.leading_coefficient(p) * one(p)
    for (facp, mult) in fac
        inner *= facp^(mult ÷ g)
    end
    # P = c Q^g only if every multiplicity is a multiple of g and content matches.
    rebuilt = Nemo.leading_coefficient(p) * one(p)
    for (facp, mult) in fac
        mult % g == 0 || return nothing
        rebuilt *= facp^mult
    end
    rebuilt == p || Nemo.leading_coefficient(p) == Nemo.leading_coefficient(rebuilt) || return nothing
    inner_sym = poly_to_num(inner, x)
    replacements = Dict()
    abs_replacements = Dict()
    need_abs = false
    for (radical, (_, exponent)) in radicals
        newexp = exponent * g
        powered = radical_power(inner_sym, newexp)
        replacements[radical] = powered
        if denominator(newexp) == 1 && isodd(numerator(newexp))
            abs_replacements[radical] = abs(powered)
            need_abs = true
        else
            abs_replacements[radical] = powered
        end
    end
    rewritten = Num(substitute(f0, replacements; fold = Val(true)))
    F = try_higher_integrate(rewritten, x; useQQBar, max_residue_degree, depth)
    acc = accept_higher_primitive(F, f, x)
    acc !== nothing && return acc
    need_abs || return nothing
    rewritten_abs = Num(substitute(f0, abs_replacements; fold = Val(true)))
    F_abs = try_higher_integrate(rewritten_abs, x; useQQBar, max_residue_degree, depth)
    return accept_higher_primitive(F_abs, f, x)
end

# ---------------------------------------------------------------------------
# Monomial rewrite u = x^k
# ---------------------------------------------------------------------------

function rewrite_as_monomial(e, k, u, xu)
    e = unwrap_const(e)
    e isa Number && return e
    if SymbolicUtils.issym(e)
        isequal(e, xu) && return nothing
        return e
    end
    SymbolicUtils.iscall(e) || return nothing
    op = SymbolicUtils.operation(e)
    args = SymbolicUtils.arguments(e)
    if op === (^)
        base, expo = args
        expo_u = unwrap_const(expo)
        if SymbolicUtils.issym(base) && isequal(base, xu)
            n = exact_integer_exponent(expo_u)
            n === nothing && return nothing
            n % k == 0 || return nothing
            return u^(n ÷ k)
        end
        rb = rewrite_as_monomial(base, k, u, xu)
        rb === nothing && return nothing
        re = expo_u isa Number ? expo_u : rewrite_as_monomial(expo, k, u, xu)
        re === nothing && return nothing
        return rb^re
    elseif op in (sqrt, cbrt)
        rb = rewrite_as_monomial(only(args), k, u, xu)
        rb === nothing && return nothing
        return op(rb)
    else
        rs = map(a -> rewrite_as_monomial(a, k, u, xu), args)
        any(isnothing, rs) && return nothing
        return maketerm(typeof(xu), op, rs, metadata(e))
    end
end

function monomial_reduce(f, x; useQQBar, max_residue_degree, depth)
    xf = Symbolics.simplify(Num(x) * Num(f); expand = true)
    u = fresh_higher_symbol(:u)
    xu = higher_unwrap(x)
    for k in 12:-1:2
        G = rewrite_as_monomial(higher_unwrap(xf), k, u, xu)
        G === nothing && continue
        h = Num(G) / Num(u) / k
        Fh = try_higher_integrate(h, u; useQQBar, max_residue_degree, depth)
        Fh === nothing && continue
        acc = finish_higher_subst(Fh, Num(x)^k, u, f, x)
        acc !== nothing && return acc
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Chebyshev binomial substitutions
# ---------------------------------------------------------------------------

function match_cxm(ratio, x)
    rat = qq_rational(ratio, x)
    rat === nothing && return nothing
    num, den = numerator(rat), denominator(rat)
    count(!iszero, Nemo.coefficients(num)) == 1 || return nothing
    count(!iszero, Nemo.coefficients(den)) == 1 || return nothing
    c = Rational{BigInt}(Nemo.leading_coefficient(num) / Nemo.leading_coefficient(den))
    return c, Nemo.degree(num) - Nemo.degree(den)
end

function match_binomial_power(f, x)
    info = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
    info === nothing && return nothing
    _, radicals = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    ppoly = qq_poly(base, x)
    ppoly === nothing && return nothing
    d = Nemo.degree(ppoly)
    d >= 2 || return nothing
    nz = [i for i in 0:d if !Nemo.iszero(Nemo.coeff(ppoly, i))]
    nz == [0, d] || return nothing
    a = Rational{BigInt}(Nemo.coeff(ppoly, 0))
    b = Rational{BigInt}(Nemo.coeff(ppoly, d))
    expo = first(values(radicals))[2]
    P = poly_to_num(ppoly, x)
    for cand in (expo, -expo)
        ratio = Symbolics.simplify(Num(f) / P^cand; expand = true)
        matched = match_cxm(ratio, x)
        matched === nothing && continue
        c, m = matched
        return (; c, m, a, b, n = d, p = cand, P)
    end
    return nothing
end

function chebyshev_tback(P, x, n, s)
    if iseven(s) && n % s == 0
        return real_nth_root(P, s) / Num(x)^(n ÷ s)
    end
    return real_nth_root(P / Num(x)^n, s)
end

function reciprocal_binomial_primitive(g, t, f, x, P, a, b, n, s; max_residue_degree)
    n % s == 0 || return nothing
    rational = qq_rational(g, t)
    rational === nothing && return nothing
    num, den = numerator(rational), denominator(rational)
    z = gen(parent(num))

    # If b = -shift³, y + shift*x^(n/3) is nonzero since y³ + (shift*x^(n/3))³ = P(0).
    shift = s == 3 ? rational_cube_root(-b) : nothing
    shift = shift === nothing ? 0 // 1 : Rational{BigInt}(shift)
    reciprocal = (one(z) // z) - shift
    transformed = (-one(z) // z^2) * (num(reciprocal) // den(reciprocal))

    u = Num(x)^(n ÷ s)
    y = real_nth_root(P, s)
    back = if iszero(shift)
        u / y
    else
        shifted = shift * u
        u * (y^2 - y * shifted + shifted^2) / a
    end
    F = try
        integrate_rational_parameter(transformed, back; max_residue_degree)
    catch e
        e isa Union{NotImplementedError, AlgorithmFailedError, DomainError, DivideError} || rethrow()
        return nothing
    end
    return accept_higher_primitive(F, f, x)
end

function chebyshev_binomial(f, x; useQQBar, max_residue_degree, depth)
    matched = match_binomial_power(f, x)
    matched === nothing && return nothing
    (; c, m, a, b, n, p, P) = matched
    r = numerator(p)
    s = denominator(p)
    s == 1 && return nothing
    k2 = (m + 1) // n
    k3 = k2 + p
    t = fresh_higher_symbol(:t)
    if k2 isa Integer || (k2 isa Rational && isone(denominator(k2)))
        k = Int(k2)
        integrand = Num(t)^(r + s - 1) * ((Num(t)^s - a) / b)^(k - 1)
        g = (c * s / (n * b^k)) * integrand
        F_t = try_higher_integrate(g, t; useQQBar, max_residue_degree, depth)
        F_t === nothing && return nothing
        return finish_higher_subst(F_t, real_nth_root(P, s), t, f, x)
    elseif k3 isa Integer || (k3 isa Rational && isone(denominator(k3)))
        k = Int(k3)
        integrand = Num(t)^(r + s - 1) / (Num(t)^s - b)^(k + 1)
        g = (-c * s * a^k / n) * integrand
        F = reciprocal_binomial_primitive(g, t, f, x, P, a, b, n, s; max_residue_degree)
        F === nothing || return F
        F_t = try_higher_integrate(g, t; useQQBar, max_residue_degree, depth)
        F_t === nothing && return nothing
        return finish_higher_subst(F_t, chebyshev_tback(P, x, n, s), t, f, x)
    end
    return nothing
end

function replace_monomial_powers(expr, x, n, xn)
    g = Num(expr)
    xu = higher_unwrap(x)
    for k in 12:-1:1
        g = substitute(g, Dict(xu^(k * n) => xn^k); fold = Val(true))
    end
    g = substitute(g, Dict(xu^n => xn); fold = Val(true))
    return g
end

function generalized_chebyshev(f, x; useQQBar, max_residue_degree, depth)
    info = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
    info === nothing && return nothing
    f0, radicals = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    dens = unique(denominator(e) for (_, e) in values(radicals))
    length(dens) == 1 || return nothing
    s = Int(only(dens))
    s >= 2 || return nothing
    ppoly = qq_poly(base, x)
    ppoly === nothing && return nothing
    n = Nemo.degree(ppoly)
    n >= 2 || return nothing
    nz = [i for i in 0:n if !Nemo.iszero(Nemo.coeff(ppoly, i))]
    nz == [0, n] || return nothing
    a = Rational{BigInt}(Nemo.coeff(ppoly, 0))
    b = Rational{BigInt}(Nemo.coeff(ppoly, n))
    P = poly_to_num(ppoly, x)
    t = fresh_higher_symbol(:t)
    xn = a / (Num(t)^s - b)
    replacements = Dict{Any, Any}()
    for (radical, (_, exponent)) in radicals
        k = numerator(exponent) * s ÷ denominator(exponent)
        replacements[radical] = higher_unwrap((Num(t) * Num(x)^(n // s))^Int(k))
        if n % s != 0
            replacements[radical] = higher_unwrap(radical_power(P, exponent))
        end
    end
    g_x = Num(substitute(f0, replacements; fold = Val(true)))
    dxdt = Symbolics.derivative(xn, t) / (n * Num(x)^(n - 1))
    g = g_x * dxdt
    g = replace_monomial_powers(g, x, n, xn)
    vars = Symbolics.get_variables(higher_unwrap(g))
    if any(v -> isequal(v, higher_unwrap(x)), vars)
        g = substitute(g, Dict(higher_unwrap(x) => xn^(1 // n)); fold = Val(true))
        g = replace_monomial_powers(g, x, n, xn)
    end
    g = Symbolics.simplify(g; expand = true)
    vars = Symbolics.get_variables(higher_unwrap(g))
    any(v -> isequal(v, higher_unwrap(x)), vars) && return nothing
    F = reciprocal_binomial_primitive(g, t, f, x, P, a, b, n, s; max_residue_degree)
    F === nothing || return F
    F_t = try_higher_integrate(g, t; useQQBar, max_residue_degree, depth)
    F_t === nothing && return nothing
    return finish_higher_subst(F_t, chebyshev_tback(P, x, n, s), t, f, x)
end

function shift_perfect_power(f, x; useQQBar, max_residue_degree, depth)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    _, radicals, _ = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    p = qq_poly(base, x)
    p === nothing && return nothing
    d = Nemo.degree(p)
    d >= 3 || return nothing
    lc = Nemo.coeff(p, d)
    Nemo.iszero(lc) && return nothing
    r = -Nemo.coeff(p, d - 1) // (d * lc)
    R, z = polynomial_ring(Nemo.QQ, :z)
    shifted = lc * (z - r)^d
    diff = p - shifted
    Nemo.degree(diff) <= 0 || return nothing
    rQ = Rational{BigInt}(r)
    iszero(rQ) && return nothing
    zvar = fresh_higher_symbol(:z)
    # P is a perfect power of (x - r), so z = x - r and x = z + r.
    g = substitute(Num(f), Dict(higher_unwrap(x) => zvar + rQ); fold = Val(true))
    Fz = try_higher_integrate(g, zvar; useQQBar, max_residue_degree, depth)
    Fz === nothing && return nothing
    F = substitute(Num(Fz), Dict(zvar => Num(x) - rQ); fold = Val(true))
    return accept_higher_primitive(F, f, x)
end

# ---------------------------------------------------------------------------
# Palindromic reduction t = x - 1/x
# ---------------------------------------------------------------------------

function reduce_linear_in_x(expr, x, t)
    g = Num(expr)
    xu = higher_unwrap(x)
    for _ in 1:24
        g2 = substitute(
            g,
            Dict(
                xu^2 => Num(t) * Num(x) + 1,
                xu^3 => Num(t) * (Num(t) * Num(x) + 1) + Num(x),
                xu^4 => Num(t) * (Num(t) * (Num(t) * Num(x) + 1) + Num(x)) + (Num(t) * Num(x) + 1),
            );
            fold = Val(true),
        )
        g2 = Symbolics.expand(g2)
        isequal(higher_unwrap(g2), higher_unwrap(g)) && return g
        g = g2
    end
    return g
end

function palindromic_L(p, t)
    d = Nemo.degree(p)
    h = d ÷ 2
    # Recurrence for x^k + x^{-k} in t = x - 1/x is not polynomial; build L from
    # the even reciprocal identity P(x) = x^h L(x - 1/x) for degree 4.
    if d == 4
        a = Rational{BigInt}(Nemo.coeff(p, 4))
        b = Rational{BigInt}(Nemo.coeff(p, 3))
        c = Rational{BigInt}(Nemo.coeff(p, 2))
        return a * (Num(t)^2 + 2) + b * Num(t) + c
    end
    # General even reciprocal: interpolate P(x)/x^h at t = x-1/x using the
    # positive root x = (t + sqrt(t^2+4))/2, then drop the nested radical by
    # rewriting in x+1/x only when the odd coefficients vanish.
    return nothing
end

function reciprocal_quadratic_primitive(t, k)
    iszero(k) && return t
    scale = sqrt(Num(abs(k)))
    return k > 0 ? asinh(scale * t) / scale : asin(scale * t) / scale
end

function regular_reciprocal_quartic(f, x, p, base)
    Nemo.degree(p) == 4 && iszero(Nemo.coeff(p, 3)) || return nothing
    isone(Nemo.leading_coefficient(p)) || return nothing
    rat = sqrt_rational_form(f, base, x)
    rat === nothing && return nothing
    z = Nemo.gen(parent(p))
    n = rat * (1 - z^4)
    isone(denominator(n)) || return nothing
    n = numerator(n)
    Nemo.degree(n) <= 4 || return nothing
    iszero(Nemo.coeff(n, 1)) && iszero(Nemo.coeff(n, 3)) || return nothing
    Nemo.coeff(n, 0) == Nemo.coeff(n, 4) || return nothing

    # The two summands use t = x/(1 ± x²); both substitutions are regular at zero.
    a = Rational{BigInt}(Nemo.coeff(p, 2))
    c = Rational{BigInt}(Nemo.coeff(n, 0))
    b = Rational{BigInt}(Nemo.coeff(n, 2)) / 2
    plus, minus = (c + b) / 2, (c - b) / 2
    u = Num(x)
    F = Num(0)
    if !iszero(plus)
        G = reciprocal_quadratic_primitive(u / (1 - u^2), a + 2)
        F += plus * ifelse(u^2 < 1, G, -G)
    end
    if !iszero(minus)
        F += minus * reciprocal_quadratic_primitive(u / (1 + u^2), a - 2)
    end
    return accept_higher_primitive(F, f, x)
end

function palindromic_reduce(f, x; useQQBar, max_residue_degree, depth)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    f0, radicals, _ = info
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    p = qq_poly(base, x)
    p === nothing && return nothing
    d = Nemo.degree(p)
    d >= 4 && iseven(d) || return nothing
    for i in 0:d
        Nemo.coeff(p, i) == Nemo.coeff(p, d - i) || return nothing
    end
    F = regular_reciprocal_quartic(f, x, p, base)
    F === nothing || return F
    t = fresh_higher_symbol(:t)
    L = palindromic_L(p, t)
    L === nothing && return nothing
    y_of = abs(Num(x)) * sqrt(L)
    dt_dx = 1 + 1 / Num(x)^2
    replacements = Dict{Any, Any}()
    for (radical, (_, exponent)) in radicals
        replacements[radical] = higher_unwrap(y_of^Int(numerator(exponent)))
    end
    g_x = Num(substitute(f0, replacements; fold = Val(true))) / dt_dx
    g_x = substitute(g_x, Dict(higher_unwrap(Num(x) - 1 / Num(x)) => t); fold = Val(true))
    g_x = Symbolics.simplify(g_x; expand = true)
    g_x = reduce_linear_in_x(g_x, x, t)
    back = Num(x) - 1 / Num(x)
    F_pos = palindromic_branch(g_x, f, x, t, back, true; useQQBar, max_residue_degree, depth)
    F_neg = palindromic_branch(g_x, f, x, t, back, false; useQQBar, max_residue_degree, depth)
    if F_pos !== nothing && F_neg !== nothing
        combined = ifelse(Num(x) >= 0, Num(F_pos), Num(F_neg))
        acc = accept_higher_primitive(combined, f, x)
        acc !== nothing && return acc
    end
    F_pos !== nothing && return F_pos
    return F_neg
end

function palindromic_branch(g_x, f, x, t, back, positive::Bool; useQQBar, max_residue_degree, depth)
    s = sqrt(Num(t)^2 + 4)
    xp = positive ? (Num(t) + s) / 2 : (Num(t) - s) / 2
    g = substitute(g_x, Dict(higher_unwrap(x) => higher_unwrap(xp)); fold = Val(true))
    abs_xp = positive ? xp : -xp
    g = substitute(g, Dict(higher_unwrap(abs(xp)) => higher_unwrap(abs_xp)); fold = Val(true))
    g = Symbolics.simplify(g; expand = true)
    vars = Symbolics.get_variables(higher_unwrap(g))
    any(v -> isequal(v, higher_unwrap(x)), vars) && return nothing
    F_t = try_higher_integrate(g, t; useQQBar, max_residue_degree, depth)
    F_t === nothing && return nothing
    F = substitute(Num(F_t), Dict(higher_unwrap(t) => back); fold = Val(true))
    pts = positive ? filter(>(0), higher_sample_points(f, x)) : filter(<(0), higher_sample_points(f, x))
    isempty(pts) && return F
    higher_deriv_matches(F, f, x, pts) && return F
    higher_deriv_matches(-Num(F), f, x, pts) && return -Num(F)
    return nothing
end

# ---------------------------------------------------------------------------
# Linear-factor substitution t = y / L
# ---------------------------------------------------------------------------

function linear_factor_substitution(f, x; useQQBar, max_residue_degree)
    found = find_radicals(higher_unwrap(f), higher_unwrap(x))
    found === nothing && return nothing
    integrand, radicals = found
    base, exponent = first(values(radicals))
    order = Int(denominator(exponent))
    all(((b, e),) -> isequal(b, base) && denominator(e) == order, values(radicals)) || return nothing
    P = qq_poly(base, x)
    P === nothing && return nothing
    order <= degree(P) <= order + 2 || return nothing
    t = fresh_higher_symbol(:t)
    T, u = polynomial_ring(Nemo.QQ, :t)
    R, z = polynomial_ring(T, :z)
    Pz = Nemo.change_base_ring(T, P; parent = R)
    for (L, multiplicity) in Nemo.factor(P)
        degree(L) == 1 || continue
        r = -Nemo.coeff(L, 0) / Nemo.coeff(L, 1)
        rQ = Rational{BigInt}(r)
        linear = z - T(r)
        # On the chart t = y/(x-r), cancel the common power of x-r.
        common = min(multiplicity, order)
        eq = Nemo.divexact(Pz, linear^common) - u^order * linear^(order - common)
        degree(eq) in (1, 2) || continue
        c, b = (Nemo.coeff(eq, j) for j in 0:1)
        if degree(eq) == 1
            parameters = (-poly_to_num(c, t) / poly_to_num(b, t),)
        else
            a = Nemo.coeff(eq, 2)
            disc = b^2 - 4a * c
            exact, square = Nemo.is_square_with_sqrt(disc)
            root = exact ? poly_to_num(square, t) : sqrt(poly_to_num(disc, t))
            parameters = ((-poly_to_num(b, t) + branch * root) / (2 * poly_to_num(a, t)) for branch in (1, -1))
        end
        back = real_nth_root(base, order) / (Num(x) - rQ)
        for parameter in parameters
            y = Num(t) * (parameter - rQ)
            replacements = Dict(radical => higher_unwrap(y^numerator(e)) for (radical, (_, e)) in radicals)
            replacements[higher_unwrap(x)] = higher_unwrap(parameter)
            g = Num(substitute(integrand, replacements; fold = Val(true))) * Symbolics.derivative(parameter, t)
            g = Symbolics.simplify(g; expand = true)
            F = integrate_existing_risch(g, t; useQQBar, max_residue_degree)
            F === nothing && (F = quadratic_euler_extended(g, t; max_residue_degree))
            candidate = finish_higher_subst(F, back, t, f, x)
            candidate === nothing || return candidate
        end
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Algebraic ansatz F = sum N_i(x) y_i for one or two square roots
# ---------------------------------------------------------------------------

function algebraic_sqrt_ansatz(f, x)
    xu = higher_unwrap(x)
    found = find_radicals(higher_unwrap(f), xu)
    found === nothing && return nothing
    integrand, radicals = found
    all(r -> denominator(last(r)) == 2, values(radicals)) || return nothing
    bases = unique(first.(values(radicals)))
    length(bases) <= 2 || return nothing
    ys = [fresh_higher_symbol(:y) for _ in bases]
    replacements = Dict(
        radical => ys[findfirst(isequal(base), bases)]^numerator(exponent)
            for (radical, (base, exponent)) in radicals
    )
    integrand = substitute(integrand, replacements; fold = Val(true))
    _, vars = polynomial_ring(Nemo.QQ, [Symbol(:y, j) for j in 1:(length(bases) + 1)])
    z = last(vars)
    roots = vars[1:(end - 1)]
    polys = [transform_symtree_to_mpoly(base, [xu], [z]) for base in bases]
    relations = [y^2 - p for (y, p) in zip(roots, polys)]
    rat = transform_symtree_to_mpoly(unwrap_const(integrand), [ys; xu], vars) // one(z)
    den = denominator(rat)
    # Clear P in d(z^j*y)/dz, then reduce each coefficient using y² = P.
    product = prod(polys)
    rhs = last(divrem(2product * numerator(rat), relations))
    maxdeg = length(bases) == 1 ? 6 : 3
    columns = typeof(z)[]
    basis = Num[]
    for (y, p, base) in zip(roots, polys, bases)
        other = Nemo.divexact(product, p)
        for j in 0:maxdeg
            m = z^j
            deriv = 2p * Nemo.derivative(m, z) + m * Nemo.derivative(p, z)
            push!(columns, last(divrem(den * y * other * deriv, relations)))
            push!(basis, Num(x)^j * sqrt(Num(base)))
        end
    end
    monomials = unique!(collect(Iterators.flatten(Nemo.monomials(p) for p in [rhs; columns])))
    M = Nemo.matrix(Nemo.QQ, [Nemo.coeff(p, m) for m in monomials, p in columns])
    target = Nemo.matrix(Nemo.QQ, length(monomials), 1, [Nemo.coeff(rhs, m) for m in monomials])
    ok, result = AbstractAlgebra.can_solve_with_solution(M, target; side = :right)
    ok || return nothing
    return sum(Rational{BigInt}(result[j, 1]) * term for (j, term) in enumerate(basis))
end

# ---------------------------------------------------------------------------
# Hermite reduction and logarithmic ansatz for square roots
# ---------------------------------------------------------------------------

function sqrt_rational_form(f, P, x)
    y = sqrt(Num(P))
    g = Symbolics.simplify(Num(f) * y; expand = true)
    rat = qq_rational(g, x)
    rat === nothing && return nothing
    return rat
end

function hermite_sqrt_reduce(f, x; useQQBar, max_residue_degree, depth)
    scope = higher_radical_scope(f, x, 2)
    scope === nothing && return nothing
    (; base, polynomial) = scope
    rat = sqrt_rational_form(f, base, x)
    rat === nothing && return nothing
    den = denominator(rat)
    Nemo.degree(den) > 0 || return nothing
    y = sqrt(Num(base))
    for (factor, multiplicity) in Nemo.factor(den)
        multiplicity >= 2 || continue
        rest = Nemo.divexact(den, factor^multiplicity)
        # Cancel the highest-order pole of f*y modulo its irreducible factor.
        scale = (1 - multiplicity) * polynomial * rest * Nemo.derivative(factor)
        isone(Nemo.gcd(scale, factor)) || continue
        num = Nemo.rem(numerator(rat) * Nemo.invmod(scale, factor), factor)
        algebraic = y * poly_to_num(num, x) / poly_to_num(factor, x)^(multiplicity - 1)
        remainder = Symbolics.simplify(Num(f) - Symbolics.derivative(algebraic, higher_unwrap(x)); expand = true)
        integral = try_higher_integrate(remainder, x; useQQBar, max_residue_degree, depth)
        integral === nothing || return algebraic + Num(integral)
    end
    return nothing
end

function log_sqrt_ansatz(f, x; maxdeg = 10)
    scope = higher_radical_scope(f, x, 2)
    scope === nothing && return nothing
    (; base, polynomial) = scope
    rat = sqrt_rational_form(f, base, x)
    rat === nothing && return nothing
    den = denominator(rat)
    candidates = [one(den), den]
    for (factor, multiplicity) in Nemo.factor(den)
        append!(candidates, (factor^k for k in 1:max(multiplicity + 4, 6)))
    end
    for D in unique(candidates)
        F = solve_log_sqrt_system(rat, base, polynomial, x, D; maxdeg)
        F === nothing || return F
    end
    return nothing
end

function solve_log_sqrt_system(rat, base, P, x, D; maxdeg)
    den = denominator(rat)
    z = Nemo.gen(parent(P))
    powers = [z^i for i in 0:(maxdeg + 5)]
    a = length(powers)
    b = maxdeg + 1
    denD = den * D
    Q = den * Nemo.derivative(D)
    Pder = Nemo.derivative(P)
    # The coefficients of (A + B*y)' minus (A + B*y) times
    # D'/D + λ*f must vanish separately in the 1 and y bases.
    a_der = [denD * Nemo.derivative(t) - Q * t for t in powers]
    b_der = [2P * a_der[j] + Pder * denD * powers[j] for j in 1:b]
    ratios = [D * numerator(rat) * t for t in powers]
    scales = (1, 2, 3, 4, 6, 8, 9, 12, 1 // 2, 1 // 3, 1 // 4, 1 // 6, 1 // 8, 1 // 9, 2 // 3, 3 // 2)
    for magnitude in scales, λ in (magnitude, -magnitude)
        first_row = [a_der; [-λ * ratios[j] for j in 1:b]]
        second_row = [[-2λ * r for r in ratios]; b_der]
        M = vcat(polynomial_columns(first_row), polynomial_columns(second_row))
        count, vectors = Nemo.nullspace(M)
        for i in 1:count
            A = parent(P)([vectors[j, i] for j in 1:a])
            B = parent(P)([vectors[a + j, i] for j in 1:b])
            iszero(B) && continue
            y = sqrt(Num(base))
            F = (log(abs(poly_to_num(A, x) + poly_to_num(B, x) * y)) - log(abs(poly_to_num(D, x)))) / λ
            accepted = accept_higher_primitive(F, Num(poly_to_num(numerator(rat), x)) / (poly_to_num(den, x) * y), x)
            accepted === nothing || return accepted
        end
    end
    return nothing
end

function polynomial_columns(polys)
    rows = maximum(Nemo.degree, polys) + 1
    return Nemo.matrix(Nemo.QQ, [Nemo.coeff(p, i) for i in 0:(rows - 1), p in polys])
end

# ---------------------------------------------------------------------------
# Residue-class units for elementary hyperelliptic and Kummer logarithms
# ---------------------------------------------------------------------------

function sqfree_split_signed(n::Integer)
    n == 0 && return 0, 0
    sgn = n < 0 ? -1 : 1
    n = abs(n)
    σ, d = 1, 1
    for (p, e) in Nemo.factor(Nemo.ZZ(n))
        σ *= Int(p)^(e ÷ 2)
        isodd(e) && (d *= Int(p))
    end
    return σ, sgn * d
end

function sqrt_residue_class(c)
    c = Nemo.QQ(c)
    n, m = Int(numerator(c)), Int(denominator(c))
    σ, d = sqfree_split_signed(n * m)
    return d, Nemo.QQ(σ, m)
end

function rational_square_root(c)
    square, root = Nemo.is_square_with_sqrt(Nemo.QQ(c))
    return square ? root : nothing
end

function integer_cube_root(z)
    r = Nemo.iroot(Nemo.ZZ(z), 3)
    return r^3 == z ? BigInt(r) : nothing
end

function rational_cube_root(q)
    q = Nemo.QQ(q)
    rn, rd = integer_cube_root(numerator(q)), integer_cube_root(denominator(q))
    (rn === nothing || rd === nothing) && return nothing
    return Nemo.QQ(rn, rd)
end

function radical_vanish_block(P, F, S, e, degrees)
    order = length(degrees)
    root = S
    k = 1
    while k < e
        k = min(2k, e)
        modulus = F^k
        inverse = Nemo.invmod(Nemo.rem(order * root^(order - 1), modulus), modulus)
        root = Nemo.rem(root - (root^order - P) * inverse, modulus)
    end
    modulus = F^e
    z = Nemo.gen(parent(P))
    columns = [Nemo.rem(z^j * root^(i - 1), modulus) for (i, d) in enumerate(degrees) for j in 0:d]
    return Nemo.matrix(base_ring(P), [Nemo.coeff(c, j) for j in 0:(Nemo.degree(modulus) - 1), c in columns])
end

function stack_kernel_blocks(blocks)
    count, vectors = Nemo.nullspace(reduce(vcat, blocks))
    return ([vectors[j, i] for j in axes(vectors, 1)] for i in 1:count)
end

function hyperelliptic_residue_classes(Rpoly, Dpoly, a)
    Dder = Nemo.derivative(Dpoly)
    classes = Dict{Int, Vector{Tuple{Any, Any, Any}}}()
    for (F0, mult) in Nemo.factor(Dpoly)
        mult == 1 || return nothing
        F = F0 * inv(Nemo.leading_coefficient(F0))
        if Nemo.degree(F) == 1
            α = -Nemo.coeff(F, 0)
            Rv, dDv, av = Nemo.evaluate(Rpoly, α), Nemo.evaluate(Dder, α), Nemo.evaluate(a, α)
            (Nemo.iszero(dDv) || Nemo.iszero(av)) && return nothing
            h = (Rv * Rv) / (dDv * dDv * av)
            d, sv = sqrt_residue_class(h)
            Nemo.iszero(sv) && return nothing
            S0 = parent(F)(Rv / (sv * d * dDv))
            push!(get!(classes, d, Tuple{Any, Any, Any}[]), (F, sv, S0))
        elseif Nemo.degree(F) == 2
            invm = Nemo.invmod(Nemo.rem(Dder * Dder * a, F), F)
            h = Nemo.rem(Rpoly * Rpoly * invm, F)
            if Nemo.degree(h) <= 0
                d, sv = sqrt_residue_class(Nemo.coeff(h, 0))
                S0 = Nemo.rem(Rpoly * Nemo.invmod(Nemo.rem(sv * d * Dder, F), F), F)
                push!(get!(classes, d, Tuple{Any, Any, Any}[]), (F, sv, S0))
            else
                b, c0 = Nemo.coeff(F, 1), Nemo.coeff(F, 0)
                e, s = sqrt_residue_class(b * b - 4 * c0)
                h0 = Nemo.coeff(h, 0)
                h1 = Nemo.degree(h) >= 1 ? Nemo.coeff(h, 1) : Nemo.QQ(0)
                A = h0 - h1 * b / 2
                Bq = h1 * s / 2
                nrm = rational_square_root(A * A - e * Bq * Bq)
                nrm === nothing && return nothing
                (!Nemo.iszero(A) && sign(nrm) != sign(A)) && (nrm = -nrm)
                Nemo.iszero(A + nrm) && (nrm = -nrm)
                p1 = (A + nrm) / 2
                d1, s1 = sqrt_residue_class(p1)
                z = gen(parent(F))
                τ = parent(F)(1 + Bq * b / (2 * p1 * s)) + parent(F)(Bq / (p1 * s)) * z
                S01 = Nemo.rem(Rpoly * Nemo.invmod(Nemo.rem(s1 * d1 * τ * Dder, F), F), F)
                d2, t = sqrt_residue_class(Nemo.QQ(d1 * e))
                (d1 < 0 && e < 0) && (t = -t)
                c = Bq * s1 * t / (2 * p1)
                S02 = Nemo.rem((t / (e * s)) * S01 * (parent(F)(b) + 2z), F)
                if c < 0
                    c, S02 = -c, -S02
                end
                push!(get!(classes, d1, Tuple{Any, Any, Any}[]), (F, s1, S01))
                Nemo.iszero(c) || push!(get!(classes, d2, Tuple{Any, Any, Any}[]), (F, c, S02))
            end
        else
            return nothing
        end
    end
    return classes
end

function search_hyperelliptic_unit(P, entries, d; Nmax = 6)
    K = Nemo.algebraic_closure(Nemo.QQ)
    Pp = Nemo.change_base_ring(K, P)
    R = parent(Pp)
    sd = sqrt(K(d))
    b = foldl(gcd, (abs(scale) for (_, scale, _) in entries))
    multiples = Int[]
    for (_, scale, _) in entries
        q = scale / b
        isone(denominator(q)) || return nothing
        push!(multiples, Int(numerator(q)))
    end
    for N in 1:Nmax
        powers = 2N .* multiples
        bound = sum(e * Nemo.degree(F) for (e, (F, _, _)) in zip(powers, entries))
        dp, dq = fld(bound, 2), fld(bound - Nemo.degree(P), 2)
        blocks = [
            radical_vanish_block(Pp, Nemo.change_base_ring(K, F), Nemo.change_base_ring(K, S) * sd, e, (dp, dq))
                for (e, (F, _, S)) in zip(powers, entries)
        ]
        for v in stack_kernel_blocks(blocks)
            p, q = R(v[1:(dp + 1)]), R(v[(dp + 2):end])
            iszero(q) && dq >= 0 && continue
            return (; N, b, p, q, multiples)
        end
    end
    return nothing
end

function real_axis_angle(coordinates_at, U, W, x, axis_poly, is_pole)
    iszero(axis_poly) && return nothing
    K = Nemo.algebraic_closure(Nemo.QQ)
    crossings = Tuple{Nemo.QQBarFieldElem, Bool}[]
    for r in unique(Nemo.roots(K, axis_poly))
        Nemo.isreal(r) && !is_pole(r) || continue
        coordinates = coordinates_at(r)
        coordinates === nothing && continue
        u, w = coordinates
        iszero(w) || continue
        iszero(u) && return nothing
        push!(crossings, (r, u < 0))
    end
    all(c -> !last(c), crossings) && return atan(W, U)
    all(last, crossings) && return atan(-W, -U)

    # Switch cuts between intersections on opposite rays. Both angles are smooth at the switch.
    sort!(crossings; by = first)
    principal, rotated = atan(W, U), atan(-W, -U)
    prev = first(crossings)
    angle = last(prev) ? rotated : principal
    offset = 0
    for crossing in Iterators.drop(crossings, 1)
        if last(crossing) != last(prev)
            threshold = (first(prev) + first(crossing)) / 2
            coordinates = coordinates_at(threshold)
            if coordinates !== nothing && !is_pole(threshold)
                w = last(coordinates)
                offset += (last(crossing) ? 1 : -1) * (w > 0 ? 1 : -1)
            end
            next_angle = last(crossing) ? rotated : principal
            angle = ifelse(Num(x) < Num(euler_coefficient(threshold)), angle, next_angle + offset * Num(π))
        end
        prev = crossing
    end
    return angle
end

function radical_pole_at(r, P, N, D)
    return iszero(Nemo.evaluate(D, r)) || (iszero(Nemo.evaluate(P, r)) && !iszero(Nemo.evaluate(N, r)))
end

function hyperelliptic_class_term(found, entries, d, P, Nn, Dd, y, x)
    (; N, b, p, q, multiples) = found
    scale = Rational{BigInt}(b / N)
    if d > 0
        G = prod(poly_to_num(F, x)^(N * m) for ((F, _, _), m) in zip(entries, multiples))
        U = substitute_euler(p, Num(x)) + substitute_euler(q, Num(x)) * y
        return scale * sqrt(Num(d)) * log(abs(U / G))
    end
    R = parent(P)
    real_part(poly) = R([Rational{BigInt}(real(c)) for c in Nemo.coefficients(poly)])
    delta = sqrt(base_ring(p)(-d))
    imag_part(poly) = R([Rational{BigInt}(imag(c) / delta) for c in Nemo.coefficients(poly)])
    Ap, Aq = real_part(p), real_part(q)
    Bp, Bq = imag_part(p), imag_part(q)
    U = poly_to_num(Ap, x) + poly_to_num(Aq, x) * y
    W = sqrt(Num(-d)) * (poly_to_num(Bp, x) + poly_to_num(Bq, x) * y)
    iszero(Bp) && iszero(Bq) && return Num(0)
    angle = real_axis_angle(U, W, x, Bp^2 - P * Bq^2, r -> radical_pole_at(r, P, Nn, Dd)) do r
        p = Nemo.evaluate(P, r)
        p < 0 && return nothing
        s = sqrt(p)
        return Nemo.evaluate(Ap, r) + Nemo.evaluate(Aq, r) * s,
            Nemo.evaluate(Bp, r) + Nemo.evaluate(Bq, r) * s
    end
    return angle === nothing ? nothing : -scale * angle
end

function hyperelliptic_log_part(f, x)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    _, radicals, _ = info
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    P = only(bases)
    a = qq_poly(P, x)
    a === nothing && return nothing
    Nemo.degree(a) >= 3 || return nothing
    rat = sqrt_rational_form(f, P, x)
    rat === nothing && return nothing
    Nn = rat isa Nemo.QQPolyRingElem ? rat : numerator(rat)
    Dd = rat isa Nemo.QQPolyRingElem ? one(Nn) : denominator(rat)
    Nemo.degree(Dd) <= 0 && return nothing
    classes = hyperelliptic_residue_classes(Nn, Dd, a)
    classes === nothing && return nothing
    y = sqrt(Num(P))
    F = Num(0)
    for d in sort(collect(keys(classes)))
        found = search_hyperelliptic_unit(a, classes[d], d)
        found === nothing && return nothing
        term = hyperelliptic_class_term(found, classes[d], d, a, Nn, Dd, y, x)
        term === nothing && return nothing
        F += term
    end
    return accept_higher_primitive(F, f, x)
end

function actual_cube_radical(f, x, P)
    found = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
    found === nothing && return cbrt(Num(P))
    _, radicals = found
    for (radical, (base, exponent)) in radicals
        exponent == 1 // 3 || continue
        bp = qq_poly(base, x)
        Pp = qq_poly(P, x)
        (bp === nothing || Pp === nothing) && continue
        bp == Pp && return Num(radical)
    end
    return cbrt(Num(P))
end

function qqbar_to_cube_coeff(c, γ)
    for k in 0:2
        r = qqbar_to_rational(c / γ^k)
        r === nothing || return r, k
    end
    return nothing
end

function cube_real_angle(U, W, x, coeffs, deg, P, Nn, Dd; signed_root)
    K = Nemo.algebraic_closure(Nemo.QQ)
    Pp = Nemo.change_base_ring(K, P)
    R = parent(Pp)
    n = deg + 1
    poly(block, γ) = R([K(c) * γ^k for (c, k) in @view coeffs[(block * n + 1):((block + 1) * n)]])
    γ = Nemo.root(K(2), 3)
    A, B, C = poly(0, γ), poly(1, γ), poly(2, γ)

    # W vanishes only when y = 0 or B = C*y. Take the field norm of B³ - P*C³.
    axis_poly = B^3 - Pp * C^3
    if any(c -> Nemo.degree(c) != 1, Nemo.coefficients(axis_poly))
        ω = Nemo.root_of_unity(K, 3)
        for shift in (γ * ω, γ * ω^2)
            axis_poly *= poly(1, shift)^3 - Pp * poly(2, shift)^3
        end
    end
    Q = parent(P)(Rational{BigInt}.(collect(Nemo.coefficients(axis_poly))))
    return real_axis_angle(U, W, x, P * Q, r -> radical_pole_at(r, P, Nn, Dd)) do r
        p = Pp(r)
        p < 0 && !signed_root && return nothing
        y = p < 0 ? -Nemo.root(-p, 3) : Nemo.root(p, 3)
        by, cy2 = B(r) * y, C(r) * y^2
        return 2A(r) - by - cy2, by - cy2
    end
end

function recognize_scaled_rational(cf, scale, expr; maxden = 64, tol = 1.0e-8)
    abs(scale) < 1.0e-14 && return nothing
    r = Base.rationalize(BigInt, cf / scale; tol)
    abs(denominator(r)) <= maxden || return nothing
    abs(Float64(r) * scale - cf) <= tol * max(1, abs(cf)) || return nothing
    return Num(Rational{BigInt}(r)) * expr
end

function recognize_cube_scale(c)
    cf = Float64(c)
    c2 = cbrt(2.0)
    c4 = cbrt(4.0)
    s3 = sqrt(3.0)
    candidates = (
        (1.0, Num(1)),
        (s3, sqrt(Num(3))),
        (c2, cbrt(Num(2))),
        (c4, cbrt(Num(4))),
        (s3 * c2, sqrt(Num(3)) * cbrt(Num(2))),
        (s3 * c4, sqrt(Num(3)) * cbrt(Num(4))),
        (s3 / c2, sqrt(Num(3)) / cbrt(Num(2))),
        (s3 / c4, sqrt(Num(3)) / cbrt(Num(4))),
        (1 / c2, 1 / cbrt(Num(2))),
        (1 / c4, 1 / cbrt(Num(4))),
    )
    for (scale, expr) in candidates
        rec = recognize_scaled_rational(cf, scale, expr)
        rec !== nothing && return rec
    end
    return nothing
end

function fit_cube_real_form(A, B, C, y, f, x, coeffs, deg, P, Nn, Dd)
    v = A + B * y + C * y^2
    U = A - B * y / 2 - C * y^2 / 2
    W = (sqrt(Num(3)) / 2) * (B * y - C * y^2)
    l1 = log(abs(v))
    l2 = (1 // 2) * log(Symbolics.simplify(U^2 + W^2; expand = true))
    pieces = (l1, l2, atan(W, U))
    pts = Float64[]
    for pt in higher_sample_points(f, x)
        push!(pts, pt)
    end
    for pt in (0.3, 0.5, 0.8, 1.1, 1.4, 1.7, 2.0)
        pt in pts || push!(pts, pt)
    end
    M = zeros(Float64, 0, 3)
    rhs = Float64[]
    ds = [Symbolics.derivative(Num(pc), higher_unwrap(x)) for pc in pieces]
    for pt in pts
        try
            row = Float64[Float64(real(evaluate_higher_numeric(d, x, pt))) for d in ds]
            fv = Float64(real(evaluate_higher_numeric(f, x, pt)))
            all(isfinite, row) && isfinite(fv) || continue
            M = vcat(M, reshape(row, 1, 3))
            push!(rhs, fv)
        catch
        end
    end
    size(M, 1) < 3 && return nothing
    G = Matrix{Float64}(transpose(M) * M)
    b = Vector{Float64}(transpose(M) * rhs)
    exact_G = Nemo.matrix(Nemo.QQ, Rational{BigInt}.(G))
    exact_b = Nemo.matrix(Nemo.QQ, length(b), 1, Rational{BigInt}.(b))
    ok, coeffs_fit = AbstractAlgebra.can_solve_with_solution(exact_G, exact_b; side = :right)
    ok || return nothing
    sol = [Float64(coeffs_fit[j, 1]) for j in 1:length(b)]
    cs = [recognize_cube_scale(c) for c in sol]
    any(c -> c === nothing, cs) && return nothing
    F = cs[1] * pieces[1] + cs[2] * pieces[2] + cs[3] * pieces[3]
    accepted = accept_higher_primitive(F, f, x)
    accepted === nothing && return nothing
    isequal(cs[3], 0) && return accepted
    signed_root = operation(higher_unwrap(y)) === cbrt
    angle = cube_real_angle(U, W, x, coeffs, deg, P, Nn, Dd; signed_root)
    angle === nothing && return nothing
    return isequal(angle, pieces[3]) ? accepted : accept_higher_primitive(cs[1] * l1 + cs[2] * l2 + cs[3] * angle, f, x)
end

function cube_kernel_polys(v, deg, x; cube_field = false)
    if cube_field
        γ = Nemo.root(Nemo.algebraic_closure(Nemo.QQ)(2), 3)
        exact = Tuple{Rational{BigInt}, Int}[]
        for c in v
            rc = qqbar_to_cube_coeff(c, γ)
            rc === nothing && return nothing
            push!(exact, rc)
        end
    else
        exact = [(Rational{BigInt}(c), 0) for c in v]
    end
    scales = (Num(1), cbrt(Num(2)), cbrt(Num(4)))
    coeffs = [r * scales[k + 1] for (r, k) in exact]
    A = sum(coeffs[j + 1] * Num(x)^j for j in 0:deg)
    B = sum(coeffs[deg + 1 + j + 1] * Num(x)^j for j in 0:deg)
    C = sum(coeffs[2 * (deg + 1) + j + 1] * Num(x)^j for j in 0:deg)
    return A, B, C, exact
end

function cube_is_rational_only(B, C)
    return isequal(Symbolics.simplify(Num(B); expand = true), 0) &&
        isequal(Symbolics.simplify(Num(C); expand = true), 0)
end

function try_cube_divisor_qq(f, P, y, Nn, Dd, x; maxN = 6, maxdeg = 8)
    Pp = qq_poly(P, x)
    Pp === nothing && return nothing
    R = parent(Pp)
    places = Tuple{Any, Any, Int}[]
    for (F0, mult) in Nemo.factor(Dd)
        F = F0 * inv(Nemo.leading_coefficient(F0))
        Nemo.degree(F) == 1 || return nothing
        α = -Nemo.coeff(F, 0)
        rt = rational_cube_root(Nemo.evaluate(Pp, α))
        rt === nothing && return nothing
        push!(places, (F, R(rt), mult))
    end
    isempty(places) && return nothing
    for N in 1:maxN
        for deg in 0:min(maxdeg, N * Nemo.degree(Dd) + 3)
            blocks = [radical_vanish_block(Pp, F, S, N * mult, (deg, deg, deg)) for (F, S, mult) in places]
            ker = stack_kernel_blocks(blocks)
            for v in ker
                polys = cube_kernel_polys(v, deg, x; cube_field = false)
                polys === nothing && continue
                A, B, C, coeffs = polys
                cube_is_rational_only(B, C) && continue
                Ftry = fit_cube_real_form(A, B, C, y, f, x, coeffs, deg, Pp, Nn, Dd)
                Ftry !== nothing && return Ftry
            end
        end
    end
    return nothing
end

function try_cube_divisor_qqbar(f, P, y, Nn, Dd, x; maxN = 4, maxdeg = 6)
    K = Nemo.algebraic_closure(Nemo.QQ)
    R, z = polynomial_ring(K, :z)
    Pq = qq_poly(P, x)
    Pp = Nemo.change_base_ring(K, Pq)
    Dp = Nemo.change_base_ring(K, Dd)
    rts = unique(Nemo.roots(K, Dp))
    isempty(rts) && return nothing
    length(rts) > 3 && return nothing
    places = Tuple{Any, Vector{Any}}[]
    T, t = polynomial_ring(K, :t)
    for α in rts
        croots = Nemo.roots(K, t^3 - Pp(α))
        isempty(croots) && return nothing
        push!(places, (α, croots))
    end
    combos = Iterators.product([1:length(p[2]) for p in places]...)
    for N in 1:maxN
        for deg in 0:min(maxdeg, 2N + 3)
            for combo in combos
                blocks = Any[]
                ok = true
                for (i, (α, croots)) in enumerate(places)
                    try
                        push!(blocks, radical_vanish_block(Pp, z - α, R(croots[combo[i]]), N, (deg, deg, deg)))
                    catch
                        ok = false
                        break
                    end
                end
                ok || continue
                ker = stack_kernel_blocks(blocks)
                for v in ker
                    all(Nemo.isreal, v) || continue
                    polys = cube_kernel_polys(v, deg, x; cube_field = true)
                    polys === nothing && continue
                    A, B, C, coeffs = polys
                    cube_is_rational_only(B, C) && continue
                    Ftry = fit_cube_real_form(A, B, C, y, f, x, coeffs, deg, Pq, Nn, Dd)
                    Ftry !== nothing && return Ftry
                end
            end
        end
    end
    return nothing
end

function cube_divisor_log(f, x)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    _, radicals, _ = info
    dens = unique(denominator(e) for (_, e) in values(radicals))
    length(dens) == 1 || return nothing
    only(dens) == 3 || return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    P = only(bases)
    y = actual_cube_radical(f, x, P)
    g = Symbolics.simplify(Num(f) * y; expand = true)
    rat = qq_rational(g, x)
    rat === nothing && return nothing
    Nn = rat isa Nemo.QQPolyRingElem ? rat : numerator(rat)
    Dd = rat isa Nemo.QQPolyRingElem ? one(Nn) : denominator(rat)
    Nemo.degree(Dd) <= 0 && return nothing
    F = try_cube_divisor_qq(f, P, y, Nn, Dd, x)
    F !== nothing && return F
    return try_cube_divisor_qqbar(f, P, y, Nn, Dd, x)
end

# ---------------------------------------------------------------------------
# Main driver
# ---------------------------------------------------------------------------

function integrate_higher_radicals(
        f, x; useQQBar::Bool = false, max_residue_degree::Integer = 4, depth::Int = 0
    )
    depth >= _HIGHER_RADICAL_MAX_DEPTH && return nothing
    xu = higher_unwrap(x)
    SymbolicUtils.issym(xu) || return nothing
    fu = higher_unwrap(f)
    if iszero(depth)
        has_higher_polynomial_radical(fu, xu) || return nothing
        # Symbolics temporarily replaces product arguments during differentiation.
        u = fresh_higher_symbol(:radical)
        local_f = substitute_risch_coordinate(fu, xu, u)
        F = try_higher_radical_reductions(local_f, u; useQQBar, max_residue_degree, depth)
        F === nothing && return nothing
        return substitute_risch_coordinate(F, u, xu)
    end
    found = find_radicals(fu, xu)
    if found !== nothing
        _, radicals = found
        for (base, _) in values(radicals)
            d = cheap_poly_degree(base, xu)
            d !== nothing && d > _HIGHER_RADICAL_MAX_DEGREE && return nothing
        end
    end
    return try_higher_radical_reductions(fu, xu; useQQBar, max_residue_degree, depth)
end

function try_higher_radical_reductions(f, x; useQQBar, max_residue_degree, depth)
    attempts = (
        () -> higher_derivative_factor(f, x; useQQBar, max_residue_degree),
        () -> algebraic_sqrt_ansatz(f, x),
        () -> reduce_perfect_power_radicand(f, x; useQQBar, max_residue_degree, depth),
        () -> linear_factor_substitution(f, x; useQQBar, max_residue_degree),
        () -> monomial_reduce(f, x; useQQBar, max_residue_degree, depth),
        () -> chebyshev_binomial(f, x; useQQBar, max_residue_degree, depth),
        () -> hyperelliptic_log_part(f, x),
        () -> shift_perfect_power(f, x; useQQBar, max_residue_degree, depth),
        () -> palindromic_reduce(f, x; useQQBar, max_residue_degree, depth),
        () -> reduce_square_factor(f, x; useQQBar, max_residue_degree, depth),
        () -> hermite_sqrt_reduce(f, x; useQQBar, max_residue_degree, depth),
        () -> log_sqrt_ansatz(f, x),
        () -> generalized_chebyshev(f, x; useQQBar, max_residue_degree, depth),
        () -> iszero(depth) ? cube_divisor_log(f, x) : nothing,
        () -> integrate_higher_termwise(f, x; useQQBar, max_residue_degree, depth),
    )
    for attempt in attempts
        F = try
            attempt()
        catch err
            @debug "higher radical attempt failed" err
            nothing
        end
        acc = accept_higher_primitive(F, f, x)
        acc !== nothing && return higher_unwrap(acc)
    end
    return nothing
end
