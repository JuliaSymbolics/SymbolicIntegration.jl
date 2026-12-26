using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

@testset "Polynomials with parametric coefficients times a linear power" begin
    @variables x a b c d e
    vars = [x, a, b, c, d, e]
    compile(f) = Symbolics.build_function(f, vars...; expression = Val(false))
    params = (big"3.1", big"0.37", big"1.7", big"0.6", big"1.3")
    points = (big"0.2", big"0.35", big"0.5", big"0.9")

    # Mathematica's antiderivative, as quoted in issue #161
    reference = compile(
        (a - x)^(2 - b) * (2 * a^2 - 2 * a * (-2 + b) * x + (6 - 5 * b + b^2) * x^2) /
            ((-2 + b) * (-3 + b) * (-4 + b))
    )
    F = compile(integrate(x^2 * (a - x)^(1 - b), x))
    for point in points[2:end]
        @test F(point, params...) - F(points[1], params...) ≈
            reference(point, params...) - reference(points[1], params...) rtol = 1.0e-30
    end

    integrands = (
        x^2 * (a - x)^(1 - b),
        x^3 * (a - x)^(1 - b),
        x^2 * (a + x)^(1 - b),
        x^2 * (a - 2x)^(1 - b),
        x^2 * (a^2 - x)^(1 - b),
        x^2 * (a - x)^b,
        x^2 / (a - x)^b,
        (x^2 + d^2) * (a - x)^(1 - b),
        (d + c * x)^2 * (a - x)^b,
        (x / (c + d) + 1) * (a - x)^(1 - b),
    )
    @testset "$f" for f in integrands
        integrand = compile(f)
        h = big"1.0e-25"
        for method_args in ((), (RuleBasedMethod(),))
            res = integrate(f, x, method_args...)
            @test !SymbolicIntegration.contains_int(res)
            F = compile(res)
            for point in points
                slope = (F(point + h, params...) - F(point - h, params...)) / (2h)
                @test slope ≈ integrand(point, params...) rtol = 1.0e-25
            end
        end
    end

    # Symbolic denominators and symbolic linear x-coefficients must never return a wrong closed form
    regression_cases = (
        (x^2 / b + 1) * (a - x)^(1 - c),
        (x^2 / (c + d) + 1) * (a - x)^(1 - b),
        (x^2 / b + 1) / (a - x)^c,
        (x^2 / b + x) * (a - x)^(1 - c),
        (a * x^2 / b + c) * (d - x)^(1 - e),
        (x^2 + 1) * (a + c * x)^(1 - b),
        (x^2 + 1) / (a + c * x)^b,
        (d + e * x)^2 * (a + c * x)^(1 - b),
        (x^2 + d^2) * (a + c * x)^(1 - b),
        x^2 * (a + c * x)^(1 - b),
        x^2 / (a + c * x)^b,
    )
    @testset "no wrong form: $f" for f in regression_cases
        integrand = compile(f)
        h = big"1.0e-25"
        for method_args in ((), (RuleBasedMethod(),))
            res = integrate(f, x, method_args...)
            if SymbolicIntegration.contains_int(res)
                @test SymbolicIntegration.contains_int(res)
            else
                F = compile(res)
                for point in points
                    slope = (F(point + h, params...) - F(point - h, params...)) / (2h)
                    @test slope ≈ integrand(point, params...) rtol = 1.0e-25
                end
            end
        end
    end

    # Exact shift check for symbolic denominators in expand_linear_product
    elp_sym = SymbolicIntegration.expand_linear_product((a - x)^(1 - c), x^2 / b + 1, a, -1, x)
    f_elp_sym = compile(elp_sym)
    f_elp_sym_ref = compile((a - x)^(1 - c) * (x^2 / b + 1))
    for point in points
        @test f_elp_sym(point, params...) ≈ f_elp_sym_ref(point, params...) rtol = 1.0e-30
    end

    # Docstring sanity check for expand_linear_product
    elp = SymbolicIntegration.expand_linear_product((3 + 6x)^2.1, (-1 + 2x)^2, 3, 6, x)
    elp_ref = (4 // 1) * (3 + 6x)^2.1 - (4 // 3) * (3 + 6x)^3.1 + (1 // 9) * (3 + 6x)^4.1
    f_elp = Symbolics.build_function(elp, x; expression = Val(false))
    f_elp_ref = Symbolics.build_function(elp_ref, x; expression = Val(false))
    for point in (0.1, 0.5, 1.2)
        @test f_elp(point) ≈ f_elp_ref(point) rtol = 1.0e-14
    end

    X, A, B = Symbolics.unwrap.((x, a, b))
    degree(u) = SymbolicIntegration.poly_degree(Symbolics.unwrap(u), X)
    @test degree(a^2 - 2a * x + x^2) == 2
    @test degree(x^2 / b^2 - 2a * x / b^2 + a^2 / b^2) == 2
    @test degree(a * b) == 0
    @test degree(x / (a + x)) === nothing
    @test degree(a + x^4 * x^-2) === nothing
    @test !SymbolicIntegration.poly(a + x^4 * x^-2, x)
    @test degree((a + b) * x^2 / (c + d)) == 2
    @test SymbolicIntegration.monomial(SymbolicUtils.term(^, X, false), X) === nothing
    @test SymbolicIntegration.monomial(SymbolicUtils.term(^, X, true), X) === nothing

    # Call-shaped variables (indexed and dependent)
    @variables w[1:2] t y(t)
    call_cases = (
        (w[1]^2 * (a - w[1])^(1 - b), w[1]),
        ((d + c * w[1])^2 * (a - w[1])^b, w[1]),
        (y^2 * (a - y)^(1 - b), y),
    )
    @testset "call-shaped var: $f" for (f, v) in call_cases
        cvars = [v, a, b, c, d]
        ccomp(expr) = Symbolics.build_function(expr, cvars...; expression = Val(false))
        F = ccomp(integrate(f, v, RuleBasedMethod()))
        integrand = ccomp(f)
        h = big"1.0e-25"
        cparams = params[1:4]
        for point in points
            slope = (F(point + h, cparams...) - F(point - h, cparams...)) / (2h)
            @test slope ≈ integrand(point, cparams...) rtol = 1.0e-25
        end
    end
    @test SymbolicIntegration.monomial(Symbolics.unwrap(1 / w[1]), Symbolics.unwrap(w[1])) === nothing
    @test !SymbolicIntegration.poly(1 / w[1], w[1])

    # Cancelling negative powers must not drop terms during rational integration
    cancelling_integrands = (
        (a + x^4 * x^-2) / (a + b * x^2),
        (a + x^3 * x^-2) / (a + b * x),
        (1 + x^3 * x^-2) / (a + b * x),
    )
    @testset "cancelling negative powers: $f" for f in cancelling_integrands
        F = compile(integrate(f, x))
        integrand = compile(f)
        h = big"1.0e-25"
        for point in points
            slope = (F(point + h, params...) - F(point - h, params...)) / (2h)
            @test slope ≈ integrand(point, params...) rtol = 1.0e-25
        end
    end

    # Shared-DAG products must not cause exponential recursion in monomial
    dag_x = SymbolicUtils.unwrap(x^2 * x^-2)
    dag_free = SymbolicUtils.unwrap(a)
    for _ in 1:20
        dag_x = SymbolicUtils.term(*, dag_x, dag_x)
        dag_free = SymbolicUtils.term(*, dag_free, dag_free)
    end
    free_times_x2 = SymbolicUtils.term(*, dag_free, SymbolicUtils.unwrap(x^2))
    dag_free_x_sq = SymbolicUtils.term(^, SymbolicUtils.term(*, dag_free, X), 2)
    SymbolicIntegration.monomial(Symbolics.unwrap(a * x^2), X)
    t_dag_x = @elapsed begin
        @test SymbolicIntegration.monomial(dag_x, X) === nothing
    end
    t_dag_free = @elapsed begin
        @test SymbolicIntegration.monomial(free_times_x2, X) == 2
        @test SymbolicIntegration.monomial(dag_free_x_sq, X) == 2
    end
    @test t_dag_x < 0.5
    @test t_dag_free < 0.5
    @test !SymbolicIntegration.quadratic(dag_x, X)
end
