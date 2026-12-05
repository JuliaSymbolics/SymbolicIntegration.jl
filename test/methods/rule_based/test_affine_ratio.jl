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

@testset "Exact affine proportionality" begin
    @variables x a
    unwrap = Symbolics.unwrap
    pair(u, v) = SymbolicIntegration.linear_pair(unwrap(u), unwrap(v), unwrap(x))

    for T in (Int8, Int16, Int32, Int64, Int128, UInt8, UInt16, UInt32, UInt64, UInt128)
        @testset "$T" begin
            k = one(T) << (4 * sizeof(T))
            unit = one(T)
            signs = T <: Signed ? (unit, -unit) : (unit,)
            for sign in signs
                u = (sign * k) * x + sign
                v = k * x + (k + unit)
                @test !pair(u, v)
                @test !pair(v, u)
                @test pair(u, k * x + unit)

                q = sign // k
                r = unit // (k + unit)
                if T <: Signed
                    @test pair(q * x + q, r * x + r)
                    @test !pair(q * x + q, r * x + (2 * r))
                else
                    intercept = (k + unit) // (k - unit)
                    u = k * x + intercept
                    @test pair(u, u)
                    @test !pair(u, k * x + unit)
                end
            end
        end
    end

    k = Int64(1) << 32
    @test !pair(k * x + a, k * x + (k + 1) * a)
    @test !pair(k * a * x + 1, k * a * x + (k + 1))
    @test !pair(k * x + 1.0, k * x + (k + 1))
    @test pair(0.5 * x + 0.5, 2x + 2)

    q = 1 // 4_000_000_000
    r = 1 // 4_000_000_001
    u = q * x + q
    v = r * x + r
    @test pair(u, v)

    f = u / (4 + v^2)
    for method in ((RuleBasedMethod(),), ())
        @testset "integrate$(method)" begin
            F = integrate(f, x, method...)
            @test !occursin("∫", string(F))
            derivative = expand_derivatives(Differential(x)(F))
            df = Symbolics.build_function(derivative, x; expression = Val(false))
            setprecision(BigFloat, 256) do
                for point in (BigFloat(1) / 4, BigFloat(3) / 2, BigFloat(3))
                    expected = big(q) * (point + 1) / (4 + (big(r) * (point + 1))^2)
                    @test isapprox(df(point), expected; rtol = big"1e-50", atol = 0)
                end
            end
        end
    end
end
