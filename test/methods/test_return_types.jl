using SymbolicUtils

struct ReturnTypeKernel end
(::ReturnTypeKernel)(x) = x

@testset "Integration return types" begin
    @variables x
    fallback = x * atan(x)^2
    cases = (
        (fallback, () -> integrate(fallback, x)),
        (x, () -> integrate(x, x)),
        (x, () -> integrate(x)),
        (x, () -> integrate(x, x, RuleBasedMethod())),
        (x, () -> integrate(x, x, RischMethod(catch_errors = true))),
        (x, () -> integrate(x, x, RischMethod(catch_errors = false))),
        (fallback, () -> integrate(fallback, x, RischMethod(catch_errors = true))),
        (fallback, () -> integrate(fallback, x, RischMethod(catch_errors = false))),
    )
    for (integrand, solve) in cases
        result = solve()
        @test result isa Num
        @test applicable(integrate, result, x, RischMethod(catch_errors = false))
        if result isa Num
            antiderivative = Symbolics.build_function(result, x; expression = Val(false))
            original = Symbolics.build_function(integrand, x; expression = Val(false))
            for point in (0.3, 0.8, 1.5)
                h = 1.0e-6
                slope = (antiderivative(point + h) - antiderivative(point - h)) / (2h)
                @test isapprox(slope, original(point); rtol = 1.0e-5, atol = 1.0e-7)
            end
        end
    end

    for solve in (
            () -> integrate(log(sin(x)), x),
            () -> integrate(log(sin(x)), x, RuleBasedMethod()),
            () -> integrate(log(sin(x)), x, RischMethod(catch_errors = true)),
        )
        result = solve()
        @test result isa Num
        @test occursin('∫', string(result))
    end
    @variables y
    callable(arg) = Num(SymbolicUtils.term(ReturnTypeKernel(), Symbolics.unwrap(arg); type = Real))
    kernel = callable(y)
    result = integrate(kernel, x, RuleBasedMethod())
    @test result isa Num
    @test isequal(result, x * kernel)
    unevaluated = integrate(callable(x), x, RuleBasedMethod())
    @test unevaluated isa Num
    @test occursin('∫', string(unevaluated))
    @variables a::Number b::Real
    for (coefficient, solve) in (
            (Num(a), f -> integrate(f, x)),
            (Num(a), f -> integrate(f, x, RuleBasedMethod())),
            (Num(b), f -> integrate(f, x)),
        )
        result = solve(coefficient)
        @test result isa Num
        @test isequal(Symbolics.unwrap(result), Symbolics.unwrap(x * coefficient))
        @test isequal(integrate(result, x, RuleBasedMethod()), coefficient * x^2 / 2)
    end
    @test_throws SymbolicIntegration.NotImplementedError integrate(
        exp(sqrt(x)), x, RischMethod(catch_errors = false)
    )
    u = unevaluated_integral(fallback, x)
    @test u isa Num
    @test isequal(
        collect(SymbolicUtils.arguments(SymbolicUtils.unwrap(u))),
        SymbolicUtils.unwrap.([fallback, x])
    )
end
