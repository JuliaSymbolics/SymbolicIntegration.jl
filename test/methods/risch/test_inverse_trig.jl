@testset "Risch inverse trigonometric integrands" begin
    @variables x
    evaluate(expr, point) = Symbolics.value(substitute(expr, Dict(x => point); fold = Val(true)))

    asin_points = (-4 // 5, -3 // 10, 3 // 10, 4 // 5)
    acos_pole_points = (-4 // 5, -2 // 5, 2 // 5, 4 // 5)
    reciprocal_points = (-4, -2, -6 // 5, 6 // 5, 2, 4)
    nested_points = (1 // 5, 1 // 2, 1, 2, 4)
    circle_points = (-3 // 5, -3 // 10, -1 // 10, 1 // 10, 3 // 10, 3 // 5)
    linear_root_points = (-4 // 5, -3 // 10, 0, 3 // 10, 4 // 5)
    semicircle_points = (-4 // 5, -1 // 2, -1 // 5, 1 // 5, 1 // 2, 4 // 5)
    tanh_points = (-1, 0, 1 // 2, 3 // 2)

    cases = (
        (asec(x), reciprocal_points),
        (acsc(x), reciprocal_points),
        (asin(x)^2, asin_points),
        (asin(x) / x^2, asin_points),
        (asin(x) * x / sqrt(1 - x^2), asin_points),
        (asin(sqrt(1 + x) - sqrt(x)), nested_points),
        (asin(x) * x^3 / sqrt(1 - x^4), asin_points),
        (asin(x) / (sqrt(1 - x^2) * x^2), asin_points),
        (asec(x) * x / sqrt(-1 + x^2), reciprocal_points),
        (asin(x / sqrt(1 - x^2)), circle_points),
        (asin(x), asin_points),
        (asin(x) * x^2, asin_points),
        (acos(x), asin_points),
        (asin(x) * x, asin_points),
        (asin(x^2) * x, asin_points),
        (asin(x^2) * x^3, asin_points),
        (acos(x)^2 / x^5, acos_pole_points),
        (asin(x)^2 * x^2, asin_points),
        (asec(x)^4 / x^5, reciprocal_points),
        (asin(x) * x / (1 - x^2)^(3 // 2), asin_points),
        (acos(x) * x / (1 - x^2)^(3 // 2), asin_points),
        (asin(x) / (1 - x^2)^(5 // 2), asin_points),
        (asin(x) * x^3 / (1 - x^2)^(3 // 2), asin_points),
        (acos(x) / (sqrt(1 - x^2) * x^4), acos_pole_points),
        (asec(x) * sqrt(-1 + x^2) / x^4, reciprocal_points),
        (asec(x) / (sqrt(-1 + x^2) * x^2), reciprocal_points),
        (asin(sqrt(1 - x^2)) / sqrt(1 - x^2), semicircle_points),
        (asin(x) / (1 - x)^(5 // 2), linear_root_points),
        (asin(tanh(x)) * exp(x), tanh_points),
    )

    for catch_errors in (true, false), (integrand, points) in cases
        @testset "$integrand with catch_errors=$catch_errors" begin
            result = integrate(integrand, x, RischMethod(; catch_errors))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for point in points
                primitive = evaluate(result, point)
                slope = evaluate(derivative, point)
                @test primitive isa Real && isfinite(primitive)
                @test slope isa Real && isapprox(slope, evaluate(integrand, point); rtol = 1.0e-8, atol = 1.0e-8)
            end
        end
    end

    @testset "Unsupported inverse-trigonometric products stay unevaluated" begin
        for integrand in (sqrt(x) * asin(x), asin(x) * x^5 / sqrt(1 - x^6), acos(x) * x^2 / sqrt(1 - x^3))
            @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(x)))
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, RischMethod(catch_errors = false))
        end
    end

    @testset "Radical helpers keep square-root and cube-root semantics" begin
        radicand = 1 + x^2
        unwrapped = Symbolics.unwrap(radicand)
        @test length(methods(SymbolicIntegration.radical_power)) == 1
        @test SymbolicIntegration.radical_power(Symbolics.unwrap(sqrt(radicand))) == (unwrapped, 1 // 2)
        @test SymbolicIntegration.radical_power(Symbolics.unwrap(cbrt(radicand))) == (unwrapped, 1 // 3)
        @test SymbolicIntegration.radical_power(Symbolics.unwrap(radicand^(2 // 3))) == (unwrapped, 2 // 3)
        @test SymbolicIntegration.half_radical_power(Symbolics.unwrap(sqrt(radicand))) == (unwrapped, 1)
        @test SymbolicIntegration.half_radical_power(Symbolics.unwrap(radicand^(3 // 2))) == (unwrapped, 3)
        @test SymbolicIntegration.half_radical_power(Symbolics.unwrap(cbrt(radicand))) === nothing

        cube_root_integrand = 1 / (1 + cbrt(1 - 2x))
        result = integrate(cube_root_integrand, x, RischMethod(catch_errors = false))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for point in (-1, 0, 1 // 4)
            @test isapprox(evaluate(derivative, point), evaluate(cube_root_integrand, point); rtol = 1.0e-8)
        end
    end
end
