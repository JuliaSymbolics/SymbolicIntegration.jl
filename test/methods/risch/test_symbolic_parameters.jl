using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

# Evaluates every literal in `T`, so exact coefficients cannot raise the working precision.
function evaluate_in(T, expr, values)
    expr = SymbolicUtils.unwrap_const(Symbolics.unwrap(expr))
    expr isa Number && !(expr isa SymbolicUtils.BasicSymbolic) && return T(expr)
    SymbolicUtils.issym(expr) && return T(values[expr])
    op, as = SymbolicUtils.operation(expr), SymbolicUtils.arguments(expr)
    if op === (^)
        n = SymbolicUtils.unwrap_const(as[2])
        SymbolicUtils.unwrap_const(as[1]) === ℯ && return exp(evaluate_in(T, n, values))
        n isa Integer && return evaluate_in(T, as[1], values)^Int(n)
    end
    return op((evaluate_in(T, a, values) for a in as)...)
end

# The Float64 derivative of the primitive against a high precision value of the integrand.
function check_primitive(f, x, a, b, c, points)
    primitive = integrate(f, x, RischMethod(catch_errors = false))
    df = expand_derivatives(Differential(x)(primitive))
    for (xv, av, bv, cv) in points
        values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> Float64.((xv, av, bv, cv)))
        reference = setprecision(() -> Float64(evaluate_in(BigFloat, f, values)), BigFloat, 600)
        @test isfinite(evaluate_in(Float64, primitive, values))
        @test evaluate_in(Float64, df, values) ≈ reference
    end
    return
end

function check_declined(f, x, message = "unsupported symbol")
    unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
    @test_throws message integrate(f, x, RischMethod(catch_errors = false))
    @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
    return
end

# `(x, a, b, c)`
const GENERIC_POINTS = ((0.3, 2.0, 3.0, 5.0), (3.7, -2.0, -1.5, 0.25), (0.45, 1.0e-6, 4.0e2, -7.0))

@testset "Risch symbolic parameter shapes" begin
    @variables x a b c
    m = a^2 / (3b)
    u = 2x + a * b
    v = x - a / b
    shapes = (
        "monomials" => (
            (m * x^4 + a * x + b, a + x / c, c + b * x / c^3 + a^2 * x^3 / b, 0.5 * a * x, a),
            (c * x^4 + (a + b) * x, c * x + a + b, a * x + b * x, (a - b)^2 * x, x / (1 + c^2)),
        ),
        "simple poles" => (
            (1 / (x + a), m / u + b / v, 1 / (x + a) + 1 / (x + b), 1 / (x + a) + 2 / (2x + b), 1 / (a * (x + b)), a / (1 + a * x)),
            (
                (a + b) / (x + c), 1 / (x + a + b), 1 / (x + a + 1), 1 / ((a + b) * x + c), 1 / (a * x + b * x + c),
                a / (x + b) + c / (x + b), 1 / (a * (x + b + c)),
            ),
        ),
        "double pole" => (
            (a^2 / u^2, 1 / (x + a)^2, b * x^3 + 1 / (x + a)^2, x / c + 1 / (2x + a)^2),
            ((a - b) / (x + c)^2, 1 / (x + a - b)^2, c * x^3 + 1 / (x + a + b)^2),
        ),
        "exp" => (
            (m * exp(x), m * exp(u), c * exp(0.5x + a * b), a * exp(a * x), a * exp(a * x + b)),
            ((a + b) * exp(x), c * exp(x + a + b), a * exp((a + b) * x), exp(x) / (1 + c^2)),
        ),
        "tan" => (
            (m * tan(x), m * tan(u), a * tan(a * x), a * tan(a * x + b)),
            ((a + b) * tan(x), c * tan(x + a + b), a * tan((a - b) * x)),
        ),
        "atan" => (
            (m * atan(u) / (1 + u^2), a * atan(a * x + b) / (1 + (a * x + b)^2)),
            ((a + b) * atan(x) / (1 + x^2), c * atan(x + a + b) / (1 + (x + a + b)^2)),
        ),
        "exponential quotient" => (
            (c * exp(x) / (a + exp(x)), m * exp(u) / (a^2 + exp(u)), a * exp(a * x) / (b + exp(a * x))),
            (
                (a + b) * exp(x) / (c + exp(x)), c * exp(x) / (a + b + exp(x)), c * exp(x) / (a + 1 + exp(x)),
                exp(x + a + b) / (c + exp(x + a + b)), exp(x) / (c + (a - b) * exp(x)), exp(x) / (a + b + c * exp(x)),
            ),
        ),
    )
    for (name, (accepted, declined)) in shapes
        @testset "$name" begin
            foreach(f -> check_primitive(f, x, a, b, c, GENERIC_POINTS), accepted)
            foreach(f -> check_declined(f, x), declined)
        end
    end
end

@testset "Risch symbolic parameter shapes with outer factors" begin
    @variables x a b c
    points = (GENERIC_POINTS..., (2.0, 3.0, 1.0, 2.0))
    outer = (g -> a * g, g -> g / a, g -> a * g / b, g -> a^2 / (3b) * g, g -> 2g, g -> g / 2)
    sums = (
        c * x^2 + b * x, x + 1 / (x + b), 1 / (x + b) + 1 / (x - b), b + 1 / (x + c),
        x^4 / b + c / (2x + b), c / (x + b)^2 + x^3, 1 / x + b * x,
    )
    single_terms = (1 / (x + b), c / (2x + b), 1 / (x + b)^2)
    calls = (
        c * exp(2x + b), c * tan(x + b), c * atan(x + b) / (1 + (x + b)^2),
        c * exp(x) / (b + 2 * exp(x)),
    )
    # The divisor of one term of a sum is not an outer factor of the sum.
    term_divisor = x^3 + 1 / (x + b)^2 / a
    nested = (f for g in single_terms for f in (x^3 + a * g, x^3 + g / a, c * (x^3 + a * g)))
    for f in ((w(g) for g in (sums..., single_terms..., calls...) for w in outer)..., nested...)
        isequal(f, term_divisor) && continue
        @testset "$f" check_primitive(f, x, a, b, c, points)
    end
    @testset "$term_divisor" check_declined(term_divisor, x, "no source denominator")
    # A sum below the outer factor, or another shape, as a term of a sum is unsupported.
    for g in (sums..., calls...), f in (x^3 + a * g, x^3 + g / a)
        @testset "$f" check_declined(f, x)
    end
end

@testset "Risch primitives keep source denominators" begin
    @variables x a b c
    shifted, ratio, scaled, slope = x + b, x + a / b, x / c + a / b, a * x + b
    kept = (
        1 / shifted^2 => -1 / shifted,
        1 / ratio^2 => -1 / ratio,
        a / ratio^2 => -a / ratio,
        1 / scaled^2 => -c / scaled,
        a / scaled^2 => -a * c / scaled,
        1 / scaled^2 / c => -1 / scaled,
        a / slope^2 => -1 / slope,
        a^2 / slope^2 => -a / slope,
        c / shifted^2 + x^3 => -c / shifted + (1 // 4) * x^4,
        1 / ratio^2 + x^3 => -1 / ratio + (1 // 4) * x^4,
        x / c + 1 / (2x + a)^2 => (1 // 2) * x^2 / c + (-1 // 2) / (2x + a),
        1 / ratio + 1 / scaled => SymbolicIntegration.scaled_pole_logs(c, 1, scaled, 1, 1, ratio),
        1 / ratio / a => log(abs(ratio)) / a,
        x / (a * b) => x^2 / (2a * b),
        x^2 / (3b) => x^3 / (9b),
        (1 + a * x) / (a * b) => (x + (1 // 2) * a * x^2) / (a * b),
    )
    for (f, primitive) in kept
        @testset "$f" begin
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod(catch_errors = false))), Symbolics.unwrap(primitive))
        end
    end
    outer_divisors = (
        (1 / u^2 / d for u in (shifted, ratio) for d in (a, c))...,
        1 / scaled^2 / a, a / slope^2 / c,
        (1 / ratio^2 + x^3) / a, (1 / ratio^2 + 1 / (x + c)^0) / a,
        (a + x / c) / a, (x / a + x^2 / b) / a,
    )
    for f in outer_divisors
        @testset "$f" check_primitive(f, x, a, b, c, GENERIC_POINTS)
    end
    for f in (1 / slope^3, 1 / ratio^3, 1 / scaled^3 / a, 1 / ratio^2 + 1 / shifted, 1 / scaled + 1 / shifted^2)
        @testset "$f" check_declined(f, x)
    end

    # Next to the pole only the same Float64 operations as the integrand are comparable.
    f = 1 / ratio^2
    primitive = integrate(f, x, RischMethod(catch_errors = false))
    values = Dict(Symbolics.unwrap.((x, a, b)) .=> (-1.9, 2.09, 1.1))
    @test isfinite(evaluate_in(Float64, primitive, values))
    @test evaluate_in(Float64, expand_derivatives(Differential(x)(primitive)), values) ≈ evaluate_in(Float64, f, values)
end

# Relative error of the Float-`T` derivative of the primitive against the integrand evaluated at high precision.
function derivative_error(T, f, primitive, x, values)
    df = expand_derivatives(Differential(x)(primitive))
    reference = setprecision(() -> evaluate_in(BigFloat, f, values), BigFloat, 600)
    return abs((evaluate_in(T, df, values) - T(reference)) / T(reference))
end

@testset "Risch keeps the written outer divisor of a primitive" begin
    @variables x a b c
    point = Dict(Symbolics.unwrap.((x, a, b, c)) .=> (2, 3, 1, 2))
    inner_primitive = (1 // 5) * x^5 / b + c * log(abs(x + b))
    cases = (
        1 / (a * (x + b)^2) => -1 / (a * (x + b)),
        (x^4 / b + c / (x + b)) / a => inner_primitive / a,
        (a + 1 / (x + b)) / (a * c) => (a * x + log(abs(x + b))) / (a * c),
        (a + 1 / (x + b)) / (c * a) => (a * x + log(abs(x + b))) / (a * c),
        1 / (c * a * (x + b)^2) => -1 / (a * c * (x + b)),
        (x^4 / b + c / (x + b)) / (c * a) => inner_primitive / (a * c),
    )
    for (f, expected) in cases
        @testset "$f" begin
            primitive = integrate(f, x, RischMethod(catch_errors = false))
            @test isequal(Symbolics.unwrap(primitive), Symbolics.unwrap(expected))
            for T in (Float64, Float32)
                @test isfinite(evaluate_in(T, primitive, point))
                @test derivative_error(T, f, primitive, x, point) <= 16 * eps(T)
            end
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), Symbolics.unwrap(primitive))
        end
    end

    @testset "numeric scales of the outer divisor" begin
        # Differentiation squares the divisor, which overflows Float32 for `1f20`, so only the primitive is evaluated.
        f = 1 / (1.0f20 * a * (x + b)^2)
        primitive = integrate(f, x, RischMethod(catch_errors = false))
        @test isequal(Symbolics.unwrap(primitive), Symbolics.unwrap(-1 / (1.0f20 * a * (x + b))))
        @test evaluate_in(Float32, primitive, point) == -1.0f0 / (1.0f20 * 3.0f0 * 3.0f0)
        for (f, scale) in (
                (1 / (1.073741824f9 * a * (x + b)^2), 1.073741824f9), ((a + 1 / (x + b)) / (1.0f20 * a * c), 1.0f20),
                ((x^4 / b + c / (x + b)) / (1.0f-20 * a), 1.0f-20), ((a + 1 / (x + b)) / (a * c * 1.0e200), 1.0e200),
            )
            primitive = integrate(f, x, RischMethod(catch_errors = false))
            for T in (Float64, Float32)
                T == Float32 && scale == 1.0e200 && continue
                @test isfinite(evaluate_in(T, primitive, point))
                @test derivative_error(T, f, primitive, x, point) <= 16 * eps(T)
            end
        end
    end
end

@testset "Risch symbolic parameters in Float64" begin
    @variables x a b c
    near = 2.0^-14
    cases = (
        # nearly equal pole offsets
        1 / (x + a) + 1 / (x + b) => ((-1.0e8 + 0.5, 1.0e8, 1.0e8 + near, 0), (-65535.0, 65536.0, 65536.0 + near, 0)),
        1 / (x + a) + 2 / (2x + b) => ((-1.0e8 + 0.5, 1.0e8, 2.0e8 + near, 0),),
        1 / (x + a) - 1 / (x + b) => ((-1.0e8 + 0.5, 1.0e8, 1.0e8 + 1, 0),),
        c / (x + a * b) + 1 / (x + a / b) => ((-1.0e8 + 0.5, 1.0e8, 1 + near, 1.0),),
        # parameter values of very different magnitudes
        c + b * x / c^3 + a^2 * x^3 / b => ((2.0, 1.0, 1.0, 1.0e100), (2.0, 1.0e-100, 1.0e-100, 1.0e-100)),
        a + x / c => ((2.0, 1.0e200, 0, 1.0e200),),
        c / (x + a)^2 + b * x^3 => ((-1.0e8 + 0.5, 1.0e8, 1.0e-20, 1.0),),
        a * atan(a * x + b) / (1 + (a * x + b)^2) => ((0.7, 1.0e8, -1.0e-8, 0), (1.0e8, 1.0e-8, 1.0e3, 0)),
        c * exp(x) / (a + exp(x)) => ((0.7, 1.0e12, 0, 1.0e-12), (30.0, 1.0e-12, 0, 1.0e12)),
        exp(x) / (a / b + exp(x)) => ((705.0, 1000.0, 1000.0, 0), (600.0, 1.0e60, 1.0e60, 0)),
        1 / (x + a / b) => ((1.0e10, 1.0e300, 1.0e300, 0),),
        1 / (x / c + a / b)^2 => ((1.0, 1.0e104, 1.0e104, 1.0e104),),
        c * exp(x + a) => ((-1.0e3 + 0.5, 1.0e3, 0, 1.0e8),),
        c * tan(x + a) => ((-1.0e8 + 0.5, 1.0e8, 0, 3.0),),
    )
    for (f, points) in cases
        @testset "$f" check_primitive(f, x, a, b, c, points)
    end
    # Rounding of `a / b` dominates the Float64 integrand here, so only finiteness is compared.
    primitive = integrate(1 / (x + a / b), x, RischMethod(catch_errors = false))
    @test isfinite(evaluate_in(Float64, primitive, Dict(Symbolics.unwrap.((x, a, b)) .=> (-1.9, 2.09, 1.1))))
end

@testset "Risch parameter divisors keep their written scale" begin
    @variables x a b c s t
    strict = RischMethod(catch_errors = false)
    cases = (
        (x / (s * a) + 1 / (t * a^2), (x, a, s, t), (0.5f0, 1.0f12, 1.0f10, 1.0f-10)),
        (x / (s * a) + 1 / (t * a^2), (x, a, s, t), (0.5, 1.0e60, 1.0e100, 1.0e-100)),
        ((1 + a * x) / (a * b), (x, a, b), (0.5, 2.0, 3.0)),
        (c / (s * (x + a)), (x, a, s, c), (0.5f0, 1.0f3, 1.0f10, 1.0f-10)),
        (c * exp(x) / (a + exp(x)), (x, a, c), (0.7f0, 1.0f12, 1.0f-12)),
        (c * exp(x) / (a + exp(x)), (x, a, c), (0.7, 1.0e12, 1.0e-12)),
    )
    @testset "$f at $point" for (f, vars, point) in cases
        T = typeof(first(point))
        primitive = integrate(f, x, strict)
        df = expand_derivatives(Differential(x)(primitive))
        F, dF, direct = (build_function(g, vars...; expression = Val(false)) for g in (primitive, df, f))
        @test isfinite(F(point...))
        @test isfinite(dF(point...))
        @test isapprox(dF(point...), direct(point...); rtol = 16eps(T), atol = 0)
    end

    # Divisors of one parameter monomial with different numeric factors.
    @testset "$f in $T" for (T, scale) in ((Float32, 1.0e20), (Float64, 1.0e200)),
            f in (x / (scale * a) + 1 / (a / scale), x / (a / scale) + 1 / (scale * a))
        primitive = integrate(f, x, strict)
        df = expand_derivatives(Differential(x)(primitive))
        values = Dict(Symbolics.unwrap.((x, a)) .=> T.((0.5, 3.0)))
        @test isfinite(evaluate_in(T, primitive, values))
        @test isapprox(evaluate_in(T, df, values), evaluate_in(T, f, values); rtol = 16eps(T), atol = 0)
    end
end

@testset "Risch divisors follow the term they divide" begin
    @variables x a b c
    strict = RischMethod(catch_errors = false)
    # The constant summand and the numerator of the simple pole have the same tower pattern, so
    # only the origin tells their divisors apart.
    cases = (
        (1.0e20 / a + 1 / (1.0e20 * a * (x + b)), Float32, 1.0e20 * x / a + log(abs(x + b)) / (1.0e20 * a)),
        (2.0 / a + 1 / (2.0 * a * (x + b)), Float64, 2x / a + log(abs(x + b)) / (2.0 * a)),
    )
    @testset "$f" for (f, T, primitive) in cases
        point = T.((0.5, 2.0, 1.5))
        computed = integrate(f, x, strict)
        df = expand_derivatives(Differential(x)(computed))
        F, dF, direct = (build_function(g, x, a, b; expression = Val(false)) for g in (computed, df, f))
        @test isfinite(F(point...))
        @test isfinite(dF(point...))
        @test isapprox(dF(point...), direct(point...); rtol = 16eps(T), atol = 0)
        @test isequal(Symbolics.unwrap(computed), Symbolics.unwrap(primitive))
    end

    # Divisors with negative parameter exponents are kept as written.
    @testset "$f" for (f, primitive) in (
            x / (a / b)^2 => (1 // 2) * x^2 / (a / b)^2,
            x / (a / b)^3 => (1 // 2) * x^2 / (a / b)^3,
            x / (a / b) => (1 // 2) * x^2 / (a / b),
            x / (1.0e200 * (a / b)) => (1 // 2) * x^2 / (1.0e200 * (a / b)),
            1 / ((a / b) * (x + c)) => log(abs(x + c)) / (a / b),
        )
        computed = integrate(f, x, strict)
        @test isequal(Symbolics.unwrap(computed), Symbolics.unwrap(primitive))
        df = expand_derivatives(Differential(x)(computed))
        F, dF, direct = (build_function(g, x, a, b, c; expression = Val(false)) for g in (computed, df, f))
        @test isfinite(F(2.0, 3.0, 2.0, 1.0))
        @test isapprox(dF(2.0, 3.0, 2.0, 1.0), direct(2.0, 3.0, 2.0, 1.0); rtol = 16eps(), atol = 0)
    end
    nested = integrate(x / (a / b)^2, x, strict)
    dnested = build_function(expand_derivatives(Differential(x)(nested)), x, a, b; expression = Val(false))
    @test isapprox(dnested(2.0, 3.0, 2.0), 8 / 9; rtol = 16eps(), atol = 0)
end

@testset "Risch simple poles keep their own written divisor" begin
    @variables x a b c
    strict = RischMethod(catch_errors = false)
    r = (a / b)^2
    # Poles with the same parameter divisor and different numeric scales, in both orders.
    pole_a, pole_b = 1 / (1.0f18 * r * (x + c)), 1.0f10 / (1.0f-15 * r * (x + 1))
    mono_a, mono_b = 1 / (1.0f20 * a * (x + b)), 1.0f20 / (1.0f-20 * a * (x + c))
    wide_a, wide_b = 1 / (1.0e200 * a * (x + b)), 1 / (1.0e-200 * a * (x + c))
    cases = (
        (pole_a + pole_b, Float32, (0.5, 1.0e5, 1.0, 2.5), SymbolicIntegration.scaled_pole_logs(BigInt(1.0f10), 1.0f-15 * r, 1 + x, 1, 1.0f18 * r, x + c)),
        (pole_b + pole_a, Float32, (0.5, 1.0e5, 1.0, 2.5), SymbolicIntegration.scaled_pole_logs(BigInt(1.0f10), 1.0f-15 * r, 1 + x, 1, 1.0f18 * r, x + c)),
        (mono_a + mono_b, Float32, (0.5, 1.0e10, 1.5, 2.5), SymbolicIntegration.scaled_pole_logs(1, 1.0f20 * a, x + b, BigInt(1.0f20), 1.0f-20 * a, x + c)),
        (mono_b + mono_a, Float32, (0.5, 1.0e10, 1.5, 2.5), SymbolicIntegration.scaled_pole_logs(1, 1.0f20 * a, x + b, BigInt(1.0f20), 1.0f-20 * a, x + c)),
        (wide_a + wide_b, Float64, (0.5, 3.0, 1.5, 2.5), SymbolicIntegration.scaled_pole_logs(1, 1.0e200 * a, x + b, 1, 1.0e-200 * a, x + c)),
        (wide_b + wide_a, Float64, (0.5, 3.0, 1.5, 2.5), SymbolicIntegration.scaled_pole_logs(1, 1.0e200 * a, x + b, 1, 1.0e-200 * a, x + c)),
        (mono_a + 3 / a + mono_b, Float32, (0.5, 1.0e10, 1.5, 2.5), nothing),
        (mono_b + 3 / a + mono_a, Float32, (0.5, 1.0e10, 1.5, 2.5), nothing),
        (mono_a + x / (1.0f10 * a) + mono_b, Float32, (0.5, 1.0e10, 1.5, 2.5), nothing),
    )
    @testset "$f" for (f, T, point, primitive) in cases
        computed = integrate(f, x, strict)
        df = expand_derivatives(Differential(x)(computed))
        values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> T.(point))
        @test isfinite(evaluate_in(T, computed, values))
        @test isapprox(evaluate_in(T, df, values), evaluate_in(T, f, values); rtol = 16eps(T), atol = 0)
        primitive === nothing || @test isequal(Symbolics.unwrap(computed), Symbolics.unwrap(primitive))
    end

    # A third simple pole is outside the listed shapes.
    check_declined(mono_a + mono_b + 1 / (a * (x + 1)), x)
end

@testset "Risch equal residues keep the divisor of each pole" begin
    @variables x a b c
    pole_a, pole_b = 1 / (128 * a * (x + b)), 128 / (a * (16384 * x + c))
    separate = SymbolicIntegration.scaled_pole_logs(1, 128a, b + x, 1 // 128, a, c + 16384x)
    values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> Float16.((1 / 256, 64, 1, -63.96875)))
    @testset "$f" for f in (pole_a + pole_b, pole_b + pole_a)
        primitive = integrate(f, x, RischMethod(catch_errors = false))
        df = expand_derivatives(Differential(x)(primitive))
        @test isequal(Symbolics.unwrap(primitive), Symbolics.unwrap(separate))
        @test evaluate_in(Float16, f, values) == Float16(64)
        @test evaluate_in(Float16, df, values) == Float16(64)
    end

    @testset "shared coefficient stays inside each scaled term" begin
        f = 1 / (a * (4x + b)) + 2 / (a * (8x + c))
        primitive = integrate(f, x, RischMethod(catch_errors = false))
        df = expand_derivatives(Differential(x)(primitive))
        point = Float16.((0, 16, 1 / 8192, 1 / 4096))
        values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> point)
        @test evaluate_in(Float16, df, values) == Float16(1024)
        evaluate = Symbolics.build_function(df, x, a, b, c; expression = Val(false))
        @test evaluate(point...) == Float16(1024)
        primitive_eval = Symbolics.build_function(primitive, x, a, b, c; expression = Val(false))
        @test isfinite(evaluate_in(Float16, primitive, values))
        @test isfinite(primitive_eval(point...))
    end
end

@testset "Risch two-pole primitives stay finite in Float16" begin
    @variables x a b c
    strict = RischMethod(catch_errors = false)
    s = Float16(1 / 64)
    point = Float16.((0, 1 / 16384, 64, 1 / 64))
    values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> point)
    f = 1 / (a * (x + b)) + s / (a * (s * x + c))
    primitive = integrate(f, x, strict)
    df = expand_derivatives(Differential(x)(primitive))
    generated = Symbolics.build_function(primitive, x, a, b, c; expression = Val(false))
    generated_df = Symbolics.build_function(df, x, a, b, c; expression = Val(false))
    @test evaluate_in(Float16, primitive, values) == Float16(0)
    @test generated(point...) == Float16(0)
    @test generated(point...) isa Float16
    @test evaluate_in(Float16, df, values) == Float16(16640)
    @test generated_df(point...) == Float16(16640)
    @test generated_df(point...) isa Float16
    @test evaluate_in(BigFloat, primitive, Dict(Symbolics.unwrap.((x, a, b, c)) .=> BigFloat.(point))) == 0

    nearby = Float16.((1, 1 / 16384, 64, 1 / 64))
    nearby_values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> nearby)
    nearby_ref = setprecision(() -> Float16(evaluate_in(BigFloat, primitive, Dict(Symbolics.unwrap.((x, a, b, c)) .=> BigFloat.(nearby)))), BigFloat, 256)
    @test isfinite(evaluate_in(Float16, primitive, nearby_values))
    @test evaluate_in(Float16, primitive, nearby_values) ≈ nearby_ref
    @test generated(nearby...) ≈ nearby_ref

    scaled = Float16(16384) / (Float16(16384) * a * (x + b)) + Float16(256) / (Float16(16384) * a * (s * x + c))
    scaled_primitive = integrate(scaled, x, strict)
    scaled_values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> point)
    scaled_generated = Symbolics.build_function(scaled_primitive, x, a, b, c; expression = Val(false))
    @test evaluate_in(Float16, scaled_primitive, scaled_values) == Float16(0)
    @test Float16(scaled_generated(point...)) == Float16(0)

    pole_point = Float16.((-64, 1 / 16384, 64, 1 / 64))
    @test evaluate_in(Float16, primitive, Dict(Symbolics.unwrap.((x, a, b, c)) .=> pole_point)) == Float16(-Inf)
    @test generated(pole_point...) == Float16(-Inf)
    @test generated(pole_point...) isa Float16
end

@testset "Risch two-pole coefficients stay finite in Float16" begin
    @variables x a b c
    strict = RischMethod(catch_errors = false)
    key = Symbolics.unwrap.((x, a, b, c))
    point_values(T, point) = Dict(key .=> T.(point))
    exact_value(expr, point) = setprecision(() -> evaluate_in(BigFloat, expr, point_values(BigFloat, point)), BigFloat, 600)
    compiled(expr) = Symbolics.build_function(expr, x, a, b, c; expression = Val(false))

    # Every point has an exact value that fits in Float16, so the result must be finite and accurate.
    function check_float16(f, points; derivative_rtol = 8eps(Float16))
        primitive = integrate(f, x, strict)
        df = expand_derivatives(Differential(x)(primitive))
        F, dF, direct = compiled(primitive), compiled(df), compiled(f)
        for point in points
            expected = Float16(exact_value(primitive, point))
            @test isfinite(expected)
            @test F(point...) isa Float16
            @test isfinite(F(point...))
            @test abs(F(point...) - expected) <= 4eps(max(abs(expected), Float16(1)))
            @test evaluate_in(Float16, primitive, point_values(Float16, point)) == F(point...)
            @test dF(point...) isa Float16
            @test isapprox(dF(point...), direct(point...); rtol = derivative_rtol)
            @test isapprox(evaluate_in(Float16, df, point_values(Float16, point)), direct(point...); rtol = derivative_rtol)
        end
        return F, dF, direct
    end

    s = Float16(1 / 16)
    f = Float16(512) / (a * (s * x + b)) + Float16(512) / (a * (s * x + c))
    @testset "reciprocal logarithms cancel after a coefficient above floatmax" begin
        point, control = Float16.((0, 1 / 16, 2, 1 / 2)), Float16.((0, 1 / 4, 2, 1 / 2))
        F, dF, direct = check_float16(f, (point, control))
        @test F(point...) == 0
        @test F(control...) == 0
        @test exact_value(integrate(f, x, strict), point) == 0
        @test dF(point...) == Float16(20480)
        @test direct(point...) == Float16(20480)
        @test dF(control...) == direct(control...) == Float16(5120)
        @test !isfinite(Float16(8192) / point[2])
    end

    @testset "nearby finite nonzero results and the overflow boundary" begin
        nearby = [Float16.((xv, 1 / 16, 2, 1 / 2)) for xv in (-1, 1, 2, 3)]
        push!(nearby, Float16.((0, 1 / 16, 2, 1 / 2 + 1 / 1024)), Float16.((0, 1 / 16, 2 - 1 / 512, 1 / 2)))
        F, _, _ = check_float16(f, nearby)
        @test all(p -> F(p...) != 0, nearby)
        # The exact value at x = 4 is above floatmax(Float16); infinity is the correct rounded result.
        beyond = Float16.((4, 1 / 16, 2, 1 / 2))
        @test exact_value(integrate(f, x, strict), beyond) > floatmax(Float16)
        @test F(beyond...) == Float16(Inf)
        @test F(Float16.((-32, 1 / 16, 2, 1 / 2))...) == Float16(-Inf)
    end

    @testset "written divisors, held arithmetic and outer divisors" begin
        distinct = Float16(512) / (a * (s * x + b)) + Float16(512) / (a^2 * (s * x + c))
        F, _, _ = check_float16(distinct, (Float16.((0, 1 / 4, 1, 1)),))
        @test F(Float16.((0, 1 / 4, 1, 1))...) == 0
        held = Float16(256) * 2 / (a * (s * x + b)) + Float16(512) / (a * (c + x * s))
        F, _, _ = check_float16(held, (Float16.((0, 1 / 16, 2, 1 / 2)), Float16.((1, 1 / 16, 2, 1 / 2))))
        @test F(Float16.((0, 1 / 16, 2, 1 / 2))...) == 0
        outer = (a + Float16(512) / (s * x + b) + Float16(512) / (s * x + c)) / (a * c)
        F, dF, direct = check_float16(outer, (Float16.((0, 1 / 16, 2, 1 / 2)), Float16.((1, 1 / 16, 2, 1 / 2))))
        @test F(Float16.((0, 1 / 16, 2, 1 / 2))...) == 0
        @test direct(Float16.((0, 1 / 16, 2, 1 / 2))...) == dF(Float16.((0, 1 / 16, 2, 1 / 2))...)
    end

    @testset "parameter derivatives of the scaled pair" begin
        primitive = integrate(1 / (a * (x + b)) + 3 / (a * (x + c)), x, strict)
        point = (0.5, 2.0, 1.5, 2.5)
        reference(xv, av, bv, cv) = (log(abs(xv + bv)) + 3log(abs(xv + cv))) / av
        for (v, i) in ((a, 2), (b, 3), (c, 4))
            dp = compiled(expand_derivatives(Differential(v)(primitive)))
            h = 1.0e-6
            shifted(sign) = ntuple(j -> j == i ? point[j] + sign * h : point[j], 4)
            @test isapprox(dp(point...), (reference(shifted(1)...) - reference(shifted(-1)...)) / 2h; rtol = 1.0e-6)
        end
    end

    @testset "other working types keep their type" begin
        values = (0, 2.0^-30, 2, 1 / 2)
        g32 = Float32(2)^100 / (a * (Float32(1 / 16) * x + b)) + Float32(2)^100 / (a * (Float32(1 / 16) * x + c))
        p32 = integrate(g32, x, strict)
        F32 = compiled(p32)
        @test F32(Float32.(values)...) === Float32(0)
        @test exact_value(p32, values) == 0
        nearby32 = Float32.((1, 2.0^-30, 2, 1 / 2))
        @test F32(nearby32...) isa Float32
        @test isapprox(F32(nearby32...), Float32(exact_value(p32, nearby32)); rtol = 8eps(Float32))
        # Float64 and BigFloat evaluate their own working type.
        F64 = compiled(integrate(1 / (a * (x + b)) + 1 / (a * (x + c)), x, strict))
        @test F64(0.0, 1 / 16, 2.0, 1 / 2) isa Float64
        @test F64(0.0, 1 / 16, 2.0, 1 / 2) == 16 * (log(2.0) + log(0.5))
        @test F64(0, 1, 2, 3) isa Float64
        big_value = F64(big"0.0", big"0.0625", big"2.0", big"0.5")
        @test big_value isa BigFloat
        @test big_value == 0
    end
end

@testset "Risch declines parameter sums" begin
    @variables x a b
    zero_coefficient = (1 + a)^2 - a^2 - 2a - 1
    for f in (
            x / (1 + 1000000000 * (a - b)^2),
            x / (1 + 1000000000 * (a - b))^2,
            (zero_coefficient * g for g in (x, tan(x), exp(x), log(x), cosh(x)))...,
            zero_coefficient / (x + a),
        )
        @testset "$f" check_declined(f, x)
    end
end

@testset "Risch listed shapes without a generic antiderivative" begin
    @variables x a
    for f in (1 / (a * x + 1), exp(a * x), 1 / (a * x + 1)^2)
        @test SymbolicIntegration.contains_int(integrate(f, x, RischMethod()))
        @test_throws "singular" integrate(f, x, RischMethod(catch_errors = false))
    end
end

parameter_test_function(x, a) = x^2 + a
@register_symbolic parameter_test_function(x, a)

@testset "Risch unsupported shapes with symbolic parameters" begin
    @variables x a b c d t1 A[1:2]
    strict = RischMethod(catch_errors = false)
    for f in (
            a * (sinh(x) + sinh(2x)),
            a * (sinh(x) + sin(x)),
            a * (csc(x) + sec(x)),
            a * (log(x) + sin(x)),
            a * (sinh(x) + sinh(4x)),
            a * (sin(x) + cos(x) + csc(x) + sec(x)),
            a * (sin(x) + sin(4x)),
            a * (sin((2 // 3) * x) + sin((8 // 3) * x)),
            a * (tan(x) + tan(2x)),
            a * sin(x) + cos(b * x),
            a * exp(a * x) + b * exp(x),
            exp(x) * sin(x) + a * cos(3x),
            a * exp(exp(x)),
            a * exp(x^2),
            exp(x) / (a + exp(x)^3),
            a * sin(x)^4,
            (a - b) * tan(x)^8 * sin(2x),
            a * sech(x)^2 / csch(x)^4,
            (a + b) * sin(x)^128,
            A[1] * cosh(x)^128,
            (fun(x)^n * a for fun in (sin, cos, tan, sinh, cosh, tanh, sech, csch, coth) for n in (2, 4, 32))...,
            a * log(x),
            log(x + a),
            a * sinh(x),
            a * cosh(x),
            a * sin(x),
            a * atan(x),
            a * max(x, a),
            a * parameter_test_function(x, a),
            1 / ((x + a) * (x + b)),
            1 / (x^2 + a),
            1 / (a^2 * sin(x)^2 + b^2 * cos(x)^2),
            1 / (x + a)^3,
            a * x^5,
            x^a,
            a * exp(x) * sin(x),
            a * exp(1000 * x) * exp(x^2),
            (a + b + c + d) * x,
            a^5 * x,
            t1 * x,
        )
        @testset "$f" begin
            unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, strict)
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
        end
    end
end

@testset "Automatic selection with symbolic parameters" begin
    @variables x a
    Dx = Differential(x)
    trig_points = ((-0.8, -2), (0.3, 0), (1.1, 3))
    for (f, kwargs, points) in (
            (a * sin(3x + 5)^2 * cos(3x + 5), (;), trig_points),
            (a * sin(x)^2, (; use_gamma = true), trig_points),
            (a * (sin(x) + sin(4x)), (;), trig_points),
            (a * (sin((2 // 3) * x) + sin((8 // 3) * x)), (;), trig_points),
            (a * (csc(x) + sec(x)), (;), trig_points),
            (a * (sin(x) + cos(x) + csc(x) + sec(x)), (;), trig_points),
            (a * (log(x) + sin(x)), (;), ((0.8, -2), (0.3, 0), (1.1, 3))),
            (a * sin(x), (;), trig_points),
            (a * (sin(x) + cos(x)), (;), trig_points),
        )
        @testset "$f" begin
            g = integrate(f, x; kwargs...)
            @test !SymbolicIntegration.contains_int(g)
            df = expand_derivatives(Dx(g))
            for (xv, av) in points
                vals = Dict(x => xv, a => av)
                evaluate(y) = Symbolics.value(substitute(y, vals; fold = Val(true)))
                @test evaluate(df) ≈ evaluate(f)
            end
        end
    end
    for f in (a * (sinh(x) + sinh(2x)), a * (sinh(x) + sin(x)), a * (sinh(x) + sinh(4x)))
        @test isequal(Symbolics.unwrap(integrate(f, x)), Symbolics.unwrap(SymbolicIntegration.∫(f, x)))
    end
end

@testset "Parameter-free trigonometric powers" begin
    @variables x
    for g in (integrate(sin(x)^4, x, RischMethod(catch_errors = false)), integrate(sin(x)^4, x))
        df = expand_derivatives(Differential(x)(g))
        for xv in (-0.8, 0.3, 1.1, 3.4)
            evaluate(y) = Symbolics.value(substitute(y, Dict(x => xv); fold = Val(true)))
            @test evaluate(df) ≈ evaluate(sin(x)^4)
        end
    end
end

@testset "Risch float coefficients with symbolic parameters" begin
    @variables x a b
    exact = Rational{BigInt}
    cases = (
        0.5 * a * x => (exact(0.5) / 2) * a * x^2,
        0.5 * a * x + 0.25 * x^2 => (exact(0.5) / 2) * a * x^2 + (exact(0.25) / 3) * x^3,
        0.5 * a / (x + b) => exact(0.5) * a * log(abs(x + b)),
        0.5 * a * exp(2.0 * x) => (exact(0.5) / exact(2.0)) * a * exp(2.0 * x),
    )
    @testset "$f" for (f, primitive) in cases
        for catch_errors in (false, true)
            result = integrate(f, x, RischMethod(; catch_errors))
            @test isequal(Symbolics.unwrap(result), Symbolics.unwrap(primitive))
            df = expand_derivatives(Differential(x)(result))
            for (xv, av, bv) in ((0.7, 1.3, 2.1), (-1.9, -2.0, 0.4))
                values = Dict(Symbolics.unwrap.((x, a, b)) .=> (xv, av, bv))
                @test evaluate_in(Float64, df, values) ≈ evaluate_in(Float64, f, values)
            end
        end
    end
    for f in (0.5 * x + a * x, Inf * a * x)
        unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
        @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
    end
end

@testset "Risch symbolic parameter divisor and tangent regressions" begin
    @variables x a b c
    strict = RischMethod(catch_errors = false)

    @testset "coincident poles keep distinct divisors" begin
        for f in (
                1 / (a * (x + b)) + 1 / (c * (2x + 2b)),
                1 / (c * (2x + 2b)) + 1 / (a * (x + b)),
            )
            primitive = integrate(f, x, strict)
            df = expand_derivatives(Differential(x)(primitive))
            F_d = Symbolics.build_function(df, x, a, b, c; expression = Val(false))
            F_f = Symbolics.build_function(f, x, a, b, c; expression = Val(false))
            @test F_d(1.0, 2.0, 3.0, 5.0) ≈ F_f(1.0, 2.0, 3.0, 5.0)
            @test any(
                u -> isequal(
                    Symbolics.unwrap(primitive),
                    Symbolics.unwrap((1 / a + (1 // 2) / c) * log(abs(u))),
                ),
                (b + x, 2b + 2x),
            )
        end
        for f in (
                1 / (x + a) + 1 / (b * (2x + 2a)),
                1 / (b * (2x + 2a)) + 1 / (x + a),
            )
            primitive = integrate(f, x, strict)
            df = expand_derivatives(Differential(x)(primitive))
            F_d = Symbolics.build_function(df, x, a, b; expression = Val(false))
            F_f = Symbolics.build_function(f, x, a, b; expression = Val(false))
            @test F_d(1.0, 2.0, 3.0) ≈ F_f(1.0, 2.0, 3.0)
            @test any(
                u -> isequal(
                    Symbolics.unwrap(primitive),
                    Symbolics.unwrap((1 + (1 // 2) / b) * log(abs(u))),
                ),
                (a + x, 2a + 2x),
            )
        end
    end

    @testset "outer-divisor retry preserves call domain" begin
        f = exp(x / c) / (b * (a + c^2 * exp(x / c)))
        primitive = integrate(f, x, strict)
        @test isequal(
            Symbolics.unwrap(primitive),
            Symbolics.unwrap(log(abs(a + c^2 * exp(x / c))) / (b * c)),
        )
        df = expand_derivatives(Differential(x)(primitive))
        F_d = Symbolics.build_function(df, x, a, b, c; expression = Val(false))
        F_f = Symbolics.build_function(f, x, a, b, c; expression = Val(false))
        @test F_d(1.0, 2.0, 3.0, 5.0) ≈ F_f(1.0, 2.0, 3.0, 5.0)
    end

    @testset "negative integer parameter powers keep written divisor" begin
        for (f, expected) in (
                a^(-2) * x => (1 // 2) * x^2 / a^2,
                (a / b)^(-2) * x => (1 // 2) * b^2 * x^2 / a^2,
            )
            primitive = integrate(f, x, strict)
            @test isequal(Symbolics.unwrap(primitive), Symbolics.unwrap(expected))
        end
    end

    @testset "tangent primitives preserve native float return types" begin
        for f in (a * tan(a * x + b), tan(x + b) / a)
            primitive = integrate(f, x, strict)
            df = expand_derivatives(Differential(x)(primitive))
            F_p = Symbolics.build_function(primitive, x, a, b; expression = Val(false))
            F_d = Symbolics.build_function(df, x, a, b; expression = Val(false))
            F_f = Symbolics.build_function(f, x, a, b; expression = Val(false))
            for T in (Float16, Float32, Float64), xv in (T(0.5), T(2.5))
                pt = (xv, T(1.0), T(0.2))
                pv = F_p(pt...)
                dv = F_d(pt...)
                fv = F_f(pt...)
                @test pv isa T
                @test isfinite(pv)
                @test isapprox(dv, fv; rtol = 16eps(T), atol = 0)
            end
        end
    end
end

@testset "Risch held affine arithmetic" begin
    @variables x a b c
    ux, ua, ub, uc = Symbolics.unwrap.((x, a, b, c))
    held(op, args...) = Num(SymbolicUtils.term(op, Symbolics.unwrap.(args)...; type = Real))

    u_add = held(+, ux, ua)
    u_mul = held(*, ua, ux)
    u_div = held(/, ux, ua)
    u_aff_mul = held(+, held(*, ua, ux), ub)
    u_aff_div = held(+, held(/, ux, ua), ub)
    u_int8 = held(+, ux, held(*, Int8(2), ua))
    u_xc = held(/, ux, uc)
    u_xb = held(+, ux, ub)
    u_2x2b = held(+, held(*, 2, ux), held(*, 2, ub))
    u_s_xc = held(+, held(*, Float16(1 / 64), ux), uc)
    u_ax1 = held(+, held(*, ua, ux), 1)
    u_zero = held(+, ua, held(*, 0, ux))
    u_cancel = held(+, ux, held(*, -1, ux))

    e_add = exp(u_add)
    e_xc = exp(u_xc)
    canon_e_add = exp(x + a)
    canon_e_xc = exp(x / c)

    function check_both_modes(held_f, canon_f, points; compare_primitive = true)
        for catch_errors in (true, false)
            method = RischMethod(; catch_errors)
            held_p = integrate(held_f, x, method)
            canon_p = integrate(canon_f, x, method)
            held_df = expand_derivatives(Differential(x)(held_p))
            canon_df = expand_derivatives(Differential(x)(canon_p))
            F_hp = Symbolics.build_function(held_p, x, a, b, c; expression = Val(false))
            F_hd = Symbolics.build_function(held_df, x, a, b, c; expression = Val(false))
            F_cp = Symbolics.build_function(canon_p, x, a, b, c; expression = Val(false))
            F_cd = Symbolics.build_function(canon_df, x, a, b, c; expression = Val(false))
            F_f = Symbolics.build_function(canon_f, x, a, b, c; expression = Val(false))
            for pt in points
                values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> pt)
                ref = setprecision(() -> Float64(evaluate_in(BigFloat, canon_f, values)), BigFloat, 600)
                @test isfinite(evaluate_in(Float64, held_p, values))
                @test isfinite(F_hp(pt...))
                if compare_primitive
                    @test F_hp(pt...) ≈ F_cp(pt...) rtol = 16eps() atol = 16eps()
                else
                    p1, p2 = first(points), pt
                    @test (F_hp(p2...) - F_hp(p1...)) ≈ (F_cp(p2...) - F_cp(p1...)) rtol = 16eps() atol = 16eps()
                end
                @test evaluate_in(Float64, held_df, values) ≈ ref rtol = 16eps() atol = 16eps()
                @test F_hd(pt...) ≈ F_cd(pt...) rtol = 16eps() atol = 16eps()
                @test F_hd(pt...) ≈ F_f(pt...) rtol = 16eps() atol = 16eps()
            end
        end
    end

    @testset "simple and double poles" begin
        both_sides = ((1.0, 2.0, 3.0, 5.0), (-5.0, 2.0, 3.0, 5.0), (-3.5, 2.0, 3.0, 5.0))
        for (held_f, canon_f) in (
                (1 / u_add, 1 / (x + a)),
                (a / u_aff_mul, a / (a * x + b)),
                (1 / u_aff_div, 1 / (x / a + b)),
                (1 / u_div, 1 / (x / a)),
                (held(/, 1, u_add), 1 / (x + a)),
                (1 / u_int8, 1 / (x + 2a)),
                (held(/, 1, u_mul), 1 / (a * x)),
                (1 / u_add^2, 1 / (x + a)^2),
                (1 / u_div^2, 1 / (x / a)^2),
                (1 / u_aff_div^2, 1 / (x / a + b)^2),
                (a / u_aff_mul^2, a / (a * x + b)^2),
            )
            @testset "$canon_f" check_both_modes(held_f, canon_f, both_sides)
        end
    end

    @testset "elementary calls" begin
        trig_points = ((0.5, 1.0, 0.2, 5.0), (2.5, 1.0, 0.2, 5.0))
        exp_points = ((0.3, 2.0, 3.0, 5.0), (-0.7, -1.5, 2.0, 4.0))
        for (held_f, canon_f, pts) in (
                (a * exp(u_mul), a * exp(a * x), exp_points),
                (held(*, ua, exp(u_mul)), a * exp(a * x), exp_points),
                (exp(u_add), exp(x + a), exp_points),
                (exp(u_div), exp(x / a), exp_points),
                (a * tan(u_aff_mul), a * tan(a * x + b), trig_points),
                (tan(u_add), tan(x + a), trig_points),
                (a * atan(u_aff_mul) / (1 + u_aff_mul^2), a * atan(a * x + b) / (1 + (a * x + b)^2), exp_points),
            )
            @testset "$canon_f" check_both_modes(held_f, canon_f, pts)
        end

        for catch_errors in (true, false)
            p_held = integrate(a * exp(u_mul), x, RischMethod(; catch_errors))
            p_canon = integrate(a * exp(a * x), x, RischMethod(; catch_errors))
            @test isequal(Symbolics.unwrap(p_canon), Symbolics.unwrap(exp(a * x)))
            F_held = Symbolics.build_function(p_held, x, a; expression = Val(false))
            F_canon = Symbolics.build_function(p_canon, x, a; expression = Val(false))
            @test F_held(2.0, 0.0) == 1.0
            @test F_canon(2.0, 0.0) == 1.0
            @test evaluate_in(Float64, p_held, Dict(ux => 2.0, ua => 0.0)) == 1.0
        end
    end

    @testset "exponential quotients" begin
        q_points = ((1.0, 2.0, 3.0, 5.0), (1.0, 2.0, -150.0, 5.0))
        retry_points = ((1.0, 2.0, 3.0, 5.0), (1.0, -50.0, 3.0, 5.0))
        for (held_f, canon_f, pts) in (
                (e_add / held(+, ub, e_add), canon_e_add / (b + canon_e_add), q_points),
                (c * e_add / held(+, ub, held(*, uc, e_add)), c * canon_e_add / (b + c * canon_e_add), q_points),
                (e_add / held(+, ub, held(/, e_add, uc)), canon_e_add / (b + canon_e_add / c), q_points),
                (
                    e_xc / (b * held(+, ua, held(*, c^2, e_xc))),
                    canon_e_xc / (b * (a + c^2 * canon_e_xc)),
                    retry_points,
                ),
            )
            @testset "$canon_f" check_both_modes(held_f, canon_f, pts)
        end
    end

    @testset "two-pole held cases and Float16" begin
        mixed_points = ((1.0, 2.0, -5.0, 1.0), (1.0, -3.0, 4.0, 1.0))
        check_both_modes(1 / u_add + 1 / u_xb, 1 / (x + a) + 1 / (x + b), mixed_points)
        check_both_modes(
            1 / (a * u_xb) + 1 / (c * u_2x2b),
            1 / (a * (x + b)) + 1 / (c * (2x + 2b)),
            ((1.0, 2.0, 3.0, 5.0), (-5.0, 2.0, 3.0, 5.0));
            compare_primitive = false,
        )

        s = Float16(1 / 64)
        point = Float16.((0, 1 / 16384, 64, 1 / 64))
        values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> point)
        f_held = 1 / (a * u_xb) + s / (a * u_s_xc)
        for catch_errors in (true, false)
            primitive = integrate(f_held, x, RischMethod(; catch_errors))
            df = expand_derivatives(Differential(x)(primitive))
            generated = Symbolics.build_function(primitive, x, a, b, c; expression = Val(false))
            generated_df = Symbolics.build_function(df, x, a, b, c; expression = Val(false))
            @test evaluate_in(Float16, primitive, values) == Float16(0)
            @test generated(point...) == Float16(0)
            @test generated(point...) isa Float16
            @test evaluate_in(Float16, df, values) == Float16(16640)
            @test generated_df(point...) == Float16(16640)
            @test generated_df(point...) isa Float16
            nearby = Float16.((1, 1 / 16384, 64, 1 / 64))
            nearby_values = Dict(Symbolics.unwrap.((x, a, b, c)) .=> nearby)
            nearby_ref = setprecision(() -> Float16(evaluate_in(BigFloat, primitive, Dict(Symbolics.unwrap.((x, a, b, c)) .=> BigFloat.(nearby)))), BigFloat, 256)
            @test isfinite(evaluate_in(Float16, primitive, nearby_values))
            @test evaluate_in(Float16, primitive, nearby_values) ≈ nearby_ref
            @test generated(nearby...) ≈ nearby_ref
        end
    end

    @testset "held singularity and zero-slope declines" begin
        for f in (1 / u_ax1, exp(u_mul), 1 / u_ax1^2)
            @test SymbolicIntegration.contains_int(integrate(f, x, RischMethod()))
            @test_throws "singular" integrate(f, x, RischMethod(catch_errors = false))
        end
        for f in (1 / u_zero, exp(u_zero), a / u_cancel)
            unevaluated = Symbolics.unwrap(SymbolicIntegration.∫(f, x))
            @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), unevaluated)
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end
    end

    @testset "affine_slope rejects invalid fractions" begin
        _, gs = SymbolicIntegration.polynomial_ring(SymbolicIntegration.Nemo.QQ, [:a, :x])
        pa, px = gs
        z = zero(pa) // one(pa)
        @test SymbolicIntegration.affine_slope(z + (pa * px + 1) // 2, 2) == pa // 2
        @test_throws SymbolicIntegration.NotImplementedError SymbolicIntegration.affine_slope(z + 0 * px + pa, 2)
        @test_throws SymbolicIntegration.NotImplementedError SymbolicIntegration.affine_slope(z + pa // px, 2)
        @test_throws SymbolicIntegration.NotImplementedError SymbolicIntegration.affine_slope(z + px^2 + pa, 2)
    end
end

@testset "Risch parameterized path declines non-symbol coordinates" begin
    @variables a t u(t) xs[1:1]
    strict = RischMethod(catch_errors = false)
    relaxed = RischMethod(catch_errors = true)
    for v in (xs[1], u, Differential(t)(u)), f in (1 / (v + a), a * v, a * exp(a * v), a)
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, v, strict)
        unevaluated = integrate(f, v, relaxed)
        @test isequal(Symbolics.unwrap(unevaluated), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(v)))
    end
end

struct PoleTestScalar <: Real
    val::Float64
end
Base.:+(x::PoleTestScalar, y::PoleTestScalar) = PoleTestScalar(x.val + y.val)
Base.:-(x::PoleTestScalar, y::PoleTestScalar) = PoleTestScalar(x.val - y.val)
Base.:*(x::PoleTestScalar, y::PoleTestScalar) = PoleTestScalar(x.val * y.val)
Base.:/(x::PoleTestScalar, y::PoleTestScalar) = PoleTestScalar(x.val / y.val)
Base.abs(x::PoleTestScalar) = PoleTestScalar(abs(x.val))
Base.log(x::PoleTestScalar) = PoleTestScalar(log(x.val))
Base.promote_rule(::Type{PoleTestScalar}, ::Type{<:Real}) = PoleTestScalar
Base.convert(::Type{PoleTestScalar}, x::Real) = PoleTestScalar(Float64(x))
Base.convert(::Type{PoleTestScalar}, x::PoleTestScalar) = x

struct PoleTestDual <: Real
    val::Float64
    der::Float64
end
Base.:+(x::PoleTestDual, y::PoleTestDual) = PoleTestDual(x.val + y.val, x.der + y.der)
Base.:-(x::PoleTestDual, y::PoleTestDual) = PoleTestDual(x.val - y.val, x.der - y.der)
Base.:-(x::PoleTestDual) = PoleTestDual(-x.val, -x.der)
Base.:*(x::PoleTestDual, y::PoleTestDual) = PoleTestDual(x.val * y.val, x.val * y.der + x.der * y.val)
Base.:/(x::PoleTestDual, y::PoleTestDual) = PoleTestDual(x.val / y.val, (x.der * y.val - x.val * y.der) / y.val^2)
Base.abs(x::PoleTestDual) = x.val < 0 ? -x : x
Base.log(x::PoleTestDual) = PoleTestDual(log(x.val), x.der / x.val)
Base.float(x::PoleTestDual) = x
Base.promote_rule(::Type{PoleTestDual}, ::Type{<:Real}) = PoleTestDual
Base.convert(::Type{PoleTestDual}, x::Real) = PoleTestDual(Float64(x), 0.0)
Base.convert(::Type{PoleTestDual}, x::PoleTestDual) = x

@testset "Risch two-pole intermediate overflow, cancellation and generic evaluation" begin
    @variables x a b c y
    key = Symbolics.unwrap.((x, a, b, c))
    compiled(expr) = Symbolics.build_function(expr, x, a, b, c; expression = Val(false))
    folded(expr, pt) = Symbolics.value(substitute(expr, Dict(x => pt[1], a => pt[2], b => pt[3], c => pt[4]); fold = Val(true)))
    eval_dict(pt) = Dict(key .=> pt)

    function check_exact_modes(f, pt, ref_fn; rtol = 0)
        T = typeof(first(pt))
        ref_big = setprecision(() -> ref_fn(BigFloat.(pt)...), BigFloat, 512)
        expected = T(ref_big)
        @test isfinite(expected)
        for catch_errors in (false, true)
            p = integrate(f, x, RischMethod(; catch_errors))
            F = compiled(p)
            v_comp = F(pt...)
            v_fold = folded(p, pt)
            v_eval = evaluate_in(T, p, eval_dict(pt))
            for v in (v_comp, v_fold, v_eval)
                @test v isa T
                @test isfinite(v)
                if rtol == 0
                    @test v === expected
                else
                    @test isapprox(v, expected; rtol)
                end
            end
        end
        return
    end

    @testset "Repro A: affine sums overflow before paired log" begin
        f = 1 / (a * (x + b)) - 1 / (a * (x + c))
        pt = Float16.((65504, 1 / 16, 32752, 16376))
        check_exact_modes(f, pt, (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av)
    end

    @testset "Repro B: divisor square overflows before paired log" begin
        f = 1 / (a^2 * (x + b)) - 1 / (a^2 * (x + c))
        pt = Float16.((0, 256, 2, 0.5))
        check_exact_modes(f, pt, (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av^2)
    end

    @testset "numerator overflow, Float32-exceeding products, and conditioned cancellation" begin
        f_num = b^4 / (a^4 * (x + c)) - b^4 / (a^4 * (x + 1))
        check_exact_modes(
            f_num,
            Float16.((0, 65504, 65504, 2)),
            (xv, av, bv, cv) -> (bv^4 / av^4) * log(abs((xv + cv) / (xv + 1))),
        )

        f_cancel = 1 / (c^4 * (x + b^4 / a^4)) - 1 / (c^4 * x)
        check_exact_modes(
            f_cancel,
            Float16.((1, 65504, 1 / 16, 2.0^-20)),
            (xv, av, bv, cv) -> log1p(bv^4 / (av^4 * xv)) / cv^4,
        )

        f_ratio = 1 / (2a * (x + b)) - 1 / (3a * (x + c))
        for av in (Float16(1 / 16), Float16(256))
            check_exact_modes(
                f_ratio,
                (Float16(0), av, Float16(4), Float16(8)),
                (xv, av_, bv, cv) -> log(abs(xv + bv)) / (2av_) - log(abs(xv + cv)) / (3av_),
            )
        end

        f_a = 1 / (a * (x + b)) - 1 / (a * (x + c))
        check_exact_modes(
            f_a,
            Float32.((3.0f38, 1 / 16, 2.0f38, 1.0f38)),
            (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av,
        )
        f_b = 1 / (a^2 * (x + b)) - 1 / (a^2 * (x + c))
        check_exact_modes(
            f_b,
            Float32.((0, 1.0f20, 2, 0.5)),
            (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av^2,
        )
    end

    @testset "valid signed poles" begin
        f_a = 1 / (a * (x + b)) - 1 / (a * (x + c))
        check_exact_modes(
            f_a,
            Float16.((-65504, 1 / 16, -32752, -16376)),
            (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av,
        )

        f_b = 1 / (a^2 * (x + b)) - 1 / (a^2 * (x + c))
        check_exact_modes(
            f_b,
            Float16.((-1, 256, -1, 1.5)),
            (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av^2,
        )

        pt_signed = Float16.((-3, 1 / 16, 1, 5))
        check_exact_modes(
            f_a,
            pt_signed,
            (xv, av, bv, cv) -> log(abs((xv + bv) / (xv + cv))) / av,
        )
        p_signed = integrate(f_a, x, RischMethod(catch_errors = false))
        dF = compiled(expand_derivatives(Differential(x)(p_signed)))
        direct = compiled(f_a)
        @test dF(pt_signed...) === Float16(-16)
        @test direct(pt_signed...) === Float16(-16)
    end

    @testset "generic types, AD, partial substitution, precision isolation and edge safety" begin
        f_a = 1 / (a * (x + b)) - 1 / (a * (x + c))
        p_a = integrate(f_a, x, RischMethod(catch_errors = false))
        F = compiled(p_a)

        # Global MPFR precision is untouched even under custom precision.
        prev_prec = precision(BigFloat)
        setprecision(BigFloat, 80) do
            @test F(Float16.((65504, 1 / 16, 32752, 16376))...) === Float16(2.918)
            @test precision(BigFloat) == 80
            @test F(Float32.((3.0f38, 1 / 16, 2.0f38, 1.0f38))...) isa Float32
            @test precision(BigFloat) == 80
        end
        @test precision(BigFloat) == prev_prec

        # Generic numeric return types and accuracy.
        v64 = F(1.0, 2.0, 3.0, 5.0)
        @test v64 isa Float64
        @test v64 ≈ log(4.0 / 6.0) / 2.0
        v_int = F(1, 2, 3, 5)
        @test v_int isa Float64
        @test v_int ≈ log(4.0 / 6.0) / 2.0
        v_rat = F(1 // 1, 2 // 1, 3 // 1, 5 // 1)
        @test v_rat isa Float64
        @test v_rat ≈ log(4.0 / 6.0) / 2.0
        v_big = F(big"1.0", big"2.0", big"3.0", big"5.0")
        @test v_big isa BigFloat
        @test v_big ≈ log(big"4.0" / big"6.0") / big"2.0"
        v_c = F(1.0 + 2.0im, 2.0, 3.0, 5.0)
        @test v_c isa ComplexF64
        @test v_c ≈ (log(abs(4.0 + 2.0im)) - log(abs(6.0 + 2.0im))) / 2.0

        # Type stability for compiled calls.
        @test Base.return_types(F, (Float16, Float16, Float16, Float16)) == [Float16]
        @test Base.return_types(F, (Float32, Float32, Float32, Float32)) == [Float32]
        @test Base.return_types(F, (Float64, Float64, Float64, Float64)) == [Float64]
        @test Base.return_types(F, (BigFloat, BigFloat, BigFloat, BigFloat)) == [BigFloat]
        @test Base.return_types(F, (ComplexF64, Float64, Float64, Float64)) == [ComplexF64]

        # Custom scalar without `float` defined and dual-number AD.
        v_custom = F(PoleTestScalar(1.0), PoleTestScalar(2.0), PoleTestScalar(3.0), PoleTestScalar(5.0))
        @test v_custom isa PoleTestScalar
        @test v_custom.val ≈ log(4.0 / 6.0) / 2.0

        v_dual_x = F(PoleTestDual(1.0, 1.0), PoleTestDual(2.0, 0.0), PoleTestDual(3.0, 0.0), PoleTestDual(5.0, 0.0))
        @test v_dual_x isa PoleTestDual
        @test v_dual_x.val ≈ log(4.0 / 6.0) / 2.0
        @test v_dual_x.der ≈ 1 / (2.0 * 4.0) - 1 / (2.0 * 6.0)

        v_dual_a = F(PoleTestDual(1.0, 0.0), PoleTestDual(2.0, 1.0), PoleTestDual(3.0, 0.0), PoleTestDual(5.0, 0.0))
        @test v_dual_a.der ≈ -log(4.0 / 6.0) / 4.0

        # Partial symbolic substitution and differentiation.
        p_sub_y = substitute(p_a, Dict(x => 2y + 1))
        dy = expand_derivatives(Differential(y)(p_sub_y))
        F_dy = Symbolics.build_function(dy, y, a, b, c; expression = Val(false))
        @test F_dy(0.5, 2.0, 3.0, 5.0) ≈ 2 * (1 / (2.0 * 5.0) - 1 / (2.0 * 7.0))

        p_sub_b = substitute(p_a, Dict(b => Float16(32752)))
        F_sub_b = Symbolics.build_function(p_sub_b, x, a, c; expression = Val(false))
        @test F_sub_b(Float16(65504), Float16(1 / 16), Float16(16376)) === Float16(2.918)

        # Non-finite inputs and internal zero-division return Float16 without throwing.
        @test F(Float16(NaN), Float16(1), Float16(2), Float16(3)) isa Float16
        @test isnan(F(Float16(NaN), Float16(1), Float16(2), Float16(3)))
        @test F(Float16(Inf), Float16(1), Float16(2), Float16(3)) isa Float16
        p_div = integrate(1 / (x + a / b) + 1 / (x + c), x, RischMethod(catch_errors = false))
        F_div = compiled(p_div)
        v_div = F_div(Float16(1), Float16(1), Float16(0), Float16(2))
        @test v_div isa Float16
        @test isinf(v_div)
    end
end
