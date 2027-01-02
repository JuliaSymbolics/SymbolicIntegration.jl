struct FactorScanCountedLeaf <: Integer
    visits::Base.RefValue{Int}
    value::Int
end
Base.isfinite(c::FactorScanCountedLeaf) = (c.visits[] += 1; isfinite(c.value))
Base.iszero(c::FactorScanCountedLeaf) = iszero(c.value)
Base.hash(c::FactorScanCountedLeaf, h::UInt) = hash(c.visits, hash(c.value, hash(:FactorScanCountedLeaf, h)))
Base.:(==)(a::FactorScanCountedLeaf, b::FactorScanCountedLeaf) = a.visits === b.visits && a.value == b.value
Base.:(==)(::FactorScanCountedLeaf, ::Integer) = false
Base.:(==)(::Integer, ::FactorScanCountedLeaf) = false
Base.show(io::IO, c::FactorScanCountedLeaf) = print(io, c.value)
Base.signbit(c::FactorScanCountedLeaf) = signbit(c.value)
Base.isless(a::FactorScanCountedLeaf, b::FactorScanCountedLeaf) = a.value < b.value
Base.isless(::FactorScanCountedLeaf, ::Integer) = false
Base.isless(::Integer, ::FactorScanCountedLeaf) = true
Base.convert(::Type{BigInt}, c::FactorScanCountedLeaf) = BigInt(c.value)
Base.promote_rule(::Type{FactorScanCountedLeaf}, ::Type{Int}) = Int
Base.Int(c::FactorScanCountedLeaf) = c.value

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
            "radical numerator with reciprocal log derivative", sqrt(1 + log(x)) / x,
            t -> sqrt(1 + log(t)) / t, (0.368, 0.5, 1.0, 2.0, large),
        ),
        (
            "scaled monomial quotient", 3x^5 / (2 * sqrt(1 - x^6)),
            t -> 3t^5 / (2 * sqrt(1 - t^6)), (-0.99, -0.5, -small, 0.0, small, 0.5, 0.99),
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

    @testset "Exponents wider than Int" begin
        wide = big(2)^64
        small = big(8)
        cases = (
            ("monomial radicand", n -> x^(n - 1) * sqrt(1 + x^n), n -> sqrt(big(2.0))),
            ("derivative-factor radicand", n -> (2 + n * x^(n - 1)) * sqrt(2x + x^n), n -> (2 + n) * sqrt(big(3.0))),
        )
        for (name, build, expected) in cases, n in (small, wide)
            for (label, exponent) in (("integer", n), ("denominator-one rational", n // 1))
                integrand = build(exponent)
                label == "denominator-one rational" && @test occursin("//1", string(integrand))
                for catch_errors in (false, true)
                    @testset "$name, n = $n, $label, catch_errors=$catch_errors" begin
                        result = integrate(integrand, x, RischMethod(; catch_errors))
                        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                        derivative = Symbolics.expand_derivatives(Differential(x)(result))
                        slope = Symbolics.value(substitute(derivative, Dict(x => big(1)); fold = Val(true)))
                        @test slope ≈ expected(n)
                    end
                end
            end
        end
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

    higher_closed = (
        (x^2 / sqrt(1 - x^6), (-0.6, -0.3, 0.3, 0.6)),
        (x^2 * cbrt(1 + x^3), (-0.6, 0.3, 0.7, 1.1)),
        (x^2 * (1 + x^3)^(4 // 3), (-0.6, 0.3, 0.7, 1.1)),
        (3x^2 / (2 * sqrt(1 - x^6)), (-0.6, -0.3, 0.3, 0.6)),
    )
    for (f, points) in higher_closed
        result = integrate(f, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        for point in points
            slope = Symbolics.value(substitute(derivative, Dict(x => point); fold = Val(true)))
            expected = Symbolics.value(substitute(f, Dict(x => point); fold = Val(true)))
            @test slope isa Number && expected isa Number
            @test isapprox(slope, expected; rtol = 1.0e-10, atol = 1.0e-12)
        end
    end

    declined = (
        1 / (x * sqrt(1 - x^2)),
        x * sqrt(1 + x^2) / sqrt(2 + x^3),
        x * sqrt(y + x^2),
        0.5x / sqrt(1 - x^2),
        sqrt(1 - x^6) / x^5,
        x / sqrt(y + x^2),
    )
    for f in declined
        result = integrate(f, x, RischMethod())
        @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
    end

    @testset "ineligible radicand does not collect factors" begin
        f = prod(x + i for i in 1:40) * sqrt(1 + y + x^2)
        unwrapped, coordinate = Symbolics.unwrap(f), Symbolics.unwrap(x)
        substitute_factors() = SymbolicIntegration.integrate_factor_substitution(unwrapped, coordinate; max_residue_degree = 4)
        @test substitute_factors() === nothing
        @test isequal(Symbolics.unwrap(integrate(f, x, RischMethod())), SymbolicIntegration.∫(unwrapped, coordinate))
        @test (@allocated substitute_factors()) <= 1024
    end

    @testset "later shared radicand is not scanned after first hit" begin
        SU = Symbolics.SymbolicUtils
        ux = Symbolics.unwrap(x)
        r1 = SU.term(sqrt, Symbolics.unwrap(1 - x^6); type = Real)
        x5 = Symbolics.unwrap(x^5)
        for depth in (2, 6)
            visits = Ref(0)
            leaf = FactorScanCountedLeaf(visits, 1)
            g = SU.term(+, ux, leaf; type = Real)
            for _ in 1:depth
                g = SU.term(+, SU.term(sin, g; type = Real), SU.term(cos, g; type = Real); type = Real)
            end
            r2 = SU.term(sqrt, g; type = Real)
            for f in (
                    SU.term(*, r1, r2, 0.5, x5; type = Real),
                    SU.term(/, r1, SU.term(*, r2, 0.5; type = Real); type = Real),
                )
                visits[] = 0
                @test SymbolicIntegration.integrate_factor_substitution(f, ux; max_residue_degree = 4) === nothing
                @test visits[] == 0
                visits[] = 0
                @test isequal(Symbolics.unwrap(integrate(Num(f), x, RischMethod())), SymbolicIntegration.∫(f, ux))
            end
        end
    end

    @testset "unit factors do not widen on unmatched large product" begin
        f = prod(x + i for i in 1:1000) * sqrt(4 - sin(2x))
        unwrapped, coordinate = Symbolics.unwrap(f), Symbolics.unwrap(x)
        match_large() = SymbolicIntegration.integrate_factor_substitution(unwrapped, coordinate; max_residue_degree = 4)
        @test match_large() === nothing
        match_large()
        @test (@allocated match_large()) <= 300_000
    end

    @testset "direct monomial matcher on derivative-factor cases" begin
        ux = Symbolics.unwrap(x)
        reciprocal_radicand = SymbolicIntegration.substitution_radicand(
            Symbolics.unwrap(sqrt(1 + log(x))), false
        )
        @test isequal(reciprocal_radicand, Symbolics.unwrap(1 + log(x)))
        @test SymbolicIntegration.match_monomial_derivative(
            reciprocal_radicand, Symbolics.unwrap(x), true, ux
        ) === nothing
        @test SymbolicIntegration.substitution_argument(reciprocal_radicand, ux)

        scaled_radicand = SymbolicIntegration.substitution_radicand(
            Symbolics.unwrap(sqrt(1 - x^6)), true
        )
        @test isequal(scaled_radicand, Symbolics.unwrap(1 - x^6))
        # d/dx (1 - x^6) = -6 x^5
        @test SymbolicIntegration.match_monomial_derivative(
            scaled_radicand, Symbolics.unwrap(x^5), false, ux
        ) == -6
        @test SymbolicIntegration.match_monomial_derivative(
            scaled_radicand, Symbolics.unwrap(x^2), false, ux
        ) === false
    end

    @testset "coordinate matching follows SymbolicUtils equality" begin
        SU = Symbolics.SymbolicUtils
        ux = Symbolics.unwrap(x)
        uy = Symbolics.unwrap(y)
        marked = SU.setmetadata(ux, Float64, "coord")
        @test !(marked === ux)
        @test isequal(marked, ux)
        @test SymbolicIntegration.substitution_monomial_degree(marked, ux) == 1
        @test SymbolicIntegration.substitution_argument(marked, ux)
        marked_power = SU.term(^, marked, 5; type = Real)
        @test SymbolicIntegration.substitution_monomial_degree(marked_power, ux) == 5
        @test SymbolicIntegration.substitution_monomial_degree(uy, ux) === nothing
        @test !SymbolicIntegration.substitution_argument(uy, ux)
        @test SymbolicIntegration.integrate_factor_substitution(
            Symbolics.unwrap(x * sqrt(y + x^2)), ux; max_residue_degree = 4
        ) === nothing
    end

    @testset "monomial matcher ordinary and wide degrees" begin
        ux = Symbolics.unwrap(x)
        ordinary = SymbolicIntegration.match_monomial_derivative(
            Symbolics.unwrap(1 - x^6), Symbolics.unwrap(x^5), false, ux
        )
        @test ordinary == -6
        wide = big(2)^64
        wide_match = SymbolicIntegration.match_monomial_derivative(
            Symbolics.unwrap(1 + x^wide), Symbolics.unwrap(x^(wide - 1)), false, ux
        )
        @test wide_match == wide
        inferred = Base.return_types(
            SymbolicIntegration.match_monomial_derivative,
            typeof(
                (
                    Symbolics.unwrap(1 - x^6), Symbolics.unwrap(x^5), false, ux,
                )
            ),
        )
        @test length(inferred) == 1
        @test inferred[1] <: Union{Nothing, Bool, Rational{BigInt}}
        @test inferred[1] !== Any
    end

    @testset "even-power half-integer folding control and signed derivative" begin
        SU = Symbolics.SymbolicUtils
        ux = Symbolics.unwrap(x)
        direct_expr = (ux^2)^(3 // 2)
        unfolded_expr = SU.term(^, ux^2, 3 // 2; type = Real)
        @test isequal(direct_expr, unfolded_expr)
        direct_fn = build_function(Num(direct_expr), x; expression = Val(false))
        @test direct_fn(-0.5) == 0.125
        @test direct_fn(0.5) == 0.125
        unfolded_slope = Symbolics.expand_derivatives(Differential(x)(Num(unfolded_expr)))
        unfolded_slope_fn = build_function(unfolded_slope, x; expression = Val(false))
        @test unfolded_slope_fn(-0.5) == -0.75
        @test unfolded_slope_fn(0.0) == 0.0
        @test unfolded_slope_fn(0.5) == 0.75

        result = integrate(x * sqrt(x^2), x, RischMethod())
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        result_fn = build_function(result, x; expression = Val(false))
        slope_fn = build_function(derivative, x; expression = Val(false))
        for t in (-0.5, 0.0, 0.5)
            @test result_fn(t) ≈ abs(t)^3 / 3
            @test slope_fn(t) ≈ t * abs(t)
        end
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

        wrapped_cases = (
            (x / sum((1 + x) * sqrt(i + x^2) for i in 1:n) for n in (32, 128, 256))...,
            x / sum((1 + x) / sqrt(i + x^2) for i in 1:32),
            x / sum(1 / (1 + sqrt(i + x^2)) for i in 1:32),
        )
        for f in wrapped_cases
            factors = Tuple{typeof(ux), Bool}[]
            @test SymbolicIntegration.substitution_factors!(factors, Symbolics.unwrap(f)) !== nothing
            @test isempty(SymbolicIntegration.rational_substitution_candidates(factors, ux))
            result = integrate(f, x, RischMethod())
            @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end

        for method in (RischMethod(), RischMethod(catch_errors = false))
            bytes32 = warmed_bytes(x / sum((1 + x) * sqrt(i + x^2) for i in 1:32), method)
            bytes128 = warmed_bytes(x / sum((1 + x) * sqrt(i + x^2) for i in 1:128), method)
            bytes256 = warmed_bytes(x / sum((1 + x) * sqrt(i + x^2) for i in 1:256), method)
            @test bytes32 < 600_000
            @test bytes128 < 2_500_000
            @test bytes256 < 5_000_000
            @test bytes128 < 8 * bytes32
            @test bytes256 < 4 * bytes128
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

    @testset "Real-zero radicand and cube-root removable-pole guards" begin
        ux = Symbolics.unwrap(x)
        value_at(g, t) = Symbolics.value(substitute(g, Dict(x => t); fold = Val(true)))

        repeated_zero_cases = (
            (x / (1 + sqrt(x^2)), 0, t -> t / (1 + abs(t)), (RischMethod(), RischMethod(catch_errors = false))),
            (
                (x - 1) / (1 + sqrt(x^2 - 2x + 1)), 1, t -> (t - 1) / (1 + abs(t - 1)),
                (nothing, RischMethod(), RischMethod(catch_errors = false)),
            ),
        )
        for (f, x0, expected, case_methods) in repeated_zero_cases
            @test SymbolicIntegration.integrate_factor_substitution(Symbolics.unwrap(f), ux; max_residue_degree = 4) === nothing
            for m in case_methods
                F = m === nothing ? integrate(f, x) : integrate(f, x, m)
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
                dF = Symbolics.derivative(F, x)
                v0 = value_at(F, x0)
                @test v0 isa Real && isfinite(v0)
                @test value_at(dF, x0) == 0
                for pt in (x0 - 1.5, x0 + 1.5)
                    @test isapprox(value_at(dF, pt), expected(pt); rtol = 32eps(Float64), atol = 0)
                end
            end
        end

        function check_higher_closed(f, points; root = nothing)
            @test SymbolicIntegration.integrate_factor_substitution(
                Symbolics.unwrap(f), ux; max_residue_degree = 4
            ) === nothing
            for m in (RischMethod(), RischMethod(catch_errors = false))
                F = integrate(f, x, m)
                @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
                dF = Symbolics.expand_derivatives(Differential(x)(F))
                if root !== nothing
                    v0 = value_at(F, root)
                    @test v0 isa Real && isfinite(v0)
                    slope0 = value_at(dF, root)
                    if slope0 isa Real && isfinite(slope0)
                        @test isapprox(slope0, value_at(f, root); rtol = 1.0e-10, atol = 1.0e-12)
                    else
                        nearby = root + 1.0e-4
                        @test isapprox(
                            value_at(dF, nearby), value_at(f, nearby); rtol = 1.0e-8, atol = 1.0e-10
                        )
                    end
                end
                for point in points
                    slope = value_at(dF, point)
                    expected = value_at(f, point)
                    @test slope isa Number && expected isa Number
                    @test isapprox(slope, expected; rtol = 1.0e-10, atol = 1.0e-12)
                end
            end
            return nothing
        end

        declined_real_zeros = (
            x / (1 + sqrt(x^2 - 1)),
            x / (1 + sqrt(1 - x^2)),
            (x - 1) / (1 + sqrt(x^2 - 2x - 3)),
            x^3 / (1 + sqrt(1 - x^4)),
            (x - 1)^3 / (1 + sqrt(1 - (x - 1)^4)),
            (3x^2 - 1) / (1 + sqrt(x^3 - x)),
            1 / (x * (1 + sqrt(1 + log(x)))),
        )
        for f in declined_real_zeros
            @test SymbolicIntegration.integrate_factor_substitution(Symbolics.unwrap(f), ux; max_residue_degree = 4) === nothing
            result = integrate(f, x, RischMethod())
            @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end

        closed_real_zeros = (
            (x^3 / (1 + sqrt(x^4)), (-1.5, -0.4, 0.4, 1.5), 0),
            ((x - 1)^3 / (1 + sqrt((x - 1)^4)), (-0.5, 0.4, 1.6, 2.5), 1),
            ((x - 1)^5 / (1 + sqrt((x - 1)^6)), (-0.5, 0.4, 1.6, 2.5), 1),
            ((x^3 - x) / (1 + sqrt((x^2 - 1)^2)), (-1.5, -0.4, 0.4, 1.5), 1),
        )
        for (f, points, root) in closed_real_zeros
            check_higher_closed(f, points; root)
        end

        declined_cube_roots = (x^2 * (1 + cbrt(1 + x^3)),)
        for f in declined_cube_roots
            @test SymbolicIntegration.integrate_factor_substitution(Symbolics.unwrap(f), ux; max_residue_degree = 4) === nothing
            for m in (nothing, RischMethod())
                result = m === nothing ? integrate(f, x) : integrate(f, x, m)
                @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
            end
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end

        closed_cube_roots = (
            (x^2 * cbrt(1 + x^3) * (1 + cbrt(1 + x^3)), (-0.6, 0.3, 0.7, 1.1)),
            (x^2 * cbrt(1 + x^3)^2 * (1 + cbrt(1 + x^3)^2), (-0.6, 0.3, 0.7, 1.1)),
            (x^2 / (cbrt(1 + x^3)^(-1) * (1 + cbrt(1 + x^3)^(-1))), (-0.6, 0.3, 0.7, 1.1)),
        )
        for (f, points) in closed_cube_roots
            check_higher_closed(f, points)
        end

        declined_cube_root_denominators = ((x^2 / (1 + cbrt(1 + x^3)), -1),)
        for (f, x0) in declined_cube_root_denominators
            @test SymbolicIntegration.integrate_factor_substitution(Symbolics.unwrap(f), ux; max_residue_degree = 4) === nothing
            result = integrate(f, x, RischMethod())
            @test isequal(Symbolics.unwrap(result), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
            default_res = integrate(f, x)
            if SymbolicIntegration.contains_int(Symbolics.unwrap(default_res))
                @test isequal(Symbolics.unwrap(default_res), SymbolicIntegration.∫(Symbolics.unwrap(f), ux))
            else
                default_val = value_at(default_res, x0)
                @test default_val isa Real && isfinite(default_val)
                @test value_at(Symbolics.derivative(default_res, x), x0) == value_at(f, x0)
            end
        end

        closed_cube_root_denominators = (
            (x^2 / (1 + cbrt(x^3)), (-0.5, 0.4, 1.2), 0),
            (x^2 / (1 + cbrt(x^3)^2), (-1.2, -0.4, 0.4, 1.2), 0),
            ((x - 1)^2 / (1 + cbrt((x - 1)^3)), (-0.5, 0.4, 1.6), 1),
            ((x - 1)^3 / (1 + cbrt((x - 1)^4)), (-0.5, 0.4, 1.6, 2.5), 1),
        )
        for (f, points, root) in closed_cube_root_denominators
            check_higher_closed(f, points; root)
        end

        positive_shifted_cases = (
            (
                "shifted quartic sqrt", (x - 1)^3 / (1 + sqrt(1 + (x - 1)^4)),
                t -> (t - 1)^3 / (1 + sqrt(1 + (t - 1)^4)),
                (-1.0, 0.0, 1.0, 2.0, 3.0),
            ),
            (
                "quartic cbrt", x^3 / (1 + cbrt(1 + x^4)),
                t -> t^3 / (1 + cbrt(1 + t^4)),
                (-2.0, -0.5, 0.0, 0.5, 2.0),
            ),
        )
        for (name, integrand, expected, points) in positive_shifted_cases
            @testset "$name" begin
                for m in (RischMethod(), RischMethod(catch_errors = false))
                    F = integrate(integrand, x, m)
                    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
                    dF = Symbolics.expand_derivatives(Differential(x)(F))
                    for T in (Float64, BigFloat), point in points
                        t = T(point)
                        val = value_at(F, t)
                        slope = value_at(dF, t)
                        @test val isa T && isfinite(val)
                        @test slope isa T && isapprox(slope, expected(t); rtol = 32eps(T), atol = 0)
                    end
                end
            end
        end

        fractional_cube_root = x^2 * (1 + x^3)^(4 // 3) * (1 + (1 + x^3)^(2 // 3))
        check_higher_closed(fractional_cube_root, (-0.6, 0.3, 0.7, 1.1); root = -1)
        default_result = integrate(fractional_cube_root, x)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(default_result))
        default_value = value_at(default_result, -1)
        @test default_value isa Real && isfinite(default_value)

        safe_cube_root = x^2 * (1 + x^3)^(2 // 3) * (2 + x^3)
        expected_cube_root(t) = t^2 * cbrt(1 + t^3)^2 * (2 + t^3)
        for m in (RischMethod(), RischMethod(catch_errors = false))
            F = integrate(safe_cube_root, x, m)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
            dF = Symbolics.expand_derivatives(Differential(x)(F))
            v_zero = value_at(F, -1)
            @test v_zero isa Real && isfinite(v_zero)
            @test value_at(dF, -1) == 0
            for T in (Float64, BigFloat), point in (-2.0, -1.0, -0.5, 0.0, 1.0)
                t = T(point)
                value = value_at(F, t)
                slope = value_at(dF, t)
                @test value isa T && isfinite(value)
                @test slope isa T && isapprox(slope, expected_cube_root(t); rtol = 32eps(T), atol = 0)
            end
        end
    end
end
