using Symbolics: Integral
using SymbolicUtils: term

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

@testset "Risch dependent integrands" begin
    @variables x t i::Int A[1:3] B(x)[1:3] u(x)
    unsupported = SymbolicIntegration.NotImplementedError
    cases = (
        ("variable upper bound", Integral(t in (Num(0), x))(t), x, unsupported),
        ("nested variable lower bound", sin(Integral(t in (x, Num(3)))(t)), x, unsupported),
        ("differential variable", Differential(x)(t), x, unsupported),
        ("callable with captured parameter", Num(term(Base.Fix1(+, x), t; type = Real)), x, unsupported),
        ("variable array index", Num(A[i]), i, unsupported),
        ("indexed differential", Num(Differential(x)(A)[1]), x, unsupported),
        ("array-valued symbolic function", B[1], x, unsupported),
        ("array reduction", sum(x .* A), x, unsupported),
        ("symbolic function", u, x, TypeError),
    )
    for (name, f, var, error_type) in cases
        @testset "$name" begin
            if error_type === unsupported
                expected = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(var)))
                @test isequal(integrate(f, var, RischMethod()), expected)
            else
                @test_throws error_type integrate(f, var, RischMethod())
            end
            @test_throws error_type integrate(f, var, RischMethod(catch_errors = false))
        end
    end
end
