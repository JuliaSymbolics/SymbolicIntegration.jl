using Test
using Symbolics
using SymbolicIntegration
# not `using`: RischIntegrate also exports `integrate`
import RischIntegrate

@variables x a

# F′ = f at sample points inside the domain of both
function is_antiderivative(F, f; points = (1.3, 1.7, 2.9), parameters = Dict())
    residual = expand_derivatives(Differential(x)(F)) - f
    at(ex, p) = Symbolics.value(substitute(ex, merge(Dict(x => p), parameters); fold = Val(true)))
    return all(p -> abs(at(residual, p)) <= 1.0e-10 * max(1, abs(at(f, p))), points)
end

unevaluated(f) = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))

function rischintegrate_references!(names, expr)
    expr isa Expr || return
    if Meta.isexpr(expr, :., 2) && expr.args[1] === :RischIntegrate
        name = expr.args[2]
        push!(names, name isa QuoteNode ? name.value : name)
    elseif Meta.isexpr(expr, :(:)) && first(expr.args) == Expr(:., :RischIntegrate)
        for imported in expr.args[2:end]
            name = Meta.isexpr(imported, :as) ? first(imported.args) : imported
            binding = only(name.args)
            binding === :RischIntegrate || push!(names, binding)
        end
    end
    foreach(arg -> rischintegrate_references!(names, arg), expr.args)
    return
end

@testset "RischIntegrate extension" begin
    method = RischIntegrateMethod()
    strict = RischIntegrateMethod(catch_errors = false)

    @testset "Public backend bindings" begin
        path = pkgdir(SymbolicIntegration, "ext", "SymbolicIntegrationRischIntegrateExt.jl")
        source = read(path, String)
        references = Set{Symbol}()
        rischintegrate_references!(references, Meta.parse("begin\n$source\nend"))
        @test :integrate in references
        for name in sort!(collect(references))
            @testset "$name" begin
                @test Base.ispublic(RischIntegrate, name)
            end
        end
    end

    @testset "Antiderivatives" begin
        for f in (
                x / sqrt(x^2 + 1), 1 / sqrt(x^2 + 1), exp(x) / x, 1 / log(x),
                exp(-x^2), 1 / (x * sqrt(x^2 + 1)), Num(2),
            )
            F = integrate(f, x, method)
            @test F isa Num
            @test is_antiderivative(F, f)
        end
        @test is_antiderivative(integrate(x * exp(a * x), x, method), x * exp(a * x); parameters = Dict(a => 0.7))
        @test is_antiderivative(integrate(x * exp(x), method), x * exp(x))
    end

    @testset "Beyond RischMethod" begin
        f = 1 / (x * sqrt(x^2 + 1))
        @test isequal(integrate(f, x, RischMethod()), unevaluated(f))
        @test is_antiderivative(integrate(f, x, method), f)
    end

    @testset "Backend result representations" begin
        points = (1.2, 1.2 + 0.4im)
        at(F, p) = Symbolics.value(substitute(F, Dict(x => p); fold = Val(true)))
        gaussian = exp(x^2)
        cases = (
            ("rational", 1 / (1 + x^2), (;), Num, Num, true, true),
            ("Gaussian", gaussian, (;), Num, Complex{Num}, true, false),
            ("real constant", Num(0), (;), Real, Real, true, true),
            ("real-valued pair", Num(0), (; lift = n -> complex(n, 0)), Complex, Complex, true, true),
            ("complex constant", Num(0), (; lift = n -> complex(n, 1)), Complex, Complex, false, false),
        )
        for kwargs in ((;), (; domain = :real), (; domain = :complex))
            complex_domain = get(kwargs, :domain, :real) === :complex
            for (name, f, options, real_type, complex_type, accept_real, accept_complex) in cases
                @testset "$name, $kwargs" begin
                    raw = RischIntegrate.integrate(Symbolics.unwrap(f), Symbolics.unwrap(x); kwargs..., options...)
                    expected_type = complex_domain ? complex_type : real_type
                    @test (raw isa Number ? raw : Symbolics.wrap(raw)) isa expected_type
                    expected = map(p -> at(raw, p), points)
                    @test all(isfinite, expected)
                    if complex_domain ? accept_complex : accept_real
                        for m in (method, strict)
                            F = integrate(f, x, m; kwargs..., options...)
                            @test F isa Num
                            @test Symbolics.wrap(Symbolics.unwrap(F)) isa Num
                            @test all(isapprox.(map(p -> at(F, p), points), expected))
                        end
                    else
                        @test !iszero(imag(last(expected)))
                        @test isequal(integrate(f, x, method; kwargs..., options...), unevaluated(f))
                        @test_throws ArgumentError integrate(f, x, strict; kwargs..., options...)
                        @test_throws "cannot be represented as a Symbolics.Num" integrate(f, x, strict; kwargs..., options...)
                    end
                end
            end
        end
    end

    @testset "Keywords are forwarded" begin
        f = 1 / (x^2 + a)
        F = integrate(f, x, method; signs = [a => :negative])
        @test is_antiderivative(F, f; parameters = Dict(a => -0.7))

        reciprocal = 1 / x
        at_negative(g) = Symbolics.value(substitute(g, Dict(x => -2.0); fold = Val(true)))
        default_log = integrate(reciprocal, x, method)
        @test isequal(default_log, log(x))
        @test_throws DomainError at_negative(default_log)
        negative_log = integrate(
            reciprocal, x, method;
            sign = term -> isequal(term, Symbolics.unwrap(x)) ? -1 : nothing,
        )
        @test isequal(negative_log, log(-x))
        @test at_negative(negative_log) ≈ log(2)
        @test at_negative(expand_derivatives(Differential(x)(negative_log))) ≈ -0.5

        @test isequal(integrate(x * exp(x), x, method; timeout = 0), unevaluated(x * exp(x)))
        @test_throws RischIntegrate.TimedOut integrate(x * exp(x), x, strict; timeout = 0)

        build = (op, args...) -> Expr(:call, nameof(op), args...)
        lift = n -> Expr(:call, :lift_value, n)
        for (f, kwargs) in ((x, (; build)), (Num(0), (; lift)))
            @test isequal(integrate(f, x, method; kwargs...), unevaluated(f))
            @test_throws ArgumentError integrate(f, x, strict; kwargs...)
            @test_throws "result of type Expr" integrate(f, x, strict; kwargs...)
        end

        for m in (method, strict)
            @test is_antiderivative(integrate(x, x, m; build = (op, args...) -> op(args...)), x)
            @test_throws ArgumentError integrate(x, x, m; timeout = -1)
            @test_throws ArgumentError integrate(x, x, m; domain = :unsupported)
            for err in (MethodError(identity, ()), BoundsError(), InterruptException())
                @test_throws typeof(err) integrate(x, x, m; build = (op, args...) -> throw(err))
            end
        end
    end

    @testset "No antiderivative" begin
        for (f, name) in ((exp(x^x), :NotElementary), (abs(x), :RischNotImplemented))
            refusal = try
                RischIntegrate.integrate(Symbolics.unwrap(f), Symbolics.unwrap(x))
            catch err
                err
            end
            @test refusal isa Exception && parentmodule(typeof(refusal)) === RischIntegrate
            @test nameof(typeof(refusal)) === name
            @test isequal(integrate(f, x, method), unevaluated(f))
            @test_throws typeof(refusal) integrate(f, x, strict)
        end
        f = exp(x^x)
        @test isequal(integrate(f, x, method), integrate(f, x, RischMethod()))
    end

    @testset "Root sums have no Num form" begin
        f = 1 / (x^5 - x - 1)
        for kwargs in ((;), (; domain = :real), (; domain = :complex))
            raw = RischIntegrate.integrate(Symbolics.unwrap(f), Symbolics.unwrap(x); kwargs...)
            @test isfinite(raw(1.2))
            if get(kwargs, :domain, :real) === :complex
                @test isfinite(raw(1.2 + 0.4im))
            end
            @test isequal(integrate(f, x, method; kwargs...), unevaluated(f))
            @test_throws ArgumentError integrate(f, x, strict; kwargs...)
            @test_throws "root sums" integrate(f, x, strict; kwargs...)
        end
    end
end
