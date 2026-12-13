file_rules = [
    # (* ::Subsection::Closed:: *)
    # (* 2.2 (c+d x)^m (F^(g (e+f x)))^n (a+b (F^(g (e+f x)))^n)^p *)
    (
        "2_2_1",
        :(((~!c) + (~!d) * (~x))^(~!m) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n) / ((~a) + (~!b) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n))) => :(
            !contains_var((~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~n), (~x)) &&
                igt((~m), 0) ?
                let
                    base = SymbolicUtils.unwrap_const((~F))
                    a = SymbolicUtils.unwrap_const((~a))
                    b = SymbolicUtils.unwrap_const((~b))
                    use_real_log = eq((~m), 1) && eq((~n), 1) && base isa Real && base > 0 &&
                    all(v -> SymbolicUtils.unwrap_const(v) isa Real || SymbolicUtils.symtype(v) <: Real, ((~e), (~f), (~g))) &&
                    if a isa Real && b isa Real
                        a < 0 < b || b < 0 < a
                elseif eq((~a) + (~b), 0)
                        true
                else
                        ratio = SymbolicUtils.unwrap_const(simplify((~b) ⨸ (~a)))
                        ratio isa Real && isfinite(ratio) && ratio < 0
                end
                    log_argument = 1 + (~b) * ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n) ⨸ (~a)
                    boundary_log = log(use_real_log ? abs(log_argument) : log_argument)
                    linear = (~c) + (~d) * (~x)
                    denominator = (~b) * (~f) * (~g) * (~n) * log((~F))
                    if eq((~m), 2) && eq((~n), 1) && base isa Real && isfinite(base) && base > 0 && base != 1 &&
                            a isa Real && isfinite(a) && !iszero(a) && b isa Real && isfinite(b) && !iszero(b) &&
                            all(v -> SymbolicUtils.unwrap_const(v) isa Real && isfinite(SymbolicUtils.unwrap_const(v)), ((~e), (~f), (~g))) &&
                            !eq((~f) * (~g), 0)
                        rate = (~f) * (~g) * log((~F))
                        z = 1 - log_argument
                        linear^2 ⨸ denominator * log(abs(log_argument)) +
                        2 * (~d) * linear ⨸ (denominator * rate) * PolyLog.reli(2, z) -
                        2 * (~d)^2 ⨸ (denominator * rate^2) * PolyLog.reli(3, z)
                    else
                        linear^(~m) ⨸ denominator * boundary_log -
                        (~d) * (~m) ⨸ denominator * ∫(linear^((~m) - 1) * log(log_argument), (~x))
                    end
            end : nothing
        ),
    )

    (
        "2_2_2",
        :(((~!c) + (~!d) * (~x))^(~!m) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n) * ((~!a) + (~!b) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n))^(~!p)) => :(
            !contains_var((~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~m), (~n), (~p), (~x)) &&
                !eq((~p), -1) ?
                ((~c) + (~d) * (~x))^(~m) * ((~a) + (~b) * ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n))^((~p) + 1) ⨸ ((~b) * (~f) * (~g) * (~n) * ((~p) + 1) * log((~F))) - (~d) * (~m) ⨸ ((~b) * (~f) * (~g) * (~n) * ((~p) + 1) * log((~F))) * ∫(((~c) + (~d) * (~x))^((~m) - 1) * ((~a) + (~b) * ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n))^((~p) + 1), (~x)) : nothing
        ),
    )

    # ("2_2_3",
    # @rule ∫(((~!c) + (~!d)*(~x))^(~!m)*((~F)^((~!g)*((~!e) + (~!f)*(~x))))^ (~!n)*((~!a) + (~!b)*((~F)^((~!g)*((~!e) + (~!f)*(~x))))^(~!n))^(~!p),(~x)) =>
    #     !contains_var((~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~m), (~n), (~p), (~x)) ?
    # Unintegrable[((~c) + (~d)*(~x))^(~m)*((~F)^((~g)*((~e) + (~f)*(~x))))^ (~n)*((~a) + (~b)*((~F)^((~g)*((~e) + (~f)*(~x))))^(~n))^(~p), (~x)] : nothing)

    (
        "2_2_4",
        :(((~!c) + (~!d) * (~x))^(~!m) * ((~!k) * (~G)^((~!j) * ((~!h) + (~!i) * (~x))))^(~!q) * ((~!a) + (~!b) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n))^(~!p)) => :(
            !contains_var((~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~h), (~i), (~j), (~k), (~m), (~n), (~p), (~q), (~x)) &&
                eq((~f) * (~g) * (~n) * log((~F)) - (~i) * (~j) * (~q) * log((~G)), 0) &&
                !eq(((~k) * (~G)^((~j) * ((~h) + (~i) * (~x))))^(~q) - ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n), 0) ?
                ((~k) * (~G)^((~j) * ((~h) + (~i) * (~x))))^(~q) ⨸ ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n) * ∫(((~c) + (~d) * (~x))^(~m) * ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n) * ((~a) + (~b) * ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n))^(~p), (~x)) : nothing
        ),
    )

]
