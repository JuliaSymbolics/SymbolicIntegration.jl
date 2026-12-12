# ---------------------------------------------------------------------------
# Step HS: ∫ c xᵐ (α + β xⁿ)^q with a symbolic exponent m or q (α, β free of x, possibly symbolic; n an integer),
# as for numeric exponents (step H1),
#   ∫ xᵐ (α + β xⁿ)^q dx = α^q x^(m+1)/(m+1) ₂F₁(-q, (m+1)/n; (m+1)/n + 1; -β xⁿ/α)
# (termwise; a symbolic m ≠ -1 is taken for granted, as Rubi does). For m = -1 (q symbolic), with w = 1 + βxⁿ/α,
# ∫ (α + βxⁿ)^q/x dx = (α^q/n) ∫ w^q/(w - 1) dw, which is, expanding in 1/w resp. w,
#   (α + βxⁿ)^q/(n q) ₂F₁(1, -q; 1 - q; α/(α + βxⁿ))                     (βxⁿ/α > 0: 0 < α/(α + βxⁿ) < 1)
#   -(α + βxⁿ)^(q+1)/(n α (q+1)) ₂F₁(1, q + 1; q + 2; 1 + βxⁿ/α)         (-1 < βxⁿ/α < 0),
# the second when β/α is a negative rational ((1 - eˣ)^q), else the first ((1 + eˣ)^q, (a + b eˣ)^q). Rubi 1508,
# 1513, 1520 (after u = eˣ). The ₂F₁ is a term (HypergeometricFunctions._₂F₁);
# a term type without it goes through the special-function fallback. Rubi 1164, 1171, 1183.
# ---------------------------------------------------------------------------
OPS[:_₂F₁] = _₂F₁

# an exponent: rational part + symbolic terms
mutable struct SymExp
    r::Q
    ts::Vector{Any}
end
symbolic(s::SymExp) = !isempty(s.ts)
function exp_term(bd::Builder, s::SymExp)
    ts = Any[t for t in s.ts]
    iszero(s.r) || push!(ts, cterm(bd, s.r))
    return isempty(ts) ? bd.lift(0) : length(ts) == 1 ? ts[1] : mk(bd, :+, ts...)
end
function add_exp!(bd::Builder, s::SymExp, E, e::Int)  # s += e·E
    r = leaf_rational(E)
    if r !== nothing
        s.r += e * Q(r)
    else
        push!(s.ts, e == 1 ? E : mk(bd, :*, bd.lift(e), E))
    end
    return s
end

# α + β xⁿ as (α, β, n) terms (α, β free of x), else nothing
function binomial_parts(bd::Builder, B, xk::String)
    (safe_iscall(B) && opname(operation(B)) in (:+, :-)) || return nothing
    args = arguments(B)
    terms = opname(operation(B)) === :+ ? Any[a for a in args] :
        length(args) == 2 ? Any[args[1], mk(bd, :*, bd.lift(-1), args[2])] : nothing
    terms === nothing && return nothing
    αs, mono = Any[], nothing
    for t in terms
        if !depends_on(t, xk)
            push!(αs, t)
            continue
        end
        mono === nothing || return nothing
        βs, n = Any[], 0
        # ((c x)^k: its factors to the power k, (a x)² of step XL's 1 - (a x)²)
        fl = Tuple{Any, Int}[]
        for (s, e) in product_factors!(Any[], t, 1)
            if safe_iscall(s) && opname(operation(s)) === :* && depends_on(s, xk)
                append!(fl, [(u, e * k) for (u, k) in product_factors!(Any[], s, 1)])
            else
                push!(fl, (s, e))
            end
        end
        for (s, e) in fl
            if !depends_on(s, xk)
                push!(βs, e == 1 ? s : mk(bd, :^, s, bd.lift(e)))
            elseif !safe_iscall(s) && string(s) == xk
                n += e
            else
                return nothing
            end
        end
        n >= 1 || return nothing
        mono = (isempty(βs) ? bd.lift(1) : length(βs) == 1 ? βs[1] : mk(bd, :*, βs...), n)
    end
    (mono === nothing || isempty(αs)) && return nothing
    return (length(αs) == 1 ? αs[1] : mk(bd, :+, αs...), mono[1], mono[2])
end

function try_binomial_symbolic(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    m = SymExp(Q(0), Any[])
    cs, bases = Any[], Tuple{Any, SymExp}[]              # (base, exponent) of the factors other than x
    for (t, e) in product_factors!(Any[], f, 1)
        if !depends_on(t, xk)
            push!(cs, e == 1 ? t : mk(bd, :^, t, bd.lift(e)))
            continue
        end
        base, E = t, nothing                            # t = base^E, E free of x (not rational: a symbolic power)
        if safe_iscall(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && !depends_on(arguments(t)[2], xk)
            base, E = arguments(t)
        end
        if !safe_iscall(base) && string(base) == xk
            E === nothing ? (m.r += e) : add_exp!(bd, m, E, e)
            continue
        end
        # (c x)^E, E symbolic: x^E times (c x)^E/x^E, constant for x > 0 (as step XK; (g x)^m (d² - e² x²)^p/(d + e x)³,
        # sample 894)
        if E !== nothing && leaf_rational(E) === nothing && e == 1 && (P = poly_parts(bd, base, xk); P !== nothing && collect(keys(P)) == [1])
            add_exp!(bd, m, E, 1)
            xE = mk(bd, :^, bd.x, E)
            push!(cs, mk(bd, :/, t, xE))
            continue
        end
        k = findfirst(((b, _),) -> string(b) == string(base), bases)
        k === nothing && (push!(bases, (base, SymExp(Q(0), Any[]))); k = length(bases))
        E === nothing ? (bases[k][2].r += e) : add_exp!(bd, bases[k][2], E, e)
    end
    any(((_, q),) -> symbolic(q), bases) || symbolic(m) || return nothing
    bases = merge_conjugate_bases(bd, bases, xk)
    if length(bases) == 1
        B, q = bases[1]
        parts = binomial_parts(bd, B, xk)
        parts !== nothing && return binomial_answer(bd, f, cs, m, q, parts...)
    end
    # P(x) (a + b x)^p (c + d x)^q, p or q symbolic (samples 169, 170, 301, 303, 306, 307)
    r = two_linear_answer(bd, f, cs, m, bases, xk)
    r === nothing || return r
    # P(x) xᵐ (α + β xⁿ)^q, P a polynomial (the other factors, nonnegative integer exponents): term by term
    # (x⁵ (d + e x) (a + b x²)^p, (d + e x)³ (d² - e² x²)^p/x², samples 891, 892, 898, 992)
    r = poly_binomial_answer(bd, f, cs, m, bases, xk)
    r === nothing || return r
    # (p₀ + p₁x)·(A₀ + A₁x + A₂x²)^q (or without the linear factor), q symbolic: completing the square
    (iszero(m.r) && !symbolic(m)) || return nothing
    lin = nothing
    if length(bases) == 2
        k = findfirst(((b, q),) -> !symbolic(q) && isone(q.r), bases)
        k === nothing && return nothing
        lin = poly_parts(bd, bases[k][1], xk)
        (lin !== nothing && maximum(keys(lin)) == 1) || return nothing
        deleteat!(bases, k)
    end
    length(bases) == 1 || return nothing
    B, q = bases[1]
    symbolic(q) || return nothing
    A = poly_parts(bd, B, xk)
    (A !== nothing && maximum(keys(A)) == 2) || return nothing
    return quadratic_answer(bd, f, cs, lin, A, q)
end

function hyp2f1_term(bd::Builder, f, args...)
    # (a rational parameter as a quotient, 3/2 for 3//2, as Rubi writes it: HypergeometricFunctions' _₂F₁ with Rational
    # parameters throws a MethodError (gamma(4//3)) for z near 1, as for sin² w, sample 1303)
    asquot(t) = (
        r = leaf_rational(t); (r === nothing || isinteger(r)) ? t :
            bd.build(/, bd.lift(Int(numerator(r))), bd.lift(Int(denominator(r))))
    )
    args = map(asquot, args)
    return try
        mk(bd, :_₂F₁, args...)
    catch err                                           # (SymEngine: _₂F₁ tries to evaluate its arguments)
        (f isa Expr || err isa MethodError) && rethrow()
        throw(MethodError(_₂F₁, args))                  # the special-function fallback, through Expr
    end
end

# ∫ c (α + β xⁿ)^q / x, q symbolic (see the header)
function binomial_over_x(bd::Builder, f, cs, α, β, n::Int, q::SymExp)
    symbolic(q) || return nothing
    isunit(t) = (r = leaf_rational(t); r !== nothing && isone(r))
    xn = n == 1 ? bd.x : mk(bd, :^, bd.x, bd.lift(n))
    βxn = isunit(β) ? xn : mk(bd, :*, β, xn)
    b = mk(bd, :+, α, βxn)                              # α + β xⁿ
    qt = exp_term(bd, q)
    rα, rβ = leaf_rational(α), leaf_rational(β)
    fs = Any[t for t in cs if !isunit(t)]
    # (a negative rational factor of β and none of α, parameters taken positive: d² - e² x², sample 891, whose first form
    # had α/(α + βxⁿ) > 1, on the cut of ₂F₁)
    function negfactor(t)
        r = leaf_rational(t)
        r !== nothing && return r < 0
        return any(((u, e),) -> (v = leaf_rational(u); v !== nothing && v < 0 && isodd(e)), product_factors!(Any[], t, 1))
    end
    if (rα !== nothing && rβ !== nothing && Q(rβ) / Q(rα) < 0) || (!(rα !== nothing && rβ !== nothing) && negfactor(β) && !negfactor(α))
        q1 = exp_term(bd, SymExp(q.r + 1, q.ts))
        F21 = hyp2f1_term(
            bd, f, bd.lift(1), q1, exp_term(bd, SymExp(q.r + 2, q.ts)),
            mk(bd, :+, bd.lift(1), isunit(α) ? βxn : mk(bd, :/, βxn, α))
        )
        den = rα !== nothing ? mk(bd, :*, cterm(bd, Q(-n) * Q(rα)), q1) : mk(bd, :*, bd.lift(-n), α, q1)
        push!(fs, mk(bd, :/, mk(bd, :^, b, q1), den), F21)
    else
        mq = exp_term(bd, SymExp(-q.r, Any[mk(bd, :*, bd.lift(-1), t) for t in q.ts]))
        F21 = hyp2f1_term(
            bd, f, bd.lift(1), mq, exp_term(bd, SymExp(1 - q.r, Any[mk(bd, :*, bd.lift(-1), t) for t in q.ts])),
            mk(bd, :/, α, b)
        )
        push!(fs, mk(bd, :/, mk(bd, :^, b, qt), n == 1 ? qt : mk(bd, :*, bd.lift(n), qt)), F21)
    end
    return mk(bd, :*, fs...)
end

# the answer c α^q u^(m+1)/(m+1) ₂F₁(-q, (m+1)/n; (m+1)/n + 1; -βuⁿ/α), u = bd.x (x, x + x₀ or sin(kx))
# a term positive by the convention for parameters: a positive rational, or a product of parameters and positive
# α > 0 proven: a positive rational, or the caller's sign oracle (a parameter's sign is not assumed: the answer holds
# for every generic sign, with the ratio below)
function positive_like(t)
    r = leaf_rational(t)
    r !== nothing && return r > 0
    return term_oracle_sign(t) == 1
end
function binomial_answer(bd::Builder, f, cs, m::SymExp, q::SymExp, α, β, n::Int)
    !symbolic(m) && m.r == -1 && return binomial_over_x(bd, f, cs, α, β, n, q)
    # (m + 1)/n a negative integer: the ₂F₁ below has c = (m + 1)/n + 1 ≤ 0 (₂F₁(-q, -1; 0; z) for (a + b x)^q/x², sample
    # 130, was -Inf). For n = 1, in u = α + β x instead: x^m = β^(-m) (-α)^m (1 - u/α)^m, so
    #   ∫ x^m (α + β x)^q dx = β^(-m-1) (-α)^m u^(q+1)/(q+1) ₂F₁(-m, q + 1; q + 2; u/α)
    if !symbolic(m) && isinteger((m.r + 1) / n) && (m.r + 1) / n < 0
        (n == 1 && symbolic(q)) || return nothing
        mi = Int(m.r)
        u = mk(bd, :+, α, (r = leaf_rational(β); r !== nothing && isone(r)) ? bd.x : mk(bd, :*, β, bd.x))
        q1 = exp_term(bd, SymExp(q.r + 1, q.ts))
        F21 = hyp2f1_term(bd, f, bd.lift(-mi), q1, exp_term(bd, SymExp(q.r + 2, q.ts)), mk(bd, :/, u, α))
        K = mk(bd, :*, mk(bd, :^, β, bd.lift(-mi - 1)), mk(bd, :^, mk(bd, :*, bd.lift(-1), α), bd.lift(mi)))
        fs = Any[t for t in cs if !(leaf_rational(t) !== nothing && isone(leaf_rational(t)))]
        push!(fs, K, mk(bd, :/, mk(bd, :^, u, q1), q1), F21)
        return mk(bd, :*, fs...)
    end
    m1 = SymExp(m.r + 1, m.ts)
    m1t = exp_term(bd, m1)
    qt = exp_term(bd, q)
    isunit(t) = (r = leaf_rational(t); r !== nothing && isone(r))
    a = n == 1 ? m1t : mk(bd, :/, m1t, bd.lift(n))
    xn = n == 1 ? bd.x : mk(bd, :^, bd.x, bd.lift(n))
    rβ = leaf_rational(β)                               # -βxⁿ, a rational β folded in
    mβxn = rβ === nothing ? mk(bd, :*, bd.lift(-1), β, xn) : isone(-Q(rβ)) ? xn : mk(bd, :*, cterm(bd, -Q(rβ)), xn)
    z = isunit(α) ? mβxn : mk(bd, :/, mβxn, α)
    F21 = hyp2f1_term(
        bd, f, exp_term(bd, SymExp(-q.r, Any[mk(bd, :*, bd.lift(-1), t) for t in q.ts])), a,
        mk(bd, :+, a, bd.lift(1)), z
    )
    fs = Any[t for t in cs if !isunit(t)]
    # α^q (1 - z)^q = (α + β xⁿ)^q needs α > 0 (or q ∈ ℤ): a positive rational, or a sign the oracle gives; else the
    # ratio (α + β xⁿ)^q/(1 - z)^q, constant on each interval, as Rubi writes it (α = -a/b after a shift: x^m/(a +
    # b x)^(3/2), sample 129, was wrong for x > 0; a^n for a < 0, samples 132, 560)
    if !isunit(α)
        if positive_like(α) || (!symbolic(q) && isinteger(q.r))
            push!(fs, mk(bd, :^, α, qt))
        else
            B = mk(bd, :+, α, rβ === nothing ? mk(bd, :*, β, xn) : isone(Q(rβ)) ? xn : mk(bd, :*, cterm(bd, Q(rβ)), xn))
            push!(fs, mk(bd, :/, mk(bd, :^, B, qt), mk(bd, :^, mk(bd, :+, bd.lift(1), mk(bd, :*, bd.lift(-1), z)), qt)))
        end
    end
    push!(fs, (!symbolic(m) && iszero(m.r)) ? bd.x : mk(bd, :/, mk(bd, :^, bd.x, m1t), m1t), F21)
    return length(fs) == 1 ? fs[1] : mk(bd, :*, fs...)
end

# a polynomial in x with coefficients free of x as Dict(power => coefficient term), else nothing
function poly_parts(bd::Builder, B, xk::String)
    out = Dict{Int, Any}()
    add!(k, t) = (out[k] = haskey(out, k) ? mk(bd, :+, out[k], t) : t)
    function walk(t, sgn)
        if safe_iscall(t) && opname(operation(t)) === :+
            return all(a -> walk(a, sgn), arguments(t))
        elseif safe_iscall(t) && opname(operation(t)) === :- && length(arguments(t)) == 2
            return walk(arguments(t)[1], sgn) && walk(arguments(t)[2], -sgn)
        elseif safe_iscall(t) && opname(operation(t)) === :- && length(arguments(t)) == 1
            return walk(arguments(t)[1], -sgn)
        end
        cs, n = Any[], 0
        for (s, e) in product_factors!(Any[], t, 1)
            if !depends_on(s, xk)
                # (a number to a power as a rational: SymbolicUtils evaluates 3^-1 and raises a DomainError)
                q = e == 1 ? nothing : leaf_rational(s)
                push!(cs, e == 1 ? s : (q !== nothing && !iszero(q)) ? cterm(bd, Q(q)^e) : mk(bd, :^, s, bd.lift(e)))
            elseif !safe_iscall(s) && string(s) == xk && e >= 1
                n += e
            else
                return false
            end
        end
        sgn == -1 && push!(cs, bd.lift(-1))
        add!(n, isempty(cs) ? bd.lift(1) : length(cs) == 1 ? cs[1] : mk(bd, :*, cs...))
        return true
    end
    return walk(B, 1) ? out : nothing
end

# ∫ c (p₀ + p₁x) B^q, B = A₀ + A₁x + A₂x² (lin = nothing: p = 1): with x₀ = A₁/(2A₂), u = x + x₀,
# α = A₀ - A₁²/(4A₂): p₁/(2A₂) B^(q+1)/(q+1) + (p₀ - p₁x₀) ∫ (α + A₂u²)^q du (Rubi 1226, 1231)
function quadratic_answer(bd::Builder, f, cs, lin, A, q::SymExp)
    z = bd.lift(0)
    A0, A1, A2 = get(A, 0, z), get(A, 1, nothing), A[2]
    x0 = A1 === nothing ? nothing : mk(bd, :/, A1, mk(bd, :*, bd.lift(2), A2))
    α = x0 === nothing ? A0 : mk(bd, :+, A0, mk(bd, :*, bd.lift(-1), A1, x0, bd.lift(1 // 2)))
    u = x0 === nothing ? bd.x : mk(bd, :+, bd.x, x0)
    bu = Builder(bd.build, bd.lift, u, bd.consts)
    p0 = lin === nothing ? bd.lift(1) : get(lin, 0, z)
    p1 = lin === nothing ? nothing : lin[1]
    c0 = (p1 === nothing || x0 === nothing) ? p0 : mk(bd, :+, p0, mk(bd, :*, bd.lift(-1), p1, x0))
    ts = Any[binomial_answer(bu, f, Any[cs; c0], SymExp(Q(0), Any[]), q, α, A2, 2)]
    if p1 !== nothing
        q1 = exp_term(bd, SymExp(q.r + 1, q.ts))
        B = mk(bd, :+, A0, (A1 === nothing ? () : (mk(bd, :*, A1, bd.x),))..., mk(bd, :*, A2, mk(bd, :^, bd.x, bd.lift(2))))
        push!(ts, mk(bd, :*, cs..., p1, mk(bd, :/, mk(bd, :^, B, q1), mk(bd, :*, bd.lift(2), A2, q1))))
    end
    return length(ts) == 1 ? ts[1] : mk(bd, :+, ts...)
end

# ∫ c sinᵖ(w) cosʳ(w), w = kx + d, p or r symbolic or not an integer (sin^(7/2) cos^(3/2), SymPy #29882), by
# u = sin w (du = k cos w dx):
#   (1/k) ∫ uᵖ (1 - u²)^((r-1)/2) du · cos^(r-1)(w)/(cos² w)^((r-1)/2)
# the last factor locally constant (1 when (r-1)/2 is an integer), as in Rubi's cos w/√(cos² w) (Rubi 350, 1371)
function try_trig_symbolic(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    r = try_sincos_symbolic(f, x; build = build, lift = lift, verify = verify)
    r === nothing || return r
    return try_trig_monomials(f, x; build = build, lift = lift, verify = verify)
end
function try_sincos_symbolic(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    p, r = SymExp(Q(0), Any[]), SymExp(Q(0), Any[])
    cs, w = Any[], nothing
    for (t, e) in product_factors!(Any[], f, 1)
        if !depends_on(t, xk)
            push!(cs, e == 1 ? t : mk(bd, :^, t, bd.lift(e)))
            continue
        end
        base, E = t, nothing
        if safe_iscall(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && !depends_on(arguments(t)[2], xk)
            base, E = arguments(t)
        end
        (safe_iscall(base) && opname(operation(base)) in (:sin, :cos) && length(arguments(base)) == 1) || return nothing
        a = arguments(base)[1]
        (w === nothing || string(w) == string(a)) || return nothing
        w = a
        s = opname(operation(base)) === :sin ? p : r
        E === nothing ? (s.r += e) : add_exp!(bd, s, E, e)
    end
    (w !== nothing && (symbolic(p) || symbolic(r) || !isinteger(p.r) || !isinteger(r.r))) || return nothing
    return sincos_answer(bd, f, cs, p, r, w, xk)
end
# ∫ c sinᵖ(w) cosʳ(w) by u = sin w (the header); when that ₂F₁ is degenerate, by v = cos w:
#   -(1/k) ∫ vʳ (1 - v²)^((p-1)/2) dv · sin^(p-1)(w)/(sin² w)^((p-1)/2)
function sincos_answer(bd::Builder, f, cs, p::SymExp, r::SymExp, w, xk::String)
    # (k, the coefficient of x in w: a rational, or a term, e + f x)
    u = radicand_element(w, xk)
    kq = (u !== nothing && isone(u.den) && degree(u.num) == 1) ? u.num.c[2] / u.den.c[1] : nothing
    kt = nothing
    if kq === nothing
        pw = poly_parts(bd, w, xk)
        (pw !== nothing && maximum(keys(pw)) == 1 && haskey(pw, 1)) || return nothing
        kt = pw[1]
    end
    for (a, b, fa, fb, sg) in ((p, r, :sin, :cos, 1), (r, p, :cos, :sin, -1))
        sa, ca = mk(bd, fa, w), mk(bd, fb, w)
        h = SymExp((b.r - 1) / 2, Any[mk(bd, :*, bd.lift(1 // 2), t) for t in b.ts])
        cs2 = Any[cs...]
        if kq !== nothing
            isone(sg * kq) || push!(cs2, cterm(bd, inv(sg * kq)))
        else
            push!(cs2, mk(bd, :/, bd.lift(sg), kt))
        end
        if symbolic(h) || !isone(denominator(h.r))
            push!(
                cs2, mk(
                    bd, :/, mk(bd, :^, ca, exp_term(bd, SymExp(b.r - 1, b.ts))),
                    mk(bd, :^, mk(bd, :^, ca, bd.lift(2)), exp_term(bd, h))
                )
            )
        end
        bu = Builder(bd.build, bd.lift, sa, bd.consts)
        G = binomial_answer(bu, f, cs2, SymExp(a.r, copy(a.ts)), h, bd.lift(1), bd.lift(-1), 2)
        G === nothing || return G
    end
    return nothing
end

# ∫ c P(x) A^p C^q, A = a + b x, C = c + d x, p and q not integers (one at least symbolic), P a polynomial (the other
# factors, with nonnegative integer exponents; xᵐ as A = x when m is not one): P in powers of A, P = Σ πₖ Aᵏ, and
#   ∫ A^(p+k) C^q dx = A^(p+k+1)/(b (p+k+1)) · C^q/(b C/(b c - a d))^q · ₂F₁(-q, p + k + 1; p + k + 2; -d A/(b c - a d))
# (Rubi's rule; the ratio C^q/(b C/(b c - a d))^q is constant on each interval). A is the factor whose p + k + 1 is never
# a nonpositive integer. Nothing otherwise.
function two_linear_answer(bd::Builder, f, cs, m::SymExp, bases, xk::String)
    nonint(q::SymExp) = symbolic(q) || !isinteger(q.r)
    linfs = Tuple{Any, Any, Any, SymExp}[]                 # (base, a, b, exponent)
    polys = Any[]                                       # (Dict, exponent k ≥ 0)
    if nonint(m)
        push!(linfs, (bd.x, bd.lift(0), bd.lift(1), m))
    elseif m.r < 0
        return nothing
    elseif m.r > 0
        push!(polys, (Dict{Int, Any}(1 => bd.lift(1)), Int(m.r)))
    end
    for (B, q) in bases
        P = poly_parts(bd, B, xk)
        P === nothing && return nothing
        if nonint(q) || (q.r < 0 && maximum(keys(P)) == 1)     # ((a - b x)^(-2) beside (a + b x)^(m - 2), sample 709)
            (maximum(keys(P)) == 1 && haskey(P, 1)) || return nothing
            push!(linfs, (B, get(P, 0, bd.lift(0)), P[1], q))
        else
            q.r >= 0 || return nothing
            push!(polys, (P, Int(q.r)))
        end
    end
    length(linfs) == 2 || return nothing
    any(l -> symbolic(l[4]), linfs) || return nothing
    z0 = bd.lift(0)
    addterm!(P, k, t) = (P[k] = haskey(P, k) ? mk(bd, :+, P[k], t) : t)
    function pmul(P1, P2)
        R = Dict{Int, Any}()
        for (i, c1) in P1, (j, c2) in P2
            addterm!(R, i + j, mk(bd, :*, c1, c2))
        end
        return R
    end
    P = Dict{Int, Any}(0 => bd.lift(1))
    for (Pk, k) in polys, _ in 1:k
        P = pmul(P, Pk)
    end
    deg = maximum(keys(P))
    # A: the factor whose exponent + k + 1 cannot be a nonpositive integer for k = 0..deg
    bad(q::SymExp) = !symbolic(q) && any(k -> isinteger(q.r + k + 1) && q.r + k + 1 <= 0, 0:deg)
    iA = bad(linfs[1][4]) ? 2 : 1
    bad(linfs[iA][4]) && return nothing
    A, a, b, p = linfs[iA]
    C, c, d, q = linfs[3 - iA]
    # P(x) with x = (A - a)/b: πₖ = Σ_j p_j b^(-j) C(j, k) (-a)^(j-k)
    πs = Dict{Int, Any}()
    for (j, pj) in P, k in 0:j
        t = mk(bd, :*, pj, cterm(bd, Q(binomial(j, k))))
        j > 0 && (t = mk(bd, :*, t, mk(bd, :^, b, bd.lift(-j))))
        j - k > 0 && (t = mk(bd, :*, t, mk(bd, :^, mk(bd, :*, bd.lift(-1), a), bd.lift(j - k))))
        addterm!(πs, k, t)
    end
    Δ = mk(bd, :+, mk(bd, :*, b, c), mk(bd, :*, bd.lift(-1), a, d))         # b c - a d
    qt = exp_term(bd, q)
    mq = exp_term(bd, SymExp(-q.r, Any[mk(bd, :*, bd.lift(-1), t) for t in q.ts]))
    ratio = mk(bd, :/, mk(bd, :^, C, qt), mk(bd, :^, mk(bd, :/, mk(bd, :*, b, C), Δ), qt))
    zarg = mk(bd, :/, mk(bd, :*, bd.lift(-1), d, A), Δ)
    terms = Any[]
    for k in sort(collect(keys(πs)))
        e1 = exp_term(bd, SymExp(p.r + k + 1, p.ts))
        e2 = exp_term(bd, SymExp(p.r + k + 2, p.ts))
        F21 = hyp2f1_term(bd, f, mq, e1, e2, zarg)
        push!(terms, mk(bd, :*, πs[k], mk(bd, :/, mk(bd, :^, A, e1), mk(bd, :*, b, e1)), F21))
    end
    S = length(terms) == 1 ? terms[1] : mk(bd, :+, terms...)
    fs = Any[t for t in cs if !(leaf_rational(t) !== nothing && isone(leaf_rational(t)))]
    push!(fs, ratio, S)
    return mk(bd, :*, fs...)
end

function poly_binomial_answer(bd::Builder, f, cs, m::SymExp, bases, xk::String)
    nonint(q::SymExp) = symbolic(q) || !isinteger(q.r)
    others = [(B, q) for (B, q) in bases if nonint(q) || q.r < 0]
    length(others) == 1 || return nothing
    B, q = others[1]
    parts = binomial_parts(bd, B, xk)
    parts === nothing && return nothing
    (symbolic(q) || symbolic(m)) || return nothing
    P = Dict{Int, Any}(0 => bd.lift(1))
    for (Bp, qp) in bases
        (Bp, qp) === (B, q) && continue
        Pp = poly_parts(bd, Bp, xk)
        Pp === nothing && return nothing
        for _ in 1:Int(qp.r)
            R = Dict{Int, Any}()
            for (i, c1) in P, (j, c2) in Pp
                t = mk(bd, :*, c1, c2)
                R[i + j] = haskey(R, i + j) ? mk(bd, :+, R[i + j], t) : t
            end
            P = R
        end
    end
    length(P) >= 2 || return nothing                    # (one monomial: the binomial branch had it)
    terms = Any[]
    for j in sort(collect(keys(P)))
        mj = SymExp(m.r + j, copy(m.ts))
        t = binomial_answer(bd, f, Any[cs..., P[j]], mj, q, parts...)
        t === nothing && return nothing
        push!(terms, t)
    end
    return mk(bd, :+, terms...)
end

# the bases of f's factors simplified for the steps above: equal bases (numerically: 1 - a²x², 1 + -1 (a x)²) merged;
# a linear L = α + β x and a quadratic B = A₀ + A₂ x² with B(-α/β) = 0 (B = L L̄, L̄ = A₀/α + (A₂/β) x):
#   L^e B^r = L̄^(-e) B^(r+e) for an integer e < 0 and r not an integer ((1 - a²x²)^(p + 1/2)/(1 + a x) from step XL's
#   e^(-atanh(a x)), samples 2835, 2836; x² (d² - e²x²)^p/(d + e x)⁴, sample 893),
#   L^p B^r = L^(p+r) L̄^r for an integer r and p not one ((a + b x)^m/(a² - b²x²)², sample 709)
function merge_conjugate_bases(bd::Builder, bases, xk::String)
    out = Tuple{Any, SymExp}[(B, SymExp(q.r, copy(q.ts))) for (B, q) in bases]
    length(out) >= 2 || return out
    ev = numeric_evaluator(xk, (B for (B, _) in out)...)
    val(t, x0) = try
        ev(t, x0)
    catch
        NaN
    end
    same(B1, B2) = all(x0 -> isapprox(val(B1, x0), val(B2, x0); rtol = 1.0e-12), (0.37, 1.21, 2.9))
    addto!(q::SymExp, r::SymExp) = (q.r += r.r; append!(q.ts, r.ts); q)
    i = 1
    while i <= length(out)                              # equal bases
        j = findfirst(k -> k > i && same(out[i][1], out[k][1]), eachindex(out))
        if j === nothing
            i += 1
        else
            addto!(out[i][2], out[j][2]); deleteat!(out, j)
        end
    end
    nonint(q::SymExp) = symbolic(q) || !isinteger(q.r)
    for _ in 1:2
        lin = findfirst(((B, q),) -> (P = poly_parts(bd, B, xk); P !== nothing && maximum(keys(P)) == 1 && haskey(P, 0)), out)
        quad = findfirst(((B, q),) -> (P = poly_parts(bd, B, xk); P !== nothing && sort(collect(keys(P))) == [0, 2]), out)
        (lin === nothing || quad === nothing) && break
        L, e = out[lin]
        B, r = out[quad]
        PL, PB = poly_parts(bd, L, xk), poly_parts(bd, B, xk)
        α, β, A0, A2 = PL[0], PL[1], PB[0], PB[2]
        ev2 = numeric_evaluator(xk, α, β, A0, A2)
        cond = try
            abs(ev2(A2, 0.5) * ev2(α, 0.5)^2 + ev2(β, 0.5)^2 * ev2(A0, 0.5))
        catch
            Inf
        end
        cond <= 1.0e-10 * max(
            1, abs(
                try
                    ev2(A0, 0.5) * ev2(β, 0.5)^2
                catch
                    1.0
                end
            )
        ) || break
        Lb = mk(bd, :+, mk(bd, :/, A0, α), mk(bd, :*, mk(bd, :/, A2, β), bd.x))
        if !symbolic(e) && isinteger(e.r) && e.r < 0 && nonint(r)
            k = Int(-e.r)
            out[quad] = (B, SymExp(r.r - k, copy(r.ts)))
            out[lin] = (Lb, SymExp(Q(k), Any[]))
        elseif !symbolic(r) && isinteger(r.r) && nonint(e)
            k = Int(r.r)
            out[lin] = (L, SymExp(e.r + k, copy(e.ts)))
            out[quad] = (Lb, SymExp(Q(k), Any[]))
        else
            break
        end
    end
    return filter(((B, q),) -> symbolic(q) || !iszero(q.r), out)
end

# step HS, other trigonometric factors of one argument w as sinᵖ cosʳ monomials (Rubi 4.x with symbolic exponents):
#  * tan, cot, sec, csc to any power: (1, -1), (-1, 1), (0, -1), (-1, 0) in (p, r);
#  * a power of a product (d sin w)^m, (b cos^m w)^n, (b tan⁴ w)^p: its trigonometric part, times the ratio of the
#    factor to that monomial, constant on each interval between zeros of sin w and cos w (as (c x)^m above);
#  * a sum of such monomials (A + B cos w + C cos² w, (a + b sin w)², a sin w + b tan w) to a nonnegative integer
#    power: expanded.
# Then term by term: sincos_answer for a term with a symbolic or fractional exponent, risch_integrate for the others
# (samples 1303, 1305, 1307, 1388, 1541, 1617, 1745, 1746, 1892, 1919, 1952, 2082, ...). Nothing otherwise.
const TM_INC = Dict(:sin => (1, 0), :cos => (0, 1), :tan => (1, -1), :cot => (-1, 1), :sec => (0, -1), :csc => (-1, 0))
function try_trig_monomials(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    w = nothing
    trigw(t) = safe_iscall(t) && opname(operation(t)) in keys(TM_INC) && length(arguments(t)) == 1 &&
        depends_on(arguments(t)[1], xk) && (w === nothing ? (w = arguments(t)[1]; true) : string(arguments(t)[1]) == string(w))
    sx(q::SymExp) = SymExp(q.r, copy(q.ts))
    scale(q::SymExp, E) = (
        r = leaf_rational(E); r !== nothing ? SymExp(q.r * Q(r), Any[mk(bd, :*, cterm(bd, Q(r)), t) for t in q.ts]) :
            SymExp(Q(0), Any[iszero(q.r) ? nothing : mk(bd, :*, cterm(bd, q.r), E), (mk(bd, :*, t, E) for t in q.ts)...])
    )
    clean(q::SymExp) = SymExp(q.r, Any[t for t in q.ts if t !== nothing])
    addq(a::SymExp, b::SymExp) = SymExp(a.r + b.r, Any[a.ts..., b.ts...])
    # a monomial c·sinᵖ cosʳ (exponents integer-valued in a product of factors): (c, p, r) or nothing
    function mono(t)
        c, p, r = Any[], SymExp(Q(0), Any[]), SymExp(Q(0), Any[])
        for (u, e) in product_factors!(Any[], t, 1)
            if !depends_on(u, xk)
                push!(c, e == 1 ? u : mk(bd, :^, u, bd.lift(e)))
                continue
            end
            base, E = u, nothing
            if safe_iscall(u) && opname(operation(u)) === :^ && length(arguments(u)) == 2 && !depends_on(arguments(u)[2], xk)
                base, E = arguments(u)
            end
            trigw(base) || return nothing
            ip, ir = TM_INC[opname(operation(base))]
            Ee = E === nothing ? bd.lift(e) : (e == 1 ? E : mk(bd, :*, bd.lift(e), E))
            p = addq(p, clean(scale(SymExp(Q(ip), Any[]), Ee)))
            r = addq(r, clean(scale(SymExp(Q(ir), Any[]), Ee)))
        end
        return (isempty(c) ? bd.lift(1) : length(c) == 1 ? c[1] : mk(bd, :*, c...), p, r)
    end
    sincos(p::SymExp, r::SymExp) = mk(bd, :*, mk(bd, :^, mk(bd, :sin, w), exp_term(bd, p)), mk(bd, :^, mk(bd, :cos, w), exp_term(bd, r)))
    terms = Any[(bd.lift(1), SymExp(Q(0), Any[]), SymExp(Q(0), Any[]))]   # (c, p, r)
    ratios = Any[]
    mulby(ms) = (terms = Any[(mk(bd, :*, c1, c2), addq(p1, p2), addq(r1, r2)) for (c1, p1, r1) in terms for (c2, p2, r2) in ms])
    for (t, e) in product_factors!(Any[], f, 1)
        if !depends_on(t, xk)
            mulby(Any[(e == 1 ? t : mk(bd, :^, t, bd.lift(e)), SymExp(Q(0), Any[]), SymExp(Q(0), Any[]))])
            continue
        end
        base, E = t, nothing
        if safe_iscall(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && !depends_on(arguments(t)[2], xk)
            base, E = arguments(t)
        end
        issum = safe_iscall(base) && opname(operation(base)) in (:+, :-)
        if issum
            (E === nothing && e >= 1) || (E !== nothing && (r = leaf_rational(E); r !== nothing && isinteger(r) && r * e >= 1)) || return nothing
            k = E === nothing ? e : Int(leaf_rational(E) * e)
            args = opname(operation(base)) === :+ ? arguments(base) :
                length(arguments(base)) == 2 ? Any[arguments(base)[1], mk(bd, :*, bd.lift(-1), arguments(base)[2])] : nothing
            args === nothing && return nothing
            ms = Any[]
            for a in args
                m = mono(a)
                m === nothing && return nothing
                push!(ms, m)
            end
            for _ in 1:k
                mulby(ms)
            end
            continue
        end
        m = mono(base)
        m === nothing && return nothing
        c, p, r = m
        if E === nothing
            mulby(Any[(e == 1 ? c : mk(bd, :^, c, bd.lift(e)), scale(p, bd.lift(e)) |> clean, scale(r, bd.lift(e)) |> clean)])
        else
            Ee = e == 1 ? E : mk(bd, :*, bd.lift(e), E)
            pE, rE = clean(scale(p, Ee)), clean(scale(r, Ee))
            # (the factor over its monomial: locally constant)
            simple = (leaf_rational(c) !== nothing && isone(leaf_rational(c))) && safe_iscall(base) &&
                opname(operation(base)) in (:sin, :cos)
            simple || push!(ratios, mk(bd, :/, e == 1 ? t : mk(bd, :^, t, bd.lift(e)), sincos(pE, rE)))
            mulby(Any[(bd.lift(1), pE, rE)])
        end
    end
    w === nothing && return nothing
    any(((_, p, r),) -> symbolic(p) || symbolic(r) || !isinteger(p.r) || !isinteger(r.r), terms) || return nothing
    length(terms) <= 12 || return nothing
    Gs = Any[]
    for (c, p, r) in terms
        if symbolic(p) || symbolic(r) || !isinteger(p.r) || !isinteger(r.r)
            G = sincos_answer(bd, f, Any[c], p, r, w, xk)
        else
            G = try
                risch_integrate(mk(bd, :*, c, sincos(p, r)), x; build = build, lift = lift, verify = verify)
            catch err
                (err isa NotElementary || err isa RischNotImplemented) || rethrow()
                nothing
            end
            G isa IntegralWithRootSums && (G = nothing)
        end
        G === nothing && return nothing
        push!(Gs, G)
    end
    G = length(Gs) == 1 ? Gs[1] : mk(bd, :+, Gs...)
    return isempty(ratios) ? G : mk(bd, :*, ratios..., G)
end
