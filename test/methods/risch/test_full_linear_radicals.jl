@testset "Risch integration after a square-root substitution" begin
    @variables x a b A B
    value_at(expr, substitutions) = Symbolics.value(substitute(expr, substitutions; fold = Val(true)))
    function central_difference(result, substitutions)
        t = substitutions[x]
        h = big"1e-25"
        right = value_at(result, merge(substitutions, Dict(x => t + h)))
        left = value_at(result, merge(substitutions, Dict(x => t - h)))
        return (right - left) / (2h)
    end

    @testset "Exact affine cosine" begin
        for (offset, slope, root, points, outside) in (
                    (0, 1, sqrt, (0, 1, 3, 9, "1e300"), -1.0),
                    (5, -2, sqrt, (-3, 0, 2), 3.0),
                    (1, 1 // 3, r -> r^(1 // 2), (-3, 0, 9), -4.0),
                ), catch_errors in (true, false), use_algebraic_closure in (false, true)
            method = RischMethod(; catch_errors, use_algebraic_closure)
            integrand = cos(root(offset + slope * x))
            result = integrate(integrand, x, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            if SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                continue
            end
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for T in (Float64, BigFloat), point in points
                t = point isa String ? parse(T, point) : T(point)
                expected, expected_derivative = setprecision(BigFloat, 2048) do
                    u = sqrt(BigFloat(offset + slope * Rational{BigInt}(t)))
                    return (2 * (cos(u) + u * sin(u)) / slope, cos(u))
                end
                substitutions = Dict(x => t)
                primitive_value = value_at(result, substitutions)
                derivative_value = value_at(derivative, substitutions)
                @test primitive_value isa T && isfinite(primitive_value)
                @test primitive_value ≈ T(expected) rtol = 8eps(T)
                @test derivative_value ≈ T(expected_derivative) rtol = 8eps(T)
                if T === BigFloat && point isa Integer && offset + slope * point > 0
                    @test central_difference(result, substitutions) ≈ T(expected_derivative) rtol = big"1e-35"
                end
            end
            @test_throws DomainError value_at(result, Dict(x => outside))
        end
    end

    @testset "Symbolic affine coefficients" begin
        radicand = a + b * x
        for powers in ((3 // 2,), (1 // 2, 3 // 2)), catch_errors in (true, false)
            integrand = sum(radicand^power for power in powers) * (A + B * x)
            result = integrate(integrand, x, RischMethod(; catch_errors))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            if SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                continue
            end
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            samples = (
                (0, 4, 2, 3, 5), (3, 4, 2, 3, 5), (2, 5, -2, 3, -1),
                (-3, -1, -2, -1, 2), (2, 4, 0, 2, 3),
                (2, 0, 0, 2, 3), (1, 4, 1, 3, 7),
                ("1e-105", 0, "1e250", 1, 0), (1, "1e-120", "1e-250", 1, 0),
            )
            for T in (Float64, BigFloat), sample in samples
                t, a0, b0, A0, B0 = map(v -> v isa String ? parse(T, v) : T(v), sample)
                expected, expected_derivative = setprecision(BigFloat, 2048) do
                    tq, aq, bq, Aq, Bq = map(Rational{BigInt}, (t, a0, b0, A0, B0))
                    r = aq + bq * tq
                    primitive_value = if iszero(bq)
                        sum(BigFloat(aq)^p for p in powers) * (tq * (Aq + Bq * tq / 2))
                    else
                        sum(
                            BigFloat(r)^(p + 1) *
                                ((Aq + Bq * (tq - r / ((p + 2) * bq))) / ((p + 1) * bq)) for p in powers
                        )
                    end
                    return (primitive_value, sum(BigFloat(r)^p for p in powers) * (Aq + Bq * tq))
                end
                substitutions = Dict(x => t, a => a0, b => b0, A => A0, B => B0)
                primitive_value = value_at(result, substitutions)
                derivative_value = value_at(derivative, substitutions)
                @test primitive_value isa T && isfinite(primitive_value)
                @test primitive_value ≈ T(expected) rtol = 8eps(T)
                @test derivative_value ≈ T(expected_derivative) rtol = 8eps(T)
                if T === BigFloat && all(v -> v isa Integer, sample) && a0 + b0 * t > 0
                    @test central_difference(result, substitutions) ≈ T(expected_derivative) rtol = big"1e-35"
                end
            end
        end
    end

    @testset "Constant intercepts at zero slope" begin
        for (intercept, expected_base) in ((2, 2), (b, 0))
            integrand = (intercept + b * x)^(3 // 2) * (A + B * x)
            result = integrate(integrand, x, RischMethod())
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            if SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                continue
            end
            for T in (Float64, BigFloat)
                substitutions = Dict(x => T(1), b => T(0), A => T(3), B => T(4))
                expected = 5 * expected_base * sqrt(T(expected_base))
                @test value_at(result, substitutions) ≈ expected rtol = 8eps(T)
            end
        end
    end

    @testset "Declined square-root substitutions" begin
        for integrand in (
                exp(sqrt(x)), cos(sqrt(1 + x^2)), cos(sqrt(a + b * x)),
                cos(sqrt(x)) + sin(sqrt(1 + x)), sqrt(a + x) / (1 + x^2),
            )
            @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
            @test_throws SymbolicIntegration.NotImplementedError integrate(
                integrand, x, RischMethod(catch_errors = false)
            )
        end
    end
end
