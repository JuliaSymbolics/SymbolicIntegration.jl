using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils: term

struct _CapturingOp
    captured::Any
end
(op::_CapturingOp)(y) = op.captured + y

mutable struct _StatefulOp
    count::Int
end
(op::_StatefulOp)(y) = (op.count += 1; y + op.count)

@testset "[Risch] x-independent symbolic expressions" begin
    @variables x a b t u(x) v(a) A[1:3] a_num::Number a_int::Int a_u::UInt a_c::Complex

    eval_at(expr, subs) = Symbolics.value(substitute(expr, subs; fold = Val(true)))

    function assert_unevaluated_and_strict(f, var = x)
        expected = SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(var))
        F = integrate(f, var, RischMethod(catch_errors = true))
        @test isequal(Symbolics.unwrap(F), expected)
        @test_throws SymbolicIntegration.NotImplementedError integrate(
            f, var, RischMethod(catch_errors = false)
        )
    end

    function assert_integrated(f, expected, var = x)
        points = (
            Dict(x => 2, a => 3, a_u => UInt(7)),
            Dict(x => -1, a => 5, a_u => UInt(4)),
        )
        for catch_errors in (true, false)
            F = integrate(f, var, RischMethod(; catch_errors))
            @test F isa Num
            @test isequal(Symbolics.unwrap(F), Symbolics.unwrap(expected))
            df = Symbolics.derivative(F, var)
            for subs in points
                @test eval_at(F, subs) == eval_at(expected, subs)
                @test eval_at(df, subs) == eval_at(f, subs)
            end
        end
    end

    @testset "Issue #240 reproducers" begin
        for catch_errors in (true, false), use_algebraic_closure in (false, true)
            method = RischMethod(; catch_errors, use_algebraic_closure)
            for (f, subs, expected_val) in (
                    (a, Dict(a => 3, x => -2), -6),
                    (sin(a) + a^2, Dict(a => 0.5, x => 2.0), (sin(0.5) + 0.5^2) * 2.0),
                )
                F = integrate(f, x, method)
                @test F isa Num
                @test isequal(F, f * x)
                @test isequal(Symbolics.derivative(F, x), f)
                @test eval_at(F, subs) == expected_val
            end
        end
    end

    @testset "General x-independent symbolic expressions" begin
        exprs = (
            2a,
            a + b,
            a / b,
            a^b,
            exp(a) / (1 + a^2),
            log(abs(a)) + sqrt(b),
            cbrt(a) + hypot(a, b),
            atan(a, b) + acot(a),
            sinh(a) + tanh(b),
            sin(a + Num(π)),
            2 * Num(π) + a,
            Float16(0.25) * a,
            BigFloat("1.5") * a,
            Num(Symbolics.unwrap((1 + 2im) * a)),
            Num(a_num),
            a_int,
            Num(Symbolics.unwrap(a_c)),
        )
        for catch_errors in (true, false)
            method = RischMethod(; catch_errors)
            for f in exprs
                F = integrate(f, x, method)
                @test F isa Num
                @test isequal(F, f * x)
                @test isequal(Symbolics.derivative(F, x), f)
            end
            F_div = integrate(a / Int8(2), x, method)
            @test F_div isa Num
            @test isequal(simplify(Symbolics.derivative(F_div, x) - a / Int8(2); expand = true), 0)
        end
        @test eval_at(integrate(Float16(0.25) * a, x, RischMethod()), Dict(a => Float16(0.5), x => Float16(3.0))) ==
            Float16(0.25) * Float16(0.5) * Float16(3.0)
        @test eval_at(integrate(BigFloat("1.5") * a, x, RischMethod()), Dict(a => BigFloat("2.0"), x => BigFloat("3.0"))) ==
            BigFloat("9.0")
    end

    @testset "Shared-subexpression DAG memoization" begin
        d = a
        for _ in 1:25
            d = sin(d) + d
        end
        F = integrate(d, x, RischMethod(catch_errors = false))
        @test F isa Num
        @test isequal(F, d * x)
    end

    @testset "Held arithmetic remains on normal Risch path" begin
        held = Num(term(*, Int8(8), Int8(8); type = Real))
        for catch_errors in (true, false)
            F = integrate(held, x, RischMethod(; catch_errors))
            @test eval_at(F, Dict(x => Int8(3))) == 192
        end

        held_a = Num(term(*, Int8(8), Symbolics.unwrap(a); type = Real))
        assert_integrated(held_a, 8a * x)
        held_with_symbols = (
            held + a,
            Num(term(+, Symbolics.unwrap(a), Symbolics.unwrap(b); type = Real)),
            Num(term(^, Int8(2), Int8(3); type = Real)) + a,
            Num(term(sin, 1; type = Real)) + a,
        )
        for f in held_with_symbols
            assert_unevaluated_and_strict(f)
        end

        for op in (sin, cos, sinh, exp, log, tan, atan, acot)
            assert_unevaluated_and_strict(Num(term(op, 1; type = Real)))
        end
    end

    @testset "Held arithmetic inside two-argument atan" begin
        held = Num(term(+, 1, 2; type = Real))
        for f in (atan(held, 2), atan(held, held), atan(held, -held^2))
            assert_unevaluated_and_strict(f)
        end
        default_res = integrate(atan(held, 2), x)
        @test !SymbolicIntegration.contains_int(default_res)
        @test eval_at(default_res, Dict(x => 2.0)) ≈ atan(3, 2) * 2.0
        @test isequal(integrate(atan(a, 2), x, RischMethod(catch_errors = false)), atan(a, 2) * x)
        @test isequal(integrate(Num(atan(3, 2)), x, RischMethod(catch_errors = false)), Num(atan(3, 2)) * x)
        @test isequal(integrate(atan(Num(3), 2), x), atan(Num(3), 2) * x)
        assert_unevaluated_and_strict(atan(Num(3), 2))
    end

    @testset "Opaque, stateful, and capturing calls remain on normal Risch path" begin
        ibound_x = Symbolics.Integral(t in (Num(0), x))(t)
        ibound_a = Symbolics.Integral(t in (Num(0), a))(t)
        opaque_cases = (
            ibound_x,
            ibound_x + a,
            ibound_a,
            Differential(x)(a),
            Differential(a)(sin(a)),
            Num(term(_CapturingOp(Symbolics.unwrap(x)), Symbolics.unwrap(a); type = Real)),
            Num(term(_StatefulOp(0), Symbolics.unwrap(a); type = Real)),
            u,
            v,
            a + u,
            a + v,
            A[1],
            A[1] + a,
        )
        for f in opaque_cases
            assert_unevaluated_and_strict(f)
        end
    end

    @testset "Unsigned and non-finite expressions remain on normal Risch path" begin
        assert_integrated(UInt(2) * a, 2a * x)
        assert_integrated(a_u, a_u * x)
        for f in ((UInt(2) // UInt(3)) + a, Inf * a, NaN * a)
            assert_unevaluated_and_strict(f)
        end
    end

    @testset "x-dependent expressions and control" begin
        assert_integrated(a + x, a * x + (1 // 2) * x^2)
        assert_integrated(a * x, (1 // 2) * a * x^2)
        assert_integrated(1 / (x + a), log(abs(a + x)))
        for f in (sin(a * x), a^x)
            assert_unevaluated_and_strict(f)
        end
        ctrl = integrate(exp(x) + x^3, x, RischMethod(catch_errors = false))
        @test isequal(simplify(ctrl - (exp(x) + (1 // 4) * x^4); expand = true), 0)
    end

    @testset "Non-symbol integration variables" begin
        for var in (A[1], x + 1)
            assert_unevaluated_and_strict(a, var)
        end
    end

    @testset "Keyword validation preserved" begin
        rejected = (
            (; catch_error = false) => MethodError,
            (; useQQBar = "yes") => TypeError,
            (; catchNotImplementedError = 1) => TypeError,
            (; catchAlgorithmFailedError = 1) => TypeError,
            (; max_radical_residue_degree = "x") => TypeError,
        )
        for (kwargs, exception) in rejected
            @test_throws exception integrate(a, x, RischMethod(); kwargs...)
        end
    end
end
