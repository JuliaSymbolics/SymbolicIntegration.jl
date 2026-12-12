# ---------------------------------------------------------------------------
# Phase 6, H3: incomplete gamma answers. For b < 0 and s ∉ ℤ (rational, or a symbolic exponent):
#   ∫ xˢ e^(bx + d) dx = -e^d (-b)^(-s-1) Γ(s + 1, -bx)      (x > 0; d/dw Γ(s+1, w) = -wˢ e^(-w))
# Tried when the Risch machinery decides NotElementary for a sum of terms C xˢ exp(bx + d); terms with an
# integer s are integrated as usual. The Γ term is a symbolic `gamma(s + 1, -bx)` call when the term type
# can build one (Expr, …), else a `GammaTerm` evaluated numerically (numeric s only), as for ₂F₁.
# ---------------------------------------------------------------------------
using SpecialFunctions: gamma
using HypergeometricFunctions: _₁F₁, pFq
OPS[:_₁F₁] = _₁F₁                                       # (evaluating answers with a ₁F₁ term)

"""
    GammaTerm

`-c e^d (-b)^(-s-1) Γ(s + 1, -b x)`, an antiderivative of `c xˢ e^(bx + d)` (b < 0, x > 0). Callable through
the `IntegralWithRootSums` it belongs to.
"""
struct GammaTerm
    c::Any                      # a constant term of the user's package
    s::Q
    b::Q
    d::Q
    var::String
end
function Base.show(io::IO, g::GammaTerm)
    fr(r) = isone(denominator(r)) ? string(numerator(r)) : "$(numerator(r))/$(denominator(r))"
    one_c = string(g.c) == "1"
    return print(
        io, "-", one_c ? "" : "($(g.c))*", iszero(g.d) ? "" : "exp($(fr(g.d)))*",
        isone(-g.b) ? "" : "($(fr(-g.b)))^($(fr(-g.s - 1)))*", "Γ(", fr(g.s + 1), ", ",
        isone(-g.b) ? "" : fr(-g.b) * "*", g.var, ")"
    )
end
function gamma_value(g::GammaTerm, a::Number)
    c = term_value(g.c, g.var, a)
    return -c * exp(Float64(g.d)) * Float64(-g.b)^(-Float64(g.s) - 1) * gamma(Float64(g.s) + 1, -Float64(g.b) * float(real(a)))
end
rs_value(g::GammaTerm, xk::String, a) = gamma_value(g, a)
rs_value_continuous(g::GammaTerm, xk::String, a::Real) = gamma_value(g, a)
depends_on(g::GammaTerm, yk::String) = g.var == yk

# the factors of a product term: (coefficient terms, exponent of x (Q), symbolic exponent terms, exp arguments),
# or nothing when a factor is not c, x^s or exp(·) (sign = -1 for a denominator)
function gamma_factors(t, xk::String, sign::Int = 1, acc = (Any[], Ref(Q(0)), Any[], Any[]))
    cs, sq, ssym, exps = acc
    if !has_x(t, xk)
        push!(cs, (t, sign))
        return acc
    end
    string(t) == xk && (sq[] += sign; return acc)
    safe_iscall(t) || return nothing
    args = arguments(t)
    n = opname(operation(t))
    if n === :*
        for a in args
            gamma_factors(a, xk, sign, acc) === nothing && return nothing
        end
        return acc
    elseif n === :/ && length(args) == 2
        gamma_factors(args[1], xk, sign, acc) === nothing && return nothing
        return gamma_factors(args[2], xk, -sign, acc)
    elseif n === :exp && length(args) == 1
        push!(exps, (args[1], sign))
        return acc
    elseif n === :^ && length(args) == 2 && is_e_const(args[1])   # e^u (SymEngine's form of exp(u))
        push!(exps, (args[2], sign))
        return acc
    end
    rp = radical_parts(t)
    if rp !== nothing && string(rp[2]) == xk
        sq[] += sign * rp[1]
        return acc
    end
    if n === :^ && length(args) == 2 && string(args[1]) == xk
        e = leaf_rational(args[2])
        if e !== nothing
            sq[] += sign * Q(e)
        else
            has_x(args[2], xk) && return nothing
            push!(ssym, (args[2], sign))
        end
        return acc
    end
    if n === :^ && length(args) == 2 && exp_arg(args[1]) !== nothing   # exp(u)^k
        k = leaf_rational(args[2])
        k === nothing && return nothing
        push!(exps, (exp_arg(args[1]), sign * Q(k)))    # (k rational: x^(p/q) through x = eᵘ, try_gamma_log)
        return acc
    end
    return nothing
end
has_x(t, xk::String) = safe_iscall(t) && !isempty(arguments(t)) ? any(a -> has_x(a, xk), arguments(t)) : string(t) == xk

# c xˢ exp(Σ kᵢ uᵢ) from gamma_factors' parts (s an integer)
function gamma_rebuild(b0::Builder, cs, s::Q, exps)
    fs = Any[e == 1 ? u : mk(b0, :/, b0.lift(1), u) for (u, e) in cs]
    iszero(s) || push!(fs, isone(s) ? b0.x : mk(b0, :^, b0.x, b0.lift(Int(s))))
    es = Any[isone(k) ? u : mk(b0, :*, cterm(b0, Q(k)), u) for (u, k) in exps]
    push!(fs, mk(b0, :exp, length(es) == 1 ? es[1] : mk(b0, :+, es...)))
    return length(fs) == 1 ? fs[1] : mk(b0, :*, fs...)
end

# the terms of a sum
function gamma_summands(t)
    safe_iscall(t) || return Any[(t, 1)]
    args = arguments(t)
    n = opname(operation(t))
    n === :+ && return reduce(vcat, [gamma_summands(a) for a in args])
    if n === :-
        length(args) == 1 && return [(u, -s) for (u, s) in gamma_summands(args[1])]
        return vcat(gamma_summands(args[1]), reduce(vcat, [[(u, -s) for (u, s) in gamma_summands(a)] for a in args[2:end]]))
    end
    return Any[(t, 1)]
end

# ∫ f dx with incomplete gamma terms, or nothing
function try_gamma(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    rest, gts, syms = Any[], Any[], Any[]
    found = false
    for (t, sg) in gamma_summands(f)
        fa = gamma_factors(t, xk)
        fa === nothing && return nothing
        cs, sq, ssym, exps = fa
        # exp(bx + d): the arguments add (exp(u)^±1)
        L = zero(QXF)
        for (u, sgn) in exps
            ue = try
                parse_rational(u, xk)
            catch
                nothing
            end
            ue === nothing && return nothing
            L = L + kconst(Q(sgn)) * ue
        end
        s = sq[]
        if isempty(ssym) && isone(denominator(s))       # an integer power: the usual integrator
            # exp(u)^(p/q) as exp((p/q)·u) (√x/log x through x = eᵘ: e^(3u/2)/u, an Ei)
            any(e -> !isone(denominator(Q(e[2]))), exps) && (t = gamma_rebuild(b0, cs, s, exps))
            push!(rest, sg == 1 ? t : mk(b0, :*, b0.lift(-1), t))
            continue
        end
        (isone(L.den) && degree(L.num) == 1) || return nothing
        d, b = L.num.c[1], L.num.c[2]
        iszero(b) && return nothing                     # (b > 0: ₁F₁, below)
        cf = [(e == 1 ? u : mk(b0, :/, b0.lift(1), u)) for (u, e) in cs]
        sg == 1 || pushfirst!(cf, b0.lift(-1))
        c = isempty(cf) ? nothing : length(cf) == 1 ? cf[1] : mk(b0, :*, cf...)
        found = true
        if isempty(ssym)
            push!(gts, (c, s, b, d))
        else
            push!(syms, (c, s, ssym, b, d))
        end
    end
    found || return nothing
    terms, nums = Any[], Any[]
    arg(b) = isone(-b) ? b0.x : mk(b0, :*, cterm(b0, -b), b0.x)
    for (c, s, b, d) in gts
        if b > 0                                        # e^d x^(s+1)/(s+1) ₁F₁(s+1; s+2; bx)
            r = terms_or_nums(b0, c, cterm(b0, s + 1), b, d, KummerTerm(c === nothing ? b0.lift(1) : c, s, b, d, xk))
            push!(r[1] === terms_marker ? terms : nums, r[2])
            continue
        end
        g = try
            b0.build(gamma, cterm(b0, s + 1), arg(b))
        catch
            nothing
        end
        if g === nothing
            push!(nums, GammaTerm(c === nothing ? b0.lift(1) : c, s, b, d, xk))
        else
            push!(terms, gamma_product(b0, c, isone(-b) ? nothing : mk(b0, :^, cterm(b0, -b), cterm(b0, -s - 1)), d, g))
        end
    end
    for (c, s, ssym, b, d) in syms                      # s + Σ symbolic exponents: a symbolic gamma only
        sts = Any[e == 1 ? u : mk(b0, :*, b0.lift(-1), u) for (u, e) in ssym]
        iszero(s + 1) || push!(sts, cterm(b0, s + 1))
        s1 = length(sts) == 1 ? sts[1] : mk(b0, :+, sts...)       # s + 1
        if b > 0                                        # a symbolic ₁F₁ only
            kt = terms_or_nums(b0, c, s1, b, d, nothing)
            kt === nothing && return nothing
            push!(terms, kt[2])
            continue
        end
        g = try
            b0.build(gamma, s1, arg(b))
        catch
            return nothing
        end
        push!(terms, gamma_product(b0, c, isone(-b) ? nothing : mk(b0, :^, cterm(b0, -b), mk(b0, :*, b0.lift(-1), s1)), d, g))
    end
    if !isempty(rest)
        F = risch_integrate(length(rest) == 1 ? rest[1] : mk(b0, :+, rest...), x; build = build, lift = lift, verify = verify)
        F isa IntegralWithRootSums ? (append!(nums, F.rootsums); push!(terms, F.elementary)) : push!(terms, F)
    end
    E = isempty(terms) ? b0.lift(0) : length(terms) == 1 ? terms[1] : mk(b0, :+, terms...)
    return isempty(nums) ? E : IntegralWithRootSums(E, nums, xk)
end

# b > 0: (terms or nums, c e^d x^(s+1)/(s+1) ₁F₁(s+1; s+2; bx)) with s1 = s + 1 a term; the symbolic
# ₁F₁ when the term type builds one, else the numeric term `num` (nothing: no answer)
function terms_or_nums(b0::Builder, c, s1, b::Q, d::Q, num)
    xs = b0.x
    g = try
        b0.build(_₁F₁, s1, mk(b0, :+, s1, b0.lift(1)), isone(b) ? xs : mk(b0, :*, cterm(b0, b), xs))
    catch
        nothing
    end
    if g === nothing || g isa Number
        num === nothing && return nothing
        return (nums_marker, num)
    end
    fs = Any[
        f for f in (
                c, iszero(d) ? nothing : mk(b0, :exp, cterm(b0, d)),
                mk(b0, :/, mk(b0, :^, xs, s1), s1), g,
            ) if f !== nothing
    ]
    return (terms_marker, mk(b0, :*, fs...))
end
const terms_marker, nums_marker = :terms, :nums

"""
    KummerTerm

`c e^d x^(s+1)/(s+1) ₁F₁(s+1; s+2; b x)`, an antiderivative of `c xˢ e^(bx + d)` (b > 0, x > 0), evaluated
numerically through the `IntegralWithRootSums` it belongs to (term types without a ₁F₁ term).
"""
struct KummerTerm
    c::Any
    s::Q
    b::Q
    d::Q
    var::String
end
function Base.show(io::IO, g::KummerTerm)
    fr(r) = isone(denominator(r)) ? string(numerator(r)) : "$(numerator(r))/$(denominator(r))"
    return print(
        io, string(g.c) == "1" ? "" : "($(g.c))*", iszero(g.d) ? "" : "exp($(fr(g.d)))*",
        g.var, "^(", fr(g.s + 1), ")/(", fr(g.s + 1), ")*₁F₁(", fr(g.s + 1), ", ", fr(g.s + 2), "; ",
        isone(g.b) ? "" : fr(g.b) * "*", g.var, ")"
    )
end
function kummer_value(g::KummerTerm, a::Number)
    c = term_value(g.c, g.var, a)
    s1 = Float64(g.s + 1)
    x = float(real(a))
    return c * exp(Float64(g.d)) * x^s1 / s1 * _₁F₁(s1, s1 + 1, Float64(g.b) * x)
end
rs_value(g::KummerTerm, xk::String, a) = kummer_value(g, a)
rs_value_continuous(g::KummerTerm, xk::String, a::Real) = kummer_value(g, a)
depends_on(g::KummerTerm, yk::String) = g.var == yk

# -c e^d (-b)^(-s-1) Γ (factors that are 1 left out)
function gamma_product(b0::Builder, c, pw, d::Q, g)
    fs = Any[f for f in (c, pw, iszero(d) ? nothing : mk(b0, :exp, cterm(b0, d)), g) if f !== nothing]
    return mk(b0, :*, b0.lift(-1), fs...)
end

# H3 through x = eᵘ: f(x) with log x (∫ 1/log(x)^(n+1) = ∫ e^u u^(-n-1) du), g(u) = f(eᵘ)·eᵘ with log x ↦ u
# (u printed as x), integrated by `try_gamma`, and u = log x put back. Nothing when f has no log x or g is
# not of the gamma kind.
function try_gamma_log(f, x; build = nothing, lift = nothing, verify::Bool = true, hyp::Bool = true)
    @nospecialize f x
    xk = string(x)
    # log(xᵏ) = k log x for x > 0, k rational: log(1/x), log(x⁻¹), log(√x) (SymPy #11876, √log(1/x))
    function xpow(a)
        string(a) == xk && return Q(1)
        isnode(a) || return nothing
        n, as = opname(operation(a)), arguments(a)
        if n === :/ && length(as) == 2 && leaf_rational(as[1]) == 1
            k = xpow(as[2]); return k === nothing ? nothing : -k
        elseif n === :^ && length(as) == 2 && string(as[1]) == xk
            k = leaf_rational(as[2]); return k === nothing ? nothing : Q(k)
        elseif n === :sqrt && length(as) == 1
            k = xpow(as[1]); return k === nothing ? nothing : k / 2
        end
        return nothing
    end
    logk(t) = (isnode(t) && opname(operation(t)) === :log && length(arguments(t)) == 1) ? xpow(arguments(t)[1]) : nothing
    islogx(t) = logk(t) !== nothing
    haslog(t) = islogx(t) || (isnode(t) && any(haslog, arguments(t)))
    haslog(f) || return nothing
    function xfrac(t)
        isnode(t) || return false
        n, as = opname(operation(t)), arguments(t)
        (n === :sqrt && length(as) == 1 && string(as[1]) == xk) && return true
        if n === :^ && length(as) == 2 && string(as[1]) == xk
            k = leaf_rational(as[2])
            k !== nothing && !isinteger(k) && return true
        end
        return any(xfrac, as)
    end
    hyp || xfrac(f) || return nothing
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    ex = mk(b0, :exp, b0.x)
    sub(t) = islogx(t) ? (k = logk(t); isone(k) ? b0.x : mk(b0, :*, b0.lift(k), b0.x)) : isnode(t) ? term_rebuild(b0, t, Any[sub(a) for a in arguments(t)]) : (string(t) == xk ? ex : t)
    g = mk(b0, :*, sub(f), ex)
    # (hyp = false, with HYP_ANSWERS off: only the elementary-integrator route below)
    G = hyp ? try_gamma(g, x; build = build, lift = lift, verify = verify) : nothing
    # x^(p/q)/log x: g = e^((p/q + 1)u)/u has only integer powers of u, which try_gamma leaves to the usual
    # integrator; through it, Ei((p/q + 1) log x) (SymJ: ∫ √x/log x, ∫₀¹ (√x - 1)/log x = log(3/2))
    if G === nothing && xfrac(f)
        G = try
            risch_integrate(g, x; build = build, lift = lift, verify = verify)
        catch e
            e isa Union{NotElementary, RischNotImplemented} || rethrow()
            nothing
        end
    end
    G === nothing && return nothing
    lx = mk(b0, :log, b0.x)
    back(t) = isnode(t) ? term_rebuild(b0, t, Any[back(a) for a in arguments(t)]) : (string(t) == xk ? lx : t)
    G isa IntegralWithRootSums && return nothing        # (numeric terms are in u)
    return back(G)
end

# step LR: log(u^e) ↦ e·log(u), 0 < e ≤ 1 and u depending on x; also log(1/u) ↦ -log(u) (the same up to a locally
# constant term: ∫ log(1/x)/(1 - x) was li₂(1/x) and log(x - 1), complex on (0, 1), where through -log x it is
# -li₂(1 - x); SymPy audit, definite-antiderivative-complex-on-interval). Nothing when f has no such log
function log_of_roots(f, x, build, lift)
    @nospecialize f x
    xk = string(x)
    recip(a) = isnode(a) && opname(operation(a)) === :/ && length(arguments(a)) == 2 &&
        leaf_rational(arguments(a)[1]) == 1 && has_x(arguments(a)[2], xk)
    has(t) = isnode(t) && (
        (
            opname(operation(t)) === :log && length(arguments(t)) == 1 &&
                (
                recip(arguments(t)[1]) ||
                    (rp = radical_parts(arguments(t)[1]); rp !== nothing && 0 < rp[1] <= 1 && has_x(rp[2], xk))
            )
        ) ||
            any(has, arguments(t))
    )
    has(f) || return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    function rw(t)
        isnode(t) || return t
        args = arguments(t)
        if opname(operation(t)) === :log && length(args) == 1
            recip(args[1]) && return mk(bd, :*, bd.lift(-1), mk(bd, :log, rw(arguments(args[1])[2])))
            rp = radical_parts(args[1])
            if rp !== nothing && 0 < rp[1] <= 1 && has_x(rp[2], xk)
                l = mk(bd, :log, rw(rp[2]))
                return isone(rp[1]) ? l : mk(bd, :*, bd.lift(rp[1]), l)
            end
        end
        return term_rebuild(bd, t, Any[rw(a) for a in args])
    end
    return rw(f)
end

# step LU: radicals of log x (√(log x)/x², SymPy #15640), which the radical steps refuse (log x is no rational
# function of x): x = eᵘ, ∫ f(eᵘ) eᵘ du with log x ↦ u (√u e⁻ᵘ: an erf answer), then u = log x; for x > 0. The
# answer, or nothing. With `inexp = true` (after a NotElementary): an exp whose argument has log x instead of a
# radical, exp(-log²x) ↦ e^(u - u²), a Gaussian (SymPy #4890: √π e^(1/4) erf(log x - 1/2)/2)
function integrate_log_radicals(f, x; build = nothing, lift = nothing, verify::Bool = true, inexp::Bool = false)
    @nospecialize f x
    xk = string(x)
    # log(xᵏ) = k log x for x > 0, k rational: log(1/x), log(x⁻¹), log(√x) (SymPy #11876, √log(1/x))
    function xpow(a)
        string(a) == xk && return Q(1)
        isnode(a) || return nothing
        n, as = opname(operation(a)), arguments(a)
        if n === :/ && length(as) == 2 && leaf_rational(as[1]) == 1
            k = xpow(as[2]); return k === nothing ? nothing : -k
        elseif n === :^ && length(as) == 2 && string(as[1]) == xk
            k = leaf_rational(as[2]); return k === nothing ? nothing : Q(k)
        elseif n === :sqrt && length(as) == 1
            k = xpow(as[1]); return k === nothing ? nothing : k / 2
        end
        return nothing
    end
    logk(t) = (isnode(t) && opname(operation(t)) === :log && length(arguments(t)) == 1) ? xpow(arguments(t)[1]) : nothing
    islogx(t) = logk(t) !== nothing
    haslog(t) = islogx(t) || (isnode(t) && any(haslog, arguments(t)))
    if inexp
        expwlog(t) = isnode(t) && ((exp_arg(t) !== nothing && haslog(exp_arg(t))) || any(expwlog, arguments(t)))
        expwlog(f) || return nothing
    else
        any(((_, u),) -> haslog(u), collect_radicals(f, xk)) || return nothing
    end
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    ex = mk(b0, :exp, b0.x)
    sub(t) = islogx(t) ? (k = logk(t); isone(k) ? b0.x : mk(b0, :*, b0.lift(k), b0.x)) : isnode(t) ? term_rebuild(b0, t, Any[sub(a) for a in arguments(t)]) : (string(t) == xk ? ex : t)
    g = sub(f)
    haslog(g) && return nothing
    g = mk(b0, :*, g, ex)
    # (an exp of log x: the exponentials of the product as one, e^(w₁ k₁ + …), with x^a = exp(u)^a ↦ e^(a u): the
    # Gaussian step takes one exp, not x^a exp(-log²x) as eᵃᵘ e^(-u²) eᵘ)
    if inexp
        args, rest = Any[], Any[]
        for (t, k) in product_factors!(Any[], g, 1)
            w = exp_arg(t)
            if w !== nothing
                push!(args, k == 1 ? w : mk(b0, :*, b0.lift(k), w))
            elseif isnode(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && exp_arg(arguments(t)[1]) !== nothing &&
                    !depends_on(arguments(t)[2], xk)
                w = mk(b0, :*, arguments(t)[2], exp_arg(arguments(t)[1]))
                push!(args, k == 1 ? w : mk(b0, :*, b0.lift(k), w))
            else
                push!(rest, k == 1 ? t : mk(b0, :^, t, b0.lift(k)))
            end
        end
        if length(args) >= 2
            e1 = mk(b0, :exp, mk(b0, :+, args...))
            g = isempty(rest) ? e1 : mk(b0, :*, rest..., e1)
        end
    end
    G = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch e
        # (a term type without erfi, SymEngine's: SpecialFunctions' generic erfi calls float on the term; the
        # special terms kept as Expr instead, as for its other special-function answers)
        if (e isa MethodError || e isa ArgumentError) && !(f isa Expr)
            return integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
        end
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        return nothing
    end
    G isa IntegralWithRootSums && return nothing
    lx = mk(b0, :log, b0.x)
    # (e^(k u) ↦ xᵏ, not exp(k log x))
    function expk(t)
        w = exp_arg(t)
        w === nothing && return nothing
        string(w) == xk && return Q(1)
        (isnode(w) && opname(operation(w)) === :* && length(arguments(w)) == 2) || return nothing
        a, b = arguments(w)
        k = string(b) == xk ? leaf_rational(a) : string(a) == xk ? leaf_rational(b) : nothing
        return k === nothing ? nothing : Q(k)
    end
    function back(t)
        k = isnode(t) ? expk(t) : nothing
        k === nothing || return isone(k) ? b0.x : mk(b0, :^, b0.x, b0.lift(k))
        return isnode(t) ? term_rebuild(b0, t, Any[back(a) for a in arguments(t)]) : (string(t) == xk ? lx : t)
    end
    return back(G)
end

# H4: ∫ c xˢ cos(bx), ∫ c xˢ sin(bx) for s ∉ ℤ rational (x > 0), by the series termwise:
#   ∫ xˢ cos(bx) = x^(s+1)/(s+1) ₁F₂((s+1)/2; 1/2, (s+3)/2; -b²x²/4)
#   ∫ xˢ sin(bx) = b x^(s+2)/(s+2) ₁F₂((s+2)/2; 3/2, (s+4)/2; -b²x²/4)
# Real forms (no complex Γ). The terms are `TrigPowerTerm`s, evaluated numerically.
struct TrigPowerTerm
    c::Any
    s::Q
    b::Q
    issin::Bool
    var::String
end
function Base.show(io::IO, g::TrigPowerTerm)
    fr(r) = isone(denominator(r)) ? string(numerator(r)) : "$(numerator(r))/$(denominator(r))"
    e = g.s + (g.issin ? 2 : 1)
    a = e / 2
    return print(
        io, string(g.c) == "1" ? "" : "($(g.c))*", (g.issin && !isone(g.b)) ? "($(fr(g.b)))*" : "", g.var, "^(", fr(e), ")/(", fr(e),
        ")*₁F₂(", fr(a), "; ", g.issin ? "3/2" : "1/2", ", ", fr(a + 1), "; -", fr(g.b^2 / 4), "*", g.var, "^2)"
    )
end
function trigpower_value(g::TrigPowerTerm, a::Number)
    c = term_value(g.c, g.var, a)
    x = float(real(a))
    e = Float64(g.s) + (g.issin ? 2 : 1)
    b = Float64(g.b)
    z = -b^2 * x^2 / 4
    v = x^e / e * pFq((e / 2,), (g.issin ? 1.5 : 0.5, e / 2 + 1), z)
    return c * (g.issin ? b * v : v)
end
rs_value(g::TrigPowerTerm, xk::String, a) = trigpower_value(g, a)
rs_value_continuous(g::TrigPowerTerm, xk::String, a::Real) = trigpower_value(g, a)
depends_on(g::TrigPowerTerm, yk::String) = g.var == yk

function try_trig_power(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    nums, rest = Any[], Any[]
    syms = Any[]                                        # symbolic exponents: an Expr pFq term
    for (t, sg) in gamma_summands(f)
        cs, sq, trig, ssym = Any[], Ref(Q(0)), Any[], Any[]
        ok = trig_factors!(t, xk, 1, cs, sq, trig, ssym)
        if !ok || length(trig) != 1 || (isempty(ssym) && isone(denominator(sq[])))
            push!(rest, sg == 1 ? t : mk(b0, :*, b0.lift(-1), t))
            continue
        end
        issin, bq = trig[1]
        cf = Any[e == 1 ? u : mk(b0, :/, b0.lift(1), u) for (u, e) in cs]
        sg == 1 || pushfirst!(cf, b0.lift(-1))
        c = isempty(cf) ? b0.lift(1) : length(cf) == 1 ? cf[1] : mk(b0, :*, cf...)
        # sin(-bx) = -sin(bx), cos(-bx) = cos(bx)
        if bq < 0
            bq = -bq
            issin && (c = mk(b0, :*, b0.lift(-1), c))
        end
        if isempty(ssym)
            push!(nums, TrigPowerTerm(c, sq[], bq, issin, xk))
        else
            b0.x isa Symbol || return nothing           # (other term types: through Expr, `special_fallback`)
            sts = Any[e == 1 ? u : mk(b0, :*, b0.lift(-1), u) for (u, e) in ssym]
            push!(sts, cterm(b0, sq[] + (issin ? 2 : 1)))
            et = mk(b0, :+, sts...)                     # s + 1 (cos) or s + 2 (sin)
            half = mk(b0, :/, et, b0.lift(2))
            z = mk(b0, :*, cterm(b0, -bq^2 / 4), mk(b0, :^, b0.x, b0.lift(2)))
            pf = Expr(:call, :pFq, Expr(:tuple, half), Expr(:tuple, issin ? 3 // 2 : 1 // 2, mk(b0, :+, half, b0.lift(1))), z)
            fs = Any[mk(b0, :/, mk(b0, :^, b0.x, et), et), pf]
            string(c) == "1" || pushfirst!(fs, c)
            issin && !isone(bq) && insert!(fs, 1, cterm(b0, bq))
            push!(syms, mk(b0, :*, fs...))
        end
    end
    (isempty(nums) && isempty(syms)) && return nothing
    E = isempty(syms) ? b0.lift(0) : length(syms) == 1 ? syms[1] : mk(b0, :+, syms...)
    if !isempty(rest)
        F = risch_integrate(length(rest) == 1 ? rest[1] : mk(b0, :+, rest...), x; build = build, lift = lift, verify = verify)
        F isa IntegralWithRootSums ? (append!(nums, F.rootsums); E = mk(b0, :+, E, F.elementary)) : (E = mk(b0, :+, E, F))
    end
    return isempty(nums) ? E : IntegralWithRootSums(E, nums, xk)
end
# factors of a product: constants (cs), x^s (sq), sin/cos(b x) with b ∈ ℚ (trig); false if another factor
function trig_factors!(t, xk, sign, cs, sq, trig, ssym)
    has_x(t, xk) || (push!(cs, (t, sign)); return true)
    string(t) == xk && (sq[] += sign; return true)
    safe_iscall(t) || return false
    args = arguments(t)
    n = opname(operation(t))
    n === :* && return all(a -> trig_factors!(a, xk, sign, cs, sq, trig, ssym), args)
    if n === :/ && length(args) == 2
        return trig_factors!(args[1], xk, sign, cs, sq, trig, ssym) && trig_factors!(args[2], xk, -sign, cs, sq, trig, ssym)
    end
    rp = radical_parts(t)
    (rp !== nothing && string(rp[2]) == xk) && (sq[] += sign * rp[1]; return true)
    if n === :^ && length(args) == 2 && string(args[1]) == xk
        e = leaf_rational(args[2])
        if e === nothing
            has_x(args[2], xk) && return false
            push!(ssym, (args[2], sign))                # a symbolic exponent
        else
            sq[] += sign * Q(e)
        end
        return true
    end
    if n in (:sin, :cos) && length(args) == 1 && sign == 1
        u = try
            parse_rational(args[1], xk)
        catch
            nothing
        end
        (u !== nothing && isone(u.den) && degree(u.num) == 1 && iszero(u.num.c[1])) || return false
        push!(trig, (n === :sin, u.num.c[2]))
        return true
    end
    return false
end

# Q eᵛ with the exponentials of each summand of Q merged into eᵛ: (x - 1)eˣ e^(-x²) as x e^(x - x²) - e^(x - x²),
# whose erf terms step SF finds (eˣ e^(-x²) is two exponentials there)
function times_exp(b0::Builder, Q, ex)
    v = exp_arg(ex)            # (not arguments(ex)[1]: a SymJ exp(u) is ℯ^u, arguments [ℯ, u]; SymPy #27586)
    ss = (safe_iscall(Q) && opname(operation(Q)) === :+) ? arguments(Q) : Any[Q]
    ts = Any[]
    for s in ss
        args, rest = Any[v], Any[]
        for (t, e) in product_factors!(Any[], s, 1)
            w = exp_arg(t)
            if w !== nothing
                push!(args, e == 1 ? w : mk(b0, :*, b0.lift(e), w))
            else
                push!(rest, e == 1 ? t : mk(b0, :^, t, b0.lift(e)))
            end
        end
        E = mk(b0, :exp, length(args) == 1 ? v : mk(b0, :+, args...))
        push!(ts, isempty(rest) ? E : mk(b0, :*, rest..., E))
    end
    return length(ts) == 1 ? ts[1] : mk(b0, :+, ts...)
end

# Q as λ e + R, with e = erf(u) and λ free of x (nothing for a part that is zero)
function erf_multiple(b0::Builder, Q, e, xk::String)
    es, en, eu = string(e), opname(operation(e)), arguments(e)[1]
    # erf(v) with v = u, compared at two points (Expr writes erf(sqrt(1)*x) for erf(x)); a wrong match would
    # show in the numeric check of try_erf's answer
    function same(t)
        string(t) == es && return true
        (isnode(t) && opname(operation(t)) === en && length(arguments(t)) == 1) || return false
        v = arguments(t)[1]
        ev = numeric_evaluator(xk, v, eu)
        return try
            all(x0 -> isapprox(ev(v, x0), ev(eu, x0); rtol = 1.0e-12), (0.37, 1.21))
        catch
            false
        end
    end
    λs, Rs = Any[], Any[]
    for (t, sg) in gamma_summands(Q)
        facs = Any[]
        flat(u) = (isnode(u) && opname(operation(u)) === :*) ? foreach(flat, arguments(u)) : push!(facs, u)
        flat(t)
        j = findfirst(same, facs)
        rest = Any[facs[i] for i in eachindex(facs) if i != j]
        c = isempty(rest) ? b0.lift(sg) : mk(b0, :*, b0.lift(sg), rest...)
        if j !== nothing && !any(u -> depends_on(u, xk), rest)
            push!(λs, c)
        else
            push!(Rs, sg == 1 ? t : mk(b0, :*, b0.lift(-1), t))
        end
    end
    sm(v) = isempty(v) ? nothing : length(v) == 1 ? v[1] : mk(b0, :+, v...)
    isempty(λs) && return nothing, Q
    return sm(λs), sm(Rs)
end

# ∫ c·erf(ax + b) = c (x + b/a) erf(ax + b) + c e^(-(ax+b)²)/(a√π); erfi: c (x + b/a) erfi(ax + b) - c e^((ax+b)²)/(a√π)
# (by parts). With a factor A(x) free of erf (SymPy #29909, eˣ erf x), by parts with Q = ∫ A:
#   ∫ A erf(u) = Q erf(u) - (2a/√π) ∫ Q e^(-u²),   erfi: Q erfi(u) - (2a/√π) ∫ Q e^(u²)
# when Q is elementary (no RootSum) and the second integral is found (erf terms: step SF). A sum of such terms and
# terms free of erf; nothing when f has another use of erf, or a part is refused.
function try_erf(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    haserf(t) = isnode(t) && (opname(operation(t)) in (:erf, :erfi) || any(haserf, arguments(t)))
    haserf(f) || return nothing
    # (by parts twice at most: ∫ Q e^(-u²) can be ∫ erf(v) e^(-w²) again, and then the first integral, SymPy #19846)
    ERF_DEPTH[] >= 2 && return nothing
    ERF_DEPTH[] += 1
    return try
        try_erf_parts(f, x, haserf; build = build, lift = lift, verify = verify)
    finally
        ERF_DEPTH[] -= 1
    end
end

# step EB: ∫ A·Ei(g) by parts, Q = ∫ A (Q = x for A = 1): Q Ei(g) - ∫ Q g′ eᵍ/g, since Ei(g)′ = g′ eᵍ/g (∫ Ei(log x) =
# x Ei(log x) - Ei(2 log x), the logarithmic integral; SymPy #7000). A sum of such terms (one Ei factor each) and terms free
# of Ei; nothing when Ei occurs otherwise or a part is refused. Shares step ER's depth (by parts twice at most).
# (also Si, Ci, Shi, Chi: F(g)′ = g′ h(g)/g, h = exp, sin, cos, sinh, cosh; ∫ Ci(x) = x Ci(x) - sin x, SymPy #5741)
const EB_FUNS = Dict(
    :expinti => :exp, :Ei => :exp, :sinint => :sin, :Si => :sin, :cosint => :cos, :Ci => :cos,
    :sinhint => :sinh, :Shi => :sinh, :coshint => :cosh, :Chi => :cosh
)
function try_ei(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    hasei(t) = isnode(t) && (haskey(EB_FUNS, opname(operation(t))) || any(hasei, arguments(t)))
    hasei(f) || return nothing
    ERF_DEPTH[] >= 2 && return nothing
    xk = string(x)
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    ERF_DEPTH[] += 1
    return try
        terms, rest = Any[], Any[]
        for (t, sg) in gamma_summands(f)
            if !hasei(t)
                push!(rest, sg == 1 ? t : mk(b0, :*, b0.lift(-1), t))
                continue
            end
            pfs = product_factors!(Any[], t, 1)
            ei = findall(((u, _),) -> hasei(u), pfs)
            (length(ei) == 1 && pfs[ei[1]][2] == 1) || return nothing
            e = pfs[ei[1]][1]
            (haskey(EB_FUNS, opname(operation(e))) && length(arguments(e)) == 1) || return nothing
            facs = Any[k == 1 ? u : mk(b0, :^, u, b0.lift(k)) for (u, k) in pfs]
            g = arguments(e)[1]
            depends_on(g, xk) || return nothing
            others = [u for u in facs if u !== e]
            cs = [u for u in others if !depends_on(u, xk)]
            xs = [u for u in others if depends_on(u, xk)]
            Qt = isempty(xs) ? b0.x : risch_integrate(
                    length(xs) == 1 ? xs[1] : mk(b0, :*, xs...), x;
                    build = build, lift = lift, verify = verify
                )
            Qt isa IntegralWithRootSums && return nothing
            dg = term_deriv(b0, g, xk)
            dg === nothing && return nothing
            h = EB_FUNS[opname(operation(e))]
            H = risch_integrate(mk(b0, :/, mk(b0, :*, Qt, dg, mk(b0, h, g)), g), x; build = build, lift = lift, verify = verify)
            H isa IntegralWithRootSums && return nothing
            tt = mk(b0, :+, mk(b0, :*, Qt, e), mk(b0, :*, b0.lift(-1), H))
            c = isempty(cs) ? (sg == 1 ? nothing : b0.lift(-1)) : mk(b0, :*, b0.lift(sg), cs...)
            push!(terms, c === nothing ? tt : mk(b0, :*, c, tt))
        end
        if !isempty(rest)
            F = risch_integrate(length(rest) == 1 ? rest[1] : mk(b0, :+, rest...), x; build = build, lift = lift, verify = verify)
            F isa IntegralWithRootSums && return nothing
            push!(terms, F)
        end
        G = length(terms) == 1 ? terms[1] : mk(b0, :+, terms...)
        (verify && !numeric_antiderivative(f, G, xk)) && throw(RischError("internal check failed: Ei by parts"))
        G
    catch err
        (err isa RischNotImplemented || err isa NotElementary) || rethrow()
        nothing
    finally
        ERF_DEPTH[] -= 1
    end
end

# ∫ erf(u) κ e^w (u linear, w quadratic in x) when κ e^w is not a constant times erf(u)′ ∝ e^(-u²) (w + u² not
# constant; erfi: w - u²): not elementary, even over K(erf u). With θ = erf(u) a primitive over K = ℚ(x, e^w, e^(-u²)),
# an antiderivative in K(θ) is c θ² + A θ + B (c constant, A, B ∈ K): A′ = κ e^w - 2c θ′, so ∫ (κ e^w - c′ e^(-u²)) ∈ K.
# The exponents w and -u² differ by a non-constant, so each term must have its own antiderivative in K (the Risch
# equations of distinct exponentials are separate), and ∫ κ e^w with w quadratic has none
function erf_gaussian_mismatch(xs, u, isf::Bool, xk::String, b0::Builder)
    length(xs) == 1 || return false
    t = xs[1]
    w = nothing
    if isnode(t) && opname(operation(t)) === :exp && length(arguments(t)) == 1
        w = arguments(t)[1]
    elseif isnode(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && is_e_const(arguments(t)[1])
        w = arguments(t)[2]
    end
    w === nothing && return false
    quad(v) = try
        T, el = build_tower(v, xk)
        (isempty(T.levels) && isone(el.den)) ? degree(el.num) : -1
    catch err
        (err isa RischNotImplemented || err isa RischError) || rethrow()
        -1
    end
    quad(w) == 2 || return false
    u2 = mk(b0, :^, u, b0.lift(2))
    d = quad(isf ? mk(b0, :+, w, u2) : mk(b0, :+, w, mk(b0, :*, b0.lift(-1), u2)))
    return d > 0                                              # (d = 0: a constant multiple, erf(u)²/2; -1: undecided)
end

function try_erf_parts(f, x, haserf; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    terms, rest = Any[], Any[]
    nsum = length(gamma_summands(f))
    for (t, sg) in gamma_summands(f)
        if !haserf(t)
            push!(rest, sg == 1 ? t : mk(b0, :*, b0.lift(-1), t))
            continue
        end
        facs = Any[]
        flat(u) = (isnode(u) && opname(operation(u)) === :*) ? foreach(flat, arguments(u)) : push!(facs, u)
        flat(t)
        es = [u for u in facs if haserf(u)]
        length(es) == 1 || return nothing
        e = es[1]
        (opname(operation(e)) in (:erf, :erfi) && length(arguments(e)) == 1) || return nothing
        cs = [u for u in facs if u !== e]
        xs = [u for u in cs if depends_on(u, xk)]       # A(x)
        any(haserf, xs) && return nothing
        cs = [u for u in cs if !depends_on(u, xk)]
        u = arguments(e)[1]
        T, ue = try                                     # a x + b, a and b constants (parameters allowed)
            build_tower(u, xk)
        catch err
            (err isa RischNotImplemented || err isa RischError) || rethrow()
            return nothing
        end
        (isempty(T.levels) && isone(ue.den) && degree(ue.num) == 1) || return nothing
        a, b = ue.num.c[2], ue.num.c[1]
        bc = Builder(b0.build, b0.lift, b0.x, T.consts)
        isf = opname(operation(e)) === :erf
        c = isempty(cs) ? (sg == 1 ? nothing : b0.lift(-1)) : mk(b0, :*, b0.lift(sg), cs...)
        ex = mk(b0, :exp, isf ? mk(b0, :*, b0.lift(-1), mk(b0, :^, u, b0.lift(2))) : mk(b0, :^, u, b0.lift(2)))
        if !isempty(xs)
            # (f this one summand: another one with erf(u) could combine with it)
            (nsum == 1 && erf_gaussian_mismatch(xs, u, isf, xk, b0)) && throw(
                NotElementary(
                    "∫ erf(u) e^w with w quadratic, e^w not a constant times erf(u)′: no elementary antiderivative (over K(erf u))"
                )
            )
            A = length(xs) == 1 ? xs[1] : mk(b0, :*, xs...)
            tt = try
                Qt = risch_integrate(A, x; build = build, lift = lift, verify = verify)
                Qt isa IntegralWithRootSums && return nothing
                # Q = λ erf(u) + R (A = c e^(-u²), SymPy #27586: erf(x) e^(-x²)): ∫ λ erf(u) erf(u)′ = λ erf(u)²/2 by
                # hand, since ∫ Q e^(-u²) would be the integral asked for again
                λ, R = erf_multiple(b0, Qt, e, xk)
                k = mk(b0, :/, isone(a) ? b0.lift(2) : mk(b0, :*, b0.lift(2), cterm(bc, a)), mk(b0, :sqrt, b0.lift(π)))
                parts = Any[mk(b0, :*, Qt, e)]
                λ === nothing || push!(parts, mk(b0, :*, b0.lift(-1 // 2), λ, mk(b0, :^, e, b0.lift(2))))
                if R !== nothing
                    H = risch_integrate(times_exp(b0, R, ex), x; build = build, lift = lift, verify = verify)
                    H isa IntegralWithRootSums && return nothing
                    push!(parts, mk(b0, :*, b0.lift(-1), k, H))
                end
                length(parts) == 1 ? parts[1] : mk(b0, :+, parts...)
            catch err
                (err isa RischNotImplemented || err isa NotElementary) || rethrow()
                return nothing
            end
            push!(terms, c === nothing ? tt : mk(b0, :*, c, tt))
            continue
        end
        xb = iszero(b) ? b0.x : mk(b0, :+, b0.x, cterm(bc, b / a))
        q = mk(b0, :/, ex, isone(a) ? mk(b0, :sqrt, b0.lift(π)) : mk(b0, :*, cterm(bc, a), mk(b0, :sqrt, b0.lift(π))))
        tt = mk(b0, :+, mk(b0, :*, xb, e), isf ? q : mk(b0, :*, b0.lift(-1), q))
        push!(terms, c === nothing ? tt : mk(b0, :*, c, tt))
    end
    isempty(terms) && return nothing
    if !isempty(rest)
        F = risch_integrate(length(rest) == 1 ? rest[1] : mk(b0, :+, rest...), x; build = build, lift = lift, verify = verify)
        F isa IntegralWithRootSums && return nothing
        push!(terms, F)
    end
    G = length(terms) == 1 ? terms[1] : mk(b0, :+, terms...)
    # the parts are checked as integrals of what they were given, not the sum as an integral of f: an integrand
    # built wrongly for the second integral (exp(x + ℯ) for SymJ's ℯ^x, SymPy #27586) passed. Checked numerically
    (verify && !numeric_antiderivative(f, G, xk)) && throw(RischError("internal check failed: erf by parts"))
    return G
end

# step UR: exponentials of polynomials in 1/x (SymPy #5376: ∫ e^(1/x²) = x e^(1/x²) - √π erfi(1/x)), not elementary in x,
# where u = 1/x gives -∫ f(1/u)/u² du with exp of a polynomial in u (the Gaussian step: e^(u²)/u² by parts to erfi). Every
# exp argument must be a polynomial in 1/x without a constant-free positive power of x; for x ≠ 0. The answer or nothing.
function integrate_reciprocal_exp(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    args = Any[]
    # (and sin, cos, sinh, cosh of polynomials in 1/x: cos(a + b/x²)/x⁴, sample 1575, Fresnel integrals in u)
    trig_arg(t) = (opname(operation(t)) in (:sin, :cos, :sinh, :cosh) && length(arguments(t)) == 1) ? arguments(t)[1] : nothing
    walk(t) = isnode(t) ? (
            (w = exp_arg(t); w === nothing && (w = trig_arg(t)); w !== nothing && depends_on(w, xk) && push!(args, w));
            foreach(walk, arguments(t))
        ) : nothing
    walk(f)
    isempty(args) && return nothing
    for w in args
        T, el = try
            build_tower(w, xk)
        catch err
            (err isa RischNotImplemented || err isa RischError || err isa NeedComplex) || rethrow()
            return nothing
        end
        isempty(T.levels) || return nothing
        k = degree(el.den)
        # a polynomial in 1/x: denominator c xᵏ, k ≥ 1, numerator of degree ≤ k
        (k >= 1 && is_monomial(el.den) && degree(el.num) <= k) || return nothing
    end
    b0 = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    inv_u = mk(b0, :/, b0.lift(1), b0.x)
    sub(t) = isnode(t) ? term_rebuild(b0, t, Any[sub(a) for a in arguments(t)]) : (string(t) == xk ? inv_u : t)
    g = mk(b0, :*, b0.lift(-1), sub(f), mk(b0, :^, b0.x, b0.lift(-2)))
    G = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        return nothing
    end
    G isa IntegralWithRootSums && return nothing
    return tidy_terms(b0, subst_answer(G, sub, b0), xk)            # (1/(1/x) as x)
end

# step SN: ∫ A·F(u) not elementary, F ∈ {erf, erfi, Ei, Si, Ci, Shi, Chi}, A ∈ C(x), u ∈ C(x) not constant, when ∫ A is not
# rational (∫ erf(y)/y, ∫ Ci(x)/x; SymPy #5326, #5741). F(u)′ lies in K = C(x)(e^(±u), e^(-u²), …) with no part free of
# those exponentials, F(u) is a primitive over K, and an elementary ∫ A F(u) would be c F² + A₁ F + B with A₁ ∈ K,
# A₁′ = A - 2c F(u)′ (Liouville; logs of K only add to B): the part of A₁ free of the exponentials has derivative A, so
# ∫ A ∈ C(x). Throws NotElementary when f is A·F(u) and ∫ A has logs, atans or a RootSum; else nothing (the by-parts
# steps take the rational case).
const SN_FUNS = (:erf, :erfi, :expinti, :Ei, :sinint, :cosint, :Si, :Ci, :sinhint, :coshint, :Shi, :Chi)
function special_rational_nonelementary(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    isF(t) = isnode(t) && opname(operation(t)) in SN_FUNS && length(arguments(t)) == 1
    hasF(t) = isF(t) || (isnode(t) && any(hasF, arguments(t)))
    hasF(f) || return nothing
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    # a sum (also N/D with N a sum, SymJ's (-Ci(π² z) + log π)/z + …, SymPy #5741): the summands with the one F(u)
    # as Σ Aᵢ F(u), the rest integrated alone; if ∫ rest is elementary, ∫ f is iff ∫ (Σ Aᵢ) F(u) is
    flat(t) = (ts = additive_terms(bd, t); isempty(ts) ? Any[t] : reduce(vcat, (flat(a) for a in ts)))
    summands = flat(f)
    Fterm, As, rest = nothing, Any[], Any[]
    for t in summands
        if !hasF(t)
            push!(rest, t)
            continue
        end
        # (a unary minus off the factors: -Ci(π² z)/z)
        pfs = Any[]
        for (b, k) in product_factors!(Any[], t, 1)
            while isnode(b) && opname(operation(b)) === :- && length(arguments(b)) == 1
                b = arguments(b)[1]
                isodd(k) && push!(pfs, (bd.lift(-1), 1))
            end
            push!(pfs, (b, k))
        end
        js = findall(((b, _),) -> hasF(b), pfs)
        (length(js) == 1 && isF(pfs[js[1]][1]) && pfs[js[1]][2] == 1) || return nothing
        Fj = pfs[js[1]][1]
        Fterm === nothing && (Fterm = Fj)
        string(Fj) == string(Fterm) || return nothing
        as = Any[k == 1 ? b : mk(bd, :^, b, bd.lift(k)) for (i, (b, k)) in enumerate(pfs) if i != js[1]]
        push!(As, isempty(as) ? bd.lift(1) : length(as) == 1 ? as[1] : mk(bd, :*, as...))
    end
    F = Fterm
    u = arguments(F)[1]
    rat(t) = try
        T, el = build_tower(t, xk)
        isempty(T.levels) ? el : nothing
    catch err
        (err isa RischNotImplemented || err isa RischError || err isa NeedComplex) || rethrow()
        nothing
    end
    ue = rat(u)
    (ue === nothing || (degree(ue.num) <= 0 && degree(ue.den) <= 0)) && return nothing      # (u not constant)
    A = length(As) == 1 ? As[1] : mk(bd, :+, As...)
    depends_on(A, xk) || return nothing                 # (∫ c F(u): by parts)
    rat(A) === nothing && return nothing
    Qt = try
        risch_integrate(A, x; build = build, lift = lift, verify = verify)
    catch err
        (err isa RischNotImplemented || err isa NotElementary) || rethrow()
        return nothing
    end
    rational = !(Qt isa IntegralWithRootSums) && rat(Qt) !== nothing
    rational && return nothing
    if !isempty(rest)                                   # (∫ rest must be elementary for the conclusion)
        R = try
            risch_integrate(length(rest) == 1 ? rest[1] : mk(bd, :+, rest...), x; build = build, lift = lift, verify = verify)
        catch err
            (err isa RischNotImplemented || err isa NotElementary) || rethrow()
            return nothing
        end
        R isa IntegralWithRootSums && return nothing
    end
    throw(NotElementary("∫ A·$(opname(operation(F)))(u) with A, u rational and ∫ A not rational: no elementary antiderivative (Liouville)"))
end

# step XR: K·exp(c + a x² + b/x²), K and c free of x, a and b rational of one sign (SymPy audit,
# risch-erf-rational-argument-missing: ∫ e^(-x² - 1/x²)). With A = |a|, B = |b|, s = sign(a):
#   A x² + B/x² = (√A x - √B/x)² + 2√(AB) = (√A x + √B/x)² - 2√(AB), and 1 = ((√A + √B/x²) + (√A - √B/x²))/(2√A),
# whose halves are the derivatives of √A x ∓ √B/x, so
#   ∫ e^(-(A x² + B/x²)) = √π/(4√A) (e^(-2√(AB)) erf(√A x - √B/x) + e^(2√(AB)) erf(√A x + √B/x)),
#   ∫ e^(A x² + B/x²)    = √π/(4√A) (e^(2√(AB)) erfi(√A x - √B/x) + e^(-2√(AB)) erfi(√A x + √B/x)).
# The answer, or nothing.
function integrate_exp_x2_inv_x2(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    fs = product_factors!(Any[], f, 1)
    ie = findall(((t, e),) -> e == 1 && exp_arg(t) !== nothing && depends_on(exp_arg(t), xk), fs)
    length(ie) == 1 || return nothing
    any(((t, _),) -> depends_on(t, xk), fs[[i for i in eachindex(fs) if i != ie[1]]]) && return nothing
    w = exp_arg(fs[ie[1]][1])
    T, el = try
        build_tower(w, xk)
    catch err
        (err isa RischNotImplemented || err isa RischError || err isa NeedComplex) || rethrow()
        return nothing
    end
    (isempty(T.levels) && ctype(T) === Q) || return nothing
    # w = (b + c x² + a x⁴)/(d x²)
    D, N = el.den, el.num
    (degree(D) == 2 && is_monomial(D) && degree(N) == 4 && iszero(N.c[2]) && iszero(N.c[4])) || return nothing
    d = lc(D)
    b, c, a = N.c[1] / d, N.c[3] / d, N.c[5] / d
    (sign(a) == sign(b) && !iszero(b)) || return nothing
    s = Int(sign(a))
    A, B = abs(a), abs(b)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    lq(q) = isinteger(q) ? bd.lift(Int(q)) : bd.lift(q)
    sq(q) = (r = rat_sqrt(q); r === nothing ? mk(bd, :sqrt, lq(q)) : lq(r))
    sA, sB = sq(A), sq(B)
    r2 = rat_sqrt(A * B)
    two_sab = r2 === nothing ? mk(bd, :*, bd.lift(2), mk(bd, :sqrt, lq(A * B))) : lq(2 * r2)
    neg(t) = mk(bd, :*, bd.lift(-1), t)
    one_(q) = rat_sqrt(q) !== nothing && isone(rat_sqrt(q))
    X = one_(A) ? bd.x : mk(bd, :*, sA, bd.x)
    Y = mk(bd, :/, one_(B) ? bd.lift(1) : sB, bd.x)
    fn = s < 0 ? :erf : :erfi
    e1, e2 = s < 0 ? (neg(two_sab), two_sab) : (two_sab, neg(two_sab))
    t1 = mk(bd, :*, mk(bd, :exp, e1), mk(bd, fn, mk(bd, :+, X, neg(Y))))
    t2 = mk(bd, :*, mk(bd, :exp, e2), mk(bd, fn, mk(bd, :+, X, Y)))
    K = Any[e == 1 ? t : mk(bd, :^, t, bd.lift(e)) for (i, (t, e)) in enumerate(fs) if i != ie[1]]
    iszero(c) || push!(K, mk(bd, :exp, lq(c)))
    pref = mk(bd, :/, mk(bd, :sqrt, bd.lift(π)), one_(A) ? bd.lift(4) : mk(bd, :*, bd.lift(4), sA))
    return mk(bd, :*, K..., pref, mk(bd, :+, t1, t2))
end

# step EN: the generalized exponential integral Ei(n, z) = Eₙ(z) = ∫₁^∞ e^(-z t)/tⁿ dt (Rubi's ExpIntegralE) for an
# integer n, in e^(-z), powers of z and the one-argument Ei: E₋ₖ(z) = k! e^(-z) Σ_{j=0}^k z^(j-k-1)/j! (k ≥ 0, elementary),
# E₁(z) = -Ei(-z) (on z > 0; elsewhere it differs by a constant, iπ), Eₙ₊₁(z) = (e^(-z) - z Eₙ(z))/n. Nothing when f has
# no such Ei (Ei(-1, a + b x), sample 2945)
function rewrite_ei_order(f, x, build, lift)
    @nospecialize f x
    has_ei2(t) = safe_iscall(t) && !isempty(arguments(t)) &&
        ((opname(operation(t)) === :Ei && length(arguments(t)) == 2) || any(has_ei2, arguments(t)))
    has_ei2(f) || return nothing
    found = Ref(false)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    neg(t) = mk(bd, :*, bd.lift(-1), t)
    function En(n::Int, z)
        ez = mk(bd, :exp, neg(z))
        if n <= 0
            k = -n
            ts = Any[mk(bd, :*, bd.lift(factorial(big(k)) // factorial(big(j))), mk(bd, :^, z, bd.lift(j - k - 1))) for j in 0:k]
            return mk(bd, :*, ez, length(ts) == 1 ? ts[1] : mk(bd, :+, ts...))
        end
        # Eₙ(z) = (-z)ⁿ⁻¹/(n-1)! (-Ei(-z)) + e^(-z)/(n-1)! Σ_{k=0}^{n-2} (n-k-2)! (-z)ᵏ, as a sum
        c = 1 // factorial(big(n - 1))
        ts = Any[
            mk(
                bd, :*, bd.lift(-c * (-1)^(n - 1)), n == 1 ? mk(bd, :Ei, neg(z)) :
                    mk(bd, :*, mk(bd, :^, z, bd.lift(n - 1)), mk(bd, :Ei, neg(z)))
            ),
        ]
        for k in 0:(n - 2)
            ck = c * factorial(big(n - k - 2)) * (-1)^k
            push!(ts, mk(bd, :*, bd.lift(ck), k == 0 ? ez : mk(bd, :*, mk(bd, :^, z, bd.lift(k)), ez)))
        end
        return length(ts) == 1 ? ts[1] : mk(bd, :+, ts...)
    end
    # a product with a sum factor that has Ei, distributed (x (e^(-z) + z Ei(-z)) is refused as a product)
    issum(t) = safe_iscall(t) && opname(operation(t)) === :+
    function dist(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        args = Any[dist(a) for a in arguments(t)]
        if opname(operation(t)) === :*
            j = findfirst(a -> issum(a) && (has_op(a, :Ei) || has_op(a, :expinti)), args)
            if j !== nothing
                rest = Any[a for (i, a) in enumerate(args) if i != j]
                return mk(bd, :+, (dist(mk(bd, :*, s, rest...)) for s in arguments(args[j]))...)
            end
        end
        return term_rebuild(bd, t, args)
    end
    function rw(t)
        safe_iscall(t) && !isempty(arguments(t)) || return t
        args = Any[rw(a) for a in arguments(t)]
        if opname(operation(t)) === :Ei && length(args) == 2
            n = leaf_rational(args[1])
            if n !== nothing && isinteger(n) && abs(n) <= 20
                found[] = true
                return En(Int(n), args[2])
            end
        end
        return all(i -> args[i] === arguments(t)[i], eachindex(args)) ? t : term_rebuild(bd, t, args)
    end
    g = rw(f)
    return found[] ? dist(g) : nothing
end
