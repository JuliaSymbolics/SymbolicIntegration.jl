const PARAMETERIZED_RISCH_FUNCTIONS = (exp, log, tan, sinh, cosh)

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

# Value of an `x`-free rational expression in QQ(params), or `nothing`.
function parameter_value(f, values)
    f = unwrap_const(f)
    f isa Number && !SymbolicUtils.issym(f) && !iscall(f) && return values.one * parameter_literal(f)
    SymbolicUtils.issym(f) && return get(values.symbols, f, nothing)
    op, as = operation(f), arguments(f)
    vals = [parameter_value(a, values) for a in (op === (^) ? as[1:1] : as)]
    any(isnothing, vals) && return nothing
    op === (+) && return sum(vals)
    op === (*) && return prod(vals)
    if op === (/)
        return iszero(vals[2]) ? nothing : vals[1] // vals[2]
    elseif op === (^)
        n = Int(unwrap_const(as[2]))
        n >= 0 && return vals[1]^n
        return iszero(vals[1]) ? nothing : values.one // vals[1]^(-n)
    end
    return nothing
end

# `f == coeff * prod(num) / prod(den)` with `coeff` in QQ(params) and every factor depending on `x`.
function split_factors(f, x, values)
    if !depends_on(f, x)
        c = parameter_value(f, values)
        return c === nothing ? nothing : (c, Any[], Any[])
    end
    f = unwrap_const(f)
    if iscall(f) && operation(f) === (/)
        p, q = (split_factors(a, x, values) for a in arguments(f))
        (p === nothing || q === nothing || iszero(q[1])) && return nothing
        return p[1] // q[1], vcat(p[2], q[3]), vcat(p[3], q[2])
    elseif iscall(f) && operation(f) === (*)
        c, num, den = values.one, Any[], Any[]
        for a in arguments(f)
            r = split_factors(a, x, values)
            r === nothing && return nothing
            c *= r[1]
            append!(num, r[2])
            append!(den, r[3])
        end
        return c, num, den
    end
    return values.one, Any[f], Any[]
end

terms_of(f) = iscall(f) && operation(f) === (+) ? arguments(f) : [f]

# `c0 + c1 * x` with `c1` a nonzero element of QQ(params).
function is_affine(u, x, values)
    slope = zero(values.one)
    for t in terms_of(unwrap_const(u))
        r = split_factors(t, x, values)
        r === nothing && return false
        c, num, den = r
        isempty(den) || return false
        isempty(num) && continue
        length(num) == 1 && isequal(only(num), x) || return false
        slope += c
    end
    return !iszero(slope)
end

function affine_call(f, ops, x, values)
    return iscall(f) && any(g -> operation(f) === g, ops) && length(arguments(f)) == 1 &&
        is_affine(only(arguments(f)), x, values)
end

function power_base(f)
    iscall(f) && operation(f) === (^) || return f, 1
    base, n = arguments(f)
    return base, Int(unwrap_const(n))
end

# Degree of the linear-factor denominator of a monomial or pole term, or `nothing`.
function rational_term_degree((c, num, den), x, values)
    if isempty(den)
        degree = 0
        for g in num
            base, n = power_base(g)
            isequal(base, x) && n > 0 || return nothing
            degree += n
        end
        return degree <= 4 ? 0 : nothing
    end
    isempty(num) && length(den) == 1 || return nothing
    base, n = power_base(only(den))
    return 1 <= n <= 2 && is_affine(base, x, values) ? n : nothing
end

function is_rational_shape(factors, x, values)
    c, num, den = factors
    terms = if isempty(den) && length(num) == 1 && iscall(only(num)) && operation(only(num)) === (+)
        [split_factors(t, x, values) for t in arguments(only(num))]
    else
        [factors]
    end
    total = 0
    for t in terms
        t === nothing && return false
        degree = rational_term_degree(t, x, values)
        degree === nothing && return false
        total += degree
    end
    return total <= 2
end

# `exp(u) / (b + d * exp(u))`, where `b` may be a sum of terms.
function is_exponential_quotient(g, h, x, values)
    affine_call(g, (exp,), x, values) || return false
    parts = [split_factors(t, x, values) for t in terms_of(h)]
    any(isnothing, parts) && return false
    dependent = filter(p -> !isempty(p[2]) || !isempty(p[3]), parts)
    length(dependent) == 1 && length(parts) > 1 || return false
    c, num, den = only(dependent)
    return !iszero(c) && isempty(den) && length(num) == 1 && isequal(only(num), g)
end

function is_supported_shape(f, x, values)
    factors = split_factors(f, x, values)
    factors === nothing && return false
    is_rational_shape(factors, x, values) && return true
    _, num, den = factors
    if isempty(den) && length(num) == 1
        return affine_call(only(num), PARAMETERIZED_RISCH_FUNCTIONS, x, values)
    elseif length(num) == 1 && length(den) == 1
        g, h = only(num), only(den)
        if iscall(g) && operation(g) === atan && length(arguments(g)) == 1
            u = only(arguments(g))
            return is_affine(u, x, values) && isequal(h, 1 + u^2)
        end
        return is_exponential_quotient(g, h, x, values)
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
    C, gens = polynomial_ring(Nemo.QQ, [Symbol(:p, i) for i in eachindex(params)])
    F = fraction_field(C)
    values = (one = one(F), symbols = Dict(zip(params, F.(gens))))
    return is_supported_shape(f, x, values) ? params : ()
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
    return sum(
        to_symb(c) * prod(vars[i]^e[i] for i in eachindex(e) if !iszero(e[i]); init = 1)
            for (c, e) in zip(coefficients(p), AbstractAlgebra.exponent_vectors(p));
        init = 0
    )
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

function parameter_log(p, vars, input_domain, height)
    # Factors independent of the tower generators contribute an integration constant.
    primitive_part = one(parent(p))
    if !AbstractAlgebra.is_unit(p)
        for (q, multiplicity) in factor(p)
            if any(i -> degree(q, i) > 0, 1:height)
                primitive_part *= q^multiplicity
            end
        end
    end
    require_existing_singularities(primitive_part, input_domain)
    isone(primitive_part) && return 0
    return log(abs(mpoly_to_symbolic(primitive_part, vars)))
end

function integrate_symbolic_parameters(p, funs, vars, args, params)
    # Rewriting a supported shape must leave a single tower generator.
    ops = operation.(funs[2:end])
    length(ops) <= 1 ||
        throw(NotImplementedError("Risch integration with symbolic parameters could not merge the tower generators"))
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
        op == log && (input_domain *= numerator(arg))
        op == exp && (input_domain *= flat_gens[i + 1])
    end
    flatten(f, h) = flatten_tower(f, flat_tower, flat_params, h)
    function to_symbolic(f, h)
        flat = flat_zero + flatten(f, h)
        den = denominator(flat)
        num = mpoly_to_symbolic(numerator(flat), output_vars)
        isone(den) && return num
        require_existing_singularities(den, input_domain)
        return num / mpoly_to_symbolic(den, output_vars)
    end

    return sum(g; init = 0) do term
        h = height(parent(term.arg))
        if term isa IdTerm
            return to_symbolic(term.arg, h)
        end
        iszero(term.coeff) && return 0
        term.op == log || throw(NotImplementedError("unsupported Risch antiderivative with symbolic parameters"))
        flat = flat_zero + flatten(term.arg, h)
        return to_symbolic(term.coeff, height(parent(term.coeff))) * (
            parameter_log(numerator(flat), output_vars, input_domain, nnonconstant) -
                parameter_log(denominator(flat), output_vars, input_domain, nnonconstant)
        )
    end
end
