using ForwardDiff: ForwardDiff

@testset "Risch integration of nested radicals" begin
    @variables x
    evaluate(expr, t) = Symbolics.value(substitute(expr, Dict(x => t); fold = Val(true)))
    cases = (
        (
            "Bondarenko 9", 1 / (1 + sqrt(sqrt(1 + x^2) + x)),
            t -> 1 / (1 + sqrt(sqrt(1 + t^2) + t)), (-2.0, -0.5, 0.0, 0.5, 2.0),
        ),
        (
            "Bondarenko 10", sqrt(1 + x) / (sqrt(1 + sqrt(1 + x)) + x),
            t -> sqrt(1 + t) / (sqrt(1 + sqrt(1 + t)) + t), (-0.5, 0.0, 0.5, 2.0),
        ),
        (
            "Bondarenko 11", 1 / (-sqrt(1 + sqrt(1 + x)) + x),
            t -> 1 / (-sqrt(1 + sqrt(1 + t)) + t), (-0.5, 0.0, 0.5, 3.0),
        ),
        (
            "Bondarenko 12", x / (sqrt(1 - sqrt(1 + x)) + x),
            t -> t / (sqrt(1 - sqrt(1 + t)) + t), (-0.75, -0.5, -0.25),
        ),
        (
            "Bondarenko 15", sqrt(1 + sqrt(1 + 2sqrt(x) + 2x) + sqrt(x)),
            t -> sqrt(1 + sqrt(1 + 2sqrt(t) + 2t) + sqrt(t)), (0.25, 1.0, 2.0, 4.0),
        ),
        (
            "Bondarenko 17", sqrt(sqrt(1 + x) + x) / (x^2),
            t -> sqrt(sqrt(1 + t) + t) / (t^2), (-0.5, -0.25, 0.5, 1.0, 3.0),
        ),
        (
            "Bondarenko 18", sqrt(sqrt(1 + 1 / x) + 1 / x),
            t -> sqrt(sqrt(1 + 1 / t) + 1 / t), (-3.0, -2.0, 0.5, 1.0, 3.0),
        ),
        (
            "Hearn 192", x / (sqrt(1 - (x^2))^(9 // 4)),
            t -> t / (sqrt(1 - (t^2))^(9 // 4)), (-0.75, -0.25, 0.0, 0.25, 0.75),
        ),
        (
            "Stewart 230", 1 / sqrt(1 + sqrt(x)),
            t -> 1 / sqrt(1 + sqrt(t)), (0.25, 1.0, 4.0),
        ),
        (
            "Timofeev 201", ((1 + x^(1 // 4))^(1 // 3)) / sqrt(x),
            t -> ((1 + t^(1 // 4))^(1 // 3)) / sqrt(t), (0.25, 1.0, 4.0),
        ),
        (
            "Timofeev 275", ((1 - 2(x^(1 // 3)))^(3 // 4)) / x,
            t -> ((1 - 2 * cbrt(t))^(3 // 4)) / t, (-2.0, -0.5, 0.01, 0.05, 0.1),
        ),
        (
            "Timofeev 276", x / ((3 - 2sqrt(x))^(3 // 4)),
            t -> t / ((3 - 2sqrt(t))^(3 // 4)), (0.25, 1.0, 2.0),
        ),
        (
            "Timofeev 277", ((-1 + 2sqrt(x))^(5 // 4)) / (x^2),
            t -> ((-1 + 2sqrt(t))^(5 // 4)) / (t^2), (0.5, 1.0, 4.0),
        ),
        (
            "Timofeev 302", 1 / (sqrt(sqrt(1 + x^4) - (x^2)) * (1 + x^4)),
            t -> 1 / (sqrt(sqrt(1 + t^4) - (t^2)) * (1 + t^4)), (-2.0, -0.5, 0.0, 0.5, 2.0),
        ),
    )

    @variables y
    unsupported = (
        sqrt(1 + sqrt(1 + x^3)),
        sqrt(1 + sqrt(x) + sqrt(1 + y)),
        sqrt(1 + sin(sqrt(x))),
        sqrt(1 + sqrt(x) + (1 + sqrt(x)) * sqrt(1 + 2sqrt(x) + 2x)),
    )

    for catch_errors in (false, true)
        method = RischMethod(; catch_errors)
        @testset "catch_errors=$catch_errors" begin
            for (name, integrand, expected, points) in cases
                @testset "$name" begin
                    result = integrate(integrand, x, method)
                    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                    @test isequal(collect(Symbolics.get_variables(result)), [Symbolics.unwrap(x)])
                    derivative = Symbolics.expand_derivatives(Differential(x)(result))
                    for point in points
                        value = evaluate(result, point)
                        slope = evaluate(derivative, point)
                        @test value isa Real && isfinite(value)
                        @test slope isa Real && isapprox(slope, expected(point); rtol = 1.0e-9, atol = 1.0e-12)
                    end
                end
            end

            @testset "Outside supported nested radical forms" begin
                for integrand in unsupported
                    if catch_errors
                        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, method)))
                    else
                        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
                    end
                end
            end

            @testset "Residue degree limit" begin
                quartic = ((-1 + 2sqrt(x))^(5 // 4)) / (x^2)
                @test !SymbolicIntegration.contains_int(
                    Symbolics.unwrap(integrate(quartic, x, method; max_radical_residue_degree = 4))
                )
                if catch_errors
                    @test SymbolicIntegration.contains_int(
                        Symbolics.unwrap(integrate(quartic, x, method; max_radical_residue_degree = 3))
                    )
                else
                    @test_throws SymbolicIntegration.NotImplementedError integrate(
                        quartic, x, method; max_radical_residue_degree = 3
                    )
                end
            end
        end
    end

    @testset "Binomial Euler back-substitution" begin
        method = RischMethod(catch_errors = false)
        for (integrand, points, reference) in (
                (cases[1][2], (-1.0e8,), t -> inv(1 + sqrt(inv(sqrt(1 + t^2) - t)))),
                (last(cases)[2], (-1.0e4, 1.0e4), t -> sqrt(sqrt(1 + t^4) + t^2) / (1 + t^4)),
            )
            primitive = integrate(integrand, x, method)
            derivative = Symbolics.expand_derivatives(Differential(x)(primitive))
            for point in points
                @test isfinite(evaluate(primitive, point))
                @test isapprox(evaluate(derivative, point), reference(BigFloat(point)); rtol = 1.0e-9, atol = 0)
            end
        end
    end

    @testset "Shifted quadratic Euler back-substitution" begin
        method = RischMethod(catch_errors = false)
        for center in (10, 100_000_000)
            integrand = sqrt(x - 2center * sqrt(x) + (center^2 - 1))
            primitive = integrate(integrand, x, method)
            derivative = Symbolics.expand_derivatives(Differential(x)(primitive))
            compiled = Symbolics.build_function(primitive, x; expression = Val(false))
            for point in (1.0, 4.0, (2.0 * center)^2)
                expected = sqrt((sqrt(BigFloat(point)) - center)^2 - 1)
                @test isfinite(evaluate(primitive, point))
                @test isfinite(compiled(point))
                @test isapprox(evaluate(derivative, point), expected; rtol = 1.0e-9, atol = 0)
                @test isapprox(ForwardDiff.derivative(compiled, point), expected; rtol = 1.0e-9, atol = 0)
            end
        end
    end

    @testset "Shared radical DAG predicate" begin
        t = x + sqrt(x)
        for _ in 1:24
            t = t + sqrt(t)
        end
        ux, ut = Symbolics.unwrap(x), Symbolics.unwrap(t)
        @test @inferred(SymbolicIntegration.is_algebraic_radical_expr(ut, ux)) isa Bool
        @test SymbolicIntegration.is_algebraic_radical_expr(ut, ux) === true
        @test (@elapsed SymbolicIntegration.is_algebraic_radical_expr(ut, ux)) < 1.0
        @test !SymbolicIntegration.is_algebraic_radical_expr(ut + sin(x), ux)
    end

    @testset "Shared radical DAG fallback" begin
        nested = x
        for _ in 1:16
            nested = sqrt(1 + nested) + sqrt(2 + nested)
        end
        u, f = Symbolics.unwrap(x), Symbolics.unwrap(nested)
        fallback(f, u) = SymbolicIntegration.integrate_nested_radicals(f, u; max_residue_degree = 4)
        step(f, u) = SymbolicIntegration.integrate_nested_step(
            f, u; max_residue_degree = 4, depth = 2, nonneg_x = false
        )
        @test fallback(f, u) === nothing
        @test (@allocated fallback(f, u)) < 1_000_000
        @test step(f, u) === nothing
        @test (@allocated step(f, u)) < 1_000_000
    end
end
