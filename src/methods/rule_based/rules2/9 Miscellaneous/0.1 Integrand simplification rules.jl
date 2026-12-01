file_rules = [
    # 0_1_0: integral of the sum is sum of the integrals
    ("0_1_0", :(+(~~a)) => :(sum(map(f -> ∫(f, ~x), arguments(~a)))))

    (
        "0_1_6",
        :((~!u) * ((~!a) * (~v) + (~!b) * (~v) + (~!w))^(~!p)) => :(
            !contains_var((~a), (~b), (~x)) &&
                contains_var((~v), (~x)) ?
                ∫((~u) * (((~a) + (~b)) * (~v) + (~w))^(~p), (~x)) : nothing
        ),
    )

    (
        "0_1_7",
        :((~!u) * (~Px)^(~p)) => :(
            poly((~Px), (~x)) &&
                !(isrational((~p))) &&
                !contains_var((~p), (~x)) &&
                isrational(simplify((~p))) ?
                ∫((~u) * (~Px)^simplify((~p)), (~x)) : nothing
        ),
    )

    (
        "0_1_8",
        :((~a)) => :(
            !contains_var((~a), (~x)) ?
                (~a) * (~x) : nothing
        ),
    )

    # constants out of the integral
    (
        "0_1_12",
        :(*(~~a)) => :(
            let
                out = prod([contains_var(el, ~x) ? 1 : el for el in arguments(~a)])
                eq(out, 1) ? (return nothing) : (return out * ∫(prod([contains_var(el, ~x) ? el : 1 for el in arguments(~a)]), ~x))
            end
        ),
    )

    # TODO if pattern matching was better 0_1_12_[1,2,3] would be handled by 0_1_12
    (
        "0_1_12_1",
        :((~a) / (~u)) => :(
            !contains_var(~a, ~x) &&
                !eq(~a, 1) ?
                (~a) * ∫(1 / (~u), ~x) : nothing
        ),
    )

    (
        "0_1_12_2",
        :((~a * ~v) / (~u)) => :(
            !contains_var(~a, ~x) &&
                !eq(~a, 1) ?
                (~a) * ∫((~v) / (~u), ~x) : nothing
        ),
    )

    (
        "0_1_12_3",
        :((~v) / (~a * ~u)) => :(
            !contains_var(~a, ~x) &&
                !eq(~a, 1) ?
                (1 ⨸ (~a)) * ∫((~v) / (~u), ~x) : nothing
        ),
    )


    (
        "0_1_13",
        :((~!u) * ((~!a) * (~x)^(~n))^(~m)) => :(
            !contains_var((~a), (~m), (~n), (~x)) &&
                !(ext_isinteger((~m))) ?
                (~a)^intpart((~m)) * ((~a) * (~x)^(~n))^fracpart((~m)) ⨸ (~x)^((~n) * fracpart((~m))) * ∫((~u) * (~x)^((~m) * (~n)), (~x)) : nothing
        ),
    )

    (
        "0_1_14",
        :((~!u) * (~v)^(~!m) * ((~b) * (~v))^(~n)) => :(
            !contains_var((~b), (~n), (~x)) &&
                ext_isinteger((~m)) ?
                1 ⨸ (~b)^(~m) * ∫((~u) * ((~b) * (~v))^((~m) + (~n)), (~x)) : nothing
        ),
    )

    (
        "0_1_15",
        :((~!u) * ((~!a) * (~v))^(~m) * ((~!b) * (~v))^(~n)) => :(
            !contains_var((~a), (~b), (~m), (~x)) &&
                !(ext_isinteger((~m))) &&
                igt((~n) + 1 / 2, 0) &&
                ext_isinteger((~m) + (~n)) ?
                (~a)^((~m) + 1 ⨸ 2) * (~b)^((~n) - 1 ⨸ 2) * sqrt((~b) * (~v)) ⨸ sqrt((~a) * (~v)) * ∫((~u) * (~v)^((~m) + (~n)), (~x)) : nothing
        ),
    )

    # (* Int[u_.*(a_.*v_)^m_*(b_.*v_)^n_,x_Symbol] := b^(n-1/2)*Sqrt[b*v]/(a^(n-1/2)*Sqrt[a*v])*Int[u*(a*v)^(m+n),x] /; FreeQ[{a,b,m},x] && Not[IntegerQ[m]] && IGtQ[n+1/2,0] &&  Not[IntegerQ[m+n]] *)
    (
        "0_1_16",
        :((~!u) * ((~!a) * (~v))^(~m) * ((~!b) * (~v))^(~n)) => :(
            !contains_var((~a), (~b), (~m), (~x)) &&
                !(ext_isinteger((~m))) &&
                ilt((~n) - 1 / 2, 0) &&
                ext_isinteger((~m) + (~n)) ?
                (~a)^((~m) - 1 ⨸ 2) * (~b)^((~n) + 1 ⨸ 2) * sqrt((~a) * (~v)) ⨸ sqrt((~b) * (~v)) * ∫((~u) * (~v)^((~m) + (~n)), (~x)) : nothing
        ),
    )

    # (* Int[u_.*(a_.*v_)^m_*(b_.*v_)^n_,x_Symbol] := b^(n+1/2)*Sqrt[a*v]/(a^(n+1/2)*Sqrt[b*v])*Int[u*(a*v)^(m+n),x] /; FreeQ[{a,b,m},x] && Not[IntegerQ[m]] && ILtQ[n-1/2,0] &&  Not[IntegerQ[m+n]] *)
    (
        "0_1_17",
        :((~!u) * ((~!a) * (~v))^(~m) * ((~!b) * (~v))^(~n)) => :(
            !contains_var((~a), (~b), (~m), (~n), (~x)) &&
                !(ext_isinteger((~m))) &&
                !(ext_isinteger((~n))) &&
                ext_isinteger((~m) + (~n)) ?
                (~a)^((~m) + (~n)) * ((~b) * (~v))^(~n) ⨸ ((~a) * (~v))^(~n) * ∫((~u) * (~v)^((~m) + (~n)), (~x)) : nothing
        ),
    )

    (
        "0_1_18",
        :((~!u) * ((~!a) * (~v))^(~m) * ((~!b) * (~v))^(~n)) => :(
            !contains_var((~a), (~b), (~m), (~n), (~x)) &&
                !(ext_isinteger((~m))) &&
                !(ext_isinteger((~n))) &&
                !(ext_isinteger((~m) + (~n))) ?
                (~b)^intpart((~n)) * ((~b) * (~v))^fracpart((~n)) ⨸ ((~a)^intpart((~n)) * ((~a) * (~v))^fracpart((~n))) * ∫((~u) * ((~a) * (~v))^((~m) + (~n)), (~x)) : nothing
        ),
    )

    (
        "0_1_19",
        :((~!u) * ((~a) + (~!b) * (~v))^(~!m) * ((~c) + (~!d) * (~v))^(~!n)) => :(
            !contains_var((~a), (~b), (~c), (~d), (~n), (~x)) &&
                eq((~b) * (~c) - (~a) * (~d), 0) &&
                ext_isinteger((~m)) &&
                (
                    !(ext_isinteger((~n))) ||
                    simpler((~c) + (~d) * (~x), (~a) + (~b) * (~x))
                ) ?
                ((~b) ⨸ (~d))^(~m) * ∫((~u) * ((~c) + (~d) * (~v))^((~m) + (~n)), (~x)) : nothing
        ),
    )

    (
        "0_1_20",
        :((~!u) * ((~a) + (~!b) * (~v))^(~m) * ((~c) + (~!d) * (~v))^(~n)) => :(
            !contains_var((~a), (~b), (~c), (~d), (~m), (~n), (~x)) &&
                eq((~b) * (~c) - (~a) * (~d), 0) &&
                gt((~b) / (~d), 0) &&
                !(
                    ext_isinteger((~m)) ||
                    ext_isinteger((~n))
                ) ?
                ((~b) ⨸ (~d))^(~m) * ∫((~u) * ((~c) + (~d) * (~v))^((~m) + (~n)), (~x)) : nothing
        ),
    )

    (
        "0_1_21",
        :((~!u) * ((~a) + (~!b) * (~v))^(~m) * ((~c) + (~!d) * (~v))^(~n)) => :(
            !contains_var((~a), (~b), (~c), (~d), (~m), (~n), (~x)) &&
                eq((~b) * (~c) - (~a) * (~d), 0) &&
                !(
                    ext_isinteger((~m)) ||
                    ext_isinteger((~n)) ||
                    gt((~b) / (~d), 0)
                ) ?
                ((~a) + (~b) * (~v))^(~m) ⨸ ((~c) + (~d) * (~v))^(~m) * ∫((~u) * ((~c) + (~d) * (~v))^((~m) + (~n)), (~x)) : nothing
        ),
    )

    # (* Int[u_.*(a_.*v_)^m_*(b_.*v_+c_.*v_^2),x_Symbol] := 1/a*Int[u*(a*v)^(m+1)*(b+c*v),x] /; FreeQ[{a,b,c},x] && LeQ[m,-1] *)
    (
        "0_1_22",
        :((~!u) * ((~a) + (~!b) * (~v))^(~m) * ((~!A) + (~!B) * (~v) + (~!C) * (~v)^2)) => :(
            !contains_var((~a), (~b), (~A), (~B), (~C), (~x)) &&
                eq((~A) * (~b)^2 - (~a) * (~b) * (~B) + (~a)^2 * (~C), 0) &&
                le((~m), -1) ?
                1 ⨸ (~b)^2 * ∫((~u) * ((~a) + (~b) * (~v))^((~m) + 1) * simp((~b) * (~B) - (~a) * (~C) + (~b) * (~C) * (~v), (~x)), (~x)) : nothing
        ),
    )

    (
        "0_1_23",
        :((~!u) * ((~a) + (~!b) * (~x)^(~!n))^(~!m) * ((~c) + (~!d) * (~x)^(~!q))^(~!p)) => :(
            !contains_var((~a), (~b), (~c), (~d), (~m), (~n), (~x)) &&
                eq((~q), -(~n)) &&
                ext_isinteger((~p)) &&
                eq((~a) * (~c) - (~b) * (~d), 0) &&
                !(
                    ext_isinteger((~m)) &&
                    neg((~n))
                ) ?
                ((~d) ⨸ (~a))^(~p) * ∫((~u) * ((~a) + (~b) * (~x)^(~n))^((~m) + (~p)) ⨸ (~x)^((~n) * (~p)), (~x)) : nothing
        ),
    )

    (
        "0_1_24",
        :((~!u) * ((~a) + (~!b) * (~x)^(~!n))^(~!m) * ((~c) + (~!d) * (~x)^(~j))^(~!p)) => :(
            !contains_var((~a), (~b), (~c), (~d), (~m), (~n), (~p), (~x)) &&
                eq((~j), 2 * (~n)) &&
                eq((~p), -(~m)) &&
                eq((~b)^2 * (~c) + (~a)^2 * (~d), 0) &&
                gt((~a), 0) &&
                lt((~d), 0) ?
                (-(~b)^2 ⨸ (~d))^(~m) * ∫((~u) * ((~a) - (~b) * (~x)^(~n))^(-(~m)), (~x)) : nothing
        ),
    )

    (
        "0_1_25",
        :((~!u) * ((~a) + (~!b) * (~x) + (~!c) * (~x)^2)^(~!p)) => :(
            !contains_var((~a), (~b), (~c), (~x)) &&
                eq((~b)^2 - 4 * (~a) * (~c), 0) &&
                ext_isinteger((~p)) ?
                ∫((~u) * simplify(((~b) ⨸ 2 + (~c) * (~x))^(2 * (~p)) ⨸ (~c)^(~p)), (~x)) : nothing
        ),
    )

    (
        "0_1_26",
        :((~!u) * ((~a) + (~!b) * (~x)^(~n) + (~!c) * (~x)^(~!n2))^(~!p)) => :(
            !contains_var((~a), (~b), (~c), (~n), (~x)) &&
                eq(~n2, 2 * (~n)) &&
                eq((~b)^2 - 4 * (~a) * (~c), 0) &&
                ext_isinteger((~p)) ?
                1 ⨸ (~c)^(~p) * ∫((~u) * ((~b) ⨸ 2 + (~c) * (~x)^(~n))^(2 * (~p)), (~x)) : nothing
        ),
    )

]
