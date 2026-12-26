file_rules = [
    # (* ::Subsection::Closed:: *)
    # (* 2.2 (c+d x)^m (F^(g (e+f x)))^n (a+b (F^(g (e+f x)))^n)^p *)
    (
        "2_2_1",
        :(((~!c) + (~!d) * (~x))^(~!m) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n) / ((~a) + (~!b) * ((~F)^((~!g) * ((~!e) + (~!f) * (~x))))^(~!n))) => :(
            !contains_var((~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~n), (~x)) &&
                igt((~m), 0) ?
                let
                    generic = () -> begin
                        base = SymbolicUtils.unwrap_const((~F))
                        a = SymbolicUtils.unwrap_const((~a))
                        b = SymbolicUtils.unwrap_const((~b))
                        is_real_param = v -> begin
                            u = SymbolicUtils.unwrap_const(v)
                            u isa Real || SymbolicUtils.symtype(u) <: Real
                        end
                        use_real_log = eq((~m), 1) && base isa Real && base > 0 &&
                        all(is_real_param, ((~e), (~f), (~g), (~n))) &&
                        if a isa Real && b isa Real
                            a < 0 < b || b < 0 < a
                    elseif eq((~a) + (~b), 0)
                            true
                    else
                            ratio = SymbolicUtils.unwrap_const(simplify((~b) ⨸ (~a)))
                            if ratio isa Real
                                isfinite(ratio) && ratio < 0
                        else
                                is_real_param(a) && is_real_param(b)
                        end
                    end
                        log_argument = 1 + (~b) * ((~F)^((~g) * ((~e) + (~f) * (~x))))^(~n) ⨸ (~a)
                        boundary_log = log(use_real_log ? abs(log_argument) : log_argument)
                        linear = (~c) + (~d) * (~x)
                        denominator = (~b) * (~f) * (~g) * (~n) * log((~F))
                        linear^(~m) ⨸ denominator * boundary_log -
                        (~d) * (~m) ⨸ denominator * ∫(linear^((~m) - 1) * log(log_argument), (~x))
                    end
                    @something(
                        removable_euler_quotient(
                            (~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~m), (~n), (~x);
                            weighted = true, fallback = generic
                        ),
                        quadratic_euler_quotient(
                            (~F), (~a), (~b), (~c), (~d), (~e), (~f), (~g), (~m), (~n), (~x);
                            weighted = true
                        ),
                        generic()
                    )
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
