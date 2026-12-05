@testset "Risch integration of linear radicals" begin
    @variables x y
    method = RischMethod(catch_errors = false)
    cases = (
        ("square root", x * sqrt(1 + 3x), t -> t * sqrt(1 + 3t), (-0.25, 0.0, 2.0), -0.5),
        (
            "negative slope with a pole", sqrt(1 - 2x) / (x + 3 // 2),
            t -> sqrt(1 - 2t) / (t + 3 // 2), (-3.0, -2.0, -1.0, 0.25), 0.75,
        ),
        (
            "cube root with a pole", 1 / (1 + cbrt(1 - 2x)),
            t -> 1 / (1 + cbrt(1 - 2t)), (-1.0, 0.25, 0.75, 1.25, 2.0), nothing,
        ),
        (
            "negative fractional power", (1 + 2x)^(-2 // 5),
            t -> abs(1 + 2t)^(-2 // 5), (-2.0, -0.75, -0.25, 1.0), nothing,
        ),
        (
            "several powers of one radicand", (sqrt(2x + 1) + (2x + 1)^(2 // 3)) / (2x + 1)^(1 // 4),
            t -> (sqrt(2t + 1) + cbrt(2t + 1)^2) / sqrt(sqrt(2t + 1)), (-0.25, 0.0, 2.0), -0.75,
        ),
        ("odd root of the variable", cbrt(x), cbrt, (-8.0, -0.125, 0.125, 8.0), nothing),
    )

    for (name, integrand, expected, points, outside) in cases
        @testset "$name" begin
            result = integrate(integrand, x, method)
            @test isequal(collect(Symbolics.get_variables(result)), [Symbolics.unwrap(x)])
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for point in points
                value = Symbolics.value(substitute(derivative, Dict(x => point); fold = Val(true)))
                @test value isa Real && value ≈ expected(point)
            end
            if outside !== nothing
                @test_throws DomainError substitute(result, Dict(x => outside); fold = Val(true))
            end
        end
    end

    @testset "Outside the rationalizing substitution" begin
        for integrand in (sqrt(1 + x^2), sqrt(1 + x) + cbrt(2 + x), exp(sqrt(x)), sqrt(exp(x)), sqrt(1 + x + y))
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, RischMethod())))
        end
    end
end
