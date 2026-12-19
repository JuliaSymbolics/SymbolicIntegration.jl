using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Two-argument atan" begin
    @variables x a
    strict = RischMethod(catch_errors = false)

    for integrand in (
            atan(x, 2), atan(x, 1 + x^2), atan(x, a), atan(x, -1), atan(1, x), atan(x, 0),
            atan(x, Inf), atan(x, -1.0000000000000002 * x^2), atan(x, -x * abs(x)),
            atan(x, abs(x) / x), atan(x, abs(1 - x^2) / (1 - x^2)), atan(x, -x^2 * log(x)),
            atan(x, x / (tan(x) * cot(x) - 1)), atan(atan(x, 2), 1),
        )
        @testset "declines $integrand" begin
            for method in ((), (RischMethod(),))
                @test SymbolicIntegration.contains_int(integrate(integrand, x, method...))
            end
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, strict)
        end
    end

    all_methods = ((), (RischMethod(),), (strict,))
    for (integrand, methods) in (
            (atan(x), (all_methods..., (RuleBasedMethod(),))),
            (atan(x, 1), all_methods),
            (atan(x, 1.0), all_methods),
            (atan(x, -x^2), all_methods),
            (atan(x, x * (1 - x) / (1 + x)), all_methods),
            (atan(x, x * (1 - a * x) / (x + a)), all_methods),
            (atan(x, x * (1 - (a + 1) * x) / (x + a + 1)), all_methods),
            (atan(x, x * (1 - 0.1 * x) / (x + 0.1)), all_methods),
            (atan(x, x * (1 - sqrt(Num(2)) * x) / (x + sqrt(Num(2)))), all_methods),
            (atan(x, abs(1 + x^2) / (1 + x^2)), all_methods),
            (atan(x, abs(1 + (1 + x)^2) / (1 + (1 + x)^2)), all_methods),
        )
        @testset "evaluates $integrand" begin
            values_at(g) = Symbolics.build_function(
                Symbolics.substitute(g, Dict(a => 0.7); fold = Val(true)), x; expression = Val(false)
            )
            expected = values_at(integrand)
            for method in methods
                result = integrate(integrand, x, method...)
                @test !SymbolicIntegration.contains_int(result)
                f = values_at(result)
                for point in (-2.0, -0.5, 0.5, 2.0)
                    h = 1.0e-6
                    @test isapprox((f(point + h) - f(point - h)) / (2h), expected(point); atol = 1.0e-8)
                end
            end
        end
    end
    @test SymbolicIntegration.contains_int(integrate(atan(x, 1), x, RuleBasedMethod()))

    @testset "nested atan(u, $one_v) is analyzed in linear cost" for one_v in (1, 1.0)
        f = foldl((g, _) -> atan(g, one_v), 1:11; init = x)
        analyze() = SymbolicIntegration.analyze_expr(Symbolics.unwrap(f), Symbolics.unwrap(x))
        @test length(analyze()[2]) == 12
        @test (@allocated analyze()) < 1_000_000
    end

    # Analyzing operands again for each proof allocates over 100 MB at depth 11
    @testset "nested non-unit atan is analyzed once per level: $name" for (name, second) in (
            ("-u^2", g -> -g^2),
            ("u*(1 - u)/(1 + u)", g -> g * (1 - g) / (1 + g)),
        )
        f = foldl((g, _) -> atan(g, second(g)), 1:11; init = x)
        analyze() = SymbolicIntegration.analyze_expr(Symbolics.unwrap(f), Symbolics.unwrap(x))
        @test length(analyze()[2]) == 12
        @test (@allocated analyze()) < 1_000_000
    end

    # Here the analyzer's own cost grows with depth, so compare `atan(w, -w^2)`
    # with `w` alone: analyzing `w` again for the proof would at least double it
    @testset "non-unit proof does not analyze $h operands again" for h in (exp, tan, sin, sinh)
        w = h(foldl((g, _) -> atan(h(g), -h(g)^2), 1:4; init = x))
        function measure(f)
            analyze() = SymbolicIntegration.analyze_expr(Symbolics.unwrap(f), Symbolics.unwrap(x))
            depth = length(analyze()[2])
            return depth, @allocated(analyze())
        end
        operand_depth, operand_bytes = measure(w)
        depth, bytes = measure(atan(w, -w^2))
        @test depth == operand_depth + 1 == 11
        @test bytes < 1.5 * operand_bytes
    end

    # The outer antiderivative evaluates and leaves a remaining integral
    for integrand in (atan(log(x), -log(x)^2), atan(exp(x), -exp(x)^2))
        result = integrate(integrand, x, strict)
        @test SymbolicIntegration.contains_int(result)
        @test !isequal(result, SymbolicIntegration.∫(integrand, x))
    end
end
