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
            return Float64(SymbolicUtils.unwrap_const(only(SymbolicUtils.arguments(term))))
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
