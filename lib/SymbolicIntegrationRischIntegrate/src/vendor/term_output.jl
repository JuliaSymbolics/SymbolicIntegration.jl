# ---------------------------------------------------------------------------
# Output: build a term from the exact result, by *calling operations as functions*
# ---------------------------------------------------------------------------
fitint(n::BigInt) = typemin(Int) <= n <= typemax(Int) ? Int(n) : n
function num(c::Q)
    n, d = numerator(c), denominator(c)
    isone(d) && return fitint(n)
    return (typemin(Int) <= n <= typemax(Int) && d <= typemax(Int)) ? Int(n) // Int(d) : c
end

# A generator tⱼ of a transcendental constant field ℚ(t₁, …, tₖ) (Step 6): tⱼ = exp(arg) or
# log(arg), arg ∈ ℚ. The field type only knows "k indeterminates"; what they stand for is
# this list, kept by the tower (`T.consts`) and by the Builder (for output).
struct ConstGen
    kind::Symbol          # :exp, :log, :expi, :sym (a symbolic parameter, step SY) or :symlog (its log)
    arg::Q
    term::Any             # :sym: the user's symbol (printed back as itself), else nothing
end
ConstGen(kind::Symbol, arg::Q) = ConstGen(kind, arg, nothing)
symname(g::ConstGen) = g.kind in (:sym, :symlog) ? string(g.term) : ""
Base.:(==)(a::ConstGen, b::ConstGen) = a.kind === b.kind && a.arg == b.arg && symname(a) == symname(b)
Base.hash(g::ConstGen, h::UInt) = hash(symname(g), hash(g.arg, hash(g.kind, h)))

struct Builder
    build::Any
    lift::Any
    x::Any
    consts::Vector{ConstGen}  # meaning of the indeterminates of the constant field (output)
end
Builder(build, lift, x) = Builder(build, lift, x, ConstGen[])
"""
    polylog(n, z)

The polylogarithm Liₙ(z) = Σₖ zᵏ/kⁿ (principal branch, cut [1, ∞)); real for real z ≤ 1. RischIntegrate uses it
in answers such as ∫ x/(a + b sin x) dx, written as Rubi writes them (step PX).
"""
function polylog(n::Real, z::Number)
    v = PolyLog.li(Int(n), z)
    return (z isa Real && z <= 1) ? real(v) : v
end
# (a numeric check in complex values: the order n as a complex number with a zero imaginary part)
polylog(n::Complex, z::Number) = iszero(imag(n)) ? polylog(real(n), z) : throw(DomainError(n, "polylog: non-real order"))

function exp_ratio_primitive(u::Real)
    iszero(u) && return -real(li2(one(u)))
    z = exp(-u)
    log_value = abs(z) < 1 / 2 ? log1p(-z) : log(abs(-expm1(-u)))
    return u * log_value - real(li2(z))
end

function exp_ratio_primitive(u::Complex)
    iszero(imag(u)) && return exp_ratio_primitive(real(u))
    z = exp(-u)
    log_value = abs(z) < 1 / 2 ? log1p(-z) : log(1 - z)
    return u * log_value - li2(z)
end

const OPS = Dict{Symbol, Function}(
    :+ => +, :* => *, :/ => /, :^ => ^, :exp => exp,
    :log => log, :atan => atan, :sqrt => sqrt,
    :sin => sin, :cos => cos, :tan => tan, :cot => cot, :sec => sec, :csc => csc,
    :sinh => sinh, :cosh => cosh, :tanh => tanh, :coth => coth, :sech => sech, :csch => csch,
    :asin => asin, :acos => acos, :acot => acot, :acsc => acsc, :asec => asec,
    # SpecialFunctions (Step 8a): Ei, Si, Ci, erf, erfi
    :Ei => expinti, :Si => sinint, :Ci => cosint, :erf => erf, :erfi => erfi,
    # PolyLog (step DL): the dilogarithm Li₂
    :li2 => li2, :polylog => polylog, :exp_ratio_primitive => exp_ratio_primitive
)
mk(b::Builder, name::Symbol, args...) = b.build(OPS[name], args...)
# the function of a term's operation; the operation of an Expr is a Symbol: the function of OPS or
# of Base with that name (expinti, sinh, …), else the Symbol itself
function op_function(t)
    op = operation(t)
    n = opname(op)
    haskey(OPS, n) && return OPS[n]
    n === :- && return (-)
    op isa Union{Symbol, AbstractString} || return op
    for f in values(OPS)
        nameof(f) === n && return f
    end
    return isdefined(Base, n) && (f = getfield(Base, n)) isa Function ? f : op
end

# a constant of the differential field as a term (part of the constant-field interface;
# only C = ℚ is implemented: rationals are lifted into the package's number type)
cterm(b::Builder, c::Q) = b.lift(num(c))
function cterm(b::Builder, c::QS{d}) where {d}         # a + b√d, with sqrt(d) kept symbolic
    iszero(c.b) && return cterm(b, c.a)
    r = mk(b, :sqrt, b.lift(d))
    s = isone(c.b) ? r : mk(b, :*, cterm(b, c.b), r)
    return iszero(c.a) ? s : mk(b, :+, cterm(b, c.a), s)
end
cterm(b::Builder, c) = throw(
    RischNotImplemented(
        "output of constants of type $(typeof(c)) is not implemented"
    )
)

# constants of ℚ(i) and ℚ(i)(√d) in real-form output: they must be real (Step 7). An answer in complex form (step
# PX: Li_{j+1}(θ/r) with non-real r, written as Rubi does) is printed with COMPLEX_OUT set: re + im·i.
const COMPLEX_OUT = Base.ScopedValues.ScopedValue(false)
function cterm(b::Builder, c::QI)
    if !iszero(c.im)
        COMPLEX_OUT[] || throw(RischError("a non-real constant $c reached the real-form output"))
        it = isone(c.im) ? b.lift(im) : b.build(*, cterm(b, c.im), b.lift(im))
        return iszero(c.re) ? it : b.build(+, cterm(b, c.re), it)
    end
    return cterm(b, c.re)
end
function cterm(b::Builder, c::QSB{d, QI}) where {d}
    if !(iszero(c.a.im) && iszero(c.b.im))
        COMPLEX_OUT[] || throw(RischError("a non-real constant $c reached the real-form output"))
        r = b.build(sqrt, b.lift(d))
        return iszero(c.b) ? cterm(b, c.a) : b.build(+, cterm(b, c.a), b.build(*, cterm(b, c.b), r))
    end
    return cterm(b, QS{d}(c.a.re, c.b.re))
end

# c ∈ ℚ(t₁, …, tₖ) = B(tₖ): a rational function of tₖ with coefficients in B, tₖ from b.consts
function cterm(b::Builder, c::Frac{<:UPoly})
    k = cdepth(typeof(c))
    k <= length(b.consts) || throw(
        RischError(
            "constant field with $k generators but only $(length(b.consts)) are described"
        )
    )
    b.consts[k].kind === :expi && return cterm_expi(b, c, b.consts[k].arg)
    t = constgen_term(b, b.consts[k])
    n = cpoly_term(b, c.num, t)
    return isone(c.den) ? n : mk(b, :/, n, cpoly_term(b, c.den, t))
end
# a real (σ-invariant) constant c ∈ B(τ), τ = e^(i·a): c = (N·σD)/(D·σD) with σ-invariant Laurent
# polynomials in τ, written with cos(k·a) and sin(k·a) (as for a :trig level of a tower)
function cterm_expi(b::Builder, c::Frac{<:UPoly}, a::Q)
    if COMPLEX_OUT[]                                    # (complex form, step PX: a rational function of e^(i·a))
        τ = mk(b, :exp, mk(b, :*, b.lift(im), cterm(b, a)))
        n = cpoly_term(b, c.num, τ)
        return isone(c.den) ? n : mk(b, :/, n, cpoly_term(b, c.den, τ))
    end
    B = eltype(c.num.c)
    sD = Dict{Int, B}(-(j - 1) => cconj_g(b.consts, d) for (j, d) in enumerate(c.den.c) if !iszero(d))
    A = laurent_mul(laurent_of(c.num), sD)
    Bd = laurent_mul(laurent_of(c.den), sD)
    n = cterm_laurent(b, A, a, B)
    if length(Bd) == 1 && haskey(Bd, 0)
        return isone(Bd[0]) ? n : mk(b, :/, n, cterm(b, Bd[0]))
    end
    return mk(b, :/, n, cterm_laurent(b, Bd, a, B))
end
function cterm_laurent(b::Builder, L::Dict, a::Q, ::Type{B}) where {B}
    all(k -> haskey(L, -k), keys(L)) || throw(RischError("a constant in the real-form output is not real"))
    I = cimag(B)
    ts = Any[]
    c0 = get(L, 0, zero(B))
    iszero(c0) || push!(ts, cterm(b, c0))
    for k in sort([k for k in keys(L) if k > 0])
        ck, cm = L[k], L[-k]
        ka = cterm(b, k * a)
        for (coef, fn) in ((ck + cm, :cos), (I * (ck - cm), :sin))
            iszero(coef) && continue
            tr = mk(b, fn, ka)
            push!(ts, isone(coef) ? tr : mk(b, :*, cterm(b, coef), tr))
        end
    end
    isempty(ts) && return b.lift(0)
    return length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
end

constgen_term(b::Builder, g::ConstGen) =
    g.kind === :exp ? mk(b, :exp, cterm(b, g.arg)) :
    g.kind === :log ? mk(b, :log, cterm(b, g.arg)) :
    g.kind === :sym ? g.term :
    g.kind === :symlog ? mk(b, :log, g.term) :
    throw(RischError("unknown constant generator kind $(g.kind)"))
function cpoly_term(b::Builder, p::UPoly, t)
    iszero(p) && return b.lift(0)
    ts = Any[]
    for (i, c) in enumerate(p.c)
        iszero(c) && continue
        k = i - 1
        if k == 0
            push!(ts, cterm(b, c))
        else
            tk = k == 1 ? t : mk(b, :^, t, b.lift(k))
            push!(ts, isone(c) ? tk : mk(b, :*, cterm(b, c), tk))
        end
    end
    return length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
end

default_build(op, args...) = op(args...)

# Constants such as sqrt(3) must stay symbolic. Callable term types (SimpleExpressions, SymJ) defer
# evaluation only when a symbolic variable is involved, so a call on constants only is built with
# TermInterface's `maketerm` for the variable's type, trying both conventions for `head` (as
# GruntzLimit does); a power n^(p/2) or n^(p/3) is built from sqrt or cbrt, which such types keep
# exact where they may fold a numeric power to a float. Failing that, the operation is evaluated
# (the result is then a plain number). `@nospecialize`: compiled once, not per argument types.
function maketerm_call(T, op, args)
    @nospecialize
    for TT in unique(Any[T, Base.typename(T).wrapper])
        for attempt in (
                () -> maketerm(TT, op, Any[args...], nothing),
                () -> maketerm(TT, :call, Any[op; args...], nothing),
            )
            try
                r = attempt()
                r isa Function && return r
            catch
            end
        end
    end
    return nothing
end
function deferred_call(x, op, args)
    @nospecialize
    mt(o, a) = maketerm_call(typeof(x), o, a)
    if op in EXACT_OPS && all(a -> a isa Number, args)    # an integer value (sqrt(1), log(1)) as an integer
        v = op(args...)
        v isa AbstractFloat && isinteger(v) && abs(v) < 2^53 && return Int(v)
    end
    if op === (^) && length(args) == 2
        r = root_power(mt, args[1], args[2])
        r === nothing || return r
    end
    r = mt(op, args)
    return r === nothing ? op(args...) : r
end
# n^e for a number n and e = p/2 or p/3, from sqrt(n) or cbrt(n) built by `mt`; nothing otherwise
function root_power(mt, n, e)
    @nospecialize
    (n isa Number && e isa Rational && denominator(e) in (2, 3)) || return nothing
    root = mt(denominator(e) == 2 ? sqrt : cbrt, Any[n])
    return root === nothing ? nothing : isone(numerator(e)) ? root : root^numerator(e)
end
function auto_build(f, x)
    typeof(x) <: Function || return x isa Number ? default_build : (op, args...) -> exact_call(x, op, args)
    return (op, args...) -> any(a -> a isa Function, args) ? op(args...) : deferred_call(x, op, args)
end

# Other term types (SymbolicUtils): a call of sqrt, cbrt, log or exp on numbers only is built with
# TermInterface's `maketerm` for the type of the variable, which keeps it unevaluated (sqrt(2), not
# 1.414…); an integer value (sqrt(1), log(1)) is returned as an integer. An operation without a
# method for the arguments (PolyLog.li2 of a term) is built with `maketerm` too. If the type does
# not build such a term, the operation is applied to the numbers as terms, a * one(x) (Giac.jl,
# whose `maketerm` evaluates sqrt(2) to a float), else to the numbers (or its MethodError raised).
const EXACT_OPS = (sqrt, cbrt, log, exp)
const REAL_SCALAR_OPS = Set{Function}()
function exact_call(x, op, args)
    T = typeof(x)
    function make()
        if op in REAL_SCALAR_OPS
            r = try
                maketerm(T, op, Any[args...], nothing; type = Real)
            catch
                nothing
            end
            r isa T && return r
        end
        r = try
            maketerm(T, op, Any[args...], nothing)
        catch
            nothing
        end
        return r isa T ? r : nothing
    end
    lifted() = (
        r = try
            op((a * one(x) for a in args)...)
        catch
            nothing
        end; r isa T ? r : nothing
    )
    if op in EXACT_OPS && all(a -> a isa Number, args)
        v = op(args...)
        v isa AbstractFloat && isinteger(v) && abs(v) < 2^53 && return Int(v)
        r = make()
        r === nothing && (r = lifted())
        return r === nothing ? v : r
    end
    return try
        op(args...)
    catch e
        e isa MethodError || rethrow()
        r = make()
        r === nothing ? rethrow() : r
    end
end

function auto_lift(f, x)
    for t in (f, x)
        if t isa Number && !(t isa Real)
            T = typeof(t)
            return v -> try
                T(v)
            catch
                v
            end
        end
    end
    return identity
end

function poly_term(b::Builder, p::UPoly)
    iszero(p) && return b.lift(0)
    ts = Any[]
    for (i, c) in enumerate(p.c)
        iszero(c) && continue
        k = i - 1
        if k == 0
            push!(ts, cterm(b, c))
        else
            xk = k == 1 ? b.x : mk(b, :^, b.x, b.lift(k))
            push!(ts, isone(c) ? xk : mk(b, :*, cterm(b, c), xk))
        end
    end
    return length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
end
frac_term(b::Builder, f::Frac{<:UPoly}) =
    isone(f.den) ? poly_term(b, f.num) : mk(b, :/, poly_term(b, f.num), poly_term(b, f.den))

# a log argument as a term; a monic perfect square v² (the real form log|v| = log(v²)/2, step RL)
# is printed as v^2
function log_arg_term(b::Builder, w::UPoly)
    if degree(w) >= 2 && isone(lc(w))
        sf = squarefree(w)
        if !isempty(sf) && all(iseven(k) for (_, k) in sf)
            v = prod(p^(k ÷ 2) for (p, k) in sf)
            return mk(b, :^, poly_term(b, v), b.lift(2))
        end
    end
    return poly_term(b, w)
end
log_arg_term(b::Builder, f::Frac) =
    isone(f.den) ? log_arg_term(b, f.num) : mk(b, :/, log_arg_term(b, f.num), log_arg_term(b, f.den))

function to_term(b::Builder, res::RationalIntegral)
    ts = Any[]
    iszero(res.rational) || push!(ts, frac_term(b, res.rational))
    for (c, w) in res.logs
        l = mk(b, :log, log_arg_term(b, w))
        push!(ts, isone(c) ? l : mk(b, :*, cterm(b, c), l))
    end
    for (c, u) in res.atans
        l = mk(b, :atan, frac_term(b, u))
        push!(ts, isone(c) ? l : mk(b, :*, cterm(b, c), l))
    end
    for q in res.quads
        if q isa RationalIntegral || q isa QuarticNested || q isa BiquadTerm || q isa BiquadRoots
            push!(ts, to_term(b, q))
        elseif q isa QuadLog
            r = mk(b, :sqrt, b.lift(q.d))
            top = mk(b, :+, poly_term(b, q.U), mk(b, :*, r, poly_term(b, q.V)))
            bot = mk(b, :+, poly_term(b, q.U), mk(b, :*, b.lift(-1), r, poly_term(b, q.V)))
            ratio = mk(b, :/, top, bot)
            l = mk(b, :log, q.sq ? mk(b, :^, ratio, b.lift(2)) : ratio)
            β = q.sq ? q.β / 2 : q.β
            push!(ts, isone(β) ? mk(b, :*, r, l) : mk(b, :*, cterm(b, β), r, l))
        else
            r = mk(b, :sqrt, b.lift(q.e))
            arg = q.inverted ? mk(b, :/, frac_term(b, q.u), r) : mk(b, :*, r, frac_term(b, q.u))
            l = mk(b, :atan, arg)
            push!(ts, isone(q.c) ? mk(b, :*, r, l) : mk(b, :*, b.lift(num(q.c)), r, l))
        end
    end
    isempty(ts) && return b.lift(0)
    return length(ts) == 1 ? ts[1] : mk(b, :+, ts...)
end
