# ---------------------------------------------------------------------------
# Step 10a: radicals of one linear-fractional radicand, by substitution
#
# All radicals u^(p/q) (sqrt, cbrt, ^ with a non-integer rational exponent) must share one
# radicand u = (a x + b)/(c x + d) ∈ ℚ(x) with ad - bc ≠ 0. With n = lcm of the q's and
# t = u^(1/n):  x = φ(t) = (b - d tⁿ)/(c tⁿ - a),  u^(p/q) = t^(pn/q),  dx = φ'(t) dt.
# The integrand is parsed straight into a tower over ℚ(t) (parse hook `T.subst`), multiplied
# by φ'(t), integrated and verified exactly there; the answer is printed with the base
# variable t written as the term u^(1/n) (sqrt(u) for n = 2), i.e. as a function of x.
# Anything else with radicals (several radicands, radicands of degree ≥ 2, nested radicals)
# raises RischNotImplemented. Principal roots: answers are valid where u > 0.
# ---------------------------------------------------------------------------

# (exponent, radicand term) when t is u^e with e ∈ ℚ \ ℤ (sqrt, cbrt, ^), else nothing
function radical_parts(t)
    safe_iscall(t) || return nothing
    args = arguments(t)
    isempty(args) && return nothing
    n = opname(operation(t))
    n === :sqrt && length(args) == 1 && return (Q(1) // 2, args[1])
    n === :cbrt && length(args) == 1 && return (Q(1) // 3, args[1])
    if n === :^ && length(args) == 2 && !is_e_const(args[1])
        e = leaf_rational(args[2])
        (e !== nothing && !isone(denominator(e))) && return (Q(e), args[1])
    end
    return nothing
end

# a radical of this radicand is an opaque constant (a `:sym` generator): free of x, with a parameter (√(2h)),
# a negative rational (√-1 for I, Rubi 492: the answer is an identity in the symbol, so holds for √-1 = i),
# or any constant radical inside step PR for rational radicands (√7, √(7/2): `OPAQUE_CONST_RADICALS`), or a
# transcendental constant (√π, √(1 + ℯ): SymPy #27374, a polynomial in z with √π in its coefficients was refused)
opaque_radical(u, xk::String) = !has_x(u, xk) && (OPAQUE_CONST_RADICALS[] || has_param(u, xk) || negative_constant(u) || has_pi_e(u))
has_pi_e(t) = safe_iscall(t) && !isempty(arguments(t)) ? any(has_pi_e, arguments(t)) : (is_e_const(t) || string(t) in ("pi", "π"))
function negative_constant(u)
    r = leaf_rational(u)
    r === nothing && safe_iscall(u) && opname(operation(u)) === :- && length(arguments(u)) == 1 &&
        (r = leaf_rational(arguments(u)[1]); r = r === nothing ? nothing : -r)
    return r !== nothing && r < 0
end

# all radicals of f: [(exponent, radicand term)]
function collect_radicals(f, xk::String, out = Tuple{Q, Any}[])
    rp = radical_parts(f)
    # a radical of a parameter constant (√(2h)) is an opaque constant (`parse_tower`), not a radical of x
    rp !== nothing && opaque_radical(rp[2], xk) && return out
    rp === nothing || push!(out, rp)
    if safe_iscall(f)
        for a in arguments(f)
            collect_radicals(a, xk, out)
        end
    end
    return out
end

# the radicand as an element of ℚ(x), or nothing
function radicand_element(u, xk::String)
    T, el = try
        build_tower(u, xk)
    catch e
        (e isa RischNotImplemented || e isa RischError) && return nothing
        rethrow()
    end
    return (isempty(T.levels) && ctype(T) === Q) ? el : nothing
end

# step KR: a radical whose radicand is written with x but is constant (√(sin²x + cos²x), the speed of a circle in
# a line integral): the radicand is replaced by its value in the constant field, √1 = 1. Only radicands with a
# transcendental function are tried (a rational radicand is not constant in disguise). Nothing when there is none.
function constant_radicands(f, x, xk::String, build, lift)
    @nospecialize f x
    transc(t) = safe_iscall(t) && !isempty(arguments(t)) &&
        (
        opname(operation(t)) in (:sin, :cos, :tan, :cot, :sec, :csc, :sinh, :cosh, :tanh, :coth, :sech, :csch, :exp, :log) ||
            any(transc, arguments(t))
    )
    any(((_, u),) -> has_x(u, xk) && transc(u), collect_radicals(f, xk)) || return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    changed = false
    function rw(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        rp = radical_parts(t)
        if rp !== nothing && has_x(rp[2], xk) && transc(rp[2])
            T, el = try
                build_tower(rp[2], xk)
            catch e
                (e isa RischNotImplemented || e isa RischError || e isa NeedComplex) || rethrow()
                (nothing, nothing)
            end
            if T !== nothing && levelof(T, el) == 0 && degree(el.num) <= 0 && degree(el.den) == 0
                c = cterm(Builder(bd.build, bd.lift, bd.x, T.consts), el.num.c[1] / el.den.c[1])
                changed = true
                return rp[1] == Q(1) // 2 ? mk(bd, :sqrt, c) : mk(bd, :^, c, bd.lift(rp[1]))
            end
        end
        return term_rebuild(bd, t, Any[rw(a) for a in arguments(t)])
    end
    g = rw(f)
    return changed ? g : nothing
end

# step RK: a radical (c V)^e whose radicand has a factor c free of x with a parameter in every summand
# ((a + a sin x)^(3/2), √(d + c²d x²), (e cos x)^(7/2)) is c^e V^e for c > 0, and (-c)^e (-V)^e for c < 0, the
# sign of c proven (a rational, or the caller's facts, step SO). c^e is then a constant (step IT) and V has
# rational coefficients again, for steps PW, MR and the radicals of x. A sign that is not proven is not taken
# from the parameter values (the answer would hold for those signs only): a radical that is a factor of f, to
# the power k, is V^e there instead (c^e V^e for step RQ), and the answer is multiplied by K = ((c V)^e/V^e)^k, constant on
# every interval of x where neither radicand crosses a branch cut (K = c^e for c > 0, so the answer holds for
# all generic signs of the parameters). With `undecided`, only those factors are rewritten (step RQ). Returns (g, K), K nothing when it is 1, or nothing when no radical has
# such a factor or a sign is undecided inside a sum. Tried when the integrand is refused for a radical of a
# non-rational radicand.
function split_radicand_content(f, x, xk::String, build, lift; undecided::Bool = false)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    function summands(u, sg, out)
        if safe_iscall(u) && opname(operation(u)) === :+
            foreach(a -> summands(a, sg, out), arguments(u))
        elseif safe_iscall(u) && opname(operation(u)) === :- && length(arguments(u)) == 2
            summands(arguments(u)[1], sg, out); summands(arguments(u)[2], -sg, out)
        elseif safe_iscall(u) && opname(operation(u)) === :- && length(arguments(u)) == 1
            summands(arguments(u)[1], -sg, out)
        else
            push!(out, (u, sg))
        end
        return out
    end
    prod_term(ts) = isempty(ts) ? bd.lift(1) : length(ts) == 1 ? ts[1] : mk(bd, :*, ts...)
    pw(t, k) = k == 1 ? t : mk(bd, :^, t, bd.lift(k))
    # (|c|, ±V) for the radicand u, or nothing
    function split(u)
        ss = summands(u, 1, Tuple{Any, Int}[])
        fss = [product_factors!(Any[], s, 1) for (s, _) in ss]
        common = nothing                                # factor string ↦ (factor, least exponent)
        for fs in fss
            here = Dict{String, Tuple{Any, Int}}()
            for (t, k) in fs
                (k > 0 && !has_x(t, xk) && (has_param(t, xk) || has_pi_e(t))) || continue
                s = string(t)
                here[s] = (t, get(here, s, (t, 0))[2] + k)
            end
            common = common === nothing ? here :
                Dict(s => (t, min(k, here[s][2])) for (s, (t, k)) in common if haskey(here, s))
            isempty(common) && return nothing
        end
        (common === nothing || isempty(common)) && return nothing
        c = prod_term(Any[pw(t, k) for (t, k) in values(common)])
        vs = Any[]
        for ((_, sg), fs) in zip(ss, fss)
            left = Dict(s => k for (s, (_, k)) in common)
            rest = Any[]
            for (t, k) in fs
                s = string(t)
                if haskey(left, s) && k > 0
                    m = min(k, left[s]); left[s] -= m; k -= m
                end
                k == 0 || push!(rest, pw(t, k))
            end
            v = prod_term(rest)
            push!(vs, sg == 1 ? v : mk(bd, :*, bd.lift(-1), v))
        end
        V = length(vs) == 1 ? vs[1] : mk(bd, :+, vs...)
        T, el = try
            build_tower(c, xk)
        catch e
            (e isa RischNotImplemented || e isa RischError) || rethrow()
            return nothing
        end
        return (collect(values(common)), V, const_sign(c), c)
    end
    function const_sign(c)
        # (no parameter, π or ℯ only: its value decides, √(π/x) = √π/√x)
        if !has_param(c, xk)
            v = try
                numeric_evaluator(xk, c)(c, 0.5)
            catch
                NaN
            end
            (isfinite(v) && abs(imag(v)) <= 1.0e-12 * abs(v) && !iszero(real(v))) && return Int(sign(real(v)))
        end
        T, el = try
            build_tower(c, xk)
        catch e
            (e isa RischNotImplemented || e isa RischError) || rethrow()
            return nothing
        end
        (isempty(T.levels) && degree(el.num) <= 0 && degree(el.den) == 0) || return nothing
        r = el.num.c[1] / el.den.c[1]
        q = crational(r)
        q === nothing || return Int(sign(q))
        return oracle_sign(r, T.consts)
    end
    rad(b, e) = e == Q(1) // 2 ? mk(bd, :sqrt, b) : mk(bd, :^, b, bd.lift(e))
    changed = false
    # a radical split by a proven sign: c^e V^e (or (-c)^e (-V)^e), else nothing
    function proven(t)
        rp = radical_parts(t)
        (rp !== nothing && has_x(rp[2], xk)) || return nothing
        cv = split(rp[2])
        (cv === nothing || cv[3] === nothing) && return nothing
        e = rp[1]
        cfs, V = cv[3] == 1 ? (cv[1], cv[2]) : (Any[(mk(bd, :*, bd.lift(-1), cv[4]), 1)], mk(bd, :*, bd.lift(-1), cv[2]))
        # (tᵏ)^e = t^(k e) for an integer k e and t > 0: √(a²) = a, not a factor a/√(a²) in the answer
        cs = Any[(isinteger(k * e) && const_sign(t) == 1) ? pw(t, Int(k * e)) : rad(pw(t, k), e) for (t, k) in cfs]
        return mk(bd, :*, cs..., rad(V, e))
    end
    function rw(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        r = proven(t)
        r === nothing || (changed = true; return r)
        return term_rebuild(bd, t, Any[rw(a) for a in arguments(t)])
    end
    Ks = Any[]
    gs = Any[]
    for (t, k) in product_factors!(Any[], f, 1)
        rp = radical_parts(t)
        cv = (rp === nothing || !has_x(rp[2], xk)) ? nothing : split(rp[2])
        if cv !== nothing && cv[3] === nothing
            # the sign of c undecided: V^e here, the ratio (c V)^e/V^e into the answer's factor K
            changed = true
            r = rad(cv[2], rp[1])
            if undecided
                # (step RQ: c^e kept, a constant of the field as it would be for c > 0, so that the steps after
                # take the integrand as they do with a proven sign; K = (c V)^e/(c^e V^e) is 1 for c > 0. A factor of
                # its own, as step IT takes it out: inside (c^e V^e)^k, sec² x/(a + a sin x)^(3/2) took the
                # tan(x/4) route, with √(-225/2048) in the answer)
                ce = rad(cv[4], rp[1])
                push!(gs, pw(ce, k))
                push!(Ks, pw(mk(bd, :/, t, mk(bd, :*, ce, r)), k))
            else
                push!(Ks, pw(mk(bd, :/, t, r), k))
            end
            push!(gs, pw(r, k))
        else
            push!(gs, pw(undecided ? t : rw(t), k))
        end
    end
    (changed && !(undecided && isempty(Ks))) || return nothing
    g = length(gs) == 1 ? gs[1] : mk(bd, :*, gs...)
    K = isempty(Ks) ? nothing : length(Ks) == 1 ? Ks[1] : mk(bd, :*, Ks...)
    return (g, K)
end

# K F, for step RK's factor K (constant on intervals) of an answer F, or F when K is nothing
function scale_answer(bd::Builder, K, F)
    K === nothing && return F
    F isa IntegralWithRootSums || return mk(bd, :*, K, F)
    return IntegralWithRootSums(mk(bd, :*, K, F.elementary), Any[ScaledRootSum(K, rs) for rs in F.rootsums], F.var)
end

# step RX: a radical factor (Σ cᵢ x^(sᵢ))^e of f, some sᵢ symbolic (with a parameter), one rational sⱼ = r: the
# power x^r taken out, K x^(r e) (Σ cᵢ x^(sᵢ - r))^e with K = (Σ cᵢ x^(sᵢ))^e/(x^(r e) (Σ cᵢ x^(sᵢ - r))^e) constant
# on intervals of x; √(a/x² + b xⁿ) = K √(a + b x^(n + 2))/x (sample 655: the radicand is not rational in x, and
# step RK's split takes only factors free of x). Returns (g, K), or nothing
function split_radicand_xpower(f, x, xk::String, build, lift)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    isx(t) = !safe_iscall(t) && string(t) == xk
    pw(t, k) = k == 1 ? t : mk(bd, :^, t, bd.lift(k))
    prod_term(ts) = isempty(ts) ? bd.lift(1) : length(ts) == 1 ? ts[1] : mk(bd, :*, ts...)
    function summands(u, sg, out)
        if safe_iscall(u) && opname(operation(u)) === :+
            foreach(a -> summands(a, sg, out), arguments(u))
        elseif safe_iscall(u) && opname(operation(u)) === :- && length(arguments(u)) == 2
            summands(arguments(u)[1], sg, out); summands(arguments(u)[2], -sg, out)
        elseif safe_iscall(u) && opname(operation(u)) === :- && length(arguments(u)) == 1
            summands(arguments(u)[1], -sg, out)
        else
            push!(out, (u, sg))
        end
        return out
    end
    # a summand as (its factors free of x, r, L): c x^(r + L), L nothing or a symbolic exponent; nothing if not so
    function monomial(u)
        cs, r, L = Any[], Q(0), nothing
        for (t, k) in product_factors!(Any[], u, 1)
            if isx(t)
                r += k
            elseif !has_x(t, xk)
                push!(cs, pw(t, k))
            elseif safe_iscall(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && isx(arguments(t)[1]) &&
                    !has_x(arguments(t)[2], xk)
                q = leaf_rational(arguments(t)[2])
                if q !== nothing
                    r += k * Q(q)
                elseif L === nothing && has_param(arguments(t)[2], xk)
                    L = k == 1 ? arguments(t)[2] : mk(bd, :*, bd.lift(k), arguments(t)[2])
                else
                    return nothing
                end
            else
                return nothing
            end
        end
        return (cs, r, L)
    end
    rad(b, e) = e == Q(1) // 2 ? mk(bd, :sqrt, b) : mk(bd, :^, b, bd.lift(e))
    gs, Ks = Any[], Any[]
    for (t, k) in product_factors!(Any[], f, 1)
        rp = radical_parts(t)
        if rp !== nothing && has_x(rp[2], xk)
            e, V = rp
            ms = Any[]
            for (u, sg) in summands(V, 1, Tuple{Any, Int}[])
                m = monomial(u)
                m === nothing && (ms = nothing; break)
                push!(ms, (m, sg))
            end
            if ms !== nothing && length(ms) >= 2 && any(m -> m[1][3] !== nothing, ms) &&
                    (j = findfirst(m -> m[1][3] === nothing, ms)) !== nothing && !iszero(ms[j][1][2])
                r = ms[j][1][2]
                vs = Any[]
                for ((cs, ri, L), sg) in ms
                    d = ri - r
                    xe = L === nothing ? (iszero(d) ? nothing : d) : iszero(d) ? L : mk(bd, :+, L, bd.lift(d))
                    fs = copy(cs)
                    xe === nothing || push!(
                        fs, xe isa Q ? (isone(denominator(xe)) ? pw(x, Int(xe)) : mk(bd, :^, x, bd.lift(xe))) :
                            mk(bd, :^, x, xe)
                    )
                    v = prod_term(fs)
                    push!(vs, sg == 1 ? v : mk(bd, :*, bd.lift(-1), v))
                end
                W = rad(mk(bd, :+, vs...), e)
                re = r * e
                xr = isone(denominator(re)) ? pw(x, Int(re)) : mk(bd, :^, x, bd.lift(re))
                new = mk(bd, :*, xr, W)
                push!(gs, pw(new, k))
                push!(Ks, pw(mk(bd, :/, t, new), k))
                continue
            end
        end
        push!(gs, pw(t, k))
    end
    isempty(Ks) && return nothing
    return (prod_term(gs), prod_term(Ks))
end

# t locally constant in x: a product of powers uᵢ^(eᵢ) (radicals of rational uᵢ, and factors free of x) whose
# logarithmic derivative Σ eᵢ uᵢ′/uᵢ is 0, the quotients σ = (c V)^e/V^e, √L₁ √L₂/√(L₁ L₂) of steps RK, LL, RM: ±1 or a
# root of unity on each interval, so a constant for ∫ (∫ σ g = σ ∫ g)
function locally_constant(t, xk::String, bd::Builder)
    @nospecialize t
    (has_leaf(t, xk) && !isempty(collect_radicals(t, xk))) || return false
    E = Dict{String, Tuple{Any, Q}}()
    for (s, k) in product_factors!(Any[], t, 1)
        has_leaf(s, xk) || continue
        rp = radical_parts(s)
        u, e = rp === nothing ? (s, Q(1)) : (rp[2], rp[1])
        isempty(collect_radicals(u, xk)) || return false
        key = string(u)
        E[key] = (u, get(E, key, (u, Q(0)))[2] + e * k)
    end
    es = Q[e for (_, e) in values(E) if !iszero(e)]
    length(es) >= 2 || return false
    N = lcm([Int(denominator(e)) for e in es])
    ps = Any[(m = Int(N * e); m == 1 ? u : mk(bd, :^, u, bd.lift(m))) for (u, e) in values(E) if !iszero(e)]
    T, el = try
        build_tower(length(ps) == 1 ? ps[1] : mk(bd, :*, ps...), xk)
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        return false
    end
    return isempty(T.levels) && !iszero(el) && degree(el.num) <= 0 && degree(el.den) <= 0
end

# step MN: f = h ∏ (cⱼ Mⱼ)^(eⱼ), radicals of monomials Mⱼ in the six trigonometric (or hyperbolic) functions of one
# argument L, cⱼ free of x, h free of radicals, two or more such radicals (one alone is step RK's): the product is
# σ ∏ cⱼ^(eⱼ) sᴾ cᵠ (s, c = sin L, cos L, or sinh L, cosh L), written tanᴾ c^(P+Q) when P, Q ∉ ℤ and P + Q ∈ ℤ (the
# elementary case of sᴾ cᵠ, Chebyshev's: cos^(1/3)/sin^(1/3) = cot^(1/3), (c sin x)^(3/2)/(d cos x)^(15/2) =
# c^(3/2)/d^(15/2) tan^(3/2) sec⁶ x). Radicals of one radicand cancel: cos^(7/2) (A + B cos x)/(b cos x)^(5/2) =
# σ b^(-5/2) cos x (A + B cos x). σ = (the radicals)/(their rewriting) has σ^q = 1 and is constant on each interval
# where f is continuous, so σ ∫ g is ∫ f there. (g, σ), or nothing.
const MN_TRIG = Dict(:sin => (1, 0), :cos => (0, 1), :tan => (1, -1), :cot => (-1, 1), :sec => (0, -1), :csc => (-1, 0))
const MN_HYP = Dict(:sinh => (1, 0), :cosh => (0, 1), :tanh => (1, -1), :coth => (-1, 1), :sech => (0, -1), :csch => (-1, 0))
function merge_monomial_radicals(f, x, xk::String, build, lift)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    pw(t, k) = k == 1 ? t : mk(bd, :^, t, bd.lift(k))
    hs, orig, consts = Any[], Any[], Any[]
    L, hyp = nothing, false
    P, Qe = Q(0), Q(0)
    nrad, hasc = 0, false
    for (t, e) in product_factors!(Any[], f, 1)
        rp = radical_parts(t)
        if rp === nothing || !has_x(rp[2], xk)
            isempty(collect_radicals(t, xk)) || return nothing
            push!(hs, (t, e))
            continue
        end
        E = e * rp[1]
        a, b = 0, 0
        craw = Tuple{Any, Int}[]                         # (built once the radicand is known to be a monomial)
        for (u, k) in product_factors!(Any[], rp[2], 1)
            if !has_x(u, xk)
                push!(craw, (u, k))
                continue
            end
            (safe_iscall(u) && length(arguments(u)) == 1) || return nothing
            n = opname(operation(u))
            fam = haskey(MN_TRIG, n) ? false : haskey(MN_HYP, n) ? true : return nothing
            Lu = arguments(u)[1]
            if L === nothing
                L, hyp = Lu, fam
            elseif hyp != fam || string(Lu) != string(L)
                return nothing
            end
            (da, db) = (fam ? MN_HYP : MN_TRIG)[n]
            a += k * da; b += k * db
        end
        (a == 0 && b == 0) && return nothing
        nrad += 1
        push!(orig, pw(t, e))
        # (a number's power folded: SymbolicUtils' exact ^ refuses 2^-1)
        cs = Any[(r = leaf_rational(u); r === nothing ? pw(u, k) : cterm(bd, Q(r)^k)) for (u, k) in craw]
        if !isempty(cs)
            hasc = true
            c = length(cs) == 1 ? cs[1] : mk(bd, :*, cs...)
            push!(consts, E == Q(1) // 2 ? mk(bd, :sqrt, c) : mk(bd, :^, c, bd.lift(E)))
        end
        P += a * E; Qe += b * E
    end
    (L === nothing || nrad < 2) && return nothing
    sn, cn, tn = hyp ? (:sinh, :cosh, :tanh) : (:sin, :cos, :tan)
    fp(n, p) = iszero(p) ? nothing : isone(p) ? mk(bd, n, L) :
        isinteger(p) ? mk(bd, :^, mk(bd, n, L), bd.lift(Int(p))) :
        p == Q(1) // 2 ? mk(bd, :sqrt, mk(bd, n, L)) : mk(bd, :^, mk(bd, n, L), bd.lift(p))
    new = (!isinteger(P) && !isinteger(Qe) && isinteger(P + Qe)) ? Any[fp(tn, P), fp(cn, P + Qe)] :
        Any[fp(sn, P), fp(cn, Qe)]
    filter!(!isnothing, new)
    # a single radical, as it came, with no constant to take out: nothing to do
    (nrad == 1 && !hasc && length(new) == 1 && string(new[1]) == string(orig[1])) && return nothing
    g = Any[Any[(r = leaf_rational(t); r === nothing ? pw(t, e) : cterm(bd, Q(r)^e)) for (t, e) in hs]..., consts..., new...]
    gt = isempty(g) ? bd.lift(1) : length(g) == 1 ? g[1] : mk(bd, :*, g...)
    den = Any[consts..., new...]
    σ = mk(
        bd, :/, length(orig) == 1 ? orig[1] : mk(bd, :*, orig...),
        isempty(den) ? bd.lift(1) : length(den) == 1 ? den[1] : mk(bd, :*, den...)
    )
    return (gt, σ)
end

# step RM: f = h ∏ uᵢ^(kᵢ/2), square roots of two or more radicands with a trigonometric or hyperbolic function, h free
# of radicals: the radicals of odd kᵢ merged into one, ∏ uᵢ^(kᵢ/2) = σ ∏ uᵢ^((kᵢ-1)/2) √(∏ uᵢ), σ = ∏ √uᵢ/√(∏ uᵢ).
# σ = ±1 is constant on each interval, so σ ∫ g is ∫ f there. (g, σ), or nothing. (a + a sec x)^(5/2)/cos(x)^(5/2):
# √((a + a sec x) cos x) = √(a + a cos x) to step HT; (a + a sin x)^(3/2) (c - c sin x)^(7/2): √(ac cos² x)
const RM_FUNCS = (:sin, :cos, :tan, :cot, :sec, :csc, :sinh, :cosh, :tanh, :coth, :sech, :csch)
function merge_square_roots(f, x, xk::String, build, lift)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    pw(t, k) = k == 1 ? t : mk(bd, :^, t, bd.lift(k))
    hs = Any[]
    rads = Dict{String, Tuple{Any, Q}}()                  # radicand string ↦ (radicand, total exponent)
    for (t, e) in product_factors!(Any[], f, 1)
        rp = radical_parts(t)
        if rp !== nothing && has_x(rp[2], xk)
            denominator(rp[1]) == 2 || return nothing
            k = string(rp[2])
            rads[k] = (rp[2], get(rads, k, (rp[2], Q(0)))[2] + e * rp[1])
        else
            isempty(collect_radicals(t, xk)) || return nothing
            push!(hs, pw(t, e))
        end
    end
    odd = Any[u for (u, E) in values(rads) if !isinteger(E)]
    length(odd) >= 2 || return nothing
    # (or radicands with i whose product is real: (d + i c d x)^(3/2) (f - i c f x)^(5/2) = σ d f (1 + c²x²)^(3/2)·…,
    # sample 2700, beside asinh(c x))
    (any(u -> any(n -> has_op(u, n), RM_FUNCS), odd) || all(has_imag_unit, odd)) || return nothing
    for (u, E) in values(rads)
        k = Int(isinteger(E) ? E : E - Q(1) // 2)
        k == 0 || push!(hs, pw(u, k))
    end
    U = mk(bd, :*, odd...)
    # (U ≤ 0 everywhere: f is nowhere real, and the answer for √U, written for U > 0, need not continue to it:
    # sec x (a + a sec x)^(3/2) (c - c sec x)^(3/2), U = -tan² x)
    ev = numeric_evaluator(xk, U)
    any(
        x0 -> (
            v = try
                ev(U, x0)
            catch
                NaN
            end; isfinite(v) && real(v) > 0 && abs(imag(v)) <= 1.0e-10 * abs(v)
        ),
        (0.13, 0.41, 0.83, 1.21, 1.77, 2.6, 3.3, 4.4, 5.1, 5.9, -0.37, -1.4)
    ) || return nothing
    push!(hs, mk(bd, :sqrt, U))
    σ = mk(bd, :/, mk(bd, :*, Any[mk(bd, :sqrt, u) for u in odd]...), mk(bd, :sqrt, U))
    return (length(hs) == 1 ? hs[1] : mk(bd, :*, hs...), σ)
end

# φ ∈ S(t) (same representation as S(x); S = ℚ or the tower's constant field) as an element
# of K_0 of the tower T
to_K0(T::Tower, φ::Frac{UPoly{Q}}) = (
    C = ctype(T); P = UPoly{C};
    frac(P(C[cfromQ(C, c) for c in φ.num.c]), P(C[cfromQ(C, c) for c in φ.den.c]))
)
to_K0(T::Tower{C}, φ::Frac{UPoly{C}}) where {C} = φ

# w ∈ ℚ(x) with w ≥ 0 wherever it is defined: N D ≥ 0
function never_negative(w::Frac{UPoly{Q}})
    M = w.num * w.den
    lc(M) > 0 || return false
    W = prod((p for (p, m) in squarefree(M) if isodd(m)); init = one(UPoly{Q}))
    return real_root_count(W, nothing, nothing) == 0
end

# step RP on every interval: u = w^m (m odd, w = r W, `radicand_power`) has u^e = ζ w^(e m) for the principal powers, ζ =
# exp(iπ e (1 - m)) where w < 0 and 1 where w > 0, locally constant. Steps RP's w^(e m) alone held only where w > 0
# (∫ (x³)^(-1/3) = log x, ∫ (x³)^(1/3) = x²/2; SymPy #6251). The summands of f are grouped by the power E of each such u
# (u^e a factor of a summand), each group integrated with u^E ↦ w^(E m) and multiplied by ζ_E = u^E/w^(E m) as a term.
# nothing when every w ≥ 0 (ζ = 1), or a radical of u is not a plain factor of a summand.
function odd_power_branches(f, x, xk::String, pmap, b0::Builder, verify::Bool)
    @nospecialize f x
    any(((w, _),) -> !never_negative(w), values(pmap)) || return nothing
    function summands!(out, t, sg)
        n = isnode(t) ? opname(operation(t)) : nothing
        if n === :+
            foreach(a -> summands!(out, a, sg), arguments(t))
        elseif n === :- && length(arguments(t)) == 2
            summands!(out, arguments(t)[1], sg); summands!(out, arguments(t)[2], -sg)
        elseif n === :- && length(arguments(t)) == 1
            summands!(out, arguments(t)[1], -sg)
        else
            push!(out, sg == 1 ? t : mk(b0, :*, b0.lift(-1), t))
        end
        return out
    end
    isrp(t) = (rp = radical_parts(t); rp !== nothing && (ue = radicand_element(rp[2], xk); ue !== nothing && haskey(pmap, ue)))
    hasrp(t) = isrp(t) || (isnode(t) && any(hasrp, arguments(t)))
    groups = Dict{String, Tuple{Any, Vector{Any}}}()      # ζ printed ↦ (ζ term or nothing, rewritten summands)
    order = String[]
    for s in summands!(Any[], f, 1)
        E = Dict{Frac{UPoly{Q}}, Tuple{Any, Q}}()        # u ↦ (u term, total exponent)
        rest = Any[]
        for (b, k) in product_factors!(Any[], s, 1)
            if isrp(b)
                isinteger(k) || return nothing
                rp = radical_parts(b)
                ue = radicand_element(rp[2], xk)
                E[ue] = (rp[2], get(E, ue, (rp[2], Q(0)))[2] + rp[1] * Int(k))
            elseif hasrp(b)
                return nothing
            else
                push!(rest, k == 1 ? b : mk(b0, :^, b, b0.lift(k)))
            end
        end
        ζs, ws = Any[], Any[]
        for (ue, (ut, e)) in sort(collect(E); by = p -> string(p[2][1]))
            iszero(e) && continue
            w, m = pmap[ue]
            wt = frac_term(b0, w)
            em = e * m
            wp = isone(em) ? wt : isone(denominator(em)) ? mk(b0, :^, wt, b0.lift(Int(em))) : mk(b0, :^, wt, b0.lift(em))
            push!(ws, wp)
            # ζ = 1 when w ≥ 0 or e (1 - m) is an even integer
            (never_negative(w) || (isinteger(e * (1 - m)) && iseven(Int(e * (1 - m))))) && continue
            up = isone(2e) ? mk(b0, :sqrt, ut) : mk(b0, :^, ut, b0.lift(e))
            push!(ζs, mk(b0, :/, up, wp))
        end
        ζ = isempty(ζs) ? nothing : length(ζs) == 1 ? ζs[1] : mk(b0, :*, ζs...)
        key = ζ === nothing ? "" : string(ζ)
        haskey(groups, key) || (groups[key] = (ζ, Any[]); push!(order, key))
        fs = vcat(rest, ws)
        push!(groups[key][2], isempty(fs) ? b0.lift(1) : length(fs) == 1 ? fs[1] : mk(b0, :*, fs...))
    end
    all(k -> k == "", order) && return nothing
    terms = Any[]
    for k in order
        ζ, ss = groups[k]
        g = length(ss) == 1 ? ss[1] : mk(b0, :+, ss...)
        G = risch_integrate(g, x; build = b0.build, lift = b0.lift, verify = verify)
        G isa IntegralWithRootSums && return nothing
        push!(terms, ζ === nothing ? G : mk(b0, :*, ζ, G))
    end
    return length(terms) == 1 ? terms[1] : mk(b0, :+, terms...)
end

# u ∈ ℚ(x) with u ≤ 0 wherever it is defined: N D ≤ 0, i.e. no real root of odd multiplicity and lc(N D) < 0
function never_positive(u::Frac{UPoly{Q}})
    M = u.num * u.den
    lc(M) < 0 || return false
    W = prod((p for (p, m) in squarefree(M) if isodd(m)); init = one(UPoly{Q}))
    return real_root_count(W, nothing, nothing) == 0
end

# step NP: square roots of a radicand u ≤ 0 on ℝ (√(-1 - 4x²), Rubi 1427 after s = sin x): on the principal branch
# u^(p/2) = i^p (-u)^(p/2), with i = √-1 (the i of ℚ(i), step CI); f rewritten so, or nothing
function negative_radicands(f, rads, xk::String, b0::Builder)
    neg = Set{String}()
    for (_, ut) in rads
        ue = radicand_element(ut, xk)
        (ue === nothing || is_const_radicand(ue)) && continue
        all(((e, u),) -> string(u) != string(ut) || denominator(e) == 2, rads) && never_positive(ue) && push!(neg, string(ut))
    end
    isempty(neg) && return nothing
    i = mk(b0, :sqrt, b0.lift(-1))
    function rw(t)
        safe_iscall(t) || return t
        rp = radical_parts(t)
        if rp !== nothing && string(rp[2]) in neg
            p = numerator(2 * rp[1])                       # odd: i^p = (-1)^((p-1)/2) i
            mu = mk(b0, :*, b0.lift(-1), rp[2])
            r = p == 1 ? mk(b0, :sqrt, mu) : mk(b0, :^, mu, b0.lift(rp[1]))
            return mk(b0, :*, iseven((p - 1) ÷ 2) ? i : mk(b0, :*, b0.lift(-1), i), r)
        end
        return term_rebuild(b0, t, Any[rw(a) for a in arguments(t)])
    end
    return rw(f)
end

const RADICAL_SPLIT_INDEX = 12
function integrate_radical(f, x, rads; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    let b = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
        f2 = negative_radicands(f, rads, xk, b)
        f2 === nothing || return risch_integrate(f2, x; build = build, lift = lift, verify = verify)
    end
    # a large root index (x^2.5556 = x^(6389/2500)) beside radical-free summands: those apart. The substitution
    # x = u^2500 made x/(x - 3.6⁷⁰) a rational integral of degree 2500 in u that did not finish, and x/(x - 5)
    # took 27 s (SymPy audit, risch-float-exponent-ratio-huge-power-r12)
    if maximum(Int(denominator(e)) for (e, _) in rads) > RADICAL_SPLIT_INDEX
        bs = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
        ts = additive_terms(bs, f)
        free = [t for t in ts if isempty(collect_radicals(t, xk))]
        if !isempty(free) && length(free) < length(ts)
            rest = [t for t in ts if !isempty(collect_radicals(t, xk))]
            sm(v) = length(v) == 1 ? v[1] : mk(bs, :+, v...)
            Fs = Any[risch_integrate(sm(v), x; build = build, lift = lift, verify = verify) for v in (rest, free)]
            any(F -> F isa IntegralWithRootSums, Fs) || return mk(bs, :+, Fs...)
        end
    end
    groups = Any[]                                      # [radicand element, term, lcm of indices]
    cvs = Q[]                                           # radicands of constant radicals (10e)
    b0 = Builder(
        build === nothing ? auto_build(f, x) : build,
        lift === nothing ? auto_lift(f, x) : lift, x
    )
    pmap = Dict{Frac{UPoly{Q}}, Tuple{Frac{UPoly{Q}}, Int}}()   # radicand u ↦ (w, m), u^e = w^(e m) (RP)
    for (e, ut) in rads
        ue = radicand_element(ut, xk)
        ue === nothing && throw(
            RischNotImplemented(
                "radical of a non-rational expression ($ut): only radicals of rational functions of x are supported"
            )
        )
        if is_const_radicand(ue)
            denominator(e) == 2 || throw(
                RischNotImplemented(
                    "the constant radical $ut: only square roots of rational constants are supported"
                )
            )
            push!(cvs, const_radicand(ue))
            continue
        end
        w, m = radicand_power(ue)
        m > 1 && (pmap[ue] = (w, m))
        i = findfirst(g -> g[1] == w, groups)
        i === nothing && (push!(groups, Any[w, m > 1 ? frac_term(b0, w) : ut, 1]); i = length(groups))
        groups[i][3] = lcm(groups[i][3], Int(denominator(e * m)))
    end
    if !isempty(pmap)
        r = odd_power_branches(f, x, xk, pmap, b0, verify)
        r === nothing || return r
    end
    cfix = const_radical_field(cvs)
    if isempty(groups)                                  # only constant radicals: x = t
        tt = frac(xpoly(Q))
        return try_substitutions(
            f, xk, Any[(Q, tt, (ue, e) -> throw(RischError("unexpected radicand")), x)],
            b0, verify, cfix
        )
    end
    if length(groups) == 2
        linear(g) = isone(g[1].den) && degree(g[1].num) == 1
        # two square roots, not both of linear polynomials: the biquadratic splitting (step BQ)
        (all(g -> g[3] == 2, groups) && !all(linear, groups) && cfix === nothing) &&
            return integrate_biquadratic(f, x, xk, groups, b0, verify, pmap)
        return integrate_two_radicals(f, xk, groups, b0, verify, cfix, pmap)
    end
    length(groups) > 2 && throw(
        RischNotImplemented(
            "radicals of more than two different radicands (a curve of genus ≥ 1 in general)"
        )
    )
    u, uterm, n = groups[1]
    N, Dd = u.num, u.den
    co(p, i) = i <= length(p.c) ? p.c[i] : Q(0)
    P = UPoly{Q}
    tt = frac(xpoly(Q))                                 # t ∈ ℚ(t)
    kq(c) = frac(P(Q[c]))
    # step SQ: square roots of a polynomial with repeated factors, u = s² w (w squarefree): the variable
    # is Y = √u/s (Y² = w on every interval, whatever the sign of s), u^(k/2) = sᵏ Yᵏ, and the answer is
    # printed with √u/s for √w. A rational u = c S² W/(T² V) (W, V squarefree): s = S/(T V), w = c W V
    # (√(x²(2 - x²))/(1 - x²) from ∫ sec x/√(sec⁴x - 1) by s = sin x, Rubi 260). Also without repeated factors
    # when u is not linear over linear (step 10a): √(2/(1 - t²)) = Y/(1 - t²), Y² = 2(1 - t²) (step HT for √(1 + sec x))
    uo, sq, Yterm = u, nothing, nothing
    if n == 2 && isone(Dd) && isempty(pmap) && degree(N) >= 2
        sf = squarefree(N)
        w = scale(lc(N), prod((p for (p, m) in sf if isodd(m)); init = one(P)))
        if any(((_, m),) -> m >= 2, sf)
            sp = prod((p^(m ÷ 2) for (p, m) in sf); init = one(P))
            # (with parameters in f, √x² (a + x): the branches, whose integrands the usual route takes)
            degree(w) == 0 && cfix === nothing && !has_param(f, xk) &&
                return integrate_const_times_square(f, xk, uo, uterm, sp, w, b0, verify)
            degree(w) == 0 && return integrate_square_branches(f, x, xk, uo, uterm, sp, w, b0, verify)
            sq = frac(sp)
            u, N = frac(w), w
            Yterm = mk(b0, :/, mk(b0, :sqrt, uterm), poly_term(b0, sp))
        end
    elseif n == 2 && degree(Dd) >= 1 && isempty(pmap)
        sfN, sfD = squarefree(N), squarefree(Dd)
        if any(((_, m),) -> m >= 2, sfN) || any(((_, m),) -> m >= 2, sfD) || degree(N) >= 2 || degree(Dd) >= 2
            V = prod((p for (p, m) in sfD if isodd(m)); init = one(P))
            w = scale(lc(N) / lc(Dd), prod((p for (p, m) in sfN if isodd(m)); init = one(P)) * V)
            # u = c s² with s rational ((1 - x²)²/x², from √(1 - x²) √(1 - 1/x²) after step NR's i: Rubi 7.3.6, 7.4.2):
            # the branches √u = ±s√c, as for a polynomial s (step SQ)
            if degree(w) == 0
                sr = frac(prod((p^(m ÷ 2) for (p, m) in sfN); init = one(P)), prod((p^(m ÷ 2) for (p, m) in sfD); init = one(P)))
                return integrate_square_branches(f, x, xk, uo, uterm, sr, w, b0, verify)
            end
            if degree(w) >= 1
                sq = frac(
                    prod((p^(m ÷ 2) for (p, m) in sfN); init = one(P)),
                    prod((p^(m ÷ 2) for (p, m) in sfD); init = one(P)) * V
                )
                u, N, Dd = frac(w), w, one(P)
                Yterm = mk(b0, :/, mk(b0, :sqrt, uterm), frac_term(b0, sq))
            end
        end
    end
    # step SQ for an index n ≥ 3: u = sⁿ (x - a)ʲ (x - b)ᵏ (j + k ≡ 0 mod n, or a single linear factor):
    # u^(1/n) = s (x - b)^((j+k)/n) v^(j/n), v = (x - a)/(x - b) linear-fractional (genus 0, step 10a)
    if n >= 3 && isone(Dd) && isempty(pmap) && degree(N) >= 2 && cfix === nothing
        r = integrate_root_repeated(f, xk, u, uterm, n, b0, verify)
        r === nothing || return r
    end
    # u^e = sᵏ·radpow(k) (k = 2e) for the original radicand, s evaluated at x = φ(t) over S
    sqval(radpow, φ, ::Type{S}) where {S} = function (ue, e)
        ue == uo || throw(RischError("unexpected radicand"))
        k = 2 * e
        isone(denominator(k)) || throw(RischError("radical exponent not a multiple of 1/2"))
        ev(p) = sum((φ^(i - 1) * frac(UPoly{S}(S[cfromQ(S, c)])) for (i, c) in enumerate(p.c)); init = zero(φ))
        sφ = ev(sq.num) / ev(sq.den)
        return sφ^Int(numerator(k)) * radpow(Int(numerator(k)))
    end
    if n == 1                                           # every radical is a power of w (RP): x = t
        cands = Any[(Q, tt, k -> u^k, b0.x)]
    elseif degree(N) <= 1 && degree(Dd) <= 1 && degree(N) + degree(Dd) >= 1
        # 10a: u = (a x + b)/(c x + d), t = u^(1/n), x = (b - d tⁿ)/(c tⁿ - a), u^(p/q) = t^(pn/q)
        a, b, c, d = co(N, 2), co(N, 1), co(Dd, 2), co(Dd, 1)
        iszero(a * d - b * c) && throw(RischError("radicand is constant"))
        tn = tt^n
        φ = (kq(b) - kq(d) * tn) / (kq(c) * tn - kq(a))
        tterm = sq !== nothing ? Yterm : n == 2 ? mk(b0, :sqrt, uterm) : mk(b0, :^, uterm, b0.lift(Q(1) // n))
        cands = Any[(Q, φ, k -> tt^k, tterm, sq === nothing ? Any[tt] : Any[])]   # u^(k/n) = t^k; real points: t > 0 (RL)
    elseif isone(Dd) && degree(N) == 2 && n == 2
        # 10b/10c: √Q, Q = A x² + B x + C, by an Euler substitution (rational parametrisation
        # over ℚ, or over ℚ(i)(√d) when the conic R² = Q has no small rational point);
        # Q^(k/2) = ψ(t)^k
        # real points: ψ(t) = √Q > 0 (step EL)
        # step EQ first: the algebraic part g √Q and the rational part split off, so they are printed in x
        if sq === nothing && cfix === nothing && isempty(pmap)
            r = integrate_conic_hermite(f, x, xk, u, uterm, b0; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        cands = Any[
            (S, φ, k -> ψ^k, tterm, sq === nothing ? real_pos(Any[ψ]) : Any[])
                for (S, φ, ψ, tterm) in euler_substitution(
                    co(N, 3), co(N, 2), co(N, 1), b0, uterm;
                    pref = cfix_d(cfix), R = Yterm
                )
        ]
    elseif isone(Dd) && degree(N) >= 3 && n == 2 && cfix === nothing
        # SI2 phase 1: y² = u of genus ≥ 1, Hermite reduction on the curve (hyperelliptic.jl)
        hradval = function (ue, e)                      # ue^e = yᵏ: k, or (k, sᵏ) for u = s²w (SQ), or nothing
            if sq !== nothing
                ue == uo || return nothing
                k = 2 * e
                return isone(denominator(k)) ? (Int(numerator(k)), sq^Int(numerator(k))) : nothing
            end
            wm = ue == u ? (u, 1) : get(pmap, ue, nothing)
            (wm === nothing || wm[1] != u) && return nothing
            k = 2 * e * wm[2]
            return isone(denominator(k)) ? Int(numerator(k)) : nothing
        end
        return integrate_hyperelliptic(
            f, xk, u, sq === nothing ? uterm : frac_term(b0, u), hradval, b0, verify;
            yterm = Yterm
        )
    else
        throw(
            RischNotImplemented(
                "radicals of $uterm: supported are u^(p/q) with u = (ax+b)/(cx+d), and √ of a quadratic " *
                    "polynomial; this needs the algebraic Risch algorithm or is not elementary in general"
            )
        )
    end
    radval(radpow) = function (ue, e)                   # u^e = radpow(e n)
        ue == u || throw(RischError("unexpected radicand"))
        k = e * n
        isone(denominator(k)) || throw(RischError("radical exponent not a multiple of 1/n"))
        return radpow(Int(numerator(k)))
    end
    return try_substitutions(
        f, xk, Any[
            (
                c[1], c[2], sq === nothing ? radval(c[3]) : sqval(c[3], c[2], c[1]), c[4],
                length(c) >= 5 ? c[5] : nothing,
            ) for c in cands
        ],
        b0, verify, cfix, pmap
    )
end

# Several substitutions (different constant fields, 10c/10d): the first one that is handled
# decides; a NotElementary from any of them is a proof (each is a rational parametrisation).
# With constant radicals (10e, `cfix` = (field, value function)) the tower is built over
# cfix.C; a substitution over another field ℚ(i)(√d') is not combinable (skipped).
function try_substitutions(f, xk::String, cands, b0::Builder, verify::Bool, cfix = nothing, pmap = nothing)
    err = RischNotImplemented("the radicals of x need a constant field other than the one fixed by the constant radicals ($(cfix === nothing ? Q : cfix.C))")
    for c in cands
        S, φ, radval0, tterm = c[1], c[2], c[3], c[4]
        pos = length(c) >= 5 ? c[5] : nothing           # real points of the substitution (RL, EL)
        # u^e = w^(e m) for a radicand that is a power (step RP)
        radval = (pmap === nothing || isempty(pmap)) ? radval0 :
            (ue, e) -> (wm = get(pmap, ue, nothing); wm === nothing ? radval0(ue, e) : radval0(wm[1], e * wm[2]))
        C = cfix === nothing || cfix.C === Q ? (S === Q ? nothing : S) :
            (S === Q || S === cfix.C) ? cfix.C : continue
        try
            return integrate_subst(
                f, xk, S, φ, radval, Builder(b0.build, b0.lift, tterm), verify, C, cfix;
                pos = pos, xvar = b0.x
            )
        catch e
            e isa RischNotImplemented || rethrow()
            err = e
        end
    end
    throw(err)
end

# ∫ f dx with x = φ(t) and u^e = radval(u, e) ∈ S(t) for the radicands u ∈ ℚ(x);
# the answer is printed with t as bt.x
function integrate_subst(
        f, xk::String, ::Type{S}, φ, radval, bt::Builder, verify::Bool,
        constants = S === Q ? nothing : S, cfix = nothing; pos = nothing, xvar = nothing
    ) where {S}
    dφ = dx(φ)
    function sub(term, T)
        if !safe_iscall(term)
            return string(term) == xk ? to_K0(T, φ) : nothing
        end
        rp = radical_parts(term)
        rp === nothing && return nothing
        e, ut = rp
        opaque_radical(ut, xk) && return nothing         # an opaque constant (`parse_tower`)
        ue = radicand_element(ut, xk)
        ue === nothing && throw(RischNotImplemented("radical of a non-rational expression ($ut)"))
        if is_const_radicand(ue)
            C = ctype(T)
            c = cfix.val(const_radicand(ue), e)
            return frac(UPoly{C}(C[c isa Q ? cfromQ(C, c) : c]))
        end
        return to_K0(T, radval(ue, e))
    end
    # (t printed as bt.x, for a log relation's constant κ, which is printed as it is built: `log_relation_constant`)
    T, el = let old = SUBST_TPRINT[]
        SUBST_TPRINT[] = bt.x
        try
            build_tower(f, xk; subst = sub, constants = constants)
        finally
            SUBST_TPRINT[] = old
        end
    end
    T.subst = nothing
    g = el * liftto(T, to_K0(T, dφ), levelof(T, el))     # f(φ(t), …) φ'(t)
    T, g = minimal(T, g)
    bd = Builder(bt.build, bt.lift, bt.x, T.consts)
    F = try
        integrate_built(T, g, bd, verify; pos = pos)
    catch e
        # residues of degree > 2 over ℚ(i)(√d) (step 10e's constant √d): g = g₀ + √d g₁ over ℚ(i) (step CB)
        # (in the variable x standing for t, then t put back, as for step BN below: t is a term such as (√(3 - x²) - √3)/x)
        (
            e isa RischNotImplemented && startswith(e.msg, "the logarithmic part has residues of degree > 2") &&
                isempty(T.levels) && xvar !== nothing
        ) || rethrow()
        bx = Builder(bt.build, bt.lift, xvar, T.consts)
        # (an answer with RootSums is not kept: the refusal leaves later routes their closed forms, step RM)
        F2 = integrate_sqrt_basis_split(g, bx, verify)
        (F2 === nothing || F2 isa IntegralWithRootSums) && rethrow()
        tback(t) = isnode(t) ? term_rebuild(bx, t, Any[tback(s) for s in arguments(t)]) : (string(t) == xk ? bt.x : t)
        return subst_answer(F2, tback, bx)
    end
    # a RootSum for a binomial denominator in t (1/(t²(a³ - t³)) from t = x^(1/3)): step BN, in the variable
    # x standing for t, then t put back
    # (not for a non-real g, step CI: it is printed in the variable x)
    if F isa IntegralWithRootSums && isempty(T.levels) && xvar !== nothing &&
            (!is_complex_field(ctype(T)) || all(c -> to_real(c) !== nothing, [g.num.c; g.den.c]))
        bx = Builder(bt.build, bt.lift, xvar, T.consts)
        F2 = integrate_binomial_scaled(frac_term(bx, g), xvar; build = bt.build, lift = bt.lift, verify = verify)
        if F2 !== nothing
            back(t) = isnode(t) ? term_rebuild(bx, t, Any[back(s) for s in arguments(t)]) : (string(t) == xk ? bt.x : t)
            return back(F2)
        end
    end
    return F
end

# ---------------------------------------------------------------------------
# Step 10e: square roots of rational constants (sqrt(2), 2^(3/2), sqrt(8), …) as constants
#
# All must lie in one field ℚ(√d) (d the squarefree part of the radicands, d > 0); the tower
# is then built over ℚ(i)(√d) (as in 10c: i for the atan terms, real-form output, sqrt(d)
# symbolic). v^(p/2) = v^((p-1)/2) √v, √v = σ√d. Radicals of x combine with it when their
# substitution is over ℚ or over the same field.
# ---------------------------------------------------------------------------
is_const_radicand(u) = degree(u.num) <= 0 && degree(u.den) <= 0
cfix_d(cfix) = cfix === nothing || cfix.C === Q ? 1 : cfix.C.parameters[1]   # d of ℚ(i)(√d)
const_radicand(u) = isempty(u.num.c) ? Q(0) : u.num.c[1] / u.den.c[1]

# (C, val) with val(v, e) = v^e ∈ C for the constant radicands vs, or nothing if there are none
function const_radical_field(vs)
    isempty(vs) && return nothing
    any(v -> v < 0, vs) && throw(
        RischNotImplemented(
            "square roots of negative constants (complex constants in the integrand) are not supported"
        )
    )
    ds = unique([sqfree_split(numerator(v) * denominator(v))[2] for v in vs if !iszero(v)])
    filter!(!isone, ds)
    length(ds) > 1 && throw(
        RischNotImplemented(
            "square roots of constants with different squarefree parts $(Int.(ds)) (would need ℚ(√d₁, √d₂))"
        )
    )
    C = isempty(ds) ? Q : QSB{Int(ds[1]), QI}
    function val(v::Q, e::Q)
        iszero(v) && return C === Q ? Q(0) : zero(C)
        p = numerator(2 * e)                            # odd: e = p/2
        r = v^((p - 1) ÷ 2)
        sv = rat_sqrt(v)
        sv !== nothing && return r * sv
        _, s = qs_field(v)
        return cfromQ(C, r) * s
    end
    return (C = C, val = val)
end

# step SQ, u = c·s² (c constant): Y = √u/s is locally constant, Y² = c. f = f₀ + f₁Y (f₀, f₁ ∈ ℚ(x)), and
# ∫ f = ∫ f₀ + Y ∫ f₁ on each interval where s ≠ 0 (the Euler substitution degenerates on one branch here)
function integrate_const_times_square(f, xk::String, uo, uterm, sp::UPoly{Q}, w::UPoly{Q}, b0::Builder, verify::Bool)
    radval = function (ue, e)
        ue == uo || return nothing
        k = 2 * e
        return isone(denominator(k)) ? (Int(numerator(k)), frac(sp)^Int(numerator(k))) : nothing
    end
    el = parse_hyp(f, xk, frac(w), radval)
    T, _ = build_tower(b0.x, xk)
    F0 = iszero(el.p) ? nothing : integrate_built(T, el.p, b0, verify)
    F1 = iszero(el.q) ? nothing : integrate_built(T, el.q, b0, verify)
    (F0 isa IntegralWithRootSums || F1 isa IntegralWithRootSums) && throw(
        RischNotImplemented(
            "√($uterm): RootSums times a locally constant square root"
        )
    )
    Y = mk(b0, :/, mk(b0, :sqrt, uterm), poly_term(b0, sp))
    T1 = F1 === nothing ? nothing : mk(b0, :*, Y, F1)
    return F0 === nothing ? (T1 === nothing ? b0.lift(0) : T1) : T1 === nothing ? F0 : mk(b0, :+, F0, T1)
end

# step SQ, u = c·s² (s a polynomial or rational function) with other (constant) radicals: on each branch √u = ±s√c, so with F± = ∫ f|_{√u = ±s√c},
# ∫ f = (F₊ + F₋)/2 + σ (F₊ - F₋)/2, σ = sign(s) = (√u/s)/√c (locally constant)
function integrate_square_branches(
        f, x, xk::String, uo, uterm, sp::Union{UPoly{Q}, Frac{UPoly{Q}}}, w::UPoly{Q}, b0::Builder,
        verify::Bool
    )
    @nospecialize f x
    c = w.c[1]
    rc = rat_sqrt(c)
    sqc = rc === nothing ? mk(b0, :sqrt, cterm(b0, c)) : cterm(b0, rc)
    st = sp isa UPoly ? poly_term(b0, sp) : frac_term(b0, sp)   # (s rational: u = c S²/T²)
    function rewrite(t, σ)
        safe_iscall(t) || return t
        args = arguments(t)
        isempty(args) && return t
        rp = radical_parts(t)
        if rp !== nothing && radicand_element(rp[2], xk) == uo
            k = 2 * rp[1]
            isone(denominator(k)) || throw(RischNotImplemented("√($uterm): radical exponent not a multiple of 1/2"))
            k = Int(numerator(k))
            return mk(b0, :^, mk(b0, :*, b0.lift(σ), st, sqc), b0.lift(k))
        end
        return b0.build(op_function(t), (rewrite(a, σ) for a in args)...)
    end
    Fp = risch_integrate(rewrite(f, 1), x; build = b0.build, lift = b0.lift, verify = verify)
    Fm = risch_integrate(rewrite(f, -1), x; build = b0.build, lift = b0.lift, verify = verify)
    (Fp isa IntegralWithRootSums || Fm isa IntegralWithRootSums) && throw(
        RischNotImplemented(
            "√($uterm): RootSums on the branches of a square radicand"
        )
    )
    σ = mk(b0, :/, mk(b0, :/, mk(b0, :sqrt, uterm), st), sqc)
    half = b0.lift(Q(1, 2))
    return mk(b0, :+, mk(b0, :*, half, mk(b0, :+, Fp, Fm)), mk(b0, :*, half, σ, mk(b0, :+, Fp, mk(b0, :*, b0.lift(-1), Fm))))
end

# step SQ, index n ≥ 3 (see the caller): nothing when u is not of that shape
function integrate_root_repeated(f, xk::String, u, uterm, n::Int, b0::Builder, verify::Bool)
    P = UPoly{Q}
    N = u.num
    sf = squarefree(N)
    # (a single factor with multiplicity 2 ≤ m < n too: u^(1/n) = (x - a)^(m/n) printed through u^(1/n) is
    # right on both sides of a, unlike the base-wise powers of the Kummer path)
    any(((_, m),) -> m >= 2, sf) || length(sf) >= 2 || return nothing
    s = prod((p^(m ÷ n) for (p, m) in sf); init = one(P))
    rest = [(p, m % n) for (p, m) in sf if m % n != 0]
    lin = Tuple{Q, Int}[]                                # (root, multiplicity) of the linear factors left
    for (p, m) in rest
        for g in factor_Q(p)
            degree(g) == 1 || return nothing
            push!(lin, (-g.c[1], m))
        end
    end
    c = lc(N)
    if length(lin) == 1
        (a, j), bq, k = lin[1], nothing, 0
    elseif length(lin) == 2 && (lin[1][2] + lin[2][2]) % n == 0
        (a, j), (bq, k) = lin[1], lin[2]
    else
        return nothing
    end
    gcd(j, n) == 1 || return nothing
    cr = rat_root(c, n)                                 # u = c·sⁿ·(x - a)ʲ(x - b)ᵏ: c must be an n-th power
    cr === nothing && return nothing
    jinv = invmod(j, n)
    e0 = (j * jinv - 1) ÷ n
    tt = frac(xpoly(Q))
    kq(q) = frac(P(Q[q]))
    tn = tt^n
    # v = (x - a)/(x - b) (or v = x - a): x = φ(t)
    φ = bq === nothing ? tn + kq(a) : (kq(-a) + kq(bq) * tn) / (tn - kq(1))
    xa, xb = φ - kq(a), bq === nothing ? one(φ) : φ - kq(bq)
    sφ = sum((φ^(i - 1) * kq(cf) for (i, cf) in enumerate(s.c)); init = zero(φ))
    q = bq === nothing ? 0 : (j + k) ÷ n
    # u^(p/n) = (cr s (x - b)^q)^p t^(p j)
    radval = function (ue, e)
        ue == u || throw(RischError("unexpected radicand"))
        pn = e * n
        isone(denominator(pn)) || throw(RischError("radical exponent not a multiple of 1/n"))
        p = Int(numerator(pn))
        return (kq(cr) * sφ * xb^q)^p * tt^(p * j)
    end
    # t printed through u^(1/n): T = u^(1/n)/(cr s (x - b)^q) = tʲ, t = T^j′ / v^e0 (j j′ = 1 + n e0)
    xt = b0.x
    vterm = bq === nothing ? mk(b0, :+, xt, cterm(b0, -a)) :
        mk(b0, :/, mk(b0, :+, xt, cterm(b0, -a)), mk(b0, :+, xt, cterm(b0, -bq)))
    den = mk(b0, :*, cterm(b0, cr), poly_term(b0, s))
    q > 0 && (den = mk(b0, :*, den, mk(b0, :^, mk(b0, :+, xt, cterm(b0, -bq)), b0.lift(q))))
    T = mk(b0, :/, mk(b0, :^, uterm, b0.lift(Q(1, n))), den)
    tterm = jinv == 1 ? T : mk(b0, :^, T, b0.lift(jinv))
    e0 > 0 && (tterm = mk(b0, :/, tterm, mk(b0, :^, vterm, b0.lift(e0))))
    return try_substitutions(f, xk, Any[(Q, φ, radval, tterm, Any[])], b0, verify)
end

# step RS: one radical factor (c x^p)^e of f, p symbolic (not rational) and c free of x (sample 438, Rubi 1.1.3.2:
# x^(-1 - n/2) √(b xⁿ)): for x > 0, (c x^p)^e / x^(p e) is constant, so ∫ h·(c x^p)^e = ((c x^p)^e / x^(p e)) ∫ h·x^(p e).
# The answer, or nothing.
function integrate_symbolic_power_radical(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    fs = product_factors!(Any[], f, 1)
    # a power x^p with p free of x and not rational
    function xpow(t)
        (isnode(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2) || return nothing
        xb, p = arguments(t)
        return (string(xb) == xk && !depends_on(p, xk) && leaf_rational(p) === nothing) ? p : nothing
    end
    # the radicand c·x^p: (c, p)
    function monomial(u)
        p = xpow(u)
        p === nothing || return (nothing, p)
        (isnode(u) && opname(operation(u)) === :*) || return nothing
        us = product_factors!(Any[], u, 1)
        ix = findall(((t, k),) -> k == 1 && xpow(t) !== nothing, us)
        length(ix) == 1 || return nothing
        rest = [k == 1 ? t : mk(bd, :^, t, bd.lift(k)) for (i, (t, k)) in enumerate(us) if i != ix[1]]
        any(t -> depends_on(t, xk), rest) && return nothing
        return (length(rest) == 1 ? rest[1] : mk(bd, :*, rest...), xpow(us[ix[1]][1]))
    end
    ir = Int[]
    for (i, (t, k)) in enumerate(fs)
        rp = radical_parts(t)
        rp !== nothing && depends_on(rp[2], xk) && push!(ir, i)
    end
    length(ir) == 1 || return nothing
    t, k = fs[ir[1]]
    e, u = radical_parts(t)
    e *= k
    cp = monomial(u)
    cp === nothing && return nothing
    p = cp[2]
    pe = mk(bd, :*, bd.lift(e), p)
    h = Any[kk == 1 ? tt : mk(bd, :^, tt, bd.lift(kk)) for (i, (tt, kk)) in enumerate(fs) if i != ir[1]]
    g = mk(bd, :*, h..., mk(bd, :^, bd.x, pe))
    G = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch err
        (err isa RischNotImplemented || err isa NotElementary) || rethrow()
        return nothing
    end
    G isa IntegralWithRootSums && return nothing
    return mk(bd, :*, mk(bd, :/, mk(bd, :^, u, bd.lift(e)), mk(bd, :^, bd.x, pe)), G)
end

# step SA: a square root of R = c₀(1 ± h(L)), h = sin or cos, L linear (√(a + a sin), Rubi 4.1.2): with the conjugate
# R̄ = c₀(1 ∓ h), R R̄ = c₀² p² (p = cos for sin, sin for cos), so √R = σ c₀ p/√R̄ with σ = √R √R̄/(c₀ p) = ±1, constant
# where p keeps its sign. f R^(k/2) (k odd) is then σ c₀ p R^((k-1)/2) R̄^(-1/2) f, a function of u = h(L) times p dx:
# u = h(L) (step US) with radicals of polynomials in u only, and the answer is σ ∫. (√(a + a sin)/(sin √(c + d sin)),
# sample 1480, over 120 s through t = tan(L/2): √ of a quartic in t.) One such radical, a factor of f; else nothing.
function integrate_half_sine_radicals(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    # R = c₀ + c₁ h(L) with c₁ = ±c₀: (h, L, s = c₁/c₀, c₀), else nothing
    function half_radicand(R)
        hs = Any[]
        findh(t) = isnode(t) && (
            (
                opname(operation(t)) in (:sin, :cos) && length(arguments(t)) == 1 && has_x(arguments(t)[1], xk) &&
                    (push!(hs, t); true)
            ) || (foreach(findh, arguments(t)); false)
        )
        findh(R)
        length(unique(string.(hs))) == 1 || return nothing
        hL = hs[1]
        rep(t, v) = isnode(t) ? (string(t) == string(hL) ? v : term_rebuild(bd, t, Any[rep(a, v) for a in arguments(t)])) : t
        has_x(rep(R, bd.lift(0)), xk) && return nothing            # (x only inside h(L))
        pp = poly_parts(bd, rep(R, bd.x), xk)
        (pp === nothing || sort!(collect(keys(pp))) != [0, 1]) && return nothing
        L = arguments(hL)[1]
        lp = poly_parts(bd, L, xk)
        (lp === nothing || maximum(keys(lp)) != 1) && return nothing
        # c₁/c₀ = ±1 at random parameter values
        ps = Dict{String, ComplexF64}()
        leaves(t) = isnode(t) ? foreach(leaves, arguments(t)) : (has_param_not_i(t, xk) && (ps[string(t)] = 0.3 + rand()))
        leaves(R)
        q = try
            Base.ScopedValues.with(LEAF_VALUES => ps) do
                term_value(pp[1], xk, 0.0) / term_value(pp[0], xk, 0.0)
            end
        catch
            return nothing
        end
        s = isapprox(q, 1; atol = 1.0e-12) ? 1 : isapprox(q, -1; atol = 1.0e-12) ? -1 : 0
        s == 0 && return nothing
        return (opname(operation(hL)), L, s, pp[0])
    end
    # (x only inside trigonometric functions of the radicand's argument: x²/√(a - a cos x), sample 1569, is not one)
    onlytrig(t) = isnode(t) ? (
            opname(operation(t)) in (:sin, :cos, :tan, :cot, :sec, :csc) && length(arguments(t)) == 1 ? true :
            all(onlytrig, arguments(t))
        ) : string(t) != xk
    onlytrig(f) || return nothing
    # (not inside step PX's parts: its σ-form antiderivative of 1/√(a - a cos x) sent ∫ x²/√(a - a cos x) to a DomainError
    # after minutes, where without it NotElementary in seconds, sample 1569)
    PXPARTS[] && return nothing
    fs = product_factors!(Any[], f, 1)
    k = findall(fs) do (t, e)
        rp = radical_parts(t)
        rp !== nothing && denominator(rp[1]) == 2 && half_radicand(rp[2]) !== nothing
    end
    length(k) == 1 || return nothing
    t, e = fs[k[1]]
    rp = radical_parts(t)
    R, ex = rp[2], rp[1] * e                                      # R^ex, ex = k/2, k odd
    h, L, s, c0 = half_radicand(R)
    p = mk(bd, h === :sin ? :cos : :sin, L)
    hL = mk(bd, h, L)
    Rb = mk(bd, :+, c0, mk(bd, :*, bd.lift(-s), c0, hL))          # R̄ = c₀(1 ∓ h)
    rest = Any[u for (j, (u, ee)) in enumerate(fs) for _ in 1:abs(ee) if j != k[1] && ee > 0]
    den = Any[u for (j, (u, ee)) in enumerate(fs) for _ in 1:abs(ee) if j != k[1] && ee < 0]
    pw(b, q) = isone(q) ? b : mk(bd, :^, b, cterm(bd, Q(q)))
    m = (ex - Q(1, 2))                                            # R^((k-1)/2)
    num = Any[rest..., c0, p]
    iszero(m) || push!(num, pw(R, m))
    g = mk(bd, :*, num..., pw(Rb, Q(-1, 2)))
    isempty(den) || (g = mk(bd, :/, g, length(den) == 1 ? den[1] : mk(bd, :*, den...)))
    G = try
        integrate_usub(g, x, hL, bd; build = build, lift = lift, verify = verify)
    catch e2
        (e2 isa RischNotImplemented || e2 isa NotElementary || e2 isa DivideError) || rethrow()
        nothing
    end
    G === nothing && return nothing
    σ = mk(bd, :/, mk(bd, :*, mk(bd, :sqrt, R), mk(bd, :sqrt, Rb)), mk(bd, :*, c0, p))
    G isa IntegralWithRootSums &&
        return IntegralWithRootSums(mk(bd, :*, σ, G.elementary), Any[ScaledRootSum(σ, rs) for rs in G.rootsums], G.var)
    return mk(bd, :*, σ, G)
end

# step SS: radicals (Aᵢ + Bᵢ sec L)^eᵢ (or csc L, with p = cos or sin L): (Aᵢ p + Bᵢ)^eᵢ p^(-Σ eᵢ) when Σ eᵢ is an
# integer, the ratio σ = ±1 constant where p keeps its sign; then step SA on that (√(a + a sec)/√(c + d sec), sample
# 2039, over 120 s through t = tan(L/2): resultants over ℚ(a, c, d) of a quartic in t; Rubi's 4.5.2.1). Else nothing.
function integrate_sec_half_sine_radicals(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    fs = product_factors!(Any[], f, 1)
    hs = Any[]
    findh(t) = isnode(t) ? (
            (opname(operation(t)) in (:sec, :csc) && length(arguments(t)) == 1 && has_x(arguments(t)[1], xk)) ?
            push!(hs, t) : foreach(findh, arguments(t))
        ) : nothing
    rads = Int[]
    for (j, (t, e)) in enumerate(fs)
        rp = radical_parts(t)
        rp === nothing && continue
        n0 = length(hs)
        findh(rp[2])
        length(hs) > n0 && push!(rads, j)
    end
    (isempty(rads) || length(unique(string.(hs))) != 1) && return nothing
    hL = hs[1]
    h, L = opname(operation(hL)), arguments(hL)[1]
    p = mk(bd, h === :sec ? :cos : :sin, L)
    rep(t, v) = isnode(t) ? (string(t) == string(hL) ? v : term_rebuild(bd, t, Any[rep(a, v) for a in arguments(t)])) : t
    olds, news = Any[], Any[]
    E = Q(0)
    for j in rads
        t, e = fs[j]
        r, R = radical_parts(t)
        has_x(rep(R, bd.lift(0)), xk) && return nothing            # (x only inside sec L)
        pp = poly_parts(bd, rep(R, bd.x), xk)
        (pp === nothing || sort!(collect(keys(pp))) != [0, 1]) && return nothing
        ex = r * e
        push!(olds, isone(e) ? t : mk(bd, :^, t, bd.lift(e)))
        push!(news, mk(bd, :^, mk(bd, :+, mk(bd, :*, pp[0], p), pp[1]), cterm(bd, ex)))
        E += ex
    end
    isone(denominator(E)) || return nothing
    iszero(E) || push!(news, mk(bd, :^, p, bd.lift(Int(-E))))
    rest = Any[isone(e) ? t : mk(bd, :^, t, bd.lift(e)) for (j, (t, e)) in enumerate(fs) if !(j in rads)]
    g = mk(bd, :*, rest..., news...)
    G = integrate_half_sine_radicals(g, x; build = build, lift = lift, verify = verify)
    (G === nothing || G isa IntegralWithRootSums) && return nothing
    σ = mk(bd, :/, mk(bd, :*, olds...), mk(bd, :*, news...))
    return mk(bd, :*, σ, G)
end
