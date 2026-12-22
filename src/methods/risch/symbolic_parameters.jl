const PARAMETERIZED_RISCH_FUNCTIONS = (exp, tan)

function scaled_pole_logs(c1::Number, u1::Number, c2::Number, u2::Number)
    T = promote_type(typeof(float(c1)), typeof(float(u1)), typeof(float(c2)), typeof(float(u2)))
    W = T === Float16 ? Float32 : T === Float32 ? Float64 : T
    return T(W(c1) * log(abs(W(u1))) + W(c2) * log(abs(W(u2))))
end
@register_symbolic scaled_pole_logs(c1, u1, c2, u2)
Symbolics.@register_derivative scaled_pole_logs(c1, u1, c2, u2) 1 log(abs(u1))
Symbolics.@register_derivative scaled_pole_logs(c1, u1, c2, u2) 2 c1 * ifelse(signbit(u1), -1, 1) / abs(u1)
Symbolics.@register_derivative scaled_pole_logs(c1, u1, c2, u2) 3 log(abs(u2))
Symbolics.@register_derivative scaled_pole_logs(c1, u1, c2, u2) 4 c2 * ifelse(signbit(u2), -1, 1) / abs(u2)

tower_symbols(vars) = [:x; [Symbol(:t, i) for i in 1:(length(vars) - 1)]]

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

depends_on(f, x) = any(isequal(x), Symbolics.get_variables(f))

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

parameter_literal(x::Union{Integer, Rational}) = x

function parameter_literal(x::Number)
    if x isa AbstractFloat && isfinite(x)
        return Rational{BigInt}(x)
    end
    throw(NotImplementedError("Risch integration with symbolic parameters requires rational coefficients, got $x"))
end

function flatten_tower(f::FracElem, generators, params, h)
    return flatten_tower(numerator(f), generators, params, h) //
        flatten_tower(denominator(f), generators, params, h)
end

function flatten_tower(p::PolyRingElem, generators, params, h)
    t = generators[h]
    return sum(
        (flatten_tower(c, generators, params, h - 1) * t^(i - 1) for (i, c) in enumerate(coefficients(p)));
        init = zero(t)
    )
end

function flatten_tower(p::MPolyRingElem{QQFieldElem}, generators, params, h)
    return AbstractAlgebra.evaluate(p, params)
end

function mpoly_to_symbolic(p::MPolyRingElem{QQFieldElem}, vars)
    monomial(e) = prod(vars[i]^e[i] for i in eachindex(e) if e[i] > 0; init = 1)
    return sum(
        to_symb(c) * monomial(e) for (c, e) in zip(coefficients(p), AbstractAlgebra.exponent_vectors(p));
        init = 0
    )
end

struct SourceDenominatorError <: Exception
    msg::String
end

function decline_denominator()
    throw(SourceDenominatorError("Risch antiderivative with symbolic parameters has no source denominator"))
end

# Power `k` with `exponents^k` the inverse of the net parameter exponents `net` of a term, or 0,
# for the divisor `(expression, scale, exponents, pattern, pole)`. Exponents may be negative, as in
# the divisor `(a / b)^2`, and `net` is nonnegative outside the parameters of the divisor.
function divisor_power(divisor, net)
    exponents = divisor[3]
    i = findfirst(!iszero, exponents)
    i === nothing && return 0
    k, remainder = divrem(-net[i], exponents[i])
    matches = remainder == 0 && k > 0 &&
        all(j -> iszero(exponents[j]) ? net[j] >= 0 : net[j] == -k * exponents[j], eachindex(net))
    return matches ? k : 0
end

# The divisor that `net` is the inverse power of. A written power comes before a higher power, then
# a divisor of the origin of the term, which is the summand the primitive monomial `tower`
# differentiates to: one degree lower in `x`, then the same, as for `exp`. Other terms take divisors
# of summands without `x` in the denominator before pole divisors. The coefficient of a logarithm
# takes only the divisors of the poles in its argument, given by their indices `owners`, so the scale
# of another pole never divides it.
function matching_divisor(divisors, net, tower = nothing, owners = nothing)
    pattern_rank(d) = d[4] === nothing || tower === nothing ? 3 :
        d[4] == tower - (eachindex(tower) .== 1) ? 1 : d[4] == tower ? 2 : 3
    best, rank = nothing, (0, 0)
    for d in divisors
        if owners !== nothing
            (d[5] !== nothing && (isempty(owners) || !isdisjoint(d[5], owners))) || continue
        end
        k = divisor_power(d, net)
        k > 0 || continue
        r = (k == 1 ? 0 : 1, owners === nothing && d[5] !== nothing ? 3 : pattern_rank(d))
        if best === nothing || r < rank
            best, rank = (d, k), r
        end
    end
    return best
end

# `num / den` for a parameter monomial `den`. Each term is divided only by a power of one of
# `divisors`; failing that, the whole of `num` is divided by one.
function parameter_quotient(num, den, vars, divisors, height, owners = nothing)
    length(den) == 1 || decline_denominator()
    shift = only(AbstractAlgebra.exponent_vectors(den))
    lead = only(coefficients(den))
    monomial(e) = prod(vars[i]^e[i] for i in eachindex(e) if e[i] > 0; init = 1)
    function term(c, e)
        c = c // lead
        net = e .- shift
        all(>=(0), net) && return to_symb(c) * monomial(net)
        match = matching_divisor(divisors, net, e[1:height], owners)
        match === nothing && return nothing
        (d, k) = match
        outside = ifelse.(iszero.(d[3]), net, 0)
        return to_symb(c * d[2]^k) * monomial(outside) / d[1]^k
    end
    terms = [term(c, e) for (c, e) in zip(coefficients(num), AbstractAlgebra.exponent_vectors(num))]
    all(!isnothing, terms) && return sum(terms; init = 0)
    match = matching_divisor(divisors, -shift)
    match === nothing && decline_denominator()
    (d, k) = match
    return mpoly_to_symbolic(num * (d[2]^k // lead), vars) / d[1]^k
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

# Pole bases and exponential quotient denominators as written in the integrand `f`.
function source_denominators(f, x)
    summands = rational_summands(split_factors(f, x), x)
    return [first(power_base(d)) for (_, den) in summands for d in den]
end

# Divisors free of `x` as written in `f`, including the constant part of a divisor with `x`,
# each paired with the numerator it divides, or `nothing` inside a divisor with `x`, and with the
# factors with `x` of the denominator when it is a pole divisor.
function parameter_divisors(f, x, found = Any[], nested = false)
    f = unwrap_const(f)
    iscall(f) || return found
    op, as = operation(f), arguments(f)
    pole = false
    if op === (/)
        den = unwrap_const(as[2])
        pole = depends_on(den, x)
        factors = iscall(den) && operation(den) === (*) ? arguments(den) : [den]
        constant = unwrap_const(prod(filter(g -> !depends_on(g, x), factors); init = 1))
        poles = pole ? filter(g -> depends_on(g, x), factors) : nothing
        constant isa Number || push!(found, (pole ? constant : den, nested ? nothing : unwrap_const(as[1]), poles))
    end
    for (i, a) in enumerate(as)
        parameter_divisors(a, x, found, nested || (pole && i == 2))
    end
    return found
end

generator_free(p, height) = all(i -> degree(p, i) == 0, 1:height)

# The factors of `p` that depend on the tower generators; the others contribute an integration
# constant to a logarithm.
function log_factors(p, height)
    AbstractAlgebra.is_unit(p) && return []
    return [(q, m) for (q, m) in factor(p) if any(i -> degree(q, i) > 0, 1:height)]
end

# The index of the integrand denominator that equals `q` up to a constant.
function source_index(q, sources, height)
    return findfirst(sources) do (_, flat)
        ratio = flat // q
        generator_free(numerator(ratio), height) && generator_free(denominator(ratio), height)
    end
end

# Each factor is written as the integrand denominator it equals up to a constant; only the
# parameter-free factors of a tangent primitive have none.
function source_log_argument(q, vars, input_domain, height, sources)
    require_existing_singularities(q, input_domain)
    k = source_index(q, sources, height)
    if k !== nothing
        return first(sources[k])
    elseif all(i -> degree(q, i) == 0, (height + 1):nvars(parent(q)))
        return mpoly_to_symbolic(q, vars)
    end
    throw(SourceDenominatorError("Risch logarithm with symbolic parameters has no source denominator"))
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

function pole_log_sum(pieces)
    isempty(pieces) && return 0
    length(pieces) == 2 || return sum(c * log(abs(u)) for (c, u) in pieces; init = 0)
    pieces = sort(pieces; by = ((c, u),) -> (string(u), string(c)))
    (c1, u1), (c2, u2) = pieces
    return scaled_pole_logs(machine_literals(c1), machine_literals(u1), machine_literals(c2), machine_literals(u2))
end

# The written factors without `x` of the denominator of `f` and the quotient without them, or
# `nothing` if there are none.
function split_outer_divisor(f, x)
    f = unwrap_const(f)
    iscall(f) && operation(f) === (/) || return nothing
    num, den = unwrap_const.(arguments(f))
    factors = iscall(den) && operation(den) === (*) ? arguments(den) : [den]
    outer = filter(g -> !depends_on(g, x), factors)
    inner = filter(g -> depends_on(g, x), factors)
    isempty(outer) && return nothing
    return prod(outer), isempty(inner) ? num : num / prod(inner)
end

"""
    integrate_parameterized(f, x, params)

Integrate `f` over the parameter field. When the primitive needs a denominator that `f` does not
write, the written divisor without `x` of `f` is set aside, the quotient by it is integrated the
same way, and the primitive is divided by the divisor as written.
"""
function integrate_parameterized(f, x, params)
    try
        return integrate_symbolic_parameters(analyze_expr(f, x, params)..., params, f)
    catch e
        e isa SourceDenominatorError || rethrow()
        outer = split_outer_divisor(f, x)
        outer === nothing && throw(NotImplementedError(e.msg))
        divisor, inner = outer
        inner_params = supported_parameters(inner, x)
        isempty(inner_params) && throw(NotImplementedError(e.msg))
        try
            return integrate_symbolic_parameters(analyze_expr(inner, x, inner_params)..., inner_params, inner) / divisor
        catch e2
            e2 isa SourceDenominatorError && throw(NotImplementedError(e2.msg))
            rethrow()
        end
    end
end

function integrate_symbolic_parameters(p, funs, vars, args, params, f)
    ops = operation.(funs[2:end])
    param_names = [Symbol(:p, i) for i in eachindex(params)]
    C, cs = polynomial_ring(Nemo.QQ, param_names)
    F = fraction_field(C)
    names = tower_symbols(vars)
    R, gs = polynomial_ring(F, names)
    Z = zero(R) // one(R)
    extended_vars = vcat(vars, params)
    inputs = vcat(gs, R.(F.(cs)))
    as_fraction(a) = Z + transform_symtree_to_mpoly(a, extended_vars, inputs, parameter_literal)
    args_mpoly = as_fraction.(args)
    terms = Term[IdTerm(args_mpoly[1])]
    append!(terms, [FunctionTerm(op, 1, a) for (op, a) in zip(ops, args_mpoly[2:end])])
    _, tower, D = TowerOfDifferentialFields(terms)
    integrand = as_fraction(p)
    g, _, success = try
        Integrate(transform_mpoly_to_tower(integrand, tower), D)
    catch e
        e isa AlgebraicNumbersInvolved || rethrow()
        throw(NotImplementedError("Risch integration requires algebraic roots over the symbolic parameter field"))
    end
    success > 0 || throw(NotImplementedError("Risch could not integrate the symbolic parameter expression"))

    # Clearing tower denominators over QQ keeps parameter factors visible at specialization.
    n = length(vars)
    tangent_indices = findall(==(tan), ops) .+ 1
    cosine_names = [Symbol(:c, i) for i in tangent_indices]
    nnonconstant = n + length(tangent_indices)
    flat_ring, flat_gens = polynomial_ring(Nemo.QQ, vcat(names, cosine_names, param_names))
    flat_params = flat_gens[(nnonconstant + 1):end]
    flat_zero = zero(flat_ring) // one(flat_ring)
    flat_tower = flat_zero .+ flat_gens[1:n]
    output_vars = vcat(funs, funs[tangent_indices], params)
    trig_units = one(flat_ring)
    # Homogeneous sine and cosine coordinates extend across the half-angle poles.
    for (i, j) in enumerate(tangent_indices)
        s, c = flat_gens[j], flat_gens[n + i]
        arg = only(arguments(funs[j]))
        flat_tower[j] = s // c
        output_vars[j], output_vars[n + i] = sin(arg), cos(arg)
        trig_units *= s^2 + c^2
    end
    flat_inputs = vcat(flat_tower, flat_zero .+ flat_params)
    flat_expr(a) = flat_zero + transform_symtree_to_mpoly(a, extended_vars, flat_inputs, parameter_literal)
    input_domain = denominator(flat_expr(p)) * trig_units
    for (i, op) in enumerate(ops)
        arg = flat_expr(args[i + 1])
        input_domain *= denominator(arg)
        op == exp && (input_domain *= flat_gens[i + 1])
    end
    flatten(f, h) = flatten_tower(f, flat_tower, flat_params, h)
    tower_form = Dict(zip(funs[2:end], vars[2:end]))
    sources = [(e, flat_expr(substitute(e, tower_form))) for e in source_denominators(f, args[1])]
    divisors = map(parameter_divisors(f, args[1])) do (e, dividend, pole)
        flat = flat_expr(substitute(e, tower_form))
        num, den = numerator(flat), denominator(flat)
        owners = pole === nothing ? nothing :
            filter(!isnothing, [source_index(flat_expr(substitute(first(power_base(g)), tower_form)), sources, nnonconstant) for g in pole])
        length(num) == 1 && length(den) == 1 || return (e, Nemo.QQ(0), zeros(Int, nvars(flat_ring)), nothing, owners)
        pattern = nothing
        if dividend !== nothing
            flat_dividend = flat_expr(substitute(dividend, tower_form))
            top, bottom = numerator(flat_dividend), denominator(flat_dividend)
            if length(top) == 1 && generator_free(bottom, nnonconstant)
                pattern = only(AbstractAlgebra.exponent_vectors(top))[1:nnonconstant]
            end
        end
        scale = only(coefficients(num)) // only(coefficients(den))
        exponents = only(AbstractAlgebra.exponent_vectors(num)) .- only(AbstractAlgebra.exponent_vectors(den))
        return (e, scale, exponents, pattern, owners)
    end
    function to_symbolic(f, h, owners = nothing)
        flat = flat_zero + flatten(f, h)
        num, den = numerator(flat), denominator(flat)
        isone(den) && return mpoly_to_symbolic(num, output_vars)
        require_existing_singularities(den, input_domain)
        generator_free(den, nnonconstant) && return parameter_quotient(num, den, output_vars, divisors, nnonconstant, owners)
        # A pole term must be a polynomial in the parameters over one source denominator.
        for (expr, flat_source) in sources
            c = flat * flat_source
            AbstractAlgebra.is_constant(denominator(c)) && generator_free(numerator(c), nnonconstant) || continue
            return mpoly_to_symbolic(divexact(numerator(c), denominator(c)), output_vars) / expr
        end
        return decline_denominator()
    end

    pieces = Any[]
    logs = Any[]
    for term in g
        h = height(parent(term.arg))
        if term isa IdTerm
            push!(pieces, to_symbolic(term.arg, h))
            continue
        end
        iszero(term.coeff) && continue
        term.op == log || throw(NotImplementedError("unsupported Risch antiderivative with symbolic parameters"))
        flat = flat_zero + flatten(term.arg, h)
        numerator_logs = log_factors(numerator(flat), nnonconstant)
        denominator_logs = log_factors(denominator(flat), nnonconstant)
        factors = vcat([(q, m, true) for (q, m) in numerator_logs], [(q, m, false) for (q, m) in denominator_logs])
        indices = [source_index(q, sources, nnonconstant) for (q, _, _) in factors]
        shared_owners = unique(filter(!isnothing, indices))
        # Equal residues arrive as one coefficient on several poles; each pole takes the divisor it
        # was written with and scales its own logarithm.
        for ((q, m, in_numerator), k) in zip(factors, indices)
            coefficient = to_symbolic(term.coeff, height(parent(term.coeff)), k === nothing ? shared_owners : [k])
            arg = source_log_argument(q, output_vars, input_domain, nnonconstant, sources)
            push!(logs, (coefficient * (in_numerator ? m : -m), arg))
        end
    end
    return sum(pieces; init = 0) + pole_log_sum(logs)
end
