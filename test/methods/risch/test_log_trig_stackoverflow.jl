using Test
using SymbolicIntegration
using Symbolics
using AbstractAlgebra
import Nemo
import SymbolicIntegration as SI

# Regression test for the StackOverflowError on integrate(log(sin(x)), x)
# and integrate(log(cos(x)), x): PolyRischDE claimed q=0 solved D(q)=1,
# so LimitedIntegrate returned a bogus solution and
# IntegratePrimitivePolynomial recursed on the unchanged polynomial.
@testset "[Risch] log(sin(x)) / log(cos(x)) do not stack-overflow" begin
    @testset "PolyRischDE NoCancel2 branch" begin
        QQx, x = polynomial_ring(Nemo.QQ, :x)
        k = fraction_field(QQx)
        kt, t = polynomial_ring(k, :t)
        D = SI.ExtensionDerivation(kt, SI.BasicDerivation(k), 1 + t^2)

        # b=0, c=1, degree bound 0: q=x solves D(q)=1 in the base field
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

        # no solution must be reported as such, not as q=0 with ρ=1:
        # over QQ[t] with D=d/dt there is no q of degree <= 0 with D(q)=1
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
