using Test, SymbolicIntegration, Symbolics

@testset "Affine factor ratios" begin
    @variables x a b
    pair = SymbolicIntegration.linear_pair
    for (u, v, expected) in (
            (4(x - 2) - 4, x - 2, false),
            (2x - 4, x - 2, true),
            (6x + 3, 4x + 2, true),
            (a * (x - 2), b * (x - 2), true),
            (a * x + b, x - 2, false),
        )
        @test pair(Symbolics.unwrap(u), Symbolics.unwrap(v), Symbolics.unwrap(x)) == expected
    end

    for f in ((4(x - 2) - 4) / ((x - 2)^2 + 4), (2x - 4) / ((x - 2)^2 + 4))
        F = integrate(f, x, RuleBasedMethod())
        @test !occursin("∫", string(F))
        derivative = expand_derivatives(Differential(x)(F))
        df = Symbolics.build_function(derivative, x; expression = Val(false))
        ff = Symbolics.build_function(f, x; expression = Val(false))
        for point in (3.0, 4.0, 5.0)
            actual = df(point)
            expected = ff(point)
            @test isapprox(actual, expected; atol = 1.0e-10, rtol = 1.0e-10)
        end
    end

    rules = (
        ("1_1_3_2_117", (u, v) -> u / (4 + v^2)),
        ("1_1_3_4_81", (u, v) -> u / ((1 + v^2) * (4 + v^2))),
        ("1_1_3_6_38", (u, v) -> u * (1 + v^2) * (4 + v^2) / (9 + v^2)),
        ("1_1_4_2_21", (u, v) -> u^2 / (v^2 + v^3)),
        ("1_2_2_2_36", (u, v) -> u / (1 + v^2 + v^4)),
    )
    for (id, form) in rules
        rule = SymbolicIntegration.RULES[findfirst(==(id), SymbolicIntegration.IDENTIFIERS)]
        for (u, v, proportional) in (
                (4x - 12, x - 2, false),
                (2x - 4, x - 2, true),
                (6x + 3, 4x + 2, true),
                (a * (x - 2), x - 2, true),
                (a * x + b, x - 2, false),
            )
            f = form(u, v)
            result = SymbolicIntegration.rule3(rule, Symbolics.unwrap(f), Symbolics.unwrap(x))
            if !proportional
                @test result === nothing
            elseif result !== nothing
                derivative = expand_derivatives(Differential(x)(Num(result)))
                df = Symbolics.build_function(derivative, x, a, b; expression = Val(false))
                ff = Symbolics.build_function(f, x, a, b; expression = Val(false))
                for point in (3.0, 4.0, 5.0)
                    @test isapprox(df(point, 2.0, 1.0), ff(point, 2.0, 1.0); atol = 1.0e-10, rtol = 1.0e-10)
                end
            else
                @test isequal(u, a * (x - 2))
            end
        end
    end

end
