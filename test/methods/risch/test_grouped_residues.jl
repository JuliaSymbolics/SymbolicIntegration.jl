using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Grouped complex residues" begin
    @variables x
    # q(a) has simple poles at a ± im, so equal numerators group their residues.
    q(a) = (x - a)^2 + 1
    integrands = [
        "equal and opposite residues" =>
            2 / q(2) - 2 / q(1) - 4 / q(3) - 4 / q(4),
        "two magnitudes" => 4 / q(-3) - 2 / q(0) - 2 / q(4) - 4 / q(-2),
        "residues with real parts" =>
            (2x - 6) / q(1) + (2x - 6) / q(4) + (2x - 4) / q(2) + (2x + 2) / q(-2),
        "mixed signs of real parts" =>
            (2x - 8) / q(2) + (2x - 12) / q(4) + (2x - 4) / q(1) + (2x + 6) / q(-2),
        "repeated denominators" =>
            2 / q(2)^2 - 2 / q(1) - 4 / q(3) - 4 / q(4)^2 + 2 / q(2) - 4 / q(4),
        "cancelling terms" =>
            2 / q(2) - 2 / q(1) - 4 / q(3) - 4 / q(4) + 6 / q(5) - 6 / q(5),
        "with real poles" =>
            2 / q(2) - 2 / q(1) - 4 / q(3) - 4 / q(4) + 1 // 3 / (x - 10) - 2 / (x + 10)^2,
    ]
    points = [-12.5, -4.25, -2.0, -0.75, 0.0, 1.0, 1.5, 2.0, 3.0, 4.0, 5.5, 12.5]

    function check_primitive(f, points; finite = true)
        result = integrate(f, x, RischMethod(catch_errors = false))
        @test !occursin('∫', string(result))
        integrand = Symbolics.build_function(f, x; expression = Val(false))
        primitive = Symbolics.build_function(result, x; expression = Val(false))
        derivative = Symbolics.build_function(
            Symbolics.derivative(result, x), x; expression = Val(false)
        )
        for point in points
            @test isapprox(derivative(point), integrand(point); rtol = 1.0e-12, atol = 1.0e-12)
            finite && @test isfinite(primitive(point))
        end
    end

    @testset "$name" for (name, f) in integrands
        # The real-pole logarithms are written log(p), not log(abs(p)).
        check_primitive(f, big.(points); finite = name != "with real poles")
    end

    # Each substitution rationalizes the integrand back to f.
    @testset "$name of a linear radical" for (name, f) in integrands
        compose(t) = Symbolics.substitute(f, Dict(x => t))
        @testset "sqrt(x)" begin
            check_primitive(compose(sqrt(x)) / (2 * sqrt(x)), big.(filter(>(0), points)) .^ 2)
        end
        @testset "cbrt(1 - 2x)" begin
            t = cbrt(1 - 2x)
            check_primitive(-2 * compose(t) / (3 * t^2), (1 .- big.(filter(!iszero, points)) .^ 3) ./ 2)
        end
    end
end
