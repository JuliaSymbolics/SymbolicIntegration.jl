@testset "Risch integration of linear radicals" begin
    @variables x y
    power_cases = (
        ("integer denominator power", sqrt(1 + x) / (x + 2)^2),
        ("negative integer power", sqrt(1 + x) * (x + 2)^(-2)),
        ("rational denominator power", sqrt(1 + x) / (x + 2)^(2 // 1)),
        ("negative rational integer power", sqrt(1 + x) * (x + 2)^(-2 // 1)),
        ("big rational integer power", sqrt(1 + x) / (x + 2)^(big(2) // 1)),
        ("exact half power", (1 + x)^(1 // 2) / (x + 2)^2),
    )
    expected_power(t) = sqrt(1 + t) / (t + 2)^2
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
        ("exact third power", x^(1 // 3), cbrt, (-8.0, -0.125, 0.125, 8.0), nothing),
        (
            "nonreal residues", 1 / (1 + (sqrt(x) - 2)^2),
            t -> 1 / (1 + (sqrt(t) - 2)^2), (1.0, 4.0, 9.0), -1.0,
        ),
        (
            "rational integer power of a radical expression", (1 + sqrt(1 + x))^(2 // 1),
            t -> (1 + sqrt(1 + t))^2, (0.0, 1.0, 4.0), -1.25,
        ),
        (
            "fifth and inverse cube roots", (2x - 1)^(1 // 5) + (2x - 1)^(-1 // 3),
            t -> sign(2t - 1) * (abs(2t - 1)^(1 // 5) + abs(2t - 1)^(-1 // 3)), (-1.0, 0.25, 0.75, 2.0), nothing,
        ),
        ((name, integrand, expected_power, (0.0, 1.0, 4.0), -1.25) for (name, integrand) in power_cases)...,
    )
    unsupported = (
        exp(sqrt(1 + x^2)), sqrt(exp(x)), sqrt(1 + x + y),
        sqrt(x) * (1 + x)^π,
        sqrt(x) * (1 + x)^y, sqrt(x) * (1 + x)^(1 // 0),
    )
    high_degree_residues = ((2x - 1)^(1 // 5) + (2x - 1)^(-1 // 3)) / (1 + x^2)

    for use_algebraic_closure in (false, true), catch_errors in (false, true)
        method = RischMethod(; use_algebraic_closure, catch_errors)
        @testset "use_algebraic_closure=$use_algebraic_closure, catch_errors=$catch_errors" begin
            for (name, integrand, expected, points, outside) in cases
                @testset "$name" begin
                    result = integrate(integrand, x, method)
                    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                    @test isequal(collect(Symbolics.get_variables(result)), [Symbolics.unwrap(x)])
                    derivative = Symbolics.expand_derivatives(Differential(x)(result))
                    for point in points
                        substitutions = Dict(x => point)
                        antiderivative_value = Symbolics.value(substitute(result, substitutions; fold = Val(true)))
                        derivative_value = Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
                        @test antiderivative_value isa Real && isfinite(antiderivative_value)
                        @test derivative_value isa Real && derivative_value ≈ expected(point)
                    end
                    if outside !== nothing
                        @test_throws DomainError substitute(result, Dict(x => outside); fold = Val(true))
                    end
                end
            end
            @testset "Outside the rationalizing substitution" begin
                for integrand in unsupported
                    if catch_errors
                        @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(integrand, x, method)))
                    else
                        @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
                    end
                end
            end
            @testset "Several linear radicands" begin
                integrand = sqrt(1 + x) + cbrt(2 + x)
                result = integrate(integrand, x, method)
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                derivative = Symbolics.expand_derivatives(Differential(x)(result))
                for point in (-0.5, 0.0, 1.0, 4.0)
                    substitutions = Dict(x => point)
                    derivative_value = Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
                    @test derivative_value isa Real && derivative_value ≈ sqrt(1 + point) + cbrt(2 + point)
                end
            end
            @testset "Residue degree limit" begin
                if catch_errors
                    @test SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(high_degree_residues, x, method)))
                else
                    @test_throws SymbolicIntegration.NotImplementedError integrate(high_degree_residues, x, method)
                end
                nonreal = 1 / (1 + (sqrt(x) - 2)^2)
                @test !SymbolicIntegration.contains_int(
                    Symbolics.unwrap(integrate(nonreal, x, method; max_radical_residue_degree = 2))
                )
                if catch_errors
                    @test SymbolicIntegration.contains_int(
                        Symbolics.unwrap(integrate(nonreal, x, method; max_radical_residue_degree = 1))
                    )
                else
                    @test_throws SymbolicIntegration.NotImplementedError integrate(
                        nonreal, x, method; max_radical_residue_degree = 1
                    )
                end
            end
        end
    end
end
