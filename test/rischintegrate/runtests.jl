using Test
using Symbolics
using SymbolicIntegration
# not `using`: RischIntegrate also exports `integrate`
import RischIntegrate

@variables x a

# F′ = f at sample points inside the domain of both
function is_antiderivative(F, f; points = (1.3, 1.7, 2.9), parameters = Dict())
    residual = expand_derivatives(Differential(x)(F)) - f
    at(ex, p) = Symbolics.value(substitute(ex, merge(Dict(x => p), parameters); fold = Val(true)))
    return all(p -> abs(at(residual, p)) <= 1.0e-10 * max(1, abs(at(f, p))), points)
end

unevaluated(f) = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))

@testset "RischIntegrate extension" begin
    method = RischIntegrateMethod()
    strict = RischIntegrateMethod(catch_errors = false)

    @testset "Antiderivatives" begin
        for f in (
                x / sqrt(x^2 + 1), 1 / sqrt(x^2 + 1), exp(x) / x, 1 / log(x),
                exp(-x^2), 1 / (x * sqrt(x^2 + 1)), Num(2),
            )
            F = integrate(f, x, method)
            @test F isa Num
            @test is_antiderivative(F, f)
        end
        @test is_antiderivative(integrate(x * exp(a * x), x, method), x * exp(a * x); parameters = Dict(a => 0.7))
        @test is_antiderivative(integrate(x * exp(x), method), x * exp(x))
    end

    @testset "Beyond RischMethod" begin
        f = 1 / sqrt(x^2 + 1)
        @test isequal(integrate(f, x, RischMethod()), unevaluated(f))
        @test is_antiderivative(integrate(f, x, method), f)
    end

    @testset "Keywords are forwarded" begin
        f = 1 / (x^2 + a)
        F = integrate(f, x, method; signs = [a => :negative])
        @test is_antiderivative(F, f; parameters = Dict(a => -0.7))
        @test isequal(integrate(x * exp(x), x, method; timeout = 0), unevaluated(x * exp(x)))
        @test_throws RischIntegrate.TimedOut integrate(x * exp(x), x, strict; timeout = 0)
    end

    @testset "No antiderivative" begin
        f = exp(x^x)
        @test isequal(integrate(f, x, method), unevaluated(f))
        @test isequal(integrate(f, x, method), integrate(f, x, RischMethod()))
        @test_throws RischIntegrate.NotElementary integrate(f, x, strict)

        @test isequal(integrate(abs(x), x, method), unevaluated(abs(x)))
        @test_throws RischIntegrate.RischNotImplemented integrate(abs(x), x, strict)
    end

    @testset "Root sums have no Num form" begin
        f = 1 / (x^5 - x - 1)
        @test isequal(integrate(f, x, method), unevaluated(f))
        @test_throws "root sums" integrate(f, x, strict)
    end
end
