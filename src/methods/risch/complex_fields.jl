"""
    generic_residue_field(R, a; cached=true)

`AbstractAlgebra`'s generic `residue_field`, bypassing any specialised
dispatches a downstream package (e.g. Nemo) may have installed for specific
ring/element types. The Risch tower-construction code relies on the result
being an `AbstractAlgebra.EuclideanRingResidueField`, but Nemo's `residue_field(::QQPolyRing,
::QQPolyRingElem)` returns an `AbsSimpleNumField` for irreducible quadratic
moduli, which has no `ResField` API. Routing the constructor through
`invoke` on the generic signature gives us a `Generic.EuclideanRingResidueField`
even when the input is Nemo-flavoured.
"""
generic_residue_field(R::AbstractAlgebra.Ring, a::AbstractAlgebra.RingElement; cached::Bool = true) =
    invoke(residue_field, Tuple{AbstractAlgebra.Ring, AbstractAlgebra.RingElement}, R, a; cached = cached)

struct ComplexExtensionDerivation{T <: FieldElement, P <: PolyRingElem{T}} <: Derivation
    domain::AbstractAlgebra.EuclideanRingResidueField{P}
    D::Derivation
    function ComplexExtensionDerivation(domain::AbstractAlgebra.EuclideanRingResidueField{P}, D::Derivation) where {T <: FieldElement, P <: PolyRingElem{T}}
        # `D` must act on a field that the residue field's element-coefficient
        # type is built over. In the typical Risch tower the base derivation
        # acts on a polynomial ring inside a fraction field (so 3 base_rings
        # peel down to it); for a flat base field (e.g. `Complexify(QQ, D)`
        # with `D::NullDerivation` on `QQ`) it acts directly on the
        # coefficient field (2 base_rings). Accept either depth.
        bd = D.domain
        bd == base_ring(base_ring(domain)) ||
            bd == base_ring(base_ring(base_ring(domain))) ||
            error("base ring of domain must be domain of D (got $(bd) vs $(base_ring(base_ring(domain))) / $(base_ring(base_ring(base_ring(domain)))))")
        m = modulus(domain)
        degree(m) == 2 && isone(coeff(m, 0)) && iszero(coeff(m, 1)) && isone(coeff(m, 2)) ||
            error("domain must be residue field modulo X^2+1.")
        return new{T, P}(domain, D)
    end
end

function Base.real(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    #m = modulus(f)
    #degree(m)==2 && isone(coeff(m, 0)) && iszero(coeff(m, 1)) && isone(coeff(m,2)) ||
    #    error("f must be element of residue field modulo X^2+1.")
    return coeff(data(f), 0)
end

function Base.imag(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    #m = modulus(f)
    #degree(m)==2 && isone(coeff(m, 0)) && iszero(coeff(m, 1)) && isone(coeff(m,2)) ||
    #    error("f must be element of residue field modulo X^2+1.")
    return coeff(data(f), 1)
end

function complex_multiply(c::F, f::K) where
    {F <: AbstractAlgebra.EuclideanRingResidueFieldElem, T <: AbstractAlgebra.EuclideanRingResidueFieldElem, P <: PolyRingElem{T}, K <: FracElem{P}}
    I = get_I(parent(f))
    return (real(c) + imag(c) * I) * f
end

function complex_multiply(c::F, f::P) where
    {F <: AbstractAlgebra.EuclideanRingResidueFieldElem, T <: AbstractAlgebra.EuclideanRingResidueFieldElem, P <: PolyRingElem{T}}
    I = get_I(parent(f))
    return (real(c) + imag(c) * I) * f
end


Base.iszero(D::ComplexExtensionDerivation) = iszero(D.D)
isbasic(D::ComplexExtensionDerivation) = isbasic(D.D)
MonomialDerivative(D::ComplexExtensionDerivation) = MonomialDerivative(D.D)
BaseDerivation(D::ComplexExtensionDerivation) = D.D

function constant_field(D::ComplexExtensionDerivation)
    C = constant_field(D.D)
    Cz, I = polynomial_ring(C, :I)
    return generic_residue_field(Cz, I^2 + 1)[1]
end

isconstant(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}, D::ComplexExtensionDerivation) where {T <: FieldElement, P <: PolyRingElem{T}} =
    isconstant(real(f), D.D) && isconstant(imag(f), D.D)

function constantize(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}, D::ComplexExtensionDerivation) where {T <: FieldElement, P <: PolyRingElem{T}}
    u = constantize(real(f), D.D)
    v = constantize(imag(f), D.D)
    C = parent(u)
    Cz, I = polynomial_ring(C, :I)
    CI = generic_residue_field(Cz, I^2 + 1)[1]
    return CI(u + v * I)
end

isrational(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}) where {T <: FieldElement, P <: PolyRingElem{T}} =
    isrational(real(f)) && iszero(imag(f))

function rationalize(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    iszero(imag(f)) || error("not rational")
    return rationalize(real(f))
end

contains_I(F::AbstractAlgebra.Ring) = false

contains_I(P::PolyRing{T}) where {T <: RingElement} = contains_I(base_ring(P))

contains_I(F::FracField{T}) where {T <: RingElement} = contains_I(base_ring(F))

function contains_I(F::AbstractAlgebra.EuclideanRingResidueField{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    m = modulus(F)
    if degree(m) == 2 && isone(coeff(m, 0)) && iszero(coeff(m, 1)) && isone(coeff(m, 2))
        return true
    else
        error("contains_I not applicable for residue field with modulus != X^2+1.")
    end
end

function get_I(F::AbstractAlgebra.Ring)
    error("does not contain I")
end

get_I(P::PolyRing{T}) where {T <: RingElement} = get_I(base_ring(P)) + zero(P)

get_I(F::FracField{T}) where {T <: RingElement} = get_I(base_ring(F)) + zero(F)

function get_I(F::AbstractAlgebra.EuclideanRingResidueField{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    m = modulus(F)
    if degree(m) == 2 && isone(coeff(m, 0)) && iszero(coeff(m, 1)) && isone(coeff(m, 2))
        return gen(base_ring(F)) + zero(F)
    else
        error("get_I not applicable for residue field with modulus != X^2+1.")
    end
end

function conj(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    I = get_I(parent(f))
    return real(f) - imag(f) * I
end

function (D::ComplexExtensionDerivation)(f::AbstractAlgebra.EuclideanRingResidueFieldElem{P}) where {T <: FieldElement, P <: PolyRingElem{T}}
    iscompatible(f, D) || error("f not in domain of D")
    #m = modulus(f)
    #degree(m)==2 && isone(coeff(m, 0)) && iszero(coeff(m, 1)) && isone(coeff(m,2)) ||
    #    error("f must be element of residue field modulo X^2+1.")
    u = coeff(data(f), 0)
    v = coeff(data(f), 1)
    kI = parent(f)
    I = gen(base_ring(kI))
    return kI(D.D(u) + I * D.D(v))
end


"""
    Complexify(k, D) -> k1, I, D1

Given a field `k` not containing `√-1` and a derivation `D` on `k`, return the complexified field
`k1=k(√-1)`, the generator `I≈√-1` of this field and the unique extension derivation `D1` on `k1` of `D` that
satisfies `D1(√-1)=0`. 
"""
function Complexify(k::AbstractAlgebra.Field, D::Derivation) # where {T <:FieldElement, F<: AbstractAlgebra.Field{T}}
    !contains_I(k) || error("k already contains I=sqrt(-1)")
    kz, I = polynomial_ring(k, :I)
    kI = generic_residue_field(kz, I^2 + 1)[1]
    DI = ComplexExtensionDerivation(kI, D)
    return kI, kI(I), DI
end

"""
    switch_t_i(K, D) -> (K1, t, I, D1)

Switch generators in `k(t)(√-1)``

Given a complexified field of the form `K=k(t)(√-1)` and a derivation `D` on `K`,
return the field `K1=k(√-1)(t)`, the generators `t` and `I≈√-1` for `K1`, and
the derivation `D1` on `K1` corresponding to `D`
such that the differential fields `(K,D)` and `(K1,D1)` are isomorphic.
"""
function switch_t_i(K::AbstractAlgebra.EuclideanRingResidueField{P}, D::Derivation) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}}
    domain(D) == K || error("K must be the domain of D")
    k = base_ring(base_ring(base_ring(base_ring(K))))
    D0 = BaseDerivation(BaseDerivation(D))
    kI, I, D0I = Complexify(k, D0)
    v = var(base_ring(base_ring(base_ring(K))))
    kIt, t = polynomial_ring(kI, v)
    K1 = fraction_field(kIt)
    if iszero(D)
        D1 = NullDerivation(kIt)
    elseif isbasic(D)
        D1 = BasicDerivation(kIt)
    else
        H = MonomialDerivative(D)(t)
        D1 = ExtensionDerivation(kIt, D0I, H)
    end
    return K1, t, I, D1
end

"""
    transform(f, t, I) -> f1

transform elements of `k(t)(√-1)` to elements of `k(√-1)(t)`.

Given an element `f` of a complexified field of the form `K=k(t)(√-1)`
and the generators `t` and `I≈√-1` for the field `K1=k(√-1)(t)` 
(as returned by `switch_t_i`), return the corresponding element
`f1` in `K1`
"""
function transform(f::K, t, I) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    a = numerator(real(f))(t)
    b = denominator(real(f))(t)
    c = numerator(imag(f))(t)
    d = denominator(imag(f))(t)
    return (a * d + c * b * I) // (b * d)
end

"""
    backtransform(f, t, I) -> f1

transform elements of `k(√-1)(t)` to elements of `k(t)(√-1)`.

Given an element `f` of a field of the form `K=k(√-1)(t)`
and the generators `t` and `I≈√-1` for the isomorphic 
field `K1=k(t)(√-1)`, return the corresponding element
`f1` in `K1`
"""
function backtransform(f::K, t, I) where
    {T <: AbstractAlgebra.EuclideanRingResidueFieldElem, P <: PolyRingElem{T}, K <: FracElem{P}}
    u = map_coefficients(c -> real(c), numerator(f))(t)
    v = map_coefficients(c -> imag(c), numerator(f))(t)
    z = map_coefficients(c -> real(c), denominator(f))(t)
    w = map_coefficients(c -> imag(c), denominator(f))(t)
    d = z^2 + w^2
    return (u * z + v * w) // d + ((v * z - u * w) // d) * I
end


function InFieldDerivative(f::K, D::ComplexExtensionDerivation) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    ktI = parent(f)
    I0 = ktI(gen(base_ring(ktI)))
    t0 = gen(base_ring(base_ring(base_ring(ktI))))
    _, t, I, D = switch_t_i(ktI, D)
    f = transform(f, t, I)
    u, ρ = InFieldDerivative(f, D)
    return backtransform(u, t0, I0), ρ
end

#Note: InFieldLogarithmicDerivative is merely a wrapper for InFieldLogarithmicDerivativeOfRadical

function InFieldLogarithmicDerivativeOfRadical(f::K, D::ComplexExtensionDerivation; expect_one::Bool = false) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    ktI = parent(f)
    I0 = ktI(gen(base_ring(ktI)))
    t0 = gen(base_ring(base_ring(base_ring(ktI))))
    _, t, I, D = switch_t_i(ktI, D)
    f = transform(f, t, I)
    n, u, ρ = InFieldLogarithmicDerivativeOfRadical(f, D, expect_one = expect_one)
    return n, backtransform(u, t0, I0), ρ
end

function RischDE(f::K, g::K, D::ComplexExtensionDerivation) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    ktI = parent(f)
    I0 = ktI(gen(base_ring(ktI)))
    t0 = gen(base_ring(base_ring(base_ring(ktI))))
    _, t, I, D = switch_t_i(ktI, D)
    f = transform(f, t, I)
    g = transform(g, t, I)
    y, ρ = RischDE(f, g, D)
    return backtransform(y, t0, I0), ρ
end

function ParamRischDE(f::K, gs::Vector{K}, D::ComplexExtensionDerivation) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    ktI = parent(f)
    I0 = ktI(gen(base_ring(ktI)))
    t0 = gen(base_ring(base_ring(base_ring(ktI))))
    _, t, I, D = switch_t_i(ktI, D)
    f = transform(f, t, I)
    gs = [transform(g, t, I) for g in gs]
    hs, A = ParamRischDE(f, gs, D) # could A have complex entries ????
    return [backtransform(h, t0, I0) for h in hs], A
end

function LimitedIntegrate(f::K, w::K, D::ComplexExtensionDerivation) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    ktI = parent(f)
    I0 = ktI(gen(base_ring(ktI)))
    t0 = gen(base_ring(base_ring(base_ring(ktI))))
    _, t, I, D = switch_t_i(ktI, D)
    f = transform(f, t, I)
    w = transform(w, t, I)
    v, cs, ρ = LimitedIntegrate(f, w, D) # could cs have complex elements ???
    return backtransform(v, t0, I0), cs, ρ
end

function ParametricLogarithmicDerivative(f::K, w::K, D::ComplexExtensionDerivation) where
    {T <: FieldElement, R <: PolyRingElem{T}, F <: FracElem{R}, P <: PolyRingElem{F}, K <: AbstractAlgebra.EuclideanRingResidueFieldElem{P}}
    ktI = parent(f)
    I0 = ktI(gen(base_ring(ktI)))
    t0 = gen(base_ring(base_ring(base_ring(ktI))))
    _, t, I, D = switch_t_i(ktI, D)
    f = transform(f, t, I)
    w = transform(w, t, I)
    n, m, v, ρ = ParametricLogarithmicDerivative(f, w, D)
    return n, m, backtransform(v, t0, I0), ρ
end
