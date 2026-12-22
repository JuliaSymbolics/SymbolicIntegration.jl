using Test
using PolyLog
using SymbolicIntegration
using SymbolicUtils
using Symbolics

function any_call(pred, expr)
    u = Symbolics.unwrap(expr)
    SymbolicUtils.iscall(u) || return false
    pred(SymbolicUtils.operation(u)) && return true
    return any(arg -> any_call(pred, arg), SymbolicUtils.arguments(u))
end

has_differential(expr) = any_call(op -> op isa Differential, expr)
has_reli(expr) = any_call(op -> op === PolyLog.reli, expr)
has_euler(expr) = any_call(op -> op === SymbolicIntegration.removable_euler_primitive, expr)

function euler_derivative_reference(order, t, a, rate, weighted)
    tb, ab, rb = BigFloat(t), BigFloat(a), BigFloat(rate)
    scale = inv(ab)
    if iszero(tb)
        order == 2 && return (weighted ? scale : -scale) / 2
        order == 3 && return scale * rb / 6
    end
    f(x) = begin
        ux = rb * x
        v = x / (ab * expm1(ux))
        weighted ? v * exp(ux) : v
    end
    fp(x) = begin
        ux = rb * x
        em = expm1(ux)
        eu = exp(ux)
        base = (em - x * rb * eu) / (ab * em^2)
        weighted ? base * eu + f(x) * rb : base
    end
    if order == 2
        return fp(tb)
    end
    h = BigFloat(10)^(-20)
    return (fp(tb + h) - fp(tb - h)) / (2h)
end

function euler_exp_series_reference(prim_order, t, a, rate, weighted)
    return setprecision(BigFloat, 512) do
        m = prim_order - 1
        tb, ab, rb = BigFloat(t), BigFloat(a), BigFloat(rate)
        scale = inv(ab)
        u = weighted ? -rb * tb : rb * tb
        v = abs(u)
        s = zero(BigFloat)
        maxk = max(5000, ceil(Int, 1200 / Float64(v)))
        tol = eps(BigFloat)
        if m == 0
            for k in 1:maxk
                term = v * exp(-k * v)
                s += term
                if k > 1 && k * v > 4 && abs(term) <= tol * max(abs(s), floatmin(BigFloat))
                    break
                end
            end
            bp = u > 0 ? s : v + s
            return scale * bp / rb
        end
        for k in 1:maxk
            kb = BigFloat(k)
            term = kb^(m - 1) * (kb * v - m) * exp(-kb * v)
            s += term
            if k > 1 && k * v > m + 2 && abs(term) <= tol * max(abs(s), floatmin(BigFloat))
                break
            end
        end
        isodd(m) && (s = -s)
        bp = if u > 0
            s
        elseif m == 1
            -one(BigFloat) - s
        else
            isodd(m) ? -s : s
        end
        weighted && isodd(m) && (bp = -bp)
        return scale * rb^(m - 1) * bp
    end
end

function reli_series_derivative_reference(k, n, t)
    return setprecision(BigFloat, 256) do
        tb = BigFloat(t)
        nb = BigFloat(n)
        s = zero(BigFloat)
        for m in 0:5000
            j = m + k
            coeff = prod(BigFloat(j - i) for i in 0:(k - 1)) / BigFloat(j)^nb
            term = coeff * tb^m
            s += term
            if m > 0 && abs(term) <= eps(BigFloat) * max(abs(s), floatmin(BigFloat))
                break
            end
        end
        return s
    end
end

@testset "PolyLog.reli symbolic derivatives" begin
    @variables x a k
    method = RuleBasedMethod()

    @testset "Issue #257 reproducer" begin
        integrand = x * exp(x) / (exp(x) - 1)
        F = integrate(integrand, x, method)
        D = Symbolics.derivative(F, x)
        @test has_euler(F)
        @test !has_differential(D)
        @test isequal(
            Symbolics.expand_derivatives(Differential(x)(F); throw_no_derivative = true),
            D,
        )
        dF = Symbolics.build_function(D, x; expression = Val(false))
        for t in (-1.5, -0.7, 0.7, 1.5)
            @test dF(t) ≈ t / (-expm1(-t)) rtol = 1.0e-12
        end
        for t in (-700.0, -710.0)
            ref = setprecision(BigFloat, 256) do
                tb = BigFloat(t)
                tb * exp(tb) / expm1(tb)
            end
            @test dF(t) > 0
            @test dF(t) ≈ Float64(ref) rtol = 1.0e-12
        end
    end

    @testset "RuleBased integrals with dilogarithmic antiderivatives" begin
        cases = (
            (log(x) / (1 + x), has_reli, t -> log(t) / (1 + t), (0.3, 0.7, 2.5)),
            (x / (exp(x) - 1), has_euler, t -> t / expm1(t), (-0.6, 0.7, 700.0, 710.0)),
            (x / (exp(x) + 1), has_reli, t -> t / (exp(t) + 1), (-0.6, 0.7)),
            (x * exp(x) / (2exp(x) - 1), has_reli, t -> t / (2 - exp(-t)), (-1.5, 0.7)),
            (atanh(x) / x, has_reli, t -> atanh(t) / t, (-0.5, 0.5)),
        )
        for (integrand, has_head, reference, points) in cases
            F = integrate(integrand, x, method)
            D = Symbolics.derivative(F, x)
            @test has_head(F)
            @test !has_differential(D)
            @test isequal(
                Symbolics.expand_derivatives(Differential(x)(F); throw_no_derivative = true),
                D,
            )
            dF = Symbolics.build_function(D, x; expression = Val(false))
            for t in points
                if abs(t) >= 700
                    ref = setprecision(BigFloat, 256) do
                        tb = BigFloat(t)
                        tb / expm1(tb)
                    end
                    @test dF(t) > 0
                    @test dF(t) ≈ Float64(ref) rtol = 1.0e-12
                else
                    @test dF(t) ≈ reference(t) rtol = 1.0e-12
                end
            end
        end
    end

    @testset "Direct PolyLog.reli differentiation" begin
        h = 1.0e-6
        for n in (-1, 0, 1, 2, 3, 4)
            D = Symbolics.derivative(PolyLog.reli(n, x), x)
            @test isequal(D, SymbolicIntegration.polylog_reli_derivative(1, n, x))
            dF = Symbolics.build_function(D, x; expression = Val(false))
            @test isfinite(dF(0.0))
            @test dF(0.0) == 1.0
            for t in (-1.5, -0.4, 0.4, 1.7)
                fd = (PolyLog.reli(n, t + h) - PolyLog.reli(n, t - h)) / (2h)
                @test dF(t) ≈ fd rtol = 1.0e-6 atol = 1.0e-7
            end
        end

        D_chain = Symbolics.derivative(PolyLog.reli(3, 2x + 1), x)
        @test isequal(D_chain, 2 * SymbolicIntegration.polylog_reli_derivative(1, 3, 2x + 1))
        dF_chain = Symbolics.build_function(D_chain, x; expression = Val(false))
        for t in (-0.2, 0.3)
            fd = (PolyLog.reli(3, 2 * (t + h) + 1) - PolyLog.reli(3, 2 * (t - h) + 1)) / (2h)
            @test dF_chain(t) ≈ fd rtol = 1.0e-6
        end

        D2 = Symbolics.derivative(Symbolics.derivative(PolyLog.reli(3, x), x), x)
        @test isequal(D2, SymbolicIntegration.polylog_reli_derivative(2, 3, x))
        @test !has_differential(D2)
        d2F = Symbolics.build_function(D2, x; expression = Val(false))
        @test d2F(0.0) == 0.25
        d2F_reli2 = Symbolics.build_function(
            Symbolics.derivative(Symbolics.derivative(PolyLog.reli(2, x), x), x), x;
            expression = Val(false),
        )
        @test d2F_reli2(0.0) == 0.5
        h2 = 1.0e-4
        for t in (0.4, 1.7)
            fd2 = (PolyLog.reli(3, t + h2) - 2 * PolyLog.reli(3, t) + PolyLog.reli(3, t - h2)) / h2^2
            @test d2F(t) ≈ fd2 rtol = 1.0e-5
        end

        D_sym = Symbolics.derivative(PolyLog.reli(k, x), x)
        @test isequal(D_sym, SymbolicIntegration.polylog_reli_derivative(1, k, x))
        dF_sym = Symbolics.build_function(D_sym, k, x; expression = Val(false))
        for (n, t) in ((3, 0.4), (2, 1.7))
            @test dF_sym(n, t) ≈ PolyLog.reli(n - 1, t) / t rtol = 1.0e-12
        end
        @test dF_sym(2, 0.0) == 1.0
        @test dF_sym(Int(0), -0.8) ≈ 0.3086419753086419 rtol = 1.0e-12
        @test dF_sym(UInt(0), -0.8) ≈ 0.3086419753086419 rtol = 1.0e-12
        @test dF_sym(UInt(0), -0.8) == dF_sym(Int(0), -0.8)

        for n0 in (Int(0), UInt(0))
            dF0 = Symbolics.build_function(
                Symbolics.derivative(PolyLog.reli(n0, x), x), x; expression = Val(false)
            )
            @test dF0(-0.8) ≈ 0.3086419753086419 rtol = 1.0e-12
            @test dF0(0.0) == 1.0
        end
        @test SymbolicIntegration.polylog_reli_derivative(1, UInt(0), -0.8) ≈
            0.3086419753086419 rtol = 1.0e-12

        F_atanh = integrate(atanh(x) / x, x, method)
        dF_atanh = Symbolics.build_function(
            Symbolics.derivative(F_atanh, x), x; expression = Val(false)
        )
        @test isfinite(dF_atanh(0.0))
        @test dF_atanh(0.0) == 1.0
        for t in (-1.0e-17, 1.0e-17, -1.0e-8, 1.0e-8, -0.5, 0.5)
            @test dF_atanh(t) ≈ atanh(t) / t rtol = 1.0e-12
        end

        for t in (-1.0e-8, 1.0e-8, -1.0e-12, 1.0e-12, 0.4)
            ref = reli_series_derivative_reference(2, 2, t)
            @test d2F_reli2(t) ≈ Float64(ref) rtol = 1.0e-12
        end
        @test typeof(dF_sym(2, 0)) === typeof(dF_sym(2, -1))
        @test SymbolicIntegration.polylog_reli_derivative(21, 2, 0.0) ≈
            Float64(factorial(big(21))) / 21.0^2 rtol = 1.0e-12
        @test SymbolicIntegration.polylog_reli_derivative(1, UInt(0), 1.0e-8) ≈
            inv((1 - 1.0e-8)^2) rtol = 1.0e-12
        @test SymbolicIntegration.polylog_reli_derivative(2, -1, 1.0e-8) ≈
            Float64(reli_series_derivative_reference(2, -1, 1.0e-8)) rtol = 1.0e-12

        @test isequal(Symbolics.derivative(PolyLog.reli(2, a), x), 0)

        D_order = Symbolics.derivative(PolyLog.reli(x, a), x)
        @test has_differential(D_order)
        @test_throws Symbolics.DerivativeNotDefinedError Symbolics.expand_derivatives(
            Differential(x)(PolyLog.reli(x, a)); throw_no_derivative = true
        )
    end
end

@testset "Removable exponential quotient derivatives" begin
    @variables x a k
    method = RuleBasedMethod()
    h = 1.0e-5

    @testset "weighted=$weighted" for weighted in (false, true)
        F = integrate((weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a), x, method)
        D = Symbolics.derivative(F, x)
        D2 = Symbolics.derivative(D, x)
        D3 = Symbolics.derivative(D2, x)
        @test has_euler(F)
        @test !has_differential(D)
        @test !has_differential(D2)
        @test !has_differential(D3)
        dF, d2F, d3F = (
            Symbolics.build_function(e, x, a, k; expression = Val(false)) for e in (D, D2, D3)
        )
        for rate in (2, -2, UInt(2), 3 // 7, 2.5f0)
            r = Float64(rate)
            integrand(t) = t / (3 * expm1(r * t)) * (weighted ? exp(r * t) : 1)
            @test dF(0.0, 3, rate) ≈ inv(3r) rtol = 4eps()
            for t in (-0.6, 0.7)
                @test dF(t, 3, rate) ≈ integrand(t) rtol = 1.0e-12
                @test d2F(t, 3, rate) ≈ (integrand(t + h) - integrand(t - h)) / (2h) rtol = 1.0e-8
            end
            @test d2F(0.0, 3, rate) ≈ (weighted ? 1 : -1) / 6
            @test d3F(0.0, 3, rate) ≈ r / 18
            for t in (0.0, 1.0e-17, -1.0e-17, 1.0e-9, -1.0e-9, 1.0e-8, -1.0e-8)
                ref2, ref3 = setprecision(BigFloat, 256) do
                    euler_derivative_reference(2, t, 3, rate, weighted),
                        euler_derivative_reference(3, t, 3, rate, weighted)
                end
                @test isfinite(d2F(t, 3, rate))
                @test isfinite(d3F(t, 3, rate))
                @test d2F(t, 3, rate) ≈ Float64(ref2) rtol = 1.0e-12 atol = 1.0e-14
                @test d3F(t, 3, rate) ≈ Float64(ref3) rtol = 1.0e-12 atol = 1.0e-14
            end
        end
    end

    @testset "scaled decaying first derivative" begin
        for (weighted, t) in ((false, 1.0), (true, -1.0))
            integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
            D = Symbolics.derivative(integrate(integrand, x, method), x)
            dF = Symbolics.build_function(D, x, a, k; expression = Val(false))
            ref = setprecision(BigFloat, 256) do
                tb, ab, rb = BigFloat(t), BigFloat(1.0e-20), BigFloat(750)
                v = tb / (ab * expm1(rb * tb))
                weighted ? v * exp(rb * tb) : v
            end
            val = dF(t, 1.0e-20, 750)
            @test val > 0
            @test isfinite(log(val))
            @test val ≈ Float64(ref) rtol = 1.0e-12
        end
    end

    @testset "series cutoff weighted=$weighted" for weighted in (false, true)
        integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
        F = integrate(integrand, x, method)
        D2 = Symbolics.derivative(Symbolics.derivative(F, x), x)
        D3 = Symbolics.derivative(D2, x)
        d2F = Symbolics.build_function(D2, x, a, k; expression = Val(false))
        d3F = Symbolics.build_function(D3, x, a, k; expression = Val(false))
        # |k*x| = 1/2 uses the series; one float step outward uses the recurrence.
        for t in (0.25, nextfloat(0.25), -0.25, prevfloat(-0.25))
            ref2, ref3 = setprecision(BigFloat, 256) do
                euler_derivative_reference(2, t, 3, 2, weighted),
                    euler_derivative_reference(3, t, 3, 2, weighted)
            end
            @test d2F(t, 3, 2) ≈ Float64(ref2) rtol = 1.0e-12
            @test d3F(t, 3, 2) ≈ Float64(ref3) rtol = 1.0e-12
        end
    end

    @testset "weighted decaying second derivative" begin
        weighted_integrand = x * exp(k * x) / (a * exp(k * x) - a)
        plain_integrand = x / (a * exp(k * x) - a)
        d2w = Symbolics.build_function(
            Symbolics.derivative(Symbolics.derivative(integrate(weighted_integrand, x, method), x), x),
            x, a, k; expression = Val(false),
        )
        d2u = Symbolics.build_function(
            Symbolics.derivative(Symbolics.derivative(integrate(plain_integrand, x, method), x), x),
            x, a, k; expression = Val(false),
        )
        ref = setprecision(BigFloat, 256) do
            euler_derivative_reference(2, -25.0, 3, 2, true)
        end
        val = d2w(-25.0, 3, 2)
        @test val > 0
        @test val ≈ Float64(ref) rtol = 1.0e-12
        @test val ≈ -d2u(25.0, 3, 2) rtol = 1.0e-12
    end

    @testset "scaled decaying second and third derivatives" begin
        for (weighted, t) in ((true, -1.0), (false, 1.0))
            integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
            F = integrate(integrand, x, method)
            D2 = Symbolics.derivative(Symbolics.derivative(F, x), x)
            d2F = Symbolics.build_function(D2, x, a, k; expression = Val(false))
            for rate in (700, 750, 760)
                ref = euler_exp_series_reference(2, t, 1.0e-20, rate, weighted)
                val = d2F(t, 1.0e-20, rate)
                @test weighted ? val > 0 : val < 0
                @test isfinite(log(abs(val)))
                @test val ≈ Float64(ref) rtol = 1.0e-12
            end
        end

        plain_integrand = x / (a * exp(k * x) - a)
        Fp = integrate(plain_integrand, x, method)
        D3p = Symbolics.derivative(Symbolics.derivative(Symbolics.derivative(Fp, x), x), x)
        d3p = Symbolics.build_function(D3p, x, a, k; expression = Val(false))
        ref3 = euler_exp_series_reference(3, -1.0, 1.0e-20, 760, false)
        val3 = d3p(-1.0, 1.0e-20, 760)
        @test val3 > 0
        @test isfinite(log(abs(val3)))
        @test val3 ≈ Float64(ref3) rtol = 1.0e-12
    end

    @testset "high-order cutoff and boundary continuity" begin
        F257 = integrate(x * exp(x) / (exp(x) - 1), x, method)
        D17 = F257
        for _ in 1:17
            D17 = Symbolics.derivative(D17, x)
        end
        @test !has_differential(D17)
        d17F = Symbolics.build_function(D17, x; expression = Val(false))
        for t in (-0.51, 0.51, -1.0, -1.01)
            ref17 = euler_exp_series_reference(17, t, 1, 1, true)
            @test d17F(t) ≈ Float64(ref17) rtol = 1.0e-12
        end

        @testset "cutoff at |k*x| = 1 weighted=$weighted" for weighted in (false, true)
            integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
            F = integrate(integrand, x, method)
            D2 = Symbolics.derivative(Symbolics.derivative(F, x), x)
            D3 = Symbolics.derivative(D2, x)
            d2F = Symbolics.build_function(D2, x, a, k; expression = Val(false))
            d3F = Symbolics.build_function(D3, x, a, k; expression = Val(false))
            for t in (0.5, nextfloat(0.5), -0.5, prevfloat(-0.5))
                ref2 = euler_exp_series_reference(2, t, 3, 2, weighted)
                ref3 = euler_exp_series_reference(3, t, 3, 2, weighted)
                @test d2F(t, 3, 2) ≈ Float64(ref2) rtol = 1.0e-12
                @test d3F(t, 3, 2) ≈ Float64(ref3) rtol = 1.0e-12
            end
        end
    end

    @testset "BigFloat fourth derivative" begin
        F_plain = integrate(x / (exp(x) - 1), x, method)
        D4 = F_plain
        for _ in 1:4
            D4 = Symbolics.derivative(D4, x)
        end
        d4F = Symbolics.build_function(D4, x; expression = Val(false))
        setprecision(BigFloat, 256) do
            for t in (0.75, 1.5, 10.0)
                ref4 = euler_exp_series_reference(4, t, 1, 1, false)
                val4 = d4F(BigFloat(t))
                @test isapprox(val4, BigFloat(ref4; precision = 256); rtol = BigFloat("1e-70"))
            end
        end
    end

    # The ratio 1e-50 is below the Float32 range.
    d, b = 1.0f-20, 1.0f30
    D = Symbolics.derivative(integrate(d * x / (b * exp(x) - b), x, method), x)
    dF = Symbolics.build_function(D, x; expression = Val(false))
    @test dF(0.5) ≈ Float64(d) / Float64(b) * 0.5 / expm1(0.5) rtol = 1.0e-12
end

@testset "ForwardDiff Euler series derivatives" begin
    using ForwardDiff
    @variables x a k
    @testset "first derivative at removable point weighted=$weighted" for weighted in (false, true)
        integrand = (weighted ? x * exp(x) : x) / (exp(x) - 1)
        F = integrate(integrand, x, RuleBasedMethod())
        dF = Symbolics.build_function(
            Symbolics.derivative(F, x), x; expression = Val(false),
        )
        dual0 = dF(ForwardDiff.Dual(0.0, 1.0))
        @test isfinite(ForwardDiff.value(dual0))
        @test isfinite(ForwardDiff.partials(dual0, 1))
        @test ForwardDiff.value(dual0) ≈ 1.0 rtol = 1.0e-12
        @test ForwardDiff.partials(dual0, 1) ≈ (weighted ? 0.5 : -0.5) rtol = 1.0e-12
        for t in (-0.2, 0.2, 0.7)
            dual = dF(ForwardDiff.Dual(t, 1.0))
            ref1 = euler_exp_series_reference(1, t, 1, 1, weighted)
            ref2 = euler_exp_series_reference(2, t, 1, 1, weighted)
            @test ForwardDiff.value(dual) ≈ Float64(ref1) rtol = 1.0e-12
            @test ForwardDiff.partials(dual, 1) ≈ Float64(ref2) rtol = 1.0e-12
        end
        nested0 = dF(ForwardDiff.Dual(ForwardDiff.Dual(0.0, 1.0), ForwardDiff.Dual(1.0, 0.0)))
        @test ForwardDiff.value(ForwardDiff.value(nested0)) ≈ 1.0 rtol = 1.0e-12
        @test ForwardDiff.partials(ForwardDiff.partials(nested0, 1), 1) ≈ 1 / 6 rtol = 1.0e-12
    end
    @testset "weighted=$weighted" for weighted in (false, true)
        integrand = (weighted ? x * exp(k * x) : x) / (a * exp(k * x) - a)
        F = integrate(integrand, x, RuleBasedMethod())
        d2F = Symbolics.build_function(
            Symbolics.derivative(Symbolics.derivative(F, x), x), x, a, k; expression = Val(false),
        )
        for t in (0.0, 0.2)
            ref2, ref3 = setprecision(BigFloat, 256) do
                euler_derivative_reference(2, t, 3, 2, weighted),
                    euler_derivative_reference(3, t, 3, 2, weighted)
            end
            dual = d2F(ForwardDiff.Dual(t, 1.0), 3, 2)
            @test ForwardDiff.value(dual) ≈ Float64(ref2) rtol = 1.0e-12
            @test ForwardDiff.partials(dual, 1) ≈ Float64(ref3) rtol = 1.0e-12
        end
    end
end

@testset "BigFloat precision isolation and multi-precision inputs" begin
    using ForwardDiff
    @variables x a k
    method = RuleBasedMethod()

    function euler_reference_prec(prim_order, t, a_val, rate, weighted, ref_prec = 768)
        return setprecision(BigFloat, ref_prec) do
            m = prim_order - 1
            tb = BigFloat(t; precision = ref_prec)
            ab = BigFloat(a_val; precision = ref_prec)
            rb = BigFloat(rate; precision = ref_prec)
            scale = inv(ab)
            u = weighted ? -rb * tb : rb * tb
            v = abs(u)
            s = zero(BigFloat)
            maxk = max(5000, ceil(Int, 1200 / Float64(v)))
            tol = eps(BigFloat)
            if m == 0
                for j in 1:maxk
                    term = v * exp(-j * v)
                    s += term
                    if j > 1 && j * v > 4 && abs(term) <= tol * max(abs(s), floatmin(BigFloat))
                        break
                    end
                end
                bp = u > 0 ? s : v + s
                return scale * bp / rb
            end
            for j in 1:maxk
                jb = BigFloat(j)
                term = jb^(m - 1) * (jb * v - m) * exp(-jb * v)
                s += term
                if j > 1 && j * v > m + 2 && abs(term) <= tol * max(abs(s), floatmin(BigFloat))
                    break
                end
            end
            isodd(m) && (s = -s)
            bp = if u > 0
                s
            elseif m == 1
                -one(BigFloat) - s
            else
                isodd(m) ? -s : s
            end
            weighted && isodd(m) && (bp = -bp)
            return scale * rb^(m - 1) * bp
        end
    end

    function relerr_768(val, ref)
        return setprecision(BigFloat, 768) do
            val_768 = BigFloat(val; precision = 768)
            ref_768 = BigFloat(ref; precision = 768)
            return Float64(abs(val_768 - ref_768) / abs(ref_768))
        end
    end

    start_prec = precision(BigFloat(1))
    warm = SymbolicIntegration.euler_bernoulli_derivative(16, 1.02)
    @test warm ≈ 5.223677752808022 rtol = 1.0e-12
    @test precision(BigFloat(1)) == start_prec

    if Threads.nthreads() >= 2
        started = Threads.Event()
        stop = Threads.Atomic{Bool}(false)
        seen = Set{Int}()
        t1 = Threads.@spawn begin
            wait(started)
            for _ in 1:5000
                SymbolicIntegration.euler_bernoulli_derivative(16, 1.02)
            end
            for p in (128, 512)
                SymbolicIntegration.euler_bernoulli_derivative(4, BigFloat("0.75"; precision = p))
                SymbolicIntegration.euler_bernoulli_derivative(4, BigFloat("1.5"; precision = p))
            end
            stop[] = true
        end
        t2 = Threads.@spawn begin
            push!(seen, precision(BigFloat(1)))
            notify(started)
            while !stop[]
                push!(seen, precision(BigFloat(1)))
            end
        end
        wait(t1)
        wait(t2)
        @test precision(BigFloat(1)) == start_prec
        @test seen == Set([start_prec])

        ref128 = euler_reference_prec(5, "1.5", 1, 1, false)
        ref512 = euler_reference_prec(5, "-1.5", 1, 1, false)
        r_a = Threads.@spawn SymbolicIntegration.euler_bernoulli_derivative(4, BigFloat("1.5"; precision = 128))
        r_b = Threads.@spawn SymbolicIntegration.euler_bernoulli_derivative(4, BigFloat("-1.5"; precision = 512))
        r_c = Threads.@spawn SymbolicIntegration.euler_bernoulli_derivative(16, 1.02)
        res_a, res_b, res_c = fetch(r_a), fetch(r_b), fetch(r_c)
        @test precision(res_a) == 128
        @test relerr_768(res_a, ref128) < 2.0^(-112)
        @test precision(res_b) == 512
        @test relerr_768(res_b, ref512) < 2.0^(-496)
        @test res_c ≈ 5.223677752808022 rtol = 1.0e-12
        @test precision(BigFloat(1)) == start_prec
    end

    F_plain = integrate(x / (exp(x) - 1), x, method)
    D4 = F_plain
    for _ in 1:4
        D4 = Symbolics.derivative(D4, x)
    end
    d4F = Symbolics.build_function(D4, x; expression = Val(false))

    for ambient in (256, 128)
        setprecision(BigFloat, ambient) do
            for p in (128, 256, 512)
                for ts in ("0.75", "1.5", "10.0")
                    val = d4F(BigFloat(ts; precision = p))
                    @test precision(val) == p
                    @test precision(BigFloat) == ambient
                    ref = euler_reference_prec(4, ts, 1, 1, false)
                    @test relerr_768(val, ref) < 2.0^(-(p - 16))
                end
                for ts in ("-1.5", "-0.75", "0.75", "1.5")
                    val = SymbolicIntegration.euler_bernoulli_derivative(4, BigFloat(ts; precision = p))
                    @test precision(val) == p
                    @test precision(BigFloat) == ambient
                    ref = euler_reference_prec(5, ts, 1, 1, false)
                    @test relerr_768(val, ref) < 2.0^(-(p - 16))
                end
            end
        end
    end

    for weighted in (false, true)
        x512 = BigFloat("0.25"; precision = 512)
        val0 = SymbolicIntegration.removable_euler_integrand(x512, 2, weighted, 1, 3)
        @test precision(val0) == 512
        @test precision(BigFloat) == start_prec
        ref0 = euler_reference_prec(1, "0.25", 3, 2, weighted)
        @test relerr_768(val0, ref0) < 2.0^(-496)

        val2 = SymbolicIntegration.removable_euler_integrand_derivative(2, x512, 2, weighted, 1, 3)
        @test precision(val2) == 512
        @test precision(BigFloat) == start_prec
        ref2 = euler_reference_prec(3, "0.25", 3, 2, weighted)
        @test relerr_768(val2, ref2) < 2.0^(-496)
    end

    D2 = Symbolics.derivative(Symbolics.derivative(F_plain, x), x)
    d2F = Symbolics.build_function(D2, x; expression = Val(false))
    dual_bf = d2F(ForwardDiff.Dual(BigFloat("0.2"; precision = 256), BigFloat("1.0"; precision = 256)))
    @test isfinite(ForwardDiff.value(dual_bf))
    @test isfinite(ForwardDiff.partials(dual_bf, 1))
    @test precision(BigFloat) == start_prec

    F_param = integrate(x / (a * exp(k * x) - a), x, method)
    d2F_param = Symbolics.build_function(
        Symbolics.derivative(Symbolics.derivative(F_param, x), x), x, a, k; expression = Val(false),
    )
    val760 = d2F_param(BigFloat(-1.0; precision = 256), BigFloat("1e-20"; precision = 256), 760)
    @test precision(val760) == 256
    @test precision(BigFloat) == start_prec
    ref760 = euler_reference_prec(2, "-1.0", "1e-20", 760, false)
    @test relerr_768(val760, ref760) < 2.0^(-240)
end
