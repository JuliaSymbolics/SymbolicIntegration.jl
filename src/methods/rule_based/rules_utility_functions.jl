# this custom division function is added to produce
# - rationals if called with integers
# - floats if called with floats
# it's a infix operator with the same precedence of /
function ⨸(x::Union{Rational, Integer}, y::Union{Rational, Integer})
    res = x // y
    return ext_isinteger(res) ? (typemin(Int) <= res <= typemax(Int) ? Int(res) : numerator(res)) : res
end
⨸(x, y) = x / y

# this custom exponentiation function should be used whenever there are
# fractional powers, because (-1)^(1/2) errors
# it's a infix operator with the same precedence of ^
⟰(x, y) = lt(x, 0) ? Complex(x)^y : x^y
⟰(x, y::Integer) = x^y

# if expr contains variable var return true
function contains_var(expr, var)
    expr = SymbolicUtils.unwrap(expr)
    var = SymbolicUtils.unwrap(var)
    expr === var && return true

    if SymbolicUtils.iscall(expr)
        for arg in SymbolicUtils.arguments(expr)
            if contains_var(arg, var)
                return true
            end
        end
    end
    return false
end

# the last argument is the variable to check the other expr against
function contains_var(args...)
    var = args[end]
    return any(contains_var(expr, var) for expr in args[1:(end - 1)])
end

function contains_op(op, expr)
    expr = SymbolicUtils.unwrap(expr)
    if iscall(expr)
        if operation(expr) === op
            return true
        end
        return any(contains_op(op, a) for a in arguments(expr))
    end
    return false
end

# contains_op(∫, expr) is the same as checking if the integral has been completely solved
contains_int(expr) = contains_op(∫, expr)

function complexfree(expr)
    isa(expr, Complex) && !eq(imag(expr), 0) && return true
    return false
end

# to distinguish between symbolic expressions and numbers
s(u) = isa(SymbolicUtils.unwrap(u), SymbolicUtils.BasicSymbolic)

# Logarithm in the antiderivative of `1 / u` for `u` affine in the integration variable.
# `log(abs(u))` is real on both sides of the pole but is not an antiderivative for complex
# `u`, so it requires `u` and its substitutions to be real.
# The rule engine uses real-only functions, so mark the placeholder's eventual
# domain without changing its type during recursive integration.
struct ComplexSubstitution end

function complex_substitution_marker(u)
    u = SymbolicUtils.unwrap(u)
    u isa SymbolicUtils.BasicSymbolic || return nothing
    context = SymbolicUtils.getmetadata(u, ComplexSubstitution, nothing)
    context === nothing || return (u, context)
    if iscall(u)
        for arg in arguments(u)
            marker = complex_substitution_marker(arg)
            marker === nothing || return marker
        end
    end
    return nothing
end

function provably_real_substitution(u)
    SymbolicUtils.symtype(u) <: Real && return true
    u = SymbolicUtils.unwrap(u)
    u isa SymbolicUtils.BasicSymbolic && iscall(u) || return false
    operation(u) === abs && return true
    return operation(u) in (+, -, *, /) && all(provably_real_substitution, arguments(u))
end

function real_after_substitution(u)
    marker = complex_substitution_marker(u)
    marker === nothing && return provably_real_substitution(u)
    variable, (original, from, to) = marker
    restored = substitute(u, variable => original)
    return real_after_substitution(substitute(restored, from => to))
end

reciprocal_log(u) = real_after_substitution(u) ? log(abs(u)) : log(u)
# Symbolics stores an irrational coefficient such as `π` as `identity(π)`.
const CONSTANT_OPERATIONS = (+, -, *, /, ^, sqrt, exp, log, identity)

function is_constant(u)
    return !SymbolicUtils.query(SymbolicUtils.unwrap(u)) do v
        v = SymbolicUtils.unwrap_const(v)
        v isa Number && return v isa Complex{Num}
        return !SymbolicUtils.iscall(v) || all(f -> f !== SymbolicUtils.operation(v), CONSTANT_OPERATIONS)
    end
end

# Evaluate `u` bottom up, visiting a shared subexpression once. `leaf` converts a number
# and `call(op, args, vals)` combines the values of the arguments of a call.
function evaluate_constant(leaf, call, u, cache = IdDict{Any, Any}())
    u = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(u))
    u isa Number && return leaf(u)
    SymbolicUtils.iscall(u) || return nothing
    return get!(cache, u) do
        args = SymbolicUtils.arguments(u)
        call(SymbolicUtils.operation(u), args, map(arg -> evaluate_constant(leaf, call, arg, cache), args))
    end
end

# The cost of exact arithmetic grows with the degree and the coefficient size of the
# minimal polynomial. A sum of `k` independent square roots has degree `2^k`, and a power
# multiplies the coefficient size. Constants above these limits are not evaluated exactly.
const MAX_ALGEBRAIC_DEGREE = 32
const MAX_ALGEBRAIC_BITS = 4096

function bounded_algebraic(op, a, b)
    (a === nothing || b === nothing) && return nothing
    return Nemo.degree(a) * Nemo.degree(b) > MAX_ALGEBRAIC_DEGREE ? nothing : op(a, b)
end

# Only evaluate arithmetic calls, even when a registered function has no variables.
algebraic_constant_value(u) = evaluate_constant(algebraic_number, algebraic_call, u)

function algebraic_number(u)
    u isa Union{Integer, Rational, Complex{<:Union{Integer, Rational}}} || return nothing
    return isfinite(u) ? QQBarFieldElem(u) : NaN
end

function algebraic_call(op, args, vals)
    any(v -> v === NaN, vals) && return NaN
    op === (/) && vals[2] !== nothing && iszero(vals[2]) && return NaN
    any(isnothing, vals) && return nothing

    if op === (^)
        exponent = SymbolicUtils.unwrap_const(args[2])
        exponent isa Integer || exponent == 1 // 2 || return nothing
        iszero(vals[1]) && exponent < 0 && return NaN
        if exponent isa Integer
            Nemo.height_bits(vals[1]) * abs(big(exponent)) <= MAX_ALGEBRAIC_BITS || return nothing
        else
            2 * Nemo.degree(vals[1]) <= MAX_ALGEBRAIC_DEGREE || return nothing
        end
        return vals[1]^exponent
    end
    op === log && iszero(vals[1]) && return NaN
    op === sqrt && return 2 * Nemo.degree(vals[1]) > MAX_ALGEBRAIC_DEGREE ? nothing : sqrt(vals[1])
    op === identity && return vals[1]
    op === (-) && length(vals) == 1 && return -vals[1]
    op in (+, *, -, /) && return reduce((a, b) -> bounded_algebraic(op, a, b), vals)
    return nothing
end

# Only for a `u` that satisfies `is_constant`. Complex arithmetic lets the fold
# pass through nonreal intermediate values without a `DomainError`.
approximate_constant_value(u) = evaluate_constant(ComplexF64, (op, _, vals) -> op(vals...), u)

# Certified enclosure of a `u` that satisfies `is_constant`.
function constant_enclosure(C, u)
    function call(op, args, vals)
        exponent = op === (^) ? SymbolicUtils.unwrap_const(args[2]) : nothing
        return exponent isa Integer ? vals[1]^exponent : op(vals...)
    end
    return evaluate_constant(v -> number_enclosure(C, v), call, u)
end

# A number type without a known enclosure becomes `NaN`, which leaves every comparison
# undecided. The conversion of a float is exact whatever the ambient `BigFloat` precision.
function number_enclosure(C, u)
    u isa Complex && return number_enclosure(C, real(u)) + number_enclosure(C, imag(u)) * Nemo.onei(C)
    u isa BigFloat && return C(u)
    u isa AbstractFloat && return isfinite(u) ? C(Rational{BigInt}(u)) : C(NaN)
    return u isa Union{Integer, Rational, AbstractIrrational} ? C(u) : C(NaN)
end

# Compare exactly where possible. Otherwise decide only when interval arithmetic
# certifies the sign of the difference, and return `nothing` when it does not.
# Return `NaN` when exact evaluation finds an undefined constant such as `1 / 0` or
# `log(0)`. Every ordering of `NaN` is false, so neither `pos` nor `neg` accepts it, while
# `nothing` makes them fall back to the structure of the expression.
function compare_constants(u, v)
    (is_constant(u) && is_constant(v)) || return nothing
    a, b = algebraic_constant_value(u), algebraic_constant_value(v)
    (a === NaN || b === NaN) && return NaN
    if a !== nothing && b !== nothing
        return Nemo.is_real(a) && Nemo.is_real(b) ? cmp(a, b) : nothing
    end
    C = Nemo.AcbField(256; cached = false)
    c, d = constant_enclosure(C, u), constant_enclosure(C, v)
    all(w -> isfinite(w) && iszero(imag(w)), (c, d)) || return nothing
    difference = real(c - d)
    Nemo.contains_zero(difference) && return iszero(difference) ? 0 : nothing
    return Nemo.is_positive(difference) ? 1 : -1
end

constant_sign(u) = compare_constants(u, 0)

# Normalize exact zero coefficients before the rules inspect the integrand.
function fold_zero_constants(u, cache = IdDict{Any, Any}())
    SymbolicUtils.iscall(u) || return u
    return get!(cache, u) do
        if is_constant(u)
            v = algebraic_constant_value(u)
            return v isa QQBarFieldElem && iszero(v) ? zero(u) : u
        end
        op = SymbolicUtils.operation(u)
        any(f -> f === op, (+, -, *, /, ^, sqrt)) || return u
        args = SymbolicUtils.arguments(u)
        folded = map(arg -> fold_zero_constants(arg, cache), args)
        all(splat(===), zip(args, folded)) && return u
        op === (/) && symbolic_iszero(folded[2]) && return u
        op === (^) && symbolic_iszero(folded[1]) && return u
        return op(folded...)
    end
end

function unwrap_named_constant(v)
    v = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(v))
    # SymbolicUtils can represent named irrational constants as identity calls.
    if iscall(v) && operation(v) === identity && length(arguments(v)) == 1
        inner = SymbolicUtils.unwrap_const(only(arguments(v)))
        (inner === π || inner === ℯ) && return inner
    end
    return v
end

# Irrational constants other than `π` and `ℯ` stay undecided: `eq` also accepts a rounded
# numerator for them, and `log(-q)` would then have the wrong slope near the vertex.
function negative_definite_quadratic(a, b, c)
    other_irrational(v) = v isa AbstractIrrational && v !== π && v !== ℯ
    any((a, b, c)) do u
        SymbolicUtils.query(v -> other_irrational(SymbolicUtils.unwrap_const(v)), SymbolicUtils.unwrap(u))
    end && return false
    term(op, args...) = SymbolicUtils.term(op, args...; type = Real)
    discriminant = term(-, term(*, 4, a, c), term(^, b, 2))
    return isequal(constant_sign(c), -1) && isequal(constant_sign(discriminant), 1)
end

# `(r, k)` with `v == r * prod(k)` exactly, `r` rational and `k` a tuple of π and ℯ.
function rational_monomial(v)
    v = unwrap_named_constant(v)
    (v === π || v === ℯ) && return (one(Rational{BigInt}), (v,))
    if iscall(v) && operation(v) === *
        r = one(Rational{BigInt})
        atoms = []
        for arg in arguments(v)
            m = rational_monomial(arg)
            m === nothing && return nothing
            ri, ki = m
            r *= ri
            append!(atoms, ki)
        end
        return (r, Tuple(atoms))
    end
    if iscall(v) && operation(v) === /
        args = arguments(v)
        length(args) == 2 || return nothing
        num = rational_monomial(args[1])
        den = rational_monomial(args[2])
        (num === nothing || den === nothing) && return nothing
        (rn, kn), (rd, kd) = num, den
        isempty(kd) && isfinite(rd) && !iszero(rd) || return nothing
        return (rn / rd, kn)
    end
    v isa Union{Integer, Rational, AbstractFloat} && isfinite(v) || return nothing
    return (Rational{BigInt}(v), ())
end

"""
    exact_quadratic_log_match(a, b, c, d, e)

Whether `d + e*x` is proven exactly proportional to the derivative of
`a + b*x + c*x^2`, i.e. `2*c*d == b*e`, when `a`, `b` or `c` is `π` or `ℯ`.
Each coefficient must be a finite real number, a named constant, a product of
those, or a quotient of such a coefficient by a finite, nonzero rational
coefficient with no named constants. Quotients divide the rational multipliers
while retaining the numerator's named constants, and terms are compared as a
rational multiplier times named constants, so a float approximating a named
constant never matches it. Returns `true` when `a`, `b` and `c` contain no
named constant. Otherwise returns `true` or `false` for classified exact
coefficients, and `nothing` when a coefficient cannot be classified.

    exact_quadratic_log_match(p, q, x)

The same test for polynomials `p` and `q` in `x` when `q` has degree two, on
their exact expanded coefficients; `false` when they are not exact polynomials of
that shape. `true` for any other degree.
"""
function exact_quadratic_log_match(a, b, c, d, e)
    coeffs = map(unwrap_named_constant, (a, b, c, d, e))
    any(v -> v === π || v === ℯ, coeffs[1:3]) || return true
    return exact_derivative_proportion(coeffs[2:5]...)
end

function exact_quadratic_log_match(p, q, x)
    contains_named_constant(q) && poly_degree(q, x) == 2 || return true
    coeffs = exact_quadratic_coefficients(p, q, x)
    return !isnothing(coeffs) && exact_derivative_proportion(coeffs[2:5]...) === true
end

# Whether `2*c*d == b*e` exactly, each a rational multiplier times named constants.
function exact_derivative_proportion(b, c, d, e)
    monomials = map(rational_monomial, (b, c, d, e))
    any(isnothing, monomials) && return nothing
    (rb, kb), (rc, kc), (rd, kd), (re, ke) = monomials
    left, right = 2 * rc * rd, rb * re
    iszero(left) && iszero(right) && return true
    order(k) = sort!(collect(Int, map(v -> v === π ? 1 : 2, k)))
    return left == right && order((kc..., kd...)) == order((kb..., ke...))
end

const ExactConstant = Dict{Tuple{Int, Int}, Rational{BigInt}}
const ExactPolynomial = Dict{Int, ExactConstant}

# Coefficients of `u` as a polynomial in `x`, each a polynomial in the formal constants
# π and ℯ with exact rational coefficients: `r * π^i * ℯ^j` is `(i, j) => r`. Every
# finite real literal enters as the exact rational it denotes, so nothing is rounded.
# `nothing` for anything that is not such a polynomial of degree at most `max_degree`.
function exact_polynomial(u, x; max_degree = 4)
    u = unwrap_named_constant(u)
    constant(key, r = one(Rational{BigInt})) = ExactPolynomial(0 => ExactConstant(key => r))
    isequal(u, SymbolicUtils.unwrap(x)) && return ExactPolynomial(1 => ExactConstant((0, 0) => 1))
    u === π && return constant((1, 0))
    u === ℯ && return constant((0, 1))
    if u isa Union{Integer, Rational, AbstractFloat}
        isfinite(u) || return nothing
        return iszero(u) ? ExactPolynomial() : constant((0, 0), Rational{BigInt}(u))
    end
    iscall(u) || return nothing
    args = map(a -> exact_polynomial(a, x; max_degree), arguments(u))
    any(isnothing, args) && return nothing
    op = operation(u)
    op === (+) && return reduce(add_exact, args; init = ExactPolynomial())
    op === (*) && return product_exact(args, max_degree)
    if op === (/) && length(args) == 2
        divisor = get(args[2], 0, ExactConstant())
        (length(args[2]) == 1 && length(divisor) == 1 && haskey(divisor, (0, 0))) || return nothing
        return mul_exact(args[1], constant((0, 0), inv(divisor[(0, 0)])); max_degree)
    end
    if op === (^) && length(args) == 2
        n = SymbolicUtils.unwrap_const(arguments(u)[2])
        n isa Integer && !(n isa Bool) && 0 <= n <= max_degree || return nothing
        return product_exact(fill(args[1], n), max_degree)
    end
    return nothing
end

function add_exact(l::ExactConstant, r::ExactConstant)
    s = mergewith(+, l, r)
    filter!(kv -> !iszero(last(kv)), s)
    return s
end

function mul_exact(l::ExactConstant, r::ExactConstant)
    s = ExactConstant()
    for ((i, j), a) in l, ((k, m), b) in r
        s[(i + k, j + m)] = get(s, (i + k, j + m), 0) + a * b
    end
    filter!(kv -> !iszero(last(kv)), s)
    return s
end

function add_exact(l::ExactPolynomial, r::ExactPolynomial)
    s = mergewith(add_exact, l, r)
    filter!(kv -> !isempty(last(kv)), s)
    return s
end

function mul_exact(l::ExactPolynomial, r::ExactPolynomial; max_degree)
    s = ExactPolynomial()
    for (i, a) in l, (k, b) in r
        i + k > max_degree && return nothing
        s[i + k] = add_exact(get(s, i + k, ExactConstant()), mul_exact(a, b))
    end
    filter!(kv -> !isempty(last(kv)), s)
    return s
end

function product_exact(factors, max_degree)
    product = ExactPolynomial(0 => ExactConstant((0, 0) => 1))
    for factor in factors
        product = mul_exact(product, factor; max_degree)
        isnothing(product) && return nothing
    end
    return product
end

# `r`, `π` or `ℯ` for a coefficient that is exactly one of them; `nothing` otherwise.
function exact_constant_value(c::ExactConstant)
    isempty(c) && return 0 // 1
    length(c) == 1 || return nothing
    (key, r), = c
    key == (0, 0) && return r
    r == 1 || return nothing
    return key == (1, 0) ? π : key == (0, 1) ? ℯ : nothing
end

# `(a, b, c, d, e)` of `q = a + b x + c x^2` and `p = d + e x`, with named constants
# kept formal, or `nothing` unless `p` and `q` are exactly such polynomials.
function exact_quadratic_coefficients(p, q, x)
    P = exact_polynomial(p, x)
    !isnothing(P) && all(<=(1), keys(P)) || return nothing
    d, e = (exact_constant_value(get(P, k, ExactConstant())) for k in 0:1)
    (isnothing(d) || isnothing(e)) && return nothing

    Q = exact_polynomial(q, x)
    !isnothing(Q) && all(<=(2), keys(Q)) || return nothing
    a, b, c = (exact_constant_value(get(Q, k, ExactConstant())) for k in 0:2)
    return any(isnothing, (a, b, c)) ? nothing : (a, b, c, d, e)
end

function contains_named_constant(u)
    u = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(u))
    (u === π || u === ℯ) && return true
    return iscall(u) && any(contains_named_constant, arguments(u))
end

"""
    named_quadratic_log_integral(p, q, x)

The antiderivative `e / (2c) * log(-q)` of `p / q` for a quadratic
`q = a + b*x + c*x^2` with a named-constant coefficient and `p = d + e*x`, or
`nothing` unless `q` is proven negative-definite and `p` exactly proportional to
`dq/dx`. The coefficients are the exact rational values of the expanded
polynomials with `π` and `ℯ` kept formal. A linear coefficient of `π` or `ℯ`
uses `log_negative_quadratic` to evaluate the real or complex logarithm of `-q`.
Its output uses `BigFloat` precision if either input polynomial has a `BigFloat`,
big integer or big rational literal, and otherwise retains the widest float type
among the written coefficients. If the named constants cancel, the argument is
rebuilt from the exact rational coefficients.
"""
function named_quadratic_log_integral(p, q, x)
    contains_named_constant(q) || return nothing
    coeffs = exact_quadratic_coefficients(p, q, x)
    isnothing(coeffs) && return nothing
    a, b, c, d, e = coeffs
    (iszero(c) || iszero(e)) && return nothing
    exact_derivative_proportion(b, c, d, e) === true && negative_definite_quadratic(a, b, c) || return nothing
    written = coefficient_literals(q)
    A, B, C = map(v -> argument_coefficient(v, written), (a, b, c))
    if b === π || b === ℯ
        numerator_literals = coefficient_literals(p)
        use_bigfloat = any(is_big_literal, written) || any(is_big_literal, numerator_literals)
        E = argument_coefficient(e, numerator_literals)
        return log_negative_quadratic(unwrap_named_constant(A), b, unwrap_named_constant(C), unwrap_named_constant(E), x, use_bigfloat)
    end
    return exact_quotient_multiplier(e, c) * log(-(A + B * x + C * x^2))
end

# The float, rational and big integer literals written in `u`.
function coefficient_literals(u, found = Union{AbstractFloat, Rational, BigInt}[])
    u = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(u))
    if u isa BigInt
        push!(found, u)
    elseif u isa Union{AbstractFloat, Rational}
        isfinite(u) && push!(found, u)
    elseif iscall(u)
        foreach(a -> coefficient_literals(a, found), arguments(u))
    end
    return found
end

is_big_literal(v) = v isa Union{BigFloat, BigInt, Rational{BigInt}}

function literal_precision_rank(v)
    v isa BigFloat && return 6
    is_big_literal(v) && return 5
    v isa Float64 && return 4
    v isa Float32 && return 3
    v isa Float16 && return 2
    return 0
end

function widest_float_type(written)
    best, best_rank = nothing, 0
    for v in written
        v isa Union{Float16, Float32, Float64} || continue
        rank = literal_precision_rank(v)
        if rank > best_rank
            best, best_rank = typeof(v), rank
        end
    end
    return best
end

# Preserve the widest matching written literal, then any big or float precision
# among the written coefficients, without rounding the exact coefficient.
function argument_coefficient(v::Rational, written)
    best, best_rank = nothing, 0
    for l in written
        l == v || continue
        rank = literal_precision_rank(l)
        if rank > best_rank
            best, best_rank = l, rank
        end
    end
    best_rank > 0 && return Symbolics.Num(best)
    if any(is_big_literal, written)
        return Symbolics.Num(isinteger(v) ? big(numerator(v)) : Rational{BigInt}(v))
    end
    float_type = widest_float_type(written)
    if !isnothing(float_type)
        f = float_type(v)
        isfinite(f) && f == v && return Symbolics.Num(f)
    end
    isinteger(v) && return exact_coefficient_expression(v)
    f = Float64(v)
    isfinite(f) && f == v && return Symbolics.Num(f)
    return wide_rational_expression(v)
end
argument_coefficient(v, _) = Symbolics.Num(v)

function wide_rational_expression(v::Rational)
    n, d = numerator(v), denominator(v)
    if typemin(Int64) <= n <= typemax(Int64) && d <= typemax(Int64)
        return Symbolics.Num(Rational{Int128}(Int128(n), Int128(d)))
    end
    return Symbolics.Num(v)
end

# A coefficient from `exact_constant_value` as a symbolic expression: a rational stays
# exact and `π` or `ℯ` stays symbolic.
function exact_coefficient_expression(v::Rational)
    n, d = numerator(v), denominator(v)
    if typemin(Int) <= n <= typemax(Int) && d <= typemax(Int)
        n, d = Int(n), Int(d)
    end
    return Symbolics.Num(isone(d) ? n : n // d)
end
exact_coefficient_expression(v) = Symbolics.Num(v)

# `e / (2c)` for `e` a rational times named constants and `c` rational: the rational
# part is exact and the named constants stay symbolic.
function exact_quotient_multiplier(e, c)
    (re, ke), (rc, _) = rational_monomial(e), rational_monomial(c)
    return exact_coefficient_expression(re / (2 * rc)) * prod(Symbolics.Num, ke; init = 1)
end

function negative_definite_binomial(a, b, n)
    eq(n, 2) && return negative_definite_quadratic(a, 0, b)
    a, b, n = map(SymbolicUtils.unwrap_const, (a, b, n))
    n isa Integer && !(n isa Bool) && n > 2 && iseven(n) || return false
    all(v -> v isa Union{Integer, Rational}, (a, b)) || return false
    negative_definite_quadratic(a, 0, b) || return false
    # `-a`, `-b` and the rule's divisor `b * n` wrap for some machine types
    return all(v -> -numerator(v) > 0, (a, b)) && b * n == Rational{BigInt}(b) * n
end

# Quadratics with `π` or `ℯ` have their own primitive, `named_quadratic_log_integral`.
function negative_definite_composed_quadratic(q, x)
    contains_named_constant(q) && return false
    degree = poly_degree(q, x)
    degree isa Integer && !(degree isa Bool) && degree > 0 && iseven(degree) || return false
    n = div(degree, 2)
    coeffs, residual = Symbolics.polynomial_coeffs(q, [x])
    symbolic_iszero(residual) || return false
    terms = (x^0, x^n, x^degree)
    all(term -> any(t -> isequal(term, t), terms), keys(coeffs)) || return false
    return negative_definite_quadratic((get(coeffs, term, 0) for term in terms)...)
end

function eq(a, b)
    a = SymbolicUtils.unwrap_const(a)
    b = SymbolicUtils.unwrap_const(b)
    return symbolic_iszero(SymbolicUtils.simplify(a - b))
end

symbolic_iszero(x) = begin
    x = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(x))
    x isa Number && iszero(x)
end

symbolic_isone(x) = begin
    x = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(x))
    x isa Number && isone(x)
end

ext_isinteger(u::SymbolicUtils.BasicSymbolic) = false
ext_isinteger(u::Number) = isinteger(u)
ext_isinteger(u::Any) = false
ext_isinteger(args...) = all(ext_isinteger(arg) for arg in args)

half_integer(u::SymbolicUtils.BasicSymbolic) = false
half_integer(u::Number) = isinteger(u - 1 // 2)
half_integer(u::Any) = false
half_integer(args...) = all(half_integer(arg) for arg in args)

function ext_iseven(u)
    s(u) && return false # for symbolic expressions
    isa(u, Number) && return iseven(u) # for numeric types
    return false
end

function ext_isodd(u)
    s(u) && return false # for symbolic expressions
    isa(u, Number) && return isodd(u) # for numeric types
    return false
end

# If m, n, ... are explicit fractions, fraction(m,n,...) returns true
isfraction(args...) = all(isa(arg, Rational) && denominator(arg) != 1 for arg in args)
# If m, n, ... are integers or fractions, rational(m,n,...) returns true
isrational(args...) = all(isa(arg, Rational) || isa(arg, Integer) for arg in args)

# If u is a sum, sumQ(u) returns true; else it returns false.
function issum(u)
    u = SymbolicUtils.unwrap(u)
    return SymbolicUtils.iscall(u) && SymbolicUtils.operation(u) === +
end

function isprod(u)
    u = SymbolicUtils.unwrap(u)
    return SymbolicUtils.iscall(u) && SymbolicUtils.operation(u) === *
end

function isdiv(u)
    u = SymbolicUtils.unwrap(u)
    return SymbolicUtils.iscall(u) && SymbolicUtils.operation(u) === /
end

function ispow(u)
    u = SymbolicUtils.unwrap(u)
    return SymbolicUtils.iscall(u) && SymbolicUtils.operation(u) === ^
end

const trig_functions = [sin, cos, tan, cot, sec, csc]
istrig(funct) = in(funct, trig_functions)

function ext_coeff(u, x)
    try
        coeffs, _ = Symbolics.polynomial_coeffs(u, [x])
        return get(coeffs, x, zero(u))
    catch
        return 0
    end
end

function ext_coeff(u, x, n)
    try
        coeffs, _ = Symbolics.polynomial_coeffs(u, [x])
        return get(coeffs, x^n, zero(u))
    catch
        return 0
    end
end

# SimplifyIntegrand[u,x] simplifies u and returns the result in a standard form recognizable by integration rules
function ext_simplify(u, x)
    return simplify(u)
end

# If u is a polynomial in x, expand_linear_product(v, u, a, b, x) expands v*u
# into a sum of terms of the form c*v*(a+b*x)^n where n is a non-negative integer
# usually v = (a + bx)^(non integer number)
# Example:
# julia> SymbolicIntegration.expand_linear_product((3 + 6x)^(2.1),(-1 + 2x)^2, 3, 6, x)
# (4//1)*((3 + 6x)^2.1) - (4//3)*((3 + 6x)^3.1) + (1//9)*((3 + 6x)^4.1)
function _shifted_monomial_degree(mon, x)
    symbolic_isone(mon) && return 0
    isequal(mon, x) && return 1
    if ispow(mon)
        args = SymbolicUtils.arguments(mon)
        isequal(args[1], x) && return _nonneg_degree(args[2])
    end
    return nothing
end

const _ExactShiftNumber = Union{Integer, Rational, Complex{<:Union{Integer, Rational}}}

function _widen_exact(val)
    v = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(val))
    if v isa Integer && !(v isa Bool)
        return BigInt(v)
    elseif v isa Rational
        return Rational{BigInt}(BigInt(numerator(v)), BigInt(denominator(v)))
    elseif v isa Complex{<:Integer}
        return Complex(BigInt(real(v)), BigInt(imag(v)))
    elseif v isa Complex{<:Rational}
        return Complex(
            Rational{BigInt}(BigInt(numerator(real(v))), BigInt(denominator(real(v)))),
            Rational{BigInt}(BigInt(numerator(imag(v))), BigInt(denominator(imag(v)))),
        )
    end
    return v isa Number ? v : val
end

# Keep Int32 headroom so downstream integer arithmetic in rules avoids Int64 overflow.
function _narrow_exact(val)
    if val isa BigInt
        return typemin(Int32) < val <= typemax(Int32) ? Int(val) : val
    elseif val isa Rational{BigInt}
        n, d = numerator(val), denominator(val)
        if typemin(Int32) < n <= typemax(Int32) && typemin(Int32) < d <= typemax(Int32)
            return Rational{Int}(Int(n), Int(d))
        end
        return val
    elseif val isa Complex
        return Complex(_narrow_exact(real(val)), _narrow_exact(imag(val)))
    end
    return val
end

function _hw_float_type(vals...)
    any(v -> v isa BigFloat || (v isa Complex && real(v) isa BigFloat), vals) && return nothing
    T = nothing
    has_irrational = false
    for v in vals
        if v isa AbstractFloat
            T = T === nothing ? typeof(v) : promote_type(T, typeof(v))
        elseif v isa Irrational
            has_irrational = true
        elseif v isa Complex && real(v) isa AbstractFloat
            vt = typeof(real(v))
            T = T === nothing ? vt : promote_type(T, vt)
        end
    end
    return T !== nothing ? T : (has_irrational ? Float64 : nothing)
end

function _narrow_shift_coeff(val, hw_T)
    if hw_T !== nothing
        val isa BigFloat && return convert(hw_T, val)
        val isa Complex{BigFloat} && return Complex{hw_T}(convert(hw_T, real(val)), convert(hw_T, imag(val)))
    end
    return _narrow_exact(val)
end

function _exact_quotient_wide(num, den)
    num_c = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(num))
    den_c = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(den))
    if num_c isa _ExactShiftNumber && den_c isa _ExactShiftNumber
        q = _widen_exact(num_c) // _widen_exact(den_c)
        if q isa Rational
            return isone(denominator(q)) ? numerator(q) : q
        elseif q isa Complex{<:Rational}
            return isone(denominator(real(q))) && isone(denominator(imag(q))) ?
                Complex(numerator(real(q)), numerator(imag(q))) : q
        end
        return q
    end
    return num / den
end

function expand_linear_product(v, u, a, b, x)
    !poly(u, x) && throw(ArgumentError("u must be a polynomial in x"))
    contains_var(a, b, x) && throw(ArgumentError("a and b must be constants (free of x)"))
    symbolic_iszero(b) && return nothing

    u_unwrapped = SymbolicUtils.unwrap(u)
    x_unwrapped = SymbolicUtils.unwrap(x)
    coeffs_map, residual = try
        Symbolics.polynomial_coeffs(u_unwrapped, [x_unwrapped])
    catch
        return nothing
    end
    symbolic_iszero(residual) || return nothing

    deg_coeffs = Pair{Int, Any}[]
    N = 0
    for (mon, coeff) in coeffs_map
        k = _shifted_monomial_degree(mon, x_unwrapped)
        k === nothing && return nothing
        k > typemax(Int) && return nothing
        ki = Int(k)
        push!(deg_coeffs, ki => coeff)
        ki > N && (N = ki)
    end
    isempty(deg_coeffs) && return zero(v)

    a_val = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(a))
    b_val = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(b))
    a_num = a_val isa Number
    b_num = b_val isa Number
    a_w = a_num ? _widen_exact(a_val) : nothing
    b_w = b_num ? _widen_exact(b_val) : nothing
    linear = a + b * x
    result = nothing
    for j in 0:N
        num_acc = nothing
        num_vals = Any[]
        sym_acc = nothing
        for (k, c_k) in deg_coeffs
            k < j && continue
            c_val = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(c_k))
            c_num = c_val isa Number
            binom_c = binomial(big(k), j)
            if a_num && b_num && c_num
                a_pow = k == j ? big(1) : (-a_w)^(k - j)
                b_pow = k == 0 ? big(1) : b_w^k
                term = _exact_quotient_wide(_widen_exact(c_val) * binom_c * a_pow, b_pow)
                num_acc = num_acc === nothing ? term : num_acc + term
                push!(num_vals, a_val, b_val, c_val)
            else
                # Separate numeric factors and narrow them before multiplying symbolic subexpressions.
                num_factor = binom_c
                sym_num = nothing
                sym_den = nothing
                scalar_vals = Any[]
                if c_num
                    num_factor *= _widen_exact(c_val)
                    push!(scalar_vals, c_val)
                else
                    sym_num = c_k
                end
                if k != j
                    if a_num
                        num_factor *= (-a_w)^(k - j)
                        push!(scalar_vals, a_val)
                    else
                        a_sym = (-a)^(k - j)
                        sym_num = sym_num === nothing ? a_sym : sym_num * a_sym
                    end
                end
                if k != 0
                    if b_num
                        num_factor = _exact_quotient_wide(num_factor, b_w^k)
                        push!(scalar_vals, b_val)
                    else
                        sym_den = b^k
                    end
                end
                scalar = _narrow_shift_coeff(num_factor, _hw_float_type(scalar_vals...))
                term = if sym_num === nothing
                    scalar
                elseif scalar isa Integer && scalar == 1
                    sym_num
                elseif scalar isa Integer && scalar == -1 &&
                        sym_num isa SymbolicUtils.BasicSymbolic && isdiv(sym_num)
                    sym_num / -1
                else
                    scalar * sym_num
                end
                if sym_den !== nothing
                    term = term / sym_den
                end
                sym_acc = sym_acc === nothing ? term : sym_acc + term
            end
        end
        shifted_coeff = if num_acc === nothing
            sym_acc
        else
            num_narrow = _narrow_shift_coeff(num_acc, _hw_float_type(num_vals...))
            sym_acc === nothing ? num_narrow : num_narrow + sym_acc
        end
        shifted_coeff === nothing && continue
        simplified = simp(shifted_coeff, x)
        symbolic_iszero(simplified) && continue
        piece = j == 0 ? v * simplified : v * simplified * linear^j
        result = result === nothing ? piece : result + piece
    end
    return result === nothing ? zero(v) : result
end

# TODO this is not enough, not taking all the cases of rubi
# TODO function ext_expand(expr::Union{SymbolicUtils.BasicSymbolic{Real}, Num}, x::Union{SymbolicUtils.BasicSymbolic{Real}, Num})
# TODO address x / ((1 + x)^2)
function ext_expand(expr, x)
    f(p) = !contains_var(p, x) # f stands for free of x
    p(pa) = poly(pa, x)

    # note that m can be a non integer
    case1 = @rule (~u::p) * ((~a::f) + (~!b::f) * x)^(~m::f) => ~
    t = case1(expr) # t stands for tmp
    if t !== nothing
        expanded = expand_linear_product((t[:a] + t[:b] * x)^t[:m], t[:u], t[:a], t[:b], x)
        expanded !== nothing && return expanded
    end
    case1_1 = @rule (~u::(p -> poly(p, x))) / (((~a::f) + (~!b::f) * x)^(~m::f)) => ~ # TODO needed because of neim problem
    t = case1_1(expr)
    if t !== nothing
        expanded = expand_linear_product((t[:a] + t[:b] * x)^(-t[:m]), t[:u], t[:a], t[:b], x)
        expanded !== nothing && return expanded
    end

    case2 = @rule (~!a::f + ~!b::f * x)^(~!m::ext_isinteger) / (~!c::f + ~!d::f * x) => (~b * (~a + ~b * x)^(~m - 1)) ⨸ ~d + ((~a * ~d - ~b * ~c) * (~a + ~b * x)^(~m - 1)) ⨸ (~d * (~c + ~d * x))
    t = case2(expr)
    t !== nothing && return t

    case4 = @rule x / (~a::f + ~b::f * x) => 1 ⨸ ~b - ~a ⨸ (~b * (~a + ~b * x))
    t = case4(expr)
    t !== nothing && return t

    case5 = @rule (~d::f + ~!e::f * x) / (x * (~a::f + x^2)) => (~d + ~e * x) / (x * ~a) - (~d + ~e * x) * x / (~a * (~a + x^2))
    t = case5(expr)
    t !== nothing && return t

    case6 = @rule (~u::p) / (~v::p) => exponent_of(~u, x) >= exponent_of(~v, x) ? polynomial_divide(~u, ~v, x) : nothing
    t = case6(expr)
    t !== nothing && return t

    return expand(expr)
end

function ext_expand(u, v, x)
    return expand(u * v)
end

# ExpandToSum[u,x] returns u expanded into a sum of monomials of x.*
function expand_to_sum(u, x)
    return expand(u)
end

# ExpandToSum[u,v,x] returns v expanded into a sum of monomials of x and distributes u over v.
function expand_to_sum(u, v, x)
    return expand(u * v)
end

simp(u, x) = simplify(u)

expand_trig_reduce(u, x) = expand(simplify(u))
expand_trig_reduce(v, u, x) = expand(simplify(u * v))

# FracPart[u] returns the sum of the non-integer terms of u.
# fracpart(3//2 + x) = (1//2) + x, fracpart(2.4) = 2.4
function fracpart(a)
    if isrational(a)
        a - trunc(a)
    elseif issum(a)
        # If a is a sum, we return the sum of the fractional parts of each term
        return sum(fracpart(term) for term in SymbolicUtils.arguments(SymbolicUtils.unwrap(a)))
    else
        return a
    end
end

# IntPart[u] returns the sum of the integer terms of u.
function intpart(a)
    if isrational(a)
        trunc(a)
    elseif issum(a)
        # If a is a sum, we return the sum of the integer parts of each term
        return sum(intpart(term) for term in SymbolicUtils.arguments(SymbolicUtils.unwrap(a)))
    else
        return 0
    end
end

function ordered(op, u, v)
    u, v = map(SymbolicUtils.unwrap_const, (u, v))
    (s(u) || s(v)) || return op(u, v)
    c = compare_constants(u, v)
    return c !== nothing && op(c, 0)
end

gt(u, v) = ordered(>, u, v)
gt(u, v, w) = gt(u, v) && gt(v, w)
ge(u, v) = ordered(>=, u, v)
ge(u, v, w) = ge(u, v) && ge(v, w)
lt(u, v) = ordered(<, u, v)
lt(u, v, w) = lt(u, v) && lt(v, w)
le(u, v) = ordered(<=, u, v)
le(u, v, w) = le(u, v) && le(v, w)

# If a is an integer and a>b, igtQ(a,b) returns true, else it returns false.
igt(a, b) = ext_isinteger(a) && gt(a, b)
ige(a, b) = ext_isinteger(a) && ge(a, b)
ilt(a, b) = ext_isinteger(a) && lt(a, b)
ile(a, b) = ext_isinteger(a) && le(a, b)

rubi_sqrt(u) = sqrt(u)
function rubi_sqrt(u::Union{Integer, Rational})
    u >= 0 && return SymbolicUtils.simplify(SymbolicUtils.term(sqrt, u))
    # Widen before negating typemin.
    magnitude = numerator(u) == -numerator(u) ? -big(u) : -u
    return im * rubi_sqrt(magnitude)
end

# returns the simplest nth root of u
# TODO this doesnt allow for exact simplification of roots, maybe use SymbolicUtils.Pow{Real}(u, 1⨸n)?
function rt(u, n::Integer)
    ext_isodd(n) && lt(u, 0) && return -((-u)^(1 ⨸ n))
    n == 2 && isrational(u) && return rubi_sqrt(u)
    if !s(u) && u < 0
        u = Complex(u)
    end
    n == 2 && return rubi_sqrt(u)
    return u^(1 ⨸ n)
end

# An exact nonzero constant such as `2sqrt(10^16 + 1) - 2 * 10^8` still evaluates to
# zero in `Float64`, so an antiderivative must not divide by it.
function rounds_to_zero(u)
    eq(u, 0) && return true
    return is_constant(u) && (constant_sign(u) == 0 || iszero(approximate_constant_value(u)))
end

function integrate_rational_quartic(a, b, c, d, e, x)
    coefficients = (a, b, c, d, e)
    all(v -> v isa Union{Integer, Rational, AbstractFloat} && isfinite(v), coefficients) || return nothing
    a, b, c, d, e = map(Rational{BigInt}, coefficients)
    return integrate_risch((d + e * x^2) ⨸ (a + b * x^2 + c * x^4), x)
end

# If u is not 0 and has a positive form, posQ(u) returns True, else it returns False
function pos(u)
    u = SymbolicUtils.unwrap(u)
    !s(u) && return !eq(u, 0) && (u > 0)
    sg = constant_sign(u)
    sg === nothing || return sg > 0
    u = simplify(u)
    atom(u) && return true
    (isprod(u) || isdiv(u)) && return all(pos(arg) for arg in Symbolics.arguments(u))
    return true
end
function neg(u)
    # A certified sign settles it; `eq` goes through `simplify`, which misses
    # zeros such as `sqrt(2)*sqrt(3) - sqrt(6)`.
    if s(SymbolicUtils.unwrap(u))
        sg = constant_sign(u)
        sg === nothing || return sg < 0
    end
    return !pos(u) && !eq(u, 0)
end

# extended denominator
ext_den(u::Union{Num, SymbolicUtils.BasicSymbolic, Rational, Integer}) = denominator(u)
ext_den(u) = 1
ext_num(u::Union{Num, SymbolicUtils.BasicSymbolic, Rational, Integer}) = numerator(u)
ext_num(u) = u

# IntLinearQ[a,b,c,d,m,n,x] returns True iff (a+b*x)^m*(c+d*x)^n is integrable wrt x in terms of non-hypergeometric functions.
int_linear(a, b, c, d, m, n, x) =
    igt(m, 0) || igt(n, 0) ||
    ext_isinteger(3 * m, 3 * n) || ext_isinteger(4 * m, 4 * n) ||
    ext_isinteger(2 * m, 6 * n) || ext_isinteger(6 * m, 2 * n) ||
    ilt(m + n, -1) || (ext_isinteger(m + n) && isrational(m))

# IntBinomialQ[a,b,c,n,m,p,x] returns True iff (c*x)^m*(a+b*x^n)^p  is integrable wrt x in terms of non-hypergeometric functions.
int_binomial(a, b, c, n, m, p, x) =
    igt(p, 0) ||
    (isrational(m) && ext_isinteger(n, 2 * p)) ||
    ext_isinteger((m + 1) ⨸ n + p) ||
    (eq(n, 2) || eq(n, 4)) && ext_isinteger(2 * m, 4 * p) ||
    eq(n, 2) && ext_isinteger(6 * p) && (ext_isinteger(m) || ext_isinteger(m - p))

# IntBinomialQ[a,b,c,d,n,p,q,x] returns True iff  (a+b*x^n)^p*(c+d*x^n)^q is integrable wrt x in terms of non-Appell  functions.
int_binomial(a, b, c, d, n, p, q, x) =
    ext_isinteger(p, q) ||
    igt(p, 0) ||
    igt(q, 0) ||
    (eq(n, 2) || eq(n, 4)) && (
    ext_isinteger(p, 4 * q) ||
        ext_isinteger(4 * p, q)
) ||
    eq(n, 2) && (
    ext_isinteger(2 * p, 2 * q) ||
        ext_isinteger(3 * p, q) && eq(b * c + 3 * a * d, 0) ||
        ext_isinteger(p, 3 * q) && eq(3 * b * c + a * d, 0)
) ||
    eq(n, 3) && (
    ext_isinteger(p + 1 // 3, q) ||
        ext_isinteger(q + 1 // 3, p)
) ||
    eq(n, 3) && (
    ext_isinteger(p + 2 // 3, q) ||
        ext_isinteger(q + 2 // 3, p)
) && eq(b * c + a * d, 0)

# IntBinomialQ[a,b,c,d,e,m,n,p,q,x] returns True iff  (e*x)^m*(a+b*x^n)^p*(c+d*x^n)^q is integrable wrt x in terms of  non-Appell functions.
int_binomial(a, b, c, d, e, m, n, p, q, x) =
    ext_isinteger(p, q) ||
    igt(p, 0) ||
    igt(q, 0) ||
    eq(n, 2) && (ext_isinteger(m, 2 * p, 2 * q) || ext_isinteger(2 * m, p, 2 * q) || ext_isinteger(2 * m, 2 * p, q)) ||
    eq(n, 4) && (ext_isinteger(m, p, 2 * q) || ext_isinteger(m, 2 * p, q)) ||
    eq(n, 2) && ext_isinteger(m / 2, p + 1 // 3, q) && (eq(b * c + 3 * a * d, 0) || eq(b * c - 9 * a * d, 0)) ||
    eq(n, 2) && ext_isinteger(m / 2, q + 1 // 3, p) && (eq(a * d + 3 * b * c, 0) || eq(a * d - 9 * b * c, 0)) ||
    eq(n, 3) && ext_isinteger((m - 1) / 3, q, p - 1 // 2) && (eq(b * c - 4 * a * d, 0) || eq(b * c + 8 * a * d, 0) || eq(b^2 * c^2 - 20 * a * b * c * d - 8 * a^2 * d^2, 0)) ||
    eq(n, 3) && ext_isinteger((m - 1) / 3, p, q - 1 // 2) && (eq(4 * b * c - a * d, 0) || eq(8 * b * c + a * d, 0) || eq(8 * b^2 * c^2 + 20 * a * b * c * d - a^2 * d^2, 0)) ||
    eq(n, 3) && (ext_isinteger(m, q, 3 * p) || ext_isinteger(m, p, 3 * q)) && eq(b * c + a * d, 0) ||
    eq(n, 3) && (ext_isinteger((m + 2) / 3, p + 2 // 3, q) || ext_isinteger((m + 2) / 3, q + 2 // 3, p)) ||
    eq(n, 3) && (ext_isinteger(m / 3, p + 1 // 3, q) || ext_isinteger(m / 3, q + 1 // 3, p))

# IntQuadraticQ[a,b,c,d,e,m,p,x] returns True iff  (d+e*x)^m*(a+b*x+c*x^2)^p is integrable wrt x in terms of non-Appell  functions.
int_quadratic(a, b, c, d, e, m, p, x) =
    ext_isinteger(p) || igt(m, 0) ||
    ext_isinteger(2 * m, 2 * p) || ext_isinteger(m, 4 * p) ||
    ext_isinteger(m, p + 1 // 3) &&
    (
    eq(c^2 * d^2 - b * c * d * e + b^2 * e^2 - 3 * a * c * e^2, 0) ||
        eq(c^2 * d^2 - b * c * d * e - 2 * b^2 * e^2 + 9 * a * c * e^2, 0)
)

# If u has a nice squareroot (e.g. a positive number or none of the degrees of
# the factors of the squareroot of u are fractions), return true
function nice_sqrt(u)
    !s(u) && return u > 0
    return !fractional_power_factor(rt(u, 2))
end

# If a factor of u is a complex constant or a fractional power returns true
# julia> SymbolicIntegration.fractional_power_factor(((1+x)^(1//2))*x)
# true
function fractional_power_factor(expr)
    expr = SymbolicUtils.unwrap(expr)
    atom(expr) && return false
    !iscall(expr) && return false
    ispow(expr) && return (!ext_isinteger(arguments(expr)[2]) && isfraction(arguments(expr)[2]))
    isprod(expr) && return any(fractional_power_factor(f) for f in arguments(expr))
    return false
end

# If u is simpler than v, SimplerQ[u,v] returns True, else it
# returns False.  SimplerQ[u,u] returns False.
function simpler(u, v)
    if ext_isinteger(u)
        if ext_isinteger(v)
            if u == v
                return false
            elseif u == -v
                return v < 0
            else
                return abs(u) < abs(v)
            end
        else
            return true
        end
    end
    # If v is an integer but u is not
    if ext_isinteger(v)
        return false
    end
    # If u is a fraction
    if isa(u, Rational)
        if isa(v, Rational)
            if denominator(u) == denominator(v)
                return simpler(numerator(u), numerator(v))
            else
                return denominator(u) < denominator(v)
            end
        else
            return true
        end
    end
    # If v is a fraction but u is not
    if isa(v, Rational)
        return false
    end

    return expression_node_count(u) < expression_node_count(v)
end

expression_node_count(x) = SymbolicUtils.iscall(x) ?
    1 + sum(expression_node_count, SymbolicUtils.arguments(x)) : 1

# True if expr is an expression which cannot be divided into subexpressions, false otherwise
function atom(expr)
    expr = SymbolicUtils.unwrap(expr)
    if !SymbolicUtils.iscall(expr)
        return true
    end
    # If expr is a call, check if it has any arguments
    return isempty(SymbolicUtils.arguments(expr))
end

# If u+v is simpler than u, SumSimplerQ[u,v] returns True, else it returns False.
sumsimpler(u, v) = simpler(u + v, u) && !eq(u + v, u) && !eq(v, 0)

# If u is free of inverse, calculus and hypergeometric functions involving x, returns true; else it returns False
const inverse_functions = [
    asin, acos, atan, acot, asec, acsc,
    asinh, acosh, atanh, acoth, asech, acsch,
    HypergeometricFunctions._₂F₁, appell_f1,
]
function contains_inverse_function(expr, x)
    return any(contains_op(op, expr) for op in inverse_functions)
end

#=
also `substitute(integrate(integrand, int_var), from => to)` works
but using a custom function is better because
- if the integral is not solved, substitute does bad things like substituting the integration variable
- if the rule is stupid and does a substitution in which from and to are equal, we can stop it
- we can print rule application
=#
"""
    nonnegative_substitution(to)

`true` when the expression a change of variables substitutes for the new
variable can only take nonnegative values.

A principal even root is nonnegative: `sqrt(e + f*x)` and `(e + f*x)^(1//2)`
cannot be negative, while an odd root such as `(e + f*x)^(1//3)` can.
"""
function nonnegative_substitution(to)
    to = SymbolicUtils.unwrap(to)
    SymbolicUtils.iscall(to) || return false
    op = SymbolicUtils.operation(to)
    op === sqrt && return true
    op === (^) || return false
    e = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(SymbolicUtils.arguments(to)[2]))
    e isa Rational || return false
    return e > 0 && iseven(denominator(e))
end

"""
    drop_abs_of_nonnegative(integrand, int_var)

Rewrite `abs(int_var)`, `sqrt(int_var^2)` and `(int_var^2)^(1//2)` to `int_var`.

Only sound when `int_var` is known to be nonnegative, which
[`nonnegative_substitution`](@ref) decides for the caller.
"""
function drop_abs_of_nonnegative(integrand, int_var)
    is_int_var(y) = isequal(SymbolicUtils.unwrap(y), SymbolicUtils.unwrap(int_var))
    rules = [
        @rule(abs(~y::is_int_var) => ~y),
        @rule(sqrt((~y::is_int_var)^2) => ~y),
        @rule(((~y::is_int_var)^2)^(1 // 2) => ~y),
    ]
    rewriter = SymbolicUtils.Fixpoint(SymbolicUtils.Postwalk(SymbolicUtils.Chain(rules)))
    return rewriter(integrand)
end

function int_and_subst(
        integrand::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        int_var::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        from::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        to::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal},
        rule_from_identifier::String
    )

    (from === to) && return ∫(integrand, int_var)
    # The change of variables is the last place that knows the domain of the new
    # variable. `u = sqrt(e + f*x)` is nonnegative, so `sqrt(u^2)` in the
    # rewritten integrand is `u`; left alone it simplifies to `abs(u)`, which no
    # rule matches, and the integral comes back unevaluated. See issue #145.
    if nonnegative_substitution(to)
        integrand = drop_abs_of_nonnegative(integrand, int_var)
    end
    if VERBOSE
        printstyled("┌-------Applied rule $rule_from_identifier (change of variables):")
        for ss in split(pretty_print_rule(rule_from_identifier), '\n')
            printstyled("\n| "); printstyled(ss; bold = true)
        end
        printstyled("\n└-------with result: ")
        printstyled("∫" * replace(string(integrand), string(int_var) => "u") * " du"; color = :light_blue)
        print(" where ")
        printstyled(replace(string(from), string(int_var) => "u") * " = " * string(to), "\n"; color = :light_blue)
    end

    recursive_integrand, recursive_var, recursive_from = integrand, int_var, from
    if SymbolicUtils.symtype(int_var) <: Real && !real_after_substitution(to)
        recursive_var = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:substitution); type = Real)
        recursive_var = SymbolicUtils.setmetadata(recursive_var, ComplexSubstitution, (int_var, from, to))
        recursive_integrand = substitute(integrand, int_var => recursive_var)
        recursive_from = substitute(from, int_var => recursive_var)
    end
    result = integrate_rule_based(recursive_integrand, recursive_var; verbose = VERBOSE)
    push!(SILENCE, rule_from_identifier) # this is needed to not print again rule_from_identifier after the return of this function
    if !contains_int(result)
        result = substitute(result, recursive_from => to)
        return recursive_var === int_var ? result : substitute(result, recursive_var => int_var)
    end
    VERBOSE && println("Integral not solved")
    # substitute_after_int is a placeholder symbolic function
    return substitute_after_int(∫(integrand, int_var), from, to)
end

# distributes exp1 over exp2
function dist(exp1, exp2, x)
    exp1 = SymbolicUtils.unwrap(exp1)
    exp2 = SymbolicUtils.unwrap(exp2)
    if iscall(exp2) && operation(exp2) === +
        return sum(exp1 * t for t in arguments(exp2))
    else
        return exp1 * exp2
    end
end

const SPECIAL_FUNCTION_OPERATIONS = (
    SpecialFunctions.expinti,
    SpecialFunctions.expint,
    SpecialFunctions.gamma,
    SpecialFunctions.sinint,
    SpecialFunctions.cosint,
    SpecialFunctions.loggamma,
    SpecialFunctions.erfi,
    SpecialFunctions.erf,
    SpecialFunctions.besselj,
    SpecialFunctions.bessely,
    SpecialFunctions.besseli,
    SpecialFunctions.besselk,
    SpecialFunctions.hankelh1,
    SpecialFunctions.hankelh2,
    SpecialFunctions.airyai,
    SpecialFunctions.airybi,
    SpecialFunctions.airyaiprime,
    SpecialFunctions.airybiprime,
    Elliptic.F,
    Elliptic.E,
    Elliptic.Pi,
    hypergeometric1f1,
    hypergeometric2f1,
    hypergeometricpFq,
    PolyLog.reli,
    FresnelIntegrals.fresnelc,
    FresnelIntegrals.fresnels,
    sinhintegral,
    coshintegral,
)

function special_function_operation(op)
    return any(special_op -> op === special_op, SPECIAL_FUNCTION_OPERATIONS)
end

function contains_special_function(u)
    u = SymbolicUtils.unwrap(u)
    !iscall(u) && return false
    special_function_operation(operation(u)) && return true
    return any(contains_special_function(arg) for arg in arguments(u))
end

function distribute_special_function_product(factors, x)
    sum_index = findfirst(factor -> issum(factor) && contains_var(factor, x), factors)
    sum_index === nothing && return nothing
    any(contains_special_function, factors) || return nothing

    sum_factor = SymbolicUtils.unwrap(factors[sum_index])
    return map(arguments(sum_factor)) do term
        prod(i == sum_index ? term : factor for (i, factor) in pairs(factors))
    end
end

# linear(a+3x,x) true
# linear((x+1)^2 - x^2 - 1,x) true
function linear(args...)
    var = args[end]
    # Symbolics.linear_expansion(a + bx, x) = (b, a, true)
    for u in args[1:(end - 1)]
        tmp = Symbolics.linear_expansion(simplify(u; expand = true), var)
        if !tmp[3] || eq(tmp[1], 0)
            return false
        end
    end
    return true
end

# linear_without_simplify((x+1)^2 - x^2 - 1,x) false
function linear_without_simplify(args...)
    var = args[end]
    for u in args[1:(end - 1)]
        tmp = Symbolics.linear_expansion(u, var)
        if !tmp[3] || tmp[1] === 0
            return false
        end
    end
    return true
end

# if u is an expression equivalent to a+bx^n with a,b,n constants,
# b and n != 0, returns n
function binomial_degree(u, x)
    f(p) = !contains_var(p, x) # f stands for free of x
    return (@rule (~a::f) + (~!b::f) * x^(~!n::f) => ~n)(u)
end
# if u is an expression equivalent to a+bx^n with a,b,n constants,
# b and n != 0, returns true
isbinomial_without_simplify(u, x) = binomial_degree(u, x) !== nothing
isbinomial_without_simplify(u, x, pow) = binomial_degree(u, x) == pow

isbinomial(u, x) = isbinomial_without_simplify(simplify(u; expand = true), x)
isbinomial(u::Vector, x) = all(isbinomial(e, x) for e in u)
isbinomial(u, x, n) = isbinomial_without_simplify(simplify(u; expand = true), x, n)
isbinomial(u::Vector, x, n) = all(isbinomial(e, x, n) for e in u)

# if u is an expression equivalent to a*x^q+b*x^nwith a,b,n,q constants return n-q
function generalized_binomial_degree(u, x)
    f(p) = !contains_var(p, x) # f stands for free of x
    return (@rule (~a::f) * x^(~!q::f) + (~!b::f) * x^(~!n::f) => ~n - ~q)(u)
end
generalized_binomial_without_simplify(u, x) = generalized_binomial_degree(u, x) !== nothing
generalized_binomial(u, x) = generalized_binomial_without_simplify(simplify(u; expand = true), x)

# if u is an expression equivalent to a+b*x^n+c*x^(2n) with a,b,n non zero constants,
# b and n != 0, returns n
function trinomial_degree(u, x)
    f(p) = !contains_var(p, x) # f stands for free of x
    result = (@rule (~a::f) + (~!b::f) * x^(~!n::f) + (~!c::f) * x^(~n2::f) => ~)(u)
    result === nothing && return nothing
    # TODO all these cases are for oooomm problem
    n, n2 = result[:n], result[:n2]
    eq(n * 2, n2) && return n
    return eq(n2, 2 * n2) && return n2
end
trinomial_without_simplify(u, x) = trinomial_degree(u, x) !== nothing
trinomial(u, x) = trinomial_without_simplify(simplify(u; expand = true), x)
trinomial(u::Vector, x) = all(trinomial(e, x) for e in u)

# if u is an expression equivalent to a*x^q + b*x^n + c*x^(2*n-q) where n!=0, q!=0, b!=0 and c!=0, returns n-q
function generalized_trinomial_degree(u, x)
    f(p) = !contains_var(p, x) # f stands for free of x
    result = (@rule (~a::f) * x^(~q::f) + (~!b::f) * x^(~!n::f) + (~!c::f) * x^(~n2::f) => ~)(u)
    result === nothing && return nothing
    # TODO all these cases are for oooomm problem
    q, n, n2 = result[:q], result[:n], result[:n2]
    2 * n - q == n2 && return n - q
    2 * q - n == n2 && return q - n
    2 * n2 - q == n && return n2 - q
    2 * q - n2 == n && return q - n2
    2 * n - n2 == q && return n - n2
    return 2 * n2 - n == q && return n2 - n
end
# if u is an expression equivalent to a+bx^n with a,b,n constants,
# b and n != 0, returns true
generalized_trinomial_without_simplify(u, x) = generalized_trinomial_degree(u, x) !== nothing
generalized_trinomial(u, x) = generalized_trinomial_without_simplify(simplify(u; expand = true), x)
generalized_trinomial(u::Vector, x) = all(generalized_trinomial(e, x) for e in u)

function _contains_var_memo(expr, var, memo::IdDict{Any, Bool})
    expr = SymbolicUtils.unwrap(expr)
    isequal(expr, var) && return true
    SymbolicUtils.iscall(expr) || return false
    cached = get(memo, expr, nothing)
    cached !== nothing && return cached
    found = false
    for arg in SymbolicUtils.arguments(expr)
        if _contains_var_memo(arg, var, memo)
            found = true
            break
        end
    end
    memo[expr] = found
    return found
end

function _is_simple_poly_var(x)
    SymbolicUtils.unwrap_const(x) !== x && return false
    SymbolicUtils.iscall(x) || return true
    op = SymbolicUtils.operation(x)
    return op !== (+) && op !== (-) && op !== (*) && op !== (/) && op !== (^)
end

function _nonneg_degree(degree)
    degree === nothing && return nothing
    value = SymbolicUtils.unwrap_const(degree)
    value isa Bool && return nothing
    if value isa Integer
        value >= 0 || return nothing
        return value <= typemax(Int) ? Int(value) : value
    elseif value isa Real && isfinite(value) && value >= 0 && isinteger(value)
        return value <= typemax(Int) ? Int(value) :
            (value isa AbstractFloat ? BigInt(value) : Integer(value))
    end
    return nothing
end

function _monomial_simple(
        u,
        x::SymbolicUtils.BasicSymbolic,
        var_memo::IdDict{Any, Bool},
    )
    u isa Number && return 0
    if isdiv(u)
        args = SymbolicUtils.arguments(u)
        return !symbolic_iszero(args[2]) && !_contains_var_memo(args[2], x, var_memo) ?
            _monomial_simple(args[1], x, var_memo) : nothing
    end
    !_contains_var_memo(u, x, var_memo) && return 0
    isequal(u, x) && return 1
    if isprod(u)
        x_factor = nothing
        for factor in SymbolicUtils.arguments(u)
            if _contains_var_memo(factor, x, var_memo)
                x_factor === nothing || return nothing
                x_factor = factor
            elseif isdiv(factor) && symbolic_iszero(SymbolicUtils.arguments(factor)[2])
                return nothing
            end
        end
        return x_factor === nothing ? 0 : _monomial_simple(x_factor, x, var_memo)
    elseif ispow(u)
        args = SymbolicUtils.arguments(u)
        _contains_var_memo(args[2], x, var_memo) && return nothing
        exp_deg = _nonneg_degree(args[2])
        exp_deg === nothing && return nothing
        base_deg = _monomial_simple(args[1], x, var_memo)
        base_deg === nothing && return nothing
        exp_deg == 0 && return 0
        prod_deg = widemul(base_deg, exp_deg)
        return prod_deg <= typemax(Int) ? Int(prod_deg) : prod_deg
    end
    return nothing
end

_monomial(u::Number, x, var_memo::IdDict{Any, Bool}, simple_x::Bool) = 0
function _monomial(
        u::SymbolicUtils.BasicSymbolic,
        x::SymbolicUtils.BasicSymbolic,
        var_memo::IdDict{Any, Bool},
        simple_x::Bool,
    )
    # if u is a constant or a variable, it is a monomial
    !SymbolicUtils.iscall(u) && !eq(u, x) && return 0 # symbolic variables
    # `contains_var` cannot decide dependence on a compound arithmetic form such as x^2
    if simple_x
        return _monomial_simple(u, x, var_memo)
    end
    f(p) = !_contains_var_memo(p, x, var_memo)
    # if u is a call, check if it is a monomial
    degree = (@rule (~!b::f) * x^(~!m::(y -> f(y) && ext_isinteger(y))) => ~m)(u)
    degree !== nothing && return _nonneg_degree(degree)
    degree = (@rule ((~!b::f) * x)^(~!m::(y -> f(y) && ext_isinteger(y))) => ~m)(u)
    degree !== nothing && return _nonneg_degree(degree)
    return nothing
end

# If u is a monomial in x (either b*x^m or (b*x)^m with integer m >= 0), monomial(u,x) returns m; else nothing.
monomial(u::Number, x::Union{SymbolicUtils.BasicSymbolic, Symbolics.Num}) = 0
monomial(u::Symbolics.Num, x::Symbolics.Num) = monomial(SymbolicUtils.unwrap(u), SymbolicUtils.unwrap(x))
function monomial(u::SymbolicUtils.BasicSymbolic, x::SymbolicUtils.BasicSymbolic)
    return _monomial(u, x, IdDict{Any, Bool}(), _is_simple_poly_var(x))
end

_poly_degree(u::Number, x, var_memo::IdDict{Any, Bool}, simple_x::Bool) = 0
function _poly_degree(
        u::SymbolicUtils.BasicSymbolic,
        x::SymbolicUtils.BasicSymbolic,
        var_memo::IdDict{Any, Bool},
        simple_x::Bool,
    )
    if simple_x && isdiv(u)
        args = SymbolicUtils.arguments(u)
        if !symbolic_iszero(args[2]) && !_contains_var_memo(args[2], x, var_memo)
            return _poly_degree(args[1], x, var_memo, simple_x)
        end
        return nothing
    end

    if issum(u)
        max_degree = 0
        for term in SymbolicUtils.arguments(u)
            degree = if simple_x && isdiv(term)
                args = SymbolicUtils.arguments(term)
                !symbolic_iszero(args[2]) && !_contains_var_memo(args[2], x, var_memo) ?
                    _poly_degree(args[1], x, var_memo, simple_x) : nothing
            else
                _monomial(term, x, var_memo, simple_x)
            end
            if degree === nothing
                return nothing
            elseif degree > max_degree
                max_degree = degree
            end
        end
        # no term returned nothing, so it is a polynomial
        return max_degree
    else
        return _monomial(u, x, var_memo, simple_x)
    end
end

# If u is a polynomial in x of degree n >= 0, poly_degree(u,x) returns n, else nothing
poly_degree(u::Number, x::Union{SymbolicUtils.BasicSymbolic, Symbolics.Num}) = 0
poly_degree(u::Symbolics.Num, x::Symbolics.Num) = poly_degree(SymbolicUtils.unwrap(u), SymbolicUtils.unwrap(x))
function poly_degree(u::SymbolicUtils.BasicSymbolic, x::SymbolicUtils.BasicSymbolic)
    var_memo = IdDict{Any, Bool}()
    simple_x = _is_simple_poly_var(x)
    while simple_x && u isa SymbolicUtils.BasicSymbolic && isdiv(u)
        args = SymbolicUtils.arguments(u)
        symbolic_iszero(args[2]) && return nothing
        _contains_var_memo(args[2], x, var_memo) && break
        u = args[1]
    end
    u isa Number && return 0
    return _poly_degree(expand(u), x, var_memo, simple_x)
end

# quadratic(u,x) returns True iff u is a polynomial of degree 2 and not a monomial of the form x^2
function quadratic(u, x)
    return poly_degree(u, x) == 2 && !(monomial(u, x) == 2)
end

# returns True iff u matches patterns of the form a+b x+c x^2 or a+c x^2 where a, b and c are free of x.
function quadratic_without_simplify(u, x)
    f(p) = !contains_var(p, x) # f stands for free of x
    case1 = @rule (~!a::f) + (~!b::f) * x + (~!c::f) * x^2 => 1
    case2 = @rule (~!a::f) + (~!c::f) * x^2 => 1
    (case1(u) !== nothing || case2(u) !== nothing) && return true
    return false
end

# If u is a polynomial in x, Poly[u,x] returns True; else it returns False.
# If u is a polynomial in x of degree n, Poly[u,x,n] returns True; else it returns False.
function poly(u, x)
    x = SymbolicUtils.unwrap(x)
    u = SymbolicUtils.unwrap(u)
    return poly_degree(u, x) !== nothing
end

function poly(u, x, n)
    return poly_degree(u, x) === n
end

function poly_coefficients(p, x)
    deg = poly_degree(p, x)
    deg === nothing && throw("first argument is not a polynomial")
    p = expand(p)
    coeffs = Num[]
    for i in 0:deg
        push!(coeffs, ext_coeff(p, x, i))
    end
    return coeffs
end

# gives the quotient of p / q, treated as polynomials in x, with any remainder dropped
function poly_quotient(p, q, x)
    p = SymbolicUtils.unwrap(p)
    q = SymbolicUtils.unwrap(q)
    x = SymbolicUtils.unwrap(x)

    deg_p = poly_degree(p, x)
    deg_q = poly_degree(q, x)

    (deg_p === nothing || deg_q === nothing) && throw("poly_quotient called with non-polynomials")

    # Guard against division by the zero polynomial
    if eq(expand(q), 0)
        throw("poly_quotient division by zero polynomial")
    end

    # If degree of numerator is smaller, quotient is zero
    if deg_p < deg_q
        return 0
    end

    # find coefficients
    p_coeffs = poly_coefficients(p, x)
    q_coeffs = poly_coefficients(q, x)

    if all(eq(c, 0) for c in q_coeffs)
        throw("poly_quotient division by zero polynomial")
    end

    # Perform long division on coefficient arrays (ascending powers)
    # r_coeffs will be destructively updated to track the remainder during division
    r_coeffs = copy(p_coeffs)
    quotient_len = deg_p - deg_q + 1
    quotient_coeffs = [zero(first(p_coeffs)) for _ in 1:quotient_len]

    q_lead = q_coeffs[deg_q + 1]
    eq(q_lead, 0) && throw("poly_quotient invalid divisor leading coefficient is zero")

    # Work from highest degree down to 0
    for k in reverse(0:(deg_p - deg_q))
        # current leading term in remainder corresponding to x^(deg_q + k)
        rc = r_coeffs[deg_q + k + 1]
        # If rc is zero, this step contributes nothing
        if !eq(rc, 0)
            t = rc / q_lead
            quotient_coeffs[k + 1] = t
            # Subtract t * x^k * q(x) from remainder
            for i in 0:deg_q
                r_coeffs[i + k + 1] = simplify(r_coeffs[i + k + 1] - t * q_coeffs[i + 1])
            end
        end
    end

    # Build quotient polynomial expression from coefficients
    quotient = zero(p)
    for i in 0:(quotient_len - 1)
        c = quotient_coeffs[i + 1]
        # Drop symbolic zeros
        if !eq(c, 0)
            quotient += c * x^i
        end
    end
    return simplify(quotient)
end

# gives the remainder of p and q, treated as polynomials in x
function poly_remainder(p, q, x)
    p = SymbolicUtils.unwrap(p)
    q = SymbolicUtils.unwrap(q)
    x = SymbolicUtils.unwrap(x)

    deg_p = poly_degree(p, x)
    deg_q = poly_degree(q, x)

    (deg_p === nothing || deg_q === nothing) && throw("poly_reminder called with non-polynomials")

    # Guard against division by the zero polynomial
    if eq(expand(q), 0)
        throw("poly_remainder division by zero polynomial")
    end

    # If degree of numerator is smaller, remainder is p itself
    if deg_p < deg_q
        return p
    end

    # find coefficients
    p_coeffs = poly_coefficients(p, x)
    q_coeffs = poly_coefficients(q, x)

    if all(eq(c, 0) for c in q_coeffs)
        throw("poly_remainder division by zero polynomial")
    end

    # Long division to compute remainder
    r_coeffs = copy(p_coeffs)
    q_lead = q_coeffs[deg_q + 1]
    eq(q_lead, 0) && throw("poly_remainder invalid divisor leading coefficient is zero")

    for k in reverse(0:(deg_p - deg_q))
        rc = r_coeffs[deg_q + k + 1]
        if !eq(rc, 0)
            t = rc / q_lead
            for i in 0:deg_q
                r_coeffs[i + k + 1] = simplify(r_coeffs[i + k + 1] - t * q_coeffs[i + 1])
            end
        end
    end

    # Build remainder polynomial expression from r_coeffs (degree < deg_q)
    remainder = zero(p)
    # Degree of remainder is at most deg_q-1; but symbolic cancellation may lower it further
    max_i = min(length(r_coeffs), deg_q)
    for i in 0:(max_i - 1)
        c = r_coeffs[i + 1]
        if !eq(c, 0)
            remainder += c * x^i
        end
    end
    return simplify(remainder)
end

# If u and v are polynomials in x, PolynomialDivide[u,v,x] returns the polynomial quotient of u and v plus the polynomial remainder divided by v.
function polynomial_divide(u, v, x)
    u = SymbolicUtils.unwrap(u)
    v = SymbolicUtils.unwrap(v)
    x = SymbolicUtils.unwrap(x)

    deg_u = poly_degree(u, x)
    deg_v = poly_degree(v, x)

    (deg_u === nothing || deg_v === nothing) && throw("polynomial_divide called with non-polynomials")

    quotient = poly_quotient(u, v, x)
    remainder = poly_remainder(u, v, x)

    return quotient + remainder / v
end

# gives the maximum power with which form appears in the expanded form of expr.
# TODO for now works only with polynomials
function exponent_of(expr, form)
    res = poly_degree(expr, form)

    if res === nothing
        throw("exponent_of is implemented only for polynomials in form")
    end
    return res
end

function perfect_square(expr)
    expr = SymbolicUtils.unwrap(expr)
    !s(expr) && return sqrt(expr) == floor(sqrt(expr))
    !iscall(expr) && return false
    (operation(expr) === ^) && iseven(arguments(expr)[2]) && return true
    return false
end

# puts terms in a sum over a common denominator, and cancels factors in the result
# together(a/b + c/d) = (a*d + b*c) / (b*d)
function together(expr)
    expr = SymbolicUtils.unwrap(expr)
    if !SymbolicUtils.iscall(expr) || SymbolicUtils.operation(expr) !== +
        return expr
    end

    # Get the common denominator
    terms = SymbolicUtils.arguments(expr)
    denominators = [ext_den(term) for term in terms]
    common_denominator = reduce(*, denominators)

    # Combine the numerators
    numerators = [ext_num(term) * (common_denominator // ext_den(term)) for term in terms]

    return Symbolics.simplify(sum(numerators) // common_denominator)
end


# LinearPairQ[u,v,x] returns True iff u and v are linear not equal x but u/v is a constant wrt x.
function linear_pair(u, v, x)
    return linear(u, x) && linear(v, x) &&
        !eq(u, x) && !eq(v, x) &&
        eq(ext_coeff(u, x) * ext_coeff(v, 1) - ext_coeff(u, 1) * ext_coeff(v, x), 0)
end

# returns true if u is a algebraic function of x
function algebraic_function(u, x)
    !iscall(u) && return true
    o = operation(u)
    ar = arguments(u)
    o in [*, +, /] && return all(algebraic_function(a, x) for a in ar)
    (o === ^) && return algebraic_function(ar[1], x) && isrational(ar[2]) # an alternative can be !contains_var(ar[2],x) instead of isrational(ar[2])
    (o === sqrt) && return algebraic_function(arguments(u)[1], x)
    return false
end

function algebraic_function(u::Num, x::Num)
    u = SymbolicUtils.unwrap(u)
    x = SymbolicUtils.unwrap(x)
    return algebraic_function(u, x)
end

# returns true if u is a rational function of x
function rational_function(u, x)
    !iscall(u) && return true
    o = operation(u)
    ar = arguments(u)
    o in [+, *, /] && return all(rational_function(a, x) for a in ar)
    (o === ^) && return ext_isinteger(ar[2]) && rational_function(ar[1], x)
    # non integrer powers make it a non rational function
    return false
end

function rational_function(u::Num, x::Num)
    u = SymbolicUtils.unwrap(u)
    x = SymbolicUtils.unwrap(x)
    return rational_function(u, x)
end

# FunctionOfExponentialQ[u,x] returns True iff u is a function of F^v where F is a constant and v is linear in x, and such an exponential explicitly occurs in u
function function_of_exponential(u, x)
    !iscall(u) && return false
    o = operation(u)
    ar = arguments(u)
    (o === exp) && return linear(ar[1], x)
    (o === ^) && return isa(ar[1], Number) && linear(ar[2], x)
    (o in [+, *, /]) && return any(function_of_exponential(a, x) for a in ar)
    return false
end
function_of_exponential(u::Num, x::Num) = function_of_exponential(SymbolicUtils.unwrap(u), SymbolicUtils.unwrap(x))

# returns the product of the factors of u free of x
function free_factors(u, x)
    u = SymbolicUtils.unwrap(u)
    x = SymbolicUtils.unwrap(x)
    isprod(u) && return prod(contains_var(f, x) ? 1 : f for f in arguments(u))
    return contains_var(u, x) ? 1 : u
end

# returns the product of the factors of u not free of x
function nonfree_factors(u, x)
    u = SymbolicUtils.unwrap(u)
    x = SymbolicUtils.unwrap(x)
    isprod(u) && return prod(contains_var(f, x) ? f : 1 for f in arguments(u))
    return contains_var(u, x) ? 1 : u
end
# returns the product of the addends of u free of x
function free_addednds(u, x)
    u = SymbolicUtils.unwrap(u)
    x = SymbolicUtils.unwrap(x)
    issum(u) && return sum(contains_var(a, x) ? 0 : a for a in arguments(u))
    return contains_var(u, x) ? 1 : u
end

# returns the product of the addends of u not free of x
function nonfree_addends(u, x)
    u = SymbolicUtils.unwrap(u)
    x = SymbolicUtils.unwrap(x)
    issum(u) && return prod(contains_var(a, x) ? a : 0 for a in arguments(u))
    return contains_var(u, x) ? 1 : u
end

# TODO are all this unwrap needed?

const QuadraticExactReal = Union{Integer, Rational, Float16, Float32, Float64, BigFloat}

function unwrap_quadratic_irrational(v)
    v = unwrap_const(v)
    if iscall(v) && operation(v) === identity && length(arguments(v)) == 1
        inner = unwrap_const(only(arguments(v)))
        (inner === π || inner === ℯ) && return inner
    end
    return v
end

quadratic_exact_ball(R, v) = R(v)
quadratic_exact_ball(R, v::Union{Float16, Float32}) = R(Float64(v))
quadratic_irrational_ball(R, b) = b === π ? Nemo.const_pi(R) : Nemo.const_e(R)

function quadratic_exact_ball(R, v::Tuple)
    coefficient, factors = v[1], v[2]
    return prod(b -> quadratic_irrational_ball(R, b), factors; init = R(Nemo.QQ(coefficient)))
end

function rounded_quadratic_op_type(op, T1, T2)
    T = promote_type(T1, T2)
    (T <: Irrational || T1 <: Irrational && T2 <: Irrational) && return Float64
    op === (/) && T <: Integer && return float(T)
    return T
end

function rounded_quadratic_source_type(v)
    v = unwrap_named_constant(v)
    (v === π || v === ℯ) && return typeof(v)
    if iscall(v) && operation(v) === *
        args = arguments(v)
        isempty(args) && return Int
        T = rounded_quadratic_source_type(args[1])
        isnothing(T) && return nothing
        for arg in @view args[2:end]
            Ti = rounded_quadratic_source_type(arg)
            isnothing(Ti) && return nothing
            T = rounded_quadratic_op_type(*, T, Ti)
        end
        return T
    end
    if iscall(v) && operation(v) === /
        args = arguments(v)
        length(args) == 2 || return nothing
        Tn = rounded_quadratic_source_type(args[1])
        Td = rounded_quadratic_source_type(args[2])
        (isnothing(Tn) || isnothing(Td)) && return nothing
        return rounded_quadratic_op_type(/, Tn, Td)
    end
    v isa Union{Integer, Rational, AbstractFloat} && isfinite(v) && return typeof(v)
    return nothing
end

function rounded_quadratic_coefficient(v)
    v = unwrap_named_constant(v)
    v isa QuadraticExactReal && return isfinite(v) ? v : nothing
    monomial = rational_monomial(v)
    isnothing(monomial) && return nothing
    source_type = rounded_quadratic_source_type(v)
    isnothing(source_type) && return nothing
    coefficient, factors = monomial
    if iszero(coefficient)
        return source_type <: QuadraticExactReal ? zero(source_type) : 0
    end
    return (coefficient, isempty(factors) ? () : factors, Val(source_type))
end

rounded_quadratic_coefficient_type(v) = typeof(v)
rounded_quadratic_coefficient_type(::Tuple{Any, Any, Val{T}}) where {T} = T
rounded_quadratic_coefficient_type(::Tuple) = Float64

rounded_quadratic_value_type(x::QuadraticExactReal) = float(typeof(x))
rounded_quadratic_value_type(x) = typeof(float(x))

function rounded_quadratic_result_type(a, c, d, e, x)
    return promote_type(
        rounded_quadratic_value_type(x), typeof(a), typeof(c),
        rounded_quadratic_coefficient_type(d), rounded_quadratic_coefficient_type(e)
    )
end

function trinomial_log_primitive(a, b, c, d, e, x)
    A, B, C, E = unwrap_const(a), unwrap_quadratic_irrational(b), unwrap_const(c), unwrap_const(e)
    if (B === π || B === ℯ) &&
            all(v -> v isa QuadraticExactReal && isfinite(v), (A, C, E)) && C < 0
        R = Nemo.ArbField(256; cached = false)
        if quadratic_irrational_ball(R, B)^2 < 4 * quadratic_exact_ball(R, A) * quadratic_exact_ball(R, C)
            return log_negative_quadratic(A, B, C, E, x)
        end
    end
    q = a + b * x + c * x^2
    negate = !any(contains_named_constant, (a, b, c)) && negative_definite_quadratic(a, b, c)
    return d * log(negate ? -q : q) ⨸ b
end

function trinomial_log_fallback(a, b, c, d, e, x)
    A, B, C = unwrap_const(a), unwrap_quadratic_irrational(b), unwrap_const(c)
    D, E = map(rounded_quadratic_coefficient, (d, e))
    if (B === π || B === ℯ) &&
            all(v -> v isa QuadraticExactReal && isfinite(v), (A, C)) && C < 0 &&
            !isnothing(D) && !isnothing(E)
        R = Nemo.ArbField(256; cached = false)
        if quadratic_irrational_ball(R, B)^2 < 4 * quadratic_exact_ball(R, A) * quadratic_exact_ball(R, C)
            if all(v -> isbitstype(rounded_quadratic_coefficient_type(v)), (A, C, D, E))
                prepared = prepare_rounded_quadratic(A, B, C, D, E)
                isnothing(prepared) || return rounded_quadratic_prepared(A, B, C, D, E, x, prepared)
            end
            return rounded_quadratic_primitive(A, B, C, D, E, x)
        end
    end
    return d * log(a + b * x + c * x^2) ⨸ b
end

function prepare_rounded_quadratic(a, b, c, d, e)
    p = 256
    for _ in 1:8
        R = Nemo.ArbField(p; cached = false)
        A, B, C, D, E = quadratic_exact_ball(R, a), quadratic_irrational_ball(R, b),
            quadratic_exact_ball(R, c), quadratic_exact_ball(R, d), quadratic_exact_ball(R, e)
        discriminant = 4A * C - B^2
        if discriminant > 0
            center = -B / (2C)
            anchor = Float64(center)
            isfinite(anchor) || return nothing
            offset = center - quadratic_exact_ball(R, anchor)
            height = A - B^2 / (4C)
            scale = E / (2C)
            residual = D - scale * B
            root = sqrt(discriminant)
            values = (offset, height, C, scale, residual, root, E)
            if all(v -> isfinite(v) && Nemo.accuracy_bits(v) >= 85, values)
                rounded = map(Float64, values)
                if all(isfinite, rounded) && all(i -> iszero(values[i]) || !iszero(rounded[i]), eachindex(values)) &&
                        rounded[2] < 0 && rounded[3] < 0 && rounded[6] > 0
                    return (anchor, rounded...)
                end
                return nothing
            end
        end
        p *= 2
    end
    return nothing
end

function rounded_quadratic_value(a, b, c, d, e, x)
    q = (c * x + b) * x + a
    scale = e / (2 * c)
    residual = d - scale * b
    root = sqrt(4 * a * c - b^2)
    return scale * log(-q) + residual * (2 / root) * atan((2 * c * x + b) / root)
end

function evaluate_rounded_quadratic(order, a, b, c, d, e, x::Union{QuadraticExactReal, Complex{<:QuadraticExactReal}})
    isfinite(x) || return rounded_quadratic_generic(order, a, b, c, d, e, x)
    if order > 0 && x isa Complex && iszero(imag(x))
        return complex(evaluate_rounded_quadratic(order, a, b, c, d, e, real(x)))
    end
    T = rounded_quadratic_result_type(a, c, d, e, real(x))
    exact_numerator = x isa Real && order > 0 && d isa QuadraticExactReal && e isa QuadraticExactReal ?
        Rational{BigInt}(d) + Rational{BigInt}(e) * Rational{BigInt}(x) : nothing
    order == 1 && !isnothing(exact_numerator) && iszero(exact_numerator) && return zero(T)
    target = precision(T)
    p = target + 32
    for _ in 1:8
        R = Nemo.ArbField(p; cached = false)
        point = if x isa Complex
            C = Nemo.AcbField(p; cached = false)
            C(quadratic_exact_ball(R, real(x)), quadratic_exact_ball(R, imag(x)))
        else
            quadratic_exact_ball(R, x)
        end
        value = rounded_quadratic_order_value(
            order, quadratic_exact_ball(R, a), quadratic_irrational_ball(R, b),
            quadratic_exact_ball(R, c), quadratic_exact_ball(R, d),
            quadratic_exact_ball(R, e), point,
            isnothing(exact_numerator) ? nothing : quadratic_exact_ball(R, exact_numerator)
        )
        parts = value isa Nemo.AcbFieldElem ? (real(value), imag(value)) : (value,)
        if all(v -> quadratic_ball_accurate(v, T, target), parts)
            rounded = map(v -> T === BigFloat ? BigFloat(v) : T(Float64(v)), parts)
            return x isa Complex ? complex(rounded...) : only(rounded)
        end
        p *= 2
    end
    error("rounded quadratic evaluation did not converge")
end

function quadratic_ball_accurate(v, T, target)
    isfinite(v) || return false
    Nemo.accuracy_bits(v) >= target + 16 && return true
    iszero(v) && return true
    T === BigFloat && return false
    return iszero(T(BigFloat(v, RoundDown))) && iszero(T(BigFloat(v, RoundUp)))
end

function rounded_quadratic_order_value(order, a, b, c, d, e, x, numerator = nothing)
    order == 0 && return rounded_quadratic_value(a, b, c, d, e, x)
    q = (c * x + b) * x + a
    ratio = (b + 2 * c * x) / q
    slope = (isnothing(numerator) ? d + e * x : numerator) / q
    order == 1 && return slope
    previous, current = slope, e / q - ratio * slope
    c_over_q = c / q
    for n in 3:order
        previous, current = current, -(n - 1) * (ratio * current + (n - 2) * c_over_q * previous)
    end
    return current
end

function rounded_quadratic_log_value(shifted, coefficient, height, q)
    isfinite(q) && return log(-q)
    root_coefficient = sqrt(-coefficient)
    magnitude = abs(shifted)
    height_ratio = (sqrt(-height) / magnitude) / root_coefficient
    return 2 * (log(magnitude) + log(root_coefficient)) + log1p(height_ratio * height_ratio)
end

function rounded_quadratic_generic(order, a, b, c, d, e, x)
    T = rounded_quadratic_result_type(a, c, d, e, x)
    W = promote_type(T, Float64)
    target = max(precision(BigFloat), (v isa BigFloat ? precision(v) : 0 for v in (a, c, d, e))...)
    p = max(256, target + 32)
    coefficients = nothing
    for _ in 1:8
        R = Nemo.ArbField(p; cached = false)
        A, B, C, D, E = quadratic_exact_ball(R, a), quadratic_irrational_ball(R, b),
            quadratic_exact_ball(R, c), quadratic_exact_ball(R, d), quadratic_exact_ball(R, e)
        scale = E / (2C)
        residual = D - scale * B
        discriminant = 4A * C - B^2
        if discriminant > 0
            root = sqrt(discriminant)
            center = -B / (2C)
            anchor = Float64(center)
            isfinite(anchor) || (anchor = BigFloat(center))
            offset = center - quadratic_exact_ball(R, anchor)
            height = A - B^2 / (4C)
            values = (A, B, C, D, E, scale, residual, root, offset, height)
            if all(v -> isfinite(v) && Nemo.accuracy_bits(v) >= target + 16, values)
                coefficients = (W(anchor), map(v -> W(BigFloat(v)), values)...)
                break
            end
        end
        p *= 2
    end
    isnothing(coefficients) && error("rounded quadratic coefficients did not converge")
    anchor, A, B, C, D, E, scale, residual, root, offset, height = coefficients
    order != 0 && return convert(T, rounded_quadratic_order_value(order, A, B, C, D, E, x))
    shifted = (x - anchor) - offset
    scaled = sqrt(-C) * shifted
    q = height - scaled * scaled
    log_value = rounded_quadratic_log_value(shifted, C, height, q)
    return convert(T, scale * log_value + residual * (2 / root) * atan((C * shifted) * 2 / root))
end

rounded_quadratic_prepared(a, b, c, d, e, x, prepared) =
    rounded_quadratic_prepared_value(a, b, c, d, e, x, prepared)

function rounded_quadratic_prepared_value(a, b, c, d, e, x::Union{QuadraticExactReal, Complex{<:QuadraticExactReal}}, prepared)
    return evaluate_rounded_quadratic(0, a, b, c, d, e, x)
end

function rounded_quadratic_prepared_value(a, b, c, d, e, x, prepared)
    T = rounded_quadratic_result_type(a, c, d, e, x)
    isbitstype(T) || return rounded_quadratic_generic(0, a, b, c, d, e, x)
    anchor, offset, height, coefficient, scale, residual, root, _ = prepared
    shifted = ((x + 0.0) - anchor) - offset
    scaled = sqrt(-coefficient) * shifted
    q = height - scaled * scaled
    log_value = rounded_quadratic_log_value(shifted, coefficient, height, q)
    return convert(T, scale * log_value + residual * (2 / root) * atan((coefficient * shifted) * 2 / root))
end

rounded_quadratic_prepared_derivative(a, b, c, d, e, x, prepared, order) =
    rounded_quadratic_prepared_derivative_value(a, b, c, d, e, x, prepared, order)

function rounded_quadratic_prepared_derivative_value(a, b, c, d, e, x::Union{QuadraticExactReal, Complex{<:QuadraticExactReal}}, prepared, order)
    return evaluate_rounded_quadratic(order, a, b, c, d, e, x)
end

function rounded_quadratic_prepared_derivative_value(a, b, c, d, e, x, prepared, order)
    T = rounded_quadratic_result_type(a, c, d, e, x)
    isbitstype(T) || return rounded_quadratic_generic(order, a, b, c, d, e, x)
    anchor, offset, height, coefficient, _, residual, _, linear = prepared
    shifted = ((x + 0.0) - anchor) - offset
    scaled = sqrt(-coefficient) * shifted
    q = height - scaled * scaled
    numerator = muladd(linear, shifted, residual)
    slope = if isfinite(q) && abs(q) < 1.0e140
        numerator / q
    else
        root_q = if isfinite(q)
            sqrt(-q)
        else
            magnitude = abs(scaled)
            relative_height = sqrt(-height) / magnitude
            magnitude * sqrt(1 + relative_height * relative_height)
        end
        fourth_root = sqrt(root_q)
        -((((numerator / fourth_root) / fourth_root) / fourth_root) / fourth_root)
    end
    order == 1 && return convert(T, slope)
    ratio, slope, c_over_q, e_over_q = if isfinite(q)
        (((coefficient * shifted) * 2) / q, slope, coefficient / q, linear / q)
    else
        magnitude = abs(shifted)
        denominator = coefficient + (height / magnitude) / magnitude
        (
            ((coefficient * (shifted / magnitude)) * 2 / magnitude) / denominator,
            ((residual / magnitude + linear * (shifted / magnitude)) / magnitude) / denominator,
            ((coefficient / magnitude) / magnitude) / denominator,
            ((linear / magnitude) / magnitude) / denominator,
        )
    end
    previous, current = slope, e_over_q - ratio * slope
    for n in 3:order
        previous, current = current, -(n - 1) * (ratio * current + (n - 2) * c_over_q * previous)
    end
    return convert(T, current)
end

evaluate_rounded_quadratic(order, a, b, c, d, e, x) = rounded_quadratic_generic(order, a, b, c, d, e, x)
rounded_quadratic_primitive(a, b, c, d, e, x) = evaluate_rounded_quadratic(0, a, b, c, d, e, x)
rounded_quadratic_derivative(a, b, c, d, e, x, order) = evaluate_rounded_quadratic(order, a, b, c, d, e, x)
@register_symbolic rounded_quadratic_primitive(a, b, c, d::Union{Real, Tuple}, e::Union{Real, Tuple}, x)
@register_symbolic rounded_quadratic_prepared(a, b, c, d::Union{Real, Tuple}, e::Union{Real, Tuple}, x, prepared::Tuple)
@register_symbolic rounded_quadratic_derivative(a, b, c, d::Union{Real, Tuple}, e::Union{Real, Tuple}, x, order)
@register_symbolic rounded_quadratic_prepared_derivative(a, b, c, d::Union{Real, Tuple}, e::Union{Real, Tuple}, x, prepared::Tuple, order)
Symbolics.@register_derivative rounded_quadratic_primitive(a, b, c, d, e, x) 6 rounded_quadratic_derivative(a, b, c, d, e, x, 1)
Symbolics.@register_derivative rounded_quadratic_prepared(a, b, c, d, e, x, prepared) 6 rounded_quadratic_prepared_derivative(a, b, c, d, e, x, prepared, 1)
Symbolics.@register_derivative rounded_quadratic_derivative(a, b, c, d, e, x, order) 6 rounded_quadratic_derivative(a, b, c, d, e, x, order + 1)
Symbolics.@register_derivative rounded_quadratic_prepared_derivative(a, b, c, d, e, x, prepared, order) 6 rounded_quadratic_prepared_derivative(a, b, c, d, e, x, prepared, order + 1)

function quadratic_log_value(order, a, b, c, e, x)
    s = (c * x + b) * x
    q = a + s
    scale = e / (2 * c)
    if order == 0
        value = !(q isa Union{Complex, Nemo.AcbFieldElem}) && -3 // 2 < q < -1 // 2 ?
            log1p(-(a + 1 + s)) : log(-q)
        return scale * value
    end
    ratio = (b + 2 * c * x) / q
    slope = scale * ratio
    order == 1 && return slope
    previous, current = slope, e / q - ratio * slope
    c_over_q = c / q
    # Differentiate q * F′ = scale * q′ and use q″ = 2c.
    for n in 3:order
        previous, current = current, -(n - 1) * (ratio * current + (n - 2) * c_over_q * previous)
    end
    return current
end

widen_quadratic_log_coefficients(a, c, e, use_bigfloat) =
    use_bigfloat ? (big(a), big(c), big(e)) : (a, c, e)

function evaluate_quadratic_log(order, a, b, c, e, x::Union{QuadraticExactReal, Complex{<:QuadraticExactReal}}, use_bigfloat)
    if !isfinite(x)
        a, c, e = widen_quadratic_log_coefficients(a, c, e, use_bigfloat)
        return quadratic_log_value(order, a, b, c, e, x)
    end
    T = use_bigfloat ? BigFloat : promote_type(float(typeof(real(x))), typeof(a), typeof(c), typeof(e))
    target = precision(T)
    p = target + 32
    while true
        R = Nemo.ArbField(p; cached = false)
        point = if x isa Complex
            C = Nemo.AcbField(p; cached = false)
            C(quadratic_exact_ball(R, real(x)), quadratic_exact_ball(R, imag(x)))
        else
            quadratic_exact_ball(R, x)
        end
        value = quadratic_log_value(
            order,
            quadratic_exact_ball(R, a), quadratic_irrational_ball(R, b),
            quadratic_exact_ball(R, c), quadratic_exact_ball(R, e), point
        )
        parts = value isa Nemo.AcbFieldElem ? (real(value), imag(value)) : (value,)
        if all(v -> isfinite(v) && Nemo.accuracy_bits(v) >= target + 16, parts)
            rounded = map(v -> T === BigFloat ? BigFloat(v) : T(Float64(v)), parts)
            return x isa Complex ? complex(rounded...) : only(rounded)
        end
        p *= 2
    end
    return
end

function evaluate_quadratic_log(order, a, b, c, e, x, use_bigfloat)
    a, c, e = widen_quadratic_log_coefficients(a, c, e, use_bigfloat)
    return quadratic_log_value(order, a, b, c, e, x)
end

log_negative_quadratic(a, b, c, e, x, use_bigfloat::Bool = false) = evaluate_quadratic_log(0, a, b, c, e, x, use_bigfloat)
quadratic_log_derivative(a, b, c, e, x, order, use_bigfloat::Bool) = evaluate_quadratic_log(order, a, b, c, e, x, use_bigfloat)
@register_symbolic log_negative_quadratic(a, b, c, e, x, use_bigfloat::Bool)
@register_symbolic quadratic_log_derivative(a, b, c, e, x, order, use_bigfloat::Bool)
Symbolics.@register_derivative log_negative_quadratic(a, b, c, e, x, use_bigfloat) 5 quadratic_log_derivative(a, b, c, e, x, 1, use_bigfloat)
Symbolics.@register_derivative quadratic_log_derivative(a, b, c, e, x, order, use_bigfloat) 5 begin
    quadratic_log_derivative(a, b, c, e, x, order + 1, use_bigfloat)
end
