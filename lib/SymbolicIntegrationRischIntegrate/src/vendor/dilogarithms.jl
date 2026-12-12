# Step DL: dilogarithms. ∫ θ·r(x) with θ = log(a x + b) (a level over ℚ(x) only, a, b ∈ ℚ) and r ∈ ℚ(x):
# each simple pole c ∈ ℚ of r with residue ρ and K = a c + b ≠ 0 gives (s = x - c, a s + K = a x + b)
#   K > 0:  ρ (log K · log|s| - Li₂(-a s/K))          (log(K + a s) = log K + log(1 + a s/K))
#   K < 0:  ρ (½ log²(a s) + Li₂(-K/(a s)))            (log(K + a s) = log(a s) + log(1 - |K|/(a s)))
# both with derivative ρ θ/(x - c) on the domain a x + b > 0 (Li₂(z)' = -log(1 - z)/z). The term
# keeps that derivative for the exact check (as SpecialTerm); the rest of the integrand goes through
# the normal algorithm. Printed with `PolyLog.li2`, which the symbolic package must support.
# (ρ, a, b, c in the constant field: ℚ, or a parameter field ℚ(a, …) (∫ log(x)/(a + bx)); there the sign
# of K is proven (a rational, or the oracle's); else Rubi's form log v · log(1 - v/K) + Li₂(v/K), v = a x + b, for
# every sign of K, on the interval of v > 0 next to v = 0)
# Poles in pairs: c, c̄ ∈ ℚ(i) (`DilogPairTerm`), c, c̄ ∈ ℚ(√d) real (`DilogQuadTerm`); θ = log of a product of
# linear factors: step LF (`DilogGroup`).
struct DilogTerm
    ρ::Any
    a::Any
    b::Any
    c::Any
    deriv::Any
end
# A pair of simple poles c, c̄ ∈ ℚ(i) \ ℚ (r over ℚ), residues ρ, ρ̄: with v = a x + b > 0 and K = a c + b (not real),
#   ∫ v′ log v/(v - K) = log v · log(1 - v/K) + Li₂(v/K)
# (1 - v/K and v/K stay off the cuts), and twice the real part is, α = arg K, sgn = sign(Im K),
#   ρr log v log(((v - Kr)² + Ki²)/|K|²) - 2ρi log v (atan((v - Kr)/Ki) + atan(Kr/Ki))
#     + 2ρr Re Li₂(v/|K| e^(-iα)) - 2ρi Im Li₂(v/|K| e^(-iα)),   -α = atan(Kr/Ki) - sgn π/2,
# (arg(1 - v/K) = arg(K - v) - α, continuous from 0 at v = 0); deriv: (ρ/(x - c) + ρ̄/(x - c̄)) θ.
# (over a parameter field ℚ(a, …) too: then c = cr + i ci, ρ = ρr + i ρi, a, b have parts in that field, and the sign
# of Ki, when not proven, is Ki/√(Ki²) in the answer)
struct DilogPairTerm
    ρr::Any
    ρi::Any
    a::Any
    b::Any
    cr::Any              # c = cr + i ci, ci > 0
    ci::Any
    deriv::Any
end
# A pair of simple real poles c, c̄ = (-B ± √Δ)/2 ∈ ℚ(√d) \ ℚ (a factor x² + B x + C of the denominator, Δ > 0 not a
# square), residues ρ, ρ̄ ∈ ℚ(√d): the DilogTerm formulas for each, over ℚ(√d) (∫ log(x² - 1)/(x² - 2) after
# step LF; deriv: (ρ/(x - c) + ρ̄/(x - c̄)) θ).
struct DilogQuadTerm
    ρ::Any
    a::Any
    b::Any
    c::Any
    deriv::Any
end
qconj(x::QSB{D, B}) where {D, B} = QSB{D, B}(x.a, -x.b)

# Step LF: θ = log u with u = l ∏ (x - rⱼ)^eⱼ (rⱼ ∈ ℚ, more than one factor, l put into a factor with eⱼ = ±1; log(t² - 1)
# after t = √(1 + x), log((t² - 1)/(2t)) after the Euler substitution for √(x² + 1)): θ = Σ eⱼ log(x - rⱼ) where every x - rⱼ > 0, and each pole gives the terms above for each
# log(x - rⱼ), weighted by eⱼ, in one `DilogGroup` with the derivative ρ θ/(x - c) (a pole c = rⱼ: ½ log²(x - rⱼ))
struct DilogGroup
    terms::Vector{Any}
    deriv::Any
end

# Step DC: a factor Q = (x - α)² + β² of u with complex roots c, c̄ = α ± iβ (α, β² ∈ ℚ; log(u² + 2), log(u² + u + 1)
# after u = sinh x, Rubi 201, 202). With poles of r at c, c̄ (residues γ, γ̄), ∫ log Q (γ/(x - c) + γ̄/(x - c̄)) is
#   2 Re[γ (½ log²(x - c) + log(x - c̄) log w + Li₂(w̄))],  w = (c - x)/(c - c̄) = ½ + i(x - α)/(2β),
# (log(x - c)/(x - c) and log(x - c̄)/(x - c) = d/dx[log(x - c̄) log w + Li₂(w̄)]); Re w = ½, so no log or Li₂ crosses a
# branch cut: continuous on ℝ. With A = ½ log((x - α)² + β²), Φ = atan((x - α)/β), Θ = Φ - π/2 (= arg(x - c)):
#   Re S = ½(A² - Θ²) + A(A - log 2β) + ΘΦ + Re Li₂(ρ e^(-iΦ)),  Im S = AΘ + AΦ - Θ(A - log 2β) + Im Li₂(ρ e^(-iΦ)),
# ρ = √((x - α)² + β²)/(2β), and the term is 2e(Re γ Re S - Im γ Im S) for log Qᵉ.
struct ConjFactor
    α::Q
    b2::Q                                               # β²
end
struct DilogConjTerm
    γ::Any                                              # the residue at c, in ℚ(√D), D < 0 (c = α + s√D)
    s::Q                                                # β = s √|D|
    f::ConjFactor
    e::Int
    deriv::Any
end

# the linear factors (a, b, e) of u, u = Π (a x + b)^e, or nothing; over ℚ(√d) when u has irreducible quadratic
# factors with real roots in one ℚ(√d) (log(t² + t - 1) = log(t - r₊) + log(t - r₋), r± = (-1 ± √5)/2, Rubi 204)
function dilog_factors(u::Frac{UPoly{C}}) where {C}
    (isone(u.den) && degree(u.num) == 1) && return [(u.num.c[2], u.num.c[1], 1)]
    C === Q || return nothing
    out = Tuple{Any, Any, Int}[]
    dd = nothing
    for (P0, sgn) in ((u.num, 1), (u.den, -1)), (g, m) in squarefree(monic(P0))
        degree(g) == 0 && continue
        for h in factor_Q(g)
            if degree(h) == 1
                push!(out, (Q(1), h.c[1], sgn * m))
                continue
            end
            degree(h) == 2 || return nothing
            C0, B0 = h.c[1], h.c[2]
            Δ = B0^2 - 4C0
            if Δ < 0                                    # complex roots α ± iβ: log of the factor kept whole
                push!(out, (ConjFactor(-B0 / 2, -Δ / 4), nothing, sgn * m))
                continue
            end
            sq, d = sqfree_split(numerator(Δ) * denominator(Δ))
            (dd === nothing || dd == d) || return nothing
            dd = d
            S = QS{Int(d)}
            for sg in (1, -1)                           # x - r, r = (-B ± √Δ)/2
                push!(out, (S(Q(1), Q(0)), S(B0 / 2, -sg * Q(sq, denominator(Δ)) / 2), sgn * m))
            end
        end
    end
    nconj = count(((a, _, _),) -> a isa ConjFactor, out)
    (length(out) >= 2 || nconj == 1) || return nothing
    (nconj > 0 && dd !== nothing) && return nothing     # (complex and real irrational roots together)
    if dd !== nothing                                   # all over ℚ(√d)
        S = QS{Int(dd)}
        toS(v) = v isa Q ? S(v, Q(0)) : v
        out = Tuple{Any, Any, Int}[(toS(a), toS(b), e) for (a, b, e) in out]
    end
    # the leading coefficient l into a factor with exponent ±1: l (x - r) = l x - l r, (x - r)⁻¹/l = (l x - l r)⁻¹
    l = lc(u.num) / lc(u.den)
    if !isone(l)
        j = findfirst(((a, _, e),) -> abs(e) == 1 && !(a isa ConjFactor), out)
        j === nothing && return nothing
        a, b, e = out[j]
        out[j] = (a * l, b * l, e)
    end
    return out
end

function dilog_split(T::Tower, i::Int, p::UPoly)
    C = ctype(T)
    ((C === Q || real_param_field(C)) && i == 1 && T.levels[1].kind === :log && degree(p) == 1) || return nothing
    facs = dilog_factors(T.levels[1].arg)
    facs === nothing && return nothing
    single = length(facs) == 1
    facS = facs[1][1] isa QSB                           # factors over ℚ(√d)
    conv(v) = facS ? typeof(facs[1][1])(v, Q(0)) : v
    r = p.c[2]                                          # coefficient of θ, ∈ ℚ(x)
    D1 = r.den
    terms = Any[]
    simple = zero(r)
    θ = frac(xpoly(T.Ts[1]))
    # the terms for one pole (pair) over the factors, as one term (one factor) or a DilogGroup
    function add!(mkterm, rs)
        ts = Any[mkterm(a, b, e) for (a, b, e) in facs]
        any(isnothing, ts) && return
        simple = simple + rs
        dv = liftto(T, rs, 1) * θ
        return push!(terms, single ? ts[1](dv) : DilogGroup(Any[t(nothing) for t in ts], dv))
    end
    # a pole c of order μ ≥ 2: the parts cⱼ/(x - c)ʲ, j ≥ 2, by parts, θ cⱼ/(x - c)ʲ = (Eⱼ θ)′ - Eⱼ θ′ with
    # Eⱼ = -cⱼ/((j - 1)(x - c)^(j-1)): Eⱼ θ joins the answer (`extra`), -Eⱼ θ′ the rational coefficient (`rat0`)
    K = typeof(r)
    extra, rat0 = zero(K), zero(K)
    dθ = D(T, 0, T.levels[1].arg) / T.levels[1].arg
    for c in constant_roots(quo(D1, gcd(D1, deriv(D1))))
        lin = UPoly{C}(C[-c, one(C)])
        μ, H = 0, D1
        while iszero(rem(H, lin))
            H = quo(H, lin)
            μ += 1
        end
        if μ >= 2                                       # Laurent coefficients of r at c: N(c + t)/H(c + t)
            sh(q) = foldr((a, acc) -> acc * UPoly{C}(C[c, one(C)]) + UPoly{C}(C[a]), q.c; init = zero(UPoly{C}))
            A, B = sh(r.num), sh(H)
            co(q, j) = j + 1 <= length(q.c) ? q.c[j + 1] : zero(C)
            sr = C[]
            for j in 0:(μ - 1)
                acc = co(A, j)
                for i2 in 0:(j - 1)
                    acc = acc - sr[i2 + 1] * co(B, j - i2)
                end
                push!(sr, acc / co(B, 0))
            end
            for j in 2:μ                                # cⱼ = sr[μ - j + 1]
                cj = sr[μ - j + 1]
                iszero(cj) && continue
                Ej = frac(UPoly{C}(C[-cj / cfromQ(C, Q(j - 1))]), lin^(j - 1))
                extra = extra + Ej
                rat0 = rat0 - Ej * dθ
                simple = simple + frac(UPoly{C}(C[cj]), lin^j)
            end
            ρ = sr[μ]                                   # the residue
        else
            ρ = peval(r.num, c) / peval(deriv(D1), c)
        end
        iszero(ρ) && continue
        # K = a c + b = 0, log(a s)/s: elementary for one factor (the normal algorithm), ½ log²(a s) in a group
        add!(
            (a, b, e) -> (a isa ConjFactor || (single && iszero(a * conv(c) + b))) ? nothing :
                (dv -> DilogTerm(conv(e * ρ), a, b, conv(c), dv)),
            frac(UPoly{C}(C[ρ]), lin)
        )
    end
    # pairs of poles c, c̄ = cr ± i ci: with r over ℚ the roots in ℚ(i) (the log's a, b may have parameters); over
    # ℚ(a, …) the quadratic factors of D1 with -Δ a square (atan(x - a): poles a ± i)
    two = cfromQ(C, Q(2))
    function add_pair!(cr, ci, ρr, ρi)
        num_ = UPoly{C}(C[-two * (ρr * cr + ρi * ci), two * ρr])    # ρ/(x - c) + ρ̄/(x - c̄)
        den_ = UPoly{C}(C[cr * cr + ci * ci, -two * cr, one(C)])
        return add!(
            (a, b, e) -> facS ? nothing :           # (complex poles with irrational log factors: not handled)
                a isa ConjFactor ?                # the pole is a root of the factor itself (step DC)
                ((C === Q && a.α == cr && a.b2 == ci * ci) ? (dv -> DilogConjTerm(QS{-1}(ρr, ρi), ci, a, e, dv)) : nothing) :
                (dv -> DilogPairTerm(cfromQ(C, Q(e)) * ρr, cfromQ(C, Q(e)) * ρi, a, b, cr, ci, dv)),
            frac(num_, den_)
        )
    end
    rq(c) = C === Q ? c : crational(c)
    if all(c -> rq(c) !== nothing, D1.c) && all(c -> rq(c) !== nothing, r.num.c)
        D1i = UPoly{QI}(QI[QI(rq(c), Q(0)) for c in D1.c])
        Ni = UPoly{QI}(QI[QI(rq(c), Q(0)) for c in r.num.c])
        for c in constant_roots(D1i)
            c.im > 0 || continue
            lin = UPoly{QI}(QI[-c, one(QI)])
            iszero(rem(D1i, lin * lin)) && continue
            ρ = peval(Ni, c) / peval(deriv(D1i), c)
            iszero(ρ) && continue
            add_pair!(cfromQ(C, c.re), cfromQ(C, c.im), cfromQ(C, ρ.re), cfromQ(C, ρ.im))
        end
    elseif C !== Q
        CC = cplx_type(C)
        I = cimag(CC)
        up(q) = UPoly{CC}(CC[to_complex(CC, c) for c in q.c])
        half = inv(cfromQ(CC, Q(2)))
        for (g, m) in squarefree(D1)
            (m == 1 && degree(g) == 2) || continue
            p0, p1 = g.c[1], g.c[2]
            sq = csqrt(two * two * p0 - p1 * p1)
            (sq === nothing || iszero(sq)) && continue
            cr, ci = -p1 / two, sq / two
            # (ci < 0 swaps c and c̄, ρ and ρ̄: the pair's terms are the same, so an unproven sign is kept as it is)
            sg = proven_sign(ci, T.consts)
            sg == -1 && (ci = -ci)
            c = to_complex(CC, cr) + I * to_complex(CC, ci)
            ρ = peval(up(r.num), c) / peval(up(deriv(D1)), c)
            iszero(ρ) && continue
            ρr, ρi = to_real((ρ + cconj(ρ)) * half), to_real((ρ - cconj(ρ)) * inv(I + I))
            (ρr === nothing || ρi === nothing) && continue
            add_pair!(cr, ci, ρr, ρi)
        end
    end
    # step DC: poles at the complex roots c = α + s√D (D < 0, not ℚ(i)) of a factor Q of u, from that factor of D1
    if C === Q && any(((a, _, _),) -> a isa ConjFactor, facs)
        for (g0, m) in squarefree(monic(D1)), g in (m == 1 && degree(g0) >= 2 ? factor_Q(g0) : ())
            degree(g) == 2 || continue
            C0, B0 = g.c[1], g.c[2]
            Δ = B0^2 - 4C0
            Δ < 0 || continue
            sq, dd = sqfree_split(numerator(Δ) * denominator(Δ))
            dd == -1 && continue                        # (roots in ℚ(i): the pairs above)
            Sd = QS{Int(dd)}
            sc = Q(sq, denominator(Δ)) / 2
            rt = Sd(-B0 / 2, sc)                        # c = α + iβ, β = sc √|D|
            toS(q) = UPoly{Sd}(Sd[Sd(cc, Q(0)) for cc in q.c])
            γ = peval(toS(r.num), rt) / peval(toS(deriv(D1)), rt)
            iszero(γ) && continue
            num_ = UPoly{Q}(Q[-2 * (γ * qconj(rt)).a, 2γ.a])
            add!(
                (a, b, e) -> (a isa ConjFactor && a.α == -B0 / 2 && a.b2 == -Δ / 4) ?
                    (dv -> DilogConjTerm(γ, sc, a, e, dv)) : nothing, frac(num_, g)
            )
        end
    end
    if C === Q
        # pairs of real poles in ℚ(√d)
        for (g0, m) in squarefree(monic(D1)), g in (m == 1 && degree(g0) >= 2 ? factor_Q(g0) : ())
            degree(g) == 2 || continue                  # (factor_Q needs a squarefree polynomial)
            C0, B0 = g.c[1], g.c[2]
            Δ = B0^2 - 4C0
            Δ > 0 || continue
            sq, dd = sqfree_split(numerator(Δ) * denominator(Δ))
            isone(dd) && continue
            Sd = QS{Int(dd)}
            rt = Sd(-B0 / 2, Q(sq, denominator(Δ)) / 2)      # (-B + √Δ)/2
            toS(q) = UPoly{Sd}(Sd[Sd(cc, Q(0)) for cc in q.c])
            ρ = peval(toS(r.num), rt) / peval(toS(deriv(D1)), rt)
            iszero(ρ) && continue
            ρc, cc = qconj(ρ), qconj(rt)
            num_ = UPoly{Q}(Q[-(ρ * cc + ρc * rt).a, (ρ + ρc).a])
            toSd(v) = v isa QSB ? v : Sd(v, Q(0))
            add!(
                (a, b, e) -> ((facS && !(a isa Sd)) || a isa ConjFactor) ? nothing :     # (factors over another ℚ(√d′))
                    (dv -> DilogQuadTerm(Sd(Q(e), Q(0)) * ρ, toSd(a), toSd(b), rt, dv)), frac(num_, g)
            )
        end
    end
    (isempty(terms) && iszero(extra)) && return nothing
    P = typeof(p)
    return (P(eltype(p.c)[p.c[1] + liftto(T, rat0, i - 1), r - simple]), terms, P(eltype(p.c)[zero(eltype(p.c)), liftto(T, extra, i - 1)]))
end

# the sign of a constant when it is proven (a rational, or the caller's oracle), else nothing
proven_sign(c, consts) = (q = crational(c); q !== nothing ? Int(sign(q)) : oracle_sign(c, consts))

function dilog_term(b::Builder, q::DilogTerm)
    C = typeof(q.c)
    st = poly_term(b, UPoly{C}(C[-q.c, one(C)]))       # s = x - c
    K = q.a * q.c + q.b
    li(z) = mk(b, :li2, z)          # a MethodError if the symbolic package has no method for li2
    if iszero(K)                                        # ρ ½ log²(a s) (a group of step LF)
        as = isone(q.a) ? st : mk(b, :*, cterm(b, q.a), st)
        core = mk(b, :*, cterm(b, Q(1) // 2), mk(b, :^, mk(b, :log, as), b.lift(2)))
        return isone(q.ρ) ? core : mk(b, :*, cterm(b, q.ρ), core)
    end
    Kr = crational(K)
    Ks = Kr !== nothing ? Int(sign(Kr)) : K isa QSB ? Int(sign(qs_float(K))) : oracle_sign(K, b.consts)
    if Ks === nothing
        # the sign of K not proven: with v = a x + b, log v · log(1 - v/K) + Li₂(v/K) (Rubi's form; derivative
        # ρ θ/(x - c) where v/K < 1, no case on K's sign: on all of v > 0 for K < 0, between v = 0 and the pole for
        # K > 0). Each form below holds for its sign of K only (sample 1205 at e/d < 0 took the K < 0 one)
        v = poly_term(b, UPoly{C}(C[q.b, q.a]))
        vK = mk(b, :/, v, cterm(b, K))
        core = mk(b, :+, mk(b, :*, mk(b, :log, v), mk(b, :log, mk(b, :+, b.lift(1), mk(b, :*, b.lift(-1), vK)))), li(vK))
        return isone(q.ρ) ? core : mk(b, :*, cterm(b, q.ρ), core)
    end
    Kpos = Ks == 1
    if Kpos
        L = li(mk(b, :*, cterm(b, -q.a / K), st))
        core = isone(K) ? mk(b, :*, b.lift(-1), L) :           # log K · ½ log(s²) - Li₂(-a s/K)
            mk(
                b, :+, mk(b, :*, cterm(b, Q(1) // 2), mk(b, :log, cterm(b, K)), mk(b, :log, mk(b, :^, st, b.lift(2)))),
                mk(b, :*, b.lift(-1), L)
            )
    else
        as = isone(q.a) ? st : mk(b, :*, cterm(b, q.a), st)
        core = mk(
            b, :+, mk(b, :*, cterm(b, Q(1) // 2), mk(b, :^, mk(b, :log, as), b.lift(2))),
            li(mk(b, :/, cterm(b, -K), as))
        )
    end
    return isone(q.ρ) ? core : mk(b, :*, cterm(b, q.ρ), core)
end

qs_float(x::QS{D}) where {D} = Float64(x.a) + Float64(x.b) * sqrt(Float64(D))
dilog_group_term(b::Builder, q::DilogGroup) = mk(b, :+, Any[dilog_out(b, t) for t in q.terms]...)
dilog_out(b::Builder, q::DilogTerm) = dilog_term(b, q)
dilog_out(b::Builder, q::DilogPairTerm) = dilog_pair_term(b, q)
dilog_out(b::Builder, q::DilogQuadTerm) = dilog_quad_term(b, q)
dilog_out(b::Builder, q::DilogConjTerm) = dilog_conj_term(b, q)

function dilog_conj_term(b::Builder, q::DilogConjTerm)
    D = typeof(q.γ).parameters[1]
    α, b2 = q.f.α, q.f.b2
    m = rat_sqrt(b2)
    βt = m === nothing ? mk(b, :sqrt, cterm(b, b2)) : cterm(b, m)
    Xt = iszero(α) ? b.x : poly_term(b, UPoly{Q}(Q[-α, 1]))       # x - α
    Qt = poly_term(b, UPoly{Q}(Q[α^2 + b2, -2α, 1]))               # (x - α)² + β²
    half(t) = mk(b, :*, cterm(b, Q(1, 2)), t)
    A = half(mk(b, :log, Qt))
    Φ = mk(b, :atan, m === nothing ? mk(b, :/, Xt, βt) : poly_term(b, UPoly{Q}(Q[-α / m, 1 / m])))
    Θ = mk(b, :+, Φ, mk(b, :*, cterm(b, Q(-1, 2)), b.lift(π)))
    twoβ = m === nothing ? mk(b, :*, b.lift(2), βt) : cterm(b, 2m)
    Bw = mk(b, :+, A, mk(b, :*, b.lift(-1), mk(b, :log, twoβ)))
    ρ = mk(b, :/, mk(b, :sqrt, Qt), twoβ)
    mΦ = mk(b, :*, b.lift(-1), Φ)
    sq(t) = mk(b, :^, t, b.lift(2))
    neg(t) = mk(b, :*, b.lift(-1), t)
    ReS = mk(
        b, :+, half(mk(b, :+, sq(A), neg(sq(Θ)))), mk(b, :*, A, Bw), mk(b, :*, Θ, Φ),
        mk(b, :ReLi, b.lift(2), ρ, mΦ)
    )
    ImS = mk(b, :+, mk(b, :*, A, Θ), mk(b, :*, A, Φ), neg(mk(b, :*, Θ, Bw)), mk(b, :ImLi, b.lift(2), ρ, mΦ))
    γr = q.γ.a * q.e
    γi_q = q.γ.b * q.e / q.s                            # Im γ = γ.b √|D| = (γ.b/s) β
    ts = Any[]
    sc(c, t) = isone(c) ? t : mk(b, :*, cterm(b, c), t)
    iszero(γr) || push!(ts, sc(2γr, ReS))
    iszero(γi_q) || push!(ts, m === nothing ? mk(b, :*, cterm(b, -2γi_q), βt, ImS) : sc(-2γi_q * m, ImS))
    return isempty(ts) ? b.lift(0) : length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
end
dilog_quad_term(b::Builder, q::DilogQuadTerm) =
    mk(
    b, :+, dilog_term(b, DilogTerm(q.ρ, q.a, q.b, q.c, nothing)),
    dilog_term(b, DilogTerm(qconj(q.ρ), q.a, q.b, qconj(q.c), nothing))
)

function dilog_pair_term(b::Builder, q::DilogPairTerm)
    C = typeof(q.a)
    Kr, Ki = q.a * q.cr + q.b, q.a * q.ci               # K = a c + b
    n2 = Kr^2 + Ki^2
    vp = UPoly{C}(C[q.b, q.a])                          # v = a x + b
    vt = poly_term(b, vp)
    lv = mk(b, :log, vt)
    ρr, ρi = q.ρr, q.ρi
    sc(c, t) = isone(c) ? t : mk(b, :*, cterm(b, c), t)
    ts = Any[]
    if !iszero(ρr)                                      # ρr log v log(((v - Kr)² + Ki²)/|K|²)
        w = UPoly{C}(C[q.b - Kr, q.a])
        w2 = w * w + UPoly{C}(C[Ki^2])
        push!(ts, sc(ρr, mk(b, :*, lv, mk(b, :log, poly_term(b, UPoly{C}(C[c / n2 for c in w2.c]))))))
    end
    if !iszero(ρi)                                      # -2ρi log v (atan((v - Kr)/Ki) + atan(Kr/Ki))
        at = mk(b, :atan, poly_term(b, UPoly{C}(C[(q.b - Kr) / Ki, q.a / Ki])))
        iszero(Kr) || (at = mk(b, :+, at, mk(b, :atan, cterm(b, Kr / Ki))))
        push!(ts, sc(cfromQ(C, Q(-2)) * ρi, mk(b, :*, lv, at)))
    end
    m = csqrt(n2)                                       # v/|K|
    # (m = ±|K|: with its sign not proven, √(|K|²), the principal root)
    if !(m === nothing || C === Q)
        sm = proven_sign(m, b.consts)
        m = sm === nothing ? nothing : sm == -1 ? -m : m
    end
    ρt = m === nothing ? mk(b, :/, vt, mk(b, :sqrt, cterm(b, n2))) : poly_term(b, UPoly{C}(C[c / m for c in vp.c]))
    Kir = C === Q ? Ki : crational(Ki)
    sKi = Kir !== nothing ? Int(sign(Kir)) : proven_sign(Ki, b.consts)
    # -sgn(Ki) π/2; sgn(Ki) = Ki/√(Ki²) when not proven (exact for every real Ki: sample 2418, acot(c + d coth))
    hp = sKi !== nothing ? mk(b, :*, cterm(b, Q(-sKi, 2)), b.lift(π)) :
        mk(b, :*, cterm(b, Q(-1, 2)), mk(b, :/, cterm(b, Ki), mk(b, :sqrt, mk(b, :^, cterm(b, Ki), b.lift(2)))), b.lift(π))
    φt = iszero(Kr) ? hp : mk(b, :+, mk(b, :atan, cterm(b, Kr / Ki)), hp)
    iszero(ρr) || push!(ts, sc(cfromQ(C, Q(2)) * ρr, mk(b, :ReLi, b.lift(2), ρt, φt)))
    iszero(ρi) || push!(ts, sc(cfromQ(C, Q(-2)) * ρi, mk(b, :ImLi, b.lift(2), ρt, φt)))
    return length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
end
