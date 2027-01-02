@testset "Transcendental functions with a single affine radicand" begin
    @variables t
    cases = (
        sin(sqrt(1 + t)) / sqrt(1 + t),
        exp(sqrt(t)),
        atan(sqrt(t)),
        atan(sqrt(t)) / (sqrt(t) * (1 + t)),
        sin(sqrt(t)),
        log(sqrt(t)),
        log(t) * sqrt(t),
        cos(sqrt(t))^2 / sqrt(t),
        exp(t^(1 // 3)),
        atan(sqrt(t)) / sqrt(t),
        log(t)^2 / t^(5 // 2),
    )
    method = RischMethod(catch_errors = false)
    for integrand in cases
        @testset "$integrand" begin
            primitive = integrate(integrand, t, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
            derivative = Symbolics.derivative(primitive, t)
            residual = Symbolics.build_function(derivative - integrand, t; expression = Val(false))
            for point in (0.25, 0.7, 1.3, 2.0, 4.0)
                @test abs(residual(point)) < 1.0e-9
            end
        end
    end

    integrand = exp(cbrt(2t - 1))
    primitive = integrate(integrand, t, method)
    residual = Symbolics.build_function(Symbolics.derivative(primitive, t) - integrand, t; expression = Val(false))
    @test abs(residual(-2.0)) < 1.0e-9
    @test abs(residual(2.0)) < 1.0e-9
end

@testset "Symbolic substitution of algebraic residue projections" begin
    @variables t s
    integrand = sqrt(t) * atan(t)
    for use_algebraic_closure in (false, true), catch_errors in (true, false)
        method = RischMethod(; use_algebraic_closure, catch_errors)
        primitive = integrate(integrand, t, method)
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
        derivative = Symbolics.derivative(primitive, t)
        for point in (0.25, 0.7, 1.3, 2.0, 4.0)
            substitutions = Dict(t => point)
            value = Symbolics.value(substitute(primitive, substitutions; fold = Val(true)))
            slope = Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
            @test value isa Real && isfinite(value)
            @test slope isa Real && isapprox(slope, sqrt(point) * atan(point); rtol = 32eps(Float64))
        end
        @test_throws DomainError Symbolics.value(substitute(primitive, Dict(t => -1.0); fold = Val(true)))
        renamed = substitute(primitive, Dict(t => s); fold = Val(false))
        unwrapped = Symbolics.unwrap(renamed)
        @test SymbolicIntegration.SymbolicUtils.shape(unwrapped) == SymbolicIntegration.SymbolicUtils.ShapeVecT()
        @test SymbolicIntegration.SymbolicUtils.symtype(unwrapped) <: Real
    end

    rational_primitive = integrate(1 / (t^5 + t + 3), t, RischMethod(catch_errors = false))
    renamed_rational = substitute(rational_primitive, Dict(t => s); fold = Val(false))
    @test SymbolicIntegration.SymbolicUtils.shape(Symbolics.unwrap(renamed_rational)) ==
        SymbolicIntegration.SymbolicUtils.ShapeVecT()
    @test SymbolicIntegration.SymbolicUtils.symtype(Symbolics.unwrap(renamed_rational)) <: Real
    slope = Symbolics.value(
        substitute(Symbolics.derivative(renamed_rational, s), Dict(s => 0.75); fold = Val(true))
    )
    @test isapprox(slope, 1 / (0.75^5 + 0.75 + 3); rtol = 32eps(Float64))
end

@testset "Exact indexed affine cosine" begin
    @variables xs[1:1]
    v = xs[1]
    large_slope = Int64(1) << 54
    for (offset, slope, point) in (
            (-1 // 10, 1, 0.1),
            (-3 // 10, 1, 0.3),
            (1 - large_slope, large_slope, nextfloat(1.0)),
        )
        radicand = offset + slope * Rational{BigInt}(point)
        result = integrate(cos(sqrt(offset + slope * v)), v, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        derivative = Symbolics.derivative(result, v)
        evaluate = Symbolics.build_function(derivative, xs; expression = Val(false))
        substitutions = Dict(v => point)
        if radicand < 0
            @test_throws DomainError evaluate([point])
            @test_throws DomainError Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
        else
            expected = Float64(cos(sqrt(BigFloat(radicand))))
            @test evaluate([point]) ≈ expected rtol = 8eps(Float64)
            @test Symbolics.value(substitute(derivative, substitutions; fold = Val(true))) ≈ expected rtol = 8eps(Float64)
        end
    end
end

@testset "Exact dependent and differential affine cosine" begin
    @variables t u(t)
    for v in (u, Differential(t)(u))
        for (offset, point) in ((-1 // 10, 0.1), (-3 // 10, 0.3))
            radicand = offset + Rational{BigInt}(point)
            result = integrate(cos(sqrt(offset + v)), v, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            derivative = Symbolics.derivative(result, v)
            evaluate = Symbolics.build_function(derivative, v; expression = Val(false))
            substitutions = Dict(v => point)
            if radicand < 0
                @test_throws DomainError evaluate(point)
                @test_throws DomainError Symbolics.value(substitute(derivative, substitutions; fold = Val(true)))
            else
                @test evaluate(point) == 1.0
                @test Symbolics.value(substitute(derivative, substitutions; fold = Val(true))) == 1.0
            end
        end
    end
end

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

    @testset "Fixed negative intercept with a symbolic slope" begin
        for (power, expected) in ((1 // 2, 5 // 3), (3 // 2, 37 // 35))
            integrand = (-1 + b * x)^power * (A + B * x)
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            if SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                continue
            end
            for T in (Float64, BigFloat)
                substitutions = Dict(x => T(1), b => T(2), A => T(1), B => T(5))
                @test value_at(result, substitutions) ≈ T(expected) rtol = 8eps(T)
                if T === BigFloat
                    @test central_difference(result, substitutions) ≈ 6 rtol = big"1e-35"
                end
                @test_throws DomainError value_at(result, merge(substitutions, Dict(b => T(0))))
            end
        end
    end

    @testset "Slope and intercept combinations" begin
        for slope in (2, -2 // 3, 1, -1, b), intercept in (3, -3 // 4, 0, a), power in (1 // 2, 3 // 2)
            radicand = intercept + slope * x
            # Symbolics distributes `(b*x)^power`, so a zero intercept needs the `sqrt` spelling.
            radical = isequal(intercept, 0) ? sqrt(radicand)^Int(2power) : radicand^power
            result = integrate(radical * (A + B * x), x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            if SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                continue
            end
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            slopes = isequal(slope, b) ? (2, -2, 0) : (slope,)
            intercepts = isequal(intercept, a) ? (3, -1, 0) : (intercept,)
            for b0 in slopes, a0 in intercepts, t in (-2, -1 // 4, 1, 2)
                r = a0 + b0 * t
                substitutions = Dict{Num, Any}(x => BigFloat(t), A => big"1.25", B => big"-0.75")
                isequal(slope, b) && (substitutions[b] = BigFloat(b0))
                isequal(intercept, a) && (substitutions[a] = BigFloat(a0))
                if r < 0
                    @test_throws DomainError value_at(result, substitutions)
                    @test_throws DomainError value_at(derivative, substitutions)
                elseif r > 0 || iszero(b0)
                    expected = sqrt(BigFloat(r))^Int(2power) * (big"1.25" - big"0.75" * BigFloat(t))
                    @test value_at(derivative, substitutions) ≈ expected rtol = big"1e-60"
                    @test central_difference(result, substitutions) ≈ expected rtol = big"1e-35"
                end
            end
        end
    end

    @testset "Radicand domain at zero slope" begin
        # Each cofactor is paired with its value and its antiderivative at `b = 0`.
        cofactors = (
            (b, 0, t -> 0),
            (b * x, 0, t -> 0),
            (b^2 * (A + B * x), 0, t -> 0),
            (A + b * x, 2, t -> 2t),
            (b + B * x, t -> 3t, t -> 3t^2 / 2),
            (A + B * x, t -> 2 + 3t, t -> 2t + 3t^2 / 2),
        )
        for (cofactor, value, primitive) in cofactors, intercept in (3, -1, 0, a), power in (1 // 2, 3 // 2)
            radicand = intercept + b * x
            radical = isequal(intercept, 0) ? sqrt(radicand)^Int(2power) : radicand^power
            result = integrate(radical * cofactor, x, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            if SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                continue
            end
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            intercepts = isequal(intercept, a) ? (3, -1, 0) : (intercept,)
            for T in (Float64, BigFloat), a0 in intercepts, t in (T(-2), T(1))
                substitutions = Dict{Num, Any}(x => t, b => T(0), A => T(2), B => T(3))
                isequal(intercept, a) && (substitutions[a] = T(a0))
                if a0 < 0
                    @test_throws DomainError value_at(result, substitutions)
                    @test_throws DomainError value_at(derivative, substitutions)
                else
                    root = sqrt(T(a0))^Int(2power)
                    expected_derivative = root * (value isa Function ? value(t) : value)
                    @test value_at(result, substitutions) ≈ root * primitive(t) rtol = 8eps(T)
                    @test value_at(derivative, substitutions) ≈ expected_derivative rtol = 8eps(T)
                end
            end
        end
    end

    @testset "Staged substitution" begin
        @variables y
        F = integrate((A + B * x) * (a + b * x)^(3 // 2), x, RischMethod())
        D = Symbolics.expand_derivatives(Differential(x)(F))
        remaining = Dict(x => 1, A => 3, B => 4)
        for fold in (Val(false), Val(true))
            for (expr, expected) in ((F, 333sqrt(3) / 35), (D, 21sqrt(3)))
                specialized = substitute(expr, Dict(a => 1, b => 2); fold)
                @test value_at(specialized, remaining) ≈ expected rtol = 8eps()
            end
            specialized = substitute(F, Dict(a => 1, b => 2); fold)
            derivative = Symbolics.expand_derivatives(Differential(x)(specialized))
            @test value_at(derivative, remaining) ≈ 21sqrt(3) rtol = 8eps()

            renamed = substitute(integrate(cos(sqrt(x)), x, RischMethod()), Dict(x => y); fold)
            @test value_at(renamed, Dict(y => 4)) ≈ 2 * (cos(2) + 2sin(2)) rtol = 8eps()
            derivative = Symbolics.expand_derivatives(Differential(y)(renamed))
            @test value_at(derivative, Dict(y => 4)) ≈ cos(2) rtol = 8eps()
        end
    end

    @testset "Radicand domain of products of radicals" begin
        radicand = a + b * x
        for (integrand, primitive) in (
                (sqrt(radicand) * radicand^(1 // 2), 1 // 4),
                (sqrt(radicand) * radicand^(3 // 2), 1 // 6),
            )
            F = integrate(integrand, x, RischMethod(catch_errors = false))
            D = Symbolics.expand_derivatives(Differential(x)(F))
            for T in (Float64, BigFloat)
                inside = Dict(x => T(2), a => T(-3), b => T(2))
                @test value_at(F, inside) ≈ T(primitive) rtol = 8eps(T)
                @test value_at(D, inside) ≈ 1 rtol = 8eps(T)
                for outside in (Dict(x => T(1), a => T(-3), b => T(2)), Dict(x => T(1), a => T(-3), b => T(0)))
                    @test_throws DomainError value_at(F, outside)
                    @test_throws DomainError value_at(D, outside)
                end
            end
            # The enclosure of the radicand straddles zero, so its sign comes from exact arithmetic.
            boundary = Dict{Num, Any}(x => 1 // 3, a => -1 // 3, b => 1)
            @test iszero(value_at(F, boundary))
            @test iszero(value_at(D, boundary))
            below = merge(boundary, Dict{Num, Any}(x => 1 / 3))
            @test_throws DomainError value_at(F, below)
            @test_throws DomainError value_at(D, below)
        end
    end

    @testset "Irrational arguments" begin
        radicand = a + b * x
        product = sqrt(radicand) * radicand^(3 // 2)
        F = integrate(A * B * product, x, RischMethod(catch_errors = false))
        D = Symbolics.expand_derivatives(Differential(x)(F))
        for expr in (F, D), (t, a0, b0) in ((1 // 3, -1 // 3, 1), (π, π, -1)), A0 in (0, 1)
            @test iszero(value_at(expr, Dict{Num, Any}(x => t, a => a0, b => b0, A => A0, B => π)))
        end
        for expr in (F, D)
            @test_throws DomainError value_at(expr, Dict{Num, Any}(x => 4, a => π, b => -1, A => 1, B => π))
        end

        # The cofactor cancels to zero away from the boundary.
        cancelling = integrate((A - B) * product, x, RischMethod(catch_errors = false))
        for expr in (cancelling, Symbolics.expand_derivatives(Differential(x)(cancelling)))
            @test iszero(value_at(expr, Dict{Num, Any}(x => 1, a => 2, b => 1, A => π, B => π)))
        end

        # Radicands within one Float64 rounding of zero keep their sign.
        root = integrate(A * sqrt(a + b * x), x, RischMethod(catch_errors = false))
        root_derivative = Symbolics.expand_derivatives(Differential(x)(root))
        below = Dict{Num, Any}(x => π, a => Float64(π), b => -1, A => 1)
        above = Dict{Num, Any}(x => π, a => -Float64(π), b => 1, A => 1)
        for expr in (root, root_derivative)
            @test_throws DomainError value_at(expr, below)
        end
        gap = setprecision(() -> BigFloat(π) - BigFloat(Float64(π)), BigFloat, 512)
        @test value_at(root_derivative, above) ≈ Float64(sqrt(gap)) rtol = 8eps()
        @test value_at(root, above) ≈ Float64(2 * gap * sqrt(gap) / 3) rtol = 8eps()

        for k in (big(10)^20, big(10)^32)
            cosine = integrate(cos(sqrt(1 + k * x)), x, RischMethod(catch_errors = false))
            expected = setprecision(() -> Float64(cos(sqrt(1 + k * BigFloat(π)))), BigFloat, 512)
            derivative = Symbolics.expand_derivatives(Differential(x)(cosine))
            @test value_at(derivative, Dict{Num, Any}(x => π)) ≈ expected rtol = 8eps()
        end

        mixed = Dict{Num, Any}(x => big"2.5", a => π, b => 1, A => ℯ, B => 1)
        expected = setprecision(() -> ℯ * (BigFloat(π) + big"2.5")^2, BigFloat, 512)
        @test value_at(D, mixed) ≈ expected rtol = 8eps(BigFloat)
    end

    @testset "Input exponent limit" begin
        F = integrate(a^6 * sqrt(a + b * x), x, RischMethod(catch_errors = false))
        D = Symbolics.expand_derivatives(Differential(x)(F))
        @test value_at(D, Dict(x => 1.0, a => 2.0, b => 2.0)) ≈ 128 rtol = 8eps()
        @test_throws SymbolicIntegration.NotImplementedError integrate(
            a^7 * sqrt(a + b * x), x, RischMethod(catch_errors = false)
        )
    end

    @testset "Constant square root times a parameter polynomial" begin
        integrand = (3 + 0 * x)^(1 // 2) * (A + B * x)
        simplified = 1.7320508075688772(A + B * x)
        primitive = integrate(integrand, x, RischMethod(catch_errors = false))
        @test isequal(
            integrate(integrand, x, RischMethod()),
            (3900231685776981 // 2251799813685248) * A * x +
                (3900231685776981 // 4503599627370496) * B * (x^2),
        )
        derivative = Symbolics.expand_derivatives(Differential(x)(primitive))
        @test value_at(derivative, Dict(x => 2.0, A => 3.0, B => 4.0)) ≈
            value_at(simplified, Dict(x => 2.0, A => 3.0, B => 4.0)) rtol = 8eps()
    end

    @testset "Sum of distinct affine square-root transcendentals" begin
        integrand = cos(sqrt(x)) + sin(sqrt(1 + x))
        primitive = integrate(integrand, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
        residual = Symbolics.build_function(
            Symbolics.derivative(primitive, x) - integrand, x; expression = Val(false)
        )
        for point in (0.25, 0.7, 1.3, 2.0, 4.0)
            @test abs(residual(point)) < 1.0e-9
        end
    end

    @testset "Declined square-root substitutions" begin
        for integrand in (
                exp(sqrt(x) + sqrt(1 + x)), cos(sqrt(1 + x^2)), cos(sqrt(a + b * x)),
                sqrt(a + x) / (1 + x^2),
                (2x)^(1 // 2) * (A + B * x), (b * x)^(3 // 2) * (A + B * x),
                (a + 0 * x)^(3 // 2) * (A + B * x),
            )
            @test isequal(integrate(integrand, x, RischMethod()), SymbolicIntegration.∫(integrand, x))
            @test_throws SymbolicIntegration.NotImplementedError integrate(
                integrand, x, RischMethod(catch_errors = false)
            )
        end
    end
end
