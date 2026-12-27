@testset "Risch integration of transcendental radicals" begin
    @variables x

    function real_finite(v)
        v isa Complex && (abs(imag(v)) < 1.0e-10 ? (v = real(v)) : return nothing)
        v isa Real || return nothing
        isfinite(v) || return nothing
        return Float64(v)
    end

    function check_derivative(integrand, result, points)
        derivative = Symbolics.expand_derivatives(Differential(x)(result))
        matches = 0
        mismatches = Tuple{Float64, Float64, Float64}[]
        for point in points
            iv = try
                real_finite(Symbolics.value(substitute(integrand, Dict(x => point); fold = Val(true))))
            catch
                nothing
            end
            dv = try
                real_finite(Symbolics.value(substitute(derivative, Dict(x => point); fold = Val(true))))
            catch
                nothing
            end
            (iv === nothing || dv === nothing) && continue
            if isapprox(iv, dv; rtol = 1.0e-6, atol = 1.0e-6)
                matches += 1
            else
                push!(mismatches, (point, iv, dv))
            end
        end
        return matches, mismatches
    end

    @testset "Fractional powers of shifted cosines" begin
        for k in (1, 2), s in (-1, 1)
            integrand = (1 + s * cos(k * x))^(2 // 3)
            @testset "$integrand" begin
                @test_throws SymbolicIntegration.NotImplementedError integrate(
                    integrand, x, RischMethod(catch_errors = false)
                )
                for result in (integrate(integrand, x), integrate(integrand, x, RischMethod(catch_errors = true)))
                    @test SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                end
            end
        end
    end

    @testset "Float-scaled shifted cosine is not fitted numerically" begin
        integrand = sqrt(1 + cos(0.1 * x))
        @test_throws SymbolicIntegration.NotImplementedError integrate(
            integrand, x, RischMethod(catch_errors = false)
        )
        for result in (integrate(integrand, x), integrate(integrand, x, RischMethod(catch_errors = true)))
            @test SymbolicIntegration.contains_int(Symbolics.unwrap(result))
        end
    end

    default_points = (
        -3.0, -2.5, -2.2, -2.0, -1.3, -0.7, -0.3, -0.15, 0.15, 0.3, 0.4, 0.6,
        0.8, 1.1, 1.4, 1.7, 2.2, 2.8, 3.5, 4.2, 5.0,
    )
    cases = (
        ("Apostol 11", sin(x) / sqrt(cos(x)^3), default_points),
        ("Bondarenko 19", sqrt(1 + exp(-x)) / (exp(x) - exp(-x)), default_points),
        ("Bondarenko 20", sqrt(1 + exp(-x)) / sinh(x), default_points),
        ("Bondarenko 23", sqrt(1 + tanh(4x)), default_points),
        (
            "Bronstein 10",
            (3 * ((exp(x) + x)^(1 // 3)) + 5 * (x^2) + exp(x) * (3x + 2 * (x^2))) /
                (((exp(x) + x)^(1 // 3)) * x),
            default_points,
        ),
        ("Bronstein 11", (1 + 1 / x) / ((log(x) + x)^(3 // 2)) + 1 / x, default_points),
        ("Charlwood 6", tan(x) / sqrt(1 + sec(x)^3), default_points),
        ("Charlwood 7", sqrt(2 + 2tan(x) + tan(x)^2), default_points),
        ("Charlwood 37", log(sin(x)) * sqrt(1 + sin(x)), default_points),
        ("Charlwood 38", sec(x) / sqrt(-1 + sec(x)^4), default_points),
        ("Charlwood 39", tan(x) / sqrt(1 + tan(x)^4), default_points),
        ("Hearn 234", (1 + sin(x))^(1 // 2), default_points),
        ("Hearn 235", (1 - sin(x))^(1 // 2), default_points),
        ("Hearn 236", (1 + cos(x))^(1 // 2), default_points),
        ("Hearn 237", (1 - cos(x))^(1 // 2), default_points),
        ("Stewart 74", (sin(x)^3) * sqrt(cos(x)), default_points),
        ("Stewart 75", (cos(x)^3) * sqrt(sin(x)), default_points),
        ("Stewart 241", 1 / sqrt(1 + exp(x)), default_points),
        ("Stewart 242", sqrt(1 - exp(x)), default_points),
        ("Stewart 269", sqrt(1 + log(x)) / (log(x) * x), default_points),
        ("Stewart 348", (cos(x) * sin(x)) / sqrt(1 + sin(x)), default_points),
        ("Stewart 359", sqrt(2 + 3cos(x)) * tan(x), default_points),
        ("Stewart 366", sqrt(-1 + exp(2x)), default_points),
        ("Timofeev 62", exp(x / 2) / sqrt(-1 + exp(x)), default_points),
        ("Timofeev 332", (sec(x)^(3 // 2)) * (tan(x)^5), default_points),
        ("Timofeev 333", (sec(x)^4) * (tan(x)^(3 // 2)), default_points),
        ("Timofeev 358", sqrt(1 + sin(2x)), default_points),
        ("Timofeev 359", sqrt(1 - sin(2x)), default_points),
        ("Timofeev 360", 1 / sqrt(1 + cos(2x)), default_points),
        ("Timofeev 361", 1 / sqrt(1 - cos(2x)), default_points),
        ("Timofeev 362", 1 / ((1 - cos(3x))^(3 // 2)), default_points),
        ("Timofeev 363", (1 - sin((2 // 3) * x))^(5 // 2), default_points),
        (
            "Timofeev 364",
            (cos(x) * (2 * ((1 + 2sin(x))^(1 // 4)) - (cos(x)^2))) / ((1 + 2sin(x))^(3 // 2)),
            default_points,
        ),
        ("Timofeev 365", sqrt(tan(x)), default_points),
        ("Timofeev 366", 1 / ((4 + 3tan(2x))^(3 // 2)), default_points),
        (
            "Timofeev 367",
            (-sqrt(4 - 3tan(x)) + 3tan(x)) / ((cos(x)^2) * ((4 - 3tan(x))^(3 // 2))),
            default_points,
        ),
        ("Timofeev 368", tan(x) / ((-1 + sqrt(tan(x)))^2), default_points),
        ("Timofeev 369", sin(x) / sqrt(sin(2x)), default_points),
        ("Timofeev 370", cos(x) / sqrt(sin(2x)), default_points),
        ("Timofeev 371", sin(x) * sqrt(sin(2x)), default_points),
        ("Timofeev 372", (cos(x) - sin(x)) * sqrt(sin(2x)), default_points),
        ("Timofeev 373", (sin(x)^7) / (sin(2x)^(7 // 2)), default_points),
        ("Timofeev 374", (cos(x)^7) / (sin(2x)^(7 // 2)), default_points),
        ("Timofeev 375", (sin(2x)^(3 // 2)) / (sin(x)^5), default_points),
        ("Timofeev 376", 1 / ((cos(x)^3) * sqrt(sin(2x))), default_points),
        ("Timofeev 377", 1 / (sin(x) * (sin(2x)^(3 // 2))), default_points),
        ("Timofeev 378", ((sin(x)^2) / (cos(x)^14))^(1 // 3), default_points),
        ("Timofeev 379", 1 / ((cos(x)^(11 // 4)) * (sin(x)^(13 // 4))), default_points),
        ("Timofeev 380", cos(x) * ((5 * (cos(x)^2) + sin(x)^2)^(5 // 2)), default_points),
        ("Timofeev 382", sin(x) / ((5 * (cos(x)^2) - 2 * (sin(x)^2))^(7 // 2)), default_points),
        ("Timofeev 383", (cos(x) * cos(2x)) / ((2 - 5 * (sin(x)^2))^(3 // 2)), default_points),
        ("Timofeev 384", sin(5x) / ((5 * (cos(x)^2) + 9 * (sin(x)^2))^(5 // 2)), default_points),
        ("Timofeev 386", sin(4x) * ((2 - 3 * (sin(x)^2))^(3 // 5)), default_points),
        ("Timofeev 387", cos(x) * sqrt(cos(2x)), default_points),
        ("Timofeev 388", (cos(2x)^(3 // 2)) * sin(x), default_points),
        ("Timofeev 389", sin(x) / (cos(2x)^(5 // 2)), default_points),
        ("Timofeev 390", (cos(2x)^(3 // 2)) / (cos(x)^3), default_points),
        ("Timofeev 393", (-3 + cos(2x)) / ((cos(x)^4) * sqrt(4 - (cot(x)^2))), default_points),
        (
            "Timofeev 394",
            ((3 + sin(x)^2) * (tan(x)^3)) / ((-2 + cos(x)^2) * ((5 - 4 * (sec(x)^2))^(3 // 2))),
            default_points,
        ),
        (
            "Timofeev 395",
            (sec(x)^2 - 3sqrt(4 * (sec(x)^2) + 5 * (tan(x)^2)) * tan(x)) /
                (((4 * (sec(x)^2) + 5 * (tan(x)^2))^(3 // 2)) * (sin(x)^2)),
            default_points,
        ),
        ("Timofeev 396", tan(x) * ((1 + 5 * (tan(x)^2))^(5 // 2)), default_points),
        ("Timofeev 397", tan(x) / ((1 + 5 * (tan(x)^2))^(5 // 2)), default_points),
        ("Timofeev 399", tan(x) * ((1 - 7 * (tan(x)^2))^(2 // 3)), default_points),
        (
            "Timofeev 402",
            (-cos(2x) + 2 * (tan(x)^2)) / ((cos(x)^2) * (tan(2x)^(3 // 2)) * (tan(x)^(3 // 2))),
            default_points,
        ),
        ("Timofeev 404", (cot(x) * (sin(x)^9)) / ((2 - 5 * (sin(x)^3))^(4 // 3)), default_points),
        (
            "Timofeev 405",
            ((1 + (1 - 8 * (tan(x)^2))^(1 // 3)) * tan(x)) /
                ((cos(x)^2) * ((1 - 8 * (tan(x)^2))^(2 // 3))),
            default_points,
        ),
        ("Timofeev 406", (cos(2x)^(2 // 3)) * (cos(x)^4) * tan(x), default_points),
        ("Timofeev 407", ((sin(x)^6) * tan(x)) / (cos(2x)^(3 // 4)), default_points),
        ("Timofeev 408", sqrt(cot(2x) / cot(x)), default_points),
        ("Timofeev 473", (1 - 2exp(x / 3))^(1 // 4), (-3.0, -2.5, -2.2)),
        (
            "Timofeev 477",
            exp((3 // 4) * x) / ((-2 + exp((3 // 4) * x)) * sqrt(-2 + exp((3 // 4) * x) + exp((3 // 2) * x))),
            default_points,
        ),
        ("Timofeev 478", exp(2x) / ((3 - exp(x / 2))^(3 // 4)), default_points),
        ("Timofeev 486", (cos(x / 2) + sin(x / 2)) / (exp(x)^(1 // 3)), default_points),
        ("Timofeev 490", (cos(x / 3)^3) / sqrt(exp(x)), default_points),
        ("Timofeev 520", (sech(x)^(3 // 4)) * (tanh(x)^5), default_points),
        ("Timofeev 529", sinh(x) / ((-9 + 4 * (cosh(x)^2))^(5 // 2)), default_points),
        ("Timofeev 530", (sinh(2x) * (sinh(x)^2)) / ((1 - (sinh(x)^2))^(3 // 2)), default_points),
        ("Timofeev 531", cosh(x) / sqrt(cosh(2x)), default_points),
        ("square root of an exponential", sqrt(exp(x)), (0.0, 0.5, 1.5)),
        ("fractional power of an exponential", exp(x)^(1 // 2), (0.0, 0.5, 1.5)),
    )

    for catch_errors in (false, true)
        method = RischMethod(; catch_errors)
        @testset "catch_errors=$catch_errors" begin
            for (name, integrand, points) in cases
                @testset "$name" begin
                    result = integrate(integrand, x, method)
                    @test !SymbolicIntegration.contains_int(Symbolics.unwrap(result))
                    matches, mismatches = check_derivative(integrand, result, points)
                    @test matches >= 2
                    @test isempty(mismatches)
                end
            end
        end
    end
end
