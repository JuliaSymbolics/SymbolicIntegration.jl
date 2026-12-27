@testset "Risch integration of higher-degree radicals" begin
    @variables x
    numeric_roots = SymbolicUtils.Postwalk() do term
        if SymbolicUtils.iscall(term)
            op = SymbolicUtils.operation(term)
            if isequal(op, SymbolicIntegration.Root)
                arg = SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term)))
                arg = arg isa SymbolicIntegration.AlgebraicRoot ? arg.value : arg
                return SymbolicIntegration.algebraic_root_value(arg)
            elseif op === SymbolicIntegration.algebraic_real ||
                    op === SymbolicIntegration.algebraic_imag
                arg = SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term)))
                return BigFloat(op(arg))
            end
        end
        return term
    end
    function evaluate_numeric(f, point)
        return setprecision(BigFloat, 256) do
            f = numeric_roots(Symbolics.unwrap(f))
            value = substitute(f, Dict(Symbolics.unwrap(x) => BigFloat(point)); fold = Val(true))
            return Symbolics.value(value)
        end
    end

    # Corpus integrands from the RischMethod vs RischIntegrate re-measurement.
    # Sample points lie in a real interval of each integrand.
    cases = (
        ((sqrt(1 + x^8) * (1 + 2 * x^8)) / (x + 2 * x^9 + x^17), (0.4, 0.8, 1.3)),
        (sqrt(1 + x^8) / (x * (1 + x^8)), (0.4, 0.8, 1.3)),
        (1 / (sqrt(1 - x^3) * x), (-0.6, 0.3, 0.7)),
        (x / sqrt(-71 - 96x + 10x^2 + x^4), (-2.0, -1.3, 4.6)),
        (sqrt(1 + x^3) / x, (-0.6, 0.4, 1.2)),
        ((1 + x^2) / (sqrt(1 + x^4) * (1 - x^2)), (-0.3, 0.0, 0.3, 0.7, 1.4)),
        ((1 - x^2) / (sqrt(1 + x^4) * (1 + x^2)), (-0.3, 0.0, 0.3, 0.7, 1.4)),
        (x / sqrt(1 - x^4), (-0.6, 0.0, 0.6)),
        (1 / (sqrt(1 + x^4) * x), (0.4, 0.8, 1.3)),
        (x / sqrt(1 + x^2 + x^4), (-1.2, 0.0, 1.2)),
        (
            (-2sqrt(1 + x^3) - 3sqrt(1 - 2x + x^5) * x^2 + 5sqrt(1 + x^3) * x^4) /
                (2sqrt(1 - 2x + x^5) * sqrt(1 + x^3)),
            (1.3, 1.8, 2.4),
        ),
        ((3x^2) / (2 * (1 + sqrt(1 + x^3) + x^3)), (-0.6, 0.4, 1.2)),
        (
            (-8 - 8x - x^2 - 3x^3 + 7x^4 + 4x^5 + 2x^6) /
                (sqrt(1 + 2x^2 + 4x^3 + x^4) * ((-1 + 2x^2)^2)),
            (0.3, 0.6, 0.8, 1.1, 1.8),
        ),
        (x^4 / sqrt(-2 + x^10), (-1.8, 1.5, 2.0)),
        (1 / sqrt(9 + 3x - 5x^2 + x^3), (0.0, 1.0, 4.0)),
        (1 / (9 + 3x - 5x^2 + x^3)^(3 // 2), (0.0, 1.0, 4.0)),
        (1 / (9 + 3x - 5x^2 + x^3)^(1 // 3), (0.0, 1.0, 4.0)),
        (1 / (9 + 3x - 5x^2 + x^3)^(2 // 3), (0.0, 1.0, 4.0)),
        (1 / (9 + 3x - 5x^2 + x^3)^(4 // 3), (0.0, 1.0, 4.0)),
        ((1 + x^7)^(1 // 3) * x^6, (-0.5, 0.4, 1.1)),
        (1 / (x * ((-27 + 2x^7)^(2 // 3))), (2.5, 3.0, 3.5)),
        ((1 + x^7)^(2 // 3) / x^8, (0.4, 0.8, 1.3)),
        ((3 + 4x^4)^(1 // 4) / x^2, (0.4, 0.8, 1.3)),
        (x^2 * (3 + 4x^4)^(5 // 4), (-1.1, 0.0, 0.4, 0.9)),
        ((3 + 4x^4)^(1 // 4) * x^6, (-1.1, 0.0, 0.4, 0.9)),
        (x^3 / (sqrt(1 + 2x^8) * (-1 + x^4)), (0.3, 1.4, 1.8)),
        (sqrt(1 + x^5 + x^10) * x^9, (-1.1, 0.4, 0.9)),
        (1 / (sqrt(4 + 2x^2 + x^4) * x^5), (-1.3, 0.6, 1.4)),
        ((-1 + x^2) / (sqrt(1 + 3x^2 + x^4) * x), (-1.3, 0.6, 1.4)),
        (((-3x^2 + x^4)^(3 // 5)) * (-3x + 2x^3), (-2.2, 2.1, 2.8)),
        (
            (-x^2 * ((-1 + 3x^3)^(2 // 3)) - 2x^5 + 3x^8) / ((-1 + 3x^3)^(3 // 4)),
            (0.9, 1.2, 1.6),
        ),
        (1 / ((2 + x^3)^(1 // 3) * (-1 + x^3)), (0.0, 0.3, 1.4, 1.8)),
        (1 / ((2 + x^4)^(1 // 4) * (1 + x^4)), (0.0, 0.3, 0.8, 1.4)),
        ((-1 + x^3) / (2 + x^3)^(1 // 3), (0.0, 0.3, 0.8, 1.4)),
        ((1 + x^4)^(3 // 4) / (2 + x^4)^2, (0.0, 0.3, 0.8, 1.4)),
        (1 / ((3 + 3x + 3x^2 + x^3)^(1 // 3) * (3x + 3x^2 + x^3)), (0.3, 0.8, 1.4)),
        ((1 + x^2) / (sqrt(1 + x^2 + x^4) * (1 - x^2)), (-0.3, 0.0, 0.3, 0.7, 1.4)),
        ((1 - x^2) / (sqrt(1 + x^2 + x^4) * (1 + x^2)), (-0.3, 0.0, 0.3, 0.7, 1.4)),
        ((-1 + x^4) / (sqrt(1 + x^2 + x^4) * x^2), (0.3, 0.7, 1.4)),
        (1 / (x * (1 - x^3)^(1 // 3)), (-0.6, 0.3, 0.7)),
        (1 / (-5 + 7x - 3x^2 + x^3)^(1 // 3), (1.4, 2.0, 2.8)),
        (x * (1 - x^3)^(1 // 3), (-0.6, 0.0, 0.3, 0.7)),
        ((1 - x^3)^(1 // 3) / x, (-0.6, 0.3, 0.7)),
        (sqrt(1 + x^4) / (1 - x^4), (-0.3, 0.0, 0.3, 0.7, 1.4)),
        (x / (sqrt(-1 + x^3) * (8 + x^3)), (1.4, 2.0, 2.8)),
        ((1 + x) / (sqrt(1 + x^3) * (-2 + x)), (-0.6, 0.3, 1.2)),
        ((-1 + x) / ((2 + x^3)^(1 // 3) * (1 + x)), (0.3, 0.8, 1.4)),
        (1 / ((2 + x^3)^(1 // 3) * (1 + x)), (0.3, 0.8, 1.4)),
        (x^2 / ((1 - x^3)^(1 // 3) * (1 + x^3)), (-0.6, 0.3, 0.7)),
        ((1 - x) / ((1 + x^3)^(1 // 3) * (1 + x + x^2)), (0.3, 0.8, 1.4)),
        ((1 - x^3)^(2 // 3), (-0.6, 0.0, 0.3, 0.7)),
        ((1 - x^3)^(2 // 3) / x, (-0.6, 0.3, 0.7)),
    )

    method = RischMethod(catch_errors = false)
    for (integrand, points) in cases
        @testset "$(integrand)" begin
            result = integrate(integrand, x, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            derivative = Symbolics.expand_derivatives(Differential(x)(result))
            for point in points
                primitive_value = evaluate_numeric(result, point)
                @test primitive_value isa Real && isfinite(primitive_value)
                value = evaluate_numeric(derivative, point)
                expected = evaluate_numeric(integrand, point)
                @test value isa Number && expected isa Number
                @test isfinite(real(value)) && isfinite(real(expected))
                @test isapprox(value, expected; rtol = big(1.0e-10), atol = big(1.0e-12))
            end
        end
    end

    @testset "Primitive increments on smooth real intervals" begin
        for (integrand, a, b) in (
                (1 / ((1 + x) * (2 + x^3)^(1 // 3)), -1.24, -1.23),
                (1 / ((1 + x) * (2 + x^3)^(1 // 3)), -0.38, -0.37),
                ((1 - x) / ((1 + x^3)^(1 // 3) * (1 + x + x^2)), -0.642, -0.641),
                (x / (sqrt(-1 + x^3) * (8 + x^3)), 3.99, 4.01),
                (x / (sqrt(-1 + x^3) * (8 + x^3)), 8.3, 8.33),
                (sqrt(1 + x^4) / (1 - x^4), -0.05, 0.05),
                ((1 - x^2) / (sqrt(1 + x^4) * (1 + x^2)), -0.05, 0.05),
            )
            F = integrate(integrand, x, method)
            h = (b - a) / 32
            expected = h / 3 * (
                evaluate_numeric(integrand, a) + evaluate_numeric(integrand, b) +
                    sum((isodd(i) ? 4 : 2) * evaluate_numeric(integrand, a + i * h) for i in 1:31)
            )
            @test evaluate_numeric(F, b) - evaluate_numeric(F, a) ≈ expected rtol = 1.0e-8
        end
    end

    @testset "Compiled primitive with algebraic log arguments" begin
        f = x^3 / (sqrt(1 + 2x^8) * (-1 + x^4))
        F = integrate(f, x, method)
        evaluate = Symbolics.build_function(F, x; expression = Val(false))
        for point in (0.3, 1.4, 1.8)
            value = evaluate(point)
            @test value isa Real && isfinite(value)
        end
    end

    @testset "Binomial primitives at a vanishing cube root" begin
        for f in (x * (1 - x^3)^(1 // 3), (1 - x^3)^(2 // 3))
            F = integrate(f, x, method)
            value = evaluate_numeric(F, 1.0)
            @test value isa Real && isfinite(value)
        end
        root = big(10)^18 + 3
        @test SymbolicIntegration.integer_cube_root(root^3) == root
    end

    @testset "Concurrent higher-radical integrations" begin
        f = x / sqrt(1 - x^4)
        for integrate_f in (
                () -> SymbolicIntegration.integrate_higher_radicals(f, x),
                () -> Symbolics.unwrap(integrate(f, x, method)),
            )
            expected = integrate_f()
            @test expected !== nothing && !SymbolicIntegration.contains_int(expected)
            start = Base.Event()
            tasks = [
                Threads.@spawn(
                    begin
                        wait(start)
                        integrate_f()
                    end
                ) for _ in 1:16
            ]
            notify(start)
            @test all(isequal(expected), fetch.(tasks))
            @test isequal(integrate_f(), expected)
            point = BigFloat(0.5)
            @test evaluate_numeric(f, point) ≈ point / sqrt(1 - point^4)
        end
    end

    @testset "non-elementary higher radical stays declined" begin
        f = sqrt(1 - x^6) / x^5
        @test isequal(
            Symbolics.unwrap(integrate(f, x, RischMethod())),
            SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)),
        )
        @test_throws SymbolicIntegration.NotImplementedError integrate(
            f, x, RischMethod(catch_errors = false)
        )
    end
end
