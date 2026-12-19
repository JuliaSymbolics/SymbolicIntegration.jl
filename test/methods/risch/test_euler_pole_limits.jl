import Nemo

@testset "[Risch] Poles of a rational function in the Euler parameter" begin
    _, t = Nemo.polynomial_ring(Nemo.QQ, :t)
    unstable(f, in_range, d = nothing) = SymbolicIntegration.has_unstable_pole(f, in_range, d)
    delta = 1 // 2^17

    @testset "Real poles in the range of the parameter" begin
        @test unstable(1 // (t - 1), >(0))
        @test !unstable(1 // (t + 1), >(0))
        @test unstable(1 // (t + 1), <=(0))
        @test unstable(1 // ((t - 1) * (t^2 + 1)), >(0))
        @test !unstable(1 // ((t + 1) * (t^2 + 1)), >(0))
    end

    @testset "Conjugate poles near the real axis" begin
        @test unstable(1 // ((t - 3)^2 + 1 // 10^14), >(0))
        @test !unstable(1 // ((t - 3)^2 + 1 // 4), >(0))
        @test !unstable(1 // ((t - 3)^2 + 1 // 10^3), >(0))
    end

    @testset "Poles far from the half-width" begin
        @test unstable(1 // (t + 2^11), >(0), 1)
        @test !unstable(1 // (t + 2^9), >(0), 1)
        @test unstable(1 // (t + 1 // 2^11), >(0), 1)
        @test !unstable(1 // (t + 1 // 2^9), >(0), 1)
        @test !unstable(1 // t, >(0), 1)
    end

    @testset "Cancellation of repeated nonreal poles" begin
        @test !unstable(1 // ((t - 1)^2 + 1 // 4)^3, >(0))
        @test unstable(1 // ((t - 1)^2 + 1 // 2^24)^9, >(0))
    end

    @testset "Clustered real poles outside the range" begin
        clustered(m) = 1 // ((t + 1)^m * (t + 1 + delta)^m)
        @test !unstable(1 // ((t + 1) * (t + 1 + delta)), >(0))
        for m in (2, 3)
            @test !unstable(clustered(m), >(0))
        end
        for m in (5, 9)
            @test unstable(clustered(m), >(0))
        end
    end

    @testset "Poles without a logarithm" begin
        g = 1 // ((t + 1)^9 * (t + 1 + delta)^9)
        p, q = Nemo.numerator(g), Nemo.denominator(g)
        slope = (Nemo.derivative(p) * q - p * Nemo.derivative(q)) // q^2
        @test unstable(g, >(0))
        @test !unstable(slope, >(0))
    end
end
