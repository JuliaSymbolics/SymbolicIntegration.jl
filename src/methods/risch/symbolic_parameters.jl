const PARAMETERIZED_RISCH_FUNCTIONS = (exp, tan)

# Keeps the written numerators, divisors and pole arguments unevaluated so
# narrow floating-point calls can avoid intermediate overflow and cancellation.
struct ScaledPoleLogs{S, L} <: Function
    variables::Vector{S}
    n1::Any
    d1::Any
    u1::Any
    n2::Any
    d2::Any
    u2::Any
end

SymbolicUtils.promote_symtype(::ScaledPoleLogs, Ts...) = Real
SymbolicUtils.promote_shape(::ScaledPoleLogs, ::SymbolicUtils.ShapeT...) = SymbolicUtils.ShapeVecT()
function Base.show(io::IO, p::ScaledPoleLogs)
    return print(io, "ScaledPoleLogs(", p.n1, ", ", p.d1, ", ", p.u1, ", ", p.n2, ", ", p.d2, ", ", p.u2, ")")
end

function Base.isequal(a::ScaledPoleLogs, b::ScaledPoleLogs)
    return length(a.variables) == length(b.variables) &&
        all(pair -> isequal(pair[1], pair[2]), zip(a.variables, b.variables)) &&
        isequal(a.n1, b.n1) && isequal(a.d1, b.d1) && isequal(a.u1, b.u1) &&
        isequal(a.n2, b.n2) && isequal(a.d2, b.d2) && isequal(a.u2, b.u2)
end
Base.:(==)(a::ScaledPoleLogs, b::ScaledPoleLogs) = isequal(a, b)

function Base.hash(a::ScaledPoleLogs, h::UInt)
    h = hash(:ScaledPoleLogs, h)
    for v in a.variables
        h = hash(v, h)
    end
    return hash((a.n1, a.d1, a.u1, a.n2, a.d2, a.u2), h)
end

is_symbolic_pole_arg(a) = a isa Union{Num, SymbolicUtils.BasicSymbolic}

const POLE_BIT_INTEGER = Union{
    Bool, Int8, Int16, Int32, Int64, Int128, UInt8, UInt16, UInt32, UInt64, UInt128,
}

inexact_scalar_type(::Type{<:Union{POLE_BIT_INTEGER, Rational{<:POLE_BIT_INTEGER}}}) = Union{}
inexact_scalar_type(::Type{BigInt}) = BigFloat
inexact_scalar_type(::Type{Rational{BigInt}}) = BigFloat
inexact_scalar_type(::Type{<:AbstractIrrational}) = Float64
inexact_scalar_type(::Type{T}) where {T <: AbstractFloat} = T
function inexact_scalar_type(::Type{Complex{T}}) where {T}
    R = inexact_scalar_type(T)
    return Complex{R === Union{} ? Float64 : R}
end
inexact_scalar_type(::Type{T}) where {T} = T

pole_result_type(::Type{L}) where {L} = L === Union{} ? Float64 : L
function pole_result_type(::Type{L}, ::Type{A}, rest::Type...) where {L, A}
    return pole_result_type(promote_type(L, inexact_scalar_type(A)), rest...)
end

function literal_float_type(expr)
    expr = unwrap_const(expr)
    if iscall(expr)
        T = Union{}
        for a in arguments(expr)
            T = promote_type(T, literal_float_type(a))
        end
        return T
    elseif SymbolicUtils.issym(expr) || expr isa Integer || expr isa Rational
        return Union{}
    elseif expr isa Number
        return inexact_scalar_type(typeof(expr))
    end
    return Union{}
end

to_qq(v::Integer) = Nemo.QQ(v)
to_qq(v::Rational) = Nemo.QQ(numerator(v), denominator(v))
function to_qq(v::Union{Float16, Float32, Float64})
    isfinite(v) || return nothing
    r = Rational{BigInt}(v)
    return Nemo.QQ(numerator(r), denominator(r))
end
to_qq(::Any) = nothing

function eval_qq_expr(expr, vars, vals)
    expr = unwrap_const(expr)
    if SymbolicUtils.issym(expr)
        idx = findfirst(isequal(expr), vars)
        idx === nothing && return nothing
        return vals[idx]
    end
    iscall(expr) || return to_qq(expr)
    op, as = operation(expr), arguments(expr)
    if op === (^)
        length(as) == 2 || return nothing
        base = eval_qq_expr(as[1], vars, vals)
        n = unwrap_const(as[2])
        (base === nothing || !(n isa Integer)) && return nothing
        n == 0 && return one(Nemo.QQ)
        n < 0 && iszero(base) && return nothing
        return base^Int(n)
    elseif op === (+)
        acc = zero(Nemo.QQ)
        for a in as
            v = eval_qq_expr(a, vars, vals)
            v === nothing && return nothing
            acc += v
        end
        return acc
    elseif op === (-)
        length(as) == 1 && (v = eval_qq_expr(as[1], vars, vals); return v === nothing ? nothing : -v)
        length(as) == 2 || return nothing
        v1 = eval_qq_expr(as[1], vars, vals)
        v2 = eval_qq_expr(as[2], vars, vals)
        return (v1 === nothing || v2 === nothing) ? nothing : v1 - v2
    elseif op === (*)
        acc = one(Nemo.QQ)
        for a in as
            v = eval_qq_expr(a, vars, vals)
            v === nothing && return nothing
            acc *= v
        end
        return acc
    elseif op === (/)
        length(as) == 2 || return nothing
        num = eval_qq_expr(as[1], vars, vals)
        den = eval_qq_expr(as[2], vars, vals)
        (num === nothing || den === nothing || iszero(den)) && return nothing
        return num / den
    end
    return nothing
end

function exact_iroot(n::BigInt, k::Int)
    k == 1 && return n
    lo = BigInt(1) << max(0, (ndigits(n; base = 2) - 1) ÷ k)
    hi = BigInt(1) << cld(ndigits(n; base = 2), k)
    while lo <= hi
        mid = (lo + hi) >> 1
        p = mid^k
        if p == n
            return mid
        elseif p < n
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return nothing
end

function same_rational_power(x::BigInt, e1::BigInt, y::BigInt, e2::BigInt)
    if isone(x) || isone(y)
        return isone(x) && isone(y)
    end
    e2 <= ndigits(x; base = 2) - 1 || return false
    e1 <= ndigits(y; base = 2) - 1 || return false
    g = exact_iroot(x, Int(e2))
    return g !== nothing && g^Int(e1) == y
end

function is_exact_zero_pole_logs(r1, v1, r2, v2)
    iszero(r1) && return iszero(r2) || isone(v2)
    iszero(r2) && return isone(v1)
    isone(v1) && return isone(v2)
    isone(v2) && return false
    q = r1 / (-r2)
    a1, b1 = BigInt(numerator(v1)), BigInt(denominator(v1))
    a2, b2 = BigInt(numerator(v2)), BigInt(denominator(v2))
    if q < 0
        a2, b2 = b2, a2
        q = -q
    end
    e1, e2 = BigInt(numerator(q)), BigInt(denominator(q))
    return same_rational_power(a1, e1, a2, e2) && same_rational_power(b1, e1, b2, e2)
end

function pole_limit_term(n, d, u)
    if iszero(d)
        iszero(n) && return NaN
        iszero(u) && return -Float64(sign(n)) * Inf
        isone(abs(u)) && return NaN
        return Float64(sign(n)) * (abs(u) > 1 ? Inf : -Inf)
    elseif iszero(u)
        iszero(n) && return NaN
        return -Float64(sign(n) * sign(d)) * Inf
    end
    return 0.0
end

function eval_exact_pole_logs(::Type{T}, n1, d1, u1, n2, d2, u2) where {T <: Union{Float16, Float32}}
    if iszero(d1) || iszero(d2) || iszero(u1) || iszero(u2)
        return T(pole_limit_term(n1, d1, u1) + pole_limit_term(n2, d2, u2))
    end
    r1, r2 = n1 / d1, n2 / d2
    v1, v2 = abs(u1), abs(u2)
    is_exact_zero_pole_logs(r1, v1, r2, v2) && return zero(T)
    bits = precision(T)
    work_bits = max(64, bits + 48)
    limit = 65536
    max_bound = 2.0 * Float64(floatmax(T))
    min_bound = Float64(nextfloat(zero(T))) / 4.0
    while true
        field = Nemo.ArbField(work_bits)
        val = if r1 == -r2
            q = v1 / v2
            delta = q - 1
            field(r1) * (abs(delta) <= 1 // 4 ? log1p(field(delta)) : log(field(q)))
        elseif r1 == r2
            q = v1 * v2
            delta = q - 1
            field(r1) * (abs(delta) <= 1 // 4 ? log1p(field(delta)) : log(field(q)))
        else
            field(r1) * log(field(v1)) + field(r2) * log(field(v2))
        end
        if isfinite(val)
            if abs(val) > field(max_bound)
                return Nemo.is_positive(val) ? T(Inf) : T(-Inf)
            elseif abs(val) < field(min_bound)
                return zero(T)
            elseif Nemo.accuracy_bits(val) >= bits + 16
                return T(Float64(val))
            end
        end
        work_bits >= limit && return T(Float64(val))
        work_bits = min(2 * work_bits, limit)
    end
    return
end

function eval_pole_generic_expr(expr, vars, vals, ::Type{T}) where {T}
    expr = unwrap_const(expr)
    if SymbolicUtils.issym(expr)
        idx = findfirst(isequal(expr), vars)
        return vals[idx]
    end
    if !iscall(expr)
        if expr isa Union{BigInt, Rational{BigInt}} && isconcretetype(T) && !(real(T) <: BigFloat)
            return convert(T, expr)
        end
        return expr
    end
    op, as = operation(expr), arguments(expr)
    if op === (^)
        base = eval_pole_generic_expr(as[1], vars, vals, T)
        n = unwrap_const(as[2])
        return n isa Integer ? base^Int(n) : base^eval_pole_generic_expr(as[2], vars, vals, T)
    end
    return op(map(a -> eval_pole_generic_expr(a, vars, vals, T), as)...)
end

function eval_pole_generic(p::ScaledPoleLogs, args, ::Type{T}) where {T}
    vals = T === Float64 ? Float64.(args) : T === BigFloat ? BigFloat.(args) : args
    n1 = eval_pole_generic_expr(p.n1, p.variables, vals, T)
    d1 = eval_pole_generic_expr(p.d1, p.variables, vals, T)
    u1 = eval_pole_generic_expr(p.u1, p.variables, vals, T)
    n2 = eval_pole_generic_expr(p.n2, p.variables, vals, T)
    d2 = eval_pole_generic_expr(p.d2, p.variables, vals, T)
    u2 = eval_pole_generic_expr(p.u2, p.variables, vals, T)
    res = n1 / d1 * log(abs(u1)) + n2 / d2 * log(abs(u2))
    return isconcretetype(T) ? convert(T, res)::T : res
end

function (p::ScaledPoleLogs{S, L})(args...) where {S, L}
    if any(is_symbolic_pole_arg, args)
        t = SymbolicUtils.term(p, Symbolics.unwrap.(args)...; type = Real, shape = SymbolicUtils.ShapeVecT())
        return any(a -> a isa Num, args) ? Num(t) : t
    end
    T = pole_result_type(L, map(typeof, args)...)
    if T <: Union{Float16, Float32}
        if all(a -> a isa Union{Integer, Rational, Float16, Float32, Float64} && isfinite(a), args)
            qq_vals = map(to_qq, args)
            qn1 = eval_qq_expr(p.n1, p.variables, qq_vals)
            qd1 = eval_qq_expr(p.d1, p.variables, qq_vals)
            qu1 = eval_qq_expr(p.u1, p.variables, qq_vals)
            qn2 = eval_qq_expr(p.n2, p.variables, qq_vals)
            qd2 = eval_qq_expr(p.d2, p.variables, qq_vals)
            qu2 = eval_qq_expr(p.u2, p.variables, qq_vals)
            if !(
                    qn1 === nothing || qd1 === nothing || qu1 === nothing ||
                        qn2 === nothing || qd2 === nothing || qu2 === nothing
                )
                return eval_exact_pole_logs(T, qn1, qd1, qu1, qn2, qd2, qu2)::T
            end
        end
        return T(eval_pole_generic(p, args, Float64))::T
    end
    return eval_pole_generic(p, args, T)
end

function collect_pole_variables(exprs)
    seen = Any[]
    for expr in exprs
        for v in Symbolics.get_variables(expr)
            uv = unwrap_const(v)
            any(isequal(uv), seen) || push!(seen, uv)
        end
    end
    sort!(seen; by = string)
    return identity.(seen)
end

function scaled_pole_logs(n1, d1, u1, n2, d2, u2)
    raw = (n1, d1, u1, n2, d2, u2)
    unwrapped = map(a -> unwrap_const(Symbolics.unwrap(a)), raw)
    vars = collect_pole_variables(unwrapped)
    if isempty(vars)
        L = promote_type(map(literal_float_type, unwrapped)...)
        T = pole_result_type(L)
        if T <: Union{Float16, Float32} && all(a -> a isa Union{Integer, Rational, Float16, Float32, Float64} && isfinite(a), unwrapped)
            qs = map(to_qq, unwrapped)
            if all(!isnothing, qs)
                return eval_exact_pole_logs(T, qs...)::T
            end
        end
        a1, b1, c1, a2, b2, c2 = unwrapped
        return a1 / b1 * log(abs(c1)) + a2 / b2 * log(abs(c2))
    end
    L = promote_type(map(literal_float_type, unwrapped)...)
    op = ScaledPoleLogs{eltype(vars), L}(vars, unwrapped...)
    t = SymbolicUtils.term(op, vars...; type = Real, shape = SymbolicUtils.ShapeVecT())
    return any(a -> a isa Num, raw) ? Num(t) : t
end

function symbolic_pole_derivative(expr, v)
    expr = unwrap_const(expr)
    (SymbolicUtils.issym(expr) || iscall(expr)) || return 0
    return Symbolics.expand_derivatives(Symbolics.Differential(v)(expr))
end

function pole_partial(n, d, u, v)
    dn = symbolic_pole_derivative(n, v)
    dd = symbolic_pole_derivative(d, v)
    du = symbolic_pole_derivative(u, v)
    acc = 0
    if !isequal(unwrap_const(dn), 0)
        acc = acc + dn * log(abs(u)) / d
    end
    if !isequal(unwrap_const(dd), 0)
        acc = acc - n * dd * log(abs(u)) / d^2
    end
    if !isequal(unwrap_const(du), 0)
        acc = acc + n / d * ifelse(signbit(u), -1, 1) / abs(u) * du
    end
    return acc
end

Symbolics.@register_derivative (p::ScaledPoleLogs)(args...) i begin
    v = p.variables[i]
    dexpr = pole_partial(p.n1, p.d1, p.u1, v) + pole_partial(p.n2, p.d2, p.u2, v)
    if !all(pair -> isequal(pair[1], pair[2]), zip(p.variables, args))
        dexpr = substitute(dexpr, Dict(p.variables .=> args); fold = Val(false))
    end
    return dexpr
end

# Node count with each power counted as repeated multiplication, which bounds all degrees.
function within_size(f, budget)
    f = unwrap_const(f)
    budget > 0 || return -1
    if f isa Union{Integer, Rational}
        return abs(numerator(f)) <= typemax(Int32) && 0 < denominator(f) <= typemax(Int32) ? budget - 1 : -1
    elseif f isa Union{Float16, Float32, Float64}
        return isfinite(f) ? budget - 1 : -1
    elseif SymbolicUtils.issym(f)
        return SymbolicUtils.symtype(f) <: Real ? budget - 1 : -1
    end
    iscall(f) && SymbolicUtils.symtype(f) <: Real || return -1
    op, as = operation(f), arguments(f)
    if op === (^)
        length(as) == 2 || return -1
        n = unwrap_const(as[2])
        n isa Integer && -4 <= n <= 4 || return -1
        as = fill(as[1], max(1, abs(Int(n))))
    elseif !(op === (+) || op === (*) || op === (/) || op === atan || any(g -> op === g, PARAMETERIZED_RISCH_FUNCTIONS))
        return -1
    end
    budget -= 1
    for a in as
        budget = within_size(a, budget)
        budget < 0 && return -1
    end
    return budget
end

depends_on(f, x) = SymbolicUtils.query(isequal(x), f)

# A product, quotient or integer power of parameters and nonzero numeric literals.
function is_monomial(f, x)
    f = unwrap_const(f)
    SymbolicUtils.issym(f) && return !isequal(f, x)
    iscall(f) || return !iszero(f)
    op, as = operation(f), arguments(f)
    op === (^) && return is_monomial(as[1], x)
    return (op === (*) || op === (/)) && all(a -> is_monomial(a, x), as)
end

# `x`-dependent numerator and denominator factors of `f`, or `nothing` if a constant
# factor is not a monomial.
function split_factors(f, x)
    is_monomial(f, x) && return Any[], Any[]
    depends_on(f, x) || return nothing
    f = unwrap_const(f)
    if iscall(f) && operation(f) === (/)
        p, q = (split_factors(a, x) for a in arguments(f))
        (p === nothing || q === nothing) && return nothing
        return vcat(p[1], q[2]), vcat(p[2], q[1])
    elseif iscall(f) && operation(f) === (*)
        num, den = Any[], Any[]
        for a in arguments(f)
            r = split_factors(a, x)
            r === nothing && return nothing
            append!(num, r[1])
            append!(den, r[2])
        end
        return num, den
    end
    return Any[f], Any[]
end

terms_of(f) = iscall(f) && operation(f) === (+) ? arguments(f) : [f]

is_factor(r, g) = r !== nothing && isempty(r[2]) && length(r[1]) == 1 && isequal(only(r[1]), g)

# `s * x` or `s * x + o` with monomials `s` and `o`.
function is_affine(u, x)
    terms = terms_of(unwrap_const(u))
    dependent = filter(t -> !is_monomial(t, x), terms)
    return length(dependent) == 1 && length(terms) <= 2 && is_factor(split_factors(only(dependent), x), x)
end

function affine_call(f, ops, x)
    return iscall(f) && any(g -> operation(f) === g, ops) && length(arguments(f)) == 1 &&
        is_affine(only(arguments(f)), x)
end

function power_base(f)
    iscall(f) && operation(f) === (^) || return f, 1
    base, n = arguments(f)
    return base, Int(unwrap_const(n))
end

# `(key, pole order)` of a monomial `x^n` or pole `1/u^n` term, or `nothing`.
function rational_term((num, den), x)
    if isempty(den)
        degree = 0
        for g in num
            base, n = power_base(g)
            isequal(base, x) && n > 0 || return nothing
            degree += n
        end
        return degree <= 4 ? (degree, 0) : nothing
    end
    isempty(num) && length(den) == 1 || return nothing
    base, n = power_base(only(den))
    return 1 <= n <= 2 && is_affine(base, x) ? (only(den), n) : nothing
end

# Split summands of a sum, which may have an outer monomial factor or divisor.
function rational_summands((num, den), x)
    if isempty(den) && length(num) == 1 && iscall(only(num)) && operation(only(num)) === (+)
        return [split_factors(t, x) for t in arguments(only(num))]
    end
    return [(num, den)]
end

function is_rational_shape(factors, x)
    terms = rational_summands(factors, x)
    any(isnothing, terms) && return false
    parts = [rational_term(t, x) for t in terms]
    any(isnothing, parts) && return false
    # A repeated power or pole has a sum as its coefficient.
    return allunique(first.(parts)) && sum(last, parts) <= 2
end

# `exp(u) / (b + d * exp(u))` with monomials `b` and `d`.
function is_exponential_quotient(g, h, x)
    affine_call(g, (exp,), x) || return false
    terms = terms_of(h)
    dependent = filter(t -> !is_monomial(t, x), terms)
    return length(terms) == 2 && length(dependent) == 1 &&
        is_factor(split_factors(only(dependent), x), g)
end

function is_supported_shape(f, x)
    factors = split_factors(f, x)
    factors === nothing && return false
    is_rational_shape(factors, x) && return true
    num, den = factors
    if isempty(den) && length(num) == 1
        return affine_call(only(num), PARAMETERIZED_RISCH_FUNCTIONS, x)
    elseif length(num) == 1 && length(den) == 1
        g, h = only(num), only(den)
        if iscall(g) && operation(g) === atan && length(arguments(g)) == 1
            u = only(arguments(g))
            return is_affine(u, x) && isequal(h, 1 + u^2)
        end
        return is_exponential_quotient(g, h, x)
    end
    return false
end

"""
    supported_parameters(f, x)

Return the symbolic parameters of `f` if `f` has one of the shapes that Risch
integrates over the parameter field, and an empty tuple otherwise.
"""
function supported_parameters(f, x)
    params = [v for v in Symbolics.get_variables(f) if !isequal(v, x)]
    1 <= length(params) <= 3 || return ()
    # Names of the form `t1` belong to the tower generators.
    all(
        v -> SymbolicUtils.issym(v) && SymbolicUtils.symtype(v) <: Real && !occursin(r"^t\d+$", string(v)),
        [params; x]
    ) || return ()
    within_size(f, 64) < 0 && return ()
    return is_supported_shape(f, x) ? params : ()
end

function require_existing_singularities(p, input_domain)
    while !AbstractAlgebra.is_unit(p)
        common = gcd(p, input_domain)
        if iszero(p) || AbstractAlgebra.is_unit(common)
            throw(NotImplementedError("Risch antiderivative may introduce a singularity for symbolic parameters"))
        end
        p = divexact(p, common)
    end
    return
end

function machine_literals(f)
    f = unwrap_const(f)
    if f isa Integer
        return typemin(Int) <= f <= typemax(Int) ? Int(f) : f
    elseif f isa Rational
        n, d = numerator(f), denominator(f)
        if typemin(Int) <= n <= typemax(Int) && 1 <= d <= typemax(Int)
            return Int(n) // Int(d)
        end
        return f
    elseif iscall(f)
        return maketerm(typeof(f), operation(f), map(machine_literals, arguments(f)), metadata(f))
    end
    return f
end

quotient((n, d)) = isequal(unwrap_const(d), 1) ? n : n / d

# Residues are `(numerator, divisor, argument)`; `outer` divides the whole sum.
function pole_log_sum(pieces, outer = 1)
    isempty(pieces) && return 0
    if length(pieces) == 2
        pieces = sort(pieces; by = ((n, d, u),) -> (string(u), string(quotient((n, d)))))
        (n1, d1, u1), (n2, d2, u2) = pieces
        return scaled_pole_logs(
            machine_literals(n1), machine_literals(d1 * outer), machine_literals(u1),
            machine_literals(n2), machine_literals(d2 * outer), machine_literals(u2)
        )
    end
    return sum(quotient((n, d)) * log(abs(u)) for (n, d, u) in pieces; init = 0)
end

# Split the literal denominator at its outer product, preserving quotients and powers.
function split_outer_divisor(f, x)
    iscall(f) && operation(f) === (/) || return (1, f)
    num, den = unwrap_const.(arguments(f))
    factors = iscall(den) && operation(den) === (*) ? arguments(den) : [den]
    outer = prod(g for g in factors if !depends_on(g, x); init = 1)
    inner = prod(g for g in factors if depends_on(g, x); init = 1)
    return outer, isequal(unwrap_const(inner), 1) ? num : num / inner
end

# Find the written scalar divisors of this summand. Bases of poles and elementary
# calls retain their own inner quotients in the primitive.
function written_divisors(f, x)
    iscall(f) || return ()
    op, as = operation(f), arguments(f)
    if op === (/)
        outer, _ = split_outer_divisor(f, x)
        return (outer, written_divisors(first(as), x)...)
    elseif op === (*)
        return Tuple(d for a in as for d in written_divisors(a, x))
    elseif op === (^)
        return written_divisors(first(as), x)
    end
    return ()
end

# Multiply by exactly the power of a written monomial needed to clear the
# fraction. A proper subset of its parameters cannot stand in for that divisor.
function clear_parameter_divisor(c, d)
    n, b = numerator(c), denominator(c)
    dn, db = numerator(d), denominator(d)
    all(p -> length(p) == 1, (b, dn, db)) || return nothing
    exponents(p) = only(AbstractAlgebra.exponent_vectors(p))
    net = length(n) == 1 ? exponents(n) - exponents(b) : -exponents(b)
    divisor = exponents(dn) - exponents(db)
    pivot = findfirst(!iszero, divisor)
    pivot === nothing && return nothing
    k, r = divrem(-net[pivot], divisor[pivot])
    k > 0 && r == 0 || return nothing
    all(i -> iszero(divisor[i]) || net[i] == -k * divisor[i], eachindex(net)) || return nothing
    p = c * d^k
    return isone(denominator(p)) ? (numerator(p), k) : nothing
end

function parameter_polynomial(p, vars)
    return sum(
        machine_literals(to_symb(c)) * prod(vars[i]^e[i] for i in eachindex(e) if !iszero(e[i]); init = 1)
            for (c, e) in zip(coefficients(p), AbstractAlgebra.exponent_vectors(p));
        init = 0
    )
end

function render_parameter_coefficient(c, divisors, exact, vars, domain)
    require_existing_singularities(denominator(c), domain)
    isone(denominator(c)) && return parameter_polynomial(numerator(c), vars), 1
    for d in divisors
        isequal(unwrap_const(d), 1) && continue
        result = clear_parameter_divisor(c, exact(d))
        result === nothing && continue
        p, k = result
        return parameter_polynomial(p, vars), d^k
    end
    return nothing
end

function affine_slope(fraction, gen_index)
    n, d = numerator(fraction), denominator(fraction)
    if iszero(d) || degree(d, gen_index) != 0 || degree(n, gen_index) != 1
        throw(NotImplementedError("Risch symbolic parameter argument is not affine"))
    end
    slope = AbstractAlgebra.coeff(n, [gen_index], [1])
    iszero(slope) && throw(NotImplementedError("Risch symbolic parameter argument has zero slope"))
    return slope // d
end

function integrate_parameterized(f, x, params)
    _, gs = polynomial_ring(Nemo.QQ, [Symbol(:v, i) for i in 1:(length(params) + 2)])
    x_index = length(params) + 1
    call_index = length(params) + 2
    x_poly, call_poly = gs[x_index], gs[call_index]
    z = zero(gs[1]) // one(gs[1])
    inputs = z .+ gs
    num, den = split_factors(f, x)
    call = length(num) == 1 && iscall(only(num)) && operation(only(num)) in (exp, tan, atan) ? only(num) : nothing
    atom = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(); type = Real)
    substitutions = call === nothing ? Dict() : Dict(call => atom)
    vars = [params; x; atom]
    exact(a) = z + transform_symtree_to_mpoly(unwrap_const(substitute(a, substitutions)), vars, inputs)

    # The shape gate leaves only monomials, affine poles and single elementary
    # calls. Their primitives use the written base and an exact scalar quotient.
    integrand = exact(f)
    iszero(integrand) && return 0
    call_domain = one(x_poly)
    call_divisors = ()
    call_arg_exact = nothing
    if call !== nothing
        u = only(arguments(call))
        call_arg_exact = exact(u)
        call_domain *= denominator(call_arg_exact)
        call_divisors = written_divisors(u, x)
        operation(call) === exp && (call_domain *= call_poly)
    end
    domain = denominator(integrand) * call_domain
    function render(f, outer = 1, local_domain = domain)
        (num, den) = split_factors(f, x)
        if call === nothing
            sum_node = isempty(den) && length(num) == 1 && iscall(only(num)) && operation(only(num)) === (+)
            source = sum_node ? only(num) : f
            scale = sum_node ? exact(f) / exact(source) : one(z)
            summands = terms_of(source)
        else
            scale, summands = one(z), (f,)
        end
        pieces, residues = [], []
        outer_divisors = written_divisors(f, x)
        for term in summands
            divisors = if call !== nothing
                (outer_divisors..., call_divisors...)
            elseif term === f
                outer_divisors
            else
                (written_divisors(term, x)..., outer_divisors...)
            end
            value = scale * exact(term)
            num, den = split_factors(term, x)
            log_arg = nothing
            double_pole = false
            if call === nothing && isempty(den)
                n, _ = rational_term((num, den), x)
                c, body = value / (x_poly^n * (n + 1)), x^(n + 1)
            elseif call === nothing
                u, n = power_base(only(den))
                u_exact = exact(u)
                slope = affine_slope(u_exact, x_index)
                c = value * u_exact^n / slope
                body = 1
                if n == 1
                    log_arg = u
                else
                    c, double_pole = -c, true
                    body = u
                end
            else
                u = only(arguments(call))
                slope = affine_slope(call_arg_exact, x_index)
                op = operation(call)
                if op === exp && !isempty(den)
                    arg = only(den)
                    arg_exact = exact(arg)
                    if degree(numerator(arg_exact), x_index) != 0 || degree(denominator(arg_exact), x_index) != 0
                        throw(NotImplementedError("Risch symbolic parameter exponential denominator depends on x"))
                    end
                    multiplier = affine_slope(arg_exact, call_index)
                    c, body, log_arg = value * arg_exact / (call_poly * slope * multiplier), 1, arg
                elseif op === exp
                    c, body = value / (call_poly * slope), call
                elseif op === tan
                    c, body = -value / (call_poly * slope), log(abs(cos(u)))
                else
                    c, body = value * exact(only(den)) / (2 * call_poly * slope), call^2
                end
            end
            if double_pole
                require_existing_singularities(denominator(c), local_domain)
                isone(denominator(c)) || return nothing
                push!(pieces, parameter_polynomial(numerator(c), vars) / body)
            elseif log_arg !== nothing
                push!(residues, (c, log_arg, divisors))
            else
                coefficient = render_parameter_coefficient(c, divisors, exact, vars, local_domain)
                coefficient === nothing && return nothing
                push!(pieces, quotient(coefficient) * body)
            end
        end
        logs = []
        if length(residues) == 2
            (c1, u1, d1), (c2, u2, d2) = residues
            ratio = exact(u1) / exact(u2)
            # Proportional bases represent the same pole. Combine their residues
            # before checking the domain of the resulting coefficient.
            if degree(numerator(ratio), x_index) == degree(denominator(ratio), x_index) == 0
                total = c1 + c2
                if iszero(total)
                    residues = ()
                elseif length(numerator(total)) == 1
                    residues = ((total, u1, (d1..., d2...)),)
                else
                    r1 = render_parameter_coefficient(c1, d1, exact, vars, local_domain)
                    r2 = render_parameter_coefficient(c2, d2, exact, vars, local_domain)
                    (r1 === nothing || r2 === nothing) && return nothing
                    push!(logs, (quotient(r1) + quotient(r2), 1, u1))
                    residues = ()
                end
            end
        end
        for (c, u, divisors) in residues
            iszero(c) && continue
            coefficient = render_parameter_coefficient(c, divisors, exact, vars, local_domain)
            coefficient === nothing && return nothing
            push!(logs, (coefficient..., u))
        end
        length(logs) == 2 && return sum(pieces; init = 0) / outer + pole_log_sum(logs, outer)
        return (sum(pieces; init = 0) + pole_log_sum(logs)) / outer
    end

    g = render(f)
    g === nothing || return g
    divisor, inner = split_outer_divisor(f, x)
    if !isequal(unwrap_const(divisor), 1) && !isempty(supported_parameters(inner, x))
        g = render(inner, divisor, denominator(exact(inner)) * call_domain)
        g === nothing || return g
    end
    throw(NotImplementedError("Risch antiderivative with symbolic parameters has no source denominator"))
end
