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

    @testset "Widen constants outside the coordinate" begin
        @variables xs[1:2] sensor(..)[1:2]
        v = sensor(1)[1]
        for coord in (x, xs[1], v)
            radicand = Symbolics.unwrap(4 - sin(2coord))
            widened = SymbolicIntegration.widen_substitution_constants(radicand, Symbolics.unwrap(coord))
            @test isequal(widened, radicand)
            args = Symbolics.SymbolicUtils.arguments(widened)
            @test any(a -> Symbolics.SymbolicUtils.unwrap_const(a) isa BigInt, args)
        end
        selected(::Int) = [0.75, 0.0]
        selected(::BigInt) = [1.5, 0.0]
        radicand = 4 - sin(2v)
        widened = SymbolicIntegration.widen_substitution_constants(Symbolics.unwrap(radicand), Symbolics.unwrap(v))
        evaluate = build_function(Num(widened), sensor; expression = Val(false))
        @test evaluate(selected) ≈ 4 - sin(1.5)

        f = cos(2v) * sqrt(radicand)
        result = integrate(f, v, RischMethod(catch_errors = false))
        slope = build_function(Symbolics.derivative(result, v), sensor; expression = Val(false))
        @test slope(selected) ≈ cos(1.5) * sqrt(4 - sin(1.5))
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
    @test isequal(integrate(quadratic, x, RuleBasedMethod()), root - log(abs(1 + root)))

    # Without the derivative factor this is left to the quadratic Euler primitive.
    shifted = (1 + x) / (1 + sqrt(1 + x^2))
    for method in ((), (RischMethod(),), (RischMethod(catch_errors = false),))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(integrate(shifted, x, method...)))
    end

    distinct = x / (sqrt(1 + x^2) + sqrt(2 + x^2))
    for method in ((), (RuleBasedMethod(),), (RischMethod(),))
        result = integrate(distinct, x, method...)
        @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(distinct), Symbolics.unwrap(x)))
    end
    @test_throws SymbolicIntegration.NotImplementedError integrate(distinct, x, RischMethod(catch_errors = false))

    radical = sqrt(1 + x^2)
    singular = x / ((1 + radical)^2 - (2 + x^2 + 2radical))
    empty_domain = x / (1 + sqrt(-x^2))
    limit_message = "logarithmic part has algebraic residues of degree 1, above the limit 0"
    unsupported = "integrand contains unsupported function sqrt"
    for (f, degree, message) in ((quadratic, 0, limit_message), (singular, 4, unsupported), (empty_domain, 4, unsupported))
        result = integrate(f, x, RischMethod(); max_radical_residue_degree = degree)
        @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        @test_throws SymbolicIntegration.NotImplementedError(message) integrate(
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

        decline(f, method) = try
            integrate(f, x, method)
        catch e
            e
        end
        function warmed_bytes(f, method)
            decline(f, method)
            decline(f, method)
            return @allocated decline(f, method)
        end
        for method in (RischMethod(), RischMethod(catch_errors = false))
            bytes32 = warmed_bytes(x / sum(sqrt(i + x^2) for i in 1:32), method)
            bytes128 = warmed_bytes(x / sum(sqrt(i + x^2) for i in 1:128), method)
            @test bytes32 < 500_000
            @test bytes128 < 2_000_000
            # Retrying every offset on the whole input grows quadratically; four times the terms is 14 times the bytes.
            @test bytes128 < 8 * bytes32
        end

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
