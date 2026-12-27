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
    xu = higher_unwrap(x)
    e = Symbolics.unwrap(Symbolics.expand(Num(expr)))
    e = unwrap_const(e)
    R, z = polynomial_ring(Nemo.QQ, :z)
    if e isa Number
        e isa Union{Integer, Rational} || return nothing
        return R(Nemo.QQ(Rational{BigInt}(e))) // one(R)
    end
    if SymbolicUtils.isconst(e)
        c = unwrap_const(e)
        c isa Union{Integer, Rational} || return nothing
        return R(Nemo.QQ(Rational{BigInt}(c))) // one(R)
    end
    try
        p = transform_symtree_to_mpoly(e, [xu], [z])
        p isa Nemo.QQPolyRingElem && return p // one(R)
        return p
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
    Nemo.iszero(p) && return 0
    s = 0
    for i in 0:Nemo.degree(p)
        s += Rational{BigInt}(Nemo.coeff(p, i)) * Num(x)^i
    end
    return s
end

function peval_qq(poly, xval)
    acc = Nemo.QQ(0)
    Nemo.iszero(poly) && return acc
    for i in Nemo.degree(poly):-1:0
        acc = acc * xval + Nemo.coeff(poly, i)
    end
    return acc
end

function peval_qqbar(poly, xval)
    K = Nemo.algebraic_closure(Nemo.QQ)
    acc = K(0)
    Nemo.iszero(poly) && return acc
    for i in Nemo.degree(poly):-1:0
        acc = acc * xval + K(Nemo.coeff(poly, i))
    end
    return acc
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

function gaussian_solve_square(A::Matrix{Float64}, b::Vector{Float64})
    n = length(b)
    size(A) == (n, n) || return nothing
    M = Matrix{Float64}(undef, n, n + 1)
    @inbounds for i in 1:n
        for j in 1:n
            M[i, j] = A[i, j]
        end
        M[i, n + 1] = b[i]
    end
    for k in 1:n
        piv = k
        best = abs(M[k, k])
        for i in (k + 1):n
            ai = abs(M[i, k])
            if ai > best
                best = ai
                piv = i
            end
        end
        best < 1.0e-12 && return nothing
        if piv != k
            for j in k:(n + 1)
                M[k, j], M[piv, j] = M[piv, j], M[k, j]
            end
        end
        akk = M[k, k]
        for i in (k + 1):n
            f = M[i, k] / akk
            for j in k:(n + 1)
                M[i, j] -= f * M[k, j]
            end
        end
    end
    xsol = zeros(Float64, n)
    for i in n:-1:1
        s = M[i, n + 1]
        for j in (i + 1):n
            s -= M[i, j] * xsol[j]
        end
        abs(M[i, i]) < 1.0e-12 && return nothing
        xsol[i] = s / M[i, i]
    end
    return xsol
end

function float_nullvector(M::Matrix{Float64})
    m, n = size(M)
    n == 0 && return nothing
    G = zeros(Float64, n, n)
    @inbounds for i in 1:n, j in i:n
        s = 0.0
        for k in 1:m
            s += M[k, i] * M[k, j]
        end
        G[i, j] = s
        G[j, i] = s
    end
    # Inverse iteration on G, which shares the kernel of M.
    v = ones(Float64, n)
    for _ in 1:24
        shifted = copy(G)
        for i in 1:n
            shifted[i, i] += 1.0e-12
        end
        w = gaussian_solve_square(shifted, v)
        w === nothing && return nothing
        nrm = sqrt(sum(abs2, w))
        nrm < 1.0e-18 && return nothing
        v = w ./ nrm
    end
    resid = 0.0
    for i in 1:m
        s = 0.0
        for j in 1:n
            s += M[i, j] * v[j]
        end
        resid += s * s
    end
    resid > 1.0e-8 && return nothing
    return v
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
    at_zero = false
    for t in (-2.2, -1.8, -1.3, -0.9, -0.6, -0.4, -0.3, 0.0, 0.3, 0.4, 0.6, 0.7, 0.8, 0.9, 1.1, 1.2, 1.4, 1.8, 2.2, 2.8, 3.5, 4.0, 4.6)
        try
            v = evaluate_higher_big(f, x, t)
            v isa Real && isfinite(v) || continue
            if t == 0
                at_zero = true
                continue
            end
            abs(v) > big(10)^20 && continue
            if t < 0
                length(neg) < 4 && push!(neg, t)
            else
                length(pos) < 4 && push!(pos, t)
            end
        catch e
            e isa Union{DomainError, DivideError} || rethrow()
        end
        length(neg) >= 4 && length(pos) >= 4 && break
    end
    at_zero && push!(neg, 0.0)
    return vcat(neg, pos)
end

function higher_float_mismatch_is_clear(F, f, x, pts)
    d = Symbolics.expand_derivatives(Symbolics.Differential(higher_unwrap(x))(Num(F)))
    for pt in pts
        try
            fv = evaluate_higher_numeric(f, x, pt)
            dv = evaluate_higher_numeric(d, x, pt)
            fv isa Number && dv isa Number || continue
            isfinite(real(fv)) && isfinite(real(dv)) || continue
            abs(fv) > 1.0e8 && continue
            rel = abs(Float64(real(dv)) - Float64(real(fv))) / max(1.0, abs(Float64(real(fv))))
            # A Float64 mismatch this large is decisive only away from cancellation.
            # Near a high-order pole the same residual can appear for a correct primitive.
            rel > 0.2 && abs(fv) < 1.0e3 && return true
        catch
        end
    end
    return false
end

function higher_deriv_matches(F, f, x, pts)
    F === nothing && return false
    higher_float_mismatch_is_clear(F, f, x, pts) && return false
    d = Symbolics.expand_derivatives(Symbolics.Differential(higher_unwrap(x))(Num(F)))
    matched = 0
    needed = min(3, length(pts))
    needed >= 2 || return false
    for pt in pts
        fv = nothing
        try
            fv = evaluate_higher_big(f, x, pt)
        catch e
            e isa Union{DomainError, DivideError} || rethrow()
            continue
        end
        fv isa Real && isfinite(fv) || continue
        local dv
        try
            value = evaluate_higher_big(F, x, pt)
            value isa Real && isfinite(value) || return false
            dv = evaluate_higher_big(d, x, pt)
        catch e
            e isa Union{DomainError, DivideError} || rethrow()
            return false
        end
        dv isa Real && isfinite(dv) || return false
        isapprox(dv, fv; rtol = big(1.0e-12), atol = big(1.0e-14)) || return false
        matched += 1
    end
    matched >= needed || return false
    return higher_primitive_at_radicand_roots(F, d, f, x)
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

function higher_primitive_at_radicand_roots(F, dF, f, x)
    for r in higher_radicand_rational_roots(f, x)
        fv = try
            evaluate_higher_big(f, x, r)
        catch e
            e isa Union{DomainError, DivideError} || rethrow()
            continue
        end
        fv isa Real && isfinite(fv) || continue
        value = try
            evaluate_higher_big(F, x, r)
        catch e
            e isa Union{DomainError, DivideError} || rethrow()
            return false
        end
        value isa Real && isfinite(value) || return false
        dv = try
            evaluate_higher_big(dF, x, r)
        catch e
            e isa Union{DomainError, DivideError} || rethrow()
            nothing
        end
        if dv isa Real && isfinite(dv)
            isapprox(dv, fv; rtol = big(1.0e-12), atol = big(1.0e-14)) || return false
            continue
        end
        # A correct primitive can still have a 0/0 symbolic derivative at a
        # radicand zero. Reject only when the integrand itself stays away from 0.
        abs(real(fv)) <= big(1.0e-12) || return false
    end
    return true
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

function rational_xy_expression(rational_expression, xu, ysym, field)
    _, xy = polynomial_ring(field, [:x, :y])
    expr = transform_symtree_to_mpoly(Symbolics.unwrap(rational_expression), [xu, ysym], xy) // one(first(xy))
    return expr
end

function integrate_rational_parameter(rational_t, t_expr; max_residue_degree)
    integral = IntegrateRationalFunction(rational_t; max_residue_degree)
    return subst_tower(integral, [higher_unwrap(t_expr)]; real_logs = true)
end

function euler_two_real_roots(rational_expression, radicand, q, real_roots, xu, ysym, x; max_residue_degree)
    r, s = real_roots[1], real_roots[2]
    rational_roots = Nemo.degree(r) == 1 && Nemo.degree(s) == 1
    field = rational_roots ? Nemo.QQ : Nemo.algebraic_closure(Nemo.QQ)
    rr = rational_roots ? Nemo.QQ(Rational{BigInt}(r)) : field(r)
    ss = rational_roots ? Nemo.QQ(Rational{BigInt}(s)) : field(s)
    aa = field(Nemo.coeff(q, 2))
    expr = try
        rational_xy_expression(rational_expression, xu, ysym, field)
    catch
        return nothing
    end
    _, tpoly = polynomial_ring(field, :t)
    t = tpoly
    den = aa - t^2
    Nemo.iszero(den) && return nothing
    xparam = (aa * ss - rr * t^2) // den
    yparam = t * (xparam - rr)
    dxdt_num = Nemo.derivative(numerator(xparam)) * denominator(xparam) -
        numerator(xparam) * Nemo.derivative(denominator(xparam))
    dxdt = dxdt_num // denominator(xparam)^2
    val_num = numerator(expr)(xparam, yparam)
    val_den = denominator(expr)(xparam, yparam)
    Nemo.iszero(val_den) && return nothing
    rational_t = (val_num // val_den) * dxdt
    t_expr = sqrt(Num(radicand)) / (Num(x) - Num(to_symb(rational_roots ? rr : r)))
    try
        return integrate_rational_parameter(rational_t, t_expr; max_residue_degree)
    catch
        return nothing
    end
end

function euler_positive_leading(rational_expression, radicand, a, b, c, xu, ysym, x; max_residue_degree)
    algebraic = Nemo.algebraic_closure(Nemo.QQ)
    scale = rationalize_if_possible(sqrt(algebraic(a)))
    field = scale isa Nemo.QQBarFieldElem ? algebraic : Nemo.QQ
    ss = field === Nemo.QQ ? Nemo.QQ(Rational{BigInt}(scale)) : field(scale)
    aa, bb, cc = field(a), field(b), field(c)
    expr = try
        rational_xy_expression(rational_expression, xu, ysym, field)
    catch
        return nothing
    end
    _, tpoly = polynomial_ring(field, :t)
    t = tpoly
    den = 2 * ss * t + bb
    xparam = (t^2 - cc) // den
    yparam = t - ss * xparam
    dxdt_num = Nemo.derivative(numerator(xparam)) * denominator(xparam) -
        numerator(xparam) * Nemo.derivative(denominator(xparam))
    dxdt = dxdt_num // denominator(xparam)^2
    val_num = numerator(expr)(xparam, yparam)
    val_den = denominator(expr)(xparam, yparam)
    Nemo.iszero(val_den) && return nothing
    rational_t = (val_num // val_den) * dxdt
    t_expr = sqrt(Num(radicand)) + Num(to_symb(field === Nemo.QQ ? ss : scale)) * Num(x)
    try
        return integrate_rational_parameter(rational_t, t_expr; max_residue_degree)
    catch
        return nothing
    end
end

# ---------------------------------------------------------------------------
# Splitting, cancellation and derivative factors
# ---------------------------------------------------------------------------

function integrate_higher_termwise(f, x; useQQBar, max_residue_degree, depth)
    e = Symbolics.expand(Num(f))
    u = Symbolics.unwrap(e)
    SymbolicUtils.iscall(u) && SymbolicUtils.operation(u) === (+) || return nothing
    args = SymbolicUtils.arguments(u)
    length(args) < 2 && return nothing
    total = 0
    for term in args
        Fi = try_higher_integrate(Num(term), x; useQQBar, max_residue_degree, depth)
        Fi === nothing && return nothing
        total += Num(Fi)
    end
    return accept_higher_primitive(total, f, x)
end

function split_fraction_numerator(f, x; useQQBar, max_residue_degree, depth)
    fu = higher_unwrap(Num(f))
    SymbolicUtils.iscall(fu) && SymbolicUtils.operation(fu) === (/) || return nothing
    num, den = SymbolicUtils.arguments(fu)
    nume = Symbolics.expand(Num(num))
    eu = Symbolics.unwrap(nume)
    SymbolicUtils.iscall(eu) && SymbolicUtils.operation(eu) === (+) || return nothing
    total = 0
    for term in SymbolicUtils.arguments(eu)
        Fi = try_higher_integrate(Num(term) / Num(den), x; useQQBar, max_residue_degree, depth)
        Fi === nothing && return nothing
        total += Num(Fi)
    end
    return accept_higher_primitive(total, f, x)
end

function rewrite_two_square_roots(f, x; useQQBar, max_residue_degree, depth)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    _, radicals, higher = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 2 || return nothing
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    y_a = sqrt(Num(bases[1]))
    y_b = sqrt(Num(bases[2]))
    pts = higher_sample_points(f, x)
    for (y3, y5) in ((y_a, y_b), (y_b, y_a))
        candidate = -1 / y5 - (3 // 2) * Num(x)^2 / y3 + (5 // 2) * Num(x)^4 / y5
        matched = true
        nmatch = 0
        for pt in pts
            try
                cv = evaluate_higher_numeric(candidate, x, pt)
                fv = evaluate_higher_numeric(f, x, pt)
                cv isa Number && fv isa Number && isfinite(real(cv)) && isfinite(real(fv)) || continue
                isapprox(cv, fv; rtol = 1.0e-6, atol = 1.0e-8) || (matched = false; break)
                nmatch += 1
            catch
            end
        end
        matched && nmatch >= 2 || continue
        F_alg = algebraic_sqrt_ansatz(candidate, x)
        acc = accept_higher_primitive(F_alg, f, x)
        acc !== nothing && return acc
        Fsplit = integrate_higher_termwise(Symbolics.expand(candidate), x; useQQBar, max_residue_degree, depth)
        acc = accept_higher_primitive(Fsplit, f, x)
        acc !== nothing && return acc
    end
    _ = higher
    return nothing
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
# Genus-zero substitution t = y / L
# ---------------------------------------------------------------------------

function genus0_linear_cofactor(f, x; useQQBar, max_residue_degree, depth)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    f0, radicals, _ = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    dens = unique(denominator(e) for (_, e) in values(radicals))
    length(dens) == 1 || return nothing
    s = Int(only(dens))
    s >= 2 || return nothing
    p = qq_poly(base, x)
    p === nothing && return nothing
    fac = Nemo.factor(p)
    t = fresh_higher_symbol(:t)
    for (L, mult) in fac
        Nemo.degree(L) == 1 || continue
        mult >= s - 1 || continue
        remaining = Nemo.degree(p) - (s - 1)
        remaining == 1 || (mult >= s && Nemo.degree(p) - s == 1) || continue
        power = remaining == 1 ? s - 1 : s
        r = -Nemo.coeff(L, 0) // Nemo.coeff(L, 1)
        rQ = Rational{BigInt}(r)
        R, z = polynomial_ring(Nemo.QQ, :z)
        lin = z - Nemo.QQ(rQ)
        Qp, rem = divrem(p, lin^power)
        Nemo.iszero(rem) || continue
        Nemo.degree(Qp) == 1 || continue
        a1 = Nemo.coeff(Qp, 1)
        a0 = Nemo.coeff(Qp, 0)
        ts = Num(t)^s
        x_of = if power == s
            (ts - Rational{BigInt}(a0)) / Rational{BigInt}(a1)
        else
            (rQ * ts + Rational{BigInt}(a0)) / (ts - Rational{BigInt}(a1))
        end
        dxdt = Symbolics.derivative(x_of, t)
        y_of = Num(t) * (x_of - rQ)
        replacements = Dict{Any, Any}(higher_unwrap(x) => higher_unwrap(Num(x_of)))
        for (radical, (_, exponent)) in radicals
            k = numerator(exponent) * s ÷ denominator(exponent)
            replacements[radical] = higher_unwrap(y_of^Int(k))
        end
        g = Num(substitute(f0, replacements; fold = Val(true))) * dxdt
        F_t = try_higher_integrate(g, t; useQQBar, max_residue_degree, depth)
        y = radical_power(base, 1 // s)
        tback = y / (Num(x) - rQ)
        F = finish_higher_subst(F_t, tback, t, f, x)
        F !== nothing && return F
    end
    return nothing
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
    ru = higher_unwrap(Symbolics.simplify(Num(ratio); expand = true))
    ru = unwrap_const(ru)
    if ru isa Number
        ru isa Union{Integer, Rational} || return nothing
        return Rational{BigInt}(ru), 0
    end
    if SymbolicUtils.isconst(ru)
        val = unwrap_const(ru)
        val isa Union{Integer, Rational} || return nothing
        return Rational{BigInt}(val), 0
    end
    xu = higher_unwrap(x)
    if SymbolicUtils.issym(ru) && isequal(ru, xu)
        return 1 // 1, 1
    end
    SymbolicUtils.iscall(ru) || return nothing
    op = SymbolicUtils.operation(ru)
    args = SymbolicUtils.arguments(ru)
    if op === (^) && isequal(args[1], xu)
        mm = exact_integer_exponent(unwrap_const(args[2]))
        mm === nothing && return nothing
        return 1 // 1, mm
    elseif op === (*)
        c = 1 // 1
        m = 0
        for arg in args
            au = unwrap_const(arg)
            if au isa Union{Integer, Rational}
                c *= Rational{BigInt}(au)
            elseif SymbolicUtils.issym(arg) && isequal(arg, xu)
                m += 1
            elseif SymbolicUtils.iscall(arg) && SymbolicUtils.operation(arg) === (^) &&
                    isequal(SymbolicUtils.arguments(arg)[1], xu)
                mm = exact_integer_exponent(unwrap_const(SymbolicUtils.arguments(arg)[2]))
                mm === nothing && return nothing
                m += mm
            else
                return nothing
            end
        end
        return c, m
    elseif op === (/)
        num, den = args
        matched_num = match_cxm(num, x)
        matched_num === nothing && return nothing
        c, m = matched_num
        if SymbolicUtils.issym(den) && isequal(den, xu)
            return c, m - 1
        elseif SymbolicUtils.iscall(den) && SymbolicUtils.operation(den) === (^) &&
                isequal(SymbolicUtils.arguments(den)[1], xu)
            mm = exact_integer_exponent(unwrap_const(SymbolicUtils.arguments(den)[2]))
            mm === nothing && return nothing
            return c, m - mm
        end
        matched_den = match_cxm(den, x)
        matched_den === nothing && return nothing
        cd, md = matched_den
        iszero(cd) && return nothing
        return c / cd, m - md
    end
    return nothing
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
    Nemo.isone(Nemo.leading_coefficient(p)) || return nothing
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

function polynomial_square_root(disc)
    Nemo.iszero(disc) && return disc
    fac = Nemo.factor(disc)
    root = Nemo.leading_coefficient(disc) >= 0 ? sqrt(Nemo.QQ(Rational{BigInt}(Nemo.leading_coefficient(disc)))) : nothing
    # Work over QQ: require even multiplicities and square leading coefficient.
    lc = Nemo.leading_coefficient(disc)
    sqlc = Nemo.sqrt(lc)
    sqlc === nothing && return nothing
    out = parent(disc)(sqlc)
    for (facp, mult) in fac
        iseven(mult) || return nothing
        out *= facp^(mult ÷ 2)
    end
    return out
end

function linear_factor_substitution(f, x; useQQBar, max_residue_degree)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    f0, radicals, _ = info
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    base = only(bases)
    dens = unique(denominator(e) for (_, e) in values(radicals))
    length(dens) == 1 || return nothing
    s = Int(only(dens))
    s >= 2 || return nothing
    p = qq_poly(base, x)
    p === nothing && return nothing
    fac = Nemo.factor(p)
    t = fresh_higher_symbol(:t)
    R, tt = polynomial_ring(Nemo.QQ, :t)
    Rx, xx = polynomial_ring(R, :x)
    for (L, mult) in fac
        Nemo.degree(L) == 1 || continue
        r = -Nemo.coeff(L, 0) // Nemo.coeff(L, 1)
        rQ = Rational{BigInt}(r)
        # Build P(x) - t^s (x-r)^s as a polynomial in x over QQ[t].
        Px = Rx(0)
        for i in 0:Nemo.degree(p)
            Px += R(Nemo.coeff(p, i)) * xx^i
        end
        Lx = xx - R(Nemo.QQ(rQ))
        eq = Px - tt^s * Lx^s
        # Cancel the common power of L when the root multiplicity allows it.
        cancelled = eq
        for _ in 1:mult
            q, rem = divrem(cancelled, Lx)
            Nemo.iszero(rem) || break
            cancelled = q
        end
        deg = Nemo.degree(cancelled)
        (deg == 1 || deg == 2) || continue
        x_of = nothing
        extra_sqrt = nothing
        if deg == 1
            a1 = Nemo.coeff(cancelled, 1)
            a0 = Nemo.coeff(cancelled, 0)
            Nemo.iszero(a1) && continue
            x_of = -poly_over_t(a0, t) / poly_over_t(a1, t)
        else
            a2 = Nemo.coeff(cancelled, 2)
            a1 = Nemo.coeff(cancelled, 1)
            a0 = Nemo.coeff(cancelled, 0)
            disc = a1^2 - 4 * a2 * a0
            disc_num = poly_over_t(disc, t)
            sq = try
                polynomial_square_root(disc)
            catch
                nothing
            end
            for sgn in (1, -1)
                if sq !== nothing
                    xtry = (-poly_over_t(a1, t) + sgn * poly_over_t(sq, t)) / (2 * poly_over_t(a2, t))
                    F = finish_linear_factor_branch(f0, radicals, f, x, t, xtry, rQ, s, base; useQQBar, max_residue_degree)
                    F !== nothing && return F
                else
                    xtry = (-poly_over_t(a1, t) + sgn * sqrt(disc_num)) / (2 * poly_over_t(a2, t))
                    F = finish_linear_factor_branch(f0, radicals, f, x, t, xtry, rQ, s, base; useQQBar, max_residue_degree)
                    F !== nothing && return F
                end
            end
            continue
        end
        F = finish_linear_factor_branch(f0, radicals, f, x, t, x_of, rQ, s, base; useQQBar, max_residue_degree)
        F !== nothing && return F
        _ = extra_sqrt
    end
    return nothing
end

function poly_over_t(p, t)
    Nemo.iszero(p) && return 0
    if p isa Nemo.QQPolyRingElem
        return poly_to_num(p, t)
    end
    # Coefficient in QQ[t]
    s = 0
    R = parent(p)
    # p is a polynomial over QQ[t] or a QQ[t] element
    if p isa Nemo.QQPolyRingElem
        return poly_to_num(p, t)
    end
    try
        d = Nemo.degree(p)
        for i in 0:d
            c = Nemo.coeff(p, i)
            s += poly_to_num(c isa Nemo.QQPolyRingElem ? c : parent(c)(c), t) * Num(t)^i
        end
        return s
    catch
        return Num(to_symb(p))
    end
end

function finish_linear_factor_branch(f0, radicals, f, x, t, x_of, rQ, s, base; useQQBar, max_residue_degree)
    y_of = Num(t) * (x_of - rQ)
    dxdt = Symbolics.derivative(x_of, t)
    replacements = Dict{Any, Any}(higher_unwrap(x) => higher_unwrap(Num(x_of)))
    for (radical, (_, exponent)) in radicals
        k = numerator(exponent) * s ÷ denominator(exponent)
        replacements[radical] = higher_unwrap(y_of^Int(k))
    end
    g = Num(substitute(f0, replacements; fold = Val(true))) * dxdt
    g = Symbolics.simplify(g; expand = true)
    vars = Symbolics.get_variables(higher_unwrap(g))
    any(v -> isequal(v, higher_unwrap(x)), vars) && return nothing
    # Keep this substitution from re-entering the higher-radical search: a
    # leftover higher radical here would otherwise retry the same expensive
    # linear-factor loop on every rational root.
    F_t = integrate_existing_risch(g, t; useQQBar, max_residue_degree)
    if F_t === nothing
        F_t = quadratic_euler_extended(g, t; max_residue_degree)
    end
    F_t === nothing && return nothing
    y = radical_power(base, 1 // s)
    return finish_higher_subst(F_t, y / (Num(x) - rQ), t, f, x)
end

# ---------------------------------------------------------------------------
# Algebraic ansatz F = sum N_i(x) y_i for one or two square roots
# ---------------------------------------------------------------------------

function algebraic_one_sqrt_poly(f, x; maxdeg = 6)
    found = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
    found === nothing && return nothing
    _, radicals = found
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    P = only(bases)
    Pp = qq_poly(P, x)
    Pp === nothing && return nothing
    y = sqrt(Num(P))
    cleared = Symbolics.simplify(2 * y * Num(f); expand = true)
    R = qq_rational(cleared, x)
    R === nothing && return nothing
    Nemo.isone(denominator(R)) || return nothing
    Rp = numerator(R)
    Pder = Nemo.derivative(Pp)
    for deg in 0:maxdeg
        nunk = deg + 1
        nsamp = nunk + 3
        M = Nemo.zero_matrix(Nemo.QQ, nsamp, nunk)
        rhs = Nemo.zero_matrix(Nemo.QQ, nsamp, 1)
        for s in 1:nsamp
            xv = Nemo.QQ(s) + Nemo.QQ(1, 5)
            Pv = peval_qq(Pp, xv)
            Pdv = peval_qq(Pder, xv)
            rhs[s, 1] = peval_qq(Rp, xv)
            for j in 0:deg
                Np = j == 0 ? Nemo.QQ(0) : Nemo.QQ(j) * xv^(j - 1)
                M[s, j + 1] = 2 * Np * Pv + xv^j * Pdv
            end
        end
        local sol
        try
            sol = Nemo.solve(M[1:nunk, :], rhs[1:nunk, :]; side = :right)
        catch
            continue
        end
        good = true
        for s in 1:nsamp
            accv = Nemo.QQ(0)
            for j in 1:nunk
                accv += M[s, j] * sol[j, 1]
            end
            if accv != rhs[s, 1]
                good = false
                break
            end
        end
        good || continue
        Nsym = sum(Rational{BigInt}(sol[j, 1]) * Num(x)^(j - 1) for j in 1:nunk)
        acc = accept_higher_primitive(Nsym * y, f, x)
        acc !== nothing && return acc
    end
    return nothing
end

function algebraic_sqrt_ansatz(f, x; maxdeg = 3)
    found = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
    found === nothing && return nothing
    _, radicals = found
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    bases = unique(b for (b, _) in values(radicals))
    isempty(bases) && return nothing
    if length(bases) == 1
        exact = algebraic_one_sqrt_poly(f, x; maxdeg = max(maxdeg, 6))
        exact !== nothing && return exact
    end
    ys = [sqrt(Num(b)) for b in bases]
    pts = Float64[]
    for pt in higher_sample_points(f, x)
        push!(pts, pt)
    end
    length(pts) >= 2 || return nothing
    for deg in 0:maxdeg
        basis = Num[]
        for y in ys, j in 0:deg
            push!(basis, Num(x)^j * y)
        end
        nunk = length(basis)
        rows = min(length(pts), nunk + 2)
        rows >= nunk || continue
        M = zeros(Float64, rows, nunk)
        rhs = zeros(Float64, rows)
        ok = true
        for i in 1:rows
            pt = pts[i]
            try
                rhs[i] = Float64(real(evaluate_higher_numeric(f, x, pt)))
                for k in 1:nunk
                    db = Symbolics.derivative(basis[k], higher_unwrap(x))
                    M[i, k] = Float64(real(evaluate_higher_numeric(db, x, pt)))
                end
            catch
                ok = false
                break
            end
        end
        ok || continue
        sol = gaussian_solve_square(M[1:nunk, :], rhs[1:nunk])
        sol === nothing && continue
        coeffs = Rational{BigInt}[Base.rationalize(BigInt, c; tol = 1.0e-8) for c in sol]
        all(c -> abs(denominator(c)) <= 32, coeffs) || continue
        F = sum(coeffs[k] * basis[k] for k in 1:nunk)
        acc = accept_higher_primitive(F, f, x)
        acc !== nothing && return acc
    end
    return nothing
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
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    _, radicals, _ = info
    all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    P = only(bases)
    rat = sqrt_rational_form(f, P, x)
    rat === nothing && return nothing
    den = denominator(rat)
    Nemo.degree(den) <= 0 && return nothing
    fac = Nemo.factor(den)
    Pp = qq_poly(P, x)
    Pp === nothing && return nothing
    Pder = Nemo.derivative(Pp)
    y = sqrt(Num(P))
    for (S, mult) in fac
        mult >= 2 || continue
        D = S
        Dsym = poly_to_num(D, x)
        maxdeg = max(Nemo.degree(D) - 1, 0)
        nunk = maxdeg + 1
        Nn = numerator(rat)
        # den = c D^2. At a root r of D, S(N)(r) must equal Nn(r)/c so the
        # double pole of f*y is cancelled by d/dx (y N / D) * y.
        # Higher odd multiplicities are not of this form; skip them so a
        # non-constant scale cannot send a wrong remainder back into the driver.
        xv0 = Nemo.QQ(1, 6)
        xv1 = Nemo.QQ(2, 7)
        Dv0 = peval_qq(D, xv0)
        Dv1 = peval_qq(D, xv1)
        (Nemo.iszero(Dv0) || Nemo.iszero(Dv1)) && continue
        scale = peval_qq(den, xv0) / Dv0^2
        scale1 = peval_qq(den, xv1) / Dv1^2
        (Nemo.iszero(scale) || scale != scale1) && continue
        K = Nemo.algebraic_closure(Nemo.QQ)
        rts = unique(Nemo.roots(K, D))
        isempty(rts) && continue
        M = Nemo.zero_matrix(K, length(rts), nunk)
        rhs = Nemo.zero_matrix(K, length(rts), 1)
        Dder = Nemo.derivative(D)
        for (row, r) in enumerate(rts)
            Pv = peval_qqbar(Pp, r)
            Pdv = peval_qqbar(Pder, r)
            Dv = peval_qqbar(D, r)
            Ddv = peval_qqbar(Dder, r)
            rhs[row, 1] = peval_qqbar(Nn, r) / K(scale)
            for j in 0:maxdeg
                Nder = j == 0 ? K(0) : K(j) * r^(j - 1)
                Nj = r^j
                M[row, j + 1] = (Pdv * Nj * Dv + 2 * Pv * (Nder * Dv - Nj * Ddv)) // 2
            end
        end
        local sol
        try
            sol = Nemo.solve(M, rhs; side = :right)
        catch
            continue
        end
        coeffs = Rational{BigInt}[]
        okc = true
        for j in 1:nunk
            cj = qqbar_to_rational(sol[j, 1])
            if cj === nothing
                okc = false
                break
            end
            push!(coeffs, cj)
        end
        okc || continue
        Nsym = sum(coeffs[j + 1] * Num(x)^j for j in 0:maxdeg)
        alg = y * Nsym / Dsym
        rem = Symbolics.simplify(Num(f) - Symbolics.derivative(alg, higher_unwrap(x)); expand = true)
        rem_rat = sqrt_rational_form(rem, P, x)
        if rem_rat !== nothing
            for Dexpr in candidate_log_denominators(rem, P, x)
                isequal(Dexpr, 1) && continue
                Dp = qq_poly(Dexpr, x)
                Dp === nothing && continue
                F_try = solve_log_sqrt_system(rem_rat, P, x; maxdeg = 10, Dpoly = Dp, Dexpr)
                F_try === nothing && continue
                acc = accept_higher_primitive(alg + Num(F_try), f, x)
                acc !== nothing && return acc
            end
        end
        F_rem = logden_sqrt_ansatz(rem, P, x; maxdeg = 10)
        if F_rem === nothing
            F_rem = try_higher_integrate(rem, x; useQQBar, max_residue_degree, depth)
        end
        F_rem === nothing && continue
        acc = accept_higher_primitive(alg + Num(F_rem), f, x)
        acc !== nothing && return acc
    end
    return nothing
end

function log_sqrt_ansatz(f, x; maxdeg = 10)
    info = collect_higher_radicals(f, x)
    if info === nothing
        found = find_radicals(higher_unwrap(Num(f)), higher_unwrap(x))
        found === nothing && return nothing
        _, radicals = found
        bases = unique(b for (b, _) in values(radicals))
        length(bases) == 1 || return nothing
        P = only(bases)
    else
        _, radicals, _ = info
        all(e -> denominator(e) == 2, (e for (_, e) in values(radicals))) || return nothing
        bases = unique(b for (b, _) in values(radicals))
        length(bases) == 1 || return nothing
        P = only(bases)
    end
    rat = sqrt_rational_form(f, P, x)
    rat === nothing && return nothing
    F = solve_log_sqrt_system(rat, P, x; maxdeg, Dpoly = nothing)
    F !== nothing && return accept_higher_primitive(F, f, x)
    return logden_sqrt_ansatz(f, P, x; maxdeg)
end

function candidate_log_denominators(f, P, x)
    dens = Any[1]
    rat = sqrt_rational_form(f, P, x)
    if rat !== nothing
        den = denominator(rat)
        if Nemo.degree(den) > 0
            fac = Nemo.factor(den)
            for (S, mult) in fac
                Ssym = poly_to_num(S, x)
                for k in 1:max(mult + 4, 6)
                    push!(dens, Ssym^k)
                end
            end
            push!(dens, poly_to_num(den, x))
        end
    end
    # Linear factors of the integrand denominator written symbolically.
    fu = higher_unwrap(Num(f))
    if SymbolicUtils.iscall(fu) && SymbolicUtils.operation(fu) === (/)
        den_sym = Num(SymbolicUtils.arguments(fu)[2])
        dp = qq_poly(den_sym, x)
        if dp !== nothing && Nemo.degree(dp) > 0
            fac = Nemo.factor(dp)
            for (S, mult) in fac
                Ssym = poly_to_num(S, x)
                for k in 1:max(mult + 4, 6)
                    push!(dens, Ssym^k)
                end
            end
        end
    end
    return unique(dens)
end

function logden_sqrt_ansatz(f, P, x; maxdeg = 10)
    for Dexpr in candidate_log_denominators(f, P, x)
        isequal(Dexpr, 1) && continue
        rat = sqrt_rational_form(f, P, x)
        rat === nothing && continue
        Dp = qq_poly(Dexpr, x)
        Dp === nothing && continue
        F = solve_log_sqrt_system(rat, P, x; maxdeg, Dpoly = Dp, Dexpr)
        acc = accept_higher_primitive(F, f, x)
        acc !== nothing && return acc
    end
    return nothing
end

function log_sqrt_sample_points(Nn, Dd, P, x, Dexpr)
    y = sqrt(Num(P))
    pts = Float64[]
    for pt in (-2.0, -1.3, -0.6, -0.3, 0.3, 0.4, 1.1, 1.2, 1.8, 2.4, 4.6)
        try
            Pv = Float64(evaluate_higher_numeric(P, x, pt))
            Pv > 1.0e-8 || continue
            if Dexpr !== nothing && !isequal(Dexpr, 1)
                Dv = Float64(evaluate_higher_numeric(Dexpr, x, pt))
                abs(Dv) > 1.0e-3 || continue
            end
            fv = Float64(real(evaluate_higher_numeric(Num(poly_to_num(Nn, x)) / poly_to_num(Dd, x) / y, x, pt)))
            isfinite(fv) && abs(fv) < 1.0e6 || continue
            push!(pts, pt)
        catch
        end
        length(pts) >= 4 && break
    end
    return pts
end

function recover_log_sqrt_scale(F, Nn, Dd, P, x, pts)
    y = sqrt(Num(P))
    d = Symbolics.derivative(F, higher_unwrap(x))
    ratios = Float64[]
    for pt in pts
        try
            dv = Float64(real(evaluate_higher_numeric(d, x, pt)))
            fv = Float64(real(evaluate_higher_numeric(Num(poly_to_num(Nn, x)) / poly_to_num(Dd, x) / y, x, pt)))
            abs(fv) < 1.0e-14 && continue
            isfinite(dv) && isfinite(fv) || continue
            push!(ratios, dv / fv)
        catch
        end
    end
    length(ratios) >= 2 || return nothing
    λn = ratios[1]
    abs(λn) < 1.0e-12 && return nothing
    all(rr -> abs(rr - λn) <= 1.0e-5 * max(1, abs(λn)), ratios) || return nothing
    λr = Base.rationalize(BigInt, λn; tol = 1.0e-8)
    abs(Float64(λr) - λn) <= 1.0e-8 * max(1, abs(λn)) && (λn = λr)
    return F / λn
end

function solve_log_sqrt_system(rat, P, x; maxdeg, Dpoly, Dexpr = 1)
    Nn = rat isa Nemo.QQPolyRingElem ? rat : numerator(rat)
    Dd = rat isa Nemo.QQPolyRingElem ? one(Nn) : denominator(rat)
    Pp = qq_poly(P, x)
    Pp === nothing && return nothing
    Pder = Nemo.derivative(Pp)
    Dder = Dpoly === nothing ? nothing : Nemo.derivative(Dpoly)
    y = sqrt(Num(P))
    λs = Rational{BigInt}[
        1, -1, 2, -2, 3, -3, 4, -4, 6, -6, 8, -8, 9, -9, 12, -12,
        1 // 2, -1 // 2, 1 // 3, -1 // 3, 1 // 4, -1 // 4, 1 // 6, -1 // 6,
        1 // 8, -1 // 8, 1 // 9, -1 // 9, 2 // 3, -2 // 3, 3 // 2, -3 // 2,
    ]
    pts = log_sqrt_sample_points(Nn, Dd, P, x, Dexpr)
    length(pts) >= 2 || return nothing
    # A larger degree bound contains every smaller ansatz, so one maximal
    # search per candidate scale is enough.
    degB = maxdeg
    degA = maxdeg + 5
    nA = degA + 1
    nB = degB + 1
    nunk = nA + nB
    for λ in λs
        M = Nemo.zero_matrix(Nemo.QQ, 2 * (nunk + 5), nunk)
        r = 0
        λq = Nemo.QQ(λ)
        skip = false
        for s in 1:(nunk + 5)
            xv = Nemo.QQ(s) + Nemo.QQ(1, 7)
            Nv, Dv = peval_qq(Nn, xv), peval_qq(Dd, xv)
            Pv, Pdv = peval_qq(Pp, xv), peval_qq(Pder, xv)
            if Nemo.iszero(Dv)
                skip = true
                break
            end
            Rv = Nv / Dv
            Qv = Nemo.QQ(0)
            if Dpoly !== nothing
                Dpv = peval_qq(Dpoly, xv)
                if Nemo.iszero(Dpv)
                    skip = true
                    break
                end
                Qv = peval_qq(Dder, xv) / Dpv
            end
            r += 1
            for i in 0:degA
                i >= 1 && (M[r, i + 1] += Nemo.QQ(i) * xv^(i - 1))
                M[r, i + 1] -= Qv * xv^i
            end
            for j in 0:degB
                M[r, nA + j + 1] -= λq * Rv * xv^j
            end
            r += 1
            for j in 0:degB
                bp = (j == 0 ? Nemo.QQ(0) : 2 * Nemo.QQ(j) * xv^(j - 1) * Pv) + xv^j * Pdv
                M[r, nA + j + 1] += bp - 2 * xv^j * Pv * Qv
            end
            for i in 0:degA
                M[r, i + 1] -= 2 * λq * Rv * xv^i
            end
        end
        skip && continue
        ns = Nemo.nullspace(M)
        ns[1] == 0 && continue
        for col in 1:ns[1]
            v = [ns[2][i, col] for i in 1:nunk]
            all(Nemo.iszero, v) && continue
            A = sum(Rational{BigInt}(v[i + 1]) * Num(x)^i for i in 0:degA)
            B = sum(Rational{BigInt}(v[nA + j + 1]) * Num(x)^j for j in 0:degB)
            isequal(Symbolics.simplify(B; expand = true), 0) && continue
            F = if Dpoly === nothing
                log(abs(A + B * y))
            else
                log(abs(A + B * y)) - log(abs(Num(Dexpr)))
            end
            scaled = recover_log_sqrt_scale(F, Nn, Dd, P, x, pts)
            scaled !== nothing && return scaled
        end
    end
    return nothing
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
    c = Nemo.QQ(c)
    c < 0 && return nothing
    n, m = numerator(c), denominator(c)
    rn, rm = Nemo.isqrt(n), Nemo.isqrt(m)
    rn * rn == n && rm * rm == m || return nothing
    return Nemo.QQ(rn, rm)
end

function integer_cube_root(z)
    exact, r = Nemo.is_power(Nemo.ZZ(z), 3)
    return exact ? BigInt(r) : nothing
end

function rational_cube_root(q)
    q = Nemo.QQ(q)
    rn, rd = integer_cube_root(numerator(q)), integer_cube_root(denominator(q))
    (rn === nothing || rd === nothing) && return nothing
    return Nemo.QQ(rn, rd)
end

function lift_poly_qqbar(p)
    K = Nemo.algebraic_closure(Nemo.QQ)
    R, z = polynomial_ring(K, :z)
    dp = max(Nemo.degree(p), 0)
    return R([K(Nemo.coeff(p, i)) for i in 0:dp])
end

function qqbar_sqrt_embed(d)
    K = Nemo.algebraic_closure(Nemo.QQ)
    d == 1 && return K(1)
    return Nemo.sqrt(K(d))
end

function qqbar_to_quadratic(c, d)
    K = Nemo.algebraic_closure(Nemo.QQ)
    d == 1 && begin
        r = qqbar_to_rational(c)
        return r === nothing ? nothing : (r, zero(Rational{BigInt}))
    end
    sd = qqbar_sqrt_embed(d)
    cf = Float64(real(c))
    imf = Float64(imag(c))
    sre, sim = Float64(real(sd)), Float64(imag(sd))
    for height in (12, 24, 48, 96)
        for den in 1:height
            for nb in -height:height
                b = nb // den
                a_re = cf - Float64(b) * sre
                a_im = imf - Float64(b) * sim
                d > 0 && abs(a_im) > 1.0e-8 && continue
                ra = Base.rationalize(BigInt, a_re; tol = 1.0e-8)
                abs(Float64(ra) - a_re) <= 1.0e-8 * max(1, abs(a_re)) || continue
                a = Rational{BigInt}(ra)
                try
                    c == K(a) + K(b) * sd && return (a, Rational{BigInt}(b))
                catch
                end
            end
        end
    end
    return nothing
end

function quadratic_coeff_to_num(ab, d)
    a, b = ab
    b == 0 && return Num(a)
    d > 0 && return Num(a) + Num(b) * sqrt(Num(d))
    return Num(a) + Num(b) * Num(im) * sqrt(Num(-d))
end

function newton_sqrt_lift_poly(Pp, S0, F, e)
    Y = S0
    k = 1
    while k < e
        k = min(2k, e)
        Gk = F^k
        invd = Nemo.invmod(Nemo.rem(2Y, Gk), Gk)
        Y = Nemo.rem(Y - (Y^2 - Pp) * invd, Gk)
    end
    return Y
end

function newton_cube_lift_poly(Pp, S0, F, e)
    Y = S0
    k = 1
    while k < e
        k = min(2k, e)
        Gk = F^k
        invd = Nemo.invmod(Nemo.rem(3 * Y^2, Gk), Gk)
        Y = Nemo.rem(Y - (Y^3 - Pp) * invd, Gk)
    end
    return Y
end

function sqrt_vanish_block(R, Pp, F, S, e, degp, degq)
    Ge = F^e
    Y = newton_sqrt_lift_poly(Pp, S, F, e)
    dF = Nemo.degree(Ge)
    np = max(degp, -1) + 1
    nq = max(degq, -1) + 1
    M = Nemo.zero_matrix(base_ring(R), dF, np + nq)
    if degp >= 0
        for j in 0:degp
            r = Nemo.rem(gen(R)^j, Ge)
            for m in 0:(dF - 1)
                M[m + 1, j + 1] = Nemo.coeff(r, m)
            end
        end
    end
    if degq >= 0
        for j in 0:degq
            r = Nemo.rem(gen(R)^j * Y, Ge)
            for m in 0:(dF - 1)
                M[m + 1, np + j + 1] = Nemo.coeff(r, m)
            end
        end
    end
    return M
end

function cube_vanish_block(R, Pp, F, S, e, deg)
    Ge = F^e
    Y = newton_cube_lift_poly(Pp, S, F, e)
    dF = Nemo.degree(Ge)
    ncols = 3 * (deg + 1)
    M = Nemo.zero_matrix(base_ring(R), dF, ncols)
    for j in 0:deg
        r0 = Nemo.rem(gen(R)^j, Ge)
        r1 = Nemo.rem(gen(R)^j * Y, Ge)
        r2 = Nemo.rem(gen(R)^j * Y^2, Ge)
        for m in 0:(dF - 1)
            M[m + 1, j + 1] = Nemo.coeff(r0, m)
            M[m + 1, deg + 1 + j + 1] = Nemo.coeff(r1, m)
            M[m + 1, 2 * (deg + 1) + j + 1] = Nemo.coeff(r2, m)
        end
    end
    return M
end

function stack_kernel_blocks(blocks, ncols, K)
    nrows = sum(size(B, 1) for B in blocks; init = 0)
    M = Nemo.zero_matrix(K, max(nrows, 1), ncols)
    r0 = 0
    for B in blocks
        for i in 1:size(B, 1), j in 1:ncols
            M[r0 + i, j] = B[i, j]
        end
        r0 += size(B, 1)
    end
    ns = Nemo.nullspace(M)
    ns[1] == 0 && return nothing
    return [[ns[2][i, c] for i in 1:ncols] for c in 1:ns[1]]
end

function monic_qq_factor(F)
    return F * inv(Nemo.leading_coefficient(F))
end

function hyperelliptic_residue_classes(Rpoly, Dpoly, a)
    Dder = Nemo.derivative(Dpoly)
    classes = Dict{Int, Vector{Tuple{Any, Any, Any}}}()
    for (F0, mult) in Nemo.factor(Dpoly)
        mult == 1 || return nothing
        F = monic_qq_factor(F0)
        if Nemo.degree(F) == 1
            α = -Nemo.coeff(F, 0)
            Rv, dDv, av = peval_qq(Rpoly, α), peval_qq(Dder, α), peval_qq(a, α)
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

function search_hyperelliptic_unit(a, entries, d; Nmax = 6)
    K = Nemo.algebraic_closure(Nemo.QQ)
    R, z = polynomial_ring(K, :z)
    Pp = lift_poly_qqbar(a)
    sd = qqbar_sqrt_embed(d)
    b = abs(entries[1][2])
    for (_, sv, _) in entries
        b = gcd(b, abs(sv))
    end
    ns = Int[]
    for (_, sv, _) in entries
        q = sv / b
        denominator(q) == 1 || return nothing
        push!(ns, Int(numerator(q)))
    end
    for N in 1:Nmax
        es = [2N * n for n in ns]
        Mdeg = sum(es[i] * Nemo.degree(entries[i][1]) for i in eachindex(entries))
        na = Nemo.degree(a)
        degp = fld(Mdeg, 2)
        degq = isodd(na) ? fld(Mdeg - na, 2) : fld(Mdeg, 2) - na ÷ 2
        degp < 0 && degq < 0 && continue
        ncols = (max(degp, -1) + 1) + (max(degq, -1) + 1)
        blocks = Any[]
        ok = true
        for (i, (F, _, S0)) in enumerate(entries)
            try
                push!(blocks, sqrt_vanish_block(R, Pp, lift_poly_qqbar(F), lift_poly_qqbar(S0) * sd, es[i], degp, degq))
            catch
                ok = false
                break
            end
        end
        ok || continue
        ker = stack_kernel_blocks(blocks, ncols, K)
        ker === nothing && continue
        np = max(degp, -1) + 1
        for v in ker
            pcs_p = Tuple{Rational{BigInt}, Rational{BigInt}}[]
            pcs_q = Tuple{Rational{BigInt}, Rational{BigInt}}[]
            good = true
            if degp >= 0
                for j in 1:np
                    ab = qqbar_to_quadratic(v[j], d)
                    if ab === nothing
                        good = false
                        break
                    end
                    push!(pcs_p, ab)
                end
            end
            good || continue
            if degq >= 0
                for j in 1:(degq + 1)
                    ab = qqbar_to_quadratic(v[np + j], d)
                    if ab === nothing
                        good = false
                        break
                    end
                    push!(pcs_q, ab)
                end
            end
            good || continue
            all(ab -> ab[1] == 0 && ab[2] == 0, pcs_q) && !isempty(pcs_q) && continue
            return (N, b, pcs_p, pcs_q, ns)
        end
    end
    return nothing
end

function poly_from_quadratic_coeffs(pcs, d, x)
    s = Num(0)
    for (j, ab) in enumerate(pcs)
        s += quadratic_coeff_to_num(ab, d) * Num(x)^(j - 1)
    end
    return s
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
    return iszero(peval_qqbar(D, r)) || (iszero(peval_qqbar(P, r)) && !iszero(peval_qqbar(N, r)))
end

function hyperelliptic_class_term(found, entries, d, P, Nn, Dd, y, x)
    N, b, pcs_p, pcs_q, ns = found
    G = Num(1)
    for (i, (F, _, _)) in enumerate(entries)
        G *= poly_to_num(F, x)^(N * ns[i])
    end
    λscale = Rational{BigInt}(b / N)
    if d > 0 || d == 1
        sd = d == 1 ? Num(1) : sqrt(Num(d))
        p = poly_from_quadratic_coeffs(pcs_p, d, x)
        q = isempty(pcs_q) ? 0 : poly_from_quadratic_coeffs(pcs_q, d, x)
        return Num(λscale) * sd * log(abs((p + q * y) / G))
    end
    δ = d == -1 ? Num(1) : sqrt(Num(-d))
    R = parent(P)
    Ap, Bp = R(first.(pcs_p)), R(last.(pcs_p))
    Aq, Bq = R(first.(pcs_q)), R(last.(pcs_q))
    U = poly_to_num(Ap, x) + poly_to_num(Aq, x) * y
    W = δ * (poly_to_num(Bp, x) + poly_to_num(Bq, x) * y)
    iszero(Bp) && iszero(Bq) && return Num(0)
    angle = real_axis_angle(U, W, x, Bp^2 - P * Bq^2, r -> radical_pole_at(r, P, Nn, Dd)) do r
        p = peval_qqbar(P, r)
        p < 0 && return nothing
        s = sqrt(p)
        return peval_qqbar(Ap, r) + peval_qqbar(Aq, r) * s,
            peval_qqbar(Bp, r) + peval_qqbar(Bq, r) * s
    end
    angle === nothing && return nothing
    return -Num(λscale) * angle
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
    Pp = lift_poly_qqbar(P)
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
    sol = gaussian_solve_square(G, b)
    sol === nothing && return nothing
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
        F = monic_qq_factor(F0)
        Nemo.degree(F) == 1 || return nothing
        α = -Nemo.coeff(F, 0)
        rt = rational_cube_root(peval_qq(Pp, α))
        rt === nothing && return nothing
        push!(places, (F, R(rt), mult))
    end
    isempty(places) && return nothing
    for N in 1:maxN
        for deg in 0:min(maxdeg, N * Nemo.degree(Dd) + 3)
            ncols = 3 * (deg + 1)
            blocks = [cube_vanish_block(R, Pp, F, S, max(N * mult, 1), deg) for (F, S, mult) in places]
            ker = stack_kernel_blocks(blocks, ncols, Nemo.QQ)
            ker === nothing && continue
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
    Pp = lift_poly_qqbar(Pq)
    Dp = lift_poly_qqbar(Dd)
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
            ncols = 3 * (deg + 1)
            for combo in combos
                blocks = Any[]
                ok = true
                for (i, (α, croots)) in enumerate(places)
                    try
                        push!(blocks, cube_vanish_block(R, Pp, z - α, R(croots[combo[i]]), N, deg))
                    catch
                        ok = false
                        break
                    end
                end
                ok || continue
                ker = stack_kernel_blocks(blocks, ncols, K)
                ker === nothing && continue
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
# Cube-root logarithmic ansatz F = log(A + B y + C y^2)
# ---------------------------------------------------------------------------

function cube_log_ansatz(f, x; maxdeg = 4)
    info = collect_higher_radicals(f, x)
    info === nothing && return nothing
    f0, radicals, _ = info
    dens = unique(denominator(e) for (_, e) in values(radicals))
    length(dens) == 1 || return nothing
    only(dens) == 3 || return nothing
    bases = unique(b for (b, _) in values(radicals))
    length(bases) == 1 || return nothing
    P = only(bases)
    y = cbrt(Num(P))
    # Write f in the basis 1, y, y^2 by reducing powers.
    # Use undetermined coefficients with the identity N' = λ f N.
    Pp = qq_poly(P, x)
    Pp === nothing && return nothing
    Pder = Nemo.derivative(Pp)
    λs = Rational{BigInt}[1, -1, 2, -2, 3, -3, 1 // 2, -1 // 2, 1 // 3, -1 // 3, 1 // 6, -1 // 6]
    for deg in 0:maxdeg
        ncoef = deg + 1
        nunk = 3 * ncoef
        for λ in λs
            # Sample the identity at points with a chosen real cube root.
            rows_ok = true
            M = Nemo.zero_matrix(Nemo.QQ, 3 * (nunk + 4), nunk)
            # Use floating verification after a least-squares QQ solve from
            # differentiated samples of candidate monomials.
            basis = Num[]
            for j in 0:deg
                push!(basis, Num(x)^j)
                push!(basis, Num(x)^j * y)
                push!(basis, Num(x)^j * y^2)
            end
            pts = Float64[]
            for pt in (0.3, 0.6, 0.8, 1.1, 1.4, 1.8, 2.2, 2.8)
                try
                    fv = evaluate_higher_numeric(f, x, pt)
                    fv isa Number && isfinite(real(fv)) && push!(pts, pt)
                catch
                end
                length(pts) >= nunk + 2 && break
            end
            length(pts) >= 3 || return nothing
            # Build a real matrix: derivative of log(sum c_k basis_k) equals λ f
            # is nonlinear. Instead differentiate the linear combination and
            # match N' - λ f N = 0, which is linear in the coefficients.
            Mf = zeros(Float64, length(pts) * 2, nunk)
            for (i, pt) in enumerate(pts)
                yv = Float64(real(evaluate_higher_numeric(y, x, pt)))
                fv = Float64(real(evaluate_higher_numeric(f, x, pt)))
                Pv = Float64(evaluate_higher_numeric(P, x, pt))
                Pdv = Float64(evaluate_higher_numeric(Symbolics.derivative(Num(P), higher_unwrap(x)), x, pt))
                yp = Pdv / (3 * yv^2)
                for (k, b) in enumerate(basis)
                    bv = Float64(real(evaluate_higher_numeric(b, x, pt)))
                    db = Float64(real(evaluate_higher_numeric(Symbolics.derivative(b, higher_unwrap(x)), x, pt)))
                    Mf[2i - 1, k] = db - Float64(λ) * fv * bv
                end
                # second nearby point already included; keep one equation per sample
                Mf[2i, :] .= 0
                _ = (yv, yp, Pv, rows_ok, M, f0)
            end
            v = float_nullvector(Mf)
            v === nothing && continue
            scale = v[argmax(abs.(v))]
            abs(scale) < 1.0e-12 && continue
            vr = [Base.rationalize(BigInt, vi / scale; tol = 1.0e-6) for vi in v]
            N = sum(vr[k] * basis[k] for k in 1:nunk)
            F = log(abs(N))
            acc = accept_higher_primitive(F / Float64(λ), f, x)
            acc !== nothing && return acc
            acc = accept_higher_primitive(F, f, x)
            acc !== nothing && return acc
        end
    end
    _ = Pder
    return nothing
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
        () -> rewrite_two_square_roots(f, x; useQQBar, max_residue_degree, depth),
        () -> reduce_perfect_power_radicand(f, x; useQQBar, max_residue_degree, depth),
        () -> genus0_linear_cofactor(f, x; useQQBar, max_residue_degree, depth),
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
        () -> cube_log_ansatz(f, x),
        () -> linear_factor_substitution(f, x; useQQBar, max_residue_degree),
        () -> integrate_higher_termwise(f, x; useQQBar, max_residue_degree, depth),
        () -> split_fraction_numerator(f, x; useQQBar, max_residue_degree, depth),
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
