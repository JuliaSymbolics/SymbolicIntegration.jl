@testset "Floating-point coefficients" begin
    @variables x
    D = Differential(x)
    for f in (2.5x, 0.1x, 1 / (1 + 2.5x), exp(2.5x), log(2.5x))
        @testset "$f" begin
            result = integrate(f, x, RischMethod(catch_errors = false))
            derivative = expand_derivatives(D(result))
            residual = Symbolics.build_function(derivative - f, x; expression = Val(false))
            for value in (0.5, 1.0, 2.0)
                @test isapprox(residual(value), 0.0; atol = 1.0e-12)
            end
        end
    end
    exact = Rational{BigInt}(0.1) / 2
    @test isequal(simplify(integrate(0.1x, x, RischMethod()) - exact * x^2; expand = true), 0)

    method = RischMethod(catch_errors = false)
    @testset "Exact polynomial coefficients" begin
        for a in (Float16(0.1), Float32(0.1), 0.1)
            result = integrate(a * x, x, method)
            @test isequal(result, (Rational{BigInt}(a) / 2) * x^2)
        end
    end

    @testset "Rational powers of constants: $f" for (f, exact_integrand) in (
            (Num(3)^(1 // 2) * x, y -> sqrt(3) * y),
            (Num(2)^(1 // 3) * x * exp(x), y -> cbrt(2) * y * exp(y)),
            (Num(5)^(-3 // 2) * log(x), y -> 5^(-1.5) * log(y)),
            (Num(2 // 3)^(1 // 2) / (1 + x^2), y -> sqrt(2 / 3) / (1 + y^2)),
            (1 / (Num(3)^(1 // 2) + x), y -> 1 / (sqrt(3) + y)),
            (sin(Num(3)^(1 // 2) * x), y -> sin(sqrt(3) * y)),
            ((1 + Num(3)^(1 // 2))^(1 // 2) * exp(x), y -> sqrt(1 + sqrt(3)) * exp(y)),
        )
        derivative = expand_derivatives(D(integrate(f, x, method)))
        evaluate = Symbolics.build_function(derivative, x; expression = Val(false))
        for value in (0.5, 1.0, 2.25)
            @test isapprox(evaluate(value), exact_integrand(value); rtol = 1.0e-12)
        end
    end

    setprecision(BigFloat, 256) do
        rate = Rational{BigInt}(0.1)
        left, right = BigFloat("0.25"), BigFloat("1.25")
        tolerance = 64eps(BigFloat(1))
        tenth, three_tenths = Rational{BigInt}(0.1), Rational{BigInt}(0.3)
        @testset "Inside sums, quotients and arguments: $f" for (f, exact_integrand) in (
                (1 / (1 + 2.5x), y -> 1 / (1 + 5 // 2 * y)),
                (1 / (1 + 0.1x), y -> 1 / (1 + tenth * y)),
                (log(1 + 2.5x), y -> log(1 + 5 // 2 * y)),
                (log(1 + 0.1x), y -> log(1 + tenth * y)),
                (x / (2 + 0.3x^2), y -> y / (2 + three_tenths * y^2)),
                (exp(1.5 + 0.1x), y -> exp(3 // 2 + tenth * y)),
            )
            derivative = expand_derivatives(D(integrate(f, x, method)))
            evaluate = Symbolics.build_function(derivative, x; expression = Val(false))
            for value in (BigFloat("0.5"), BigFloat(1), BigFloat("2.25"))
                @test isapprox(evaluate(value), exact_integrand(value); rtol = tolerance)
            end
        end
        @testset "Exponential powers" begin
            result = integrate(exp(0.1x)^3, x, method)
            evaluate = Symbolics.build_function(result, x; expression = Val(false))
            expected = (exp(3rate * right) - exp(3rate * left)) / (3rate)
            @test isapprox(evaluate(right) - evaluate(left), expected; rtol = tolerance)
        end
        @testset "Trigonometric harmonics" begin
            result = integrate(sin(0.1x)^6, x, method)
            derivative = expand_derivatives(D(result))
            evaluate = Symbolics.build_function(derivative, x; expression = Val(false))
            @test isapprox(evaluate(right), sin(rate * right)^6; atol = tolerance, rtol = 0)
        end
        @testset "Unsupported BigFloat coefficients" begin
            integrand = setprecision(BigFloat, 512) do
                BigFloat("0.1") * x
            end
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, method)
        end
    end
end
