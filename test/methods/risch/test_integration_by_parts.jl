@testset "Risch integration by parts" begin
    @variables x

    semicircle(t) = sqrt((1 - t) * (1 + t))
    angular_term(t) = (t^2 + 2) * semicircle(t) / 9
    interior = (-7 // 8, -1 // 4, 1 // 8, 1 // 2, 7 // 8)
    angular_edges(T) = (-one(T), nextfloat(-one(T)), prevfloat(one(T)), one(T))
    log_edges(T) = (nextfloat(zero(T)), floatmin(T), one(T), T(7), floatmax(T))

    cases = (
        (x^2 * asin(x), t -> t^2 * asin(t), t -> 2 + t^3 * asin(t) / 3 + angular_term(t), interior, angular_edges),
        (x^2 * acos(x), t -> t^2 * acos(t), t -> 2 + t^3 * acos(t) / 3 - angular_term(t), interior, angular_edges),
        (
            x * asin(x) / sqrt(1 - x^2), t -> t * asin(t) / semicircle(t),
            t -> 2 + t - asin(t) * semicircle(t), interior, angular_edges,
        ),
        (
            x * acos(x) / (1 - x^2)^(1 // 2), t -> t * acos(t) / semicircle(t),
            t -> 2 - t - acos(t) * semicircle(t), interior, angular_edges,
        ),
        (
            log(x) / sqrt(x), t -> log(t) / sqrt(t), t -> 8 + 2sqrt(t) * (log(t) - 2),
            (1 // 8, 1 // 2, 3 // 2, 4, 8), log_edges,
        ),
        (
            log(x) * x^(-1 // 2), t -> log(t) / sqrt(t), t -> 8 + 2sqrt(t) * (log(t) - 2),
            (1 // 8, 1 // 2, 3 // 2, 4, 8), log_edges,
        ),
    )
    for catch_errors in (true, false), (f, df, primitive, points, edges) in cases
        @testset "$f with catch_errors=$catch_errors" begin
            result = try
                integrate(f, x, RischMethod(; catch_errors))
            catch e
                e isa SymbolicIntegration.NotImplementedError || rethrow()
                e
            end
            solved = result isa Num && !SymbolicIntegration.contains_int(result)
            @test solved
            if solved
                derivative = simplify(Symbolics.expand_derivatives(Differential(x)(result)); expand = true)
                for T in (Float64, BigFloat)
                    for point in (T.(points)..., edges(T)...)
                        value = Symbolics.value(substitute(result, Dict(x => point); fold = Val(true)))
                        @test value isa Real && isfinite(value)
                        @test value ≈ primitive(point) rtol = 32eps(T)
                    end
                    for point in T.(points)
                        slope = Symbolics.value(substitute(derivative, Dict(x => point); fold = Val(true)))
                        @test slope ≈ df(point) rtol = 32eps(T)
                    end
                end
            end
        end
    end

    @testset "Outside the supported products" begin
        for f in (asin(x)^2, asin(x) / x^2, sqrt(x) * asin(x), sqrt(x) * atan(x), sqrt(x) * log(x), sqrt(x) * log(1 + x))
            @test isequal(integrate(f, x, RischMethod()), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end
    end

    @testset "Default fallback" begin
        f = x * asin(x) / sqrt(1 - x^2)
        for catch_errors in (true, false)
            result = try
                integrate(f, x; catchNotImplementedError = catch_errors, catchAlgorithmFailedError = catch_errors)
            catch e
                e isa SymbolicIntegration.NotImplementedError || rethrow()
                nothing
            end
            @test result !== nothing && !SymbolicIntegration.contains_int(result)
            @test result !== nothing && isequal(result, integrate(f, x, RischMethod(; catch_errors)))
        end
    end

    @testset "Existing integrations" begin
        for f in (x^2 * asin(x), x^2 * acos(x), x^2 * log(x), x^2 * atan(x), sqrt(x) * log(x), log(x) / sqrt(x))
            @test isequal(integrate(f, x), integrate(f, x, RuleBasedMethod()))
        end
        for catch_errors in (true, false)
            method = RischMethod(; catch_errors)
            @test isequal(integrate(x^2 * log(x), x, method), (1 // 3) * x^3 * log(x) - (1 // 9) * x^3)
            @test isequal(integrate(x^2 * atan(x), x, method), (1 // 3) * x^3 * atan(x) - (1 // 6) * x^2 + (1 // 6) * log(1 + x^2))
        end
    end
end
