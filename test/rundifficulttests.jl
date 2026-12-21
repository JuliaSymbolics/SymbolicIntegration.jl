using Pkg
using Dates
using Test
using Symbolics
using SymbolicIntegration

# for special functions:
using Elliptic
using HypergeometricFunctions
using PolyLog


testset_paths = [
    "easy.jl"

    # Independent test suites
    "0 Independent test suites/Apostol Problems.jl"
    # "0 Independent test suites/Bondarenko Problems.jl"
    # "0 Independent test suites/Bronstein Problems.jl"
    # "0 Independent test suites/Charlwood Problems.jl"
    # "0 Independent test suites/Hearn Problems.jl"
    # "0 Independent test suites/Hebisch Problems.jl"
    # "0 Independent test suites/Jeffrey Problems.jl"
    # "0 Independent test suites/Moses Problems.jl"
    # "0 Independent test suites/Stewart Problems.jl"
    # "0 Independent test suites/Timofeev Problems.jl"
    # "0 Independent test suites/Welz Problems.jl"
    # "0 Independent test suites/Wester Problems.jl"
    #
    # # 1 Algebraic functions - 1.1 Binomial products - Linear
    # "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.2 (a+b x)^m (c+d x)^n.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.3 (a+b x)^m (c+d x)^n (e+f x)^p.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.4 (a+b x)^m (c+d x)^n (e+f x)^p (g+h x)^q.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.5 P(x) (a+b x)^m (c+d x)^n.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.6 P(x) (a+b x)^m (c+d x)^n (e+f x)^p.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.1 Linear/1.1.1.7 P(x) (a+b x)^m (c+d x)^n (e+f x)^p (g+h x)^q.jl"
    #
    # # 1 Algebraic functions - 1.1 Binomial products - Quadratic
    # "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.2 (c x)^m (a+b x^2)^p.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.3 (a+b x^2)^p (c+d x^2)^q.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.4 (e x)^m (a+b x^2)^p (c+d x^2)^q.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.5 (a+b x^2)^p (c+d x^2)^q (e+f x^2)^r.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.6 (g x)^m (a+b x^2)^p (c+d x^2)^q (e+f x^2)^r.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.2 Quadratic/1.1.2.8 P(x) (c x)^m (a+b x^2)^p.jl"
    #
    # # 1 Algebraic functions - 1.1 Binomial products - General
    # "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.2 (c x)^m (a+b x^n)^p.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.3 (a+b x^n)^p (c+d x^n)^q.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.4 (e x)^m (a+b x^n)^p (c+d x^n)^q.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.6 (g x)^m (a+b x^n)^p (c+d x^n)^q (e+f x^n)^r.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.3 General/1.1.3.8 P(x) (c x)^m (a+b x^n)^p.jl"
    #
    # # 1 Algebraic functions - 1.1 Binomial products - Improper
    # "1 Algebraic functions/1.1 Binomial products/1.1.4 Improper/1.1.4.2 (c x)^m (a x^j+b x^n)^p.jl"
    # "1 Algebraic functions/1.1 Binomial products/1.1.4 Improper/1.1.4.3 (e x)^m (a x^j+b x^k)^p (c+d x^n)^q.jl"
    #
    # # 1 Algebraic functions - 1.2 Trinomial products - Quadratic
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.1 (a+b x+c x^2)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.2 (d+e x)^m (a+b x+c x^2)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.3 (d+e x)^m (f+g x) (a+b x+c x^2)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.4 (d+e x)^m (f+g x)^n (a+b x+c x^2)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.5 (a+b x+c x^2)^p (d+e x+f x^2)^q.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.6 (g+h x)^m (a+b x+c x^2)^p (d+e x+f x^2)^q.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.1 Quadratic/1.2.1.9 P(x) (d+e x)^m (a+b x+c x^2)^p.jl"
    #
    # # 1 Algebraic functions - 1.2 Trinomial products - Quartic
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.2 (d x)^m (a+b x^2+c x^4)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.3 (d+e x^2)^m (a+b x^2+c x^4)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.4 (f x)^m (d+e x^2)^q (a+b x^2+c x^4)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.5 P(x) (a+b x^2+c x^4)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.6 P(x) (d x)^m (a+b x^2+c x^4)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.7 P(x) (d+e x^2)^q (a+b x^2+c x^4)^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.2 Quartic/1.2.2.8 P(x) (d+e x)^q (a+b x^2+c x^4)^p.jl"
    #
    # # 1 Algebraic functions - 1.2 Trinomial products - General
    # "1 Algebraic functions/1.2 Trinomial products/1.2.3 General/1.2.3.2 (d x)^m (a+b x^n+c x^(2 n))^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.3 General/1.2.3.3 (d+e x^n)^q (a+b x^n+c x^(2 n))^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.3 General/1.2.3.4 (f x)^m (d+e x^n)^q (a+b x^n+c x^(2 n))^p.jl"
    # "1 Algebraic functions/1.2 Trinomial products/1.2.3 General/1.2.3.5 P(x) (d x)^m (a+b x^n+c x^(2 n))^p.jl"
    #
    # # 1 Algebraic functions - 1.2 Trinomial products - Improper
    # "1 Algebraic functions/1.2 Trinomial products/1.2.4 Improper/1.2.4.2 (d x)^m (a x^q+b x^n+c x^(2 n-q))^p.jl"
    #
    # # 1 Algebraic functions - 1.3 Miscellaneous
    # "1 Algebraic functions/1.3 Miscellaneous/1.3.1 Rational functions.jl"
    # "1 Algebraic functions/1.3 Miscellaneous/1.3.2 Algebraic functions.jl"
    #
    # # 4 Trig functions
    # "4 Trig functions/4.1 Sine/4.1.1.1 (a+b sin)^n.jl"
]

function matches_integral_reference(computed, reference, variable, compare_derivatives)
    if compare_derivatives
        derivative = Differential(variable)
        computed = expand_derivatives(derivative(computed))
        reference = expand_derivatives(derivative(reference))
    end
    return isequal(simplify(computed - reference; expand = true), 0)
end

"""
Tests a single integration expression.
Output:
- 0 if success
- 1 if maybe fail
- 2 if fail
- 3 if exception
"""
function tests_single_integral(integral, int_var, result, method; compare_derivatives = false)
    return try
        elapsed_time = @elapsed computed_result = integrate(integral, int_var, method)

        if SymbolicIntegration.contains_int(computed_result)
            dual_printstyled("[ fail ]∫( $(integral) )d$(int_var) = $(result) but got:\n      $(computed_result) ($(round(elapsed_time, digits = 4))s)\n"; color = :red)
            return elapsed_time, 2
        elseif !matches_integral_reference(computed_result, result, int_var, compare_derivatives)
            dual_printstyled("[ fail?]∫( $(integral) )d$(int_var) = $(result) but got:\n      $(computed_result) ($(round(elapsed_time, digits = 4))s)\n"; color = :light_red)
            return elapsed_time, 1
        else
            dual_printstyled("[  ok  ]∫( $(integral) )d$(int_var) = $(result) ($(round(elapsed_time, digits = 4))s)\n"; color = :green)
            return elapsed_time, 0
        end
    catch exceptionz
        if isa(exceptionz, InterruptException)
            rethrow(exceptionz)
        else
            dual_printstyled("[except] exception during ∫( $(integral) )d$(int_var) : $(exceptionz)\n"; color = :magenta)
            return -1, 3
        end
    end
end

# test all tests in the testfile path. expects it to be
# an array called `data` of tuples of the form:
# (integrand, result, integration_var, number[, comparison_options or rule_based_result])
# A `NamedTuple` fifth field holds comparison options. Any other fifth field
# replaces `result` for RuleBasedMethod, which returns `log(abs(u))` for the
# reciprocal of a real affine `u`.
function test_from_file(path)
    println("Testing from file: ", relpath(path))
    !isfile(path) && error("Test set file not found: ", relpath(path))

    dual_println("Loading tests from ", relpath(path), "...")
    include(path)
    # Note: file_tests is a array defined in the included file
    # Use Base.invokelatest to handle world age issues
    file_tests = Base.invokelatest(() -> Main.file_tests)
    dual_println("Testing ", length(file_tests), " integrals...")

    input_exprs = String[]
    times_rb = Float64[]
    times_rs = Float64[]
    result_codes_rb = Int[] # rule based
    result_codes_rs = Int[] # risch

    for tuple in file_tests
        integrand, reference, variable = tuple
        options = (;)
        rule_based_result = reference
        if length(tuple) >= 5
            extra = tuple[5]
            if extra isa NamedTuple
                options = extra
            else
                rule_based_result = extra
            end
        end
        push!(input_exprs, string(integrand))
        elapsed_time, result_code = tests_single_integral(
            integrand, variable, rule_based_result, RuleBasedMethod();
            compare_derivatives = get(options, :compare_derivatives, false)
        )
        push!(result_codes_rb, result_code)
        push!(times_rb, elapsed_time >= 0 ? elapsed_time : 0.0)
        elapsed_time, result_code = tests_single_integral(integrand, variable, reference, RischMethod())
        push!(result_codes_rs, result_code)
        push!(times_rs, elapsed_time >= 0 ? elapsed_time : 0.0)
        if haskey(options, :derivative_samples)
            @testset "Compiled derivative of the primitive for $integrand" begin
                primitive = integrate(integrand, variable, RuleBasedMethod())
                f = build_function(primitive, variable; expression = Val(false))
                g = build_function(integrand, variable; expression = Val(false))
                h = 1.0e-6
                for point in options.derivative_samples
                    @test f(point) isa Real && isfinite(f(point))
                    @test (f(point + h) - f(point - h)) / (2h) ≈ g(point) rtol = 1.0e-8
                end
            end
        end
    end

    print_results("RuleBasedMethod", result_codes_rb, times_rb, relpath(path))
    print_results("RischMethod", result_codes_rs, times_rs, relpath(path))
    dual_println("\n")

    return (input_exprs, result_codes_rb, result_codes_rs, times_rb, times_rs)
end


success_color = :green
maybe_failed_color = :light_red
failed_color = :red
errored_color = :magenta

# Create test_results directory if it doesn't exist
test_results_dir = joinpath(@__DIR__, "test_results")
mkpath(test_results_dir)

# Create output file with timestamp
timestamp = Dates.format(now(), "yyyy-mm-dd_HH-MM-SS")
output_file = joinpath(test_results_dir, "rule_based_test_output_$(timestamp).out")

# Get package version
project_toml = Pkg.project()
package_version = project_toml.version

# Open file for writing and create a custom output stream
output_io = open(output_file, "w")

# Function to write to both console and file. Once output_io is closed the
# message goes to stdout only — writing to a closed IOStream throws
# ArgumentError on Julia >= 1.14 (issue #162).
function dual_println(args...)
    println(args...)
    return if isopen(output_io)
        println(output_io, args...)
        flush(output_io)
    end
end

function dual_printstyled(text; color = :normal, args...)
    printstyled(text; color = color, args...)
    return if isopen(output_io)
        print(output_io, text)
        flush(output_io)
    end
end

function print_results(method, result_codes, times, path)
    succeeded = count(x -> x == 0, result_codes)
    failed = count(x -> x == 2, result_codes)
    maybe_failed = count(x -> x == 1, result_codes)
    errored = count(x -> x == 3, result_codes)
    total = length(result_codes)

    testfile_time = sum(times)
    avg_time = testfile_time / length(result_codes)
    max_time = maximum(times)
    min_time = minimum(times)


    dual_printstyled("\n$method: $succeeded tests succeeded"; color = success_color)
    dual_printstyled(", ")
    dual_printstyled("$failed failed"; color = failed_color)
    dual_printstyled(", ")
    dual_printstyled("$maybe_failed maybe failed"; color = maybe_failed_color)
    dual_printstyled(", ")
    dual_printstyled("$errored errored"; color = errored_color)
    dual_printstyled(", out of $total tests of $path\n")

    return dual_println("Total=$(round(testfile_time, digits = 3))s, Avg=$(round(avg_time, digits = 4))s, Min=$(round(min_time, digits = 4))s, Max=$(round(max_time, digits = 4))s\n")

end

# Write header to file
dual_printstyled(
    """
    ========Test results of =================================================
     _____                 _           _ _                        ,______.
    /  ___|               | |         | (_)                  by  / Mattia \\
    \\ `--. _   _ _ __ ___ | |__   ___ | |_  ___                 (Micheletta)
     `--. \\ | | | '_ ` _ \\| '_ \\ / _ \\| | |/ __|                 \\ Merlin /
    /\\__/ / |_| | | | | | | |_) | (_) | | | (__                   '‾‾‾‾‾‾°
    \\____/ \\__, |_| |_| |_|____/ \\___/|_|_|\\___|
            __/ | _____      _                       _   _               _ _
           |___/ |_   _|    | |                     | | (_)             (_) |
                   | | _ __ | |_ ___  __ _ _ __ __ _| |_ _  ___  _ __    _| |
                   | || '_ \\| __/ _ \\/ _` | '__/ _` | __| |/ _ \\| '_ \\  | | |
                  _| || | | | ||  __/ (_| | | | (_| | |_| | (_) | | | |_| | |
                  \\___/_| |_|\\__\\___|\\__, |_|  \\__,_|\\__|_|\\___/|_| |_(_) |_|
                                      __/ |                            _/ |
                                     |___/                            |__/
    """
)
dual_println("Date: ", Dates.format(now(), "yyyy-mm-dd HH:MM:SS"))
dual_println("Package Version: ", package_version)
dual_println("Julia Version: ", VERSION)
dual_println("Computer: ", gethostname())
dual_println("OS: ", Sys.KERNEL, " ", Sys.ARCH)
dual_println("CPU Threads: ", Threads.nthreads())
dual_println("Memory: ", round(Sys.total_memory() / 1024^3, digits = 2), " GB")
dual_println("About to test SymbolicIntegration.jl with ", length(testset_paths), " test sets")
dual_println("="^74 * "\n\n\n")

@variables x a b c d e f g h k m n p t z A B C D I

_ = integrate(atanh(x), x, RuleBasedMethod()) # warming up
_ = integrate(atanh(x), x, RischMethod()) # warming up

# analytics for all the testsets
total_input_exprs = String[]
total_result_codes_rb = Int[]
total_result_codes_rs = Int[]
total_times_rb = Float64[]
total_times_rs = Float64[]

for path in testset_paths
    input_exprs, result_codes_rb, result_codes_rs, times_rb, times_rs = test_from_file(joinpath(@__DIR__, "test_files/" * path))

    append!(total_input_exprs, input_exprs)
    append!(total_result_codes_rb, result_codes_rb)
    append!(total_result_codes_rs, result_codes_rs)
    append!(total_times_rb, times_rb)
    append!(total_times_rs, times_rs)
end

dual_println("="^22 * "SymbolicIntegration.jl Test Results" * "="^23)
# print cool table: input expr, rb return code, rs return code.
# where the return codes are: 0 ✅, 1 🆚, 2 ❌, 3 ️⚛️
dual_println("Success = ✅, Maybe Fail = 🆚, Fail = ❌, Exception = ⚛️\n")
column1_width = max(maximum(length.(total_input_exprs)) + 2, length("Input Expression,"))
dual_printstyled(rpad("Input Expression,", column1_width))
dual_printstyled("Rb,Rs\n")
for (i, expr) in enumerate(total_input_exprs)
    dual_printstyled(rpad(expr, column1_width))
    rb_code = total_result_codes_rb[i]
    rs_code = total_result_codes_rs[i]

    rb_symbol = rb_code == 0 ? "✅" : rb_code == 1 ? "🆚" : rb_code == 2 ? "❌" : "⚛️"
    rs_symbol = rs_code == 0 ? "✅" : rs_code == 1 ? "🆚" : rs_code == 2 ? "❌" : "⚛️"

    dual_printstyled("$rb_symbol,$rs_symbol\n")
end


print_results("RuleBasedMethod", total_result_codes_rb, total_times_rb, "all testsets")
print_results("RischMethod", total_result_codes_rs, total_times_rs, "all testsets")
dual_println("="^80 * "\n")

close(output_io)
println("Test results saved to: ", output_file)

# Per-integral expected-outcome baseline. Bisect (commit-by-commit, against
# the pre-PR-#53 `e4fff44` snapshot) showed zero Risch regressions and a
# single RuleBased regression (issue #107). Everything else flagged
# `[ fail ]` / `[ fail?]` is a long-standing engine domain limit, not a
# regression — see test/difficult_baseline.jl for the full list and the
# rationale. CI gates on regressions vs the baseline rather than the
# unsatisfiable "every integral solves and verifies" bar.
include("difficult_baseline.jl")

function _check_method(name::AbstractString, codes::Vector{Int}, slot::Int)
    if length(codes) != length(DIFFICULT_BASELINE)
        dual_println(
            "\n", name, ": baseline has ", length(DIFFICULT_BASELINE),
            " entries but actual has ", length(codes),
            " — corpus and test/difficult_baseline.jl are out of sync."
        )
        return Tuple{Int, String, Int, Int}[(0, "<size mismatch>", length(DIFFICULT_BASELINE), length(codes))],
            Tuple{Int, String, Int, Int}[]
    end
    regressions = Tuple{Int, String, Int, Int}[]   # (i, integrand, expected, actual)
    improvements = Tuple{Int, String, Int, Int}[]
    for i in eachindex(codes)
        expected = DIFFICULT_BASELINE[i][slot]
        actual = codes[i]
        actual == expected && continue
        # Smaller code = better outcome (0=ok < 1=fail? < 2=fail < 3=except)
        bucket = actual < expected ? improvements : regressions
        push!(bucket, (i, total_input_exprs[i], expected, actual))
    end
    if !isempty(regressions)
        dual_println("\n", name, " regressions vs baseline (engine got worse):")
        for (i, s, e, a) in regressions
            dual_println("  [", i, "] ", s, "    expected=", e, " actual=", a)
        end
    end
    if !isempty(improvements)
        dual_println("\n", name, " improvements vs baseline (engine got better — tighten test/difficult_baseline.jl on this PR):")
        for (i, s, e, a) in improvements
            dual_println("  [", i, "] ", s, "    expected=", e, " actual=", a)
        end
    end
    return regressions, improvements
end

@testset "[Rule Based] Integration of $(length(total_input_exprs)) functions" begin
    # Gate on regressions only. Improvements (e.g. an integral that returns
    # code 2 on Julia 1.10 but code 1 on Julia 1.x) are printed as
    # informational — the engine genuinely behaves slightly differently
    # across Julia versions, so the baseline should record the WORST
    # outcome observed and a single fixed entry has to allow any better
    # result on a different version.
    regressions, _ = _check_method("RuleBased", total_result_codes_rb, 1)
    @test isempty(regressions)
end

@testset "[Risch] Integration of $(length(total_input_exprs)) functions" begin
    regressions, _ = _check_method("Risch", total_result_codes_rs, 2)
    @test isempty(regressions)
end

struct WrongExteriorPrimitive <: AbstractIntegrationMethod end

function SymbolicIntegration.integrate(f::Num, x::Num, ::WrongExteriorPrimitive)
    return tanh(SymbolicIntegration.real_atanh(x^2 + 2))
end

@testset "Reject a primitive with the wrong exterior derivative" begin
    @variables x
    _, code = tests_single_integral(2x, x, tanh(atanh(x^2 + 2)), WrongExteriorPrimitive())
    @test code == 1
end

@testset "Baseline diff report on closed output stream" begin
    # Baseline comparisons run after output_io closes, so the report must go
    # to stdout only (see dual_println above for the post-close invariant).
    # Forge one worse and one better result vs the baseline so both report
    # branches run through dual_println.
    probe = Int[b[1] for b in DIFFICULT_BASELINE]
    i_worse = findfirst(<(3), probe)
    probe[i_worse] += 1
    i_better = findfirst(
        i -> i != i_worse && probe[i] > 0 &&
            i <= length(total_input_exprs), eachindex(probe)
    )
    i_better === nothing || (probe[i_better] -= 1)
    pipe = Pipe()
    regressions, improvements = redirect_stdout(pipe) do
        _check_method("ProbeMethod", probe, 1)
    end
    close(pipe.in)
    report = read(pipe.out, String)
    @test length(regressions) == 1
    @test i_better === nothing || length(improvements) == 1
    @test occursin("ProbeMethod regressions vs baseline", report)
    @test occursin("  [$i_worse] $(total_input_exprs[i_worse])    expected=$(DIFFICULT_BASELINE[i_worse][1]) actual=$(probe[i_worse])", report)
    if i_better !== nothing
        @test occursin("ProbeMethod improvements vs baseline", report)
        @test occursin("  [$i_better] $(total_input_exprs[i_better])    expected=$(DIFFICULT_BASELINE[i_better][1]) actual=$(probe[i_better])", report)
    end
end
