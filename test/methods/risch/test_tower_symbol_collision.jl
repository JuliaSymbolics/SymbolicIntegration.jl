@testset "Risch tower symbol collisions" begin
    @testset "Integration variable named t1" begin
        @variables t1

        for method in (RischMethod(), RischMethod(catch_errors = false))
            result = integrate(exp(t1), t1, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            @test isequal(simplify(result - exp(t1); expand = true), 0)
            @test isequal(simplify(Symbolics.derivative(result, t1) - exp(t1); expand = true), 0)
        end

        for integrand in (t1 * exp(t1), log(t1), t1 * exp(t1^2), exp(t1)^2 + exp(t1))
            result = integrate(integrand, t1, RischMethod(catch_errors = false))
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            @test isequal(simplify(Symbolics.derivative(result, t1) - integrand; expand = true), 0)
        end

        trig_integrand = 1 / (1 + 2cos(t1))
        trig_result = integrate(trig_integrand, t1, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(trig_result))
        trig_residual = Symbolics.derivative(trig_result, t1) - trig_integrand
        evaluate_trig = Symbolics.build_function(trig_residual, t1; expression = Val(false))
        for point in (0.7 + 0im, 1.2 + 0im, 1.8 + 0im)
            @test abs(evaluate_trig(point)) < 1.0e-8
        end

        non_elementary = integrate(exp(t1) / t1, t1, RischMethod())
        @test SymbolicIntegration.contains_int(Symbolics.unwrap(non_elementary))
    end

    @testset "Integration variable named t2 with multi-atom tower" begin
        @variables t2
        method = RischMethod(catch_errors = false)
        for integrand in (exp(t2) + log(t2), atan(t2) + exp(t2))
            result = integrate(integrand, t2, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
            @test isequal(simplify(Symbolics.derivative(result, t2) - integrand; expand = true), 0)
        end
    end

    @testset "Tower-name disjointness in analyze_expr" begin
        @variables t1 t2
        _, _, vars1, _ = SymbolicIntegration.analyze_expr(Symbolics.unwrap(exp(t1)), Symbolics.unwrap(t1))
        syms1 = Symbol.(vars1)
        @test length(unique(syms1)) == length(syms1)
        @test !(:t1 in syms1[2:end])

        _, _, vars2, _ = SymbolicIntegration.analyze_expr(Symbolics.unwrap(exp(t2) + log(t2)), Symbolics.unwrap(t2))
        syms2 = Symbol.(vars2)
        @test length(unique(syms2)) == length(syms2)
        @test !(:t2 in syms2[2:end])
    end

    @testset "Parameters named like generated atoms" begin
        @variables x t1 t2

        @testset "End-to-end parameter handling" begin
            for integrand in (t1 * exp(x), exp(x) + t1, exp(t1 * x))
                result = integrate(integrand, x, RischMethod())
                @test isequal(
                    Symbolics.unwrap(result),
                    SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(x)),
                )
                @test_throws SymbolicIntegration.NotImplementedError integrate(
                    integrand, x, RischMethod(catch_errors = false)
                )
            end

            default_result = integrate(t1 * exp(x), x)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(default_result))
            @test isequal(simplify(default_result - t1 * exp(x); expand = true), 0)
        end

        @testset "Tower symbol reservation" begin
            used = SymbolicIntegration.reserved_symbol_names(
                Symbolics.unwrap(t1 * exp(x) + t2),
                (Symbolics.unwrap(x),),
            )
            @test :x in used
            @test :t1 in used
            @test :t2 in used
            @test SymbolicIntegration.fresh_tower_symbol!(used, 1) === :t3
            @test SymbolicIntegration.fresh_tower_symbol!(used, 1) === :t4
            dag = foldl((g, _) -> atan(g, -g^2), 1:25; init = t1)
            dag_used = SymbolicIntegration.reserved_symbol_names(
                Symbolics.unwrap(dag), (Symbolics.unwrap(t1),)
            )
            @test dag_used == Set([:t1])
        end
    end
end
