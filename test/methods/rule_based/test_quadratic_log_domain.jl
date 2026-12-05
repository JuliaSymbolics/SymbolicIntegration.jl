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
