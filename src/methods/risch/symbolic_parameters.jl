risch_parameters(f, x) = [v for v in Symbolics.get_variables(f) if SymbolicUtils.issym(v) && !isequal(v, x)]

function requires_parameterized_trig_reduction(f, x)
    return trig_order(f) > 1 && any(v -> !isequal(v, x), Symbolics.get_variables(f))
end

function trig_order(f)
    iscall(f) || return 0
    op = operation(f)
    as = arguments(f)
    if op === (*) || op === (/)
        return sum(trig_order, as; init = 0)
    elseif op === (^) && length(as) == 2
        order = trig_order(as[1])
        exponent = unwrap_const(as[2])
        return iszero(order) || (exponent isa Integer && (exponent == 1 || exponent == -1)) ? order : 2
    end
    return maximum(trig_order, as; init = 0) + any(fn -> op === fn, RISCH_TRIG_FUNCTIONS)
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

function exponential_first_order(ops, vars, args)
    pending = collect(2:length(vars))
    unresolved = Set(vars[pending])
    dependencies = Symbolics.get_variables.(args)
    order = [1]
    while !isempty(pending)
        next_exp = findfirst(i -> ops[i - 1] == exp && isdisjoint(dependencies[i], unresolved), pending)
        j = isnothing(next_exp) ? firstindex(pending) : next_exp
        i = pending[j]
        push!(order, i)
        delete!(unresolved, vars[i])
        deleteat!(pending, j)
    end
    return order
end

function integrate_symbolic_parameters(p, funs, vars, args, params)
    ops = operation.(funs[2:end])
    # Coupled tangent reduction exhausts memory over a parameter field.
    count(==(tan), ops) > 1 &&
        throw(NotImplementedError("Risch integration with symbolic parameters supports at most one tangent generator"))
    if exp in ops && tan in ops
        # Use tangent reduction for independent exponential and tangent generators.
        order = exponential_first_order(ops, vars, args)
        funs, vars, args = funs[order], vars[order], args[order]
        ops = ops[order[2:end] .- 1]
    end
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
    g, _, success = Integrate(transform_mpoly_to_tower(integrand, tower), D)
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
