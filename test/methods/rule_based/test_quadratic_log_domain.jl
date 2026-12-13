using Test
using SymbolicIntegration
using Symbolics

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

@testset "Irrational quadratic coefficients" begin
    @variables x
    lower = big(3141592653589793) // big(10)^15
    upper = big(3141592653589794) // big(10)^15
    near = setprecision(BigFloat, 512) do
        Rational{BigInt}(nextfloat(BigFloat(π)))
    end
    for (a, b, c, expected) in (
            (-3, π, -2, true), (-3, ℯ, -2, true),
            (-lower^2 / 4, π, -1, false), (-upper^2 / 4, π, -1, true),
            (-near^2 / 4, π, -1, false), (1, π, 1, false),
            (-3, Base.MathConstants.eulergamma, -2, false),
            (-3, x, -2, false),
        )
        @test SymbolicIntegration.negative_definite_quadratic(a, b, c) == expected
    end
    for k in (π, ℯ)
        q = -3 + k * x - 2x^2
        integrand = (k - 4x) / q
        for args in ((), (RuleBasedMethod(),)), catch_errors in (true, false)
            result = integrate(
                integrand, x, args...;
                catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors
            )
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            f = Symbolics.build_function(result, x; expression = Val(false))
            df = Symbolics.build_function(derivative, x; expression = Val(false))
            expected = Symbolics.build_function(integrand, x; expression = Val(false))
            for T in (Float64, BigFloat), point in (-2, 0, 1, 2)
                value = T(point)
                @test isfinite(f(value))
                @test f(value) ≈ log(3 - k * value + 2value^2)
                @test df(value) ≈ expected(value)
            end
        end
    end
end

@testset "Quadratic logarithm unchanged cases" begin
    @variables x a
    for q in (1 + x + x^2, -1 + x + x^2, a + x + x^2),
            args in ((), (RuleBasedMethod(),)), catch_errors in (true, false)
        integrand = (1 + 2x) / q
        result = integrate(
            integrand, x, args...;
            catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors
        )
        @test isequal(simplify(result - log(q)), 0)
    end
end
