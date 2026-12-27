using Test
using SymbolicIntegration
using Symbolics
using SymbolicUtils

# Trig integrals via Risch require `Complexify`, which constructs ℚ(i) as
# `Q[I]/(I²+1)`. Under current Nemo this used to throw `MethodError` on
# `ComplexExtensionDerivation` because Nemo specialises
# `residue_field(::QQPolyRing, ::QQPolyRingElem)` to return
# `AbsSimpleNumField` rather than the `AbstractAlgebra.ResField` the Risch
# tower expects. Routing through `generic_residue_field` (an `invoke`-bypass
# of that specialisation) plus relaxing the constructor's tower-shape
# invariant lets these integrate correctly.
#
# Antiderivatives come back in tangent-half-angle (Weierstrass) form, which
# is mathematically correct but Symbolics' simplifier can't reduce to a
# canonical sin/cos form, so we verify by sampling: differentiate the
# antiderivative, subtract the integrand, and check the residual is
# numerically zero at several points.
@testset "[Risch] Trig integrals via complex extension" begin
    @variables x

    cases = Any[
        sin(x),
        cos(x),
        sin(x)^2,
        sin(x) * cos(x),
        x * sin(x),
        1 / (1 + cos(x)),
    ]

    sample_points = [-1.31, -0.55, 0.13, 0.71, 1.41, 2.07]

    for integrand in cases
        @testset "$(integrand)" begin
            r = integrate(integrand, x, RischMethod())
            @test !occursin('∫', string(r))
            residual = Symbolics.derivative(r, x) - integrand
            f = Symbolics.build_function(residual, x; expression = Val(false))
            for v in sample_points
                @test isapprox(Float64(f(v)), 0.0; atol = 1.0e-10)
            end
        end
    end
end

@testset "[Risch] Inverse cotangent" begin
    @variables x
    for integrand in (acot(x), x * acot(x), acot(2x + 1))
        @testset "$integrand" begin
            result = integrate(integrand, x, RischMethod(catch_errors = false))
            residual = Symbolics.derivative(result, x) - integrand
            f = Symbolics.build_function(residual, x; expression = Val(false))
            for v in (-2.0, -0.75, -0.1, 0.1, 0.75, 2.0)
                @test isapprox(f(v), 0; atol = 1.0e-10)
            end
        end
    end
end

@testset "[Risch] Inverse cotangent of polynomial and rational functions" begin
    @variables x
    cases = (
        (1 + x^2, (-2.0, -1.0, 0.0, 1.0, 2.0)),
        ((2 + 3x^2) / (1 + x^2), (-2.0, -1.0, 0.0, 1.0, 2.0)),
        (x / (1 + x^2), (-2.0, -1.0, -0.25, 0.25, 1.0, 2.0)),
        ((x - 1) / (x + 1), (-2.0, -1.25, -0.75, 0.0, 0.75, 1.25, 2.0)),
    )

    numeric_roots = SymbolicUtils.Postwalk() do term
        if SymbolicUtils.iscall(term) && SymbolicUtils.operation(term) === SymbolicIntegration.Root
            return Float64(SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term))).value)
        end
        return term
    end

    for (argument, points) in cases, (mode, method) in (("default", ()), ("RischMethod()", (RischMethod(),)))
        @testset "acot($argument), $mode" begin
            result = integrate(acot(argument), x, method...)
            @test !SymbolicIntegration.contains_int(result)
            numeric = Symbolics.Num(numeric_roots(Symbolics.unwrap(result)))
            evaluate_primitive = Symbolics.build_function(numeric, x; expression = Val(false))
            slope = Symbolics.build_function(Symbolics.derivative(numeric, x), x; expression = Val(false))
            evaluate_argument = Symbolics.build_function(argument, x; expression = Val(false))
            for point in points
                value = evaluate_primitive(point)
                @test isreal(value) && isfinite(value)
                @test isapprox(slope(point), atan(inv(evaluate_argument(point))); atol = 1.0e-10)
            end
        end
    end
end

@testset "[Risch] Float64 half-angle primitives" begin
    @variables x
    cases = (
        (csc(x), t -> log(tan(t / 2))),
        (cos(x), sin),
        (inv(1 + cos(x)), t -> tan(t / 2)),
    )
    for (integrand, reference) in cases
        @testset "$integrand" begin
            primitive = integrate(integrand, x, RischMethod(catch_errors = false))
            at = Symbolics.build_function(primitive, x; expression = Val(false))
            points = [0.2, 0.3, 1.0, 2.0]
            values = map(at, points)
            @test eltype(values) === Float64
            for i in (1, 3)
                @test values[i + 1] - values[i] ≈ reference(points[i + 1]) - reference(points[i])
            end
        end
    end
end

@testset "[Risch] Jeffrey cosine quotients via ConstantPart" begin
    @variables x
    cases = (
        (-1 + 4cos(x) + 5cos(x)^2) / (-1 - 4cos(x) - 3cos(x)^2 + 4cos(x)^3),
        (-5 + 2cos(x) + 7cos(x)^2) / (-1 + 2cos(x) - 9cos(x)^2 + 4cos(x)^3),
    )
    for integrand in cases
        result = integrate(integrand, x, RischMethod(catch_errors = false))
        @test !SymbolicIntegration.contains_int(result)
        residual = Symbolics.derivative(result, x) - integrand
        evaluate = Symbolics.build_function(residual, x; expression = Val(false))
        for point in (-0.5, 0.3, 0.7, 1.2, 2.0)
            @test isapprox(evaluate(point), 0.0; atol = 1.0e-10)
        end
    end
end
