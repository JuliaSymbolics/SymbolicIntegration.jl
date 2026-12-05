using Logging: Logging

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

@syms Root(x::QQBarFieldElem)

to_symb(t::Number) = t

function to_symb(t::Rational)
    if isone(denominator(t))
        return numerator(t)
    else
        return t
    end
end

to_symb(t::QQFieldElem) = to_symb(Rational(t))

function to_symb(t::QQBarFieldElem)
    if degree(t) == 1
        return to_symb(Rational{BigInt}(t))
    end
    kx, _ = polynomial_ring(Nemo.QQ, :x)
    f = minpoly(kx, t)
    if degree(f) == 2 && iszero(coeff(f, 1))
        y = to_symb(-coeff(f, 0) // coeff(f, 2))
        if y >= 0
            if t == maximum(conjugates(t))
                return sqrt(y)
            else
                return -sqrt(y)
            end
        else
            if imag(t) == maximum(imag.(conjugates(t)))
                return sqrt(-y) * 1im
            else
                return -sqrt(-y) * 1im
            end
        end
    elseif degree(f) == 2 # coeff(f,1)!=0
        s = coeff(f, 1) // (2 * coeff(f, 2))
        return to_symb(t + s) - to_symb(s)
    else
        return Root(t)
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
    c = zeros(R, output_size <= 0 ? max(m, n) : output_size)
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

function subst_tower(t::IdTerm, subs::Vector)
    return subst_tower(t.arg, subs)
end

function subst_tower(t::FunctionTerm, subs::Vector)
    return subst_tower(t.coeff, subs) * t.op(subst_tower(t.arg, subs))
end

function subst_tower(ts::Vector{Term}, subs::Vector)
    if isempty(ts)
        return 0
    end
    return sum([subst_tower(t, subs) for t in ts])
end

harmonic_coefficient(c, subs) = unwrap_const(subst_tower(c, subs, 1))

function tangent_polynomial(p, d, angle, subs)
    _, z = polynomial_ring(Nemo.QQ, :z)
    real_part = zero(z)
    imag_part = zero(z)
    # The coefficient of z^k represents frequency 2k-d in the homogeneous polynomial.
    for k in 0:degree(p)
        c = harmonic_coefficient(coeff(p, k), subs)
        iszero(c) && continue
        basis = Nemo.QQ(c * (-1)^(k ÷ 2)) * (z - 1)^k * (z + 1)^(d - k)
        if iseven(k)
            real_part += basis
        else
            imag_part -= basis
        end
    end
    scale = Nemo.QQ(big(2)^d)
    value = to_symb(divexact(coeff(real_part, d ÷ 2) * iseven(d), scale))
    for k in (d ÷ 2 + 1):d
        a = (2k - d) * angle
        value += to_symb(divexact(2coeff(real_part, k), scale)) * cos(a) -
            to_symb(divexact(2coeff(imag_part, k), scale)) * sin(a)
    end
    d == 0 && return value
    sine, cosine = sin(angle), cos(angle)
    near_axis = min(abs(sine), abs(cosine)) < 1 // (2d)
    homogeneous = sum(
        k -> harmonic_coefficient(coeff(p, k), subs) * sine^k * cosine^(d - k),
        0:degree(p); init = 0
    )
    return ifelse(near_axis, homogeneous, value)
end

function subst_harmonic_term(term, subs)
    if term isa FunctionTerm && term.op == log
        return subst_tower(term.coeff, subs) * log(abs(subst_tower(term.arg, subs)))
    end
    return subst_tower(term, subs)
end

function harmonic_log_ratio(terms, subs, D)
    logs = [
        term for term in terms if term isa FunctionTerm && term.op == log &&
            !iszero(term.arg) && !iszero(term.coeff) && height(parent(term.arg)) == 2
    ]
    isempty(logs) && return nothing
    all(term -> term.arg isa PolyRingElem, logs) ||
        throw(NotImplementedError("commensurate logarithm has a nonpolynomial argument"))
    weights = map(logs) do term
        c = unwrap_const(subst_tower(term.coeff, subs))
        c isa Union{Integer, Rational} ||
            throw(NotImplementedError("commensurate logarithm has a nonconstant coefficient"))
        Rational(c)
    end
    scale = reduce(gcd, abs.(weights))
    orders = [numerator(w / scale) for w in weights]
    sum(abs(n) * max(1, degree(term.arg)) for (term, n) in zip(logs, orders)) <= 256 ||
        throw(NotImplementedError("commensurate logarithms require a high-degree joint argument"))
    p = q = one(first(logs).arg)
    for (term, n) in zip(logs, orders)
        all(c -> isconstant(c, BaseDerivation(D)), coefficients(term.arg)) ||
            throw(NotImplementedError("commensurate logarithm has variable coefficients"))
        if n > 0
            p *= term.arg^Int(n)
        else
            q *= term.arg^Int(-n)
        end
    end
    ratio = p // q
    return to_symb(scale), numerator(ratio), denominator(ratio)
end

function logabs_near_one(value, remainder)
    nearby = abs(remainder) <= 1 // 2
    return ifelse(nearby, log1p(ifelse(nearby, remainder, 0)), log(abs(value)))
end

function lowest_power(p)
    return findfirst(k -> !iszero(coeff(p, k)), 0:degree(p)) - 1
end

function exponential_chart_power(p, chart)
    lo, hi = lowest_power(p), degree(p)
    return chart < 0 ? lo : chart > 0 ? hi : (lo + hi) ÷ 2
end

harmonic_exp(x::Float64) = abs(x) < 700 ? exp(x) : exp(BigFloat(x))
harmonic_exp(x::Real) = exp(x)

harmonic_atan(y::Real, x::Real) = atan(big(y), big(x))

harmonic_center(x::Float64) = BigFloat(x)
harmonic_center(x::Real) = x

@register_symbolic harmonic_exp(x)
@register_symbolic harmonic_atan(y, x)
@register_symbolic harmonic_center(x)
Symbolics.@register_derivative harmonic_exp(x) 1 harmonic_exp(x)
Symbolics.@register_derivative harmonic_center(x) 1 SymbolicUtils.unwrap(Num(1))
Symbolics.@register_derivative harmonic_atan(y, x) 1 x / (x^2 + y^2)
Symbolics.@register_derivative harmonic_atan(y, x) 2 -y / (x^2 + y^2)

exponential_power(a, k) = iszero(k) ? 1 : harmonic_exp(k * a)

function exponential_polynomial(p, a, shift, chart, subs)
    iszero(p) && return 0
    if chart == 0
        p = p(gen(parent(p)) + 1)
        u = expm1(a)
        return exponential_power(a, -shift) * sum(
            k -> harmonic_coefficient(coeff(p, k), subs) * u^k, 0:degree(p); init = 0
        )
    end
    return sum(
        k -> harmonic_coefficient(coeff(p, k), subs) * exponential_power(a, k - shift),
        lowest_power(p):degree(p); init = 0
    )
end

function exponential_logarithm(p, q, a, pk, qk, chart, anchor, subs)
    t = gen(parent(p))
    pc = chart == 0 ? p(one(base_ring(parent(p)))) : coeff(p, pk)
    qc = chart == 0 ? q(one(base_ring(parent(q)))) : coeff(q, qk)
    if harmonic_coefficient(pc * qc, subs) < 0
        anchor = -anchor
    end
    p *= inv(anchor)
    remainder = p * t^qk - q * t^pk
    denominator = exponential_polynomial(q, a, qk, chart, subs)
    return logabs_near_one(
        exponential_polynomial(p, a, pk, chart, subs) / denominator,
        exponential_polynomial(remainder, a, pk + qk, chart, subs) / denominator
    )
end

function center_exponential_rational(p, q)
    lo = lowest_power(p) - lowest_power(q)
    hi = degree(p) - degree(q)
    low_value = lo == 0 ? coeff(p, lowest_power(p)) / coeff(q, lowest_power(q)) : 0
    high_value = hi == 0 ? leading_coefficient(p) / leading_coefficient(q) : 0
    if lo >= 0 && hi <= 0 && low_value != high_value
        throw(NotImplementedError("commensurate exponential rational primitive has distinct finite limits"))
    end
    return p - (iszero(low_value) ? high_value : low_value) * q
end

function exponential_base_shift(terms, D)
    base_D = BaseDerivation(D)
    shift = zero(constant_field(D))
    for term in terms
        if term isa IdTerm && height(parent(term.arg)) < 2 && !iszero(term.arg)
            rate = base_D(term.arg) / coeff(MonomialDerivative(D), 1)
            isconstant(rate, base_D) ||
                throw(NotImplementedError("commensurate exponential primitive has a nonlinear base term"))
            shift += constantize(rate, base_D)
        end
    end
    return to_symb(shift)
end

function exponential_log_anchor(p, q, scale, base_shift, subs)
    low = coeff(p, lowest_power(p)) / coeff(q, lowest_power(q))
    high = leading_coefficient(p) / leading_coefficient(q)
    flat_left = iszero(base_shift + scale * (lowest_power(p) - lowest_power(q)))
    flat_right = iszero(base_shift + scale * (degree(p) - degree(q)))
    if flat_left && flat_right
        lo, hi = harmonic_coefficient(low, subs), harmonic_coefficient(high, subs)
        abs(lo) == abs(hi) ||
            throw(NotImplementedError("commensurate exponential logarithm has distinct finite limits"))
    end
    if flat_left
        anchor = low
    elseif flat_right
        anchor = high
    else
        unit = one(base_ring(parent(q)))
        anchor = iszero(q(unit)) ? unit : p(unit) / q(unit)
    end
    iszero(anchor) && return one(anchor)
    return harmonic_coefficient(anchor, subs) < 0 ? -anchor : anchor
end

function subst_exponential_chart(terms, a, chart, log_ratio, anchor, base_shift, subs)
    result = zero(a)
    shift = base_shift
    if !isnothing(log_ratio)
        scale, p, q = log_ratio
        pk, qk = exponential_chart_power(p, chart), exponential_chart_power(q, chart)
        shift += scale * (pk - qk)
        result += scale * exponential_logarithm(p, q, a, pk, qk, chart, anchor, subs)
    end
    for term in terms
        iszero(term.arg) && continue
        if height(parent(term.arg)) < 2
            term isa IdTerm || (result += subst_harmonic_term(term, subs))
        elseif term isa IdTerm
            p, q = numerator(term.arg), denominator(term.arg)
            p = center_exponential_rational(p, q)
            iszero(p) && continue
            pk, qk = exponential_chart_power(p, chart), exponential_chart_power(q, chart)
            result += exponential_power(a, pk - qk) * exponential_polynomial(p, a, pk, chart, subs) /
                exponential_polynomial(q, a, qk, chart, subs)
        elseif term.op == atan
            c = unwrap_const(subst_tower(term.coeff, subs))
            abs(c) < maxintfloat(Float64) ||
                throw(NotImplementedError("commensurate exponential arctangent has a large plateau offset"))
            p = term.arg
            k = chart < 0 ? 0 : exponential_chart_power(p, chart)
            result += c * harmonic_atan(exponential_polynomial(p, a, k, chart, subs), exponential_power(a, -k))
        elseif term.op != log
            throw(NotImplementedError("unsupported commensurate exponential primitive"))
        end
    end
    return result + shift * a
end

function subst_exponential_primitive(terms, a, subs, D)
    max_degree = 1
    for term in terms
        (iszero(term.arg) || height(parent(term.arg)) < 2) && continue
        (term isa IdTerm || term.arg isa PolyRingElem) ||
            throw(NotImplementedError("commensurate exponential primitive has a nonpolynomial function argument"))
        polys = term isa IdTerm ? (numerator(term.arg), denominator(term.arg)) : (term.arg,)
        for p in polys
            all(c -> isconstant(c, BaseDerivation(D)), coefficients(p)) ||
                throw(NotImplementedError("commensurate exponential primitive has variable coefficients"))
            max_degree = max(max_degree, degree(p))
        end
    end
    base_shift = exponential_base_shift(terms, D)
    log_ratio = harmonic_log_ratio(terms, subs, D)
    anchor = nothing
    if !isnothing(log_ratio)
        scale, p, q = log_ratio
        anchor = exponential_log_anchor(p, q, scale, base_shift, subs)
        max_degree = max(max_degree, degree(p) + degree(q))
    end
    # Limit the Taylor shift to the region where the translated powers stay well conditioned.
    boundary = 1 // (2 * max_degree)
    args = (log_ratio, anchor, base_shift, subs)
    middle = subst_exponential_chart(terms, harmonic_center(min(max(a, -boundary), boundary)), 0, args...)
    left = subst_exponential_chart(terms, min(a, zero(a)), -1, args...)
    right = subst_exponential_chart(terms, max(a, zero(a)), 1, args...)
    return ifelse(a <= -boundary, left, ifelse(a >= boundary, right, middle))
end

function tangent_logarithm(p, q, angle, subs)
    d = max(degree(p), degree(q))
    c, b = constant_coefficient(p), constant_coefficient(q)
    denominator = tangent_polynomial(q, d, angle, subs)
    if iszero(c) || iszero(b)
        return log(abs(tangent_polynomial(p, d, angle, subs) / denominator))
    end
    p *= b / c
    return logabs_near_one(
        tangent_polynomial(p, d, angle, subs) / denominator,
        tangent_polynomial(p - q, d, angle, subs) / denominator
    )
end

function subst_harmonic_primitive(terms, subs, D)
    result = zero(first(subs))
    angle = arguments(subs[2])[1]
    if operation(subs[2]) == exp
        return subst_exponential_primitive(terms, angle, subs, D)
    end

    log_ratio = harmonic_log_ratio(terms, subs, D)
    if !isnothing(log_ratio)
        scale, p, q = log_ratio
        result += scale * tangent_logarithm(p, q, angle, subs)
    end
    for term in terms
        iszero(term.arg) && continue
        if height(parent(term.arg)) < 2
            result += subst_harmonic_term(term, subs)
        elseif term isa IdTerm
            p, q = numerator(term.arg), denominator(term.arg)
            all(c -> isconstant(c, BaseDerivation(D)), Iterators.flatten((coefficients(p), coefficients(q)))) ||
                throw(NotImplementedError("commensurate tangent antiderivative has variable coefficients"))
            if !iszero(constant_coefficient(q))
                p -= (constant_coefficient(p) / constant_coefficient(q)) * q
            end
            d = max(degree(p), degree(q))
            result += tangent_polynomial(p, d, angle, subs) / tangent_polynomial(q, d, angle, subs)
        elseif term.op != log
            throw(NotImplementedError("commensurate tangent antiderivative may have a branch discontinuity"))
        end
    end
    return result
end

struct UpdatedArgList <: Exception end

function analyze_expr(f, x::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal})
    tanArgs = Tuple{typeof(x), Bool}[]
    expArgs = similar(tanArgs)
    restart = true
    while restart
        funs = Any[x]
        vars = SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}[x]
        args = Any[x]
        try
            p = analyze_expr(f, funs, vars, args, tanArgs, expArgs)
            commensurate = any(last, tanArgs) || any(last, expArgs)
            return p, funs, vars, args, commensurate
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
        args::Vector, tanArgs::Vector, expArgs::Vector
    )
    # Handle pure symbols
    if SymbolicUtils.issym(f)
        if hash(f) != hash(funs[1])
            throw(NotImplementedError("integrand contains unsupported symbol $f different from the integration variable $(funs[1])"))
        end
        return f
    end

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
        ps = [analyze_expr(a, funs, vars, args, tanArgs, expArgs) for a in as]
        return op(ps...)
    elseif op == (^)
        # Handle Pow operations
        as = [SymbolicUtils.unwrap_const(x) for x in arguments(f)]
        p1 = analyze_expr(as[1], funs, vars, args, tanArgs, expArgs)
        p2 = analyze_expr(as[2], funs, vars, args, tanArgs, expArgs)
        if isa(p2, Integer)
            return p1^p2
        elseif isa(p2, Number)
            throw(NotImplementedError("integrand contains power with unsupported exponent $p2"))
        end
        throw(NotImplementedError("integrand contains power with unsupported exponent $p2"))
    elseif op == exp || op == tan
        a = arguments(f)[1]
        generator, n = harmonic_argument(a, op == exp ? expArgs : tanArgs)
        if n != 1
            f_new = op == exp ? exp(generator)^n : tan_nx(n, generator)
            return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
        end
        f = op(generator)
    elseif op == sinh
        # Transform sinh to exponentials
        a = arguments(f)[1]
        f_new = 1 // 2 * (exp(a) - 1 / exp(a))
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == cosh
        # Transform cosh to exponentials
        a = arguments(f)[1]
        f_new = 1 // 2 * (exp(a) + 1 / exp(a))
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == csch # 1/sinh
        a = arguments(f)[1]
        f_new = 2 / (exp(a) - 1 / exp(a))
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == sech
        a = arguments(f)[1]
        f_new = 2 / (exp(a) + 1 / exp(a))
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == tanh
        a = arguments(f)[1]
        f_new = (exp(a) - 1 / exp(a)) / (exp(a) + 1 / exp(a))
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == coth
        a = arguments(f)[1]
        f_new = (exp(a) + 1 / exp(a)) / (exp(a) - 1 / exp(a))
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == sin # transform to half angle format
        t = tan(divide_harmonic_argument(arguments(f)[1], 2))
        f_new = 2 * t / (1 + t^2)
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == cos
        t = tan(divide_harmonic_argument(arguments(f)[1], 2))
        f_new = (1 - t^2) / (1 + t^2)
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == csc # 1/sin
        t = tan(divide_harmonic_argument(arguments(f)[1], 2))
        f_new = 1 // 2 * (1 + t^2) / t
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == sec # 1/cos
        t = tan(divide_harmonic_argument(arguments(f)[1], 2))
        f_new = (1 + t^2) / (1 - t^2)
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    elseif op == cot
        a = arguments(f)[1]
        f_new = 1 / tan(a)
        return analyze_expr(f_new, funs, vars, args, tanArgs, expArgs)
    end

    # General function handling (for exp, log, atan, tan that didn't get transformed above)
    i = findfirst(x -> hash(x) == hash(f), funs)
    if i !== nothing
        return vars[i]
    end
    op in [exp, log, atan, tan] ||
        throw(NotImplementedError("integrand contains unsupported function $op"))
    a = arguments(f)[1]
    p = analyze_expr(a, funs, vars, args, tanArgs, expArgs)
    tname = Symbol(:t, length(vars))
    t = SymbolicUtils.Sym{SymbolicUtils.SymReal}(tname; type = Real)
    push!(funs, f)
    push!(vars, t)
    push!(args, p)
    return t
end

function analyze_expr(f::Number, funs::Vector, vars::Vector{SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}}, args::Vector, tanArgs::Vector, expArgs::Vector)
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

function rational_argument_scale(a)
    if SymbolicUtils.ismul(a)
        factors = arguments(a)
        scale = SymbolicUtils.unwrap_const(first(factors))
        if scale isa Union{Integer, Rational}
            return big(scale), prod(Iterators.drop(factors, 1))
        end
    end
    return big(1), a
end

function rational_multiple(a, b)
    scale_a, a = rational_argument_scale(a)
    scale_b, b = rational_argument_scale(b)
    isequal(a, b) && return scale_a // scale_b
    q = SymbolicUtils.unwrap_const(SymbolicUtils.simplify(a / b))
    return q isa Union{Integer, Rational} ? (scale_a // scale_b) * q : nothing
end

function divide_harmonic_argument(a, d)
    scale, arg = rational_argument_scale(a)
    return (scale // d) * arg
end

function harmonic_argument(a, generators)
    for (i, (b, _)) in pairs(generators)
        isequal(a, b) && return b, 1
        q = rational_multiple(a, b)
        isnothing(q) && continue
        n, d = numerator(q), denominator(q)
        # Harmonic orders bound the size of the polynomials passed to Risch.
        (-64 <= n <= 64 && d <= 64) ||
            throw(NotImplementedError("commensurate harmonic order exceeds 64"))
        if !isone(d)
            generators[i] = (divide_harmonic_argument(b, d), true)
            throw(UpdatedArgList())
        end
        generators[i] = (b, true)
        return b, Int(n)
    end
    push!(generators, (a, false))
    return a, 1
end

function tan_nx(n::Int, x)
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
        @assert isa(as[2], Integer)
        if as[2] >= 0
            return transform_symtree_to_mpoly(as[1], vars, vars_mpoly)^as[2]
        else
            return 1 // transform_symtree_to_mpoly(as[1], vars, vars_mpoly)^(-as[2])
        end
    else
        error("Unsupported operation: $op in transform_symtree_to_mpoly")
    end
end

transform_symtree_to_mpoly(f::Number, vars::Vector, vars_mpoly::Vector) = f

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
        else
            @assert false # never reach this point
        end

        if op == log || op == atan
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

function integrate_risch(
        f::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}, x::SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}; useQQBar::Bool = false,
        catchNotImplementedError::Bool = true, catchAlgorithmFailedError::Bool = true
    )
    return try
        p, funs, vars, args, commensurate = analyze_expr(f, x)
        if commensurate && (length(funs) != 2 || useQQBar)
            throw(NotImplementedError("real commensurate primitives require one generator over the rationals"))
        end
        if useQQBar
            F = Nemo.QQBar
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
            if commensurate
                ρ > 0 || throw(NotImplementedError("commensurate integration did not find a complete antiderivative"))
                return subst_harmonic_primitive(g, funs, D)
            end
            g = subst_tower(g, funs)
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
                    catchAlgorithmFailedError = catchAlgorithmFailedError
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
