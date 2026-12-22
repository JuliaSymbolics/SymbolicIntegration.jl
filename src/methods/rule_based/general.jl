# ===== Special functions from a lot of packages

# functions from SpecialFunctions.jl used:
# SpecialFunctions.expinti(x)
# SpecialFunctions.expint(nu, z)
# SpecialFunctions.gamma(x, y)
# SpecialFunctions.sinint(x)
# SpecialFunctions.cosint(x)
# SpecialFunctions.gamma(x)
# SpecialFunctions.loggamma
# SpecialFunctions.erfi
# SpecialFunctions.erf
# SpecialFunctions.besselj(nu, z)
# SpecialFunctions.bessely(nu, z)
# SpecialFunctions.besseli(nu, z)
# SpecialFunctions.besselk(nu, z)
# SpecialFunctions.hankelh1(nu, z)
# SpecialFunctions.hankelh2(nu, z)
# SpecialFunctions.airyai(z)
# SpecialFunctions.airybi(z)
# SpecialFunctions.airyaiprime(z)
# SpecialFunctions.airybiprime(z)

using SpecialFunctions: SpecialFunctions

using Elliptic: Elliptic
@register_symbolic Elliptic.F(phi, m) # incomplete first kind
@register_symbolic Elliptic.E(phi, m) # incomplete second kind
@register_symbolic Elliptic.E(m) false # complete second kind
@register_symbolic Elliptic.Pi(nu, phi, m) # incomplete third kind

# changing name bc the . does no good in translation script
elliptic_f(phi, m) = Elliptic.F(phi, m)
elliptic_e(m) = Elliptic.E(m)
elliptic_e(phi, m) = Elliptic.E(phi, m)
elliptic_pi(nu, phi, m) = Elliptic.Pi(nu, phi, m)
elliptic_pi(nu, m) = Elliptic.Pi(nu, π / 2, m)

using HypergeometricFunctions: HypergeometricFunctions
"""
Calculates the 2F1 Hypergeometric function using the HypergeometricFunctions.jl package,
but also wraps the inputs in Complex numbers. so:
hypergeometric2f1(a, b, c, z) = HypergeometricFunctions._₂F₁(Complex(a), Complex(b), Complex(c), Complex(z))
"""
hypergeometric2f1(a, b, c, z) = HypergeometricFunctions._₂F₁(Complex(a), Complex(b), Complex(c), Complex(z))
@register_symbolic hypergeometric2f1(a, b, c, z)

"""
Calculates the pFq Hypergeometric function using the HypergeometricFunctions.jl package,
but also wraps the inputs in Complex numbers. so:  
hypergeometricpFq(a, b, z) = HypergeometricFunctions.pFq(a, b, Complex(z))
"""
hypergeometricpFq(a, b, z) = HypergeometricFunctions.pFq(a, b, Complex(z))
@register_symbolic hypergeometricpFq(a::AbstractVector, b::AbstractVector, z)

appell_f1(a, b, c, d, e, z) = println("AppellF1 function is not implemented yet")
@register_symbolic appell_f1(a, b, c, d, e, z)

using PolyLog: PolyLog

_polylog_decrement(n) = iszero(n) ? -1 : n - 1

function _polylog_zero_derivative(::Type{T}, k::Integer, n::Real) where {T <: AbstractFloat}
    k == 1 && return one(T)
    nf = convert(T, n)
    if k <= 20
        res = T(factorial(Int(k))) / T(k)^nf
        isfinite(res) && return res
    end
    return exp(SpecialFunctions.loggamma(T(k) + one(T)) - nf * log(T(k)))
end

function _polylog_reli_derivative_series(k::Int, n::Real, z)
    w = _euler_primal(z)
    T = typeof(w)
    t0 = _polylog_zero_derivative(T, k, n)
    z isa AbstractFloat && iszero(z) && return t0
    s = t0 * one(z)
    term = s
    nf = convert(T, n)
    z_abs = abs(w)
    tol = eps(T)
    maxiter = max(1000, 10 * precision(w))
    for m in 1:maxiter
        j = m + k
        ratio = (T(j) / T(m)) * (T(j - 1) / T(j))^nf
        term *= ratio * z
        if !(z isa AbstractFloat) && iszero(w)
            term + zero(z) === zero(z) && return s
            s += term
            continue
        end
        s += term
        r_next = (one(T) + T(k) / T(m + 1)) * (nf < zero(T) ? (one(T) + inv(T(j)))^(-nf) : one(T)) * z_abs
        if r_next < one(T)
            tail = (abs(_euler_primal(term)) * r_next) / (one(T) - r_next)
            !(z isa AbstractFloat) && (tail *= m + 2)
            tail <= tol * max(abs(_euler_primal(s)), floatmin(T)) && return s
        end
    end
    return s
end

function polylog_reli_derivative(k::Integer, n::Real, z::Real)
    zf = float(z)
    k_int = Int(k)
    w = _euler_primal(zf)
    abs(w) <= one(w) / 4 && return _polylog_reli_derivative_series(k_int, n, zf)
    C = k_int > 20 ? BigInt : Int
    coeffs = C[1]
    for current in 1:(k_int - 1)
        next = Vector{C}(undef, current + 1)
        for m in 1:(current + 1)
            next[m] = (m > 1 ? coeffs[m - 1] : zero(C)) - current * (m <= current ? coeffs[m] : zero(C))
        end
        coeffs = next
    end
    order = _polylog_decrement(n)
    total = coeffs[1] * PolyLog.reli(order, zf)
    for m in 2:k_int
        order = _polylog_decrement(order)
        total += coeffs[m] * PolyLog.reli(order, zf)
    end
    return total / zf^k_int
end
@register_symbolic polylog_reli_derivative(k::Integer, n::Real, z::Real)
@register_derivative polylog_reli_derivative(k, n, z) 3 begin
    polylog_reli_derivative(SymbolicUtils.unwrap_const(k) + 1, n, z)
end

@register_symbolic PolyLog.reli(n::Real, z)
PolyLog.reli(n::Integer, z::Num) = invoke(PolyLog.reli, Tuple{Real, Num}, n, z)
@register_derivative PolyLog.reli(n, z) 2 polylog_reli_derivative(1, n, z)

# `d / b` times an antiderivative of `x / expm1(rate * x)` (times `exp(rate * x)` when
# `weighted`) vanishing at the origin. The arguments are converted to a common floating-point
# type of at least `Float64` before any arithmetic, since integers wrap and narrow literals
# overflow or underflow in their own type.
function removable_euler_arguments(x, rate, d, b)
    W = float(promote_type(typeof(x), typeof(rate), typeof(d), typeof(b), Float64))
    return convert(W, x), convert(W, rate), convert(W, d) / convert(W, b)
end

function removable_euler_primitive(x::Real, rate::Real, weighted::Bool, d::Real, b::Real)
    x, rate, scale = removable_euler_arguments(x, rate, d, b)
    u = (weighted ? rate : -rate) * x
    iszero(u) && return x / rate * scale
    u < 0 && return -x / rate * (PolyLog.reli(2, -expm1(u)) / u) * scale
    # Li₂(1 - exp(u)) + Li₂(1 - exp(-u)) = -u²/2.
    # The quadratic term is free of `rate` so that an overflowing `u` leaves it finite.
    quadratic = (weighted ? x^2 : -x^2) / 2
    return (x / rate * (PolyLog.reli(2, -expm1(-u)) / u) + quadratic) * scale
end
@register_symbolic removable_euler_primitive(x, rate, weighted::Bool, d, b)

function euler_mul_exp_neg(x, u)
    iszero(x) && return zero(x) * zero(u)
    return copysign(exp(log(abs(x)) - u), x)
end

function euler_div_expm1(numer, u)
    u > zero(u) && return -euler_mul_exp_neg(numer, u) / expm1(-u)
    return numer / expm1(u)
end

function euler_div_expm1(numer, u, scale)
    if !(u > zero(u))
        return euler_div_expm1(numer, u) * scale
    end
    iszero(numer) && return zero(numer) * scale
    iszero(scale) && return zero(scale) + zero(numer)
    # Put `scale` in the exponent so `scale * exp(-u)` is rounded in range.
    logmag = log(abs(numer)) + log(abs(scale)) - u
    signed = copysign(exp(logmag), numer) * sign(scale)
    return -signed / expm1(-u)
end

function removable_euler_integrand(x::Real, rate::Real, weighted::Bool, d::Real, b::Real)
    x, rate, scale = removable_euler_arguments(x, rate, d, b)
    u = (weighted ? -rate : rate) * x
    w = _euler_primal(u)
    if abs(w) <= one(w) / 2
        return (scale / rate) * euler_bernoulli_series_derivative(0, u)
    end
    return euler_div_expm1(x, u, weighted ? -scale : scale)
end
@register_symbolic removable_euler_integrand(x, rate, weighted::Bool, d, b)

function _euler_bernoulli(::Type{T}, k::Int, prec::Int) where {T <: AbstractFloat}
    k == 0 && return one(T)
    k == 1 && return -one(T) / 2
    isodd(k) && return zero(T)
    q = Nemo.bernoulli(k)
    if T === BigFloat
        if precision(BigFloat) == prec
            return BigFloat(q)
        end
        return setprecision(BigFloat, prec) do
            BigFloat(q)
        end
    end
    return convert(T, Rational{BigInt}(q))
end

_euler_primal(x::AbstractFloat) = x
function _euler_primal(x::Real)
    T = typeof(x)
    if isconcretetype(T) && hasfield(T, :value)
        return _euler_primal(getfield(x, :value))
    end
    return float(x)
end

function _euler_term_majorant(m, k, t_abs::T, twopi) where {T <: AbstractFloat}
    if k == 0
        return one(T)
    elseif k == 1
        return (T(1) / 2) * t_abs^m
    elseif isodd(k)
        return zero(T)
    end
    # |B_{2n}| = 2*ζ(2n)*(2n)!/(2π)^{2n} < 4*(2n)!/(2π)^{2n}; 8 covers rounding.
    mag = T(8)
    for j in 1:(k - m)
        mag *= (m + j) / twopi
    end
    return mag * (t_abs / twopi)^m
end

function _euler_tail_bound(m_start, order, t_abs::T) where {T <: AbstractFloat}
    twopi = 2 * T(π)
    total = zero(T)
    tiny = eps(T)
    stagnant = 0
    for m in m_start:(m_start + 256)
        maj = _euler_term_majorant(m, m + order, t_abs, twopi)
        total += maj
        if iszero(t_abs) && m > 0
            return total
        elseif maj <= tiny * max(total, one(T))
            stagnant += 1
            stagnant >= order + 3 && return total
        else
            stagnant = 0
        end
    end
    return total
end

function _euler_bernoulli_series_raw(order::Int, t)
    w = _euler_primal(t)
    T = typeof(w)
    prec = precision(w)
    b0 = _euler_bernoulli(T, order, prec)
    if t isa AbstractFloat && iszero(t)
        return b0, abs(b0)
    end
    s = b0 * one(t)
    term_pow = one(t)
    max_term = abs(b0)
    t_abs = abs(w)
    tol = eps(T)
    maxn = max(64, 2 * prec + 2 * order)
    for n in 1:maxn
        term_pow = (term_pow * t) / n
        if !(t isa AbstractFloat) && iszero(w)
            term_pow + zero(t) === zero(t) && return s, max_term
            coeff = _euler_bernoulli(T, n + order, prec)
            iszero(coeff) && continue
            s += coeff * term_pow
            continue
        end
        coeff = _euler_bernoulli(T, n + order, prec)
        if !iszero(coeff)
            term = coeff * term_pow
            s += term
            max_term = max(max_term, abs(_euler_primal(term)))
        end
        tail = _euler_tail_bound(n + 1, order, t_abs)
        !(t isa AbstractFloat) && (tail *= n + 2)
        if tail <= tol * max(abs(_euler_primal(s)), floatmin(T))
            return s, max_term
        end
    end
    return s, max_term
end

function euler_bernoulli_series_derivative(order, t)
    ord = Int(order)
    s, max_term = _euler_bernoulli_series_raw(ord, t)
    if t isa AbstractFloat && isfinite(s) && max_term > 64 * abs(s)
        T = typeof(t)
        extra = iszero(s) ? 128 : min(512, ceil(Int, log2(max_term / abs(s))))
        prec = precision(t) + extra + 64
        hi = setprecision(BigFloat, prec) do
            _euler_bernoulli_series_raw(ord, BigFloat(t; precision = prec))[1]
        end
        return T === BigFloat ? BigFloat(hi; precision = precision(t)) : convert(T, hi)
    end
    return s
end

function _euler_scaled_recurrence_raw(order::Int, v)
    T = typeof(_euler_primal(v))
    r = inv(-expm1(-v))
    hs = Vector{typeof(v)}(undef, order + 1)
    hs[1] = v * r
    order == 0 && return hs[1], abs(_euler_primal(hs[1]))
    hs[2] = r * (one(v) - hs[1])
    order == 1 && return hs[2], abs(_euler_primal(r)) * max(one(T), abs(_euler_primal(hs[1])))
    max_term = zero(T)
    for n in 2:order
        s = zero(v)
        c = T(n)
        for k in 1:n
            term = c * hs[n - k + 1]
            s += term
            if n == order
                max_term = max(max_term, abs(_euler_primal(r * term)))
            end
            if k < n
                c = (c * (n - k)) / (k + 1)
            end
        end
        hs[n + 1] = -r * s
    end
    return hs[order + 1], max_term
end

function _euler_recurrence_lost_bits(order::Int, v_primal::AbstractFloat)
    order <= 0 && return 0
    v_primal > 1.0e8 && return 0
    vf = Float64(v_primal)
    return ceil(Int, order * log2(hypot(vf, 2 * Float64(π)) / vf))
end

function _euler_scaled_recurrence(order::Int, v)
    if !(v isa AbstractFloat)
        return _euler_scaled_recurrence_raw(order, v)[1]
    end
    T = typeof(v)
    lost = _euler_recurrence_lost_bits(order, v)
    if lost > 4
        prec = precision(v) + lost + 64
        hi, max_term = setprecision(BigFloat, prec) do
            _euler_scaled_recurrence_raw(order, BigFloat(v; precision = prec))
        end
        if isfinite(hi) && max_term > ldexp(abs(hi), lost + 32)
            extra = iszero(hi) ? 128 : min(1024, ceil(Int, log2(max_term / abs(hi))))
            prec2 = prec + max(extra, 64)
            hi = setprecision(BigFloat, prec2) do
                _euler_scaled_recurrence_raw(order, BigFloat(v; precision = prec2))[1]
            end
        end
        return T === BigFloat ? BigFloat(hi; precision = precision(v)) : convert(T, hi)
    end
    h, max_term = _euler_scaled_recurrence_raw(order, v)
    if isfinite(h) && max_term > 32 * abs(h)
        extra = iszero(h) ? 128 : min(512, ceil(Int, log2(max_term / abs(h))))
        prec = precision(v) + lost + extra + 64
        hi = setprecision(BigFloat, prec) do
            _euler_scaled_recurrence_raw(order, BigFloat(v; precision = prec))[1]
        end
        return T === BigFloat ? BigFloat(hi; precision = precision(v)) : convert(T, hi)
    end
    return h
end

function _euler_apply_exp_scale(h, v, scale, rate, ord::Int, flip_sign::Bool)
    iszero(_euler_primal(scale)) && return zero(scale) * h
    neg = flip_sign ⊻ signbit(_euler_primal(scale)) ⊻ (signbit(_euler_primal(rate)) && isodd(ord - 1))
    logpref = log(abs(scale)) + (ord - 1) * log(abs(rate)) - v
    lp = _euler_primal(logpref)
    T = typeof(lp)
    if lp >= log(floatmin(T)) + T(4) && lp <= log(floatmax(T)) - T(4)
        pref = exp(logpref)
        return (neg ? -pref : pref) * h
    end
    hp = _euler_primal(h)
    if iszero(hp)
        return h isa AbstractFloat ? zero(h) : (neg ? -exp(logpref) : exp(logpref)) * h
    end
    mag = exp(logpref + log(abs(h)))
    return (neg ⊻ signbit(hp)) ? -mag : mag
end

function euler_bernoulli_derivative(order, t)
    ord = Int(order)
    w = _euler_primal(t)
    abs(w) <= one(w) && return euler_bernoulli_series_derivative(ord, t)
    if w > zero(w)
        return exp(-t) * _euler_scaled_recurrence(ord, t)
    end
    v = -t
    h = _euler_scaled_recurrence(ord, v)
    ord == 0 && return v + exp(-v) * h
    ord == 1 && return -one(t) - exp(-v) * h
    val = exp(-v) * h
    return isodd(ord) ? -val : val
end

function removable_euler_integrand_derivative(
        order::Integer, x::Real, rate::Real, weighted::Bool, d::Real, b::Real
    )
    ord = Int(order)
    ord == 0 && return removable_euler_integrand(x, rate, weighted, d, b)
    x, rate, scale = removable_euler_arguments(x, rate, d, b)
    # Weighted integrand: scale * B(-rate * x) / rate, hence a factor (-1)^order.
    u = weighted ? -rate * x : rate * x
    w = _euler_primal(u)
    flip = weighted && isodd(ord)
    if abs(w) <= one(w)
        bp = euler_bernoulli_series_derivative(ord, u)
        flip && (bp = -bp)
        return scale * rate^(ord - 1) * bp
    end
    if w > zero(w)
        h = _euler_scaled_recurrence(ord, u)
        return _euler_apply_exp_scale(h, u, scale, rate, ord, flip)
    end
    v = -u
    h = _euler_scaled_recurrence(ord, v)
    if ord == 1
        bp = -one(u) - exp(-v) * h
        flip && (bp = -bp)
        return scale * bp
    end
    return _euler_apply_exp_scale(h, v, scale, rate, ord, flip ⊻ isodd(ord))
end
@register_symbolic removable_euler_integrand_derivative(
    order::Integer, x::Real, rate::Real, weighted::Bool, d::Real, b::Real
)

@register_derivative removable_euler_primitive(x, rate, weighted, d, b) 1 begin
    removable_euler_integrand(x, rate, SymbolicUtils.unwrap_const(weighted), d, b)
end
@register_derivative removable_euler_integrand(x, rate, weighted, d, b) 1 begin
    removable_euler_integrand_derivative(
        1, x, rate, SymbolicUtils.unwrap_const(weighted), d, b
    )
end
@register_derivative removable_euler_integrand_derivative(order, x, rate, weighted, d, b) 2 begin
    removable_euler_integrand_derivative(
        SymbolicUtils.unwrap_const(order) + 1, x, rate, weighted, d, b
    )
end

function removable_euler_quotient(base, a, b, c, d, e, f, g, m, n, x; weighted)
    SymbolicUtils.unwrap_const(base) === ℯ || return nothing
    eq(m, 1) && eq(n, 1) && eq(c, 0) && eq(e, 0) || return nothing
    constant, exponential = SymbolicUtils.unwrap_const(a), SymbolicUtils.unwrap_const(b)
    if constant isa Real && exponential isa Real
        constant != exponential && constant == -exponential || return nothing
    else
        eq(a, -b) || return nothing
    end
    rate = f * g
    all((d, b, rate)) do parameter
        value = SymbolicUtils.unwrap_const(parameter)
        return value isa Real ? isfinite(value) && !iszero(value) :
            SymbolicUtils.symtype(parameter) <: Real
    end || return nothing

    return removable_euler_primitive(x, rate, weighted, d, b)
end

using FresnelIntegrals: FresnelIntegrals
@register_symbolic FresnelIntegrals.fresnelc(z)
@register_symbolic FresnelIntegrals.fresnels(z)

sinhintegral(x::Any) = println("hyperbolic sine integral Shi(z) function (https://en.wikipedia.org/wiki/Trigonometric_integral#Hyperbolic_sine_integral) is not implemented yet")
@register_symbolic sinhintegral(x)
coshintegral(x::Any) = println("hyperbolic cosine integral Chi(z) function (https://en.wikipedia.org/wiki/Trigonometric_integral#Hyperbolic_cosine_integral) is not implemented yet")
@register_symbolic coshintegral(x)


# ===== Global variables
# symbolic functions
# ∫(intgerand, intgeration variable)
# substitute_after_int is just for when integral inside the real substitute_after_int function is not solved
@syms ∫(var1, var2) substitute_after_int(var1, var2, var3)

# very big arrays containing rules and their identifiers
const RULES = Pair{Expr, Expr}[]
const IDENTIFIERS = String[]

# to use or not the gamma function in integration results
USE_GAMMA = false # TODO make it work with revise and not just with reloading rules

# to print or not the integration steps
VERBOSE = false
# global array of rules identifiers to not print the corresponding rule
# It's needed otherwise rules with subst_and_int would be printed twice
const SILENCE = String[]

all_rules_paths = [
    "9 Miscellaneous/0.1 Integrand simplification rules.jl"

    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.1 (a+b x)^m.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.2 (a+b x)^m (c+d x)^n.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.3 (a+b x)^m (c+d x)^n (e+f x)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.4 (a+b x)^m (c+d x)^n (e+f x)^p (g+h x)^q.jl"

    "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.1 (a+b x^2)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.2 (c x)^m (a+b x^2)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.3 (a+b x^2)^p (c+d x^2)^q.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.4 (e x)^m (a+b x^2)^p (c+d x^2)^q.jl"
    # 5, 6, 7, 8, 9

    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.1 (a+b x^n)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.2 (c x)^m (a+b x^n)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.3 (a+b x^n)^p (c+d x^n)^q.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.4 (e x)^m (a+b x^n)^p (c+d x^n)^q.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.5 (a+b x^n)^p (c+d x^n)^q (e+f x^n)^r.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.6 (g x)^m (a+b x^n)^p (c+d x^n)^q (e+f x^n)^r.jl"

    "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.1 (a+b x+c x^2)^p.jl"
    "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.2 (d+e x)^m (a+b x+c x^2)^p.jl"
    "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.3 (d+e x)^m (f+g x) (a+b x+c x^2)^p.jl" # not most updated version?
    "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.4 (d+e x)^m (f+g x)^n (a+b x+c x^2)^p.jl" # not most updated version?
    # 1.2.1.5

    "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.1 (a+b x^2+c x^4)^p.jl"
    "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.2 (d x)^m (a+b x^2+c x^4)^p.jl"
    "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.3 (d+e x^2)^q (a+b x^2+c x^4)^p.jl"
    # 1.2.2.4

    "1 Algebraic functions/1.2 Trinomial products/1.2.3 General/1.2.3.1 (a+b x^n+c x^(2 n))^p.jl"
    # 1.2.3.2, 1.2.3.3, 1.2.3.4

    "1 Algebraic functions/1.1 Binomial products/1.1.4 Improper/1.1.4.1 (a x^j+b x^n)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.4 Improper/1.1.4.2 (c x)^m (a x^j+b x^n)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.4 Improper/1.1.4.3 (e x)^m (a x^j+b x^k)^p (c+d x^n)^q.jl"

    # 1.2.4.1, 1.2.4.2, 1.2.4.3, 1.2.4.4

    # 1.4.1, 1.4.2

    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.7 P(x) (a+b x)^m (c+d x)^n (e+f x)^p (g+h x)^q.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.6 P(x) (a+b x)^m (c+d x)^n (e+f x)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.5 P(x) (a+b x)^m (c+d x)^n.jl"

    "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.5 P(x) (a+b x^2+c x^4)^p.jl"
    "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.4 (f x)^m (d+e x^2)^q (a+b x^2+c x^4)^p.jl"

    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.7 P(x) (a+b x^n)^p.jl"
    "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.8 P(x) (c x)^m (a+b x^n)^p.jl"

    # TODO 1.3.4 quale?


    "2 Exponentials/2.1 (c+d x)^m (a+b (F^(g (e+f x)))^n)^p.jl"
    "2 Exponentials/2.2 (c+d x)^m (F^(g (e+f x)))^n (a+b (F^(g (e+f x)))^n)^p.jl"
    "2 Exponentials/2.3 Miscellaneous exponentials.jl"


    "3 Logarithms/3.1/3.1.1 (a+b log(c x^n))^p.jl"
    "3 Logarithms/3.1/3.1.2 (d x)^m (a+b log(c x^n))^p.jl"
    "3 Logarithms/3.1/3.1.3 (d+e x^r)^q (a+b log(c x^n))^p.jl"
    "3 Logarithms/3.1/3.1.4 (f x)^m (d+e x^r)^q (a+b log(c x^n))^p.jl"
    "3 Logarithms/3.1/3.1.5 u (a+b log(c x^n))^p.jl"
    "3 Logarithms/3.2/3.2.1 (f+g x)^m (A+B log(e ((a+b x) over (c+d x))^n))^p.jl"
    "3 Logarithms/3.2/3.2.2 (f+g x)^m (h+i x)^q (A+B log(e ((a+b x) over (c+d x))^n))^p.jl"
    "3 Logarithms/3.2/3.2.3 u log(e (f (a+b x)^p (c+d x)^q)^r)^s.jl"
    "3 Logarithms/3.3 u (a+b log(c (d+e x)^n))^p.jl"
    "3 Logarithms/3.4 u (a+b log(c (d+e x^m)^n))^p.jl"
    "3 Logarithms/3.5 Miscellaneous logarithms.jl"


    "4 Trig functions/4.1 Sine/4.1.0/4.1.0.1 (a sin)^m (b trg)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.0/4.1.0.2 (a trg)^m (b tan)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.0/4.1.0.3 (a csc)^m (b sec)^n.jl"

    "4 Trig functions/4.1 Sine/4.1.1/4.1.1.1 (a+b sin)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.1/4.1.1.2 (g cos)^p (a+b sin)^m.jl"
    "4 Trig functions/4.1 Sine/4.1.1/4.1.1.3 (g tan)^p (a+b sin)^m.jl"

    "4 Trig functions/4.1 Sine/4.1.2/4.1.2.1 (a+b sin)^m (c+d sin)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.2/4.1.2.2 (g cos)^p (a+b sin)^m (c+d sin)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.2/4.1.2.3 (g sin)^p (a+b sin)^m (c+d sin)^n.jl"

    "4 Trig functions/4.1 Sine/4.1.3 (a+b sin)^m (c+d sin)^n (A+B sin).jl"

    "4 Trig functions/4.1 Sine/4.1.4/4.1.4.1 (a+b sin)^m (A+B sin+C sin^2).jl"
    "4 Trig functions/4.1 Sine/4.1.4/4.1.4.2 (a+b sin)^m (c+d sin)^n (A+B sin+C sin^2).jl"

    "4 Trig functions/4.1 Sine/4.1.5 trig^m (a cos+b sin)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.6 (a+b cos+c sin)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.7 (d trig)^m (a+b (c sin)^n)^p.jl"
    # 4.1.8
    "4 Trig functions/4.1 Sine/4.1.9 trig^m (a+b sin^n+c sin^(2 n))^p.jl"
    "4 Trig functions/4.1 Sine/4.1.10 (c+d x)^m (a+b sin)^n.jl"
    "4 Trig functions/4.1 Sine/4.1.11 (e x)^m (a+b x^n)^p sin.jl"
    "4 Trig functions/4.1 Sine/4.1.12 (e x)^m (a+b sin(c+d x^n))^p.jl"
    "4 Trig functions/4.1 Sine/4.1.13 (d+e x)^m sin(a+b x+c x^2)^n.jl"

    "4 Trig functions/4.3 Tangent/4.3.1.1 (a+b tan)^n.jl"
    "4 Trig functions/4.3 Tangent/4.3.1.2 (d sec)^m (a+b tan)^n.jl"
    "4 Trig functions/4.3 Tangent/4.3.1.3 (d sin)^m (a+b tan)^n.jl"

    "4 Trig functions/4.5 Secant/4.5.1.1 (a+b sec)^n.jl"
    "4 Trig functions/4.5 Secant/4.5.1.2 (d sec)^n (a+b sec)^m.jl"
    "4 Trig functions/4.5 Secant/4.5.1.3 (d sin)^n (a+b sec)^m.jl"
    "4 Trig functions/4.5 Secant/4.5.1.4 (d tan)^n (a+b sec)^m.jl"
    "4 Trig functions/4.5 Secant/4.5.7 (d trig)^m (a+b (c sec)^n)^p.jl"

    "4 Trig functions/4.7 Miscellaneous/4.7.4 (c trig)^m (d trig)^n.jl"
    "4 Trig functions/4.7 Miscellaneous/4.7.7 F^(c (a+b x)) trig(d+e x)^n.jl"


    "5 Inverse trig functions/5.1 Inverse sine/5.1.1 (a+b arcsin(c x))^n.jl"
    "5 Inverse trig functions/5.1 Inverse sine/5.1.2 (d x)^m (a+b arcsin(c x))^n.jl"

    "5 Inverse trig functions/5.3 Inverse tangent/5.3.1 (a+b arctan(c x^n))^p.jl"
    "5 Inverse trig functions/5.3 Inverse tangent/5.3.2 (d x)^m (a+b arctan(c x^n))^p.jl"


    "7 Inverse hyperbolic functions/7.1 Inverse hyperbolic sine/7.1.1 (a+b arcsinh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.1 Inverse hyperbolic sine/7.1.2 (d x)^m (a+b arcsinh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.1 Inverse hyperbolic sine/7.1.3 (d+e x^2)^p (a+b arcsinh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.1 Inverse hyperbolic sine/7.1.4 (f x)^m (d+e x^2)^p (a+b arcsinh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.1 Inverse hyperbolic sine/7.1.5 u (a+b arcsinh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.1 Inverse hyperbolic sine/7.1.6 Miscellaneous inverse hyperbolic sine.jl"

    "7 Inverse hyperbolic functions/7.2 Inverse hyperbolic cosine/7.2.1 (a+b arccosh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.2 Inverse hyperbolic cosine/7.2.2 (d x)^m (a+b arccosh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.2 Inverse hyperbolic cosine/7.2.3 (d+e x^2)^p (a+b arccosh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.2 Inverse hyperbolic cosine/7.2.4 (f x)^m (d+e x^2)^p (a+b arccosh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.2 Inverse hyperbolic cosine/7.2.5 u (a+b arccosh(c x))^n.jl"
    "7 Inverse hyperbolic functions/7.2 Inverse hyperbolic cosine/7.2.6 Miscellaneous inverse hyperbolic cosine.jl"

    "7 Inverse hyperbolic functions/7.3 Inverse hyperbolic tangent/7.3.1 (a+b arctanh(c x^n))^p.jl"
    "7 Inverse hyperbolic functions/7.3 Inverse hyperbolic tangent/7.3.2 (d x)^m (a+b arctanh(c x^n))^p.jl"
    "7 Inverse hyperbolic functions/7.3 Inverse hyperbolic tangent/7.3.3 (d+e x)^m (a+b arctanh(c x^n))^p.jl"

    "8 Special functions/8.1 Bessel functions.jl"
    "8 Special functions/8.2 Airy functions.jl"
    "8 Special functions/8.3 Error and exponential integral functions.jl"
    "8 Special functions/8.4 Trigonometric integral functions.jl"
]
