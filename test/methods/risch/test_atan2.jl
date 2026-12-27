using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

struct _Atan2CapturingOp
    captured::Any
end
(op::_Atan2CapturingOp)(y) = op.captured + y

mutable struct _Atan2StatefulOp
    count::Int
end
(op::_Atan2StatefulOp)(y) = (op.count += 1; y + op.count)

struct _Atan2OpaqueOp end
(::_Atan2OpaqueOp)(y) = y + 1

@testset "[Risch] Two-argument atan" begin
    @variables x a b t cb(..)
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

    @testset "callbacks and opaque operators" begin
        indep = atan(x, x * (1 - cb(a) * x) / (x + cb(a)))
        pure_cb(z) = z + 0.3
        expected_fn = Symbolics.build_function(indep, x, a, cb; expression = Val(false))
        for method in (RischMethod(), strict)
            result = integrate(indep, x, method)
            @test !SymbolicIntegration.contains_int(result)
            f_val = Symbolics.build_function(result, x, a, cb; expression = Val(false))
            df_val = Symbolics.build_function(Symbolics.derivative(result, x), x, a, cb; expression = Val(false))
            for point in (-2.0, -0.5, 0.5, 2.0)
                h = 1.0e-6
                target = expected_fn(point, 0.7, pure_cb)
                @test isapprox(df_val(point, 0.7, pure_cb), target; atol = 1.0e-10)
                @test isapprox((f_val(point + h, 0.7, pure_cb) - f_val(point - h, 0.7, pure_cb)) / (2h), target; atol = 1.0e-8)
            end
        end

        cap = Num(SymbolicUtils.term(_Atan2CapturingOp(Symbolics.unwrap(x)), Symbolics.unwrap(a); type = Real))
        stateful = Num(SymbolicUtils.term(_Atan2StatefulOp(0), Symbolics.unwrap(a); type = Real))
        opaque = Num(SymbolicUtils.term(_Atan2OpaqueOp(), Symbolics.unwrap(a); type = Real))
        clo = Num(
            SymbolicUtils.term(
                let c = Symbolics.unwrap(x)
                    y -> c + y
                end, Symbolics.unwrap(a); type = Real
            )
        )
        ibound = Symbolics.Integral(t in (Num(0), x))(t)
        diff_op = Differential(x)(a)
        cap_ratio = Num(SymbolicUtils.term(/, Symbolics.unwrap(-x^2 * cap), Symbolics.unwrap(cap); type = Real))

        declined_cases = (
            atan(x, x * (1 - cb(x) * x) / (x + cb(x))),
            atan(x, x * (1 - cb(a + x) * x) / (x + cb(a + x))),
            atan(x, x * (1 - cap * x) / (x + cap)),
            atan(x, x * (1 - sin(cap) * x) / (x + sin(cap))),
            atan(x, cap_ratio),
            atan(x, x * (1 - stateful * x) / (x + stateful)),
            atan(x, x * (1 - opaque * x) / (x + opaque)),
            atan(x, x * (1 - clo * x) / (x + clo)),
            atan(x, x * (1 - ibound * x) / (x + ibound)),
            atan(x, x * (1 - diff_op * x) / (x + diff_op)),
        )
        for integrand in declined_cases
            relaxed_result = integrate(integrand, x, RischMethod())
            @test isequal(
                Symbolics.unwrap(relaxed_result),
                SymbolicIntegration.∫(Symbolics.unwrap(integrand), Symbolics.unwrap(x)),
            )
            @test_throws SymbolicIntegration.NotImplementedError integrate(integrand, x, strict)
        end
    end

    @testset "shared DAG operands remain bounded" begin
        function shared_x_dag(d)
            s = x + 1
            for _ in 1:d
                s = s * (x + 2) + s * (x + 3)
            end
            return s
        end
        function shared_param_dag(d)
            s = x + 1
            for _ in 1:d
                s = s * a + s * b
            end
            return s
        end

        xu = Symbolics.unwrap(x)
        sx16 = shared_x_dag(16)
        @test SymbolicIntegration.has_unary_atan_derivative(Symbolics.unwrap(sx16), Symbolics.unwrap(-sx16^2), xu)
        @test SymbolicIntegration.has_unary_atan_derivative(Symbolics.unwrap(sx16), Symbolics.unwrap(sx16 * (1 - sx16) / (1 + sx16)), xu)
        @test SymbolicIntegration.has_unary_atan_derivative(Symbolics.unwrap(sx16), Symbolics.unwrap(sx16 * (1 - 0.1 * sx16) / (sx16 + 0.1)), xu)
        @test !SymbolicIntegration.has_unary_atan_derivative(Symbolics.unwrap(sx16), Symbolics.unwrap(-1.0000000000000002 * sx16^2), xu)
        @test !SymbolicIntegration.has_unary_atan_derivative(Symbolics.unwrap(sx16), Symbolics.unwrap(-sx16^2 + 1), xu)
        @test SymbolicIntegration.has_unary_atan_derivative(Symbolics.unwrap(sin(sx16)), Symbolics.unwrap(-sin(sx16)^2), xu)
        @test length(SymbolicIntegration.analyze_expr(Symbolics.unwrap(atan(sx16, -sx16^2)), xu)[2]) == 2

        sx12 = shared_x_dag(12)
        for bad in (atan(sx12, 2), atan(sx12, -sx12^2 + 1))
            @test isequal(
                Symbolics.unwrap(integrate(bad, x, RischMethod())),
                SymbolicIntegration.∫(Symbolics.unwrap(bad), xu),
            )
            @test_throws SymbolicIntegration.NotImplementedError integrate(bad, x, strict)
        end

        s1 = shared_x_dag(1)
        dag_int = atan(s1, -s1^2)
        dag_res = integrate(dag_int, x, strict)
        @test !SymbolicIntegration.contains_int(dag_res)
        df_dag = Symbolics.build_function(Symbolics.derivative(dag_res, x), x; expression = Val(false))
        f_dag_orig = Symbolics.build_function(dag_int, x; expression = Val(false))
        for point in (-0.5, 0.25, 1.0)
            @test isapprox(df_dag(point), f_dag_orig(point); atol = 1.0e-10)
        end

        function measure_analyze(d)
            s = shared_x_dag(d)
            expr = Symbolics.unwrap(atan(s, -s^2))
            SymbolicIntegration.analyze_expr(expr, xu)
            return @allocated SymbolicIntegration.analyze_expr(expr, xu)
        end
        function measure_proof(d)
            s = shared_param_dag(d)
            su, sv = Symbolics.unwrap(s), Symbolics.unwrap(-s^2)
            SymbolicIntegration.has_unary_atan_derivative(su, sv, xu)
            return @allocated SymbolicIntegration.has_unary_atan_derivative(su, sv, xu)
        end

        a10 = measure_analyze(10)
        a14 = measure_analyze(14)
        a16 = measure_analyze(16)
        @test a14 < 4 * a10
        @test a16 < 1_000_000

        p10 = measure_proof(10)
        p14 = measure_proof(14)
        p16 = measure_proof(16)
        @test p14 < 4 * p10
        @test p16 < 1_000_000
    end
end
