using Test
using SymbolicIntegration
using Symbolics
import SymbolicUtils

@testset "[Risch] log(exp(u)) and exp(c*log(u))" begin
    @variables x
    collapse(e) = SymbolicIntegration.collapse_log_exp(Symbolics.unwrap(e))
    @test isequal(collapse(log(exp(cos(x)))), Symbolics.unwrap(cos(x)))
    @test isequal(collapse(exp(log(x + 1))), Symbolics.unwrap(x + 1))
    @test isequal(collapse(exp(-log(x))), Symbolics.unwrap(x^-1))
    @test collapse(exp(x)) === nothing
    @test collapse(exp(x * log(x))) === nothing
    @test collapse(log(x)) === nothing
    @test collapse(sin(x)) === nothing
    @test SymbolicIntegration.has_complex_constant(SymbolicUtils.Const{SymbolicUtils.SymReal}(1 + 2im))
    @test !SymbolicIntegration.has_complex_constant(Symbolics.unwrap(2x + 1))

    points = (0.31, 0.67, 1.13, 1.71, 2.29)
    cases = (
        log(exp(cos(x))),
        exp(2x) * log(exp(x)),
        x * log(exp(x)),
        log(exp(x^2 + 1)) / x,
        exp(3 * log(x) / 2) / x,
        exp(log(x)) * exp(x),
        exp(-2 * log(x)) * log(x),
    )
    @testset "$f" for f in cases
        F = integrate(f, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        integrand = build_function(f, x; expression = Val(false))
        slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
        for p in points
            @test isapprox(slope(p), integrand(p); rtol = 1.0e-10, atol = 1.0e-12)
        end
    end
end

@testset "[Risch] branch-preserving log/exp collapse" begin
    @variables x
    for coefficient in (4, 4.0, 2)
        radicand = coefficient * x^2
        radical = exp((1 // 2) * log(radicand))
        collapsed = SymbolicIntegration.collapse_log_exp(Symbolics.unwrap(radical))
        @test isequal(
            collapsed, SymbolicUtils.term(^, Symbolics.unwrap(radicand), 1 // 2)
        )

        integrand = radical * atan(x, 1)
        for methods in ((RischMethod(),), ())
            F = integrate(integrand, x, methods...)
            if !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
                slope = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
                for p in (big"-0.5", big"0.5")
                    expected = sqrt(BigFloat(coefficient)) * abs(p) * atan(p, one(p))
                    @test isapprox(slope(p), expected; rtol = big"1e-40")
                end
            end
        end
    end

    for (integrand, slope) in (
            (exp((1 // 2) * log(4 * (1 + x))), p -> sqrt(4 * (1 + p))),
            (exp((2 // 1) * log(x)), p -> p^2),
        )
        F = integrate(integrand, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(Symbolics.unwrap(F))
        derivative = build_function(Symbolics.derivative(F, x), x; expression = Val(false))
        @test derivative(0.5) ≈ slope(0.5)
    end
end

@testset "[Risch] log/exp collapse to constants" begin
    @variables x
    for catch_errors in (true, false)
        method = RischMethod(; catch_errors)
        @test isequal(integrate(exp(log(x)) / x, x, method), x)
        @test isequal(integrate(log(exp(x)) - x, x, method), Symbolics.Num(0))
    end
end
