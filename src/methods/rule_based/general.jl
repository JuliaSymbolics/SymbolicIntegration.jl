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

# SymbolicUtils/Symbolics register 1-argument `SpecialFunctions.gamma(x)` as monadic,
# but omit the 2-argument upper incomplete gamma `SpecialFunctions.gamma(a, x)` used by
# exponential integration rules (e.g. rules 2_1_4, 2_1_6, 2_3_15, 2_3_26).
function _symbolic_gamma(::Type{V}, a, b) where {V}
    a = Symbolics.unwrap(a)
    b = Symbolics.unwrap(b)
    SymbolicUtils.symtype(a) <: Number || throw(
        ArgumentError(
            "The function $(SpecialFunctions.gamma) cannot be applied to $a which is not a Number-like object."
        )
    )
    SymbolicUtils.symtype(b) <: Number || throw(
        ArgumentError(
            "The function $(SpecialFunctions.gamma) cannot be applied to $b which is not a Number-like object."
        )
    )
    return SymbolicUtils.term(
        SpecialFunctions.gamma,
        SymbolicUtils.Const{V}(a),
        SymbolicUtils.Const{V}(b);
        vartype = V,
    )
end

if !hasmethod(
        SpecialFunctions.gamma,
        Tuple{
            SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
            SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        },
    )
    function SymbolicUtils.promote_symtype(
            ::typeof(SpecialFunctions.gamma),
            ::Type{T},
            ::Type{S},
        ) where {T <: Number, S <: Number}
        return promote_type(T, S, Real)
    end

    function SymbolicUtils.promote_shape(
            ::typeof(SpecialFunctions.gamma),
            sh1::SymbolicUtils.ShapeT,
            sh2::SymbolicUtils.ShapeT,
        )
        @nospecialize sh1 sh2
        if (sh1 isa SymbolicUtils.Unknown || !isempty(sh1)) ||
                (sh2 isa SymbolicUtils.Unknown || !isempty(sh2))
            throw(ArgumentError("Invalid shapes for $(SpecialFunctions.gamma): $((sh1, sh2))."))
        end
        return SymbolicUtils.ShapeVecT()
    end

    for V in (SymbolicUtils.SymReal, SymbolicUtils.TreeReal)
        T = SymbolicUtils.BasicSymbolic{V}
        @eval begin
            SpecialFunctions.gamma(a::$T, b::$T) = _symbolic_gamma($V, a, b)
            SpecialFunctions.gamma(a::$T, b::Real) = _symbolic_gamma($V, a, b)
            SpecialFunctions.gamma(a::Real, b::$T) = _symbolic_gamma($V, a, b)
            SpecialFunctions.gamma(a::$T, b::Number) = _symbolic_gamma($V, a, b)
            SpecialFunctions.gamma(a::Number, b::$T) = _symbolic_gamma($V, a, b)
        end
    end
    SpecialFunctions.gamma(
        a::SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal},
        b::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
    ) = _symbolic_gamma(SymbolicUtils.TreeReal, a, b)
    SpecialFunctions.gamma(
        a::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        b::SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal},
    ) = _symbolic_gamma(SymbolicUtils.TreeReal, a, b)

    SpecialFunctions.gamma(a::Num, b::Complex) =
        wrap_scalar_result(_symbolic_gamma(SymbolicUtils.SymReal, a, b))
    SpecialFunctions.gamma(a::Complex, b::Num) =
        wrap_scalar_result(_symbolic_gamma(SymbolicUtils.SymReal, a, b))
    SpecialFunctions.gamma(
        a::Num,
        b::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
    ) = wrap_scalar_result(_symbolic_gamma(SymbolicUtils.SymReal, a, b))
    SpecialFunctions.gamma(
        a::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        b::Num,
    ) = wrap_scalar_result(_symbolic_gamma(SymbolicUtils.SymReal, a, b))
    SpecialFunctions.gamma(
        a::Num,
        b::SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal},
    ) = _symbolic_gamma(SymbolicUtils.TreeReal, a, b)
    SpecialFunctions.gamma(
        a::SymbolicUtils.BasicSymbolic{SymbolicUtils.TreeReal},
        b::Num,
    ) = _symbolic_gamma(SymbolicUtils.TreeReal, a, b)
end

if let
        SymbolicUtils.@syms _gamma_a _gamma_x
        Symbolics.@derivative_rule(SpecialFunctions.gamma(_gamma_a, _gamma_x), 2) === nothing
    end
    Symbolics.@register_derivative SpecialFunctions.gamma(a, x) 2 -(x^(a - 1)) * exp(-x)
end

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
Calculates the real-valued 1F1 confluent hypergeometric function using
`HypergeometricFunctions._₁F₁`, preserving real evaluation across zero and
negative arguments for exponential power primitives such as `exp(-x^3)`.
"""
hypergeometric1f1(a, b, z) = HypergeometricFunctions._₁F₁(a, b, z)
@register_symbolic hypergeometric1f1(a, b, z)
@register_derivative hypergeometric1f1(a, b, z) 3 (a / b) * hypergeometric1f1(a + 1, b + 1, z)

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

function _real_euler_parameter(parameter)
    value = SymbolicUtils.unwrap_const(parameter)
    return value isa Real ? isfinite(value) && !iszero(value) :
        SymbolicUtils.symtype(parameter) <: Real
end

function _opposite_coefficients_guard(a, b, rate)
    return Symbolics.unwrap(
        (Symbolics.Num(a) + Symbolics.Num(b) == 0) &
            (Symbolics.Num(b) != 0) &
            (Symbolics.Num(rate) != 0)
    )
end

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
    W = float(promote_type(typeof(x), typeof(rate), typeof(d), typeof(b), Float64))
    if W === BigFloat && all(isfinite, (x, rate, d, b)) && !iszero(rate) && !iszero(b)
        target_prec = _euler_target_precision(x, rate, d, b)
        val = _removable_euler_integrand_derivative_arb(0, x, rate, weighted, d, b, target_prec)
        return _euler_arb_to_bigfloat(val, target_prec)
    end
    x, rate, scale = removable_euler_arguments(x, rate, d, b)
    u = (weighted ? -rate : rate) * x
    w = _euler_primal(u)
    if abs(w) <= one(w) / 2
        return (scale / rate) * euler_bernoulli_series_derivative(0, u)
    end
    return euler_div_expm1(x, u, weighted ? -scale : scale)
end
@register_symbolic removable_euler_integrand(x, rate, weighted::Bool, d, b)

_euler_arb(R::Nemo.ArbField, x::Union{Float16, Float32}) = R(Float64(x))
_euler_arb(R::Nemo.ArbField, x::Union{Float64, BigFloat, Integer, Irrational}) = R(x)
_euler_arb(R::Nemo.ArbField, x::Rational) = R(numerator(x)) / R(denominator(x))
_euler_arb(R::Nemo.ArbField, x::Real) = R(Float64(x))

function _euler_target_precision(args...)
    prec = 0
    for a in args
        p_val = _euler_primal(a)
        if p_val isa BigFloat
            p = precision(p_val)
            p > prec && (prec = p)
        end
    end
    return prec > 0 ? prec : precision(BigFloat)
end

function _euler_arb_to_bigfloat(x::Nemo.ArbFieldElem, target_prec::Int)
    isfinite(x) || return BigFloat(Float64(x); precision = target_prec)
    m = Nemo.midpoint(x)
    iszero(m) && return BigFloat(0; precision = target_prec)
    R = parent(m)
    p = precision(R)
    ok_k, k_zz = Nemo.unique_integer(floor(Nemo.midpoint(log(abs(m)) / Nemo.const_log2(R))))
    if !ok_k
        R_exp = Nemo.ArbField(max(p, 128) + 64; cached = false)
        me = R_exp(m)
        _, k_zz = Nemo.unique_integer(floor(Nemo.midpoint(log(abs(me)) / Nemo.const_log2(R_exp))))
    end
    bits = max(p, target_prec) + 16
    shift = BigInt(bits) - BigInt(k_zz)
    R_int = Nemo.ArbField(bits + 48; cached = false)
    scaled = ldexp(R_int(m), Nemo.ZZRingElem(shift))
    ok_m, m_zz = Nemo.unique_integer(scaled)
    if !ok_m
        half = ldexp(one(R_int), -1)
        rounded = Nemo.is_negative(m) ? -floor(Nemo.midpoint(-scaled) + half) :
            floor(Nemo.midpoint(scaled) + half)
        _, m_zz = Nemo.unique_integer(rounded)
    end
    mant = BigInt(m_zz)
    iszero(mant) && return BigFloat(0; precision = target_prec)
    hex = (mant < 0 ? "-0x" : "0x") * string(abs(mant); base = 16) * "p" * string(-shift)
    return BigFloat(hex; precision = target_prec)
end

function _euler_from_arb(::Type{T}, x::Nemo.ArbFieldElem, target_prec::Int) where {T <: AbstractFloat}
    T === Float64 && return Float64(x)
    T === BigFloat && return _euler_arb_to_bigfloat(x, target_prec)
    (T === Float32 || T === Float16) && return convert(T, Float64(x))
    return precision(T) <= 53 ? convert(T, Float64(x)) : convert(T, _euler_arb_to_bigfloat(x, target_prec))
end

function _euler_bernoulli(::Type{T}, k::Int, prec::Int) where {T <: AbstractFloat}
    k == 0 && return T === BigFloat ? BigFloat(1; precision = prec) : one(T)
    k == 1 && return T === BigFloat ? BigFloat(-0.5; precision = prec) : -one(T) / 2
    isodd(k) && return T === BigFloat ? BigFloat(0; precision = prec) : zero(T)
    need = max(prec, 53)
    work_prec = need + 32
    b = nothing
    for _ in 1:4
        R = Nemo.ArbField(work_prec; cached = false)
        b = Nemo.bernoulli(k, R)
        isfinite(b) && Nemo.accuracy_bits(b) >= need + 16 && break
        work_prec *= 2
    end
    return _euler_from_arb(T, b, prec)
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

function _euler_bernoulli_series_in_arb(
        order::Int, t::Nemo.ArbFieldElem, target_prec::Int, work_prec::Int
    )
    R = parent(t)
    s = Nemo.bernoulli(order, R)
    iszero(t) && return s, true
    term_pow = one(R)
    twopi = 2 * Nemo.const_pi(R)
    ratio_t = abs(t) / twopi
    majorant = R(4)
    for j in 1:order
        majorant = (majorant * j) / twopi
    end
    max_term = abs(Nemo.midpoint(s))
    maxn = max(64, 2 * work_prec + 2 * order)
    for n in 1:maxn
        term_pow = (term_pow * t) / n
        k = n + order
        majorant = (majorant * k / n) * ratio_t
        if k == 1 || iseven(k)
            term = Nemo.bernoulli(k, R) * term_pow
            s += term
            tm = abs(Nemo.midpoint(term))
            tm > max_term && (max_term = tm)
        end
        if n >= max(order, 1)
            tail_bound = ldexp((majorant * (k + 1) / (n + 1)) * ratio_t, 1)
            if !iszero(s) && isfinite(s) &&
                    Nemo.accuracy_bits(s) >= target_prec + 16 &&
                    tail_bound < ldexp(abs(s), -(target_prec + 24))
                return s, true
            end
            if !iszero(max_term) && tail_bound < ldexp(max_term, -(work_prec - 8))
                return s, false
            end
        end
    end
    return s, (!iszero(s) && isfinite(s) && Nemo.accuracy_bits(s) >= target_prec + 16)
end

function _euler_bernoulli_series_arb(order::Int, t, target_prec::Int)
    work_prec = target_prec + 64
    s = nothing
    for _ in 1:6
        R = Nemo.ArbField(work_prec; cached = false)
        s, converged = _euler_bernoulli_series_in_arb(order, _euler_arb(R, t), target_prec, work_prec)
        converged && return s
        work_prec = max(work_prec * 2, work_prec + 128)
    end
    return s
end

function euler_bernoulli_series_derivative(order, t)
    ord = Int(order)
    if t isa BigFloat && isfinite(t)
        target_prec = precision(t)
        return _euler_arb_to_bigfloat(_euler_bernoulli_series_arb(ord, t, target_prec), target_prec)
    end
    s, max_term = _euler_bernoulli_series_raw(ord, t)
    if t isa AbstractFloat && isfinite(s) && max_term > 64 * abs(s)
        target_prec = precision(t)
        return _euler_from_arb(typeof(t), _euler_bernoulli_series_arb(ord, t, target_prec), target_prec)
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

function _euler_scaled_recurrence_in_arb(order::Int, v::Nemo.ArbFieldElem)
    R = parent(v)
    r = inv(-expm1(-v))
    hs = Vector{Nemo.ArbFieldElem}(undef, order + 1)
    hs[1] = v * r
    order == 0 && return hs[1]
    hs[2] = r * (one(R) - hs[1])
    order == 1 && return hs[2]
    for n in 2:order
        s = zero(R)
        c = Nemo.ZZRingElem(n)
        for k in 1:n
            s += c * hs[n - k + 1]
            if k < n
                c = Nemo.divexact(c * (n - k), Nemo.ZZRingElem(k + 1))
            end
        end
        hs[n + 1] = -r * s
    end
    return hs[order + 1]
end

function _euler_scaled_recurrence_arb(order::Int, v, target_prec::Int, lost::Int)
    work_prec = target_prec + lost + 64
    h = nothing
    for _ in 1:6
        R = Nemo.ArbField(work_prec; cached = false)
        h = _euler_scaled_recurrence_in_arb(order, _euler_arb(R, v))
        isfinite(h) && (iszero(h) || Nemo.accuracy_bits(h) >= target_prec + 16) && return h
        work_prec = max(work_prec * 2, work_prec + 128)
    end
    return h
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
    if T === BigFloat && isfinite(v)
        target_prec = precision(v)
        return _euler_arb_to_bigfloat(_euler_scaled_recurrence_arb(order, v, target_prec, lost), target_prec)
    end
    if lost > 4
        target_prec = precision(v)
        return _euler_from_arb(T, _euler_scaled_recurrence_arb(order, v, target_prec, lost), target_prec)
    end
    h, max_term = _euler_scaled_recurrence_raw(order, v)
    if isfinite(h) && max_term > 32 * abs(h)
        target_prec = precision(v)
        return _euler_from_arb(T, _euler_scaled_recurrence_arb(order, v, target_prec, lost), target_prec)
    end
    return h
end

function _euler_arb_apply_scale(scale, rr, v, ord::Int, flip_sign::Bool, h)
    pref = scale * rr^(ord - 1) * exp(-v)
    return (flip_sign ? -pref : pref) * h
end

function _euler_bernoulli_derivative_arb(ord::Int, t, target_prec::Int)
    abs_t = abs(t)
    use_series = abs_t <= 1
    lost = use_series ? 0 : _euler_recurrence_lost_bits(ord, abs_t)
    work_prec = target_prec + lost + 64
    val = nothing
    for _ in 1:6
        R = Nemo.ArbField(work_prec; cached = false)
        tr = _euler_arb(R, t)
        if use_series
            val, converged = _euler_bernoulli_series_in_arb(ord, tr, target_prec, work_prec)
            converged && return val
        else
            if !Nemo.is_negative(tr)
                h = _euler_scaled_recurrence_in_arb(ord, tr)
                val = exp(-tr) * h
            else
                v = -tr
                h = _euler_scaled_recurrence_in_arb(ord, v)
                if ord == 0
                    val = v + exp(-v) * h
                elseif ord == 1
                    val = -one(R) - exp(-v) * h
                else
                    tmp = exp(-v) * h
                    val = isodd(ord) ? -tmp : tmp
                end
            end
            if isfinite(val) && (iszero(val) || Nemo.accuracy_bits(val) >= target_prec + 16)
                return val
            end
        end
        work_prec = max(work_prec * 2, work_prec + 128)
    end
    return val
end

function _removable_euler_integrand_derivative_arb(
        ord::Int, x, rate, weighted::Bool, d, b, target_prec::Int
    )
    R0 = Nemo.ArbField(max(target_prec, 64) + 64; cached = false)
    xr0 = _euler_arb(R0, x)
    rr0 = _euler_arb(R0, rate)
    au0 = abs((weighted ? -rr0 : rr0) * xr0)
    use_series = !(Nemo.midpoint(au0) > one(R0))
    lost = use_series ? 0 : _euler_recurrence_lost_bits(ord, Float64(Nemo.midpoint(au0)))
    work_prec = target_prec + lost + 64
    val = nothing
    for _ in 1:6
        R = Nemo.ArbField(work_prec; cached = false)
        xr = _euler_arb(R, x)
        rr = _euler_arb(R, rate)
        scale = _euler_arb(R, d) / _euler_arb(R, b)
        u = (weighted ? -rr : rr) * xr
        flip = weighted && isodd(ord)
        if use_series
            bp, converged = _euler_bernoulli_series_in_arb(ord, u, target_prec, work_prec)
            if !converged
                work_prec = max(work_prec * 2, work_prec + 128)
                continue
            end
            flip && (bp = -bp)
            val = ord == 0 ? (scale / rr) * bp : scale * rr^(ord - 1) * bp
        elseif !Nemo.is_negative(u)
            h = _euler_scaled_recurrence_in_arb(ord, u)
            val = ord == 0 ? (scale / rr) * exp(-u) * h :
                _euler_arb_apply_scale(scale, rr, u, ord, flip, h)
        else
            v = -u
            h = _euler_scaled_recurrence_in_arb(ord, v)
            if ord == 0
                val = (scale / rr) * (v + exp(-v) * h)
            elseif ord == 1
                bp = -one(R) - exp(-v) * h
                flip && (bp = -bp)
                val = scale * bp
            else
                val = _euler_arb_apply_scale(scale, rr, v, ord, flip ⊻ isodd(ord), h)
            end
        end
        if isfinite(val) && (iszero(val) || Nemo.accuracy_bits(val) >= target_prec + 16)
            return val
        end
        work_prec = max(work_prec * 2, work_prec + 128)
    end
    return val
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
    if t isa BigFloat && isfinite(t)
        target_prec = precision(t)
        return _euler_arb_to_bigfloat(_euler_bernoulli_derivative_arb(ord, t, target_prec), target_prec)
    end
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
    W = float(promote_type(typeof(x), typeof(rate), typeof(d), typeof(b), Float64))
    if W === BigFloat && all(isfinite, (x, rate, d, b)) && !iszero(rate) && !iszero(b)
        target_prec = _euler_target_precision(x, rate, d, b)
        val = _removable_euler_integrand_derivative_arb(ord, x, rate, weighted, d, b, target_prec)
        return _euler_arb_to_bigfloat(val, target_prec)
    end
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

function removable_euler_quotient(base, a, b, c, d, e, f, g, m, n, x; weighted, fallback = nothing)
    SymbolicUtils.unwrap_const(base) === ℯ || return nothing
    eq(m, 1) && eq(n, 1) && eq(c, 0) && eq(e, 0) || return nothing
    rate = f * g
    all(_real_euler_parameter, (a, d, b, rate)) || return nothing

    constant, exponential = SymbolicUtils.unwrap_const(a), SymbolicUtils.unwrap_const(b)
    if constant isa Real && exponential isa Real
        constant != exponential && constant == -exponential || return nothing
        return removable_euler_primitive(x, rate, weighted, d, b)
    elseif eq(a, -b)
        return removable_euler_primitive(x, rate, weighted, d, b)
    end

    fallback === nothing && return nothing
    sum_value = SymbolicUtils.unwrap_const(simplify(a + b))
    sum_value isa Real && return nothing
    ratio = SymbolicUtils.unwrap_const(simplify(b ⨸ a))
    ratio isa Real && isfinite(ratio) && ratio != -1 && return nothing

    generic = fallback isa Function ? fallback() : fallback
    generic === nothing && return nothing
    removable = removable_euler_primitive(x, rate, weighted, d, b)
    guard = _opposite_coefficients_guard(a, b, rate)
    guard isa Bool && return (guard ? removable : generic)
    return Symbolics.unwrap(ifelse(Symbolics.Num(guard), Symbolics.Num(removable), Symbolics.Num(generic)))
end

function _real_euler_scalar(parameter)
    value = SymbolicUtils.unwrap_const(parameter)
    return value isa Real ? isfinite(value) :
        SymbolicUtils.symtype(parameter) <: Real
end

function _quadratic_euler_series_sums(u, prec::Int)
    w = _euler_primal(u)
    T = typeof(w)
    s0 = zero(u)
    s1 = one(u)
    s2 = one(u) / 2
    term_pow = one(u)
    tol = eps(T) / 2
    maxn = max(64, 2 * prec + 16)
    u_zero = iszero(w)
    for n in 1:maxn
        term_pow = (term_pow * u) / n
        if u_zero && iszero(term_pow)
            break
        end
        coeff = n == 1 ? one(T) / 2 : _euler_bernoulli(T, n, prec)
        iszero(coeff) && continue
        base = coeff * term_pow
        t0 = base / n
        t1 = base / (n + 1)
        t2 = base / (n + 2)
        s0 += t0
        s1 += t1
        s2 += t2
        if !u_zero && n >= 4 && iseven(n)
            c0 = abs(_euler_primal(t0)) <= tol * max(abs(_euler_primal(s0)), floatmin(T))
            c1 = abs(_euler_primal(t1)) <= tol * max(abs(_euler_primal(s1)), floatmin(T))
            c2 = abs(_euler_primal(t2)) <= tol * max(abs(_euler_primal(s2)), floatmin(T))
            c0 && c1 && c2 && break
        end
    end
    return s0, s1, s2
end

# Use a common working type for both evaluators. Widen extreme binary64
# inputs before forming products or exponentials, and round only the result.
function _quadratic_euler_evaluate(evaluate, x, weighted, base, a, b, c, d, e, f, g)
    args = (x, base, a, b, c, d, e, f, g)
    W = float(promote_type(map(typeof, args)..., Float64))
    primal = _euler_primal(zero(W))
    if primal isa BigFloat
        return setprecision(BigFloat, _euler_target_precision(args...)) do
            _quadratic_euler_normalized(evaluate, weighted, map(v -> convert(W, v), args)...)
        end
    end
    values = map(v -> convert(W, v), args)
    if any(v -> _quadratic_euler_wide(_euler_primal(v)), values[2:end])
        return _quadratic_euler_widen(W, args...) do wide_args...
            _quadratic_euler_normalized(evaluate, weighted, wide_args...)
        end
    end
    return _quadratic_euler_normalized(evaluate, weighted, values...)
end

_quadratic_euler_wide(v) = isfinite(v) && !iszero(v) && !(2.0^-80 <= abs(v) <= 2.0^80)

function _quadratic_euler_widen(evaluate, ::Type{T}, args...) where {T}
    return setprecision(BigFloat, 128) do
        B = promote_type(T, BigFloat)
        convert(T, evaluate(map(v -> convert(B, v), args)...))
    end
end

# Both forms become (c + d*x)^2 / (denom * (1 - exp(u))).
function _quadratic_euler_normalized(evaluate, weighted, x, base, a, b, c, d, e, f, g)
    log_base = log(base)
    rate = g * f * log_base
    offset = g * e * log_base + (log(abs(b)) - log(abs(a)))
    if weighted
        rate, offset = -rate, -offset
    end
    u = rate * x + offset
    root = -offset / rate
    c0 = c + d * root
    w = _euler_primal(u)
    c0_primal = _euler_primal(c0)
    if iszero(w) && !iszero(c0_primal) &&
            abs(c0_primal) <= 4 * eps(typeof(w)) * (abs(_euler_primal(c)) + abs(_euler_primal(d * root)))
        c0 -= c0_primal
    end
    denom = weighted ? b : a
    if !(w isa BigFloat) && (abs(w) > 650 || _quadratic_euler_wide(_euler_primal(x)))
        return _quadratic_euler_widen(typeof(u), x, c, c0, d, rate, offset, denom) do x, c, c0, d, rate, offset, denom
            evaluate(rate * x + offset, c0, c + d * x, d, rate, denom)
        end
    end
    return evaluate(u, c0, c + d * x, d, rate, denom)
end

function _quadratic_euler_log_term(lin, u, w, v, denom, rate)
    if !(_euler_primal(lin) isa BigFloat) &&
            (abs(_euler_primal(u)) > 650 || any(_quadratic_euler_wide, map(_euler_primal, (lin, denom, rate))))
        W = promote_type(typeof(lin), typeof(u))
        return _quadratic_euler_widen(W, lin, u, v, denom, rate) do l, u, v, b, r
            _quadratic_euler_log_term(l, u, exp(v), v, b, r)
        end
    end
    log1mw = _euler_primal(w) > 0.5 ? log(-expm1(v)) : log1p(-w)
    return (lin / denom) * (lin / rate) * log1mw
end

function _quadratic_euler_reli23(w)
    # PolyLog's Dual derivative of Li₂ uses -log(1-w). For small w,
    # evaluate both polylogarithms by their convergent power series.
    p = _euler_primal(w)
    p > 0.125 && return PolyLog.reli(2, w), PolyLog.reli(3, w)
    p <= eps(typeof(p)) && return w, w
    li2 = li3 = wk = w
    for k in 2:precision(p)
        wk *= w
        t2 = (wk / k) / k
        li2 += t2
        li3 += t2 / k
        abs(_euler_primal(t2)) <= eps(typeof(p)) * p / 4 && break
    end
    return li2, li3
end

function _quadratic_euler_primitive(u, c0, lin, d, rate, denom)
    p = _euler_primal(u)
    t = u / rate
    if abs(p) <= 0.5
        s0, s1, s2 = _quadratic_euler_series_sums(u, precision(p))
        constant = iszero(c0) ? zero(u) : (c0 / denom) * (c0 / rate) * (u - log(abs(u)) - s0)
        return constant + (c0 / denom) * (d / rate) * t * (u - 2 * s1) +
            (d * t / denom) * (d / rate) * t * (u / 3 - s2)
    end

    v = -abs(u)
    w = exp(v)
    li2, li3 = _quadratic_euler_reli23(w)
    sign_u = p > 0 ? 1 : -1
    first = _quadratic_euler_log_term(lin, u, w, v, denom, rate)
    second = 2 * sign_u * (d / rate / denom) * (c0 / rate * (convert(typeof(p), π)^2 / 6) - lin / rate * li2)
    third = 2 * (d / rate / denom) * (d / rate / rate) * (PolyLog.reli(3, one(p)) - li3)
    poly = p > 0 ? zero(u) : t * (c0 * (c0 / denom) + t * (c0 * (d / denom) + (t * d) * (d / denom) / 3))
    return poly - first - second - third
end

function _quadratic_euler_integrand(u, c0, lin, d, rate, denom)
    p = _euler_primal(u)
    if abs(p) <= 0.5 && iszero(c0)
        return -(d * (u / rate)) * (d / rate / denom) * euler_bernoulli_series_derivative(0, u)
    end
    v = p > 0 ? -u : u
    q = (lin / denom) * lin
    return (p > 0 ? q * exp(v) : -q) / expm1(v)
end

function quadratic_exp_quotient_primitive(
        x::Real, weighted::Bool, base::Real, a::Real, b::Real,
        c::Real, d::Real, e::Real, f::Real, g::Real
    )
    return _quadratic_euler_evaluate(_quadratic_euler_primitive, x, weighted, base, a, b, c, d, e, f, g)
end

function quadratic_exp_quotient_integrand(
        x::Real, weighted::Bool, base::Real, a::Real, b::Real,
        c::Real, d::Real, e::Real, f::Real, g::Real
    )
    return _quadratic_euler_evaluate(_quadratic_euler_integrand, x, weighted, base, a, b, c, d, e, f, g)
end

# Not `@register_symbolic`, which would define a method for every mix of symbolic and
# numeric arguments. The rule-based frontend rebuilds terms, so these must be defined.
SymbolicUtils.promote_symtype(::typeof(quadratic_exp_quotient_primitive), args...) = Real
function SymbolicUtils.promote_shape(::typeof(quadratic_exp_quotient_primitive), ::SymbolicUtils.ShapeT...)
    return SymbolicUtils.ShapeVecT()
end
SymbolicUtils.promote_symtype(::typeof(quadratic_exp_quotient_integrand), args...) = Real
function SymbolicUtils.promote_shape(::typeof(quadratic_exp_quotient_integrand), ::SymbolicUtils.ShapeT...)
    return SymbolicUtils.ShapeVecT()
end
@register_derivative quadratic_exp_quotient_primitive(x, weighted, base, a, b, c, d, e, f, g) 1 begin
    SymbolicUtils.term(
        quadratic_exp_quotient_integrand, x, SymbolicUtils.unwrap_const(weighted),
        base, a, b, c, d, e, f, g
    )
end

function quadratic_euler_quotient(base, a, b, c, d, e, f, g, m, n, x; weighted)
    eq(m, 2) && eq(n, 1) || return nothing
    value = SymbolicUtils.unwrap_const(base)
    value isa Real && isfinite(value) && value > 0 && value != 1 || return nothing
    all(_real_euler_parameter, (a, b, f, g)) || return nothing
    all(_real_euler_scalar, (c, d, e)) || return nothing

    # The logarithm and polylogarithms are real only for coefficients of opposite sign.
    constant, exponential = SymbolicUtils.unwrap_const(a), SymbolicUtils.unwrap_const(b)
    if constant isa Real && exponential isa Real
        sign(constant) * sign(exponential) < 0 || return nothing
    elseif !eq(a, -b)
        ratio = SymbolicUtils.unwrap_const(simplify(b ⨸ a))
        ratio isa Real && isfinite(ratio) && ratio < 0 || return nothing
    end

    return SymbolicUtils.term(
        quadratic_exp_quotient_primitive, x, weighted, base, a, b, c, d, e, f, g
    )
end

using FresnelIntegrals: FresnelIntegrals
@register_symbolic FresnelIntegrals.fresnelc(z)
@register_symbolic FresnelIntegrals.fresnels(z)

sinhintegral(x::Any) = println("hyperbolic sine integral Shi(z) function (https://en.wikipedia.org/wiki/Trigonometric_integral#Hyperbolic_sine_integral) is not implemented yet")
@register_symbolic sinhintegral(x)
coshintegral(x::Any) = println("hyperbolic cosine integral Chi(z) function (https://en.wikipedia.org/wiki/Trigonometric_integral#Hyperbolic_cosine_integral) is not implemented yet")
@register_symbolic coshintegral(x)

"""
    real_atanh(z)

An antiderivative of `1 / (1 - z^2)` that is real-valued on the whole real line
except at the poles `z = ±1`.

It equals `atanh(z)` for complex `z` and for real `-1 <= z <= 1`. For real `z`
outside that interval it returns `atanh(1 / z)`, which differs from `atanh(z)` by
the constant `±im * π / 2`.
"""
real_atanh(z::Real) = -1 <= z <= 1 ? atanh(z) : atanh(inv(z))
real_atanh(z::Number) = atanh(z)
real_atanh(z::Missing) = missing
function real_atanh(z::SymbolicUtils.BasicSymbolic{T}) where {T}
    value = unwrap_const(z)
    return value === z ? SymbolicUtils.term(real_atanh, z; vartype = T) : real_atanh(value)
end
SymbolicUtils.promote_symtype(::typeof(real_atanh), ::Type{T}) where {T} = T <: Real ? Real : Number
real_atanh(z::Num) = wrap_scalar_result(real_atanh(Symbolics.unwrap(z)))
function SymbolicUtils.promote_shape(::typeof(real_atanh), ::SymbolicUtils.ShapeT...)
    return SymbolicUtils.ShapeVecT()
end
@register_derivative real_atanh(z) 1 1 / (1 - z^2)

"""
    branch_log(z)

A logarithm that is real-valued on the real line except at `z = 0`.

It equals `log(z)` for complex `z` and `log(abs(z))` for real `z`, so its
derivative is `1 / z` on every interval and off the real axis.
"""
branch_log(z::Real) = log(abs(z))
branch_log(z::Number) = log(z)
branch_log(z::Missing) = missing
function branch_log(z::SymbolicUtils.BasicSymbolic{T}) where {T}
    value = unwrap_const(z)
    return value === z ? SymbolicUtils.term(branch_log, z; vartype = T) : branch_log(value)
end
SymbolicUtils.promote_symtype(::typeof(branch_log), ::Type{T}) where {T} = T <: Real ? Real : Number
branch_log(z::Num) = wrap_scalar_result(branch_log(Symbolics.unwrap(z)))
function SymbolicUtils.promote_shape(::typeof(branch_log), ::SymbolicUtils.ShapeT...)
    return SymbolicUtils.ShapeVecT()
end
@register_derivative branch_log(z) 1 1 / z

# Antiderivative of `a + b * real_atanh(c * x^n)` for `n` equal to `1` or `-1`,
# with the logarithm kept on the real branch by `branch_log`.
function real_atanh_primitive(a, b, c, n, x)
    z = c * x^n
    if eq(n, 1)
        return a * x + b * (x * real_atanh(z) + branch_log(1 - z^2) ⨸ (2 * c))
    else
        return a * x + b * (x * real_atanh(z) + c * branch_log(x^2 - c^2) ⨸ 2)
    end
end

const _REAL_BRANCH_UNSAFE_OPS = (log, log1p, log2, log10, atanh, acoth)

_is_real_atanh_call(node) = iscall(node) && operation(node) === real_atanh
_is_unsafe_branch_call(node) = iscall(node) && operation(node) in _REAL_BRANCH_UNSAFE_OPS

function _guard_real_atanh_rule(result)
    result isa SymbolicUtils.BasicSymbolic || return result
    return SymbolicUtils.query(_is_unsafe_branch_call, result) ? nothing : result
end

function _is_monomial(expr, cache)
    return get!(cache, expr) do
        unwrap_const(expr) isa Number && return true
        SymbolicUtils.default_is_atomic(expr) && return true
        if ispow(expr)
            base, exponent = arguments(expr)
            return unwrap_const(exponent) isa Number && _is_monomial(base, cache)
        end
        return isprod(expr) && all(arg -> _is_monomial(arg, cache), arguments(expr))
    end
end

function _collect_branch_variables!(vars, seen, expr)
    expr in seen && return nothing
    function descend(node)
        node in seen && return false
        push!(seen, node)
        return !SymbolicUtils.default_is_atomic(node)
    end
    SymbolicUtils.query(expr; recurse = descend) do node
        if SymbolicUtils.default_is_atomic(node)
            push!(vars, node)
        end
        return false
    end
    return nothing
end

function _real_branch_pair_unsafe(expr::SymbolicUtils.BasicSymbolic{T}) where {T}
    atanh_vars = Set{SymbolicUtils.BasicSymbolic{T}}()
    unsafe_vars = empty(atanh_vars)
    atanh_seen = Base.IdSet{SymbolicUtils.BasicSymbolic{T}}()
    unsafe_seen = empty(atanh_seen)
    monomials = IdDict{SymbolicUtils.BasicSymbolic{T}, Bool}()
    SymbolicUtils.query(expr) do node
        iscall(node) || return false
        op = operation(node)
        if op === real_atanh
            _collect_branch_variables!(atanh_vars, atanh_seen, node)
        elseif op in _REAL_BRANCH_UNSAFE_OPS &&
                !(op === log && length(arguments(node)) == 1 && _is_monomial(only(arguments(node)), monomials))
            _collect_branch_variables!(unsafe_vars, unsafe_seen, node)
        end
        return false
    end
    return !isdisjoint(atanh_vars, unsafe_vars)
end

struct CBranchHelper
    name::Symbol
end

Base.Symbol(helper::CBranchHelper) = helper.name
SymbolicUtils.promote_symtype(::CBranchHelper, ::Type{T}) where {T} = T <: Real ? Real : Number
SymbolicUtils.promote_shape(::CBranchHelper, shape::SymbolicUtils.ShapeT) = shape

const _C_BRANCH_BODIES = (
    (real_atanh, :symbolicintegration_c_real_atanh, "atanh(fabs(z) > 1.0 ? 1.0 / z : z)"),
    (branch_log, :symbolicintegration_c_branch_log, "log(fabs(z))"),
)

_c_rhs(expr) = Symbolics.unwrap(expr)
_c_rhs(eq::Symbolics.Equation) = eq.rhs

function _contains_c_lowered_op(expr)
    rhs = _c_rhs(expr)
    return rhs isa SymbolicUtils.BasicSymbolic && SymbolicUtils.query(rhs) do node
        iscall(node) && (operation(node) === real_atanh || operation(node) === branch_log)
    end
end

_lower_c_rhs(expr, replacements) = unwrap_const(substitute(_c_rhs(expr), replacements))
function _lower_c_rhs(eq::Symbolics.Equation, replacements)
    return Symbolics.Equation(eq.lhs, substitute(eq.rhs, replacements))
end

_ctarget_dlext() = Sys.iswindows() ? "dll" : Sys.isapple() ? "dylib" : "so"

function _ctarget_compile_callable(src, args, libpath, fname, compiler)
    dir = isnothing(libpath) ? mktempdir() : nothing
    path = isnothing(dir) ? string(libpath) : joinpath(dir, "generated")
    lib = path * "." * _ctarget_dlext()
    cmd = `$compiler -fPIC -O3 -xc -shared -o $lib -`
    try
        open(cmd, "w") do proc
            print(proc, src)
        end

        params = Expr(:tuple, :du)
        types = Expr(:tuple, Expr(:curly, :Ptr, :Cdouble))
        for (i, arg) in enumerate(args)
            push!(params.args, Symbol("arg", i))
            push!(types.args, arg isa AbstractArray ? Expr(:curly, :Ptr, :Cdouble) : :Cdouble)
        end
        call = Expr(:call, :ccall, Expr(:tuple, QuoteNode(fname), path), :Cvoid, types)
        append!(call.args, params.args)
        inner = Base.invokelatest(eval, Expr(:->, params, call))
        return (du, args...) -> Base.invokelatest(inner, du, args...)
    catch
        isnothing(dir) || rm(dir; recursive = true)
        rethrow()
    end
end

# Symbolics' C emitter spells operations as identifiers without a per-operation hook.
function Symbolics._build_function(
        target::Symbolics.CTarget, ex::AbstractArray, arg, args...; kwargs...
    )
    return _build_branch_c(target, ex, (arg, args...), AbstractArray; kwargs...)
end

function Symbolics._build_function(
        target::Symbolics.CTarget, ex::Array{<:Symbolics.Equation}, arg, args...; kwargs...
    )
    return _build_branch_c(target, ex, (arg, args...), Array{<:Symbolics.Equation}; kwargs...)
end

function _build_branch_c(
        target, ex, args, array_type;
        expression = Val{true}, libpath = nothing, fname = :diffeqf, compiler = :gcc, kwargs...
    )
    signature = Tuple{Symbolics.CTarget, array_type, Vararg{Any}}
    options = (; fname, compiler, kwargs...)
    if libpath !== nothing
        options = (; libpath, options...)
    end
    source = expression === Val{true} || expression === Val(true)
    callable = expression === Val{false} || expression === Val(false)
    if !(source || callable) || !any(_contains_c_lowered_op, ex)
        return invoke(Symbolics._build_function, signature, target, ex, args...; expression, options...)
    end

    original = invoke(
        Symbolics._build_function, signature, target, ex, args...; expression = Val{true}, options...
    )
    reserved = Set(Symbol(m.match) for m in eachmatch(r"[A-Za-z_][A-Za-z_0-9]*", original))
    replacements = IdDict{Function, CBranchHelper}()
    for (op, name, _) in _C_BRANCH_BODIES
        while name in reserved
            name = Symbol(name, "_")
        end
        replacements[op] = CBranchHelper(name)
        push!(reserved, name)
    end
    lowered = map(expr -> _lower_c_rhs(expr, replacements), ex)
    src = invoke(
        Symbolics._build_function, signature, target, lowered, args...; expression = Val{true}, options...
    )

    buffer = IOBuffer()
    println(buffer, "#include <math.h>")
    for (op, _, body) in _C_BRANCH_BODIES
        name = Symbol(replacements[op])
        if occursin(string(name, "("), src)
            println(buffer, "static double ", name, "(double z) { return ", body, "; }")
        end
    end
    print(buffer, replace(src, "#include <math.h>\n" => ""; count = 1))
    csrc = String(take!(buffer))
    return source ? csrc : _ctarget_compile_callable(csrc, args, libpath, Symbol(fname), string(compiler))
end

function Symbolics._build_function(
        target::Symbolics.CTarget, ex::SymbolicUtils.BasicSymbolic, args...; kwargs...
    )
    return Symbolics._build_function(target, [ex], args...; kwargs...)
end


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
