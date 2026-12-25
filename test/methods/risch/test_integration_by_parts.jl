@testset "Risch integration by parts" begin
    @variables x

    semicircle(t) = sqrt((1 - t) * (1 + t))
    angular_term(t) = (t^2 + 2) * semicircle(t) / 9
    interior = (-7 // 8, -1 // 4, 1 // 8, 1 // 2, 7 // 8)
    angular_edges(T) = (-one(T), nextfloat(-one(T)), prevfloat(one(T)), one(T))
    log_edges(T) = (nextfloat(zero(T)), floatmin(T), one(T), T(7), floatmax(T))
    evaluate(expr, point) = Symbolics.value(substitute(expr, Dict(x => point); fold = Val(true)))

    cases = (
        (x^2 * asin(x), t -> t^2 * asin(t), t -> t^3 * asin(t) / 3 + angular_term(t), interior, angular_edges),
        (x^2 * acos(x), t -> t^2 * acos(t), t -> t^3 * acos(t) / 3 - angular_term(t), interior, angular_edges),
        (
            x * asin(x) / sqrt(1 - x^2), t -> t * asin(t) / semicircle(t),
            t -> t - asin(t) * semicircle(t), interior, angular_edges,
        ),
        (
            x * acos(x) / (1 - x^2)^(1 // 2), t -> t * acos(t) / semicircle(t),
            t -> -t - acos(t) * semicircle(t), interior, angular_edges,
        ),
        (
            log(x) / sqrt(x), t -> log(t) / sqrt(t), t -> 2sqrt(t) * (log(t) - 2),
            (1 // 8, 1 // 2, 3 // 2, 4, 8), log_edges,
        ),
        (
            log(x) * x^(-1 // 2), t -> log(t) / sqrt(t), t -> 2sqrt(t) * (log(t) - 2),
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
                    # The angular primitives can vanish on their domain, where a relative bound is meaningless.
                    atol = edges === angular_edges ? 32eps(T) : zero(T)
                    for point in (T.(points)..., edges(T)...)
                        value = evaluate(result, point)
                        @test value isa Real && isfinite(value)
                        @test value ≈ primitive(point) rtol = 32eps(T) atol = atol
                    end
                    for point in T.(points)
                        slope = evaluate(derivative, point)
                        @test slope ≈ df(point) rtol = 32eps(T)
                    end
                end
            end
        end
    end

    @testset "Independent of the rule tables" begin
        supported = [first(case) for case in cases]
        expected = [integrate(f, x, RischMethod()) for f in supported]
        narrowed_rule = """
        file_rules = [
            (
                "1_1_2_2_2",
                :((~x) * ((~a) + (~!b) * (~x)^2)^(~p)) => :(
                    !contains_var((~a), (~b), (~p), (~x)) && !eq((~p), -1) && !eq((~p), -1 // 2) ?
                        ((~a) + (~b) * (~x)^2)^((~p) + 1) ⨸ (2 * (~b) * ((~p) + 1)) : nothing
                ),
            ),
        ]
        """
        changes = (
            "narrowed rule file" => () -> mktempdir() do dir
                path = joinpath(dir, "1.1.2.2 narrowed.jl")
                write(path, narrowed_rule)
                reload_rules(path; verbose = false)
            end,
            "empty rule tables" => () -> (empty!(SymbolicIntegration.RULES); empty!(SymbolicIntegration.IDENTIFIERS)),
        )
        @testset "$name" for (name, change) in changes
            try
                change()
                for (f, result) in zip(supported, expected)
                    @test isequal(integrate(f, x, RischMethod()), result)
                end
            finally
                reload_rules(verbose = false)
            end
        end
    end

    @testset "Increments near zero" begin
        increment(f, a, b) = (result = integrate(f, x, RischMethod()); evaluate(result, b) - evaluate(result, a))
        log_primitive(t) = 2sqrt(t) * (log(t) - 2)
        @test increment(x^2 * asin(x), 1.0e-4, 2.0e-4) > 0
        log_increment = Float64(log_primitive(big(4.0e-36)) - log_primitive(big(1.0e-36)))
        @test increment(log(x) / sqrt(x), 1.0e-36, 4.0e-36) ≈ log_increment rtol = 32eps()
    end

    @testset "Outside the supported products" begin
        for f in (asin(x)^2, asin(x) / x^2, sqrt(x) * asin(x))
            @test isequal(integrate(f, x, RischMethod()), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end
    end

    @testset "Radical times logarithm" begin
        for f in (sqrt(x) * log(x), sqrt(x) * log(1 + x)), point in (1 // 4, 1 // 2, 3, 9)
            result = integrate(f, x, RischMethod())
            @test !SymbolicIntegration.contains_int(result)
            h = 1.0e-5
            slope = (evaluate(result, point + h) - evaluate(result, point - h)) / 2h
            @test slope ≈ evaluate(f, point) rtol = 1.0e-6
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

    @testset "Derivative-factor integrands" begin
        @test isequal(integrate(x^5 / sqrt(1 - x^6), x, RischMethod()), (-1 // 3) * sqrt(1 - x^6))
        for f in (asin(x) * x^5 / sqrt(1 - x^6), log(x) * x^5 / sqrt(1 - x^6), acos(x) * x^2 / sqrt(1 - x^3))
            @test isequal(integrate(f, x, RischMethod()), SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))
            @test_throws SymbolicIntegration.NotImplementedError integrate(f, x, RischMethod(catch_errors = false))
        end
    end
end
