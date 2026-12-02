# ---------------------------------------------------------------------------
# Step PR: radicals whose radicand contains symbolic parameters (a² - x², (x - a)(b - x), (a+x)/(a-x), …).
# An affine substitution x = s·u + h (s, h in the parameter field ℚ(a, b, …)) makes the radicand κ·R(u) with
# κ a parameter constant and R ∈ ℚ(u) free of parameters:
#   quadratic A x² + B x + C: h = -B/(2A), D = C - B²/(4A), s² = ∓D/A (a square in the parameter field):
#     A s²u² + D = D(1 ∓ u²)                        (a² - x² = a²(1 - u²), (x-a)(b-x) = ((b-a)/2)²(1 - u²))
#   (n₁x + n₀)/(d₁x + d₀): the zeros x_N, x_D to 0 and 1: (n₁/d₁)·u/(u - 1)
#   n₁x + n₀: the zero to 0: n₁ s·u
# Then u^e = κ^e R^e (κ = σ² gives σ^(2e)), the integrand f(s u + h)·s is integrated (parameters outside the
# radical are constants of the tower, step SY), and u = (x - h)/s is put back. x itself serves as u. Answers
# hold for the parameter values where σ (or κ) is positive, the usual convention of symbolic integrators.
# ---------------------------------------------------------------------------

function integrate_param_radicals(f, x, rads; build = nothing, lift = nothing, verify::Bool = true, rational::Bool = false)
    @nospecialize f x
    xk = string(x)
    rational || any(((_, u),) -> has_param(u, xk), rads) || return nothing
    ut0 = rational ? rads[1][2] : first(u for (_, u) in rads if has_param(u, xk))
    # every radical must have this radicand (or a radicand free of parameters is not mixed in)
    all(((_, u),) -> string(u) == string(ut0), rads) || return nothing
    T, el = try
        build_tower(ut0, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    isempty(T.levels) || return nothing
    C = ctype(T)
    # a radicand with i: as a parameter (step IP; in the outermost call only, after a substitution, a + i a tan(c + d x)
    # with t = tan(c + d x), it took minutes), else no route
    if is_complex_field(C)
        # a linear (or linear-fractional) radicand over ℚ(i)(…): u = L^(1/n), a rational integrand over ℚ(i) (step LC)
        r = integrate_complex_linear_radicals(f, x, rads, T, el; build = build, lift = lift, verify = verify)
        r === nothing || return r
        # a real radicand written with i ((c - i c t)(a + i a t) = a c (1 + t²), step RM's merge of
        # √(c - i c tan)/(a + i a tan)^(7/2)): the radicand in real form, integrated again
        r = real_radicand_retry(f, x, ut0, T, el; build = build, lift = lift, verify = verify)
        r === nothing || return r
        # a product L₁ L₂ of two linear factors over ℚ(i)(…), as step RM merges √(a + i a t)·(c + d t)^(3/2): one
        # Möbius radicand L₂/L₁ (step PQ)
        r = integrate_complex_split_quadratic(f, x, rads, ut0; build = build, lift = lift, verify = verify)
        r === nothing || return r
        # (deeper too for a quadratic polynomial radicand, √(d²x² - 2i d) inside step AP's parts for asinh(d x² - i),
        # sample 2715: no tower beneath it to search)
        if RISCH_DEPTH[] == 1 || (degree(el.num) == 2 && degree(el.den) == 0)
            r = integrate_imag_param(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        throw(RischError("a non-real constant of the radicand $ut0 reached step PR (real form only)"))
    end
    P = UPoly{C}
    N, Dn = el.num, el.den
    kc(c) = frac(P([c]))
    co(p, i) = i <= length(p.c) ? p.c[i] : zero(C)
    # a radicand κ/V, κ free of x ((a²/(a² - x²))^(1/2), SymPy #7109): (V/κ)^(-e), the same value where κ/V > 0 (where
    # the radical is real), then the shapes below. (V of degree ≥ 2: κ/(linear) is the linear-fractional shape below;
    # √(1/t) from √cot after t = tan(c + d x))
    # (κ with a parameter, in the outermost call only: inside step TR's route for sample 1880 it took hours)
    if RISCH_DEPTH[] == 1 && degree(N) <= 0 && degree(Dn) >= 2 && !iszero(N) && crational(N.c[1]) === nothing
        b1 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
        vt = frac_term(b1, frac(Dn) * kc(inv(N.c[1])))
        function recip(t)
            safe_iscall(t) || return t
            args = arguments(t)
            isempty(args) && return t
            rp = radical_parts(t)
            (rp !== nothing && string(rp[2]) == string(ut0)) && return mk(b1, :^, vt, b1.lift(-rp[1]))
            return b1.build(op_function(t), (recip(a) for a in args)...)
        end
        return try
            risch_integrate(recip(f), x; build = b1.build, lift = b1.lift, verify = verify)
        catch err
            (err isa RischNotImplemented || err isa NotElementary) || rethrow()
            nothing
        end
    end
    sh = nothing                                        # (s, h, κ, R ∈ ℚ(u))
    # the sign of a parameter constant: the oracle's, else at the parameter values of `param_value` (step SO)
    pos(c) = param_sign(c, T.consts) == 1
    if isone(Dn) && degree(N) == 2
        A, B, Cc = co(N, 3), co(N, 2), co(N, 1)
        h = -B / (A + A)
        D = Cc - B * B / (4 * A)
        iszero(D) && return nothing
        # s² = -D/A: D(1 - u²), or (-D)(u² - 1) when D < 0; s² = D/A: D(1 + u²). s from the parameter field,
        # else √(∓D/A) as an opaque constant (`(:sqrt, r)`), the sign positive at the parameter values
        function quad_form(sg, s)
            sg == 1 && return (s, h, D, frac(QX(Q[1, 0, 1])))
            return pos(D) ? (s, h, D, frac(QX(Q[1, 0, -1]))) : (s, h, -D, frac(QX(Q[-1, 0, 1])))
        end
        for sg in (-1, 1)
            s = csqrt(sg == -1 ? -D / A : D / A)
            s === nothing && continue
            sh = quad_form(sg, s)
            break
        end
        if sh === nothing
            for sg in (-1, 1)
                r = sg == -1 ? -D / A : D / A
                pos(r) || continue
                sg == 1 && !pos(D) && continue          # (D(1 + u²) < 0: no real values)
                sh = quad_form(sg, (:sqrt, r))
                break
            end
        end
        # no real values at those parameter values ((e x - 1 - k x²) at e = 1, k = 2): with A < 0 there, the form
        # that has real values for other parameters is D(1 - u²), s = √(-D/A) (D > 0 taken, as Rubi does)
        if sh === nothing && pos(-A)
            s2 = -D / A
            σs = csqrt(s2)
            sh = (σs === nothing ? (:sqrt, s2) : σs, h, D, frac(QX(Q[1, 0, -1])))
        end
    elseif degree(N) == 1 && degree(Dn) == 1           # (n₁x + n₀)/(d₁x + d₀)
        xN, xD = -co(N, 1) / co(N, 2), -co(Dn, 1) / co(Dn, 2)
        # κ u/(u - 1), or (-κ) u/(1 - u) when only -κ is a square, or, neither a square, when κ < 0 at the
        # parameter values ((a³ cos² x + b³ sin² x)/cos² x, a < b: then 0 < u < 1)
        κ0 = co(N, 2) / co(Dn, 2)
        neg = csqrt(κ0) === nothing && (csqrt(-κ0) !== nothing || !pos(κ0))
        sh = neg ?
            (xD - xN, xN, -κ0, frac(QX(Q[0, 1]), QX(Q[1, -1]))) :
            (xD - xN, xN, κ0, frac(QX(Q[0, 1]), QX(Q[-1, 1])))
    elseif isone(Dn) && degree(N) == 1                  # n₁x + n₀ = u with s = 1/n₁: κ = 1
        sh = (inv(co(N, 2)), -co(N, 1) / co(N, 2), one(C), frac(QX(Q[0, 1])))
    end
    sh === nothing && return nothing
    s, h, κ, Ru = sh
    # orientation: s > 0 when the parameters increase in alphabetical order (a < b, as such problems are
    # written); s and -s both give antiderivatives where the radicand is positive, but they differ across
    # the branch cuts elsewhere
    # (the quadratic case only: R(u) = 1 ± u² is even, so u ↦ -u keeps it)
    if isone(Dn) && degree(N) == 2 && !(s isa Tuple)
        param_sign(s, T.consts) == -1 && (s = -s)
    end
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    st, ht = s isa Tuple ? mk(b0, :sqrt, cterm(b0, s[2])) : cterm(b0, s), cterm(b0, h)
    σ = csqrt(κ)                                        # (else √κ is an opaque constant of the parameters)
    # s = √r opaque with r/κ = β² in the field: s = β √κ, the same √κ as the radical's, not an independent √r
    # (∫ (e x + √(e² x² + a))ⁿ/√(e² x² + a), sample 1124: e s and √a unrelated, the Risch equation for
    # exp(n log(e s u + √a √(1 + u²))) had no solution there, a false NotElementary)
    if s isa Tuple && σ === nothing
        β = csqrt(s[2] / κ)
        if β !== nothing
            param_sign(β, T.consts) == -1 && (β = -β)
            st = mk(b0, :*, cterm(b0, β), mk(b0, :sqrt, cterm(b0, κ)))
        end
    end
    # the algebraic part over the parameter field first, when s or √κ would be an opaque root (step EP; a radicand with
    # parameters only: for √(7 - 2x²) the remainder ∫ 1/√(7 - 2x²) took the Euler route's atan, not step PR's asin)
    # (and real: over ℚ(i)(…) the remainder reached steps with no complex form, √(a + i a tan(c + d x)))
    if !rational && !is_complex_field(C) && isone(Dn) && degree(N) == 2 && (s isa Tuple || σ === nothing)
        G = integrate_param_conic_hermite(f, x, ut0, b0; build = b0.build, lift = b0.lift, verify = verify)
        G === nothing || return G
    end
    Rt = frac_term(b0, Ru)
    function κpow(e)                                    # κ^e as a term
        k = 2 * e
        # κ^(k/2) = |σ|^k: for odd k, |σ| = √(σ²) (the sign of σ depends on the order of the parameters)
        return κe = if σ !== nothing && isone(denominator(k))
            kk = Int(numerator(k))
            sr = crational(σ)
            aσ = sr !== nothing ? cterm(b0, abs(sr)) : iseven(kk) ? cterm(b0, σ) :
                mk(b0, :sqrt, mk(b0, :^, cterm(b0, σ), b0.lift(2)))
            kk == 1 ? aσ : mk(b0, :^, aσ, b0.lift(kk))
        elseif isone(denominator(k))
            # (√κ as in s = √(D/A), not κ^(1/2): the two would be independent constants of the tower, and
            # x²/((1 + 2x²)√(c + x²)) needed a RootSum)
            kk = Int(numerator(k))
            kk == 1 ? mk(b0, :sqrt, cterm(b0, κ)) : mk(b0, :^, mk(b0, :sqrt, cterm(b0, κ)), b0.lift(kk))
        elseif isodd(denominator(e)) && crational(κ) === nothing
            # an odd index q: κ^(p/q) as the real root's power, κ_r = κ (κ²)^(-(q-1)/(2q)), real for either sign of κ
            # (κ_r^q = κ); the answer's R^(1/q) is then u₀^(1/q)/κ_r, real where u₀ > 0 for every sign of κ. The
            # principal κ^(1/q) is not real for κ < 0, where the integral in u (real R) does not continue to it
            # (((a + b x)/x)^(2/3) with b < 0 after u = x³, sample 613)
            q = Int(denominator(e))
            kt = cterm(b0, κ)
            κr = mk(b0, :*, kt, mk(b0, :^, mk(b0, :^, kt, b0.lift(2)), b0.lift(Q(-(q - 1), 2q))))
            p = Int(numerator(e))
            isone(p) ? κr : mk(b0, :^, κr, b0.lift(p))
        else
            mk(b0, :^, cterm(b0, κ), b0.lift(e))
        end
    end
    function radval(e)                                  # κ^e R(x)^e as a term
        Re = isone(e * 2) ? mk(b0, :sqrt, Rt) : mk(b0, :^, Rt, b0.lift(e))
        return isone(κ) ? Re : mk(b0, :*, κpow(e), Re)         # (κ = 1: no factor 1^e)
    end
    sone = !(s isa Tuple) && isone(s)
    sx = sone ? b0.x : mk(b0, :*, st, b0.x)
    xnew = iszero(h) ? sx : mk(b0, :+, sx, ht)
    function walk(t)
        safe_iscall(t) || return string(t) == xk ? xnew : t
        args = arguments(t)
        isempty(args) && return t
        rp = radical_parts(t)
        (rp !== nothing && string(rp[2]) == string(ut0)) && return radval(rp[1])
        return b0.build(op_function(t), (walk(a) for a in args)...)
    end
    g = mk(b0, :*, walk(f), st)                         # f(s x + h) · s
    # the factors free of x out (√κ and s, also inside a denominator: x²/((1 + 2x²)√(c + d x²)) gives
    # √c √(1 + u²) there, and with √c inside the integrand the residues needed a RootSum)
    fs = product_factors!(Any[], g, 1)
    pw(t, e) = e == 1 ? t : mk(b0, :^, t, b0.lift(e))
    cf = Any[pw(t, e) for (t, e) in fs if !has_leaf(t, xk)]
    if !isempty(cf) && length(cf) < length(fs)
        rest = Any[pw(t, e) for (t, e) in fs if has_leaf(t, xk)]
        cg = length(cf) == 1 ? cf[1] : mk(b0, :*, cf...)
        g = length(rest) == 1 ? rest[1] : mk(b0, :*, rest...)
    else
        cg = nothing
    end
    G = risch_integrate(g, x; build = b0.build, lift = b0.lift, verify = verify)
    if G isa IntegralWithRootSums                       # a RootSum over ℚ(a, …): scale by a parameter (step PS)
        G2 = integrate_scaled_radicals(g, x; build = b0.build, lift = b0.lift, verify = verify)
        # (else the answer with its RootSum, as for numbers: atan(r/√(d² + s²))/(d² + s²)^(3/2), SymPy #19188, whose
        # d = 1 has one too)
        # (deferred in the outermost retry, PR_DEFER: see risch_integrate)
        G2 === nothing && PR_DEFER[] && return nothing
        G2 === nothing && (PR_ROOTSUM[] = true)
        G2 === nothing || (G = G2)
    end
    cg === nothing || (
        G = G isa IntegralWithRootSums ?
            IntegralWithRootSums(mk(b0, :*, cg, G.elementary), Any[ScaledRootSum(cg, rs) for rs in G.rootsums], G.var) :
            mk(b0, :*, cg, G)
    )
    xh = iszero(h) ? b0.x : mk(b0, :+, b0.x, mk(b0, :*, b0.lift(-1), ht))
    back = sone ? xh : mk(b0, :/, xh, st)               # x ↦ (x - h)/s
    # the answer's radicals R(u)^e as the integrand's own u₀^e/κ^e (u₀ = κ R(u)): then G is an antiderivative by an
    # identity in ℚ(a, …, s, κ^e)(x, u₀^e), for every sign of κ. Written with R((x - h)/s)^e it held only where κ > 0
    # (s, √κ imaginary otherwise: ∫ x/√(a x² + b x + c)³ had derivative -f for b² > 4ac, SymPy #7147). Only when s or √κ
    # is an opaque square root: with s and √κ in the parameter field the answer's R(u)^e is right where the radicand is
    # positive, and later steps take the parameter-free radical (step AS's √(1 - u²) for √(1 - c²(x/c)²))
    map_rads = s isa Tuple || σ === nothing
    asin_atan = map_rads && σ === nothing && !(crational(κ) !== nothing ? crational(κ) > 0 : oracle_sign(κ, T.consts) == 1)
    function walk_back(t)
        safe_iscall(t) || return string(t) == xk ? back : t
        args = arguments(t)
        isempty(args) && return t
        rp = radical_parts(t)
        if map_rads && rp !== nothing && radicand_element(rp[2], xk) == Ru
            e = rp[1]
            ue = isone(2 * e) ? mk(b0, :sqrt, ut0) : mk(b0, :^, ut0, b0.lift(e))
            return isone(κ) ? ue : mk(b0, :/, ue, κpow(e))
        end
        # asin v with 1 - v² = R(u): atan(v/√(1 - v²)), whose √(1 - v²) the map above takes. asin's derivative
        # 1/√(1 - v²) is a radical of its own, the same as the integrand's only where κ > 0: for κ < 0 the answer
        # continued across asin's cut |v| > 1 had derivative -f on one side (∫ 1/√(d - c x²) at c, d < 0, x < 0; ∫ √(a +
        # a sin x)/√(c + d sin x) with c < 0 through step SA). atan's derivative is rational: Rubi's atan(√c x/√(d - c x²))/√c
        # (asin kept where κ > 0 is proven: a rational κ, the caller's oracle, step SO, or κ = σ²)
        if asin_atan && opname(operation(t)) in (:asin, :acos) && length(args) == 1
            v = args[1]
            r1 = mk(b0, :+, b0.lift(1), mk(b0, :*, b0.lift(-1), mk(b0, :^, v, b0.lift(2))))
            if radicand_element(r1, xk) == Ru
                at = mk(b0, :atan, mk(b0, :/, walk_back(v), walk_back(mk(b0, :sqrt, r1))))
                return opname(operation(t)) === :asin ? at : mk(b0, :*, b0.lift(-1), at)    # (acos v = π/2 - asin v)
            end
        end
        return b0.build(op_function(t), (walk_back(a) for a in args)...)
    end
    return G isa IntegralWithRootSums ? subst_answer(G, walk_back, b0) : walk_back(G)
end

# ---------------------------------------------------------------------------
# Step LC: radicals L^(p/q) of one radicand L = (n₁x + n₀)/(d₁x + d₀) (or n₁x + n₀) whose coefficients are in
# ℚ(i)(a, …), not real (√(a + i a t) from √(a + i a tan(c + d x)) after t = tan(c + d x)). With n = lcm of the q's
# and u = L^(1/n) (principal branches: L^(p/q) = u^(pn/q)), x = (n₀ - d₀uⁿ)/(d₁uⁿ - n₁) and
#   ∫ f dx = ∫ f(x(u)) x′(u) du,  x′(u) = n uⁿ⁻¹ (n₁d₀ - n₀d₁)/(d₁uⁿ - n₁)²
# a rational integrand in u over ℚ(i)(…), whose real-form answer (in the real variable u) continues analytically
# to the complex u = L^(1/n). (Step IP, i as a parameter, misses these: √(1 + i t)/(1 + t²) is elementary only
# because 1 + t² = (1 + i t)(1 - i t).) The answer is checked numerically in the outermost call (step CI).
# ---------------------------------------------------------------------------

# a constant of ℚ(i)(t₁, …) as a term re + im·i
function cterm_complex(b::Builder, c, gens)
    C = typeof(c)
    is_complex_field(C) || return cterm(b, c)
    σ = cconj_g(gens, c)
    two = cfromQ(C, Q(2))
    r, s = (c + σ) / two, (c - σ) / (two * cimag(C))
    iszero(s) && return cterm(b, r)
    it = isone(s) ? b.lift(im) : mk(b, :*, cterm(b, s), b.lift(im))
    return iszero(r) ? it : mk(b, :+, cterm(b, r), it)
end

# a fraction over ℚ(i)(…) as a term, its coefficients through cterm_complex (frac_term writes real ones only)
function frac_term_complex(b::Builder, f::Frac{UPoly{C}}, gens) where {C}
    is_complex_field(C) || return frac_term(b, f)
    u = b.x
    function cpoly(p)
        ts = Any[]
        for (k, c) in enumerate(p.c)
            iszero(c) && continue
            mon = k == 1 ? nothing : k == 2 ? u : mk(b, :^, u, b.lift(k - 1))
            ct = cterm_complex(b, c, gens)
            push!(ts, mon === nothing ? ct : isone(c) ? mon : mk(b, :*, ct, mon))
        end
        return isempty(ts) ? b.lift(0) : length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
    end
    return isone(f.den) ? cpoly(f.num) : mk(b, :/, cpoly(f.num), cpoly(f.den))
end

function real_radicand_retry(f, x, ut0, T, el; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    all(c -> cconj_g(T.consts, c) == c, [el.num.c; el.den.c]) || return nothing
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    ur = frac_term(b0, el)
    has_imag_unit(ur) && return nothing
    us = string(ut0)
    function walk(t)
        safe_iscall(t) || return t
        args = arguments(t)
        isempty(args) && return t
        rp = radical_parts(t)
        if rp !== nothing && string(rp[2]) == us
            return rp[1] == Q(1) // 2 ? mk(b0, :sqrt, ur) : mk(b0, :^, ur, cterm(b0, rp[1]))
        end
        return b0.build(op_function(t), (walk(a) for a in args)...)
    end
    return try
        risch_integrate(walk(f), x; build = b0.build, lift = b0.lift, verify = verify)
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        nothing
    end
end

# g ∈ ℚ(i)(a, …)(x) as (g_re, g_im) terms (nothing for a zero part), or nothing (g not rational in x, or real)
function complex_rational_parts(g, xk::String, b0::Builder)
    T, el = try
        build_tower(g, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    isempty(T.levels) || return nothing
    C = ctype(T)
    is_complex_field(C) || return nothing
    P = typeof(el.num)
    cj(p) = P([cconj_g(T.consts, c) for c in p.c])
    σel = frac(cj(el.num), cj(el.den))
    kc(c) = frac(P([c]))
    two = cfromQ(C, Q(2))
    re, imp = (el + σel) * kc(inv(two)), (el - σel) * kc(inv(two * cimag(C)))
    b = Builder(b0.build, b0.lift, b0.x, T.consts)
    return (iszero(re) ? nothing : frac_term(b, re)), (iszero(imp) ? nothing : frac_term(b, imp))
end

function integrate_complex_linear_radicals(f, x, rads, T, el; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    C = ctype(T)
    N, Dn = el.num, el.den
    (degree(N) <= 1 && degree(Dn) <= 1 && degree(N) + degree(Dn) >= 1) || return nothing
    ut0 = rads[1][2]
    co(p, i) = i <= length(p.c) ? p.c[i] : zero(C)
    n1, n0, d1, d0 = co(N, 2), co(N, 1), co(Dn, 2), co(Dn, 1)
    det = n1 * d0 - n0 * d1
    iszero(det) && return nothing
    # a parameter factor of the radicand out first (step RK: √(a + i a t) = √a √(1 + i t), a > 0), so that the
    # rational integral in u is free of it: in ℚ(a)(u) the log part of 1/((u² - a)²(u² - 2a)) needs √a (a RootSum),
    # in ℚ(u) it does not (cot(c + d x)² √(a + i a tan(c + d x)) after step MR's s = tan(c + d x))
    if has_param(ut0, xk)
        gK = split_radicand_content(f, x, xk, build, lift)
        if gK !== nothing
            g, Kr = gK
            # the constant factors (√a) out of the product: inside, the residues are in ℚ(√a) (√(-1/(8a)) and an
            # atan, for tan³/√(a + i a tan))
            bk = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
            fs = product_factors!(Any[], g, 1)
            pw(t, e) = e == 1 ? t : mk(bk, :^, t, bk.lift(e))
            cf = Any[pw(t, e) for (t, e) in fs if !has_leaf(t, xk)]
            rest = Any[pw(t, e) for (t, e) in fs if has_leaf(t, xk)]
            cg = nothing
            if !isempty(cf) && !isempty(rest)
                cg = length(cf) == 1 ? cf[1] : mk(bk, :*, cf...)
                g = length(rest) == 1 ? rest[1] : mk(bk, :*, rest...)
            end
            r = try
                risch_integrate(g, x; build = build, lift = lift, verify = verify)
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            end
            (r === nothing || r isa IntegralWithRootSums) || return scale_answer(bk, Kr, cg === nothing ? r : mk(bk, :*, cg, r))
        end
    end
    n = lcm([Int(denominator(e)) for (e, _) in rads])
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    ct(c) = cterm_complex(b0, c, T.consts)
    u = b0.x
    un = n == 1 ? u : mk(b0, :^, u, b0.lift(n))
    lin(α, t, β) = begin                                # α t + β as a term (α, β ∈ C)
        p = iszero(α) ? nothing : isone(α) ? t : mk(b0, :*, ct(α), t)
        p === nothing ? ct(β) : iszero(β) ? p : mk(b0, :+, p, ct(β))
    end
    # x(u) = (n₀ - d₀uⁿ)/(d₁uⁿ - n₁), x′(u) = n uⁿ⁻¹ det/(d₁uⁿ - n₁)²
    num_x, den_x = lin(-d0, un, n0), lin(d1, un, -n1)
    xu = isone(-n1) && iszero(d1) ? num_x : mk(b0, :/, num_x, den_x)
    du = mk(b0, :*, ct(cfromQ(C, Q(n)) * det), n == 1 ? b0.lift(1) : n == 2 ? u : mk(b0, :^, u, b0.lift(n - 1)))
    du = iszero(d1) ? mk(b0, :/, du, mk(b0, :^, ct(-n1), b0.lift(2))) : mk(b0, :/, du, mk(b0, :^, den_x, b0.lift(2)))
    us = string(ut0)
    function walk(t)
        safe_iscall(t) || return string(t) == xk ? xu : t
        args = arguments(t)
        isempty(args) && return t
        rp = radical_parts(t)
        if rp !== nothing && string(rp[2]) == us
            k = rp[1] * n
            isone(denominator(k)) || return nothing
            kk = Int(numerator(k))
            return kk == 1 ? u : mk(b0, :^, u, b0.lift(kk))
        end
        as = Any[walk(a) for a in args]
        any(isnothing, as) && return nothing
        return b0.build(op_function(t), as...)
    end
    g = walk(f)
    g === nothing && return nothing
    g = mk(b0, :*, g, du)
    # a rational g = g_re + i g_im (real rational functions of u): each part on the real route, whose log parts
    # are in closed form where the route over ℚ(i) left RootSums (1/(u⁵(2 - u³)): cube roots of 2)
    # with parameters, the binomial partial fractions over ℚ(i) first (step EB)
    G0 = n == 2 && has_param_not_i(g, xk) ? integrate_even_binomials(g, xk, b0) : nothing
    parts = G0 === nothing ? complex_rational_parts(g, xk, b0) : nothing
    G = G0 !== nothing ? G0 : try
            if parts === nothing
                risch_integrate(g, x; build = b0.build, lift = b0.lift, verify = verify)
        else
                gr, gi = parts
                Gs = Any[risch_integrate(h, x; build = b0.build, lift = b0.lift, verify = verify) for h in (gr, gi) if h !== nothing]
                any(F -> F isa IntegralWithRootSums, Gs) && return nothing
                Gi = gi === nothing ? nothing : isone(length(Gs)) ? Gs[1] : Gs[2]
                Gi === nothing ? Gs[1] : (
                    gr === nothing ? mk(b0, :*, b0.lift(im), Gi) :
                    mk(b0, :+, Gs[1], mk(b0, :*, b0.lift(im), Gi))
                )
        end
    catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            return nothing
    end
    (G isa IntegralWithRootSums || has_special(G)) && return nothing
    root = n == 2 ? mk(b0, :sqrt, ut0) : mk(b0, :^, ut0, cterm(b0, Q(1) // n))
    function walk_back(t)
        safe_iscall(t) || return string(t) == xk ? root : t
        args = arguments(t)
        isempty(args) && return t
        return b0.build(op_function(t), (walk_back(a) for a in args)...)
    end
    return walk_back(G)
end

# a parameter in t other than i (has_param counts the imaginary unit)
has_param_not_i(t, xk::String) = is_imag_unit(t) ? false :
    safe_iscall(t) && !isempty(arguments(t)) ? any(a -> has_param_not_i(a, xk), arguments(t)) : has_param(t, xk)

# a symbol other than the integration variable (a parameter) in t
has_param(t, xk::String) = safe_iscall(t) && !isempty(arguments(t)) ? any(a -> has_param(a, xk), arguments(t)) :
    (string(t) != xk && leaf_rational(t) === nothing && !is_e_const(t) && !(string(t) in ("pi", "π")))

# step SO: the caller's sign oracle, the `sign` keyword of `risch_integrate`. Called with a parameter
# expression (a term built like the answer), it returns +1, -1, 0 or nothing (undecided). Every decision
# that depends on the sign of a parameter expression asks it first (`param_sign`, `csign`); undecided
# ones are made at the parameter values of `param_value`, the k-th parameter set to -k when the oracle
# says it is negative, so that the two agree. Without an oracle, the values are 1, 2, … as before.
struct SignOracle
    f::Any
    build::Any
    lift::Any
    x::Any
    cache::Dict{Any, Union{Int, Nothing}}
end
const SIGN_ORACLE = Base.ScopedValues.ScopedValue{Union{Nothing, SignOracle}}(nothing)
# the oracle's 0 for an expression that is not identically 0: a special case of the parameters. Not a
# RischNotImplemented, which other methods catch to try theirs (that do not ask); `risch_integrate` turns
# it into one.
struct SignOracleZero <: Exception
    msg::String
end

function oracle_ask(o::SignOracle, key, t)
    return get!(o.cache, key) do
        s = o.f(t)
        s === nothing && return nothing
        s in (-1, 0, 1) || throw(ArgumentError("the sign oracle returned $s for $t: +1, -1, 0 or nothing expected"))
        Int(s)
    end
end
# the oracle's sign of a constant c (not identically 0), or nothing (no oracle, undecided, or c has no term)
function oracle_sign(c, consts)
    o = SIGN_ORACLE[]
    o === nothing && return nothing
    t = try
        cterm(Builder(o.build, o.lift, o.x, consts), c)
    catch err
        # (or constants of another term type, Expr symbols from an inner Expr call beside the caller's SymEngine
        # build: undecided, and step RK's sign-free K applies)
        (err isa RischNotImplemented || err isa RischError || err isa MethodError) || rethrow()
        return nothing
    end
    s = oracle_ask(o, (c, consts), t)
    s == 0 && throw(SignOracleZero("the sign oracle says $t = 0: a special case of the parameters"))
    return s
end
# the oracle's sign of a term t in the parameters (built like the answer), or nothing (no oracle, undecided)
function term_oracle_sign(t)
    o = SIGN_ORACLE[]
    o === nothing && return nothing
    s = oracle_ask(o, string(t), t)
    s == 0 && throw(SignOracleZero("the sign oracle says $t = 0: a special case of the parameters"))
    return s
end
# step SO, log arguments: with an oracle, each c·log(w) of the answer (a summand, w depending on x) becomes
# log(-w) where the oracle says w < 0 (on the caller's domain, assumptions about x included): the same
# derivative, and real there. Undecided, or without an oracle, log(w) stays: on an interval where w < 0 it
# differs from a real antiderivative by the constant iπ·c (the convention of Mathematica). A log inside
# another function is left alone: in log(1 + log x) the inner log is not a summand, and log(-x) would change
# the answer. The term is returned as it is (===) when nothing changes.
function oracle_real_logs(t, bd::Builder, xk::String, o::SignOracle)
    safe_iscall(t) || return t
    n, args = opname(operation(t)), arguments(t)
    sub(a) = oracle_real_logs(a, bd, xk, o)
    function rebuild(f, new)
        all(((a, b),) -> a === b, zip(args, new)) && return t
        return f(new...)
    end
    if n === :+
        return rebuild((as...) -> mk(bd, :+, as...), Any[sub(a) for a in args])
    elseif n === :*
        k = findall(a -> depends_on(a, xk), args)
        length(k) == 1 || return t
        return rebuild((as...) -> mk(bd, :*, as...), Any[i == k[1] ? sub(a) : a for (i, a) in enumerate(args)])
    elseif n === :-
        return rebuild((as...) -> bd.build(-, as...), Any[sub(a) for a in args])
    elseif n === :/ && length(args) == 2 && !depends_on(args[2], xk)
        return rebuild((as...) -> mk(bd, :/, as...), Any[sub(args[1]), args[2]])
    elseif n === :log && length(args) == 1 && depends_on(args[1], xk)
        oracle_ask(o, string(args[1]), args[1]) == -1 && return mk(bd, :log, neg_term(bd, args[1]))
    end
    return t
end
# -w as a term: the sign taken into a numerator, the terms of a sum or a rational factor
function neg_term(bd::Builder, w)
    if safe_iscall(w)
        n, args = opname(operation(w)), arguments(w)
        n === :/ && length(args) == 2 && return mk(bd, :/, neg_term(bd, args[1]), args[2])
        n === :+ && return mk(bd, :+, Any[neg_term(bd, a) for a in args]...)
        if n === :* && (r = leaf_rational(args[1])) !== nothing
            rest = args[2:end]
            return isone(-r) ? (length(rest) == 1 ? rest[1] : mk(bd, :*, rest...)) : mk(bd, :*, cterm(bd, -Q(r)), rest...)
        end
    elseif (r = leaf_rational(w)) !== nothing
        return cterm(bd, -Q(r))
    end
    return mk(bd, :*, bd.lift(-1), w)
end
# the sign of the parameter g itself: -1 when the oracle says g < 0, else +1
function oracle_sym_sign(g::ConstGen)
    o = SIGN_ORACLE[]
    o === nothing && return 1
    s = oracle_ask(o, string(g.term), g.term)
    s == 0 && throw(SignOracleZero("the sign oracle says $(g.term) = 0: a special case of the parameters"))
    return s == -1 ? -1 : 1
end

# the value of a parameter constant with the k-th parameter (alphabetically) set to ±k (the sign from the
# oracle), or nothing
function param_value(c, consts)
    syms = sort([g for g in consts if g.kind === :sym]; by = g -> string(g.term))
    names = [string(g.term) for g in syms]
    sgs = [oracle_sym_sign(g) for g in syms]           # (outside the try: the oracle's special case is thrown)
    eb = Builder(expr_build, identity, :x, consts)
    function ev(e, sh)
        if e isa Expr && e.head === :call
            return op_function(e)(map(a -> ev(a, sh), e.args[2:end])...)
        end
        k = findfirst(==(string(e)), names)            # (before Number: SymEngine's symbols are Numbers)
        k === nothing || return float(sgs[k] * (k + sh))
        r = leaf_rational(e)
        r === nothing && throw(RischError("no value for $e"))
        return float(r)
    end
    return try
        ct = cterm(eb, c)
        v = ev(ct, 0)
        # a nonzero c that vanishes there (b - 1, b² - 1 at b = 1: (1 + (b² - 1) cos²t)^(3/2), SymPy audit
        # risch-radical-with-parameter-unsupported-r12): the values k + 1/2 instead
        (iszero(v) && !iszero(c)) && (v = ev(ct, 1 // 2))
        v isa Real && isfinite(v) ? v : nothing
    catch
        nothing
    end
end

# the sign of a constant c: exact when c is rational, else the oracle's, else its sign at `param_value`;
# nothing when undecided
function param_sign(c, consts)
    r = crational(c)
    r === nothing || return Int(sign(r))
    s = oracle_sign(c, consts)
    s === nothing || return s
    v = param_value(c, consts)
    return v === nothing ? nothing : Int(sign(v))
end

# step PS: f ∈ ℚ(a, …)(x) homogeneous in x and a parameter a: f(a u)·a = aᵏ g(u) with g ∈ ℚ(u)
# (1/(x³ + a³) = a⁻³/(u³ + 1)). g is integrated over ℚ (real forms with √3, …) and u = x/a put back:
# ∫ f dx = aᵏ G(x/a). Used instead of a RootSum over ℚ(a, …); nothing when f is not of this kind.
function integrate_param_scaled(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    T, el = try
        build_tower(f, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    (isempty(T.levels) && real_param_field(ctype(T))) || return nothing
    C = ctype(T)
    for j in eachindex(T.consts)
        T.consts[j].kind === :sym || continue
        # the coefficients cᵢ aʲ… of N(a u): each must be r·a^m with one m for all of them
        function scaled(p)
            m, qs = nothing, Q[]
            for (i, c) in enumerate(p.c)
                if iszero(c)
                    push!(qs, Q(0))
                    continue
                end
                mono = const_monomial(c)
                mono === nothing && return nothing
                r, ks = mono
                all(((jj, _),) -> jj == j, ks) || return nothing
                e = (isempty(ks) ? 0 : ks[1][2]) + (i - 1)
                m === nothing ? (m = e) : (m == e || return nothing)
                push!(qs, r)
            end
            return m, QX(qs)
        end
        sn, sd = scaled(el.num), scaled(el.den)
        (sn === nothing || sd === nothing) && continue
        k = sn[1] - sd[1] + 1
        b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
        G = risch_integrate(frac_term(b0, frac(sn[2], sd[2])), x; build = b0.build, lift = b0.lift, verify = verify)
        G isa IntegralWithRootSums && return nothing
        at = T.consts[j].term
        back = mk(b0, :/, b0.x, at)                     # u = x/a
        function walk_back(t)
            safe_iscall(t) || return string(t) == xk ? back : t
            args = arguments(t)
            isempty(args) && return t
            return b0.build(op_function(t), (walk_back(a) for a in args)...)
        end
        Gx = walk_back(G)
        return iszero(k) ? Gx : mk(b0, :*, isone(k) ? at : mk(b0, :^, at, b0.lift(k)), Gx)
    end
    return nothing
end

# an n-th root of c in C = ℚ or ℚ(t₁, …) (c > 0 in ℚ when n is even), or nothing
cnthroot(c::Q, n::Int) = (c > 0 || isodd(n)) ? rat_root(c, n) : nothing
function cnthroot(c::Frac{<:UPoly}, n::Int)
    a = pnthroot(c.num, n)
    a === nothing && return nothing
    b = pnthroot(c.den, n)
    return b === nothing ? nothing : frac(a, b)
end
function pnthroot(p::UPoly{B}, n::Int) where {B}
    iszero(p) && return nothing
    l = cnthroot(lc(p), n)
    l === nothing && return nothing
    r = UPoly{B}(B[l])
    for (a, e) in squarefree(p)
        e % n == 0 || return nothing
        r = r * a^(e ÷ n)
    end
    return r^n == p ? r : nothing
end

# step BN: f ∈ C(x) (C = ℚ or ℚ(a, …)) with denominator λ xʲ (xⁿ + c)ᵏ, n ≥ 3, whose residues need a RootSum
# (c not ± an n-th power: 1/(x³ - 2), 1/(a x³ - b)). With ρ = |c|^(1/n) (an opaque constant, positive by
# `param_sign`) and x = ρ u, xⁿ + c = |c| (uⁿ ± 1) (also a biquadratic x⁴ + b x² + c, c > 0, with
# γ = b/√c rational: c (u⁴ + γ u² + 1), as for 1/(16π⁴x⁴ - 4π²x² + 1), SymPy #28657); the numerator
# N(ρu) = Σ Nᵢ ρⁱ uⁱ, and
# ρ^(i+1-j) = |c|^q ρ^m (i + 1 - j = qn + m), so by linearity
#   ∫ f dx = Σᵢ Nᵢ |c|^(q-k)/λ · ρ^m ∫ uⁱ⁻ʲ/(uⁿ ± 1)ᵏ du,
# each integral over ℚ (real forms with √3, √2, …); then u = x/ρ. Nothing when one of them needs a RootSum.
function integrate_binomial_scaled(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    T, el = try
        build_tower(f, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    C = ctype(T)
    (isempty(T.levels) && (C === Q || real_param_field(C))) || return nothing
    Dn = el.den
    j = findfirst(!iszero, Dn.c) - 1                   # Dn = xʲ R, R(0) ≠ 0
    R = UPoly{C}(Dn.c[(j + 1):end])
    sf = squarefree(R)
    (length(sf) == 1 && degree(sf[1][1]) >= 3) || return nothing
    Qf, k = sf[1]
    n = degree(Qf)
    c = Qf.c[1]
    pos(c) = param_sign(c, T.consts) == 1
    γ = nothing                                        # Qf = x⁴ + b x² + c: c (u⁴ + γ u² + 1), γ = b/√c
    # a shifted binomial ((A + x)⁴ - C⁴, SymPy #8954): with s the x^(n-1) coefficient over n lc, f(u - s) has
    # Qf(u - s) free of u^(n-1); step BN in u, then u = x + s (once: the shifted Qf is not shifted again)
    if !iszero(Qf.c[n]) && !BN_SHIFTED[]
        sh = Qf.c[n] / (cfromQ(C, Q(n)) * Qf.c[n + 1])
        comp(p) = (
            y = UPoly{C}([-sh, one(C)]); acc = zero(UPoly{C}); for a in reverse(p.c)
                acc = acc * y + UPoly{C}([a])
            end; acc
        )
        Qs = comp(Qf)
        iszero(Qs.c[n]) || return nothing
        all(iszero, Qs.c[2:(n - 1)]) || (n == 4 && iszero(Qs.c[2])) || return nothing
        bds = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
        g = frac_term(bds, frac(comp(el.num), comp(el.den)))
        BN_SHIFTED[] = true
        G = try
            integrate_binomial_scaled(g, x; build = build, lift = lift, verify = verify)
        finally
            BN_SHIFTED[] = false
        end
        G === nothing && return nothing
        xs = mk(bds, :+, bds.x, cterm(bds, sh))
        unshift(t) = isnode(t) ? term_rebuild(bds, t, Any[unshift(a) for a in arguments(t)]) : (string(t) == xk ? xs : t)
        return unshift(G)
    end
    if !all(iszero, Qf.c[2:n])                         # Qf = xⁿ + c, or that biquadratic
        (n == 4 && iszero(Qf.c[2]) && iszero(Qf.c[4]) && pos(c)) || return nothing
        b = Qf.c[3]
        g2 = crational(b * b / c)                      # γ² ∈ ℚ, γ = ±√(b²/c) (the sign of b)
        (g2 === nothing || g2 <= 0) && return nothing
        g = rat_root(g2, 2)
        g === nothing && return nothing
        γ = pos(b) ? g : pos(-b) ? -g : return nothing
    end
    σ = pos(c) ? 1 : -1
    iseven(n) && σ == -1 && !pos(-c) && return nothing  # (no sign at the parameter values)
    r = cfromQ(C, Q(σ)) * c                            # |c|, ρⁿ = r
    isone(r) && return nothing                         # (already uⁿ ± 1, or u⁴ + γu² + 1 over ℚ)
    lcD = lc(Dn)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    # ρ itself when |c| is an n-th power in C (a³: ρ = a, positive at the parameter values), else |c|^(m/n)
    ρ = cnthroot(r, n)
    ρ !== nothing && !pos(ρ) && (ρ = -ρ)
    ρpow(m) = ρ === nothing ? mk(bd, :^, cterm(bd, r), bd.lift(Q(m) // n)) : cterm(bd, ρ^m)
    Q0 = QX([i == 0 ? Q(σ) : i == n ? Q(1) : (i == 2 && γ !== nothing) ? γ : Q(0) for i in 0:n])^k
    terms = Any[]
    for (i, Ni) in enumerate(el.num.c)
        i -= 1
        iszero(Ni) && continue
        q, m = fldmod(i + 1 - j, n)
        coef = Ni * r^(q - k) / lcD
        num, den = i >= j ? (QX([l == i - j ? Q(1) : Q(0) for l in 0:(i - j)]), Q0) :
            (one(QX), QX([l == j - i ? Q(1) : Q(0) for l in 0:(j - i)]) * Q0)
        G = risch_integrate(frac_term(bd, frac(num, den)), x; build = build, lift = lift, verify = verify)
        G isa IntegralWithRootSums && return nothing
        push!(terms, m == 0 ? mk(bd, :*, cterm(bd, coef), G) : mk(bd, :*, cterm(bd, coef), ρpow(m), G))
    end
    isempty(terms) && return bd.lift(0)
    tot = length(terms) == 1 ? terms[1] : mk(bd, :+, terms...)
    back = mk(bd, :/, bd.x, ρpow(1))
    bk(t) = isnode(t) ? term_rebuild(bd, t, Any[bk(a) for a in arguments(t)]) : (string(t) == xk ? back : t)
    return bk(tot)
end

# step PB: a binomial radicand with parameters, A + B xⁿ (n ≥ 3), where A = α t or B = β t for a parameter t
# found nowhere else in the radicand ((a + b x³)^(1/3)/x⁸). With s = |A/B|^(1/n) and x = s u the radicand is
# A (1 + σ uⁿ), σ = sign(B/A), free of parameters but for its factor. The symbol t stands for s in the integrand
# in u (the other parameter is solved for it: A = α t gives α t = σ B sⁿ, B = β t gives β t = σ A/sⁿ), so
#   (A + B xⁿ)^e = |K|^e (sgn K · R(u))^e,  K = B sⁿ, R = σ + uⁿ (A = α t), or K = A, R = 1 + σ uⁿ (B = β t),
# |K|^e = |B|^e s^(n e) or |A|^e, and xᵐ = sᵐ uᵐ (s > 0). The integrand in u has rational coefficients in its
# radicand, and ∫ f dx = ∫ f(s u) s du; then u = x/s and t = s. Nothing when f has another radical, the
# signs are undecided, or the integral in u is refused.
function integrate_param_binomial(f, x, rads; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    ut0 = rads[1][2]
    all(((_, u),) -> string(u) == string(ut0), rads) || return nothing
    T, el = try
        build_tower(ut0, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    (isempty(T.levels) && isone(el.den)) || return nothing
    C = ctype(T)
    is_tfield(C) || return nothing
    N = el.num
    n = degree(N)
    (n >= 3 && count(!iszero, N.c) == 2 && !iszero(N.c[1])) || return nothing
    A, B = N.c[1], N.c[n + 1]
    # (signs at the parameter values when not proven: the answer then holds for those signs. With proven signs only,
    # the other routes, step CB's u = xⁿ for x > 0, were wrong for x < 0 even for a, b > 0)
    pos(c) = param_sign(c, T.consts) == 1
    sg(c) = pos(c) ? 1 : pos(-c) ? -1 : 0
    σ, sA, sB = sg(B / A), sg(A), sg(B)
    (σ == 0 || sA == 0 || sB == 0) && return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    # the parameter t: A = α t (case :A) or B = β t (case :B), t not in the other coefficient
    function single(c, other)
        m = const_monomial(c)
        (m !== nothing && length(m[2]) == 1 && m[2][1][2] == 1) || return nothing
        g = T.consts[m[2][1][1]]
        g.kind === :sym || return nothing
        has_leaf(cterm(bd, other), string(g.term)) && return nothing
        return (m[1], g.term)
    end
    case, αt = :A, single(A, B)
    αt === nothing && ((case, αt) = (:B, single(B, A)))
    αt === nothing && return nothing
    α, t = αt
    tk = string(t)
    q(r) = bd.lift(r)
    pw(b, e) = isone(e) ? b : mk(bd, :^, b, q(e))
    # t in the integrand in u: A = α t = σ B sⁿ, or B = β t = σ A s⁻ⁿ (s printed as t)
    tsub = case === :A ? mk(bd, :*, q(σ // α), cterm(bd, B), pw(t, n)) :
        mk(bd, :*, q(σ // α), cterm(bd, A), pw(t, -n))
    # |K|^e (sgn K R(u))^e
    Ru = case === :A ? QX([i == 0 ? Q(σ) : i == n ? Q(1) : Q(0) for i in 0:n]) :
        QX([i == 0 ? Q(1) : i == n ? Q(σ) : Q(0) for i in 0:n])
    sK = case === :A ? sB : sA
    Rt = poly_term(bd, sK == 1 ? Ru : -Ru)
    function radval(e)
        Ke = case === :A ? mk(bd, :*, pw(cterm(bd, sB == 1 ? B : -B), e), pw(t, n * e)) :
            pw(cterm(bd, sA == 1 ? A : -A), e)
        return mk(bd, :*, Ke, isone(2e) ? mk(bd, :sqrt, Rt) : pw(Rt, e))
    end
    xs = mk(bd, :*, t, bd.x)
    function walk(t0)
        if !safe_iscall(t0) || isempty(arguments(t0))
            string(t0) == xk && return xs
            string(t0) == tk && return tsub
            return t0
        end
        rp = radical_parts(t0)
        (rp !== nothing && string(rp[2]) == string(ut0)) && return radval(rp[1])
        args = arguments(t0)
        if opname(operation(t0)) === :^ && length(args) == 2 && string(args[1]) == xk &&
                (m = leaf_rational(args[2]); m !== nothing)
            return mk(bd, :*, pw(t, m), pw(bd.x, m))   # (s u)ᵐ = sᵐ uᵐ, s > 0
        end
        return term_rebuild(bd, t0, Any[walk(a) for a in args])
    end
    g = mk(bd, :*, t, walk(f))
    G = try
        risch_integrate(g, x; build = bd.build, lift = bd.lift, verify = verify)
    catch err
        (err isa RischNotImplemented || err isa NotElementary) || rethrow()
        return nothing
    end
    G isa IntegralWithRootSums && return nothing
    # s = |A/B|^(1/n) in the original parameters, then u = x/s, t = s (at once)
    sback = pw(cterm(bd, sg(A / B) == 1 ? A / B : -A / B), Q(1) // n)
    xback = mk(bd, :/, bd.x, sback)
    function back(t0)
        if !safe_iscall(t0) || isempty(arguments(t0))
            string(t0) == xk && return xback
            string(t0) == tk && return sback
            return t0
        end
        return term_rebuild(bd, t0, Any[back(a) for a in arguments(t0)])
    end
    return back(G)
end

# step PS for radicals: x = p u with p a parameter, a radicand homogeneous in (x, p), U(p u) = p^m U₀(u) with U₀
# free of p, written p^(me) U₀^e (p > 0; p^(me) an opaque constant when me ∉ ℤ): ∫ g(x) dx = ∫ g(p u) p du,
# then u = x/p. Nothing when no parameter gives an answer without a RootSum.
function integrate_scaled_radicals(g, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize g x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(g, x) : build, lift === nothing ? auto_lift(g, x) : lift, x)
    ps = Dict{String, Any}()
    collect_params(t) = isnode(t) ? foreach(collect_params, arguments(t)) :
        (has_param(t, xk) && (ps[string(t)] = t))
    collect_params(g)
    for (pk, p) in ps
        px = mk(bd, :*, p, bd.x)
        sx(t) = isnode(t) ? term_rebuild(bd, t, Any[sx(a) for a in arguments(t)]) : (string(t) == xk ? px : t)
        ok = Ref(true)
        function rw(t)
            isnode(t) || return string(t) == xk ? px : t
            rp = radical_parts(t)
            if rp !== nothing && depends_on(rp[2], xk)
                e, u = rp
                T, el = try
                    build_tower(sx(u), xk)
                catch err
                    (err isa RischNotImplemented || err isa RischError) || rethrow()
                    ok[] = false
                    return t
                end
                j = findfirst(c -> c.kind === :sym && string(c.term) == pk, T.consts)
                if !isempty(T.levels) || j === nothing
                    ok[] = false
                    return t
                end
                hn, hd = hom_in(el.num, j), hom_in(el.den, j)
                if hn === nothing || hd === nothing
                    ok[] = false
                    return t
                end
                me = (hn[1] - hd[1]) * e
                U0 = frac_term(bd, frac(hn[2], hd[2]))
                r0 = isone(e * 2) ? mk(bd, :sqrt, U0) : mk(bd, :^, U0, bd.lift(e))
                iszero(me) && return r0
                return mk(bd, :*, isone(me) ? p : mk(bd, :^, p, bd.lift(me)), r0)
            end
            return term_rebuild(bd, t, Any[rw(a) for a in arguments(t)])
        end
        h = mk(bd, :*, rw(g), p)
        ok[] || continue
        # radical-free subterms homogeneous in p: p^k times a rational term free of p (a x + a = a (x + 1))
        function norm(t)
            isnode(t) || return t
            if depends_on(t, xk) && has_param(t, xk) && isempty(collect_radicals(t, xk))
                T, el = try
                    build_tower(t, xk)
                catch err
                    (err isa RischNotImplemented || err isa RischError) || rethrow()
                    (nothing, nothing)
                end
                if T !== nothing && isempty(T.levels)
                    j = findfirst(c -> c.kind === :sym && string(c.term) == pk, T.consts)
                    hn, hd = j === nothing ? (nothing, nothing) : (hom_in(el.num, j), hom_in(el.den, j))
                    if hn !== nothing && hd !== nothing
                        k = hn[1] - hd[1]
                        r = frac_term(bd, frac(hn[2], hd[2]))
                        return iszero(k) ? r : mk(bd, :*, isone(k) ? p : mk(bd, :^, p, bd.lift(k)), r)
                    end
                end
            end
            return term_rebuild(bd, t, Any[norm(a) for a in arguments(t)])
        end
        h = norm(h)
        # the factors of the product, those free of x in front (step IT takes them out of the integral)
        facs = Any[]
        flat(t) = (isnode(t) && opname(operation(t)) === :*) ? foreach(flat, arguments(t)) : push!(facs, t)
        flat(h)
        cf, xf = [t for t in facs if !depends_on(t, xk)], [t for t in facs if depends_on(t, xk)]
        prod_t(l) = isempty(l) ? bd.lift(1) : length(l) == 1 ? l[1] : mk(bd, :*, l...)
        h = isempty(cf) ? prod_t(xf) : mk(bd, :*, prod_t(cf), prod_t(xf))
        H = try
            risch_integrate(h, x; build = build, lift = lift, verify = verify)
        catch err
            (err isa RischNotImplemented || err isa NotElementary) || rethrow()
            continue
        end
        H isa IntegralWithRootSums && continue
        back(t) = isnode(t) ? term_rebuild(bd, t, Any[back(a) for a in arguments(t)]) :
            (string(t) == xk ? mk(bd, :/, bd.x, p) : t)
        return back(H)
    end
    return nothing
end

# the coefficients of q as r_i p^m with one m (p the j-th generator): (m, ∑ r_i xⁱ), else nothing
function hom_in(q, j::Int)
    m, qs = nothing, Q[]
    for c in q.c
        iszero(c) && (push!(qs, Q(0)); continue)
        mono = const_monomial(c)
        mono === nothing && return nothing
        r, ks = mono
        all(((jj, _),) -> jj == j, ks) || return nothing
        mm = isempty(ks) ? 0 : ks[1][2]
        m === nothing ? (m = mm) : (m == mm || return nothing)
        push!(qs, r)
    end
    return (m === nothing ? 0 : m), QX(qs)
end

# ---------------------------------------------------------------------------
# Step PL: rational functions over a parameter field whose denominator is a power of one quadratic (or
# linear) polynomial with parameters, (b₁ + c₁x)/(a + 2bx + cx²)⁴: Hermite reduction over ℚ(a, b, c, b₁, c₁)
# swells (×10 per power). With x = s u + h (as in step PR), Q(su + h) = κ Q₀(u), Q₀ ∈ ℚ[u]; the numerator is
# Σ nᵢ sⁱ uⁱ with nᵢ constants, sⁱ = r^⌊i/2⌋ s^(i mod 2) (s² = r ∈ the field; s itself may be an opaque
# √r). By linearity ∫ f dx = s κ⁻ᵏ Σ nᵢ sⁱ ∫ uⁱ/Q₀(u)ᵏ du, each integral over ℚ; then u = (x - h)/s.
# ---------------------------------------------------------------------------
function integrate_param_linear(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    T, el = try
        build_tower(f, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    (isempty(T.levels) && real_param_field(ctype(T))) || return nothing
    C = ctype(T)
    Dn = el.den
    sf = squarefree(Dn)
    (length(sf) == 1 && sf[1][2] >= 2) || return nothing
    Qf, k = sf[1]
    lcD = lc(Dn)                                       # Dn = lcD Qf^k (Qf monic)
    co(p, i) = i <= length(p.c) ? p.c[i] : zero(C)
    pos(c) = param_sign(c, T.consts) == 1
    if degree(Qf) == 1                                  # Qf = x - x₀: u = x - x₀, Q₀ = u
        s, r, h, κ, Q0 = one(C), one(C), -co(Qf, 1), one(C), QX(Q[0, 1])
    elseif degree(Qf) == 2
        B, Cc = co(Qf, 2), co(Qf, 1)                    # x² + Bx + Cc = (x + B/2)² + D
        h = -B * cfromQ(C, Q(1, 2))
        D = Cc - B * B * cfromQ(C, Q(1, 4))
        iszero(D) && return nothing
        sgn = pos(D) ? 1 : -1                           # D (u² + 1) or -D (u² - 1) with s² = |D|
        r = cfromQ(C, Q(sgn)) * D
        s = csqrt(r)
        s === nothing && (s = (:sqrt, r))
        κ, Q0 = r, QX(Q[sgn, 0, 1])
    else
        return nothing
    end
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    st = s isa Tuple ? mk(bd, :sqrt, cterm(bd, s[2])) : cterm(bd, s)
    # numerator N(s u + h) = Σᵢ nᵢ sⁱ uⁱ: Taylor coefficients at h
    N = el.num
    terms = Any[]                                       # s^(i+1): r^((i+1)/2) for odd i, r^(i/2) s for even i
    for i in 0:degree(N)
        # nᵢ = N⁽ⁱ⁾(h)/i!
        Ni = N
        for _ in 1:i
            Ni = deriv(Ni)
        end
        ni = foldr((c, acc) -> acc * h + c, Ni.c; init = zero(C)) / cfromQ(C, Q(factorial(big(i))))
        iszero(ni) && continue
        coef = ni * r^(i ÷ 2) / (lcD * κ^k)             # × s^(i mod 2) × s (dx = s du)
        coef = isodd(i) ? coef * r : coef
        G = risch_integrate(
            frac_term(bd, frac(QX([j == i ? Q(1) : Q(0) for j in 0:i]), Q0^k)), x;
            build = build, lift = lift, verify = verify
        )
        G isa IntegralWithRootSums && return nothing
        ct = cterm(bd, coef)
        push!(terms, isodd(i) ? mk(bd, :*, ct, G) : mk(bd, :*, ct, st, G))
    end
    isempty(terms) && return bd.lift(0)
    tot = length(terms) == 1 ? terms[1] : mk(bd, :+, terms...)
    xh = iszero(h) ? bd.x : mk(bd, :+, bd.x, cterm(bd, -h))
    back = (s isa Tuple || !isone(s)) ? mk(bd, :/, xh, st) : xh
    bk(t) = isnode(t) ? term_rebuild(bd, t, Any[bk(a) for a in arguments(t)]) : (string(t) == xk ? back : t)
    return bk(tot)
end

# ---------------------------------------------------------------------------
# Step PM: a radicand with parameters and repeated factors (multiplicities), u = c sⁿ W/V (s ∈ K(x);
# W, V ∈ K[x] keep the multiplicities mod n; K the parameter field), its radicals of even index n.
# Y = u^(1/n)/s satisfies Yⁿ = w = c W/V, and on the real line Y = ±w^(1/n), the sign σ = Y/w^(1/n)
# locally constant. With F± the integrals of f where u^(k/n) is (±s w^(1/n))ᵏ,
#   ∫ f = (F₊ + F₋)/2 + σ (F₊ - F₋)/2,
# and F₋ = ±F₊ when u occurs once (an odd or even power). For w = c constant (√((a + bx)²) = (a + bx)·σ)
# w^(1/n) = ρ ∈ K is needed (c = ρⁿ); s is taken as ρ s, and σ = u^(1/n)/s multiplies F₊, as Rubi writes it.
# ---------------------------------------------------------------------------

function integrate_param_repeated(f, x, rads; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    for us in unique(string(u) for (_, u) in rads if has_param(u, xk))
        ut = first(u for (_, u) in rads if string(u) == us)
        n = lcm([Int(denominator(e)) for (e, u) in rads if string(u) == us])
        iseven(n) || continue
        T, el = try
            build_tower(ut, xk)
        catch err
            (err isa RischNotImplemented || err isa RischError) || rethrow()
            continue
        end
        isempty(T.levels) || continue
        C = ctype(T)
        P = UPoly{C}
        function split_n(p)                             # p/lc(p) = Sⁿ W
            S, W = one(P), one(P)
            for (a, m) in squarefree(p)
                S *= a^(m ÷ n)
                W *= a^(m % n)
            end
            return S, W
        end
        SN, WN = split_n(el.num)
        SD, WD = split_n(el.den)
        degree(SN) + degree(SD) > 0 || continue
        c = lc(el.num) / lc(el.den)
        s = frac(SN, SD)
        b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
        wconst = degree(WN) == 0 && degree(WD) == 0
        local wroot                                     # w^(1/n) as a term
        if wconst
            ρ = c
            k = n
            while k > 1 && ρ !== nothing                 # ρⁿ = c, n a power of 2
                iseven(k) || (ρ = nothing; break)
                ρ = csqrt(ρ)
                k ÷= 2
            end
            ρ === nothing && continue
            param_sign(ρ, T.consts) == -1 && (ρ = -ρ)
            s = frac(scale(ρ, SN), SD)                  # ρ s (a + b x for (a + b x)²), and w^(1/n) = 1
            wroot = b0.lift(1)
        else
            wt = frac_term_complex(b0, frac(scale(c, WN), WD), T.consts)
            wroot = n == 2 ? mk(b0, :sqrt, wt) : mk(b0, :^, wt, b0.lift(Q(1, n)))
        end
        st = frac_term_complex(b0, s, T.consts)
        ks = Int[]
        function rewrite(t, sg)
            safe_iscall(t) || return t
            args = arguments(t)
            isempty(args) && return t
            rp = radical_parts(t)
            if rp !== nothing && string(rp[2]) == us
                k = Int(rp[1] * n)
                sg == 1 && push!(ks, k)
                y = wconst ? (sg == 1 ? st : mk(b0, :*, b0.lift(-1), st)) :
                    mk(b0, :*, st, sg == 1 ? wroot : mk(b0, :*, b0.lift(-1), wroot))
                return k == 1 ? y : mk(b0, :^, y, b0.lift(k))
            end
            return term_rebuild(b0, t, Any[rewrite(a, sg) for a in args])
        end
        integ(g) = try
            risch_integrate(g, x; build = b0.build, lift = b0.lift, verify = verify)
        catch err
            (err isa RischNotImplemented || err isa NotElementary) || rethrow()
            nothing
        end
        Fp = integ(rewrite(f, 1))
        (Fp === nothing || Fp isa IntegralWithRootSums) && continue
        un = n == 2 ? mk(b0, :sqrt, ut) : mk(b0, :^, ut, b0.lift(Q(1, n)))
        σ = mk(b0, :/, un, wconst ? st : mk(b0, :*, st, wroot))
        length(ks) == 1 && return isodd(ks[1]) ? mk(b0, :*, σ, Fp) : Fp
        Fm = integ(rewrite(f, -1))
        (Fm === nothing || Fm isa IntegralWithRootSums) && continue
        half = b0.lift(Q(1, 2))
        return mk(
            b0, :+, mk(b0, :*, half, mk(b0, :+, Fp, Fm)),
            mk(b0, :*, half, σ, mk(b0, :+, Fp, mk(b0, :*, b0.lift(-1), Fm)))
        )
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Step LL: radicals of two linear radicands L₁ = a + b x, L₂ = c + d x (with parameters), f = h L₁^E₁ L₂^E₂ (h free of
# them) with E₁ + E₂ an integer, as in (a + bx)^(-3/4) (c + dx)^(-1/4): the product has one radicand,
#   index 2:  L₁^E₁ L₂^E₂ = σ (L₁ L₂)^E₁ L₂^(E₂ - E₁)     (a quadratic: step PR, with its asin, acosh forms)
#   else:     L₁^E₁ L₂^E₂ = σ (L₁/L₂)^E₁ L₂^(E₁ + E₂)    (linear-fractional: step PR)
# σ, the quotient of the two sides, has logarithmic derivative 0: it is locally constant, 1 where L₁, L₂ > 0 and
# ±1 (a root of unity) elsewhere, so ∫ f = σ ∫ g on every interval, for every sign of the parameters. (Without σ,
# √(a + bx) √(a - bx) = √(a² - b²x²) failed for a < 0, where both factors are negative: sample 312.) (g, σ), σ nothing when
# it is 1, or nothing when the radicands are not both linear or (σ ≠ 1) are not plain factors of f.
# ---------------------------------------------------------------------------

function rewrite_two_linear(f, x, rads; build = nothing, lift = nothing, params::Bool = true)
    @nospecialize f x
    xk = string(x)
    us = unique(string(u) for (_, u) in rads)
    (length(us) == 2 && (!params || any(((_, u),) -> has_param(u, xk), rads))) || return nothing
    uts = Any[first(u for (_, u) in rads if string(u) == s) for s in us]
    lin_towers = Any[]
    for ut in uts
        T, el = try
            build_tower(ut, xk)
        catch err
            (err isa RischNotImplemented || err isa RischError) || rethrow()
            return nothing
        end
        (isempty(T.levels) && degree(el.num) == 1 && degree(el.den) == 0) || return nothing
        push!(lin_towers, (T, el))
    end
    n = lcm([Int(denominator(e)) for (e, _) in rads])
    # (radicands over ℚ that are never both positive, √x √(-x - 1): f is nowhere real, and the answer for the
    # merged √(-x - x²) holds on (-1, 0) only, where it is positive; step NP's i √(x + 1) instead)
    if !params
        l1, l2 = (radicand_element(u, xk) for u in uts)
        if l1 !== nothing && l2 !== nothing && isone(l1.den) && isone(l2.den)
            (a1, b1), (a2, b2) = l1.num.c, l2.num.c
            # {L₁ > 0} ∩ {L₂ > 0} = ∅: opposite slopes, the rising one's zero at or beyond the falling one's
            (sign(b1) != sign(b2) && (b1 > 0 ? -a1 / b1 >= -a2 / b2 : -a2 / b2 >= -a1 / b1)) && return nothing
        end
    end
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    L1, L2 = uts
    v = n == 2 ? mk(b0, :*, L1, L2) : mk(b0, :/, L1, L2)
    pw(t, e) = iszero(e) ? nothing : isone(e) ? t : mk(b0, :^, t, b0.lift(e))
    # σ = 1 when L₁, L₂ are never both negative (index 2): opposite slopes, ρ = -β₂/β₁ a positive rational, and
    # ρ L₁ + L₂ = ρ α₁ + α₂ a constant of proven positive sign (√(1 - a x)/√(1 + a x) = √((1 - a x)/(1 + a x))·…
    # for every a: sample 2483, inside sinh). Then every product, also inside other functions, is rewritten.
    σone = n == 2 && begin
        (T1, e1), (T2, e2) = lin_towers
        α1, β1 = e1.num.c[1] / e1.den.c[1], e1.num.c[2] / e1.den.c[1]
        α2, β2 = e2.num.c[1] / e2.den.c[1], e2.num.c[2] / e2.den.c[1]
        ok = false
        if typeof(α1) == typeof(α2) && T1.consts == T2.consts
            ρ = crational(-β2 / β1)
            if ρ !== nothing && ρ > 0
                s = α1 * cfromQ(typeof(α1), Q(ρ)) + α2
                sq = crational(s)
                ok = sq !== nothing ? sq > 0 : oracle_sign(s, T1.consts) == 1
            end
        end
        ok
    end
    if σone
        ismult(t) = (
            o = opname(operation(t)); o === :* || o === :/ || radical_parts(t) !== nothing ||
                (o === :^ && (p = leaf_rational(arguments(t)[2]); p !== nothing && isone(denominator(p))))
        )
        function rw(t)
            (safe_iscall(t) && !isempty(arguments(t))) || return t
            ismult(t) || return term_rebuild(b0, t, Any[rw(a) for a in arguments(t)])
            local E = [Q(0), Q(0)]                     # (local: the names below are the function's too)
            local fs = Any[]
            for (s, e) in product_factors!(Any[], t, 1)
                rp = radical_parts(s)
                k = rp === nothing ? nothing : findfirst(==(string(rp[2])), us)
                if k === nothing
                    # (a factor that is t itself, another radical such as √-1: its arguments, else rw recurses forever)
                    push!(fs, pw(string(s) == string(t) ? term_rebuild(b0, s, Any[rw(a) for a in arguments(s)]) : rw(s), e))
                else
                    E[k] += rp[1] * e
                end
            end
            if !all(iszero, E)
                isone(denominator(E[1] + E[2])) || throw(RischNotImplemented("radicals of $L1 and $L2 that do not combine"))
                push!(fs, pw(v, E[1]), pw(L2, E[2] - E[1]))
            end
            fs = Any[t for t in fs if t !== nothing]
            return isempty(fs) ? b0.lift(1) : length(fs) == 1 ? fs[1] : mk(b0, :*, fs...)
        end
        g1 = try
            rw(f)
        catch err
            err isa RischNotImplemented || rethrow()
            return nothing
        end
        return length(unique(string(u) for (_, u) in collect_radicals(g1, xk))) == 1 ? (g1, nothing) : nothing
    end
    E = [Q(0), Q(0)]
    hs, olds = Any[], Any[]
    for (s, e) in product_factors!(Any[], f, 1)
        rp = radical_parts(s)
        k = rp === nothing ? nothing : findfirst(==(string(rp[2])), us)
        if k === nothing
            isempty(collect_radicals(s, xk)) || return nothing   # (a radical of L₁, L₂ inside a sum)
            push!(hs, pw(s, e))
        else
            E[k] += rp[1] * e
            push!(olds, pw(s, e))
        end
    end
    (isone(denominator(E[1] + E[2])) && !isone(denominator(E[1]))) || return nothing
    news = Any[t for t in (pw(v, E[1]), pw(L2, n == 2 ? E[2] - E[1] : E[1] + E[2])) if t !== nothing]
    fs = Any[t for t in (hs..., news...) if t !== nothing]
    g = isempty(fs) ? b0.lift(1) : length(fs) == 1 ? fs[1] : mk(b0, :*, fs...)
    olds = Any[t for t in olds if t !== nothing]
    prodt(ts) = length(ts) == 1 ? ts[1] : mk(b0, :*, ts...)
    return (g, mk(b0, :/, prodt(olds), prodt(news)))
end

# Step PQ: u^e, e half an odd integer, u = L₁ L₂ (a product term of two factors linear in x over ℚ(i)(…), step RM's
# merge of √(a + i a tan) (c + d tan)^(3/2) after t = tan): u^e = σ L₁^(2e) (L₂/L₁)^e with σ = u^e/(L₁^(2e) (L₂/L₁)^e)
# locally constant (both sides have the logarithmic derivative e u'/u), so ∫ f = σ ∫ g, g with one Möbius radicand
# L₂/L₁ (step LC). Rubi 4.3.2.1, 4.3.3.1: atanh(√2 √a √(c + d t)/(√(c - i d) √(a + i a t))).
function integrate_complex_split_quadratic(f, x, rads, ut0; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x ut0
    xk = string(x)
    e = rads[1][1]
    (denominator(e) == 2 && all(((ei, _),) -> denominator(ei) == 2, rads)) || return nothing
    (isnode(ut0) && opname(operation(ut0)) === :* && length(arguments(ut0)) == 2) || return nothing
    L1, L2 = arguments(ut0)
    lin(L) = (
        el = radicand_element(L, xk); el === nothing ? (
                try
                    T, l = build_tower(L, xk); isempty(T.levels) && isone(l.den) && degree(l.num) == 1
            catch err
                    (err isa RischNotImplemented || err isa RischError) || rethrow(); false
            end
            ) : (isone(el.den) && degree(el.num) == 1)
    )
    (lin(L1) && lin(L2)) || return nothing
    # the factor with i first (L₂/L₁ = (c + d t)/(a + i a t), as Rubi's answers)
    has_imag_unit(L2) && !has_imag_unit(L1) && ((L1, L2) = (L2, L1))
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    # L₁ = κ (1 + β x) with β free of the parameters (a + i a t = a (1 + i t)): κ^(-e) out in front, so that the
    # rational integral in the Möbius radical's u has no parameter in its residues (√a, (-1)^(1/4) in Rubi's
    # answers), as step LC's own content step does for a linear radicand
    κ, L1p = nothing, L1
    let (T1, l1) = build_tower(L1, xk)
        C1 = ctype(T1)
        n0, n1 = l1.num.c[1], l1.num.c[2]
        if !iszero(n0) && isone(l1.den)
            b1 = Builder(bd.build, bd.lift, bd.x, T1.consts)
            βt = cterm_complex(b1, n1 / n0, T1.consts)
            κt = cterm_complex(b1, n0, T1.consts)
            if !has_param_not_i(βt, xk) && has_param_not_i(κt, xk)
                κ, L1p = κt, mk(bd, :+, bd.lift(1), mk(bd, :*, βt, bd.x))
            end
        end
    end
    ratio = mk(bd, :/, L2, L1p)
    sut = string(ut0)
    function rw(t)
        rp = radical_parts(t)
        if rp !== nothing && string(rp[2]) == sut
            ek = rp[1]
            p = mk(bd, :*, mk(bd, :^, L1, bd.lift(2ek)), mk(bd, :^, ratio, bd.lift(ek)))
            return κ === nothing ? p : mk(bd, :*, mk(bd, :^, κ, bd.lift(-ek)), p)
        end
        return isnode(t) ? term_rebuild(bd, t, Any[rw(a) for a in arguments(t)]) : t
    end
    g = rw(f)
    G = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch err
        (err isa RischNotImplemented || err isa NotElementary || (err isa RischError && startswith(err.msg, "a non-real constant"))) || rethrow()
        return nothing
    end
    G isa IntegralWithRootSums && return nothing
    h = Q(1, 2)
    den = mk(bd, :*, L1, mk(bd, :^, ratio, bd.lift(h)))
    κ === nothing || (den = mk(bd, :*, mk(bd, :^, κ, bd.lift(-h)), den))
    σ = mk(bd, :/, mk(bd, :^, ut0, bd.lift(h)), den)
    return mk(bd, :*, σ, G)
end

# step EB: ∫ g du for a rational g = N(u²)/E(u²) over ℚ(i)(parameters) whose E(w) splits into linear factors
# w - α by its squarefree decomposition: partial fractions in w and ∫ du/(u² - α)ʲ by the reduction
# I_{j+1} = -u/(2jα(u² - α)ʲ) - (2j - 1)/(2jα) I_j, I₁ = log((u - √α)/(u + √α))/(2√α). The answer has √α, a
# square root of a parameter expression (√(c - i d), √(i d)), which the field does not hold; the real route
# (complex_rational_parts) multiplies E by its conjugate and finds the same roots through a RootSum over the
# parameters, which does not finish (sample 1842: √(a + i a tan(e + f x)) (c + d tan(e + f x))^(3/2))
function integrate_even_binomials(g, xk::String, b0::Builder)
    T, el = try
        build_tower(g, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    isempty(T.levels) || return nothing
    C = ctype(T)
    is_complex_field(C) || return nothing
    N, D = el.num, el.den
    P = typeof(N)
    even(p) = all(i -> iszero(p.c[i]), 2:2:length(p.c))
    (even(N) && even(D) && degree(D) >= 2) || return nothing
    half(p) = P(C[p.c[i] for i in 1:2:length(p.c)])
    Nw, Dw = half(N), half(D)
    roots = Tuple{C, Int}[]
    for (F, m) in squarefree(Dw)
        if degree(F) == 1
            push!(roots, (-F.c[1] / F.c[2], m))
        else                                               # roots of equal multiplicity: in the field, or no route
            rs = constant_roots(F)
            length(rs) == degree(F) || return nothing
            append!(roots, ((α, m) for α in rs))
        end
    end
    q, r = divrem(Nw, Dw)
    Dm = monic(Dw)
    r = scale_div(r, lc(Dw))
    cQ(k) = cfromQ(C, Q(k))
    u1 = xpoly(C)
    uu = u1 * u1
    kp(c) = P(C[c])
    R = zero(Frac{P})
    for (k, c) in enumerate(q.c)                          # ∫ c u^(2k-2) du
        R = R + frac(P([zeros(C, 2k - 1); c / cQ(2k - 1)]))
    end
    logs = Tuple{C, C}[]                                    # (λ, α): λ I₁(α)
    lin(α) = P(C[α, one(C)])
    function shift(p, α)                                   # p(α + h)
        acc = zero(P)
        for c in reverse(p.c)
            acc = acc * lin(α) + kp(c)
        end
        return acc
    end
    for (α, m) in roots
        H = Dm
        for _ in 1:m
            H, z = divrem(H, lin(-α))
            iszero(z) || return nothing
        end
        rs, Hs = shift(r, α), shift(H, α)
        co(p, i) = i < length(p.c) ? p.c[i + 1] : zero(C)
        s = C[]
        for k in 0:(m - 1)                                 # r/H = Σ s_k h^k
            v = co(rs, k)
            for j in 1:k
                v -= co(Hs, j) * s[k - j + 1]
            end
            push!(s, v / co(Hs, 0))
        end
        wa = uu - kp(α)                                    # u² - α
        if iszero(α)
            for j in 1:m                                   # ∫ u^(-2j) du = u^(1-2j)/(1-2j)
                cj = s[m - j + 1]
                iszero(cj) || (R = R + frac(kp(cj / cQ(1 - 2j)), P([zeros(C, 2j - 1); one(C)])))
            end
            continue
        end
        Rj, λj, λ = zero(Frac{P}), one(C), zero(C)          # I_j = R_j + λ_j I₁
        for j in 1:m
            cj = s[m - j + 1]
            if !iszero(cj)
                R = R + Frac{P}(kp(cj) * Rj.num, Rj.den)
                λ += cj * λj
            end
            j == m && break
            t = inv(cQ(2j) * α)
            Rj = Frac{P}(kp(-t) * u1, wa^j) + Frac{P}(kp(-cQ(2j - 1) * t) * Rj.num, Rj.den)
            λj = -cQ(2j - 1) * t * λj
        end
        iszero(λ) || push!(logs, (λ, α))
    end
    b = Builder(b0.build, b0.lift, b0.x, T.consts)
    ct(c) = cterm_complex(b, c, T.consts)
    u = b.x
    parts = Any[]
    function cpoly(p)                                      # (frac_term writes real coefficients only)
        ts = Any[]
        for (k, c) in enumerate(p.c)
            iszero(c) && continue
            mon = k == 1 ? nothing : k == 2 ? u : mk(b, :^, u, b.lift(k - 1))
            push!(ts, mon === nothing ? ct(c) : isone(c) ? mon : mk(b, :*, ct(c), mon))
        end
        return length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
    end
    iszero(R) || push!(parts, isone(R.den) ? cpoly(R.num) : mk(b, :/, cpoly(R.num), cpoly(R.den)))
    for (λ, α) in logs
        sα = mk(b, :sqrt, ct(α))
        L = mk(b, :log, mk(b, :/, mk(b, :+, u, mk(b, :*, b.lift(-1), sα)), mk(b, :+, u, sα)))
        push!(parts, mk(b, :*, mk(b, :/, ct(λ / cQ(2)), sα), L))
    end
    isempty(parts) && return nothing
    return length(parts) == 1 ? parts[1] : mk(b, :+, parts...)
end

# step SF: a RootSum left for a rational f whose denominator has two or more squarefree factors F_i^(k_i): the
# partial fractions A_i/F_i^(k_i), each integrated alone, where step BN's scaling gives the closed form that the
# residue polynomial of the whole leaves a RootSum (3/((x³ - 1)² (2 - x³)): cube roots of 2; sample 1808,
# cot(c + d x)² (a + i a tan(c + d x))^(1/3) after u³ = 1 + i tan). Kept only when every piece is in closed form.
function integrate_squarefree_split(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    T, el = try
        build_tower(f, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    C = ctype(T)
    (isempty(T.levels) && (C === Q || real_param_field(C))) || return nothing
    N, D = el.num, el.den
    P = typeof(N)
    sf = squarefree(D)
    length(sf) >= 2 || return nothing
    q, r = divrem(N, D)
    l = lc(D)
    r = scale_div(r, l)
    Dm = monic(D)
    b = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x, T.consts)
    pieces = Any[]
    iszero(q) || push!(pieces, frac_term(b, frac(q)))
    for (F, k) in sf
        Pi = F^k
        Ei = divrem(Dm, Pi)[1]
        s, _, g = gcdex(Ei, Pi)
        isone(g) || return nothing
        Ai = rem(r * s, Pi)
        iszero(Ai) || push!(pieces, frac_term(b, frac(Ai, Pi)))
    end
    Fs = Any[]
    for g in pieces
        G = try
            risch_integrate(g, x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            return nothing
        end
        G isa IntegralWithRootSums && return nothing
        push!(Fs, G)
    end
    isempty(Fs) && return nothing
    return length(Fs) == 1 ? Fs[1] : mk(b, :+, Fs...)
end

# step RI: one radical factor u^e of f (f = h·u^e, h free of u), u = c W² over the parameter field with c = r² (a² + 2ab x² +
# b² x⁴ = b² (x² + a/b)², sample 950, Rubi 1.2.2.2) and the index of e even: u^e = σ (r W)^(2e), σ = u^e/(r W)^(2e) locally
# constant, so ∫ f = σ ∫ h (r W)^(2e). (Step PM takes out only full n-th powers: nothing of a square under a 4th root.)
# The answer, or nothing.
function integrate_radical_index_halved(f, x, rads; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    isempty(rads) && return nothing
    us = string(rads[1][2])
    all(((_, u),) -> string(u) == us, rads) || return nothing
    ut = rads[1][2]
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    fs = product_factors!(Any[], f, 1)
    ir = findall(((t, _),) -> (rp = radical_parts(t); rp !== nothing && string(rp[2]) == us), fs)
    length(ir) == 1 || return nothing
    any(i -> i != ir[1] && occursin(us, string(fs[i][1])), eachindex(fs)) && return nothing
    t, k = fs[ir[1]]
    e = radical_parts(t)[1] * k                         # f = h·u^e
    iseven(Int(denominator(e))) || return nothing
    T, el = try
        build_tower(ut, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    (isempty(T.levels) && isone(el.den) && degree(el.num) >= 2) || return nothing
    C = ctype(T)
    P = UPoly{C}
    sf = squarefree(el.num)
    all(((_, m),) -> iseven(m), sf) || return nothing
    r = csqrt(lc(el.num))
    r === nothing && return nothing
    W = prod((a^(m ÷ 2) for (a, m) in sf); init = one(P))
    v = frac_term(Builder(bd.build, bd.lift, bd.x, T.consts), frac(scale(r, W)))   # r W
    h = Any[kk == 1 ? tt : mk(bd, :^, tt, bd.lift(kk)) for (i, (tt, kk)) in enumerate(fs) if i != ir[1]]
    pw(b, q) = isone(q) ? b : mk(bd, :^, b, bd.lift(q))
    g = mk(bd, :*, h..., pw(v, 2e))
    G = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch err
        (err isa RischNotImplemented || err isa NotElementary) || rethrow()
        return nothing
    end
    G isa IntegralWithRootSums && return nothing
    σ = mk(bd, :/, pw(ut, e), pw(v, 2e))
    return mk(bd, :*, σ, G)
end

# step RP: f = h u^e, one radicand u (a polynomial in x), h rational in x with two or more coprime factors of its
# denominator as written, of degree 1 or 2 (d + e x, (f + g x)³), over a parameter field with more than MAX_ROOTSUM_GENS symbols: the
# partial fractions of h over those factors, each times u^e integrated alone (√(a + b x + c x²)/((d + e x)(f + g x)³),
# sample 917: over 120 s, and refused with residues over the 7 parameters for (d + e x)(f + g x); each piece 0.5 s).
# Nothing when the shape differs or a piece is refused or has a RootSum.
function integrate_radical_partial_fractions(
        f, x, rads; build = nothing, lift = nothing, verify::Bool = true,
        any_params::Bool = false
    )
    @nospecialize f x
    xk = string(x)
    isempty(rads) && return nothing
    us = string(rads[1][2])
    all(((_, u),) -> string(u) == us, rads) || return nothing
    ps = Set{String}()
    leaves(t) = isnode(t) ? foreach(leaves, arguments(t)) : (has_param_not_i(t, xk) && push!(ps, string(t)))
    leaves(f)
    (any_params || length(ps) > MAX_ROOTSUM_GENS) || return nothing   # (any_params: step QS's ∫ h/(x - ρ))
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    fs = product_factors!(Any[], f, 1)
    ir = findall(((t, _),) -> (rp = radical_parts(t); rp !== nothing && string(rp[2]) == us), fs)
    length(ir) == 1 || return nothing
    t, k = fs[ir[1]]
    radf = k == 1 ? t : mk(bd, :^, t, bd.lift(k))
    dens = Dict{String, Tuple{Any, Int}}()
    nums = Any[]
    for (i, (s, m)) in enumerate(fs)
        i == ir[1] && continue
        if m < 0 && has_x(s, xk)
            occursin(us, string(s)) && return nothing
            d = get(dens, string(s), (s, 0))
            dens[string(s)] = (s, d[2] - m)
        else
            push!(nums, m == 1 ? s : mk(bd, :^, s, bd.lift(m)))
        end
    end
    length(dens) >= 2 || return nothing
    hd = Any[m == 1 ? s : mk(bd, :^, s, bd.lift(m)) for (s, m) in values(dens)]
    h = mk(bd, :/, isempty(nums) ? bd.lift(1) : length(nums) == 1 ? nums[1] : mk(bd, :*, nums...), length(hd) == 1 ? hd[1] : mk(bd, :*, hd...))
    T, el = try
        build_tower(h, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    isempty(T.levels) || return nothing
    fac = Any[]                                          # (factor term s, its polynomial F, multiplicity m)
    for (s, m) in values(dens)
        e1 = try
            parse_tower(s, T)
        catch err
            (err isa RischNotImplemented || err isa RischError) || rethrow()
            return nothing
        end
        # (factors of degree 1 or 2: a quartic's piece took longer than the whole, (d + e x²)^(3/2)/(x (a + b x² + c x⁴)), sample 1016)
        (isone(e1.den) && 1 <= degree(e1.num) <= 2) || return nothing
        push!(fac, (s, e1.num, m))
    end
    Pis = Any[monic(F)^m for (_, F, m) in fac]
    for i in eachindex(Pis), j in (i + 1):length(Pis)
        _, _, g = gcdex(Pis[i], Pis[j])
        degree(g) == 0 || return nothing
    end
    N, D = el.num, el.den
    q, r = divrem(N, D)
    Dm = monic(D)
    r = scale_div(r, lc(D))
    degree(Dm) == sum(degree, Pis) || return nothing
    b = Builder(bd.build, bd.lift, bd.x, T.consts)
    # pieces (coefficient term or nothing, integrand): Aᵢ/Fᵢᵐ = Σⱼ aⱼ/Fᵢʲ (Fᵢ-adic), as aⱼ lcᵢʲ/sᵢʲ with the factor sᵢ
    # as written (√Q/(f + g x)³, not the monic x + f/g); a constant aⱼ outside the integral
    pieces = Any[]
    iszero(q) || push!(pieces, (nothing, mk(bd, :*, frac_term(b, frac(q)), radf)))
    for (i, (s, F, m)) in enumerate(fac)
        Pi = Pis[i]
        Ei = divrem(Dm, Pi)[1]
        sx, _, g = gcdex(Ei, Pi)
        isone(g) || return nothing
        Ai = rem(r * sx, Pi)
        Fm, l = monic(F), lc(F)
        for j in m:-1:1                                  # Ai = Σ_{j} a_{m-j} Fm^(m-j), lowest first
            iszero(Ai) && break
            Ai, aj = divrem(Ai, Fm)
            iszero(aj) && continue
            aj = scale(l^j, aj)                           # aⱼ/Fmʲ = aⱼ lʲ/Fʲ
            sj = j == 1 ? s : mk(bd, :^, s, bd.lift(j))
            if degree(aj) <= 0
                push!(pieces, (cterm(b, aj.c[1]), mk(bd, :/, radf, sj)))
            else
                push!(pieces, (nothing, mk(bd, :/, mk(bd, :*, frac_term(b, frac(aj)), radf), sj)))
            end
        end
        iszero(Ai) || return nothing
    end
    Fs = Any[]
    for (c, p) in pieces
        G = try
            risch_integrate(p, x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            return nothing
        end
        G isa IntegralWithRootSums && return nothing
        push!(Fs, c === nothing ? G : mk(bd, :*, c, G))
    end
    isempty(Fs) && return nothing
    return length(Fs) == 1 ? Fs[1] : mk(bd, :+, Fs...)
end

# step EP: f = h·u^E, one quadratic radicand u = a(x) over a parameter field, h rational in x (free of u), E half an odd
# integer: the conic Hermite reduction (`hyp_reduce`, as step EQ over ℚ) over the parameter field,
#   ∫ h a^E = g √a + ∫ (P + R/D)/√a,   g ∈ K(x),
# before step PR's x = s u + h, when s or √κ would be an opaque root: the algebraic part is then g √a with g over
# K = ℚ(a, …), not a rational function of x/√(d/e) times √(d/e) and √d (∫ (d + e x²)^(-7/2), whose opaque √(d c²/e)
# after step AP's parts for (a + b acosh(c x))/(d + e x²)^(7/2) left the route refused, sample 2737). Nothing when g = 0, or when
# the remainder needs a RootSum.
function integrate_param_conic_hermite(f, x, ut0, b0::Builder; build, lift, verify::Bool)
    @nospecialize f x
    xk = string(x)
    us = string(ut0)
    fs = product_factors!(Any[], f, 1)
    ir = findall(((t, _),) -> (rp = radical_parts(t); rp !== nothing && string(rp[2]) == us), fs)
    length(ir) == 1 || return nothing
    t, k = fs[ir[1]]
    E = radical_parts(t)[1] * k
    (denominator(E) == 2) || return nothing
    hs = Any[m == 1 ? s : mk(b0, :^, s, b0.lift(m)) for (i, (s, m)) in enumerate(fs) if i != ir[1]]
    any(s -> occursin(us, string(s)), hs) && return nothing
    h = isempty(hs) ? b0.lift(1) : length(hs) == 1 ? hs[1] : mk(b0, :*, hs...)
    T, el = try
        build_tower(mk(b0, :*, h, ut0), xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    # (h with i, √(c - i c t)/(a + i a t)^(7/2) merged into √(a c (1 + t²)): the remainder reached steps with no complex form)
    (isempty(T.levels) && !is_complex_field(ctype(T))) || return nothing
    # (at most MAX_ROOTSUM_GENS parameters: over seven, (A + B x)(d + e x)⁵/(a + b x + c x²)^(7/2), sample 879, the
    # reduction's arithmetic alone took 36 s; the usual route 0.1 s)
    nparams(T) <= MAX_ROOTSUM_GENS || return nothing
    hfr, afr = try
        parse_tower(h, T), parse_tower(ut0, T)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return nothing
    end
    (isone(afr.den) && degree(afr.num) == 2) || return nothing
    a = afr.num
    # h a^E = h a^(E + 1/2)/y = B/(D y)
    n = Int(E + Q(1) // 2)
    BD = n >= 0 ? hfr * frac(a)^n : hfr / frac(a)^(-n)
    # (h a polynomial, D = c aᵐ: the reduction with that known factorization. A denominator of h beside a, x⁸ or (d + e x)⁸
    # over six parameters (samples 433, 760), took over 120 s in the generic reduction's gcds; nothing then)
    degree(hfr.den) == 0 || return nothing
    m = degree(BD.den) ÷ 2
    monic(BD.den) == monic(a)^m || return nothing
    g, P, R, D = try
        hyp_reduce(a, BD.num, BD.den; apow = m)
    catch err
        err isa RischError || rethrow()
        return nothing
    end
    iszero(g) && return nothing
    if verify                                           # d(g y) = (B/D - P - R/D)/y
        da = frac(deriv(a))
        dg = frac(deriv(g.num) * g.den - g.num * deriv(g.den), g.den * g.den)
        lhs = dg * frac(a)
        rhs = BD - frac(P) - frac(R, D)
        lhs + lhs + g * da == rhs + rhs ||
            throw(RischError("internal check failed: Hermite reduction on the conic over a parameter field"))
    end
    b = Builder(b0.build, b0.lift, b0.x, T.consts)
    y = mk(b, :sqrt, ut0)
    Fs = Any[isone(g) ? y : mk(b, :*, frac_term(b, g), y)]
    W = frac(P) + frac(R, D)
    if !iszero(W)
        # (a RootSum left for the remainder: nothing, the usual route instead. ∫ R/((d + e x + f x²)√(a + c x²)) gives a quartic
        # RootSum in step PR's x/√(a/c), wrong for c < 0 (sample 929, refused before; also wrong alone on v1.5.0))
        # (refused: nothing too; the usual route may take it apart otherwise, √Q/((d + e x)(f + g x)³) in step RP's pieces)
        Gw = try
            risch_integrate(mk(b, :/, frac_term(b, W), y), x; build = build, lift = lift, verify = verify)
        catch err
            (err isa RischNotImplemented || err isa NotElementary) || rethrow()
            return nothing
        end
        Gw isa IntegralWithRootSums && return nothing
        push!(Fs, Gw)
    end
    return add_answers(b, Fs, xk)
end
