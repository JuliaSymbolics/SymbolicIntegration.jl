# Rationalizing substitutions for nested radicals in `RischMethod`.

function nested_radical_info(f)
    iscall(f) || return nothing
    op, args = operation(f), arguments(f)
    if op === sqrt && length(args) == 1
        return args[1], Rational{BigInt}(1, 2)
    elseif op === cbrt && length(args) == 1
        return args[1], Rational{BigInt}(1, 3)
    elseif op === (^) && length(args) == 2
        p = unwrap_const(args[2])
        p isa Rational && !isone(denominator(p)) && isfinite(p) &&
            return args[1], Rational{BigInt}(p)
    end
    return nothing
end

function nested_radical_root(radicand, q::Int)
    q == 2 && return sqrt(radicand)
    q == 3 && return cbrt(radicand)
    isodd(q) && return sign(radicand) * abs(radicand)^(1 // q)
    return radicand^(1 // q)
end

function is_exact_rational_const(node)
    c = unwrap_const(node)
    return c isa Union{Integer, Rational} && !(c isa Bool) && isfinite(c)
end

function is_algebraic_radical_expr(f::T, x, seen = IdDict{T, Bool}())::Bool where {T}
    c = unwrap_const(f)
    c isa Union{Integer, Rational} && !(c isa Bool) && return isfinite(c)
    isequal(f, x) && return true
    iscall(f) || return false
    return get!(seen, f) do
        op, args = operation(f), arguments(f)
        if op in (+, *, /)
            for arg in args
                is_algebraic_radical_expr(arg, x, seen) || return false
            end
            return true
        elseif op === (^) && length(args) == 2
            p = unwrap_const(args[2])
            (p isa Integer && !(p isa Bool)) || (p isa Rational && isfinite(p)) ||
                return false
            return is_algebraic_radical_expr(args[1], x, seen)
        elseif (op === sqrt || op === cbrt) && length(args) == 1
            return is_algebraic_radical_expr(args[1], x, seen)
        end
        return false
    end
end

expr_depends_on(f, x) = SymbolicUtils.query(node -> isequal(node, x), f)

function first_nested_match(predicate, f::T, seen = IdDict{T, Union{Nothing, T}}()) where {T}
    iscall(f) || return nothing
    return get!(seen, f) do
        info = nested_radical_info(f)
        info !== nothing && predicate(info) && return f
        # The arguments include powers represented by exponents in an AddMul node.
        for arg in arguments(f)
            child = first_nested_match(predicate, arg, seen)
            child === nothing || return child
        end
        return nothing
    end
end

contains_any_radical(f::T, x, seen = IdDict{T, Union{Nothing, T}}()) where {T} =
    first_nested_match(info -> expr_depends_on(info[1], x), f, seen) !== nothing

function contains_nested_radical(f::T, x) where {T}
    seen = IdDict{T, Union{Nothing, T}}()
    return first_nested_match(info -> contains_any_radical(info[1], x, seen), f) !== nothing
end

function flatten_nested_fractional_power(term)
    iscall(term) && operation(term) === (^) || return nothing
    base, power = arguments(term)
    e_out = unwrap_const(power)
    e_out isa Rational && isfinite(e_out) || return nothing
    inner = nested_radical_info(base)
    inner === nothing && return nothing
    radicand, e_in = inner
    # (radicand^(1//q))^(p//r) == radicand^(p//(q*r)) on the real domain.
    isone(numerator(e_in)) || return nothing
    combined = big(e_in) * big(e_out)
    isfinite(combined) || return nothing
    return branch_preserving_power(radicand, combined)
end

# Keep explicitly shaped constant terms (such as algebraic_real/algebraic_imag) intact.
function _nested_subst_filter(node)
    return SymbolicUtils.default_substitute_filter(node) && !all(SymbolicUtils.isconst, arguments(node))
end

# Flattens nested fractional powers such as sqrt(1 - x^2)^(-9//4) -> (1 - x^2)^(-9//8)
# and applies a monomial derivative substitution when the result has the form
# c * (a*x^k + b)^(p//q) * x^(k-1).
function try_flattened_power_substitution(f, x; max_residue_degree::Integer)
    flattened = radical_postwalk(flatten_nested_fractional_power, f)
    isequal(flattened, f) && return nothing

    # Reuse the existing rational/linear radical path if flattening eliminated nesting.
    result = integrate_linear_radicals(flattened, x; max_residue_degree)
    result !== nothing && return result

    iscall(flattened) && operation(flattened) in (*, /) || return nothing
    factors = Tuple{typeof(x), Bool}[]
    scalar = substitution_factors!(factors, flattened)
    (scalar === nothing || length(factors) != 2) && return nothing

    for i in 1:2
        radical, inverse = factors[i]
        other, other_inv = factors[3 - i]
        info = nested_radical_info(radical)
        info === nothing && continue
        radicand, exponent = info
        iscall(radicand) || continue
        monomial = match_monomial_derivative(radicand, other, other_inv, x)
        monomial isa Rational{BigInt} || continue
        result = integrate_substituted_radical(
            radical, radicand, inverse, scalar / monomial, x; max_residue_degree
        )
        result === nothing || return result
    end
    return nothing
end

# Collects innermost radicals (radicals whose radicand depends on x and contains no radical).
function collect_innermost_radicals!(
        radicals, f::T, x, seen = IdDict{T, Nothing}(), matches = IdDict{T, Union{Nothing, T}}()
    ) where {T}
    iscall(f) || return nothing
    haskey(seen, f) && return nothing
    seen[f] = nothing
    info = nested_radical_info(f)
    if info !== nothing
        radicand, exponent = info
        if !contains_any_radical(radicand, x, matches) && expr_depends_on(radicand, x)
            radicals[f] = (radicand, exponent)
            return nothing
        end
    end
    for arg in arguments(f)
        collect_innermost_radicals!(radicals, arg, x, seen, matches)
    end
    return nothing
end

# Safe rational-function integration in one variable over QQ.
function integrate_univariate_rational(f, x; max_residue_degree::Integer)
    _, u = polynomial_ring(Nemo.QQ, :u)
    rational = try
        transform_symtree_to_mpoly(unwrap_const(f), [x], [u]) // one(u)
    catch
        return nothing
    end
    iszero(denominator(rational)) && return nothing
    terms = IntegrateRationalFunction(rational; max_residue_degree)
    return subst_tower(terms, [x]; real_logs = true)
end

# When all innermost radicals share one affine radicand a*x + b (a, b ∈ Q, a != 0),
# substitute u = (a*x + b)^(1/q) to reduce the radical nesting depth by one.
function try_inner_linear_radical(f, x; max_residue_degree::Integer, depth::Int)
    radicals = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_innermost_radicals!(radicals, f, x)
    isempty(radicals) && return nothing

    radicand, _ = first(values(radicals))
    affine = Symbolics.linear_expansion(radicand, x)
    slope, intercept, linear = affine
    a, b = unwrap_const(slope), unwrap_const(intercept)
    linear && is_exact_rational_const(a) && is_exact_rational_const(b) || return nothing
    iszero(a) && return nothing
    a, b = Rational{BigInt}(a), Rational{BigInt}(b)

    for (_, (base, _)) in radicals
        if !isequal(base, radicand) && !isequal(Symbolics.linear_expansion(base, x), affine)
            return nothing
        end
    end

    q = foldl(lcm, (denominator(exp) for (_, exp) in values(radicals)))
    q <= typemax(Int) || return nothing
    q = Int(q)
    u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = SymbolicUtils.shape(x))
    replacements = Dict(x => (u^q - b) / a)
    for (rad, (_, exp)) in radicals
        power = numerator(q * exp)
        -typemax(Int) <= power <= typemax(Int) || return nothing
        replacements[rad] = u^Int(power)
    end
    transformed = substitute(f, replacements; fold = Val(true)) * (q / a) * u^(q - 1)
    # After peeling an even root, the new variable u is nonnegative on the real domain.
    integral = integrate_nested_step(
        transformed, u; max_residue_degree, depth = depth - 1, nonneg_x = iseven(q)
    )
    integral === nothing && return nothing
    root = nested_radical_root(radicand, q)
    return substitute(integral, Dict(u => root); fold = Val(false), filterer = _nested_subst_filter)
end

# Matches a*x^(2k) + b with a, b ∈ Q, a > 0, b > 0, sqrt(a) ∈ Q, k ∈ (1, 2).
function match_even_binomial(radicand, x)
    _, z = polynomial_ring(Nemo.QQ, :z)
    p = try
        transform_symtree_to_mpoly(unwrap_const(radicand), [x], [z]) // one(z)
    catch
        return nothing
    end
    isone(denominator(p)) || return nothing
    poly = numerator(p)
    d = degree(poly)
    (d == 2 || d == 4) || return nothing
    for i in 1:(d - 1)
        iszero(coeff(poly, i)) || return nothing
    end
    a = Rational{BigInt}(coeff(poly, d))
    b = Rational{BigInt}(coeff(poly, 0))
    a > 0 && b > 0 || return nothing
    s = rationalize_if_possible(sqrt(algebraic_closure(Nemo.QQ)(a)))
    s isa Rational || return nothing
    return (; k = d ÷ 2, a, b, s)
end

# Checks whether `inner` equals R + σ * s * x^k as a polynomial in (x, R).
function is_binomial_euler_combo(inner, x, rad, root_sym, k, s, σ)
    _, z = polynomial_ring(Nemo.QQ, [:x, :r])
    zx, zr = z[1], z[2]
    p = try
        sub = substitute(inner, Dict{Any, Any}(rad => root_sym); fold = Val(false), filterer = _nested_subst_filter)
        transform_symtree_to_mpoly(unwrap_const(sub), [x, root_sym], [zx, zr]) // one(zx)
    catch
        return false
    end
    return isone(denominator(p)) && numerator(p) == zr + σ * s * zx^k
end

function find_binomial_euler_sign(f, x, rad, root_sym, k, s)
    sign = Ref(0)
    first_nested_match(f) do (inner, _)
        for σ in (1, -1)
            if is_binomial_euler_combo(inner, x, rad, root_sym, k, s, σ)
                sign[] = σ
                return true
            end
        end
        return false
    end
    return sign[]
end

function binomial_euler_parameter(v, b)
    r = sqrt(v^2 + b)
    return v < 0 ? b / (r - v) : r + v
end

@register_symbolic binomial_euler_parameter(v, b)

@register_derivative binomial_euler_parameter(v, b) 1 binomial_euler_parameter(v, b) / sqrt(v^2 + b)
@register_derivative binomial_euler_parameter(v, b) 2 inv(2sqrt(v^2 + b))

# Euler substitution u = sqrt(a*x^(2k) + b) + σ*sqrt(a)*x^k for k ∈ {1, 2}.
# For k = 1, x = σ*(u - b/u)/(2*s) eliminates the inner radical directly.
# For k = 2, σ = -1, z = x / sqrt(u) rationalizes integrands of the form
# g(z) / (sqrt(u) * (a*x^4 + b)) on all of R.
function try_binomial_euler_inner(f, x; max_residue_degree::Integer, depth::Int)
    radicals = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_innermost_radicals!(radicals, f, x)
    length(radicals) == 1 || return nothing
    rad, (radicand, exp) = first(radicals)
    denominator(exp) == 2 && numerator(exp) == 1 || return nothing
    match = match_even_binomial(radicand, x)
    match === nothing && return nothing
    (; k, b, s) = match

    sh = SymbolicUtils.shape(x)
    root_sym = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:r); type = Real, shape = sh)
    σ = find_binomial_euler_sign(f, x, rad, root_sym, k, s)
    σ == 0 && return nothing

    if k == 1
        u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = sh)
        x_of_u = σ * (u - b / u) / (2 * s)
        r_of_u = (u + b / u) / 2
        dx_du = σ * (1 + b / u^2) / (2 * s)
        # Replace the inner combination R + σ*s*x directly with u to collapse the nesting.
        f1 = radical_postwalk(f, maketerm) do node
            iscall(node) || return nothing
            info = nested_radical_info(node)
            info === nothing && return nothing
            is_binomial_euler_combo(info[1], x, rad, root_sym, k, s, σ) || return nothing
            return nested_radical_root(u, Int(denominator(info[2])))^Int(numerator(info[2]))
        end
        replacements = Dict(rad => r_of_u, x => x_of_u)
        transformed = substitute(f1, replacements; fold = Val(true)) * dx_du
        integral = integrate_nested_step(
            transformed, u; max_residue_degree, depth = depth - 1, nonneg_x = true
        )
        integral === nothing && return nothing
        u_expr = SymbolicUtils.term(binomial_euler_parameter, σ * s * x, b; type = Real, shape = sh)
        return substitute(integral, Dict(u => u_expr); fold = Val(false), filterer = _nested_subst_filter)
    elseif k == 2 && σ == -1
        # z = x / sqrt(u), where u = sqrt(a*x^4 + b) - s*x^2 > 0 on all of R.
        # Exact identities: u^2 = b / (2*s*z^2 + 1), R = b*(s*z^2 + 1)/(u*(2*s*z^2 + 1)),
        # x = z * sqrt(u), dx = (s*z^2 + 1) * u^(5/2) / b dz.
        z = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:z); type = Real, shape = sh)
        u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = sh)
        sq = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:sq); type = Real, shape = sh)
        # Substitute inner combination sqrt(R - s*x^2) => sq, R => ..., x => z * sq
        f1 = radical_postwalk(f, maketerm) do node
            iscall(node) || return nothing
            info = nested_radical_info(node)
            info === nothing && return nothing
            is_binomial_euler_combo(info[1], x, rad, root_sym, k, s, σ) || return nothing
            denominator(info[2]) == 2 || return nothing
            return sq^Int(numerator(info[2]))
        end
        u_sq = b / (2 * s * z^2 + 1)
        r_expr = b * (s * z^2 + 1) / (u * (2 * s * z^2 + 1))
        dx_dz = (s * z^2 + 1) * u^2 * sq / b
        transformed = substitute(f1, Dict(rad => r_expr, x => z * sq); fold = Val(true)) * dx_dz
        reduced = transformed
        for _ in 1:6
            next = simplify(
                substitute(
                    reduced,
                    Dict{Any, Any}(sq^2 => u, u^2 => u_sq, sq^4 => u_sq, u^4 => u_sq^2);
                    fold = Val(true)
                );
                expand = true
            )
            isequal(next, reduced) && break
            reduced = next
        end
        (expr_depends_on(reduced, u) || expr_depends_on(reduced, sq)) && return nothing
        integral = integrate_univariate_rational(reduced, z; max_residue_degree)
        integral === nothing && return nothing
        z_expr = x * sqrt((sqrt(radicand) + s * x^2) / b)
        return substitute(integral, Dict(z => z_expr); fold = Val(false), filterer = _nested_subst_filter)
    end
    return nothing
end

# Replaces x => 1/w when x occurs only in negative powers (i.e. as 1/x).
function try_reciprocal_radical_substitution(f, x; max_residue_degree::Integer, depth::Int)
    w = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:w); type = Real, shape = SymbolicUtils.shape(x))
    # Check whether replacing 1/x by w removes x entirely.
    inv_x = 1 / x
    replaced = substitute(f, Dict(inv_x => w); fold = Val(false), filterer = _nested_subst_filter)
    isequal(replaced, f) && return nothing
    expr_depends_on(replaced, x) && return nothing
    transformed = -replaced / w^2
    integral = integrate_nested_step(
        transformed, w; max_residue_degree, depth = depth - 1, nonneg_x = false
    )
    integral === nothing && return nothing
    return substitute(integral, Dict(w => inv_x); fold = Val(false), filterer = _nested_subst_filter)
end

# Handles nested square roots S = sqrt(p(x) + σ*sqrt(q(x))) where deg(p) <= 1, deg(q) == 2,
# and p(x)^2 - q(x) = A * x^2 (so the quadratic equation in x from (s^2 - p(x))^2 = q(x)
# has discriminant s^2 * (α*s^2 + β)).
function try_linear_plus_quadratic_radical(f, x; max_residue_degree::Integer, nonneg_x::Bool)
    nonneg_x || return nothing
    inner = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_innermost_radicals!(inner, f, x)
    length(inner) == 1 || return nothing
    q_node, (q_radicand, q_exp) = first(inner)
    s_node = first_nested_match(f) do info
        info[2] == 1 // 2 && expr_depends_on(info[1], q_node)
    end
    s_node === nothing && return nothing
    s_radicand = nested_radical_info(s_node)[1]
    denominator(q_exp) == 2 && numerator(q_exp) == 1 || return nothing

    _, z = polynomial_ring(Nemo.QQ, :z)
    q_frac = try
        transform_symtree_to_mpoly(unwrap_const(q_radicand), [x], [z]) // one(z)
    catch
        return nothing
    end
    isone(denominator(q_frac)) && degree(numerator(q_frac)) == 2 || return nothing
    qcs = collect(coefficients(numerator(q_frac)))
    q0, q1, q2 = Rational{BigInt}(qcs[1]), Rational{BigInt}(qcs[2]), Rational{BigInt}(qcs[3])

    sh = SymbolicUtils.shape(x)
    r_sym = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:r); type = Real, shape = sh)
    _, xr = polynomial_ring(Nemo.QQ, [:x, :r])
    zx, zr = xr[1], xr[2]
    lin_frac = try
        sub = substitute(s_radicand, Dict{Any, Any}(q_node => r_sym); fold = Val(false))
        transform_symtree_to_mpoly(unwrap_const(sub), [x, r_sym], [zx, zr]) // one(zx)
    catch
        return nothing
    end
    isone(denominator(lin_frac)) || return nothing
    lin_poly = numerator(lin_frac)
    degree(lin_poly, zr) == 1 || return nothing
    σ_coeff = coeff(lin_poly, [0, 1])
    (σ_coeff == 1 || σ_coeff == -1) || return nothing
    σ = σ_coeff == 1 ? 1 : -1
    p_poly = lin_poly - σ * zr
    degree(p_poly, zx) <= 1 || return nothing
    p0 = Rational{BigInt}(coeff(p_poly, [0, 0]))
    p1 = Rational{BigInt}(coeff(p_poly, [1, 0]))
    p_poly == p0 + p1 * zx || return nothing

    # Check A*x^2 - 2*p1*s^2*x + (s^4 - 2*p0*s^2) = 0
    A = p1^2 - q2
    iszero(2 * p0 * p1 - q1) && iszero(p0^2 - q0) || return nothing
    iszero(A) && return nothing

    # Discriminant/4 = s^2 * (q2*s^2 + 2*p0*A)
    α = q2
    β = 2 * p0 * A
    # Verify: A*x - p1*s^2 = ε*s*r. For A < 0, p1 >= 0, x >= 0: LHS <= 0, so ε = -1.
    ε = if nonneg_x && A < 0 && p1 >= 0
        -1
    elseif nonneg_x && A > 0 && p1 <= 0
        1
    else
        return nothing
    end

    s = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:s); type = Real, shape = sh)
    r = sqrt(α * s^2 + β)
    x_of_s = (p1 * s^2 + ε * s * r) / A
    q_of_s = σ * (s^2 - p1 * x_of_s - p0)
    jacobian = (2 * p1 * s + ε * (2 * α * s^2 + β) / r) / A
    transformed = substitute(
        f, Dict(x => x_of_s, s_node => s, q_node => q_of_s); fold = Val(true)
    ) * jacobian
    integral = integrate_quadratic_radicals(transformed, s; max_residue_degree, nested = true)
    integral === nothing && return nothing
    return substitute(integral, Dict(s => s_node); fold = Val(false), filterer = _nested_subst_filter)
end

function integrate_nested_step(
        f, x; max_residue_degree::Integer, depth::Int, nonneg_x::Bool
    )
    depth < 0 && return nothing
    if !contains_any_radical(f, x)
        return integrate_univariate_rational(f, x; max_residue_degree)
    end
    result = integrate_linear_radicals(f, x; max_residue_degree)
    result !== nothing && return result
    depth == 0 && return nothing

    result = integrate_quadratic_radicals(f, x; max_residue_degree, nested = true)
    result !== nothing && return result

    result = try_inner_linear_radical(f, x; max_residue_degree, depth)
    result !== nothing && return result

    result = try_binomial_euler_inner(f, x; max_residue_degree, depth)
    result !== nothing && return result

    return try_linear_plus_quadratic_radical(f, x; max_residue_degree, nonneg_x)
end

function integrate_nested_radicals(f, x; max_residue_degree::Integer)
    SymbolicUtils.issym(x) || return nothing
    is_algebraic_radical_expr(f, x) || return nothing
    f = normalize_radical_integer_powers(f)
    contains_nested_radical(f, x) || return nothing

    result = try_flattened_power_substitution(f, x; max_residue_degree)
    result !== nothing && return result

    result = try_reciprocal_radical_substitution(f, x; max_residue_degree, depth = 3)
    result !== nothing && return result

    result = try_inner_linear_radical(f, x; max_residue_degree, depth = 3)
    result !== nothing && return result

    return try_binomial_euler_inner(f, x; max_residue_degree, depth = 3)
end
