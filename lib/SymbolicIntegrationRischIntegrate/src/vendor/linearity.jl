# ---------------------------------------------------------------------------
# Step LS: ∫ Σ tᵢ = Σ ∫ tᵢ, tried when the whole integrand failed: the terms can need different routes
# (∫ 1/x + (1 + 1/x)/(x + log x)^(3/2): log x, then u = x + log x; Rubi 219). A quotient N/D with N a sum
# is split as Σ Nᵢ/D (Rubi 220). Terms with the same radicals stay together (the radical-free ones of Rubi 220
# sum to 1/x); each group is integrated as usual, and a group that fails gives up.
# Step EP: (bʷ)^r = b^(w r) for a positive constant base b (b ∈ ℚ, ℯ) or exp(w)^r = exp(w r), before the
# integrand is parsed ((3^(3x))^(1/4) = 3^(3x/4), Rubi 1533). Also (C^s)ⁿ = C^(s n) for an integer n, over a
# product or quotient (∏ bᵢ)ⁿ = ∏ bᵢⁿ, so a radicand with even powers of a radical is seen as rational
# (√(1 - (x/√(1 - x²))²), from ∫ asin(x/√(1 - x²)) by parts; Rubi 265).
# ---------------------------------------------------------------------------

const INV_FNS = (:atan, :acot, :asin, :acos, :asec, :acsc, :asinh, :acosh, :atanh, :acoth, :acsch, :asech)

function additive_terms(bd::Builder, f)
    safe_iscall(f) || return Any[]
    n, args = opname(operation(f)), arguments(f)
    # (nested sums and differences flattened: Expr writes t₁ - t₂ + t₃ as (t₁ - t₂) + t₃, SymPy #27374)
    neg(t) = mk(bd, :*, bd.lift(-1), t)
    parts(t) = (safe_iscall(t) && (opname(operation(t)) === :+ || (opname(operation(t)) === :- && length(arguments(t)) == 2))) ?
        additive_terms(bd, t) : Any[t]
    n === :+ && return Any[p for a in args for p in parts(a)]
    n === :- && length(args) == 2 && return Any[parts(args[1])..., (neg(p) for p in parts(args[2]))...]
    if n === :/ && length(args) == 2
        ts = additive_terms(bd, args[1])
        return Any[mk(bd, :/, t, args[2]) for t in ts]
    end
    # the same quotient written as a product N·D⁻¹ (SymJ's (1/2)·y⁻¹·(log(y + 1) - log(1 - y)), SymPy #10851): one
    # factor a sum, another with a negative exponent
    if n === :*
        fs = product_factors!(Any[], f, 1)
        issum(t) = safe_iscall(t) && (opname(operation(t)) === :+ || (opname(operation(t)) === :- && length(arguments(t)) == 2))
        js = findall(((t, e),) -> e == 1 && issum(t), fs)
        # (a denominator that is not a radical: split over (a + b acos(c x))/√(d - c²d x²), the two integrals took six
        # times as long as the whole, sample 2344)
        # (a constant denominator is split: d⁻¹ (e cos y)^(7/2) (a + a sin y) after step AL's y = c + d x is refused
        # whole and integrated term by term, sample 1326; 2344 stays at 30 s with only the radical excluded. Not a sum
        # with an inverse trigonometric or hyperbolic function, a + b acos x: by parts on b acos x alone ran for
        # minutes where the whole was refused at once and the outer route took 5 s, sample 2343)
        xk = string(bd.x)
        length(js) == 1 || return Any[]
        j = js[1]
        den(xdep) = any(((t, e),) -> e < 0 && radical_parts(t) === nothing && depends_on(t, xk) == xdep, fs)
        (den(true) || (den(false) && !has_op_in(fs[j][1], INV_FNS))) || return Any[]
        rest = Any[e == 1 ? t : mk(bd, :^, t, bd.lift(e)) for (i, (t, e)) in enumerate(fs) if i != j]
        return Any[mk(bd, :*, t, rest...) for t in parts(fs[j][1])]
    end
    return Any[]
end

function try_sum_split(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    SUM_SPLIT[] < 2 || return nothing
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    ts = additive_terms(bd, f)
    length(ts) >= 2 || return nothing
    # the terms grouped by the radicals they have (the radical-free ones together: in Rubi 220 only their sum
    # is elementary); single terms when there is one group
    groups = Dict{String, Vector{Any}}()
    for t in ts
        k = join(sort!([string(u) * "^" * string(e) for (e, u) in collect_radicals(t, xk)]), ",")
        push!(get!(groups, k, Any[]), t)
    end
    if length(groups) >= 2
        ts = Any[length(g) == 1 ? g[1] : mk(bd, :+, g...) for g in values(groups)]
    end
    SUM_SPLIT[] += 1
    Fs = try
        Any[risch_integrate(t, x; build = build, lift = lift, verify = verify) for t in ts]
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        nothing
    finally
        SUM_SPLIT[] -= 1
    end
    Fs === nothing && return nothing
    els = Any[F isa IntegralWithRootSums ? F.elementary : F for F in Fs]
    E = length(els) == 1 ? els[1] : mk(bd, :+, els...)
    any(F -> F isa IntegralWithRootSums, Fs) || return E
    return IntegralWithRootSums(E, Any[rs for F in Fs if F isa IntegralWithRootSums for rs in F.rootsums], xk)
end

# f with (bʷ)^r written b^(w r) (see the header), or nothing if there is none
function merge_exp_powers(f, x, build, lift)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    changed = false
    function walk(t)
        safe_iscall(t) || return t
        args = arguments(t)
        isempty(args) && return t
        if opname(operation(t)) === :^ && length(args) == 2 && (
                n = leaf_rational(args[2]); n !== nothing &&
                    isone(denominator(n)) && abs(n) > 1
            )
            B = args[1]
            rq = radical_parts(B)
            if rq !== nothing && depends_on(rq[2], xk)  # (C^s)ⁿ = C^(s n)
                changed = true
                e = rq[1] * n
                C = walk(rq[2])
                return isone(e) ? C : mk(bd, :^, C, cterm(bd, e))
            end
            if safe_iscall(B) && opname(operation(B)) in (:*, :/) && has_x_radical(B, xk)   # (∏ bᵢ)ⁿ = ∏ bᵢⁿ
                changed = true
                return term_rebuild(bd, B, Any[walk(mk(bd, :^, b, args[2])) for b in arguments(B)])
            end
        end
        rp = radical_parts(t)
        if rp !== nothing
            r, B = rp
            if safe_iscall(B) && depends_on(B, xk)
                bop, bargs = opname(operation(B)), arguments(B)
                if bop === :exp && length(bargs) == 1
                    changed = true
                    return mk(bd, :exp, mk(bd, :*, cterm(bd, r), walk(bargs[1])))
                elseif bop === :^ && length(bargs) == 2 && !depends_on(bargs[1], xk) &&
                        (is_e_const(bargs[1]) || (q = leaf_rational(bargs[1]); q !== nothing && q > 0))
                    changed = true
                    return mk(bd, :^, bargs[1], mk(bd, :*, cterm(bd, r), walk(bargs[2])))
                end
            end
        end
        nargs = Any[walk(a) for a in args]
        # (unchanged: t itself, not rebuilt; SymEngine has no operation for lambertw(x))
        return all(i -> nargs[i] === args[i], eachindex(args)) ? t : term_rebuild(bd, t, nargs)
    end
    g = walk(f)
    # a term type that keeps its own form for powers (Giac writes C^(2/3) as (C^(1/3))^2) gives f back:
    # no change, or the integrator would rewrite it again without end
    return changed && string(g) != string(f) ? g : nothing
end
has_x_radical(t, xk::String) = !isempty(collect_radicals(t, xk))
