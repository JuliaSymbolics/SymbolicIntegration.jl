using Test
using SymbolicIntegration
using AbstractAlgebra
import Nemo
using Logging

@testset "[Risch] zero_array" begin
    QQx, x = polynomial_ring(Nemo.QQ, :x)
    k = fraction_field(QQx)

    @testset "shape, element type and values" begin
        for R in (Nemo.QQ, QQx, k)
            T = AbstractAlgebra.elem_type(R)

            v = SymbolicIntegration.zero_array(R, 3)
            @test v isa Vector{T}
            @test length(v) == 3
            @test all(iszero, v)

            m = SymbolicIntegration.zero_array(R, 2, 3)
            @test m isa Matrix{T}
            @test size(m) == (2, 3)
            @test all(iszero, m)

            empty_v = SymbolicIntegration.zero_array(R, 0)
            @test empty_v isa Vector{T}
            @test isempty(empty_v)
        end
    end

    @testset "entries are distinct objects" begin
        # Ring elements are mutable: a shared zero would alias in-place updates.
        v = SymbolicIntegration.zero_array(QQx, 3)
        @test length(unique(objectid.(v))) == length(v)

        m = SymbolicIntegration.zero_array(k, 2, 2)
        @test length(unique(objectid.(vec(m)))) == length(m)
    end

    @testset "convolution emits no deprecation warning" begin
        a = [k(1), k(x)]
        b = [k(1), k(2)]

        result = Test.@test_logs min_level = Logging.Warn SymbolicIntegration.convolution(a, b, 1)
        @test result == [k(1) + 2 * k(x), k(2) + k(x)]
    end
end
