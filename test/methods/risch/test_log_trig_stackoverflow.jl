using Test
using SymbolicIntegration
using Symbolics
using AbstractAlgebra
import Nemo
import SymbolicIntegration as SI

@testset "[Risch] log(sin(x)) / log(cos(x)) do not stack-overflow" begin
    @testset "PolyRischDE NoCancel2 branch" begin
        QQx, x = polynomial_ring(Nemo.QQ, :x)
        k = fraction_field(QQx)
        kt, t = polynomial_ring(k, :t)
        D = SI.ExtensionDerivation(kt, SI.BasicDerivation(k), 1 + t^2)

        q, ρ = SI.PolyRischDE(zero(kt), one(kt), D, 0)
        @test ρ == 1
        @test iszero(D(q) - one(kt))

        # a partial solution in t must be kept when the remainder is
        # solved in the base field: D(t+x)=t^2+2 and D(t+x)+(t+x)=t^2+t+x+2
        for b in (zero(kt), one(kt))
            c = D(t + x) + b * (t + x)
            q, ρ = SI.PolyRischDE(b, c, D, 1)
            @test ρ == 1
            @test iszero(D(q) + b * q - c)
        end

        c = 2t^3 + 2t + 1
        q, ρ = SI.PolyRischDE(zero(kt), c, D, 2)
        @test ρ == 1
        @test degree(q) <= 2
        @test iszero(D(q) - c)

        w = (1 + t^2) // (t + 2)
        v, coefficient, ρ = SI.LimitedIntegrate(c // one(kt), w, D)
        @test ρ == 1
        @test D(v) + coefficient * w == c

        # Degree-zero polynomials over QQ have zero derivative.
        QQtt, tt = polynomial_ring(Nemo.QQ, :tt)
        Dd = SI.BasicDerivation(QQtt)
        q, ρ = SI.PolyRischDE(zero(QQtt), one(QQtt), Dd, 0)
        @test ρ == 0
    end

    @testset "integrate returns an unevaluated integral" begin
        @variables x
        for integrand in (log(sin(x)), log(cos(x)))
            r = integrate(integrand, x, RischMethod())
            @test occursin('∫', string(r))
            r = integrate(integrand, x)
            @test occursin('∫', string(r))
        end
    end
end
