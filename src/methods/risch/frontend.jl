"""
    TowerOfDifferentialFields(Hs) -> K, gs, D

Construct tower of differential fields.

Given `Hs = [H₁,...,Hₙ]` with `Hᵢ` in `C(x,t₁,...,tₙ)` (i.e., they are fractions
of multivariate polynomials in variables `x, t₁,...,tₙ` over a field `C`) 
such that `Hᵢ` can be represented as a polynomial in `tᵢ` with coefficients  in `C(x, t₁,...,tᵢ₋₁)` (in particular, `Hᵢ` does not depend on `tᵢ₊₁,...,tₙ`),
return a field `K = C(x)(t₁)...(tₙ)` isomorphic to `C(x, t₁,...,tₙ)` and a derivation `D` on `K` such that
`K` is constructed by iteratively adjoining the indeterminates `x`, `t₁`,...,`tₙ`, `C` is the constant field
of `D`, `D` is `d/dx` on `C(x)`, and `D` is iteratively extended from `C(x)(t₁)...(tᵢ₋₁)` to `C(x)(t₁)...(tᵢ)`
such that `tᵢ` is monomial over `C(x)(t₁)...(tᵢ₋₁)` with `D(tᵢ)=Hᵢ=Hᵢ(x, t₁,....,tᵢ)`.
The generators `x` of C(x) over C and `tᵢ` of `C(x)(t₁)...(tᵢ)` over `C(x)(t₁)...(tᵢ₋₁)` are returned
as `gs=[x, t₁,...,tₙ]`. (Note that these generators, although here denoted by the same symbols for simplicity, are isomorphic but not identical to 
the generators `x, t₁,...,tₙ` of `C(x,t₁,...,tₙ)` given implicitly as the variables of the rational functions `Hᵢ`.)

# Example  
```julia
R, (x, t1, t2) = polynomial_ring(QQ, [:x, :t1, :t2])
Z = zero(R)//1 # zero element of the fraction field of R
K, gs, D = TowerOfDifferentialFields([t1//x, (t2^2+1)*x*t1 + Z])
```
(Note: by adding `Z` to a polynomial we explicitly transform it to an element of the fraction field.)
"""
function TowerOfDifferentialFields(Hs::Vector{F}) where
    {T <: FieldElement, P <: MPolyRingElem{T}, F <: FracElem{P}}
    n = length(Hs)
    n > 0 || error("height extension tower must be >= 1")
    MF = parent(Hs[1])
    MR = base_ring(MF)
    nvars(MR) == n + 1 || error("number of monmials must be number of variables - 1")
    syms = symbols(MR)
    K = base_ring(MR)
    gs = Any[zero(K) for i in 1:(n + 1)]
    Kt, gs[1] = polynomial_ring(K, syms[1])
    D = BasicDerivation(Kt)
    K = fraction_field(Kt)
    for i in 1:n
        Kt, gs[i + 1] = polynomial_ring(K, syms[i + 1])
        p = numerator(Hs[i])
        q = denominator(Hs[i])
        maximum(vcat(0, var_index.(vars(p)), var_index.(vars(q)))) <= i + 1 ||
            error("Hs[$(i)] may only depend on $(gens(MR)[1:(i + 1)]))")
        H = p(gs...) // q(gs...)
        isone(denominator(H)) ||
            error("Hs[$(i)] must be a polynomial in $(gens(MR[i + 1]))")
        H = numerator(H)
        D = ExtensionDerivation(Kt, D, H)
        K = fraction_field(Kt)
    end
    return K, gs, D
end

"""
    transform_mpoly_to_tower(f, gs) -> f1

Transform elements of `C(x,t₁,...,tₙ)` to elements of `C(x)(t₁)...(tₙ)`.

Given `f` in `C(x,t₁,...,tₙ)` and the generators `gs=[x, t₁,...,tₙ]` as returned by 
`TowerOfDifferentialFields`, return the corresponding element `f1` in `C(x)(t₁)...(tₙ)`,

# Example
```
R, (x, t1, t2) = polynomial_ring(QQ, [:x, :t1, :t2])
Z = zero(R)//1 # zero element of the fraction field of R
K, gs, D = TowerOfDifferentialFields([t1//x, (t2^2+1)*x*t1 + Z])
f = (x+t1)//(x+t2)     # element of fraction_field(R)
f1 = transform_mpoly_to_tower(f, gs)  # element of K
```
"""
function transform_mpoly_to_tower(f::F, gs::Vector) where
    {T <: FieldElement, P <: MPolyRingElem{T}, F <: FracElem{P}}
    return numerator(f)(gs...) // denominator(f)(gs...)
end

# Symbolic expressions sort constant arguments, including nonreal roots.
struct AlgebraicRoot
    value::QQBarFieldElem
end

Base.:(==)(a::AlgebraicRoot, b::AlgebraicRoot) = a.value == b.value
Base.:<(a::AlgebraicRoot, b::AlgebraicRoot) = Nemo.is_less_root_order(a.value, b.value)
Base.hash(a::AlgebraicRoot, h::UInt) = hash(a.value, h)
Base.show(io::IO, a::AlgebraicRoot) = show(io, a.value)

@syms Root(x::AlgebraicRoot)

to_symb(t::Number) = t

function to_symb(t::Rational)
    if isone(denominator(t))
        return numerator(t)
    else
        return t
    end
end

to_symb(t::QQFieldElem) = to_symb(Rational(t))

# `simplify` narrows a radicand to a machine integer, whose `sqrt` generated code
# evaluates in `Float64` whatever the precision of its input. A `BigInt` one keeps it.
function widen_radicands(ex)
    SymbolicUtils.iscall(ex) || return ex
    op, args = SymbolicUtils.operation(ex), SymbolicUtils.arguments(ex)
    op === sqrt && return SymbolicUtils.term(sqrt, big(SymbolicUtils.unwrap_const(only(args))))
    return op(map(widen_radicands, args)...)
end

exact_sqrt(y) = widen_radicands(SymbolicUtils.simplify(SymbolicUtils.term(sqrt, y)))

function to_symb(t::QQBarFieldElem)
    if degree(t) == 1
        return to_symb(Rational{BigInt}(t))
    end
    kx, _ = polynomial_ring(Nemo.QQ, :x)
    f = minpoly(kx, t)
    if degree(f) == 2 && iszero(coeff(f, 1))
        y = to_symb(-coeff(f, 0) // coeff(f, 2))
        if y >= 0
            term_sqrt = exact_sqrt(y)
            if t == maximum(conjugates(t))
                return term_sqrt
            else
                return -term_sqrt
            end
        else
            term_sqrt = exact_sqrt(-y)
            if imag(t) == maximum(imag.(conjugates(t)))
                return term_sqrt * im
            else
                return -term_sqrt * im
            end
        end
    elseif degree(f) == 2 # coeff(f,1)!=0
        s = coeff(f, 1) // (2 * coeff(f, 2))
        return to_symb(t + s) - to_symb(s)
    else
        return Root(AlgebraicRoot(t))
    end
end

function height(K::F) where {F <: AbstractAlgebra.Field}
    return 0
end

function height(K::F) where
    {T <: FieldElement, P <: PolyRingElem{T}, F <: FracField{P}}
    return height(base_ring(base_ring(K))) + 1
end

function height(R::P) where
    {T <: FieldElement, P <: PolyRing{T}}
    return height(base_ring(R)) + 1
end

subst_tower(t::Number, subs::Vector, h::Int = 0) = to_symb(t)

subst_tower(t::QQFieldElem, subs::Vector, h::Int = 0) = to_symb(t)

subst_tower(t::QQBarFieldElem, subs::Vector, h::Int = 0) = to_symb(t)

function convolution(a::Vector{T}, b::Vector{T}, s::Int; output_size::Int = 0) where {T <: RingElement}
    @assert s == 1 || s == -1
    m = length(a)
    n = length(b)
    if m == 0 && n == 0
        return T[]
    end
    R = m != 0 ? parent(a[1]) : parent(b[1])
    c = zero_array(R, output_size <= 0 ? max(m, n) : output_size)
    for t in (s == +1 ? 0 : 1):(m - 1)
        for k in 1:min(m - t, n)
            c[t + 1] += a[k + t] * b[k]
        end
    end
    for t in 1:(n - 1)
        for k in 1:min(m, n - t)
            c[t + 1] += s * a[k] * b[k + t]
        end
    end
    return c
end

function tan2sincos(f::K, arg::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, vars::Vector, h::Int = 0) where
    {T <: FieldElement, P <: PolyRingElem{T}, K <: FracElem{P}}
    # This function transforms a Nemo/AbstractAlgebra rational function with
    # variable t representing tan(arg) to a SymbolicUtils expression which is
    # a quotient in which both numerator and denominator are linear combinations
    # of expressions of the form cos(2*j*arg) or sin(2*j*arg) where j is an integer >=0.
    ps, qs, rs, ss = tan_fourier_coefficients(f)

    arg2 = 2 * arg
    num = subst_tower(ps[1], vars, h - 1)
    for j in 2:length(ps)
        num += subst_tower(ps[j], vars, h - 1) * cos((j - 1) * arg2)
    end
    for j in 2:length(qs)
        num += subst_tower(qs[j], vars, h - 1) * sin((j - 1) * arg2)
    end
    den = subst_tower(rs[1], vars, h - 1)
    for j in 2:length(rs)
        den += subst_tower(rs[j], vars, h - 1) * cos((j - 1) * arg2)
    end
    for j in 2:length(ss)
        den += subst_tower(ss[j], vars, h - 1) * sin((j - 1) * arg2)
    end
    # `/` not `//`: under SymbolicUtils v4 there is no `//` method for two
    # `BasicSymbolic{SymReal}` operands; `/` produces the same symbolic
    # rational expression.
    return num / den
end

function tan_fourier_coefficients(f::K) where
    {T <: FieldElement, P <: PolyRingElem{T}, K <: FracElem{P}}
    k = base_ring(base_ring(parent(f)))
    kz, I = polynomial_ring(k, :I)
    kI = generic_residue_field(kz, I^2 + 1)[1]
    kIE, E = polynomial_ring(kI, :E)
    # I represents sqrt(-1), E represents exp(2*I*arg), so that t = I*(1-E)//(1+E) represents tan(arg)
    t = I * (1 - E) // (1 + E)
    F = numerator(f)(t) // denominator(f)(t)  # F is f as expression in I and E

    # Compute as = [a_1, a_2,...] and bs, cs, ds similarly, such that
    #      ∑_j a_j*E^j + I*∑_j b_j*E^j
    # F = -----------------------------
    #      ∑_j c_j*E^j + I*∑_j d_j*E^j
    as = [coeff(data(c), 0) for c in coefficients(numerator(F))] # = real(numerator(F))
    bs = [coeff(data(c), 1) for c in coefficients(numerator(F))] # = imag(numerator(F))
    cs = [coeff(data(c), 0) for c in coefficients(denominator(F))] # = real(denominator(F))
    ds = [coeff(data(c), 1) for c in coefficients(denominator(F))] # = real(denominator(F))

    # In the above representation of F we multiply both numerator and denominator with
    # the complex conjugate of the denominator ∑_j c_j*E^(-j) - I*∑_j d_j*E^(-j)
    # and take the real part. We obtain a representation of F of the form
    #             ∑_j p_j*cos(2*j*arg) + ∑_j q_j*sin(2*j*arg)
    # real(F) = ----------------------------------------------
    #             ∑_j r_j*cos(2*j*arg) + ∑_j s_j*sin(2*j*arg)
    N = maximum([length(as), length(bs), length(cs), length(ds)])
    ps = convolution(as, cs, +1, output_size = N) + convolution(bs, ds, +1, output_size = N)
    qs = -convolution(bs, cs, -1, output_size = N) + convolution(as, ds, -1, output_size = N)
    rs = convolution(cs, cs, +1, output_size = N) + convolution(ds, ds, +1, output_size = N)
    ss = 2 * convolution(cs, ds, -1)
    return ps, qs, rs, ss
end

function subst_tower(f::F, vars::Vector, h::Int) where
    {T <: FieldElement, P <: PolyRingElem{T}, F <: FracElem{P}}
    if SymbolicUtils.iscall(vars[h]) && operation(vars[h]) == tan && !isone(denominator(f))
        return tan2sincos(f, arguments(vars[h])[1], vars, h)
    end
    if isone(denominator(f))
        return subst_tower(numerator(f), vars, h)
    else
        return subst_tower(numerator(f), vars, h) / subst_tower(denominator(f), vars, h)
    end
end

function subst_tower(p::P, vars::Vector, h::Int) where
    {T <: FieldElement, P <: PolyRingElem{T}}
    if iszero(p)
        return zero(vars[h])
    end
    cs = [subst_tower(c, vars, h - 1) for c in coefficients(p)]
    if SymbolicUtils.iscall(vars[h]) && operation(vars[h]) == exp
        # Write polynomial in exp(a) as sum_i c_i*exp(i*a) instead sum_i c_i*exp(a)^i
        a = arguments(vars[h])[1]
        return sum([cs[i] * (i == 1 ? 1 : exp((i - 1) * a)) for i in 1:length(cs)])
    else
        return sum([cs[i] * vars[h]^(i - 1) for i in 1:length(cs)])
    end
end

function subst_tower(f::F, vars::Vector) where
    {T <: FieldElement, P <: PolyRingElem{T}, F <: FracElem{P}}
    h = height(parent(f))
    return subst_tower(f, vars, h)
end

function subst_tower(p::P, vars::Vector) where
    {T <: FieldElement, P <: PolyRingElem{T}}
    h = height(parent(p))
    return subst_tower(p, vars, h)
end

function subst_tower(t::IdTerm, subs::Vector, ::Bool = false)
    return subst_tower(t.arg, subs)
end

algebraic_real(a::AlgebraicRoot) = BigFloat(real(Nemo.AcbField(precision(BigFloat))(a.value)))
algebraic_imag(a::AlgebraicRoot) = BigFloat(imag(Nemo.AcbField(precision(BigFloat))(a.value)))
SymbolicUtils.promote_symtype(::typeof(algebraic_real), ::Type{AlgebraicRoot}) = Real
SymbolicUtils.promote_shape(::typeof(algebraic_real), ::SymbolicUtils.ShapeT) = SymbolicUtils.ShapeVecT()
SymbolicUtils.promote_symtype(::typeof(algebraic_imag), ::Type{AlgebraicRoot}) = Real
SymbolicUtils.promote_shape(::typeof(algebraic_imag), ::SymbolicUtils.ShapeT) = SymbolicUtils.ShapeVecT()

function pole_log_primitive(residue::QQBarFieldElem, pole::QQBarFieldElem, x)
    # The exact complex roots are constants in the symbolic expression.
    # Project their components only when evaluating numerically.
    shape = SymbolicUtils.shape(x)
    residue_root, pole_root = AlgebraicRoot(residue), AlgebraicRoot(pole)
    u = SymbolicUtils.term(algebraic_real, residue_root; type = Real, shape)
    y = x - SymbolicUtils.term(algebraic_real, pole_root; type = Real, shape)
    if isreal(pole)
        return u * log(abs(y))
    end
    b = SymbolicUtils.term(algebraic_imag, pole_root; type = Real, shape)
    logarithm = u * log(y^2 + b^2)
    isreal(residue) && return logarithm
    v = SymbolicUtils.term(algebraic_imag, residue_root; type = Real, shape)
    return logarithm - 2v * atan(y / b)
end

function subst_tower(t::FunctionTerm, subs::Vector, real_logs::Bool = false)
    if t.op === pole_log_primitive
        return pole_log_primitive(t.coeff, t.arg, first(subs))
    end
    arg = subst_tower(t.arg, subs)
    real_logs && t.op === log && SymbolicUtils.symtype(arg) <: Real && (arg = abs(arg))
    return subst_tower(t.coeff, subs) * t.op(arg)
end

function subst_tower(ts::Vector{Term}, subs::Vector; real_logs::Bool = false)
    if isempty(ts)
        return 0
    end
    return sum([subst_tower(t, subs, real_logs) for t in ts])
end

# p(tan(angle)) * cos(angle)^2 is -cos(2 * angle) for p = t^2 - 1, giving 2, and
# 1 for p = t^2 + 1, giving `nothing`.
function tangent_log_multiple(p)
    t = gen(parent(p))
    q = divexact(p, leading_coefficient(p))
    q == t^2 + 1 && return nothing
    q == t^2 - 1 && return 2
    throw(NotImplementedError("commensurate tangent logarithm of $p is not supported"))
end

# Refuses increments of one order that cancel between terms by more than a factor of 16,
# unless the primitive's `value` at that point is itself that large.
function check_tangent_increments(increments, value = Nemo.QQ(0))
    total = abs(sum(increments; init = Nemo.QQ(0)))
    sum(abs, increments; init = Nemo.QQ(0)) <= 16 * max(total, abs(value)) ||
        throw(NotImplementedError("commensurate tangent antiderivative has cancelling terms"))
    return
end

# The primitive vanishes at angle = 0 term by term: log|cos| is written with `log1p`
# where |tan| < 1 and cos(2j * angle) - 1 as -2sin(j * angle)^2, so small values are
# not differences. Elsewhere log|cos| keeps tan^2 from overflowing near poles.
function subst_tangent_primitive(terms, subs, D)
    result = zero(first(subs))
    angle = arguments(subs[2])[1]
    BD = BaseDerivation(D)
    isconst_coefficient(c) = isconstant(c, BD)
    rational(c) = c isa Nemo.QQFieldElem ? c : constantize(c, BD)
    # Twice the logarithm: halving it in floating point would round a subnormal tan^2,
    # so the half goes into the exact coefficient.
    function twice_log_abs_cos(k)
        u = tan(k * angle)
        return ifelse(abs(u) < 1, -log1p(u^2), 2 * log(abs(cos(k * angle))))
    end
    # Taylor coefficients at θ = 0 of θ and of θ^2.
    first_order = Nemo.QQFieldElem[]
    second_order = Nemo.QQFieldElem[]
    # The values of the harmonic terms and their derivatives at θ = π / 2period,
    # where `period` is the gcd of the harmonics.
    chart_values = Nemo.QQFieldElem[]
    chart_slopes = Nemo.QQFieldElem[]
    rationals = []
    chart_residue = zero(constant_field(D))
    for term in terms
        iszero(term.arg) && continue
        if height(parent(term.arg)) < 2
            throw(NotImplementedError("commensurate tangent antiderivative has a term outside the tangent extension"))
        elseif term isa IdTerm
            p, q = numerator(term.arg), denominator(term.arg)
            all(isconst_coefficient, Iterators.flatten((coefficients(p), coefficients(q)))) ||
                throw(NotImplementedError("commensurate tangent antiderivative has variable coefficients"))
            push!(rationals, term.arg)
        elseif term.op == log
            p = term.arg
            all(isconst_coefficient, coefficients(p)) ||
                throw(NotImplementedError("commensurate tangent logarithm has variable coefficients"))
            k = tangent_log_multiple(p)
            if k !== nothing
                c = subst_tower(term.coeff, subs) * (1 // 2)
                result += c * twice_log_abs_cos(k)
                push!(second_order, -k^2 * rational(term.coeff) // 2)
            end
            chart_residue += degree(p) * term.coeff
        else
            throw(NotImplementedError("commensurate tangent antiderivative may have a branch discontinuity"))
        end
    end
    if !isempty(rationals)
        f = sum(rationals)
        p, q = numerator(f), denominator(f)
        # Only a trigonometric polynomial in the Fourier basis is evaluated stably.
        degree(p) <= degree(q) &&
            q == leading_coefficient(q) * (1 + gen(parent(q))^2)^(degree(q) ÷ 2) ||
            throw(NotImplementedError("commensurate tangent rational term is not supported"))
        if degree(q) > 0
            # The denominator of a trigonometric polynomial is the constant rs[1].
            ps, qs, rs, _ = tan_fourier_coefficients(f)
            harmonics = [(j, -2 * ps[j + 1] // rs[1], qs[j + 1] // rs[1]) for j in 1:(length(ps) - 1)]
            filter!(((_, a, b),) -> !iszero(a) || !iszero(b), harmonics)
            period = reduce(gcd, first.(harmonics); init = 0)
            for (j, a, b) in harmonics
                result += subst_tower(a, subs, 1) * sin(j * angle)^2 +
                    subst_tower(b, subs, 1) * sin(2j * angle)
                slope = 2j * rational(b)
                push!(first_order, slope)
                push!(second_order, j^2 * rational(a))
                odd = isodd(j ÷ period)
                odd && push!(chart_values, rational(a))
                push!(chart_slopes, odd ? -slope : slope)
            end
        end
    end
    # Cancelling the common cosine powers before substitution removes chart poles.
    if !iszero(chart_residue)
        result -= subst_tower(chart_residue, subs) * (1 // 2) * twice_log_abs_cos(1)
        push!(second_order, rational(chart_residue) // 2)
    end
    # Terms that cancel at θ = 0 or θ = π / 2period lose the primitive's digits there.
    check_tangent_increments(first_order)
    check_tangent_increments(second_order)
    check_tangent_increments(chart_values)
    check_tangent_increments(chart_slopes, sum(chart_values; init = Nemo.QQ(0)))
    return result
end

struct UpdatedArgList <: Exception end

function exact_float_coefficient(node)
    coefficient = SymbolicUtils.unwrap_const(node)
    coefficient isa AbstractFloat || return nothing
    if coefficient isa Union{Float16, Float32, Float64} && isfinite(coefficient)
        return Rational{BigInt}(coefficient)
    end
    throw(NotImplementedError("Risch integration supports only finite Float16, Float32, and Float64 coefficients"))
end

# SymbolicUtils 4.58.4 and later keep a power such as `3^(1//2)` symbolic. The tower has no
# generator for it, so use the float that earlier versions return.
function constant_rational_power(node)
    iscall(node) && operation(node) === (^) || return nothing
    base, exponent = map(unwrap_const, arguments(node))
    base isa Union{Integer, Rational, AbstractFloat} && base > 0 && is_fractional_exponent(exponent) || return nothing
    return base^exponent
end

function exact_integer_value(value)
    value isa Integer && return value
    value isa Rational && isone(denominator(value)) && return numerator(value)
    return nothing
end

function exact_integer_exponent(value)
    n = exact_integer_value(value)
    return n !== nothing && -typemax(Int) <= n <= typemax(Int) ? Int(n) : nothing
end

# A symbolic base keeps the integer type the exponent was written in, since
# SymbolicUtils distributes the power over numeric coefficients in that type.
function exact_integer_power(base, exponent::Int, written::Integer = exponent)
    if base isa Integer
        return exponent < 0 ? (1 // big(base))^(-exponent) : big(base)^exponent
    elseif base isa Rational
        return Rational{BigInt}(base)^exponent
    end
    return base^written
end

written_integer_exponent(value) = value isa Rational ? numerator(value) : value

function is_risch_variable(x::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal})
    SymbolicUtils.issym(x) && return true
    return iscall(x) && SymbolicUtils.default_is_atomic(x)
end

function is_risch_operator_application(node)
    while iscall(node)
        op = operation(node)
        is_field = isdefined(Symbolics, :SymbolicGetproperty) && op isa Symbolics.SymbolicGetproperty
        op === getindex || is_field || return op isa SymbolicUtils.Operator
        node = first(arguments(node))
    end
    return false
end

function same_risch_metadata(a, b)
    ma, mb = metadata(a), metadata(b)
    ma === mb && return true
    for (from, to) in ((ma, mb), (mb, ma))
        from === nothing && continue
        for (key, value) in from
            to !== nothing && haskey(to, key) && to[key] === value || return false
        end
    end
    return true
end

# Built-in arithmetic, elementary functions, array reads and plain symbolic calls generate
# code from their arguments' values alone. Any other operation can have a registered
# code generator that reads annotations from its subtree.
is_inert_risch_operation(op) =
    SymbolicUtils.issym(op) || op === getindex || any(f -> op === f, (+, -, *, /, ^)) ||
    any(f -> op === f, _RISCH_SCALAR_CONSTANT_OPS)

# `visible` marks a subtree that a registered code generator can inspect. Annotations
# outside such subtrees do not change the generated code and are ignored.
function same_risch_atom(a, b, matched = IdDict{Tuple{Any, Any, Bool}, Nothing}(), visible::Bool = false)::Bool
    a === b && return true
    if SymbolicUtils.issym(a) && SymbolicUtils.issym(b)
        return Symbol(a) === Symbol(b) && SymbolicUtils.symtype(a) === SymbolicUtils.symtype(b) &&
            isequal(SymbolicUtils.shape(a), SymbolicUtils.shape(b)) && (!visible || same_risch_metadata(a, b))
    end
    if !iscall(a) || !iscall(b)
        a, b = unwrap_const(a), unwrap_const(b)
        return typeof(a) === typeof(b) && isequal(a, b)
    end
    opa, opb = operation(a), operation(b)
    # An external operator's code generator can inspect the whole subtree.
    (opa isa SymbolicUtils.Operator || opb isa SymbolicUtils.Operator) && return false
    (opa === opb || (SymbolicUtils.issym(opa) && same_risch_atom(opa, opb, matched, true))) &&
        SymbolicUtils.symtype(a) === SymbolicUtils.symtype(b) &&
        isequal(SymbolicUtils.shape(a), SymbolicUtils.shape(b)) && SymbolicUtils.isterm(a) == SymbolicUtils.isterm(b) || return false
    visible |= !is_inert_risch_operation(opa)
    pair = (a, b, visible)
    haskey(matched, pair) && return true
    aa, bb = arguments(a), arguments(b)
    length(aa) == length(bb) || return false
    (!visible || same_risch_metadata(a, b)) || return false
    all(i -> same_risch_atom(aa[i], bb[i], matched, visible), eachindex(aa)) || return false
    matched[pair] = nothing
    return true
end

function has_distinct_risch_atom(
        node, x, seen = IdDict{Any, Nothing}(), matched = IdDict{Tuple{Any, Any, Bool}, Nothing}()
    )::Bool
    (iscall(node) || SymbolicUtils.issym(node)) || return false
    haskey(seen, node) && return false
    seen[node] = nothing
    SymbolicUtils.issym(node) && return false
    is_risch_variable(node) && return !same_risch_atom(node, x, matched)
    return any(arg -> has_distinct_risch_atom(arg, x, seen, matched), arguments(node))
end

is_fractional_exponent(n) = n isa Rational && !isone(denominator(n))

function contains_fractional_power(node)
    iscall(node) || return false
    op, args = operation(node), arguments(node)
    if op === (^)
        is_fractional_exponent(unwrap_const(args[2])) && return true
    end
    return op in (+, *, /, ^) && any(contains_fractional_power, args)
end

function branch_preserving_power(base, exponent)
    is_fractional_exponent(exponent) && return SymbolicUtils.term(^, base, exponent)
    n = numerator(exponent)
    if iscall(base) && operation(base) === (^)
        radicand, inner_power = arguments(base)
        p = unwrap_const(inner_power)
        if is_fractional_exponent(p)
            combined = big(p) * n
            # An integer outer power can cancel the root entirely. Leave a
            # remaining fractional power intact rather than distributing it.
            isone(denominator(combined)) &&
                return branch_preserving_power(radicand, numerator(combined))
        end
    end
    contains_fractional_power(base) && return SymbolicUtils.term(^, base, n)
    return base^n
end

function preserve_fractional_power_term(T, op, args, metadata)
    if op === (^)
        base, power = args
        p = unwrap_const(power)
        if p isa Union{Integer, Rational} && (is_fractional_exponent(p) || contains_fractional_power(base))
            return branch_preserving_power(base, p)
        end
    end
    if op in (+, *, /, ^) && any(contains_fractional_power, args)
        # Canonical arithmetic can distribute the exponent over the radicand.
        return SymbolicUtils.term(op, args...)
    end
    return maketerm(T, op, args, metadata)
end

# `log(exp(u)) == u` for real `u` and `exp(c * log(u)) == u^c` for rational `c`.
# Collapsing them first keeps the tower free of the hidden algebraic
# dependency that the structure theorems would otherwise reject.
function collapse_log_exp(node)
    iscall(node) || return nothing
    op = operation(node)
    op === log || op === exp || return nothing
    arg = only(arguments(node))
    if op === log
        if iscall(arg) && operation(arg) === exp && !has_complex_constant(arg)
            return only(arguments(arg))
        end
        return nothing
    end
    iscall(arg) && operation(arg) === log && return only(arguments(arg))
    SymbolicUtils.ismul(arg) || return nothing
    factors = arguments(arg)
    length(factors) == 2 || return nothing
    c, l = factors
    SymbolicUtils.isconst(c) && iscall(l) && operation(l) === log && length(arguments(l)) == 1 || return nothing
    c = SymbolicUtils.unwrap_const(c)
    c isa Union{Integer, Rational} || return nothing
    return branch_preserving_power(only(arguments(l)), c)
end

const _RISCH_CALLBACK_FLOAT = Union{Float16, Float32, Float64, BigFloat}

function callback_log_exp_value(op, args)
    (op === log || op === exp) && length(args) == 1 || return nothing
    inner = only(args)
    iscall(inner) && operation(inner) === (op === log ? exp : log) || return nothing
    length(arguments(inner)) == 1 && metadata(inner) === nothing || return nothing
    value = only(arguments(inner))
    # On their common real domain, both functions preserve these floating types.
    SymbolicUtils.symtype(value) <: _RISCH_CALLBACK_FLOAT || return nothing
    return value
end

function collapse_callback_argument(node, cache)
    iscall(node) || return node
    return get!(cache, node) do
        type = SymbolicUtils.symtype(node)
        shape = SymbolicUtils.shape(node)
        type <: Real && shape isa AbstractVector && isempty(shape) || return node
        op = operation(node)
        (SymbolicUtils.issym(op) || op in (+, -, *, /, ^) || op in _RISCH_SCALAR_CONSTANT_OPS) || return node
        args = arguments(node)
        rewritten = map(arg -> collapse_callback_argument(arg, cache), args)
        meta = metadata(node)
        if meta === nothing
            value = callback_log_exp_value(op, rewritten)
            if value !== nothing && SymbolicUtils.symtype(value) <: type && isequal(SymbolicUtils.shape(value), shape)
                return value
            end
        end
        all(i -> args[i] === rewritten[i], eachindex(args)) && return node
        if SymbolicUtils.isterm(node)
            return SymbolicUtils.Term{SymbolicUtils.SymReal}(op, rewritten; type, shape, metadata = meta)
        end
        result = maketerm(typeof(node), op, rewritten, meta; type)
        result_type = SymbolicUtils.symtype(result)
        iscall(result) && result_type <: type && isequal(SymbolicUtils.shape(result), shape) &&
            isequal(metadata(result), meta) || return node
        if op === (/)
            # Keep the original division domain when its operands simplify.
            return operation(result) === op && all(i -> arguments(result)[i] === rewritten[i], eachindex(args)) ? result : node
        end
        operation(result) === op && length(arguments(result)) == length(args) && return result
        # Canonical addition can collect equal terms, as in t + t becoming 2t.
        op === (+) && length(args) == 2 && rewritten[1] === rewritten[2] &&
            SymbolicUtils.ismul(result) && result_type <: _RISCH_CALLBACK_FLOAT &&
            SymbolicUtils.symtype(rewritten[1]) === result_type && return result
        return node
    end
end

function collapse_scalar_log_exp(node, callback_cache)
    iscall(node) || return nothing
    if SymbolicUtils.issym(operation(node)) && SymbolicUtils.symtype(node) <: Real
        return collapse_callback_argument(node, callback_cache)
    end
    return collapse_log_exp(node)
end

function has_complex_constant(node)
    SymbolicUtils.isconst(node) && return SymbolicUtils.unwrap_const(node) isa Complex
    node isa Complex && return true
    iscall(node) || return false
    return any(has_complex_constant, arguments(node))
end

function collect_symbol_names!(
        names::Set{Symbol}, expr, seen::IdDict{Any, Nothing} = IdDict{Any, Nothing}()
    )
    expr = SymbolicUtils.unwrap_const(expr)
    if SymbolicUtils.issym(expr)
        push!(names, Symbol(expr))
    elseif SymbolicUtils.iscall(expr)
        haskey(seen, expr) && return names
        seen[expr] = nothing
        op = operation(expr)
        if SymbolicUtils.issym(op)
            push!(names, Symbol(op))
        end
        for arg in arguments(expr)
            collect_symbol_names!(names, arg, seen)
        end
    end
    return names
end

function reserved_symbol_names(f, vars)
    names = Set{Symbol}()
    seen = IdDict{Any, Nothing}()
    for v in vars
        collect_symbol_names!(names, v, seen)
    end
    collect_symbol_names!(names, f, seen)
    return names
end

function fresh_tower_symbol!(used_names::Set{Symbol}, start::Int = 1)
    k = start
    while true
        name = Symbol(:t, k)
        if !(name in used_names)
            push!(used_names, name)
            return name
        end
        k += 1
    end
    return
end

function analyze_expr(f, x::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}; merged_tangents = Ref(false))
    tanArgs = (; angles = Any[], merged = merged_tangents)
    expArgs = []
    reserved_names = reserved_symbol_names(f, (x,))
    restart = true
    while restart
        funs = Any[x]
        vars = SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}[x]
        args = Any[x]
        used_names = copy(reserved_names)
        memo = IdDict{Any, Any}()
        try
            p = analyze_expr(f, funs, vars, args, tanArgs, expArgs, used_names, memo)
            return p, funs, vars, args
        catch e
            if e isa UpdatedArgList
                restart = true
            else
                rethrow(e)
            end
        end
    end
    return
end

function analyze_expr(
        f::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, funs::Vector, vars::Vector{SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}},
        args::Vector, tanArgs, expArgs::Vector, used_names::Set{Symbol} = reserved_symbol_names(f, vars),
        memo::IdDict{Any, Any} = IdDict{Any, Any}()
    )
    # Handle pure symbols
    if SymbolicUtils.issym(f)
        if hash(f) != hash(funs[1])
            throw(NotImplementedError("integrand contains unsupported symbol $f different from the integration variable $(funs[1])"))
        end
        return f
    end

    cached = get(memo, f, nothing)
    cached !== nothing && return cached

    # For non-symbols, dispatch based on operation. No catch-all here on
    # purpose: domain limits are raised explicitly as `NotImplementedError`
    # at the right point; everything else (MethodError/TypeError/...) is a
    # bug and should surface as itself rather than be re-wrapped as
    # "unsupported expression", which makes upstream API breakage look like
    # a coverage gap.
    op = operation(f)
    if op in (+, *, /)
        # Handle Add, Mul, Div operations
        as = [SymbolicUtils.unwrap_const(x) for x in arguments(f)]
        ps = [analyze_expr(a, funs, vars, args, tanArgs, expArgs, used_names, memo) for a in as]
        res = op(ps...)
        memo[f] = res
        return res
    elseif op == (^)
        # Handle Pow operations
        as = [SymbolicUtils.unwrap_const(x) for x in arguments(f)]
        p1 = analyze_expr(as[1], funs, vars, args, tanArgs, expArgs, used_names, memo)
        p2 = analyze_expr(as[2], funs, vars, args, tanArgs, expArgs, used_names, memo)
        float_exponent = exact_float_coefficient(p2)
        exponent = exact_integer_exponent(something(float_exponent, p2))
        if exponent !== nothing
            base = something(exact_float_coefficient(p1), p1)
            written = float_exponent === nothing ? written_integer_exponent(p2) : exponent
            res = exact_integer_power(base, exponent, written)
            memo[f] = res
            return res
        elseif isa(p2, Number)
            throw(NotImplementedError("integrand contains power with unsupported exponent $p2"))
        end
        throw(NotImplementedError("integrand contains power with unsupported exponent $p2"))
    elseif op == exp
        # Handle exp function
        a = arguments(f)[1]
        i = findfirst(x -> is_rational_multiple(a, x), expArgs)
        n = 1
        if i === nothing
            push!(expArgs, a)
        else
            n, d = commensurate_order(rational_multiple(a, expArgs[i]))
            if d != 1
                expArgs[i] = 1 // d * expArgs[i]
                throw(UpdatedArgList())
            end
        end
        if n != 1
            f_new = exp(expArgs[i])^n
            res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
            memo[f] = res
            return res
        end
        # Continue to general function handling below
    elseif op == tan
        # Handle tan function
        a = arguments(f)[1]
        i = findfirst(x -> is_rational_multiple(a, x), tanArgs.angles)
        n = 1
        if i === nothing
            push!(tanArgs.angles, a)
        else
            n, d = commensurate_order(rational_multiple(a, tanArgs.angles[i]))
            if d != 1
                tanArgs.angles[i] = divide_tangent_argument(tanArgs.angles[i], d)
                throw(UpdatedArgList())
            end
        end
        if n != 1
            tanArgs.merged[] = true
            f_new = tan_nx(n, tanArgs.angles[i])
            res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
            memo[f] = res
            return res
        end
        # Continue to general function handling below
    elseif op == sinh
        # Transform sinh to exponentials
        a = arguments(f)[1]
        f_new = 1 // 2 * (exp(a) - 1 / exp(a))
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == cosh
        # Transform cosh to exponentials
        a = arguments(f)[1]
        f_new = 1 // 2 * (exp(a) + 1 / exp(a))
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == csch # 1/sinh
        a = arguments(f)[1]
        f_new = 2 / (exp(a) - 1 / exp(a))
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == sech
        a = arguments(f)[1]
        f_new = 2 / (exp(a) + 1 / exp(a))
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == tanh
        a = arguments(f)[1]
        f_new = (exp(a) - 1 / exp(a)) / (exp(a) + 1 / exp(a))
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == coth
        a = arguments(f)[1]
        f_new = (exp(a) + 1 / exp(a)) / (exp(a) - 1 / exp(a))
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == sin # transform to half angle format
        t = tan(divide_tangent_argument(arguments(f)[1], 2))
        f_new = 2 * t / (1 + t^2)
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == cos
        t = tan(divide_tangent_argument(arguments(f)[1], 2))
        f_new = (1 - t^2) / (1 + t^2)
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == csc # 1/sin
        t = tan(divide_tangent_argument(arguments(f)[1], 2))
        f_new = 1 // 2 * (1 + t^2) / t
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == sec # 1/cos
        t = tan(divide_tangent_argument(arguments(f)[1], 2))
        f_new = (1 + t^2) / (1 - t^2)
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    elseif op == cot
        a = arguments(f)[1]
        f_new = 1 / tan(a)
        res = analyze_expr(f_new, funs, vars, args, tanArgs, expArgs, used_names, memo)
        memo[f] = res
        return res
    end

    # General function handling for transcendental functions retained in the tower
    i = findfirst(x -> isequal(x, f), funs)
    if i !== nothing
        memo[f] = vars[i]
        return vars[i]
    end
    if op == atan && length(arguments(f)) == 2
        u, v = arguments(f)
        v = SymbolicUtils.unwrap_const(v)
        v isa Number && isone(v) || has_unary_atan_derivative(u, v, funs[1]) ||
            throw(NotImplementedError("integrand contains unsupported two-argument atan"))
    end
    # A tuple, because `in(::BasicSymbolic, ::Vector)` builds a symbolic expression.
    op in (exp, log, atan, acot, tan) ||
        throw(NotImplementedError("integrand contains unsupported function $op"))
    a = arguments(f)[1]
    SymbolicUtils.isconst(a) &&
        throw(NotImplementedError("integrand contains unsupported $op of a constant"))
    p = analyze_expr(a, funs, vars, args, tanArgs, expArgs, used_names, memo)
    tname = fresh_tower_symbol!(used_names, length(vars))
    t = SymbolicUtils.Sym{SymbolicUtils.SymReal}(tname; type = Real)
    push!(funs, f)
    push!(vars, t)
    push!(args, p)
    memo[f] = t
    return t
end

function analyze_expr(f::Number, funs::Vector, vars::Vector{SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}}, args::Vector, tanArgs, expArgs::Vector, used_names::Set{Symbol} = Set{Symbol}(), memo = nothing)
    # TODO distinguish types of number (rational, real,  complex, etc. )
    return f
end

# Commented out - these types don't exist in SymbolicUtils 3.x, handled by generic method above
# function analyze_expr(f::Union{SymbolicUtils.Add, SymbolicUtils.Mul, SymbolicUtils.Div}, funs::Vector,
#                       vars::Vector{SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}}, args::Vector, tanArgs::Vector, expArgs::Vector)
#     as = arguments(f)
#     ps = [analyze_expr(a, funs, vars, args, tanArgs, expArgs) for a in as]
#     operation(f)(ps...) # apply f
# end

# Commented out - SymbolicUtils.Pow doesn't exist in SymbolicUtils 3.x, handled by generic method above
# function analyze_expr(f::SymbolicUtils.Pow, funs::Vector, vars::Vector{SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}}, args::Vector, tanArgs::Vector, expArgs::Vector)
#     as = arguments(f)
#     p1 = analyze_expr(as[1], funs, vars, args, tanArgs, expArgs)
#     p2 = analyze_expr(as[2], funs, vars, args, tanArgs, expArgs)
#     if isa(p2, Integer)
#         return p1^p2
#     elseif isa(p2, Number)
#         throw(NotImplementedError("integrand contains power with unsupported exponent $p2"))
#     end
#     exp(p2*log(p1))
# end

function _is_proven_pure_atan2_op(op)
    SymbolicUtils.issym(op) && return true
    return any(allowed -> op === allowed, (+, -, *, /, ^, //, identity, getindex)) ||
        any(allowed -> op === allowed, _RISCH_SCALAR_CONSTANT_OPS)
end

function atom_x_dependence(node, x, seen::IdDict{Any, Symbol})::Symbol
    raw = SymbolicUtils.unwrap_const(SymbolicUtils.unwrap(node))
    raw isa Number && !(raw isa SymbolicUtils.BasicSymbolic) && return :independent
    cached = get(seen, raw, :unseen)
    cached !== :unseen && return cached
    if raw === x || ((SymbolicUtils.issym(raw) || !SymbolicUtils.issym(x)) && isequal(raw, x))
        seen[raw] = :dependent
        return :dependent
    end
    if SymbolicUtils.issym(raw)
        seen[raw] = :independent
        return :independent
    end
    if iscall(raw)
        op = operation(raw)
        if !_is_proven_pure_atan2_op(op)
            seen[raw] = :opaque
            return :opaque
        end
        dependent = SymbolicUtils.issym(op) && (op === x || isequal(op, x))
        for arg in arguments(raw)
            status = atom_x_dependence(arg, x, seen)
            if status === :opaque
                seen[raw] = :opaque
                return :opaque
            end
            status === :dependent && (dependent = true)
        end
        status = dependent ? :dependent : :independent
        seen[raw] = status
        return status
    end
    seen[raw] = :opaque
    return :opaque
end

function is_certified_positive(f, pos_memo = IdDict{Any, Bool}())
    f = SymbolicUtils.unwrap_const(f)
    iscall(f) && operation(f) === (+) || return false
    return get!(pos_memo, f) do
        positive(c) = c isa Union{Integer, Rational, AbstractFloat} && isfinite(c) && c > 0
        nonneg_memo = IdDict{Any, Bool}()
        function nonnegative(t)
            t = SymbolicUtils.unwrap_const(t)
            positive(t) && return true
            iscall(t) || return false
            return get!(nonneg_memo, t) do
                op, as = operation(t), arguments(t)
                op === (*) && return all(nonnegative, as)
                op === (^) && length(as) == 2 || return false
                n = SymbolicUtils.unwrap_const(as[2])
                return n isa Integer && !(n isa Bool) && n > 0 && iseven(n)
            end
        end
        terms = arguments(f)
        return all(nonnegative, terms) && any(t -> positive(SymbolicUtils.unwrap_const(t)), terms)
    end
end

function collect_atan2_atoms!(f, atoms::Dict{Any, Int}, seen::IdDict{Any, Nothing}, pos_memo::IdDict{Any, Bool})
    f = SymbolicUtils.unwrap_const(f)
    if f isa Union{Integer, Rational, AbstractFloat}
        isfinite(f) || throw(NotImplementedError("integrand contains non-finite number $f"))
        exact_float_coefficient(f)
        return nothing
    end
    haskey(seen, f) && return nothing
    seen[f] = nothing
    if iscall(f)
        op, as = operation(f), arguments(f)
        if (op === (+) || op === (*)) && !isempty(as)
            for a in as
                collect_atan2_atoms!(a, atoms, seen, pos_memo)
            end
            return nothing
        elseif op === (/) && length(as) == 2
            collect_atan2_atoms!(as[1], atoms, seen, pos_memo)
            collect_atan2_atoms!(as[2], atoms, seen, pos_memo)
            return nothing
        elseif op === (^) && length(as) == 2
            n = SymbolicUtils.unwrap_const(as[2])
            if n isa Integer && !(n isa Bool)
                collect_atan2_atoms!(as[1], atoms, seen, pos_memo)
                return nothing
            end
        elseif op === abs && length(as) == 1 && is_certified_positive(as[1], pos_memo)
            collect_atan2_atoms!(as[1], atoms, seen, pos_memo)
            return nothing
        end
    end
    f isa Irrational || (f isa SymbolicUtils.BasicSymbolic && SymbolicUtils.symtype(f) <: Real) ||
        throw(NotImplementedError("integrand contains unsupported constant $f"))
    get!(atoms, f, length(atoms) + 1)
    return nothing
end

function eval_atan2_operand(f, atoms, R, gs, one_R, memo, pos_memo)
    f = SymbolicUtils.unwrap_const(f)
    if f isa Union{Integer, Rational, AbstractFloat}
        q = Nemo.QQ(Rational{BigInt}(something(exact_float_coefficient(f), f)))
        return R(q) // one_R
    end
    cached = get(memo, f, nothing)
    cached !== nothing && return cached
    if iscall(f)
        op, as = operation(f), arguments(f)
        if (op === (+) || op === (*)) && !isempty(as)
            acc = eval_atan2_operand(as[1], atoms, R, gs, one_R, memo, pos_memo)
            for i in 2:length(as)
                term = eval_atan2_operand(as[i], atoms, R, gs, one_R, memo, pos_memo)
                acc = op === (+) ? acc + term : acc * term
            end
            memo[f] = acc
            return acc
        elseif op === (/) && length(as) == 2
            num = eval_atan2_operand(as[1], atoms, R, gs, one_R, memo, pos_memo)
            den = eval_atan2_operand(as[2], atoms, R, gs, one_R, memo, pos_memo)
            val = divide_operands(num, den)
            memo[f] = val
            return val
        elseif op === (^) && length(as) == 2
            n = SymbolicUtils.unwrap_const(as[2])
            if n isa Integer && !(n isa Bool)
                base = eval_atan2_operand(as[1], atoms, R, gs, one_R, memo, pos_memo)
                val = n >= 0 ? base^n : divide_operands(one_R // one_R, base^(-n))
                memo[f] = val
                return val
            end
        elseif op === abs && length(as) == 1 && is_certified_positive(as[1], pos_memo)
            val = eval_atan2_operand(as[1], atoms, R, gs, one_R, memo, pos_memo)
            memo[f] = val
            return val
        end
    end
    val = gs[atoms[f]] // one_R
    memo[f] = val
    return val
end

function divide_operands(num, den)
    iszero(den) && throw(NotImplementedError("integrand contains a division by zero"))
    return num // den
end

# Whether `atan(u, v)` provably has the derivative of `atan(u)` with respect to
# `x`: `v == -u^2` or `u*(1 - v)/(v + u^2)` is free of `x`.
function has_unary_atan_derivative(u, v, x)
    SymbolicUtils.unwrap_const(u) isa Number && return false
    atoms = Dict{Any, Int}()
    seen = IdDict{Any, Nothing}()
    pos_memo = IdDict{Any, Bool}()
    collect_atan2_atoms!(u, atoms, seen, pos_memo)
    collect_atan2_atoms!(v, atoms, seen, pos_memo)
    isempty(atoms) && return false
    dep_seen = IdDict{Any, Symbol}()
    dependent = Int[]
    for (atom, i) in atoms
        status = atom_x_dependence(atom, x, dep_seen)
        status === :opaque && return false
        status === :dependent && push!(dependent, i)
    end
    isempty(dependent) && return false
    R, gs = polynomial_ring(Nemo.QQ, [Symbol(:z, i) for i in 1:length(atoms)])
    one_R = one(R)
    eval_memo = IdDict{Any, typeof(one_R // one_R)}()
    a = eval_atan2_operand(u, atoms, R, gs, one_R, eval_memo, pos_memo)
    b = eval_atan2_operand(v, atoms, R, gs, one_R, eval_memo, pos_memo)
    is_constant(q) = all(i -> degree(numerator(q), i) <= 0 && degree(denominator(q), i) <= 0, dependent)
    is_constant(a) && return false
    iszero(b + a^2) && return true
    return is_constant(a * (1 - b) // (b + a^2))
end

function rational_multiple(a, b)
    q = SymbolicUtils.unwrap_const(SymbolicUtils.simplify(a / b))
    q isa Integer || q isa Rational || error("not a rational multiple")
    return q
end

is_rational_multiple(a, b) = try
    rational_multiple(a, b)
    true
catch
    false
end

function divide_tangent_argument(a, divisor::Integer)
    coefficient = 1
    angle = a
    if SymbolicUtils.ismul(a)
        factors = arguments(a)
        scale = SymbolicUtils.unwrap_const(first(factors))
        if scale isa Union{Integer, Rational}
            coefficient = scale
            angle = prod(Iterators.drop(factors, 1))
        end
    end
    # Keep unsigned angles in signed arithmetic when the half-angle formula subtracts terms.
    quotient = try
        Rational{Int}(coefficient) // Int(divisor)
    catch e
        e isa Union{OverflowError, InexactError} || rethrow()
        big(coefficient) // big(divisor)
    end
    return quotient * angle
end

function commensurate_order(ratio)
    n, d = numerator(ratio), denominator(ratio)
    # Check before refinement and on every restart. Tangent multiples expand in
    # the frontend, and exponential powers become dense in the tower.
    max_order = 64
    -max_order <= n <= max_order && 1 <= d <= max_order ||
        throw(NotImplementedError("commensurate argument order exceeds $max_order"))
    return Int(n), Int(d)
end

function tan_nx(n::Integer, x)
    sign_n = sign(n)
    n = abs(n)
    a = zero(x)
    s = +1
    for k in 1:2:n
        a += s * binomial(big(n), k) * tan(x)^k
        s = -s
    end
    b = zero(x)
    s = +1
    for k in 0:2:n
        b += s * binomial(big(n), k) * tan(x)^k
        s = -s
    end
    return sign_n * a / b
end

function transform_symtree_to_mpoly(f::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, vars::Vector, vars_mpoly::Vector)
    # Handle pure symbols
    if SymbolicUtils.issym(f)
        i = findfirst(x -> hash(x) == hash(f), vars)
        @assert i !== nothing
        return vars_mpoly[i]
    end

    # For non-symbols, dispatch based on operation
    op = operation(f)
    if op == (+)
        # Handle Add operations
        return sum([transform_symtree_to_mpoly(SymbolicUtils.unwrap_const(a), vars, vars_mpoly) for a in arguments(f)])
    elseif op == (*)
        # Handle Mul operations
        return prod([transform_symtree_to_mpoly(SymbolicUtils.unwrap_const(a), vars, vars_mpoly) for a in arguments(f)])
    elseif op == (/)
        # Handle Div operations
        as = [SymbolicUtils.unwrap_const(x) for x in arguments(f)]
        return transform_symtree_to_mpoly(as[1], vars, vars_mpoly) // transform_symtree_to_mpoly(as[2], vars, vars_mpoly)
    elseif op == (^)
        # Handle Pow operations
        as = [SymbolicUtils.unwrap_const(x) for x in arguments(f)]
        exponent = exact_integer_exponent(something(exact_float_coefficient(as[2]), as[2]))
        @assert exponent !== nothing
        base = transform_symtree_to_mpoly(as[1], vars, vars_mpoly)
        if base isa Union{Integer, Rational}
            return exact_integer_power(base, exponent)
        elseif exponent >= 0
            return base^exponent
        else
            return 1 // base^(-exponent)
        end
    else
        error("Unsupported operation: $op in transform_symtree_to_mpoly")
    end
end

# Hash-consing can return a cached node with the float coefficient in place of a rebuilt exact one.
transform_symtree_to_mpoly(f::Number, vars::Vector, vars_mpoly::Vector) = something(exact_float_coefficient(f), f)

(F::QQBarField)(x::Rational) = F(Nemo.QQ(x))
Base.promote(x::QQFieldElem, y::MPolyRingElem{Nemo.QQBarFieldElem}) = promote(algebraic_closure(Nemo.QQ)(x), y)
Base.promote(x::MPolyRingElem{Nemo.QQBarFieldElem}, y::QQFieldElem) = promote(x, algebraic_closure(Nemo.QQ)(y))

# Old type-specific methods commented out - these types don't exist in SymbolicUtils 3.x
# transform_symtree_to_mpoly(f::SymbolicUtils.Add, vars::Vector, vars_mpoly::Vector) =
#     sum([transform_symtree_to_mpoly(a, vars, vars_mpoly) for a in arguments(f)])
#
# transform_symtree_to_mpoly(f::SymbolicUtils.Mul, vars::Vector, vars_mpoly::Vector) =
#     prod([transform_symtree_to_mpoly(a, vars, vars_mpoly) for a in arguments(f)])
#
# function transform_symtree_to_mpoly(f::SymbolicUtils.Div, vars::Vector, vars_mpoly::Vector)
#     as = arguments(f)
#     transform_symtree_to_mpoly(as[1], vars, vars_mpoly)//transform_symtree_to_mpoly(as[2], vars, vars_mpoly)
# end
#
# function transform_symtree_to_mpoly(f::SymbolicUtils.Pow, vars::Vector, vars_mpoly::Vector)
#     as = arguments(f)
#     @assert isa(as[2], Integer)
#     if as[2]>=0
#         return transform_symtree_to_mpoly(as[1], vars, vars_mpoly)^as[2]
#     else
#         return 1//transform_symtree_to_mpoly(as[1], vars, vars_mpoly)^(-as[2])
#     end
# end


function TowerOfDifferentialFields(terms::Vector{Term})
    n = length(terms)
    MF = parent(terms[1].arg)
    MR = base_ring(MF)
    nvars(MR) == n || error("number of args must be number of variables")
    syms = symbols(MR)
    K = base_ring(MR)
    gs = Any[zero(K) for i in 1:n]
    Kt, gs[1] = polynomial_ring(K, syms[1])
    D = BasicDerivation(Kt)
    K = fraction_field(Kt)
    for i in 2:n
        f = transform_mpoly_to_tower(terms[i].arg, gs) # needs old gs
        Kt, gs[i] = polynomial_ring(K, syms[i])
        t = gs[i]

        op = terms[i].op
        if op == exp
            H = t * D(f)
        elseif op == log
            H = D(f) // f + 0 * t
        elseif op == tan
            H = (t^2 + 1) * D(f)
        elseif op == atan
            H = D(f) // (f^2 + 1) + 0 * t
        elseif op == acot
            H = -D(f) // (f^2 + 1) + 0 * t
        else
            @assert false # never reach this point
        end

        if op == log || op == atan || op == acot
            # Check condition of Theorem 5.1.1
            u, ρ = InFieldDerivative(constant_coefficient(H), D)
            if ρ > 0
                #TODO: For this case there is always a remedy
                throw(NotImplementedError("integrand seems to contain logarithms with hidden algebraic dependency"))
            end
        elseif op == exp
            # Check condition of Theorem 5.1.2
            m, u, ρ = InFieldLogarithmicDerivativeOfRadical(coeff(H, 1), D)
            if ρ > 0
                #TODO: For this case there is a remedy if m=1 or m=-1
                throw(NotImplementedError("integrand seems to contain exponentials with hidden algebraic dependency"))
            end
        elseif op == tan
            # Check condition of Theorem 5.10.1
            _, I, DI = Complexify(K, D)
            η = I * constant_coefficient(divexact(H, t^2 + 1))
            m, u, ρ = InFieldLogarithmicDerivativeOfRadical(η, DI)
            if ρ > 0
                #TODO: For this case there is a remedy if m=1 or m=-1
                throw(NotImplementedError("integrand seems to contain trigonometric functions with hidden algebraic dependency"))
            end
        else
            @assert false # never reach this point
        end

        D = ExtensionDerivation(Kt, D, H)
        K = fraction_field(Kt)
    end
    return K, gs, D
end


SymbolicUtils.@syms ∫(::Any, ::Any)::Real

_risch_widen(c::Union{Int8, Int16, Int32}) = Int(c)
_risch_widen(c::Rational{<:Union{Int8, Int16, Int32}}) = Rational{Int}(c)
_risch_widen(c) = c

function _risch_numeric_constant(f)
    # Symbolics represents an irrational constant such as `Num(π)` as `identity(π)`.
    if iscall(f) && operation(f) === identity && length(arguments(f)) == 1
        f = only(arguments(f))
        SymbolicUtils.isconst(f) && unwrap_const(f) isa AbstractIrrational || return nothing
    end
    SymbolicUtils.isconst(f) || return nothing
    c = unwrap_const(f)
    c isa Real && !(c isa Union{Unsigned, Rational{<:Unsigned}}) && isfinite(c) || return nothing
    return _risch_widen(c)
end

"""
    integrate(f, x; kwargs...)

Compute the symbolic integral of expression `f` with respect to variable `x`.

# Arguments
- `f`: Symbolic expression to integrate (Symbolics.Num)
- `x`: Integration variable (Symbolics.Num)

# Keyword Arguments  
- `useQQBar::Bool=false`: Use algebraic closure for root finding
- `catchNotImplementedError::Bool=true`: Catch implementation errors gracefully
- `catchAlgorithmFailedError::Bool=true`: Catch algorithm failures gracefully

# Returns
- Symbolic expression representing the antiderivative (Symbolics.Num)

# Examples
```julia
using SymbolicIntegration, Symbolics
@variables x

# Basic polynomial integration
integrate(x^2, x)  # (1//3)*(x^3)

# Rational function integration
integrate(1/(x^2 + 1), x)  # atan(x)

# Transcendental functions  
integrate(exp(x), x)  # exp(x)
integrate(log(x), x)  # -x + x*log(x)
```
"""
function integrate_risch(f::Symbolics.Num, x::Symbolics.Num; kwargs...)
    # Extract SymbolicUtils expressions from Symbolics.Num wrappers
    result_symbolic = integrate_risch(f.val, x.val; kwargs...)
    # Wrap result back in Symbolics.Num
    return Symbolics.Num(result_symbolic)
end

struct AlgebraicNumbersInvolved <: Exception end

function collect_radicals!(radicals, f, x, extended::Bool, transcendental::Bool)
    f = unwrap_const(f)
    f isa Union{Integer, Rational} && return isfinite(f)
    isequal(f, x) && return true
    extended && f isa typeof(x) && SymbolicUtils.issym(f) && return true
    iscall(f) || return false
    op, args = operation(f), arguments(f)
    if extended && op === cos
        return collect_radicals!(radicals, only(args), x, extended, transcendental)
    end
    if op in (+, *, /)
        return all(arg -> collect_radicals!(radicals, arg, x, extended, transcendental), args)
    end
    exponent = if op === (^)
        value = unwrap_const(args[2])
        degree = exact_integer_exponent(value)
        if degree !== nothing
            extended && !(0 <= degree <= 6) && return false
            return collect_radicals!(radicals, args[1], x, extended, transcendental)
        end
        value
    elseif op === sqrt
        1 // 2
    elseif op === cbrt
        1 // 3
    else
        return transcendental && op in (exp, log, sin, cos, atan) && length(args) == 1 &&
            collect_radicals!(radicals, only(args), x, extended, true)
    end
    radicals === nothing && return false
    exponent isa Rational && isfinite(exponent) || return false
    base = args[1]
    collect_radicals!(nothing, base, x, extended, false) || return false
    radicals[f] = (base, exponent)
    return true
end

# The integrand with integer powers normalized, and the radicals of `x` it contains.
function find_radicals(f, x)
    SymbolicUtils.issym(x) || return nothing
    f = radical_postwalk(f, maketerm) do term
        iscall(term) && operation(term) === (^) || return nothing
        base, power = arguments(term)
        exponent = unwrap_const(power)
        exponent isa Rational && isone(denominator(exponent)) || return nothing
        return base^numerator(exponent)
    end
    radicals = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_radicals!(radicals, f, x, false, false) && !isempty(radicals) || return nothing
    return f, radicals
end

function radical_postwalk(
        rewrite, f::T, rebuild = preserve_fractional_power_term, seen = IdDict{T, T}()
    ) where {T}
    iscall(f) || return f
    return get!(seen, f) do
        args = arguments(f)
        rewritten = nothing
        for i in eachindex(args)
            arg = args[i]
            child = radical_postwalk(rewrite, arg, rebuild, seen)
            child === arg && continue
            rewritten === nothing && (rewritten = copy(args))
            rewritten[i] = child
        end
        node = rewritten === nothing ? f : rebuild(T, operation(f), rewritten, metadata(f))
        return something(rewrite(node), node)
    end
end

function normalize_radical_integer_powers(f)
    return radical_postwalk(f) do term
        iscall(term) && operation(term) === (^) || return nothing
        base, power = arguments(term)
        exponent = unwrap_const(power)
        exponent isa Rational && isone(denominator(exponent)) || return nothing
        return branch_preserving_power(base, exponent)
    end
end

function linear_radical_change(f, x, extended::Bool = false; transcendental::Bool = false)
    SymbolicUtils.issym(x) || return nothing
    f = normalize_radical_integer_powers(f)
    radicals = Dict{typeof(x), Tuple{typeof(x), Rational{BigInt}}}()
    collect_radicals!(radicals, f, x, extended, transcendental) && !isempty(radicals) || return nothing
    radicand, _ = first(values(radicals))
    affine = Symbolics.linear_expansion(radicand, x)
    slope, intercept, linear = affine
    a, b = unwrap_const(slope), unwrap_const(intercept)
    linear && is_affine_coefficient(a, extended) && is_affine_coefficient(b, extended) || return nothing
    a isa Union{Integer, Rational} && iszero(a) && return nothing

    q = foldl(lcm, (denominator(exponent) for (_, exponent) in values(radicals)))
    q <= typemax(Int) || return nothing
    extended && q != 2 && return nothing
    q = Int(q)
    a = a isa Union{Integer, Rational} ? Rational{BigInt}(a) : a
    b = b isa Union{Integer, Rational} ? Rational{BigInt}(b) : b
    # The substitution is simultaneous, so x can also name the new variable.
    replacements = Dict(x => (x^q - b) / a)
    for (radical, (base, exponent)) in radicals
        if !isequal(base, radicand) && !isequal(Symbolics.linear_expansion(base, x), affine)
            return nothing
        end
        power = numerator(q * exponent)
        -typemax(Int) <= power <= typemax(Int) || return nothing
        replacements[radical] = x^Int(power)
    end
    transformed = substitute(f, replacements; fold = Val(true)) * (q / a) * x^(q - 1)

    root = if q == 2
        sqrt(radicand)
    elseif q == 3
        cbrt(radicand)
    elseif isodd(q)
        sign(radicand) * abs(radicand)^(1 // q)
    else
        radicand^(1 // q)
    end
    return (; original = f, transformed, radicand, root, slope = a, intercept = b, radicals)
end

function is_affine_coefficient(coefficient, extended)
    return coefficient isa Union{Integer, Rational} ? isfinite(coefficient) :
        extended && coefficient isa SymbolicUtils.BasicSymbolic && SymbolicUtils.issym(coefficient)
end

# Whether a polynomial has at most one distinct root, which is real and negative.
function has_single_negative_pole(q)
    reduced = divexact(q, gcd(q, derivative(q)))
    degree(reduced) <= 0 && return true
    return degree(reduced) == 1 && coeff(reduced, 0) * coeff(reduced, 1) > 0
end

function integrate_linear_radicals(
        f, x; max_residue_degree::Integer, decline_zero_denominator::Bool = false, decline_nonnegative_poles::Bool = false
    )
    change = linear_radical_change(f, x)
    change === nothing && return nothing
    _, u = polynomial_ring(Nemo.QQ, :u)
    rational = try
        transform_symtree_to_mpoly(unwrap_const(change.transformed), [x], [u]) // one(u)
    catch e
        decline_zero_denominator && e isa DivideError || rethrow()
        return nothing
    end
    decline_nonnegative_poles && !has_single_negative_pole(denominator(rational)) && return nothing
    integral = IntegrateRationalFunction(rational; max_residue_degree)
    return subst_tower(integral, [change.root]; real_logs = true)
end

function integrate_transcendental_linear_radicals(f, x; useQQBar)
    change = linear_radical_change(f, x; transcendental = true)
    change === nothing && return nothing
    integral = integrate_risch(change.transformed, x; useQQBar)
    contains_int(integral) && return nothing
    return substitute(integral, Dict(x => change.root); fold = Val(false))
end

function integrate_radical_polynomial(f, x)
    monomials, constant = Symbolics.polynomial_coeffs(f, [x])
    any(isequal(x), Symbolics.get_variables(constant)) && return nothing
    result = unwrap_const(constant) * x
    for (monomial, coefficient) in monomials
        degree = if isequal(unwrap_const(monomial), 1)
            0
        elseif isequal(monomial, x)
            1
        else
            iscall(monomial) && operation(monomial) === (^) || return nothing
            unwrap_const(arguments(monomial)[2])
        end
        degree isa Integer && 0 <= degree <= 6 || return nothing
        result += coefficient * x^(degree + 1) / (degree + 1)
    end
    return result
end

function integrate_full_linear_radicals(f, x; useQQBar)
    change = linear_radical_change(f, x, true)
    change === nothing && return nothing
    (; original, transformed, radicand, root, slope, intercept, radicals) = change
    variables = [x; [v for v in Symbolics.get_variables(original) if !isequal(v, x)]]
    trigonometric = operation(original) === cos
    zero_slope = nothing
    slope_index = findfirst(isequal(slope), variables)

    result = if trigonometric
        length(variables) == 1 && haskey(radicals, only(arguments(original))) || return nothing
        only(values(radicals))[2] == 1 // 2 || return nothing
        integral = integrate_risch(transformed, x; useQQBar)
        contains_int(integral) && return nothing
        AffineRadicalResult(variables, integral, nothing, nothing, radicand, root, true, operation(original)(x))
    else
        length(variables) > 1 || return nothing
        all(((_, p),) -> p in (1 // 2, 3 // 2), values(radicals)) || return nothing
        contains_op(cos, original) && return nothing
        if slope_index !== nothing
            # Keep a constant root symbolic until numeric evaluation chooses the precision.
            constant_root = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:radical); type = Real)
            replacements = Dict(radical => constant_root^Int(2p) for (radical, (_, p)) in radicals)
            replacements[slope] = zero(x)
            zero_slope = integrate_radical_polynomial(
                substitute(original, replacements; fold = Val(false)), x
            )
            zero_slope === nothing && return nothing
            constant_base = isequal(intercept, slope) ? 0 : intercept
            constant_root_value = SymbolicUtils.term(sqrt, constant_base; type = Real, shape = SymbolicUtils.shape(x))
            zero_slope = substitute(zero_slope, Dict(constant_root => constant_root_value); fold = Val(false))
        end
        integral = integrate_radical_polynomial(transformed, x)
        integral === nothing && return nothing
        formula = substitute(integral, Dict(x => root); fold = Val(false))
        AffineRadicalResult(variables, formula, zero_slope, slope_index, radicand, root, false, original)
    end
    return SymbolicUtils.term(result, variables...; type = Real, shape = SymbolicUtils.shape(x))
end

struct AffineRadicalResult{S} <: Function
    variables::Vector{S}
    formula::S
    zero_slope::Union{Nothing, S}
    slope_index::Union{Nothing, Int}
    radicand::S
    # Simplification can remove every radical from a formula, so the domain check needs its own root.
    root::S
    formula_in_root::Bool
    integrand::Union{Nothing, S}
end

SymbolicUtils.promote_symtype(::AffineRadicalResult, Ts...) = Real
SymbolicUtils.promote_shape(::AffineRadicalResult, ::SymbolicUtils.ShapeT...) = SymbolicUtils.ShapeVecT()

Base.show(io::IO, p::AffineRadicalResult) = print(io, "AffineRadicalResult")

function evaluate_radical_result(expr, values, field)
    expr = unwrap_const(expr)
    expr isa Real && return field(expr)
    SymbolicUtils.issym(expr) && return values[expr]
    op, args = operation(expr), arguments(expr)
    if op === (^)
        base = evaluate_radical_result(args[1], values, field)
        exponent = unwrap_const(args[2])
        degree = exact_integer_exponent(exponent)
        degree === nothing || return base^degree
        return exponent isa Integer ? base^exponent : radical_sqrt(base)^numerator(exponent)
    end
    inputs = map(arg -> evaluate_radical_result(arg, values, field), args)
    return op === sqrt ? radical_sqrt(only(inputs)) : op(inputs...)
end

function radical_sqrt(value::Nemo.ArbFieldElem)
    Nemo.is_negative(value) && throw(DomainError(value))
    return sqrt(value; check = false)
end

function radical_sqrt(value::Nemo.QQBarFieldElem)
    value < 0 && throw(DomainError(value))
    return sqrt(value)
end

function (p::AffineRadicalResult)(args::Real...)
    T = any(x -> x isa BigFloat, args) ? BigFloat : Float64
    formula = p.slope_index !== nothing && iszero(args[p.slope_index]) ? p.zero_slope : p.formula
    all(isfinite, args) || return T(NaN)
    bits = precision(T)
    work_bits = bits + 32
    exact_field = algebraic_closure(Nemo.QQ)
    # Irrationals have no exact form; when an exact result is needed, evaluate them as rounded `T` values.
    rounded() = p(map(x -> x isa AbstractIrrational ? T(x) : x, args)...)
    function exact_values(expr)
        names = Symbolics.get_variables(expr)
        pairs = [(v, x) for (v, x) in zip(p.variables, args) if any(isequal(v), names)]
        any(((_, x),) -> x isa AbstractIrrational, pairs) && return nothing
        return Dict(v => exact_field(Rational{BigInt}(x)) for (v, x) in pairs)
    end
    while true
        field = Nemo.ArbField(work_bits)
        values = Dict(zip(p.variables, field.(args)))
        root = evaluate_radical_result(p.root, values, field)
        if !isfinite(root)
            exact_root = exact_values(p.root)
            exact_root === nothing && return rounded()
            root = field(evaluate_radical_result(p.root, exact_root, exact_field))
        end
        # Keep the root in the enclosure so rounding cannot lose the trigonometric phase.
        p.formula_in_root && (values[first(p.variables)] = root)
        value = evaluate_radical_result(formula, values, field)
        if isfinite(value) && (iszero(value) || Nemo.accuracy_bits(value) >= bits + 8)
            return T(value)
        end
        if !p.formula_in_root
            # Exact algebraic evaluation also resolves cancellation to zero.
            exact_formula = exact_values(formula)
            if exact_formula === nothing
                # A certified but imprecise radicand improves with working precision; anything else is rounded.
                radicand = evaluate_radical_result(p.radicand, values, field)
                Nemo.is_positive(radicand) && Nemo.accuracy_bits(radicand) < bits + 8 || return rounded()
                work_bits *= 2
                continue
            end
            return T(field(evaluate_radical_result(formula, exact_formula, exact_field)))
        end
        work_bits *= 2
    end
    return
end

Symbolics.@register_derivative (p::AffineRadicalResult)(args...) i begin
    i == 1 && p.integrand !== nothing || return nothing
    derivative = AffineRadicalResult(p.variables, p.integrand, nothing, nothing, p.radicand, p.root, p.formula_in_root, nothing)
    return SymbolicUtils.term(derivative, args...; type = Real, shape = SymbolicUtils.shape(first(p.variables)))
end

function integrate_log_parts(u, factor, divisor, x; max_residue_degree)
    factor === nothing || return nothing
    root = sqrt(x)
    isequal(divisor, root) || isequal(divisor, x^(1 // 2)) || return nothing
    v = 2root
    remainder = integrate_linear_radicals(v / x, x; max_residue_degree)
    isequal(remainder, 2v) || return nothing
    return v * (u - 2)
end

function integrate_angular_parts(u, factor, divisor, x)
    radicand = 1 - x^2
    root = sqrt(radicand)
    # The factored radicand retains accuracy at the ends of the real interval.
    stable_root = sqrt((1 - x) * (1 + x))
    v, remainder = if divisor === nothing && isequal(factor, x^2)
        # ∫x³/√(1 - x²) dx = -√(1 - x²) + √(1 - x²)³/3
        (1 // 3) * x^3, (1 // 3) * (-stable_root + (1 // 3) * stable_root^3)
    elseif isequal(factor, x) && (isequal(divisor, root) || isequal(divisor, radicand^(1 // 2)))
        -stable_root, -x
    else
        return nothing
    end
    return v * u + (operation(u) === asin ? -remainder : remainder)
end

function integrate_by_parts(f, x; max_residue_degree)
    iscall(f) && SymbolicUtils.issym(x) || return nothing
    op = operation(f)
    numerator, divisor = if op === (/)
        arguments(f)
    elseif op === (*)
        f, nothing
    else
        return nothing
    end
    u, factor = if iscall(numerator) && operation(numerator) === (*)
        factors = arguments(numerator)
        length(factors) == 2 || return nothing
        a, b = factors
        iscall(a) && operation(a) in (asin, acos, log) ? (a, b) : (b, a)
    else
        numerator, nothing
    end
    iscall(u) || return nothing
    args = arguments(u)
    length(args) == 1 && isequal(only(args), x) || return nothing
    if operation(u) === log
        return integrate_log_parts(u, factor, divisor, x; max_residue_degree)
    elseif operation(u) in (asin, acos)
        return integrate_angular_parts(u, factor, divisor, x)
    end
    return nothing
end

algebraic_root_value(root::QQBarFieldElem) = BigFloat(Nemo.ArbField(precision(BigFloat))(root))
@register_symbolic algebraic_root_value(root::QQBarFieldElem)

euler_coefficient(c) = to_symb(c)

function euler_coefficient(c::QQBarFieldElem)
    degree(c) == 1 && return to_symb(c)
    return SymbolicUtils.term(algebraic_root_value, c)
end

# Horner form keeps exact coefficients from multiplying powers of u rounded to Float64.
function substitute_euler(p::PolyRingElem, u)
    return foldl((acc, i) -> euler_coefficient(coeff(p, i)) + u * acc, degree(p):-1:0; init = 0)
end

# Real factors of p as (center, height², multiplicity): (u - center)^2 + height² for a
# conjugate pair, or u - center for a real root when height² is nothing.
function euler_factor_data(p::PolyRingElem, candidate_roots)
    d = degree(p)
    d <= 0 && return []
    a = leading_coefficient(p)
    if d == 1
        return [(divexact(-coeff(p, 0), a), nothing, 1)]
    elseif d == 2
        b, c = coeff(p, 1), coeff(p, 0)
        center = divexact(-b, 2a)
        vertex = divexact(c + divexact(b * center, 2), a)
        if !(center isa QQBarFieldElem) || (isreal(center) && isreal(vertex))
            vertex > 0 && return [(center, vertex, 1)]
            iszero(vertex) && return [(center, nothing, 2)]
            offset = sqrt(algebraic_closure(Nemo.QQ)(-vertex))
            return [(center - offset, nothing, 1), (center + offset, nothing, 1)]
        end
    end

    squarefree_parts = Squarefree(p)
    remaining_degree = d
    factors = []
    for root in candidate_roots()
        center, height = real(root), imag(root)
        height < 0 && continue
        multiplicity = findfirst(part -> iszero(part(root)), squarefree_parts)
        multiplicity === nothing && continue
        push!(factors, (center, iszero(height) ? nothing : height^2, multiplicity))
        remaining_degree -= iszero(height) ? multiplicity : 2multiplicity
        iszero(remaining_degree) && return factors
    end
    throw(AlgorithmFailedError("Euler polynomial factors are incomplete"))
end

euler_factor(t, height2) = height2 === nothing ? t : t^2 + euler_coefficient(height2)

substitute_euler(p::PolyRingElem, u, _) = substitute_euler(p, u)

euler_squarefree_parts(p::PolyRingElem{QQFieldElem}) = Squarefree(p)

function euler_squarefree_parts(p::PolyRingElem{QQBarFieldElem})
    monic = divexact(p, leading_coefficient(p))
    norm = rational_norm(monic)
    degree(norm) == degree(p) && return Squarefree(norm)
    # A squarefree norm certifies a squarefree p without the costly gcds over QQBar.
    degree(gcd(norm, derivative(norm))) == 0 && return [p]
    return Squarefree(monic)
end

# Repeated factors stay as powers: expanded in u, they cancel near a multiple zero.
function substitute_euler_factored(p::PolyRingElem, u)
    parts = degree(p) > 1 ? euler_squarefree_parts(p) : [p]
    length(parts) == 1 && return substitute_euler(p, u)
    powers = (
        substitute_euler(divexact(part, leading_coefficient(part)), u)^multiplicity
            for (multiplicity, part) in enumerate(parts) if degree(part) > 0
    )
    return euler_coefficient(leading_coefficient(p)) * prod(powers)
end

function substitute_euler_centered_factors(p::PolyRingElem, u, denominator_roots)
    factors = (
        euler_factor(u - euler_coefficient(center), height2)^multiplicity
            for (center, height2, multiplicity) in euler_factor_data(p, denominator_roots)
    )
    return prod(factors; init = 1)
end

function substitute_euler_denominator_part(p::PolyRingElem, multiplicity, u, denominator_roots)
    rendered = if degree(p) <= 2
        substitute_euler_centered_factors(p, u, denominator_roots)
    else
        substitute_euler(divexact(p, leading_coefficient(p)), u)
    end
    return rendered^multiplicity
end

function substitute_euler_denominator(q::PolyRingElem{QQFieldElem}, u, denominator_roots)
    return prod(factor(q); init = 1) do (p, multiplicity)
        substitute_euler_denominator_part(p, multiplicity, u, denominator_roots)
    end
end

function substitute_euler_denominator(q::PolyRingElem{QQBarFieldElem}, u, denominator_roots)
    monic = divexact(q, leading_coefficient(q))
    rational = rationalize_if_possible(monic)
    rational isa PolyRingElem{QQFieldElem} &&
        return substitute_euler_denominator(rational, u, denominator_roots)
    parts = degree(monic) > 1 ? euler_squarefree_parts(monic) : [monic]
    return prod(enumerate(parts); init = 1) do (multiplicity, part)
        degree(part) == 0 && return 1
        substitute_euler_denominator_part(part, multiplicity, u, denominator_roots)
    end
end

function substitute_euler(f::FracElem, u, denominator_roots)
    q = denominator(f)
    num = euler_coefficient(inv(leading_coefficient(q))) * substitute_euler_factored(numerator(f), u)
    den = substitute_euler_denominator(q, u, denominator_roots)
    return num / den
end

substitute_euler(t::IdTerm, u, denominator_roots) = substitute_euler(t.arg, u, denominator_roots)

function substitute_euler(t::FunctionTerm, u, denominator_roots)
    p = t.arg
    if t.op === log
        # Monic factors change the logarithm by a constant, which leaves its increments unchanged.
        logs = (
            multiplicity * log(abs(euler_factor(u - euler_coefficient(center), height2)))
                for (center, height2, multiplicity) in euler_factor_data(p, denominator_roots)
        )
        return euler_coefficient(t.coeff) * sum(logs; init = 0)
    end
    arg = if degree(p) == 1
        slope = leading_coefficient(p)
        euler_coefficient(slope) * (u - euler_coefficient(-coeff(p, 0) / slope))
    else
        substitute_euler(p, u)
    end
    return euler_coefficient(t.coeff) * t.op(arg)
end

function euler_terms(rational; max_residue_degree)
    roots = nothing
    function denominator_roots()
        roots === nothing && (roots = distinct_euler_roots(denominator(rational)))
        return roots
    end
    return IntegrateRationalFunction(rational; max_residue_degree, denominator_roots), denominator_roots
end

function euler_primitive(rational, u; max_residue_degree)
    terms, denominator_roots = euler_terms(rational; max_residue_degree)
    return sum(t -> substitute_euler(t, u, denominator_roots), terms; init = 0)
end

function euler_radical_parameter(v, d)
    root = sqrt(v^2 + d)
    return real(v) < 0 ? d / (root - v) : root + v
end

@register_symbolic euler_radical_parameter(v, d)

@register_derivative euler_radical_parameter(v, d) 1 euler_radical_parameter(v, d) / sqrt(v^2 + d)
@register_derivative euler_radical_parameter(v, d) 2 inv(2sqrt(v^2 + d))

struct QuadraticEulerSlope{F, P, H} <: Function
    ratio::F
    jacobian::F
    center::Rational{BigInt}
    reference::H
    numerator_at_vertex_removed::P
    order::Int
    quadratic_factor::Bool
end

function QuadraticEulerSlope(ratio, jacobian, center, reference)
    p = numerator(ratio)
    u = gen(parent(p))
    field = base_ring(p)
    quadratic_factor = field === Nemo.QQ && reference isa QQBarFieldElem
    factor = quadratic_factor ? u^2 - field(Rational{BigInt}(reference^2)) : u - field(reference)
    order, reduced = iszero(p) ? (0, p) : Nemo.remove(p, factor)
    return QuadraticEulerSlope(ratio, jacobian, center, reference, reduced, order, quadratic_factor)
end

struct QuadraticEulerPrimitive{F, H, S} <: Function
    rational_part::F
    functions::Vector{FunctionTerm}
    center::Rational{BigInt}
    reference::H
    slope::S
end

function quadratic_euler_primitive(rational, center, reference, jacobian; max_residue_degree)
    terms, _ = euler_terms(rational; max_residue_degree)
    rational_part = sum((parent(rational)(t.arg) for t in terms if t isa IdTerm); init = zero(rational))
    functions = FunctionTerm[t for t in terms if t isa FunctionTerm]
    slope = QuadraticEulerSlope(rational / jacobian, jacobian, center, reference)
    return QuadraticEulerPrimitive(rational_part, functions, center, reference, slope)
end

function euler_primitive(rational, x, center, reference, jacobian; max_residue_degree)
    primitive = quadratic_euler_primitive(rational, center, reference, jacobian; max_residue_degree)
    return SymbolicUtils.term(primitive, x; type = Real, shape = SymbolicUtils.shape(x))
end

struct SplitQuadraticEuler{L, R} <: Function
    left::L
    right::R
    center::Rational{BigInt}
end

const QuadraticEulerBranch = Union{QuadraticEulerPrimitive, QuadraticEulerSlope}
const QuadraticEulerResult = Union{QuadraticEulerBranch, SplitQuadraticEuler}

Base.show(io::IO, ::QuadraticEulerPrimitive) = print(io, "QuadraticEulerPrimitive")
Base.show(io::IO, ::QuadraticEulerSlope) = print(io, "QuadraticEulerSlope")
Base.show(io::IO, ::SplitQuadraticEuler) = print(io, "SplitQuadraticEuler")
SymbolicUtils.promote_symtype(::QuadraticEulerResult, Ts...) = Real
SymbolicUtils.promote_shape(::QuadraticEulerResult, ::SymbolicUtils.ShapeT...) = SymbolicUtils.ShapeVecT()

is_centered(p::QuadraticEulerPrimitive) = iszero(p.reference) || !isempty(p.functions)

function evaluate_euler(p::PolyRingElem, u)
    field = parent(u)
    return foldl((acc, i) -> field(coeff(p, i)) + u * acc, degree(p):-1:0; init = zero(u))
end

evaluate_euler(p::FracElem, u) = evaluate_euler(numerator(p), u) / evaluate_euler(denominator(p), u)

# Divided differences retain u - reference even when both parameters round to the same value.
function euler_difference(p::PolyRingElem, u, reference, delta)
    field = parent(u)
    value, difference = zero(u), zero(u)
    for i in degree(p):-1:0
        difference = u * difference + value
        value = reference * value + field(coeff(p, i))
    end
    return delta * difference
end

function centered_euler_value(p::FracElem, u, reference, delta)
    n, d = numerator(p), denominator(p)
    baseline = evaluate_euler(p, reference)
    return (euler_difference(n, u, reference, delta) - baseline * euler_difference(d, u, reference, delta)) /
        evaluate_euler(d, u)
end

function centered_euler_value(t::FunctionTerm, u, reference, delta)
    baseline = evaluate_euler(t.arg, reference)
    difference = euler_difference(t.arg, u, reference, delta)
    value = if t.op === log
        relative = difference / baseline
        abs(relative) < 1 // 2 ? log1p(relative) : log(abs(evaluate_euler(t.arg, u) / baseline))
    else
        atan(difference, 1 + evaluate_euler(t.arg, u) * baseline)
    end
    return parent(u)(t.coeff) * value
end

function evaluate_euler(p::QuadraticEulerPrimitive, u, reference, delta)
    is_centered(p) || return evaluate_euler(p.rational_part, u)
    rational = centered_euler_value(p.rational_part, u, reference, delta)
    return sum(t -> centered_euler_value(t, u, reference, delta), p.functions; init = rational)
end

function euler_slope_quotient(p::QuadraticEulerSlope, u, reference)
    n = evaluate_euler(p.numerator_at_vertex_removed, u)
    p.quadratic_factor && p.order > 0 && (n *= (u + reference)^p.order)
    return n / evaluate_euler(denominator(p.ratio), u)
end

function evaluate_euler(p::QuadraticEulerSlope, u, reference, delta)
    quotient = euler_slope_quotient(p, u, reference)
    return p.order == 0 ? quotient : delta^p.order * quotient
end

function euler_near_vertex(p::QuadraticEulerSlope, u, reference, delta)
    interval = Nemo.setunion(u, reference)
    quotient = euler_slope_quotient(p, interval, reference) * evaluate_euler(p.jacobian, interval)
    # The quotient on the interval bounds the integral after factoring out the vertex zero.
    return delta^(p.order + 1) / (p.order + 1) * quotient
end

euler_exact_zero(p::QuadraticEulerSlope, u, _, _) = iszero(evaluate_euler(numerator(p.ratio), u))

function euler_exact_zero_arctangents(arctangents, field, budget)
    remaining = Tuple{QQBarFieldElem, Rational{BigInt}}[]
    scale = zero(field)
    common_denominator = big(1)
    for (cotangent, coefficient) in arctangents
        iszero(coefficient) && continue
        iszero(scale) && (scale = coefficient)
        weight = rationalize_if_possible(coefficient / scale)
        weight isa Rational || return false
        common_denominator = lcm(common_denominator, denominator(weight))
        push!(remaining, (cotangent, weight))
    end
    isempty(remaining) && return true

    im_unit = sqrt(field(-1))
    phase = one(field)
    powers = Tuple{QQBarFieldElem, Int}[]
    total_power = 0
    for (cotangent, weight) in remaining
        power = numerator(weight * common_denominator)
        factor = power > 0 ? cotangent + im_unit : cotangent - im_unit
        exponent = abs(power)
        budget -= exponent * Nemo.height_bits(factor)
        budget >= 0 || return false
        phase *= factor^Int(exponent)
        total_power += Int(exponent)
        push!(powers, (cotangent, Int(power)))
    end
    isreal(phase) && real(phase) > 0 || return false

    # phase > 0 proves the weighted angle sum is an integer multiple of 2*pi.
    RR = Nemo.ArbField(max(128, ndigits(total_power; base = 2) + 64))
    total = sum(
        ((cotangent, power),) -> power * atan(one(RR), RR(cotangent)), powers; init = zero(RR)
    )
    return abs(total) < 1
end

function euler_exact_zero(p::QuadraticEulerPrimitive, u, reference, budget)
    value = evaluate_euler(p.rational_part, u)
    is_centered(p) || return iszero(value)
    value == evaluate_euler(p.rational_part, reference) || return false

    logarithms = Tuple{QQBarFieldElem, Rational{BigInt}}[]
    arctangents = Dict{QQBarFieldElem, QQBarFieldElem}()
    scale = zero(u)
    common_denominator = big(1)
    for t in p.functions
        iszero(t.coeff) && continue
        argument = evaluate_euler(t.arg, u)
        baseline = evaluate_euler(t.arg, reference)
        argument == baseline && continue
        coefficient = parent(u)(t.coeff)
        if t.op === log
            ratio = abs(argument / baseline)
            isone(ratio) && continue

            iszero(scale) && (scale = coefficient)
            weight = rationalize_if_possible(coefficient / scale)
            weight isa Rational || return false
            common_denominator = lcm(common_denominator, denominator(weight))
            push!(logarithms, (ratio, weight))
        elseif t.op === atan
            # Fold negative increments into the upper half-plane using atan(-y, x) = -atan(y, x).
            x = 1 + argument * baseline
            y = argument - baseline
            if y < 0
                y = -y
                coefficient = -coefficient
            end
            cotangent = x / y
            arctangents[cotangent] = get(arctangents, cotangent, zero(u)) + coefficient
        else
            return false
        end
    end

    product = one(u)
    for (ratio, weight) in logarithms
        power = numerator(weight * common_denominator)
        # Bound the size of the exact powers by the working precision budget.
        budget -= abs(power) * Nemo.height_bits(ratio)
        budget >= 0 || return false
        product *= ratio^Int(power)
    end
    isone(product) || return false
    return isempty(arctangents) || euler_exact_zero_arctangents(arctangents, parent(u), budget)
end

function quadratic_euler_input_ball(field, x)
    if x === Base.MathConstants.golden
        return (one(field) + sqrt(field(5))) / 2
    elseif x === π
        return Nemo.const_pi(field)
    elseif x === ℯ
        return Nemo.const_e(field)
    elseif x === Base.MathConstants.catalan
        return Nemo.const_catalan(field)
    elseif x === Base.MathConstants.eulergamma
        return Nemo.const_euler(field)
    elseif x isa AbstractIrrational
        throw(
            AlgorithmFailedError(
                "Could not certify quadratic Euler evaluation at the requested precision",
            ),
        )
    end
    return field(x)
end

function (p::QuadraticEulerBranch)(x::Real)
    isfinite(x) || return BigFloat(NaN)
    centered = p isa QuadraticEulerPrimitive && is_centered(p)
    centered && x == p.center && return zero(BigFloat)
    linear = iszero(p.reference)
    bits = precision(BigFloat)
    work_bits = bits + 32
    limit = bits + 16384
    while true
        field = Nemo.ArbField(work_bits)
        reference = field(p.reference)
        shifted = quadratic_euler_input_ball(field, x) - field(p.center)
        if linear
            u = shifted
            delta = shifted
        else
            square = shifted^2
            root = sqrt(square + reference^2; check = false)
            u = x < p.center ? reference^2 / (root - shifted) : root + shifted
            delta = abs(shifted) < reference ? shifted + square / (root + reference) : u - reference
        end
        if centered && p.slope.order > 0 && (linear || Nemo.overlaps(u, reference))
            value = euler_near_vertex(p.slope, u, reference, delta)
            isfinite(value) && Nemo.accuracy_bits(value) >= bits + 8 && return BigFloat(value)
        end
        value = evaluate_euler(p, u, reference, delta)
        if isfinite(value) && (iszero(value) || Nemo.accuracy_bits(value) >= bits + 8)
            return BigFloat(value)
        end
        if work_bits == limit
            # Exact arithmetic can recognize zeros whose enclosures never reach relative accuracy.
            if x isa Union{Integer, Rational} || (x isa AbstractFloat && (iszero(x) || abs(exponent(x)) <= limit))
                algebraic = algebraic_closure(Nemo.QQ)
                s = algebraic(Rational{BigInt}(x) - p.center)
                h = algebraic(p.reference)
                parameter = linear ? s : s + sqrt(s^2 + h^2)
                euler_exact_zero(p, parameter, h, limit) && return BigFloat(0)
            end
            throw(AlgorithmFailedError("Could not certify quadratic Euler evaluation at the requested precision"))
        end
        work_bits = min(2work_bits, limit)
    end
    return
end

function (p::SplitQuadraticEuler)(x::Real)
    isfinite(x) || return BigFloat(NaN)
    return (x < p.center ? p.left : p.right)(x)
end

euler_derivative(p::QuadraticEulerPrimitive) = p.slope
function euler_derivative(p::QuadraticEulerSlope)
    return QuadraticEulerSlope(derivative(p.ratio) / p.jacobian, p.jacobian, p.center, p.reference)
end

Symbolics.@register_derivative (p::QuadraticEulerPrimitive)(args...) i begin
    return SymbolicUtils.term(euler_derivative(p), args...; type = Real, shape = SymbolicUtils.shape(first(args)))
end

Symbolics.@register_derivative (p::QuadraticEulerSlope)(args...) i begin
    return SymbolicUtils.term(euler_derivative(p), args...; type = Real, shape = SymbolicUtils.shape(first(args)))
end

Symbolics.@register_derivative (p::SplitQuadraticEuler)(args...) i begin
    return SymbolicUtils.term(
        SplitQuadraticEuler(euler_derivative(p.left), euler_derivative(p.right), p.center),
        args...; type = Real, shape = SymbolicUtils.shape(first(args))
    )
end

# Poles of the rational function in u whose terms cannot be evaluated accurately: a real pole in
# the range of u, two poles within 2^-19 of their size of each other (a conjugate pair within
# 2^-20 |c| of the real axis included), and, given the squared half-width d of the substitution,
# a nonzero pole more than 2^10 times nearer to 0 or farther from it than sqrt(d).
# The product of the cancellation factors must stay below 2^128, so the default 256-bit evaluation
# keeps 128 bits. The rational part of the primitive has a numerator in powers of u, which near a
# nonreal pole r of multiplicity m cancels by up to (2|r|/|Im r|)^(m - 1). The residues at poles
# r, s of multiplicities m, n cancel by up to (max(|r|, |s|, sqrt(d))/|r - s|)^(m + n - 1).
function has_unstable_pole(rational, in_range, d = nothing; match_at_zero = false)
    q = denominator(rational)
    poles = distinct_euler_roots(q)
    any(r -> isreal(r) && in_range(real(r)), poles) && return true
    squarefree_parts = Squarefree(q)
    multiplicities = [findfirst(part -> iszero(part(r)), squarefree_parts) for r in poles]
    # Differences of algebraic numbers are expensive to form exactly, so the limits are proved
    # from enclosures; a comparison still undecided at the last precision declines.
    proved(has_residue) =
        any(bits -> poles_within_limits(poles, multiplicities, has_residue, d, bits; match_at_zero), (128, 512, 2048))
    proved(trues(length(poles))) && return false
    # Hermite reduction leaves exactly the poles with a nonzero residue.
    _, h = HermiteReduce(numerator(rational), q)
    return !proved([iszero(denominator(h)(r)) for r in poles])
end

function poles_within_limits(poles, multiplicities, has_residue, d, bits; match_at_zero)
    RR, CC = Nemo.ArbField(bits), Nemo.AcbField(bits)
    enclosures = [CC(r) for r in poles]
    modulus2(z) = real(z)^2 + imag(z)^2
    cancellation2 = one(RR)
    half_width2 = d === nothing ? zero(RR) : RR(Nemo.QQ(d))
    for (i, r) in enumerate(poles)
        z = enclosures[i]
        m = modulus2(z)
        if d !== nothing && !iszero(r)
            half_width2 <= 2^20 * m && m <= 2^20 * half_width2 || return false
        end
        if !isreal(r)
            cancellation2 *= (4m / imag(z)^2)^(multiplicities[i] - 1)
        end
        if match_at_zero && multiplicities[i] > 1
            cancellation2 *= max(one(RR), inv(m))^(multiplicities[i] - 1)
        end
        for j in (i + 1):length(poles)
            size2 = max(m, modulus2(enclosures[j]))
            gap2 = modulus2(z - enclosures[j])
            size2 < 2^38 * gap2 || return false
            order = multiplicities[i] + multiplicities[j]
            # A conjugate pair is covered by its nonreal factor.
            if order > 2 && (has_residue[i] || has_residue[j]) && poles[j] != Nemo.conj(r)
                cancellation2 *= max(one(RR), size2 / gap2, half_width2 / gap2)^(order - 1)
            end
        end
    end
    return cancellation2 <= RR(big(2)^256)
end

function integrate_square_radicand(integrand, u, x, center, scale; max_residue_degree)
    left = integrand(center + u, -scale * u)
    right = integrand(center + u, scale * u)
    (left === nothing || right === nothing) && return nothing
    has_unstable_pole(left, <=(0); match_at_zero = true) && return nothing
    has_unstable_pole(right, >=(0); match_at_zero = true) && return nothing
    value_at_zero(f) = constant_coefficient(numerator(f)) / constant_coefficient(denominator(f))
    value_at_zero(left) == value_at_zero(right) || return nothing
    reference = zero(Rational{BigInt})
    lprimitive = quadratic_euler_primitive(left, center, reference, one(left); max_residue_degree)
    rprimitive = quadratic_euler_primitive(right, center, reference, one(right); max_residue_degree)
    primitive = SplitQuadraticEuler(lprimitive, rprimitive, center)
    return SymbolicUtils.term(primitive, x; type = Real, shape = SymbolicUtils.shape(x))
end

function quadratic_radical_scope(f, x)
    found = find_radicals(f, x)
    found === nothing && return nothing
    f, radicals = found
    for (_, exponent) in values(radicals)
        denominator(exponent) == 2 || return nothing
        -typemax(Int) <= numerator(exponent) <= typemax(Int) || return nothing
    end
    _, z = polynomial_ring(Nemo.QQ, :z)
    any(((base, _),) -> isempty(Symbolics.get_variables(base)), values(radicals)) && return nothing
    radicand, _ = first(values(radicals))
    quadratic = transform_symtree_to_mpoly(radicand, [x], [z]) // one(z)
    isone(denominator(quadratic)) && degree(numerator(quadratic)) == 2 || return nothing
    for (base, _) in values(radicals)
        isequal(base, radicand) || transform_symtree_to_mpoly(base, [x], [z]) == quadratic || return nothing
    end
    c, b, a = Rational{BigInt}.(coefficients(numerator(quadratic)))
    center = -b / (2a)
    vertex = c + b * center / 2
    return (; f, radicals, a, center, vertex)
end

function integrate_quadratic_radicals(f, x; max_residue_degree::Integer, nested::Bool = false)
    scope = quadratic_radical_scope(f, x)
    scope === nothing && return nothing
    (; f, radicals, a, center, vertex) = scope
    a > 0 && (nested ? vertex < 0 : vertex >= 0) || return nothing
    if !nested
        # Rounding the center must stay far below the vertex half-width.
        binary_center = (c = Float64(center); isfinite(c) && Rational{BigInt}(c) == center)
        binary_center || vertex > 0 && vertex / a >= center^2 / 2^40 || return nothing
    end

    y = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:y); type = Real)
    replacements = Dict{typeof(x), typeof(x)}()
    for (radical, (_, exponent)) in radicals
        replacements[radical] = y^Int(numerator(exponent))
    end
    rational_expression = substitute(f, replacements; fold = Val(true))

    algebraic = algebraic_closure(Nemo.QQ)
    scale = rationalize_if_possible(sqrt(algebraic(a)))
    field = scale isa QQBarFieldElem ? algebraic : Nemo.QQ
    _, u = polynomial_ring(field, :u)
    _, xy = polynomial_ring(field, [:x, :y])
    expression = transform_symtree_to_mpoly(unwrap_const(rational_expression), [x, y], xy) // one(first(xy))
    function integrand(xparam, yparam)
        den = denominator(expression)(xparam, yparam)
        iszero(den) && return nothing
        return numerator(expression)(xparam, yparam) // den
    end
    iszero(vertex) && return integrate_square_radicand(integrand, u, x, center, scale; max_residue_degree)

    # u = shifted + root/scale satisfies u*(root/scale - shifted) = d.
    d = vertex / a
    xparam = center + (1 // 2) * (u - d // u)
    yparam = (scale * (1 // 2)) * (u + d // u)
    jacobian = (1 // 2) * (1 + d // u^2)
    rational = integrand(xparam, yparam)
    rational === nothing && return nothing
    rational *= jacobian
    if nested
        t = SymbolicUtils.term(euler_radical_parameter, x - center, d; type = Real, shape = SymbolicUtils.shape(x))
        return euler_primitive(rational, t; max_residue_degree)
    end
    has_unstable_pole(rational, >(0), d) && return nothing
    half_width = rationalize_if_possible(sqrt(algebraic(d)))
    return euler_primitive(rational, x, center, half_width, jacobian; max_residue_degree)
end

const _RISCH_SCALAR_CONSTANT_OPS = (
    abs, abs2, sign, sqrt, cbrt, hypot, complex,
    exp, exp2, exp10, expm1, log, log2, log10, log1p,
    sin, cos, tan, csc, sec, cot, sinc,
    sind, cosd, tand, cscd, secd, cotd, sinpi, cospi,
    asin, acos, atan, acsc, asec, acot,
    asind, acosd, atand, acscd, asecd, acotd,
    sinh, cosh, tanh, csch, sech, coth,
    asinh, acosh, atanh, acsch, asech, acoth,
)

_risch_is_unsigned(::Union{Unsigned, Rational{<:Unsigned}}) = true
_risch_is_unsigned(c::Complex) = _risch_is_unsigned(real(c)) || _risch_is_unsigned(imag(c))
_risch_is_unsigned(_) = false

function _risch_is_unsigned_type(T)
    return T <: Union{Unsigned, Rational{<:Unsigned}} ||
        T <: Complex{<:Union{Unsigned, Rational{<:Unsigned}}}
end

_risch_is_numeric_const(node) = node isa Number || SymbolicUtils.isconst(node)

function _risch_is_scalar_symbol(node)
    SymbolicUtils.issym(node) || return false
    T = SymbolicUtils.symtype(node)
    T <: Number && !_risch_is_unsigned_type(T) || return false
    s = SymbolicUtils.shape(node)
    return s isa AbstractVector && isempty(s)
end

function _risch_x_independent_check(node, x, seen::IdDict{Any, Bool})
    cached = get(seen, node, nothing)
    cached !== nothing && return cached

    if _risch_is_numeric_const(node)
        c = unwrap_const(node)
        c isa Number && isfinite(c) && !_risch_is_unsigned(c) || return nothing
        seen[node] = false
        return false
    end

    if SymbolicUtils.issym(node)
        isequal(node, x) && return nothing
        _risch_is_scalar_symbol(node) || return nothing
        seen[node] = true
        return true
    end

    iscall(node) || return nothing
    op = operation(node)
    args = arguments(node)

    if op === identity && SymbolicUtils.isterm(node)
        # Symbolics represents irrational constants such as `Num(π)` as `identity(π)`.
        length(args) == 1 || return nothing
        arg = only(args)
        _risch_is_numeric_const(arg) && unwrap_const(arg) isa AbstractIrrational || return nothing
        seen[node] = false
        return false
    end

    allowed_call = if SymbolicUtils.isadd(node) || SymbolicUtils.ismul(node) || SymbolicUtils.isdiv(node)
        true
    elseif SymbolicUtils.ispow(node)
        !all(_risch_is_numeric_const, args)
    elseif SymbolicUtils.isterm(node)
        any(allowed -> op === allowed, _RISCH_SCALAR_CONSTANT_OPS) && !all(_risch_is_numeric_const, args)
    else
        false
    end
    allowed_call || return nothing

    has_symbol = false
    for arg in args
        child = _risch_x_independent_check(arg, x, seen)
        child === nothing && return nothing
        has_symbol |= child
    end
    seen[node] = has_symbol
    return has_symbol
end

function _is_risch_symbolic_constant(f, x)
    _risch_is_scalar_symbol(x) || return false
    return _risch_x_independent_check(f, x, IdDict{Any, Bool}()) === true
end

function replace_risch_coordinate(node::T, x::T, coordinate::T, cache::IdDict{T, T}, matched) where {T}
    iscall(node) || return node
    node === x && return coordinate
    cached = get(cache, node, nothing)
    cached !== nothing && return cached
    if same_risch_atom(node, x, matched)
        return cache[node] = coordinate
    end
    if !SymbolicUtils.default_substitute_filter(node)
        return cache[node] = node
    end
    args = @inline arguments(node)
    replaced = nothing
    for i in eachindex(args)
        arg = args[i]
        new_arg = replace_risch_coordinate(arg, x, coordinate, cache, matched)
        if new_arg !== arg
            if replaced === nothing
                replaced = copy(args)
            end
            replaced[i] = new_arg
        end
    end
    result = if replaced === nothing
        node
    else
        op, meta = operation(node), metadata(node)
        if SymbolicUtils.isterm(node)
            # Keep held arithmetic intact until the exact-coefficient pass.
            SymbolicUtils.Term{SymbolicUtils.SymReal}(
                op, replaced; type = SymbolicUtils.symtype(node), shape = SymbolicUtils.shape(node), metadata = meta
            )
        else
            maketerm(T, op, replaced, meta)
        end
    end
    return cache[node] = result
end

function integrate_risch(
        f::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, x::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}; useQQBar::Bool = false,
        catchNotImplementedError::Bool = true, catchAlgorithmFailedError::Bool = true,
        max_radical_residue_degree::Integer = 4, non_symbol_coordinate::Bool = false
    )
    c = _risch_numeric_constant(f)
    c !== nothing && SymbolicUtils.issym(x) && return Symbolics.unwrap(Num(c) * Num(x))
    !non_symbol_coordinate && _is_risch_symbolic_constant(f, x) && return f * x
    return try
        if !SymbolicUtils.issym(x)
            matched = IdDict{Tuple{Any, Any, Bool}, Nothing}()
            is_risch_variable(x) && !has_distinct_risch_atom(f, x, IdDict{Any, Nothing}(), matched) ||
                throw(NotImplementedError("unsupported integration variable or distinct callback atom: $x"))
            coordinate = SymbolicUtils.Sym{SymbolicUtils.SymReal}(gensym(:coordinate); type = Real)
            scalar = replace_risch_coordinate(f, x, coordinate, IdDict{typeof(f), typeof(f)}(), matched)
            result = integrate_risch(
                scalar, coordinate; useQQBar, max_radical_residue_degree, non_symbol_coordinate = true,
                catchNotImplementedError = false, catchAlgorithmFailedError = false
            )
            # Keep explicitly shaped algebraic residues intact.
            filterer = node -> SymbolicUtils.default_substitute_filter(node) && !all(SymbolicUtils.isconst, arguments(node))
            return substitute(result, Dict(coordinate => x); fold = Val(false), filterer)
        end
        filter = node -> !is_risch_variable(node) || (!non_symbol_coordinate && is_risch_operator_application(node))
        options = (; filter, maketerm = preserve_fractional_power_term)
        has_constant_power = Ref(false)
        exact_f = SymbolicUtils.Rewriters.Postwalk(; options...) do node
            has_constant_power[] |= constant_rational_power(node) !== nothing
            return exact_float_coefficient(node)
        end(f)
        if has_constant_power[]
            return integrate_risch(
                SymbolicUtils.Rewriters.Postwalk(constant_rational_power; options...)(f), x;
                useQQBar, max_radical_residue_degree, non_symbol_coordinate,
                catchNotImplementedError = false, catchAlgorithmFailedError = false
            )
        end
        rewrite = if non_symbol_coordinate
            collapse_log_exp
        else
            callback_cache = IdDict{typeof(f), typeof(f)}()
            node -> collapse_scalar_log_exp(node, callback_cache)
        end
        collapsed = SymbolicUtils.Rewriters.Postwalk(rewrite; options...)(exact_f)
        c = _risch_numeric_constant(collapsed)
        c !== nothing && SymbolicUtils.issym(x) && return Symbolics.unwrap(Num(c) * Num(x))
        merged_tangents = Ref(false)
        p, funs, vars, args = try
            analyze_expr(collapsed, x; merged_tangents)
        catch e
            e isa NotImplementedError || rethrow()
            if !non_symbol_coordinate
                params = supported_parameters(f, x)
                isempty(params) || return integrate_parameterized(f, x, params)
            end
            rewritten = !isequal(collapsed, exact_f)
            fallback = rewritten ? collapsed : f
            result = integrate_linear_radicals(fallback, x; max_residue_degree = max_radical_residue_degree)
            if result === nothing
                # Use the original expression if back-substitution could
                # distribute a rewritten fractional power.
                factor_input = rewritten && contains_fractional_power(fallback) ? f : fallback
                if iscall(factor_input)
                    op = operation(factor_input)
                    if op === (*) || op === (/)
                        result = integrate_factor_substitution(factor_input, x; max_residue_degree = max_radical_residue_degree)
                    end
                end
            end
            if result === nothing && (!non_symbol_coordinate || (iscall(fallback) && operation(fallback) === cos))
                result = integrate_full_linear_radicals(fallback, x; useQQBar)
            end
            if result === nothing
                result = integrate_transcendental_linear_radicals(f, x; useQQBar)
            end
            if result === nothing && !non_symbol_coordinate
                result = integrate_quadratic_radicals(f, x; max_residue_degree = max_radical_residue_degree)
            end
            if result === nothing
                result = integrate_nested_radicals(f, x; max_residue_degree = max_radical_residue_degree)
            end
            if result === nothing
                result = integrate_by_parts(f, x; max_residue_degree = max_radical_residue_degree)
            end
            result === nothing && rethrow()
            return result
        end
        if useQQBar
            F = algebraic_closure(Nemo.QQ)
        else
            F = Nemo.QQ
        end
        R, vars_mpoly = polynomial_ring(F, Symbol.(vars))
        Z = zero(R) // one(R)
        args_mpoly = typeof(Z)[transform_symtree_to_mpoly(a, vars, vars_mpoly) + Z for a in args]
        terms = vcat(IdTerm(args_mpoly[1]), Term[FunctionTerm(operation(funs[i]), 1, args_mpoly[i]) for i in 2:length(funs)])
        p_mpoly = transform_symtree_to_mpoly(p, vars, vars_mpoly)
        _, gs, D = TowerOfDifferentialFields(terms)
        p = transform_mpoly_to_tower(p_mpoly + Z, gs)
        try
            g, r, ρ = Integrate(p, D)
            real_tangent = merged_tangents[] && length(funs) == 2
            if ρ > 0 && real_tangent && !useQQBar
                # The renderer handles only trigonometric polynomials and certain logs.
                try
                    return subst_tangent_primitive(g, funs, D)
                catch e
                    e isa NotImplementedError || rethrow()
                end
            end
            g = subst_tower(g, funs; real_logs = real_tangent)
            if SymbolicUtils.isadd(g)
                g -= sum(
                    (
                        t for t in Symbolics.terms(g) if
                            SymbolicUtils.isconst(SymbolicUtils.unwrap(t))
                    ); init = 0
                )
            end
            if ρ <= 0
                return g + ∫(subst_tower(r, funs), x)
            else
                return g
            end
        catch e
            if e isa AlgebraicNumbersInvolved
                # Retry with algebraic numbers enabled. Recurse into
                # `integrate_risch` directly: the public `integrate(::Num,
                # ::Num, ::RischMethod)` builds its kwargs from `method`
                # fields, not from a free `useQQBar` kwarg, and `f`/`x` here
                # are already `BasicSymbolic{SymReal}`, not `Symbolics.Num`.
                return integrate_risch(
                    f, x; useQQBar = true,
                    catchNotImplementedError = catchNotImplementedError,
                    catchAlgorithmFailedError = catchAlgorithmFailedError,
                    max_radical_residue_degree = max_radical_residue_degree, non_symbol_coordinate
                )
            end
            rethrow(e)
        end
    catch e
        # Domain-limit signals (NotImplementedError / AlgorithmFailedError)
        # convert to an unevaluated `∫(f, x)` only when the corresponding
        # opt-in flag is set; otherwise they propagate. Anything else
        # (`MethodError`, `TypeError`, etc.) always propagates — those mean
        # something is broken upstream and should be visible, not silently
        # swallowed into "looks like a coverage gap".
        if e isa NotImplementedError && catchNotImplementedError
            @debug "Risch returning unevaluated integrand" reason = :NotImplementedError msg = e.msg
            return ∫(f, x)
        elseif e isa AlgorithmFailedError && catchAlgorithmFailedError
            @debug "Risch returning unevaluated integrand" reason = :AlgorithmFailedError msg = e.msg
            return ∫(f, x)
        end
        rethrow(e)
    end
end
