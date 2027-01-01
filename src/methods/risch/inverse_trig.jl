# Inverse trigonometric integrands are elementary over a quadratic radical, but
# they are outside the transcendental tower built by `analyze_expr`. The methods
# below rewrite a single inverse-trigonometric atom by substitution or one
# integration-by-parts step, then hand the transformed integrand back to Risch.

const INVERSE_TRIG_MAX_DEPTH = 8
const INVERSE_TRIG_OPS = (asin, acos, asec, acsc)

is_inverse_trig_op(op) = any(allowed -> op === allowed, INVERSE_TRIG_OPS)

fresh_inverse_trig_symbol() = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:itrig); type = Real)

function expanded_equal(a, b)
    return isequal(a, b) || iszero(Num(simplify(a - b; expand = true)))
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

contains_inverse_trig(node) = SymbolicUtils.query(node -> inverse_trig_atom(node) !== nothing, node)

depends_on_symbol(node, x) = SymbolicUtils.query(isequal(x), node)

function half_radical_power(node)
    found = radical_power(node)
    found === nothing && return nothing
    base, power = found
    denominator(power) == 2 || return nothing
    n = numerator(power)
    -typemax(Int) <= n <= typemax(Int) || return nothing
    return base, Int(n)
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
            SymbolicUtils.symtype(arg) <: Real || return nothing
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
    return map_expression(
        node, function (current)
            degree = monomial_degree(current, x)
            degree === nothing && return nothing
            quotient, remainder = divrem(degree, n)
            return t^quotient * x^remainder
        end
    )
end

function rewritten_radical_base(base, kind, u)
    if kind === asin || kind === acos
        v = kind === asin ? sin(u) : cos(u)
        expanded_equal(base, 1 - v^2) && return kind === asin ? cos(u) : sin(u)
        for sign in (-1, 1)
            expanded_equal(base, 1 + sign * v) || continue
            if kind === asin
                return cos(u / 2) + sign * sin(u / 2)
            end
            return sqrt(2) * (sign < 0 ? sin(u / 2) : cos(u / 2))
        end
    else
        v = kind === asec ? sec(u) : csc(u)
        expanded_equal(base, v^2 - 1) && return kind === asec ? tan(u) : cot(u)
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

function try_risch_integral(f, x; useQQBar, max_residue_degree)
    f = Symbolics.unwrap(f)
    x = Symbolics.unwrap(x)
    if f isa Number
        return f * x
    end
    try
        result = integrate_risch(
            f, x; useQQBar, max_radical_residue_degree = max_residue_degree,
            catchNotImplementedError = false, catchAlgorithmFailedError = false,
            inverse_trig_depth = INVERSE_TRIG_MAX_DEPTH + 1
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
    result = try_risch_integral(f, x; useQQBar, max_residue_degree)
    result !== nothing && return result
    rewritten = rewrite_inverse_remainder(f, x)
    if !isequal(Symbolics.unwrap(rewritten), Symbolics.unwrap(f))
        result = try_risch_integral(rewritten, x; useQQBar, max_residue_degree)
        result !== nothing && return result
    end
    result = integrate_circle_radical(rewritten, x; useQQBar, max_residue_degree)
    result !== nothing && return result
    if inverse_trig_depth < INVERSE_TRIG_MAX_DEPTH && contains_inverse_trig(rewritten)
        return integrate_inverse_trig(
            rewritten, x; useQQBar, max_residue_degree, inverse_trig_depth = inverse_trig_depth + 1
        )
    end
    return nothing
end

function complementary_tanh(node)
    iscall(node) && operation(node) in (+, *) || return nothing
    z = Ref{Union{Nothing, typeof(node)}}(nothing)
    SymbolicUtils.query(node) do current
        iscall(current) && operation(current) === tanh || return false
        expanded_equal(node, 1 - current^2) || return false
        z[] = only(arguments(current))
        return true
    end
    return z[]
end

function real_half_radical_bases(expr, x)
    x = Symbolics.unwrap(x)
    bases = typeof(x)[]
    SymbolicUtils.query(Symbolics.unwrap(expr)) do node
        found = half_radical_power(node)
        found === nothing && return false
        base = found[1]
        !SymbolicUtils.isconst(base) && depends_on_symbol(base, x) && push!(bases, base)
        return false
    end
    return bases
end

function split_radical_quotient(base, power, x, z, domain_bases)
    iscall(base) && operation(base) === (/) || return nothing
    top, bottom = arguments(base)
    top = Symbolics.unwrap(expand(top))
    bottom = Symbolics.unwrap(expand(bottom))
    safe = is_strictly_positive_radicand(top, x, z) || is_strictly_positive_radicand(bottom, x, z)
    if !safe
        neg_top = Symbolics.unwrap(expand(-top))
        neg_bottom = Symbolics.unwrap(expand(-bottom))
        if is_strictly_positive_radicand(neg_top, x, z) || is_strictly_positive_radicand(neg_bottom, x, z)
            top, bottom = neg_top, neg_bottom
            safe = true
        end
    end
    safe = safe || is_nonnegative_radicand(bottom, x, z) ||
        any(rad -> expanded_equal(bottom, rad), domain_bases)
    safe || return nothing
    return (sqrt(top) / sqrt(bottom))^power
end

function rewrite_inverse_remainder(f, x; domain_bases = real_half_radical_bases(f, x))
    x = Symbolics.unwrap(x)
    _, z = polynomial_ring(Nemo.QQ, :z)
    expanded = simplify(f; expand = true)
    rewritten = map_expression(
        expanded, function (node)
            z_tanh = complementary_tanh(node)
            z_tanh !== nothing && return sech(z_tanh)^2
            found = half_radical_power(node)
            found === nothing && return nothing
            base, power = found
            z_tanh = complementary_tanh(base)
            z_tanh !== nothing && return sech(z_tanh)^power
            expanded_equal(base, 1 - x^4) && power == 1 &&
                return sqrt(1 - x^2) * sqrt(1 + x^2)
            return split_radical_quotient(base, power, x, z, domain_bases)
        end
    )
    return simplify(rewritten)
end

function integrate_circle_radical(f, x; useQQBar, max_residue_degree)
    scope = try
        quadratic_radical_scope(f, x)
    catch e
        e isa NotImplementedError || rethrow()
        nothing
    end
    scope === nothing && return nothing
    (; radicals, a, center, vertex) = scope
    iszero(center) && a < 0 && vertex > 0 || return nothing
    field = algebraic_closure(Nemo.QQ)
    scale, root_scale = map((vertex / -a, vertex)) do value
        exact = rationalize_if_possible(sqrt(field(value)))
        return exact isa Rational ? exact : Symbolics.unwrap(sqrt(Num(value)))
    end
    th = fresh_inverse_trig_symbol()
    replacements = Dict(x => scale * sin(th))
    for (radical, (_, exponent)) in radicals
        replacements[radical] = (root_scale * cos(th))^Int(numerator(exponent))
    end
    rewritten = substitute(scope.f, replacements; fold = Val(false))
    rewritten = Symbolics.unwrap(simplify(rewritten))
    contains_inverse_trig(rewritten) && return nothing
    integrand = Symbolics.unwrap(simplify(rewritten * Symbolics.unwrap(scale * cos(th))))
    primitive = try_risch_integral(integrand, th; useQQBar, max_residue_degree)
    primitive === nothing && return nothing
    back = substitute(primitive, Dict(th => asin(x / scale)); fold = Val(false))
    return real_log_form(back)
end

function unique_inverse_atom(f)
    atom = Ref{Union{Nothing, typeof(f)}}(nothing)
    multiple = SymbolicUtils.query(f) do node
        inverse_trig_atom(node) === nothing && return false
        atom[] === nothing && (atom[] = node)
        return !isequal(atom[], node)
    end
    (multiple || atom[] === nothing) && return nothing
    return inverse_trig_atom(atom[]), atom[]
end

function integrate_by_inverse_substitution(f, x, kind; useQQBar, max_residue_degree)
    u = fresh_inverse_trig_symbol()
    data = substitution_data(kind, u)
    data === nothing && return nothing
    x_of_u, jacobian, inverse_of_x = data
    substituted = substitute(f, Dict(x => x_of_u, kind(x) => inverse_of_x); fold = Val(false))
    rewritten = rewrite_substituted_radicals(substituted, kind, u)
    contains_inverse_trig(rewritten) && return nothing
    integrand = rewritten * jacobian
    primitive = try_risch_integral(integrand, u; useQQBar, max_residue_degree)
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

function integrate_nested_radical_asin(f, x, atom; useQQBar, max_residue_degree, inverse_trig_depth)
    op, arg = inverse_trig_atom(atom)
    op === asin || return nothing
    (
        expanded_equal(arg, sqrt(1 + x) - sqrt(x)) ||
            expanded_equal(arg, inv(sqrt(1 + x) + sqrt(x)))
    ) || return nothing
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

function split_inverse_factor(f, atom)
    factors = Tuple{typeof(f), Bool}[]
    scalar = substitution_factors!(factors, f)
    scalar === nothing && return nothing
    inverse_part = nothing
    rest = scalar
    for (factor, inverted) in factors
        if contains_inverse_trig(factor)
            inverted && return nothing
            inverse_part === nothing || return nothing
            degree = isequal(factor, atom) ? 1 : monomial_degree(factor, atom)
            degree !== nothing && degree > 0 || return nothing
            inverse_part = factor
        else
            rest = inverted ? rest / factor : rest * factor
        end
    end
    inverse_part === nothing && return nothing
    return inverse_part, rest
end

function integrate_inverse_by_parts(f, x, atom; useQQBar, max_residue_degree, inverse_trig_depth)
    split = split_inverse_factor(f, atom)
    split === nothing && return nothing
    inverse_part, rest = split
    rest_primitive = integrate_solved(
        rest, x; useQQBar, max_residue_degree, inverse_trig_depth
    )
    rest_primitive === nothing && return nothing
    derivative = Symbolics.derivative(inverse_part, x)
    remainder = rewrite_inverse_remainder(
        rest_primitive * derivative, x; domain_bases = real_half_radical_bases(f, x)
    )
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
        primitive = try_risch_integral(term, x; useQQBar, max_residue_degree)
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
    summed !== nothing && return summed

    unique = unique_inverse_atom(f)
    if unique !== nothing
        (kind, arg), atom = unique
        powered = integrate_by_power_substitution(
            f, x, atom, arg; useQQBar, max_residue_degree, inverse_trig_depth
        )
        powered !== nothing && return real_log_form(powered)
        if isequal(arg, x)
            substituted = integrate_by_inverse_substitution(
                f, x, kind; useQQBar, max_residue_degree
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
