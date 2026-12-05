using Test
using SymbolicIntegration
using Symbolics

@testset "Polynomial logarithm rules" begin
    @variables x a
    cases = (
        ("1_1_1_7_6", (1 + 2x) / (1 + x + x^2), (-2.0, 2.0)),
        ("1_1_1_7_6", (1 + 2x) / (-1 - x - x^2), (-2.0, 2.0)),
        ("1_1_1_7_6", 2x / (x^2 - 1), (-2.0, 2.0)),
        ("1_1_3_2_2", x / (1 + x^2), (-2.0, 2.0)),
        ("1_1_3_2_2", x / (-1 - x^2), (-2.0, 2.0)),
        ("1_1_3_2_2", x / (x^2 - 1), (-2.0, 2.0)),
    )
    for (id, integrand, points) in cases
        index = findfirst(==(id), SymbolicIntegration.IDENTIFIERS)
        result = Num(SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(integrand), Symbolics.value(x)))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        f = Symbolics.build_function(result, x; expression = Val(false))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        expected = Symbolics.build_function(integrand, x; expression = Val(false))
        for point in points
            @test isfinite(f(point))
            @test df(point) ≈ expected(point)
        end
    end
    for (id, integrand, expected) in (
            ("1_1_1_7_6", (1 + 2x) / (a + x + x^2), log(a + x + x^2)),
            ("1_1_3_2_2", x / (a + x^2), log(a + x^2) / 2),
            ("1_1_3_2_2", x^2 / (1 + x^3), log(1 + x^3) / 3),
        )
        index = findfirst(==(id), SymbolicIntegration.IDENTIFIERS)
        result = Num(SymbolicIntegration.rule3(SymbolicIntegration.RULES[index], Symbolics.value(integrand), Symbolics.value(x)))
        @test isequal(simplify(result - expected; expand = true), 0)
    end
end

@testset "Composed quadratic denominator" begin
    @variables x a
    for q in (-1 - x^2 + x^3 - x^4, -1 + 3x^2 - x^4, a - x^2 - x^4, -1 - x^2 - x^4 + sin(x))
        @test !SymbolicIntegration.negative_definite_composed_quadratic(Symbolics.value(q), Symbolics.value(x))
    end
    integrand = 2x * (1 + 2x^2) / (-1 - x^2 - x^4)
    result = integrate(integrand, x, RuleBasedMethod())
    derivative = Symbolics.expand_derivatives(Differential(x)(result))
    f = Symbolics.build_function(result, x; expression = Val(false))
    df = Symbolics.build_function(derivative, x; expression = Val(false))
    expected = Symbolics.build_function(integrand, x; expression = Val(false))
    for point in (-2.0, -0.5, 0.0, 0.5, 2.0)
        @test isfinite(f(point))
        @test df(point) ≈ expected(point)
    end
end
