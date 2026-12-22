const PARAMETERIZED_RISCH_FUNCTIONS = (exp, tan)

# The residue of each pole is passed as a numerator and a divisor so that their
# quotient, the logarithms and their sum are all evaluated in a wider type.
function scaled_pole_logs(n1::Number, d1::Number, u1::Number, n2::Number, d2::Number, u2::Number)
    inexact = filter(v -> !(v isa Union{Integer, Rational}), (n1, d1, u1, n2, d2, u2))
    T = isempty(inexact) ? Float64 : promote_type(map(v -> typeof(float(v)), inexact)...)
    W = T === Float16 ? Float32 : T === Float32 ? Float64 : T
    return T(W(n1) / W(d1) * log(abs(W(u1))) + W(n2) / W(d2) * log(abs(W(u2))))
end
@register_symbolic scaled_pole_logs(n1, d1, u1, n2, d2, u2)
Symbolics.@register_derivative scaled_pole_logs(n1, d1, u1, n2, d2, u2) 1 log(abs(u1)) / d1
Symbolics.@register_derivative scaled_pole_logs(n1, d1, u1, n2, d2, u2) 2 -n1 * log(abs(u1)) / d1^2
Symbolics.@register_derivative scaled_pole_logs(n1, d1, u1, n2, d2, u2) 3 n1 / d1 * ifelse(signbit(u1), -1, 1) / abs(u1)
Symbolics.@register_derivative scaled_pole_logs(n1, d1, u1, n2, d2, u2) 4 log(abs(u2)) / d2
Symbolics.@register_derivative scaled_pole_logs(n1, d1, u1, n2, d2, u2) 5 -n2 * log(abs(u2)) / d2^2
Symbolics.@register_derivative scaled_pole_logs(n1, d1, u1, n2, d2, u2) 6 n2 / d2 * ifelse(signbit(u2), -1, 1) / abs(u2)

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
