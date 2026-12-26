using SymbolicUtils

@testset "Risch integer-valued rational exponents" begin
    @variables x y
    D = Differential(x)

    @testset "Issue #265 reproducer" begin
        integrand = (1 + x)^(2 // 1)
        for catch_errors in (false, true)
            result = integrate(integrand, x, RischMethod(; catch_errors))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            derivative = expand_derivatives(D(result))
            @test isequal(simplify(derivative - (1 + x)^2; expand = true), 0)
            evaluate_derivative = Symbolics.build_function(derivative, x; expression = Val(false))
            @test evaluate_derivative(0.5) ≈ 2.25
            @test isequal(simplify(expand_derivatives(D(result - (1 + x)^3 / 3)); expand = true), 0)
        end
    end

    supported_cases = (
        ("(1 + x)^(2//1)", (1 + x)^(2 // 1), t -> (1 + t)^2, (0.5, 1.5)),
        ("(1 + x)^(-2//1)", (1 + x)^(-2 // 1), t -> (1 + t)^(-2), (0.5, 1.5)),
        ("(1 + x)^(-1//1)", (1 + x)^(-1 // 1), t -> inv(1 + t), (0.5, 1.5)),
        ("(1 + x)^(1//1)", (1 + x)^(1 // 1), t -> 1 + t, (0.5, 1.5)),
        ("(1 + x)^(big(2)//1)", (1 + x)^(big(2) // 1), t -> (1 + t)^2, (0.5, 1.5)),
        ("(1 + x)^(-big(2)//1)", (1 + x)^(-big(2) // 1), t -> (1 + t)^(-2), (0.5, 1.5)),
        ("(1 + x)^(Int8(2)//Int8(1))", (1 + x)^(Int8(2) // Int8(1)), t -> (1 + t)^2, (0.5, 1.5)),
        ("1 / (1 + x^(2//1))", 1 / (1 + x^(2 // 1)), t -> inv(1 + t^2), (0.5, 1.5)),
        ("exp(x)^(2//1)", exp(x)^(2 // 1), t -> exp(t)^2, (0.5, 1.5)),
        ("exp(x^(2//1)) * x", exp(x^(2 // 1)) * x, t -> exp(t^2) * t, (0.5, 1.5)),
        ("log(x)^(2//1)", log(x)^(2 // 1), t -> log(t)^2, (0.5, 1.5)),
        ("sin(x)^(2//1)", sin(x)^(2 // 1), t -> sin(t)^2, (0.5, 1.5)),
        ("(1 + x)^2.0", (1 + x)^2.0, t -> (1 + t)^2, (0.5, 1.5)),
        ("(1 + x)^(-2.0)", (1 + x)^(-2.0), t -> (1 + t)^(-2), (0.5, 1.5)),
        ("sqrt(1 + x) / (x + 3)^(2//1)", sqrt(1 + x) / (x + 3)^(2 // 1), t -> sqrt(1 + t) / (t + 3)^2, (0.5, 1.5)),
        ("x^(2//1) * sqrt(1 + x^(3//1))", x^(2 // 1) * sqrt(1 + x^(3 // 1)), t -> t^2 * sqrt(1 + t^3), (0.5, 1.5)),
    )

    for catch_errors in (false, true)
        method = RischMethod(; catch_errors)
        @testset "Supported cases, catch_errors=$catch_errors" begin
            for (name, integrand, expected, points) in supported_cases
                @testset "$name" begin
                    result = integrate(integrand, x, method)
                    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                    derivative = expand_derivatives(D(result))
                    evaluate = Symbolics.build_function(derivative, x; expression = Val(false))
                    for point in points
                        @test evaluate(point) ≈ expected(point)
                    end
                end
            end
        end
    end

    @testset "Symbolic affine radicals" begin
        @variables a b A B
        point = Dict(x => 2.0, a => 3.0, b => 0.5, A => -1.25, B => 0.75)
        for integrand in (n -> sqrt(a + b * x) * (A + B * x)^n, n -> (a + b * x)^(3 // 2) * (A^n + B * x))
            result = integrate(integrand(2 // 1), x, RischMethod(catch_errors = false))
            derivative = expand_derivatives(D(result))
            value_at(expr) = Symbolics.value(substitute(expr, point; fold = Val(true)))
            @test value_at(derivative) ≈ value_at(integrand(2))
        end
    end

    @testset "Affine radical times integer-valued rational power" begin
        @variables a b A B
        coefficients = Dict(a => 3.0, b => 0.5, A => -1.25, B => 0.75)
        at(expr, t) = Symbolics.value(substitute(expr, merge(coefficients, Dict(x => t)); fold = Val(true)))
        reference(t) = sqrt(3 + t / 2) * (-5 / 4 + 3t / 4)^2
        primitive(t) = begin
            u = sqrt(3 + t / 2)
            9u^7 / 7 - 69u^5 / 5 + 529u^3 / 12
        end
        controls = (
            ("2//1", sqrt(a + b * x) * (A + B * x)^(2 // 1)),
            ("Int 2", sqrt(a + b * x) * (A + B * x)^2),
            ("big(2)//1", sqrt(a + b * x) * (A + B * x)^(big(2) // 1)),
        )
        for use_algebraic_closure in (false, true), catch_errors in (false, true)
            method = RischMethod(; use_algebraic_closure, catch_errors)
            @testset "use_algebraic_closure=$use_algebraic_closure, catch_errors=$catch_errors" begin
                for (name, integrand) in controls
                    @testset "$name" begin
                        result = integrate(integrand, x, method)
                        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                        derivative = expand_derivatives(D(result))
                        for t in (2.0, 0.0)
                            @test at(derivative, t) ≈ reference(t)
                        end
                        @test at(result, 2.0) - at(result, 0.0) ≈ primitive(2.0) - primitive(0.0)
                    end
                end
            end
        end

        @testset "Genuine roots keep the half-power path" begin
            integrand = (a + b * x)^(3 // 2) * (A + B * x)
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            derivative = expand_derivatives(D(result))
            for t in (2.0, 0.0)
                @test at(derivative, t) ≈ sqrt(3 + t / 2)^3 * (-5 / 4 + 3t / 4)
            end
        end

        @testset "evaluate_radical_result" begin
            @variables s r
            held = Symbolics.unwrap(sqrt(s)) * SymbolicUtils.term(^, Symbolics.unwrap(r), 2 // 1; type = Real)
            held_root = SymbolicUtils.term(^, Symbolics.unwrap(r), 3 // 2; type = Real)
            Nemo = SymbolicIntegration.Nemo
            same(u, v) = u isa Nemo.ArbFieldElem ? Nemo.overlaps(u, v) : u == v
            for field in (Nemo.ArbField(128), Nemo.algebraic_closure(Nemo.QQ))
                values = Dict(Symbolics.unwrap(s) => field(3), Symbolics.unwrap(r) => field(-5 // 4))
                @test same(SymbolicIntegration.evaluate_radical_result(held, values, field), sqrt(field(3)) * field(25 // 16))
                positive = Dict(Symbolics.unwrap(r) => field(9 // 4))
                @test same(SymbolicIntegration.evaluate_radical_result(held_root, positive, field), field(27 // 8))
                negative = Dict(Symbolics.unwrap(r) => field(-5 // 4))
                @test_throws DomainError SymbolicIntegration.evaluate_radical_result(held_root, negative, field)
            end
        end
    end

    @testset "Exact coefficients of symbolic bases" begin
        product = Symbolics.unwrap(3_000_000x)
        exact = big(3_000_000)^3
        cases = (
            ("big(3)", big(3), exact),
            ("big(3)//1", big(3) // 1, exact),
            ("small Int product with Int8(3)", Int8(3), nothing),
            ("small Int product with 3//1", 3 // 1, nothing),
        )
        for catch_errors in (false, true)
            method = RischMethod(; catch_errors)
            @testset "catch_errors=$catch_errors" begin
                for (name, exponent, expected) in cases
                    @testset "$name" begin
                        base = expected === nothing ? Symbolics.unwrap(3x) : product
                        integrand = Symbolics.wrap(SymbolicUtils.term(^, base, exponent; type = Real))
                        result = integrate(integrand, x, method)
                        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                        derivative = expand_derivatives(D(result))
                        value = Symbolics.value(substitute(derivative, Dict(x => 1); fold = Val(true)))
                        @test value isa Union{Integer, Rational}
                        @test value == something(expected, 27)
                    end
                end
            end
        end
    end

    @testset "Exact constant power coefficients" begin
        cases = (
            ("3_000_000^big(3)", 3_000_000, big(3), big(3_000_000)^3),
            ("3_000_000^(3//1)", 3_000_000, 3 // 1, big(3_000_000)^3),
            ("10^(-20//1)", 10, -20 // 1, 1 // big(10)^20),
            ("10^(-big(20))", 10, -big(20), 1 // big(10)^20),
            ("(3_000_000//7)^(3//1)", 3_000_000 // 7, 3 // 1, Rational{BigInt}(3_000_000, 7)^3),
            ("(10//3)^(-20//1)", 10 // 3, -20 // 1, Rational{BigInt}(3, 10)^20),
        )
        for catch_errors in (false, true)
            method = RischMethod(; catch_errors)
            @testset "catch_errors=$catch_errors" begin
                for (name, base, exponent, expected) in cases
                    @testset "$name" begin
                        integrand = Symbolics.wrap(SymbolicUtils.term(^, base, exponent; type = Real)) * x
                        result = integrate(integrand, x, method)
                        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                        derivative = expand_derivatives(D(result))
                        value = Symbolics.value(substitute(derivative, Dict(x => 1); fold = Val(true)))
                        @test value isa Union{Integer, Rational}
                        @test value == expected
                    end
                end
            end
        end
    end

    unsupported_cases = (
        ("1//0 exponent", (1 + x)^(1 // 0)),
        ("1//0 exponent on a transcendental radical", sqrt(sin(x))^(1 // 0)),
        ("non-integer float exponent", (1 + x)^2.5),
        ("overflowing positive BigInt rational", (1 + x)^(big(2)^100 // 1)),
        ("typemin(Int) rational", (1 + x)^(big(typemin(Int)) // 1)),
        ("float exponent with radical", sqrt(1 + x) / (x + 3)^2.0),
    )

    @testset "Unsupported exponents" begin
        for (name, integrand) in unsupported_cases
            @testset "$name" begin
                @test_throws SymbolicIntegration.NotImplementedError integrate(
                    integrand, x, RischMethod(catch_errors = false)
                )
                @test SymbolicIntegration.contains_int(
                    Symbolics.unwrap(integrate(integrand, x, RischMethod(catch_errors = true)))
                )
            end
        end
    end
end
