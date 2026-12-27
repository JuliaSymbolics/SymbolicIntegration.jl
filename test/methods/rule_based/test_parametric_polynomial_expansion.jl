using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

struct _TestReviewMeta end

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
    function split_integral(expr)
        u = Symbolics.unwrap(expr)
        closed = Num(0)
        rem = Num(0)
        function walk(node, scale)
            n = Symbolics.unwrap(node)
            if SymbolicUtils.iscall(n) && SymbolicUtils.operation(n) === SymbolicIntegration.∫
                @test !SymbolicIntegration.contains_var(scale, x)
                rem += scale * Num(SymbolicUtils.arguments(n)[1])
            elseif SymbolicUtils.iscall(n) && SymbolicUtils.operation(n) === (+)
                for arg in SymbolicUtils.arguments(n)
                    walk(arg, scale)
                end
            elseif SymbolicUtils.iscall(n) && SymbolicUtils.operation(n) === (*)
                args = SymbolicUtils.arguments(n)
                int_idx = findfirst(
                    arg -> SymbolicUtils.iscall(arg) &&
                        SymbolicUtils.operation(arg) === SymbolicIntegration.∫,
                    args,
                )
                if int_idx !== nothing
                    factor = prod(
                        (Num(args[i]) for i in eachindex(args) if i != int_idx);
                        init = Num(1),
                    )
                    walk(args[int_idx], scale * factor)
                else
                    closed += scale * Num(n)
                end
            else
                closed += scale * Num(n)
            end
        end
        walk(u, Num(1))
        return closed, rem
    end

    regression_cases = (
        ((x^2 / b + 1) * (a - x)^(1 - c), points),
        ((x^2 / (c + d) + 1) * (a - x)^(1 - b), points),
        ((x^2 / b + 1) / (a - x)^c, points),
        ((x^2 / b + x) * (a - x)^(1 - c), points),
        # Keep x < d = 0.6 so (d - x)^(1 - e) is real.
        ((a * x^2 / b + c) * (d - x)^(1 - e), (big"0.2", big"0.35", big"0.5")),
        ((x^2 + 1) * (a + c * x)^(1 - b), points),
        ((x^2 + 1) / (a + c * x)^b, points),
        ((d + e * x)^2 * (a + c * x)^(1 - b), points),
        ((x^2 + d^2) * (a + c * x)^(1 - b), points),
        (x^2 * (a + c * x)^(1 - b), points),
        (x^2 / (a + c * x)^b, points),
    )
    @testset "no wrong form: $f" for (f, case_points) in regression_cases
        integrand = compile(f)
        h = big"1.0e-25"
        for method_args in ((), (RuleBasedMethod(),))
            res = integrate(f, x, method_args...)
            closed, rem = split_integral(res)
            F = compile(closed)
            R = compile(rem)
            for point in case_points
                slope = (F(point + h, params...) - F(point - h, params...)) / (2h) +
                    R(point, params...)
                @test slope ≈ integrand(point, params...) rtol = 1.0e-25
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


    @testset "raw Term division polynomial coefficients" begin
        x2 = SymbolicUtils.term(^, X, 2; type = Real)
        x4 = SymbolicUtils.term(^, X, 4; type = Real)
        q = SymbolicUtils.term(
            +,
            SymbolicUtils.term(/, x2, A; type = Real),
            x2;
            type = Real,
        )
        raw = SymbolicUtils.term(/, x4, q; type = Real)

        coeffs = SymbolicIntegration.poly_coefficients(q, X)
        @test length(coeffs) == 3
        @test SymbolicIntegration.eq(coeffs[3], 1 + 1 / a)
        quotient = SymbolicIntegration.poly_quotient(x4, q, X)
        @test SymbolicIntegration.eq(quotient, a * x^2 / (1 + a))

        expanded = SymbolicIntegration.ext_expand(raw, X)
        f_expanded = Symbolics.build_function(expanded, x, a; expression = Val(false))
        f_raw = Symbolics.build_function(raw, x, a; expression = Val(false))
        for point in (0.2, 0.5, 0.9)
            @test f_expanded(point, 3.1) ≈ f_raw(point, 3.1) rtol = 1.0e-14
        end
    end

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

    # Exact binomial-shift arithmetic must not overflow machine Int64 / Rational{Int64}
    @testset "expand_linear_product overflow safety" begin
        overflow_cases = (
            (x^64, 1, 2, (1 + 2x)^(1 // 2), big"0.2"),
            (x^25, 3, 6, (3 + 6x)^(1 // 2), big"0.2"),
            (x^10, 10, 100, (10 + 100x)^(1 // 2), big"0.2"),
            (x^4, 10^5, 10^5, (10^5 + 10^5 * x)^(1 // 2), big"0.2"),
            ((1 + 1000x)^5, 1000, 1000, (1000 + 1000x)^(1 // 2), big"0.2"),
            (x^3, 10^7, 1, (10^7 + x)^(1 // 2), big"0.2"),
            (x^2, typemin(Int), 1, (big(typemin(Int)) + x)^2, big"0.2"),
            (x^63, 1, 2, (1 + 2x)^0.5, big"0.2"),
        )
        for (u_case, a_case, b_case, v_case, pt) in overflow_cases
            res = SymbolicIntegration.expand_linear_product(v_case, u_case, a_case, b_case, x)
            @test res !== nothing
            f_res = Symbolics.build_function(res, x; expression = Val(false))
            f_ref = Symbolics.build_function(u_case * v_case, x; expression = Val(false))
            setprecision(BigFloat, 512) do
                @test f_res(pt) ≈ f_ref(pt) rtol = 1.0e-40
            end
        end
        # End-to-end integration on previously overflowing/wrapping inputs
        res64 = integrate(x^64 * (1 + 2x)^(1 // 2), x, RuleBasedMethod())
        @test !SymbolicIntegration.contains_int(res64)
        f64 = Symbolics.build_function(res64, x; expression = Val(false))
        setprecision(BigFloat, 512) do
            pt, h = big"0.2", big"1e-40"
            @test (f64(pt + h) - f64(pt - h)) / (2h) ≈ pt^64 * sqrt(1 + 2pt) rtol = 1.0e-20
        end
    end

    # Wide integral float exponents must not throw InexactError in _nonneg_degree
    @testset "wide integral float exponents and guarded callers" begin
        for val in (2.0^63, 1.0e20, 1.0e100, 1.0f20, SymbolicUtils.Const{SymbolicUtils.SymReal}(1.0e20))
            @test SymbolicIntegration._nonneg_degree(val) == BigInt(SymbolicUtils.unwrap_const(val))
        end
        @test SymbolicIntegration.monomial(SymbolicUtils.term(^, X, 1.0e20), X) == BigInt(1.0e20)
        @test SymbolicIntegration.poly_degree(SymbolicUtils.term(^, X, 1.0e20), X) == BigInt(1.0e20)
        @test SymbolicIntegration.poly(SymbolicUtils.term(^, X, 1.0e20), X)
        @test SymbolicIntegration.poly_quotient(x^2 + 1, 1 + x^1.0e20, x) == 0
        @test isequal(
            SymbolicIntegration.poly_remainder(x^2 + 1, 1 + x^1.0e20, x),
            Symbolics.unwrap(x^2 + 1),
        )
        # Identically zero divisor with deg_q > deg_p must still throw.
        q_zero = (sin(a)^2 + cos(a)^2 - 1) * x^3
        @test_throws "poly_quotient division by zero polynomial" SymbolicIntegration.poly_quotient(x, q_zero, x)
        @test_throws "poly_remainder division by zero polynomial" SymbolicIntegration.poly_remainder(x, q_zero, x)
        # Hardware float element types must not be promoted to BigFloat.
        elp64 = SymbolicIntegration.expand_linear_product((1.5 + 2.5x)^(1 // 2), x^2, 1.5, 2.5, x)
        @test Symbolics.build_function(elp64, x; expression = Val(false))(0.2) isa Float64
        elp32 = SymbolicIntegration.expand_linear_product((1.5f0 + 2.5f0 * x)^(1 // 2), x^2, 1.5f0, 2.5f0, x)
        @test Symbolics.build_function(elp32, x; expression = Val(false))(0.2f0) isa Float32
        F_hw = integrate(x^2 * (1.5 + 2.5x)^(1 // 2), x, RuleBasedMethod())
        @test Symbolics.build_function(F_hw, x; expression = Val(false))(0.2) isa Float64
        # Symbolic/mixed coefficients must not leak BigInt, Rational{BigInt}, or BigFloat.
        for (expr, ev_vars, ev_args, expected_T) in (
                (x^2 * (a - x)^(1 - b), [x, a, b], (0.2, 3.1, 0.37), Float64),
                ((1 + x / (c + d)) * (a - x)^(1 - b), [x, a, b, c, d], (0.2, 3.1, 0.37, 1.7, 0.6), Float64),
                ((x^2 + c * x) * (1.5 + 2.5x)^(1 // 2), [x, c], (0.2, 1.7), Float64),
                ((x^2 + c * x) * (1.5f0 + 2.5f0 * x)^(1 // 2), [x, c], (0.2f0, 1.7f0), Float32),
                ((c * x^2 + 1) * (1 + 2x)^(1 // 2), [x, c], (0.2, 1.7), Float64),
                ((1.5 * c * x^2 + 1) * (1 + 2x)^(1 // 2), [x, c], (0.2, 1.7), Float64),
            )
            res_t = integrate(expr, x, RuleBasedMethod())
            @test !SymbolicIntegration.contains_int(res_t)
            f_t = Symbolics.build_function(res_t, ev_vars...; expression = Val(false))
            @test f_t(ev_args...) isa expected_T
        end
        # Standalone Float64/Float32 polynomial coefficients must neither throw TypeError
        # against symbolic linear factors nor leak BigFloat with numeric linear factors.
        for (expr, ev_vars, ev_args, expected_T, rtol_d) in (
                ((1.5 * x^2 + 1) * (a - x)^(1 - b), [x, a, b], (0.2, 3.1, 0.37), Float64, 1.0e-12),
                ((1.5f0 * x^2 + 1) * (a - x)^(1 - b), [x, a, b], (0.2f0, 3.1f0, 0.37f0), Float32, 1.0e-5),
                ((2.5 * x + 1) * (a - x)^(1 - b), [x, a, b], (0.2, 3.1, 0.37), Float64, 1.0e-12),
                ((x^2 + 1.5 * x) * (1.5 + 2.5 * x)^(1 // 2), [x], (0.2,), Float64, 1.0e-12),
                ((x^2 + 1.5f0 * x) * (1.5f0 + 2.5f0 * x)^(1 // 2), [x], (0.2f0,), Float32, 1.0e-5),
                ((1.5 * x^2 + 1) * (1 + 2 * x)^(1 // 2), [x], (0.2,), Float64, 1.0e-12),
                ((1.5f0 * x^2 + 1) * (1 + 2 * x)^(1 // 2), [x], (0.2f0,), Float32, 1.0e-5),
                ((1.5 * x^2 + c * x) * (1.5 + 2.5 * x)^(1 // 2), [x, c], (0.2, 1.7), Float64, 1.0e-12),
            )
            res_f = integrate(expr, x, RuleBasedMethod())
            @test !SymbolicIntegration.contains_int(res_f)
            f_f = Symbolics.build_function(res_f, ev_vars...; expression = Val(false))
            f_e = Symbolics.build_function(expr, ev_vars...; expression = Val(false))
            @test f_f(ev_args...) isa expected_T
            setprecision(BigFloat, 256) do
                bargs = map(v -> big(Float64(v)), ev_args)
                pt, rest, h = bargs[1], bargs[2:end], big"1e-20"
                @test (f_f(pt + h, rest...) - f_f(pt - h, rest...)) / (2h) ≈ f_e(pt, rest...) rtol = rtol_d
            end
        end
        # Direct expand_linear_product checks for wrapped Num floats, Irrational, and 1.0f0 factor.
        elp_num = SymbolicIntegration.expand_linear_product((1.5 + 2.5x)^(1 // 2), x^2, Num(1.5), Num(2.5), x)
        @test Symbolics.build_function(elp_num, x; expression = Val(false))(0.2) isa Float64
        elp_pi = SymbolicIntegration.expand_linear_product((pi - x)^(1 - b), x^2, pi, -1, x)
        @test Symbolics.build_function(elp_pi, x, b; expression = Val(false))(0.2, 0.37) isa Float64
        elp_f32_sym = SymbolicIntegration.expand_linear_product((a + x)^2, 1.5f0 * x, a, 1, x)
        @test Symbolics.build_function(elp_f32_sym, x, a; expression = Val(false))(1, 2) isa Float32
        # Exact Complex{Int} / Complex{Bool} (im) inputs must preserve exactness (no Complex{BigFloat} leak)
        # and avoid Int64 overflow at high degree.
        elp_ci1 = SymbolicIntegration.expand_linear_product(
            SymbolicUtils.term(^, (1 + im) + 2 * X, 1 // 2), X^2, 1 + im, 2, x
        )
        f_ci1 = Symbolics.build_function(elp_ci1, x; expression = Val(false))
        v_ci1 = f_ci1(0.2)
        @test v_ci1 isa Complex{Float64}
        @test v_ci1 ≈ (0.2^2) * sqrt((1 + im) + 0.4) rtol = 1.0e-12
        elp_ci2 = SymbolicIntegration.expand_linear_product(
            SymbolicUtils.term(^, 1 + (1 + im) * X, 1 // 2), X^2, 1, 1 + im, x
        )
        f_ci2 = Symbolics.build_function(elp_ci2, x; expression = Val(false))
        v_ci2 = f_ci2(0.2)
        @test v_ci2 isa Complex{Float64}
        @test v_ci2 ≈ (0.2^2) * sqrt(1 + (1 + im) * 0.2) rtol = 1.0e-12
        elp_im = SymbolicIntegration.expand_linear_product(
            (SymbolicUtils.unwrap(a) - X)^(1 - SymbolicUtils.unwrap(b)),
            im * X^2 + 1,
            SymbolicUtils.unwrap(a),
            -1,
            x,
        )
        f_im = Symbolics.build_function(elp_im, x, a, b; expression = Val(false))
        v_im = f_im(0.2, 3.1, 0.37)
        @test v_im isa Complex{Float64}
        @test v_im ≈ (im * 0.2^2 + 1) * (3.1 - 0.2)^(1 - 0.37) rtol = 1.0e-12
        elp_c64 = SymbolicIntegration.expand_linear_product(((1 + 2im) + X)^2, X^64, 1 + 2im, 1, x)
        f_c64 = Symbolics.build_function(elp_c64, x; expression = Val(false))
        setprecision(BigFloat, 512) do
            pt = big"0.2"
            @test f_c64(pt) ≈ pt^64 * ((1 + 2im) + pt)^2 rtol = 1.0e-40
        end
        # Irrational combined with Float32 must preserve Float32 in expand_linear_product
        # instead of promoting to Float64.
        elp_pi32 = SymbolicIntegration.expand_linear_product(
            (pi - X)^(1 - SymbolicUtils.unwrap(b)), 1.5f0 * X^2 + 1, pi, -1, x
        )
        f_pi32 = Symbolics.build_function(elp_pi32, x, b; expression = Val(false))
        @test f_pi32(0.2f0, 0.37f0) isa Float32
        setprecision(BigFloat, 256) do
            pt, bv = big"0.2", big"0.37"
            @test f_pi32(pt, bv) ≈ (big(1.5f0) * pt^2 + 1) * (big(pi) - pt)^(1 - bv) rtol = 1.0e-5
        end
        # Rule 2_3_34 must return unevaluated rather than passing `nothing` into ∫.
        huge_u = Num(SymbolicUtils.term(^, X, big(typemax(Int)) + 1))
        r_2334 = integrate(huge_u * 2^(1 + 3 * (a + b * x)^2), x, RuleBasedMethod())
        @test SymbolicIntegration.contains_int(r_2334)
    end


    @testset "floating-point affine shift overflow" begin
        @variables p
        for (s, k, z, rtol_d) in (
                (10.0f0, 40, big"-0.9875", 2eps(Float32)),
                (100000.0, 64, big"-0.99998", 1.0e-14),
            )
            u = x^k
            v = (s + s * x)^p
            expanded = SymbolicIntegration.expand_linear_product(v, u, s, s, x)
            @test expanded !== nothing
            f_expanded = Symbolics.build_function(expanded, x, p; expression = Val(false))
            f_original = Symbolics.build_function(u * v, x, p; expression = Val(false))
            pval = big"0.37"
            value = f_expanded(z, pval)
            reference = f_original(z, pval)
            @test isfinite(value)
            @test value ≈ reference rtol = rtol_d

            res = integrate(u * v, x)
            @test !SymbolicIntegration.contains_int(res)
            F = Symbolics.build_function(res, x, p; expression = Val(false))
            h = big"1.0e-30"
            slope = (F(z + h, pval) - F(z - h, pval)) / (2h)
            @test isfinite(slope)
            @test slope ≈ reference rtol = rtol_d
        end
    end

    @testset "polynomial degree cache isolation" begin
        shared = Symbolics.unwrap((a + x^2) / b)
        unchanged = deepcopy(shared)
        degrees = (
            SymbolicIntegration.poly_degree(shared, X),
            SymbolicIntegration.poly_degree(shared, A),
            SymbolicIntegration.poly_degree(shared, B),
            SymbolicIntegration.poly_degree(shared, X),
        )
        @test degrees == (2, 1, nothing, 2)
        @test isequal(shared, unchanged)
    end

    # Shared-DAG products and denominators must not blow up, and metadata-bearing vars must match via isequal
    X_meta = SymbolicUtils.unwrap(Symbolics.setmetadata(x, _TestReviewMeta, 123))
    @test SymbolicIntegration.monomial(SymbolicUtils.term(/, 1, X_meta), X) === nothing
    @test SymbolicIntegration.poly_degree(SymbolicUtils.term(/, 1, X_meta), X) === nothing
    @test !SymbolicIntegration.poly(SymbolicUtils.term(/, 1, X_meta), X)
    for bad_div in (
            SymbolicUtils.term(/, X, 0),
            SymbolicUtils.term(/, 1, 0),
            SymbolicUtils.term(/, 0, 0),
            SymbolicUtils.term(/, 1, 0.0),
            SymbolicUtils.term(/, SymbolicUtils.term(/, 1, 0), Symbolics.unwrap(a)),
            SymbolicUtils.term(*, X, SymbolicUtils.term(/, 1, 0)),
        )
        @test SymbolicIntegration.monomial(bad_div, X) === nothing
        @test SymbolicIntegration.poly_degree(bad_div, X) === nothing
    end
    @test SymbolicIntegration.monomial(SymbolicUtils.term(^, SymbolicUtils.term(/, X, 0), 0), X) === nothing
    @test SymbolicIntegration.monomial(SymbolicUtils.term(^, SymbolicUtils.unwrap(sin(x)), 0), X) === nothing

    dag_x = SymbolicUtils.unwrap(x^2 * x^-2)
    dag_free = SymbolicUtils.unwrap(a)
    for _ in 1:22
        dag_x = SymbolicUtils.term(*, dag_x, dag_x)
        dag_free = SymbolicUtils.term(*, dag_free, dag_free)
    end
    free_times_x2 = SymbolicUtils.term(*, dag_free, SymbolicUtils.unwrap(x^2))
    dag_free_x_sq = SymbolicUtils.term(^, SymbolicUtils.term(*, dag_free, X), 2)
    x_over_dag_free = SymbolicUtils.term(/, X, dag_free)
    SymbolicIntegration.monomial(Symbolics.unwrap(a * x^2), X)
    SymbolicIntegration.poly_degree(Symbolics.unwrap(x / a), X)
    t_dag_x = @elapsed begin
        @test SymbolicIntegration.monomial(dag_x, X) === nothing
    end
    t_dag_free = @elapsed begin
        @test SymbolicIntegration.monomial(free_times_x2, X) == 2
        @test SymbolicIntegration.monomial(dag_free_x_sq, X) == 2
        @test SymbolicIntegration.poly_degree(x_over_dag_free, X) == 1
    end
    @test t_dag_x < 0.5
    @test t_dag_free < 0.5
    @test !SymbolicIntegration.quadratic(dag_x, X)
end
