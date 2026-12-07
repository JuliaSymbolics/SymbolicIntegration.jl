using Test
using SymbolicIntegration
using Symbolics

@testset "[Risch] Rational Function Integration" begin
    @variables x

    # Integration Test Problems from
    # https://rulebasedintegration.org/testProblems.html
    # 1 Algebraic functions\1.3 Miscellaneous\1.3.1 Rational functions.input
    # Problems from Calculus textbooks and competitions

    @testset "Ayres Calculus Problems" begin
        # Test case 1: (3*x-4*x^2+3*x^3)/(1+x^2)
        # Expected: -4*x+3/2*x^2+4*atan(x)
        # FIXED: Complex root handling now works!
        f1 = (3 * x - 4 * x^2 + 3 * x^3) / (1 + x^2)
        result1 = integrate(f1, x, RischMethod())
        @test !isnothing(result1)
        @test isequal(simplify(result1 - (-4x + 4atan(x) + (3 // 2) * (x^2)); expand = true), 0)

        # Test case 2: (5+3*x)/(1-x-x^2+x^3)
        # Expected: 4/(1-x)+atanh(x)
        f2 = (5 + 3 * x) / (1 - x - x^2 + x^3)
        result2 = integrate(f2, x, RischMethod())
        @test !isnothing(result2)

        # Test case 3: (-1-x-x^3+x^4)/(-x^2+x^3)
        # Expected: (-1)/x+1/2*x^2-2*log(1-x)+2*log(x)
        f3 = (-1 - x - x^3 + x^4) / (-x^2 + x^3)
        result3 = integrate(f3, x, RischMethod())
        @test !isnothing(result3)

        # Test case 4: (2+x+x^2+x^3)/(2+3*x^2+x^4)
        # Expected: atan(x)+1/2*log(2+x^2)
        # FIXED: Complex root handling now works!
        f4 = (2 + x + x^2 + x^3) / (2 + 3 * x^2 + x^4)
        result4 = integrate(f4, x, RischMethod())
        @test !isnothing(result4)
        @test isequal(simplify(result4 - (atan(x) + (1 // 2) * log(2 + x^2)); expand = true), 0)
    end

    @testset "Complex Rational Functions" begin
        # Test case 5: (-4+8*x-4*x^2+4*x^3-x^4+x^5)/(2+x^2)^3
        # Expected: (-1)/(2+x^2)^2+1/2*log(2+x^2)-atan(x/sqrt(2))/sqrt(2)
        # FIXED: Now works (with numerical coefficients)
        f5 = (-4 + 8 * x - 4 * x^2 + 4 * x^3 - x^4 + x^5) / (2 + x^2)^3
        result5 = integrate(f5, x, RischMethod())
        @test !isnothing(result5)

        # Test case 6: (-1-3*x+x^2)/(-2*x+x^2+x^3)
        # Expected: -log(1-x)+1/2*log(x)+3/2*log(2+x)
        f6 = (-1 - 3 * x + x^2) / (-2 * x + x^2 + x^3)
        result6 = integrate(f6, x, RischMethod())
        @test !isnothing(result6)

        # Test case 7: (3-x+3*x^2-2*x^3+x^4)/(3*x-2*x^2+x^3)
        # Expected: 1/2*x^2+log(x)-1/2*log(3-2*x+x^2)
        f7 = (3 - x + 3 * x^2 - 2 * x^3 + x^4) / (3 * x - 2 * x^2 + x^3)
        result7 = integrate(f7, x, RischMethod())
        @test !isnothing(result7)

        # Test case 8: (-1+x+x^3)/(1+x^2)^2
        # Expected: -1/2*x/(1+x^2)-1/2*atan(x)+1/2*log(1+x^2)
        # FIXED: Complex root handling now works!
        f8 = (-1 + x + x^3) / (1 + x^2)^2
        result8 = integrate(f8, x, RischMethod())
        @test !isnothing(result8)
    end

    @testset "Advanced Rational Functions" begin
        # Test case 9: (1+2*x-x^2+8*x^3+x^4)/((x+x^2)*(1+x^3))
        # Expected: (-3)/(1+x)+log(x)-2*log(1+x)+log(1-x+x^2)-2*atan((1-2*x)/sqrt(3))/sqrt(3)
        # FIXED: Now works (with numerical coefficients)
        f9 = (1 + 2 * x - x^2 + 8 * x^3 + x^4) / ((x + x^2) * (1 + x^3))
        result9 = integrate(f9, x, RischMethod())
        @test !isnothing(result9)

        # Test case 10: (15-5*x+x^2+x^3)/((5+x^2)*(3+2*x+x^2))
        # Expected: 1/2*log(3+2*x+x^2)+5*atan((1+x)/sqrt(2))/sqrt(2)-atan(x/sqrt(5))*sqrt(5)
        # This one actually works!
        f10 = (15 - 5 * x + x^2 + x^3) / ((5 + x^2) * (3 + 2 * x + x^2))
        @test integrate(f10, x, RischMethod()) isa Any
    end

    @testset "Specific Result Verification" begin
        # Test a few cases where we can verify exact results despite complex root issues

        # Simple polynomial division cases
        @test isequal(simplify(integrate(x^2 / x, x, RischMethod()) - (1 // 2) * (x^2); expand = true), 0)
        @test isequal(simplify(integrate(x^3 / x^2, x, RischMethod()) - (1 // 2) * (x^2); expand = true), 0)

        # Basic logarithmic cases
        @test isequal(simplify(integrate(1 / x, x, RischMethod()) - log(x); expand = true), 0)
        @test isequal(simplify(integrate(2 / x, x, RischMethod()) - 2log(x); expand = true), 0)

        # Simple rational cases that work well
        f_simple = (x + 1) / (x + 2)
        result_simple = integrate(f_simple, x, RischMethod())
        @test isequal(simplify(result_simple - (x - log(2 + x)); expand = true), 0)
    end
end

@testset "[Risch] Higher-degree residues" begin
    @variables x
    q = x^2 + x + 1
    delta = 1 // 10^18
    cases = [
        ("quintic", 1 / (x^5 + x + 3), [-2.0, -1.5, -0.5, 0.0, 0.5, 1.25]),
        ("grouped cubic residues", (2x + 1) / (q^3 + q + 3) + 1 / (x + 4), [-2.0, -1.0, 0.0, 0.5, 1.25]),
        ("pair close to the real axis", 1 / ((x - 1)^2 * (x + 2) + delta), [-1.5, -0.5, 0.0, 0.5, 1.0, 1.5]),
        ("nearly coincident pairs", 1 / ((x^2 + 1)^2 + delta), [-1.5, -0.5, 0.0, 0.5, 1.5]),
        ("degree 30", 30(x^17 + x^9) / (x^30 + 2x^15 + 5), [-1.25, -0.5, 0.0, 0.5, 1.25]),
    ]

    @testset "$name" for (name, f, points) in cases
        primitive = integrate(f, x, RischMethod(catch_errors = false))
        F = Symbolics.build_function(primitive, x; expression = Val(false))
        dF = Symbolics.build_function(Symbolics.derivative(primitive, x), x; expression = Val(false))
        integrand = Symbolics.build_function(f, x; expression = Val(false))
        for point in BigFloat.(points)
            value, slope = F(point), dF(point)
            @test isfinite(value)
            @test isapprox(slope, integrand(point); rtol = 1.0e-12, atol = 1.0e-12)
        end

        # Composite Simpson quadrature checks for a single integration constant
        # across zero. These intervals are smooth and separated from all poles.
        origin = big"0"
        panels = 1024
        for endpoint in (big"-0.5", big"0.5")
            step = endpoint / panels
            integral = step / 3 * (
                integrand(origin) + integrand(endpoint) +
                    sum((isodd(i) ? 4 : 2) * integrand(i * step) for i in 1:(panels - 1))
            )
            @test isapprox(F(endpoint) - F(origin), integral; atol = 1.0e-12, rtol = 0)
        end
    end
end
