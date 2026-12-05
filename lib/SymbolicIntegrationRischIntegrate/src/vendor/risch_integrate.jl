# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
"""
    risch_integrate(f, x; build = nothing, lift = nothing, verify = true, signs = (), sign = nothing, timeout = Inf)

The antiderivative of the term `f` in the variable `x` (the function behind [`integrate`](@ref)).
`build` and `lift` control how the answer is built as a term; `verify = false` skips the final
check of the answer by differentiation (every answer is checked by default). Returns a term, or an
[`IntegralWithRootSums`](@ref); throws [`NotElementary`](@ref) or [`RischNotImplemented`](@ref).

`timeout` (seconds) limits the whole call, the answer's check and every retry and nested integral included; past
it the call throws [`TimedOut`](@ref), which (like `RischNotImplemented`) means no answer and no decision, never
`NotElementary`. The deadline is checked between steps and in the polynomial gcd and resultant loops, so a call can
run past it by the length of one step that cannot be divided (rarely more than a few seconds over a field of several
parameters). The time includes compilation: the first calls in a session, or the first on a new route, are slow.

Some forms depend on the sign of an expression in the parameters (symbols other than `x`): `atan`
or `log`, which square root. Signs can be given, as in GruntzLimit, by `signs`: pairs `c => s`, with
`c` a parameter or an expression in the parameters written like `f`, and `s` one of `:positive`,
`:negative` or `:nonzero`. GruntzLimit's `:zero`, `:nonnegative` and `:nonpositive` are an
`ArgumentError`: a zero value is a special case of the parameters, which is not treated. The sign of an expression is then taken from a fact about a rational multiple of it, from
the signs of its terms, or from a product of the facts' expressions. More generally, `sign(p)` is
called with the expression `p`, a term built like the answer, and returns `1`, `-1`, `0` or
`nothing` (undecided); it is asked before `signs`. It is also asked about the argument `w` of each
logarithm `c log(w)` in the answer (an expression in `x`, on the caller's domain): for `-1` the
answer has `log(-w)`, real there. Otherwise `log(w)` stays, complex where `w < 0` (it differs from a
real antiderivative by a constant there, as in Mathematica's answers). Undecided signs are taken with the `k`-th
parameter (alphabetically) set to `k`, or to `-k` when that parameter is known to be negative.
A `0` for an expression that is not identically zero is a special case of the parameters, not
treated (`RischNotImplemented`).

```julia
risch_integrate(:(1/(x^2 + a)), :x; signs = Dict(:a => :negative))
```
"""
Base.@nospecializeinfer function risch_integrate(
        @nospecialize(f), @nospecialize(x); build = nothing, lift = nothing,
        verify::Bool = true, signs = (), sign = nothing, timeout::Real = Inf
    )
    # the outermost call: a state of its own (concurrent calls, SymPy #10450), with the deadline of `timeout`
    # (a nested call's `timeout` is ignored: it runs in the time that remains)
    # (and its answer's radicals of u² - 1 for acosh(u) written as √(u - 1) √(u + 1), step AB)
    if CALL_STATE[] === nothing
        (timeout isa Real && !isnan(timeout) && timeout >= 0) ||
            throw(ArgumentError("risch_integrate: timeout must be a nonnegative number of seconds, got $timeout"))
        return in_call_state() do
            s = call_state()
            s.limit = Float64(timeout)
            # (in ns from now, on the monotonic clock; a limit beyond ~570 years is none)
            s.deadline = (isfinite(timeout) && timeout < 1.8e10) ? time_ns() + round(UInt64, 1.0e9 * Float64(timeout)) : typemax(UInt64)
            acosh_branch_radicals(
                f, risch_integrate(
                    f, x; build = build, lift = lift, verify = verify, signs = signs,
                    sign = sign
                ), x, build, lift
            )
        end
    end
    check_deadline()
    if !isempty(signs)                                                 # step SO
        F = SignFacts(signs)
        g = sign === nothing ? (p -> facts_sign(F, p)) : (p -> (s = sign(p); s === nothing ? facts_sign(F, p) : s))
        return risch_integrate(f, x; build = build, lift = lift, verify = verify, sign = g)
    end
    if sign !== nothing
        o = SignOracle(
            sign, build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift,
            x, Dict{Any, Union{Int, Nothing}}()
        )
        return try
            Base.ScopedValues.with(SIGN_ORACLE => o) do
                F = risch_integrate(f, x; build = build, lift = lift, verify = verify)
                F isa IntegralWithRootSums ? F : oracle_real_logs(F, Builder(o.build, o.lift, x), string(x), o)
            end
        catch err
            err isa SignOracleZero ? throw(RischNotImplemented(err.msg)) : rethrow()
        end
    end
    # step BR (even quartics over a parameter field by the roots of the quadratic in x²) only as a last resort: its
    # form has √w₋ with w₋ < 0 at real parameter values where a later step finds a real form (SymPy round 9, step PS).
    # An outermost answer with a RootSum, or a refusal, is tried again with step BR on when the first attempt met a
    # quartic it takes (with a parameter in the integrand: over opaque constants √2, √3 alone, SymPy #26502, the
    # RootSum is real where √w₋ is not)
    if RISCH_DEPTH[] == 0 && BR_STAGE[] == 0 && has_param_not_i(f, string(x))
        BR_STAGE[] = 1
        BR_SEEN[] = false
        F = try
            risch_integrate(f, x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented && BR_SEEN[]) || (BR_STAGE[] = 0; rethrow())
            e
        end
        if F isa Exception || (F isa IntegralWithRootSums && BR_SEEN[])
            BR_STAGE[] = 2
            F2 = try
                risch_integrate(f, x; build = build, lift = lift, verify = verify)
            catch e
                (e isa RischNotImplemented || e isa NotElementary || e isa RischError) || (BR_STAGE[] = 0; rethrow())
                nothing
            end
            BR_STAGE[] = 0
            (F2 === nothing || F2 isa IntegralWithRootSums) || return F2
            F isa Exception && throw(F)
        end
        BR_STAGE[] = 0
        return F
    end
    # step PR's answers with a RootSum (a parameter radical whose RootSum step PS cannot scale away) only as a last
    # resort: an outermost answer that used one is tried again with them deferred, and an answer without a RootSum is
    # kept (atan(a x)/(c + d x²)^(7/2), samples 2385/2386: by parts used such a RootSum, whose logs took the wrong
    # branch at some parameter values; another route gives an elementary answer)
    if RISCH_DEPTH[] == 0 && !PR_DEFER[] && !PR_OUTER[]
        PR_OUTER[] = true
        PR_ROOTSUM[] = false
        F = try
            risch_integrate(f, x; build = build, lift = lift, verify = verify)
        finally
            PR_OUTER[] = false
        end
        if F isa IntegralWithRootSums && PR_ROOTSUM[]
            PR_DEFER[] = true
            F2 = try
                risch_integrate(f, x; build = build, lift = lift, verify = verify)
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            finally
                PR_DEFER[] = false
            end
            (F2 === nothing || F2 isa IntegralWithRootSums) || return F2
        end
        return F
    end
    # step HZ: with an opaque constant radical, the outermost answer evaluated numerically; a hidden zero (a denominator that vanishes identically
    # by a relation the field does not know, √(-1/n²)² = -1/n² for an opaque constant radical: sample 2228)
    # shows as an answer orders of magnitude larger than the integrand at generic points, and is refused
    if verify && RISCH_DEPTH[] == 0 && !OUTER_CHECK[] && has_opaque_radical(f, string(x))
        OUTER_CHECK[] = true
        F = try
            risch_integrate(f, x; build = build, lift = lift, verify = verify)
        finally
            OUTER_CHECK[] = false
        end
        (F isa IntegralWithRootSums || !hidden_zero(f, F, string(x))) && return F
        # step TZ: sin, cos of a + b log(c xⁿ) with b n = i r, r rational, as powers of x (samples 2228, 2230, 2232)
        G = integrate_trig_log_imag(f, x; build = build, lift = lift, verify = verify)
        G === nothing || return G
        # step SE: a parameter p under a square root √p written as s², √p = s (sample 2843)
        G = integrate_param_square(f, x; build = build, lift = lift, verify = verify)
        G === nothing || return G
        throw(
            RischNotImplemented(
                "the answer has a denominator that vanishes identically (a relation between constants that the field does not know)"
            )
        )
    end
    check_leaves(f, string(x))                                         # step WR
    # step RQ: a radical factor (c V)^e of f whose parameter factor c has a sign that is not proven is K V^e, K =
    # (c V)^e/V^e constant on intervals (step RK's split), before any step takes c^e out of it at the parameter
    # values' signs ((b sec x)^(5/2) = b^(5/2) sec^(5/2) x for b > 0 only): the answer holds for all generic signs
    # (not with i: radicals of a ± i a tan L go to steps TS, TQ, whose own factor M is sign-free, by a faster route)
    # (nor inside step IP, whose parameter ⅈ is i)
    if has_param(f, string(x)) && !has_imag_unit(f) && !IMAG_PARAM[] && !isempty(collect_radicals(f, string(x)))
        gK = split_radicand_content(f, x, string(x), build, lift; undecided = true)
        if gK !== nothing
            bq = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
            r = try
                scale_answer(bq, gK[2], risch_integrate(gK[1], x; build = build, lift = lift, verify = verify))
            catch e
                # refused: f term by term as written (step LS; (a + b asin(c x))/((d + c d x)^(5/2) √(f - c f x)) as
                # a quotient splits, the product K-form does not; sample 2306), each term through step RQ again
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                try_sum_split(f, x; build = build, lift = lift, verify = verify)
            end
            r === nothing || return r
            # (else f by the usual route: √(a²/(a² - x²)) = a asin(x/a) by step KV, whose K-form was refused)
        end
    end
    # step LR: log(u^e) = e log u for 0 < e ≤ 1 (principal branches: Im(e log u) ∈ (-π, π]): log(√((cos t - cos x)² +
    # (sin t - sin x)²)) went through the radical fallbacks for minutes (SymPy #6382)
    let g = log_of_roots(f, x, build, lift)
        g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    end
    # step EN: Ei(n, z) for an integer n in e^(-z), powers of z and Ei(-z)
    let g = rewrite_ei_order(f, x, build, lift)
        g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    end
    # step CI: an answer to an integrand with i in it, checked numerically (complex values) in the outermost call:
    # a step that writes the real part of its answer, for a real integrand only, would drop the imaginary part
    if verify && RISCH_DEPTH[] == 0 && !CI_CHECK[] && has_imag_unit(f)
        CI_CHECK[] = true
        F = try
            risch_integrate(f, x; build = build, lift = lift, verify = verify)
        catch e
            # a step over ℚ(i) whose output is written in real form (radicals of a + i a tan(c + d x), steps PM, PB:
            # 34 problems of the stratified scan) refuses the integrand; its other routes were slower still (> 15 min)
            (e isa RischError && startswith(e.msg, "a non-real constant")) || rethrow()
            # (e^(i a z²): a Gaussian with a symbolic coefficient, step GS, SymPy #5547)
            g = integrate_gaussian_scaled(f, x; build = build, lift = lift, verify = verify)
            # (a radical of a hyperbolic function beside i, √(a + √-1 a csch(c + d x)): step PR refused it over ℚ(i)
            # before the radical fallbacks' step HI; sample 2630 as the scan writes i)
            g === nothing && (g = integrate_imag_hyperbolic(f, x; build = build, lift = lift, verify = verify))
            g === nothing && throw(
                RischNotImplemented(
                    "a step for real integrands reached a non-real constant of the integrand " *
                        "with the imaginary unit (no complex form of that step)"
                )
            )
            g
        finally
            CI_CHECK[] = false
        end
        (F isa IntegralWithRootSums || numeric_antiderivative(f, F, string(x))) || throw(
            RischError(
                "internal check failed: the answer to an integrand with the imaginary unit does not differentiate back"
            )
        )
        return F
    end
    RISCH_DEPTH[] += 1
    try
        r = integrate_direct(f, x; build = build, lift = lift, verify = verify)
        # a RootSum over a parameter field: a homogeneous f scales to ℚ (step PS)
        if r isa IntegralWithRootSums && any(t -> t isa TermRootSum, r.rootsums) && has_param(f, string(x))
            r2 = integrate_param_scaled(f, x; build = build, lift = lift, verify = verify)
            r2 === nothing || return r2
        end
        # a RootSum for a binomial denominator xⁿ + c: x = |c|^(1/n) u (step BN)
        if r isa IntegralWithRootSums
            r2 = integrate_binomial_scaled(f, x; build = build, lift = lift, verify = verify)
            r2 === nothing || return r2
        end
        # a RootSum for a denominator of several squarefree factors: the partial fractions alone (step SF)
        if r isa IntegralWithRootSums
            r2 = integrate_squarefree_split(f, x; build = build, lift = lift, verify = verify)
            r2 === nothing || return r2
        end
        # a RootSum for a sum: term by term (step LS), kept when it has fewer RootSums (a1/(V - b) - a2/(V² + 2bV - b²)
        # - a3/V, SymPy #15726: the residue polynomial of the whole factors over ℚ(a1, a2, a3, b), which is not found;
        # each term alone gives logs)
        if r isa IntegralWithRootSums
            r2 = try
                try_sum_split(f, x; build = build, lift = lift, verify = verify)
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            end
            nrs(F) = F isa IntegralWithRootSums ? length(F.rootsums) : 0
            (r2 !== nothing && nrs(r2) < nrs(r)) && return r2
        end
        r
    catch e
        # the term type has no method for a special function of the answer: through Expr, the special terms
        # evaluated numerically
        if e isa MethodError && any(fn -> e.f === fn, SPECIAL_FNS) && !(f isa Expr)
            return integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
        end
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        # step TQ's final refusal of a radicand of degree 3 or 4 in tan L with a parameter: no other route
        (e isa RischNotImplemented && (startswith(e.msg, TAN_ELLIPTIC_MSG) || startswith(e.msg, TAN_SYMBOLIC_MSG))) && throw(e)
        if e isa NotElementary && startswith(e.msg, TAN_SYMBOLIC_NE)    # (decided in t = tan L)
            # not elementary, but sinᵖ cosʳ with symbolic exponents: ₂F₁ (step HS; cot^m tan^n, (b tan⁴ L)^p, samples
            # 1746, 1892)
            if HYP_ANSWERS[]
                g = trig_symbolic_or_fallback(f, x; build = build, lift = lift, verify = verify)
                g === nothing || return g
            end
            throw(e)
        end
        # a factor that is a sum of atans, refused whole (atan(4x) and atan(2x) as two levels of one tower): term by
        # term, (1/x)(atan(4x) - atan(2x)) as SymJ writes it (SymPy #17058; the expanded sum gives Ti₂ terms)
        # an exp of a constant met inside an exp's argument ((1 - e^(-c y))(1 - e^(-c (x - y))) in y, SymPy #15648:
        # e^(-c (x - y)) = e^(-c x) e^(c y)): each exp's argument split into its parts with and without y (step EK)
        # radicals of log x: x = eᵘ (step LU)
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg)
            r = integrate_log_radicals(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
            # √(a + b asinh(c x)), √(a + b log(V)): w = √(a + b A) (step SQ), before the radical steps rewrite asinh
            r = try_sqrt_atom(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # step NE: u = d + e x + f √(a + b x + c x²) with f² c = e² (Rubi 1.3.2)
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg)
            r = integrate_nested_euler(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # step GU: u = x/√R for an even quartic R (pseudo-elliptic integrands over the parameters)
        if e isa RischNotImplemented && (occursin("radical of a non-rational expression", e.msg) || startswith(e.msg, "radicals of"))
            r = integrate_quartic_goursat(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # step QS: 1/Q with Q quadratic over the parameters, partial fractions over its roots (elementary answers only)
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg) && USUB_DEPTH[] < 2
            r = integrate_quadratic_split(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # step LV: u = p + q x for a written linear p + q x, on the refusal of residues over too many parameters;
        # step QS for a quadratic radicand on that refusal too (samples 927, 930). Both in the outermost call only,
        # outside integration by parts (in the suite, step QS on the parts of an inverse trig integrand ran for an hour)
        rp_top = e isa RischNotImplemented && startswith(e.msg, "residues of a denominator") && RISCH_DEPTH[] == 1 && !PARTS[]
        if rp_top
            r = integrate_linear_var(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        if rp_top && USUB_DEPTH[] < 2
            r = integrate_quadratic_split(f, x; build = build, lift = lift, verify = verify, quad_rad = true)
            r === nothing || return r
        end
        # step RX: a radicand Σ cᵢ x^(sᵢ) with symbolic sᵢ, a rational power of x taken out (elementary answers only:
        # K R with a RootSum R is evaluated as Re(K R), wrong for K not real)
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg)
            gK = split_radicand_xpower(f, x, string(x), build, lift)
            if gK !== nothing
                bq = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
                r = try
                    G = risch_integrate(gK[1], x; build = build, lift = lift, verify = verify)
                    G isa IntegralWithRootSums ? nothing : scale_answer(bq, gK[2], G)
                catch e2
                    (e2 isa RischNotImplemented || e2 isa NotElementary) || rethrow()
                    nothing
                end
                r === nothing || return r
            end
        end
        if e isa RischNotImplemented && startswith(e.msg, "exp of the constant")
            r = integrate_rewritten_expr(
                f, x, (fe, xs) -> split_exp_constants(fe, xs, expr_build, identity), EK_ACTIVE;
                build = build, lift = lift, verify = verify
            )
            r === nothing || return r
        end
        # step XK: a symbolic power of a base with a constant factor, (e x)^(n - 1) = K x^(n - 1)
        if e isa RischNotImplemented && startswith(e.msg, "exp of the constant")
            gK = split_symbolic_power_content(f, x, build, lift)
            if gK !== nothing
                bq = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
                r = try
                    # (an elementary answer only: K is not real for c < 0, and K times a RootSum is evaluated as
                    # Re(K R), which drops Im(K) R′; sample 555 at c < 0)
                    G = risch_integrate(gK[1], x; build = build, lift = lift, verify = verify)
                    G isa IntegralWithRootSums ? nothing : scale_answer(bq, gK[2], G)
                catch e2
                    (e2 isa RischNotImplemented || e2 isa NotElementary) || rethrow()
                    nothing
                end
                r === nothing || return r
            end
        end
        # (and in every occurrence: (c V)^s = κ V^s with κ a symbol, a power inside a sum)
        if e isa RischNotImplemented && startswith(e.msg, "exp of the constant")
            r = integrate_power_content(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # step LK: the constants of A + B log(c Π Vⱼ^kⱼ) as one symbol K (samples 1231-1233)
        if e isa RischNotImplemented && startswith(e.msg, "more than $MAX_CONSTS transcendental constants")
            r = integrate_log_content(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
            # then once with up to MAX_CONSTS_WIDE constants (log(e ((a + b x)/(c + d x))ⁿ)²/(f + g x)⁴, sample 1218:
            # step LG; LK first, as the wider field took minutes on x log(e ((a + b x)/(c + d x))ⁿ)/(f + g x + h x²))
            if !WIDE_CONSTS[] && !LK_ACTIVE[]                 # (not inside step LK: sample 1252)
                WIDE_CONSTS[] = true
                try
                    return risch_integrate(f, x; build = build, lift = lift, verify = verify)
                finally
                    WIDE_CONSTS[] = false
                end
            end
        end
        # step XA: x^(r + L) as x^r x^L
        if e isa RischNotImplemented && startswith(e.msg, "exp of a rational multiple of a logarithm")
            r = integrate_rewritten_expr(
                f, x, (fe, xs) -> split_power_rational_part(fe, xs), XA_ACTIVE;
                build = build, lift = lift, verify = verify, rootsums = true
            )
            r === nothing || return r
        end
        if e isa RischNotImplemented && startswith(e.msg, "not decided with atan in the tower")
            r = distribute_sum_factor(f, x, string(x), n -> n in (:atan, :acot); build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # step CI: a generator of the tower that is not real (atan(w) with w not real: x² atan(c + (1 + ic) tan(bx + a)),
        # SymPy #26509) has no real form, whatever the route; by parts takes it out (step AP), else the refusal stands
        # (the substitutions below ran for minutes over ℚ(i)(a, b, c, cos a, sin a), each refused the same way)
        if e isa RischNotImplemented && occursin("neither real nor exp(i·real)", e.msg)
            g = integrate_split_complex_exps(f, x; build = build, lift = lift, verify = verify)   # exp(α + iβ) (step EC)
            g === nothing || return g
        end
        if e isa RischNotImplemented && occursin("no real form", e.msg) && has_imag_unit(f)
            g = integrate_gaussian_trig(f, x; build = build, lift = lift, verify = verify)   # e^(-x² + 2ix) (step GT)
            g === nothing || return g
            g = try_parts(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
            throw(e)
        end
        if e isa NotElementary
            # xⁿ e^(α x² + β x + δ) with sin, cos of linear arguments: erf of a complex shift (step GT)
            g = integrate_gaussian_trig(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
            g = integrate_gaussian_scaled(f, x; build = build, lift = lift, verify = verify)   # c z², c symbolic (GS)
            g === nothing || return g
            # x² cos(a + b x²): step GT over a constant field of parameters (step GQ)
            g = integrate_gaussian_symbolic(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
            # cos((a + b x)/(c + d x)) = cos(b/d + ρ/(c + d x)), f^(a + b/x) = f^a f^(b/x) (step AN)
            g = integrate_normalized_args(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
        end
        g = try
            # x·R(sin, cos): Clausen's function (step CL); logʲ(x) L(w x)/x, L = atan, log or li2: polylogarithms
            # by parts (step LP, before step AT: ∫ atan(x)/x = Ti₂(x), not eight Clausen terms); atan(u): u = tan t
            # (step AT), else by parts (step AP)
            g1 = e isa NotElementary ? try_x_trig(f, x; build = build, lift = lift, verify = verify) : nothing
            g1 === nothing && (g1 = try_log_polylog(f, x; build = build, lift = lift, verify = verify))
            # P(x) R(e^(kx)) by parts, Q = ∫ R (step XP: x/(eˣ - 1) with Li₂)
            (g1 === nothing && e isa NotElementary) && (g1 = try_poly_exp_parts(f, x; build = build, lift = lift, verify = verify))
            # P(x) R(e^(η x)) with residues polynomial in x: Li_{j+1}(θ/r) in complex form (step PX: ∫ x/(a + b sin x))
            (g1 === nothing && e isa NotElementary) && (g1 = try_exp_polylog(f, x; build = build, lift = lift, verify = verify))
            # an exp of log x: x = eᵘ (step LU, exp(-log²x) a Gaussian in u)
            (g1 === nothing && e isa NotElementary) && (g1 = integrate_log_radicals(f, x; build = build, lift = lift, verify = verify, inexp = true))
            # exponentials of polynomials in 1/x: u = 1/x (step UR, e^(1/x²) with erfi)
            (g1 === nothing && e isa NotElementary) && (g1 = integrate_reciprocal_exp(f, x; build = build, lift = lift, verify = verify))
            # exp(c + a x² + b/x²), a b > 0: two erf (erfi) terms (step XR, e^(-x² - 1/x²))
            (g1 === nothing && e isa NotElementary) && (g1 = integrate_exp_x2_inv_x2(f, x; build = build, lift = lift, verify = verify))
            g1 === nothing && (g1 = try_atan_subst(f, x; build = build, lift = lift, verify = verify))
            # Lambert's W(x): x = w eʷ (step LW)
            # half-integer powers of a + b A, A = log, asin, acos, asinh, acosh, W: w = √(a + b A) (step SQ)
            (g1 === nothing && e isa NotElementary) && (g1 = try_sqrt_atom(f, x; build = build, lift = lift, verify = verify))
            g1 === nothing && e isa RischNotImplemented && (g1 = try_lambertw(f, x; build = build, lift = lift, verify = verify))
            g1 === nothing ? try_parts(f, x; build = build, lift = lift, verify = verify) : g1
        catch e2
            # (raised here, inside the catch, these miss the special-function fallback above)
            (e2 isa MethodError && any(fn -> e2.f === fn, SPECIAL_FNS) && !(f isa Expr)) || rethrow()
            integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
        end
        g === nothing || return g
        # Σ sₖ(x) logᵏ(α x + β) whose logarithmic part needs other logarithms: Li_{l+2}(v/K) in complex form, after
        # every route to a real form (step LG)
        if e isa NotElementary
            g = try
                g1 = try_log_powers(f, x; build = build, lift = lift, verify = verify)
                # atanh(u), acoth(u), u ∈ ℚ(x) a Möbius map: u = tanh t, coth t, then step PX (step HT)
                g1 === nothing ? try_atanh_subst(f, x; build = build, lift = lift, verify = verify) : g1
            catch e2
                # (a term type without polylog: through Expr, the polylog terms evaluated numerically)
                (e2 isa MethodError && any(fn -> e2.f === fn, SPECIAL_FNS) && !(f isa Expr)) || rethrow()
                integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
            end
            g === nothing || return g
        end
        if e isa NotElementary && HYP_ANSWERS[]           # xᵐ(α + βxⁿ)^q, sinᵖ cosʳ, symbolic exponents: ₂F₁ (step HS)
            g = try
                g1 = try_binomial_symbolic(f, x; build = build, lift = lift, verify = verify)
                g1 === nothing && (g1 = try_trig_symbolic(f, x; build = build, lift = lift, verify = verify))
                # e^(ax) R(cos bx, sin bx): Re ₂F₁(k, s; s + 1; E/r) (step EH)
                g1 === nothing ? try_exp_trig_hyp(f, x; build = build, lift = lift, verify = verify) : g1
            catch e2
                (e2 isa MethodError && any(fn -> e2.f === fn, SPECIAL_FNS) && !(f isa Expr)) || rethrow()
                integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
            end
            g === nothing || return g
        end
        if e isa NotElementary && HYP_ANSWERS[]           # xˢ e^(bx+d): incomplete gamma (phase 6, H3)
            g = try_gamma(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
            g = try_gamma_log(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
            g = try_trig_power(f, x; build = build, lift = lift, verify = verify)   # xˢ sin, cos (H4)
            g === nothing || return g
        elseif e isa NotElementary                        # x^(p/q)/log x: Ei, not a hypergeometric answer
            g = try_gamma_log(f, x; build = build, lift = lift, verify = verify, hyp = false)
            g === nothing || return g
        end
        r = try_usub(f, x; build = build, lift = lift, verify = verify)    # step US
        r === nothing || return r
        r = try_nested_radical(f, x; build = build, lift = lift, verify = verify)   # nested radicals (step NS)
        r === nothing || return r
        r = try_const_scaling(f, x; build = build, lift = lift, verify = verify)   # … over ℚ(√d) (step CS)
        r === nothing || return r
        r = try_pair_radical(f, x; build = build, lift = lift, verify = verify)   # √(g + c₁), √(g + c₂) (step PP)
        r === nothing || return r
        r = try_reciprocal(f, x; build = build, lift = lift, verify = verify)   # u = x + s/x (step RC)
        r === nothing || return r
        r = try_tower_radical(f, x; build = build, lift = lift, verify = verify)   # √ of a tower element (step RY)
        r === nothing || return r
        r = try_sum_split(f, x; build = build, lift = lift, verify = verify)   # term by term (step LS)
        r === nothing || return r
        # (also a radical refused beside an inverse trig function: (a + b asec(c x)) x (d + e x²)^(3/2) in y = asec(c x)
        # gave √(d + e sec²y/c²), while each term goes by parts; samples 2429, 2439)
        if e isa RischNotImplemented && (
                occursin("symbolic constants", e.msg) || occursin("transcendental constants", e.msg) ||
                    (
                    occursin("radical of a non-rational expression", e.msg) &&
                        any(op -> has_op(f, op), (:asin, :acos, :asec, :acsc, :atan, :acot))
                )
            )
            r = split_param_sum(f, x; build = build, lift = lift, verify = verify)   # a sum factor term by term (SP)
            r === nothing || return r
        end
        # x^m h(xⁿ) with radicals: u = xⁿ (step CB, Chebyshev's binomials; outermost call)
        if e isa RischNotImplemented && occursin("radical", e.msg) && RISCH_DEPTH[] == 1
            r = integrate_monomial_power_subst(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # a radical refused for its radicand: a parameter factor of every summand taken out, (a + a sin x)^e =
        # a^e (1 + sin x)^e for a > 0 (step RK; last, and in the outermost call only, so that the routes that
        # already work are not changed: a substitution refused inside, step AL or US, leaves the next one its chance)
        # Then radicals of trigonometric functions of one linear argument by t = tan(L/2) (step HT).
        # Last, two or more square roots merged into one, the answer times σ = ±1 (step RM), and the same again.
        # a radicand with the imaginary unit: i as a parameter (step IP)
        # a radical of c·x^p, p symbolic: (c x^p)^e/x^(p e) constant for x > 0 (step RS)
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg)
            r = integrate_symbolic_power_radical(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg) && RISCH_DEPTH[] == 1 &&
                has_imag_unit(f)
            # hyperbolic functions beside i: trigonometric ones of i L (step HI)
            r = integrate_imag_hyperbolic(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
            r = integrate_imag_param(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg) && RISCH_DEPTH[] == 1
            # √(c₀(1 ± sin L)) as σ c₀ cos L/√(c₀(1 ∓ sin L)), then u = sin L (step SA), before step HT's tan(L/2)
            r = integrate_half_sine_radicals(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
            # radicals linear in sec L times cos L first (step SS)
            r = integrate_sec_half_sine_radicals(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
            r = try
                radicand_fallbacks(f, x; build = build, lift = lift, verify = verify)
            catch e2
                (e2 isa RischNotImplemented || e2 isa NotElementary) || rethrow()
                # Σ xᵏ gₖ by parts, the gₖ radicals of trigonometric functions (step PX)
                px = try_poly_radical_parts(f, x; build = build, lift = lift, verify = verify)
                px === nothing || return px
                # not elementary after step HT (sin^(7/2) cos^(3/2), an elliptic integral): step HS's ₂F₁ first
                (e2 isa NotElementary && HYP_ANSWERS[]) || rethrow()
                g = trig_symbolic_or_fallback(f, x; build = build, lift = lift, verify = verify)
                g === nothing && rethrow()
                g
            end
            # an answer with RootSums (step HT: √tan(L)/√(2 - 3 tan L), sample 1826, a quartic RootSum in
            # tan(L/2)) waits for step RM, whose closed form (logs and atans) is preferred
            (r === nothing || r isa IntegralWithRootSums) || return r
            r_rs = r
            # (after step RK's parameter factors, which a merged radicand (a + a sec x) cos x would hide)
            fkK = split_radicand_content(f, x, string(x), build, lift)
            fk, Kk = fkK === nothing ? (nothing, nothing) : fkK
            m = merge_square_roots(fk === nothing ? f : fk, x, string(x), build, lift)
            if m !== nothing
                g, σ = m
                r = try
                    risch_integrate(g, x; build = build, lift = lift, verify = verify)
                catch e2
                    (e2 isa RischNotImplemented || (r_rs !== nothing && e2 isa NotElementary)) || rethrow()
                    try
                        radicand_fallbacks(g, x; build = build, lift = lift, verify = verify)
                    catch e3
                        (r_rs !== nothing && (e3 isa RischNotImplemented || e3 isa NotElementary)) || rethrow()
                        nothing
                    end
                end
                if r !== nothing && !(r_rs !== nothing && r isa IntegralWithRootSums)
                    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
                    return scale_answer(bd, Kk, scale_answer(bd, σ, r))
                end
            end
            r_rs === nothing || return r_rs
            r = try_poly_radical_parts(f, x; build = build, lift = lift, verify = verify)   # step PX
            r === nothing || return r
        end
        # sinᵖ cosʳ with a fractional exponent beside a symbolic one (sin^(7/2) cosᵐ), or a term type that keeps
        # sin^(3/2) as a radical: the ₂F₁ of step HS (at any depth: the special-function fallback's Expr call)
        if e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg) && HYP_ANSWERS[]
            g = trig_symbolic_or_fallback(f, x; build = build, lift = lift, verify = verify)
            g === nothing || return g
        end
        # square roots of constants with two or more squarefree parts (√6, √3, √2: SymPy #26502), as opaque constants
        # of the field ℚ(√2, √3, √6) with no relations between them (step SQ)
        # (also beside a transcendental constant, which the field ℚ(i)(√d) of step 10e has no room for: √5 with π,
        # SymPy #24952; not beside a parameter, where step SQ's RootSum answers go unchecked: ∫∫ dx dy/(x³ + y))
        if e isa RischNotImplemented && (
                occursin("different squarefree parts", e.msg) ||
                    (
                    occursin("transcendental constants, but the constant field was fixed", e.msg) &&
                        !has_param(f, string(x))
                )
            ) &&
                !OPAQUE_CONST_RADICALS[]
            r = integrate_opaque_sqrts(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # a constant radical factor beside a parameter and a transcendental constant of the answer (√2 (x + a)² e^(-x²/2),
        # as SymJ writes (x + a)² e^(-x²/2)/√(2π): SymPy #22075): every factor free of x out of the integral (step FX)
        if e isa RischNotImplemented && occursin("transcendental constants, but the constant field was fixed", e.msg)
            r = integrate_free_factors_out(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
        end
        # a u-substitution may have failed only for want of a special function in the term type: once
        # through Expr, keeping the answer when it has special terms
        if !(f isa Expr) && !EXPR_RETRY[]
            EXPR_RETRY[] = true
            r2 = try
                integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
            catch e2
                (e2 isa RischNotImplemented || e2 isa NotElementary) || rethrow()
                nothing
            finally
                EXPR_RETRY[] = false
            end
            (r2 isa IntegralWithRootSums && any(t -> t isa ExprTerm, r2.rootsums)) && return r2
        end
        throw(e)
    finally
        RISCH_DEPTH[] -= 1
    end
end
# a radical of a constant with a parameter (√(-1/n²)), which the tower takes as an opaque constant, or of a negative
# rational number (√(-1/4): ∫ sin(a + √(-1/4) log x)² had 1/(1/4 + √(-1/4)²) = 1/0 in its answer, not refused)
has_opaque_radical(t, xk::String) = safe_iscall(t) && !isempty(arguments(t)) &&
    (
    (
        rp = radical_parts(t); rp !== nothing && !has_x(rp[2], xk) &&
            (has_param(rp[2], xk) || (r = leaf_rational(rp[2]); r !== nothing && r < 0))
    ) || any(a -> has_opaque_radical(a, xk), arguments(t))
)
# step HZ: |G| > 10⁸ max(1, |f|) at two of three generic points where f is finite (parameters at the fixed
# values of `numeric_evaluator`); false when G cannot be evaluated
function hidden_zero(f, G, xk::String)
    ev = numeric_evaluator(xk, f, G)
    big = 0
    for x0 in (0.41, 1.21, 0.27)
        fv, gv = try
            ev(f, x0), ev(G, x0)
        catch
            continue
        end
        isfinite(fv) || continue
        (!isfinite(gv) || abs(gv) > 1.0e8 * max(1.0, abs(fv))) && (big += 1)
    end
    return big >= 2
end
# the integral of g, from a step that only rescales or shifts (steps IT, SL), at the depth of the caller: ∫ c g
# and ∫ g(e + f x) get the outermost call's fallbacks (steps RK, HT, RM) as ∫ g does
function as_outer(fn)
    RISCH_DEPTH[] -= 1
    return try
        fn()
    finally
        RISCH_DEPTH[] += 1
    end
end

# step BP: K (a x + b)^n with an integer |n| > 10_000, K free of x: (a x + b)^(n+1)/(a (n + 1)) by the power rule. The
# tower expands integer powers (capped at 10_000: a dense polynomial of degree n), so these were refused (SymPy #12446:
# x^100000, (2x)^5638654). The base is kept whole: (2x)^5638655/11277310, not 2^5638654 x^5638654 (a 5.6-million-bit
# coefficient, an Int overflow for a term type that evaluates powers of numbers)
const BIG_POWER = 10_000
function integrate_big_power(f, x, build, lift)
    @nospecialize f x
    xk = string(x)
    fs = (safe_iscall(f) && opname(operation(f)) === :*) ? collect(arguments(f)) : Any[f]
    ip = findall(t -> has_x(t, xk), fs)
    length(ip) == 1 || return nothing
    t = fs[ip[1]]
    (safe_iscall(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2) || return nothing
    B, ex = arguments(t)
    n = leaf_rational(ex)
    (n !== nothing && isone(denominator(n)) && abs(n) > BIG_POWER) || return nothing
    n = numerator(n)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    pp = poly_parts(bd, B, xk)
    (pp === nothing || !haskey(pp, 1) || !issubset(keys(pp), (0, 1))) && return nothing
    a = pp[1]
    d = (r = leaf_rational(a); r === nothing ? mk(bd, :*, a, cterm(bd, Q(n + 1))) : cterm(bd, Q(r) * (n + 1)))
    G = mk(bd, :/, mk(bd, :^, B, cterm(bd, Q(n + 1))), d)
    K = Any[fs[i] for i in eachindex(fs) if i != ip[1]]
    return isempty(K) ? G : mk(bd, :*, K..., G)
end

function integrate_direct(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    xk = string(x)
    r = integrate_big_power(f, x, build, lift)        # (a x + b)^n, |n| > 10_000: the power rule (step BP)
    r === nothing || return r
    r = integrate_inverse_compositions(f, x; build = build, lift = lift, verify = verify)   # atanh(tanh(a + b x)) (IC)
    r === nothing || return r
    # h/E(g), E a quadratic with three or more parameters in a function g of x (sec²x/(a + b sin x + c sin²x)): by
    # the roots of E, one symbol for them (step QW; outermost call)
    if RISCH_DEPTH[] == 1
        r = integrate_quartic_split(f, x; build = build, lift = lift, verify = verify, kernel = :fun)
        r === nothing || return r
    end
    g = rewrite_sinc(f, x, build, lift)                # sinc(u) = sin(πu)/(πu), Julia's normalized sinc
    g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    # products of sines and cosines of rational multiples of one frequency over xᵐ (the Borwein integrals): to a sum,
    # each term by parts to Si, Ci (step TX; the tower took exp(i x/45045) for eight factors)
    r = integrate_trig_products(f, x; build = build, lift = lift, verify = verify)
    r === nothing || return r
    g = merge_exp_powers(f, x, build, lift)            # (bʷ)^r = b^(w r), b > 0 constant (step EP)
    g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    if !has_invhyp(f, xk)                              # exp(c log u) = u^c (step XL; atanh, acoth after step AL)
        gσ = rewrite_exp_logs(f, x, build, lift)
        gσ === nothing || return integrate_xl(gσ, x; build = build, lift = lift, verify = verify)
    end
    # f free of x, with a parameter or π, e (erf(a√(R²)/√2)/(R²)^(3/2), SymPy #27374): ∫ f = f x, not through a
    # constant field that may not hold all of f's constants beside √2
    if !has_leaf(f, xk) && (has_symbol(f) || has_pi_e(f))
        bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
        return mk(bd, :*, f, bd.x)
    end
    g = try_erf(f, x; build = build, lift = lift, verify = verify)   # ∫ erf(ax + b) by parts
    g === nothing || return g
    g = try_erf_inputs(f, x; build = build, lift = lift, verify = verify)   # erfc, FresnelS, erf(u)ᵏ (step EF)
    g === nothing || return g
    g = try_ei(f, x; build = build, lift = lift, verify = verify)    # ∫ A Ei(g) by parts (step EB)
    g === nothing || return g
    special_rational_nonelementary(f, x; build = build, lift = lift, verify = verify)   # A·F(u), ∫ A not rational (SN)
    # step IT: a factor free of x containing other symbols comes out, ∫ c g dx = c ∫ g dx (keeps the
    # parameter out of the constant field, and lets an iterated integral see c(y)·RootSum(x))
    cg = split_free_factor(f, x, xk, build, lift)
    if cg !== nothing
        c, g, bd = cg
        G = as_outer(() -> risch_integrate(g, x; build = build, lift = lift, verify = verify))
        leaf_rational(c) == 1 && return G
        G isa IntegralWithRootSums && return IntegralWithRootSums(
            mk(bd, :*, c, G.elementary),
            Any[ScaledRootSum(c, rs) for rs in G.rootsums], G.var
        )
        return mk(bd, :*, c, G)
    end
    g = constant_radicands(f, x, xk, build, lift)      # √(sin²x + cos²x) = √1 (step KR)
    g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    g = distribute_trig_args(f, x, xk, build, lift)    # sin(a (t - x)) = sin(a t - a x) (step TD)
    g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    # a symbolic power of a function of tan L ((a + b tan(e + f x))ᵐ): in t = tan L (step TQ, which takes L = e + f x
    # itself), before step SL and the radical steps, the decision final (t and atan t are elementary, so ∫ is
    # elementary in x iff it is in t; a NotElementary stands)
    if tan_symbolic_power(f, xk)
        r = try
            integrate_tan_radicals(f, x; build = build, lift = lift, verify = verify, radicals = false)
        catch e
            e isa NotElementary && throw(NotElementary(TAN_SYMBOLIC_NE * e.msg))
            e isa RischNotImplemented || rethrow()
            # w = p + q tan L for the power's base (step TN)
            r2 = integrate_tan_linear_power(f, x; build = build, lift = lift, verify = verify)
            r2 === nothing || return r2
            throw(RischNotImplemented(TAN_SYMBOLIC_MSG * " (" * e.msg * ")"))
        end
        r === nothing || return r
    end
    r = integrate_hyp_bioche(f, x; build = build, lift = lift, verify = verify)   # u = cosh L, sinh L (step HB)
    r === nothing || return r
    r = try                                            # sin(e + f x): y = e + f x (step SL)
        integrate_linear_shift(f, x; build = build, lift = lift, verify = verify)
    catch e
        e isa RischNotImplemented || rethrow()         # (refused in y: the addition formulas may still do)
        (occursin("no real form", e.msg) && has_imag_unit(f)) && rethrow()   # (not this one: step CI)
        (startswith(e.msg, TAN_ELLIPTIC_MSG) || startswith(e.msg, TAN_SYMBOLIC_MSG)) && rethrow()   # (nor step TQ's final
        # refusals: step TS2 took minutes)
        # (nor in step BR's first attempt once it met a quartic step BR takes: the retry comes next, with step TS2
        # still after it; sample 1512, sin(c + d x)⁴/(a - b sin(c + d x)⁴)², where step TS2 took a minute to refuse)
        BR_STAGE[] == 1 && BR_SEEN[] && rethrow()
        nothing
    end
    r === nothing || return r
    g = expand_trig_shifts(f, x, xk, build, lift)      # sin(v + a) = sin v cos a + cos v sin a (step TS2)
    g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    has_op(f, :acot) && return risch_integrate(
        rewrite_acot(f, x, build, lift), x; build = build, lift = lift,
        verify = verify
    )     # acot(u) = atan(1/u) (step AC)
    if has_invhyp(f, xk)
        # asinh(c x): y = c x first (step AL); then derivative-divides (∫ asinh(x)/√(1 + x²) = asinh(x)²/2, step
        # US) and A·L by parts (∫ asinh x = x asinh x - √(x² + 1), step AP), so the answer keeps L; else
        # atanh, acoth, asinh, acosh, acsch, asech as logs (step IH)
        # acosh(u) beside a radical of k (u² - 1): the radical in u² - 1, the answer times s = √R/(√(u - 1) √(u + 1)) (step AH)
        if !AH_ACTIVE[] && has_op(f, :acosh)
            m = acosh_radical_ratio(f, x, xk, build, lift)
            if m !== nothing
                g, σ, bd, Qs = m
                AH_ACTIVE[] = true
                r = try
                    rr = risch_integrate(g, x; build = build, lift = lift, verify = verify)
                    rr isa IntegralWithRootSums ? rr : rewrite_acosh_radicals(rr, Qs, xk, bd, acosh_radical_rel(bd, xk))
                catch e
                    (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                    nothing
                finally
                    AH_ACTIVE[] = false
                end
                if r !== nothing
                    r isa IntegralWithRootSums || return mk(bd, :*, σ, r)
                    return IntegralWithRootSums(mk(bd, :*, σ, r.elementary), Any[ScaledRootSum(σ, rs) for rs in r.rootsums], r.var)
                end
            end
        end
        hs = collect_arcs(f, xk; fns = INV_HYP)
        r = try
            isempty(hs) ? nothing : integrate_arcs_scaled(f, x, hs; build = build, lift = lift, verify = verify)
        catch e
            e isa RischNotImplemented || rethrow()
            e
        end
        r === nothing || r isa Exception || return r
        gσ = rewrite_exp_logs(f, x, build, lift)       # exp(c atanh u) = ((1 + u)/(1 - u))^(c/2) (step XL)
        gσ === nothing || return integrate_xl(gσ, x; build = build, lift = lift, verify = verify)
        r isa Exception && throw(r)
        r = try_usub(f, x; build = build, lift = lift, verify = verify)
        r === nothing || return r
        r = try_parts(f, x; build = build, lift = lift, verify = verify)
        r === nothing || return r
        # a factor (a + b L): term by term, each by parts (x √(1 + x²) (a + b asinh x)); else on to the logs
        r = distribute_sum_factor(f, x, xk, n -> n in INV_HYP; build = build, lift = lift, verify = verify)
        r === nothing || return r
        # x only in c xᵏ: the integrand in y = c^(1/k) x, free of c, for a NotElementary first (step SR)
        scaled_refusal(f, x, xk, build, lift, verify)
        # half-integer powers of a + b asinh(u), acosh(u): w = √(a + b A) before the logs (step SQ)
        r = try_sqrt_atom(f, x; build = build, lift = lift, verify = verify)
        r === nothing || return r
        return risch_integrate(rewrite_invhyp(f, x, build, lift), x; build = build, lift = lift, verify = verify)
    end
    arcs = collect_arcs(f, xk)                  # asin / acos: substitution u = sin t / cos t (step AS)
    if !isempty(arcs)
        r = integrate_arcs_scaled(f, x, arcs; build = build, lift = lift, verify = verify)   # asin(a x): y = a x (AL)
        r === nothing || return r
        return try
            integrate_arcsin(f, x, arcs; build = build, lift = lift, verify = verify)
        catch e
            # asin/acos of a tower element (acos(eᵗ log t)): by parts over the sum (step AM)
            (e isa RischNotImplemented && startswith(e.msg, "asin/acos of")) || rethrow()
            # √(a + b asin(±1 + d x²)): w = √(a + b A) with x by half angles (step SQ)
            r = try_sqrt_atom(f, x; build = build, lift = lift, verify = verify)
            r === nothing || return r
            r = try_parts_sum(f, x; build = build, lift = lift, verify = verify)
            r === nothing && throw(e)
            r
        end
    end
    rads = collect_radicals(f, xk)
    # step KV: one radicand κ/V, κ > 0 rational, V of degree ≥ 2 over ℚ: (κ/V)^e = κ^e V^(-e) where V > 0 (where the radical
    # is real). The route through √(κ/V) wrote ∫ √(16/(1 - x²)) as 8 atan(…/x), whose derivative is right but which jumps
    # by 8π at x = 0; through 4/√(1 - x²) it is 4 asin x (SymPy audit, risch-antiderivative-atan-jump-real-line)
    # (outermost call only: a κ/V rewrite deeper made sample 1880 run for hours, round 17)
    let g = RISCH_DEPTH[] == 1 ? constant_over_poly_radicand(f, x, xk, rads, build, lift) : nothing
        g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
    end
    if isempty(rads) && has_param(f, xk)               # a power of one parameter quadratic: linearity (step PL)
        r = integrate_param_linear(f, x; build = build, lift = lift, verify = verify)
        r === nothing || return r
    end
    # h(x)/E(x²), E an even quartic with parameters: by the roots of E(w), one symbol for them (step QW; outermost call)
    if RISCH_DEPTH[] == 1 && !isempty(rads)
        r = integrate_quartic_split(f, x; build = build, lift = lift, verify = verify)
        r === nothing || return r
    end
    if !isempty(rads)
        # only powers of √(1 - u²), u linear: the substitution u = sin t first (gives asin(u)), step AS
        a1 = unit_circle_radicand(f, x, rads, xk; build = build, lift = lift)
        if a1 !== nothing
            try
                return integrate_arcsin(
                    f, x, a1[1]; sK = a1[2], radicand = a1[3], build = build, lift = lift,
                    verify = verify
                )
            catch e
                e isa RischNotImplemented || rethrow()
            end
        end
    end
    # one radicand with i written as √-1, no parameter (1 + √-1 x, which step PR does not see: i as the symbol I is
    # a parameter there): step LC
    if !isempty(rads) && all(((_, u),) -> string(u) == string(rads[1][2]), rads) && has_imag_unit(rads[1][2]) &&
            !has_param(rads[1][2], xk)
        r = try
            T, el = build_tower(rads[1][2], xk)
            (isempty(T.levels) && is_complex_field(ctype(T))) ?
                integrate_complex_linear_radicals(f, x, rads, T, el; build = build, lift = lift, verify = verify) : nothing
        catch e
            (e isa RischNotImplemented || e isa RischError) || rethrow()
            nothing
        end
        r === nothing || return r
    end
    if !OPAQUE_CONST_RADICALS[] && length(rads) >= 1 && all(((e, u),) -> denominator(e) == 2 && string(u) == string(rads[1][2]), rads)
        # one quadratic radicand K - |α| (x - h)² over ℚ whose scaling to K(1 - u²) is irrational (7 - 2x²:
        # s = √(7/2)): step PR with the constant radicals opaque, so that the asin route applies to the
        # integrand in u
        q = radicand_element(rads[1][2], xk)
        irrational_scale = q !== nothing && isone(q.den) && degree(q.num) == 2 && begin
            γ, β, α = q.num.c
            K = γ - β^2 / (4α)
            # (the asin family only, α < 0 < K: for α > 0 the Euler substitutions keep real log arguments, step EL)
            α < 0 && K > 0 && (rat_sqrt(K) === nothing || rat_sqrt(-K / α) === nothing)
        end
        # (P(x)·(radical)^k only: other poles give log parts with √K, √(K/|α|) as opaque constants, where
        # √K² = K is not seen; those keep the usual route)
        irrational_scale && (irrational_scale = poly_times_radicals(f, xk, rads[1][2]))
        if irrational_scale
            OPAQUE_CONST_RADICALS[] = true
            r = try
                integrate_param_radicals(f, x, rads; build = build, lift = lift, verify = verify, rational = true)
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            finally
                OPAQUE_CONST_RADICALS[] = false
            end
            r === nothing || return r
        end
    end
    if any(((_, u),) -> has_param(u, xk), rads)        # parameters in a radicand: x = s u + h (step PR)
        r = integrate_param_repeated(f, x, rads; build = build, lift = lift, verify = verify)   # u = sⁿ w (PM)
        r === nothing || return r
        r = integrate_radical_index_halved(f, x, rads; build = build, lift = lift, verify = verify)   # (c W²)^e (RI)
        r === nothing || return r
        gσ = rewrite_two_linear(f, x, rads; build = build, lift = lift)   # (a + bx)^E₁ (c + dx)^E₂, E₁ + E₂ ∈ ℤ (LL)
        if gσ !== nothing
            r = try
                bσ = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
                scale_answer(bσ, gσ[2], risch_integrate(gσ[1], x; build = build, lift = lift, verify = verify))
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            end
            r === nothing || return r
        end
        r = integrate_param_radicals(f, x, rads; build = build, lift = lift, verify = verify)
        r === nothing || return r
        r = integrate_param_binomial(f, x, rads; build = build, lift = lift, verify = verify)   # a + b xⁿ (PB)
        r === nothing || return r
        r = try                                          # several radicands, one linear: u = √(linear) (NR)
            integrate_inner_linear_radical(f, x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            nothing
        end
        r === nothing || return r
    end
    # two linear radicands over ℚ, L₁^E₁ L₂^E₂ with E₁ + E₂ ∈ ℤ, as for parameters (step LL): one quadratic radicand
    # with σ (∫ asin(x)/((1 + x)^(5/2) √(1 - x)) by parts, whose ∫ Q L′ was refused for Q from the nested substitution:
    # sample 2306, whose parameters d, f step RQ takes out)
    if length(rads) >= 2 && !any(((_, u),) -> has_param(u, xk), rads)
        gσ = rewrite_two_linear(f, x, rads; build = build, lift = lift, params = false)
        if gσ !== nothing
            r = try
                bσ = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
                scale_answer(bσ, gσ[2], risch_integrate(gσ[1], x; build = build, lift = lift, verify = verify))
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            end
            r === nothing || return r
        end
    end
    if any(((_, u),) -> radicand_element(u, xk) === nothing, rads)
        # a hyperbolic function of k·log(u) in a radicand: rational in uᵏ (step HL)
        if any(((_, u),) -> has_op_in_hl(u), rads)
            g = rewrite_hyp_log(f, x, build, lift)
            if g !== nothing
                r = try
                    risch_integrate(g, x; build = build, lift = lift, verify = verify)
                catch e
                    (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                    nothing
                end
                r === nothing || return r
            end
        end
        # radicals of trigonometric monomials of one argument, several or with a constant factor: one radical,
        # the answer times σ (step MN)
        if !MN_ACTIVE[]
            m = merge_monomial_radicals(f, x, xk, build, lift)
            if m !== nothing
                g, σ = m
                MN_ACTIVE[] = true
                r = try
                    risch_integrate(g, x; build = build, lift = lift, verify = verify)
                catch e
                    (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                    nothing
                finally
                    MN_ACTIVE[] = false
                end
                if r !== nothing
                    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
                    r isa IntegralWithRootSums || return mk(bd, :*, σ, r)
                    return IntegralWithRootSums(mk(bd, :*, σ, r.elementary), Any[ScaledRootSum(σ, rs) for rs in r.rootsums], r.var)
                end
            end
        end
        # a radicand of degree 3 or 4 in tan L with a parameter (cot² √(a + b tan² + c tan⁴), Rubi 4.3.9: elliptic in
        # general): step TQ's answer or refusal is final (in y = d + e x, steps US and MR worked over ℚ(a, …, e) for
        # minutes; with numbers, step TQ's t decides, the hyperelliptic Jacobian test)
        if !has_imag_unit(f) && any(
                ((e, u),) -> tan_linear_radicand(e, u, f, x; deg = 3) ||
                    tan_linear_radicand(e, u, f, x; deg = 4), rads
            )
            r = try
                integrate_tan_radicals(f, x; build = build, lift = lift, verify = verify)
            catch e
                e isa RischNotImplemented || rethrow()
                throw(RischNotImplemented(TAN_ELLIPTIC_MSG * " (" * e.msg * ")"))
            end
            r === nothing && throw(RischNotImplemented(TAN_ELLIPTIC_MSG))
            return r
        end
        # a radicand a + b tan L with a parameter, or two such radicands: step TQ first (step MR's s = tan L, then
        # step PR, takes RootSums over ℚ(a, b, …) for half a minute before it gives up: cot(c + d x)²/(a + b tan(c + d x))^(5/2))
        if !has_imag_unit(f) && tq_first(f, x, rads)
            r = try
                integrate_tan_radicals(f, x; build = build, lift = lift, verify = verify)
            catch e
                (e isa RischNotImplemented || e isa NotElementary) || rethrow()
                nothing
            end
            r === nothing || return r
        end
        # radicals of functions of e^(kx), cos kx, sin kx, tan kx: substitute s (step MR)
        r = try
            integrate_monomial_radicals(f, x; build = build, lift = lift, verify = verify)
        catch e
            e isa RischNotImplemented || rethrow()
            nothing
        end
        r === nothing || return r
        r = try                                          # an innermost radical of a linear radicand (step NR)
            integrate_inner_linear_radical(f, x; build = build, lift = lift, verify = verify)
        catch e
            (e isa RischNotImplemented || e isa NotElementary) || rethrow()
            nothing
        end
        r === nothing || return r
        r = try                                          # perfect powers at a finer monomial (step PW)
            integrate_power_radicands(f, x; build = build, lift = lift, verify = verify)
        catch e
            e isa RischNotImplemented || rethrow()
            nothing
        end
        r === nothing || return r
        # nested square roots that denest (step DN): rewrite, then integrate the ordinary radicals
        bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
        g = denest_rewrite(f, xk, bd)
        g === nothing || return risch_integrate(g, x; build = build, lift = lift, verify = verify)
        r = integrate_nested(f, x, xk, bd; verify = verify)    # √(a + b√c) with a² - b²c = -s²
        r === nothing || return r
    end
    if !isempty(rads)                  # a RootSum is in the substitution variable t: evaluate through x
        # partial fractions of the rational factor over its written factors, with many parameters (step RP)
        r = integrate_radical_partial_fractions(f, x, rads; build = build, lift = lift, verify = verify)
        r === nothing || return r
        F = try
            integrate_radical(f, x, rads; build = build, lift = lift, verify = verify)
        catch e
            e isa RischNotImplemented || rethrow()
            try                                         # products of radicals of any index (SI2 phase 3a)
                integrate_kummer(f, x, rads; build = build, lift = lift, verify = verify)
            catch e2
                e2 isa RischNotImplemented || rethrow()
                throw(occursin("phase 3b", e2.msg) ? e2 : e)
            end
        end
        return F isa IntegralWithRootSums ? IntegralWithRootSums(F.elementary, F.rootsums, xk) : F
    end
    if has_trig(f)                     # polynomial × exp × trig first (Stage 5c), else the ℚ(i) tower
        try
            return integrate_trig(f, x; build = build, lift = lift, verify = verify)
        catch e
            e isa RischNotImplemented || rethrow()
        end
        r = integrate_linear_params(f, x; build = build, lift = lift, verify = verify)   # f₀ + A f₁ (step LP)
        r === nothing || return r
        r = bioche(f, x; build = build, lift = lift)    # rational in sin u, cos u (step TS)
        r === nothing || return r
    end
    T, el = build_tower(f, xk)
    bd = Builder(
        build === nothing ? auto_build(f, x) : build,
        lift === nothing ? auto_lift(f, x) : lift, x, T.consts
    )
    return try
        integrate_built(T, el, bd, verify)
    catch e
        # the structure-theorem arguments behind some decisions are for exp/log towers only (TA)
        (e isa NotElementary && any(lv -> lv.kind === :atan, T.levels)) || rethrow()
        throw(RischNotImplemented("not decided with atan in the tower: " * e.msg))
    end
end

# step CI: an integrand with i in it (1/(1 + i tan x)²) that is not real, f = u + i·v with u = (f + σf)/2 and
# v = (f - σf)/(2i) real: ∫ f = ∫ u + i ∫ v, each in real form (a RootSum of ∫ v as i·RootSum); nothing for a real f
function integrate_complex_parts(T::Tower, el, bd::Builder, verify::Bool, pos)
    L = length(T.levels)
    kinds = sigma_kinds(T)
    e = liftto(T, el, L)
    s = tconj(T, kinds, e, L)
    s == e && return nothing
    C = ctype(T)
    two = cfromQ(C, Q(2))
    u = (e + s) * lconst(T, inv(two), L)
    v = (e - s) * lconst(T, inv(two * cimag(C)), L)
    terms, rss = Any[], Any[]
    for (w, isim) in ((u, false), (v, true))
        iszero(w) && continue
        G = integrate_real_over_q(T, kinds, w, bd, verify, pos)
        G === nothing && (G = integrate_built(T, w, bd, verify; pos = pos))
        E = G isa IntegralWithRootSums ? G.elementary : G
        leaf_rational(E) == 0 || push!(terms, isim ? mk(bd, :*, bd.lift(im), E) : E)
        G isa IntegralWithRootSums && append!(rss, isim ? Any[ScaledRootSum(bd.lift(im), r) for r in G.rootsums] : G.rootsums)
    end
    E = isempty(terms) ? bd.lift(0) : length(terms) == 1 ? terms[1] : mk(bd, :+, terms...)
    return isempty(rss) ? E : IntegralWithRootSums(E, rss, string(bd.x))
end

# a real part (σ-invariant) over the real field: ℚ for ℚ(i), ℚ(t₁, …) for ℚ(i)(t₁, …) with real generators, in a
# tower without trigonometric levels (over ℚ(i) its logarithmic part can stay a RootSum: 1/(t⁴ + 1)); nothing otherwise
function integrate_real_over_q(T::Tower, kinds, w, bd::Builder, verify::Bool, pos)
    C = ctype(T)
    (C === QI || (is_tfield(C) && cbase(C) === QI && all(g -> g.kind in (:exp, :log, :sym, :symlog), T.consts))) || return nothing
    all(==(:real), kinds) || return nothing
    RC = real_ctype(C)
    ok = Ref(true)
    φ(c) = (r = to_real(c); r === nothing ? (ok[] = false; zero(RC)) : r)
    T2 = change_constants(T, RC, φ)
    w2 = change_constants(T, T2, w, φ)
    ok[] || return nothing
    return integrate_built(T2, w2, bd, verify; pos = pos)
end

# integrate an element of a built tower and return the term (base variable printed as bd.x)
function integrate_built(T::Tower, el, bd::Builder, verify::Bool; pos = nothing)
    L = length(T.levels)
    if is_complex_field(ctype(T))      # Step 7: integrate over ℚ(i), then take the real part
        F = integrate_complex_parts(T, el, bd, verify, pos)
        F === nothing || return F
        res = integrate_el(T, L, el)
        verify && !check_tower(T, L, res, el) &&
            throw(RischError("internal check failed: derivative of the result differs from the integrand"))
        any(q -> q isa ExpPolylogTerm, res.quads) && return to_term(bd, T, res)   # step PX: complex form
        isrsc(q) = q isa TowerRootSum || q isa BaseRootSum
        any(isrsc, res.quads) || return to_term_real(bd, T, L, res, el; pos = pos)
        # step RC: RootSums over ℚ(i) stay complex (F(a) takes the real part); the elementary part
        # is put in real form and checked against f - Re(Σ RootSum′), Re = (d + σd)/2
        kinds = sigma_kinds(T)
        rss = Any[complex_term_rootsum(bd, T, kinds, q) for q in res.quads if isrsc(q)]
        drs = sum(liftto(T, q.deriv, L) for q in res.quads if isrsc(q))
        re = (drs + tconj(T, kinds, drs, L)) * lconst(T, inv(cfromQ(ctype(T), Q(2))), L)
        el_part = ElemIntegral(res.v, res.logs, res.atans, Any[q for q in res.quads if !isrsc(q)])
        return IntegralWithRootSums(to_term_real(bd, T, L, el_part, liftto(T, el, L) - re), rss, string(bd.x))
    end
    if L > 0
        res = integrate_el(T, L, el)
        verify && !check_tower(T, L, res, el) &&
            throw(RischError("internal check failed: derivative of the result differs from the integrand"))
        if pos !== nothing && ctype(T) === Q && all(φ -> φ isa Frac{UPoly{Q}}, pos)   # step TL
            res = real_logs_tower(T, res, pos)
            verify && !check_tower(T, L, res, el) &&
                throw(RischError("internal check failed: derivative of the result (real log form) differs from the integrand"))
        end
        isrs(q) = q isa TowerRootSum || q isa BaseRootSum
        any(isrs, res.quads) || return to_term(bd, T, res)
        rss = Any[
            q isa BaseRootSum ?
                (ctype(T) === Q ? RootSum{Q}(q.rs.poly, q.rs.W, string(bd.x), bd.x) : base_term_rootsum(bd, q.rs)) :
                TermRootSum(bd, T, q) for q in res.quads if isrs(q)
        ]
        el_part = ElemIntegral(res.v, res.logs, res.atans, Any[q for q in res.quads if !isrs(q)])
        return with_rootsums(bd, to_term(bd, T, el_part), rss)
    end
    F = el                              # an element of K_0 = C(x)
    res = integrate_rational(F)
    if !isempty(res.unresolved)
        C = ctype(T)
        (C === Q || rational_tfield(C)) || throw(
            RischNotImplemented(
                "the logarithmic part has residues of degree > 2 over the constant field $C " *
                    "(RootSum is implemented over ℚ and ℚ(t₁, …) only)"
            )
        )
        rss = RootSum[]                 # algebraic residues of degree > 2: RootSum
        for (rest, R, D) in res.unresolved
            append!(rss, root_sums(rest, R, D, string(bd.x); arg = bd.x))
        end
        el_part = RationalIntegral(res.rational, res.logs, res.atans, Any[], res.quads)
        verify && !check_with_rootsums(el_part, rss, F) &&
            throw(RischError("internal check failed: derivative of the result (with RootSums) differs from the integrand"))
        out = C === Q ? Any[rs for rs in rss] : Any[base_term_rootsum(bd, rs) for rs in rss]   # step RE
        return with_rootsums(bd, to_term(bd, el_part), out)
    end
    verify && !check_result(res, F) &&
        throw(RischError("internal check failed: derivative of the result differs from the integrand"))
    if pos !== nothing && ctype(T) === Q && all(φ -> φ isa Frac{UPoly{Q}}, pos)   # RL, EL: real log arguments
        res = real_logs_on(res, pos)
        verify && !check_result(res, F) &&
            throw(RischError("internal check failed: derivative of the result (real log form) differs from the integrand"))
    end
    return to_term(bd, res)
end

# --- iterated integrals (step IT) ----------------------------------------------------
# a leaf that is a symbol (not a number, e or π)
has_symbol(t) = safe_iscall(t) && !isempty(arguments(t)) ? any(has_symbol, arguments(t)) :
    (leaf_rational(t) === nothing && !is_e_const(t) && !(string(t) in ("pi", "π")))
# a root c^(p/q) with q > 2 of a constant (2^(1/4) from step CS): the constant fields hold square roots only
has_high_root(t) = safe_iscall(t) && !isempty(arguments(t)) &&
    ((rp = radical_parts(t); rp !== nothing && denominator(rp[1]) > 2) || any(has_high_root, arguments(t)))
# f = c·g with c ≠ 1 the product of the factors of f (numerator and denominator of a top-level
# product or quotient) that are free of x but contain a symbol or a root c^(p/q), q > 2: (c, g, builder), or nothing
function split_free_factor(f, x, xk::String, build, lift)
    @nospecialize f x
    (safe_iscall(f) && !isempty(arguments(f))) || return nothing
    n = opname(operation(f))
    n in (:*, :/) || return nothing
    # (nested products flattened: (√d √(sec x)) (b^(5/2) tan(x)^(5/2)) from step RK, as Expr writes it)
    factors(t) = (safe_iscall(t) && !isempty(arguments(t)) && opname(operation(t)) === :*) ?
        Any[s for a in arguments(t) for s in factors(a)] : Any[t]
    isquo(t) = safe_iscall(t) && length(arguments(t)) == 2 && opname(operation(t)) === :/
    if n === :* && (fs = factors(f); count(t -> leaf_rational(t) === nothing, fs) == 1) &&
            isquo(fs[findfirst(t -> leaf_rational(t) === nothing, fs)])
        # k·(p/q) with k rational (-1·(p/q) from step LS's split of a difference, SymPy #27374): as k p/q. (Not
        # deeper: a quotient beside other factors stays whole, so that step RM's merged call keeps its route)
        qt = fs[findfirst(t -> leaf_rational(t) === nothing, fs)]
        nums = Any[Any[t for t in fs if t !== qt]..., factors(arguments(qt)[1])...]
        dens = Any[factors(arguments(qt)[2])...]
    else
        nums, dens = n === :* ? (factors(f), Any[]) :
            length(arguments(f)) == 2 ? (Any[factors(arguments(f)[1])...], Any[factors(arguments(f)[2])...]) :
            return nothing
    end
    # (also a factor with π or ℯ, √π: beside √2, which fixes the constant field to ℚ(√2), π cannot be a new
    # constant; SymPy #27374)
    isfree(t) = !has_leaf(t, xk) && (has_symbol(t) || has_high_root(t) || has_pi_e(t))
    cn, cd = filter(isfree, nums), filter(isfree, dens)
    (isempty(cn) && isempty(cd)) && return nothing
    gn, gd = filter(!isfree, nums), filter(!isfree, dens)
    (isempty(gn) && isempty(gd)) && return nothing           # f free of x altogether: see `integrate_direct`
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    prod_(ts) = isempty(ts) ? bd.lift(1) : length(ts) == 1 ? ts[1] : mk(bd, :*, ts...)
    c = isempty(cd) ? prod_(cn) : mk(bd, :/, prod_(cn), prod_(cd))
    g = isempty(gd) ? prod_(gn) : mk(bd, :/, prod_(gn), prod_(gd))
    # a rational value in the constant field (a/a from √(a²) = a and 1/a, step RK): printed as that rational
    T, el = try
        build_tower(c, xk)
    catch e
        (e isa RischNotImplemented || e isa RischError) || rethrow()
        (nothing, nothing)
    end
    if T !== nothing && isempty(T.levels) && degree(el.num) == 0 && degree(el.den) == 0
        r = rational_const(el.num.c[1] / el.den.c[1])
        r === nothing || (c = bd.lift(r))
    end
    return (c, g, bd)
end

# ∫ (E + Σ RootSums) dy for an `IntegralWithRootSums` (e.g. the second integral of
# `integrate(f, x, y)`): E by `risch_integrate` (x is then a parameter, step SY), and a RootSum that
# does not involve y integrates to y·RootSum exactly (`ScaledRootSum`). A RootSum depending on y
# (its roots or W involve y) is refused.
struct ScaledRootSum
    factor::Any                         # a term of the user's package
    rs::Any                             # RootSum, TermRootSum or ScaledRootSum
end
Base.show(io::IO, s::ScaledRootSum) = print(io, "(", s.factor, ")*", s.rs)
rs_value(s::ScaledRootSum, xk::String, a) = term_value(s.factor, xk, a) * rs_value(s.rs, xk, a)
rs_value_continuous(s::ScaledRootSum, xk::String, a::Real) = term_value(s.factor, xk, a) * rs_value_continuous(s.rs, xk, a)
# the real part of factor·RootSum: Re(c R) = c Re(R) for a real factor c, but a factor of parameters is not real at
# every parameter value (√(a/c)/√a at c < 0, the remainder ∫ 1/((d + e x + f x²)√(a + c x²)) of sample 929: c·Re(R) was
# imaginary and F(x => t, …) read 0 there, so the answer looked wrong at those signs). Kept as c·Re(R) when only Re(R) is
# an antiderivative, a RootSum over ℚ(i) (step RC), or when c has i in it (step CI's i·Re(R) for ∫ v)
rs_real_value(s::ScaledRootSum, xk::String, a::Real) =
    (has_imag_unit(s.factor) || rs_over_qi(s.rs)) ? term_value(s.factor, xk, a) * rs_real_value(s.rs, xk, a) :
    real(rs_value_continuous(s, xk, a))
rs_over_qi(s::ScaledRootSum) = rs_over_qi(s.rs)
rs_over_qi(rs::TermRootSum) = any(c -> c isa Tuple, rs.coeffs)
rs_over_qi(rs::RootSum{C}) where {C} = is_complex_field(C)
rs_over_qi(rs) = true                                   # (anything else: as before)
complex_factor(s::ScaledRootSum) = has_imag_unit(s.factor) || complex_factor(s.rs)

# an answer with its variable substituted (a substitution step putting u back): the elementary part by the term
# map `back`, a RootSum with its variable standing for back(x) (`arg`), a TermRootSum with `back` applied to its
# coefficients; nothing when a part cannot be substituted (an `ExprTerm`)
# steps RK, HT for a radical refused for its radicand, or nothing
# step HS for sinᵖ cosʳ, through Expr when the term type has no ₂F₁ (SymEngine)
function trig_symbolic_or_fallback(f, x; build, lift, verify::Bool)
    return try
        try_trig_symbolic(f, x; build = build, lift = lift, verify = verify)
    catch e
        (e isa MethodError && any(fn -> e.f === fn, SPECIAL_FNS) && !(f isa Expr)) || rethrow()
        integrate_special_fallback(f, x; build = build, lift = lift, verify = verify)
    end
end

# step XL's (g, σ): ∫ g, times σ (a locally constant sign of the odd powers, see `rewrite_exp_logs`) when there is one.
# g is integrated in a call of its own, below the outermost, where step RK does not run: when it is refused for a
# radicand, step RK's split is tried on g there (exp(n acoth(a x)) (c - c/(a x))^(3/2) = (1 + 1/(a x))ⁿ (1 - 1/(a x)²)^(-n/2)
# (c - c/(a x))^(3/2), Rubi 7.3.6, 7.4.2: c^(3/2) (1 - 1/(a x))^(3/2) for c > 0)
function integrate_xl(gσ, x; build, lift, verify::Bool)
    @nospecialize gσ x
    g, σ = gσ
    F = try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch e
        (e isa RischNotImplemented && occursin("radical of a non-rational expression", e.msg)) || rethrow()
        g2 = split_radicand_content(g, x, string(x), build, lift)
        g2 === nothing && rethrow()
        bk = Builder(build === nothing ? auto_build(g, x) : build, lift === nothing ? auto_lift(g, x) : lift, x)
        scale_answer(bk, g2[2], risch_integrate(g2[1], x; build = build, lift = lift, verify = verify))
    end
    bd = Builder(build === nothing ? auto_build(g, x) : build, lift === nothing ? auto_lift(g, x) : lift, x)
    return scale_answer(bd, σ, F)
end

function radicand_fallbacks(f, x; build, lift, verify::Bool)
    @nospecialize f x
    gK = split_radicand_content(f, x, string(x), build, lift)
    gK === nothing && return radicand_fallbacks(f, nothing, x; build = build, lift = lift, verify = verify)
    r = radicand_fallbacks(f, gK[1], x; build = build, lift = lift, verify = verify)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    return r === nothing ? nothing : scale_answer(bd, gK[2], r)
end
# (g: f with step RK's split, or nothing)
function radicand_fallbacks(f, g, x; build, lift, verify::Bool)
    @nospecialize f g x
    r = g === nothing ? nothing : try
            risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch e
            e isa RischNotImplemented || rethrow()
            nothing
    end
    r === nothing || return r
    h = g === nothing ? f : g
    # radicals of a + b tan(L), the rest rational in tan L: t = tan L (step TQ), before step HT with the imaginary
    # unit (√(a + i a t) is linear in t, step LC), else after it (its answers kept)
    tq() = try
        integrate_tan_radicals(h, x; build = build, lift = lift, verify = verify)
    catch e
        e isa RischNotImplemented || rethrow()
        nothing
    end
    cx = has_imag_unit(h)
    # (a radicand a + b tan L with a parameter: step HT's t = tan(L/2) makes it a quartic over ℚ(a, b), which
    # no step takes, after minutes: step TQ first)
    tq1 = cx || tq_first(h, x, collect_radicals(h, string(x)))
    if tq1
        r = tq()
        r === nothing || return r
        # odd or fractional powers of sec L with them: the radicals as one radical of w̄, w or w/w̄ (step TS)
        r = try
            integrate_sec_tan_radicals(h, x; build = build, lift = lift, verify = verify)
        catch e
            e isa RischNotImplemented || rethrow()
            nothing
        end
        r === nothing || return r
    end
    r = try
        integrate_halfangle_radicals(h, x; build = build, lift = lift, verify = verify)
    catch e
        (e isa RischNotImplemented || (cx && e isa RischError && startswith(e.msg, "a non-real constant"))) || rethrow()
        nothing
    end
    return (r !== nothing || tq1) ? r : tq()
end

function subst_answer(F, back, bd::Builder)
    F isa IntegralWithRootSums || return back(F)
    rss = Any[rootsum_subst(r, back, bd) for r in F.rootsums]
    any(isnothing, rss) && return nothing
    return IntegralWithRootSums(back(F.elementary), rss, F.var)
end
rootsum_subst(r::TermRootSum, back, bd::Builder) =
    TermRootSum(
    r.poly, Any[
        c === nothing ? nothing : c isa Tuple ? map(t -> t === nothing ? nothing : back(t), c) : back(c)
            for c in r.coeffs
    ], r.var, r.pterms
)
function rootsum_subst(r::ScaledRootSum, back, bd::Builder)
    s = rootsum_subst(r.rs, back, bd)
    return s === nothing ? nothing : ScaledRootSum(back(r.factor), s)
end
function rootsum_subst(r::RootSum{C}, back, bd::Builder) where {C}
    a = back(r.arg === nothing ? bd.x : r.arg)
    return RootSum{C}(r.poly, r.W, safe_iscall(a) ? "($a)" : string(a), a)
end
rootsum_subst(r, back, bd::Builder) = nothing

# the sum of answers, some of them with RootSums
function add_answers(bd::Builder, Fs, xk::String)
    els = Any[F isa IntegralWithRootSums ? F.elementary : F for F in Fs]
    nz = Any[e for e in els if leaf_rational(e) != 0]   # (a RootSum's elementary part may be 0)
    els = isempty(nz) ? els[1:1] : nz
    E = length(els) == 1 ? els[1] : mk(bd, :+, els...)
    any(F -> F isa IntegralWithRootSums, Fs) || return E
    return IntegralWithRootSums(E, Any[rs for F in Fs if F isa IntegralWithRootSums for rs in F.rootsums], xk)
end

has_leaf(t, yk::String) = safe_iscall(t) && !isempty(arguments(t)) ? any(a -> has_leaf(a, yk), arguments(t)) :
    string(t) == yk
depends_on(rs::RootSum, yk::String) = rs.var == yk || (rs.arg !== nothing && has_leaf(rs.arg, yk))
depends_on(rs::TermRootSum, yk::String) =
    rs.var == yk || any(
    c -> c !== nothing && (c isa Tuple ? any(t -> t !== nothing && has_leaf(t, yk), c) : has_leaf(c, yk)),
    rs.coeffs
) || (rs.pterms !== nothing && any(t -> has_leaf(t, yk), rs.pterms))
depends_on(s::ScaledRootSum, yk::String) = has_leaf(s.factor, yk) || depends_on(s.rs, yk)

function risch_integrate(F::IntegralWithRootSums, y; build = nothing, lift = nothing, verify::Bool = true)
    yk = string(y)
    scaled = Any[]
    for rs in F.rootsums
        if !depends_on(rs, yk)
            push!(scaled, ScaledRootSum(y, rs))                # ∂/∂y (y·RS) = RS
        elseif rs isa ScaledRootSum && !depends_on(rs.rs, yk)   # c(y)·RS: (∫ c dy)·RS
            nf = risch_integrate(rs.factor, y; build = build, lift = lift, verify = verify)
            nf isa IntegralWithRootSums && throw(
                RischNotImplemented(
                    "integrating a RootSum times a factor whose integral is a RootSum"
                )
            )
            push!(scaled, ScaledRootSum(nf, rs.rs))
        else
            throw(RischNotImplemented("integrating a RootSum whose roots or logarithms depend on $yk"))
        end
    end
    E = risch_integrate(F.elementary, y; build = build, lift = lift, verify = verify)
    return E isa IntegralWithRootSums ? IntegralWithRootSums(E.elementary, vcat(E.rootsums, scaled), yk) :
        IntegralWithRootSums(E, scaled, yk)
end

# the elementary part with RootSums; RootSums written out as terms (step PQ) join the elementary part
function with_rootsums(bd::Builder, E, rss)
    ts = Any[r for r in rss if !(r isa TermRootSum || r isa RootSum)]
    rs = Any[r for r in rss if r isa TermRootSum || r isa RootSum]
    isempty(ts) || (E = mk(bd, :+, E, ts...))
    return isempty(rs) ? E : IntegralWithRootSums(E, rs, string(bd.x))
end

# step TS2: a trigonometric or hyperbolic function of v + c, c free of x with parameters (sin(x + a)):
# the addition formulas, so that cos c, sin c (cosh c, sinh c) are opaque constants (`parse_tower`).
# Returns the rewritten term, or nothing when there is no such shift.
const SHIFT_TRIG = (:sin, :cos, :tan, :cot, :sec, :csc, :sinh, :cosh, :tanh, :coth, :sech, :csch)
function expand_trig_shifts(f, x, xk::String, build, lift)
    @nospecialize f x
    has_shift(t) = safe_iscall(t) && !isempty(arguments(t)) &&
        (
        (opname(operation(t)) in SHIFT_TRIG && length(arguments(t)) == 1 && shift_split(arguments(t)[1], xk) !== nothing) ||
            any(has_shift, arguments(t))
    )
    has_shift(f) || return nothing
    b = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    function rw(t)
        (safe_iscall(t) && !isempty(arguments(t))) || return t
        args = Any[rw(a) for a in arguments(t)]
        n = opname(operation(t))
        sp = (n in SHIFT_TRIG && length(args) == 1) ? shift_split(args[1], xk) : nothing
        sp === nothing && return b.build(op_function(t), args...)
        sumt(l) = (ts = Any[sg == 1 ? c : mk(b, :*, b.lift(-1), c) for (c, sg) in l]; length(ts) == 1 ? ts[1] : mk(b, :+, ts...))
        v, c = sumt(sp[1]), sumt(sp[2])
        hyp = n in (:sinh, :cosh, :tanh, :coth, :sech, :csch)
        S, Cs = hyp ? (:sinh, :cosh) : (:sin, :cos)
        sv, cv = b.build(OPS_HYP[S], v), b.build(OPS_HYP[Cs], v)
        kπ = hyp ? nothing : pi_multiple(sp[2])
        cc, sc = kπ !== nothing ? exact_cos_sin(b, kπ) : (b.build(OPS_HYP[Cs], c), b.build(OPS_HYP[S], c))
        sn = mk(b, :+, mk(b, :*, sv, cc), mk(b, :*, cv, sc))                      # sin(v + c)
        cs = hyp ? mk(b, :+, mk(b, :*, cv, cc), mk(b, :*, sv, sc)) :            # cosh(v + c)
            mk(b, :+, mk(b, :*, cv, cc), mk(b, :*, b.lift(-1), sv, sc))  # cos(v + c)
        n in (:sin, :sinh) && return sn
        n in (:cos, :cosh) && return cs
        n in (:tan, :tanh) && return mk(b, :/, sn, cs)
        n in (:cot, :coth) && return mk(b, :/, cs, sn)
        n in (:sec, :sech) && return mk(b, :/, b.lift(1), cs)
        return mk(b, :/, b.lift(1), sn)
    end
    return rw(f)
end
const OPS_HYP = Dict{Symbol, Function}(:sin => sin, :cos => cos, :sinh => sinh, :cosh => cosh)

# step TD: a trigonometric or hyperbolic argument c·(v + e) with x in v, c free of x, and a parameter shift e,
# distributed to c v + c e, so that steps SL and TS2 see the shift (sin(a τ) sin(a (t - τ)): in the tower, exp(i a
# (t - τ)) = exp(i a t)·exp(-i a τ), and exp(i a t) is no constant of the field; SymPy #24518). Nothing when there is
# no such argument.
function distribute_trig_args(f, x, xk::String, build, lift)
    @nospecialize f x
    # the factors of a product u: (x-free factors, the one sum with x), else nothing
    function split_prod(u)
        (safe_iscall(u) && opname(operation(u)) === :*) || return nothing
        cs, s = Any[], nothing
        for a in arguments(u)
            if !has_x(a, xk)
                push!(cs, a)
            elseif s === nothing && safe_iscall(a) && opname(operation(a)) in (:+, :-) && shift_split(a, xk) !== nothing
                s = a
            else
                return nothing
            end
        end
        return (s === nothing || isempty(cs)) ? nothing : (cs, s)
    end
    has_it(t) = safe_iscall(t) && !isempty(arguments(t)) &&
        (
        (opname(operation(t)) in SHIFT_TRIG && length(arguments(t)) == 1 && split_prod(arguments(t)[1]) !== nothing) ||
            any(has_it, arguments(t))
    )
    has_it(f) || return nothing
    b = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    function rw(t)
        (safe_iscall(t) && !isempty(arguments(t))) || return t
        args = Any[rw(a) for a in arguments(t)]
        sp = (opname(operation(t)) in SHIFT_TRIG && length(args) == 1) ? split_prod(args[1]) : nothing
        sp === nothing && return term_rebuild(b, t, args)
        cs, s = sp
        n = opname(operation(s))
        ts = Any[]
        for (j, a) in enumerate(arguments(s))
            neg = n === :- && (j > 1 || length(arguments(s)) == 1)
            push!(ts, mk(b, :*, (neg ? Any[b.lift(-1)] : Any[])..., cs..., a))
        end
        return term_rebuild(b, t, Any[length(ts) == 1 ? ts[1] : mk(b, :+, ts...)])
    end
    return rw(f)
end

# step SL: every trigonometric or hyperbolic argument with x is r·(e + f x), r rational, one of them with a
# parameter shift e (sin(e + f x)·cos(2e + 2f x)): y = e + f x, x = (y - e)/f, dx = dy/f, and y = e + f x is
# substituted back. Before step TS2, whose cos e, sin e are independent constants to the constant field
# (cos² e + sin² e = 1 is not seen: hidden zero denominators, false residue criteria, slow resultants).
# Nothing when there is no such form, or inside another step SL: a substitution below can bring the shift
# back (∫ (a + b asin(c x))^(-3/2): u = sin t, then cos((v - a)/b) for v = a + b t), and the two would undo
# each other until the stack overflows; the inner one is left to step TS2.
function integrate_linear_shift(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    LINEAR_SHIFT[] && return nothing
    xk = string(x)
    # the arguments; x elsewhere only algebraically, or inside atan, acot, asin, acos, log (exp(c x) would become
    # exp(c (y - e)/f), unless c x is a rational multiple of L)
    args = Any[]
    function collect_args(t)
        (safe_iscall(t) && !isempty(arguments(t))) || return true
        n = opname(operation(t))
        # (exp too, when its argument is a rational multiple of L: exp(c (a + b x)) √(sech(a c + b c x)²), sample 2606;
        # any other exp argument makes a ratio below irrational and the step returns nothing, as before)
        if (n in SHIFT_TRIG || n === :exp) && length(arguments(t)) == 1 && has_x(arguments(t)[1], xk)
            push!(args, arguments(t)[1])
            return true
        end
        # (and inverse functions and log of such terms: x² atan(c + (1 + ic) tan(bx + a)), SymPy #26509)
        (n in (:+, :-, :*, :/, :^, :sqrt, :cbrt, :atan, :acot, :asin, :acos, :log) || !has_x(t, xk)) || return false
        return all(collect_args, arguments(t))
    end
    collect_args(f) || return nothing
    j = findfirst(a -> (sp = shift_split(a, xk); sp !== nothing && pi_multiple(sp[2]) === nothing), args)
    j === nothing && return nothing
    L = args[j]
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    pp = poly_parts(bd, L, xk)
    (pp === nothing || !haskey(pp, 1) || !haskey(pp, 0) || maximum(keys(pp)) != 1) && return nothing
    a, b = pp[1], pp[0]
    # the ratio of each argument to L: a rational constant
    ratio = Dict{String, Q}()
    for u in args
        haskey(ratio, string(u)) && continue
        T, el = try
            build_tower(mk(bd, :/, u, L), xk)
        catch e
            (e isa RischNotImplemented || e isa RischError) || rethrow()
            return nothing
        end
        (isempty(T.levels) && degree(el.num) == 0 && degree(el.den) == 0) || return nothing
        r = rational_const(el.num.c[1] / el.den.c[1])
        r === nothing && return nothing
        ratio[string(u)] = r
    end
    y = bd.x
    X = mk(bd, :/, mk(bd, :+, y, mk(bd, :*, bd.lift(-1), b)), a)
    function walk(t)
        isnode(t) || return string(t) == xk ? X : t
        if (opname(operation(t)) in SHIFT_TRIG || opname(operation(t)) === :exp) && length(arguments(t)) == 1 &&
                haskey(ratio, string(arguments(t)[1]))
            r = ratio[string(arguments(t)[1])]
            return term_rebuild(bd, t, Any[isone(r) ? y : mk(bd, :*, cterm(bd, r), y)])
        end
        return term_rebuild(bd, t, Any[walk(s) for s in arguments(t)])
    end
    g = mk(bd, :*, mk(bd, :^, a, bd.lift(-1)), walk(f))
    LINEAR_SHIFT[] = true
    G = try
        as_outer(() -> risch_integrate(g, x; build = build, lift = lift, verify = verify))
    finally
        LINEAR_SHIFT[] = false
    end
    back(t) = isnode(t) ? term_rebuild(bd, t, Any[back(s) for s in arguments(t)]) : (string(t) == xk ? L : t)
    return subst_answer(G, back, bd)
end
# step HL: hyperbolic functions of k·log(u), k ∈ ℚ, written with s = uᵏ (= exp(k log u), on the principal branch too):
# cosh = (s + 1/s)/2, sinh = (s - 1/s)/2, and their quotients; first sech(A)^e = cosh(A)^(-e) (cosh A > 0 for real A),
# so that a radicand is not a reciprocal (x²/sech(2 log(c x))^(3/2), sample 2607: ((c x)² + (c x)⁻²)/2)^(3/2)).
# f rewritten so, or nothing.
const HL_HYP = (:sinh, :cosh, :tanh, :coth, :sech, :csch)
has_op_in_hl(t) = safe_iscall(t) && !isempty(arguments(t)) &&
    (
    (opname(operation(t)) in HL_HYP && any(a -> safe_iscall(a) && (opname(operation(a)) === :log || has_op_log(a)), arguments(t))) ||
        any(has_op_in_hl, arguments(t))
)
has_op_log(t) = safe_iscall(t) && !isempty(arguments(t)) && (opname(operation(t)) === :log || any(has_op_log, arguments(t)))
function rewrite_hyp_log(f, x, build, lift)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    # (k, u) when A = k·log(u), k rational
    function klog(A)
        k, u = Q(1), nothing
        for (t, e) in product_factors!(Any[], A, 1)
            r = leaf_rational(t)
            if r !== nothing
                k *= Q(r)^e
            elseif u === nothing && e == 1 && safe_iscall(t) && opname(operation(t)) === :log && length(arguments(t)) == 1 &&
                    has_x(arguments(t)[1], xk)
                u = arguments(t)[1]
            else
                return nothing
            end
        end
        return u === nothing ? nothing : (k, u)
    end
    changed = false
    function rw(t)
        isnode(t) || return t
        args = arguments(t)
        n = opname(operation(t))
        rp = radical_parts(t)
        if rp !== nothing && safe_iscall(rp[2]) && opname(operation(rp[2])) === :sech && length(arguments(rp[2])) == 1 &&
                klog(arguments(rp[2])[1]) !== nothing
            changed = true
            return rw(mk(bd, :^, mk(bd, :cosh, arguments(rp[2])[1]), cterm(bd, -rp[1])))
        end
        if n in HL_HYP && length(args) == 1
            kl = klog(args[1])
            if kl !== nothing
                k, u = kl
                changed = true
                s = isone(k) ? u : isinteger(k) ? mk(bd, :^, u, bd.lift(Int(k))) : mk(bd, :^, u, cterm(bd, k))
                h = cterm(bd, Q(1) // 2)
                Sp = mk(bd, :*, h, mk(bd, :+, s, mk(bd, :^, s, bd.lift(-1))))
                Sm = mk(bd, :*, h, mk(bd, :+, s, mk(bd, :*, bd.lift(-1), mk(bd, :^, s, bd.lift(-1)))))
                return n === :cosh ? Sp : n === :sinh ? Sm : n === :tanh ? mk(bd, :/, Sm, Sp) :
                    n === :coth ? mk(bd, :/, Sp, Sm) : n === :sech ? mk(bd, :/, bd.lift(1), Sp) : mk(bd, :/, bd.lift(1), Sm)
            end
        end
        return term_rebuild(bd, t, Any[rw(a) for a in args])
    end
    g = rw(f)
    return changed ? g : nothing
end

# step EK: exp(u) with u = p(y) + q, q ≠ 0 free of y (u a polynomial in y over the parameters): exp(q) exp(p(y)), so
# that exp(q) is a constant of its own (opaque, step SY) instead of one met while relating exp(u) to another
# exponential. f rewritten so, or nothing
function split_exp_constants(f, x, build, lift)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    changed = false
    function rw(t)
        isnode(t) || return t
        args = Any[rw(a) for a in arguments(t)]
        n = opname(operation(t))
        u = (n === :exp && length(args) == 1) ? args[1] :
            (n === :^ && length(args) == 2 && is_e_const(args[1])) ? args[2] : nothing
        if u !== nothing && depends_on(u, xk)
            T, el = try
                build_tower(u, xk)
            catch err
                (err isa RischNotImplemented || err isa RischError) || rethrow()
                (nothing, nothing)
            end
            if T !== nothing && isempty(T.levels) && isone(el.den) && degree(el.num) >= 1 && !iszero(el.num.c[1])
                b = Builder(bd.build, bd.lift, bd.x, T.consts)
                C = eltype(el.num.c)
                q = cterm(b, el.num.c[1])
                p = poly_term(b, UPoly{C}(C[zero(C); el.num.c[2:end]]))
                changed = true
                return mk(bd, :*, mk(bd, :exp, q), mk(bd, :exp, p))
            end
        end
        return term_rebuild(bd, t, args)
    end
    g = rw(f)
    return changed ? g : nothing
end

# step XA: x^(r + L), r ≠ 0 rational and L free of x with a parameter, is x^r x^L (exactly: exp is a homomorphism).
# x^(-1 - 7n) beside xⁿ took exp((-1 - 7n) log x) as the generator, and xⁿ = its -1/7 power times x^(-1/7), an
# algebraic function (refused); x^(-7n) and xⁿ are powers of one generator (samples 548, 549, 555). Expr in and
# out (step XA's caller converts), or nothing when no power is split
function split_power_rational_part(f, x)
    xs = x isa Symbol ? x : Symbol(string(x))
    xk = string(xs)
    num(e) = e isa Integer ? Rational{BigInt}(e) : e isa Rational ? Rational{BigInt}(e) :
        (
            e isa Expr && e.head === :call && length(e.args) == 3 && e.args[1] in (:/, ://) &&
            (a = num(e.args[2]); b = num(e.args[3]); a !== nothing && b !== nothing && !iszero(b))
        ) ? a / b :
        (e isa Expr && e.head === :call && length(e.args) == 2 && e.args[1] === :- && (a = num(e.args[2]); a !== nothing)) ? -a :
        nothing
    # (r, L) with e = r + L, L nothing when e is a number
    function lin(e)
        v = num(e)
        v === nothing || return (v, nothing)
        if e isa Expr && e.head === :call
            op, as = e.args[1], e.args[2:end]
            if op === :+
                r, Ls = Rational{BigInt}(0), Any[]
                for a in as
                    (ra, La) = lin(a); r += ra; La === nothing || push!(Ls, La)
                end
                return (r, isempty(Ls) ? nothing : length(Ls) == 1 ? Ls[1] : Expr(:call, :+, Ls...))
            elseif op === :- && length(as) == 2
                (r1, L1), (r2, L2) = lin(as[1]), lin(as[2])
                L = L2 === nothing ? L1 : L1 === nothing ? Expr(:call, :*, -1, L2) : Expr(:call, :-, L1, L2)
                return (r1 - r2, L)
            elseif op === :- && length(as) == 1
                (r1, L1) = lin(as[1])
                return (-r1, L1 === nothing ? nothing : Expr(:call, :*, -1, L1))
            elseif op === :* && length(as) == 2 && (c = num(as[1]); c !== nothing)
                (r1, L1) = lin(as[2])
                return (c * r1, L1 === nothing ? nothing : Expr(:call, :*, c, L1))
            end
        end
        return (Rational{BigInt}(0), e)
    end
    changed = false
    function rw(e)
        e isa Expr || return e
        args = Any[rw(a) for a in e.args]
        if e.head === :call && args[1] === :^ && length(args) == 3 && args[2] === xs && !has_x(args[3], xk) &&
                has_param(args[3], xk)
            (r, L) = lin(args[3])
            if L !== nothing && !iszero(r)
                changed = true
                rq = isone(denominator(r)) ? Int(numerator(r)) : Expr(:call, :/, Int(numerator(r)), Int(denominator(r)))
                return Expr(:call, :*, Expr(:call, :^, xs, rq), Expr(:call, :^, xs, L))
            end
        end
        return Expr(e.head, args...)
    end
    g = rw(f)
    return changed ? g : nothing
end

# step XK: a factor (c V)^s of f with s free of x and not a number (a symbolic power), c the factors of its base free
# of x: K V^s, K = (c V)^s/V^s constant on intervals of x, as step RK does for a radical; (e x)^(n - 1) was refused
# for the constant exp((n - 1) log e) (samples 2030, 2626). Returns (g, K), or nothing
function split_symbolic_power_content(f, x, build, lift)
    @nospecialize f x
    xk = string(x)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    pw(t, k) = k == 1 ? t : mk(bd, :^, t, bd.lift(k))
    prod_term(ts) = length(ts) == 1 ? ts[1] : mk(bd, :*, ts...)
    gs, Ks = Any[], Any[]
    for (t, k) in product_factors!(Any[], f, 1)
        if safe_iscall(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2
            B, s = arguments(t)
            if !has_x(s, xk) && leaf_rational(s) === nothing && has_x(B, xk)
                bfs = product_factors!(Any[], B, 1)
                cs = [(u, j) for (u, j) in bfs if !has_x(u, xk)]
                vs = [(u, j) for (u, j) in bfs if has_x(u, xk)]
                if !isempty(cs) && !isempty(vs)
                    V = prod_term(Any[pw(u, j) for (u, j) in vs])
                    Vs = mk(bd, :^, V, s)
                    push!(gs, pw(Vs, k))
                    push!(Ks, pw(mk(bd, :/, t, Vs), k))
                    continue
                end
            end
        end
        push!(gs, pw(t, k))
    end
    isempty(Ks) && return nothing
    return (prod_term(gs), prod_term(Ks))
end


# step SQ: ∫ f with its constant square roots opaque (independent indeterminates s₆, s₃, s₂). The answer holds for
# generic values; at s₆ = √6, … it is checked numerically: a hidden zero (a denominator that vanishes by a relation
# such as s₆ = s₂s₃ or s₂² = 2) shows as a wrong derivative. A NotElementary for generic values says nothing here.
function integrate_opaque_sqrts(f, x; build = nothing, lift = nothing, verify::Bool = true)
    @nospecialize f x
    OPAQUE_CONST_RADICALS[] = true
    F = try
        risch_integrate(f, x; build = build, lift = lift, verify = verify)
    catch e
        (e isa RischNotImplemented || e isa NotElementary) || rethrow()
        nothing
    finally
        OPAQUE_CONST_RADICALS[] = false
    end
    (F === nothing || !verify) && return F
    xk = string(x)
    if F isa IntegralWithRootSums
        has_param(f, xk) && return F                     # (not evaluated with parameters; generic, as for step HZ)
        ev = numeric_evaluator(xk, f)
        n = 0
        for x0 in (0.37, 0.83, 1.29, -0.61)
            fv = try
                ev(f, x0)
            catch
                continue
            end
            isfinite(fv) || continue
            h = 1.0e-6 * max(1.0, abs(x0))
            dF = try
                (F(x0 + h) - F(x0 - h)) / (2h)
            catch
                return nothing
            end
            abs(dF - fv) <= 1.0e-5 * max(1.0, abs(fv)) || return nothing
            (n += 1) == 2 && break
        end
        return F
    end
    return (numeric_antiderivative(f, F, xk) && !hidden_zero(f, F, xk)) ? F : nothing
end

# an element of a constant field (ℚ, ℚ(i), parameter fractions over them) that is rational, else nothing
rational_const(v::Q) = v
rational_const(v::QI) = iszero(v.im) ? v.re : nothing
rational_const(v::Frac{<:UPoly}) = (degree(v.num) == 0 && degree(v.den) == 0) ?
    (n = rational_const(v.num.c[1]); d = rational_const(v.den.c[1]); n === nothing || d === nothing ? nothing : n / d) : nothing
rational_const(v) = nothing
# u = v + c with v ∋ x and c ≠ 0 free of x with a parameter: the summands of (v, c), else nothing
function shift_split(u, xk::String)
    (safe_iscall(u) && opname(operation(u)) in (:+, :-)) || return nothing
    vs, cs = Any[], Any[]
    neg = opname(operation(u)) === :-
    for (j, a) in enumerate(arguments(u))
        sg = (neg && (j > 1 || length(arguments(u)) == 1)) ? -1 : 1
        push!(has_x(a, xk) ? vs : cs, (a, sg))
    end
    (isempty(vs) || isempty(cs) || !(any(((c, _),) -> has_param(c, xk), cs) || pi_multiple(cs) !== nothing)) && return nothing
    return vs, cs
end
# Σ cs = r·π with r rational, 12r an integer, and an exact cos, sin (multiples of π/6, π/4): 12r, else nothing
function pi_multiple(cs)
    any(((c, _),) -> has_param(c, "\0"), cs) && return nothing   # (π is not a parameter)
    v = try
        sum(sg * term_value(c, "\0", 0.0) for (c, sg) in cs) / π
    catch
        return nothing
    end
    (isfinite(real(v)) && abs(imag(v)) < 1.0e-12) || return nothing
    k = round(Int, 12 * real(v))
    (abs(12 * real(v) - k) < 1.0e-9 && (k % 2 == 0 || k % 3 == 0)) || return nothing
    return k
end
# (cos, sin) of kπ/12 (k even or a multiple of 3) as terms q·√s
function exact_cos_sin(b::Builder, k::Int)
    d = mod(15 * k, 360)
    base = Dict(
        0 => ((1, 1), (0, 1)), 30 => ((1 // 2, 3), (1 // 2, 1)), 45 => ((1 // 2, 2), (1 // 2, 2)),
        60 => ((1 // 2, 1), (1 // 2, 3)), 90 => ((0, 1), (1, 1))
    )
    q = d ÷ 90                                          # quadrant: rotate by 90° q times
    (cq, sq) = base[d - 90q]
    for _ in 1:q
        cq, sq = ((-sq[1], sq[2]), cq)
    end
    t((r, sv)) = iszero(r) ? b.lift(0) : isone(sv) ? cterm(b, Q(r)) :
        isone(r) ? mk(b, :sqrt, b.lift(sv)) : mk(b, :*, cterm(b, Q(r)), mk(b, :sqrt, b.lift(sv)))
    return t(cq), t(sq)
end

# f is a polynomial in x with coefficients involving the radicals of radicand ut only (no other poles)
function poly_times_radicals(f, xk::String, ut)
    us = string(ut)
    hook(t, T) = (rp = isnode(t) ? radical_parts(t) : nothing; (rp !== nothing && string(rp[2]) == us) ? sym_const(T, t) : nothing)
    T, el = try
        build_tower(f, xk; subst = hook)
    catch e
        (e isa RischNotImplemented || e isa RischError) || rethrow()
        return false
    end
    return isempty(T.levels) && degree(el.den) == 0
end

function constant_over_poly_radicand(f, x, xk::String, rads, build, lift)
    @nospecialize f x
    isempty(rads) && return nothing
    us = string(rads[1][2])
    all(((_, u),) -> string(u) == us, rads) || return nothing
    q = radicand_element(rads[1][2], xk)
    (q === nothing || degree(q.num) != 0 || degree(q.den) < 2) && return nothing
    n0 = q.num.c[1]                                  # κ/V with κ = |n0| > 0, V = sign(n0)·den (16/(1 - x²) from -16/(x² - 1))
    κ = abs(n0)
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    V = frac_term(bd, frac(n0 > 0 ? q.den : -q.den))
    function walk(t)
        safe_iscall(t) || return t
        args = arguments(t)
        isempty(args) && return t
        rp = radical_parts(t)
        if rp !== nothing && string(rp[2]) == us
            e = rp[1]
            ke = rat_sqrt(κ)                             # κ^e: rational when κ is a square and e has denominator 2
            k = (denominator(e) == 2 && ke !== nothing) ? bd.lift(ke^Int(numerator(e))) : mk(bd, :^, bd.lift(κ), bd.lift(e))
            return mk(bd, :*, k, mk(bd, :^, V, bd.lift(-e)))
        end
        return bd.build(op_function(t), (walk(a) for a in args)...)
    end
    return walk(f)
end

# step SR: x only in c xᵏ (one c with a parameter, one integer k ≥ 1, as 1/(a + b acosh(1 + d x²))², sample 2749): with
# y = c^(1/k) x, ∫ f dx = c^(-1/k) ∫ g(y) dy, g free of c; a constant field extension keeps elementarity, so g's
# NotElementary is f's, at every sign of c. A refusal test only (g's answer, with c^(1/k), is not used): `nothing` else.
function scaled_refusal(f, x, xk::String, build, lift, verify::Bool)
    @nospecialize f x
    bd = Builder(build === nothing ? auto_build(f, x) : build, lift === nothing ? auto_lift(f, x) : lift, x)
    isxv(t) = !isnode(t) && string(t) == xk
    function xpow(t)                                       # k for x or x^k (k a positive integer literal)
        isxv(t) && return 1
        if isnode(t) && opname(operation(t)) === :^ && length(arguments(t)) == 2 && isxv(arguments(t)[1])
            k = leaf_rational(arguments(t)[2])
            k !== nothing && isone(denominator(k)) && k >= 1 && return Int(k)
        end
        return nothing
    end
    key = Ref{Any}(nothing)
    ok = Ref(true)
    function walk(t)
        ok[] || return t
        isnode(t) || (isxv(t) && (ok[] = false); return t)
        if opname(operation(t)) === :*
            as = arguments(t)
            js = findall(a -> depends_on(a, xk), as)
            if length(js) == 1 && (k = xpow(as[js[1]])) !== nothing
                cs = Any[a for (j, a) in enumerate(as) if j != js[1]]
                c = length(cs) == 1 ? cs[1] : mk(bd, :*, cs...)
                kk = (string(c), k)
                (has_param(c, xk) && (key[] === nothing || key[] == kk)) || (ok[] = false; return t)
                key[] = kk
                return k == 1 ? bd.x : mk(bd, :^, bd.x, bd.lift(k))
            end
        end
        xpow(t) !== nothing && (ok[] = false; return t)
        return term_rebuild(bd, t, Any[walk(a) for a in arguments(t)])
    end
    g = walk(f)
    (ok[] && key[] !== nothing) || return nothing
    try
        risch_integrate(g, x; build = build, lift = lift, verify = verify)
    catch e
        e isa NotElementary && throw(NotElementary("with y = (" * key[][1] * ")^(1/" * string(key[][2]) * ") " * xk * ": " * e.msg))
        (e isa RischNotImplemented || e isa DivideError) || rethrow()
    end
    return nothing
end
