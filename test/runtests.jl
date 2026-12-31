using Test
using TOML
using SymbolicIntegration
using Symbolics
using AbstractAlgebra

const TEST_GROUP = get(ENV, "TEST_GROUP", "all")

if lowercase(TEST_GROUP) == "qa"
    using Pkg
    mktempdir() do qa_project
        cp(joinpath(@__DIR__, "qa", "Project.toml"), joinpath(qa_project, "Project.toml"))
        Pkg.activate(qa_project)
        Pkg.develop(Pkg.PackageSpec(path = dirname(@__DIR__)))
        Pkg.instantiate()
        include("qa/qa.jl")
    end
    exit()
end

struct TestIntegrationMethod <: AbstractIntegrationMethod end

function SymbolicIntegration.integrate(
        f::Symbolics.Num, x::Symbolics.Num, ::TestIntegrationMethod; kwargs...
    )
    return f * x
end

struct TestDerivation{R, T} <: Derivation
    domain::R
    monomial_derivative::T
end

SymbolicIntegration.MonomialDerivative(D::TestDerivation) = D.monomial_derivative
SymbolicIntegration.BaseDerivation(D::TestDerivation) = NullDerivation(base_ring(D.domain))
SymbolicIntegration.constant_field(D::TestDerivation) = base_ring(D.domain)

function (D::TestDerivation)(p::AbstractAlgebra.PolyRingElem)
    iscompatible(p, D) || error("p not in domain of D")
    return derivative(p)
end

@testset "SymbolicIntegration.jl" begin

    if TEST_GROUP == "all" || TEST_GROUP == "easy"
        @testset "Abstract interface contracts" begin
            R, x = polynomial_ring(QQ, :x)
            D = TestDerivation(R, one(R))
            @variables sx

            @test isequal(integrate(sx, sx, TestIntegrationMethod()), sx^2)
            @test SymbolicIntegration.domain(D) === R
            @test SymbolicIntegration.iscompatible(x, D)
            @test SymbolicIntegration.BaseDerivation(D) isa NullDerivation
            @test isequal(SymbolicIntegration.MonomialDerivative(D), one(R))
            @test SymbolicIntegration.isprimitive(D)
            @test !SymbolicIntegration.isbasic(D)
            @test !SymbolicIntegration.ishyperexponential(D)
            @test !SymbolicIntegration.isnonlinear(D)
            @test SymbolicIntegration.isnormal(x, D)
            @test !SymbolicIntegration.isspecial(x, D)
        end

        @testset "Precompile workload" begin
            @variables x
            @test isequal(simplify(integrate(x, x) - x^2 / 2; expand = true), 0)
            @test isequal(simplify(integrate(exp(x), x, RuleBasedMethod()) - exp(x); expand = true), 0)
            @test isequal(simplify(integrate(1 / (x^2 + 1), x, RischMethod()) - atan(x); expand = true), 0)
            for f in (
                    1 / (1 + 2cos(x)), x * exp(x), log(x)^2, 1 / (x^2 + 2),
                    exp(x) * sin(x), cos(x) * exp(x) * x, cos(x) * log(sin(x)),
                    log(x) + log(1 + x) + log(2 + x), exp(exp(x) + x),
                    acot(cosh(x)) * cosh(x) / sinh(x)^4,
                )
                result = integrate(f, x, RischMethod())
                residual = Symbolics.derivative(result, x) - f
                evaluate = Symbolics.build_function(residual, x; expression = Val(false))
                for point in (0.7 + 0im, 1.2 + 0im, 1.8 + 0im)
                    @test abs(evaluate(point)) < 1.0e-8
                end
            end
        end

        include("methods/test_return_types.jl")

        @testset "Easy Tests" begin
            @testset "Package Loading" begin
                @test SymbolicIntegration isa Module
                @test isdefined(SymbolicIntegration, :integrate)
            end

            @testset "[Both methods] Integration of simple functions" begin
                @variables x

                @test isequal(simplify(integrate(x, x) - (1 // 2) * (x^2); expand = true), 0)
                @test isequal(simplify(integrate(x^2, x) - (1 // 3) * (x^3); expand = true), 0)
                @test isequal(simplify(integrate(1 / x, x) - log(x); expand = true), 0)
                @test isequal(simplify(integrate(exp(x), x) - exp(x); expand = true), 0)
                @test isequal(simplify(integrate(log(x), x) - (-x + x * log(x)); expand = true), 0)
            end

            # Include Risch method test suites
            include("methods/risch/test_constant_integrands.jl")
            include("methods/risch/test_float_coefficients.jl")
            include("methods/risch/test_rational_integer_exponents.jl")
            include("methods/risch/test_rational_integration.jl")
            include("methods/risch/test_integrate_rational.jl")
            include("methods/risch/test_linear_radicals.jl")
            include("methods/risch/test_full_linear_radicals.jl")
            include("methods/risch/test_integration_by_parts.jl")
            include("methods/risch/test_factor_substitution.jl")
            include("methods/risch/test_paired_residues.jl")
            include("methods/risch/test_euler_primitive.jl")
            include("methods/risch/test_euler_pole_limits.jl")
            include("methods/risch/test_quadratic_radicals.jl")
            include("methods/risch/test_complex_fields.jl")
            include("methods/risch/test_bronstein_examples.jl")
            include("methods/risch/test_algorithm_internals.jl")
            include("methods/risch/test_zero_array.jl")
            include("methods/risch/test_textbook_transcendentals.jl")
            include("methods/risch/test_trig_integrals.jl")
            include("methods/risch/test_exact_algebraic_coefficients.jl")
            include("methods/risch/test_algebraic_closure.jl")
            include("methods/risch/test_log_exp_collapse.jl")
            include("methods/risch/test_commensurate_arguments.jl")
            include("methods/risch/test_real_harmonic_primitives.jl")
            include("methods/risch/test_atan2.jl")
            include("methods/risch/test_log_trig_stackoverflow.jl")
            include("methods/risch/test_empty_constant_sum.jl")
            include("methods/risch/test_symbolic_parameters.jl")
            include("methods/risch/test_grouped_residues.jl")
            include("methods/risch/test_algebraic_residues.jl")
            include("methods/risch/test_indexed_variables.jl")
            include("methods/risch/test_symbolic_constants.jl")
            include("methods/risch/test_tower_symbol_collision.jl")

            # test internals of rulebased methods
            include("methods/rule_based/test_quadratic_log_domain.jl")
            include("methods/rule_based/test_near_square_quartic.jl")
            include("methods/rule_based/test_rule2.jl")
            include("methods/rule_based/test_operation_identity.jl")
            include("methods/rule_based/test_special_functions.jl")
            include("methods/rule_based/test_exact_roots.jl")
            include("methods/rule_based/test_exponential_quotient.jl")
            include("methods/rule_based/test_substitution_domain.jl")
            include("methods/rule_based/test_two_arg_simplify_rules.jl")
            include("methods/rule_based/test_numeric_derivative_guards.jl")
            include("methods/rule_based/test_integer_reciprocal_in_rules.jl")
            include("methods/rule_based/test_wide_exact_division.jl")
            include("methods/rule_based/test_cos_recurrence_sign.jl")
            include("methods/rule_based/test_repeated_prewalk_cycle.jl")
            include("methods/rule_based/test_rule_cache_invalidation.jl")
            include("methods/rule_based/test_rule_bindings.jl")
            include("methods/rule_based/test_polylog_derivative.jl")

        end
    end

    if TEST_GROUP == "all" || TEST_GROUP == "precompile_ext"
        @testset "Precompile and extension tests" begin
            include("precompile.jl")

            @testset "RischIntegrateMethod without RischIntegrate" begin
                @variables x
                @test_throws ArgumentError integrate(x, x, RischIntegrateMethod())
                @test_throws "import RischIntegrate" integrate(x, RischIntegrateMethod())
            end

            # RischIntegrate.jl needs Julia 1.12, so the extension is tested in its own environment
            if VERSION >= v"1.12"
                @testset "RischIntegrate extension" begin
                    test_dir = joinpath(@__DIR__, "rischintegrate")
                    script = joinpath(test_dir, "runtests.jl")
                    source_files() = filter(!contains(r"^runtests\.jl\.[0-9]+\.cov$"), readdir(test_dir))
                    files_before = source_files()
                    mktempdir() do project
                        project_toml = TOML.parsefile(joinpath(test_dir, "Project.toml"))
                        project_toml["sources"]["SymbolicIntegration"]["path"] = dirname(@__DIR__)
                        open(joinpath(project, "Project.toml"), "w") do io
                            TOML.print(io, project_toml)
                        end
                        cmd = `$(Base.julia_cmd()) --startup-file=no --project=$project -e "using Pkg; Pkg.instantiate(); include(ARGS[1])" $script`
                        cmd = addenv(cmd, "JULIA_LOAD_PATH" => nothing, "JULIA_PROJECT" => nothing)
                        @test success(pipeline(cmd; stdout, stderr))
                    end
                    @test source_files() == files_before
                end
            end
        end
    end

    if TEST_GROUP == "all" || TEST_GROUP == "difficult"
        @testset "Difficult Tests" begin
            include("rundifficulttests.jl")
        end
    end
end
