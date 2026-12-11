using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils: term

@testset "[Risch] Bare numeric constants" begin
    @variables x
    evaluate(expr, point) = Symbolics.value(substitute(expr, Dict(x => point); fold = Val(true)))

    @testset "Issue #201, catch_errors = $catch_errors" for catch_errors in (true, false)
        method = RischMethod(; catch_errors)
        @test isequal(integrate(Num(2), x, method), 2x)
        @test isequal(integrate(Num(0), x, method), 0)
        @test isequal(integrate(sin(x), x, method), -cos(x))
    end

    constants = (
        Int8(-100), Int16(300), Int32(-7), 2, 0, Int128(5), big(10)^30,
        Int8(3) // Int8(4), -1 // 3, big(2) // 3,
        Float16(1.5), -2.25f0, 2.5, 0.0, big"1.25", pi, true,
    )
    integrators = (
        "RischMethod(catch_errors = true)" => f -> integrate(f, x, RischMethod(catch_errors = true)),
        "RischMethod(catch_errors = false)" => f -> integrate(f, x, RischMethod(catch_errors = false)),
        "integrate(f, x)" => f -> integrate(f, x),
    )
    @testset "$label: $(repr(c))" for (label, integrator) in integrators, c in constants
        F = integrator(Num(c))
        for point in (Int8(100), -3)
            @test evaluate(F, point) == c * Int(point)
            @test evaluate(Symbolics.derivative(F, x), point) == c
        end
    end

    held = Num(term(*, Int8(8), Int8(8); type = Real))
    @testset "held Int8 product: $label" for (label, integrator) in integrators
        F = integrator(held)
        @test evaluate(F, Int8(3)) == 192
        @test evaluate(Symbolics.derivative(F, x), Int8(3)) == 64
    end

    rejected = (
        (; catch_error = false) => MethodError,
        (; useQQBar = "yes") => TypeError,
        (; catchNotImplementedError = 1) => TypeError,
        (; catchAlgorithmFailedError = 1) => TypeError,
    )
    @testset "rejected keywords: $kwargs, f = $f" for (kwargs, exception) in rejected,
            f in (Num(2), Num(0), sin(x))

        @test_throws exception integrate(f, x, RischMethod(); kwargs...)
    end
end

@testset "[Risch] Symbolic parameters use the existing fallback" begin
    # Issue #240 tracks integrating these expressions as coefficients of x.
    @variables x a
    @testset "$f" for f in (a, 2a, sin(a) + a^2)
        unevaluated = SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x))
        F = integrate(f, x, RischMethod(catch_errors = true))
        @test isequal(Symbolics.unwrap(F), unevaluated)
        @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
    end
end
