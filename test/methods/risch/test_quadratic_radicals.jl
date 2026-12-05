@testset "Risch integration of quadratic radicals" begin
    @variables x
    method = RischMethod(catch_errors = false)
    evaluate(f, t) = Symbolics.value(substitute(f, Dict(x => t); fold = Val(true)))
    cases = (
        ("positive radicand", 1 / sqrt(x^2 + 1), (-1.0e9, -1.0, 0.0, 1.0, 10.0)),
        ("split domain", 1 / sqrt(x^2 - 2x - 3), (-7.0, -2.0, 4.0, 9.0)),
        ("bounded domain", 1 / sqrt(-x^2 + 2x), (0.1, 0.75, 1.0, 1.25, 1.9)),
        ("irrational leading root", 1 / sqrt(2x^2 + 1), (-3.0, -0.5, 0.0, 0.5, 3.0)),
        ("irrational vertex root", 1 / sqrt(2 - x^2), (-1.3, -0.5, 0.0, 0.5, 1.3)),
        ("irrational bounded radicand with a denominator", 1 / (2 + sqrt(2 - x^2)), (-1.3, -0.5, 0.0, 0.5, 1.3)),
        ("positive half-integer power", (x^2 + 1)^(3 // 2), (-2.0, -0.5, 0.0, 0.5, 2.0)),
        (
            "mixed rational expression",
            (x + sqrt(x^2 + 1)) / (2 + sqrt((x - 1) * (x + 1) + 2)),
            (-4.0, -1.0, 0.0, 1.0, 4.0),
        ),
        ("negative half-integer power", (x^2 + 1)^(-3 // 2), (-2.0, -0.5, 0.0, 0.5, 2.0)),
        ("perfect square across its zero", sqrt(x^2 - 2x + 1), (-4.0, 0.9, 1.0, 1.1, 4.0)),
        ("reciprocal of a perfect square root", 1 / sqrt(2x^2 - 4x + 2), (-4.0, 0.9, 1.1, 4.0)),
        ("perfect square with an inactive pole", 1 / (x + sqrt(x^2 - 2x + 1)), (-4.0, 1 // 2, 1.0, 1.5, 4.0)),
    )

    for (name, integrand, points) in cases
        @testset "$name" begin
            result = integrate(integrand, x, method)
            @test isequal(collect(Symbolics.get_variables(result)), [Symbolics.unwrap(x)])
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for point in points
                value = evaluate(derivative, point)
                @test value isa Real && value ≈ evaluate(integrand, point)
            end
        end
    end

    @testset "Finite primitives at radicand zeros" begin
        for (integrand, interior) in ((sqrt(x^2 - 1), (-1.5, 1.5)), (sqrt(1 - x^2), (-0.5, 0.5)))
            result = integrate(integrand, x, method)
            @test all(point -> isfinite(evaluate(result, point)), (-1, 1))
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for point in interior
                @test evaluate(derivative, point) ≈ evaluate(integrand, point)
            end
        end

        result = integrate(1 / (x + sqrt(x^2 - 2x + 1)), x, method)
        step = 1 // 10_000
        @test (evaluate(result, 1) - evaluate(result, 1 - step)) / step ≈ 1
    end

    @testset "Outside the real Euler substitutions" begin
        for integrand in (sqrt(-1 - x^2), sqrt(-x^2 + 2x - 1), cbrt(x^2 + 1), sqrt(x^2 + 1) + sqrt(x^2 - 1))
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, RischMethod())))
        end
    end
end
