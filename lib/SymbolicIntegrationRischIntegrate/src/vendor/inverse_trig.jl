# ---------------------------------------------------------------------------
# Step AS: asin and acos by the substitution u = sin t (u = cos t)
#
# All asin(u) (or all acos(u)) in f must share one linear u = a x + b (asin and acos together would
# need π). The integrand is rebuilt in the user's package with x playing the role of t:
#   asin:  x ↦ (sin x - b)/a,  asin(u) ↦ x,  √(1 - u²) ↦ cos x,  dx ↦ cos x/a dx
#   acos:  x ↦ (cos x - b)/a,  acos(u) ↦ x,  √(1 - u²) ↦ sin x,  dx ↦ -sin x/a dx
# (principal branches: t ∈ (-π/2, π/2) resp. (0, π), where cos t resp. sin t is ≥ 0), integrated by
# `risch_integrate` (verified there), and the answer mapped back: x ↦ asin(u), and sin(kx), cos(kx),
# tan(kx) (k ∈ ℤ), tan(x/2) through (cos t + i sin t)^k computed exactly as A(u) + B(u)·√(1 - u²)
# (with √(1 - u²)² = 1 - u²). By the chain rule the result is an antiderivative for -1 < u < 1.
# ---------------------------------------------------------------------------

# when every radical of f is q^(k/2) for one quadratic q = K (1 - u²), u = a x + b linear (a > 0), with
# √K rational (completing the square: K = γ - β²/(4α), α < 0): (arcs list [(:asin, u term,
# asin(u) term)], √K) for an asin substitution, else nothing
function unit_circle_radicand(f, x, rads, xk::String; build = nothing, lift = nothing)
    @nospecialize f x
    all(r -> denominator(r[1]) == 2, rads) || return nothing
    q = radicand_element(rads[1][2], xk)
    (q !== nothing && isone(q.den) && degree(q.num) == 2) || return nothing
    all(r -> radicand_element(r[2], xk) == q, rads) || return nothing
    γ, β, α = q.num.c
    α < 0 || return nothing
    K = γ - β^2 / (4α)
    K > 0 || return nothing
    sK, a = rat_sqrt(K), rat_sqrt(-α / K)
    (sK === nothing || a === nothing) && return nothing
    b = a * β / (2α)                                    # u = a (x + β/(2α))
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    ut = poly_term(bd, UPoly{Q}(Q[b, a]))
    return Any[(:asin, ut, mk(bd, :asin, ut))], sK, rads[1][2]
end

# step IH: the inverse hyperbolic functions as logarithms (Julia's definitions, real where the function is):
#   atanh u = ½ log((1 + u)/(1 - u)),  acoth u = ½ log((u + 1)/(u - 1)),
#   asinh u = log(u + √(u² + 1)),      acosh u = log(u + √(u² - 1))  (u ≥ 1),
#   acsch u = asinh(1/u),              asech u = acosh(1/u) = log((1 + √(1 - u²))/u)  (0 < u ≤ 1)
const INV_HYP = (:atanh, :acoth, :asinh, :acosh, :acsch, :asech)
# an inverse hyperbolic function that `rewrite_invhyp` writes as logs: of x, or atanh, acoth of a constant
invhyp_rewritable(n, a, xk::String) = n in INV_HYP && (has_x(a, xk) || n in (:atanh, :acoth))
has_invhyp(t, xk::String) = safe_iscall(t) && !isempty(arguments(t)) &&
    ((length(arguments(t)) == 1 && invhyp_rewritable(opname(operation(t)), arguments(t)[1], xk)) || any(a -> has_invhyp(a, xk), arguments(t)))
function rewrite_invhyp(f, x, build, lift)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    half(t) = mk(bd, :*, bd.lift(1 // 2), t)
    neg(t) = mk(bd, :*, bd.lift(-1), t)
    sq(u) = mk(bd, :^, u, bd.lift(2))
    function rw(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        args = Any[rw(a) for a in arguments(t)]
        n = opname(operation(t))
        # (asinh 4 of a constant: log(4 + √17) needs a log over ℚ(√17), so it stays an opaque constant, step OC;
        # atanh, acoth of a constant are logs of constants of the field)
        if length(args) == 1 && invhyp_rewritable(n, args[1], string(x))
            n === :asech && return mk(
                bd, :log, mk(
                    bd, :/, mk(bd, :+, bd.lift(1), mk(bd, :sqrt, mk(bd, :+, bd.lift(1), neg(sq(args[1]))))),
                    args[1]
                )
            )
            u = n === :acsch ? mk(bd, :/, bd.lift(1), args[1]) : args[1]
            n === :atanh && return half(mk(bd, :log, mk(bd, :/, mk(bd, :+, bd.lift(1), u), mk(bd, :+, bd.lift(1), neg(u)))))
            n === :acoth && return half(mk(bd, :log, mk(bd, :/, mk(bd, :+, u, bd.lift(1)), mk(bd, :+, u, bd.lift(-1)))))
            n in (:asinh, :acsch) && return mk(bd, :log, mk(bd, :+, u, mk(bd, :sqrt, mk(bd, :+, sq(u), bd.lift(1)))))
            return mk(bd, :log, mk(bd, :+, u, mk(bd, :sqrt, mk(bd, :+, sq(u), bd.lift(-1)))))
        end
        return term_rebuild(bd, t, args)
    end
    return rw(f)
end

# step XL: exp(c L(u)) with c ∈ ℚ as a product of powers, which the radical steps take (the tower refuses exp of a
# fractional multiple of a logarithm). Principal values, all u where L(u) is real:
#   exp(c log u)   = u^c,
#   exp(c atanh u) = ((1 + u)/(1 - u))^(c/2),  every real u (principal power; atanh(u + 0i) = ½ log((1 + u)/(1 - u)));
#                    (1 + u)ⁿ (1 - u²)^(-n/2) σⁿ for c = n ∈ ℤ, σ = sign(1 - u) = √((1 - u)²)/(1 - u),
#   exp(c acoth u) = ((u + 1)/(u - 1))^(c/2),  |u| > 1 (for |u| < 1 Julia's acoth takes the other side of the cut);
#                    (1 + v)ⁿ (1 - v²)^(-n/2) σⁿ for c = n, v = 1/u (acoth u = atanh(1/u)), σ = sign(1 + v),
# every real u (u = ±1 aside). σ = ±1 is locally constant and only odd n need it (without it the answers were wrong for
# u > 1, atanh, and -1 < u < 0, acoth: ∫ x exp(atanh(a x))). When every such exp is a factor of f, σ multiplies the answer
# (returned as the second value, ∫ σ g = σ ∫ g on each interval), else it is written into g.
# A sum in the exponent is split, exp(a + b) = exp(a) exp(b). nothing if there is no such exp; else (g, σ or nothing).
function rewrite_exp_logs(f, x, build, lift; inline::Bool = false)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    one_t = bd.lift(1)
    # t = c L(u) with c ∈ ℚ, L ∈ (log, atanh, acoth): (c, L, u), else nothing; also c i atan(u) as (c, :iatan, u)
    # (exp(c i atan u) = ((1 + iu)/(1 - iu))^(c/2), every real u: (1 + iu)/(1 - iu) = e^(2i atan u) with
    # 2 atan u ∈ (-π, π), so the principal power; Rubi 5.3.6, sample 2392-2400)
    iunit = Ref{Any}(nothing)
    # a constant product of rationals and the imaginary unit: (q, number of i factors), else nothing
    function cfac(t)
        q = leaf_rational(t)
        q === nothing || return (Q(q), 0)
        is_imag_unit(t) && (iunit[] = t; return (Q(1), 1))
        if safe_iscall(t) && opname(operation(t)) === :* && !isempty(arguments(t))
            q, k = Q(1), 0
            for b in arguments(t)
                r = cfac(b); r === nothing && return nothing
                q *= r[1]; k += r[2]
            end
            return (q, k)
        end
        return nothing
    end
    function cl(t)
        safe_iscall(t) || return nothing
        n, a = opname(operation(t)), arguments(t)
        if n in (:log, :atanh, :acoth) && length(a) == 1
            return depends_on(a[1], xk) ? (Q(1), n, a[1]) : nothing
        elseif n === :atan && length(a) == 1           # (only with a factor i, below)
            return depends_on(a[1], xk) ? (Q(1), :atan, a[1]) : nothing
        elseif n === :* && length(a) >= 2
            cs = map(cfac, a)
            k = findall(isnothing, cs)
            length(k) == 1 || return nothing
            r = cl(a[k[1]]); r === nothing && return nothing
            q = prod(c[1] for c in cs if c !== nothing)
            ni = sum(c[2] for c in cs if c !== nothing)
            if r[2] === :atan || r[2] === :iatan
                i1 = r[2] === :iatan ? 1 : 0
                ni + i1 == 1 && return (q * r[1], :iatan, r[3])
                return nothing
            end
            ni == 0 || return nothing
            return (q * r[1], r[2], r[3])
        elseif n === :/ && length(a) == 2 && (d = leaf_rational(a[2]); d !== nothing && !iszero(d))
            r = cl(a[1]); r === nothing && return nothing
            return (r[1] / d, r[2], r[3])
        elseif n === :- && length(a) == 1
            r = cl(a[1]); r === nothing && return nothing
            return (-r[1], r[2], r[3])
        end
        return nothing
    end
    pw(b, e) = isone(e) ? b : mk(bd, :^, b, cterm(bd, e))
    function power(c, L, u)
        L === :log && return pw(u, c)
        if L === :iatan
            iu = mk(bd, :*, iunit[], u)
            return pw(mk(bd, :/, mk(bd, :+, one_t, iu), mk(bd, :+, one_t, mk(bd, :*, bd.lift(-1), iu))), Q(c) / 2)
        end
        if !isinteger(c)                    # one radicand, (1 + u)/(1 - u) > 0 (atanh), (u + 1)/(u - 1) > 0 (acoth)
            neg_u = mk(bd, :*, bd.lift(-1), u)
            r = L === :atanh ? mk(bd, :/, mk(bd, :+, one_t, u), mk(bd, :+, one_t, neg_u)) :
                mk(bd, :/, mk(bd, :+, u, one_t), mk(bd, :+, u, bd.lift(-1)))
            return pw(r, c / 2)
        end
        L === :acoth && (u = mk(bd, :/, one_t, u))
        p = mk(bd, :+, one_t, u)
        r = mk(bd, :*, pw(p, c), pw(mk(bd, :+, one_t, mk(bd, :*, bd.lift(-1), mk(bd, :^, u, bd.lift(2)))), -c / 2))
        isodd(numerator(Q(c))) || return r
        w = L === :atanh ? mk(bd, :+, one_t, mk(bd, :*, bd.lift(-1), u)) : p
        σ = mk(bd, :/, mk(bd, :sqrt, mk(bd, :^, w, bd.lift(2))), w)
        push!(odd, (string(σ), σ, cur_top[]))
        return inline ? mk(bd, :*, σ, r) : r
    end
    odd = Tuple{String, Any, Bool}[]                      # (key, σ, the exp is a factor of f) of each odd power
    # (any integer power of such a factor: σ⁻¹ = σ, exp(n L)⁻¹ in the denominator, (c - c/(a x))^(9/2)/exp(atanh(a x)))
    tops = Any[t for (t, e) in product_factors!(Any[], f, 1) if isinteger(e) && exp_arg(t) !== nothing]
    cur_top = Ref(false)
    changed = false
    function walk(t)
        safe_iscall(t) || return t
        args = arguments(t)
        isempty(args) && return t
        nargs = Any[walk(a) for a in args]
        if exp_arg(t) !== nothing
            istop = any(s -> s === t, tops)
            g = walk(exp_arg(t))
            ts = safe_iscall(g) && opname(operation(g)) === :+ ? collect(Any, arguments(g)) : Any[g]
            ms = Any[(m = cl(s); m === nothing || m[2] === :atan ? nothing : m) for s in ts]
            if any(!isnothing, ms)
                cur_top[] = istop
                changed = true
                fs = Any[power(m...) for m in ms if m !== nothing]
                rest = Any[ts[i] for i in eachindex(ts) if ms[i] === nothing]
                isempty(rest) || push!(fs, mk(bd, :exp, length(rest) == 1 ? rest[1] : mk(bd, :+, rest...)))
                return length(fs) == 1 ? fs[1] : mk(bd, :*, fs...)
            end
        end
        return all(i -> nargs[i] === args[i], eachindex(args)) ? t : term_rebuild(bd, t, nargs)
    end
    g = walk(f)
    changed || return nothing
    isempty(odd) && return (g, nothing)
    inline && return (g, nothing)
    all(o -> o[3], odd) || return rewrite_exp_logs(f, x, build, lift; inline = true)   # (an odd power inside a sum)
    cnt = Dict{String, Tuple{Any, Int}}()
    for (k, σ, _) in odd
        cnt[k] = (σ, get(cnt, k, (σ, 0))[2] + 1)
    end
    σs = Any[σ for (σ, m) in values(cnt) if isodd(m)]   # (σ² = 1)
    return (g, isempty(σs) ? nothing : length(σs) == 1 ? σs[1] : mk(bd, :*, σs...))
end

has_op(f, n::Symbol) = safe_iscall(f) && !isempty(arguments(f)) &&
    (opname(operation(f)) === n || any(a -> has_op(a, n), arguments(f)))
# step AC: acot(u) ↦ atan(1/u) (Julia's definition, all u ≠ 0)
function rewrite_acot(f, x, build, lift)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    function rw(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        args = Any[rw(a) for a in arguments(t)]
        opname(operation(t)) === :acot && length(args) == 1 &&
            return mk(bd, :atan, mk(bd, :/, bd.lift(1), args[1]))
        return term_rebuild(bd, t, args)
    end
    return rw(f)
end

# [(kind, argument term, whole term)] of the asin / acos / acsc / asec subterms of f (`fns`: other functions)
function collect_arcs(f, xk::String, out = Any[]; fns = (:asin, :acos, :acsc, :asec))
    if safe_iscall(f)
        args = arguments(f)
        n = opname(operation(f))
        n in fns && length(args) == 1 && has_x(args[1], xk) && push!(out, (n, args[1], f))   # (asin 5: a constant)
        for a in args
            collect_arcs(a, xk, out; fns = fns)
        end
    end
    return out
end

# rebuild a term with its arguments mapped (operations called as functions, as in `term_value`)
function term_rebuild(b::Builder, t, args)
    return b.build(op_function(t), args...)
end

# step AL: asin, acos, acsc, asec of a x + b with a, b free of x but not rational (asin(a x), the parameter a): y = a x + b,
# ∫ f dx = ∫ f((y - b)/a) dy/a with the arcs of y, then y = a x + b. Nothing when the arguments differ or are not linear.
# The same for the inverse hyperbolic functions (step IH), so (a + b asinh(c x))/√(1 + c²x²) is integrated as
# (a + b asinh y)/√(1 + y²) (after step RC has taken d out of √(d + c²d x²)).
const ARC_SCALED = (:asin, :acos, :acsc, :asec, :asinh, :acosh, :atanh, :acoth, :acsch, :asech)
function integrate_arcs_scaled(f, x, arcs; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    L = arcs[1][2]
    Ls = string(L)
    all(a -> string(a[2]) == Ls, arcs) || return nothing
    u = radicand_element(L, xk)
    (u !== nothing && isone(u.den) && degree(u.num) == 1) && return nothing        # (rational: integrate_arcsin)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    pp = poly_parts(bd, L, xk)
    (pp === nothing || !haskey(pp, 1) || maximum(keys(pp)) != 1) && return nothing
    a = pp[1]
    b = get(pp, 0, nothing)
    y = bd.x
    X = b === nothing ? mk(bd, :/, y, a) : mk(bd, :/, mk(bd, :+, y, mk(bd, :*, bd.lift(-1), b)), a)
    function walk(t)
        isnode(t) || return string(t) == xk ? X : t
        n = opname(operation(t))
        (n in ARC_SCALED && length(arguments(t)) == 1 && string(arguments(t)[1]) == Ls) &&
            return term_rebuild(bd, t, Any[y])
        rp = radical_parts(t)
        if rp !== nothing && depends_on(rp[2], xk)      # a radicand as a polynomial in y (1 - c²x² ↦ 1 - y²)
            R = walk(rp[2])
            pr = poly_parts(bd, R, xk)
            if pr !== nothing
                # each coefficient through the constant field (a²·a⁻²·(-1) ↦ -1)
                function csimp(c)
                    T, el = try
                        build_tower(c, xk)
                    catch err
                        (err isa RischNotImplemented || err isa RischError) || rethrow()
                        return c
                    end
                    (isempty(T.levels) && degree(el.num) <= 0 && degree(el.den) == 0) || return c
                    v = isempty(el.num.c) ? zero(ctype(T)) : el.num.c[1] / el.den.c[1]
                    return cterm_complex(Builder(bd.build, bd.lift, bd.x, T.consts), v, T.consts)   # (i: d + i c d x)
                end
                ts = Any[]
                for (k, c) in sort(collect(pr); by = first)
                    c = csimp(c)
                    iszero(leaf_rational(c) === nothing ? 1 : leaf_rational(c)) && continue
                    push!(ts, k == 0 ? c : mk(bd, :*, c, k == 1 ? y : mk(bd, :^, y, bd.lift(k))))
                end
                R = length(ts) == 1 ? ts[1] : mk(bd, :+, ts...)
            else
                # a rational radicand in y (c - c/(a x) ↦ c - c/y, Rubi 7.3.6, 7.4.2): through the tower, where a cancels
                T, el = try
                    build_tower(R, xk)
                catch err
                    (err isa RischNotImplemented || err isa RischError) || rethrow()
                    (nothing, nothing)
                end
                (T !== nothing && isempty(T.levels)) && (R = frac_term(Builder(bd.build, bd.lift, bd.x, T.consts), el))
            end
            return mk(bd, :^, R, cterm(bd, rp[1]))
        end
        return term_rebuild(bd, t, Any[walk(s) for s in arguments(t)])
    end
    # f(X)/a as one product, the powers xᵏ of a pure scaling written yᵏ a⁻ᵏ: the factors free of x come out (step IT)
    cs, gs = Any[mk(bd, :^, a, bd.lift(-1))], Any[]
    for (t, e) in product_factors!(Any[], f, 1)
        if b === nothing && !isnode(t) && string(t) == xk
            push!(gs, mk(bd, :^, y, bd.lift(e)))
            push!(cs, mk(bd, :^, a, bd.lift(-e)))
        else
            w = walk(t)
            push!(gs, e == 1 ? w : mk(bd, :^, w, bd.lift(e)))
        end
    end
    g = mk(bd, :*, cs..., gs...)
    # the radicands rewritten in y keep a parameter factor (d + d y² from d + c²d x²): out (step RK), so that the
    # radical is u′'s, √(1 + y²) for asinh y
    g2 = split_radicand_content(g, x, xk, build, lift)
    K = nothing
    (g2 !== nothing && any(a -> a[1] in INV_HYP, arcs)) && ((g, K) = g2)
    G = scale_answer(bd, K, risch_integrate(g, x; build = build, lift = lift, verify = verify))
    back(t) = isnode(t) ? term_rebuild(bd, t, Any[back(s) for s in arguments(t)]) : (string(t) == xk ? L : t)
    return subst_answer(G, back, bd)
end

function integrate_arcsin(
        f, x, arcs; sK::Q = Q(1), radicand = nothing, build = nothing, lift = nothing,
        verify::Bool = true
    )
    @nospecialize f x
    xk = string(x)
    kind = arcs[1][1]
    all(a -> a[1] === kind, arcs) || throw(
        RischNotImplemented(
            "different inverse trigonometric functions together (relations between them need π)"
        )
    )
    # step AC: acsc(u) = asin(1/u), asec(u) = acos(1/u): 1/u = sin t (cos t), u = 1/sin t; with the
    # radical √(u² - 1) = r/p this is valid for u > 1 (principal branch, t ∈ (0, π/2))
    recip = kind in (:acsc, :asec)
    u = radicand_element(arcs[1][2], xk)
    (u !== nothing && isone(u.den) && degree(u.num) == 1) || throw(
        RischNotImplemented(
            "asin/acos of $(arcs[1][2]): only linear arguments a x + b are supported"
        )
    )
    all(a -> radicand_element(a[2], xk) == u, arcs) || throw(
        RischNotImplemented(
            "asin/acos of different arguments"
        )
    )
    a, b = u.num.c[2], u.num.c[1]
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    issin = kind in (:asin, :acsc)
    st, ct = mk(bd, :sin, bd.x), mk(bd, :cos, bd.x)
    pt, rt = issin ? (st, ct) : (ct, st)                 # u = p(t) (recip: 1/u = p(t)), √(1 - p²) = r(t)
    xt = mk(bd, :/, mk(bd, :+, recip ? mk(bd, :/, bd.lift(1), pt) : pt, cterm(bd, -b)), cterm(bd, a))
    one_minus_u2 = frac(UPoly{Q}(Q[1])) - u * u
    rad = frac(UPoly{Q}(Q[sK^2])) * (recip ? -one_minus_u2 : one_minus_u2)   # K(1 - u²), recip: K(u² - 1)
    function sub(t)
        if safe_iscall(t) && !isempty(arguments(t))
            n = opname(operation(t))
            n in (:asin, :acos, :acsc, :asec) && return bd.x
            rp = radical_parts(t)
            if rp !== nothing && denominator(rp[1]) == 2 && radicand_element(rp[2], xk) == rad
                e = Int(numerator(rp[1]))               # (K (1 - u²))^(e/2) = (√K)^e r^e
                base = recip ? mk(bd, :/, rt, pt) : rt  # recip: √(u² - 1) = r/p (u > 0)
                re = e == 1 ? base : mk(bd, :^, base, bd.lift(e))
                return isone(sK) ? re : mk(bd, :*, cterm(bd, sK^e), re)
            end
            return term_rebuild(bd, t, Any[sub(s) for s in arguments(t)])
        end
        return string(t) == xk ? xt : t
    end
    dxdt = recip ? mk(bd, :/, mk(bd, :*, cterm(bd, (issin ? -1 : 1) // a), rt), mk(bd, :^, pt, bd.lift(2))) :
        mk(bd, :*, cterm(bd, (issin ? 1 : -1) // a), rt)
    g = mk(bd, :*, sub(f), dxdt)
    G = risch_integrate(g, x; build = build, lift = lift, verify = verify)
    G isa IntegralWithRootSums && throw(RischNotImplemented("a RootSum after an arcsine substitution"))
    # map back
    arcterm = arcs[1][3]
    bu = Builder(bd.build, bd.lift, arcs[1][2])        # polynomials in u printed with the u term
    P = UPoly{Q}
    sP = xpoly(Q)
    rr = P(Q[1, 0, -1])                                 # 1 - u²
    # √(1 - u²) in the answer: the integrand's own radical √q / √K when there is one;
    # recip (s = 1/u): √(1 - 1/u²) itself (√(u² - 1)/u would hold for u > 1 only)
    rterm = recip ? mk(bd, :sqrt, frac_term(bu, frac(P(Q[-1, 0, 1]), P(Q[0, 0, 1])))) :
        radicand === nothing ? mk(bd, :sqrt, poly_term(bu, rr)) :
        isone(sK) ? mk(bd, :sqrt, radicand) : mk(bd, :/, mk(bd, :sqrt, radicand), cterm(bd, sK))
    # a polynomial in s as a term: recip: s = 1/u, A(1/u) = (reversed A)(u)/u^deg A
    sterm(A) = recip ? frac_term(bu, frac(P(reverse(vcat(A.c, fill(Q(0), 0)))), xpoly(Q)^degree(A))) :
        poly_term(bu, A)
    mul((A1, B1), (A2, B2)) = (A1 * A2 + rr * B1 * B2, A1 * B2 + A2 * B1)
    sub2((A1, B1), (A2, B2)) = (A1 - A2, B1 - B2)
    add2((A1, B1), (A2, B2)) = (A1 + A2, B1 + B2)
    zP = (zero(P), zero(P))
    ccos, csin = issin ? ((zero(P), one(P)), (sP, zero(P))) : ((sP, zero(P)), (zero(P), one(P)))
    function cis(k::Int)                                # (cos kt, sin kt) as pairs
        c, sn = (one(P), zero(P)), zP
        for _ in 1:abs(k)
            c, sn = sub2(mul(c, ccos), mul(sn, csin)), add2(mul(c, csin), mul(sn, ccos))
        end
        return k < 0 ? (c, (-sn[1], -sn[2])) : (c, sn)
    end
    function pterm((A, B))
        ts = Any[]
        iszero(A) || push!(ts, sterm(A))
        if !iszero(B)
            push!(ts, isone(B) ? rterm : mk(bd, :*, sterm(B), rterm))
        end
        return isempty(ts) ? bd.lift(0) : length(ts) == 1 ? ts[1] : mk(bd, :+, ts...)
    end
    function back(t)
        if safe_iscall(t) && !isempty(arguments(t))
            n = opname(operation(t))
            args = arguments(t)
            if n in (:sin, :cos, :tan, :cot) && length(args) == 1
                e = radicand_element(args[1], xk)
                if e !== nothing && isone(e.den) && degree(e.num) == 1 && iszero(e.num.c[1])
                    c = e.num.c[2]
                    if isone(denominator(c))
                        cc, sn = cis(Int(numerator(c)))
                        n === :sin && return pterm(sn)
                        n === :cos && return pterm(cc)
                        n === :cot && return mk(bd, :/, pterm(cc), pterm(sn))
                        return mk(bd, :/, pterm(sn), pterm(cc))
                    elseif c == 1 // 2 && n === :tan          # tan(t/2) = sin t/(1 + cos t)
                        return mk(bd, :/, pterm(csin), mk(bd, :+, bd.lift(1), pterm(ccos)))
                    elseif c == 1 // 2 && n === :cot          # cot(t/2) = (1 + cos t)/sin t
                        return mk(bd, :/, mk(bd, :+, bd.lift(1), pterm(ccos)), pterm(csin))
                    end
                end
            end
            return term_rebuild(bd, t, Any[back(s) for s in args])
        end
        return string(t) == xk ? arcterm : t
    end
    return tidy_terms(bd, back(G), xk)
end

# Tidy a term (step AC): in products/quotients/powers, the factors that are rational functions of x
# are multiplied out into one canonical rational factor; in sums, terms with the same non-rational
# part (compared as printed) are collected by adding their rational coefficients. Exact: the
# rational parts are elements of ℚ(x) (`radicand_element`), the rest is kept as it is.
function tidy_terms(bd::Builder, t, xk::String)
    isrational(a) = (r = radicand_element(a, xk); r)
    # (rational coefficient ∈ ℚ(x), [(non-rational factor, integer exponent)])
    function split(a)
        r = isrational(a)
        r === nothing || return (r, Any[])
        if safe_iscall(a) && !isempty(arguments(a))
            n, args = opname(operation(a)), arguments(a)
            if n === :* || (n === :- && length(args) == 1)
                R, F = frac(UPoly{Q}(Q[n === :- ? -1 : 1])), Any[]
                for b in args
                    rb, fb = split(b)
                    R = R * rb
                    append!(F, fb)
                end
                return (R, F)
            elseif n === :/ && length(args) == 2
                r1, f1 = split(args[1])
                r2, f2 = split(args[2])
                iszero(r2) && return (frac(UPoly{Q}(Q[1])), Any[(a, 1)])
                return (r1 / r2, vcat(f1, [(g, -e) for (g, e) in f2]))
            elseif n === :^ && length(args) == 2
                e = leaf_rational(args[2])
                if e !== nothing && isone(denominator(e))
                    rb, fb = split(args[1])
                    k = Int(numerator(e))
                    (k < 0 && iszero(rb)) && return (frac(UPoly{Q}(Q[1])), Any[(a, 1)])
                    return (rb^k, [(g, ex * k) for (g, ex) in fb])
                end
            end
        end
        return (frac(UPoly{Q}(Q[1])), Any[(a, 1)])
    end
    function build((R, F))
        iszero(R) && return bd.lift(0)
        num = Any[]
        den = Any[]
        for (g, e) in F
            e == 0 && continue
            tg = abs(e) == 1 ? g : mk(bd, :^, g, bd.lift(abs(e)))
            push!(e > 0 ? num : den, tg)
        end
        isone(R) || pushfirst!(num, frac_term(bd, R))
        nt = isempty(num) ? bd.lift(1) : length(num) == 1 ? num[1] : mk(bd, :*, num...)
        return isempty(den) ? nt : mk(bd, :/, nt, length(den) == 1 ? den[1] : mk(bd, :*, den...))
    end
    function tidy(a)
        (safe_iscall(a) && !isempty(arguments(a))) || return a
        n = opname(operation(a))
        args = Any[tidy(b) for b in arguments(a)]
        a = term_rebuild(bd, a, args)
        if n === :+ || n === :-
            terms = n === :+ ? args : (
                    length(args) == 1 ? Any[mk(bd, :*, bd.lift(-1), args[1])] :
                    Any[args[1], mk(bd, :*, bd.lift(-1), args[2])]
                )
            groups = Dict{String, Any}()
            order = String[]
            for b in terms
                R, F = split(b)
                key = join(sort([string(g) * "^" * string(e) for (g, e) in F]), "*")
                if haskey(groups, key)
                    groups[key] = (groups[key][1] + R, groups[key][2])
                else
                    groups[key] = (R, F)
                    push!(order, key)
                end
            end
            parts = Any[build(groups[k]) for k in order if !iszero(groups[k][1])]
            isempty(parts) && return bd.lift(0)
            return length(parts) == 1 ? parts[1] : mk(bd, :+, parts...)
        elseif n in (:*, :/, :^)
            R, F = split(a)
            # R · (s₁ + s₂ + …): distribute the rational factor over a single sum, then collect
            if length(F) == 1 && F[1][2] == 1 && safe_iscall(F[1][1]) && opname(operation(F[1][1])) === :+ &&
                    !isone(R)
                Rt = frac_term(bd, R)
                return tidy(mk(bd, :+, Any[mk(bd, :*, Rt, b) for b in arguments(F[1][1])]...))
            end
            return build((R, F))
        end
        return a
    end
    return tidy(t)
end

# ---------------------------------------------------------------------------
# Step AT: atan by the substitution u = tan t, after the usual route has failed (∫ x atan(x)/(1 + x²),
# ∫ atan(x)/x: Clausen forms by step CL). All atan(u) in f share one linear u = a x + b; with x playing
# the role of t:
#   x ↦ (tan x - b)/a,  atan(u) ↦ x,  √(1 + u²) ↦ 1/cos x,  dx ↦ 1/(a cos² x) dx,
# valid for all real u (t ∈ (-π/2, π/2), cos t > 0). The answer is mapped back with x ↦ atan(u) and
# cos kt + i sin kt = (1 + i u)^k / (1 + u²)^(k/2) for k ∈ ℤ, tan(t/2) = u/(1 + √(1 + u²)).
# ---------------------------------------------------------------------------

function collect_atans(f, out = Any[])
    if safe_iscall(f)
        args = arguments(f)
        opname(operation(f)) === :atan && length(args) == 1 && push!(out, f)
        foreach(a -> collect_atans(a, out), args)
    end
    return out
end

function try_atan_subst(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    ATAN_SUBST[] && return nothing
    xk = string(x)
    ats = collect_atans(f)
    isempty(ats) && return nothing
    any(n -> has_op(f, n), (:acot, :asin, :acos, :asec, :acsc)) && return nothing   # (relations need π)
    u = radicand_element(arguments(ats[1])[1], xk)
    (u !== nothing && isone(u.den) && degree(u.num) == 1) || return nothing
    all(t -> radicand_element(arguments(t)[1], xk) == u, ats) || return nothing
    a, b = u.num.c[2], u.num.c[1]
    one_plus_u2 = frac(UPoly{Q}(Q[1])) + u * u
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    ct = mk(bd, :cos, bd.x)
    xt = mk(bd, :/, mk(bd, :+, mk(bd, :tan, bd.x), cterm(bd, -b)), cterm(bd, a))
    function sub(t)
        if safe_iscall(t) && !isempty(arguments(t))
            opname(operation(t)) === :atan && return bd.x
            rp = radical_parts(t)
            if rp !== nothing && denominator(rp[1]) == 2
                q = radicand_element(rp[2], xk)
                if q !== nothing && isone(q.den) && degree(q.num) == 2
                    K = q.num.c[1]                      # q = K (1 + u²) with √K rational
                    sK = K > 0 ? rat_sqrt(K) : nothing
                    if sK !== nothing && q == frac(UPoly{Q}(Q[K])) * one_plus_u2
                        e = Int(numerator(rp[1]))       # (K (1 + u²))^(e/2) = (√K)^e / cos^e t
                        re = mk(bd, :/, cterm(bd, sK^e), e == 1 ? ct : mk(bd, :^, ct, bd.lift(e)))
                        return re
                    end
                end
            end
            return term_rebuild(bd, t, Any[sub(s) for s in arguments(t)])
        end
        return string(t) == xk ? xt : t
    end
    g = mk(bd, :/, sub(f), mk(bd, :*, cterm(bd, a), mk(bd, :^, ct, bd.lift(2))))
    ATAN_SUBST[] = true
    G = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        nothing
    finally
        ATAN_SUBST[] = false
    end
    (G === nothing || G isa IntegralWithRootSums) && return nothing
    # map back
    arcterm = ats[1]
    bu = Builder(bd.build, bd.lift, arguments(ats[1])[1])     # rational functions of u printed with the u term
    P = UPoly{Q}
    w = P(Q[1, 0, 1])                                   # 1 + u²
    rterm = mk(bd, :sqrt, poly_term(bu, w))             # √(1 + u²)
    function cis(k::Int)                                # (1 + i u)^|k| = A + i B
        A, B = one(P), zero(P)
        for _ in 1:abs(k)
            A, B = A - xpoly(Q) * B, B + xpoly(Q) * A
        end
        return A, k < 0 ? -B : B
    end
    # A / (1 + u²)^(k/2)
    function over(A, k::Int)
        iszero(A) && return bd.lift(0)
        k = abs(k)
        r = frac_term(bu, frac(A, w^(k ÷ 2)))
        return isodd(k) ? mk(bd, :/, r, rterm) : r
    end
    function back(t)
        if safe_iscall(t) && !isempty(arguments(t))
            n = opname(operation(t))
            args = arguments(t)
            if n in (:sin, :cos, :tan, :cot) && length(args) == 1
                e = radicand_element(args[1], xk)
                if e !== nothing && isone(e.den) && degree(e.num) == 1 && iszero(e.num.c[1])
                    c = e.num.c[2]
                    if isone(denominator(c))
                        k = Int(numerator(c))
                        A, B = cis(k)
                        n === :cos && return over(A, k)
                        n === :sin && return over(B, k)
                        n === :cot && return frac_term(bu, frac(A, B))
                        return frac_term(bu, frac(B, A))
                    elseif c == 1 // 2 && n === :tan    # tan(t/2) = u/(1 + √(1 + u²))
                        return mk(bd, :/, arguments(ats[1])[1], mk(bd, :+, bd.lift(1), rterm))
                    elseif c == 1 // 2 && n === :cot    # cot(t/2) = (1 + √(1 + u²))/u
                        return mk(bd, :/, mk(bd, :+, bd.lift(1), rterm), arguments(ats[1])[1])
                    end
                end
            end
            return term_rebuild(bd, t, Any[back(s) for s in args])
        end
        return string(t) == xk ? arcterm : t
    end
    return tidy_terms(bd, back(G), xk)
end

# ---------------------------------------------------------------------------
# Step AP: ∫ A·Lᵏ by parts, L = atan(g), asin(g), …, log(g) (a function with an algebraic derivative) and A free
# of L, after the usual route and steps CL, LP and AT have failed (∫ atan(2 tan x), Rubi 206;
# ∫ asin(x)/(1 + x²)^(3/2), Rubi 235): when Q = ∫ A is elementary,
#   ∫ A Lᵏ = Q Lᵏ - k ∫ Q Lᵏ⁻¹ L′,
# both integrals by the usual route (for g rational in sin, cos: step CL; ∫ x log²x/√(x² + 1): k = 2, then dilogarithms
# by steps DL, LF).
# ---------------------------------------------------------------------------
const PARTS_FNS = (:atan, :acot, :asin, :acos, :asec, :acsc, :asinh, :acosh, :atanh, :acoth, :acsch, :asech, :log)

# L′'s square roots √v written with Q's √u where u = κ v, κ free of x: v ≥ 0 wherever L is real (1 - g² for asin g,
# g² - 1 for acosh g, …), and there √v = √u/√κ for the principal roots. Q from step PR has the integrand's own
# radical (√(d f - d f x²), #147) beside asin's 1/√(1 - x²): two radicals of one radicand for the tower, and
# ∫ Q L′ was refused (sample 2306, (a + b asin(c x))/((d + c d x)^(5/2) √(f - c f x)))
function align_radicals(dL, Qt, xk::String, bd::Builder)
    @nospecialize dL Qt
    qr = Any[u for (e, u) in collect_radicals(Qt, xk) if denominator(e) == 2]
    isempty(qr) && return dL
    function κof(u, v)
        T, el = try
            build_tower(mk(bd, :/, u, v), xk)
        catch e
            (e isa RischNotImplemented || e isa RischError) || rethrow()
            return nothing
        end
        (isempty(T.levels) && !iszero(el) && degree(el.num) <= 0 && degree(el.den) <= 0) || return nothing
        return frac_term(Builder(bd.build, bd.lift, bd.x, T.consts), el)
    end
    pw(t, e) = e == Q(1) // 2 ? mk(bd, :sqrt, t) : mk(bd, :^, t, bd.lift(e))
    function walk(t)
        rp = radical_parts(t)
        if rp !== nothing && denominator(rp[1]) == 2 && has_x(rp[2], xk)
            any(u -> string(u) == string(rp[2]), qr) && return t
            for u in qr
                κ = κof(u, rp[2])
                κ === nothing && continue
                return mk(bd, :/, pw(u, rp[1]), pw(κ, rp[1]))
            end
            return t
        end
        (safe_iscall(t) && !isempty(arguments(t))) || return t
        return bd.build(op_function(t), (walk(a) for a in arguments(t))...)
    end
    return walk(dL)
end

function try_parts(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    PARTS[] && return nothing
    xk = string(x)
    # f = c·Lᵏ·A: one factor L (to a power k ≥ 1, k > 1 for L = log only: asinᵏ(x/a)/√(a² - x²) is step US's), the
    # others free of L; ∫ A Lᵏ = Q Lᵏ - k ∫ Q Lᵏ⁻¹ L′
    fs = product_factors!(Any[], f, 1)
    isL(t, e) = e >= 1 && safe_iscall(t) && (e == 1 || opname(operation(t)) === :log) && opname(operation(t)) in PARTS_FNS && length(arguments(t)) == 1 &&
        depends_on(arguments(t)[1], xk)
    ia = findall(((t, e),) -> isL(t, e), fs)
    isempty(ia) && return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    for j in ia                                         # (several candidates: each in turn)
        L, k = fs[j]
        Ls = string(L)
        rest = [fs[m] for m in eachindex(fs) if m != j]
        any(((t, _),) -> occursin(Ls, string(t)), rest) && continue
        A = isempty(rest) ? bd.lift(1) :
            mk(bd, :*, (e == 1 ? t : mk(bd, :^, t, bd.lift(e)) for (t, e) in rest)...)
        G = with_parts() do
            Qt = isempty(rest) ? bd.x : risch_integrate(A, x; build = build, lift = lift, verify = verify)
            Qt isa IntegralWithRootSums && return nothing
            # Q = σ Q₀ with σ locally constant (step LL's √L₁ √L₂/√(L₁ L₂)): ∫ Q L′ = σ ∫ Q₀ L′, σ kept out of the
            # integrand (sample 2306, whose σ's radicals took step AS's substitution to √(1 + sin t))
            σq, Qt0 = nothing, Qt
            mfactors(t) = (safe_iscall(t) && !isempty(arguments(t)) && opname(operation(t)) === :*) ?
                Any[s for a in arguments(t) for s in mfactors(a)] : Any[t]
            qf = mfactors(Qt)
            if length(qf) >= 2
                iσ = findfirst(t -> locally_constant(t, xk, bd), qf)
                if iσ !== nothing
                    σq = qf[iσ]
                    rq = Any[t for (m, t) in enumerate(qf) if m != iσ]
                    Qt0 = length(rq) == 1 ? rq[1] : mk(bd, :*, rq...)
                end
            end
            dL = align_radicals(term_deriv(bd, L, xk), Qt0, xk, bd)
            Lk = k == 1 ? L : mk(bd, :^, L, bd.lift(k))
            dLk = k == 1 ? dL : mk(bd, :*, bd.lift(k), k == 2 ? L : mk(bd, :^, L, bd.lift(k - 1)), dL)
            # (one flat product, so that step IT sees a constant factor of Q: b·(…)√(1 + x²)·(1/√(1 + x²)))
            QdL = Any[e == 1 ? t : mk(bd, :^, t, bd.lift(e)) for (t, e) in product_factors!(product_factors!(Any[], Qt0, 1), dLk, 1)]
            H = risch_integrate(length(QdL) == 1 ? QdL[1] : mk(bd, :*, QdL...), x; build = build, lift = lift, verify = verify)
            H isa IntegralWithRootSums && return nothing
            σq === nothing || (H = mk(bd, :*, σq, H))
            mk(bd, :+, mk(bd, :*, Qt, Lk), mk(bd, :*, bd.lift(-1), H))
        end
        # Q and H are each checked, but in the tower log(w) and log(-w) are one generator: the iπ of a log of a
        # negative argument in Q (log(x² - 1) where |x| < 1) is dropped in H's integrand Q L′, where it is not a
        # constant (∫ x³ atanh(x) log(1 - x²)). So G′ = f is checked numerically at real points of f.
        (G !== nothing && verify && !numeric_antiderivative(f, G, xk)) && (G = nothing)
        G === nothing || return G
    end
    return nothing
end

# ev(t, x0): the value (ComplexF64) of a term t of the terms ts at x = x0, with the k-th parameter (sorted by
# name) at 0.5 + 0.3k
# pz: a zero imaginary part made +0 after each operation (as the mixed-sign checker does), so that log(1 - z) and
# Li_n(z) take the same side of their cut at real z > 1 (steps PX, LG)
function numeric_evaluator(xk::String, ts...; pz::Bool = false)
    names = String[]
    function leaves!(t)
        return if safe_iscall(t) && !isempty(arguments(t))
            foreach(leaves!, arguments(t))
        else
            s = string(t)
            (
                s != xk && leaf_rational(t) === nothing && leaf_gaussian(t) === nothing && !is_e_const(t) && !is_imag_unit(t) &&
                    !(s in ("pi", "π")) && !(s in names)
            ) &&
                push!(names, s)
        end
    end
    foreach(leaves!, ts)
    sort!(names)
    return function ev(t, x0)
        if safe_iscall(t) && !isempty(arguments(t))
            fn = op_function(t)
            as = ComplexF64[ev(a, x0) for a in arguments(t)]
            v = try
                fn(as...)
            catch e
                # a real-only function with no Complex method (SpecialFunctions' expinti, sinint, cosint, as a
                # SymbolicUtils answer keeps them) at real arguments: their real parts (else the answer threw at
                # every point and was rejected, Apostol 165, ℯᵗ log(1 + t))
                (e isa MethodError || e isa DomainError) && all(a -> abs(imag(a)) <= 1.0e-12 * max(1.0, abs(a)), as) || rethrow()
                ra = map(real, as)
                # (Ci, Chi of a negative real: Ci(-y) = Ci(y) + iπ, the branch of x > 0 continued by a constant;
                # Ci((b - 1) x) of cos(b x) cos(x)/x, b < 1)
                if length(ra) == 1 && ra[1] < 0 && nameof(fn) in (:cosint, :coshint, :Ci, :Chi)
                    fn(-ra[1]) + im * pi
                else
                    e isa DomainError && rethrow()
                    fn(ra...)
                end
            end
            w = ComplexF64(v)
            return (pz && iszero(imag(w))) ? complex(real(w), 0.0) : w
        end
        s = string(t)
        s == xk && return ComplexF64(x0)
        k = findfirst(==(s), names)
        k === nothing || return ComplexF64(0.5 + 0.3k)
        return term_value(t, xk, 0.0)
    end
end

# G′ = f numerically (central differences) at two points where f is real and finite, with the parameters at
# fixed positive values (one such point when there is only one). False when no point is found: an answer that
# cannot be evaluated anywhere is not accepted (step IP's real form over ℚ(ⅈ) had 1/(1 + ⅈ²), which threw
# at every point once ⅈ = i)
function numeric_antiderivative(f, G, xk::String; pz::Bool = false)
    ev = numeric_evaluator(xk, f, G; pz = pz)
    cx = has_imag_unit(f)                               # (a complex integrand: compared where it is finite, step CI)
    found = 0
    h = 0.0
    for x0 in (0.13, 0.27, 0.41, 0.58, 0.83, 1.21, 1.77, 2.6, -0.37, -1.4)
        fv, dG = try
            fv = ev(f, x0)
            h = 1.0e-6 * max(1.0, abs(x0))
            fv, (ev(G, x0 + h) - ev(G, x0 - h)) / (2h)
        catch
            continue
        end
        (isfinite(fv) && isfinite(dG) && (cx || abs(imag(fv)) <= 1.0e-10 * max(1.0, abs(fv)))) || continue
        if abs(dG - fv) > 1.0e-4 * max(1.0, abs(fv))
            # a high frequency (e^(-40000 i x z), SymPy #21741: the error h²ω²/6 of the difference is 2·10⁻⁴):
            # Richardson's (4 D(h/2) - D(h))/3, error O(h⁴ω⁴)
            dR = try
                (4 * (ev(G, x0 + h / 2) - ev(G, x0 - h / 2)) / h - dG) / 3
            catch
                return false
            end
            abs(dR - fv) <= 1.0e-4 * max(1.0, abs(fv)) || return false
        end
        (found += 1) == 2 && return true
    end
    return found > 0
end

# f = (s₁ + s₂ + …)·R with a factor that is a sum (or difference), one of whose summands has an operation `isop`
# (a + b asinh x; atan(4x) - atan(2x)):
# ∫ f = Σ ∫ sᵢ R, each by the usual route (so by parts where sᵢ = b L). Nothing when f has no such factor, or a
# term is refused or not elementary (the terms can cancel; the caller's route then sees f whole).
function distribute_sum_factor(f, x, xk::String, isop; build, lift, verify::Bool)
    @nospecialize f x
    fs = product_factors!(Any[], f, 1)
    hasop(t) = safe_iscall(t) && !isempty(arguments(t)) && (isop(opname(operation(t))) || any(hasop, arguments(t)))
    issum(t) = safe_iscall(t) && (opname(operation(t)) === :+ || (opname(operation(t)) === :- && length(arguments(t)) == 2))
    j = findfirst(((t, e),) -> e == 1 && issum(t) && hasop(t), fs)
    j === nothing && return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    rest = Any[e == 1 ? t : mk(bd, :^, t, bd.lift(e)) for (i, (t, e)) in enumerate(fs) if i != j]
    # the summands, nested sums and differences flattened (Expr's (atan(3x) + atan(x)) - atan(2x))
    terms = Any[]
    function flat!(t, sg)
        return if safe_iscall(t) && opname(operation(t)) === :+
            foreach(a -> flat!(a, sg), arguments(t))
        elseif safe_iscall(t) && opname(operation(t)) === :- && length(arguments(t)) == 2
            flat!(arguments(t)[1], sg); flat!(arguments(t)[2], -sg)
        else
            push!(terms, sg == 1 ? t : mk(bd, :*, bd.lift(-1), t))
        end
    end
    flat!(fs[j][1], 1)
    Fs = Any[]
    for s in terms
        F = try
            risch_integrate(isempty(rest) ? s : mk(bd, :*, s, rest...), x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            return nothing
        end
        push!(Fs, F)
    end
    return add_answers(bd, Fs, xk)
end

# step SP: a refusal for the number of parameters or constants (the caps on residues and RootSums over
# parameters, MAX_CONSTS), with a factor that is a sum whose summands bring parameters of their own:
# x⁴(c + d x³ + e x⁶)/(a + b x³) = c x⁴/(a + b x³) + …, each term with fewer parameters (step IT takes the
# parameter out of the integral). The factor that leaves the fewest parameters in its largest term; nothing
# when no factor lowers the count, or a term is refused or not elementary (the caller then refuses f).
function split_param_sum(f, x; build, lift, verify::Bool)
    @nospecialize f x
    xk = string(x)
    params(t, acc = Set{String}()) = (
        safe_iscall(t) && !isempty(arguments(t)) ? foreach(a -> params(a, acc), arguments(t)) :
            (has_param(t, xk) && push!(acc, string(t))); acc
    )
    fs = product_factors!(Any[], f, 1)
    n0 = length(params(f))
    best, bestn = nothing, n0
    for (j, (t, e)) in enumerate(fs)
        (e == 1 && safe_iscall(t) && opname(operation(t)) === :+ && length(arguments(t)) >= 2) || continue
        prest = Set{String}()
        for (i, (u, _)) in enumerate(fs)
            i == j || params(u, prest)
        end
        m = maximum(length(union(prest, params(s))) for s in arguments(t))
        m < bestn && ((best, bestn) = (j, m))
    end
    best === nothing && return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    rest = Any[e == 1 ? t : mk(bd, :^, t, bd.lift(e)) for (i, (t, e)) in enumerate(fs) if i != best]
    Fs = Any[]
    for s in arguments(fs[best][1])
        F = try
            risch_integrate(isempty(rest) ? s : mk(bd, :*, s, rest...), x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            return nothing
        end
        push!(Fs, F)
    end
    return add_answers(bd, Fs, xk)
end

# run g() with PARTS set; nothing if it is not elementary or not implemented
function with_parts(g)
    PARTS[] = true
    return try
        g()
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        nothing
    finally
        PARTS[] = false
    end
end

# ---------------------------------------------------------------------------
# Step AM: by parts over a sum, for inverse trigonometric functions of tower elements (acos(eᵗ log t), atan(t eᵗ);
# SymPy #24025), which step AS (u = sin t, u linear) refuses. With f = Σ_L A_L·L + B, linear in the arcs L (the
# A_L, B free of them), and Q_L = ∫ A_L elementary:
#   ∫ f = Σ Q_L L + ∫ (B - Σ Q_L L′).
# The last integrand is often zero although its terms do not cancel as written (√(1 - e²ᵗlog²t) from L′ beside the
# integrand's √(-e²ᵗlog²t + 1)): it is tested numerically first, else integrated by the usual route. The answer is
# checked numerically.
# ---------------------------------------------------------------------------
const PARTS_SUM_FNS = (:atan, :acot, :asin, :acos, :asec, :acsc, :asinh, :acosh, :atanh, :acoth, :acsch, :asech)

# (A, B) with t = A·L + B (`nothing` for a zero part), or false when t is not linear in L (the term with string Ls)
function arc_linear_parts(bd::Builder, t, Ls::String)
    st = string(t)
    st == Ls && return (bd.lift(1), nothing)
    occursin(Ls, st) || return (nothing, t)
    isnode(t) || return false
    n, a = opname(operation(t)), arguments(t)
    neg(v) = v === nothing ? nothing : mk(bd, :*, bd.lift(-1), v)
    add(vs) = (ws = Any[v for v in vs if v !== nothing]; isempty(ws) ? nothing : length(ws) == 1 ? ws[1] : mk(bd, :+, ws...))
    ps = Any[arc_linear_parts(bd, s, Ls) for s in a]
    any(p -> p === false, ps) && return false
    if n === :+
        return (add(first.(ps)), add(last.(ps)))
    elseif n === :- && length(a) == 1
        return (neg(ps[1][1]), neg(ps[1][2]))
    elseif n === :- && length(a) == 2
        return (add(Any[ps[1][1], neg(ps[2][1])]), add(Any[ps[1][2], neg(ps[2][2])]))
    elseif n === :*
        js = findall(p -> p[1] !== nothing, ps)
        length(js) == 1 || return false
        j = js[1]
        others = Any[a[m] for m in eachindex(a) if m != j]
        mul(v) = v === nothing ? nothing : isempty(others) ? v : mk(bd, :*, v, others...)
        return (mul(ps[j][1]), mul(ps[j][2]))
    elseif n === :/ && length(a) == 2
        ps[2][1] === nothing || return false
        dv(v) = v === nothing ? nothing : mk(bd, :/, v, a[2])
        return (dv(ps[1][1]), dv(ps[1][2]))
    end
    return false
end

function try_parts_sum(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    PARTS[] && return nothing
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    Ls = Any[]
    function arcs!(t)
        isnode(t) || return
        return if opname(operation(t)) in PARTS_SUM_FNS && length(arguments(t)) == 1 && depends_on(t, xk)
            any(L -> string(L) == string(t), Ls) || push!(Ls, t)
        else
            foreach(arcs!, arguments(t))
        end
    end
    arcs!(f)
    isempty(Ls) && return nothing
    Lstr = map(string, Ls)
    free_of_arcs(t) = !any(s -> occursin(s, string(t)), Lstr)
    G = with_parts() do
        rest = f
        terms = Any[]                                   # Q_L·L
        resid = Any[]                                   # -Q_L·L′
        for L in Ls
            p = arc_linear_parts(bd, rest, string(L))
            (p === false || p[1] === nothing || !free_of_arcs(p[1])) && return nothing
            A, rest = p
            Q = risch_integrate(A, x; build = build, lift = lift, verify = verify)
            Q isa IntegralWithRootSums && return nothing
            push!(terms, mk(bd, :*, Q, L))
            push!(resid, mk(bd, :*, bd.lift(-1), Q, term_deriv(bd, L, xk)))
            rest === nothing && (rest = bd.lift(0))
        end
        free_of_arcs(rest) || return nothing
        R = mk(bd, :+, rest, resid...)
        ev = numeric_evaluator(xk, R)
        nz, n = false, 0
        for x0 in (0.13, 0.27, 0.41, 0.58, 0.83, 1.21, 1.77, 2.6, -0.37, -1.4)
            vs = try
                Any[ev(t, x0) for t in (rest, resid...)]
            catch
                continue
            end
            all(isfinite, vs) || continue
            abs(sum(vs)) <= 1.0e-9 * max(1.0, maximum(abs, vs)) || (nz = true; break)
            n += 1
        end
        H = (nz || n < 2) ? risch_integrate(R, x; build = build, lift = lift, verify = verify) : nothing
        H isa IntegralWithRootSums && return nothing
        H === nothing ? (length(terms) == 1 ? terms[1] : mk(bd, :+, terms...)) : mk(bd, :+, terms..., H)
    end
    (G !== nothing && verify && !numeric_antiderivative(f, G, xk)) && return nothing
    return G
end

# ---------------------------------------------------------------------------
# Step AB: acosh(u) has derivative u'/(√(u - 1) √(u + 1)) on the principal branch, everywhere; the tower writes it
# with y = √(u² - 1) (y² = u² - 1, the same algebra), equal to √(u - 1) √(u + 1) only for Re u ≥ 0 off the cut:
# ∫ acosh x = x acosh x - √(x² - 1) is wrong at x = -0.5 (F' = 3.25i, f = 2.09i) and x = -2.1. In the answer of the
# outermost call, each radical (u² - 1)^(k/2) of an acosh argument u is written (u - 1)^(k/2) (u + 1)^(k/2): the
# same y, now valid for every x (Rubi's and Mathematica's form). Not when the integrand has a radical of a multiple
# of u² - 1 itself (that y is the user's √(u² - 1); step AH), nor for a RootSum answer.
# ---------------------------------------------------------------------------
function acosh_branch_radicals(f, F, x, build, lift)
    @nospecialize f F x
    F isa IntegralWithRootSums && return F
    xk = string(x)
    us = Dict{String, Any}()
    walk(t) = safe_iscall(t) && !isempty(arguments(t)) &&
        (
        (
            opname(operation(t)) === :acosh && length(arguments(t)) == 1 && has_x(arguments(t)[1], xk) &&
                (us[string(arguments(t)[1])] = arguments(t)[1]); foreach(walk, arguments(t))
        )
    )
    walk(f)
    isempty(us) && return F
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    Qs = Any[(u, mk(bd, :+, mk(bd, :^, u, bd.lift(2)), bd.lift(-1))) for u in values(us)]
    rel = acosh_radical_rel(bd, xk)                     # r/Qt: true when 1, :const when another constant
    rads = collect_radicals(f, xk)
    Qs = filter(((u, Qt),) -> !any(((e, r),) -> rel(r, Qt) !== false, rads), Qs)
    isempty(Qs) && return F
    return rewrite_acosh_radicals(F, Qs, xk, bd, rel)
end
acosh_radical_rel(bd::Builder, xk::String) = function (r, Qt)
    T, el = try
        build_tower(mk(bd, :/, r, Qt), xk)
    catch e
        (e isa RischNotImplemented || e isa RischError || e isa NeedComplex) || rethrow()
        return false
    end
    isempty(T.levels) || return false
    c = const_value(T, el)
    return c === nothing ? false : isone(c) ? true : :const
end
# F with each radical (u² - 1)^(k/2), (u, u² - 1) ∈ Qs, written (u - 1)^(k/2) (u + 1)^(k/2)
function rewrite_acosh_radicals(F, Qs, xk::String, bd::Builder, rel)
    @nospecialize F
    changed = false
    function rw(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        rp = radical_parts(t)
        if rp !== nothing && denominator(rp[1]) == 2 && has_x(rp[2], xk)
            for (u, Qt) in Qs
                rel(rp[2], Qt) === true || continue
                changed = true
                e = rp[1]
                pw(b) = e == Q(1) // 2 ? mk(bd, :sqrt, b) : mk(bd, :^, b, bd.lift(e))
                return mk(bd, :*, pw(mk(bd, :+, u, bd.lift(-1))), pw(mk(bd, :+, u, bd.lift(1))))
            end
        end
        return term_rebuild(bd, t, Any[rw(a) for a in arguments(t)])
    end
    G = rw(F)
    return changed ? G : F
end

# ---------------------------------------------------------------------------
# Step AH: acosh(u), u linear in x, beside radicals of R = k (u² - 1), k constant (d - c²d x² with acosh(c x), Rubi
# 7.2.4; acosh(x)/√(x² - 1), k = 1): R^p = s^(2p) Y^(2p) with Y = √(u - 1) √(u + 1), the radical of acosh's own
# derivative u'/Y, and s = √R/Y, constant on each interval (s² = k; principal branches, R^p = (√R)^(2p)). The
# integrand f = s^n g with g in Y² = u² - 1, and ∫ f = s^n ∫ g, the inner answer's radicals of u² - 1 written as
# powers of Y (step AB's rewrite: they stand for Y here, so the answer holds for every x, not only u ≥ 1). (With R
# kept, by parts reached √R beside asin's substitution and the u-substitution fallback spent minutes building
# towers: sample 2743.) Top-level factors only; nothing when no radical is proportional to u² - 1 or R appears
# elsewhere.
# ---------------------------------------------------------------------------
function acosh_radical_ratio(f, x, xk::String, build, lift)
    @nospecialize f x
    us = Any[]
    walk(t) = safe_iscall(t) && !isempty(arguments(t)) &&
        (opname(operation(t)) === :acosh ? push!(us, arguments(t)[1]) : foreach(walk, arguments(t)))
    walk(f)
    (isempty(us) || any(u -> string(u) != string(us[1]), us)) && return nothing
    u = us[1]
    Tu, eu = try
        build_tower(u, xk)
    catch e
        (e isa RischNotImplemented || e isa RischError) ? (nothing, nothing) : rethrow()
    end
    (Tu === nothing || !isempty(Tu.levels) || !isone(eu.den) || degree(eu.num) != 1) && return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    Qt = mk(bd, :+, mk(bd, :^, u, bd.lift(2)), bd.lift(-1))
    Y = mk(bd, :*, mk(bd, :sqrt, mk(bd, :+, u, bd.lift(-1))), mk(bd, :sqrt, mk(bd, :+, u, bd.lift(1))))
    function proportional(R)
        T, el = try
            build_tower(mk(bd, :/, R, Qt), xk)
        catch e
            (e isa RischNotImplemented || e isa RischError) ? (nothing, nothing) : rethrow()
        end
        return T !== nothing && isempty(T.levels) && const_value(T, el) !== nothing
    end
    fs = product_factors!(Any[], f, 1)
    out, σs, Rs = Any[], Any[], Set{String}()
    for (t, e) in fs
        rp = radical_parts(t)
        if rp !== nothing && denominator(rp[1]) == 2 && has_leaf(rp[2], xk) && proportional(rp[2])
            p = rp[1]
            push!(out, mk(bd, :^, Qt, bd.lift(p * e)))
            n = Int(2p * e)
            s = mk(bd, :/, mk(bd, :sqrt, rp[2]), Y)
            push!(σs, n == 1 ? s : mk(bd, :^, s, bd.lift(n)))
            push!(Rs, string(rp[2]))
        else
            push!(out, e == 1 ? t : mk(bd, :^, t, bd.lift(e)))
        end
    end
    isempty(σs) && return nothing
    g = length(out) == 1 ? out[1] : mk(bd, :*, out...)
    sg = string(g)
    any(R -> occursin(R, sg), Rs) && return nothing
    σ = length(σs) == 1 ? σs[1] : mk(bd, :*, σs...)
    return g, σ, bd, Any[(u, Qt)]
end

# ---------------------------------------------------------------------------
# Step IC: an inverse function of its own function, w = atanh(tanh(L)), acoth(tanh L), atanh(coth L), acoth(coth L),
# atan(tan L), acot(cot L), asinh(sinh L) (w' = L'), atan(cot L), acot(tan L) (w' = -L'), L = s + r linear in x with a
# symbol s found nowhere else in f (Rubi 7.3.7, x³ atanh(tanh(a + b x))³): w = σL + κ with κ' = 0 (κ = iπ/2 for acoth
# of tanh, a multiple of π for atan of tan, between their jumps). ∫ f with w ↦ σL is F(x; s), an identity in s, so
# F(x; σw - r) is ∫ f: Rubi's answers in w.
# ---------------------------------------------------------------------------
const INV_COMPOSITIONS = Dict(
    (:atanh, :tanh) => 1, (:acoth, :tanh) => 1, (:atanh, :coth) => 1, (:acoth, :coth) => 1,
    (:atan, :tan) => 1, (:acot, :cot) => 1, (:asinh, :sinh) => 1,
    (:atan, :cot) => -1, (:acot, :tan) => -1
)

function integrate_inverse_compositions(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    comp(t) = (
            isnode(t) && length(arguments(t)) == 1 && isnode(arguments(t)[1]) &&
            length(arguments(arguments(t)[1])) == 1 &&
            haskey(INV_COMPOSITIONS, (opname(operation(t)), opname(operation(arguments(t)[1]))))
        ) ?
        INV_COMPOSITIONS[(opname(operation(t)), opname(operation(arguments(t)[1])))] : nothing
    ws = Any[]
    find(t) = (comp(t) !== nothing && depends_on(t, xk)) ? push!(ws, t) : (isnode(t) && foreach(find, arguments(t)))
    find(f)
    isempty(ws) && return nothing
    L = arguments(arguments(ws[1])[1])[1]
    all(w -> string(arguments(arguments(w)[1])[1]) == string(L), ws) || return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    # L = s + r: s a symbol summand of L (not x), found in f only inside the w's; L linear in x
    (isnode(L) && opname(operation(L)) === :+) || return nothing
    b = term_deriv(bd, L, xk)
    (b === nothing || depends_on(b, xk)) && return nothing
    leaves(t, acc = Set{String}()) = (isnode(t) ? foreach(a -> leaves(a, acc), arguments(t)) : push!(acc, string(t)); acc)
    wstr = Set(string(w) for w in ws)
    outside(t, acc = Set{String}()) = (
        string(t) in wstr ? acc : isnode(t) ? (foreach(a -> outside(a, acc), arguments(t)); acc) :
            (push!(acc, string(t)); acc)
    )
    out = outside(f)
    Ls = arguments(L)
    i = findfirst(
        a -> !isnode(a) && string(a) != xk && leaf_rational(a) === nothing && !is_e_const(a) &&
            string(a) ∉ ("π", "pi") && !(string(a) in out) && !(string(a) in leaves(b)), Ls
    )
    i === nothing && return nothing
    s = string(Ls[i])
    σ = comp(ws[1])
    all(w -> comp(w) == σ, ws) || return nothing
    σL = σ == 1 ? L : mk(bd, :*, bd.lift(-1), L)
    rw(t) = string(t) in wstr ? σL : isnode(t) ? term_rebuild(bd, t, Any[rw(a) for a in arguments(t)]) : t
    F = try
        risch_integrate(rw(f), x; build = build, lift = lift, verify = verify)
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        return nothing
    end
    # s ↦ σw - r, r = L - s
    rest = Any[a for (j, a) in enumerate(Ls) if j != i]
    r = length(rest) == 1 ? rest[1] : mk(bd, :+, rest...)
    w = ws[1]
    snew = mk(bd, :+, σ == 1 ? w : mk(bd, :*, bd.lift(-1), w), mk(bd, :*, bd.lift(-1), r))
    back(t) = isnode(t) ? term_rebuild(bd, t, Any[back(a) for a in arguments(t)]) : (string(t) == s ? snew : t)
    return subst_answer(F, back, bd)
end
