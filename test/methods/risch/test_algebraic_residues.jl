import Nemo
using SymbolicUtils

@testset "[Risch] Algebraic residue multiplicities" begin
    K = Nemo.algebraic_closure(Nemo.QQ)
    R, z = polynomial_ring(K, :z)
    a, b = sqrt(K(2)), sqrt(K(3))
    cases = [
        (K(1), a),
        (a, -a),
        (a, a),
        (a + b, a - b),
        (K(2), b),
    ]
    @variables x
    numeric_roots = SymbolicUtils.Postwalk() do term
        if SymbolicUtils.iscall(term) && isequal(SymbolicUtils.operation(term), SymbolicIntegration.Root)
            return Float64(SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term))).value)
        end
        return term
    end
    for (r1, r2) in cases
        p = (z - r1) * (z - r2)
        rs = Nemo.roots(p)
        for r in unique([r1, r2])
            @test count(==(r), rs) == count(==(r), [r1, r2])
        end
        A = r1 * (z + 1) + r2 * (z - 1)
        D = z^2 - 1
        terms = SymbolicIntegration.IntegrateRationalFunction(A // D)
        F = Symbolics.Num(SymbolicIntegration.subst_tower(terms, [Symbolics.unwrap(x)]))
        dF = Symbolics.Num(numeric_roots(Symbolics.unwrap(Symbolics.expand_derivatives(Differential(x)(F)))))
        for point in (2.0, 3.0)
            actual = Symbolics.value(Symbolics.substitute(dF, Dict(x => point); fold = Val(true)))
            expected = Float64(r1) / (point - 1) + Float64(r2) / (point + 1)
            @test isapprox(Float64(actual), expected; rtol = 1.0e-12)
        end
    end
end

@testset "[Risch] QQBar polynomial roots" begin
    R, z = polynomial_ring(Nemo.QQBar, :z)
    a = sqrt(Nemo.QQBar(2))
    cases = [
        (R(2), Nemo.QQBarFieldElem[]),
        (z - a, [a]),
        (2 * (z - a), [a]),
        (a * (z - a)^2 * (z + 1), [a, a, Nemo.QQBar(-1)]),
    ]
    for (p, expected) in cases
        @testset "$p" begin
            rs = Nemo.roots(p)
            @test length(rs) == length(expected)
            for r in unique(expected)
                @test count(==(r), rs) == count(==(r), expected)
            end
        end
    end
end

@testset "[Risch] Integration methods retain results" begin
    @variables x
    cases = [x^2, 1 / (x^2 + 1)]
    methods = [(), (RuleBasedMethod(),), (RischMethod(catch_errors = true),), (RischMethod(catch_errors = false),)]
    for integrand in cases, method in methods
        F = integrate(integrand, x, method...)
        dF = Symbolics.expand_derivatives(Differential(x)(F))
        for point in (0.5, 1.0, 2.0)
            actual = Symbolics.value(Symbolics.substitute(dF, Dict(x => point); fold = Val(true)))
            expected = Symbolics.value(Symbolics.substitute(integrand, Dict(x => point); fold = Val(true)))
            @test isapprox(Float64(actual), Float64(expected); rtol = 1.0e-12)
        end
    end
end
