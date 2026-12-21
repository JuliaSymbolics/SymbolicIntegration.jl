@testset "Risch derivative-factor substitutions" begin
    @variables x y
    small, large = 2.0^-40, 2.0^40
    cases = (
        (
            "negative polynomial slope", x^5 / sqrt(1 - x^6),
            t -> t^5 / sqrt(1 - t^6), (-0.99, -0.5, -small, 0.0, small, 0.5, 0.99),
        ),
        (
            "exact scalar and reciprocal derivative factor", 3x / (7 * sqrt(1 + x^2) * sqrt(1 + sqrt(1 + x^2))),
            t -> 3t / (7 * sqrt(1 + t^2) * sqrt(1 + sqrt(1 + t^2))),
            (-large, -2.0, -small, 0.0, small, 2.0, large),
        ),
        (
            "negative cube-root radicand", x^2 * (27 + 8x^3)^(2 // 3),
            t -> t^2 * cbrt(27 + 8t^3)^2, (-large, -2.0, -1.5, -1.0, -small, 0.0, small, 1.0, large),
        ),
        (
            "trigonometric derivative factor", cos(2x) * sqrt(4 - sin(2x)),
            t -> cos(2t) * sqrt(4 - sin(2t)), (-large, -2.0, -small, 0.0, small, 2.0, large),
        ),
        (
            "disconnected real domain", x / sqrt(x^2 - 1),
            t -> t / sqrt(t^2 - 1), (-large, -2.0, -1.01, 1.01, 2.0, large),
        ),
        (
            "affine factor of a polynomial derivative", (1 + x) / sqrt(3 + 2x + x^2),
            t -> (1 + t) / sqrt(3 + 2t + t^2), (-large, -2.0, prevfloat(-1.0), -1.0, nextfloat(-1.0), -small, 0.0, small, large),
        ),
        (
            "logarithmic derivative factor", 1 / (x * sqrt(1 + log(x))),
            t -> inv(t * sqrt(1 + log(t))), (0.368, 0.5, 1.0, 2.0, large),
        ),
        (
            "zero of the square-root radicand", x * sqrt(x^2),
            t -> t * abs(t), (-large, -small, 0.0, small, large),
        ),
        (
            "log-exp composition in a radical product", 2x * (1 + log(exp(x^2)))^(1 // 2),
            t -> 2t * sqrt(1 + t^2), (-0.5, 0.5),
        ),
        (
            "log-exp composition in a radical quotient", 2x / (1 + log(exp(x^2)))^(1 // 2),
            t -> 2t / sqrt(1 + t^2), (-0.5, 0.5),
        ),
    )

    for catch_errors in (true, false), (name, integrand, expected, points) in cases
        @testset "$name, catch_errors=$catch_errors" begin
            result = integrate(integrand, x, RischMethod(; catch_errors))
            solved = !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            @test solved
            if solved
                derivative = Symbolics.expand_derivatives(Differential(x)(result))
                for T in (Float64, BigFloat), point in points
                    t = T(point)
                    substitutions = Dict(x => t)
                    value = Symbolics.value(substitute(result, substitutions; fold = Val(true)))
                    slope = Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
                    @test value isa T && isfinite(value)
                    @test slope isa T && isapprox(slope, expected(t); rtol = 32eps(T), atol = 0)
                end
            end
        end
    end

    @testset "scalar widening allocation" begin
        radicand = Symbolics.unwrap(4 - sin(2x))
        function original_widen(t)
            widen = Symbolics.SymbolicUtils.Rewriters.Postwalk() do s
                c = Symbolics.SymbolicUtils.unwrap_const(s)
                return c isa Union{Integer, Rational} ? big(c) : nothing
            end
            return widen(t)
        end
        function scalar_widen(t)
            widen = Symbolics.SymbolicUtils.Rewriters.Postwalk() do s
                c = Symbolics.SymbolicUtils.unwrap_const(s)
                return c isa Union{Integer, Rational} ? big(c) : nothing
            end
            return widen(t)
        end
        for _ in 1:5
            original_widen(radicand)
            scalar_widen(radicand)
        end
        @test isequal(scalar_widen(radicand), original_widen(radicand))
        original_alloc = minimum(@allocated(original_widen(radicand)) for _ in 1:7)
        scalar_alloc = minimum(@allocated(scalar_widen(radicand)) for _ in 1:7)
        @test scalar_alloc <= original_alloc
    end

    # The factor substitution declines these; the Euler substitution of the radicand applies.
    euler = (
        (sqrt(1 + x^2), t -> sqrt(1 + t^2)),
        ((1 + x) / sqrt(4 + 6x + 3x^2), t -> (1 + t) / sqrt(4 + 6t + 3t^2)),
    )
    for (integrand, expected) in euler, catch_errors in (true, false)
        @test SymbolicIntegration.integrate_factor_substitution(
            Symbolics.unwrap(integrand), Symbolics.unwrap(x); max_residue_degree = 4
        ) === nothing
        result = integrate(integrand, x, RischMethod(; catch_errors))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for point in (-large, -2.0, -small, 0.0, small, 2.0, large)
            slope = Symbolics.value(substitute(derivative, Dict(x => point); fold = Val(true)))
            @test slope isa Real && isapprox(slope, expected(big(point)); rtol = 32eps(Float64), atol = 0)
        end
    end

    @testset "automatic substitution with a log-exp composition" begin
        result = integrate(2x * (1 + log(exp(x^2)))^(1 // 2), x)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        slope = Symbolics.derivative(result, x)
        for t in (big"-0.5", big"0.5")
            actual = Symbolics.value(substitute(slope, Dict(x => t); fold = Val(true)))
            @test actual ≈ 2t * sqrt(1 + t^2)
        end
    end

    declined = (
        x^2 / sqrt(1 - x^6),
        1 / (x * sqrt(1 - x^2)),
        x * sqrt(1 + x^2) / sqrt(2 + x^3),
        x * sqrt(y + x^2),
        0.5x / sqrt(1 - x^2),
        x^2 * cbrt(1 + x^3),
        x^2 * (1 + x^3)^(4 // 3),
    )
    for f in declined
        result = integrate(f, x, RischMethod())
        @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
    end
end
