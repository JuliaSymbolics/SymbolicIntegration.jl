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

function is_algebraic_radical_expr(f, x, seen = IdDict{Any, Bool}())::Bool
    f = unwrap_const(f)
    f isa Union{Integer, Rational} && !(f isa Bool) && return isfinite(f)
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

function expr_depends_on(f, x, seen = IdDict{Any, Bool}())
    f = unwrap_const(f)
    isequal(f, x) && return true
    iscall(f) || return false
    return get!(seen, f) do
        return any(arg -> expr_depends_on(arg, x, seen), arguments(f))
    end
end

function contains_any_radical(f, x, seen = IdDict{Any, Bool}())
    f = unwrap_const(f)
    iscall(f) || return false
    return get!(seen, f) do
        info = nested_radical_info(f)
        if info !== nothing && expr_depends_on(info[1], x)
            return true
        end
        return any(arg -> contains_any_radical(arg, x, seen), arguments(f))
    end
end

function contains_nested_radical(f, x, seen = IdDict{Any, Bool}())
    f = unwrap_const(f)
    iscall(f) || return false
    return get!(seen, f) do
        info = nested_radical_info(f)
        if info !== nothing && contains_any_radical(info[1], x)
            return true
        end
        return any(arg -> contains_nested_radical(arg, x, seen), arguments(f))
    end
end

function normalize_nested_int_powers(f)
    rewriter = SymbolicUtils.Rewriters.Postwalk(; maketerm = preserve_fractional_power_term) do term
        iscall(term) && operation(term) === (^) || return nothing
        base, power = arguments(term)
        exponent = unwrap_const(power)
        exponent isa Rational && isone(denominator(exponent)) || return nothing
        return branch_preserving_power(base, exponent)
    end
    return rewriter(f)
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
    rewriter = SymbolicUtils.Rewriters.Postwalk(
        flatten_nested_fractional_power; maketerm = preserve_fractional_power_term
    )
    flattened = rewriter(f)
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
        u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = SymbolicUtils.shape(x))
        signed_exp = inverse ? -exponent : exponent
        transformed = (scalar / monomial) * SymbolicUtils.term(^, u, signed_exp)
        antideriv = try
            integrate_linear_radicals(transformed, u; max_residue_degree)
        catch e
            e isa Union{NotImplementedError, AlgorithmFailedError} || rethrow()
            nothing
        end
        antideriv === nothing && continue
        antideriv = SymbolicUtils.Rewriters.Postwalk(format_substitution_primitive)(antideriv)
        return substitute(antideriv, Dict(u => radicand); fold = Val(true))
    end
    return nothing
end

# Collects innermost radicals (radicals whose radicand depends on x and contains no radical).
function collect_innermost_radicals!(radicals, f, x, seen = IdDict{Any, Nothing}())
    f = unwrap_const(f)
    iscall(f) || return nothing
    haskey(seen, f) && return nothing
    seen[f] = nothing
    info = nested_radical_info(f)
    if info !== nothing
        radicand, exponent = info
        if expr_depends_on(radicand, x) && !contains_any_radical(radicand, x)
            radicals[f] = (radicand, exponent)
            return nothing
        end
    end
    for arg in arguments(f)
        collect_innermost_radicals!(radicals, arg, x, seen)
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
    a = Rational{BigInt}(a)
    b = Rational{BigInt}(b)
    iszero(a) && return nothing

    for (_, (base, _)) in radicals
        if !isequal(base, radicand) && !isequal(Symbolics.linear_expansion(base, x), affine)
            return nothing
        end
    end

    q = foldl(lcm, (denominator(exp) for (_, exp) in values(radicals)))
    q <= typemax(Int) || return nothing
    q = Int(q)
    u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = SymbolicUtils.shape(x))
    replacements = Dict{Any, Any}(x => (u^q - b) / a)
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

# Collects all radicals of x in a strictly single-level expression, rejecting nesting.
function collect_single_level_radicals!(radicals, f, x)
    f = unwrap_const(f)
    f isa Union{Integer, Rational} && !(f isa Bool) && return isfinite(f)
    isequal(f, x) && return true
    iscall(f) || return false
    op, args = operation(f), arguments(f)
    if op in (+, *, /)
        return all(arg -> collect_single_level_radicals!(radicals, arg, x), args)
    end
    exponent = if op === (^) && length(args) == 2
        value = unwrap_const(args[2])
        deg = exact_integer_exponent(value)
        deg !== nothing && return collect_single_level_radicals!(radicals, args[1], x)
        value
    elseif op === sqrt && length(args) == 1
        Rational{BigInt}(1, 2)
    elseif op === cbrt && length(args) == 1
        Rational{BigInt}(1, 3)
    else
        return false
    end
    exponent isa Rational && isfinite(exponent) || return false
    base = args[1]
    contains_any_radical(base, x) && return false
    is_algebraic_radical_expr(base, x) || return false
    radicals[f] = (base, exponent)
    return true
end

# Euler's first substitution for a single quadratic radical sqrt(a*x^2 + b*x + c)
# with a > 0, sqrt(a) ∈ Q, and two distinct real roots (vertex < 0).
# Uses t = (x - center) + sqrt(Q)/scale, valid on both real branches.
function try_nested_quadratic_euler(f, x; max_residue_degree::Integer)
    radicals = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_single_level_radicals!(radicals, f, x) && !isempty(radicals) || return nothing
    all(((_, exp),) -> denominator(exp) == 2, values(radicals)) || return nothing

    _, z = polynomial_ring(Nemo.QQ, :z)
    radicand, _ = first(values(radicals))
    quadratic = try
        transform_symtree_to_mpoly(unwrap_const(radicand), [x], [z]) // one(z)
    catch
        return nothing
    end
    isone(denominator(quadratic)) && degree(numerator(quadratic)) == 2 || return nothing

    y = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:y); type = Real, shape = SymbolicUtils.shape(x))
    replacements = Dict{Any, Any}()
    for (rad, (base, exp)) in radicals
        if !isequal(base, radicand)
            q_other = try
                transform_symtree_to_mpoly(unwrap_const(base), [x], [z]) // one(z)
            catch
                return nothing
            end
            q_other == quadratic || return nothing
        end
        replacements[rad] = y^Int(numerator(exp))
    end
    rat_expr = substitute(f, replacements; fold = Val(true))

    cs = collect(coefficients(numerator(quadratic)))
    c, b, a = Rational{BigInt}(cs[1]), Rational{BigInt}(cs[2]), Rational{BigInt}(cs[3])
    a > 0 || return nothing
    center = -b / (2a)
    vertex = c + b * center / 2
    vertex < 0 || return nothing

    scale = rationalize_if_possible(sqrt(algebraic_closure(Nemo.QQ)(a)))
    scale isa Rational || return nothing
    d = vertex / a

    _, t = polynomial_ring(Nemo.QQ, :t)
    _, xy = polynomial_ring(Nemo.QQ, [:x, :y])
    expr = try
        transform_symtree_to_mpoly(unwrap_const(rat_expr), [x, y], xy) // one(first(xy))
    catch
        return nothing
    end
    xparam = center + (1 // 2) * (t - d // t)
    yparam = (scale * (1 // 2)) * (t + d // t)
    jacobian = (1 // 2) * (1 + d // t^2)
    den = denominator(expr)(xparam, yparam)
    iszero(den) && return nothing
    rational = (numerator(expr)(xparam, yparam) // den) * jacobian

    terms = IntegrateRationalFunction(rational; max_residue_degree)
    t_expr = (x - center) + sqrt(radicand) / scale
    return subst_tower(terms, [t_expr]; real_logs = true)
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

# Checks whether `f` contains a subexpression equal (up to algebraic expansion) to
# R + σ * s * x^k for σ ∈ (+1, -1), returning the matching σ.
function find_binomial_euler_sign(f, x, rad, root_sym, k, s)
    found = 0
    seen = IdDict{Any, Nothing}()
    function walk(node)
        found != 0 && return nothing
        node = unwrap_const(node)
        iscall(node) || return nothing
        haskey(seen, node) && return nothing
        seen[node] = nothing
        info = nested_radical_info(node)
        if info !== nothing
            inner = info[1]
            if is_binomial_euler_combo(inner, x, rad, root_sym, k, s, 1)
                found = 1
                return nothing
            elseif is_binomial_euler_combo(inner, x, rad, root_sym, k, s, -1)
                found = -1
                return nothing
            end
        end
        for arg in arguments(node)
            walk(arg)
        end
        return nothing
    end
    walk(f)
    return found
end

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

    u_expr = sqrt(radicand) + σ * s * x^k
    if k == 1
        u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = sh)
        x_of_u = σ * (u - b / u) / (2 * s)
        r_of_u = (u + b / u) / 2
        dx_du = σ * (1 + b / u^2) / (2 * s)
        # Replace the inner combination R + σ*s*x directly with u to collapse the nesting.
        f1 = SymbolicUtils.Rewriters.Postwalk() do node
            iscall(node) || return nothing
            info = nested_radical_info(node)
            info === nothing && return nothing
            is_binomial_euler_combo(info[1], x, rad, root_sym, k, s, σ) || return nothing
            return nested_radical_root(u, Int(denominator(info[2])))^Int(numerator(info[2]))
        end(f)
        replacements = Dict{Any, Any}(rad => r_of_u, x => x_of_u)
        transformed = substitute(f1, replacements; fold = Val(true)) * dx_du
        integral = integrate_nested_step(
            transformed, u; max_residue_degree, depth = depth - 1, nonneg_x = true
        )
        integral === nothing && return nothing
        return substitute(integral, Dict(u => u_expr); fold = Val(false), filterer = _nested_subst_filter)
    elseif k == 2 && σ == -1
        # z = x / sqrt(u), where u = sqrt(a*x^4 + b) - s*x^2 > 0 on all of R.
        # Exact identities: u^2 = b / (2*s*z^2 + 1), R = b*(s*z^2 + 1)/(u*(2*s*z^2 + 1)),
        # x = z * sqrt(u), dx = (s*z^2 + 1) * u^(5/2) / b dz.
        z = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:z); type = Real, shape = sh)
        u = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:u); type = Real, shape = sh)
        sq = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:sq); type = Real, shape = sh)
        # Substitute inner combination sqrt(R - s*x^2) => sq, R => ..., x => z * sq
        f1 = SymbolicUtils.Rewriters.Postwalk() do node
            iscall(node) || return nothing
            info = nested_radical_info(node)
            info === nothing && return nothing
            is_binomial_euler_combo(info[1], x, rad, root_sym, k, s, σ) || return nothing
            denominator(info[2]) == 2 || return nothing
            return sq^Int(numerator(info[2]))
        end(f)
        u_sq = b / (2 * s * z^2 + 1)
        r_expr = b * (s * z^2 + 1) / (u * (2 * s * z^2 + 1))
        dx_dz = (s * z^2 + 1) * u^2 * sq / b
        transformed = substitute(f1, Dict{Any, Any}(rad => r_expr, x => z * sq); fold = Val(true)) * dx_dz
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
        z_expr = x / sqrt(u_expr)
        return substitute(integral, Dict(z => z_expr); fold = Val(false), filterer = _nested_subst_filter)
    end
    return nothing
end

# Replaces x => 1/w when x occurs only in negative powers (i.e. as 1/x).
function try_reciprocal_radical_substitution(f, x; max_residue_degree::Integer, depth::Int)
    w = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:w); type = Real, shape = SymbolicUtils.shape(x))
    # Check whether replacing 1/x by w removes x entirely.
    inv_x = 1 / x
    replaced = substitute(f, Dict{Any, Any}(inv_x => w); fold = Val(false), filterer = _nested_subst_filter)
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
    outer = nothing
    seen = IdDict{Any, Nothing}()
    function find_outer(node)
        outer !== nothing && return nothing
        node = unwrap_const(node)
        iscall(node) || return nothing
        haskey(seen, node) && return nothing
        seen[node] = nothing
        info = nested_radical_info(node)
        if info !== nothing && denominator(info[2]) == 2 && numerator(info[2]) == 1
            inner_rads = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
            collect_innermost_radicals!(inner_rads, info[1], x)
            if length(inner_rads) == 1
                outer = (node, info[1], first(inner_rads)...)
                return nothing
            end
        end
        for arg in arguments(node)
            find_outer(arg)
        end
        return nothing
    end
    find_outer(f)
    outer === nothing && return nothing
    s_node, s_radicand, q_node, (q_radicand, q_exp) = outer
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

    # Build integrand in (s, r) where r^2 = α*s^2 + β:
    # f_sub = f(x(s,r), sqrt(q)(s,r), s) * dx/ds
    s = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:s); type = Real, shape = sh)
    r = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:r); type = Real, shape = sh)
    Ks, sp = polynomial_ring(Nemo.QQ, :s)
    Fs = fraction_field(Ks)
    # Represent elements of Fs(s)[r] / (r^2 - (α*s^2 + β)) as pairs (even, odd) in Fs^2!
    r2 = Fs(α * sp^2 + β)
    add_sr(u, v) = (u[1] + v[1], u[2] + v[2])
    sub_sr(u, v) = (u[1] - v[1], u[2] - v[2])
    mul_sr(u, v) = (u[1] * v[1] + u[2] * v[2] * r2, u[1] * v[2] + u[2] * v[1])
    function inv_sr(u)
        norm = u[1]^2 - u[2]^2 * r2
        iszero(norm) && return nothing
        return (u[1] / norm, -u[2] / norm)
    end
    function pow_sr(u, n::Int)
        if n < 0
            u = inv_sr(u)
            u === nothing && return nothing
            n = -n
        end
        res = (one(Fs), zero(Fs))
        base = u
        while n > 0
            isodd(n) && (res = mul_sr(res, base))
            n >>= 1
            n > 0 && (base = mul_sr(base, base))
        end
        return res
    end

    x_sr = (Fs(p1 * sp^2) / A, Fs(ε * sp) / A)
    s_sr = (Fs(sp), zero(Fs))
    # sqrt(q) = σ * (s^2 - p1*x - p0)
    q_sr = (Fs(σ * (sp^2 - p0)) - σ * p1 * x_sr[1], -σ * p1 * x_sr[2])
    # dx/ds = (2*p1*s + ε*(r + α*s^2/r)) / A = (2*p1*s)/A + ε*(2*α*s^2 + β)/(A*r)
    dx_even = Fs(2 * p1 * sp) / A
    dx_odd = (Fs(ε * (2 * α * sp^2 + β)) / A) / r2
    dx_sr = (dx_even, dx_odd)

    function eval_sr(node)
        node = unwrap_const(node)
        node isa Union{Integer, Rational} && !(node isa Bool) && return (Fs(Rational{BigInt}(node)), zero(Fs))
        isequal(node, x) && return x_sr
        isequal(node, s_node) && return s_sr
        isequal(node, q_node) && return q_sr
        iscall(node) || return nothing
        op, args = operation(node), arguments(node)
        if op === (+)
            acc = (zero(Fs), zero(Fs))
            for a in args
                v = eval_sr(a)
                v === nothing && return nothing
                acc = add_sr(acc, v)
            end
            return acc
        elseif op === (*)
            acc = (one(Fs), zero(Fs))
            for a in args
                v = eval_sr(a)
                v === nothing && return nothing
                acc = mul_sr(acc, v)
            end
            return acc
        elseif op === (/) && length(args) == 2
            a, b = eval_sr(args[1]), eval_sr(args[2])
            (a === nothing || b === nothing) && return nothing
            bi = inv_sr(b)
            bi === nothing && return nothing
            return mul_sr(a, bi)
        elseif op === (^) && length(args) == 2
            n = exact_integer_exponent(unwrap_const(args[2]))
            n === nothing && return nothing
            a = eval_sr(args[1])
            a === nothing && return nothing
            return pow_sr(a, n)
        end
        return nothing
    end

    f_sr = eval_sr(f)
    f_sr === nothing && return nothing
    total_even, total_odd = mul_sr(f_sr, dx_sr)

    # Integrate total_even(s) ds
    even_terms = IntegrateRationalFunction(total_even; max_residue_degree)
    even_int = subst_tower(even_terms, [s]; real_logs = true)

    # Integrate total_odd(s) * r ds = (total_odd(s) * (α*s^2 + β)) / r ds
    # Check if total_odd(s) is an odd function of s (so w = α*s^2 + β rationalizes it).
    odd_int = if iszero(total_odd)
        zero(s)
    else
        num_o = numerator(total_odd * r2)
        den_o = denominator(total_odd * r2)
        # num_o / den_o must be s * H(s^2)
        is_even_poly(p) = all(i -> isodd(i) ? iszero(coeff(p, i)) : true, 0:degree(p))
        is_odd_poly(p) = all(i -> iseven(i) ? iszero(coeff(p, i)) : true, 0:degree(p))
        if is_odd_poly(num_o) && is_even_poly(den_o)
            Kw, w = polynomial_ring(Nemo.QQ, :w)
            # s^2 = (w - β) / α
            s2 = (w - β) // α
            eval_even(p) = foldl(
                (acc, i) -> acc * s2 + coeff(p, 2i), (degree(p) ÷ 2):-1:0; init = zero(s2)
            )
            num_odd_div_s = sum(
                (coeff(num_o, 2i + 1) * s2^i for i in 0:((degree(num_o) - 1) ÷ 2));
                init = zero(s2)
            )
            den_w = eval_even(den_o)
            iszero(den_w) && return nothing
            # s * H(s^2) / sqrt(w) ds = H((w-β)/α) / (2*α*sqrt(w)) dw
            hw = num_odd_div_s / (2 * α * den_w)
            w_sym = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:w); type = Real, shape = sh)
            hw_sym = subst_tower(hw, [w_sym])
            w_int = integrate_linear_radicals(hw_sym / sqrt(w_sym), w_sym; max_residue_degree)
            w_int === nothing && return nothing
            substitute(w_int, Dict{Any, Any}(w_sym => α * s^2 + β); fold = Val(false), filterer = _nested_subst_filter)
        else
            return nothing
        end
    end

    combined = even_int + odd_int
    return substitute(combined, Dict{Any, Any}(s => s_node); fold = Val(false), filterer = _nested_subst_filter)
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

    result = try_nested_quadratic_euler(f, x; max_residue_degree)
    result !== nothing && return result

    result = try_inner_linear_radical(f, x; max_residue_degree, depth)
    result !== nothing && return result

    result = try_binomial_euler_inner(f, x; max_residue_degree, depth)
    result !== nothing && return result

    result = try_linear_plus_quadratic_radical(f, x; max_residue_degree, nonneg_x)
    result !== nothing && return result

    return nothing
end

"""
    integrate_nested_radicals(f, x; max_residue_degree) -> result or nothing

Attempts rationalizing substitutions for algebraic integrands containing nested
radicals or fractional powers of radicals. Returns `nothing` if no substitution
applies.
"""
function integrate_nested_radicals(f, x; max_residue_degree::Integer)
    SymbolicUtils.issym(x) || return nothing
    is_algebraic_radical_expr(f, x) || return nothing
    f = normalize_nested_int_powers(f)
    contains_nested_radical(f, x) || return nothing

    result = try_flattened_power_substitution(f, x; max_residue_degree)
    result !== nothing && return result

    result = try_reciprocal_radical_substitution(f, x; max_residue_degree, depth = 3)
    result !== nothing && return result

    result = try_inner_linear_radical(f, x; max_residue_degree, depth = 3)
    result !== nothing && return result

    result = try_binomial_euler_inner(f, x; max_residue_degree, depth = 3)
    result !== nothing && return result

    result = try_linear_plus_quadratic_radical(f, x; max_residue_degree, nonneg_x = false)
    result !== nothing && return result

    return nothing
end
