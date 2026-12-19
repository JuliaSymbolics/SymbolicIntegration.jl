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
@register_symbolic PolyLog.reli(n::Real, z)
PolyLog.reli(n::Integer, z::Num) = invoke(PolyLog.reli, Tuple{Real, Num}, n, z)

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
@register_symbolic real_atanh(z)
@register_derivative real_atanh(z) 1 1 / (1 - z^2)

"""
    branch_log(z)

A logarithm that is real-valued on the real line except at `z = 0`.

It equals `log(z)` for complex `z` and `log(abs(z))` for real `z`, so its
derivative is `1 / z` on every interval and off the real axis.
"""
branch_log(z::Real) = log(abs(z))
branch_log(z::Number) = log(z)
@register_symbolic branch_log(z)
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

# Placeholder operations used only while generating C code. Their names are
# unique to this package, so expanding them in the generated source cannot
# affect an unrelated operation that happens to share a name such as
# `branch_log`.
symbolicintegration_c_real_atanh(z) = real_atanh(z)
@register_symbolic symbolicintegration_c_real_atanh(z)
symbolicintegration_c_branch_log(z) = branch_log(z)
@register_symbolic symbolicintegration_c_branch_log(z)

function _contains_c_lowered_op(expr)
    iscall(expr) || return false
    op = operation(expr)
    (op === real_atanh || op === branch_log) && return true
    return any(_contains_c_lowered_op, arguments(expr))
end

function _c_lowering_substitute(expr)
    iscall(expr) || return expr
    op = operation(expr)
    args = map(_c_lowering_substitute, arguments(expr))
    op === real_atanh && return symbolicintegration_c_real_atanh(args...)
    op === branch_log && return symbolicintegration_c_branch_log(args...)
    return maketerm(typeof(expr), op, args, metadata(expr))
end

function _expand_c_placeholder(src::String, name::String, expand)
    while true
        r = findfirst(name, src)
        r === nothing && return src
        open = last(r) + 1
        (open <= ncodeunits(src) && codeunit(src, open) == UInt8('(')) || return src
        depth = 0
        close = 0
        for i in open:ncodeunits(src)
            c = codeunit(src, i)
            if c == UInt8('(')
                depth += 1
            elseif c == UInt8(')')
                depth -= 1
                if depth == 0
                    close = i
                    break
                end
            end
        end
        close == 0 && return src
        arg = src[(open + 1):(close - 1)]
        src = src[1:(first(r) - 1)] * expand(arg) * src[(close + 1):end]
    end
    return
end

# Symbolics' C target emits a call named after each symbolic operation and
# has no operation-specific lowering, so intercept only the arrays that
# contain this package's two operations, identified by the actual function
# objects. The lowered array has `BasicSymbolic` elements, which dispatch
# to Symbolics' own `CTarget` method.
function Symbolics._build_function(
        target::Symbolics.CTarget, ex::AbstractArray{Num}, args...; kwargs...
    )
    any(e -> _contains_c_lowered_op(Symbolics.value(e)), ex) ||
        return Symbolics._build_function(
        target, map(e -> Symbolics.value(e), ex), args...; kwargs...
    )
    lowered = map(e -> _c_lowering_substitute(Symbolics.value(e)), ex)
    src = Symbolics._build_function(target, lowered, args...; kwargs...)
    src = _expand_c_placeholder(
        src, "symbolicintegration_c_branch_log", a -> "log(fabs($a))"
    )
    src = _expand_c_placeholder(
        src, "symbolicintegration_c_real_atanh",
        a -> "atanh(fabs($a) > 1.0 ? 1.0 / ($a) : ($a))"
    )
    return src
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
