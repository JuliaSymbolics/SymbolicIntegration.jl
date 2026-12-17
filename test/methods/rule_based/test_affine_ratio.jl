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
                (a * x - 2a, x - 2, true),
                (a * x + b, x - 2, false),
            )
            f = form(u, v)
            result = SymbolicIntegration.rule3(rule, Symbolics.unwrap(f), Symbolics.unwrap(x))
            if !proportional
                @test result === nothing
            else
                @test result !== nothing
                derivative = expand_derivatives(Differential(x)(Num(result)))
                df = Symbolics.build_function(derivative, x, a, b; expression = Val(false))
                ff = Symbolics.build_function(f, x, a, b; expression = Val(false))
                for point in (3.0, 4.0, 5.0)
                    @test isapprox(df(point, 2.0, 1.0), ff(point, 2.0, 1.0); atol = 1.0e-10, rtol = 1.0e-10)
                end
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

# Checks `F' == f` with 256-bit arguments, away from the roots of the affine factors.
function antiderivative_matches(F, f, x; rtol)
    df = Symbolics.build_function(expand_derivatives(Differential(x)(F)), x; expression = Val(false))
    ff = Symbolics.build_function(f, x; expression = Val(false))
    return setprecision(BigFloat, 256) do
        all((big"-0.7", big"0.25", big"1.5", big"3.5")) do point
            isapprox(df(point), ff(point); rtol, atol = 0)
        end
    end
end

@testset "Mixed-type affine proportionality" begin
    @variables x a b w[1:2]
    unwrap = Symbolics.unwrap
    pair(u, v) = SymbolicIntegration.linear_pair(unwrap(u), unwrap(v), unwrap(x))
    k, c = Int64(1) << 40, Int64(1) << 24
    h = Int64(1) << 32
    zero_divisor = (a + 1)^2 - a^2 - 2a - 1

    @testset "$T slope, $W partner" for (T, s) in (
                (Float16, 12), (Float32, 40), (Float64, 60), (BigFloat, 100),
            ),
            (W, t) in (
                (Int16, 12), (Int64, 24), (UInt64, 56), (Int128, 100), (UInt128, 100),
                (BigInt, 200), (Rational{Int64}, 56), (Float32, 24), (Float64, 53),
            )
        large, other = Int128(1) << s, W(big(2)^t)
        # `other + 1`, or the next value up where `W` cannot hold that.
        near = W(big(2)^t + (W <: AbstractFloat ? big(2)^(t - precision(W) + 1) : 1))
        for scale in (1, a)
            u = large * scale * x + T(large) * scale
            @test !pair(u, other * x + near)
            @test !pair(other * x + near, u)
            @test pair(u, other * x + other)
            @test pair(other * x + other, u)
        end
    end

    cases = (
        # rounding or wraparound while expanding
        (2.0^53 * (x + 1.0) + 1.0 * x, (2.0^53 + 1) * x + 2.0^53, false),
        (h * (h * x + 1), x + 1, false),
        (h * (h * x + h), x + 1, true),
        (0.1 * (3x + 9), x + 3, true),
        (0.1 * (3x + 10), x + 3, false),
        # equal only after rounding a cross-product
        (0.30000000000000004x + 0.9, 3x + 9, false),
        (x / 3.0 + 1 / 3, x + 1, false),
        (k * x + Float32(k), c * x + (c + 1), false),
        (big"0.1" * x + big"0.3", x + 3, false),
        (big"0.5" * x + big"1.5", x + 3, true),
        # symbolic and opaque coefficients
        (k * a * x + Float32(k) * a, c * x + (c + 1), false),
        (0.1 * a * x + 0.3 * a, x + 3, false),
        (0.5 * a * x + 1.5 * a, x + 3, true),
        (π * x + π, x + 1, true),
        (π * x + Float64(π), x + 1, false),
        (2.0 * π * x + 2.0 * π, x + 1, true),
        (ℯ * a * x + ℯ * b, a * x + b, true),
        (sqrt(a) * sqrt(a) * x + a, x + 1, true),
        ((sin(a)^2 + cos(a)^2) * x + 1, x + 1, true),
        (sin(0.5a) * x + sin(0.5a), x + 1, true),
        (a^(1 // 2) * x + 1, a * x + a^(1 // 2), true),
        (a^b * x + a^b, x + 1, true),
        (abs(a) * x + abs(a), 2x + 2, true),
        (w[1] * x + w[1], x + 1, true),
        (w[1] * x + w[2], x + 1, false),
        ((a * x + 1) / b, a * x + 1, true),
        # not finite or not linear
        (NaN * x + 1, x + 1, false),
        (Inf * x + 1, x + 1, false),
        (x + Inf, x + Inf, false),
        (abs(x) + x, x + 1, false),
        (x, abs(2.0^53 * (x + 1.0) + x) + x, false),
        ((x + 1) / zero_divisor, x + 1, false),
        (x + 1, (x + 1) / zero_divisor, false),
        ((a * x + a) / zero_divisor, x + 1, false),
        ((x + a) / zero_divisor, (x + a) / zero_divisor, false),
    )
    @testset "$u, $v" for (u, v, expected) in cases
        @test pair(u, v) == expected
    end

    rule_forms = (
        ("1_1_3_2_117", (u, v) -> u / (4 + v^2)),
        ("1_1_3_4_81", (u, v) -> u / ((1 + v^2) * (4 + v^2))),
        ("1_1_3_6_38", (u, v) -> u * (1 + v^2) * (4 + v^2) / (9 + v^2)),
        ("1_1_4_2_21", (u, v) -> u^2 / (v^2 + v^3)),
        ("1_2_2_2_36", (u, v) -> u / (1 + v^2 + v^4)),
    )
    rejected = (
        (k * x + Float32(k), c * x + (c + 1)),
        (k * x + Float64(k), c * x + (c + 1)),
        (0.3x + 0.7, 3x + 9),
        (0.30000000000000004x + 0.9, 3x + 9),
        (big"0.1" * x + big"0.3", x + 3),
        (4x - 12, x - 2),
    )
    @testset "isolated rule $id" for (id, form) in rule_forms
        rule = SymbolicIntegration.RULES[findfirst(==(id), SymbolicIntegration.IDENTIFIERS)]
        for (u, v) in rejected
            @test SymbolicIntegration.rule3(rule, unwrap(form(u, v)), unwrap(x)) === nothing
        end
        for T in (Float32, Float64)
            u = k * x + T(k)
            @test SymbolicIntegration.rule3(rule, unwrap(form(u, c * x + c)), unwrap(x)) !== nothing
        end
    end

    forms = last.(rule_forms[1:4])
    rule_based_rejected = (
        (0.3x + 0.7, 3x + 9, 1:4),
        (0.30000000000000004x + 0.9, 3x + 9, 1:4),
        (big"0.1" * x + big"0.3", x + 3, 1:4),
        (4x - 12, x - 2, 1:3),
    )
    @testset "rule-based form $i of $u, $v" for (u, v, form_indices) in rule_based_rejected,
            i in form_indices
        f = forms[i](u, v)
        F = integrate(f, x, RuleBasedMethod())
        @test occursin("∫", string(F)) || antiderivative_matches(F, f, x; rtol = 1.0e-10)
    end

    solved = (
        (k * x + Float32(k), c * x + c),
        (0.5x + 1.5, x + 3),
        (6x + 3, 4x + 2),
    )
    @testset "integrate form $i of $u, $v" for (u, v) in solved, (i, form) in enumerate(forms)
        f = form(u, v)
        for method in ((RuleBasedMethod(),), ())
            F = integrate(f, x, method...)
            @test !occursin("∫", string(F))
            @test antiderivative_matches(F, f, x; rtol = 1.0e-10)
        end
    end

    f = (4x - 12) / (4 + (x - 2)^2)
    F = integrate(f, x)
    @test !occursin("∫", string(F))
    @test antiderivative_matches(F, f, x; rtol = 1.0e-10)
end

@testset "Call-shaped integration variables" begin
    @variables w[1:2] t y(t)
    pair(u, v, x) = SymbolicIntegration.linear_pair(
        Symbolics.unwrap(u), Symbolics.unwrap(v), Symbolics.unwrap(x)
    )
    for z in (w[1], y)
        @test pair(6z + 3, 4z + 2, z)
        @test !pair(6z + 4, 4z + 2, z)
        f = (6z + 3) / (4 + (4z + 2)^2)
        for method in ((RuleBasedMethod(),), ())
            F = integrate(f, z, method...)
            @test !occursin("∫", string(F))
            derivative = expand_derivatives(Differential(z)(F))
            df = Symbolics.build_function(derivative, z; expression = Val(false))
            @test isapprox(df(3), 21 // 200; rtol = 1.0e-12)
        end
    end
end
