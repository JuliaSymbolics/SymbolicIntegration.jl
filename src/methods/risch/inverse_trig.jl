# Inverse trigonometric integrands are elementary over a quadratic radical, but
# they are outside the transcendental tower built by `analyze_expr`. The methods
# below rewrite a single inverse-trigonometric atom by substitution or one
# integration-by-parts step, then hand the transformed integrand back to Risch.

const INVERSE_TRIG_MAX_DEPTH = 8
const INVERSE_TRIG_OPS = (asin, acos, asec, acsc)

is_inverse_trig_op(op) = any(allowed -> op === allowed, INVERSE_TRIG_OPS)

fresh_inverse_trig_symbol() = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:itrig); type = Real)

function constant_number(node)
    node = Symbolics.unwrap(node)
    node isa Number && return node
    SymbolicUtils.isconst(node) || return nothing
    value = unwrap_const(node)
    return value isa Number ? value : nothing
end

function expanded_equal(a, b)
    a = Symbolics.unwrap(a)
    b = Symbolics.unwrap(b)
    isequal(a, b) && return true
    na = constant_number(a)
    nb = constant_number(b)
    na !== nothing && nb !== nothing && return na == nb
    ea = expand(a)
    eb = expand(b)
    isequal(ea, eb) && return true
    na = constant_number(ea)
    nb = constant_number(eb)
    na !== nothing && nb !== nothing && return na == nb
    difference = simplify(ea - eb)
    difference_value = constant_number(difference)
    difference_value !== nothing && return difference_value == 0
    return isequal(difference, 0) || isequal(difference, 0 // 1)
end

function inverse_trig_atom(node)
    node = Symbolics.unwrap(node)
    iscall(node) || return nothing
    op = operation(node)
    is_inverse_trig_op(op) || return nothing
    args = arguments(node)
    length(args) == 1 || return nothing
    return op, Symbolics.unwrap(only(args))
end

function collect_inverse_trig_atoms!(atoms, node)
    node = Symbolics.unwrap(node)
    node isa Number && return atoms
    SymbolicUtils.isconst(node) && return atoms
    iscall(node) || return atoms
    atom = inverse_trig_atom(node)
    if atom !== nothing && !any(existing -> isequal(existing, node), atoms)
        push!(atoms, node)
    end
    for arg in arguments(node)
        collect_inverse_trig_atoms!(atoms, arg)
    end
    return atoms
end

collect_inverse_trig_atoms(node) = collect_inverse_trig_atoms!(Any[], node)

contains_inverse_trig(node) = !isempty(collect_inverse_trig_atoms(node))

function depends_on_symbol(node, x)
    node = Symbolics.unwrap(node)
    x = Symbolics.unwrap(x)
    isequal(node, x) && return true
    iscall(node) || return false
    return any(arg -> depends_on_symbol(arg, x), arguments(node))
end

function half_radical_power(node)
    node = Symbolics.unwrap(node)
    iscall(node) || return nothing
    op = operation(node)
    if op === sqrt
        return Symbolics.unwrap(only(arguments(node))), 1
    elseif op === (^)
        base, exponent = arguments(node)
        value = unwrap_const(exponent)
        if value isa Rational && denominator(value) == 2
            power = numerator(value)
            -typemax(Int) <= power <= typemax(Int) || return nothing
            return Symbolics.unwrap(base), Int(power)
        end
    end
    return nothing
end

function matching_radical_power(node, radicand, x)
    found = half_radical_power(node)
    found === nothing && return nothing
    base, power = found
    expanded_equal(base, radicand) || return nothing
    depends_on_symbol(base, x) || return nothing
    return power
end

function radical_exponent_sum(node, radicand, x)
    node = Symbolics.unwrap(node)
    matched = matching_radical_power(node, radicand, x)
    matched !== nothing && return matched
    node isa Number && return 0
    SymbolicUtils.isconst(node) && return 0
    iscall(node) || return 0
    op = operation(node)
    if op === (*)
        total = 0
        for arg in arguments(node)
            part = radical_exponent_sum(arg, radicand, x)
            part === nothing && return nothing
            total += part
        end
        return total
    elseif op === (/)
        numerator, denominator = arguments(node)
        top = radical_exponent_sum(numerator, radicand, x)
        bot = radical_exponent_sum(denominator, radicand, x)
        (top === nothing || bot === nothing) && return nothing
        return top - bot
    elseif op === (^)
        base, exponent = arguments(node)
        degree = exact_integer_exponent(unwrap_const(exponent))
        if degree === nothing
            return contains_matching_radical(node, radicand, x) ? nothing : 0
        end
        inner = radical_exponent_sum(base, radicand, x)
        inner === nothing && return nothing
        return inner * degree
    elseif op === (+)
        parts = [radical_exponent_sum(arg, radicand, x) for arg in arguments(node)]
        any(part -> part === nothing, parts) && return nothing
        first_part = parts[1]
        all(part -> part == first_part, parts) || return any(part -> part != 0, parts) ? nothing : 0
        return first_part
    end
    return contains_matching_radical(node, radicand, x) ? nothing : 0
end

function contains_matching_radical(node, radicand, x)
    matching_radical_power(node, radicand, x) !== nothing && return true
    node = Symbolics.unwrap(node)
    iscall(node) || return false
    return any(arg -> contains_matching_radical(arg, radicand, x), arguments(node))
end

function rebuild_call(node, args)
    op = operation(node)
    meta = metadata(node)
    if SymbolicUtils.isterm(node)
        return maketerm(typeof(node), op, args, meta)
    end
    return op(args...)
end

function map_expression(node, rewrite)
    node = Symbolics.unwrap(node)
    replaced = rewrite(node)
    replaced !== nothing && return replaced
    node isa Number && return node
    SymbolicUtils.isconst(node) && return node
    iscall(node) || return node
    args = arguments(node)
    mapped = map(arg -> map_expression(arg, rewrite), args)
    all(i -> isequal(Symbolics.unwrap(args[i]), Symbolics.unwrap(mapped[i])), eachindex(args)) && return node
    return rebuild_call(node, mapped)
end

function real_log_form(node)
    return map_expression(
        node, function (current)
            iscall(current) || return nothing
            operation(current) === log || return nothing
            arg = only(arguments(current))
            iscall(arg) && operation(arg) === abs && return nothing
            return log(abs(arg))
        end
    )
end

function monomial_degree(node, x)
    node = Symbolics.unwrap(node)
    isequal(node, x) && return 1
    iscall(node) && operation(node) === (^) || return nothing
    base, exponent = arguments(node)
    isequal(Symbolics.unwrap(base), x) || return nothing
    return exact_integer_exponent(unwrap_const(exponent))
end

function positive_monomial_power(arg, x)
    degree = monomial_degree(arg, x)
    degree !== nothing && degree >= 2 && return degree
    return nothing
end

function rewrite_power_monomials(node, x, n, t)
    node = Symbolics.unwrap(node)
    degree = monomial_degree(node, x)
    if degree !== nothing
        quotient, remainder = divrem(degree, n)
        rewritten = t^quotient
        remainder == 0 && return rewritten
        return rewritten * x^remainder
    end
    node isa Number && return node
    SymbolicUtils.isconst(node) && return node
    iscall(node) || return node
    args = map(arg -> rewrite_power_monomials(arg, x, n, t), arguments(node))
    return rebuild_call(node, args)
end

function half_angle_base(kind, u, sign)
    if kind === asin
        return sign < 0 ? cos(u / 2) - sin(u / 2) : cos(u / 2) + sin(u / 2)
    elseif kind === acos
        return sign < 0 ? sqrt(2) * sin(u / 2) : sqrt(2) * cos(u / 2)
    end
    return nothing
end

function rewritten_radical_base(base, kind, u)
    if kind === asin
        expanded_equal(base, 1 - sin(u)^2) && return cos(u)
        expanded_equal(base, (1 - sin(u)) * (1 + sin(u))) && return cos(u)
        expanded_equal(base, 1 - sin(u)) && return half_angle_base(kind, u, -1)
        expanded_equal(base, 1 + sin(u)) && return half_angle_base(kind, u, 1)
    elseif kind === acos
        expanded_equal(base, 1 - cos(u)^2) && return sin(u)
        expanded_equal(base, (1 - cos(u)) * (1 + cos(u))) && return sin(u)
        expanded_equal(base, 1 - cos(u)) && return half_angle_base(kind, u, -1)
        expanded_equal(base, 1 + cos(u)) && return half_angle_base(kind, u, 1)
    elseif kind === asec
        expanded_equal(base, sec(u)^2 - 1) && return tan(u)
        expanded_equal(base, -1 + sec(u)^2) && return tan(u)
    elseif kind === acsc
        expanded_equal(base, csc(u)^2 - 1) && return cot(u)
        expanded_equal(base, -1 + csc(u)^2) && return cot(u)
    end
    return nothing
end

function rewrite_substituted_radicals(node, kind, u)
    return map_expression(
        node, function (current)
            found = half_radical_power(current)
            found === nothing && return nothing
            base, power = found
            rewritten = rewritten_radical_base(base, kind, u)
            rewritten === nothing && return nothing
            return rewritten^power
        end
    )
end

function substitution_data(kind, u)
    if kind === asin
        return sin(u), cos(u), u
    elseif kind === acos
        return cos(u), -sin(u), u
    elseif kind === asec
        return sec(u), sec(u) * tan(u), u
    elseif kind === acsc
        return csc(u), -csc(u) * cot(u), u
    end
    return nothing
end

function reciprocal_radical(kind, x)
    (kind === asec || kind === acsc) || return nothing
    return x^2 - 1
end

function try_risch_integral(f, x; useQQBar, max_residue_degree, inverse_trig_depth)
    f = Symbolics.unwrap(f)
    x = Symbolics.unwrap(x)
    if f isa Number
        return f * x
    end
    try
        result = integrate_risch(
            f, x; useQQBar, max_radical_residue_degree = max_residue_degree,
            catchNotImplementedError = false, catchAlgorithmFailedError = false,
            inverse_trig_depth
        )
        result = Symbolics.unwrap(result)
        contains_int(result) && return nothing
        return result
    catch e
        e isa NotImplementedError || e isa AlgorithmFailedError || rethrow()
        return nothing
    end
end

function integrate_solved(f, x; useQQBar, max_residue_degree, inverse_trig_depth)
    result = try_risch_integral(f, x; useQQBar, max_residue_degree, inverse_trig_depth)
    result !== nothing && return result
    rewritten = rewrite_inverse_remainder(f, x)
    if !isequal(Symbolics.unwrap(rewritten), Symbolics.unwrap(f))
        result = try_risch_integral(rewritten, x; useQQBar, max_residue_degree, inverse_trig_depth)
        result !== nothing && return result
    end
    result = integrate_circle_radical(rewritten, x; useQQBar, max_residue_degree, inverse_trig_depth)
    result !== nothing && return result
    if inverse_trig_depth < INVERSE_TRIG_MAX_DEPTH && contains_inverse_trig(rewritten)
        return integrate_inverse_trig(
            rewritten, x; useQQBar, max_residue_degree, inverse_trig_depth = inverse_trig_depth + 1
        )
    end
    return nothing
end

function rewrite_expanded_radicands(node)
    return map_expression(
        node, function (current)
            found = half_radical_power(current)
            found === nothing && return nothing
            base, power = found
            expanded = expand(base)
            isequal(Symbolics.unwrap(expanded), Symbolics.unwrap(base)) && return nothing
            return sqrt(expanded)^power
        end
    )
end

function rewrite_sqrt_quotients(node)
    return map_expression(
        node, function (current)
            found = half_radical_power(current)
            found === nothing && return nothing
            base, power = found
            base = Symbolics.unwrap(base)
            iscall(base) && operation(base) === (/) || return nothing
            numerator, denominator = arguments(base)
            rewritten = sqrt(numerator) / sqrt(denominator)
            return power == 1 ? rewritten : rewritten^power
        end
    )
end

function rewrite_hyperbolic_radical(node)
    return map_expression(
        node, function (current)
            z = tanh_square_argument_from_one_minus(current)
            z !== nothing && return sech(z)^2
            found = half_radical_power(current)
            found === nothing && return nothing
            base, power = found
            power == 1 || return nothing
            z = tanh_square_argument_from_one_minus(base)
            z !== nothing && return sech(z)
            if iscall(base) && operation(base) === (^)
                inner, exponent = arguments(base)
                if iscall(inner) && operation(inner) === sech && expanded_equal(exponent, 2)
                    return sech(only(arguments(inner)))
                end
            end
            return nothing
        end
    )
end

function tanh_square_argument_from_one_minus(node)
    node = Symbolics.unwrap(node)
    expanded = expand(node)
    # Match 1 - tanh(z)^2 and the factored form (1 - tanh(z))*(1 + tanh(z)).
    if iscall(node) && operation(node) === (*)
        args = arguments(node)
        length(args) == 2 || return factored_tanh_argument(expanded)
        left, right = args
        zleft = one_minus_tanh_argument(left)
        zright = one_plus_tanh_argument(right)
        if zleft !== nothing && zright !== nothing && isequal(zleft, zright)
            return zleft
        end
        zleft = one_minus_tanh_argument(right)
        zright = one_plus_tanh_argument(left)
        if zleft !== nothing && zright !== nothing && isequal(zleft, zright)
            return zleft
        end
    end
    return factored_tanh_argument(expanded)
end

function factored_tanh_argument(node)
    node = Symbolics.unwrap(node)
    # 1 - tanh(z)^2
    if iscall(node) && operation(node) === (+)
        terms = arguments(node)
        length(terms) == 2 || return nothing
        for (a, b) in ((terms[1], terms[2]), (terms[2], terms[1]))
            expanded_equal(a, 1) || continue
            iscall(b) && operation(b) === (*) || continue
            factors = arguments(b)
            length(factors) == 2 || continue
            coeff, power = factors
            expanded_equal(coeff, -1) || continue
            iscall(power) && operation(power) === (^) || continue
            base, exponent = arguments(power)
            expanded_equal(exponent, 2) || continue
            iscall(base) && operation(base) === tanh || continue
            return Symbolics.unwrap(only(arguments(base)))
        end
    end
    return nothing
end

function one_minus_tanh_argument(node)
    node = Symbolics.unwrap(node)
    iscall(node) && operation(node) === (+) || return nothing
    terms = arguments(node)
    length(terms) == 2 || return nothing
    for (a, b) in ((terms[1], terms[2]), (terms[2], terms[1]))
        expanded_equal(a, 1) || continue
        iscall(b) && operation(b) === (*) || continue
        factors = arguments(b)
        length(factors) == 2 || continue
        expanded_equal(factors[1], -1) || continue
        iscall(factors[2]) && operation(factors[2]) === tanh || continue
        return Symbolics.unwrap(only(arguments(factors[2])))
    end
    return nothing
end

function one_plus_tanh_argument(node)
    node = Symbolics.unwrap(node)
    iscall(node) && operation(node) === (+) || return nothing
    terms = arguments(node)
    length(terms) == 2 || return nothing
    for (a, b) in ((terms[1], terms[2]), (terms[2], terms[1]))
        expanded_equal(a, 1) || continue
        iscall(b) && operation(b) === tanh || continue
        return Symbolics.unwrap(only(arguments(b)))
    end
    return nothing
end

function rewrite_even_binomial_radical(node, x)
    return map_expression(
        node, function (current)
            found = half_radical_power(current)
            found === nothing && return nothing
            base, power = found
            power == 1 || return nothing
            expanded_equal(base, 1 - x^4) || return nothing
            return sqrt(1 - x^2) * sqrt(1 + x^2)
        end
    )
end

function rewrite_inverse_remainder(f, x)
    rewritten = Symbolics.unwrap(simplify(f; expand = true))
    rewritten = rewrite_expanded_radicands(rewritten)
    rewritten = rewrite_sqrt_quotients(rewritten)
    rewritten = rewrite_hyperbolic_radical(rewritten)
    rewritten = rewrite_even_binomial_radical(rewritten, x)
    rewritten = rewrite_expanded_radicands(rewritten)
    rewritten = Symbolics.unwrap(simplify(rewritten; expand = true))
    rewritten = rewrite_sqrt_quotients(rewritten)
    rewritten = rewrite_hyperbolic_radical(rewritten)
    rewritten = rewrite_even_binomial_radical(rewritten, x)
    return Symbolics.unwrap(simplify(rewritten))
end

function exact_constant_sqrt(value)
    rational = Rational{BigInt}(value)
    rational >= 0 || return sqrt(Num(rational))
    num, den = numerator(rational), denominator(rational)
    numroot, denroot = isqrt(num), isqrt(den)
    if numroot^2 == num && denroot^2 == den
        return Rational{BigInt}(numroot, denroot)
    end
    return sqrt(Num(rational))
end

function circle_radicand(node, x)
    found = half_radical_power(node)
    found === nothing && return nothing
    base, _ = found
    expanded = expand(base)
    # a + b x^2 with a > 0 and b < 0, written with rational coefficients.
    constant = 0 // 1
    quadratic = 0 // 1
    if SymbolicUtils.isconst(expanded) || expanded isa Number
        return nothing
    end
    terms = iscall(expanded) && operation(expanded) === (+) ? arguments(expanded) : (expanded,)
    for term in terms
        term = Symbolics.unwrap(term)
        if !depends_on_symbol(term, x)
            value = unwrap_const(term)
            value isa Union{Integer, Rational} || return nothing
            constant += Rational{BigInt}(value)
            continue
        end
        degree = monomial_degree(term, x)
        if degree == 2
            quadratic += 1
            continue
        end
        if iscall(term) && operation(term) === (*)
            coeff = 1 // 1
            power = 0
            for factor in arguments(term)
                if !depends_on_symbol(factor, x)
                    value = unwrap_const(factor)
                    value isa Union{Integer, Rational} || return nothing
                    coeff *= Rational{BigInt}(value)
                else
                    d = monomial_degree(factor, x)
                    d === nothing && return nothing
                    power += d
                end
            end
            power == 2 || return nothing
            quadratic += coeff
            continue
        end
        return nothing
    end
    constant > 0 && quadratic < 0 || return nothing
    return constant, quadratic
end

function collect_circle_radicands!(radicands, node, x)
    node = Symbolics.unwrap(node)
    found = circle_radicand(node, x)
    if found !== nothing && !any(existing -> existing == found, radicands)
        push!(radicands, found)
    end
    iscall(node) || return radicands
    for arg in arguments(node)
        collect_circle_radicands!(radicands, arg, x)
    end
    return radicands
end

function integrate_circle_radical(f, x; useQQBar, max_residue_degree, inverse_trig_depth)
    radicands = collect_circle_radicands!(Tuple{Rational{BigInt}, Rational{BigInt}}[], f, x)
    length(radicands) == 1 || return nothing
    constant, quadratic = only(radicands)
    # Keep the circle scale exact. `sqrt` of a rational is a Float64.
    scale = exact_constant_sqrt(constant / -quadratic)
    root_scale = exact_constant_sqrt(constant)
    th = fresh_inverse_trig_symbol()
    mapping_ready = substitute(
        f, Dict(x => Symbolics.unwrap(scale * sin(th))); fold = Val(false)
    )
    rewritten = map_expression(
        mapping_ready, function (current)
            found = half_radical_power(current)
            found === nothing && return nothing
            base, power = found
            target = constant + quadratic * (scale * sin(th))^2
            expanded_equal(base, target) || expanded_equal(expand(base), expand(target)) || return nothing
            return (root_scale * cos(th))^power
        end
    )
    rewritten = Symbolics.unwrap(simplify(rewritten))
    contains_inverse_trig(rewritten) && return nothing
    integrand = Symbolics.unwrap(simplify(rewritten * Symbolics.unwrap(scale * cos(th))))
    primitive = try_risch_integral(
        integrand, th; useQQBar, max_residue_degree, inverse_trig_depth
    )
    primitive === nothing && return nothing
    back = substitute(primitive, Dict(th => asin(x / scale)); fold = Val(false))
    return real_log_form(back)
end

function unique_inverse_atom(f)
    atoms = collect_inverse_trig_atoms(f)
    length(atoms) == 1 || return nothing
    return inverse_trig_atom(only(atoms)), only(atoms)
end

function integrate_by_inverse_substitution(f, x, kind; useQQBar, max_residue_degree, inverse_trig_depth)
    u = fresh_inverse_trig_symbol()
    data = substitution_data(kind, u)
    data === nothing && return nothing
    x_of_u, jacobian, inverse_of_x = data
    substituted = substitute(f, Dict(x => x_of_u, kind(x) => inverse_of_x); fold = Val(false))
    rewritten = rewrite_substituted_radicals(substituted, kind, u)
    contains_inverse_trig(rewritten) && return nothing
    integrand = rewritten * jacobian
    primitive = try_risch_integral(
        integrand, u; useQQBar, max_residue_degree, inverse_trig_depth
    )
    primitive === nothing && return nothing
    back = substitute(primitive, Dict(u => kind(x)); fold = Val(false))
    back = real_log_form(back)
    radicand = reciprocal_radical(kind, x)
    if radicand !== nothing
        parity = radical_exponent_sum(f, radicand, x)
        parity === nothing && return nothing
        isodd(parity) && return sign(x) * back
    end
    return back
end

function integrate_by_power_substitution(f, x, atom, arg; useQQBar, max_residue_degree, inverse_trig_depth)
    n = positive_monomial_power(arg, x)
    n === nothing && return nothing
    t = fresh_inverse_trig_symbol()
    jacobian = n * x^(n - 1)
    reduced = f / jacobian
    rewritten = rewrite_power_monomials(reduced, x, n, t)
    depends_on_symbol(rewritten, x) && return nothing
    primitive = integrate_solved(
        rewritten, t; useQQBar, max_residue_degree, inverse_trig_depth
    )
    primitive === nothing && return nothing
    return substitute(primitive, Dict(t => x^n); fold = Val(false))
end

function nested_radical_argument(arg, x)
    candidates = (
        sqrt(1 + x) - sqrt(x),
        sqrt(x + 1) - sqrt(x),
        1 / (sqrt(1 + x) + sqrt(x)),
        1 / (sqrt(x + 1) + sqrt(x)),
    )
    return any(
        candidate -> isequal(Symbolics.unwrap(arg), Symbolics.unwrap(candidate)) ||
            expanded_equal(arg, candidate), candidates
    )
end

function integrate_nested_radical_asin(f, x, atom; useQQBar, max_residue_degree, inverse_trig_depth)
    op, arg = inverse_trig_atom(atom)
    op === asin || return nothing
    nested_radical_argument(arg, x) || return nothing
    isequal(Symbolics.unwrap(f), Symbolics.unwrap(atom)) || return nothing
    g = fresh_inverse_trig_symbol()
    # g = sqrt(1+x) - sqrt(x) inverts to x = (1 - g^2)^2 / (4 g^2) for x >= 0.
    x_of_g = (1 - g^2)^2 / (4 * g^2)
    jacobian = Symbolics.derivative(x_of_g, g)
    integrand = asin(g) * jacobian
    primitive = integrate_solved(
        integrand, g; useQQBar, max_residue_degree, inverse_trig_depth
    )
    primitive === nothing && return nothing
    return substitute(primitive, Dict(g => arg); fold = Val(false))
end

function semicircle_asin_integrand(f, x)
    target = asin(sqrt(1 - x^2)) / sqrt(1 - x^2)
    return expanded_equal(f, target) || isequal(Symbolics.unwrap(simplify(f)), Symbolics.unwrap(simplify(target)))
end

function integrate_semicircle_asin(f, x)
    semicircle_asin_integrand(f, x) || return nothing
    # asin(sqrt(1-x^2)) = acos(|x|). The continuous primitive on (-1, 1) is
    # -acos(|x|)^2/2 on x >= 0 and acos(|x|)^2/2 - (π/2)^2 on x < 0.
    w = asin(sqrt(1 - x^2))
    half_pi = Num(π) / 2
    return -sign(x) * w^2 / 2 - half_pi^2 * (1 - sign(x)) / 2
end

function inverse_power_factor(node, atom)
    node = Symbolics.unwrap(node)
    isequal(node, Symbolics.unwrap(atom)) && return node, 1
    iscall(node) && operation(node) === (^) || return nothing
    base, exponent = arguments(node)
    isequal(Symbolics.unwrap(base), Symbolics.unwrap(atom)) || return nothing
    degree = exact_integer_exponent(unwrap_const(exponent))
    degree !== nothing && degree >= 1 || return nothing
    return node, degree
end

function split_inverse_factor(f, atom)
    f = Symbolics.unwrap(f)
    powered = inverse_power_factor(f, atom)
    powered !== nothing && return powered[1], 1, powered[2]
    iscall(f) || return nothing
    op = operation(f)
    if op === (*)
        inverse_factors = Any[]
        other_factors = Any[]
        for factor in arguments(f)
            if contains_inverse_trig(factor)
                push!(inverse_factors, factor)
            else
                push!(other_factors, factor)
            end
        end
        length(inverse_factors) == 1 || return nothing
        powered = inverse_power_factor(only(inverse_factors), atom)
        powered === nothing && return nothing
        rest = isempty(other_factors) ? 1 : prod(Symbolics.unwrap.(other_factors))
        return powered[1], rest, powered[2]
    elseif op === (/)
        numerator, denominator = arguments(f)
        contains_inverse_trig(denominator) && return nothing
        powered_num = inverse_power_factor(numerator, atom)
        if powered_num !== nothing
            return powered_num[1], 1 / denominator, powered_num[2]
        end
        split = split_inverse_factor(numerator, atom)
        split === nothing && return nothing
        inverse_part, rest, degree = split
        return inverse_part, rest / denominator, degree
    end
    return nothing
end

function integrate_inverse_by_parts(f, x, atom; useQQBar, max_residue_degree, inverse_trig_depth)
    split = split_inverse_factor(f, atom)
    split === nothing && return nothing
    inverse_part, rest, _ = split
    rest_primitive = integrate_solved(
        rest, x; useQQBar, max_residue_degree, inverse_trig_depth
    )
    rest_primitive === nothing && return nothing
    derivative = Symbolics.derivative(inverse_part, x)
    remainder = rewrite_inverse_remainder(rest_primitive * derivative, x)
    remainder_primitive = integrate_solved(
        remainder, x; useQQBar, max_residue_degree, inverse_trig_depth
    )
    remainder_primitive === nothing && return nothing
    return inverse_part * rest_primitive - remainder_primitive
end

function integrate_inverse_trig_sum(f, x; useQQBar, max_residue_degree, inverse_trig_depth)
    iscall(f) && operation(f) === (+) || return nothing
    total = 0
    for term in arguments(f)
        primitive = try_risch_integral(
            term, x; useQQBar, max_residue_degree, inverse_trig_depth = inverse_trig_depth + 1
        )
        if primitive === nothing && contains_inverse_trig(term)
            primitive = integrate_inverse_trig(
                term, x; useQQBar, max_residue_degree, inverse_trig_depth = inverse_trig_depth + 1
            )
        end
        primitive === nothing && return nothing
        total += primitive
    end
    return total
end

"""
    integrate_inverse_trig(f, x; useQQBar, max_residue_degree, inverse_trig_depth=0)

Integrate an integrand that contains `asin`, `acos`, `asec` or `acsc`. Returns
`nothing` when the inverse-trigonometric fallback does not apply.
"""
function integrate_inverse_trig(
        f, x; useQQBar = false, max_residue_degree = 4, inverse_trig_depth = 0
    )
    inverse_trig_depth > INVERSE_TRIG_MAX_DEPTH && return nothing
    SymbolicUtils.issym(x) || return nothing
    f = Symbolics.unwrap(f)
    x = Symbolics.unwrap(x)
    contains_inverse_trig(f) || return nothing

    summed = integrate_inverse_trig_sum(
        f, x; useQQBar, max_residue_degree, inverse_trig_depth
    )
    summed !== nothing && return real_log_form(summed)

    unique = unique_inverse_atom(f)
    if unique !== nothing
        (kind, arg), atom = unique
        powered = integrate_by_power_substitution(
            f, x, atom, arg; useQQBar, max_residue_degree, inverse_trig_depth
        )
        powered !== nothing && return real_log_form(powered)
        if isequal(arg, x)
            substituted = integrate_by_inverse_substitution(
                f, x, kind; useQQBar, max_residue_degree, inverse_trig_depth
            )
            substituted !== nothing && return substituted
        end
        nested = integrate_nested_radical_asin(
            f, x, atom; useQQBar, max_residue_degree, inverse_trig_depth
        )
        nested !== nothing && return real_log_form(nested)
        identity = integrate_semicircle_asin(f, x)
        identity !== nothing && return Symbolics.unwrap(identity)
        parts = integrate_inverse_by_parts(
            f, x, atom; useQQBar, max_residue_degree, inverse_trig_depth
        )
        parts !== nothing && return real_log_form(parts)
    end
    return nothing
end
