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

    declined = (
        sqrt(1 + x^2),
        x^2 / sqrt(1 - x^6),
        1 / (x * sqrt(1 - x^2)),
        x * sqrt(1 + x^2) / sqrt(2 + x^3),
        x * sqrt(y + x^2),
        0.5x / sqrt(1 - x^2),
        (1 + x) / sqrt(4 + 6x + 3x^2),
        x^2 * cbrt(1 + x^3),
        x^2 * (1 + x^3)^(4 // 3),
    )
    for f in declined
        result = integrate(f, x, RischMethod())
        @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
    end
end

@testset "Risch rational derivative-factor substitutions" begin
    @variables x
    cases = (
        (
            "logarithmic substitution", log(x) / (x * sqrt(1 + log(x))),
            t -> log(t) / (t * sqrt(1 + log(t))),
            T -> (exp(-one(T)) * (1 + T(2)^-20), T(3) / 4, prevfloat(one(T)), nextfloat(one(T)), T(5) / 4, T(2)^40),
            t -> inv(t * sqrt(1 + log(t))),
        ),
        (
            "quadratic substitution", x / (1 + sqrt(1 + x^2)),
            t -> t / (1 + sqrt(1 + t^2)),
            T -> (-T(2)^40, -T(2), -T(2)^-40, zero(T), T(2)^-40, T(2), T(2)^40),
            zero,
        ),
        (
            "scaled logarithmic substitution", log(x) / (x * sqrt(2 + 3log(x))),
            t -> log(t) / (t * sqrt(2 + 3log(t))),
            T -> (exp(-T(2) / 3) * (1 + T(2)^-20), T(3) / 4, prevfloat(one(T)), nextfloat(one(T)), T(5) / 4),
            t -> inv(t * sqrt(2 + 3log(t))),
        ),
    )

    methods = (
        ("default", ()),
        ("Risch with error catching", (RischMethod(),)),
        ("Risch without error catching", (RischMethod(catch_errors = false),)),
    )
    for (backend, method) in methods, (name, integrand, expected, points, cancellation_scale) in cases
        @testset "$name, $backend" begin
            result = Symbolics.wrap(integrate(integrand, x, method...))
            solved = !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            @test solved
            if solved
                derivative = Symbolics.expand_derivatives(Differential(x)(result))
                for T in (Float64, BigFloat), t in points(T)
                    substitutions = Dict(x => t)
                    value = Symbolics.value(substitute(result, substitutions; fold = Val(true)))
                    slope = Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
                    @test value isa T && isfinite(value)
                    # The two terms in the logarithmic primitive's derivative cancel at x = 1.
                    @test slope isa T && isapprox(slope, expected(t); rtol = 32eps(T), atol = 8eps(T) * cancellation_scale(t))
                end
            end
        end
    end

    quadratic = cases[2][2]
    root = (1 + x^2)^(1 // 2)
    @test isequal(integrate(quadratic, x, RuleBasedMethod()), root - log(1 + root))

    for f in ((1 + x) / (1 + sqrt(1 + x^2)), x / (sqrt(1 + x^2) + sqrt(2 + x^2)))
        for method in ((), (RuleBasedMethod(),), (RischMethod(),))
            result = integrate(f, x, method...)
            @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        end
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
    end
    radical = sqrt(1 + x^2)
    singular = x / ((1 + radical)^2 - (2 + x^2 + 2radical))
    empty_domain = x / (1 + sqrt(-x^2))
    for (f, degree) in ((quadratic, 0), (singular, 4), (empty_domain, 4))
        result = integrate(f, x, RischMethod(); max_radical_residue_degree = degree)
        @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        @test_throws SymbolicIntegration.NotImplementedError("integrand contains unsupported function sqrt") integrate(
            f, x, RischMethod(catch_errors = false); max_radical_residue_degree = degree
        )
    end

    @testset "Distinct radical offset preflight" begin
        ux = Symbolics.unwrap(x)
        for n in (32, 128)
            f = x / sum(sqrt(i + x^2) for i in 1:n)
            factors = Tuple{typeof(ux), Bool}[]
            @test SymbolicIntegration.substitution_factors!(factors, Symbolics.unwrap(f)) !== nothing
            @test isempty(SymbolicIntegration.rational_substitution_candidates(factors, ux))
            result = integrate(f, x, RischMethod())
            @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end

        for f in (x / (1 + sum(sqrt(i + x^2) for i in 1:32)), x * sum(sqrt(i + x^2) for i in 1:32))
            factors = Tuple{typeof(ux), Bool}[]
            @test SymbolicIntegration.substitution_factors!(factors, Symbolics.unwrap(f)) !== nothing
            @test isempty(SymbolicIntegration.rational_substitution_candidates(factors, ux))
            result = integrate(f, x, RischMethod())
            @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
        end

        f128 = x / sum(sqrt(i + x^2) for i in 1:128)
        integrate(f128, x, RischMethod())
        integrate(f128, x, RischMethod())
        @test (@allocated integrate(f128, x, RischMethod())) < 2_000_000

        compatible_cases = (
            (
                "same radicand sum", x / (sqrt(1 + x^2) + cbrt(1 + x^2)),
                t -> t / (sqrt(1 + t^2) + cbrt(1 + t^2)),
                Symbolics.unwrap(1 + x^2),
            ),
            (
                "nested derivative radical", x / (sqrt(1 + x^2) * (1 + sqrt(1 + sqrt(1 + x^2)))),
                t -> t / (sqrt(1 + t^2) * (1 + sqrt(1 + sqrt(1 + t^2)))),
                Symbolics.unwrap(1 + sqrt(1 + x^2)),
            ),
        )
        for (name, integrand, expected, expected_candidate) in compatible_cases
            @testset "$name" begin
                factors = Tuple{typeof(ux), Bool}[]
                @test SymbolicIntegration.substitution_factors!(factors, Symbolics.unwrap(integrand)) !== nothing
                candidates = SymbolicIntegration.rational_substitution_candidates(factors, ux)
                @test !isempty(candidates)
                @test any(c -> isequal(c, expected_candidate), candidates)
                result = Symbolics.wrap(integrate(integrand, x, RischMethod()))
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                derivative = Symbolics.expand_derivatives(Differential(x)(result))
                for T in (Float64, BigFloat), point in (-2.0, -0.5, 0.0, 0.5, 2.0)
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
end
