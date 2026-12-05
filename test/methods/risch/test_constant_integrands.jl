@testset "Risch constant integrands" begin
    @variables x a
    for f in (Num(0), Num(2), Num(1 // 3), a, sin(a) + a^2)
        @testset "$f" begin
            result = integrate(f, x, RischMethod())
            @test isequal(simplify(expand_derivatives(Differential(x)(result)) - f), 0)
        end
    end
    result = integrate(sin(x), x, RischMethod())
    @test isequal(simplify(expand_derivatives(Differential(x)(result)) - sin(x)), 0)
end
