@testset "Linear and linear-fractional radical corpus" begin
    @variables t
    # Sample points lie in the real domain of each integrand.
    cases = (
        ("Apostol 12", sin(sqrt(1 + t)) / sqrt(1 + t), (0.0, 0.5, 1.5, 3.0)),
        ("Apostol 78", exp(sqrt(t)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Apostol 95", atan(sqrt(t)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Apostol 96", atan(sqrt(t)) / (sqrt(t) * (1 + t)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Bondarenko 2", 1 / ((sqrt(1 + t) + sqrt(1 - t))^2), (-0.6, -0.2, 0.3, 0.7)),
        ("Hearn 191", sin(sqrt(t)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        (
            "Hearn 199",
            (sqrt(t) * sqrt(1 + t) + sqrt(t) * sqrt(2 + t) + sqrt(2 + t) * sqrt(1 + t)) /
                (2 * sqrt(t) * sqrt(2 + t) * sqrt(1 + t)),
            (0.25, 0.7, 1.3, 2.0, 4.0),
        ),
        ("Hearn 238", 1 / (-((-1 + t)^(1 // 2)) + t^(1 // 2)), (1.25, 1.7, 2.5, 4.0)),
        ("Hearn 248", (2 + t^4 + (1 / t)^4)^(1 // 2), (-2.0, -0.5, 0.5, 1.5, 2.0)),
        ("Moses 36", sqrt((1 + t) / (3 + 2t)), (-4.0, -0.5, 0.0, 1.0, 2.0)),
        ("Stewart 50", log(sqrt(t)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Stewart 57", log(t) * sqrt(t), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Stewart 76", (cos(sqrt(t))^2) / sqrt(t), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Stewart 238", sqrt((1 - t) / t), (0.2, 0.4, 0.6, 0.9)),
        ("Stewart 307", exp(t^(1 // 3)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Stewart 322", sqrt((1 + t) / (1 - t)), (-0.6, -0.2, 0.0, 0.4, 0.7)),
        ("Stewart 330", 1 / (sqrt(t) + sqrt(1 + t)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Stewart 332", atan(sqrt(t)) / sqrt(t), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Timofeev 205", sqrt((1 - t) / (1 + t)), (-0.6, -0.2, 0.0, 0.4, 0.7)),
        ("Timofeev 207", 1 / (((1 + t)^(1 // 3)) * ((-1 + t)^(2 // 3))), (1.25, 1.7, 2.5, 4.0)),
        (
            "Timofeev 208",
            (((1 + t)^(1 // 3)) * ((-1 + t)^(2 // 3))) / (t^2),
            (1.25, 1.7, 2.5, 4.0),
        ),
        (
            "Timofeev 424",
            (((2 + t^2) / (t^2))^(7 // 9)) / ((2 + t^2)^(3 // 2)),
            (-2.0, -0.7, 0.7, 1.5, 2.0),
        ),
        ("Timofeev 545", (log(t)^2) / (t^(5 // 2)), (0.25, 0.7, 1.3, 2.0, 4.0)),
        ("Welz 5", 1 / ((sqrt(1 + t) + 2 * sqrt(t))^2), (0.25, 0.7, 1.3, 2.0, 4.0)),
        (
            "Welz 8",
            1 / (sqrt(-1 + t) * ((sqrt(t) + sqrt(-1 + t))^2)),
            (1.25, 1.7, 2.5, 4.0),
        ),
        (
            "Welz 16",
            ((-1 + t)^(3 // 2) + (1 + t)^(3 // 2)) / (((-1 + t)^(3 // 2)) * ((1 + t)^(3 // 2))),
            (1.25, 1.7, 2.5, 4.0),
        ),
    )
    method = RischMethod(catch_errors = false)
    for (name, integrand, points) in cases
        @testset "$name" begin
            primitive = integrate(integrand, t, method)
            @test !SymbolicIntegration.contains_int(Symbolics.unwrap(primitive))
            derivative = Symbolics.derivative(primitive, t)
            residual = Symbolics.build_function(derivative - integrand, t; expression = Val(false))
            integrand_value = Symbolics.build_function(integrand, t; expression = Val(false))
            for point in points
                @test isfinite(integrand_value(point))
                @test abs(residual(point)) < 1.0e-9
            end
        end
    end
end
