using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils: @syms

@testset "Quadratic logarithm domain" begin
    @variables x a
    for (q, points) in (
            (1 + x + x^2, (-2.0, 2.0)),
            (-1 - x - x^2, (-2.0, 2.0)),
            (-1 - x^2, (-2.0, 2.0)),
            (x^2 - 1, (-2.0, 2.0)),
        )
        integrand = Symbolics.expand_derivatives(Differential(x)(q)) / q
        result = integrate(integrand, x, RuleBasedMethod())
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        expected = Symbolics.build_function(integrand, x; expression = Val(false))
        for point in points
            @test isfinite(f(point))
            @test df(point) ≈ expected(point)
        end
    end
    q = a + x + x^2
    result = integrate((1 + 2x) / q, x, RuleBasedMethod())
    @test isequal(simplify(result - log(q)), 0)
    for method in (RuleBasedMethod(), nothing)
        integrand = 1 / (x^4 + 1)
        result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        for point in (-5.0, -1.0, 0.0, 1.0, 5.0)
            @test isfinite(f(point))
            @test df(point) ≈ 1 / (point^4 + 1)
        end
    end
end

@testset "Negative-definite quadratic with divisions" begin
    @variables x
    q = -3 // 2 + x / 3 - 2x^2
    integrand = (1 // 3 - 4x) / q
    for (name, args) in (("default", ()), ("rule-based", (RuleBasedMethod(),)))
        @testset "$name" begin
            result = integrate(integrand, x, args...)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for nanmath in (true, false)
                f = Symbolics.build_function(result, x; expression = Val(false), nanmath = nanmath)
                df = Symbolics.build_function(derivative, x; expression = Val(false), nanmath = nanmath)
                expected = Symbolics.build_function(integrand, x; expression = Val(false), nanmath = nanmath)
                for T in (Float64, BigFloat), point in (-2, -1 // 2, 0, 1 // 4, 2)
                    value = f(T(point))
                    @test value isa Real && isfinite(value)
                    @test df(T(point)) ≈ expected(T(point))
                end
            end
        end
    end
end

@testset "Negative-definite quadratic in a power of x" begin
    @variables x a
    for q in (-1 - x^2 + x^3 - x^4, -1 + 3x^2 - x^4, a - x^2 - x^4, -1 - x^2 - x^4 + sin(x))
        @test !SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
    end
    index = findfirst(==("1_1_1_7_6"), SymbolicIntegration.IDENTIFIERS)
    rule_1_1_1_7_6 = f -> SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(f), Symbolics.value(x))
    @test isequal(simplify(Num(rule_1_1_1_7_6((1 + 2x) / (a + x + x^2))) - log(a + x + x^2)), 0)
    for (integrand, method) in (
            ((1 + 2x) / (-1 - x - x^2), rule_1_1_1_7_6),
            (2x * (1 + 2x^2) / (-1 - x^2 - x^4), f -> integrate(f, x, RuleBasedMethod())),
            (2x * (1 + 2x^2) / (-1 - x^2 - x^4), f -> integrate(f, x)),
        )
        result = Num(method(integrand))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        expected = Symbolics.build_function(integrand, x; expression = Val(false))
        for point in (-2.0, -0.5, 0.0, 0.5, 2.0), T in (Float64, BigFloat)
            @test isfinite(f(T(point)))
            @test df(T(point)) ≈ expected(T(point))
        end
    end
end

@testset "Binomial logarithm domain" begin
    @variables x a
    for (n, c, d) in ((4, 1, 1), (6, 2, 3), (8, 3 // 2, 1 // 2))
        q = -c - d * x^n
        integrand = n * d * x^(n - 1) / q
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            @test isequal(simplify(result + log(-q)), 0)
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            f = Symbolics.build_function(result, x; expression = Val(false))
            df = Symbolics.build_function(derivative, x; expression = Val(false))
            for T in (Float64, BigFloat), point in (-2, -1, 0, 1, 2)
                v = T(point)
                @test f(v) ≈ -log(T(c) + T(d) * v^n)
                @test df(v) ≈ -T(n * d) * v^(n - 1) / (T(c) + T(d) * v^n)
            end
        end
    end
    for (c, d, n) in ((-1.0, -1.0, 4), (-1, -1.0, 6), (a, -1, 4), (-1, -1, 3))
        @test !SymbolicIntegration.negative_definite_binomial(Symbolics.value(c), Symbolics.value(d), n)
    end
    for q in (-1 - x^3, 1 - x^4, -1 + x^4, 1 + x^4, a - x^4)
        n = isequal(q, -1 - x^3) ? 3 : 4
        integrand = x^(n - 1) / q
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            coefficient = isequal(q, 1 + x^4) || isequal(q, -1 + x^4) ? 1 : -1
            @test isequal(simplify(result - (1 // (coefficient * n)) * log(q); expand = true), 0)
        end
    end
end

@testset "Binomial logarithm coefficient and exponent types" begin
    @variables x
    exact(v) = v isa Rational ? big(numerator(v)) // big(denominator(v)) : big(v)
    # (a, b, n) in the integrand x^(n - 1) / (a + b * x^n)
    negated = (
        (-1, -1, Int8(4)),
        (-1, -1, UInt8(4)),
        (-1, Int8(-100), 4),
        (-1, Int64(-2)^61, 4),
        (-1, -3_000_000_000_000_000_000, big(4)),
        (-1, big(-1), UInt64(4)),
        (-1, Int128(-1), UInt64(4)),
        (-3 // 2, -5 // 3, 4),
    )
    declined = (
        (-1, -1, UInt64(4)),
        (-1, -1, UInt128(4)),
        (-1, -3_000_000_000_000_000_000, 4),
        (-1, Int64(-2)^61 - 1, 4),
        (-1, typemin(Int64), big(4)),
        (typemin(Int64), -1, 4),
        (typemin(Int64), big(-1), 4),
    )
    for (cases, negate) in ((negated, true), (declined, false)), (a, b, n) in cases
        @test SymbolicIntegration.negative_definite_binomial(a, b, n) == negate
        q = a + b * x^n
        integrand = x^(n - one(n)) / q
        for method in (nothing, RuleBasedMethod())
            result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
            if negate
                f = Symbolics.build_function(result, x; expression = Val(false))
                for point in big.((-2, 0, 2))
                    @test f(point) ≈ log(-exact(a) - exact(b) * point^4) / (exact(b) * big(n))
                end
            else
                @test isequal(result, log(q) / (b * n))
            end
        end
    end
end

@testset "Affine reciprocal logarithm domain" begin
    @variables x a b
    # (integrand, parameter values, pole, primitive `log(abs(affine)) * scale`)
    cases = (
        (1 / (x + 1), (0, 1), -1, v -> log(abs(v + 1))),
        (1 / (1 - x), (0, 1), 1, v -> -log(abs(1 - v))),
        (3 / (2x + 3), (0, 1), -3 // 2, v -> 3 * log(abs(2v + 3)) / 2),
        (1 / (a + b * x), (2, 5), -2 // 5, v -> log(abs(2 + 5v)) / 5),
        (1 / (a + b * x), (-2, -5), -2 // 5, v -> -log(abs(-2 - 5v)) / 5),
        (1 / (x + a / b), (2, 1), -2, v -> log(abs(v + 2))),
        (1 / (a * (x + b)), (2, 5), -5, v -> log(abs(v + 5)) / 2),
    )
    for (integrand, parameters, pole, primitive) in cases, method in (nothing, RuleBasedMethod())
        result = isnothing(method) ? integrate(integrand, x) : integrate(integrand, x, method)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for nanmath in (true, false)
            f = Symbolics.build_function(result, x, a, b; expression = Val(false), nanmath)
            df = Symbolics.build_function(derivative, x, a, b; expression = Val(false), nanmath)
            expected = Symbolics.build_function(integrand, x, a, b; expression = Val(false))
            for T in (Float64, BigFloat), offset in (-3, -1 // 2, 1 // 2, 3)
                point = (T(pole + offset), T.(parameters)...)
                @test f(point...) ≈ primitive(point[1])
                @test df(point...) ≈ expected(point...)
            end
        end
    end
end

@testset "Complex affine reciprocal keeps the complex logarithm" begin
    @syms z::Complex{Real} w::Number t::Real
    for (integrand, variable) in (
            (1 / (1 + z), z),
            (1 / (1 + w), w),
            (1 / (t + im), t),
            (1 / (1 + im * t), t),
        )
        result = SymbolicIntegration.integrate_rule_based(integrand, variable)
        @test !SymbolicIntegration.contains_op(abs, result)
        @test SymbolicIntegration.contains_op(log, result)
    end
end
